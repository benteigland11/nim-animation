"""Check the guided opening and cut across the counter into Upstream."""
from pathlib import Path
import json
import sys

import numpy as np
from PIL import Image
from gossamer_cut import edit, read
from check_upstream import hem_motion
from spindle_cut import sound, stereo, audit_media, check, build_contact_sheet, encode

CUT = 33


def opening(folder, closeup=False):
    steps = read(folder, "steps")
    a = np.array([s[:6] for s in steps["samples"]])
    motion = np.array(read(folder, "motion"))
    ticks = np.arange(0, 144000, 160)
    check(a.shape == (900, 6) and np.isfinite(a).all() and np.array_equal(a[:, 0], ticks),
          "Step order")
    check(motion.shape == (900, 4) and np.isfinite(motion).all() and
          np.array_equal(motion[:, 0], ticks), "Swing clock")
    check(a[:, 3].max() < 0.12 and a[:, 4].max() < 1e-4 and steps["plantedDrift"] < 1e-5,
          "Strain, contact or sliding foot")
    near_cut = motion[np.abs(motion[:, 0]-CUT*2000) <= 2000, 1]
    check(motion[:, 2].max() < 1e-6 and motion[0, 1] > 0.2 and near_cut.max() < 0.06,
          "Supported fabric or free hem departed from the guide")
    cues = read(folder, "events")
    ctl = cues["controls"]
    guide = read(folder, "guide")
    bloom = "petals" in ctl
    extra = {"wool", "petals"} if bloom else {"wool"}
    check(guide["rate"] == cues["rate"] == 48000 and
          guide["samples"] == cues["samples"] == 144000 and
          set(ctl) == set(guide["controls"]) | extra, "Listener or guide")
    for name in ("intake", "release", "cuff", "gust"):
        check(ctl[name] == guide["controls"][name], "Actor or gust changed")
    for name, column in (("pull", a[:, 3]), ("rail", a[:, 2]), ("wool", motion[:, 3])):
        curve = np.asarray(ctl[name])
        check(np.array_equal(curve[:, 0], ticks) and np.array_equal(curve[:, 1], column) and
              np.ptp(column) > 0.01, name+" drive")
    check(np.all(a[a[:, 1] == 0, 2] == 0), "Rail noise after release")
    check([e["tick"] for e in cues["impacts"]] == [7158, 58272, 109388] and
          all(e["id"] == "step" for e in cues["impacts"]), "Footfalls")
    shutter = np.asarray(read(folder, "shutter"))
    expected = [(i, j, i*2000+159*(j-1)) for i in range(72) for j in range(3)]
    check(shutter.shape == (216, 19 if bloom else 17) and np.isfinite(shutter).all() and
          np.array_equal(shutter[:, :3], expected), "Shutter changed")
    detail = {}
    if closeup:
        check(bloom, "Expected a bouquet")
        u = np.clip((np.trunc(shutter[:,2]/2)/48000-0.252)/(0.647-0.252),0,1)
        rack = u*u*(3-2*u)
        near, far = shutter[:,4], shutter[:,5]
        expected_focus = 1/((1-rack)/near+rack/far)
        check(np.allclose(shutter[:,3], expected_focus, atol=1e-6)
              and near[0]<1 and far[0]>2 and np.count_nonzero((rack>0)&(rack<1))>48,
              "Rack focus or lens timing")
        detail.update(focus_start_m=near[0], focus_end_m=far[-1])
    else:
        check(np.array_equal(shutter[:,3], shutter[:,5]), "Lost focus on the scarf")
    minima = shutter[:, 6:].min(axis=0)
    check(np.all(minima[:11] > [0.25, 0.05, 0.2, 0.1, 0.5, 0, 0.052, 0.2, 0.1, 0, 0]),
          "Set, lens, hand or cloth contact")
    if bloom:
        rows = read(folder, "rustle")
        xyz = np.array([r[1] for r in rows])
        eye = np.array([r[2] for r in rows])
        x = np.array(ctl["petals"])
        check(np.array_equal([r[0] for r in rows], ticks) and x.shape == (900,4)
              and np.array_equal(x[:,0], ticks) and np.isfinite(x).all()
              and np.array_equal(x[:,1], [r[3] for r in rows])
              and np.allclose(x[1:,1], 300*np.linalg.norm(np.diff(xyz, axis=0), axis=1), atol=1e-5)
              and np.allclose(x[:,3], np.linalg.norm(xyz-eye, axis=1), atol=1e-6)
              and np.ptp(x[:,1])>0.05 and np.ptp(xyz[:,0])>0.035,
              "Flower speed, travel or distance changed")
        check(minima[11]>0.4 and minima[12]>0.2, "Flower collision")
        detail.update(flower_camera_m=minima[11], flower_clearance_m=minima[12],
                      flower_travel_x_m=np.ptp(xyz[:,0]), flower_speed_m_s=x[:,1].max())
    return dict(**detail, cut=CUT, steps=len(a), peak_strain=a[:, 3].max(), max_swing_m=motion[:, 1].max(),
                max_supported_error_m=motion[:, 2].max(), max_departure_at_cut_m=near_cut.max(),
                shutter_samples=len(shutter), hand_gap_m=minima[6], wool_gap_m=minima[8],
                rail_gap_m=minima[9], fold_gap_m=minima[10])


def take(folder, info):
    sound([read(folder, "events")], folder)
    encode(folder)
    report, _, pcm = audit_media(folder, folder/"replay", "silk", 72,
        (0, 6, 12, 16, 21, 25, 30, 32, 35, 38, 41, 44, 49, 59, 71),
        (71, 0, 32), "mix.json", 3)
    tiles, changes = [], {}
    bloom = "flower_clearance_m" in info
    labels = ("Empty jar","Dye flowers") if bloom else ("Bale","Loose fibre")
    for i in ((0, 9, 17) if "focus_start_m" in info else (0, 16, 32)):
        frames = []
        for name, root in ((labels[0], folder/"bare"), (labels[1], folder)):
            file = root/f"{i:04}.ppm"
            tiles.append((f"{name}    /    {i}", file))
            with Image.open(file) as image:
                frames.append(np.asarray(image, dtype=float))
        error = np.abs(frames[1]-frames[0]).mean(axis=2)
        region = error[:, 480:920] if bloom else error[:, :420]
        changes[i] = int(np.sum(region > 10))
        check(changes[i] > 2000, "No visible "+labels[1])
    report.update(info, changed_pixels=changes, channel_correlations=stereo(folder, pcm))
    build_contact_sheet(tiles, folder/"comparison.png", 2, 550)
    (folder/"verification.json").write_text(json.dumps(report, indent=2)+"\n")
    print("PASS opening", info)


def compare(wide, close, out):
    """Two independently rendered cameras should hear the same performance."""
    a,b = opening(wide),opening(close, True)
    check("flower_camera_m" in a, "Need Bloom as first angle")
    sheets = [read(p,"events") for p in (wide,close)]
    left,right = (sheet["controls"] for sheet in sheets)
    check(left.keys()==right.keys(), "Changed source list")
    matched = 0
    for name, track in left.items():
        x,y = np.asarray(track),np.asarray(right[name])
        check(x.shape==y.shape==(900,4) and np.array_equal(x[:,:2],y[:,:2])
              and not np.array_equal(x[:,2:],y[:,2:]), "Source or perspective error in "+name)
        matched += len(x)
    def contacts(sheet):
        return [(e["tick"],e["id"],e["impulse"]) for e in sheet["impacts"]]
    check(contacts(sheets[0])==contacts(sheets[1]), "Footstep replay")
    for name in ("steps","motion"):
        check(read(wide,name)==read(close,name), "Changed "+name)
    check([r[1] for r in read(wide,"rustle")]==[r[1] for r in read(close,"rustle")],
          "Bunch position changed")
    # Camera-independent gaps on the set, counter, actor, hand, wool, rail,
    # folds and flower heads are measured on actual sampled geometry.
    cols = [7,9,11,12,14,15,16,18]
    check(np.array_equal(np.asarray(read(wide,"shutter"))[:,cols],
                         np.asarray(read(close,"shutter"))[:,cols]), "Geometry replay")
    out.mkdir()
    tiles = [(f"{name}    /    {i/24:.2f} s", folder/f"{i:04}.ppm")
             for i in (0,17,32,47,71) for name,folder in (("Bloom",wide),("Petals",close))]
    build_contact_sheet(tiles,out/"angles.png",2,552)
    report = dict(matched_keys=matched, shared_gaps=len(cols)*a["shutter_samples"],
                  wide=a, close=b)
    (out/"angles.json").write_text(json.dumps(report,indent=2)+"\n")
    print("PASS",matched,"motion keys across both cameras")


if __name__ == "__main__":
    closeup = sys.argv[1:2] == ["--petals"]
    lead = sys.argv[1:2] == ["--lead"]
    hem = lead or sys.argv[1:2] == ["--hem"]
    paths = [Path(a) for a in sys.argv[1+int(closeup or hem):]]
    if hem and len(paths) != 5:
        raise SystemExit("Expected --hem or --lead followed by opening portrait gossamer leeward output")
    if len(paths) == 1:
        take(paths[0], opening(paths[0],closeup))
    elif len(paths) == 3:
        compare(*paths)
    elif len(paths) == 5:
        wide, close, silk, flight, out = paths
        edit(silk, (wide, close, flight), out, opening=opening(wide,closeup),
             wrist_edit=hem_motion(close, lead) if hem else None)
    else:
        raise SystemExit("Expected [--petals] opening [portrait gossamer leeward output] or bloom petals comparison")
