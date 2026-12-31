#!/usr/bin/env python3
"""Cartograph Voice Department — Neural TTS Bridge, Surgical Pacing & Word-Level Alignment Engine.

Consumes a compiled Nim `dialogueScene` JSON manifest (emitted by `universal_voice_director_nim`)
and executes open-source local neural TTS on GPU with:
  1. Stage-1 Casting Anchors via Qwen3-TTS-12Hz-1.7B-VoiceDesign (locks actor timbre & mood anchors).
  2. Stage-2 Per-Segment Performance via:
       - `qwen_clone_anchored`: Qwen3-TTS-12Hz-1.7B-Base cloned from the actor's mood-matched anchor.
       - `qwen_voice_design`: Direct Qwen3-TTS-12Hz-1.7B-VoiceDesign per-line acting prompt.
       - `qwen_custom`: Qwen3-TTS-12Hz-1.7B-CustomVoice speaker + `instruct` acting prompt.
     Supports `ttsText` vs `displayText` pronunciation overrides (`{read|red}`), `[split ms]`
     breath-group synthesis, and `xVectorOnly` cadence freedom.
     Frontier lines default to Gemini (`gemini_tts` / `gemini-api`). Pass `--provider grok`
     or set an actor to `grok_tts` to render with Grok TTS (`XAI_API_KEY`).
  3. Stage-3 Surgical Word-Aligned Pacing & Micro-Dynamics:
       - Uses `faster_whisper` word timestamps to apply Nim-programmed `[pause ms]`, `[breath ms]`,
         formant-preserved `rubberband` local `[rate r]` / `[slow]` / `[fast]` clause tempo curves,
         and `[soft]` / `[lean]` micro-dynamics at zero-crossing low-energy valleys.
  4. Stage-4 Final Verification & Animation Alignment:
       - Accepts either written or spoken forms from `expectedWords` during Whisper QA.
       - Exports exact post-pacing word timestamps & 50 Hz speech RMS envelope into `<scene>_aligned.json`.
"""
from __future__ import annotations
import argparse, hashlib, json, os, re, subprocess, sys, time
from pathlib import Path
from typing import Any

DEPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(DEPT_DIR))
from doctor import ensure_librosa_compat, check_transformers_version  # noqa: E402
from grok_tts import (  # noqa: E402
    GrokTtsError,
    apply_grok_direction,
    load_local_env,
    load_voice_map,
    pick_grok_voice,
    resolve_backend,
    resolve_run_provider,
    synthesize as grok_synthesize,
)

ensure_librosa_compat()

import numpy as np
import soundfile as sf
from scipy.signal import butter, sosfiltfilt, resample_poly
from math import gcd

TARGET_SR = 48000


def resample_audio(y: np.ndarray, orig_sr: int, target_sr: int = TARGET_SR) -> np.ndarray:
    y = np.asarray(y, dtype=np.float64)
    if y.ndim > 1:
        y = np.mean(y, axis=1)
    if orig_sr == target_sr:
        return y
    g = gcd(int(orig_sr), int(target_sr))
    return resample_poly(y, target_sr // g, orig_sr // g)


def clean_speech_clip(y: np.ndarray, sr: int, lead_ms: float = 40.0, trail_ms: float = 75.0,
                      target_rms: float = 0.125) -> np.ndarray:
    """Remove DC offset, trim excessive silence cleanly, preserve natural onset/exhale, normalize RMS."""
    y = np.asarray(y, dtype=np.float64)
    if y.ndim > 1:
        y = np.mean(y, axis=1)
    y = y - np.mean(y)
    if len(y) == 0:
        return y
    win = max(1, int(sr * 0.015))
    env = np.convolve(np.abs(y), np.ones(win) / win, mode="same")
    pk = float(np.max(env))
    if pk < 1e-6:
        return y
    nz = np.where(env > 0.018 * pk)[0]
    if len(nz) > 0:
        a = max(0, int(nz[0]) - int(sr * lead_ms / 1000.0))
        b = min(len(y), int(nz[-1]) + int(sr * trail_ms / 1000.0))
        y = y[a:b]
    n_fade = min(int(sr * 0.012), len(y) // 4)
    if n_fade > 1:
        y[:n_fade] *= np.linspace(0.0, 1.0, n_fade)
        y[-n_fade:] *= np.linspace(1.0, 0.0, n_fade)
    # Normalize on active-speech frames only so dramatic pauses never inflate vocal loudness
    active = y[env[a:b] > 0.04 * pk] if len(nz) > 0 else y
    if len(active) < int(sr * 0.05):
        active = y
    rms = float(np.sqrt(np.mean(active ** 2))) + 1e-12
    y = y * (target_rms / rms)
    mx = float(np.max(np.abs(y)))
    if mx > 0.92:
        y *= 0.92 / mx
    return y


def estimate_median_f0(y: np.ndarray, sr: int) -> float:
    """Fast autocorrelation median voiced pitch (Hz) for speaker-register sanity checks."""
    y = np.asarray(y, dtype=np.float64)
    if y.ndim > 1:
        y = np.mean(y, axis=1)
    win = max(64, int(0.04 * sr))
    hop = max(32, int(0.01 * sr))
    if len(y) < win:
        return 0.0
    lo = max(1, int(sr / 360.0))
    hi = min(win - 1, int(sr / 70.0))
    if lo >= hi:
        return 0.0
    f0s: list[float] = []
    for s in range(0, len(y) - win, hop):
        seg = y[s:s + win]
        if float(np.sqrt(np.mean(seg * seg))) < 0.02:
            continue
        seg = seg - float(np.mean(seg))
        ac = np.correlate(seg, seg, mode="full")[win - 1:]
        if ac[0] <= 1e-12:
            continue
        pk = lo + int(np.argmax(ac[lo:hi]))
        if ac[pk] / ac[0] > 0.45:
            f0s.append(float(sr) / float(pk))
    return float(np.median(f0s)) if f0s else 0.0


def _gender_register_ok(gender: str, f0_hz: float, has_laughter: bool = False) -> bool:
    """Flag obvious Gemini TTS speaker gender flips (e.g. baritone male rendering at > 185 Hz)."""
    if f0_hz <= 0.0:
        return True
    g = gender.lower().strip()
    if g == "male":
        return f0_hz <= (205.0 if has_laughter else 182.0)
    if g == "female":
        return f0_hz >= 145.0
    return True


_DIGIT_WORDS = {
    "0": "zero", "1": "one", "2": "two", "3": "three", "4": "four",
    "5": "five", "6": "six", "7": "seven", "8": "eight", "9": "nine",
    "10": "ten", "11": "eleven", "12": "twelve", "13": "thirteen", "14": "fourteen",
    "15": "fifteen", "16": "sixteen", "17": "seventeen", "18": "eighteen", "19": "nineteen",
    "20": "twenty", "30": "thirty", "40": "forty", "50": "fifty",
    "60": "sixty", "70": "seventy", "80": "eighty", "90": "ninety",
}


def _expand_num_token(tok: str) -> list[str]:
    """Expand Whisper digit strings like '2.4', '12%', '74', '340' into spoken English words."""
    pct = tok.endswith("%")
    core = tok[:-1] if pct else tok
    out: list[str] = []
    if re.fullmatch(r"\d+\.\d+", core):
        a, b = core.split(".", 1)
        out.extend(_expand_num_token(a))
        out.append("point")
        for d in b:
            out.append(_DIGIT_WORDS.get(d, d))
    elif re.fullmatch(r"\d+", core):
        n = int(core)
        if str(n) in _DIGIT_WORDS:
            out.append(_DIGIT_WORDS[str(n)])
        elif n < 100:
            tens = (n // 10) * 10
            ones = n % 10
            out.append(_DIGIT_WORDS[str(tens)])
            if ones:
                out.append(_DIGIT_WORDS[str(ones)])
        elif n < 1000:
            h = n // 100
            rem = n % 100
            out.extend([_DIGIT_WORDS[str(h)], "hundred"])
            if rem:
                out.extend(_expand_num_token(str(rem)))
        else:
            out.append(core)
    else:
        out.append(core)
    if pct:
        out.append("percent")
    return out


def _norm_words(text: str) -> list[str]:
    # Preserve decimal points inside numbers and % signs before punctuation stripping
    s = text.lower()
    raw_toks = re.findall(r"\d+\.\d+%?|\d+%?|[a-z0-9']+", s)
    out: list[str] = []
    for t in raw_toks:
        t = t.strip("'")
        if not t:
            continue
        if re.fullmatch(r"\d+(?:\.\d+)?%?", t):
            out.extend(_expand_num_token(t))
        else:
            out.append(t)
    return out


def transcript_match_score(target: str, observed: str, expected_words: list[dict[str, str]] | None = None) -> float:
    """Word recall + precision harmonic score (0..1), accepting either written or spoken pronunciation forms."""
    ow = _norm_words(observed)
    if expected_words:
        alt_sets = []
        for ew in expected_words:
            s = set(_norm_words(ew.get("written", ""))) | set(_norm_words(ew.get("spoken", "")))
            if s:
                alt_sets.append(s)
        if not alt_sets:
            return 1.0
        if not ow:
            return 0.0
        n, m = len(alt_sets), len(ow)
        dp = [[0] * (m + 1) for _ in range(n + 1)]
        for i in range(n):
            for j in range(m):
                if ow[j] in alt_sets[i]:
                    dp[i + 1][j + 1] = dp[i][j] + 1
                else:
                    dp[i + 1][j + 1] = max(dp[i][j + 1], dp[i + 1][j])
        lcs = dp[n][m]
        rec = lcs / max(1, n)
        prec = lcs / max(1, m)
        return (2.0 * rec * prec / (rec + prec)) if (rec + prec) > 0 else 0.0

    tw = _norm_words(target)
    if not tw:
        return 1.0
    if not ow:
        return 0.0
    n, m = len(tw), len(ow)
    dp = [[0] * (m + 1) for _ in range(n + 1)]
    for i in range(n):
        for j in range(m):
            if tw[i] == ow[j]:
                dp[i + 1][j + 1] = dp[i][j] + 1
            else:
                dp[i + 1][j + 1] = max(dp[i][j + 1], dp[i + 1][j])
    lcs = dp[n][m]
    rec = lcs / max(1, n)
    prec = lcs / max(1, m)
    return (2.0 * rec * prec / (rec + prec)) if (rec + prec) > 0 else 0.0


def align_expected_to_whisper(expected_words: list[dict[str, str]], whisper_words: list[dict[str, Any]]) -> dict[int, int]:
    """LCS-align Nim's 0-based `expectedWords` indices to Whisper's word list indices."""
    if not expected_words or not whisper_words:
        return {}
    exp_sets = []
    for ew in expected_words:
        s = set(_norm_words(ew.get("written", ""))) | set(_norm_words(ew.get("spoken", "")))
        exp_sets.append(s)
    obs_toks = [_norm_words(w.get("word", "")) for w in whisper_words]
    obs_flat = [t[0] if t else "" for t in obs_toks]

    n, m = len(exp_sets), len(obs_flat)
    dp = [[0] * (m + 1) for _ in range(n + 1)]
    for i in range(n):
        for j in range(m):
            if obs_flat[j] in exp_sets[i]:
                dp[i + 1][j + 1] = dp[i][j] + 1
            else:
                dp[i + 1][j + 1] = max(dp[i][j + 1], dp[i + 1][j])

    mapping: dict[int, int] = {}
    i, j = n, m
    while i > 0 and j > 0:
        if obs_flat[j - 1] in exp_sets[i - 1] and dp[i][j] == dp[i - 1][j - 1] + 1:
            mapping[i - 1] = j - 1
            i -= 1
            j -= 1
        elif dp[i - 1][j] >= dp[i][j - 1]:
            i -= 1
        else:
            j -= 1

    # Interpolate any unmatched word index monotonically from nearest matched neighbors
    for idx in range(n):
        if idx not in mapping:
            prev_m = max((k for k in mapping if k < idx), default=None)
            next_m = min((k for k in mapping if k > idx), default=None)
            if prev_m is not None and next_m is not None:
                frac = (idx - prev_m) / max(1, next_m - prev_m)
                mapping[idx] = int(round(mapping[prev_m] + frac * (mapping[next_m] - mapping[prev_m])))
            elif prev_m is not None:
                mapping[idx] = min(m - 1, mapping[prev_m] + (idx - prev_m))
            elif next_m is not None:
                mapping[idx] = max(0, mapping[next_m] - (next_m - idx))
    return mapping


def find_valley_sample(y: np.ndarray, sr: int, t_lo: float, t_hi: float) -> int:
    """Locate the lowest-energy zero-crossing sample inside [t_lo, t_hi] for click-free surgical splicing."""
    n = len(y)
    i_lo = max(0, min(n - 1, int(round(t_lo * sr))))
    i_hi = max(i_lo + 1, min(n, int(round(t_hi * sr))))
    seg = y[i_lo:i_hi]
    if len(seg) < 16:
        return (i_lo + i_hi) // 2
    win = max(1, min(len(seg), int(sr * 0.010)))
    env = np.convolve(seg ** 2, np.ones(win) / win, mode="same")
    best_rel = int(np.argmin(env))
    # Snap within +-3 ms to nearest zero-crossing
    rad = min(int(sr * 0.003), len(seg) // 2)
    a = max(0, best_rel - rad)
    b = min(len(seg) - 1, best_rel + rad)
    zc = a + int(np.argmin(np.abs(seg[a : b + 1])))
    return i_lo + zc


def synth_natural_inhale(ms: int, sr: int, seed: int = 17, level_db: float = -35.5) -> np.ndarray:
    """Synthesize a quiet, realistic close-mic human breath inhale inside a dramatic pause."""
    n_tot = max(1, int(round(sr * ms / 1000.0)))
    out = np.zeros(n_tot, dtype=np.float64)
    breath_ms = min(210.0, max(110.0, ms * 0.55))
    n_b = min(n_tot, int(round(sr * breath_ms / 1000.0)))
    if n_b < 64:
        return out
    rng = np.random.default_rng(seed)
    noise = rng.standard_normal(n_b)
    # Soft nasal/oral inhale spectral shape (gentle pink rolloff 380..2800 Hz + mild air band)
    sos_bp = butter(2, [380.0, 2900.0], btype="bandpass", fs=sr, output="sos")
    b = sosfiltfilt(sos_bp, noise)
    t = np.linspace(0.0, 1.0, n_b)
    # Asymmetric soft inhale envelope (gentle rise, faster taper before next consonant)
    env = np.sin(np.pi * (t ** 0.72)) ** 1.6
    b = b * env
    b /= (np.sqrt(np.mean(b ** 2)) + 1e-12)
    b *= 10.0 ** (level_db / 20.0)
    # Place inhale cleanly ending ~55 ms before next word starts
    trail = min(n_tot - n_b, int(round(sr * 0.055)))
    start = max(0, n_tot - n_b - trail)
    out[start : start + n_b] += b
    return out


def crossfade_concat(chunks: list[np.ndarray], sr: int, xfade_ms: float = 14.0) -> np.ndarray:
    """Join audio chunks with smooth raised-cosine overlap-add crossfades (zero clicks)."""
    valid = [c for c in chunks if len(c) > 0]
    if not valid:
        return np.zeros(0, dtype=np.float64)
    out = valid[0].astype(np.float64).copy()
    n_xf_nom = int(round(sr * xfade_ms / 1000.0))
    for nxt in valid[1:]:
        nxt = nxt.astype(np.float64)
        n_xf = min(n_xf_nom, len(out) // 3, len(nxt) // 3)
        if n_xf <= 2:
            out = np.concatenate([out, nxt])
            continue
        fade_out = 0.5 * (1.0 + np.cos(np.linspace(0.0, np.pi, n_xf)))
        fade_in = 1.0 - fade_out
        blended = out[-n_xf:] * fade_out + nxt[:n_xf] * fade_in
        out = np.concatenate([out[:-n_xf], blended, nxt[n_xf:]])
    return out


def time_stretch_rubberband(y: np.ndarray, sr: int, tempo: float, tmp_dir: Path, tag: str) -> np.ndarray:
    """Formant-preserved studio time stretching via ffmpeg `rubberband` (fallback: `atempo`)."""
    tempo_c = max(0.70, min(1.35, float(tempo)))
    if abs(tempo_c - 1.0) <= 0.015 or len(y) < int(sr * 0.08):
        return y
    in_p = tmp_dir / f"_rb_in_{tag}.wav"
    out_p = tmp_dir / f"_rb_out_{tag}.wav"
    sf.write(in_p, np.clip(y, -0.99, 0.99), sr, subtype="PCM_16")
    try:
        subprocess.run([
            "ffmpeg", "-y", "-loglevel", "error", "-i", str(in_p),
            "-af", f"rubberband=tempo={tempo_c:.4f}:formant=preserved:transients=crisp",
            "-ar", str(sr), str(out_p),
        ], check=True)
    except Exception:
        subprocess.run([
            "ffmpeg", "-y", "-loglevel", "error", "-i", str(in_p),
            "-af", f"atempo={tempo_c:.4f}", "-ar", str(sr), str(out_p),
        ], check=True)
    stretched, _ = sf.read(out_p)
    in_p.unlink(missing_ok=True)
    out_p.unlink(missing_ok=True)
    if stretched.ndim > 1:
        stretched = np.mean(stretched, axis=1)
    return np.asarray(stretched, dtype=np.float64)


def apply_segment_pacing(y: np.ndarray, sr: int, seg_spec: dict[str, Any],
                         whisper_words: list[dict[str, Any]], tmp_dir: Path, seed: int) -> np.ndarray:
    """Surgically apply Nim-programmed `[rate]`/`[soft]`/`[lean]` span mods and `[pause]`/`[breath]` ops."""
    span_mods = seg_spec.get("spanMods") or []
    word_pauses = seg_spec.get("wordPauses") or []
    expected_words = seg_spec.get("expectedWords") or []
    if not span_mods and not word_pauses:
        return y
    if not whisper_words or not expected_words:
        return y

    wmap = align_expected_to_whisper(expected_words, whisper_words)
    if not wmap:
        return y

    n_exp = len(expected_words)
    # Build atomic boundary sample indices: bnd[k] is the clean valley BEFORE expected word k (k = 0..n_exp)
    bnd = [0] * (n_exp + 1)
    bnd[0] = 0
    bnd[n_exp] = len(y)
    gap_ms_at: dict[int, float] = {}
    for k in range(n_exp - 1):
        wi_l = wmap.get(k)
        wi_r = wmap.get(k + 1)
        if wi_l is not None and wi_r is not None and wi_l < len(whisper_words) and wi_r < len(whisper_words):
            t_start_l = float(whisper_words[wi_l]["startSec"])
            t_end_l = float(whisper_words[wi_l]["endSec"])
            t_start_r = float(whisper_words[wi_r]["startSec"])
            t_end_r = float(whisper_words[wi_r]["endSec"])
            gap_ms_at[k] = max(0.0, (t_start_r - t_end_l) * 1000.0)
            # Whisper word-boundary timestamps have ~70-90ms jitter; search wide for the true
            # acoustic valley while staying strictly between the centers of word k and word k+1!
            mid_l = 0.55 * t_start_l + 0.45 * t_end_l
            mid_r = 0.45 * t_start_r + 0.55 * t_end_r
            t_lo = max(mid_l, t_end_l - 0.085)
            t_hi = min(len(y) / sr, max(t_lo + 0.015, min(mid_r, t_start_r + 0.095)))
            bnd[k + 1] = find_valley_sample(y, sr, t_lo, t_hi)
        else:
            bnd[k + 1] = bnd[k]
    # Enforce monotonic boundaries
    for k in range(1, n_exp + 1):
        if bnd[k] < bnd[k - 1]:
            bnd[k] = bnd[k - 1]

    # Collect per-word rate & gain modifiers (merged cleanly if overlapping)
    word_rate = [1.0] * n_exp
    word_gain = [0.0] * n_exp
    for sm in span_mods:
        s0 = max(0, min(n_exp - 1, int(sm["startWordIdx"])))
        s1 = max(s0, min(n_exp - 1, int(sm["endWordIdx"])))
        r = float(sm.get("rate", 1.0))
        g = float(sm.get("gainDb", 0.0))
        for k in range(s0, s1 + 1):
            word_rate[k] *= r
            word_gain[k] += g

    # Collect pause ops keyed by afterWordIdx (-1 .. n_exp-1)
    pause_map: dict[int, tuple[int, bool]] = {}
    for wp in word_pauses:
        idx = int(wp["afterWordIdx"])
        ms = int(wp["ms"])
        wb = bool(wp.get("withBreath", False))
        if idx in pause_map:
            prev_ms, prev_b = pause_map[idx]
            pause_map[idx] = (max(prev_ms, ms), prev_b or wb)
        else:
            pause_map[idx] = (ms, wb)

    # Group consecutive words with identical (rate, gain) AND no internal pause op so rubberband
    # stretches whole contiguous phrases instead of tiny choppy single words!
    pieces: list[np.ndarray] = []
    if -1 in pause_map:
        ms, wb = pause_map[-1]
        pieces.append(synth_natural_inhale(ms, sr, seed=seed + 1) if wb else np.zeros(int(sr * ms / 1000.0)))

    k = 0
    grp_id = 0
    while k < n_exp:
        r0, g0 = word_rate[k], word_gain[k]
        end_k = k
        while end_k + 1 < n_exp:
            if end_k in pause_map:
                break
            if abs(word_rate[end_k + 1] - r0) > 1e-3 or abs(word_gain[end_k + 1] - g0) > 1e-3:
                break
            end_k += 1

        seg_y = y[bnd[k] : bnd[end_k + 1]].copy()
        if abs(r0 - 1.0) > 0.015:
            seg_y = time_stretch_rubberband(seg_y, sr, r0, tmp_dir, f"{seed}_{grp_id}")
        if abs(g0) > 0.1 and len(seg_y) > 0:
            lin = 10.0 ** (g0 / 20.0)
            ramp = min(int(sr * 0.030), len(seg_y) // 4)
            env = np.full(len(seg_y), lin, dtype=np.float64)
            if ramp > 1:
                env[:ramp] = np.linspace(1.0, lin, ramp)
                env[-ramp:] = np.linspace(lin, 1.0, ramp)
            seg_y = seg_y * env
        pieces.append(seg_y)

        if end_k in pause_map:
            target_ms, wb = pause_map[end_k]
            existing_ms = gap_ms_at.get(end_k, 40.0)
            # Expand pause cleanly to reach Nim's exact target duration (leave small 30ms margin)
            add_ms = max(0, int(round(target_ms - min(existing_ms, target_ms * 0.55))))
            if add_ms >= 35:
                if wb:
                    pieces.append(synth_natural_inhale(add_ms, sr, seed=seed + grp_id * 19 + 7))
                else:
                    pieces.append(np.zeros(int(round(sr * add_ms / 1000.0)), dtype=np.float64))

        k = end_k + 1
        grp_id += 1

    return crossfade_concat(pieces, sr, xfade_ms=14.0)


def envelope_50hz(y: np.ndarray, sr: int) -> list[float]:
    hop = max(1, int(sr / 50))
    win = max(hop, int(sr * 0.030))
    out = []
    for i in range(0, len(y), hop):
        seg = y[i : i + win]
        if len(seg) == 0:
            break
        out.append(round(float(np.sqrt(np.mean(seg ** 2))), 4))
    return out


def sha_key(payload: dict[str, Any]) -> str:
    raw = json.dumps(payload, sort_keys=True, ensure_ascii=True).encode("utf-8")
    return hashlib.sha256(raw).hexdigest()[:16]


class NeuralVoiceEngine:
    def __init__(self, cfg: dict[str, Any], device: str = "cuda:0"):
        self.torch = None
        self.cfg = cfg
        self._req_device = device
        self.device = "cpu"
        self.dtype = None
        self._models: dict[str, Any] = {}
        self._clone_prompts: dict[str, Any] = {}
        self._whisper = None

    def _ensure_torch(self):
        if self.torch is None:
            import torch
            self.torch = torch
            self.device = self._req_device if (self._req_device != "none" and torch.cuda.is_available()) else "cpu"
            self.dtype = torch.bfloat16 if self.device.startswith("cuda") else torch.float32

    def _free_other_qwen(self, keep: str):
        for k in list(self._models.keys()):
            if k != keep and k.startswith("qwen_"):
                del self._models[k]
                if self.torch is not None and self.torch.cuda.is_available():
                    self.torch.cuda.empty_cache()

    def get_qwen(self, kind: str):
        self._ensure_torch()
        if kind in self._models:
            return self._models[kind]
        tf_ok, tf_ver = check_transformers_version()
        if not tf_ok:
            raise RuntimeError(
                f"qwen_tts requires transformers 4.x (4.57.3), found {tf_ver}. "
                "Run tts_bridge.py using the isolated --system-site-packages overlay venv "
                "(see departments/voice/DEPARTMENT.md)."
            )
        self._free_other_qwen(kind)
        from qwen_tts import Qwen3TTSModel
        model_id = self.cfg["models"][kind]
        print(f"  [TTS] Loading {model_id} on {self.device} ({self.dtype})...", flush=True)
        t0 = time.time()
        mdl = Qwen3TTSModel.from_pretrained(
            model_id,
            device_map=self.device,
            dtype=self.dtype,
            local_files_only=True,
        )
        print(f"  [TTS] Loaded {kind} in {time.time() - t0:.1f}s", flush=True)
        self._models[kind] = mdl
        return mdl

    def get_whisper(self):
        if self._whisper is None:
            from faster_whisper import WhisperModel
            w_size = self.cfg["models"].get("whisper_align", "small")
            print(f"  [ALIGN] Loading faster-whisper ({w_size}, CPU int8)...", flush=True)
            self._whisper = WhisperModel(w_size, device="cpu", compute_type="int8", local_files_only=True)
        return self._whisper

    def seed_all(self, seed: int):
        self._ensure_torch()
        self.torch.manual_seed(seed)
        if self.torch.cuda.is_available():
            self.torch.cuda.manual_seed_all(seed)
        np.random.seed(seed % (2 ** 32 - 1))

    def render_voice_design(self, text: str, instruct: str, language: str = "English",
                            seed: int = 101, temperature: float = 0.72) -> tuple[np.ndarray, int]:
        mdl = self.get_qwen("qwen_voice_design")
        self.seed_all(seed)
        wavs, sr = mdl.generate_voice_design(
            text=text,
            language=language,
            instruct=instruct,
            do_sample=True,
            temperature=temperature,
            top_p=0.92,
            repetition_penalty=1.06,
            max_new_tokens=420,
        )
        return np.asarray(wavs[0], dtype=np.float64), int(sr)

    def render_clone_anchored(self, text: str, ref_wav: Path, ref_text: str, language: str = "English",
                              seed: int = 101, temperature: float = 0.72,
                              x_vector_only: bool = False) -> tuple[np.ndarray, int]:
        mdl = self.get_qwen("qwen_base")
        pkey = f"{ref_wav}|{ref_text}|{int(x_vector_only)}"
        if pkey not in self._clone_prompts:
            self._clone_prompts[pkey] = mdl.create_voice_clone_prompt(
                ref_audio=str(ref_wav),
                ref_text=ref_text,
                x_vector_only_mode=x_vector_only,
            )
        self.seed_all(seed)
        wavs, sr = mdl.generate_voice_clone(
            text=text,
            language=language,
            voice_clone_prompt=self._clone_prompts[pkey],
            do_sample=True,
            temperature=temperature,
            top_p=0.92,
            repetition_penalty=1.06,
            max_new_tokens=420,
        )
        return np.asarray(wavs[0], dtype=np.float64), int(sr)

    def render_custom_voice(self, text: str, speaker: str, instruct: str, language: str = "English",
                            seed: int = 101, temperature: float = 0.72) -> tuple[np.ndarray, int]:
        mdl = self.get_qwen("qwen_custom")
        self.seed_all(seed)
        wavs, sr = mdl.generate_custom_voice(
            text=text,
            speaker=speaker,
            language=language,
            instruct=instruct,
            do_sample=True,
            temperature=temperature,
            top_p=0.92,
            repetition_penalty=1.06,
            max_new_tokens=420,
        )
        return np.asarray(wavs[0], dtype=np.float64), int(sr)

    def render_gemini_tts(self, text: str, voice: str, style: str = "", language: str = "en-US",
                          tmp_dir: Path | None = None, tag: str = "gem") -> tuple[np.ndarray, int]:
        """Call frontier `gemini-3.8-flash-tts` via `gemini-api tts` with verbatim transcript + `--style`."""
        out_p = (tmp_dir or Path.cwd()) / f"_gem_{tag}.wav"
        cmd = [
            "gemini-api", "tts", text,
            "-m", "gemini-3.8-flash-tts",
            "-v", voice or "Kore",
            "--language", language or "en-US",
            "--out", str(out_p),
        ]
        if style.strip():
            cmd.extend(["--style", style.strip()])
        res = subprocess.run(cmd, capture_output=True, text=True)
        if res.returncode != 0:
            raise RuntimeError(f"gemini-api tts failed ({res.returncode}): {res.stderr.strip() or res.stdout.strip()}")
        wav_file = Path(res.stdout.strip().splitlines()[-1]) if res.stdout.strip() else out_p
        data, sr = sf.read(wav_file)
        if out_p.exists():
            out_p.unlink(missing_ok=True)
        if wav_file != out_p and wav_file.exists():
            wav_file.unlink(missing_ok=True)
        if data.ndim > 1:
            data = np.mean(data, axis=1)
        return np.asarray(data, dtype=np.float64), int(sr)

    def render_grok_tts(self, text: str, voice: str, language: str = "en",
                        speed: float | None = None, tmp_dir: Path | None = None,
                        tag: str = "grok") -> tuple[np.ndarray, int]:
        """Call Grok TTS (`POST https://api.x.ai/v1/tts`) and decode the returned audio."""
        audio = grok_synthesize(text, voice, language=language, speed=speed)
        work = tmp_dir or Path.cwd()
        raw_p = work / f"_grok_{tag}.bin"
        wav_p = work / f"_grok_{tag}.wav"
        raw_p.write_bytes(audio)
        try:
            try:
                data, sr = sf.read(raw_p)
            except Exception:
                subprocess.run([
                    "ffmpeg", "-y", "-loglevel", "error", "-i", str(raw_p),
                    "-ac", "1", "-ar", str(TARGET_SR), str(wav_p),
                ], check=True)
                data, sr = sf.read(wav_p)
        finally:
            raw_p.unlink(missing_ok=True)
            wav_p.unlink(missing_ok=True)
        if data.ndim > 1:
            data = np.mean(data, axis=1)
        return np.asarray(data, dtype=np.float64), int(sr)

    def align_and_verify(self, wav_path: Path, target_text: str,
                         expected_words: list[dict[str, str]] | None = None) -> dict[str, Any]:
        w = self.get_whisper()
        segments, _ = w.transcribe(str(wav_path), language="en", word_timestamps=True, vad_filter=False)
        words = []
        texts = []
        for seg in segments:
            texts.append(seg.text.strip())
            if seg.words:
                for wd in seg.words:
                    words.append({
                        "word": wd.word.strip(),
                        "startSec": round(float(wd.start), 3),
                        "endSec": round(float(wd.end), 3),
                    })
        transcript = " ".join(texts).strip()
        score = transcript_match_score(target_text, transcript, expected_words=expected_words)
        return {
            "transcript": transcript,
            "matchScore": round(score, 3),
            "words": words,
        }


def build_casting_anchors(engine: NeuralVoiceEngine, manifest: dict[str, Any], cache_dir: Path,
                          force: bool = False) -> dict[str, dict[str, tuple[Path, str]]]:
    """Stage 1: Render & cache VoiceDesign casting anchors for every actor who uses clone_anchored/f5."""
    anchors_dir = cache_dir / "anchors"
    anchors_dir.mkdir(parents=True, exist_ok=True)
    actor_anchors: dict[str, dict[str, tuple[Path, str]]] = {}

    for actor in manifest["actors"]:
        aid = actor["id"]
        actor_anchors[aid] = {}
        mode = actor.get("backend", "qwen_clone_anchored")
        if mode not in ("qwen_clone_anchored", "f5_clone"):
            continue

        if actor.get("refAudioPath"):
            p = Path(actor["refAudioPath"])
            if p.exists():
                actor_anchors[aid]["base"] = (p, actor.get("anchorText", ""))
                continue

        anchor_specs = [("base", actor["castingPrompt"], actor["anchorText"], int(actor.get("seed", 101)))]
        for mood_key, mood_spec in actor.get("moodAnchors", {}).items():
            anchor_specs.append((
                mood_key,
                mood_spec["prompt"],
                mood_spec["text"],
                int(actor.get("seed", 101)) + (abs(hash(mood_key)) % 97) + 1,
            ))

        for mood_key, prompt, text, seed in anchor_specs:
            h = sha_key({"actor": aid, "mood": mood_key, "prompt": prompt, "text": text, "seed": seed})
            wav_p = anchors_dir / f"{aid}_{mood_key}_{h}.wav"
            if not wav_p.exists() or force:
                print(f"  [CAST] Designing anchor {aid}/{mood_key} ({wav_p.name})...", flush=True)
                best_wav, best_sr, best_sc = None, 24000, -1.0
                for attempt in range(3):
                    raw, sr = engine.render_voice_design(
                        text=text, instruct=prompt, language=actor.get("language", "English"),
                        seed=seed + attempt * 17, temperature=0.68 + 0.04 * attempt,
                    )
                    cleaned = clean_speech_clip(raw, sr, lead_ms=40.0, trail_ms=70.0)
                    tmp_p = anchors_dir / f"_tmp_{aid}_{mood_key}.wav"
                    sf.write(tmp_p, cleaned, sr, subtype="PCM_16")
                    qa = engine.align_and_verify(tmp_p, text)
                    print(f"         attempt {attempt+1}: dur={len(cleaned)/sr:.2f}s match={qa['matchScore']:.2f} | '{qa['transcript'][:70]}'", flush=True)
                    if qa["matchScore"] > best_sc:
                        best_sc, best_wav, best_sr = qa["matchScore"], cleaned, sr
                    if qa["matchScore"] >= 0.88:
                        break
                sf.write(wav_p, best_wav, best_sr, subtype="PCM_16")
                tmp_p = anchors_dir / f"_tmp_{aid}_{mood_key}.wav"
                if tmp_p.exists():
                    tmp_p.unlink()
            actor_anchors[aid][mood_key] = (wav_p, text)

    return actor_anchors


def render_manifest(manifest_path: Path, out_dir: Path, device: str = "cuda:0",
                    force: bool = False, skip_align: bool = False,
                    provider: str | None = None, voice_map: dict[str, str] | None = None) -> Path:
    load_local_env()
    run_provider = resolve_run_provider(provider)
    cfg = json.loads((DEPT_DIR / "workstation.json").read_text())
    manifest = json.loads(manifest_path.read_text())
    out_dir.mkdir(parents=True, exist_ok=True)
    tmp_dir = out_dir / "_tmp"
    tmp_dir.mkdir(parents=True, exist_ok=True)
    os.environ.setdefault("TMPDIR", str(tmp_dir.resolve()))
    os.environ.setdefault("TORCH_ROCM_AOTRITON_ENABLE_EXPERIMENTAL", "1")
    lines_dir = out_dir / "lines"
    lines_dir.mkdir(parents=True, exist_ok=True)
    cache_dir = out_dir / "cache"
    cache_dir.mkdir(parents=True, exist_ok=True)
    segs_dir = cache_dir / "segments"
    segs_dir.mkdir(parents=True, exist_ok=True)

    actors_by_id = {a["id"]: a for a in manifest["actors"]}
    engine = NeuralVoiceEngine(cfg, device=device)

    print(
        f"=== Voice Department Render: {manifest['sceneName']} "
        f"({len(manifest['beats'])} beats, provider={run_provider}) ===",
        flush=True,
    )
    actor_anchors = build_casting_anchors(engine, manifest, cache_dir, force=force)

    aligned_beats = []
    for idx, beat in enumerate(manifest["beats"]):
        aid = beat["actorId"]
        actor = actors_by_id[aid]
        declared_backend = beat.get("backendOverride") or actor.get("backend", "qwen_clone_anchored")
        backend = resolve_backend(str(declared_backend), run_provider)
        display_text = beat["text"]
        prompt = beat["compiledPrompt"]
        mood_key = beat.get("moodAnchor", "base")
        seed = int(beat.get("seed", actor.get("seed", 101) + idx * 13))
        lang = actor.get("language", "English")
        xvec_only = bool(beat.get("xVectorOnly", False))
        pace = float(beat.get("pace", 1.0))

        # Backwards compatible with v1.0 manifests without `segments`
        segments = beat.get("segments") or [{
            "displayText": display_text,
            "ttsText": beat.get("ttsText") or display_text,
            "splitPauseAfterMs": 0,
            "splitBreath": False,
            "expectedWords": [],
            "wordPauses": [],
            "spanMods": [],
            "pronunciations": [],
        }]

        anchor_ref = str(actor_anchors.get(aid, {}).get(mood_key, actor_anchors.get(aid, {}).get("base", ("", "")))[0])
        style_dir = beat.get("style", "") or ""
        gem_text = beat.get("geminiText") or beat.get("ttsText") or display_text
        grok_voice = pick_grok_voice(actor, voice_map) if backend == "grok_tts" else ""
        grok_text = apply_grok_direction(
            gem_text, whisper=bool(beat.get("whisper", False)), pace=pace,
        ) if backend == "grok_tts" else ""
        h = sha_key({
            "v": 5,
            "actor": aid, "backend": backend, "displayText": display_text, "segments": segments,
            "gemText": gem_text, "style": style_dir, "grokText": grok_text, "grokVoice": grok_voice,
            "prompt": prompt, "mood": mood_key, "seed": seed, "pace": pace, "xvec": xvec_only,
            "speaker": actor.get("customSpeaker", ""), "anchor": anchor_ref,
        })
        wav_path = lines_dir / f"{idx:03d}_{aid}_{h}.wav"
        meta_path = lines_dir / f"{idx:03d}_{aid}_{h}.json"

        if wav_path.exists() and meta_path.exists() and not force:
            info = json.loads(meta_path.read_text())
            print(f"  [CACHE] #{idx:02d} {aid:6s} ({info['durationSec']:.2f}s, match={info['matchScore']:.2f}): {display_text[:60]}", flush=True)
            aligned_beats.append(info)
            continue

        # Fast-path for frontier TTS: Gemini keeps native `<sigh>` tags + `--style`.
        # Grok uses `[sigh]` / `[pause]` tags from the same directed `geminiText`.
        if backend in ("gemini_tts", "grok_tts"):
            actor_gender = str(actor.get("gender", "")).lower().strip()
            actor_reg = str(actor.get("register", "")).strip()
            has_laugh = (
                ("<laugh>" in gem_text.lower())
                or ("[laugh]" in display_text.lower())
                or ("[laugh]" in grok_text.lower())
            )
            if backend == "gemini_tts":
                voice_id = actor.get("customSpeaker") or "Kore"
                lang_code = "en-US" if lang.lower() in ("english", "en", "en-us") else lang
                print(f"  [GEMINI] #{idx:02d} {aid:6s} [v={voice_id} | style='{style_dir[:42]}']: {gem_text[:68]}", flush=True)
            else:
                voice_id = grok_voice
                lang_code = lang
                print(f"  [GROK] #{idx:02d} {aid:6s} [v={voice_id}]: {grok_text[:68]}", flush=True)
            all_expected_words: list[dict[str, str]] = []
            for seg in segments:
                all_expected_words.extend(seg.get("expectedWords") or [])
            best_y, best_qa, best_score = None, None, -1e9
            cur_style = style_dir
            for attempt in range(3):
                if backend == "gemini_tts":
                    raw, sr = engine.render_gemini_tts(
                        text=gem_text, voice=voice_id, style=cur_style, language=lang_code,
                        tmp_dir=tmp_dir, tag=f"{idx}_{attempt}",
                    )
                else:
                    raw, sr = engine.render_grok_tts(
                        text=grok_text, voice=voice_id, language=lang_code, speed=pace,
                        tmp_dir=tmp_dir, tag=f"{idx}_{attempt}",
                    )
                y48 = clean_speech_clip(resample_audio(raw, sr, TARGET_SR), TARGET_SR, lead_ms=35.0, trail_ms=70.0)
                sf.write(wav_path, y48, TARGET_SR, subtype="PCM_16")
                if skip_align or not all_expected_words:
                    qa = {"transcript": display_text, "matchScore": 1.0, "words": []}
                else:
                    qa = engine.align_and_verify(wav_path, display_text, expected_words=all_expected_words or None)
                med_f0 = estimate_median_f0(y48, TARGET_SR)
                reg_ok = _gender_register_ok(actor_gender, med_f0, has_laughter=has_laugh)
                reg_note = "" if reg_ok else f" [REGISTER FLIP? gender={actor_gender} f0={med_f0:.0f}Hz]"
                print(f"          try {attempt+1}: dur={len(y48)/TARGET_SR:.2f}s match={qa['matchScore']:.2f} f0={med_f0:.0f}Hz{reg_note} | '{qa['transcript'][:60]}'", flush=True)
                eff_score = qa["matchScore"] - (0.0 if reg_ok else 0.55)
                if eff_score > best_score:
                    best_score, best_y, best_qa = eff_score, y48.copy(), qa
                if qa["matchScore"] >= 0.88 and reg_ok:
                    break
                if backend == "gemini_tts" and not reg_ok and actor_gender:
                    hint = f"{actor_reg} {actor_gender} voice".strip()
                    if hint.lower() not in cur_style.lower():
                        cur_style = f"{hint}, {cur_style}".strip(", ")
            sf.write(wav_path, best_y, TARGET_SR, subtype="PCM_16")
            info = {
                "index": idx,
                "lineId": beat.get("lineId", f"L{idx:03d}"),
                "actorId": aid,
                "text": display_text,
                "tone": beat.get("tone", "neutral"),
                "wavPath": str(wav_path.resolve()),
                "durationSec": round(len(best_y) / TARGET_SR, 3),
                "pauseAfterMs": int(beat.get("pauseAfterMs", 350)),
                "overlapMs": int(beat.get("overlapMs", 0)),
                "gainDb": float(beat.get("gainDb", 0.0)),
                "pan": float(actor.get("pan", 0.0)),
                "proximity": float(actor.get("proximity", 0.75)),
                "transcript": best_qa["transcript"],
                "matchScore": best_qa["matchScore"],
                "words": best_qa["words"],
                "envelope50Hz": envelope_50hz(best_y, TARGET_SR),
            }
            meta_path.write_text(json.dumps(info, indent=2))
            aligned_beats.append(info)
            continue

        print(f"  [SYNTH] #{idx:02d} {aid:6s} [{backend}/{mood_key} | {len(segments)} seg(s)]: {display_text[:68]}", flush=True)

        assembled_parts: list[np.ndarray] = []
        all_expected_words: list[dict[str, str]] = []
        for s_idx, seg in enumerate(segments):
            s_disp = seg["displayText"]
            s_tts = seg["ttsText"]
            s_exp = seg.get("expectedWords") or []
            all_expected_words.extend(s_exp)
            seg_seed = seed + s_idx * 41

            # Per-segment raw TTS cache (so tweaking `[pause]`/`[rate]` in Nim is instant without re-running GPU!)
            raw_h = sha_key({
                "actor": aid, "backend": backend, "tts": s_tts, "prompt": prompt,
                "mood": mood_key, "seed": seg_seed, "xvec": xvec_only, "anchor": anchor_ref,
            })
            raw_wav_p = segs_dir / f"{aid}_{raw_h}.wav"
            raw_qa_p = segs_dir / f"{aid}_{raw_h}.qa.json"

            if raw_wav_p.exists() and raw_qa_p.exists() and not force:
                seg_y, _ = sf.read(raw_wav_p)
                seg_y = np.asarray(seg_y, dtype=np.float64)
                seg_qa = json.loads(raw_qa_p.read_text())
                print(f"          seg {s_idx+1}/{len(segments)} [RAW CACHE]: dur={len(seg_y)/TARGET_SR:.2f}s match={seg_qa['matchScore']:.2f}", flush=True)
            else:
                best_y, best_qa, best_score = None, None, -1.0
                for attempt in range(3):
                    cur_seed = seg_seed + attempt * 29
                    temp = 0.68 + 0.06 * attempt
                    if backend == "qwen_voice_design":
                        raw, sr = engine.render_voice_design(text=s_tts, instruct=prompt, language=lang, seed=cur_seed, temperature=temp)
                    elif backend == "qwen_custom":
                        spk = actor.get("customSpeaker") or "Ryan"
                        raw, sr = engine.render_custom_voice(text=s_tts, speaker=spk, instruct=prompt, language=lang, seed=cur_seed, temperature=temp)
                    else:
                        amap = actor_anchors.get(aid, {})
                        ref_wav, ref_text = amap.get(mood_key) or amap["base"]
                        raw, sr = engine.render_clone_anchored(
                            text=s_tts, ref_wav=ref_wav, ref_text=ref_text, language=lang,
                            seed=cur_seed, temperature=temp, x_vector_only=xvec_only,
                        )

                    y48 = clean_speech_clip(resample_audio(raw, sr, TARGET_SR), TARGET_SR)
                    sf.write(raw_wav_p, y48, TARGET_SR, subtype="PCM_16")
                    if skip_align:
                        qa = {"transcript": s_disp, "matchScore": 1.0, "words": []}
                    else:
                        qa = engine.align_and_verify(raw_wav_p, s_disp, expected_words=s_exp)
                    print(f"          seg {s_idx+1}/{len(segments)} try {attempt+1}: dur={len(y48)/TARGET_SR:.2f}s match={qa['matchScore']:.2f} | '{qa['transcript'][:60]}'", flush=True)
                    if qa["matchScore"] > best_score:
                        best_score, best_y, best_qa = qa["matchScore"], y48.copy(), qa
                    if qa["matchScore"] >= 0.86:
                        break
                seg_y, seg_qa = best_y, best_qa
                sf.write(raw_wav_p, seg_y, TARGET_SR, subtype="PCM_16")
                raw_qa_p.write_text(json.dumps(seg_qa, indent=2))

            # Apply Nim-programmed surgical intra-segment pacing (`[pause]`, `[breath]`, `[rate]`, `[soft]`, `[lean]`)
            paced_y = apply_segment_pacing(seg_y, TARGET_SR, seg, seg_qa.get("words") or [], tmp_dir, seed=seg_seed)
            assembled_parts.append(paced_y)

            # Insert `[split ms]` / `[split_breath ms]` between breath-group segments
            sp_ms = int(seg.get("splitPauseAfterMs", 0))
            if sp_ms > 0 and s_idx < len(segments) - 1:
                if seg.get("splitBreath", False):
                    assembled_parts.append(synth_natural_inhale(sp_ms, TARGET_SR, seed=seg_seed + 313))
                else:
                    assembled_parts.append(np.zeros(int(round(TARGET_SR * sp_ms / 1000.0)), dtype=np.float64))

        final_y = crossfade_concat(assembled_parts, TARGET_SR, xfade_ms=14.0)
        if abs(pace - 1.0) > 0.015:
            final_y = time_stretch_rubberband(final_y, TARGET_SR, pace, tmp_dir, f"beat_{idx}")
        final_y = clean_speech_clip(final_y, TARGET_SR, lead_ms=35.0, trail_ms=70.0)
        sf.write(wav_path, final_y, TARGET_SR, subtype="PCM_16")

        # Final post-pacing alignment so Nim lip-sync & word timestamps match the exact paced waveform!
        if skip_align:
            final_qa = {"transcript": display_text, "matchScore": 1.0, "words": []}
        else:
            final_qa = engine.align_and_verify(wav_path, display_text, expected_words=all_expected_words or None)
            print(f"          [FINAL] dur={len(final_y)/TARGET_SR:.2f}s match={final_qa['matchScore']:.2f} | '{final_qa['transcript'][:65]}'", flush=True)

        info = {
            "index": idx,
            "lineId": beat.get("lineId", f"L{idx:03d}"),
            "actorId": aid,
            "text": display_text,
            "tone": beat.get("tone", "neutral"),
            "wavPath": str(wav_path.resolve()),
            "durationSec": round(len(final_y) / TARGET_SR, 3),
            "pauseAfterMs": int(beat.get("pauseAfterMs", 350)),
            "overlapMs": int(beat.get("overlapMs", 0)),
            "gainDb": float(beat.get("gainDb", 0.0)),
            "pan": float(actor.get("pan", 0.0)),
            "proximity": float(actor.get("proximity", 0.75)),
            "transcript": final_qa["transcript"],
            "matchScore": final_qa["matchScore"],
            "words": final_qa["words"],
            "envelope50Hz": envelope_50hz(final_y, TARGET_SR),
        }
        meta_path.write_text(json.dumps(info, indent=2))
        aligned_beats.append(info)

    aligned_path = out_dir / f"{manifest['sceneName']}_aligned.json"
    out_doc = {
        "sceneName": manifest["sceneName"],
        "space": manifest.get("space", "canteen_back_table"),
        "scoreTrack": manifest.get("scoreTrack", ""),
        "scoreStartSec": float(manifest.get("scoreStartSec", 0.0)),
        "scoreDuckDb": float(manifest.get("scoreDuckDb", -17.0)),
        "scoreEnterLine": manifest.get("scoreEnterLine", ""),
        "scoreFadeInSec": float(manifest.get("scoreFadeInSec", 2.0)),
        "sampleRate": TARGET_SR,
        "beats": aligned_beats,
    }
    aligned_path.write_text(json.dumps(out_doc, indent=2))
    print(f"=== Aligned scene manifest written: {aligned_path} ===", flush=True)
    return aligned_path


def main():
    ap = argparse.ArgumentParser(description="Cartograph Voice Department Neural TTS Renderer")
    ap.add_argument("manifest", type=Path, help="Compiled Nim dialogueScene JSON manifest")
    ap.add_argument("--out", type=Path, required=True, help="Output working directory")
    ap.add_argument("--device", default="cuda:0", help="PyTorch GPU device (default cuda:0)")
    ap.add_argument("--force", action="store_true", help="Ignore line/anchor cache and re-render")
    ap.add_argument("--skip-align", action="store_true", help="Skip faster_whisper alignment")
    ap.add_argument(
        "--provider",
        choices=("auto", "gemini", "grok"),
        default=None,
        help="Frontier TTS provider for this run. Default auto honors each actor/line backend "
             "(Gemini unless the manifest says grok_tts). grok remaps gemini_tts lines to Grok.",
    )
    ap.add_argument(
        "--voice-map",
        type=Path,
        default=None,
        help="JSON object mapping actor id or Gemini customSpeaker to a Grok voice_id",
    )
    args = ap.parse_args()
    try:
        render_manifest(
            args.manifest, args.out, device=args.device, force=args.force,
            skip_align=args.skip_align, provider=args.provider,
            voice_map=load_voice_map(args.voice_map),
        )
    except GrokTtsError as err:
        print(f"ERROR: {err}", file=sys.stderr)
        raise SystemExit(2) from err


if __name__ == "__main__":
    main()
