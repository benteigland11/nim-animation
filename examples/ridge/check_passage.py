"""Verify the uninterrupted descent, the two catches and the encoded take."""
import json
from pathlib import Path
import sys

import numpy as np
from scipy.signal import correlate
import soundfile as sf

from verify import audit_media, build_contact_sheet, check


def physics(folder):
    def read(name):
        return json.loads((folder / (name+".json")).read_text())
    states=np.asarray(read("steps"))
    shutter=np.asarray(read("shutter"))
    check(states.shape==(1561,4) and np.array_equal(states[:,0],np.arange(-9600,240001,160)),
          "Missing physical step")
    ticks=[(i,j,2000*i+200*(j-1)) for i in range(120) for j in range(3)]
    check(shutter.shape==(360,7) and np.array_equal(shutter[:,:3],ticks),"Shutter schedule")
    check(np.isfinite(states).all() and np.isfinite(shutter).all(),"Invalid physical state")
    check(min(states[:,1].min(),shutter[:,3].min())>0.002,"Collapsed fold")
    # This take uses a more elastic impact than the free-flight shot.
    strain=max(states[:,2].max(),shutter[:,4].max())
    check(states[:961,2].max()<0.12 and strain<0.18 and states[:,3].max()<12,"Unstable flight")
    check(shutter[:,5].min()>0.20 and shutter[:,6].min()>0,"Market clearance")
    surface=read("surfaces")
    check([tuple(row[:3]) for row in surface]==ticks[180:],"Missing animal samples")
    gaps=np.array([row[3] for row in surface])
    check(gaps.shape==(180,7) and np.isfinite(gaps).all() and gaps.min()>0,"Animal intersection")
    check(gaps[:,:2].min(0).max()<0.005 and gaps[0,:2].min()>0.1 and gaps[-1,:2].min()>0.18,
          "Missing approach, catch or release")
    contacts=read("touches")
    sheet=read("events")
    impulses=sheet["impacts"]
    check(len(impulses)==2 and all(e["id"]=="catch" and e["impulse"]>0 for e in impulses),
          "Missing catch cue")
    check(max(row[-1] for row in contacts)<0.0001,"Excessive intrusion into collision guards")
    spans=[]
    for i in range(2):
        keys=[tick for tick,counts,_ in contacts if counts[i]]
        check(len(keys)>20 and keys[0]==impulses[i]["tick"],"Catch cue detached from cloth")
        spans.append(dict(first=keys[0],last=keys[-1],steps=len(keys)))
    control=np.array(read("control"))
    check(control.shape==(len(states),3) and np.isfinite(control).all() and
          np.array_equal(control[:,0],states[:,0]),"Control timeline mismatch")
    changed=control[control[:,1]>0]
    check(len(changed)>0 and changed[0,0]==spans[0]["first"] and control[-1,2]>0.25,
          "Flight changed before impact or failed to respond to the horns")
    tracks={k:np.array(v) for k,v in sheet["controls"].items()}
    check(set(tracks)=={"gust","pull","lift0","turn0","snap0","lift1","turn1","snap1",
                        "slide0","slide1","air1","air-1"},"Incomplete sound controls")
    for k,v in tracks.items():
        check(np.isfinite(v).all() and np.array_equal(v[:,0],np.arange(0,240000,160)) and
              np.ptp(v[:,1])>0.01 and v[:,1].min()>=0 and v[:,3].min()>0,"Bad control "+k)
    check(np.array_equal(tracks["pull"][:,1],states[60:-1,2]),"Stretch clock")
    check(np.array_equal(tracks["air1"][:,1],tracks["air-1"][:,1]),"Breath mismatch")
    for i in range(2):
        rub=tracks["slide"+str(i)]
        check(all(spans[i]["first"]<=t<=spans[i]["last"] for t in rub[rub[:,1]>0,0]),
              "Rubbing after separation")
    return dict(first_difference_tick=int(changed[0,0]),final_rms_displacement_m=float(control[-1,2]),
                steps_over_12pct=int(np.sum(states[:,2]>0.12)),states=len(states),shutter_samples=len(ticks),animal_samples=len(gaps),
                max_edge_extension=float(strain),min_fold_m=float(states[:,1].min()),
                min_shutter_fold_m=float(shutter[:,3].min()),camera_bound_m=float(shutter[:,5].min()),
                fringe_to_set_bound_m=float(shutter[:,6].min()),contacts=spans,
                min_gaps_m=dict(zip(["horn0","horn1","face","ear0","ear1","mantle","nose"],
                                    gaps.min(0).tolist())))


def audit(folder):
    motion=physics(folder)
    replay=folder/"replay"
    for name in ("events","steps","shutter","touches","surfaces"):
        f=name+".json"
        check((folder/f).read_bytes()==(replay/f).read_bytes(),"Replay changed "+f)
    rows=[list(map(int,line.split())) for line in (folder/"render.log").read_text().splitlines()]
    check([i for i,_,n in rows if n==3]==list(range(120)),"Render schedule")
    stills=[0,9,16,20,26,31,40,52,59,60,64,71,74,77,80,82,83,84,85,86,87,88,
            89,90,91,92,94,96,98,100,103,106,109,112,115,119]
    report,_,pcm=audit_media(folder,replay,"silk",120,stills,(59,0,31,16,50,119,88,74,96),"mix.json",2)
    master,rate=sf.read(folder/"silk.wav")
    check(rate==48000 and np.corrcoef(master.T)[0,1]<0.999,"Mono or invalid master")
    for i in range(2):
        x,y=master[:,i],pcm[:,i]
        lag=int(np.argmax(correlate(y,x))-len(x)+1)
        score=float(np.corrcoef(x,y)[0,1])
        check(lag==0 and score>0.97,"Decoded sound drift")
        report[f"channel_{i}"]=dict(lag=lag,correlation=score)
    report.update(motion=motion,render_ms=sum(r[1] for r in rows))
    build_contact_sheet([(label,folder/f"view-{i:04}.png") for label,i in
        [("Market",0),("Over the edge",31),("Descent",74),("Catch",88),("Release",98),("After",119)]],
        folder/"sequence.png",2,608)
    (folder/"verification.json").write_text(json.dumps(report,indent=2)+"\n")
    print("Verified 120 frames, 360 shutter samples, 1561 states, two contacts and 240000 stereo samples")


if __name__=="__main__":
    audit(Path(sys.argv[1]))
