## Rebase the solver islands at sliding bearings, then seat the whole machine.
import std/math
import sculpt/[landinggear,surface,motion]
export landinggear
const
  # Right boot carries the swing, then the lead boot takes 64% of the load.
  stride* = loadTransfer(3.88,vec3(0,0,0),vec3(-1.02,0,0.09),
                         vec3(0.356,0,0.794),Tick(164*2000),Tick(197*2000))
  # Throw the unfinished arm out, take the cab weight, then drive off the palm.
  palmHeight* = 0.3515'f32
  outrigger* = groundBrace(vec3(3.18,palmHeight,2.34),
    Tick(67*2000),Tick(76*2000),Tick(79*2000),Tick(95*2000),Tick(108*2000))
  approachRun*:BrakeRun = brakeRun(10.8,Tick(40*2000),outrigger.touch,Tick(4*2000),
                          curvature=0.009,straight=4.5)
  # Leave enough straight road for the hand to reach at speed.
  duneStraight* = 9.5'f32
  duneBend* = 0.0047'f32
  bogieZ* = -2.21'f32
  tireR* =0.628'f32
  ankleZ* = -3.48'f32
  toeEdge* = vec3(0,-1.05,-0.67)
  rearSetback* = 0.79'f32
  heelEdge* = vec3(0,0.47,-0.67)
  # The port leg gathers under the cab while the opposite hand bears down.
  # The near knee folds outboard, then seats behind the first boot.
  gather* = [port: rollIn(Tick(77*2000),Tick(83*2000),Tick(81*2000),
                          Tick(89*2000),Tick(103*2000),0.16),
             starboard: rollIn(Tick(94*2000),Tick(101*2000),Tick(96*2000),
                               Tick(108*2000),Tick(117*2000),0.54)]
  # From the front, port is the machine's right. Swing around the
  # outside of the folding chassis, then compress over the leading toe.
  rightCatch* = rollIn(Tick(77*2000),Tick(83*2000),Tick(78*2000),
                       gather[port].toe,gather[port].heel,0.35)
  reachStep* = vec3(-0.37,0,2.12)
  soleSize* =vec3(1.12,1.52,0.24)

type
  Limb* = object
    thigh*,shin*,foot*,arm*,fore*,fist*:Pose
    wheels*:array[3,Pose]
    contactKit*:bool
    severed*:bool ## Off at the knee. The rams there come apart instead of stretching.
    fingerLoad*:array[4,float32]
    toeLoad*:array[5,float32]
  Deployment* = object
    body*,cab*,helmet*:Pose
    sides*:array[RigSide,Limb]
    brace*:BraceSample
    support*:GroundStop
    transfer*:TransferSample
    roadState*:RoadSample
    skid*:SkidSample
    lift*,open*,run*,step*,squat*:float32

func at(p:Pose,x,y,z:float32):Vec3 = apply(p,localPoint(x,y,z)).rawVec3
func shift*(p:Vec3):Pose=moveBy(p[0],p[1],p[2])
func rx*(d:float32):Pose=pitch(radians(d*Turn/360))
func ry*(d:float32):Pose=yaw(radians(d*Turn/360))
func rz*(d:float32):Pose=roll(radians(d*Turn/360))
func phase*(f,a,b:float32):float32=smoothstep(a,b,f)
func pulse*(f,a,b,c:float32):float32=phase(f,a,b)-phase(f,b,c)
func signOf*(s:RigSide):float32=
  if s==port: -1'f32 else:1'f32
func pos*(r:Deployment,p:Pose):Vec3=(r.body*p).translationPart
func road*(f:float32):float32 =
  approachRun.roadAt(Tick(round(f*2000).int64)).rear[2]

func ride(p:var Deployment,f:float32,loose:bool) =
  # Closed chassis rides on the front axle and the rear tandem. A low seam
  # in the pan reaches each axle at its own crossing, including the rebound.
  let r=p.roadState
  let straight=if loose:duneStraight else:4.5'f32
  let curve=if loose:duneBend else:approachRun.curvature
  let coupled=if loose:(1-phase(f,62,67))*min(1'f32,6.1/max(1'f32,r.speed)) else:1'f32
  func seam(z:float32):float32 =
    0.081*pulse(z,-23,-21.7,-20.1)-0.043*pulse(z,-20.1,-18.9,-17.3)+
      0.049*pulse(z,-15.2,-14.1,-12.8)-0.026*pulse(z,-12.8,-11.8,-10.8)
  let front=coupled*seam(r.rear[2]+1.46)
  let rear=0.5*coupled*(seam(r.rear[2]-1.48)+seam(r.rear[2]-2.94))
  let brake=if loose:0.38*r.pressure*coupled else:pulse(f,38,45,55)
  let pitchAngle=arctan2(rear-front,1.46-bogieZ)+0.022*brake
  let lean=0.19*(front-rear)-0.012*phase(r.remaining,straight,straight+6.5)
  let heave=0.60*front+0.40*rear-0.015*brake
  let springs=moveBy(0,heave,0)*roll(radians(lean))*pitch(radians(pitchAngle))
  let unsprung=pitch(radians(-pitchAngle))*roll(radians(-lean))*moveBy(0,-heave,0)
  p.body=moveBy(r.rear[0],0,0)*p.body*moveBy(0,0,bogieZ)*
    yaw(radians(r.heading))*moveBy(0,0,-bogieZ)*springs
  p.squat+=front-heave+0.11*brake
  for side in RigSide:
    let steer=arctan2((1.46-bogieZ)*curve,1-side.signOf*1.625*curve)
    for j,w in p.sides[side].wheels.mpairs:
      w=unsprung*w
      if j==0:w=w*yaw(radians(steer*phase(r.remaining,straight,straight+2)))

func shoulderOffset*(f:float32,side:RigSide):Vec3 =
  # Reach past the shoulder stop, then brace as the sleeve comes down.
  let s=side.signOf
  let t=if side==port:f-7 else:f
  let swing=pulse(t,69,89,115)
  let catch=pulse(t,103,110,125)
  let stride=pulse(f,153,187,218)
  vec3(s*(0.48*swing-0.125*catch),0.116*pulse(t,53,63,72)+0.39*swing-0.19*catch+0.104*s*stride+
         (if side==port:0.094*pulse(f,70,78,87) else:0.09*pulse(f,144,154,164)),
       0.49*swing-0.34*s*stride+0.46*max(0'f32,s)*pulse(f,88,96,107))

# Short slides at the cab rails. The near hub can enter the space behind
# the cab as soon as the hand goes down. The far one waits for the door.
func stop(frame,value:float32):TrackCue[float32] =
  cue(seconds(frame/24),value)

const
  axleRise = [
    port:track(stop(70,0),stop(86,0.64),stop(106,1.58),stop(115,1.58),stop(131,2.28)),
    starboard:track(stop(69,0),stop(77,1.35),stop(91,1.35),stop(101,2.35))]
  axleReturn = [
    port:track(stop(74,0),stop(88,0.06),stop(95,0.06),stop(127,3.31)),
    starboard:track(stop(72,0),stop(79,1.17),stop(97,1.17),stop(111,3.15))]
  sillClearance = [
    port:track(stop(76,0),stop(84,0.38),stop(98,0.09),stop(104,0.09),stop(111,0)),
    starboard:track(stop(74,0),stop(82,0.20),stop(95,0))]

func frontAxle(side:RigSide,f:float32):Vec3 =
  let t=seconds(f/24)
  let far=side==port
  let u=if far:f-7 else:f
  let slide=0.264*phase(u,67,81)-0.58*phase(u,if far:99 else:93,111)
  let aft=axleReturn[side].at(t)+(if far:0.24*pulse(f,90,103,114) else:0'f32)
  vec3(side.signOf*(1.625+slide+sillClearance[side].at(t)),
         -0.548+axleRise[side].at(t),1.46-aft)

func deploy*(take:RigidTake,t:Tick,palmDepth=0'f32,soleDepth=0'f32,grip=CatchSample(),loose=false,toGo=0'f32,closing=false):Deployment =
  let f=int64(t).float32/2000
  result.brace=outrigger.braceAt(t)
  # Coming down onto rolling axles bypasses the braking hand. The cab
  # carriage stays straight while the outriggers retract under the doors.
  if closing:result.brace=BraceSample()
  let crush=result.brace.load
  let driveOff=if closing:0'f32 else:pulse(f,79,90,105)
  let open=phase(f,54,85)
  let up=phase(f,79,127)

  let skid=grip.chassis
  result.skid=skid
  result.roadState=if loose:skid.road else:approachRun.roadAt(t)
  let run=result.roadState.rear[2]
  let step=phase(f,164,197)
  let strideLift=pulse(f,164,181,197)
  let sink=pulse(f,191,201,217)
  # Unload, preload on the support leg, absorb the step and recover.
  let travel=if loose:reachStep*phase(f,94,108) else:vec3(0,0,0)
  let loadKnee=if loose:pulse(f,89,92,96) else:0'f32
  let coil=0.11*loadKnee+0.09*pulse(f,109,120,140)+0.17*pulse(f,114,122,131)-
           0.10*pulse(f,123,130,143)+0.16*pulse(f,143,159,178)+
           0.37*pulse(f,188,201,217)-0.085*pulse(f,207,218,236)
  result.squat=coil
  let flex=0.16*pulse(f,44,60,75)+0.18*sink+0.07*pulse(f,112,121,136)
  result.transfer=stride.transferAt(t)
  let crossStep=pulse(f,94,105,116)
  let sway=result.transfer.centre*phase(f,110,138)-vec3(0.46*crossStep,0,0)
  let lean=result.transfer.speed[0]*4.8*phase(f,110,138)
  let twist=if closing:0'f32 else: -13*pulse(f,68,84,102)+22*pulse(f,87,105,133)-14*pulse(f,106,118,134)-18*pulse(f,145,190,236)+7*phase(f,211,249)
  let link=take.rigidPose("boom",t)
  let center=link.at(0,0,0.83)+vec3(0,0.20-flex*0.65,0)
  let bank=if closing:0'f32 else: -7*pulse(f,69,88,108)-14*pulse(f,87,96,104)+15*pulse(f,96,105,119)-5*pulse(f,106,118,130)
  let sweep=if closing:vec3(0,0,0) else:vec3(0.39*pulse(f,67,87,107)-0.39*pulse(f,94,106,119)+0.15*pulse(f,106,116,132),0,0)
  let braceShift=vec3(0.19*crush-0.29*driveOff,-0.255*crush-0.115*driveOff,0.15*crush)
  let cabRoll=lean+bank-5.4*crush+2.8*driveOff
  let cabPitch=3*pulse(f,40,60,77)+17*pulse(f,90,116,141)+9*sink-3*pulse(f,203,218,246)
  func cabRotation(u:float32):Pose=rz(cabRoll*u)*ry(twist*u)*rx(cabPitch*u)
  result.cab=(center+sweep+braceShift).shift*cabRotation(1)
  result.open=open
  result.lift=up
  result.run=run
  result.step=step
  # Lift through the well before swivelling past the roof hinges.
  let unlock=phase(f,88,109)
  let reveal=phase(f,110,145)
  let reach=phase(f,127,145)
  var pins:array[RigSide,Vec3]
  result.helmet=result.cab*moveBy(-0.06*pulse(f,120,134,150),0.33+0.31*unlock+1.01*reveal,-0.438+0.248*reach)*
    ry(-21*pulse(f,120,134,151)+26*pulse(f,127,160,193)-19*pulse(f,181,204,242))*
    rx(12*pulse(f,128,145,159)+7*sink*reveal-4*phase(f,210,246))
  for side in RigSide:
    let s=side.signOf
    let active=if side==starboard:1'f32 else:0'f32
    # The bearings open before touch. Roll about the same edge in both
    # axes until the soles are flat, then let the lead boot stride.
    let catching=loose and side==port
    let roll=gather[side].rollAt(t)
    let land=roll.turn
    let boot=ry(s*(9*land+5*step*active))*rx(-90*land+11*strideLift*active)
    let flat=ry(s*9)*rx(-90)
    let mark=vec3(s*0.30,0,ankleZ)+(flat*toeEdge.shift).translationPart
    let bearing=boot.plantOffset(toeEdge,mark)
    let spread=active*0.44*pulse(f,94,101,108)+s*bearing[0]*phase(f,76,88)*(1-step*active)+0.41*step*active
    # Clear the lip of a soft footprint during the swing.
    let swingHeight=active*strideLift*(0.43+soleDepth)
    let legOffset=moveBy(s*spread-sway[0],swingHeight+coil,active*step*1.24-sway[2])
    var h=legOffset*take.rigidPose(side.sided("femur"),t)
    let fold=if catching:17*pulse(f,81,89,104) else:0'f32
    let bend=if side==port: -19*pulse(f,83,97,117)-fold else: -4*pulse(f,91,104,117)
    let k=legOffset*take.rigidPose(side.sided("shin"),t)*moveBy(0,0,0.81)*rx(bend)*moveBy(0,0,-0.81)
    # A sliding hip bearing turns the femur around the solved knee.
    # Keep its shell rigid as the socket-to-socket span changes.
    if f>110:
      let knee=h.at(0,0,-0.81)
      let hip=h.at(0,0,0.81)+(sway-vec3(0,swingHeight+coil,active*step*1.24))*
        phase(f,110,138)-vec3(s*(0.18+0.11*active*step)*phase(f,120,145),0,0)
      let axis=unit(hip-knee)
      h=strutFrame(knee,knee+axis)*rx(-90)*moveBy(0,0,0.81)
    var l:Limb
    l.thigh=h
    l.shin=k
    let ankle=k.at(0,0,-0.77)
    l.foot=ankle.shift*boot
    if catching:
      # The shoe tips forward on its extending rams. Preserve the toe
      # of the underlying roll so this cannot change the root height.
      let flat=phase(f,77,88)*0.90+0.1*phase(f,88,103)
      let swing=ankle.shift*ry(s*9*flat)*rx(-90*flat)
      l.foot=shift((l.foot*toeEdge.shift).translationPart-(swing*toeEdge.shift).translationPart)*swing

    l.wheels[1]=h*moveBy(s*(0.879+0.193*up),-0.532,-0.67+0.17*up)
    l.wheels[2]=k*moveBy(s*(0.879+0.193*up),-0.532,-0.55+0.13*up+0.15*(1-active)*pulse(f,93,103,116))
    let socket=shoulderOffset(f,side)
    let reach=if side==port:f-5 else:f+2
    let packed=1-phase(reach,43,65)
    let shoulder=vec3(s*(1.798-0.258*packed+0.152*open+0.53*pulse(reach,54,77,101)+0.19*(1-active)*pulse(f,76,84,96)+0.234*pulse(reach,91,105,130)+0.156*pulse(reach,168,191,219)+0.14*active*pulse(f,140,154,175)),0.525-0.065*open,-0.46*(1-phase(reach,57,66))-0.119*pulse(reach,40,55,67))+socket
    let fan= -22*(1-active)*pulse(f,82,99,120)+74*pulse(reach,53,82,128)+17*up+2*(1-active)*phase(f,214,233)+12*pulse(f,113,127,154)+9*sink
    let lag=if side==port:4'f32 else:0'f32
    let follow=10*pulse(f-lag,72,99,119)-6*pulse(f-lag,119,127,146)
    let swing= 15*active*pulse(f,142,163,181)-25*active*pulse(f,90,107,126)+s*(if side==port:10'f32 else:21'f32)*pulse(f,148,189,229)+10*pulse(f,190,204,219)
    let extend=if loose:active*pulse(f,91,95,102) else:0'f32
    let carrier=moveBy(0.13*extend,-0.21*extend,0)*result.cab*shoulder.shift*ry(s*26*pulse(reach,69,91,121))*rx(swing)*rz(s*(fan+follow))*moveBy(-s*1.65,0,-1.56)
    l.arm=carrier*take.rigidPose(side.sided("arm"),t)
    l.fore=carrier*take.rigidPose(side.sided("gauntlet"),t)
    l.fist=l.fore*moveBy(0,0,-0.80-0.23*open)*ry(-s*(14*up+12*sink))
    # Capture the hubs behind the rising cab. Once seated they follow
    # its rotation and recoil as a single assembly.
    let seat=phase(f,104,117)
    let dock=result.cab.at(s*1.25,-0.08,-1.35)
    l.wheels[0]=lerp(frontAxle(side,f),dock,seat).shift*cabRotation(seat)
    if catching:
      # Clear the outside of the ankle, tuck the hub behind it.
      l.wheels[2]=moveBy(-0.97*pulse(f,76,83,93)-0.17*pulse(f,79,88,107),0,0)*l.wheels[2]
    var shoe:GroundStop
    for j in 1..2:shoe.treadStop("tire",l.wheels[j],tireR,0.46)
    shoe.soleStop("sole",l.foot*moveBy(0,-0.29,-0.55),soleSize)
    # Seat each leg on its own wheel or edge before solving the shared keel.
    # A boot in flight cannot pull the other one out of the bed.
    let track= -2.94-l.wheels[2].translationPart[2]
    let pin=bearing[2]-ankle[2]-active*rearSetback
    pins[side]=vec3(0,roll.clearance-shoe.lowest,track+(pin-track)*roll.approach)
    result.sides[side]=l
  # Once both heels seat, the port foot holds while the other strides.
  if int64(t)>=int64(gather[starboard].heel):
    pins[starboard]=pins[port]-vec3(0,0,rearSetback*(1-step))
  let share=0.5+0.45*phase(f,106,120)+0.05*phase(f,120,169)
  let crouch=0.30*pulse(f,81,90,99)+0.516*pulse(f,88,97,105)+0.26*pulse(f,96,103,111)
  let centre=lerp(pins[starboard],pins[port],share)-vec3(0,crouch,0)
  for side in RigSide:
    var l=result.sides[side]
    let delta=(pins[side]-centre).shift
    var pad=delta
    if loose and side==port:
      # The body follows the landing. Cancel both that follow-through
      # and residual yaw at the pad while the heel is still rolling down.
      let sweep=phase(f,81,89)
      let reach=reachStep*sweep-vec3(0.72*pulse(f,78,84,89),0,0)
      let origin=vec3(sway[0],0,centre[2])
      let lift=rightCatch.rollAt(t).clearance-gather[port].rollAt(t).clearance
      pad=shift(vec3(0,lift,0)-origin-travel)*yaw(radians(toGo*sweep))*shift(origin+reach)*delta
    l.thigh=delta*l.thigh
    l.shin=delta*l.shin
    l.foot=pad*l.foot
    for j in 1..2:l.wheels[j]=delta*l.wheels[j]
    for j,w in l.wheels:
      result.support.treadStop(side.sided("wheel" & $j),w,tireR,0.46)
    result.support.soleStop(side.sided("sole"),l.foot*moveBy(0,-0.29,-0.55),soleSize)
    result.sides[side]=l
  result.body=moveBy(sway[0],result.support.seatOnGround(-soleDepth),run+centre[2])

  if loose:result.body=shift(travel)*result.body
  # Turn the entire assembly before fitting the world-space bearing.
  # Once the right boot has caught the swing, keep that heading through the step.
  let turn=yaw(radians(skid.angle))
  if loose:result.body=moveBy(0,0,run)*turn*moveBy(0,0,-run)*result.body
  if result.brace.engaged>0:
    var l=result.sides[starboard]
    let root=l.arm.at(0,0,0.65)
    let elbow=l.arm.at(0,0,-0.65)
    let mark=outrigger.mark+grip.targetOffset-vec3(0,palmDepth,0)
    let pin=(yaw(radians(-skid.angle))*(mark-result.body.translationPart).shift).translationPart
    let fitted=result.brace.fitBrace(l.arm,l.fore,l.fist,root,elbow,
      root+vec3(2.2,0.34,-0.64),pin.shift*yaw(radians(grip.heading-skid.angle))*ry(-104),vec3(0.59,0.32,0.16))
    l.arm=fitted.upper
    l.fore=fitted.lower
    l.fist=fitted.pad
    result.sides[starboard]=l

  if f<67 and not closing:result.ride(f,loose)
