"""Map a scratch transcript to edited 48 kHz stems before compiling the Nim score."""
import argparse
import json
from pathlib import Path
import wave

import numpy as np


def prepare(rows, anchors, folder):
    for row in rows:
        who = row['speaker']
        with wave.open(str(folder / f'{who}.wav')) as stem:
            if (stem.getframerate(), stem.getnchannels(), stem.getsampwidth()) != (48000, 1, 2):
                raise ValueError(f'{who} needs mono PCM16 at 48 kHz')
            x = np.frombuffer(stem.readframes(stem.getnframes()), dtype='<i2') / 32768.
        marks = np.array(anchors[who]['milliseconds'], dtype=float)
        if (marks.ndim != 2 or marks.shape[1] != 2 or len(marks) < 2
                or not np.isfinite(marks).all() or (marks[0] != 0).any()
                or (np.diff(marks, axis=0) <= 0).any()
                or np.max(abs(48*marks[-1] - [row['samples'], len(x)])) > 48):
            raise ValueError(f'{who} needs increasing anchors from zero to both clip ends')
        for cue in row['words'] + row['phones']:
            cue['tick'] = round(np.interp(cue['tick']/48, *marks.T)*48)
            cue.pop('sample', None)
        row.update(rate=48000, samples=len(x), voice=anchors[who]['voice'])
        row['levels'] = [round(float(np.std(x[max(0, t-600):t+600])), 5)
                         for t in range(0, len(x), 480)]
    return rows


if __name__ == '__main__':
    here = Path(__file__).resolve().parent
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--scratch', type=Path, default=here.parent/'timing.json')
    parser.add_argument('--folder', type=Path, default=here)
    parser.add_argument('--output', type=Path, help='write a new JSON file instead of checking')
    args = parser.parse_args()
    mapped = prepare(json.loads(args.scratch.read_text()),
                     json.loads((args.folder/'anchors.json').read_text()), args.folder)
    if args.output:
        with args.output.open('x') as target:
            target.write(json.dumps(mapped, indent=2)+'\n')
    else:
        stored = json.loads((args.folder/'timing.json').read_text())
        # The original level measurements were taken immediately before PCM16 encoding.
        for row, ref in zip(mapped, stored):
            if not np.allclose(row.pop('levels'), ref.pop('levels'), rtol=0, atol=0.00005):
                raise ValueError(f"Changed audio levels for {row['speaker']}")
        if mapped != stored:
            raise ValueError('Timing no longer matches the readings')
        print('PASS word and phone alignment, duration and voice levels')
