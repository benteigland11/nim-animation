#!/usr/bin/env python3
"""Compare two folders of frames from tests/sculpt/gpu_film.nim, made on different machines.

  python3 tests/sculpt/gpu_film_same.py FOLDER FOLDER

Different cards round differently, so frames need not be equal, only as close as the
eye could ever tell: nearly every byte within two levels of 255, and the same brightness.
"""
import sys
from pathlib import Path


def pixels(path):
    data = path.read_bytes()
    return data[data.index(b"255\n") + 4:]


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    a, b = map(Path, sys.argv[1:])
    frames = sorted(p.relative_to(a) for p in a.rglob("*.ppm"))
    if not frames or any(not (b / f).exists() for f in frames):
        sys.exit("The folders do not hold the same frames")
    bad = 0
    for f in frames:
        x, y = pixels(a / f), pixels(b / f)
        gaps = [abs(p - q) for p, q in zip(x, y)]
        near = sum(g <= 2 for g in gaps) / len(gaps)
        light = sum(x) / max(1, sum(y))
        ok = len(x) == len(y) and near > 0.95 and abs(light - 1) < 0.005
        bad += not ok
        print(f"{'ok ' if ok else 'BAD'} {f}  within 2 levels {near:.2%}  brightness {light:.4f}  worst {max(gaps)}")
    sys.exit(bool(bad))


if __name__ == "__main__":
    main()
