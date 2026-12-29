import std/[os,math,strutils]
import sculpt/[sandbed,forms,api]
import ../../examples/breakwater/[machine,blocking,loose_sand,armor,powerclock]

template rejects(body:untyped) =
  block:
    var rejected=false
    try:body
    except ValueError:rejected=true
    doAssert rejected

const
  origin=vec3(0,0,0)
  flat=sandBed(origin,101,101,0.025,looseFraction=1)
  pad=sandPress(moveBy(0,-0.05,0),vec3(0.36,0.2,0.46))
rejects:discard sandBed(origin,7,7,0)
rejects:discard sandBed(origin,9,9,0.01,repose=90)
rejects:discard sandPress(stretch(1,3,1),vec3(1,1,1))
rejects:discard sandPress(moveBy(0,0,0),vec3(0,1,1))
let replay=flat.bakeSand(36,24,proc(f:int):seq[SandPress]=
  if f in 2..9:result.add pad)
doAssert replay.sandHeight(0,0,0)==0
let loaded=replay.sandHeight(0,0,0.25)
doAssert abs(loaded+0.15)<0.0001
doAssert abs(replay.sandHeight(0,0,1.5/24)-loaded*0.5)<0.0001
doAssert replay.sandHeight(0.22,0,0.25)>0.02
let after=replay.sandHeight(0.15,0,1.4)
doAssert after>loaded+0.04 and after<0
doAssert replay.sandHeight(0,0,1.4) < -0.025
let settled=replay.sandMesh(1.4)
settled.validate()
var delta=0.0
for p in settled.vertices:delta+=float64(p.rawVec3[1])
doAssert abs(delta*0.025*0.025)<0.00001
doAssert replay.sandHeight(0,0,0.25)==loaded
echo "PASS load and slump, free sand volume residual ",delta*0.025*0.025," m3"

# A six millimetre pin fits entirely between the 25 mm grid samples.
# Its bottom should still register and the adjacent flat area should not sink.
var art:Sculpture
art.put(root(),"edge",blockMesh(),enamel(vec3(1,1,1),0,0.5),
  moveBy(0.009,0.004,0.009)*stretch(0.006,0.020,0.006))
let edge=sandPress(art.pieces[0])
let small=flat.bakeSand(2,24,proc(f:int):seq[SandPress]=
  if f==1:result.add edge)
doAssert small.sandHeight(0,0,0)==0
doAssert abs(small.sandHeight(0,0,1/24)+0.006)<1e-5
doAssert small.sandHeight(0.025,0,1/24)>=0
echo "PASS narrow mounted edge between samples"

block bankDirection:
  # Keep the stamp identical and reverse just the direction of shear.
  proc pile(speed:float32):float32 =
    let bed=flat.bakeSand(2,24,proc(f:int):seq[SandPress] = @[pad],
      proc(f:int):Vec3 = vec3(0,0,speed))
    for vertex in bed.sandMesh(1/24).vertices:
      let v=vertex.rawVec3
      result+=v[2]*max(0'f32,v[1])
  doAssert pile(2)>0 and pile(-2)<0
  echo "PASS swept banks reverse with shear"

let path=getEnv("BREAKWATER_TAKE")
if path.len>0:
  let take=machine.machine.readRigid(path).onSand()
  let s=take.impressions()
  var deepest=0'f32
  var drift=0'f32
  var swept=0'f32
  let impact=take.inSand(palmTouch)
  var previous=impact.pos(impact.sides[starboard].fist)
  let lock=take.inSand(palmStop)
  let strike=take.inSand(toeStrike)
  let stopped=take.inSand(turnStop)
  doAssert strike.brace.planted and strike.skid.rate>0.25
  doAssert stopped.skid.angle-strike.skid.angle>0.03
  let planted=strike.pos(strike.sides[port].foot*toeEdge.shift)
  let fromSide=take.inSand(Tick(101*2000))
  let origin=fromSide.pos(fromSide.sides[port].foot*toeEdge.shift)
  doAssert planted[2]-origin[2]>2 and planted[0]-origin[0]>1
  doAssert abs(planted[1])<0.0001 and stopped.pos(stopped.sides[port].foot*toeEdge.shift)[1] < -0.06
  # The sole splays about its central tooth as the heel rolls down.
  # Check the pivot throughout, then both corners once the heel seats.
  func corner(p:Deployment,x:float32):Vec3 =
    p.pos(p.sides[port].foot*toeEdge.shift*moveBy(x,0,0))
  var toeSlip,edgeTravel,heelSlip:float32
  let seat=take.inSand(Tick((filmFrames-1)*2000))
  for i in int64(toeStrike) div 200..(filmFrames-1)*10:
    let p=take.inSand(Tick(i*200))
    let central=p.corner(0)-planted
    toeSlip=max(toeSlip,hypot(central[0],central[2]))
    for x in [-soleSize[0]/2,soleSize[0]/2]:
      let v=p.corner(x)-strike.corner(x)
      edgeTravel=max(edgeTravel,hypot(v[0],v[2]))
      if int64(mechanismTick(Tick(i*200)))>=int64(gather[port].heel):
        let d=p.corner(x)-seat.corner(x)
        heelSlip=max(heelSlip,hypot(d[0],d[2]))
  # The final tenth of the nine degree splay is below 9 mm at the edge.
  doAssert toeSlip<0.001 and heelSlip<0.001 and edgeTravel<0.009
  echo "Toe corner pivot travel ",edgeTravel," m, drift after seat ",heelSlip," m"
  echo "Right toe at ",int64(toeStrike).float32/2000," frames, yaw rate ",
       strike.skid.rate*360/Turn," degrees/s, drift ",toeSlip," m"

  let mark=outrigger.mark+handCatch.catchAt(palmStop).targetOffset
  doAssert abs(impact.roadState.speed/approachRun.speed-0.8)<1e-5
  # Validate the visible strike and measure speed from world motion.
  # This catches a hidden retime or an early contact on a finger.
  for (cue,group,airGap) in [(palmTouch,"/starboard/claw/",0.0001'f32),
                              (toeStrike,"/port/boot/",0.00001'f32)]:
    for offset in -20..0:
      let tick=Tick(int64(cue)+offset*200)
      var model:Sculpture
      model.dress(take.inSand(tick),int64(mechanismTick(tick)).float32/2000,rigFrame(tick))
      var low=Inf.float32
      for part in model.pieces:
        if group notin string(part.id):continue
        for vertex in part.mesh.vertices:
          low=min(low,part.toWorld.apply(vertex).rawVec3[1])
      if offset<0:doAssert low>airGap
      elif group=="/port/boot/":doAssert low in -0.0001'f32..0'f32 # First tick below the datum
      else:doAssert abs(low)<0.0001
  let before=take.inSand(Tick(int64(palmTouch)-100)).body.translationPart
  let after=take.inSand(Tick(int64(palmTouch)+100)).body.translationPart
  let speed=hypot(after[0]-before[0],after[2]-before[2])*240
  doAssert abs(speed-strikeSpeed)<0.01
  echo "Dressed palm contact at ",speed," m/s"
  doAssert lock.roadState.speed>2.5 and lock.skid.rate>0.8
  doAssert stopped.skid.rate==0 and stopped.skid.angle-lock.skid.angle>0.20
  echo "Entry ",impact.roadState.speed," m/s, lock ",lock.roadState.speed,
       " m/s, yaw ",stopped.skid.angle*360/Turn," degrees"
  for f in 87..114:
    let p=take.inSand(Tick(f*2000))
    let heel=p.pos(p.sides[starboard].fist*moveBy(0,-palmHeight,0))
    let target=outrigger.mark+handCatch.catchAt(Tick(f*2000)).targetOffset
    drift=max(drift,hypot(heel[0]-target[0],heel[2]-target[2]))
    doAssert heel[2]>=previous[2]-1e-5
    swept+=hypot(heel[2]-previous[2],heel[0]-previous[0])
    previous=heel
    if int64(f*2000)>=int64(palmStop):doAssert length(target-mark)<1e-6
    deepest=min(deepest,heel[1])
    doAssert abs(heel[1]-s.hand.sandHeight(heel[0],heel[2],f.float32/24))<0.001
  doAssert drift<0.001 and deepest < -0.15 and swept in 1.60'f32..1.63'f32
  echo "Hand swept ",swept," m"
  # The wrist has left this part of the furrow before the far toe lands.
  doAssert s.hand.sandHeight(3.56,0.67,100/24) < -0.012
  let final=s.hand.sandHeight(mark[0],mark[2],12)
  doAssert final>=deepest-0.001 and final < -0.01
  proc depression(sec:float32):float32 =
    for vertex in s.hand.sandMesh(sec).vertices:
      # Measure the resting palm, excluding the already settled approach trench.
      if vertex.rawVec3[2]>mark[2]-0.3:result+=max(0'f32,-vertex.rawVec3[1])*0.02*0.02
  let full=depression(114/24) # Last frame before the wrist lifts.
  let remnant=depression(131/24)
  doAssert remnant>0 and remnant<0.9*full
  var rim=0'f32
  for vertex in s.hand.sandMesh(100/24).vertices:rim=max(rim,vertex.rawVec3[1])
  doAssert rim>0.05 and rim<0.2 # No tall fins trapped between adjacent digits.
  echo "Resting palm displaced ",full*1000," L, residual ",remnant*1000," L, rim ",rim," m"
  echo "Hand min Y ",deepest,", drift ",drift,", residual print ",final," m"
  for f in [160,200,240,294]:
    let p=take.inSand(Tick(f*2000))
    for side in RigSide:
      let point=p.pos(p.sides[side].foot*moveBy(0,-0.29,-0.67))
      let height=s.boots.sandHeight(point[0],point[2],f.float32/24)
      doAssert abs(height-point[1])<0.001
  echo "PASS both planted soles"
  # Locations of the visible low points on the deployed shutter and guard.
  # Check a small area because the mesh edges fall between grid nodes.
  proc lowest(b:SandReplay,x,z,sec:float32):float32 =
    for i in -4..4:
      for j in -4..4:
        result=min(result,b.sandHeight(x+i.float32*0.012,z+j.float32*0.012,sec))
  let locker=s.hand.lowest(4.14,0.17,113/24)
  let angle=stopped.skid.angle
  let guardMark=(yaw(radians(angle))*reachStep.shift*moveBy(-1.93,0,ankleZ+0.31)).translationPart
  let guard=s.boots.lowest(guardMark[0],guardMark[2],161/24)
  echo "Locker and guard impressions ",locker," ",guard
  doAssert s.hand.lowest(4.14,0.17,109/24) > -0.05
  doAssert locker < -0.06 and guard < -0.06
