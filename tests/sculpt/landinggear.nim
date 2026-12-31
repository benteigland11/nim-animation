import std/[os, tempfiles, math, strutils]
import sculpt/landinggear
import ../../examples/breakwater/[blocking, machine, armor, powerclock]
from ../../examples/breakwater/deployment import ankleLock, throwAt, seats, drives

template rejects(body:untyped) =
  block:
    var rejected=false
    try: body
    except ValueError: rejected=true
    doAssert rejected

# Integrate the wheel rates independently of the analytic stopping curve.
const turnIn=brakeRun(8,Tick(48000),Tick(144000),Tick(12000),0.05,2)
rejects: discard brakeRun(8,Tick(0),Tick(100),Tick(51))
rejects: discard brakeRun(0,Tick(0),Tick(100),Tick(25))
let entry=turnIn.roadAt(Tick(0))
doAssert entry.remaining==16 and entry.speed==8 and entry.pressure==0
doAssert entry.wheelTravel(1)>entry.wheelTravel(-1)
var travelled=0.0
for i in 0..<720:
  let state=turnIn.roadAt(Tick(i*200+100))
  travelled+=state.speed.float64/240
  doAssert state.pressure in 0'f32..1'f32
  if state.remaining<=2:doAssert state.heading==0 and state.rear[0]==0
doAssert abs(travelled-16)<1e-5
doAssert turnIn.roadAt(Tick(144000)).speed==0
doAssert turnIn.roadAt(Tick(150000)).rear==vec3(0,0,0)
doAssert approachRun.roadAt(mechanismTick(Tick(55*2000))).remaining>2.4
doAssert approachRun.roadAt(mechanismTick(Tick(67*2000))).speed>2
doAssert approachRun.roadAt(outrigger.touch).remaining==0

let toe=vec3(0,-1,0.2)
let mark=vec3(1,0,2)
for i in 0..90:
  let mount=moveBy(-1,2,3)*ry(16)*rx(i.float32)
  let delta=mount.plantOffset(toe,mark)
  let landed=(delta.shift*mount*toe.shift).translationPart
  doAssert delta[1]==0 and abs(landed[0]-1)<1e-5 and abs(landed[2]-2)<1e-5
rejects: discard rx(0).plantOffset(toe,vec3(0,NaN,0))

var stops:GroundStop
rejects: discard stops.seatOnGround()
rejects: stops.treadStop("bad",rx(0),0,1)
rejects: stops.soleStop("bad",rx(0),vec3(1,-1,1))
rejects: stops.soleStop("bad",rx(0),vec3(1,NaN,1))
rejects: discard strutFrame(vec3(0,0,0),vec3(0,0,0))
stops.treadStop("tilted",moveBy(0,2,0)*rz(30),2,1)
doAssert abs(stops.lowest-(2-0.25-sqrt(3.0)))<1e-5
rejects: discard stops.seatOnGround(Inf)
stops.soleStop("plate",moveBy(0,1,0)*rx(90),vec3(3,1,4))
doAssert abs(stops.seatOnGround(1.5)-2.5)<1e-5 and stops.part=="plate"
let a=vec3(1,-1,0)
for b in [vec3(2,3,5),vec3(1,-1,-9)]:
  let p=strutFrame(a,b)
  doAssert length(p.translationPart-a)<1e-5
  doAssert length(p.apply(localPoint(0,1,0)).rawVec3-b)<1e-5
  doAssert abs(length(p.apply(localPoint(1,0,0)).rawVec3-a)-1)<1e-5

static:
  doAssert not compiles(block:
    const reversed=groundBrace(vec3(0,0,0),Tick(0),Tick(4),Tick(3),Tick(5),Tick(6))
    discard reversed)

  doAssert not compiles(block:
    const bad=rollIn(Tick(0),Tick(3),Tick(1),Tick(2),Tick(4),0.3)
    discard bad)

const rollTest=rollIn(Tick(1),Tick(3),Tick(4),Tick(5),Tick(7),0.6)
doAssert rollTest.rollAt(Tick(3)).clearance==0.6'f32
doAssert rollTest.rollAt(Tick(5)).approach==1 and rollTest.rollAt(Tick(5)).turn<1
doAssert rollTest.rollAt(Tick(10)).turn==1 and rollTest.rollAt(Tick(10)).clearance==0
rejects: discard rollIn(Tick(1),Tick(3),Tick(4),Tick(5),Tick(7),NaN)

proc checkBrace(take:RigidTake) =
  # Rehearse on the retimed camera clock. Inspect the actual palm and
  # articulated finger surfaces as well as the solver's bearing.
  var drift,clearance,drop,maxSpan:float32
  var plants,releases:int
  var was=false
  var initial:Vec3
  for i in story.brace.frame*10..story.transfer.frame*10:
    let t=mechanismTick(Tick(200*i))
    let p=take.deploy(t)
    let hand=p.sides[starboard].fist
    if p.brace.planted:
      if not was:
        inc plants
        initial=p.pos(p.cab)
      let wrist=p.pos(hand)
      drift=max(drift,length(wrist-outrigger.mark))
      drop=max(drop,initial[1]-p.pos(p.cab)[1])
      let arm=p.sides[starboard].arm
      let shoulder=p.pos(arm*moveBy(0,0,0.65))
      maxSpan=max(maxSpan,length(shoulder-wrist))
      let elbow=p.pos(arm*moveBy(0,0,-0.65))
      let socket=p.pos(p.sides[starboard].fore*moveBy(0,0,0.59))
      doAssert length(socket-elbow)<0.002
    elif was:inc releases
    was=p.brace.planted
    if i mod 10!=0:continue
    var model:Sculpture
    model.dress(p,int64(t).float32/2000,rigFrame(Tick(i*200)))
    var lowest=Inf.float32
    var tips=[Inf.float32,Inf.float32,Inf.float32,Inf.float32]
    for part in model.pieces:
      let path=string(part.id)
      if "/starboard/claw/" notin path and "/starboard/grip/" notin path:continue
      var y=Inf.float32
      for v in part.mesh.vertices:y=min(y,part.toWorld.apply(v).rawVec3[1])
      lowest=min(lowest,y)
      for j in 0..3:
        if "/digit" & $j & "/link2/" in path:tips[j]=min(tips[j],y)
    doAssert lowest >= -0.00001
    if p.brace.planted:
      doAssert abs(lowest)<0.00001
      for y in tips:clearance=max(clearance,abs(y))
  echo "Brace bearing drift ",drift," m, fingertip gap ",clearance,
       " m, cab compression ",drop," m, extension ",maxSpan," m"
  doAssert plants==1 and releases==1 and drift<0.00001
  doAssert clearance<0.002 and drop>0.12 and maxSpan>2.4

proc rehearse(binary:string) =
  let folder=createTempDir("sculpt-ground-","")
  defer: removeDir(folder)
  let plan=folder/"plan.json"
  let recorded=folder/"take.json"
  let rig=machine.machine
  proc bake(r:Recipe):RigidTake =
    r.writePlan(plan)
    doAssert execShellCmd(quoteShell(binary) & " " & quoteShell(plan) & " " & quoteShell(recorded))==0
    result=r.readRigid(recorded)
  let motion=bake(rig)
  checkBrace(motion)
  # A height check alone passes even when the supporting toes skate.
  # Measure both toe edges through the roll on the retimed 240 Hz clock.
  var marks:array[RigSide,Vec3]
  for side in RigSide:
    let plant=motion.deploy(gather[side].toe)
    marks[side]=plant.pos(plant.sides[side].foot*toeEdge.shift)
    doAssert abs(marks[side][1])<0.001
  var slip,peakY,freeHeight,bankMin,bankMax:float32
  var shared,single:int
  for i in story.press.frame*10..story.upright.frame*10:
    let t=mechanismTick(Tick(i*200))
    let p=motion.deploy(t)
    peakY=max(peakY,p.pos(p.cab)[1])
    let edge=p.pos(p.sides[starboard].foot*toeEdge.shift)
    if int64(t)>=int64(gather[port].toe):
      if p.brace.planted:inc shared
      if not p.brace.planted and edge[1]>0.2:inc single
      freeHeight=max(freeHeight,edge[1])
      let slope=p.cab.cols[0][1]
      bankMin=min(bankMin,slope)
      bankMax=max(bankMax,slope)
    for side in RigSide:
      if int64(t)<int64(gather[side].toe):continue
      let delta=p.pos(p.sides[side].foot*toeEdge.shift)-marks[side]
      slip=max(slip,length(delta))
  proc cabY(frame:int):float32 =
    let p=motion.deploy(mechanismTick(Tick(frame*2000)))
    p.pos(p.cab)[1]
  let compressed=cabY(story.load.frame+4)
  echo "Toe drift ",slip," m, far toe plus hand ",shared," ticks, near clearance ",
    freeHeight," m, single support ",single," ticks, bank ",bankMin," to ",bankMax
  doAssert slip<0.002 and shared>=60 and single>=60 and freeHeight>0.5
  doAssert bankMin < -0.25 and bankMax>0.15
  doAssert abs(marks[port][2]-marks[starboard][2]-rearSetback)<0.001
  doAssert peakY-compressed>0.26 and cabY(story.upright.frame)-compressed>0.32
  doAssert story.load.frame-story.rise.frame==story.load.source-story.rise.source
  var weak=rig
  for d in weak.drives.mitems:
    if d.load=="boom":d.torque=1
  let control=bake(weak)
  let raised=Tick(126*2000)
  let delta=motion.deploy(raised).cab.translationPart[1]-control.deploy(raised).cab.translationPart[1]
  echo "Cab elevation gained over weak boom ",delta," m"
  doAssert delta>1
  var drift,peak,error:float32
  for i in 0..rig.steps:
    let t=Tick(i*rig.stepTicks)
    let p=motion.deploy(t)
    var low=Inf.float32
    for limb in p.sides:
      # Find the lowest point on each rim independently, including axle tilt.
      for w in limb.wheels:
        let wheel=p.body*w
        let a=arctan2(wheel.cols[2][1],wheel.cols[1][1])
        for x in [-0.23'f32,0.23'f32]:
          let rim=localPoint(x,-tireR*cos(a),-tireR*sin(a))
          low=min(low,wheel.apply(rim).rawVec3[1])
      let sole=p.body*limb.foot*moveBy(0,-0.29,-0.55)
      for x in [-0.5'f32,0.5'f32]:
        for y in [-0.5'f32,0.5'f32]:
          for z in [-0.5'f32,0.5'f32]:
            let corner=localPoint(x*soleSize[0],y*soleSize[1],z*soleSize[2])
            low=min(low,sole.apply(corner).rawVec3[1])
    error=max(error,abs(low))
    if int64(t)>=127*2000:
      let left=p.pos(p.sides[port].foot)
      let right=p.pos(p.sides[starboard].foot)
      drift=max(drift,length(left-vec3(-1.02,0.67,ankleZ)))
      peak=max(peak,right[1]-left[1])
      if i==rig.steps:doAssert abs(right[2]-left[2]-1.24)<0.002
  echo "Floor error ",error," m, planted drift ",drift," m, ankle lift ",peak," m"
  doAssert error<0.0001 and drift<0.002 and peak>0.4
  # The leg carries its momentum through the step. The ankle lock runs
  # into its stop on contact, without driving the whole leg like a piston.
  proc atFrame(i:int):Deployment=motion.deploy(mechanismTick(Tick(i*2000)))
  func ankle(p:Deployment):Vec3=p.pos(p.sides[starboard].foot)
  let touch=atFrame(240)
  let drop=atFrame(239).ankle[1]-touch.ankle[1]
  let compression=touch.body.translationPart[1]-atFrame(242).body.translationPart[1]
  for frame in 241..259:
    doAssert length(atFrame(frame).ankle-touch.ankle)<0.002
  echo "Final ankle drop ",drop," m, follow-through ",compression," m"
  doAssert drop>0 and drop<0.01 and compression>0.035 and compression<0.10
  func source(i:int):float32=int64(mechanismTick(Tick(i*2000))).float32/2000
  doAssert ankleLock.seats(source(239),source(240))
  doAssert ankleLock.throwAt(source(240))-ankleLock.throwAt(source(239))>0.08
  doAssert ankleLock.throwAt(source(242))==1
  # Measure a dressed leaf in its moving arm frame. The first leaf
  # is already open, so this isolates the mantle's seat and rebound.
  proc mantleAxis(side:RigSide,f:int):Vec3 =
    let p=motion.deploy(Tick(f*2000))
    let arm=p.body*p.sides[side].arm
    var art:Sculpture
    art.dress(p,f.float32,0)
    let path="/rescue/" & $side & "/upper/mantle/leaf0/"
    for piece in art.pieces:
      if not string(piece.id).startsWith(path):continue
      let m=piece.toWorld
      let axis=unit(m.apply(localPoint(0,1,0)).rawVec3-m.apply(localPoint(0,0,0)).rawVec3)
      for i in 0..2:
        let c=arm.cols[i]
        result[i]=dot(axis,vec3(c[0],c[1],c[2]))
      return
    doAssert false,"Missing mounted plate " & path
  for side in RigSide:
    var seat=0
    for f in 135..160:
      if drives[side].mantle.seats(f.float32-1,f.float32):seat=f
    doAssert seat>0
    let settled=mantleAxis(side,seat)
    let before=mantleAxis(side,seat-1)-settled
    let rebound=mantleAxis(side,seat+1)-settled
    echo side," plate approach ",length(before),", rebound ",length(rebound),", dot ",dot(before,rebound)
    doAssert length(before)>0.045 and dot(before,rebound)<0
    doAssert length(mantleAxis(side,seat+9)-settled)<0.002
  echo "PASS independent mantle strikes and local recoil on both arms"

let binary=getEnv("SCULPT_BAKER","build/rigid/bake")
if fileExists(binary):rehearse(absolutePath(binary))
else:echo "Shape tests only. Set SCULPT_BAKER for the full landing rehearsal."
echo "PASS oriented supports and telescoping struts"

from ../../cg/modeling_capture_balance_nim/src/capture_balance_lib import pendulum, PendulumState, evolve
rejects: discard loadTransfer(0,a,a,a,Tick(0),Tick(1))
rejects: discard loadTransfer(1,a,a,a,Tick(1),Tick(1))
let model=pendulum(3.88)
let reverse=loadTransfer(3.88,vec3(0,0,0),vec3(1.02,0,0.09),
                         vec3(-0.356,0,0.794),Tick(164*2000),Tick(197*2000))
var worst=0.0
for i in 1300..2500:
  let t=Tick(i*200)
  let p=stride.transferAt(t)
  let q=stride.transferAt(Tick(i*200+200))
  if i in 1640..<1970:doAssert p.pressure==vec3(-1.02,0,0.09)
  doAssert abs(p.centre[0]+reverse.transferAt(t).centre[0])<1e-6
  let predicted=model.evolve(PendulumState(position:[p.centre[0].float64,p.centre[2].float64],
    velocity:[p.speed[0].float64,p.speed[2].float64]),
    [p.pressure[0].float64,p.pressure[2].float64],1/240)
  for j in 0..1:
    worst=max(worst,abs(predicted.position[j]-q.centre[j*2].float64))
    worst=max(worst,abs(predicted.velocity[j]-q.speed[j*2].float64))
let mid=stride.transferAt(Tick(180*2000))
doAssert mid.centre[0] < -0.6 and worst<1e-6
# Marks made while compiling, and marks that only look like them, are the same stride.
block sameInAnyNim:
  var lead= -1.02'f32
  doAssert loadTransfer(3.88,vec3(0,0,0),vec3(lead,0,0.09),vec3(0.356,0,0.794),
    Tick(164*2000),Tick(197*2000))==stride
  doAssert "-1.02," in $stride and "height: 3.88," in $stride
echo "PASS weight transfer, mid-swing displacement ",mid.centre," m, one-step residual ",worst

block offsetBrake:
  const road=brakeRun(10,Tick(0),Tick(48000),Tick(4000))
  func plan(lever:float32):SkidBrake =
    skidBrake(road,Tick(48000),Tick(72000),Tick(4000),Tick(8000),3,lever,2,0.6)
  const right=plan(2)
  const left=plan(-2)
  const central=plan(0)
  rejects:discard skidBrake(road,Tick(40000),Tick(72000),Tick(4000),Tick(8000),3,2,2,0.6)
  rejects:discard skidBrake(road,Tick(48000),Tick(72000),Tick(4000),Tick(8000),3,2,0,0.6)
  doAssert right.skidAt(Tick(0)).road.speed==10
  let entry=right.skidAt(Tick(48000))
  doAssert entry.road.speed==3 and entry.slip==0.75 and abs(entry.angle)<1e-6
  var distance,impulse,rotation,rate=0'f32
  for step in 0..<160:
    let t=Tick(48000+step*200+100)
    let sample=right.skidAt(t)
    let other=left.skidAt(t)
    doAssert abs(sample.angle+other.angle)<1e-6 and sample.road==other.road
    doAssert central.skidAt(t).angle==0 and central.skidAt(t).rate==0
    distance+=sample.road.speed/240
    impulse+=sample.drag/240
    rotation+=sample.rate/240
    rate+=2*(sample.drag-right.skidAt(Tick(int64(t)-8000)).drag)/4/240
    doAssert abs(rate-right.skidAt(Tick(int64(t)+100)).rate)<1e-5
  let stop=right.skidAt(Tick(80000))
  doAssert stop.road.speed==0 and stop.rate==0 and stop.slip==0
  doAssert abs(impulse-1.8)<1e-5 and abs(distance-entry.slip)<1e-5
  doAssert abs(rotation-stop.angle)<1e-5 and stop.angle>0
  echo "PASS braking distance, pad impulse, mirrored torque and countersteer"

block catchBeforeRest:
  const
    run=brakeRun(10,Tick(0),Tick(48000),Tick(4000))
    brake=skidBrake(run,Tick(48000),Tick(76000),Tick(4000),Tick(8000),8,3,2.5,0.56)
    lock=Tick(66000)
    stop=skidCatch(brake,lock,Tick(3000),vec3(3,0.35,2),0.22)
  static:
    doAssert not compiles(block:
      const late=skidCatch(brake,Tick(77000),Tick(3000),vec3(3,0,2),0.22)
      discard late)
  let touch=stop.catchAt(Tick(48000))
  let hold=stop.catchAt(lock)
  let endPose=stop.catchAt(Tick(96000))
  doAssert touch.velocity==vec3(0,0,8)
  doAssert abs(touch.targetOffset[2]+touch.chassis.road.remaining)<1e-5
  doAssert hold.chassis.road.speed>0 and hold.chassis.rate>0
  doAssert hold.targetOffset==endPose.targetOffset and hold.heading==endPose.heading
  doAssert hold.velocity==vec3(0,0,0) and endPose.chassis.angle>hold.chassis.angle
  var integral=touch.targetOffset
  for i in 0..<90:
    let sample=stop.catchAt(Tick(48100+200*i))
    integral=integral+sample.velocity*(1'f32/240)
  doAssert length(integral-hold.targetOffset)<0.0002
  echo "PASS continuous approach, curved grip travel and yaw past lock"

block turnOntoFoot:
  const
    approach=brakeRun(10,Tick(0),Tick(48000),Tick(4000))
    brake=skidBrake(approach,Tick(48000),Tick(76000),Tick(4000),Tick(8000),8,3,2.5,0.56)
    start=Tick(66000)
    toe=Tick(88000)
    seat=Tick(100000)
    plan=turnCatch(brake,start,toe,seat,0.35)
    grip=skidCatch(brake,start,Tick(3000),vec3(3,0.35,2),0.22)
  checkHandoff(grip,plan,seat,minEntry=0.8,minCarry=0.35)
  static:
    doAssert not compiles(block:checkHandoff(grip,plan,seat,0.81,0.35))
    doAssert not compiles(block:checkHandoff(grip,plan,seat,0.8,0.36))
    doAssert not compiles(block:checkHandoff(grip,plan,toe,0.8,0.35))
    doAssert not compiles(block:
      const late=turnCatch(brake,Tick(68000),toe,seat,0.35)
      checkHandoff(grip,late,seat,0.8,0.35))
    doAssert not compiles(block:
      const early=turnCatch(brake,start,Tick(74000),seat,0.5)
      discard early)
  rejects:discard turnCatch(brake,start,toe,toe,0.5)
  rejects:discard turnCatch(brake,start,toe,seat,1.01)
  rejects:discard turnCatch(brake,start,toe,seat,NaN)
  func sample(t:Tick):TurnSample=plan.turnAt(t,brake.skidAt(t))
  let before=Tick(64000)
  doAssert sample(before).angle==brake.skidAt(before).angle
  doAssert abs(sample(start).rate-brake.skidAt(start).rate)<1e-6
  doAssert abs(sample(toe).rate-0.35*sample(start).rate)<1e-6
  doAssert sample(toe).remaining>0 and sample(seat).rate==0
  doAssert sample(seat)==sample(Tick(144000))
  var integrated=brake.skidAt(start).angle.float64
  for i in countup(66000,99900,100):
    let current=sample(Tick(i))
    doAssert abs(current.remaining+current.angle-sample(seat).angle)<1e-6
    doAssert current.rate>=sample(Tick(i+100)).rate
    integrated+=sample(Tick(i+50)).rate.float64/480
  doAssert abs(integrated-sample(seat).angle)<1e-5
  echo "PASS tire to boot handoff and integrated angular velocity"

block:
  const jump=vaultDrive(1400,0.16,1.44,1.05,185000,14000)
  let release=jump.thrustAt(jump.push)
  doAssert abs(release.height-jump.rise)<1e-5 and release.newtons==0
  doAssert abs(release.speed-jump.releaseSpeed)<1e-5
  doAssert abs(jump.flightAt(jump.flight)-1.05)<1e-5
  doAssert jump.compressionAt(0)==0 and jump.compressionAt(0.10)>0.25
  doAssert jump.compressionAt(0.4)<0 and abs(jump.compressionAt(1))<0.01
  let peak=jump.bottomOutAt
  for dt in [-0.01'f32,0.01]:
    doAssert jump.compressionAt(peak)>jump.compressionAt(peak+dt)
  const eps=0.0001'f32
  doAssert abs((jump.flightAt(eps)-jump.rise)/eps-release.speed)<0.005
  doAssert abs((jump.flightAt(jump.flight-eps)-1.05)/eps-jump.impactSpeed)<0.02
  doAssert abs(jump.compressionAt(eps)/eps-jump.impactSpeed)<0.01
  let stiff=vaultDrive(1400,0.16,1.44,1.05,370000,14000)
  doAssert stiff.compressionAt(0.10)<jump.compressionAt(0.10)
  rejects: discard vaultDrive(0,0.16,1.44,1.05,185000,14000)
  echo "PASS vault impulse, flight, landing and stiff-spring control"
