## Hot metal grains torn off by a blow or a scrape. Each one flies with drag set by
## its size, skips off a level floor, heats as it burns in air, cools, and can burst.
##
## Coordinate frame: cartesian, right-handed.
## Origin: any fixed point of the caller's scene.
## +X, +Z: horizontal (metres). +Y: up, against gravity (metres).
##
## Every flight is a short list of closed-form arcs, so a position at any instant is
## exact and independent of the order it is asked for. SI units, kelvin.
import std/math

type
  Triple* = array[3, float32]
  SparkSpec* = object
    gravity*: float32      ## m/s^2, > 0.
    dragAt*: float32       ## Drag rate of a grain 1 mm in radius, 1/s, > 0.
    dragPower*: float32    ## Drag rate falls with radius to this power, 0..2.
    restitution*: float32  ## Vertical speed kept by a bounce, 0..1.
    skid*: float32         ## Horizontal speed kept by a bounce, 0..1.
    scatter*: float32      ## Sideways kick of a bounce as a share of its speed, 0..1.
    start*, peak*: float32 ## Temperature leaving the metal and at its hottest, kelvin.
    riseAt*: float32       ## Seconds for a grain 1 mm in radius to burn to its hottest, >= 0.
    coolAt*: float32       ## Seconds for a grain 1 mm in radius to lose 63% of its heat, > 0.
    coolPower*: float32    ## Heating and cooling times grow with radius to this power, 0..2.
    dark*: float32         ## Too cool to see, kelvin. The flight ends here.
  Arc* = object
    start*: float32        ## Seconds after birth.
    at*, speed*: Triple    ## Metres and m/s at the start of the arc.
  SparkFlight* = object
    born*: float32         ## Seconds on the caller's clock.
    life*: float32         ## Seconds until it goes dark.
    radius*: float32       ## Metres.
    drag*: float32         ## 1/s.
    rise*, cool*: float32  ## Seconds.
    start*, peak*: float32 ## Kelvin.
    gravity*: float32      ## m/s^2.
    arcs*: seq[Arc]

const ambient = 300'f32

func sparkSpec*(gravity = 9.81'f32, dragAt = 0.42'f32, dragPower = 1.35'f32,
                restitution = 0.42'f32, skid = 0.72'f32, scatter = 0.22'f32,
                start = 1650'f32, peak = 2100'f32, riseAt = 0.15'f32,
                coolAt = 3.4'f32, coolPower = 1.1'f32, dark = 1150'f32): SparkSpec =
  ## Defaults describe carbon steel in air, which burns at about 1700 to 1850 C.
  for v in [gravity, dragAt, coolAt]:
    if not (v > 0 and v < Inf): raise newException(ValueError, "Gravity, drag and cooling must be positive")
  for v in [restitution, skid, scatter]:
    if not (v >= 0 and v <= 1): raise newException(ValueError, "Bounce fractions must be within 0..1")
  for v in [dragPower, coolPower]:
    if not (v >= 0 and v <= 2): raise newException(ValueError, "Size powers must be within 0..2")
  if not (riseAt >= 0 and riseAt < Inf and dark > ambient and start >= dark and peak >= start and peak < 6000):
    raise newException(ValueError, "Expected dark <= start <= peak temperatures")
  SparkSpec(gravity: gravity, dragAt: dragAt, dragPower: dragPower, restitution: restitution,
            skid: skid, scatter: scatter, start: start, peak: peak, riseAt: riseAt,
            coolAt: coolAt, coolPower: coolPower, dark: dark)

func along(a: Arc, drag, gravity, t: float32): Triple =
  ## Drag proportional to speed has an exact path.
  let reach = (1-exp(-drag*t))/drag
  let fall = gravity/drag
  [a.at[0]+a.speed[0]*reach, a.at[1]+(a.speed[1]+fall)*reach-fall*t, a.at[2]+a.speed[2]*reach]

func speedAt(a: Arc, drag, gravity, t: float32): Triple =
  let k = exp(-drag*t)
  let fall = gravity/drag
  [a.speed[0]*k, (a.speed[1]+fall)*k-fall, a.speed[2]*k]

func chance(seed: uint32, k: int): float32 =
  ## Uniform in [0, 1).
  var h = seed*0x9E3779B1'u32+uint32(k)*0x85EBCA77'u32+0x2545F491'u32
  h = (h xor (h shr 15))*0x2C1B3C6D'u32
  h = (h xor (h shr 12))*0x297A2D39'u32
  float32((h xor (h shr 15)) shr 8)/16777216'f32

func launch*(spec: SparkSpec, born: float32, at, speed: Triple, radius: float32,
             floor = -Inf.float32, seed = 1'u32, bounces = 5): SparkFlight =
  ## Follow one grain until it goes dark. `floor` is the height of level ground in
  ## metres, or -Inf for none. After its last bounce it lies where it landed.
  if not (radius > 0 and radius < 0.05) or bounces notin 0..32:
    raise newException(ValueError, "Expected a grain radius in metres and 0..32 bounces")
  for v in [born, at[0], at[1], at[2], speed[0], speed[1], speed[2]]:
    if not (abs(v) < 1e7): raise newException(ValueError, "Spark launch must be finite")
  let mm = radius*1000
  result = SparkFlight(born: born, radius: radius, drag: max(0.02'f32, spec.dragAt*pow(mm, -spec.dragPower)),
    rise: spec.riseAt*pow(mm, spec.coolPower), cool: spec.coolAt*pow(mm, spec.coolPower),
    start: spec.start, peak: spec.peak, gravity: spec.gravity)
  result.life = result.rise+result.cool*ln((spec.peak-ambient)/(spec.dark-ambient))
  var arc = Arc(at: at, speed: speed)
  if arc.at[1] < floor: arc.at[1] = floor
  result.arcs.add arc
  for k in 0..bounces:
    if floor == -Inf.float32: break
    let left = result.life-arc.start
    if left <= 0 or arc.along(result.drag, spec.gravity, left)[1] >= floor: break
    # The path is an arch, so there is one way down through the floor after its top.
    let fall = spec.gravity/result.drag
    var lo = if arc.speed[1] <= 0: 0'f32 else: ln(1+arc.speed[1]/fall)/result.drag
    var hi = left
    for i in 0..<24:
      let mid = (lo+hi)*0.5'f32
      if arc.along(result.drag, spec.gravity, mid)[1] > floor: lo = mid else: hi = mid
    let into = arc.speedAt(result.drag, spec.gravity, hi)
    var next = Arc(start: arc.start+hi, at: arc.along(result.drag, spec.gravity, hi))
    next.at[1] = floor
    let rebound = -into[1]*spec.restitution*(0.6'f32+0.8'f32*chance(seed, 3*k))
    if k == bounces or rebound < 0.12'f32:
      result.arcs.add next # It has stopped, and glows where it lies.
      break
    let rush = sqrt(into[0]*into[0]+into[1]*into[1]+into[2]*into[2])
    let turn = chance(seed, 3*k+1)*2*PI.float32
    let kick = rush*spec.scatter*chance(seed, 3*k+2)
    next.speed = [into[0]*spec.skid+cos(turn)*kick, rebound, into[2]*spec.skid+sin(turn)*kick]
    result.arcs.add next
    arc = next

func alive*(f: SparkFlight, t: float32): bool = t >= f.born and t < f.born+f.life

func arcAt(f: SparkFlight, age: float32): int =
  for i in 1..f.arcs.high:
    if age >= f.arcs[i].start: result = i

func resting(f: SparkFlight, i: int): bool =
  i > 0 and f.arcs[i].speed == [0'f32, 0, 0]

func position*(f: SparkFlight, t: float32): Triple =
  ## Metres, at t on the caller's clock. Times outside its life hold the nearest end.
  let age = clamp(t-f.born, 0'f32, f.life)
  let i = f.arcAt(age)
  if f.resting(i): f.arcs[i].at else: f.arcs[i].along(f.drag, f.gravity, age-f.arcs[i].start)

func velocity*(f: SparkFlight, t: float32): Triple =
  ## m/s.
  let age = clamp(t-f.born, 0'f32, f.life)
  let i = f.arcAt(age)
  if f.resting(i): [0'f32, 0, 0] else: f.arcs[i].speedAt(f.drag, f.gravity, age-f.arcs[i].start)

func temperature*(f: SparkFlight, t: float32): float32 =
  ## Kelvin. It burns hotter after it leaves the metal, then cools.
  let age = clamp(t-f.born, 0'f32, f.life)
  if age < f.rise:
    let u = age/f.rise
    f.start+(f.peak-f.start)*u*(2-u)
  else: ambient+(f.peak-ambient)*exp(-(age-f.rise)/f.cool)

func turns*(f: SparkFlight): seq[float32] =
  ## The instants it bounced, on the caller's clock. A trail drawn across one bends to a V.
  for i in 1..f.arcs.high: result.add f.born+f.arcs[i].start

func seen(kelvin: float32): array[3, float64] =
  ## Glow as linear sRGB, by way of the eye's response (Wyman, Sloan and Shirley fits
  ## to the CIE 1931 curves). Three sampled wavelengths come out far too yellow.
  func lobe(nm, at, below, above: float64): float64 =
    let d = (nm-at)/(if nm < at: below else: above)
    exp(-0.5*d*d)
  var x, y, z = 0.0
  for i in 0..32:
    let nm = 400.0+i.float64*10
    let glow = pow(nm/600.0, -5)/(exp(1.4388e7/(nm*kelvin))-1)*1e4
    x += glow*(1.056*lobe(nm, 599.8, 37.9, 31.0)+0.362*lobe(nm, 442.0, 16.0, 26.7)-0.065*lobe(nm, 501.1, 20.4, 26.2))
    y += glow*(0.821*lobe(nm, 568.8, 46.9, 40.5)+0.286*lobe(nm, 530.9, 16.3, 31.1))
    z += glow*(1.217*lobe(nm, 437.0, 11.8, 36.0)+0.681*lobe(nm, 459.0, 26.0, 13.8))
  [max(0.0, 3.2406*x-1.5372*y-0.4986*z), max(0.0, -0.9689*x+1.8758*y+0.0415*z), max(0.0, 0.0557*x-0.2040*y+1.0570*z)]

func incandescence*(kelvin: float32, white = 2100'f32): Triple =
  ## Linear sRGB light of glowing metal, with red 1 at the `white` temperature.
  ## Brightness falls far faster than temperature: by about 200 times from 2100 K to 1400 K.
  if not (kelvin > 0 and white > 0): raise newException(ValueError, "Temperature must be positive")
  let top = white.seen[0]
  let c = kelvin.seen
  for i in 0..2: result[i] = float32(c[i]/top)

func burst*(spec: SparkSpec, f: SparkFlight, t: float32, count: int, seed: uint32,
            force = 3.5'f32, floor = -Inf.float32): seq[SparkFlight] =
  ## Gas trapped in a burning steel grain splits it. The pieces share its metal, keep
  ## its speed, and fly apart at up to `force` m/s. End the parent at `t` yourself.
  if count notin 1..64 or force < 0: raise newException(ValueError, "Expected 1..64 pieces")
  let at = f.position(t)
  let v = f.velocity(t)
  for i in 0..<count:
    let z = 2*chance(seed, 5*i)-1
    let a = chance(seed, 5*i+1)*2*PI.float32
    let h = sqrt(max(0'f32, 1-z*z))
    let push = force*(0.35'f32+0.65'f32*chance(seed, 5*i+2))
    let r = f.radius*pow(count.float32, -1/3)*(0.6'f32+0.5'f32*chance(seed, 5*i+3))
    result.add spec.launch(t, at, [v[0]+cos(a)*h*push, v[1]+z*push, v[2]+sin(a)*h*push], r, floor, seed+uint32(i), 2)
