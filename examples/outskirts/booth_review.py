"""Check the delivered cut against the rendered exposures, master and clock."""
from pathlib import Path
import json
import subprocess as sp
import sys

import cv2 as cv
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "ridge"))
from verify import audit_sound, build_contact_sheet, check


def audit(out):
    cv.setNumThreads(2)
    work = out / ".build"
    movie = out / "One-More.mp4"
    video, audio = json.loads(sp.check_output([
        "ffprobe", "-v", "error", "-show_streams", "-of", "json", movie]))["streams"]
    check((video["width"], video["height"], video["avg_frame_rate"]) == (1920, 1080, "24/1"),
          "Expected 1080p at 24 fps")
    check((audio["sample_rate"], audio["channels"]) == ("48000", 2), "Stereo format")
    for stream in (video, audio):
        check(float(stream["start_time"]) == 0 and float(stream["duration"]) == 12.5, "Stream length")
    cmd = ["ffmpeg", "-nostdin", "-v", "error", "-xerror", "-i", movie]
    hits, cues, pcm = audit_sound(work, cmd, "mix", 300, "mix.json", 5)
    flashes = [e["tick"]//2000 for e in cues["impacts"] if e["id"] == "shutter"]
    stills, errors, light, motion = [], [], [], []
    prev = None
    decode = cmd + ["-an", "-pix_fmt", "bgr24", "-f", "rawvideo", "-"]
    with sp.Popen(decode, stdout=sp.PIPE) as pipe:
        for i in range(300):
            raw = pipe.stdout.read(1920*1080*3)
            check(len(raw) == 1920*1080*3, f"Missing frame {i}")
            image = np.frombuffer(raw, np.uint8).reshape(1080, 1920, 3)
            src = cv.imread(str(work/"film"/f"{i:04}.ppm"))
            errors.append(float(cv.absdiff(image, src).mean()))
            check(errors[-1] < 5, f"Frame {i} does not match its render")
            # Measure movement in the portrait at reduced size to reject film grain.
            gray = cv.cvtColor(cv.resize(image[:, 480:1440], (240, 270),
                               interpolation=cv.INTER_AREA), cv.COLOR_BGR2GRAY)
            light.append(float(gray.mean()))
            if prev is not None:
                motion.append(float(cv.absdiff(gray, prev).mean()))
                check(motion[-1] > 0, f"Frozen frame {i}")
            prev = gray
            if i in [0, 18, 29, 30, 35, 43, 66, 96, 111, 112, 125, 142, 156, 174, 196,
                     198, 211, 226, 239, 240, 249, 259, 276, 299]:
                path = work / f"view-{i:04}.png"
                check(cv.imwrite(str(path), image), "Saving still")
                stills.append((f"{i:03}   /   {i/24:.2f} s", path))
        check(not pipe.stdout.read(1) and pipe.wait() == 0, "Unexpected picture count")
    for f in flashes:
        check(light[f] > max(light[f-1], light[f+1]) + 8, f"Flash timing at {f}")
    build_contact_sheet(stills, work/"review.jpg", 4, 350)
    report = dict(frames=len(errors), max_mae=max(errors), min_motion=min(motion),
                  hits=hits, audio_samples=len(pcm), flashes=flashes)
    print(report)
    (work/"verification.json").write_text(json.dumps(report, indent=2))


if __name__ == "__main__":
    audit(Path(sys.argv[1]))
