"""Balance and master a fight. voices.nim has already played every sound through the
machines' own rigs. This lays the stems over a quiet street, clears the way for the one
blow each passage is about, adds the walls and sets the loudness.

mix.py CUES.json STEMS OUT.wav
"""
import json, sys
from pathlib import Path
import numpy as np
from scipy import signal
import soundfile as sf
import pyloudnorm as pyln

department = Path(__file__).resolve().parents[2] / "departments/sound-design"
sys.path.insert(0, str(department))
from dsp import master_sfx
from validate import audit_sfx

cue = json.loads(Path(sys.argv[1]).read_text())
stems, out = Path(sys.argv[2]), Path(sys.argv[3])
beats = json.loads((stems / "beats.json").read_text())
rate = 48000
length = cue["frames"] * rate // cue["fps"]
now = np.arange(length) / rate
rng = np.random.default_rng(8)

def stem(name):
    pcm = np.fromfile(stems / (name + ".f32"), np.float32).reshape(-1, 2).astype(float)
    assert len(pcm) == length and np.all(np.isfinite(pcm)), name
    return pcm
def smooth(x, n=481): return np.convolve(np.pad(x, n // 2, "edge"), np.hanning(n) / np.hanning(n).sum(), "valid")[:length]
def sos(order, hz, kind): return signal.butter(order, hz, kind, fs=rate, output="sos")

# A low city bed. Nothing in it moves fast enough to notice.
bed = signal.sosfilt(sos(2, [45, 240], "band"), rng.standard_normal((length, 2)), axis=0)
mix = 0.006 * bed / bed.std()

# A transformation is a thing to listen to. The engines and the street step back for it.
room = np.ones(length)
for a, b in beats["changes"]:
    room *= 1 - 0.40 * np.clip((now - a + 0.05) / 0.12, 0, 1) * np.clip((b + 0.10 - now) / 0.12, 0, 1)
room = smooth(room)[:, None]
# The machines lead. Rubble and engines sit under whatever joint or panel is speaking.
machines = stem("machines")
speaking = np.sqrt(smooth(np.mean(signal.sosfilt(sos(2, [250, 6000], "band"), machines, axis=0) ** 2, axis=1), 4801))
under = (1 - 0.34 * np.clip(speaking / (np.percentile(speaking, 90) + 1e-9), 0, 1))[:, None]
around = 0.60 * stem("engines") * room + 0.62 * stem("street") * room * under + mix

# A short breath before the big blow, then it lands. The street gives way for longer than
# the machines do: their own parts settling afterwards are what makes the blow theirs.
breath, wake = np.ones(length), np.ones(length)
for at in beats["blows"]:
    before, after = at - now, now - at
    breath *= 1 - 0.72 * np.clip((0.17 - before) / 0.07, 0, 1) * (before > 0)
    wake *= np.where(after >= 0, 0.45 + 0.55 * np.clip((after - 0.20) / 0.6, 0, 1), 1)
quick = smooth(breath * (0.45 + 0.55 * wake))[:, None]
mix = 0.56 * machines * quick + around * smooth(breath * wake)[:, None] + 1.10 * stem("blows")

# The junction answers. Far walls come back late and dull.
wet = signal.sosfilt(sos(2, 2600, "low"), mix, axis=0)
for seconds, level in ((.071, .13), (.118, .10), (.203, .08), (.347, .06), (.61, .035)):
    k = round(seconds * rate); mix[k:] += level * wet[:-k, ::-1]
mix = signal.sosfilt(sos(3, 34, "high"), mix, axis=0)
# A little more grit and latch, below the clicks.
mix += 0.40 * signal.sosfilt(sos(1, [1500, 5000], "band"), mix, axis=0)
# Bring it to about its finished level first, so the limiter only ever meets the few biggest
# hits. Pushed into the limiter hot, every hit comes out the same height as the motors.
meter = pyln.Meter(rate)
mix *= 10 ** ((-17.5 - meter.integrated_loudness(mix)) / 20)
mix = master_sfx(mix, target_lufs=-16.0, max_peak_db=-1.5, comp_threshold_db=-5.0).T
mix[:2400] *= np.linspace(0, 1, 2400)[:, None]; mix[-24000:] *= np.linspace(1, 0, 24000)[:, None]
sf.write(out, mix, rate, subtype="PCM_24")
audit = audit_sfx(out); print(audit)
print("Per second RMS", np.round([10 * np.log10(np.mean(mix[i:i+rate] ** 2) + 1e-9) for i in range(0, len(mix), rate)], 1))
print("Blows", np.round(beats["blows"], 2), "Changes", np.round(beats["changes"], 2).tolist())
print("Screen times", {k: round(t, 2) for k, t in beats["marks"].items()})
assert audit.passed
