"""Conform the short edit to local renders. The Nim plan owns every cut."""
import argparse
import json
from fractions import Fraction
from pathlib import Path
import subprocess
import tempfile
import wave


def probe(file):
    return json.loads(subprocess.check_output([
        'ffprobe','-v','error','-select_streams','v:0','-show_streams',
        '-show_chapters','-of','json',str(file)]))


def conform(plan, pictures, mixes, target):
    fps = plan['fps']
    inputs, filters = [], []
    chapters = [';FFMETADATA1']
    with tempfile.TemporaryDirectory() as tmp:
        master = Path(tmp)/'mix.wav'
        with wave.open(str(master), 'wb') as dest:
            dest.setparams((2,2,48000,0,'NONE','PCM'))
            for i,s in enumerate(plan['scenes']):
                name = s['id']
                src = pictures[name]
                a,b = s['localFirst'],s['localPast']
                if src.is_dir():
                    for f in range(a,b):
                        if not (src/f'{f:04d}.ppm').is_file():
                            raise FileNotFoundError(f'{name} missing frame {f}')
                    inputs += ['-framerate',str(fps),'-start_number',str(a),'-i',str(src/'%04d.ppm')]
                    a,b = 0,b-a
                else:
                    track = probe(src)['streams'][0]
                    if Fraction(track['r_frame_rate'])!=fps or int(track['nb_frames'])<b:
                        raise ValueError(f'Invalid rate or missing frames in {name}')
                    inputs += ['-i',str(src)]
                filters.append(f'[{i}:v]trim=start_frame={a}:end_frame={b},setpts=PTS-STARTPTS,'
                    'scale=1152:480:force_original_aspect_ratio=increase:flags=lanczos:out_color_matrix=bt709,'
                    f'crop=1152:480,setsar=1,format=yuv420p[v{i}]')
                chapters += ['[CHAPTER]',f'TIMEBASE=1/{fps}',f'START={s["first"]}',f'END={s["past"]}',f'title={s["title"]}']
                count = s['pastSample']-s['startSample']
                if name in mixes:
                    with wave.open(str(mixes[name]),'rb') as w:
                        if w.getparams()[:3]!=(2,2,48000) or w.getnframes()<s['sourcePastSample']:
                            raise ValueError(f'Check mix length or PCM format for {name}')
                        w.setpos(s['sourceSample'])
                        data=w.readframes(s['sourcePastSample']-s['sourceSample'])
                        dest.writeframes(data[:count*4].ljust(count*4,b'\0'))
                else:
                    dest.writeframes(bytes(count*4))
            if dest.tell()!=plan['samples']:
                raise ValueError('Sound and picture disagree')
        meta=Path(tmp)/'chapters.txt'
        meta.write_text('\n'.join(chapters)+'\n')
        n=len(plan['scenes'])
        filters.append(''.join(f'[v{i}]' for i in range(n))+f'concat=n={n}:v=1:a=0[film]')
        subprocess.run(['ffmpeg','-nostdin','-v','error','-y',*inputs,'-i',str(master),
            '-i',str(meta),'-filter_complex',';'.join(filters),'-map','[film]','-map',f'{n}:a',
            '-map_chapters',str(n+1),'-metadata','title='+plan['title'],'-r',str(fps),
            '-c:v','libx264','-threads','10','-crf','15','-colorspace','bt709','-color_primaries','bt709',
            '-color_trc','bt709','-c:a','aac','-b:a','192k','-movflags','+faststart',str(target)],check=True)
    info=probe(target)
    if int(info['streams'][0]['nb_frames'])!=plan['frames'] or len(info['chapters'])!=n:
        raise ValueError('Export disagrees with the edit plan')


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    for key in ['manifest','studies','booth','dest']:
        parser.add_argument(key,type=Path)
    args=parser.parse_args()
    args.dest.mkdir(parents=True,exist_ok=True)
    edit=json.loads(args.manifest.read_text())
    if json.loads((args.booth/'cuts.json').read_text())!=edit['boothCuts']:
        raise ValueError('Use the director’s reading with the matching shot boundaries')
    conform(edit['review'],{'approach':args.studies/'Ridge.mp4','booth':args.booth/'film',
        'call':args.studies/'Tovin-call.mp4','orbit':args.studies/'Tovin-orbit.mp4'},
        {'booth':args.booth/'mix.wav'},args.dest/'One-More-Morning.mp4')
