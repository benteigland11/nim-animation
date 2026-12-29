## Realism that scenes get without asking for it.
##
## `SceneStage` and `composeScene` call `liven` on every frame. A finish with one
## colour and one roughness over a whole object is the clearest sign of computer
## graphics, so each plain finish gets soft stains, handling marks and fine grain,
## different on every object. Anything with its own shader is left alone.
##
## `measureLook` reports what the camera sees: how much of the picture is still
## plain, and how evenly light reaches it. `auditScene` turns that into warnings.
import std/[algorithm, hashes, math, strutils, tables]
import ./[api, forms, studio, trace, surface, director]

type
  PlainPiece* = object
    name*: string
    share*: float32  ## Part of the visible surface, 0..1.
  LookMeasure* = object
    surface*: float32       ## Part of the frame that shows a surface rather than sky.
    plain*: float32         ## Part of the visible surface with a plain finish.
    plainPieces*: seq[PlainPiece]  ## Largest first.
    backdrop*: float32      ## Part of the frame with something upright, or higher than the lens, well behind the nearest things.
    openness*: float32      ## Mean share of the hemisphere that reaches the sky.
    keyToFill*: float32     ## Sun over sky irradiance at visible points. Infinite without fill.
    reach*: float32         ## Median distance from the lens to what it sees, metres.
    extent*: float32        ## Widest horizontal size of everything in the set, metres.
    sky*: float32           ## Part of the frame that shows sky.
    blankSky*: bool         ## The sky is a plain fade.
    farthest*: float32      ## Distance to the farthest thing seen, metres.
    farShare*: float32      ## Part of the frame beyond 150 metres.
    farClear*: float32      ## Mean share of light from beyond 150 metres that haze lets through.
    bareGround*: float32    ## Part of the frame taken by one flat ground piece, when nothing small lies on it.
    groundPiece*: string
    pathLit*, sunlit*: bool
  PictureMeasure* = object
    ## Read from a finished frame in display values, 0..1.
    blackFloor*: float32  ## Darkest 2 percent of the picture.
    nearWhite*: float32   ## Part of the picture close to blank white.
    chroma*: float32      ## Mean difference between the strongest and weakest channel.
    oneHue*: float32      ## 1 when every coloured pixel shares one hue.
  PieceNature* = enum
    bending  ## The mesh changes shape in the shot.
    solid
    ground   ## Solid, wide and low, like land or a floor slab.
  Steady* = Table[string, PieceNature]
  MeshProbe* = Table[string, Mesh]

# param0 separates objects. param1..3 turn local units into metres.
dualSurface everydaySurface:
  let px = x * param1 + param0
  let py = y * param2 + param0 * 0.37
  let pz = z * param3 - param0 * 0.61
  let broad = noise(1.7 * px, 1.7 * py, 1.7 * pz) + 0.5 * noise(4.6 * px, 4.6 * py, 4.6 * pz)
  let mottle = noise(21.0 * px, 21.0 * py, 21.0 * pz)
  let near = 1.0 - ease(0.0012, 0.005, pixelSpan)
  let grain = near * noise(190.0 * px, 190.0 * py, 190.0 * pz)
  let touch = ease(0.02, 0.62, noise(8.0 * px, 8.0 * py, 8.0 * pz) + 0.45 * noise(29.0 * px, 29.0 * py, 29.0 * pz))
  let shade = 1.0 + (0.085 * broad + 0.045 * mottle + 0.035 * grain) * (1.0 - 0.6 * metal)
  let soil = 0.030 * broad
  red = red * shade * (1.0 + soil)
  green = green * shade
  blue = blue * shade * (1.0 - soil)
  roughness = clamp(roughness + 0.13 * touch * (1.0 - roughness) + 0.05 * mottle * roughness + 0.03 * grain, 0.02, 1.0)
  coatRoughness = clamp(coatRoughness + 0.10 * touch + 0.015 * grain, 0.01, 1.0)

# Bare earth: damp and dry areas, thin growth, crumbs and small stones. Pale
# ground, like snow and salt, keeps its colour and gets only drifts.
dualSurface earthSurface:
  let px = x * param1 + param0
  let py = y * param2
  let pz = z * param3 - param0 * 0.61
  let wide = noise(0.021 * px, 0.05 * py, 0.021 * pz) + 0.55 * noise(0.083 * px, 0.1 * py, 0.083 * pz)
  let patchy = noise(0.31 * px, 0.31 * py, 0.31 * pz) + 0.6 * noise(1.13 * px, 1.13 * py, 1.13 * pz)
  let clods = (1.0 - ease(0.04, 0.16, pixelSpan)) * (noise(4.3 * px, 4.3 * py, 4.3 * pz) + 0.7 * noise(11.0 * px, 11.0 * py, 11.0 * pz))
  let near = 1.0 - ease(0.004, 0.02, pixelSpan)
  let crumbs = near * (noise(41.0 * px, 41.0 * py, 41.0 * pz) + 0.6 * noise(97.0 * px, 97.0 * py, 97.0 * pz))
  let chips = near * ease(0.50, 0.66, noise(43.0 * px + 3.0, 43.0 * py, 43.0 * pz)) * ease(-0.2, 0.7, patchy)
  let pale = ease(0.30, 0.50, (red + green + blue) / 3.0)
  let growth = (1.0 - pale) * ease(0.0, 1.15, wide + 0.55 * patchy + 0.55 * noise(2.9 * px, 2.9 * py, 2.9 * pz) + 0.22 * clods)
  let damp = (1.0 - pale) * ease(0.15, 0.85, 0.55 * patchy - 0.8 * wide + 0.15 * clods)
  let amount = 1.0 - 0.7 * pale
  let shade = 1.0 + amount * (0.14 * patchy + 0.15 * clods + 0.17 * crumbs) - 0.36 * damp + 0.05 * pale * wide
  red = max(0.002, red * shade * (1.0 - 0.40 * growth) + amount * 0.050 * chips)
  green = max(0.002, green * shade * (1.0 - 0.20 * growth) + amount * 0.047 * chips)
  blue = max(0.002, blue * shade * (1.0 - 0.45 * growth) + amount * 0.042 * chips)
  roughness = clamp(roughness - 0.22 * damp + 0.05 * crumbs, 0.35, 1.0)

# Cloth follows its UVs, so the weave moves with the body. param1 and param2 are
# the panel's width and length in metres.
dualSurface twillSurface:
  let across = u * param1
  let down = v * param2
  let near = 1.0 - ease(0.0005, 0.0016, pixelSpan)
  let twill = near * sin(5200.0 * (across + 0.62 * down))
  let yarn = noise(1400.0 * across, 90.0 * down, param0) + noise(120.0 * across, 1100.0 * down, param0 + 5.0)
  let worn = noise(9.0 * across, 5.0 * down, param0 + 11.0) + 0.5 * noise(27.0 * across, 21.0 * down, param0)
  let lint = ease(0.55, 0.9, noise(310.0 * across, 310.0 * down, param0 + 3.0)) * (1.0 - ease(0.0006, 0.002, pixelSpan))
  let shade = 1.0 + 0.16 * twill + 0.10 * yarn + 0.17 * worn
  red = red * shade + 0.020 * lint
  green = green * shade + 0.020 * lint
  blue = blue * shade + 0.020 * lint
  roughness = clamp(roughness + 0.07 * worn + 0.10, 0.45, 1.0)

func isPlain*(f: Finish): bool =
  ## One colour and one roughness everywhere, with nothing to break it up.
  f.shader == nil and f.pigment == nil and f.dermis == nil and
    f.program.host == nil and f.hitProgram.host == nil

func isSource(f: Finish): bool =
  max(f.glow[0], max(f.glow[1], f.glow[2])) > 0 or f.emitterDischarge or f.emitterKelvin > 0

func isPolished(f: Finish): bool = f.metal > 0.6'f32 and f.roughness < 0.12'f32
  ## Mirrors and bright chrome. Smears on them read as stains, not wear.

func canLiven*(f: Finish): bool =
  ## Lights, flags, glass, mirrors, skin, sheen cloth and thin layers keep their finish.
  f.isPlain and not f.isSource and f.refract <= 0.05'f32 and f.transmission == 0 and
    f.sheen == 0 and f.melanin == 0 and f.hemoglobin == 0 and f.sunScatter == 0 and
    max(f.base[0], max(f.base[1], f.base[2])) > 0 and
    not f.isPolished and
    f.params == [0'f32, 0'f32, 0'f32, 0'f32]

func everyday*(f: Finish; name = ""; size = vec3(1, 1, 1)): Finish =
  ## Stains, handling marks and grain for a plain finish. `name` picks the
  ## pattern, so repeated objects differ. `size` is metres per local unit.
  if not f.canLiven: return f
  let seed = float32(cast[uint](hash(name)) mod 4096'u) * 0.173'f32
  f.withSurface(everydaySurface, [seed, size[0], size[1], size[2]])

func everydayCloth*(f: Finish; name = ""; width = 0.52'f32; length = 0.95'f32): Finish =
  ## Twill, slubs, wear and lint for plain cloth with UVs across a panel of
  ## `width` by `length` metres. Safe on a mesh that bends.
  if not f.isPlain or f.isSource or f.transmission != 0 or f.refract > 0.05'f32: return f
  var base = f
  base.sheen = 0
  base.metal = 0
  let seed = float32(cast[uint](hash(name)) mod 1024'u) * 0.173'f32
  base.withSurface(twillSurface, [seed, width, length, 0'f32])

func onGround*(f: Finish; name = ""; size = vec3(1, 1, 1)): Finish =
  ## Earth for a plain finish on land. See `everyday`.
  if not f.canLiven: return f
  let seed = float32(cast[uint](hash(name)) mod 512'u) * 0.173'f32
  f.withSurface(earthSurface, [seed, size[0], size[1], size[2]])

func metresPerUnit(m: Affine[Local, World]): Vec3 =
  for k in 0..2: result[k] = length(vec3(m.cols[k][0], m.cols[k][1], m.cols[k][2]))

func sameShape(a, b: Mesh): bool =
  if a == b: return true
  if a == nil or b == nil or a.vertices.len != b.vertices.len: return false
  let n = a.vertices.len
  if n == 0: return true
  for i in 0..min(n - 1, 95):
    let k = if n <= 96: i else: i * (n - 1) div 95
    if a.vertices[k].rawVec3 != b.vertices[k].rawVec3: return false
  true

func worldSize(p: Piece): Vec3 =
  var low = vec3(Inf, Inf, Inf)
  var high = vec3(-Inf, -Inf, -Inf)
  let step = max(1, p.mesh.vertices.len div 256)
  for i in countup(0, p.mesh.vertices.high, step):
    let v = apply(p.toWorld, p.mesh.vertices[i]).rawVec3
    for k in 0..2:
      low[k] = min(low[k], v[k])
      high[k] = max(high[k], v[k])
  if low[0] <= high[0]: result = high - low

func isGround(p: Piece): bool =
  ## At least 25 metres both ways, and much wider than tall.
  let s = p.worldSize
  min(s[0], s[2]) >= 25 and s[1] < 0.35'f32 * min(s[0], s[2])

proc observe*(steady: var Steady; first: var MeshProbe; art: Sculpture) =
  ## Compare meshes at several times in a shot. A pattern fixed in space would
  ## slide over cloth and bodies, whose meshes are rebuilt as they move.
  for p in art.pieces:
    if not p.finish.canLiven or p.mesh == nil or p.mesh.triangles.len == 0: continue
    let name = string(p.id)
    if name notin first:
      first[name] = p.mesh
      steady[name] = if p.isGround: ground else: solid
    elif not sameShape(first[name], p.mesh):
      steady[name] = bending

proc steadyOver*(authored: Composition; start, past: Tick): Steady =
  ## Find the meshes that hold still in a shot, at fixed times, so every frame and
  ## every render process agrees. `past` is the next cut, or zero.
  let first = int64(start)
  var times = @[first, first + 2000, first + 24000, first + 72000]
  if int64(past) > first: times.add [(first + int64(past)) div 2, int64(past) - 1]
  var probe: MeshProbe
  for t in times:
    if int64(past) > first and t >= int64(past): continue
    # A film may end before the later samples.
    try: result.observe(probe, authored(Tick(t)).art)
    except CatchableError: discard

func keptPlain(name: string; keep: openArray[string]): bool =
  for prefix in keep:
    if name.startsWith(prefix) or name.startsWith("/" & prefix): return true

proc liven*(art: var Sculpture; steady: Steady; keep: openArray[string] = []) =
  ## Give every plain finish that can take it an everyday surface.
  for p in art.pieces.mitems:
    let name = string(p.id)
    if not p.finish.canLiven or name.keptPlain(keep): continue
    case steady.getOrDefault(name)
    of bending: discard
    of solid: p.finish = p.finish.everyday(name, p.toWorld.metresPerUnit)
    of ground: p.finish = p.finish.onGround(name, p.toWorld.metresPerUnit)

func luminance(c: Vec3): float32 = 0.2126'f32 * c[0] + 0.7152'f32 * c[1] + 0.0722'f32 * c[2]

func isBroad(p: Piece): bool =
  let s = p.worldSize
  min(s[0], s[2]) >= 12
func isLitter(p: Piece): bool =
  ## Small things, or many small things in one mesh, lying about.
  let s = p.worldSize
  let name = string(p.id)
  max(s[0], s[2]) < 0.6'f32 or name.contains("/stones") or name.contains("/weeds") or name.contains("/straw") or
    name.contains("litter") or name.contains("grass") or name.contains("pebble")

proc clearness(light: Studio; eye: Point[World]; d: Vec3; distance: float32): float32 =
  ## Share of green light that haze lets through along unit `d`.
  if light.openAir.hazy:
    # A white surface against black air shows what is left.
    var a = light.openAir
    a.fade = true
    a.horizon = vec3(0, 0, 0)
    a.zenith = vec3(0, 0, 0)
    a.hazed(vec3(1, 1, 1), nil, eye, d, distance, light.hazeStart, Tick(0))[1]
  else: exp(-light.extinction[1] * max(0'f32, distance - light.hazeStart))

proc measureLook*(ex: Exposure; aspect = 16'f32 / 9'f32; columns = 48; rays = 24): LookMeasure =
  ## Cast a coarse grid through the lens, then `rays` around each visible point.
  if columns < 4 or rays < 4 or not (aspect > 0 and isFinite(aspect)):
    raise newException(ValueError, "Expected at least 4 columns, 4 rays and a positive aspect")
  result.pathLit = ex.light.useMeshLights
  if ex.art.pieces.len == 0: return
  let basis = cameraBasis(ex.art.camera)
  if basis.issues.len > 0: return
  let eye = ex.art.camera.eye.rawVec3
  let ahead = basis.value.forward.rawVec3
  let right = basis.value.right.rawVec3
  let up = basis.value.correctedUp.rawVec3
  let scale = tan(ex.art.camera.vfovRad * 0.5'f32)
  let rows = max(3, int(round(columns.float32 / aspect)))
  let sun = luminance(ex.light.sun.energy)
  result.sunlit = ex.light.sun.solidAngle > 0 and sun > 1e-4'f32
  var world = build(ex.art)
  defer: world.close()
  var seen = initCountTable[int]()
  var depths, upright: seq[float32]
  var open, fill: float64
  var probes, hits, beyond, misses, level, litter = 0
  var clear: float64
  var floors = initCountTable[int]()
  for row in 0..<rows:
    for col in 0..<columns:
      let sx = (2 * (col.float32 + 0.5'f32) / columns.float32 - 1) * scale * aspect
      let sy = (1 - 2 * (row.float32 + 0.5'f32) / rows.float32) * scale
      let h = trace(addr world, eye, unit(ahead + right * sx + up * sy), 0.001, 1e6)
      if h.piece < 0: inc misses
      if h.piece < 0 or ex.art.pieces[h.piece].finish.isSource: continue
      result.farthest = max(result.farthest, h.dist)
      if h.dist > 150:
        inc beyond
        let d = unit(ahead + right * sx + up * sy)
        clear += ex.light.clearness(Point[World](eye), d, h.dist)
      if h.pos[1] < eye[1] and h.dist < 60:
        if h.geomNormal[1] > 0.96'f32 and ex.art.pieces[h.piece].isBroad:
          inc level
          floors.inc h.piece
        elif ex.art.pieces[h.piece].isLitter: inc litter
      inc hits
      seen.inc h.piece
      depths.add h.dist
      if abs(h.geomNormal[1]) < 0.75'f32 or h.pos[1] > eye[1]: upright.add h.dist
      if (row + col) mod 2 != 0: continue
      inc probes
      let n = h.geomNormal
      let side = unit(cross(if abs(n[0]) < 0.9'f32: vec3(1, 0, 0) else: vec3(0, 1, 0), n))
      let over = cross(n, side)
      let start = h.pos + n * max(1e-4'f32, h.dist * 1e-5'f32)
      for i in 0..<rays:
        let r2 = (i.float32 + 0.5'f32) / rays.float32
        let turn = float32(i) * 2.3999632'f32 + float32(row * 31 + col * 17)
        let r = sqrt(r2)
        let d = side * (r * cos(turn)) + over * (r * sin(turn)) + n * sqrt(1 - r2)
        if world.addr.blocked(start, d, 1e6): continue
        open += 1
        if ex.light.environment != nil:
          fill += luminance(ex.light.skyAt(Point[World](start), Direction[World](d), ex.art.tick))
  var low = vec3(Inf, Inf, Inf)
  var high = vec3(-Inf, -Inf, -Inf)
  for p in ex.art.pieces:
    if p.mesh == nil or p.finish.isSource: continue
    let step = max(1, p.mesh.vertices.len div 64)
    for i in countup(0, p.mesh.vertices.high, step):
      let v = apply(p.toWorld, p.mesh.vertices[i]).rawVec3
      for k in 0..2:
        low[k] = min(low[k], v[k])
        high[k] = max(high[k], v[k])
  result.extent = max(high[0] - low[0], high[2] - low[2])
  let cells = float32(rows * columns)
  result.surface = hits.float32 / cells
  result.sky = misses.float32 / cells
  result.blankSky = ex.light.openAir.cover <= 0 and (ex.light.openAir.fade or ex.light.environment.isBlankSky(ex.art.tick))
  result.farShare = beyond.float32 / cells
  if beyond > 0: result.farClear = float32(clear / beyond.float64)
  if floors.len > 0 and litter == 0:
    let (piece, count) = floors.largest
    let finish = ex.art.pieces[piece].finish
    result.groundPiece = string(ex.art.pieces[piece].id)
    # Paving and terrain materials bring their own cracks, stones and growth.
    if finish.isPlain or finish.program.host == earthSurface.host or finish.program.host == everydaySurface.host:
      result.bareGround = count.float32 / cells
  if hits == 0: return
  depths.sort()
  result.reach = depths[depths.len div 2]
  let near = depths[depths.len div 10]
  for d in upright:
    if d > 2 * near: result.backdrop += 1 / float32(rows * columns)
  for piece, count in seen:
    let finish = ex.art.pieces[piece].finish
    if not finish.isPlain or finish.isPolished or finish.refract > 0.05'f32: continue
    let share = count.float32 / hits.float32
    result.plain += share
    result.plainPieces.add PlainPiece(name: string(ex.art.pieces[piece].id), share: share)
  result.plainPieces.sort(proc(a, b: PlainPiece): int =
    (if a.share != b.share: cmp(b.share, a.share) else: cmp(a.name, b.name)))
  if probes > 0:
    result.openness = float32(open / float64(probes * rays))
    let sky = float32(fill * PI / float64(probes * rays))
    result.keyToFill = if not result.sunlit: 0'f32 elif sky > 1e-6'f32: sun / sky else: Inf.float32

proc measurePicture*(image: Image): PictureMeasure =
  ## Tone and colour of a finished frame, whatever made it.
  let count = image.rgba.len
  if count == 0: raise newException(ValueError, "Expected a rendered frame")
  func display(c: float32): float32 =
    let v = clamp(c, 0'f32, 1'f32)
    if v <= 0.0031308'f32: 12.92'f32 * v else: 1.055'f32 * pow(v, 1 / 2.4'f32) - 0.055'f32
  let step = max(1, count div 60000)
  var levels: seq[float32]
  var chroma, weight, re, im: float64
  for i in countup(0, count - 1, step):
    let p = image.rgba[i]
    let c = vec3(display(p[0]), display(p[1]), display(p[2]))
    levels.add luminance(c)
    let spread = max(c[0], max(c[1], c[2])) - min(c[0], min(c[1], c[2]))
    chroma += spread
    if spread > 0.04'f32:
      let hue = arctan2(sqrt(3'f32) * (c[1] - c[2]), 2 * c[0] - c[1] - c[2])
      weight += spread
      re += spread * cos(hue)
      im += spread * sin(hue)
  levels.sort()
  let n = levels.len
  result.blackFloor = levels[n div 50]
  var white = 0
  for v in levels:
    if v > 0.86'f32: inc white
  result.nearWhite = white.float32 / n.float32
  result.chroma = float32(chroma / n.float64)
  result.oneHue = if weight > 0: float32(sqrt(re * re + im * im) / weight) else: 0'f32
