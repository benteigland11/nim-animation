## An old raceway: floodlight towers, a grandstand, a gate across the track, a
## scoreboard, a tow arm with a lamp and hook, a painted starting grid, a broken
## bridge and rows of dead race cars. Clean or rusted, standing or half buried.
##
## Each structure is one mesh that carries its own colours, plus one for its lamps,
## so rows of them stay cheap. All stand on y = 0 and face +Z.
import std/math
import ./[api, dunes, forms, palette, studio, surface]

dualSurface relicSurface:
  # varying is the paint colour. param0 is sand and dust, param1 rust, param2 the
  # height of the ground around it. param3 is a paint scrape: its height above the
  # origin, and its sign the side of X it is on. 0 leaves it out.
  let near = 1.0 - ease(0.003, 0.02, pixelSpan / max(facing, 0.15))
  let blot = noise(0.8 * x, 0.8 * y, 0.8 * z) + 0.55 * noise(2.9 * x, 2.9 * y, 2.9 * z) + 0.30 * noise(9.7 * x, 9.7 * y, 9.7 * z) + 0.16 * noise(31.0 * x, 31.0 * y, 31.0 * z)
  let run = noise(5.0 * x, 0.35 * y, 5.0 * z) + 0.5 * noise(17.0 * x, 0.8 * y, 17.0 * z)
  let sick = blot + 0.45 * run
  let rusty = ease(1.15 - 2.0 * param1, 1.55 - 1.8 * param1, sick) * ease(0.0, 0.02, param1)
  let faded = 0.92 + 0.10 * noise(1.7 * x, 1.7 * y, 1.7 * z) - 0.12 * param0
  let high = max(y - param2, 0.0)
  let settle = noise(0.6 * x, 1.1 * y, 0.6 * z) + 0.5 * noise(4.0 * x, 5.0 * y, 4.0 * z)
  let sandy = clamp(param0 * (0.55 * exp(-(high / 0.55)) + 0.30 + 0.42 * ease(-0.2, 0.9, settle)), 0.0, 0.94)
  let side = 2.0 * ease(-0.001, 0.001, param3) - 1.0
  let there = ease(0.00001, 0.0002, abs(param3)) * ease(0.45, 0.60, x * side) * (1.0 - ease(0.9, 1.35, abs(z + 0.2)))
  let tall = abs(param3) + 0.05 * noise(1.1 * z, 0.5, 3.5) + 0.03 * z
  let thick = 0.050 + 0.030 * noise(2.3 * z, 0.5, 5.5)
  let bristle = ease(-0.55, 0.15, noise(1.4 * z, 55.0 * y, 2.5) + 0.6 * noise(7.0 * z, 23.0 * y, 2.5))
  let scrape = there * (1.0 - ease(thick, thick + 0.014, abs(y - tall))) * bristle
  let paintR = (varyingX * faded + (0.150 + 0.05 * blot - (varyingX * faded)) * (rusty))
  let paintG = (varyingY * faded + (0.056 + 0.02 * blot - (varyingY * faded)) * (rusty))
  let paintB = (varyingZ * faded + (0.022 - (varyingZ * faded)) * (rusty))
  let dustR = (paintR + (0.44 - (paintR)) * (sandy))
  let dustG = (paintG + (0.215 - (paintG)) * (sandy))
  let dustB = (paintB + (0.105 - (paintB)) * (sandy))
  red = clamp((dustR + (0.020 - (dustR)) * (0.94 * scrape)), 0.004, 0.85)
  green = clamp((dustG + (0.105 - (dustG)) * (0.94 * scrape)), 0.004, 0.85)
  blue = clamp((dustB + (0.42 - (dustB)) * (0.94 * scrape)), 0.004, 0.85)
  roughness = clamp(roughness + 0.42 * rusty + 0.45 * sandy - 0.2 * scrape, 0.05, 1.0)
  metal = metal * (1.0 - rusty) * (1.0 - sandy)
  coat = coat * (1.0 - rusty) * (1.0 - clamp(1.6 * sandy, 0.0, 1.0))
  relief = near * (0.0012 * rusty * noise(60.0 * x, 60.0 * y, 60.0 * z) + 0.0006 * sandy * noise(130.0 * x, 130.0 * y, 130.0 * z))

func relic*(sand = 0.35'f32; rust = 0.35'f32; ground = 0'f32; gloss = 0'f32; scrape = 0'f32): Finish =
  ## The finish for every mesh in this module. `ground` is how high the sand stands
  ## round it, `gloss` is what is left of a clear coat. `scrape` is the height of a
  ## streak of blue paint on the +X side, or the -X side when negative.
  if not (sand in 0'f32..1'f32 and rust in 0'f32..1'f32 and gloss in 0'f32..1'f32):
    raise newException(ValueError, "A relic needs sand, rust and gloss in 0..1")
  enamel(vec3(0.5, 0.5, 0.5), 0, 0.48, coat = gloss, coatRoughness = 0.12).withSurface(relicSurface, [sand, rust, ground, scrape])

type
  Structure* = object
    body*: Mesh            ## Wears `relic`.
    lamps*: Mesh           ## Lamp glass, for a dark or a glowing finish.
  Kit = object
    m: Mesh

const
  steel = vec3(0.30, 0.31, 0.31)
  dark = vec3(0.035, 0.036, 0.04)
  concrete = vec3(0.36, 0.34, 0.31)
  white = vec3(0.66, 0.64, 0.60)

func pick(i, k: int; seed: uint32): float32 =
  ## A steady number in 0..1.
  var h = seed * 0x9E3779B9'u32 + uint32(i) * 0x85EBCA6B'u32 + uint32(k) * 0xC2B2AE35'u32
  h = (h xor (h shr 15)) * 0x2C1B3C6D'u32
  h = (h xor (h shr 12)) * 0x297A2D39'u32
  float32((h xor (h shr 15)) shr 8) / 16777216'f32

func kit(): Kit = Kit(m: Mesh())

proc box(k: var Kit; at, x, y, z: Vec3; tone: Vec3) =
  ## x, y and z are half sides.
  const corner = [[-1'f32, -1'f32], [1'f32, -1'f32], [1'f32, 1'f32], [-1'f32, 1'f32]]
  let sides = [(x, y, z), (y, z, x), (z, x, y)]
  for s in sides:
    let (u, v, n) = s
    let nn = unit(n)
    for d in [-1'f32, 1]:
      let first = k.m.vertices.len.int32
      for c in corner:
        k.m.vertices.add Point[Local](at + n * d + u * c[0] + v * c[1])
        k.m.normals.add Normal[Local](nn * d)
        k.m.uv.add [0.5'f32 + 0.5'f32 * c[0], 0.5'f32 + 0.5'f32 * c[1]]
        k.m.varying.add tone
      if d > 0: k.m.triangles.add [[first, first + 1, first + 2], [first, first + 2, first + 3]]
      else: k.m.triangles.add [[first, first + 2, first + 1], [first, first + 3, first + 2]]

proc block3(k: var Kit; x, y, z, w, h, d: float32; tone: Vec3) =
  k.box(vec3(x, y, z), vec3(w * 0.5'f32, 0, 0), vec3(0, h * 0.5'f32, 0), vec3(0, 0, d * 0.5'f32), tone)

proc beam(k: var Kit; a, b: Vec3; w, d: float32; tone: Vec3) =
  let run = b - a
  let long = length(run)
  if long < 1e-4: return
  let y = run * (1 / long)
  let x = unit(cross(y, if abs(y[1]) > 0.9'f32: vec3(0, 0, 1) else: vec3(0, 1, 0)))
  k.box((a + b) * 0.5'f32, x * (w * 0.5'f32), y * (long * 0.5'f32), cross(x, y) * (d * 0.5'f32), tone)

proc pipe(k: var Kit; a, b: Vec3; ra, rb: float32; tone: Vec3; sides = 10; capped = true) =
  let run = b - a
  let long = length(run)
  if long < 1e-4: return
  let y = run * (1 / long)
  let x = unit(cross(y, if abs(y[1]) > 0.9'f32: vec3(0, 0, 1) else: vec3(0, 1, 0)))
  let z = cross(x, y)
  let first = k.m.vertices.len.int32
  for i in 0..sides:
    let t = Turn * i.float32 / sides.float32
    let n = x * cos(t) + z * sin(t)
    for e in 0..1:
      k.m.vertices.add Point[Local]((if e == 0: a + n * ra else: b + n * rb))
      k.m.normals.add Normal[Local](n)
      k.m.uv.add [i.float32 / sides.float32, e.float32]
      k.m.varying.add tone
  for i in 0..<sides:
    let p = first + int32(i * 2)
    k.m.triangles.add [[p, p + 1, p + 3], [p, p + 3, p + 2]]
  if capped:
    for e in 0..1:
      let r = if e == 0: ra else: rb
      if r < 1e-4: continue
      let mid = k.m.vertices.len.int32
      let n = if e == 0: y * -1'f32 else: y
      let at = if e == 0: a else: b
      for i in 0..<sides:
        let t = Turn * i.float32 / sides.float32
        k.m.vertices.add Point[Local](at + (x * cos(t) + z * sin(t)) * r)
        k.m.normals.add Normal[Local](n)
        k.m.uv.add [0'f32, 0'f32]
        k.m.varying.add tone
      for i in 1..<sides - 1:
        if e == 0: k.m.triangles.add [mid, mid + int32(i), mid + int32(i + 1)]
        else: k.m.triangles.add [mid, mid + int32(i + 1), mid + int32(i)]

proc lattice(k: var Kit; a, b: Vec3; wa, wb: float32; bays: int; tone: Vec3; member = 0.10'f32) =
  ## A square truss from `a` to `b`, `wa` and `wb` metres wide at its ends.
  let y = unit(b - a)
  let x = unit(cross(y, if abs(y[1]) > 0.9'f32: vec3(0, 0, 1) else: vec3(0, 1, 0)))
  let z = cross(x, y)
  func at(i, c: int): Vec3 =
    let t = i.float32 / bays.float32
    let h = (wa + (wb - wa) * t) * 0.5'f32
    a + (b - a) * t + x * (if c in [0, 3]: -h else: h) + z * (if c < 2: -h else: h)
  for c in 0..3: k.beam(at(0, c), at(bays, c), member, member, tone)
  for i in 0..bays:
    for c in 0..3:
      if i > 0: k.beam(at(i, c), at(i, (c + 1) mod 4), member * 0.6'f32, member * 0.6'f32, tone)
      if i < bays:
        let flip = (i + c) mod 2
        k.beam(at(i, (c + flip) mod 4), at(i + 1, (c + 1 - flip) mod 4), member * 0.5'f32, member * 0.5'f32, tone)

proc floodTower*(height = 30'f32; across = 6; down = 4; seed = 1'u32): Structure =
  ## A lattice mast with a rack of floodlights that look down toward +Z. A few lamps
  ## are smashed. Lean it with its pose.
  if not (height in 6'f32..90'f32 and across in 1..12 and down in 1..8):
    raise newException(ValueError, "A floodlight tower is 6 to 90 metres high with 1 to 12 by 1 to 8 lamps")
  var k = kit()
  var glass = kit()
  let base = height * 0.115'f32
  k.lattice(vec3(0, 0.6, 0), vec3(0, height * 0.9'f32, 0), base, height * 0.045'f32, int(height / 2.1'f32), steel, 0.14)
  for s in [-1'f32, 1]:
    for d in [-1'f32, 1]:
      k.block3(s * base * 0.5'f32, 0.1, d * base * 0.5'f32, 1.1, 1.4, 1.1, concrete)
      k.block3(s * base * 0.5'f32, 0.83, d * base * 0.5'f32, 0.5, 0.06, 0.5, steel)
  # Ladder up the back.
  for s in [-0.22'f32, 0.22]: k.beam(vec3(s, 0.6, -base * 0.5'f32 - 0.1'f32), vec3(s, height * 0.86'f32, -height * 0.024'f32 - 0.1'f32), 0.05, 0.05, steel)
  for i in 0..int(height * 0.85'f32 / 0.4'f32):
    let t = i.float32 * 0.4'f32 / (height * 0.85'f32)
    k.beam(vec3(-0.22, 0.7'f32 + t * height * 0.85'f32, -(base * 0.5'f32 * (1 - t) + height * 0.024'f32 * t) - 0.1'f32), vec3(0.22, 0.7'f32 + t * height * 0.85'f32, -(base * 0.5'f32 * (1 - t) + height * 0.024'f32 * t) - 0.1'f32), 0.03, 0.03, steel)
  let wide = across.float32 * 0.95'f32
  let deck = height * 0.88'f32
  k.block3(0, deck, 0, wide, 0.08, 1.8, steel * 0.8'f32)
  for s in [-1'f32, 1]:
    for x in 0..6: k.beam(vec3((x.float32 / 6 - 0.5'f32) * wide, deck, s * 0.88'f32), vec3((x.float32 / 6 - 0.5'f32) * wide, deck + 1.05'f32, s * 0.88'f32), 0.05, 0.05, steel)
    for y in [0.55'f32, 1.05]: k.beam(vec3(-wide * 0.5'f32, deck + y, s * 0.88'f32), vec3(wide * 0.5'f32, deck + y, s * 0.88'f32), 0.045, 0.045, steel)
  # The rack leans out over the track.
  let tip = 0.42'f32
  let up = vec3(0, cos(tip), sin(tip))
  let front = vec3(0, -sin(tip), cos(tip))
  let foot = vec3(0, deck + 0.35'f32, 1.0)
  for i in 0..across: k.beam(foot + vec3((i.float32 - across.float32 * 0.5'f32) * 0.95'f32, 0, 0), foot + vec3((i.float32 - across.float32 * 0.5'f32) * 0.95'f32, 0, 0) + up * (down.float32 * 0.92'f32), 0.08, 0.08, steel)
  for j in 0..down: k.beam(foot + up * (j.float32 * 0.92'f32) - vec3(wide * 0.5'f32, 0, 0), foot + up * (j.float32 * 0.92'f32) + vec3(wide * 0.5'f32, 0, 0), 0.09, 0.09, steel)
  for s in [-0.35'f32, 0.35]: k.beam(vec3(s * wide, deck, -0.8), foot + vec3(s * wide, 0, 0) + up * (down.float32 * 0.8'f32), 0.08, 0.08, steel)
  for i in 0..<across:
    for j in 0..<down:
      let at = foot + vec3((i.float32 + 0.5'f32 - across.float32 * 0.5'f32) * 0.95'f32, 0, 0) + up * ((j.float32 + 0.5'f32) * 0.92'f32)
      if pick(i * 9 + j, 1, seed) < 0.06'f32: continue
      let aim = unit(front + vec3(0.12'f32 * (pick(i * 9 + j, 2, seed) - 0.5'f32), 0.16'f32 * (pick(i * 9 + j, 3, seed) - 0.5'f32), 0))
      k.pipe(at - aim * 0.22'f32, at + aim * 0.10'f32, 0.13, 0.36, dark * 2, 16)
      k.pipe(at + aim * 0.10'f32, at + aim * 0.16'f32, 0.375, 0.375, steel, 16)
      if pick(i * 9 + j, 4, seed) > 0.12'f32: glass.pipe(at + aim * 0.15'f32, at + aim * 0.172'f32, 0.34, 0.33, white, 16)
  Structure(body: k.m, lamps: glass.m)

proc grandstand*(long = 60'f32; rows = 16; roof = true; seed = 1'u32): Structure =
  ## Raked seats that look toward +Z, with aisles, a back wall and a roof on
  ## cantilever trusses. The front row stands at z = 0 and the stand goes back and up.
  ## Sink it in the ground to bury the lower rows. Some seats and sheets are gone.
  if not (long in 6'f32..400'f32 and rows in 3..60):
    raise newException(ValueError, "A grandstand is 6 to 400 metres long with 3 to 60 rows")
  var k = kit()
  const rise = 0.42'f32
  const run = 0.82'f32
  let deep = rows.float32 * run
  let top = 1.2'f32 + rows.float32 * rise
  let half = long * 0.5'f32
  k.block3(0, 0.75, 0.55, long, 1.5, 0.22, concrete)
  for i in 0..int(long / 3): k.beam(vec3(-half + i.float32 * 3, 1.5, 0.55), vec3(-half + i.float32 * 3, 2.35, 0.55), 0.05, 0.05, steel)
  for y in [1.95'f32, 2.35]: k.beam(vec3(-half, y, 0.55), vec3(half, y, 0.55), 0.045, 0.045, steel)
  let sections = max(1, int(long / 11))
  let bay = long / sections.float32
  const paints = [vec3(0.42, 0.05, 0.035), vec3(0.60, 0.56, 0.48), vec3(0.03, 0.12, 0.30), vec3(0.56, 0.34, 0.03)]
  for r in 0..<rows:
    let y = 1.2'f32 + r.float32 * rise
    let z = -r.float32 * run
    k.block3(0, y - rise * 0.5'f32, z - run * 0.5'f32, long, rise, run, concrete * (0.94'f32 + 0.1'f32 * pick(r, 40, seed)))
    for s in 0..<sections:
      let left = -half + s.float32 * bay + 0.7'f32
      let seats = int((bay - 1.4'f32) / 0.52'f32)
      # Half steps in the aisle.
      k.block3(-half + s.float32 * bay, y + rise * 0.25'f32, z - run * 0.75'f32, 1.2, rise * 0.5'f32, run * 0.5'f32, concrete * 1.15'f32)
      for i in 0..<seats:
        let id = (r * 131 + s * 977) * 13 + i
        let luck = pick(id, 5, seed)
        if luck < 0.13'f32: continue
        let x = left + (i.float32 + 0.5'f32) * (bay - 1.4'f32) / seats.float32
        let tone = paints[(s + int(seed)) mod 4] * (0.75'f32 + 0.4'f32 * pick(id, 6, seed))
        let tilt = if luck < 0.18'f32: 0.5'f32 else: 0.10'f32
        k.block3(x, y + 0.42'f32, z - 0.40'f32, 0.44, 0.045, 0.40, tone)
        k.beam(vec3(x, y + 0.42'f32, z - 0.61'f32), vec3(x, y + 0.42'f32 + 0.38'f32 * cos(tilt), z - 0.61'f32 - 0.38'f32 * sin(tilt)), 0.44, 0.04, tone)
        k.block3(x, y + 0.21'f32, z - 0.48'f32, 0.06, 0.42, 0.06, steel)
  # Frames under the steps.
  let frames = max(2, int(long / 6) + 1)
  for i in 0..<frames:
    let x = -half + 0.2'f32 + (long - 0.4'f32) * i.float32 / float32(frames - 1)
    k.beam(vec3(x, 0.4, 0.2), vec3(x, top - 0.6'f32, -deep), 0.25, 0.4, steel)
    for c in 1..3:
      let z = -deep * c.float32 / 3
      k.beam(vec3(x, 0, z), vec3(x, 0.4'f32 - (z / deep) * (top - 1), z), 0.28, 0.28, steel)
      k.beam(vec3(x, 0, z), vec3(x, 0.4'f32 + (top - 1) * float32(c - 1) / 3, z + deep / 3), 0.12, 0.12, steel)
    if roof:
      let high = top + 6.2'f32
      k.beam(vec3(x, 0, -deep - 1.2'f32), vec3(x, high, -deep - 1.2'f32), 0.34, 0.45, steel)
      # A truss that reaches out over the seats.
      let tipZ = 0.5'f32
      let lowBack = vec3(x, high - 1.9'f32, -deep - 1.2'f32)
      let tip = vec3(x, high + 1.0'f32, tipZ)
      k.beam(vec3(x, high, -deep - 1.2'f32), tip, 0.2, 0.2, steel)
      k.beam(lowBack, tip - vec3(0, 0.25, 0), 0.16, 0.16, steel)
      for w in 0..5:
        let t = w.float32 / 6
        let u = (w.float32 + 0.5'f32) / 6
        func lower(t: float32): Vec3 = lowBack + (tip - vec3(0, 0.25, 0) - lowBack) * t
        func upper(t: float32): Vec3 = vec3(x, high, -deep - 1.2'f32) + (tip - vec3(x, high, -deep - 1.2'f32)) * t
        k.beam(lower(t), upper(u), 0.08, 0.08, steel)
        k.beam(upper(u), lower(t + 1'f32 / 6), 0.08, 0.08, steel)
  # Ribbed sheet on the back and the roof, with holes where the wind took some.
  let sheets = int(long / 1.05'f32)
  for i in 0..<sheets:
    let x = -half + (i.float32 + 0.5'f32) * long / sheets.float32
    let w = long / sheets.float32
    for j in 0..<int((top + 6) / 3):
      if pick(i * 31 + j, 7, seed) < 0.10'f32: continue
      let y = (j.float32 + 0.5'f32) * 3
      for f in 0..2: k.block3(x + (f.float32 - 1) * w / 3, y, -deep - 1.5'f32 - (if f == 1: 0.05'f32 else: 0), w / 3, 2.98, 0.03, white * (0.62'f32 + 0.12'f32 * pick(i * 7 + j, 8, seed)))
    if roof:
      let high = top + 6.35'f32
      for j in 0..4:
        if pick(i * 57 + j, 9, seed) < 0.16'f32: continue
        let za = -deep - 1.6'f32 + (deep + 2.3'f32) * j.float32 / 5
        let zb = za + (deep + 2.3'f32) / 5
        func over(z: float32): float32 = high + (z + deep + 1.2'f32) / (deep + 1.7'f32)
        let loose = if pick(i * 57 + j, 10, seed) < 0.06'f32: 0.5'f32 else: 0
        for f in 0..2: k.beam(vec3(x + (f.float32 - 1) * w / 3, over(za) + (if f == 1: 0.05'f32 else: 0), za), vec3(x + (f.float32 - 1) * w / 3, over(zb) + loose + (if f == 1: 0.05'f32 else: 0), zb), w / 3, 0.02, white * 0.7'f32)
  Structure(body: k.m, lamps: Mesh())

proc scoreboard*(wide = 14'f32; tall = 6'f32; legs = 7'f32; seed = 1'u32): Structure =
  ## A lap board on lattice legs that looks toward +Z, with rows of dead bulbs.
  if not (wide in 3'f32..40'f32 and tall in 2'f32..20'f32 and legs in 0'f32..40'f32):
    raise newException(ValueError, "A scoreboard is 3 to 40 metres wide and 2 to 20 tall on legs up to 40")
  var k = kit()
  var glass = kit()
  for s in [-0.36'f32, 0.36]: k.lattice(vec3(s * wide, 0, -0.5), vec3(s * wide, legs + tall, -0.5), 0.9, 0.9, int((legs + tall) / 1.1'f32), steel, 0.09)
  k.block3(0, legs + tall * 0.5'f32, 0.1, wide, tall, 0.25, dark)
  for y in [0'f32, 1]: k.block3(0, legs + tall * y, 0.16, wide + 0.3'f32, 0.18, 0.42, white)
  for x in [-0.5'f32, 0.5]: k.block3(x * wide, legs + tall * 0.5'f32, 0.16, 0.18, tall, 0.42, white)
  let lines = int(tall / 1.15'f32)
  for r in 0..<lines:
    let y = legs + tall - (r.float32 + 0.62'f32) * tall / lines.float32
    k.block3(-wide * 0.36'f32, y, 0.25, wide * 0.20'f32, 0.62, 0.05, white * 0.8'f32)
    for c in 0..<int(wide * 0.62'f32 / 0.30'f32):
      for b in 0..2:
        if pick(r * 997 + c * 7 + b, 1, seed) < 0.2'f32: continue
        let at = vec3(-wide * 0.18'f32 + c.float32 * 0.30'f32, y + (b.float32 - 1) * 0.24'f32, 0.23)
        glass.pipe(at, at + vec3(0, 0, 0.07), 0.07, 0.045, white, 8)
  Structure(body: k.m, lamps: glass.m)

proc raceGate*(wide = 11'f32; tall = 8'f32; open = 1.25'f32; seed = 1'u32): Structure =
  ## Two concrete towers with a lattice sign beam over the road, and steel leaves
  ## swung `open` radians away toward +Z. The road goes through along Z.
  if not (wide in 3'f32..40'f32 and tall in 3'f32..30'f32):
    raise newException(ValueError, "A gate is 3 to 40 metres wide and 3 to 30 tall")
  var k = kit()
  var glass = kit()
  for s in [-1'f32, 1]:
    let x = s * (wide * 0.5'f32 + 1.1'f32)
    # Tapered in four lifts with a cap.
    for i in 0..3:
      let t = i.float32 / 4
      k.block3(x, (t + 0.125'f32) * tall, 0, 2.2'f32 - 0.5'f32 * t, tall * 0.25'f32 - 0.03'f32, 2.4'f32 - 0.5'f32 * t, concrete * (0.95'f32 + 0.08'f32 * pick(i, int(s) + 3, seed)))
      k.block3(x, (t + 0.25'f32) * tall - 0.015'f32, 0, 2.0'f32 - 0.5'f32 * t, 0.03, 2.2'f32 - 0.5'f32 * t, concrete * 0.5'f32)
    k.block3(x, tall + 0.12'f32, 0, 2.0, 0.26, 2.2, concrete * 1.1'f32)
    # A leaf of tube and bars.
    let hinge = vec3(s * wide * 0.5'f32, 0, 1.0)
    let along = vec3(-s * cos(open), 0, sin(open))
    let leaf = wide * 0.48'f32
    for y in [0.35'f32, 1.5, 2.9]: k.pipe(hinge + vec3(0, y, 0), hinge + vec3(0, y, 0) + along * leaf, 0.05, 0.05, dark * 3, 8)
    for i in 0..int(leaf / 0.18'f32):
      let p = hinge + along * (i.float32 * 0.18'f32)
      let thick = if i == 0 or i == int(leaf / 0.18'f32): 0.06'f32 else: 0.014'f32
      k.pipe(p + vec3(0, 0.3, 0), p + vec3(0, 2.95, 0), thick, thick, dark * 3, 6, false)
    let lamp = vec3(x, tall + 0.6'f32, 0.7)
    k.pipe(lamp - vec3(0, 0.4, 0), lamp, 0.05, 0.05, steel, 8)
    k.pipe(lamp - vec3(0, 0, 0.2), lamp + vec3(0, 0, 0.12), 0.16, 0.26, dark * 2, 14)
    glass.pipe(lamp + vec3(0, 0, 0.11), lamp + vec3(0, 0, 0.13), 0.235, 0.23, white, 14)
  let y = tall - 1.0'f32
  for z in [-0.55'f32, 0.55]:
    for h in [-0.7'f32, 0.7]: k.beam(vec3(-wide * 0.5'f32 - 0.6'f32, y + h, z), vec3(wide * 0.5'f32 + 0.6'f32, y + h, z), 0.12, 0.12, steel)
    let bays = max(2, int(wide / 1.4'f32))
    for i in 0..<bays:
      let a = -wide * 0.5'f32 + wide * i.float32 / bays.float32
      let b = a + wide / bays.float32
      k.beam(vec3(a, y - 0.7'f32, z), vec3((a + b) * 0.5'f32, y + 0.7'f32, z), 0.07, 0.07, steel)
      k.beam(vec3((a + b) * 0.5'f32, y + 0.7'f32, z), vec3(b, y - 0.7'f32, z), 0.07, 0.07, steel)
  # The board, in chequers, with some squares gone.
  let squares = int(wide / 0.55'f32)
  for i in 0..<squares:
    for j in 0..1:
      if pick(i * 3 + j, 12, seed) < 0.10'f32: continue
      k.block3(-wide * 0.5'f32 + (i.float32 + 0.5'f32) * wide / squares.float32, y - 0.275'f32 + j.float32 * 0.55'f32, 0.66, wide / squares.float32, 0.55, 0.04, (if (i + j) mod 2 == 0: white else: dark))
  Structure(body: k.m, lamps: glass.m)

type TowArm* = object
  mast*, boom*, lamps*, chain*: Mesh
  height*, reach*: float32

proc towArm*(height = 13'f32; reach = 9'f32; links = 26): TowArm =
  ## A tall steel arm with one white lamp at the tip, a chain and a hook. `boom` turns
  ## about Y on the mast, and `lamps` turns with it. The chain hangs from `boomTip`.
  if not (height in 3'f32..60'f32 and reach in 2'f32..40'f32 and links in 3..200):
    raise newException(ValueError, "A tow arm is 3 to 60 metres high, reaches 2 to 40 and hangs 3 to 200 links")
  var k = kit()
  k.block3(0, 0.25, 0, 3.2, 0.9, 3.2, concrete)
  k.pipe(vec3(0, 0.7, 0), vec3(0, 0.85, 0), 1.05, 1.05, steel, 28)
  for i in 0..11:
    let a = Turn * i.float32 / 12
    k.pipe(vec3(0.9'f32 * cos(a), 0.85, 0.9'f32 * sin(a)), vec3(0.9'f32 * cos(a), 0.97, 0.9'f32 * sin(a)), 0.055, 0.055, steel * 1.3'f32, 6)
  k.pipe(vec3(0, 0.85, 0), vec3(0, height * 0.55'f32, 0), 0.62, 0.42, vec3(0.42, 0.40, 0.36), 28)
  k.pipe(vec3(0, height * 0.55'f32, 0), vec3(0, height, 0), 0.40, 0.30, vec3(0.42, 0.40, 0.36), 28)
  for y in [height * 0.25'f32, height * 0.55'f32, height * 0.8'f32]: k.pipe(vec3(0, y - 0.09'f32, 0), vec3(0, y + 0.09'f32, 0), 0.60, 0.60, steel, 28)
  for i in 0..int(height / 0.38'f32) - 3: k.beam(vec3(-0.2, 1.1'f32 + i.float32 * 0.38'f32, -0.66), vec3(0.2, 1.1'f32 + i.float32 * 0.38'f32, -0.66), 0.03, 0.03, steel)
  for s in [-0.2'f32, 0.2]: k.beam(vec3(s, 0.9, -0.66), vec3(s, height - 0.3'f32, -0.66), 0.045, 0.045, steel)
  var b = kit()
  b.pipe(vec3(0, height, 0), vec3(0, height + 0.5'f32, 0), 0.55, 0.55, steel, 28)
  let root0 = vec3(0, height + 0.35'f32, 0)
  let tip = vec3(0, height + 1.5'f32, reach)
  b.lattice(root0 - (tip - root0) * 0.16'f32, tip, 0.85, 0.34, int(reach * 1.35'f32), vec3(0.42, 0.40, 0.36), 0.085)
  b.block3(0, height + 0.2'f32, -reach * 0.17'f32, 1.3, 1.1, 1.2, concrete)
  b.pipe(tip - vec3(0.2, 0, 0), tip + vec3(0.2, 0, 0), 0.30, 0.30, steel, 20)
  let lamp = tip + vec3(0, -0.45, 0.35)
  let down = unit(vec3(0, -0.8, 0.6))
  b.pipe(lamp - down * 0.35'f32, lamp + down * 0.10'f32, 0.14, 0.40, dark * 2, 24)
  var g = kit()
  g.pipe(lamp + down * 0.07'f32, lamp + down * 0.095'f32, 0.36, 0.35, white, 24)
  var c = kit()
  for i in 0..<links:
    # Flat links, each a quarter turn from the last.
    let y = -i.float32 * 0.17'f32
    let wide = if (i and 1) == 0: vec3(0.065, 0, 0) else: vec3(0, 0, 0.065)
    for s in [-1'f32, 1]: c.pipe(vec3(0, y, 0) + wide * s, vec3(0, y - 0.21'f32, 0) + wide * s, 0.022, 0.022, dark * 3, 6)
    for e in [0'f32, -0.21]: c.pipe(vec3(0, y + e, 0) - wide * 1.2'f32, vec3(0, y + e, 0) + wide * 1.2'f32, 0.022, 0.022, dark * 3, 6)
  let eye = -links.float32 * 0.17'f32
  c.pipe(vec3(0, eye, 0), vec3(0, eye - 0.35'f32, 0), 0.10, 0.07, dark * 3, 12)
  # The hook is one bent bar, so its rings share their rims.
  let ring = c.m.vertices.len.int32
  for i in 0..36:
    let t = i.float32 / 36
    let a = -0.35'f32 + 4.3'f32 * t
    let r = 0.080'f32 * (1 - 0.72'f32 * t * t)
    let into = vec3(0, cos(a), sin(a))
    for j in 0..14:
      let b = Turn * j.float32 / 14
      let n = vec3(cos(b), 0, 0) + into * sin(b)
      c.m.vertices.add Point[Local](vec3(0, eye - 0.62'f32, 0) + into * 0.27'f32 + n * r)
      c.m.normals.add Normal[Local](n)
      c.m.uv.add [j.float32 / 14, t]
      c.m.varying.add dark * 3
      if i > 0 and j > 0:
        let p = ring + int32(i * 15 + j)
        c.m.triangles.add [[p - 16, p, p - 15], [p - 16, p - 1, p]]
  TowArm(mast: k.m, boom: b.m, lamps: g.m, chain: c.m, height: height, reach: reach)

func boomTip*(a: TowArm; turn: float32): Vec3 =
  ## Where the chain hangs when the boom has turned `turn` radians about Y from +Z.
  vec3(a.reach * sin(turn), a.height + 1.2'f32, a.reach * cos(turn))

type OldRacer* = enum
  coupe, openWheel, bruteCar, wedge, wagon, finned, truck

proc racerBody*(kind: OldRacer; paint: Vec3): Structure =
  ## A race car from before, as a shell with wheels: seven shapes to fill a grid. Nose
  ## toward +Z, wheels on y = 0. Its lamps are the headlights. For background rows.
  let (long, wide, hood, tail, roof, cabA, cabB, round) = case kind
    of coupe: (4.5'f32, 1.86'f32, 0.82'f32, 0.86'f32, 1.28'f32, -0.50'f32, 0.22'f32, 2.6'f32)
    of openWheel: (4.3'f32, 0.92'f32, 0.74'f32, 0.80'f32, 1.02'f32, -0.28'f32, 0.06'f32, 2.0'f32)
    of bruteCar: (5.1'f32, 1.98'f32, 0.98'f32, 0.98'f32, 1.40'f32, -0.46'f32, 0.18'f32, 5.0'f32)
    of wedge: (4.4'f32, 2.00'f32, 0.62'f32, 0.94'f32, 1.10'f32, -0.42'f32, 0.34'f32, 5.0'f32)
    of wagon: (4.6'f32, 1.80'f32, 0.90'f32, 1.00'f32, 1.46'f32, -0.92'f32, 0.24'f32, 4.4'f32)
    of finned: (4.8'f32, 2.00'f32, 0.66'f32, 0.80'f32, 1.06'f32, -0.24'f32, 0.24'f32, 3.0'f32)
    of truck: (5.0'f32, 1.96'f32, 1.12'f32, 1.02'f32, 1.76'f32, -0.18'f32, 0.30'f32, 6.0'f32)
  let half = long * 0.5'f32
  let axles = [-0.60'f32, 0.62'f32]
  var k = kit()
  func shoulder(t: float32): float32 =
    ## How far the shell closes at its ends.
    let e = abs(t)
    pow(max(0'f32, 1 - pow(e, 7'f32)), 0.42'f32)
  proc shell(k: var Kit; nu, nv: int; at: proc(u, v: float32): Vec3; tone: proc(u, v: float32): Vec3) =
    let first = k.m.vertices.len.int32
    var points = newSeq[Vec3]((nu + 1) * (nv + 1))
    var facing = newSeq[Vec3](points.len)
    for j in 0..nv:
      for i in 0..nu: points[j * (nu + 1) + i] = at((if i == nu: 0'f32 else: i.float32 / nu.float32), j.float32 / nv.float32)
    proc face(k: var Kit; a, b, c: int) =
      let n = cross(points[b] - points[a], points[c] - points[a])
      if dot(n, n) < 1e-14'f32: return
      for q in [a, b, c]: facing[q] = facing[q] + n
      k.m.triangles.add [first + a.int32, first + b.int32, first + c.int32]
    for j in 0..<nv:
      for i in 0..<nu:
        let a = j * (nu + 1) + i
        k.face(a, a + nu + 1, a + nu + 2)
        k.face(a, a + nu + 2, a + 1)
    for j in 0..nv:
      let a = j * (nu + 1)
      facing[a] = facing[a] + facing[a + nu]
      facing[a + nu] = facing[a]
      for i in 0..nu:
        let n = facing[a + i]
        k.m.vertices.add Point[Local](points[a + i])
        k.m.normals.add Normal[Local](if dot(n, n) > 0: unit(n) else: vec3(0, 1, 0))
        k.m.uv.add [i.float32 / nu.float32, j.float32 / nv.float32]
        k.m.varying.add tone(i.float32 / nu.float32, j.float32 / nv.float32)
  func power(c, n: float32): float32 = (if c < 0: -1'f32 else: 1'f32) * pow(abs(c), 2 / n)
  k.shell(44, 56, proc(u, v: float32): Vec3 =
    let t = -0.9995'f32 + 1.999'f32 * v
    let a = Turn * u
    let close = shoulder(t)
    let low = 0.17'f32 + 0.10'f32 * (1 - close)
    let deck = (if t > 0: hood - 0.30'f32 * hood * smoothstep(0.30'f32, 1'f32, t) * (if kind in [wedge, finned, coupe]: 1.15'f32 else: 0.35'f32) else: tail + (hood - tail) * smoothstep(-0.7'f32, 0.1'f32, t))
    var w = wide * 0.5'f32 * (0.955'f32 + 0.045'f32 * close) * (0.35'f32 + 0.65'f32 * close)
    if kind == openWheel: w *= 0.62'f32 + 0.38'f32 * smoothstep(0.95'f32, -0.2'f32, t)
    let cx = power(cos(a), round)
    let cy = power(sin(a), round)
    var y = (low + deck) * 0.5'f32 + cy * (deck - low) * 0.5'f32 * (0.25'f32 + 0.75'f32 * close)
    var x = cx * w
    if kind != openWheel:
      # Fenders swell over the wheels and the waist draws in between.
      for z in axles:
        let near = exp(-pow((t - z) / 0.17'f32, 2'f32))
        x *= 1 + 0.045'f32 * near
        if cy > 0: y += near * 0.11'f32 * smoothstep(0.35'f32, 0.85'f32, abs(cx)) * (if kind in [bruteCar, wagon, truck]: 0.4'f32 else: 1.2'f32)
      if cy < 0.4'f32: x *= 1 - 0.05'f32 * exp(-pow(t / 0.25'f32, 2'f32))
    vec3(x, y, t * half), proc(u, v: float32): Vec3 = paint)
  # Glass, then the roof's skin over it.
  let mid = (cabA + cabB) * 0.5'f32
  let span = (cabB - cabA) * 0.5'f32
  func cabin(u, v, grow: float32): Vec3 =
    let t = -1 + 2 * v
    let a = Turn * u
    let front = 0.55'f32 + 0.45'f32 * float32(kind in [wedge, finned, coupe])
    let rise = pow(max(0'f32, 1 - pow(abs(t), (if kind in [wagon, truck]: 6'f32 else: 1.6'f32 + front))), 0.62'f32)
    let base = hood - 0.12'f32
    let w = wide * (if kind == openWheel: 0.30'f32 else: 0.415'f32) * (1 - 0.20'f32 * max(0'f32, sin(a))) * (0.72'f32 + 0.28'f32 * rise)
    vec3(power(cos(a), 4) * w * grow, base + max(0'f32, power(sin(a), 4)) * (roof - base) * rise * grow, (mid + t * span * grow) * half)
  k.shell(32, 26, proc(u, v: float32): Vec3 = cabin(u, 0.0005'f32 + 0.999'f32 * v, 1), proc(u, v: float32): Vec3 = vec3(0.012, 0.014, 0.017))
  if kind != openWheel:
    k.shell(32, 14, proc(u, v: float32): Vec3 =
      let t = if kind in [wagon, truck]: 0.07'f32 + 0.74'f32 * v else: 0.27'f32 + 0.32'f32 * v
      let p = cabin(0.125'f32 + 0.25'f32 * (0.5'f32 - 0.5'f32 * cos(Turn * u)), t, 1)
      let under = if u > 0.5'f32: -0.03'f32 else: 0.018'f32
      vec3(p[0], p[1] + under, p[2]), proc(u, v: float32): Vec3 = paint)
  # Wheels in dark arches.
  for i, z in axles:
    for s in [-1'f32, 1]:
      let r = (if kind in [truck, bruteCar]: 0.37'f32 else: 0.33'f32) * (if i == 0: 1.05'f32 else: 0.98'f32)
      let out0 = if kind == openWheel: 0.86'f32 else: wide * 0.5'f32 * 1.005'f32
      let c = vec3(s * out0, r, z * half)
      let into = vec3(-s * 0.26'f32, 0, 0)
      if kind != openWheel: k.pipe(c + into + vec3(0, r * 0.18'f32, 0), c + vec3(s * 0.012'f32, r * 0.18'f32, 0), r * 1.17'f32, r * 1.17'f32, vec3(0.006, 0.006, 0.007), 28)
      else: k.pipe(vec3(0, r * 1.1'f32, z * half), c, 0.03, 0.03, steel, 6)
      k.pipe(c + into, c + vec3(s * 0.035'f32, 0, 0), r, r * 0.97'f32, vec3(0.018, 0.018, 0.019), 28)
      k.pipe(c + vec3(s * 0.02'f32, 0, 0), c + vec3(s * 0.045'f32, 0, 0), r * 0.62'f32, r * 0.58'f32, steel * 0.9'f32, 20)
      k.pipe(c + vec3(s * 0.04'f32, 0, 0), c + vec3(s * 0.075'f32, 0, 0), 0.06, 0.045, dark * 2, 10)
  case kind
  of finned: k.box(vec3(0, tail + 0.30'f32, -half * 0.62'f32), vec3(0.018, 0, 0), vec3(0, 0.34, -0.10), vec3(0, 0, 0.55), paint)
  of bruteCar:
    k.block3(0, hood + 0.11'f32, half * 0.42'f32, 0.62, 0.26, 0.72, steel)
    k.block3(0, tail + 0.24'f32, -half * 0.90'f32, wide * 0.92'f32, 0.035, 0.30, paint)
    for s in [-0.6'f32, 0.6]: k.block3(s, tail + 0.12'f32, -half * 0.90'f32, 0.04, 0.24, 0.16, dark)
  of openWheel:
    k.block3(0, 0.24, half * 0.93'f32, 1.7, 0.03, 0.34, paint)
    k.block3(0, tail + 0.34'f32, -half * 0.90'f32, 1.1, 0.03, 0.36, paint)
    for s in [-0.5'f32, 0.5]: k.block3(s, tail + 0.14'f32, -half * 0.90'f32, 0.03, 0.42, 0.36, dark)
    k.pipe(vec3(0, roof - 0.35'f32, -half * 0.34'f32), vec3(0, roof + 0.05'f32, -half * 0.34'f32), 0.16, 0.12, dark, 12)
  of wedge: k.block3(0, tail + 0.20'f32, -half * 0.86'f32, wide * 0.96'f32, 0.03, 0.34, dark * 1.5'f32)
  of truck:
    k.pipe(vec3(-0.75, roof + 0.02'f32, half * -0.24'f32), vec3(0.75, roof + 0.02'f32, half * -0.24'f32), 0.035, 0.035, dark, 8)
    k.block3(0, 0.42, half * 0.99'f32, wide * 0.94'f32, 0.18, 0.12, steel)
  else: discard
  var g = kit()
  for s in [-1'f32, 1]:
    let x = s * wide * (if kind == openWheel: 0.16'f32 else: 0.36'f32)
    let y = if kind in [wedge, finned]: 0.46'f32 elif kind == coupe: 0.53'f32 elif kind == openWheel: 0.42'f32 else: 0.60'f32
    let z = half * (if kind == coupe: 0.868'f32 elif kind in [finned, wedge]: 0.915'f32 else: 0.955'f32)
    k.pipe(vec3(x, y, z - 0.10'f32), vec3(x, y, z + 0.035'f32), 0.105, 0.115, steel, 18)
    g.pipe(vec3(x, y, z + 0.030'f32), vec3(x, y, z + 0.045'f32), 0.095, 0.080, white, 18)
  Structure(body: k.m, lamps: g.m)

proc ribbon(m: Mesh; points: openArray[Vec3]; wide: float32) =
  let first = m.vertices.len.int32
  for i, p in points:
    let a = points[max(0, i - 1)]; let b = points[min(points.high, i + 1)]
    let side = unit(vec3(b[2] - a[2], 0, a[0] - b[0])) * (wide * 0.5'f32)
    for s in [-1'f32, 1]:
      m.vertices.add Point[Local](p + side * s)
      m.normals.add localNormal(0, 1, 0)
      m.uv.add [0.5'f32 + 0.5'f32 * s, i.float32 / max(1, points.high).float32]
  for i in 0..<points.len - 1:
    let p = first + int32(i * 2)
    m.triangles.add [[p, p + 2, p + 3], [p, p + 3, p + 1]]

dualSurface paintedGround:
  # White paint that boots, tyres and sand have worn away. param0 is wear.
  let gone = noise(1.3 * x, 0.5, 1.3 * z) + 0.7 * noise(6.0 * x, 0.5, 6.0 * z) + 0.45 * noise(27.0 * x, 0.5, 27.0 * z) + 0.3 * noise(90.0 * x, 0.5, 90.0 * z)
  let kept = 1.0 - ease(0.9 - 1.5 * param0, 1.35 - 1.3 * param0, gone)
  red = (param1 + (red - (param1)) * (kept))
  green = (param2 + (green - (param2)) * (kept))
  blue = (param3 + (blue - (param3)) * (kept))
  roughness = 0.9 - 0.15 * kept

func groundPaint*(wear = 0.35'f32; ground = vec3(0.42, 0.24, 0.14)): Finish =
  ## Paint on packed sand. `ground` is the colour that shows where it has worn off.
  enamel(vec3(0.72, 0.70, 0.66), 0, 0.8).withSurface(paintedGround, [wear, ground[0], ground[1], ground[2]])

type StartGrid* = object
  paint*: Mesh             ## Slot lines, numbers and the starting line. Wears `groundPaint`.
  slots*: seq[tuple[x, z: float32]]  ## The middle of each slot, number 1 first and at the driver's left. Noses toward +Z.

iterator numberStrokes(text: string): tuple[a, b: array[2, float32]] =
  ## Painted block digits about the origin, one unit from bar to bar and 2 high.
  const strokes = ["abcdef", "bc", "abged", "abgcd", "fgbc", "afgcd", "afgedc", "abc", "abcdefg", "abcdfg"]
  for i, digit in text:
    if digit notin '0'..'9': raise newException(ValueError, "Only digits can be painted, got " & text)
    let left = (i.float32 - (text.len - 1).float32 * 0.5'f32) * 1.5'f32 - 0.48'f32
    func at(u, v: float32): array[2, float32] = [left + u * 0.96'f32, v - 1]
    for stroke in strokes[ord(digit) - ord('0')]:
      yield (case stroke
        of 'a': (at(0, 2), at(1, 2))
        of 'b': (at(1, 2), at(1, 1))
        of 'c': (at(1, 1), at(1, 0))
        of 'd': (at(0, 0), at(1, 0))
        of 'e': (at(0, 1), at(0, 0))
        of 'f': (at(0, 2), at(0, 1))
        else: (at(0, 1), at(1, 1)))

proc roofNumber*(car: Structure; text: string; z = -0.35'f32; size = 0.26'f32): Mesh =
  ## A race number laid on top of a car at `z`, half as high as two `size`s, that reads
  ## from behind. It follows the shell. Wears `groundPaint`.
  if not (size > 0.02'f32 and text.len in 1..4): raise newException(ValueError, "A roof number has 1 to 4 digits and a size over 0.02 metres")
  result = Mesh()
  func topAt(x, z: float32): float32 =
    result = -1e9
    for t in car.body.triangles:
      let a = car.body.vertices[t[0]].rawVec3; let b = car.body.vertices[t[1]].rawVec3; let c = car.body.vertices[t[2]].rawVec3
      let area = (b[0] - a[0]) * (c[2] - a[2]) - (c[0] - a[0]) * (b[2] - a[2])
      if abs(area) < 1e-9: continue
      let u = ((x - a[0]) * (c[2] - a[2]) - (c[0] - a[0]) * (z - a[2])) / area
      let v = ((b[0] - a[0]) * (z - a[2]) - (x - a[0]) * (b[2] - a[2])) / area
      if u >= 0 and v >= 0 and u + v <= 1: result = max(result, a[1] + (b[1] - a[1]) * u + (c[1] - a[1]) * v)
  for q in text.numberStrokes:
    var points: seq[Vec3]
    for i in 0..8:
      let t = -0.09'f32 + 1.18'f32 * i.float32 / 8
      points.add vec3(-(q.a[0] + (q.b[0] - q.a[0]) * t) * size, 0, z + (q.a[1] + (q.b[1] - q.a[1]) * t) * size)
    let first = result.vertices.len
    result.ribbon(points, size * 0.24'f32)
    for i in first..result.vertices.high:
      let p = result.vertices[i].rawVec3
      let y = topAt(p[0], p[2])
      if y < -1e8: raise newException(ValueError, "The number " & text & " runs off the car")
      result.vertices[i] = localPoint(p[0], y + 0.006'f32, p[2])

func oneLamp*(s: Structure; side: int): Mesh =
  ## The lamp glass on the +X side when `side` is 1, or the -X side when it is -1. Old
  ## cars seldom have two that work.
  result = Mesh()
  for t in s.lamps.triangles:
    if s.lamps.vertices[t[0]].rawVec3[0] * side.float32 <= 0: continue
    let first = result.vertices.len.int32
    for k in t:
      result.vertices.add s.lamps.vertices[k]; result.normals.add s.lamps.normals[k]
      result.uv.add s.lamps.uv[k]; result.varying.add s.lamps.varying[k]
    result.triangles.add [first, first + 1, first + 2]

func folded*(s: Structure; at: float32; amount = 1'f32; wide = 9'f32; seed = 1'u32): Structure =
  ## A stand or board that something long has come down on at local X = `at`. The roof
  ## goes to the ground there, the ends lean in after it and sheets tear out of line.
  ## `amount` runs from 0 (whole) to 1 (flat). Animate it.
  if not (amount in 0'f32..1'f32 and wide > 0.5'f32): raise newException(ValueError, "A fold needs an amount in 0..1 and a width over half a metre")
  if amount == 0: return s
  func bent(m: Mesh): Mesh =
    if m == nil or m.vertices.len == 0: return m
    result = Mesh(uv: m.uv, varying: m.varying, triangles: m.triangles)
    var top = 0'f32
    for v in m.vertices: top = max(top, v.rawVec3[1])
    for v in m.vertices:
      let p = v.rawVec3
      let d = (p[0] - at) / wide
      let dip = amount * exp(-d * d)
      let h = max(0'f32, p[1]) / max(top, 0.1'f32)
      # Broken bays keep their own tilt, in steps a couple of metres wide.
      let bay = floor(p[0] / 2.2'f32)
      let loose = dip * h * (pick(int(bay) + 500, 31, seed) - 0.5'f32)
      result.vertices.add localPoint(
        p[0] - d * dip * h * 3.2'f32 + loose * 1.4'f32,
        (if p[1] > 0: p[1] * (1 - 0.86'f32 * dip * (0.35'f32 + 0.65'f32 * h)) + loose * 1.6'f32 else: p[1]),
        p[2] + dip * h * 2.6'f32 + loose * 2.2'f32)
    var facing = newSeq[Vec3](m.vertices.len)
    for t in m.triangles:
      let a = result.vertices[t[0]].rawVec3
      let n = cross(result.vertices[t[1]].rawVec3 - a, result.vertices[t[2]].rawVec3 - a)
      for k in t: facing[k] = facing[k] + n
    for i, n in facing: result.normals.add (if dot(n, n) > 1e-20'f32: Normal[Local](unit(n)) else: m.normals[i])
  Structure(body: s.body.bent, lamps: s.lamps.bent)

proc startGrid*(columns = 10; rows = 10; wide = 4'f32; long = 7.5'f32; numbers = true): StartGrid =
  ## A painted grid, first row at the line on z = 0 and the rest behind it toward -Z.
  if not (columns in 1..40 and rows in 1..60 and wide > 1.5'f32 and long > 3):
    raise newException(ValueError, "A grid has 1 to 40 columns and 1 to 60 rows of slots over 1.5 by 3 metres")
  result.paint = Mesh()
  let m = result.paint
  const y = 0.004'f32
  let half = columns.float32 * wide * 0.5'f32
  proc line(ax, az, bx, bz, w: float32) = m.ribbon([vec3(ax, y, az), vec3(bx, y, bz)], w)
  line(-half - 3, 0.4, half + 3, 0.4, 0.55)
  for r in 0..<rows:
    for c in 0..<columns:
      let x = half - (c.float32 + 0.5'f32) * wide
      let front = -r.float32 * long - 0.6'f32
      result.slots.add (x, front - 0.4'f32 * long)
      let w = wide * 0.42'f32
      line(x - w, front, x + w, front, 0.16)
      for s in [-1'f32, 1]: line(x + s * w, front, x + s * w, front - long * 0.62'f32, 0.12)
      if numbers:
        let text = $(r * columns + c + 1)
        # Read from behind the car, so left is +X when looking along +Z.
        for q in text.numberStrokes: line(x - q.a[0] * 0.42'f32, front - long * 0.62'f32 - 0.63'f32 + q.a[1] * 0.42'f32,
          x - q.b[0] * 0.42'f32, front - long * 0.62'f32 - 0.63'f32 + q.b[1] * 0.42'f32, 0.09)

proc dragMarks*(starts: openArray[tuple[x, z: float32]]; toward: tuple[x, z: float32]; far = 500'f32;
                track = 1.5'f32; seed = 1'u32): Mesh =
  ## Pairs of grooves, one pair for each start, that wander off across the sand and
  ## draw together on their way to a far point.
  result = Mesh()
  for i, a in starts:
    let run = vec3(toward.x - a.x, 0, toward.z - a.z)
    let long = min(far, length(run))
    let along = unit(run)
    let side = vec3(along[2], 0, -along[0])
    let turn = 0.6'f32 * (pick(i, 1, seed) - 0.5'f32)
    for s in [-1'f32, 1]:
      var points: seq[Vec3]
      var at = 0'f32
      while at < long:
        let ease = min(1'f32, at / 40)
        let swing = ease * (2.2'f32 * valueNoise3(vec3(at * 0.021'f32, i.float32 * 1.7'f32, 0.5), seed) + 0.5'f32 * valueNoise3(vec3(at * 0.11'f32, i.float32 * 1.7'f32, 3.5), seed)) + turn * at * exp(-at / 18)
        points.add vec3(a.x, 0.006'f32 + 0.0004'f32 * float32(i mod 7), a.z) + along * at + side * (swing + s * track * 0.5'f32)
        at += (if at < 40: 0.8'f32 else: 3)
      if points.len > 1: result.ribbon(points, 0.20)

proc tyreTracks*(path: openArray[Vec3]; track = 1.5'f32; tyre = 0.28'f32): Mesh =
  ## Two ruts along a path over sand, from its first point to its last. Give it the
  ## path driven so far, so the tracks end under the car. Wears `tyreMarks`.
  if path.len < 2 or not (track > 0 and tyre > 0): raise newException(ValueError, "Tyre tracks need two points and positive widths")
  result = Mesh()
  for s in [-1'f32, 1]:
    var points: seq[Vec3]
    for i, p in path:
      let a = path[max(0, i - 1)]; let b = path[min(path.high, i + 1)]
      points.add p + unit(vec3(b[2] - a[2], 0, a[0] - b[0])) * (s * track * 0.5'f32)
    result.ribbon(points, tyre)

proc tyreTracks*(wheels: openArray[seq[Vec3]]; tyre = 0.28'f32; room = 0): Mesh =
  ## A rut for each wheel along its own path. Use this when a car slides or spins,
  ## because its wheels then draw loops that no middle line can give. For tracks that
  ## grow behind a moving car, give `room` for the most points a wheel will ever have.
  ## The mesh then keeps its size, so the renderer keeps the rest of the scene in place
  ## and does not lay all of it out again for every frame.
  result = Mesh()
  for w in wheels:
    if room > 0 and w.len > room: raise newException(ValueError, "Tyre tracks have " & $w.len & " points and room for " & $room)
    if w.len < 2: continue
    if room == 0:
      result.ribbon(w, tyre)
      continue
    # The spare points share the last step, a little apart, so nothing is seen of them.
    var full = @(w[0..^2])
    let spare = room - w.len
    for i in 0..spare: full.add w[^2] + (w[^1] - w[^2]) * ((i + 1).float32 / (spare + 1).float32)
    result.ribbon(full, tyre)
  if result.triangles.len == 0: raise newException(ValueError, "Tyre tracks need a wheel that has moved")

proc trackWall*(long = 200'f32; every = 4'f32; seed = 1'u32): Structure =
  ## A low concrete wall along a straight, with catch fence posts and cables over it.
  ## It runs from z = 0 toward +Z and faces +X. Cars and lenses that pass close to it
  ## look fast, so put it within three metres of a camera. Blocks and posts are missing.
  if not (long in 4'f32..2000'f32 and every in 1'f32..20'f32): raise newException(ValueError, "A track wall is 4 to 2000 metres long with a post every 1 to 20")
  var k = kit()
  const paints = [vec3(0.42, 0.05, 0.035), vec3(0.60, 0.56, 0.48), vec3(0.03, 0.12, 0.30), vec3(0.50, 0.32, 0.03)]
  let n = int(long / every)
  var posts: seq[Vec3]
  for i in 0..<n:
    let z = (i.float32 + 0.5'f32) * every
    if pick(i, 1, seed) > 0.06'f32:
      let tilt = 0.06'f32 * (pick(i, 2, seed) - 0.5'f32)
      let up = vec3(sin(tilt), cos(tilt), 0); let out0 = vec3(cos(tilt), -sin(tilt), 0)
      let body = concrete * (0.9'f32 + 0.2'f32 * pick(i, 3, seed))
      k.box(vec3(0, 0.12, z), out0 * 0.30'f32, up * 0.20'f32, vec3(0, 0, every * 0.49'f32), body)
      k.box(vec3(0, 0.60, z), out0 * 0.13'f32, up * 0.30'f32, vec3(0, 0, every * 0.49'f32), body)
      # Faded boards every few blocks.
      if (i div 3) mod 2 == 0: k.box(vec3(0, 0.60, z) + out0 * 0.14'f32, out0 * 0.008'f32, up * 0.24'f32, vec3(0, 0, every * 0.47'f32), paints[(i div 6) mod 4])
    if pick(i, 4, seed) > 0.12'f32:
      let lean = 0.10'f32 * (pick(i, 5, seed) - 0.5'f32)
      let foot = vec3(-0.22, 0, z - every * 0.5'f32)
      let top = foot + vec3(-0.2'f32 + lean, 3.4, lean)
      k.pipe(foot, top, 0.055, 0.05, steel, 8)
      k.pipe(top, top + vec3(0.55, 0.42, 0), 0.05, 0.045, steel, 8)
      posts.add top
  for i in 0..<max(0, posts.len - 1):
    if posts[i + 1][2] - posts[i][2] > every * 1.5'f32: continue
    for h in [0.35'f32, 0.62, 0.86, 1.0]:
      let a = vec3(-0.22, 0, posts[i][2]) + (posts[i] - vec3(-0.22, 0, posts[i][2])) * h
      let b = vec3(-0.22, 0, posts[i + 1][2]) + (posts[i + 1] - vec3(-0.22, 0, posts[i + 1][2])) * h
      let sag = vec3(0, -0.06, 0)
      k.pipe(a, (a + b) * 0.5'f32 + sag, 0.009, 0.009, dark * 3, 4, false)
      k.pipe((a + b) * 0.5'f32 + sag, b, 0.009, 0.009, dark * 3, 4, false)
  Structure(body: k.m, lamps: Mesh())

dualSurface tyreSurface:
  # Sand pressed flat by a tyre, with blocks across it and a soft bank at each side.
  let across = 2.0 * u - 1.0
  let near = 1.0 - ease(0.006, 0.05, pixelSpan / max(facing, 0.05))
  let inside = 1.0 - ease(0.55, 0.85, abs(across))
  let edge = ease(0.80, 1.0, abs(across) + 0.10 * noise(5.0 * x, 0.5, 5.0 * z))
  let block0 = sin(46.0 * worldZ + 5.0 * abs(across))
  relief = near * (0.0035 * inside * block0 + 0.006 * exp(-((abs(across) - 0.72) * (abs(across) - 0.72) / 0.03)))
  let tone = 0.70 + 0.05 * near * inside * block0 + 0.12 * noise(2.0 * x, 0.5, 2.0 * z)
  let shade = tone + (1.0 - tone) * edge
  red = red * shade
  green = green * shade
  blue = blue * shade

func tyreMarks*(ground = vec3(0.42, 0.24, 0.14)): Finish =
  ## The finish for `tyreTracks`. Give it the colour of the sand they cross.
  enamel(ground, 0, 0.95).withSurface(tyreSurface, [0'f32, 0'f32, 0'f32, 0'f32])

dualSurface grooveSurface:
  # Sand turned over by a dragged wheel: darker, with raised lips at the edges.
  let across = 2.0 * u - 1.0
  let near = 1.0 - ease(0.01, 0.06, pixelSpan / max(facing, 0.05))
  relief = near * (0.030 * exp(-((abs(across) - 0.8) * (abs(across) - 0.8) / 0.02)) + 0.010 * noise(9.0 * x, 0.5, 9.0 * z))
  # Turned sand is damp and dark, and stays so from afar where its relief is lost.
  let tone = 0.50 + 0.12 * near + 0.10 * noise(3.0 * x, 0.5, 3.0 * z) + 0.34 * ease(0.72, 1.0, abs(across))
  red = red * tone
  green = green * tone
  blue = blue * tone

func groove*(ground = vec3(0.42, 0.24, 0.14)): Finish =
  ## The finish for `dragMarks`. Give it the colour of the sand they cross.
  enamel(ground, 0, 0.95).withSurface(grooveSurface, [0'f32, 0'f32, 0'f32, 0'f32])

proc brokenBridge*(long = 34'f32; wide = 13'f32; deep = 2.2'f32; piers = 1; pierDepth = 60'f32; seed = 1'u32): Structure =
  ## A concrete road deck that starts at z = 0 and ends in the air near z = `long`,
  ## with a torn edge, bent bars, parapets and piers that go down `pierDepth`.
  if not (long in 4'f32..300'f32 and wide in 4'f32..60'f32 and piers in 0..20):
    raise newException(ValueError, "A broken bridge is 4 to 300 metres long, 4 to 60 wide and has 0 to 20 piers")
  var k = kit()
  let strips = int(wide / 0.55'f32)
  func edge(i: int): float32 =
    let x = i.float32 * 0.55'f32
    long + 2.6'f32 * valueNoise3(vec3(x * 0.35'f32, 0.5, 0.5), seed) + 1.0'f32 * valueNoise3(vec3(x * 1.3'f32, 4.5, 0.5), seed)
  for i in 0..<strips:
    let w = wide / strips.float32
    let x = -wide * 0.5'f32 + (i.float32 + 0.5'f32) * w
    let e = edge(i)
    k.box(vec3(x, -0.05, e * 0.5'f32), vec3(w * 0.5'f32, 0, 0), vec3(0, 0.05, 0), vec3(0, 0, e * 0.5'f32), vec3(0.052, 0.050, 0.048))
    let slab = e - 0.25'f32 - 0.6'f32 * pick(i, 3, seed)
    k.box(vec3(x, -0.25, slab * 0.5'f32), vec3(w * 0.5'f32, 0, 0), vec3(0, 0.15, 0), vec3(0, 0, slab * 0.5'f32), concrete)
    for b in 0..1:
      # Bars bent down by what they held.
      var p = vec3(x + (b.float32 - 0.5'f32) * w * 0.5'f32, -0.2'f32 - 0.12'f32 * b.float32, slab - 0.1'f32)
      var dir = unit(vec3(0.4'f32 * (pick(i, 5 + b, seed) - 0.5'f32), 0.1, 1))
      for s in 0..<4 + int(5 * pick(i, 7 + b, seed)):
        let q = p + dir * 0.22'f32
        k.pipe(p, q, 0.014, 0.014, vec3(0.13, 0.055, 0.03), 5, false)
        dir = unit(dir + vec3(0.25'f32 * (pick(i * 9 + s, 9 + b, seed) - 0.5'f32), -0.22'f32 * pick(i, 11 + b, seed), 0))
        p = q
  for g in 0..3:
    let x = (g.float32 - 1.5'f32) * wide * 0.27'f32
    let e = long - 1.2'f32 - 1.5'f32 * pick(g, 20, seed)
    k.block3(x, -0.4'f32 - (deep - 0.4'f32) * 0.5'f32, e * 0.5'f32, 0.5, deep - 0.4'f32, e, concrete * 0.92'f32)
    k.block3(x, -deep, e * 0.5'f32, 0.85, 0.3, e, concrete * 0.88'f32)
  for s in [-1'f32, 1]:
    let e = long - 1.5'f32 * pick(int(s) + 2, 21, seed) - 0.5'f32
    k.block3(s * (wide * 0.5'f32 - 0.2'f32), 0.42, e * 0.5'f32, 0.34, 0.84, e, concrete * 1.08'f32)
    for i in 0..int(e / 2.4'f32): k.beam(vec3(s * (wide * 0.5'f32 - 0.2'f32), 0.8, i.float32 * 2.4'f32 + 0.3'f32), vec3(s * (wide * 0.5'f32 - 0.2'f32), 1.25, i.float32 * 2.4'f32 + 0.3'f32), 0.07, 0.07, steel)
    k.pipe(vec3(s * (wide * 0.5'f32 - 0.2'f32), 1.25, 0), vec3(s * (wide * 0.5'f32 - 0.2'f32), 1.25, e + 0.5'f32), 0.05, 0.05, steel, 8)
  for p in 0..<piers:
    let z = long * (p.float32 + 0.55'f32) / piers.float32 * 0.92'f32
    k.block3(0, -deep - 0.7'f32, z, wide * 0.9'f32, 1.1, 1.9, concrete)
    for s in [-0.28'f32, 0.28]: k.pipe(vec3(s * wide, -deep - 1.1'f32, z), vec3(s * wide, -deep - pierDepth, z), 0.85, 1.05, concrete * 0.96'f32, 24)
  Structure(body: k.m, lamps: Mesh())

func deadLamp*(): Finish = enamel(vec3(0.12, 0.12, 0.115), 0, 0.12, coat = 0.6)
  ## Dusty lamp glass with no light behind it.
func litLamp*(colour: Vec3; power = 12'f32): Finish = enamel(colour * 0.4'f32, 0, 0.2, glow = colour * power)
  ## Lamp glass that shines and lights what is near it.

proc putStructure*(art: var Sculpture; at: Mount; name: string; made: Structure; finish = relic(); lamps = deadLamp()) =
  ## Puts a tower, stand, gate, board, bridge or old car in the shot.
  art.put(at, name, made.body, finish)
  if made.lamps != nil and made.lamps.triangles.len > 0: art.put(at, name & "_lamps", made.lamps, lamps)

func driftBy*(x, z, atX, atZ, halfWide, halfLong, turn, wind, high: float32): float32 =
  ## Height of the sand that wind has piled against something. `turn` is the thing's
  ## heading and `wind` the way the wind blows, both in radians about Y from +Z. A
  ## short ramp stands on the windward side and a long tail lies behind.
  let dx = x - atX; let dz = z - atZ
  let ahead = dx * sin(wind) + dz * cos(wind)
  let side = dx * cos(wind) - dz * sin(wind)
  let c = abs(cos(turn - wind)); let s = abs(sin(turn - wind))
  let long = halfLong * c + halfWide * s
  let wide = halfWide * c + halfLong * s
  let a = if ahead < 0: ahead / (long + 0.9'f32) else: ahead / (long + 3.2'f32 * high + 1.6'f32)
  let b = side / (wide * (if ahead > 0: max(0.45'f32, 1 - 0.10'f32 * ahead) else: 1'f32) + 0.5'f32)
  high * exp(-a * a * 1.2'f32 - b * b * b * b)
