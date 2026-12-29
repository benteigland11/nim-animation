"""Verify release, descent, impact, release, breath and the encoded take."""
import json
from pathlib import Path
import sys

import numpy as np
import soundfile as sf
from PIL import Image
from scipy.signal import correlate

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/"ridge"))
from verify import audit_media, build_contact_sheet, check


def dynamics(folder, *, hook=False):
    def read(name):
        path = folder/(name+".json")
        check(path.read_bytes() == (folder/"replay"/path.name).read_bytes(), "Replay changed "+name)
        return json.loads(path.read_text())

    steps = read("steps")
    states = np.asarray(steps["samples"])
    clock = np.arange(-24000,480001,160)
    check(states.shape == (3151,11) and np.array_equal(states[:,0],clock)
          and np.isfinite(states).all(), "Fixed steps")
    check(steps["plantedDrift"] < 1e-5, "Sliding boot")
    check(states[:,3].max()<0.12 and states[:,4].max()<0.00015, "Extension or proxy intrusion")
    check(states[:,8].min()>0.002 and states[:,9].max()<0.02 and states[:,10].max()<12,
          "Fold collapse or discontinuous motion")
    visible = states[150:-1]
    contact = visible[visible[:,1]>0,0]
    check(contact[0]==0 and 92000<contact[-1]<98000 and
          np.all(visible[visible[:,1]==0,2]==0), "Rail release")
    reference = np.asarray(read("control"))
    check(reference.shape == (3151,3) and np.isfinite(reference).all() and
          np.array_equal(reference[:,0],clock), "Control timeline")
    changed = reference[reference[:,1]>0]
    check(len(changed)>0 and reference[-1,2]>1, "Missing physical response")
    first = int(changed[0,0])
    check(first==states[states[:,5:8].sum(axis=1)>0,0][0], "Control changed before first strike")
    cues = read("events")
    impulses = cues["impacts"]
    check([e["id"] for e in impulses]==["step"]*4+["catch"]*2 and
          all(e["impulse"]>0 for e in impulses), "Footfall or horn cue")
    for i in range(4):
        sample = (0.4+i-0.26)*0.525/0.986*96000
        check(abs(impulses[i]["tick"]-sample)<2.1, "Gait clock")
    tracks = {k:np.asarray(v) for k,v in cues["controls"].items()}
    extra = {"ear"} if hook else set()
    check(set(tracks)==extra | {"rail","pull","gust","air1","air-1","turn0","turn1","lift0","lift1",
                       "snap0","snap1","slide0","slide1"}, "Incomplete controls")
    for name,v in tracks.items():
        check(np.array_equal(v[:,0],visible[:,0]) and np.isfinite(v).all() and
              np.ptp(v[:,1])>0.01 and v[:,1].min()>=0 and v[:,3].min()>0, name)
    check(np.array_equal(tracks["rail"][:,1],visible[:,2]) and
          np.array_equal(tracks["pull"][:,1],visible[:,3]), "Friction or stretch clock")
    check(np.array_equal(tracks["air1"][:,1],tracks["air-1"][:,1]), "Breath drive")
    horns = []
    for i in (0,1):
        active = states[states[:,5+i]>0,0]
        check(len(active)>35 and active[0]==impulses[4+i]["tick"], "Strike onset")
        rub = tracks["slide"+str(i)]
        check(all(active[0]<=k<=active[-1] for k in rub[rub[:,1]>0,0]),"Scrape outside contact")
        horns.append(dict(first=int(active[0]),last=int(active[-1]),active_steps=len(active)))
    check(first==horns[0]["first"] and first>contact[-1], "Contact order")
    reaction = {}
    if hook:
        strike = read("cue")["strike"]
        ear = tracks["ear"]
        first_motion = int(ear[ear[:,1]>0,0][0])
        air = tracks["air1"]
        exhale = int(air[air[:,1].argmax(),0])
        check(strike == first and 0 < first_motion-strike < 4800 and
              max(h["last"] for h in horns) < exhale < 480000, "Premature or missing reaction")
        both = np.count_nonzero((states[:,5]>0) & (states[:,6]>0))
        check(both >= 75, "Expected at least 250 ms of simultaneous contact")
        reaction = dict(ear_onset=first_motion, exhale_peak=exhale, shared_steps=both)
    shutter = read("shutter")
    actual = np.array([row[:7] for row in shutter])
    ticks = [(i,j,i*2000+(j-1)*177) for i in range(240) for j in range(3)]
    check(np.array_equal(actual[:,:3],ticks) and np.isfinite(actual).all(), "Exposure coverage")
    gaps = actual[:,3:].min(0)
    check(np.all(gaps>[0.001,0.002,0.20,0.05]), "Rail, folds, camera or terrace collision")
    bounds = np.array([row[7] for row in shutter])
    held = bounds[actual[:,2]<=max(h["last"] for h in horns)]
    check(np.isfinite(bounds).all() and held.min()>0 and held.max()<1 and
          np.all(bounds[-1,3]<0), "Lost cloth before release or missing exit")
    skin = read("surfaces")
    check([tuple(row[:3]) for row in skin]==[t for t in ticks if t[2]>=314000], "Animal coverage")
    body = np.array([row[3] for row in skin])
    check(np.isfinite(body).all() and body.shape[1]==7 and body.min()>0 and
          body[:,:2].min(0).max()<0.005 and body[-1,:2].min()>0.2, "Catch or clearance")
    return dict(**reaction,rail_last_tick=int(contact[-1]),first_difference_tick=first,horns=horns,
                final_rms_displacement_m=reference[-1,2],solver_states=len(clock),
                max_edge_extension=states[:,3].max(),max_motion_per_step_m=states[:,9].max(),
                min_step_fold_m=states[:,8].min(),shutter_samples=len(actual),animal_samples=len(skin),
                min_frame_margin_fraction=min(held.min(),1-held.max()),
                min_shutter_clearances_m=dict(zip(["rail","fold","camera","scenery","horn0","horn1",
                    "face","ear0","ear1","mantle","nose"],[*gaps,*body.min(0)])))


def audit(folder):
    motion = dynamics(folder)
    stills = [0,16,32,40,47,48,56,68,86,96,108,119,128,134,135,145,156,157,168,
              177,186,190,194,196,197,198,200,202,203,206,209,211,212,217,220,225,230,233,239]
    report,_,pcm = audit_media(folder,folder/"replay","silk",240,stills,
                               (239,0,196,47,144,203,135,188,91),"mix.json",6)
    master,rate = sf.read(folder/"silk.wav")
    check(rate==48000 and np.corrcoef(master.T)[0,1]<0.999, "Stereo master")
    for i in range(2):
        x,y = master[:,i],pcm[:,i]
        lag = int(np.argmax(correlate(y,x))-len(x)+1)
        score = float(np.corrcoef(x,y)[0,1])
        check(lag==0 and score>0.98, "Channel drift")
        report[f"channel_{i}"] = dict(lag=lag,correlation=score)
    rows = [list(map(int,row.split())) for row in (folder/"render.log").read_text().splitlines()]
    check([i for i,_,n in rows if n==3]==list(range(240)), "Missing render")
    report.update(motion=motion,render_ms=sum(t for _,t,_ in rows))
    # Keep the camera on the contact take for both pictures. Before the
    # impact even the last shutter sample should be identical.
    tiles = []
    deltas = {}
    for f in (196,203,211,217):
        plain = folder/"free"/f"{f:04}.ppm"
        actual = folder/f"{f:04}.ppm"
        with Image.open(plain) as a, Image.open(actual) as b:
            diff = np.abs(np.asarray(a).astype(float)-np.asarray(b))
        if f==196:
            check(diff.max()==0 and plain.with_suffix(".lin").read_bytes()==
                  actual.with_suffix(".lin").read_bytes(), "Control drift before impact")
        else:
            check(diff.mean()>0.4, "No visible effect from contact")
        deltas[f] = float(diff.mean())
        tiles.extend([(f"No animal collisions    /    {f}",plain),
                      (f"With collisions    /    {f}",actual)])
    report["control_frame_mae"] = deltas
    build_contact_sheet(tiles,folder/"control.png",2,552)
    for name,frames in [("sequence",[0,40,56,86,119,145,177,197,203,211,220,239]),
                        ("contact",[190,196,197,198,200,202,203,206,209,211,212,217])]:
        build_contact_sheet([(f"{i}    /    {i/24:.3f} s",folder/f"view-{i:04}.png") for i in frames],
                            folder/(name+".png"),3,496)
    (folder/"verification.json").write_text(json.dumps(report,indent=2)+"\n")
    print("PASS", report["frames"], "frames,",motion["shutter_samples"],"exposures,",motion["horns"])


if __name__ == "__main__":
    audit(Path(sys.argv[1]))
