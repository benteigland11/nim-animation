"""Append Thermal to a ten-second Lead build with a continuous stereo bed."""
import importlib
import json
from pathlib import Path
import sys

import numpy as np
import soundfile as sf

from gossamer_cut import link, read
from spindle_cut import audit_media, audit_sfx, check, dsp, encode, mix, stereo

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
wind = importlib.import_module("pass.sound")

START, SPLICE, CUT, END = 228, 240, 264, 360
TICKS = 2000


def verify(folder, continuous=False):
    ledge, sky = (read(folder, k) for k in ("ledge", "sky"))
    count = TICKS*(END-START)
    steps = np.asarray(read(folder, "steps"))
    ticks = np.arange(0, count, 160)
    check(steps.shape == (len(ticks), 5) and np.isfinite(steps).all()
          and np.array_equal(steps[:,0], ticks+START*TICKS)
          and steps[:,1].max()<0.15 and steps[:,2].max()<12
          and steps[:,3].min()>0 and steps[:,4].max()<1e-5, "Cloth motion")
    for sheet in (ledge,sky):
        check(sheet["rate"]==48000 and sheet["samples"]==count and not sheet["impacts"], "Clock")
        for name, track in sheet["controls"].items():
            rows=np.asarray(track)
            check(rows.shape==(len(ticks),4) and np.isfinite(rows).all()
                  and np.array_equal(rows[:,0],ticks) and rows[:,1].min()>=0, name)
    near, far = ledge["controls"], sky["controls"]
    common=near.keys() & far.keys()
    check(len(common)==8 and near.keys()-common=={"ear"} and far.keys()-common=={"wing-1","wing1"},
          "Missing sound controls")
    for name in common:
        check(np.array_equal(np.asarray(near[name])[:,:2], np.asarray(far[name])[:,:2]),name)
    check(np.array_equal(steps[:,1], np.asarray(far["pull"])[:,1]), "Strain cue")
    poses=read(folder,"shutter")
    first=231 if continuous else SPLICE
    expected=[[i,j,i*2000+(j-1)*177] for i in range(first,END) for j in range(3)]
    check([r[:3] for r in poses]==expected, "Shutter clock")
    gaps=np.asarray([r[3:5] for r in poses])
    panel=np.asarray([r[5] for r in poses if r[0]>=CUT])
    check(np.all(gaps>0.1) and np.all(panel>0) and np.all(panel<1), "Clearance or framing")
    return ledge, sky, dict(shutter_samples=len(poses), extension_steps=len(steps),
        min_separation_m=gaps[:,0].min(), min_node_to_camera_m=gaps[:,1].min(),
        min_fold_gap_m=steps[:,3].min(), max_strain=steps[:,1].max())


def soundtrack(base, out, ledge, sky, *, start=START, splice=SPLICE, cut=CUT, gain_db=0):
    original, rate=sf.read(base/"silk.wav")
    check(rate==48000 and original.shape==(splice*TICKS,2), "Stereo master duration")
    # The same silk motion is heard through two moving microphones.
    near,_=mix(ledge,pre_master=True,light_silk=True)
    far,_=mix(sky,pre_master=True,light_silk=True)
    n=sky["samples"]
    time=np.arange(n)
    u=np.clip((time-(cut-start)*TICKS+4800)/9600,0,1)
    weight=0.5-0.5*np.cos(np.pi*u)
    # Over the pass supplies both the diffuse wind and the tips' moving sound.
    tracks=sky["controls"]
    air=[[t,0.79+0.046*v,0,0] for t,v,_,_ in tracks["gust"]]
    gust=wind.mix(dict(sky,controls={**tracks,"air":air}))
    tail=near*(1-weight)+far*weight+gust*0.39
    tail=dsp.master_sfx(tail,hp_hz=119,target_lufs=-24.5,max_peak_db=-3)
    tail=dsp.apply_edge_fades(tail,0,270)
    # Finish the overlap before the old master starts fading to silence.
    overlap=16000
    theta=np.linspace(0,np.pi/2,overlap)
    begin=start*TICKS
    tail[:,:overlap]=tail[:,:overlap]*np.sin(theta)+original[begin:begin+overlap].T*np.cos(theta)
    master=np.concatenate((original[:begin].T,tail),axis=1)
    if gain_db:
        master *= min(10**(gain_db/20), 10**(-2/20)/np.max(np.abs(master)))
    wav=dsp.save_wav(out/"silk.wav",master)
    audit=audit_sfx(wav)
    check(audit.passed,str(audit))
    events,report=read(base,"events"),read(base,"mix")
    events["samples"]=master.shape[1]
    report["audio"]={**audit.to_dict(),"path":wav.name}
    for name, data in (("events",events),("mix",report)):
        (out/(name+".json")).write_text(json.dumps(data,indent=2)+"\n")


def extend(base, folder, out, continuous=False):
    ledge,sky,checks=verify(folder,continuous)
    check((folder/"0239.ppm").read_bytes()==(base/"0239.ppm").read_bytes(),
          "Use a matching Leeward ending")
    out.mkdir()
    soundtrack(base,out,ledge,sky)
    for i in range(END):
        link(base if i<SPLICE else folder,out,i,i)
    replay=folder.parent/"replay"
    seek=(359,184,239,263,244) if continuous else (359,303,239,263,264,321,295)
    for i in seek:
        frame=f"{i:04}.lin"
        (out/frame).symlink_to((folder/frame).resolve(strict=True))
    encode(out)
    keys=(0,45,103,181,184,188,199,236,239,244,250,258,263,264,284,293,304,320,349,354,359)
    report,_,pcm=audit_media(out,replay,"silk",END,keys,seek,"mix.json",4)
    report.update(checks,channel_correlations=stereo(out,pcm))
    (out/"verification.json").write_text(json.dumps(report,indent=2)+"\n")
    print("PASS",END,"frames",checks)


if __name__=="__main__":
    continuous=sys.argv[1:2]==["--continuous"]
    extend(*map(Path,sys.argv[1+int(continuous):]),continuous=continuous)
