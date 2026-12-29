"""Exercise a pinned baker and optionally compare a candidate without changing the pin."""
import argparse
import json
from math import dist, isfinite
from pathlib import Path
from statistics import median
import subprocess
from tempfile import TemporaryDirectory

PIN = Path(__file__).with_name("revision").read_text().strip()


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def bake(binary, plan, folder, name):
    source = folder / "in.json"
    dest = folder / (name + ".json")
    source.write_text(json.dumps(plan))
    line = subprocess.check_output([binary.resolve(), source, dest], text=True)
    return dest, float(line.split("simulation CPU ms ")[-1])


def verify(binary, plan, folder):
    outputs = [bake(binary, plan, folder, f"run{i}") for i in range(3)]
    path = outputs[0][0]
    for other, _ in outputs[1:]:
        require(other.read_bytes() == path.read_bytes(), "repeat bakes differ")
    take = json.loads(path.read_text())
    require(take["plan"] == plan and take["version"] == 1, "recipe or format mismatch")
    names = [p["name"] for p in plan["parts"]]
    n = len(names)
    poses = take["rows"]
    require(len(poses) == n*(plan["steps"]+1), "missing poses")
    for row in poses:
        require(len(row) == 7 and all(map(isfinite, row))
                and abs(sum(v*v for v in row[3:])-1) < .001, "invalid pose")
    chain = ["starter"] + [f"key{i}" for i in range(11)] + ["striker", "gong"]
    pairs = [frozenset((a,b)) for a,b in zip(chain, chain[1:])]
    times = {}
    for h in take["hits"]:
        key = frozenset((names[h["first"]], names[h["second"]]))
        if key in pairs:
            times.setdefault(key, h["step"])
    require(all(pair in times for pair in pairs), "chain did not complete")
    steps = [times[p] for p in pairs]
    require(all(a < b for a,b in zip(steps, steps[1:])), "chain fired out of order")
    for key in chain[1:-2]:
        require(poses[-n+names.index(key)][1] < .04, f"{key} stayed up")
    require(max(row[0] for row in poses[names.index("gong")::n]) > .92, "no swing")
    quiet = dict(plan, parts=[p for p in plan["parts"] if p["name"] != "starter"])
    silent = json.loads(bake(binary, quiet, folder, "control")[0].read_text())
    require(not silent["hits"], "control produced impacts")
    drift = max(dist(row[:3], silent["rows"][i % (n-1)][:3])
                for i,row in enumerate(silent["rows"]))
    require(drift < .001, "control moved by more than a millimetre")
    ms = median(ms for _,ms in outputs)
    print(f"{take['revision'][:10]}  median {ms:.1f} ms  control drift {drift*1000:.3f} mm"
          f"  first gong {steps[-1]*plan['stepTicks']/48000:.5f} s  3 identical bakes")
    return take, steps, ms


def compare(base, new):
    a, ta, ma = base
    b, tb, mb = new
    pos = max(dist(x[:3],y[:3]) for x,y in zip(a["rows"],b["rows"]))
    rot = max(min(dist(x[3:],y[3:]),dist(x[3:],[-v for v in y[3:]]))
              for x,y in zip(a["rows"],b["rows"]))
    shift = max(abs(x-y) for x,y in zip(ta,tb))
    print(f"Max drift {pos*1000:.3f} mm, quaternion distance {rot:.6g}, "
          f"first contacts shifted up to {shift} steps, CPU ratio {mb/ma:.2f}")
    require(pos < .001 and rot < .01 and shift <= 1 and a["hits"] == b["hits"],
            "motion or impacts changed, inspect the candidate before promotion")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("plan", type=Path)
    parser.add_argument("baker", type=Path)
    parser.add_argument("--candidate", type=Path)
    args = parser.parse_args()
    plan = json.loads(args.plan.read_text())
    with TemporaryDirectory() as tmp:
        base = verify(args.baker, plan, Path(tmp))
        require(base[0]["revision"] == PIN, "baseline must match physics/revision")
        if args.candidate:
            compare(base, verify(args.candidate, plan, Path(tmp)))


if __name__ == "__main__":
    main()
