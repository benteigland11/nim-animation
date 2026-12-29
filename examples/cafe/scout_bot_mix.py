"""Motor whine and gear chatter from the measured relative joint speeds."""
import json
from pathlib import Path
import sys

import numpy as np
import soundfile as sf

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "src" / "sculpt"))
from foley import Stage


def mix(directory):
    stage = Stage(json.loads((directory / "motors.json").read_text()))
    rate, size = stage.sheet["rate"], stage.sheet["samples"]
    rng = np.random.default_rng(853)
    for key, track in stage.sheet["controls"].items():
        ticks, speeds = np.asarray(track).T[:2]
        v = np.interp(np.arange(size), ticks, speeds)
        # One physical source per hinge. Avoid phase locking mirrored gearboxes.
        ratio = rng.uniform(.955, 1.045)
        phase = np.cumsum(v*ratio*165/rate)
        whine = np.sin(phase) + .45*np.sin(2*phase) + .14*np.sin(7*phase)
        grit = rng.normal(size=size)
        gear = np.convolve(grit, np.hanning(23), "same")*.17
        teeth = (.5 + .5*np.sin(phase*.22))**8
        wave = whine*.4 + gear*(.4 + teeth) + .13*grit*teeth
        stage.texture(key, wave, lambda s: min(1, max(0, s-.06)/4)**.65, travel=True)
    sound = stage.mix.audio.T
    peak = np.max(abs(sound))
    if not 0 < peak < np.inf:
        raise ValueError("Missing motor activity")
    sf.write(directory / "motors.wav", sound * (.58/peak), rate)


if __name__ == "__main__":
    mix(Path(sys.argv[1]))
