"""Tests for waveform_player."""

import pytest

from src.waveform_player import (
    NoteItem,
    PlayerMarker,
    PlayerTrack,
    WaveformTheme,
    render_waveform_page,
    resample_waveform,
)


def test_resample_waveform_bounds_and_length():
    bars = resample_waveform([0.1, 0.5, 1.0, 0.2], target_bars=20)
    assert len(bars) == 20
    assert all(0.04 <= b <= 1.0 for b in bars)
    assert max(bars) == pytest.approx(1.0)


def test_resample_waveform_empty_and_invalid():
    assert len(resample_waveform([], target_bars=10)) == 10
    with pytest.raises(ValueError):
        resample_waveform([0.1], target_bars=0)


def test_render_waveform_page_includes_controls_markers_and_notes():
    track = PlayerTrack(
        title="Sample Track",
        audio_src="sample.wav",
        duration_s=65.0,
        waveform_samples=[0.1, 0.4, 0.9, 0.3],
        markers=[PlayerMarker(name="Intro", start_s=0.0, end_s=20.0)],
        notes=[NoteItem(label="Channel", value="Stereo", status="ok")],
        notes_label="Details",
        notes_status="ok",
    )
    html_out = render_waveform_page(
        [track],
        page_title="Review",
        theme=WaveformTheme(accent_start="#ff00aa"),
    )
    assert "Sample Track" in html_out
    assert "sample.wav" in html_out
    assert "1:05" in html_out
    assert "Details" in html_out
    assert "Stereo" in html_out
    assert "#ff00aa" in html_out
    assert 'orient="vertical"' in html_out
