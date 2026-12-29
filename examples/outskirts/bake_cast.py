"""Optional offline rebake of the CC0 MakeHuman HM08 head and fitted short hair.
Usage: python3 bake_cast.py /path/to/mpfb2
No Blender, network, or external libraries needed. Nim embeds the baked meshes.
"""
import gzip
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])
dest = Path(__file__).parent
data = root / 'extension/mpfb/data'


def obj(path):
    verts, faces = [], []
    for line in path.read_text().splitlines():
        if line.startswith('g ') and faces:
            break
        if line.startswith('v '):
            verts.append(list(map(float, line.split()[1:4])))
        if line.startswith('f '):
            faces.append([int(i.split('/')[0])-1 for i in line.split()[1:]])
    return verts, faces


def morph(v, name, weight):
    with gzip.open(data/'targets/macrodetails'/f'{name}.target.gz', 'rt') as lines:
        for line in lines:
            if not line.strip() or line.startswith('#'):
                continue
            i, *delta = line.split()
            for k, x in enumerate(delta):
                v[int(i)][k] += weight * float(x)


def fit(v, hair):
    base = root / 'user_data/hair' / hair / hair
    _, faces = obj(base.with_suffix('.obj'))
    fitted = []
    scale = [1.] * 3
    for line in base.with_suffix('.mhclo').read_text().splitlines():
        fields = line.split()
        if not fields:
            continue
        if fields[0].endswith('_scale'):
            k = 'xyz'.index(fields[0][0])
            a, b, d = fields[1:]
            scale[k] = abs(v[int(a)][k]-v[int(b)][k])/float(d)
        elif len(fields) == 9 and fields[0].isdigit():
            fitted.append([sum(v[int(fields[j])][k]*float(fields[j+3]) for j in range(3))
                           + scale[k]*float(fields[6+k]) for k in range(3)])
        elif len(fields) == 1 and fields[0].isdigit():
            fitted.append(v[int(fields[0])])
    return fitted, faces


def write(name, verts, faces, top, scale, center):
    ids = sorted({i for face in faces for i in face})
    remap = {old: new for new, old in enumerate(ids)}
    with (dest/(name+'.mesh')).open('w') as out:
        print(len(ids), file=out)
        for i in ids:
            x, y, z = verts[i]
            print(*(f'{a*scale:.7f}' for a in (x, y-top, z-center)), file=out)
        for face in faces:
            for j in range(2, len(face)):
                print(remap[face[0]], remap[face[j-1]], remap[face[j]], file=out)


def prepare(spec, targets=None):
    body, polys = obj(data/'3dobjs/base.obj')
    # shape_mix is the HM08 male target weight, from 0 (female) to 1 (male).
    age, shape = spec["age_mix"], spec["shape_mix"]
    if not (0 <= age <= 1 and 0 <= shape <= 1):
        raise ValueError("Expected age_mix and shape_mix in [0, 1]")
    for sex, w in [('female', 1-shape), ('male', shape)]:
        for stage, weight in [('old', age), ('young', 1-age)]:
            for group in ['african','asian','caucasian']:
                morph(body, group+'-'+sex+'-'+stage, w*weight/3)
    # Both shots use the same sculpt before fitting hair and cutting the neck.
    for part, weight in (targets or {}).items():
        with gzip.open(data/'targets'/(part+'.target.gz'), 'rt') as lines:
            for line in lines:
                if not line.strip() or line.startswith('#'):
                    continue
                index, *delta = line.split()
                for k, value in enumerate(delta):
                    body[int(index)][k] += float(value)*weight
    top = max(body[i][1] for f in polys for i in f)
    scale = spec["head_m"]/abs(body[791][1]-body[881][1])
    center = (body[962][2]+body[5320][2])/2
    head = [f for f in polys if all((top-body[i][1])*scale < 0.278 and abs(body[i][0])*scale < 0.098 for i in f)]
    return body, head, top, scale, center


if __name__ == '__main__':
    profiles = json.loads((dest/"portraits.json").read_text())
    for name, spec in json.loads((dest/'cast.json').read_text()).items():
        body, head, top, scale, center = prepare(spec, profiles[name]["targets"])
        write(name, body, head, top, scale, center)
        write(name+'-hair', *fit(body, spec['hair']), top, scale, center)
