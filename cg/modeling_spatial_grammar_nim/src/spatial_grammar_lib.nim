## Pure 3D Spatial Composition Algebra, Split Grammar & Rig Envelope Solver.
##
## Coordinate Frame (Cartesian, right-handed):
## - Origin: local center of the root assembly or rigid part envelope.
## - +X: right (starboard), +Y: vertically up, +Z: forward toward viewer.
## - Face bases: for each `FaceDir`, `(tangentU, tangentV, normal)` forms a
##   right-handed orthonormal triad with `normal` pointing strictly outward.
## - Units: consistent caller length units (metres or millimetres); all sizes,
##   gaps, bevels, and fit tolerances are explicit caller parameters.
import std/math

type
  Vec2f* = array[2, float32]
  Vec3f* = array[3, float32]

  SplitAxis* = enum
    axisX
    axisY
    axisZ

  FaceDir* = enum
    facePosX
    faceNegX
    facePosY
    faceNegY
    facePosZ
    faceNegZ

  SpatialBox* = object
    center*: Vec3f ## Box center in caller length units.
    size*: Vec3f   ## Full (width, height, depth) dimensions (> 0).
    tag*: string   ## Optional semantic label for downstream styling.

  FaceFrame* = object
    center*: Vec3f   ## Center point lying directly on the face plane.
    normal*: Vec3f   ## Unit outward face normal.
    tangentU*: Vec3f ## Unit horizontal-like axis spanning face width.
    tangentV*: Vec3f ## Unit vertical-like axis spanning face height.
    width*: float32  ## Extent along `tangentU`.
    height*: float32 ## Extent along `tangentV`.
    depth*: float32  ## Box extent along `normal`.
    face*: FaceDir

  SocketPose* = object
    pos*: Vec3f      ## Anchor position in box coordinates.
    normal*: Vec3f   ## Unit outward orientation normal.
    tangentU*: Vec3f ## Unit local U tangent.
    tangentV*: Vec3f ## Unit local V tangent.
    index*: int      ## Zero-based station index.
    tag*: string

  FaceFrameBoxes* = object
    rails*: array[4, SpatialBox] ## Top, bottom, left, right border rails.
    opening*: SpatialBox         ## Exact interior opening volume between rails.

  OverlapHit* = object
    first*, second*: int
    tagA*, tagB*: string
    penetration*: float32 ## Maximum axis-aligned overlap depth (> 0).

  RigPartInput* = object
    name*: string
    center*: Vec3f ## Rest world/assembly center of the rigid box.
    size*: Vec3f   ## Full box extents (X, Y, Z) (> 0).
    mass*: float32 ## Mass in kg (0 for static/fixed support).

  RigJointInput* = object
    support*: string ## Name of parent/supporting body.
    load*: string    ## Name of child/driven body.
    point*: Vec3f    ## Hinge pivot in rest world/assembly coordinates.
    axis*: Vec3f     ## Hinge rotation axis direction.

  HingeMount* = object
    partner*: string
    isLoad*: bool
    localPoint*: Vec3f    ## Pivot expressed in this body's local frame.
    localAxis*: Vec3f     ## Unit hinge axis in this body's local frame.
    collarRadius*: float32 ## Suggested machined collar outer radius.
    collarLength*: float32 ## Suggested collar span along `localAxis`.
    face*: FaceDir        ## Nearest face of this body facing the pivot.

  StrutLink* = object
    support*: string
    load*: string
    supportLug*: Vec3f   ## Actuator anchor in support body's local frame.
    loadLug*: Vec3f      ## Actuator anchor in load body's local frame.
    restLength*: float32 ## Distance between lugs in rest pose.
    rodRadius*: float32  ## Suggested hydraulic rod radius.

  RigEnvelope* = object
    name*: string
    localBox*: SpatialBox      ## Part box centered at local origin [0, 0, 0].
    worldBox*: SpatialBox      ## Part box in rest world/assembly coordinates.
    mass*: float32
    hinges*: seq[HingeMount]
    blockedFaces*: set[FaceDir] ## Faces adjacent to a hinge pivot.

  RawMeshData* = object
    vertices*: seq[Vec3f]
    normals*: seq[Vec3f]
    uv*: seq[Vec2f]
    triangles*: seq[array[3, int32]]

  HullStation* = object
    t*: float32         ## Normalized station along extrusion axis in [0, 1].
    scaleU*: float32    ## Width scale along face tangentU (> 0).
    scaleV*: float32    ## Height scale along face tangentV (> 0).
    shiftU*: float32    ## Center shift in normalized face U units.
    shiftV*: float32    ## Center shift in normalized face V units.
    roundness*: float32 ## Cross-section shape in [0=chamfered rect, 1=ellipse].

  OrientedSlab* = object
    center*: Vec3f
    axisX*, axisY*, axisZ*: Vec3f ## Orthonormal right-handed local frame.
    size*: Vec3f                  ## Full extents along axisX, axisY, axisZ.
    tag*: string

  HoseLink* = object
    support*, load*: string
    supportPort*: Vec3f  ## Fitting anchor in support body's local frame.
    loadPort*: Vec3f     ## Fitting anchor in load body's local frame.
    bowLocal*: Vec3f     ## Preferred arch bow direction in support local frame.
    stockLength*: float32 ## Cut hose length (> span for smooth slack arch).
    hoseRadius*: float32  ## Outer hydraulic hose radius.

# ---------------------------------------------------------------------------
# Vector helpers
# ---------------------------------------------------------------------------
func vAdd*(a, b: Vec3f): Vec3f {.inline.} =
  [a[0] + b[0], a[1] + b[1], a[2] + b[2]]

func vSub*(a, b: Vec3f): Vec3f {.inline.} =
  [a[0] - b[0], a[1] - b[1], a[2] - b[2]]

func vScale*(a: Vec3f, s: float32): Vec3f {.inline.} =
  [a[0] * s, a[1] * s, a[2] * s]

func vDot*(a, b: Vec3f): float32 {.inline.} =
  a[0] * b[0] + a[1] * b[1] + a[2] * b[2]

func vCross*(a, b: Vec3f): Vec3f {.inline.} =
  [
    a[1] * b[2] - a[2] * b[1],
    a[2] * b[0] - a[0] * b[2],
    a[0] * b[1] - a[1] * b[0]
  ]

func vLen*(a: Vec3f): float32 {.inline.} =
  sqrt(vDot(a, a))

func vUnit*(a: Vec3f): Vec3f =
  let n = vLen(a)
  if n <= 1e-12'f32 or classify(n) in {fcNan, fcInf, fcNegInf}:
    raise newException(ValueError, "Cannot normalize zero or non-finite vector")
  vScale(a, 1'f32 / n)

func isFiniteVec(v: Vec3f): bool {.inline.} =
  for c in v:
    if classify(c) in {fcNan, fcInf, fcNegInf}:
      return false
  true

# ---------------------------------------------------------------------------
# Box construction & semantic face queries
# ---------------------------------------------------------------------------
func makeBox*(center, size: Vec3f, tag = ""): SpatialBox =
  ## Create a validated axis-aligned spatial box.
  if not isFiniteVec(center) or not isFiniteVec(size):
    raise newException(ValueError, "SpatialBox center and size must be finite")
  if size[0] <= 0'f32 or size[1] <= 0'f32 or size[2] <= 0'f32:
    raise newException(ValueError, "SpatialBox dimensions must be strictly positive")
  SpatialBox(center: center, size: size, tag: tag)

func originBox*(size: Vec3f, tag = ""): SpatialBox =
  ## Convenience box centered at `[0, 0, 0]`.
  makeBox([0'f32, 0'f32, 0'f32], size, tag)

func boxMin*(b: SpatialBox): Vec3f {.inline.} =
  [b.center[0] - b.size[0] * 0.5'f32,
   b.center[1] - b.size[1] * 0.5'f32,
   b.center[2] - b.size[2] * 0.5'f32]

func boxMax*(b: SpatialBox): Vec3f {.inline.} =
  [b.center[0] + b.size[0] * 0.5'f32,
   b.center[1] + b.size[1] * 0.5'f32,
   b.center[2] + b.size[2] * 0.5'f32]

func faceDirVector*(d: FaceDir): Vec3f {.inline.} =
  case d
  of facePosX: [1'f32, 0'f32, 0'f32]
  of faceNegX: [-1'f32, 0'f32, 0'f32]
  of facePosY: [0'f32, 1'f32, 0'f32]
  of faceNegY: [0'f32, -1'f32, 0'f32]
  of facePosZ: [0'f32, 0'f32, 1'f32]
  of faceNegZ: [0'f32, 0'f32, -1'f32]

func oppositeFace*(d: FaceDir): FaceDir {.inline.} =
  case d
  of facePosX: faceNegX
  of faceNegX: facePosX
  of facePosY: faceNegY
  of faceNegY: facePosY
  of facePosZ: faceNegZ
  of faceNegZ: facePosZ

func faceAxisIndex*(d: FaceDir): int {.inline.} =
  case d
  of facePosX, faceNegX: 0
  of facePosY, faceNegY: 1
  of facePosZ, faceNegZ: 2

func dominantFace*(v: Vec3f): FaceDir =
  ## Pick the face direction most aligned with vector `v`.
  let ax = abs(v[0])
  let ay = abs(v[1])
  let az = abs(v[2])
  if ax >= ay and ax >= az:
    if v[0] >= 0'f32: facePosX else: faceNegX
  elif ay >= ax and ay >= az:
    if v[1] >= 0'f32: facePosY else: faceNegY
  else:
    if v[2] >= 0'f32: facePosZ else: faceNegZ

func faceFrame*(b: SpatialBox, face: FaceDir): FaceFrame =
  ## Compute right-handed `(tangentU, tangentV, normal)` frame and extents for `face`.
  let sx = b.size[0]
  let sy = b.size[1]
  let sz = b.size[2]
  case face
  of facePosZ:
    result = FaceFrame(
      center: vAdd(b.center, [0'f32, 0'f32, sz * 0.5'f32]),
      normal: [0'f32, 0'f32, 1'f32],
      tangentU: [1'f32, 0'f32, 0'f32],
      tangentV: [0'f32, 1'f32, 0'f32],
      width: sx, height: sy, depth: sz, face: face)
  of faceNegZ:
    result = FaceFrame(
      center: vAdd(b.center, [0'f32, 0'f32, -sz * 0.5'f32]),
      normal: [0'f32, 0'f32, -1'f32],
      tangentU: [-1'f32, 0'f32, 0'f32],
      tangentV: [0'f32, 1'f32, 0'f32],
      width: sx, height: sy, depth: sz, face: face)
  of facePosX:
    result = FaceFrame(
      center: vAdd(b.center, [sx * 0.5'f32, 0'f32, 0'f32]),
      normal: [1'f32, 0'f32, 0'f32],
      tangentU: [0'f32, 0'f32, -1'f32],
      tangentV: [0'f32, 1'f32, 0'f32],
      width: sz, height: sy, depth: sx, face: face)
  of faceNegX:
    result = FaceFrame(
      center: vAdd(b.center, [-sx * 0.5'f32, 0'f32, 0'f32]),
      normal: [-1'f32, 0'f32, 0'f32],
      tangentU: [0'f32, 0'f32, 1'f32],
      tangentV: [0'f32, 1'f32, 0'f32],
      width: sz, height: sy, depth: sx, face: face)
  of facePosY:
    result = FaceFrame(
      center: vAdd(b.center, [0'f32, sy * 0.5'f32, 0'f32]),
      normal: [0'f32, 1'f32, 0'f32],
      tangentU: [1'f32, 0'f32, 0'f32],
      tangentV: [0'f32, 0'f32, -1'f32],
      width: sx, height: sz, depth: sy, face: face)
  of faceNegY:
    result = FaceFrame(
      center: vAdd(b.center, [0'f32, -sy * 0.5'f32, 0'f32]),
      normal: [0'f32, -1'f32, 0'f32],
      tangentU: [1'f32, 0'f32, 0'f32],
      tangentV: [0'f32, 0'f32, 1'f32],
      width: sx, height: sz, depth: sy, face: face)

func faceSocket*(b: SpatialBox, face: FaceDir, u = 0'f32, v = 0'f32,
                 offset = 0'f32, tag = ""): SocketPose =
  ## Query a point on `face` using normalized coordinates `u, v` in `[-1, 1]`
  ## and outward normal standoff `offset` (in caller length units).
  let f = faceFrame(b, face)
  let p = vAdd(
    vAdd(f.center, vScale(f.tangentU, u * f.width * 0.5'f32)),
    vAdd(vScale(f.tangentV, v * f.height * 0.5'f32), vScale(f.normal, offset)))
  SocketPose(pos: p, normal: f.normal, tangentU: f.tangentU, tangentV: f.tangentV,
             index: 0, tag: tag)

func edgeSegment*(b: SpatialBox, faceA, faceB: FaceDir,
                  margin = 0'f32): tuple[startPt, endPt: Vec3f] =
  ## Return the 3D segment where two orthogonal faces meet, inset from each end by `margin`.
  let idxA = faceAxisIndex(faceA)
  let idxB = faceAxisIndex(faceB)
  if idxA == idxB:
    raise newException(ValueError, "edgeSegment requires two orthogonal faces")
  let idxC = 3 - idxA - idxB
  let halfRun = b.size[idxC] * 0.5'f32 - margin
  if halfRun <= 0'f32:
    raise newException(ValueError, "edgeSegment margin exceeds half edge length")
  let nA = faceDirVector(faceA)
  let nB = faceDirVector(faceB)
  var mid = b.center
  mid[idxA] += nA[idxA] * b.size[idxA] * 0.5'f32
  mid[idxB] += nB[idxB] * b.size[idxB] * 0.5'f32
  var p0 = mid
  var p1 = mid
  p0[idxC] -= halfRun
  p1[idxC] += halfRun
  (p0, p1)

# ---------------------------------------------------------------------------
# Relative mating & attachment (zero manual coordinate math)
# ---------------------------------------------------------------------------
func sizeInFaceCoords(size: Vec3f, f: FaceFrame): tuple[w, h, d: float32] {.inline.} =
  let w = abs(vDot(size, f.tangentU))
  let h = abs(vDot(size, f.tangentV))
  let d = abs(vDot(size, f.normal))
  (w, h, d)

func attachOn*(host: SpatialBox, face: FaceDir, size: Vec3f,
               alignU = 0'f32, alignV = 0'f32,
               inset = 0'f32, fitTolerance = 0'f32,
               tag = ""): SpatialBox =
  ## Mount a child box of full dimensions `size` flush against `host`'s `face`.
  ## - `alignU`, `alignV` in `[-1, 1]`: `-1` aligns flush with the `-U/-V` edge,
  ##   `0` centers, `+1` aligns flush with the `+U/+V` edge.
  ## - `inset`: distance embedded inward into `host` along `-normal` (caller units).
  ## - `fitTolerance`: assembly clearance gap outward along `+normal` (caller units).
  discard makeBox([0'f32, 0'f32, 0'f32], size)
  let f = faceFrame(host, face)
  let (cw, ch, cd) = sizeInFaceCoords(size, f)
  let shiftU = alignU * (f.width - cw) * 0.5'f32
  let shiftV = alignV * (f.height - ch) * 0.5'f32
  let shiftN = cd * 0.5'f32 + fitTolerance - inset
  let c = vAdd(
    vAdd(f.center, vScale(f.tangentU, shiftU)),
    vAdd(vScale(f.tangentV, shiftV), vScale(f.normal, shiftN)))
  makeBox(c, size, tag)

func hingedAttachment*(host: SpatialBox, face: FaceDir, edgeDir: FaceDir,
                       size: Vec3f, gap = 0.004'f32, align = 0'f32,
                       hingeOffset = 0'f32,
                       tag = ""): tuple[child: SpatialBox, pivot: Vec3f, axis: Vec3f] =
  ## Attach a rigid child box flush to `host`'s `face` with clearance `gap` (caller units)
  ## and place a hinge along the edge pointing toward `edgeDir` (orthogonal to `face`).
  ## Returns the child box, hinge `pivot` point, and unit right-handed hinge `axis`.
  let idxF = faceAxisIndex(face)
  let idxE = faceAxisIndex(edgeDir)
  if idxF == idxE:
    raise newException(ValueError, "hingedAttachment requires edgeDir orthogonal to face")
  let f = faceFrame(host, face)
  let eVec = faceDirVector(edgeDir)
  let axisVec = vUnit(vCross(f.normal, eVec))
  # Determine how align maps onto U/V: align runs along axisVec, while edgeDir aligns flush (+1/-1).
  let dotEU = vDot(eVec, f.tangentU)
  let dotEV = vDot(eVec, f.tangentV)
  let dotAU = vDot(axisVec, f.tangentU)
  let dotAV = vDot(axisVec, f.tangentV)
  var alignU = 0'f32
  var alignV = 0'f32
  if abs(dotEU) > 0.5'f32:
    alignU = if dotEU > 0'f32: 1'f32 else: -1'f32
    alignV = align * (if dotAV >= 0'f32: 1'f32 else: -1'f32)
  else:
    alignV = if dotEV > 0'f32: 1'f32 else: -1'f32
    alignU = align * (if dotAU >= 0'f32: 1'f32 else: -1'f32)
  let child = attachOn(host, face, size, alignU = alignU, alignV = alignV,
                       inset = 0'f32, fitTolerance = gap, tag = tag)
  # Pivot lies at the midpoint of the clearance gap along the shared edge.
  let (cw, ch, _) = sizeInFaceCoords(size, f)
  let edgeExtent = if abs(dotEU) > 0.5'f32: min(f.width, cw) else: min(f.height, ch)
  let seamCenter = vAdd(
    vAdd(f.center, vScale(f.normal, gap * 0.5'f32)),
    vAdd(
      vScale(f.tangentU, alignU * (f.width - cw) * 0.5'f32),
      vScale(f.tangentV, alignV * (f.height - ch) * 0.5'f32)))
  let pivot = vAdd(
    vAdd(seamCenter, vScale(eVec, edgeExtent * 0.5'f32)),
    vScale(axisVec, hingeOffset))
  (child, pivot, axisVec)

func insetBox*(host: SpatialBox, marginX, marginY, marginZ: float32, tag = ""): SpatialBox =
  ## Shrink `host` symmetrically on each axis by `marginX/Y/Z` per side.
  let ns: Vec3f = [
    host.size[0] - 2'f32 * marginX,
    host.size[1] - 2'f32 * marginY,
    host.size[2] - 2'f32 * marginZ
  ]
  makeBox(host.center, ns, if tag.len > 0: tag else: host.tag)

func mirrorBoxX*(b: SpatialBox, tag = ""): SpatialBox =
  ## Mirror a box across the YZ plane (`X -> -X`).
  makeBox([-b.center[0], b.center[1], b.center[2]], b.size,
          if tag.len > 0: tag else: b.tag)

# ---------------------------------------------------------------------------
# 3D Split-Grammar Subdivision & Face Framing
# ---------------------------------------------------------------------------
func splitAxis*(b: SpatialBox, axis: SplitAxis, ratios: openArray[float32],
                gap = 0'f32, tags: openArray[string] = []): seq[SpatialBox] =
  ## Subdivide `b` along `axis` according to positive `ratios`, inserting `gap`
  ## between adjacent cells (caller length units).
  if ratios.len == 0:
    raise newException(ValueError, "splitAxis requires at least one ratio")
  if gap < 0'f32 or classify(gap) in {fcNan, fcInf, fcNegInf}:
    raise newException(ValueError, "splitAxis gap must be finite and >= 0")
  var totalRatio = 0'f32
  for r in ratios:
    if r <= 0'f32 or classify(r) in {fcNan, fcInf, fcNegInf}:
      raise newException(ValueError, "splitAxis ratios must be finite and > 0")
    totalRatio += r
  let idx = ord(axis)
  let totalGap = gap * float32(ratios.len - 1)
  let usable = b.size[idx] - totalGap
  if usable <= 0'f32:
    raise newException(ValueError, "splitAxis gap exceeds box extent")
  result = newSeqOfCap[SpatialBox](ratios.len)
  var cursor = b.center[idx] - b.size[idx] * 0.5'f32
  for i, r in ratios:
    let segLen = usable * (r / totalRatio)
    var c = b.center
    var s = b.size
    c[idx] = cursor + segLen * 0.5'f32
    s[idx] = segLen
    let label = if i < tags.len: tags[i]
                elif b.tag.len > 0: b.tag & "_" & $i
                else: "cell_" & $i
    result.add makeBox(c, s, label)
    cursor += segLen + gap

func repeatAxis*(b: SpatialBox, axis: SplitAxis, count: int,
                 gap = 0'f32, tagPrefix = ""): seq[SpatialBox] =
  ## Partition `b` into `count` equal cells along `axis` separated by `gap`.
  if count < 1:
    raise newException(ValueError, "repeatAxis count must be >= 1")
  var ratios = newSeq[float32](count)
  var tags = newSeq[string](count)
  let prefix = if tagPrefix.len > 0: tagPrefix else: (if b.tag.len > 0: b.tag else: "bay")
  for i in 0 ..< count:
    ratios[i] = 1'f32
    tags[i] = prefix & "_" & $i
  splitAxis(b, axis, ratios, gap, tags)

func boxFromFacePatch(f: FaceFrame, centerU, centerV, w, h, depth, inset: float32,
                      tag: string): SpatialBox =
  let c = vAdd(
    vAdd(f.center, vScale(f.tangentU, centerU)),
    vAdd(vScale(f.tangentV, centerV), vScale(f.normal, depth * 0.5'f32 - inset)))
  var size: Vec3f = [0'f32, 0'f32, 0'f32]
  for k in 0 .. 2:
    size[k] = abs(f.tangentU[k]) * w + abs(f.tangentV[k]) * h + abs(f.normal[k]) * depth
  makeBox(c, size, tag)

func gridFace*(host: SpatialBox, face: FaceDir, cols, rows: int, depth: float32,
               gapU = 0'f32, gapV = 0'f32, inset = 0'f32,
               marginU = 0'f32, marginV = 0'f32,
               tagPrefix = ""): seq[SpatialBox] =
  ## Generate a `cols x rows` panel/louvre/window grid mounted on `host`'s `face`.
  if cols < 1 or rows < 1:
    raise newException(ValueError, "gridFace requires cols >= 1 and rows >= 1")
  if depth <= 0'f32 or gapU < 0'f32 or gapV < 0'f32 or marginU < 0'f32 or marginV < 0'f32:
    raise newException(ValueError, "gridFace dimensions/gaps/margins are invalid")
  let f = faceFrame(host, face)
  let usableW = f.width - 2'f32 * marginU - gapU * float32(cols - 1)
  let usableH = f.height - 2'f32 * marginV - gapV * float32(rows - 1)
  if usableW <= 0'f32 or usableH <= 0'f32:
    raise newException(ValueError, "gridFace margins and gaps exceed face dimensions")
  let cellW = usableW / float32(cols)
  let cellH = usableH / float32(rows)
  let prefix = if tagPrefix.len > 0: tagPrefix else: "grid"
  result = newSeqOfCap[SpatialBox](cols * rows)
  for r in 0 ..< rows:
    let cv = -f.height * 0.5'f32 + marginV + cellH * 0.5'f32 + float32(r) * (cellH + gapV)
    for c in 0 ..< cols:
      let cu = -f.width * 0.5'f32 + marginU + cellW * 0.5'f32 + float32(c) * (cellW + gapU)
      result.add boxFromFacePatch(f, cu, cv, cellW, cellH, depth, inset,
                                  prefix & "_" & $r & "_" & $c)

func frameFace*(host: SpatialBox, face: FaceDir, border, depth: float32,
                inset = 0'f32, tagPrefix = ""): FaceFrameBoxes =
  ## Build 4 non-overlapping perimeter rails + the exact interior opening on `face`.
  if border <= 0'f32 or depth <= 0'f32:
    raise newException(ValueError, "frameFace border and depth must be > 0")
  let f = faceFrame(host, face)
  let innerW = f.width - 2'f32 * border
  let innerH = f.height - 2'f32 * border
  if innerW <= 0'f32 or innerH <= 0'f32:
    raise newException(ValueError, "frameFace border exceeds half face dimension")
  let prefix = if tagPrefix.len > 0: tagPrefix else: "frame"
  let topV = (f.height - border) * 0.5'f32
  let botV = -topV
  let sideU = (f.width - border) * 0.5'f32
  result.rails[0] = boxFromFacePatch(f, 0'f32, topV, f.width, border, depth, inset, prefix & "_top")
  result.rails[1] = boxFromFacePatch(f, 0'f32, botV, f.width, border, depth, inset, prefix & "_bottom")
  result.rails[2] = boxFromFacePatch(f, -sideU, 0'f32, border, innerH, depth, inset, prefix & "_left")
  result.rails[3] = boxFromFacePatch(f, sideU, 0'f32, border, innerH, depth, inset, prefix & "_right")
  result.opening = boxFromFacePatch(f, 0'f32, 0'f32, innerW, innerH, depth, inset, prefix & "_opening")

func edgeFasteners*(host: SpatialBox, face: FaceDir, insetFromEdge, pitch: float32,
                    minPerEdge = 2, normalOffset = 0'f32,
                    tagPrefix = ""): seq[SocketPose] =
  ## Place bolt/rivet/stud sockets around the perimeter of `face` with no duplicate corners.
  if insetFromEdge < 0'f32 or pitch <= 0'f32 or minPerEdge < 2:
    raise newException(ValueError, "Invalid edgeFasteners parameters")
  let f = faceFrame(host, face)
  let spanU = f.width - 2'f32 * insetFromEdge
  let spanV = f.height - 2'f32 * insetFromEdge
  if spanU <= 0'f32 or spanV <= 0'f32:
    raise newException(ValueError, "edgeFasteners inset exceeds half face size")
  let countU = max(minPerEdge, int(floor(spanU / pitch)) + 1)
  let countV = max(minPerEdge, int(floor(spanV / pitch)) + 1)
  let halfU = spanU * 0.5'f32
  let halfV = spanV * 0.5'f32
  let prefix = if tagPrefix.len > 0: tagPrefix else: "fastener"
  var idx = 0
  template addAt(cu, cv: float32) =
    let p = vAdd(
      vAdd(f.center, vScale(f.tangentU, cu)),
      vAdd(vScale(f.tangentV, cv), vScale(f.normal, normalOffset)))
    result.add SocketPose(pos: p, normal: f.normal, tangentU: f.tangentU,
                          tangentV: f.tangentV, index: idx, tag: prefix & "_" & $idx)
    inc idx
  # Bottom and top edges (including all 4 corners).
  for i in 0 ..< countU:
    let t = float32(i) / float32(countU - 1)
    let cu = -halfU + t * spanU
    addAt(cu, -halfV)
    addAt(cu, halfV)
  # Left and right interior points (excluding corners).
  for j in 1 ..< (countV - 1):
    let t = float32(j) / float32(countV - 1)
    let cv = -halfV + t * spanV
    addAt(-halfU, cv)
    addAt(halfU, cv)

# ---------------------------------------------------------------------------
# Clearance audit
# ---------------------------------------------------------------------------
func checkClearance*(boxes: openArray[SpatialBox], minGap = 0'f32): seq[OverlapHit] =
  ## Detect any pair of boxes closer than `minGap` on all three axes simultaneously.
  for i in 0 ..< boxes.len:
    let aMin = boxMin(boxes[i])
    let aMax = boxMax(boxes[i])
    for j in (i + 1) ..< boxes.len:
      let bMin = boxMin(boxes[j])
      let bMax = boxMax(boxes[j])
      let ox = min(aMax[0], bMax[0]) - max(aMin[0], bMin[0]) + minGap
      let oy = min(aMax[1], bMax[1]) - max(aMin[1], bMin[1]) + minGap
      let oz = min(aMax[2], bMax[2]) - max(aMin[2], bMin[2]) + minGap
      if ox > 1e-6'f32 and oy > 1e-6'f32 and oz > 1e-6'f32:
        result.add OverlapHit(
          first: i, second: j,
          tagA: boxes[i].tag, tagB: boxes[j].tag,
          penetration: min(ox, min(oy, oz)))

# ---------------------------------------------------------------------------
# Articulated Physics-Rig Envelope & Actuator Derivation
# ---------------------------------------------------------------------------
func findPartIdx(parts: openArray[RigPartInput], name: string): int =
  for i, p in parts:
    if p.name == name:
      return i
  -1

func clampedToBoxFace(localPt: Vec3f, size: Vec3f, margin: float32): Vec3f =
  let hx = max(size[0] * 0.5'f32 - margin, 0'f32)
  let hy = max(size[1] * 0.5'f32 - margin, 0'f32)
  let hz = max(size[2] * 0.5'f32 - margin, 0'f32)
  [clamp(localPt[0], -hx, hx), clamp(localPt[1], -hy, hy), clamp(localPt[2], -hz, hz)]

func buildRigEnvelopes*(parts: openArray[RigPartInput], joints: openArray[RigJointInput],
                        collarClearance = 0.004'f32,
                        leverArmFraction = 0.35'f32): tuple[envelopes: seq[RigEnvelope], struts: seq[StrutLink]] =
  ## Derive local/world cladding envelopes, machined hinge collar mounts, blocked hinge
  ## faces, and paired hydraulic actuator lug sockets directly from a rigid-body rig.
  ## - `collarClearance`: clearance margin for hinge collar sizing (caller length units).
  ## - `leverArmFraction`: fraction of body half-extent used to offset actuator lugs from pivot.
  var envs = newSeq[RigEnvelope](parts.len)
  for i, p in parts:
    envs[i] = RigEnvelope(
      name: p.name,
      localBox: originBox(p.size, p.name),
      worldBox: makeBox(p.center, p.size, p.name),
      mass: p.mass,
      hinges: @[],
      blockedFaces: {})
  var struts: seq[StrutLink] = @[]
  for j in joints:
    let ia = findPartIdx(parts, j.support)
    let ib = findPartIdx(parts, j.load)
    if ia < 0 or ib < 0:
      raise newException(ValueError, "Joint references unknown part: " & j.support & " -> " & j.load)
    let pa = parts[ia]
    let pb = parts[ib]
    let ax = vUnit(j.axis)
    let locA = vSub(j.point, pa.center)
    let locB = vSub(j.point, pb.center)
    let faceA = dominantFace(locA)
    let faceB = dominantFace(locB)
    let minDimA = min(pa.size[0], min(pa.size[1], pa.size[2]))
    let minDimB = min(pb.size[0], min(pb.size[1], pb.size[2]))
    let sharedMin = min(minDimA, minDimB)
    let radius = max(sharedMin * 0.16'f32 - collarClearance * 0.5'f32, sharedMin * 0.08'f32)
    let spanA = abs(vDot(pa.size, ax))
    let spanB = abs(vDot(pb.size, ax))
    let collarLen = max(min(spanA, spanB) * 0.72'f32 - collarClearance, radius * 1.4'f32)
    envs[ia].hinges.add HingeMount(
      partner: pb.name, isLoad: false,
      localPoint: locA, localAxis: ax,
      collarRadius: radius, collarLength: collarLen, face: faceA)
    envs[ib].hinges.add HingeMount(
      partner: pa.name, isLoad: true,
      localPoint: locB, localAxis: ax,
      collarRadius: radius, collarLength: collarLen, face: faceB)
    envs[ia].blockedFaces.incl faceA
    envs[ib].blockedFaces.incl faceB

    # Derive an exposed mechanical actuator lug pair with real lever arm on both
    # side-hinged panels (parallel seam) and end-hinged booms (diagonal strut).
    let toChild = vSub(pb.center, j.point)
    let toParent = vSub(pa.center, j.point)
    let fA = faceFrame(envs[ia].localBox, faceA)
    let fB = faceFrame(envs[ib].localBox, faceB)
    let nA = fA.normal
    let nB = fB.normal
    let rodR = clamp(sharedMin * 0.055'f32, 0.004'f32, radius * 0.55'f32)
    let standOff = rodR * 1.15'f32

    # Tangent along support face perpendicular to hinge axis, directed toward the open side.
    var tanA = vCross(ax, nA)
    if vLen(tanA) < 1e-4'f32:
      tanA = fA.tangentU
    else:
      tanA = vUnit(tanA)
    let sideRef = vAdd(toParent, toChild)
    if vDot(tanA, sideRef) < 0'f32:
      tanA = vScale(tanA, -1'f32)

    # Tangent along load face (or along load body if end-hinged).
    var alongChild = vSub(toChild, vScale(ax, vDot(toChild, ax)))
    if vLen(alongChild) < 1e-4'f32:
      alongChild = tanA
    else:
      alongChild = vUnit(alongChild)

    let lugSpanA = max(abs(vDot(pa.size, tanA)), sharedMin)
    let lugSpanB = max(abs(vDot(pb.size, alongChild)), sharedMin)
    let armA = clamp(lugSpanA * leverArmFraction, radius * 1.8'f32, lugSpanA * 0.42'f32)
    let armB = clamp(lugSpanB * (leverArmFraction + 0.12'f32), radius * 2.2'f32, lugSpanB * 0.46'f32)

    let rawA = clampedToBoxFace(vAdd(locA, vScale(tanA, armA)), pa.size, collarClearance)
    let lugA = vAdd(vSub(rawA, vScale(nA, vDot(rawA, nA))), vScale(nA, fA.depth * 0.5'f32 + standOff))

    # For end-hinged booms (`alongChild` near parallel to `nA`), place lugB on the side face
    # facing `tanA`; for side-hinged panels, place lugB on opposing face `nB` further along `alongChild`.
    let endHinged = abs(vDot(alongChild, nA)) > 0.65'f32
    let lugB =
      if endHinged:
        let sideFaceB = dominantFace(tanA)
        let fSideB = faceFrame(envs[ib].localBox, sideFaceB)
        let nSB = fSideB.normal
        let rawB = clampedToBoxFace(vAdd(locB, vScale(alongChild, armB)), pb.size, collarClearance)
        vAdd(vSub(rawB, vScale(nSB, vDot(rawB, nSB))), vScale(nSB, fSideB.depth * 0.5'f32 + standOff))
      else:
        let rawB = clampedToBoxFace(vAdd(locB, vScale(alongChild, armB * 1.25'f32)), pb.size, collarClearance)
        vAdd(vSub(rawB, vScale(nB, vDot(rawB, nB))), vScale(nB, fB.depth * 0.5'f32 + standOff))

    let worldLugA = vAdd(pa.center, lugA)
    let worldLugB = vAdd(pb.center, lugB)
    let restLen = vLen(vSub(worldLugB, worldLugA))
    if restLen > 1e-4'f32:
      struts.add StrutLink(
        support: pa.name, load: pb.name,
        supportLug: lugA, loadLug: lugB,
        restLength: restLen,
        rodRadius: rodR)
  (envs, struts)

# ---------------------------------------------------------------------------
# Clean Watertight Beveled Box Mesh (26 flat/chamfered regions, crisp normals)
# ---------------------------------------------------------------------------
func pushQuad(m: var RawMeshData, p0, p1, p2, p3: Vec3f, n: Vec3f) =
  let base = int32(m.vertices.len)
  m.vertices.add p0; m.vertices.add p1; m.vertices.add p2; m.vertices.add p3
  m.normals.add n; m.normals.add n; m.normals.add n; m.normals.add n
  m.uv.add [0'f32, 0'f32]; m.uv.add [1'f32, 0'f32]
  m.uv.add [1'f32, 1'f32]; m.uv.add [0'f32, 1'f32]
  m.triangles.add [base, base + 1, base + 2]
  m.triangles.add [base, base + 2, base + 3]

func pushTri(m: var RawMeshData, p0, p1, p2: Vec3f, n: Vec3f) =
  let base = int32(m.vertices.len)
  m.vertices.add p0; m.vertices.add p1; m.vertices.add p2
  m.normals.add n; m.normals.add n; m.normals.add n
  m.uv.add [0'f32, 0'f32]; m.uv.add [1'f32, 0'f32]; m.uv.add [0.5'f32, 1'f32]
  m.triangles.add [base, base + 1, base + 2]

func buildBeveledBox*(b: SpatialBox, bevel = 0.006'f32): RawMeshData =
  ## Build a watertight chamfered prism with crisp flat normals on all 6 faces,
  ## 12 edge chamfers, and 8 corner facets. `bevel` is automatically clamped to
  ## at most 35% of the shortest half-extent so thin plates never invert.
  let hx = b.size[0] * 0.5'f32
  let hy = b.size[1] * 0.5'f32
  let hz = b.size[2] * 0.5'f32
  let bv = clamp(bevel, 0'f32, min(hx, min(hy, hz)) * 0.35'f32)
  let cx = b.center[0]; let cy = b.center[1]; let cz = b.center[2]
  let ix = hx - bv; let iy = hy - bv; let iz = hz - bv

  template pt(x, y, z: float32): Vec3f = [cx + x, cy + y, cz + z]

  # 6 main faces (counter-clockwise when viewed from outside)
  result.pushQuad(pt(-ix, -iy,  hz), pt( ix, -iy,  hz), pt( ix,  iy,  hz), pt(-ix,  iy,  hz), [0'f32, 0'f32, 1'f32])
  result.pushQuad(pt( ix, -iy, -hz), pt(-ix, -iy, -hz), pt(-ix,  iy, -hz), pt( ix,  iy, -hz), [0'f32, 0'f32, -1'f32])
  result.pushQuad(pt( hx, -iy,  iz), pt( hx, -iy, -iz), pt( hx,  iy, -iz), pt( hx,  iy,  iz), [1'f32, 0'f32, 0'f32])
  result.pushQuad(pt(-hx, -iy, -iz), pt(-hx, -iy,  iz), pt(-hx,  iy,  iz), pt(-hx,  iy, -iz), [-1'f32, 0'f32, 0'f32])
  result.pushQuad(pt(-ix,  hy,  iz), pt( ix,  hy,  iz), pt( ix,  hy, -iz), pt(-ix,  hy, -iz), [0'f32, 1'f32, 0'f32])
  result.pushQuad(pt(-ix, -hy, -iz), pt( ix, -hy, -iz), pt( ix, -hy,  iz), pt(-ix, -hy,  iz), [0'f32, -1'f32, 0'f32])

  if bv > 1e-6'f32:
    let inv2 = 0.70710678'f32
    let inv3 = 0.57735027'f32
    # 4 vertical edges (±X, ±Z)
    result.pushQuad(pt( ix, -iy,  hz), pt( hx, -iy,  iz), pt( hx,  iy,  iz), pt( ix,  iy,  hz), [ inv2, 0'f32,  inv2])
    result.pushQuad(pt( hx, -iy, -iz), pt( ix, -iy, -hz), pt( ix,  iy, -hz), pt( hx,  iy, -iz), [ inv2, 0'f32, -inv2])
    result.pushQuad(pt(-ix, -iy, -hz), pt(-hx, -iy, -iz), pt(-hx,  iy, -iz), pt(-ix,  iy, -hz), [-inv2, 0'f32, -inv2])
    result.pushQuad(pt(-hx, -iy,  iz), pt(-ix, -iy,  hz), pt(-ix,  iy,  hz), pt(-hx,  iy,  iz), [-inv2, 0'f32,  inv2])
    # 4 top edges (+Y)
    result.pushQuad(pt(-ix,  iy,  hz), pt( ix,  iy,  hz), pt( ix,  hy,  iz), pt(-ix,  hy,  iz), [0'f32,  inv2,  inv2])
    result.pushQuad(pt( ix,  iy, -hz), pt(-ix,  iy, -hz), pt(-ix,  hy, -iz), pt( ix,  hy, -iz), [0'f32,  inv2, -inv2])
    result.pushQuad(pt( hx,  iy,  iz), pt( hx,  iy, -iz), pt( ix,  hy, -iz), pt( ix,  hy,  iz), [ inv2,  inv2, 0'f32])
    result.pushQuad(pt(-hx,  iy, -iz), pt(-hx,  iy,  iz), pt(-ix,  hy,  iz), pt(-ix,  hy, -iz), [-inv2,  inv2, 0'f32])
    # 4 bottom edges (-Y)
    result.pushQuad(pt(-ix, -hy,  iz), pt( ix, -hy,  iz), pt( ix, -iy,  hz), pt(-ix, -iy,  hz), [0'f32, -inv2,  inv2])
    result.pushQuad(pt( ix, -hy, -iz), pt(-ix, -hy, -iz), pt(-ix, -iy, -hz), pt( ix, -iy, -hz), [0'f32, -inv2, -inv2])
    result.pushQuad(pt( ix, -hy,  iz), pt( ix, -hy, -iz), pt( hx, -iy, -iz), pt( hx, -iy,  iz), [ inv2, -inv2, 0'f32])
    result.pushQuad(pt(-ix, -hy, -iz), pt(-ix, -hy,  iz), pt(-hx, -iy,  iz), pt(-hx, -iy, -iz), [-inv2, -inv2, 0'f32])
    # 8 corner triangles (±X, ±Y, ±Z)
    result.pushTri(pt( ix,  iy,  hz), pt( hx,  iy,  iz), pt( ix,  hy,  iz), [ inv3,  inv3,  inv3])
    result.pushTri(pt( hx,  iy, -iz), pt( ix,  iy, -hz), pt( ix,  hy, -iz), [ inv3,  inv3, -inv3])
    result.pushTri(pt(-ix,  iy, -hz), pt(-hx,  iy, -iz), pt(-ix,  hy, -iz), [-inv3,  inv3, -inv3])
    result.pushTri(pt(-hx,  iy,  iz), pt(-ix,  iy,  hz), pt(-ix,  hy,  iz), [-inv3,  inv3,  inv3])
    result.pushTri(pt( hx, -iy,  iz), pt( ix, -iy,  hz), pt( ix, -hy,  iz), [ inv3, -inv3,  inv3])
    result.pushTri(pt( ix, -iy, -hz), pt( hx, -iy, -iz), pt( ix, -hy, -iz), [ inv3, -inv3, -inv3])
    result.pushTri(pt(-hx, -iy, -iz), pt(-ix, -iy, -hz), pt(-ix, -hy, -iz), [-inv3, -inv3, -inv3])
    result.pushTri(pt(-ix, -iy,  hz), pt(-hx, -iy,  iz), pt(-ix, -hy,  iz), [-inv3, -inv3,  inv3])

# ---------------------------------------------------------------------------
# Automatic Hydraulic Hose Port Links for Articulated Rigs
# ---------------------------------------------------------------------------
func buildRigHoses*(parts: openArray[RigPartInput], joints: openArray[RigJointInput],
                    collarClearance = 0.004'f32,
                    slackFactor = 1.65'f32): seq[HoseLink] =
  ## Derive flexible hydraulic hose swivel ports on opposite sides of each hinge
  ## (offset axially away from the central actuator piston so hoses arch cleanly).
  for j in joints:
    let ia = findPartIdx(parts, j.support)
    let ib = findPartIdx(parts, j.load)
    if ia < 0 or ib < 0:
      raise newException(ValueError, "Joint references unknown part: " & j.support & " -> " & j.load)
    let pa = parts[ia]
    let pb = parts[ib]
    let ax = vUnit(j.axis)
    let locA = vSub(j.point, pa.center)
    let locB = vSub(j.point, pb.center)
    let boxA = originBox(pa.size, pa.name)
    let boxB = originBox(pb.size, pb.name)
    let faceA = dominantFace(locA)
    let faceB = dominantFace(locB)
    let fA = faceFrame(boxA, faceA)
    let fB = faceFrame(boxB, faceB)
    let nA = fA.normal
    let nB = fB.normal
    let sharedMin = min(min(pa.size[0], min(pa.size[1], pa.size[2])),
                        min(pb.size[0], min(pb.size[1], pb.size[2])))
    let hoseR = clamp(sharedMin * 0.036'f32, 0.003'f32, 0.018'f32)

    # Shift hose ports along +ax toward the side of the joint to clear the central collar/piston.
    let axialSpan = min(abs(vDot(pa.size, ax)), abs(vDot(pb.size, ax)))
    let axialShift = clamp(axialSpan * 0.34'f32, hoseR * 3'f32, axialSpan * 0.44'f32)

    let toChild = vSub(pb.center, j.point)
    var alongChild = vSub(toChild, vScale(ax, vDot(toChild, ax)))
    if vLen(alongChild) < 1e-4'f32:
      alongChild = fA.tangentU
    else:
      alongChild = vUnit(alongChild)
    var tanA = vCross(ax, nA)
    if vLen(tanA) < 1e-4'f32:
      tanA = fA.tangentU
    else:
      tanA = vUnit(tanA)
    if vDot(tanA, vAdd(vSub(pa.center, j.point), toChild)) < 0'f32:
      tanA = vScale(tanA, -1'f32)

    let armA = clamp(max(abs(vDot(pa.size, tanA)), sharedMin) * 0.24'f32, hoseR * 4'f32, max(fA.width, fA.height) * 0.38'f32)
    let armB = clamp(max(abs(vDot(pb.size, alongChild)), sharedMin) * 0.34'f32, hoseR * 5'f32, max(fB.width, fB.height) * 0.42'f32)

    let standOff = hoseR * 1.35'f32
    let rawA = clampedToBoxFace(vAdd(vAdd(locA, vScale(ax, axialShift)), vScale(tanA, armA)), pa.size, collarClearance)
    let portA = vAdd(vSub(rawA, vScale(nA, vDot(rawA, nA))), vScale(nA, fA.depth * 0.5'f32 + standOff))

    let endHinged = abs(vDot(alongChild, nA)) > 0.65'f32
    let portB =
      if endHinged:
        let sideFaceB = dominantFace(tanA)
        let fSideB = faceFrame(boxB, sideFaceB)
        let nSB = fSideB.normal
        let rawB = clampedToBoxFace(vAdd(vAdd(locB, vScale(ax, axialShift)), vScale(alongChild, armB)), pb.size, collarClearance)
        vAdd(vSub(rawB, vScale(nSB, vDot(rawB, nSB))), vScale(nSB, fSideB.depth * 0.5'f32 + standOff))
      else:
        let rawB = clampedToBoxFace(vAdd(vAdd(locB, vScale(ax, axialShift)), vScale(alongChild, armB)), pb.size, collarClearance)
        vAdd(vSub(rawB, vScale(nB, vDot(rawB, nB))), vScale(nB, fB.depth * 0.5'f32 + standOff))

    let worldA = vAdd(pa.center, portA)
    let worldB = vAdd(pb.center, portB)
    let restSpan = vLen(vSub(worldB, worldA))
    let maxSwingSpan = restSpan + armB * 1.45'f32 + hoseR * 8'f32
    let stockLen = max(restSpan * slackFactor, maxSwingSpan)
    # Arch outward along the exposed axial + radial direction so the hose never dives into the chassis.
    let bow = vUnit(vAdd(vAdd(vScale(ax, 0.72'f32), vScale(nA, 0.55'f32)), vScale(tanA, 0.42'f32)))
    result.add HoseLink(
      support: pa.name, load: pb.name,
      supportPort: portA, loadPort: portB,
      bowLocal: bow, stockLength: stockLen, hoseRadius: hoseR)

# ---------------------------------------------------------------------------
# Multi-Profile Non-Box Hulls (Tapered Frustums, Lofted Armor & Louvres)
# ---------------------------------------------------------------------------
func pushQuadAutoNormal(m: var RawMeshData, p0, p1, p2, p3: Vec3f) =
  let n = vUnit(vCross(vSub(p1, p0), vSub(p2, p0)))
  m.pushQuad(p0, p1, p2, p3, n)

func buildTaperedHull*(b: SpatialBox, face: FaceDir,
                       scaleU = 0.74'f32, scaleV = 0.74'f32,
                       shiftU = 0'f32, shiftV = 0'f32,
                       bevel = 0.006'f32): RawMeshData =
  ## Build a watertight chamfered tapered frustum inside `b`, tapering toward `face`.
  ## Ideal for sloped vehicle glacis plates, armored wings, cowlings, and tapered limbs.
  if scaleU <= 0.05'f32 or scaleV <= 0.05'f32:
    raise newException(ValueError, "buildTaperedHull scaleU and scaleV must be > 0.05")
  let f = faceFrame(b, face)
  let hw = f.width * 0.5'f32
  let hh = f.height * 0.5'f32
  let hd = f.depth * 0.5'f32
  let bv = clamp(bevel, 0'f32, min(min(hw * min(1'f32, scaleU), hh * min(1'f32, scaleV)), hd) * 0.30'f32)

  # Helper: construct a 4-corner ring (CCW looking from +normal) at normalized height t in [0, 1].
  template ringAt(zPos, su, sv, cu, cv, inset: float32): array[4, Vec3f] =
    let ru = max(hw * su - inset, 1e-4'f32)
    let rv = max(hh * sv - inset, 1e-4'f32)
    let baseC = vAdd(b.center, vScale(f.normal, zPos))
    let shifted = vAdd(vAdd(baseC, vScale(f.tangentU, cu)), vScale(f.tangentV, cv))
    [
      vAdd(vAdd(shifted, vScale(f.tangentU, -ru)), vScale(f.tangentV, -rv)),
      vAdd(vAdd(shifted, vScale(f.tangentU,  ru)), vScale(f.tangentV, -rv)),
      vAdd(vAdd(shifted, vScale(f.tangentU,  ru)), vScale(f.tangentV,  rv)),
      vAdd(vAdd(shifted, vScale(f.tangentU, -ru)), vScale(f.tangentV,  rv))
    ]

  let topShiftU = shiftU * hw * (1'f32 - scaleU)
  let topShiftV = shiftV * hh * (1'f32 - scaleV)

  var rings: seq[array[4, Vec3f]]
  if bv > 1e-5'f32:
    let t1 = bv / f.depth
    let t2 = 1'f32 - t1
    rings.add ringAt(-hd, 1'f32, 1'f32, 0'f32, 0'f32, bv)
    rings.add ringAt(-hd + bv, 1'f32 + (scaleU - 1'f32) * t1, 1'f32 + (scaleV - 1'f32) * t1,
                     topShiftU * t1, topShiftV * t1, 0'f32)
    rings.add ringAt(hd - bv, 1'f32 + (scaleU - 1'f32) * t2, 1'f32 + (scaleV - 1'f32) * t2,
                     topShiftU * t2, topShiftV * t2, 0'f32)
    rings.add ringAt(hd, scaleU, scaleV, topShiftU, topShiftV, bv)
  else:
    rings.add ringAt(-hd, 1'f32, 1'f32, 0'f32, 0'f32, 0'f32)
    rings.add ringAt(hd, scaleU, scaleV, topShiftU, topShiftV, 0'f32)

  # Bottom cap (facing -normal)
  let r0 = rings[0]
  result.pushQuad(r0[0], r0[3], r0[2], r0[1], vScale(f.normal, -1'f32))
  # Side quads between consecutive rings
  for ri in 0 ..< rings.len - 1:
    let a = rings[ri]
    let c = rings[ri + 1]
    for k in 0 .. 3:
      let kn = (k + 1) mod 4
      result.pushQuadAutoNormal(a[k], a[kn], c[kn], c[k])
  # Top cap (facing +normal)
  let rLast = rings[^1]
  result.pushQuad(rLast[0], rLast[1], rLast[2], rLast[3], f.normal)

func armorStations*(noseScale = 0.78'f32, shoulderT = 0.18'f32,
                    roundness = 0.28'f32): seq[HullStation] =
  ## Preset 4-station sculpted armor profile (chamfered base, full waist, sloped crown).
  let s = clamp(shoulderT, 0.05'f32, 0.42'f32)
  let ns = clamp(noseScale, 0.25'f32, 1.0'f32)
  let r = clamp(roundness, 0'f32, 1'f32)
  @[
    HullStation(t: 0.0'f32, scaleU: 0.90'f32, scaleV: 0.90'f32, shiftU: 0'f32, shiftV: 0'f32, roundness: r),
    HullStation(t: s, scaleU: 1.0'f32, scaleV: 1.0'f32, shiftU: 0'f32, shiftV: 0'f32, roundness: r),
    HullStation(t: 1'f32 - s * 1.35'f32, scaleU: 0.96'f32, scaleV: 0.96'f32, shiftU: 0'f32, shiftV: 0'f32, roundness: r),
    HullStation(t: 1.0'f32, scaleU: ns, scaleV: ns, shiftU: 0'f32, shiftV: 0'f32, roundness: min(1'f32, r + 0.12'f32))
  ]

func superellipsePoint(theta, roundness: float32): Vec2f {.inline.} =
  ## Superellipse parameterisation: roundness=0 -> sharp chamfered box, roundness=1 -> circle.
  let p = 0.16'f32 + 0.84'f32 * clamp(roundness, 0'f32, 1'f32)
  let c = cos(theta)
  let s = sin(theta)
  let x = (if c >= 0'f32: 1'f32 else: -1'f32) * pow(max(abs(c), 1e-6'f32), p)
  let y = (if s >= 0'f32: 1'f32 else: -1'f32) * pow(max(abs(s), 1e-6'f32), p)
  [x, y]

func buildLoftedHull*(b: SpatialBox, face: FaceDir,
                      stations: openArray[HullStation],
                      sides = 20): RawMeshData =
  ## Loft a watertight multi-station hull along `face`'s normal inside `b` using
  ## superellipse cross-sections (`roundness` from 0=faceted armor to 1=smooth nacelle).
  if stations.len < 2 or sides < 4:
    raise newException(ValueError, "buildLoftedHull requires >= 2 stations and sides >= 4")
  let f = faceFrame(b, face)
  let hw = f.width * 0.5'f32
  let hh = f.height * 0.5'f32
  let hd = f.depth * 0.5'f32

  var rings = newSeq[seq[Vec3f]](stations.len)
  var ringCenters = newSeq[Vec3f](stations.len)
  for si, st in stations:
    if st.scaleU <= 0'f32 or st.scaleV <= 0'f32:
      raise newException(ValueError, "HullStation scaleU and scaleV must be > 0")
    let zPos = -hd + clamp(st.t, 0'f32, 1'f32) * f.depth
    let rc = vAdd(
      vAdd(b.center, vScale(f.normal, zPos)),
      vAdd(vScale(f.tangentU, st.shiftU * hw), vScale(f.tangentV, st.shiftV * hh)))
    ringCenters[si] = rc
    rings[si] = newSeq[Vec3f](sides)
    for k in 0 ..< sides:
      let theta = float32(2.0 * PI) * (float32(k) + 0.5'f32) / float32(sides)
      let sp = superellipsePoint(theta, st.roundness)
      rings[si][k] = vAdd(rc, vAdd(vScale(f.tangentU, sp[0] * hw * st.scaleU),
                                   vScale(f.tangentV, sp[1] * hh * st.scaleV)))

  # Side facets (crisp per-quad normals for sharp armor reflections)
  for si in 0 ..< stations.len - 1:
    for k in 0 ..< sides:
      let kn = (k + 1) mod sides
      result.pushQuadAutoNormal(rings[si][k], rings[si][kn], rings[si + 1][kn], rings[si + 1][k])

  # Bottom cap (facing -normal)
  let nBot = vScale(f.normal, -1'f32)
  for k in 0 ..< sides:
    let kn = (k + 1) mod sides
    result.pushTri(ringCenters[0], rings[0][kn], rings[0][k], nBot)

  # Top cap (facing +normal)
  let last = stations.len - 1
  for k in 0 ..< sides:
    let kn = (k + 1) mod sides
    result.pushTri(ringCenters[last], rings[last][k], rings[last][kn], f.normal)

func buildLouvreBank*(host: SpatialBox, face: FaceDir, count: int,
                      slatDepth = 0.018'f32, slatThickness = 0.004'f32,
                      tiltDeg = 32'f32, marginU = 0.02'f32, marginV = 0.02'f32,
                      tagPrefix = ""): seq[OrientedSlab] =
  ## Generate `count` angled cooling louvre blades across `host`'s `face`.
  if count < 1 or slatDepth <= 0'f32 or slatThickness <= 0'f32:
    raise newException(ValueError, "Invalid buildLouvreBank parameters")
  let f = faceFrame(host, face)
  let spanU = f.width - 2'f32 * marginU
  let spanV = f.height - 2'f32 * marginV
  if spanU <= 0'f32 or spanV <= 0'f32:
    raise newException(ValueError, "buildLouvreBank margins exceed face size")
  let rad = tiltDeg * float32(PI / 180.0)
  let cT = cos(rad)
  let sT = sin(rad)
  # Rotate (tangentV, normal) around tangentU by tiltDeg so blades deflect air downward/outward.
  let axX = f.tangentU
  let axY = vUnit(vAdd(vScale(f.tangentV, cT), vScale(f.normal, sT)))
  let axZ = vUnit(vCross(axX, axY))
  let prefix = if tagPrefix.len > 0: tagPrefix else: "louvre"
  result = newSeqOfCap[OrientedSlab](count)
  let stepV = spanV / float32(count)
  for i in 0 ..< count:
    let cv = -spanV * 0.5'f32 + stepV * (float32(i) + 0.5'f32)
    let pos = vAdd(
      vAdd(f.center, vScale(f.tangentV, cv)),
      vScale(f.normal, slatDepth * 0.35'f32))
    result.add OrientedSlab(
      center: pos,
      axisX: axX, axisY: axY, axisZ: axZ,
      size: [spanU, slatThickness, slatDepth],
      tag: prefix & "_" & $i)

func buildOrientedSlabMesh*(slab: OrientedSlab, bevel = 0.001'f32): RawMeshData =
  ## Build a beveled prism oriented in `slab`'s local `(axisX, axisY, axisZ)` frame.
  let localMesh = buildBeveledBox(originBox(slab.size, slab.tag), bevel = bevel)
  result.uv = localMesh.uv
  result.triangles = localMesh.triangles
  result.vertices = newSeq[Vec3f](localMesh.vertices.len)
  result.normals = newSeq[Vec3f](localMesh.normals.len)
  for i, v in localMesh.vertices:
    result.vertices[i] = vAdd(
      slab.center,
      vAdd(vScale(slab.axisX, v[0]), vAdd(vScale(slab.axisY, v[1]), vScale(slab.axisZ, v[2]))))
  for i, n in localMesh.normals:
    result.normals[i] = vUnit(
      vAdd(vScale(slab.axisX, n[0]), vAdd(vScale(slab.axisY, n[1]), vScale(slab.axisZ, n[2]))))
