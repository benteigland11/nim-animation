#!/usr/bin/env python3
"""Reusable Hollywood Mecha / Transformer Robotic Vocalizer DSP Engine.

Transforms natural acted human speech, grunts, roars, and impacts into grounded
physical mechanical voices while preserving 100% speech intelligibility:
  - `titan`      : 40-tonne towering bruiser (deep formant-shifted chest, sub-octave
                   exhaust growl, long titanium cavity comb, hydraulic jaw/throat layer)
  - `scrapper`   : agile sports-car fighter (crisp athletic register, tight aluminum
                   chassis comb, metallic grille grit, fast micro-servo consonant ticks)
  - `car_grille` : scrapper projecting through closed vehicle-mode front grille speakers

Optional `short_circuit=True` adds system-failure pitch sag and electrical stutter glitches
for catastrophic damage roars.
"""
from __future__ import annotations

import subprocess
import tempfile
from dataclasses import dataclass
from pathlib import Path
from typing import Literal

import numpy as np
import soundfile as sf
from scipy import signal

DEPT_DIR = Path(__file__).resolve().parent
FOLEY_DIR = DEPT_DIR / "foley_lib"
TARGET_SR = 48000


@dataclass(frozen=True)
class MechaVoiceProfile:
    name: str
    pitch_semitones: float
    formant_shift_semitones: float
    sub_octave_mix: float
    sub_band: tuple[float, float]
    comb_delays_ms: tuple[float, ...]
    comb_feedback: float
    comb_wet: float
    comb_band: tuple[float, float]
    ring_freqs_hz: tuple[float, float]
    ring_wet_speech: float
    ring_wet_roar: float
    ring_band: tuple[float, float]
    servo_mix: float
    servo_atoms: tuple[str, ...]
    presence_band: tuple[float, float]
    presence_boost: float
    drive: float
    out_band: tuple[float, float]
    grille_mode: bool = False


PROFILES: dict[str, MechaVoiceProfile] = {
    "titan": MechaVoiceProfile(
        name="titan",
        pitch_semitones=-4.2,
        formant_shift_semitones=-2.2,
        sub_octave_mix=0.34,
        sub_band=(48.0, 210.0),
        comb_delays_ms=(3.7, 6.1, 9.4, 13.8),
        comb_feedback=0.40,
        comb_wet=0.28,
        comb_band=(240.0, 4000.0),
        ring_freqs_hz=(53.0, 113.0),
        ring_wet_speech=0.14,
        ring_wet_roar=0.24,
        ring_band=(360.0, 3400.0),
        servo_mix=0.14,
        servo_atoms=(
            "mech/hydraulic_clunk_1.wav",
            "mech/pneumatic_burst_2.wav",
            "mech/chain_drive_rev.wav",
        ),
        presence_band=(1050.0, 4600.0),
        presence_boost=0.45,
        drive=2.1,
        out_band=(42.0, 9200.0),
        grille_mode=False,
    ),
    "scrapper": MechaVoiceProfile(
        name="scrapper",
        pitch_semitones=-1.1,
        formant_shift_semitones=-0.7,
        sub_octave_mix=0.08,
        sub_band=(75.0, 240.0),
        comb_delays_ms=(2.3, 4.1, 6.7, 9.8),
        comb_feedback=0.35,
        comb_wet=0.22,
        comb_band=(480.0, 5600.0),
        ring_freqs_hz=(86.0, 179.0),
        ring_wet_speech=0.11,
        ring_wet_roar=0.18,
        ring_band=(620.0, 4800.0),
        servo_mix=0.11,
        servo_atoms=(
            "mech/pneumatic_burst_3.wav",
            "scifi/console_switch_click.wav",
            "mech/latch_slam_tight.wav",
        ),
        presence_band=(1350.0, 5400.0),
        presence_boost=0.52,
        drive=1.75,
        out_band=(85.0, 11200.0),
        grille_mode=False,
    ),
    "car_grille": MechaVoiceProfile(
        name="car_grille",
        pitch_semitones=-1.0,
        formant_shift_semitones=-0.5,
        sub_octave_mix=0.05,
        sub_band=(110.0, 260.0),
        comb_delays_ms=(1.9, 3.4, 5.6, 8.2),
        comb_feedback=0.42,
        comb_wet=0.28,
        comb_band=(520.0, 5400.0),
        ring_freqs_hz=(94.0, 196.0),
        ring_wet_speech=0.13,
        ring_wet_roar=0.19,
        ring_band=(650.0, 4600.0),
        servo_mix=0.09,
        servo_atoms=(
            "mech/pneumatic_burst_3.wav",
            "scifi/console_switch_click.wav",
        ),
        presence_band=(1200.0, 4800.0),
        presence_boost=0.60,
        drive=2.35,
        out_band=(210.0, 5800.0),
        grille_mode=True,
    ),
}


def _bp(x: np.ndarray, lo: float, hi: float, sr: int = TARGET_SR, order: int = 2) -> np.ndarray:
    nyq = 0.5 * sr
    lo_n = max(10.0, lo) / nyq
    hi_n = min(nyq * 0.94, hi) / nyq
    sos = signal.butter(order, [lo_n, hi_n], btype="band", output="sos")
    return signal.sosfilt(sos, x)


def _lp(x: np.ndarray, hi: float, sr: int = TARGET_SR, order: int = 2) -> np.ndarray:
    sos = signal.butter(order, min(0.47 * sr, hi) / (0.5 * sr), btype="low", output="sos")
    return signal.sosfilt(sos, x)


def _hp(x: np.ndarray, lo: float, sr: int = TARGET_SR, order: int = 2) -> np.ndarray:
    sos = signal.butter(order, max(10.0, lo) / (0.5 * sr), btype="high", output="sos")
    return signal.sosfilt(sos, x)


def _rubberband_shift(x: np.ndarray, sr: int, semitones: float, formant_semitones: float = 0.0, tempo: float = 1.0) -> np.ndarray:
    """High-quality pitch/formant shift via ffmpeg's built-in rubberband filter."""
    if abs(semitones) < 1e-3 and abs(formant_semitones) < 1e-3 and abs(tempo - 1.0) < 1e-3:
        return x.copy()
    # Preserve formants for pure pitch shift, then scale formants cleanly by combining
    # small resampling shift (shifts both pitch & formants) with formant-preserved rubberband.
    with tempfile.TemporaryDirectory() as td:
        inp = Path(td) / "in.wav"
        out = Path(td) / "out.wav"
        sf.write(inp, x.astype(np.float32), sr, subtype="FLOAT")

        pitch_ratio = 2.0 ** (semitones / 12.0)
        formant_ratio = 2.0 ** (formant_semitones / 12.0)
        # Step 1: rubberband shifts pitch to (pitch_ratio / formant_ratio) with preserved formants
        # and compensates tempo so final duration matches 1/tempo after asetrate formant shift.
        rb_pitch = pitch_ratio / formant_ratio
        rb_tempo = tempo / formant_ratio
        filters = [
            f"rubberband=pitch={rb_pitch:.6f}:tempo={rb_tempo:.6f}:formant=preserved:pitchq=quality:transients=crisp"
        ]
        if abs(formant_semitones) >= 0.05:
            filters.append(f"asetrate={sr * formant_ratio:.2f}")
            filters.append(f"aresample={sr}")

        cmd = [
            "ffmpeg", "-y", "-v", "error",
            "-i", str(inp),
            "-af", ",".join(filters),
            "-ar", str(sr),
            "-ac", "1",
            "-c:a", "pcm_f32le",
            str(out),
        ]
        subprocess.run(cmd, check=True)
        y, out_sr = sf.read(out, dtype="float64")
        assert out_sr == sr
        return y


def _metallic_comb_bank(x: np.ndarray, sr: int, delays_ms: tuple[float, ...], feedback: float) -> np.ndarray:
    """Short multi-tap metallic throat/chassis cavity resonator (alternating polarity)."""
    y = np.zeros_like(x)
    n = len(x)
    for idx, d_ms in enumerate(delays_ms):
        d = max(8, int(round(d_ms * 1e-3 * sr)))
        fb = feedback * (0.94 ** idx) * (1.0 if idx % 2 == 0 else -0.92)
        # Vectorized IIR comb via scipy lfilter: y[n] = x[n] + fb * y[n - d]
        a = np.zeros(d + 1, dtype=np.float64)
        a[0] = 1.0
        a[d] = -fb
        b = np.array([1.0], dtype=np.float64)
        tap = signal.lfilter(b, a, x)
        # Gentle high-frequency steel damping per tap
        y += _lp(tap, 5800.0 - 500.0 * idx, sr) / len(delays_ms)
    return y[:n]


def _envelope_fast(x: np.ndarray, sr: int, ms: float = 12.0) -> np.ndarray:
    win = max(16, int(round(ms * 1e-3 * sr)))
    w = np.hanning(win)
    w /= np.sum(w)
    env = np.sqrt(np.maximum(0.0, signal.oaconvolve(x * x, w, mode="same")))
    pk = float(np.max(env)) + 1e-9
    return env / pk


def _load_foley_loop(rel_path: str, n: int, sr: int, rng: np.random.Generator) -> np.ndarray:
    p = FOLEY_DIR / rel_path
    if not p.exists():
        return np.zeros(n, dtype=np.float64)
    a, asr = sf.read(p, dtype="float64")
    if a.ndim > 1:
        a = a.mean(axis=1)
    if asr != sr:
        a = signal.resample_poly(a, sr, asr)
    if len(a) < 64:
        return np.zeros(n, dtype=np.float64)
    # Trim leading silence
    env = np.abs(a)
    nz = np.where(env > 0.04 * float(np.max(env) + 1e-9))[0]
    if len(nz) > 32:
        a = a[nz[0] : nz[-1] + 1]
    out = np.zeros(n, dtype=np.float64)
    pos = 0
    while pos < n:
        # Random micro-varispeed slice so texture never repeats mechanically
        spd = float(rng.uniform(0.86, 1.18))
        seg_len = min(len(a), int(sr * 0.45))
        start = int(rng.integers(0, max(1, len(a) - seg_len + 1)))
        seg = a[start : start + seg_len]
        idx = np.arange(0, len(seg) - 1, spd)
        seg_r = np.interp(idx, np.arange(len(seg)), seg)
        take = min(len(seg_r), n - pos)
        # Smooth crossfade window
        fade = min(480, take // 4)
        w = np.ones(take, dtype=np.float64)
        if fade > 2:
            w[:fade] = np.linspace(0.0, 1.0, fade)
            w[-fade:] = np.linspace(1.0, 0.0, fade)
        out[pos : pos + take] += seg_r[:take] * w
        pos += max(1, take - fade)
    rms = float(np.sqrt(np.mean(out * out))) + 1e-9
    return out / rms


def _apply_short_circuit(y: np.ndarray, sr: int, rng: np.random.Generator) -> np.ndarray:
    """Power-failing pitch sag + two brief metallic arc-stutter drops for catastrophic injury roars."""
    n = len(y)
    if n < int(0.35 * sr):
        return y
    # Progressive pitch sag across the second half (down to 0.78x rate)
    u = np.linspace(0.0, 1.0, n)
    tail_u = np.maximum(0.0, (u - 0.35) / 0.65)
    rate_curve = np.where(u < 0.35, 1.0, 1.0 - 0.24 * (tail_u ** 1.45))
    pos = np.cumsum(rate_curve)
    pos = pos[pos < n - 1]
    sagged = np.interp(pos, np.arange(n), y)

    # Two brief power-cut stutters with electrical metallic arc crackle
    m = len(sagged)
    crackle = _load_foley_loop("outdoors/campfire_crackle_bed.wav", m, sr, rng)
    crackle = _bp(crackle, 900.0, 6800.0, sr)
    alarm = _load_foley_loop("scifi/hull_warning_alarm.wav", m, sr, rng)
    alarm = _bp(alarm, 420.0, 2600.0, sr)
    for frac, dur_s in [(0.52, 0.036), (0.74, 0.052)]:
        a = int(frac * m)
        b = min(m, a + int(dur_s * sr))
        if b > a + 32:
            sagged[a:b] *= 0.14
            sagged[a:b] += 0.22 * crackle[a:b] * float(np.max(np.abs(sagged)))
            sagged[a:b] += 0.08 * alarm[a:b] * float(np.max(np.abs(sagged)))
    return sagged


def mecha_vocalize(
    audio: np.ndarray,
    sr: int,
    profile_name: Literal["titan", "scrapper", "car_grille"] = "titan",
    *,
    is_roar: bool = False,
    short_circuit: bool = False,
    tempo: float = 1.0,
    extra_semitones: float = 0.0,
    seed: int = 101,
) -> tuple[np.ndarray, int]:
    """Process a mono dry human vocal take into a cinematic 48 kHz Transformer voice."""
    prof = PROFILES[profile_name]
    rng = np.random.default_rng(seed)

    x = np.asarray(audio, dtype=np.float64)
    if x.ndim > 1:
        x = x.mean(axis=1)
    if sr != TARGET_SR:
        from math import gcd
        g = gcd(int(sr), TARGET_SR)
        x = signal.resample_poly(x, TARGET_SR // g, int(sr) // g)
    x = x - float(np.mean(x))
    x = _hp(x, 40.0, TARGET_SR)

    # Trim excess silence while keeping clean breath onset & natural release
    env0 = _envelope_fast(x, TARGET_SR, ms=15.0)
    nz = np.where(env0 > 0.025)[0]
    if len(nz) > 64:
        a = max(0, int(nz[0]) - int(0.03 * TARGET_SR))
        b = min(len(x), int(nz[-1]) + int(0.06 * TARGET_SR))
        x = x[a:b]

    # Normalize dry input RMS before nonlinear stages
    rms0 = float(np.sqrt(np.mean(x * x))) + 1e-9
    x = x * (0.16 / rms0)

    # 1. Core formant-shaped pitch shift (keeps speech natural and massive, never chipmunk/mud)
    core = _rubberband_shift(
        x,
        TARGET_SR,
        semitones=prof.pitch_semitones + extra_semitones,
        formant_semitones=prof.formant_shift_semitones,
        tempo=tempo,
    )
    n = len(core)
    env = _envelope_fast(core, TARGET_SR, ms=14.0)
    # Fast consonant / attack transient detector for mechanical jaw/plate clicks
    env_fast = _envelope_fast(core, TARGET_SR, ms=4.0)
    env_slow = _envelope_fast(core, TARGET_SR, ms=34.0)
    attack_gate = np.clip((env_fast - 0.72 * env_slow) * 3.2, 0.0, 1.0)

    # 2. Sub-octave metallic chest growl (diesel exhaust throat rumble for titan)
    sub = np.zeros(n, dtype=np.float64)
    if prof.sub_octave_mix > 0.01:
        sub_raw = _rubberband_shift(core, TARGET_SR, semitones=-12.0, formant_semitones=-3.0, tempo=1.0)
        if len(sub_raw) >= n:
            sub_raw = sub_raw[:n]
        else:
            sub_raw = np.pad(sub_raw, (0, n - len(sub_raw)))
        sub = _bp(sub_raw, prof.sub_band[0], prof.sub_band[1], TARGET_SR)
        sub = np.tanh(sub * 2.4) / 2.4
        sub_rms = float(np.sqrt(np.mean(sub * sub))) + 1e-9
        core_rms = float(np.sqrt(np.mean(core * core))) + 1e-9
        sub = sub * (core_rms / sub_rms)

    # 3. Multi-tap hollow steel/aluminum throat cavity resonator
    comb = _metallic_comb_bank(core, TARGET_SR, prof.comb_delays_ms, prof.comb_feedback)
    comb = _bp(comb, prof.comb_band[0], prof.comb_band[1], TARGET_SR)
    comb_rms = float(np.sqrt(np.mean(comb * comb))) + 1e-9
    core_rms = float(np.sqrt(np.mean(core * core))) + 1e-9
    comb = comb * (core_rms / comb_rms)

    # 4. Subtle metallic voice-coil ring modulation (gentle FM flutter so it feels alive, not a static synth)
    t = np.arange(n, dtype=np.float64) / TARGET_SR
    f1, f2 = prof.ring_freqs_hz
    fm = 0.25 * np.sin(2.0 * np.pi * 6.5 * t) + 0.18 * env
    carrier = 0.65 * np.sin(2.0 * np.pi * f1 * t + fm) + 0.35 * np.sin(2.0 * np.pi * f2 * t - 0.6 * fm)
    ring_src = _bp(core, prof.ring_band[0], prof.ring_band[1], TARGET_SR)
    ring = _bp(ring_src * carrier, prof.ring_band[0], prof.ring_band[1] * 1.15, TARGET_SR)
    ring_rms = float(np.sqrt(np.mean(ring * ring))) + 1e-9
    ring = ring * (core_rms / ring_rms)
    ring_wet = prof.ring_wet_roar if is_roar else prof.ring_wet_speech

    # 5. Syllable- & plosive-gated mechanical servo / hydraulic vocal-plate articulation
    servo = np.zeros(n, dtype=np.float64)
    if prof.servo_mix > 0.005 and prof.servo_atoms:
        tex = np.zeros(n, dtype=np.float64)
        for atom in prof.servo_atoms:
            tex += _load_foley_loop(atom, n, TARGET_SR, rng)
        tex /= max(1, len(prof.servo_atoms))
        tex = _bp(tex, 520.0, 6200.0, TARGET_SR)
        # Gate tightly by syllable body + strong consonant attacks
        gate = np.clip(0.32 * (env ** 1.1) + 0.95 * attack_gate, 0.0, 1.0)
        servo = tex * gate * core_rms * 1.35

    # 6. Parallel dry presence-clarity core (keeps every consonant crisp & intelligible)
    presence = _bp(core, prof.presence_band[0], prof.presence_band[1], TARGET_SR)

    # Blend all layers
    y = (
        0.92 * core
        + prof.sub_octave_mix * sub
        + prof.comb_wet * comb
        + ring_wet * ring
        + prof.servo_mix * servo
        + prof.presence_boost * presence
    )

    # Optional closed car-grille cabinet resonance for vehicle-mode speech
    if prof.grille_mode:
        # Slight boxy front-grille formant bump around 380 Hz and 1650 Hz + speaker crunch
        y += 0.30 * _bp(y, 300.0, 520.0, TARGET_SR) + 0.28 * _bp(y, 1300.0, 2200.0, TARGET_SR)

    # Metallic speaker-grille soft-clipping (asymmetric warmth + robotic bite)
    y = np.tanh((y + 0.04 * (y * y) * np.sign(y)) * prof.drive) / np.tanh(prof.drive)
    y = _bp(y, prof.out_band[0], prof.out_band[1], TARGET_SR)

    if short_circuit:
        y = _apply_short_circuit(y, TARGET_SR, rng)
        y = _bp(y, prof.out_band[0], prof.out_band[1], TARGET_SR)

    # Smooth vocal bus leveling (2:1 soft-knee compression so quiet syllables never disappear)
    lev = _envelope_fast(y, TARGET_SR, ms=28.0)
    gain = np.where(lev > 0.22, (0.22 / np.maximum(lev, 1e-6)) ** 0.45, 1.0)
    y *= gain

    # Final edge fades & active RMS normalization (0.22 RMS, peak <= 0.92)
    n_out = len(y)
    fade_in = min(int(0.010 * TARGET_SR), n_out // 6)
    fade_out = min(int(0.025 * TARGET_SR), n_out // 5)
    if fade_in > 2:
        y[:fade_in] *= np.linspace(0.0, 1.0, fade_in)
    if fade_out > 2:
        y[-fade_out:] *= np.linspace(1.0, 0.0, fade_out)

    active = y[np.abs(y) > 0.04 * float(np.max(np.abs(y)) + 1e-9)]
    active_rms = float(np.sqrt(np.mean(active * active))) if len(active) > 32 else float(np.sqrt(np.mean(y * y)))
    y = y * (0.22 / (active_rms + 1e-9))
    mx = float(np.max(np.abs(y)))
    if mx > 0.92:
        y *= 0.92 / mx
    y -= float(np.mean(y))
    assert np.isfinite(y).all(), "Non-finite samples in mecha_vocalize output"
    return y, TARGET_SR
