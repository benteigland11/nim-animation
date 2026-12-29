"""Combine ordered audit shards into one row per contacting assembly pair."""
import argparse
import csv
from pathlib import Path


def frame(half):
    return f"{half / 2:g}"


def summarize(files, output, frames):
    # Keep recontacts distinct. An assembly touching at frame zero can separate
    # and strike something else in the same assembly later in the take.
    runs = {}
    previous = -1
    present = set()
    for path in files:
        with path.open() as source:
            for row in csv.reader(source, delimiter="\t"):
                half = int(row[0])
                if half != previous:
                    if half != previous + 1:
                        raise ValueError(f"Missing or out-of-order sample after {previous}")
                    previous = half
                    present.clear()
                if len(row) == 1:
                    continue
                _, a, b, left, right, x, y, z = row
                key = (int(a), int(b))
                if key in present:
                    raise ValueError(f"Repeated pair {key} in sample {half}")
                present.add(key)
                windows = runs.setdefault(key, [])
                if windows and windows[-1][1] == half - 1:
                    windows[-1][1] = half
                else:
                    windows.append([half, half, left, right, x, y, z])
    last = 2 * (frames - 1)
    if previous != last:
        raise ValueError(f"Expected last half frame {last}, received {previous}")
    summary = {}
    with output.open("w", newline="") as dest:
        writer = csv.writer(dest)
        writer.writerow(["contact", "group_a", "group_b", "first_frame", "last_frame",
                         "samples", "intervals", "first_piece_a", "first_piece_b",
                         "body_x_m", "body_y_m", "body_z_m", "frame_ranges"])
        for (a, b), windows in sorted(runs.items(), key=lambda item: item[1][0][0], reverse=True):
            lo, hi = windows[0][0], windows[-1][1]
            if lo and hi < last:
                kind = "transient"
            elif lo:
                kind = "ends touching"
            elif hi < last:
                kind = "starts touching"
            else:
                kind = "persistent" if len(windows) == 1 else "recontacts"
            summary[kind] = summary.get(kind, 0) + 1
            spans = " | ".join(f"{frame(i)}–{frame(j)}" for i, j, *_ in windows)
            writer.writerow([kind, a, b, frame(lo), frame(hi), sum(j-i+1 for i,j,*_ in windows),
                             len(windows), *windows[0][2:], spans])
    print(f"{last+1} samples, {len(runs)} contacting assembly pairs")
    for label, count in sorted(summary.items()):
        print(label, count)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("inputs", type=Path, nargs="+")
    parser.add_argument("--frames", type=int, default=295)
    args = parser.parse_args()
    summarize(args.inputs, args.output, args.frames)
