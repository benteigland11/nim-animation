"""Offline ceramic wrap calibration. Prints a candidate for review, never edits source."""
import argparse
import struct
import subprocess

import numpy as np
from scipy.optimize import least_squares
from scipy.spatial.transform import Rotation


def sample(probe, angles):
    probe.stdin.write((" ".join(map(str, angles)) + "\n").encode())
    probe.stdin.flush()
    count, = struct.unpack("i", probe.stdout.read(4))
    raw = probe.stdout.read(count * 12)
    return np.frombuffer(raw, np.float32).reshape(count, 3).astype(float)


def fit(probe, scale, radius):
    # Angles (degrees), wrist relative to vessel (mm), pitch and roll (radians).
    seed = np.array([54, -22, -20, 50, 22, 14, 34, 23, 20, 30, 25,
                     11, 25, 16, 3, 22, 12, 60, 7, -86, 0.03, -0.08])
    weights = np.r_[[.042] * 17, .18, .12, .18, 7, 7]

    def errors(x, report=False):
        points = sample(probe, x[:17])
        tilt = Rotation.from_euler("XZ", x[20:]).as_matrix()
        world = points @ tilt.T * scale + x[17:20]
        tips, skin = world[:21], world[21:]
        u, y, v = skin.T
        # The outer wall in world/props.nim, relative to the grip centre.
        wall = np.interp(y, [-55, -41, -3, 40], [36, 43, 44, 42]) + (radius - 44)
        clearance = np.hypot(u, v) - wall
        gaps = []
        for i in (4, 8, 12, 16, 20):
            pad = tips[i] * .68 + tips[i - 1] * .32
            near = np.sum((skin - pad) ** 2, axis=1) < 16 ** 2
            gaps.append(clearance[near].min())
        if report:
            print("Pad gaps (mm)", np.round(gaps, 3))
            print("Minimum wall and desk gaps (mm)", clearance.min(), y.min() + 55)
        # Maintain opposition, penalize penetration at every vertex and prefer
        # solutions near the relaxed seed when several configurations work.
        return np.r_[np.minimum(clearance - .14, 0) * .55, np.minimum(y + 53, 0),
                     np.array(gaps) * 3, (x - seed) * weights,
                     (tips[4] - [-8, 20, -48]) * .25,
                     (tips[12] - [-8, 0, 51]) * .18,
                     (tips[8] - [-4, 23, 51]) * .12, np.maximum(y - 42, 0) * .07]

    lower = [22, -30, -25, 0, 0] + [-10, 0, 0] * 4 + [50, -9, -102, -.4, -.55]
    upper = [55, 18, 35, 65, 65] + [48, 66, 50] * 4 + [82, 25, -61, .36, .55]
    result = least_squares(errors, seed, bounds=(lower, upper), diff_step=.002, max_nfev=45)
    print(result.message)
    x = result.x
    errors(x, report=True)
    print("wrapClosed:BarrelAngles=[" + ", ".join(f"{a:.2f}" for a in x[:17]) + "]")
    print("Wrist (m)", x[17:20] / 1000, "tilt (rad)", x[20:])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("probe", help="compiled wrap_probe executable")
    parser.add_argument("--scale", type=float, default=1.025)
    parser.add_argument("--radius", type=float, default=44, help="belly radius in mm")
    args = parser.parse_args()
    with subprocess.Popen([args.probe], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as child:
        fit(child, args.scale, args.radius)
