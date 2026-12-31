#!/usr/bin/env python3
"""Render every shot of the film, one process on each graphics card.

A second process on the same card only queues behind the first and takes another 3 GB
of memory. The temporal history starts afresh at every cut, so shots can render on
different cards and the picture does not change. The film chooses its own shutter
slices, frame by frame.

frames.py PLAY TRUCK.json GT.json WORK [WORKERS] [CARD ...]
  WORK holds cues.json and takes/. WORKERS is per card. A CARD is a model name such as
  "7900 XT". Without any, SCULPT_CARDS (comma separated) or the 7900 XTX is used.
  Write "7900 XT@1" when the denoiser cannot find a second card: 1 is its place in rocminfo.
  Shots that would come out as they did in another film folder beside WORK are linked from
  there, see src/sculpt/sameshot.nim. FRESH=1 renders everything.
  Each process takes about 3 GB of memory at 2520 by 1080.
"""
import json, os, shutil, subprocess, sys, threading, time
from pathlib import Path

play, truck, gt, work = sys.argv[1:5]
workers = int(sys.argv[5]) if len(sys.argv) > 5 else 1
cards = sys.argv[6:] or [c.strip() for c in os.environ.get("SCULPT_CARDS", "7900 XTX").split(",")]
work = Path(work).resolve()
cues = json.loads((work / "cues.json").read_text())
film = work / "film"
film.mkdir(exist_ok=True)
shots = [tuple(r) for r in cues["shots"]]
assert shots[0][0] == 0 and shots[-1][1] == cues["frames"]

# Older versions of the film, newest first. A film that is not one of them matches nothing.
earlier = [] if os.environ.get("FRESH") else sorted((p.parent for p in work.parent.glob("*/film/prints") if p.parent != film), key=lambda p: p.stat().st_mtime, reverse=True)

def length(r): return r[1] - r[0]
def done(r): return all((film / f"{i:04d}.ppm").exists() for i in range(*r))

queue = sorted((r for r in shots if not done(r)), key=length)   # Longest first, off the end.
lock, failed, began = threading.Lock(), [], time.time()

def run(k, card):
    # A shell that sets HIP_VISIBLE_DEVICES=0 hides the second card from the denoiser.
    card, _, place = card.partition("@")
    env = dict(os.environ, SCULPT_CARD=card, EARLIER=os.pathsep.join(map(str, earlier)))
    if len(cards) > 1 or place: env.pop("HIP_VISIBLE_DEVICES", None)
    if place: env["ROCR_VISIBLE_DEVICES"] = place
    while not failed:
        with lock:
            if not queue: return
            r = queue.pop()
        part = work / f"part{r[0]:04d}"
        shutil.rmtree(part, ignore_errors=True)
        part.mkdir()
        (part / "takes").symlink_to(work / "takes")
        if (work / "pressed.json").exists(): shutil.copy(work / "pressed.json", part)
        with open(part / "log.txt", "w") as log:
            code = subprocess.run([play, truck, gt, part, "film", str(r[0]), str(r[1])], stdout=log, stderr=subprocess.STDOUT, env=env).returncode
        made = sorted((part / "film").glob("*.ppm"))
        if code or len(made) != r[1] - r[0]:
            failed.append(r)
            print(f"Shot {r} stopped with {code}, {len(made)} frames. See {part / 'log.txt'}", flush=True)
            return
        for f in made: f.replace(film / f.name)
        (film / "prints").mkdir(exist_ok=True)
        for f in (part / "film" / "prints").glob("*.txt"): f.replace(film / "prints" / f.name)
        same = "are unchanged" in (part / "log.txt").read_text()
        shutil.rmtree(part)
        print(f"{time.time() - began:5.0f} s  {card} {k}  frames {r[0]}-{r[1] - 1}{'  unchanged' if same else ''}", flush=True)

team = [threading.Thread(target=run, args=(k, card)) for k in range(workers) for card in cards]
for t in team: t.start()
for t in team: t.join()
sys.exit(bool(failed) or not all(done(r) for r in shots))
