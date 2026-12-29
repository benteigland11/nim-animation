"""Check the focus pull, fibre pass, fabric clearance, audio and replay."""
from pathlib import Path
import json
import sys

from PIL import Image
import numpy as np
from spindle_cut import audit_media, build_contact_sheet, check, stereo


def verify(folder):
    replay=folder/"replay"
    for name in ("events.json","steps.json","shutter.json","silk.wav"):
        check((folder/name).read_bytes()==(replay/name).read_bytes(), "Changed replay "+name)
    stills=(0,6,12,18,23,29,32,36,42,44,49,55,60,65,71)
    report,cues,pcm=audit_media(folder,replay,"silk",72,stills,(71,0,44,23),"mix.json",3)
    steps=json.loads((folder/"steps.json").read_text())
    a=np.asarray([row[:6] for row in steps["samples"]])
    check(a.shape==(900,6) and np.array_equal(a[:,0],np.arange(0,144000,160))
          and np.isfinite(a).all() and a[:,3].max()<0.12 and a[:,4].max()<0.0001,"Dynamics")
    check(steps["plantedDrift"]<1e-5,"Sliding boot")
    for i,hit in enumerate(cues["impacts"]):
        estimated=(0.4+i-0.26)*0.525/0.986*96000
        check(hit["id"]=="step" and abs(hit["tick"]-estimated)<2.1,"Heel strike")
    check(np.array_equal(np.array(cues["controls"]["rail"])[:,1],a[:,2])
          and np.all(a[a[:,1]==0,2]==0),"Sliding after release")
    shutter=np.array(json.loads((folder/"shutter.json").read_text()))
    times=[(i,j,2000*i+159*(j-1)) for i in range(72) for j in range(3)]
    check(shutter.shape==(216,13) and np.isfinite(shutter).all()
          and np.array_equal(shutter[:,:3],times),"Exposure times")
    near,far=shutter[:,4],shutter[:,5]
    fraction=(1/shutter[:,3]-1/near)/(1/far-1/near)
    check((far>near).all() and np.max(np.abs(fraction[:21]))<1e-5 and
          np.max(np.abs(fraction[90:]-1))<1e-5 and np.diff(fraction).min()>-1e-5,
          "The rack must start on wool and settle on silk")
    minima=shutter[:,6:].min(axis=0)
    check(np.all(minima>[0.25,0.05,0.2,0.1,0.5,0,0.052]),"Camera, scenery or fabric collision")
    tiles=[]
    ratios={}
    for f in (0,12,29):
        samples=[]
        for path,label in [(folder/"plain","Smooth spheres"),(folder,"Wound wool")]:
            file=path/f"{f:04}.ppm"
            tiles.append((f"{label}    /    {f}",file))
            with Image.open(file) as img:
                samples.append(np.asarray(img,float)[155:485,544:900].mean(axis=2))
        blank,yarn=samples
        check(np.abs(blank-yarn).mean()>3,"Missing yarn")
        ratios[f]=float(np.std(np.diff(yarn,axis=1))/np.std(np.diff(blank,axis=1)))
    check(min(ratios[0],ratios[12])>1.15 and ratios[29]<1.1,"Wool focus contrast")
    build_contact_sheet(tiles,folder/"comparison.png",2,576)
    build_contact_sheet([(f"Frame {f}    /    {f/24:.3f} s",folder/f"view-{f:04}.png")
                          for f in (0,18,29,36,49,71)],folder/"sequence.png",2,560)
    report.update(channel_correlations=stereo(folder,pcm), shutter_samples=len(shutter),
                  focus_m=[shutter[1,3],shutter[91,3]], yarn_crop_gradient_ratio=ratios,
                  min_camera_bench_m=minima[2], min_cloth_bench_m=minima[3], min_hand_cloth_m=minima[6])
    (folder/"verification.json").write_text(json.dumps(report,indent=2)+"\n")
    print("PASS", len(shutter), "exposure samples and",len(a),"sound keys per source")


if __name__=="__main__":
    verify(Path(sys.argv[1]))
