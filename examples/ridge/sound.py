"""Loose scree, the moving coat and two nasal air streams on a cold ridge."""
import json
from pathlib import Path
import sys

import numpy as np
from scipy import signal

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "src/sculpt"))
sys.path.insert(0, str(ROOT / ".cartograph/departments/sound-design"))
from foley import Stage
from validate import audit_sfx
import dsp


def scree(event, index):
    rng = np.random.default_rng(event["tick"])
    pitch = [0.76, 1.16, 1.44][index]
    modes = dsp.modal_strike(0.26, np.array([278, 512, 871, 1514, 2220, 3697])*pitch,
                             [0.32, 0.72, 1.0, 0.77, 0.36, 0.27],
                             [0.03, 0.028, 0.032, 0.022, 0.015, 0.011],
                             pitch_drop_ratio=0.047, rng=rng)
    first = dsp.foley_sample(f"castanets-rr{1+index%2}.wav", pitch=0.74*pitch,
                             dur_s=0.071, hp_hz=172, lp_hz=4800).mean(axis=0)
    modes *= 0.24*np.exp(-np.arange(len(modes))/607)
    modes[:len(first)] += first*0.52
    dust = dsp.granular_regolith(0.26, 141, (2.2, 13.7), (264, 3980), rng)
    modes += dust*0.83*np.exp(-np.arange(len(modes))/3420)
    modes[-500:] *= np.linspace(1, 0, 500)
    return modes*0.84*(event["impulse"]/0.17)**0.72


def nasal_breath(stage, air, rate, level=0.224):
    # Correlated throat turbulence, separate resonant nasal channels. The
    # gain curves also drive the density at birth of each visible puff.
    flutter = signal.sosfilt(signal.butter(2, 33, fs=rate, output="sos"), air(7, 61))
    throat = (air(86, 221)+0.77*air(236, 397))*(1+0.52*flutter)
    for side in (-1, 1):
        rasp = air(430, 1010)+0.38*air(1490, 3380)+0.19*air(2840, 6810)
        tone = signal.lfilter(*signal.iirpeak(621+side*49, 2.7, fs=rate), rasp)
        breath = 0.47*throat+(0.55*rasp+0.74*tone)*(1+0.52*air(28, 62))
        stage.texture("air"+str(side), breath, lambda drive: level*drive, travel=True)


def mix(sheet):
    stage = Stage(sheet)
    rng = np.random.default_rng(2910)
    rate = sheet["rate"]
    seconds = sheet["samples"]/rate
    time = np.arange(sheet["samples"])/rate
    stage.impacts("scree", scree, [(1.2, -0.35, 0.29), (12.7, -0.62, 0.18), (33.9, 0.21, 0.17)])

    def air(lo, hi):
        return dsp.band_noise(seconds, lo, hi, rng)

    def grains(lo, hi, pitch):
        return dsp.foley_grain_cloud(["shaker-lo-b.wav", "cabasa-a.wav", "shaker-lo-a.wav"],
                                     seconds, 125, pitch, (0.016, 0.095), rng, lo, hi)

    # Broad canyon bed with independently moving trees on either side.
    shared = air(49, 162)
    wind = np.stack([0.73*shared + air(125, 337)*0.52 + air(430, 984)*0.29 for _ in range(2)])
    gust = 0.89+0.16*np.sin(5.14*time)+0.18*np.cos(1.85*time)
    stage.mix.place(wind*0.031*gust + grains(975, 5840, (0.37, 0.63))*0.011, 0)
    # Fast ear flick and the slower drag of longer guard hairs.
    stage.texture("ear", grains(257, 4620, (0.39, 0.88)) + 0.41*air(441, 2246),
                  lambda speed: 0.067*speed, travel=True)
    stage.texture("coat", grains(143, 3730, (0.18, 0.49)) + 0.59*air(172, 852),
                  lambda speed: 0.045*speed, travel=True)
    nasal_breath(stage,air,rate)
    master = dsp.master_sfx(stage.mix.audio, target_lufs=-23, comp_threshold_db=-18,
                            comp_ratio=2.1, max_peak_db=-2.2)
    return dsp.apply_edge_fades(master, 95, 163), stage.arrivals


if __name__ == "__main__":
    folder = Path(sys.argv[1])
    pcm, events = mix(json.loads((folder/"events.json").read_text()))
    wav = dsp.save_wav(folder/"lookout.wav", pcm)
    audit = audit_sfx(wav)
    (folder/"sound.json").write_text(json.dumps(dict(audio={**audit.to_dict(), "path": wav.name},
                                                    arrivals=events), indent=2))
    print(audit)
    if not audit.passed:
        raise SystemExit(1)
