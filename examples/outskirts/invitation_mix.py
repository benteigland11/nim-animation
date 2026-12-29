"""The field stays continuous across cuts. Play the chuckle once, at the oak."""
from pathlib import Path
import sys

import numpy as np
import soundfile as sf

here = Path(__file__).resolve().parent
root = here.parents[1]
sys.path[:0] = [str(root / "src/sculpt"), str(root / ".cartograph/departments/sound-design")]
import dsp
from foley import Stage
from validate import audit_sfx


def load(seconds):
    source, rate = sf.read(next((here / "under_tree").glob(f"*-{seconds}s-*.wav")))
    assert rate == dsp.SR and source.shape == (round(rate * seconds), 2)
    return source.T


def render(out):
    field = load(10)
    voice = load(2.4).mean(axis=0)
    # One metre behind the voice is the first short return from the tree.
    event = dict(id="laugh", tick=round(5.84*dsp.SR), pan=-0.055, distance=1.68)
    stage = Stage(dict(rate=dsp.SR, samples=field.shape[1], impacts=[event]))
    stage.impacts("laugh", lambda event, i: voice,
                  reflections=[(0.56, 0.14, 0.13), (0.87, -0.1, 0.07)])
    mix = stage.mix.audio
    mix += field * (np.max(abs(mix)) * 0.020 / np.mean(field**2)**0.5)
    master = dsp.master_sfx(mix, target_lufs=-21, max_peak_db=-3)
    path = dsp.save_wav(out, dsp.apply_edge_fades(master, 110, 390))
    review = audit_sfx(path)
    print(review)
    if not review.passed:
        raise RuntimeError(review.warnings)


if __name__ == "__main__":
    render(Path(sys.argv[1]))
