"""Macro-form planner, thematic development operators, and long-form pacing QA.

Helps composers and automated music pipelines structure 2:30-5:00+ multi-section
works without repetitive looping or manual tick arithmetic:
  - ``build_longform_plan(...)`` resolves bar cursors, piecewise tempo ramps,
    exact wall-clock timestamps, and key/density schedules across sections.
  - ``transpose_notes``, ``invert_notes``, ``augment_notes``, ``fragment_notes``,
    and ``sequence_motif`` transform motifs across developments and reprises.
  - ``check_longform_pacing(...)`` and ``measure_windowed_contrast_db(...)``
    verify that long works sustain genuine harmonic and dynamic contrast.
"""

from __future__ import annotations

from dataclasses import dataclass
import math
from typing import Sequence

NoteTuple = tuple[int, int, int]  # (start_tick, dur_tick, pitch)


@dataclass(frozen=True)
class FormSection:
    """Declarative specification for one structural section of a long-form work."""

    name: str
    bars: int
    tempo_bpm: float
    key_offset: int = 0
    density: str = "chamber"  # e.g. "solo" | "chamber" | "ensemble" | "tutti"
    ritardando_to_bpm: float | None = None
    ritardando_steps: int = 4
    detail: str = ""


@dataclass(frozen=True)
class ResolvedSection:
    """Computed tick and wall-clock bounds for a structural section."""

    index: int
    name: str
    start_bar: int
    end_bar: int
    start_tick: int
    end_tick: int
    start_s: float
    end_s: float
    tempo_bpm: float
    key_offset: int
    density: str
    detail: str = ""


@dataclass(frozen=True)
class LongFormPlan:
    """Complete timeline, tempo map, and section schedule for a musical work."""

    tpq: int
    time_sig: tuple[int, int]
    bar_ticks: int
    sections: tuple[ResolvedSection, ...]
    tempo_points: tuple[tuple[int, float], ...]
    total_bars: int
    total_ticks: int
    total_duration_s: float

    def section(self, name: str) -> ResolvedSection:
        """Look up a resolved section by exact name."""
        for sec in self.sections:
            if sec.name == name:
                return sec
        raise KeyError(f"Unknown section '{name}'")


@dataclass(frozen=True)
class PacingReport:
    """Structural health check for long-form musical works."""

    ok: bool
    duration_s: float
    section_count: int
    unique_keys: int
    unique_densities: int
    warnings: tuple[str, ...]


def ticks_per_bar(time_sig: tuple[int, int], tpq: int = 480) -> int:
    """Calculate MIDI ticks in one measure for *time_sig* and *tpq*."""
    num, den = time_sig
    if num <= 0 or den <= 0 or tpq <= 0:
        raise ValueError("time_sig and tpq must be positive")
    return int(round(num * tpq * (4.0 / float(den))))


def tick_to_seconds(
    target_tick: int,
    tempo_points: Sequence[tuple[int, float]],
    tpq: int = 480,
) -> float:
    """Convert a MIDI tick to seconds using piecewise ``(tick, bpm)`` points."""
    if not tempo_points:
        raise ValueError("tempo_points must be non-empty")
    pts = sorted(tempo_points, key=lambda p: p[0])
    elapsed = 0.0
    cur_tick, cur_bpm = pts[0]
    for next_tick, next_bpm in pts[1:]:
        if next_tick >= target_tick:
            break
        elapsed += ((next_tick - cur_tick) / float(tpq)) * (60.0 / cur_bpm)
        cur_tick, cur_bpm = next_tick, next_bpm
    elapsed += ((target_tick - cur_tick) / float(tpq)) * (60.0 / cur_bpm)
    return elapsed


def build_longform_plan(
    sections: Sequence[FormSection],
    time_sig: tuple[int, int] = (4, 4),
    tpq: int = 480,
) -> LongFormPlan:
    """Resolve *sections* into exact bar/tick/second bounds and a smooth tempo map."""
    if not sections:
        raise ValueError("sections must be non-empty")

    bar_ticks = ticks_per_bar(time_sig, tpq=tpq)
    tempo_points: list[tuple[int, float]] = []
    raw_bounds: list[tuple[int, FormSection, int, int, int, int]] = []

    cur_bar = 0
    for idx, sec in enumerate(sections):
        if sec.bars <= 0:
            raise ValueError(f"Section '{sec.name}' must have positive bars")
        if sec.tempo_bpm <= 0:
            raise ValueError(f"Section '{sec.name}' must have positive tempo_bpm")

        start_bar = cur_bar
        end_bar = cur_bar + sec.bars
        start_tick = start_bar * bar_ticks
        end_tick = end_bar * bar_ticks

        tempo_points.append((start_tick, float(sec.tempo_bpm)))
        if sec.ritardando_to_bpm is not None and sec.ritardando_to_bpm > 0:
            steps = max(2, int(sec.ritardando_steps))
            ramp_bars = min(sec.bars, max(1, steps // 2))
            ramp_start = max(start_tick, end_tick - ramp_bars * bar_ticks)
            for s_i in range(1, steps + 1):
                frac = s_i / float(steps)
                t_pt = ramp_start + int(round((end_tick - ramp_start) * frac))
                bpm = sec.tempo_bpm + (sec.ritardando_to_bpm - sec.tempo_bpm) * frac
                if t_pt < end_tick:
                    tempo_points.append((t_pt, round(bpm, 2)))

        raw_bounds.append((idx, sec, start_bar, end_bar, start_tick, end_tick))
        cur_bar = end_bar

    # Deduplicate same-tick tempo points (keeping the latest)
    dedup: dict[int, float] = {}
    for tick, bpm in tempo_points:
        dedup[tick] = bpm
    sorted_tempo = tuple(sorted(dedup.items()))

    resolved: list[ResolvedSection] = []
    for idx, sec, start_bar, end_bar, start_tick, end_tick in raw_bounds:
        start_s = round(tick_to_seconds(start_tick, sorted_tempo, tpq=tpq), 2)
        end_s = round(tick_to_seconds(end_tick, sorted_tempo, tpq=tpq), 2)
        resolved.append(
            ResolvedSection(
                index=idx,
                name=sec.name,
                start_bar=start_bar,
                end_bar=end_bar,
                start_tick=start_tick,
                end_tick=end_tick,
                start_s=start_s,
                end_s=end_s,
                tempo_bpm=sec.tempo_bpm,
                key_offset=sec.key_offset,
                density=sec.density,
                detail=sec.detail,
            )
        )

    total_ticks = cur_bar * bar_ticks
    total_s = round(tick_to_seconds(total_ticks, sorted_tempo, tpq=tpq), 2)
    return LongFormPlan(
        tpq=tpq,
        time_sig=time_sig,
        bar_ticks=bar_ticks,
        sections=tuple(resolved),
        tempo_points=sorted_tempo,
        total_bars=cur_bar,
        total_ticks=total_ticks,
        total_duration_s=total_s,
    )


def symphonic_arc_sections(
    base_bpm: float = 108.0,
    bridge_bpm: float = 102.0,
    breath_bpm: float = 84.0,
    climax_bpm: float = 112.0,
    coda_bpm: float = 88.0,
    coda_end_bpm: float = 68.0,
    bar_scale: float = 1.0,
    bridge_key_offset: int = 3,
    dev_key_offset: int = 5,
) -> list[FormSection]:
    """Generate a balanced 7-section long-form symphonic arc (~2:45-3:30 at default BPM)."""
    def _bars(n: int) -> int:
        return max(2, int(round(n * bar_scale)))

    return [
        FormSection("Introduction", _bars(8), base_bpm, key_offset=0, density="solo", detail="Spare thematic seed"),
        FormSection("Exposition", _bars(16), base_bpm, key_offset=0, density="chamber", detail="Primary theme and counter-voice"),
        FormSection("Modulated Bridge", _bars(12), bridge_bpm, key_offset=bridge_key_offset, density="ensemble", detail="Contrasting key area"),
        FormSection("Development", _bars(16), climax_bpm, key_offset=dev_key_offset, density="ensemble", detail="Fragmentation and rhythmic tension"),
        FormSection("Quiet Breath", _bars(8), breath_bpm, key_offset=0, density="solo", detail="Hushed structural valley before climax"),
        FormSection("Grand Climax", _bars(20), climax_bpm, key_offset=0, density="tutti", detail="Full ensemble thematic apotheosis"),
        FormSection("Coda", _bars(10), coda_bpm, key_offset=0, density="chamber", ritardando_to_bpm=coda_end_bpm, detail="Warm resolution and ritardando"),
    ]


def check_longform_pacing(
    plan: LongFormPlan,
    min_duration_s: float = 120.0,
    min_sections: int = 4,
    min_density_levels: int = 3,
    require_modulation: bool = True,
) -> PacingReport:
    """Audit a *LongFormPlan* for structural contrast, modulation, and duration."""
    warnings: list[str] = []
    unique_keys = len({s.key_offset for s in plan.sections})
    unique_densities = len({s.density for s in plan.sections})

    if plan.total_duration_s < min_duration_s:
        warnings.append(
            f"Duration {plan.total_duration_s:.1f}s is below long-form target {min_duration_s:.1f}s"
        )
    if len(plan.sections) < min_sections:
        warnings.append(
            f"Only {len(plan.sections)} sections; long-form works benefit from at least {min_sections}"
        )
    if unique_densities < min_density_levels:
        warnings.append(
            f"Only {unique_densities} density level(s); vary orchestration across at least {min_density_levels}"
        )
    if require_modulation and unique_keys < 2:
        warnings.append("No key modulation across sections; consider a contrasting key area")

    return PacingReport(
        ok=len(warnings) == 0,
        duration_s=plan.total_duration_s,
        section_count=len(plan.sections),
        unique_keys=unique_keys,
        unique_densities=unique_densities,
        warnings=tuple(warnings),
    )


def transpose_notes(
    notes: Sequence[NoteTuple],
    semitones: int,
    min_pitch: int = 21,
    max_pitch: int = 108,
) -> list[NoteTuple]:
    """Transpose every note pitch by *semitones*, clamped to [min_pitch, max_pitch]."""
    return [
        (t0, dur, max(min_pitch, min(max_pitch, pitch + semitones)))
        for t0, dur, pitch in notes
    ]


def invert_notes(
    notes: Sequence[NoteTuple],
    pivot_pitch: int,
    min_pitch: int = 21,
    max_pitch: int = 108,
) -> list[NoteTuple]:
    """Melodically invert *notes* around *pivot_pitch*."""
    return [
        (t0, dur, max(min_pitch, min(max_pitch, 2 * pivot_pitch - pitch)))
        for t0, dur, pitch in notes
    ]


def augment_notes(
    notes: Sequence[NoteTuple],
    factor: float,
    anchor_tick: int | None = None,
    min_dur: int = 30,
) -> list[NoteTuple]:
    """Scale note onset spacing and durations by *factor* (>1 augmentation, <1 diminution)."""
    if factor <= 0:
        raise ValueError("factor must be positive")
    if not notes:
        return []
    anchor = notes[0][0] if anchor_tick is None else anchor_tick
    out: list[NoteTuple] = []
    for t0, dur, pitch in notes:
        new_t0 = max(0, anchor + int(round((t0 - anchor) * factor)))
        new_dur = max(min_dur, int(round(dur * factor)))
        out.append((new_t0, new_dur, pitch))
    return out


def fragment_notes(
    notes: Sequence[NoteTuple],
    start_index: int,
    end_index: int,
    shift_to_tick: int | None = None,
) -> list[NoteTuple]:
    """Extract a melodic fragment slice and optionally shift its start to *shift_to_tick*."""
    sliced = list(notes[start_index:end_index])
    if not sliced or shift_to_tick is None:
        return sliced
    delta = shift_to_tick - sliced[0][0]
    return [(max(0, t0 + delta), dur, pitch) for t0, dur, pitch in sliced]


def sequence_motif(
    notes: Sequence[NoteTuple],
    step_semitones: int,
    step_ticks: int,
    repeats: int,
    min_pitch: int = 21,
    max_pitch: int = 108,
) -> list[NoteTuple]:
    """Repeat a motif in rising or falling melodic sequence."""
    if repeats <= 0 or not notes:
        return []
    out: list[NoteTuple] = []
    for i in range(repeats):
        t_shift = i * step_ticks
        p_shift = i * step_semitones
        for t0, dur, pitch in notes:
            out.append(
                (
                    max(0, t0 + t_shift),
                    dur,
                    max(min_pitch, min(max_pitch, pitch + p_shift)),
                )
            )
    return out


def measure_windowed_contrast_db(
    rms_blocks: Sequence[float],
    hop_s: float = 0.25,
    window_s: float = 12.0,
    floor_db: float = -72.0,
) -> tuple[float, float, float]:
    """Measure macro dynamic contrast ``(min_db, max_db, spread_db)`` over sliding windows."""
    if not rms_blocks or hop_s <= 0 or window_s <= 0:
        return (floor_db, floor_db, 0.0)
    win = max(1, int(round(window_s / hop_s)))
    if len(rms_blocks) <= win:
        mean_r = sum(rms_blocks) / float(len(rms_blocks))
        db = floor_db if mean_r <= 1e-6 else max(floor_db, 20.0 * math.log10(mean_r))
        return (round(db, 2), round(db, 2), 0.0)

    vals: list[float] = []
    step = max(1, win // 2)
    for start in range(0, len(rms_blocks) - win + 1, step):
        chunk = rms_blocks[start : start + win]
        mean_r = sum(chunk) / float(len(chunk))
        db = floor_db if mean_r <= 1e-6 else max(floor_db, 20.0 * math.log10(mean_r))
        vals.append(db)

    lo = min(vals)
    hi = max(vals)
    return (round(lo, 2), round(hi, 2), round(hi - lo, 2))
