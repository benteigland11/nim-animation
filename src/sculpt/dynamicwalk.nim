## Included by recovery. A walking intent supplies a period and preferred speed.
## The same balance state, mass cloud and motor stream cross every exchange.
import ../../cg/modeling_capture_stride_nim/src/capture_stride_lib

import ../../cg/modeling_periodic_channel_nim/src/periodic_channel_lib
type StepCycle* = object
  drop:PeriodicChannel[11]
  advance,heel,toe,fold,clearance:float64

func stepCycle*(dropMm:array[11,float64],advanceMm=75.0,heel=0.20,toe=0.42,
                fold=0.32,clearanceMm=70.0):StepCycle =
  ## Heel to opposite heel in tenths of a step, including the repeated end.
  ## Drop is measured below a straight leg. Advance shifts the target centre
  ## of pressure forward from launch. Pitch magnitudes are in radians.
  for v in dropMm:
    if v notin 18.0..95.0:raise newException(ValueError,"Invalid pelvis drop in mm")
  if advanceMm notin 0.0..100.0 or heel notin 0.0..0.4 or toe notin 0.0..0.7 or
      fold notin 0.0..0.6 or toe+fold>1 or clearanceMm notin 25.0..110.0:
    raise newException(ValueError,"Invalid pressure, foot roll or toe clearance")
  StepCycle(drop:periodicChannel(dropMm),advance:advanceMm*0.001,
    heel:heel,toe:toe,fold:fold,clearance:clearanceMm*0.001)

# Fit to the driven pelvis, projected joint angles and returning ankle of
# CMU 02_01. These are controller targets, not recorded joint positions.
const
  measuredDrop = [44.0,46,44,40,36,34,32,32,31,36,44]
  measuredStep* = stepCycle(measuredDrop)

func stepForSpan*(span,legLength:float64):StepCycle =
  ## Local metres per footfall and hip-to-ankle length. On short steps
  ## keep the loaded leg taller and let the toe skim closer to the floor.
  if span notin 0.0..0.60 or legLength notin 0.1..3.0:
    raise newException(ValueError,"Invalid step span or leg length")
  let stride=clamp(span/(0.68*legLength),0.42,1.0)
  let vault=stride*stride
  var drop:array[11,float64]
  # Keep the cushioning at weight acceptance. Scaling the entire curve
  # forces the planted leg to dip abruptly at the limit of extension.
  for i,d in measuredDrop:drop[i]=max(18.0,d-(46.0-d)*(1-vault)*1.6)
  stepCycle(drop,heel=measuredStep.heel*stride,toe=measuredStep.toe*stride,
    fold=measuredStep.fold*stride,clearanceMm=max(25.0,1000*measuredStep.clearance*vault))

func compressionAt(cycle:StepCycle,phase,span:float64):float32 =
  let p=2*phase
  let extra=max(0.0,span-0.52)*0.25
  (0.001*cycle.drop.sampleCycle(p)+extra*(0.65+0.35*cos(p*2*PI))).float32

type
  WalkingIntent* = object
    cycle:StepCycle
    chain:SwingChain
    manner:Gait
    speed,period,width,mobility,armFollow,shoulderFollow:float64
    legs:Effort
    waitForCatch,fitArms:bool
  Exchange = object
    start,onset:int
    support,firstSupport:int
    origin:Vec3
    braking,duration,initialShare,progress,pace:float64

func walkingIntent*(manner:Gait,speed=1.0,period=0.52,width=0.155,
                    afterRecovery=false,legs=effort(rise=0.009,release=0.012),mobility=1.0,
                    armFollow=1.0,fitArms=true,shoulderFollow=1.0,cycle=measuredStep,chain=swingChain()):WalkingIntent =
  ## Speed in actor m/s, step time in seconds and separation in metres.
  ## Mobility blends span-driven posture (0) into the captured torso
  ## posture (1). Both modes retain full leg regulation.
  ## Arm follow blends the original pendular arms (0) with the fitted
  ## elbow, shoulder and hand paths (1) during the mobile stride.
  ## Fit arms adjusts shoulder pitch and clearance to the measured block.
  ## Shoulder follow links the moving clavicle and blade to the fitted arm.
  ## Chain sets the shoulder share, elbow trail and passive wrist response.
  ## SwingChain() keeps the earlier capture fit for comparison.
  ## After a catch, apply the requested effort only at walking onset.
  if not (speed in 0.55..1.25 and period in 0.44..0.64 and speed*period<=0.60 and
          width in 0.12..0.21 and mobility in 0.0..1.0 and armFollow in 0.0..1.0 and
          shoulderFollow in 0.0..1.0 and legs.rise>0 and cycle.clearance>0):
    raise newException(ValueError,"Invalid walking intent")
  let checked=effort(legs.strength,legs.brace,legs.rise,legs.release)
  WalkingIntent(chain:chain,cycle:cycle,manner:manner,speed:speed,period:period,width:width,
                waitForCatch:afterRecovery,legs:checked,mobility:mobility,armFollow:armFollow,fitArms:fitArms,
                shoulderFollow:shoulderFollow)

template walkingIntent*(kind:static[GaitKind],speed:static[float64]=1.0,
                        period:static[float64]=0.52,width:static[float64]=0.155,
                        afterRecovery:static[bool]=false,
                        legs:static[Effort]=effort(rise=0.009,release=0.012),
                        mobility:static[float64]=1.0,armFollow:static[float64]=1.0,
                        fitArms:static[bool]=true,shoulderFollow:static[float64]=1.0,
                        cycle:static[StepCycle]=measuredStep,chain:untyped=swingChain()):WalkingIntent =
  # Expand the chain expression inside the checked constant so nested
  # constructor failures propagate through Nim's overload resolution.
  const intent=walkingIntent(gait(kind),speed,period,width,afterRecovery,legs,mobility,armFollow,fitArms,shoulderFollow,cycle,chain)
  intent

func contactPivot(f:BalanceSample,want:Plane,share:float64):Plane =
  # A pitched shoe supports load only on its contacting edge.
  let centre=f.soles[0].ground.scale(1-share).plus(f.soles[1].ground.scale(share))
  let offset=want.minus(centre)
  for i in 0..1:
    let fraction=if i==1:share else:1-share
    if fraction<=0:continue
    let a=f.pitch[i]
    let mark=f.soles[i].ground
    var point=mark
    if a==0:
      point[0]+=clamp(offset[0],-patch[0],patch[0])
      point[1]+=clamp(offset[1],-0.058,0.13)
    else:
      let d=float64(if a>0:toeReach else: -heelReach)
      point[0]+=float64(2*i-1)*d*sin(footSplay)
      point[1]+=d*cos(footSplay)
    result=result.plus(point.scale(fraction))

func exchange(f:var BalanceSample,s:var Exchange,plan:WalkingIntent,
              r:BalanceRules,k:int,dt:float64):Plane =
  const transfer=5.0/48 # double support, seconds
  if not f.walking:
    f.walking=true
    s=Exchange(start:k,onset:k,support:max(0,f.foot))
    s.firstSupport=s.support
    f.stridePhase=s.support.float64*0.5
    f.foot=1-s.support
    f.phase=unloading
  f.riseFloor=0
  let age=(k-s.start).float64*dt
  f.blend=smooth(age/0.39)
  let h=f.momentum.angular
  let height=if f.momentum.centre[1]>0:f.momentum.centre[1] else:r.height
  # Forecast with total angular momentum about the ground. Subtracting
  # internal spin at propagation time keeps limb motion in the actual COM.
  let rate=sqrt(9.81/height)
  let velocity=f.state.velocity.plus([-h[2],h[0]].scale(1/(r.mass*height)))
  let xi=f.state.position.plus(velocity.scale(1/rate))
  f.forecast=xi
  let stride=plan.speed*plan.period
  let cycle=plan.cycle
  # One forefoot offset for divergence, pressure and the next foot mark.
  let travel=0.026+cycle.advance*smooth(age/1.65)
  let elapsed=(k-s.onset).float64*dt
  let stance=f.soles[s.support].ground
  let sign=2.0*s.support.float64-1
  let orbit=supportOrbit(height,plan.period,plan.width,plan.speed,s.support==1)
  let entry=orbit.divergence(transfer/2)
  let goal=stance.plus(entry).plus([0.0,travel])
  if f.phase==unloading:
    # Move pressure towards the departing shoe to accelerate across to stance.
    result=xi.plus(xi.minus(goal).scale(1.9))
    let p=f.supportPoint(result)
    let ready=abs(xi[0]-goal[0])<0.015 and xi[1]>=goal[1]-0.035
    f.leftShare=p.fraction
    if ready or elapsed>0.68:
      f.phase=accepting
      s.onset=k
      s.initialShare=f.leftShare
    return
  let startPhase=0.5*float64(s.firstSupport+f.steps)
  let shared=transfer/plan.period
  if f.phase==accepting:
    let u=min(1.0,elapsed/transfer)
    f.stridePhase=startPhase+0.5*shared*u
    if f.steps>0:f.riseFloor=cycle.compressionAt(f.stridePhase,stride)
    let initial=if f.steps==0:s.initialShare else:float64(f.foot)
    f.leftShare=initial+(s.support.float64-initial)*smooth(u/0.85)
    result=xi.plus(xi.minus(goal).scale(2.0))
    if f.steps>0:
      f.pitch[s.support]= -cycle.heel.float32*(1-smooth(u/0.77)).float32
      f.pitch[f.foot]=(cycle.toe*u*u*(0.72+0.28*u)).float32
    if u<1:return
    # Only release the trailing toe once the other leg actually carries load.
    if f.normal[s.support]<0.94*(f.normal[0]+f.normal[1]):
      if elapsed>2*transfer:f.phase=lost
      return
    f.leftShare=s.support.float64
    f.phase=stepping
    s.onset=k
    s.origin=f.soles[f.foot]
    # Reach earlier when momentum outruns the intended orbit.
    let advance=clamp((xi[1]-goal[1])*0.55,0.0,0.085)
    s.duration=plan.period-transfer-advance
    s.braking=0
    s.progress=0
    s.pace=1
  let t=(k-s.onset).float64*dt
  if t>0:
    # Accelerate the swing into excess forward momentum. A braking impulse
    # buys a longer support interval. Integrate phase, never rewind it.
    let error=xi[1]-stance[1]-travel-orbit.divergence(t+transfer/2)[1]
    let pace=1+clamp((error-clamp(error,-0.035,0.035))*1.8,-0.16,0.20)
    s.pace+=(pace-s.pace)*(1-exp(-dt/0.048))
    s.progress+=s.pace*dt/s.duration
  let u=min(1.0,s.progress)
  f.stridePhase=startPhase+0.5*(shared+(1-shared)*u)
  # A rigid upper body still needs full regulation of stance and leg reach.
  f.legFollow=if f.steps==0:smooth(u) else:1.0
  f.articulation=plan.mobility*f.legFollow
  f.armFollow=plan.armFollow
  # Anticipate knee compression before impact instead of requesting
  # a sudden vertical correction when the far shoe reaches the floor.
  if f.steps==0:
    let landing=0.001*cycle.drop.sampleCycle(0)+max(0.0,stride-0.52)*0.26
    f.riseFloor=(0.023+(landing-0.023)*smooth((u-0.17)/0.75)).float32
  else:
    f.riseFloor=cycle.compressionAt(f.stridePhase,stride)
  let remaining=s.duration*(1-u)/s.pace+transfer/2
  let base=stance.plus([0.0,travel])
  let desired=base.plus(orbit.divergence(t+transfer/2))
  result=base.plus(xi.minus(desired).scale(1.52))
  let pivot=f.contactPivot(result,f.leftShare)
  # Project the lost forward velocity over the time to a stable support.
  # Keep the shorter target until this heel has landed.
  s.braking=clamp(s.braking-f.force[1]*dt/r.mass,0.0,0.36)
  if u<0.83:
    var next=orbit.nextSupport(xi,pivot,remaining)
    next[0]=stance[0]-sign*clamp(sign*(stance[0]-next[0]),0.115,0.33)
    next[1]=stance[1]+clamp(next[1]-travel-stance[1]-s.braking*plan.period*0.56,0.075,0.64)
    if t==0:f.target=next
    else:
      let gain=(1-smooth((u-0.48)/0.35))*(1-exp(-dt/0.038))
      f.target=f.target.plus(next.minus(f.target).scale(gain))
  # Hold the heel behind the hip through knee folding. The correction
  # and its first derivative vanish at both fixed contact points.
  var path=u*u*(3-2*u)
  if f.steps>0:
    path-=(0.081-0.114*smooth((u-0.20)/0.54))*16*u*u*(1-u)*(1-u)
  let mark=s.origin.ground.plus(f.target.minus(s.origin.ground).scale(path))
  # Reserve knee travel when the planned heel strike is ahead of the
  # projected hip. Start lowering while the shoe can still be redirected.
  let ahead=f.target[1]-f.state.position[1]-plan.speed*s.duration*(1-u)
  let brake=smooth((ahead-0.248)/0.07)*smooth((u-0.28)/0.35)
  f.riseFloor+=float32(0.030*brake*smooth((1-u)/0.27))
  let clearance=0.011*brake*smooth((1-u)/0.19)
  let taper=min(0.036,cycle.clearance*0.6)
  let air=clearance+(cycle.clearance-taper*smooth((u-0.54)/0.28))*16*u*u*(1-u)*(1-u)
  f.soles[f.foot]=vec3(mark[0].float32,air.float32,mark[1].float32)
  let push=if f.steps==0:0.0 else:cycle.toe+cycle.fold*(1-(1-min(1.0,u/0.21))^2)
  f.pitch[f.foot]=(push*(1-smooth((u-0.20)/0.48))-cycle.heel*smooth((u-0.65)/0.23)).float32
  if u==1:
    inc f.steps
    inc f.landings
    f.phase=accepting
    swap(f.foot,s.support)
    s.onset=k
