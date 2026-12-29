"""Headless Game SFX QA Sniffer + Anti-Synth Forensics Gate (Sound Design Department)."""

from __future__ import annotations

from dataclasses import asdict, dataclass
from pathlib import Path
import json
import sys
import numpy as np
from scipy import signal
import soundfile as sf
import pyloudnorm as pyln


@dataclass(frozen=True)
class SfxAudit:
    path: str
    sample_rate: int
    channels: int
    duration_s: float
    peak_dbfs: float
    rms_dbfs: float
    lufs: float | None
    dc_offset: float
    centroid_hz: float
    tonality_db: float
    sub_pct: float
    edge_jump: float
    seam_jump: float | None
    is_loop: bool
    passed: bool
    warnings: list[str]

    def to_dict(self) -> dict:
        return asdict(self)


def audit_sfx(wav_path: str | Path, is_loop: bool = False, allow_tonal: bool = False) -> SfxAudit:
    p = Path(wav_path)
    data, sr = sf.read(str(p), always_2d=True, dtype="float32")
    n, ch = data.shape
    dur_s = n / float(sr)

    peak = float(np.max(np.abs(data)))
    peak_dbfs = 20.0 * np.log10(max(peak, 1e-9))
    rms = float(np.sqrt(np.mean(data ** 2)))
    rms_dbfs = 20.0 * np.log10(max(rms, 1e-9))
    dc_offset = float(np.max(np.abs(np.mean(data, axis=0))))

    lufs: float | None = None
    if dur_s >= 0.45:
        meter = pyln.Meter(sr)
        val = float(meter.integrated_loudness(data))
        if np.isfinite(val):
            lufs = round(val, 2)

    # Anti-Synth Spectral Forensics (Welch PSD)
    mono = np.mean(data, axis=1)
    freqs, psd = signal.welch(mono, fs=sr, nperseg=min(4096, max(256, len(mono))))
    psd = psd + 1e-18
    centroid_hz = float(np.sum(freqs * psd) / np.sum(psd))
    # Peak-to-median PSD ratio in active band (40..6000 Hz): > 52 dB indicates sterile bare-sine spikes
    active_mask = (freqs >= 40.0) & (freqs <= 6000.0)
    active_psd = psd[active_mask] if np.any(active_mask) else psd
    tonality_db = float(10.0 * np.log10(np.max(active_psd) / np.median(active_psd)))
    sub_pct = float(100.0 * np.sum(psd[freqs < 120.0]) / np.sum(psd))

    edge_jump = float(max(np.max(np.abs(data[0])), np.max(np.abs(data[-1]))))
    seam_jump: float | None = None
    if is_loop:
        seam_jump = float(np.max(np.abs(data[0] - data[-1])))

    warnings: list[str] = []
    if sr != 48000:
        warnings.append(f"sample_rate={sr} (expected 48000)")
    if peak_dbfs > -0.5:
        warnings.append(f"peak={peak_dbfs:.2f} dBFS (clipping risk)")
    if peak_dbfs < -36.0:
        warnings.append(f"peak={peak_dbfs:.2f} dBFS (near-silent)")
    if dc_offset > 0.005:
        warnings.append(f"dc_offset={dc_offset:.4f} (> 0.005)")
    if not is_loop and edge_jump > 0.04:
        warnings.append(f"edge_click={edge_jump:.4f} (non-zero boundary)")
    if is_loop and seam_jump is not None and seam_jump > 0.03:
        warnings.append(f"loop_seam_jump={seam_jump:.4f} (> 0.03 click risk)")
    # Anti-Synth / Non-Basic QA Guards
    if not allow_tonal and tonality_db > 54.0:
        warnings.append(f"STERILE_SYNTH_TONALITY={tonality_db:.1f} dB (sounds too bare-sine/synthy)")
    if sub_pct > 84.0 and centroid_hz < 105.0 and "plume" not in p.stem.lower():
        warnings.append(f"MUFFLED_SUB_MUD: sub={sub_pct:.0f}%, centroid={centroid_hz:.0f} Hz (lacks tactile piezo bite)")

    passed = len(warnings) == 0
    return SfxAudit(
        path=str(p),
        sample_rate=sr,
        channels=ch,
        duration_s=round(dur_s, 3),
        peak_dbfs=round(peak_dbfs, 2),
        rms_dbfs=round(rms_dbfs, 2),
        lufs=lufs,
        dc_offset=round(dc_offset, 5),
        centroid_hz=round(centroid_hz, 1),
        tonality_db=round(tonality_db, 1),
        sub_pct=round(sub_pct, 1),
        edge_jump=round(edge_jump, 5),
        seam_jump=round(seam_jump, 5) if seam_jump is not None else None,
        is_loop=is_loop,
        passed=passed,
        warnings=warnings,
    )


def main() -> None:
    if len(sys.argv) < 2:
        print("Usage: python3 validate.py <wav_or_dir> [--loop]")
        sys.exit(2)
    target = Path(sys.argv[1])
    is_loop = "--loop" in sys.argv[2:]
    files = sorted(target.glob("*.wav")) if target.is_dir() else [target]
    results = [audit_sfx(f, is_loop=is_loop or ("loop" in f.stem.lower())).to_dict() for f in files]
    print(json.dumps(results, indent=2))
    sys.exit(0 if all(r["passed"] for r in results) else 1)


if __name__ == "__main__":
    main()
