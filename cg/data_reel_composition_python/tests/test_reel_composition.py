from pathlib import Path
import sys

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from src.reel_composition import ReelCompositionError, compose_reel_timeline, resolve_clips


def test_resolves_clip_boundaries_from_durations() -> None:
    clips = resolve_clips([
        {"clip_id": "intro", "duration": 2.5},
        {"clip_id": "build", "duration": 3.0},
    ])

    assert clips[0].start == 0.0
    assert clips[0].end == 2.5
    assert clips[1].start == 2.5
    assert clips[1].end == 5.5


def test_resolves_dialogue_sfx_and_music_lanes() -> None:
    composition = compose_reel_timeline(
        clips=[
            {"clip_id": "intro", "duration": 4.0},
            {"clip_id": "build", "duration": 6.0},
        ],
        lanes={
            "dialogue": [
                {"clip_id": "intro", "asset": "dialogue/intro.wav", "volume": 0.8},
            ],
            "sfx": [
                {"clip_id": "build", "asset": "sfx/hit.wav", "offset": 1.25, "duration": 0.5, "label": "hit"},
            ],
            "music": [
                {"asset": "music/bed.wav", "volume": 0.4},
            ],
        },
    )

    by_lane = {track.lane: track for track in composition.tracks}
    assert composition.duration == 10.0
    assert by_lane["dialogue"].items[0].start == 0.0
    assert by_lane["dialogue"].items[0].end == 4.0
    assert by_lane["sfx"].items[0].start == 5.25
    assert by_lane["sfx"].items[0].duration == 0.5
    assert by_lane["music"].items[0].start == 0.0
    assert by_lane["music"].items[0].end == 10.0


def test_trims_clip_relative_lane_item_to_clip_end() -> None:
    composition = compose_reel_timeline(
        clips=[{"clip_id": "clip-a", "duration": 3.0}],
        lanes={"sfx": [{"clip_id": "clip-a", "asset": "sfx/long.wav", "offset": 2.5, "duration": 4.0}]},
    )

    item = composition.tracks[0].items[0]
    assert item.start == 2.5
    assert item.end == 3.0
    assert item.duration == 0.5


def test_rejects_unknown_clip_reference() -> None:
    with pytest.raises(ReelCompositionError, match="unknown clip_id"):
        compose_reel_timeline(
            clips=[{"clip_id": "clip-a", "duration": 3.0}],
            lanes={"sfx": [{"clip_id": "missing", "asset": "sfx/hit.wav", "duration": 1.0}]},
        )


def test_agent_comments_lane_resolution() -> None:
    composition = compose_reel_timeline(
        clips=[
            {"clip_id": "intro", "duration": 4.0},
        ],
        lanes={
            "agent_comments": [
                {"start": 1.0, "duration": 2.0, "comment": "Write an intro hook here"},
                {"clip_id": "intro", "offset": 0.5, "comment": "Intro comment"},
            ]
        }
    )

    by_lane = {track.lane: track for track in composition.tracks}
    comments_track = by_lane["agent_comments"]
    assert len(comments_track.items) == 2

    # First comment (absolute)
    item1 = comments_track.items[0]
    assert item1.start == 1.0
    assert item1.duration == 2.0
    assert item1.asset == "comment"
    assert item1.label == "Write an intro hook here"
    assert item1.metadata["comment"] == "Write an intro hook here"

    # Second comment (relative to clip)
    item2 = comments_track.items[1]
    assert item2.start == 0.5
    assert item2.end == 4.0
    assert item2.duration == 3.5
    assert item2.asset == "comment"
    assert item2.label == "Intro comment"
    assert item2.metadata["comment"] == "Intro comment"

