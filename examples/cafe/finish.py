"""Verify the delivered cut and print a script with frames from the movie."""
import sys
import textwrap
from pathlib import Path
from PIL import Image, ImageDraw

from score import length, title
from review import verify, font

panels = [
    (60, [0]), (300, [1]), (455, [2]),
    (580, [3]), (686, [4]), (768, [5]),
    (1120, [7]), (1555, [8, 9]), (1738, [10, 11])
]


def script(out, frames, rows):
    paper = '#fcf2df'
    ink = '#143b36'
    accent = '#994a2e'
    page = Image.new('RGB', (2784, 1776), paper)
    d = ImageDraw.Draw(page)
    caps = font('Inter:style=SemiBold', 22)
    line = font('Liberation Serif', 30)
    small = font('Liberation Serif', 24)
    d.text((80, 33), 'You Quit', font=font('Liberation Serif:style=Italic', 108), fill=ink)
    d.text((2700, 97), 'CORIN DACE     /     TOVIN RELL     /     EDRIN VALE', font=caps, fill=accent, anchor='rm')
    d.line((84, 174, 2700, 174), fill=ink, width=3)
    for i, (image, (_, indices)) in enumerate(zip(frames, panels, strict=True)):
        x, y = 84 + 884 * (i % 3), 214 + 514 * (i // 3)
        page.paste(image.resize((848, 353), Image.Resampling.LANCZOS), (x, y))
        cy = y + 388
        for index in indices:
            cue = rows[index]
            d.text((x, cy), cue['role'].upper(), font=caps, fill=accent, anchor='lm')
            content = cue['text'].replace("'", '’')
            use_font = line if len(content) <= 58 else small
            wrapped = textwrap.wrap(content, width=48 if use_font == line else 58)[:3]
            for wl in wrapped:
                d.text((x + 106, cy), wl, font=use_font, fill=ink, anchor='lm')
                cy += 34 if use_font == line else 28
            cy += 6
    page.save(out / (title + '-Script.jpg'), quality=95, subsampling=0)


if __name__ == '__main__':
    # 28 inspection frames spanning all 16 shots (multiple of 4 for review contact sheet)
    insp = (
        0, 60, 150, 215,
        216, 300, 405, 406,
        455, 509, 510, 580,
        669, 686, 712, 768,
        834, 920, 998, 1120,
        1255, 1380, 1500, 1555,
        1645, 1738, 1835, 1960
    )
    verify(Path(sys.argv[1]), title, length, script, tuple(f for f, _ in panels), insp)
