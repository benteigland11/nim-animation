"""The last second. The source photos and the crane take are Nim terrain renders."""
import json
import sys
from pathlib import Path
import cv2 as cv
import numpy as np

here = Path(__file__).resolve().parent
sys.path.insert(0,str(here.parent))
from prepare import speech, width, height

starts = [5,90,133,171,225,265,317,403]
shots = [
    (84,'vale','biome_mojave',3.1),
    (126,'corin','scifi_arrakis',1.2),
    (165,'vale','scifi_millers',1.25),
    (215,'corin','scifi_manns',1.55),
    (258,'vale','biome_alpine_snow',1.9),
    (309,'corin','scifi_lv426',2.1),
    (347,'vale','biome_iceland',2.35),
    (394,'corin','scifi_arrakis',2.3),
]
length=480


def drift(img, i, sec):
    # Project wind-borne particles at different depths, including shutter travel.
    ice = i in (3,4)
    rng = np.random.default_rng(300+i)
    layer = np.zeros(img.shape[:2],np.float32)
    for x,y,z,w in rng.random((160 if ice else 248,4)):
        depth=1.4+4.8*z
        dx=(310 if ice else 1580)*(1+.48*w)/depth
        dy=(263 if ice else 16)/depth
        x=((x*1350+dx*sec)%1350)-96
        y=((y*645+dy*sec+11*np.sin(1.6*sec+9*w))%645)-72
        opacity=(.4 if ice else .22)*(1.22-z)
        cv.line(layer,(int(x),int(y)),(int(x+dx*.016),int(y+dy*.016)),
                float(opacity),2 if depth<2.05 else 1)
    a=cv.GaussianBlur(layer,(7,7),1.15)[...,None]
    tint=[255,246,231] if ice else [134,209,255]
    return cv.convertScaleAbs(img*(1-a)+tint*a)


def prepare(work, source):
    for name in ['film','plates']:
        (work/name).mkdir(parents=True,exist_ok=True)
    speech(work,here,starts,length)
    cap=cv.VideoCapture(str(source/'arrakis_shot.mp4'))
    for f in range(84):
        ok,img=cap.read()
        if not ok: raise IOError('Missing dune frame')
        # The camera starts on the ripple field and rises to the horizon.
        y=104-round(f*.55)
        frame=cv.resize(img[y:y+400],(width,height),interpolation=cv.INTER_CUBIC)
        if not cv.imwrite(str(work/'film'/f'{f:04}.ppm'),frame): raise IOError(f)
    cap.release()
    table=[]
    for i,(first,who,name,blur) in enumerate(shots):
        stop=shots[i+1][0] if i+1<len(shots) else length
        table.append(dict(first=first,past=stop,role=who,plate=name))
        src=cv.imread(str(source/(name+'.png')))
        if src.shape!=(720,1280,3): raise ValueError(name)
        src=cv.GaussianBlur(src,(0,0),blur)
        for f in range(first,stop):
            u=(f-first)/(stop-first)
            sign=1 if who=='corin' else -1
            # Track a little across the terrain as the portrait camera approaches.
            z=.951+u*.029
            m=cv.getRotationMatrix2D((640,360),0,z)
            m[:,2] += [-64+sign*(u-.5)*39, -120+12*u+(49 if i in (0,4,5,6) else 0)]
            image=cv.warpAffine(src,m,(width,height),flags=cv.INTER_CUBIC)
            if i in (0,1,3,4,7):
                image=drift(image,i,f/24)
            (work/'plates'/f'{f:04}.rgb').write_bytes(image[:,:,::-1].tobytes())
    (work/'shots.json').write_text(json.dumps(table))


if __name__=='__main__':
    prepare(*map(Path,sys.argv[1:3]))
