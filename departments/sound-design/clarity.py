"""Does each sound stand clear of what is round it, or is the mix a wall of noise?

clarity.py MIX.wav [OTHER.wav ...]

span    dB between the loud and the quiet moments of a typical second. Under 6 is a wall.
busy    share of the time spent within 9 dB of the loudest moments. Over 80% tires the ear.
clear   hits a second that rise 8 dB in 40 ms.
clicks  bursts a second above 4 kHz with nothing under them. These sound like plastic.
"""
import sys
import numpy as np
import soundfile as sf
from scipy import signal

def level(x, rate, low, high, hop):
    y = signal.sosfilt(signal.butter(2, [low, high], "band", fs=rate, output="sos"), x, axis=0)
    n = len(y) // hop
    return 10 * np.log10(np.mean(y[:n * hop].reshape(n, -1) ** 2, axis=1) + 1e-10)

def onsets(L, rise, floor):
    found = []
    for i in range(4, len(L)):
        if L[i] - L[i - 4:i].min() > rise and L[i] > floor and (not found or i - found[-1] > 8):
            found.append(i)
    return found

def clarity(path):
    x, rate = sf.read(path, always_2d=True)
    hop = rate // 100
    whole = level(x, rate, 120, 9000, hop)
    top = np.percentile(whole, 95)
    window = min(100, len(whole))
    spans = [np.percentile(whole[k:k + window], 95) - np.percentile(whole[k:k + window], 20)
             for k in range(0, len(whole) - window + 1, 50)]
    seconds = len(whole) / 100
    body, edge = level(x, rate, 150, 1200, hop), level(x, rate, 4000, 14000, hop)
    bare = [i for i in onsets(edge, 10, np.percentile(edge, 95) - 14)
            if body[i:i + 4].max() - body[max(0, i - 6):i].min() < 4]
    return dict(span=float(np.median(spans)), busy=float(np.mean(whole > top - 9)),
                clear=len(onsets(whole, 8, top - 16)) / seconds, clicks=len(bare) / seconds)

if __name__ == "__main__":
    for path in sys.argv[1:]:
        c = clarity(path)
        print(f"{path}: span {c['span']:.1f} dB, busy {c['busy']:.0%}, clear {c['clear']:.1f}/s, clicks {c['clicks']:.1f}/s")
