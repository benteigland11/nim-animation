"""Curtain booth mechanics and moving, close-miked performance."""
from pathlib import Path
import json
import sys

import numpy as np
import soundfile as sf

root = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(root / "src/sculpt"), str(root / ".cartograph/departments/sound-design")]
from foley import Stage
from validate import audit_sfx
import dsp

sr = dsp.SR
rng = np.random.default_rng(693)


def noise(duration, lo, hi):
    return dsp.band_noise(duration, lo, hi, rng)


def sample(name, pitch, duration=.18, cutoff=9200):
    a = dsp.foley_sample(name+".wav", pitch=pitch, dur_s=duration,
                         hp_hz=105, lp_hz=cutoff).mean(axis=0)
    return a / max(.0001, abs(a).max())


def layer(buf, at, wave, gain):
    k = round(at*sr)
    buf[k:k+len(wave)] += gain*wave


def latch(rate=1):
    return .45*dsp.modal_strike(.165, np.array([215, 597, 1270, 3216])*rate,
                            [.72, .68, .41, .34], [.010, .006, .005, .003], rng=rng)


def switch(event, i):
    out = np.zeros(round(.36*sr))
    layer(out, 0, latch(.71), .45)
    layer(out, .001, noise(.038, 890, 5400)*np.exp(-np.arange(1824)/520), .39)
    layer(out, .003, sample("castanets-rr2", .50), .36)
    layer(out, .129, sample("castanets-rr1", .57), .27)
    return out*event["impulse"]


def shutter(event, i):
    out = np.zeros(round(.7*sr))
    ratio = [1, 1.018, .985][i]
    layer(out, 0, latch(1.32*ratio), .52)
    layer(out, .002, sample("castanets-rr1", 1.08*ratio), .54)
    layer(out, .048/ratio, latch(.96), .45)
    layer(out, .060/ratio, sample("castanets-rr2", .65*ratio), .48)
    layer(out, .065, sample("triangle-mtd-rr1", .49, .37), .095)
    wind = dsp.servo_whine(.305, 158, 186, rng=rng)
    layer(out, .14, wind*np.hanning(len(wind))**.44, .046)
    layer(out, .144, sample("ratchet", 1.54*ratio, .292, 6200), .13)
    layer(out, .452, latch(.84), .135)
    layer(out, .007, noise(.105, 1750, 9200)*np.exp(-np.arange(5040)/640), .33)
    layer(out, .059, noise(.125, 370, 6200)*np.exp(-np.arange(6000)/1180), .32)
    return out*event["impulse"]


def printer(event, i):
    out = np.zeros(2*sr)
    layer(out, 0, latch(.68), .36)
    roller = dsp.servo_whine(.96, 124, 163, rng=rng)
    t = np.arange(len(roller))/sr
    grit = noise(.96, 330, 2840)
    gate = np.interp(t, [0, .04, .31, .72, .87, .96], [0, .53, 1, .89, .68, 0])
    layer(out, 0, (.178*roller+.098*grit)*gate*(1+.105*np.sin(2*np.pi*t*8/.96)), 1)
    layer(out, .667, sample("shaker-lo-a", .54, .39, 5800), .096)
    layer(out, .96, latch(.83), .35)
    layer(out, .975, sample("conga-mut-rr1", .67, .22, 2500), .19)
    layer(out, 1.069, latch(.68), .067)
    return out*event["impulse"]


def render(work):
    stage = Stage(json.loads((work / "events.json").read_text()))
    for name, make in [("switch", switch), ("shutter", shutter), ("print", printer)]:
        stage.impacts(name, make)
    seconds = stage.sheet["samples"]/sr
    stem, rate = sf.read(work / "laugh.wav")
    assert rate == sr and len(stem) == stage.sheet["samples"]
    # Cut in the two breath groups separately, preserving each natural onset.
    take, rate = sf.read(Path(__file__).with_name("booth_chuckle.wav"))
    assert rate == sr
    voice = stem / abs(stem).max() * .027
    cut = round((1.645-.8)*sr/.9)
    take[cut-480:cut] *= np.linspace(1, 0, 480)
    take[cut:cut+480] *= np.linspace(0, 1, 480)
    layer(voice, 6.275, take[:cut], .64)
    layer(voice, 7.425, take[cut:], .72)
    stage.texture("throat", voice, lambda v: v, travel=True)
    puff = noise(seconds, 580, 1240)+.48*noise(seconds, 1550, 4510)
    stage.texture("air", puff, lambda v: .157*v, travel=True)
    breath = noise(seconds, 815, 1720)+.6*noise(seconds, 2120, 4270)
    # The sharp intake after the first flash has a different timbre from the
    # deeper breaths as she holds the pose. Both follow the same chest track.
    gasp = take[round((1.665-.8)*sr/.9):round((2.023-.8)*sr/.9)].copy()
    layer(breath, 1.38, gasp*np.hanning(len(gasp))**.35, 19)
    stage.texture("in", breath, lambda v: .067*v, travel=True)
    folds = noise(seconds, 160, 780)+.4*noise(seconds, 950, 4390)
    folds *= .8+.38*noise(seconds, 6, 64)
    stage.texture("cloth", folds, lambda v: .045*v, travel=True)
    mix = stage.mix.audio
    direct = mix.copy()
    for k, side, amount in [(164, 0, .17), (225, 1, .154), (627, 1, .109), (711, 0, .089),
                            (1330, 0, .054), (1533, 1, .045), (2188, 0, .033), (2440, 1, .032)]:
        mix[side, k:] += amount*direct[1-side, :-k]
    fan = noise(seconds, 84, 297)
    for side in mix:
        side += .010*fan + .004*noise(seconds, 230, 1900)
    master = dsp.master_sfx(np.tanh(3.7*mix), target_lufs=-18, max_peak_db=-2)
    path = dsp.save_wav(work/"mix.wav", dsp.apply_edge_fades(master, 50, 200))
    audit = audit_sfx(path)
    print(audit)
    (work/"mix.json").write_text(json.dumps(dict(audio={**audit.to_dict(), "path": path.name},
                                                   arrivals=stage.arrivals), indent=2))
    if not audit.passed:
        raise RuntimeError(audit.warnings)


if __name__ == "__main__":
    render(Path(sys.argv[1]))
