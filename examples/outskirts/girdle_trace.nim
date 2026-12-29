## The fitted shoulder line in actor space and both blades in rib space.
import std/[math,os,strutils]
import sculpt/recovery
import ./arm_pass, ./principals, ./passage, ./regain
from ./ensemble import builds

proc trace(old:bool) =
  let who=edrinVale
  let style=styles[who]
  let build=builds[who]
  let take=armPass(who,if old:walkingIntent(loose,shoulderFollow=0.0) else:walkingIntent(loose))
  func target(t:Tick):WalkBeat=take.recoveryBeat(style,t)
  let rig=driveSkeleton(style,build,target,stopTick,take.recoveryMotors)
  echo "frame,side,phase,roll,yaw,ref_roll,ref_yaw,clavicle_mm,advance_mm,lift_mm,blade_x,blade_y,blade_z,tip_x,tip_y,tip_z,border_x,border_y,border_z,upper,elbow"
  for k in 0..durationFrames*20:
    let t=Tick(k*100)
    let f=take.balanceAt(t)
    doAssert f.phase!=lost and f.normal==rig.motorFrame(t).normal
    let p=rig.drivenBeat(t).stance
    let line=p.armJoints(build,style.grade,true)[0]-p.armJoints(build,style.grade,false)[0]
    let reference=stridePosture(f.stridePhase)
    # Remove whole-body rotation before reading blade motion.
    let ribs=Stance(shoulders:p.shoulders,arms:p.arms)
    for i in 0..1:
      let m=ribs.shoulderLandmarks(build,style.grade,i==1)
      let vector=m.socket-m.root
      var row= @[$(k/20),$i,$f.stridePhase]
      for angle in [arctan2(line[1],line[0]),arctan2(-line[2],line[0]),
                    reference.shoulderRoll,reference.shoulderYaw]:
        row.add $radToDeg(angle)
      for value in [length(vector),vector[2],vector[1]]:row.add $(1000*value)
      for point in [m.blade,m.tip,m.border]:
        for x in point:row.add $(1000*x)
      row.add $radToDeg(p.arms[i].swing)
      row.add $radToDeg(p.arms[i].flexion+p.arms[i].bend+0.24)
      echo row.join(",")

when isMainModule:
  if paramCount()!=1 or paramStr(1) notin ["before","after"]:quit "girdle_trace before|after"
  trace(paramStr(1)=="before")
