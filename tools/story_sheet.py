#!/usr/bin/env python3
"""Draw a story plan to scale and compare rendered frames with its light."""
from __future__ import annotations

import re
import textwrap
from pathlib import Path

from PIL import Image, ImageDraw

from sculpt_sheet import load_font

INK, QUIET, PAPER, RULE = "#1f2328", "#5c6570", "#fbfaf7", "#d9d6ce"
TENSION, MOOD = "#b3401f", "#2a6592"
SEVERITY = {"problem": "#a3211b", "warning": "#8a5a00", "suggestion": "#48606f"}


def srgb(linear):
    return tuple(round(255 * min(1, max(0, c)) ** (1 / 2.2)) for c in linear)


def swatch(beat):
    """Key and fill side by side, at the planned level and contrast."""
    light = beat["light"]
    key = 0.42 * 2 ** ((light["level"] - 0.5) * 4)
    fill = key * 2 ** -light["ratio"]
    return srgb([key * c for c in beat["tint"]]), srgb([fill * c for c in (0.9, 1.0, 1.15)])


def meter(path):
    """Mean display luminance and warmth of one frame."""
    with Image.open(path) as im:
        raw = im.convert("RGB").resize((96, 54), Image.Resampling.BOX).tobytes()
    px = [raw[i:i + 3] for i in range(0, len(raw), 3)]
    lin = [[(c / 255) ** 2.2 for c in p] for p in px]
    r, g, b = (sum(p[i] for p in lin) / len(lin) for i in range(3))
    return {"level": (0.2126 * r + 0.7152 * g + 0.0722 * b) ** (1 / 2.2),
            "warmth": (r - b) / max(r + b, 1e-6)}


def compare(plan, folder, level_gap=0.15, warmth_gap=0.35):
    """Check the order of the light, since framing and finish move absolute values."""
    readings = {}
    for path in sorted(Path(folder).glob("*.png")):
        numbers = re.findall(r"\d+", path.stem)
        if not numbers or path.stem in ("sheet", "story"):
            continue
        t = (int(numbers[-1]) + 0.5) / plan["fps"]
        for beat in plan["beats"]:
            if beat["start"] <= t < beat["start"] + beat["seconds"]:
                readings.setdefault(beat["name"], []).append((path, meter(path)))
    measured = {name: {"frame": str(rows[-1][0]), **{k: sum(m[k] for _, m in rows) / len(rows)
                for k in ("level", "warmth")}} for name, rows in readings.items()}
    notes = []
    seen = [b for b in plan["beats"] if b["name"] in measured]
    for a, b in zip(seen, seen[1:]):
        for key, gap, floor, up, down in (("level", level_gap, 0.02, "brighter", "darker"),
                                          ("warmth", warmth_gap, 0.04, "warmer", "cooler")):
            want = b["light"][key] - a["light"][key]
            got = measured[b["name"]][key] - measured[a["name"]][key]
            if abs(want) >= gap and got * (1 if want > 0 else -1) < floor:
                notes.append({"code": "LIGHT_MISSED", "severity": "warning", "beat": b["name"],
                              "message": f"Planned {up if want > 0 else down} than '{a['name']}', and the frames do not show it.",
                              "fix": "Check the key, the fill and what fills the frame."})
    missing = [b["name"] for b in plan["beats"] if b["name"] not in measured]
    return measured, notes, missing


def draw(plan, out, measured=None, width=1800):
    title, body, small = load_font("sans-serif:bold", 34), load_font("sans-serif", 20), load_font("sans-serif", 17)
    left, right = 130, width - 40
    total = plan["seconds"]
    x = lambda t: left + (right - left) * t / total
    beats = plan["beats"]
    cards_top = 480 + (150 if measured else 0)
    probe = ImageDraw.Draw(Image.new("RGB", (8, 8)))
    wrap = lambda text, w: textwrap.wrap(text, max(12, int(w / probe.textlength("n", font=body))))
    rows = []
    for i, b in enumerate(beats):
        rows.append((i, b, wrap(b["see"], 760), wrap(f"{b['light']['source'] or 'no source'}", 420)))
    notes = [(n, wrap(f"{n['message']} {n['fix']}", width - 400)) for n in plan["notes"]]
    height = cards_top + 40 + sum(26 * max(len(s), len(l)) + 14 for _, _, s, l in rows) + 40
    height += sum(26 * len(t) + 10 for _, t in notes) + (40 if notes else 50)
    im = Image.new("RGB", (width, height), PAPER)
    d = ImageDraw.Draw(im)
    d.text((40, 28), plan["title"], font=title, fill=INK)
    d.text((40, 74), f"{total:.1f} s   wants to {plan['want'] or '?'}   against {plan['obstacle'] or '?'}", font=body, fill=QUIET)

    def label(y, text):
        d.text((40, y), text, font=small, fill=QUIET)

    # Shots to scale. The turn is solid and its hold is marked.
    label(132, "Shots")
    label(200, "Light")
    for y, text, colour in ((306, "Tension", TENSION), (336, "Mood", MOOD)):
        label(y, text)
        d.rectangle((40, y + 24, 100, y + 27), fill=colour)
    for i, b in enumerate(beats):
        a, z = x(b["start"]), x(b["start"] + b["seconds"])
        d.rectangle((a, 120, z - 1, 168), fill=INK if b["turn"] else "#e6e2d8")
        if b["cut"]:
            d.line((a, 112, a, 420), fill=INK, width=2)
        else:
            d.line((a, 120, a, 168), fill=RULE, width=2)
        d.text((a + 8, 124), str(i + 1), font=small, fill=PAPER if b["turn"] else INK)
        if z - a > 90:
            d.text((a + 8, 144), b["size"], font=small, fill=PAPER if b["turn"] else QUIET)
        if b["hold"]:
            d.rectangle((x(b["start"] + b["seconds"] - min(b["hold"], b["seconds"])), 162, z - 1, 168), fill=TENSION)
        key, fill = swatch(b)
        d.rectangle((a, 184, a + (z - a) * 0.62, 236), fill=key)
        d.rectangle((a + (z - a) * 0.62, 184, z - 1, 236), fill=fill)

    # Tension fills from the base. Mood is a line around the middle.
    base, top = 420, 262
    d.line((left, base, right, base), fill=RULE, width=2)
    mid = lambda b: x(b["start"] + b["seconds"] / 2)
    curve = [(x(0), beats[0]["tension"])] + [(mid(b), b["tension"]) for b in beats] + [(x(total), beats[-1]["tension"])]
    points = [(px, base - (base - top) * v) for px, v in curve]
    d.polygon([(left, base), *points, (right, base)], fill="#f0d9cf")
    d.line(points, fill=TENSION, width=4, joint="curve")
    mood = [(x(0), beats[0]["mood"])] + [(mid(b), b["mood"]) for b in beats] + [(x(total), beats[-1]["mood"])]
    d.line([(px, (base + top) / 2 - (base - top) / 2 * v) for px, v in mood], fill=MOOD, width=4, joint="curve")
    ticks = max(1, round(total / 12))
    for s in range(0, int(total) + 1, ticks):
        d.text((x(s) - 5, 428), str(s), font=small, fill=QUIET)
    label(428, "Seconds")

    if measured:
        label(530, "Frames")
        for b in beats:
            if b["name"] in measured:
                a, z = x(b["start"]), x(b["start"] + b["seconds"])
                with Image.open(measured[b["name"]]["frame"]) as frame:
                    thumb = frame.convert("RGB")
                    thumb.thumbnail((max(8, int(z - a - 6)), 140))
                im.paste(thumb, (int(a + 3), 470))

    y = cards_top
    d.line((40, y - 14, right, y - 14), fill=RULE, width=2)
    for i, b, see, source in rows:
        d.text((40, y), str(i + 1), font=body, fill=INK)
        d.text((74, y), f"{b['start']:.1f} s", font=body, fill=QUIET)
        d.text((160, y), b["name"], font=body, fill=INK)
        d.text((330, y), {"opening": "", "andThen": "and then"}.get(b["link"], b["link"]), font=body, fill=TENSION)
        for k, line in enumerate(see):
            d.text((450, y + 26 * k), line, font=body, fill=INK)
        for k, line in enumerate(source):
            d.text((1290, y + 26 * k), line, font=body, fill=QUIET)
        y += 26 * max(len(see), len(source)) + 14
    y += 10
    d.line((40, y, right, y), fill=RULE, width=2)
    y += 18
    if not notes:
        d.text((40, y), "No notes.", font=body, fill=QUIET)
    for n, text in notes:
        d.text((40, y), n["severity"].capitalize(), font=body, fill=SEVERITY[n["severity"]])
        d.text((160, y), n["beat"] or "whole scene", font=body, fill=INK)
        for k, line in enumerate(text):
            d.text((330, y + 26 * k), line, font=body, fill=INK)
        y += 26 * len(text) + 10
    out = Path(out)
    out.parent.mkdir(parents=True, exist_ok=True)
    im.save(out)
    return out
