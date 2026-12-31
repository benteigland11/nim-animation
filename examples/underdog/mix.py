"""Underdog effects dub. Usage: mix.py CUES.json ACTION_STEMS MIX.wav
Cue positions come from the locked edit. Rates are playback ratios and spot
levels refer to peak 20 ms RMS before the stereo pan and final mastering.
"""

from pathlib import Path
from functools import lru_cache
import json
import sys

import numpy as np
import pyloudnorm as pyln
import soundfile as sf
from scipy import signal

here = Path(__file__).resolve().parent
dept = here.parents[1] / "departments/sound-design"
sys.path.insert(0, str(dept))
from dsp import master_sfx
from scipy.ndimage import minimum_filter1d
from validate import audit_sfx

cues, stems, output = map(Path, sys.argv[1:])
cue = json.loads(cues.read_text())
beats = json.loads((stems / "beats.json").read_text())
mark = beats["marks"]
rate = 48000
# The balance. Machines first: how they move, how they change, then what drives them.
MOVES, JOINTS, CHANGES, ENGINES = 1.55, 2.7, 2.1, 1.5
# Every line and every grunt is this loud, in LUFS while it is being said, whoever says it and
# whatever is going on. It is level with the transformations. UNDER is what is left of the
# fight beneath it.
VOICES, UNDER = -6.0, 0.50
# The transformations are the payoff, and the loudest thing in the film. How loud each one is
# in LUFS, whatever it is made of, what is left of everything else while it happens, and how
# far the rest of the film stays under them.
PAYOFF, ASIDE, FIGHT = -5.2, 0.42, 0.80
size = cue["frames"] * rate // cue["fps"]
if len(beats["blows"]) != 5 or len(beats["changes"]) != 4 or "trip" not in mark:
    raise ValueError("Expected the Underdog film cues and matching action stems")
time = np.arange(size) / rate
frames = np.arange(cue["frames"]) / cue["fps"]
rng = np.random.default_rng(482)
spots = []
library = {
    p.stem: p
    for p in (dept / "foley_lib").glob("*/*.wav")
    if p.stem
    in (
        "woods_rain_bed",
        "commuter_rail_bed",
        "chain_drive_rev",
        "heavy_door_slam_1",
        "heavy_door_slam_2",
        "heavy_lock_impact",
        "gravel_step_crisp",
        "metal_drop_bolt",
        "cloth_brush_soft",
        "cloth_rustle_swish",
        "thunder_rumble_bed",
        "espresso_steam_bed",
        "pneumatic_burst_1",
        "pneumatic_burst_2",
        "pneumatic_burst_3",
        "hydraulic_clunk_1",
        "hydraulic_clunk_2",
        "campfire_crackle_bed",
        "console_switch_click",
        "cup_clink_soft",
        "metal_clang_1",
        "metal_clang_2",
        "metal_clang_3",
        "metal_clang_4",
        "latch_slam_tight",
        "deep_hull_gong",
        "hull_warning_alarm",
    )
}
library.update({p.stem: p for p in (here / "foley").glob("*.wav")})
library.update({p.stem: p for p in (here / "foley").glob("*.flac")})


def screen(t):
    return np.interp(t, cue["source_s"], frames)


def pan(who, t):
    return np.interp(t, frames, cue["bodies"][who]["pan"])


def band(x, lo, hi):
    return signal.sosfilt(signal.butter(2, [lo, hi], "band", fs=rate, output="sos"), x, axis=0)


def stem(name):
    x = np.fromfile(stems / (name + ".f32"), np.float32).reshape(-1, 2).astype(float)
    assert x.shape == (size, 2) and np.isfinite(x).all(), name
    return x


def ride(*points):
    t, g = zip(*points)
    assert np.all(np.diff(t) > 0), points
    return np.interp(time, t, g)[:, None]


@lru_cache(None)
def source(name):
    x, sr = sf.read(library[name], always_2d=True)
    assert sr == rate
    return x


def place(bus, t, x, gain, pos, attack, tail):
    n = len(x)
    k = int(round(t * rate))
    a, b = max(0, -k), min(n, size - k)
    if a >= b:
        return
    i = np.arange(n)
    env = np.minimum(1, np.minimum(i / (rate * attack), (n - 1 - i) / (rate * tail)))
    x = x * np.sin(env * np.pi / 2) ** 2
    rms = np.max(np.mean(np.pad(x, (0, -n % 960)).reshape(-1, 960) ** 2, axis=1)) ** 0.5
    assert rms > 1e-8
    p = np.clip(np.interp(i, np.linspace(0, n - 1, np.size(pos)), np.atleast_1d(pos)), -0.94, 0.94)
    lr = np.sqrt(np.column_stack((1 - p, 1 + p)))
    bus[k + a : k + b] += lr[a:b] * (x[a:b] * gain / rms)[:, None]


def play(bus, t, name, gain, pos, speed, span, lo=75, hi=8500, start=0.0, attack=0.002, tail=0.04):
    """Variable drive with an anti-alias filter before pitching up."""
    x = source(name).mean(1)
    if np.max(speed) > 1:
        x = signal.sosfilt(signal.butter(5, 19000 / np.max(speed), fs=rate, output="sos"), x)
    u = np.linspace(0, 1, round(span * rate))
    idx = start * rate + np.cumsum(np.interp(u, np.linspace(0, 1, np.size(speed)), np.atleast_1d(speed)))
    idx = idx[idx < len(x) - 1]
    if not len(idx):
        raise ValueError((t, name, start))
    y = band(np.interp(idx, np.arange(len(x)), x), lo, hi)
    place(bus, t, y, gain, pos, attack, tail)
    spots.append((round(float(t), 4), name))


def air(bus, t, span, gain, pos, high=2500):
    # Pressure peak at the lens, followed by a receding wash of air.
    for sample, ratio, low, level in [("woods_rain_bed", 0.61, 150, 0.55), ("commuter_rail_bed", 0.43, 44, 1)]:
        play(
            bus,
            t - span * 0.64,
            sample,
            gain * level,
            pos,
            (ratio * 1.48, ratio, 0.24),
            span,
            low,
            high if low > 100 else 520,
            rng.uniform(0.1, 1),
            span * 0.68,
            span * 0.38,
        )


def lifted(x, ref, most=2.4, power=0.34):
    """Bring small moves up toward the big ones. Silence stays silent."""
    env = np.maximum(0, signal.oaconvolve(np.mean(x**2, axis=1), np.hanning(3361) / 1680, mode="same")) ** 0.5
    gain = np.clip((ref / np.maximum(env, 1e-7)) ** power, 0.7, most) * np.clip(env / (0.06 * ref), 0, 1)
    return x * gain[:, None]


# Engines have a bus of their own, so the machines can be heard moving over them.
world, motion, change, hits, debris, engine = [np.zeros((size, 2)) for _ in range(6)]
slam, miss, mount, roll, knee = beats["blows"]
wheels = beats["changes"][1][1]


def landings(who, after, before=1e9, on=("ground",)):
    """Road hits, hardest first, that the picture still has time to show."""
    last = cue["source_s"][-1]
    rows = [
        c
        for c in cue["contacts"]
        if c["kind"] in on and c["a"].startswith(who) and after < c["t"] < min(before, last)
    ]
    return sorted(rows, key=lambda c: -c["energy"])


# The throw ends at its hardest hit on the road. A later one is it coming off its roof.
thrown = landings("gt.", cue["marks"]["over"], cue["marks"]["trip"])
roll = screen(thrown[0]["t"])
flop = next((screen(c["t"]) for c in thrown if roll + 0.5 < screen(c["t"]) < wheels), wheels - 0.18)
# It is on its wheels twice: off the roll and at his leg, and when it leaves.
rows = np.array(cue["tyres"])
drives = np.split(rows, np.flatnonzero(np.diff(rows[:, 0]) > 0.1) + 1)
assert len(drives) == 2, len(drives)
# It gets back on the throttle where the wheels turn slowest.
launch = screen(min(drives[0], key=lambda row: (row[2] if row[0] > drives[0][0, 0] + 0.1 else 99))[0])
left = mark["left"]
end = size / rate
truck, gt = stem("truckMotion"), stem("gtMotion")
joints = lifted(2.56 * truck, 0.05) + lifted(1.51 * gt, 0.05)
# The part of a servo and a sliding plate that cuts through an engine.
joints += 0.7 * band(joints, 750, 5200)
v8, diesel = stem("v8"), stem("diesel")
tyres = stem("engines") - v8 - 0.5 * diesel
engine += band(diesel, 43, 1550) * ride(
    (0, 0.54),
    (1, 0.48),
    (2.8, 0.21),
    (6, 0.29),
    (14, 0.32),
    (mark["trip"], 0.28),
    (mark["clear"] + 0.7, 0.04),
    (mark["still"], 0),
)
intake = band(v8, 63, 4400) + 0.45 * band(v8, 76, 270)
# Leaving, we are behind it: exhaust, all rasp.
intake += 1.6 * band(v8, 500, 5200) * ride((left - 0.4, 0), (left, 1))
engine += intake * ride(
    (0, 0.026),
    (0.73, 0.037),
    (0.89, 0.026),
    (1.6, 0.075),
    (2.58, 0.24),
    (2.86, 0.12),
    (mark["fold"], 0.10),
    (wheels - 0.12, 0.22),
    (mark["trip"] - 0.18, 0.27),
    (mark["trip"] + 0.15, 0.06),
    (left - 0.35, 0.06),
    (left - 0.05, 0.34),  # It has the last word.
    (left + 1.6, 0.40),
    (left + 3.0, 0.42),
    (end, 0.36),
)
engine += 0.17 * band(tyres, 290, 6700)
# The unbroken outside world is most audible when the truck goes quiet.
street = source("avenue")
if len(street) < size:
    # The recording is shorter than the film. Go round again from its middle, over two seconds.
    lap, over = street[len(street) // 3 :], 2 * rate
    fade = np.sin(np.linspace(0, np.pi / 2, over))[:, None]
    joined = street[-over:] * fade[::-1] + lap[:over] * fade
    street = np.concatenate([street[:-over], joined, lap[over:]])[:size]
assert len(street) >= size, "The street runs out before the film does"
street = band(street[:size], 64, 7900)
world[: len(street)] += (
    street
    * ride(
        (0, 1.14),
        (1.21, 0.65),
        (2.4, 0.37),
        (7.7, 0.46),
        (8.22, 0.85),
        (9, 0.38),
        (roll - 1.03, 0.42),
        (roll - 0.33, 0.8),
        (roll + 0.67, 0.39),
        (mark["still"], 0.62),
        (mark["still"] + 1, 2.6),
        (mark["leave"] - 0.1, 4.2),
        (left, 1.3),
        (left + 3, 1.1),
        (end, 1.8),
    )[: len(street)]
)
# Nearby traffic crosses the lens at the head and continues past the wreck.
for t, span, gain, path in [
    (0.38, 1.51, 0.037, (-0.9, -0.33)),
    (1.54, 1.21, 0.009, (0.78, 0.46)),
    (2.64, 0.57, 0.058, (0.57, -0.51)),
    (5.01, 0.93, 0.019, (-0.48, -0.86)),
    (9.44, 1.12, 0.021, (0.32, 0.83)),
    (14.18, 0.94, 0.012, (-0.8, -0.43)),
    (mark["still"] + 0.28, 1.84, 0.011, (0.17, 0.87)),
]:
    air(world, t, span, gain, path, 3300)
    play(
        world,
        t - 0.55 * span,
        "chain_drive_rev",
        gain * 0.52,
        path,
        (0.59, 0.53, 0.42, 0.32),
        span,
        95,
        970,
        0.42,
        span * 0.56,
        span * 0.46,
    )


# Long-form motor gestures ride over continuous Nim grain playback. Trim the
# source region to the powered part of each sweep, not the trailing silence.
travels = [(0.20, 0.86), (1.06, 1.83), (2.16, 3.08), (3.72, 4.52), (5.17, 6.02)]


def swipe(bus, start, stop, path, level, voice):
    a, b = travels[voice % len(travels)]
    span = stop - start
    speed = min(2.3, (b - a) / span)
    # Teeth accelerate, then brake against the far end of the guide.
    play(
        bus,
        start,
        "blade",
        level,
        path,
        np.array([0.62, 1.28, 1.17, 0.48]) * speed,
        span,
        112,
        9600,
        a,
        0.022,
        0.055,
    )


def ram(start, stop, level, side, index):
    length = stop - start
    play(
        motion,
        start,
        "giant",
        level,
        side,
        (0.74, 1.64, 1.2, 0.81),
        length,
        45,
        4600,
        [1.13, 5.09, 0.59, 1.32][index % 4],
        0.04,
        0.13,
    )
    swipe(motion, start + 0.04, stop + 0.032, side, level * 0.61, index)


def snap(bus, t, p, gain, pitch, index):
    # An integral part of the new rack slides into its seat, then rebounds with steel bite.
    play(bus, t - 0.016, "blade", gain, p, pitch, 0.22, 120, 7200, [1.477, 2.704, 4.103][index % 3], 0.004, 0.13)
    play(bus, t - 0.003, "latch_slam_tight", gain * 0.56, p, (pitch * 1.12, pitch * 0.92), 0.15, 520, 7600, 0.045, 0.002, 0.09)
    play(
        bus,
        t + 0.002,
        f"metal_clang_{(index % 4) + 1}",
        gain * 0.46,
        p,
        (pitch * 1.08, pitch * 0.90),
        0.22,
        780,
        8600,
        0.0,
        0.002,
        0.14,
    )
    play(
        bus,
        t + 0.016,
        "rotor",
        gain * 0.53,
        p,
        pitch * 1.14,
        0.19,
        235,
        9700,
        [0.69, 2.29, 3.49, 4.15][index % 4],
        0.003,
        0.125,
    )


def transform(n, a, b):
    duration = b - a
    opening = cue["changes"][n]["opening"]
    p = pan("gt", a + 0.26)
    q = pan("gt", b)
    # Follow both populations of moving panels. The little ones run in
    # counterpoint to the heavy body sections on the opposite side.
    ts, pins, mass = np.asarray(cue["busy"]).T
    ts = screen(ts)
    for i, (control, src, offset, level) in enumerate([(pins, "rotor", 0.09, 0.065), (mass, "flux", 2.62, 0.093)]):
        use = (ts >= a - 0.002) & (ts <= b + 0.002)
        track = np.zeros_like(change)
        direction = (-1) ** (n + i)
        path = (p - 0.41 * direction, q + 0.38 * direction)
        ratio = np.array([0.48, 1.58, 0.81, 1.26, 0.49]) * (1.53 / duration)
        play(
            track,
            a,
            src,
            level,
            path,
            ratio if opening else ratio[::-1],
            duration,
            90,
            9200,
            offset + 0.27 * n,
            0.014,
            0.062,
        )
        activity = np.interp(time, ts[use], control[use] / max(control[use]))
        change[:] += track * (0.19 + 0.98 * np.sqrt(activity))[:, None]

    # Release, spin out, change register. Folding draws down into the motor.
    if opening:
        curve = (0.68, 0.49, 1.2, 1.62) if n == 0 else (0.45, 0.92, 0.54, 1.75)
        play(
            change,
            a - 0.04,
            "flux",
            0.073,
            (p - 0.14, q + 0.1),
            curve,
            duration,
            123,
            6100,
            0.33 + 0.025 * n,
            0.018,
            0.14,
        )
    else:
        play(
            change,
            a,
            "flux",
            0.101,
            (p + 0.4, q - 0.2),
            (2.01, 1.25, 0.61, 0.37),
            duration,
            105,
            7100,
            4.23,
            0.02,
            0.09,
        )
    rows = [l for l in cue["latches"] if a <= screen(l["t"]) < b - 0.105]
    selected = []
    for row in sorted(rows, key=lambda l: -l["weight"]):
        if all(abs(row["t"] - l["t"]) > 0.205 for l in selected):
            selected.append(row)
    for j, l in enumerate(sorted(selected, key=lambda row: row["t"])):
        t = screen(l["t"])
        dest = l["pan"] + 0.26 * (-1) ** j
        start = max(a, t - np.clip(t - screen(l["from"]), 0.15, 0.45))
        swipe(change, start, t + 0.015, (p, dest), 0.058, n + j)
        snap(change, t, dest, 0.066, 1.03 / np.sqrt(l["size"]), n + j)
    print("extend" if opening else "fold", round(a, 3), round(b, 3), len(selected), "locks")
    play(
        change,
        a + 0.08,
        "giant",
        0.078,
        (q, p),
        (0.56, 1.53, 1.22, 0.51),
        duration - 0.11,
        61,
        1700,
        1.21 if n != 1 else 5.1,
        0.13,
        0.084,
    )
    play(change, b - 0.36, "flux", 0.087, (p, q), (0.83, 1.43, 0.66), 0.78, 80, 5900, 4.88, 0.09, 0.29)
    snap(change, b, q, 0.118, 0.68, n)
    play(change, b + 0.015, "crusher", 0.088, q, 1.4, 0.36, 45, 750, 0.252, 0.005, 0.28)


def payoff(n, a, b):
    """What makes a change feel big: it lets go, gears drive it faster and faster, it slams home."""
    opening = cue["changes"][n]["opening"]
    d = b - a
    p, q = pan("gt", a + 0.2), pan("gt", b)
    # Everything unlocks at once, and the air comes out.
    play(change, a - 0.03, "heavy_door_slam_1", 0.30, p, (0.74, 0.55), 0.42, 55, 5200, 0.0, 0.002, 0.2)
    play(change, a, "hydraulic_clunk_1", 0.14, -0.4 * p, (0.72, 0.6), 0.44, 50, 4200, 0.0, 0.003, 0.2)
    play(change, a + 0.03, "pneumatic_burst_2", 0.10, p, (0.82, 0.5), 0.36, 300, 8200, 0.0, 0.004, 0.2)
    # Heavy gear teeth, from side to side, closer and closer together until the lock.
    # Up in pitch as it rises, down as it folds.
    teeth = round(6.5 * d)
    names = ("hydraulic_clunk_1", "heavy_lock_impact", "heavy_door_slam_2", "hydraulic_clunk_2")
    for k in range(teeth):
        u = (k + 0.5) / teeth
        t = a + 0.12 + (d - 0.22) * (1 - (1 - u) ** 1.6)
        pitch = 0.58 + 0.50 * u if opening else 1.02 - 0.44 * u
        side = float(np.clip(p + (q - p) * u + 0.42 * (-1) ** k, -0.9, 0.9))
        play(change, t - 0.01, names[(k + n) % 4], 0.21 + 0.11 * u, side, (pitch, pitch * 0.85), 0.17, 85, 8200, 0.0, 0.001, 0.12)
    # The motor that turns them, felt low and heard high.
    sweep = np.array((0.55, 0.85, 1.25, 1.75) if opening else (1.75, 1.3, 0.85, 0.5))
    play(change, a + 0.02, "giant", 0.10, (p, q), 0.8 * sweep, d, 60, 3600, 1.21, 0.05, 0.08)
    play(change, a + 0.02, "flux", 0.075, (q, p), 1.15 * sweep, d, 450, 7800, 0.9, 0.05, 0.05)
    play(change, a + 0.05, "chain_drive_rev", 0.055, (p, q), sweep, d - 0.05, 140, 5200, 0.1, 0.04, 0.05)
    # Home. The whole weight of it stops together.
    play(change, b - 0.02, "heavy_door_slam_1", 0.52, q, (0.62, 0.48), 0.60, 45, 5600, 0.0, 0.001, 0.32)
    play(change, b - 0.012, "heavy_lock_impact", 0.36, q, (0.66, 0.58), 0.30, 200, 7600, 0.0, 0.001, 0.16)
    play(change, b - 0.01, "metal_clang_1", 0.13, -0.5 * q, (0.66, 0.56), 0.42, 420, 7800, 0.0, 0.002, 0.26)
    play(change, b, "crusher", 0.42, 0.2 * q, (0.9, 0.62), 0.42, 38, 420, 0.252, 0.002, 0.3)
    play(change, b + 0.07, "pneumatic_burst_3", 0.10, q, (0.9, 0.52), 0.40, 260, 8600, 0.0, 0.006, 0.26)


for n, (a, b) in enumerate(beats["changes"]):
    transform(n, a, b)
    payoff(n, a, b)

# Give the GT a powered run and a surge at takeoff. Its climb is still audible
# above the truck even when there are no contacts for a second or more.
ram(mark["slam"] - 1.49, mark["slam"] - 0.06, 0.091, (-0.32, 0.22), 0)
ram(mark["dive"] - 0.38, mark["pass"] + 0.13, 0.078, (0.48, -0.52), 1)
ram(mark["caught"] - 0.25, mark["over"] + 0.44, 0.099, (-0.29, 0.31), 3)
ram(knee - 0.42, knee + 0.03, 0.067, (0.57, -0.38), 2)
for j, l in enumerate(cue["loads"]):
    at = screen(l["start"])
    if l["who"] == "gt" and l["start"] == l["stop"] and mark["halt"] < at < mark["leap"]:
        side = l["pan"] + 0.15 * (-1) ** j
        swipe(motion, at - 0.20, at + 0.03, (side - 0.2, side), 0.036, j)
        snap(hits, at, side, 0.052, rng.uniform(0.49, 0.87), j)

# Airborne and moving. The sound switches from long servo runs to little
# corrections as the joint angles close up in preparation for landing.
for j, (a, b) in enumerate(
    [
        (mark["dive"] - 0.27, mark["dive"] + 0.32),
        (mark["leap"] - 0.19, mount - 0.035),
        (mark["over"] + 0.16, roll - 0.025),
    ]
):
    side = (pan("gt", a), pan("gt", b))
    swipe(motion, a, b, side, 0.073, j + 2)
    play(motion, a, "flux", 0.068, side, (1.52, 0.91, 0.56), b - a, 76, 5300, 4.14, 0.057, 0.19)
    air(motion, a + 0.48 * (b - a), b - a, 0.043, side, 3100)
    if j:
        play(motion, b - 0.45, "rotor", 0.062, side, (0.55, 1.48, 0.63), 0.44, 162, 6900, 0.35 + j, 0.068, 0.063)
play(
    motion, mark["leap"] - 0.15, "giant", 0.093, (0.37, -0.38), (1.4, 0.83, 0.65), 0.78, 52, 3400, 5.35, 0.04, 0.29
)
play(motion, mark["over"] + 0.18, "giant", 0.069, (-0.1, 0.35), (0.84, 1.43, 0.63), 1.06, 51, 2800, 1.22, 0.18, 0.4)
air(motion, mark["pass"], 0.58, 0.083, (0.73, -0.68), 4200)

# A short chirp when the GT brakes before opening. The wheels leave the
# road within the first few panels, well before the claws start scraping.
brake = beats["changes"][0][0]
tyre_bus = np.zeros_like(motion)
play(
    tyre_bus,
    brake,
    "skid",
    0.085,
    pan("gt", [brake, brake + 0.25]),
    (1.02, 0.92, 0.71),
    0.27,
    410,
    6700,
    1.17,
    0.017,
    0.088,
)

# Wheel landing and burnout. The 60 Hz, load-weighted tyre scrub controls
# loudness. Wheel speed changes the pitch while the engine stays independent.
rubber = np.zeros_like(motion)
for (ts, scrub, rim), loud in zip((run.T for run in drives), (1.0, 2.2)):
    ts = screen(ts)
    span = ts[-1] - ts[0]
    # A slide howls. A launch at the edge of grip slips far less, and still has to sing.
    grip = min(2.0, float(np.percentile(scrub, 20)))
    pressure = np.sqrt(np.clip((scrub - grip) / min(3.2, 2.2 * grip), 0.0, 1.0))
    pitch = np.clip(0.91 + 0.012 * (rim - 13) + 0.014 * (scrub - 3), 0.79, 1.10)
    rubber.fill(0)
    play(rubber, ts[0], "skid", 0.108, pan("gt", ts), pitch, span, 300, 7600, 0.47, 0.008, 0.04)
    # A little compliance across slip samples keeps the two squeals connected.
    envelope = np.interp(time, ts, pressure, left=0, right=0)
    envelope = signal.sosfilt(signal.butter(1, 11, fs=rate, output="sos"), envelope)
    tyre_bus += loud * rubber * envelope[:, None]
    # The touchdown spike drives a second, lower chirp from the loaded axle.
    touch = np.clip((scrub - 5.6) / 2.4, 0, 1)
    kick = signal.sosfilt(signal.butter(1, 6, fs=rate, output="sos"), np.interp(time, ts, touch, left=0, right=0))
    rubber.fill(0)
    play(rubber, ts[0], "skid", 0.13, pan("gt", ts) + 0.16, pitch * 0.81, span, 320, 5800, 1.46, 0.007, 0.05)
    tyre_bus += loud * rubber * kick[:, None]
# Leaving: it backs off, its nose whips past us, and it hooks up and goes.
hook = left + 1.6
air(motion, left + 1.1, 0.7, 0.055, (-0.2, 0.3), 3900)
play(motion, hook, "chain_drive_rev", 0.058, (pan("gt", hook), pan("gt", hook + 0.4)), (1.30, 1.58, 1.24), 0.40, 190, 4900, 0.50, 0.008, 0.14)
snap(hits, left + 0.02, pan("gt", left), 0.09, 0.52, 4)

# Claws cutting into asphalt.
for j, (a, b) in enumerate(
    [
        (mark["halt"] - 0.94, mark["halt"] - 0.04),
        (mark["dive"] + 0.13, mark["round"] - 0.11),
        (mark["clear"] + 0.49, mark["still"] - 0.1),
    ]
):
    path = (pan("gt", a), pan("gt", b))
    play(
        debris,
        a,
        "crumple",
        0.036 if j != 1 else 0.082,
        path,
        (1.14, 0.85, 0.56),
        b - a,
        148,
        7000,
        4.01,
        0.061,
        0.24,
    )
    play(debris, a, "rotor", 0.038, path, (1.26, 0.77, 0.46), b - a, 480, 9800, 1.42, 0.036, 0.19)


def crash(t, p, level, pitch, j, duration=0.68):
    # Three independent time scales: hard steel clang, shell folding, tight low
    # punch. The metallic ring opens out across the canyon after contact.
    play(
        hits,
        t - 0.006,
        "crumple",
        level * 0.72,
        p,
        (pitch, pitch * 0.57),
        duration * 0.75,
        110,
        11000,
        [1.13, 2.33, 3.33, 2.62, 1.345][j % 5],
        0.003,
        duration * 0.4,
    )
    # Tight low punch (trimmed back so heavy steel clang leads every blow).
    play(hits, t, "crusher", level * 0.56, p * 0.55, pitch, duration * 0.76, 52, 2400, 0.253, 0.002, duration * 0.50)
    # Real hammered steel-on-steel armor clang + offset secondary plate + hull ring.
    c1 = f"metal_clang_{(j % 4) + 1}"
    c2 = f"metal_clang_{((j + 2) % 4) + 1}"
    clang_span = min(0.54, duration * 0.88)
    play(hits, t - 0.002, c1, level * 1.02, p, (pitch * 1.08, pitch * 0.88), clang_span, 520, 8800, 0.0, 0.0015, clang_span * 0.68)
    play(
        hits,
        t + 0.014,
        c2,
        level * 0.72,
        (p, float(np.clip(p + 0.28 * (-1) ** j, -0.94, 0.94))),
        (pitch * 1.24, pitch * 0.96),
        clang_span,
        820,
        9400,
        0.0,
        0.002,
        clang_span * 0.70,
    )
    gong_span = min(0.76, duration * 1.12)
    play(
        hits,
        t + 0.005,
        "deep_hull_gong",
        level * 0.66,
        (p, float(np.clip(p - 0.24 * (-1) ** j, -0.94, 0.94))),
        (pitch * 1.18, pitch * 0.94),
        gong_span,
        380,
        5400,
        0.04,
        0.004,
        gong_span * 0.72,
    )
    play(hits, t + 0.003, "latch_slam_tight", level * 0.58, p, (pitch * 1.15, pitch * 0.90), 0.16, 620, 8200, 0.045, 0.0015, 0.09)
    play(
        debris,
        t + 0.022,
        "metal_drop_bolt",
        level * 0.44,
        (p, float(np.clip(p - 0.32 * (-1) ** j, -0.94, 0.94))),
        (pitch * 1.12, pitch * 0.86),
        min(0.42, duration * 0.75),
        950,
        9600,
        0.01,
        0.002,
        0.24,
    )
    # Let the strained shell ring through a series of descending metallic sidebands.
    # The excitation is the actual crunch, so each fracture has a different bite.
    span = min(0.46, duration * 0.90)
    u = np.arange(round(rate * span)) / rate
    src = source("crumple").mean(1)
    read = (1.76 + 0.14 * (j % 4)) * pitch
    idx = rate * ([1.127, 2.34, 3.36, 2.628][j % 4] + 0.074 * read * (1 - np.exp(-u / 0.074)) + 0.23 * u)
    split = np.interp(idx, np.arange(len(src)), src)
    strain = np.zeros_like(u)
    for mode, amp in [(327, 0.68), (740, 0.85), (1182, 0.94), (1850, 0.84), (3215, 0.66)]:
        hz = mode * pitch * rng.uniform(0.94, 1.09)
        r = np.exp(-np.pi * hz / (24 * rate))
        strain += amp * signal.lfilter([1 - r, 0, r - 1], [1, -2 * r * np.cos(2 * np.pi * hz / rate), r * r], split)
    place(hits, t + 0.005, strain, level * 0.64, (p, p + 0.21 * (-1) ** j), 0.003, span * 0.84)
    play(
        hits,
        t + 0.008,
        "rotor",
        level * 0.42,
        p,
        (1.73, 0.95, 0.41),
        span * 0.66,
        310,
        9600,
        [0.7, 1.78, 2.3, 2.92, 3.47][j % 5],
        0.002,
        span * 0.58,
    )
    play(
        hits,
        t + 0.022,
        "flux",
        level * 0.50,
        (p, p + 0.34 * (-1) ** j),
        (pitch * 1.4, pitch * 0.63),
        duration,
        180,
        7200,
        [1.65, 3.83, 4.24][j % 3],
        0.004,
        duration * 0.8,
    )
    play(
        debris,
        t + 0.041,
        "crumple",
        level * 0.34,
        (p, p - 0.49 * (-1) ** j),
        (0.88, pitch, 0.52),
        duration,
        450,
        10500,
        4.04 + 0.14 * (j % 4),
        0.015,
        duration * 0.62,
    )


def asphalt_crater(t, p, level, j, tail_span=0.90):
    """Concrete/asphalt slab fracture at impact plus wide stereo rubble scatter."""
    # Initial concrete/asphalt crack locked to impact position (tight, not boomy).
    play(hits, t + 0.002, "heavy_lock_impact", level * 0.48, p, (0.82, 0.48), 0.24, 220, 6400, 0.0, 0.002, 0.14)
    play(hits, t + 0.006, "heavy_door_slam_1", level * 0.34, p * 0.85, (0.78, 0.52), 0.36, 130, 3400, 0.0, 0.003, 0.22)
    # Opposing stereo grit washes fanning out to p +/- 0.45.
    spray_span = min(0.76, tail_span * 0.72)
    play(
        debris,
        t + 0.042,
        "cloth_brush_soft",
        level * 0.22,
        (p, float(np.clip(p - 0.45, -0.94, 0.94))),
        (0.48, 0.34),
        spray_span,
        580,
        7200,
        0.02,
        0.022,
        spray_span * 0.62,
    )
    play(
        debris,
        t + 0.056,
        "cloth_rustle_swish",
        level * 0.18,
        (p, float(np.clip(p + 0.45, -0.94, 0.94))),
        (0.60, 0.38),
        spray_span,
        760,
        7600,
        0.01,
        0.026,
        spray_span * 0.65,
    )
    # Cascading discrete gravel and asphalt chunks over 0.45-1.10 s.
    atoms = ("gravel_step_crisp", "metal_drop_bolt", "heavy_door_slam_2")
    for k in range(7):
        frac = (k + 0.4) / 7.0
        dt = 0.075 + (tail_span - 0.095) * (frac**1.35)
        side = (-1) ** (j + k)
        spread = 0.16 + 0.29 * frac
        dest = float(np.clip(p + side * spread, -0.94, 0.94))
        atom = atoms[(j + k) % len(atoms)]
        spd = 0.84 - 0.32 * frac + rng.uniform(-0.04, 0.04)
        g = level * (0.25 * (1.0 - 0.62 * frac))
        if atom == "metal_drop_bolt":
            play(debris, t + dt, atom, g * 0.92, (p + side * 0.12, dest), (spd, spd * 0.78), 0.34, 480, 5800, 0.01, 0.003, 0.20)
        elif atom == "heavy_door_slam_2":
            play(debris, t + dt, atom, g * 0.90, dest, (spd * 1.15, spd * 0.82), 0.14, 380, 5200, 0.0, 0.002, 0.08)
        else:
            play(debris, t + dt, atom, g, (p + side * 0.10, dest), (spd, spd * 0.75), 0.24, 460, 6200, 0.0, 0.003, 0.14)


def sub_thump(t, p, level, j):
    """Tight, fast 34-65 Hz tactile sub-kick coupled to real impact transients (felt, never boomy)."""
    center = p * 0.22
    play(hits, t, "crusher", level * 0.56, center, (0.68, 0.44, 0.34), 0.28, 34, 72, 0.253, 0.002, 0.19)
    play(
        hits,
        t + 0.010,
        "thunder_rumble_bed",
        level * 0.24,
        center,
        (0.62, 0.44),
        0.28,
        34,
        68,
        [0.25, 1.88, 0.29][j % 3],
        0.010,
        0.20,
    )
    # Short, bounded 62 -> 34 Hz pressure kick textured by the crusher transient.
    n = round(0.24 * rate)
    u = np.arange(n) / rate
    inst_hz = 34.0 + 28.0 * np.exp(-u / 0.055)
    phase = 2.0 * np.pi * np.cumsum(inst_hz) / rate
    raw = source("crusher").mean(1)
    c0 = round(0.253 * rate)
    crush_env = signal.sosfilt(signal.butter(1, 24, fs=rate, output="sos"), np.abs(raw[c0 : c0 + n]))
    crush_env /= max(float(np.max(crush_env)), 1e-6)
    body = band(np.sin(phase) * (0.35 + 0.65 * crush_env) * np.exp(-u / 0.072), 32, 78)
    place(hits, t, body, level * 0.34, center, 0.002, 0.14)


def window_rattle(t, sides, gain):
    """Subtle off-axis shopfront glass-in-frame shudder reacting to giant impacts."""
    for idx, (dt, side) in enumerate(sides):
        name = "metal_clang_1" if idx % 2 == 0 else "metal_clang_2"
        src = source(name).mean(1)
        span = 0.42
        u = np.linspace(0, 1, round(span * rate))
        spd = 1.36 - 0.18 * u
        q = np.cumsum(spd)
        q = q[q < len(src) - 1]
        y = band(np.interp(q, np.arange(len(src)), src), 950, 5600)
        tt = np.arange(len(y)) / rate
        flutter = (0.64 + 0.36 * np.sin(2.0 * np.pi * (28.0 + 3.5 * idx) * tt)) * np.exp(-tt / 0.19)
        place(world, t + dt, y * flutter, gain, side, 0.006, 0.22)
        play(world, t + dt + 0.010, "metal_drop_bolt", gain * 0.68, side, (1.30, 1.12), 0.32, 1400, 6200, 0.01, 0.005, 0.18)
        play(world, t + dt + 0.004, "cup_clink_soft", gain * 0.42, side, 1.50 - 0.08 * idx, 0.20, 1800, 6800, 0.0, 0.003, 0.13)


for j, (t, p, level, pitch) in enumerate(
    [
        (slam, pan("bw", slam), 0.192, 0.83),
        (miss, pan("bw", miss), 0.215, 0.69),
        (mount, 0, 0.181, 0.95),
        (roll, pan("gt", roll), 0.15, 1.11),
        (knee, -0.09, 0.258, 0.79),
    ]
):
    crash(t, p, level, pitch, j)

# Layer 1 & 2 on slam, miss, and knee blows.
asphalt_crater(slam, pan("bw", slam), 0.192, 0, tail_span=0.92)
asphalt_crater(miss, pan("bw", miss), 0.215, 1, tail_span=1.02)
asphalt_crater(roll, pan("gt", roll), 0.125, 3, tail_span=0.86)
sub_thump(slam, pan("bw", slam), 0.115, 0)
sub_thump(knee, -0.09, 0.135, 1)

# Layer 3a (Truck): heavy pneumatic air-brake / hydraulic pressure bleed as fists drag out of asphalt.
play(motion, slam + 0.16, "hydraulic_clunk_1", 0.056, pan("bw", slam + 0.16), (0.74, 0.58), 0.28, 90, 1450, 0.0, 0.004, 0.14)
play(
    motion,
    slam + 0.18,
    "pneumatic_burst_1",
    0.058,
    (pan("bw", slam + 0.18), pan("bw", slam + 0.56)),
    (1.06, 0.72),
    0.36,
    450,
    4800,
    0.0,
    0.008,
    0.18,
)
bleed_span = mark["halt"] - (slam + 0.22) - 0.06
play(
    motion,
    slam + 0.22,
    "espresso_steam_bed",
    0.046,
    (pan("bw", slam + 0.22), pan("bw", mark["halt"])),
    (0.94, 0.72, 0.52),
    bleed_span,
    450,
    4800,
    0.08,
    0.045,
    bleed_span * 0.64,
)

# Layer 4a (World): shopfront window rattle answering the opening slam.
window_rattle(slam + 0.08, [(0.0, -0.84), (0.032, 0.86)], 0.014)

# Arm passing the lens, then contact with one of the plates on the neck.
for j, (start, duration, _) in enumerate(cue["swings"]):
    t = screen(start + duration)
    if j < 2:
        air(motion, t - 0.063, 0.54, 0.055, (-0.36, 0.21))
    elif j <= 4:
        candidates = [c for c in cue["contacts"] if c["kind"] == "duel" and abs(c["t"] - start - duration) < 0.083]
        if candidates:
            t = screen(max(candidates, key=lambda c: c["energy"])["t"])
        side = 0.24 * (-1) ** j
        swipe(motion, t - 0.27, t + 0.006, (-side, side), 0.068, j)
        crash(t, side, [0.145, 0.165, 0.185][j - 2], [1.45, 1.25, 0.94][j - 2], j + 4, 0.396)
    elif j < 7:
        swipe(motion, t - 0.33, t, (0.48, -0.32), 0.05, j)

play(motion, mount + 0.13, "giant", 0.073, (0.11, -0.22), (0.76, 1.19, 0.81), 1.27, 56, 3800, 5.11, 0.13, 0.35)
# Layer 3b (Truck): grounded heavy asphalt brace-boot steps during ride, locked to bw.foot contacts.
foot_steps = []
for c in sorted(
    (
        c
        for c in cue["contacts"]
        if c["kind"] == "ground"
        and c["a"].startswith("bw.foot")
        and mount + 0.15 < screen(c["t"]) < mark["caught"] - 0.15
        and c["energy"] >= 18000
    ),
    key=lambda x: -x["energy"],
):
    t_step = screen(c["t"])
    if all(abs(t_step - s[0]) > 0.38 for s in foot_steps):
        foot_steps.append((t_step, c["pan"], c["energy"]))
for j, (t_step, p_step, energy) in enumerate(sorted(foot_steps)):
    wt = float(np.clip(np.sqrt(energy / 55000.0), 0.65, 1.15))
    play(motion, t_step, "heavy_door_slam_1", 0.042 * wt, p_step, (0.72, 0.52), 0.28, 85, 1600, 0.0, 0.004, 0.16)
    play(motion, t_step + 0.003, f"metal_clang_{(j % 4) + 1}", 0.058 * wt, p_step, (0.88 - 0.04 * (j % 3), 0.72), 0.30, 620, 6400, 0.0, 0.002, 0.18)
    play(motion, t_step + 0.006, "latch_slam_tight", 0.048 * wt, p_step, (0.86, 0.68), 0.16, 500, 5800, 0.045, 0.002, 0.09)
    clunk = "hydraulic_clunk_1" if j % 2 == 0 else "hydraulic_clunk_2"
    play(motion, t_step + 0.014, clunk, 0.036 * wt, p_step, (0.82 - 0.05 * (j % 2), 0.60), 0.24, 140, 2200, 0.0, 0.004, 0.13)
    play(
        debris,
        t_step + 0.008,
        "gravel_step_crisp",
        0.034 * wt,
        (p_step, float(np.clip(p_step + 0.12 * (-1) ** j, -0.94, 0.94))),
        (0.72, 0.54),
        0.24,
        450,
        6200,
        0.0,
        0.003,
        0.14,
    )
last = -1
for j, g in enumerate(cue["grips"]):
    t = screen(g["t"])
    if mount + 0.22 < t < mark["caught"] and t - last > 0.21:
        snap(hits, t, g["pan"], 0.087, 0.75, j)
        last = t
crash(mark["caught"] + 0.05, -0.17, 0.16, 1.08, 9, 0.51)
play(
    motion,
    mark["caught"] + 0.21,
    "rotor",
    0.058,
    (-0.32, 0.42),
    (0.41, 0.67, 1.23),
    0.89,
    116,
    5800,
    1.41,
    0.08,
    0.24,
)
crash(flop, -0.24, 0.089, 1.32, 5, 0.34)
if "catch" in mark:
    # It takes the van by the roof. Both hands clang home, the roof goes in under them, the
    # van's tyres are dragged round squealing, and the shove that sends it off is a door slam.
    caught_van, let_go = mark["catch"], mark["letGo"]
    van_from, van_to = pan("gt", caught_van), pan("gt", let_go)
    for k, late in enumerate((0, 0.07)):
        crash(caught_van + late, float(np.clip(van_from + 0.2 * (-1) ** k, -0.9, 0.9)), 0.21 - 0.05 * k, 0.82 + 0.2 * k, 7 + k, 0.62)
    play(hits, caught_van + 0.05, "crumple", 0.17, (van_from, van_to), (0.92, 0.7, 0.44), 0.8, 90, 6800, 2.18, 0.02, 0.3)
    play(hits, caught_van + 0.10, "giant", 0.13, (van_from, van_to), (1.3, 0.7, 0.5), let_go - caught_van - 0.12, 55, 2600, 5.35, 0.05, 0.25)
    for k, pitch in enumerate((0.92, 0.74)):
        a = caught_van + 0.12 + 0.34 * k
        play(tyre_bus, a, "skid", 0.085, (van_from, van_to), (pitch, pitch * 1.12, pitch * 0.8), 0.42, 300, 6400, 0.47 + 0.99 * k, 0.03, 0.12)
    swipe(motion, caught_van + 0.18, let_go, (van_from, van_to), 0.07, 2)
    crash(let_go, van_to, 0.17, 0.9, 11, 0.5)
    play(hits, let_go - 0.01, "heavy_door_slam_1", 0.26, van_to, (0.7, 0.52), 0.45, 48, 4800, 0.0, 0.001, 0.25)
snap(hits, wheels, -0.13, 0.106, 0.52, 1)

# Layer 3d (GT): crisp exhaust overrun crackle & gear-shift bark across launch hookup.
bark1_t = launch
play(
    motion,
    bark1_t,
    "chain_drive_rev",
    0.052,
    (pan("gt", bark1_t), pan("gt", bark1_t + 0.34)),
    (1.34, 1.56, 1.18),
    0.34,
    190,
    4600,
    0.50,
    0.008,
    0.14,
)
shift_t = mark["trip"] - 0.68
play(motion, shift_t, "heavy_lock_impact", 0.048, pan("gt", shift_t), (1.42, 1.15), 0.11, 280, 4200, 0.0, 0.002, 0.06)
play(
    motion,
    shift_t + 0.01,
    "chain_drive_rev",
    0.064,
    (pan("gt", shift_t + 0.01), pan("gt", shift_t + 0.43)),
    (1.42, 1.78, 1.50),
    0.42,
    210,
    5200,
    0.86,
    0.008,
    0.13,
)
for k, (t_pop, atom, off, spd, gain_pop) in enumerate(
    [
        (wheels + 0.17, "campfire_crackle_bed", 0.56, 1.35, 0.046),
        (wheels + 0.29, "pneumatic_burst_2", 0.005, 1.48, 0.052),
        (shift_t - 0.08, "campfire_crackle_bed", 0.94, 1.44, 0.054),
        (shift_t - 0.01, "pneumatic_burst_3", 0.002, 1.62, 0.058),
        (shift_t + 0.08, "campfire_crackle_bed", 1.06, 1.28, 0.044),
    ]
):
    is_pop = atom.startswith("pneumatic")
    play(
        debris,
        t_pop,
        atom,
        gain_pop,
        pan("gt", t_pop),
        (spd, spd * 0.84),
        0.065 if is_pop else 0.11,
        240 if is_pop else 320,
        4200 if is_pop else 5600,
        off,
        0.002,
        0.04 if is_pop else 0.06,
    )

# The leg tears across the stereo field. Keep the far body's second fall on
# the left to give the GT room on the right for its last transformation.
play(hits, knee + 0.04, "crumple", 0.102, (-0.09, -0.64), (0.94, 0.48, 0.26), 0.88, 79, 8300, 2.18, 0.03, 0.47)
play(hits, knee + 0.03, "giant", 0.124, (-0.11, -0.46), (1.64, 0.54, 0.41), 0.89, 54, 3300, 5.51, 0.011, 0.53)
# Layer 3c (Truck): dying buckling steel-plate groan as knee tears and diesel dies.
groan_span = mark["still"] - mark["trip"] - 0.06
play(
    motion,
    mark["trip"] + 0.06,
    "giant",
    0.054,
    (pan("bw", mark["trip"]), -0.58),
    (0.94, 0.62, 0.39, 0.26),
    groan_span,
    78,
    1900,
    1.38,
    0.07,
    0.68,
)
play(
    motion,
    mark["trip"] + 0.08,
    "flux",
    0.064,
    (pan("bw", mark["trip"]), -0.55),
    (1.22, 0.70, 0.40, 0.23),
    groan_span - 0.12,
    160,
    3600,
    0.44,
    0.05,
    0.62,
)
play(
    motion,
    mark["trip"] + 0.05,
    "deep_hull_gong",
    0.070,
    (pan("bw", mark["trip"]), -0.58),
    (0.92, 0.58, 0.38),
    groan_span - 0.10,
    260,
    3800,
    0.06,
    0.03,
    0.72,
)
# His chest goes down first. Then whatever of him lands hardest, which may be the leg
# coming back out of the sky.
chest = landings("bw.chest", cue["marks"]["clear"] - 0.5, on=("ground", "car"))[0]  # There may be a car under him.
second = next(c for c in landings("bw.", chest["t"] + 0.3) if c["a"] != "bw.chest")
fall_times = {}
for j, (fall, level) in enumerate([(chest, 0.116), (second, 0.088)]):
    ft = screen(fall["t"])
    side = -0.58 if j == 0 else float(np.clip(fall["pan"], -0.6, 0.6))
    fall_times["bw.chest" if j == 0 else "second"] = ft
    crash(ft, side, level, 0.64 + j * 0.26, j + 6)
    asphalt_crater(ft, side, 0.155 if j == 0 else 0.110, j + 2, tail_span=1.08 if j == 0 else 0.72)
    if j:
        air(motion, ft - 0.1, 0.62, 0.034, (side * 0.4, side), 2100)
sub_thump(fall_times["bw.chest"], -0.45, 0.125, 2)
play(motion, fall_times["bw.chest"] + 0.06, "pneumatic_burst_1", 0.024, -0.58, (0.62, 0.38), 0.46, 340, 2400, 0.0, 0.015, 0.28)
# Layer 4 (World): shopfront rattle and faint off-axis distant car alarm chirp anchored to chest fall.
window_rattle(fall_times["bw.chest"] + 0.08, [(0.0, -0.88), (0.048, 0.84)], 0.015)
distant = np.zeros((size, 2))
for k, (dt_al, off, g_alarm) in enumerate([(0.355, 0.18, 0.013), (0.995, 0.90, 0.011), (1.555, 1.215, 0.0085)]):
    play(distant, fall_times["bw.chest"] + dt_al, "hull_warning_alarm", g_alarm, 0.88, (1.04, 0.99), 0.17, 950, 3400, off, 0.012, 0.065)

play(
    debris,
    mark["still"] + 0.17,
    "crumple",
    0.041,
    (-0.47, -0.74),
    (0.83, 0.59, 0.48),
    1.45,
    130,
    6350,
    4.12,
    0.09,
    0.7,
)
swipe(motion, mark["still"] + 0.65, mark["still"] + 1.46, (0.33, 0.74), 0.047, 4)
# Layer 3e (GT): subtle hot-metal exhaust settle ticks in the quiet street after still.
quiet = max(1.45, fall_times["second"] + 0.85 - mark["still"])
for dt_tick, spd_c, spd_g, g_tick in [(0.85, 1.18, 1.44, 0.024), (quiet, 1.04, 1.31, 0.018)]:
    t_tick = mark["still"] + dt_tick
    p_tick = pan("gt", t_tick)
    play(debris, t_tick, "console_switch_click", g_tick, p_tick, spd_c, 0.09, 1050, 6600, 0.012, 0.001, 0.055)
    play(debris, t_tick + 0.002, "cup_clink_soft", g_tick * 0.45, p_tick, spd_g, 0.095, 1500, 7000, 0.0, 0.001, 0.065)

# Moving metal is present right up to contact. A very short dip at impact
# leaves the first pressure wave clear without gating the airborne gestures.
masks = np.ones((size, 1))
for t in [slam, miss, mount, roll, mark["caught"] + 0.05]:
    masks *= ride((t - 0.082, 1), (t - 0.012, 0.53), (t + 0.064, 0.48), (t + 0.26, 1))
# Layer 5: deeper ~55 ms pre-impact "breath" on the knockout knee blow.
masks *= ride((knee - 0.068, 1), (knee - 0.012, 0.36), (knee + 0.064, 0.42), (knee + 0.26, 1))
for start, duration, _ in cue["swings"][2:5]:
    at = screen(start + duration)
    masks *= ride((at - 0.13, 1), (at - 0.02, 0.53), (at + 0.062, 0.48), (at + 0.19, 1))
# While one of them changes shape, that is what we listen to. Its engine and the street
# step back. Its own joints do not.
stage = np.ones((size, 1))
for a, b in beats["changes"]:
    stage *= ride((a - 0.06, 1), (a + 0.09, 0.40), (b, 0.40), (b + 0.21, 1))
# Nobody is changing or fighting while the car drives in, or while it drives back at him.
# Then the V8 leads and his footsteps answer it.
joints *= ride((0, 0.6), (2.1, 0.6), (2.6, 1), (wheels + 0.1, 1), (wheels + 0.4, 0.5), (mark["trip"] - 0.35, 0.5), (mark["trip"] - 0.05, 1))
motion = (MOVES * motion + JOINTS * joints) * masks
engine *= ENGINES * masks * stage
world *= masks**0.65 * stage**0.5
world += tyre_bus
change = CHANGES * (change + 0.6 * band(change, 700, 5600))
motion += engine
hits *= 1.3 # The machines came up, so the blows have to as well.

# Layer 6 (Transformer Fighting Voices): robotic combat grunts, roars, and sharp fight comments
# generated by `examples/underdog/build_fight_voices.py` via `departments/sound-design/mecha_voice.py`.
voices_dir = here / "voices" / "processed"
voice_comments = np.zeros((size, 2))
voice_grunts = np.zeros((size, 2))
voice_distant = np.zeros((size, 2))
voice_spots = []
spoken = []
if voices_dir.is_dir() and (voices_dir / "gt_stay_down.wav").exists():
    def place_voice(bus, t, clip_name, gain, who, *, start=0.0, span=None, attack=0.008, tail=0.05, pan_override=None):
        p = voices_dir / f"{clip_name}.wav"
        if not p.exists():
            return
        x, sr_v = sf.read(p, dtype="float64")
        assert sr_v == rate, (clip_name, sr_v)
        if x.ndim > 1:
            x = x.mean(axis=1)
        i0 = max(0, int(round(start * rate)))
        i1 = len(x) if span is None else min(len(x), i0 + int(round(span * rate)))
        seg = x[i0:i1]
        if len(seg) < 64:
            return
        dur_s = len(seg) / rate
        if pan_override is not None:
            pos = pan_override
        else:
            t_pts = np.linspace(t, t + dur_s, 6)
            pos = tuple(float(np.clip(pan(who, tp), -0.82, 0.82)) for tp in t_pts)
        place(bus, t, seg, gain, pos, min(attack, dur_s * 0.25), min(tail, dur_s * 0.35))
        voice_spots.append((round(float(t), 4), clip_name))
        spoken.append((clip_name, t, seg, pos, min(attack, dur_s * 0.25), min(tail, dur_s * 0.35), bus is voice_distant))

    # Exact swing hit timestamps for the 3-blow shoulder barrage.
    sw_hits = []
    for j_sw in (2, 3, 4):
        s_sw, d_sw, _ = cue["swings"][j_sw]
        cand = [c for c in cue["contacts"] if c["kind"] == "duel" and abs(c["t"] - s_sw - d_sw) < 0.083]
        sw_hits.append(screen(max(cand, key=lambda c: c["energy"])["t"]) if cand else screen(s_sw + d_sw))

    extended_cut = "leave" in mark and fall_times["second"] > mark["still"]
    down_groan_t = fall_times["second"] + 0.44 if extended_cut else fall_times["bw.chest"] + 0.35
    down_groan_gain = 0.125 if extended_cut else 0.082
    down_groan_pan = -0.65 if extended_cut else -0.58
    stay_down_t = (
        min(mark["leave"] - 2.18, max(mark["still"] + 0.47, fall_times["second"] + 2.12))
        if extended_cut
        else mark["still"] + 0.47
    )

    # --- Breakwater (40-tonne crimson truck titan) ---
    place_voice(voice_grunts, slam - 0.56, "bw_slam_roar", 0.24, "bw", start=0.22, span=1.50, attack=0.04, tail=0.24)
    place_voice(voice_grunts, screen(cue["swings"][1][0]) - 0.02, "bw_swing_grunt", 0.22, "bw", attack=0.01, tail=0.06)
    place_voice(voice_comments, miss + 0.12, "bw_stand_still", 0.27, "bw", attack=0.015, tail=0.09)
    place_voice(voice_grunts, mount - 0.01, "bw_impact_groan", 0.23, "bw", attack=0.01, tail=0.08)
    place_voice(voice_grunts, sw_hits[0] + 0.05, "bw_recoil_1", 0.19, "bw", start=0.22, span=0.44, attack=0.01, tail=0.07)
    place_voice(voice_grunts, sw_hits[1] + 0.05, "bw_recoil_2", 0.21, "bw", attack=0.01, tail=0.07)
    place_voice(voice_comments, mark["caught"] - 0.24, "bw_gotcha", 0.27, "bw", start=0.0, span=0.92, attack=0.010, tail=0.12)
    place_voice(voice_grunts, mark["caught"] + 0.48, "bw_throw_roar", 0.25, "bw", start=0.82, span=1.65, attack=0.04, tail=0.26)
    place_voice(
        voice_grunts,
        knee + 0.03,
        "bw_knee_agony",
        0.26,
        "bw",
        start=0.0,
        span=1.75,
        attack=0.02,
        tail=0.26,
        pan_override=(float(pan("bw", knee)), -0.36, -0.58),
    )
    place_voice(
        voice_grunts,
        down_groan_t,
        "bw_down_groan",
        down_groan_gain,
        "bw",
        start=0.35,
        span=1.05,
        attack=0.06,
        tail=0.30,
        pan_override=down_groan_pan,
    )

    # --- GT / Underdog (nimble blue-and-white Ford GT scrapper) ---
    place_voice(voice_comments, mark["halt"] + 0.04, "gt_too_slow", 0.26, "gt", attack=0.012, tail=0.08)
    place_voice(voice_grunts, mark["leap"] - 0.04, "gt_leap_grunt", 0.20, "gt", attack=0.008, tail=0.04)
    place_voice(voice_grunts, sw_hits[0] - 0.13, "gt_hit_1", 0.21, "gt", attack=0.006, tail=0.04)
    place_voice(voice_grunts, sw_hits[1] - 0.11, "gt_hit_2", 0.22, "gt", attack=0.006, tail=0.04)
    place_voice(voice_grunts, sw_hits[2] - 0.14, "gt_hit_3", 0.23, "gt", attack=0.008, tail=0.07)
    place_voice(voice_grunts, beats["blows"][3] - 0.04, "gt_thrown_oof", 0.22, "gt", attack=0.008, tail=0.08)
    place_voice(voice_comments, wheels + 0.18, "gt_my_turn", 0.28, "gt", start=0.10, span=1.35, attack=0.012, tail=0.08)
    # In the extended cut GT stands ~20m down the golden avenue behind downed Breakwater; give it canyon distance.
    place_voice(
        voice_distant if extended_cut else voice_comments,
        stay_down_t,
        "gt_stay_down",
        0.27 if extended_cut else 0.28,
        "gt",
        attack=0.015,
        tail=0.12,
    )

    # Presence-band sidechain carve (320-3400 Hz) on beds only during spoken comments,
    # keeping sub-bass weight and 100% of metal crash/impact transients completely untouched.
    v_ctrl = np.mean((voice_comments + voice_distant) ** 2, axis=1) + 0.25 * np.mean(voice_grunts ** 2, axis=1)
    v_env = np.sqrt(np.maximum(0.0, signal.oaconvolve(v_ctrl, np.hanning(3841) / 1920, mode="same")))
    v_duck = np.clip(v_env / 0.08, 0.0, 1.0)[:, None]  # 0..1 when bots speak
    for bed_name, bed_arr, depth in [
        ("motion", motion, 0.74),
        ("world", world, 0.66),
        ("debris", debris, 0.60),
        ("hits", hits, 0.42),
    ]:
        mid = band(bed_arr, 320, 3400)
        bed_arr -= mid * (depth * v_duck)

voices_bus = voice_comments + voice_grunts + voice_distant
dry = motion + hits + debris + world + 0.35 * distant


# Stereo street canyon. The near shopfronts answer from the opposite side.
# Later returns get progressively darker and denser, especially on a crash.
def canyon(x):
    wet = np.zeros_like(x)
    for ch in range(2):
        t = np.arange(round(1.69 * rate)) / rate
        ir = rng.normal(size=len(t)) * np.exp(-t * 4.4) * np.clip((t - 0.064) / 0.055, 0, 1)
        ir *= 0.22 / np.linalg.norm(ir)
        for delay, level in zip((0.039, 0.082, 0.126, 0.214, 0.362), (0.172, 0.129, 0.104, 0.073, 0.034)):
            ir[round((delay + rng.uniform(-0.012, 0.012)) * rate)] += level
        wet[:, ch] = signal.oaconvolve(x[:, 1 - ch], ir)[:size]
    return band(wet, 150, 5600)


mix = dry + canyon(0.77 * world + motion + 1.44 * hits + debris + 1.75 * distant)
mix = band(mix, 32, 15900)
# Gentle downward expansion on the decays only. Link channels to keep pans intact.
power = np.mean(band(mix, 112, 7600) ** 2, axis=1)
rms = np.maximum(0, signal.oaconvolve(power, np.hanning(4801) / 2400, mode="same")) ** 0.5
mix *= np.interp(rms, [0, 0.013, 0.051, 0.105], [0.86, 0.70, 0.91, 1.04])[:, None]
# Nobody speaks while the car arrives, or once it starts to leave. The machines get back there
# what the voices took from the level of the whole film.
mix *= ride((0, 1.27), (slam - 0.75, 1.27), (slam - 0.45, 1), (mark["leave"] - 0.08, 1), (mark["leave"], 1.27), (end, 1.27))
mix[:1440] *= np.linspace(0, 1, 1440)[:, None]
mix[-28800:] *= np.linspace(1, 0, 28800)[:, None] ** 1.5
meter = pyln.Meter(rate)
mix *= 10 ** ((-16.0 - meter.integrated_loudness(mix)) / 20)
mix = master_sfx(mix, target_lufs=-11.8, max_peak_db=-1.5, comp_threshold_db=-5).T.astype(float)
mix *= FIGHT
# Everybody else on the avenue, when the cue sheet has any. Mastering would press them back
# under the fight, so they go on after it. They still make room for voices and changes. Loud
# while people are getting out of the way, and a long way off once it is won.
sys.path.insert(0, str(here))
from street_sound import traffic

others = traffic(cue, screen, size, rate, here / "foley")
if others:
    passing = others[0] * ride((0, 0.9), (1.6, 1.3), (2.6, 4.6), (mark["trip"], 4.6), (mark["clear"], 2.4), (mark["still"] + 1, 1.8), (end, 1.0))
    others = passing + 4.5 * others[1]
    mix += others + 0.5 * canyon(others)


def loudness(x):
    """LUFS of the part that is sounding, however short it is."""
    for f in meter._filters.values():
        x = f.apply_filter(x) if x.ndim == 1 else np.column_stack([f.apply_filter(c) for c in x.T])
    power = np.sum(x**2, axis=1)
    slow = np.convolve(power, np.ones(2400) / 2400, "same")
    return -0.691 + 10 * np.log10(np.mean(power[slow > 0.06 * slow.max()]))


# The voices are mastered one at a time and laid over the finished film, like the changes.
lead, echo, talking = np.zeros((size, 2)), np.zeros((size, 2)), np.zeros(size)
for name, t, seg, pos, attack, tail, far in spoken:
    line = np.zeros((size, 2))
    place(line, t, seg, 1.0, pos, attack, tail)
    i, j = max(0, int((t - 0.02) * rate)), min(size, int(t * rate) + len(seg) + rate // 50)
    # A shout that was already going gives way once a change gets started, so its gears are heard.
    for a, _ in beats["changes"]:
        if t < a < j / rate:
            j = min(j, int((a + 0.30) * rate))
            line[j - int(0.25 * rate) : j] *= np.linspace(1, 0, int(0.25 * rate))[:, None] ** 1.5
    x = line[i:j] + 0.55 * band(line[i:j], 1700, 5200) # Presence.
    # Soft syllables come up to the loud ones.
    window = np.hanning(int(0.06 * rate) | 1)
    env = np.sqrt(np.maximum(1e-12, signal.oaconvolve(np.mean(x**2, axis=1), window / window.sum(), mode="same")))
    x *= np.clip((env.max() / np.maximum(env, 1e-6)) ** 0.4, 1, 2.4)[:, None]
    for _ in range(4): # Rounding off the peaks changes the loudness, so go round again.
        x *= 10 ** ((VOICES - loudness(x)) / 20)
        x = 0.8 * np.tanh(x / 0.8)
    lead[i:j] += x
    echo[i:j] += (0.45 if far else 0.22) * x
    talking[i:j] += 1
hold = np.hanning(int(0.12 * rate) | 1)
# Two of them shouting at once are as loud as one.
both = np.maximum(1, signal.oaconvolve(talking, hold / hold.sum(), mode="same")) ** 0.5
lead = (lead + canyon(echo)) / both[:, None]
talking = np.clip(signal.oaconvolve(np.minimum(1, talking), hold / hold.sum(), mode="same"), 0, 1)
mix *= (1 - (1 - UNDER) * talking)[:, None]

# The changes are mastered on their own and laid over the finished film, so nothing that is
# done to the fight can flatten them. The quiet panels inside each one are brought up to the
# loud ones, and each is then set to the same loudness.
big = band(change + 0.6 * canyon(change), 34, 13500)
for a, b in beats["changes"]:
    mix *= ride((a - 0.14, 1), (a - 0.03, ASIDE), (b + 0.12, ASIDE), (b + 0.42, 1))
    i, j = int((a - 0.06) * rate), min(size, int((b + 0.70) * rate))
    x = big[i:j]
    window = np.hanning(int(0.09 * rate) | 1)
    env = np.sqrt(np.maximum(1e-12, signal.oaconvolve(np.mean(x**2, axis=1), window / window.sum(), mode="same")))
    loud = np.sqrt(np.mean(x[: int((b - a) * rate)] ** 2))
    x = x * np.clip((loud / env) ** 0.15, 0.8, 1.5)[:, None]
    x = np.tanh(x / (3.4 * loud))
    n = np.arange(len(x)) / rate
    x *= (np.clip(n / 0.02, 0, 1) * np.clip((n[-1] - n) / 0.45, 0, 1) ** 1.5)[:, None]
    x *= 10 ** ((PAYOFF - meter.integrated_loudness(x[: int((b - a + 0.06) * rate)])) / 20)
    mix[i:j] += x
mix += lead
# Catch the peaks and nothing else. The limiter in the mastering chain also turns the quiet up,
# which would put the blows back level with the changes.
top = 10 ** (-1.5 / 20)
near = int(0.004 * rate)
need = np.minimum(1, top / np.maximum(1e-9, np.abs(mix).max(axis=1)))
need = minimum_filter1d(need, 2 * near + 1)
hold = np.hanning(2 * near + 1)
mix *= signal.oaconvolve(np.pad(need, near, mode="edge"), hold / hold.sum(), mode="valid")[:, None]
mix = np.clip(mix, -top, top)
sf.write(output, mix, rate, subtype="PCM_24")
audit = audit_sfx(output)
print(audit)
print(len(spots), "foley spots,", len(voice_spots), "fighting voice cues")
assert audit.passed
print({k: round(float(v), 2) for k, v in dict(roll=roll, flop=flop, launch=launch, knee=knee, **fall_times).items()})
