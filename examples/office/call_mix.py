"""Print the office dialogue and the synced Nim sound-effects pass at 48 kHz."""
from pathlib import Path
import json
import sys
import numpy as np
import soundfile as sf
import pyloudnorm as pyln
from scipy.signal import fftconvolve

here = Path(__file__).resolve()
root = here.parents[2]
voices = root/"evidence/office/gate-voices"
dept = root/"departments/voice"
sys.path.insert(0,str(dept))
from scene_mixer import eq_voice, make_room_ir, make_room_tone

SR = 48000


def fade(x, frames):
    edge = np.sin(np.linspace(0, np.pi/2, frames))**2
    x[:frames] *= edge
    x[-frames:] *= edge[::-1]


def mix(folder):
    score = json.loads((voices/"reading.json").read_text())
    length = score["frames"] * 2000
    room = json.loads((dept/"workstation.json").read_text())["spaces"]["brick_study"]
    ir = make_room_ir(SR,room["decay_ms"],room["reverb_wet"])
    meter = pyln.Meter(SR)
    audio = make_room_tone(length,SR,room["room_tone_db"])
    contacts = np.fromfile(folder/"contacts.f32",dtype="<f4").reshape(length,2)
    assert np.isfinite(contacts).all() and np.any(contacts)
    audio += contacts*(.065/np.abs(contacts).max())
    for i,line in enumerate(score["lines"]):
        dry, rate = sf.read(voices/f"{i}.wav")
        assert rate == SR and len(dry) == line["samples"]
        remote = line["role"] == "corin"
        if remote:
            # Hear the caller from Vale's perspective, through the small receiver.
            voice = eq_voice(dry,SR,345,3520,0)
            voice = np.tanh(voice*3.1)
        else:
            voice = eq_voice(dry,SR,room["hp_hz"],room["lp_hz"],room["warmth_db"])
        fade(voice,144)
        voice *= 10**(((-24 if remote else -20)-meter.integrated_loudness(voice))/20)
        start = line["start"]
        for ch in range(2):
            audio[start:start+len(voice),ch] += voice*((.90,1.06)[ch] if remote else 1)
            if not remote:
                wet = fftconvolve(voice,ir[ch])[:length-start]
                audio[start:start+len(wet),ch] += wet
        print(f'{start/SR:.3f} {line["role"]}  {line["text"]}')
    for channel in audio.T:
        fade(channel,1440)
    audio *= 10**((-16-meter.integrated_loudness(audio))/20)
    # Soft knee only on peaks above -4.4 dBFS. Preserve exact sample positions.
    ceiling = .82
    knee = .60
    excess = np.maximum(0,np.abs(audio)-knee)
    audio = np.clip(audio,-knee,knee)+np.sign(audio)*(ceiling-knee)*np.tanh(excess/(ceiling-knee))
    sf.write(folder/"mix.wav",audio,SR,subtype="PCM_24")
    print(f"{len(audio)} samples, {meter.integrated_loudness(audio):.2f} LUFS")


if __name__=="__main__":
    mix(Path(sys.argv[1]))
