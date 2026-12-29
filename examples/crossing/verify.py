"""Decode the actual delivery encodes, including the very last picture."""
import json, subprocess as sp, sys
import numpy as np

with open(sys.argv[1]) as stream:
    edit = json.load(stream)
frames, fps = edit['frames'], edit['fps']
duration = frames / fps
for path in sys.argv[2:]:
    v,a=json.loads(sp.check_output(['ffprobe','-v','error','-count_frames','-show_streams','-of','json',path]))['streams']
    assert int(v['nb_read_frames'])==frames and abs(float(v['duration'])-duration)<1e-5
    assert v['avg_frame_rate']==f'{fps}/1' and abs(float(a['duration'])-duration)<.02
    assert a['channels']==2 and a['sample_rate']=='48000'
    def decode(args):
        return sp.check_output(['ffmpeg','-v','error','-xerror','-i',path]+args+['-'])
    pixels=decode(['-vf','scale=168:72','-pix_fmt','gray','-f','rawvideo'])
    audio=np.frombuffer(decode(['-f','f32le']),dtype=np.float32)
    n=168*72
    uniq=len(set(pixels[i:i+n] for i in range(0,len(pixels),n)))
    print(path,v['width'],v['height'],v['duration'],'unique',uniq,'peak',np.max(np.abs(audio)))
    assert uniq==frames and len(pixels)==frames*n and 0.2<np.max(np.abs(audio))<1
