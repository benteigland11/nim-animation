"""Studio-grade mastering & Sound Design Department QA gate for APEX-GT (Ford GT)."""
from __future__ import annotations

import json
from pathlib import Path
import sys

import numpy as np
import soundfile as sf
from scipy import signal

DEPARTMENT = Path(__file__).resolve().parents[2] / "departments" / "sound-design"
sys.path.insert(0, str(DEPARTMENT))

import pyloudnorm as pyln
from pedalboard import Compressor, HighpassFilter, Limiter, Pedalboard
from dsp import apply_edge_fades, master_sfx
from validate import audit_sfx

SAMPLE_RATE = 48000
TARGET_LUFS = -14.0
CEILING_DB = -1.0
HP_HZ = 28.0

APEX_BEATS = [
    {"name": "v8_approach_downshift", "start_s": 0.00, "end_s": 1.20},
    {"name": "brake_scrub_clamshell", "start_s": 0.65, "end_s": 1.80},
    {"name": "boot_plant", "start_s": 1.80, "end_s": 2.40},
    {"name": "chest_door_wing_flare", "start_s": 2.40, "end_s": 3.65},
    {"name": "helmet_lock_visor_power", "start_s": 3.65, "end_s": 4.50},
]


RACE_BEATS = [
    {"name": name, "start_s": start, "end_s": end}
    for name, start, end in [
        ("pursuit", 0, 1.75), ("corner_exit", 1.75, 2.75), ("push", 2.75, 3.25),
        ("launch", 3.25, 4.30), ("wing_and_chest", 4.30, 6.625),
        ("lead_toe", 6.625, 7.0), ("catch_toe", 7.0, 7.46), ("visor_and_skid", 7.46, 8.36),
        ("lock", 8.36, 9.25), ("portrait", 9.25, 12.5),
    ]
]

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


def studio_master(
    audio_lr: np.ndarray,
    rate: int = SAMPLE_RATE,
    hp_hz: float = HP_HZ,
    target_lufs: float = TARGET_LUFS,
    ceiling_db: float = CEILING_DB,
) -> np.ndarray:
    """Department dsp.py mastering: 28 Hz HPF -> bus compression -> -1.0 dBFS lookahead limiter -> -14.0 LUFS."""
    st = audio_lr.T.astype(np.float32, copy=True)

    # 1) Department master_sfx pass (DC removal, 28 Hz HPF, gentle bus compression, LUFS leveling)
    st = master_sfx(
        st,
        hp_hz=hp_hz,
        lp_hz=16500.0,
        drive_db=0.0,
        comp_threshold_db=-14.0,
        comp_ratio=1.8,
        target_lufs=target_lufs,
        max_peak_db=ceiling_db,
        is_loop=False,
        sr=rate,
    )

    # 2) Transparent lookahead limiter stage to lock exact ITU-R BS.1770 -14.0 LUFS at <= -1.0 dBFS
    dur_s = st.shape[1] / float(rate)
    if dur_s >= 0.45:
        meter = pyln.Meter(rate)
        cur_lufs = float(meter.integrated_loudness(st.T))
        if np.isfinite(cur_lufs) and abs(target_lufs - cur_lufs) > 0.15:
            makeup_db = float(np.clip(target_lufs - cur_lufs, -6.0, 9.0))
            boosted = st * float(10.0 ** (makeup_db / 20.0))
            lim_board = Pedalboard(
                [
                    HighpassFilter(cutoff_frequency_hz=hp_hz),
                    Compressor(threshold_db=-12.0, ratio=1.8, attack_ms=8.0, release_ms=90.0),
                    Limiter(threshold_db=ceiling_db, release_ms=65.0),
                ]
            )
            st = lim_board(boosted, rate)
            # Fine-tune integrated LUFS within +/-0.1 dB while respecting ceiling_db
            for _ in range(2):
                post_lufs = float(meter.integrated_loudness(st.T))
                if not np.isfinite(post_lufs) or abs(target_lufs - post_lufs) <= 0.08:
                    break
                trim_db = float(np.clip(target_lufs - post_lufs, -3.5, 3.5))
                st = st * float(10.0 ** (trim_db / 20.0))
                st = Pedalboard([Limiter(threshold_db=ceiling_db, release_ms=60.0)])(st, rate)

    st = st - np.mean(st, axis=1, keepdims=True)
    ceiling_lin = 10.0 ** (ceiling_db / 20.0)
    peak = float(np.max(np.abs(st)))
    if peak > ceiling_lin:
        st = st * (ceiling_lin / peak)
    st = apply_edge_fades(st, fade_in_ms=4.0, fade_out_ms=28.0, sr=rate)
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


def mix(folder: Path, wav_name: str = "apex_gt.wav") -> None:
    f32_path = folder / "apex_gt.f32"
    if not f32_path.is_file():
        raise FileNotFoundError(f"Missing Nim stereo render: {f32_path}")

    meta_path = folder / "apex_sounds.json"
    rate = SAMPLE_RATE
    expected_samples: int | None = None
    if meta_path.is_file():
        meta = json.loads(meta_path.read_text())
        rate = int(meta.get("rate", SAMPLE_RATE))
        expected_samples = int(meta["samples"]) if "samples" in meta else None

    audio = np.fromfile(f32_path, dtype=np.float32).reshape(-1, 2).astype(np.float64)
    if expected_samples is not None and len(audio) != expected_samples:
        raise ValueError(f"Sample count mismatch: got {len(audio)}, expected {expected_samples}")
    if len(audio) == 0 or not np.isfinite(audio).all():
        raise ValueError("Empty mix or non-finite samples in apex_gt.f32")

    mastered = studio_master(
        audio,
        rate=rate,
        hp_hz=HP_HZ,
        target_lufs=TARGET_LUFS,
        ceiling_db=CEILING_DB,
    )

    wav_path = folder / wav_name
    sf.write(wav_path, mastered, rate, subtype="PCM_24")

    audit = audit_sfx(wav_path)
    mech_dir = DEPARTMENT / "foley_lib" / "mech"
    comparison = {
        p.stem: compare_reference(p)
        for p in (wav_path, mech_dir / "heavy_door_slam_1.wav", mech_dir / "compressor_motor_bed.wav")
        if p.is_file()
    }

    report = dict(
        master=audit.to_dict(),
        mastering="department_dsp_pedalboard_pyloudnorm",
        target_lufs=TARGET_LUFS,
        ceiling_db=CEILING_DB,
        beats=beat_metrics(mastered, rate, RACE_BEATS if len(audio) == round(rate*12.5) else APEX_BEATS),
        comparison=comparison,
    )
    audit_path = folder / "sound-audit.json"
    audit_path.write_text(json.dumps(report, indent=2))
    print(json.dumps(report, indent=2))

    if not audit.passed or audit.warnings:
        raise ValueError(f"Sound audit failed: {audit.warnings}")
    if audit.peak_dbfs > CEILING_DB + 0.05:
        raise ValueError(f"Master peak {audit.peak_dbfs} dBFS exceeds {CEILING_DB} dBFS ceiling")


if __name__ == "__main__":
    out_dir = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("build/ford_gt_scene")
    out_wav = sys.argv[2] if len(sys.argv) > 2 else "apex_gt.wav"
    mix(out_dir, out_wav)
