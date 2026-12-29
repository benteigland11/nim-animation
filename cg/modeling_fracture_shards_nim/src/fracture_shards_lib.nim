## Pure 3D Box Fracture Partitioner, Watertight Chipped Shard Mesh Builder & Impact VFX Cue Extractor.
##
## Coordinate Frame (Cartesian, right-handed):
## - Origin: center of the fractured parent box (for `fractureBox`) or local center [0, 0, 0] of each
##   individual shard mesh (for `buildShardMesh`).
## - +X: right (width / column axis), +Y: vertically up (height / row axis), +Z: forward (depth axis).
## - Face indices for `outerFaces`: 0 = +X, 1 = -X, 2 = +Y, 3 = -Y, 4 = +Z, 5 = -Z.
## - Outward normals: every triangle in `RawShardMesh` uses counter-clockwise winding viewed from outside.
## - Units: consistent caller length units (metres for SI physics scenes; density in kg/m^3); all
##   dimensions, bevels, seam gaps, chipping amplitudes, and debounce windows are explicit parameters.
import std/math

const
  FacePosX* = 0
  FaceNegX* = 1
  FacePosY* = 2
  FaceNegY* = 3
  FacePosZ* = 4
  FaceNegZ* = 5

type
  Vec2f* = array[2, float32]
  Vec3f* = array[3, float32]

  FractureSpec* = object
    center*: Vec3f        ## World/assembly center of the parent box (length units).
    size*: Vec3f          ## Full (width, height, depth) extents of the parent box (> 0, length units).
    cols*: int            ## Number of horizontal X partitions (>= 1).
    rows*: int            ## Number of vertical Y partitions (>= 1).
    depthLayers*: int     ## Number of Z depth layers (>= 1).
    impactPoint*: Vec3f   ## Point of highest fracture concentration (length units).
    jitter*: float32      ## Normalized irregular partition jitter in [0.0, 0.45].
    seamGap*: float32     ## Guaranteed minimum clearance gap between adjacent shards (> 0, length units).
    densityKgM3*: float32 ## Material mass density in kg/m^3 (> 0).
    seed*: uint32         ## Deterministic PRNG seed for irregular cuts and chipping.
    bevel*: float32       ## Default edge chamfer width (length units, >= 0).
    roughnessAmp*: float32 ## Default interior fracture chipping amplitude (length units, >= 0).

  ShardBody* = object
    name*: string
    center*: Vec3f               ## Shard rigid-body center in parent box coordinate frame (length units).
    size*: Vec3f                 ## Shard full bounding extents (width, height, depth) (length units).
    mass*: float32               ## Shard mass = volume * densityKgM3 (kg).
    distToImpact*: float32       ## Euclidean distance from shard center to impactPoint (length units).
    isPerimeter*: bool           ## True if shard touches the outer X/Y perimeter frame of the parent box.
    seed*: uint32                ## Unique deterministic per-shard seed for mesh chipping.
    outerFaces*: array[6, bool]  ## True for intact outer surfaces (+X,-X,+Y,-Y,+Z,-Z), false for fractured cuts.

  RawShardMesh* = object
    vertices*: seq[Vec3f]
    normals*: seq[Vec3f]
    uv*: seq[Vec2f]
    triangles*: seq[array[3, int32]]
    isInterior*: seq[bool]       ## Per-triangle flag: true = freshly fractured interior face, false = intact outer face.

  DebrisCloudCue* = object
    tick*: int64       ## Discrete simulation clock tick (e.g. 48 kHz samples).
    pos*: Vec3f        ## World-space impact location (length units).
    intensity*: float32 ## Normalized visual/acoustic burst intensity (> 0).
    radius*: float32    ## Initial dust/debris cloud radius (length units).

func defaultFractureSpec*(center: Vec3f = [0'f32, 1.0'f32, 0'f32],
                          size: Vec3f = [2.4'f32, 2.0'f32, 0.24'f32],
                          cols = 6, rows = 5, depthLayers = 1,
                          impactPoint: Vec3f = [0'f32, 1.0'f32, 0.12'f32],
                          jitter = 0.30'f32,
                          seamGap = 0.004'f32,
                          densityKgM3 = 2400.0'f32,
                          seed = 1337'u32,
                          bevel = 0.004'f32,
                          roughnessAmp = 0.008'f32): FractureSpec =
  ## Construct a parameterized `FractureSpec` with sensible masonry/concrete defaults (SI metres, kg/m^3).
  FractureSpec(
    center: center,
    size: size,
    cols: cols,
    rows: rows,
    depthLayers: depthLayers,
    impactPoint: impactPoint,
    jitter: jitter,
    seamGap: seamGap,
    densityKgM3: densityKgM3,
    seed: seed,
    bevel: bevel,
    roughnessAmp: roughnessAmp
  )

# --- Deterministic PRNG & Vector Math Helpers ---

func hashU32(x: uint32): uint32 {.inline.} =
  var h = x
  h = h xor (h shr 16)
  h *= 0x7feb352d'u32
  h = h xor (h shr 15)
  h *= 0x846ca68b'u32
  h xor (h shr 16)

func rand01(seed: uint32, salt: uint32): float32 {.inline.} =
  let h = hashU32(seed xor (salt * 0x9e3779b9'u32))
  float32(h shr 8) * (1.0'f32 / 16777216.0'f32)

func randSigned(seed: uint32, salt: uint32): float32 {.inline.} =
  rand01(seed, salt) * 2.0'f32 - 1.0'f32

func isFiniteF32(x: float32): bool {.inline.} =
  classify(x) notin {fcNan, fcInf, fcNegInf}

func isFiniteV3(v: Vec3f): bool {.inline.} =
  isFiniteF32(v[0]) and isFiniteF32(v[1]) and isFiniteF32(v[2])

func vSub(a, b: Vec3f): Vec3f {.inline.} =
  [a[0] - b[0], a[1] - b[1], a[2] - b[2]]

func vDot(a, b: Vec3f): float32 {.inline.} =
  a[0] * b[0] + a[1] * b[1] + a[2] * b[2]

func vCross(a, b: Vec3f): Vec3f {.inline.} =
  [
    a[1] * b[2] - a[2] * b[1],
    a[2] * b[0] - a[0] * b[2],
    a[0] * b[1] - a[1] * b[0]
  ]

func vLen(a: Vec3f): float32 {.inline.} =
  sqrt(max(0'f32, vDot(a, a)))

func vUnit(a: Vec3f): Vec3f {.inline.} =
  let l = vLen(a)
  if l < 1e-12'f32:
    [0'f32, 1'f32, 0'f32]
  else:
    [a[0] / l, a[1] / l, a[2] / l]

func computeAxisCuts(lo, hi: float32, count: int, focusCoord: float32,
                     focusWeight, jitter, seamGap: float32,
                     seed: uint32, saltBase: uint32): seq[float32] =
  ## Partition `[lo, hi]` into `count` irregular cells concentrated near `focusCoord`,
  ## guaranteeing every cell has span strictly larger than `seamGap + minExtent`.
  result = newSeq[float32](count + 1)
  result[0] = lo
  result[count] = hi
  if count <= 1:
    return

  let totalSpan = hi - lo
  let minCellSpan = max(seamGap * 2.2'f32, totalSpan / float32(count) * 0.25'f32)
  let freeSpan = max(0'f32, totalSpan - minCellSpan * float32(count))
  let focusNorm = clamp((focusCoord - lo) / max(1e-6'f32, totalSpan), 0'f32, 1'f32)
  let jClamp = clamp(jitter, 0'f32, 0.45'f32)

  var weights = newSeq[float32](count)
  var wSum = 0'f32
  for i in 0 ..< count:
    let u = (float32(i) + 0.5'f32) / float32(count)
    let dist = abs(u - focusNorm)
    # Cells closer to impact point receive smaller weight -> finer shards near impact.
    let focusFactor = 1.0'f32 - clamp(focusWeight, 0'f32, 0.72'f32) * exp(-dist * dist / 0.08'f32)
    let randFactor = 1.0'f32 + jClamp * randSigned(seed, saltBase + uint32(i) * 17'u32)
    let w = max(0.12'f32, focusFactor * randFactor)
    weights[i] = w
    wSum += w

  var cursor = lo
  for i in 0 ..< count - 1:
    let span = minCellSpan + freeSpan * (weights[i] / wSum)
    cursor += span
    result[i + 1] = cursor

func fractureBox*(spec: FractureSpec, namePrefix = "shard",
                  impactFocusStrength = 0.52'f32): seq[ShardBody] =
  ## Partition a 3D wall/slab/armor box into irregular, non-overlapping jittered 3D shards.
  ## - Shards are finer near `spec.impactPoint` and staggered row-by-row to avoid uniform grids.
  ## - Every pair of shards is guaranteed to have positive separation `>= spec.seamGap`.
  ## - Each shard computes accurate mass `volume * spec.densityKgM3` and marks intact `outerFaces`.
  if spec.cols < 1 or spec.rows < 1 or spec.depthLayers < 1:
    raise newException(ValueError, "fractureBox requires cols, rows, and depthLayers >= 1")
  if not (isFiniteV3(spec.center) and isFiniteV3(spec.size) and isFiniteV3(spec.impactPoint)):
    raise newException(ValueError, "fractureBox requires finite center, size, and impactPoint")
  if spec.size[0] <= 0'f32 or spec.size[1] <= 0'f32 or spec.size[2] <= 0'f32:
    raise newException(ValueError, "fractureBox requires positive box size dimensions")
  if not (isFiniteF32(spec.seamGap) and spec.seamGap >= 0'f32):
    raise newException(ValueError, "fractureBox requires finite non-negative seamGap")
  if not (isFiniteF32(spec.densityKgM3) and spec.densityKgM3 > 0'f32):
    raise newException(ValueError, "fractureBox requires positive finite densityKgM3")

  let minX = spec.center[0] - spec.size[0] * 0.5'f32
  let maxX = spec.center[0] + spec.size[0] * 0.5'f32
  let minY = spec.center[1] - spec.size[1] * 0.5'f32
  let maxY = spec.center[1] + spec.size[1] * 0.5'f32
  let minZ = spec.center[2] - spec.size[2] * 0.5'f32
  let maxZ = spec.center[2] + spec.size[2] * 0.5'f32

  if spec.cols > 1 and spec.seamGap * float32(spec.cols) >= spec.size[0] * 0.5'f32:
    raise newException(ValueError, "seamGap too large for box width and cols")
  if spec.rows > 1 and spec.seamGap * float32(spec.rows) >= spec.size[1] * 0.5'f32:
    raise newException(ValueError, "seamGap too large for box height and rows")
  if spec.depthLayers > 1 and spec.seamGap * float32(spec.depthLayers) >= spec.size[2] * 0.5'f32:
    raise newException(ValueError, "seamGap too large for box depth and depthLayers")

  let halfGap = spec.seamGap * 0.5'f32
  let yCuts = computeAxisCuts(minY, maxY, spec.rows, spec.impactPoint[1],
                              impactFocusStrength, spec.jitter, spec.seamGap,
                              spec.seed, 101'u32)

  result = newSeqOfCap[ShardBody](spec.cols * spec.rows * spec.depthLayers)
  var idx = 0

  for r in 0 ..< spec.rows:
    let cellY0 = yCuts[r]
    let cellY1 = yCuts[r + 1]
    let y0 = if r == 0: cellY0 else: cellY0 + halfGap
    let y1 = if r == spec.rows - 1: cellY1 else: cellY1 - halfGap
    let rowMidY = 0.5'f32 * (y0 + y1)
    let rowDistNorm = abs(rowMidY - spec.impactPoint[1]) / max(1e-5'f32, spec.size[1])
    let rowFocus = impactFocusStrength * exp(-rowDistNorm * rowDistNorm / 0.16'f32)

    # Independent per-row X cuts create staggered organic fracture seams (never a rigid grid).
    let rowSeed = hashU32(spec.seed xor (uint32(r + 1) * 0x45d9f3b'u32))
    let xCuts = computeAxisCuts(minX, maxX, spec.cols, spec.impactPoint[0],
                                rowFocus, spec.jitter, spec.seamGap,
                                rowSeed, 307'u32)

    for c in 0 ..< spec.cols:
      let cellX0 = xCuts[c]
      let cellX1 = xCuts[c + 1]
      let x0 = if c == 0: cellX0 else: cellX0 + halfGap
      let x1 = if c == spec.cols - 1: cellX1 else: cellX1 - halfGap

      let colSeed = hashU32(rowSeed xor (uint32(c + 1) * 0x27d4eb2d'u32))
      let zCuts = computeAxisCuts(minZ, maxZ, spec.depthLayers, spec.impactPoint[2],
                                  impactFocusStrength * 0.65'f32, spec.jitter * 0.75'f32,
                                  spec.seamGap, colSeed, 709'u32)

      for d in 0 ..< spec.depthLayers:
        let cellZ0 = zCuts[d]
        let cellZ1 = zCuts[d + 1]
        let z0 = if d == 0: cellZ0 else: cellZ0 + halfGap
        let z1 = if d == spec.depthLayers - 1: cellZ1 else: cellZ1 - halfGap

        let sx = max(1e-4'f32, x1 - x0)
        let sy = max(1e-4'f32, y1 - y0)
        let sz = max(1e-4'f32, z1 - z0)
        let cx = 0.5'f32 * (x0 + x1)
        let cy = 0.5'f32 * (y0 + y1)
        let cz = 0.5'f32 * (z0 + z1)
        let centerPos: Vec3f = [cx, cy, cz]
        let mass = sx * sy * sz * spec.densityKgM3
        let distImp = vLen(vSub(centerPos, spec.impactPoint))
        let isPerim = (c == 0 or c == spec.cols - 1 or r == 0 or r == spec.rows - 1)
        let shardSeed = hashU32(colSeed xor (uint32(d + 1) * 0x165667b1'u32) xor uint32(idx))

        var outer: array[6, bool]
        outer[FacePosX] = (c == spec.cols - 1)
        outer[FaceNegX] = (c == 0)
        outer[FacePosY] = (r == spec.rows - 1)
        outer[FaceNegY] = (r == 0)
        outer[FacePosZ] = (d == spec.depthLayers - 1)
        outer[FaceNegZ] = (d == 0)

        let prefix = if namePrefix.len > 0: namePrefix else: "shard"
        result.add ShardBody(
          name: prefix & "_" & $idx,
          center: centerPos,
          size: [sx, sy, sz],
          mass: mass,
          distToImpact: distImp,
          isPerimeter: isPerim,
          seed: shardSeed,
          outerFaces: outer
        )
        inc idx

func checkShardClearances*(shards: openArray[ShardBody], minGap = 0'f32): int =
  ## Count pairs of shards whose axis-aligned bounds violate `minGap` clearance (0 = valid).
  result = 0
  let eps = 1e-6'f32
  for i in 0 ..< shards.len:
    let a = shards[i]
    let aMin: Vec3f = [a.center[0] - a.size[0] * 0.5'f32,
                       a.center[1] - a.size[1] * 0.5'f32,
                       a.center[2] - a.size[2] * 0.5'f32]
    let aMax: Vec3f = [a.center[0] + a.size[0] * 0.5'f32,
                       a.center[1] + a.size[1] * 0.5'f32,
                       a.center[2] + a.size[2] * 0.5'f32]
    for j in i + 1 ..< shards.len:
      let b = shards[j]
      let bMin: Vec3f = [b.center[0] - b.size[0] * 0.5'f32,
                         b.center[1] - b.size[1] * 0.5'f32,
                         b.center[2] - b.size[2] * 0.5'f32]
      let bMax: Vec3f = [b.center[0] + b.size[0] * 0.5'f32,
                         b.center[1] + b.size[1] * 0.5'f32,
                         b.center[2] + b.size[2] * 0.5'f32]
      let ox = min(aMax[0], bMax[0]) - max(aMin[0], bMin[0]) + minGap
      let oy = min(aMax[1], bMax[1]) - max(aMin[1], bMin[1]) + minGap
      let oz = min(aMax[2], bMax[2]) - max(aMin[2], bMin[2]) + minGap
      if ox > eps and oy > eps and oz > eps:
        inc result

# --- Watertight Chipped 3D Shard Mesh Generator ---

func axisCoord5(i: int, halfExt, bev: float32): float32 {.inline.} =
  case i
  of 0: -halfExt
  of 1: -(halfExt - bev)
  of 2: 0'f32
  of 3: halfExt - bev
  else: halfExt

func gridKey(ix, iy, iz: int): int {.inline.} =
  (ix * 5 + iy) * 5 + iz

func pushFacetTri(m: var RawShardMesh, p0, p1, p2: Vec3f,
                  uAxis, vAxis: Vec3f, uvScale: float32, interior: bool) =
  let e1 = vSub(p1, p0)
  let e2 = vSub(p2, p0)
  let n = vUnit(vCross(e1, e2))
  let base = int32(m.vertices.len)
  m.vertices.add p0
  m.vertices.add p1
  m.vertices.add p2
  m.normals.add n
  m.normals.add n
  m.normals.add n
  m.uv.add [vDot(p0, uAxis) * uvScale + 0.5'f32, vDot(p0, vAxis) * uvScale + 0.5'f32]
  m.uv.add [vDot(p1, uAxis) * uvScale + 0.5'f32, vDot(p1, vAxis) * uvScale + 0.5'f32]
  m.uv.add [vDot(p2, uAxis) * uvScale + 0.5'f32, vDot(p2, vAxis) * uvScale + 0.5'f32]
  m.triangles.add [base, base + 1, base + 2]
  m.isInterior.add interior

func buildShardMesh*(shard: ShardBody, bevel = 0.004'f32,
                     chipAmp = 0.008'f32): RawShardMesh =
  ## Generate a watertight, closed chipped 3D shard mesh centered at local origin [0, 0, 0].
  ## - Uses a shared 5x5x5 closed surface topology (98 unique surface vertices, 192 triangles)
  ##   so every edge is shared by exactly two triangles with opposite winding (zero cracks).
  ## - Intact outer faces (`shard.outerFaces[f] == true`) stay crisp and flat; freshly fractured
  ##   interior faces (`shard.outerFaces[f] == false`) receive deterministic chiseled rock facets.
  ## - `isInterior[triIdx]` flags freshly fractured vs intact outer triangles for dual-material shading.
  if shard.size[0] <= 0'f32 or shard.size[1] <= 0'f32 or shard.size[2] <= 0'f32:
    raise newException(ValueError, "buildShardMesh requires positive shard size")
  if not (isFiniteF32(bevel) and bevel >= 0'f32 and isFiniteF32(chipAmp) and chipAmp >= 0'f32):
    raise newException(ValueError, "buildShardMesh requires finite non-negative bevel and chipAmp")

  let hx = shard.size[0] * 0.5'f32
  let hy = shard.size[1] * 0.5'f32
  let hz = shard.size[2] * 0.5'f32
  let bx = clamp(bevel, hx * 0.03'f32, hx * 0.24'f32)
  let by = clamp(bevel, hy * 0.03'f32, hy * 0.24'f32)
  let bz = clamp(bevel, hz * 0.03'f32, hz * 0.24'f32)

  # Build shared 5x5x5 lattice vertex table (only surface nodes are referenced by triangles).
  var pts: array[125, Vec3f]
  for ix in 0 .. 4:
    for iy in 0 .. 4:
      for iz in 0 .. 4:
        let onX = (ix == 0 or ix == 4)
        let onY = (iy == 0 or iy == 4)
        let onZ = (iz == 0 or iz == 4)
        if not (onX or onY or onZ):
          continue

        var px = axisCoord5(ix, hx, bx)
        var py = axisCoord5(iy, hy, by)
        var pz = axisCoord5(iz, hz, bz)

        let extCount = ord(onX) + ord(onY) + ord(onZ)
        let pull = if extCount == 3: 0.65'f32 elif extCount == 2: 0.48'f32 else: 0'f32
        if pull > 0'f32:
          if ix == 0: px += bx * pull
          elif ix == 4: px -= bx * pull
          if iy == 0: py += by * pull
          elif iy == 4: py -= by * pull
          if iz == 0: pz += bz * pull
          elif iz == 4: pz -= bz * pull

        # Determine if this surface vertex touches any freshly fractured interior face.
        var touchesFractured = false
        var fracDir: Vec3f = [0'f32, 0'f32, 0'f32]
        if ix == 4 and not shard.outerFaces[FacePosX]:
          touchesFractured = true; fracDir[0] += 1'f32
        elif ix == 0 and not shard.outerFaces[FaceNegX]:
          touchesFractured = true; fracDir[0] -= 1'f32
        if iy == 4 and not shard.outerFaces[FacePosY]:
          touchesFractured = true; fracDir[1] += 1'f32
        elif iy == 0 and not shard.outerFaces[FaceNegY]:
          touchesFractured = true; fracDir[1] -= 1'f32
        if iz == 4 and not shard.outerFaces[FacePosZ]:
          touchesFractured = true; fracDir[2] += 1'f32
        elif iz == 0 and not shard.outerFaces[FaceNegZ]:
          touchesFractured = true; fracDir[2] -= 1'f32

        if touchesFractured and chipAmp > 0'f32 and extCount == 1:
          let vSalt = uint32(gridKey(ix, iy, iz) * 37 + 19)
          let rNorm = randSigned(shard.seed, vSalt)
          let rTan1 = randSigned(shard.seed, vSalt + 1009'u32)
          let rTan2 = randSigned(shard.seed, vSalt + 2017'u32)
          # Center face vertices take full chiseled rock relief; bevel shoulder vertices stay
          # strictly within +/- 0.22 * bevel so every bevel edge and corner stays convex and outward.
          let isCenterX = onX and (iy == 2 and iz == 2)
          let isCenterY = onY and (ix == 2 and iz == 2)
          let isCenterZ = onZ and (ix == 2 and iy == 2)
          let isFaceCenter = isCenterX or isCenterY or isCenterZ
          let nFactor = if isFaceCenter: rNorm * 0.75'f32 - 0.20'f32 else: rNorm * 0.40'f32

          if fracDir[0] != 0'f32:
            let lim = if isFaceCenter: min(chipAmp, hx * 0.20'f32)
                      else: min(chipAmp * 0.30'f32, bx * 0.22'f32)
            px += fracDir[0] * clamp(nFactor * chipAmp, -lim, lim * 0.55'f32)
          if fracDir[1] != 0'f32:
            let lim = if isFaceCenter: min(chipAmp, hy * 0.20'f32)
                      else: min(chipAmp * 0.30'f32, by * 0.22'f32)
            py += fracDir[1] * clamp(nFactor * chipAmp, -lim, lim * 0.55'f32)
          if fracDir[2] != 0'f32:
            let lim = if isFaceCenter: min(chipAmp, hz * 0.20'f32)
                      else: min(chipAmp * 0.30'f32, bz * 0.22'f32)
            pz += fracDir[2] * clamp(nFactor * chipAmp, -lim, lim * 0.55'f32)

          # Subtle craggy tangential displacement on face-center vertices only.
          if isFaceCenter:
            let tanAmp = min(chipAmp * 0.45'f32, min(hx, min(hy, hz)) * 0.14'f32)
            if not onX: px += rTan1 * tanAmp
            if not onY: py += rTan2 * tanAmp
            if not onZ: pz += (rTan1 - rTan2) * 0.5'f32 * tanAmp

        pts[gridKey(ix, iy, iz)] = [px, py, pz]

  result.vertices = newSeqOfCap[Vec3f](576)
  result.normals = newSeqOfCap[Vec3f](576)
  result.uv = newSeqOfCap[Vec2f](576)
  result.triangles = newSeqOfCap[array[3, int32]](192)
  result.isInterior = newSeqOfCap[bool](192)

  let uvScale = 1.0'f32 / max(0.05'f32, max(shard.size[0], max(shard.size[1], shard.size[2])))

  # Emit all 6 faces with strictly counter-clockwise outward winding:
  # Face 0 (+X): ix = 4, u along -Z (iz: 4->0), v along +Y (iy: 0->4) => u x v = (-Z) x (+Y) = +X
  for iy in 0 .. 3:
    for iz in 0 .. 3:
      let p00 = pts[gridKey(4, iy, 4 - iz)]
      let p10 = pts[gridKey(4, iy, 3 - iz)]
      let p11 = pts[gridKey(4, iy + 1, 3 - iz)]
      let p01 = pts[gridKey(4, iy + 1, 4 - iz)]
      let inter = not shard.outerFaces[FacePosX]
      let uA: Vec3f = [0'f32, 0'f32, -1'f32]
      let vA: Vec3f = [0'f32, 1'f32, 0'f32]
      pushFacetTri(result, p00, p10, p11, uA, vA, uvScale, inter)
      pushFacetTri(result, p00, p11, p01, uA, vA, uvScale, inter)

  # Face 1 (-X): ix = 0, u along +Z (iz: 0->4), v along +Y (iy: 0->4) => (+Z) x (+Y) = -X
  for iy in 0 .. 3:
    for iz in 0 .. 3:
      let p00 = pts[gridKey(0, iy, iz)]
      let p10 = pts[gridKey(0, iy, iz + 1)]
      let p11 = pts[gridKey(0, iy + 1, iz + 1)]
      let p01 = pts[gridKey(0, iy + 1, iz)]
      let inter = not shard.outerFaces[FaceNegX]
      let uA: Vec3f = [0'f32, 0'f32, 1'f32]
      let vA: Vec3f = [0'f32, 1'f32, 0'f32]
      pushFacetTri(result, p00, p10, p11, uA, vA, uvScale, inter)
      pushFacetTri(result, p00, p11, p01, uA, vA, uvScale, inter)

  # Face 2 (+Y): iy = 4, u along +X (ix: 0->4), v along -Z (iz: 4->0) => (+X) x (-Z) = +Y
  for ix in 0 .. 3:
    for iz in 0 .. 3:
      let p00 = pts[gridKey(ix, 4, 4 - iz)]
      let p10 = pts[gridKey(ix + 1, 4, 4 - iz)]
      let p11 = pts[gridKey(ix + 1, 4, 3 - iz)]
      let p01 = pts[gridKey(ix, 4, 3 - iz)]
      let inter = not shard.outerFaces[FacePosY]
      let uA: Vec3f = [1'f32, 0'f32, 0'f32]
      let vA: Vec3f = [0'f32, 0'f32, -1'f32]
      pushFacetTri(result, p00, p10, p11, uA, vA, uvScale, inter)
      pushFacetTri(result, p00, p11, p01, uA, vA, uvScale, inter)

  # Face 3 (-Y): iy = 0, u along +X (ix: 0->4), v along +Z (iz: 0->4) => (+X) x (+Z) = -Y
  for ix in 0 .. 3:
    for iz in 0 .. 3:
      let p00 = pts[gridKey(ix, 0, iz)]
      let p10 = pts[gridKey(ix + 1, 0, iz)]
      let p11 = pts[gridKey(ix + 1, 0, iz + 1)]
      let p01 = pts[gridKey(ix, 0, iz + 1)]
      let inter = not shard.outerFaces[FaceNegY]
      let uA: Vec3f = [1'f32, 0'f32, 0'f32]
      let vA: Vec3f = [0'f32, 0'f32, 1'f32]
      pushFacetTri(result, p00, p10, p11, uA, vA, uvScale, inter)
      pushFacetTri(result, p00, p11, p01, uA, vA, uvScale, inter)

  # Face 4 (+Z): iz = 4, u along +X (ix: 0->4), v along +Y (iy: 0->4) => (+X) x (+Y) = +Z
  for ix in 0 .. 3:
    for iy in 0 .. 3:
      let p00 = pts[gridKey(ix, iy, 4)]
      let p10 = pts[gridKey(ix + 1, iy, 4)]
      let p11 = pts[gridKey(ix + 1, iy + 1, 4)]
      let p01 = pts[gridKey(ix, iy + 1, 4)]
      let inter = not shard.outerFaces[FacePosZ]
      let uA: Vec3f = [1'f32, 0'f32, 0'f32]
      let vA: Vec3f = [0'f32, 1'f32, 0'f32]
      pushFacetTri(result, p00, p10, p11, uA, vA, uvScale, inter)
      pushFacetTri(result, p00, p11, p01, uA, vA, uvScale, inter)

  # Face 5 (-Z): iz = 0, u along -X (ix: 4->0), v along +Y (iy: 0->4) => (-X) x (+Y) = -Z
  for ix in 0 .. 3:
    for iy in 0 .. 3:
      let p00 = pts[gridKey(4 - ix, iy, 0)]
      let p10 = pts[gridKey(3 - ix, iy, 0)]
      let p11 = pts[gridKey(3 - ix, iy + 1, 0)]
      let p01 = pts[gridKey(4 - ix, iy + 1, 0)]
      let inter = not shard.outerFaces[FaceNegZ]
      let uA: Vec3f = [-1'f32, 0'f32, 0'f32]
      let vA: Vec3f = [0'f32, 1'f32, 0'f32]
      pushFacetTri(result, p00, p10, p11, uA, vA, uvScale, inter)
      pushFacetTri(result, p00, p11, p01, uA, vA, uvScale, inter)

# --- Impact VFX Cue Extraction (Debounced Volumetric Dust & Sparks) ---

func extractImpactVfxCues*(
    hits: openArray[tuple[tick: int64, pos: Vec3f, impulse: float32, speed: float32]],
    minImpulse = 1.5'f32,
    debounceTicks = 2400'i64,
    spatialMergeRadius = 0.35'f32,
    baseRadius = 0.24'f32,
    maxRadius = 1.40'f32,
    maxCues = 32): seq[DebrisCloudCue] =
  ## Filter and spatio-temporally debounce physics collision strikes into `DebrisCloudCue` bursts
  ## suitable for spawning volumetric dust clouds, ballistic sparks, and layered impact foley.
  if not (isFiniteF32(minImpulse) and minImpulse >= 0'f32):
    raise newException(ValueError, "minImpulse must be finite and non-negative")
  if debounceTicks < 0'i64 or maxCues < 1:
    raise newException(ValueError, "debounceTicks must be >= 0 and maxCues >= 1")

  let refImpulse = max(minImpulse, 0.25'f32)
  for h in hits:
    if not (isFiniteV3(h.pos) and isFiniteF32(h.impulse) and isFiniteF32(h.speed)):
      continue
    if h.impulse < minImpulse or h.tick < 0'i64:
      continue

    let normImp = max(0.1'f32, h.impulse / refImpulse)
    let speedBoost = 0.65'f32 + 0.14'f32 * clamp(h.speed, 0'f32, 25'f32)
    let intensity = clamp(pow(normImp, 0.55'f32) * speedBoost, 0.15'f32, 4.5'f32)
    let radius = clamp(baseRadius * pow(max(1.0'f32, normImp), 0.28'f32), baseRadius, maxRadius)

    var merged = false
    for i in countdown(result.high, 0):
      let dt = abs(h.tick - result[i].tick)
      if dt <= debounceTicks:
        let dist = vLen(vSub(h.pos, result[i].pos))
        if spatialMergeRadius <= 0'f32 or dist <= spatialMergeRadius:
          if intensity > result[i].intensity:
            result[i].intensity = intensity
            result[i].radius = max(result[i].radius, radius)
            result[i].pos = h.pos
          merged = true
          break
      elif h.tick - result[i].tick > debounceTicks:
        # Assuming roughly chronological hits, stop scanning once well outside debounce window.
        break

    if not merged and result.len < maxCues:
      result.add DebrisCloudCue(
        tick: h.tick,
        pos: h.pos,
        intensity: intensity,
        radius: radius
      )
