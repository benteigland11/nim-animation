"""Conform the two rig passes and new driving stems to the six cameras."""
import sys, json
from pathlib import Path
import numpy as np
from scipy import signal
import soundfile as sf

department = Path(__file__).resolve().parents[2] / "departments/sound-design"
sys.path.insert(0, str(department))
from dsp import master_sfx
from validate import audit_sfx

out = Path(sys.argv[1])
edit = json.loads((out/'edit.json').read_text())
fps, rate, frames = edit['fps'], edit['sampleRate'], edit['frames']
mix = np.zeros((frames*rate//fps, 2))
clock = np.genfromtxt(out/'profile.csv', names=True, delimiter=',')
assert len(clock)==frames and np.all(np.diff(clock['source_s']) > 0)
times = np.arange(frames)/fps
def screen(source):
    return np.interp(source,clock['source_s'],times)
for shot in edit['shots']:
    assert abs(screen(shot['sourceFirst']/fps)-shot['first']/fps) < 1/rate

def track(path):
    if path.suffix == ".f32":
        return np.fromfile(path, np.float32).reshape(-1, 2)
    pcm, sr = sf.read(path, always_2d=True)
    assert sr == rate
    return pcm

def put(pcm, start, level, begin=0, end=None, speed=1, pan=0, edge=0.025, tail=0.09):
    pcm = pcm[round(begin*rate):None if end is None else round(end*rate)]
    if speed != 1:
        pcm = signal.resample_poly(pcm, 1000, round(1000*speed), axis=0)
    idx = round(screen(start)*rate)
    n = min(len(pcm), len(mix)-idx)
    assert n > 0
    t = np.arange(n)/rate
    fade = np.minimum(1, np.minimum(t/edge, (n/rate-t)/tail))
    gain = np.square(np.sin(np.pi/2*fade)) * level
    if isinstance(pan,tuple):
        pan = np.linspace(*pan, n)
    mix[idx:idx+n] += pcm[:n]*gain[:,None]*np.sqrt(np.stack([1-pan,1+pan],axis=-1))

def atom(name, start, level, speed=1, pan=0, edge=0.002, tail=0.065):
    path = name if '/' in name else 'mech/'+name
    pcm = track(department / 'foley_lib' / (path+'.wav'))
    put(pcm/max(0.001,np.max(abs(pcm))), start, level, speed=speed, pan=pan, edge=edge, tail=tail)

# Faint rail wash and distant rumble spanning the cuts.
for i in range(int(np.ceil(frames/fps/3.1))):
    atom('scifi/commuter_rail_bed', np.interp(i*3.1,times,clock['source_s']), 0.038, .79+.047*(i%3), (-.3,.28), .55,.68)
for start in (2.81, 7.19, 12.22, 17.44, 22.25, 26.43):
    atom('outdoors/thunder_rumble_bed', start, .093, .78, .12, .16, .42)

gt = track(out/'apex_gt.wav')
rescue = track(Path(sys.argv[2]))
assert len(gt)==600000 and len(rescue)==590000
put(track(out/'lead.f32'),0,.81,edge=.06,tail=.49)
put(track(out/'arrival.f32'),3.1,.76,edge=.37,tail=.86)
put(rescue,3.50,.83,edge=1.39,tail=1.34,end=8.25)
# Lock the rescue impact to the 87th frame of the original take.
put(gt,9.25,.74,end=5.94,edge=1.15,tail=.46,pan=(-.06,-.58))
atom('heavy_compressor_start',11.89,.23,1.34,-.44)
atom('pneumatic_burst_1',12.43,.32,.84,-.63)
# Let the loud drive fall away before the missed grab. Keep each
# click sharp, stretching the spacing between them on the edit clock.
atom('hydraulic_motor_bed',13.12,.12,.69,(.56,.04),.48,.65)
atom('chain_drive_idle_bed',14.39,.079,.71,(-.31,.32),.58,.65)
atom('chain_drive_rev',13.41,.17,.94,(.29,.05),.11,.38)
# Four fingers close in sequence. No collision impact at the apex.
for i, stroke in enumerate(edit['fingers']):
    atom('ratchet_wrench_'+str(i%4+1),stroke['release'],.15,.96+.07*i,.06*i)
locked=max(stroke['seat'] for stroke in edit['fingers'])
atom('latch_slam_tight',locked,.39,.73,.09)
atom('pneumatic_burst_3',locked+.06,.22,.81,(0,.59))
put(gt,15.47,.52,begin=4.62,end=8.13,pan=(.05,.29),edge=.29,tail=.55)
atom('hydraulic_clunk_1',17.49,.53,.74,.18)
atom('heavy_lock_impact',17.51,.46,.87,.36)
put(track(out/'escape.f32'),17.18,.87,edge=.35,tail=.64)
atom('pneumatic_burst_2',17.56,.24,.71,.21)
# The camera travels ahead of the car. Leave the returning truck in
# the left channel until the cut after the doors have settled.
atom('hydraulic_clunk_1',15.89,.21,.67,-.45)
atom('hydraulic_clunk_2',17.16,.20,.75,-.41)
atom('latch_slam_tight',18.16,.28,1.35,.23)
put(rescue,18.76,.51,begin=7.53,end=10.49,speed=1.31,edge=.74,tail=.45,pan=(-.54,-.03))
put(rescue,19.45,.66,begin=4.64,end=7.3,speed=1.29,edge=.38,tail=.27)
atom('chain_drive_rev',19.67,.25,.88,(.29,-.41))
atom('heavy_door_slam_2',20.83,.51,.66,-.29)
put(rescue,20.90,.48,begin=1.53,end=3.75,speed=1.21,edge=.18,tail=.23)
for i,t in enumerate((20.88,21.15,21.43,21.79,22.20)):
    atom('hydraulic_clunk_'+str(1+i%2),t,.22+.025*i,.84+.062*i,.25*(-1)**i)
atom('heavy_lock_impact',22.48,.37,.67)
put(track(out/'pursue.f32'),20.78,1.08,edge=.58,tail=.41)
atom('pneumatic_burst_3',24.15,.19,1.25,-.32)
chase=next(s['sourceFirst']/fps for s in edit['shots'] if s['angle']=='pursuitShot')
atom('pneumatic_burst_1',chase-.014,.15,1.07,.13)
# Side-wall returns. Soften high frequencies at each distant reflection.
walls = signal.sosfilt(signal.butter(2,4900,fs=rate,output='sos'),mix,axis=0)
for seconds,wet in ((.067,.169),(.093,.112),(.171,.078),(.299,.044)):
    k=round(seconds*rate)
    mix[k:] += wet*walls[:-k,::-1]
mix = master_sfx(mix, target_lufs=-14.5, max_peak_db=-1.65,comp_threshold_db=-16.0).T
mix[:2400]*=np.linspace(0,1,2400)[:,None]
mix[-12000:]*=np.linspace(1,0,12000)[:,None]
sf.write(out/'mix.wav',mix,rate,subtype='PCM_24')
audit=audit_sfx(out/'mix.wav')
print(audit)
print('Per second RMS',np.round([10*np.log10(np.mean(mix[i:i+rate]**2)) for i in range(0,len(mix),rate)],1))
assert audit.passed
