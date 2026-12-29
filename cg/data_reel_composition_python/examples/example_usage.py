"""Example usage for Reel Composition Timeline."""

from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from src.reel_composition import compose_reel_timeline


composition = compose_reel_timeline(
    clips=[
        {"clip_id": "intro", "duration": 3.0},
        {"clip_id": "demo", "duration": 5.0},
    ],
    lanes={
        "dialogue": [
            {"clip_id": "intro", "asset": "dialogue/intro.wav", "volume": 0.9},
        ],
        "sfx": [
            {"clip_id": "demo", "asset": "sfx/click.wav", "offset": 1.5, "duration": 0.25},
        ],
        "music": [
            {"asset": "music/bed.wav", "volume": 0.35},
        ],
    },
)

print(composition.to_dict()["duration"])
