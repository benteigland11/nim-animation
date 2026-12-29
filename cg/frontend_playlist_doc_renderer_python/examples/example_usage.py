"""Render a portable playlist document from normalized records."""

import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

from src.playlist_doc_renderer import render_playlist


document = render_playlist(
    "Reusable Patterns",
    [
        {
            "number": 1,
            "title": "Keep the Signal",
            "concept": "Preserve a useful pattern.",
            "command": "tool save example",
            "suno": {"style": "Driving synth rock.", "lyrics": "[Chorus]\nKeep it alive"},
        }
    ],
    "A tiny collection of musical documentation.",
)
print(document)
