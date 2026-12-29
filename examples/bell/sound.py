"""Motion-driven terrace ambience. No music or external services."""
from pathlib import Path
import json
import sys

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "src/sculpt"))
sys.path.insert(0, str(ROOT / ".cartograph/departments/sound-design"))
from foley import Stage
import dsp
import review
from validate import audit_sfx


def ring(event, index):
    # Closely spaced pairs on the asymmetric casting beat against one another.
    rng = np.random.default_rng(1304 + event["tick"])
    strength = event["impulse"] / 0.0075
    modes = dsp.modal_strike(3.8, [543, 1087, 1425, 2142, 2937, 4042, 5548],
                            [0.38, 0.52, 0.24, 0.38, 0.18, 0.13, 0.065],
                            [0.84, 0.68, 0.45, 0.37, 0.25, 0.17, 0.10],
                            cluster_spread=0.0026, rng=rng)
    transient = dsp.foley_sample(f"triangle-mtd-rr{1+index%3}.wav", pitch=0.68+0.035*strength,
                                 dur_s=0.24, hp_hz=200, lp_hz=12600)
    modes[:transient.shape[1]] += 0.44 * transient.mean(axis=0)
    modes[-2400:] *= np.linspace(1, 0, 2400)
    return modes * (0.91 * strength**0.82)


def mix(sheet):
    stage = Stage(sheet)
    seconds = sheet["samples"] / sheet["rate"]
    rng = np.random.default_rng(9723)
    # Early reflections from floor and side walls. Later diffuse returns from the valley.
    paths = [(1.3, -0.31, 0.49), (3.7, 0.72, 0.51), (6.3, -0.8, 0.39)]
    paths += [(rng.uniform(8, 82), rng.uniform(-1, 1), rng.uniform(0.14, 0.51)) for _ in range(54)]
    stage.impacts("bronze", ring, paths)
    # Close weave crackle follows measured tip speed, not the soundtrack clock.
    fabric = dsp.foley_grain_cloud(["shaker-lo-a.wav", "shaker-lo-b.wav", "cabasa-b.wav"],
                                   seconds, 107, (0.32, 0.71), (0.018, 0.09), rng, 470, 8800)
    stage.texture("silk", fabric, lambda v: 0.024 + min(v, 3.2)**1.34 * 0.092)
    def breeze():
        return (dsp.band_noise(seconds, 70, 265, rng)*0.66 +
                dsp.band_noise(seconds, 280, 840, rng)*0.33 +
                dsp.band_noise(seconds, 1210, 4350, rng)*0.11)
    shared = breeze()
    wind = np.stack([shared + breeze()*0.74 for _ in range(2)])
    stage.texture("wind", wind, lambda v: 0.086+0.035*v)
    leaves = dsp.foley_grain_cloud(["shaker-a.wav", "cabasa-a.wav"], seconds,
                                   94, (0.43, 0.95), (0.04, 0.14), rng, 1250, 9600)
    stage.texture("wind", leaves, lambda v: 0.018+0.013*v)
    master = dsp.master_sfx(stage.mix.audio, target_lufs=-19.5, max_peak_db=-2.3)
    return dsp.apply_edge_fades(master, 75, 390), stage.arrivals


if __name__ == "__main__":
    dest = Path(sys.argv[1])
    samples, arrivals = mix(json.loads((dest / "events.json").read_text()))
    wav = dsp.save_wav(dest / "bell.wav", samples)
    audit = audit_sfx(wav)
    report = dict(audio={**audit.to_dict(), "path": wav.name}, arrivals=arrivals)
    (dest / "audit.json").write_text(json.dumps(report, indent=2))
    variant = review.CueVariant("Terrace", wav.name, audit, review.compute_peaks(wav))
    cue = review.CueGroup("bell", "Evening wind", "Outdoor", "Air", False,
                          "Contact-driven bronze, silk, leaves and wind.", [variant])
    review.build_audition_bench([cue], dest, "Evening wind")
    print(audit)
    if not audit.passed:
        raise SystemExit(1)
