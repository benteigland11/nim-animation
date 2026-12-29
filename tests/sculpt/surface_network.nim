## Automated tests for `sculpt/surface_network` (Wave 3A: Surface Network & Mount Builder).
##
## Builds a multi-panel compound-curved automotive front-end network (mirrored hood +
## left and right front fenders sharing the exact fender seam curve + recessed hood vent +
## recessed headlamp pocket + child mounts via `onSurface`, `alongSeam`, and `inOpening`)
## and verifies:
## 1. Shared seam shutline distance matches requested 4 mm gap within < 1.0 mm across the
##    entire seam (zero subdivision border-shrinkage holes).
## 2. Every panel passes `Mesh.validate()` and outward normal orientation checks.
## 3. `mirrorX` negates `varying.x` symmetrically for continuous center stripes.
## 4. `onSurface`, `alongSeam`, and `inOpening` mounted child parts sit within < 0.5 mm of
##    the actual subdivided triangulated surface both at rest AND under a rigid 45 deg
##    parent transformation (`parentPose`).
## 5. `emitNetwork` emits clean Sculpt pieces and `auditNetworkSeams` passes with 0 errors.

import std/[math, tables, unittest]
import sculpt/surface_network

func pointToTriangleDist(p, a, b, c: Vec3): float32 =
  ## Exact Euclidean distance from point `p` to 3D triangle `(a, b, c)`.
  let ab = b - a
  let ac = c - a
  let ap = p - a
  let d1 = dot(ab, ap)
  let d2 = dot(ac, ap)
  if d1 <= 0'f32 and d2 <= 0'f32:
    return length(p - a)

  let bp = p - b
  let d3 = dot(ab, bp)
  let d4 = dot(ac, bp)
  if d3 >= 0'f32 and d4 <= d3:
    return length(p - b)

  let vc = d1 * d4 - d3 * d2
  if vc <= 0'f32 and d1 >= 0'f32 and d3 <= 0'f32:
    let v = d1 / (d1 - d3)
    return length(p - (a + ab * v))

  let cp = p - c
  let d5 = dot(ab, cp)
  let d6 = dot(ac, cp)
  if d6 >= 0'f32 and d5 <= d6:
    return length(p - c)

  let vb = d5 * d2 - d1 * d6
  if vb <= 0'f32 and d2 >= 0'f32 and d6 <= 0'f32:
    let w = d2 / (d2 - d6)
    return length(p - (a + ac * w))

  let va = d3 * d6 - d5 * d4
  if va <= 0'f32 and (d4 - d3) >= 0'f32 and (d5 - d6) >= 0'f32:
    let w = (d4 - d3) / ((d4 - d3) + (d5 - d6))
    return length(p - (b + (c - b) * w))

  let denom = 1'f32 / (va + vb + vc)
  let v = vb * denom
  let w = vc * denom
  length(p - (a + ab * v + ac * w))

func pointToMeshDist(p: Vec3, mesh: Mesh, pose = identityPose()): float32 =
  var best = 1e30'f32
  for tri in mesh.triangles:
    let a = apply(pose, mesh.vertices[tri[0]]).rawVec3
    let b = apply(pose, mesh.vertices[tri[1]]).rawVec3
    let c = apply(pose, mesh.vertices[tri[2]]).rawVec3
    let d = pointToTriangleDist(p, a, b, c)
    if d < best:
      best = d
  best

proc buildFrontEndNetwork(): SurfaceNetwork =
  surfaceNetwork("gt_front_end"):
    curve centerline, bezier((0.0, 0.30, 2.25), (0.0, 0.56, 1.85), (0.0, 0.72, 1.30), (0.0, 0.76, 0.72))
    curve fenderCrestR, bezier((0.76, 0.34, 2.12), (0.86, 0.64, 1.75), (0.88, 0.74, 1.25), (0.86, 0.78, 0.72))
    curve fenderOuterR, bezier((0.94, 0.24, 2.02), (1.02, 0.48, 1.68), (1.02, 0.56, 1.22), (0.98, 0.60, 0.72))

    curve hoodNoseR, bezier((0.0, 0.30, 2.25), (0.32, 0.31, 2.23), (0.58, 0.33, 2.18), (0.76, 0.34, 2.12))
    curve hoodCowlR, bezier((0.0, 0.76, 0.72), (0.30, 0.77, 0.72), (0.60, 0.77, 0.72), (0.86, 0.78, 0.72))

    curve fenderNoseR, bezier((0.76, 0.34, 2.12), (0.84, 0.32, 2.10), (0.90, 0.28, 2.06), (0.94, 0.24, 2.02))
    curve fenderCowlR, bezier((0.86, 0.78, 0.72), (0.91, 0.74, 0.72), (0.95, 0.68, 0.72), (0.98, 0.60, 0.72))

    # Mirrored left-side curves sharing exact symmetry with hood's mirrored -X seam
    curve fenderCrestL, mirrorX(fenderCrestR)
    curve fenderOuterL, mirrorX(fenderOuterR)
    curve fenderNoseL, reverse(mirrorX(fenderNoseR))
    curve fenderCowlL, reverse(mirrorX(fenderCowlR))

    panel hood:
      bounds centerline, fenderCrestR, hoodNoseR, hoodCowlR
      grid 8, 8
      gap 0.004
      flange 0.015
      subdiv 2
      mirrorX true

    panel fenderR:
      bounds fenderCrestR, fenderOuterR, fenderNoseR, fenderCowlR
      grid 6, 8
      gap 0.004
      flange 0.015
      subdiv 2

    panel fenderL:
      bounds fenderOuterL, fenderCrestL, fenderNoseL, fenderCowlL
      grid 6, 8
      gap 0.004
      flange 0.015
      subdiv 2

    recess hoodVent:
      on hood
      uv 0.25..0.75, 0.35..0.65
      depth 0.045

    recess headlampR:
      on fenderR
      uv 0.15..0.85, 0.10..0.38
      depth 0.055

suite "sculpt/surface_network":
  test "Multi-panel front end passes auditNetworkSeams with < 1.0 mm seam error across both fenders":
    let net = buildFrontEndNetwork()
    let report = auditNetworkSeams(net, maxGapErrorM = 0.001'f32, samples = 17)
    if not report.ok:
      echo "Audit errors: ", report.errors
    check report.ok
    check report.errors.len == 0
    check report.panelCount == 3
    check report.seamChecks.len == 2
    for sc in report.seamChecks:
      check sc.passed
      check abs(sc.expectedGapM - 0.004'f32) < 1e-6'f32
      check abs(sc.meanGapM - 0.004'f32) < 0.001'f32
      check abs(sc.minGapM - 0.004'f32) < 0.001'f32
      check abs(sc.maxGapM - 0.004'f32) < 0.001'f32

  test "Every panel mesh validates cleanly, has outward normals, and mirrorX negates varying.x":
    let net = buildFrontEndNetwork()
    for name in ["hood", "fenderR", "fenderL"]:
      let m = panelMesh(net, name)
      m.validate()
      check m.vertices.len > 100
      check m.triangles.len > 100
      check m.varying.len == m.vertices.len

      # Check upward/outward average normal orientation
      var avgNy = 0'f32
      for nm in m.normals:
        avgNy += nm.rawVec3[1]
      avgNy /= float32(m.normals.len)
      check avgNy > 0.25'f32

    # Check mirrorX symmetric varying.x negation on hood for continuous center stripes
    let hoodMesh = panelMesh(net, "hood")
    var posCount = 0
    var negCount = 0
    for i, v in hoodMesh.vertices:
      let p = v.rawVec3
      let vr = hoodMesh.varying[i]
      if p[0] > 0.05'f32:
        inc posCount
        check vr[0] > 0.0'f32
        check abs(vr[0] - p[0]) < 0.02'f32
      elif p[0] < -0.05'f32:
        inc negCount
        check vr[0] < 0.0'f32
        check abs(vr[0] - p[0]) < 0.02'f32
    check posCount > 50 and negCount > 50

  test "onSurface, alongSeam, and inOpening sit within < 0.5 mm at rest and under 45 deg parentPose":
    let net = buildFrontEndNetwork()
    let hoodMesh = panelMesh(net, "hood")
    let fenderRMesh = panelMesh(net, "fenderR")

    # Test points outside recessed regions on hood and fenderR
    let hoodBadgePose = onSurface(net, "hood", 0.50'f32, 0.15'f32)
    let hoodBadgePt = apply(hoodBadgePose, localPoint(0'f32, 0'f32, 0'f32)).rawVec3
    let distHoodRest = pointToMeshDist(hoodBadgePt, hoodMesh)
    check distHoodRest < 0.0005'f32

    let mirrorMountPose = onSurface(net, "fenderR", 0.50'f32, 0.80'f32)
    let mirrorMountPt = apply(mirrorMountPose, localPoint(0'f32, 0'f32, 0'f32)).rawVec3
    let distFenderRest = pointToMeshDist(mirrorMountPt, fenderRMesh)
    check distFenderRest < 0.0005'f32

    # Test mirrored side mount on hood
    let hoodBadgeLeftPose = onSurface(net, "hood", 0.50'f32, 0.15'f32, mirrorSide = true)
    let hoodBadgeLeftPt = apply(hoodBadgeLeftPose, localPoint(0'f32, 0'f32, 0'f32)).rawVec3
    check abs(hoodBadgeLeftPt[0] + hoodBadgePt[0]) < 1e-5'f32
    check pointToMeshDist(hoodBadgeLeftPt, hoodMesh) < 0.0005'f32

    # Test inOpening recessed floor mounts (vent + headlamp)
    let ventPose = inOpening(net, "hoodVent")
    let ventPt = apply(ventPose, localPoint(0'f32, 0'f32, 0'f32)).rawVec3
    let distVentRest = pointToMeshDist(ventPt, hoodMesh)
    check distVentRest < 0.0005'f32

    let lampPose = inOpening(net, "headlampR")
    let lampPt = apply(lampPose, localPoint(0'f32, 0'f32, 0'f32)).rawVec3
    let distLampRest = pointToMeshDist(lampPt, fenderRMesh)
    check distLampRest < 0.0005'f32

    # Test alongSeam mount on shared fender crest
    let seamPose = alongSeam(net, "fenderCrestR", 0.50'f32, normalHint = vec3(0'f32, 1'f32, 0'f32))
    let seamPt = apply(seamPose, localPoint(0'f32, 0'f32, 0'f32)).rawVec3
    let expectedSeamPt = sample(net.getCurve("fenderCrestR"), 0.50'f32)
    check length(seamPt - vec3(expectedSeamPt[0], expectedSeamPt[1], expectedSeamPt[2])) < 1e-5'f32
    # Should sit ~2 mm (half of 4 mm shutline gap) from both hood and fenderR
    check abs(pointToMeshDist(seamPt, hoodMesh) - 0.002'f32) < 0.0008'f32
    check abs(pointToMeshDist(seamPt, fenderRMesh) - 0.002'f32) < 0.0008'f32

    # Apply a rigid 45 deg hinge transformation (e.g. hood/door swinging open 45 deg!)
    let hingePivot = moveBy(0.0'f32, 0.76'f32, 0.72'f32)
    let hingeBack = moveBy(0.0'f32, -0.76'f32, -0.72'f32)
    let open45 = hingePivot * pitch(radians(float32(PI) * 0.25'f32)) * yaw(radians(0.18'f32)) * hingeBack

    let hoodBadgeOpen = onSurface(net, "hood", 0.50'f32, 0.15'f32, parentPose = open45)
    let hoodBadgeOpenPt = apply(hoodBadgeOpen, localPoint(0'f32, 0'f32, 0'f32)).rawVec3
    check pointToMeshDist(hoodBadgeOpenPt, hoodMesh, pose = open45) < 0.0005'f32

    let ventOpen = inOpening(net, "hoodVent", parentPose = open45)
    let ventOpenPt = apply(ventOpen, localPoint(0'f32, 0'f32, 0'f32)).rawVec3
    check pointToMeshDist(ventOpenPt, hoodMesh, pose = open45) < 0.0005'f32

    let lampOpen = inOpening(net, "headlampR", parentPose = open45)
    let lampOpenPt = apply(lampOpen, localPoint(0'f32, 0'f32, 0'f32)).rawVec3
    check pointToMeshDist(lampOpenPt, fenderRMesh, pose = open45) < 0.0005'f32

    # Verify strict rigid-motion invariance (0.0 mm detachment!)
    let transformedRestVent = apply(open45, localPoint(ventPt[0], ventPt[1], ventPt[2])).rawVec3
    check length(ventOpenPt - transformedRestVent) < 1e-5'f32

  test "emitNetwork emits valid Sculpture pieces with custom finishes, poses, and mounted props":
    let net = buildFrontEndNetwork()
    var art: Sculpture
    let paint = markIVClearcoat()
    let trim = enamel(vec3(0.08'f32, 0.09'f32, 0.10'f32), metal = 0.7'f32, roughness = 0.25'f32)
    let glass = enamel(vec3(0.75'f32, 0.82'f32, 0.88'f32), metal = 0.0'f32, roughness = 0.05'f32, coat = 1.0'f32)

    let hoodOpenPose = moveBy(0.0'f32, 0.76'f32, 0.72'f32) *
                       pitch(radians(float32(PI) * 0.25'f32)) *
                       moveBy(0.0'f32, -0.76'f32, -0.72'f32)
    let customPoses = {"hood": hoodOpenPose}.toTable
    let customFinishes = {"fenderR": paint}.toTable

    art.emitNetwork(root(), net, defaultFinish = paint,
                    panelFinishes = customFinishes, panelPoses = customPoses)

    # Mount a headlamp lens in opening, a hood vent grille in opening, and a mirror on fender
    let ventMesh = blockMesh(vec3(0.18'f32, 0.012'f32, 0.14'f32))
    let lampMesh = blockMesh(vec3(0.12'f32, 0.020'f32, 0.16'f32))
    let mirrorMesh = blockMesh(vec3(0.08'f32, 0.050'f32, 0.06'f32))
    let trimSite = root().child("mounted_hardware", identityPose())
    art.put(trimSite, "hood_vent_louver", ventMesh, trim,
            inOpening(net, "hoodVent", offset = 0.006'f32, parentPose = hoodOpenPose))
    art.put(trimSite, "headlamp_lens_r", lampMesh, glass,
            inOpening(net, "headlampR", offset = 0.010'f32))
    art.put(trimSite, "side_mirror_r", mirrorMesh, trim,
            onSurface(net, "fenderR", 0.55'f32, 0.82'f32, offset = 0.025'f32))

    check art.pieces.len == 6
    for piece in art.pieces:
      piece.mesh.validate()
      check isFinite(piece.toWorld)

  test "Plain-proc API supports catmullRom, polyline, subCurve, and openBottom cutouts":
    let net = newSurfaceNetwork("plain_api_demo")
    let cU0 = catmullRomCurve([
      [0.0'f32, 0.0'f32, 0.0'f32],
      [0.0'f32, 0.08'f32, 0.5'f32],
      [0.0'f32, 0.04'f32, 1.0'f32],
    ])
    let cU1 = catmullRomCurve([
      [0.8'f32, 0.0'f32, 0.0'f32],
      [0.8'f32, 0.10'f32, 0.5'f32],
      [0.8'f32, 0.04'f32, 1.0'f32],
    ])
    let cV0 = polylineCurve([[0.0'f32, 0.0'f32, 0.0'f32], [0.8'f32, 0.0'f32, 0.0'f32]])
    let cV1 = polylineCurve([[0.0'f32, 0.04'f32, 1.0'f32], [0.8'f32, 0.04'f32, 1.0'f32]])

    net.addCurve("left", cU0)
    net.addCurve("right", cU1)
    net.addCurve("front", cV0)
    net.addCurve("rear", cV1)
    net.addPanel("deck", "left", "right", "front", "rear",
                 gridU = 6, gridV = 6, gapM = 0.004'f32, flangeDepthM = 0.012'f32,
                 subdiv = 1, flipNormal = true)
    net.addRecess("cutout", "deck", 0.25'f32, 0.75'f32, 0.25'f32, 0.75'f32,
                  depthM = 0.03'f32, openBottom = true)

    let m = panelMesh(net, "deck")
    m.validate()
    let rep = auditNetworkSeams(net)
    check rep.ok
    let cutPose = inOpening(net, "cutout")
    check isFinite(cutPose)

  test "bodySkin locks rest-space varying and reverse flips winding cleanly":
    proc domeSurf(u, v: float32): Vec3 =
      let x = (u - 0.5'f32) * 1.2'f32
      let z = (v - 0.5'f32) * 1.0'f32
      let y = 0.25'f32 - 0.18'f32 * (x * x + z * z)
      vec3(x, y, z)

    let fwd = bodySkin(12, 10, domeSurf, reverse = false)
    let rev = bodySkin(12, 10, domeSurf, reverse = true)
    fwd.validate()
    rev.validate()
    check fwd.varying.len == fwd.vertices.len
    check rev.varying.len == rev.vertices.len
    for i, v in fwd.vertices:
      check length(fwd.varying[i] - v.rawVec3) < 1e-6'f32
    # Center vertex normals must oppose each other when reverse = true
    var avgFwdY = 0'f32
    var avgRevY = 0'f32
    for n in fwd.normals: avgFwdY += n.rawVec3[1]
    for n in rev.normals: avgRevY += n.rawVec3[1]
    avgFwdY /= float32(fwd.normals.len)
    avgRevY /= float32(rev.normals.len)
    check avgFwdY * avgRevY < -0.5'f32

  test "trimmedOpeningPatch builds exact single-contract aperture with < 0.0001 m seam error":
    # Compound-curved shell surface (like a curved fairing, spacecraft hull, or fender)
    proc curvedHull(u, v: float32): Vec3 =
      let x = 0.20'f32 + 0.80'f32 * u
      let z = 0.60'f32 + 1.10'f32 * v
      let y = 0.55'f32 + 0.14'f32 * sin(u * float32(PI)) - 0.10'f32 * (v - 0.4'f32) * (v - 0.4'f32)
      vec3(x, y, z)

    # Outer square loop in [0, 1]^2 parameterized by t in [0, 1] (CCW)
    proc outerSquare(t: float32): tuple[u, v: float32] =
      let s = (t - floor(t)) * 4'f32
      if s < 1'f32: (s, 0'f32)
      elif s < 2'f32: (1'f32, s - 1'f32)
      elif s < 3'f32: (1'f32 - (s - 2'f32), 1'f32)
      else: (0'f32, 1'f32 - (s - 3'f32))

    # Smooth elliptical aperture loop centered at (0.5, 0.5) (CCW, aligned with outerSquare phase)
    proc innerEllipse(t: float32): tuple[u, v: float32] =
      let ang = (t - 0.125'f32) * Turn
      (0.5'f32 + 0.22'f32 * cos(ang), 0.5'f32 + 0.18'f32 * sin(ang))

    let ap = trimmedOpeningPatch(
      surface = curvedHull,
      outerBound = outerSquare,
      apertureBound = innerEllipse,
      depthM = 0.06'f32,
      domeM = 0.008'f32,
      gasketRadiusM = 0.004'f32,
      segsU = 12,
      segsV = 8,
      flipNormal = false,
    )

    check ap.skinMeshes.len == 4
    check ap.returnWalls.len == 4
    check ap.backingMesh != nil
    check ap.coverLensMesh != nil
    check ap.gasketMesh != nil
    check isFinite(ap.interiorFrame)

    # Validate every mesh & verify rest-space varying is locked on every single piece
    for m in ap.skinMeshes:
      m.validate()
      check m.varying.len == m.vertices.len
      for i, v in m.vertices:
        check length(m.varying[i] - v.rawVec3) < 1e-6'f32
    for m in ap.returnWalls:
      m.validate()
      check m.varying.len == m.vertices.len
    ap.backingMesh.validate()
    check ap.backingMesh.varying.len == ap.backingMesh.vertices.len
    ap.coverLensMesh.validate()
    check ap.coverLensMesh.varying.len == ap.coverLensMesh.vertices.len
    ap.gasketMesh.validate()
    check ap.gasketMesh.varying.len == ap.gasketMesh.vertices.len

    # Verify EXACT aperture seam vertex sharing (< 0.0001 m error!) across:
    # 1) skinMeshes[q] inner rim <-> returnWalls[q] top rim
    # 2) skinMeshes[q] inner rim <-> coverLensMesh outer rim
    # 3) returnWalls[q] bottom rim <-> backingMesh outer rim
    proc minVertexDist(pt: Vec3, mesh: Mesh): float32 =
      result = Inf.float32
      for v in mesh.vertices:
        let d = length(v.rawVec3 - pt)
        if d < result: result = d

    let wCols = 12 + 1
    var maxSkinToWall = 0'f32
    var maxSkinToLens = 0'f32
    var maxWallToBack = 0'f32
    for q in 0 .. 3:
      let skin = ap.skinMeshes[q]
      let wall = ap.returnWalls[q]
      let wallBottomStart = wall.vertices.len - wCols
      for i in 0 ..< wCols:
        let rimPt = skin.vertices[i].rawVec3 # sv = 0 row on skin
        maxSkinToWall = max(maxSkinToWall, minVertexDist(rimPt, wall))
        maxSkinToLens = max(maxSkinToLens, minVertexDist(rimPt, ap.coverLensMesh))
        let botPt = wall.vertices[wallBottomStart + i].rawVec3 # sv = 1 row on return wall
        maxWallToBack = max(maxWallToBack, minVertexDist(botPt, ap.backingMesh))

    check maxSkinToWall < 0.0001'f32
    check maxSkinToLens < 0.0001'f32
    check maxWallToBack < 0.0001'f32

    # Cover lens center should dome outward by ~domeM above curvedHull(0.5, 0.5)
    let centerSurf = curvedHull(0.5'f32, 0.5'f32)
    let lensCenter = ap.coverLensMesh.vertices[0].rawVec3
    check abs(length(lensCenter - centerSurf) - 0.008'f32) < 0.0005'f32

    # Interior frame origin should sit at recessed backing floor (~depthM below surface)
    let floorOrigin = apply(ap.interiorFrame, localPoint(0'f32, 0'f32, 0'f32)).rawVec3
    check abs(length(floorOrigin - centerSurf) - 0.06'f32) < 0.001'f32

    # Also test flipNormal = true (must validate and flip lens dome direction)
    let apFlip = trimmedOpeningPatch(
      surface = curvedHull,
      outerBound = outerSquare,
      apertureBound = innerEllipse,
      depthM = 0.05'f32,
      domeM = 0.006'f32,
      flipNormal = true,
    )
    for m in apFlip.skinMeshes: m.validate()
    for m in apFlip.returnWalls: m.validate()
    apFlip.backingMesh.validate()
    apFlip.coverLensMesh.validate()
    apFlip.gasketMesh.validate()
    let lensFlipCenter = apFlip.coverLensMesh.vertices[0].rawVec3
    check dot(lensCenter - centerSurf, lensFlipCenter - centerSurf) < 0'f32

  test "circularArchFlank generates valid wheel-well (YZ) and tunnel-portal (XY) flanks + return lips":
    # 1. Wheel-well arch in YZ plane (side X = +0.94 m)
    let wheelCenter = vec3(0.94'f32, 0.35'f32, 1.36'f32)
    proc wheelOuter(t: float32): Vec3 =
      vec3(0.92'f32, 0.78'f32, 0.90'f32 + 0.92'f32 * t)
    let (wFlank, wLip) = circularArchFlank(
      archCenter = wheelCenter,
      archRadius = 0.36'f32,
      startAngle = 0'f32,
      endAngle = float32(PI),
      outerCurve = wheelOuter,
      returnDepthM = 0.035'f32,
      segsT = 24,
      segsV = 6,
    )
    wFlank.validate()
    wLip.validate()
    check wFlank.varying.len == wFlank.vertices.len
    check wLip.varying.len == wLip.vertices.len

    # Arch rim row on flank matches returnLip entry row within < 0.0001 m
    var maxArchSeam = 0'f32
    for i in 0 .. 24:
      let p = wFlank.vertices[i].rawVec3
      var best = Inf.float32
      for v in wLip.vertices:
        best = min(best, length(v.rawVec3 - p))
      maxArchSeam = max(maxArchSeam, best)
    check maxArchSeam < 0.0001'f32

    # Return lip extends inward (-X) by returnDepthM (0.035 m)
    var minLipX = Inf.float32
    for v in wLip.vertices:
      minLipX = min(minLipX, v.rawVec3[0])
    check abs(minLipX - (0.94'f32 - 0.035'f32)) < 0.001'f32

    # 2. Tunnel portal arch in XY plane (Z = 0)
    let portalCenter = vec3(0'f32, 0'f32, 0'f32)
    proc portalOuter(t: float32): Vec3 =
      let x = 2.2'f32 * (1'f32 - 2'f32 * t)
      let y = 2.4'f32
      vec3(x, y, 0'f32)
    let (pFlank, pLip) = circularArchFlank(
      archCenter = portalCenter,
      archRadius = 1.4'f32,
      startAngle = 0'f32,
      endAngle = float32(PI),
      outerCurve = portalOuter,
      returnDepthM = 0.08'f32,
      segsT = 24,
      segsV = 6,
    )
    pFlank.validate()
    pLip.validate()
    var minPortalZ = Inf.float32
    for v in pLip.vertices:
      minPortalZ = min(minPortalZ, v.rawVec3[2])
    check abs(minPortalZ - (-0.08'f32)) < 0.001'f32
