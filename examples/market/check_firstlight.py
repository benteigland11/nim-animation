"""Verify simulated release, walking, stereo cue timing and shuffled replays."""
import json
from pathlib import Path
import sys

import numpy as np
from PIL import Image
import soundfile as sf

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/"ridge"))
from verify import audit_media, build_contact_sheet, check


def verify(folder):
    stills = (0, 6, 12, 22, 32, 38, 42, 47, 48, 54, 60, 67, 72, 83, 95)
    report, cues, pcm = audit_media(folder, folder/"replay", "silk", 96, stills,
                                    (95, 0, 42, 67), "mix.json", 4)
    steps = json.loads((folder/"steps.json").read_text())
    a = np.asarray(steps["samples"])
    b = np.asarray(json.loads((folder/"shutter.json").read_text()))
    check(a.shape == (1351, 5) and np.isfinite(a).all() and
          np.array_equal(a[:,0], np.arange(-24000,192001,160)), "Solver coverage")
    expected = [(i,j,2000*i+177*(j-1)) for i in range(96) for j in range(3)]
    check(b.shape == (288, 7) and np.isfinite(b).all() and
          np.array_equal(b[:,:3], expected), "Shutter coverage")
    check(steps["plantedDrift"] < 1e-5, "Sliding feet")
    check(a[:,3].max() < 0.12 and a[:,4].max() < 0.0001, "Strain or penetration")
    check(b[:,3].min() > 0.001 and b[:,4].min() > 0.002 and
          np.min(b[:,5:]) > 0.05, "Rail, fold, camera or scenery clearance")
    visible = a[150:-1]
    last = int(visible[visible[:,1] > 0,0][-1])
    check(visible[0,1] > 0 and 92000 < last < 98000 and b[-1,3] > 3, "Release")
    controls = {k:np.asarray(v) for k,v in cues["controls"].items()}
    check(set(controls) == {"gust","pull","lift0","lift1","turn0","turn1","snap0","snap1","rail"},
          "Missing texture")
    for k, v in controls.items():
        check(np.array_equal(v[:,0],visible[:,0]) and np.isfinite(v).all() and
              np.ptp(v[:,1]) > 0.01 and np.all(v[:,1] >= 0), k)
    check(np.array_equal(controls["rail"][:,1],visible[:,2]) and
          np.all(visible[visible[:,1] == 0,2] == 0), "Rail sound without contact")
    check(np.array_equal(controls["pull"][:,1],visible[:,3]), "Strain sound timing")
    for i, e in enumerate(cues["impacts"]):
        sample = (0.4+i-0.26)*0.525/0.986*96000
        check(e["id"] == "step" and abs(e["tick"]-sample) < 2.1 and e["impulse"] > 0,
              "Heel strike timing")
    wav, _ = sf.read(folder/"silk.wav")
    channels = [float(np.corrcoef(a,b)[0,1]) for a,b in zip(wav.T, pcm.T)]
    check(min(channels) > 0.99 and np.std(pcm[:,0]-pcm[:,1]) > 0.001, "Stereo encoding")
    tiles = []
    for f in (0,12,38):
        for path,label in [(folder/"empty","Empty"), (folder,"With actors")]:
            image = path/f"{f:04}.ppm"
            tiles.append((f"{label}    /    {f}", image))
        with Image.open(tiles[-2][1]) as empty, Image.open(tiles[-1][1]) as cast:
            check(np.abs(np.asarray(cast).astype(float)-np.asarray(empty)).mean()>0.3, "Missing cast")
    build_contact_sheet(tiles, folder/"actors.png", 2, 570)
    build_contact_sheet([(f"Frame {f}   /   {f/24:.3f} s",folder/f"view-{f:04}.png")
                         for f in (0,32,47,54,72,95)], folder/"sequence.png",2,536)
    report.update(last_rail_tick=last, max_strain=a[:,3].max(), planted_drift_m=steps["plantedDrift"],
                  min_rail_m=b[:,3].min(), min_fold_m=b[:,4].min(), min_camera_m=b[:,5].min(),
                  min_scenery_m=b[:,6].min(), channel_correlations=channels, shutter_samples=len(b))
    (folder/"verification.json").write_text(json.dumps(report,indent=2)+"\n")
    print("PASS", len(b), "shutter samples, last rail contact", last/48000, "s")


if __name__ == "__main__":
    verify(Path(sys.argv[1]))
