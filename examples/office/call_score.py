"""Align dry mono takes on one clock for both the actor plan and the dub."""
import ctypes as c
import json
from pathlib import Path
import re
import sys
import tempfile
import numpy as np
import soundfile as sf

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "performance"))
from scratch import record


def prepare(source, dest):
    dest.mkdir(exist_ok=True, parents=True)
    beats = json.loads((source / "atTheGate_aligned.json").read_text())["beats"]
    lib = c.CDLL("libespeak-ng.so.1")
    rate = lib.espeak_Initialize(2, 0, None, 1)
    lib.espeak_Synth.argtypes = [c.c_char_p, c.c_size_t, c.c_uint, c.c_int, c.c_uint,
                                 c.c_uint, c.c_void_p, c.c_void_p]
    rows = []
    cursor = 0
    with tempfile.TemporaryDirectory() as scratch:
        for i,b in enumerate(beats):
            start = cursor - b["overlapMs"] * 48
            stem,sr = sf.read(source / "lines" / Path(b["wavPath"]).name)
            assert sr == 48000 and stem.ndim == 1
            cursor = start + len(stem) + 48*b["pauseAfterMs"]
            role = b["actorId"].lower()
            stem *= .82 / abs(stem).max()
            sf.write(dest/f"{i}.wav",stem,sr)
            levels = [round(float(stem[max(0,t-600):t+600].std()),5) for t in range(0,len(stem),480)]
            words = re.findall("[a-z']+", b["text"].lower())
            cue = record(lib,rate,role,i,"en-us",", ".join(words),Path(scratch))
            starts = [w["tick"] for w in cue["words"]]
            phones = [(p["tick"],p["symbol"]) for p in cue["phones"] if p["symbol"]]
            windows = []
            for a,z,w,word in zip(starts, starts[1:]+[cue["samples"]], b["words"], words, strict=True):
                assert word == w["word"].lower().strip(".,?!")
                end = next((t for t,s in phones if a<t<z and s.startswith("_")),z)
                windows.append([a,end,round(sr*w["startSec"]),min(len(stem),round(sr*w["endSec"]))])
            # Whisper includes the pickup breath in the first word. Keep
            # silent preroll out of the viseme and retain the final release.
            active = np.flatnonzero(abs(stem) > .038)
            windows[0][2] = min(windows[0][3]-1,max(0,int(active[0])-2500))
            windows[-1][3] = min(len(stem),max(windows[-1][3],int(active[-1])+480))
            rows.append(dict(role=role,start=start,samples=len(stem),text=b["text"],
                             levels=levels,phones=phones,windows=windows))
    lib.espeak_Terminate()
    print("seconds",cursor/48000)
    (dest/"reading.json").write_text(json.dumps(dict(lines=rows,frames=(cursor+1999)//2000)))


if __name__=="__main__":
    prepare(Path(sys.argv[1]),Path(sys.argv[2]))
