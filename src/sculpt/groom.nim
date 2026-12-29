## Reusable procedural hair, eyebrow, and eyelash grooming engine.
## Packs thousands of tapered, guide-clumped, wave-modulated strands into a single
## Embree-friendly Mesh with SDF collision pushout (so hair naturally drapes around
## any skull/face/neck collider without clipping) and per-vertex `varying` attributes:
## `[0]=strandMelaninId, [1]=rootToTip, [2]=outerExposure`.
import std/math
import ./api, ./surface
import ../../cg/modeling_projected_triangle_grid_nim/src/projected_triangle_grid_lib
export api

type
  ColliderSdf* = proc(p: Vec3): float32 {.closure.}
  Strand* = object
    points*: seq[Vec3]
    rRoot*, rTip*: float32
    strandId*, exposure*: float32
    freeSegments*: int  ## Trailing segments responding to loads, zero pins the entire strand.

  FibreGauge* = object
    fine,terminal,tip,scatter:float32

func fibreGauge*(fineUm,terminalUm,tipRatio,spread:float32):FibreGauge =
  ## Root diameters in micrometres. Convert once to the renderer's metre radii.
  if not (fineUm>0 and terminalUm>=fineUm and terminalUm<=500 and
          tipRatio>0 and tipRatio<=1 and spread>=0 and spread<1):
    raise newException(ValueError,"Invalid fibre diameters, tip ratio or spread")
  FibreGauge(fine:fineUm*0.5e-6,terminal:terminalUm*0.5e-6,tip:tipRatio,scatter:spread)

func strandAt*(g:FibreGauge,maturity,draw,id:float32,exposure=1'f32):Strand =
  ## A resting follicle keeps its calibre and pigment throughout a performance.
  if g.fine<=0 or maturity notin 0'f32..1'f32 or draw notin 0'f32..1'f32:
    raise newException(ValueError,"Expected a gauge and two unit samples")
  let r=lerp(g.fine,g.terminal,maturity)*(1+g.scatter*(2*draw-1))
  Strand(rRoot:r,rTip:r*g.tip,strandId:id,exposure:exposure)

template fibreType*(name:untyped,diameters:static[FibreGauge]) =
  ## Generate a typed Strand constructor with a checked constant gauge.
  static:
    doAssert diameters.fine>0 and diameters.terminal>=diameters.fine and
      diameters.terminal<=0.00025'f32,"Expected increasing diameters up to 500 micrometres"
    doAssert diameters.tip>0 and diameters.tip<=1 and diameters.scatter>=0 and
      diameters.scatter<1,"Invalid taper or diameter spread"
  func name(maturity,draw,id:float32,exposure=1'f32):Strand {.inline.} =
    strandAt(diameters,maturity,draw,id,exposure)

fibreType browFibre, fibreGauge(54,174,0.22,0.32)
fibreType wisp, fibreGauge(26,83,0.18,0.28)

func safeNorm(v: Vec3): Vec3 {.inline.} =
  let l = length(v)
  if l > 1e-9'f32: v * (1'f32 / l) else: vec3(0, 1, 0)

proc sdfGrad(sdf: ColliderSdf, p: Vec3, eps = 0.0012'f32): Vec3 =
  let gx = sdf(p + vec3(eps, 0, 0)) - sdf(p - vec3(eps, 0, 0))
  let gy = sdf(p + vec3(0, eps, 0)) - sdf(p - vec3(0, eps, 0))
  let gz = sdf(p + vec3(0, 0, eps)) - sdf(p - vec3(0, 0, eps))
  safeNorm([gx, gy, gz])

proc projectToSurface*(sdf: ColliderSdf, start: Vec3, clearance = 0.0005'f32, iters = 6): Vec3 =
  ## Pull any seed point cleanly onto the collider zero-crossing + `clearance`.
  result = start
  for _ in 0..<iters:
    let d = sdf(result) - clearance
    if abs(d) < 0.0002'f32: break
    let g = sdfGrad(sdf, result)
    result = result - g * d

proc pushOutside(sdf: ColliderSdf, p: Vec3, clearance: float32): Vec3 =
  result = p
  for _ in 0..2:
    let d = sdf(result)
    if d >= clearance: break
    let g = sdfGrad(sdf, result)
    result = result + g * (clearance - d)

func hashStrand(i: int, ch: uint32, seed: uint32): float32 {.inline.} =
  var h = uint32(i) * 0x9e3779b9'u32 xor (ch + 1'u32) * 0x85ebca6b'u32 xor (seed * 0xc2b2ae35'u32)
  h = (h xor (h shr 16)) * 0x7feb352d'u32
  h = (h xor (h shr 15)) * 0x846ca68b'u32
  float32((h xor (h shr 16)) shr 8) * (1'f32 / 16777216'f32)

proc buildCurveMesh*(strands: openArray[Strand],radiusFloor=0.00005'f32): Mesh =
  ## Pack thousands of tapered 3D hair strands into a single Embree 4 native
  ## `RTC_GEOMETRY_TYPE_ROUND_LINEAR_CURVE` Mesh (10x more memory/ray efficient
  ## than triangle tubes, with exact cylindrical surface normals).
  if not (radiusFloor>0 and isFinite(radiusFloor)):raise newException(ValueError,"Invalid fibre radius floor")
  if strands.len == 0:
    raise newException(ValueError, "Expected nonempty strands")
  var totalVerts, totalSegs = 0
  for s in strands:
    if s.points.len < 2: continue
    totalVerts += s.points.len
    totalSegs += s.points.len - 1
  result = Mesh(
    curveVertices: newSeqOfCap[Vec4](totalVerts),
    curveSegments: newSeqOfCap[int32](totalSegs),
    uv: newSeqOfCap[array[2, float32]](totalVerts),
    varying: newSeqOfCap[Vec3](totalVerts),
  )
  for s in strands:
    let m = s.points.len
    if m < 2: continue
    let base = int32(result.curveVertices.len)
    if s.freeSegments notin 0..<m:raise newException(ValueError,"Invalid number of free segments")
    if s.freeSegments>0:
      let tip=int(base)+m-1
      result.curveMotion.add (tip-s.freeSegments)..tip
    for j in 0..<m:
      let vFrac = float32(j) / float32(m - 1)
      let r = max(radiusFloor, lerp(s.rRoot, s.rTip, pow(vFrac, 0.72'f32)))
      let p = s.points[j]
      result.curveVertices.add [p[0], p[1], p[2], r]
      result.uv.add [0.5'f32, vFrac]
      result.varying.add [s.strandId, vFrac, s.exposure]
    for j in 0 ..< m - 1:
      result.curveSegments.add base + int32(j)
  if result.curveSegments.len == 0:
    raise newException(ValueError, "No valid curve strands built")
  result.validate()

proc buildStrandMesh*(strands: openArray[Strand], sides = 3): Mesh =
  ## Pack an arbitrary set of tapered 3D strands into one validated Mesh.
  if strands.len == 0 or sides notin 3..8:
    raise newException(ValueError, "Expected nonempty strands and 3..8 sides")
  result = Mesh()
  var totalVerts = 0
  var totalTris = 0
  for s in strands:
    if s.points.len < 2: continue
    totalVerts += s.points.len * sides + 1 # +1 for closed tip apex
    totalTris += (s.points.len - 1) * sides * 2 + sides
  result.vertices = newSeqOfCap[Point[Local]](totalVerts)
  result.normals = newSeqOfCap[Normal[Local]](totalVerts)
  result.uv = newSeqOfCap[array[2, float32]](totalVerts)
  result.varying = newSeqOfCap[Vec3](totalVerts)
  result.triangles = newSeqOfCap[array[3, int32]](totalTris)

  var cosTab = newSeq[float32](sides)
  var sinTab = newSeq[float32](sides)
  for k in 0..<sides:
    let a = Turn * float32(k) / float32(sides)
    cosTab[k] = cos(a)
    sinTab[k] = sin(a)

  for s in strands:
    let m = s.points.len
    if m < 2: continue
    let baseVert = int32(result.vertices.len)
    var prevT = safeNorm(s.points[1] - s.points[0])
    let refAx = if abs(prevT[0]) < 0.85'f32: vec3(1, 0, 0) else: vec3(0, 1, 0)
    var nrm = safeNorm(cross(prevT, refAx))
    var binrm = cross(prevT, nrm)

    for j in 0..<m:
      let vFrac = float32(j) / float32(m - 1)
      let tang =
        if j == 0: safeNorm(s.points[1] - s.points[0])
        elif j == m - 1: safeNorm(s.points[m - 1] - s.points[m - 2])
        else: safeNorm(s.points[j + 1] - s.points[j - 1])
      # Parallel transport frame along strand to avoid twist kinks.
      let proj = nrm - tang * dot(nrm, tang)
      if length(proj) > 1e-6'f32:
        nrm = safeNorm(proj)
      binrm = safeNorm(cross(tang, nrm))
      let r = max(0.00008'f32, lerp(s.rRoot, s.rTip, pow(vFrac, 0.72'f32)))
      let p = s.points[j]
      let attr = [s.strandId, vFrac, s.exposure]
      for k in 0..<sides:
        let radial = nrm * cosTab[k] + binrm * sinTab[k]
        let pos = p + radial * r
        result.vertices.add Point[Local](pos)
        result.normals.add Normal[Local](radial)
        result.uv.add [float32(k) / float32(sides), vFrac]
        result.varying.add attr

    # Closed tip apex so strands are cleanly capped.
    let tipIdx = int32(result.vertices.len)
    let tipTang = safeNorm(s.points[m - 1] - s.points[m - 2])
    result.vertices.add Point[Local](s.points[m - 1] + tipTang * max(s.rTip * 0.8'f32, 0.0001'f32))
    result.normals.add Normal[Local](tipTang)
    result.uv.add [0.5'f32, 1'f32]
    result.varying.add [s.strandId, 1'f32, s.exposure]

    for j in 0 ..< m - 1:
      let rowA = baseVert + int32(j * sides)
      let rowB = baseVert + int32((j + 1) * sides)
      for k in 0..<sides:
        let kn = (k + 1) mod sides
        let a0 = rowA + int32(k)
        let a1 = rowA + int32(kn)
        let b0 = rowB + int32(k)
        let b1 = rowB + int32(kn)
        result.triangles.add [a0, a1, b1]
        result.triangles.add [a0, b1, b0]
    let lastRow = baseVert + int32((m - 1) * sides)
    for k in 0..<sides:
      let kn = (k + 1) mod sides
      result.triangles.add [lastRow + int32(k), lastRow + int32(kn), tipIdx]

  if result.vertices.len == 0:
    raise newException(ValueError, "No valid hair strands built")
  result.validate()

proc groomScalpHair*(
    skullSdf: ColliderSdf,
    headCenter: Vec3,
    partX = -0.020'f32,
    strandCount = 9000,
    segments = 16,
    baseLength = 0.205'f32,
    rRoot = 0.00040'f32,
    waveAmp = 0.0052'f32,
    seed = 101'u32,
): Mesh =
  ## Generate full-crown parted, clumped, gravity-draped scalp hair with soft natural crown
  ## volume, gentle inward jaw/shoulder framing, and organic waves colliding cleanly against `skullSdf`.
  type Guide = object
    root: Vec3
    pts: seq[Vec3]
  let guideCount = 84
  var guides = newSeqOfCap[Guide](guideCount)

  proc traceHair(rootSeed: Vec3, lenScale, waveScale, liftScale: float32, phase: float32): seq[Vec3] =
    let root = projectToSurface(skullSdf, rootSeed, clearance = 0.0012'f32)
    let n0 = sdfGrad(skullSdf, root)
    let dxPart = root[0] - partX
    let side = if dxPart >= 0'f32: 1'f32 else: -1'f32
    let crownMask = smoothstep(0.050'f32, 0.098'f32, root[1] - headCenter[1])
    let frontMask = smoothstep(0.015'f32, 0.080'f32, root[2] - headCenter[2])
    let totalLen = baseLength * lenScale
    let stepLen = totalLen / float32(segments)
    result = newSeqOfCap[Vec3](segments + 1)
    result.add root
    var cur = root
    # Soft natural part lift: strands arch gently out of the part and sweep cleanly
    # laterally & slightly backward past the temples/ears (NEVER falling across the eyes!),
    # then drop smoothly under gravity and curve softly inward below the jawline.
    let nearPart = 1'f32 - smoothstep(0.0'f32, 0.015'f32, abs(dxPart))
    let initBias = safeNorm(vec3(side * (0.68'f32 + 0.24'f32 * crownMask + 0.30'f32 * frontMask) * (1'f32 - 0.14'f32 * nearPart),
                                 0.18'f32 * crownMask + 0.18'f32 * nearPart - 0.55'f32 * (1'f32 - crownMask),
                                 -0.30'f32 - 0.52'f32 * frontMask))
    var dir = safeNorm(n0 * (0.20'f32 * liftScale + 0.16'f32 * nearPart) + initBias * 0.94'f32)
    for s in 1..segments:
      let f = float32(s) / float32(segments)
      let nCur = sdfGrad(skullSdf, cur)
      # Face-clearance zone: while a strand is near the forehead/eyes/cheeks (above jawline & in front of ears),
      # keep sweeping cleanly outward & behind the face plane so BOTH eyes stay 100% unobstructed!
      let inFaceZone = smoothstep(headCenter[2] - 0.010'f32, headCenter[2] + 0.045'f32, cur[2]) *
                       smoothstep(headCenter[1] - 0.085'f32, headCenter[1] - 0.010'f32, cur[1])
      let belowJaw = smoothstep(headCenter[1] - 0.045'f32, headCenter[1] - 0.105'f32, cur[1])
      let crownOut = side * (0.28'f32 * (1'f32 - smoothstep(0.04'f32, 0.36'f32, f)) + 0.42'f32 * inFaceZone)
      let jawIn = -side * 0.14'f32 * belowJaw * (1'f32 - inFaceZone)
      let backSweep = -0.34'f32 * inFaceZone - 0.16'f32 * (1'f32 - smoothstep(0.0'f32, 0.55'f32, f))
      let want = vec3(crownOut + jawIn,
                      -1.0'f32 * (0.45'f32 + 1.28'f32 * f),
                      backSweep)
      let inProj = dot(want, nCur)
      let tangWant = if inProj < 0'f32: safeNorm(want - nCur * inProj) else: safeNorm(want)
      let waveEnv = smoothstep(0.22'f32, 0.85'f32, f) * (1'f32 - 0.7'f32 * inFaceZone)
      let wave = vec3(sin(f * 8.2'f32 + phase) * waveAmp * waveScale * waveEnv,
                      0'f32,
                      cos(f * 7.0'f32 + phase * 1.25'f32) * waveAmp * waveScale * waveEnv)
      dir = safeNorm(dir * 0.42'f32 + tangWant * 0.62'f32 + wave * 4.2'f32)
      var nextPt = cur + dir * stepLen
      # Natural sleek-soft hair volume (3-6.5mm over crown, hugging closely down temples & neck).
      let loft = (0.0020'f32 + 0.0040'f32 * crownMask) * sin(min(f * 1.35'f32, 1'f32) * float32(PI)) + 0.0014'f32
      nextPt = pushOutside(skullSdf, nextPt, loft)
      dir = safeNorm(nextPt - cur)
      cur = nextPt
      result.add cur

  # Quasi-random (R2) area sampling across the FULL cranial dome so early breaks still
  # populate crown, hairline, temples, and nape uniformly!
  proc sampleScalpRoot(i: int, sd: uint32): tuple[ok: bool, pos: Vec3] =
    let u = (float32(i) * 0.75487766'f32 + hashStrand(i, 0, sd) * 0.04'f32) mod 1'f32
    let phi = Turn * ((float32(i) * 0.56984029'f32 + hashStrand(i, 1, sd) * 0.04'f32) mod 1'f32)
    let yCap = -0.28'f32 + 1.28'f32 * u
    let rHoriz = sqrt(max(0'f32, 1'f32 - yCap * yCap))
    let dir = vec3(cos(phi) * rHoriz, yCap, sin(phi) * rHoriz)
    let zNorm = dir[2]
    let xAbs = abs(dir[0])
    # Natural hairline: curves softly across upper forehead (+Z), dips behind temples/ears and nape.
    let minY =
      if zNorm > 0.20'f32:
        0.46'f32 + 0.14'f32 * smoothstep(0.20'f32, 0.85'f32, zNorm) - 0.14'f32 * smoothstep(0.32'f32, 0.72'f32, xAbs)
      elif zNorm > -0.15'f32:
        0.16'f32 + 0.28'f32 * smoothstep(-0.15'f32, 0.20'f32, zNorm)
      else:
        -0.26'f32
    if dir[1] < minY: return (false, default(Vec3))
    let seedPt = headCenter + vec3(dir[0] * 0.088'f32, dir[1] * 0.112'f32, dir[2] * 0.104'f32)
    (true, seedPt)

  for g in 0..<guideCount * 4:
    if guides.len >= guideCount: break
    let s = sampleScalpRoot(g, seed)
    if not s.ok: continue
    let lenS = 0.80'f32 + 0.42'f32 * hashStrand(g, 2, seed)
    let ph = Turn * hashStrand(g, 3, seed)
    let pts = traceHair(s.pos, lenS, 1.0'f32, 1.0'f32, ph)
    guides.add Guide(root: pts[0], pts: pts)

  var strands = newSeqOfCap[Strand](strandCount)
  let attempts = strandCount * 4
  for i in 0..<attempts:
    if strands.len >= strandCount: break
    let s = sampleScalpRoot(i, seed + 17'u32)
    if not s.ok: continue
    let root = projectToSurface(skullSdf, s.pos, clearance = 0.0012'f32)
    var bestG = -1
    var bestD2 = 1e9'f32
    let rootSide = root[0] - partX
    for gi, g in guides:
      # Respect the hair part boundary so strands never clump across the part onto the forehead.
      if (g.root[0] - partX) * rootSide < 0'f32: continue
      let d2 = dot(root - g.root, root - g.root)
      if d2 < bestD2: bestD2 = d2; bestG = gi
    if bestG < 0: bestG = 0
    let flyaway = hashStrand(i, 4, seed) > 0.90'f32
    let clump = if flyaway: 0.14'f32 else: 0.52'f32 + 0.34'f32 * hashStrand(i, 5, seed)
    let frontTaper = if root[2] > headCenter[2] + 0.025'f32: 0.72'f32 + 0.28'f32 * hashStrand(i, 11, seed) else: 1.08'f32
    let lenS = (0.68'f32 + 0.52'f32 * hashStrand(i, 6, seed)) * frontTaper
    let ph = Turn * hashStrand(i, 7, seed)
    var pts = traceHair(root, lenS, if flyaway: 1.9'f32 else: 0.90'f32, if flyaway: 1.35'f32 else: 1.0'f32, ph)
    let gPts = guides[bestG].pts
    for k in 1..<pts.len:
      let f = float32(k) / float32(pts.len - 1)
      let pull = clump * smoothstep(0.06'f32, 0.85'f32, f)
      let blended = lerp(pts[k], gPts[k] + (root - gPts[0]) * (1'f32 - 0.65'f32 * f), pull)
      pts[k] = pushOutside(skullSdf, blended, 0.0018'f32)
    let outerExp = saturate(0.30'f32 + 0.70'f32 * hashStrand(i, 8, seed))
    strands.add Strand(
      points: pts,
      rRoot: rRoot * (0.68'f32 + 0.52'f32 * hashStrand(i, 9, seed)) * (if flyaway: 0.58'f32 else: 1.0'f32),
      rTip: rRoot * 0.16'f32,
      strandId: hashStrand(i, 10, seed),
      exposure: outerExp,
    )
  buildCurveMesh(strands)

proc raycastMesh*(mesh: ptr Mesh, tris: openArray[array[3, int32]], origin, dir: Vec3): tuple[hit: bool, pos, normal: Vec3] =
  ## Exact Möller–Trumbore ray-triangle hit onto a surface mesh (used to root brows/facial
  ## hair directly onto the Catmull-Clark + FACS-deformed skin with 0.0mm drift).
  if mesh == nil or tris.len == 0: return (false, default(Vec3), vec3(0, 0, 1))
  var bestT = 1e30'f32
  var bestPos, bestN: Vec3
  var found = false
  for tri in tris:
    let v0 = mesh[].vertices[tri[0]].rawVec3
    let v1 = mesh[].vertices[tri[1]].rawVec3
    let v2 = mesh[].vertices[tri[2]].rawVec3
    let e1 = v1 - v0
    let e2 = v2 - v0
    let pvec = cross(dir, e2)
    let det = dot(e1, pvec)
    if abs(det) < 1e-9'f32: continue
    let invDet = 1'f32 / det
    let tvec = origin - v0
    let u = dot(tvec, pvec) * invDet
    if u < -1e-4'f32 or u > 1.0001'f32: continue
    let qvec = cross(tvec, e1)
    let v = dot(dir, qvec) * invDet
    if v < -1e-4'f32 or u + v > 1.0001'f32: continue
    let t = dot(e2, qvec) * invDet
    if t > 0'f32 and t < bestT:
      bestT = t
      bestPos = origin + dir * t
      let w0 = max(0'f32, 1'f32 - u - v)
      let nInterp = mesh[].normals[tri[0]].rawVec3 * w0 +
                    mesh[].normals[tri[1]].rawVec3 * u +
                    mesh[].normals[tri[2]].rawVec3 * v
      bestN = safeNorm(nInterp)
      found = true
  (found, bestPos, bestN)

proc groomEyebrows*(
    faceSdf: ColliderSdf,
    leftEyeCenter, rightEyeCenter: Vec3,
    browLift = 0'f32,
    strandsPerBrow = 240,
    seed = 211'u32,
    targetMesh: ptr Mesh = nil,
    liftBySide = [0'f32,0'f32], tailBySide = [0'f32,0'f32],
    innerBySide = [0'f32,0'f32], heightMm = 0'f32, archMm = 0'f32, spreadMm = 0'f32,
    indexed = true,
): Mesh =
  ## Grow soft, directional anatomical eyebrow hairs anchored directly onto `targetMesh`
  ## (when provided, following Catmull-Clark + FACS brow motion at 0.0mm precision) or `faceSdf`.
  ## Set indexed=false for the exhaustive reference. All four points of a
  ## strand project along -Z. Bin the posed surface once, in triangle order.
  type Triangle = array[3, int32]
  var browTris: seq[Triangle]
  var grid: ProjectedGrid[Triangle,64,32]
  if targetMesh != nil:
    if indexed:
      let mid=(leftEyeCenter+rightEyeCenter)*0.5'f32
      grid=projectedGrid[Triangle,64,32]([mid[0]-0.08'f32,mid[1]-0.02'f32],0.0025'f32)
    let yLo = min(leftEyeCenter[1], rightEyeCenter[1]) + 0.005'f32
    let yHi = max(leftEyeCenter[1], rightEyeCenter[1]) + 0.042'f32
    let zLo = min(leftEyeCenter[2], rightEyeCenter[2]) - 0.015'f32
    for tri in targetMesh[].triangles:
      let p0 = targetMesh[].vertices[tri[0]].rawVec3
      let p1 = targetMesh[].vertices[tri[1]].rawVec3
      let p2 = targetMesh[].vertices[tri[2]].rawVec3
      if max(p0[1], max(p1[1], p2[1])) < yLo or min(p0[1], min(p1[1], p2[1])) > yHi: continue
      if max(p0[2], max(p1[2], p2[2])) < zLo: continue
      if indexed:
        # Cover the ray test's barycentric tolerance, including large faces.
        let span=max(max(abs(p1[0]-p0[0]),abs(p2[0]-p0[0])),
                     max(abs(p1[1]-p0[1]),abs(p2[1]-p0[1])))
        grid.insert(p0,p1,p2,tri,max(0.0001'f32,0.0004'f32*span))
      else:browTris.add tri
  template projectBrow(point:Vec3):untyped =
    block:
      let origin=point
      const down=[0'f32,0, -1]
      if indexed and targetMesh!=nil:
        raycastMesh(targetMesh,grid.candidates(origin[0],origin[1]),origin,down)
      else:raycastMesh(targetMesh,browTris,origin,down)
  var strands = newSeqOfCap[Strand](strandsPerBrow * 2)
  for sideIdx in 0..1:
    let side = if sideIdx == 0: -1'f32 else: 1'f32 # -1 left, +1 right
    let eyeC = if sideIdx == 0: leftEyeCenter else: rightEyeCenter
    for i in 0..<strandsPerBrow:
      let key=seed xor uint32(sideIdx*6719)
      template pick(channel:uint32):float32=hashStrand(i,channel,key)
      let u=(float32(i)+pick(0))/float32(strandsPerBrow)
      # Neighbouring hairs share a stream. A few fine outliers soften both edges.
      let guide=hashStrand(i div 9,12,key)-0.5
      let v=(pick(1)+pick(7)-1)*0.68+0.17*guide
      let lateral=smoothstep(0.58,1,u)
      let mature=(0.30+0.70*smoothstep(0,0.22,u))*(1-0.59*lateral)*
        (1-0.57*smoothstep(0.32,0.69,abs(v)))
      # Natural relaxed human brow contour: soft feathered medial head tapering smoothly toward
      # glabella (zero hard block edge!), gentle arch peaking above outer third, and fine tail.
      let uFeath = pow(u, 0.92'f32)
      let xOff = side * lerp(-0.0172'f32, 0.0220'f32, uFeath)
      let arch = exp(-pow((u - 0.64'f32) / 0.36'f32, 2'f32))
      let medialFade = smoothstep(0.0'f32, 0.24'f32, u)
      let yBase = lerp(0.0194'f32, 0.0174'f32, u) + (0.0030'f32 + archMm*0.001'f32) * arch +
        heightMm*0.001'f32 + innerBySide[sideIdx]*0.004'f32*(1-smoothstep(0.06'f32,0.7'f32,u)) +
        (browLift + liftBySide[sideIdx]) * 0.0036'f32 * (0.4'f32 + 0.6'f32 * arch) +
        tailBySide[sideIdx] * 0.0038'f32 * smoothstep(0.18'f32,0.72'f32,u)
      let width = lerp(0.0058'f32+spreadMm*0.001'f32, 0.0018'f32, smoothstep(0.55'f32, 1.0'f32, u)) * (0.50'f32 + 0.50'f32 * medialFade)
      let approxX = eyeC[0]+xOff+side*0.0021*(pick(8)-0.5)
      let approxY = eyeC[1]+yBase+v*(width+0.0011)+guide*0.00061-
        0.00078*lateral+0.00042*sin(13*u+hashStrand(sideIdx,24,seed)*Turn)

      var root, n: Vec3
      let rayHit = projectBrow(vec3(approxX, approxY, eyeC[2] + 0.060'f32))
      if rayHit.hit:
        root = rayHit.pos - rayHit.normal * 0.00015'f32
        n = rayHit.normal
      else:
        let approx = vec3(approxX, approxY, eyeC[2] + 0.016'f32)
        root = projectToSurface(faceSdf, approx, clearance = -0.0002'f32)
        n = sdfGrad(faceSdf, root)

      # Lower hairs rise into the arch. The top row sweeps down across
      # them, turning toward the temple. Ends are short and fine.
      let upright=1-smoothstep(0.04,0.42,u)
      let across=0.98-0.48*upright
      let liftAngle=0.76*upright-0.37*lateral+0.13*(1-u)-0.90*v+
        0.34*guide+0.48*(pick(4)-0.5)
      let flow=vec3(side*across,liftAngle,0.05)
      let tang=safeNorm(flow-n*dot(flow,n))
      let bend=cross(n,tang)*side
      let hairLen=(0.0033+0.0032*mature)*(0.54+0.72*pick(2))
      let archLift=0.00025+0.00058*pick(9)
      var pts = newSeq[Vec3](4)
      pts[0] = root
      for k in 1..3:
        let f = float32(k) / 3'f32
        let cand=root+(tang+bend*((0.28*(pick(10)-0.5)-0.32*upright)*f))*(hairLen*f)
        let lift=archLift*sin(f*2.77)+0.00015
        if targetMesh != nil:
          let sh = projectBrow(vec3(cand[0], cand[1], cand[2] + 0.030'f32))
          if sh.hit:
            pts[k] = sh.pos + sh.normal * lift
          else:
            pts[k] = cand + n * lift
        else:
          pts[k] = pushOutside(faceSdf, cand + n * lift, 0.00022'f32)
      var strand=browFibre(mature,pick(5),pick(3),mature)
      strand.points=pts
      strands.add strand
  buildCurveMesh(strands,radiusFloor=0.000006)

proc groomEyelashes*(
    eyeCenter: Vec3,
    globeR: float32,
    openHeight: float32,
    upperCount = 68,
    lowerCount = 26,
    seed = 307'u32,
    side = 0'f32,
): Mesh =
  ## Grow crisp, natural J-curling upper and lower eyelashes rooted cleanly inside the almond
  ## eyelid margin (short at medial canthus, gracefully sweeping longer toward lateral third).
  var strands = newSeqOfCap[Strand](upperCount + lowerCount)
  let archW = globeR * 0.90'f32
  for isUpper in [true, false]:
    let count = if isUpper: upperCount else: lowerCount
    let sgn = if isUpper: 1'f32 else: -1'f32
    for i in 0..<count:
      # Parameter `u` runs 0 (medial / inner corner) -> 1 (lateral / outer corner) when `side != 0`.
      let u = (float32(i) + 0.5'f32 + (hashStrand(i, 0, seed) - 0.5'f32) * 0.52'f32) / float32(count)
      let dirSide = if side < 0'f32: -1'f32 else: 1'f32
      let uEye = lerp(0.08'f32, 0.95'f32, u)
      let x = dirSide * lerp(-archW * 0.94'f32, archW * 0.98'f32, uEye)
      let uSkew = if isUpper: pow(uEye, 0.80'f32) else: pow(uEye, 1.15'f32)
      let arch = sin(uSkew * float32(PI))
      let tilt = lerp(-0.0008'f32, 0.0009'f32, uEye)
      let y = tilt + sgn * arch * openHeight * (if isUpper: 0.96'f32 else: 1.02'f32)
      let r2 = x * x + y * y
      let lashR = globeR + (if isUpper: 0.0018'f32 else: 0.0012'f32)
      let z = sqrt(max(0.00001'f32, lashR * lashR - min(r2, lashR * lashR * 0.94'f32)))
      let root = eyeCenter + vec3(x, y, z)
      # Natural human lash length profile: short & delicate medially, longest at outer third (u ~ 0.72)!
      let lenProfile = sin(pow(uEye, 0.65'f32) * float32(PI)) * (0.55'f32 + 0.58'f32 * smoothstep(0.10'f32, 0.75'f32, uEye))
      let baseLen = (if isUpper: 0.0054'f32 else: 0.0022'f32) * (0.38'f32 + 0.72'f32 * lenProfile) *
                    (0.82'f32 + 0.36'f32 * hashStrand(i, 1, seed))
      let fanX = dirSide * lerp(-0.08'f32, 0.48'f32, uEye) + (hashStrand(i, 3, seed) - 0.5'f32) * 0.14'f32
      let curlJitter = 0.82'f32 + 0.36'f32 * hashStrand(i, 4, seed)
      var pts = newSeq[Vec3](5)
      pts[0] = root
      for k in 1..4:
        let f = float32(k) / 4'f32
        # Graceful 40-deg forward-then-up J-curl: visible framing sweep without plastering the lid!
        let outZ = baseLen * (0.76'f32 * f + 0.04'f32 * f * f)
        let upY = if isUpper:
          baseLen * (0.06'f32 * f + 0.54'f32 * curlJitter * f * f)
        else:
          -baseLen * (0.22'f32 * f + 0.36'f32 * curlJitter * f * f)
        let sideX = fanX * baseLen * f
        pts[k] = root + vec3(sideX, upY, outZ)
      strands.add Strand(
        points: pts,
        rRoot: if isUpper: 0.000105'f32 else: 0.000062'f32,
        rTip: if isUpper: 0.000026'f32 else: 0.000016'f32,
        strandId: hashStrand(i, 2, seed),
        exposure: 0.30'f32,
      )
  buildCurveMesh(strands,radiusFloor=0.000012)

# Silky chestnut/brunette hair fiber material tuned for Marschner/Chiang cylindrical R+TT+TRT BSDF.
material pub humanHair:
  base:
    albedo = vec3(0.115, 0.062, 0.036)
    roughness = 0.24
    metal = 0.0
    coat = 0.62
    coatRoughness = 0.18
    sheen = 0.48
    sss = 0.68
    sssRadius = vec3(0.0045'f32, 0.0022'f32, 0.0009'f32)
  field:
    let strandVar = varying[0]
    let along = varying[1]
    let exposure = varying[2]
  surface:
    let dark = vec3(0.048, 0.024, 0.014)
    let warm = vec3(0.220, 0.115, 0.056)
    let baseStrand = lerp(dark, warm, strandVar)
    # Slightly darker roots, subtly sun-warmed tips, depth AO inside hair mass
    let tipLift = 0.72'f32 + 0.42'f32 * smoothstep(0.15'f32, 0.95'f32, along)
    albedo = baseStrand * tipLift * (0.58'f32 + 0.42'f32 * exposure)
    roughness = clamp(0.19'f32 + 0.12'f32 * (1'f32 - strandVar), 0.15'f32, 0.40'f32)

proc groomBabyHairs*(
    skullSdf: ColliderSdf,
    headCenter: Vec3,
    partX = -0.022'f32,
    strandCount = 380,
    seed = 523'u32,
    hairline:proc(angle,jitter:float32):Vec3 {.closure.} = nil,
    lengthScale=1'f32,
): Mesh =
  ## Grow fine, delicate wispy baby hairs curling softly along the forehead hairline and temples
  ## to melt the scalp-to-forehead transition organically into the skin.
  var strands = newSeqOfCap[Strand](strandCount)
  for i in 0..<strandCount:
    let u = (float32(i) + hashStrand(i, 0, seed)) / float32(strandCount)
    # Sweep around the anterior hairline arc from left temple (-78 deg) across forehead to right temple (+78 deg)
    let ang = lerp(-1.36'f32, 1.36'f32, u)
    let sa = sin(ang)
    let ca = cos(ang)
    let jitterY = (hashStrand(i, 1, seed) - 0.5'f32) * 0.014'f32
    let yArc = 0.072'f32 * ca * ca + 0.016'f32 * (1'f32 - ca * ca) + jitterY
    let seedPt = if hairline!=nil:hairline(ang,jitterY)
                 else:headCenter + vec3(sa * 0.078'f32, yArc, ca * 0.088'f32)
    let root = projectToSurface(skullSdf, seedPt, clearance = -0.0006'f32)
    let side = if root[0] >= partX: 1'f32 else: -1'f32
    let hLen = lengthScale*(0.012'f32 + 0.026'f32 * hashStrand(i, 2, seed))
    let segs = 5
    var pts = newSeq[Vec3](segs + 1)
    pts[0] = root
    var cur = root
    let phase = Turn * hashStrand(i, 3, seed)
    for k in 1..segs:
      let f = float32(k) / float32(segs)
      let n = sdfGrad(skullSdf, cur)
      let want = safeNorm(vec3(side * (0.78'f32 - 0.25'f32 * f),
                               -0.38'f32 - 0.65'f32 * f,
                               -0.18'f32 + 0.14'f32 * sin(f * 5.0'f32 + phase)))
      let tang = safeNorm(want - n * dot(want, n))
      let loft = 0.0004'f32 + 0.0014'f32 * sin(f * float32(PI) * 0.85'f32)
      cur = pushOutside(skullSdf, cur + tang * (hLen / float32(segs)), loft)
      pts[k] = cur
    var hair=wisp(1-smoothstep(-0.007,0.007,jitterY),hashStrand(i,5,seed),
      hashStrand(i,4,seed),0.85)
    hair.points=pts
    strands.add hair
  buildCurveMesh(strands,radiusFloor=0.000005)

proc groomVellusHair*(
    headMesh: Mesh,
    eyeLeft, eyeRight: Vec3,
    strandCount = 2200,
    seed = 419'u32,
    bindMesh:Mesh = nil, bindOffset=vec3(0,0,0),
): Mesh =
  ## Grow microscopic translucent facial vellus hair ("peach fuzz") rooted directly onto
  ## `headMesh` triangles across the cheeks, jawline, chin, temples, and outer ear rim.
  ## Almost invisible head-on, catching a photographic backlit rim halo along the silhouette.
  # Select on the immutable bind pose. Sample the corresponding posed
  # triangles below, so the follicle IDs survive a smile or blink.
  let rest = if bindMesh==nil:headMesh else:bindMesh
  if rest.vertices.len!=headMesh.vertices.len or rest.triangles.len!=headMesh.triangles.len:
    raise newException(ValueError,"Vellus hair requires matching bind topology")
  var eligible: seq[int]
  for ti, tri in rest.triangles:
    let p0 = rest.vertices[tri[0]].rawVec3
    let p1 = rest.vertices[tri[1]].rawVec3
    let p2 = rest.vertices[tri[2]].rawVec3
    let c = (p0 + p1 + p2) * (1'f32 / 3'f32) + bindOffset
    if c[1] < -0.105'f32 or c[1] > 0.068'f32 or c[2] < -0.010'f32: continue
    # Skip vermilion lips and orbital eye apertures
    if bindMesh==nil and headMesh.varying.len == rest.vertices.len:
      let lipV = (headMesh.varying[tri[0]][2] + headMesh.varying[tri[1]][2] + headMesh.varying[tri[2]][2]) * (1'f32 / 3'f32)
      if lipV > 0.18'f32: continue
    let dl = length([c[0] - eyeLeft[0], (c[1] - eyeLeft[1]) * 1.4'f32, c[2] - eyeLeft[2]])
    let dr = length([c[0] - eyeRight[0], (c[1] - eyeRight[1]) * 1.4'f32, c[2] - eyeRight[2]])
    if dl < 0.0185'f32 or dr < 0.0185'f32: continue
    # Restrict microscopic peach fuzz to lateral cheek & jaw silhouette (keeps chin front clean!)
    if abs(c[0]) < 0.024'f32 and c[1] > -0.105'f32 and c[1] < 0.030'f32: continue
    eligible.add ti

  if eligible.len == 0: return Mesh()
  var strands = newSeqOfCap[Strand](strandCount)
  for i in 0..<strandCount:
    let uIdx = (float32(i) * 0.75487766'f32 + hashStrand(i, 0, seed) * 0.02'f32) mod 1'f32
    let ti = eligible[clamp(int(uIdx * float32(eligible.len)), 0, eligible.len - 1)]
    let tri = headMesh.triangles[ti]
    var r1 = sqrt(hashStrand(i, 1, seed))
    var r2 = hashStrand(i, 2, seed)
    let w0 = 1'f32 - r1
    let w1 = r1 * (1'f32 - r2)
    let w2 = r1 * r2
    let root = headMesh.vertices[tri[0]].rawVec3 * w0 +
               headMesh.vertices[tri[1]].rawVec3 * w1 +
               headMesh.vertices[tri[2]].rawVec3 * w2
    let n = safeNorm(headMesh.normals[tri[0]].rawVec3 * w0 +
                     headMesh.normals[tri[1]].rawVec3 * w1 +
                     headMesh.normals[tri[2]].rawVec3 * w2)
    let side = if root[0] >= 0'f32: 1'f32 else: -1'f32
    let flow = safeNorm(vec3(side * 0.35'f32, -0.82'f32, -0.18'f32))
    let tang = safeNorm(flow - n * dot(flow, n))
    let hLen = 0.0006'f32 + 0.0006'f32 * hashStrand(i, 3, seed)
    var pts = newSeq[Vec3](3)
    pts[0] = root - n * 0.00004'f32
    pts[1] = root + tang * (hLen * 0.55'f32) + n * (hLen * 0.16'f32)
    pts[2] = root + tang * hLen + n * (hLen * 0.22'f32)
    strands.add Strand(
      points: pts,
      rRoot: 0.000018'f32,
      rTip: 0.000006'f32,
      strandId: hashStrand(i, 4, seed),
      exposure: 0.85'f32,
    )
  result = buildCurveMesh(strands)
  # The generic groom clamps radii to 50 microns. Restore the much smaller
  # vellus profile on the bound face, particularly in grazing highlights.
  if bindMesh!=nil:
    for i,v in result.curveVertices.mpairs:
      v[3] = lerp(0.000018'f32,0.000006'f32,result.varying[i][1])

# Translucent microscopic peach-fuzz vellus hair (delicate grazing rim only, never fuzzy!).
func vellusTint(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  s.dye=s.dye*(0.85'f32+0.30'f32*p.varying[0])

material pub vellusHair:
  base:
    albedo = vec3(0.68, 0.56, 0.44)
    roughness = 0.34
    metal = 0.0
    sheen = 0.85
    sss = 0.55
    sssRadius = vec3(0.004'f32, 0.003'f32, 0.002'f32)
    opacity = 0.24
  fibre vellusTint
