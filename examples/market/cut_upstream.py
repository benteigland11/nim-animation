"""Cut on Corin's look to the same numbered frame of Leeward."""
import json
from pathlib import Path
import subprocess as sp
import sys

import numpy as np
import soundfile as sf

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/"ridge"))
from verify import audit_media, build_contact_sheet, check
from flutter import audit_sfx


def cut(close, flight, out):
    start = 90
    join = start*2000
    near, far = [json.loads((path/"events.json").read_text()) for path in (close,flight)]
    shared = set(near["controls"]) & set(far["controls"])
    check(shared == {"gust","pull","lift0","lift1","turn0","turn1","snap0","snap1","rail"},
          "Missing shared controls")
    for name in shared:
        a = np.asarray(near["controls"][name])
        b = np.asarray(far["controls"][name])[:1200]
        check(a.shape==(1200,4) and np.array_equal(a[:,:2],b[:,:2]), name+" timing or motion")
        check(not np.array_equal(a[:,2:],b[:,2:]), name+" listener did not move")
    # Both masters are already on the same sample clock. Allow air to bridge
    # the cut, ending just before the outgoing shot's edge fade.
    a, sr = sf.read(close/"silk.wav")
    b, rate = sf.read(flight/"silk.wav")
    check(sr == rate == 48000 and a.shape == (192000,2) and b.shape == (480000,2), "Master lengths")
    left,right = join-4800,join+2400
    angle = np.linspace(0,np.pi/2,right-left)[:,None]
    b[:left] = a[:left]
    b[left:right] = a[left:right]*np.cos(angle)+b[left:right]*np.sin(angle)
    check(np.abs(b).max() < 1, "Overload")
    out.mkdir()
    sf.write(out/"silk.wav", b, sr, subtype="PCM_16")
    mix = json.loads((flight/"mix.json").read_text())
    audit = audit_sfx(out/"silk.wav")
    check(audit.passed, "Mix audit")
    # Preserve only the discrete events carried through the edit. The full
    # continuous controls and their two listener paths stay with each take.
    arrivals = [e for e in mix["arrivals"] if e["tick"]>=right]
    hits = [e for e in far["impacts"] if e["tick"]>=right]
    check([e["id"] for e in hits] == ["catch","catch"], "Unexpected impact")
    (out/"events.json").write_text(json.dumps(dict(rate=sr,samples=len(b),impacts=hits)))
    (out/"mix.json").write_text(json.dumps(dict(audio={**audit.to_dict(),"path":"silk.wav"},
                                                arrivals=arrivals),indent=2))
    for i in range(240):
        frame = f"{i:04}.ppm"
        source = (close if i<start else flight)/frame
        (out/frame).symlink_to(source.resolve(strict=True))
    sp.run(["ffmpeg","-v","error","-nostdin","-n","-framerate","24","-i",str(out/"%04d.ppm"),
            "-i",str(out/"silk.wav"),"-c:v","libx264","-crf","13","-preset","slow","-pix_fmt","yuv420p",
            "-movflags","+faststart","-c:a","aac","-b:a","256k",str(out/"silk.mp4")],check=True)
    stills=(0,24,36,42,59,71,89,90,111,145,172,196,203,217,239)
    report, _, pcm = audit_media(out, None, "silk", 240, stills, (), "mix.json", 2)
    channels = [float(np.corrcoef(x,y)[0,1]) for x,y in zip(b.T,pcm.T)]
    check(min(channels)>0.99, "Audio mismatch")
    report.update(cut_frame=start, audio_blend_ticks=[left,right], shared_controls=sorted(shared),
                  matched_keys=1200*len(shared), channel_correlations=channels)
    build_contact_sheet([(f"Frame {f}   /   {f/24:.3f} s",out/f"view-{f:04}.png")
                         for f in (0,36,89,90,145,172,203,239)],out/"sequence.png",2,536)
    (out/"verification.json").write_text(json.dumps(report,indent=2)+"\n")
    print("PASS", report["frames"], "frames, motion keys", report["matched_keys"])


if __name__ == "__main__":
    cut(*(Path(x) for x in sys.argv[1:]))
