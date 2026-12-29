"""Review the same performance with captioned dialogue and production effects."""
import json
from pathlib import Path
import subprocess
import sys
import wave

import numpy as np
from sound import drawer, reading_room


def print_take(d):
    out = d / 'review'
    sheet = json.loads((d / 'take1.json').read_text())
    count = sheet['frames']
    sound, _ = drawer(sheet['foley'])
    mix = reading_room(sheet, np.zeros(count * 2000), sound)
    with wave.open(str(d / 'effects.wav'), 'wb') as w:
        w.setparams((2, 2, 48000, 0, 'NONE', ''))
        w.writeframes(np.rint(mix * 32767).astype('<i2').tobytes())
    # Reserve caption space below the frame to keep the lips visible.
    style = 'FontName=DejaVu Sans,FontSize=15.5,Outline=0,Shadow=0,MarginV=20,Alignment=2'
    video = f"pad=iw:2*ceil(iw*9/32):0:0:black,subtitles=budget.srt:force_style='{style}'"
    subprocess.run(['ffmpeg','-loglevel','error','-y','-framerate','24','-i','../v1/%06d.ppm',
                    '-i','../effects.wav','-vf',video,'-pix_fmt','yuv420p','-c:v','libx264',
                    '-crf','13','-c:a','aac','-b:a','128k','-movie_timescale','48000',
                    '-movflags','+faststart','captioned.mp4'], cwd=out, check=True)
    info = json.loads(subprocess.check_output(['ffprobe','-v','error','-show_streams','-of','json',
                                              str(out / 'captioned.mp4')]))
    picture, audio = info['streams']
    assert int(picture['nb_frames']) == count and audio['duration_ts'] == len(mix)


if __name__ == '__main__':
    print_take(Path(sys.argv[1]))
