"""Studio-grade mastering for the Nim sampler output + Sound Design Department QA gate."""
from __future__ import annotations

import json
from pathlib import Path
import sys

import numpy as np
import soundfile as sf
from scipy import signal

department = Path(__file__).resolve().parents[2] / "departments" / "sound-design"
sys.path.insert(0, str(department))
from validate import audit_sfx

try:
    import pyloudnorm as pyln
    from pedalboard import Compressor, HighpassFilter, Limiter, LowpassFilter, Pedalboard
    from dsp import apply_edge_fades, master_sfx
    HAS_STUDIO_DSP = True
except Exception:
    HAS_STUDIO_DSP = False


DEFAULT_STORY_SHOTS = [
    {"name": "tracking", "start": 0, "end": 156},
    {"name": "visor", "start": 156, "end": 189},
    {"name": "shift", "start": 189, "end": 219},
    {"name": "foot", "start": 219, "end": 237},
    {"name": "hero", "start": 237, "end": 295},
]


def compare(path: Path) -> dict:
    data, rate = sf.read(path, always_2d=True)
    mono = data.mean(axis=1)
    window = rate // 50
    squares = mono[: len(mono) // window * window].reshape(-1, window) ** 2
    levels = np.sqrt(squares.mean(axis=1))
    audit = audit_sfx(path)
    return dict(
        centroid_hz=audit.centroid_hz,
        sub_pct=audit.sub_pct,
        peak_20ms_db=round(float(20 * np.log10(levels.max() + 1e-12)), 2),
        crest_20ms_db=round(
            float(20 * np.log10((levels.max() + 1e-12) / (np.sqrt(squares.mean()) + 1e-12))), 2
        ),
    )


def _fallback_master(
    audio_lr: np.ndarray,
    rate: int,
    hp_hz: float = 28.0,
    target_lufs: float = -14.0,
    ceiling_db: float = -1.0,
) -> np.ndarray:
    """Clean NumPy/SciPy mastering fallback when pedalboard/pyloudnorm are unavailable."""
    x = audio_lr.astype(np.float64, copy=True)
    x -= np.mean(x, axis=0, keepdims=True)
    sos_hp = signal.butter(2, hp_hz, "highpass", fs=rate, output="sos")
    x = signal.sosfilt(sos_hp, x, axis=0)
    # Gentle envelope-following bus compressor (2.0:1 above -16 dBFS)
    env = np.max(np.abs(x), axis=1)
    win = max(1, int(0.025 * rate))
    smooth = np.sqrt(np.convolve(env ** 2, np.ones(win) / win, mode="same") + 1e-12)
    thresh = 10.0 ** (-16.0 / 20.0)
    ratio = 2.0
    gain = np.where(smooth > thresh, (smooth / thresh) ** (1.0 / ratio - 1.0), 1.0)
    x *= gain[:, None]
    # Loudness approximation (-14 LUFS ~ -16.2 dBFS RMS for dynamic cinema mixes)
    rms = float(np.sqrt(np.mean(x ** 2))) + 1e-12
    gain_db = np.clip((target_lufs - 2.2) - 20.0 * np.log10(rms), -14.0, 14.0)
    x *= 10.0 ** (gain_db / 20.0)
    # Lookahead peak limiter at ceiling_db
    ceiling = 10.0 ** (ceiling_db / 20.0)
    peak_env = np.max(np.abs(x), axis=1)
    la = max(1, int(0.005 * rate))
    peak_max = signal.maximum_filter1d(peak_env, size=la) if hasattr(signal, "maximum_filter1d") else peak_env
    lim_g = np.minimum(1.0, ceiling / np.maximum(peak_max, 1e-9))
    x *= lim_g[:, None]
    mx = float(np.max(np.abs(x)))
    if mx > ceiling:
        x *= ceiling / mx
    # Clean raised-cosine edge fades
    fi = min(len(x) // 4, max(1, int(0.005 * rate)))
    fo = min(len(x) // 2, max(1, int(0.025 * rate)))
    x[:fi] *= (0.5 * (1.0 - np.cos(np.pi * np.arange(fi) / fi)))[:, None]
    x[-fo:] *= (0.5 * (1.0 - np.cos(np.pi * np.arange(fo)[::-1] / fo)))[:, None]
    return x


def studio_master(
    audio_lr: np.ndarray,
    rate: int,
    hp_hz: float = 28.0,
    target_lufs: float = -14.0,
    ceiling_db: float = -1.0,
) -> np.ndarray:
    """Department studio mastering: 28 Hz HPF -> subtle bus comp -> ITU-R BS.1770 LUFS -> lookahead limiter."""
    if not HAS_STUDIO_DSP:
        return _fallback_master(audio_lr, rate, hp_hz=hp_hz, target_lufs=target_lufs, ceiling_db=ceiling_db)

    st = audio_lr.T.astype(np.float32, copy=True)
    # 1) Initial clean department master pass (DC removal, 28 Hz HPF, gentle bus compression, LUFS leveling)
    st = master_sfx(
        st,
        hp_hz=hp_hz,
        lp_hz=16000.0,
        drive_db=0.0,
        comp_threshold_db=-16.0,
        comp_ratio=2.2,
        target_lufs=target_lufs,
        max_peak_db=ceiling_db,
        is_loop=False,
        sr=rate,
    )
    # 2) If a single massive peak pulled loudness below target, apply a transparent lookahead
    #    limiter stage to reach exact ITU-R BS.1770 target_lufs at ceiling_db without waveshaper fuzz.
    dur_s = st.shape[1] / float(rate)
    if dur_s >= 0.45:
        meter = pyln.Meter(rate)
        cur_lufs = float(meter.integrated_loudness(st.T))
        if np.isfinite(cur_lufs) and cur_lufs < target_lufs - 0.35:
            makeup_db = float(np.clip(target_lufs - cur_lufs, 0.0, 9.0))
            boosted = st * float(10.0 ** (makeup_db / 20.0))
            lim_board = Pedalboard([
                HighpassFilter(cutoff_frequency_hz=hp_hz),
                Compressor(threshold_db=-12.0, ratio=1.8, attack_ms=8.0, release_ms=90.0),
                Limiter(threshold_db=ceiling_db, release_ms=65.0),
            ])
            st = lim_board(boosted, rate)
            # Fine-tune integrated LUFS within ±0.2 dB while keeping peak <= ceiling_db
            post_lufs = float(meter.integrated_loudness(st.T))
            if np.isfinite(post_lufs) and abs(target_lufs - post_lufs) > 0.15:
                trim_db = float(np.clip(target_lufs - post_lufs, -4.0, 4.0))
                st = st * float(10.0 ** (trim_db / 20.0))
                st = Pedalboard([Limiter(threshold_db=ceiling_db, release_ms=60.0)])(st, rate)

    st = st - np.mean(st, axis=1, keepdims=True)
    ceiling_lin = 10.0 ** (ceiling_db / 20.0)
    peak = float(np.max(np.abs(st)))
    if peak > ceiling_lin:
        st = st * (ceiling_lin / peak)
    st = apply_edge_fades(st, fade_in_ms=4.0, fade_out_ms=24.0, sr=rate)
    return st.T.astype(np.float64)


def shot_metrics(audio_lr: np.ndarray, rate: int, shots: list[dict], fps: int = 24) -> list[dict]:
    """Compute per-shot RMS, peak, spectral centroid, and sub-120 Hz share across story cuts."""
    spf = rate // fps
    out: list[dict] = []
    for sh in shots:
        s0 = max(0, int(sh["start"]) * spf)
        s1 = min(len(audio_lr), int(sh["end"]) * spf)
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
                name=sh["name"],
                start_frame=int(sh["start"]),
                end_frame=int(sh["end"]),
                duration_s=round((s1 - s0) / float(rate), 3),
                rms_dbfs=round(float(20.0 * np.log10(max(rms, 1e-9))), 2),
                peak_dbfs=round(float(20.0 * np.log10(max(peak, 1e-9))), 2),
                centroid_hz=round(centroid, 1),
                sub_pct=round(sub_pct, 1),
            )
        )
    return out


def mix(folder: Path, wav_name: str = "rescue.wav") -> None:
    sheet = json.loads((folder / "sounds.json").read_text())
    rate = int(sheet["rate"])
    audio = np.fromfile(folder / "mix.f32", dtype=np.float32).reshape(-1, 2).astype(np.float64)
    if len(audio) != sheet["samples"] or not np.isfinite(audio).all():
        raise ValueError("Incomplete mix or nonfinite samples")

    audio = studio_master(audio, rate, hp_hz=28.0, target_lufs=-14.0, ceiling_db=-1.0)
    path = folder / wav_name
    sf.write(path, audio, rate, subtype="PCM_24")

    audit = audit_sfx(path)
    bank = department / "foley_lib" / "mech"
    comparison = {
        p.stem: compare(p)
        for p in (path, bank / "heavy_door_slam_1.wav", bank / "compressor_motor_bed.wav")
    }

    edit_path = folder / "edit.json"
    shots_spec = DEFAULT_STORY_SHOTS
    fps = 24
    if edit_path.is_file():
        edit_data = json.loads(edit_path.read_text())
        fps = int(edit_data.get("fps", 24))
        if isinstance(edit_data.get("shots"), list) and edit_data["shots"]:
            shots_spec = edit_data["shots"]

    per_shot = shot_metrics(audio, rate, shots_spec, fps=fps)
    report = dict(
        master=audit.to_dict(),
        mastering="studio_pedalboard_pyloudnorm" if HAS_STUDIO_DSP else "scipy_fallback",
        shots=per_shot,
        comparison=comparison,
    )
    (folder / "sound-audit.json").write_text(json.dumps(report, indent=2))
    print(json.dumps(report, indent=2))
    if not audit.passed:
        raise ValueError(audit.warnings)


if __name__ == "__main__":
    out_name = sys.argv[2] if len(sys.argv) > 2 else "rescue.wav"
    mix(Path(sys.argv[1]), out_name)
