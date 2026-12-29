## Two arms, one load. Contact is solved from the object's frame each sample.
import std/math
import ./[bodyaction,handrig]
from ./acting import beat
export bodyaction

type
  HandlingKind* {.pure.}=enum slide,lift
  HandledLoad* = object
    halfWidth,radius,mass:float32
  Handling* = object
    kind*:HandlingKind
    load:HandledLoad
    source,destination:Vec3
    rise,drag:float32
    depart*,land*:Tick
  HandlingPose* = object
    body*:WalkBeat
    center*:Vec3
    hands*:array[2,Pose]  ## In the actor mount, like the sleeve and wrist.
    closure*,pressure*,effort*,breath*:float32
    force*:Vec3           ## Reaction on the two hands together, world newtons.
    gap,radius:float32

func handledLoad*(spacing,massKg:float32,radius=0.016'f32):HandledLoad =
  ## Parallel vertical handles, centre spacing and radius in world metres.
  if spacing notin 0.23'f32..0.65'f32 or massKg notin 0.05'f32..24'f32 or
      radius notin 0.014'f32..0.018'f32:
    raise newException(ValueError,"Invalid spacing, mass or handle radius")
  HandledLoad(halfWidth:spacing*0.5,radius:radius,mass:massKg)

func moveLoad*(load:HandledLoad,kind:HandlingKind,source,destination:Vec3,
               depart,land:Tick,clearance=0.10'f32,friction=0.32'f32):Handling =
  ## Positions are the world midpoint of the handles. Depart and land delimit
  ## object motion. Approach, brace and recovery run outside this interval.
  if load.mass<=0 or not isFinite(source) or not isFinite(destination) or
      int64(depart)<0 or int64(land)-int64(depart)<24000 or
      clearance notin 0'f32..0.6'f32 or friction notin 0'f32..1'f32:
    raise newException(ValueError,"Invalid load move or insufficient travel time")
  if kind==HandlingKind.slide and destination[1]!=source[1]:
    raise newException(ValueError,"A slide needs a level support")
  result=Handling(kind:kind,load:load,source:source,destination:destination,
    depart:depart,land:land,rise:clearance,drag:friction)

func smooth(u:float32):float32 =
  let x=clamp(u,0'f32,1'f32)
  x*x*x*(10+x*(6*x-15))

func loadCenter*(m:Handling,t:Tick):Vec3 =
  if int64(t)<=int64(m.depart):return m.source
  if int64(t)>=int64(m.land):return m.destination
  let u=(int64(t)-int64(m.depart)).float32/(int64(m.land)-int64(m.depart)).float32
  let lift=m.kind==HandlingKind.lift
  let travel=if lift:smooth((u-0.19)/0.62) else:smooth(u)
  result=m.source+(m.destination-m.source)*travel
  if lift:
    let high=max(m.source[1],m.destination[1])+m.rise
    result[1]=m.source[1]+(high-m.source[1])*smooth(u/0.46)-
      (high-m.destination[1])*smooth((u-0.54)/0.46)

func handleAt*(load:HandledLoad,center:Vec3,left:bool):Vec3 =
  center+vec3(if left:load.halfWidth else: -load.halfWidth,0,0)

func solveWrist*(w:WalkBeat,build:TorsoBuild,grade:TorsoGrade,collar:Pose,
                 target:Vec3,left:bool,elbowOut=0'f32,approaching=false,
                 approachRoom=0'f32):ArmPose =
  ## World point to fitted, turning shoulder. Pass the same actor-local
  ## collar as the body bake, including breath and movement of the root.
  let i=int(left)
  var s=w.stance
  s.shoulders[i]=s.shoulders[i].coupleShoulder(1)
  let (socket,span)=s.reachSpan(build,left,grade)
  let local=apply(inverse(w.placement*collar).value,Point[Local](target)).rawVec3
  let undo=yaw(radians(-s.turn))*roll(radians(-0.55*s.bank))
  var d=apply(undo,Direction[Local](local-socket)).rawVec3*(1/span)
  if not left:d[0]= -d[0]
  if approaching:
    # Round the transition into the extension limit while reaching for a
    # moving socket. The caller fades this reserve before exact contact.
    if approachRoom notin 0'f32..1'f32:raise newException(ValueError,"Invalid reach reserve")
    let spanRatio=length(d)
    let room=0.085'f32*approachRoom
    let limit=0.975'f32
    if spanRatio>=limit+room:d=unit(d)*limit
    elif spanRatio>limit-room:
      let excess=spanRatio-(limit-room)
      d=d*(1-excess*excess/(4*room*spanRatio))
  build.solveArmGoal(grade,d,elbowOut)

func reaction(m:Handling,t:Tick,pressure:float32):Vec3 =
  # Differentiate the same C2 path on a fixed 10 ms clock. Only the lifted
  # object puts its weight on the hands. The worktop supports a slide.
  let a=m.loadCenter(Tick(int64(t)-480))
  let b=m.loadCenter(Tick(int64(t)+480))
  let accel=((a-m.loadCenter(t))+(b-m.loadCenter(t)))*10000
  result=accel*(-m.load.mass)
  if m.kind==HandlingKind.lift:result[1]-=9.81*m.load.mass*pressure
  else:
    let v=(b-a)*50
    result=result-v*(m.drag*m.load.mass*9.81/max(0.025'f32,length(v)))

func handlingPose*(m:Handling,style:WalkStyle,build:TorsoBuild,t:Tick,
                   origin=vec3(0,0,0)):HandlingPose =
  ## The actor faces +Z. Both hands share an object frame even as the hips
  ## counterbalance and the shoulders rotate. No previous sample is needed.
  let s=style.stageScale
  let radius=m.load.radius/s
  if radius notin 0.014'f32..0.018'f32:
    raise newException(ValueError,"Handle outside this performer's fitted grip range")
  let a=(int64(t)-int64(m.depart)).float32/48000
  let b=(int64(t)-int64(m.land)).float32/48000
  let reach=ease(-1.36,-0.53,a)-ease(0.54,1.40,b)
  let close=ease(-0.55,-0.12,a)-ease(0.12,0.55,b)
  let clasp=ease(0.34,1,close)
  let brace=ease(-0.35,0,a)-ease(0,0.39,b)
  let pressure=ease(-0.12,0,a)-ease(0,0.12,b)
  let mass=m.load.mass
  let effort=clamp(mass/13,0'f32,1'f32)*(if m.kind==HandlingKind.slide:m.drag else:1'f32)
  result.center=m.loadCenter(t)
  result.pressure=pressure*(0.16+0.84*effort)
  result.force=m.reaction(t,pressure)
  result.effort=effort*brace
  result.radius=radius
  result.closure=clasp
  result.gap=0.060*(1-ease(0,0.57,close))
  let mark=(result.center-origin)*(1/s)
  let side=clamp(mark[0]/0.26,-1'f32,1'f32)*reach
  let lowered=clamp((1.29-mark[1])/0.34,0'f32,1'f32)
  let effortNow=result.effort
  let recoil=effort*beat(0.01,0.23,0.26,0.68,b)
  let braceDown=effort*beat(-0.40,-0.08,0,0.46,a)
  let pull=if m.kind==HandlingKind.slide:result.force[2]*0.0012 else:0'f32
  result.breath=0.36+0.12*sin(a*2.6)-0.17*effortNow+0.19*recoil
  var stance=Stance(turn:0.24*side,bank: -0.035*side,pelvicTurn:0.072*side,
    incline:reach*(0.067+0.14*lowered)-0.08*effortNow+0.052*braceDown+0.024*recoil-pull)
  for i,q in stance.shoulders.mpairs:
    q=shoulderPose(reach*(0.055-0.06*lowered)+0.062*effortNow-0.055*braceDown,
                   0.18*reach-0.066*effortNow+0.03*side*(1-2*i).float32).coupleShoulder(1)
  var w=style.plantedBeat([vec3(-0.15,0,-0.045),vec3(0.15,0,0.045)],stance,
    leftLoad=0.50+0.18*side,drop=0.015+0.079*lowered*reach+0.063*braceDown+0.024*effortNow,
    back=0.036*lowered*reach+0.034*effortNow,hang=0)
  w.placement=translation[Local,Local](origin)*w.placement
  let collar=translation[Local,Local](w.lift+vec3(0,0.0056*result.breath,0))
  for i,arm in w.stance.arms.mpairs:
    let sign=(2*i-1).float32
    let left=i==1
    let face=pitch(radians(PI.float32/2))*yaw(radians(-sign*PI.float32/2))*stretch(sign,1,1)
    let at=m.load.handleAt(result.center,left)+vec3(sign*s*result.gap,0,0)
    let socket=translation[Local,Local](at)*face*stretch(s,s,s)*gripSocket()
    let wrist=apply(socket,localPoint(0,-0.022,0)).rawVec3
    let blend=ease(-1.30+sign*0.04,-0.55,a)-ease(0.55,1.37+sign*0.04,b)
    var goal:ArmPose
    if blend>0:
      try:goal=w.solveWrist(build,style.grade,collar,wrist,left,0.10,blend<1)
      except ValueError as err:
        raise newException(ValueError,"Hand " & $i & " at sample " & $int64(t) & " " & err.msg)
    let arc=4*blend*(1-blend)
    arm=ArmPose(swing:goal.swing*blend-0.10*(1-blend)-0.69*arc,carry:goal.carry*blend+0.105*(1-blend),
      flexion:goal.flexion*blend+1.73*arc,outward:goal.outward*blend+0.095*arc)
  result.body=w
  let hands=build.fittedHands(style.grade,TorsoPose(stance:w.stance,collar:collar))
  for i,pose in result.hands.mpairs:
    let sign=(2*i-1).float32
    let axis=hands.axis[i]
    let align=ease(-1.20,-0.55,a)-ease(0.55,1.30,b)
    let angle=arctan2(axis[2],axis[1])
    let rot=pitch(radians(angle+(PI.float32/2-angle)*align))*
      roll(radians(-arcsin(axis[0])*(1-align)))*yaw(radians(-sign*PI.float32/2))*
      stretch(sign,1,1)*roll(radians(degToRad(12'f32)*align))
    pose=translation[Local,Local](hands.wrist[i])*rot*moveBy(0,0.022,0)

proc handleHand*(p:HandlingPose):HandModel =
  result=powerGrip(p.radius,64,p.pressure,p.closure,p.gap)
  tuckWrist(result.flesh)

proc loadHands*(art:var Sculpture,site:Mount,p:HandlingPose,skin:Finish) =
  let model=p.handleHand()
  for i,pose in p.hands:
    art.addHand(site.child("hand" & $i,pose),model,skin)
