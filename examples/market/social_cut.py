"""Conform native exposures, then verify both social encodes against one stereo master."""
import json
from pathlib import Path
import subprocess as sp
import sys
import struct

import numpy as np

from spindle_cut import check, stereo
from verify import audit_sound

FRAMES = 432
# Keep the reach and the passing silk together. Follow the face as she
# looks up. Other changes of framing coincide with hard cuts.
LEFT = ("if(lt(n,44),182,if(lt(n,120),"
        "254+32*(1-cos(PI*clip((n-68)/36,0,1))),"
        "if(lt(n,192),216,if(lt(n,318),232,204))))")


def assemble(original, work):
    source, screen = np.loadtxt(work/"map", dtype=int).T
    ticks = source[::25]
    check(np.array_equal(screen[::25], np.arange(FRAMES+1)*2000), "Frame clock")
    for i in range(FRAMES):
        path = work/"film"/f"{i:04}.ppm"
        if 120 <= i < 220 or 280 <= i < 366:
            check(ticks[i]%2000==0 and ticks[i+1]-ticks[i]==2000, "Native exposure")
            old = (original/f"{ticks[i]//2000:04}.ppm").resolve(strict=True)
            if not path.is_symlink():
                path.symlink_to(old)
            check(path.resolve()==old, "Wrong source frame")
        check(path.stat().st_size >= 1024*576*3, f"Short frame {i}")


def assemble_native(work):
    """Require 1080p linear exposures and the corresponding display pixels."""
    film = work/"film"
    film.mkdir(exist_ok=True)
    shape = (1920, 1080)
    for i in range(FRAMES):
        # The silk insert carries the source frame number. All other views
        # render directly on the final timeline, including the speed ramps.
        stem = work/"insert"/f"{i-30:04}" if 120 <= i < 192 else work/"frames"/f"{i:04}"
        with stem.with_suffix(".lin").open("rb") as f:
            check(f.read(12)==struct.pack("<4sII", b"LIN1", *shape)
                  and f.seek(0,2)==12+1920*1080*12, f"Wrong linear exposure at {i}")
        ppm = stem.with_suffix(".ppm").resolve(strict=True)
        with ppm.open("rb") as f:
            header = b"P6\n1920 1080\n255\n"
            check(f.read(len(header))==header and f.seek(0,2)==len(header)+1920*1080*3,
                  f"Wrong display frame at {i}")
        path = film/f"{i:04}.ppm"
        if not path.is_symlink():
            path.symlink_to(ppm)
        check(path.resolve()==ppm, f"Wrong source exposure at {i}")


def encode(work, path, square, *, native=False):
    width = 1080 if square else 1920
    crop = f"crop=576:576:'{LEFT}':0," if square else ""
    vf = crop + f"scale={width}:1080:flags=lanczos:out_color_matrix=bt709,setsar=1"
    options = ["-crf","15","-preset","medium"]
    if native:
        check(not square, "Native output is widescreen")
        assemble_native(work)
        # Convert full-range RGB to BT.709 YUV without changing the raster.
        vf = "scale=iw:ih:out_color_matrix=bt709:out_range=tv,setsar=1"
        options = ["-crf","14","-preset","slow","-profile:v","high","-g","48"]
    sp.run(["ffmpeg","-nostdin","-v","error","-n","-framerate","24","-i",work/"film/%04d.ppm",
            "-i",work/"silk.wav","-vf",vf,"-c:v","libx264",*options,
            "-pix_fmt","yuv420p","-colorspace","bt709","-color_trc","bt709","-color_primaries","bt709",
            "-movflags","+faststart","-c:a","aac","-b:a","256k",path], check=True)

    v, a = json.loads(sp.check_output(["ffprobe","-v","error","-show_streams","-of","json",path]))["streams"]
    check((v["width"], v["height"], v["avg_frame_rate"])==(width,1080,"24/1"), "Picture format")
    check(a["sample_rate"]=="48000" and a["channels"]==2, "Stereo format")
    for stream in (v, a):
        check(float(stream["start_time"])==0 and float(stream["duration"])==FRAMES/24, "Duration")
    cmd = ["ffmpeg","-nostdin","-v","error","-xerror","-i",path]
    hits, _, pcm = audit_sound(work, cmd, "silk", FRAMES, "mix.json", 4)
    hashes = sp.check_output(cmd+["-an","-fps_mode","passthrough","-f","framemd5","-"],text=True)
    rows = [r.split(",") for r in hashes.splitlines() if not r.startswith("#")]
    check([int(r[2]) for r in rows]==list(range(FRAMES)) and len({r[-1] for r in rows})==FRAMES,
          "Repeated or missing frames")
    return dict(width=width, frames=len(rows), hits=hits, correlations=stereo(work, pcm))


if __name__ == "__main__":
    source, destination = sys.argv[1:]
    out = Path(destination)
    work = out/".build"
    if source == "--native":
        reports = {"Native": encode(work, out/"The-Dyers-Pass-Native-1080p.mp4", False, native=True)}
    else:
        assemble(Path(source), work)
        reports = {fmt: encode(work, out/f"The-Dyers-Pass-{fmt}.mp4", fmt=="Feed")
                   for fmt in ("Feed","Wide")}
    (work/"verification.json").write_text(json.dumps(reports,indent=2))
    print(reports)
