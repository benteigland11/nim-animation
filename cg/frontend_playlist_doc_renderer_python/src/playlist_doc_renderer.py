from typing import Any, Mapping, Sequence


def _code(value: str) -> str:
    return f"`{value.replace('`', chr(92) + '`')}`"


def _track_markdown(track: Mapping[str, Any]) -> str:
    number = int(track.get("number", 0))
    title = str(track.get("title", "Untitled"))
    lines = [f"## {number:02d} — {title}", ""]

    if track.get("audio_url"):
        lines.extend([f"▶ [Listen]({track['audio_url']})", ""])
    if track.get("concept"):
        lines.extend([f"**Concept:** {track['concept']}", ""])
    if track.get("command"):
        lines.extend([f"**Command:** {_code(str(track['command']))}", ""])

    package = track.get("suno", {})
    if package:
        lines.extend(["<details>", "<summary>Suno generation package</summary>", ""])
        for label, key in (("Style", "style"), ("Exclude", "exclude"), ("Lyrics", "lyrics")):
            value = package.get(key)
            if value:
                lines.extend([f"### {label}", "", "```text", str(value), "```", ""])
        lines.extend(["</details>", ""])

    return "\n".join(lines).rstrip()


def render_playlist(
    title: str,
    tracks: Sequence[Mapping[str, Any]],
    description: str = "",
) -> str:
    """Render ordered track records into a Markdown playlist document."""

    lines = [f"# {title}"]
    if description:
        lines.extend(["", description])
    if tracks:
        lines.extend(["", "\n\n".join(_track_markdown(track) for track in tracks)])
    return "\n".join(lines).rstrip() + "\n"
