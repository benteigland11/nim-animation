## Measure the fitted socket line after the muscle solve, in actor metres and degrees.
import std/[strutils,math,os]
import sculpt/recovery
import ./crossing, ./regain, ./principals, ./passage, ./weight_shift
from ./ensemble import builds

proc record(disturbed,control:bool) =
  let take=crossing(disturbed,if control:spanOnly else:crossHall)
  let style=styles[edrinVale]
  let build=builds[edrinVale]
  func intent(t:Tick):WalkBeat=take.recoveryBeat(style,t)
  let rig=driveSkeleton(style,build,intent,stopTick,take.recoveryMotors)
  echo "frame,step,span,loadLeft,pelvisYaw,pelvisRoll,chestYaw,chestRoll,chestLean,armR,armL,elbowR,elbowL,shoulderR,shoulderL,wristR,wristL,handX,hipY,kneeR,kneeL,comX,comZ,neckX,neckZ,phase,shoulderRoll,shoulderYaw,refRoll,refYaw,refHipRoll,refHipYaw,loadN"
  for k in 0..durationFrames*20:
    let t=Tick(k*100)
    let f=take.balanceAt(t)
    let w=rig.drivenBeat(t)
    let m=rig.motorFrame(t)
    let p=w.stance
    let a=p.armJoints(build,style.grade,false)
    let b=p.armJoints(build,style.grade,true)
    var row= @[$(k/20),$f.steps,$(f.soles[1][2]-f.soles[0][2]),$(m.normal[1]/(m.normal[0]+m.normal[1]))]
    for x in [p.pelvicTurn,p.pelvicBank,p.turn,p.bank,p.incline,p.arms[0].swing,p.arms[1].swing,p.arms[0].flexion+0.24,p.arms[1].flexion+0.24]:row.add $radToDeg(x)
    for v in [a[0][2],b[0][2],a[2][2],b[2][2],b[2][0],w.gait.pelvis[1]]:row.add $v
    for id in [kneeR,kneeL]:row.add $radToDeg(m.axes[id].angle)
    for v in f.state.position:row.add $v
    row.add $w.lift[0]
    row.add $w.lift[2]
    let axis=b[0]-a[0]
    let study=stridePosture(f.stridePhase)
    row.add $f.stridePhase
    for angle in [arctan2(axis[1],axis[0]),arctan2(-axis[2],axis[0]),
                  study.shoulderRoll,study.shoulderYaw,study.pelvisRoll,study.pelvisYaw]:
      row.add $radToDeg(angle)
    row.add $(m.normal[0]+m.normal[1])
    echo row.join(",")

when isMainModule:
  if paramCount()!=2 or paramStr(1) notin ["steady","push"] or paramStr(2) notin ["before","after"]:
    quit "weight_trace steady|push before|after"
  record(paramStr(1)=="push",paramStr(2)=="before")
