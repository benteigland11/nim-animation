#!/usr/bin/env python3
"""Master the 48 kHz stereo Parisian bistro mix for 'Table for Two' (Full ~90 s Short: Lucas, Claire & Marcel).

Multi-bus pipeline at 48000 Hz stereo reading `build/dinner_date/full_audio/reading.json` and `0.wav..17.wav`:
  1. Dialogue Bus:
     - Places F01..F18 at exact `reading.json` sample timestamps
     - Intimate 3-character stereo panning: Lucas -0.24, Claire +0.24, Marcel +0.04
     - Warm bistro voice EQ (80 Hz HPF, chest warmth, subtle 2.8 kHz presence)
     - Intimate candlelit bistro early-reflection room IR weighted by actor proximity
  2. Foley Bus (real dry 48 kHz atoms from `departments/sound-design/foley_lib/`):
     - Soft measured waiter footsteps approaching right-to-center (`marcelEnterSec..marcelStopSec`,
       panning +0.65 -> +0.08, leather dress-heel shaped from `outdoors/wood_step_dry` + `cafe/wood_knock_1`)
     - Subtle porcelain dessert plate set-down onto linen cloth at `dessertTouchdownSec`
       (`cafe/cup_clink_soft` + `cafe/table_tap_wood` + `cafe/cloth_brush_soft`)
     - Subtle cloth rustles & bentwood chair shifts (`cafe/cloth_brush_soft`, `cafe/cloth_rustle_swish`,
       `cafe/chair_creak_1`, `cafe/chair_creak_2`) on Lucas's lean, Claire's laughs (F06, F16),
       the 2.6 s awkward silent comedy pause, and Marcel's turn
     - Soft departing waiter footsteps (`marcelDepartStartSec..marcelExitSec`, panning +0.08 -> +0.68)
     - Crisp delicate crystal wineglass clink right at `toastClinkSec`
  3. Intimate Candlelit Bistro Ambience Bed (-43.0 dBFS):
     - Warm low-level room tone + quiet distant dining-room murmur + soft candle warmth
     - Sparse distant off-axis glassware touches every ~18–25 s so the 2.6 s awkward silence feels alive
  4. Master Bus:
     - 35 Hz HPF (zero DC offset & subsonic cleanliness)
     - Integrated loudness calibrated via `pyloudnorm` to -14.0 LUFS
     - Transparent soft-knee peak limiter (ceiling = 0.84, strictly < -1.0 dBFS)
     - Raised-cosine 40 ms fade-in & 120 ms fade-out (zero edge clicks)
     - Writes `build/dinner_date/full_audio/full_mix.wav` (24-bit 48 kHz stereo)
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Any

import numpy as np
import pyloudnorm as pyln
import soundfile as sf
from scipy.signal import butter, fftconvolve, sosfiltfilt

ROOT = Path(__file__).resolve().parents[2]
VOICE_DEPT = ROOT / "departments" / "voice"
FOLEY_ROOT = ROOT / "departments" / "sound-design" / "foley_lib"

sys.path.insert(0, str(VOICE_DEPT))
from scene_mixer import eq_voice, make_room_ir, make_room_tone  # noqa: E402

SR = 48000


def raised_cosine_edges(x: np.ndarray, fade_in_samples: int, fade_out_samples: int) -> np.ndarray:
    """Apply smooth raised-cosine fade-in and fade-out in place (mono or stereo)."""
    n = len(x)
    if n < 4:
        return x
    fi = min(max(1, fade_in_samples), n // 3)
    fo = min(max(1, fade_out_samples), n // 3)
    ramp_in = np.sin(np.linspace(0.0, np.pi / 2.0, fi)) ** 2
    ramp_out = np.sin(np.linspace(np.pi / 2.0, 0.0, fo)) ** 2
    if x.ndim == 2:
        x[:fi] *= ramp_in[:, None]
        x[-fo:] *= ramp_out[:, None]
    else:
        x[:fi] *= ramp_in
        x[-fo:] *= ramp_out
    return x


def pan_gains(pan: float) -> tuple[float, float]:
    """Constant-power stereo pan law (-1 = hard left, 0 = center, +1 = hard right)."""
    ang = (float(np.clip(pan, -1.0, 1.0)) + 1.0) * (np.pi / 4.0)
    return float(np.cos(ang)), float(np.sin(ang))


def load_foley_atom(pack: str, name: str) -> np.ndarray:
    """Load a dry 48 kHz mono foley atom from `foley_lib/<pack>/<name>.wav` as float64."""
    p = FOLEY_ROOT / pack / f"{name}.wav"
    if not p.exists():
        raise FileNotFoundError(f"Missing foley atom: {p}")
    y, sr = sf.read(p)
    assert sr == SR, f"Expected {SR} Hz atom in {p}, got {sr}"
    y = np.asarray(y, dtype=np.float64)
    if y.ndim > 1:
        y = np.mean(y, axis=1)
    return y - float(np.mean(y))


def varispeed(y: np.ndarray, rate: float) -> np.ndarray:
    """Smooth resample varispeed without clicks."""
    if abs(rate - 1.0) < 1e-4 or len(y) < 4:
        return y.copy()
    n_out = max(8, int(round(len(y) / rate)))
    idx = np.linspace(0.0, len(y) - 1.0, n_out)
    return np.interp(idx, np.arange(len(y), dtype=np.float64), y)


def place_stereo(bus: np.ndarray, mono: np.ndarray, at_sec: float, gain_db: float, pan: float) -> None:
    """Add a mono event normalized to its own RMS into a stereo bus at `at_sec` with `gain_db`."""
    if len(mono) == 0:
        return
    rms = float(np.sqrt(np.mean(mono * mono))) + 1e-12
    sig = (mono / rms) * (10.0 ** (gain_db / 20.0))
    gL, gR = pan_gains(pan)
    i0 = int(round(at_sec * SR))
    if i0 < 0:
        sig = sig[-i0:]
        i0 = 0
    if i0 >= len(bus) or len(sig) == 0:
        return
    i1 = min(len(bus), i0 + len(sig))
    seg = sig[: i1 - i0]
    bus[i0:i1, 0] += seg * gL
    bus[i0:i1, 1] += seg * gR


def shape_voice_bistro(dry: np.ndarray) -> np.ndarray:
    """Warm intimate candlelit bistro voice EQ: 80 Hz HPF, chest warmth, subtle 2.8 kHz presence."""
    x = eq_voice(dry, SR, hp_hz=80.0, lp_hz=13200.0, warmth_db=0.8)
    sos_pres = butter(2, [2100.0, 4200.0], btype="bandpass", fs=SR, output="sos")
    pres = sosfiltfilt(sos_pres, x)
    g_pres = (10.0 ** (1.1 / 20.0)) - 1.0
    return x + g_pres * pres


def make_waiter_footstep(
    wood_step_atom: np.ndarray,
    wood_knock_atom: np.ndarray,
    cloth_atom: np.ndarray,
    step_idx: int,
    distance_norm: float,
) -> np.ndarray:
    """Craft a soft, dignified dress-shoe hardwood bistro footstep from real dry foley atoms.

    `distance_norm`: 0.0 = right at tableside, 1.0 = further across the dining room.
    Alternates left/right heel weight and pitch subtly so consecutive steps never sound mechanical.
    """
    alt = -1.0 if (step_idx % 2 == 0) else 1.0
    step_rate = 0.59 + 0.03 * alt + 0.01 * ((step_idx % 3) - 1)
    knock_rate = 0.80 - 0.03 * alt

    heel = varispeed(wood_step_atom, step_rate)
    floor_thud = varispeed(wood_knock_atom, knock_rate)
    scuff = varispeed(cloth_atom, 1.08 + 0.04 * alt)

    # Distance-dependent hardwood warmth (further steps have softer high-end air absorption)
    lp_hz = 1120.0 - 360.0 * float(np.clip(distance_norm, 0.0, 1.0))
    sos_heel = butter(2, [95.0, lp_hz], btype="bandpass", fs=SR, output="sos")
    sos_thud = butter(2, [65.0, 620.0], btype="bandpass", fs=SR, output="sos")
    sos_scuff = butter(2, [320.0, 2600.0], btype="bandpass", fs=SR, output="sos")

    heel = sosfiltfilt(sos_heel, heel)
    floor_thud = sosfiltfilt(sos_thud, floor_thud)
    scuff = sosfiltfilt(sos_scuff, scuff)

    # Align transients cleanly and cap duration to ~230 ms so measured strides stay crisp
    max_len = int(0.230 * SR)
    out = np.zeros(max_len, dtype=np.float64)

    def add_peak_aligned(dst: np.ndarray, src: np.ndarray, target_peak: int, gain: float) -> None:
        src_n = src / (float(np.max(np.abs(src))) + 1e-12)
        pk = int(np.argmax(np.abs(src_n)))
        offset = target_peak - pk
        s0 = max(0, -offset)
        d0 = max(0, offset)
        cnt = min(len(src_n) - s0, len(dst) - d0)
        if cnt > 0:
            dst[d0 : d0 + cnt] += gain * src_n[s0 : s0 + cnt]

    # Gentle heel touch (~30 ms) + oak floorboard body (+14 ms) + subtle sole/trouser brush
    add_peak_aligned(out, heel, int(0.030 * SR), 0.72)
    add_peak_aligned(out, floor_thud, int(0.044 * SR), 0.42)
    scuff_n = scuff[: min(len(scuff), int(0.110 * SR))]
    scuff_n = scuff_n / (float(np.max(np.abs(scuff_n))) + 1e-12)
    raised_cosine_edges(scuff_n, int(0.014 * SR), int(0.040 * SR))
    out[: len(scuff_n)] += 0.14 * scuff_n

    # Smooth exponential floorboard tail damping
    t = np.arange(max_len, dtype=np.float64) / SR
    env_decay = np.exp(-np.maximum(0.0, t - 0.045) / 0.055)
    out *= env_decay
    raised_cosine_edges(out, int(0.004 * SR), int(0.035 * SR))
    return out


def place_waiter_walk(
    bus: np.ndarray,
    t_start: float,
    t_end: float,
    pan_start: float,
    pan_end: float,
    gain_start_db: float,
    gain_end_db: float,
    wood_step_atom: np.ndarray,
    wood_knock_atom: np.ndarray,
    cloth_atom: np.ndarray,
    approaching: bool,
) -> list[dict[str, float]]:
    """Place a measured series of waiter footsteps between `t_start` and `t_end` with smooth pan & distance."""
    span = t_end - t_start
    if span < 0.35:
        return []
    stride_sec = 0.46
    n_steps = max(2, min(7, int(round(span / stride_sec)) + 1))
    times = np.linspace(t_start, t_end - 0.14, n_steps)
    placed: list[dict[str, float]] = []
    for k, t_step in enumerate(times):
        u = k / max(1, n_steps - 1)
        # Subtle human cadence micro-variation (+-12 ms, never robotic)
        jitter = (0.011 if (k % 2 == 1) else -0.008) if 0 < k < n_steps - 1 else 0.0
        at_s = float(t_step + jitter)
        pan = float(pan_start + (pan_end - pan_start) * u)
        gain_db = float(gain_start_db + (gain_end_db - gain_start_db) * u)
        dist = (1.0 - u) if approaching else u
        # Final arriving halt step is gently softer as Marcel stops gracefully at tableside
        if approaching and k == n_steps - 1:
            gain_db -= 1.8
        step_wav = make_waiter_footstep(wood_step_atom, wood_knock_atom, cloth_atom, k, dist)
        place_stereo(bus, step_wav, at_s, gain_db=gain_db, pan=pan)
        placed.append({"atSec": round(at_s, 3), "pan": round(pan, 3), "gainDb": round(gain_db, 1)})
    return placed


def make_plate_setdown(
    cup_atom: np.ndarray,
    table_atom: np.ndarray,
    cloth_atom: np.ndarray,
) -> np.ndarray:
    """Craft a subtle porcelain dessert plate landing softly onto a linen-draped bistro table."""
    # 1. Soft linen cloth cushion
    cloth = varispeed(cloth_atom, 0.92)
    sos_cloth = butter(2, [240.0, 2600.0], btype="bandpass", fs=SR, output="sos")
    cloth = sosfiltfilt(sos_cloth, cloth)
    cloth = cloth[: min(len(cloth), int(0.160 * SR))]
    cloth /= float(np.max(np.abs(cloth))) + 1e-12
    raised_cosine_edges(cloth, int(0.012 * SR), int(0.050 * SR))

    # 2. Damped hardwood table weight under the linen tablecloth
    wood = varispeed(table_atom, 0.62)
    sos_wood = butter(2, [80.0, 720.0], btype="bandpass", fs=SR, output="sos")
    wood = sosfiltfilt(sos_wood, wood)
    wood /= float(np.max(np.abs(wood))) + 1e-12

    # 3. Warm porcelain ceramic contact (lower pitched and damped compared to crystal glass)
    porcelain = varispeed(cup_atom, 0.74)
    sos_porc = butter(2, [520.0, 3600.0], btype="bandpass", fs=SR, output="sos")
    porcelain = sosfiltfilt(sos_porc, porcelain)
    porcelain /= float(np.max(np.abs(porcelain))) + 1e-12

    n_out = int(0.340 * SR)
    out = np.zeros(n_out, dtype=np.float64)

    # Layer cloth touch -> wood weight -> delicate porcelain settle
    out[: len(cloth)] += 0.24 * cloth

    def place_peak(src: np.ndarray, target_idx: int, gain: float) -> None:
        pk = int(np.argmax(np.abs(src)))
        off = target_idx - pk
        s0 = max(0, -off)
        d0 = max(0, off)
        cnt = min(len(src) - s0, n_out - d0)
        if cnt > 0:
            out[d0 : d0 + cnt] += gain * src[s0 : s0 + cnt]

    place_peak(wood, int(0.036 * SR), 0.52)
    place_peak(porcelain, int(0.044 * SR), 0.70)

    t = np.arange(n_out, dtype=np.float64) / SR
    out *= np.exp(-np.maximum(0.0, t - 0.060) / 0.075)
    raised_cosine_edges(out, int(0.005 * SR), int(0.040 * SR))
    return out


def make_crystal_clink(atom: np.ndarray, rate: float = 1.06) -> np.ndarray:
    """Delicately varispeed `cup_clink_soft` with a soft resonant crystal-glass overtone tail."""
    base = varispeed(atom, rate)
    sos_hp = butter(2, 420.0, btype="highpass", fs=SR, output="sos")
    base = sosfiltfilt(sos_hp, base)
    base /= float(np.max(np.abs(base))) + 1e-12

    peak_idx = int(np.argmax(np.abs(base)))
    n = max(len(base), peak_idx + int(SR * 0.65))
    out = np.zeros(n, dtype=np.float64)
    out[: len(base)] += base

    m = n - peak_idx
    t = np.arange(m, dtype=np.float64) / SR
    attack = np.clip(t / 0.0025, 0.0, 1.0)
    ring = (
        0.52 * np.sin(2.0 * np.pi * 1694.0 * t + 0.15) * np.exp(-t / 0.24)
        + 0.30 * np.sin(2.0 * np.pi * 3562.0 * t + 0.90) * np.exp(-t / 0.17)
        + 0.14 * np.sin(2.0 * np.pi * 5290.0 * t + 1.70) * np.exp(-t / 0.10)
    )
    ring *= attack * (0.88 + 0.12 * np.cos(2.0 * np.pi * 4.5 * t))
    out[peak_idx:] += 0.16 * ring
    raised_cosine_edges(out, int(SR * 0.003), int(SR * 0.045))
    return out


def make_bistro_ambience(
    n_samples: int,
    cup_atom: np.ndarray,
    avoid_times: list[float],
    seed: int = 409,
) -> np.ndarray:
    """Build an intimate candlelit Parisian bistro ambience bed calibrated to -43.0 dBFS.

    Includes warm room tone, slow non-repeating distant dining-room murmur, soft candle convection,
    and sparse distant off-axis glassware touches every ~18–25 s so the 2.6 s awkward silence feels alive.
    """
    rng = np.random.default_rng(seed)
    total_sec = n_samples / SR

    # 1. Warm low-level bistro room tone (-46.5 dBFS)
    bed = make_room_tone(n_samples, SR, level_db=-46.5, seed=seed)

    # 2. Very faint distant dining-room murmur (warm formant-shaped 210..1150 Hz, organic slow ebb)
    t = np.arange(n_samples, dtype=np.float64) / SR
    murmur = np.zeros((n_samples, 2), dtype=np.float64)
    sos_m1 = butter(2, [210.0, 560.0], btype="bandpass", fs=SR, output="sos")
    sos_m2 = butter(2, [580.0, 1150.0], btype="bandpass", fs=SR, output="sos")
    for ch in range(2):
        w = rng.standard_normal(n_samples)
        # Incommensurate slow swells so 90 s never feels periodic or looped
        mod1 = 0.65 + 0.22 * np.sin(2.0 * np.pi * (0.19 + 0.04 * ch) * t + 0.9 * ch) + 0.13 * np.sin(
            2.0 * np.pi * (0.43 + 0.05 * ch) * t + 1.7
        )
        mod2 = 0.60 + 0.25 * np.sin(2.0 * np.pi * (0.31 + 0.07 * ch) * t + 2.1 * ch) + 0.15 * np.sin(
            2.0 * np.pi * (0.71 + 0.06 * ch) * t + 0.4
        )
        band = 0.72 * sosfiltfilt(sos_m1, w) * mod1 + 0.28 * sosfiltfilt(sos_m2, w) * mod2
        band /= float(np.sqrt(np.mean(band * band))) + 1e-12
        murmur[:, ch] = band * (10.0 ** (-46.0 / 20.0))
    bed += murmur

    # 3. Subtle soft candle air warmth (110..380 Hz gentle convection shimmer, -49 dBFS)
    sos_candle = butter(2, [110.0, 380.0], btype="bandpass", fs=SR, output="sos")
    candle_w = rng.standard_normal((n_samples, 2))
    flicker = 0.85 + 0.15 * np.sin(2.0 * np.pi * 2.13 * t) * np.sin(2.0 * np.pi * 0.59 * t + 0.4)
    for ch in range(2):
        cw = sosfiltfilt(sos_candle, candle_w[:, ch]) * flicker
        cw /= float(np.sqrt(np.mean(cw * cw))) + 1e-12
        bed[:, ch] += cw * (10.0 ** (-49.0 / 20.0))

    # 4. Sparse distant off-axis glassware touches every ~18–25 s (avoiding close hero clink/touchdown)
    sos_dist = butter(2, 2200.0, btype="lowpass", fs=SR, output="sos")
    t_cur = 9.5
    idx_hit = 0
    while t_cur < total_sec - 4.0:
        if all(abs(t_cur - av) > 2.4 for av in avoid_times):
            rate = float(rng.uniform(0.80, 1.16))
            pan = float((-0.78 if idx_hit % 2 == 0 else 0.76) + rng.uniform(-0.06, 0.06))
            gain_db = float(rng.uniform(-46.0, -44.2))
            dist_hit = sosfiltfilt(sos_dist, varispeed(cup_atom, rate))
            raised_cosine_edges(dist_hit, int(SR * 0.004), int(SR * 0.032))
            place_stereo(bed, dist_hit, t_cur, gain_db=gain_db, pan=pan)
            idx_hit += 1
        t_cur += float(rng.uniform(18.5, 24.5))

    # Calibrate combined ambience bed cleanly to -43.0 dBFS
    rms = float(np.sqrt(np.mean(bed * bed))) + 1e-12
    target_rms = 10.0 ** (-43.0 / 20.0)
    bed *= target_rms / rms
    return bed


def soft_knee_limit(audio: np.ndarray, ceiling: float = 0.84, knee: float = 0.64) -> np.ndarray:
    """Transparent soft-knee peak limiter preserving exact sample timing."""
    excess = np.maximum(0.0, np.abs(audio) - knee)
    return np.clip(audio, -knee, knee) + np.sign(audio) * (ceiling - knee) * np.tanh(
        excess / (ceiling - knee)
    )


def _line_laugh_time(line: dict[str, Any] | None, fallback_frac: float = 0.12) -> float | None:
    if line is None:
        return None
    puffs = line.get("laughPuffs") or []
    if puffs:
        return float(puffs[0]["onsetSec"])
    return float(line["startSec"]) + fallback_frac * float(line["durationSec"])


def mix(
    audio_dir: Path,
    out_wav: Path | None = None,
    delivery_wav: Path | None = None,
    delivery_headroom_db: float = -1.8,
) -> Path:
    reading_path = audio_dir / "reading.json"
    if not reading_path.exists():
        raise FileNotFoundError(f"Missing aligned reading score: {reading_path}")
    score = json.loads(reading_path.read_text())

    if out_wav is None:
        out_wav = audio_dir / "full_mix.wav"
    if delivery_wav is None:
        delivery_wav = out_wav.with_name(f"{out_wav.stem}_delivery.wav")
    out_wav.parent.mkdir(parents=True, exist_ok=True)
    delivery_wav.parent.mkdir(parents=True, exist_ok=True)

    n_samples = int(score.get("samples", int(score["frames"]) * 2000))
    total_sec = n_samples / SR
    meter = pyln.Meter(SR)

    # Intimate candlelit bistro room IR (canteen_back_table tuned warm & tight)
    ir_l, ir_r = make_room_ir(SR, decay_ms=145.0, wet=0.045, seed=42)

    # --- 1. Dialogue Bus (3-Character Stereo: Lucas -0.24, Claire +0.24, Marcel +0.04) ---
    dialogue_dry = np.zeros((n_samples, 2), dtype=np.float64)
    dialogue_wet_send = np.zeros((n_samples, 2), dtype=np.float64)

    lines: list[dict[str, Any]] = score["lines"]
    by_id = {ln.get("lineId", ""): ln for ln in lines}

    role_pan = {"lucas": -0.24, "claire": 0.24, "marcel": 0.04}
    role_lufs = {"lucas": -14.8, "claire": -14.8, "marcel": -15.1}

    for i, line in enumerate(lines):
        wav_file = audio_dir / line.get("wavFile", f"{i}.wav")
        if not wav_file.exists():
            wav_file = Path(line["wavPath"])
        dry, sr = sf.read(wav_file)
        assert sr == SR, f"Expected {SR} Hz in {wav_file}, got {sr}"
        if dry.ndim > 1:
            dry = np.mean(dry, axis=1)
        dry = np.asarray(dry, dtype=np.float64)

        voice = shape_voice_bistro(dry)
        raised_cosine_edges(voice, 144, 144)  # 3 ms click-free clip edges

        role = str(line["role"]).lower()
        tgt_lufs = role_lufs.get(role, -14.8)
        loud_lufs = float(meter.integrated_loudness(voice)) if len(voice) >= int(SR * 0.45) else float("-inf")
        if np.isfinite(loud_lufs) and loud_lufs > -60.0:
            voice *= 10.0 ** ((tgt_lufs - loud_lufs) / 20.0)
        else:
            rms = float(np.sqrt(np.mean(voice * voice))) + 1e-12
            voice *= (10.0 ** (tgt_lufs / 20.0)) / rms

        pan = role_pan.get(role, float(line.get("pan", 0.0)))
        gL, gR = pan_gains(pan)
        prox = float(line.get("proximity", 0.84 if role == "marcel" else 0.88))
        send_amt = 1.25 - 0.75 * float(np.clip(prox, 0.2, 1.0))

        start = int(line["start"])
        i1 = min(n_samples, start + len(voice))
        if i1 > start:
            seg = voice[: i1 - start]
            dialogue_dry[start:i1, 0] += seg * gL
            dialogue_dry[start:i1, 1] += seg * gR
            dialogue_wet_send[start:i1, 0] += seg * gL * send_amt
            dialogue_wet_send[start:i1, 1] += seg * gR * send_amt

    rev_l = fftconvolve(dialogue_wet_send[:, 0], ir_l, mode="full")[:n_samples]
    rev_r = fftconvolve(dialogue_wet_send[:, 1], ir_r, mode="full")[:n_samples]
    dialogue_bus = dialogue_dry + np.stack([rev_l, rev_r], axis=1)

    # --- 2. Foley Bus (real dry 48 kHz atoms from `departments/sound-design/foley_lib/`) ---
    foley_dry = np.zeros((n_samples, 2), dtype=np.float64)

    wood_step_atom = load_foley_atom("outdoors", "wood_step_dry")
    wood_knock_atom = load_foley_atom("cafe", "wood_knock_1")
    cloth_brush_atom = load_foley_atom("cafe", "cloth_brush_soft")
    cloth_swish_atom = load_foley_atom("cafe", "cloth_rustle_swish")
    chair_1_atom = load_foley_atom("cafe", "chair_creak_1")
    chair_2_atom = load_foley_atom("cafe", "chair_creak_2")
    cup_atom = load_foley_atom("cafe", "cup_clink_soft")
    table_atom = load_foley_atom("cafe", "table_tap_wood")

    sos_cloth = butter(2, [280.0, 4800.0], btype="bandpass", fs=SR, output="sos")
    sos_chair = butter(2, [180.0, 1900.0], btype="bandpass", fs=SR, output="sos")

    cloth_lucas = sosfiltfilt(sos_cloth, varispeed(cloth_brush_atom, 0.94))
    raised_cosine_edges(cloth_lucas, int(SR * 0.020), int(SR * 0.045))

    cloth_claire = sosfiltfilt(sos_cloth, varispeed(cloth_brush_atom, 1.05))
    raised_cosine_edges(cloth_claire, int(SR * 0.020), int(SR * 0.045))

    cloth_soft_shift = sosfiltfilt(sos_cloth, varispeed(cloth_swish_atom, 0.90))
    raised_cosine_edges(cloth_soft_shift, int(SR * 0.025), int(SR * 0.055))

    cloth_marcel_turn = sosfiltfilt(sos_cloth, varispeed(cloth_swish_atom, 1.02))
    raised_cosine_edges(cloth_marcel_turn, int(SR * 0.020), int(SR * 0.050))

    chair_f06 = sosfiltfilt(sos_chair, varispeed(chair_1_atom, 0.96))
    raised_cosine_edges(chair_f06, int(SR * 0.015), int(SR * 0.040))

    chair_f16 = sosfiltfilt(sos_chair, varispeed(chair_2_atom, 1.03))
    raised_cosine_edges(chair_f16, int(SR * 0.015), int(SR * 0.040))

    plate_setdown = make_plate_setdown(cup_atom, table_atom, cloth_brush_atom)
    toast_clink = make_crystal_clink(cup_atom, rate=1.06)

    # Pull exact single-source timeline timestamps from `reading.json`
    tl = score.get("timeline") or {}
    marcel_enter = float(score.get("marcelEnterSec", tl.get("marcelEnterSec", total_sec * 0.35)))
    marcel_stop = float(score.get("marcelStopSec", tl.get("marcelStopSec", marcel_enter + 2.15)))
    dessert_touchdown = float(score.get("dessertTouchdownSec", tl.get("dessertTouchdownSec", marcel_stop + 2.0)))
    awkward_start = float(score.get("awkwardPauseStartSec", tl.get("awkwardPauseStartSec", total_sec * 0.55)))
    awkward_end = float(score.get("awkwardPauseEndSec", tl.get("awkwardPauseEndSec", awkward_start + 2.60)))
    marcel_depart = float(score.get("marcelDepartStartSec", tl.get("marcelDepartStartSec", total_sec * 0.78)))
    marcel_exit = float(score.get("marcelExitSec", tl.get("marcelExitSec", marcel_depart + 1.95)))
    toast_clink_sec = float(score.get("toastClinkSec", tl.get("toastClinkSec", total_sec - 1.60)))

    # 2a. Waiter approaching footsteps right-to-center (+0.65 -> +0.08)
    enter_steps = place_waiter_walk(
        foley_dry,
        t_start=marcel_enter,
        t_end=marcel_stop,
        pan_start=0.65,
        pan_end=0.08,
        gain_start_db=-36.5,
        gain_end_db=-29.5,
        wood_step_atom=wood_step_atom,
        wood_knock_atom=wood_knock_atom,
        cloth_atom=cloth_brush_atom,
        approaching=True,
    )

    # 2b. Subtle porcelain dessert plate set-down onto linen cloth
    place_stereo(foley_dry, plate_setdown, dessert_touchdown, gain_db=-26.8, pan=0.06)

    # 2c. Act 1 warm lean-in + Claire's laugh rustle & chair shift (F06)
    f01 = by_id.get("F01")
    if f01 is not None:
        place_stereo(foley_dry, cloth_lucas, float(f01["startSec"]) + 0.45, gain_db=-33.0, pan=-0.28)

    t_f06_laugh = _line_laugh_time(by_id.get("F06"), fallback_frac=0.08)
    if t_f06_laugh is not None:
        place_stereo(foley_dry, cloth_claire, t_f06_laugh, gain_db=-31.5, pan=0.28)
        place_stereo(foley_dry, chair_f06, min(total_sec - 1.0, t_f06_laugh + 0.18), gain_db=-29.0, pan=0.30)

    # 2d. Whisper-quiet sleeve shift midway through the 2.6 s awkward silent comedy pause
    if awkward_end - awkward_start >= 1.4:
        t_awk_shift = awkward_start + 0.44 * (awkward_end - awkward_start)
        place_stereo(foley_dry, cloth_soft_shift, t_awk_shift, gain_db=-38.0, pan=-0.24)

    # 2e. Waiter polite turn cloth swish & departing footsteps (+0.08 -> +0.68)
    place_stereo(foley_dry, cloth_marcel_turn, marcel_depart, gain_db=-34.5, pan=0.08)
    exit_steps = place_waiter_walk(
        foley_dry,
        t_start=marcel_depart + 0.08,
        t_end=marcel_exit,
        pan_start=0.08,
        pan_end=0.68,
        gain_start_db=-30.2,
        gain_end_db=-37.5,
        wood_step_atom=wood_step_atom,
        wood_knock_atom=wood_knock_atom,
        cloth_atom=cloth_brush_atom,
        approaching=False,
    )

    # 2f. Act 4 Claire's bright laugh rustle & chair shift (F16) + Lucas toast lean (F17)
    t_f16_laugh = _line_laugh_time(by_id.get("F16"), fallback_frac=0.08)
    if t_f16_laugh is not None:
        place_stereo(foley_dry, cloth_claire, t_f16_laugh, gain_db=-31.2, pan=0.28)
        place_stereo(foley_dry, chair_f16, min(total_sec - 1.0, t_f16_laugh + 0.16), gain_db=-29.5, pan=0.30)

    f17 = by_id.get("F17")
    if f17 is not None:
        place_stereo(foley_dry, cloth_lucas, float(f17["startSec"]) + 0.35, gain_db=-33.0, pan=-0.26)

    # 2g. Crisp delicate crystal wineglass clink right at `toastClinkSec`
    place_stereo(foley_dry, toast_clink, toast_clink_sec, gain_db=-23.2, pan=0.00)

    # Glue foley into the exact same bistro early-reflection room space
    f_rev_l = fftconvolve(foley_dry[:, 0], ir_l, mode="full")[:n_samples] * 0.95
    f_rev_r = fftconvolve(foley_dry[:, 1], ir_r, mode="full")[:n_samples] * 0.95
    foley_bus = foley_dry + np.stack([f_rev_l, f_rev_r], axis=1)

    # --- 3. Intimate Candlelit Bistro Ambience Bus (-43.0 dBFS) ---
    ambience_bus = make_bistro_ambience(
        n_samples,
        cup_atom=cup_atom,
        avoid_times=[dessert_touchdown, toast_clink_sec],
        seed=409,
    )

    # --- 4. Master Bus ---
    mix_stereo = dialogue_bus + foley_bus + ambience_bus

    # 35 Hz HPF -> zero DC offset & subsonic cleanliness
    sos_master_hp = butter(2, 35.0, btype="highpass", fs=SR, output="sos")
    for ch in range(2):
        mix_stereo[:, ch] = sosfiltfilt(sos_master_hp, mix_stereo[:, ch])

    # Raised-cosine 40 ms fade-in & 120 ms fade-out (zero edge clicks)
    raised_cosine_edges(mix_stereo, int(SR * 0.040), int(SR * 0.120))

    # Calibrate integrated loudness to -14.0 LUFS + transparent soft-knee limiter (ceiling = 0.84)
    target_lufs = -14.0
    ceiling = 0.84
    knee = 0.64
    for _ in range(3):
        cur_lufs = float(meter.integrated_loudness(mix_stereo))
        if not np.isfinite(cur_lufs):
            break
        gain_db = target_lufs - cur_lufs
        if abs(gain_db) < 0.05:
            break
        mix_stereo = soft_knee_limit(mix_stereo * (10.0 ** (gain_db / 20.0)), ceiling=ceiling, knee=knee)

    # Final edge-fade lock so limiter never introduces non-zero boundary samples
    raised_cosine_edges(mix_stereo, int(SR * 0.040), int(SR * 0.120))
    mix_stereo = np.clip(mix_stereo, -ceiling, ceiling)

    sf.write(out_wav, mix_stereo, SR, subtype="PCM_24")

    # AAC-safe delivery master: -1.8 dB headroom (strictly <= -3.5 dBFS peak so AAC inter-sample peaks stay < 1.0)
    deliv_gain = 10.0 ** (delivery_headroom_db / 20.0)
    deliv_stereo = mix_stereo * deliv_gain
    deliv_peak = float(np.max(np.abs(deliv_stereo)))
    max_deliv_amp = 10.0 ** (-3.55 / 20.0)
    if deliv_peak > max_deliv_amp:
        deliv_stereo *= max_deliv_amp / deliv_peak
    sf.write(delivery_wav, deliv_stereo, SR, subtype="PCM_24")

    # Engineering audit summary
    final_lufs = float(meter.integrated_loudness(mix_stereo))
    peak = float(np.max(np.abs(mix_stereo)))
    peak_dbfs = 20.0 * np.log10(max(peak, 1e-12))
    deliv_lufs = float(meter.integrated_loudness(deliv_stereo))
    deliv_peak_dbfs = 20.0 * np.log10(max(float(np.max(np.abs(deliv_stereo))), 1e-12))
    dc = float(np.max(np.abs(np.mean(mix_stereo, axis=0))))
    amb_db = 20.0 * np.log10(float(np.sqrt(np.mean(ambience_bus * ambience_bus))) + 1e-12)
    edge_jump = float(max(np.max(np.abs(mix_stereo[0])), np.max(np.abs(mix_stereo[-1]))))

    print(f"=== Table for Two (Full Short) — Master Mix -> {out_wav} ===")
    print(
        f"  {n_samples} samples ({total_sec:.3f}s @ {SR} Hz stereo) | "
        f"LUFS={final_lufs:.2f} | peak={peak_dbfs:.2f} dBFS | "
        f"ambience={amb_db:.1f} dBFS | DC={dc:.6f} | edge={edge_jump:.6f}"
    )
    print(
        f"  Delivery Master ({delivery_headroom_db:+.1f} dB) -> {delivery_wav} | "
        f"LUFS={deliv_lufs:.2f} | peak={deliv_peak_dbfs:.2f} dBFS"
    )
    print(
        f"  Foley: enterSteps={len(enter_steps)} ({marcel_enter:.2f}s..{marcel_stop:.2f}s) | "
        f"plate={dessert_touchdown:.2f}s | awkwardPause={awkward_start:.2f}s..{awkward_end:.2f}s | "
        f"exitSteps={len(exit_steps)} ({marcel_depart:.2f}s..{marcel_exit:.2f}s) | "
        f"toastClink={toast_clink_sec:.2f}s"
    )
    return out_wav


def main() -> None:
    ap = argparse.ArgumentParser(
        description="Master 48 kHz stereo Parisian bistro mix for 'Table for Two' (Full Short)"
    )
    ap.add_argument(
        "audio_dir",
        nargs="?",
        type=Path,
        default=ROOT / "build" / "dinner_date" / "full_audio",
        help="Directory containing reading.json and normalized 0..17.wav stems",
    )
    ap.add_argument(
        "--out",
        type=Path,
        default=None,
        help="Output WAV path (defaults to <audio_dir>/full_mix.wav)",
    )
    ap.add_argument(
        "--delivery-out",
        type=Path,
        default=None,
        help="AAC-safe headroom delivery WAV path (defaults to <out_stem>_delivery.wav)",
    )
    ap.add_argument(
        "--delivery-headroom-db",
        type=float,
        default=-1.8,
        help="Headroom attenuation in dB for delivery master (default -1.8 dB)",
    )
    args = ap.parse_args()
    mix(
        args.audio_dir,
        args.out,
        delivery_wav=args.delivery_out,
        delivery_headroom_db=args.delivery_headroom_db,
    )


if __name__ == "__main__":
    main()
