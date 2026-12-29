"""Symbolic Standard MIDI File (SMF) orchestration and musicality linter.

Audits multi-track MIDI files before rendering to catch real compositional and
sampler issues early:
  - Playable instrument range violations (per-family MIDI note bounds).
  - Sustained minor-second (1-semitone) harmonic clashes across tracks.
  - Zero-variety / monotone tracks (excluding bass/timpani/organ pedal parts).
  - CC1=0 muting hazards on CC1-dynamics SFZ libraries.
  - Lagged downbeat attacks on harmonic/rhythmic anchor tracks.
  - Mechanical 2-pitch rapid seesaw / machine-gun ostinato motors.
"""

from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path
import struct
from typing import Mapping, Sequence


@dataclass(frozen=True)
class LintIssue:
    """Single orchestration or MIDI hygiene finding."""

    severity: str  # "error" | "warn"
    code: str
    track: str
    message: str
    time_s: float = 0.0


@dataclass(frozen=True)
class TrackSummary:
    """Symbolic summary statistics for one parsed MIDI track."""

    name: str
    note_count: int
    min_pitch: int
    max_pitch: int
    unique_pitches: int
    mean_velocity: float
    cc1_zero_events: int


@dataclass(frozen=True)
class OrchestrationAudit:
    """Complete symbolic audit report for a Standard MIDI File."""

    ok: bool
    duration_s: float
    tracks: tuple[TrackSummary, ...]
    issues: tuple[LintIssue, ...]


@dataclass(frozen=True)
class InstrumentRanges:
    """Playable MIDI pitch bounds ``(min_pitch, max_pitch)`` keyed by name substring."""

    bounds: tuple[tuple[str, tuple[int, int]], ...] = (
        ("contrabass", (28, 67)),
        ("pizzicato low", (28, 72)),
        ("cello", (36, 76)),
        ("violin", (55, 100)),
        ("pizz", (36, 88)),
        ("string", (36, 96)),
        ("horn", (41, 77)),
        ("brass", (36, 84)),
        ("harp", (24, 103)),
        ("piano", (21, 108)),
        ("organ", (24, 96)),
        ("choir", (48, 84)),
        ("timpani", (36, 60)),
        ("tubular", (60, 84)),
        ("bell", (60, 108)),
        ("celest", (60, 108)),
    )


def _read_vlq(data: bytes, pos: int) -> tuple[int, int]:
    val = 0
    while True:
        b = data[pos]
        pos += 1
        val = (val << 7) | (b & 0x7F)
        if not (b & 0x80):
            return val, pos


def _lookup_range(track_name: str, ranges: InstrumentRanges) -> tuple[int, int] | None:
    lower = track_name.lower()
    for key, bound in ranges.bounds:
        if key in lower:
            return bound
    return None


def _is_pedal_or_perc_track(track_name: str) -> bool:
    lower = track_name.lower()
    return any(k in lower for k in ("timpani", "organ", "drum", "perc", "bass", "bell"))


def _is_anchor_track(track_name: str) -> bool:
    lower = track_name.lower()
    return any(k in lower for k in ("organ", "timpani", "brass", "contrabass", "pizzicato low"))


def _is_percussion_track(track_name: str) -> bool:
    lower = track_name.lower()
    return any(k in lower for k in ("timpani", "drum", "perc", "cymbal", "snare"))


def _detect_mechanical_seesaw(
    timed_notes: Sequence[tuple[float, int]],
    min_run: int,
    max_ioi_s: float,
    block_min: int,
    chord_window_s: float = 0.02,
) -> tuple[int, float, int] | None:
    """Detect sustained rapid runs locked to <=2 distinct pitches/chords per block.

    Groups simultaneous chord attacks within *chord_window_s* into onset keys, splits
    into contiguous fast runs (inter-onset interval <= *max_ioi_s*), and scans for
    chained sub-blocks of >= *block_min* notes that use at most 2 distinct onset keys
    (catching both ``A-B-A-B`` seesaws and ``A-A-A-A`` machine-gunning, even across
    barline chord changes). Returns ``(total_notes, start_time_s, block_count)`` for
    the first offending run, or ``None`` if clean.
    """
    if len(timed_notes) < min_run:
        return None

    ordered = sorted(timed_notes, key=lambda x: x[0])
    steps: list[tuple[float, tuple[int, ...]]] = []
    cur_t = ordered[0][0]
    cur_pitches: set[int] = {ordered[0][1]}
    for t_s, pitch in ordered[1:]:
        if (t_s - cur_t) <= chord_window_s:
            cur_pitches.add(pitch)
        else:
            steps.append((cur_t, tuple(sorted(cur_pitches))))
            cur_t = t_s
            cur_pitches = {pitch}
    steps.append((cur_t, tuple(sorted(cur_pitches))))

    if len(steps) < min_run:
        return None

    # Split into contiguous fast runs where consecutive onset gaps <= max_ioi_s
    fast_runs: list[list[tuple[float, tuple[int, ...]]]] = []
    run: list[tuple[float, tuple[int, ...]]] = [steps[0]]
    for step in steps[1:]:
        if (step[0] - run[-1][0]) <= max_ioi_s:
            run.append(step)
        else:
            if len(run) >= min_run:
                fast_runs.append(run)
            run = [step]
    if len(run) >= min_run:
        fast_runs.append(run)

    for frun in fast_runs:
        n = len(frun)
        i = 0
        chain_notes = 0
        chain_blocks = 0
        chain_start_s = 0.0
        while i < n:
            seen: set[tuple[int, ...]] = {frun[i][1]}
            j = i + 1
            while j < n:
                if frun[j][1] in seen:
                    j += 1
                elif len(seen) < 2:
                    seen.add(frun[j][1])
                    j += 1
                else:
                    break
            seg_len = j - i
            if seg_len >= block_min:
                if chain_notes == 0:
                    chain_start_s = frun[i][0]
                chain_notes += seg_len
                chain_blocks += 1
                if chain_notes >= min_run:
                    return (chain_notes, chain_start_s, chain_blocks)
                i = j
            else:
                chain_notes = 0
                chain_blocks = 0
                i += 1
    return None


def lint_midi_file(
    midi_path: str | Path,
    ranges: InstrumentRanges | None = None,
    min_clash_overlap_s: float = 0.35,
    max_allowed_clashes: int = 4,
    check_cc1_zero: bool = True,
    custom_ranges: Mapping[str, tuple[int, int]] | None = None,
    seesaw_min_run: int = 12,
    seesaw_max_ioi_s: float = 0.35,
    seesaw_block_min: int = 6,
) -> OrchestrationAudit:
    """Parse *midi_path* and run orchestration, range, clash, and CC1 safety checks."""
    raw = Path(midi_path).read_bytes()
    if len(raw) < 14 or raw[:4] != b"MThd":
        raise ValueError(f"Not a valid Standard MIDI File: {midi_path}")

    hdr_len = struct.unpack(">I", raw[4:8])[0]
    _fmt, n_tracks, tpq = struct.unpack(">HHH", raw[8:14])
    pos = 8 + hdr_len

    tempo_events: list[tuple[int, int]] = [(0, 500_000)]
    time_sig: tuple[int, int] = (4, 4)
    # Each parsed track: (name, [(t0, t1, vel, pitch), ...], cc1_zeros)
    parsed_tracks: list[tuple[str, list[tuple[int, int, int, int]], list[int]]] = []

    for _ in range(n_tracks):
        if pos + 8 > len(raw) or raw[pos : pos + 4] != b"MTrk":
            break
        trk_len = struct.unpack(">I", raw[pos + 4 : pos + 8])[0]
        end_pos = pos + 8 + trk_len
        p = pos + 8
        tick = 0
        running_status = 0
        track_name = ""
        active: dict[tuple[int, int], tuple[int, int]] = {}
        notes: list[tuple[int, int, int, int]] = []
        cc1_zeros: list[int] = []

        while p < end_pos:
            delta, p = _read_vlq(raw, p)
            tick += delta
            if p >= end_pos:
                break
            status = raw[p]
            if status < 0x80:
                status = running_status
            else:
                p += 1
                if status < 0xF0:
                    running_status = status

            if status == 0xFF:
                meta_type = raw[p]
                p += 1
                mlen, p = _read_vlq(raw, p)
                mdata = raw[p : p + mlen]
                p += mlen
                if meta_type == 0x51 and mlen == 3:
                    us_per_beat = (mdata[0] << 16) | (mdata[1] << 8) | mdata[2]
                    tempo_events.append((tick, us_per_beat))
                elif meta_type == 0x58 and mlen >= 2:
                    time_sig = (mdata[0], 1 << mdata[1])
                elif meta_type == 0x03:
                    track_name = mdata.decode("utf-8", errors="ignore").strip()
            elif status in (0xF0, 0xF7):
                slen, p = _read_vlq(raw, p)
                p += slen
            else:
                cmd = status & 0xF0
                ch = status & 0x0F
                if cmd in (0xC0, 0xD0):
                    p += 1
                else:
                    d1 = raw[p]
                    d2 = raw[p + 1]
                    p += 2
                    if cmd == 0x90 and d2 > 0:
                        active[(ch, d1)] = (tick, d2)
                    elif cmd == 0x80 or (cmd == 0x90 and d2 == 0):
                        started = active.pop((ch, d1), None)
                        if started is not None:
                            notes.append((started[0], tick, started[1], d1))
                    elif cmd == 0xB0 and d1 == 1 and d2 == 0:
                        cc1_zeros.append(tick)

        if notes:
            parsed_tracks.append((track_name or f"Track {len(parsed_tracks) + 1}", notes, cc1_zeros))
        pos = end_pos

    # Build piecewise tempo converter
    tempo_by_tick: dict[int, int] = {}
    for t_tick, us in tempo_events:
        tempo_by_tick[t_tick] = us
    sorted_tempo = sorted(tempo_by_tick.items())

    def tick_to_s(target_tick: int) -> float:
        elapsed = 0.0
        cur_tick, cur_us = sorted_tempo[0]
        for next_tick, next_us in sorted_tempo[1:]:
            if next_tick >= target_tick:
                break
            elapsed += ((next_tick - cur_tick) / float(tpq)) * (cur_us / 1_000_000.0)
            cur_tick, cur_us = next_tick, next_us
        elapsed += ((target_tick - cur_tick) / float(tpq)) * (cur_us / 1_000_000.0)
        return elapsed

    range_table = ranges or InstrumentRanges()
    if custom_ranges:
        merged = tuple(custom_ranges.items()) + range_table.bounds
        range_table = InstrumentRanges(bounds=merged)

    summaries: list[TrackSummary] = []
    issues: list[LintIssue] = []
    # Collect timed notes across tracks for cross-track clash inspection: (t0_s, t1_s, pitch, track_name)
    all_timed: list[tuple[float, float, int, str]] = []
    max_end_s = 0.0

    for name, notes, cc1_zeros in parsed_tracks:
        pitches = [n[3] for n in notes]
        vels = [n[2] for n in notes]
        lo_p = min(pitches)
        hi_p = max(pitches)
        uniq = len(set(pitches))
        mean_v = round(sum(vels) / float(len(vels)), 1)

        summaries.append(
            TrackSummary(
                name=name,
                note_count=len(notes),
                min_pitch=lo_p,
                max_pitch=hi_p,
                unique_pitches=uniq,
                mean_velocity=mean_v,
                cc1_zero_events=len(cc1_zeros),
            )
        )

        # 1. Playable instrument range check
        bounds = _lookup_range(name, range_table)
        if bounds is not None:
            b_lo, b_hi = bounds
            out_notes = [(tick_to_s(t0), p) for t0, _t1, _v, p in notes if p < b_lo or p > b_hi]
            if out_notes:
                first_t, first_p = out_notes[0]
                issues.append(
                    LintIssue(
                        severity="warn",
                        code="OUT_OF_RANGE",
                        track=name,
                        message=(
                            f"{len(out_notes)} note(s) outside playable range [{b_lo}..{b_hi}] "
                            f"(observed [{lo_p}..{hi_p}], first MIDI {first_p})"
                        ),
                        time_s=round(first_t, 2),
                    )
                )

        # 2. Monotone melodic track check (non-pedal/percussion)
        if not _is_pedal_or_perc_track(name) and len(notes) >= 12 and uniq <= 2:
            issues.append(
                LintIssue(
                    severity="warn",
                    code="LOW_MELODIC_VARIETY",
                    track=name,
                    message=f"Track has {len(notes)} notes across only {uniq} unique pitch(es)",
                    time_s=0.0,
                )
            )

        # 3. CC1=0 muting hazard check for CC1-dynamics SFZ libraries
        if check_cc1_zero and cc1_zeros:
            active_hits = 0
            first_hit_s = 0.0
            for z_tick in cc1_zeros:
                for t0, t1, _v, _p in notes:
                    if t0 <= z_tick <= t1:
                        active_hits += 1
                        if active_hits == 1:
                            first_hit_s = tick_to_s(z_tick)
                        break
            if active_hits > 0:
                issues.append(
                    LintIssue(
                        severity="warn",
                        code="CC1_ZERO_MUTING",
                        track=name,
                        message=f"{active_hits} CC1=0 event(s) during active notes (can silence CC1-dynamics SFZ patches)",
                        time_s=round(first_hit_s, 2),
                    )
                )

        # 4. Lagged downbeat check: flag anchor voices repeatedly attacking a 16th-note late
        if _is_anchor_track(name):
            bar_ticks = max(1, int(round(time_sig[0] * tpq * (4.0 / float(max(1, time_sig[1]))))))
            lag_lo = int(tpq * 0.15)
            lag_hi = int(tpq * 0.35)
            strong_beats = [0, bar_ticks // 2] if time_sig == (6, 8) else [0]
            # Deduplicate chord attacks at the same tick
            unique_onsets = sorted({t0 for t0, _t1, _v, _p in notes})
            lagged: list[int] = []
            for onset in unique_onsets:
                in_bar = onset % bar_ticks
                if any(lag_lo <= (in_bar - sb) <= lag_hi for sb in strong_beats):
                    lagged.append(onset)
            if len(lagged) >= 3 and (len(lagged) / float(max(1, len(unique_onsets)))) >= 0.20:
                issues.append(
                    LintIssue(
                        severity="warn",
                        code="LAGGED_DOWNBEAT",
                        track=name,
                        message=(
                            f"{len(lagged)}/{len(unique_onsets)} anchor attacks land a 16th-note late "
                            f"after strong beats (first at {tick_to_s(lagged[0]):.1f}s)"
                        ),
                        time_s=round(tick_to_s(lagged[0]), 2),
                    )
                )

        track_timed: list[tuple[float, int]] = []
        for t0, t1, _v, pitch in notes:
            s0 = tick_to_s(t0)
            s1 = tick_to_s(max(t1, t0 + 1))
            if s1 > max_end_s:
                max_end_s = s1
            all_timed.append((s0, s1, pitch, name))
            track_timed.append((s0, pitch))

        # 5. Mechanical 2-pitch rapid seesaw / machine-gun ostinato check
        if not _is_percussion_track(name) and seesaw_min_run > 0:
            seesaw = _detect_mechanical_seesaw(
                track_timed,
                min_run=seesaw_min_run,
                max_ioi_s=seesaw_max_ioi_s,
                block_min=seesaw_block_min,
            )
            if seesaw is not None:
                run_notes, start_s, n_blocks = seesaw
                issues.append(
                    LintIssue(
                        severity="warn",
                        code="MECHANICAL_SEESAW",
                        track=name,
                        message=(
                            f"Rapid mechanical <=2-pitch ostinato ({run_notes} notes across "
                            f"{n_blocks} block(s), IOI<={seesaw_max_ioi_s:.2f}s) starting at {start_s:.1f}s"
                        ),
                        time_s=round(start_s, 2),
                    )
                )

    # 4. Sustained cross-track minor-second (1-semitone) clash check
    all_timed.sort(key=lambda x: x[0])
    clash_count = 0
    first_clash: tuple[float, str, str, int, int] | None = None
    active_window: list[tuple[float, float, int, str]] = []
    for s0, s1, pitch, name in all_timed:
        active_window = [item for item in active_window if item[1] > s0]
        for o0, o1, opitch, oname in active_window:
            if oname == name:
                continue
            if abs(pitch - opitch) == 1:
                overlap = min(s1, o1) - max(s0, o0)
                if overlap >= min_clash_overlap_s:
                    clash_count += 1
                    if first_clash is None:
                        first_clash = (max(s0, o0), name, oname, pitch, opitch)
        active_window.append((s0, s1, pitch, name))

    if clash_count > max_allowed_clashes and first_clash is not None:
        ct, n1, n2, p1, p2 = first_clash
        issues.append(
            LintIssue(
                severity="warn",
                code="MINOR_SECOND_CLASH",
                track=f"{n1} / {n2}",
                message=(
                    f"{clash_count} sustained minor-second clashes (>={min_clash_overlap_s:.2f}s); "
                    f"first at {ct:.1f}s (MIDI {p1} vs {p2})"
                ),
                time_s=round(ct, 2),
            )
        )

    has_errors = any(i.severity == "error" for i in issues)
    return OrchestrationAudit(
        ok=not has_errors,
        duration_s=round(max_end_s, 2),
        tracks=tuple(summaries),
        issues=tuple(issues),
    )
