"""Synchronized review strips for signed joint torques and sleeve travel."""
import sys
from pathlib import Path
import numpy as np
from matplotlib.backends.backend_agg import FigureCanvasAgg
from matplotlib.figure import Figure

BG, INK, SOFT = "#101923", "#f2f5f9", "#aec3d6"
COLORS = ["#6ee3e3", "#ffbe69", "#ea92c6", "#a09bff", "#c6e987"]


def chart(width, height):
    fig = Figure(figsize=(width/100, height/100), dpi=100, facecolor=BG)
    return fig, FigureCanvasAgg(fig)


def axes(fig, box):
    ax = fig.add_axes(box, facecolor=BG)
    ax.grid(color="#2b4050", linewidth=.8)
    ax.spines[:].set_visible(False)
    ax.tick_params(colors=SOFT, length=0, labelsize=9, pad=5)
    return ax


def motor_frames(folder):
    table = np.loadtxt(folder / "joints.csv", skiprows=1, delimiter=",")
    times, joints = np.indices((1061, 21))
    if not (np.array_equal(table[:, 0], times.ravel()*100) and
            np.array_equal(table[:, 1], joints.ravel())):
        raise ValueError("Expected 21 axes at every 480 Hz step")
    moments = table[:, -1].reshape(1061, 21) * 1000
    fig, canvas = chart(1200, 318)
    fig.text(.029, .878, "Contact torque   /   mN·m", color=INK, weight="bold", size=15)
    counter = fig.text(.974, .878, "", color=SOFT, ha="right", family="monospace", size=12)
    for j, title in enumerate(["Base", "Middle", "Tip", "Spread", "Opposition"]):
        fig.text(.32+.088*j, .88, title, color=COLORS[j], size=11, weight="bold")
    views = []
    for i, finger in enumerate(["Thumb", "Index", "Middle", "Ring", "Little"]):
        x = .042+.196*i
        ax = axes(fig, [x, .126, .155, .528])
        ax.set_title(finger, loc="left", color=INK, weight="bold", size=12, pad=10)
        ids = [3*i, 3*i+1, 3*i+2, 15+i] + ([20] if i==0 else [])
        limit = [25, 15, 10, 10, 40][i]
        if np.max(np.abs(moments[:, ids])) > limit:
            raise ValueError(f"{finger} torque exceeds graph range")
        ax.set_ylim(-limit, limit)
        ax.set_yticks([-limit, 0, limit])
        ax.set_xlim(0, 53)
        ax.set_xticks([0, 24, 48], ["0", "1 s", "2 s"])
        ax.axhline(0, color="#526373", linewidth=.8)
        for j, k in enumerate(ids):
            ax.plot(np.arange(len(moments))/20, moments[:, k], color=COLORS[j], linewidth=1.25)
        line = ax.axvline(0, color=INK, linewidth=.95)
        dots = ax.scatter([0]*len(ids), moments[0, ids], color=COLORS[:len(ids)], s=23,
                          edgecolors=BG, zorder=5)
        views.append((line, dots, ids))
    for n in range(54):
        counter.set_text(f"Frame {n:02d}   /   Half speed")
        for line, dots, ids in views:
            line.set_xdata([n,n])
            dots.set_offsets([(n, v) for v in moments[20*n, ids]])
        canvas.draw()
        yield canvas.buffer_rgba()


def material_frames(folder):
    # Unwrap the entire reaching sleeve. Keep one cell per solver vertex.
    sheets = []
    for file in ["flat", "fold"]:
        rows = np.loadtxt(folder / (file+".csv"), delimiter=",", skiprows=1)
        if not np.array_equal(rows[:, :4], np.indices((54,2,45,24)).reshape(4,-1).T):
            raise ValueError("Unexpected material grid")
        sheets.append(rows[:,4].reshape(54,2,45,24)[:,0])
    fig, canvas = chart(900, 278)
    images = []
    for i, (field, name) in enumerate(zip(sheets, ["No retained length", "Length retained at bend"])):
        left = .046+i*.5
        fig.text(left, .85, name, color=INK, size=14, weight="bold")
        ax = axes(fig, [left,.285,.41,.47])
        ax.grid(False)
        ax.set_yticks([])
        ax.set_xticks([0, 24, 44], ["Cap", "Elbow", "Cuff"])
        images.append(ax.imshow(field[0].T, aspect="auto", vmin=0, vmax=10,
                                cmap="magma", interpolation="nearest"))
    fig.text(.047,.065,"Cloth travel from arm   /   mm",color=SOFT,size=11)
    bar=fig.colorbar(images[0], cax=fig.add_axes([.357,.082,.29,.046]),orientation="horizontal")
    bar.ax.tick_params(colors=SOFT,labelsize=9,length=0,pad=4)
    bar.outline.set_visible(False)
    counter=fig.text(.969,.063,"",ha="right",family="monospace",color=SOFT,size=11)
    for n in range(54):
        counter.set_text(f"Frame {n:02d}   /   Half speed")
        for img,field in zip(images,sheets):
            img.set_data(field[n].T)
        canvas.draw()
        yield canvas.buffer_rgba()


if __name__ == "__main__":
    frames = {"joints":motor_frames, "cloth":material_frames}[sys.argv[1]]
    for frame in frames(Path(sys.argv[2])):
        sys.stdout.buffer.write(frame)
