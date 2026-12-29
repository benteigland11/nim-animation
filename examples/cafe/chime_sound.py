"""Render only physical effects. Contact times and impulses come from the bake."""
import json
from pathlib import Path
import sys

import numpy as np
import soundfile as sf

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "src" / "sculpt"))
from foley import Stage


def mix(folder):
    stage = Stage(json.loads((folder / "sounds.json").read_text()))
    rate = stage.sheet["rate"]
    rng = np.random.default_rng(204)
    # Inharmonic resonances of a shallow bronze plate, wood and ivory.
    modes = {
        "gong": [(341, .69, 1.9), (344, .21, 2.3), (715, .43, 3.1),
                 (1167, .27, 4.7), (1916, .25, 7.6), (2942, .12, 15), (4117, .06, 25)],
        "click": [(638, .55, 95), (1486, .47, 73), (3295, .45, 95), (5257, .20, 181)],
        "thud": [(171, .52, 42), (336, .27, 53), (972, .29, 90), (2026, .21, 112)],
    }

    def impact(e, i):
        kind = e["id"]
        gong = kind == "gong"
        t = np.arange(rate * 3 if gong else rate // 3) / rate
        drift = 1 if gong else rng.uniform(.93, 1.07)
        signal = sum(amp*np.sin(2*np.pi*hz*drift*t)*np.exp(-d*t)
                     for hz, amp, d in modes[kind])
        signal += rng.normal(size=len(t)) * .41 * np.exp(-900*t)
        gain = {"gong": 1.0, "click": .37, "thud": .33}[kind]
        ref = {"gong": .06, "click": .004, "thud": .03}[kind]
        return gain*(e["impulse"]/ref)**.7 * signal * np.minimum(1, 2600*t)

    for kind in modes:
        stage.impacts(kind, impact, [(2.7, -.56, .23), (4.1, .6, .18), (7.1, .05, .12)])
    for name in ("starter", "striker"):
        noise = rng.normal(size=stage.sheet["samples"])
        rumble = np.convolve(noise, np.hanning(155), "same")
        rumble -= np.convolve(rumble, np.ones(500)/500, "same")
        stage.texture(name, rumble/rumble.std(), lambda v: .046*min(v, 1.5), travel=True)
    out = stage.mix.audio.T
    out[-12000:] *= np.linspace(1, 0, 12000)[:, None]
    peak = abs(out).max()
    if not 0 < peak < np.inf:
        raise ValueError("Invalid mix")
    sf.write(folder / "machine.wav", out * (.60/peak), rate)
    print(len(out), "samples.", [e for e in stage.arrivals if e["id"] == "gong"])


if __name__ == "__main__":
    mix(Path(sys.argv[1]))
