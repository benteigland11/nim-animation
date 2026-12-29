"""Album Score Player widget public exports."""

from .album_score_player import (
    AlbumSection,
    AlbumTrack,
    ScorePlayerAssets,
    ScorePlayerIcons,
    ScorePlayerTheme,
    enhance_html_with_score_mode,
    format_duration,
    render_score_player_assets,
    strip_numeric_prefix,
)

__all__ = [
    "AlbumSection",
    "AlbumTrack",
    "ScorePlayerAssets",
    "ScorePlayerIcons",
    "ScorePlayerTheme",
    "enhance_html_with_score_mode",
    "format_duration",
    "render_score_player_assets",
    "strip_numeric_prefix",
]
