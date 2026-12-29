"""Music Department audio QA validator.

Uses Cartograph's data-audio-wav-reader-python, data-audio-energy-contour-python,
and data-audio-quality-validator-python widgets when available on sys.path (or
loads them directly from the sibling Widget_Library).
"""

from __future__ import annotations

from dataclasses import dataclass
import math
from pathlib import Path
import sys
from typing import Any


def _ensure_widget_on_path(domain: str, widget_id: str) -> None:
    pkg = widget_id.replace("-", "_")
    candidates = [
        Path.cwd() / "cg" / pkg / "src",
        Path.cwd() / "cg" / widget_id / "src",
        Path(__file__).resolve().parents[2] / "Widget_Library" / domain / widget_id / "src",
        Path.home() / ".local" / "share" / "cartograph" / "Widget_Library" / domain / widget_id / "src",
    ]
    for src_dir in candidates:
        if src_dir.is_dir():
            if str(src_dir) not in sys.path:
                sys.path.insert(0, str(src_dir))
            return


_ensure_widget_on_path("data", "data-audio-wav-reader-python")
_ensure_widget_on_path("data", "data-audio-energy-contour-python")
_ensure_widget_on_path("data", "data-audio-quality-validator-python")
_ensure_widget_on_path("universal", "universal-longform-score-arranger-python")
_ensure_widget_on_path("universal", "universal-midi-orchestration-linter-python")

from audio_energy_contour import block_rms_means, middle_peaks, three_part_energy  # noqa: E402
from audio_quality_validator import (  # noqa: E402
    Violation,
    ViolationKind,
    check_abrupt_jumps,
    check_clipping,
    check_dead_air,
)
from audio_wav_reader import read_wav  # noqa: E402
from longform_score_arranger import measure_windowed_contrast_db  # noqa: E402
from midi_orchestration_linter import OrchestrationAudit, lint_midi_file  # noqa: E402


@dataclass(frozen=True)
class AudioAudit:
    wav_path: Path
    sample_rate: int
    channels: int
    duration_s: float
    peak_linear: float
    peak_dbfs: float
    rms_blocks: list[float]
    energy_parts: tuple[float, float, float]
    peaks_in_middle: bool
    violations: list[Violation]
    dynamic_range_db: float = 0.0
    mud_ratio_db: float = 0.0


def _goertzel_db(samples: list[float], sample_rate: int, freq_hz: float) -> float:
    """Fast stdlib single-frequency band energy estimate in dBFS."""
    n = len(samples)
    if n < 64:
        return -120.0
    k = int(round(0.5 + (n * freq_hz) / float(sample_rate)))
    w = (2.0 * math.pi * k) / float(n)
    coeff = 2.0 * math.cos(w)
    s0 = s1 = s2 = 0.0
    for x in samples:
        s0 = x + coeff * s1 - s2
        s2 = s1
        s1 = s0
    power = max(0.0, s1 * s1 + s2 * s2 - coeff * s1 * s2)
    mag = math.sqrt(power) / float(n)
    return _to_dbfs(mag)


def _estimate_mud_ratio_db(mono: list[float], sample_rate: int) -> float:
    """Compare low-mid (220-320 Hz) vs presence (1.5-3 kHz) energy across middle slices."""
    n = len(mono)
    if n < sample_rate:
        return 0.0
    # Sample up to 6 short 4096-sample windows across the middle 70% of the piece
    win = 4096
    start = int(n * 0.15)
    end = max(start + win, int(n * 0.85) - win)
    step = max(win, (end - start) // 5)
    mud_vals: list[float] = []
    pres_vals: list[float] = []
    for pos in range(start, end, step):
        seg = mono[pos : pos + win]
        if len(seg) < win:
            break
        mud = 0.5 * (_goertzel_db(seg, sample_rate, 240.0) + _goertzel_db(seg, sample_rate, 320.0))
        pres = 0.5 * (_goertzel_db(seg, sample_rate, 1600.0) + _goertzel_db(seg, sample_rate, 2800.0))
        mud_vals.append(mud)
        pres_vals.append(pres)
    if not mud_vals:
        return 0.0
    return round((sum(mud_vals) / len(mud_vals)) - (sum(pres_vals) / len(pres_vals)), 2)


def _to_dbfs(val: float) -> float:
    if val <= 1e-6:
        return -120.0
    return 20.0 * math.log10(val)


def audit_wav(
    wav_path: str | Path,
    hop_s: float = 0.25,
    clip_db: float = -0.5,
    jump_db: float = 28.0,
    dead_air_s: float = 2.5,
) -> AudioAudit:
    """Run the Music Department's standard QA suite on a rendered WAV file."""
    p = Path(wav_path)
    wav = read_wav(p)
    samples = list(wav.samples)
    if wav.channels == 2:
        frames = len(samples) // 2
        mono = [0.5 * (samples[i * 2] + samples[i * 2 + 1]) for i in range(frames)]
    else:
        frames = len(samples)
        mono = samples

    peak = max((abs(s) for s in samples), default=0.0)
    block_size = max(1, int(wav.sample_rate * hop_s))
    rms_blocks = block_rms_means(mono, block_size=block_size)
    energy_parts = three_part_energy(rms_blocks)
    peaks_mid = middle_peaks(energy_parts)

    loudness_db = [_to_dbfs(r) for r in rms_blocks]
    payload: dict[str, Any] = {"loudness_db": loudness_db, "hop_s": hop_s}
    violations: list[Violation] = []
    violations.extend(check_clipping(payload, threshold_db=clip_db))
    violations.extend(check_abrupt_jumps(payload, threshold_db=jump_db, window_s=hop_s))
    violations.extend(check_dead_air(payload, max_duration_s=dead_air_s))

    # Sample-level flat-top clipping check: catches pre-normalization hard
    # clipping (e.g. FluidSynth 16-bit DAC saturation) that 250ms RMS misses.
    if peak > 0.2:
        thresh = peak * 0.985
        flat_runs = 0
        run = 0
        for i in range(wav.channels, len(samples)):
            cur = samples[i]
            prev = samples[i - wav.channels]
            if abs(cur) >= thresh and abs(cur - prev) <= 1e-4:
                run += 1
                if run == 2:
                    flat_runs += 1
            else:
                run = 0
        if flat_runs >= 10:
            violations.append(
                Violation(
                    kind=ViolationKind.CLIPPING,
                    start_s=0.0,
                    end_s=frames / float(wav.sample_rate),
                    message=f"Detected {flat_runs} sample-level flat-top clipped runs (pre-norm saturation)",
                    severity=min(1.0, flat_runs / 200.0),
                    metadata={"flat_runs": flat_runs},
                )
            )

    # Trailing dead-space check: flag >3.5s of near-silence (<-50 dBFS) at the end
    trailing_quiet_blocks = 0
    for db in reversed(loudness_db):
        if db < -50.0:
            trailing_quiet_blocks += 1
        else:
            break
    trailing_quiet_s = trailing_quiet_blocks * hop_s
    if trailing_quiet_s > 3.5:
        dur_s = frames / float(wav.sample_rate)
        violations.append(
            Violation(
                kind=ViolationKind.DEAD_AIR,
                start_s=max(0.0, dur_s - trailing_quiet_s),
                end_s=dur_s,
                message=f"Excessive trailing silence ({trailing_quiet_s:.1f}s below -50 dBFS)",
                severity=min(1.0, trailing_quiet_s / 10.0),
                metadata={"trailing_quiet_s": trailing_quiet_s},
            )
        )

    _, _, dynamic_range_db = measure_windowed_contrast_db(
        rms_blocks, hop_s=hop_s, window_s=12.0
    )
    mud_ratio_db = _estimate_mud_ratio_db(mono, wav.sample_rate)

    return AudioAudit(
        wav_path=p,
        sample_rate=wav.sample_rate,
        channels=wav.channels,
        duration_s=frames / float(wav.sample_rate),
        peak_linear=peak,
        peak_dbfs=_to_dbfs(peak),
        rms_blocks=rms_blocks,
        energy_parts=energy_parts,
        peaks_in_middle=peaks_mid,
        violations=violations,
        dynamic_range_db=dynamic_range_db,
        mud_ratio_db=mud_ratio_db,
    )


def audit_midi_score(midi_path: str | Path) -> OrchestrationAudit:
    """Run symbolic orchestration linting (ranges, minor-2nd clashes, CC1 safety) on a MIDI file."""
    return lint_midi_file(midi_path)
