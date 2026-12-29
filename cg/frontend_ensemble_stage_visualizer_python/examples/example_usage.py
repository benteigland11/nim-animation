"""Example usage of ensemble_stage_visualizer."""

import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

from src.ensemble_stage_visualizer import StageNoteEvent, StageSection, render_stage_widget


def main() -> None:
    sections = [
        StageSection(
            id="lead",
            name="Lead",
            x=0.35,
            y=0.6,
            color="#38bdf8",
            events=[StageNoteEvent(0.0, 2.0, 90, 64)],
        ),
        StageSection(
            id="bass",
            name="Bass",
            x=0.65,
            y=0.6,
            color="#a78bfa",
            events=[StageNoteEvent(0.0, 4.0, 100, 40)],
        ),
    ]
    html_frag = render_stage_widget(sections, ["audio-0"], title="Demo Stage")
    print(f"Rendered stage fragment: {len(html_frag)} chars")


if __name__ == "__main__":
    main()
