## A tip pushes through the centre of a large triangle, far from its vertices.
import std/options
import sculpt/dynamics

func track(t:Tick):Point[Local]=
  let s=int64(t).float32/48000
  localPoint(0.67+0.4*s,0.32,-0.066+0.35*s)
func panel(u,v:float32):Point[Local]=localPoint(u,v,0)
proc experiment(faces:bool,friction=0'f32):Simulation =
  var model:System
  let sheet=model.cloth(1,1,panel)
  model.pin(sheet.node(0,1))
  if faces:model.faceSphere(track,metres(0.05),friction)
  else:model.sphereCollider(track,metres(0.05),friction)
  model.simulate(settings(100,10,localOffset(0,0,0),0,0,10,32))

let missed=experiment(false).sample(Tick(12000))
for p in missed.positions:doAssert p.z==0
let sim=experiment(true)
var worst:float32
var touched=false
for i in 1..240:
  let frame=sim.sample(Tick(i*50))
  let diag=sim.diagnose(frame)
  doAssert diag.maxPinError==0
  worst=max(worst,diag.maxPenetration)
  for h in sim.faceHits(frame):
    touched=true
    doAssert h.obstacle==0 and h.triangle==0
    doAssert abs(length(h.point-track(frame.time))-0.05)<0.00011
doAssert touched and worst<1e-5
let final=sim.sample(Tick(12000))
doAssert final.positions[1].z>0.04
let drag=experiment(true,0.8).sample(Tick(12000))
doAssert drag.positions!=final.positions
discard sim.sample(Tick(531))
doAssert sim.sample(Tick(12000)).positions==final.positions
template rejects(body:untyped)=
  block:
    var fail=false
    try:body
    except ValueError:fail=true
    doAssert fail
var bad:System
rejects:bad.faceSphere(nil,metres(1))
rejects:bad.faceSphere(track,metres(-1))
rejects:bad.faceSphere(track,metres(1),1.1)
rejects:discard sim.faceHits(final,-1)
echo "PASS face interior, moving friction, pin, replay and midpoint checks. Worst intrusion ",worst," m"

# The outer sphere moves the sheet off the first sphere within one step.
# Looking at only the settled pose loses the earlier strike.
block:
  func tandem(t:Tick):Point[Local]=localPoint(0.67,0.32,-0.066+int64(t).float32*0.0002)
  var model:System
  discard model.cloth(1,1,panel)
  model.faceSphere(tandem,metres(0.05))
  model.faceSphere(tandem,metres(0.06))
  let test=model.simulate(settings(100,10,localOffset(0,0,0),0,0,1,4))
  let before=test.sample(Tick(500))
  doAssert test.firstStrike(Tick(100),1..1).get.hit.obstacle==1
  doAssert test.firstStrike(Tick(100),0..1).get.hit.obstacle==0
  let saved=test.stats
  var steps=0
  var first:seq[FaceHit]
  for f,log in test.faceSteps(Tick(500)):
    doAssert int64(f.time)==steps*100
    if steps==0:doAssert log.len==0
    if steps==1:
      first=log
      doAssert log.len==2 and log[0].obstacle==0 and log[1].obstacle==1
      doAssert abs(log[0].gap+0.004)<1e-6
      doAssert abs(length(log[0].point-tandem(f.time))-0.05)<1e-6
      doAssert log[0].normal[2]>0.999
      for h in test.faceHits(f):doAssert h.obstacle!=0
    if steps==5:doAssert f.positions==before.positions and f.velocities==before.velocities
    inc steps
  doAssert steps==6 and first.len==2
  doAssert test.stats.checkpoints==saved.checkpoints and test.stats.restores==saved.restores
  doAssert test.stats.steps==saved.steps+5
  doAssert test.sample(Tick(500)).positions==before.positions
  doAssert test.stats.steps==saved.steps+5
  for f,log in test.faceSteps(Tick(100)):
    if int64(f.time)==100:
      doAssert log.len==2 and log[0].point==first[0].point and log[0].gap==first[0].gap
  for stop in [-100,99]:
    rejects:
      for _ in test.faceSteps(Tick(stop)):doAssert false
echo "PASS first solver corrections survive separation and repeat independently of camera seeks"


# Rehearse one group without changing the listener or camera playback clock.
block:
  func late(t:Tick):Point[Local] = track(Tick(int64(t)-1300))
  var model:System
  discard model.cloth(1,1,panel)
  model.faceSphere(late,metres(0.05))
  model.faceSphere(track,metres(0.005))
  let rig=model.simulate(settings(100,10,localOffset(0,0,0),0,0,1,4))
  let shot=rig.sample(Tick(4000))
  doAssert rig.firstStrike(Tick(0),0..1).isNone
  let cue=rig.firstStrike(Tick(12000),0..0).get
  doAssert cue.hit.obstacle==0 and cue.hit.gap<0
  let at=int64(cue.tick)
  doAssert rig.firstStrike(Tick(at-100),0..1).isNone
  doAssert rig.firstStrike(cue.tick,0..1).get.hit.point==cue.hit.point
  let work=rig.stats.steps
  doAssert rig.sample(shot.time).positions==shot.positions and rig.stats.steps==work
  rejects:discard rig.firstStrike(Tick(12000),-1..1)
  rejects:discard rig.firstStrike(Tick(12000),1..0)
  rejects:discard rig.firstStrike(Tick(12000),0..2)
  rejects:discard rig.firstStrike(Tick(99),0..0)
echo "PASS firstStrike selects guards, respects the inclusive boundary and preserves the playback cursor"
