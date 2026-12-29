"""Pair the finished booth cut with an editorial walkthrough of its actual Nim source."""
from bisect import bisect_right
import json
from pathlib import Path
import re
import subprocess
import sys

import cv2
import numpy as np
from PIL import Image, ImageDraw
from pygments import lex
from pygments.lexers import NimrodLexer
from pygments.token import Comment, Keyword, Number, String

from showcase import HERE, INK, PAPER, MUTE, MINT, GOLD, LINE, W, H, font, label, mast

# Anchor the walkthrough to directions, so comments and whitespace can move.
SCRIPT = HERE.parent / 'you_quit_scene.nim'
SOURCE = SCRIPT.read_text().splitlines()
CUTS = [int(match[1]) for line in SOURCE
        if (match := re.match(r'\s*(?:shot|finish) (\d+)', line))]


def cue(frame, title, focus, *context):
    numbers = []
    for anchor in (focus, *context):
        matches = [i for i, line in enumerate(SOURCE, 1) if line.strip().startswith(anchor)]
        if len(matches) != 1:
            raise ValueError(f'Expected one direction for {anchor!r}, found {len(matches)}')
        numbers.append(matches[0])
    return frame, title, sorted(numbers), focus


CUES = [
    cue(0, 'Tovin checks the door', 'look Tovin, door', 'shot 0, table'),
    cue(69, 'Back to the coffee', 'look Tovin, coffee, onWord("coffee") - 0.73', 'look Tovin, atVale, onLine(-0.16)'),
    cue(138, 'Stay with Corin', 'shot 138, onCorin', 'look Corin, atVale, 6.80'),
    cue(214, 'Let her tease him', 'play Corin, tease, 8.40', 'look Corin, atTovin, afterLine(0.04)'),
    cue(318, 'He checks again', 'look Tovin, glance', 'const glance = door'),
    cue(392, 'Tovin pushes back', 'play Tovin, press, 16.95', 'look Tovin, atVale, onWord("want") + 0.09'),
    cue(468, 'Vale spots the missing badge', 'look Vale, badge', 'shot 468, valePair'),
    cue(544, 'Tovin looks down', 'look Tovin, coffee, 22.64', 'look Corin, badge'),
    cue(639, 'Hold them in the same shot', 'shot 639, corinPair', 'Corin "You quit.'),
    cue(711, 'Let the silence land', 'look Tovin, coffee, 29.27', 'play Tovin, clearThroat, 29.60'),
    cue(822, 'Stay with Vale', 'shot 822, onVale', 'Vale "Tovin,'),
    cue(901, 'Vale weighs his words', 'play Vale, caught, 39..', 'look Vale, atTovin, 39.38'),
    cue(969, 'Over Vale’s shoulder', 'shot 969, pastVale', 'Tovin "Nothing'),
    cue(1050, 'Look across the table', 'look Tovin, atCorin, 43.54', 'hearOut Corin', 'hearOut Vale'),
    cue(1138, 'A little more tension', 'play Tovin, press, 47.70', 'look Tovin, coffee, 48.50'),
    cue(1191, 'Watch Corin listen', 'look Corin, coffee, 51.50', 'shot 1191, onCorin'),
    cue(1293, 'Move in twelve centimetres', 'push 1332, 1404, 0.12', 'shot 1293, onTovin'),
    cue(1404, 'His eyes drop', 'look Tovin, coffee, 58.55', 'continueLine Tovin, "disappearing'),
    cue(1497, 'Back to the two of them', 'shot 1497, valePair', 'Vale "Do you'),
    cue(1584, 'A nervous laugh', 'laugh Tovin, 66.61', 'laugh Tovin, 67.52'),
    cue(1677, 'Relief breaks through', 'ramp Corin, smile, 70.80', 'Corin "Good.'),
    cue(1758, 'Return to the opening shot', 'shot 1758, table', 'Vale "Coffee'),
    cue(1818, 'Vale looks at his coffee', 'look Vale, coffee, 76.14', 'look Vale, atTovin, 77.13'),
    cue(1917, 'One last look at Corin', 'look Tovin, atCorin, 80.27', 'look Vale, atCorin, 80.32'),
]
assert sorted(set(c[0] for c in CUES)) == [c[0] for c in CUES]
assert set(CUTS[:-1]) <= {c[0] for c in CUES}


def tone(kind):
    if kind in Comment: return '#a7b8b0'
    if kind in Keyword: return '#e7ad92'
    if kind in String: return '#eed8a0'
    if kind in Number: return '#96c4ee'
    return PAPER


def wrap(line, n):
    # Break only at source punctuation or whitespace, preserving every token.
    while len(line)>n:
        at = max([m.end() for m in re.finditer(r'[, +=(]',line[:n])] or [n])
        if line[at-2:at] == ',(': at-=1
        yield line[:at]
        line=line[at:]
    yield line


def panel(cue):
    start,title,numbers,focus=cue
    im=Image.new('RGB',(W,H),INK)
    mast(im, 'YOU QUIT   /   %02d OF 12'%bisect_right(CUTS,start))
    draw=ImageDraw.Draw(im)
    draw.line((57,696,1023,696),fill=LINE,width=2)
    label(im,56,763,SCRIPT.name,32,'token',MINT)
    label(im,1022,762,'SCENE DIRECTIONS',27,'mono',MUTE,'rs')
    size=78
    while font('title',size).getlength(title)>970:size-=1
    label(im,54,861,title,size,'title')
    assert any(focus in SOURCE[n-1] for n in numbers),(title,focus)
    for size in range(37,27,-1):
        face=font('mono',size)
        char=face.getlength('0')
        slots=int(917/char)
        rows=[]
        for i,no in enumerate(numbers):
            line=SOURCE[no-1].strip()
            offset=0
            colours=[]
            for kind,token in lex(line,NimrodLexer()):
                colours.extend([tone(kind)]*len(token))
            chosen=set()
            for m in re.finditer(re.escape(focus),line):
                chosen.update(range(m.start(),m.end()))
            for chunk in wrap(line,slots):
                rows.append((str(no) if not offset else '',chunk,
                             colours[offset:offset+len(chunk)], [k-offset for k in chosen if offset<=k<offset+len(chunk)],
                             bool(i and not offset and numbers[i-1]!=no-1)))
                offset+=len(chunk)
        height=size+14
        total=len(rows)*height+sum(16 for *_,gap in rows if gap)
        if total<=396:break
    assert total<=396, (cue,total)
    y=935
    for number,chunk,colours,selected,gap in rows:
        if gap:
            draw.line((130,y-size-4,1025,y-size-4),fill=LINE,width=1)
            y+=16
        if number: label(im,98,y,number,27,'mono','#90a59e','rs')
        x=131
        if selected:
            draw.rectangle((x+min(selected)*char-2,y-size+1,x+(max(selected)+1)*char+2,y+size*.24),fill='#573b20')
        for j,letter in enumerate(chunk):
            label(im,x+char*j,y,letter,size,'token' if j in selected else 'mono',GOLD if j in selected else colours[j])
        y+=height
    return im


def subs(path):
    def frame(stamp):
        h,m,s,ms=map(int,re.split('[:,]',stamp))
        return round(24*(3600*h+60*m+s+ms/1000))
    result={}
    for block in path.read_text().strip().split('\n\n'):
        _,times,*words=block.splitlines()
        start,stop=map(frame,times.split(' --> '))
        for n in range(start,stop):result[n]=' '.join(words)
    return result


def render(movie,output,proof=False):
    source=movie/'.work'
    assert json.loads((source/'cuts.json').read_text())==CUTS
    subtitles=subs(movie/'You-Quit.srt')
    scene={c[0]:panel(c) for c in CUES}
    if not proof:
        assert json.loads((source/'verified.json').read_text())['frames']==CUTS[-1]
        command=['ffmpeg','-y','-loglevel','error','-f','rawvideo','-pix_fmt','rgb24','-r','24',
            '-s','1080x1350','-i','-','-i',str(source/'mix.wav'),
            '-vf','scale=iw:ih:out_color_matrix=bt709:out_range=tv,setsar=1',
            '-c:v','libx264','-preset','medium','-crf','17','-maxrate','3000k','-bufsize','6000k',
            '-profile:v','high','-pix_fmt','yuv420p','-colorspace','bt709','-color_primaries','bt709',
            '-color_trc','bt709','-g','48','-movflags','+faststart','-c:a','aac','-b:a','160k',
            '-metadata','title=You Quit | Directing in Nim',str(output/'You-Quit-Source.mp4')]
        proc=subprocess.Popen(command,stdin=subprocess.PIPE)
    for f in range(CUTS[-1]):
        if f in scene:
            base=scene[f]
            prev=None
        text=subtitles.get(f,'')
        if prev!=text:
            canvas=base.copy()
            size=43
            while font('body',size).getlength(text)>984:size-=1
            label(canvas,W//2,650,text,size,'body',PAPER,'ms')
            buf=np.array(canvas)
            prev=text
        if proof and f not in [n+33 for n in scene]:continue
        image=cv2.imread(str(source/'film'/f'{f:04}.ppm'))
        assert image.shape==(960,2304,3)
        buf[106:556]=cv2.resize(image,(1080,450),interpolation=cv2.INTER_AREA)[:,:,::-1]
        buf[556:561,:round((f+1)*1080/CUTS[-1])]=[255,189,106]
        if proof:
            Image.fromarray(buf).resize((432,540),Image.Resampling.LANCZOS).save(output/f'proof{f:04}.png')
        else:proc.stdin.write(buf.tobytes())
    if not proof:
        proc.stdin.close()
        assert proc.wait()==0


if __name__=='__main__':
    render(Path(sys.argv[1]),Path(sys.argv[2]),'--proof' in sys.argv)
