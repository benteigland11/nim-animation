## A fixed support schedule and pressure path, iterated against the rig.
import std/[math,strutils]
import ./[api,machine_landing]
import ../../cg/modeling_capture_balance_nim/src/[pressure_path,capture_balance_lib]
import ../../cg/modeling_centroidal_momentum_nim/src/contact_strength
export machine_landing,contact_strength

type
  StepPlan* = object
    lift*,seat*,finish*,clearance*:float32
    travel*:Vec3
    foot*:int
    skid*:GroundBrake
    pitchRate*:float32  ## Upper-body rate carried by the loaded strut in degrees/s.
    rollThrough*:float32  ## Pitch excursion (degrees) available through first strike.
  StepCarry* = object
    pitch*,head*,arms*:float32  ## Chest about hips, local neck and shoulder corrections (degrees).
  StepSolution* = object
    shifts*:seq[Vec3]
    margin*,friction*:float64
    passes*:int
    strength*:StrengthReport

func scheduledStep(foot:int,travel:Vec3,lift,seat,finish,clearance:float32):StepPlan =
  if not (foot in 0..1 and seat>lift and seat>0 and finish>seat and
          clearance>0 and travel[1]==0 and length(travel)>0 and
          length(travel)+finish+clearance<Inf):
    raise newException(ValueError,"Invalid recovery step")
  StepPlan(foot:foot,travel:travel,lift:lift,seat:seat,finish:finish,clearance:clearance)

func stepPlan*(foot:int,travel:Vec3,lift,seat,finish,clearance:float32):StepPlan =
  if not (lift>0):raise newException(ValueError,"Expected a post-impact lift")
  scheduledStep(foot,travel,lift,seat,finish,clearance)

func slidingCatch*(foot:int,travel:Vec3,prelift,seat,finish,clearance:float32,
                   skid:GroundBrake,rollThrough=0'f32):StepPlan =
  ## The support boot starts braking at t=0, while its mate is already
  ## airborne. Travel is relative to the sliding support, never world space.
  if not (prelift>0 and seat>0 and seat<skid.duration and skid.duration<=finish and
          skid.velocity[1]==0 and length(skid.velocity)>0 and rollThrough>=0 and
          prelift+rollThrough+length(skid.velocity)<Inf):
    raise newException(ValueError,"Invalid sliding catch")
  result=scheduledStep(foot,travel,-prelift,seat,finish,clearance)
  result.skid=skid
  result.rollThrough=rollThrough

func ease*(u:float32):float32 =
  let x=clamp(u,0'f32,1)
  x*x*x*(10+x*(-15+6*x))

func stepCarry*(p:StepPlan,landing:Landing,age:float32,
                share=0.305'f32,unwind=0.58'f32,
                prepare=3'f32,follow=1'f32):StepCarry =
  ## Translate the forward capture distance into an articulated catch.
  ## Prepare during descent, carry the trunk past foot strike and catch up
  ## as the free leg swings. The head and arms counterrotate with a lag.
  ## prepare is measured in suspension stroke times before touchdown.
  ## follow scales the body response time after it. Use prepare=0 to
  ## start at contact if the impact is unexpected.
  ## Evaluate this INSIDE the pressure solve so the masses actually move.
  if not (share in 0'f32..1'f32 and unwind in 0'f32..1'f32):
    raise newException(ValueError,"Expected a fractional chest share and recovery")
  if not (prepare>=0 and follow>0 and prepare+follow<Inf):
    raise newException(ValueError,"Invalid preparation or follow-through")
  if age>=p.finish:return
  let height=landing.airborne(landing.touch).centre[1]
  let speed=landing.start.velocity[2]
  if speed*p.travel[2]<=0:return
  let reach=pendulum(height,fallG).capture(PendulumState(velocity:[0.0,speed.float64]))[1].float32
  let lever=clamp(reach,-abs(p.travel[2]),abs(p.travel[2]))
  let amplitude=share*arctan2(lever,height)*180/PI.float32
  let load=min(p.seat,max(3.6'f32*landing.absorb,0.83'f32*sqrt(height/fallG)))
  # Start bracing while airborne. Ground reaction still starts at touch.
  # Use one minimum-jerk span across touchdown, leaving both the angle
  # and its angular rate live through the suspension stroke.
  let lead=min(landing.touch*0.25'f32,prepare*landing.absorb)
  let peak=min(p.seat,follow*load)
  let lag=min(landing.absorb*0.65'f32,(p.finish-p.seat)*0.16'f32)
  let catchUp=min(0.36'f32,p.seat*0.5'f32)
  let remaining=1-unwind*ease((age-catchUp)/(p.seat-catchUp))
  func pitch(delay:float32):float32 =
    let forward=ease((age+lead-delay)/(lead+peak))
    let recover=ease((age-p.seat-delay)/(p.finish-p.seat-delay))
    amplitude*forward*(1-recover)*remaining
  result.pitch=pitch(0)
  result.head= -0.72'f32*pitch(lag)
  result.arms= -0.85'f32*pitch(0.5'f32*lag)
  if age>0 and p.pitchRate!=0:
    # Integrate the remaining fraction of vertical speed through the
    # suspension stroke, then unload the torso before the second plant.
    let stroke=landing.compression(landing.touch+age,1.34)/landing.down
    result.pitch+=p.pitchRate*stroke*(1-ease(age/min(p.seat,0.38'f32)))
  if p.rollThrough>0 and prepare>0:
    # Counterpose during descent, then carry the trunk through the arrest
    # of the rigid frame. Keep the neck and arms behind the trunk.
    let span=min(1'f32,min(landing.touch/0.56'f32,p.seat/0.13'f32))
    let u=age/span
    let roll=p.rollThrough*clamp(landing.start.rates[0]/300,-1'f32,1)*
      (ease((u+0.21)/0.34)-ease((u+0.56)/0.35))
    result.pitch+=roll
    result.head-=0.5*roll
    result.arms-=0.7*roll

func strideAt*(p:StepPlan,t:float32):array[2,Vec3] =
  let u=clamp((t-p.lift)/(p.seat-p.lift),0'f32,1)
  let arc=4*u*(1-u)
  result[p.foot]=p.travel*ease(u)+vec3(0,p.clearance*arc*arc*arc,0)

func correction*(shifts:seq[Vec3],age:float32):Vec3 =
  if shifts.len==0:return vec3(0,0,0)
  let x=clamp(age*contactHz,0'f32,shifts.high.float32)
  let i=int(x)
  if i==shifts.high:return shifts[i]
  let t=x-i.float32
  let d=shifts[i+1]-shifts[i]
  if shifts.len==2:return shifts[i]+d*t
  # Hermite through the solved keys. Piecewise linear corrections inject
  # a velocity jump at every key when measured between contact ticks.
  let a=if i>0:(shifts[i+1]-shifts[i-1])*0.5 else:d*1.5-(shifts[2]-shifts[1])*0.5
  let b=if i+2<shifts.len:(shifts[i+2]-shifts[i])*0.5 else:d*1.5-(shifts[i]-shifts[i-1])*0.5
  shifts[i]+(d+((a-d)*(1-t)+(d-b)*t)*(1-t))*t

func describe*(r:StrengthReport):string =
  ## Times are seconds since first contact. Report the worst utilization
  ## independently of the earliest failure, including on rejected takes.
  result= $r.samples & " samples, min support margin " & $round(r.minMargin,3) &
    " m at +" & $round(r.marginTime,3) & " s, peak normal " & $round(r.peakNormal/1000,1) &
    " kN, peak yaw " & $round(r.peakTwist/1000,1) & " kNm"
  for v in tractionLoss..swivelOverload:
    result.add ", " & $v & " " & $round(100*r.peak[v],1) & "% at +" & $round(r.worstTime[v],3)
  if r.faults!={}:
    result.add ", violations " & $r.faults & ", first " & $r.first.faults & " at +" &
      $round(r.firstTime,4) & " s on " & $r.first.pads & " pads, yaw need/available " &
      $round(r.first.requiredTwist/1000,1) & "/" & $round(r.first.availableTwist/1000,1) & " kNm"

func requireStrength*(r:StrengthReport) =
  if r.samples==0:raise newException(NoLanding,"No strength samples")
  if r.faults!={}:raise newException(NoLanding,"Illegal landing. " & r.describe)

proc balancePlant*(finish:float32,rules:CatchLimits,
                  target:proc(age:float32):Vec3,
                  history:proc(age:float32,shifts:seq[Vec3]):LoadSample,
                  attempts=6,rating=LegRating()):StepSolution =
  ## The target is in the same ground frame as history. Use the ACTUAL
  ## support hull and friction limit as the stopping condition.
  const dt=1'f32/contactHz
  if not (finish>0 and finish<Inf):raise newException(ValueError,"Expected positive support duration")
  let n=int(ceil(finish*contactHz))+2
  var errors=newSeq[PressureError](n)
  for pass in 1..attempts:
    result.strength=StrengthReport()
    result.passes=pass
    var before=history(-dt,result.shifts)
    var now=history(0,result.shifts)
    result.margin=Inf
    result.friction=0
    var ok=true
    for i in 0..<n:
      let age=i.float32*dt
      let after=history((i+1).float32*dt,result.shifts)
      let h=groundLoad(before.masses,now.masses,after.masses,now.contacts,
                       dt,rules.grip,gravity=fallG,reserve=rules.reserve)
      if rating!=LegRating():
        result.strength.record(rating.assess(h,now.contacts,now.soles,rules.grip),age)
      if h.state in {unloaded,noSupport}:raise newException(NoLanding,$h.state & " at +" & $age & " s")
      let aim=target(age)
      errors[i]=PressureError(height:h.motion.centre[1],normal:h.force[1]/h.motion.kg,
                delta:[aim[0].float64-h.pressure[0],aim[2].float64-h.pressure[1]])
      if h.state!=supported:ok=false
      when defined(traceBalance):
        if i mod 16==0 or i<5:echo pass," ",i," ",h.state," ",h.margin.round(3)," ",h.friction.round(3)," ",errors[i].delta," ",result.shifts.correction(age)
      result.margin=min(result.margin,h.margin)
      result.friction=max(result.friction,h.friction)
      before=now
      now=after
    if ok:return
    if pass==attempts and result.strength.samples>0:result.strength.requireStrength()
    let delta=pressureShift(errors,dt)
    if result.shifts.len==0:result.shifts.setLen(n)
    for i,v in delta:
      result.shifts[i]=result.shifts[i]+vec3(v[0].float32,0,v[1].float32)*0.91
  raise newException(NoLanding,"No balanced plant within iteration limit")

proc balanceStep*(p:StepPlan,rules:CatchLimits,
                  target:proc(age:float32):Vec3,
                  history:proc(age:float32,shifts:seq[Vec3]):LoadSample,
                  attempts=6,rating=LegRating()):StepSolution =
  balancePlant(p.finish,rules,target,history,attempts,rating)

proc writeLoads*(outFile:File,report:StrengthReport) =
  outFile.writeLine "seconds,pads,margin_m,normal_N,shared_min_N,shear_N,twist_Nm,available_Nm,grip,strut,pin,swivel,violations"
  for tick in report.trace:
    let d=tick.demand
    outFile.writeLine tick.age,",",d.pads,",",d.margin,",",d.normal,",",d.sharedLoad,",",d.shear,",",
      d.requiredTwist,",",d.availableTwist,",",d.utilization[tractionLoss],",",
      d.utilization[strutOverload],",",d.utilization[pinOverload],",",d.utilization[swivelOverload],
      ",",($d.faults).replace(", ","|")
