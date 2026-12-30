"""Everybody else on the avenue: tyres and engines going by, skids, horns and crashes.

`traffic(cue, screen, size, rate, foley)` gives (passing, crashes), two stereo tracks on the
film's clock. It reads `street`, `horns` and the "car" contacts of the cue sheet, so each
sound is where the picture has it. A cue sheet without a street gives None.
"""

from pathlib import Path

import numpy as np
import soundfile as sf
from scipy import signal


def traffic(cue, screen, size, rate, foley):
    if not cue.get("street"):
        return None
    rng = np.random.default_rng(77)
    frames = np.arange(cue["frames"]) / cue["fps"]
    time = np.arange(size) / rate
    passing, crashes = np.zeros((size, 2)), np.zeros((size, 2))

    def band(x, lo, hi):
        return signal.sosfilt(signal.butter(2, [lo, hi], "band", fs=rate, output="sos"), x, axis=0)

    def smooth(x, seconds=0.03):
        w = np.hanning(int(seconds * rate) | 1)
        return signal.oaconvolve(np.pad(x, len(w) // 2, mode="edge"), w / w.sum(), "valid")

    def spread(x, pan):
        p = np.clip(pan, -0.9, 0.9)
        return np.column_stack((np.sqrt(1 - p) * x, np.sqrt(1 + p) * x))

    def power(x, n):
        """Mean power of every stretch of `n` samples."""
        total = np.concatenate(([0], np.cumsum(x**2)))
        return (total[n:] - total[:-n]) / n

    def level(x):
        return x / max(1e-9, np.sqrt(np.max(power(np.pad(x, 480), 960))))

    def load(name):
        path = next(Path(foley).glob(name + ".*"))
        x, sr = sf.read(path, always_2d=True)
        assert sr == rate, path
        return x.mean(1)

    def far(d):
        return 1 / (1 + (np.asarray(d) / 9) ** 1.35)

    hiss = level(band(rng.normal(size=size), 180, 2600))
    skid = level(band(load("skid"), 380, 7000))
    # The steadiest half second of the skid, gone round with its ends crossed over.
    n, over = int(0.55 * rate), int(0.12 * rate)
    grain = skid[int(np.argmax(power(skid, n))) :][:n].copy()
    fade = np.sin(np.linspace(0, np.pi / 2, over))
    ring = grain[over:].copy()
    ring[-over:] = ring[-over:] * fade[::-1] + grain[:over] * fade

    def reed(f, phase):
        # A flat, buzzing diaphragm: strong odd and even partials up to 5 kHz.
        k = np.arange(1, int(5000 / f) + 1)
        return sum(np.sin(i * phase + 0.7 * i * i) / i**0.55 for i in k)

    voices = {"taxi": (415, 523), "van": (311, 392), "suv": (349, 440), "sedan": (440, 554)}
    cars = {}
    for i, car in enumerate(cue["street"]):
        at = {k: np.interp(time, frames, car[k]) for k in ("d", "pan", "speed", "slip")}
        # A cut moves the ear, not the car, so only smooth movement bends the pitch.
        toward = np.clip(-np.gradient(np.asarray(car["d"])) * cue["fps"], -30, 30)
        for first, _ in cue["shots"]:
            toward[max(0, first - 1) : first + 2] = 0
        doppler = 1 / (1 - smooth(np.interp(time, frames, toward), 0.12) / 343)
        near, pan = far(at["d"]), smooth(at["pan"], 0.02)
        cars[car["name"]] = (car["body"], near, pan, doppler)
        v = np.clip(at["speed"] / 16, 0, 1.4)
        roll = hiss[(np.arange(size) + i * 91127) % size] * v**1.4 * 0.085
        rpm = 24 + 5.2 * (at["speed"] % 9)
        phase = 2 * np.pi * np.cumsum(rpm * doppler) / rate
        hum = (np.sin(phase) + 0.6 * np.sin(2 * phase + 1) + 0.35 * np.sin(4 * phase + 2)) * np.clip(v * 3, 0, 1) * 0.022
        # Under 2.5 m/s a tyre grips quietly.
        cry = smooth(np.clip((at["slip"] - 2.5) / 6, 0, 1) ** 0.7, 0.05)
        pitch = (0.86 + 0.09 * (i % 4)) * (0.88 + 0.16 * np.clip(at["speed"] / 14, 0, 1)) * doppler
        tyre = np.interp(np.cumsum(pitch) % len(ring), np.arange(len(ring)), ring) * cry * 0.15
        passing += spread((roll + hum + tyre) * near, pan)

    for name, start, stop, jammed in cue.get("horns", []):
        body, near, pan, doppler = cars[name]
        a, b = float(screen(start)), float(screen(stop))
        u = time - a
        env = np.clip(u / 0.018, 0, 1) * np.clip((b - time) / 0.035, 0, 1)
        droop = np.ones(size)
        if jammed:  # The battery goes, and the note with it.
            dying = np.clip(u / (b - a), 0, 1)
            droop = 1 - 0.16 * dying**2.2
            env *= (1 - dying**1.6) * (0.86 + 0.14 * np.sin(2 * np.pi * (5 + 4 * dying) * time))
        low, high = voices[body]
        x = sum(reed(f, 2 * np.pi * np.cumsum(f * droop * doppler) / rate) for f in (low * 1.003, high))
        passing += spread(level(band(x, 330, 4200)) * env * near * (0.10 if jammed else 0.17), pan)

    # Bodywork. One sound for each moment, as hard as the hardest thing in it.
    hard = []
    for c in sorted((c for c in cue["contacts"] if c["kind"] == "car"), key=lambda c: -c["energy"]):
        t = float(screen(c["t"]))
        if c["energy"] > 6e3 and c["t"] < cue["source_s"][-1] and all(abs(t - q[0]) > 0.16 for q in hard):
            hard.append((t, min(1.0, (c["energy"] / 3e5) ** 0.36), c["d"], c["pan"]))
    crumple, crusher = level(load("crumple")), level(load("crusher"))

    def put(bus, t, x, gain, pan):
        k = int(t * rate)
        x = x[: max(0, size - k)]
        if len(x) and k >= 0:
            bus[k : k + len(x)] += spread(x * gain, pan)

    for j, (t, w, d, pan) in enumerate(sorted(hard)):
        near = float(far(d)) ** 0.8
        long = int((0.25 + 0.65 * w) * rate)
        fall = np.exp(-np.arange(long) / rate * (9 - 5 * w))
        for source, gain, lo, hi in [(crumple, 0.42, 160, 8200), (crusher, 0.38, 42, 1500)]:
            start = int(rng.uniform(0, max(1, len(source) - 1.5 * long)))
            bit = np.interp(start + np.arange(long) * (1.25 - 0.4 * w), np.arange(len(source)), source, right=0)
            put(crashes, t, level(band(bit * fall, lo, hi)), gain * w * near, pan)
        thump = np.sin(2 * np.pi * np.cumsum(46 + 60 * np.exp(-np.arange(long) / rate * 30)) / rate) * fall
        put(crashes, t, level(thump), 0.34 * w * near, 0.5 * pan)
        if w > 0.42:  # Windows: a burst, then crumbs skipping over the road.
            glass = np.zeros(int(1.3 * rate))
            for _ in range(int(150 * w)):
                s = int(min(1.2, rng.exponential(0.16)) * rate)
                m = min(len(glass) - s, int(0.05 * rate))
                n = np.arange(m) / rate
                glass[s : s + m] += rng.uniform(0.2, 1) * np.sin(2 * np.pi * rng.uniform(2600, 9500) * n) * np.exp(-n * rng.uniform(70, 260))
            put(crashes, t + 0.015, level(glass), 0.17 * w * near, pan)
    print("street:", len(cars), "cars,", len(cue.get("horns", [])), "horns,", [(round(t, 2), round(w, 2), round(d)) for t, w, d, _ in sorted(hard)])
    return passing, crashes
