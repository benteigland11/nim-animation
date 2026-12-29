"""Produce the wind, tide, sleeve, glass and answering signal from Sculpt cues."""
import json
from pathlib import Path
import sys

import numpy as np

root = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(root / "src/sculpt"))
sys.path.insert(0, str(root / ".cartograph/departments/sound-design"))
from foley import Stage
import dsp
from validate import audit_sfx


def mix(sheet):
    stage = Stage(sheet)
    rng = np.random.default_rng(73004)
    duration = sheet["samples"] / sheet["rate"]
    t = np.arange(sheet["samples"]) / sheet["rate"]

    def air(lo, hi):
        return dsp.band_noise(duration, lo, hi, rng)

    # Separate breakers along the coast. Foam trails the low rolling front.
    shared = air(53, 185)
    for ch in range(2):
        front = 0.35 + 0.65 * np.sin(0.65*t + 0.24*ch + 0.55*np.sin(0.97*t))**4
        foam = 0.25 + 0.75 * np.sin(0.65*t - 0.48 + 0.19*ch + 0.42*np.sin(0.97*t))**4
        wind = 0.068 * (0.69 + 0.26*np.sin(1.06*t) + 0.18*np.sin(2.56*t))
        stage.mix.audio[ch] += (0.11*shared + 0.094*air(72, 374))*front
        stage.mix.audio[ch] += (0.05*air(410, 1450) + 0.031*air(1850, 6450))*foam
        stage.mix.audio[ch] += (0.47*shared + 0.72*air(123, 455) + 0.19*air(780, 1110))*wind

    wool = dsp.foley_grain_cloud(["shaker-lo-a.wav", "shaker-lo-b.wav", "cabasa-b.wav"],
                                 duration, 125, (0.29, 0.65), (0.021, 0.091), rng, 310, 5900)
    stage.texture("wool", wool, lambda v: min(v, 1.2)**0.86 * 0.21)

    def contact(event, _):
        scale = event["impulse"] / 0.011
        contact = event["id"] == "touch"
        body = dsp.modal_strike(1.85, [418, 781, 1527, 2590, 3612, 4880],
                                [0.13, 0.37, 0.23, 0.14, 0.10, 0.047],
                                [0.09, 0.32, 0.19, 0.11, 0.088, 0.06],
                                cluster_spread=0.003, rng=rng)
        attack = dsp.band_noise(0.08, 140, 1300 if contact else 3800, rng)
        body[:len(attack)] += 0.42*attack*np.exp(-np.arange(len(attack))/540)
        if contact:
            body *= np.exp(-np.arange(len(body))/1800)
        return body * scale * 0.69

    for name in ("touch", "release"):
        stage.impacts(name, contact, [(2.4, -0.4, 0.21), (5.7, 0.61, 0.13), (11.1, 0.14, 0.07)])

    # Air resonating inside the lamp and a broader distant response over the bay.
    glass = air(282, 296)*0.39 + air(585, 608)*0.24 + air(1624, 1646)*0.12 + air(195, 715)*0.23
    stage.texture("glass", glass, lambda v: 0.077*v)
    distant = air(102, 124)*0.71 + air(215, 232)*0.49 + air(332, 415)*0.19
    stage.texture("reply", distant, lambda v: 0.13*v, travel=True)
    total = dsp.master_sfx(stage.mix.audio, target_lufs=-20, max_peak_db=-2.5)
    return dsp.apply_edge_fades(total, 220, 720), stage.arrivals


if __name__ == "__main__":
    folder = Path(sys.argv[1])
    sheet = json.loads((folder / "events.json").read_text())
    assert [x["id"] for x in sheet["impacts"]] == ["touch", "release"]
    samples, arrivals = mix(sheet)
    assert samples.shape == (2, sheet["samples"])
    wav = dsp.save_wav(folder / "surf.wav", samples)
    audit = audit_sfx(wav)
    print(audit)
    report = dict(audio={**audit.to_dict(), "path": wav.name}, arrivals=arrivals)
    (folder / "sound.json").write_text(json.dumps(report, indent=2))
    if not audit.passed:
        raise SystemExit(1)
