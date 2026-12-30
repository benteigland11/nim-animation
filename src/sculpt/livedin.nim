## Put a studio object in a real, used place.
##
## A path-traced object still looks like a video game when light reaches it
## evenly from every side and every surface is new. Two things fix most of that:
##
## - `unseenRoom` surrounds the set with walls the camera never sees. They darken
##   the fill, colour it and leave real shadow in the corners. `skyPane` is a
##   window with no sun in it. Glossy surfaces reflect its bars.
## - Outdoors, `neighbours` puts `buildings` and poles around a yard. `openCountry`
##   is the land beyond, out to hills on the horizon, with trees, loose stones and weeds.
## - Worn materials change roughness where hands go, collect stains at rims and
##   break up regular patterns.
##
## Use at least four bounces with a room. Light has further to travel.
import std/[math, strutils]
import ./[api, forms, surface, cinema, realism, buildings]

type
  RoomSide* = enum
    ceiling, floor, left, right, front, rear
  Country* = ref object
    ## Meshes centred on the set, with the ground near y = 0. Build them once.
    land*, trees*, stones*, weeds*, straw*: Mesh
  GroundHeight* = proc(x, z: float32): float32 {.closure.}
  GroundMask* = proc(x, z: float32): bool {.closure.}
  RoomPaint* = array[RoomSide, Vec3]  ## Linear diffuse colour for each side.

const kitchenPaint*: RoomPaint = [
  vec3(0.52, 0.49, 0.43), vec3(0.16, 0.085, 0.045), vec3(0.52, 0.49, 0.43),
  vec3(0.30, 0.17, 0.11), vec3(0.34, 0.33, 0.30), vec3(0.20, 0.19, 0.17)]
  ## Cream walls, a dark wood floor and one terracotta side.

proc unseenRoom*(art: var Sculpture; site: Mount; name: string; low, high: Vec3;
                 paint = kitchenPaint; open: set[RoomSide] = {}; sunGap = 0'f32) =
  ## Six bouncing sides around `low`..`high`, in the mount's space. Leave out the
  ## sides your set already has and the one the sun enters through. `sunGap`
  ## stops the ceiling short of an open left or right side, so high sun gets in.
  for k in 0..2:
    if not (isFinite(low[k]) and isFinite(high[k]) and high[k] - low[k] > 0.05'f32):
      raise newException(ValueError, "A room needs finite corners with low below high")
  if not (sunGap >= 0 and sunGap < high[0] - low[0]):
    raise newException(ValueError, "sunGap must be smaller than the room's width")
  if sunGap > 0 and ({left, right} * open).card != 1:
    raise newException(ValueError, "sunGap needs exactly one of left or right to be open")
  const thick = 0.04'f32
  let room = site.child(name, moveBy(0, 0, 0))
  let size = high - low
  let mid = (low + high) * 0.5'f32
  for side in RoomSide:
    if side in open: continue
    var at = mid
    var box = size + vec3(thick, thick, thick)
    case side
    of ceiling:
      at[1] = high[1]
      box[1] = thick
      box[0] -= sunGap
      at[0] += (if left in open: 0.5'f32 else: -0.5'f32) * sunGap
    of floor: at[1] = low[1]; box[1] = thick
    of left: at[0] = low[0]; box[0] = thick
    of right: at[0] = high[0]; box[0] = thick
    of front: at[2] = low[2]; box[2] = thick
    of rear: at[2] = high[2]; box[2] = thick
    art.put(room, $side, blockMesh(box), enamel(paint[side], metal = 0, roughness = 0.93),
      moveBy(at[0], at[1], at[2]))

proc skyPane*(art: var Sculpture; name: string; subject, toward: Vec3; distance: float32;
              radiance: Vec3; width = 0.70'f32; height = 0.92'f32;
              frame = vec3(0.52, 0.49, 0.43)) =
  ## A barred window full of sky, facing `subject` from the direction `toward`.
  ## Keep it out of shot and clear of the sun's path.
  let d = unit(toward)
  if not (distance > 0 and isFinite(distance)) or abs(d[1]) > 0.98'f32:
    raise newException(ValueError, "A sky pane needs a positive distance and a sideways direction")
  let at = subject + d * distance
  let site = root().child(name, moveBy(at[0], at[1], at[2]) * yaw(radians(arctan2(d[0], d[2]))))
  let wood = enamel(frame, metal = 0, roughness = 0.95)
  art.lightPanel(site, "pane", metres(width), metres(height), radiance)
  art.put(site, "cross_v", blockMesh(vec3(0.035, height + 0.04'f32, 0.02)), wood, moveBy(0, 0, -0.03))
  art.put(site, "cross_h", blockMesh(vec3(width + 0.04'f32, 0.030, 0.02)), wood, moveBy(0, height * 0.13'f32, -0.03))

proc fieldStone*(seed = 0'u32; around = 28; rows = 16): Mesh =
  ## A lumpy, flattened stone about one metre across, resting near y = 0.
  patch(around, rows, proc(u, v: float32): Point[Local] =
    let a = Turn * u
    let b = float32(PI) * (v - 0.5'f32)
    let d = vec3(cos(b) * cos(a), sin(b), cos(b) * sin(a))
    let r = 0.44'f32 + 0.13'f32 * valueNoise3(d * 1.6'f32, seed) + 0.05'f32 * valueNoise3(d * 4.3'f32, seed)
    localPoint(d[0] * r, d[1] * r * 0.72'f32, d[2] * r * 0.85'f32), true)

func chance(i, k: int; seed: uint32): float32 =
  let x = sin(i.float32 * 12.9898'f32 + k.float32 * 78.233'f32 + float32(seed mod 997) * 3.7'f32) * 437.5'f32
  x - floor(x)

proc scatter(into: Mesh; form: Mesh; at, size: Vec3; turn: float32) =
  ## Add a turned, scaled copy of `form`.
  let first = into.vertices.len.int32
  let c = cos(turn)
  let s = sin(turn)
  for i in 0..form.vertices.high:
    let p = form.vertices[i].rawVec3
    let q = vec3(p[0] * size[0], p[1] * size[1], p[2] * size[2])
    into.vertices.add localPoint(at[0] + c * q[0] + s * q[2], at[1] + q[1], at[2] - s * q[0] + c * q[2])
    let n = form.normals[i].rawVec3
    let m = unit(vec3(n[0] / size[0], n[1] / size[1], n[2] / size[2]))
    into.normals.add Normal[Local](vec3(c * m[0] + s * m[2], m[1], c * m[2] - s * m[0]))
    into.uv.add form.uv[i]
  for t in form.triangles:
    # Slivers at a form's poles collapse once they stand far from the origin.
    let a = into.vertices[t[0] + first].rawVec3
    let n = cross(into.vertices[t[1] + first].rawVec3 - a, into.vertices[t[2] + first].rawVec3 - a)
    if dot(n, n) > 1e-18'f32: into.triangles.add [t[0] + first, t[1] + first, t[2] + first]

func landHeight*(x, z, clear: float32; seed = 1'u32): float32 =
  ## Height of `openCountry`. Flat near the set, then rolling, then hills.
  let far = sqrt(x * x + z * z)
  let p = vec3(x, float32(seed mod 997) * 3.1'f32, z)
  let roll = smoothstep(clear * 2, clear * 2 + 140, far)
  let hills = smoothstep(240, 1500, far)
  let range = smoothstep(1300, 4600, far)
  result = -0.012'f32 - 0.03'f32 * (1 + valueNoise3(p * 0.21'f32))
  if roll > 0:
    result += roll * (1.6'f32 * fbm3(p * 0.013'f32, 3) + 0.6'f32)
    result += hills * 46 * max(0'f32, 0.35'f32 + fbm3(p * 0.0021'f32, 4, 7'u32))
    result += range * 330 * max(0'f32, 0.22'f32 + fbm3(p * 0.00062'f32, 5, 11'u32))

proc openCountry*(clear: float32; seed = 1'u32; inner = 0.6'f32; ground: GroundHeight = nil;
                  innerZ = 0'f32; growth = true; blocked: GroundMask = nil): Country =
  ## Land from `inner` metres out to six kilometres around a set that fills
  ## `clear` metres. The sky's haze sets the distance, see `openair`.
  ##
  ## Worlds do the following by themselves, see `landAround`. Around terrain of your
  ## own, pass its height function as `ground` and half its width as `inner`, with
  ## `innerZ` for half its depth when that differs. The land joins its edge, and
  ## grass and stones stand on it where `blocked` is false. Without `growth` there
  ## are no plants.
  if not (clear > 1 and isFinite(clear) and inner > 0 and inner < 1000):
    raise newException(ValueError, "Open country needs a clear radius over a metre and an inner radius under a kilometre")
  let own = ground
  let deep = if innerZ > 0: innerZ else: inner
  var level = 0'f32
  if own != nil:
    for i in 0..<32:
      let a = Turn * i.float32 / 32
      let reach = min(inner / max(1e-4'f32, abs(sin(a))), deep / max(1e-4'f32, abs(cos(a))))
      level += own(reach * sin(a), reach * cos(a)) / 32
  proc height(x, z: float32): float32 =
    if own == nil: return landHeight(x, z, clear, seed)
    let ex = clamp(x, -inner, inner)
    let ez = clamp(z, -deep, deep)
    let out1 = sqrt((x - ex) * (x - ex) + (z - ez) * (z - ez))
    if out1 <= 0: return own(x, z)
    # Carry the edge's height outward and let it settle.
    level + (own(ex, ez) - level) * (1 - smoothstep(0, inner * 5, out1)) + landHeight(x, z, clear, seed) * smoothstep(0, inner, out1)
  # A little under your terrain, so the two never flicker where they overlap.
  let hole = if own == nil: inner else: min(inner, deep) * 0.97'f32
  let base = 6000'f32 / hole
  let land = patch(420, 72, proc(u, v: float32): Point[Local] =
    let far = hole * pow(base, v)
    let x = far * sin(Turn * u)
    let z = far * cos(Turn * u)
    localPoint(x, height(x, z) - (if own != nil and abs(x) <= inner and abs(z) <= deep: 0.12'f32 else: 0'f32), z), true)
  result = Country(land: land, trees: Mesh(), stones: Mesh(), weeds: Mesh(), straw: Mesh())
  # Trees gather in woods and hedges.
  let crown = patch(8, 6, proc(u, v: float32): Point[Local] =
    let a = Turn * u
    let b = float32(PI) * (v - 0.5'f32)
    let d = vec3(cos(b) * cos(a), sin(b), cos(b) * sin(a))
    let r = 0.47'f32 + 0.09'f32 * valueNoise3(d * 2.1'f32, 5'u32)
    localPoint(d[0] * r, d[1] * r, d[2] * r), true)
  let leaf = Mesh(vertices: @[localPoint(-0.5, 0, 0), localPoint(0.5, 0.1, 0), localPoint(0.05, 0.75, 0.2)],
    normals: @[Normal[Local](vec3(0, 0.6, 0.8)), Normal[Local](vec3(0, 0.6, 0.8)), Normal[Local](vec3(0, 0.6, 0.8))],
    uv: @[[0'f32, 0'f32], [1'f32, 0'f32], [0.5'f32, 1'f32]], triangles: @[[0'i32, 1, 2]])
  for i in 0..<(if growth: 1200 else: 0):
    let far = max(inner, clear * 2.4'f32) + 42 + 900 * pow(chance(i, 31, seed), 1.5'f32)
    let turn = Turn * chance(i, 32, seed)
    let x = far * sin(turn)
    let z = far * cos(turn)
    if fbm3(vec3(x, 3, z) * 0.011'f32, 3, seed + 3) < 0.10'f32: continue
    let tall = 4 + 8 * chance(i, 33, seed)
    let wide = tall * (0.62'f32 + 0.35'f32 * chance(i, 34, seed))
    let y = height(x, z) - 0.2'f32
    let middle = y + tall * 0.46'f32
    result.trees.scatter(crown, vec3(x, middle, z), vec3(wide, tall, wide) * 0.94'f32, 9 * chance(i, 35, seed))
    # Boughs and sprays of leaves break the outline where it can be seen.
    if far > 420: continue
    for b in 0..(if far < 230: 4 else: 1):
      let a = Turn * (b.float32 + 0.7'f32 * chance(i * 17 + b, 61, seed)) / 5
      let size = wide * (0.42'f32 + 0.25'f32 * chance(i * 17 + b, 62, seed))
      result.trees.scatter(crown, vec3(x + 0.30'f32 * wide * sin(a), middle + tall * (0.42'f32 * chance(i * 17 + b, 63, seed) - 0.14'f32), z + 0.30'f32 * wide * cos(a)),
        vec3(size, size, size), 9 * chance(i * 17 + b, 64, seed))
    for b in 0..<(if far < 130: 650 elif far < 230: 240 else: 60):
      let a = Turn * chance(i * 1103 + b, 36, seed)
      let up = 2 * chance(i * 1103 + b, 37, seed) - 1
      let out1 = 0.36'f32 + 0.11'f32 * chance(i * 1103 + b, 38, seed)
      let ring = sqrt(max(0'f32, 1 - up * up)) * out1
      let size = (if far < 130: 0.44'f32 elif far < 230: 0.62'f32 else: 1.0'f32) * (0.6'f32 + 0.8'f32 * chance(i * 1103 + b, 39, seed))
      result.trees.scatter(leaf, vec3(x + wide * ring * sin(a), middle + tall * up * out1, z + wide * ring * cos(a)),
        vec3(size, size, size), a + 1.4'f32 * chance(i * 1103 + b, 40, seed))
  # Stones collect at the edges, away from traffic.
  let forms = [fieldStone(seed + 1, 6, 4), fieldStone(seed + 2, 6, 4), fieldStone(seed + 3, 6, 4)]
  for i in 0..<900:
    let far = clear * (0.42'f32 + 1.7'f32 * sqrt(chance(i, 41, seed)))
    let turn = Turn * chance(i, 42, seed)
    let rare = pow(chance(i, 43, seed), 5'f32)
    let size = 0.012'f32 + 0.05'f32 * rare + (if far > clear * 1.42'f32: 0.16'f32 * rare else: 0'f32)
    let x = far * sin(turn)
    let z = far * cos(turn)
    if blocked != nil and blocked(x, z): continue
    # The yard's slab hides the land under it, so stones stand on whichever is higher.
    let floor = if own == nil and max(abs(x), abs(z)) < clear: 0'f32 else: height(x, z)
    result.stones.scatter(forms[i mod 3], vec3(x, floor + 0.12'f32 * size, z), vec3(size, size, size), 9 * chance(i, 44, seed))
  let meadow = min(min(inner, deep) * 0.95'f32, 55)
  for i in 0..<(if not growth: 0 elif own == nil: 420 else: 9000):
    let far = if own == nil: max(inner, clear * (0.93'f32 + 1.3'f32 * pow(chance(i, 51, seed), 1.6'f32)))
              else: 0.9'f32 + meadow * pow(chance(i, 51, seed), 0.8'f32)
    let turn = Turn * chance(i, 52, seed)
    let x = far * sin(turn)
    let z = far * cos(turn)
    if own == nil and max(abs(x), abs(z)) < clear * 0.96'f32: continue
    if blocked != nil and blocked(x, z): continue
    # Grass grows in stands on open land.
    if own != nil and fbm3(vec3(x, 8, z) * 0.16'f32, 3, seed + 9) + 0.35'f32 * chance(i, 58, seed) < 0.10'f32: continue
    let y = height(x, z)
    let tall = 0.09'f32 + 0.34'f32 * chance(i, 53, seed) * chance(i, 54, seed)
    let tuft = if chance(i, 59, seed) < 0.45'f32: result.straw else: result.weeds
    for b in 0..10:
      let a = Turn * (b.float32 + chance(i * 13 + b, 55, seed)) / 11
      let lean = tall * (0.25'f32 + 0.75'f32 * chance(i * 13 + b, 56, seed))
      let up = tall * (0.65'f32 + 0.5'f32 * chance(i * 13 + b, 57, seed))
      let side = vec3(cos(a), 0, -sin(a)) * (0.002'f32 + 0.010'f32 * tall)
      let root = vec3(x + 0.02'f32 * sin(a), y - 0.01'f32, z + 0.02'f32 * cos(a))
      let mid = root + vec3(sin(a) * lean * 0.35'f32, up * 0.62'f32, cos(a) * lean * 0.35'f32)
      let tip = root + vec3(sin(a) * lean, up, cos(a) * lean)
      let first = tuft.vertices.len.int32
      let n = unit(vec3(sin(a), 0.9, cos(a)))
      for p in [root - side, root + side, mid - side * 0.8'f32, mid + side * 0.8'f32, tip]:
        tuft.vertices.add Point[Local](p)
        tuft.normals.add Normal[Local](n)
        tuft.uv.add [0'f32, 0'f32]
      for t in [[0'i32, 1, 3], [0'i32, 3, 2], [2'i32, 3, 4]]:
        tuft.triangles.add [t[0] + first, t[1] + first, t[2] + first]
  for m in [result.trees, result.stones, result.weeds, result.straw]:
    if m.triangles.len > 0: m.validate()

proc putCountry*(art: var Sculpture; site: Mount; country: Country;
                 earth = vec3(0.125, 0.112, 0.085)) =
  ## Pieces are named `country/...`.
  let out1 = site.child("country", moveBy(0, 0, 0))
  art.put(out1, "land", country.land, enamel(earth, 0, 0.96))
  if country.trees.triangles.len > 0:
    art.put(out1, "trees", country.trees, enamel(vec3(0.034, 0.046, 0.020), 0, 0.95))
  if country.stones.triangles.len > 0:
    art.put(out1, "stones", country.stones, enamel(vec3(0.16, 0.15, 0.135), 0, 0.93))
  if country.weeds.triangles.len > 0:
    art.put(out1, "weeds", country.weeds, enamel(vec3(0.085, 0.095, 0.034), 0, 0.85))
  if country.straw.triangles.len > 0:
    art.put(out1, "straw", country.straw, enamel(vec3(0.21, 0.165, 0.078), 0, 0.85))

func bounds(p: Piece): tuple[low, high: Vec3] =
  result = (vec3(Inf, Inf, Inf), vec3(-Inf, -Inf, -Inf))
  if p.mesh == nil: return
  for q in p.mesh.vertices:
    let v = apply(p.toWorld, q).rawVec3
    for k in 0..2:
      result.low[k] = min(result.low[k], v[k])
      result.high[k] = max(result.high[k], v[k])

proc landAround*(pieces: openArray[Piece]; ground: GroundHeight; waterLevel = NaN.float32): seq[Piece] =
  ## Country for a world that brings its own terrain, so it does not end at the
  ## terrain's edge. Empty unless it clearly fits: one plain terrain mesh at least
  ## 25 metres wide that follows `ground`, dry, open to the sky, and no country yet.
  ## Terrain with its own material is taken as deliberate and left alone. Pale
  ## ground, like sand and snow, gets land and stones but no plants.
  if ground == nil or waterLevel == waterLevel: return
  var boxes: seq[tuple[low, high: Vec3]]
  var land = -1
  var widest = 0'f32
  for i, p in pieces:
    if "country/" in string(p.id): return
    boxes.add p.bounds
    let (low, high) = boxes[^1]
    let across = min(high[0] - low[0], high[2] - low[2])
    if across >= 25 and across > widest and high[1] - low[1] < 0.5'f32 * across and p.mesh.triangles.len > 0:
      land = i
      widest = across
  if land < 0 or widest > 2500 or not pieces[land].finish.canLiven: return
  let (low, high) = boxes[land]
  let mesh = pieces[land].mesh
  let step = max(1, mesh.vertices.len div 200)
  var looked, off = 0
  for i in countup(0, mesh.vertices.high, step):
    let v = apply(pieces[land].toWorld, mesh.vertices[i]).rawVec3
    inc looked
    if abs(v[1] - ground(v[0], v[2])) > 0.10'f32: inc off
  if off * 10 > looked: return
  let half = (high - low) * 0.5'f32
  let mid = (high + low) * 0.5'f32
  for i, b in boxes:
    if i != land and b.low[1] > high[1] + 1 and
        min((b.high[0] - b.low[0]) / half[0], (b.high[2] - b.low[2]) / half[2]) > 1: return  # A roof.
  var things: seq[tuple[low, high: Vec3]]
  for i, b in boxes:
    if i != land and max(b.high[0] - b.low[0], b.high[2] - b.low[2]) > 0.25'f32: things.add b
  let own = ground
  let earth = pieces[land].finish.base
  let country = openCountry(6, inner = half[0], innerZ = half[2],
    ground = proc(x, z: float32): float32 = own(x + mid[0], z + mid[2]),
    growth = (earth[0] + earth[1] + earth[2]) / 3 < 0.22'f32,
    blocked = proc(x, z: float32): bool =
      for b in things:
        if x + mid[0] > b.low[0] and x + mid[0] < b.high[0] and z + mid[2] > b.low[2] and z + mid[2] < b.high[2]: return true)
  var art = Sculpture()
  art.putCountry(root().child("around", moveBy(mid[0], 0, mid[2])), country, earth)
  art.pieces

var countries {.threadvar.}: seq[tuple[clear: float32, seed: uint32, country: Country]]

proc countryAround*(clear: float32; seed = 1'u32): Country =
  ## `openCountry` for a yard, kept after the first call.
  for c in countries:
    if c.clear == clear and c.seed == seed: return c.country
  # The yard's own floor covers the middle.
  result = openCountry(clear, seed, inner = clear * 0.9'f32)
  countries.add (clear, seed, result)

var poleMeshes {.threadvar.}: array[2, Mesh]

proc mast(): Mesh =
  ## A pole that tapers.
  if poleMeshes[0] == nil:
    poleMeshes[0] = sweep(proc(t: float32): Point[Local] = localPoint(0, 7.4'f32 * t, 0),
      proc(t: float32): float32 = 0.125'f32 - 0.035'f32 * t, 4, 12)
  poleMeshes[0]

proc knob(): Mesh =
  if poleMeshes[1] == nil: poleMeshes[1] = ball(0.055, 10, 6)
  poleMeshes[1]

proc neighbours*(art: var Sculpture; site: Mount; clear: float32; sunDir = vec3(0, 1, 0);
                 floorY = 0'f32; seed = 1'u32; lit = 0'f32) =
  ## Works, flats, sheds and houses, poles and open country around a yard, beyond
  ## `clear` metres from the mount. Buildings toward a low sun stay short enough to
  ## keep their shadows off the set. `lit` is the share of rooms with a lamp on,
  ## see `buildings.lampsLit`. Pieces are named `backdrop/...`.
  if not (clear > 1 and isFinite(clear) and isFinite(floorY) and isFinite(sunDir)):
    raise newException(ValueError, "Neighbours need a clear radius over a metre and finite placement")
  let ring = site.child("backdrop", moveBy(0, floorY, 0))
  func pick(i, k: int): float32 = chance(i, k, seed)
  let timber = enamel(vec3(0.075, 0.056, 0.042), 0, 0.9)
  let cable = enamel(vec3(0.020, 0.020, 0.021), 0, 0.6)
  art.putCountry(ring, countryAround(clear, seed))
  let flat = vec3(sunDir[0], 0, sunDir[2])
  let level = length(flat)
  const count = 13
  var fronts: array[count, tuple[turn, gap, tall: float32]]
  for i in 0..<count:
    let turn = Turn * (i.float32 + 0.55'f32 * pick(i, 0)) / count
    let away = vec3(sin(turn), 0, cos(turn))
    let kind = [brickWorks, terrace, metalShed, renderedFlats, brickWorks][int(pick(i, 6) * 4.99'f32)]
    let deep = 7 + 5 * pick(i, 1)
    let gap = clear * (1.15'f32 + 0.75'f32 * pick(i, 2))
    let wide = min(8 + 9 * pick(i, 3), gap * 0.62'f32)
    let tall = 4.2'f32 + 7.5'f32 * pick(i, 4) * pick(i, 5) + 0.10'f32 * (gap - clear)
    var plan = planBuilding(kind, wide, deep, tall, seed * 31 + i.uint32, lit)
    if level > 1e-3'f32 and sunDir[1] > 0 and dot(away, flat) / level > 0.55'f32:
      let most = max(1.6'f32, 0.8'f32 * (gap - 3) * sunDir[1] / level)
      if plan.tall + plan.roofRise > most:
        plan.bareRoof = true
        plan.roof = flatRoof
        plan.tall = max(1.5'f32, min(plan.tall, most - plan.roofRise))
    fronts[i] = (turn, gap, plan.tall)
    art.putBuilding(ring, "block" & $i, building(plan),
      yaw(radians(turn)) * moveBy(0, 0, gap + deep * 0.5'f32) * yaw(radians(Turn * 0.5'f32)))
  for i in 0..4:
    let turn = Turn * (i.float32 + 0.2'f32 + 0.4'f32 * pick(i, 20)) / 5
    let far = clear * 1.08'f32
    let foot = vec3(far * sin(turn), 0, far * cos(turn))
    let pole = ring.child("pole" & $i, moveBy(foot[0], 0, foot[2]) * yaw(radians(turn)))
    art.put(pole, "mast", mast(), timber)
    art.put(pole, "arm", blockMesh(vec3(1.7, 0.10, 0.10)), timber, moveBy(0, 6.9, 0))
    for k in 0..2:
      art.put(pole, "cup" & $k, knob(), enamel(vec3(0.30, 0.29, 0.26), 0, 0.2), moveBy(0.7'f32 * (k - 1).float32, 7.02, 0))
    # A slack line to the nearest wall that stands taller than a shed.
    var near = -1
    for j, f in fronts:
      let off = abs(f.turn - turn)
      if f.tall > 3.4'f32 and min(off, Turn - off) < 0.5'f32 and (near < 0 or abs(fronts[near].turn - turn) > off): near = j
    if near < 0: continue
    let f = fronts[near]
    let tie = vec3((f.gap - 0.05'f32) * sin(f.turn), f.tall - 0.7'f32, (f.gap - 0.05'f32) * cos(f.turn))
    let top = foot + vec3(0, 7.05, 0)
    if length(tie - top) < 1: continue
    art.put(ring, "pole_line" & $i, sweep(proc(t: float32): Point[Local] =
      let p = top * (1 - t) + tie * t
      localPoint(p[0], p[1] - 0.18'f32 * length(tie - top) * t * (1 - t), p[2]), 0.011'f32, 24, 5), cable)

# Both glazes expect a cup with its foot at local y = 0 and its rim near 0.076 m,
# like the stoneware in `interior`.

material pub agedGlaze:
  # Cream glaze after years of washing: crazed, tea-stained at the rim, handled.
  stationary
  base:
    albedo = vec3(0.72, 0.67, 0.58)
    roughness = 0.26
    metal = 0.0
    coat = 0.82
    coatRoughness = 0.05
  paired:
    let warp = fbm2(x * 46 + 13.7, y * 46 - 9.2, z * 46 + 5.3)
    let throwing = sin(y * 1150 + warp * 5.5 + atan2(x, z)) * (0.55 + 0.45 * noise(x * 60 + 7.1, y * 60 + 3.4, z * 60 - 5.9))
    let pool = fbm2(x * 30 - 11.3, y * 30 + 17.5, z * 30 + 8.9) * 0.5 + 0.5
    relief = 0.00008 * throwing + 0.00028 * (pool - 0.5)
    let speckDist = voronoi2((x + z * 0.65) * 300 + 19.3, (y + z * 0.76) * 300 - 14.1, 7.0)
    let speckId = voronoi2Cell((x + z * 0.65) * 300 + 19.3, (y + z * 0.76) * 300 - 14.1, 7.0)
    let speckSize = 0.10 + 0.34 * fract(speckId * 37.3)
    let iron = smoothstep(0.83, 0.90, speckId) * (1.0 - smoothstep(speckSize * 0.45, speckSize, speckDist))
    let crazeEdge = plates((x + z * 0.65) * 250 + warp * 0.8, (y + z * 0.76) * 250 + warp * 0.8, 11.0)
    let crack = (1.0 - smoothstep(0.008, 0.032, crazeEdge)) * smoothstep(0.35, 0.75, fbm2(x * 55 + 23.1, y * 55 - 7.3, z * 55 + 15.9) * 0.5 + 0.5)
    let foot = 1.0 - smoothstep(0.003, 0.010, y + 0.0022 * warp)
    let rim = smoothstep(0.0705, 0.0760, y + 0.0016 * warp)
    let hands = fbm2(x * 85 - 29.4, y * 85 + 11.8, z * 85 - 19.2) * 0.5 + 0.5
    let stainT = max(rim * 0.55, 0.13 * smoothstep(0.55, 0.85, hands))
    red = mix(0.62, 0.80, pool)
    green = mix(0.555, 0.755, pool)
    blue = mix(0.455, 0.665, pool)
    red = mix(red, 0.50, stainT)
    green = mix(green, 0.375, stainT)
    blue = mix(blue, 0.245, stainT)
    red = mix(red, 0.38, foot * 0.85)
    green = mix(green, 0.265, foot * 0.85)
    blue = mix(blue, 0.17, foot * 0.85)
    red = mix(red, 0.34, crack * 0.36)
    green = mix(green, 0.25, crack * 0.36)
    blue = mix(blue, 0.17, crack * 0.36)
    red = mix(red, 0.085, iron * 0.85)
    green = mix(green, 0.052, iron * 0.85)
    blue = mix(blue, 0.030, iron * 0.85)
    roughness = clamp(mix(0.24 + 0.12 * hands, 0.86, foot), 0.02, 1.0)
    coat = clamp(mix(0.84, 0.03, foot), 0.0, 1.0)
    coatRoughness = clamp(0.030 + 0.19 * smoothstep(0.42, 0.80, hands), 0.02, 1.0)

material pub inkGlaze:
  # Deep blue that breaks brown where the glaze runs thin.
  stationary
  base:
    albedo = vec3(0.035, 0.055, 0.115)
    roughness = 0.22
    metal = 0.0
    coat = 0.88
    coatRoughness = 0.05
  paired:
    let warp = fbm2(x * 44 + 31.2, y * 44 - 16.4, z * 44 + 9.8)
    let throwing = sin(y * 1080 + warp * 5.0 + atan2(x, z))
    let run = fbm2(x * 52 - 14.7, y * 15 + 22.3, z * 52 - 8.1) * 0.5 + 0.5
    relief = 0.00011 * throwing + 0.00022 * (run - 0.5)
    let hands = fbm2(x * 80 + 18.6, y * 80 - 27.3, z * 80 + 12.5) * 0.5 + 0.5
    let fleckDist = voronoi2((x + z * 0.65) * 410 - 9.1, (y + z * 0.76) * 410 + 13.7, 13.0)
    let fleckId = voronoi2Cell((x + z * 0.65) * 410 - 9.1, (y + z * 0.76) * 410 + 13.7, 13.0)
    let bright = smoothstep(0.80, 0.90, fleckId) * (1.0 - smoothstep(0.10, 0.38, fleckDist))
    let thin = max(smoothstep(0.0695, 0.0755, y + 0.0035 * warp), 1.0 - smoothstep(0.004, 0.013, y + 0.004 * warp))
    let baseT = run * 0.8 + 0.12 * throwing
    red = mix(0.016, 0.060, baseT)
    green = mix(0.028, 0.098, baseT)
    blue = mix(0.068, 0.185, baseT)
    red = mix(red, 0.20, bright * 0.45)
    green = mix(green, 0.27, bright * 0.45)
    blue = mix(blue, 0.36, bright * 0.45)
    red = mix(red, 0.20, thin * 0.80)
    green = mix(green, 0.115, thin * 0.80)
    blue = mix(blue, 0.06, thin * 0.80)
    roughness = clamp(0.18 + 0.14 * hands + 0.2 * thin, 0.02, 1.0)
    coatRoughness = clamp(0.03 + 0.17 * smoothstep(0.45, 0.80, hands), 0.02, 1.0)
