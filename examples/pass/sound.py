"""Air and primary-feather sound for the pass. No music or external services."""
import json
from pathlib import Path
import sys

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "src/sculpt"))
sys.path.insert(0, str(ROOT / ".cartograph/departments/sound-design"))
import dsp
from foley import Stage
import review
from validate import audit_sfx


def mix(sheet):
    bus = Stage(sheet)
    rng = np.random.default_rng(834)
    duration = sheet["samples"] / sheet["rate"]

    def noise(lo, hi):
        return dsp.band_noise(duration, lo, hi, rng)

    # The valley carries a broad low wind and two diffuse turbulent side fields.
    base = noise(53, 192) + 0.68*noise(222, 435) + 0.23*noise(440, 1450)
    air = np.stack([base + 0.84*noise(105, 532) + 0.24*noise(1450, 4360) for _ in range(2)])
    bus.texture("air", air, lambda v: 0.045*v**1.25)
    # Separate turbulent bursts at each tip. Apply travel after modulation
    # so even a rapid change in the wing's direction reaches the listener late.
    for name in ("wing-1", "wing1"):
        flutter = dsp.foley_grain_cloud(["shaker-lo-a.wav", "shaker-lo-b.wav", "cabasa-b.wav"],
                                       duration, 187, (0.27, 0.54), (0.018, 0.065), rng, 250, 6700)
        wash = noise(103, 223)*0.62 + noise(202, 452)*0.88 + noise(375, 1210)*0.66
        brush = noise(1180, 4860)*0.33 + flutter.mean(axis=0)*0.78
        bus.texture(name, wash, lambda v: 0.52*(v/7)**1.58, travel=True)
        bus.texture(name, brush, lambda v: 0.54*(v/7)**1.08, travel=True)
    stereo = dsp.master_sfx(bus.mix.audio, target_lufs=-21, max_peak_db=-2.4)
    return dsp.apply_edge_fades(stereo, 200, 380)


if __name__ == "__main__":
    out = Path(sys.argv[1])
    audio = mix(json.loads((out/"events.json").read_text()))
    wav = dsp.save_wav(out/"flight.wav", audio)
    audit = audit_sfx(wav)
    print(audit)
    (out/"audio.json").write_text(json.dumps({**audit.to_dict(), "path":wav.name}, indent=2))
    variant = review.CueVariant("Flight", wav.name, audit, review.compute_peaks(wav))
    cue = review.CueGroup("flight", "Over the pass", "Outdoor", "Air", False,
                          "Mountain wind and individual wing strokes.", [variant])
    review.build_audition_bench([cue], out, "Over the pass")
    if not audit.passed:
        raise SystemExit(1)
