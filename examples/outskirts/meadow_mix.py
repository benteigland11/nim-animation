"""Mix the walking, cloth and breath from the uninterrupted prairie clock."""
import argparse
from pathlib import Path
import json
import sys

import numpy as np
import soundfile as sf
from scipy import signal
from scipy.ndimage import gaussian_filter1d

here = Path(__file__).resolve().parent
root = here.parents[1]
dept = root / ".cartograph/departments/sound-design"
sys.path[:0] = [str(root / "src/sculpt"), str(dept)]
from foley import Stage
from validate import audit_sfx
import dsp

sr = dsp.SR
sources = here / "under_tree"


def read(path):
    x, rate = sf.read(path, always_2d=True)
    assert rate == sr
    return x.T


def source(duration):
    x = read(next((sources / "meadow").glob(f"*-{duration}s-*.wav")))
    assert x.shape == (2, round(sr*duration))
    return x


def select(x, lo, hi):
    return signal.sosfiltfilt(signal.butter(3, [lo, hi], fs=sr, btype="band", output="sos"), x)


def level(x, rms):
    return x * (rms / np.sqrt(np.mean(x**2)))


def atom(x, start, end, speed):
    y = x[round(sr*start):round(sr*end)]
    z = np.interp(np.arange(0, len(y), speed), np.arange(len(y)), y)
    return dsp.apply_edge_fades(np.stack([z, z]), 6, 38)[0]


def dry_chuckle():
    dry = select(source(2.1).mean(axis=0)[:int(.95*sr)], 92, 11400)
    return dsp.apply_edge_fades(np.stack([dry,dry]),7,155)[0]


def render(work, waltz=False):
    sheet = json.loads((work / "events.json").read_text())
    n = sheet["samples"]
    contacts = [e for e in sheet["impacts"] if e["id"] == "grass"]
    assert len(contacts) == 24 and all(e["impulse"] > 0 for e in contacts)
    rng = np.random.default_rng(481)
    # Keep the field continuous. Leave space for the chuckle in the birdsong.
    y = select(source(10), 120, 12400)
    wind = select(read(next(sources.glob("*-10s-*.wav"))), 85, 3800)
    t = np.arange(n)/sr
    breeze = np.interp(t, [0,1.6,3.3,4.9,6.1,7.2,8.3,10],
                       [.82,1.02,.72,.89,.80,.78,1.02,.8])
    # Keep the far canopy soft. Preserve the narrow, changing calls above
    # the foliage by extracting only their excess over the local noise floor.
    freq, time, bins = signal.stft(y, sr, nperseg=2048, noverlap=1536, axis=-1)
    floor = np.median(abs(bins), axis=-1, keepdims=True)
    presence = np.clip((abs(bins)/(floor+1e-9)-2)/4, 0, 1)
    presence[:, freq<1700] = 0
    presence = gaussian_filter1d(presence, 1.5, axis=1)
    presence = gaussian_filter1d(presence, 1.6, axis=2)
    _, calls = signal.istft(bins*presence, sr, nperseg=2048, noverlap=1536)
    field = (level(select(y,115,1850 if waltz else 4650), .015) + level(wind,.011))*breeze
    field += level(calls[:,:n], .0026 if waltz else .0048)

    foot = Stage(sheet)
    steps = source(4.6).mean(axis=0)
    # Each hit has a low pressure component and a much longer brush of grass.
    def plant(event, i):
        attack = [.173, 1.833, 3.68][i % 3]
        scuff = [1.21, 2.64, 3.06][(i+i//3) % 3]
        speed = rng.uniform(.80, 1.08)
        contact = atom(steps,attack,attack+.22,speed)
        rustle = atom(steps,scuff,scuff+.27,rng.uniform(.84,1.09))
        out = np.zeros(round(sr*.38))
        press = np.clip(event["impulse"]/17,.33,1.6)
        # Keep the close-perspective pivot in proportion to the travelling steps.
        close = np.clip((event["distance"]-1.25)/2, 0, 1)
        out[:len(contact)] += level(select(contact,72,1300+620*press),.046)*press**.52
        out[420:420+len(rustle)] += level(select(rustle,380,4950),.027)*rng.uniform(.64,1.12)
        return out*(.52+.48*close)
    foot.impacts("grass",plant,reflections=[(.92,-.21,.081),(1.47,.3,.043)])

    # Overlapping cloth grains move with the off-centre point on the hem.
    cloth = Stage(sheet)
    fabric = read(dept / "foley_lib/cafe/cloth_brush_soft.wav").mean(axis=0)
    folds = np.zeros(n)
    k = 0
    while k < n:
        grain = atom(fabric,rng.uniform(.018,.09),.32,rng.uniform(.29,.55))
        grain *= np.hanning(len(grain))
        count = min(len(grain),n-k)
        folds[k:k+count] += grain[:count]
        k += int(sr*rng.uniform(.096,.21))
    keys = sheet["controls"]["hem"]
    for j, values in enumerate(np.array(keys).T[1:],1):
        for row, value in zip(keys,gaussian_filter1d(values, 3 if j==1 else 7)):
            row[j] = value
    cloth.texture("hem",level(select(folds,250,4280),.016),
                  lambda v: min(v,2)**1.4, travel=True)

    laugh = Stage(sheet)
    stem = work / "chuckle.wav"
    dry = read(stem)[0] if stem.exists() else dry_chuckle()
    laugh.impacts("chuckle",lambda e,i: dry*1.46,
                  reflections=[(.52,.19,.145),(.96,-.22,.081)])
    # Keep the landing cues for review. Mute the whole shoe bus in the
    # wide shot, including the grass scuffs and reflected impacts.
    movement = cloth.mix.audio if waltz else foot.mix.audio + cloth.mix.audio
    duck = np.interp(t,[0,5.6,5.96,6.55,7.0,10],[1,1,.34,.34,1,1])
    if waltz:
        # The score stays in stereo as the camera travels. Ride down the
        # strings under his reaction, keeping the quieter second breath clear.
        score_path, = (sources / "waltz").glob("*.wav")
        score = read(score_path)
        assert score.shape == (2, n)
        cue = laugh.arrivals[0]["arrival"] / sr
        ride = np.interp(t-cue, [-.58, .10, .66, 1.35], [1, .65, .65, 1])
        music = dsp.apply_edge_fades(level(score, .041), 90, 730)
        mix = .68*field + .93*duck*movement + 1.65*laugh.mix.audio + music*ride
    else:
        mix = field + duck*movement + laugh.mix.audio
    master = dsp.master_sfx(mix,target_lufs=-18.5,max_peak_db=-2,comp_threshold_db=-17,comp_ratio=2)
    path = dsp.save_wav(work / "meadow.wav",dsp.apply_edge_fades(master,135,460))
    report = audit_sfx(path)
    print(report)
    if not report.passed:
        raise ValueError(report.warnings)
    (work / "mix.json").write_text(json.dumps(dict(
        audio={**report.to_dict(),"path":path.name},
        mutedImpacts=["grass"] if waltz else [],
        arrivals=sorted(foot.arrivals+laugh.arrivals,key=lambda e:e["arrival"])),indent=2)+"\n")


if __name__=="__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("work", type=Path)
    parser.add_argument("--waltz", action="store_true", help="Mix the continuous take with its chamber score")
    parser.add_argument("--prepare-chuckle", action="store_true", help="Print the dry mono cue for Nim and the final dub")
    args = parser.parse_args()
    if args.prepare_chuckle:
        sf.write(args.work / "chuckle.wav", dry_chuckle(), sr, subtype="PCM_16")
    else:
        render(args.work, args.waltz)
