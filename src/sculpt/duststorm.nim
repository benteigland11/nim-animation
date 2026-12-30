## A dust storm: thick brown air, streaks and snakes of sand on the wind, headlight
## beams in it, and lightning. `lookDustStorm` in `compose` sets the light and this
## module fills the air. Every part takes the scene's seconds, so a frame rendered on
## its own matches its neighbours.
import std/[math, strutils]
import ./[api, atmosphere, openair, studio, surface]

type
  DustStorm* = object
    visibility*: float32   ## Metres at which a dark shape has gone.
    toward*: float32       ## The way the wind blows, radians about Y from +Z.
    speed*: float32        ## Metres per second.
    seed*: uint32
  LightningFlash* = object
    ## One lightning flash. `from0` is where the light comes from.
    at*: float32           ## Seconds.
    from0*: Vec3
    power*: float32

func dustStorm*(visibility = 130'f32; toward = 1.2'f32; speed = 17'f32; seed = 1'u32): DustStorm =
  ## Under 60 metres a wide shot has nothing in it. Over 400 it reads as haze.
  if not (visibility in 10'f32..5000'f32 and speed in 0'f32..60'f32 and isFinite(toward)):
    raise newException(ValueError, "A dust storm needs 10 to 5000 metres of visibility and wind up to 60 metres a second")
  DustStorm(visibility: visibility, toward: toward, speed: speed, seed: seed)

func extinction*(s: DustStorm): float32 = 3.912'f32 / s.visibility
  ## Per metre, from the usual 2 percent contrast rule.

func ease3(a, b, x: float32): float32 =
  let t = clamp((x - a) / (b - a), 0'f32, 1'f32)
  t * t * (3 - 2 * t)

func thickness*(s: DustStorm; p: Vec3; seconds: float32; ground = 0'f32): float32 =
  ## Dust at a point against the storm's mean. Long streaks ride the wind, and sand
  ## snakes run knee high over the ground.
  let along = p[0] * sin(s.toward) + p[2] * cos(s.toward) - s.speed * seconds
  let across = p[0] * cos(s.toward) - p[2] * sin(s.toward)
  let up = p[1] - ground
  # Gusts bend the streaks, or they look combed.
  let bend = 2.4'f32 * valueNoise3(vec3(along * 0.05'f32, up * 0.08'f32, across * 0.05'f32), s.seed + 5)
  let streak = fbm3(vec3(along * 0.034'f32, up * 0.15'f32 + along * 0.006'f32, (across + bend) * 0.085'f32), 4, s.seed)
  let gust = fbm3(vec3(along * 0.016'f32, 0.5, across * 0.022'f32), 2, s.seed + 11)
  let snake = fbm3(vec3(along * 0.12'f32, 0.5, (across + bend) * 0.75'f32), 3, s.seed + 23)
  let low = exp(-max(0'f32, up) / 0.55'f32)
  # Sheets with thin air between them. An even spread of dust shows no wind at all.
  0.22'f32 + 2.7'f32 * ease3(-0.04'f32, 0.42'f32, streak + 0.5'f32 * gust) + 5.5'f32 * low * ease3(0.02'f32, 0.5'f32, snake)

proc stormAir*(s: DustStorm; eye, aim: Vec3; seconds = 0'f32; ahead = 58'f32; tall = 15'f32;
               ground = 0'f32; colour = vec3(0.20, 0.108, 0.050); share = 0.55'f32): Atmosphere =
  ## The moving dust near the lens, for `light.air`. The rest of the storm is the
  ## look's distance haze. `colour` is the light in the dust, about the look's horizon,
  ## and `share` how much of the storm this part holds.
  if not (ahead in 4'f32..300'f32 and tall in 1'f32..100'f32 and share in 0'f32..2'f32):
    raise newException(ValueError, "Storm air needs 4 to 300 metres ahead, 1 to 100 up and a share in 0..2")
  var way = vec3(aim[0] - eye[0], 0, aim[2] - eye[2])
  if length(way) < 1e-3: way = vec3(0, 0, 1)
  way = unit(way)
  let mid = vec3(eye[0], 0, eye[2]) + way * (ahead * 0.5'f32 - 1.5'f32)
  let side = vec3(way[2], 0, -way[0])
  # A level box, turned with the axes, that holds what the lens can see.
  let half = ahead * 0.5'f32
  let hx = abs(way[0]) * half + abs(side[0]) * half * 0.95'f32
  let hz = abs(way[2]) * half + abs(side[2]) * half * 0.95'f32
  let low = vec3(mid[0] - hx, ground - 1.5'f32, mid[2] - hz)
  let high = vec3(mid[0] + hx, ground + tall, mid[2] + hz)
  result = mist(Point[World](low), Point[World](high), s.extinction * share, colour,
    [clamp(int(hx * 2 / 0.45'f32), 24, 170), clamp(int(tall / 0.32'f32), 16, 64), clamp(int(hz * 2 / 0.45'f32), 24, 170)], metres(0.5), 0.9)
  result.sunScatter = 0.8
  let storm = s
  result.shape = proc(p: Point[World]): float32 =
    let v = p.rawVec3
    # Fade out at the walls of the box, or its edge shows.
    var inside = 1'f32
    for k in [0, 2]: inside *= ease3(0, 6, min(v[k] - low[k], high[k] - v[k]))
    inside *= ease3(0, tall * 0.3'f32, high[1] - v[1])
    if inside <= 0: return 0
    inside * storm.thickness(v, seconds, ground)

proc headlight*(air: var Atmosphere; at, target: Vec3; colour = vec3(1.0, 0.86, 0.62); power = 260'f32; spread = 13'f32) =
  ## A lamp whose beam shows in the dust and lights what it hits. Put `at` a hand's
  ## breadth in front of the lens glass, clear of the car.
  air.spotlight(Point[World](at), Point[World](target), colour * power, degrees(spread), 0.7, metres(0.09))

func lampOf*(art: Sculpture; name: string): Vec3 =
  ## The middle of the glowing parts whose name begins with `name`, such as
  ## "/needle/lamp". A lamp on a machine that changes shape moves, so ask every frame.
  var n = 0
  for p in art.pieces:
    if not string(p.id).startsWith(name) or max(p.finish.glow[0], max(p.finish.glow[1], p.finish.glow[2])) < 0.5'f32: continue
    var mid: Vec3
    for v in p.mesh.vertices: mid = mid + apply(p.toWorld, v).rawVec3 * (1 / p.mesh.vertices.len.float32)
    result = result + mid
    inc n
  if n == 0: raise newException(ValueError, "Nothing that glows is called " & name)
  result = result * (1 / n.float32)

proc wheelDust*(air: var Atmosphere; storm: DustStorm; path: proc(t: float32): Vec3; seconds: float32; wide = 1.7'f32;
                amount = 1'f32; life = 1.7'f32; colour = vec3(0, 0, 0); seed = 1'u32) =
  ## What the back wheels throw up, for the air of the shot. `path` is the ground under
  ## the back axle. Dust is born where the wheels were, more of it the faster they went,
  ## then swells, rises and leaves with the wind. It needs nothing kept between frames.
  const every = 0.024'f32
  let first = int(floor((seconds - life) / every)) + 1
  for k in first..int(floor(seconds / every)):
    let born = k.float32 * every
    let age = seconds - born
    let at = path(born)
    let run = (path(born + 0.02'f32) - path(born - 0.02'f32)) * 25'f32
    let pace = length(run)
    if pace < 1.5'f32: continue
    for s in [-1'f32, 1]:
      let s = s  # Closures below need their own copy.
      func n(lane: float32): float32 = valueNoise3(vec3(k.float32 * 0.77'f32, lane + s, 0.5), seed)
      let side = unit(vec3(run[2], 0, -run[0])) * (s * wide * 0.5'f32)
      let size = 0.38'f32 + 1.55'f32 * sqrt(age) * (0.8'f32 + 0.35'f32 * n(3.5))
      # Thrown backward off the tyre, then stopped by the air within half a second.
      let drift = vec3(sin(storm.toward), 0, cos(storm.toward)) * (storm.speed * 0.35'f32 * max(0'f32, age - 0.2'f32))
      let p = at + side - run * (0.10'f32 * (1 - exp(-age * 4))) + drift + vec3(0.5'f32 * n(1.5), 0.15'f32 + size * 0.55'f32 + 0.35'f32 * n(2.5), 0.5'f32 * n(5.5))
      let fade = (1 - age / life) * smoothstep(0'f32, 0.05'f32, age)
      let thick = amount * 0.55'f32 * min(1.4'f32, pace / 30) * fade / (size * size)
      if thick > 1e-3'f32: air.puff(Point[World](p), metres(size), thick, colour)

func flicker*(f: LightningFlash; seconds: float32; seed = 1'u32; shutter = 0.021'f32): float32 =
  ## Brightness of a flash, averaged over the shutter: 3 to 5 strokes 35 to 90 ms
  ## apart, the first the strongest, with a dim glow that hangs on after one of them.
  proc pick(k: int): float32 =
    var h = seed * 0x9E3779B9'u32 + uint32(k) * 0x85EBCA6B'u32 + uint32(int(f.at * 100) and 0xFFFF) * 0xC2B2AE35'u32
    h = (h xor (h shr 15)) * 0x2C1B3C6D'u32
    float32((h xor (h shr 13)) shr 8) / 16777216'f32
  func held(t0, t1, fall: float32): float32 =
    ## Mean of exp(-t/fall) over the shutter, zero before the stroke.
    if t1 <= 0: return 0
    let a = max(0'f32, t0)
    fall * (exp(-a / fall) - exp(-t1 / fall)) / (t1 - t0)
  let strokes = 3 + int(pick(1) * 2.99'f32)
  let glows = int(pick(2) * strokes.float32)
  var at = f.at
  for i in 0..<strokes:
    let strong = if i == 0: 1'f32 else: 0.35'f32 + 0.5'f32 * pick(10 + i)
    let since = seconds - at
    result += strong * held(since, since + shutter, 0.016)
    if i == glows: result += 0.16'f32 * held(since, since + shutter, 0.13)
    at += 0.035'f32 + 0.055'f32 * pick(20 + i)
  result * f.power

proc lightning*(light: var Studio; flashes: openArray[LightningFlash]; seconds: float32; colour = vec3(0.80, 0.86, 1.0)): float32 {.discardable.} =
  ## Lights the frame with whatever flashes are on. The dust itself lights up, so things
  ## near the lens turn to silhouettes, and the brightest flash casts hard shadows.
  ## Call it after `light.air` is set. Returns the strength.
  var best = 0'f32
  var way: Vec3
  for i, f in flashes:
    let b = f.flicker(seconds, uint32(i + 1))
    result += b
    if b > best: (best, way) = (b, unit(f.from0))
  if result <= 1e-4: return
  let burn = colour * result
  light.openAir.horizon = light.openAir.horizon + burn * 0.13'f32
  light.openAir.zenith = light.openAir.zenith + burn * 0.20'f32
  if best > 0:
    # The dust round the stroke burns brightest, low and far on its side.
    if light.air.bounded:
      let (low, high) = light.air.span
      let level = unit(vec3(way[0], 0, way[2]))
      let mid = (low + high) * 0.5'f32
      let far = min((high[0] - low[0]), (high[2] - low[2])) * 0.40'f32
      let core = vec3(mid[0], low[1] + (high[1] - low[1]) * 0.75'f32, mid[2]) + level * far
      for i in 0..2:
        light.air.puff(Point[World](core + vec3(level[2], 0.15, -level[0]) * ((i.float32 - 1) * 7)), metres(16 - 4 * abs(i.float32 - 1)), 0.010, burn * 1.6'f32)
    light.sun = sunlight(Direction[World](way), light.sun.energy * 0.2'f32 + colour * (best * 2.2'f32), degrees(1.0'f32))
    light.openAir.sunDir = way
    light.openAir.sunColor = light.sun.energy
