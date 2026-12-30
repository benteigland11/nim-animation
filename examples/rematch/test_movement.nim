## A machine with no contact, grip, stroke or panel data.
import std/[json, sequtils, math]
import ./movement

const rate = 48000
var pose = newJObject()
for name in ["waist", "neck", "shoulder.L", "shoulder.R", "elbow.L", "elbow.R",
             "wrist.L", "wrist.R", "hip.L", "hip.R", "knee.L", "knee.R", "ankle.L", "ankle.R"]:
  pose[name] = %newSeq[float64](120)
let cue = %*{
  "fps": 24, "frames": 24, "source_s": toSeq(0..<24).mapIt(it/24),
  "bodies": {"solo": {"d": newSeqWith(24, 9.0), "pan": newSeqWith(24, 0.3),
                       "speed": newSeq[float64](24)}},
  "joints": {"rate": 120.0, "first": 0.0, "rows": {"solo": pose}}}

proc energy(spec: MotionProfile): float64 =
  let x = movement(cue, "solo", "examples/underdog/foley", spec, rate)
  doAssert x.left.len == rate and x.right.len == rate
  for i in 0..<rate:
    let power = x.left[i]^2 + x.right[i]^2
    if i < rate div 5: doAssert power==0
    result += power

for spec in [winch, turbine]:
  doAssert energy(spec)==0
  for joint in ["waist", "shoulder.L", "wrist.R", "knee.R"]:
    let row = cue["joints"]["rows"]["solo"][joint]
    for k in 36..74: row.elems[k] = %4.0
    doAssert energy(spec)>0.01, joint
    for k in 36..74: row.elems[k] = %0.0
  let speed = cue["bodies"]["solo"]["speed"]
  for k in 7..16: speed.elems[k] = %18.0
  doAssert energy(spec)>0.01
  for k in 7..16: speed.elems[k] = %0.0
echo "Stationary silence, isolated joint motion and free flight passed for both profiles"
