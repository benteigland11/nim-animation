"""Screen the edit from compiled receipts, compare the passes and verify the mux."""
from pathlib import Path
import json, sys
import numpy as np
root=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(root))
from departments.lookdev.review import build_contact_sheet
sys.path.insert(0,str(root/"examples/performance"))
from assemble import movie

d=Path(sys.argv[1])
out=Path(sys.argv[2])
out.mkdir(exist_ok=True,parents=True)

def path(v,f,ext='ppm'):
    return d/f'v{v}'/f'{f:06}.{ext}'

def compare(i,j,f,g):
    for ext in ['ppm','ids','depth']:
        assert path(i,f,ext).read_bytes()==path(j,g,ext).read_bytes(), (ext,i,j,f,g)
    a,b=[json.loads(path(v,n,'edit.json').read_text()) for v,n in [(i,f),(j,g)]]
    assert a['actors']==b['actors'] and a['placement']==b['placement'],(f,g)
    assert a['ticks']==[tick-(g-f)*2000 for tick in b['ticks']]
    assert a.get('drawerTick')==b.get('drawerTick')

def visible(f,part):
    meta=json.loads(path(0,f,'json').read_text())
    ids=np.fromfile(path(0,f,'ids'),dtype='<u4')
    labels=[p['label'] for p in meta['pieces'] if p['path']==part]
    return int(np.count_nonzero(ids==labels[0])) if labels else 0

for actor,closed,opened in [('Vale',16,26),('Corin',191,193)]:
    part=f'/{actor}/mouth/mandible/tongue'
    assert visible(closed,part)==0 and visible(opened,part)>0
    print(actor,'tongue pixels',visible(closed,part),visible(opened,part))
for side in [0,1]:
    eye=f'/Corin/eye{side}'
    assert visible(100,eye)>0 and visible(102,eye)==0 and visible(114,eye)>0
    print(eye,'blink pixels',[visible(f,eye) for f in [100,102,114]])

for f in range(292):
    compare(0,1,f,f+12*(f>=100))
for f in range(100,112):
    for ext in ['ppm','ids','depth']:
        assert path(1,f,ext).read_bytes()==path(0,99,ext).read_bytes()
for f in range(99,107):
    original=json.loads(path(0,f,'edit.json').read_text())
    later=json.loads(path(2,f,'edit.json').read_text())
    assert original['actors']==later['actors']
    assert (path(0,f).read_bytes()!=path(2,f).read_bytes())==(100<=f<106)
print('292 frame pairs matched with 12 additional hold frames, camera edit isolated to [100,106)')
base=movie(d,out,0,'press-stage')
late=movie(d,out,1,'longer-pause')
assert np.array_equal(late[:228000],base[:228000]) and not late[228000:252000].any()
assert np.array_equal(late[252000:],base[228000:])
pairs=[]
for label,f in [('Opening',0),('M closure',16),('Fast',26),('End of line',99),
                ('Reverse',100),('Reply',114),('Edrin',158),('Building',180),
                ('Budget / B',191),('Budget / vowel',193),('Last word',201),('Listener',202),
                ('Nod',210),('Before insert',225),('Insert',226),('Release',234),
                ('Withdrawal',237),('Slide',273),('Last',291)]:
    for v,i in [(0,f),(1,f+12*(f>=100))]:
        pairs.append((f'{label}   {i}',path(v,i)))
build_contact_sheet(pairs,out/'paired.png',4,275,'Matching performance frames    /    Original and longer pause')
items=[(f'v{v}   {f}',path(v,f)) for f in [99,100,105,106,111,112,190,193,202,213,226,234,246,291] for v in [0,1]]
build_contact_sheet(items,out/'timing.png',4,250,'At the same film time    /    Original and longer pause')
items=[(f'v{v}   {f}',path(v,f)) for f in [99,100,105,106] for v in [0,2]]
build_contact_sheet(items,out/'angle.png',4,238,'Change only the camera cut    /    100 to 106')
