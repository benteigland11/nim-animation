## A roller chain running round two sprockets. Every link is its own rigid part,
## and the sprockets turn at exactly the speed the chain runs.
##
##   let loop = chainLoop(links = 26, pitch = 0.040, radius = 0.070)
##   for i in 0 ..< loop.links: ... put a link at loop.linkAt(i, travel)
##
## The loop lies flat in X and Y, long way along Y, with Z along the pins.
import std/math
import ./[forms, surface, plating]

type ChainLoop* = object
  links*: int
  pitch*, radius*: float32
  reach*: float32        ## between the two sprocket centres

func chainLoop*(links: int; pitch, radius: float32): ChainLoop =
  ## Metres. The centres sit wherever this many links makes the chain just tight.
  let reach = 0.5'f32 * (links.float32 * pitch - Turn * radius)
  if links < 6 or links mod 2 == 1 or not (pitch > 0 and radius > 0): raise newException(ValueError, "A chain needs an even number of links, six or more")
  if reach < 2 * radius: raise newException(ValueError, "Too few links: the sprockets would touch")
  ChainLoop(links: links, pitch: pitch, radius: radius, reach: reach)

func pinAt(c: ChainLoop; s: float32): Vec3 =
  let arc = 0.5'f32 * Turn * c.radius
  let whole = 2 * (c.reach + arc)
  var s = s - floor(s / whole) * whole
  if s < c.reach: return vec3(c.radius, s - 0.5'f32 * c.reach, 0)
  s -= c.reach
  if s < arc: return vec3(c.radius * cos(s / c.radius), 0.5'f32 * c.reach + c.radius * sin(s / c.radius), 0)
  s -= arc
  if s < c.reach: return vec3(-c.radius, 0.5'f32 * c.reach - s, 0)
  s -= c.reach
  vec3(-c.radius * cos(s / c.radius), -0.5'f32 * c.reach - c.radius * sin(s / c.radius), 0)

func linkAt*(c: ChainLoop; i: int; travel: float32): Pose =
  ## Middle of link `i` after the chain has run `travel` metres. Y runs to the next pin.
  let a = c.pinAt(i.float32 * c.pitch + travel)
  let b = c.pinAt((i + 1).float32 * c.pitch + travel)
  let m = (a + b) * 0.5'f32
  moveBy(m[0], m[1], m[2]) * roll(radians(arctan2(a[0] - b[0], b[1] - a[1])))

func sprocketTurn*(c: ChainLoop; travel: float32): Pose = roll(radians(travel / c.radius))

proc linkStock*(pitch, wide: float32; inner: bool): Mesh =
  ## Two side plates, their pin, and a roller. Outer links straddle inner ones.
  let z = if inner: 0.30'f32 * wide else: 0.44'f32 * wide
  let bone = extrude(@[[-0.20'f32, -0.66'f32], [0.20, -0.66], [0.36, -0.48], [0.38, 0.0], [0.36, 0.48], [0.20, 0.66], [-0.20, 0.66], [-0.36, 0.48], [-0.38, 0.0], [-0.36, -0.48]], metres(1))
  let round = revolve(@[(0'f32, -0.5'f32), (1.0, -0.5), (1.0, 0.5), (0.0, 0.5)], 10)
  var parts: seq[Mesh]
  proc add(m: Mesh; p: Pose; w, h, d: float32) =
    parts.add m.deform(proc(q: Point[Local]; u, v: float32): Point[Local] =
      let r = q.rawVec3
      p.apply(localPoint(r[0] * w, r[1] * h, r[2] * d)))
  for s in [-1'f32, 1]: add(bone, moveBy(0, 0, s * z - 0.05'f32 * wide), pitch, pitch, 0.10'f32 * wide)
  if inner:
    for s in [-1'f32, 1]: add(round, moveBy(0, s * 0.5'f32 * pitch, 0) * pitch(radians(0.25'f32 * Turn)), 0.30'f32 * pitch, 0.5'f32 * wide, 0.30'f32 * pitch)
  else:
    for s in [-1'f32, 1]: add(round, moveBy(0, s * 0.5'f32 * pitch, 0) * pitch(radians(0.25'f32 * Turn)), 0.16'f32 * pitch, 1.10'f32 * wide, 0.16'f32 * pitch)
  result = merged(parts)
  result.validate()
