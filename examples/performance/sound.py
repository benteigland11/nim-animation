"""Short wooden impacts and a speed-driven runner. No external samples."""
from pathlib import Path
import sys
import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT/'src/sculpt'))
sys.path.insert(0, str(ROOT/'.cartograph/departments/sound-design'))
from foley import Stage
import dsp

def knock(event,index):
    closing=event['id']=='close'
    rng=np.random.default_rng(8+int(closing)+index)
    modes=[89,167,324,422,1025,1810] if closing else [145,268,438,756,1762,3321]
    body=dsp.modal_strike(.31,modes,[.53,.55,.31,.18,.10,.04],
                          [.059,.045,.03,.02,.013,.01],pitch_drop_ratio=.045,rng=rng)
    grit=dsp.band_noise(.31,370,5400,rng)
    t=np.arange(len(body))/48000
    sound=body+grit*(np.exp(-t/.009)+.46*np.exp(-abs(t-.013)/.003))
    sound[-800:]*=np.linspace(1,0,800)
    return sound*event['impulse']*3.8

def drawer(sheet):
    stage=Stage(sheet)
    reflections=[(1.9,-.52,.23),(3.5,.3,.13)]
    for name in ['release','close']:
        stage.impacts(name,knock,reflections)
    keys=sheet['controls']['runner']
    # Local generation keeps friction identical when the scene is slipped.
    n=sheet['samples']-keys[0][0]
    rng=np.random.default_rng(175)
    duration=(n+1)/48000
    grit=dsp.band_noise(duration,340,4200,rng)[:n]
    rub=dsp.band_noise(duration,91,280,rng)[:n]
    texture=(rub+.51*grit)*(.83+.35*dsp.band_noise(duration,8,54,rng)[:n])
    stage.texture('runner',np.pad(texture,(keys[0][0],0)),lambda speed: .29*speed**.5)
    return stage.mix.audio.T,stage.arrivals


def reading_room(data, speech, effects):
    """A fixed listener on the audience side of the conversation axis."""
    n = len(speech)
    duration = (n + 1) / 48000
    rng = np.random.default_rng(1718)
    mix = effects.copy()
    # Direct speech stays sample aligned to the visemes. Only the shelf
    # returns and the far wall travel an additional distance.
    for line in data['lines']:
        start, size = line['tick'], line['samples']
        dry = speech[start:start+size].astype(float) / 32768
        pan = -0.17 if line['speaker'] == 'vale' else 0.17
        if 'delivery' in line:
            # Reuse the 100 Hz controls sampled by Nim. A false start
            # moves air but never adds any words to the dialogue track.
            curve = np.asarray(line['delivery'])
            assert curve.shape == ((n+479)//480, 2) and np.isfinite(curve).all()
            t = np.arange(n)
            knots = np.arange(len(curve))*480
            intake = np.interp(t, knots, curve[:, 0])
            accent = np.interp(t[start:start+size], knots, curve[:, 1])
            dry *= 1 + .13*accent
            air_rng = np.random.default_rng(271+int(pan>0))
            air = dsp.band_noise(duration, 470, 1750, air_rng)[:n]
            air += .45*dsp.band_noise(duration, 2080, 4800, air_rng)[:n]
            mix += dsp.pan_mono(air*intake, pan).T*.0048
        mix[start:start+size] += dsp.pan_mono(dry, pan).T * 1.18
        for metres, side, gain in [(2.1, -0.54, .097), (3.7, .64, .075), (5.1, .24, .042)]:
            t = start + round(48000 * metres / 343)
            length = min(size, n-t)
            if length > 0:
                mix[t:t+length] += dsp.pan_mono(dry[:length], side).T * gain
    # Quiet, shared ventilation rumble with decorrelated air at each ear.
    rumble = dsp.band_noise(duration, 75, 190, rng)[:n]
    fade = np.clip(np.minimum(np.arange(n), np.arange(n)[::-1]) / 7200, 0, 1)
    for side in range(2):
        air = dsp.band_noise(duration, 340, 2700, rng)[:n]
        mix[:, side] += fade * (.010 * rumble + .0032 * air)
    return mix * min(1, .92 / max(1e-6, np.abs(mix).max()))
