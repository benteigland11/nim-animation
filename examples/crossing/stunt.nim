import std/[math,strutils]
import sculpt/[compose,pursuit,auto_body,landinggear]
import ./sequence
export sequence
import ../breakwater/[blocking,powerclock,armor,loose_sand]
import ../ford_gt/race_gt
from ../ford_gt/circuit import rigTime
export race_gt, pursuit

const
  rate = 0.617'f32
  arc* = vaultDrive(1450,0.065,5*rate,0,5400000,125000)
  actionPace* = not defined(streetPace)
  speed = if actionPace:35.5'f32 else:24.0'f32
  gtScale = 1.19'f32
  apexZ = -0.55'f32
  lane = 2.0'f32
  # A late lift off the throttle. Unwind the wheel before firing both rams.
  racing = when actionPace:
    [roadChange(-12.94,2.84,8.8,-3.75),roadChange(-6.96,4.1,-17.3,3.75),
     roadChange(1.67,3.45,9.4,-3.65),roadChange(5.17,3.3,6.9)]
  else:
    [roadChange(-12.94,2.74,7.4,-3.75),roadChange(-6.75,3.6,-7.4,3.75),
     roadChange(1.67,2.94,10.5,-3.65),roadChange(5.1,2.8,4)]
  entry=if actionPace:44'f32 else:24'f32
  # Retain the measured skid under the hand. Bleed the extra speed off
  # upstream, adding exactly zero displacement and speed at the bearing.
  extraSpeed=if actionPace:20.5'f32 else:11.55'f32
  runIn=if actionPace:[roadChange(2.82,4.21,-extraSpeed)]
        else:[roadChange(3.64,3.39,-extraSpeed)]
  getaway = powerRun(1.62,22.352,25)
  launchAt* = 21.30'f32
  later* = if actionPace:42.3'f32 else:19.2'f32
  slow = [roadChange(10.5,2,rate-1),roadChange(17.5,2,1-rate)]
static:
  for change in racing: doAssert change.peakDemand < 9
  for change in runIn: doAssert change.peakDemand < 9
func timeSkip*(s:float32):float32 =
  if s>=lateCut:later else:0'f32
func realTime*(s:float32):float32 =
  slow.driveAt(s,1).distance-slow.driveAt(15,1).distance+timeSkip(s)
func racingAt*(s:float32):DriveState =
  let t=realTime(s)
  result=racing.driveAt(t,entry)
  result.distance-=racing.driveAt(0,entry).distance
func gtPoint*(s:float32):Vec3 =
  let r=racingAt(s)
  let t=realTime(s)+2.5*rate
  let y=if t<0:arc.thrustAt(t+0.065).height
        elif t<5*rate:arc.flightAt(t)
        else: -arc.compressionAt(t-5*rate)
  vec3(lane-r.offset,0.535*gtScale+y,apexZ-r.distance)

proc sportsCar*(a:var Sculpture,gt:RigidTake,gp:GroundedRigPlan,s:float32) =
  let r=racingAt(s)
  let ct=gtPoint(s)
  let u=clamp((s-12.5)/5,0'f32,1'f32)
  let tuck=phase(u,0,0.46)*(1-phase(u,0.58,0.986))
  let beat=if s<12.5:max(0'f32,2.5+(s-12.5)*1.58)
           else:2.5+1.94*tuck-1.28*phase(s,17.36,18.86)
  let pivot=0.535+1.05*phase(beat,2.63,3.49)
  let roll=phase(u,0.13,0.53)-phase(u,0.54,0.88)
  let spin=0.34*u+0.66*phase(u,0.024,0.972)
  let compression=pulse(s,17.46,17.57,17.84)
  let road=shift(ct)*ry(180)*yaw(radians(r.heading))*stretch(gtScale,gtScale,gtScale)
  let car=road*ry(36*roll-18*tuck)*rz(26*roll-0.31*r.sideAccel)*
    rx(360*spin+3.2*compression-0.14*r.accel)*moveBy(0,-pivot,0)
  a.emitRunner(root().child("apex",car),gt,gp,rigTime(beat),autoGlassFinish(),beat,true,
    r.distance/gtScale,r.steeringAngle(2.71),launchRig=s<15)

func leadIn*(s:float32):DriveState =
  let t=min(s,7.04'f32)
  result=runIn.driveAt(t,extraSpeed)
  result.distance-=runIn.driveAt(7.04,extraSpeed).distance
  if s<3.5:result.distance+=10.8*(s-3.5)

func escapeAt*(s:float32):DriveState =
  let t=s-launchAt+timeSkip(s)
  result=getaway.driveAt(t)
  # Follow the next block in a parallel lane once the cab has closed.
  let lane=[roadChange(1.4,4.9,0,2.1),roadChange(later+3.2,3.9,0,-2.7)].driveAt(t,0)
  result.offset=lane.offset
  result.sideSpeed=lane.sideSpeed
  result.sideAccel=lane.sideAccel

func engineFrame*(s:float32):float32 =
  if s<10.5:max(0'f32,(s-3.5)*24)
  else:168+21*phase(s,10.5,18.0)

func closingFrame*(s:float32):float32 =
  # Slope changes at independent gear catches. Cross the weight handoff
  # steadily rather than racing through it at the peak of one ease curve.
  let returnDrive=[roadChange(18.22,0.78,31),roadChange(19.8,0.58,6),
    roadChange(21.50,0.49,-12),roadChange(23.75,0.65,-25)]
  max(0'f32,154-returnDrive.driveAt(s,0).distance)

func poseTruck*(take:ContactTake,s:float32):tuple[pose:Deployment,f,aux:float32] =
  let edit=engineFrame(s)
  let tick=Tick(round(edit*2000).int64)
  let closing=s>=18.22
  let f=if closing:closingFrame(s) else:int64(mechanismTick(tick)).float32/2000
  var p=take.inSand(tick)
  let chase=escapeAt(s)
  let extra=leadIn(s)
  let pos=p.body.translationPart
  let turn=0.17*phase(s,13.91,15.59)+0.83*phase(s,14.96,17.68)
  let offset=phase(s,14.7,18.22)
  let facing=p.skid.angle*(1-turn)+PI.float32*turn
  if s<12:
    p.body=moveBy(0,0,extra.distance)*p.body
    p.roadState.remaining-=extra.distance
  else:
    if closing:
      p=take.base.deploy(Tick(round(f*2000).int64),closing=true)
      for side in RigSide:p.sides[side].contactKit=true
    # Follow the carriage down on its two struts. The wheel and sole
    # solution still supplies ground height, independent of the cab ride.
    var y=p.body.translationPart[1]
    if closing:
      let seat=1.176+2.339*phase(f,76,119)+0.095*pulse(f,83,93,107)
      let reach=moveBy(0,y-seat,0)
      for side in RigSide:
        var leg=p.sides[side]
        leg.thigh=reach*leg.thigh
        leg.shin=reach*leg.shin
        leg.foot=reach*leg.foot
        for k in 0..2:leg.wheels[k]=reach*leg.wheels[k]
        p.sides[side]=leg
      y=seat
    let origin=vec3(lerp(pos[0],0.32,offset)-chase.offset,y,
      lerp(pos[2],-1.62,offset)-chase.distance)
    p.body=origin.shift*yaw(radians(facing+chase.heading))
    p.roadState.remaining= -chase.distance
    p.roadState.heading=chase.heading
    if closing:
      for side in RigSide:
        p.sides[side].wheels[0]=p.sides[side].wheels[0]*yaw(radians(chase.steeringAngle(3.67)))
    # Chest leads the inside step. Lift the outside boot past the other
    # ankle, then carry the weight back across the hips as the heels settle.
    let shoulderLead=9*pulse(s,13.76,15.53,16.76)
    let twist=ry(shoulderLead)
    p.cab=twist*p.cab
    p.helmet=twist*p.helmet
    for side in RigSide:
      var limb=p.sides[side]
      limb.arm=twist*limb.arm
      limb.fore=twist*limb.fore
      limb.fist=twist*limb.fist
      limb.wheels[0]=twist*limb.wheels[0]
      let start=if side==port:14.54'f32 else:15.84'f32
      let step=pulse(s,start,start+0.66,start+1.36)
      let knee=moveBy(side.signOf*0.19*step,0.38*step,0.47*step)*ry(22*step)
      limb.thigh=knee*limb.thigh
      limb.shin=knee*limb.shin
      limb.foot=knee*limb.foot*rx(9*step)
      for j in 1..2:limb.wheels[j]=knee*limb.wheels[j]
      p.sides[side]=limb
  let grab=phase(s,11.95,14.81)*(1-phase(s,15.48,17.69))
  let followHand=phase(s,14.36,15.97)
  let watch=phase(s,11.45,14.96)*(1-phase(s,15.38,17.35))
  p.helmet=p.helmet*ry(14*watch+32*pulse(s,14.77,15.92,17.61))*rx(-49*watch)
  var l=p.sides[starboard]
  let joint=l.arm.socket(0,0,0.65)
  let goal=joint+vec3(0.96,3.08,2.06-2.74*followHand)
  let lift=BraceSample(engaged:grab).fitBrace(l.arm,l.fore,l.fist,joint,
    l.arm.socket(0,0,-0.65),joint+vec3(2.8,0.3,0.86),goal.shift*rx(49+44*followHand),
    vec3(1.14,0.2,1.86))
  l.arm=lift.upper
  l.fore=lift.lower
  l.fist=lift.pad
  p.sides[starboard]=l
  (p,f,if closing:rigFrame(tick)*f/154 else:rigFrame(tick))

proc truck*(a:var Sculpture,take:ContactTake,s:float32) =
  let (p,f,aux)=take.poseTruck(s)
  let finger=lerp(f,183+33*phase(s,15.03,15.39),phase(s,12.3,14.5)*(1-phase(s,16.6,18.1)))
  a.dress(p,f,aux,finger)

import sculpt/sandwake
func smoke*():string =
  var wake=dustWake(vec3(1.36,0,0.54))
  for side in [-1'f32,1]:
    for i in 0..3:
      let t=i.float32*0.061
      for cue in [12.4'f32,17.5'f32]:
        let pos=gtPoint(cue+t)
        wake.release dustCue(vec3(pos[0]+side*1.03,0.08,pos[2]+1.32),
          vec3(2.6*side,0,1.76),timeline.screenSeconds(cue+t),1.68,1.27,0.88,0.89)
    wake.release dustCue(vec3(side*1.72,0.18,-3.3),vec3(side*3,0,-2),7.06,2.2,2.1,1.2,1.23)
    wake.release dustCue(vec3(0.32+side*1.72,0.16,1.24),vec3(side*2.5,0,4.4),timeline.screenSeconds(21.55),2.3,2.0,1.65,1.18)
  wake.scatter(vec3(3.2,0.09,1.4),7.13,1.28,0.73,0.93,78,6)
  wake.dustGlsl(0.00188).replace("1.11,.711,.346","0.68,.74,.83").replace("1.23,1.01,.78","0.69,.79,.91")

from ../breakwater/foundry import strip
from sculpt/motion import variation,draw
proc scrape*(art:var Sculpture,s:float32) =
  if s<7.12 or s>8.09:return
  let sparks=root().child("skate",rx(0))
  let hot=enamel(vec3(1,0.35,0.04),0.83,0.21,glow=vec3(21,6,0.62))
  for i in 0..379:
    let seed=variation(1287,i)
    let delay=seed.draw(0,0,0.42)
    let t=s-7.12-delay
    if t<=0:continue
    let vy=seed.draw(1,0.58,3.1)
    let y=0.034+t*(vy-4.905*t)
    if y<0.025:continue
    let vx=seed.draw(2,-1.35,6.47)
    let vz=seed.draw(3,-10.68,-2.45)
    art.strip(sparks,hot,3.37+vx*t,y,0.29+1.78*phase(delay,0,0.42)+vz*t,
      0.014,0.011,seed.draw(4,0.04,0.21),ry(180+arctan2(vx,-vz)*(-57.29))*rx(47*t-12))

# Street litter lifts in the pressure front and tumbles down in the wake.
# Position and flutter are evaluated on the physical clock, even at the apex.
let handbill=patch(4,2,proc(u,v:float32):Point[Local]=
  localPoint((u-0.5)*0.168,0.009*sin(u*6.28+v*2.5),(0.5-v)*0.235))
let printPaper=enamel(hexColor("#bbb09a"),0,0.84)
proc slipstream*(a:var Sculpture,s:float32) =
  let t=realTime(s)
  if s<3.5 or s>=lateCut:return
  for i in 0..47:
    let seed=variation(7489,i)
    let side=if i mod 2==0:1'f32 else: -1'f32
    let brake=i<18
    let z=if brake:seed.draw(0,-1.7,2.7) else:seed.draw(0,-64,48)
    let mark=if brake:realTime(7.08)+seed.draw(1,0,0.25) else: -z/speed+seed.draw(1,0.04,0.25)
    let span=seed.draw(2,1.33,3.34)
    let u=clamp((t-mark)/span,0'f32,1'f32)
    let gust=4*u*(1-u)
    let wind=1-(1-u)*(1-u)
    let flap=seed.draw(3,0,6.28)+u*seed.draw(4,15,38)
    let outboard=seed.draw(5,3.6,5.1)+seed.draw(6,1.46,3.23)*wind+gust*0.25*sin(flap)
    let y=0.022+gust*(seed.draw(7,0.52,1.83)+0.13*cos(flap))
    let dz=if brake:wind*3.7 else: -wind*seed.draw(8,3,8)
    let size=seed.draw(9,0.4,1.05)
    let paper=moveBy(side*outboard,y,z+dz)*yaw(radians(flap*0.63))*
      pitch(radians(gust*1.43*sin(flap)))*roll(radians(gust*1.16*cos(flap*0.6)))*
      stretch(size,size,size)
    a.put(root(),"handbill" & $i,handbill,printPaper,paper)
