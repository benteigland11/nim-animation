## Solve a folding assembly against a level floor from its moving support shapes.
import std/math
import ./rigid
export rigid

type
  GroundStop* = object
    active*:bool
    lowest*:float32
    part*:string

func record(s:var GroundStop,name:string,h:float32) =
  if name.len==0 or not isFinite(h):raise newException(ValueError,"Invalid ground stop")
  if not s.active or h<s.lowest:s=GroundStop(active:true,part:name,lowest:h)

func treadStop*(s:var GroundStop,name:string,p:Pose,radius,width:float32) =
  ## Local X is axle. Project the full oriented cylinder onto world Y.
  if not(radius>0 and width>0):raise newException(ValueError,"Invalid wheel")
  let c=p.cols
  s.record(name,c[3][1]-abs(c[0][1])*width/2-radius*hypot(c[1][1],c[2][1]))

func soleStop*(s:var GroundStop,name:string,p:Pose,size:Vec3) =
  ## Full dimensions about local origin. Exact for a rotating box.
  if not isFinite(size) or min(size)<=0:raise newException(ValueError,"Invalid sole")
  var h=p.translationPart[1]
  for i in 0..2:h-=abs(p.cols[i][1])*size[i]*0.5
  s.record(name,h)

func seatOnGround*(s:GroundStop,floor=0'f32):float32 =
  if not s.active:raise newException(ValueError,"No support geometry")
  if not isFinite(floor):raise newException(ValueError,"Invalid floor height")
  floor-s.lowest

func plantOffset*(mount:Pose,contact,mark:Vec3):Vec3 =
  ## Horizontal translation to roll a moving mount about a local contact.
  ## Supply the mark in the mount's parent space. GroundStop owns height.
  let point=mount.apply(localPoint(contact[0],contact[1],contact[2])).rawVec3
  let d=mark-point
  if not isFinite(d):raise newException(ValueError,"Invalid plant offset")
  vec3(d[0],0,d[2])

func strutFrame*(a,b:Vec3):Pose =
  ## The local Y span [0,1] runs from socket to socket, with no radial stretch.
  let d=b-a
  let y=unit(d)
  let hint=if abs(y[2])<0.95:vec3(0,0,1) else:vec3(1,0,0)
  let x=unit(cross(y,hint))
  let z=cross(x,y)
  result=moveBy(a[0],a[1],a[2])
  for j in 0..2:
    result.cols[0][j]=x[j]
    result.cols[1][j]=d[j]
    result.cols[2][j]=z[j]

import ../../cg/modeling_capture_balance_nim/src/capture_balance_lib

type
  LoadTransfer* = object
    height:float64
    before,support,after:Plane
    lift,land:Tick
  TransferSample* = object
    centre*,speed*,pressure*:Vec3  ## Horizontal position, velocity and centre of pressure.

func loadTransfer*(height:float32,before,support,after:Vec3,lift,land:Tick):LoadTransfer =
  ## One supported stride. +Y up, prescribed floor pressure points in metres.
  if height<=0 or not isFinite(height) or not isFinite(before) or
     not isFinite(support) or not isFinite(after) or int64(lift)>=int64(land):
    raise newException(ValueError,"Invalid supported stride")
  # Marks are read to the micrometre, so -1.02 is -1.02 in any Nim. 2.4 rounds it to
  # float32 while compiling, 2.2 did not, and a fight started from the difference goes another way.
  func near(x:float32):float64=round(x.float64*1e6)/1e6
  func floor(v:Vec3):Plane=[near(v[0]),near(v[2])]
  LoadTransfer(height:near(height),before:floor(before),support:floor(support),
               after:floor(after),lift:lift,land:land)

func transferAt*(plan:LoadTransfer,t:Tick):TransferSample =
  ## Bounded linear inverted pendulum response to two pressure steps.
  ## Analytic approach and departure avoid unstable forward integration drift.
  if plan.height<=0:raise newException(ValueError,"Uninitialized support transfer")
  let w=sqrt(9.81/plan.height)
  let a=(int64(t).float64-int64(plan.lift).float64)/48000
  let b=(int64(t).float64-int64(plan.land).float64)/48000
  let pivot=if a<0:plan.before elif b<0:plan.support else:plan.after
  var state:PendulumState
  for i in 0..1:
    state.position[i]=plan.before[i]
    for (time,delta) in [(a,plan.support[i]-plan.before[i]),(b,plan.after[i]-plan.support[i])]:
      let tail=0.5*exp(-w*abs(time))
      state.position[i]+=delta*(if time<0:tail else:1-tail)
      state.velocity[i]+=delta*w*tail
  func horizontal(p:Plane):Vec3=vec3(p[0].float32,0,p[1].float32)
  TransferSample(centre:horizontal(state.position),speed:horizontal(state.velocity),pressure:horizontal(pivot))

from ../mesh/rig import solveTwoLinkIk, quatFromAxisAngle, quatToAffine
from ./motion import Track, track, cue, hold, smooth, linear, at
from ./surface import smoothstep

type
  RollIn* = object
    ## Independent swing, toe catch and heel seat on a single source clock.
    lift,apex,turn:Tick
    toe*,heel*:Tick
    height:float32
  RollSample* = object
    approach*,turn*,clearance*:float32

func rollIn*(lift,apex,turn,toe,heel:Tick,height:float32):RollIn =
  ## Rotation can begin before or after the apex. Pin the toe through
  ## the remaining rotation and use the two marks for separate impacts.
  if not (int64(lift)<int64(apex) and int64(apex)<int64(toe) and
          int64(lift)<=int64(turn) and int64(turn)<int64(toe) and
          int64(toe)<int64(heel) and isFinite(height) and height>0):
    raise newException(ValueError,"Invalid rolling contact")
  RollIn(lift:lift,apex:apex,turn:turn,toe:toe,heel:heel,height:height)

func rollAt*(plan:RollIn,t:Tick):RollSample =
  if plan.height<=0:raise newException(ValueError,"Uninitialized rolling contact")
  template ease(a,b:Tick):float32 =
    smoothstep(0,float32(int64(b)-int64(a)),float32(int64(t)-int64(a)))
  result.approach=ease(plan.lift,plan.toe)
  result.turn=ease(plan.turn,plan.heel)
  result.clearance=plan.height*(ease(plan.lift,plan.apex)-ease(plan.apex,plan.toe))

type
  GroundBrace* = object
    mark*:Vec3                  ## Stationary end bearing, in world metres
    touch*,release*:Tick
    weight,reach:Track[float32]
  BraceSample* = object
    engaged*,load*:float32
    planted*:bool
  BracedLinks* = object
    upper*,lower*,pad*:Pose
    error*:float32

func groundBrace*(mark:Vec3,start,touch,compress,release,free:Tick):GroundBrace =
  ## One contact drives a fixed pad, suspension response and onset cues.
  ## Load is an authored fraction, not a measured ground reaction force.
  if not isFinite(mark):raise newException(ValueError,"Nonfinite brace mark")
  template key(t:Tick,v:float32,curve:untyped):untyped =
    cue(seconds(int64(t).float32/48000),float32(v),curve)
  result.mark=mark
  result.touch=touch
  result.release=release
  result.reach=track(key(start,0,smooth),key(touch,1,hold),key(release,1,smooth),key(free,0,smooth))
  result.weight=track(key(touch,0,linear),key(compress,1,smooth),key(release,0,smooth))

func braceAt*(plan:GroundBrace,t:Tick):BraceSample =
  BraceSample(engaged:plan.reach.at(t),load:plan.weight.at(t),
    planted:int64(t)>=int64(plan.touch) and int64(t)<=int64(plan.release))

func swingTo(a,b:Vec3,u:float32):Pose =
  let x=unit(a)
  let y=unit(b)
  let axis=cross(x,y)
  let turn=arctan2(length(axis),dot(x,y))
  let normal=if length(axis)>1e-6:axis
             else:cross(x,if abs(x[0])<0.85:vec3(1,0,0) else:vec3(0,0,1))
  quatToAffine[Local,Local](quatFromAxisAngle(normal,turn*u).value)

func fitBrace*(state:BraceSample,upper,lower,pad:Pose,root,elbow,pole:Vec3,
               goal:Pose,arc=vec3(0,0,0)):BracedLinks =
  ## All inputs in one rigid frame. Preserve the live link lengths and
  ## rig roll. Return any reach shortfall instead of stretching the metal.
  let u=state.engaged
  if u==0:return BracedLinks(upper:upper,lower:lower,pad:pad)
  let wrist=pad.translationPart
  template shift(p:Vec3):Pose=moveBy(p[0],p[1],p[2])
  func axis(p:Pose,i:int):Vec3 = vec3(p.cols[i][0],p.cols[i][1],p.cols[i][2])
  let target=wrist+(goal.translationPart-wrist)*u+arc*(4*u*(1-u))
  let steer=smoothstep(0,0.38,u)
  let ik=solveTwoLinkIk(root,target,pole,length(elbow-root),length(wrist-elbow))
  if ik.issues.len>0:raise newException(ValueError,ik.issues[0].message)
  let joint=ik.value.elbowPos
  let r1=swingTo(elbow-root,joint-root,steer)
  let r2=swingTo(wrist-elbow,ik.value.endPos-joint,steer)
  result.upper=shift(root)*r1*shift(-root)*upper
  let mid=(shift(root)*r1*shift(elbow-root)).translationPart
  result.lower=shift(mid)*r2*shift(-elbow)*lower
  let tip=(shift(mid)*r2*shift(wrist-elbow)).translationPart
  let orient=smoothstep(0,0.84,u)
  let flat=swingTo(axis(pad,1),axis(goal,1),1)*shift(-wrist)*pad
  let face=swingTo(axis(flat,0),axis(goal,0),orient)
  let lowerPalm=swingTo(axis(pad,1),axis(goal,1),orient)
  result.pad=shift(tip)*face*lowerPalm*shift(-wrist)*pad
  result.error=length(tip-goal.translationPart)

type
  BrakeRun* = object
    speed*,curvature*:float32
    start,stop,ramp:Tick
    straight:float32
  RoadSample* = object
    remaining*,speed*,pressure*,heading*:float32
    rear*:Vec3

func brakeRun*(speed:float32,start,stop,ramp:Tick,curvature=0'f32,straight=0'f32):BrakeRun =
  ## +Z approach ending at the origin. Curvature in inverse metres, then
  ## a straight runout. Ramp is the duration of EACH brake pressure edge.
  if not (isFinite(speed) and speed>0 and isFinite(curvature) and
      isFinite(straight) and straight>=0 and int64(ramp)>0 and
      int64(stop)-int64(start)>=2*int64(ramp)):
    raise newException(ValueError,"Invalid brake speed, timing or road")
  BrakeRun(speed:speed,start:start,stop:stop,ramp:ramp,curvature:curvature,straight:straight)

func followRoad(run:BrakeRun,resultRoad:var RoadSample) =
  let curve=max(0'f32,resultRoad.remaining-run.straight)
  resultRoad.heading= -curve*run.curvature
  if resultRoad.heading==0:
    resultRoad.rear=vec3(0,0,-resultRoad.remaining)
  else:
    let s=sin(resultRoad.heading/2)
    resultRoad.rear=vec3(2*s*s/run.curvature,0,sin(resultRoad.heading)/run.curvature-run.straight)

func roadAt*(run:BrakeRun,t:Tick):RoadSample =
  ## Integrate a trapezoidal deceleration backwards from rest. A tire,
  ## contact emitter and engine can all sample the same continuous stop.
  if int64(t)>=int64(run.stop):return
  let duration=(int64(run.stop)-int64(run.start)).float64/48000
  let ramp=int64(run.ramp).float64/48000
  let left=(int64(run.stop)-int64(t)).float64/48000
  let v=run.speed.float64
  let a=v/(duration-ramp)
  let edge=clamp(min(left,duration-left),0.0,ramp)
  result.pressure=float32(edge/ramp)
  if left>=duration-ramp:
    result.speed=float32(v-a*edge*edge/(2*ramp))
    result.remaining=float32(v*(left-duration/2)+a*edge*edge*edge/(6*ramp))
  elif left<ramp:
    result.speed=float32(a*left*left/(2*ramp))
    result.remaining=float32(a*left*left*left/(6*ramp))
  else:
    result.speed=float32(a*(left-ramp/2))
    result.remaining=float32(a*(left*(left-ramp)/2+ramp*ramp/6))
  run.followRoad(result)

func wheelTravel*(sample:RoadSample,lateral:float32):float32 =
  ## Rolling distance relative to arrival, accounting for inner/outer radii.
  -sample.remaining-lateral*sample.heading

type
  SkidBrake* = object
    wheels,contact:BrakeRun
    lever,share,inertiaPerMass:float32
    reaction:Tick
  SkidSample* = object
    road*:RoadSample
    slip*,drag*,angle*,rate*:float32

func skidBrake*(approach:BrakeRun,touch,stop,ramp,reaction:Tick,
                entrySpeed,arm,radiusOfGyration,share:float32):SkidBrake =
  ## Split longitudinal braking between the approach and an off-axis pad.
  ## The pad takes 'share' of the final impulse. A delayed, opposing
  ## ground couple arrests yaw. All times are on the same playback clock.
  if not (entrySpeed>0 and entrySpeed<approach.speed and share in 0'f32..1'f32 and
      radiusOfGyration>0 and isFinite(arm) and isFinite(radiusOfGyration) and
      int64(approach.stop)<=int64(touch) and int64(reaction)>=0):
    raise newException(ValueError,"Invalid skid timing, speed, lever or inertia")
  result.wheels=approach
  result.wheels.speed-=entrySpeed
  result.contact=brakeRun(entrySpeed,touch,stop,ramp)
  result.reaction=reaction
  result.lever=arm
  result.share=share
  result.inertiaPerMass=radiusOfGyration*radiusOfGyration
  if result.contact.roadAt(touch).remaining>approach.straight and approach.curvature!=0:
    raise newException(ValueError,"Skid must finish on the straight")

func skidAt*(plan:SkidBrake,t:Tick):SkidSample =
  ## +X contact against +Z travel gives positive yaw. Integrate r × F / I
  ## using the same brake integral twice, offset by the tire response time.
  ## The two torques cancel at rest, leaving a change in heading.
  let pad=plan.contact.roadAt(t)
  result.road=plan.wheels.roadAt(t)
  result.road.speed+=pad.speed
  result.road.remaining+=pad.remaining
  result.road.pressure+=pad.pressure*(1-plan.share)
  plan.wheels.followRoad(result.road)
  if int64(t)<int64(plan.contact.start):
    result.slip=result.road.remaining
    return
  result.slip=pad.remaining
  let back=plan.contact.roadAt(Tick(int64(t)-int64(plan.reaction)))
  let k=plan.lever*plan.share/plan.inertiaPerMass
  let delay=int64(plan.reaction).float32/48000
  result.angle=k*(plan.contact.speed*delay+pad.remaining-back.remaining)
  result.rate=k*(back.speed-pad.speed)
  let span=int64(plan.contact.stop)-int64(plan.contact.start)-int64(plan.contact.ramp)
  result.drag=plan.share*pad.pressure*plan.contact.speed*48000/span.float32

type
  SkidCatch* = object
    brake:SkidBrake
    grip:BrakeRun
    offset:Vec3
    turn:float32
  CatchSample* = object
    chassis*:SkidSample
    targetOffset*,velocity*:Vec3
    heading*:float32

func skidCatch*(brake:SkidBrake,lock,ramp:Tick,mark:Vec3,turn:float32):SkidCatch =
  ## A sliding pad decelerates ahead of the chassis. Turn its final
  ## socket about the rig origin, then pin it while the rear swings past.
  if int64(lock)>int64(brake.contact.stop) or not (isFinite(mark) and isFinite(turn)):
    raise newException(ValueError,"Expected a finite catch before the chassis stops")
  result.brake=brake
  result.grip=brakeRun(brake.contact.speed,brake.contact.start,lock,ramp)
  result.turn=turn
  result.offset=(yaw(radians(turn))*moveBy(mark[0],0,mark[2])).translationPart-
                vec3(mark[0],0,mark[2])

func catchAt*(plan:SkidCatch,t:Tick):CatchSample =
  ## Offset from the authored brace mark, in world metres. Match the
  ## chassis exactly on approach. Carry lateral motion along a smooth arc.
  result.chassis=plan.brake.skidAt(t)
  let touch=plan.grip.start
  if int64(t)<int64(touch):
    result.targetOffset=vec3(0,0,-result.chassis.road.remaining)
    result.velocity=vec3(0,0,result.chassis.road.speed)
    return
  let grip=plan.grip.roadAt(t)
  let span=plan.grip.roadAt(touch).remaining
  let gap=plan.brake.contact.roadAt(touch).remaining-span
  let u=clamp(1-grip.remaining/span,0'f32,1'f32)
  let arc=plan.offset+vec3(0,0,gap)
  result.targetOffset=arc*(u*u*(3-2*u))-vec3(0,0,gap+grip.remaining)
  result.velocity=arc*(6*u*(1-u)*grip.speed/span)+vec3(0,0,grip.speed)
  result.heading=plan.turn*u*u*(3-2*u)

type
  TurnCatch* = object
    ## Let the wheels shed part of the yaw, then brake on a landing foot.
    start,toe,seat:Tick
    angle,rate,carry:float32
  TurnSample* = object
    angle*,rate*,remaining*:float32  ## radians, radians/s, radians to rest

func turnCatch*(brake:SkidBrake,start,toe,seat:Tick,carry:float32):TurnCatch =
  ## carry is the fraction of angular velocity still present at toe strike.
  ## Take over from the tire couple while the vehicle is still rotating.
  if not (int64(start)>=int64(brake.contact.start) and
          int64(toe)>=int64(brake.contact.stop) and int64(start)<int64(toe) and
          int64(toe)<int64(seat) and carry in 0'f32..1'f32):
    raise newException(ValueError,"Invalid yaw handoff, toe strike or arrest")
  let entry=brake.skidAt(start)
  TurnCatch(start:start,toe:toe,seat:seat,angle:entry.angle,rate:entry.rate,carry:carry)

func turnAt*(plan:TurnCatch,t:Tick,skid:SkidSample):TurnSample =
  ## Integrate the fading tire resistance and then a smooth boot arrest.
  ## Pre-rotate a planted assembly by remaining to hold the final world mark.
  let a=(int64(plan.toe)-int64(plan.start)).float32/48000
  let b=(int64(plan.seat)-int64(plan.toe)).float32/48000
  if a<=0 or b<=0:raise newException(ValueError,"Uninitialized turn catch")
  let speed=plan.rate*plan.carry
  let strike=plan.angle+a*(speed+(plan.rate-speed)/3)
  let finish=strike+b*speed/2
  if int64(t)<int64(plan.start):
    result.angle=skid.angle
    result.rate=skid.rate
  elif int64(t)<int64(plan.toe):
    let u=(int64(plan.toe)-int64(t)).float32/(48000*a)
    result.rate=speed+(plan.rate-speed)*u*u
    result.angle=strike-a*u*(speed+(plan.rate-speed)*u*u/3)
  else:
    let u=min(1'f32,(int64(t)-int64(plan.toe)).float32/(48000*b))
    result.rate=speed*(1-u*u*(3-2*u))
    result.angle=strike+b*speed*u*(1-u*u*(1-u/2))
  result.remaining=finish-result.angle

proc verifyHandoff(grip:SkidCatch,turn:TurnCatch,release:Tick,
                   minEntry,minCarry:float32) {.compileTime.} =
  if not (minEntry>0 and minEntry<=1 and minCarry>0 and minCarry<=1):
    raise newException(ValueError,"Expected positive entry and carry fractions up to one")
  let brake=grip.brake
  let speed=brake.wheels.speed+brake.contact.speed
  let strike=brake.skidAt(grip.grip.start)
  # Allow for float32 rounding when the entry sits exactly on the limit.
  if not (speed>0 and strike.road.speed>=minEntry*speed*(1-1e-5'f32)):
    raise newException(ValueError,"Ground contact too late. Required approach fraction " & $minEntry)
  let lock=brake.skidAt(turn.start)
  if int64(grip.grip.stop)!=int64(turn.start) or lock.road.speed<=0 or
      lock.angle!=turn.angle or lock.rate!=turn.rate:
    raise newException(ValueError,"Start the turn at grip lock on the same moving chassis")
  if int64(turn.toe)>=int64(release):
    raise newException(ValueError,"Plant the leading toe before the previous support releases")
  let strikeRate=turn.turnAt(turn.toe,brake.skidAt(turn.toe)).rate
  if not (abs(lock.rate)>0 and abs(strikeRate)>=minCarry*abs(lock.rate)*(1-1e-5'f32)):
    raise newException(ValueError,"Insufficient angular velocity at toe strike. Required fraction " & $minCarry)

template checkHandoff*(grip,turn,release,minEntry,minCarry:untyped) =
  ## Compile-time hand-to-boot transfer on one clock. Fractions are
  ## speed at touch / approach speed and yaw rate at toe / rate at lock.
  static:
    verifyHandoff(grip,turn,release,minEntry,minCarry)

type VaultDrive* = object
  ## Reduced vertical motion of a supported mass. Time is physical seconds.
  push*,flight*,rise*,releaseSpeed*,impactSpeed*:float32
  mass,omega,decay,wd:float32

func vaultDrive*(mass,thrustTime,flightTime,stanceRise,spring,damping:float32):VaultDrive =
  ## A triangular ground force falls to zero at release. Integral of F/m-g
  ## determines stroke and speed. Solve the impulse for the target stance.
  const g=9.81'f32
  for value in [mass,thrustTime,flightTime,spring,damping]:
    if not isFinite(value) or value<=0:raise newException(ValueError,"Invalid vault parameters")
  if not isFinite(stanceRise):raise newException(ValueError,"Invalid stance height")
  let decay=damping/(2*mass)
  let w2=spring/mass
  if decay*decay>=w2:raise newException(ValueError,"Expected underdamped suspension")
  let v=(stanceRise+0.5*g*flightTime*flightTime-g*thrustTime*thrustTime/6)/
    (flightTime+2*thrustTime/3)
  if v<=0 or v>=g*flightTime:raise newException(ValueError,"Vault must rise and descend")
  VaultDrive(push:thrustTime,flight:flightTime,mass:mass,releaseSpeed:v,
    impactSpeed:g*flightTime-v,rise:2*v*thrustTime/3+g*thrustTime*thrustTime/6,
    omega:sqrt(w2),decay:decay,wd:sqrt(w2-decay*decay))

func thrustAt*(v:VaultDrive,t:float32):tuple[height,speed,newtons:float32] =
  ## Integrate the two rolling supports as a single force.
  let u=clamp(t/v.push,0'f32,1'f32)
  let impulse=v.releaseSpeed+9.81'f32*v.push
  let dt=u*v.push
  (dt*(impulse*u*(1-u/3)-4.905*dt),impulse*u*(2-u)-9.81*dt,
    2*v.mass*impulse*(1-u)/v.push)

func flightAt*(v:VaultDrive,t:float32):float32 =
  let dt=clamp(t,0'f32,v.flight)
  v.rise+dt*(v.releaseSpeed-4.905*dt)

func compressionAt*(v:VaultDrive,t:float32):float32 =
  ## Travel relative to the loaded equilibrium, including rebound.
  if t<=0:return 0
  v.impactSpeed*exp(-v.decay*t)*sin(v.wd*t)/v.wd

func bottomOutAt*(v:VaultDrive):float32 =
  ## First compression maximum, measured in seconds after ground contact.
  arctan2(v.wd,v.decay)/v.wd
