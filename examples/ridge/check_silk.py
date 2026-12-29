"""Audit Silk flight against the render, dynamical states and the 48 kHz master."""
import json
from pathlib import Path
import sys

import numpy as np
from PIL import Image
from scipy.signal import correlate
import soundfile as sf

from verify import audit_media, build_contact_sheet, check
from metrics import compare_display, analyze_sequence, analyze_display


def movement(folder, cues, market=False):
    states, shutter = [np.array(json.loads((folder/(name+".json")).read_text()))
                       for name in ("steps", "shutter")]
    check(states.shape==(961,4) and np.array_equal(states[:,0],np.arange(-9600,144001,160)),
          "Missing preroll, flight or final step")
    n,angle=(3,108) if market else (7,74)
    expected = [(i,j,i*2000+int((2*j+1-n)*2000*angle/(720*n))) for i in range(72) for j in range(n)]
    check(np.array_equal(shutter[:,:3],expected), "Missing shutter samples")
    check(np.isfinite(states).all() and np.isfinite(shutter).all(), "Nonfinite state")
    check(states[:,1].min()>0.002 and shutter[:,3].min()>0.002,"Silk passed through itself")
    check(max(states[:,2].max(), shutter[:,4].max())<0.12,"Excessive strain")
    check(1<states[:,3].max()<15,"Unstable motion")
    bounds={}
    if market:
        check(shutter.shape==(216,7) and min(shutter[:,5])>0.2 and min(shutter[:,6])>0,
              "Camera or fringe clearance")
        bounds=dict(camera_clearance_m=float(shutter[:,5].min()),fringe_clearance_m=float(shutter[:,6].min()))
    tracks={k:np.asarray(v) for k,v in cues["controls"].items()}
    check(set(tracks)=={"gust","pull","lift0","turn0","snap0","lift1","turn1","snap1"},
          "Incomplete sound tracks")
    for name,a in tracks.items():
        check(np.array_equal(a[:,0],np.arange(0,144000,160)) and np.isfinite(a).all() and
              np.ptp(a[:,1])>0.01 and a[:,1].min()>=0 and np.ptp(a[:,3])>0.6,
              "Lost emitter movement or drive for "+name)
    check(np.array_equal(tracks["pull"][:,1],states[60:-1,2]), "Stretch timing")
    for i in ("0","1"):
        check(all(np.array_equal(tracks[k+i][:,2:],tracks["turn"+i][:,2:]) for k in ("snap","lift")),
              "End textures disagree on source position")
    check(np.max(abs(tracks["turn0"][:,2]-tracks["turn1"][:,2]))>(0.32 if market else 0.4), "Collapsed stereo paths")
    snap=tracks["snap0"]
    peak=snap[snap[:,1].argmax()]
    return dict(states=len(states),slices=len(shutter),max_strain=float(states[:,2].max()),
                min_gap_m=float(states[:,1].min()),shutter_min_gap_m=float(shutter[:,3].min()),
                flick_tick=int(peak[0]),arrival=int(peak[0])+round(peak[3]*48000/343),**bounds)


def audit(folder,market=False):
    stills=[0,5,9,12,16,20,22,26,31,35,39,43,47,50,54,60,65,69,71]
    report,cues,pcm=audit_media(folder,folder/"replay","silk",72,stills,(71,0,22,49),"mix.json",0)
    report["motion"]=movement(folder,cues,market)
    rows=[list(map(int,line.split())) for line in (folder/"render.log").read_text().splitlines()]
    check([i for i,_,n in rows if n==(3 if market else 7)]==list(range(72)), "Incomplete render")
    report["render_ms"]=sum(r[1] for r in rows)
    master,rate=sf.read(folder/"silk.wav")
    check(np.corrcoef(master.T)[0,1]<0.999,"Unexpected mono mix")
    centre=report["motion"]["arrival"]
    check(pcm[centre-2400:centre+2400].std()>0.025, "Missing flick")
    for i in (0,1):
        x,y=master[:,i],pcm[:,i]
        lag=int(np.argmax(correlate(y,x))-len(x)+1)
        score=float(np.corrcoef(x,y)[0,1])
        check(abs(lag)<=1 and score>0.97,"Sound drift")
        report[f"channel_{i}"]=dict(lag=lag,correlation=score)
    pairs=[]
    contrast=[]
    for i in (0,16,20,26,31,50,69):
        file=f"{i:04}.ppm"
        off,on=folder/"solid"/file,folder/file
        with Image.open(off) as x, Image.open(on) as y:
            diff=np.abs(np.asarray(x,dtype=float)-np.asarray(y)).mean(axis=2)
        contrast.append(int((diff>4).sum()))
        if i in (0,20,31,69):
            pairs.extend([(f"Solid   /   {i}",off),(f"Woven   /   {i}",on)])
    check(min(contrast)>1000,"Weave missing")
    report["pixels_changed_over_4"]=contrast
    build_contact_sheet(pairs,folder/"weave.png",2,566)
    report["material_delta"]=compare_display(folder/"solid/0020.ppm",folder/"0020.ppm")
    report["closeup"]=analyze_display(folder/"0020.ppm",folder/"0020.lin")
    report["temporal"]=analyze_sequence([folder/f"{i:04}.ppm" for i in (19,20,21)])
    build_contact_sheet([(label,folder/f"view-{i:04}.png") for label,i in
        [("Lift",0),("Twist",12),("Pass",20),("Turn",31),("Flick",60),("Drift",71)]],
        folder/"sequence.png",2,576)
    (folder/"verification.json").write_text(json.dumps(report,indent=2)+"\n")
    print("Verified 72 frames,",report["motion"]["slices"],"shutter samples, 961 states and 144000 stereo samples")


if __name__=="__main__":
    audit(Path(sys.argv[1]),"--market" in sys.argv[2:])
