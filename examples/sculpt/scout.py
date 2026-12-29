"""Lay out a Sculpt survey from its real camera frames and projection checks."""
import argparse
import json
from pathlib import Path
import subprocess
from PIL import Image, ImageDraw, ImageFont


def font(name, size):
    face = subprocess.check_output(['fc-match', '-f', '%{file}', name], text=True)
    return ImageFont.truetype(face, size)


def sheet(path, title, pick=None):
    cells = json.loads((path/'survey.json').read_text())
    if not cells or pick is not None and not 1 <= pick <= len(cells):
        raise ValueError('Expected a survey and a valid selection')
    first = cells[0]
    columns = len({item['mm'] for item in cells})
    width, height, gap = 540, 225, 22
    rows = (len(cells)+columns-1)//columns
    stride = height+94
    ink, paper, mint, amber = '#121715', '#faf5e9', '#8ce0c2', '#ffba78'
    image = Image.new('RGB', (columns*(width+gap)+gap, 136+stride*rows), ink)
    draw = ImageDraw.Draw(image)
    label = font('DejaVu Sans Mono', 18)
    bold = font('Inter:style=SemiBold', 23)
    draw.text((gap, 22), title, font=font('Liberation Serif', 50), fill=paper)
    draw.text((gap, 90), f"SHOT {first['shot']:02}    /    FRAME {first['frame']:04}    /    {first['subject'].upper()}",
              font=label, fill=mint)
    draw.text((image.width-gap, 90), "SCULPT    /    CAMERA SURVEY", anchor='ra', font=label, fill=mint)
    for n, item in enumerate(cells, 1):
        if (item['shot'], item['frame']) != (first['shot'], first['frame']):
            raise ValueError('Compare the same shot and frame')
        x = gap + (n-1)%columns*(width+gap)
        y = 136 + (n-1)//columns*stride
        with Image.open(path/item['file']) as frame:
            if frame.width*height != width*frame.height:
                raise ValueError('Expected a 2.4:1 survey')
            image.paste(frame.resize((width, height), Image.Resampling.LANCZOS), (x, y))
        if n == pick:
            draw.rectangle((x-4,y-4,x+width+3,y+height+3), outline=mint, width=4)
        draw.text((x,y+height+10), f"{n:02}    {item['mm']:g} mm    /    {item['arc']:+g}°",
                  font=bold, fill=mint if n == pick else paper)
        if n == pick:
            draw.text((x+width,y+height+14), 'SELECTED', anchor='ra', font=label, fill=mint)
        checks = ', '.join(item['issues'])
        text = f"Focus {item['focus']:.2f} m   ·   " + (checks or f"Headroom {item['headroom']:.0%}")
        draw.text((x,y+height+47), text, font=label, fill=amber if checks else '#b6c5bd')
    image.save(path/'survey.jpg', quality=95, subsampling=0)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('survey', type=Path)
    parser.add_argument('--title', default='Camera study')
    parser.add_argument('--pick', type=int)
    args = parser.parse_args()
    sheet(args.survey, args.title, args.pick)
