"""Align the rehearsal phones with the final dialogue and cut the camera plates."""
import ctypes as c
import json
import sys
from pathlib import Path

import cv2 as cv
import numpy as np
import soundfile as sf

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here.parent / 'performance'))
from scratch import record

cv.setNumThreads(2)
starts = [9, 51, 79, 110, 153, 200, 248, 316, 356, 426]
# First frame, actor, location, plate in point, mirror, focus blur.
shots = [
    (0, 'corin', 'Ridge', 28, False, 1.9),
    (73, 'corin', 'First-light', 0, False, 2.6),
    (115, 'vale', 'evening-wind', 26, True, 1.6),
    (149, 'corin', 'print', 4, False, 1.4),
    (194, 'vale', 'print', 49, False, 2.1),
    (254, 'corin', 'The-Answer', 78, False, 1.2),
    (343, 'vale', 'Window', 100, False, 2.3),
    (460, 'pair', 'Overlook', 56, False, 0),
]
length = 536
width, height = 1152, 480


def bounds(a):
    active = np.where(abs(a)>abs(a).max()*.041)[0]
    return [int(active[0]), int(active[-1])]


def speech(dest, here=here, starts=starts, length=length):
    lib = c.CDLL('libespeak-ng.so.1')
    rate = lib.espeak_Initialize(2, 0, None, 1)
    lib.espeak_Synth.argtypes = [c.c_char_p,c.c_size_t,c.c_uint,c.c_int,c.c_uint,
                                c.c_uint,c.c_void_p,c.c_void_p]
    rows = []
    for i, line in enumerate((here/'lines.tsv').read_text().splitlines()):
        role, text = line.split('\t')
        cue = record(lib, rate, role, i+1, 'en-us+'+('f3' if role=='corin' else 'm3'), text, dest)
        scratch, _ = sf.read(dest/(role+'.wav'))
        stem, sr = sf.read(here/'voices'/f'{i}.wav')
        assert sr == 48000 and len(stem) < (starts[i+1] if i+1<len(starts) else length)*2000-starts[i]*2000
        lo, hi = bounds(scratch)
        start, stop = bounds(stem)
        warp = lambda t: round(np.interp(t, [0,lo,hi,len(scratch)], [0,start,stop,len(stem)]))
        phones = [[warp(p['tick']), p['symbol']] for p in cue['phones']]
        levels = [round(float(np.std(stem[max(t-600,0):t+600])),5) for t in range(0,len(stem),480)]
        rows.append(dict(role=role,text=text,start=starts[i]*2000,samples=len(stem),
                         phones=phones,levels=levels,first=start,last=stop))
    lib.espeak_Terminate()
    (dest/'timing.json').write_text(json.dumps(rows))


def scenery(dest, sources):
    (dest/'plates').mkdir(exist_ok=True)
    table = []
    for j,(at, actor, plate, offset, flip, blur) in enumerate(shots):
        stop = shots[j+1][0] if j+1<len(shots) else length
        table.append(dict(first=at, past=stop, role=actor, plate=plate))
        cap = cv.VideoCapture(str(sources/(plate+'.mp4')), cv.CAP_FFMPEG, [cv.CAP_PROP_N_THREADS,2])
        assert cap.isOpened(), plate
        cap.set(cv.CAP_PROP_POS_FRAMES, offset)
        prior = -1
        src = None
        for f in range(at, stop):
            # The window plate begins once the camera clears the desk.
            pos = (f-at)*(.55 if plate=='Window' else 1.)
            while prior < int(np.ceil(pos)):
                prev = src
                ok,src = cap.read()
                if not ok:
                    raise IOError(f'{plate} stopped at {f}')
                prior += 1
            img = src if prior==pos else cv.addWeighted(prev,prior-pos,src,1-prior+pos,0)
            if flip:
                img = cv.flip(img,1)
            h,w = img.shape[:2]
            h1 = round(w*height/width)
            top = round((h-h1)*(.18 if j==1 else .35))
            img = cv.resize(img[top:top+h1], (width,height), interpolation=cv.INTER_CUBIC)
            if actor=='pair':
                if not cv.imwrite(str(dest/'film'/f'{f:04}.ppm'),img): raise IOError(f)
                continue
            img = cv.GaussianBlur(img,(0,0),blur)
            (dest/'plates'/f'{f:04}.rgb').write_bytes(img[:,:,::-1].tobytes())
        cap.release()
    (dest/'shots.json').write_text(json.dumps(table))


if __name__ == '__main__':
    out = Path(sys.argv[1])
    (out/'film').mkdir(parents=True,exist_ok=True)
    speech(out)
    scenery(out,Path(sys.argv[2]))
