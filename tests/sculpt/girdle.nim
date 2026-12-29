import std/math
import sculpt/recovery
import ../../examples/outskirts/[arm_pass,principals,passage,regain]
from ../../examples/outskirts/ensemble import builds

static:
  doAssert walkingIntent(loose)==walkingIntent(gait(loose),shoulderFollow=1.0)
  doAssert not compiles(block:
    const bad=walkingIntent(loose,shoulderFollow=1.1))
  doAssert not compiles(block:
    const bad=ShoulderPose().coupleShoulder(-0.5))

func distances(m:ShoulderLandmarks):array[4,float32] =
  [length(m.socket-m.root),length(m.blade-m.tip),length(m.tip-m.border),length(m.border-m.blade)]

for who in Player:
  let style=styles[who]
  let build=builds[who]
  let base=Stance().shoulderLandmarks(build,style.grade)
  let rest=ShoulderPose().coupleShoulder(1)
  var p=Stance(shoulders:[rest,rest])
  doAssert length(p.shoulderLandmarks(build,style.grade).blade-base.blade)<1e-6
  let other=p.shoulderLandmarks(build,style.grade,true)
  p.shoulders[0]=rest.followShoulder(vec3(0.06,0.09,0.17))
  doAssert p.shoulderLandmarks(build,style.grade,true)==other
  let full=p.shoulderLandmarks(build,style.grade)
  doAssert full.blade[0]<base.blade[0] and full.tip[0]<base.tip[0]
  p.turn=0.31
  p.bank= -0.04
  p.arms[0].swing=0.6
  let marks=p.shoulderLandmarks(build,style.grade)
  for j,d in base.distances:doAssert abs(marks.distances[j]-d)<1e-6
  doAssert length(marks.socket-p.armJoints(build,style.grade,false)[0])<1e-6

proc inspect() =
  let who=edrinVale
  let style=styles[who]
  let build=builds[who]
  let take=armPass(who)
  func target(t:Tick):WalkBeat=take.recoveryBeat(style,t)
  let rig=driveSkeleton(style,build,target,stopTick,take.recoveryMotors)
  func torso(t:Tick):TorsoPose =
    TorsoPose(collar:identity[Local,Local](),stance:rig.drivenBeat(t).stance)
  let body=bakeBody(build,style.grade,torso,Tick(144000),muscles=rig.trunkDrive)
  let initial=Stance().shoulderLandmarks(build,style.grade)
  var low=Inf.float32
  var high= -Inf.float32
  for k in 1440..2880:
    let t=Tick(k*50)
    let p=torso(t).stance
    let m=p.shoulderLandmarks(build,style.grade)
    for i,d in initial.distances:doAssert abs(m.distances[i]-d)<1e-6
    let local=Stance(shoulders:p.shoulders,arms:p.arms).shoulderLandmarks(build,style.grade)
    low=min(low,local.tip[0])
    high=max(high,local.tip[0])
    if k mod 8==0:
      let b=body.bodySample(t).skeleton
      doAssert length(m.blade-b.blades[0])<1e-6 and length(m.tip-b.bladeTips[0])<1e-6
      doAssert length(b.clavicles[0]-(m.root*0.38+m.socket*0.62))<1e-6
      doAssert take.balanceAt(t).normal==rig.motorFrame(t).normal
  doAssert high-low>0.012
  let a=torso(Tick(90250))
  discard torso(Tick(120000))
  doAssert a.stance==torso(Tick(90250)).stance
  echo "PASS rigid clavicle and blade, one-sided lift, tissue anchors, replay. Tip sweep ",(high-low)*1000," mm"
inspect()
