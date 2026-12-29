"""Verify the reaction, clearance, sound controls and shuffled exposures."""
import json
from pathlib import Path
import sys

import numpy as np
from PIL import Image
import soundfile as sf

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/"ridge"))
from verify import audit_media, build_contact_sheet, check


def compare_takes(original, second):
    """Allow the sound of breath to move with the face as the acting changes."""
    def read(folder, name):
        return json.loads((folder/name).read_text())

    steps = read(original, "steps.json")
    check(len(steps) == 1200 and steps == read(second, "steps.json"),
          "Changed simulation, wrist, chest or finger timing")
    before, after = (read(folder, "events.json") for folder in (original, second))
    a, b = before.pop("controls"), after.pop("controls")
    check(before == after and a.keys() == b.keys() and "cinch" in a, "Different clock or cues")
    for name, curve in a.items():
        x, y = np.asarray(curve), np.asarray(b[name])
        check(x.shape == y.shape == (1200, 4) and np.array_equal(x[:, :2], y[:, :2]),
              "Changed timing or level for " + name)
        moved = not np.array_equal(x[:, 2:], y[:, 2:])
        check(moved == (name in ("intake", "release")), "Unexpected source path for " + name)
    left, right = (np.asarray(read(folder, "shutter.json")) for folder in (original, second))
    check(left.shape == right.shape == (288, 11) and np.array_equal(left[:, :4], right[:, :4]),
          "Changed shutter or hand clearance")
    check(not np.array_equal(left[:, 9:], right[:, 9:]), "Missing change of gaze")
    print("PASS", len(steps), "steps,", sum(map(len, a.values())), "sound keys and moving breath")


def lead_motion(folder, poses):
    """Check the arm against its fitted span and the moving centre of the sheet."""
    reach = np.asarray(json.loads((folder/"reach.json").read_text()))
    check(reach.shape == (288,9) and np.isfinite(reach).all()
          and np.array_equal(reach[:,:3],poses[:,:3]), "Incomplete reach samples")
    span = reach[:,4]
    check(np.all(span > 0) and np.all(reach[:,3] < span), "Overextended elbow")
    window = (reach[:,0] >= 45) & (reach[:,0] <= 47)
    check(np.all(reach[window,3] > 0.97*span[window]) and np.all(reach[window,5] > 0.58)
          and np.all(reach[window,8] > np.cos(np.deg2rad(8))), "Arm did not lead the centre of the scarf")
    near = reach[poses[:,3].argmin()]
    check(43 <= near[0] <= 47 and max(near[6:8]) < 0.25,
          "Closest pass was outside the middle of the scarf")


def hem_motion(folder, lead=False):
    """Verify the close-up before allowing a different cuff path in the edit."""
    rows = json.loads((folder/"steps.json").read_text())
    check(len(rows) == 1200 and all(len(r) == 9 for r in rows), "Expected finger and wrist tracks")
    times = np.asarray([r[0] for r in rows])
    wrist = np.asarray([r[6] for r in rows])
    grip = np.asarray([r[7] for r in rows])
    sheet = json.loads((folder/"events.json").read_text())
    cuff, cinch = (np.asarray(sheet["controls"][k]) for k in ("cuff","cinch"))
    check(cuff.shape == cinch.shape == (1200,4) and wrist.shape == (1200,3) and
          np.array_equal(times, np.arange(0,192000,160)) and not sheet["impacts"] and
          np.array_equal(times, cuff[:,0]) and np.array_equal(times, cinch[:,0]),
          "Missing reach samples or impact on a miss")
    check(np.allclose(cuff[1:,1], 600*np.linalg.norm(np.diff(wrist,axis=0),axis=1), atol=1e-5)
          and np.allclose(cinch[:,1], 600*np.maximum(0,np.diff(grip,prepend=0)), atol=1e-5)
          and np.allclose(cinch[:,2:], cuff[:,2:], atol=1e-6), "Sleeve sound left the hand")
    poses = np.asarray(json.loads((folder/"shutter.json").read_text()))
    check(poses.shape == (288,11) and np.isfinite(poses).all() and np.all(poses[:,9:] < 32)
          and np.array_equal(poses[:,:3], [(i,j,2000*i+159*(j-1)) for i in range(96) for j in range(3)])
          and np.all(poses[:,3:9] > [0.052,0.05,0.2,0.1,0.5,0]), "Unsafe reach")
    if lead:
        lead_motion(folder, poses)
    closest = poses[poses[:,3].argmin()]
    check(grip[0] == grip[-1] == grip.min() == 0 and grip.max() == 1,
          "Expected a complete open, close and release")
    onset = times[grip > 0].min()
    closed = times[grip == 1].min()
    check(closest[3] < 0.1 and abs(onset-closest[2]) < 2*2000
          and 0 < closed-closest[2] < 10*2000, "Closure mistimed against the passing scarf")
    if lead:
        # Allow the shoulder to come back after the hand opens again.
        return (35*2000+1120, 59*2000)
    # chaseHem starts at 0.74 s and ends at 1.136 s on the half-speed clock.
    # Include the next velocity sample. The mixer checks both cut boundaries.
    return (2*35520, 2*54560+160)


def verify(folder, glance=False, hem=False, lead=False):
    if hem or lead:
        hem_motion(folder, lead)
    stills = (0, 12, 20, 24, 29, 33, 36, 37, 42, 49, 59, 65, 71, 82, 95)
    report, cues, pcm = audit_media(folder, folder/"replay", "silk", 96, stills,
                                    (95, 0, 59, 36, 72), "mix.json", 0)
    for name in ["events.json", "steps.json", "shutter.json"] + (["reach.json"] if lead else []):
        check((folder/name).read_bytes() == (folder/"replay"/name).read_bytes(), name)
    b = np.asarray(json.loads((folder/"shutter.json").read_text()))
    expected = [(i,j,2000*i+159*(j-1)) for i in range(96) for j in range(3)]
    check(b.shape == (288, 11) and np.isfinite(b).all() and
          np.array_equal(b[:,:3], expected), "Shutter coverage")
    check(np.all(b[:,3:9] > [0.052, 0.05, 0.2, 0.1, 0.5, 0]), "Cloth, actor or camera collision")
    nearest = b[b[:,3].argmin()]
    check(nearest[3] < 0.1 and 32 <= nearest[0] <= (49 if lead else 41), "Missed reach timing")
    check(np.all(b[:,9:] < 32), "Excessive eye rotation")
    steps = json.loads((folder/"steps.json").read_text())
    a = np.asarray([row[:6] for row in steps])
    wrist = np.asarray([row[6] for row in steps])
    ticks = np.arange(0, 192000, 160)
    check(a.shape == (1200,6) and np.array_equal(a[:,0], ticks)
          and np.isfinite(a).all() and a[:,3].max() < 0.12 and a[:,4].max() < 0.0001,
          "Solver coverage, strain or penetration")
    controls = {k:np.asarray(v) for k,v in cues["controls"].items()}
    expected_controls = {"gust","pull","lift0","lift1","turn0","turn1","snap0","snap1",
                            "rail","intake","release","cuff"}
    if glance:
        expected_controls.add("cinch")
        action = np.asarray([row[7:] for row in steps])
        check(action.shape == (1200,2) and np.isfinite(action).all() and
              np.max(np.abs(action[:,1])) < 1e-6, "Wrist moved between angles")
        effort = action[:,0]
        drive = np.maximum(0, np.diff(effort, prepend=0))*600
        earliest, latest = (1.7, 1.8) if hem else ((1.98, 2.06) if lead else (2, 2.4))
        check(effort[0] == effort[-1] == 0 and effort.min() == 0 and effort.max() == 1
              and earliest < np.argmax(drive)/300 < latest
              and np.allclose(controls["cinch"][:,1], drive, atol=1e-5)
              and np.allclose(controls["cinch"][:,2:], controls["cuff"][:,2:], atol=1e-6),
              "Cuff tightening must follow the closing fingers at the wrist")
        voice, rate = sf.read(folder/"sigh.wav")
        voiced = np.flatnonzero(voice)
        flow = controls["release"]
        outward = flow[flow[:,1] > 0, 0]
        check((folder/"sigh.wav").read_bytes() == (folder/"replay"/"sigh.wav").read_bytes()
              and rate == 48000 and voice.shape == (192000,) and np.isfinite(voice).all()
              and 0.05 < np.abs(voice).max() < 0.95 and voiced.size > 5000
              and outward[0]-160 <= voiced[0] < voiced[-1] <= outward[-1]+480,
              "Voice drift or emission outside the breath")
        report.update(wrist_error_m=float(action[:,1].max()), cinch_peak_s=float(drive.argmax()/300),
                      sigh_peak_s=float(np.argmax(np.abs(voice))/rate))
    check(set(controls) == expected_controls, "Missing texture")
    for k, v in controls.items():
        check(np.array_equal(v[:,0],ticks) and np.isfinite(v).all() and
              np.ptp(v[:,1]) > 0.01 and np.all(v[:,1] >= 0), k)
    check(np.array_equal(controls["rail"][:,1],a[:,2]) and
          np.all(a[a[:,1] == 0,2] == 0) and np.array_equal(controls["pull"][:,1],a[:,3]),
          "Cloth cue timing")
    flow = np.diff(a[:,5])*600
    speed = np.linalg.norm(np.diff(wrist, axis=0),axis=1)*600
    for name, drive in [("intake",np.maximum(0,flow)), ("release",np.maximum(0,-flow)), ("cuff",speed)]:
        check(np.allclose(controls[name][1:,1], drive, atol=1e-5), name+" drive")
    master, _ = sf.read(folder/"silk.wav")
    channels = [float(np.corrcoef(x,y)[0,1]) for x,y in zip(master.T, pcm.T)]
    check(min(channels)>0.99 and np.std(pcm[:,0]-pcm[:,1])>0.001, "Stereo encoding")
    tiles = []
    for f in (33,42,71,95):
        for path,label in [(folder/"still","Held pose"), (folder,"Reaction")]:
            tiles.append((f"{label}    /    {f}", path/f"{f:04}.ppm"))
        with Image.open(tiles[-2][1]) as held, Image.open(tiles[-1][1]) as active:
            check(np.abs(np.asarray(held).astype(float)-np.asarray(active)).mean()>1, "Missing acting")
    build_contact_sheet(tiles, folder/"comparison.png", 2, 512)
    build_contact_sheet([(f"Frame {f}   /   {f/24:.3f} s",folder/f"view-{f:04}.png")
                         for f in (0,33,37,49,65,95)], folder/"sequence.png",2,536)
    report.update(closest_hand_frame=int(nearest[0]), min_hand_to_sheet_m=nearest[3],
                  min_hand_to_coat_m=b[:,4].min(), min_set_to_camera_m=b[:,5].min(),
                  min_set_to_cloth_m=b[:,6].min(), min_actor_to_camera_m=b[:,7].min(),
                  min_actor_to_cloth_m=b[:,8].min(), max_eye_angles_deg=b[:,9:].max(axis=0).tolist(),
                  shutter_samples=len(b), channel_correlations=channels,
                  peaks_s={k:float(controls[k][:,1].argmax()/300) for k in ("intake","cuff","release")})
    (folder/"verification.json").write_text(json.dumps(report,indent=2)+"\n")
    print("PASS", len(b), "shutter samples, closest hand gap", nearest[3], "m")


if __name__ == "__main__":
    if sys.argv[1:2] == ["--compare"] and len(sys.argv) == 4:
        compare_takes(Path(sys.argv[2]), Path(sys.argv[3]))
    elif len(sys.argv) == 2 or sys.argv[2:] in (["--glance"], ["--second-look"], ["--hem"], ["--lead"]):
        verify(Path(sys.argv[1]), len(sys.argv) == 3, sys.argv[2:] == ["--hem"], sys.argv[2:] == ["--lead"])
    else:
        raise SystemExit("Expected folder [--glance|--second-look|--hem|--lead] or --compare original second")
