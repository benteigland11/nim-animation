"""Mix the prepared Vale line with the rehearsal's sample-addressed contacts."""
import json
from pathlib import Path
import sys

import numpy as np
import soundfile as sf

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'src' / 'sculpt'))
from foley import Stage


def mix(work, output):
    stage = Stage(json.loads((output / 'sounds.json').read_text()))
    rate = stage.sheet['rate']
    rows = json.loads((work / 'timing.json').read_text())
    line = rows[-1]
    voice, sr = sf.read(work / 'voices' / f'{len(rows)-1}.wav')
    if sr != rate or voice.ndim != 1 or len(voice) != line['samples']:
        raise ValueError('Use the aligned mono recording from the same take')
    # The recording starts with the tail of an earlier take. Fade in ahead
    # of the first aligned word without moving any of the word windows.
    t = np.arange(len(voice))
    voice *= np.clip((t - line['windows'][0][2] + 12000) / 9600, 0, 1)
    voice *= np.clip((len(voice)-1-t) / 1920, 0, 1)
    stage.mix.place(voice, 0, (0.85, 0.82))
    rng = np.random.default_rng(149)

    def shoe(event, i):
        t = np.arange(11040) / rate
        thud = np.sin(2*np.pi*(107 + 6*(i % 2))*t) * np.exp(-44*t)
        scuff = np.convolve(rng.normal(size=len(t)), np.ones(12)/12, 'same')
        wave = 0.42*thud + scuff*(np.exp(-80*t)+0.30*np.exp(-52*abs(t-0.072)))
        return event['impulse'] * wave * np.minimum(t*680, 1)

    def cup(event, i):
        t = np.arange(12000) / rate
        return event['impulse'] * sum(
            amp*np.sin(2*np.pi*hz*t)*np.exp(-decay*t)
            for amp,hz,decay in [(0.36,382,95),(0.41,1410,31),(0.16,3120,47)])

    stage.impacts('sole', shoe, [(3.1, -0.4, 0.23)])
    stage.impacts('cup', cup, [(2.8, 0.4, 0.20)])
    out = stage.mix.audio.T
    if not np.isfinite(out).all() or np.abs(out).max() >= 1:
        raise ValueError('Check contact and voice levels')
    sf.write(output / 'rehearsal.wav', out, rate)
    print(f'{len(out)} samples, {len(stage.arrivals)} direct contacts, peak {np.abs(out).max():.3f}')


if __name__ == '__main__':
    mix(Path(sys.argv[1]), Path(sys.argv[2]))
