"""Editorial finish for The Tell. All performances come from the two Nim players."""
import argparse
import base64
import sys
from functools import lru_cache
from pathlib import Path
import subprocess
import wave

import numpy as np
from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
W, H = 1080, 1350
RATE = 24
TICKS = 48000 // RATE
# Ranges are half-open. The two takes share one master sound clock.
OPEN = range(255, 440)
EDIT = range(328, 372)
COMPARE = range(332, 440)
PAYOFF = range(590, 666)
LENGTH = sum(map(len, [OPEN, EDIT, COMPARE, PAYOFF]))
INK, PAPER, MUTE, LINE = '#101817', '#fcf6e9', '#adbbb7', '#35433f'
MINT, GOLD = '#82dfc7', '#ffbd6a'
FONTS = Path('/usr/share/fonts')
TYPES = dict(
    body='rsms-inter-fonts/Inter-SemiBold.ttf',
    brand='rsms-inter-fonts/Inter-Bold.ttf',
    mono='jetbrains-mono-fonts/JetBrainsMono-Medium.otf',
    token='jetbrains-mono-fonts/JetBrainsMono-Bold.otf',
    title='tex-gyre/texgyretermes-regular.otf',
    italic='tex-gyre/texgyretermes-italic.otf')


@lru_cache(None)
def font(style, size):
    return ImageFont.truetype(str(FONTS/TYPES[style]), size)


def label(im, x, y, s, size, style='body', color=PAPER, anchor='ls'):
    d = ImageDraw.Draw(im)
    face = font(style, size)
    d.text((x,y), s, font=face, fill=color, anchor=anchor)
    return x + d.textlength(s, font=face)


def mast(im, right):
    draw = ImageDraw.Draw(im)
    for x in (57, 71, 85):
        draw.polygon([(x,73),(x+10,46),(x+19,46),(x+9,73)], fill=GOLD)
    x = label(im, 118, 73, 'SCULPT', 34, 'brand')
    label(im, x+22, 72, '/  NIM ANIMATION', 26, 'mono', MUTE)
    label(im, W-57, 72, right, 26, 'mono', PAPER, 'rs')
    draw.line((57,105,W-57,105), fill=LINE, width=2)


def code(im, x, y, target, size=55, select=False, caret=False):
    x = label(im, x, y, 'const ', size, 'mono', '#a0afa9')
    x = label(im, x, y, 'glance = ', size, 'mono')
    accent = MINT if target=='corin' else GOLD
    draw = ImageDraw.Draw(im)
    end = x + font('token',size).getlength(target)
    if select:
        draw.rectangle([x-4,y-size*.9,end+5,y+size*.21], fill=accent)
    label(im, x, y, target, size, 'token', INK if select else accent)
    if caret:
        draw.rectangle([end+5,y-size*.85,end+8,y+size*.16], fill=GOLD)


def caption(f):
    for a,b,text in (
            (255,293,'You only order'),(293,332,'a double espresso'),
            (332,370,'when you’ve already'),(370,406,'done something stupid.'),
            (406,440,'I didn’t do anything stupid!'),
            (598,624,'You’ve checked the door twice'),
            (624,663,'since you sat down.')):
        if a <= f < b:
            return text
    return ''


def shot(root, take, f, w, h, center, height, cy=480):
    path = root/take/'film'/f'{f:04d}.ppm'
    width = round(height*w/h)
    left, top = round(center-width/2), round(cy-height/2)
    assert left>=0 and left+width<=2304 and top>=0 and top+height<=960
    with Image.open(path) as src:
        assert src.size==(2304,960)
        return src.resize((w,h), Image.Resampling.LANCZOS,
                          box=(left,top,left+width,top+height))


def single(root, f, final):
    im = Image.new('RGB', (W,H), INK)
    mast(im, 'YOU QUIT   /   03' if final else 'YOU QUIT   /   01')
    prefix, word = ('Vale ', 'noticed.') if final else ('Give him a ', 'tell.')
    x = label(im, 54, 227, prefix, 125, 'title')
    label(im, x, 227, word, 125, 'italic', GOLD)
    center = 1390 if final else 950 if f<309 else 1152
    im.paste(shot(root,'door' if final or f<309 else 'hold',f,W,744,center,960), (0,276))
    label(im, W//2, 1102, caption(f), 48, 'body', PAPER, 'ms')
    ImageDraw.Draw(im).line((57,1151,W-57,1151), fill=LINE, width=2)
    if final:
        label(im, 58, 1222, 'ONE TARGET CHANGED', 27, 'token', GOLD)
        label(im, 57, 1297, 'Same dialogue. Same camera.', 49, 'body')
    else:
        label(im, 58, 1211, 'TAKE A    /    HOLD EYE CONTACT', 27, 'token', MINT)
        code(im, 54, 1297, 'corin', 64)
    return im


def edit_card(root, f):
    # Two moving details of the same instant flank the source change.
    im = Image.new('RGB', (W,H), INK)
    for y,take in [(0,'hold'),(H-416,'door')]:
        im.paste(shot(root,take,f,W,416,1152,390,389), (0,y))
    mast_y = 518
    label(im, 58, mast_y, 'SCULPT    /    YOU_QUIT.NIM', 28, 'mono', MUTE)
    label(im, W-58, mast_y, '14.10 s', 28, 'mono', GOLD, 'rs')
    x = label(im, 55, 690, 'Change ', 116, 'title')
    label(im, x, 690, 'one word.', 116, 'italic', GOLD)
    n = f - EDIT.start
    word = 'corin' if n<16 else 'door'[:max(0,(n-16)//2)]
    code(im, 55, 831, word, 72, select=7<=n<16, caret=16<=n<34)
    return im


def compare(root, f):
    im = Image.new('RGB', (W,H), INK)
    mast(im, 'YOU QUIT   /   02')
    for y,letter,target,take,color in [(0,'A','corin','hold',MINT),(548,'B','door','door',GOLD)]:
        label(im, 58, y+184, letter, 42, 'token', color)
        ImageDraw.Draw(im).line((120,y+144,120,y+190),fill=LINE,width=3)
        code(im, 166, y+184, target, 52)
        im.paste(shot(root,take,f,W,435,1152,780,415), (0,y+219))
    label(im, W//2, 1295, caption(f), 48, 'body', PAPER, 'ms')
    return im


def keys(count):
    # Dry key impacts for the source interlude. No overlap with either reading.
    sys.path.insert(0,str(HERE.parents[2]/'.cartograph/departments/sound-design'))
    import dsp
    rng = np.random.default_rng(14)
    track = np.zeros((2,count*TICKS),np.float32)
    for frame,gain in [(7,.11),(16,.13),(18,.17),(20,.15),(22,.13),(24,.19)]:
        for delay,level in [(0,gain), (rng.integers(1300,2200),gain*.32)]:
            at = frame*TICKS + delay
            modes = np.array([272,570,1320,1960,3450])*rng.uniform(.89,1.12)
            tap = dsp.modal_strike(.115,modes,[.35,.36,.28,.22,.17],
                                   [.012,.01,.008,.005,.004],rng=rng)
            tap += .45*dsp.band_noise(.115,1800,6800,rng)*np.exp(-np.arange(len(tap))/166)
            track[:,at:at+len(tap)] += dsp.pan_mono(tap,rng.uniform(-.15,.15))*level
    return (dsp.convolve_chassis(track,wet=.16).T*32767).clip(-32767,32767).astype('<i2')


def sound(root, path, ranges):
    with wave.open(str(root/'mix.wav'),'rb') as src, wave.open(str(path),'wb') as out:
        assert (src.getframerate(),src.getnchannels(),src.getsampwidth())==(48000,2,2)
        out.setparams(src.getparams())
        for start, count in ranges:
            if start is None:
                out.writeframes(keys(count).tobytes())
                continue
            src.setpos(start*TICKS)
            data = np.frombuffer(src.readframes(count*TICKS),'<i2').reshape(-1,2).copy()
            if start == COMPARE.start:
                # Leave the breath after "espresso" in the first reading only.
                data[:3*TICKS] = 0
            fade = np.linspace(0,1,480)[:,None]
            data[:480] = data[:480]*fade
            data[-480:] = data[-480:]*fade[::-1]
            out.writeframes(data.tobytes())


def reel(root):
    audio = root/'cut.wav'
    sound(root, audio, [(OPEN.start,len(OPEN)),(None,len(EDIT)),
                        (COMPARE.start,len(COMPARE)),(PAYOFF.start,len(PAYOFF))])
    args = ['ffmpeg','-y','-loglevel','error','-f','rawvideo','-pix_fmt','rgb24',
            '-s', f'{W}x{H}','-r',str(RATE),'-i','-','-i',str(audio),
            '-vf','scale=iw:ih:out_color_matrix=bt709:out_range=tv,setsar=1',
            '-c:v','libx264','-crf','16','-preset','slow','-pix_fmt','yuv420p',
            '-colorspace','bt709','-color_primaries','bt709','-color_trc','bt709',
            '-g','48','-c:a','aac','-b:a','160k','-movflags','+faststart',
            '-metadata','title=Give him a tell | Sculpt in Nim',str(root/'The-Tell.mp4')]
    with subprocess.Popen(args,stdin=subprocess.PIPE) as proc:
        for frames,paint in [(OPEN,lambda r,f:single(r,f,False)),(EDIT,edit_card),
                             (COMPARE,compare),(PAYOFF,lambda r,f:single(r,f,True))]:
            for f in frames:
                im = paint(root,f)
                if frames is COMPARE and f==360:
                    im.save(root/'The-Tell.jpg',quality=96,subsampling=0)
                proc.stdin.write(im.tobytes())
        proc.stdin.close()
        if proc.wait():
            raise RuntimeError('Showcase encode failed')


def player(root):
    """One decoder keeps both eye lines on exactly the same source frame."""
    wav, movie = root/'player.wav', root/'pair.mp4'
    sound(root,wav,[(OPEN.start,len(OPEN))])
    args = ['ffmpeg','-y','-loglevel','error','-f','rawvideo','-pix_fmt','rgb24',
            '-s','2560x720','-r',str(RATE),'-i','-','-i',str(wav),
            '-vf','scale=iw:ih:out_color_matrix=bt709:out_range=tv,setsar=1',
            '-c:v','libx264','-crf','18','-preset','fast','-pix_fmt','yuv420p',
            '-colorspace','bt709','-color_primaries','bt709','-color_trc','bt709',
            '-g','12','-c:a','aac','-b:a','128k','-movflags','+faststart',str(movie)]
    with subprocess.Popen(args,stdin=subprocess.PIPE) as proc:
        for f in OPEN:
            views = Image.new('RGB',(2560,720))
            for x,take in [(0,'hold'),(1280,'door')]:
                img=shot(root,'door' if f<309 else take,f,1280,720,965 if f<309 else 1152,960)
                views.paste(img,(x,0))
            proc.stdin.write(views.tobytes())
        proc.stdin.close()
        if proc.wait():
            raise RuntimeError('Player encode failed')
    page = (HERE/'player.html').read_text()
    (root/'Direct-the-glance.html').write_text(
        page.replace('@@MOVIE@@',base64.b64encode(movie.read_bytes()).decode('ascii')))


if __name__=='__main__':
    p = argparse.ArgumentParser()
    p.add_argument('work',type=Path)
    p.add_argument('--only',choices=['player','reel'])
    args=p.parse_args()
    if args.only!='reel':
        player(args.work)
    if args.only!='player':
        reel(args.work)
