## Time, path and distribution tools. Every sample is addressable in isolation.
import std/[math, algorithm]
import ./api
from ../../cg/data_performance_cues_nim/src/performance_cues_lib import RateChange, rateChange, local
export api

type
  Interpolation* = enum linear, smooth, smoother, hold
  Cue*[T] = object
    time: float32
    value: T
    outgoing: Interpolation
  TrackCue*[T] = Cue[T] ## Unambiguous name when another module also exports a Cue.
  Track*[T] = object
    keys: seq[Cue[T]]
  Rail*[Space] = object
    points: seq[Point[Space]]
    distances: seq[float32]
    closed: bool
  TrailSource* = proc(t: Tick): Point[Local] {.closure.}
  Variation* = object
    seed: uint32
    index*: int

func cue*[T](at: Seconds, value: T, outgoing = smooth): Cue[T] =
  Cue[T](time: at.toFloat32, value: value, outgoing: outgoing)

func track*[T](keys: varargs[Cue[T]]): Track[T] =
  ## Use a const binding for author-time validation. Keys have elapsed times.
  if keys.len < 2: raise newException(ValueError, "Track needs two or more cues")
  for i, key in keys:
    if not isFinite(key.time) or (i > 0 and key.time <= keys[i-1].time):
      raise newException(ValueError, "Cue times must be finite and strictly increasing")
    when compiles(isFinite(key.value)):
      if not isFinite(key.value): raise newException(ValueError, "Nonfinite cue")
    elif compiles(key.value.toFloat32):
      if not isFinite(key.value.toFloat32): raise newException(ValueError, "Nonfinite cue")
    result.keys.add key

func at*[T](lane: Track[T], elapsed: Seconds): T =
  let t = elapsed.toFloat32
  if not isFinite(t) or lane.keys.len == 0: raise newException(ValueError, "Invalid track or time")
  if t <= lane.keys[0].time: return lane.keys[0].value
  for i in 1..<lane.keys.len:
    let b = lane.keys[i]
    if t < b.time:
      let a = lane.keys[i-1]
      let x = (t-a.time)/(b.time-a.time)
      let f = case a.outgoing
        of linear: x
        of smooth: x*x*(3-2*x)
        of smoother: clamp(x*x*x*(x*(6*x-15)+10),0'f32,1'f32)
        of hold: 0'f32
      return a.value + (b.value-a.value)*f
  lane.keys[^1].value

func at*[T](lane: Track[T], tick: Tick): T =
  lane.at(seconds(int64(tick).float32 / 48000))

func rail*[Space](knots: openArray[Point[Space]], closed = false, steps = 64): Rail[Space] =
  ## Catmull-Rom spline stored as a distance-indexed polyline, in the input space.
  let n = knots.len
  if n < 2+ord(closed) or steps notin 2..4096 or n > 2000000 div steps:
    raise newException(ValueError, "Invalid rail size or subdivision count")
  result.closed = closed
  result.points.add knots[0]
  result.distances.add 0
  template pt(i: int): Vec3 =
    knots[if closed: ((i)+n) mod n else: clamp(i, 0, n-1)].rawVec3
  for i in 0..<(n-1+ord(closed)):
    let a = pt(i-1)
    let b = pt(i)
    let c = pt(i+1)
    let d = pt(i+2)
    if not isFinite(b) or not isFinite(c) or length(c-b) < 1e-7:
      raise newException(ValueError, "Invalid or coincident rail knots")
    for j in 1..steps:
      let t = j.float32/steps.float32
      let s = 1-t
      let p = b*(s*s*(1+2*t)) + c*(t*t*(3-2*t)) +
              ((c-a)*(s*s*t) - (d-b)*(t*t*s))*0.5'f32
      let dist = result.distances[^1]+length(p - result.points[^1].rawVec3)
      if not isFinite(dist): raise newException(ValueError, "Rail exceeds numerical range")
      if dist > result.distances[^1]:
        result.points.add Point[Space](p)
        result.distances.add dist

func railLength*(path:Rail):float32=
  if path.distances.len>0:path.distances[^1] else:0

func travel*[Space](path: Rail[Space], fraction: float32): Point[Space] =
  if path.points.len < 2 or not isFinite(fraction):
    raise newException(ValueError, "Invalid rail or fraction")
  let f = if path.closed: fraction-floor(fraction) else: clamp(fraction, 0'f32, 1'f32)
  let dist = f*path.distances[^1]
  let k = max(1, lowerBound(path.distances, dist))
  let a = path.distances[k-1]
  path.points[k-1] + (path.points[k]-path.points[k-1])*((dist-a)/(path.distances[k]-a))

proc trail*(source: TrailSource, now: Tick, duration: Seconds): Curve =
  ## v=0 is the current position. v=1 looks back by duration.
  let span = duration.toFloat32.float64 * 48000
  if not isFinite(span) or span <= 0 or span > 1e12 or int64(now) < low(int64)+int64(ceil(span)):
    raise newException(ValueError, "Invalid trail time range")
  result = proc(v: float32): Point[Local] =
    if not (v >= 0 and v <= 1): raise newException(ValueError, "Trail fraction outside [0,1]")
    source(Tick(int64(now)-int64(round(span*v.float64))))

func variation*(seed: uint32, index: int): Variation =
  if index < 0 or index.uint64 > high(uint32).uint64: raise newException(ValueError, "Invalid variation index")
  Variation(seed: seed, index: index)

func draw*(item: Variation, channel: uint32, low = 0'f32, high = 1'f32): float32 =
  ## Address values by (seed, item, channel). Adding a property never reshuffles others.
  var x = item.seed xor (item.index.uint32*0x9e3779b9'u32) xor ((channel+1)*0x85ebca6b'u32)
  x = (x xor (x shr 16))*0x7feb352d'u32
  x = (x xor (x shr 15))*0x846ca68b'u32
  x = x xor (x shr 16)
  low+(high-low)*(float32(x shr 8)/16777216'f32)

iterator scatter*(count: int, seed: uint32): Variation =
  if count notin 0..1_000_000: raise newException(ValueError, "Invalid scatter size")
  for i in 0..<count: yield variation(seed, i)

func cycle*(tick: Tick, period: static[Tick]): float32 {.raises: [].} =
  ## Constant period for use inside non-throwing shader and environment callbacks.
  const n = int64(period)
  static: doAssert n > 0, "Cycle period must be positive"
  let r = int64(tick) mod n
  (if r < 0: r+n else: r).float32/n.float32

func follow*(path: Rail[Local], fraction: float32, bank = radians(0),
             up = localOffset(0, 1, 0)): Pose =
  ## Local +Z points forward. Roll is around the tangent, relative to supplied up.
  let f = if path.closed: fraction-floor(fraction) else: clamp(fraction, 0'f32, 1'f32)
  let p = path.travel(f)
  let z = unit((path.travel(f+0.0005'f32)-path.travel(f-0.0005'f32)).rawVec3)
  let x = unit(cross(up.rawVec3, z))
  let y = cross(z, x)
  let frame = fromColumns[Local, Local]([x[0],x[1],x[2],0'f32], [y[0],y[1],y[2],0'f32],
    [z[0],z[1],z[2],0'f32], [p.x,p.y,p.z,1'f32])
  frame * roll(bank)

func tile*(seed: uint32, x, y: int32): Variation {.raises: [].} =
  ## Address a signed 2D lattice, including in shader callbacks.
  # Fold the sign of the row into low bits to break mirror symmetry across quadrants.
  let row = cast[uint32](y)
  let key = row xor (if y < 0: 0x5bd1e995'u32 else: 0'u32)
  Variation(seed: seed xor (key*0xd1b54a35'u32), index: int(cast[uint32](x)))

func carryThrough*(t:Tick,start,ramp:Seconds,velocity:Vec3):Vec3 =
  ## Camera or target displacement on the screen clock. Ease speed up from
  ## rest, then keep moving through the cut. Velocity is metres per second.
  let dt=int64(t).float32/48000-start.toFloat32
  let r=ramp.toFloat32
  if not (isFinite(dt) and isFinite(r) and r>0 and isFinite(velocity)):
    raise newException(ValueError,"Expected a finite velocity and positive ramp duration")
  if dt<=0:return
  if dt>=r:return velocity*(dt-0.5*r)
  # Integral of smoothstep, with zero acceleration at either end.
  let u=dt/r
  velocity*(dt*u*u*(1-0.5*u))

type SpeedRamp* = distinct RateChange

func speedRamp*(sourceDuration, screenDuration, easeDuration: Tick): SpeedRamp =
  ## Enter and leave at real time. Ease speed over each end of the interval.
  ## Each ease must fit half the screen duration and be shorter than the source.
  SpeedRamp(rateChange(int64(sourceDuration), int64(screenDuration), int64(easeDuration)))

func sourceTime*(r: SpeedRamp, elapsed: Tick): Tick =
  ## Local screen time to scene time, including shutter samples outside the ramp.
  Tick(local(RateChange(r), int64(elapsed)))

func screenCue*(r: SpeedRamp, source: Tick): Tick =
  ## Schedule a sound or burst on the first screen sample that reaches the
  ## source cue. Slow motion can repeat a tick and a fast pass can skip it.
  let goal = int64(source)
  if goal <= 0: return source
  # RateChange caps both durations at 2^52 ticks. Beyond the ramp the
  # offset is constant, so even a late cue needs no unbounded search.
  const bound = 1'i64 shl 52
  var lo = 0'i64
  var hi = min(goal, bound)
  while int64(r.sourceTime(Tick(hi))) < goal:
    if hi == bound:
      let tail = goal - int64(r.sourceTime(Tick(hi)))
      if tail > high(int64) - bound:
        raise newException(ValueError, "Screen cue overflow")
      return Tick(bound + tail)
    lo = hi + 1
    hi = min(2 * hi, bound)
  while lo < hi:
    let mid = lo + (hi - lo) div 2
    if int64(r.sourceTime(Tick(mid))) < goal: lo = mid + 1
    else: hi = mid
  Tick(lo)
