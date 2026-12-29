"""Verify the 24 fps picture, 48 kHz clock, media streams and shuffled replay."""
from pathlib import Path
import json
import subprocess as sp
import sys

import numpy as np
from PIL import Image
import soundfile as sf
from scipy.signal import correlate

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "departments/lookdev"))
from review import build_contact_sheet
from metrics import analyze_linear


def check(ok, description):
    if not ok:
        raise ValueError(description)


def audit_media(folder, replay, name, frames, still_frames, seek, mix_report, hit_count):
    """Compare each decoded frame and check stereo timing for a 24 fps ridge shot."""
    clip = folder/(name+".mp4")
    video, audio = json.loads(sp.check_output([
        "ffprobe", "-v", "error", "-show_streams", "-of", "json", clip]))["streams"]
    check(video["avg_frame_rate"] == "24/1" and (video["width"], video["height"]) == (1024, 576),
          "Expected 1024 x 576 at 24 fps")
    check(audio["sample_rate"] == "48000" and audio["channels"] == 2, "Audio format")
    for stream in (audio, video):
        check(float(stream["start_time"]) == 0 and float(stream["duration"]) == frames/24, "Stream length")
    cmd = ["ffmpeg", "-v", "error", "-xerror", "-i", clip]
    stills, errors = [], []
    with sp.Popen(cmd + ["-an", "-pix_fmt", "rgb24", "-f", "rawvideo", "-"], stdout=sp.PIPE) as pipe:
        prev = None
        for f in range(frames):
            raw = pipe.stdout.read(1024*576*3)
            check(len(raw) == 1024*576*3 and prev != raw, f"Missing or frozen picture at {f}")
            prev = raw
            pixels = np.frombuffer(raw, np.uint8).reshape(576, 1024, 3)
            with Image.open(folder/f"{f:04}.ppm") as image:
                errors.append(float(np.abs(np.asarray(image).astype(np.int16)-pixels).mean()))
            check(errors[-1] < 5 and pixels.std() > 15, f"Picture mismatch at {f}")
            if f in still_frames:
                path = folder/f"view-{f:04}.png"
                Image.fromarray(pixels).save(path)
                stills.append((f"{f:02}    /    {f/24:.3f} s", path))
        check(not pipe.stdout.read(1) and pipe.wait()==0, "Unexpected picture count")
    build_contact_sheet(stills, folder/"review.png", 3, 410)
    hdr = {}
    for f in seek:
        for ext in ("lin", "ppm"):
            file = f"{f:04}.{ext}"
            check((folder/file).read_bytes() == (replay/file).read_bytes(), f"Replay changed {file}")
        stats = analyze_linear(folder/f"{f:04}.lin")
        check(stats["nonfinite"] == 0 and stats["lum_p95"] > stats["lum_p05"], "Bad linear frame")
        hdr[f] = stats
    hits, cues, pcm = audit_sound(folder, cmd, name, frames, mix_report, hit_count)
    report = dict(frames=len(errors), max_mae_8bit=max(errors), linear=hdr, hits=hits,
                  audio_samples=len(pcm), replay_frames=list(hdr))
    return report, cues, pcm


def audit_sound(folder, cmd, name, frames, mix_report, hit_count):
    """Compare decoded audio with the master and check individual arrival times."""
    cues = json.loads((folder/"events.json").read_text())
    mix = json.loads((folder/mix_report).read_text())
    master, sr = sf.read(folder/(name+".wav"))
    pcm = np.frombuffer(sp.check_output(cmd + ["-vn","-f","f32le","-"]),"<f4").reshape(-1,2)[:len(master)]
    check(sr == 48000 and master.shape == pcm.shape == (frames*2000,2) and mix["audio"]["passed"], "Master")
    check(np.isfinite(pcm).all() and np.abs(pcm).max() < 1, "Invalid decoded audio")
    check(len(cues["impacts"]) == len(mix["arrivals"]) == hit_count, "Impact count")
    hits = []
    for event, heard in zip(cues["impacts"], mix["arrivals"]):
        k = event["tick"] + round(event["distance"]*sr/343)
        check(heard["arrival"] == k and heard["tick"] == event["tick"], "Travel time")
        a, b = [track[k-128:k+1250].mean(axis=1) for track in (master, pcm)]
        lag = int(np.argmax(correlate(a,b)) - len(a) + 1)
        similarity = float(np.corrcoef(a,b)[0,1])
        check(abs(lag)<=1 and similarity>0.94, "Audio drift")
        hits.append(dict(**heard, lag=lag, correlation=similarity))
    return hits, cues, pcm


def audit(folder, replay, plain):
    report, cues, pcm = audit_media(folder, replay, "lookout", 72,
        [0, 8, 13, 17, 21, 24, 26, 31, 38, 43, 49, 52, 56, 62, 71], (71, 0, 43, 52), "sound.json", 3)
    compare = []
    for f in [0, 43, 52]:
        name = f"{f:04}.ppm"
        compare += [(f"Base surfaces    /    {f}",plain/name), (f"Winter coat    /    {f}",folder/name)]
    build_contact_sheet(compare, folder/"fur.png", 2, 640)
    check((folder/"events.json").read_bytes() == (replay/"events.json").read_bytes(), "Cue replay")
    left, right = [np.asarray(cues["controls"]["air"+side]) for side in ("-1","1")]
    check(np.array_equal(left[:,:2],right[:,:2]) and not np.array_equal(left[:,2:],right[:,2:]),
          "Expected one exhale envelope at two moving source locations")
    t = int(left[left[:,1].argmax(),0])
    check(96000 < t < 105000 and np.std(pcm[t-2500:t+2500]) > np.std(pcm[:5000]), "Exhale missing")
    report["exhale_peak_tick"] = t
    return report


if __name__ == "__main__":
    base = Path(sys.argv[1])
    report = audit(base, base/"replay", base/"plain")
    (base/"verification.json").write_text(json.dumps(report,indent=2))
    print("Verified", report["frames"], "frames and", report["audio_samples"], "stereo samples")
