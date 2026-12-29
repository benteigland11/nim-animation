"""Write synchronized 1400 x 304 RGBA chart frames from drape --trace to stdout."""
import csv
import sys
from matplotlib.backends.backend_agg import FigureCanvasAgg
from matplotlib.figure import Figure

def plot(rows, output):
    points = {}
    for row in rows:
        name = row["region"]
        track = points.setdefault(name, [])
        if int(row["frame"]) != len(track):
            raise ValueError("Expected contiguous frames starting at zero")
        body, cloth = float(row["body_x_mm"]), float(row["cloth_x_mm"])
        track.append((body, cloth, cloth - body))

    bg, ink, muted = "#101923", "#f0f5fa", "#a7b7c9"
    colors = ["#6ce4ee", "#ffc074", "#ee91c0"]
    fig = Figure(figsize=(14, 3.04), dpi=100, facecolor=bg)
    canvas = FigureCanvasAgg(fig)
    fig.text(.024, .86, "Lateral position  /  mm", color=ink, size=14, weight="bold")
    for x, label, color in zip([.33,.45,.57], ["Body", "Coat", "Coat − body"], colors):
        fig.text(x, .86, "━━  " + label, color=color, size=12, weight="bold")
    counter = fig.text(.976, .86, "", color=ink, size=13, ha="right", family="monospace")
    guides = []
    count = len(points["chest"])
    for i, name in enumerate(["chest", "back", "waist", "hem"]):
        track = points[name]
        if len(track) != count:
            raise ValueError("Unequal track lengths")
        ax = fig.add_axes([.052+.24*i, .16, .205, .47], facecolor=bg)
        ax.set_title(name.capitalize(), loc="left", fontsize=12, color=ink, weight="bold", pad=9)
        ax.set_xlim(0, count-1)
        ax.set_ylim(-100, 100)
        ax.set_xticks([0,24,48,72], ["0","1 s","2 s","3 s"])
        ax.set_yticks([-80,-40,0,40,80])
        ax.tick_params(colors=muted, length=0, pad=6, labelsize=9)
        ax.grid(color="#2b3948", linewidth=.8)
        ax.axhline(0, color="#607389", linewidth=.8)
        ax.spines[:].set_visible(False)
        for col, color in zip(zip(*track), colors):
            ax.plot(col, color=color, linewidth=1.7)
        cursor = ax.axvline(0, color=ink, linewidth=.85)
        dots = ax.scatter([0]*3, track[0], color=colors, s=32, edgecolors=bg, zorder=5)
        guides.append((cursor, dots, track))
    for n in range(count):
        counter.set_text(f"Frame {n:02d}   {n/24:.2f} s")
        for cursor, dots, track in guides:
            cursor.set_xdata([n,n])
            dots.set_offsets([(n,v) for v in track[n]])
        canvas.draw()
        output.write(canvas.buffer_rgba())

if __name__ == "__main__":
    plot(csv.DictReader(sys.stdin), sys.stdout.buffer)
