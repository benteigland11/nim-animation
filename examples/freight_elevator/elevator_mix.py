"""5-Bus Industrial Thriller Studio Mixer, Mastering Chain & QA Gate for Freight Elevator Drop."""
from __future__ import annotations

import json
from pathlib import Path
import sys

import numpy as np
import soundfile as sf
from scipy import ndimage, signal

DEPARTMENT = Path(__file__).resolve().parents[2] / "departments" / "sound-design"
sys.path.insert(0, str(DEPARTMENT))

import pyloudnorm as pyln
from pedalboard import (
    Compressor,
    HighpassFilter,
    LowpassFilter,
    PeakFilter,
    Pedalboard,
)
from dsp import apply_edge_fades, master_sfx
from validate import audit_sfx

SAMPLE_RATE = 48000
TARGET_LUFS = -14.0
CEILING_DB = -1.65  # Strict ceiling guaranteeing peak < -1.5 dBFS after 16-bit PCM quantization
HP_HZ = 28.0

ELEVATOR_BEATS = [
    {"name": "steady_descent_motor", "start_s": 0.00, "end_s": 2.39},
    {"name": "cable_snap_and_freefall_drop", "start_s": 2.39, "end_s": 2.675},
    {"name": "emergency_catch_slam", "start_s": 2.675, "end_s": 2.74},
    {"name": "cart_toolboxes_and_cascade", "start_s": 2.74, "end_s": 4.65},
    {"name": "stillness_and_lamp_creaks", "start_s": 4.65, "end_s": 8.00},
]

# Calibrated 5-bus mix gains (linear) before per-bus studio EQ & sidechain ducking
BUS_GAINS = {
    "bus1_shaft_motor": 1.18,
    "bus2_snap_catch": 1.28,
    "bus3_cart_toolboxes": 1.12,
    "bus4_tool_cascade": 0.96,
    "bus5_lamp_creaks": 0.62,
}


def load_stem(path: Path, expected_samples: int) -> np.ndarray:
    """Load interleaved float32 stereo PCM stem as (2, N) float32 array."""
    if not path.is_file():
        raise FileNotFoundError(f"Missing stereo stem: {path}")
    arr = np.fromfile(path, dtype=np.float32).reshape(-1, 2)
    if len(arr) != expected_samples:
        raise ValueError(f"Stem {path.name} sample count {len(arr)} != expected {expected_samples}")
    if not np.isfinite(arr).all():
        raise ValueError(f"Non-finite samples in stem {path.name}")
    return arr.T.astype(np.float32, copy=True)


def envelope_follower(stereo: np.ndarray, rate: int, attack_ms: float, release_ms: float) -> np.ndarray:
    """Fast rectified peak envelope detector for cinematic sidechain ducking."""
    det = np.max(np.abs(stereo), axis=0).astype(np.float64)
    atk = 1.0 - np.exp(-1.0 / max(1.0, (attack_ms * 1e-3) * rate))
    rel = 1.0 - np.exp(-1.0 / max(1.0, (release_ms * 1e-3) * rate))
    env = np.empty_like(det)
    cur = 0.0
    for i in range(len(det)):
        v = det[i]
        cur += (v - cur) * (atk if v > cur else rel)
        env[i] = cur
    return env.astype(np.float32)


def sidechain_gain(
    env: np.ndarray,
    *,
    threshold: float,
    knee: float,
    max_duck_db: float,
) -> np.ndarray:
    """Compute smooth linear gain reduction curve in (0, 1] from sidechain envelope."""
    over = np.maximum(0.0, env - threshold)
    amt = np.tanh(over / max(1e-4, knee))
    return (10.0 ** ((max_duck_db * amt) / 20.0)).astype(np.float32)


def process_buses(stems: dict[str, np.ndarray], rate: int) -> tuple[np.ndarray, dict[str, dict]]:
    """Sculpt each of the 5 buses individually, apply dramatic sidechain ducking, and sum."""
    shaft = stems["bus1_shaft_motor"] * BUS_GAINS["bus1_shaft_motor"]
    snap_catch = stems["bus2_snap_catch"] * BUS_GAINS["bus2_snap_catch"]
    cart_boxes = stems["bus3_cart_toolboxes"] * BUS_GAINS["bus3_cart_toolboxes"]
    tools = stems["bus4_tool_cascade"] * BUS_GAINS["bus4_tool_cascade"]
    lamp = stems["bus5_lamp_creaks"] * BUS_GAINS["bus5_lamp_creaks"]

    # 1) Bus 1: Brick Shaft Room Tone, Traction Motor & Freefall Whoosh
    shaft = Pedalboard([
        HighpassFilter(cutoff_frequency_hz=34.0),
        PeakFilter(cutoff_frequency_hz=92.0, gain_db=1.4, q=0.9),
        PeakFilter(cutoff_frequency_hz=310.0, gain_db=-2.2, q=1.0),
        PeakFilter(cutoff_frequency_hz=1850.0, gain_db=1.2, q=1.1),
        LowpassFilter(cutoff_frequency_hz=10500.0),
    ])(shaft, rate)

    # 2) Bus 2: Cable Snap & Massive Emergency-Catch Slam — visceral 42-85 Hz shockwave + fierce rail bite
    snap_catch = Pedalboard([
        HighpassFilter(cutoff_frequency_hz=28.0),
        PeakFilter(cutoff_frequency_hz=58.0, gain_db=3.8, q=1.05),
        PeakFilter(cutoff_frequency_hz=2450.0, gain_db=2.4, q=1.25),
        LowpassFilter(cutoff_frequency_hz=14500.0),
    ])(snap_catch, rate)

    # 3) Bus 3: Heavy Wheeled Cart & Hollow Enameled Steel Toolboxes
    cart_boxes = Pedalboard([
        HighpassFilter(cutoff_frequency_hz=36.0),
        PeakFilter(cutoff_frequency_hz=118.0, gain_db=2.0, q=1.1),
        PeakFilter(cutoff_frequency_hz=1650.0, gain_db=2.2, q=1.2),
        LowpassFilter(cutoff_frequency_hz=13500.0),
        Compressor(threshold_db=-14.0, ratio=1.8, attack_ms=6.0, release_ms=70.0),
    ])(cart_boxes, rate)

    # 4) Bus 4: Cascading Clattering Wrenches, Hammer & Brass Oil Can — crisp stereo metallic sparkle
    tools = Pedalboard([
        HighpassFilter(cutoff_frequency_hz=160.0),
        PeakFilter(cutoff_frequency_hz=2900.0, gain_db=2.4, q=1.25),
        PeakFilter(cutoff_frequency_hz=6200.0, gain_db=1.6, q=1.35),
        LowpassFilter(cutoff_frequency_hz=15000.0),
        Compressor(threshold_db=-15.0, ratio=1.7, attack_ms=4.0, release_ms=55.0),
    ])(tools, rate)

    # 5) Bus 5: Overhead Swinging Lamp Guard Creaks & Filament Flicker — razor-clear in the stillness
    lamp = Pedalboard([
        HighpassFilter(cutoff_frequency_hz=54.0),
        PeakFilter(cutoff_frequency_hz=2100.0, gain_db=2.0, q=1.25),
        PeakFilter(cutoff_frequency_hz=4400.0, gain_db=1.4, q=1.4),
        LowpassFilter(cutoff_frequency_hz=12000.0),
    ])(lamp, rate)

    # Dynamic sidechain ducking:
    # - Cable snap & emergency-catch slam (t = 2.40 & 2.68 s) heavily duck the shaft bed (-8.5 dB)
    #   so the catch slam explodes out of the 0.28 s freefall drop with huge theatrical contrast!
    # - Cart slams & cascading tools gently carve space in the shaft bed (-3.5 dB)
    catch_env = envelope_follower(snap_catch, rate, attack_ms=2.5, release_ms=175.0)
    debris_env = envelope_follower(cart_boxes + tools, rate, attack_ms=5.0, release_ms=110.0)

    g_shaft = (
        sidechain_gain(catch_env, threshold=0.035, knee=0.20, max_duck_db=-8.5)
        * sidechain_gain(debris_env, threshold=0.045, knee=0.24, max_duck_db=-3.5)
    )
    shaft = shaft * g_shaft[None, :]

    buses = {
        "bus1_shaft_motor": shaft,
        "bus2_snap_catch": snap_catch,
        "bus3_cart_toolboxes": cart_boxes,
        "bus4_tool_cascade": tools,
        "bus5_lamp_creaks": lamp,
    }
    bus_stats: dict[str, dict] = {}
    for name, b in buses.items():
        rms = float(np.sqrt(np.mean(b ** 2)))
        pk = float(np.max(np.abs(b)))
        bus_stats[name] = {
            "rms_dbfs": round(float(20.0 * np.log10(max(rms, 1e-9))), 2),
            "peak_dbfs": round(float(20.0 * np.log10(max(pk, 1e-9))), 2),
        }

    summed = shaft + snap_catch + cart_boxes + tools + lamp
    # Pre-normalize headroom gently before master_sfx so master compression stays open & punchy
    pre_pk = float(np.max(np.abs(summed)))
    if pre_pk > 0.72:
        summed = summed * (0.72 / pre_pk)
    return summed.T.astype(np.float64), bus_stats


def lookahead_limit(
    stereo: np.ndarray,
    *,
    ceiling_db: float = CEILING_DB,
    lookahead_ms: float = 4.0,
    release_ms: float = 65.0,
    rate: int = SAMPLE_RATE,
) -> np.ndarray:
    """Transparent zero-makeup-gain lookahead brickwall limiter (preserves thriller dynamic crest)."""
    ceiling_lin = float(10.0 ** (ceiling_db / 20.0))
    peak_env = np.max(np.abs(stereo), axis=0).astype(np.float64)
    la_samp = max(3, int(round((lookahead_ms * 1e-3) * rate)))
    peak_la = ndimage.maximum_filter1d(peak_env, size=la_samp, mode="nearest")
    raw_gain = np.minimum(1.0, ceiling_lin / np.maximum(peak_la, 1e-9))

    atk = 1.0 - np.exp(-1.0 / max(1.0, 0.0010 * rate))
    rel = 1.0 - np.exp(-1.0 / max(1.0, (release_ms * 1e-3) * rate))
    g_smooth = np.empty_like(raw_gain)
    cur = 1.0
    for i in range(len(raw_gain)):
        tgt = raw_gain[i]
        cur += (tgt - cur) * (atk if tgt < cur else rel)
        g_smooth[i] = min(cur, tgt)

    out = stereo * g_smooth[None, :]
    mx = float(np.max(np.abs(out)))
    if mx > ceiling_lin:
        out = out * (ceiling_lin / mx)
    return out.astype(np.float32)


def studio_master(
    audio_lr: np.ndarray,
    rate: int = SAMPLE_RATE,
    hp_hz: float = HP_HZ,
    target_lufs: float = TARGET_LUFS,
    ceiling_db: float = CEILING_DB,
) -> np.ndarray:
    """Department dsp.py mastering: 28 Hz HPF -> gentle bus glue -> exact -14.0 LUFS -> lookahead ceiling."""
    st = audio_lr.T.astype(np.float32, copy=True)
    st = st - np.mean(st, axis=1, keepdims=True)

    # 1) Department master_sfx pass (28 Hz HPF + gentle 1.65:1 bus glue + initial loudness leveling)
    st = master_sfx(
        st,
        hp_hz=hp_hz,
        lp_hz=16000.0,
        drive_db=0.0,
        comp_threshold_db=-11.5,
        comp_ratio=1.65,
        target_lufs=target_lufs,
        max_peak_db=ceiling_db,
        is_loop=False,
        sr=rate,
    )

    # 2) Precision ITU-R BS.1770 -14.0 LUFS convergence with transparent lookahead limiting
    dur_s = st.shape[1] / float(rate)
    if dur_s >= 0.45:
        meter = pyln.Meter(rate)
        for _ in range(10):
            cur_lufs = float(meter.integrated_loudness(st.T))
            if not np.isfinite(cur_lufs) or abs(target_lufs - cur_lufs) <= 0.03:
                break
            trim_db = float(np.clip(target_lufs - cur_lufs, -6.0, 6.0))
            st = st * float(10.0 ** (trim_db / 20.0))
            st = lookahead_limit(st, ceiling_db=ceiling_db, lookahead_ms=4.0, release_ms=65.0, rate=rate)

    # Zero DC offset + strict peak ceiling safety + raised-cosine edge fades
    st = st - np.mean(st, axis=1, keepdims=True)
    ceiling_lin = float(10.0 ** (ceiling_db / 20.0))
    peak = float(np.max(np.abs(st)))
    if peak > ceiling_lin:
        st = st * (ceiling_lin / peak)
    st = apply_edge_fades(st, fade_in_ms=8.0, fade_out_ms=90.0, sr=rate)
    return st.T.astype(np.float64)


def beat_metrics(audio_lr: np.ndarray, rate: int, beats: list[dict]) -> list[dict]:
    """Compute per-beat RMS, peak, spectral centroid, and sub-120 Hz energy share."""
    out: list[dict] = []
    for beat in beats:
        s0 = max(0, int(round(beat["start_s"] * rate)))
        s1 = min(len(audio_lr), int(round(beat["end_s"] * rate)))
        if s1 <= s0:
            continue
        seg = audio_lr[s0:s1]
        mono = seg.mean(axis=1)
        rms = float(np.sqrt(np.mean(seg ** 2)))
        peak = float(np.max(np.abs(seg)))
        freqs, psd = signal.welch(mono, fs=rate, nperseg=min(4096, max(256, len(mono))))
        psd = psd + 1e-18
        centroid = float(np.sum(freqs * psd) / np.sum(psd))
        sub_pct = float(100.0 * np.sum(psd[freqs < 120.0]) / np.sum(psd))
        out.append(
            dict(
                name=beat["name"],
                start_s=beat["start_s"],
                end_s=beat["end_s"],
                duration_s=round((s1 - s0) / float(rate), 3),
                rms_dbfs=round(float(20.0 * np.log10(max(rms, 1e-9))), 2),
                peak_dbfs=round(float(20.0 * np.log10(max(peak, 1e-9))), 2),
                centroid_hz=round(centroid, 1),
                sub_pct=round(sub_pct, 1),
            )
        )
    return out


def compare_reference(path: Path) -> dict:
    data, rate = sf.read(path, always_2d=True)
    mono = data.mean(axis=1)
    window = rate // 50
    squares = mono[: len(mono) // window * window].reshape(-1, window) ** 2
    levels = np.sqrt(squares.mean(axis=1))
    audit = audit_sfx(path)
    return dict(
        centroid_hz=audit.centroid_hz,
        sub_pct=audit.sub_pct,
        peak_20ms_db=round(float(20.0 * np.log10(levels.max() + 1e-12)), 2),
        crest_20ms_db=round(
            float(20.0 * np.log10((levels.max() + 1e-12) / (np.sqrt(squares.mean()) + 1e-12))),
            2,
        ),
    )


def mix(out_dir: Path, wav_name: str = "elevator.wav") -> None:
    stems_dir = out_dir / "stems"
    manifest_path = stems_dir / "stems_manifest.json"
    if not manifest_path.is_file():
        raise FileNotFoundError(f"Missing stems manifest: {manifest_path}")

    manifest = json.loads(manifest_path.read_text())
    rate = int(manifest["rate"])
    expected_samples = int(manifest["samples"])

    stems = {
        name: load_stem(stems_dir / f"{name}.f32", expected_samples)
        for name in BUS_GAINS
    }

    summed_lr, bus_stats = process_buses(stems, rate)
    mastered = studio_master(
        summed_lr,
        rate=rate,
        hp_hz=HP_HZ,
        target_lufs=TARGET_LUFS,
        ceiling_db=CEILING_DB,
    )

    wav_path = out_dir / wav_name
    sf.write(wav_path, mastered, rate, subtype="PCM_16")

    audit = audit_sfx(wav_path)
    mech_dir = DEPARTMENT / "foley_lib" / "mech"
    comparison = {
        p.stem: compare_reference(p)
        for p in (wav_path, mech_dir / "heavy_door_slam_1.wav", mech_dir / "metal_clang_1.wav")
        if p.is_file()
    }

    report = dict(
        master=audit.to_dict(),
        mastering="5bus_department_dsp_pedalboard_pyloudnorm_pcm16",
        target_lufs=TARGET_LUFS,
        ceiling_db=CEILING_DB,
        buses=bus_stats,
        beats=beat_metrics(mastered, rate, ELEVATOR_BEATS),
        comparison=comparison,
    )
    audit_path = out_dir / "sound-audit.json"
    audit_path.write_text(json.dumps(report, indent=2))
    print(json.dumps(report, indent=2))

    if not audit.passed or audit.warnings:
        raise ValueError(f"Sound audit failed: {audit.warnings}")
    if audit.peak_dbfs >= -1.5:
        raise ValueError(f"Master peak {audit.peak_dbfs} dBFS must be < -1.5 dBFS")
    if audit.lufs is None or abs(audit.lufs - TARGET_LUFS) > 0.25:
        raise ValueError(f"Master LUFS {audit.lufs} outside {TARGET_LUFS} +/- 0.25")


if __name__ == "__main__":
    target_dir = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("build/freight_elevator")
    target_wav = sys.argv[2] if len(sys.argv) > 2 else "elevator.wav"
    mix(target_dir, target_wav)
