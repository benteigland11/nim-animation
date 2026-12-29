## Hard-Surface Mechanical Craft Primitives & Detail Operators (`sculpt/mech_kit`).
##
## Import: `import sculpt/mech_kit`
##
## Reusable Breakwater-grade mechanical primitives (zero magic floats):
## - `assemblyPlate(bevel = 0.048)`: normalized `[-0.5, 0.5]` beveled stock for `coachPaint`/`chippedPaint`
## - `CaseworkKind` (`ckPlate`, `ckFairing`, `ckCowl`, `ckShield`, `ckCasque`) + `caseworkMesh(kind)` + `emitCasework(...)`:
##   pre-normalized pressed curved armor shells with rolled bevels & crowned spines
## - `emitDial(...)`: chamfered cylindrical dial/boss along local `+Z`
## - `emitBeam(...)`: beveled structural beam spanning any two moving sockets via `strutFrame`
## - `layeredStack(art, mount, name, basePose, radius, height, boltCount, primary, metal, bolt)`
## - `hydraulicRam(art, mount, name, anchorA, anchorB, boreRadius, rodRadius, glandCount, withSpring, springCoils, barrel, chrome, gland)`
## - `clippedDecalMesh(rectMin, rectMax, stripePoly, thickness, normalOffset)` / `emitClippedDecal(...)`
## - `angledStripePoly(centerU, centerV, halfLength, halfWidth, angleDeg)`
##
## Declarative Detail Distribution (`detailPass art, mount:`):
## - `boltRow name, startPt, endPt, normal, count, radius, height, finish`
## - `boltRing name, center, normal, ringRadius, count, boltRadius, boltHeight, finish`
## - `louvreBank name, facePose, width, height, slatCount, slatAngleDeg, depth, finish`
## - `ribArray name, facePose, span, height, ribCount, thickness, depth, finish`
## - `pipingRun name, points, radius, finish`
## - `casework name, kind, pose, scale, finish` / `dial name, pose, radius, height, finish` / `beam name, a, b, width, height, finish`
## - `clippedDecal` / `layeredStack` / `hydraulicRam`
##
## Quick example:
##   import sculpt/mech_kit
##   let plate = assemblyPlate()
##   let paint = enamel(vec3(0.22, 0.03, 0.02), metal = 0.24, roughness = 0.21, coat = 0.95).coachPaint
##   let steel = enamel(vec3(0.48, 0.50, 0.52), metal = 0.95, roughness = 0.18).brushedStock
##   art.put(root(), "door", plate, paint, moveBy(0, 0.6, 0) * stretch(0.8, 0.5, 0.04))
##   detailPass art, root():
##     boltRow "seam", vec3(-0.35, 0.82, 0.02), vec3(0.35, 0.82, 0.02), vec3(0, 0, 1), 6, 0.008, 0.005, steel
##     hydraulicRam "ram", vec3(-0.3, 0.2, 0), vec3(0.3, 0.7, 0), withSpring = true
import std/[macros, math]
import ./[api, forms, asset_craft, landinggear, industrial]
import ../../cg/modeling_moulding_profile_nim/src/moulding_profile_lib as mp

export api, forms, landinggear, industrial
export asset_craft except Vec3f

# ---------------------------------------------------------------------------
# Default Mechanical Finishes & Rigid Frame Helpers
# ---------------------------------------------------------------------------
func defaultMechPrimaryFinish*(): Finish =
  enamel(vec3(0.20'f32, 0.025'f32, 0.015'f32), metal = 0.24'f32, roughness = 0.22'f32,
         coat = 0.92'f32, coatRoughness = 0.10'f32).coachPaint

func defaultMechMetalFinish*(): Finish =
  enamel(vec3(0.26'f32, 0.30'f32, 0.33'f32), metal = 0.94'f32, roughness = 0.20'f32).brushedStock

func defaultMechChromeFinish*(): Finish =
  enamel(vec3(0.72'f32, 0.74'f32, 0.75'f32), metal = 0.98'f32, roughness = 0.11'f32)

func defaultMechBrassFinish*(): Finish =
  enamel(vec3(0.56'f32, 0.31'f32, 0.11'f32), metal = 0.95'f32, roughness = 0.19'f32).brushedStock

func mechAlignYFrame(origin, dir: Vec3): Pose =
  ## Right-handed orthonormal rigid frame with local `+Y` aligned to `unit(dir)`.
  let y = unit(dir)
  let hint = if abs(y[2]) < 0.95'f32: vec3(0'f32, 0'f32, 1'f32) else: vec3(1'f32, 0'f32, 0'f32)
  let x = unit(cross(y, hint))
  let z = cross(x, y)
  result = moveBy(origin[0], origin[1], origin[2])
  for j in 0 .. 2:
    result.cols[0][j] = x[j]
    result.cols[1][j] = y[j]
    result.cols[2][j] = z[j]

# ---------------------------------------------------------------------------
# 1. Normalized Beveled Stock Plate (`assemblyPlate`) & Pressed-Shell Craft Foundry
# ---------------------------------------------------------------------------
type
  CaseworkKind* = enum
    ckPlate
    ckFairing
    ckCowl
    ckShield
    ckCasque

proc assemblyPlate*(bevel = 0.048'f32, segments = 1): Mesh =
  ## Pre-normalized `[-0.5, 0.5]^3` beveled stock mesh so `coachPaint` and
  ## `chippedPaint` edge wear work automatically under arbitrary non-uniform `stretch(w, h, d)`.
  if not isFinite(bevel) or bevel < 0'f32 or bevel >= 0.49'f32:
    raise newException(ValueError, "assemblyPlate requires finite bevel in [0, 0.49)")
  blockMesh(vec3(1'f32, 1'f32, 1'f32), metres(bevel), segments = max(1, segments))

proc caseworkMesh*(kind: CaseworkKind): Mesh =
  ## Pre-normalized `[-0.5, 0.5]^3` pressed-shell & chamfered-plate armor stock
  ## promoted from Breakwater's foundry (`ckPlate`, `ckFairing`, `ckCowl`, `ckShield`, `ckCasque`).
  ## Gives hero robots, vehicles, machines, and props curved rolled bevels and crowned spines
  ## under arbitrary `stretch(w, h, d)` while preserving `coachPaint` / `chippedPaint` edge wear.
  case kind
  of ckPlate:
    result = extrude(@[
      [-0.5'f32, -0.34'f32], [-0.38'f32, -0.5'f32], [ 0.38'f32, -0.5'f32], [ 0.5'f32, -0.34'f32],
      [ 0.5'f32,  0.34'f32], [ 0.38'f32,  0.5'f32], [-0.38'f32,  0.5'f32], [-0.5'f32,  0.34'f32]
    ], metres(1'f32))
    for i in 0 ..< result.vertices.len:
      let p = result.vertices[i].rawVec3
      result.vertices[i] = localPoint(p[0], p[1], p[2] - 0.5'f32)
    result.validate()
  of ckFairing:
    result = pressedShell(pressProfile(0.69'f32, 0.66'f32, 0.68'f32, 0.18'f32, 0.16'f32))
  of ckCowl:
    result = pressedShell(pressProfile(0.81'f32, 0.95'f32, 0.42'f32, 0.09'f32, 0.07'f32))
  of ckShield:
    result = pressedShell(pressProfile(0.55'f32, 0.93'f32, 0.47'f32, 0.13'f32, 0.17'f32))
  of ckCasque:
    result = pressedShell(pressProfile(0.48'f32, 0.94'f32, 0.61'f32, 0.17'f32, 0.27'f32))

proc emitCasework*(art: var Sculpture, mount: Mount, name: string, kind: CaseworkKind,
                   pose: Pose, scale: Vec3, finish: Finish) =
  ## Emit a pre-normalized curved casework shell (`ckPlate`, `ckFairing`, `ckCowl`, `ckShield`,
  ## or `ckCasque`) scaled to `scale` metres at `pose`.
  if name.len == 0 or '/' in name:
    raise newException(ValueError, "emitCasework requires a valid non-empty name without '/'")
  if not isFinite(scale) or scale[0] <= 0'f32 or scale[1] <= 0'f32 or scale[2] <= 0'f32:
    raise newException(ValueError, "emitCasework requires positive finite scale components")
  art.put(mount, name, caseworkMesh(kind), finish,
          pose * stretch(scale[0], scale[1], scale[2]))

proc emitDial*(art: var Sculpture, mount: Mount, name: string, pose: Pose,
               radius, height: float32, finish: Finish) =
  ## Emit a chamfered cylindrical dial / machined drum of radius `radius` and axial thickness
  ## `height` centered at `pose`, projecting along local `+Z` (matching `layeredStack`).
  if name.len == 0 or '/' in name:
    raise newException(ValueError, "emitDial requires a valid non-empty name without '/'")
  if not isFinite(radius) or radius <= 0'f32 or not isFinite(height) or height <= 0'f32:
    raise newException(ValueError, "emitDial requires positive finite radius and height")
  let drum = revolve(@[
    (0.0'f32, -0.5'f32), (0.9'f32, -0.5'f32), (1.0'f32, -0.44'f32),
    (1.0'f32,  0.44'f32), (0.9'f32,  0.5'f32), (0.0'f32,  0.5'f32)
  ], 24)
  art.put(mount, name, drum, finish,
          pose * pitch(radians(float32(PI) * 0.5'f32)) * stretch(radius, height, radius))

proc emitBeam*(art: var Sculpture, mount: Mount, name: string, a, b: Vec3,
               width, height: float32, finish: Finish) =
  ## Emit a beveled structural beam spanning exact moving sockets `a -> b` via `strutFrame`,
  ## with cross-section `width x height` perpendicular to the span axis.
  if name.len == 0 or '/' in name:
    raise newException(ValueError, "emitBeam requires a valid non-empty name without '/'")
  if not isFinite(a) or not isFinite(b):
    raise newException(ValueError, "emitBeam socket positions must be finite")
  if length(b - a) <= 1e-4'f32:
    raise newException(ValueError, "emitBeam sockets must be distinct (span > 1e-4 m)")
  if not isFinite(width) or width <= 0'f32 or not isFinite(height) or height <= 0'f32:
    raise newException(ValueError, "emitBeam requires positive finite width and height")
  let stock = assemblyPlate(bevel = 0.048'f32, segments = 1)
  art.put(mount, name, stock, finish,
          strutFrame(a, b) * moveBy(0'f32, 0.5'f32, 0'f32) * stretch(width, 1'f32, height))

# ---------------------------------------------------------------------------
# 2. Concentric Stepped Mechanical Boss / Bearing Race (`layeredStack`)
# ---------------------------------------------------------------------------
proc layeredStack*(art: var Sculpture, mount: Mount, name: string,
                   basePose: Pose, radius, height: float32,
                   boltCount = 8,
                   primaryFinish = defaultMechPrimaryFinish(),
                   metalFinish = defaultMechMetalFinish(),
                   boltFinish = defaultMechChromeFinish()) =
  ## Concentric stepped boss/flange/bezel rings + radial hex bolt ring + catch tabs
  ## stacked along local `+Z` from `z = 0` to `z = height` (lifted from Breakwater `hardware.nim`).
  if name.len == 0 or '/' in name:
    raise newException(ValueError, "layeredStack requires a valid non-empty name without '/'")
  if not isFinite(radius) or radius <= 0'f32 or not isFinite(height) or height <= 0'f32:
    raise newException(ValueError, "layeredStack requires finite positive radius and height")
  if boltCount < 0 or boltCount > 64:
    raise newException(ValueError, "layeredStack boltCount must be in 0..64")

  let stackMount = mount.child(name, basePose)
  let rotZ = pitch(radians(float32(PI) * 0.5'f32))

  # Stepped concentric cylindrical drums & machined retaining hoops along +Z
  let baseH = height * 0.44'f32
  art.put(stackMount, "base_flange",
          cylinderMesh(radius, baseH, sides = 28),
          metalFinish, moveBy(0'f32, 0'f32, baseH * 0.5'f32) * rotZ)

  let midR = radius * 0.91'f32
  let midH = height * 0.30'f32
  art.put(stackMount, "mid_housing",
          cylinderMesh(midR, midH, sides = 28),
          primaryFinish, moveBy(0'f32, 0'f32, height * 0.48'f32) * rotZ)

  let outerRingR = radius * 0.82'f32
  let outerTube = clamp(min(radius * 0.042'f32, height * 0.14'f32), 0.0008'f32, outerRingR * 0.45'f32)
  art.put(stackMount, "outer_bezel",
          torus(outerRingR, outerTube, sides = 36, slices = 8),
          boltFinish, moveBy(0'f32, 0'f32, height * 0.68'f32) * rotZ)

  let sealR = radius * 0.59'f32
  let sealH = height * 0.20'f32
  art.put(stackMount, "seal_seat",
          cylinderMesh(sealR, sealH, sides = 24),
          metalFinish, moveBy(0'f32, 0'f32, height * 0.72'f32) * rotZ)

  let innerRingR = radius * 0.51'f32
  let innerTube = clamp(min(radius * 0.036'f32, height * 0.12'f32), 0.0007'f32, innerRingR * 0.45'f32)
  art.put(stackMount, "inner_bezel",
          torus(innerRingR, innerTube, sides = 32, slices = 8),
          boltFinish, moveBy(0'f32, 0'f32, height * 0.84'f32) * rotZ)

  let capR = radius * 0.34'f32
  let capH = height * 0.28'f32
  art.put(stackMount, "center_cap",
          cylinderMesh(capR, capH, sides = 24),
          primaryFinish, moveBy(0'f32, 0'f32, height * 0.86'f32) * rotZ)

  # Radial hex bolt ring & peripheral catch tabs
  if boltCount > 0:
    let boltFlat = clamp(radius * 0.115'f32, 0.004'f32, radius * 0.24'f32)
    let boltHeadH = clamp(height * 0.12'f32, 0.0025'f32, height * 0.24'f32)
    let boltMesh = hexBoltMesh(
      acrossFlats = boltFlat,
      headHeight = boltHeadH,
      washerRadius = boltFlat * 0.72'f32,
      washerHeight = boltHeadH * 0.28'f32,
      shankDepth = boltHeadH * 0.40'f32)
    let boltRingR = radius * 0.69'f32
    let tabW = clamp(radius * 0.34'f32 / max(1'f32, float32(boltCount) / 8'f32),
                     radius * 0.08'f32, radius * 0.34'f32)
    let tabH = max(radius * 0.085'f32, 0.002'f32)
    let tabD = max(height * 0.22'f32, 0.002'f32)
    let tabBev = min(min(tabW, min(tabH, tabD)) * 0.20'f32, 0.004'f32)
    let tabMesh = blockMesh(vec3(tabW, tabH, tabD), metres(tabBev), segments = 1)
    let tabR = radius * 0.91'f32

    for j in 0 ..< boltCount:
      let ang = Turn * float32(j) / float32(boltCount)
      let radial = stackMount.child("catch_" & $j, roll(radians(ang)))
      art.put(radial, "bolt", boltMesh, boltFinish,
              moveBy(0'f32, boltRingR, height * 0.72'f32) * rotZ)
      art.put(radial, "tab", tabMesh, metalFinish,
              moveBy(0'f32, tabR, height * 0.66'f32))

# ---------------------------------------------------------------------------
# 3. Live Hydraulic Ram + Optional Regenerating Helical Spring (`hydraulicRam`)
# ---------------------------------------------------------------------------
proc hydraulicRam*(art: var Sculpture, mount: Mount, name: string,
                   anchorA, anchorB: Vec3,
                   boreRadius = 0.032'f32, rodRadius = 0.018'f32,
                   glandCount = 3, withSpring = false, springCoils = 7,
                   barrelFinish = defaultMechMetalFinish(),
                   chromeFinish = defaultMechChromeFinish(),
                   glandFinish = defaultMechBrassFinish()) =
  ## Live `strutFrame` hydraulic cylinder + chrome piston rod + machined brass glands
  ## + optional regenerating `helicalSpringMesh` sized from the moving seat gap so its
  ## round wire cross-section never squashes as `anchorA <-> anchorB` extends or compresses.
  if name.len == 0 or '/' in name:
    raise newException(ValueError, "hydraulicRam requires a valid non-empty name without '/'")
  if not isFinite(anchorA) or not isFinite(anchorB):
    raise newException(ValueError, "hydraulicRam anchors must be finite")
  let span = length(anchorB - anchorA)
  if span <= 1e-4'f32:
    raise newException(ValueError, "hydraulicRam anchors must be distinct (span > 1e-4 m)")
  if not isFinite(boreRadius) or boreRadius <= 0'f32 or
     not isFinite(rodRadius) or rodRadius <= 0'f32:
    raise newException(ValueError, "hydraulicRam requires positive finite boreRadius and rodRadius")
  if glandCount < 0 or glandCount > 16:
    raise newException(ValueError, "hydraulicRam glandCount must be in 0..16")

  # `sf` carries local Y in [0, 1] directly across anchorA -> anchorB via `strutFrame`.
  let sf = strutFrame(anchorA, anchorB)
  # Derive an unscaled right-handed rigid frame from `sf` so glands and coil spring wire stay round.
  var rigidFrame = sf
  let invSpan = 1'f32 / span
  for j in 0 .. 2:
    rigidFrame.cols[1][j] = sf.cols[1][j] * invSpan

  let ramMount = mount.child(name, identity[Local, Local]())
  let strutMount = ramMount.child("strut", sf)
  let rigidMount = ramMount.child("rigid", rigidFrame)

  # Unit-height cylinder stretched through `strutFrame` spans exact socket-to-socket length `span`.
  let unitCyl = cylinderMesh(1'f32, 1'f32, sides = 18)
  art.put(strutMount, "rod", unitCyl, chromeFinish,
          moveBy(0'f32, 0.5'f32, 0'f32) * stretch(rodRadius, 1'f32, rodRadius))

  # Outer hydraulic cylinder barrel anchored at socket A (52% of stroke, clamped to physical floor).
  let barrelLen = clamp(span * 0.52'f32, min(boreRadius * 2.2'f32, span * 0.65'f32), span * 0.72'f32)
  let barrelFrac = barrelLen / span
  art.put(strutMount, "barrel", unitCyl, barrelFinish,
          moveBy(0'f32, barrelFrac * 0.5'f32, 0'f32) * stretch(boreRadius, barrelFrac, boreRadius))

  # Brass seal glands / wiper collars in unscaled rigid space (constant axial thickness).
  let glandR = max(boreRadius * 1.14'f32, rodRadius * 1.25'f32)
  let glandH = clamp(boreRadius * 0.55'f32, 0.004'f32, span * 0.08'f32)
  let glandMesh = cylinderMesh(glandR, glandH, sides = 20)
  if glandCount > 0:
    for i in 0 ..< glandCount:
      let yPos =
        if glandCount == 1:
          barrelLen
        elif glandCount == 2:
          if i == 0: glandH * 0.6'f32 else: barrelLen
        elif glandCount == 3:
          case i
          of 0: glandH * 0.6'f32
          of 1: barrelLen
          else: max(barrelLen + glandH, span - glandH * 0.6'f32)
        else:
          let u = float32(i) / float32(glandCount - 1)
          glandH * 0.6'f32 + u * max(0'f32, span - glandH * 1.2'f32)
      art.put(rigidMount, "gland_" & $i, glandMesh, glandFinish, moveBy(0'f32, yPos, 0'f32))

  # Optional regenerating round-wire coil spring spanning the live exposed rod gap!
  if withSpring:
    let coils = max(2, springCoils)
    let seatStart = barrelLen + glandH * 0.55'f32
    let seatEnd = max(seatStart + 0.005'f32, span - glandH * 0.65'f32)
    let rawGap = max(0.004'f32, seatEnd - seatStart)
    let maxWireForGap = rawGap / (2.6'f32 * float32(coils) + 2.0'f32)
    let wireR = clamp(boreRadius * 0.16'f32, 0.0015'f32, max(0.0015'f32, min(boreRadius * 0.24'f32, maxWireForGap)))
    let coilR = max(rodRadius * 1.55'f32, boreRadius * 1.18'f32)
    let springH = max(rawGap - 2'f32 * wireR, wireR * 2.4'f32 * float32(coils))
    let spring = helicalSpringMesh(
      coilRadius = coilR,
      wireRadius = wireR,
      height = springH,
      turns = float32(coils),
      stepsPerTurn = 18,
      wireSides = 8)
    art.put(rigidMount, "spring", spring, barrelFinish, moveBy(0'f32, seatStart + wireR, 0'f32))

# ---------------------------------------------------------------------------
# 4. Generalized 2D Sutherland-Hodgman Clipped Decal Mesh (`clippedDecalMesh`)
# ---------------------------------------------------------------------------
func signedPolyArea2D(poly: openArray[array[2, float32]]): float32 =
  if poly.len < 3: return 0'f32
  var acc = 0'f64
  for i in 0 ..< poly.len:
    let a = poly[i]
    let b = poly[(i + 1) mod poly.len]
    acc += float64(a[0]) * float64(b[1]) - float64(b[0]) * float64(a[1])
  float32(acc * 0.5)

func clipHalfPlane(poly: seq[array[2, float32]],
                   axis: int, bound: float32, keepGreater: bool): seq[array[2, float32]] =
  if poly.len == 0: return @[]
  template evalDist(v: array[2, float32]): float32 =
    if keepGreater: v[axis] - bound else: bound - v[axis]
  let n = poly.len
  result = newSeqOfCap[array[2, float32]](n + 2)
  for j in 0 ..< n:
    let a = poly[(j + n - 1) mod n]
    let b = poly[j]
    let da = evalDist(a)
    let db = evalDist(b)
    let inA = da >= 0'f32
    let inB = db >= 0'f32
    if inA != inB:
      let denom = da - db
      if abs(denom) > 1e-12'f32:
        let t = clamp(da / denom, 0'f32, 1'f32)
        var pt = [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t]
        pt[axis] = bound
        result.add pt
    if inB:
      result.add b

func clipPolyToRect*(panelRectMin, panelRectMax: array[2, float32],
                     poly: openArray[array[2, float32]]): seq[array[2, float32]] =
  ## Exact 2D Sutherland-Hodgman polygon clip against axis-aligned rectangle
  ## `[panelRectMin[0], panelRectMax[0]] x [panelRectMin[1], panelRectMax[1]]`.
  ## Returns cleaned CCW vertices (empty if the polygon does not overlap the rectangle).
  if panelRectMax[0] <= panelRectMin[0] or panelRectMax[1] <= panelRectMin[1]:
    raise newException(ValueError, "clipPolyToRect requires panelRectMax > panelRectMin on both axes")
  if poly.len < 3:
    return @[]
  var cur = @poly
  if signedPolyArea2D(cur) < 0'f32:
    for i in 0 ..< (cur.len div 2):
      swap(cur[i], cur[cur.len - 1 - i])

  cur = clipHalfPlane(cur, 0, panelRectMin[0], keepGreater = true)
  cur = clipHalfPlane(cur, 0, panelRectMax[0], keepGreater = false)
  cur = clipHalfPlane(cur, 1, panelRectMin[1], keepGreater = true)
  cur = clipHalfPlane(cur, 1, panelRectMax[1], keepGreater = false)
  if cur.len < 3:
    return @[]

  # Clamp strictly inside panel bounds & deduplicate consecutive near-coincident vertices.
  var dedup: seq[array[2, float32]]
  for p in cur:
    let q = [
      clamp(p[0], panelRectMin[0], panelRectMax[0]),
      clamp(p[1], panelRectMin[1], panelRectMax[1])
    ]
    if dedup.len == 0 or hypot(q[0] - dedup[^1][0], q[1] - dedup[^1][1]) > 1e-5'f32:
      dedup.add q
  while dedup.len >= 2 and hypot(dedup[0][0] - dedup[^1][0], dedup[0][1] - dedup[^1][1]) <= 1e-5'f32:
    discard dedup.pop()
  if dedup.len < 3:
    return @[]

  # Remove collinear vertices so downstream extrusion never produces degenerate sliver triangles.
  var cleaned: seq[array[2, float32]]
  let m = dedup.len
  for i in 0 ..< m:
    let prev = dedup[(i + m - 1) mod m]
    let curr = dedup[i]
    let next = dedup[(i + 1) mod m]
    let e1x = curr[0] - prev[0]; let e1y = curr[1] - prev[1]
    let e2x = next[0] - curr[0]; let e2y = next[1] - curr[1]
    if abs(e1x * e2y - e1y * e2x) > 1e-9'f32:
      cleaned.add curr
  if cleaned.len < 3 or abs(signedPolyArea2D(cleaned)) <= 1e-7'f32:
    return @[]
  cleaned

func angledStripePoly*(centerU, centerV, halfLength, halfWidth,
                       angleDeg: float32): array[4, array[2, float32]] =
  ## Convenience builder for an oriented 2D racing stripe / diagonal band polygon
  ## centered at `(centerU, centerV)` tilted by `angleDeg` degrees CCW in the UV plane.
  let rad = angleDeg * float32(PI / 180.0)
  let c = cos(rad)
  let s = sin(rad)
  let ux = c * halfLength; let uy = s * halfLength
  let vx = -s * halfWidth; let vy = c * halfWidth
  [
    [centerU - ux - vx, centerV - uy - vy],
    [centerU + ux - vx, centerV + uy - vy],
    [centerU + ux + vx, centerV + uy + vy],
    [centerU - ux + vx, centerV - uy + vy]
  ]

proc clippedDecalMesh*(panelRectMin, panelRectMax: array[2, float32],
                       stripePoly: openArray[array[2, float32]],
                       thickness = 0.002'f32,
                       normalOffset = 0.001'f32): Mesh =
  ## Clip arbitrary 2D stripe, chevron, or unit graphic polygon `stripePoly` cleanly
  ## against `[panelRectMin, panelRectMax]` via Sutherland-Hodgman clipping and extrude
  ## along `+Z` over `[normalOffset, normalOffset + thickness]`.
  ## Returns `nil` if `stripePoly` does not overlap the panel rectangle.
  if not isFinite(thickness) or thickness <= 0'f32:
    raise newException(ValueError, "clippedDecalMesh requires positive finite thickness")
  if not isFinite(normalOffset):
    raise newException(ValueError, "clippedDecalMesh requires finite normalOffset")
  let clipped = clipPolyToRect(panelRectMin, panelRectMax, stripePoly)
  if clipped.len < 3:
    return nil
  var raw2d = newSeq[mp.Vec2f](clipped.len)
  for i, p in clipped:
    raw2d[i] = [p[0], p[1]]
  let extruded = mp.extrudePolygon(raw2d, thickness, normalOffset)
  if extruded.triangles.len == 0:
    return nil
  result = toSculptMesh(extruded)

proc emitClippedDecal*(art: var Sculpture, mount: Mount, name: string,
                       facePose: Pose,
                       panelRectMin, panelRectMax: array[2, float32],
                       stripePoly: openArray[array[2, float32]],
                       finish: Finish,
                       thickness = 0.002'f32,
                       normalOffset = 0.001'f32): bool {.discardable.} =
  ## Clip `stripePoly` onto `[panelRectMin, panelRectMax]` and emit the resulting thin
  ## decal mesh under `mount` transformed by `facePose`. Returns `true` if emitted.
  let mesh = clippedDecalMesh(panelRectMin, panelRectMax, stripePoly,
                              thickness = thickness, normalOffset = normalOffset)
  if mesh == nil:
    return false
  art.put(mount, name, mesh, finish, facePose)
  true

# ---------------------------------------------------------------------------
# 5. Declarative Detail Distribution Operators
# ---------------------------------------------------------------------------
proc emitBoltRow*(art: var Sculpture, mount: Mount, name: string,
                  startPt, endPt, normal: Vec3,
                  count: int, radius, height: float32, finish: Finish) =
  ## Distribute `count` chamfered hex bolts evenly from `startPt` to `endPt`,
  ## orienting each bolt head outward along `unit(normal)`.
  if name.len == 0 or '/' in name:
    raise newException(ValueError, "emitBoltRow requires a valid name without '/'")
  if count < 1 or count > 256:
    raise newException(ValueError, "emitBoltRow count must be in 1..256")
  if not isFinite(radius) or radius <= 0'f32 or not isFinite(height) or height <= 0'f32:
    raise newException(ValueError, "emitBoltRow requires positive finite radius and height")

  let n = unit(normal)
  let rowMount = mount.child(name, identity[Local, Local]())
  let bolt = hexBoltMesh(
    acrossFlats = radius * 2'f32,
    headHeight = height,
    washerRadius = radius * 1.38'f32,
    washerHeight = height * 0.28'f32,
    shankDepth = height * 0.42'f32)
  for i in 0 ..< count:
    let t = if count == 1: 0.5'f32 else: float32(i) / float32(count - 1)
    let pt = startPt + (endPt - startPt) * t
    let spin = float32((i * 19) mod 60) * float32(PI / 180.0)
    art.put(rowMount, "b_" & $i, bolt, finish, mechAlignYFrame(pt, n) * yaw(radians(spin)))

proc emitBoltRing*(art: var Sculpture, mount: Mount, name: string,
                   center, normal: Vec3, ringRadius: float32,
                   count: int, boltRadius, boltHeight: float32, finish: Finish) =
  ## Distribute `count` chamfered hex bolts on a circle of `ringRadius` around `center`
  ## in the plane perpendicular to `normal`, with bolt heads projecting along `+normal`.
  if name.len == 0 or '/' in name:
    raise newException(ValueError, "emitBoltRing requires a valid name without '/'")
  if count < 1 or count > 256:
    raise newException(ValueError, "emitBoltRing count must be in 1..256")
  if not isFinite(ringRadius) or ringRadius <= 0'f32 or
     not isFinite(boltRadius) or boltRadius <= 0'f32 or
     not isFinite(boltHeight) or boltHeight <= 0'f32:
    raise newException(ValueError, "emitBoltRing requires positive finite radii and height")

  let ringFrame = mechAlignYFrame(center, normal)
  let ringMount = mount.child(name, ringFrame)
  let bolt = hexBoltMesh(
    acrossFlats = boltRadius * 2'f32,
    headHeight = boltHeight,
    washerRadius = boltRadius * 1.38'f32,
    washerHeight = boltHeight * 0.28'f32,
    shankDepth = boltHeight * 0.42'f32)
  for i in 0 ..< count:
    let ang = Turn * float32(i) / float32(count)
    let spin = float32((i * 23) mod 60) * float32(PI / 180.0)
    art.put(ringMount, "b_" & $i, bolt, finish,
            moveBy(cos(ang) * ringRadius, 0'f32, sin(ang) * ringRadius) *
            yaw(radians(ang + spin)))

proc emitLouvreBank*(art: var Sculpture, mount: Mount, name: string,
                     facePose: Pose, width, height: float32,
                     slatCount: int, slatAngleDeg, depth: float32, finish: Finish) =
  ## Emit `slatCount` angled ventilation louvre slats across `width x height` in `facePose`'s
  ## local XY plane, protruding along local `+Z` by `depth` and tilted around local X by `slatAngleDeg`.
  if name.len == 0 or '/' in name:
    raise newException(ValueError, "emitLouvreBank requires a valid name without '/'")
  if slatCount < 1 or slatCount > 128:
    raise newException(ValueError, "emitLouvreBank slatCount must be in 1..128")
  if not isFinite(width) or width <= 0'f32 or not isFinite(height) or height <= 0'f32 or
     not isFinite(depth) or depth <= 0'f32 or not isFinite(slatAngleDeg):
    raise newException(ValueError, "emitLouvreBank requires positive finite dimensions")

  let bankMount = mount.child(name, facePose)
  let stepY = height / float32(slatCount)
  let slatThick = clamp(stepY * 0.28'f32, 0.0015'f32, min(stepY * 0.65'f32, depth * 0.45'f32))
  let bev = min(min(width, min(slatThick, depth)) * 0.20'f32, 0.002'f32)
  let slatMesh = blockMesh(vec3(width, slatThick, depth), metres(bev), segments = 1)
  let tilt = pitch(radians(slatAngleDeg * float32(PI / 180.0)))

  for i in 0 ..< slatCount:
    let cy = -height * 0.5'f32 + stepY * (float32(i) + 0.5'f32)
    art.put(bankMount, "slat_" & $i, slatMesh, finish,
            moveBy(0'f32, cy, depth * 0.42'f32) * tilt)

proc emitRibArray*(art: var Sculpture, mount: Mount, name: string,
                   facePose: Pose, span, height: float32,
                   ribCount: int, thickness, depth: float32, finish: Finish) =
  ## Emit `ribCount` parallel structural stiffening ribs distributed evenly along local X
  ## across `span`, with vertical extent `height` and outward `+Z` projection `depth`.
  if name.len == 0 or '/' in name:
    raise newException(ValueError, "emitRibArray requires a valid name without '/'")
  if ribCount < 1 or ribCount > 256:
    raise newException(ValueError, "emitRibArray ribCount must be in 1..256")
  if not isFinite(span) or span <= 0'f32 or not isFinite(height) or height <= 0'f32 or
     not isFinite(thickness) or thickness <= 0'f32 or not isFinite(depth) or depth <= 0'f32:
    raise newException(ValueError, "emitRibArray requires positive finite dimensions")

  let arrayMount = mount.child(name, facePose)
  let bev = min(min(thickness, min(height, depth)) * 0.22'f32, 0.003'f32)
  let ribMesh = blockMesh(vec3(thickness, height, depth), metres(bev), segments = 1)
  let usableSpan = max(0'f32, span - thickness)
  for i in 0 ..< ribCount:
    let cx =
      if ribCount == 1: 0'f32
      else: -usableSpan * 0.5'f32 + usableSpan * (float32(i) / float32(ribCount - 1))
    art.put(arrayMount, "rib_" & $i, ribMesh, finish,
            moveBy(cx, 0'f32, depth * 0.5'f32))

proc emitPipingRun*(art: var Sculpture, mount: Mount, name: string,
                    points: openArray[Vec3], radius: float32, finish: Finish) =
  ## Route a smooth tubular pipe with C1-rounded elbows along 3D polyline `points`
  ## plus end union collars sealing both terminations.
  if name.len == 0 or '/' in name:
    raise newException(ValueError, "emitPipingRun requires a valid name without '/'")
  if not isFinite(radius) or radius <= 0'f32:
    raise newException(ValueError, "emitPipingRun requires positive finite radius")

  var pts: seq[Vec3]
  for p in points:
    if not isFinite(p):
      raise newException(ValueError, "emitPipingRun points must be finite")
    if pts.len == 0 or length(p - pts[^1]) > 1e-5'f32:
      pts.add p
  if pts.len < 2:
    raise newException(ValueError, "emitPipingRun requires at least 2 distinct waypoints")

  let pipeMount = mount.child(name, identity[Local, Local]())
  let collarR = radius * 1.32'f32

  if pts.len == 2:
    let seg = pts[1] - pts[0]
    let segLen = length(seg)
    let frame = mechAlignYFrame(pts[0], seg)
    art.put(pipeMount, "tube", cylinderMesh(radius, segLen, sides = 14), finish,
            frame * moveBy(0'f32, segLen * 0.5'f32, 0'f32))
    let collarH = clamp(radius * 1.4'f32, 0.003'f32, segLen * 0.25'f32)
    let collar = cylinderMesh(collarR, collarH, sides = 14)
    art.put(pipeMount, "collar_start", collar, finish,
            frame * moveBy(0'f32, collarH * 0.5'f32, 0'f32))
    art.put(pipeMount, "collar_end", collar, finish,
            frame * moveBy(0'f32, segLen - collarH * 0.5'f32, 0'f32))
    return

  # Build C1-filleted polyline spine with quadratic Bezier elbows at interior corners.
  var spine: seq[Vec3]
  spine.add pts[0]
  const elbowSteps = 6
  for i in 1 ..< pts.len - 1:
    let prev = pts[i - 1]
    let curr = pts[i]
    let next = pts[i + 1]
    let vIn = curr - prev
    let vOut = next - curr
    let lenIn = length(vIn)
    let lenOut = length(vOut)
    let dIn = unit(vIn)
    let dOut = unit(vOut)
    let cosAng = dot(dIn, dOut)
    if cosAng < -0.95'f32:
      raise newException(ValueError, "emitPipingRun reverses 180 deg at waypoint " & $i)
    if cosAng > 0.999'f32:
      if length(curr - spine[^1]) > 1e-5'f32:
        spine.add curr
    else:
      let fillet = min(radius * 2.4'f32, min(lenIn, lenOut) * 0.42'f32)
      let pStart = curr - dIn * fillet
      let pEnd = curr + dOut * fillet
      for k in 0 .. elbowSteps:
        let s = float32(k) / float32(elbowSteps)
        let omt = 1'f32 - s
        let q = pStart * (omt * omt) + curr * (2'f32 * omt * s) + pEnd * (s * s)
        if length(q - spine[^1]) > 1e-5'f32:
          spine.add q
  if length(pts[^1] - spine[^1]) > 1e-5'f32:
    spine.add pts[^1]

  # Arc-length parameterization guarantees strictly spaced sweep samples.
  var cumLen = newSeq[float32](spine.len)
  cumLen[0] = 0'f32
  for i in 1 ..< spine.len:
    cumLen[i] = cumLen[i - 1] + length(spine[i] - spine[i - 1])
  let totalLen = cumLen[^1]
  if totalLen <= 1e-5'f32:
    raise newException(ValueError, "emitPipingRun degenerate zero-length path")

  let path: Curve = proc(t: float32): Point[Local] =
    let target = clamp(t, 0'f32, 1'f32) * totalLen
    var lo = 0
    var hi = cumLen.high
    while lo + 1 < hi:
      let mid = (lo + hi) shr 1
      if cumLen[mid] <= target: lo = mid else: hi = mid
    let segL = max(cumLen[hi] - cumLen[lo], 1e-8'f32)
    let u = clamp((target - cumLen[lo]) / segL, 0'f32, 1'f32)
    Point[Local](spine[lo] + (spine[hi] - spine[lo]) * u)

  let steps = clamp(int(ceil(totalLen / max(radius * 0.9'f32, 0.008'f32))), 16, 160)
  art.put(pipeMount, "tube", sweep(path, radius, steps = steps, sides = 12), finish)

  # Seal both pipe terminations with machined union collars aligned to start/end tangents.
  let startDir = spine[1] - spine[0]
  let endDir = spine[^1] - spine[^2]
  let collarH = clamp(radius * 1.4'f32, 0.003'f32, totalLen * 0.12'f32)
  let collar = cylinderMesh(collarR, collarH, sides = 14)
  art.put(pipeMount, "collar_start", collar, finish,
          mechAlignYFrame(spine[0], startDir) * moveBy(0'f32, collarH * 0.5'f32, 0'f32))
  art.put(pipeMount, "collar_end", collar, finish,
          mechAlignYFrame(spine[^1], endDir) * moveBy(0'f32, -collarH * 0.5'f32, 0'f32))

# ---------------------------------------------------------------------------
# 6. Declarative Detail Pass Macro (`detailPass`)
# ---------------------------------------------------------------------------
macro detailPass*(art: var Sculpture, mount: Mount, body: untyped): untyped =
  ## Declarative secondary-detail distribution block bound to `(art, mount)`.
  ##
  ## Supported directives:
  ## - `boltRow name, startPt, endPt, normal, count, radius, height, finish`
  ## - `boltRing name, center, normal, ringRadius, count, boltRadius, boltHeight, finish`
  ## - `louvreBank name, facePose, width, height, slatCount, slatAngleDeg, depth, finish`
  ## - `ribArray name, facePose, span, height, ribCount, thickness, depth, finish`
  ## - `pipingRun name, points, radius, finish`
  ## - `clippedDecal name, facePose, rectMin, rectMax, stripePoly, finish [, thickness, normalOffset]`
  ## - `layeredStack name, basePose, radius, height [, boltCount, primaryFinish, metalFinish, boltFinish]`
  ## - `hydraulicRam name, anchorA, anchorB [, boreRadius, rodRadius, glandCount, withSpring, ...]`
  if body.kind != nnkStmtList or body.len == 0:
    error("detailPass body cannot be empty", body)
  let artPtrSym = genSym(nskLet, "mkArtPtr")
  let mountSym = genSym(nskLet, "mkMount")
  let artExpr = newTree(nnkBracketExpr, artPtrSym)
  var stmts = newStmtList()

  for st in body:
    if st.kind == nnkCommentStmt: continue
    if st.kind notin {nnkCall, nnkCommand} or st[0].kind != nnkIdent:
      error("Expected detailPass directive (`boltRow`, `boltRing`, `louvreBank`, `ribArray`, `pipingRun`, `clippedDecal`, `layeredStack`, `hydraulicRam`)", st)
    let verb = st[0].strVal
    let targetSym = case verb
      of "boltRow": bindSym"emitBoltRow"
      of "boltRing": bindSym"emitBoltRing"
      of "louvreBank": bindSym"emitLouvreBank"
      of "ribArray": bindSym"emitRibArray"
      of "pipingRun": bindSym"emitPipingRun"
      of "clippedDecal": bindSym"emitClippedDecal"
      of "layeredStack": bindSym"layeredStack"
      of "hydraulicRam": bindSym"hydraulicRam"
      of "casework": bindSym"emitCasework"
      of "dial": bindSym"emitDial"
      of "beam": bindSym"emitBeam"
      else:
        error("Unknown detailPass directive `" & verb & "`", st)
        nil
    var call = newCall(targetSym, artExpr.copyNimTree, mountSym)
    for i in 1 ..< st.len:
      call.add st[i]
    call.copyLineInfo(st)
    stmts.add call

  result = quote do:
    block:
      let `artPtrSym` = addr(`art`)
      let `mountSym` = `mount`
      `stmts`
