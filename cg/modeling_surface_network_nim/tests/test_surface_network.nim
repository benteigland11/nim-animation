import std/[math, unittest]
import surface_network_lib

suite "surface_network_lib":
  test "Curve3D Bezier, Catmull-Rom, polyline sampling, tangent, and exact subCurve":
    let bz = bezierCurve(
      vec3f(0.0, 0.30, 2.25),
      vec3f(0.0, 0.56, 1.85),
      vec3f(0.0, 0.72, 1.30),
      vec3f(0.0, 0.76, 0.72),
    )
    check vDist(sample(bz, 0.0'f32), vec3f(0.0, 0.30, 2.25)) < 1e-6'f32
    check vDist(sample(bz, 1.0'f32), vec3f(0.0, 0.76, 0.72)) < 1e-6'f32
    let tanMid = tangent(bz, 0.5'f32)
    check abs(vLen(tanMid) - 1.0'f32) < 1e-5'f32
    check tanMid[2] < 0.0'f32

    let sub = subCurve(bz, 0.25'f32, 0.75'f32)
    for k in 0 .. 10:
      let s = float32(k) / 10.0'f32
      let origT = 0.25'f32 + 0.50'f32 * s
      check vDist(sample(sub, s), sample(bz, origT)) < 1e-5'f32

    let cr = catmullRomCurve([
      vec3f(0.0, 0.0, 0.0),
      vec3f(0.5, 0.2, 0.0),
      vec3f(1.0, 0.1, 0.0),
      vec3f(1.5, 0.0, 0.0),
    ])
    check vDist(sample(cr, 0.0'f32), vec3f(0.0, 0.0, 0.0)) < 1e-5'f32
    check vDist(sample(cr, 1.0'f32), vec3f(1.5, 0.0, 0.0)) < 1e-5'f32
    let crSub = subCurve(cr, 0.2'f32, 0.8'f32)
    check vDist(sample(crSub, 0.0'f32), sample(cr, 0.2'f32)) < 1e-4'f32
    check vDist(sample(crSub, 1.0'f32), sample(cr, 0.8'f32)) < 1e-4'f32

    let pl = polylineCurve([vec3f(0.0, 0.0, 0.0), vec3f(1.0, 0.0, 0.0), vec3f(1.0, 1.0, 0.0)])
    check abs(curveLength(pl) - 2.0'f32) < 1e-4'f32
    check vDist(sample(pl, 0.5'f32), vec3f(1.0, 0.0, 0.0)) < 1e-4'f32

  test "CoonsPatch corner compatibility check, exact boundary interpolation, and orthonormal SurfaceFrame":
    let cU0 = bezierCurve(vec3f(0.0, 0.30, 2.25), vec3f(0.0, 0.56, 1.85), vec3f(0.0, 0.72, 1.30), vec3f(0.0, 0.76, 0.72))
    let cU1 = bezierCurve(vec3f(0.76, 0.34, 2.12), vec3f(0.86, 0.64, 1.75), vec3f(0.88, 0.74, 1.25), vec3f(0.86, 0.78, 0.72))
    let cV0 = bezierCurve(vec3f(0.0, 0.30, 2.25), vec3f(0.32, 0.31, 2.23), vec3f(0.58, 0.33, 2.18), vec3f(0.76, 0.34, 2.12))
    let cV1 = bezierCurve(vec3f(0.0, 0.76, 0.72), vec3f(0.30, 0.77, 0.72), vec3f(0.60, 0.77, 0.72), vec3f(0.86, 0.78, 0.72))

    let patch = makeCoonsPatch(cU0, cU1, cV0, cV1)
    for k in 0 .. 10:
      let s = float32(k) / 10.0'f32
      check vDist(evalPatch(patch, 0.0'f32, s), sample(cU0, s)) < 1e-5'f32
      check vDist(evalPatch(patch, 1.0'f32, s), sample(cU1, s)) < 1e-5'f32
      check vDist(evalPatch(patch, s, 0.0'f32), sample(cV0, s)) < 1e-5'f32
      check vDist(evalPatch(patch, s, 1.0'f32), sample(cV1, s)) < 1e-5'f32

    let fr = surfaceFrame(patch, 0.5'f32, 0.5'f32, offsetM = 0.01'f32)
    check abs(vLen(fr.tangentU) - 1.0'f32) < 1e-5'f32
    check abs(vLen(fr.tangentV) - 1.0'f32) < 1e-5'f32
    check abs(vLen(fr.normal) - 1.0'f32) < 1e-5'f32
    check abs(vDot(fr.tangentU, fr.tangentV)) < 1e-5'f32
    check abs(vDot(fr.tangentU, fr.normal)) < 1e-5'f32
    check abs(vDot(fr.tangentV, fr.normal)) < 1e-5'f32
    check vDot(vCross(fr.tangentU, fr.tangentV), fr.normal) > 0.9999'f32
    check fr.normal[1] > 0.5'f32

    let sf = seamFrame(cU1, 0.4'f32, normalHint = vec3f(0.0, 1.0, 0.0))
    check vDot(vCross(sf.tangentU, sf.tangentV), sf.normal) > 0.9999'f32
    check vDist(sf.pos, sample(cU1, 0.4'f32)) < 1e-5'f32

    # Mismatched corner must raise ValueError
    let badV1 = bezierCurve(vec3f(0.0, 0.95, 0.72), vec3f(0.30, 0.95, 0.72), vec3f(0.60, 0.95, 0.72), vec3f(0.86, 0.78, 0.72))
    expect ValueError:
      discard makeCoonsPatch(cU0, cU1, cV0, badV1)

  test "Adjacent panels sharing a seam curve preserve 4mm shutline gap after subdivision":
    let centerLine = bezierCurve(vec3f(0.0, 0.30, 2.25), vec3f(0.0, 0.56, 1.85), vec3f(0.0, 0.72, 1.30), vec3f(0.0, 0.76, 0.72))
    let sharedSeam = bezierCurve(vec3f(0.76, 0.34, 2.12), vec3f(0.86, 0.64, 1.75), vec3f(0.88, 0.74, 1.25), vec3f(0.86, 0.78, 0.72))
    let outerSide = bezierCurve(vec3f(0.94, 0.24, 2.02), vec3f(1.02, 0.48, 1.68), vec3f(1.02, 0.56, 1.22), vec3f(0.98, 0.60, 0.72))

    let topFront = bezierCurve(vec3f(0.0, 0.30, 2.25), vec3f(0.32, 0.31, 2.23), vec3f(0.58, 0.33, 2.18), vec3f(0.76, 0.34, 2.12))
    let topRear = bezierCurve(vec3f(0.0, 0.76, 0.72), vec3f(0.30, 0.77, 0.72), vec3f(0.60, 0.77, 0.72), vec3f(0.86, 0.78, 0.72))
    let sideFront = bezierCurve(vec3f(0.76, 0.34, 2.12), vec3f(0.84, 0.32, 2.10), vec3f(0.90, 0.28, 2.06), vec3f(0.94, 0.24, 2.02))
    let sideRear = bezierCurve(vec3f(0.86, 0.78, 0.72), vec3f(0.91, 0.74, 0.72), vec3f(0.95, 0.68, 0.72), vec3f(0.98, 0.60, 0.72))

    let topPatch = makeCoonsPatch(centerLine, sharedSeam, topFront, topRear)
    let sidePatch = makeCoonsPatch(sharedSeam, outerSide, sideFront, sideRear)

    var topCage = buildPanelCage(topPatch, gridU = 8, gridV = 8, gapM = 0.004'f32,
                                 flangeDepthM = 0.015'f32, skipMidlineX = true)
    var sideCage = buildPanelCage(sidePatch, gridU = 6, gridV = 8, gapM = 0.004'f32,
                                  flangeDepthM = 0.015'f32)

    check verifyOutwardWinding(topCage).ok
    check verifyOutwardWinding(sideCage).ok

    topCage = mirrorPanelCageX(topCage)
    check verifyOutwardWinding(topCage).ok

    fitCageToSubdivision(topCage, levels = 2)
    fitCageToSubdivision(sideCage, levels = 2)

    let topSub = subdividePure(topCage, levels = 2)
    let sideSub = subdividePure(sideCage, levels = 2)

    let stats = measureSeamGap(topSub, sideSub, sharedSeam, samples = 17)
    check abs(stats.meanGapM - 0.004'f32) < 0.001'f32
    check abs(stats.minGapM - 0.004'f32) < 0.001'f32
    check abs(stats.maxGapM - 0.004'f32) < 0.001'f32

  test "recessRegion punches UV-exact pocket and mirrorPanelCageX negates varying.x":
    let cU0 = bezierCurve(vec3f(0.0, 0.30, 2.25), vec3f(0.0, 0.56, 1.85), vec3f(0.0, 0.72, 1.30), vec3f(0.0, 0.76, 0.72))
    let cU1 = bezierCurve(vec3f(0.76, 0.34, 2.12), vec3f(0.86, 0.64, 1.75), vec3f(0.88, 0.74, 1.25), vec3f(0.86, 0.78, 0.72))
    let cV0 = bezierCurve(vec3f(0.0, 0.30, 2.25), vec3f(0.32, 0.31, 2.23), vec3f(0.58, 0.33, 2.18), vec3f(0.76, 0.34, 2.12))
    let cV1 = bezierCurve(vec3f(0.0, 0.76, 0.72), vec3f(0.30, 0.77, 0.72), vec3f(0.60, 0.77, 0.72), vec3f(0.86, 0.78, 0.72))
    let patch = makeCoonsPatch(cU0, cU1, cV0, cV1)

    var cage = buildPanelCage(patch, gridU = 8, gridV = 8, gapM = 0.004'f32, flangeDepthM = 0.014'f32,
                              extraUKnots = [0.25'f32, 0.75'f32], extraVKnots = [0.35'f32, 0.65'f32],
                              skipMidlineX = true)
    let floorFrame = recessRegion(cage, 0.25'f32, 0.75'f32, 0.35'f32, 0.65'f32, depthM = 0.045'f32)
    check vDot(vCross(floorFrame.tangentU, floorFrame.tangentV), floorFrame.normal) > 0.9999'f32
    let surfFrame = surfaceFrame(patch, 0.5'f32, 0.5'f32)
    check abs(vDist(surfFrame.pos, floorFrame.pos) - 0.045'f32) < 1e-4'f32
    check verifyOutwardWinding(cage).ok

    let mirrored = mirrorPanelCageX(cage)
    check verifyOutwardWinding(mirrored).ok
    var sawPosX = false
    var sawNegX = false
    for i, p in mirrored.vertices:
      if p[0] > 0.1'f32:
        sawPosX = true
        check mirrored.varying[i][0] > 0.0'f32
      elif p[0] < -0.1'f32:
        sawNegX = true
        check mirrored.varying[i][0] < 0.0'f32
    check sawPosX and sawNegX

  test "mergeKnots snapping and bounded PIA fitting prevent slivers and folding on narrow curved recessed panels":
    let seamA = bezierCurve(vec3f(0.76, 0.34, 2.12), vec3f(0.86, 0.64, 1.75), vec3f(0.88, 0.74, 1.25), vec3f(0.86, 0.78, 0.72))
    let seamB = bezierCurve(vec3f(0.94, 0.24, 2.02), vec3f(1.02, 0.48, 1.68), vec3f(1.02, 0.56, 1.22), vec3f(0.98, 0.60, 0.72))
    let edge0 = bezierCurve(vec3f(0.76, 0.34, 2.12), vec3f(0.84, 0.32, 2.10), vec3f(0.90, 0.28, 2.06), vec3f(0.94, 0.24, 2.02))
    let edge1 = bezierCurve(vec3f(0.86, 0.78, 0.72), vec3f(0.91, 0.74, 0.72), vec3f(0.95, 0.68, 0.72), vec3f(0.98, 0.60, 0.72))
    let patch = makeCoonsPatch(seamA, seamB, edge0, edge1)
    var cage = buildPanelCage(patch, gridU = 6, gridV = 8, gapM = 0.004'f32, flangeDepthM = 0.015'f32,
                              extraUKnots = [0.15'f32, 0.85'f32], extraVKnots = [0.10'f32, 0.38'f32])
    let fl = recessRegion(cage, 0.15'f32, 0.85'f32, 0.10'f32, 0.38'f32, depthM = 0.055'f32)
    check vIsFinite(fl.pos)
    fitCageToSubdivision(cage, levels = 2)
    check verifyOutwardWinding(cage).ok
