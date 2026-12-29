"""Check the delivered streams against the source frames, geometry and audio."""
import json
from pathlib import Path
import subprocess
import sys

import numpy as np
from PIL import Image
from scipy import signal
import soundfile as sf

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "departments/lookdev"))
from review import build_contact_sheet
from metrics import analyze_linear


def check(ok, why):
    if not ok:
        raise ValueError(why)


def verify_grip(geometry, sheet, render):
    before, start = geometry["before"], geometry["onset"]
    onset = start["tick"]
    check(before["tick"]+1 == onset and before["gapM"] > 0 and start["gapM"] == 0,
          "Unresolved hand contact")
    rub = sheet["controls"]["rub"]
    check(any(t == onset and v == 0 for t, v, *_ in rub)
          and all(v == 0 for t, v, *_ in rub if t < onset)
          and any(v > 0 for t, v, *_ in rub if t > onset), "Early or missing peel sound")
    samples = geometry["exposures"]
    # Reconstruct the actual exposure midpoints independently from the render log.
    expected = []
    rows = render.read_text().splitlines()
    check(len(rows) == 72, "Incomplete render log")
    for frame, row in enumerate(rows):
        fields = row.split()
        check(int(fields[0]) == frame and fields[4] == "slices", "Unexpected render order")
        count = int(fields[3])
        check(2 <= count <= 8, "Bad shutter plan")
        for i in range(count):
            tick = frame*2000 + int((2*i + 1 - count)*2000*116/(720*count))
            expected.append((frame, i, tick))
    check([(x["frame"], x["slice"], x["tick"]) for x in samples] == expected,
          "Shutter coverage differs from render")
    held = [x for x in samples if x["tick"] >= onset]
    check(held and all(x["gapM"] == 0 for x in held), "Lost contact")
    check(all(x["gapM"] > 0 for x in samples if x["tick"] < onset), "Early contact")
    check(all(x["radiusGapM"] > -1e-6 and x["peelExcessM"] < 0.0005 for x in samples),
          "Skin or peel departed from nominal sphere")
    low = min(x["floorM"] for x in samples)
    check(low > 0, "Hand hit the table")
    lift = max(x["centreM"][1] for x in held) - start["centreM"][1]
    check(lift > 0.15 and all(x["closure"] == 1 for x in held if x["centreM"][1] > 0.037),
          "Lift missing or fingers opened")
    locked = [x for x in held if x["closure"] == 1]
    marks = locked[0]["marks"]
    slip = max(x["slipM"] for x in locked)
    check(marks > 100 and all(x["marks"] == marks for x in locked) and slip < 1e-6,
          "Skin slipped across the fruit")
    return dict(exposures=len(samples), held=len(held), min_hand_height_m=low, lift_m=lift,
                marks=marks, locked_samples=len(locked), max_slip_m=slip)


def audit(root, name="stall"):
    check(name in ("lift", "stall"), "Unknown film")
    lifting = name == "lift"
    width, height, count = (1152, 648, 72) if lifting else (960, 540, 84)
    path = root / f"{name}.mp4"
    video, audio = json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-show_streams", "-of", "json", path]))["streams"]
    check(video["avg_frame_rate"] == "24/1" and (video["width"], video["height"]) == (width, height),
          "Frame rate or dimensions")
    check(audio["channels"] == 2 and audio["sample_rate"] == "48000", "Audio format")
    for stream in [video, audio]:
        check(float(stream["duration"]) == count/24 and float(stream["start_time"]) == 0, "Bad clock")
    cmd = ["ffmpeg", "-xerror", "-v", "error", "-i", path]
    report, errors, items = {}, [], []
    selected = [0, 8, 10, 11, 12, 13, 16, 22, 30, 31, 32, 39, 46, 61, 83]
    if lifting:
        selected = [0, 8, 13, 17, 21, 23, 24, 26, 29, 31, 35, 40, 47, 56, 71]
    with subprocess.Popen(cmd + ["-an", "-pix_fmt", "rgb24", "-f", "rawvideo", "-"],
                          stdout=subprocess.PIPE) as d:
        previous = None
        for frame in range(count):
            pixels = d.stdout.read(width*height*3)
            check(len(pixels)==width*height*3 and previous!=pixels, f"Missing or repeated frame {frame}")
            previous = pixels
            rgb = np.frombuffer(pixels,np.uint8).reshape(height,width,3)
            with Image.open(root/f"{frame:04d}.ppm") as img:
                errors.append(float(np.abs(np.asarray(img).astype(np.int16)-rgb).mean()))
            check(errors[-1]<6 and rgb.std()>12, f"Bad image at {frame}")
            if frame in selected:
                png = root/f"view-{frame:04d}.png"
                Image.fromarray(rgb).save(png)
                items.append((f"Frame {frame:02d}   /   {frame/24:.3f} s",png))
        check(not d.stdout.read(1) and d.wait()==0,"Unexpected video length")
    build_contact_sheet(items,root/"review.png",3,396)
    report.update(frames=len(errors),max_frame_mae_8bit=max(errors))
    hdr = {}
    for frame in ((0,23,31,71) if lifting else (0,11,31,83)):
        stats = analyze_linear(root/f"{frame:04d}.lin")
        check(stats["nonfinite"]==0 and stats["lum_p95"]>stats["lum_p05"],"Invalid HDR")
        hdr[frame]=stats
    report["linear"]=hdr

    master,sr = sf.read(root/f"{name}.wav")
    pcm = np.frombuffer(subprocess.check_output(cmd+["-vn","-f","f32le","-"]),"<f4").reshape(-1,2)[:len(master)]
    check(sr==48000 and pcm.shape==master.shape==(count*2000,2),"Unexpected sample count")
    check(np.isfinite(pcm).all() and np.abs(pcm).max()<1, "Clipped or invalid audio")
    sheet=json.loads((root/"events.json").read_text())
    mix=json.loads((root/"sound.json").read_text())
    geometry=json.loads((root/"contacts.json").read_text())
    check(mix["audio"]["passed"],"Audio audit")
    events = sheet["impacts"]
    if lifting:
        report["grip"] = verify_grip(geometry, sheet, root/"render.log")
        geometry = [geometry["onset"]]
    expected = ["palm"] if lifting else ["oak"]*4+["rind"]
    check([e["id"] for e in events]==expected,"Contact sequence")
    check(len(events)==len(geometry)==len(mix["arrivals"]),"Missing contact data")
    hits=[]
    for event,g,heard in zip(events,geometry,mix["arrivals"]):
        tick=event["tick"]
        k=tick+round(sr*event["distance"]/343)
        check(g["tick"]==tick==heard["tick"] and event["id"]==heard["id"] and k==heard["arrival"],
              "Contact time drift")
        if not lifting:
            check(g["gapM"]<0.0005 and abs(g["bottomM"])<0.0005, "Peel missed contact")
        section=slice(k-240,k+960)
        a,b=master[section].mean(axis=1),pcm[section].mean(axis=1)
        lag=int(np.argmax(signal.correlate(a,b))-len(a)+1)
        corr=float(np.corrcoef(a,b)[0,1])
        check(abs(lag)<=1 and corr>0.95,"Audio drift")
        hits.append(dict(**event,**{key:value for key,value in g.items() if key!="tick"},
                         arrival=k,codec_lag=lag,correlation=corr))
    report.update(samples=len(pcm),peak=float(np.abs(pcm).max()),contacts=hits)
    return report


if __name__ == "__main__":
    out = Path(sys.argv[1])
    result = audit(out, *sys.argv[2:])
    (out/"verification.json").write_text(json.dumps(result,indent=2))
    print("Verified",result["frames"],"frames and",len(result["contacts"]),"contacts")
