"""Tray rumble, foot-ring drag and ceramic contacts from one recorded take."""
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
    rng = np.random.default_rng(658)

    def strike(event, _):
        t = np.arange(rate // 2) / rate
        modes = ([(502, 1.2, 72), (1720, 2.1, 21), (2484, 1.5, 26), (4672, .6, 36)]
                 if event["id"] == "cup" else
                 [(261, 1.8, 41), (940, 1.4, 28), (1720, .6, 27), (3212, .8, 14)])
        click = rng.normal(size=t.size) * np.exp(-620*t)
        for hz, gain, damping in modes:
            click += gain*np.sin(2*np.pi*hz*t)*np.exp(-damping*t)
        return click * min(event["impulse"], 0.3) * np.minimum(t*3800, 1)

    for name in ("cup", "rail"):
        stage.impacts(name, strike, [(1.6, -0.45, .19), (2.8, .5, .16)])
    for name, width, level in [("tray", 114, .025), ("skid0", 26, .048), ("skid1", 14, .042)]:
        noise = rng.normal(size=stage.sheet["samples"])
        texture = np.convolve(noise, np.hanning(width), "same")
        texture -= np.convolve(texture, np.ones(3*width)/(3*width), "same")
        stage.texture(name, texture/texture.std(), lambda v: level*np.sqrt(v), travel=True)
    out = stage.mix.audio.T
    peak = np.max(np.abs(out))
    if not 0 < peak < 1:
        raise ValueError("Check the levels of this take")
    sf.write(folder / "tray.wav", out, rate)
    print(folder.name, len(out), "samples, peak", round(peak, 3), stage.arrivals)


if __name__ == "__main__":
    for path in sys.argv[1:]:
        mix(Path(path))
