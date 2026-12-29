"""Tests for universal-longform-score-arranger-python."""

from __future__ import annotations

import pytest

from src.longform_score_arranger import (
    FormSection,
    augment_notes,
    build_longform_plan,
    check_longform_pacing,
    fragment_notes,
    invert_notes,
    measure_windowed_contrast_db,
    sequence_motif,
    symphonic_arc_sections,
    ticks_per_bar,
    transpose_notes,
)


def test_ticks_per_bar_for_common_and_compound_meters() -> None:
    assert ticks_per_bar((4, 4), tpq=480) == 1920
    assert ticks_per_bar((3, 4), tpq=480) == 1440
    assert ticks_per_bar((6, 8), tpq=480) == 1440


def test_symphonic_arc_exceeds_two_minutes_and_passes_pacing() -> None:
    sections = symphonic_arc_sections(base_bpm=108.0)
    plan = build_longform_plan(sections, time_sig=(4, 4), tpq=480)
    assert plan.total_duration_s > 180.0
    assert len(plan.sections) == 7
    assert plan.section("Quiet Breath").density == "solo"
    report = check_longform_pacing(plan, min_duration_s=150.0)
    assert report.ok
    assert report.unique_keys >= 3
    assert report.unique_densities >= 4


def test_pacing_flags_short_monolithic_piece() -> None:
    short = [FormSection("Only Section", bars=12, tempo_bpm=120.0, key_offset=0, density="tutti")]
    plan = build_longform_plan(short)
    report = check_longform_pacing(plan, min_duration_s=120.0)
    assert not report.ok
    assert len(report.warnings) >= 3


def test_thematic_development_operators() -> None:
    motif = [(0, 480, 62), (480, 240, 65), (720, 480, 69)]
    up = transpose_notes(motif, 3)
    assert [p for _, _, p in up] == [65, 68, 72]

    inv = invert_notes(motif, pivot_pitch=62)
    assert [p for _, _, p in inv] == [62, 59, 55]

    aug = augment_notes(motif, 2.0)
    assert aug == [(0, 960, 62), (960, 480, 65), (1440, 960, 69)]

    frag = fragment_notes(motif, 1, 3, shift_to_tick=1920)
    assert frag == [(1920, 240, 65), (2160, 480, 69)]

    seq = sequence_motif(motif, step_semitones=2, step_ticks=1920, repeats=2)
    assert len(seq) == 6
    assert seq[3] == (1920, 480, 64)


def test_windowed_contrast_measures_quiet_to_loud_spread() -> None:
    quiet = [0.02] * 60
    loud = [0.20] * 60
    lo, hi, spread = measure_windowed_contrast_db(quiet + loud, hop_s=0.25, window_s=10.0)
    assert hi > lo
    assert spread == pytest.approx(20.0, abs=0.5)
