"""Validate the saved capture independently of the Nim compiler and renderer."""
from fractions import Fraction
from pathlib import Path
import json, re, sys, wave
root=Path(__file__).resolve().parents[2]
path=root/'examples/performance'
sys.path.insert(0,str(path))
from scratch import SCRIPT, bind
script=(root/SCRIPT).read_text().splitlines()
takes=json.loads((path/'timing.json').read_text())
assert len(takes)==2
for t,(speaker,line) in zip(takes,[('vale',215),('corin',218)]):
    assert t['speaker']==speaker and t['line']==line
    assert bind(script,speaker,line,t['text'])==script[line-1]
    for bad in [('wrong',t['text']),(speaker,'changed')]:
        try: bind(script,bad[0],line,bad[1])
        except ValueError: pass
        else: raise AssertionError('Invalid binding accepted')
    with wave.open(str(path/(speaker+'.wav'))) as audio:
        assert (audio.getframerate(),audio.getsampwidth(),audio.getnchannels())==(48000,2,1)
        assert audio.getnframes()==t['samples']
        assert any(audio.readframes(t['samples']))
    assert [(w['text'],w['offset']) for w in t['words']]==[(m.group(),m.start()) for m in re.finditer("[a-z']+",t['text'].lower())]
    for lane in ['words','phones']:
        prior=-1
        for cue in t[lane]:
            assert cue['tick']==round(Fraction(cue['sample']*48000,t['rate']))
            assert prior<=cue['tick']<=t['samples']
            prior=cue['tick']
    print(speaker,len(t['words']),'words',len(t['phones']),'phones',t['samples'],'samples')
assert [w['tick'] for w in takes[1]['words'] if w['text']=='building']==[20961,130658]
