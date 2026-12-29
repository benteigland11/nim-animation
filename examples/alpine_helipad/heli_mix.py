"""5-Bus Cinematic Studio Mixer, Mastering Chain & QA Gate for Airbus H145 Alpine Landing."""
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
CEILING_DB = -1.65  # Guarantees peak < -1.5 dBFS after 16-bit PCM quantization
HP_HZ = 28.0

H145_BEATS = [
    {"name": "valley_approach", "start_s": 0.00, "end_s": 1.30},
    {"name": "bvi_aerodynamic_flare", "start_s": 1.30, "end_s": 2.40},
    {"name": "ground_effect_hover", "start_s": 2.40, "end_s": 3.34},
    {"name": "skid_touchdown_settle", "start_s": 3.34, "end_s": 3.85},
    {"name": "collective_down_vhf_idle", "start_s": 3.85, "end_s": 6.00},
]

# Calibrated 5-bus mix gains (linear) before per-bus studio EQ & sidechain ducking
BUS_GAINS = {
    "bus1_alpine_wind": 1.38,
    "bus2_main_rotor": 1.28,
    "bus3_turbines_fenestron": 0.66,
    "bus4_skid_touchdown": 0.68,
    "bus5_marshall_echo": 0.86,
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
    """Fast rectified peak envelope detector for musical sidechain ducking."""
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
    """Sculpt each of the 5 Airbus H145 buses individually, apply musical sidechain ducking, and sum."""
    wind = stems["bus1_alpine_wind"] * BUS_GAINS["bus1_alpine_wind"]
    rotor = stems["bus2_main_rotor"] * BUS_GAINS["bus2_main_rotor"]
    turbines = stems["bus3_turbines_fenestron"] * BUS_GAINS["bus3_turbines_fenestron"]
    skids = stems["bus4_skid_touchdown"] * BUS_GAINS["bus4_skid_touchdown"]
    marshall = stems["bus5_marshall_echo"] * BUS_GAINS["bus5_marshall_echo"]

    # 1) Bus 1: Alpine Wind & Rotor Downwash — crisp cold ridge air & swirling windsock, clean low-mid carve
    wind = Pedalboard([
        HighpassFilter(cutoff_frequency_hz=38.0),
        PeakFilter(cutoff_frequency_hz=210.0, gain_db=-1.6, q=0.9),
        PeakFilter(cutoff_frequency_hz=2350.0, gain_db=1.6, q=1.0),
        LowpassFilter(cutoff_frequency_hz=11800.0),
    ])(wind, rate)

    # 2) Bus 2: 5-Blade Main Rotor — warm 32-85 Hz chest thump, visceral BVI blade-slap presence, airy tip slice
    rotor = Pedalboard([
        HighpassFilter(cutoff_frequency_hz=28.0),
        PeakFilter(cutoff_frequency_hz=64.0, gain_db=2.2, q=0.88),
        PeakFilter(cutoff_frequency_hz=360.0, gain_db=2.1, q=1.05),
        PeakFilter(cutoff_frequency_hz=1450.0, gain_db=0.9, q=1.1),
        LowpassFilter(cutoff_frequency_hz=12800.0),
        Compressor(threshold_db=-15.0, ratio=1.75, attack_ms=12.0, release_ms=95.0),
    ])(rotor, rate)

    # 3) Bus 3: Twin Arriel 2E & Fenestron — smooth 520-780 Hz shrouded fan body, velvety de-harshed turbine
    turbines = Pedalboard([
        HighpassFilter(cutoff_frequency_hz=92.0),
        PeakFilter(cutoff_frequency_hz=640.0, gain_db=1.4, q=1.15),
        PeakFilter(cutoff_frequency_hz=2650.0, gain_db=-1.8, q=1.35),
        LowpassFilter(cutoff_frequency_hz=9600.0),
        Compressor(threshold_db=-16.0, ratio=1.6, attack_ms=10.0, release_ms=90.0),
    ])(turbines, rate)

    # 4) Bus 4: Tubular-Steel Skid Touchdown — authentic 3.5-ton concrete weight + crisp bear-paw grit
    skids = Pedalboard([
        HighpassFilter(cutoff_frequency_hz=44.0),
        PeakFilter(cutoff_frequency_hz=88.0, gain_db=1.2, q=1.15),
        PeakFilter(cutoff_frequency_hz=1750.0, gain_db=2.4, q=1.25),
        LowpassFilter(cutoff_frequency_hz=13200.0),
    ])(skids, rate)

    # 5) Bus 5: Marshall Grit, Alpine Ridge Echo & VHF Chirp — foreground clarity + panoramic mountain slapback
    marshall = Pedalboard([
        HighpassFilter(cutoff_frequency_hz=76.0),
        PeakFilter(cutoff_frequency_hz=1950.0, gain_db=2.2, q=1.25),
        LowpassFilter(cutoff_frequency_hz=10800.0),
    ])(marshall, rate)

    # Musical sidechain ducking:
    # - Rear & front skid touchdowns (t = 3.35, 3.62 s) carve subtle space out of wind (-3.8 dB) & rotor (-2.4 dB)
    # - High-passed foreground marshall boots & VHF chirp gently tuck wind bed (-2.6 dB) without echo pumping
    skid_env = envelope_follower(skids, rate, attack_ms=3.5, release_ms=120.0)
    fg_crew = Pedalboard([HighpassFilter(cutoff_frequency_hz=950.0)])(marshall, rate)
    crew_env = envelope_follower(fg_crew, rate, attack_ms=5.0, release_ms=95.0)

    g_wind = (
        sidechain_gain(skid_env, threshold=0.05, knee=0.22, max_duck_db=-3.8)
        * sidechain_gain(crew_env, threshold=0.06, knee=0.26, max_duck_db=-2.6)
    )
    g_rotor = sidechain_gain(skid_env, threshold=0.06, knee=0.24, max_duck_db=-2.4)

    wind = wind * g_wind[None, :]
    rotor = rotor * g_rotor[None, :]

    buses = {
        "bus1_alpine_wind": wind,
        "bus2_main_rotor": rotor,
        "bus3_turbines_fenestron": turbines,
        "bus4_skid_touchdown": skids,
        "bus5_marshall_echo": marshall,
    }
    bus_stats: dict[str, dict] = {}
    for name, b in buses.items():
        rms = float(np.sqrt(np.mean(b ** 2)))
        pk = float(np.max(np.abs(b)))
        bus_stats[name] = {
            "rms_dbfs": round(float(20.0 * np.log10(max(rms, 1e-9))), 2),
            "peak_dbfs": round(float(20.0 * np.log10(max(pk, 1e-9))), 2),
        }

    summed = wind + rotor + turbines + skids + marshall
    pre_pk = float(np.max(np.abs(summed)))
    if pre_pk > 0.70:
        summed = summed * (0.70 / pre_pk)
    return summed.T.astype(np.float64), bus_stats


def lookahead_limit(
    stereo: np.ndarray,
    *,
    ceiling_db: float = CEILING_DB,
    lookahead_ms: float = 4.0,
    release_ms: float = 65.0,
    rate: int = SAMPLE_RATE,
) -> np.ndarray:
    """Transparent zero-makeup-gain lookahead brickwall limiter (preserves BVI crest punch)."""
    ceiling_lin = float(10.0 ** (ceiling_db / 20.0))
    peak_env = np.max(np.abs(stereo), axis=0).astype(np.float64)
    la_samp = max(3, int(round((lookahead_ms * 1e-3) * rate)))
    peak_la = ndimage.maximum_filter1d(peak_env, size=la_samp, mode="nearest")
    raw_gain = np.minimum(1.0, ceiling_lin / np.maximum(peak_la, 1e-9))

    atk = 1.0 - np.exp(-1.0 / max(1.0, 0.0012 * rate))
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

    st = master_sfx(
        st,
        hp_hz=hp_hz,
        lp_hz=16000.0,
        drive_db=0.0,
        comp_threshold_db=-12.0,
        comp_ratio=1.6,
        target_lufs=target_lufs,
        max_peak_db=ceiling_db,
        is_loop=False,
        sr=rate,
    )

    dur_s = st.shape[1] / float(rate)
    if dur_s >= 0.45:
        meter = pyln.Meter(rate)
        for _ in range(8):
            cur_lufs = float(meter.integrated_loudness(st.T))
            if not np.isfinite(cur_lufs) or abs(target_lufs - cur_lufs) <= 0.03:
                break
            trim_db = float(np.clip(target_lufs - cur_lufs, -6.0, 6.0))
            st = st * float(10.0 ** (trim_db / 20.0))
            st = lookahead_limit(st, ceiling_db=ceiling_db, lookahead_ms=4.0, release_ms=65.0, rate=rate)

    st = st - np.mean(st, axis=1, keepdims=True)
    ceiling_lin = float(10.0 ** (ceiling_db / 20.0))
    peak = float(np.max(np.abs(st)))
    if peak > ceiling_lin:
        st = st * (ceiling_lin / peak)
    st = apply_edge_fades(st, fade_in_ms=8.0, fade_out_ms=80.0, sr=rate)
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


def mix(out_dir: Path, wav_name: str = "heli_landing.wav") -> None:
    stems_dir = out_dir / "heli_stems"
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
    report = dict(
        master=audit.to_dict(),
        mastering="5bus_h145_department_dsp_pedalboard_pyloudnorm_pcm16",
        target_lufs=TARGET_LUFS,
        ceiling_db=CEILING_DB,
        buses=bus_stats,
        beats=beat_metrics(mastered, rate, H145_BEATS),
    )
    audit_path = out_dir / "heli-sound-audit.json"
    audit_path.write_text(json.dumps(report, indent=2))
    print(json.dumps(report, indent=2))

    if not audit.passed or audit.warnings:
        raise ValueError(f"Sound audit failed: {audit.warnings}")
    if audit.peak_dbfs >= -1.5:
        raise ValueError(f"Master peak {audit.peak_dbfs} dBFS must be < -1.5 dBFS")
    if audit.lufs is None or abs(audit.lufs - TARGET_LUFS) > 0.25:
        raise ValueError(f"Master LUFS {audit.lufs} outside {TARGET_LUFS} +/- 0.25")


if __name__ == "__main__":
    target_dir = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("build/alpine_helipad")
    target_wav = sys.argv[2] if len(sys.argv) > 2 else "heli_landing.wav"
    mix(target_dir, target_wav)
