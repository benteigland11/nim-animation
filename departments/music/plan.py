"""Music Department Stage-1 Score Blueprint & Pause-and-Think Critique wrapper."""

from __future__ import annotations

from pathlib import Path
import sys


def _ensure_widget_on_path() -> None:
    candidates = [
        Path.cwd() / "cg" / "universal_score_blueprint_python" / "src",
        Path.home() / ".local" / "share" / "cartograph" / "Widget_Library" / "universal" / "universal-score-blueprint-python" / "src",
    ]
    for path in candidates:
        if path.is_dir() and str(path) not in sys.path:
            sys.path.insert(0, str(path))


_ensure_widget_on_path()

from score_blueprint import (  # noqa: E402
    BlueprintAudit,
    BlueprintCritique,
    MotifSpec,
    PatternProfile,
    ResolvedBar,
    ScoreBlueprint,
    SectionBlueprint,
    SectionSummary,
    VoiceAssignment,
    critique_blueprint,
    default_pattern_catalog,
    iter_blueprint_bars,
    parse_chord_symbol,
    project_motif_to_chord,
    render_blueprint_report,
    scale_pitches_for_key,
)


def review_blueprint(
    blueprint: ScoreBlueprint,
    out_md_path: str | Path | None = None,
    require_ready: bool = False,
    **critique_kwargs,
) -> tuple[BlueprintAudit, str]:
    """Run the Pause & Think critique on *blueprint*, optionally saving a Markdown spotting sheet.

    When *require_ready* is True, raises ``ValueError`` if any ``conflict`` findings
    remain so MIDI compilation cannot proceed until the paper plan is revised.
    """
    audit = critique_blueprint(blueprint, **critique_kwargs)
    report = render_blueprint_report(blueprint, audit)
    if out_md_path is not None:
        p = Path(out_md_path)
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(report + "\n", encoding="utf-8")
    if require_ready and not audit.ready_to_compose:
        raise ValueError(
            f"Blueprint {blueprint.title!r} has unresolved pattern conflicts — pause and revise:\n\n{report}"
        )
    return audit, report


__all__ = [
    "BlueprintAudit",
    "BlueprintCritique",
    "MotifSpec",
    "PatternProfile",
    "ResolvedBar",
    "ScoreBlueprint",
    "SectionBlueprint",
    "SectionSummary",
    "VoiceAssignment",
    "critique_blueprint",
    "default_pattern_catalog",
    "iter_blueprint_bars",
    "parse_chord_symbol",
    "project_motif_to_chord",
    "render_blueprint_report",
    "review_blueprint",
    "scale_pitches_for_key",
]
