## Ordinary buildings that hold up behind a set, or a few metres from the lens.
##
## A box with dark rectangles on it reads as a video game. What sells a real
## building is depth and age: windows set back into the wall, rooms, curtains and
## blinds behind the glass, panes that each lean a little so reflections break up,
## and rain that has washed dirt down from every sill and coping for years.
##
##   art.addBuilding(root(), "mill", moveBy(0, 0, -14), wide = 16, tall = 9, kind = brickWorks)
##
## Yards get a ring of these by default, see `livedin.neighbours`. The front faces +z, toward a lens that looks along -z. Each building is four
## merged meshes and is kept after the first call, so a street costs little.
## For ornate classical fronts use `architecture`.
import std/math
import ./[api, forms, surface]

type
  BuildingKind* = enum
    brickWorks     ## Brick, wide steel windows, a roller shutter.
    renderedFlats  ## Painted render, casements, a street door.
    metalShed      ## Ribbed steel sheet, few windows, a tall shutter.
    terrace        ## Brick, sash windows, a tiled roof with a chimney.
  RoofShape* = enum
    flatRoof, gableRoof
  BuildingPlan* = object
    kind*: BuildingKind
    roof*: RoofShape
    wide*, deep*, tall*: float32  ## Metres. `tall` is to the top of the front wall.
    storey*: float32  ## Floor to floor.
    tone*: Vec3       ## Linear wall colour.
    bareRoof*: bool   ## No stairs, vents or chimney, for a low outline.
    lit*: float32     ## Part of the rooms with a lamp on, 0..1.
    seed*: uint32
  Building* = ref object
    plan*: BuildingPlan
    walls*, roof*, parts*, glass*: Mesh
  Opening = object
    x0, x1, y0, y1: float32
    kind: OpeningUse
  OpeningUse = enum window, door, shutter
  Face = object
    ## One wall. `at` is its lower middle, `right` runs along it, `out1` leaves it.
    at, right, out1: Vec3
    wide: float32

# Wall data per vertex: metres from a window's middle, metres below the sill
# above, metres below the top of the wall.
# param0 picks the pattern, param1 the kind, param2 half the sill's width.
dualSurface wallSurface:
  let along = x + z
  let a = along + param0
  let wide = noise(0.21 * a, 0.27 * y, param0) + 0.5 * noise(0.83 * a, 0.77 * y, param0 + 3.0)
  let mottle = noise(3.3 * a, 2.9 * y, param0) + 0.5 * noise(9.7 * a, 8.9 * y, param0 + 5.0)
  let near = 1.0 - ease(0.004, 0.02, pixelSpan)
  let grit = near * (noise(61.0 * a, 61.0 * y, 61.0 * (x - z)) + 0.6 * noise(147.0 * a, 147.0 * y, 147.0 * (x - z)))
  let brick = ease(0.5, 0.6, param1) * (1.0 - ease(1.4, 1.5, param1))
  let sheet = ease(1.5, 1.6, param1)
  let render = 1.0 - brick - sheet
  let row = y / 0.075 + 0.02 * mottle
  let course = floor(row)
  let run = along / 0.225 + 0.5 * course
  let one = floor(run)
  let rim = min(0.075 * (0.5 - abs(row - course - 0.5)), 0.225 * (0.5 - abs(run - one - 0.5)))
  let fine = 1.0 - ease(0.010, 0.040, pixelSpan)
  let joint = brick * (fine * (1.0 - ease(0.0030, 0.0070 + 0.25 * pixelSpan, rim + 0.0012 * grit)) + 0.20 * (1.0 - fine))
  let fire = brick * fine * noise(2.4 * course + param0, 3.7 * one, 4.0)
  let burnt = brick * fine * ease(0.42, 0.55, noise(5.1 * one, 7.3 * course, param0))
  let rib = sin(31.4159 * along)
  let ribs = sheet * (1.0 - ease(0.02, 0.07, pixelSpan)) * rib
  let lap = sheet * (1.0 - ease(0.008, 0.03 + pixelSpan, abs(along / 1.0 - floor(along / 1.0) - 0.5)))
  let patchA = floor(along / 2.9 + 0.23 * param0)
  let patchB = floor(y / 1.7 + 0.31 * param0)
  let mended = render * ease(0.40, 0.42, noise(3.1 * patchA, 5.3 * patchB, param0))
  let crackLine = 0.21 * a + 0.16 * y + 0.26 * noise(0.8 * a, 0.9 * y, param0 + 8.0) + 0.05 * noise(5.0 * a, 5.0 * y, param0)
  let crack = render * near * (1.0 - ease(0.0008, 0.003 + 0.4 * pixelSpan, abs(crackLine - floor(crackLine) - 0.5))) * ease(-0.1, 0.25, wide)
  let run1 = noise(7.0 * a, 0.33 * y, param0) + 0.7 * noise(23.0 * a, 0.5 * y, param0 + 2.0)
  let off = abs(varyingX)
  let corner = ease(param2 - 0.30, param2 - 0.04, off)
  let under = (1.0 - ease(param2 - 0.02, param2 + 0.10, off + 0.05 * run1)) * exp(-0.85 * max(0.0, varyingY)) * (0.35 + 0.65 * corner) * ease(-0.55, 0.65, run1)
  let above = exp(-0.62 * max(0.0, varyingZ)) * ease(-0.50, 0.75, run1 + 0.3 * wide)
  let splash = exp(-2.1 * max(0.0, y)) * (0.75 + 0.5 * mottle)
  let algae = exp(-1.1 * max(0.0, y)) * ease(0.05, 0.75, wide + 0.4 * mottle)
  let salt = brick * ease(0.40, 0.95, wide + 0.5 * mottle) * 0.20
  let rust = sheet * ease(0.38, 0.75, 0.6 * mottle + 0.7 * run1) * (0.25 + 0.75 * max(above, splash))
  let dirt = clamp(0.62 * under + 0.60 * above + 0.50 * splash + 0.13 * wide, 0.0, 0.85)
  let shade = (1.0 + 0.10 * wide + 0.07 * mottle + 0.07 * grit + 0.34 * fire - 0.42 * burnt + 0.17 * ribs - 0.30 * lap + 0.12 * mended) * (1.0 - 0.62 * crack)
  let clean = 1.0 - dirt
  let moss = 0.42 * algae * (1.0 - sheet)
  let r1 = (red * shade * (1.0 - joint) + 0.150 * joint) * clean + 0.028 * dirt + 0.05 * salt
  let g1 = (green * shade * (1.0 - joint) + 0.140 * joint) * clean + 0.025 * dirt + 0.05 * salt
  let b1 = (blue * shade * (1.0 - joint) + 0.122 * joint) * clean + 0.020 * dirt + 0.05 * salt
  red = max(0.003, (r1 * (1.0 - rust) + 0.115 * rust) * (1.0 - moss) + 0.030 * moss)
  green = max(0.003, (g1 * (1.0 - rust) + 0.046 * rust) * (1.0 - moss) + 0.036 * moss)
  blue = max(0.003, (b1 * (1.0 - rust) + 0.020 * rust) * (1.0 - moss) + 0.016 * moss)
  roughness = clamp(roughness + 0.10 * dirt + 0.30 * rust + 0.04 * grit, 0.2, 1.0)

# Everything small: frames, sills, pipes, doors, curtains and the rooms behind
# the glass. The colour is in the vertices, plus 2 on red in a room with a lamp.
dualSurface partSurface:
  let lamp = ease(1.4, 1.6, varyingX)
  let near = 1.0 - ease(0.002, 0.012, pixelSpan)
  let a = x + 0.31 * z + param0
  let b = z - 0.31 * x
  let broad = noise(1.9 * a, 1.6 * y, 1.9 * b) + 0.5 * noise(6.1 * a, 5.3 * y, 6.1 * b)
  let runs = noise(17.0 * a, 0.9 * y, 17.0 * b)
  let grain = near * noise(83.0 * a, 83.0 * y, 83.0 * b)
  let shade = (1.0 + 0.13 * broad + 0.05 * grain) * (1.0 - 0.24 * ease(-0.1, 0.8, runs + 0.4 * broad))
  let r = max(0.0, varyingX - 2.0 * lamp)
  let near1 = 0.30 + 0.75 * v * v + 0.15 * broad
  red = clamp(r * shade, 0.002, 0.9)
  green = clamp(varyingY * shade, 0.002, 0.9)
  blue = clamp(varyingZ * shade * 0.97, 0.002, 0.9)
  emitRed = lamp * r * near1 * 1.55
  emitGreen = lamp * varyingY * near1 * 0.98
  emitBlue = lamp * varyingZ * near1 * 0.50
  roughness = clamp(roughness + 0.08 * broad, 0.3, 1.0)

# A pane mirrors what its angle says it should and lets the rest through, with a
# thin film of dirt that gathers at the edges.
dualSurface paneSurface:
  let c = 1.0 - clamp(facing, 0.0, 1.0)
  let one = 0.043 + 0.957 * c * c * c * c * c
  let mirror = 2.0 * one / (1.0 + one)
  let edge = 1.0 - ease(0.02, 0.20, min(min(u, 1.0 - u), min(v, 1.0 - v)))
  let smear = 0.5 + 0.5 * noise(2.3 * (x + z) + param0, 1.9 * y, param0) + 0.35 * noise(11.0 * (x + z), 4.0 * y, param0)
  let film = clamp(0.015 + 0.045 * smear + 0.10 * edge * smear, 0.0, 0.3)
  let share = mirror / (mirror + film)
  red = 0.16 + 0.80 * share
  green = 0.155 + 0.815 * share
  blue = 0.135 + 0.835 * share
  metal = share
  opacity = clamp(mirror + film, 0.0, 1.0)

# param1 picks tiles (1) or felt (0), param2 is the tile's rise in metres.
dualSurface roofSurface:
  let broad = noise(0.4 * x + param0, 0.6 * y, 0.4 * z) + 0.5 * noise(1.9 * x, 2.1 * y, 1.9 * z + param0)
  let course = floor(y / param2 + 0.02)
  let across = x / 0.26 + 0.5 * course
  let one = floor(across)
  let fine = 1.0 - ease(0.03, 0.12, pixelSpan)
  let gap = param1 * fine * (1.0 - ease(0.010, 0.030, 0.26 * (0.5 - abs(across - one - 0.5))))
  let own = param1 * fine * noise(3.1 * one, 5.7 * course, param0)
  let moss = param1 * ease(0.20, 0.75, broad + 0.35 * noise(9.0 * x, 9.0 * y, 9.0 * z))
  let grit = (1.0 - ease(0.004, 0.02, pixelSpan)) * noise(77.0 * x, 77.0 * y, 77.0 * z)
  let shade = (1.0 + 0.30 * own + 0.16 * broad + 0.08 * grit) * (1.0 - 0.6 * gap)
  red = max(0.003, red * shade * (1.0 - 0.55 * moss) + 0.030 * moss)
  green = max(0.003, green * shade * (1.0 - 0.45 * moss) + 0.034 * moss)
  blue = max(0.003, blue * shade * (1.0 - 0.60 * moss) + 0.012 * moss)

func roofRise*(plan: BuildingPlan): float32 =
  ## How far the highest part stands above `tall`.
  if plan.roof == gableRoof: 0.31'f32 * plan.deep + (if plan.bareRoof: 0.12'f32 else: 1.8'f32)
  elif plan.bareRoof: 0.1'f32
  else: 2.1'f32

func lampsLit*(sunDir, zenith: Vec3; sun = vec3(9, 9, 9)): float32 =
  ## The share of rooms with a lamp on under a sky this dark, for `addBuilding` or `neighbours`.
  ## A weak blue `sun` is a moon.
  if sun[2] > 1.5'f32 * sun[0] and sun[1] < 6: return 0.45'f32
  let light = 0.2126'f32 * zenith[0] + 0.7152'f32 * zenith[1] + 0.0722'f32 * zenith[2]
  0.45'f32 * max(1 - smoothstep(0.03, 0.15, light), 1 - smoothstep(-0.04, 0.06, sunDir[1]))

func pick(seed: uint32; i, k: int): float32 =
  let x = sin(i.float32 * 12.9898'f32 + k.float32 * 78.233'f32 + float32(seed mod 997) * 3.7'f32) * 437.5'f32
  x - floor(x)

func planBuilding*(kind: BuildingKind; wide, deep, tall: float32; seed = 1'u32; lit = 0'f32): BuildingPlan =
  ## Sensible storeys, roof and colour for a building. Change any field after.
  for v in [wide, deep, tall]:
    if not (isFinite(v) and v >= 1.5'f32 and v <= 400):
      raise newException(ValueError, "A building needs a width, depth and height from 1.5 to 400 metres")
  if not (lit >= 0 and lit <= 1): raise newException(ValueError, "lit is a share from 0 to 1")
  const tones: array[BuildingKind, array[4, Vec3]] = [
    [vec3(0.150, 0.066, 0.043), vec3(0.120, 0.058, 0.044), vec3(0.185, 0.095, 0.058), vec3(0.200, 0.150, 0.095)],
    [vec3(0.40, 0.37, 0.31), vec3(0.33, 0.255, 0.165), vec3(0.27, 0.285, 0.275), vec3(0.37, 0.27, 0.21)],
    [vec3(0.125, 0.150, 0.158), vec3(0.20, 0.205, 0.195), vec3(0.070, 0.105, 0.085), vec3(0.17, 0.145, 0.11)],
    [vec3(0.165, 0.072, 0.047), vec3(0.135, 0.068, 0.050), vec3(0.205, 0.120, 0.075), vec3(0.19, 0.082, 0.050)]]
  const storeys: array[BuildingKind, float32] = [3.8'f32, 3.0, 4.6, 2.9]
  let tone = tones[kind][int(pick(seed, 1, 1) * 3.99'f32)]
  BuildingPlan(kind: kind, roof: (if kind == terrace: gableRoof else: flatRoof), wide: wide, deep: deep, tall: tall,
    storey: storeys[kind], tone: tone * (0.66'f32 + 0.26'f32 * pick(seed, 2, 1)), lit: lit, seed: seed)

func on(f: Face; along, y, off: float32): Vec3 = f.at + f.right * along + f.out1 * off + vec3(0, y, 0)

proc quad(m: Mesh; a, b, c, d: Vec3; va, vb, vc, vd: Vec3) =
  ## Counterclockwise from the lower left, as seen.
  let n = cross(b - a, c - a)
  if dot(n, n) < 1e-14'f32: return
  let first = m.vertices.len.int32
  let side = Normal[Local](unit(n))
  for p in [a, b, c, d]:
    m.vertices.add localPoint(p[0], p[1], p[2])
    m.normals.add side
  m.uv.add [[0'f32, 0'f32], [1'f32, 0'f32], [1'f32, 1'f32], [0'f32, 1'f32]]
  m.varying.add [va, vb, vc, vd]
  m.triangles.add [[first, first + 1, first + 2], [first, first + 2, first + 3]]

proc quad(m: Mesh; a, b, c, d, value: Vec3) = m.quad(a, b, c, d, value, value, value, value)

proc bar(m: Mesh; f: Face; x0, x1, y0, y1, d0, d1: float32; tint: Vec3) =
  ## A box on a wall, from `d0` to `d1` metres out. The side on the wall is left out.
  if x1 - x0 < 1e-3'f32 or y1 - y0 < 1e-3'f32 or d1 - d0 < 1e-3'f32: return
  m.quad(f.on(x0, y0, d1), f.on(x1, y0, d1), f.on(x1, y1, d1), f.on(x0, y1, d1), tint)
  m.quad(f.on(x0, y0, d0), f.on(x0, y0, d1), f.on(x0, y1, d1), f.on(x0, y1, d0), tint)
  m.quad(f.on(x1, y0, d1), f.on(x1, y0, d0), f.on(x1, y1, d0), f.on(x1, y1, d1), tint)
  m.quad(f.on(x0, y1, d1), f.on(x1, y1, d1), f.on(x1, y1, d0), f.on(x0, y1, d0), tint)
  m.quad(f.on(x0, y0, d0), f.on(x1, y0, d0), f.on(x1, y0, d1), f.on(x0, y0, d1), tint)

proc tube(m: Mesh; a, b: Vec3; r0, r1: float32; tint: Vec3; sides = 7) =
  ## A round bar from `a` to `b` without end caps.
  let along = unit(b - a)
  let s = unit(cross(along, if abs(along[1]) > 0.9'f32: vec3(1, 0, 0) else: vec3(0, 1, 0)))
  let t = cross(along, s)
  let first = m.vertices.len.int32
  for i in 0..sides:
    let g = Turn * i.float32 / sides.float32
    let n = s * cos(g) + t * sin(g)
    for (p, r, v) in [(a, r0, 0'f32), (b, r1, 1'f32)]:
      let q = p + n * r
      m.vertices.add localPoint(q[0], q[1], q[2])
      m.normals.add Normal[Local](n)
      m.uv.add [i.float32 / sides.float32, v]
      m.varying.add tint
  for i in 0..<sides:
    let k = first + int32(2 * i)
    m.triangles.add [[k, k + 1, k + 3], [k, k + 3, k + 2]]

const nowhere = 99'f32

proc wallFace(b: Building; f: Face; storeys: int; bays: int; openings: seq[Opening]) =
  ## The wall in cells, with a hole for each opening and dirt distances in the vertices.
  let plan = b.plan
  let pitch = f.wide / bays.float32
  func at(o: seq[Opening]; s, k: int): Opening =
    if s < storeys: o[s * bays + k] else: Opening()
  for s in 0..<storeys:
    let y0 = s.float32 * plan.storey
    let y1 = if s == storeys - 1: plan.tall else: y0 + plan.storey
    for k in 0..<bays:
      let x0 = k.float32 * pitch - f.wide * 0.5'f32
      let x1 = x0 + pitch
      let mid = (x0 + x1) * 0.5'f32
      let o = openings.at(s, k)
      let over = openings.at(s + 1, k)
      let has = o.x1 > o.x0
      let sillAbove = if over.x1 > over.x0 and over.kind == window: over.y0 else: nowhere * 2
      proc piece(xa, xb, ya, yb, sill: float32) =
        if xb - xa < 1e-4'f32 or yb - ya < 1e-4'f32: return
        func seen(x, y: float32): Vec3 = vec3(x - mid, min(nowhere, sill - y), plan.tall - y)
        b.walls.quad(f.on(xa, ya, 0), f.on(xb, ya, 0), f.on(xb, yb, 0), f.on(xa, yb, 0),
          seen(xa, ya), seen(xb, ya), seen(xb, yb), seen(xa, yb))
      if not has:
        piece(x0, x1, y0, y1, sillAbove)
        continue
      let below = if o.kind == window: o.y0 else: sillAbove
      piece(x0, x1, y0, o.y0, below)
      piece(x0, o.x0, o.y0, o.y1, sillAbove)
      piece(o.x1, x1, o.y0, o.y1, sillAbove)
      piece(x0, x1, o.y1, y1, sillAbove)

const setBack = 0.17'f32  ## How far a window stands inside the wall.

proc dressOpening(b: Building; f: Face; o: Opening; index: int; base, room: float32; pitch: float32) =
  ## Reveals, a frame, panes, and the room behind them. `base` is the floor's height.
  let plan = b.plan
  let parts = b.parts
  func own(k: int): float32 = pick(plan.seed, index, k)
  func style(k: int): float32 = pick(plan.seed, 3, k)
  let deep0 = -setBack
  let still = vec3(9, nowhere, nowhere)
  let (x0, x1, y0, y1) = (o.x0, o.x1, o.y0, o.y1)
  # The wall's thickness, seen from outside.
  b.walls.quad(f.on(x0, y0, 0), f.on(x0, y0, deep0), f.on(x0, y1, deep0), f.on(x0, y1, 0), still)
  b.walls.quad(f.on(x1, y0, deep0), f.on(x1, y0, 0), f.on(x1, y1, 0), f.on(x1, y1, deep0), still)
  b.walls.quad(f.on(x0, y1, deep0), f.on(x1, y1, deep0), f.on(x1, y1, 0), f.on(x0, y1, 0), still)
  b.walls.quad(f.on(x0, y0, 0), f.on(x1, y0, 0), f.on(x1, y0, deep0), f.on(x0, y0, deep0), still)
  const paints = [vec3(0.42, 0.40, 0.35), vec3(0.045, 0.060, 0.052), vec3(0.20, 0.205, 0.20), vec3(0.10, 0.052, 0.030), vec3(0.055, 0.075, 0.10)]
  let paint = paints[int(style(4) * 4.99'f32)]
  let stone = if plan.kind == metalShed: plan.tone * 0.7'f32 else: vec3(0.215, 0.205, 0.185) * (0.75'f32 + 0.5'f32 * style(5))
  if o.kind == shutter:
    let tint = [vec3(0.13, 0.145, 0.15), vec3(0.055, 0.085, 0.12), vec3(0.16, 0.085, 0.045)][int(own(1) * 2.99'f32)]
    let up = if own(2) > 0.78'f32: 0.35'f32 + 0.6'f32 * own(3) else: 0'f32
    var y = y0 + up * 0.5'f32 * (y1 - y0)
    if up > 0:  # Left part open on a dark workshop.
      parts.quad(f.on(x0, y0, -3), f.on(x1, y0, -3), f.on(x1, y1, -3), f.on(x0, y1, -3), vec3(0.06, 0.055, 0.05))
      parts.quad(f.on(x0, y0, 0), f.on(x1, y0, 0), f.on(x1, y0, -3), f.on(x0, y0, -3), vec3(0.11, 0.105, 0.095))
      parts.quad(f.on(x0, y0, deep0), f.on(x0, y0, -3), f.on(x0, y1, -3), f.on(x0, y1, deep0), vec3(0.10, 0.095, 0.085))
      parts.quad(f.on(x1, y0, -3), f.on(x1, y0, deep0), f.on(x1, y1, deep0), f.on(x1, y1, -3), vec3(0.10, 0.095, 0.085))
      parts.quad(f.on(x0, y1, deep0), f.on(x1, y1, deep0), f.on(x1, y1, -3), f.on(x0, y1, -3), vec3(0.08, 0.08, 0.075))
      parts.bar(f, x0 + 0.3'f32, x0 + 1.2'f32, y0, y0 + 0.8'f32 + 0.6'f32 * own(5), -2.6, -1.8, vec3(0.20, 0.13, 0.07))
    while y < y1 - 0.02'f32:  # Curved laths catch light along their upper edge.
      let top = min(y1, y + 0.105'f32)
      let mid = y + 0.55'f32 * (top - y)
      parts.quad(f.on(x0, y, deep0), f.on(x1, y, deep0), f.on(x1, mid, deep0 + 0.022'f32), f.on(x0, mid, deep0 + 0.022'f32), tint)
      parts.quad(f.on(x0, mid, deep0 + 0.022'f32), f.on(x1, mid, deep0 + 0.022'f32), f.on(x1, top, deep0), f.on(x0, top, deep0), tint)
      y += 0.105'f32
    parts.bar(f, x0 - 0.12'f32, x0 + 0.03'f32, y0, y1 + 0.1'f32, deep0, 0.05, tint * 0.8'f32)
    parts.bar(f, x1 - 0.03'f32, x1 + 0.12'f32, y0, y1 + 0.1'f32, deep0, 0.05, tint * 0.8'f32)
    parts.bar(f, x0 - 0.12'f32, x1 + 0.12'f32, y1, y1 + 0.42'f32, 0, 0.30, tint * 0.9'f32)
    return
  if o.kind == door:
    let tint = [vec3(0.035, 0.065, 0.055), vec3(0.13, 0.022, 0.018), vec3(0.03, 0.045, 0.085), vec3(0.12, 0.066, 0.035)][int(own(1) * 3.99'f32)]
    parts.bar(f, x0, x1, y0, y1, deep0 - 0.05'f32, deep0, tint)
    for (a, c) in [(0.10'f32, 0.44'f32), (0.52'f32, 0.86'f32)]:
      for side in 0..1:
        let l = x0 + (0.12'f32 + 0.42'f32 * side.float32) * (x1 - x0)
        parts.bar(f, l, l + 0.34'f32 * (x1 - x0), y0 + a * (y1 - y0), y0 + c * (y1 - y0), deep0, deep0 + 0.014'f32, tint * 1.15'f32)
    parts.bar(f, x1 - 0.16'f32, x1 - 0.12'f32, y0 + 1.0'f32, y0 + 1.16'f32, deep0, deep0 + 0.06'f32, vec3(0.28, 0.23, 0.13))
    parts.bar(f, x0 - 0.10'f32, x1 + 0.10'f32, 0, 0.16, 0, 0.34, stone * 0.8'f32)
    if own(4) > 0.4'f32: parts.bar(f, x0 - 0.22'f32, x1 + 0.22'f32, y1 + 0.16'f32, y1 + 0.25'f32, 0, 0.62, paint * 0.8'f32)
    return
  # Sill, head and frame.
  let ledge = 0.12'f32
  parts.bar(f, x0 - ledge, x1 + ledge, y0 - 0.075'f32, y0, deep0, 0.085, stone)
  if plan.kind != metalShed:
    let arch = if plan.kind == renderedFlats: 0.10'f32 else: 0.20'f32
    if plan.kind != renderedFlats or style(6) > 0.5'f32:
      parts.bar(f, x0 - ledge, x1 + ledge, y1, y1 + arch, 0, 0.022, stone * 0.95'f32)
  let steel = plan.kind in {brickWorks, metalShed}
  let edge = if steel: 0.035'f32 else: 0.062'f32
  let (g0, g1) = (deep0 - 0.045'f32, deep0)
  parts.bar(f, x0, x0 + edge, y0, y1, g0, g1, paint)
  parts.bar(f, x1 - edge, x1, y0, y1, g0, g1, paint)
  parts.bar(f, x0 + edge, x1 - edge, y0, y0 + edge, g0, g1, paint)
  parts.bar(f, x0 + edge, x1 - edge, y1 - edge, y1, g0, g1, paint)
  let across = if steel: max(2, int((x1 - x0) / 0.55'f32)) elif plan.kind == terrace: 1 + int(style(7) * 1.99'f32) else: 2
  let rows = if steel: max(2, int((y1 - y0) / 0.62'f32)) elif plan.kind == terrace: 2 else: 1
  let rail = if steel: 0.013'f32 else: 0.024'f32
  for i in 1..<across:
    let x = x0 + (x1 - x0) * i.float32 / across.float32
    parts.bar(f, x - rail, x + rail, y0 + edge, y1 - edge, g0, g1 - 0.006'f32, paint)
  for j in 1..<rows:
    let y = y0 + (y1 - y0) * j.float32 / rows.float32
    parts.bar(f, x0 + edge, x1 - edge, y - rail, y + rail, g0, g1 - 0.004'f32, paint)
  for i in 0..<across:
    for j in 0..<rows:
      let k = 40 + i * 7 + j
      let (a0, a1) = (x0 + (x1 - x0) * i.float32 / across.float32, x0 + (x1 - x0) * (i + 1).float32 / across.float32)
      let (c0, c1) = (y0 + (y1 - y0) * j.float32 / rows.float32, y0 + (y1 - y0) * (j + 1).float32 / rows.float32)
      let gone = steel and own(k + 200) > 0.955'f32  # Boarded with ply, or painted out.
      if gone:
        parts.quad(f.on(a0, c0, g1 - 0.02'f32), f.on(a1, c0, g1 - 0.02'f32), f.on(a1, c1, g1 - 0.02'f32), f.on(a0, c1, g1 - 0.02'f32),
          vec3(0.135, 0.105, 0.072))
        continue
      # No two panes sit quite flat, so a row of them never mirrors one straight sky.
      let lean = (own(k) - 0.5'f32) * 0.014'f32 * (a1 - a0)
      let tip = (own(k + 90) - 0.5'f32) * 0.014'f32 * (c1 - c0)
      let g = deep0 - 0.024'f32
      b.glass.quad(f.on(a0, c0, g - lean - tip), f.on(a1, c0, g + lean - tip), f.on(a1, c1, g + lean + tip), f.on(a0, c1, g - lean + tip), still)
  # The room.
  let lamp = if own(10) < plan.lit: vec3(2, 0, 0) else: vec3(0, 0, 0)
  const papers = [vec3(0.50, 0.46, 0.38), vec3(0.36, 0.40, 0.36), vec3(0.44, 0.33, 0.25), vec3(0.33, 0.37, 0.43), vec3(0.52, 0.50, 0.46)]
  let paper = papers[int(own(11) * 4.99'f32)]
  let half = min(pitch * 0.5'f32 - 0.06'f32, 2.4'f32)
  let mid = (x0 + x1) * 0.5'f32
  let (r0, r1) = (mid - half, mid + half)
  let floor1 = if plan.kind == metalShed: 0'f32 else: base + 0.02'f32
  let top = max(y1 + 0.12'f32, min(base + plan.storey - 0.25'f32, plan.tall - 0.3'f32))
  let front = deep0 - 0.06'f32
  let back = -room
  parts.quad(f.on(r0, floor1, back), f.on(r1, floor1, back), f.on(r1, top, back), f.on(r0, top, back), paper + lamp)
  parts.quad(f.on(r0, floor1, front), f.on(r0, floor1, back), f.on(r0, top, back), f.on(r0, top, front), paper * 0.92'f32 + lamp)
  parts.quad(f.on(r1, floor1, back), f.on(r1, floor1, front), f.on(r1, top, front), f.on(r1, top, back), paper * 0.92'f32 + lamp)
  parts.quad(f.on(r0, top, back), f.on(r1, top, back), f.on(r1, top, front), f.on(r0, top, front), vec3(0.58, 0.56, 0.52) + lamp)
  parts.quad(f.on(r0, floor1, front), f.on(r1, floor1, front), f.on(r1, floor1, back), f.on(r0, floor1, back), vec3(0.16, 0.095, 0.05))
  # The inside of the front wall, so light does not leak between rooms.
  parts.quad(f.on(r0, floor1, front), f.on(x0, floor1, front), f.on(x0, top, front), f.on(r0, top, front), paper)
  parts.quad(f.on(x1, floor1, front), f.on(r1, floor1, front), f.on(r1, top, front), f.on(x1, top, front), paper)
  parts.quad(f.on(x0, floor1, front), f.on(x1, floor1, front), f.on(x1, y0, front), f.on(x0, y0, front), paper)
  # Things in it.
  if own(12) > 0.35'f32:  # A wardrobe, shelves or lockers.
    let w = 0.8'f32 + 0.7'f32 * own(13)
    let l = r0 + 0.1'f32 + own(14) * max(0'f32, 2 * half - w - 0.2'f32)
    parts.bar(f, l, l + w, floor1, floor1 + 1.5'f32 + 0.6'f32 * own(15), back, back + 0.5'f32,
      [vec3(0.13, 0.07, 0.035), vec3(0.22, 0.225, 0.21), vec3(0.30, 0.25, 0.18)][int(own(16) * 2.99'f32)])
  if own(17) > 0.4'f32:  # A picture or a notice board.
    let x = mid + (own(18) - 0.5'f32) * half
    parts.bar(f, x - 0.32'f32, x + 0.32'f32, floor1 + 1.45'f32, floor1 + 1.95'f32, back, back + 0.03'f32,
      vec3(0.12 + 0.25 * own(19), 0.12 + 0.18 * own(20), 0.10 + 0.15 * own(21)))
  let shade = f.on(mid + 0.3'f32 * half * (own(22) - 0.5'f32), top - 0.62'f32, -room * 0.55'f32)
  parts.tube(shade + vec3(0, 0.22, 0), shade + vec3(0, 0.62, 0), 0.008, 0.008, vec3(0.04, 0.04, 0.04), 4)
  parts.tube(shade, shade + vec3(0, 0.22, 0), 0.20, 0.07, vec3(0.62, 0.56, 0.42) + lamp, 9)
  if own(23) > 0.55'f32:  # Pots, bottles and boxes on the inner sill.
    for i in 0..2:
      let x = x0 + 0.2'f32 + own(24 + i) * max(0.05'f32, x1 - x0 - 0.4'f32)
      let tint = vec3(0.10 + 0.3 * own(27 + i), 0.09 + 0.16 * own(30 + i), 0.05 + 0.12 * own(33 + i))
      let foot = f.on(x, y0 - 0.02'f32, front - 0.09'f32)
      parts.tube(foot, foot + vec3(0, 0.12'f32 + 0.16'f32 * own(36 + i), 0), 0.055, 0.045'f32 + 0.03'f32 * own(37 + i), tint, 8)
  # Curtains and blinds, just behind the glass.
  const cloths = [vec3(0.56, 0.53, 0.46), vec3(0.42, 0.33, 0.22), vec3(0.19, 0.24, 0.22), vec3(0.36, 0.13, 0.10), vec3(0.46, 0.47, 0.48)]
  var cloth = cloths[int(own(38) * 4.99'f32)]
  if lamp[0] > 0: cloth = cloth * 0.45'f32 + lamp
  let hang = front - 0.05'f32
  let kind = if steel: own(39) * 0.62'f32 else: own(39)
  proc pleats(from1, to1, low: float32) =
    let n = max(3, int((to1 - from1) / 0.055'f32))
    for i in 0..<n:
      let (a, c) = (from1 + (to1 - from1) * i.float32 / n.float32, from1 + (to1 - from1) * (i + 1).float32 / n.float32)
      let (da, dc) = (if i mod 2 == 0: (hang, hang - 0.05'f32) else: (hang - 0.05'f32, hang))
      parts.quad(f.on(a, low, da), f.on(c, low, dc), f.on(c, y1 + 0.05'f32, dc), f.on(a, y1 + 0.05'f32, da), cloth)
  if kind < 0.36'f32: discard  # Bare.
  elif kind < 0.54'f32:        # A roller blind, stopped anywhere.
    let low = y1 - (y1 - y0) * (0.18'f32 + 0.75'f32 * own(41))
    parts.quad(f.on(x0 + 0.02'f32, low, hang), f.on(x1 - 0.02'f32, low, hang), f.on(x1 - 0.02'f32, y1, hang), f.on(x0 + 0.02'f32, y1, hang), cloth)
    parts.bar(f, x0 + 0.02'f32, x1 - 0.02'f32, low - 0.025'f32, low, hang - 0.01'f32, hang + 0.012'f32, cloth)
  elif kind < 0.62'f32:        # Slatted.
    let low = y1 - (y1 - y0) * (0.4'f32 + 0.6'f32 * own(41))
    var y = y1
    while y > low:
      parts.quad(f.on(x0 + 0.03'f32, y - 0.022'f32, hang), f.on(x1 - 0.03'f32, y - 0.022'f32, hang),
        f.on(x1 - 0.03'f32, y, hang - 0.035'f32), f.on(x0 + 0.03'f32, y, hang - 0.035'f32), cloth)
      y -= 0.042'f32
  elif kind < 0.92'f32:        # Drawn back, never quite evenly.
    let w = x1 - x0
    pleats(x0 - 0.04'f32, x0 + w * (0.10'f32 + 0.24'f32 * own(42)), y0 - 0.1'f32)
    pleats(x1 - w * (0.10'f32 + 0.24'f32 * own(43)), x1 + 0.04'f32, y0 - 0.1'f32)
  else: pleats(x0 - 0.04'f32, x1 + 0.04'f32, y0 - 0.1'f32)

proc raiseBuilding*(plan: BuildingPlan): Building =
  ## Build the meshes. The foot is at y = 0, the middle at x = z = 0, the front faces +z.
  discard planBuilding(plan.kind, plan.wide, plan.deep, plan.tall, plan.seed, plan.lit)  # Same limits.
  if not (plan.storey >= 2.4'f32 and isFinite(plan.storey) and isFinite(plan.tone)):
    raise newException(ValueError, "A storey is at least 2.4 metres")
  result = Building(plan: plan, walls: Mesh(), roof: Mesh(), parts: Mesh(), glass: Mesh())
  let b = result
  func own(i, k: int): float32 = pick(plan.seed, i, k)
  let (w, d) = (plan.wide * 0.5'f32, plan.deep * 0.5'f32)
  let faces = [
    Face(at: vec3(0, 0, d), right: vec3(1, 0, 0), out1: vec3(0, 0, 1), wide: plan.wide),
    Face(at: vec3(w, 0, 0), right: vec3(0, 0, -1), out1: vec3(1, 0, 0), wide: plan.deep),
    Face(at: vec3(-w, 0, 0), right: vec3(0, 0, 1), out1: vec3(-1, 0, 0), wide: plan.deep),
    Face(at: vec3(0, 0, -d), right: vec3(-1, 0, 0), out1: vec3(0, 0, -1), wide: plan.wide)]
  let storeys = max(1, int((plan.tall + 0.3'f32) / plan.storey))
  const spans: array[BuildingKind, float32] = [3.3'f32, 2.8, 4.4, 2.5]
  const wides: array[BuildingKind, float32] = [2.1'f32, 1.25, 2.6, 0.98]
  const sills: array[BuildingKind, float32] = [1.05'f32, 0.92, 2.5, 0.85]
  const highs: array[BuildingKind, float32] = [2.05'f32, 1.42, 0.95, 1.55]
  const deepest = 3.1'f32
  let room = min(deepest, plan.deep * 0.45'f32)
  for side, f in faces:
    let bays = max(1, int(f.wide / spans[plan.kind] * (0.9'f32 + 0.2'f32 * own(5, 3))))
    let pitch = f.wide / bays.float32
    var holes = newSeq[Opening](storeys * bays)
    let entry = int(own(6, side) * bays.float32) mod bays
    for s in 0..<storeys:
      let base = s.float32 * plan.storey
      let head = min(plan.storey, plan.tall - base)
      for k in 0..<bays:
        let mid = (k.float32 + 0.5'f32) * pitch - f.wide * 0.5'f32
        let index = 1000 * side + 40 * s + k + 7
        if side in [1, 2] and (abs(mid) + min(pitch * 0.5'f32, 2.4'f32) > d - room - 0.1'f32 or own(index, 50) > 0.62'f32): continue
        if side == 3 and plan.deep < 2 * room + 0.2'f32: continue
        if plan.tall < 3: continue  # A store or a yard wall.
        if own(index, 51) > 0.94'f32: continue  # Never put in, or bricked up.
        if side == 0 and s == 0 and k == entry:
          let big = plan.kind in {brickWorks, metalShed}
          let half = if big: min(pitch * 0.42'f32, 1.7'f32) else: 0.48'f32
          let high = min(plan.tall - 0.6'f32, if plan.kind == metalShed: 3.9'f32 elif big: 2.9'f32 else: 2.15'f32)
          holes[k] = Opening(x0: mid - half, x1: mid + half, y0: (if big: 0'f32 else: 0.16'f32), y1: high, kind: (if big: shutter else: door))
          continue
        let half = min(wides[plan.kind], pitch - 0.7'f32) * 0.5'f32
        let y0 = base + min(sills[plan.kind], head * 0.4'f32)
        let y1 = min(y0 + highs[plan.kind], base + head - 0.45'f32)
        if half < 0.25'f32 or y1 - y0 < 0.5'f32: continue
        holes[s * bays + k] = Opening(x0: mid - half, x1: mid + half, y0: y0, y1: y1, kind: window)
    b.wallFace(f, storeys, bays, holes)
    for i, o in holes:
      if o.x1 > o.x0:
        b.dressOpening(f, o, 1000 * side + 40 * (i div bays) + i mod bays + 7, (i div bays).float32 * plan.storey, room, pitch)
    # A plinth between the doors.
    var x = -f.wide * 0.5'f32 - (if side in [0, 3]: 0.05'f32 else: 0'f32)
    let stone = vec3(0.12, 0.115, 0.105)
    for k in 0..<bays:
      let o = holes[k]
      if o.x1 > o.x0 and o.kind != window:
        b.parts.bar(f, x, o.x0 - 0.12'f32, 0, 0.42, 0, 0.05, stone)
        x = o.x1 + 0.12'f32
    b.parts.bar(f, x, f.wide * 0.5'f32 + (if side in [0, 3]: 0.05'f32 else: 0'f32), 0, 0.42, 0, 0.05, stone)
    # Rainwater pipes, a wall lamp and what the trades have bolted on since.
    let grey = [vec3(0.05, 0.052, 0.052), vec3(0.17, 0.17, 0.16), vec3(0.06, 0.075, 0.06)][int(own(7, 1) * 2.99'f32)]
    if side in [0, 3]:
      let x = (if own(8, side) > 0.5'f32: 1'f32 else: -1'f32) * (f.wide * 0.5'f32 - 0.28'f32)
      b.parts.tube(f.on(x, 0.12, 0.09), f.on(x, plan.tall - 0.35'f32, 0.09), 0.05, 0.05, grey, 9)
      b.parts.bar(f, x - 0.13'f32, x + 0.13'f32, plan.tall - 0.42'f32, plan.tall - 0.16'f32, 0, 0.22, grey)
      var y = 0.9'f32
      while y < plan.tall - 0.6'f32:
        b.parts.bar(f, x - 0.085'f32, x + 0.085'f32, y, y + 0.05'f32, 0, 0.15, grey)
        y += 1.8'f32
    if own(9, side) > 0.35'f32 and bays > 1 and plan.tall >= 3:
      let gap = 1 + int(own(10, side) * (bays - 1).float32) mod (bays - 1)
      let x = gap.float32 * pitch - f.wide * 0.5'f32
      let y = min(plan.tall - 1.2'f32, 2.75'f32)
      if own(11, side) > 0.5'f32:  # An outdoor unit on brackets.
        b.parts.bar(f, x - 0.40'f32, x + 0.40'f32, y - 0.3'f32, y + 0.26'f32, 0.10, 0.40, vec3(0.40, 0.39, 0.35))
        b.parts.tube(f.on(x - 0.10'f32, y, 0.415), f.on(x - 0.10'f32, y, 0.402), 0.21, 0.01, vec3(0.035, 0.035, 0.035), 18)
        b.parts.bar(f, x - 0.32'f32, x - 0.28'f32, y - 0.36'f32, y - 0.30'f32, 0, 0.40, grey)
        b.parts.bar(f, x + 0.28'f32, x + 0.32'f32, y - 0.36'f32, y - 0.30'f32, 0, 0.40, grey)
        b.parts.tube(f.on(x + 0.3'f32, y - 0.3'f32, 0.05), f.on(x + 0.3'f32, 0.4, 0.05), 0.018, 0.018, vec3(0.33, 0.32, 0.29), 6)
      else:  # A meter box and its conduit.
        b.parts.bar(f, x - 0.18'f32, x + 0.18'f32, 1.05, 1.60, 0, 0.16, vec3(0.19, 0.20, 0.19))
        b.parts.tube(f.on(x, 1.6, 0.03), f.on(x, plan.tall - 0.5'f32, 0.03), 0.016, 0.016, vec3(0.09, 0.09, 0.09), 6)
  # The roof.
  let trim = if plan.kind == metalShed: plan.tone * 0.6'f32 else: vec3(0.20, 0.19, 0.17)
  if plan.roof == flatRoof:
    let low = plan.tall - 0.42'f32
    b.roof.quad(vec3(-w, low, d), vec3(w, low, d), vec3(w, low, -d), vec3(-w, low, -d), vec3(0, 0, 0))
    let t = 0.30'f32
    for side, f in faces:
      let reach = f.wide * 0.5'f32
      let e = if side in [0, 3]: 0.06'f32 else: -t
      b.parts.bar(f, -reach - e, reach + e, plan.tall, plan.tall + 0.09'f32, -t, 0.06, trim)
      b.walls.quad(f.on(reach - t, low, -t), f.on(-reach + t, low, -t), f.on(-reach + t, plan.tall, -t), f.on(reach - t, plan.tall, -t),
        vec3(9, nowhere, 0.3))
    if not plan.bareRoof and plan.kind != metalShed and plan.wide > 8 and plan.deep > 6:  # Stairs up, a vent, a tank.
      let x = (own(20, 1) - 0.5'f32) * (plan.wide - 6)
      let hut = Face(at: vec3(x, low, -0.8), right: vec3(1, 0, 0), out1: vec3(0, 0, 1), wide: 2.6)
      b.parts.bar(hut, -1.3, 1.3, 0, 2.3, -2.6, 0, plan.tone * 0.85'f32)
      b.parts.bar(hut, -1.4, 1.4, 2.3, 2.42, -2.7, 0.12, trim)
    for i in 0..(if plan.bareRoof: -1 else: int(own(21, 1) * 3.99'f32)):
      let p = vec3((own(22, i) - 0.5'f32) * (plan.wide - 1.6'f32), low, (own(23, i) - 0.5'f32) * (plan.deep - 1.6'f32))
      b.parts.tube(p, p + vec3(0, 0.9'f32 + 0.8'f32 * own(24, i), 0), 0.10, 0.10, vec3(0.24, 0.24, 0.23), 10)
      b.parts.tube(p + vec3(0, 0.9'f32 + 0.8'f32 * own(24, i), 0), p + vec3(0, 1.06'f32 + 0.8'f32 * own(24, i), 0), 0.19, 0.03, vec3(0.20, 0.20, 0.19), 10)
  else:
    let rise = 0.62'f32 * d
    let slope = rise / d
    let over = 0.32'f32
    let courses = max(3, int(sqrt(d * d + rise * rise) / 0.30'f32))
    for s in [1'f32, -1'f32]:
      let s = s  # Closures below need their own copy.
      for k in 0..<courses:  # Each course laps over the one below.
        let a = k.float32 / courses.float32
        let c = (k + 1).float32 / courses.float32
        func on1(t, lift: float32): tuple[y, z: float32] =
          (plan.tall - over * slope + t * (rise + over * slope) + lift, s * (d + over) * (1 - t))
        let (ya, za) = on1(a, 0.034)
        let (yb, zb) = on1(c, 0.004)
        let (yc, zc) = on1(a, 0)
        let e = s * (w + 0.16'f32)
        b.roof.quad(vec3(-e, ya, za), vec3(e, ya, za), vec3(e, yb, zb), vec3(-e, yb, zb), vec3(0, 0, 0))
        b.roof.quad(vec3(-e, yc, zc), vec3(e, yc, zc), vec3(e, ya, za), vec3(-e, ya, za), vec3(0, 0, 0))
      let f = faces[if s > 0: 0 else: 3]
      let y = plan.tall - over * slope
      b.parts.bar(f, -w - 0.16'f32, w + 0.16'f32, y - 0.20'f32, y, over - 0.06'f32, over - 0.02'f32, vec3(0.30, 0.285, 0.25))
      b.parts.quad(f.on(-w - 0.16'f32, y - 0.18'f32, 0), f.on(w + 0.16'f32, y - 0.18'f32, 0), f.on(w + 0.16'f32, y - 0.18'f32, over), f.on(-w - 0.16'f32, y - 0.18'f32, over),
        vec3(0.26, 0.25, 0.22))
      b.parts.tube(f.on(-w - 0.18'f32, y - 0.05'f32, over + 0.05'f32), f.on(w + 0.18'f32, y - 0.05'f32, over + 0.05'f32), 0.065, 0.065, vec3(0.06, 0.062, 0.06), 10)
      # The gable end, as a wall that narrows to nothing.
      let side = faces[if s > 0: 1 else: 2]
      let still = vec3(9, nowhere, 3)
      b.walls.quad(side.on(-d, plan.tall, 0), side.on(d, plan.tall, 0), side.on(0.02, plan.tall + rise - 0.01'f32, 0), side.on(-0.02, plan.tall + rise - 0.01'f32, 0), still)
      for half in [1'f32, -1'f32]:
        let (lo, hi) = (side.on(half * (d + over), plan.tall - over * slope - 0.02'f32, 0.15), side.on(0, plan.tall + rise - 0.02'f32, 0.15))
        let drop = vec3(0, -0.19, 0)
        if half > 0: b.parts.quad(lo + drop, hi + drop, hi, lo, vec3(0.28, 0.265, 0.235))
        else: b.parts.quad(hi + drop, lo + drop, lo, hi, vec3(0.28, 0.265, 0.235))
    b.parts.tube(vec3(-w - 0.16'f32, plan.tall + rise + 0.01'f32, 0), vec3(w + 0.16'f32, plan.tall + rise + 0.01'f32, 0), 0.10, 0.10, vec3(0.10, 0.052, 0.036), 9)
    if not plan.bareRoof:
      let stack = (if own(25, 1) > 0.5'f32: 1'f32 else: -1'f32) * (w - 0.9'f32)
      let top = plan.tall + rise + 1.25'f32
      for f in [Face(at: vec3(stack, 0, 0.42), right: vec3(1, 0, 0), out1: vec3(0, 0, 1), wide: 1.1),
                Face(at: vec3(stack, 0, -0.42), right: vec3(-1, 0, 0), out1: vec3(0, 0, -1), wide: 1.1),
                Face(at: vec3(stack + 0.55'f32, 0, 0), right: vec3(0, 0, -1), out1: vec3(1, 0, 0), wide: 0.84),
                Face(at: vec3(stack - 0.55'f32, 0, 0), right: vec3(0, 0, 1), out1: vec3(-1, 0, 0), wide: 0.84)]:
        let h = f.wide * 0.5'f32
        let foot = plan.tall + rise - 0.5'f32
        b.walls.quad(f.on(-h, foot, 0), f.on(h, foot, 0), f.on(h, top, 0), f.on(-h, top, 0),
          vec3(9, nowhere, top - foot), vec3(9, nowhere, top - foot), vec3(9, nowhere, 0), vec3(9, nowhere, 0))
      let cap = Face(at: vec3(stack, 0, 0.42), right: vec3(1, 0, 0), out1: vec3(0, 0, 1), wide: 1.1)
      b.parts.bar(cap, -0.62, 0.62, top, top + 0.10'f32, -0.91, 0.07, trim)
      for i in 0..1:
        let p = vec3(stack - 0.25'f32 + 0.5'f32 * i.float32, top + 0.1'f32, 0)
        b.parts.tube(p, p + vec3(0, 0.42, 0), 0.13, 0.10, vec3(0.24, 0.105, 0.055), 12)
  for m in [b.walls, b.roof, b.parts, b.glass]:
    if m.triangles.len > 0: m.validate()

var kept {.threadvar.}: seq[Building]

proc building*(plan: BuildingPlan): Building =
  ## `raiseBuilding`, kept after the first call. Call it every frame.
  for b in kept:
    if b.plan == plan: return b
  result = raiseBuilding(plan)
  if kept.len >= 256: kept.setLen 0
  kept.add result

proc putBuilding*(art: var Sculpture; site: Mount; name: string; b: Building;
                  pose = moveBy(0, 0, 0)) =
  ## Pieces are named `<name>/walls`, `roof`, `parts` and `glass`.
  let at = site.child(name, pose)
  let plan = b.plan
  let seed = 0.37'f32 * float32(plan.seed mod 211)
  let kind = case plan.kind
    of renderedFlats: 0'f32
    of brickWorks, terrace: 1'f32
    of metalShed: 2'f32
  const halves: array[BuildingKind, float32] = [1.17'f32, 0.745, 1.42, 0.61]
  art.put(at, "walls", b.walls, enamel(plan.tone, 0, if plan.kind == metalShed: 0.55'f32 else: 0.90'f32)
    .withSurface(wallSurface, [seed, kind, halves[plan.kind], 0'f32]))
  let tiled = plan.roof == gableRoof
  let slates = [vec3(0.125, 0.058, 0.036), vec3(0.062, 0.066, 0.074), vec3(0.098, 0.068, 0.05)][int(pick(plan.seed, 30, 1) * 2.99'f32)]
  let courses = max(3, int(plan.deep * 0.5'f32 * sqrt(1 + 0.62'f32 * 0.62'f32) / 0.30'f32))
  let lap = if tiled: (0.62'f32 * plan.deep * 0.5'f32 + 0.32'f32 * 0.62'f32) / courses.float32 else: 1'f32
  art.put(at, "roof", b.roof, enamel(if tiled: slates else: vec3(0.055, 0.055, 0.054), 0, 0.9)
    .withSurface(roofSurface, [seed, (if tiled: 1'f32 else: 0'f32), lap, 0'f32]))
  art.put(at, "parts", b.parts, enamel(vec3(0.3, 0.3, 0.3), 0, 0.62).withSurface(partSurface, [seed, 0'f32, 0'f32, 0'f32]))
  if b.glass.triangles.len > 0:
    art.put(at, "glass", b.glass, enamel(vec3(0.9, 0.9, 0.9), 0, 0.015).withSurface(paneSurface, [seed, 0'f32, 0'f32, 0'f32]))

proc addBuilding*(art: var Sculpture; site: Mount; name: string; pose: Affine[Local, Local];
                  kind = brickWorks; wide = 12'f32; deep = 9'f32; tall = 8'f32; seed = 1'u32; lit = 0'f32) =
  ## One building in one call. `lit` is the share of rooms with a lamp on: use
  ## about 0.4 at night and 0 by day.
  art.putBuilding(site, name, building(planBuilding(kind, wide, deep, tall, seed, lit)), pose)
