"""Spindle. Match three angles of one gust and mix before stereo mastering."""
from pathlib import Path
import json
import subprocess as sp
import sys

import numpy as np
import soundfile as sf
from scipy import signal

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/"ridge"))
from verify import audit_media, build_contact_sheet, check
from flutter import audit_sfx, dsp, mix, read_cues

CUTS = (24, 90)
COUNTS = (72, 96, 240)


def tracks(paths, *, guide=None, wrist_edit=None):
    sheets = [read_cues(p) for p in paths]
    comparison = sheets if guide is None else [guide, *sheets[1:]]
    for i, sheet in enumerate(sheets):
        check(sheet["rate"] == 48000 and sheet["samples"] == COUNTS[i]*2000, "Shot clock")
    matches = {}
    for i,j in ((0,1),(1,2),(0,2)):
        a,b = (comparison[k]["controls"] for k in (i,j))
        names = a.keys() & b.keys()
        check(len(names)==(12 if j==1 else 9), "Missing common control")
        rows = COUNTS[i]*2000//160
        matched = 0
        for name in names:
            left,right = np.array(a[name]),np.array(b[name])[:rows]
            check(left.shape==(rows,4) and np.array_equal(left[:,0],right[:,0]), "Clock at "+name)
            shared = np.ones(rows, dtype=bool)
            if wrist_edit is not None and (i,j,name)==(0,1,"cuff"):
                start, stop = wrist_edit
                shared = (left[:,0] < start) | (left[:,0] >= stop)
                check(np.any(left[~shared,1] != right[~shared,1]), "Missing alternate reach")
            check(np.array_equal(left[shared,1],right[shared,1]), "Motion changes at "+name)
            check(not np.array_equal(left[:,2:],right[:,2:]), "Listener did not move")
            matched += int(shared.sum())
        matches[f"{i}-{j}"] = matched
    return sheets,matches


def sound(sheets, folder, cuts=CUTS):
    # Render the listeners on an identical noise timeline. Keeping their
    # propagation paths separate avoids an instantaneous jump in distance.
    n=sheets[-1]["samples"]
    ticks=np.arange(n)
    weights=[]
    if len(sheets)==1:
        cuts=()
    check(len(sheets)==len(cuts)+1 and all(b-a>=5 for a,b in zip(cuts,cuts[1:])),
          "Expected one isolated dissolve between each pair of angles")
    for cut in cuts:
        check(4800<=cut*2000<=n-4800,"Dissolve outside the shot")
        f=np.clip((ticks-cut*2000+4800)/9600,0,1)
        weights.append((1-np.cos(np.pi*f))/2)
    windows=[np.ones(n)] if not weights else [
        1-weights[0], *(a-b for a,b in zip(weights,weights[1:])), weights[-1]]
    audio=np.zeros((2,n))
    events,arrivals=[],[]
    light_silk=any("folds" in s["controls"] or "wool" in s["controls"] for s in sheets)
    for sheet,w in zip(sheets,windows,strict=True):
        pcm, heard=mix(dict(sheet,samples=n),pre_master=True,light_silk=light_silk)
        audio+=pcm*w
        for hit,arrival in zip(sheet["impacts"],heard,strict=True):
            check(hit["tick"]==arrival["tick"],"Impact order")
            # Each cut sits in a gap between discrete effects.
            if w[arrival["arrival"]]==1:
                events.append(hit)
                arrivals.append(arrival)
            else:
                check(w[arrival["arrival"]]==0,"Impact during dissolve")
    # A common wash of air over the pass and three damped returns from
    # timber, paving and the distant stone wall. Preserve the direct image.
    rng=np.random.default_rng(73161)
    def noise(a,b):
        return dsp.band_noise(n/48000,a,b,rng)
    bed=noise(106,247)*0.015+noise(334,754)*0.012+noise(1090,2460)*0.0041
    breath=0.85+0.15*signal.windows.tukey(n,0.63)
    air=np.stack([bed+0.012*noise(143,479) for _ in range(2)])*breath
    audio += air*(0.58 if light_silk else 1)
    if light_silk:
        audio=signal.sosfilt(signal.butter(2,130,btype="highpass",fs=48000,output="sos"),audio)
    early=signal.sosfilt(signal.butter(2,3170,fs=48000,output="sos"),audio)
    for delay,amp in [(297,0.091),(761,0.058),(1641,0.033)]:
        audio[:,delay:]+=early[::-1,:-delay]*amp
    audio=dsp.master_sfx(audio,target_lufs=-23,comp_threshold_db=-18,comp_ratio=1.5,max_peak_db=-2.5)
    wav=dsp.save_wav(folder/"silk.wav",dsp.apply_edge_fades(audio,75,160))
    audit=audit_sfx(wav)
    check(audit.passed, str(audit))
    if len(sheets)>1:
        (folder/"events.json").write_text(json.dumps(dict(rate=48000,samples=n,impacts=events)))
    report=dict(audio={**audit.to_dict(),"path":wav.name},arrivals=arrivals)
    (folder/"mix.json").write_text(json.dumps(report, indent=2)+"\n")
    print(audit.lufs, "LUFS", len(events), "impacts")


def encode(out):
    sp.run(["ffmpeg","-v","error","-nostdin","-n","-framerate","24","-i",str(out/"%04d.ppm"),
            "-i",str(out/"silk.wav"),"-c:v","libx264","-crf","13","-preset","slow","-pix_fmt","yuv420p",
            "-movflags","+faststart","-c:a","aac","-b:a","256k",str(out/"silk.mp4")],check=True)


def stereo(out,pcm):
    master,_=sf.read(out/"silk.wav")
    corr=[float(np.corrcoef(x,y)[0,1]) for x,y in zip(master.T,pcm.T)]
    check(min(corr)>0.99 and np.std(pcm[:,0]-pcm[:,1])>0.001,"Stereo mismatch")
    return corr


def edit(paths, out):
    sheets, matches=tracks(paths)
    out.mkdir()
    sound(sheets,out)
    for i in range(240):
        source=paths[int(i>=CUTS[0])+int(i>=CUTS[1])]/f"{i:04}.ppm"
        (out/source.name).symlink_to(source.resolve(strict=True))
    encode(out)
    stills=(0,12,23,24,37,49,59,71,89,90,112,145,172,196,203,212,219,239)
    report,cues,pcm=audit_media(out,None,"silk",240,stills,(),"mix.json",3)
    check([e["id"] for e in cues["impacts"]]==["step","catch","catch"],"Impact selection")
    report.update(cuts=CUTS, matched_motion_keys=matches, channel_correlations=stereo(out,pcm))
    build_contact_sheet([(f"Frame {f}    /    {f/24:.3f} s",out/f"view-{f:04}.png")
                          for f in (0,23,37,89,112,145,203,239)],out/"sequence.png",2,550)
    (out/"verification.json").write_text(json.dumps(report,indent=2)+"\n")
    print("PASS", report["frames"], "frames, matched motion", matches)


if __name__ == "__main__":
    folders=[Path(x) for x in sys.argv[1:]]
    if len(folders)==1:
        sound([json.loads((folders[0]/"events.json").read_text())],folders[0])
    elif len(folders)==4:
        edit(folders[:3],folders[3])
    else:
        raise SystemExit("Expected wide [portrait flight output]")
