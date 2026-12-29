"""Cue the dry You Quit performance on its original 48 kHz clock."""
import ctypes as c
import json
import re
import sys
from pathlib import Path

import numpy as np
import soundfile as sf

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "performance"))
from scratch import record

# Local centiseconds. Each group gives word attacks followed by one release.
# Timings from the Gemini alignment with pauses and false starts corrected by ear.
groups = [
    [[145,221],[243,317,358,406,464],[574,626,648,664,704,720,776]],
    [[0,58],[151,170,226,282,308,342,406,478,524,602,644,682,743]],
    [[0,18,42,52,79,120],[152,188,200,211,228,262,306,338,380]],
    [[0,16,34,70,84,143],[310,358,406,430,450,472,514,554,566,584,619]],
    [[0,16,73]],
    [[102,134,194],[310,344,372,417]],
    [[0,53],[174,234,256,274,316,386],[508,548,572,625]],
    [[0,34,138],[190,214,224,242,311],[384,433,473,526,560],
     [622,638,658,698,744,774,790,798,822,842,886,942,956,976,1026,1052,1098],
     [1348,1358,1372,1394,1420,1442,1478,1508,1534,1556,1578,1592,1622,1660,1684,1720,1769],
     [1901,1966]],
    [[30,50,70,114,180,222,273]],
    [[146,164,186,202,222,255]],
    [[8,55],[150,166,184,204,252]],
    [[150,186,198,218],[326,344,374,419],[506,522,578]]
]


def prepare(source, work):
    for name in ['film', 'voices', 'scratch']:
        (work/name).mkdir(parents=True, exist_ok=True)
    master, sr = sf.read(source/'youQuitGemini_dialogue.wav', dtype='int16')
    assert sr == 48000 and master.shape == (3965450, 2), master.shape
    sf.write(work/'mix.wav', np.pad(master, ((0, 1983*2000-len(master)),(0,0))), sr)
    beats = json.loads((source/'youQuitGemini_aligned.json').read_text())['beats']
    report = json.loads((source/'youQuitGemini_mix_report.json').read_text())['timeline']
    lib = c.CDLL('libespeak-ng.so.1')
    rate = lib.espeak_Initialize(2, 0, None, 1)
    lib.espeak_Synth.argtypes = [c.c_char_p, c.c_size_t, c.c_uint, c.c_int, c.c_uint,
                                 c.c_uint, c.c_void_p, c.c_void_p]
    rows = []
    cursor = 26400
    for i,(b,group,check) in enumerate(zip(beats,groups,report,strict=True)):
        start = cursor-48*b['overlapMs']
        role, text = b['actorId'].lower(), b['text']
        stem,sr = sf.read(source/'lines'/Path(b['wavPath']).name)
        assert sr==48000 and stem.ndim==1 and abs(check['startSec']-start/sr)<.006
        cursor = start+len(stem)+48*b['pauseAfterMs']
        stem *= .8/abs(stem).max()
        sf.write(work/'voices'/f'{i}.wav', stem, sr)
        levels = [round(float(stem[max(0,t-600):t+600].std()),5) for t in range(0,len(stem),480)]
        # Use the scratch voice only to obtain the English phone sequence.
        spoken = ', '.join(re.findall("[a-z']+", text.lower()))
        cue = record(lib,rate,role,i,'en-us+'+('f3' if role=='corin' else 'm3'),spoken,work/'scratch')
        starts = [w['tick'] for w in cue['words']]
        phones = [(p['tick'],p['symbol']) for p in cue['phones'] if p['symbol']]
        end = next((t for t,s in phones if t>starts[-1] and s.startswith('_')),cue['samples'])
        spans = [(a*480,z*480) for g in group for a,z in zip(g,g[1:])]
        windows = [(a,next((t for t,s in phones if a<t<b and s.startswith('_')), b),u,v) for a,b,(u,v) in zip(starts,starts[1:]+[end],spans,strict=True)]
        rows.append(dict(role=role,text=text,start=start,samples=len(stem),phones=phones,
                         windows=windows,levels=levels,first=spans[0][0],last=spans[-1][1]))
    lib.espeak_Terminate()
    (work/'timing.json').write_text(json.dumps(rows))


if __name__=='__main__':
    prepare(Path(sys.argv[1]),Path(sys.argv[2]))
