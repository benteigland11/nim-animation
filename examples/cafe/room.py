"""A fixed listener at the near edge of the table, even across a reverse.

Keeps Gemini 3.8 studio dialogue razor-clean and forward with zero hiss pumping
and only ultra-subtle, sparse café porcelain punctuation in natural pauses.
"""
import sys
from pathlib import Path

import numpy as np
from scipy import signal

from score import here, length, title
from mix import dialogue, dsp, sr, audit_sfx

n = length * 2000
rng = np.random.default_rng(492)
seats = {'tovin': (.144, 0.0), 'vale': (.143, .165), 'corin': (.135, -.165)}


def cafe(out):
    work = out / '.work'
    bus = dialogue(work, out, here, n, title, seats=seats)
    room = np.zeros_like(bus)

    def play(x, at, pan):
        first = round(at * sr)
        if 0 <= first < n:
            room[:, first:first + len(x)] += dsp.pan_mono(x, pan)[:, :n - first]

    # Ultra-subtle, sparse porcelain cup/saucer contacts placed cleanly in quiet pauses (zero hiss!)
    for at, pan, level in [(0.35, -.62, .016), (29.35, -.58, .014), (62.25, .64, .015), (80.85, -.60, .016)]:
        pitch = rng.uniform(.86, 1.14)
        for offset, amt in [(0.0, 1.0), (rng.uniform(.058, .105), .52)]:
            modes = pitch * rng.uniform(.95, 1.04) * np.array([384, 1392, 2210, 3886, 6090])
            hit = dsp.modal_strike(.36, modes, [.64, .42, .29, .19, .08], [.018, .042, .064, .046, .024], rng=rng)
            play(hit * level * amt, at + offset, pan)

    # Very tight, ultra-dry close-mic room air (L2-normalized, ~ -29 dB wet/dry, zero echo!)
    for i in range(2):
        t = np.arange(8400) / sr
        ir = dsp.band_noise(len(t) / sr, 180, 3200, rng) * np.exp(-t / .042)
        ir[:960] = 0
        ir /= (np.linalg.norm(ir) + 1e-12)
        bus[i] += room[i] + signal.fftconvolve(.028 * bus[i] + .16 * room[i], ir)[:n]

    master = dsp.master_sfx(bus, target_lufs=-17, max_peak_db=-2)
    path = dsp.save_wav(work / 'mix.wav', dsp.apply_edge_fades(master, 60, 420))
    audit = audit_sfx(path)
    print(audit)
    if not audit.passed:
        raise ValueError(audit.warnings)


if __name__ == '__main__':
    cafe(Path(sys.argv[1]))
