#!/usr/bin/env python3
"""Master the 48 kHz stereo candlelit bistro mix for 'Table for Two' (Lucas & Claire).

Multi-bus pipeline at 48000 Hz stereo:
  1. Dialogue bus:
     - Places D01..D04 at exact `reading.json` timestamps
     - Intimate stereo panning: Lucas -0.24, Claire +0.24
     - High-pass 80 Hz + warm chest shelf + subtle vocal presence + intimate bistro early reflections
  2. Foley bus (real dry 48 kHz atoms from `departments/sound-design/foley_lib/cafe/`):
     - Gentle cloth rustle (`cloth_brush_soft`) when Lucas leans in (~0.6 s) and Claire laughs (~5.0 s)
     - Subtle bentwood chair wood shift (`chair_creak_1`, low-level -28 dB) during Claire's laugh lean (~5.2 s)
     - Soft crystal wineglass touch/clink (`cup_clink_soft` delicately varispeeded + subtle crystal overtone)
       on Lucas's warm toast gesture (~10.2 s)
  3. Intimate candlelit bistro ambience bed (-46..-40 dBFS):
     - Warm low-level room tone + faint distant dining-room murmur & off-axis glassware + subtle candle warmth
  4. Master bus:
     - 35 Hz HPF (zero DC offset)
     - Integrated loudness calibrated via `pyloudnorm` to -14.0 LUFS
     - Transparent soft-knee peak limiter (ceiling = 0.84, strictly < -1.0 dBFS)
     - Raised-cosine 40 ms fade-in & 120 ms fade-out (zero edge clicks)
     - Writes `build/dinner_date/audio/dinner_mix.wav`
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import numpy as np
import pyloudnorm as pyln
import soundfile as sf
from scipy.signal import butter, fftconvolve, sosfiltfilt

ROOT = Path(__file__).resolve().parents[2]
VOICE_DEPT = ROOT / "departments" / "voice"
CAFE_FOLEY = ROOT / "departments" / "sound-design" / "foley_lib" / "cafe"

sys.path.insert(0, str(VOICE_DEPT))
from scene_mixer import eq_voice, make_room_ir, make_room_tone  # noqa: E402

SR = 48000


def raised_cosine_edges(x: np.ndarray, fade_in_samples: int, fade_out_samples: int) -> np.ndarray:
    """Apply smooth raised-cosine fade-in and fade-out in place (mono or stereo)."""
    n = len(x)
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


def load_cafe_atom(name: str) -> np.ndarray:
    """Load a dry 48 kHz mono foley atom from `foley_lib/cafe/` as float64."""
    p = CAFE_FOLEY / f"{name}.wav"
    if not p.exists():
        raise FileNotFoundError(f"Missing cafe foley atom: {p}")
    y, sr = sf.read(p)
    assert sr == SR, f"Expected {SR} Hz atom in {p}, got {sr}"
    y = np.asarray(y, dtype=np.float64)
    if y.ndim > 1:
        y = np.mean(y, axis=1)
    return y - np.mean(y)


def varispeed(y: np.ndarray, rate: float) -> np.ndarray:
    """Smooth cubic-style linear/poly resample varispeed without clicks."""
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
    # Subtle presence lift (+1.1 dB around 2.8 kHz) so smiles and soft chuckles stay intimate and crisp
    sos_pres = butter(2, [2100.0, 4200.0], btype="bandpass", fs=SR, output="sos")
    pres = sosfiltfilt(sos_pres, x)
    g_pres = (10.0 ** (1.1 / 20.0)) - 1.0
    return x + g_pres * pres


def make_crystal_clink(atom: np.ndarray, rate: float = 1.06) -> np.ndarray:
    """Delicately varispeed `cup_clink_soft` with a soft resonant crystal-glass overtone tail."""
    base = varispeed(atom, rate)
    # High-pass out table thump and keep crisp glass transient
    sos_hp = butter(2, 420.0, btype="highpass", fs=SR, output="sos")
    base = sosfiltfilt(sos_hp, base)
    base /= float(np.max(np.abs(base))) + 1e-12

    # Measure transient peak sample so the crystal modal overtone blooms right at glass contact
    peak_idx = int(np.argmax(np.abs(base)))
    n = max(len(base), peak_idx + int(SR * 0.65))
    out = np.zeros(n, dtype=np.float64)
    out[: len(base)] += base

    # Delicate damped wineglass crystal modes (physically inharmonic thin-walled crystal bowl modes)
    m = n - peak_idx
    t = np.arange(m, dtype=np.float64) / SR
    attack = np.clip(t / 0.0025, 0.0, 1.0)
    ring = (
        0.52 * np.sin(2.0 * np.pi * 1694.0 * t + 0.15) * np.exp(-t / 0.24)
        + 0.30 * np.sin(2.0 * np.pi * 3562.0 * t + 0.90) * np.exp(-t / 0.17)
        + 0.14 * np.sin(2.0 * np.pi * 5290.0 * t + 1.70) * np.exp(-t / 0.10)
    )
    # Subtle micro-beating from glass rim asymmetry (~4.5 Hz)
    ring *= attack * (0.88 + 0.12 * np.cos(2.0 * np.pi * 4.5 * t))
    # Tuck crystal ring gently beneath the real foley transient (never bare-sine!)
    out[peak_idx:] += 0.16 * ring
    raised_cosine_edges(out, int(SR * 0.003), int(SR * 0.045))
    return out


def make_bistro_ambience(n_samples: int, seed: int = 409) -> np.ndarray:
    """Build an intimate candlelit evening bistro ambience bed calibrated to -43 dBFS (-46..-40 dB)."""
    rng = np.random.default_rng(seed)

    # 1. Warm low-level bistro room tone (-46 dBFS)
    bed = make_room_tone(n_samples, SR, level_db=-46.5, seed=seed)

    # 2. Very faint distant dining-room murmur (warm formant-shaped band 220..980 Hz, organic slow ebb)
    t = np.arange(n_samples, dtype=np.float64) / SR
    murmur = np.zeros((n_samples, 2), dtype=np.float64)
    sos_m1 = butter(2, [210.0, 560.0], btype="bandpass", fs=SR, output="sos")
    sos_m2 = butter(2, [580.0, 1150.0], btype="bandpass", fs=SR, output="sos")
    for ch in range(2):
        w = rng.standard_normal(n_samples)
        # Slow natural cadence modulation (like distant quiet conversation across the room)
        mod1 = 0.65 + 0.35 * np.sin(2.0 * np.pi * (0.37 + 0.07 * ch) * t + 0.9 * ch)
        mod2 = 0.60 + 0.40 * np.sin(2.0 * np.pi * (0.83 + 0.11 * ch) * t + 2.1 * ch)
        band = 0.72 * sosfiltfilt(sos_m1, w) * mod1 + 0.28 * sosfiltfilt(sos_m2, w) * mod2
        band /= float(np.sqrt(np.mean(band * band))) + 1e-12
        murmur[:, ch] = band * (10.0 ** (-46.0 / 20.0))
    bed += murmur

    # 3. Subtle soft candle air warmth (110..380 Hz gentle convection shimmer, -49 dBFS)
    sos_candle = butter(2, [110.0, 380.0], btype="bandpass", fs=SR, output="sos")
    candle_w = rng.standard_normal((n_samples, 2))
    flicker = 0.85 + 0.15 * np.sin(2.0 * np.pi * 2.3 * t) * np.sin(2.0 * np.pi * 0.65 * t + 0.4)
    for ch in range(2):
        cw = sosfiltfilt(sos_candle, candle_w[:, ch]) * flicker
        cw /= float(np.sqrt(np.mean(cw * cw))) + 1e-12
        bed[:, ch] += cw * (10.0 ** (-49.0 / 20.0))

    # 4. Very faint far-off-axis distant tableware touches from across the bistro
    cup_atom = load_cafe_atom("cup_clink_soft")
    sos_dist = butter(2, 2400.0, btype="lowpass", fs=SR, output="sos")
    total_sec = n_samples / SR
    for at_s, rate, pan in [
        (min(2.35, total_sec * 0.20), 0.82, -0.74),
        (min(8.35, total_sec * 0.70), 1.12, 0.76),
    ]:
        dist_hit = sosfiltfilt(sos_dist, varispeed(cup_atom, rate))
        raised_cosine_edges(dist_hit, int(SR * 0.004), int(SR * 0.030))
        place_stereo(bed, dist_hit, at_s, gain_db=-44.5, pan=pan)

    # Calibrate combined ambience bed cleanly to -43.0 dBFS (right inside -46..-40 dB)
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


def mix(audio_dir: Path, out_wav: Path | None = None) -> Path:
    reading_path = audio_dir / "reading.json"
    if not reading_path.exists():
        raise FileNotFoundError(f"Missing aligned reading score: {reading_path}")
    score = json.loads(reading_path.read_text())

    if out_wav is None:
        out_wav = audio_dir / "dinner_mix.wav"
    out_wav.parent.mkdir(parents=True, exist_ok=True)

    n_samples = int(score.get("samples", int(score["frames"]) * 2000))
    total_sec = n_samples / SR
    meter = pyln.Meter(SR)

    # Intimate candlelit bistro room IR (canteen_back_table tuned warm & tight)
    ir_l, ir_r = make_room_ir(SR, decay_ms=145.0, wet=0.045, seed=42)

    # --- 1. Dialogue Bus ---
    dialogue_dry = np.zeros((n_samples, 2), dtype=np.float64)
    dialogue_wet_send = np.zeros((n_samples, 2), dtype=np.float64)

    lines = score["lines"]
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

        # Normalize each take evenly to -14.8 LUFS so master gain stays near 0 dB
        # and foley/ambience levels hold their exact target dBFS in the -14.0 LUFS master.
        loud_lufs = float(meter.integrated_loudness(voice)) if len(voice) >= int(SR * 0.45) else float("-inf")
        if np.isfinite(loud_lufs) and loud_lufs > -60.0:
            voice *= 10.0 ** ((-14.8 - loud_lufs) / 20.0)
        else:
            rms = float(np.sqrt(np.mean(voice * voice))) + 1e-12
            voice *= (10.0 ** (-14.8 / 20.0)) / rms

        role = line["role"].lower()
        pan = -0.24 if role == "lucas" else 0.24
        gL, gR = pan_gains(pan)
        prox = float(line.get("proximity", 0.88))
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

    # --- 2. Foley Bus (real dry 48 kHz cafe atoms) ---
    foley_dry = np.zeros((n_samples, 2), dtype=np.float64)
    cloth_atom = load_cafe_atom("cloth_brush_soft")
    chair_atom = load_cafe_atom("chair_creak_1")
    cup_atom = load_cafe_atom("cup_clink_soft")

    # Warm cloth filter so linen/wool rustle sits naturally without sibilant fizz
    sos_cloth = butter(2, [300.0, 5200.0], btype="bandpass", fs=SR, output="sos")
    sos_chair = butter(2, [180.0, 1900.0], btype="bandpass", fs=SR, output="sos")

    cloth_lucas = sosfiltfilt(sos_cloth, varispeed(cloth_atom, 0.94))
    raised_cosine_edges(cloth_lucas, int(SR * 0.020), int(SR * 0.045))

    cloth_claire = sosfiltfilt(sos_cloth, varispeed(cloth_atom, 1.05))
    raised_cosine_edges(cloth_claire, int(SR * 0.020), int(SR * 0.045))

    chair_shift = sosfiltfilt(sos_chair, varispeed(chair_atom, 0.96))
    raised_cosine_edges(chair_shift, int(SR * 0.015), int(SR * 0.040))

    toast_clink = make_crystal_clink(cup_atom, rate=1.06)

    # Anchor foley timings to actual dialogue beats (with brief defaults ~0.6s, ~5.0s, ~5.2s, ~10.2s)
    t_lucas_lean = 0.60
    t_claire_laugh = 5.00
    if len(lines) >= 2:
        d02 = lines[1]
        d02_laughs = [p["onsetSec"] for p in d02.get("laughPuffs", []) if p.get("cue") == "laugh"]
        if d02_laughs:
            t_claire_laugh = float(d02_laughs[0])
        else:
            t_claire_laugh = float(d02["startSec"]) + 0.55 * float(d02["durationSec"])
    t_chair_creak = min(total_sec - 0.8, t_claire_laugh + 0.18)

    # Toast clink sits in the warm post-D04 hold (default ~10.2 s, or ~0.25 s after D04 ends if later)
    speech_end = float(score.get("speechEndSec", 10.0))
    t_toast = max(10.20, min(total_sec - 0.90, speech_end + 0.18))
    if speech_end < 10.10:
        t_toast = 10.20

    place_stereo(foley_dry, cloth_lucas, t_lucas_lean, gain_db=-32.5, pan=-0.28)
    place_stereo(foley_dry, cloth_claire, t_claire_laugh, gain_db=-31.5, pan=0.28)
    place_stereo(foley_dry, chair_shift, t_chair_creak, gain_db=-28.5, pan=0.30)
    place_stereo(foley_dry, toast_clink, t_toast, gain_db=-23.5, pan=0.00)

    # Glue foley into the exact same bistro early-reflection room space
    f_rev_l = fftconvolve(foley_dry[:, 0], ir_l, mode="full")[:n_samples] * 0.95
    f_rev_r = fftconvolve(foley_dry[:, 1], ir_r, mode="full")[:n_samples] * 0.95
    foley_bus = foley_dry + np.stack([f_rev_l, f_rev_r], axis=1)

    # --- 3. Intimate Candlelit Bistro Ambience Bus (-43 dBFS) ---
    ambience_bus = make_bistro_ambience(n_samples, seed=409)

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

    # Engineering audit summary
    final_lufs = float(meter.integrated_loudness(mix_stereo))
    peak = float(np.max(np.abs(mix_stereo)))
    peak_dbfs = 20.0 * np.log10(max(peak, 1e-12))
    dc = float(np.max(np.abs(np.mean(mix_stereo, axis=0))))
    amb_db = 20.0 * np.log10(float(np.sqrt(np.mean(ambience_bus * ambience_bus))) + 1e-12)
    edge_jump = float(max(np.max(np.abs(mix_stereo[0])), np.max(np.abs(mix_stereo[-1]))))

    print(f"=== Table for Two — Master Mix -> {out_wav} ===")
    print(
        f"  {n_samples} samples ({total_sec:.3f}s @ {SR} Hz stereo) | "
        f"LUFS={final_lufs:.2f} | peak={peak_dbfs:.2f} dBFS | "
        f"ambience={amb_db:.1f} dBFS | DC={dc:.6f} | edge={edge_jump:.6f}"
    )
    print(
        f"  Foley cues: lucas_cloth={t_lucas_lean:.2f}s, claire_cloth={t_claire_laugh:.2f}s, "
        f"chair_creak={t_chair_creak:.2f}s, toast_clink={t_toast:.2f}s"
    )
    return out_wav


def main() -> None:
    ap = argparse.ArgumentParser(description="Master 48 kHz stereo candlelit bistro mix for 'Table for Two'")
    ap.add_argument(
        "audio_dir",
        nargs="?",
        type=Path,
        default=ROOT / "build" / "dinner_date" / "audio",
        help="Directory containing reading.json and normalized line WAVs",
    )
    ap.add_argument(
        "--out",
        type=Path,
        default=None,
        help="Output WAV path (defaults to <audio_dir>/dinner_mix.wav)",
    )
    args = ap.parse_args()
    mix(args.audio_dir, args.out)


if __name__ == "__main__":
    main()
