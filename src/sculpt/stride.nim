## Distance-driven walk in metres on level ground. +Y up, -Z forward.
## Sample with monotonically increasing distance for a forward walk at any tempo.
import std/math
import ./api
export api

const
  ankleHeight* = 0.083'f32
  toeReach* = 0.201'f32
  heelReach* = 0.071'f32
  footSplay* = 0.066'f32

type
  StrideBalance* = object
    transfer,follow,delay:float32
  StepShape* = object
    width,lower,sway,air:float32
  FootRoll* = object
    lead,width,landing,push:float32
  LegPose* = object
    hip*, knee*, ankle*: Vec3
    heading*: float32  ## Shoe yaw relative to the moving body frame, radians.
    pitch*: float32
    toeDown*: bool  ## Also true during heel lift, when planted is false.
    heelDown*,planted*: bool
    support*:float32  ## Fraction of body weight assigned by contact timing.
  WalkPose* = object
    pelvis*: Vec3
    twist*, tilt*, phase*: float32
    legs*: array[2,LegPose]

func footRoll*(lead=0.51'f32,width=0.116'f32,landing=0.255'f32,push=0.735'f32):FootRoll =
  ## Lead at heel strike in steps, track width in metres and angles in radians.
  ## Bind as a const alongside the cast measurements to check before render.
  if not (lead in 0.46'f32..0.56'f32 and width in 0.10'f32..0.18'f32 and
      landing in 0.12'f32..0.34'f32 and push in 0.45'f32..0.80'f32):
    raise newException(ValueError,"Invalid heel lead, shoe spacing or foot roll")
  FootRoll(lead:lead,width:width,landing:landing,push:push)

const relaxedRoll* = footRoll()

func strideBalance*(transfer=1'f32,follow=1'f32,delay=1'f32):StrideBalance =
  ## Mix the measured pelvis path, rib cage response and swing timing
  ## independently. Zero on all channels restores the uniform walk.
  ## The coefficients and source sample are documented in
  ## evidence/tailoring/balance/reference.py.
  if not (transfer in 0'f32..1.15'f32 and follow in 0'f32..1'f32 and
          delay in 0'f32..1.1'f32):
    raise newException(ValueError,"Invalid stride balance")
  StrideBalance(transfer:transfer,follow:follow,delay:delay)

const measuredStride* = strideBalance()
func torsoFollow*(balance:StrideBalance):float32=balance.follow

func stepShape*(widthMm=0'f32,lowerMm=0'f32,sway=1'f32,clearance=1'f32):StepShape =
  ## Offsets from the fitted shoe track and hip height, then multipliers
  ## for lateral transfer and toe clearance. Zero object is neutral.
  if not (widthMm in -20'f32..30'f32 and lowerMm in -3'f32..16'f32 and
      sway in 0.6'f32..1.5'f32 and clearance in 0.55'f32..1.5'f32):
    raise newException(ValueError,"Step shape outside the walking rig")
  StepShape(width:widthMm*0.001,lower:lowerMm*0.001,sway:sway-1,air:clearance-1)

func solveKnee*(leg:var LegPose,thigh,shin:float32,aim:Vec3) =
  let reach=thigh+shin
  # Intersect the thigh and shin spheres in the anterior bend plane.
  let delta = leg.ankle-leg.hip
  let length2 = dot(delta,delta)
  if length2>reach*reach or length2<=max(1e-8'f32,(thigh-shin)^2): raise newException(ValueError,"Foot target beyond reach")
  let bend = unit(aim-delta*(dot(delta,aim)/length2))
  let t=0.5'f32+(thigh*thigh-shin*shin)/(2*length2)
  leg.knee=leg.hip+delta*t+bend*sqrt(max(0'f32,thigh*thigh-length2*t*t))

func shoeTrack*(shoe:FootRoll,shape:StepShape):tuple[width,lead:float32] =
  (shoe.width+shape.width,shoe.lead)

func footSweep*(balance:StrideBalance,u:float32):float32 =
  let sweep=u+(0.286-0.34*balance.delay)*u*(1-u)
  ease(0,1,sweep)

func walking*(distance:float32, step=0.54'f32, offset=0'f32, rise=0'f32,
              rollToe=false,thigh=0.457'f32,shin=0.457'f32,
              shoe=relaxedRoll,balance=StrideBalance(),shape=StepShape()): WalkPose =
  ## Rise adds mid-stance height. rollToe enables heel strike, transfer
  ## between the feet, a rigid pelvic girdle and toe roll at push-off.
  ## Offset is in steps. Local joints are relative to the root at z = -distance.
  if not (isFinite(distance) and isFinite(offset) and rise in 0'f32..0.05'f32 and step>=0.3'f32 and step<=0.60'f32):
    raise newException(ValueError,"Expected a finite path, 0.30..0.60 m step and 0..0.05 m rise")
  if thigh notin 0.34'f32..0.52'f32 or shin notin 0.34'f32..0.52'f32 or
      not isFinite(thigh) or not isFinite(shin):
    raise newException(ValueError,"Expected thigh and shin lengths in metres")
  let reach=thigh+shin
  let f = distance/step+offset
  let phase = f*Turn*0.5
  result.phase = phase
  result.pelvis = vec3(-0.028*cos(phase),(reach+0.012)+0.014*cos(2*phase),0)
  result.twist = 0.079*sin(phase)
  result.tilt = 0.028*cos(phase)
  var lift=rise*(0.73+0.27*cos(2*phase))
  if rollToe:
    if shoe.width<=0:raise newException(ValueError,"Expected checked foot roll")
    # Cross the centre line in double support. The step chord determines
    # the height lost at contact, scaled for the heel and bent stance knee.
    let vault=reach-sqrt(reach*reach-(step*0.50)^2)
    result.pelvis[0]= -0.026*cos(phase+0.06)
    result.pelvis[1]=reach+ankleHeight-0.002-0.56*vault*(0.5-0.5*cos(2*phase+0.06))
    result.twist=0.087*sin(phase+0.20)
    result.tilt=0.041*cos(phase+0.48)
    # Fit to CMU 02_01, normalised to an 807 mm leg. Phase starts
    # on the right heel. Odd harmonics alternate sides, even ones repeat
    # every step. Remove straight travel before fitting. In this -Z
    # frame forward displacement and pelvic yaw reverse sign.
    let a=phase+0.30*Turn
    let b=balance.transfer
    let horizontal=step/0.622
    let lateral=shoe.width/0.116
    let sway=(7.44*cos(a)-22.64*sin(a)-1.15*sin(3*a))*0.001*lateral
    let surge= -1.08*cos(2*a)+14.07*sin(2*a)-0.50*cos(4*a)+2.19*sin(4*a)
    let height= -6.28*cos(2*a)-5.35*sin(2*a)+0.20*cos(4*a)-2.88*sin(4*a)
    let turn=7.29*cos(a)+1.24*sin(a)-0.31*cos(3*a)-0.49*sin(3*a)
    let bank=1.81*cos(a)-2.47*sin(a)+0.64*cos(3*a)+0.06*sin(3*a)
    result.pelvis[0]+=b*(sway-result.pelvis[0])
    result.pelvis[2]= -b*horizontal*surge*0.001
    let target=reach+ankleHeight-0.002-0.28*vault+height*horizontal*0.001
    result.pelvis[1]+=b*(0.44*(target-result.pelvis[1])+0.0015)
    result.twist-=b*(degToRad(turn)*horizontal+result.twist)
    result.tilt-=b*(degToRad(bank)+result.tilt)
    result.pelvis[0]*=1+shape.sway
    result.pelvis[1]-=shape.lower
    lift=rise
  for i,leg in result.legs.mpairs:
    let side = 2*i.float32-1
    let q = f-i.float32
    let local = q-2*floor((q+0.60)*0.5)
    let u = clamp((local-0.60)/0.8,0'f32,1'f32)
    let flex = sin(u*Turn*0.5)
    leg.support=ease(-0.60,-0.40,local)*ease(0.60,0.40,local)
    if rollToe:
      # Cycle zero is heel strike. Successive ankles no longer straddle
      # the hip symmetrically. More of the step trails behind at toe off.
      let cycle=(local+0.60)*0.5
      let apex=0.65+0.004*balance.delay
      let release=0.84+0.035*balance.delay
      let lever=ease(0.36,apex,cycle)
      let toe=shoe.push*lever*lever*ease(release,apex,cycle)
      let heel=shoe.landing*(ease(0.09,0,cycle)+ease(release,0.99,cycle))
      let angle=toe-heel
      let pivot=if angle>0:toeReach else: -heelReach
      let forward=pivot*(1-cos(angle))+ankleHeight*sin(angle)
      # Delay mid-swing without changing either contact time. The final
      # smoothstep still reaches zero horizontal speed at both pivots.
      let sweep=balance.footSweep(u)
      # The shoe passes close to the ground. Blend the toe and heel
      # arcs into one continuous swing, easing down onto the new heel.
      let air=0.013*balance.delay*ease(0.60,0.697,cycle)*ease(0.78,0.697,cycle)+
        flex*flex*(0.018+0.014*ease(0.55,0.75,u))+
        (0.009-0.0065*balance.delay)*ease(0.83,0.925,cycle)*ease(1,0.925,cycle)
      leg.toeDown=cycle>=0.09 and local<=0.60
      leg.heelDown=cycle<=0.36
      leg.planted=leg.toeDown and leg.heelDown
      leg.pitch= -angle
      leg.ankle=vec3(side*((shoe.width+shape.width)*0.5+forward*sin(footSplay)+0.009*flex*flex),
        ankleHeight*cos(angle)+pivot*sin(angle)+air*(1+shape.air),
        step*(2*cycle-shoe.lead-2*sweep)-forward*cos(footSplay))
      let radius=side*0.089
      let horizontal=radius*cos(result.tilt)
      leg.hip=result.pelvis+vec3(horizontal*cos(result.twist),
        -radius*sin(result.tilt),-horizontal*sin(result.twist))
    else:
      let roll = flex*(0.08+0.39*cos(u*Turn*0.5))
      leg.pitch = -roll
      leg.planted = u==0
      leg.ankle = vec3(side*0.083,ankleHeight+0.092*flex+0.019*sin(u*Turn),
                       step*(local-2*ease(0,1,u)))
      leg.toeDown=leg.planted
      leg.heelDown=leg.planted
      leg.hip=result.pelvis+vec3(side*0.089,-side*result.tilt*0.09,side*result.twist*0.11)
    # Straighten the supporting knee without moving the planted foot.
    # Both legs share the lower of their two vertical reach limits.
    let span=leg.ankle-leg.hip
    let ceiling=sqrt(reach*reach-span[0]*span[0]-span[2]*span[2])+span[1]-0.002
    # Blend into full extension without an acceleration spike at the limit.
    let overlap=if rollToe:max(0'f32,0.012-abs(lift-ceiling)) else:0'f32
    lift=min(lift,ceiling)-overlap*overlap/0.048
  result.pelvis[1]+=lift
  for i,leg in result.legs.mpairs:
    let side = 2*i.float32-1
    leg.hip[1]+=lift
    leg.solveKnee(thigh,shin,vec3(side*(if rollToe:0.034 else:0.081),0,-1))
