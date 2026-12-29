## Reactive balance on level ground. Distances are actor metres, +X left,
## +Y up, +Z forward. Input is a horizontal force at the mass centre.
import std/[math,macros]
import ./inertia
import ../../cg/modeling_capture_balance_nim/src/capture_balance_lib
export inertia, capture_balance_lib

type
  PushTrack* = proc(t:Tick):Vec3 {.closure,noSideEffect.}
  BalancePhase* = enum braced, unloading, stepping, accepting, lost
  BalanceRules* = object
    mass,height,width,clearance,swing,release,load,stride,threshold,arms:float64
    maxSteps:int
  Regroup* = object
    width,duration,clearance:float64
  BalanceSample* = object
    walking*:bool
    steps*:int
    pitch*:array[2,float32]
    normal*,forecast*:Plane
    stridePhase*,articulation*,legFollow*:float64
    blend,armFollow:float64
    closing*,regained*:bool
    riseFloor:float32
    phase*:BalancePhase
    momentum*:Momentum
    pelvisOffset*,commandVelocity*:Plane
    state*:PendulumState
    capture*,pressure*,force*,reserve*,pivot*,target*:Plane
    soles*:array[2,Vec3]
    leftShare*,gap*,response*:float64
    foot*,landings*:int
  BalanceTake* = ref object
    frames:seq[BalanceSample]
    ticks:int
    rules:BalanceRules
    articulated:bool
    config:DriveSettings
    manner:Gait
    armBuild:TorsoBuild
    shoulderFollow:float32
    chain:SwingChain
    stepTime:float64
  StepState = object
    onset:int
    start:Vec3
    initialShare,duration:float64

func balanceRules*(mass=73.0,height=0.94,width=0.19,clearance=0.078,
    swing=0.28,release=0.072,load=0.072,stride=0.55,threshold=0.012,
    counterbalance=1.0,maxSteps=4):BalanceRules =
  ## Set maxSteps to zero for the fixed-stance control. Timing in seconds.
  if not (mass in 35.0..160.0 and height in 0.65..1.25 and width in 0.14..0.36 and
      clearance in 0.03..0.15 and swing in 0.18..0.5 and release in 0.03..0.2 and
      load in 0.03..0.2 and stride in 0.15..0.65 and threshold in 0.001..0.06 and
      counterbalance in 0.0..1.0 and maxSteps in 0..32):
    raise newException(ValueError,"Invalid stance or recovery timing")
  BalanceRules(mass:mass,height:height,width:width,clearance:clearance,
    swing:swing,release:release,load:load,stride:stride,threshold:threshold,
    arms:counterbalance,maxSteps:maxSteps)

func regroup*(width=0.18,duration=0.39,clearance=0.055):Regroup =
  ## Bring the unloaded foot back beside the new support on level ground.
  if not (width in 0.14..0.24 and duration in 0.28..0.56 and clearance in 0.03..0.10):
    raise newException(ValueError,"Invalid closing step")
  Regroup(width:width,duration:duration,clearance:clearance)

func pushPulse*(start,full,release,stop:Tick,newtons:Vec3):ForcePulse =
  if newtons[1]!=0 or (newtons[0]==0 and newtons[2]==0):
    raise newException(ValueError,"Expected a nonzero horizontal push")
  forcePulse(start,full,release,stop,newtons)

macro shoveScore*(t:typed,body:untyped):untyped =
  ## Compile overlapping push cues. No runtime search or future peeking.
  let at=genSym(nskLet,"sampleTick")
  let sum=genSym(nskVar,"netPush")
  var code=newStmtList()
  code.add quote do:
    let `at`:Tick=`t`
    var `sum`:Vec3
  if body.len==0:error("Empty shove score",body)
  for row in body:
    if row.kind notin {nnkCall,nnkCommand} or row.len!=6 or not row[0].eqIdent("push"):
      error("Expected push start, full, release, stop, force",row)
    let pulse=genSym(nskConst,"pushCue")
    let call=newCall(bindSym"pushPulse",row[1],row[2],row[3],row[4],row[5])
    call.copyLineInfo(row)
    code.add quote do:
      const `pulse`=`call`
      `sum`=`sum`+forceAt(`pulse`,`at`)
  code.add sum
  result=nnkBlockStmt.newTree(newEmptyNode(),code)
  when defined(showBalanceExpansion):echo result.repr

func ground(v:Vec3):Plane=[v[0].float64,v[2].float64]
func plus(a,b:Plane):Plane=[a[0]+b[0],a[1]+b[1]]
func minus(a,b:Plane):Plane=[a[0]-b[0],a[1]-b[1]]
func scale(a:Plane,k:float64):Plane=[a[0]*k,a[1]*k]
func norm(a:Plane):float64=hypot(a[0],a[1])
func cap(a:Plane,d:float64):Plane=a.scale(min(1.0,d/max(1e-12,a.norm)))
func smooth(u:float64):float64 =
  let x=clamp(u,0.0,1.0)
  x*x*x*(10+x*(6*x-15))

const patch=[0.042,0.094]
func centre(foot:Vec3):Plane=foot.ground.plus([0.0,0.036])

func supportPoint*(f:BalanceSample,desired:Plane,lo=0.0,hi=1.0):PressurePoint =
  ## Conservative inscribed sole rectangles. An airborne foot has no load.
  let a=f.soles[0].centre
  let b=f.soles[1].centre
  if f.soles[0][1]>0:return pressure(desired,a,b,patch,1,1)
  if f.soles[1][1]>0:return pressure(desired,a,b,patch,0,0)
  pressure(desired,a,b,patch,lo,hi)

func placement(f:BalanceSample,r:BalanceRules,m:LinearPendulum,remaining:float64,
               start:Vec3):Plane =
  # Forecast the divergent component at weight acceptance using only
  # the current velocity. Do not assume any future external force.
  let fixed=f.soles[1-f.foot].centre
  let pivot=pressure(f.capture,fixed,fixed,patch).point
  let forecast=m.capture(m.evolve(f.state,pivot,remaining+r.load*0.45))
  let sign=2.0*f.foot.float64-1
  result=forecast.minus([0.0,0.036])
  result[0]=sign*max(sign*result[0],sign*fixed[0]+0.15)
  result=start.ground.plus(result.minus(start.ground).cap(r.stride))

include ./dynamicwalk

func poseRequest(f:BalanceSample,style:WalkStyle,r:BalanceRules,live:bool,manner=Gait(),
                 armBuild=TorsoBuild.byCut,shoulderFollow=0'f32,chain=SwingChain(),stepTime=0.52):WalkBeat =
  let x=f.state.position[0].float32
  let z=f.state.position[1].float32
  let side=f.commandVelocity[0].float32
  let forward=f.commandVelocity[1].float32
  let brace=f.response.float32
  let control=r.arms.float32
  # A steady forward stride carries the pelvis under the trunk. Preserve
  # the stronger forward counterbalance for launch and standing recovery.
  let tilt=clamp((0.20-0.164*f.legFollow.float32)*forward+4*f.reserve[1].float32,-0.20'f32,0.24'f32)
  let lean=clamp(0.19*side+5*f.reserve[0].float32,-0.20'f32,0.20'f32)
  let drift=f.soles[1][2]-f.soles[0][2]
  var pose=Stance(incline:0.025+tilt+0.064*brace,bank: -lean,turn:drift*0.28,
    pelvicTurn: -0.15*drift,rounding:0.029*brace)
  for i,arm in pose.arms.mpairs:
    let sign=2*i.float32-1
    let counter=clamp(forward*0.98+f.reserve[1].float32*60,-0.58'f32,0.95'f32)
    let spread=clamp(0.29*brace-sign*(0.48*side+30*f.reserve[0].float32),0'f32,0.84'f32)
    arm=ArmPose(swing: -0.12+control*(counter+0.27*brace-sign*drift*brace),
      flexion:0.09+0.37*brace*control,outward:0.06+control*spread,carry:0.13+control*spread*0.29)
    if live:
      # Abduct the arm with the thigh as the stance widens. Estimate the
      # upper leg angle from the added half-span, with a smooth onset.
      let span=max(0'f32,0.5*(f.soles[1][0]-f.soles[0][0]-r.width.float32)-0.012)
      let abduction=arctan2(span,style.thigh+style.shin)
      arm.outward+=0.46*abduction*ease(0,0.06,span)
    pose.shoulders[i]=shoulderPose(0.087*brace*control,0.10*brace*control)
  let arms=float32(f.armFollow*f.articulation)
  if f.walking:
    style.counterSwing(pose,manner,drift,f.blend.float32)
    pose.bank*=1-0.65*f.blend.float32
    style.carryStride(pose,manner,f.stridePhase,f.articulation.float32,f.armFollow.float32,armBuild,shoulderFollow,chain,stepTime)
    # Keep a protective arm and trunk response available during gait.
    let flinch=f.blend.float32*brace*control
    pose.incline+=0.085*flinch
    # A wide recovery step abducts the thigh even after the flinch decays.
    # Restore clearance lost when the stride overrides the braced posture.
    let wide=max(0'f32,f.soles[1][0]-f.soles[0][0]-r.width.float32)
    let guard=if armBuild==TorsoBuild.byCut:0'f32
              else:arms*ease(0,0.008,wide)*arctan2(wide,style.thigh+style.shin)
    for i,arm in pose.arms.mpairs:
      let side=2*i.float32-1
      let lateral=clamp(f.commandVelocity[0].float32*2,-0.38'f32,0.38'f32)
      arm.outward+=(0.44-arms*(0.17+side*lateral*0.32))*flinch+guard
      arm.swing+=(0.42-0.20*arms)*flinch
      arm.flexion+=(0.25+0.05*arms)*flinch
  # Approximate upper mass displacement about the pelvis. The shoe
  # anchors stay in the floor frame through single and double support.
  let middle=(f.soles[0]+f.soles[1])*0.5
  let left=if f.soles[0][1]>0:1'f32 elif f.soles[1][1]>0:0'f32 else:f.leftShare.float32
  let reserve=(0.006+0.005*ease(0.525,0.58,abs(drift)))*f.legFollow.float32
  result=style.plantedBeat(f.soles,pose,left,max(f.riseFloor,0.019+0.089*brace*(1-f.blend.float32)),
    middle[2]-z+0.15*tilt-f.pelvisOffset[1].float32,phase=0,hang=0.35,pelvisMix=0.5,
    lateralOffset=x-middle[0]-0.15*lean+f.pelvisOffset[0].float32,
    extensionReserve=(if live:0.024'f32-0.016*f.blend.float32+reserve else:0.002'f32),solePitch=f.pitch)
  result.supportDrive=f.legFollow.float32
  if arms>0:
    result.relaxHands(style,f.stridePhase,arms)
    if armBuild!=TorsoBuild.byCut:result.followThrough(chain,arms)

proc integrateBalance(push:PushTrack,last:Tick,rules:BalanceRules,ticks:int,
                      style:WalkStyle,build:TorsoBuild,plan:MassPlan,live,feedback:bool,close=Regroup(),walk=WalkingIntent()):BalanceTake =
  ## Integrate causally. A lost sample terminates the standing model and is
  ## retained as a failure diagnostic. No replacement step is fabricated.
  if push==nil or int64(last)<=0 or ticks notin [25,50,100] or int64(last) mod ticks!=0 or
      rules.mass<=0:raise newException(ValueError,"Invalid balance bake")
  let r=rules
  var model=pendulum(r.height)
  let dt=ticks.float64/48000
  result=BalanceTake(ticks:ticks,rules:r,articulated:live)
  var f=BalanceSample(foot: -1,leftShare:0.5)
  for i in 0..1:f.soles[i]=vec3((i.float32-0.5)*r.width.float32,0,0)
  var cfg=driveSettings(mass=r.mass,balance=0,reactive=true)
  if walk.speed>0 and not walk.waitForCatch:cfg.legs=walk.legs
  result.config=cfg
  result.manner=walk.manner
  result.shoulderFollow=walk.shoulderFollow.float32
  result.chain=walk.chain
  result.stepTime=walk.period
  result.armBuild=if walk.fitArms:build else:TorsoBuild.byCut
  var cycle:Exchange
  var stream:MotorStream
  var prior:BodyCloud
  var step:StepState
  var crouch=0'f32
  var transfer=false
  var supportGoal:Plane
  for k in 0..int(int64(last) div ticks):
    let force=push(Tick(k*ticks))
    if not isFinite(force) or force[1]!=0:raise newException(ValueError,"Invalid horizontal force")
    f.force=force.ground
    f.capture=model.capture(f.state)
    let rest=f.soles[0].ground.plus(f.soles[1].ground).scale(0.5)
    let outside=f.capture.minus(f.supportPoint(f.capture).point)
    f.gap=outside.norm
    # Reach and divergence limits end the controlled standing take.
    if f.state.position.minus(rest).norm>0.39 or f.gap>0.56 or f.state.velocity.norm>2.1:
      f.phase=lost
      result.frames.add f
      break
    let share=if f.foot==1:f.leftShare else:1-f.leftShare
    var want,next:Plane
    if walk.speed>0 and (f.walking or not walk.waitForCatch or
        (f.regained and f.phase==braced and f.force.norm==0 and f.gap==0 and
         f.state.velocity.norm<0.16 and share>=0.32)):
      if not f.walking and cfg.legs!=walk.legs:
        cfg=cfg.withLegEffort(Tick(k*ticks),walk.legs)
        result.config=cfg
      want=f.exchange(cycle,walk,r,k,dt)
      if f.phase==lost:
        result.frames.add f
        break
      let effort=min(1.0,f.force.norm/250+abs(f.state.velocity[0])*0.25)
      f.response+=(effort-f.response)*(1-exp(-dt/0.14))
    else:
      if f.phase==braced and f.gap>r.threshold and f.landings<r.maxSteps:
        transfer=false
        f.closing=false
        f.regained=false
        # Prefer the foot on the displaced side. For a sagittal push
        # advance the trailing foot to avoid an ever widening stance.
        if abs(outside[0])>0.002:f.foot=int(outside[0]>0)
        else:
          let lead=(f.soles[1][2]-f.soles[0][2]).float64*outside[1]
          f.foot=if abs(lead)<1e-6:1-f.landings mod 2 else:int(lead<0)
        step=StepState(onset:k,start:f.soles[f.foot],initialShare:f.leftShare)
        f.phase=unloading
      # After accepting the catch, steer the capture point toward that
      # foot. Abort preparation whenever another catch takes priority.
      if close.width>0 and f.phase==braced and f.landings>0 and not f.regained and
          f.landings<r.maxSteps and f.force.norm==0 and f.gap<=r.threshold:
        let anchor=f.soles[f.foot].ground
        let across=1.0-2*f.foot.float64
        let destination=anchor.plus([across*close.width,0.0])
        let distance=destination.minus(f.soles[1-f.foot].ground).norm
        if distance<0.05:
          f.regained=true
        elif distance<=r.stride:
          transfer=true
          supportGoal=anchor.plus([across*0.018,0.012])
          let sole=f.soles[f.foot].centre
          let residual=f.capture.minus(pressure(f.capture,sole,sole,patch).point)
          if residual.norm<0.006 and f.state.velocity.norm<0.42:
            f.foot=1-f.foot
            step=StepState(onset:k,start:f.soles[f.foot],initialShare:f.leftShare)
            f.phase=unloading
            f.closing=true
            f.target=destination
      let elapsed=(k-step.onset).float64*dt
      let fixed=float64(1-f.foot)
      var lo=0.0
      var hi=1.0
      if f.phase==unloading:
        let x=smooth(elapsed/r.release)
        lo=step.initialShare+(fixed-step.initialShare)*x
        hi=lo
        if elapsed>=r.release:
          f.phase=stepping
          step.onset=k
          # Shorten the swing if staying on the opposite foot would let
          # the divergent mode outrun a reachable landing.
          step.duration=r.swing
          let centre=f.soles[1-f.foot].centre
          let plant=pressure(f.capture,centre,centre,patch).point
          let span=f.capture.minus(plant).norm
          if span>0:
            let horizon=ln(0.82*r.stride/span)*sqrt(r.height/9.81)
            step.duration=clamp(horizon,0.18,r.swing)
          if f.closing:step.duration=close.duration
          else:f.target=f.placement(r,model,step.duration,step.start)
      if f.phase==stepping:
        let u=min(1.0,(k-step.onset).float64*dt/step.duration)
        # Retarget only during early swing while there is time to redirect.
        if u<0.55 and not f.closing:
          let goal=f.placement(r,model,step.duration*(1-u),step.start)
          f.target=f.target.plus(goal.minus(f.target).scale((1-smooth(u/0.55))*min(1.0,dt/0.012)))
        let x=step.start.ground.plus(f.target.minus(step.start.ground).scale(smooth(u)))
        let lift=(if f.closing:close.clearance else:r.clearance)*16*u*u*(1-u)*(1-u)
        f.soles[f.foot]=vec3(x[0].float32,lift.float32,x[1].float32)
        lo=fixed
        hi=fixed
        if u>=1:
          f.phase=accepting
          step.onset=k
          inc f.landings
          transfer=false
      if f.phase==accepting:
        let transferred=(k-step.onset).float64*dt/r.load
        let x=smooth(transferred)
        lo=fixed*(1-x)
        hi=lo+x
        if transferred>=1:
          f.phase=braced
          f.regained=f.closing
          f.closing=false
      f.gap=f.capture.minus(f.supportPoint(f.capture).point).norm
      let midpoint=f.soles[0].ground.plus(f.soles[1].ground).scale(0.5)
      let desired=if transfer:f.capture.plus(f.capture.minus(supportGoal).scale(1.65))
                  else:f.capture.plus(f.capture.minus(midpoint).scale(1.22))
      let contact=f.supportPoint(desired,lo,hi)
      f.pressure=contact.point
      f.leftShare=contact.fraction
      let effort=min(1.0,1.54*f.state.velocity.norm+f.gap*3.0)
      f.response+=(effort-f.response)*(1-exp(-dt/(if effort>f.response:0.06 else:0.23)))
      want=desired
      f.riseFloor=0
      if f.closing and f.phase==stepping:
        # Do not spring upward when lifting the outstretched foot suddenly
        # frees the knee limit. Ease out of its previous height constraint.
        if k==step.onset:
          crouch=style.shin+style.thigh+ankleHeight-result.frames[^1].poseRequest(style,r,true).gait.pelvis[1]
        let u=(k-step.onset).float64*dt/step.duration
        let relaxed=0.019'f32+0.089*f.response.float32
        f.riseFloor=relaxed+(crouch-relaxed)*(1-smooth(u)).float32
    if live:
      # Trial poses start at the same motor state. Only the converged tick
      # commits. Move the pelvis under the mass centre, keeping shoe anchors.
      f.commandVelocity=f.commandVelocity.plus(f.state.velocity.minus(f.commandVelocity).scale(1-exp(-dt/0.045)))
      var trial:MotorStream
      var cloud:BodyCloud
      let old=f.momentum.angular
      for iteration in 0..9:
        let request=f.poseRequest(style,r,live,walk.manner,result.armBuild,result.shoulderFollow,result.chain,result.stepTime)
        if k==0:stream=motorStream(style,build,request,cfg,ticks=ticks)
        trial=stream
        let pose=trial.stepMotion(style,request,cfg)
        cloud=pose.massCloud(style,build,r.mass,plan)
        if k==0:prior=cloud
        f.momentum=centroidal(prior,cloud,dt)
        let c=f.momentum.centre
        let residual=f.state.position.minus([c[0],c[2]])
        if residual.norm<2e-7:break
        if iteration==9:
          if residual.norm>0.0001:raise newException(ValueError,"Mass centre closure failed")
          break
        f.pelvisOffset=f.pelvisOffset.plus(residual.scale(1.2))
      stream=trial
      prior=cloud
      # About the mass centre, H'x = mg(z-pz)-mh*z'' and
      # H'z = mh*x''-mg(x-px). Apply the change over one causal interval.
      let h=f.momentum.angular
      f.normal=stream.normalLoads
      if f.walking:
        let total=f.normal[0]+f.normal[1]
        if total<1e-6:
          f.phase=lost
          result.frames.add f
          break
        f.pressure=f.contactPivot(want,f.normal[1]/total)
      f.pivot=f.pressure
      if feedback:f.pivot=f.pressure.plus([old[2]-h[2],h[0]-old[0]].scale(1/(r.mass*9.81*dt)))
      model=pendulum(f.momentum.centre[1])
    else:
      f.commandVelocity=f.state.velocity
      let need=want.minus(f.pressure)
      let rate=need.scale(0.55*r.arms).minus(f.reserve.scale(5)).cap(0.032*r.arms)
      next=f.reserve.plus(rate.scale(dt)).cap(0.007*r.arms)
      f.pivot=f.pressure.plus(next.minus(f.reserve).scale(1/dt))
    result.frames.add f
    f.reserve=next
    var acceleration=f.force.scale(1/r.mass)
    if f.walking:
      let extra=(f.normal[0]+f.normal[1])/r.mass-9.81
      acceleration=acceleration.plus(f.state.position.minus(f.pressure).scale(extra/f.momentum.centre[1]))
    f.state=model.evolve(f.state,f.pivot,dt,acceleration)

proc dynamicWalk*(push:PushTrack,last:Tick,style:WalkStyle,build:TorsoBuild,
                  intent:WalkingIntent,rules=balanceRules(),plan=actorMass,ticks=100):BalanceTake =
  if intent.speed<=0:raise newException(ValueError,"Missing walking intent")
  discard plan.checkedMass
  integrateBalance(push,last,rules,ticks,style,build,plan,true,true,regroup(),intent)

proc recoverBalance*(push:PushTrack,last:Tick,rules=balanceRules(),ticks=100):BalanceTake =
  ## Fixed-height reference model with a bounded counterbalance reserve.
  integrateBalance(push,last,rules,ticks,WalkStyle(),TorsoBuild.byCut,actorMass,false,false)

proc recoverArticulated*(push:PushTrack,last:Tick,style:WalkStyle,build:TorsoBuild,
                         rules=balanceRules(),plan=actorMass,ticks=100,feedback=true,
                         close=Regroup()):BalanceTake =
  ## Feed fitted, motor-driven segment momentum back into support and landing.
  ## feedback=false isolates angular momentum while retaining the same pose closure.
  discard plan.checkedMass
  integrateBalance(push,last,rules,ticks,style,build,plan,true,feedback,close)

func lastBalanceTick*(take:BalanceTake):Tick=Tick(take.frames.high*take.ticks)

func balanceAt*(take:BalanceTake,t:Tick):BalanceSample =
  ## Sample continuous motion between steps. Force, pivot, pressure and
  ## controller decisions are held for the integration interval.
  let tick=clamp(int64(t),0'i64,int64(take.lastBalanceTick))
  let n=int(tick div take.ticks)
  result=take.frames[n]
  let u=(tick mod take.ticks).float64/take.ticks.float64
  if u==0:return
  let b=take.frames[n+1]
  template interpolate(x,y:untyped)=x=x+(y-x)*u
  interpolate(result.leftShare,b.leftShare)
  interpolate(result.response,b.response)
  interpolate(result.blend,b.blend)
  interpolate(result.stridePhase,b.stridePhase)
  interpolate(result.articulation,b.articulation)
  interpolate(result.legFollow,b.legFollow)
  interpolate(result.riseFloor,b.riseFloor)
  for j in 0..1:
    interpolate(result.state.position[j],b.state.position[j])
    interpolate(result.state.velocity[j],b.state.velocity[j])
    interpolate(result.capture[j],b.capture[j])
    interpolate(result.commandVelocity[j],b.commandVelocity[j])
    interpolate(result.pelvisOffset[j],b.pelvisOffset[j])
    interpolate(result.reserve[j],b.reserve[j])
    interpolate(result.pitch[j],b.pitch[j])
    result.soles[j]=result.soles[j]+(b.soles[j]-result.soles[j])*u.float32
  result.gap=result.capture.minus(result.supportPoint(result.capture).point).norm

func recoveryMotors*(take:BalanceTake):DriveSettings =
  ## The pressure solution has already assigned the stance loads.
  take.config

func recoveryBeat*(take:BalanceTake,style:WalkStyle,t:Tick):WalkBeat =
  take.balanceAt(t).poseRequest(style,take.rules,take.articulated,take.manner,take.armBuild,take.shoulderFollow,take.chain,take.stepTime)

type
  WalkOn* = object
    manner:Gait
    speed,minShare:float32
  Continuation* = object
    recovery:BalanceTake
    style:WalkStyle
    speed:float32
    first:int
    start:Tick

func walkOn*(manner:Gait,speed=1.08'f32,minShare=0.32'f32):WalkOn =
  ## Stage metres per second before gait tempo, load on the closing foot.
  if speed notin 0.65'f32..1.45'f32 or minShare notin 0.20'f32..0.48'f32:
    raise newException(ValueError,"Invalid departure speed or support fraction")
  WalkOn(manner:manner,speed:speed,minShare:minShare)

template walkOn*(kind:static[GaitKind],speed:static[float32]=1.08'f32):WalkOn =
  const spec=walkOn(gait(kind),speed)
  spec

func continueFrom*(take:BalanceTake,style:WalkStyle,direction:WalkOn):Continuation =
  ## A single transition from articulated support to directed gait.
  ## Report later shoves explicitly, rather than silently ignoring them.
  if take==nil or direction.speed<=0 or not take.articulated:
    raise newException(ValueError,"Expected articulated balance and walking direction")
  result=Continuation(recovery:take,style:style.withGait(direction.manner),start:Tick(-1))
  result.speed=result.style.walkingSpeed(direction.speed)
  for k,f in take.frames:
    if int64(result.start)>=0:
      if f.force.norm!=0 or not f.regained:
        raise newException(ValueError,"New disturbance after departure")
    elif f.regained and f.phase==braced and f.force.norm==0 and f.gap==0:
      let share=if f.foot==1:f.leftShare else:1-f.leftShare
      if share>=direction.minShare and f.state.velocity.norm<0.16:
        result.start=Tick(k*take.ticks)
        result.first=1-f.foot

func departureTick*(path:Continuation):Tick =
  ## Negative while there is no successful transfer.
  path.start

func continuedBeat*(path:Continuation,t:Tick):WalkBeat =
  ## Keep the residual settling motion until the first walking contact.
  let pose=path.recovery.recoveryBeat(path.style,t)
  if int64(path.start)<0 or int64(t)<=int64(path.start):return pose
  path.style.departBeat(pose,path.first,path.speed*(int64(t)-int64(path.start)).float32/48000)
