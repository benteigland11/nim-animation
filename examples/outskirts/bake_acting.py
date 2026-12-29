"""Bind the ridge cast to HM08 expression units. python3 bake_acting.py /path/to/mpfb2
Default builds Vale and Corin. Pass --solt for Solt or --basis / --female-basis for reusable adult rigs.
Pass --opposites to generate just the extra targets for the original adult rig.
Pass --structure to bake the independent facial proportions for both adult rigs.
Uses Pillow to read material samples. The Nim player needs only the baked files.
"""
import gzip
import json
import struct
import sys
from collections import defaultdict
from PIL import Image
from bake_cast import dest, data, root, prepare, write, fit

units = ['eye-left-closure', 'eye-right-closure', 'eye-left-slit', 'eye-right-slit',
         'eyebrows-left-inner-up', 'eyebrows-right-inner-up',
         'eyebrows-left-down', 'eyebrows-right-down', 'mouth-open',
         'mouth-compression', 'mouth-pursing', 'mouth-corner-puller',
         'nose-left-dilatation', 'nose-right-dilatation']
# Preserve the original 14 entries as a prefix for archived rigs.
units += ["eye-left-opened-up",
          "eye-right-opened-up",
          "eyebrows-left-extern-up",
          "eyebrows-right-extern-up",
          "eyebrows-left-up",
          "eyebrows-right-up",
          "mouth-depression-retraction",
          "mouth-depression",
          "mouth-elevation",
          "mouth-eversion",
          "mouth-parling",
          "mouth-part-later",
          "mouth-protusion",
          "mouth-retraction",
          "mouth-upward-retraction",
          "neck-platysma",
          "nose-compression",
          "nose-depression",
          "nose-left-elevation",
          "nose-right-elevation"]
uv = []
corners = {}
for line in (data/'3dobjs/base.obj').read_text().splitlines():
    if line.startswith('g ') and corners:
        break
    if line.startswith('vt '):
        u, v = map(float, line.split()[1:3])
        uv.append((u, 1-v))
    if line.startswith('f '):
        pairs = [list(map(int, s.split('/')[:2])) for s in line.split()[1:]]
        corners[tuple(i-1 for i, t in pairs)] = [uv[t-1] for i, t in pairs]

portraits = json.loads((dest/"portraits.json").read_text())
# Only an optional basis pass writes the reusable Nim casting assets.
# A new combination of these controls never needs another bake.
female_basis = '--female-basis' in sys.argv[2:]
opposites = '--opposites' in sys.argv[2:]
structure = '--structure' in sys.argv[2:]
if sum((female_basis, opposites, structure, '--basis' in sys.argv[2:])) > 1:
    sys.exit("Select one adult basis at a time")
casting = female_basis or opposites or structure or '--basis' in sys.argv[2:]
cast = json.loads((dest/'cast.json').read_text())
solt = '--solt' in sys.argv[2:]
if solt and casting:
    sys.exit("Choose either --solt or --basis")
if solt:
    cast = {'solt':dict(age_mix=.82, shape_mix=.12, head_m=.231)}
    portraits = {'solt':dict(skin='old_african_female', targets={
        'head/head-oval':.28, 'chin/chin-width-decr':.28,
        'chin/chin-prominent-incr':.36, 'nose/nose-scale-horiz-incr':.27,
        'nose/nose-point-down':.25, 'nose/nose-hump-incr':.12,
        'cheek/l-cheek-bones-incr':.42, 'cheek/r-cheek-bones-incr':.45,
        'cheek/l-cheek-volume-decr':.31, 'cheek/r-cheek-volume-decr':.26,
        'eyes/l-eye-bag-incr':.53, 'eyes/r-eye-bag-incr':.58,
        'mouth/mouth-laugh-lines-in':.46, 'mouth/mouth-upperlip-volume-incr':.31,
        'mouth/mouth-lowerlip-volume-incr':.25, 'asym/asym-brown-1-r':.16})}
elif female_basis:
    cast = {'adult_f': dict(age_mix=.24, shape_mix=.06, head_m=.226)}
    portraits = {'adult_f': dict(targets={}, skin='young_asian_female')}
elif casting:
    cast = {'adult': dict(age_mix=.24, shape_mix=.94, head_m=.232)}
    portraits = {'adult': dict(targets={}, skin='middleage_african_male')}
    if structure:
        cast['adult_f'] = dict(age_mix=.24, shape_mix=.06, head_m=.226)
        portraits['adult_f'] = dict(targets={}, skin='young_asian_female')
for name, spec in cast.items():
    profile = portraits[name]
    if casting or solt:
        # Retain the existing independent base and rest offsets for these rigs.
        rest, faces, crown, base_scale, mid = prepare(spec)
        body = prepare(spec, profile['targets'])[0]
        top, scale, center = crown, base_scale, mid
    else:
        # Library actors share a single identity across all shot sizes.
        rest, faces, crown, base_scale, mid = prepare(spec, profile['targets'])
        body, top, scale, center = rest, crown, base_scale, mid
    ids = sorted({i for f in faces for i in f})
    remap = {i: k for k, i in enumerate(ids)}
    mat = root/'user_data/skins'/profile['skin']
    if not opposites and not structure:
        write(name, rest, faces, crown, base_scale, mid)
    if 'hair' in spec:
        write(name+'-hair', *fit(rest, spec['hair']), crown, base_scale, mid)
    if casting:
        channels = {
            'jaw': ['chin/chin-width-incr'],
            'chin': ['chin/chin-prominent-incr'],
            'cleft': ['chin/chin-cleft-incr'],
            'angular': ['head/head-rectangular'],
            'cheekbones': ['cheek/l-cheek-bones-incr','cheek/r-cheek-bones-incr'],
            'hollow': ['cheek/l-cheek-volume-decr','cheek/r-cheek-volume-decr'],
            'noseWidth': ['nose/nose-scale-horiz-incr'],
            'nostrils': ['nose/nose-nostrils-width-incr'],
            'noseTip': ['nose/nose-point-up'],
            'noseDepth': ['nose/nose-scale-depth-decr'],
            'crook': ['asym/asym-nose-1-r'],
            'brow': ['eyebrows/eyebrows-trans-forward'],
            'asymmetry': ['asym/asym-brown-1-l'],
            'lip': ['mouth/mouth-upperlip-volume-incr'],
            'lowerLip': ['mouth/mouth-lowerlip-volume-incr'],
            'smileLines': ['mouth/mouth-laugh-lines-in'],
            'underEye': ['eyes/l-eye-bag-incr','eyes/r-eye-bag-incr']
        }
        if structure:
            channels = {
                'breadth': ['head/head-scale-horiz-incr'],
                'temples': ['forehead/forehead-temple-incr'],
                'fullness': ['head/head-fat-incr'],
                'aging': ['head/head-age-incr'],
                'chinLength': ['chin/chin-height-incr'],
                'noseLength': ['nose/nose-scale-vert-incr'],
                'bridge': ['nose/nose-hump-incr'],
                'mouthWidth': ['mouth/mouth-scale-horiz-incr'],
                'corners': ['mouth/mouth-angles-up'],
                'cupid': ['mouth/mouth-cupidsbow-incr'],
                'bowWidth': ['mouth/mouth-cupidsbow-width-incr'],
                'upperHeight': ['mouth/mouth-upperlip-height-incr'],
                'lowerHeight': ['mouth/mouth-lowerlip-height-incr'],
                'philtrum': ['mouth/mouth-philtrum-volume-incr'],
                'earFlare': ['ears/l-ear-wing-incr','ears/r-ear-wing-incr'],
                'lobes': ['ears/l-ear-lobe-incr','ears/r-ear-lobe-incr'],
            }
        if female_basis or opposites or structure:
            # Signed pairs are independent sculpts. Reversing a widening
            # delta can pinch the jaw or invert the walls of the nostrils.
            reverse = {'incr':'decr', 'decr':'incr', 'up':'down', 'forward':'backward',
                       'l':'r', 'r':'l', 'in':'out', 'rectangular':'oval'}
            def opposite(path):
                base, suffix = path.rsplit('-', 1)
                return base + '-' + reverse[suffix]
            paired = {'-' + key: [opposite(path) for path in parts]
                      for key, parts in channels.items()}
            channels = paired if opposites else {**channels, **paired}
        suffix = '.structure' if structure else '.opposites' if opposites else '.shapes'
        with (dest/(name+suffix)).open('w') as out:
            if structure:
                print("structure",len(ids),file=out)
            elif not opposites:
                print(len(ids),remap[537],remap[520],file=out)
            for channel, paths in channels.items():
                delta = defaultdict(lambda: [0., 0., 0.])
                for part in paths:
                    with gzip.open(data/'targets'/(part+'.target.gz'), 'rt') as lines:
                        for line in lines:
                            if not line.strip() or line.startswith('#'):
                                continue
                            k,*offset = line.split()
                            if int(k) in remap:
                                for j,val in enumerate(offset):
                                    delta[remap[int(k)]][j] += float(val)*scale
                if structure:
                    delta = {k: v for k, v in delta.items() if any(v)}
                print(channel,len(delta),file=out)
                for k,offset in sorted(delta.items()):
                    print(k,*(f'{v:.8f}' for v in offset),file=out)
    if opposites or structure:
        continue
    texture = Image.open(mat/'young_lightskinned_female_diffuse3.png' if female_basis
                         else next(mat.glob('*_diffuse.png')))
    w, h = texture.size
    assert w == h == 2048
    texels = {}
    coords = {}
    # Keep only texture tiles used by the cropped head. UVs are per corner
    # so the back seam cannot interpolate through unrelated atlas regions.
    for f in faces:
        points = corners[tuple(f)]
        for i, pair in zip(f, points):
            coords.setdefault((i, pair),len(coords))
        for x in range(max(0,int(min(p[0] for p in points)*w)-4)//16,
                       min(w-1,int(max(p[0] for p in points)*w)+4)//16+1):
            for y in range(max(0,int(min(p[1] for p in points)*h)-4)//16,
                           min(h-1,int(max(p[1] for p in points)*h)+4)//16+1):
                texels[x+128*y] = (16*x, 16*y)
    with (dest/(name+'.pigment')).open('wb') as out:
        for k,(x,y) in sorted(texels.items()):
            out.write(struct.pack('<H', k))
            for j in range(16):
                for i in range(16):
                    out.write(bytes(texture.getpixel((x+i,y+j))[:3]))
    if not casting:
        for index in (537,520):
            x,y,z=body[index]
            print("Lip landmark",remap[index],x*scale,(y-top)*scale,(z-center)*scale)
    with (dest/(name+'.acting')).open('w') as out:
        def emit(*v):
            print(*(f'{x:.8f}' if isinstance(x,float) else x for x in v),file=out)
        emit(len(ids),len(faces),len(coords))
        for k in (13614,13606):
            p = [sum(x[j] for x in body[k:k+8])/8 for j in range(3)]
            emit(p[0]*scale,(p[1]-top)*scale,(p[2]-center)*scale)
        for i in ids:
            x,y,z = body[i]
            a,b,c = rest[i]
            emit(x*scale-a*base_scale,(y-top)*scale-(b-crown)*base_scale,
                 (z-center)*scale-(c-mid)*base_scale)
        for i, pair in coords:
            emit(remap[i],*pair)
        for f in faces:
            emit(*(coords[i,p] for i,p in zip(f,corners[tuple(f)])))
        # HM08 upper lid margin from inner to outer corner, right then left.
        by_vertex = {i: k for (i, _), k in coords.items()}
        for lid in [[60,57,54,1,0,6,9,12,15], [6844,6841,6838,6785,6784,6790,6793,6796,6799]]:
            emit(*(by_vertex[i] for i in lid))
        emit("lower-lids")
        for lid in [[53,50,47,44,41,36,33,30,27], [6837,6834,6831,6828,6825,6820,6817,6814,6811]]:
            emit(*(by_vertex[i] for i in lid))
        for unit in units:
            delta = defaultdict(lambda: [0., 0., 0.])
            for group in ['african','asian','caucasian']:
                path = data/f'targets/expression/units/{group}/{unit}.target.gz'
                for line in gzip.open(path, 'rt'):
                    if not line.strip() or line.startswith('#'):
                        continue
                    i,*d = line.split()
                    if int(i) in remap:
                        for j,val in enumerate(d):
                            delta[remap[int(i)]][j] += float(val)*scale/3
            emit(unit,len(delta))
            for k, point in sorted(delta.items()):
                emit(k,*point)
        # Rest cage indices, not UV corner IDs. Store both sides explicitly
        # because clipping the neck changes the remap on the positive side.
        # Upper/lower seam, vermilion outline, cheek, fold, nose and chin.
        emit("face-fit-v1",spec["age_mix"])
        for row in [
            [537,472,470,469,418,428, 520,487,481,475,437,429,
             455,450,451,447,412,500, 496,490,484,478,442,501,
             5150,908,5332,5066,5300,288,376,5134,733],
            [537,7228,7226,7225,7178,7188, 520,7242,7236,7230,7197,7189,
             455,7210,7211,7207,7172,7249, 496,7245,7239,7233,7202,7250,
             11764,7610,11936,11682,11905,7057,7136,5134,733]]:
            emit(*(remap[i] for i in row))
        emit("lip-rolls",remap[468],remap[493])
    print(name,len(ids),len(faces),len(texels))
