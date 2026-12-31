## Pavement that breaks under loads and stays broken.
##
## A flat sheet is cut once into convex plates, small where it will be hit and
## large where it will not. Whole pavement fits together with no gaps. Each blow
## then sinks, heaves, tilts and parts the plates it reaches, a shock ripple hops
## the ring around it, and chunks fly and come to rest. Everything is a pure
## function of time, so any instant can be asked for in any order.
##
## Real debris is mostly small. Ask for `mixed` plates, `ragged` edges and `crumbs`
## to get uneven lumps with broken edges and a lot of gravel. Crumbs rest on the plate they
## landed on and ride it if it is hit again.
##
## Coordinate frame: cartesian, right-handed. Origin on the unbroken surface.
## +Y up out of the ground, X and Z along it. Metres, seconds and radians.
import std/[algorithm, math]

const gravity = 9.81'f32

type
  V2* = array[2, float32]          ## Ground plane: x, z.
  V3* = array[3, float32]          ## y is up. The unbroken surface is y = 0.
  Blow* = object
    ## A stamp when `at == to`, otherwise a drag that brakes from `at` to `to`.
    at*, to*: V2
    start*, stop*: float32         ## Seconds. Stamps use only start.
    radius*: float32               ## Half width of the sunken area, metres.
    depth*: float32                ## How far the middle sinks.
    heave*: float32                ## Height of the rim or berm.
    hop*: float32                  ## Upward plate speed at the rim, m/s.
    chunks*: int                   ## Loose pieces thrown.
    throwing*: float32             ## Typical chunk speed, m/s.
  Plate* = object
    centre*: V2
    outline*: seq[V2]              ## Counterclockwise seen from above, about the centre.
    size*: float32                 ## Mean radius.
    chance*: array[4, float32]     ## Fixed random numbers in 0..1.
    near: seq[int32]
  Crumb* = object
    ## A bit of gravel: where it leaves, how fast, and the plate it ends up on.
    start*: V2
    speed*: V3
    born*: float32
    size*: float32
    plate*: int32
    seed*: uint32
  Pavement* = object
    lo*, hi*: V2
    blows*: seq[Blow]
    plates*: seq[Plate]
    crumbs*: seq[Crumb]
    seed: uint32
    across: int
    cells: seq[seq[int32]]         ## Which blows reach each square metre.
  PlateState* = object
    offset*: V3                    ## Move of the plate centre.
    normal*: V3                    ## Unit normal of the tilted top.
    yaw*: float32                  ## Radians.
    shrink*: float32               ## Outline scale. Below 1 opens the cracks.
    crush*: float32                ## 0 whole to 1 ground up.
    crack*: float32                ## 0 untouched to 1 right under a blow.
  Chunk* = object
    at*: V3
    size*: float32
    spin*: V3                      ## Radians about x, y, z.
    seed*: uint32
    blow*: int

func hash(a, b: uint32): uint32 =
  result = a * 0x9E3779B1'u32 + b * 0x85EBCA77'u32 + 0x27D4EB2F'u32
  result = (result xor (result shr 15)) * 0x2C1B3C6D'u32
  result = (result xor (result shr 12)) * 0x297A2D39'u32
  result = result xor (result shr 15)
func draw(seed, i, salt: uint32): float32 =
  float32(hash(hash(seed, i), salt) shr 8) / 16777216'f32
func smooth(a, b, x: float32): float32 =
  let u = clamp((x - a) / (b - a), 0'f32, 1'f32)
  u * u * (3 - 2 * u)
func dist(a, b: V2): float32 = hypot(a[0] - b[0], a[1] - b[1])

func stamp*(x, z, start, radius, depth: float32; heave = 0'f32; hop = 0'f32;
            chunks = 0; throwing = 3'f32): Blow =
  ## A foot, a fist or a falling body.
  Blow(at: [x, z], to: [x, z], start: start, stop: start, radius: radius, depth: depth,
    heave: heave, hop: hop, chunks: chunks, throwing: throwing)

func drag*(x0, z0, x1, z1, start, stop, radius, depth: float32; heave = 0'f32;
           hop = 0'f32; chunks = 0; throwing = 3'f32): Blow =
  ## Something heavy sliding to a stop under constant friction.
  Blow(at: [x0, z0], to: [x1, z1], start: start, stop: stop, radius: radius, depth: depth,
    heave: heave, hop: hop, chunks: chunks, throwing: throwing)

func along(b: Blow; p: V2): tuple[q, away, hit: float32] =
  ## Share of the path, distance from it, and when the load gets there.
  let d = [b.to[0] - b.at[0], b.to[1] - b.at[1]]
  let l2 = d[0] * d[0] + d[1] * d[1]
  if l2 < 1e-6: return (0'f32, dist(p, b.at), b.start)
  let q = clamp(((p[0] - b.at[0]) * d[0] + (p[1] - b.at[1]) * d[1]) / l2, 0'f32, 1'f32)
  (q, dist(p, [b.at[0] + d[0] * q, b.at[1] + d[1] * q]),
    b.start + (b.stop - b.start) * (1 - sqrt(1 - q)))

func reach(b: Blow): float32 = b.radius * 2.3'f32

func shape(b: Blow; p: V2; t: float32): tuple[sink, rise, crack, since, u: float32] =
  let far = b.radius * 2.3'f32
  if p[0] < min(b.at[0], b.to[0]) - far or p[0] > max(b.at[0], b.to[0]) + far or
     p[1] < min(b.at[1], b.to[1]) - far or p[1] > max(b.at[1], b.to[1]) + far: return
  let (q, away, hit) = b.along(p)
  let u = away / b.radius
  if u > 2.3'f32: return
  let since = t - hit - max(0'f32, away - b.radius) / 45
  if since <= 0: return
  let grown = 1 - exp(-26 * since)
  let isDrag = b.stop > b.start
  # A drag bites in over its first stretch and piles up what it pushed at the end.
  let bite = if isDrag: 0.35'f32 + 0.65'f32 * smooth(0, 0.16, q) else: 1'f32
  let pile = if isDrag: 0.75'f32 + 1.1'f32 * smooth(0.9, 1, q) else: 1'f32
  let r = (u - 1.13'f32) / 0.21'f32
  (b.depth * bite * (1 - smooth(0.42, 1.02, u)) * grown,
    b.heave * pile * exp(-r * r) * grown, (1 - smooth(1.05, 2.25, u)) * grown, since, u)

func heightFrom(blows: openArray[Blow]; near: openArray[int32]; p: V2; t: float32): float32 =
  var low, high = 0'f32
  for i in near:
    if t <= blows[i].start: continue
    let s = blows[i].shape(p, t)
    low = max(low, s.sink)
    high = max(high, s.rise)
  high * (1 - smooth(0, 0.12, low)) - low

func heightAt*(road: Pavement; x, z, t: float32): float32 =
  ## Height of the broken surface. Stand feet and props on this.
  var low, high = 0'f32
  template feel(b: Blow) =
    if t > b.start:
      let s = b.shape([x, z], t)
      low = max(low, s.sink)
      high = max(high, s.rise)
  if x >= road.lo[0] and z >= road.lo[1] and x < road.hi[0] and z < road.hi[1] and road.across > 0:
    for i in road.cells[int(z - road.lo[1]) * road.across + int(x - road.lo[0])]: feel(road.blows[i])
  else:
    for b in road.blows: feel(b)
  high * (1 - smooth(0, 0.12, low)) - low

func bedAt*(road: Pavement; i: int; corner: V2; t: float32): float32 =
  ## Height of the broken surface at a corner of plate `i`, before plates settle unevenly.
  ## Neighbours agree, so this makes the unbroken sheet of ground under them.
  template p: untyped = road.plates[i]
  road.blows.heightFrom(p.near, [p.centre[0] + corner[0], p.centre[1] + corner[1]], t)

func grain(blows: openArray[Blow]; p: V2; coarse: float32): float32 =
  ## Wanted plate spacing: fine under a blow, coarse far from every one.
  result = coarse
  for b in blows:
    let u = b.along(p).away / b.radius
    let fine = clamp(b.radius * 0.17'f32, 0.13'f32, 0.40'f32)
    result = min(result, fine * (1 + 1.9'f32 * max(0'f32, u - 0.45'f32)) +
      max(0'f32, u - 1.7'f32) * b.radius * 0.45'f32)

func wander(x, z: float32; salt: uint32): float32 =
  ## Smooth noise in -1..1, the same for both plates that share an edge.
  let (fx, fz) = (floor(x), floor(z))
  let (ix, iz) = (cast[uint32](int32(fx)), cast[uint32](int32(fz)))
  let (u, v) = (smooth(0, 1, x - fx), smooth(0, 1, z - fz))
  let a = draw(ix, iz, salt) * (1 - u) + draw(ix + 1, iz, salt) * u
  let b = draw(ix, iz + 1, salt) * (1 - u) + draw(ix + 1, iz + 1, salt) * u
  (a * (1 - v) + b * v) * 2 - 1

func roughened(centre: V2; outline: seq[V2]; ragged: float32; lo, hi: V2): seq[V2] =
  ## The sheet's own border stays straight: nothing on its far side would bend along.
  for i, a in outline:
    let b = outline[(i + 1) mod outline.len]
    var border = false
    for k in 0..1:
      for side in [lo[k], hi[k]]:
        if abs(centre[k] + a[k] - side) < 0.002'f32 and abs(centre[k] + b[k] - side) < 0.002'f32: border = true
    let ragged = if border: 0'f32 else: ragged
    let long = dist(a, b)
    let n = clamp(int(long / 0.075'f32), 1, 7)
    result.add a
    for k in 1..<n:
      let u = k.float32 / n.float32
      let p: V2 = [a[0] + (b[0] - a[0]) * u, a[1] + (b[1] - a[1]) * u]
      let (x, z) = ((centre[0] + p[0]) * 11, (centre[1] + p[1]) * 11)
      let far = ragged * min(long, 0.45'f32) * sqrt(4 * u * (1 - u))
      result.add [p[0] + wander(x, z, 5) * far, p[1] + wander(x, z, 6) * far]

func toss(b: Blow; s: uint32; loft: float32): tuple[born: float32; at: V2; v: V3; a: float32] =
  ## How one loose piece leaves the ground.
  let isDrag = b.stop > b.start
  let l = dist(b.at, b.to)
  let dir: V2 = if l > 0.01'f32: [(b.to[0] - b.at[0]) / l, (b.to[1] - b.at[1]) / l] else: [0'f32, 0]
  let q = if isDrag: draw(s, 0, 0) else: 0'f32
  let a = draw(s, 0, 1) * TAU.float32
  let r0 = b.radius * (0.25'f32 + 0.75'f32 * draw(s, 0, 2))
  let pace = b.throwing * loft * (0.25'f32 + 0.95'f32 * draw(s, 0, 3))
  let climb = b.throwing * loft * (0.18'f32 + 1.0'f32 * pow(draw(s, 0, 4), 1.6'f32))
  # A drag throws forward and out, losing speed as the body does.
  let fwd = if isDrag: b.throwing * loft * 0.9'f32 * sqrt(1 - q) else: 0'f32
  (b.start + (b.stop - b.start) * (1 - sqrt(1 - q)),
    [b.at[0] + (b.to[0] - b.at[0]) * q + cos(a) * r0, b.at[1] + (b.to[1] - b.at[1]) * q + sin(a) * r0],
    [cos(a) * pace * 0.6'f32 + dir[0] * fwd, climb, sin(a) * pace * 0.6'f32 + dir[1] * fwd], a)

func resting*(c: Crumb): V2 =
  ## Where it stops: its flight and a short roll.
  let far = 2 * c.speed[1] / gravity + 0.12'f32
  [c.start[0] + c.speed[0] * far, c.start[1] + c.speed[2] * far]

func breakUp*(lo, hi: V2; blows: openArray[Blow]; coarse = 1.7'f32;
              seed = 1'u32; mixed = 0'f32; ragged = 0'f32; crumbs = 0): Pavement =
  ## Cut the sheet for these blows. Do this once, then ask for any time.
  ## `mixed` 0..1 cuts smaller and less even plates near the blows, `ragged` 0..0.25 is how far edges
  ## wander as a share of their length, `crumbs` is gravel thrown for each chunk.
  ## Ragged plates are no longer convex: fan them from their centre.
  if not (hi[0] > lo[0] and hi[1] > lo[1] and coarse > 0.1):
    raise newException(ValueError, "Pavement needs a positive area and plate size")
  for b in blows:
    if not (b.radius > 0 and b.depth >= 0 and b.heave >= 0 and b.stop >= b.start and
            b.chunks >= 0 and b.throwing >= 0):
      raise newException(ValueError, "Invalid pavement blow")
  if not (mixed >= 0 and mixed <= 1 and ragged >= 0 and ragged <= 0.25 and crumbs >= 0):
    raise newException(ValueError, "Pavement detail is out of range")
  result = Pavement(lo: lo, hi: hi, blows: @blows, seed: seed)
  let w = hi[0] - lo[0]
  let h = hi[1] - lo[1]
  # Sites by dart throwing at the wanted spacing.
  const bin = 0.5'f32
  let nx = int(w / bin) + 1
  let nz = int(h / bin) + 1
  var bins = newSeq[seq[int32]](nx * nz)
  var sites: seq[V2]
  var gaps: seq[float32]
  template eachNear(p: V2; range: float32; body: untyped) =
    let bx0 = max(0, int((p[0] - lo[0] - range) / bin))
    let bx1 = min(nx - 1, int((p[0] - lo[0] + range) / bin))
    let bz0 = max(0, int((p[1] - lo[1] - range) / bin))
    let bz1 = min(nz - 1, int((p[1] - lo[1] + range) / bin))
    for bz in bz0..bz1:
      for bx in bx0..bx1:
        for k {.inject.} in bins[bz * nx + bx]: body
  let spread = int(w * h * 14)
  var tries: seq[int]
  for b in blows:
    let fine = clamp(b.radius * 0.17'f32, 0.13'f32, 0.40'f32)
    let area = (b.radius * 3.2'f32) * (dist(b.at, b.to) + b.radius * 3.2'f32)
    tries.add int(area / (fine * fine) * 7)
  var n = 0'u32
  for source in -1..blows.high:
    for i in 0..<(if source < 0: spread else: tries[source]):
      inc n
      var p: V2
      if source < 0: p = [lo[0] + w * draw(seed, n, 0), lo[1] + h * draw(seed, n, 1)]
      else:
        let b = blows[source]
        let q = draw(seed, n, 2)
        let r = b.radius * 1.7'f32 * sqrt(draw(seed, n, 0))
        let a = draw(seed, n, 1) * TAU.float32
        p = [b.at[0] + (b.to[0] - b.at[0]) * q + r * cos(a),
             b.at[1] + (b.to[1] - b.at[1]) * q + r * sin(a)]
        if p[0] <= lo[0] or p[0] >= hi[0] or p[1] <= lo[1] or p[1] >= hi[1]: continue
      var g = blows.grain(p, coarse)
      if mixed > 0 and g < coarse * 0.8'f32:
        g *= 1 - mixed * 0.62'f32 + mixed * 1.15'f32 * pow(draw(seed + 311, n, 3), 1.7'f32)
      block place:
        eachNear(p, g):
          if dist(p, sites[k]) < g: break place
        bins[int((p[1] - lo[1]) / bin) * nx + int((p[0] - lo[0]) / bin)].add int32(sites.len)
        sites.add p
        gaps.add g
  # Each plate is the set of points nearest its site, clipped to the sheet.
  for i, p in sites:
    var poly: seq[V2] = @[[lo[0] - p[0], lo[1] - p[1]], [hi[0] - p[0], lo[1] - p[1]],
      [hi[0] - p[0], hi[1] - p[1]], [lo[0] - p[0], hi[1] - p[1]]]
    var others: seq[tuple[d: float32, k: int32]]
    var range = gaps[i] * 3
    while true:
      others.setLen 0
      eachNear(p, range):
        if k != i.int32: others.add (dist(p, sites[k]), k)
      others.sort
      var cell = poly
      var far = 0'f32
      for v in cell: far = max(far, hypot(v[0], v[1]))
      for (d, k) in others:
        if d > 2 * far: break
        let m = [sites[k][0] - p[0], sites[k][1] - p[1]]
        let edge = 0.5'f32 * d * d
        var cut: seq[V2]
        for j in 0..cell.high:
          let a = cell[j]
          let b = cell[(j + 1) mod cell.len]
          let da = a[0] * m[0] + a[1] * m[1] - edge
          let db = b[0] * m[0] + b[1] * m[1] - edge
          if da <= 0: cut.add a
          if (da < 0 and db > 0) or (da > 0 and db < 0):
            let u = da / (da - db)
            cut.add [a[0] + (b[0] - a[0]) * u, a[1] + (b[1] - a[1]) * u]
        cell = cut
        far = 0
        for v in cell: far = max(far, hypot(v[0], v[1]))
      if range >= 2 * far or range > w + h:
        poly = cell
        break
      range = max(range * 1.6'f32, min(2.02'f32 * far, range * 3))
    if poly.len < 3: continue
    var plate = Plate(centre: p)
    # Corners closer than a few millimetres are one corner.
    for v in poly:
      if plate.outline.len == 0 or dist(v, plate.outline[^1]) > 0.002'f32: plate.outline.add v
    if plate.outline.len > 3 and dist(plate.outline[0], plate.outline[^1]) <= 0.002'f32:
      plate.outline.setLen plate.outline.len - 1
    if plate.outline.len < 3: continue
    if ragged > 0: plate.outline = p.roughened(plate.outline, ragged, lo, hi)
    # x, z increasing is clockwise from above in a y-up right-handed frame.
    plate.outline.reverse
    for v in plate.outline: plate.size += hypot(v[0], v[1]) / plate.outline.len.float32
    for k in 0..3: plate.chance[k] = draw(seed + 977, i.uint32, k.uint32)
    for j, b in blows:
      if b.along(p).away < b.reach + plate.size: plate.near.add int32(j)
    result.plates.add plate
  # Which blows reach each square metre, so heights stay cheap on a long road.
  result.across = int(ceil(w))
  result.cells.setLen result.across * int(ceil(h))
  for i in 0..result.cells.high:
    let c: V2 = [lo[0] + float32(i mod result.across) + 0.5'f32, lo[1] + float32(i div result.across) + 0.5'f32]
    for j, b in blows:
      if b.along(c).away < b.reach + 0.75'f32: result.cells[i].add int32(j)
  if crumbs == 0: return
  # Plates by square metre, to find what a crumb lands on.
  var floorOf = newSeq[seq[int32]](result.cells.len)
  for i, p in result.plates:
    var r = 0'f32
    for v in p.outline: r = max(r, hypot(v[0], v[1]))
    for cz in max(0, int(p.centre[1] - r - lo[1]))..min(int(ceil(h)) - 1, int(p.centre[1] + r - lo[1])):
      for cx in max(0, int(p.centre[0] - r - lo[0]))..min(result.across - 1, int(p.centre[0] + r - lo[0])):
        floorOf[cz * result.across + cx].add int32(i)
  for j, b in blows:
    for i in 0..<b.chunks * crumbs:
      let s = hash(seed + 50021 + uint32(j * 7919), i.uint32)
      # Most of it only spills. The finest is stopped by the air.
      let u = draw(s, 0, 5)
      let size = 0.007'f32 + 0.042'f32 * pow(u, 4)
      let (born, at, v, _) = b.toss(s, 0.22'f32 + 0.75'f32 * pow(draw(s, 0, 7), 2.4'f32) * (0.5'f32 + 0.5'f32 * u))
      var c = Crumb(start: at, speed: v, born: born, size: size, plate: -1, seed: s)
      let rest = c.resting
      if rest[0] < lo[0] or rest[1] < lo[1] or rest[0] >= hi[0] or rest[1] >= hi[1]: continue
      var best = 1e9'f32
      for k in floorOf[int(rest[1] - lo[1]) * result.across + int(rest[0] - lo[0])]:
        let d = dist(rest, result.plates[k].centre)
        if d < best: (best, c.plate) = (d, k)
      if c.plate >= 0: result.crumbs.add c

func stateAt*(road: Pavement; i: int; t: float32): PlateState =
  ## Where one plate is now. An untouched plate has no offset and shrink 1.
  template p: untyped = road.plates[i]
  result = PlateState(normal: [0'f32, 1, 0], shrink: 1)
  var crack, sink, hop, carry = 0'f32
  var heading: V2
  for k in p.near:
    let b = road.blows[k]
    if t <= b.start: continue
    let s = b.shape(p.centre, t)
    if s.crack <= 0: continue
    crack = max(crack, s.crack)
    if b.depth > 0: result.crush = max(result.crush, s.sink / b.depth * min(1'f32, b.depth * 6))
    sink = max(sink, s.sink)
    if b.hop > 0 and s.u > 0.5'f32:
      let v = b.hop * exp(-1.5'f32 * (s.u - 0.5'f32)) * (0.45'f32 + 0.8'f32 * p.chance[2])
      hop = max(hop, v * s.since - 0.5'f32 * gravity * s.since * s.since)
    let l = dist(b.at, b.to)
    if l > 0.01'f32 and s.sink > carry:
      carry = s.sink
      heading = [(b.to[0] - b.at[0]) / l, (b.to[1] - b.at[1]) / l]
  if crack <= 0: return
  result.crack = crack
  let e = 0.06'f32 + p.size * 0.4'f32
  let x = p.centre[0]
  let z = p.centre[1]
  template h(a, b: float32): float32 = road.blows.heightFrom(p.near, [a, b], t)
  let y = h(x, z)
  let gx = (h(x + e, z) - h(x - e, z)) / (2 * e)
  let gz = (h(x, z + e) - h(x, z - e)) / (2 * e)
  # No two plates settle alike. Raised ones lean at random, sunken ones only go lower.
  let loose = min(1'f32, abs(y) * 7) * 0.26'f32
  let tx = -gx * 0.9'f32 + (p.chance[0] - 0.5'f32) * loose
  let tz = -gz * 0.9'f32 + (p.chance[1] - 0.5'f32) * loose
  let l = sqrt(1 + tx * tx + tz * tz)
  result.normal = [tx / l, 1 / l, tz / l]
  let uneven = if sink > 0.01'f32: -0.22'f32 * p.chance[3] * sink
               else: max(0'f32, y) * 0.7'f32 * (p.chance[3] - 0.35'f32)
  result.offset = [heading[0] * carry * 0.55'f32 * p.chance[2], y + uneven + max(0'f32, hop),
    heading[1] * carry * 0.55'f32 * p.chance[2]]
  result.yaw = (p.chance[2] - 0.5'f32) * min(0.5'f32, abs(y) * 1.6'f32)
  # Hairlines far out, open joints where the plates have moved.
  let gap = crack * (0.007'f32 + 0.012'f32 * p.chance[1]) + min(0.05'f32, abs(y) * 0.10'f32)
  result.shrink = max(0.72'f32, 1 - gap / max(0.05'f32, p.size))

func flung(road: Pavement; j, i: int): tuple[s: uint32; born: float32; at: V2; v: V3; a: float32] =
  ## Chunk `i` of blow `j` as it leaves the ground.
  result.s = hash(road.seed + uint32(j * 7919), i.uint32)
  (result.born, result.at, result.v, result.a) = road.blows[j].toss(result.s, 1)

func chunkAt*(road: Pavement; j, i: int; t: float32): tuple[thrown: bool; chunk: Chunk] =
  ## Chunk `i` of blow `j`, flying or at rest on the broken surface.
  let b = road.blows[j]
  let (s, born, from0, v3, a) = road.flung(j, i)
  let age = t - born
  if age <= 0: return
  let climb = v3[1]
  let v: V2 = [v3[0], v3[2]]
  let size = b.radius * (0.018'f32 + 0.085'f32 * pow(draw(s, 0, 5), 3.2'f32)) + 0.012'f32
  let air = 2 * climb / gravity
  let fly = min(age, air)
  # One low bounce, then a short roll.
  let hopFor = 0.34'f32 * air
  let past = age - air
  let bounce = if past > 0 and past < hopFor: 0.5'f32 * gravity * past * (hopFor - past) else: 0'f32
  let roll = 0.30'f32 * (1 - exp(-3.2'f32 * max(0'f32, past)))
  let x = from0[0] + v[0] * (fly + roll)
  let z = from0[1] + v[1] * (fly + roll)
  let floor = road.heightAt(x, z, t) + size * 0.35'f32
  let y = max(floor + bounce, if past < 0: size * 0.35'f32 + climb * age - 0.5'f32 * gravity * age * age else: floor)
  let turns = (fly + roll) * (7 + 16 * draw(s, 0, 6))
  (true, Chunk(at: [x, y, z], size: size, spin: [turns, a, turns * 0.6'f32], seed: s, blow: j))

func chunksAt*(road: Pavement; t: float32; life = 1e9'f32): seq[Chunk] =
  ## Every loose piece thrown so far, flying or at rest on the broken surface.
  for j, b in road.blows:
    if t <= b.start or t > b.start + life: continue
    for i in 0..<b.chunks:
      let c = road.chunkAt(j, i, t)
      if c.thrown: result.add c.chunk

func chunkRests*(road: Pavement; j, i: int): tuple[t: float32; at: V2] =
  ## When a chunk has stopped, to within half a millimetre, and where. The ground can still
  ## move under it after that, see `stirsAt`.
  let (_, born, from0, v, _) = road.flung(j, i)
  let air = 2 * v[1] / gravity
  let pace = max(1'f32, hypot(v[0], v[2]))
  (born + air + max(0.34'f32 * air, ln(0.30'f32 * max(pace, 23) / 0.0005'f32) / 3.2'f32),
    [from0[0] + v[0] * (air + 0.30'f32), from0[1] + v[2] * (air + 0.30'f32)])

func crumbRests*(road: Pavement; i: int): float32 =
  ## When a crumb has stopped, to within half a millimetre. It rides its plate after that.
  let c = road.crumbs[i]
  let pace = max(1'f32, hypot(c.speed[0], c.speed[2]))
  c.born + 2 * c.speed[1] / gravity + ln(0.12'f32 * max(pace, 14) / 0.0005'f32) / 6

func stir(b: Blow): V2 =
  ## While a blow still moves the ground within its reach.
  [b.start, b.stop + 0.06'f32 + max(0.75'f32, 2.6'f32 * b.hop / gravity)]

func stirsOf*(road: Pavement; i: int): seq[V2] =
  ## When plate `i` moves, as [from, to] for each blow. In between it is perfectly still.
  for k in road.plates[i].near: result.add road.blows[k].stir

func stirsAt*(road: Pavement; at: V2): seq[V2] =
  ## The same for whatever lies at a place.
  if at[0] >= road.lo[0] and at[1] >= road.lo[1] and at[0] < road.hi[0] and at[1] < road.hi[1] and road.across > 0:
    for k in road.cells[int(at[1] - road.lo[1]) * road.across + int(at[0] - road.lo[0])]: result.add road.blows[k].stir
  else:
    for b in road.blows: result.add b.stir

func levelAt*(p: Plate; s: PlateState; x, z: float32): float32 =
  ## Height of a settled plate's top straight above or below a place on the ground plane.
  s.offset[1] - (s.normal[0] * (x - p.centre[0] - s.offset[0]) +
    s.normal[2] * (z - p.centre[1] - s.offset[2])) / s.normal[1]

func crumbAt*(road: Pavement; i: int; floor: PlateState; t: float32): tuple[thrown: bool; at: V3; turned: float32] =
  ## One crumb, flying or lying on its plate. `floor` is `stateAt` of its `plate`, which
  ## the caller has already worked out to draw the road.
  let c = road.crumbs[i]
  let age = t - c.born
  if age <= 0: return
  let air = 2 * c.speed[1] / gravity
  let fly = min(age, air)
  let far = fly + 0.12'f32 * (1 - exp(-6 * max(0'f32, age - air)))
  let x = c.start[0] + c.speed[0] * far
  let z = c.start[1] + c.speed[2] * far
  let ground = road.plates[c.plate].levelAt(floor, x, z) + c.size * 0.3'f32
  let y = if age < air: max(min(ground, 0'f32), c.speed[1] * age - 0.5'f32 * gravity * age * age) else: ground
  (true, [x, y, z], far * 14)
