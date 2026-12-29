"""Screen a continuous office render with its own 48 kHz contact sheet."""
import json
from pathlib import Path
import subprocess
import sys

import numpy as np
import soundfile as sf

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "src" / "sculpt"))
from foley import Stage


def review(folder):
    sheet = json.loads((folder / "foley.json").read_text())
    stage = Stage(sheet)
    rate = sheet["rate"]
    frames = sorted(int(path.stem) for path in (folder / "film").glob("*.ppm"))
    if not frames or frames != list(range(frames[0], frames[-1] + 1)):
        raise ValueError("Expected consecutive frames from film or clip")
    config = json.loads((folder / "film" / "final.json").read_text())
    if config["fps"] != [24, 1]:
        raise ValueError("Office review uses 24 fps")
    rng = np.random.default_rng(622)

    def contact(event, _):
        name = event["id"]
        soft = name.startswith("grip.")
        sole = name == "sole"
        t = np.arange(rate // 2) / rate
        width = 37 if sole else 8
        noise = np.convolve(rng.standard_normal(len(t)), np.hanning(width), "same")
        noise /= noise.std()
        brush = noise * np.exp(-t * (26 if soft else 55))
        if name.endswith(".broth"):
            modes = [(368, 37), (1286, 22), (2367, 58)]
        else:
            modes = [(83 if sole else 131, 40), (187, 72), (438, 90)]
        knock = sum(np.sin(2*np.pi*hz*t)*np.exp(-decay*t)/(i+1)
                    for i, (hz, decay) in enumerate(modes))
        return event["impulse"] * np.minimum(t*1800, 1) * (
            0.48*brush + (0.35 if soft else 1.0)*knock)

    for name in sorted({e["id"] for e in sheet["impacts"]}):
        stage.impacts(name, contact, [(2.1, -0.55, 0.26), (4.6, 0.71, 0.17)])
    if len(stage.arrivals) != len(sheet["impacts"]):
        raise ValueError("Missing direct sound")
    (folder / "arrivals.json").write_text(json.dumps(stage.arrivals, indent=2))
    audio = stage.mix.audio.T
    audio *= 0.74 / max(0.01, np.max(np.abs(audio)))
    # Cut only after propagation so a reflection from the previous shot survives.
    out = np.zeros((len(frames)*2000, 2))
    take = audio[frames[0]*2000:(frames[-1]+1)*2000]
    out[:len(take)] = take
    sf.write(folder / "contacts.wav", out, rate, subtype="PCM_24")
    subprocess.run(["ffmpeg", "-loglevel", "error", "-n", "-framerate", "24",
                    "-start_number", str(frames[0]), "-i", str(folder / "film/%04d.ppm"),
                    "-i", str(folder / "contacts.wav"), "-c:v", "libx264", "-crf", "14",
                    "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "192k",
                    "-movflags", "+faststart", str(folder / "review.mp4")], check=True)


if __name__ == "__main__":
    review(Path(sys.argv[1]))
