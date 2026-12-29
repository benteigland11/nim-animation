"""Crosswind. Nonmusical 48 kHz foley with two moving hems and horn contacts."""
from pathlib import Path
import json
import sys
import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "src/sculpt"))
sys.path.insert(0, str(ROOT / ".cartograph/departments/sound-design"))
from foley import Stage
from validate import audit_sfx
import dsp


def catch(event, index):
    # Small damped click under a wider slap of the silk.
    rng = np.random.default_rng(781 + event["tick"])
    pitch = (0.87, 1.13, 0.96)[index % 3]
    vox = dsp.modal_strike(0.17, np.array([121, 204, 517, 891, 1708])*pitch,
                           [0.28, 0.94, 0.67, 0.38, 0.17],
                           [0.030, 0.023, 0.015, 0.012, 0.006], rng=rng)
    vox *= 0.048
    grain = dsp.foley_sample("conga-mut-rr1.wav",pitch=pitch*0.66,dur_s=0.078,
                             hp_hz=129,lp_hz=2310).mean(axis=0)
    vox[:len(grain)] += 0.115*grain
    t = np.arange(len(vox))/48000
    snap = dsp.band_noise(0.17, 219, 2810, rng) + 0.42*dsp.band_noise(0.17, 2500, 6470, rng)
    vox += snap*(1-np.exp(-t*920))*np.exp(-t*33)
    return vox * 0.21*(event["impulse"]/0.002)**0.58


def mix(sheet):
    stage = Stage(sheet)
    rng = np.random.default_rng(64315)
    duration = sheet["samples"]/48000
    def air(lo, hi):
        return dsp.band_noise(duration, lo, hi, rng)
    def weave(low, high, pitch):
        return dsp.foley_grain_cloud(["shaker-lo-b.wav", "cabasa-a.wav", "shaker-lo-a.wav"],
                                     duration, 156, pitch,(0.015,0.071),rng,low,high)
    # Two correlated outdoor air beds, with a gust keyed to the guard hairs.
    base = 0.85*air(63, 205) + 0.24*air(345, 826)
    wind = np.stack([base + 0.6*air(85,212) + 0.19*air(945,2126) for _ in range(2)])
    stage.texture("coat", wind, lambda v: 0.092+0.119*v)
    stage.texture("ear",weave(650, 6530, (0.43,0.67)),lambda v:0.13*v,travel=True)
    for side in ("0","1"):
        cloth = weave(449, 7270, (0.38,0.75))
        cloth += air(207,834)*0.48 + air(1524,3800)*0.36
        stage.texture("hem"+side,cloth,lambda v:0.038*v**1.35,travel=True)
        scrape = weave(786, 7492, (0.58,0.89)) + 0.43*air(2160,4313)
        stage.texture("slide"+side,scrape,lambda v:0.078*v**0.73,travel=True)
    snap = air(121, 344) + 0.34*air(485, 1220)
    stage.texture("strain",snap,lambda v:0.24*(v/0.1)**2.4,travel=True)
    stage.impacts("catch",catch,[(5.8,-0.23,0.14),(23.5,0.41,0.058)])
    # Sliding layers contribute short, dry high-frequency strokes.
    layers = weave(1150, 9000, (0.55, 0.96)) + 0.30*air(2400, 7800)
    stage.texture("folds", layers, lambda v: 0.33*v**0.68, travel=True)
    if "air1" in sheet["controls"]:
        from sound import nasal_breath
        nasal_breath(stage, air, sheet["rate"], level=0.244)
    pcm = dsp.master_sfx(stage.mix.audio,target_lufs=-21.5,comp_threshold_db=-16,
                         comp_ratio=1.8,max_peak_db=-2.3)
    return dsp.apply_edge_fades(pcm,66,184),stage.arrivals


if __name__ == "__main__":
    dest=Path(sys.argv[1])
    samples,arrivals=mix(json.loads((dest/"events.json").read_text()))
    wav=dsp.save_wav(dest/"crosswind.wav",samples)
    audit=audit_sfx(wav)
    report={"audio":{**audit.to_dict(),"path":wav.name},"arrivals":arrivals}
    (dest/"mix.json").write_text(json.dumps(report,indent=2))
    print(report)
    if not audit.passed:
        raise SystemExit(1)
