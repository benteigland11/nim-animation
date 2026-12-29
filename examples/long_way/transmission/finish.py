"""Illustrated shooting script plus picture and sync review."""
import sys
from pathlib import Path

from PIL import Image, ImageDraw

from worlds import length, shots
from review import verify, font


def board(out, frames, rows):
    page = Image.new('RGB',(2790,1870),'#15191b')
    d = ImageDraw.Draw(page)
    paper = '#f9edda'
    accent = '#e7ad77'
    small = font('Inter:style=SemiBold',22)
    line = font('Liberation Serif',36)
    d.text((83,40),'The Last Second',fill=paper,font=font('Liberation Serif:style=Italic',108))
    d.text((2703,106),'CORIN DACE     /     EDRIN VALE',font=small,fill=accent,anchor='rm')
    d.line((87,176,2703,176),fill=accent,width=2)
    names = ['Wind recording','The dry lake','Dune sea','Tidal shelf','Glacier',
             'First snow','Basalt channel','Black shore','Dune sea']
    starts = [0]+[shot[0] for shot in shots]
    for i,(picture,name) in enumerate(zip(frames,names)):
        x,y=87+884*(i%3),212+550*(i//3)
        d.text((x,y),f'{i+1:02}     {name.upper()}',font=small,fill=accent)
        d.text((x+848,y),f'{starts[i]/24:05.2f} s',font=small,fill=accent,anchor='ra')
        page.paste(picture.resize((848,353),Image.Resampling.LANCZOS),(x,y+42))
        if i==7:
            d.text((x,y+421),'A burst of static. A woman laughs.',fill=paper,
                   font=font('Liberation Serif:style=Italic',35))
        else:
            row=rows[min(i,7)]
            d.text((x,y+428),row['role'].upper(),font=small,fill=accent,anchor='lm')
            text=row['text'].replace('seconds to','seconds\nto')
            d.multiline_text((x+118,y+407),text,fill=paper,font=line,spacing=7)
    page.save(out/'The-Last-Second-Script.jpg',quality=95,subsampling=0)


if __name__=='__main__':
    verify(Path(sys.argv[1]), 'The-Last-Second', length, board,
           (32,113,143,184,234,290,328,389,467),
           (0,30,65,83,84,97,125,126,143,164,165,184,214,215,234,257,
            258,290,308,309,328,346,347,365,389,393,394,415,446,467,474,479))
