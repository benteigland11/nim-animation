"""Extract per-section MIDI performance events for the animated ensemble stage."""

from __future__ import annotations

import math
from pathlib import Path
import re
import struct
import sys


def _add_stage_widget() -> None:
    wid = "frontend-ensemble-stage-visualizer-python"
    pkg = wid.replace("-", "_")
    candidates = [
        Path.cwd() / "cg" / pkg / "src",
        Path.cwd() / "cg" / wid / "src",
        Path(__file__).resolve().parents[2] / "Widget_Library" / "frontend" / wid / "src",
    ]
    for src in candidates:
        if src.is_dir():
            if str(src) not in sys.path:
                sys.path.insert(0, str(src))
            return


_add_stage_widget()
from ensemble_stage_visualizer import StageNoteEvent, StageSection  # noqa: E402


# Classic semicircular orchestral seating map in Warm Obsidian & Brushed Amber palette:
# (x, y, color, radius)
ORCHESTRAL_SEATING: dict[str, tuple[float, float, str, float]] = {
    "harp": (0.14, 0.72, "#e8c888", 0.060),
    "guitar": (0.50, 0.58, "#e8b96a", 0.110),
    "nylon": (0.50, 0.58, "#e8b96a", 0.110),
    "piano lh": (0.21, 0.66, "#d9b273", 0.066),
    "piano rh": (0.31, 0.66, "#f0d39a", 0.066),
    "piano": (0.24, 0.66, "#e6c387", 0.068),
    "string": (0.33, 0.76, "#d99b43", 0.072),
    "violin": (0.33, 0.76, "#d99b43", 0.072),
    "cello": (0.50, 0.78, "#e2b262", 0.068),
    "pizz": (0.68, 0.76, "#c4843d", 0.064),
    "horn": (0.30, 0.47, "#e59a3c", 0.066),
    "brass": (0.70, 0.47, "#d46f38", 0.070),
    "timpani": (0.19, 0.27, "#c95b42", 0.064),
    "cymbal": (0.28, 0.24, "#d9b273", 0.056),
    "drum": (0.14, 0.34, "#c95b42", 0.060),
    "flute": (0.41, 0.56, "#e8d6be", 0.056),
    "oboe": (0.50, 0.54, "#d9b273", 0.056),
    "clarinet": (0.59, 0.56, "#cbb397", 0.056),
    "bassoon": (0.64, 0.44, "#b87628", 0.058),
    "organ": (0.50, 0.20, "#f2c66d", 0.082),
    "choir": (0.79, 0.27, "#cbb397", 0.072),
    "bell": (0.87, 0.66, "#a6bfa0", 0.058),
}


def _read_vlq(data: bytes, pos: int) -> tuple[int, int]:
    val = 0
    while True:
        b = data[pos]
        pos += 1
        val = (val << 7) | (b & 0x7F)
        if not (b & 0x80):
            return val, pos


def _seat_for_name(name: str, fallback_idx: int, total: int) -> tuple[float, float, str, float]:
    lower = name.lower()
    for key, spec in ORCHESTRAL_SEATING.items():
        if key in lower:
            return spec
    # Automatic semicircular arc fallback for arbitrary ensembles
    frac = (fallback_idx + 1) / (total + 1)
    angle = math.pi * (1.12 + 0.76 * frac)
    x = 0.5 + 0.36 * math.cos(angle)
    y = 0.85 + 0.55 * math.sin(angle)
    palette = ("#d99b43", "#e2b262", "#d46f38", "#cbb397", "#a6bfa0", "#c95b42")
    return (x, y, palette[fallback_idx % len(palette)], 0.065)


def _resolve_seat_collisions(
    coords: list[tuple[float, float, str, float]],
    min_dist: float = 0.10,
) -> list[tuple[float, float, str, float]]:
    """Nudge any overlapping instrument seats apart so split tracks never stack."""
    out = [list(c) for c in coords]
    for _ in range(6):
        moved = False
        for i in range(len(out)):
            for j in range(i + 1, len(out)):
                dx = out[j][0] - out[i][0]
                dy = out[j][1] - out[i][1]
                dist = math.hypot(dx, dy)
                if dist < min_dist:
                    # Spread horizontally along the stage if exact overlap
                    if dist < 1e-4:
                        dx, dy, dist = 1.0, 0.0, 1.0
                    push = (min_dist - dist) * 0.55
                    ux, uy = dx / dist, dy / dist
                    out[i][0] = min(0.92, max(0.08, out[i][0] - ux * push))
                    out[i][1] = min(0.86, max(0.14, out[i][1] - uy * push))
                    out[j][0] = min(0.92, max(0.08, out[j][0] + ux * push))
                    out[j][1] = min(0.86, max(0.14, out[j][1] + uy * push))
                    moved = True
        if not moved:
            break
    return [(x, y, col, rad) for x, y, col, rad in out]


def load_midi_stage_sections(midi_path: str | Path) -> list[StageSection]:
    """Parse a Standard MIDI File into StageSection records with real note timings."""
    raw = Path(midi_path).read_bytes()
    if raw[:4] != b"MThd":
        raise ValueError(f"Not a valid MIDI file: {midi_path}")
    hdr_len = struct.unpack(">I", raw[4:8])[0]
    _fmt, n_tracks, tpq = struct.unpack(">HHH", raw[8:14])
    pos = 8 + hdr_len

    tempo_events: list[tuple[int, int]] = [(0, 500_000)]  # (tick, us_per_beat)
    parsed_tracks: list[tuple[str, list[tuple[int, int, int, int]]]] = []

    for _ in range(n_tracks):
        if pos + 8 > len(raw) or raw[pos:pos + 4] != b"MTrk":
            break
        trk_len = struct.unpack(">I", raw[pos + 4:pos + 8])[0]
        end_pos = pos + 8 + trk_len
        p = pos + 8
        tick = 0
        running_status = 0
        track_name = ""
        active: dict[tuple[int, int], tuple[int, int]] = {}
        notes: list[tuple[int, int, int, int]] = []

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
                mdata = raw[p:p + mlen]
                p += mlen
                if meta_type == 0x51 and mlen == 3:
                    us_per_beat = (mdata[0] << 16) | (mdata[1] << 8) | mdata[2]
                    tempo_events.append((tick, us_per_beat))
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

        if notes:
            parsed_tracks.append((track_name or f"Part {len(parsed_tracks) + 1}", notes))
        pos = end_pos

    # Merge per-string guitar tracks (e.g. "Nylon Classical Guitar S6 (E)" .. "S1 (e)")
    # into a single unified guitar seat on stage.
    string_suffix_re = re.compile(r"\s+S[1-6]\s*\([^)]+\)\s*$", re.IGNORECASE)
    merged_tracks: list[tuple[str, list[tuple[int, int, int, int]]]] = []
    merged_idx_by_name: dict[str, int] = {}
    for name, notes in parsed_tracks:
        base_name = string_suffix_re.sub("", name).strip()
        if base_name != name:
            if base_name in merged_idx_by_name:
                merged_tracks[merged_idx_by_name[base_name]][1].extend(notes)
            else:
                merged_idx_by_name[base_name] = len(merged_tracks)
                merged_tracks.append((base_name, list(notes)))
        else:
            merged_tracks.append((name, notes))
    parsed_tracks = merged_tracks

    # Build piecewise tempo map (deduplicating same-tick changes by keeping latest)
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

    raw_seats = [
        _seat_for_name(name, idx, len(parsed_tracks))
        for idx, (name, _) in enumerate(parsed_tracks)
    ]
    resolved_seats = _resolve_seat_collisions(raw_seats)

    sections: list[StageSection] = []
    for idx, ((name, notes), (x, y, color, radius)) in enumerate(zip(parsed_tracks, resolved_seats)):
        events = [
            StageNoteEvent(
                start_s=tick_to_s(t0),
                end_s=tick_to_s(max(t1, t0 + 1)),
                velocity=vel,
                pitch=pitch,
            )
            for t0, t1, vel, pitch in notes
        ]
        sections.append(
            StageSection(
                id=f"sec-{idx}",
                name=name,
                x=x,
                y=y,
                color=color,
                radius=radius,
                events=events,
            )
        )
    return sections
