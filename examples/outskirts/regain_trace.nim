## Measure actual heel and toe contact, including the rolling stance phase.
import std/strutils
import sculpt/recovery
import ./passage, ./principals, ./regain
from ./ensemble import builds

proc trace(who:Player) =
  let (take,path)=resumeStudy(who)
  func intent(t:Tick):WalkBeat=path.continuedBeat(t)
  let rig=driveSkeleton(styles[who],builds[who],intent,stopTick,take.recoveryMotors)
  for k in 0..durationFrames*20:
    let t=Tick(k*100)
    let m=rig.motorFrame(t)
    let w=rig.drivenBeat(t)
    var row= @[$who,$int64(t),$int64(path.departureTick)]
    for x in w.gait.pelvis:row.add $x
    for i,leg in w.gait.legs:
      row.add $m.normal[i]
      row.add $(int(leg.heelDown)+2*int(leg.toeDown))
      for z in [-heelReach,toeReach]:
        let point=apply(leg.footMount(i==1),localPoint(0,-ankleHeight,z)).rawVec3
        for x in point:row.add $x
    echo row.join(",")

echo "actor,tick,departure,pelvis_x,pelvis_y,pelvis_z,right_N,right_mask,rhx,rhy,rhz,rtx,rty,rtz,left_N,left_mask,lhx,lhy,lhz,ltx,lty,ltz"
for who in Player:trace(who)
