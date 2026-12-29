"""Build a standalone illustrated screenplay from a frozen player's reading JSON."""
import argparse
from base64 import b64encode
from html import escape
from io import BytesIO
import json
from pathlib import Path
import re
import subprocess
from textwrap import dedent

from PIL import Image


CSS = """
:root{color-scheme:dark;--ink:#101715;--text:#fbf6e9;--mint:#8fdbc2;--gold:#ffbe7c;--mute:#a4b5ac}
*{box-sizing:border-box}body{margin:0;background:var(--ink);color:var(--text);font:16px system-ui}
main{width:min(94%,1360px);margin:auto;padding:36px 0 80px}
header,section{display:grid;grid-template-columns:1fr 1fr;gap:4%;padding:36px 0;border-bottom:1px solid #385045}
header{align-items:center}header p{line-height:1.55;color:var(--mute);margin:10px 0}
h1{font:normal clamp(54px,6vw,100px)/1 Georgia,serif;letter-spacing:-.04em;margin:20px 0}
small,nav,summary,figcaption{font:13px/1.5 monospace;letter-spacing:.04em;color:var(--mute)}
small,b,summary{color:var(--mint)}strong{color:var(--gold);font-weight:500}
nav{display:flex;gap:.4em;flex-wrap:wrap;margin:20px 0 0}
a{color:var(--mint);text-decoration:none;padding:4px 8px;border:1px solid #385045}
a:hover,a:focus{color:var(--ink);background:var(--mint)}summary{cursor:pointer;padding:15px 0}
figure{margin:0;align-self:start;position:sticky;top:16px}section>div,figure{min-width:0}
figcaption{display:flex;justify-content:space-between;margin:0 0 10px;gap:12px}
img,video{width:100%;aspect-ratio:2.4;display:block;background:#080f0c}video{margin-top:6px}
pre{margin:0;white-space:pre-wrap;overflow-wrap:anywhere;font:clamp(14px,1.2vw,18px)/1.6 monospace;color:#c3d1c8}
i{color:var(--text);font-style:normal}em{font-style:normal;color:var(--mint)}
@media(max-width:850px){section,header{display:flex;flex-direction:column;gap:22px;align-items:stretch;padding:24px 0}
figcaption{font-size:11px;letter-spacing:0}figcaption b,figcaption strong{white-space:nowrap}figcaption{flex-wrap:wrap;gap:2px}figure{width:100%;position:static;order:-1}main{width:90%;padding-top:8px}}
@media print{figure{position:static}section{break-inside:avoid}nav{display:none}}
"""


def code(lines):
    def highlight(line):
        parts = re.split(r'("[^"]*")', line)
        for i, text in enumerate(parts):
            if i % 2:
                parts[i] = f'<i>{escape(text)}</i>'
            else:
                parts[i] = re.sub(r'\b(close|cutTo|establish|frameOn|travel|rackFocus|push|atFrame|atSecond)\b',
                                  r'<strong>\1</strong>', escape(text))
                parts[i] = re.sub(r'\b(onWord|afterWord|onLine|afterLine|silence|hold|roles|interior|exterior|screenplay|company|act|scene|featuring)\b',
                                  r'<em>\1</em>', parts[i])
        return ''.join(parts)
    source = dedent('\n'.join(lines)).strip('\n')
    return '<pre>' + '\n'.join(map(highlight, source.splitlines())) + '</pre>'


def image(path):
    buf = BytesIO()
    with Image.open(path) as im:
        im.thumbnail((1536, 640), Image.Resampling.LANCZOS)
        im.save(buf, 'JPEG', quality=94, subsampling=0)
    return 'data:image/jpeg;base64,' + b64encode(buf.getvalue()).decode()


def shot_sources(spec):
    src, cuts, fps = spec['source'].splitlines(), spec['cuts'], spec['fps']
    starts = [n-1 for n in spec['lines']]
    if (not starts or len(starts)+1!=len(cuts) or fps<=0 or cuts[0]!=0 or
            any(a>=b for a,b in zip(cuts,cuts[1:])) or any(n<0 or n>=len(src) for n in starts)):
        raise ValueError('The source and cut list do not match')
    # Only bring along an enclosing timing block, never the scene or act.
    # The base indentation is different in inline feature scenes.
    for i,n in enumerate(starts):
        indent = len(src[n]) - len(src[n].lstrip())
        for j in range(n-1,-1,-1):
            text = src[j].strip()
            if text and len(src[j])-len(src[j].lstrip()) < indent:
                if re.match(r'(onWord|afterWord|onLine|afterLine|atFrame)\b', text):
                    starts[i] = j
                break
    if sorted(set(starts))!=starts:
        raise ValueError('The source and cut list do not match')
    return src, starts


def reading(spec, frames, clips):
    src, starts = shot_sources(spec)
    cuts, fps = spec['cuts'], spec['fps']
    header = next(i for i,s in enumerate(src) if '= scene(' in s or s.lstrip().startswith('screenplay('))
    title = escape(spec['title'])
    slug = ('INT.' if spec['inside'] else 'EXT.') + ' ' + spec['place'] + '  /  ' + spec['time']
    if any(i<1 or i>len(starts) for i in clips):
        raise ValueError('Clips must name a shot in the reading')
    motion = ''.join(f'<a href="#s{i}">Watch shot {i:02} with sound ▸</a>' for i in clips)
    pages = [f'<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">',
             f'<title>{title} · Illustrated screenplay</title><style>{CSS}</style><main id="top">',
             f'<header><div><small>SCULPT &nbsp; / &nbsp; DIRECTOR’S READING</small><h1>{title}</h1>',
             f'<p>{escape(slug.upper())} &nbsp; · &nbsp; {len(starts)} shots &nbsp; · &nbsp; {fps} fps</p>',
             '<nav aria-label="Go to shot">' + ''.join(f'<a href="#s{i}">{i:02}</a>' for i in range(1,len(starts)+1)) + motion + '</nav></div>',
             '<div>'+code(src[header:starts[0]])+'<details><summary>Set and camera bindings</summary>'+code(src[:header])+'</details></div></header>']
    frames = {int(p.stem): p for p in frames.glob('*.ppm') if p.stem.isnumeric()}
    for i,(a,b) in enumerate(zip(cuts,cuts[1:]),1):
        inside = [f for f in frames if a<=f<b]
        if not inside:
            raise ValueError(f'No frame for shot {i}')
        f = min(inside,key=lambda x:abs(x-(a+b)/2))
        picture = image(frames[f])
        media = f'<img src="{picture}" alt="Shot {i}, frame {f}">'
        label = f'STILL {f:04}'
        if i in clips:
            video = b64encode(clips[i].read_bytes()).decode()
            media = f'<video controls playsinline preload="metadata" poster="{picture}" src="data:video/mp4;base64,{video}"></video>'
            label = f'PLAY WITH SOUND · {(b-a)/fps:.1f} s'
        text = code(src[starts[i-1]:starts[i] if i<len(starts) else len(src)])
        pages.append(f'<section id="s{i}"><div>{text}</div><figure><figcaption><b>SHOT {i:02} &nbsp; / &nbsp; {a:04}–{b-1:04}</b>'
                     f'<strong>{label}</strong></figcaption>{media}</figure></section>')
    return ''.join(pages)+'<nav><a href="#top">Back to the opening</a></nav></main></html>'


def playback(spec, frames, movie):
    """Embed the continuous take once. Seek and show source by compiled shot."""
    src, starts = shot_sources(spec)
    cuts, fps = spec['cuts'], spec['fps']
    probe = json.loads(subprocess.check_output([
        'ffprobe','-v','error','-select_streams','v:0','-show_entries',
        'stream=nb_frames,avg_frame_rate','-of','json',movie]))['streams'][0]
    num, den = map(int,probe['avg_frame_rate'].split('/'))
    if num != fps*den or int(probe['nb_frames']) != cuts[-1]:
        raise ValueError('The movie and the compiled reading have different clocks')
    buttons, pages = [], []
    for i, (a,b) in enumerate(zip(cuts,cuts[1:])):
        label = src[spec['lines'][i]-1].strip()
        buttons.append(f'<button data-first="{a}" aria-label="Shot {i+1}, {escape(label)}" '
                       f'title="{escape(label)}">{i+1:02}</button>')
        end = starts[i+1] if i+1<len(starts) else len(src)
        pages.append(f'<section hidden><div class="meta"><b>Shot {i+1:02}</b>'
                     f'<span>{a:04} – {b-1:04}</span></div>{code(src[starts[i]:end])}</section>')
    template = Path(__file__).with_name('watch.html').read_text()
    parts = dict(TITLE=escape(spec['title']), FPS=str(fps), LAST=str(cuts[-1]-1),
                 HEADING=escape(('INT. ' if spec['inside'] else 'EXT. ')+spec['place']+' / '+spec['time']),
                 POSTER=image(frames/'0000.ppm'), MOVIE=b64encode(movie.read_bytes()).decode(),
                 SHOTS=''.join(buttons), PAGES=''.join(pages), SETUP=code(src[:starts[0]]))
    return re.sub(r'@@([A-Z]+)@@',lambda m:parts[m[1]],template)


if __name__=='__main__':
    args=argparse.ArgumentParser(description=__doc__)
    args.add_argument('manifest',type=Path)
    args.add_argument('frames',type=Path)
    args.add_argument('output',type=Path)
    media=args.add_mutually_exclusive_group()
    media.add_argument('--clip',nargs=2,action='append',default=[],metavar=('SHOT','MP4'))
    media.add_argument('--movie',type=Path,help='Embed a full movie with synchronized shot directions')
    a=args.parse_args()
    spec=json.loads(a.manifest.read_text())
    page=playback(spec,a.frames,a.movie) if a.movie else reading(spec,a.frames,{int(i):Path(p) for i,p in a.clip})
    a.output.write_text(page)
