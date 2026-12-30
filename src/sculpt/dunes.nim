## Great dunes you can drive on: a wall of sand, ridges a car can climb, crest
## behind crest, bulges that travel under the sand and a face that lets go.
##
## Sand is heaped under crest lines. Each side falls away at the slope dry sand
## keeps, so crests come out sharp and faces flat, as on real star dunes.
## `heightAt` is the ground everything stands on, `duneMesh` is its picture.
##
## Measurements this follows:
## - Dry sand stands at about 32 to 34 degrees.
## - Wind ripples are 1 to 25 cm apart and 15 to 20 times as long as they are high.
import std/[math, tables]
import ./[api, atmosphere, forms, palette, studio, surface]

const
  repose = 0.649'f32       ## Slope of a lee face, 33 degrees.
  windward = 0.54'f32      ## Slope of the side the wind climbs. Tall dunes are steep on both.
  spurFall = 0.46'f32      ## Slope of a spur's crest. Below both faces, or no ridge could form.

dualSurface duneSurface:
  # varyingX is 1 on a slip face and 0 on the wind's side. varyingY is 1 where the
  # wind has packed a ridge hard. varyingZ is 1 where the sand has just been
  # churned. param0 is the wind's heading in radians.
  let reach = pixelSpan / max(facing, 0.05)
  let near = 1.0 - ease(0.012, 0.055, reach)
  let along = worldX * cos(param0) + worldZ * sin(param0)
  let side = worldZ * cos(param0) - worldX * sin(param0)
  let wander = 0.62 * noise(0.27 * along, 0.2 * worldY, 0.23 * side) + 0.20 * noise(1.3 * along, 0.7 * worldY, 0.8 * side) + 0.05 * noise(4.1 * along, worldY, 2.7 * side)
  # Ripples lean: long toward the wind, short away from it.
  let turn = 46.0 * (along + 0.42 * wander)
  let wave = sin(turn + 0.55 * sin(turn))
  let calm = (1.0 - varyingX) * (1.0 - 0.85 * varyingY) * (1.0 - varyingZ)
  let patchy = 0.35 + 0.65 * ease(-0.5, 0.35, noise(0.21 * along, 2.0, 0.17 * side))
  let ripple = near * calm * patchy * wave
  # Avalanches comb a slip face straight down its slope.
  let fall = noise(0.21 * worldX, 0.018 * worldY, 0.21 * worldZ) + 0.6 * noise(0.71 * worldX, 0.05 * worldY, 0.71 * worldZ)
  let combed = (1.0 - ease(0.05, 0.4, reach)) * varyingX * noise(2.6 * worldX, 0.22 * worldY, 2.6 * worldZ)
  let fine = 1.0 - ease(0.002, 0.008, reach)
  let grit = fine * noise(240.0 * worldX, 240.0 * worldY, 240.0 * worldZ)
  let clods = varyingZ * (1.0 - ease(0.03, 0.2, reach)) * (fbm(5.3 * worldX, 5.3 * worldY, 5.3 * worldZ) + 0.5 * noise(23.0 * worldX, 23.0 * worldY, 23.0 * worldZ))
  relief = 0.0034 * ripple + 0.0003 * grit + 0.006 * combed + 0.022 * clods
  let broad = noise(0.011 * worldX, 0.02 * worldY, 0.011 * worldZ) + 0.5 * noise(0.043 * worldX, 0.06 * worldY, 0.043 * worldZ)
  let far = ease(0.06, 0.6, reach) * calm * 0.05 * noise(0.9 * along, worldY, 0.25 * side)
  # From afar the ripples themselves are the roughness. Without this, sand toward a low sun shines like water.
  roughness = clamp(0.93 + 0.07 * ease(0.004, 0.05, reach), 0.0, 1.0)
  # Coarse pale grains ride the crests of ripples. Fresh sand is a shade darker.
  let tone = 1.0 + 0.08 * broad + 0.07 * varyingX * fall + 0.075 * ripple + 0.09 * grit + far + 0.05 * varyingY - varyingZ * (0.10 - 0.10 * clods)
  red = clamp(red * tone, 0.01, 0.8)
  green = clamp(green * tone * (1.0 - 0.03 * broad + 0.02 * varyingY), 0.01, 0.8)
  blue = clamp(blue * tone * (1.0 - 0.07 * broad + 0.05 * varyingY), 0.01, 0.8)

func duneSand*(tone = vec3(0.50, 0.225, 0.082); wind = 0'f32): Finish =
  ## Wind-blown sand with ripples up close, combed slip faces and packed ridges.
  ## Meshes from `duneMesh` and `duneWall` say where each one is.
  enamel(tone, 0, 0.93).withSurface(duneSurface, [wind, 0'f32, 0'f32, 0'f32])

type
  CrestLine* = object
    points*: seq[tuple[x, z, top: float32]]
    packed*: bool          ## Wind has packed the top hard enough to drive on.
    low, high: tuple[x, z: float32]
    peak: float32
  DuneField* = ref object
    lines*: seq[CrestLine]
    soft*: float32         ## How far a crest is rounded, in metres.
    seed*: uint32
    grain*: float32        ## Height of the wind's small unevenness in metres.
  DuneSpot* = object
    height*: float32       ## Sand surface in metres. Below zero there is no sand.
    slip*, packed*: float32
    toCrest*: tuple[x, z: float32]  ## Step to the crest this sand hangs from.
  Stir* = object
    ## What a disturbance does at one spot.
    lift*, churn*: float32
  SandStir* = proc(x, z: float32): Stir {.closure.}
  Slide* = object
    ## A slope that lets go. See `slideAt`.
    crest*: CrestLine      ## The crack runs along this line.
    toward*: float32       ## -1 when the face falls toward -Z, 1 toward +Z.
    fromX*, speed*: float32  ## Where the crack starts, and metres per second it runs both ways.
    depth*: float32        ## Thickness of the sheet that goes, in metres.
    pace*: float32         ## Top speed of the front in metres per second.
    seed*: uint32

func chanceAt(i, lane: int; seed: uint32): float32 =
  0.5'f32 + 0.5'f32 * valueNoise3(vec3(float32(i) * 7.37'f32 + 0.5'f32, float32(lane) * 3.19'f32 + 0.5'f32, 0.5), seed)

func crestLine*(points: seq[tuple[x, z, top: float32]]; packed = false): CrestLine =
  ## A ridge through points on the map, each with the height of the sand there.
  if points.len < 2: raise newException(ValueError, "A crest needs two points or more")
  result = CrestLine(points: points, packed: packed, low: (Inf.float32, Inf.float32), high: (-Inf.float32, -Inf.float32), peak: -Inf.float32)
  for p in points:
    result.low = (min(result.low.x, p.x), min(result.low.z, p.z))
    result.high = (max(result.high.x, p.x), max(result.high.z, p.z))
    result.peak = max(result.peak, p.top)

func crestAt(x, back, height: float32; seed: uint32; bend = 0.11'f32): tuple[x, z, top: float32] =
  let n = valueNoise3(vec3(x * 0.0021'f32, 1.3, 0.2), seed) + 0.4'f32 * valueNoise3(vec3(x * 0.0063'f32, 5.3, 0.2), seed)
  let m = valueNoise3(vec3(x * 0.0017'f32, 9.7, 0.4), seed) + 0.3'f32 * valueNoise3(vec3(x * 0.006'f32, 3.7, 0.4), seed)
  (x, back + height * (bend / spurFall) * n, height * clamp(0.90'f32 + 0.17'f32 * m, 0.6'f32, 1.06'f32))

func mainCrest*(height, across, back: float32; seed: uint32; bend = 0.11'f32): CrestLine =
  ## A long crest across X, `back` metres down +Z.
  var points: seq[tuple[x, z, top: float32]]
  for i in 0..160: points.add crestAt(across * (2 * i.float32 / 160 - 1), back, height, seed, bend)
  crestLine(points)

func spur(height, back, from1, share, lean, swing, phase, waves: float32; seed: uint32; packed: bool; bend: float32): CrestLine =
  let start = crestAt(from1, back, height, seed, bend)
  let reach = start.top / spurFall * share
  var points: seq[tuple[x, z, top: float32]]
  for k in 0..48:
    let t = k.float32 / 48
    points.add (from1 + lean * t + swing * sin(t * waves + phase) * t, start.z - reach * t, start.top - spurFall * reach * t)
  crestLine(points, packed)

func crests(height, across: float32; seed: uint32; climbAt = Inf.float32): seq[CrestLine] =
  ## A wall's main crest, then spurs that run down from it to the flat.
  let back = height / spurFall * 1.02'f32
  result.add mainCrest(height, across, back, seed)
  let gap = height * 1.15'f32
  for i in 0..int(2 * across / gap):
    let from1 = -across + gap * (i.float32 + 0.65'f32 * (chanceAt(i, 1, seed) - 0.5'f32))
    if abs(from1 - climbAt) < gap * 0.6'f32: continue
    # Some spurs reach the flat. Others die out on the face of the wall.
    result.add spur(height, back, from1, min(1'f32, 0.45'f32 + 0.85'f32 * chanceAt(i, 2, seed)),
      height * 0.5'f32 * (chanceAt(i, 3, seed) - 0.5'f32), height * 0.09'f32, 6 * chanceAt(i, 6, seed),
      4.5'f32 + 3 * chanceAt(i, 4, seed), seed, false, 0.11)
  if climbAt < Inf:
    result.add spur(height, back, climbAt, 1, height * 0.16'f32, height * 0.10'f32, 0.6, 6.2, seed, true, 0.11)

func spotAt*(field: DuneField; x, z: float32): DuneSpot =
  ## The sand at a point on the map.
  let soft = field.soft
  for line in field.lines:
    # Skip lines too low and far away to matter here.
    let bx = max(0'f32, max(line.low.x - x, x - line.high.x))
    let bz = max(0'f32, max(line.low.z - z, z - line.high.z))
    if line.peak - windward * (max(bx, bz) - soft) <= result.height: continue
    for i in 1..line.points.high:
      let a = line.points[i - 1]; let b = line.points[i]
      let ex = b.x - a.x; let ez = b.z - a.z
      let run = max(1e-3'f32, sqrt(ex * ex + ez * ez))
      let along = ((x - a.x) * ex + (z - a.z) * ez) / run
      let off = ((x - a.x) * ez - (z - a.z) * ex) / run
      if max(a.top, b.top) - windward * (max(abs(off), max(-along, along - run)) - soft) <= result.height: continue
      # Sand reaches a point from higher up a falling crest, not from the nearest spot on it.
      template source(slope: float32): float32 =
        let grade = clamp((a.top - b.top) / run, -0.95'f32 * slope, 0.95'f32 * slope)
        clamp(along - abs(off) * grade / sqrt(slope * slope - grade * grade), 0'f32, run)
      # Wind comes from +X, so faces that look toward -X are slip faces.
      let near = source(0.5'f32 * (windward + repose))
      let dx = x - a.x - ex * near / run; let dz = z - a.z - ez * near / run
      let lee = smoothstep(-0.55'f32, 0.55'f32, -dx / max(1e-3'f32, sqrt(dx * dx + dz * dz + soft * soft)))
      let slope = windward + (repose - windward) * lee
      let t = source(slope)
      let far = sqrt(off * off + (along - t) * (along - t))
      let h = a.top + (b.top - a.top) * t / run - slope * (sqrt(far * far + soft * soft) - soft)
      if h > result.height:
        let nearest = clamp(along, 0'f32, run)
        let hard = if line.packed: 1 - smoothstep(1.6'f32, 5.5'f32, abs(off)) else: 0'f32
        result = DuneSpot(height: h, slip: lee * smoothstep(soft * 0.5'f32, soft * 3, abs(off)), packed: hard,
          toCrest: (a.x + ex * nearest / run - x, a.z + ez * nearest / run - z))
  if result.height > 0 and field.grain > 0:
    # Even everywhere. If it followed the slip face or the ridge, their edges would step.
    result.height += min(1'f32, result.height / 8) * field.grain * (5 * fbm3(vec3(x * 0.010'f32, 3, z * 0.010'f32), 2, field.seed) +
      0.35'f32 * fbm3(vec3(x * 0.09'f32, 7, z * 0.05'f32), 2, field.seed + 5))
  if result.height <= 0: result.height = -1.5'f32

func heightAt*(field: DuneField; x, z: float32): float32 =
  ## Where wheels and feet stand.
  max(0'f32, field.spotAt(x, z).height)

func normalAt*(field: DuneField; x, z: float32; over = 1.2'f32): Vec3 =
  ## The ground's up direction, measured across `over` metres.
  let e = over * 0.5'f32
  unit(vec3(field.heightAt(x - e, z) - field.heightAt(x + e, z), over, field.heightAt(x, z - e) - field.heightAt(x, z + e)))

func standOn*(field: DuneField; x, z, heading: float32; over = 3'f32; sink = 0'f32): Pose =
  ## A pose that sits on the sand and leans with it. `heading` is the turn about Y
  ## from +Z in radians, `over` the length in metres of what stands there.
  let up = field.normalAt(x, z, over)
  let ahead = vec3(sin(heading), 0, cos(heading))
  let nose = unit(ahead - up * dot(ahead, up))
  let left = cross(up, nose)
  # A long body rests on the ground at its ends, so it bridges a sharp crest.
  let e = over * 0.35'f32
  let high = max(field.heightAt(x, z), 0.5'f32 * (field.heightAt(x + e * ahead[0], z + e * ahead[2]) + field.heightAt(x - e * ahead[0], z - e * ahead[2])))
  result = moveBy(x, high - sink, z)
  for k in 0..2:
    result.cols[0][k] = left[k]
    result.cols[1][k] = up[k]
    result.cols[2][k] = nose[k]

func alongCrest*(line: CrestLine; metres: float32): tuple[x, z, heading: float32] =
  ## A place on a crest that many metres from its first point, measured on the map,
  ## and the turn about Y that faces +Z down the line.
  var left = max(0'f32, metres)
  for i in 1..line.points.high:
    let a = line.points[i - 1]; let b = line.points[i]
    let run = hypot(b.x - a.x, b.z - a.z)
    if left <= run or i == line.points.high:
      let t = min(1'f32, left / max(1e-3'f32, run))
      return (a.x + (b.x - a.x) * t, a.z + (b.z - a.z) * t, arctan2(b.x - a.x, b.z - a.z))
    left -= run

func duneField*(height = 305'f32; across = 2600'f32; behind = [270'f32, 235, 215]; seed = 1'u32;
                climbAt = 0'f32): DuneField =
  ## A wall of dunes that starts near Z = 0 and climbs toward +Z, a packed ridge up
  ## it at `climbAt`, then a crest for each height in `behind`. The last one falls
  ## in one long clean face to flat ground. Pass Inf as `climbAt` for no ridge.
  if not (height in 5'f32..1000'f32 and across >= height):
    raise newException(ValueError, "Dunes need a height of 5 to 1000 metres and a half width no smaller")
  result = DuneField(soft: max(1.2'f32, height * 0.008'f32), seed: seed, grain: 0.22'f32)
  result.lines = crests(height, across, seed, climbAt)
  var back = height / spurFall * 1.02'f32
  var last = height
  for i, h in behind:
    if not (h in 5'f32..1000'f32): raise newException(ValueError, "Dunes need a height of 5 to 1000 metres")
    back += (last + h) * 0.62'f32
    last = h
    # The last face stays clean, so its crest bends less and carries no spurs.
    let clean = i == behind.high
    result.lines.add mainCrest(h, across, back, seed + uint32(11 * (i + 1)), (if clean: 0.05'f32 else: 0.13'f32))
    if not clean:
      for k in 0..int(2 * across / (h * 2.1'f32)):
        let from1 = -across + h * 2.1'f32 * (k.float32 + 0.7'f32 * chanceAt(k, 20 + i, seed))
        result.lines.add spur(h, back, from1, 0.30'f32 + 0.25'f32 * chanceAt(k, 30 + i, seed), h * 0.3'f32 * (chanceAt(k, 40 + i, seed) - 0.5'f32),
          h * 0.06'f32, 6 * chanceAt(k, 50 + i, seed), 5, seed + uint32(11 * (i + 1)), false, 0.13)

proc normals(m: Mesh) =
  var sum = newSeq[Vec3](m.vertices.len)
  for t in m.triangles:
    let a = m.vertices[t[0]].rawVec3
    let n = cross(m.vertices[t[1]].rawVec3 - a, m.vertices[t[2]].rawVec3 - a)
    for k in t: sum[k] = sum[k] + n
  m.normals.setLen(sum.len)
  for i, n in sum: m.normals[i] = Normal[Local](if dot(n, n) > 0: unit(n) else: vec3(0, 1, 0))

proc duneMesh*(field: DuneField; atX, atZ: float32; around = 900; inner = 0.4'f32; reach = 4200'f32): Mesh =
  ## The sand as seen from near (`atX`, `atZ`). Triangles are a few centimetres wide
  ## there and grow with distance, so one mesh serves a close-up and its horizon.
  ## Make it once per shot. Points near a crest move onto it, which keeps edges clean.
  if not (around in 24..4000 and inner > 0.01'f32 and reach > inner * 2):
    raise newException(ValueError, "A dune mesh needs 24 to 4000 steps around and a reach beyond its inner radius")
  let step = Turn / around.float32
  let grow = exp(step * 1.35'f32)
  let rings = int(ln(reach / inner) / ln(grow)) + 1
  result = Mesh()
  result.vertices = newSeqOfCap[Point[Local]](around * (rings + 1) + 1)
  proc put(m: Mesh; east, north, spacing: float32) =
    var s = field.spotAt(east, north)
    var spot = (east, north)
    let off = hypot(s.toCrest.x, s.toCrest.z)
    if s.height > 0 and off > 0 and off < 0.45'f32 * spacing and spacing > 0.5'f32 * field.soft:
      spot = (east + s.toCrest.x, north + s.toCrest.z)
      s = field.spotAt(spot[0], spot[1])
    m.vertices.add localPoint(spot[0], s.height, spot[1])
    m.varying.add vec3(s.slip, s.packed, 0)
    m.uv.add [0'f32, 0'f32]
  result.put(atX, atZ, inner)
  for r in 0..rings:
    let far = inner * pow(grow, r.float32)
    for i in 0..<around:
      let a = step * (i.float32 + 0.5'f32 * float32(r and 1))
      result.put(atX + far * sin(a), atZ + far * cos(a), far * step)
  template sandy(a, b, c: int32): bool =
    max(result.vertices[a].rawVec3[1], max(result.vertices[b].rawVec3[1], result.vertices[c].rawVec3[1])) > -1.4'f32
  template face(a, b, c: int32) =
    let u = result.vertices[b].rawVec3 - result.vertices[a].rawVec3
    let v = result.vertices[c].rawVec3 - result.vertices[a].rawVec3
    if sandy(a, b, c) and u[2] * v[0] - u[0] * v[2] > 1e-9'f32: result.triangles.add [a, b, c]
  for i in 0..<around: face(0'i32, int32(1 + i), int32(1 + (i + 1) mod around))
  for r in 0..<rings:
    for i in 0..<around:
      let j = (i + 1) mod around
      let a = int32(1 + r * around + i); let b = int32(1 + r * around + j)
      let c = int32(1 + (r + 1) * around + i); let d = int32(1 + (r + 1) * around + j)
      if (r and 1) == 0: (face(a, c, b); face(b, c, d))
      else: (face(a, c, d); face(a, d, b))
  result.normals()

type GroundHeight* = proc(x, z: float32): float32 {.closure.}
  ## Height of the ground in metres.

proc groundMesh*(height: GroundHeight; atX, atZ: float32; around = 720; inner = 0.3'f32; reach = 3000'f32;
                 packed = 0'f32): Mesh =
  ## Any ground you can write as a height, fine near (`atX`, `atZ`) and coarse far
  ## away, ready for `duneSand`. `packed` from 0 to 1 takes the wind's ripples out.
  if not (around in 24..4000 and inner > 0.01'f32 and reach > inner * 2 and packed in 0'f32..1'f32):
    raise newException(ValueError, "Ground needs 24 to 4000 steps around, a reach beyond its inner radius and packed in 0..1")
  let step = Turn / around.float32
  let grow = exp(step * 1.35'f32)
  let rings = int(ln(reach / inner) / ln(grow)) + 1
  result = Mesh()
  template put(east, north: float32) =
    result.vertices.add localPoint(east, height(east, north), north)
    result.varying.add vec3(0, packed, 0)
    result.uv.add [0'f32, 0'f32]
  put(atX, atZ)
  for r in 0..rings:
    let far = inner * pow(grow, r.float32)
    for i in 0..<around:
      let a = step * (i.float32 + 0.5'f32 * float32(r and 1))
      put(atX + far * sin(a), atZ + far * cos(a))
  for i in 0..<around: result.triangles.add [0'i32, int32(1 + i), int32(1 + (i + 1) mod around)]
  for r in 0..<rings:
    for i in 0..<around:
      let j = (i + 1) mod around
      let a = int32(1 + r * around + i); let b = int32(1 + r * around + j)
      let c = int32(1 + (r + 1) * around + i); let d = int32(1 + (r + 1) * around + j)
      if (r and 1) == 0: result.triangles.add [[a, c, b], [b, c, d]]
      else: result.triangles.add [[a, c, d], [a, d, b]]
  result.normals()

proc stirred*(calm: Mesh; stir: SandStir): Mesh =
  ## The same sand with a disturbance in it, such as `wakeStir` or `slideStir`. The
  ## calm mesh is left alone, so call this once per frame.
  result = Mesh(vertices: calm.vertices, normals: calm.normals, uv: calm.uv, varying: calm.varying, triangles: calm.triangles)
  var moved = newSeq[bool](calm.vertices.len)
  for i, v in calm.vertices:
    let p = v.rawVec3
    if p[1] < -1.4'f32: continue
    let s = stir(p[0], p[2])
    if s.lift == 0 and s.churn == 0: continue
    result.vertices[i] = localPoint(p[0], max(-0.5'f32, p[1] + s.lift), p[2])
    result.varying[i] = vec3(calm.varying[i][0], calm.varying[i][1] * (1 - s.churn), clamp(s.churn, 0'f32, 1'f32))
    moved[i] = true
  var sum = initTable[int32, Vec3]()
  for t in result.triangles:
    if not (moved[t[0]] or moved[t[1]] or moved[t[2]]): continue
    let a = result.vertices[t[0]].rawVec3
    let n = cross(result.vertices[t[1]].rawVec3 - a, result.vertices[t[2]].rawVec3 - a)
    for k in t:
      if moved[k]: sum.mgetOrPut(k, vec3(0, 0, 0)) = sum.getOrDefault(k) + n
  for k, n in sum: result.normals[k] = Normal[Local](unit(n))

func burrow*(x, z, headX, headZ, heading, size, height: float32; trail = 14'f32; seed = 1'u32): Stir =
  ## Something large swimming under the sand. A smooth bulge leads, facing `heading`
  ## as `alongCrest` gives it, and loose sand settles behind it over `trail` metres.
  let dx = x - headX; let dz = z - headZ
  let ahead = dx * sin(heading) + dz * cos(heading)
  let side = dx * cos(heading) - dz * sin(heading)
  if ahead > size * 3 or ahead < -trail - size * 2 or abs(side) > size * 3.2'f32: return
  let long = if ahead > 0: ahead / (size * 0.95'f32) else: ahead / (size * 1.7'f32)
  let dome = exp(-(long * long + (side / size) * (side / size)))
  let behind = smoothstep(0'f32, size, -ahead) * (1 - smoothstep(trail * 0.4'f32, trail, -ahead))
  let wide = side / (size * 0.75'f32)
  let sunk = behind * (0.20'f32 * exp(-((abs(wide) - 1.3'f32) * (abs(wide) - 1.3'f32)) * 3) - 0.26'f32 * exp(-wide * wide))
  let lumps = fbm3(vec3(x * 1.3'f32, 2, z * 1.3'f32), 3, seed)
  result.churn = clamp(1.1'f32 * behind * exp(-wide * wide * 0.6'f32) + 0.5'f32 * smoothstep(0.45'f32, 0.9'f32, dome), 0'f32, 1'f32)
  result.lift = height * (dome + sunk) + 0.10'f32 * height * lumps * result.churn

func slideOf*(field: DuneField; fromX = 0'f32; depth = 2.4'f32; pace = 17'f32; speed = 60'f32): Slide =
  ## The clean last face of a `duneField`, ready to let go.
  for i in countdown(field.lines.high, 0):
    if field.lines[i].points.len == 161:
      return Slide(crest: field.lines[i], toward: 1, fromX: fromX, speed: speed, depth: depth, pace: pace, seed: field.seed)
  raise newException(ValueError, "These dunes have no long crest to slide from")

func slideFront*(slide: Slide; x, seconds: float32): tuple[crestZ, crack, front, speed: float32] =
  ## Where the slide has got to in the column at `x`: the crest, then metres below it
  ## to the crack and to the front, and the front's speed. No slide yet has no front.
  let points = slide.crest.points
  let across = points[^1].x - points[0].x
  let at = clamp((x - points[0].x) / across * float32(points.high), 0'f32, float32(points.high) - 0.001'f32)
  let i = int(at)
  result.crestZ = points[i].z + (points[i + 1].z - points[i].z) * (at - i.float32)
  result.crack = 5 + 1.7'f32 * valueNoise3(vec3(x * 0.19'f32, 4, 0.5), slide.seed) + 0.5'f32 * valueNoise3(vec3(x * 0.9'f32, 8, 0.5), slide.seed)
  let since = seconds - abs(x - slide.fromX) / slide.speed
  if since <= 0: return
  # Gathers speed, then holds it.
  let run = slide.pace * (since - 1.6'f32 * (1 - exp(-since / 1.6'f32)))
  let tongue = 1 + 0.10'f32 * valueNoise3(vec3(x * 0.045'f32, 11, 0.5), slide.seed) + 0.05'f32 * valueNoise3(vec3(x * 0.17'f32, 13, 0.5), slide.seed)
  result.front = result.crack + 1.5'f32 + run * tongue
  result.speed = slide.pace * (1 - exp(-since / 1.6'f32))

func slideAt*(slide: Slide; x, z, seconds: float32): Stir =
  ## The slope `seconds` after the crack starts. A crack runs along the crest, a step
  ## opens under it, and the sheet goes down in tongues with a heap at their front.
  let f = slide.slideFront(x, seconds)
  let below = (z - f.crestZ) * slide.toward
  let down = below - f.crack
  if f.front <= 0 or down < -0.5'f32 or below > f.front + 12: return
  let gone1 = f.front - f.crack
  let nose = below - f.front
  let grown = min(1'f32, gone1 / 25)
  let gone = smoothstep(-0.5'f32, 0.9'f32, down) * (1 - smoothstep(-0.65'f32, -0.15'f32, nose / max(6'f32, gone1 * 0.35'f32)))
  let heap = grown * exp(-pow(nose / (if nose > 0: 3.4'f32 else: 15'f32), 2'f32))
  let moving = smoothstep(0'f32, 9'f32, down) * (1 - smoothstep(0'f32, 7'f32, nose))
  # Lumps ride down with the sheet, biggest near its front.
  let ride = below - f.front * 0.9'f32
  let big = fbm3(vec3(x * 0.16'f32, seconds * 0.30'f32, ride * 0.15'f32), 3, slide.seed)
  let small = fbm3(vec3(x * 0.8'f32, seconds * 0.8'f32, ride * 0.7'f32), 3, slide.seed + 3)
  let rough = moving * grown * (0.35'f32 + 0.65'f32 * exp(min(0'f32, nose) / 30))
  result.churn = clamp(smoothstep(-0.2'f32, 2'f32, down) * (1 - smoothstep(0'f32, 7'f32, nose)), 0'f32, 1'f32)
  result.lift = slide.depth * (-0.9'f32 * gone + 1.7'f32 * heap * (1 + 0.8'f32 * big) + rough * (0.55'f32 * big + 0.22'f32 * small))

proc slideDust*(field: DuneField; slide: Slide; seconds: float32): MistShape =
  ## Dust that boils up behind the front, for `light.air.shape`. Densest low down at
  ## the front, thinning uphill, `seconds` after the crack starts.
  result = proc(p: Point[World]): float32 =
    let v = p.rawVec3
    let f = slide.slideFront(v[0], seconds)
    if f.front <= 0: return 0
    let nose = (v[2] - f.crestZ) * slide.toward - f.front
    if nose > 9 or nose < -150: return 0
    let up = v[1] - field.heightAt(v[0], v[2])
    let grown = min(1'f32, (f.front - f.crack) / 50)
    # The cloud leans back: low at the front, tallest some way behind it.
    let tall = grown * (3 + 19 * smoothstep(9'f32, -45'f32, nose) * (0.45'f32 + 0.55'f32 * smoothstep(-150'f32, -40'f32, nose)))
    if up > tall * 1.7'f32 or up < -6: return 0
    let q = vec3(v[0] * 0.075'f32, v[1] * 0.075'f32 - seconds * 0.35'f32, (v[2] * slide.toward - f.front * 0.75'f32) * 0.075'f32)
    let billow = 0.5'f32 + 0.5'f32 * fbm3(q, 4, slide.seed + 9)
    let edge = up / max(0.5'f32, tall) + 0.9'f32 * (0.62'f32 - billow) * 2
    (1 - smoothstep(0.45'f32, 1.05'f32, edge)) * smoothstep(9'f32, -4'f32, nose) * smoothstep(-150'f32, -60'f32, nose)

proc duneWall*(height = 305'f32; across = 2600'f32; seed = 1'u32; detail = 1'f32): Mesh =
  ## The front of a `duneField` alone, as a backdrop seen from the flat before it.
  ## The flat ends near Z = 0 and the wall climbs toward +Z. `across` is half its width.
  if not (height in 5'f32..1000'f32 and across >= height and detail in 0.1'f32..4'f32):
    raise newException(ValueError, "A dune wall needs a height of 5 to 1000 metres, a half width no smaller, and detail in 0.1..4")
  let field = DuneField(lines: crests(height, across, seed), soft: height * 0.008'f32, seed: seed, grain: height * 0.0007'f32)
  let nx = int(700 * detail); let nz = int(260 * detail)
  let front = -height * 0.6'f32
  let deep = height * 4.2'f32
  result = Mesh()
  for j in 0..nz:
    for i in 0..nx:
      # Finer toward the middle, where the lens looks.
      let u = 2 * i.float32 / nx.float32 - 1
      let x = across * (0.45'f32 * u + 0.55'f32 * u * abs(u))
      let z = front + deep * j.float32 / nz.float32
      let p = field.spotAt(x, z)
      # Under the flat where there is no sand, so the two meet in a clean line.
      result.vertices.add localPoint(x, p.height, z)
      result.uv.add [u * 0.5'f32 + 0.5'f32, j.float32 / nz.float32]
      result.varying.add vec3(p.slip, 0, 0)
  for j in 0..<nz:
    for i in 0..<nx:
      let a = int32(j * (nx + 1) + i); let b = a + 1
      let d = a + int32(nx + 1); let c = d + 1
      let ya = result.vertices[a].rawVec3[1]; let yb = result.vertices[b].rawVec3[1]
      let yc = result.vertices[c].rawVec3[1]; let yd = result.vertices[d].rawVec3[1]
      if ya + yb + yc + yd <= -5.9'f32: continue
      # Split along the flatter diagonal, so crests stay sharp.
      if abs(ya - yc) < abs(yb - yd): result.triangles.add [[a, d, c], [a, c, b]]
      else: result.triangles.add [[a, d, b], [b, d, c]]
  result.normals()
