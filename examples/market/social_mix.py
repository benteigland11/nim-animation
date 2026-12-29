"""Replay listener controls on the edit clock. Synthesize dry audio at 48 kHz."""
import json
from pathlib import Path
import subprocess
import sys

import numpy as np

from spindle_cut import check, read_cues, sound
from thermal_cut import read, soundtrack


def conform(sheet, source, screen, start=0):
    """Re-key a local listening window at 300 Hz. Keep impact distances in metres."""
    def project(t):
        return int(round(np.interp(start+t, source, screen) - origin))

    origin = int(np.interp(start, source, screen))
    check(sheet["rate"] == 48000 and start + sheet["samples"] <= source[-1], "Listener clock")
    n = project(sheet["samples"])
    ticks = np.arange(0, n, 160)
    local = np.interp(ticks+origin, screen, source)-start
    controls = {}
    for name, rows in sheet["controls"].items():
        t, *fields = np.array(rows).T
        # Some microphones cover just the insert and its audio handles.
        keep = (local >= t[0]) & (local <= t[-1])
        values = [np.interp(local[keep], t, v) for v in fields]
        controls[name] = [[int(t), *v] for t, *v in zip(ticks[keep], *values, strict=True)]
    impacts = [dict(hit, tick=project(hit["tick"])) for hit in sheet["impacts"]]
    return dict(sheet, samples=n, controls=controls, impacts=impacts)


def remix(wide, lead, insert, continuous, out):
    source, screen = np.loadtxt(out/"map", dtype=int).T
    check(np.all(np.diff(source)>0) and np.all(np.diff(screen)==80)
          and source[0]==screen[0]==0 and source[-1]==720000 and screen[-1]==864000, "Edit map")

    def frame(i):
        t = np.interp(i*2000, source, screen)
        check(t % 2000 == 0, "Cut must land on a frame")
        return int(t//2000)

    angles = [conform(read(p, "events"), source, screen)
              for p in (wide, lead, insert, continuous/"flight")]
    voice = out/"portrait"
    voice.mkdir(exist_ok=True)
    (voice/"events.json").write_text(json.dumps(angles[1]))
    subprocess.run([out/"voice", voice], check=True)
    angles[1] = read_cues(voice)
    base = out/"lead"
    base.mkdir(exist_ok=True)
    sound(angles, base, tuple(map(frame, (33, 90, 162))))
    near, far = (conform(read(continuous/"new", k), source, screen, 228*2000)
                 for k in ("ledge", "sky"))
    soundtrack(base, out, near, far, start=frame(228), splice=frame(240),
               cut=frame(264), gain_db=5.5)
    check(read(out,"events")["samples"] == screen[-1], "Mix duration")
    report = read(out, "mix")
    check([e["id"] for e in report["arrivals"]] == ["step","step","catch","catch"], "Cue count")
    print(report)


if __name__ == "__main__":
    remix(*map(Path, sys.argv[1:]))
