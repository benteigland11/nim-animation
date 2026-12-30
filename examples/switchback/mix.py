"""Layer the department's dry recordings over the two physical sound passes."""
from pathlib import Path
import sys, json
import numpy as np
from scipy import signal
import soundfile as sf

dept = Path(__file__).resolve().parents[2]/'departments/sound-design'
sys.path.insert(0, str(dept))
from dsp import master_sfx
from validate import audit_sfx

work = Path(sys.argv[1])
cues = json.loads((work/'cues.json').read_text())
sr = cues['sampleRate']
mix = np.fromfile(work/'engine.f32',np.float32).reshape(-1,2).astype(float)
assert len(mix) == cues['frames']*sr//cues['fps']
clock = np.arange(len(mix))/sr
mix *= np.interp(clock,[0,2.1,3.3,5.95,7.46,10.9],[.76,.74,.43,.38,.29,.15])[:,None]

def layer(name,t,gain,pitch=1,pan=0,span=3):
    path = name if '/' in name else 'mech/'+name
    dry,rate = sf.read(dept/'foley_lib'/(path+'.wav'))
    assert rate == sr
    dry = signal.resample_poly(dry,100,round(100*pitch),axis=0)
    start = round(sr*t)
    n = min(len(mix)-start, len(dry), round(span*sr))
    assert n>0
    strength = gain/np.max(np.abs(dry))
    fade = np.minimum(np.minimum(np.arange(n)/150,np.arange(n,0,-1)/min(3800,n/3)),1)
    mix[start:start+n] += (dry[:n]*fade*strength)[:,None]*np.sqrt([1-pan,1+pan])

for j in range(4):
    layer('scifi/commuter_rail_bed',j*2.85,.058,.85+j*.05,.32*(-1)**j)
layer('hydraulic_motor_bed',1.43,.16,1.55,-.35,.9)
layer('latch_slam_tight',2.41,.23,1.36,-.35)
layer('chain_drive_rev',2.93,.24,.82,.27)
layer('pneumatic_burst_1',3.16,.31,.89,-.31)
layer('heavy_door_slam_1',3.36,.51,.68,.14)
layer('hydraulic_motor_bed',3.58,.32,.83,-.37,1.8)
layer('heavy_compressor_start',3.89,.31,1.03,.18)
layer('chain_drive_rev',4.47,.26,1.17,-.36)
layer('metal_clang_3',4.71,.29,.69,-.29)
layer('heavy_lock_impact',5.25,.61,.74,.29)
layer('pneumatic_burst_3',5.29,.34,.8,-.28)
for name,level in [('locks',.22),('ribs',.16),('fingers',.12),('cheeks',.155)]:
    for i,w in enumerate(cues[name]):
        layer('ratchet_wrench_'+str(1+i%4),w['release'],level*.76,.86+i*.09,.31*(-1)**i,.13)
        layer('hydraulic_clunk_'+str(1+i%2),w['seat'],level,.82+.14*(i%4),-.29*(-1)**i,.18)
# Pair the lift and impact of the same physical plate, even on the
# reverse cascade. Leave gaps between clusters for the larger motors.
for bank, weight in zip(('grille','hood','arm','shin','brake','rise','purge','roof'),
                        (.10,.15,.10,.085,.125,.085,.09,.10)):
    stroke = cues['shuttles'][bank]
    for i,(out,back) in enumerate(zip(stroke['outward'],stroke['inward'])):
        lag = cues['offside'] if i%2 else 0
        pan = .33 if lag else -.33
        rate = np.clip(.135/(out['seat']-out['release']),.79,1.68)
        layer('ratchet_wrench_'+str(i%4+1),out['release']+lag,weight*.68,rate,pan,.095)
        layer('latch_slam_tight',back['seat']+lag,weight,1.23+.13*(i%4),pan,.11)
for i,stroke in enumerate(cues['crown']):
    layer('handle_creak_click_'+str(i%2+1),stroke['seat'],.135,1.04+.15*i,.08,.17)
at = cues['touch']
layer('heavy_door_slam_2',at,.64,.61,.24)
layer('metal_clang_1',at+.012,.48,.83,.27)
layer('ratchet_loop',at,.19,1.1,.22,1.28)
for i in range(4):
    layer('metal_clang_'+str(1+i),at+.062+i*.245,.19-i*.026,1.37-i*.093,.33)
layer('pneumatic_burst_2',cues['free'],.31,.74,.26)
layer('chain_drive_idle_bed',7.49,.16,.92,-.17,1.4)
layer('heavy_lock_impact',8.57,.53,.77,-.1)
layer('latch_slam_tight',cues['cheeks'][-1]['seat'],.33,1.28,.05)
# Cross-street reflections and the longer return from the glass frontage.
walls=signal.sosfilt(signal.butter(2,4900,fs=sr,output='sos'),mix,axis=0)
for seconds,wet in ((.067,.169),(.093,.112),(.171,.078),(.299,.044)):
    k=round(seconds*sr)
    mix[k:] += wet*walls[:-k,::-1]
mix=master_sfx(mix,target_lufs=-15,max_peak_db=-1.7,comp_threshold_db=-16).T
mix[:2400]*=np.linspace(0,1,2400)[:,None]
mix[-15600:]*=np.linspace(1,0,15600)[:,None]
sf.write(work/'mix.wav',mix,sr,subtype='PCM_24')
report=audit_sfx(work/'mix.wav')
print(report)
assert report.passed
