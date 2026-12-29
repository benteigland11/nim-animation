"""Read the paired reach measurements and write one 1200 by 272 RGBA strip per frame."""
import csv
import math
import sys

from matplotlib.backends.backend_agg import FigureCanvasAgg
from matplotlib.figure import Figure


def draw(rows, output):
    if [r["frame"] for r in rows] != list(range(54)):
        raise ValueError("Expected all 54 frames of the reach in sequence")
    for row in rows:
        row["wrist_mm"] = math.hypot(*(row[f"wrist_d{k}_mm"] for k in "xyz"))

    ink, muted, bg = "#f0f5fa", "#adbdce", "#101923"
    fig = Figure(figsize=(12, 2.72), dpi=100, facecolor=bg)
    canvas = FigureCanvasAgg(fig)
    guides = []
    groups = [
        ("Cloth and wrist", ["Coat", "Sleeve", "Wrist"],
         ["max_travel", "sleeve_travel", "wrist"], ["#f5c07e", "#7ce0d2", "#ec90b9"], 18),
        ("Finger response", ["Thumb", "Index", "Middle", "Ring", "Little"],
         ["thumb", "index", "middle", "ring", "little"],
         ["#f5c07e", "#7ce0d2", "#ec90b9", "#a794ff", "#83c6ff"], 8),
    ]
    for column, (title, labels, keys, colors, limit) in enumerate(groups):
        x = 0.048 + column * 0.5
        fig.text(x, .859, title + "   /   mm", size=14, weight="bold", color=ink)
        ax = fig.add_axes([x, .14, .426, .48], facecolor=bg)
        ax.set_xlim(0, len(rows)-1)
        ax.set_xticks([0, 12, 24, 36, 48], ["0", "0.5 s", "1 s", "1.5 s", "2 s"])
        ax.set_ylim(0, limit)
        ax.set_yticks([0, 4, 8, 12, 16] if column == 0 else [0, 2, 4, 6, 8])
        ax.tick_params(colors=muted, length=0, pad=6, labelsize=9)
        ax.grid(color="#304154", linewidth=.8)
        ax.spines[:].set_visible(False)
        values = [[r[k+"_mm"] for k in keys] for r in rows]
        for j, (name, color, track) in enumerate(zip(labels, colors, zip(*values))):
            fig.text(x+j*.426/len(keys), .718, name, color=color, size=11, weight="bold")
            ax.plot(track, color=color, linewidth=1.9)
        line = ax.axvline(0, color=ink, linewidth=1.2)
        dots = ax.scatter([0]*len(keys), values[0], color=colors, s=42, edgecolors=bg, zorder=5)
        guides.append((line, dots, values))
    counter = fig.text(.975, .86, "", color=muted, ha="right", size=11, family="monospace")
    fig.text(.474, .86, "Contact on vs off", color=muted, ha="right", size=11)
    for n in range(len(rows)):
        counter.set_text(f"Frame {n:02d}   /   Half speed")
        for cursor, dots, values in guides:
            cursor.set_xdata([n, n])
            dots.set_offsets([(n, v) for v in values[n]])
        canvas.draw()
        output.write(canvas.buffer_rgba())


if __name__ == "__main__":
    draw([{k: float(v) for k, v in r.items()} for r in csv.DictReader(sys.stdin)], sys.stdout.buffer)
