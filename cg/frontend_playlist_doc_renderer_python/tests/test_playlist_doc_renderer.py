from src.playlist_doc_renderer import render_playlist


def test_renders_playlist_metadata_and_generation_package():
    result = render_playlist(
        "Reusable Patterns",
        [
            {
                "number": 1,
                "title": "Keep the Signal",
                "concept": "Preserve a useful pattern.",
                "command": "tool save example",
                "audio_url": "https://example.com/audio/one",
                "suno": {
                    "style": "Driving synth rock.",
                    "exclude": "acoustic guitar",
                    "lyrics": "[Chorus]\nKeep the signal alive",
                },
            }
        ],
        "Documentation you can hear.",
    )

    assert result.startswith("# Reusable Patterns\n")
    assert "## 01 — Keep the Signal" in result
    assert "[Listen](https://example.com/audio/one)" in result
    assert "`tool save example`" in result
    assert "<details>" in result
    assert "Driving synth rock." in result


def test_omits_optional_sections_when_values_are_missing():
    result = render_playlist("Minimal", [{"number": 2, "title": "Quiet Track"}])

    assert "## 02 — Quiet Track" in result
    assert "Listen" not in result
    assert "<details>" not in result


def test_empty_playlist_has_stable_trailing_newline():
    assert render_playlist("Empty", []) == "# Empty\n"
