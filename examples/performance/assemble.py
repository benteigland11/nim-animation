"""Assemble the compiled rehearsal with its 48 kHz dialogue and prop motion."""
from pathlib import Path
import json, shutil, subprocess, sys, textwrap, wave
import numpy as np
from sound import drawer, reading_room
root=Path(__file__).resolve().parents[2]

def mix_track(d,version,name,stems=root/"examples/performance",room=False):
    data=json.loads((d/f'take{version}.json').read_text())
    count=data['frames']
    track=np.zeros(count*2000,dtype='<i2')
    tail=0
    if all('delivery' in line for line in data['lines']):
        stems = stems/'readings'
    for line in data['lines']:
        who=line['speaker']
        with wave.open(str(stems/f'{who}.wav')) as src:
            assert src.getnchannels()==1 and src.getsampwidth()==2
            assert src.getframerate()==48000 and src.getnframes()==line['samples']
            offset=line['tick']
            assert offset>=tail
            tail=offset+line['samples']
            track[offset:tail]=np.frombuffer(src.readframes(line['samples']),dtype='<i2')
    effects,arrivals=drawer(data['foley'])
    for e,a in zip(data['foley']['impacts'],arrivals):
        assert a['arrival']==e['tick']+round(e['distance']*48000/343)
    assert not effects[:tail].any() and np.max(np.abs(effects))>.05
    print(name,arrivals)
    total=reading_room(data,track,effects) if room else effects+track[:,None].astype(float)/32768
    assert np.abs(total).max()<=1
    track=np.rint(total*32767).astype('<i2')
    wav=d/f'{name}.wav'
    with wave.open(str(wav),'wb') as w:
        w.setparams((2,2,48000,0,'NONE',''))
        w.writeframes(track.tobytes())
    return track,wav,count

def captions(lines):
    def stamp(t):
        seconds, ms = divmod(round(t / 48), 1000)
        minutes, sec = divmod(seconds, 60)
        hour, minute = divmod(minutes, 60)
        return f'{hour:02}:{minute:02}:{sec:02},{ms:03}'
    for i, line in enumerate(lines, 1):
        t = line['tick']
        yield f"{i}\n{stamp(t)} --> {stamp(t + line['samples'])}\n{textwrap.fill(line['text'], 42)}\n"


def movie(d,out,version,name,stems=root/"examples/performance",room=False):
    track,wav,count=mix_track(d,version,name,stems,room)
    subtitle = []
    if room:
        sub = out/f'{name}.srt'
        data = json.loads((d/f'take{version}.json').read_text())
        sub.write_text('\n'.join(captions(data['lines'])))
        subtitle = ['-i', str(sub), '-c:s', 'mov_text', '-metadata:s:s:0', 'language=eng',
                    '-disposition:s:0', '0']
    dest=out/f'{name}.mp4'
    subprocess.run(['ffmpeg','-y','-loglevel','error','-framerate','24','-i',str(d/f'v{version}'/'%06d.ppm'),
                    '-i',str(wav),*subtitle,'-c:v','libx264','-crf','13','-pix_fmt','yuv420p','-c:a','aac',
                    '-b:a','128k','-movie_timescale','48000','-movflags','+faststart',str(dest)],check=True)
    v,a,*extra=json.loads(subprocess.check_output(['ffprobe','-v','error','-show_streams','-of','json',str(dest)]))['streams']
    if room: assert len(extra)==1 and extra[0]['codec_name']=='mov_text'
    assert v['avg_frame_rate']=='24/1' and int(v['nb_frames'])==count
    assert a['sample_rate']=='48000' and a['duration_ts']==len(track)
    decoded=subprocess.check_output(['ffmpeg','-loglevel','error','-i',str(dest),'-f','s16le','-'])
    actual=np.frombuffer(decoded,dtype='<i2').reshape(-1,2)[:len(track)]
    corr=np.corrcoef(actual.ravel(),track.ravel())[0,1]
    assert corr>0.98
    print(name,count,'frames',len(track),'samples, decoded audio correlation',round(corr,6))
    shutil.copyfile(d/f'take{version}.json',out/f'take{version}.json')
    return track

if __name__=='__main__':
    d=Path(sys.argv[1])
    out=d/'review'
    out.mkdir(exist_ok=True)
    if '--room' in sys.argv:
        movie(d,out,1,'budget',room=True)
    else:
        movie(d,out,1,'rehearsal')
