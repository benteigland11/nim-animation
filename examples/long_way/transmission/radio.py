"""Field recording and the last second of the message."""
import sys
import subprocess as sp
from pathlib import Path

import numpy as np
from scipy import signal
import soundfile as sf

from worlds import here, length
from mix import sr, gain, dialogue, dsp, audit_sfx

n = length*2000
t = np.arange(n)/sr
rng = np.random.default_rng(11)


def wind(work, source, out):
    k=round(14.56*sr)
    bus = dialogue(work, out, here, n, 'The-Last-Second', [(k,k+sr,'[Recorded laughter]')])
    original=sp.check_output(['ffmpeg','-v','error','-i',source/'arrakis_shot.mp4',
                             '-vn','-ar','48000','-ac','2','-f','f32le','-'])
    field=gain(np.frombuffer(original,'<f4').reshape(-1,2).T,.023)
    bus[:,:field.shape[1]]+=dsp.apply_edge_fades(field,60,490)
    swell=np.interp(t,[0,2.8,4.1,5,6.8,7.6,9.0,11.2,12.9,13.6,14.21,16,17.1,19.8],
                      [.16,.51,.52,1,.7,.61,1,.44,.51,.28,.04,.05,.35,.92])
    common=dsp.band_noise(n/sr,62,253,rng)
    for side,channel in enumerate(bus):
        channel+=swell*(common*.062 + dsp.band_noise(n/sr,180,1900,rng)*.052+
                 dsp.band_noise(n/sr,670,3900,rng)*.018*(1+.4*np.sin(2.13*t+side)))
    # One second, band limited like the little monitor, not a live laugh.
    chuckle,rate=sf.read(here.parents[1]/'outskirts/booth_chuckle.wav')
    assert rate==sr
    sound=chuckle[round(.94*sr):round(1.94*sr)]
    link=signal.butter(3,[350,4200],btype='bandpass',fs=sr,output='sos')
    message=signal.sosfilt(link,sound)
    message=np.tanh(gain(message,.133))+.037*dsp.band_noise(1,320,4500,rng)
    packet=dsp.apply_edge_fades(message,10,32)
    bus[:,k:k+sr]+=packet
    for echo,vol in [(.057,.17),(.134,.076)]:
        j=k+round(echo*sr)
        bus[:,j:j+sr]+=packet*vol
    for at,amp in [(14.09,.23),(15.56,.118)]:
        j=round(at*sr)
        latch=dsp.modal_strike(.13,[402,1238,3561],[.35,.68,.27],[.012,.024,.009],rng=rng)
        bus[:,j:j+len(latch)]+=amp*latch
    # Open the receiver briefly on the end of the wind before her laugh.
    off=round(14.10*sr)
    signal_air=signal.sosfilt(link,field[0,sr:sr+k-off])
    bus[:,off:k]+=dsp.apply_edge_fades(gain(signal_air,.036),14,29)
    master=dsp.master_sfx(bus,target_lufs=-17,max_peak_db=-2)
    audit=audit_sfx(dsp.save_wav(work/'mix.wav',dsp.apply_edge_fades(master,77,670)))
    print(audit)
    if not audit.passed: raise ValueError(audit.warnings)


if __name__=='__main__':
    wind(*map(Path,sys.argv[1:4]))
