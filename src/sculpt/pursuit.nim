## Analytic road motion. Times in physical seconds, metres along +Z.
import std/math

type
  RoadChange* = object
    start,span,delta,shift:float32
  DriveState* = object
    distance*,speed*,accel*,offset*,sideSpeed*,sideAccel*:float32

func roadChange*(start,span:float32,deltaSpeed=0'f32,lane=0'f32):RoadChange =
  ## Smooth throttle input and minimum jerk lane change. Check the
  ## combined longitudinal and lateral grip with peakDemand or at each tick.
  if not (span>0 and abs(start)+span+abs(deltaSpeed)+abs(lane)<Inf):
    raise newException(ValueError,"Road manoeuvre needs finite inputs and positive duration")
  RoadChange(start:start,span:span,delta:deltaSpeed,shift:lane)

func peakDemand*(cue:RoadChange):float32 =
  ## Conservative acceleration bound (m/s²). Peaks need not coincide.
  hypot(1.5'f32*cue.delta/cue.span,5.773503'f32*cue.shift/(cue.span*cue.span))

func driveAt*(changes:openArray[RoadChange],t,initialSpeed:float32):DriveState =
  result.speed=initialSpeed
  result.distance=t*initialSpeed
  for c in changes:
    let elapsed=t-c.start
    if elapsed<=0:continue
    let u=min(1'f32,elapsed/c.span)
    let k=u*(1-u)
    result.speed+=c.delta*u*u*(3-2*u)
    result.accel+=6*c.delta*k/c.span
    result.distance+=c.delta*(c.span*u*u*u*(1-0.5*u)+max(0'f32,elapsed-c.span))
    result.offset+=c.shift*u*u*u*(10+u*(-15+6*u))
    result.sideSpeed+=30*c.shift*k*k/c.span
    result.sideAccel+=60*c.shift*k*(1-2*u)/(c.span*c.span)

func heading*(s:DriveState):float32 = arctan2(s.sideSpeed,s.speed)
func steeringAngle*(s:DriveState,wheelbase:float32):float32 =
  ## Bicycle model, curvature from first and second path derivatives.
  let v=hypot(s.speed,s.sideSpeed)
  if v<0.01:return 0
  arctan(wheelbase*(s.speed*s.sideAccel-s.sideSpeed*s.accel)/(v*v*v))

type PowerRun* = object
  pull,transition,wattsPerKg:float32

func powerRun*(pull,targetSpeed,elapsed:float32):PowerRun =
  ## Calibrate a traction-limited launch followed by a constant net power
  ## stage. Integral of v dv/dt = P/m matches the supplied sprint time.
  if not (pull>0 and targetSpeed>0 and pull*elapsed>=targetSpeed and
          pull+targetSpeed+elapsed<Inf):
    raise newException(ValueError,"Unreachable sprint target")
  let av=pull*elapsed
  let knee=targetSpeed*targetSpeed/(av+sqrt((av-targetSpeed)*(av+targetSpeed)))
  PowerRun(pull:pull,transition:knee/pull,wattsPerKg:pull*knee)

func driveAt*(run:PowerRun,t:float32):DriveState =
  if t<=0:return
  let u=min(t,run.transition)
  let knee=run.pull*u
  result.accel=run.pull
  result.speed=knee
  result.distance=0.5*knee*u
  if t>u:
    let v=sqrt(knee*knee+2*run.wattsPerKg*(t-u))
    result.speed=v
    result.accel=run.wattsPerKg/v
    result.distance+=(v*v*v-knee*knee*knee)/(3*run.wattsPerKg)
