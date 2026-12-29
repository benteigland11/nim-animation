"""One timeline in frames at 24 fps. The audio and poses share 2,000 samples per frame."""
import ctypes as c
import json
import subprocess
import sys
import wave
from pathlib import Path

import numpy as np
import soundfile as sf

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here.parent / 'long_way'))

starts = [12, 226, 411, 514, 676, 721, 839, 1001, 1516, 1614, 1706, 1783]
length = 1981
title = 'You-Quit'


class _Event(c.Structure):
    _fields_ = [('kind', c.c_int), ('uid', c.c_uint), ('pos', c.c_int),
                ('length', c.c_int), ('ms', c.c_int), ('sample', c.c_int),
                ('user', c.c_void_p), ('id', c.c_char * 8)]


def _bounds(a):
    active = np.where(np.abs(a) > np.abs(a).max() * .041)[0]
    return [int(active[0]), int(active[-1])] if len(active) else [0, len(a) - 1]


def _espeak_phones(lib, rate, voice, text, wav_tmp):
    chunks, phones = [], []

    @c.CFUNCTYPE(c.c_int, c.POINTER(c.c_short), c.c_int, c.POINTER(_Event))
    def receive(samples, count, rows):
        if samples and count:
            chunks.append(c.string_at(samples, count * 2))
        i = 0
        while rows[i].kind:
            e = rows[i]
            if e.kind == 7:
                tick = (e.sample * 48000 + rate // 2) // rate
                phones.append((tick, bytes(e.id).decode('ascii', errors='ignore').rstrip('\x00')))
            i += 1
        return 0

    lib.espeak_SetSynthCallback(receive)
    if lib.espeak_SetVoiceByName(voice.encode()) != 0:
        raise ValueError(voice)
    raw = text.encode()
    if lib.espeak_Synth(raw, len(raw) + 1, 0, 1, 0, 1, None, None):
        raise RuntimeError('Synthesis failed')
    subprocess.run(['ffmpeg', '-loglevel', 'error', '-y', '-f', 's16le', '-ar', str(rate),
                    '-ac', '1', '-i', 'pipe:0', '-ar', '48000', str(wav_tmp)],
                   input=b''.join(chunks), check=True)
    scratch, _ = sf.read(wav_tmp)
    return scratch, phones


def build_timing(dest: Path):
    lib = c.CDLL('libespeak-ng.so.1')
    rate = lib.espeak_Initialize(2, 0, None, 1)
    lib.espeak_Synth.argtypes = [c.c_char_p, c.c_size_t, c.c_uint, c.c_int, c.c_uint,
                                 c.c_uint, c.c_void_p, c.c_void_p]
    rows = []
    for i, line in enumerate((here / 'lines.tsv').read_text().splitlines()):
        role, text = line.split('\t')
        scratch, raw_phones = _espeak_phones(
            lib, rate, 'en-us+' + ('f3' if role == 'corin' else 'm3'), text, dest / f'{role}.wav'
        )
        stem, sr = sf.read(here / 'voices' / f'{i}.wav')
        max_len = ((starts[i + 1] if i + 1 < len(starts) else length) - starts[i]) * 2000
        assert sr == 48000 and len(stem) < max_len, f'line {i} len={len(stem)} >= {max_len}'
        lo, hi = _bounds(scratch)
        start, stop = _bounds(stem)
        warp = lambda t: int(round(np.interp(t, [0, lo, hi, len(scratch)], [0, start, stop, len(stem)])))
        phones = [[warp(tk), sym] for tk, sym in raw_phones if sym]
        levels = [round(float(np.std(stem[max(t - 600, 0):t + 600])), 5) for t in range(0, len(stem), 480)]
        rows.append(dict(role=role, text=text, start=starts[i] * 2000, samples=len(stem),
                         phones=phones, levels=levels, first=start, last=stop))
    lib.espeak_Terminate()
    (dest / 'timing.json').write_text(json.dumps(rows))
    print(f'Wrote timing.json ({len(rows)} lines, {length} frames = {length/24:.2f}s)')


if __name__ == '__main__':
    work = Path(sys.argv[1])
    (work / 'film').mkdir(parents=True, exist_ok=True)
    build_timing(work)
