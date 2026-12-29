"""Optional captions from the same recorded words, and final picture/sound checks."""
import json
from pathlib import Path
import sys
import textwrap

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'long_way'))
from review import verify


def timestamp(tick):
    seconds, ms = divmod((tick+24)//48,1000)
    minutes, seconds = divmod(seconds,60)
    hours, minutes = divmod(minutes,60)
    return f'{hours:02}:{minutes:02}:{seconds:02},{ms:03}'


def captions(out, rows):
    # Word counts per subtitle, keeping the last word of the monologue a surprise.
    chunks = [[5,6], [1,6,6], [5,8], [5,6,4], [2], [2,3], [1,5,3],
              [2,4,4,4,6,6,6,6,4,1], [6], [5], [1,4], [3,3,2]]
    cues = []
    for row, counts in zip(rows, chunks, strict=True):
        words = row['text'].replace('-','- ').split()
        marks = row['windows']
        assert len(words)==len(marks)==sum(counts), (words,counts)
        offset = 0
        for count in counts:
            end = offset+count
            text = ' '.join(words[offset:end]).replace('- ','-')
            first = row['start']+marks[offset][2]
            past = row['start']+marks[end-1][3]
            cues.append((first,past,text))
            offset = end
    lines = []
    for i,(a,b,text) in enumerate(cues):
        following = cues[i+1][0] if i+1<len(cues) else 1983*2000
        b = min(following-960,max(b+11040,a+48000))
        assert a<b and len(textwrap.wrap(text,36))<=2
        lines.extend([str(i+1),timestamp(a)+' --> '+timestamp(b),textwrap.fill(text,36),''])
    (out/'You-Quit.srt').write_text('\n'.join(lines)+'\n')


def still(out, frames, rows):
    frames[0].save(out/'You-Quit.jpg',quality=96,subsampling=0)


if __name__=='__main__':
    out = Path(sys.argv[1])
    captions(out,json.loads((out/'.work'/'timing.json').read_text()))
    if '--captions' not in sys.argv:
        manifest = out/'.work'/'film'/'final.json'
        size = json.loads(manifest.read_text()) if manifest.is_file() else dict(width=1152,height=480)
        inspection = (0,37,117,121,175,217,318,355,389,424,528,549,
                      608,630,674,695,752,817,856,920,961,999,1060,1154,
                      1201,1265,1285,1383,1420,1452,1470,1519,1566,1605,1624,1650,
                      1700,1749,1771,1808,1863,1882,1936,1982)
        camera = out/'.work'/'camera'
        if camera.is_file() and camera.read_text().strip() == 'booth':
            # One row per shot, including both sides of each cut.
            inspection = (0,18,84,137, 138,147,289,317, 318,343,364,467,
                          468,480,538,638, 639,672,705,821, 822,860,946,968,
                          969,1000,1154,1190, 1191,1247,1287,1292, 1293,1332,1404,1496,
                          1497,1605,1624,1676, 1677,1700,1749,1757, 1758,1771,1927,1982)
        if camera.is_file() and camera.read_text().strip() in ('film', 'story'):
            cuts = json.loads((out/'.work'/'cuts.json').read_text())
            inspection = tuple(a + (b-a-1)*k//3 for a,b in zip(cuts,cuts[1:]) for k in range(4))
        verify(out, 'You-Quit', 1983, still, (37,), inspection,
               width=size['width'], height=size['height'])
