## Muscles for a jointed rigid body. Each step gives one angular impulse that
## turns a load towards a target rotation relative to its support. Torque and
## speed are capped, so a heavy limb winds up slowly and a bigger force wins.
## The error only ever decays: a servo that lost its fight returns without ringing.
## SI units, radians, quaternions as x, y, z, w.
import std/math

type
  V3* = array[3, float64]
  Q4* = array[4, float64]
  M3* = array[3, V3]        ## Rows.
  Servo* = object
    torque*: float64        ## Newton metres. The most it can ever push.
    speed*: float64         ## Radians per second. The fastest it asks for.
    rate*: float64          ## Share of the remaining error closed per second.
  Reflex* = object
    ## Tension after hits. A shove a machine cannot absorb loosens every joint.
    slack*: float64         ## Tension lost per metre per second of body speed change.
    floor*: float64         ## Tension that always remains, 0 to 1.
    recover*: float64       ## Seconds for the loss to fall to a third.

func `+`(a, b: V3): V3 {.inline.} = [a[0]+b[0], a[1]+b[1], a[2]+b[2]]
func `-`(a, b: V3): V3 {.inline.} = [a[0]-b[0], a[1]-b[1], a[2]-b[2]]
func `*`(a: V3, s: float64): V3 {.inline.} = [a[0]*s, a[1]*s, a[2]*s]
func dot(a, b: V3): float64 {.inline.} = a[0]*b[0]+a[1]*b[1]+a[2]*b[2]
func size(a: V3): float64 {.inline.} = sqrt(dot(a, a))
func capped(a: V3, most: float64): V3 {.inline.} =
  let n = a.size
  if n > most and n > 0: a*(most/n) else: a

func conj*(q: Q4): Q4 {.inline.} = [-q[0], -q[1], -q[2], q[3]]
func mul*(a, b: Q4): Q4 {.inline.} =
  [a[3]*b[0]+a[0]*b[3]+a[1]*b[2]-a[2]*b[1],
   a[3]*b[1]-a[0]*b[2]+a[1]*b[3]+a[2]*b[0],
   a[3]*b[2]+a[0]*b[1]-a[1]*b[0]+a[2]*b[3],
   a[3]*b[3]-a[0]*b[0]-a[1]*b[1]-a[2]*b[2]]
func turn*(q: Q4, v: V3): V3 {.inline.} =
  let r = mul(mul(q, [v[0], v[1], v[2], 0.0]), conj(q))
  [r[0], r[1], r[2]]

func rotationVector*(q: Q4): V3 =
  ## Axis times angle along the short way round.
  let s = sqrt(q[0]*q[0]+q[1]*q[1]+q[2]*q[2])
  let w = abs(q[3])
  let flip = if q[3] < 0: -1.0 else: 1.0
  if s < 1e-12: return [2*q[0]*flip, 2*q[1]*flip, 2*q[2]*flip]
  let k = flip*2*arctan2(s, w)/s
  [q[0]*k, q[1]*k, q[2]*k]

func solve(m: M3, b: V3): V3 =
  # Cramer's rule on a symmetric positive matrix, scaled for heavy bodies.
  let s = max(abs(m[0][0]), max(abs(m[1][1]), abs(m[2][2])))
  if s <= 0: return
  var a = m
  for r in 0..2:
    for c in 0..2: a[r][c] /= s
  let c0 = a[1][1]*a[2][2]-a[1][2]*a[2][1]
  let c1 = a[1][2]*a[2][0]-a[1][0]*a[2][2]
  let c2 = a[1][0]*a[2][1]-a[1][1]*a[2][0]
  let det = a[0][0]*c0+a[0][1]*c1+a[0][2]*c2
  if abs(det) < 1e-14: return
  let k = 1/(det*s)
  [k*(c0*b[0]+(a[0][2]*a[2][1]-a[0][1]*a[2][2])*b[1]+(a[0][1]*a[1][2]-a[0][2]*a[1][1])*b[2]),
   k*(c1*b[0]+(a[0][0]*a[2][2]-a[0][2]*a[2][0])*b[1]+(a[0][2]*a[1][0]-a[0][0]*a[1][2])*b[2]),
   k*(c2*b[0]+(a[0][1]*a[2][0]-a[0][0]*a[2][1])*b[1]+(a[0][0]*a[1][1]-a[0][1]*a[1][0])*b[2])]

func ballImpulse*(s: Servo, support, load, aim: Q4, aimSpin, supportSpin, loadSpin: V3,
                  give: M3, tension, dt: float64): V3 =
  ## World angular impulse for the load. Give the support the opposite.
  ## `aim` is the wanted load rotation in the support's frame and `aimSpin` its
  ## world angular velocity. `give` is the sum of both inverse world inertias.
  let error = rotationVector(mul(mul(support, aim), conj(load)))
  let wanted = capped(aimSpin + error*s.rate, s.speed*max(tension, 0.25))
  capped(solve(give, wanted-(loadSpin-supportSpin)), s.torque*max(tension, 0)*dt)

func hingeImpulse*(s: Servo, error, aimSpeed, speed, give, tension, dt: float64): float64 =
  ## The same servo about one axis. `give` is the axis' share of both inverse inertias.
  if give <= 0: return 0
  let most = s.speed*max(tension, 0.25)
  let push = s.torque*max(tension, 0)*dt
  clamp((clamp(aimSpeed+error*s.rate, -most, most)-speed)/give, -push, push)

func shaken*(r: Reflex, loss, speedChange: float64): float64 =
  ## Tension lost after a hit that changed the body's speed by m/s.
  min(1-r.floor, max(loss, 0)+r.slack*max(speedChange, 0))

func recovered*(r: Reflex, loss, dt: float64): float64 =
  if r.recover <= 0: 0.0 else: loss*exp(-dt*1.1/r.recover)
