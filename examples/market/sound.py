"""Build stereo foley from the recorded table and fruit contacts."""
import json
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "src/sculpt"))
sys.path.insert(0, str(ROOT / ".cartograph/departments/sound-design"))
from foley import Stage
from validate import audit_sfx
import dsp


def thump(event, index):
    rng = np.random.default_rng(event["tick"])
    wood = event["id"] == "oak"
    depth = event["impulse"] / (0.43 if wood else 0.021)
    if wood:
        modes = dsp.modal_strike(0.44, [112, 181, 289, 471, 931, 1640],
                                 [0.73, 0.82, 0.45, 0.23, 0.085, 0.035],
                                 [0.047, 0.031, 0.019, 0.012, 0.009, 0.006],
                                 pitch_drop_ratio=0.055, rng=rng)
        stem = dsp.foley_sample("wood_block-lo.wav", pitch=0.47+index*0.017,
                                dur_s=0.17, hp_hz=132, lp_hz=1830)
    else:
        modes = dsp.modal_strike(0.23, [264, 448, 590, 1338],
                                 [1, 0.85, 0.42, 0.24], [0.021, 0.014, 0.012, 0.009],
                                 pitch_drop_ratio=0.18, rng=rng)
        stem = dsp.foley_sample("conga-mut-rr1.wav", pitch=1.24, dur_s=0.09, lp_hz=3420)
    modes[:stem.shape[1]] += 0.106*stem.mean(axis=0)
    air = dsp.band_noise(0.052, 129, 1340 if wood else 2300, rng)
    modes[:len(air)] += 0.47*air*np.exp(-np.arange(len(air))/440)
    modes[-480:] *= np.linspace(1, 0, 480)
    return modes * depth**0.61 * (1 if wood else 0.37)


def mix(sheet):
    stage = Stage(sheet)
    paths = [(0.77, 0.45, 0.21), (1.9, -0.59, 0.23), (4.1, 0.79, 0.14)]
    for kind in ("oak", "rind"):
        stage.impacts(kind, thump, paths)
    rng = np.random.default_rng(641)
    duration = sheet["samples"]/sheet["rate"]
    def noise(lo, hi):
        return dsp.band_noise(duration, lo, hi, rng)
    for i in range(2):
        grains = dsp.foley_grain_cloud(["shaker-lo-a.wav", "cabasa-a.wav"], duration,
                                       118, (0.22, 0.39), (0.024, 0.082), rng, 215, 2800)
        tread = noise(71, 178) + 0.38*noise(184, 381) + 0.31*grains.mean(axis=0)
        stage.texture(f"roll{i}", tread, lambda speed: 0.151*(speed/0.28)**1.24, travel=True)
    shared = noise(90, 284)
    air = np.stack([0.51*shared + 0.46*noise(130, 520) + 0.27*noise(512, 2017)
                    for _ in range(2)])
    leaves = dsp.foley_grain_cloud(["shaker-lo-a.wav", "shaker-lo-b.wav"], duration,
                                    88, (0.53, 0.82), (0.027, 0.145), rng, 930, 7200)
    stage.texture("leaves", leaves, lambda bend: 0.019 + 1.45*bend, travel=True)
    gust = 1+0.28*np.cos(np.arange(sheet["samples"])*3.2/sheet["rate"])
    stage.mix.place(air*0.038*gust, 0)
    master = dsp.master_sfx(stage.mix.audio, target_lufs=-21, comp_threshold_db=-24, comp_ratio=3, max_peak_db=-2.2)
    return dsp.apply_edge_fades(master, 120, 300), stage.arrivals


if __name__ == "__main__":
    out = Path(sys.argv[1])
    samples, arrivals = mix(json.loads((out/"events.json").read_text()))
    wav = dsp.save_wav(out/"stall.wav", samples)
    audit = audit_sfx(wav)
    print(audit)
    (out/"sound.json").write_text(json.dumps(dict(audio={**audit.to_dict(), "path":wav.name},
                                                  arrivals=arrivals), indent=2))
    if not audit.passed:
        raise SystemExit(1)
