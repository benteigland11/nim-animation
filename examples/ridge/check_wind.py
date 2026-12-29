"""Crosswind playback, surface clearance and event checks."""
from pathlib import Path
import json
import sys
import numpy as np
from PIL import Image
from verify import audit_media, build_contact_sheet, check


def inspect_contacts(folder, cues):
    motion = json.loads((folder/"motion.json").read_text())
    rows = np.asarray(motion.pop("contacts"),dtype=int)
    check(rows.shape[1]==3 and np.all(np.diff(rows[:,0])>0), "Contact timeline")
    check(motion["maxOverlap"]<0.0001 and motion["maxExtension"]<0.12, "Solver stability")
    for i, event in enumerate(cues["impacts"]):
        touches = rows[rows[:,i+1]>0,0]
        check(len(touches)==motion["counts"][i] and len(touches)>250, "Short or missing catch")
        check(event["id"]=="catch" and event["impulse"]>0 and
              event["tick"]==motion["first"][i]==touches[0], "Mistimed catch")
        check(motion["last"][i]==touches[-1] and 70000<touches[-1]<98000, "Missed release")
        slip = np.asarray(cues["controls"]["slide"+str(i)])
        active = np.isin(slip[:,0],touches)
        check(slip[active,1].max()>0.5 and np.all(slip[~active,1]==0), "Slip without contact")
        hem = np.asarray(cues["controls"]["hem"+str(i)])
        check(np.ptp(hem[:,2])>0.2 and np.ptp(hem[:,3])>0.2, "Hem emitter lost its motion")
    gaps = json.loads((folder/"gaps.json").read_text())
    layers = np.asarray(motion.pop("layers"))
    sound = np.asarray(cues["controls"]["folds"])
    check(layers.shape==(1501,4) and np.isfinite(layers).all() and
          np.array_equal(layers[:,0],np.arange(0,120001,80)), "Incomplete fold coverage")
    check(layers[:,1].min()>0.002 and min(g["foldGap"] for g in gaps)>0.002 and
          all(g["crossings"]==0 for g in gaps), "Sheet crossed or collapsed")
    check(sound.shape==(1500,4) and np.array_equal(sound[:,:2], layers[:-1,[0,3]]) and
          np.all(layers[layers[:,2]==0,3]==0) and layers[:,3].max()>0.1 and
          layers[0,2]==layers[-1,2]==0, "Missing or mistimed fold sound")
    baseline = [g["frame"] for g in gaps if g["uncheckedCrossings"]>0]
    check(all(f in baseline for f in (23,28,31,35)), "Control no longer exercises the fold")
    motion["folds"] = dict(states=len(layers), min_metres=float(layers[:,1].min()),
                           shutter_min_metres=min(g["foldGap"] for g in gaps),
                           rubbing_steps=int((layers[:,3]>0).sum()),
                           shutter_samples_crossed_without_contact=len(baseline),
                           shutter_samples_crossed_with_contact=0)
    measured = [(g["frame"],g["slice"],g["tick"]) for g in gaps]
    expected = []
    for f in range(60):
        n = 4 if 5<=f<=46 else 2
        for j in range(n):
            expected.append((f,j,2000*f+int((2*j+1-n)*2000*92/(720*n))))
    check(measured==expected,"Wrong shutter times")
    surfaces = ["/head/face","/head/nose","/mantle"] + [
        f"/head/side{i}/{p}" for i in range(2) for p in ("horn","ear/ear")]
    minimum = {}
    for part in surfaces:
        values = np.array([g["gaps"][part] for g in gaps])
        check(np.isfinite(values).all() and values.min()>0, f"Silk intersects {part}")
        if part.endswith("/horn"):
            check(values.min()<0.005 and values[0]>0.045 and values[-1]>0.18, "Expected brush and separation")
        minimum[part] = float(values.min())
    motion["closest_metres"] = minimum
    motion["shutter_samples"] = len(gaps)
    return motion


def inspect_daybreak(folder, cues, pcm):
    from metrics import analyze_display, compare_display, analyze_sequence

    # Both emitters share a rate at birth. Each nostril has its own path.
    a,b = [np.array(cues["controls"]["air"+str(i)]) for i in (-1,1)]
    check(np.array_equal(a[:,:2],b[:,:2]) and np.ptp(a[:,2])>0.01 and
          np.max(np.abs(a[:,3]-b[:,3]))>0.01,"Breath paths are missing")
    physical = (a[:,0]*5//8)/48000
    rate = np.exp(-((physical-1.216)/0.071)**2)+0.39*np.exp(-((physical-1.326)/0.087)**2)
    check(np.max(abs(rate-a[:,1]))<0.00001,"Breath clock diverged")
    peak = int(a[a[:,1].argmax(),0])
    check(np.std(pcm[peak-2400:peak+2400])>0.015,"No decoded sound at exhale")

    # Null the breath tracks in an otherwise identical mix. Check the released
    # master contains a local change at the action, allowing for mastering gain.
    from rustle import mix
    muted = json.loads(json.dumps(cues))
    for side in ("air-1","air1"):
        for row in muted["controls"][side]:
            row[1]=0
    silence,_=mix(muted)
    reference,_=mix(cues)
    delta = reference-silence
    centre = np.std(delta[:,peak-2400:peak+2400])
    check(centre>0.01 and centre>4*np.std(delta[:,:60000]),"Missing nasal texture")
    check(np.max(np.abs(pcm-reference.T))<0.08,"Unexpected sound mix")

    stats = dict(peak_tick=peak,breath_delta_rms=float(centre))
    for mode, frames, captions in [
        ("clear",(0,31,59),("No valley haze","Layered air")),
        ("dry",(40,49,55),("Breath off","Breath on"))]:
        pairs=[]
        counts=[]
        for frame in frames:
            name=f"{frame:04}.ppm"
            off,on=folder/mode/name,folder/name
            with Image.open(off) as x, Image.open(on) as y:
                diff=np.abs(np.asarray(x,dtype=float)-np.asarray(y)).mean(axis=2)
            counts.append(int((diff>4).sum()))
            pairs.extend([(f"{captions[0]}    /    {frame}",off),(f"{captions[1]}    /    {frame}",on)])
        if mode=="clear":
            check(min(counts)>50000,"Valley atmosphere absent")
        else:
            check(counts[0]==0 and min(counts[1:])>1000,"Mist missing or too early")
        stats[mode+"_pixels_over_4"]=counts
        build_contact_sheet(pairs,folder/(mode+".png"),2,576)
    stats["airlight_difference"]=compare_display(folder/"clear/0031.ppm",folder/"0031.ppm")
    stats["display"]=analyze_display(folder/"0031.ppm",folder/"0031.lin")
    stats["motion"]=analyze_sequence([folder/f"{i:04}.ppm" for i in (48,49,50)])
    return stats


def audit(folder, daybreak=False):
    stills = [0,5,8,12,15,19,23,24,28,31,35,40,44,46,50,52,55,59]
    report,cues,pcm = audit_media(folder,folder/"replay","crosswind",60,stills,(59,0,24,40),"mix.json",2)
    report["motion"]=inspect_contacts(folder,cues)
    if daybreak:report["daybreak"]=inspect_daybreak(folder,cues,pcm)
    log = [line.split() for line in (folder/"render.log").read_text().splitlines()]
    check([int(row[0]) for row in log]==list(range(60)), "Incomplete render log")
    check(sum(int(row[1]) for row in log)==report["motion"]["shutter_samples"],"Slice count")
    bends = [int(row[5]) for row in log]
    # The high-grip take can clear the fur entirely. Exercise the earlier
    # low-grip configuration as a positive control for strand deflection.
    brush = (folder/"brush.log").read_text().split()
    check(brush[0]=="23" and int(brush[5])>0 and bends[0]==bends[-1]==0,
          "Missing fur contact on control or failure to separate")
    report["brush_control_bent_segments"] = int(brush[5])
    report["bent_segments_per_frame"] = bends
    pairs = []
    for frame in (12,23,31,40):
        name = f"{frame:04}.ppm"
        free,sim = folder/"free"/name,folder/name
        with Image.open(free) as x, Image.open(sim) as y:
            check(np.mean(np.abs(np.asarray(x,dtype=float)-np.asarray(y)))>0.4,"No visible contact difference")
        pairs.extend([(f"Free flight    /    {frame}",free),(f"Contact    /    {frame}",sim)])
    build_contact_sheet(pairs,folder/"contact.png",2,576)
    folds = []
    for frame in (23,28,31,35):
        name = f"{frame:04}.ppm"
        loose, sim = folder/"legacy"/name, folder/name
        with Image.open(loose) as x, Image.open(sim) as y:
            check(np.mean(np.abs(np.asarray(x,dtype=float)-np.asarray(y)))>0.15,
                  "Missing self-contact comparison")
        folds.extend([(f"Self-contact off    /    {frame}",loose),
                      (f"Self-contact on    /    {frame}",sim)])
    build_contact_sheet(folds,folder/"folds.png",2,576)
    sequence = [(label,folder/f"view-{frame:04}.png") for label,frame in
        [("Approach",0),("First catch",12),("Drape",19),("Head lift",31),("Release",50),("Clear",59)]]
    build_contact_sheet(sequence,folder/"sequence.png",2,576)
    (folder/"verification.json").write_text(json.dumps(report,indent=2)+"\n")
    print("Verified 60 frames, 204 shutter samples, two catches and 120000 stereo samples")


if __name__=="__main__":
    audit(Path(sys.argv[1]), "--daybreak" in sys.argv[2:])
