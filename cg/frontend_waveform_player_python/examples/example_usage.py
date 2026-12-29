"""Example usage of waveform_player."""

import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

from src.waveform_player import NoteItem, PlayerMarker, PlayerTrack, render_waveform_page


def main() -> None:
    track = PlayerTrack(
        title="Demo Clip",
        audio_src="demo.wav",
        duration_s=30.0,
        waveform_samples=[0.1, 0.3, 0.7, 1.0, 0.6, 0.2],
        markers=[
            PlayerMarker(name="Part A", start_s=0.0, end_s=15.0),
            PlayerMarker(name="Part B", start_s=15.0, end_s=30.0),
        ],
        notes=[NoteItem(label="Peak", value="-1.0 dBFS", status="ok")],
        notes_label="Notes",
    )
    doc = render_waveform_page([track], page_title="Waveform Demo")
    print(f"Rendered HTML length: {len(doc)} chars")


if __name__ == "__main__":
    main()
