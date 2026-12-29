"""AAA Hybrid Physical-Modeling & Real Acoustic Foley DSP Toolkit (Sound Design Department)."""

from __future__ import annotations

from functools import lru_cache
from pathlib import Path
from typing import Sequence
import numpy as np
from scipy import signal
import soundfile as sf
import pyloudnorm as pyln
from pedalboard import (
    Compressor,
    Distortion,
    HighpassFilter,
    Limiter,
    LowpassFilter,
    PeakFilter,
    Pedalboard,
)

SR = 48000
FOLEY_DIR = Path(__file__).resolve().parent / "foley_lib"


def ensure_stereo(x: np.ndarray) -> np.ndarray:
    """Return shape (2, N) float32 stereo array."""
    x = np.asarray(x, dtype=np.float32)
    if x.ndim == 1:
        return np.stack([x, x], axis=0)
    if x.shape[0] == 2:
        return x
    if x.shape[1] == 2:
        return x.T.copy()
    raise ValueError(f"Unexpected audio shape: {x.shape}")


def pan_mono(mono: np.ndarray, pan: float = 0.0) -> np.ndarray:
    """Constant-power stereo pan (-1.0 left .. +1.0 right) -> (2, N)."""
    p = float(np.clip(pan, -1.0, 1.0))
    angle = (p + 1.0) * (np.pi * 0.25)
    return np.stack([mono * np.cos(angle), mono * np.sin(angle)], axis=0).astype(np.float32)


def env_ad(n: int, attack_s: float, decay_s: float, curve: float = 1.6, sr: int = SR) -> np.ndarray:
    t = np.arange(n, dtype=np.float32) / sr
    a_n = max(1, int(attack_s * sr))
    env = np.zeros(n, dtype=np.float32)
    env[:a_n] = np.linspace(0.0, 1.0, a_n, dtype=np.float32) ** 0.7
    if a_n < n:
        rem = t[a_n:] - t[a_n]
        env[a_n:] = np.exp(-((rem / max(1e-4, decay_s)) ** curve))
    return env


@lru_cache(maxsize=64)
def _load_foley_raw(name: str) -> tuple[np.ndarray, int]:
    p = FOLEY_DIR / name
    if not p.is_file():
        raise FileNotFoundError(f"Missing foley stem: {p}")
    data, sr = sf.read(str(p), always_2d=True, dtype="float32")
    st = data.T if data.shape[1] == 2 else np.stack([data[:, 0], data[:, 0]], axis=0)
    # Trim leading silence below -48 dB so transients fire on exact sample 0
    mag = np.max(np.abs(st), axis=0)
    peak = float(np.max(mag)) + 1e-9
    idx = np.where(mag >= peak * 0.004)[0]
    if len(idx) > 0:
        start = max(0, int(idx[0]) - 24)
        st = st[:, start:]
    st = st / peak
    return st.astype(np.float32), int(sr)


def foley_sample(
    name: str,
    *,
    pitch: float = 1.0,
    dur_s: float | None = None,
    offset_s: float = 0.0,
    hp_hz: float | None = None,
    lp_hz: float | None = None,
    fade_out_s: float = 0.025,
    sr: int = SR,
) -> np.ndarray:
    """Load, pitch-shift (via crisp resampling), slice, and filter a real microphone-recorded CC0 foley stem."""
    st, src_sr = _load_foley_raw(name)
    # Effective playback step: >1 pitches up, <1 pitches down (rich heavy-metal slowing!)
    ratio = float(pitch) * (src_sr / float(sr))
    src_n = st.shape[1]
    start_src = int(offset_s * src_sr)
    if start_src >= src_n - 8:
        start_src = 0
    st = st[:, start_src:]
    src_n = st.shape[1]

    out_n = int(src_n / max(0.08, ratio))
    if dur_s is not None:
        out_n = min(out_n, max(32, int(dur_s * sr)))
    src_pos = np.arange(out_n, dtype=np.float64) * ratio
    src_pos = np.clip(src_pos, 0.0, src_n - 1.001)
    i0 = src_pos.astype(np.int64)
    frac = (src_pos - i0).astype(np.float32)
    out_l = st[0, i0] * (1.0 - frac) + st[0, i0 + 1] * frac
    out_r = st[1, i0] * (1.0 - frac) + st[1, i0 + 1] * frac
    out = np.stack([out_l, out_r], axis=0).astype(np.float32)

    if hp_hz is not None:
        sos = signal.butter(2, np.clip(hp_hz / (sr * 0.5), 1e-4, 0.96), btype="highpass", output="sos")
        out = signal.sosfilt(sos, out, axis=1).astype(np.float32)
    if lp_hz is not None:
        sos = signal.butter(2, np.clip(lp_hz / (sr * 0.5), 1e-4, 0.96), btype="lowpass", output="sos")
        out = signal.sosfilt(sos, out, axis=1).astype(np.float32)

    fo = min(out.shape[1] // 2, max(16, int(fade_out_s * sr)))
    out[:, -fo:] *= np.linspace(1.0, 0.0, fo, dtype=np.float32)
    peak = float(np.max(np.abs(out))) + 1e-9
    return (out / peak).astype(np.float32)


def foley_grain_cloud(
    names: Sequence[str],
    duration_s: float,
    density_hz: float,
    pitch_range: tuple[float, float],
    grain_s_range: tuple[float, float],
    rng: np.random.Generator,
    hp_hz: float | None = 120.0,
    lp_hz: float | None = 3800.0,
    sr: int = SR,
) -> np.ndarray:
    """AAA Granular Foley Cloud: scatters micro-slices of real acoustic recordings (cabasa, ratchet, shaker, tamtam)."""
    n = max(64, int(duration_s * sr))
    out = np.zeros((2, n), dtype=np.float64)
    count = max(6, int(duration_s * density_hz))

    for _ in range(count):
        stem = names[int(rng.integers(0, len(names)))]
        st, src_sr = _load_foley_raw(stem)
        g_s = float(rng.uniform(grain_s_range[0], grain_s_range[1]))
        pitch = float(rng.uniform(pitch_range[0], pitch_range[1]))
        max_off = max(0.0, (st.shape[1] / src_sr) - g_s * pitch - 0.02)
        off_s = float(rng.uniform(0.0, max_off * 0.65)) if max_off > 0.01 else 0.0
        grain = foley_sample(stem, pitch=pitch, dur_s=g_s, offset_s=off_s, fade_out_s=g_s * 0.35, sr=sr)
        g_n = grain.shape[1]
        if g_n < 16 or g_n >= n:
            continue
        win = np.hanning(g_n).astype(np.float32)
        start = int(rng.integers(0, n - g_n))
        amp = float(rng.uniform(0.28, 1.0) ** 1.2)
        pan = float(rng.uniform(-0.45, 0.45))
        lg = np.cos((pan + 1.0) * np.pi * 0.25)
        rg = np.sin((pan + 1.0) * np.pi * 0.25)
        out[0, start : start + g_n] += grain[0] * win * amp * lg
        out[1, start : start + g_n] += grain[1] * win * amp * rg

    out_f = out.astype(np.float32)
    if hp_hz is not None:
        sos = signal.butter(2, np.clip(hp_hz / (sr * 0.5), 1e-4, 0.96), btype="highpass", output="sos")
        out_f = signal.sosfilt(sos, out_f, axis=1).astype(np.float32)
    if lp_hz is not None:
        sos = signal.butter(2, np.clip(lp_hz / (sr * 0.5), 1e-4, 0.96), btype="lowpass", output="sos")
        out_f = signal.sosfilt(sos, out_f, axis=1).astype(np.float32)
    peak = float(np.max(np.abs(out_f))) + 1e-9
    return (out_f / peak).astype(np.float32)


def modal_strike(
    duration_s: float,
    modes_hz: Sequence[float],
    amps: Sequence[float],
    decays_s: Sequence[float],
    pitch_drop_ratio: float = 0.0,
    drop_tau_s: float = 0.025,
    fm_bite: float = 0.0,
    cluster_spread: float = 0.022,
    rng: np.random.Generator | None = None,
    sr: int = SR,
) -> np.ndarray:
    """
    Physical-modeling clustered modal resonator + chaotic broadband contact exciter.
    Each mode spawns detuned micro-sidebands (killing the pure-sine xylophone tell) plus
    a short broadband contact-crush impulse at t=0.
    """
    n = max(1, int(duration_s * sr))
    t = np.arange(n, dtype=np.float64) / sr
    out = np.zeros(n, dtype=np.float64)
    if rng is None:
        rng = np.random.default_rng(42)

    # 1. Broadband mechanical contact-crush exciter (2..8 ms)
    exc_n = min(n, int(0.012 * sr))
    exc = rng.standard_normal(exc_n) * np.exp(-np.arange(exc_n) / (0.0022 * sr))
    sos = signal.butter(2, [180.0 / (sr * 0.5), 4200.0 / (sr * 0.5)], btype="bandpass", output="sos")
    exc = signal.sosfilt(sos, exc)
    exc = exc / (np.max(np.abs(exc)) + 1e-9)
    out[:exc_n] += exc * 0.42

    # 2. Clustered inharmonic modal bank (3 micro-detuned partials per mode -> messy real metal/rock)
    for f0, a, tau in zip(modes_hz, amps, decays_s):
        if f0 >= sr * 0.46 or a <= 0.0:
            continue
        sub_ratios = (1.0, 1.0 + cluster_spread * rng.uniform(0.6, 1.4), 1.0 - cluster_spread * rng.uniform(0.5, 1.2))
        sub_amps = (0.56, 0.24, 0.20)
        for sr_mul, sa in zip(sub_ratios, sub_amps):
            fm_f = f0 * sr_mul
            phase0 = rng.uniform(0.0, 2.0 * np.pi)
            if pitch_drop_ratio != 0.0:
                inst_phase = 2.0 * np.pi * fm_f * (
                    t + pitch_drop_ratio * drop_tau_s * (1.0 - np.exp(-t / max(1e-4, drop_tau_s)))
                )
            else:
                inst_phase = 2.0 * np.pi * fm_f * t

            if fm_bite > 0.0:
                mod_env = np.exp(-t / max(0.004, tau * 0.22))
                inst_phase = inst_phase + fm_bite * mod_env * np.sin(2.0 * np.pi * (fm_f * 2.73) * t + phase0)

            env = np.exp(-t / max(1e-4, tau * rng.uniform(0.85, 1.15)))
            att = np.minimum(1.0, t / 0.0005)
            out += (a * sa) * att * env * np.sin(inst_phase + phase0)

    # Subtle asymmetric physical saturation (even harmonics from mechanical stiffness)
    out = np.tanh(out * 1.15 + 0.14 * (out ** 2))
    peak = float(np.max(np.abs(out))) + 1e-9
    return (out / peak).astype(np.float32)


def band_noise(
    duration_s: float,
    low_hz: float,
    high_hz: float,
    rng: np.random.Generator,
    order: int = 4,
    sr: int = SR,
) -> np.ndarray:
    n = max(1, int(duration_s * sr))
    raw = rng.standard_normal(n).astype(np.float64)
    nyq = sr * 0.5
    lo = np.clip(low_hz / nyq, 1e-4, 0.96)
    hi = np.clip(high_hz / nyq, lo + 0.005, 0.98)
    sos = signal.butter(order, [lo, hi], btype="bandpass", output="sos")
    out = signal.sosfilt(sos, raw)
    peak = np.max(np.abs(out)) + 1e-9
    return (out / peak).astype(np.float32)


def granular_regolith(
    duration_s: float,
    density_hz: float,
    grain_ms_range: tuple[float, float],
    freq_range_hz: tuple[float, float],
    rng: np.random.Generator,
    sr: int = SR,
) -> np.ndarray:
    """Hybrid regolith crunch: real cabasa/shaker micro-grains + broadband basalt fracture bursts."""
    real_cloud = foley_grain_cloud(
        ["cabasa-a.wav", "cabasa-b.wav", "shaker-lo-a.wav", "shaker-lo-b.wav"],
        duration_s=duration_s,
        density_hz=min(120.0, density_hz * 0.55),
        pitch_range=(0.28, 0.68),
        grain_s_range=(0.018, 0.065),
        rng=rng,
        hp_hz=max(80.0, freq_range_hz[0]),
        lp_hz=min(4200.0, freq_range_hz[1] * 1.4),
        sr=sr,
    )
    mono_real = 0.5 * (real_cloud[0] + real_cloud[1])
    # Layer micro-impulses for ultra-dry lunar electrostatic basalt snap
    n = len(mono_real)
    snaps = np.zeros(n, dtype=np.float64)
    for _ in range(max(6, int(duration_s * density_hz * 0.35))):
        g_n = max(16, int(rng.uniform(grain_ms_range[0], grain_ms_range[1]) * sr / 1000.0))
        if g_n >= n:
            continue
        start = int(rng.integers(0, n - g_n))
        raw = rng.standard_normal(g_n) * np.hanning(g_n) * np.exp(-np.linspace(0.0, 3.2, g_n))
        snaps[start : start + g_n] += raw * rng.uniform(0.2, 0.9)
    nyq = sr * 0.5
    sos = signal.butter(
        2,
        [np.clip(freq_range_hz[0] / nyq, 0.002, 0.90), np.clip(freq_range_hz[1] / nyq, 0.05, 0.95)],
        btype="bandpass",
        output="sos",
    )
    snaps = signal.sosfilt(sos, snaps)
    snaps = snaps / (np.max(np.abs(snaps)) + 1e-9)
    out = 0.68 * mono_real + 0.38 * snaps.astype(np.float32)
    return (out / (np.max(np.abs(out)) + 1e-9)).astype(np.float32)


def servo_whine(
    duration_s: float,
    f_start_hz: float,
    f_end_hz: float,
    pwm_carrier_hz: float = 2400.0,
    gear_ratio: float = 3.17,
    rng: np.random.Generator | None = None,
    sr: int = SR,
) -> np.ndarray:
    """
    Physical Commutator & Gear-Tooth Servo: replaces clean sine stacks with actual
    pulsed gear-tooth mesh impulses, torque sag, real ratchet/bearing grit, and subtle PWM.
    """
    if rng is None:
        rng = np.random.default_rng(7)
    n = max(64, int(duration_s * sr))
    t = np.arange(n, dtype=np.float64) / sr
    u = t / max(1e-4, duration_s)
    # Realistic nonlinear mechanical torque ramp + subtle load wobble
    s_curve = (u * u * (3.0 - 2.0 * u)) + 0.03 * np.sin(2.0 * np.pi * 5.2 * t)
    f_inst = np.maximum(24.0, f_start_hz + (f_end_hz - f_start_hz) * s_curve)
    phase = 2.0 * np.pi * np.cumsum(f_inst) / sr

    # Sharp commutator / gear-tooth impulse train (rectified narrow teeth, NOT pure sine!)
    teeth = np.power(0.5 + 0.5 * np.sin(phase * gear_ratio), 6.0) - 0.12
    # Asymmetric brushless rotor torque
    rotor = np.tanh(1.6 * np.sin(phase) + 0.55 * np.sin(phase * 2.0 + 0.4)) * 0.42
    # Real recorded ratchet/cabasa mechanical bearing & gear friction
    grit = foley_grain_cloud(
        ["ratchet.wav", "cabasa-a.wav"],
        duration_s=duration_s,
        density_hz=55.0,
        pitch_range=(0.45, 1.15),
        grain_s_range=(0.020, 0.055),
        rng=rng,
        hp_hz=350.0,
        lp_hz=4200.0,
        sr=sr,
    )
    grit_m = 0.5 * (grit[0] + grit[1])
    # Subtle PWM inverter carrier modulated by tooth load
    pwm = 0.05 * np.sin(2.0 * np.pi * pwm_carrier_hz * t) * (0.55 + 0.45 * np.sin(phase))
    out = 0.36 * rotor + 0.38 * teeth + 0.42 * grit_m + pwm
    return (out / (np.max(np.abs(out)) + 1e-9)).astype(np.float32)


def build_chassis_ir(
    profile: str = "chassis_aluminum",
    rng: np.random.Generator | None = None,
    sr: int = SR,
) -> np.ndarray:
    """Short physical-frame or lunar-crust impulse response (stereo 2, N)."""
    if rng is None:
        rng = np.random.default_rng(101)

    if profile == "chassis_aluminum":
        length_s = 0.11
        modes = [178.0, 342.0, 615.0, 1080.0, 1890.0, 3120.0]
        amps = [0.42, 0.52, 0.44, 0.36, 0.28, 0.18]
        decays = [0.044, 0.036, 0.028, 0.022, 0.016, 0.011]
    elif profile == "chassis_composite":
        length_s = 0.08
        modes = [142.0, 295.0, 560.0, 980.0, 1740.0]
        amps = [0.48, 0.45, 0.36, 0.26, 0.16]
        decays = [0.028, 0.022, 0.017, 0.013, 0.009]
    elif profile == "lunar_crust_basalt":
        length_s = 0.48
        modes = [64.0, 108.0, 172.0, 285.0, 460.0]
        amps = [0.55, 0.48, 0.36, 0.24, 0.14]
        decays = [0.22, 0.18, 0.13, 0.09, 0.055]
    else:
        raise ValueError(f"Unknown IR profile: {profile}")

    n = int(length_s * sr)
    ir_l = np.zeros(n, dtype=np.float32)
    ir_r = np.zeros(n, dtype=np.float32)
    ir_l[0] = 1.0
    ir_r[0] = 1.0

    body_l = modal_strike(length_s, modes, amps, decays, rng=rng, sr=sr) * 0.18
    modes_r = [m * rng.uniform(0.985, 1.015) for m in modes]
    body_r = modal_strike(length_s, modes_r, amps, decays, rng=rng, sr=sr) * 0.18

    for delay_ms, gain in [(1.2, 0.15), (2.9, 0.09), (5.1, 0.05)]:
        idx_l = int(delay_ms * sr / 1000.0)
        idx_r = int((delay_ms + 0.32) * sr / 1000.0)
        if idx_l < n:
            ir_l[idx_l] += gain
        if idx_r < n:
            ir_r[idx_r] += gain

    ir_l += body_l
    ir_r += body_r
    norm = max(np.sqrt(np.sum(ir_l ** 2)), np.sqrt(np.sum(ir_r ** 2)), 1e-6)
    return np.stack([ir_l / norm, ir_r / norm], axis=0).astype(np.float32)


def convolve_chassis(stereo: np.ndarray, profile: str = "chassis_aluminum", wet: float = 0.34) -> np.ndarray:
    st = ensure_stereo(stereo)
    ir = build_chassis_ir(profile)
    n = st.shape[1]
    wet_l = signal.fftconvolve(st[0], ir[0], mode="full")[:n]
    wet_r = signal.fftconvolve(st[1], ir[1], mode="full")[:n]
    out = (1.0 - wet) * st + wet * np.stack([wet_l, wet_r], axis=0)
    return out.astype(np.float32)


def geophone_transducer(
    stereo: np.ndarray,
    mode: str = "ground_geophone",
    sr: int = SR,
) -> np.ndarray:
    """
    True Piezo Contact-Geophone Transducer (Fixed Muffled-Blanket Bug!):
      - Vacuum kills airborne room-wash and >5 kHz wind hiss, NOT crisp solid-borne
        1.2-4.2 kHz mechanical/gravel transients bolted directly to metal!
      - Keeps sub-crustal weight tight and controlled while giving tactile piezo bite.
    """
    st = ensure_stereo(stereo)
    if mode == "ground_geophone":
        board = Pedalboard(
            [
                HighpassFilter(cutoff_frequency_hz=30.0),
                PeakFilter(cutoff_frequency_hz=78.0, gain_db=1.8, q=1.2),
                PeakFilter(cutoff_frequency_hz=320.0, gain_db=1.6, q=1.5),
                PeakFilter(cutoff_frequency_hz=1650.0, gain_db=2.8, q=1.3),
                LowpassFilter(cutoff_frequency_hz=4200.0),
            ]
        )
        return board(st, sr).astype(np.float32)
    elif mode == "chassis_piezo":
        board = Pedalboard(
            [
                HighpassFilter(cutoff_frequency_hz=45.0),
                PeakFilter(cutoff_frequency_hz=240.0, gain_db=1.5, q=1.8),
                PeakFilter(cutoff_frequency_hz=1450.0, gain_db=2.6, q=1.6),
                PeakFilter(cutoff_frequency_hz=3100.0, gain_db=2.0, q=1.8),
                LowpassFilter(cutoff_frequency_hz=6200.0),
            ]
        )
        return board(st, sr).astype(np.float32)
    else:
        raise ValueError(f"Unknown geophone transducer mode: {mode}")


def lunar_crust_ring(
    duration_s: float,
    intensity: float = 0.40,
    base_hz: float = 68.0,
    rng: np.random.Generator | None = None,
    sr: int = SR,
) -> np.ndarray:
    """Apollo dry-bell lunar crustal ring built from real pitched-down tamtam resonance + clustered basalt modes."""
    if rng is None:
        rng = np.random.default_rng(77)
    # Real recorded tamtam pitched down -> organic, chaotic metallic/mineral dry-bell ring!
    tam = foley_sample("tamtam-a.wav", pitch=0.34 * (base_hz / 68.0), dur_s=duration_s, hp_hz=42.0, lp_hz=950.0, sr=sr)
    n = int(duration_s * sr)
    out = np.zeros((2, n), dtype=np.float32)
    m = min(n, tam.shape[1])
    out[:, :m] = tam[:, :m] * env_ad(m, 0.045, duration_s * 0.55, curve=1.2, sr=sr)
    return (out * intensity).astype(np.float32)


def make_seamless_loop(stereo: np.ndarray, loop_s: float, crossfade_s: float = 0.35, sr: int = SR) -> np.ndarray:
    st = ensure_stereo(stereo)
    n_loop = int(round(loop_s * sr))
    n_xf = int(round(crossfade_s * sr))
    if st.shape[1] < n_loop + n_xf:
        n_xf = min(n_xf, st.shape[1] - n_loop)
    if n_xf <= 0:
        raise ValueError(f"Input audio too short ({st.shape[1]}) for loop ({n_loop}) + crossfade")

    body = st[:, :n_loop].copy()
    tail = st[:, n_loop : n_loop + n_xf]
    theta = np.linspace(0.0, np.pi * 0.5, n_xf, dtype=np.float32)
    body[:, :n_xf] = body[:, :n_xf] * np.sin(theta) + tail * np.cos(theta)
    return body.astype(np.float32)


def apply_edge_fades(stereo: np.ndarray, fade_in_ms: float = 1.5, fade_out_ms: float = 8.0, sr: int = SR) -> np.ndarray:
    st = ensure_stereo(stereo).copy()
    n = st.shape[1]
    fi = min(n // 4, max(1, int(fade_in_ms * sr / 1000.0)))
    fo = min(n // 2, max(1, int(fade_out_ms * sr / 1000.0)))
    st[:, :fi] *= np.linspace(0.0, 1.0, fi, dtype=np.float32)
    st[:, -fo:] *= np.linspace(1.0, 0.0, fo, dtype=np.float32)
    return st


def master_sfx(
    stereo: np.ndarray,
    *,
    hp_hz: float = 28.0,
    lp_hz: float = 14500.0,
    drive_db: float = 0.0,
    comp_threshold_db: float = -14.0,
    comp_ratio: float = 2.5,
    peak_eq_hz: float | None = None,
    peak_eq_db: float = 0.0,
    target_lufs: float = -18.0,
    max_peak_db: float = -1.5,
    is_loop: bool = False,
    sr: int = SR,
) -> np.ndarray:
    st = ensure_stereo(stereo)
    st = st - np.mean(st, axis=1, keepdims=True)

    plugins = [HighpassFilter(cutoff_frequency_hz=hp_hz)]
    if peak_eq_hz is not None and abs(peak_eq_db) > 0.1:
        plugins.append(PeakFilter(cutoff_frequency_hz=peak_eq_hz, gain_db=peak_eq_db, q=1.4))
    if drive_db > 0.1:
        plugins.append(Distortion(drive_db=drive_db))
    plugins.append(LowpassFilter(cutoff_frequency_hz=lp_hz))
    plugins.append(Compressor(threshold_db=comp_threshold_db, ratio=comp_ratio, attack_ms=4.0, release_ms=65.0))
    plugins.append(Limiter(threshold_db=max_peak_db, release_ms=40.0))

    board = Pedalboard(plugins)
    if is_loop:
        pad_n = min(st.shape[1] // 2, int(0.5 * sr))
        padded = np.concatenate([st[:, -pad_n:], st], axis=1)
        processed = board(padded, sr)[:, pad_n:]
    else:
        processed = board(st, sr)
    processed = processed - np.mean(processed, axis=1, keepdims=True)

    dur_s = processed.shape[1] / sr
    if dur_s >= 0.45:
        meter = pyln.Meter(sr)
        lufs = float(meter.integrated_loudness(processed.T))
        if np.isfinite(lufs) and lufs > -70.0:
            gain_db = np.clip(target_lufs - lufs, -18.0, 18.0)
            processed = processed * (10.0 ** (gain_db / 20.0))
    else:
        rms_db = 20.0 * np.log10(float(np.sqrt(np.mean(processed ** 2))) + 1e-9)
        gain_db = np.clip((target_lufs + 2.0) - rms_db, -18.0, 18.0)
        processed = processed * (10.0 ** (gain_db / 20.0))

    ceiling_lin = 10.0 ** (max_peak_db / 20.0)
    cur_peak = float(np.max(np.abs(processed)))
    if cur_peak > ceiling_lin:
        processed = processed * (ceiling_lin / cur_peak)

    if not is_loop:
        processed = apply_edge_fades(processed, fade_in_ms=1.0, fade_out_ms=6.0, sr=sr)

    return np.clip(processed, -0.99, 0.99).astype(np.float32)


def save_wav(path: str | Path, stereo: np.ndarray, sr: int = SR) -> Path:
    p = Path(path)
    p.parent.mkdir(parents=True, exist_ok=True)
    st = ensure_stereo(stereo)
    sf.write(str(p), st.T, sr, subtype="PCM_16")
    return p
