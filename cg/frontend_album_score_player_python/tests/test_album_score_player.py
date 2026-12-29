"""Tests for frontend-album-score-player-python."""

from __future__ import annotations

import pytest

from src.album_score_player import (
    AlbumSection,
    AlbumTrack,
    ScorePlayerTheme,
    enhance_html_with_score_mode,
    format_duration,
    render_score_player_assets,
    strip_numeric_prefix,
)


def _sample_tracks() -> list[AlbumTrack]:
    return [
        AlbumTrack(
            title="01 - Opening",
            subtitle="Quiet introduction",
            duration_s=65.0,
            sections=[AlbumSection("Part A", 0.0, 30.0), AlbumSection("Part B", 30.0, 65.0)],
        ),
        AlbumTrack(
            title="02 - Finale",
            subtitle="Full ensemble resolution",
            duration_s=90.5,
            sections=[AlbumSection("Climax", 0.0, 90.5)],
        ),
    ]


def test_format_duration() -> None:
    assert format_duration(0) == "0:00"
    assert format_duration(65.0) == "1:05"
    assert format_duration(125.9) == "2:05"
    assert format_duration(-10) == "0:00"


def test_strip_numeric_prefix() -> None:
    assert strip_numeric_prefix("01 - Opening") == "Opening"
    assert strip_numeric_prefix("12 - Epilogue") == "Epilogue"
    assert strip_numeric_prefix("Intro - Part 1") == "Intro - Part 1"


def test_render_assets_contains_svg_icons_and_hide_rules() -> None:
    assets = render_score_player_assets(
        tracks=_sample_tracks(),
        studio_hide_selectors=(".card", ".esv-card"),
        theme=ScorePlayerTheme(accent_start="#123456"),
    )
    assert "--asp-accent-start: #123456;" in assets.styles_html
    assert "body.asp-mode-score .card" in assets.styles_html
    assert "body.asp-mode-score .esv-card" in assets.styles_html
    assert "<svg" in assets.body_html
    assert "asp-ico-vol-high" in assets.body_html
    assert "asp-ico-vol-mute" in assets.body_html
    assert "aspToggleMute" in assets.script_html
    assert "asp-cover" in assets.body_html
    assert "asp-cover-svg" in assets.body_html
    assert "Opening" in assets.body_html
    assert "Finale" in assets.body_html


def test_cover_image_url_renders_img_tag() -> None:
    assets = render_score_player_assets(
        tracks=_sample_tracks(),
        cover_image_url="cover.png",
    )
    assert '<img class="asp-cover-img" src="cover.png"' in assets.body_html


def test_invalid_default_mode_raises() -> None:
    with pytest.raises(ValueError):
        render_score_player_assets(tracks=_sample_tracks(), default_mode="invalid")


def test_enhance_html_injects_into_page() -> None:
    base = (
        "<!doctype html><html><head><title>Demo</title></head>"
        "<body><header><h1>Demo</h1></header>"
        '<section class="esv-card">stage</section>'
        '<section class="card" id="card-0"><audio id="audio-0"></audio></section>'
        "</body></html>"
    )
    out = enhance_html_with_score_mode(
        base,
        tracks=_sample_tracks(),
        album_subtitle="Example Album",
        storage_key="example_mode",
    )
    assert 'id="asp-styles"' in out
    assert 'class="asp-mode-switch"' in out
    assert 'id="asp-stage"' in out
    assert 'id="asp-shell"' in out
    assert 'id="asp-script"' in out
    assert '"example_mode"' in out
    assert out.index('id="asp-shell"') < out.index('class="esv-card"')
