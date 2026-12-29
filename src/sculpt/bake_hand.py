"""Optional offline bake of the CC0 HM08 hand and default skin weights.
Usage: python3 bake_hand.py /path/to/mpfb/data. Requires numpy.
Only the baked cage is used by Nim at runtime.
"""
import ast
import gzip
import json
import sys
from pathlib import Path
import numpy as np

data = Path(sys.argv[1])
vertices, faces = [], []
for line in (data/'3dobjs/base.obj').read_text().splitlines():
    if line.startswith('g ') and faces:
        break
    if line.startswith('v '):
        vertices.append(list(map(float, line.split()[1:4])))
    if line.startswith('f '):
        faces.append([int(x.split('/')[0])-1 for x in line.split()[1:]])
v = np.array(vertices)
for age, weight in [('old', .63), ('young', .37)]:
    for group in ['asian', 'african', 'caucasian']:
        path = data/f'targets/macrodetails/{group}-female-{age}.target.gz'
        for line in gzip.open(path, 'rt'):
            if not line.strip() or line.startswith('#'):
                continue
            i, *offset = line.split()
            v[int(i)] += np.array(offset, dtype=float)*weight/3
groups = json.loads((data/'mesh_metadata/basemesh_vertex_groups.json').read_text())


def joint(key):
    a, b = groups['joint-r-'+key][0]
    return v[a:b+1].mean(0)


def unit(a):
    return a / np.linalg.norm(a)


# Match HumanHand with +Y distal, +Z palmar, -X radial. Reverse winding.
origin = joint('hand')
y = unit(joint('finger-3-1')-origin)
z = unit(np.cross(joint('finger-5-1')-joint('finger-2-1'), y))
x = np.cross(y, z)
v = (v-origin) @ np.array([x, y, -z]).T * .1
v[:, 1] -= .019
weights = json.loads((data/'rigs/standard/weights.default.json').read_text())['weights']
extra = data.parent/'entities/socketobject/_extra_vertex_groups.py'
line = next(l for l in extra.read_text().splitlines() if '["basemesh"]["fingernails"]' in l)
nails = set(ast.literal_eval(line.split('=', 1)[1]))
# Each entry contains one vertex's coordinates in its contributing bone frames.
binding = {}
lengths, starts = [], []
for digit in range(1, 6):
    starts.append(joint(f'finger-{digit}-1'))
    for j in range(1, 4):
        a, b = [joint(f'finger-{digit}-{k}') for k in (j, j+1)]
        axis = unit(b-a)
        dorsal = np.array([-1., 0., -.26]) if digit == 1 else np.array([0., 0., -1.])
        across = unit(np.cross(axis, -dorsal))
        frame = np.array([across, axis, np.cross(across, axis)]).T
        lengths.append(np.linalg.norm(b-a))
        for i, w in weights[f'finger{digit}-{j}.R']:
            if w > 0:
                binding.setdefault(i, []).append((len(lengths), w, *((v[i]-a) @ frame)))
hand = {i for key, entries in weights.items()
        if key.endswith('.R') and key.startswith(('finger', 'metacarpal', 'wrist', 'lowerarm'))
        for i, w in entries if w > 0 and v[i, 1] > -.091}
polys = [f for f in faces if all(i in hand for i in f)]
ids = sorted({i for f in polys for i in f})
lookup = {i: k for k, i in enumerate(ids)}
with Path(__file__).with_name('hand.cage').open('w') as out:
    def emit(*values):
        print(*(f'{x:.8f}' if isinstance(x, float) else x for x in values), file=out)
    emit(len(ids), len(polys))
    for i, start in enumerate(starts):
        emit(*start, *lengths[3*i:3*i+3])
    for i in ids:
        links = binding.get(i, [])
        emit(*v[i], int(i in nails), *(n for link in links for n in link))
    for f in polys:
        emit(*(lookup[i] for i in reversed(f)))
