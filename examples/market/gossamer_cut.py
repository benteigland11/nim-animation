"""Render the flight insert alone or in a four-angle stereo cut."""
from pathlib import Path
import json
import sys

import numpy as np
from PIL import Image
from spindle_cut import audit_media, build_contact_sheet, check, encode, sound, stereo, tracks

FIRST, PAST = 90, 162
CUTS = (24, FIRST, PAST)
CONTROL = (95, 104, 124, 145)


def read(folder, name):
    return json.loads((folder/f"{name}.json").read_text())


def motion(folder):
    sheet = read(folder, "events")
    rows = np.asarray(read(folder, "steps"))
    ticks = np.arange(173920, 330000, 160)
    check(sheet["rate"] == 48000 and sheet["samples"] == 480000 and not sheet["impacts"],
          "Insert clock")
    check(rows.shape == (len(ticks), 6) and np.isfinite(rows).all() and
          np.array_equal(rows[:, 0], ticks), "Missing physics steps")
    check(rows[:, 1].max() < 0.15 and rows[:, 2].max() < 9 and rows[:, 3].min() > 0
          and rows[:, 5].max() < 0.06, "Stretch, speed, intersection or guide departure")
    curves = sheet["controls"]
    guide = read(folder, "guide")["controls"]
    check(len(guide) == 8 and set(curves) == set(guide) | {"folds"}, "Expected nine tracks")
    for name, curve in curves.items():
        keys = np.array(curve)
        check(keys.shape == (len(rows), 4) and np.isfinite(keys).all()
              and np.array_equal(keys[:, 0], ticks), name+" clock")
    check(np.array_equal(np.array(curves["folds"])[:, 1], rows[:, 4]) and
          np.array_equal(np.array(curves["pull"])[:, 1], rows[:, 1]) and
          np.any(rows[:, 4] > 0) and np.all(rows[rows[:, 3] > 0.0018*1.08, 4] == 0),
          "Cloth audio must follow actual strain and sliding contact")
    a = np.array(read(folder, "shutter"))
    times = [(i, j, i*2000+(j-1)*170) for i in range(FIRST, PAST) for j in range(3)]
    check(a.shape == (len(times), 7) and np.isfinite(a).all() and
          np.array_equal(a[:, :3], times) and np.all(a[:, 3:] > [0, 0.15, 0.2, 0.4]),
          "Unsafe shutter samples")
    return sheet, dict(steps=len(rows), peak_strain=rows[:, 1].max(), peak_speed=rows[:, 2].max(),
                       guide_departure_m=rows[:, 5].max(), min_step_gap_m=rows[:, 3].min(),
                       slide_keys=int(np.sum(rows[:, 4] > 0)), shutter_samples=len(a),
                       min_shutter_gap_m=a[:, 3].min(), min_camera_set_m=a[:, 4].min(),
                       min_cloth_set_m=a[:, 5].min(), min_camera_vertex_m=a[:, 6].min())


def link(folder, out, frame, source):
    (out/f"{frame:04}.ppm").symlink_to((folder/f"{source:04}.ppm").resolve(strict=True))


def picture(out, sheet, info, stills, impacts=()):
    encode(out)
    report, cues, pcm = audit_media(out, None, "silk", sheet["samples"]//2000, stills, (),
                                     "mix.json", len(impacts))
    check(tuple(e["id"] for e in cues["impacts"]) == impacts, "Impact selection")
    report.update(info, channel_correlations=stereo(out, pcm))
    (out/"verification.json").write_text(json.dumps(report, indent=2)+"\n")
    print("PASS", report["frames"], "frames", report["channel_correlations"])


def insert(folder, out):
    cues, info = motion(folder)
    out.mkdir()
    sheet = dict(cues, samples=(PAST-FIRST)*2000, controls={
        name: [[t-2000*FIRST, *key] for t, *key in curve if FIRST*2000 <= t < PAST*2000]
        for name, curve in cues["controls"].items()})
    (out/"events.json").write_text(json.dumps(sheet))
    sound([sheet], out)
    for i in range(FIRST, PAST):
        link(folder, out, i-FIRST, i)
    picture(out, sheet, info, (0, 5, 10, 14, 19, 24, 30, 34, 37, 42, 46, 50, 55, 65, 71))


def edit(folder, paths, out, *, opening=None, wrist_edit=None):
    guide_cues = None if opening is None else read(paths[0], "guide")
    if wrist_edit is not None:
        check(opening is not None and opening["cut"]*2000+4800 <= wrist_edit[0]
              < wrist_edit[1] <= FIRST*2000-4800, "Reach overlaps an audio dissolve")
    sheets, matches = tracks(paths, guide=guide_cues, wrist_edit=wrist_edit)
    insert_cues, info = motion(folder)
    guide = read(folder, "guide")["controls"]
    for name, curve in guide.items():
        keys = np.asarray(curve)
        idx = keys[:, 0].astype(int)//160
        check(np.array_equal(np.array(sheets[2]["controls"][name])[idx, :2], keys[:, :2]),
              "Original performance changed at "+name)
    matches["flight-guide"] = sum(map(len, guide.values()))
    out.mkdir()
    cuts = CUTS if opening is None else (opening["cut"], FIRST, PAST)
    if opening is not None:
        info["opening"] = opening
    sound([*sheets[:2], insert_cues, sheets[2]], out, cuts)
    for i in range(240):
        src = (paths[0], paths[1], folder, paths[2])[sum(i >= c for c in cuts)]
        link(src, out, i, i)
    picture(out, sheets[2], dict(info, cuts=cuts, matched_motion_keys=matches),
            (0, 12, cuts[0]-1, cuts[0], 37, 49, 71, 89, 90, 95, 104, 124, 127, 145, 161, 162, 172, 196, 203, 212, 239),
            ("step",)*(1 if opening is None else 2)+("catch","catch"))


def compare(folder, plain, replay):
    tiles, errors = [], {}
    for i in CONTROL:
        images = []
        for label, src in (("Guide    60 x 10", plain), ("Gathered    96 x 24", folder)):
            p = src/f"{i:04}.ppm"
            with Image.open(p) as image:
                images.append(np.array(image, dtype=float))
            tiles.append((f"{label}    /    Frame {i}", p))
        errors[i] = float(np.abs(images[0]-images[1]).mean())
        check(errors[i] > 0.5, "No visible refinement")
    for i in (161, 90, 124):
        for ext in ("lin", "ppm"):
            file = f"{i:04}.{ext}"
            check((folder/file).read_bytes() == (replay/file).read_bytes(), "Replay changed "+file)
    build_contact_sheet(tiles, folder/"comparison.png", 2, 550)
    print("PASS shuffled replay and control differences", errors)


if __name__ == "__main__":
    args = [Path(x) for x in sys.argv[1:]]
    if len(args) == 2:
        insert(*args)
    elif len(args) == 3:
        compare(*args)
    elif len(args) == 5:
        edit(args[0], args[1:4], args[-1])
    else:
        raise SystemExit("Expected film [output | plain replay | wide portrait flight output]")
