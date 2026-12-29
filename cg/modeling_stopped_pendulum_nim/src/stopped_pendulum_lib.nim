## Planar pendulum with symmetric hard stops. Origin at the pivot, +X right,
## +Y up. Radians measured from hanging vertical toward +X. SI units.
import std/math

type
  Pendulum* = object
    arm*: float64          ## Pivot to mass centre, metres > 0.
    mass*: float64         ## Point mass, kg > 0.
    limit*: float64        ## Positive angular excursion, radians <= pi.
    restitution*: float64  ## Fraction of angular speed retained in [0,1].
    damping*: float64      ## Angular drag per second >= 0.
    gravity*: float64      ## Downward acceleration in m/s^2 >= 0.
  Swing* = object
    angle*, omega*: float64   ## radians, radians per second
  Strike* = object
    sample*: int             ## endpoint sample of the integration interval
    side*: int               ## -1 left, 1 right
    impulse*: float64        ## absolute tangential impulse, N s
  Motion* = object
    poses*: seq[Swing]
    strikes*: seq[Strike]
  Force* = proc(seconds:float64, pose:Swing):float64 {.closure, noSideEffect.}

func finite(x:float64):bool = abs(x) < Inf

func integrateStops*(p:Pendulum, samples, rate:int, force:Force,
                     start=Swing()):Motion =
  ## Semi-implicit Euler, tangential force in newtons. Index zero is the
  ## initial pose. A strike is quantized to the first sample touching a stop.
  ## A sustained load at rest constrains the mass without new strike events.
  if samples < 1 or rate < 1 or force == nil or
      not (p.arm > 0 and p.mass > 0 and p.limit > 0 and p.limit <= PI and
           p.restitution in 0.0..1.0 and p.damping >= 0 and p.gravity >= 0 and
           abs(start.angle) <= p.limit):
    raise newException(ValueError,"Invalid pendulum, initial pose or sampling")
  for x in [p.arm,p.mass,p.gravity,p.damping,start.omega]:
    if not finite(x): raise newException(ValueError,"Nonfinite input")
  let dt = 1.0 / rate.float64
  var s = start
  result.poses = newSeq[Swing](samples)
  result.poses[0] = s
  for i in 1..<samples:
    let accel = (force((i-1).float64*dt,s)/p.mass - p.gravity*sin(s.angle))/p.arm
    s.omega += (accel - p.damping*s.omega)*dt
    let delta = s.omega*dt
    if not finite(delta) or abs(delta) >= 2*p.limit:
      raise newException(ValueError,"Nonfinite force or timestep spans both stops")
    let next = s.angle+delta
    if abs(next) >= p.limit:
      let side = if next > 0: 1 else: -1
      let bound = p.limit*side.float64
      if s.angle == bound:
        s.omega = 0
      else:
        let impulse = p.mass*p.arm*abs(s.omega)*(1+p.restitution)
        result.strikes.add Strike(sample:i, side:side, impulse:impulse)
        s.omega *= -p.restitution
      s.angle = bound
    else:
      s.angle = next
    result.poses[i] = s
