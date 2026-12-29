"""Verify rendered media or linear paired renders, including encoded sound sync."""
from pathlib import Path
import json
import subprocess
import sys
import numpy as np
from scipy import signal
import soundfile as sf
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "departments/lookdev"))
from metrics import analyze_linear, compare_display
from review import build_contact_sheet


def require(ok, message):
    if not ok:
        raise ValueError(message)


def compare_motion(p):
    items, errors = [], {}
    ref = np.asarray(Image.open(p / "oracle/0082.ppm"), dtype=float)
    for name, title in [("fixed", "3 times × 8 samples"), ("adaptive", "12 times × 2 samples"),
                        ("oracle", "24 times × 4 samples")]:
        frame = p / name / "0082.ppm"
        items.append((title, frame))
        if name != "oracle":
            delta = np.asarray(Image.open(frame), dtype=float) - ref
            errors[name] = float(np.sqrt(np.mean(delta**2)))
    build_contact_sheet(items, p / "motion.png", 3, 480, "Frame 82   /   162° shutter")
    require(errors["adaptive"] < errors["fixed"], "Adaptive shutter did not improve this frame")
    return dict(frame=82, display_rgb_rmse_8bit=errors,
                reduction=1-errors["adaptive"]/errors["fixed"])


def verify_pair(wide, detail):
    def physical(path, width):
        report = json.loads((path / "verification.json").read_text())
        require(report["frames"] == 144 and report["width"] == width, "Unexpected camera output")
        sheet = json.loads((path / "events.json").read_text())
        strikes = [(hit["id"], hit["tick"], hit["impulse"]) for hit in sheet["impacts"]]
        curves = {name: [key[:2] for key in keys] for name, keys in sheet["controls"].items()}
        return sheet["rate"], sheet["samples"], strikes, curves
    require(physical(wide, 704) == physical(detail, 960), "Camera simulations disagree")


def compare(p):
    items, results = [], []
    for i in (0, 82, 143):
        row = dict(frame=i)
        for mode in ("off", "on"):
            stem = p / mode / f"{i:04d}"
            items.append((f"Frame {i:03d} / sunlight through weave {mode}", stem.with_suffix(".ppm")))
            row[mode] = analyze_linear(stem.with_suffix(".lin"))
            require(row[mode]["nonfinite"] == 0, "Nonfinite HDR pixels")
        row["display"] = compare_display(items[-2][1], items[-1][1])
        require(row["display"]["max_abs_8bit"] > 0, "Backlight has no effect")
        results.append(row)
    build_contact_sheet(items, p / "light.png", 2, 490)
    return results


def decode(movie, *formats):
    return subprocess.check_output(["ffmpeg", "-v", "error", "-xerror", "-i", movie, *formats, "-"])


def verify(p):
    movie = p / "evening-wind.mp4"
    streams = json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-show_streams", "-of", "json", movie]))["streams"]
    video, audio = streams
    require(video["codec_type"] == "video" and video["avg_frame_rate"] == "24/1", "Unexpected picture rate")
    require(audio["channels"] == 2 and audio["sample_rate"] == "48000", "Unexpected audio format")
    for s in streams:
        require(float(s["start_time"]) == 0 and float(s["duration"]) == 6, "Track misalignment")
    # Inspect the encoded pictures, including both sides of every cut.
    pixels = decode(movie, "-an", "-pix_fmt", "rgb24", "-f", "rawvideo")
    images = np.frombuffer(pixels, np.uint8).reshape(-1, video["height"], video["width"], 3)
    require(len(images) == 144, "Missing picture")
    picks = [0, 25, 37, 38, 51, 63, 64, 82, 86, 111, 112, 143]
    items, errors = [], []
    (p / "decoded").mkdir(exist_ok=True)
    for i, rgb in enumerate(images):
        require(rgb.std() > 10, f"Blank frame {i}")
        require(i == 0 or not np.array_equal(rgb, images[i-1]), f"Duplicate frame {i}")
        frame = f"{i:04d}.ppm"
        with Image.open(p / "frames" / frame) as src:
            errors.append(float(np.mean(np.abs(rgb.astype(np.int16) - np.asarray(src)))))
        require(errors[-1] < 6, f"Frame {i} differs from source")
        if i in picks:
            dest = p / "decoded" / frame
            Image.fromarray(rgb).save(dest)
            items.append((f"Frame {i:03}", dest))
    src, sr = sf.read(p / "bell.wav", always_2d=True)
    n = len(src)
    require(sr == 48000 and src.shape == (288000, 2), "Wrong master length")
    pcm = np.frombuffer(decode(movie, "-vn", "-f", "f32le"), "<f4").reshape(-1, 2)[:n]
    require(pcm.shape == src.shape and np.max(np.abs(pcm)) < 1, "Short or clipped audio")
    events = json.loads((p / "events.json").read_text())
    audit = json.loads((p / "audit.json").read_text())
    require(audit["audio"]["passed"], "Master failed audio validation")
    require(len(audit["arrivals"]) == len(events["impacts"]) == 5, "Unexpected number of direct contacts")
    checks = []
    for event, hit in zip(events["impacts"], audit["arrivals"]):
        point = event["tick"] + round(event["distance"] * sr / 343)
        require(hit["arrival"] == point and event["tick"] == hit["tick"], "Incorrect sound travel")
        # Local correlation catches encoder priming, dropped samples or drift.
        wav = src[point-480:point+1920].mean(axis=1)
        aac = pcm[point-480:point+1920].mean(axis=1)
        lag = int(np.argmax(signal.correlate(aac, wav)) - len(wav) + 1)
        corr = float(np.corrcoef(aac, wav)[0, 1])
        require(abs(lag) <= 1 and corr > 0.97, "Encoded impact out of sync")
        checks.append(dict(tick=hit["tick"], arrival=point, lag=lag, correlation=round(corr, 5)))
    build_contact_sheet(items, p / "review.png", 3, 395)
    return dict(frames=len(images), width=video["width"], height=video["height"], samples=n,
                max_frame_mae_8bit=max(errors), peak=float(np.abs(pcm).max()), strikes=checks)


if __name__ == "__main__":
    if sys.argv[1] == "--pair":
        verify_pair(Path(sys.argv[2]), Path(sys.argv[3]))
        sys.exit(0)
    root = Path(sys.argv[1])
    if (root / "oracle").is_dir():
        data = compare_motion(root)
    else:
        data = compare(root) if (root / "off").is_dir() else verify(root)
    (root / "verification.json").write_text(json.dumps(data, indent=2))
    print(data)
