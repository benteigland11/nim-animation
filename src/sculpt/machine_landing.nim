## Recover a folding machine in free flight above a level floor. Coordinates
## are at the centre of mass, in metres. Euler drives are in degrees.
import std/math
import ./[api,machine_load]
export machine_load

type
  Falling* = object
    centre*,velocity*:Vec3
    angles*,rates*:Vec3       ## pitch, yaw, roll, composed Y Z X
    form*,formRate*:float32
  CatchLimits* = object
    spin*,angularAccel*,speed*,brake*,stroke*,grip*,reserve*:float32
  Footfall* = object
    delay*,clearance*:float32  ## Seconds after first strike, metres still above grade.
  GroundBrake* = object
    velocity*:Vec3
    duration*:float32
  AirKey* = object
    phase:float32
    angles,rates:Vec3
  AirDirection* = object
    coast:float32
    keys:seq[AirKey]
  TurnSpan = object
    start,duration:float32
    angles,rates,quadratic,cubic:Vec3
  BrakeCurve* = object
    a,b,v,d:float32
  Landing* = object
    start*:Falling
    limits*:CatchLimits
    touch*,down*,depth*,absorb*:float32
    releaseHalf:float32
    manual:seq[TurnSpan]
    handoff:float32
    turn:array[3,BrakeCurve]
    dial:BrakeCurve
  NoLanding* = object of ValueError

const fallG* = 9.81'f32
func catchLimits*(spin=450'f32,angularAccel=1350'f32,speed=1.8'f32,brake=108'f32,
                  stroke=0.84'f32,grip=0.82'f32,reserve=0.02'f32):CatchLimits =
  ## Per-axis angular rate and acceleration, maximum dial rate, upward
  ## deceleration, available stroke, friction and support inset.
  if not (min(min(spin,angularAccel),min(speed,brake))>0 and stroke>0 and grip>=0 and
          reserve>=0 and spin+angularAccel+speed+brake+stroke+grip+reserve<Inf):
    raise newException(ValueError,"Invalid landing limits")
  CatchLimits(spin:spin,angularAccel:angularAccel,speed:speed,brake:brake,stroke:stroke,grip:grip,reserve:reserve)

func trailingFoot*(delay,clearance:float32):Footfall =
  if not (delay>0 and clearance>0 and delay+clearance<Inf):
    raise newException(ValueError,"Expected a positive landing delay and height")
  Footfall(delay:delay,clearance:clearance)

func soleHeight*(foot:Footfall,age:float32):float32 =
  ## An unmarked foot takes the initial impact. Blend the airborne lift with
  ## limb deployment on the rig, then descend once without another stride.
  if age>=foot.delay or foot.delay<=0:return 0
  let u=max(0'f32,age/foot.delay)
  foot.clearance*(1-u)*(1-u)*(1+2*u)

func groundBrake*(velocity:Vec3,deceleration:float32):GroundBrake =
  ## Residual tangential speed after impact. Check the resulting load history
  ## against the actual soles and grip separately with balancePlant.
  let speed=length(velocity)
  if not (velocity[1]==0 and speed>0 and deceleration>0 and
          speed+deceleration<Inf and speed/deceleration<Inf):
    raise newException(ValueError,"Invalid ground braking path")
  GroundBrake(velocity:velocity,duration:speed/deceleration)

func slideAt*(b:GroundBrake,age:float32):Vec3 =
  if b.duration<=0:return vec3(0,0,0)
  let t=clamp(age,0'f32,b.duration)
  b.velocity*(t*(1-0.5*t/b.duration))

func sample*(c:BrakeCurve,t:float32):tuple[x,v:float32] =
  let u=clamp(t/c.d,0'f32,1)
  let change=c.b-c.a
  (c.a+change*u*u*(3-2*u)+c.v*c.d*u*(1-u)*(1-u),
   (1-u)*(6*change*u/c.d+c.v*(1-3*u)))

func bounded(c:BrakeCurve,limit,accel:float32,unit=false):bool =
  # Endpoints and all interior extrema, including a reversal of the dial.
  let k=6*(c.b-c.a)/c.d-3*c.v
  if max(abs(k-c.v),abs(k+c.v))>accel*c.d or abs(c.v)>limit:return false
  if k!=0:
    if abs(c.sample(c.d*(k-c.v)/(2*k)).v)>limit:return false
    if unit and c.sample(-c.d*c.v/k).x notin 0'f32..1'f32:return false
  true

func airKey*(phase:float32,angles,rates:Vec3):AirKey =
  ## Phase is a fraction of flight through first contact. Unwrapped degrees.
  if not (phase>0 and phase<1):raise newException(ValueError,"Expected an interior flight phase")
  for i in 0..2:
    if not (abs(angles[i])+abs(rates[i])<Inf):
      raise newException(ValueError,"Non-finite air key")
  AirKey(phase:phase,angles:angles,rates:rates)

func airDirection*(coast=0'f32,keys:openArray[AirKey]=[]):AirDirection =
  ## Carry incoming rates, play optional keyed spans, then let intercept
  ## choose the nearest reachable landing from the last pose and velocity.
  if not (coast>=0 and coast<1):raise newException(ValueError,"Invalid coast fraction")
  result.coast=coast
  var last=coast
  for key in keys:
    if key.phase<=last:raise newException(ValueError,"Air keys must follow coast in increasing order")
    result.keys.add key
    last=key.phase

func manualSpan(start,d:float32,a,v,b,w:Vec3,limits:CatchLimits):TurnSpan =
  # Cubic Hermite in local seconds. Acceleration is linear, so the only
  # possible interior speed extremum is its zero crossing.
  if not (d>0):raise newException(NoLanding,"Air keys coincide")
  result=TurnSpan(start:start,duration:d,angles:a,rates:v)
  for i in 0..2:
    let slope=(b[i]-a[i])/d
    let q=(3*slope-2*v[i]-w[i])/d
    let c=(v[i]+w[i]-2*slope)/(d*d)
    var peak=max(abs(v[i]),abs(w[i]))
    if c!=0:
      let t=clamp(-q/(3*c),0'f32,d)
      peak=max(peak,abs(v[i]+t*(2*q+3*c*t)))
    if not (peak<=limits.spin and max(abs(2*q),abs(2*q+6*c*d))<=limits.angularAccel):
      raise newException(NoLanding,"Manual turn outside servo limits on axis " & $i & " at " & $start & " s")
    result.quadratic[i]=q
    result.cubic[i]=c

func intercept*(s:Falling,height,goal:float32,limits:CatchLimits,settle=0.16'f32,
                air=AirDirection()):Landing =
  ## Choose the whole-turn count that minimizes integrated squared angular
  ## acceleration while preserving incoming rates. No angle wrapping at t=0.
  if not (height>0 and goal in 0'f32..1'f32 and s.form in 0'f32..1'f32 and settle>=0):
    raise newException(ValueError,"Invalid landing target")
  for v in [s.centre,s.velocity,s.angles,s.rates]:
    for x in v:
      if not (abs(x)<Inf):raise newException(ValueError,"Invalid flight state")
  if not (abs(s.formRate)<Inf):raise newException(ValueError,"Invalid dial rate")
  discard catchLimits(limits.spin,limits.angularAccel,limits.speed,limits.brake,
                      limits.stroke,limits.grip,limits.reserve)
  let disc=s.velocity[1]^2+2*fallG*(s.centre[1]-height)
  if not (disc>0 and disc<Inf):raise newException(NoLanding,"Landing height unreachable")
  let down=sqrt(disc)
  let touch=(s.velocity[1]+down)/fallG
  let d=touch-settle
  if not (d>0 and touch<Inf):raise newException(NoLanding,"Too little flight time")
  let depth=0.5*down*down/limits.brake
  if depth>limits.stroke:raise newException(NoLanding,"Insufficient shock travel")
  let dial=BrakeCurve(a:s.form,b:goal,v:s.formRate,d:d)
  if not dial.bounded(limits.speed,Inf,true):raise newException(NoLanding,"Cannot seat panels in time")
  result=Landing(start:s,limits:limits,touch:touch,down:down,depth:depth,
                 absorb:2*depth/down,dial:dial)
  let endTurn=touch-min(settle,0.035'f32)
  var angles=s.angles
  var rates=s.rates
  if air.coast>0:
    result.handoff=air.coast*touch
    for v in rates:
      if abs(v)>limits.spin:raise newException(NoLanding,"Coast exceeds spin limit")
    result.manual.add TurnSpan(duration:result.handoff,angles:angles,rates:rates)
    angles=angles+rates*result.handoff
  for key in air.keys:
    let at=key.phase*touch
    result.manual.add manualSpan(result.handoff,at-result.handoff,angles,rates,key.angles,key.rates,limits)
    angles=key.angles
    rates=key.rates
    result.handoff=at
  let turnTime=endTurn-result.handoff
  if turnTime<=0:raise newException(NoLanding,"No time for alignment after the manual turn")
  for i in 0..2:
    let best=angles[i]+0.5*rates[i]*turnTime
    let turns=round(best/360)
    var cost=Inf.float32
    for n in -1..1:
      let c=BrakeCurve(a:angles[i],v:rates[i],b:360*(turns+n.float32),d:turnTime)
      if abs(c.b-best)<cost and c.bounded(limits.spin,limits.angularAccel):
        cost=abs(c.b-best)
        result.turn[i]=c
    if cost==Inf:raise newException(NoLanding,"Rotation outside servo limits")

func airborne*(l:Landing,t:float32):Falling =
  let dt=clamp(t,0'f32,l.touch)
  result.centre=l.start.centre+l.start.velocity*dt-vec3(0,0.5*fallG*dt*dt,0)
  result.velocity=l.start.velocity-vec3(0,fallG*dt,0)
  (result.form,result.formRate)=l.dial.sample(dt)
  for span in l.manual:
    if dt<span.start+span.duration:
      let t=dt-span.start
      result.angles=span.angles+(span.rates+(span.quadratic+span.cubic*t)*t)*t
      result.rates=span.rates+(span.quadratic*2+span.cubic*(3*t))*t
      return
  for i in 0..2:
    (result.angles[i],result.rates[i])=l.turn[i].sample(dt-l.handoff)

func withBrakeRelease*(l:Landing,duration:float32):Landing =
  ## Round the acceleration discontinuity at the end of the stroke with a
  ## linear ramp from rated deceleration to zero. Centre it on the original
  ## stop to preserve impulse. Budget the extra travel before accepting it.
  let half=duration*0.5
  if not (l.releaseHalf==0 and half>0 and half<=l.absorb):
    raise newException(ValueError,"Invalid suspension release duration")
  result=l
  result.releaseHalf=half
  result.absorb+=half
  result.depth+=l.limits.brake*half*half/6
  if result.depth>l.limits.stroke:
    raise newException(NoLanding,"Insufficient travel for brake release")

func compression*(l:Landing,t:float32,recover=1.24'f32):float32 =
  ## Constant braking to zero vertical velocity, then ease out of the squat.
  if not (recover>0):raise newException(ValueError,"Invalid rebound duration")
  let age=max(0'f32,t-l.touch)
  if l.releaseHalf>0 and age<l.absorb:
    let left=l.absorb-age
    if left<=2*l.releaseHalf:
      return l.depth-l.limits.brake*left*left*left/(12*l.releaseHalf)
    return age*(l.down-0.5*l.limits.brake*age)
  let u=min(1'f32,age/l.absorb)
  let v=clamp((age-l.absorb)/recover,0'f32,1)
  l.depth*u*(2-u)*(1-v*v*v*(10+v*(-15+6*v)))

proc massCentre*(s:LoadSample):Vec3 =
  let m=centroidal(s.masses,s.masses,1)
  vec3(m.centre[0].float32,m.centre[1].float32,m.centre[2].float32)

const contactHz* = 96
type
  BalanceCheck* = object
    accepted*:bool
    strength*:StrengthReport
    margin*,friction*:float64
    failure*:LoadState
    whenFailed*:float32

proc checkCatch*(l:Landing,recover:float32,pose:proc(t:float32):LoadSample,rating=LegRating()):BalanceCheck =
  ## Centre the window on the impact, including the last airborne sample.
  ## Keep only three matched inventories live, regardless of shot length.
  const dt=1'f32/contactHz
  if not (recover>0 and recover<Inf) or pose==nil:raise newException(ValueError,"Invalid catch history")
  var prev=pose(l.touch-dt)
  var now=pose(l.touch)
  result.margin=Inf
  for i in 0..int(ceil((recover+l.absorb)/dt))+1:
    let next=pose(l.touch+(i+1).float32*dt)
    let h=groundLoad(prev.masses,now.masses,next.masses,now.contacts,dt,
                     l.limits.grip,gravity=fallG,reserve=l.limits.reserve)
    result.margin=min(result.margin,h.margin)
    result.friction=max(result.friction,h.friction)
    if rating!=LegRating():
      result.strength.record(rating.assess(h,now.contacts,now.soles,l.limits.grip),i.float64*dt)
    if h.state!=supported or result.strength.faults!={}:
      result.failure=h.state
      result.whenFailed=l.touch+i.float32*dt
      return
    prev=now
    now=next
  result.accepted=true
  result.failure=supported
