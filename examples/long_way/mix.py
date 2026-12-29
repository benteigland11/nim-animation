"""Keep the voices close. Let wind, bells and the train cross the picture cuts."""
from pathlib import Path
import json
import subprocess
import sys

import numpy as np
from scipy import signal
import soundfile as sf

from prepare import here, length, shots
sys.path.insert(0, str(here.parents[1]/'.cartograph/departments/sound-design'))
import dsp
from validate import audit_sfx

sr = 48000
n = length*2000
t = np.arange(n)/sr
rng = np.random.default_rng(81)


def ramp(start, end):
    return .5-.5*np.cos(np.pi*np.clip((t-start)/(end-start),0,1))


def gain(x, rms):
    return x*(rms/np.sqrt(np.mean(x*x)))


def stamp(samples):
    msec = round(samples/48)
    sec = msec // 1000
    return f'00:{sec//60:02}:{sec%60:02},{msec%1000:03}'


def dialogue(work, out, here, n, name, extra_cues=(), *, seats=None):
    score = json.loads((work/'timing.json').read_text())
    bus = np.zeros((2,n))
    subtitles = list(extra_cues)
    for i, row in enumerate(score):
        a, rate = sf.read(here/'voices'/f'{i}.wav')
        assert rate==sr and len(a)==row['samples']
        k = row['start']
        corin = row['role']=='corin'
        x = signal.sosfilt(signal.butter(2,75,'highpass',fs=sr,output='sos'),a)
        # Match vocal presence over the spoken part, excluding the handles.
        body = x[row['first']:row['last']]
        level, pan = ((.120,-.105) if corin else (.158,.105)) if seats is None else seats[row['role']]
        x *= level/np.std(body)
        bus[:,k:k+len(x)] += dsp.pan_mono(x,pan)
        start = k+row['first']
        stop = min(k+row['last']+9600, score[i+1]['start'] if i+1<len(score) else n)
        subtitles.append((start, stop, row['text']))
    subtitles = [f"{i+1}\n{stamp(start)} --> {stamp(stop)}\n{text}\n"
                 for i,(start, stop, text) in enumerate(sorted(subtitles))]
    (out/(name+'.srt')).write_text('\n'.join(subtitles)+'\n')
    dry = bus.copy()
    for side,k,g in [(0,532,.08),(1,601,.09),(1,1230,.047),(0,1440,.042),(0,2882,.028),(1,2898,.024)]:
        bus[side,k:] += dry[1-side,:-k]*g
    return bus


def mix(work, sources, out):
    bus = dialogue(work, out, here, n, 'The-Long-Way')
    # Recorded-in-engine location textures, with soft prelaps and tails.
    for j,rms in [(1,.010),(2,.013),(3,.012)]:
        first,_,name,off,_,_ = shots[j]
        stop = shots[5 if j==3 else j+1][0]
        source = subprocess.check_output(['ffmpeg','-v','error','-i',sources/(name+'.mp4'),
                                         '-vn','-ar','48000','-ac','2','-f','f32le','-'])
        x = np.frombuffer(source,'<f4').reshape(-1,2).T
        lo = (first-off)*2000
        gate = ramp(first/24-.32,first/24+.17)*(1-ramp(stop/24-.15,stop/24+.49))
        clip = gain(x,rms)*gate[lo:lo+x.shape[1]]
        bus[:,lo:lo+x.shape[1]] += dsp.apply_edge_fades(clip,155,180)
    sea = ramp(9.95,11.2)*(1-ramp(13.4,15.24))
    rolling = 1-ramp(2.24,4.1)+ramp(18.52,21)
    for side,channel in enumerate(bus):
        surf = (1+.43*np.sin(2.5*t+side*.3)) * sea
        channel += dsp.band_noise(n/sr,135,1220,rng)*(.014+.060*surf)
        channel += dsp.band_noise(n/sr,92,354,rng)*(.022+.063*rolling+.038*surf)
        channel += dsp.band_noise(n/sr,540,3200,rng)*(.006+.025*surf)
    # A double wheel strike across each rail joint returns under the final two-shot.
    for i,k in enumerate(np.arange(0,22.4,.391)):
        if 3.4<k<18.98:continue
        for shift in [0,.092]:
            m = round((k+shift)*sr)
            if m>=n:continue
            tap = dsp.modal_strike(.26,[133,342,887,1578],[.55,.18,.17,.10],
                                    [.043,.031,.021,.018],rng=rng)
            pan = .6*np.sin(k*1.25)
            bus[:,m:m+len(tap)] += dsp.pan_mono(tap,pan)[:,:n-m]*.055*rolling[m]
    master = dsp.master_sfx(bus,target_lufs=-17,max_peak_db=-2.0)
    wav = dsp.save_wav(work/'mix.wav',dsp.apply_edge_fades(master,110,660))
    audit = audit_sfx(wav)
    print(audit)
    if not audit.passed: raise ValueError(audit.warnings)


if __name__=='__main__':
    mix(*map(Path,sys.argv[1:4]))
