"""Tests for ensemble_stage_visualizer."""

import pytest

from src.ensemble_stage_visualizer import (
    StageNoteEvent,
    StageSection,
    StageTheme,
    render_stage_widget,
)


def test_render_stage_widget_contains_sections_events_and_audio_ids():
    sections = [
        StageSection(
            id="strings",
            name="Strings",
            x=0.25,
            y=0.65,
            color="#38bdf8",
            events=[StageNoteEvent(start_s=0.0, end_s=2.0, velocity=96, pitch=62)],
        ),
        StageSection(
            id="brass",
            name="Brass",
            x=0.72,
            y=0.35,
            color="#f59e0b",
            events=[StageNoteEvent(start_s=1.0, end_s=3.0, velocity=110, pitch=69)],
        ),
    ]
    frag = render_stage_widget(
        sections=sections,
        audio_element_ids=["audio-0", "audio-1"],
        container_id="main-stage",
        title="Live Stage",
        theme=StageTheme(bg="#101010"),
    )
    assert "main-stage-canvas" in frag
    assert "Live Stage" in frag
    assert '"Strings"' in frag
    assert '"Brass"' in frag
    assert '"audio-0"' in frag
    assert "#101010" in frag


def test_render_stage_widget_rejects_tiny_height():
    with pytest.raises(ValueError):
        render_stage_widget([], ["audio-0"], height_px=80)


def test_render_stage_widget_supports_per_audio_sections():
    s1 = [StageSection(id="p", name="Piano", x=0.5, y=0.6, color="#38bdf8")]
    s2 = [StageSection(id="o", name="Organ", x=0.5, y=0.2, color="#facc15")]
    frag = render_stage_widget(
        sections=s1,
        audio_element_ids=["audio-0", "audio-1"],
        sections_by_audio={"audio-0": s1, "audio-1": s2},
    )
    assert '"audio-0"' in frag
    assert '"audio-1"' in frag
    assert '"Piano"' in frag
    assert '"Organ"' in frag
