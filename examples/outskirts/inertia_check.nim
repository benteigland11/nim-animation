## Compare the same shove on the solver clock, independently of shutter timing.
import std/[strutils,math]
import sculpt/[inertia,recovery]
import ./principals, ./passage, ./steady
from ./ensemble import builds

const style=styles[edrinVale]
const build=builds[edrinVale]
proc measure() =
  let original=balanceStudy(edrinVale)
  let off=balanceStudy(edrinVale,articulated=true,feedback=false)
  let live=recoverArticulated(impulse,Tick(frames*2000),style,build,plan=actorMass)
  let intent:MotionIntent=func(t:Tick):WalkBeat=live.recoveryBeat(style,t)
  let rig=driveSkeleton(style,build,intent,Tick(frames*2000),live.recoveryMotors)
  var previous:BodyCloud
  var labels="tick,force_N,original_mm,off_mm,on_mm,com_z,com_y,vz,pressure_z,pivot_z,angular_x,angular_y,angular_z"
  for region in MassRegion:labels.add "," & $region & "_x"
  echo labels
  for n in 0..frames*20:
    let t=Tick(n*100)
    let f=live.balanceAt(t)
    let pose=rig.drivenBeat(t)
    let cloud=pose.massCloud(style,build,73)
    if n==0:previous=cloud
    let parts=regionalMomentum(previous,cloud,1/480)
    var row= @[$int64(t),$f.force[1]]
    for trial in [original,off,live]:
      let mark=trial.balanceAt(t).soles[1]
      row.add $(1000*hypot(mark[0].float64-0.095'f32.float64,mark[2].float64))
    for x in [f.state.position[1],f.momentum.centre[1],f.state.velocity[1],f.pressure[1],f.pivot[1]]:
      row.add $x
    for x in f.momentum.angular:row.add $x
    for h in parts:row.add $h[0]
    echo row.join(",")
    previous=cloud
measure()
