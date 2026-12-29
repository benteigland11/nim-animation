"""Encode the race and check both streams before publishing the movie."""
import json
from pathlib import Path
import shutil
import subprocess
import sys

work, out = map(Path, sys.argv[1:])
movie = work / "race.pending.mp4"
frames = work / "master" / "film"
sensor = json.loads((frames / "final.json").read_text())
assert sensor["sensor"] == "gpu-cinematic-2x" and sensor["denoise"] == "OIDN-HIP"
assert sensor["sampling"].startswith("temporal-uncertainty") and "ray-query" in sensor["tracer"]
shutil.copyfile(frames / "final.json",out / "Renderer.json")
for index in range(300):
    path = frames / f"{index:04d}.ppm"
    if not path.is_file():
        raise FileNotFoundError(path)
sheet = json.loads((work / "apex_sounds.json").read_text())
assert sheet["samples"] == 600000
assert [cue["tick"] for cue in sheet["impacts"] if cue["id"] == "bootPlant"] == [159*2000,168*2000]
for event,frame in [("latchLock",66),("pinSeat",69),("pinSeat",78),("pinSeat",164),("latchLock",179)]:
    assert any(c["id"]==event and c["tick"]==frame*2000 for c in sheet["impacts"])
subprocess.run([
    "ffmpeg", "-loglevel", "error", "-xerror", "-y", "-framerate", "24",
    "-i", str(frames / "%04d.ppm"), "-i", str(work / "apex_gt.wav"),
    "-vf", "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p",
    "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
    "-c:v", "libx264", "-crf", "14", "-preset", "slow", "-threads", "12",
    "-c:a", "aac", "-b:a", "256k", "-movflags", "+faststart",
    "-metadata", "title=Ford GT | Corner Exit | Live", str(movie)
], check=True)
streams = json.loads(subprocess.check_output([
    "ffprobe", "-v", "error", "-count_frames", "-show_streams", "-of", "json", str(movie)
]))["streams"]
v, a = streams
assert (v["width"], v["height"], v["avg_frame_rate"], v["nb_read_frames"]) == (1920,1080,"24/1","300")
assert (a["channels"], a["sample_rate"]) == (2, "48000")
assert all(abs(float(s["duration"])-12.5) < 0.001 for s in streams)
subprocess.run(["ffmpeg", "-v", "error", "-xerror", "-i", str(movie), "-f", "null", "-"],check=True)
# Check decoded luminance too. A valid frame can be completely occluded
# if a tracked lens crosses the inside of the safety barrier.
thumbs = subprocess.check_output([
    "ffmpeg", "-v", "error", "-xerror", "-i", str(movie), "-vf", "scale=64:36,format=gray",
    "-f", "rawvideo", "-"
])
n = 64 * 36
assert len(thumbs) == n * 300
for frame in range(300):
    tile = thumbs[frame*n:(frame+1)*n]
    assert max(tile) - min(tile) > 32, f"Blocked camera on frame {frame}"
movie.replace(out / "Corner-Exit.mp4")
(out / "streams.json").write_text(json.dumps(streams, indent=2))
for frame, name in [(0,"Rear"),(51,"GT"),(78,"Takeoff"),(149,"Reach"),(159,"First-contact"),(165,"Landing"),(168,"Catch"),(211,"Stance"),(268,"Drive"),(299,"Helmet")]:
    subprocess.run(["ffmpeg","-v","error","-xerror","-y","-i",str(frames / f"{frame:04d}.ppm"),
                    "-frames:v","1",str(out / f"{name}.png")],check=True)
print("Verified 300 frames, 12.5 seconds, 48 kHz stereo")

review = [0, 25, 51, 66, 78, 96, 117, 138, 151, 159, 165, 187, 211, 230, 251, 268, 285, 299]
selection = "+".join(f"eq(n,{frame})" for frame in review)
subprocess.run([
    "ffmpeg", "-v", "error", "-xerror", "-y", "-i", str(out / "Corner-Exit.mp4"),
    "-vf", f"select='{selection}',scale=480:270,tile=3x6", "-frames:v", "1",
    "-q:v", "2", str(out / "Review.jpg")
], check=True)

# Provide a direct look at the mechanical motion independent of the dolly.
locked = work / "locked" / "film"
if (locked / "final.json").exists():
    cue = 204
    proof = work / "fixed.pending.mp4"
    preset = json.loads((locked / "final.json").read_text())
    assert preset["sensor"] == sensor["sensor"] and preset["tracer"] == sensor["tracer"]
    subprocess.run([
        "ffmpeg", "-v", "error", "-xerror", "-y", "-framerate", "24", "-start_number", str(cue),
        "-i", str(locked / "%04d.ppm"), "-ss", str(cue / 24), "-i", str(work / "apex_gt.wav"),
        "-t", "4", "-vf", "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p",
        "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
        "-af", "afade=t=in:d=0.035", "-c:v", "libx264", "-crf", "14",
        "-c:a", "aac", "-b:a", "256k", "-movflags", "+faststart", str(proof)
    ], check=True)
    view, sound = json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-count_frames", "-show_streams", "-of", "json", str(proof)
    ]))["streams"]
    assert view["nb_read_frames"] == "96" and view["avg_frame_rate"] == "24/1"
    assert all(float(channel["duration"]) == 4 for channel in (view, sound))
    subprocess.run(["ffmpeg", "-v", "error", "-xerror", "-i", str(proof), "-f", "null", "-"], check=True)
    proof.replace(out / "Standing.mp4")
    shutil.copyfile(locked / "final.json", out / "Standing-renderer.json")
    # This camera is stationary, so motion in the grille must come from
    # the model. Compare the decoded pixels around the drive.
    pixels = subprocess.check_output([
        "ffmpeg", "-v", "error", "-xerror", "-i", str(out / "Standing.mp4"),
        "-an", "-vf", "scale=320:180,crop=124:40:98:106,format=gray", "-f", "rawvideo", "-"
    ])
    size = 124*40
    assert len(pixels) == 96*size
    assert all(pixels[i-size:i] != pixels[i:i+size] for i in range(size,len(pixels),size))
    print("Verified 96 fixed-camera frames and four seconds of stereo")
