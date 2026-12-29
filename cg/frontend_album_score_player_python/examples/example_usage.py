"""Runnable example for frontend-album-score-player-python."""

from __future__ import annotations

from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from src.album_score_player import AlbumSection, AlbumTrack, enhance_html_with_score_mode


def main() -> None:
    tracks = [
        AlbumTrack(
            title="01 - First Movement",
            subtitle="Solo strings introduction",
            duration_s=62.0,
            sections=[AlbumSection("Theme A", 0.0, 31.0), AlbumSection("Theme B", 31.0, 62.0)],
        ),
        AlbumTrack(
            title="02 - Second Movement",
            subtitle="Rhythmic development and resolution",
            duration_s=84.0,
            sections=[AlbumSection("Development", 0.0, 50.0), AlbumSection("Coda", 50.0, 84.0)],
        ),
    ]
    sample_page = (
        "<!doctype html><html><head><title>Example Album</title></head>"
        "<body><header><h1>Example Album</h1></header>"
        '<section class="esv-card">Visualizer</section>'
        '<section class="card" id="card-0"><audio id="audio-0"></audio></section>'
        '<section class="card" id="card-1"><audio id="audio-1"></audio></section>'
        "</body></html>"
    )
    enhanced = enhance_html_with_score_mode(sample_page, tracks=tracks, album_subtitle="Demo Soundtrack")
    print(f"Enhanced HTML length: {len(enhanced)} bytes")


if __name__ == "__main__":
    main()
