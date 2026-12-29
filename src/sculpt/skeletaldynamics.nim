## Reduced actor dynamics. Directed shoe paths close the lower chains.
## All moments are Nm, distances metres, forces N and angles radians.
import std/[math,macros]
import ./procession, ./motorscore
import ../../cg/modeling_articulated_pair_nim/src/articulated_pair_lib
import ../../cg/modeling_capture_balance_nim/src/capture_balance_lib
export procession, motorscore

type
  MotionIntent* = proc(t:Tick):WalkBeat {.closure,noSideEffect.}
  HandForces* = array[2,Vec3] # right and left in actor space, +Y up, +Z forward
  Resistance* = proc(t:Tick):HandForces {.closure,noSideEffect.}
  GroundDrive = object
    friction,omega,accept:float64
  DriveSettings* = object
    ground:GroundDrive
    effort*,legs*:Effort
    changeAt:int64
    nextLegs:Effort
    mass*,armDrive*:float64
    resistance*:Resistance
    balance*:float64
    reactive*:bool
  JointMotion* = object
    angle*,speed*:float64
    pulls*:PullPair
  MotorFrame* = object
    axes*:array[AxisId,JointMotion]
    height*,speed*:float64
    normal*:array[2,float64]
    # Floor coordinates are world X,Z. Vertical dynamics use rig metres.
    travel,velocity,shear:Plane
    grounded:bool
    fingers:array[2,array[5,float32]]
    wrists:array[2,PairVector] # relative angle, rad/s
    girdle:array[2,Vec3] # lift, protraction and rotation on the mechanical clock
    force*:HandForces
    unbalancedNm*:float64
    reachStop*:bool
  SkeletalTake* = ref object
    samples:seq[MotorFrame]
    target:MotionIntent
    style:WalkStyle
    ticks:int
  ToeStrike* = object
    at*:Tick
    left*:bool
    point*:Point[World]
    impulse*:float32  ## Vertical impulse in N s during initial toe contact.

const
  gravity=9.81
  shoulders=[shoulderR,shoulderL]
  elbows=[elbowR,elbowL]
  hips=[hipR,hipL]
  knees=[kneeR,kneeL]

func driveSettings*(effort=effort(),legs=effort(rise=0.009,release=0.012),
    mass=73.0,resistance:Resistance=nil,balance=1.0,armDrive=1.0,reactive=false):DriveSettings =
  ## Mass in kg. Balance gain controls lateral transfer in double support.
  if not (mass in 35.0..160.0 and balance in 0.0..1.0 and armDrive in 0.0..1.0 and effort.rise>0 and legs.rise>0):
    raise newException(ValueError,"Invalid motor settings")
  DriveSettings(effort:effort,legs:legs,mass:mass,resistance:resistance,balance:balance,armDrive:armDrive,reactive:reactive)

func withGroundReaction*(cfg:DriveSettings,friction=0.70,trackingHz=2.25,
                         acceptance=0.065):DriveSettings =
  ## Offline, level floor. Track the choreographed path using bounded
  ## traction. Acceptance is the time in seconds to fully load a shoe.
  ## Bind as a const to check the contact material before the bake.
  if not (cfg.mass>0 and friction in 0.0..1.5 and trackingHz in 1.0..6.0 and
          acceptance in 0.01..0.12) or cfg.reactive or cfg.resistance!=nil:
    raise newException(ValueError,"Expected planned unassisted steps and a valid floor response")
  result=cfg
  result.ground=GroundDrive(friction:friction,omega:2*PI*trackingHz,accept:acceptance)

func withLegEffort*(cfg:DriveSettings,onset:Tick,legs:Effort):DriveSettings =
  ## Switch excitation parameters on the mechanical clock. Preserve active
  ## muscle tensions through the change, including during deterministic replay.
  if int64(onset)<0 or cfg.mass<=0:raise newException(ValueError,"Invalid effort change")
  result=cfg
  result.changeAt=int64(onset)
  result.nextLegs=effort(legs.strength,legs.brace,legs.rise,legs.release)

func integrateJoint*(joint:var JointMotion,m:MotorSpec,accel,dt:float64) =
  ## Semi-implicit Euler with inelastic joint stops.
  if not (abs(accel)<Inf and dt>0 and dt<=0.01):raise newException(ValueError,"Invalid integration")
  joint.speed+=accel*dt
  joint.angle+=joint.speed*dt
  if joint.angle<m.limit.low:
    joint.angle=m.limit.low
    joint.speed=max(0.0,joint.speed)
  elif joint.angle>m.limit.high:
    joint.angle=m.limit.high
    joint.speed=min(0.0,joint.speed)

func goals(w:WalkBeat):array[AxisId,float64] =
  result[bow]=w.stance.incline
  result[twistAxis]=w.stance.turn
  result[bankAxis]=w.stance.bank
  for i,a in w.stance.arms:
    result[shoulders[i]]=a.swing
    result[elbows[i]]=0.24+a.bend+a.flexion
    let leg=w.gait.legs[i]
    let thigh=unit(leg.knee-leg.hip)
    let shin=unit(leg.ankle-leg.knee)
    result[hips[i]]=arctan2(thigh[2],-thigh[1])
    result[knees[i]]=arccos(clamp(dot(thigh,shin),-1'f32,1'f32))

func closeLegs(style:WalkStyle,w:var WalkBeat,height:float64):bool =
  let reach=style.thigh+style.shin
  var dy=height.float32-w.gait.pelvis[1]
  for leg in w.gait.legs:
    let d=leg.ankle-leg.hip
    let ceiling=sqrt(max(0'f32,reach*reach-d[0]*d[0]-d[2]*d[2]))+d[1]-0.0018
    if dy>ceiling:
      result=true
      dy=ceiling
  w.gait.pelvis[1]+=dy
  w.lift[1]+=dy
  for leg in w.gait.legs.mitems:
    # Preserve the original pole vector, including anatomical knee splay.
    let span=leg.ankle-leg.hip
    let pole=leg.knee-leg.hip
    let aim=pole-span*(dot(pole,span)/dot(span,span))
    leg.hip[1]+=dy
    leg.solveKnee(style.thigh,style.shin,aim)

const freeContact=[Inf,Inf]

func support(s:var MotorFrame,w:WalkBeat,style:WalkStyle,score:MotorScore,
             cfg:DriveSettings,desiredHeight,desiredSpeed,dt:float64,capacity:Plane) =
  let mass=cfg.mass
  let weight=mass*gravity
  let gain=score[kneeR].response
  # The geometric reach ceiling rises abruptly at toe release. Attenuate
  # its velocity feed-forward more on ascent so it cannot launch the hip.
  # The position error and damping on actual velocity retain full authority.
  let attenuate=if desiredSpeed>0:0.89 else:0.55
  let targetSpeed=desiredSpeed*(1-clamp(w.supportDrive.float64,0.0,1.0)*attenuate)
  let request=max(0.0,weight+mass*gain*(gain*(desiredHeight-s.height)+1.8*(targetSpeed-s.speed)))
  var posed=w
  s.reachStop=style.closeLegs(posed,s.height)
  if s.reachStop:
    s.height=posed.gait.pelvis[1]
    s.speed=min(0.0,s.speed)
  let q=posed.goals
  let sep=float64(w.gait.legs[1].ankle[0]-w.gait.legs[0].ankle[0])
  let share=w.gait.legs[1].support.float64
  # Lateral moment about the directed centre of pressure. Reduce the
  # available correction as a sole lifts, and never pull on the floor.
  var roll= -weight*0.16*sin(s.axes[bankAxis].angle)
  var vertical=0.0
  for i,f in s.force:
    roll+=f[0].float64*1.22-(2*i-1).float64*0.19*f[1].float64
    vertical+=f[1].float64
  let correction=if abs(sep)>0.02:roll/(weight*sep) else:0.0
  let left=clamp(share+cfg.balance*correction*4*share*(1-share),0.0,1.0)
  let b=style.shin.float64
  let a=style.thigh.float64
  for i,leg in posed.gait.legs:
    let part=if i==1:left else:1-left
    let delta=leg.hip-leg.ankle
    let y=delta[1].float64
    let z= -delta[2].float64
    let k=q[knees[i]]
    let dk= -y/(a*b*max(0.04,sin(k)))
    let dh= -z/(y*y+z*z)+b*(a*cos(k)+b)/(a*a+b*b+2*a*b*cos(k))*dk
    # Virtual work: F_y = tau_hip*dhip/dy + tau_knee*dknee/dy.
    # Minimum squared joint torque for the requested share of body weight.
    let factor=part*request/(dh*dh+dk*dk)
    var normal=0.0
    for j,id in [hips[i],knees[i]]:
      let jac=if j==0:dh else:dk
      var axis=s.axes[id]
      axis.speed=(q[id]-axis.angle)/dt
      axis.angle=q[id]
      axis.pulls=score[id].recruit(axis.pulls,q[id],jac*factor,dt,cfg.legs)
      s.axes[id]=axis
      normal+=axis.pulls.moment*jac
    s.normal[i]=if leg.toeDown or leg.heelDown:clamp(normal,0.0,capacity[i]) else:0.0
  let total=s.normal[0]+s.normal[1]
  s.unbalancedNm=roll-(s.normal[1]-total*share)*sep
  s.speed+=dt*((total+vertical)/mass-gravity)
  s.height+=s.speed*dt
  if s.height<0.45:raise newException(ValueError,"Insufficient leg support for standing rig")

func tipRate(pair:RodPair,q,v:PairVector):PairVector =
  # Jacobian projected on the two world axes of the motor plane.
  for j,axis in [[1.0,0.0],[0.0,1.0]]:
    let jac=pair.tipMoment(q,axis)
    result[j]=jac[0]*v[0]+jac[1]*v[1]

func stepWrist(state:PairVector,pair:RodPair,chain:SwingChain,
               q,v,nextQ,nextV:PairVector,dt:float64):PairVector =
  # Passive terminal link with a moving pivot. Integrate the angle
  # relative to the forearm so stretch and damping are local. Use the
  # realized motor velocities, including joint stops and resisted loads.
  let (omega,damping)=chain.wristResponse
  if omega==0:return
  let before=pair.tipRate(q,v)
  let after=pair.tipRate(nextQ,nextV)
  let angle=q[0]+q[1]+state[0]
  let tangent=((after[0]-before[0])*cos(angle)+(after[1]-before[1])*sin(angle))/dt
  let alpha=(nextV[0]+nextV[1]-v[0]-v[1])/dt
  # Effective pendulum length in metres for the palm and fingers.
  let torque= -(gravity*sin(angle)+tangent)/0.115-alpha
  let speed=(state[1]+dt*(torque-omega*omega*state[0]))/
    (1+dt*omega*(2*damping+dt*omega))
  let bend=state[0]+dt*speed
  result[0]=clamp(bend,-0.32,0.32)
  result[1]=if result[0]==bend:speed else:0.0

func advance(state:MotorFrame,w,prev:WalkBeat,style:WalkStyle,pair:RodPair,score:MotorScore,
             cfg:DriveSettings,load:HandForces,desiredHeight,desiredSpeed,dt:float64,capacity=freeContact):MotorFrame =
  result=state
  result.force=load
  for f in load:
    if not isFinite(f):raise newException(ValueError,"Invalid hand force")
  let target=w.goals
  let prior=prev.goals
  let e=cfg.effort
  template command(id:AxisId):float64 =
    block:
      let m=score[id]
      let r=m.response*(1+0.65*e.brace)
      let desired=clamp(target[id],m.limit.low.float64,m.limit.high.float64)
      let velocity=(target[id]-prior[id])/dt
      r*(r*(desired-state.axes[id].angle)+1.55*(velocity-state.axes[id].speed))
  result.support(w,style,score,cfg,desiredHeight,desiredSpeed,dt,capacity)
  var armEffort=e
  armEffort.strength*=cfg.armDrive
  var pitchLoad=0.0
  var twistLoad=0.0
  for i,force in load:
    let ids=[shoulders[i],elbows[i]]
    let q=[state.axes[ids[0]].angle,state.axes[ids[1]].angle]
    let v=[state.axes[ids[0]].speed,state.axes[ids[1]].speed]
    let sys=pair.equations(q,v)
    let request=sys.efforts([command(ids[0]),command(ids[1])])
    var applied=pair.tipMoment(q,[force[2].float64,force[1].float64])
    let tip=pair.tip(q)
    pitchLoad+=(0.48+tip[1])*force[2].float64-tip[0]*force[1].float64
    twistLoad+=tip[0]*force[0].float64-0.19*(2*i-1).float64*force[2].float64
    for j,id in ids:
      let pulls=score[id].recruit(state.axes[id].pulls,q[j],request[j],dt,armEffort)
      result.axes[id].pulls=pulls
      applied[j]+=pulls.moment-[0.55,0.13][j]*v[j]
    let acceleration=sys.acceleration(applied)
    for j,id in ids:result.axes[id].integrateJoint(score[id],acceleration[j],dt)
    # Follow the realized humerus and elbow, including recoil under load.
    # Separate first-order responses keep the inferior angle moving through
    # an arm reversal. Settle on the same clock used by contact and replay.
    let upper=result.axes[ids[0]]
    let lower=result.axes[ids[1]]
    result.wrists[i]=stepWrist(state.wrists[i],pair,w.chain,q,v,
      [upper.angle,lower.angle],[upper.speed,lower.speed],dt)
    if w.wristWeight>0:
      # A reduced free-hand response. Palm speed and wrist extension
      # recruit the digits in sequence, even if the feet are stationary.
      let joint=result.wrists[i]
      let closing=clamp(0.54-1.4*joint[0]-0.054*(upper.speed+lower.speed+joint[1]),0.12,0.96)
      for j,tau in [0.061,0.037,0.044,0.052,0.060]:
        let last=state.fingers[i][j].float64
        result.fingers[i][j]=(last+(closing-last)*(1-exp(-dt/tau))).float32
    let swing=sin(upper.angle)+0.12
    let fold=sin(lower.angle)-0.42
    let effort=upper.pulls.positive-upper.pulls.negative
    # A little velocity lead on lift keeps the shoulder from continuing
    # to rise after the upper arm has already started its return.
    let liftLead=0.0055*clamp(upper.speed,-3.0,3.0)
    let targets=[0.042*swing+0.014*fold+0.016*effort+liftLead,
                 0.102*swing+0.016*fold+0.011*effort,
                 0.24*swing+0.052*fold+0.16*w.stance.arms[i].outward.float64]
    for j,tau in [0.052,0.036,0.077]:
      let prior=state.girdle[i][j].float64
      result.girdle[i][j]=(prior+(targets[j]-prior)*(1-exp(-dt/tau))).float32
  for id in bow..twistAxis:
    let joint=state.axes[id]
    let inertia=[0.072,0.065,0.021][id.ord]*cfg.mass
    let bias=if id==twistAxis:0.0 else: -cfg.mass*gravity*0.16*sin(joint.angle)
    let outside=[pitchLoad,-result.unbalancedNm,twistLoad][id.ord]
    let pulls=score[id].recruit(joint.pulls,joint.angle,command(id)*inertia+bias,dt,e)
    result.axes[id].pulls=pulls
    result.axes[id].integrateJoint(score[id],(pulls.moment+outside-bias)/inertia-1.5*joint.speed,dt)

func planSupport(style:WalkStyle,target:MotionIntent,count,ticks:int):seq[float64] =
  # Greatest minorant with bounded downward acceleration. Convexify
  # height + g*t²/2 so an impending low ceiling can be reached under
  # gravity. Planning reads only authored marks, never future loads.
  let dt=ticks.float64/48000
  let curvature=0.5*gravity*0.58*dt*dt
  var hull:seq[int]
  var ceiling=newSeq[float64](count)
  var y=newSeq[float64](count)
  for i in 0..<count:
    let pose=target(Tick(i*ticks))
    let h=pose.gait.pelvis[1].float64
    ceiling[i]=Inf
    for leg in pose.gait.legs:
      let d=leg.ankle-leg.hip
      let reach=style.thigh+style.shin
      ceiling[i]=min(ceiling[i],h+sqrt(reach^2-d[0]^2-d[2]^2).float64+d[1].float64-0.004)
    y[i]=h+curvature*i.float64*i.float64
    while hull.len>=2:
      let a=hull[^2]
      let b=hull[^1]
      if (y[b]-y[a])*(i-b).float64<(y[i]-y[b])*(b-a).float64:break
      hull.setLen(hull.len-1)
    hull.add i
  for j in 1..<hull.len:
    let a=hull[j-1]
    let b=hull[j]
    for k in a+1..<b:y[k]=y[a]+(y[b]-y[a])*(k-a).float64/(b-a).float64
  for i,h in y.mpairs:h-=curvature*i.float64*i.float64
  # Round reversals over a fixed physical interval.
  let radius=3000 div ticks
  for pass in 0..1:
    var filtered=newSeq[float64](count)
    var sum=0.0
    for i in -radius..<count+radius:
      sum+=y[clamp(i,0,count-1)]
      if i>radius:sum-=y[max(0,i-2*radius-1)]
      if i>=radius:filtered[i-radius]=sum/float64(2*radius+1)
    y=move(filtered)
  # Leave room to brake before reaching a straight knee. Spread the
  # required reserve smoothly to both sides of a narrow clearance.
  var reserve=newSeq[float64](count)
  for i in 0..<count:
    if y[i]<=ceiling[i]:continue
    for j in max(0,i-3*radius)..min(count-1,i+3*radius):
      let x=(j-i).float64/(3*radius).float64
      reserve[j]=max(reserve[j],(y[i]-ceiling[i])*(1-x*x)^2)
  for i,h in y.mpairs:h-=reserve[i]
  y

type MotorStream* = object
  ## Value state. Trial a different target on a copy before committing a tick.
  frame:MotorFrame
  previous:WalkBeat
  pair:RodPair
  dt:float64
  count:int

func normalLoads*(stream:MotorStream):array[2,float64] =
  ## Realized right and left contact forces in newtons after the last step.
  stream.frame.normal

func motorStream*(style:WalkStyle,build:TorsoBuild,initial:WalkBeat,
                  cfg:DriveSettings,score=castMotors,ticks=100,
                  settleHeight=initial.gait.pelvis[1].float64):MotorStream =
  if ticks notin [25,50,100] or cfg.mass<=0 or style.thigh<=0 or cfg.ground.omega>0:
    raise newException(ValueError,"Invalid motor stream")
  discard score.checkedScore
  result.pair=rods(build.armLengths(style.grade),[cfg.mass*0.027,cfg.mass*0.021])
  result.previous=initial
  result.dt=ticks.float64/48000
  result.frame.height=initial.gait.pelvis[1]
  for id,x in initial.goals:result.frame.axes[id].angle=x
  for k in 0..<(24000 div ticks):
    result.frame=advance(result.frame,initial,initial,style,result.pair,score,cfg,
                         default(HandForces),settleHeight,0,result.dt)

func solveStep(s:var MotorStream,style:WalkStyle,w:WalkBeat,cfg:DriveSettings,
               score:MotorScore,load:HandForces,goal,before:float64,capacity=freeContact):MotorFrame =
  var active=cfg
  if cfg.nextLegs.rise>0 and int64(round(s.count.float64*s.dt*48000))>=cfg.changeAt:
    active.legs=cfg.nextLegs
  result=advance(s.frame,w,s.previous,style,s.pair,score,active,load,goal,(goal-before)/s.dt,s.dt,capacity)
  var pose=w
  if style.closeLegs(pose,result.height):
    result.height=pose.gait.pelvis[1]
    result.speed=min(0.0,result.speed)
    result.reachStop=true
  let solved=pose.goals
  for id in hipR..kneeL:
    if s.count>0:
      result.axes[id].speed=(solved[id]-s.frame.axes[id].angle)/s.dt
    result.axes[id].angle=solved[id]
    if solved[id]<score[id].limit.low or solved[id]>score[id].limit.high:
      raise newException(ValueError,"Leg limit " & $id & " at tick " & $int64(round(s.count.float64*s.dt*48000)))
  inc s.count
  s.frame=result
  s.previous=w

func floorPoint(p:Vec3):Plane = [p[0].float64,p[2].float64]

func floorCentre(w:WalkBeat):Plane =
  apply(w.placement,Point[Local](w.gait.pelvis)).rawVec3.floorPoint

func placeHips(w:var WalkBeat,position:Plane) =
  # Move the mass in world space while leaving both shoe mounts alone.
  let now=w.floorCentre
  let delta=vec3((position[0]-now[0]).float32,0,(position[1]-now[1]).float32)
  let shift=apply(inverse(w.placement).value,Direction[Local](delta)).rawVec3
  w.gait.pelvis=w.gait.pelvis+shift
  w.lift=w.lift+shift
  for leg in w.gait.legs.mitems:leg.hip=leg.hip+shift

func groundForces*(f:MotorFrame):array[2,Vec3] =
  ## Right and left ground reaction vectors in stage axes, newtons.
  ## Share traction by realized normal load, so each shoe stays inside
  ## its friction cone even during double support.
  let total=f.normal[0]+f.normal[1]
  if total<=0:return
  for i,n in f.normal:
    result[i]=vec3((f.shear[0]*n/total).float32,n.float32,(f.shear[1]*n/total).float32)

func poseFrom(style:WalkStyle,w:WalkBeat,frame:MotorFrame):WalkBeat =
  result=w
  if frame.grounded:result.placeHips(frame.travel)
  discard style.closeLegs(result,frame.height)
  # A ground-only bake preserves directed arm arcs, wrists and gaze.
  if frame.grounded:
    var total=0.0
    for i,leg in result.gait.legs.mpairs:
      leg.support=if leg.toeDown or leg.heelDown:frame.normal[i].float32 else:0
      total+=leg.support
    for leg in result.gait.legs.mitems:
      if total>0:leg.support/=total.float32
    return
  let before=result.stance
  result.stance.incline=frame.axes[bow].angle.float32
  result.stance.bank=frame.axes[bankAxis].angle.float32
  result.stance.turn=frame.axes[twistAxis].angle.float32
  let total=frame.normal[0]+frame.normal[1]
  for i,a in result.stance.arms.mpairs:
    result.digitFollow[i]=frame.fingers[i]
    result.wristPitch[i]=frame.wrists[i][0].float32
    result.stance.shoulders[i]=before.shoulders[i].followShoulder(frame.girdle[i])
    a.swing=frame.axes[shoulders[i]].angle.float32
    a.flexion=frame.axes[elbows[i]].angle.float32-0.24-a.bend
    if total>1e-6:result.gait.legs[i].support=(frame.normal[i]/total).float32
  result.lift=result.lift+(result.stance.shift-before.shift)
  result.lift[1]-=0.16*(result.stance.incline^2-before.incline^2)

func stepMotion*(s:var MotorStream,style:WalkStyle,w:WalkBeat,cfg:DriveSettings,
                 score=castMotors):WalkBeat =
  ## One reactive tick, with the same contact closure as the full bake.
  if cfg.ground.omega>0:
    raise newException(ValueError,"Ground reaction needs a planned driveSkeleton take")
  var load:HandForces
  if cfg.resistance!=nil:load=cfg.resistance(Tick(round(s.count.float64*s.dt*48000).int64))
  let frame=s.solveStep(style,w,cfg,score,load,w.gait.pelvis[1],s.previous.gait.pelvis[1])
  style.poseFrom(w,frame)

func contactWindows(marks:seq[WalkBeat],dt,accept:float64):seq[Plane] =
  # Capacity grows from touchdown and recedes before toe release. A
  # contact present at either end continues outside the bake.
  result=newSeq[Plane](marks.len)
  for direction in [1,-1]:
    var age=[accept,accept]
    for j in 0..<marks.len:
      let n=if direction==1:j else:marks.high-j
      for i,leg in marks[n].gait.legs:
        if not (leg.toeDown or leg.heelDown):age[i]=0
        let u=min(1.0,age[i]/accept)
        let ready=u*u*(3-2*u)
        if direction==1:result[n][i]=ready
        else:result[n][i]=min(result[n][i],ready)
        if leg.toeDown or leg.heelDown:age[i]+=dt

func planTravel(marks:seq[WalkBeat],ticks:int):seq[Plane] =
  # The gait contains fast lateral accents. Average the intended path
  # over a short steering interval, extrapolating through both ends so
  # an already moving body does not start or finish at zero velocity.
  let radius=min(3840 div ticks,marks.high)
  for w in marks:result.add w.floorCentre
  for pass in 0..1:
    var smooth=newSeq[Plane](marks.len)
    for n in 0..marks.high:
      for j in 0..1:
        var sum=result[n][j]
        for k in 1..radius:
          let left=if k>n:2*result[0][j]-result[k-n][j] else:result[n-k][j]
          let right=if n+k>marks.high:2*result[^1][j]-result[2*marks.high-n-k][j] else:result[n+k][j]
          sum+=left+right
        smooth[n][j]=sum/(2*radius+1).float64
    result=move(smooth)

func groundedStep(stream:var MotorStream,style:WalkStyle,mark:WalkBeat,
                  cfg:DriveSettings,score:MotorScore,goal,before:float64,
                  ready,prior,target:Plane):MotorFrame =
  let dt=stream.dt
  let drive=cfg.ground
  let last=stream.frame
  var acceleration,desired,position:Plane
  for j in 0..1:
    let speed=(target[j]-prior[j])/dt
    acceleration[j]=drive.omega*(drive.omega*(prior[j]-last.travel[j])+
      2*(speed-last.velocity[j]))
    position[j]=last.travel[j]+dt*last.velocity[j]
    # Zero-moment pressure request, projected onto the active shoes.
    desired[j]=position[j]-last.height*acceleration[j]/gravity
  var w=mark
  w.placeHips(position)
  var points:array[2,Plane]
  var caps:Plane
  for i,leg in w.gait.legs:
    let z=if leg.planted:0.035'f32 elif leg.toeDown:toeReach else: -heelReach
    points[i]=apply(w.placement*leg.footMount(i==1),localPoint(0,-ankleHeight,z)).rawVec3.floorPoint
    caps[i]=ready[i]*2.5*cfg.mass*gravity
  let sum=ready[0]+ready[1]
  if sum>0:
    let share=pressure(desired,points[0],points[1],[0.0,0.0]).fraction
    # A new contact can only carry its available share. Crossfade
    # the bounds for an overlap shorter than the acceptance interval.
    let left=clamp(share,1-ready[0]/min(1.0,sum),ready[1]/min(1.0,sum))
    w.gait.legs[1].support=left.float32
    w.gait.legs[0].support=1-left.float32
  result=stream.solveStep(style,w,cfg,score,default(HandForces),goal,before,caps)
  result.grounded=true
  let demand=cfg.mass*hypot(acceleration[0],acceleration[1])
  let limit=drive.friction*(result.normal[0]+result.normal[1])
  let gain=if demand>limit:limit/demand else:1.0
  for j in 0..1:
    result.shear[j]=cfg.mass*acceleration[j]*gain
    result.velocity[j]=last.velocity[j]+dt*result.shear[j]/cfg.mass
    result.travel[j]=last.travel[j]+dt*result.velocity[j]
  stream.frame=result

proc driveSkeleton*(style:WalkStyle,build:TorsoBuild,target:MotionIntent,last:Tick,
                    cfg=driveSettings(),score=castMotors,ticks=100):SkeletalTake =
  ## Settle from the first pose, then advance only on the mechanical clock.
  if target==nil or ticks notin [25,50,100] or int64(last)<=0 or int64(last) mod ticks!=0 or
      style.thigh<=0 or cfg.mass<=0:raise newException(ValueError,"Invalid skeletal bake")
  result=SkeletalTake(target:target,style:style,ticks:ticks)
  # Reactive marks arrive on this tick. A planned performance can
  # instead use the future height envelope for anticipatory brakes.
  var goalsY:seq[float64]
  let count=int(int64(last) div ticks)+1
  var marks:seq[WalkBeat]
  if cfg.ground.omega>0:
    if cfg.reactive or cfg.resistance!=nil:
      raise newException(ValueError,"Ground reaction requires planned steps without hand loads")
    for n in 0..<count:marks.add target(Tick(n*ticks))
    func cached(t:Tick):WalkBeat=marks[int(t.int64 div ticks)]
    goalsY=planSupport(style,cached,count,ticks)
  elif not cfg.reactive:goalsY=planSupport(style,target,count,ticks)
  let initial=target(Tick(0))
  let settle=if cfg.reactive:initial.gait.pelvis[1].float64 else:goalsY[0]
  var warmup=cfg
  warmup.ground=GroundDrive()
  var stream=motorStream(style,build,initial,warmup,score,ticks,settle)
  if marks.len>0:
    let windows=contactWindows(marks,stream.dt,cfg.ground.accept)
    let path=planTravel(marks,ticks)
    var prior=path[0]
    stream.frame.travel=prior
    for j in 0..1:
      stream.frame.velocity[j]=(path[1][j]-prior[j])/stream.dt
      stream.frame.travel[j]-=stream.frame.velocity[j]*stream.dt
      prior[j]=stream.frame.travel[j]
    for n,w in marks:
      result.samples.add stream.groundedStep(style,w,cfg,score,goalsY[n],goalsY[max(0,n-1)],
        windows[n],prior,path[n])
      prior=path[n]
    return
  for n in 0..<count:
    let t=Tick(n*ticks)
    let w=target(t)
    var load:HandForces
    if cfg.resistance!=nil:load=cfg.resistance(t)
    let goal=if cfg.reactive:w.gait.pelvis[1].float64 else:goalsY[n]
    let before=if cfg.reactive:stream.previous.gait.pelvis[1].float64 else:goalsY[max(0,n-1)]
    result.samples.add stream.solveStep(style,w,cfg,score,load,goal,before)

func motorFrame*(take:SkeletalTake,t:Tick):MotorFrame =
  ## A force sample is an interval value. Interpolate continuous kinematics.
  let tick=clamp(int64(t),0'i64,int64(take.samples.high*take.ticks))
  let n=int(tick div take.ticks)
  let f=float64(tick mod take.ticks)/take.ticks.float64
  result=take.samples[n]
  if f==0:return
  let b=take.samples[n+1]
  result.height+=f*(b.height-result.height)
  result.speed+=f*(b.speed-result.speed)
  for i in 0..1:
    result.normal[i]+=f*(b.normal[i]-result.normal[i])
    result.travel[i]+=f*(b.travel[i]-result.travel[i])
    result.velocity[i]+=f*(b.velocity[i]-result.velocity[i])
    result.shear[i]+=f*(b.shear[i]-result.shear[i])
    for j,x in result.fingers[i].mpairs:x+=f.float32*(b.fingers[i][j]-x)
    for j,x in result.wrists[i].mpairs:x+=f*(b.wrists[i][j]-x)
    result.girdle[i]=result.girdle[i]+(b.girdle[i]-result.girdle[i])*f.float32
  for id in AxisId:
    for key,x,y in fieldPairs(result.axes[id],b.axes[id]):
      when x is PullPair:
        for name,u,v in fieldPairs(x,y):u+=f*(v-u)
      else:x+=f*(y-x)

func drivenBeat*(take:SkeletalTake,t:Tick):WalkBeat =
  let frame=take.motorFrame(t)
  result=take.target(Tick(clamp(int64(t),0'i64,int64(take.samples.high*take.ticks))))
  result=take.style.poseFrom(result,frame)

func toeStrikes*(take:SkeletalTake,past:Tick,window=Tick(3840)):seq[ToeStrike] =
  ## Emit one cue for each toe landing before past, ignoring feet already
  ## down at tick zero. Integrate the first 80 ms by default, stopping at
  ## toe lift or the end of the bake. A cut does not truncate the impulse.
  if take==nil or take.samples.len==0 or not take.samples[0].grounded:
    raise newException(ValueError,"Toe strikes require a ground reaction bake")
  let dt=take.ticks
  if past.int64<0 or past.int64>take.samples.high*dt or window.int64<=0:
    raise newException(ValueError,"Invalid toe strike range or contact window")
  var down:array[2,bool]
  var active=[-1,-1]
  for n in 0..<take.samples.high:
    let t=Tick(n*dt)
    if t.int64>=past.int64 and active==[-1,-1]:break
    let w=take.drivenBeat(t)
    for i,leg in w.gait.legs:
      if not leg.toeDown:
        active[i]= -1
      elif n>0 and not down[i] and t.int64<past.int64:
        let toe=apply(w.placement*leg.footMount(i==1),localPoint(0,-ankleHeight,toeReach))
        active[i]=result.len
        result.add ToeStrike(at:t,left:i==1,point:Point[World](toe.rawVec3))
      down[i]=leg.toeDown
      let j=active[i]
      if j>=0:
        let remaining=window.int64-(t.int64-result[j].at.int64)
        let rate=48000'f32/min(dt.int64,remaining).float32
        result[j].impulse+=max(0'f32,take.samples[n].normal[i].float32)/rate
        if remaining<=dt:active[i]= -1

func trunkDrive*(take:SkeletalTake):RecruitmentTrack =
  ## Use the same antagonists for surface recruitment and joint effort.
  result=func(t:Tick):BodyDrives =
    let f=take.motorFrame(t)
    let turn=f.axes[twistAxis].pulls
    let pitch=f.axes[bow].pulls
    let side=f.axes[bankAxis].pulls
    for i,d in result.mpairs:
      let arm=f.axes[shoulders[i]].pulls
      d[curl]=pitch.positive.float32
      d[extendBack]=pitch.negative.float32
      d[rotateIn]=float32(if i==0:max(turn.negative,side.positive) else:max(turn.positive,side.negative))
      d[rotateOut]=float32(if i==0:turn.positive else:turn.negative)
      d[liftArm]=arm.positive.float32
      d[drawArm]=arm.negative.float32

func armRecruitment*(take:SkeletalTake):ArmRecruitment =
  ## Resolve the shoulder and elbow antagonist pairs into muscle heads.
  result=func(t:Tick,side:int):ArmLoads =
    let f=take.motorFrame(t)
    let shoulder=f.axes[shoulders[side]].pulls
    let elbow=f.axes[elbows[side]].pulls
    let lift=shoulder.positive.float32
    let reach=shoulder.negative.float32
    let curl=elbow.positive.float32
    let extend=elbow.negative.float32
    let flex=f.axes[elbows[side]].angle.float32
    result=[lift,0.68*lift+0.32*reach,reach,0.88*curl+0.12*lift,
      curl*(0.79+0.21*sin(flex)),0.91*extend+0.09*reach]

func legDrive*(take:SkeletalTake):LegRecruitment =
  result=func(t:Tick,i:int,baseline:MuscleLoad):MuscleLoad =
    let f=take.motorFrame(t)
    result=baseline
    let hip=f.axes[hips[i]].pulls
    let knee=f.axes[knees[i]].pulls
    # Swing is directed. Fade into solved activation with stance load.
    let share=clamp(f.normal[i]/350,0.0,1.0).float32
    for g in [gluteals,quadriceps,hamstrings]:
      let value=case g
        of gluteals:hip.negative
        of quadriceps:knee.negative
        else:max(hip.negative,knee.positive)
      result[g]+=share*(value.float32-result[g])

type ForcePulse* = object
  start,full,release,stop:int64
  newtons:Vec3

func forcePulse*(start,full,release,stop:Tick,newtons:Vec3):ForcePulse =
  ## Smooth attack and release. The plateau may have zero duration.
  if not (int64(start)>=0 and int64(start)<int64(full) and int64(full)<=int64(release) and
      int64(release)<int64(stop) and isFinite(newtons)):
    raise newException(ValueError,"Expected ordered pulse ticks and finite force")
  ForcePulse(start:int64(start),full:int64(full),release:int64(release),
    stop:int64(stop),newtons:newtons)

func forceAt*(p:ForcePulse,t:Tick):Vec3 =
  let k=int64(t)
  if k<=p.start or k>=p.stop:return
  let up=ease(0,1,(k-p.start).float32/(p.full-p.start).float32)
  let down=ease(0,1,(p.stop-k).float32/(p.stop-p.release).float32)
  p.newtons*(up*down)

macro forceScore*(t:typed,body:untyped):untyped =
  ## Lower time cues to direct additions in the selected hand channels.
  let clock=genSym(nskLet,"clock")
  let forces=genSym(nskVar,"loads")
  var code=newStmtList()
  code.add quote do:
    let `clock`:Tick=`t`
    var `forces`:HandForces
  if body.len==0:error("Empty resistance score",body)
  for row in body:
    if row.kind notin {nnkCommand,nnkCall} or row.len!=6:
      error("Expected hand start, full, release, stop, newtons",row)
    var side=0
    if row[0].eqIdent("leftHand"):side=1
    elif not row[0].eqIdent("rightHand"):error("Expected rightHand or leftHand",row[0])
    let pulse=genSym(nskConst,"pulse")
    let call=newCall(bindSym"forcePulse",row[1],row[2],row[3],row[4],row[5])
    call.copyLineInfo(row)
    code.add quote do:
      const `pulse`=`call`
      `forces`[`side`]=`forces`[`side`]+forceAt(`pulse`,`clock`)
  code.add forces
  result=nnkBlockStmt.newTree(newEmptyNode(),code)
  when defined(showMotorExpansion):echo result.repr
