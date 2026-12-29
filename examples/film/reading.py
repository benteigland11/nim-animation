"""Print the story in order beside the review edit. No player dependencies."""
from base64 import b64encode
from html import escape
import json
from pathlib import Path
import re
import sys

HEAD = """<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<style>
:root{color-scheme:dark;--bg:#111918;--rule:#364542;--ink:#f9f3e4;--dim:#a7bbb5;--a:#eeb57e;--b:#8ed3bf}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--ink);font:16px/1.55 system-ui}
main{display:grid;grid-template-columns:1.12fr 1fr;gap:5%;max-width:1640px;margin:auto;padding:4vw}
aside,article{min-width:0}aside{position:sticky;align-self:start;top:3vh}
small,h2,button,summary,footer{font:13px/1.5 monospace;letter-spacing:.045em}
small,h2{color:var(--b);text-transform:uppercase}h1{font:normal clamp(42px,4.4vw,80px)/1.05 Georgia,serif;letter-spacing:-.05em;margin:15px 0 24px}
h2{border-bottom:1px solid var(--rule);padding-bottom:12px;margin:32px 0 4px}
video{width:100%;display:block;aspect-ratio:2.4;background:#000}
footer,nav{display:flex;gap:8px;flex-wrap:wrap;justify-content:space-between}
footer{margin:12px 0;color:var(--dim)}nav{justify-content:flex-start}
button{border:1px solid var(--rule);border-radius:3px;cursor:pointer;color:var(--ink);background:transparent;padding:7px 11px}
button:hover,button[aria-current=true]{background:var(--b);color:var(--bg)}
p{margin:.65em 0;color:#d9e1da}aside details pre{max-height:32vh;overflow:auto}aside p{font-size:14px;color:var(--dim)}
summary{cursor:pointer;color:var(--a);padding:9px 0}
pre{font:14px/1.6 monospace;white-space:pre-wrap;overflow-wrap:anywhere;color:#dbe9e4}
section{padding:16px 0 16px 18px;border-left:2px solid var(--rule);margin:18px 0}
section.active{border-color:var(--a);background:linear-gradient(90deg,#23302b,transparent)}
section button{text-align:left;padding:0;border:0;color:var(--a);text-transform:uppercase;font-weight:bold}
section button:hover{color:white;background:transparent}
h3{font:normal 26px Georgia,serif;margin:8px 0}
blockquote{margin:16px 6% 12px;font:21px/1.32 Georgia,serif}
blockquote small{display:block;margin-bottom:.25em}
@media(max-width:850px){main{display:block;padding:5%}aside{position:static}article{margin-top:32px}
h1{font-size:42px}footer{font-size:11px}section{padding:12px}blockquote{margin:16px 0}}
</style>"""

SCRIPT = """
const v=document.querySelector('video'),rows=[...document.querySelectorAll('section')];
const links=[...document.querySelectorAll('nav button')],fps=Number(v.dataset.rate);
let last=-1;
function update(){
 const f=Math.min(Number(v.dataset.frames)-1,Math.floor(v.currentTime*fps+.0001));
 const i=rows.findLastIndex(r=>Number(r.dataset.first)<=f);
 if(i<0)return;
 if(last!==i){
  rows.forEach((r,k)=>r.classList.toggle('active',i===k));
  links.forEach((b,k)=>b.setAttribute('aria-current',i===k));
  last=i;
 }
 const a=rows[i].dataset;
 document.querySelector('#where').textContent=a.title+'  /  '+(f-Number(a.first)+Number(a.origin));
 document.querySelector('#frame').textContent='Film frame '+f;
}
function seek(i){
 v.currentTime=Number(rows[i].dataset.first)/fps;
 if(matchMedia('(max-width:850px)').matches)v.scrollIntoView({block:'center'});
 else rows[i].scrollIntoView({block:'center'});
 update();v.play();
}
links.forEach((b,i)=>b.onclick=()=>seek(i));
rows.forEach((r,i)=>r.querySelector('button').onclick=()=>seek(i));
v.addEventListener('seeked',update);
v.addEventListener('timeupdate',update);
v.addEventListener('play',()=>{function step(){update();if(!v.paused)requestAnimationFrame(step)}step()});
update();
"""


def page(edit,reading,movie):
    movie64=b64encode(movie.read_bytes()).decode('ascii')
    review=edit['review']
    fps=review['fps']
    full=edit['film']
    if reading['cuts']!=edit['boothCuts']:
        raise ValueError('Wrong café reading')
    source=reading['source'].splitlines()
    title=escape(full['title'])
    players={}
    for row in full['scenes']:
        for c in row['players']:
            players.setdefault(c['name'],c['style'])
    cast=' &nbsp; / &nbsp; '.join(escape(f'{name} · {style}') for name,style in players.items())
    parts=[HEAD,f'<title>{title}</title><main><aside><small>Sculpt &nbsp; / &nbsp; Screenplay study</small>',
           f'<h1>{title}</h1><video controls playsinline preload="metadata" data-rate="{fps}" data-frames="{review["frames"]}" src="data:video/mp4;base64,{movie64}"></video>',
           '<footer><span id="where"></span><span id="frame"></span></footer><nav>']
    for i,s in enumerate(review['scenes'],1):
        parts.append(f'<button>{i:02} {escape(s["title"])}</button>')
    parts.extend(['</nav>',f'<p>Review cut · {review["frames"]/fps:.2f} s &nbsp; / &nbsp; Full plan · {full["frames"]/fps:.3f} s</p>',
                  '<p>The review plays one café shot. The full scene has twelve. The train, call and viewport are silent studies.</p>',
                  '<details><summary>Read the Nim screenplay</summary><pre>'+escape(edit['source'])+'</pre></details>',
                  f'</aside><article><small>Company</small><p>{cast}</p>'])
    act=''
    for i,s in enumerate(review['scenes'],1):
        if act!=s['act']:
            act=s['act']
            parts.append(f'<h2>{escape(act)}</h2>')
        slug=('INT. ' if s['inside'] else 'EXT. ')+s['place']+' — '+s['time']
        heading=escape(s['title'])
        parts.append(f'<section data-title="{heading}" data-first="{s["first"]}" data-origin="{s["localFirst"]}">'
                     f'<button>▶ &nbsp; {i:02} &nbsp; {escape(slug)}</button><h3>{heading}</h3>')
        if s['action']:
            parts.append('<p>'+escape(s['action'])+'</p>')
        if s['id']=='booth':
            number=s['shots'][0]['number']
            end=reading['lines'][number]-1 if number<len(reading['lines']) else len(source)
            fragment=source[reading['lines'][number-1]-1:end]
            speaker=fragment[0].split()[-1]
            for line in fragment:
                match=re.search(r'continues "(.+)"',line)
                if match:
                    parts.append(f'<blockquote><small>{escape(speaker)}</small>{escape(match[1])}</blockquote>')
                elif 'silence ' in line:
                    parts.append('<p>A pause.</p>')
            parts.append(f'<details open><summary>Shot {number} · exact directions</summary><pre>'+escape('\n'.join(fragment).rstrip())+'</pre></details>')
            parts.append('<details><summary>Read all twelve café shots</summary><pre>'+escape(reading['source'])+'</pre></details>')
        parts.append('</section>')
    return ''.join(parts)+'</article></main><script>'+SCRIPT+'</script></html>'


if __name__=='__main__':
    edit,reading,movie=map(Path,sys.argv[1:])
    movie.with_suffix('.html').write_text(page(json.loads(edit.read_text()),json.loads(reading.read_text()),movie))
