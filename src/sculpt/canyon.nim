## A slot canyon: one crack through a table of red rock, a car wide at the floor and
## far deeper than it is wide, with walls that water carved into hollows and ribs.
##
## The canyon runs from Z = 0 to Z = `length`. Each wall is a sheet that says how far
## out the rock stands at a distance along and a height, so walls can lean, overhang
## and close into an arch. `wallAt` and `floorAt` are what racers drive on,
## `canyonMesh` is their picture.
##
## Measurements this follows:
## - Upper Antelope Canyon is about 200 m long, 37 m deep and one to a few metres
##   wide. Slot canyons are often ten or more times as deep as they are wide.
## - Navajo sandstone is old dune sand, so its layers lie at slopes of up to 30
##   degrees and meet along flat surfaces a few metres apart.
import std/math
import ./[api, atmosphere, dunes, forms, palette, studio, surface]
export dunes

dualSurface sandstoneSurface:
  # varyingX is 1 where weather has reached the rock and 0 deep inside the slot.
  # varyingY is height, 0 at the floor and 1 at the rim.
  # param0 and param1 are where a crack along the walls starts and ends, in local
  # Z. param2 is its width in metres. param3 is dust, 0 to 1.
  let near = 1.0 - ease(0.004, 0.030, pixelSpan / max(facing, 0.12))
  let mid = 1.0 - ease(0.05, 0.35, pixelSpan / max(facing, 0.12))
  # Layers lie flat in the large and slope within each set, as buried dunes do.
  let warp = 0.55 * noise(0.11 * x, 0.16 * y, 0.11 * z) + 0.10 * noise(0.9 * x, 0.7 * y, 0.9 * z)
  let sets = (y + 1.4 * warp + 0.05 * z) / 3.4
  let which = floor(sets)
  let inSet = sets - which
  let lean = 0.62 * noise(which * 3.7, 2.5, 0.5)
  let layer = y + 0.35 * warp + lean * z + 0.4 * lean * x
  let thin = noise(2.2 * layer, 0.35 * x, 0.30 * z)
  let finer = noise(9.0 * layer, 0.8 * x, 0.6 * z)
  let finest = noise(31.0 * layer, 1.7 * x, 1.4 * z)
  let seam = exp(-(inSet * inSet / 0.0009)) + exp(-((1.0 - inSet) * (1.0 - inSet) / 0.0009))
  let grain = near * noise(190.0 * x, 190.0 * y, 190.0 * z)
  # Hard layers stand out from soft ones.
  let worn = 0.4 + 0.6 * ease(-0.4, 0.5, noise(0.35 * x, 0.3 * y, 0.35 * z))
  # A crack that runs along the wall, with splinters beside it.
  let way = 2.6 + 1.5 * noise(0.21 * z, 3.0, 0.5) + 0.45 * noise(1.1 * z, 3.0, 0.5) + 0.12 * noise(5.0 * z, 3.0, 0.5)
  let along = ease(param0, param0 + 0.4, z) * (1.0 - ease(param1 - 2.5, param1, z)) * ease(0.0005, 0.002, param2)
  let splinter = plates(0.9 * z + 0.2 * noise(2.0 * z, y, 0.5), 1.3 * y, 7.5)
  let gap = min(abs(y - way), 0.8 * splinter + 0.55 * abs(y - way) + 0.02)
  let split = along * (1.0 - ease(0.35 * param2 + 0.002, param2 + 0.006, gap))
  relief = mid * worn * (0.016 * thin + 0.009 * finer - 0.022 * seam) + near * 0.0028 * worn * finest + 0.0005 * grain - 0.05 * split
  # Iron stains: pale, orange, rust and plum bands. Water leaves dark streaks.
  let band = 0.5 + 0.5 * noise(0.9 * layer, 0.10 * x, 0.08 * z) + 0.16 * thin
  let pale = ease(0.60, 0.95, band)
  let plum = ease(0.55, 0.15, band)
  # They hang from the rim in clusters, each to its own length.
  let across = x + 0.6 * z + 0.12 * noise(0.8 * x, 0.25 * y, 0.8 * z)
  let bunch = ease(-0.15, 0.45, noise(0.13 * across, 0.5, 4.5))
  let streak = 0.6 * ease(-0.1, 0.6, noise(0.9 * across, 0.03 * y, 1.5)) + 0.55 * ease(0.0, 0.7, noise(3.7 * across, 0.04 * y, 2.5))
  let hang = 0.75 + 0.55 * noise(0.55 * across, 0.5, 8.5)
  let varnish = varyingX * clamp(bunch * streak, 0.0, 1.0) * ease(1.0 - hang, 1.35 - hang, varyingY) * 0.72
  let dusty = param3 * (0.35 + 0.65 * exp(-(max(y, 0.0) / 1.6))) * (0.6 + 0.4 * noise(0.8 * x, 0.8 * y, 0.8 * z))
  let tone = (1.0 + 0.11 * finer * mid + 0.07 * finest * near + 0.06 * grain - 0.22 * seam * mid) * (1.0 - varnish) * (1.0 - 0.93 * split)
  red = clamp((red * (1.0 + 0.16 * pale - 0.26 * plum) + 0.10 * dusty) * tone, 0.004, 0.8)
  green = clamp((green * (1.0 + 0.42 * pale - 0.34 * plum) + 0.055 * dusty) * tone, 0.004, 0.8)
  blue = clamp((blue * (1.0 + 0.85 * pale - 0.05 * plum) + 0.03 * dusty) * tone, 0.004, 0.8)
  roughness = clamp(0.90 - 0.28 * varnish, 0.3, 1.0)

type
  CanyonArch* = object
    ## Rock that bridges the slot. Traffic goes under it.
    at*, ceiling*, thick*, long*: float32
  Canyon* = ref object
    length*, depth*, width*: float32
    sun*: Vec3             ## Toward the sun that `blades` line up with.
    rooms*: seq[tuple[at, wide: float32]]
    arches*: seq[CanyonArch]
    blades*: seq[float32]
    bend*: float32
    seed*: uint32
  CanyonMesh* = object
    rock*, floor*: Mesh

func sandstone*(tone = vec3(0.56, 0.265, 0.145); dust = 0.5'f32; crackFrom = 0'f32; crackTo = 0'f32;
                crackWidth = 0'f32): Finish =
  ## Red layered rock. A crack can run along canyon walls from `crackFrom` to
  ## `crackTo` metres; move `crackTo` each frame and it races ahead.
  if not (dust in 0'f32..1'f32 and crackWidth in 0'f32..1'f32):
    raise newException(ValueError, "Sandstone needs dust in 0..1 and a crack 0 to 1 metre wide")
  enamel(tone, 0, 0.9).withSurface(sandstoneSurface, [crackFrom, crackTo, crackWidth, dust])

func canyon*(length = 320'f32; depth = 34'f32; width = 2.9'f32; sun = vec3(0, 0.914, 0.407);
             rooms: openArray[tuple[at, wide: float32]] = []; arches: openArray[CanyonArch] = [];
             blades: openArray[float32] = []; bend = 1'f32; seed = 1'u32): Canyon =
  ## A slot `width` metres wide where the wheels are. `rooms` are places along it that
  ## open up. `blades` are places where sun reaches the floor: the rock above is cut
  ## along the line to `sun`, which must stand high and near the canyon's own line.
  if not (length in 30'f32..5000'f32 and depth in 8'f32..300'f32 and width in 1'f32..30'f32 and bend in 0'f32..2'f32):
    raise newException(ValueError, "A canyon needs a length of 30 to 5000 metres, a depth of 8 to 300, a width of 1 to 30 and a bend in 0..2")
  if blades.len > 0 and sun[1] < 0.5'f32:
    raise newException(ValueError, "Sun lower than 30 degrees cannot reach a canyon floor. Raise it or leave out the blades")
  for a in arches:
    if not (a.ceiling > 1 and a.thick > 0.5'f32 and a.long > 0.5'f32 and a.ceiling + a.thick < depth):
      raise newException(ValueError, "An arch needs a ceiling over 1 metre, rock above it and sky above that")
  Canyon(length: length, depth: depth, width: width, sun: unit(sun), rooms: @rooms, arches: @arches, blades: @blades, bend: bend, seed: seed)

func middleAt*(c: Canyon; z: float32): float32 =
  ## X of the middle of the floor.
  let ends = smoothstep(-5'f32, 25'f32, z) * smoothstep(-5'f32, 25'f32, c.length - z)
  c.bend * ends * (7.5'f32 * valueNoise3(vec3(z * 0.021'f32, 0.5, 0.5), c.seed) + 2.6'f32 * valueNoise3(vec3(z * 0.058'f32, 3.5, 0.5), c.seed))

func headingAt*(c: Canyon; z: float32): float32 =
  ## The turn about Y, in radians, that faces down the canyon from +Z.
  arctan2(c.middleAt(z + 0.5'f32) - c.middleAt(z - 0.5'f32), 1'f32)

func topAt*(c: Canyon; x, z: float32): float32 =
  ## Height of the table above.
  c.depth + 1.6'f32 * fbm3(vec3(x * 0.03'f32, 0.5, z * 0.03'f32), 3, c.seed + 5) +
    c.depth * 0.10'f32 * valueNoise3(vec3(x * 0.004'f32, 7.5, z * 0.004'f32), c.seed + 6)

func open(c: Canyon; z, h: float32): float32 =
  ## 0 where an arch fills the slot, 1 clear of it.
  result = 1
  for a in c.arches:
    let u = (z - a.at) / (a.long * 0.5'f32)
    let v = (h - a.ceiling - a.thick * 0.5'f32) / (a.thick * 0.5'f32)
    let wavy = 1 + 0.10'f32 * valueNoise3(vec3(z * 0.7'f32, h * 0.7'f32, 0.5), c.seed + 9)
    let r = sqrt(sqrt(u * u * u * u + v * v * v * v)) * wavy
    result = min(result, sqrt(clamp((r - 1) / 0.40'f32, 0'f32, 1'f32)))

func wallAt*(c: Canyon; side, z, h: float32): float32 =
  ## X of the rock on `side`, -1 or 1, at a distance along and a height.
  let mid = c.middleAt(z)
  let slope = c.middleAt(z + 0.5'f32) - c.middleAt(z - 0.5'f32)
  let up = smoothstep(3'f32, 11'f32, h)
  let t = h / c.depth
  var half = c.width * (0.5'f32 + 0.16'f32 * smoothstep(1.5'f32, 5'f32, h) - 0.34'f32 * smoothstep(5'f32, 13'f32, h) + 0.10'f32 * smoothstep(0.5'f32, 0.9'f32, t))
  for r in c.rooms:
    let near = (z - r.at) / (r.wide * 1.1'f32)
    half += max(0'f32, r.wide - c.width) * 0.5'f32 * exp(-near * near) * (1 - 0.55'f32 * up)
  # Both walls swing together, farther than the slot is wide, so neither the sky nor
  # the sun is in sight from the floor except where a blade is cut.
  let phase = 2.2'f32 * valueNoise3(vec3(z * 0.031'f32, 0.5, 9.5), c.seed + 1)
  var sway = up * c.width * (0.60'f32 * sin((h - 4) * 0.36'f32 + phase) + 0.45'f32 * valueNoise3(vec3(z * 0.043'f32, h * 0.085'f32, 0.5), c.seed + 1) +
    0.36'f32 * valueNoise3(vec3(z * 0.13'f32, h * 0.19'f32, 5.5), c.seed + 1))
  # Hollows with sharp ribs between them, drawn out along the flow.
  let flow = vec3(z * 0.15'f32 + h * 0.10'f32, h * 0.27'f32 - z * 0.05'f32, 2.5'f32 + side)
  let lane = c.seed + (if side > 0: 21'u32 else: 22'u32)
  var carve = c.width * (0.62'f32 * abs(valueNoise3(flow, lane)) + 0.15'f32 * abs(valueNoise3(flow * 2.7'f32, lane + 2))) * (0.45'f32 + 0.55'f32 * smoothstep(0.5'f32, 4'f32, h))
  # Cut the way to the sun.
  for b in c.blades:
    let atZ = b + h * c.sun[2] / c.sun[1]
    let ragged = 0.55'f32 * valueNoise3(vec3(h * 0.55'f32, b * 0.7'f32, 0.5 + side), c.seed + 12) + 0.25'f32 * valueNoise3(vec3(h * 1.7'f32, b, 4.5 + side), c.seed + 12)
    let far = (z - atZ) / (c.width * 0.36'f32) * (1 + 0.6'f32 * ragged)
    let cut = exp(-far * far * far * far) * smoothstep(1'f32, 5'f32, h)
    if cut > 0.001'f32:
      let beam = c.middleAt(b) + h * c.sun[0] / c.sun[1] - mid
      sway += (beam - sway) * cut
      half += max(0'f32, c.width * 0.36'f32 - half) * cut
  # The rim and the two ends are rounded off.
  let rim = max(0'f32, h - c.topAt(mid, z) + 5) / 5
  half += 0.9'f32 * c.width * rim * rim
  let ends = max(0'f32, min(z, c.length - z))
  half += c.width * 0.55'f32 * exp(-ends / 1.6'f32) + c.width * 0.5'f32 * exp(-ends / 9)
  # Where an arch closes, the two sheets pass through each other and leave no gap.
  let gap = c.open(z, h)
  mid + (sway + side * ((half + carve) * sqrt(1 + slope * slope) * gap - 0.15'f32 * (1 - min(1'f32, gap * 8))))

func floorAt*(c: Canyon; x, z: float32): float32 =
  ## Height of the sand on the canyon's floor. It banks up against the walls.
  let inside = smoothstep(-6'f32, 3'f32, z) * smoothstep(-6'f32, 3'f32, c.length - z)
  let toWall = min(x - c.wallAt(-1, z, 0.2), c.wallAt(1, z, 0.2) - x)
  let bank = clamp(1 - toWall / 0.95'f32, 0'f32, 1.5'f32)
  inside * (0.05'f32 + 0.05'f32 * valueNoise3(vec3(x * 0.4'f32, 0.5, z * 0.22'f32), c.seed + 3) + 0.24'f32 * bank * bank)

func upright(x, y, z: float32; up, ahead: Vec3): Pose =
  let nose = unit(ahead - up * dot(ahead, up))
  let left = cross(up, nose)
  result = moveBy(x, y, z)
  for k in 0..2:
    result.cols[0][k] = left[k]
    result.cols[1][k] = up[k]
    result.cols[2][k] = nose[k]

func onFloor*(c: Canyon; z: float32; aside = 0'f32; turn = 0'f32): Pose =
  ## A pose on the floor, nose toward +Z along the canyon. `aside` is metres toward
  ## +X of the middle, `turn` is added to the heading in radians.
  let h = c.headingAt(z)
  let x = c.middleAt(z) + aside
  upright(x, c.floorAt(x, z), z, vec3(0, 1, 0), vec3(sin(h + turn), 0, cos(h + turn)))

func onWall*(c: Canyon; side, z, height: float32; climb = 0'f32; over = 2.6'f32; off = 0'f32): Pose =
  ## A pose with its wheels on a wall and its roof toward the other one. The nose
  ## points along the canyon and `climb` radians upward. `over` is the wheelbase, so
  ## a car rests on the ribs and not in the hollows. `off` lifts it clear.
  func at(z, h: float32): Vec3 = vec3(c.wallAt(side, z, h), h, z)
  let e = over * 0.5'f32
  let ahead = at(z + e, height) - at(z - e, height)
  let above = at(z, height + e) - at(z, height - e)
  var up = unit(cross(ahead, above))
  if up[0] * side > 0: up = up * -1'f32
  # Stand on the proudest rock under the car.
  let mid = at(z, height)
  var lift = 0'f32
  for i in -2..2:
    for j in -2..2:
      lift = max(lift, dot(at(z + e * 0.5'f32 * i.float32, height + 0.35'f32 * j.float32) - mid, up))
  let p = mid + up * (lift + off)
  upright(p[0], p[1], p[2], up, unit(ahead) * cos(climb) + unit(above) * sin(climb))

func faceOut(c: Canyon; x, h: float32): float32 =
  ## How far the outer cliffs stand out, in metres.
  let t = clamp(h / c.depth, 0'f32, 1'f32)
  let far = smoothstep(5'f32, 40'f32, abs(x))
  let folds = 1 - 2 * abs(valueNoise3(vec3(x * 0.017'f32, h * 0.006'f32, 0.5), c.seed + 31))
  let ledges = valueNoise3(vec3(x * 0.012'f32, h * 0.33'f32, 0.5), c.seed + 32)
  far * (15 * folds + 4 * valueNoise3(vec3(x * 0.055'f32, h * 0.02'f32, 0.5), c.seed + 34) + 2.2'f32 * fbm3(vec3(x * 0.09'f32, h * 0.05'f32, 0.5), 3, c.seed + 33)) + 0.7'f32 * ledges + (1 - t) * (1 - t) * 7 * far - t * t * 1.5'f32

func spread(first, most, grow, total: float32): seq[float32] =
  ## Steps from 0 to `total` that start small and widen.
  var at = 0'f32
  var step = first
  while at < total:
    result.add at
    at += step
    step = min(most, step * grow)
  if result.len > 1 and total - result[^1] < 0.3'f32 * step: result[^1] = total
  else: result.add total

proc normals(m: Mesh) =
  var sum = newSeq[Vec3](m.vertices.len)
  for t in m.triangles:
    let a = m.vertices[t[0]].rawVec3
    let n = cross(m.vertices[t[1]].rawVec3 - a, m.vertices[t[2]].rawVec3 - a)
    for k in t: sum[k] = sum[k] + n
  m.normals.setLen(sum.len)
  for i, n in sum: m.normals[i] = Normal[Local](if dot(n, n) > 0: unit(n) else: vec3(0, 1, 0))

proc sheet(m: Mesh; rows, columns: int; flip: bool) =
  ## Joins the last rows * columns vertices.
  let first = m.vertices.len - rows * columns
  for r in 0..<rows - 1:
    for i in 0..<columns - 1:
      let a = int32(first + r * columns + i)
      let b = a + 1
      let c = a + columns.int32
      let d = c + 1
      if flip: m.triangles.add [[a, b, d], [a, d, c]]
      else: m.triangles.add [[a, d, b], [a, c, d]]

proc canyonMesh*(c: Canyon; near = 0'f32; detail = 1'f32; reach = 1400'f32): CanyonMesh =
  ## The canyon as seen from `near` metres along it, where triangles are a few
  ## centimetres wide. Includes the table it is cut through, `reach` metres to each
  ## side, with cliffs at both ends. Make it once per shot.
  if not (detail in 0.1'f32..10'f32 and reach > 20):
    raise newException(ValueError, "A canyon mesh needs detail in 0.1..10 and a reach over 20 metres")
  let at = clamp(near, 0'f32, c.length)
  var zs: seq[float32]
  let back = spread(0.07'f32 / detail, 1.1'f32 / detail, 1.02, max(0.01'f32, at))
  for i in countdown(back.high, 1): zs.add at - back[i]
  if at > 0.01'f32: zs[0] = 0
  zs.add at
  for i, s in spread(0.07'f32 / detail, 1.1'f32 / detail, 1.02, max(0.01'f32, c.length - at)):
    if i > 0: zs.add at + s
  zs[^1] = c.length
  # Both ends need fine steps too, since the outside sees them.
  var hs: seq[float32]
  for h in spread(0.09'f32 / detail, 0.30'f32 / detail, 1.02, 1.02'f32 * c.depth): hs.add (h - 0.02'f32 * c.depth) / c.depth
  hs[^1] = 1
  let rock = Mesh()
  template put(m: Mesh; x, y, z, weather, tall: float32) =
    let front = 1 - smoothstep(0'f32, 22'f32, z)
    let rear = 1 - smoothstep(0'f32, 22'f32, c.length - z)
    m.vertices.add localPoint(x, y, z + (rear - front) * c.faceOut(x, y))
    m.varying.add vec3(weather, tall, 0)
    m.uv.add [0'f32, 0'f32]
  for side in [-1'f32, 1]:
    for z in zs:
      let top = c.topAt(c.middleAt(z), z)
      for t in hs:
        let h = t * top
        rock.put(c.wallAt(side, z, h), h, z, max(smoothstep(0.55'f32, 0.95'f32, t), 1 - smoothstep(0'f32, 7'f32, min(z, c.length - z))), t)
    rock.sheet(zs.len, hs.len, side < 0)
  let outs = spread(0.10'f32, 14, 1.11, reach)
  for side in [-1'f32, 1]:
    # The table above.
    for z in zs:
      let top = c.topAt(c.middleAt(z), z)
      let edge = c.wallAt(side, z, top)
      for d in outs:
        let x = edge + side * d
        rock.put(x, top + (c.topAt(x, z) - top) * smoothstep(0'f32, 12'f32, d), z, 1 - smoothstep(0.5'f32, 4'f32, d), 1)
    rock.sheet(zs.len, outs.len, side > 0)
    # The cliff at each end.
    for z in [0'f32, c.length]:
      let top = c.topAt(c.middleAt(z), z)
      for t in hs:
        let foot = c.wallAt(side, z, t * top)
        for d in outs:
          let x = foot + side * d
          rock.put(x, t * (top + (c.topAt(x, z) - top) * smoothstep(0'f32, 12'f32, d)), z, 1, t)
      rock.sheet(hs.len, outs.len, (side > 0) == (z == 0))
  rock.normals()
  let sand = Mesh()
  const lanes = 25
  for z in zs:
    let a = c.wallAt(-1, z, 0.1) - 0.5'f32
    let b = c.wallAt(1, z, 0.1) + 0.5'f32
    for i in 0..<lanes:
      let x = a + (b - a) * i.float32 / float32(lanes - 1)
      sand.vertices.add localPoint(x, c.floorAt(x, z), z)
      sand.varying.add vec3(0, 0.55, 0)
      sand.uv.add [0'f32, 0'f32]
  sand.sheet(zs.len, lanes, true)
  sand.normals()
  CanyonMesh(rock: rock, floor: sand)

proc putCanyon*(art: var Sculpture; site: Mount; made: CanyonMesh; rock = sandstone();
                sand = duneSand(vec3(0.50, 0.25, 0.135))) =
  ## Puts a canyon from `canyonMesh` in the shot.
  art.put(site, "canyon_rock", made.rock, rock)
  art.put(site, "canyon_floor", made.floor, sand)

type RimLine* = proc(x: float32): float32 {.closure.}
  ## Z of a cliff's edge at a distance along X.

proc cliff*(edge: RimLine; ground: GroundHeight; depth = 90'f32; toward = 1'f32; atX = 0'f32; reach = 320'f32;
            detail = 1'f32; seed = 1'u32): Mesh =
  ## A rock face below any edge, for a chasm, a rim or a sea cliff. It runs along X
  ## for `reach` metres to each side of `atX`, where it is finest, and faces +Z when
  ## `toward` is 1, -Z when it is -1. Hard beds stand out, soft ones hollow, and the
  ## foot is a slope of fallen rock. A bare lip a few metres wide covers the top, so
  ## end the sand 4 to 7 metres short of the edge. Wears `sandstone`.
  if not (depth in 4'f32..600'f32 and abs(toward) == 1 and reach > 10 and detail in 0.1'f32..10'f32):
    raise newException(ValueError, "A cliff needs a depth of 4 to 600 metres, a direction of 1 or -1, a reach over 10 and detail in 0.1..10")
  result = Mesh()
  var xs: seq[float32]
  let along = spread(0.20'f32 / detail, max(2'f32, reach / 60) / detail, 1.018, reach)
  for i in countdown(along.high, 1): xs.add atX - along[i]
  for a in along: xs.add atX + a
  let downs = spread(0.16'f32 / detail, 0.75'f32 / detail, 1.02, depth)
  const lips = [8.5'f32, 7.2, 6.0, 4.8, 3.6, 2.6, 1.7, 0.9, 0.35]
  func bed(y, x: float32): float32 =
    ## How far the layer at this height stands out, in metres.
    let level = y + 1.1'f32 * valueNoise3(vec3(x * 0.021'f32, 0.5, 6.5), seed + 3)
    let thick = valueNoise3(vec3(level * 0.21'f32, 0.5, 0.5), seed)
    let thin = valueNoise3(vec3(level * 0.83'f32, 0.5, x * 0.02'f32), seed + 1)
    2.1'f32 * smoothstep(-0.05'f32, 0.05'f32, thick) + 0.7'f32 * smoothstep(-0.05'f32, 0.05'f32, thin)
  for x in xs:
    let z0 = edge(x)
    let top = ground(x, z0 - toward * 2.6'f32)
    template put(y, z, weather, tall: float32) =
      result.vertices.add localPoint(x, y, z)
      result.varying.add vec3(weather, tall, 0)
      result.uv.add [0'f32, 0'f32]
    for i, back in lips:
      # Bare slabs, each at its own height.
      let slab = valueNoise3(vec3(floor(x * 0.31'f32 + 0.8'f32 * valueNoise3(vec3(back * 0.4'f32, x * 0.2'f32, 0.5), seed)) * 1.7'f32 + 0.5'f32, floor(back * 0.42'f32) * 2.7'f32 + 0.5'f32, 1.5), seed + 7)
      let rise = 0.15'f32 + 0.20'f32 * slab + 0.05'f32 * valueNoise3(vec3(x * 1.3'f32, back, 1.5), seed + 7)
      put((if i == 0: ground(x, z0 - toward * back) - 0.5'f32 else: ground(x, z0 - toward * back) + rise), z0 - toward * back, 0.5, 1)
    let crown = bed(top, x)
    for d in downs:
      let t = d / depth
      let y = top - d
      # Buttresses and gullies, joints between blocks, then benches and the fallen foot.
      let rib = 4.6'f32 * valueNoise3(vec3(x * 0.075'f32, d * 0.012'f32, 2.5), seed + 4) + 1.5'f32 * abs(valueNoise3(vec3(x * 0.23'f32, d * 0.035'f32, 5.5), seed + 5))
      let joint = 0.6'f32 * valueNoise3(vec3(floor(x * 0.42'f32 + valueNoise3(vec3(d * 0.3'f32, 0.5, 0.5), seed)) * 3.7'f32 + 0.5'f32, floor(d * 0.34'f32) * 2.3'f32 + 0.5'f32, 0.5), seed + 6)
      let bench = 0.05'f32 * depth * (smoothstep(0.24'f32, 0.27'f32, t) + smoothstep(0.50'f32, 0.54'f32, t))
      let foot = max(0'f32, t - 0.68'f32) * depth * 1.35'f32 * (1 + 0.25'f32 * valueNoise3(vec3(x * 0.05'f32, 0.5, 8.5), seed + 8))
      let near = smoothstep(0'f32, 2.5'f32, d)
      # Never so far back that the sand behind shows through.
      let out0 = near * (bed(y, x) - crown * (1 - smoothstep(0'f32, 9'f32, d)) + rib * smoothstep(0'f32, 14'f32, d) + joint)
      put(y, z0 + toward * (max(-2.4'f32, out0) + bench + foot),
        1 - 0.7'f32 * smoothstep(0.62'f32, 0.72'f32, t), 1 - t)
  result.sheet(xs.len, lips.len + downs.len, toward > 0)
  result.normals()

proc brokenStone*(size: Vec3; seed = 0'u32; around = 40; rows = 24): Mesh =
  ## A freshly broken block with flat faces and sharp edges, centred on the origin.
  var cuts: seq[tuple[n: Vec3, d: float32]]
  for i in 0..<15:
    let n = vec3(valueNoise3(vec3(i.float32 * 5.3'f32 + 0.5'f32, 0.5, 0.5), seed), valueNoise3(vec3(i.float32 * 5.3'f32 + 0.5'f32, 9.5, 0.5), seed),
      valueNoise3(vec3(i.float32 * 5.3'f32 + 0.5'f32, 19.5, 0.5), seed))
    if dot(n, n) > 0.01'f32: cuts.add (unit(n), 0.78'f32 + 0.20'f32 * valueNoise3(vec3(i.float32 * 5.3'f32 + 0.5'f32, 29.5, 0.5), seed))
  for k in 0..2:
    for s in [-1'f32, 1]:
      var n: Vec3
      n[k] = s
      cuts.add (n, 0.86'f32)
  patch(around, rows, proc(u, v: float32): Point[Local] =
    let a = Turn * u
    let b = float32(PI) * (v - 0.5'f32)
    let d = vec3(cos(b) * cos(a), sin(b), cos(b) * sin(a))
    var r = 1.2'f32
    for cut in cuts:
      let along = dot(cut.n, d)
      if along > 0.05'f32: r = min(r, cut.d / along)
    r *= 1 + 0.025'f32 * valueNoise3(d * 5, seed)
    localPoint(d[0] * r * size[0] * 0.5'f32, d[1] * r * size[1] * 0.5'f32, d[2] * r * size[2] * 0.5'f32), true)

proc rubble*(c: Canyon; at: float32; long = 8'f32; lane = 2.4'f32; stones = 70; seed = 1'u32): Mesh =
  ## What a fallen arch leaves: blocks heaped against both walls, small ones strewn
  ## between, and a way through the middle `lane` metres wide.
  if not (stones in 1..2000 and long > 0 and lane >= 0):
    raise newException(ValueError, "Rubble needs 1 to 2000 stones and a length over zero")
  result = Mesh()
  func pick(i, k: int): float32 = 0.5'f32 + 0.5'f32 * valueNoise3(vec3(i.float32 * 3.71'f32 + 0.5'f32, k.float32 * 7.3'f32 + 0.5'f32, 0.5), seed + 40)
  for i in 0..<stones:
    let big = i < stones div 3
    let size = if big: 0.7'f32 + 1.5'f32 * pick(i, 0) else: 0.10'f32 + 0.35'f32 * pick(i, 0) * pick(i, 1)
    let side = if (i and 1) == 0: -1'f32 else: 1'f32
    let z = at + long * (pick(i, 2) + pick(i, 3) - 1)
    let near = 1 - min(1'f32, abs(z - at) / long)
    let mid = c.middleAt(z)
    let wall = abs(c.wallAt(side, z, 0.5) - mid)
    let free = lane * 0.5'f32 + (if big: size * 0.55'f32 else: 0)
    # Big blocks keep off the lane and lean on the wall, the rest lie anywhere.
    let out0 = if big: max(free, wall - size * (0.1'f32 + 0.5'f32 * pick(i, 4))) else: wall * pick(i, 4)
    let x = mid + side * out0
    let pile = if big: 1.1'f32 * near * pick(i, 5) * clamp((out0 - lane * 0.5'f32) / size, 0'f32, 1'f32) else: 0
    let body = brokenStone(vec3(size, size * (0.55'f32 + 0.3'f32 * pick(i, 6)), size * (0.8'f32 + 0.6'f32 * pick(i, 7))), seed + uint32(i) * 17, (if big: 40 else: 18), (if big: 24 else: 11))
    let turn = Turn * pick(i, 8)
    let tip = 0.5'f32 * (pick(i, 9) - 0.5'f32)
    let first = result.vertices.len.int32
    var low = 0'f32
    var turned = newSeq[Vec3](body.vertices.len)
    func swing(p: Vec3): Vec3 =
      let q = vec3(p[0], p[1] * cos(tip) - p[2] * sin(tip), p[1] * sin(tip) + p[2] * cos(tip))
      vec3(q[0] * cos(turn) + q[2] * sin(turn), q[1], q[2] * cos(turn) - q[0] * sin(turn))
    for k, v in body.vertices:
      turned[k] = swing(v.rawVec3)
      low = min(low, turned[k][1])
    let y = c.floorAt(x, z) - low - 0.10'f32 * size + pile
    for k, p in turned:
      result.vertices.add localPoint(x + p[0], y + p[1], z + p[2])
      result.normals.add Normal[Local](swing(body.normals[k].rawVec3))
      result.varying.add vec3(0, 0, 0)
      result.uv.add body.uv[k]
    for t in body.triangles:
      let a = result.vertices[t[0] + first].rawVec3
      let n = cross(result.vertices[t[1] + first].rawVec3 - a, result.vertices[t[2] + first].rawVec3 - a)
      if dot(n, n) > 1e-16'f32: result.triangles.add [t[0] + first, t[1] + first, t[2] + first]

proc canyonAir*(c: Canyon; near: float32; ahead = 45'f32; dust = 0.035'f32; seconds = 0'f32): Atmosphere =
  ## Dust that makes the blades of sun visible, from `near` metres along the canyon.
  ## Give it to `light.air`. It drifts with `seconds`. Uneven dust shows more than a
  ## thick even haze, so raise `dust` a little at a time.
  if not (ahead > 1 and dust in 0'f32..2'f32):
    raise newException(ValueError, "Canyon dust needs more than a metre ahead and a density in 0..2")
  var low = vec3(1e9, -0.4, near - 2)
  var high = vec3(-1e9, min(c.depth, 26'f32), near + ahead)
  for i in 0..60:
    let z = low[2] + (high[2] - low[2]) * i.float32 / 60
    for h in [0.5'f32, 3, 6, 10, 15, 20, 26]:
      if h > c.depth: continue
      low[0] = min(low[0], c.wallAt(-1, z, h))
      high[0] = max(high[0], c.wallAt(1, z, h))
  let wide = high[0] - low[0]
  result = mist(Point[World](low), Point[World](high), dust, vec3(0.030, 0.014, 0.009),
    [clamp(int(wide / 0.22'f32), 24, 110), 72, clamp(int(ahead / 0.30'f32), 32, 200)], metres(0.4), 0.94)
  result.sunScatter = 0.45
  let seed = c.seed
  result.shape = proc(p: Point[World]): float32 =
    let v = p.rawVec3
    let q = vec3(v[0] * 0.55'f32, v[1] * 0.40'f32 - seconds * 0.10'f32, v[2] * 0.40'f32 + seconds * 0.16'f32)
    let wisp = smoothstep(-0.45'f32, 0.6'f32, fbm3(q, 3, seed + 60))
    let ends = smoothstep(near - 2, near + 1, v[2]) * (1 - smoothstep(near + ahead - 8, near + ahead, v[2]))
    ends * (0.25'f32 + 1.5'f32 * wisp) * (0.55'f32 + 0.9'f32 * exp(-max(0'f32, v[1]) / 3))
