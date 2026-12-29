## Pure Procedural Automotive Bodywork, Wheel, Brake, Grille & Aerodynamic Geometry.
##
## Coordinate Frame (right-handed Cartesian):
## - Origin: ground center of the vehicle (y = 0 at tire contact patch, x = 0 centerline,
##   z = 0 wheelbase midpoint).
## - +X: right (starboard).
## - +Y: vertically up.
## - +Z: forward (front of vehicle).
## - Wheel-local assemblies (`buildTireMesh`, `buildTireTreadMesh`, `buildSpokeRimMesh`,
##   `buildBrakeAssembly`): origin at wheel axle center, axle along X, outer wheel face
##   toward +X, rolling circle in YZ.
## - Units: consistent caller length units (metres by default; angles in degrees where named `Deg`).
import std/math

type
  Vec2f* = array[2, float32]
  Vec3f* = array[3, float32]

  RawAutoMesh* = object
    vertices*: seq[Vec3f]
    normals*: seq[Vec3f]
    uv*: seq[Vec2f]
    restPos*: seq[Vec3f]  ## Vehicle rest-space coordinates for distortion-free livery shading.
    triangles*: seq[array[3, int32]]

  BodySection* = object
    z*: float32           ## Longitudinal station coordinate along +Z (m).
    yBottom*: float32     ## Lower sill / underbody height (m).
    yTop*: float32        ## Outer shoulder / beltline height before crown (m).
    halfWidth*: float32   ## Maximum half-width at the mid-flank / waistline (m, > 0).
    crownY*: float32      ## Transverse top-surface arch height at centerline x = 0 (m).
    tumblehome*: float32  ## Inward upper flank taper fraction [0..0.92] from waist to shoulder.
    lowerPinch*: float32  ## Inward lower rocker tuck-in fraction [0..0.92] at yBottom.
    cornerRound*: float32 ## Shoulder roundness factor [0.05..0.95].
    halfSide*: int        ## 0 = full symmetric body, +1 = starboard (+X) half, -1 = port (-X) half.

# ---------------------------------------------------------------------------
# Pure Vector & Mesh Construction Helpers
# ---------------------------------------------------------------------------
func vAdd(a, b: Vec3f): Vec3f {.inline.} =
  [a[0] + b[0], a[1] + b[1], a[2] + b[2]]

func vSub(a, b: Vec3f): Vec3f {.inline.} =
  [a[0] - b[0], a[1] - b[1], a[2] - b[2]]

func vScale(a: Vec3f, s: float32): Vec3f {.inline.} =
  [a[0] * s, a[1] * s, a[2] * s]

func vDot(a, b: Vec3f): float32 {.inline.} =
  a[0] * b[0] + a[1] * b[1] + a[2] * b[2]

func vCross(a, b: Vec3f): Vec3f {.inline.} =
  [
    a[1] * b[2] - a[2] * b[1],
    a[2] * b[0] - a[0] * b[2],
    a[0] * b[1] - a[1] * b[0],
  ]

func vLen(a: Vec3f): float32 {.inline.} =
  sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2])

func vNorm(a: Vec3f, fallback: Vec3f = [0'f32, 1'f32, 0'f32]): Vec3f {.inline.} =
  let l = vLen(a)
  if l > 1e-12'f32 and classify(l) notin {fcNan, fcInf, fcNegInf}:
    [a[0] / l, a[1] / l, a[2] / l]
  else:
    fallback

func lerpF(a, b, t: float32): float32 {.inline.} =
  a + (b - a) * t

func lerpV3(a, b: Vec3f, t: float32): Vec3f {.inline.} =
  [lerpF(a[0], b[0], t), lerpF(a[1], b[1], t), lerpF(a[2], b[2], t)]

func catmullRomF(p0, p1, p2, p3, t: float32): float32 {.inline.} =
  let t2 = t * t
  let t3 = t2 * t
  0.5'f32 * (
    (2'f32 * p1) +
    (-p0 + p2) * t +
    (2'f32 * p0 - 5'f32 * p1 + 4'f32 * p2 - p3) * t2 +
    (-p0 + 3'f32 * p1 - 3'f32 * p2 + p3) * t3
  )

func bezier2(p0, p1, p2, p3: Vec2f, t: float32): Vec2f {.inline.} =
  let u = 1'f32 - t
  let u2 = u * u
  let t2 = t * t
  let w0 = u2 * u
  let w1 = 3'f32 * u2 * t
  let w2 = 3'f32 * u * t2
  let w3 = t2 * t
  [
    w0 * p0[0] + w1 * p1[0] + w2 * p2[0] + w3 * p3[0],
    w0 * p0[1] + w1 * p1[1] + w2 * p2[1] + w3 * p3[1],
  ]

func initRawAutoMesh*(): RawAutoMesh =
  RawAutoMesh(vertices: @[], normals: @[], uv: @[], restPos: @[], triangles: @[])

func mergeAutoMeshes*(parts: openArray[RawAutoMesh]): RawAutoMesh =
  ## Combine multiple `RawAutoMesh` parts into one unified indexed mesh.
  result = initRawAutoMesh()
  for m in parts:
    let base = int32(result.vertices.len)
    for i in 0 ..< m.vertices.len:
      result.vertices.add m.vertices[i]
      result.normals.add m.normals[i]
      result.uv.add m.uv[i]
      if i < m.restPos.len:
        result.restPos.add m.restPos[i]
      else:
        result.restPos.add m.vertices[i]
    for tri in m.triangles:
      result.triangles.add [tri[0] + base, tri[1] + base, tri[2] + base]

func translateAutoMesh*(m: RawAutoMesh, offset: Vec3f, keepRestPos = false): RawAutoMesh =
  ## Return a copy of `m` translated by `offset`. When `keepRestPos` is true,
  ## `restPos` remains anchored in original vehicle coordinates.
  result = m
  for i in 0 ..< result.vertices.len:
    result.vertices[i] = vAdd(result.vertices[i], offset)
    if not keepRestPos and i < result.restPos.len:
      result.restPos[i] = vAdd(result.restPos[i], offset)

func addFlatTri(m: var RawAutoMesh, a, b, c: Vec3f,
                ua, ub, uc: Vec2f, ra, rb, rc: Vec3f) =
  let nRaw = vCross(vSub(b, a), vSub(c, a))
  let area2 = vDot(nRaw, nRaw)
  if area2 < 1e-22'f32:
    return
  let n = vNorm(nRaw)
  let base = int32(m.vertices.len)
  m.vertices.add a; m.vertices.add b; m.vertices.add c
  m.normals.add n; m.normals.add n; m.normals.add n
  m.uv.add ua; m.uv.add ub; m.uv.add uc
  m.restPos.add ra; m.restPos.add rb; m.restPos.add rc
  m.triangles.add [base, base + 1, base + 2]

func addFlatQuad(m: var RawAutoMesh, a, b, c, d: Vec3f,
                 ua, ub, uc, ud: Vec2f) =
  addFlatTri(m, a, b, c, ua, ub, uc, a, b, c)
  addFlatTri(m, a, c, d, ua, uc, ud, a, c, d)

func addFlatQuadOriented(m: var RawAutoMesh, a, b, c, d, desiredOut: Vec3f,
                         ua, ub, uc, ud: Vec2f) =
  let nRaw = vCross(vSub(b, a), vSub(c, a))
  if vDot(nRaw, desiredOut) >= 0'f32:
    addFlatQuad(m, a, b, c, d, ua, ub, uc, ud)
  else:
    addFlatQuad(m, a, d, c, b, ua, ud, uc, ub)

func addSolidPrism(m: var RawAutoMesh, cornersBottom, cornersTop: array[4, Vec3f]) =
  ## Helper to build a closed 6-face tapered solid prism from bottom and top 4-vertex loops.
  var center: Vec3f = [0'f32, 0'f32, 0'f32]
  for i in 0 .. 3:
    center = vAdd(center, cornersBottom[i])
    center = vAdd(center, cornersTop[i])
  center = vScale(center, 0.125'f32)

  let faces = [
    [cornersBottom[0], cornersBottom[1], cornersBottom[2], cornersBottom[3]],
    [cornersTop[0], cornersTop[3], cornersTop[2], cornersTop[1]],
    [cornersBottom[0], cornersTop[0], cornersTop[1], cornersBottom[1]],
    [cornersBottom[1], cornersTop[1], cornersTop[2], cornersBottom[2]],
    [cornersBottom[2], cornersTop[2], cornersTop[3], cornersBottom[3]],
    [cornersBottom[3], cornersTop[3], cornersTop[0], cornersBottom[0]],
  ]
  for f in faces:
    let fMid = vScale(vAdd(vAdd(f[0], f[1]), vAdd(f[2], f[3])), 0.25'f32)
    let outDir = vSub(fMid, center)
    addFlatQuadOriented(m, f[0], f[1], f[2], f[3], outDir,
                        [0'f32, 0'f32], [1'f32, 0'f32], [1'f32, 1'f32], [0'f32, 1'f32])

func addSmoothGrid(m: var RawAutoMesh, rows: seq[seq[Vec3f]],
                   uvs: seq[seq[Vec2f]], wrapCol: bool,
                   flipWinding: bool) =
  ## Append a smooth-shaded structured surface grid with area-weighted vertex normals.
  let nRows = rows.len
  if nRows < 2: return
  let nCols = rows[0].len
  if nCols < 2: return

  let base = m.vertices.len
  let total = nRows * nCols
  m.vertices.setLen(base + total)
  m.normals.setLen(base + total)
  m.uv.setLen(base + total)
  m.restPos.setLen(base + total)
  for r in 0 ..< nRows:
    for c in 0 ..< nCols:
      let idx = base + r * nCols + c
      m.vertices[idx] = rows[r][c]
      m.normals[idx] = [0'f32, 0'f32, 0'f32]
      m.uv[idx] = uvs[r][c]
      m.restPos[idx] = rows[r][c]

  let colSteps = if wrapCol: nCols else: nCols - 1
  for r in 0 ..< nRows - 1:
    for c in 0 ..< colSteps:
      let cNext = (c + 1) mod nCols
      let i00 = base + r * nCols + c
      let i01 = base + r * nCols + cNext
      let i11 = base + (r + 1) * nCols + cNext
      let i10 = base + (r + 1) * nCols + c
      let pairs =
        if not flipWinding: [[i00, i01, i11], [i00, i11, i10]]
        else: [[i00, i11, i01], [i00, i10, i11]]
      for tri in pairs:
        let pa = m.vertices[tri[0]]
        let pb = m.vertices[tri[1]]
        let pc = m.vertices[tri[2]]
        let nRaw = vCross(vSub(pb, pa), vSub(pc, pa))
        if vDot(nRaw, nRaw) >= 1e-24'f32:
          m.triangles.add [int32(tri[0]), int32(tri[1]), int32(tri[2])]
          m.normals[tri[0]] = vAdd(m.normals[tri[0]], nRaw)
          m.normals[tri[1]] = vAdd(m.normals[tri[1]], nRaw)
          m.normals[tri[2]] = vAdd(m.normals[tri[2]], nRaw)

  for i in base ..< base + total:
    m.normals[i] = vNorm(m.normals[i], [0'f32, 1'f32, 0'f32])

func addFlatGrid(m: var RawAutoMesh, rows: seq[seq[Vec3f]],
                 uvs: seq[seq[Vec2f]], wrapCol: bool,
                 flipWinding: bool) =
  let nRows = rows.len
  if nRows < 2: return
  let nCols = rows[0].len
  if nCols < 2: return
  let colSteps = if wrapCol: nCols else: nCols - 1
  for r in 0 ..< nRows - 1:
    for c in 0 ..< colSteps:
      let cNext = (c + 1) mod nCols
      let a = rows[r][c]; let b = rows[r][cNext]
      let cc = rows[r + 1][cNext]; let d = rows[r + 1][c]
      let ua = uvs[r][c]; let ub = uvs[r][cNext]
      let uc = uvs[r + 1][cNext]; let ud = uvs[r + 1][c]
      if not flipWinding:
        addFlatQuad(m, a, b, cc, d, ua, ub, uc, ud)
      else:
        addFlatQuad(m, a, d, cc, b, ua, ud, uc, ub)

# ---------------------------------------------------------------------------
# 1. Compound-Curved Automotive Body Shell (`buildCurvedShell`)
# ---------------------------------------------------------------------------
func subdivideStations(stations: openArray[BodySection], subdiv: int): seq[BodySection] =
  ## Smoothly subdivide longitudinal stations using Catmull-Rom spline interpolation
  ## so reflections glide continuously across curved noses, hoods, roofs, and haunches.
  let k = max(1, subdiv)
  if k == 1 or stations.len < 2:
    return @stations
  let n = stations.len
  result = newSeqOfCap[BodySection]((n - 1) * k + 1)
  for i in 0 ..< n - 1:
    let s0 = stations[max(0, i - 1)]
    let s1 = stations[i]
    let s2 = stations[i + 1]
    let s3 = stations[min(n - 1, i + 2)]
    let steps = if i == n - 2: k else: k - 1
    for j in 0 .. steps:
      let t = float32(j) / float32(k)
      if j == 0:
        result.add s1
      elif j == k:
        result.add s2
      else:
        let zVal = lerpF(s1.z, s2.z, t)
        let yBot = catmullRomF(s0.yBottom, s1.yBottom, s2.yBottom, s3.yBottom, t)
        let yTopRaw = catmullRomF(s0.yTop, s1.yTop, s2.yTop, s3.yTop, t)
        let hwRaw = catmullRomF(s0.halfWidth, s1.halfWidth, s2.halfWidth, s3.halfWidth, t)
        let crY = catmullRomF(s0.crownY, s1.crownY, s2.crownY, s3.crownY, t)
        let tumb = clamp(catmullRomF(s0.tumblehome, s1.tumblehome, s2.tumblehome, s3.tumblehome, t), 0'f32, 0.92'f32)
        let pinch = clamp(catmullRomF(s0.lowerPinch, s1.lowerPinch, s2.lowerPinch, s3.lowerPinch, t), 0'f32, 0.92'f32)
        let rnd = clamp(catmullRomF(s0.cornerRound, s1.cornerRound, s2.cornerRound, s3.cornerRound, t), 0.05'f32, 0.95'f32)
        result.add BodySection(
          z: zVal,
          yBottom: yBot,
          yTop: max(yBot + 0.004'f32, yTopRaw),
          halfWidth: max(0.005'f32, hwRaw),
          crownY: crY,
          tumblehome: tumb,
          lowerPinch: pinch,
          cornerRound: rnd,
          halfSide: s1.halfSide,
        )

func sampleHalfSection(s: BodySection, sideSegs, topSegs: int): seq[Vec2f] =
  ## Sample one smooth C1 starboard half-contour from lower rocker (x > 0, y = yBottom)
  ## up the bulging flank, around the tumbled-in shoulder, to centerline apex (0, yTop + crownY).
  let wMax = max(s.halfWidth, 0.005'f32)
  let h = max(s.yTop - s.yBottom, 0.004'f32)
  let pinch = clamp(s.lowerPinch, 0'f32, 0.92'f32)
  let tumble = clamp(s.tumblehome, 0'f32, 0.92'f32)
  let cr = clamp(s.cornerRound, 0.05'f32, 0.95'f32)
  let wBot = wMax * (1'f32 - pinch)
  let wTop = wMax * (1'f32 - tumble)

  # Span 1: sculpted flank + shoulder roundness
  let p0: Vec2f = [wBot, s.yBottom]
  let p1: Vec2f = [wMax * (1'f32 + 0.025'f32 * cr), s.yBottom + h * (0.30'f32 + 0.14'f32 * cr)]
  let p2: Vec2f = [lerpF(wMax, wTop, 0.50'f32 + 0.30'f32 * cr), s.yTop - h * (0.06'f32 * (1'f32 - cr))]
  let p3: Vec2f = [wTop * (1'f32 - 0.16'f32 * cr), s.yTop + s.crownY * (0.20'f32 * cr)]

  # Span 2: crowned top deck meeting centerline x = 0 with horizontal tangent
  let q0 = p3
  let tangX = p3[0] - p2[0]
  let tangY = p3[1] - p2[1]
  let tangScale = 0.45'f32
  let q1x = clamp(q0[0] + tangX * tangScale, wTop * 0.25'f32, max(wTop * 0.26'f32, q0[0] - 0.002'f32))
  let q1y =
    if s.crownY >= 0'f32:
      clamp(q0[1] + max(tangY, 0'f32) * tangScale, q0[1], s.yTop + s.crownY)
    else:
      clamp(q0[1] + tangY * tangScale, s.yTop + s.crownY, q0[1])
  let q1: Vec2f = [q1x, q1y]
  let q2: Vec2f = [wTop * 0.36'f32, s.yTop + s.crownY]
  let q3: Vec2f = [0'f32, s.yTop + s.crownY]

  result = newSeqOfCap[Vec2f](sideSegs + topSegs + 1)
  for i in 0 ..< sideSegs:
    let t = float32(i) / float32(sideSegs)
    result.add bezier2(p0, p1, p2, p3, t)
  for j in 0 .. topSegs:
    let t = float32(j) / float32(topSegs)
    result.add bezier2(q0, q1, q2, q3, t)

func buildSectionLoop(s: BodySection, sideSegs, topSegs: int): seq[Vec2f] =
  let half = sampleHalfSection(s, sideSegs, topSegs)
  if s.halfSide > 0:
    return half
  elif s.halfSide < 0:
    result = newSeqOfCap[Vec2f](half.len)
    for i in countdown(half.high, 0):
      result.add [-half[i][0], half[i][1]]
  else:
    result = newSeqOfCap[Vec2f](half.len * 2 - 1)
    for i in 0 ..< half.len:
      result.add half[i]
    for i in countdown(half.high - 1, 0):
      result.add [-half[i][0], half[i][1]]

func addSectionCap(m: var RawAutoMesh, pts2d: seq[Vec2f], zPos: float32,
                   halfSide: int, yBottom: float32, desiredNormalZ: float32) =
  var poly = newSeqOfCap[Vec2f](pts2d.len + 1)
  for p in pts2d:
    poly.add p
  if halfSide != 0:
    poly.add [0'f32, yBottom]
  if poly.len < 3:
    return
  var cx = 0'f32
  var cy = 0'f32
  for p in poly:
    cx += p[0]
    cy += p[1]
  cx /= float32(poly.len)
  cy /= float32(poly.len)
  let center: Vec3f = [cx, cy, zPos]
  let desired: Vec3f = [0'f32, 0'f32, desiredNormalZ]

  for i in 0 ..< poly.len:
    let pA = poly[i]
    let pB = poly[(i + 1) mod poly.len]
    let va: Vec3f = [pA[0], pA[1], zPos]
    let vb: Vec3f = [pB[0], pB[1], zPos]
    let nRaw = vCross(vSub(va, center), vSub(vb, center))
    if vDot(nRaw, desired) >= 0'f32:
      addFlatTri(m, center, va, vb, [0.5'f32, 0.5'f32], [pA[0], pA[1]], [pB[0], pB[1]], center, va, vb)
    else:
      addFlatTri(m, center, vb, va, [0.5'f32, 0.5'f32], [pB[0], pB[1]], [pA[0], pA[1]], center, vb, va)

func buildCurvedShell*(stations: openArray[BodySection],
                       closedEnd0 = true, closedEnd1 = true,
                       smoothNormals = true,
                       sideSegs = 14, topSegs = 12,
                       longSubdiv = 2): RawAutoMesh =
  ## Loft a high-resolution compound-curved automotive panel across longitudinal `stations`.
  ## Applies Catmull-Rom longitudinal subdivision (`longSubdiv`) and high-density C1 Bezier
  ## cross-sections (`sideSegs`, `topSegs`) for razor-smooth automotive clearcoat reflections,
  ## while preserving crisp creased seams at the lower sill, split centerline, and end caps.
  if stations.len < 2:
    raise newException(ValueError, "buildCurvedShell requires at least 2 stations")
  let nSide = max(2, sideSegs)
  let nTop = max(2, topSegs)
  let denseStations = subdivideStations(stations, longSubdiv)
  let halfMode = denseStations[0].halfSide
  let zAsc = denseStations[^1].z >= denseStations[0].z

  result = initRawAutoMesh()
  var loops2d = newSeq[seq[Vec2f]](denseStations.len)
  var skinRows = newSeq[seq[Vec3f]](denseStations.len)
  var skinUvs = newSeq[seq[Vec2f]](denseStations.len)

  for i, s in denseStations:
    var st = s
    st.halfSide = halfMode
    let lp = buildSectionLoop(st, nSide, nTop)
    loops2d[i] = lp
    let vCoord = float32(i) / float32(denseStations.len - 1)
    var row = newSeq[Vec3f](lp.len)
    var uvRow = newSeq[Vec2f](lp.len)
    for j, p in lp:
      row[j] = [p[0], p[1], st.z]
      uvRow[j] = [float32(j) / float32(max(1, lp.len - 1)), vCoord]
    skinRows[i] = row
    skinUvs[i] = uvRow

  let midCol = skinRows[0].len div 2
  let c0 = max(0, midCol - 1)
  let c1 = min(skinRows[0].high, c0 + 1)
  let eCol = vSub(skinRows[0][c1], skinRows[0][c0])
  let eRow = vSub(skinRows[1][c0], skinRows[0][c0])
  let sampleN = vCross(eCol, eRow)
  let expectedOut: Vec3f =
    if halfMode > 0: [0.5'f32, 0.86'f32, 0'f32]
    elif halfMode < 0: [-0.5'f32, 0.86'f32, 0'f32]
    else: [0'f32, 1'f32, 0'f32]
  let flipSkin = vDot(sampleN, expectedOut) < 0'f32

  if smoothNormals:
    addSmoothGrid(result, skinRows, skinUvs, wrapCol = false, flipWinding = flipSkin)
  else:
    addFlatGrid(result, skinRows, skinUvs, wrapCol = false, flipWinding = flipSkin)

  # Creased lower belly / underbody panel
  for i in 0 ..< denseStations.len - 1:
    let lp0 = loops2d[i]
    let lp1 = loops2d[i + 1]
    let z0 = denseStations[i].z
    let z1 = denseStations[i + 1].z
    let v0 = float32(i) / float32(denseStations.len - 1)
    let v1 = float32(i + 1) / float32(denseStations.len - 1)
    if halfMode == 0:
      let a: Vec3f = [lp0[0][0], lp0[0][1], z0]
      let b: Vec3f = [lp0[^1][0], lp0[^1][1], z0]
      let c: Vec3f = [lp1[^1][0], lp1[^1][1], z1]
      let d: Vec3f = [lp1[0][0], lp1[0][1], z1]
      addFlatQuadOriented(result, a, b, c, d, [0'f32, -1'f32, 0'f32],
                          [0'f32, v0], [1'f32, v0], [1'f32, v1], [0'f32, v1])
    elif halfMode > 0:
      let a: Vec3f = [lp0[0][0], lp0[0][1], z0]
      let b: Vec3f = [0'f32, denseStations[i].yBottom, z0]
      let c: Vec3f = [0'f32, denseStations[i + 1].yBottom, z1]
      let d: Vec3f = [lp1[0][0], lp1[0][1], z1]
      addFlatQuadOriented(result, a, b, c, d, [0'f32, -1'f32, 0'f32],
                          [0'f32, v0], [1'f32, v0], [1'f32, v1], [0'f32, v1])
      let t0: Vec3f = [0'f32, lp0[^1][1], z0]
      let t1: Vec3f = [0'f32, lp1[^1][1], z1]
      addFlatQuadOriented(result, b, t0, t1, c, [-1'f32, 0'f32, 0'f32],
                          [0'f32, v0], [1'f32, v0], [1'f32, v1], [0'f32, v1])
    else:
      let a: Vec3f = [0'f32, denseStations[i].yBottom, z0]
      let b: Vec3f = [lp0[^1][0], lp0[^1][1], z0]
      let c: Vec3f = [lp1[^1][0], lp1[^1][1], z1]
      let d: Vec3f = [0'f32, denseStations[i + 1].yBottom, z1]
      addFlatQuadOriented(result, a, b, c, d, [0'f32, -1'f32, 0'f32],
                          [0'f32, v0], [1'f32, v0], [1'f32, v1], [0'f32, v1])
      let t0: Vec3f = [0'f32, lp0[0][1], z0]
      let t1: Vec3f = [0'f32, lp1[0][1], z1]
      addFlatQuadOriented(result, a, d, t1, t0, [1'f32, 0'f32, 0'f32],
                          [0'f32, v0], [1'f32, v0], [1'f32, v1], [0'f32, v1])

  if closedEnd0:
    let nZ0 = if zAsc: -1'f32 else: 1'f32
    addSectionCap(result, loops2d[0], denseStations[0].z, halfMode, denseStations[0].yBottom, nZ0)
  if closedEnd1:
    let nZ1 = if zAsc: 1'f32 else: -1'f32
    addSectionCap(result, loops2d[^1], denseStations[^1].z, halfMode, denseStations[^1].yBottom, nZ1)

# ---------------------------------------------------------------------------
# 2. High-Res Sculpted Bulging Wheel-Arch Fender (`buildWheelArchFender`)
# ---------------------------------------------------------------------------
func buildWheelArchFender*(center: Vec3f,
                           wheelRadius = 0.34'f32,
                           archWidth = 0.34'f32,
                           bodyLen = 1.12'f32,
                           bodyHeight = 0.66'f32,
                           archClearance = 0.038'f32,
                           sideSign = 1'f32,
                           thickness = 0.045'f32,
                           arcSegs = 48,
                           frontDrop = 0.0'f32,
                           rearDrop = 0.0'f32,
                           archTopMargin = 0.030'f32): RawAutoMesh =
  ## Build a high-resolution, compound-curved bulging automotive wheel-arch fender with
  ## a true semicircular wheel-well cutout, rolled outer arch lip, inner wheel-well
  ## return flange, and smoothly faired front/rear crest slope (`frontDrop`, `rearDrop`)
  ## so the fender merges organically into the nose cone, hood, and rear fascia.
  if wheelRadius <= 0'f32 or archWidth <= 0'f32 or bodyLen <= 0'f32 or bodyHeight <= 0'f32 or thickness <= 0'f32:
    raise newException(ValueError, "buildWheelArchFender requires positive dimensions")
  let sgn = if sideSign >= 0'f32: 1'f32 else: -1'f32
  let nArc = max(16, arcSegs)
  let rArch = wheelRadius + max(0.005'f32, archClearance)
  let halfLen = max(bodyLen * 0.5'f32, rArch + 0.06'f32)
  let yBottom = max(0.08'f32, center[1] - wheelRadius * 0.62'f32)
  let yTopBase = max(yBottom + bodyHeight, center[1] + rArch + max(0.015'f32, archTopMargin))
  let xOuter = center[0] + sgn * 0.130'f32
  let flareExtra = clamp(archWidth * 0.11'f32, 0.014'f32, 0.044'f32)

  # 8 total smooth radial rings: deep return -> beveled lip -> 6 smooth outer skin rings
  const rFracs = [0.0'f32, 0.14'f32, 0.32'f32, 0.54'f32, 0.78'f32, 1.0'f32]
  let totalRings = 2 + rFracs.len
  var rows = newSeq[seq[Vec3f]](totalRings)
  var uvs = newSeq[seq[Vec2f]](totalRings)
  for r in 0 ..< totalRings:
    rows[r] = newSeq[Vec3f](nArc + 1)
    uvs[r] = newSeq[Vec2f](nArc + 1)

  let dropRatio = clamp((center[1] - yBottom) / rArch, 0.10'f32, 0.85'f32)
  let startAngle = -arcsin(dropRatio)
  let endAngle = float32(PI) + arcsin(dropRatio)

  for i in 0 .. nArc:
    let u = float32(i) / float32(nArc)
    let th = lerpF(startAngle, endAngle, u)
    let ct = cos(th)
    let st = sin(th)
    let topWeight = pow(clamp(st, 0'f32, 1'f32), 0.72'f32)

    let zIn = center[2] + ct * rArch
    let yIn = max(yBottom, center[1] + st * rArch)

    let zSpan = if ct >= 0'f32: halfLen else: -halfLen
    let tZ = if abs(ct) > 1e-4'f32: zSpan / ct else: 1e6'f32
    let tY = if st > 1e-4'f32: (yTopBase - center[1]) / st else: 1e6'f32
    let tHit = min(abs(tZ), abs(tY))
    let zOut = clamp(center[2] + ct * tHit, center[2] - halfLen, center[2] + halfLen)
    let zNorm = clamp((zOut - center[2]) / halfLen, -1'f32, 1'f32)

    # Smooth longitudinal fairing: drops organically toward nose (`frontDrop`) and tail (`rearDrop`)
    let endDrop =
      if zNorm >= 0'f32: frontDrop * pow(zNorm, 1.85'f32)
      else: rearDrop * pow(-zNorm, 1.85'f32)
    let naturalSlope = (yTopBase - yBottom) * 0.09'f32 * (zNorm * zNorm)
    let haunchCrest = max(yBottom + 0.08'f32, yTopBase - naturalSlope - endDrop)
    let yOut = clamp(center[1] + st * tHit, yBottom, haunchCrest)

    let endTaper = 1'f32 - 0.22'f32 * pow(abs(zNorm), 2.2'f32)
    let archFlare = flareExtra * (0.20'f32 + 0.80'f32 * topWeight) * endTaper
    let lipX = xOuter + sgn * archFlare
    let endPull = archWidth * 0.28'f32 * pow(abs(zNorm), 2.0'f32) * (1'f32 - 0.42'f32 * topWeight)
    let seamX = xOuter - sgn * (archWidth * (0.14'f32 + 0.86'f32 * topWeight) + endPull)

    rows[0][i] = [lipX - sgn * thickness, yIn, zIn]
    uvs[0][i] = [u, 0'f32]
    rows[1][i] = [lipX - sgn * (thickness * 0.16'f32), yIn + 0.004'f32 * topWeight, zIn]
    uvs[1][i] = [u, 0.10'f32]

    for k, rf in rFracs:
      let zP = lerpF(zIn, zOut, rf)
      let crownLift = max(0'f32, (yTopBase - center[1] - rArch)) * 0.20'f32 * sin(rf * float32(PI)) * topWeight
      let yP = lerpF(yIn, yOut, rf) + crownLift
      let rollCurve = pow(rf, 1.28'f32)
      let bulge = flareExtra * 0.28'f32 * sin(rf * float32(PI)) * (0.30'f32 + 0.70'f32 * topWeight) * endTaper
      let xP = lerpF(lipX, seamX, rollCurve) + sgn * bulge
      rows[2 + k][i] = [xP, yP, zP]
      uvs[2 + k][i] = [u, 0.18'f32 + 0.82'f32 * rf]

  let midI = nArc div 2
  let eArc = vSub(rows[4][midI + 1], rows[4][midI])
  let eRad = vSub(rows[5][midI], rows[4][midI])
  let testN = vCross(eArc, eRad)
  let desired: Vec3f = [sgn * 0.7'f32, 0.7'f32, 0'f32]
  let flipGrid = vDot(testN, desired) < 0'f32

  result = initRawAutoMesh()
  addSmoothGrid(result, rows, uvs, wrapCol = false, flipWinding = flipGrid)

  let lastRing = totalRings - 1
  for i in 0 ..< nArc:
    let a = rows[lastRing][i]
    let b = rows[lastRing][i + 1]
    let c: Vec3f = [b[0] - sgn * 0.015'f32, max(yBottom, b[1] - 0.025'f32), b[2]]
    let d: Vec3f = [a[0] - sgn * 0.015'f32, max(yBottom, a[1] - 0.025'f32), a[2]]
    let midPt = lerpV3(a, b, 0.5'f32)
    let outDir = vNorm([0'f32, midPt[1] - center[1], midPt[2] - center[2]], [0'f32, 1'f32, 0'f32])
    addFlatQuadOriented(result, a, b, c, d, outDir, [0'f32, 0'f32], [1'f32, 0'f32], [1'f32, 1'f32], [0'f32, 1'f32])

# ---------------------------------------------------------------------------
# 3. High-Res Low-Profile Radial Tire & 60-Block Tread (`buildTireMesh`, `buildTireTreadMesh`)
# ---------------------------------------------------------------------------
func buildTireMesh*(outerR = 0.34'f32,
                    innerR = 0.23'f32,
                    width = 0.28'f32,
                    radialSegs = 64,
                    profileSegs = 24): RawAutoMesh =
  ## Build a high-resolution rounded low-profile radial performance tire centered at the
  ## axle origin: axle along X, tire rolling circle in YZ (touching y = -outerR cleanly).
  if outerR <= innerR or innerR <= 0'f32 or width <= 0'f32:
    raise newException(ValueError, "buildTireMesh requires outerR > innerR > 0 and width > 0")
  let nRad = max(24, ((radialSegs + 3) div 4) * 4)
  let hw = width * 0.5'f32
  let shH = outerR - innerR
  let grooveD = min(0.0052'f32, shH * 0.085'f32)

  let nProfSide = max(5, profileSegs div 4)
  var prof: seq[Vec2f] = @[]
  # Rim-protector lip + bulged Michelin sidewall on -X
  prof.add [-hw * 0.86'f32, innerR]
  prof.add [-hw * 0.96'f32, innerR + shH * 0.08'f32]
  for k in 1 .. nProfSide:
    let t = float32(k) / float32(nProfSide)
    let pt = bezier2(
      [-hw * 0.96'f32, innerR + shH * 0.08'f32],
      [-hw * 1.035'f32, innerR + shH * 0.38'f32],
      [-hw * 1.01'f32, innerR + shH * 0.86'f32],
      [-hw * 0.87'f32, outerR],
      t)
    prof.add pt
  # Tread carcass with 4 crisp circumferential rain channels
  const treadPts = [
    (-0.82'f32, 0.0'f32),
    (-0.60'f32, 0.0'f32), (-0.54'f32, 1.0'f32), (-0.48'f32, 0.0'f32),
    (-0.22'f32, 0.0'f32), (-0.16'f32, 1.0'f32), (-0.10'f32, 0.0'f32),
    ( 0.10'f32, 0.0'f32), ( 0.16'f32, 1.0'f32), ( 0.22'f32, 0.0'f32),
    ( 0.48'f32, 0.0'f32), ( 0.54'f32, 1.0'f32), ( 0.60'f32, 0.0'f32),
    ( 0.82'f32, 0.0'f32),
  ]
  for tp in treadPts:
    prof.add [hw * tp[0], outerR - grooveD * tp[1]]
  # Bulged Michelin sidewall + rim-protector lip on +X
  for k in 0 .. nProfSide:
    let t = float32(k) / float32(nProfSide)
    let pt = bezier2(
      [hw * 0.87'f32, outerR],
      [hw * 1.01'f32, innerR + shH * 0.86'f32],
      [hw * 1.035'f32, innerR + shH * 0.38'f32],
      [hw * 0.96'f32, innerR + shH * 0.08'f32],
      t)
    prof.add pt
  prof.add [hw * 0.86'f32, innerR]
  prof.add [0'f32, innerR * 0.995'f32]

  let nProf = prof.len
  var rows = newSeq[seq[Vec3f]](nRad + 1)
  var uvs = newSeq[seq[Vec2f]](nRad + 1)
  for i in 0 .. nRad:
    let a = float32(i mod nRad) * float32(2.0 * PI) / float32(nRad)
    let ca = cos(a)
    let sa = sin(a)
    rows[i] = newSeq[Vec3f](nProf)
    uvs[i] = newSeq[Vec2f](nProf)
    for j, p in prof:
      rows[i][j] = [p[0], sa * p[1], ca * p[1]]
      uvs[i][j] = [float32(j) / float32(nProf), float32(i) / float32(nRad)]

  let treadIdx = nProfSide + 3
  let eCol = vSub(rows[0][treadIdx + 1], rows[0][treadIdx])
  let eRow = vSub(rows[1][treadIdx], rows[0][treadIdx])
  let nTest = vCross(eCol, eRow)
  let flip = vDot(nTest, [0'f32, 0'f32, 1'f32]) < 0'f32

  result = initRawAutoMesh()
  addSmoothGrid(result, rows, uvs, wrapCol = true, flipWinding = flip)

func buildTireTreadMesh*(outerR = 0.34'f32,
                         width = 0.28'f32,
                         blockCount = 60,
                         blockHeight = 0.0042'f32): RawAutoMesh =
  ## Build `blockCount` pairs of angled directional Michelin Pilot Sport tread blocks
  ## around the tire circumference (`r <= outerR` so tire contact grounding stays exact!).
  if outerR <= 0.05'f32 or width <= 0.04'f32 or blockCount < 12 or blockHeight <= 0'f32:
    raise newException(ValueError, "buildTireTreadMesh requires valid positive tire dimensions")
  result = initRawAutoMesh()
  let n = max(12, blockCount)
  let hw = width * 0.5'f32
  let rTop = outerR - 0.0002'f32
  let rBot = rTop - blockHeight
  let dTheta = float32(2.0 * PI) / float32(n)
  let blkArc = dTheta * 0.62'f32
  let skewArc = dTheta * 0.36'f32

  # Left & right directional chevron shoulder blocks
  for i in 0 ..< n:
    let baseA = float32(i) * dTheta
    for sgn in [-1'f32, 1'f32]:
      let xIn = sgn * hw * 0.19'f32
      let xOut = sgn * hw * 0.85'f32
      let xA = min(xIn, xOut)
      let xB = max(xIn, xOut)
      let aIn0 = baseA
      let aIn1 = baseA + blkArc
      let aOut0 = baseA + skewArc
      let aOut1 = baseA + skewArc + blkArc
      let (a0L, a1L, a0R, a1R) =
        if sgn > 0'f32: (aIn0, aIn1, aOut0, aOut1)
        else: (aOut0, aOut1, aIn0, aIn1)
      let bot: array[4, Vec3f] = [
        [xA, sin(a0L) * rBot, cos(a0L) * rBot],
        [xB, sin(a0R) * rBot, cos(a0R) * rBot],
        [xB, sin(a1R) * rBot, cos(a1R) * rBot],
        [xA, sin(a1L) * rBot, cos(a1L) * rBot],
      ]
      let top: array[4, Vec3f] = [
        [xA, sin(a0L) * rTop, cos(a0L) * rTop],
        [xB, sin(a0R) * rTop, cos(a0R) * rTop],
        [xB, sin(a1R) * rTop, cos(a1R) * rTop],
        [xA, sin(a1L) * rTop, cos(a1L) * rTop],
      ]
      addSolidPrism(result, bot, top)

# ---------------------------------------------------------------------------
# 4. High-Res Forged 10-Spoke Deep-Dish Alloy Rim (`buildSpokeRimMesh`)
# ---------------------------------------------------------------------------
func addRevolvedAroundX(m: var RawAutoMesh, profile: openArray[Vec2f],
                        sides: int, smooth = true) =
  if profile.len < 2 or sides < 6: return
  var rows = newSeq[seq[Vec3f]](sides + 1)
  var uvs = newSeq[seq[Vec2f]](sides + 1)
  for i in 0 .. sides:
    let a = float32(i mod sides) * float32(2.0 * PI) / float32(sides)
    let ca = cos(a)
    let sa = sin(a)
    rows[i] = newSeq[Vec3f](profile.len)
    uvs[i] = newSeq[Vec2f](profile.len)
    for j, p in profile:
      rows[i][j] = [p[0], sa * p[1], ca * p[1]]
      uvs[i][j] = [float32(j) / float32(max(1, profile.len - 1)), float32(i) / float32(sides)]

  var bestJ = 0
  var maxR = -1'f32
  for j in 0 ..< profile.len - 1:
    let rMid = 0.5'f32 * (profile[j][1] + profile[j + 1][1])
    if rMid > maxR and abs(profile[j + 1][0] - profile[j][0]) > 1e-4'f32:
      maxR = rMid
      bestJ = j
  let eCol = vSub(rows[0][bestJ + 1], rows[0][bestJ])
  let eRow = vSub(rows[1][bestJ], rows[0][bestJ])
  let nTest = vCross(eCol, eRow)
  let flip = vDot(nTest, [0'f32, 0'f32, 1'f32]) < 0'f32
  if smooth:
    addSmoothGrid(m, rows, uvs, wrapCol = false, flipWinding = flip)
  else:
    addFlatGrid(m, rows, uvs, wrapCol = false, flipWinding = flip)

func addSpokeBar(m: var RawAutoMesh,
                 x0, y0, z0, x1, y1, z1: float32,
                 w0, t0, w1, t1: float32) =
  let p0: Vec3f = [x0, y0, z0]
  let p1: Vec3f = [x1, y1, z1]
  let radYZ = vNorm([0'f32, y1 - y0, z1 - z0], [0'f32, 1'f32, 0'f32])
  let tangYZ: Vec3f = [0'f32, -radYZ[2], radYZ[1]]
  let axOut = vNorm(vCross(radYZ, tangYZ), [1'f32, 0'f32, 0'f32])

  const stations = [0.0'f32, 0.25'f32, 0.55'f32, 0.80'f32, 1.0'f32]
  var rings = newSeq[seq[Vec3f]](stations.len)
  var uvs = newSeq[seq[Vec2f]](stations.len)
  for sIdx, s in stations:
    let c = lerpV3(p0, p1, s)
    let bow = vScale(axOut, 0.010'f32 * sin(s * float32(PI)))
    let center = vAdd(c, bow)
    let hw = lerpF(w0, w1, s) * 0.5'f32
    let ht = lerpF(t0, t1, s) * 0.5'f32
    # Sculpted 6-facet forged spoke cross-section with crisp machined chamfered face
    let pts = [
      vAdd(center, vAdd(vScale(tangYZ,  hw), vScale(axOut,  ht * 0.65'f32))),
      vAdd(center, vAdd(vScale(tangYZ,  hw * 0.42'f32), vScale(axOut,  ht))),
      vAdd(center, vAdd(vScale(tangYZ, -hw * 0.42'f32), vScale(axOut,  ht))),
      vAdd(center, vAdd(vScale(tangYZ, -hw), vScale(axOut,  ht * 0.65'f32))),
      vAdd(center, vAdd(vScale(tangYZ, -hw * 0.80'f32), vScale(axOut, -ht))),
      vAdd(center, vAdd(vScale(tangYZ,  hw * 0.80'f32), vScale(axOut, -ht))),
    ]
    rings[sIdx] = @pts
    uvs[sIdx] = @[
      [0.0'f32, s], [0.2'f32, s], [0.4'f32, s], [0.6'f32, s], [0.8'f32, s], [1.0'f32, s]
    ]

  let eC = vSub(rings[0][1], rings[0][0])
  let eR = vSub(rings[1][0], rings[0][0])
  let flip = vDot(vCross(eC, eR), axOut) < 0'f32
  addFlatGrid(m, rings, uvs, wrapCol = true, flipWinding = flip)

func buildSpokeRimMesh*(rimR = 0.235'f32,
                        hubR = 0.062'f32,
                        width = 0.26'f32,
                        spokePairs = 5,
                        dishDepth = 0.045'f32,
                        sides = 64): RawAutoMesh =
  ## Build a high-resolution forged multi-spoke (default 10-spoke split-Y BBS style)
  ## deep-dish alloy rim with stepped machined outer barrel lip and concave forged hub bell.
  ## Axle along X, outer decorative wheel face toward +X.
  if rimR <= hubR or hubR <= 0'f32 or width <= 0'f32 or spokePairs < 3:
    raise newException(ValueError, "buildSpokeRimMesh requires rimR > hubR > 0, width > 0, spokePairs >= 3")
  let hw = width * 0.5'f32
  let dish = clamp(dishDepth, 0.005'f32, width * 0.42'f32)
  let lipThick = clamp(rimR * 0.075'f32, 0.010'f32, 0.024'f32)
  let nSides = max(24, sides)

  result = initRawAutoMesh()

  # 1. Stepped machined outer & inner barrel lip with crisp raised outer bead ring
  let barrelProf = [
    [-hw * 0.90'f32, rimR],
    [ hw * 0.92'f32, rimR],
    [ hw * 1.00'f32, rimR + 0.002'f32],
    [ hw * 1.02'f32, rimR - lipThick * 0.24'f32],
    [ hw * 0.99'f32, rimR - lipThick * 0.85'f32],
    [ hw * 0.82'f32, rimR - lipThick * 1.05'f32],
    [ hw * 0.62'f32, rimR - lipThick * 1.45'f32],
    [-hw * 0.84'f32, rimR - lipThick * 1.45'f32],
    [-hw * 0.90'f32, rimR - lipThick * 0.80'f32],
    [-hw * 0.90'f32, rimR],
  ]
  addRevolvedAroundX(result, barrelProf, nSides, smooth = true)

  # 2. Central forged hub bell + raised chamfered center cap collar
  let hubFrontX = hw - dish
  let hubBackX = -hw * 0.35'f32
  let hubProf = [
    [hubBackX, 0.003'f32],
    [hubBackX, hubR * 1.08'f32],
    [hubFrontX - 0.012'f32, hubR * 1.04'f32],
    [hubFrontX, hubR * 0.90'f32],
    [hubFrontX + 0.012'f32, hubR * 0.56'f32],
    [hubFrontX + 0.016'f32, hubR * 0.44'f32],
    [hubFrontX + 0.016'f32, 0.003'f32],
  ]
  addRevolvedAroundX(result, hubProf, max(32, spokePairs * 8), smooth = true)

  # 3. Split-Y forged spoke pairs (5 pairs = 10 razor-crisp concave BBS spokes!)
  let rInner = hubR * 0.80'f32
  let rOuter = rimR - lipThick * 0.98'f32
  let xSpokeIn = hubFrontX - 0.003'f32
  let xSpokeOut = hw * 0.86'f32
  let pairStep = float32(2.0 * PI) / float32(spokePairs)
  let splitSpread = pairStep * 0.24'f32
  let rootSpread = pairStep * 0.075'f32
  let spokeWRoot = clamp(rimR * 0.088'f32, 0.012'f32, 0.026'f32)
  let spokeWTip = spokeWRoot * 0.68'f32
  let spokeTRoot = clamp(width * 0.115'f32, 0.016'f32, 0.036'f32)
  let spokeTTip = spokeTRoot * 0.72'f32

  for k in 0 ..< spokePairs:
    let baseA = float32(k) * pairStep
    for s in [-1'f32, 1'f32]:
      let aIn = baseA + s * rootSpread
      let aOut = baseA + s * splitSpread
      addSpokeBar(result,
        xSpokeIn, sin(aIn) * rInner, cos(aIn) * rInner,
        xSpokeOut, sin(aOut) * rOuter, cos(aOut) * rOuter,
        spokeWRoot, spokeTRoot, spokeWTip, spokeTTip)

# ---------------------------------------------------------------------------
# 5. High-Res Cross-Drilled Brake Rotor & Multi-Piston Caliper (`buildBrakeAssembly`)
# ---------------------------------------------------------------------------
func buildBrakeAssembly*(rotorR = 0.175'f32,
                         width = 0.26'f32,
                         caliperSpanDeg = 54'f32,
                         sideSign = 1'f32,
                         rotorSides = 64,
                         caliperSegs = 16): tuple[rotor, caliper: RawAutoMesh] =
  ## Build a high-resolution ventilated brake rotor disc + sculpted multi-piston radial
  ## brake caliper with stiffening bridge ribs positioned cleanly behind the alloy spokes.
  if rotorR <= 0.04'f32 or width <= 0'f32 or caliperSpanDeg <= 5'f32 or caliperSpanDeg >= 170'f32:
    raise newException(ValueError, "buildBrakeAssembly: invalid rotorR, width, or caliperSpanDeg")
  let rotorThick = clamp(width * 0.11'f32, 0.020'f32, 0.034'f32)
  let rotorX = width * 0.12'f32
  let hatR = rotorR * 0.44'f32
  let nSides = max(24, rotorSides)

  # 1. Ventilated brake rotor disc with raised mounting hat + chamfered outer perimeter
  var rotor = initRawAutoMesh()
  let rProf = [
    [rotorX - rotorThick * 0.5'f32, 0.015'f32],
    [rotorX - rotorThick * 0.5'f32, rotorR - 0.004'f32],
    [rotorX - rotorThick * 0.35'f32, rotorR],
    [rotorX + rotorThick * 0.35'f32, rotorR],
    [rotorX + rotorThick * 0.5'f32, rotorR - 0.004'f32],
    [rotorX + rotorThick * 0.5'f32, hatR + 0.006'f32],
    [rotorX + rotorThick * 1.15'f32, hatR],
    [rotorX + rotorThick * 1.15'f32, 0.015'f32],
  ]
  addRevolvedAroundX(rotor, rProf, nSides, smooth = true)

  # 2. Sculpted multi-piston radial brake caliper straddling the outer rotor edge
  var caliper = initRawAutoMesh()
  let spanRad = degToRad(caliperSpanDeg)
  let centerA = if sideSign >= 0'f32: 0.35'f32 else: float32(PI) - 0.35'f32
  let rIn = rotorR * 0.65'f32
  let rOut = rotorR * 1.12'f32
  let xIn = rotorX - rotorThick * 1.35'f32
  let xOut = rotorX + rotorThick * 2.05'f32
  let segs = max(6, caliperSegs)

  let cProf = [
    [xIn, rIn],
    [xOut - 0.009'f32, rIn],
    [xOut, rIn + 0.010'f32],
    [xOut, rOut - 0.015'f32],
    [xOut - 0.012'f32, rOut],
    [xIn + 0.009'f32, rOut],
    [xIn, rOut - 0.010'f32],
  ]
  var rows = newSeq[seq[Vec3f]](segs + 1)
  var uvs = newSeq[seq[Vec2f]](segs + 1)
  for i in 0 .. segs:
    let u = float32(i) / float32(segs)
    let a = centerA - spanRad * 0.5'f32 + spanRad * u
    # Subtle twin piston bulges along the caliper body!
    let pistonWave = 1'f32 + 0.025'f32 * sin(u * float32(PI) * 3.0'f32)
    let taper = (1'f32 - 0.07'f32 * pow(u * 2'f32 - 1'f32, 2'f32)) * pistonWave
    let ca = cos(a)
    let sa = sin(a)
    rows[i] = newSeq[Vec3f](cProf.len)
    uvs[i] = newSeq[Vec2f](cProf.len)
    for j, p in cProf:
      let r = lerpF(rIn, p[1], taper)
      let xP = lerpF(rotorX, p[0], taper)
      rows[i][j] = [xP, sa * r, ca * r]
      uvs[i][j] = [float32(j) / float32(cProf.len), u]

  let eC = vSub(rows[0][3], rows[0][2])
  let eR = vSub(rows[1][2], rows[0][2])
  let flip = vDot(vCross(eC, eR), [1'f32, 0'f32, 0'f32]) < 0'f32
  addFlatGrid(caliper, rows, uvs, wrapCol = true, flipWinding = flip)

  for endIdx in [0, segs]:
    let ring = rows[endIdx]
    var cPt: Vec3f = [0'f32, 0'f32, 0'f32]
    for p in ring: cPt = vAdd(cPt, p)
    cPt = vScale(cPt, 1'f32 / float32(ring.len))
    let aEnd = if endIdx == 0: centerA - spanRad * 0.5'f32 else: centerA + spanRad * 0.5'f32
    let dirSign = if endIdx == 0: -1'f32 else: 1'f32
    let outTang: Vec3f = [0'f32, cos(aEnd) * dirSign, -sin(aEnd) * dirSign]
    for j in 0 ..< ring.len:
      let va = ring[j]
      let vb = ring[(j + 1) mod ring.len]
      let nRaw = vCross(vSub(va, cPt), vSub(vb, cPt))
      if vDot(nRaw, outTang) >= 0'f32:
        addFlatTri(caliper, cPt, va, vb, [0.5'f32, 0.5'f32], [0'f32, 0'f32], [1'f32, 0'f32], cPt, va, vb)
      else:
        addFlatTri(caliper, cPt, vb, va, [0.5'f32, 0.5'f32], [1'f32, 0'f32], [0'f32, 0'f32], cPt, vb, va)

  (rotor: rotor, caliper: caliper)

# ---------------------------------------------------------------------------
# 6. Rear Aerodynamic Diffuser & 3D Honeycomb Grille (`buildDiffuserMesh`, `buildHoneycombGrilleMesh`)
# ---------------------------------------------------------------------------
func buildDiffuserMesh*(width = 1.48'f32,
                        height = 0.22'f32,
                        depth = 0.36'f32,
                        finCount = 4): RawAutoMesh =
  ## Build a sculpted rear aerodynamic Venturi undertray diffuser with angled upswept
  ## floor ramp, upper mounting shroud, cheek endplates, and `finCount` vertical strakes.
  if width <= 0'f32 or height <= 0'f32 or depth <= 0'f32 or finCount < 0:
    raise newException(ValueError, "buildDiffuserMesh requires positive dimensions and finCount >= 0")
  result = initRawAutoMesh()
  let hw = width * 0.5'f32
  let hd = depth * 0.5'f32
  let deckThick = clamp(height * 0.16'f32, 0.014'f32, 0.04'f32)
  let rampExitY = height * 0.78'f32

  let bot: array[4, Vec3f] = [
    [-hw, 0.0'f32,  hd],
    [ hw, 0.0'f32,  hd],
    [ hw * 0.96'f32, rampExitY - deckThick, -hd],
    [-hw * 0.96'f32, rampExitY - deckThick, -hd],
  ]
  let top: array[4, Vec3f] = [
    [-hw, height,  hd],
    [ hw, height,  hd],
    [ hw * 0.96'f32, height, -hd],
    [-hw * 0.96'f32, height, -hd],
  ]
  addSolidPrism(result, bot, top)

  let plateT = clamp(width * 0.022'f32, 0.014'f32, 0.032'f32)
  for s in [-1'f32, 1'f32]:
    let xOut = s * hw
    let xIn = s * (hw - plateT)
    let xA = min(xOut, xIn)
    let xB = max(xOut, xIn)
    let pBot: array[4, Vec3f] = [
      [xA, 0'f32,  hd],
      [xB, 0'f32,  hd],
      [xB, 0.02'f32, -hd * 1.06'f32],
      [xA, 0.02'f32, -hd * 1.06'f32],
    ]
    let pTop: array[4, Vec3f] = [
      [xA, height,  hd],
      [xB, height,  hd],
      [xB, height * 0.94'f32, -hd * 1.02'f32],
      [xA, height * 0.94'f32, -hd * 1.02'f32],
    ]
    addSolidPrism(result, pBot, pTop)

  if finCount > 0:
    let finT = clamp(width * 0.015'f32, 0.010'f32, 0.024'f32)
    let spanW = width * 0.78'f32
    for i in 0 ..< finCount:
      let frac =
        if finCount == 1: 0.5'f32
        else: float32(i) / float32(finCount - 1)
      let xC = -spanW * 0.5'f32 + frac * spanW
      let ht = finT * 0.5'f32
      let fBot: array[4, Vec3f] = [
        [xC - ht, 0.0'f32,  hd * 0.85'f32],
        [xC + ht, 0.0'f32,  hd * 0.85'f32],
        [xC + ht * 0.75'f32, 0.012'f32, -hd * 1.12'f32],
        [xC - ht * 0.75'f32, 0.012'f32, -hd * 1.12'f32],
      ]
      let fTop: array[4, Vec3f] = [
        [xC - ht, height * 0.85'f32,  hd * 0.85'f32],
        [xC + ht, height * 0.85'f32,  hd * 0.85'f32],
        [xC + ht * 0.75'f32, rampExitY, -hd * 1.02'f32],
        [xC - ht * 0.75'f32, rampExitY, -hd * 1.02'f32],
      ]
      addSolidPrism(result, fBot, fTop)

func buildHoneycombGrilleMesh*(width = 0.84'f32,
                               height = 0.16'f32,
                               depth = 0.024'f32,
                               cols = 18,
                               rows = 5,
                               barRatio = 0.18'f32): RawAutoMesh =
  ## Build a true 3D recessed slatted/diamond-mesh automotive radiator grille centered
  ## at the local origin, spanning `[-width/2..+width/2] x [-height/2..+height/2] x [-depth/2..+depth/2]`.
  if width <= 0'f32 or height <= 0'f32 or depth <= 0'f32 or cols < 2 or rows < 1:
    raise newException(ValueError, "buildHoneycombGrilleMesh requires positive dimensions and cols >= 2, rows >= 1")
  result = initRawAutoMesh()
  let hw = width * 0.5'f32
  let hh = height * 0.5'f32
  let hd = depth * 0.5'f32
  let cellW = width / float32(cols)
  let cellH = height / float32(rows)
  let barT = clamp(min(cellW, cellH) * clamp(barRatio, 0.08'f32, 0.40'f32), 0.0022'f32, 0.012'f32)
  let hb = barT * 0.5'f32

  # Horizontal louvers
  for r in 0 .. rows:
    let yc = -hh + float32(r) * cellH
    let bot: array[4, Vec3f] = [[-hw, yc - hb, -hd], [hw, yc - hb, -hd], [hw, yc - hb, hd], [-hw, yc - hb, hd]]
    let top: array[4, Vec3f] = [[-hw, yc + hb, -hd], [hw, yc + hb, -hd], [hw, yc + hb, hd], [-hw, yc + hb, hd]]
    addSolidPrism(result, bot, top)

  # Staggered vertical/diagonal honeycomb struts across every row
  for r in 0 ..< rows:
    let y0 = -hh + float32(r) * cellH
    let y1 = y0 + cellH
    let xShift = if (r mod 2) == 1: cellW * 0.5'f32 else: 0'f32
    for c in 0 .. cols:
      let xc = clamp(-hw + float32(c) * cellW + xShift, -hw + hb, hw - hb)
      let lean = cellW * 0.16'f32 * (if (c mod 2) == 0: 1'f32 else: -1'f32)
      let xTop = clamp(xc + lean, -hw + hb, hw - hb)
      let bot: array[4, Vec3f] = [[xc - hb, y0, -hd], [xc + hb, y0, -hd], [xc + hb, y0, hd], [xc - hb, y0, hd]]
      let top: array[4, Vec3f] = [[xTop - hb, y1, -hd], [xTop + hb, y1, -hd], [xTop + hb, y1, hd], [xTop - hb, y1, hd]]
      addSolidPrism(result, bot, top)
