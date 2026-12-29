"""Audit frame order, dialogue and picture. Lay out the script with delivered frames."""
import json
from pathlib import Path
import subprocess as sp
import sys

import cv2 as cv
import numpy as np
from PIL import Image, ImageFont, ImageDraw
import soundfile as sf
from scipy.signal import correlate, correlation_lags

from prepare import length, shots, width, height


def check(ok, message):
    if not ok:
        raise ValueError(message)


def font(family, size):
    file = sp.check_output(['fc-match','-f','%{file}',family],text=True)
    return ImageFont.truetype(file, size)


def board(out, frames, score):
    paper = Image.new('RGB',(1830,2390),'#f5efe3')
    d = ImageDraw.Draw(paper)
    dark = '#1e2c32'
    red = '#973f28'
    small = font('Inter:style=SemiBold',20)
    title = font('Liberation Serif:style=Italic',102)
    line = font('Liberation Serif',34)
    d.text((75,38),'The Long Way',font=title,fill=dark)
    d.text((1750,100),'CORIN DACE    /    EDRIN VALE',font=small,fill=dark,anchor='rm')
    d.line((75,175,1755,175),fill=dark,width=2)
    names = ['The viaduct','The market','The temple bell','The high pass',
             'The high pass, reverse angle','The lighthouse','The study','The overlook']
    dialogue = [[0,1],[2],[3],[4],[5],[6,7],[8,9],[]]
    for i,(frame,title) in enumerate(zip(frames,names)):
        x,y = 75+860*(i%2),207+543*(i//2)
        d.text((x,y),f'{i+1:02}    {title.upper()}',font=small,fill=red)
        d.text((x+820,y),f'{shots[i][0]/24:05.2f} s',font=small,fill=dark,anchor='ra')
        paper.paste(frame.resize((820,342), Image.Resampling.LANCZOS),(x,y+38))
        for j,num in enumerate(dialogue[i]):
            row=score[num]
            base=y+415+45*j
            d.text((x,base),row['role'].upper(),font=small,fill=red,anchor='lm')
            d.text((x+115,base),row['text'],font=line,fill=dark,anchor='lm')
        if not dialogue[i]:
            d.text((x,y+415),'A train goes by. They keep walking.',font=font('Liberation Serif:style=Italic',34),
                   fill=dark,anchor='lm')
    paper.save(out/'The-Long-Way-Script.jpg',quality=96,subsampling=0)


def verify(out, name='The-Long-Way', length=length, board=board,
           pictures=(36,92,132,174,225,320,450,510),
           inspection=(0,15,40,72,73,91,114,115,132,148,149,174,193,194,225,253,
                       254,280,320,342,343,391,425,459,460,488,516,535),
           *, width=width, height=height):
    work = out/'.work'
    movie = out/(name+'.mp4')
    rows = json.loads((work/'timing.json').read_text())
    video,audio = json.loads(sp.check_output(['ffprobe','-v','error','-show_streams',
                                                '-of','json',movie]))['streams']
    check((video['width'],video['height'],video['avg_frame_rate'])==(width,height,'24/1'),'Picture format')
    check((audio['sample_rate'],audio['channels'])==('48000',2),'Sound format')
    for stream in (audio,video):
        check(abs(float(stream['duration'])-length/24)<.001 and float(stream['start_time'])==0,'Duration')
    decode=['ffmpeg','-v','error','-nostdin','-xerror','-i',movie]
    pcm=np.frombuffer(sp.check_output(decode+['-vn','-f','f32le','-']),'<f4').reshape(-1,2)[:length*2000]
    master,rate=sf.read(work/'mix.wav')
    check(len(pcm)==len(master)==length*2000 and rate==48000 and abs(pcm).max()<1,'Audio length or clipping')
    lags=[]
    for row in rows:
        at=row['start']
        sl=slice(at+row['first'],at+row['last'])
        a,b=[x[sl].mean(axis=1) for x in (master,pcm)]
        lag=int(correlation_lags(len(a),len(b))[correlate(a,b).argmax()])
        check(abs(lag)<=1 and np.corrcoef(a,b)[0,1]>.98,row['text'])
        lags.append(lag)
    previous=None
    errors=[]
    takes=[]
    stills=[]
    with sp.Popen(decode+['-an','-pix_fmt','bgr24','-f','rawvideo','-'],stdout=sp.PIPE) as pipe:
        for i in range(length):
            data=pipe.stdout.read(height*width*3)
            check(len(data)==height*width*3 and data!=previous,f'Missing or duplicated frame {i}')
            previous=data
            image=np.frombuffer(data,np.uint8).reshape(height,width,3)
            original=cv.imread(str(work/'film'/f'{i:04}.ppm'))
            errors.append(float(cv.absdiff(image,original).mean()))
            check(errors[-1]<5, f'Source mismatch at {i}')
            if i in pictures:
                takes.append(Image.fromarray(image[:,:,::-1]))
            if i in inspection:
                stills.append(cv.resize(image,(344,143),interpolation=cv.INTER_AREA))
        check(not pipe.stdout.read(1) and pipe.wait()==0,'Picture count')
    board(out,takes,rows)
    cv.imwrite(str(work/'review.jpg'),np.vstack([np.hstack(stills[i:i+4]) for i in range(0,len(stills),4)]))
    report=dict(frames=len(errors),peak_error=max(errors),dialogue_lags=lags,pcm_frames=len(master))
    print(report)
    (work/'verified.json').write_text(json.dumps(report,indent=2))


if __name__=='__main__':
    verify(Path(sys.argv[1]))
