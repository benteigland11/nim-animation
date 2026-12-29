import std/math
import sculpt/skeletaldynamics
import ../../examples/outskirts/[principals,passage,motor_study]
from ../../examples/outskirts/ensemble import builds

static:
  doAssert not compiles(block:
    const bad=forcePulse(Tick(5),Tick(3),Tick(8),Tick(9),vec3(0,1,0)))
  doAssert not compiles(block:
    let bad=forceScore Tick(0):
      unknown Tick(0),Tick(1),Tick(2),Tick(3),vec3(0,1,0))
  let combined=forceScore Tick(5):
    leftHand Tick(1),Tick(4),Tick(5),Tick(8),vec3(0,2,0)
    rightHand Tick(2),Tick(4),Tick(6),Tick(8),vec3(1,0,0)
    leftHand Tick(2),Tick(4),Tick(6),Tick(8),vec3(0,-1,0)
  doAssert combined==[vec3(1,0,0),vec3(0,1,0)]
  var manual:MotorScore
  for id,m in manual.mpairs:
    let j=axisJoint[id.ord]
    let data=case j
      of lumbarFlex:[52,235,18]
      of lateralBend:[48,172,19]
      of spinalTwist:[42,112,21]
      of shoulderFlex:[36,74,19]
      of elbowFlex:[30,44,22]
      of hipFlex:[53,315,24]
      of kneeFlex:[46,350,24]
      else:[0,0,0]
    m=motorSpec(humanFrame.limits[j],data[0].float64,data[1].float64,data[2].float64)
  doAssert manual.checkedScore==castMotors
  doAssert not compiles(block:
    const bad=motorScore humanFrame:
      axial elbowFlex, 30, 45, 20)
  doAssert not compiles(block:
    const bad=motorScore humanFrame:
      axial lumbarFlex, 30, 45, 20
      axial lumbarFlex, 25, 48, 19)
  doAssert not compiles(block:
    const bad=motorScore humanFrame:
      axial lumbarFlex, 30, 45, 20)
  doAssert not compiles(block:
    const bad=motorSpec(humanFrame.limits[hipFlex],0,60,20))

block:
  let m=castMotors[elbowL]
  let initial=m.recruit(PullPair(),m.centre,12,1/480.0,effort())
  var a,b,stiff,full:PullPair
  for n in 0..119:
    a=m.recruit(a,m.centre,12,1/480.0,effort())
    b=m.recruit(b,m.centre,-12,1/480.0,effort())
    stiff=m.recruit(stiff,m.centre,12,1/480.0,effort(brace=0.32))
    full=m.recruit(full,m.centre,4000,1/480.0,effort())
  doAssert a.moment>initial.moment and abs(a.moment-12)<0.01
  doAssert abs(a.moment+b.moment)<1e-6 and full.moment<=m.capacity
  doAssert stiff.extendN>a.extendN and abs(stiff.moment-a.moment)<0.01
  var axis=JointMotion(angle:1)
  axis.integrateJoint(m,1e7,0.002)
  doAssert axis.angle==m.limit.high and axis.speed==0
  axis.integrateJoint(m,-1e7,0.002)
  doAssert axis.angle==m.limit.low and axis.speed==0
  echo "PASS antagonists ",a.moment," Nm, co-contraction ",a.extendN," -> ",stiff.extendN," N"

const last=Tick(192000)
proc bake(cfg:DriveSettings,ticks=100):SkeletalTake =
  driveSkeleton(styles[edrinVale],builds[edrinVale],reaching,last,cfg,ticks=ticks)
let test=bake(driveSettings(resistance=handLoad))
let free=bake(driveSettings())
let passive=bake(driveSettings(armDrive=0))
let refined=bake(driveSettings(resistance=handLoad),50)
let fine=bake(driveSettings(resistance=handLoad),25)
let replay=bake(driveSettings(resistance=handLoad))
var error,halfError,peak,extension,transfer:float64
for k in 0..1920:
  let t=Tick(k*100)
  let f=test.motorFrame(t)
  let r=free.motorFrame(t)
  doAssert f==replay.motorFrame(t)
  if k<=720:doAssert r==f
  doAssert min(f.normal[0],f.normal[1])>=0 and f.normal[0]+f.normal[1]>0
  for id in AxisId:
    let q=f.axes[id]
    doAssert q.angle>=castMotors[id].limit.low and q.angle<=castMotors[id].limit.high
    doAssert min(q.pulls.flexN,q.pulls.extendN)>=0
  let slip=r.axes[shoulderL].angle-f.axes[shoulderL].angle
  peak=max(peak,abs(slip))
  extension=max(extension,r.axes[elbowL].angle-f.axes[elbowL].angle)
  transfer=max(transfer,f.normal[1]-r.normal[1])
  let h=refined.motorFrame(t).axes[shoulderL].angle
  let y=fine.motorFrame(t).axes[shoulderL].angle
  error=max(error,abs(h-f.axes[shoulderL].angle))
  halfError=max(halfError,abs(h-y))
  if k mod 20==0:
    let w=test.drivenBeat(t)
    for i,leg in w.gait.legs:
      doAssert leg.ankle==reaching(t).gait.legs[i].ankle
      doAssert abs(length(leg.hip-leg.knee)-styles[edrinVale].thigh)<2e-6
echo "Loaded shoulder deflection ",peak," rad, elbow extension ",extension," rad, left reaction change ",transfer," N, errors ",error," / ",halfError
doAssert extension>0.15 and peak>0.01 and transfer>5 and error<0.02 and halfError<error
doAssert abs(test.motorFrame(last).axes[shoulderL].angle-free.motorFrame(last).axes[shoulderL].angle)<0.002
doAssert passive.motorFrame(Tick(96000)).axes[shoulderL].angle<0.2
doAssert free.motorFrame(Tick(96000)).axes[shoulderL].angle>0.9
let early=test.motorFrame(Tick(95200))
let late=test.motorFrame(Tick(95300))
let between=test.motorFrame(Tick(95250))
doAssert abs(between.height-(early.height+late.height)*0.5)<1e-10
doAssert between==test.motorFrame(Tick(95250))
block:
  func bilateral(t:Tick):WalkBeat =
    let pose=reaching(t).stance.arms[1]
    styles[edrinVale].plantedBeat([vec3(-0.13,0,0),vec3(0.13,0,0)],Stance(arms:[pose,pose]),drop=0.02)
  func other(t:Tick):HandForces=result[0]=handLoad(t)[1]
  let left=driveSkeleton(styles[edrinVale],builds[edrinVale],bilateral,last,driveSettings(resistance=handLoad))
  let right=driveSkeleton(styles[edrinVale],builds[edrinVale],bilateral,last,driveSettings(resistance=other))
  for k in 0..96:
    let l=left.motorFrame(Tick(k*2000))
    let r=right.motorFrame(Tick(k*2000))
    doAssert abs(l.normal[0]-r.normal[1])<1e-4
    doAssert abs(l.axes[bankAxis].angle+r.axes[bankAxis].angle)<1e-5
    doAssert l.axes[shoulderL]==r.axes[shoulderR]
  echo "PASS mirrored arm and stance"
block:
  var lost=false
  try:discard bake(driveSettings(legs=effort(strength=0)))
  except ValueError as e:lost=e.msg=="Insufficient leg support for standing rig"
  doAssert lost
  echo "PASS no leg effort loses support"

proc checkPivots(who:Player) =
  let style=styles[who].withGait(manners[who])
  func path(t:Tick):WalkBeat=style.steps(t)
  let take=driveSkeleton(style,builds[who],path,last)
  var drift:float32
  var samples:int
  for k in 0..<1920:
    let t=Tick(k*100)
    let goal=path(t)
    let beat=take.drivenBeat(t)
    let f=take.motorFrame(t)
    doAssert f.normal[0]+f.normal[1]>0 and not f.reachStop
    for i,leg in beat.gait.legs:
      let original=goal.gait.legs[i]
      doAssert original.ankle==leg.ankle and original.pitch==leg.pitch
      doAssert abs(length(leg.hip-leg.knee)-style.thigh)<2e-6
      doAssert abs(length(leg.knee-leg.ankle)-style.shin)<2e-6
      for j,z in [-heelReach,toeReach]:
        let point=apply(leg.footMount(i==1),localPoint(0,-ankleHeight,z))
        if (j==0 and leg.heelDown) or (j==1 and leg.toeDown):
          drift=max(drift,abs(point.y))
          inc samples
        else:doAssert point.y >= -2e-6
  doAssert drift<2e-6 and samples>1000
  echo "PASS ",who," ",samples," heel/toe contacts, floor error ",drift," m"

for who in Player:checkPivots(who)

let rig=studyRig(loadedReach)
let control=studyRig(freeReach)
let t=Tick(98000)
let moving=rig.sampleDrape(t)
let reference=control.sampleDrape(t)
let delta=control.actor.bodySample(t).skeleton.arm[1][2]-rig.actor.bodySample(t).skeleton.arm[1][2]
doAssert delta[1]>0.025 and reference.garment!=moving.garment
doAssert reference.sleevePoints[1]!=moving.sleevePoints[1]
doAssert rig.actor.bodyLayer(t)!=control.actor.bodyLayer(t)
discard rig.sampleDrape(Tick(2375))
doAssert rig.sampleDrape(t).sleevePoints==moving.sleevePoints
echo "PASS same reach, wrist drop ",delta[1]*1000," mm, skin, garment and sleeve replay"
