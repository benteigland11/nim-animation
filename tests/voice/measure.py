"""Measure emitted PCM without importing the synthesis code."""
import json
from pathlib import Path
from subprocess import check_output
import sys

import numpy as np
from scipy.io.wavfile import read
from scipy.signal import correlate, correlation_lags, find_peaks

d=Path(sys.argv[1])

def samples(name,count):
    rate,pcm=read(d/(name+'.wav'))
    assert rate==48000 and pcm.shape==(count,) and pcm.dtype==np.int16
    y=pcm.astype(float)/32768
    peak=np.max(abs(y))
    assert .1<peak<.95
    print(name,count,'samples, peak %.2f dBFS'%(20*np.log10(peak)))
    return y

def pitch(x):
    # Normalized autocorrelation over a common window, 90 to 260 Hz.
    ref=x[:12000]
    r=correlate(x,ref,mode='valid')
    power=np.r_[0,np.cumsum(x*x)]
    r/=np.sqrt((power[12000:]-power[:-12000])*np.dot(ref,ref))
    # Prefer the first strong peak. A second period can land closer to an integer sample.
    peaks=find_peaks(r[:535])[0]
    peaks=peaks[(peaks>=185) & (peaks<=533)]
    lag=peaks[r[peaks]>=r[peaks].max()-.003][0]
    return 48000/lag,r[lag]

vowels=samples('controls',252000).reshape(7,36000)
rhos=[]
for y,hz in zip(vowels,[125,125,125,125,185,125,125]):
    measured,rho=pitch(y[6000:22000])
    assert abs(measured/hz-1)<.01 and rho>.6
    print('target',hz,'measured %.2f Hz, periodicity %.6f'%(measured,rho))
    rhos.append(rho)
assert np.array_equal(vowels[0],vowels[3])
assert rhos[-1]<rhos[0]-.001
words=samples('budget',144000).reshape(3,48000)
assert abs(words[:,35000:]).max()==0
assert np.max(abs(np.corrcoef(words)-np.eye(3)))<.95
for w in words:
    assert np.max(abs(w[18480:21456]))>.02 and np.max(abs(w[30864:31824]))>.02

if '--movie' in sys.argv:
    file=str(d/'corin.mp4')
    video,audio=json.loads(check_output(['ffprobe','-v','error','-count_frames',
            '-show_streams','-of','json',file]))['streams']
    assert video['avg_frame_rate']=='24/1' and int(video['nb_read_frames'])==72
    assert int(audio['sample_rate'])==48000 and audio['channels']==1
    for stream in (video,audio):
        assert float(stream['start_time'])==0 and float(stream['duration'])==3
    decoded=np.frombuffer(check_output(['ffmpeg','-v','error','-i',file,'-map','0:a',
                                       '-f','f32le','-']),dtype='<f4')
    # AAC may pad the last block beyond the container's presentation interval.
    extra=len(decoded)-words.size
    assert 0<=extra<1024 and np.max(abs(decoded))<1
    for y,w in zip(decoded[:words.size].reshape(words.shape),words):
        lag=correlation_lags(len(y),len(w))[np.argmax(correlate(y,w))]
        similarity=np.corrcoef(y,w)[0,1]
        assert lag==0 and similarity>.98
        print('AAC aligned at sample',lag,'correlation %.5f'%similarity)
    print('72 frames. End padding outside presentation interval',extra,'samples')
