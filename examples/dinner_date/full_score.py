#!/usr/bin/env python3
"""CTC MMS_FA Forced Alignment, 48 kHz Stem Normalization & Automated Lip-Sync QA for 'Table for Two' (Full Short).

Consumes `build/dinner_date/full_voices/fullDinnerDate_aligned.json` (plus `build/dinner_date/full_manifest.json`)
and each line's 48 kHz mono WAV from `tts_bridge.py`:

  1. Trims leading/trailing dead-silence islands (< -48 dB for >= 300 ms) BEFORE saving `0.wav..17.wav`
     and BEFORE forced alignment so aligner, Nim `readDelivery`, and `full_mix.py` read identical audio.
  2. Normalizes each stem by active-speech RMS to 0.12 (soft peak cap 0.90, matching `speech.nim:referenceRms = 0.115`).
  3. Builds the verified SPOKEN word list from Whisper's transcript (preserving real ad-libs like "Oh,"),
     inserts `<star>` (`*`) wildcards at start, end, `[chuckle]`/`[laugh]` slots, and dramatic pauses,
     and aligns every word to exact acoustic letters via `torchaudio.pipelines.MMS_FA` + `forced_align`
     (with automatic Whisper-refined fallback if `MMS_FA` weights are not yet cached offline).
  4. Enforces minimum word window width >= 55 ms, pads edges (-20 ms / +30 ms, clamped to neighbors),
     aligns eSpeak NG rehearsal phones for `src/sculpt/speech.nim:recordedTrack`, and validates all `fitWords` invariants.
  5. Detects `laughPuffs` strictly inside non-word gaps (>= 20 ms guard from every spoken word).
  6. Runs an Automated Orphaned-Speech & Ghost-Word QA Gate across all 18 lines.
  7. Exports `build/dinner_date/full_audio/reading.json` including single-source timeline cues
     (`marcelEnterSec`, `marcelStopSec`, `dessertTouchdownSec`, `awkwardPauseStartSec`,
      `awkwardPauseEndSec`, `marcelDepartStartSec`, `marcelExitSec`, `toastClinkSec`).
"""
from __future__ import annotations

import argparse
import ctypes as c
import difflib
import json
import math
import re
import sys
import tempfile
from pathlib import Path
from typing import Any

import numpy as np
import soundfile as sf
from scipy.signal import resample_poly

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "examples" / "performance"))
from scratch import record  # noqa: E402

SR = 48000
MMS_SR = 16000
FPS = 24
SAMPLES_PER_FRAME = SR // FPS  # 2000 samples per 24 fps frame
HOP_SEC = 0.010  # 10 ms hop for 100 Hz envelope (matches speech.nim & voicetake.nim)
HOP_SAMPLES = int(SR * HOP_SEC)  # 480 samples

TARGET_ACTIVE_RMS = 0.12
SOFT_CAP_KNEE = 0.80
SOFT_CAP_CEILING = 0.90

MIN_WORD_SAMPLES = int(round(0.055 * SR))  # 55 ms minimum word window width
PAD_PRE_SAMPLES = int(round(0.020 * SR))   # -20 ms onset padding
PAD_POST_SAMPLES = int(round(0.030 * SR))  # +30 ms release padding
LAUGH_WORD_GUARD_SEC = 0.020               # 20 ms strict guard between laughPuffs and spoken words

_DEFAULT_RAW_BY_LINE_ID = {
    "F01": "Okay, be honest... how did I do on the restaurant?",
    "F02": "[chuckle] Honestly? This corner table is unreal. How did you even get it on a Friday night?",
    "F03": "Well... [chuckle] I may have told the host we were celebrating something special.",
    "F04": "[chuckle] Wait... Lucas, what did you tell him?",
    "F05": "Nothing crazy! Just... that it was a milestone.",
    "F06": "[laugh] You told him it was our anniversary, didn't you? We met last Tuesday!",
    "F07": "[laugh] Hey, look around—it worked, didn't it?",
    "F08": "Good evening. Compliments of the chef... for the happy couple.",
    "F09": "Oh, wow—thank you so much, you really didn't have to.",
    "F10": "Of course, sir. Our host mentioned the celebration—may I ask how many years tonight?",
    "F11": "Three... wonderful years.",
    "F12": "[chuckle] Best three years of my life.",
    "F13": "Though honestly... [chuckle] it still feels like we just met last week.",
    "F14": "Ah, that is the secret. Enjoy your evening.",
    "F15": "[laugh] Three wonderful years? You didn't even blink!",
    "F16": "[laugh] Well, I wasn't going to give back free chocolate tart!",
    "F17": "[chuckle] Fair point. Happy anniversary, Claire.",
    "F18": "[chuckle] Best table in the room.",
}

_DIGIT_WORDS = {
    "0": "zero", "1": "one", "2": "two", "3": "three", "4": "four",
    "5": "five", "6": "six", "7": "seven", "8": "eight", "9": "nine",
    "10": "ten", "11": "eleven", "12": "twelve", "13": "thirteen", "14": "fourteen",
    "15": "fifteen", "16": "sixteen", "17": "seventeen", "18": "eighteen", "19": "nineteen",
    "20": "twenty", "30": "thirty", "40": "forty", "50": "fifty",
    "60": "sixty", "70": "seventy", "80": "eighty", "90": "ninety",
}


def _expand_num_token(tok: str) -> list[str]:
    if not re.fullmatch(r"\d+", tok):
        return [tok]
    n = int(tok)
    if str(n) in _DIGIT_WORDS:
        return [_DIGIT_WORDS[str(n)]]
    if n < 100:
        tens = (n // 10) * 10
        ones = n % 10
        return [_DIGIT_WORDS[str(tens)]] + ([_DIGIT_WORDS[str(ones)]] if ones else [])
    if n < 1000:
        h = n // 100
        rem = n % 100
        out = [_DIGIT_WORDS[str(h)], "hundred"]
        if rem:
            out.extend(_expand_num_token(str(rem)))
        return out
    return [_DIGIT_WORDS.get(ch, ch) for ch in tok]


def _norm_tok(token: str) -> str:
    return re.sub(r"[^a-z']", "", token.lower()).strip("'")


def _split_clean_tokens(text: str) -> list[str]:
    """Split arbitrary text into clean lowercase `[a-z']+` words compatible with both eSpeak and MMS_FA."""
    out: list[str] = []
    for raw in re.findall(r"\d+|[a-zA-Z']+", text.lower()):
        if raw.isdigit():
            out.extend(_expand_num_token(raw))
        else:
            tok = _norm_tok(raw)
            if tok:
                out.append(tok)
    return out


def _soft_cap(x: np.ndarray, knee: float = SOFT_CAP_KNEE, ceiling: float = SOFT_CAP_CEILING) -> np.ndarray:
    """Transparent soft-knee peak cap: bit-exact linear below `knee`, bounded strictly <= `ceiling`."""
    ax = np.abs(x)
    if float(np.max(ax)) <= knee:
        return x
    excess = np.maximum(0.0, ax - knee)
    out = np.clip(x, -knee, knee) + np.sign(x) * (ceiling - knee) * np.tanh(excess / (ceiling - knee))
    return np.clip(out, -ceiling, ceiling)


def _normalize_active_rms(
    stem: np.ndarray,
    target_rms: float = TARGET_ACTIVE_RMS,
    knee: float = SOFT_CAP_KNEE,
    ceiling: float = SOFT_CAP_CEILING,
) -> tuple[np.ndarray, float, float]:
    """Remove DC offset and normalize active-speech RMS to `target_rms` with soft peak cap `ceiling`."""
    y = np.asarray(stem, dtype=np.float64)
    y = y - float(np.mean(y))
    n = len(y)
    if n == 0:
        return y, 0.0, 0.0

    # Compute 20 ms RMS envelope on a 10 ms hop to isolate active speech frames
    n_hops = max(1, n // HOP_SAMPLES)
    half = HOP_SAMPLES // 2
    env = np.zeros(n_hops, dtype=np.float64)
    for k in range(n_hops):
        a = max(0, k * HOP_SAMPLES - half)
        b = min(n, k * HOP_SAMPLES + HOP_SAMPLES + half)
        seg = y[a:b]
        env[k] = float(np.sqrt(np.mean(seg * seg))) if len(seg) > 0 else 0.0

    peak_env = float(np.max(env))
    if peak_env < 1e-6:
        return y, 0.0, 0.0

    thr = max(1e-4, 0.14 * peak_env)
    active_chunks: list[np.ndarray] = []
    for k in range(n_hops):
        if env[k] >= thr:
            a = k * HOP_SAMPLES
            b = min(n, a + HOP_SAMPLES)
            active_chunks.append(y[a:b])
    active = np.concatenate(active_chunks) if active_chunks else y
    if len(active) < int(0.05 * SR):
        active = y

    cur_rms = float(np.sqrt(np.mean(active * active))) + 1e-12
    y = y * (target_rms / cur_rms)
    y = _soft_cap(y, knee=knee, ceiling=ceiling)

    # Re-measure post-cap active RMS and peak for QA reporting
    post_chunks = [
        y[k * HOP_SAMPLES : min(n, (k + 1) * HOP_SAMPLES)]
        for k in range(n_hops)
        if env[k] >= thr
    ]
    post_active = np.concatenate(post_chunks) if post_chunks else y
    final_rms = float(np.sqrt(np.mean(post_active * post_active)))
    final_peak = float(np.max(np.abs(y)))
    return y, final_rms, final_peak


def _trim_dead_islands(
    stem: np.ndarray,
    whisper_words: list[dict[str, Any]],
) -> tuple[np.ndarray, list[dict[str, Any]], int]:
    """Trim leading/trailing dead-silence islands (< -48 dB for >= 300 ms) outside spoken words.

    Preserves every spoken word and adjacent chuckle/laugh/exhale, while stripping
    stray leading/trailing clicks or dead-air tails separated by >= 300 ms of < -48 dB silence.
    Returns `(trimmed_stem, shifted_whisper_words, trim_start_samples)`.
    """
    n = len(stem)
    if n < SR // 4 or not whisper_words:
        return stem, whisper_words, 0

    win = int(0.050 * SR)  # 50 ms blocks -> 6 consecutive blocks = 300 ms
    n_blocks = n // win
    if n_blocks < 6:
        return stem, whisper_words, 0

    block_db = np.array(
        [
            20.0 * math.log10(float(np.sqrt(np.mean(stem[k * win : (k + 1) * win] ** 2))) + 1e-12)
            for k in range(n_blocks)
        ],
        dtype=np.float64,
    )
    silent = block_db < -48.0

    w0_sec = max(0.0, float(whisper_words[0].get("startSec", 0.0)))
    w1_sec = min(n / SR, float(whisper_words[-1].get("endSec", n / SR)))
    w0_blk = int(w0_sec / 0.050)
    w1_blk = min(n_blocks, int(math.ceil(w1_sec / 0.050)))

    # 1. Leading dead-silence island (>= 300 ms of < -48 dB before first spoken word)
    trim_start = 0
    run = 0
    last_dead_end = -1
    for k in range(min(w0_blk, n_blocks)):
        if silent[k]:
            run += 1
            if run >= 6:
                last_dead_end = k + 1
        else:
            run = 0
    if last_dead_end > 0:
        trim_start = max(0, last_dead_end * win - int(0.040 * SR))

    # 2. Trailing dead-silence island (>= 300 ms of < -48 dB after last spoken word)
    trim_end = n
    run = 0
    for k in range(max(w1_blk, 0), n_blocks):
        if silent[k]:
            run += 1
            if run >= 6:
                dead_start_blk = k - run + 1
                trim_end = min(n, dead_start_blk * win + int(0.080 * SR))
                break
        else:
            run = 0

    # Also trim quiet room-noise tail (< -44 dB) from very end back toward last word + 0.14 s
    end_blk = min(n_blocks, trim_end // win)
    floor_blk = min(end_blk, int(math.ceil((w1_sec + 0.14) / 0.050)))
    while end_blk > floor_blk and block_db[end_blk - 1] < -44.0:
        end_blk -= 1
    trim_end = min(trim_end, max(int((w1_sec + 0.14) * SR), end_blk * win + int(0.050 * SR)))
    trim_end = max(trim_start + int(0.20 * SR), min(n, trim_end))

    if trim_start == 0 and trim_end == n:
        return stem, whisper_words, 0

    out = stem[trim_start:trim_end].copy()
    nf = min(int(0.012 * SR), len(out) // 4)
    if nf > 1:
        ramp = np.sin(np.linspace(0.0, np.pi / 2.0, nf)) ** 2
        if trim_start > 0:
            out[:nf] *= ramp
        if trim_end < n:
            out[-nf:] *= ramp[::-1]

    shift_sec = trim_start / SR
    max_sec = len(out) / SR
    shifted: list[dict[str, Any]] = []
    for w in whisper_words:
        s0 = max(0.0, min(max_sec, float(w.get("startSec", 0.0)) - shift_sec))
        s1 = max(s0, min(max_sec, float(w.get("endSec", s0)) - shift_sec))
        shifted.append({**w, "startSec": round(s0, 4), "endSec": round(s1, 4)})
    return out, shifted, trim_start


def _build_verified_spoken_words(
    script_text: str,
    whisper_words: list[dict[str, Any]],
    match_score: float,
) -> tuple[list[str], list[dict[str, Any]], str]:
    """Build the verified SPOKEN word list from Whisper's transcript so natural ad-libs are never dropped.

    Merges split contractions (e.g. `didn` + `'t` -> `didn't`), expands digits (`3` -> `three`),
    splits hyphen/em-dash compounds cleanly, and normalizes `ok` -> `okay` when the script uses `okay`.
    Returns `(spoken_words, normalized_whisper_entries, source_tag)`.
    """
    script_words = _split_clean_tokens(script_text)
    script_has_okay = "okay" in script_words

    if not whisper_words or match_score < 0.45:
        return script_words, [], "script_fallback"

    # Step 1: Merge any split contraction suffix tokens like `'t`, `'re`, `'ve`, `'ll`, `'m`, `'d`, `'s`
    merged_raw: list[dict[str, Any]] = []
    for w in whisper_words:
        raw_str = str(w.get("word", "")).strip()
        s0 = float(w.get("startSec", 0.0))
        s1 = float(w.get("endSec", s0))
        if (
            merged_raw
            and raw_str.startswith("'")
            and re.fullmatch(r"'[a-zA-Z]+[^\w]*", raw_str)
            and len(raw_str.strip(".,!?;:")) <= 4
        ):
            merged_raw[-1]["word"] = str(merged_raw[-1]["word"]).rstrip() + raw_str
            merged_raw[-1]["endSec"] = max(float(merged_raw[-1]["endSec"]), s1)
        else:
            merged_raw.append({"word": raw_str, "startSec": s0, "endSec": s1})

    # Step 2: Expand each Whisper entry into clean `[a-z']+` spoken words with proportional Whisper spans
    spoken_words: list[str] = []
    norm_entries: list[dict[str, Any]] = []
    for entry in merged_raw:
        toks = _split_clean_tokens(entry["word"])
        if not toks:
            continue
        s0 = float(entry["startSec"])
        s1 = max(s0, float(entry["endSec"]))
        k_cnt = len(toks)
        for idx, tok in enumerate(toks):
            if tok == "ok" and script_has_okay:
                tok = "okay"
            a = s0 + (s1 - s0) * (idx / k_cnt)
            b = s0 + (s1 - s0) * ((idx + 1) / k_cnt)
            spoken_words.append(tok)
            norm_entries.append({"word": tok, "startSec": a, "endSec": b})

    if not spoken_words:
        return script_words, [], "script_fallback"

    # Step 3: Preserve ALL Whisper insertions/ad-libs (e.g. "Oh,", "The"), while restoring exact
    # script spelling on 1-to-1 phonetic mishearings (e.g. "our"->"her", "ah"->"oh") so eSpeak
    # and MMS_FA receive the true intended phonemes/letters.
    matcher = difflib.SequenceMatcher(None, script_words, spoken_words, autojunk=False)
    for tag, i1, i2, j1, j2 in matcher.get_opcodes():
        if tag == "replace" and (i2 - i1) == 1 and (j2 - j1) == 1:
            spoken_words[j1] = script_words[i1]
            norm_entries[j1]["word"] = script_words[i1]

    return spoken_words, norm_entries, "whisper_verified"


def _extract_cue_slots(raw_text: str) -> list[dict[str, Any]]:
    """Find `[chuckle]` and `[laugh]` positions relative to 0-based script word indices."""
    slots: list[dict[str, Any]] = []
    word_idx = 0
    i = 0
    n = len(raw_text)
    while i < n:
        ch = raw_text[i]
        if ch == "[":
            end = raw_text.find("]", i + 1)
            if end < 0:
                break
            tag = raw_text[i + 1 : end].strip().lower()
            if tag in ("chuckle", "laugh"):
                slots.append({"cue": tag, "beforeScriptWordIdx": word_idx})
            i = end + 1
        elif ch.isalpha() or ch == "'" or ch.isdigit():
            j = i
            while j < n and (raw_text[j].isalpha() or raw_text[j] == "'" or raw_text[j].isdigit()):
                j += 1
            toks = _split_clean_tokens(raw_text[i:j])
            word_idx += len(toks)
            i = j
        else:
            i += 1
    return slots


def _map_cue_slots_to_spoken(
    script_words: list[str],
    spoken_words: list[str],
    script_slots: list[dict[str, Any]],
) -> list[dict[str, Any]]:
    """Map script-indexed `[chuckle]`/`[laugh]` slots monotonically onto the verified spoken word list."""
    if not script_slots:
        return []
    n_s, n_p = len(script_words), len(spoken_words)
    if n_s == 0 or n_p == 0:
        return [{"cue": s["cue"], "beforeWordIdx": 0} for s in script_slots]

    # LCS mapping from script word index -> spoken word index
    dp = [[0] * (n_p + 1) for _ in range(n_s + 1)]
    for i in range(n_s - 1, -1, -1):
        for j in range(n_p - 1, -1, -1):
            best = max(dp[i + 1][j], dp[i][j + 1])
            if script_words[i] == spoken_words[j]:
                best = max(best, 1 + dp[i + 1][j + 1])
            dp[i][j] = best

    s_to_p: dict[int, int] = {}
    i, j = 0, 0
    while i < n_s and j < n_p:
        if script_words[i] == spoken_words[j] and dp[i][j] == 1 + dp[i + 1][j + 1]:
            s_to_p[i] = j
            i += 1
            j += 1
        elif dp[i + 1][j] >= dp[i][j + 1]:
            i += 1
        else:
            j += 1

    mapped: list[dict[str, Any]] = []
    for slot in script_slots:
        sw_idx = int(slot["beforeScriptWordIdx"])
        if sw_idx <= 0:
            # Leading laugh/chuckle sits at index 0 (before the very first spoken word)
            p_idx = 0
        elif sw_idx >= n_s:
            p_idx = n_p
        elif sw_idx in s_to_p:
            p_idx = s_to_p[sw_idx]
        else:
            # Find nearest matched script word at or after sw_idx
            after = [s_to_p[k] for k in range(sw_idx, n_s) if k in s_to_p]
            before = [s_to_p[k] + 1 for k in range(sw_idx - 1, -1, -1) if k in s_to_p]
            p_idx = after[0] if after else (before[0] if before else min(sw_idx, n_p))
        mapped.append({"cue": slot["cue"], "beforeWordIdx": int(p_idx)})
    return mapped


class MmsForcedAligner:
    """Wrapper around `torchaudio.pipelines.MMS_FA` (`with_star=True`) + `forced_align`."""

    def __init__(self, device: str = "cpu") -> None:
        import torch
        import torchaudio

        self.torch = torch
        self.bundle = torchaudio.pipelines.MMS_FA
        self.device = torch.device(device)
        self.model = self.bundle.get_model(with_star=True).to(self.device)
        self.model.eval()
        self.tokenizer = self.bundle.get_tokenizer()
        self.aligner = self.bundle.get_aligner()
        self.vocab = self.bundle.get_dict()

    def align_words(
        self,
        stem_48k: np.ndarray,
        spoken_words: list[str],
        star_before_indices: set[int],
        rms_env: np.ndarray | None = None,
        whisper_entries: list[dict[str, Any]] | None = None,
    ) -> tuple[list[tuple[int, int]], list[float]]:
        """Align `spoken_words` against `stem_48k`, inserting `*` wildcards at start, end, and cue slots.

        Also detects any CTC internal-silence split word (>= 200 ms of < 0.018 RMS strictly inside
        one word span) and locally re-aligns that word inside its Whisper-anchored acoustic island.
        Returns `(raw_spans_48k, word_confidence_scores)`.
        """
        n_samples = len(stem_48k)
        if not spoken_words or n_samples <= 0:
            return [], []

        # Exact integer 3:1 decimation: 48000 Hz -> 16000 Hz (zero fractional drift!)
        wav16 = resample_poly(stem_48k, 1, 3).astype(np.float32)
        if len(wav16) < 400:
            wav16 = np.pad(wav16, (0, 400 - len(wav16)))

        waveform = self.torch.from_numpy(wav16).unsqueeze(0).to(self.device)
        with self.torch.inference_mode():
            emission, _ = self.model(waveform)
        emission = emission[0].detach().cpu()  # (T_frames, 29)
        n_frames = int(emission.shape[0])
        if n_frames <= 0:
            raise RuntimeError("MMS_FA produced empty emission")

        # Build CTC item sequence with `<star>` wildcards at start, end, and requested cue/pause slots
        items: list[str] = ["*"]
        word_item_positions: list[int] = []
        clean_words: list[str] = []
        for idx, w in enumerate(spoken_words):
            if idx > 0 and idx in star_before_indices and items[-1] != "*":
                items.append("*")
            clean_w = "".join(ch for ch in w.lower() if ch in self.vocab and ch not in ("-", "*"))
            if not clean_w:
                clean_w = "a"
            clean_words.append(clean_w)
            word_item_positions.append(len(items))
            items.append(clean_w)
        if items[-1] != "*":
            items.append("*")

        tokens = self.tokenizer(items)
        token_spans = self.aligner(emission, tokens)

        ratio = n_samples / float(n_frames)
        raw_spans: list[tuple[int, int]] = []
        scores: list[float] = []
        for pos in word_item_positions:
            spans = token_spans[pos]
            on = max(0, min(n_samples - 1, int(round(spans[0].start * ratio))))
            rel = max(on + 1, min(n_samples, int(round(spans[-1].end * ratio))))
            mean_sc = float(sum(s.score for s in spans) / max(1, len(spans)))
            raw_spans.append((on, rel))
            scores.append(round(mean_sc, 4))

        # Local repair for any single word that CTC accidentally bridged across an internal silence gap
        if rms_env is not None and len(rms_env) > 0:
            n_hops = len(rms_env)
            for k in range(len(raw_spans)):
                on, rel = raw_spans[k]
                h0 = max(0, int(on / HOP_SAMPLES))
                h1 = min(n_hops, int(math.ceil(rel / HOP_SAMPLES)))
                best_sil, cur_sil = 0, 0
                for h in range(h0, h1):
                    if rms_env[h] < 0.018:
                        cur_sil += 1
                        best_sil = max(best_sil, cur_sil)
                    else:
                        cur_sil = 0
                if best_sil < 20:  # < 200 ms internal silence -> healthy single word
                    continue

                left_lim = raw_spans[k - 1][1] if k > 0 else 0
                right_lim = raw_spans[k + 1][0] if k + 1 < len(raw_spans) else n_samples
                if whisper_entries is not None and len(whisper_entries) == len(raw_spans):
                    w_s0 = int(round(float(whisper_entries[k]["startSec"]) * SR))
                    w_s1 = int(round(float(whisper_entries[k]["endSec"]) * SR))
                    lo = max(left_lim, w_s0 - int(0.14 * SR))
                    hi = min(right_lim, w_s1 + int(0.32 * SR))
                else:
                    lo, hi = left_lim, right_lim
                if hi - lo < int(0.08 * SR):
                    continue

                # Restrict to the strongest contiguous vocal island inside [lo, hi]
                lh0 = max(0, int(lo / HOP_SAMPLES))
                lh1 = min(n_hops, int(math.ceil(hi / HOP_SAMPLES)))
                islands: list[tuple[int, int, float]] = []
                i_start = -1
                i_energy = 0.0
                for h in range(lh0, lh1):
                    if rms_env[h] >= 0.024:
                        if i_start < 0:
                            i_start = h
                            i_energy = float(rms_env[h])
                        else:
                            i_energy += float(rms_env[h])
                    elif i_start >= 0:
                        islands.append((i_start, h, i_energy))
                        i_start = -1
                        i_energy = 0.0
                if i_start >= 0:
                    islands.append((i_start, lh1, i_energy))

                if islands:
                    # Merge closely spaced sub-islands (<= 80 ms dip inside a word/diphthong like "wow")
                    merged_isl: list[list[Any]] = []
                    for a_h, b_h, en in islands:
                        if merged_isl and (a_h - merged_isl[-1][1]) <= 8:
                            merged_isl[-1][1] = b_h
                            merged_isl[-1][2] += en
                        else:
                            merged_isl.append([a_h, b_h, en])
                    # Pick the highest-energy vocal island in the Whisper-anchored region
                    best_i0, best_i1, _ = max(merged_isl, key=lambda x: x[2])
                    isl_lo = max(left_lim, best_i0 * HOP_SAMPLES)
                    isl_hi = min(right_lim, best_i1 * HOP_SAMPLES)
                    f0 = max(0, int(math.floor(isl_lo / ratio)) - 1)
                    f1 = min(n_frames, int(math.ceil(isl_hi / ratio)) + 1)
                    local_toks = self.tokenizer(["*", clean_words[k], "*"])
                    if f1 - f0 >= len(clean_words[k]) + 3:
                        try:
                            loc_spans = self.aligner(emission[f0:f1], local_toks)[1]
                            loc_on = max(left_lim, min(isl_lo, int(round((f0 + loc_spans[0].start) * ratio))))
                            loc_rel = min(right_lim, max(isl_hi, int(round((f0 + loc_spans[-1].end) * ratio))))
                            loc_sc = float(sum(s.score for s in loc_spans) / max(1, len(loc_spans)))
                            if loc_rel > loc_on:
                                raw_spans[k] = (loc_on, loc_rel)
                                scores[k] = round(max(scores[k], loc_sc), 4)
                                continue
                        except Exception:
                            pass
                    if isl_hi > isl_lo:
                        raw_spans[k] = (isl_lo, isl_hi)

        return raw_spans, scores


def _align_whisper_fallback(
    spoken_words: list[str],
    whisper_entries: list[dict[str, Any]],
    n_samples: int,
) -> tuple[list[tuple[int, int]], list[float]]:
    """Fallback alignment using Whisper word spans if MMS_FA weights are unavailable offline."""
    n_w = len(spoken_words)
    if n_w == 0 or n_samples <= 0:
        return [], []
    if len(whisper_entries) == n_w:
        spans: list[tuple[int, int]] = []
        for e in whisper_entries:
            on = max(0, min(n_samples - 1, int(round(SR * float(e["startSec"])))))
            rel = max(on + 1, min(n_samples, int(round(SR * float(e["endSec"])))))
            spans.append((on, rel))
        return spans, [0.5] * n_w
    # Uniform monotonic fallback if Whisper words were skipped
    step = n_samples / float(n_w)
    spans = [
        (int(round(k * step)), max(int(round(k * step)) + 1, int(round((k + 1) * step))))
        for k in range(n_w)
    ]
    return spans, [0.25] * n_w


def _pad_and_clamp_word_spans(
    raw_spans: list[tuple[int, int]],
    n_samples: int,
    pad_pre: int = PAD_PRE_SAMPLES,
    pad_post: int = PAD_POST_SAMPLES,
    min_width: int = MIN_WORD_SAMPLES,
) -> list[tuple[int, int]]:
    """Pad raw acoustic word spans (-20 ms / +30 ms), clamp to neighbors, and enforce >= 55 ms width.

    Guarantees strict non-overlapping monotonicity `0 <= prev_rel <= onset < release <= n_samples`
    so `speech.nim:fitWords`, `soundingSpan`, `refineWord`, `contactAt`, and `speechSupport`
    receive clean, accurately bounded word windows.
    """
    n_w = len(raw_spans)
    if n_w == 0 or n_samples <= 0:
        return []

    # Step 1: Ensure raw spans themselves are strictly monotonic before padding
    clean_raw: list[list[int]] = []
    for k, (on, rel) in enumerate(raw_spans):
        on = max(0, min(n_samples - 1, int(on)))
        rel = max(on + 1, min(n_samples, int(rel)))
        if clean_raw and on < clean_raw[-1][1]:
            mid = (clean_raw[-1][1] + on) // 2
            clean_raw[-1][1] = max(clean_raw[-1][0] + 1, mid)
            on = clean_raw[-1][1]
            rel = max(on + 1, rel)
        clean_raw.append([on, rel])

    # Step 2: Apply edge padding (-20 ms / +30 ms), clamped to midpoints between neighbors
    padded: list[list[int]] = []
    for k, (on, rel) in enumerate(clean_raw):
        p_on = max(0, on - pad_pre)
        p_rel = min(n_samples, rel + pad_post)
        padded.append([p_on, p_rel])

    for k in range(n_w - 1):
        if padded[k][1] > padded[k + 1][0]:
            # Split cleanly at the acoustic midpoint between raw_rel[k] and raw_on[k+1]
            boundary = (clean_raw[k][1] + clean_raw[k + 1][0]) // 2
            boundary = max(padded[k][0] + 1, min(padded[k + 1][1] - 1, boundary))
            padded[k][1] = boundary
            padded[k + 1][0] = boundary

    # Step 3: Enforce minimum word window width >= 55 ms wherever neighbor slack allows
    for k in range(n_w):
        w_len = padded[k][1] - padded[k][0]
        if w_len < min_width:
            need = min_width - w_len
            left_bound = padded[k - 1][1] if k > 0 else 0
            right_bound = padded[k + 1][0] if k + 1 < n_w else n_samples
            left_slack = max(0, padded[k][0] - left_bound)
            right_slack = max(0, right_bound - padded[k][1])
            grow_left = min(left_slack, need // 2)
            grow_right = min(right_slack, need - grow_left)
            rem = need - grow_left - grow_right
            if rem > 0:
                extra_left = min(left_slack - grow_left, rem)
                grow_left += extra_left
                rem -= extra_left
            if rem > 0:
                extra_right = min(right_slack - grow_right, rem)
                grow_right += extra_right
            padded[k][0] -= grow_left
            padded[k][1] += grow_right

    # Step 4: Final strict monotonic non-overlapping guarantee for `speech.nim:fitWords`
    for k in range(n_w):
        min_on = padded[k - 1][1] if k > 0 else 0
        rem = n_w - k - 1
        max_rel = n_samples - rem
        if padded[k][0] < min_on:
            padded[k][0] = min_on
        if padded[k][0] >= max_rel:
            padded[k][0] = max(min_on, max_rel - 1)
        if padded[k][1] <= padded[k][0]:
            padded[k][1] = min(max_rel, padded[k][0] + 1)
        if padded[k][1] > max_rel:
            padded[k][1] = max_rel

    for k in range(n_w - 2, -1, -1):
        if padded[k][1] > padded[k + 1][0]:
            padded[k][1] = padded[k + 1][0]
        if padded[k][0] >= padded[k][1]:
            padded[k][0] = max(0, padded[k][1] - 1)

    return [(s[0], s[1]) for s in padded]


def _compute_20ms_rms(stem: np.ndarray) -> np.ndarray:
    """Absolute 20 ms RMS envelope sampled at 10 ms hop."""
    n = len(stem)
    n_hops = max(1, (n - 1) // HOP_SAMPLES + 1) if n > 0 else 0
    rms = np.zeros(n_hops, dtype=np.float64)
    half = HOP_SAMPLES // 2
    for k in range(n_hops):
        a = max(0, k * HOP_SAMPLES - half)
        b = min(n, k * HOP_SAMPLES + HOP_SAMPLES + half)
        seg = stem[a:b]
        rms[k] = float(np.sqrt(np.mean(seg * seg))) if len(seg) > 0 else 0.0
    return rms


def _detect_puffs_in_span(
    loud_norm: np.ndarray,
    span_start_sec: float,
    span_end_sec: float,
    least: float,
    strength_scale: float = 1.0,
    min_active_sec: float = 0.055,
) -> list[tuple[float, float, float, float]]:
    """Detect separate acoustic laugh/chuckle expulsions strictly inside `[span_start_sec, span_end_sec]`.

    Uses the peak-and-dip valley splitter from `src/sculpt/voicetake.nim:puffs`, clamping every
    output puff strictly inside `[span_start_sec, span_end_sec]` so it never intrudes on spoken words.
    """
    if span_end_sec - span_start_sec < 0.08:
        return []
    k0 = max(0, int(math.ceil(span_start_sec / HOP_SEC)))
    k1 = min(len(loud_norm), int(math.floor(span_end_sec / HOP_SEC)))
    if k1 <= k0:
        return []

    raw_runs: list[tuple[float, float, float, float]] = []
    from0 = -1.0
    top = 0.0
    dip = 0.0

    def finish(at_sec: float) -> None:
        nonlocal from0
        if from0 >= 0.0 and top >= least:
            clamped_start = max(span_start_sec, from0)
            clamped_end = min(span_end_sec, at_sec)
            raw_dur = clamped_end - clamped_start
            if raw_dur >= min_active_sec:
                max_len = min(0.80, span_end_sec - clamped_start)
                if max_len >= 0.08:
                    dur = float(np.clip(raw_dur, 0.08, max_len))
                    if clamped_start + dur > span_end_sec:
                        clamped_start = max(span_start_sec, span_end_sec - dur)
                    st = float(np.clip(strength_scale * math.sqrt(top), 0.12, 1.0))
                    raw_runs.append((clamped_start, dur, st, top))
        from0 = -1.0

    for k in range(k0, k1):
        t = k * HOP_SEC
        v = float(loud_norm[k])
        if from0 < 0.0:
            if v >= 0.5 * least:
                from0 = t
                top = v
                dip = v
        elif v < 0.5 * least:
            finish(t)
        else:
            dip = min(dip, v)
            if v > top:
                if dip >= 0.5 * top:
                    dip = v
                top = v
            if dip < 0.5 * top and v > 2.0 * dip and v >= least:
                finish(t)
                from0 = t
                top = v
                dip = v
    finish(min(span_end_sec, k1 * HOP_SEC))

    merged: list[list[float]] = []
    for onset, dur, st, peak_v in raw_runs:
        if merged and onset < merged[-1][0] + merged[-1][1]:
            new_len = onset - merged[-1][0]
            if new_len < 0.08:
                max_len = min(0.80, span_end_sec - merged[-1][0])
                merged[-1][1] = float(np.clip(onset + dur - merged[-1][0], 0.08, max_len))
                merged[-1][2] = max(merged[-1][2], st)
                merged[-1][3] = max(merged[-1][3], peak_v)
                continue
            merged[-1][1] = new_len
        merged.append([onset, dur, st, peak_v])

    # Final strict containment inside [span_start_sec, span_end_sec]
    final: list[tuple[float, float, float, float]] = []
    for onset, dur, st, peak_v in merged:
        if onset < span_start_sec:
            onset = span_start_sec
        if onset + dur > span_end_sec:
            dur = span_end_sec - onset
        if dur >= 0.08:
            final.append((onset, dur, st, peak_v))
    return final


def _extract_line_laugh_puffs(
    stem: np.ndarray,
    rms_env: np.ndarray,
    word_spans: list[tuple[int, int]],
    cue_slots: list[dict[str, Any]],
    speaker: str,
    line_id: str,
    line_start_sec: float,
    guard_sec: float = LAUGH_WORD_GUARD_SEC,
) -> list[dict[str, Any]]:
    """Detect acoustic laugh/chuckle puffs strictly inside guarded non-word gaps (>= 20 ms from spoken words)."""
    dur_sec = len(stem) / SR
    top_rms = float(np.max(rms_env)) if len(rms_env) > 0 else 0.0
    loud_norm = rms_env / top_rms if top_rms > 1e-6 else rms_env
    puffs: list[dict[str, Any]] = []

    # Build all guarded non-word gaps indexed by slot position `0..len(word_spans)`
    def guarded_gap(slot_idx: int) -> tuple[float, float]:
        if not word_spans:
            return 0.0, dur_sec
        if slot_idx <= 0:
            return 0.0, max(0.0, word_spans[0][0] / SR - guard_sec)
        if slot_idx >= len(word_spans):
            return min(dur_sec, word_spans[-1][1] / SR + guard_sec), dur_sec
        g0 = word_spans[slot_idx - 1][1] / SR + guard_sec
        g1 = word_spans[slot_idx][0] / SR - guard_sec
        return g0, g1

    visited_slots: set[int] = set()
    for slot in cue_slots:
        cue = slot["cue"]
        w_idx = int(slot["beforeWordIdx"])
        visited_slots.add(w_idx)
        g0, g1 = guarded_gap(w_idx)
        if g1 - g0 < 0.08:
            continue

        least = 0.10 if cue == "chuckle" else 0.12
        scale = 1.00 if cue == "laugh" else 0.80
        detected = _detect_puffs_in_span(
            loud_norm, g0, g1, least=least, strength_scale=scale, min_active_sec=0.055
        )
        if not detected and (g1 - g0) >= 0.10:
            # Gentle slot-centered fallback ONLY if the guarded non-word gap has audible breath/chuckle energy
            k0 = max(0, int(math.floor(g0 / HOP_SEC)))
            k1 = min(len(rms_env), int(math.ceil(g1 / HOP_SEC)))
            gap_peak = float(np.max(rms_env[k0:k1])) if k1 > k0 else 0.0
            if gap_peak >= 0.015:
                avail = g1 - g0
                dur = float(np.clip(0.65 * avail, 0.08, min(0.36, avail)))
                mid = g0 + 0.5 * (avail - dur)
                strength = 0.38 if cue == "laugh" else 0.26
                detected = [(mid, dur, strength, strength * strength)]

        for local_onset, len_sec, strength, _peak_v in detected:
            puffs.append(
                {
                    "speaker": speaker,
                    "lineId": line_id,
                    "cue": cue,
                    "localOnsetSec": round(local_onset, 4),
                    "onsetSec": round(line_start_sec + local_onset, 4),
                    "lenSec": round(float(np.clip(len_sec, 0.08, 0.80)), 4),
                    "strength": round(float(np.clip(strength, 0.12, 1.0)), 4),
                }
            )

    # Also catch genuine unscripted laugh/chuckle bursts in other guarded non-word gaps on laugh/chuckle lines
    # (e.g., if Gemini carried a chuckle past the first word or added a trailing chuckle after a [laugh] line)
    if cue_slots:
        primary_cue = "laugh" if any(s["cue"] == "laugh" for s in cue_slots) else "chuckle"
        for slot_idx in range(len(word_spans) + 1):
            if slot_idx in visited_slots:
                continue
            g0, g1 = guarded_gap(slot_idx)
            if g1 - g0 < 0.14:
                continue
            k0 = max(0, int(math.ceil(g0 / HOP_SEC)))
            k1 = min(len(rms_env), int(math.floor(g1 / HOP_SEC)))
            if k1 <= k0:
                continue
            # Require clear voiced/laugh burst energy (>= 0.040 RMS) so soft inhales aren't flagged as laughs
            if float(np.max(rms_env[k0:k1])) < 0.040:
                continue
            detected = _detect_puffs_in_span(
                loud_norm, g0, g1, least=0.16, strength_scale=0.85, min_active_sec=0.075
            )
            for local_onset, len_sec, strength, _peak_v in detected:
                puffs.append(
                    {
                        "speaker": speaker,
                        "lineId": line_id,
                        "cue": primary_cue,
                        "localOnsetSec": round(local_onset, 4),
                        "onsetSec": round(line_start_sec + local_onset, 4),
                        "lenSec": round(float(np.clip(len_sec, 0.08, 0.80)), 4),
                        "strength": round(float(np.clip(strength, 0.12, 1.0)), 4),
                    }
                )

    puffs.sort(key=lambda p: p["localOnsetSec"])
    return puffs


def _validate_fitwords(phones: list[list[Any]], windows: list[list[int]], duration: int) -> None:
    """Verify every precondition checked by `src/sculpt/speech.nim:fitWords`."""
    if not windows or duration <= 0:
        raise ValueError("fitWords: expected non-empty windows and positive duration")
    prev_p = -1
    for t, sym in phones:
        if t < 0 or t < prev_p or not sym:
            raise ValueError(f"fitWords: invalid phone ({t}, {sym!r})")
        prev_p = t
    cursor = 0
    src = 0
    dst = 0
    for idx, (first, past, onset, release) in enumerate(windows):
        if first < src or past <= first or onset < dst or release <= onset or release > duration:
            raise ValueError(f"fitWords: invalid/overlapping window #{idx}: {(first, past, onset, release)}")
        while cursor < len(phones) and phones[cursor][0] < first:
            cursor += 1
        if cursor >= len(phones) or phones[cursor][0] >= past:
            raise ValueError(f"fitWords: missing rehearsal phone in window #{idx}: {(first, past)}")
        while cursor < len(phones) and phones[cursor][0] < past:
            cursor += 1
        src = past
        dst = release


def _enforce_speaker_puff_separation(puffs: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """Guarantee per-speaker puffs are strictly ordered and non-overlapping for `laughter.chuckle`."""
    by_spk: dict[str, list[dict[str, Any]]] = {}
    for p in sorted(puffs, key=lambda x: (x["onsetSec"], x["speaker"])):
        by_spk.setdefault(p["speaker"], []).append(dict(p))

    cleaned: list[dict[str, Any]] = []
    for _spk, items in by_spk.items():
        out_spk: list[dict[str, Any]] = []
        for p in items:
            if out_spk:
                prev = out_spk[-1]
                prev_end = prev["onsetSec"] + prev["lenSec"]
                if p["onsetSec"] < prev_end + 0.002:
                    gap = p["onsetSec"] - prev["onsetSec"]
                    if gap >= 0.084:
                        prev["lenSec"] = round(min(0.80, gap - 0.002), 4)
                    else:
                        merged_end = max(prev_end, p["onsetSec"] + p["lenSec"])
                        prev["lenSec"] = round(float(np.clip(merged_end - prev["onsetSec"], 0.08, 0.80)), 4)
                        prev["strength"] = round(max(prev["strength"], p["strength"]), 4)
                        continue
            out_spk.append(p)
        cleaned.extend(out_spk)
    cleaned.sort(key=lambda x: (x["onsetSec"], x["speaker"]))
    return cleaned


def _audit_line_lipsync(
    line_id: str,
    rms_env: np.ndarray,
    spoken_words: list[str],
    word_spans: list[tuple[int, int]],
    line_puffs: list[dict[str, Any]],
    active_rms: float,
    peak: float,
) -> dict[str, Any]:
    """Automated Orphaned-Speech, Ghost-Word & Laugh-Collision QA Gate for a single line."""
    n_hops = len(rms_env)
    covered = np.zeros(n_hops, dtype=bool)

    # Mark hops covered by spoken words (+-30 ms acoustic articulation halo)
    for on, rel in word_spans:
        k0 = max(0, int(math.floor((on / SR - 0.030) / HOP_SEC)))
        k1 = min(n_hops, int(math.ceil((rel / SR + 0.030) / HOP_SEC)))
        covered[k0:k1] = True

    # Mark hops covered by detected laugh/chuckle puffs (+-30 ms halo)
    for p in line_puffs:
        p0 = float(p["localOnsetSec"])
        p1 = p0 + float(p["lenSec"])
        k0 = max(0, int(math.floor((p0 - 0.030) / HOP_SEC)))
        k1 = min(n_hops, int(math.ceil((p1 + 0.030) / HOP_SEC)))
        covered[k0:k1] = True

    # 1. Orphaned speech islands: uncovered voiced energy >= 0.045 RMS lasting >= 120 ms (12 hops)
    orphans: list[dict[str, Any]] = []
    run_start = -1
    run_peak = 0.0
    for k in range(n_hops):
        if (not covered[k]) and rms_env[k] >= 0.045:
            if run_start < 0:
                run_start = k
                run_peak = float(rms_env[k])
            else:
                run_peak = max(run_peak, float(rms_env[k]))
        else:
            if run_start >= 0:
                dur_ms = (k - run_start) * 10
                if dur_ms >= 120:
                    orphans.append(
                        {
                            "startSec": round(run_start * HOP_SEC, 3),
                            "endSec": round(k * HOP_SEC, 3),
                            "durMs": dur_ms,
                            "peakRms": round(run_peak, 4),
                        }
                    )
                run_start = -1
                run_peak = 0.0
    if run_start >= 0 and (n_hops - run_start) * 10 >= 120:
        orphans.append(
            {
                "startSec": round(run_start * HOP_SEC, 3),
                "endSec": round(n_hops * HOP_SEC, 3),
                "durMs": (n_hops - run_start) * 10,
                "peakRms": round(run_peak, 4),
            }
        )

    # 2. Ghost words (sitting over pure silence) & split words (internal silence >= 220 ms)
    ghosts: list[dict[str, Any]] = []
    split_words: list[dict[str, Any]] = []
    narrow_words: list[dict[str, Any]] = []
    for w_txt, (on, rel) in zip(spoken_words, word_spans, strict=True):
        k0 = max(0, int(math.floor((on / SR) / HOP_SEC)))
        k1 = min(n_hops, max(k0 + 1, int(math.ceil((rel / SR) / HOP_SEC))))
        w_peak = float(np.max(rms_env[k0:k1])) if k1 > k0 else 0.0
        w_ms = round((rel - on) * 1000.0 / SR, 1)
        if w_peak < 0.015:
            ghosts.append(
                {
                    "word": w_txt,
                    "startSec": round(on / SR, 3),
                    "endSec": round(rel / SR, 3),
                    "peakRms": round(w_peak, 4),
                }
            )
        best_sil, cur_sil = 0, 0
        for h in range(k0, k1):
            if rms_env[h] < 0.018:
                cur_sil += 1
                best_sil = max(best_sil, cur_sil)
            else:
                cur_sil = 0
        if best_sil >= 22:
            split_words.append(
                {
                    "word": w_txt,
                    "startSec": round(on / SR, 3),
                    "endSec": round(rel / SR, 3),
                    "internalSilenceMs": best_sil * 10,
                }
            )
        if w_ms < 54.5:
            narrow_words.append({"word": w_txt, "widthMs": w_ms})

    # 3. Laugh-vs-word collision check (strictly >= 19 ms clearance)
    collisions: list[dict[str, Any]] = []
    for p in line_puffs:
        p0 = float(p["localOnsetSec"])
        p1 = p0 + float(p["lenSec"])
        for w_txt, (on, rel) in zip(spoken_words, word_spans, strict=True):
            w0, w1 = on / SR, rel / SR
            if p0 < w1 + 0.019 and p1 > w0 - 0.019:
                collisions.append(
                    {
                        "puff": [round(p0, 3), round(p1, 3)],
                        "word": w_txt,
                        "wordSpan": [round(w0, 3), round(w1, 3)],
                    }
                )

    rms_ok = 0.085 <= active_rms <= 0.155
    peak_ok = peak <= SOFT_CAP_CEILING + 0.005
    passed = (
        (len(orphans) == 0)
        and (len(ghosts) == 0)
        and (len(split_words) == 0)
        and (len(collisions) == 0)
        and rms_ok
        and peak_ok
    )

    return {
        "lineId": line_id,
        "passed": passed,
        "activeRms": round(active_rms, 4),
        "peak": round(peak, 4),
        "orphanIslands": orphans,
        "ghostWords": ghosts,
        "splitWords": split_words,
        "narrowWords": narrow_words,
        "laughCollisions": collisions,
    }


def _find_word_time(row: dict[str, Any], target_word: str) -> tuple[float, float] | None:
    """Look up absolute `(startSec, endSec)` of `target_word` inside a scored line row."""
    t = _norm_tok(target_word)
    for w in row.get("words", []):
        if _norm_tok(str(w.get("word", ""))) == t:
            return float(w["startSec"]), float(w["endSec"])
    return None


def _derive_scene_timeline(rows: list[dict[str, Any]], speech_end_sec: float, final_sec: float) -> dict[str, float]:
    """Derive exact single-source staging & foley timestamps directly from real F07..F18 timestamps."""
    by_id = {r["lineId"]: r for r in rows}

    f07 = by_id.get("F07")
    f08 = by_id.get("F08")
    f10 = by_id.get("F10")
    f11 = by_id.get("F11")
    f14 = by_id.get("F14")
    f15 = by_id.get("F15")
    f18 = by_id.get("F18")

    # 1. Marcel entrance: approaches smoothly right-to-center during F07 laugh tail & 1.4 s gap,
    #    halting at tableside 180 ms before delivering F08 ("Good evening...")
    if f08 is not None:
        f08_start = float(f08["startSec"])
        f08_end = float(f08["endSec"])
        f08_dur = max(0.5, f08_end - f08_start)
        marcel_stop = round(max(0.5, f08_start - 0.18), 4)
        walk_floor = (float(f07["startSec"]) + 0.25) if f07 is not None else max(0.0, marcel_stop - 2.15)
        marcel_enter = round(max(walk_floor, marcel_stop - 2.15), 4)

        # Porcelain dessert plate touchdown right after Marcel says "Compliments of the chef..."
        chef_span = _find_word_time(f08, "chef")
        if chef_span is not None:
            touchdown = chef_span[1] + 0.06
            touchdown = max(f08_start + 0.35 * f08_dur, min(f08_end - 0.18, touchdown))
        else:
            touchdown = f08_start + 0.60 * f08_dur
        dessert_touchdown = round(touchdown, 4)
    else:
        marcel_enter = round(speech_end_sec * 0.35, 4)
        marcel_stop = round(marcel_enter + 2.15, 4)
        dessert_touchdown = round(marcel_stop + 2.0, 4)

    # 2. The 2.6-second awkward silent comedy pause (F10 end -> F11 start)
    if f10 is not None and f11 is not None:
        awkward_start = round(float(f10["endSec"]), 4)
        awkward_end = round(float(f11["startSec"]), 4)
    else:
        awkward_start = round(speech_end_sec * 0.55, 4)
        awkward_end = round(awkward_start + 2.60, 4)

    # 3. Marcel gracious nod & exit right after F14 ("Enjoy your evening.") during 2.4 s gap before F15
    if f14 is not None:
        f14_end = float(f14["endSec"])
        marcel_depart = round(f14_end + 0.25, 4)
        if f15 is not None:
            f15_start = float(f15["startSec"])
            marcel_exit = round(max(marcel_depart + 0.80, min(f15_start - 0.15, marcel_depart + 1.95)), 4)
        else:
            marcel_exit = round(min(final_sec - 0.5, marcel_depart + 1.95), 4)
    else:
        marcel_depart = round(speech_end_sec * 0.78, 4)
        marcel_exit = round(marcel_depart + 1.95, 4)

    # 4. Crisp crystal wineglass clink in the romantic post-F18 candlelit hold
    f18_end = float(f18["endSec"]) if f18 is not None else speech_end_sec
    toast_clink = round(min(final_sec - 0.85, f18_end + 0.55), 4)

    return {
        "marcelEnterSec": marcel_enter,
        "marcelStopSec": marcel_stop,
        "dessertTouchdownSec": dessert_touchdown,
        "awkwardPauseStartSec": awkward_start,
        "awkwardPauseEndSec": awkward_end,
        "awkwardPauseDurationSec": round(awkward_end - awkward_start, 4),
        "marcelDepartStartSec": marcel_depart,
        "marcelExitSec": marcel_exit,
        "toastClinkSec": toast_clink,
    }


def _find_aligned_json(source: Path) -> Path:
    preferred = source / "fullDinnerDate_aligned.json"
    if preferred.exists():
        return preferred
    candidates = sorted(source.glob("*_aligned.json"))
    if candidates:
        return candidates[0]
    raise FileNotFoundError(f"Missing aligned voice manifest in {source} (expected fullDinnerDate_aligned.json)")


def prepare(
    source: Path,
    dest: Path,
    manifest_path: Path | None = None,
    lead_sec: float = 1.20,
    min_tail_sec: float = 2.40,
    device: str = "cpu",
    allow_fallback: bool = True,
    use_mms_fa: bool = True,
) -> dict[str, Any]:
    dest.mkdir(exist_ok=True, parents=True)
    aligned_path = _find_aligned_json(source)
    aligned_doc = json.loads(aligned_path.read_text())
    beats = aligned_doc["beats"]

    # Load rawText cue annotations from full_manifest.json
    raw_by_line_id: dict[str, str] = dict(_DEFAULT_RAW_BY_LINE_ID)
    if manifest_path is None:
        for candidate in (source.parent / "full_manifest.json", source / "full_manifest.json"):
            if candidate.exists():
                manifest_path = candidate
                break
    if manifest_path is not None and manifest_path.exists():
        man = json.loads(manifest_path.read_text())
        for mb in man.get("beats", []):
            if mb.get("lineId") and mb.get("rawText"):
                raw_by_line_id[mb["lineId"]] = mb["rawText"]

    # Initialize torchaudio.pipelines.MMS_FA forced aligner
    mms_aligner: MmsForcedAligner | None = None
    aligner_name = "whisper_fallback"
    if use_mms_fa:
        try:
            mms_aligner = MmsForcedAligner(device=device)
            aligner_name = "torchaudio.MMS_FA"
            print(f"[ALIGNER] Loaded torchaudio.pipelines.MMS_FA (with_star=True) on {device}", flush=True)
        except Exception as exc:
            if not allow_fallback:
                raise RuntimeError(f"MMS_FA failed to load ({exc})") from exc
            print(
                f"[WARN] MMS_FA unavailable ({exc}); falling back to Whisper word alignment! "
                "Pre-cache weights outside sandbox with: "
                "python3 -c \"import torchaudio; torchaudio.pipelines.MMS_FA.get_model(with_star=True)\"",
                flush=True,
            )

    lib = c.CDLL("libespeak-ng.so.1")
    rate = lib.espeak_Initialize(2, 0, None, 1)
    if rate <= 0:
        raise RuntimeError("eSpeak NG unavailable (espeak_Initialize failed)")
    lib.espeak_Synth.argtypes = [
        c.c_char_p, c.c_size_t, c.c_uint, c.c_int,
        c.c_uint, c.c_uint, c.c_void_p, c.c_void_p,
    ]

    rows: list[dict[str, Any]] = []
    all_puffs: list[dict[str, Any]] = []
    qa_reports: list[dict[str, Any]] = []

    cursor = int(round(lead_sec * SR))
    last_speech_end = cursor
    prev_end_sample = cursor
    prev_pause_ms = 0
    prev_actor = ""
    prev_tail_breath_samples = 0
    prev_last_word_onset_abs = 0
    actor_last_end: dict[str, int] = {}

    try:
        with tempfile.TemporaryDirectory() as scratch:
            for i, b in enumerate(beats):
                wav_candidate = source / "lines" / Path(b["wavPath"]).name
                if not wav_candidate.exists():
                    wav_candidate = Path(b["wavPath"])
                raw_stem, sr = sf.read(wav_candidate)
                if raw_stem.ndim > 1:
                    raw_stem = np.mean(raw_stem, axis=1)
                assert sr == SR, f"Expected {SR} Hz mono WAV, got {sr} Hz in {wav_candidate}"

                # Step 1: Trim dead-silence islands (< -48 dB for >= 300 ms) BEFORE saving & BEFORE MMS_FA
                trimmed_stem, whisper_words, trim_start_samples = _trim_dead_islands(
                    np.asarray(raw_stem, dtype=np.float64), b.get("words", [])
                )

                # Step 2: Normalize active-speech RMS to 0.12 (soft peak cap 0.90) & write exact PCM_16 stem
                norm_stem, _pre_rms, _pre_peak = _normalize_active_rms(trimmed_stem)
                stem_out_path = dest / f"{i}.wav"
                sf.write(stem_out_path, norm_stem, SR, subtype="PCM_16")

                # Reload exact quantized PCM_16 waveform so MMS_FA, Nim readDelivery, and full_mix.py
                # all see bit-for-bit identical samples!
                stem, sr_chk = sf.read(stem_out_path)
                assert sr_chk == SR
                stem = np.asarray(stem, dtype=np.float64)
                n_samples = len(stem)
                rms_env = _compute_20ms_rms(stem)

                # Measure post-write active RMS & peak
                top_e = float(np.max(rms_env)) if len(rms_env) > 0 else 0.0
                act_mask = rms_env >= max(1e-4, 0.14 * top_e)
                active_rms = float(np.sqrt(np.mean(rms_env[act_mask] ** 2))) if np.any(act_mask) else 0.0
                peak_amp = float(np.max(np.abs(stem))) if n_samples > 0 else 0.0

                role = b["actorId"].lower()
                line_id = b.get("lineId", f"F{i + 1:02d}")
                raw_text = raw_by_line_id.get(line_id, b["text"])
                script_words = _split_clean_tokens(b["text"])

                # Step 3: Verified SPOKEN word list from Whisper + cue slot mapping
                spoken_words, norm_whisper, word_source = _build_verified_spoken_words(
                    b["text"], whisper_words, float(b.get("matchScore", 1.0))
                )
                script_cue_slots = _extract_cue_slots(raw_text)
                cue_slots = _map_cue_slots_to_spoken(script_words, spoken_words, script_cue_slots)

                # Insert `<star>` wildcards at start, end, every cue slot, AND any >= 0.25 s internal pause
                star_before: set[int] = {int(s["beforeWordIdx"]) for s in cue_slots if 0 < int(s["beforeWordIdx"]) < len(spoken_words)}
                if len(norm_whisper) == len(spoken_words):
                    for k in range(1, len(norm_whisper)):
                        gap_s = float(norm_whisper[k]["startSec"]) - float(norm_whisper[k - 1]["endSec"])
                        if gap_s >= 0.25:
                            star_before.add(k)

                # Step 4: CTC MMS_FA Forced Alignment on the exact saved `0.wav..17.wav`
                line_aligner = aligner_name
                if mms_aligner is not None:
                    try:
                        raw_spans, token_scores = mms_aligner.align_words(
                            stem,
                            spoken_words,
                            star_before,
                            rms_env=rms_env,
                            whisper_entries=norm_whisper,
                        )
                    except Exception as exc:
                        print(f"  [WARN] {line_id} MMS_FA alignment error ({exc}); using Whisper fallback", flush=True)
                        raw_spans, token_scores = _align_whisper_fallback(spoken_words, norm_whisper, n_samples)
                        line_aligner = "whisper_fallback"
                else:
                    raw_spans, token_scores = _align_whisper_fallback(spoken_words, norm_whisper, n_samples)

                # Step 5: Pad (-20 ms / +30 ms), clamp to neighbors, enforce >= 55 ms width
                word_spans = _pad_and_clamp_word_spans(raw_spans, n_samples)

                # Step 6: Schedule line on the master 48 kHz timeline
                req_overlap_ms = int(b.get("overlapMs", 0))
                if i == 0:
                    start = cursor
                elif req_overlap_ms > 0 and prev_pause_ms < 500 and role != prev_actor:
                    # True overlapping banter: overlap into end of previous line's trailing breath/tail
                    # without ever cutting ahead of the previous speaker's final word onset.
                    ov_samples = int(round(req_overlap_ms * 48)) + min(
                        int(0.12 * SR), max(0, prev_tail_breath_samples - int(0.06 * SR))
                    )
                    start = max(prev_last_word_onset_abs, prev_end_sample - ov_samples)
                else:
                    # Preserve exact scripted pauseAfterMs (especially 1.4 s, 2.6 s, 2.4 s dramatic pauses!)
                    start = cursor

                # Guarantee same-speaker lines never overlap (dialoguePlan precondition in Nim)
                if role in actor_last_end:
                    start = max(start, actor_last_end[role] + int(0.060 * SR))

                end_sample = start + n_samples
                last_speech_end = max(last_speech_end, end_sample)
                cur_pause_ms = int(b.get("pauseAfterMs", 180))
                cursor = end_sample + int(round(cur_pause_ms * 48))

                prev_end_sample = end_sample
                prev_pause_ms = cur_pause_ms
                prev_actor = role
                actor_last_end[role] = end_sample
                if word_spans:
                    prev_tail_breath_samples = max(0, n_samples - word_spans[-1][1])
                    prev_last_word_onset_abs = start + word_spans[-1][0]
                else:
                    prev_tail_breath_samples = 0
                    prev_last_word_onset_abs = start

                # Step 7: Smooth 25 ms RMS levels at 10 ms hop (`len == (n_samples - 1) // 480 + 1` for speech.nim)
                levels = [
                    round(float(min(1.0, stem[max(0, t - 600) : t + 600].std())), 5)
                    for t in range(0, n_samples, HOP_SAMPLES)
                ]

                # Step 8: eSpeak NG rehearsal phones on the EXACT spoken_words list -> WordWindows
                cue = record(lib, rate, role, i, "en-us", ", ".join(spoken_words), Path(scratch))
                starts = [int(w["tick"]) for w in cue["words"]]
                phones = [[int(p["tick"]), str(p["symbol"])] for p in cue["phones"] if p["symbol"]]

                windows: list[list[int]] = []
                for a, z, (on, rel) in zip(starts, starts[1:] + [int(cue["samples"])], word_spans, strict=True):
                    end = next((t for t, s in phones if a < t < z and s.startswith("_")), z)
                    if not any(a <= t < end for t, _s in phones):
                        end = z
                    windows.append([a, end, on, rel])

                _validate_fitwords(phones, windows, n_samples)

                # Step 9: Detect laughPuffs strictly inside guarded non-word gaps (>= 20 ms from spoken words)
                line_puffs = _extract_line_laugh_puffs(
                    stem=stem,
                    rms_env=rms_env,
                    word_spans=word_spans,
                    cue_slots=cue_slots,
                    speaker=role,
                    line_id=line_id,
                    line_start_sec=start / SR,
                    guard_sec=LAUGH_WORD_GUARD_SEC,
                )
                all_puffs.extend(line_puffs)

                # Step 10: Automated Orphaned-Speech & Ghost-Word QA Gate
                qa = _audit_line_lipsync(
                    line_id=line_id,
                    rms_env=rms_env,
                    spoken_words=spoken_words,
                    word_spans=word_spans,
                    line_puffs=line_puffs,
                    active_rms=active_rms,
                    peak=peak_amp,
                )
                qa["aligner"] = line_aligner
                qa["wordSource"] = word_source
                qa["meanTokenScore"] = round(float(np.mean(token_scores)) if token_scores else 0.0, 4)
                qa["trimStartMs"] = round(trim_start_samples * 1000.0 / SR, 1)
                qa_reports.append(qa)

                default_pan = -0.26 if role == "lucas" else (0.26 if role == "claire" else 0.04)
                default_prox = 0.84 if role == "marcel" else 0.88
                rows.append(
                    {
                        "index": i,
                        "lineId": line_id,
                        "role": role,
                        "actorId": b["actorId"],
                        "wavFile": f"{i}.wav",
                        "wavPath": str(wav_candidate.resolve()),
                        "start": start,
                        "samples": n_samples,
                        "startSec": round(start / SR, 4),
                        "endSec": round(end_sample / SR, 4),
                        "durationSec": round(n_samples / SR, 4),
                        "pan": float(b.get("pan", default_pan)),
                        "proximity": float(b.get("proximity", default_prox)),
                        "text": b["text"],
                        "rawText": raw_text,
                        "transcript": b.get("transcript", b["text"]),
                        "matchScore": float(b.get("matchScore", 1.0)),
                        "aligner": line_aligner,
                        "wordSource": word_source,
                        "activeRms": round(active_rms, 4),
                        "peak": round(peak_amp, 4),
                        "levels": levels,
                        "phones": phones,
                        "windows": windows,
                        "words": [
                            {
                                "word": w_txt,
                                "startSec": round(start / SR + on / SR, 4),
                                "endSec": round(start / SR + rel / SR, 4),
                                "localStartSec": round(on / SR, 4),
                                "localEndSec": round(rel / SR, 4),
                                "score": sc,
                            }
                            for w_txt, (on, rel), sc in zip(spoken_words, word_spans, token_scores, strict=True)
                        ],
                        "laughPuffs": line_puffs,
                        "qa": qa,
                    }
                )
    finally:
        lib.espeak_Terminate()

    cleaned_puffs = _enforce_speaker_puff_separation(all_puffs)
    puffs_by_speaker: dict[str, list[dict[str, Any]]] = {"lucas": [], "claire": [], "marcel": []}
    for p in cleaned_puffs:
        puffs_by_speaker.setdefault(p["speaker"], []).append(
            {
                "onsetSec": p["onsetSec"],
                "lenSec": p["lenSec"],
                "strength": p["strength"],
                "cue": p["cue"],
                "lineId": p["lineId"],
            }
        )

    speech_end_sec = last_speech_end / SR
    natural_total_sec = max(cursor / SR, speech_end_sec + min_tail_sec)
    final_sec = math.ceil(natural_total_sec * FPS) / FPS
    frames = int(round(final_sec * FPS))
    total_samples = frames * SAMPLES_PER_FRAME
    hold_end_sec = round(final_sec - speech_end_sec, 4)

    timeline = _derive_scene_timeline(rows, speech_end_sec, final_sec)
    all_passed = all(q["passed"] for q in qa_reports)

    reading: dict[str, Any] = {
        "sceneName": aligned_doc.get("sceneName", "fullDinnerDate"),
        "space": aligned_doc.get("space", "canteen_back_table"),
        "aligner": aligner_name,
        "sampleRate": SR,
        "fps": FPS,
        "frames": frames,
        "samples": total_samples,
        "durationSec": round(total_samples / SR, 4),
        "naturalDurationSec": round(natural_total_sec, 4),
        "leadSec": round(lead_sec, 4),
        "speechEndSec": round(speech_end_sec, 4),
        "tailHoldSec": hold_end_sec,
        # Single-source staging & foley cues (exposed both at top-level and under `timeline`)
        "marcelEnterSec": timeline["marcelEnterSec"],
        "marcelStopSec": timeline["marcelStopSec"],
        "dessertTouchdownSec": timeline["dessertTouchdownSec"],
        "awkwardPauseStartSec": timeline["awkwardPauseStartSec"],
        "awkwardPauseEndSec": timeline["awkwardPauseEndSec"],
        "marcelDepartStartSec": timeline["marcelDepartStartSec"],
        "marcelExitSec": timeline["marcelExitSec"],
        "toastClinkSec": timeline["toastClinkSec"],
        "timeline": timeline,
        "qaSummary": {
            "allPassed": all_passed,
            "passedLines": sum(1 for q in qa_reports if q["passed"]),
            "totalLines": len(qa_reports),
            "totalOrphanIslands": sum(len(q["orphanIslands"]) for q in qa_reports),
            "totalGhostWords": sum(len(q["ghostWords"]) for q in qa_reports),
            "totalSplitWords": sum(len(q["splitWords"]) for q in qa_reports),
            "totalLaughCollisions": sum(len(q["laughCollisions"]) for q in qa_reports),
        },
        "lines": rows,
        "laughPuffs": [
            {
                "speaker": p["speaker"],
                "lineId": p["lineId"],
                "cue": p["cue"],
                "onsetSec": p["onsetSec"],
                "lenSec": p["lenSec"],
                "strength": p["strength"],
            }
            for p in cleaned_puffs
        ],
        "laughPuffsBySpeaker": puffs_by_speaker,
    }

    out_json = dest / "reading.json"
    out_json.write_text(json.dumps(reading, indent=2) + "\n")

    print(f"=== Table for Two (Full Short) — Reading Score -> {out_json} ===")
    print(
        f"  Aligner: {aligner_name} | Edit: {reading['durationSec']:.3f}s ({frames} frames @ {FPS}fps) | "
        f"speech={lead_sec:.2f}s..{speech_end_sec:.2f}s | endHold={hold_end_sec:.2f}s"
    )
    print(
        f"  Timeline: marcelEnter={timeline['marcelEnterSec']:.2f}s -> marcelStop={timeline['marcelStopSec']:.2f}s | "
        f"dessertTouchdown={timeline['dessertTouchdownSec']:.2f}s | "
        f"awkwardPause={timeline['awkwardPauseStartSec']:.2f}s..{timeline['awkwardPauseEndSec']:.2f}s "
        f"({timeline['awkwardPauseDurationSec']:.2f}s) | "
        f"marcelDepart={timeline['marcelDepartStartSec']:.2f}s -> marcelExit={timeline['marcelExitSec']:.2f}s | "
        f"toastClink={timeline['toastClinkSec']:.2f}s"
    )
    print("  --- Per-Line Alignment & Lip-Sync QA Gate ---")
    for r in rows:
        q = r["qa"]
        status = "PASS" if q["passed"] else "FAIL"
        issues: list[str] = []
        if q["orphanIslands"]:
            issues.append(f"orphans={len(q['orphanIslands'])}:{q['orphanIslands']}")
        if q["ghostWords"]:
            issues.append(f"ghosts={len(q['ghostWords'])}:{[g['word'] for g in q['ghostWords']]}")
        if q["splitWords"]:
            issues.append(f"splits={len(q['splitWords'])}:{[s['word'] for s in q['splitWords']]}")
        if q["laughCollisions"]:
            issues.append(f"laughCollisions={len(q['laughCollisions'])}")
        issue_str = (" | " + "; ".join(issues)) if issues else ""
        print(
            f"  [{status}] {r['lineId']} {r['role']:6s} {r['startSec']:6.2f}s..{r['endSec']:6.2f}s "
            f"({r['durationSec']:4.2f}s) rms={q['activeRms']:.3f} pk={q['peak']:.2f} "
            f"w={len(r['words']):2d} puffs={len(r['laughPuffs'])} sc={q['meanTokenScore']:.2f}{issue_str}"
        )
    qs = reading["qaSummary"]
    print(
        f"  QA Gate Summary: {qs['passedLines']}/{qs['totalLines']} PASSED | "
        f"orphans={qs['totalOrphanIslands']} ghosts={qs['totalGhostWords']} "
        f"splits={qs['totalSplitWords']} laughCollisions={qs['totalLaughCollisions']} | "
        f"totalLaughPuffs={len(cleaned_puffs)}"
    )
    return reading


def main() -> None:
    ap = argparse.ArgumentParser(
        description="Align & audit 'Table for Two' (Full Short) 3-voice takes via torchaudio MMS_FA"
    )
    ap.add_argument(
        "voices_dir",
        nargs="?",
        type=Path,
        default=ROOT / "build" / "dinner_date" / "full_voices",
        help="Directory containing fullDinnerDate_aligned.json and lines/",
    )
    ap.add_argument(
        "dest_dir",
        nargs="?",
        type=Path,
        default=ROOT / "build" / "dinner_date" / "full_audio",
        help="Output directory for reading.json and normalized 0..17.wav stems",
    )
    ap.add_argument("--manifest", type=Path, default=None, help="Path to full_manifest.json for raw cue text")
    ap.add_argument("--lead-sec", type=float, default=1.20, help="Opening bistro breath before F01 (seconds)")
    ap.add_argument("--min-tail-sec", type=float, default=2.40, help="Closing candlelit hold after F18 (seconds)")
    ap.add_argument("--device", default="cpu", help="Torch device for MMS_FA (default cpu)")
    ap.add_argument("--strict-mms", action="store_true", help="Fail instead of falling back if MMS_FA cannot load")
    ap.add_argument("--no-mms-fa", action="store_true", help="Skip MMS_FA and use Whisper fallback")
    args = ap.parse_args()
    prepare(
        source=args.voices_dir,
        dest=args.dest_dir,
        manifest_path=args.manifest,
        lead_sec=args.lead_sec,
        min_tail_sec=args.min_tail_sec,
        device=args.device,
        allow_fallback=not args.strict_mms,
        use_mms_fa=not args.no_mms_fa,
    )


if __name__ == "__main__":
    main()
