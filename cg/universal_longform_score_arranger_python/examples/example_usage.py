"""Runnable example for universal-longform-score-arranger-python."""

from __future__ import annotations

from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from src.longform_score_arranger import (
    build_longform_plan,
    check_longform_pacing,
    symphonic_arc_sections,
    transpose_notes,
)


def main() -> None:
    plan = build_longform_plan(symphonic_arc_sections(base_bpm=104.0), time_sig=(4, 4), tpq=480)
    report = check_longform_pacing(plan, min_duration_s=150.0)
    print(f"Total bars: {plan.total_bars}, duration: {plan.total_duration_s:.1f}s, pacing_ok={report.ok}")
    for sec in plan.sections:
        print(f"  - {sec.name}: bars {sec.start_bar}-{sec.end_bar} ({sec.start_s:.1f}s-{sec.end_s:.1f}s), key={sec.key_offset:+d}, density={sec.density}")

    seed_motif = [(0, 480, 62), (480, 240, 65), (720, 480, 69)]
    bridge_motif = transpose_notes(seed_motif, plan.section("Modulated Bridge").key_offset)
    print(f"Modulated bridge pitches: {[p for _, _, p in bridge_motif]}")


if __name__ == "__main__":
    main()
