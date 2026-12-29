"""Check the delivered edit by decoding every video frame, including the last."""
import json
from pathlib import Path
import subprocess
import sys
import numpy as np

movie = Path(sys.argv[1])
streams = json.loads(subprocess.check_output([
    "ffprobe", "-v", "error", "-show_streams", "-of", "json", movie]))["streams"]
video, sound = streams
assert video["codec_name"] == "h264" and video["avg_frame_rate"] == "24/1"
assert sound["channels"] == 2 and sound["sample_rate"] == "48000"
assert float(video["duration"]) == float(sound["duration"]) == 25
subprocess.run(["ffmpeg", "-v", "error", "-xerror", "-i", movie, "-f", "null", "-"], check=True)
raw = subprocess.check_output(["ffmpeg", "-v", "error", "-i", movie, "-vf", "scale=176:99",
                               "-pix_fmt", "gray", "-f", "rawvideo", "-"])
frames = np.frombuffer(raw, np.uint8).reshape(600, 99, 176)
assert len({f.tobytes() for f in frames}) == 600
assert frames.mean(axis=(1, 2)).min() > 10
change = np.abs(np.diff(frames.astype(np.int16), axis=0)).mean(axis=(1, 2))
cuts = [62, 107, 162, 234, 303, 380, 493]
assert sorted((np.argsort(change)[-7:]+1).tolist()) == cuts
print(f'{movie.name} • {video["width"]}×{video["height"]} • 600 distinct frames at 24 fps')
print("Both tracks 25.000 s. Seven cuts detected at", cuts)
