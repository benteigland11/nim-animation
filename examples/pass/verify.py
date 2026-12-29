"""Audit the delivered film and matched weather toggles."""
from pathlib import Path
import json
import subprocess
import sys
import numpy as np
from PIL import Image
from scipy import signal
import soundfile as sf

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "departments/lookdev"))
from review import build_contact_sheet
from metrics import analyze_linear, compare_display
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "src/sculpt"))
from foley import Stage


def check(ok, message):
    if not ok:
        raise ValueError(message)


def weather(root):
    rows, items = [], []
    for f in (0, 43, 143):
        row = dict(frame=f)
        for mode in ("clear", "cloud"):
            stem = root / mode / f"{f:04d}"
            row[mode] = analyze_linear(stem.with_suffix(".lin"))
            check(row[mode]["nonfinite"] == 0, "Nonfinite radiance")
            items.append((f"{mode.title()} / frame {f}", stem.with_suffix(".ppm")))
        row["display"] = compare_display(items[-2][1], items[-1][1])
        check(row["display"]["max_abs_8bit"] > 0, "No weather change")
        rows.append(row)
    build_contact_sheet(items, root/"weather.png", 2, 518)
    return rows


def film(root):
    movie = root / "pass.mp4"
    video, audio = json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-show_streams", "-of", "json", movie]))["streams"]
    check(video["avg_frame_rate"] == "24/1" and (video["width"], video["height"]) == (1152, 648),
          "Unexpected frame format")
    check(audio["channels"] == 2 and audio["sample_rate"] == "48000", "Unexpected audio format")
    for stream in (video, audio):
        check(float(stream["duration"]) == 6 and float(stream["start_time"]) == 0, "Timing changed")
    cmd = ["ffmpeg", "-v", "error", "-xerror", "-i", movie]
    errors, items = [], []
    selected = [0, 20, 26, 32, 39, 43, 54, 71, 72, 80, 101, 112, 124, 132, 143]
    (root/"decoded").mkdir(exist_ok=True)
    with subprocess.Popen(cmd+["-an", "-pix_fmt", "rgb24", "-f", "rawvideo", "-"],
                          stdout=subprocess.PIPE) as stream:
        previous = None
        for i in range(144):
            pixels = stream.stdout.read(1152*648*3)
            check(len(pixels) == 1152*648*3 and previous != pixels, f"Missing or repeated frame {i}")
            previous = pixels
            rgb = np.frombuffer(pixels, np.uint8).reshape(648, 1152, 3)
            check(rgb.std() > 10, f"Blank frame {i}")
            with Image.open(root / "frames" / f"{i:04d}.ppm") as im:
                errors.append(float(np.abs(np.asarray(im).astype(np.int16)-rgb).mean()))
            check(errors[-1] < 6, f"Source mismatch at frame {i}")
            if i in selected:
                out = root/"decoded"/f"{i:04d}.png"
                Image.fromarray(rgb).save(out)
                items.append((f"Frame {i:03d}", out))
        check(not stream.stdout.read(1) and stream.wait() == 0, "Decode failed or extra frame")
    build_contact_sheet(items, root/"review.png", 3, 385)
    master, sr = sf.read(root/"flight.wav")
    check(sr == 48000 and master.shape == (288000, 2), "Incorrect master")
    check(json.loads((root/"audio.json").read_text())["passed"], "Audio audit failed")
    buf = subprocess.check_output(cmd+["-vn", "-f", "f32le", "-"])
    pcm = np.frombuffer(buf, "<f4").reshape(-1, 2)[:len(master)]
    check(pcm.shape == master.shape and np.abs(pcm).max()<1, "Short or clipped audio")
    sheet = json.loads((root/"events.json").read_text())
    controls = sheet["controls"]
    arrivals = {}
    for name in ("wing-1", "wing1"):
        ticks, drive, pan, distance = np.array(controls[name]).T
        check(np.array_equal(ticks,np.arange(0,len(master),200)), "Missing 240 Hz control")
        check(pan.min()<0<pan.max(), "Wing never passed the listener")
        down = signal.find_peaks(drive, height=3, distance=84)[0]
        check(len(down) == 6, "Unexpected downstroke count")
        # Send isolated impulses through each recorded path. The noise mix
        # has no unique sample at a stroke, so test encoding separately.
        markers = np.zeros(len(master))
        markers[ticks[down].astype(int)] = 1
        probe = Stage(sheet)
        probe.texture(name, markers, lambda v: 1, travel=True)
        hits = []
        for i in down:
            k = round(ticks[i]+sr*distance[i]/343)
            section = slice(k-1920, k+1920)
            pulse = probe.mix.audio[:, section]
            peak = int(np.argmax(pulse.sum(axis=0)))
            check(pulse[:, peak].max() > 0 and abs(peak-1920) <= 1, f"Bad travel time at {k}")
            if abs(pan[i]) > 0.01:
                check((pulse[1,peak]-pulse[0,peak])*pan[i] > 0, f"Reversed stereo at {k}")
            a, b = master[section].mean(axis=1), pcm[section].mean(axis=1)
            lag = int(np.argmax(signal.correlate(a,b)) - len(a)+1)
            correlation = float(np.corrcoef(a,b)[0,1])
            check(abs(lag)<=1 and correlation>0.95, f"Audio drift at sample {k}")
            hits.append(dict(emitted=int(ticks[i]), expected=k, probe_lag=peak-1920,
                             codec_lag=lag, correlation=correlation))
        arrivals[name] = hits
    return dict(frames=len(errors), samples=len(pcm), max_frame_mae_8bit=max(errors),
                peak=float(np.abs(pcm).max()), strokes=arrivals)


if __name__ == "__main__":
    folder = Path(sys.argv[1])
    report = weather(folder) if (folder/"clear").exists() else film(folder)
    (folder/"verification.json").write_text(json.dumps(report, indent=2))
    print("Verified", folder)
