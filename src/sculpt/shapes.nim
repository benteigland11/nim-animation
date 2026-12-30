## A machine that can take any of its shapes at any time, in either direction.
##
## One number, the shape dial, says how far the change has gone: 0 is the first
## shape, 1 the second, 2 the third. Every part's place is a function of that
## number alone, so a change can stop halfway, wait, and go back the way it came.
## Nothing is remembered between frames and no part ever stretches.
##
##   let hood = home.carry(vec3(0, 0.95, 1.45), chest, chestSeat, dial, leg(0.30, 0.78), clear = vec3(0, 0.55, 0))
##   let dial = shapeTrack([ask(0, 0), ask(1.2, 1), ask(1.9, 0)], perSecond = 1.4).at(t)
import std/math
import ./[forms, surface]
from ./brawl import settle, invert
export settle, invert

type
  Leg* = object
    ## The stretch of the dial over which one part travels.
    leaves*, lands*: float32
  Ask* = object
    ## "At this second, start going to this shape."
    second*, shape*: float32
  Run = object
    t0, t1, a, b, speed: float32   # from a to b, already moving at `speed`, ending at rest
  ShapeTrack* = object
    start: float32
    runs: seq[Run]

func leg*(leaves, lands: float32): Leg =
  if not (lands > leaves): raise newException(ValueError, "A part must land after it leaves")
  Leg(leaves: leaves, lands: lands)

func along*(l: Leg; dial: float32): float32 = smoothstep(l.leaves, l.lands, dial)
  ## How far along its own route a part is, 0 to 1.

func shiftBy*(p: Vec3): Pose = moveBy(p[0], p[1], p[2])

func carry*(pivot: Vec3; carrier, seat: Pose; dial: float32; l: Leg; clear = vec3(0, 0, 0)): Pose =
  ## Moves geometry drawn in the first shape's coordinates. It turns about
  ## `pivot`, lands on `seat` of its live `carrier`, and swings out by `clear`
  ## at the middle of its route so it can pass whatever is in the way.
  let u = l.along(dial)
  if u <= 0: return moveBy(0, 0, 0)
  shiftBy(clear * (4 * u * (1 - u))) * settle(shiftBy(pivot), carrier * seat, u) * shiftBy(pivot * -1'f32)

func rideFrom*(now, rest: Pose): Pose = now * rest.invert
  ## For a part bolted to a moving link: draw it in the first shape's coordinates.

type Knee* = object
  ## A two-link leg in the plane of the wheels: x sideways, joints in y and z.
  hip*, mid*, foot*: Vec3
  upper*, lower*: Pose   ## frames at the knee and the foot, -Z running up the leg

func knee*(foot, hip: Vec3; lower, upper: float32; bend = 1'f32): Knee =
  ## Solves the middle joint. Lengths never change: a hip out of reach is an error.
  let dy = hip[1] - foot[1]
  let dz = hip[2] - foot[2]
  let d = sqrt(dy * dy + dz * dz)
  if d > lower + upper or d < abs(lower - upper) or d < 1e-6:
    raise newException(ValueError, "The hip is " & $d & " m from the foot, and the leg is " & $(lower + upper) & " m long")
  let c = clamp((lower * lower + d * d - upper * upper) / (2 * lower * d), -1'f32, 1'f32)
  let toHip = arctan2(dy, -dz)
  let a = toHip + bend * arccos(c)
  let mid = vec3(foot[0], foot[1] + lower * sin(a), foot[2] - lower * cos(a))
  let b = arctan2(hip[1] - mid[1], mid[2] - hip[2])
  Knee(hip: hip, mid: mid, foot: foot,
       lower: shiftBy(foot) * pitch(radians(a)), upper: shiftBy(mid) * pitch(radians(b)))

func ask*(second, shape: float32): Ask = Ask(second: second, shape: shape)

func at(r: Run; t: float32): tuple[place, speed: float32] =
  let d = r.t1 - r.t0
  let u = clamp((t - r.t0) / d, 0'f32, 1'f32)
  let v = r.speed * d
  (r.a + v * u + (3 * (r.b - r.a) - 2 * v) * u * u + (v - 2 * (r.b - r.a)) * u * u * u,
   (v + 2 * (3 * (r.b - r.a) - 2 * v) * u + 3 * (v - 2 * (r.b - r.a)) * u * u) / d)

func sample*(track: ShapeTrack; t: float32): tuple[place, speed: float32] =
  ## Where the dial is, and how fast it is turning in shapes per second.
  result = (track.start, 0'f32)
  for r in track.runs:
    if t < r.t0: return
    result = r.at(t)

func at*(track: ShapeTrack; t: float32): float32 = track.sample(t).place
  ## The dial at a moment. Its speed never jumps, even when a change is interrupted.

func settledAt*(track: ShapeTrack): float32 =
  ## The second at which the last change is finished.
  if track.runs.len > 0: track.runs[^1].t1 else: 0'f32

func shapeTrack*(asks: openArray[Ask]; perSecond = 1'f32): ShapeTrack =
  ## Plays a list of asks. A new ask interrupts the change in progress: the
  ## machine slows, turns round wherever it has got to, and goes to the new
  ## shape. `perSecond` is the average speed in shapes per second.
  if asks.len == 0 or not (perSecond > 0): raise newException(ValueError, "Ask for at least one shape, at a positive speed")
  result.start = asks[0].shape
  for i in 1 ..< asks.len:
    if asks[i].second < asks[i - 1].second: raise newException(ValueError, "Asks must be in order of time")
    let now = result.sample(asks[i].second)
    let travel = abs(asks[i].shape - now.place)
    if travel > 1e-5 or abs(now.speed) > 1e-5:
      let span = max(travel / perSecond, 0.12'f32)
      result.runs.add Run(t0: asks[i].second, t1: asks[i].second + span, a: now.place, b: asks[i].shape, speed: now.speed)

type Trail* = object
  ## The dial now, and everything it did before. Small parts read it late, so
  ## they are still working after the body has landed, and they turn round when
  ## the body does.
  track: ShapeTrack
  second: float32

func trail*(track: ShapeTrack; t: float32): Trail = Trail(track: track, second: t)
func trail*(dial: float32): Trail = Trail(track: ShapeTrack(start: dial))
  ## A machine that has stood in this shape for a long time.
func ago*(t: Trail; seconds: float32): float32 = t.track.at(t.second - seconds)
