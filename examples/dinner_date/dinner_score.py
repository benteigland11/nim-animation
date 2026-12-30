#!/usr/bin/env python3
"""Align dry 48 kHz takes for 'Table for Two' on one clock for Nim lip-sync, laugh-puffs, and mix.

Reads `build/dinner_date/voices/dinnerDate_aligned.json` (plus `manifest.json` for `[chuckle]`/`[laugh]`
cue positions) and each line's 48 kHz mono WAV, runs `libespeak-ng.so.1` phoneme transcription aligned
against Whisper's word windows (`WordWindow` in 48 kHz samples, following `examples/office/call_score.py`),
detects acoustic laugh/chuckle burst windows (`laughPuffs`) on `[chuckle]`/`[laugh]` slots, and emits
`build/dinner_date/audio/reading.json` alongside normalized mono stems `0.wav`..`N-1.wav`.
"""
from __future__ import annotations

import argparse
import ctypes as c
import json
import math
import re
import sys
import tempfile
from pathlib import Path
from typing import Any

import numpy as np
import soundfile as sf

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "examples" / "performance"))
from scratch import record  # noqa: E402

SR = 48000
FPS = 24
SAMPLES_PER_FRAME = SR // FPS  # 2000 samples per 24 fps frame
HOP_SEC = 0.010  # 10 ms hop for 100 Hz laugh/speech envelope (matches voicetake.nim)
HOP_SAMPLES = int(SR * HOP_SEC)  # 480 samples

# Fallback raw texts in case manifest.json is not adjacent to voices/
_DEFAULT_RAW_BY_LINE_ID = {
    "D01": "I told the host we were celebrating... [chuckle] so he gave us the best table.",
    "D02": "[chuckle] Lucas, you told him it was our anniversary— [laugh] we met last Tuesday!",
    "D03": "[laugh] Hey, it worked, didn't it?",
    "D04": "[chuckle] Best table in the room.",
}


def _norm_tok(token: str) -> str:
    return re.sub(r"[^a-z']", "", token.lower()).strip("'")


def _align_expected_to_whisper(
    expected_words: list[str],
    whisper_words: list[dict[str, Any]],
    n_samples: int,
) -> list[tuple[int, int]]:
    """Map clean script words monotonically to Whisper word `[onset, release]` spans in 48 kHz samples.

    Gracefully skips extra Whisper interjections (e.g. "Oh,") and interpolates any missing word
    while preserving strict monotonic non-overlapping `[onset, release]` spans within `[0, n_samples]`.
    """
    n_exp = len(expected_words)
    if n_exp == 0 or n_samples <= 0:
        return []

    w_norm = [_norm_tok(str(w.get("word", ""))) for w in whisper_words]
    matched: list[tuple[int, int] | None] = [None] * n_exp

    if len(whisper_words) == n_exp and all(
        expected_words[k] == w_norm[k] for k in range(n_exp)
    ):
        for k, w in enumerate(whisper_words):
            on = max(0, min(n_samples - 1, int(round(SR * float(w.get("startSec", 0.0))))))
            rel = max(on + 1, min(n_samples, int(round(SR * float(w.get("endSec", 0.0))))))
            matched[k] = (on, rel)
    else:
        # Monotonic LCS-style alignment preferring exact normalized matches
        m = len(whisper_words)
        dp = [[0] * (m + 1) for _ in range(n_exp + 1)]
        for i in range(n_exp - 1, -1, -1):
            for j in range(m - 1, -1, -1):
                best = max(dp[i + 1][j], dp[i][j + 1])
                if expected_words[i] and expected_words[i] == w_norm[j]:
                    best = max(best, 1 + dp[i + 1][j + 1])
                dp[i][j] = best
        i, j = 0, 0
        while i < n_exp and j < m:
            if expected_words[i] and expected_words[i] == w_norm[j] and dp[i][j] == 1 + dp[i + 1][j + 1]:
                w = whisper_words[j]
                on = max(0, min(n_samples - 1, int(round(SR * float(w.get("startSec", 0.0))))))
                rel = max(on + 1, min(n_samples, int(round(SR * float(w.get("endSec", 0.0))))))
                matched[i] = (on, rel)
                i += 1
                j += 1
            elif dp[i + 1][j] >= dp[i][j + 1]:
                i += 1
            else:
                j += 1

    # Fill any unmatched expected words by linear interpolation between neighboring matched anchors
    idx = 0
    while idx < n_exp:
        if matched[idx] is not None:
            idx += 1
            continue
        run_end = idx
        while run_end < n_exp and matched[run_end] is None:
            run_end += 1
        left_s = matched[idx - 1][1] if idx > 0 and matched[idx - 1] is not None else 0
        right_s = matched[run_end][0] if run_end < n_exp and matched[run_end] is not None else n_samples
        cnt = run_end - idx
        span = max(cnt, right_s - left_s)
        for k in range(cnt):
            a = left_s + (span * k) // cnt
            b = left_s + (span * (k + 1)) // cnt
            matched[idx + k] = (a, max(a + 1, b))
        idx = run_end

    # Enforce strict monotonic non-overlapping bounds within [0, n_samples]
    spans: list[list[int]] = []
    for k, item in enumerate(matched):
        assert item is not None
        on, rel = item
        min_on = spans[-1][1] if spans else 0
        rem = n_exp - k - 1
        max_rel = n_samples - rem
        if on < min_on:
            on = min_on
        if on >= max_rel:
            on = max(min_on, max_rel - 1)
        if rel <= on:
            rel = min(max_rel, on + 1)
        if rel > max_rel:
            rel = max_rel
        spans.append([on, rel])

    for k in range(n_exp - 2, -1, -1):
        if spans[k][1] > spans[k + 1][0]:
            spans[k][1] = spans[k + 1][0]
        if spans[k][0] >= spans[k][1]:
            spans[k][0] = max(0, spans[k][1] - 1)

    return [(s[0], s[1]) for s in spans]


def _compute_20ms_loudness(stem: np.ndarray) -> np.ndarray:
    """20 ms RMS envelope sampled at 10 ms hop, normalized to clip peak (matches voicetake.nim)."""
    n_hops = max(1, len(stem) // HOP_SAMPLES)
    loud = np.zeros(n_hops, dtype=np.float64)
    half = HOP_SAMPLES // 2
    for k in range(n_hops):
        a = max(0, k * HOP_SAMPLES - half)
        b = min(len(stem), k * HOP_SAMPLES + HOP_SAMPLES + half)
        seg = stem[a:b]
        loud[k] = float(np.sqrt(np.mean(seg * seg))) if len(seg) > 0 else 0.0
    top = float(np.max(loud))
    if top > 1e-6:
        loud /= top
    return loud


def _extract_cue_slots(raw_text: str) -> list[dict[str, Any]]:
    """Find `[chuckle]` and `[laugh]` positions relative to 0-based spoken word indices."""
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
                slots.append({"cue": tag, "beforeWordIdx": word_idx})
            i = end + 1
        elif ch.isalpha() or ch == "'":
            j = i
            while j < n and (raw_text[j].isalpha() or raw_text[j] == "'"):
                j += 1
            if _norm_tok(raw_text[i:j]):
                word_idx += 1
            i = j
        else:
            i += 1
    return slots


def _detect_puffs_in_span(
    loud: np.ndarray,
    span_start_sec: float,
    span_end_sec: float,
    least: float,
    strength_scale: float = 1.0,
    min_active_sec: float = 0.055,
) -> list[tuple[float, float, float, float]]:
    """Detect separate acoustic laugh/chuckle expulsions inside `[span_start_sec, span_end_sec]`.

    Uses the peak-and-dip valley splitter from `src/sculpt/voicetake.nim:puffs`.
    Returns list of `(local_onset_sec, len_sec, strength, peak_norm)`.
    """
    if span_end_sec - span_start_sec < min_active_sec:
        return []
    k0 = max(0, int(math.floor(span_start_sec / HOP_SEC)))
    k1 = min(len(loud), int(math.ceil(span_end_sec / HOP_SEC)))
    if k1 <= k0:
        return []

    raw_runs: list[tuple[float, float, float, float]] = []
    from0 = -1.0
    top = 0.0
    dip = 0.0

    def finish(at_sec: float) -> None:
        nonlocal from0
        if from0 >= 0.0 and top >= least:
            raw_dur = at_sec - from0
            if raw_dur >= min_active_sec:
                dur = float(np.clip(raw_dur, 0.08, 0.80))
                st = float(np.clip(strength_scale * math.sqrt(top), 0.12, 1.0))
                raw_runs.append((from0, dur, st, top))
        from0 = -1.0

    for k in range(k0, k1):
        t = k * HOP_SEC
        v = float(loud[k])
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
    finish(k1 * HOP_SEC)

    merged: list[list[float]] = []
    for onset, dur, st, peak_v in raw_runs:
        if merged and onset < merged[-1][0] + merged[-1][1]:
            new_len = onset - merged[-1][0]
            if new_len < 0.08:
                merged[-1][1] = float(np.clip(onset + dur - merged[-1][0], 0.08, 0.80))
                merged[-1][2] = max(merged[-1][2], st)
                merged[-1][3] = max(merged[-1][3], peak_v)
                continue
            merged[-1][1] = new_len
        merged.append([onset, dur, st, peak_v])
    return [(p[0], p[1], p[2], p[3]) for p in merged]


def _extract_line_laugh_puffs(
    stem: np.ndarray,
    loud: np.ndarray,
    word_spans: list[tuple[int, int]],
    cue_slots: list[dict[str, Any]],
    speaker: str,
    line_id: str,
    line_start_sec: float,
) -> list[dict[str, Any]]:
    """Detect acoustic laugh/chuckle puffs on scripted `[chuckle]`/`[laugh]` cue slots."""
    dur_sec = len(stem) / SR
    puffs: list[dict[str, Any]] = []

    for slot in cue_slots:
        cue = slot["cue"]
        w_idx = int(slot["beforeWordIdx"])
        if not word_spans:
            g0, g1 = 0.0, dur_sec
        elif w_idx <= 0:
            g0 = 0.0
            g1 = word_spans[0][0] / SR
        elif w_idx >= len(word_spans):
            g0 = word_spans[-1][1] / SR
            g1 = dur_sec
        else:
            g0 = word_spans[w_idx - 1][1] / SR
            g1 = word_spans[w_idx][0] / SR

        least = 0.10 if cue == "chuckle" else 0.12
        scale = 1.00 if cue == "laugh" else 0.80
        detected = _detect_puffs_in_span(
            loud, g0, g1, least=least, strength_scale=scale, min_active_sec=0.055
        )
        if not detected and (g1 - g0) >= 0.08:
            # Gentle slot-centered fallback when the scripted chuckle/laugh is soft/breathy
            mid = g0 + 0.15 * (g1 - g0)
            dur = float(np.clip(0.65 * (g1 - g0), 0.10, 0.36))
            strength = 0.42 if cue == "laugh" else 0.28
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
    for spk, items in by_spk.items():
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


def _trim_dead_islands(
    stem: np.ndarray,
    whisper_words: list[dict[str, Any]],
) -> tuple[np.ndarray, list[dict[str, Any]], int]:
    """Remove isolated dead-silence gaps (> -50 dB silence islands) outside spoken words.

    Preserves every spoken word and adjacent chuckle/laugh/exhale, while stripping
    stray pre-breaths or post-clicks separated by >= 0.30 s of <= -50 dB silence.
    Returns `(trimmed_stem, shifted_whisper_words, trim_start_samples)`.
    """
    n = len(stem)
    if n < SR // 4 or not whisper_words:
        return stem, whisper_words, 0

    win = int(0.05 * SR)  # 50 ms blocks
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
    w0_blk = int(w0_sec / 0.05)
    w1_blk = min(n_blocks, int(math.ceil(w1_sec / 0.05)))

    # 1. Leading dead-silence island (>= 0.30 s = 6 blocks of < -48 dB before first word)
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

    # 2. Trailing dead-silence island (>= 0.30 s = 6 blocks of < -48 dB after last word)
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

    # Also trim quiet tail (< -43 dB) at very end of clip after last word + 0.14 s
    end_blk = min(n_blocks, trim_end // win)
    floor_blk = min(end_blk, int(math.ceil((w1_sec + 0.14) / 0.05)))
    while end_blk > floor_blk and block_db[end_blk - 1] < -43.0:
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


def prepare(
    source: Path,
    dest: Path,
    manifest_path: Path | None = None,
    lead_sec: float = 0.25,
    target_sec: float = 12.0,
    min_tail_sec: float = 1.00,
) -> dict[str, Any]:
    dest.mkdir(exist_ok=True, parents=True)
    aligned_path = source / "dinnerDate_aligned.json"
    if not aligned_path.exists():
        raise FileNotFoundError(f"Missing aligned voice manifest: {aligned_path}")
    aligned_doc = json.loads(aligned_path.read_text())
    beats = aligned_doc["beats"]

    # Load rawText cue annotations from manifest.json if available
    raw_by_line_id: dict[str, str] = dict(_DEFAULT_RAW_BY_LINE_ID)
    if manifest_path is None:
        candidate = source.parent / "manifest.json"
        if candidate.exists():
            manifest_path = candidate
    if manifest_path is not None and manifest_path.exists():
        man = json.loads(manifest_path.read_text())
        for mb in man.get("beats", []):
            if mb.get("lineId") and mb.get("rawText"):
                raw_by_line_id[mb["lineId"]] = mb["rawText"]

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
    cursor = int(round(lead_sec * SR))
    last_speech_end = cursor
    prev_tail_breath_samples = 0

    try:
        with tempfile.TemporaryDirectory() as scratch:
            for i, b in enumerate(beats):
                wav_candidate = source / "lines" / Path(b["wavPath"]).name
                if not wav_candidate.exists():
                    wav_candidate = Path(b["wavPath"])
                stem, sr = sf.read(wav_candidate)
                if stem.ndim > 1:
                    stem = np.mean(stem, axis=1)
                assert sr == SR, f"Expected {SR} Hz mono WAV, got {sr} Hz in {wav_candidate}"

                stem, whisper_words, _trim_start = _trim_dead_islands(stem, b.get("words", []))

                # Allow natural banter overlap into previous line's trailing laugh/exhale tail
                # without ever stepping on the previous line's spoken words.
                base_overlap = int(round(int(b.get("overlapMs", 0)) * 48)) if i > 0 else 0
                extra_tail_ov = min(int(0.24 * SR), max(0, prev_tail_breath_samples - int(0.08 * SR))) if i > 0 else 0
                overlap_samples = base_overlap + extra_tail_ov
                start = max(int(round(0.10 * SR)), cursor - overlap_samples) if i > 0 else cursor

                n_samples = len(stem)
                end_sample = start + n_samples
                last_speech_end = max(last_speech_end, end_sample)
                cursor = end_sample + int(round(int(b.get("pauseAfterMs", 150)) * 48))
                last_w_end = int(round(SR * float(whisper_words[-1]["endSec"]))) if whisper_words else n_samples
                prev_tail_breath_samples = max(0, n_samples - last_w_end)

                role = b["actorId"].lower()
                line_id = b.get("lineId", f"D{i + 1:02d}")
                peak = float(np.max(np.abs(stem)))
                if peak > 1e-6:
                    stem = stem * (0.82 / peak)
                sf.write(dest / f"{i}.wav", stem, sr, subtype="PCM_16")

                # Smooth 10 ms RMS levels (exact `examples/office/call_score.py` convention)
                levels = [
                    round(float(stem[max(0, t - 600) : t + 600].std()), 5)
                    for t in range(0, n_samples, HOP_SAMPLES)
                ]

                # Standard clean script words -> eSpeak rehearsal -> Whisper WordWindows (`call_score.py` style)
                words = re.findall(r"[a-z']+", b["text"].lower())
                cue = record(lib, rate, role, i, "en-us", ", ".join(words), Path(scratch))
                starts = [int(w["tick"]) for w in cue["words"]]
                phones = [[int(p["tick"]), str(p["symbol"])] for p in cue["phones"] if p["symbol"]]

                word_spans = _align_expected_to_whisper(words, whisper_words, n_samples)

                windows: list[list[int]] = []
                for a, z, (on, rel) in zip(starts, starts[1:] + [int(cue["samples"])], word_spans, strict=True):
                    end = next((t for t, s in phones if a < t < z and s.startswith("_")), z)
                    windows.append([a, end, on, rel])

                raw_text = raw_by_line_id.get(line_id, b["text"])
                cue_slots = _extract_cue_slots(raw_text)
                has_leading_cue = any(int(s["beforeWordIdx"]) == 0 for s in cue_slots)

                # Whisper includes pickup breath in the first word: keep silent preroll out of the viseme
                # (unless a scripted leading [chuckle]/[laugh] sits before word 0) and retain the final release.
                active = np.flatnonzero(np.abs(stem) > 0.038)
                if len(active) > 0 and windows:
                    if not has_leading_cue:
                        windows[0][2] = min(windows[0][3] - 1, max(0, int(active[0]) - 2500))
                    windows[-1][3] = min(n_samples, max(windows[-1][3], int(active[-1]) + 480))
                    word_spans[0] = (windows[0][2], windows[0][3])
                    word_spans[-1] = (windows[-1][2], windows[-1][3])

                _validate_fitwords(phones, windows, n_samples)

                loud = _compute_20ms_loudness(stem)
                line_puffs = _extract_line_laugh_puffs(
                    stem=stem,
                    loud=loud,
                    word_spans=word_spans,
                    cue_slots=cue_slots,
                    speaker=role,
                    line_id=line_id,
                    line_start_sec=start / SR,
                )
                all_puffs.extend(line_puffs)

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
                        "pan": float(b.get("pan", -0.26 if role == "lucas" else 0.26)),
                        "proximity": float(b.get("proximity", 0.88)),
                        "text": b["text"],
                        "rawText": raw_text,
                        "matchScore": float(b.get("matchScore", 1.0)),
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
                            }
                            for w_txt, (on, rel) in zip(words, word_spans, strict=True)
                        ],
                        "laughPuffs": line_puffs,
                    }
                )
    finally:
        lib.espeak_Terminate()

    cleaned_puffs = _enforce_speaker_puff_separation(all_puffs)
    puffs_by_speaker: dict[str, list[dict[str, Any]]] = {"lucas": [], "claire": []}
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
    if speech_end_sec + min_tail_sec <= target_sec:
        final_sec = target_sec
    else:
        # Never clip dialogue or end hold — round up cleanly to exact 24 fps frame count
        final_sec = math.ceil((speech_end_sec + 1.0) * FPS) / FPS

    frames = int(round(final_sec * FPS))
    total_samples = frames * SAMPLES_PER_FRAME
    hold_end_sec = round(final_sec - speech_end_sec, 4)

    reading = {
        "sceneName": aligned_doc.get("sceneName", "dinnerDate"),
        "space": aligned_doc.get("space", "canteen_back_table"),
        "sampleRate": SR,
        "fps": FPS,
        "frames": frames,
        "samples": total_samples,
        "durationSec": round(total_samples / SR, 4),
        "targetDurationSec": target_sec,
        "naturalDurationSec": round(natural_total_sec, 4),
        "leadSec": round(lead_sec, 4),
        "speechEndSec": round(speech_end_sec, 4),
        "tailHoldSec": hold_end_sec,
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

    print(f"=== Table for Two — Reading Score -> {out_json} ===")
    print(
        f"  Edit: {reading['durationSec']:.3f}s ({frames} frames @ {FPS}fps) | "
        f"speech={lead_sec:.2f}s..{speech_end_sec:.2f}s | endHold={hold_end_sec:.2f}s | "
        f"natural={natural_total_sec:.2f}s"
    )
    for r in rows:
        print(
            f"  {r['lineId']} {r['role']:6s} {r['startSec']:5.2f}s..{r['endSec']:5.2f}s "
            f"({r['durationSec']:.2f}s, match={r['matchScore']:.2f}, words={len(r['words'])}, "
            f"win={len(r['windows'])}, puffs={len(r['laughPuffs'])}) | {r['text']}"
        )
    print(f"  Total laughPuffs: {len(cleaned_puffs)}")
    for p in cleaned_puffs:
        print(
            f"    - {p['speaker']:6s} [{p['cue']:7s}] {p['onsetSec']:5.2f}s "
            f"len={p['lenSec']:.2f}s strength={p['strength']:.2f} ({p['lineId']})"
        )
    return reading


def main() -> None:
    ap = argparse.ArgumentParser(description="Score & align 'Table for Two' voices into reading.json")
    ap.add_argument(
        "voices_dir",
        nargs="?",
        type=Path,
        default=ROOT / "build" / "dinner_date" / "voices",
        help="Directory containing dinnerDate_aligned.json and lines/",
    )
    ap.add_argument(
        "dest_dir",
        nargs="?",
        type=Path,
        default=ROOT / "build" / "dinner_date" / "audio",
        help="Output directory for reading.json and normalized 0..N.wav stems",
    )
    ap.add_argument("--manifest", type=Path, default=None, help="Optional Nim manifest.json for raw cue text")
    ap.add_argument("--lead-sec", type=float, default=0.25, help="Open breath before D01 (seconds)")
    ap.add_argument("--target-sec", type=float, default=12.0, help="Target scene duration (seconds)")
    args = ap.parse_args()
    prepare(
        source=args.voices_dir,
        dest=args.dest_dir,
        manifest_path=args.manifest,
        lead_sec=args.lead_sec,
        target_sec=args.target_sec,
    )


if __name__ == "__main__":
    main()
