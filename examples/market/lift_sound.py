"""Recreate the hand, woven cuff and air at the fruit stall."""
from pathlib import Path
import json
import sys

import numpy as np
from sound import Stage, audit_sfx, dsp


def touch(event, index):
    """A short damped response from fruit resting against the counter."""
    rng = np.random.default_rng(event["tick"])
    body = dsp.modal_strike(0.18, [138, 214, 355, 626, 1371],
                            [0.52, 1, 0.64, 0.24, 0.13],
                            [0.033, 0.023, 0.018, 0.013, 0.007],
                            pitch_drop_ratio=0.103, rng=rng)
    skin = dsp.foley_sample("conga-mut-rr1.wav", pitch=0.91, dur_s=0.083,
                            hp_hz=175, lp_hz=2140).mean(axis=0)
    body[:len(skin)] += 0.33 * skin
    body += 0.64*dsp.band_noise(0.18, 264, 1430, rng)*np.exp(-np.arange(len(body))/651)
    body *= np.clip(np.arange(len(body))/52, 0, 1)
    body[-480:] *= np.linspace(1, 0, 480)
    return body * 0.71 * (event["impulse"]/0.01)**0.65


def mix(sheet):
    scene = Stage(sheet)
    scene.impacts("palm", touch, [(0.48, 0.28, 0.19), (1.6, -0.31, 0.14), (4.2, 0.74, 0.08)])
    rng = np.random.default_rng(419)
    seconds = sheet["samples"]/sheet["rate"]
    times = np.arange(sheet["samples"])/sheet["rate"]

    def wind(lo, hi):
        return dsp.band_noise(seconds, lo, hi, rng)

    def grains(names, density, pitch, length, lo, hi):
        return dsp.foley_grain_cloud(names, seconds, density, pitch, length, rng, lo, hi)

    # A low, broad swish follows the actual cuff velocity. The higher
    # friction layer is gated on contact and driven by finger closure.
    wool = grains(["shaker-lo-a.wav", "cabasa-a.wav"], 208, (0.16, 0.37), (0.029, 0.082), 118, 3060)
    sleeve = wool*0.41 + 0.58*wind(211, 461) + 0.68*wind(522, 2170) + 0.29*wind(1600, 4700)
    scene.texture("wool", sleeve, lambda v: 0.20*v**1.22, travel=True)
    peel = grains(["shaker-a.wav", "cabasa-b.wav"], 157, (0.31, 0.87), (0.016, 0.058), 360, 6240)
    rub = peel*0.42 + 0.39*wind(246, 588) + 0.42*wind(1250, 3160)
    scene.texture("rub", rub, lambda v: 0.034*v**0.84, travel=True)
    shared = wind(83, 217)
    air = np.stack([0.42*shared + 0.56*wind(148, 413) + 0.34*wind(493, 1771) for _ in range(2)])
    leaves = grains(["shaker-lo-a.wav", "shaker-lo-b.wav"], 46, (0.48, 0.69), (0.043, 0.156), 830, 5620)
    scene.mix.place(air*0.024*(1+0.3*np.cos(times*3.2)) + leaves*0.011, 0)
    master = dsp.master_sfx(scene.mix.audio, target_lufs=-24, comp_threshold_db=-17,
                            comp_ratio=3.4, max_peak_db=-2.2)
    return dsp.apply_edge_fades(master, 130, 240), scene.arrivals


if __name__ == "__main__":
    out = Path(sys.argv[1])
    pcm, arrivals = mix(json.loads((out/"events.json").read_text()))
    wav = dsp.save_wav(out/"lift.wav", pcm)
    audit = audit_sfx(wav)
    print(audit)
    (out/"sound.json").write_text(json.dumps(dict(audio={**audit.to_dict(), "path":wav.name},
                                                  arrivals=arrivals), indent=2))
    if not audit.passed:
        raise SystemExit(1)
