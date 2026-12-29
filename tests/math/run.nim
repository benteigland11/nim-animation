## Standalone test suite for Ticket M (src/math/api.nim).
## Run:
##   nim c -r --mm:orc --path:. --nimcache:/tmp/nimcache_math -o:/tmp/nimbin_math_run tests/math/run.nim
##   nim c -r -d:release --mm:orc --path:. --nimcache:/tmp/nimcache_math_rel -o:/tmp/nimbin_math_run_rel tests/math/run.nim

import std/[math, os, osproc, strutils]
import contracts/v1
import src/math/api as m

const
  ValidSchemaStages = [
    "read", "plan", "sample", "kernel", "layout", "render", "inspect", "export", "bake"
  ]

proc assertMathError[T](rep: Report[T], opSubstring: string) =
  doAssert rep.hasErrors(), "expected error Report for " & opSubstring
  doAssert not rep.isOk()
  doAssert rep.issues.len >= 1
  let iss = rep.issues[0]
  doAssert iss.code == "MATH001", "expected MATH001, got " & iss.code
  doAssert iss.severity == Severity.error
  doAssert iss.stage in ValidSchemaStages, "invalid schema stage: " & iss.stage
  doAssert iss.message.len > 0
  doAssert iss.hint.len > 0
  doAssert int64(iss.tick) == -1'i64
  doAssert opSubstring in iss.message,
    "expected '" & opSubstring & "' in message: " & iss.message

proc testLayoutAndColumnIndexing() =
  # Value sizes matching contracts/v1.nim
  doAssert sizeof(Point[World]) == 12
  doAssert sizeof(Direction[Local]) == 12
  doAssert sizeof(Normal[World]) == 12
  doAssert sizeof(Affine[Local, World]) == 64

  # SPEC §2.2 literal ergonomics check
  let pAuthor = m.worldPoint(-1, 0.7, 0)
  let dAuthor = m.localOffset(0, -0.4, 0)
  doAssert m.approxEq(pAuthor, m.worldPoint(-1.0'f32, 0.7'f32, 0.0'f32))
  doAssert m.approxEq(dAuthor, m.localOffset(0.0'f32, -0.4'f32, 0.0'f32))

  # Translation puts (tx, ty, tz, 1) in column 3 (cols[3][0..3]) with identity linear part
  let t = m.translation[Local, World]([3'f32, -4'f32, 5'f32])
  doAssert t.cols[0] == [1'f32, 0'f32, 0'f32, 0'f32]
  doAssert t.cols[1] == [0'f32, 1'f32, 0'f32, 0'f32]
  doAssert t.cols[2] == [0'f32, 0'f32, 1'f32, 0'f32]
  doAssert t.cols[3] == [3'f32, -4'f32, 5'f32, 1'f32]
  doAssert m.translationPart(t) == [3'f32, -4'f32, 5'f32]

  # Explicit column-indexed cols[column][row] asymmetry check:
  # Column 0 = (2, 3, 4, 0), Column 1 = (5, 0, 0, 0), Column 2 = (0, 0, 1, 0), Column 3 = (10, 20, 30, 1)
  let colMat = m.fromColumns[Local, World](
    [2'f32, 3'f32, 4'f32, 0'f32],
    [5'f32, 0'f32, 0'f32, 0'f32],
    [0'f32, 0'f32, 1'f32, 0'f32],
    [10'f32, 20'f32, 30'f32, 1'f32],
  )
  # Applying to basis X direction (1, 0, 0) must produce column 0: (2, 3, 4)
  let ex = m.apply(colMat, m.localOffset(1, 0, 0))
  doAssert m.approxEq(ex, m.worldDirection(2, 3, 4))
  # Applying to basis Y direction (0, 1, 0) must produce column 1: (5, 0, 0)
  let ey = m.apply(colMat, m.localOffset(0, 1, 0))
  doAssert m.approxEq(ey, m.worldDirection(5, 0, 0))
  # Applying to origin point (0, 0, 0) must produce column 3 translation: (10, 20, 30)
  let orig = m.apply(colMat, m.localPoint(0, 0, 0))
  doAssert m.approxEq(orig, m.worldPoint(10, 20, 30))

  echo "[PASS] layout & column-indexed cols[column][row] checks"

proc testUnitsAndConversions() =
  let deg90 = m.degrees(90.0'f32)
  let radHalfPi = m.toRadians(deg90)
  doAssert m.approxEq(m.toFloat64(radHalfPi), PI / 2.0, 1e-6, 1e-6)
  doAssert m.approxEq(m.toFloat32(m.toDegrees(radHalfPi)), 90.0'f32, 1e-5, 1e-5)

  let deg180 = m.degrees(180.0'f32)
  doAssert m.approxEq(m.toFloat64(m.toRadians(deg180)), PI, 1e-6, 1e-6)

  let len1 = m.metres(1.5'f32)
  let len2 = m.metres(2.25'f32)
  doAssert m.approxEq(m.toFloat32(len1 + len2), 3.75'f32)
  doAssert len1 < len2

  let dur1 = m.seconds(0.5'f32)
  let dur2 = dur1 * 3.0'f32
  doAssert m.approxEq(m.toFloat32(dur2), 1.5'f32)

  echo "[PASS] distinct unit types & explicit conversions"

proc testAffinePointsDirectionsAndOrder() =
  # Point - Point -> Direction, Point + Direction -> Point
  let a = m.worldPoint(1, 2, 3)
  let b = m.worldPoint(4, -2, 10)
  let diff = b - a
  doAssert m.approxEq(diff, m.worldDirection(3, -4, 7))
  doAssert m.approxEq(a + diff, b)
  doAssert m.approxEq(b - diff, a)
  doAssert m.approxEq(m.lerp(a, b, 0.0), a)
  doAssert m.approxEq(m.lerp(a, b, 1.0), b)
  doAssert m.approxEq(m.lerp(a, b, 0.5), m.worldPoint(2.5, 0, 6.5))

  # Point (w=1) vs Direction (w=0) under translation
  let tr = m.translation[Local, World]([10'f32, -20'f32, 30'f32])
  let lp = m.localPoint(1, 2, 3)
  let ld = m.localOffset(1, 2, 3)
  let wp = m.apply(tr, lp)
  let wd = m.apply(tr, ld)
  doAssert m.approxEq(wp, m.worldPoint(11, -18, 33))
  doAssert m.approxEq(wd, m.worldDirection(1, 2, 3))

  # Composition order: right-to-left (bc * ab)(p) == bc(ab(p))
  let sc = m.scaling[Local, Local](2, 3, 4)
  let rotZ = m.rotationZ[Local, Local](m.toRadians(m.degrees(90)))
  let trLW = m.translation[Local, World]([5'f32, -1'f32, 2'f32])

  # First scale, then rotateZ, then translate
  let sr = m.compose(rotZ, sc)
  let tsr = m.compose(trLW, sr)
  let p0 = m.localPoint(1, 2, 3)
  # scale -> (2, 6, 12); rotZ(90) -> (-6, 2, 12); translate -> (-1, 1, 14)
  let expectedP = m.worldPoint(-1, 1, 14)
  doAssert m.approxEq(m.apply(tsr, p0), expectedP, 1e-5, 1e-5)
  doAssert m.approxEq(m.apply(tsr, p0), m.apply(trLW, m.apply(rotZ, m.apply(sc, p0))), 1e-5, 1e-5)

  # Reverse order (translate first in World, then scale in World) must differ!
  let trWW = m.translation[World, World]([5'f32, -1'f32, 2'f32])
  let scWW = m.scaling[World, World](2, 3, 4)
  let sThenT = m.compose(trWW, scWW)
  let tThenS = m.compose(scWW, trWW)
  let pw = m.worldPoint(1, 1, 1)
  doAssert m.approxEq(m.apply(sThenT, pw), m.worldPoint(7, 2, 6))
  doAssert m.approxEq(m.apply(tThenS, pw), m.worldPoint(12, 0, 12))
  doAssert not m.approxEq(m.apply(sThenT, pw), m.apply(tThenS, pw))

  # Inverse round-trip for rotation + nonuniform scale + translation
  let invRep = m.inverse(tsr)
  doAssert invRep.isOk()
  let invTsr = invRep.value
  doAssert m.approxEq(m.compose(invTsr, tsr), m.identity[Local, Local](), 1e-5, 1e-5)
  doAssert m.approxEq(m.compose(tsr, invTsr), m.identity[World, World](), 1e-5, 1e-5)
  doAssert m.approxEq(m.apply(invTsr, m.apply(tsr, p0)), p0, 1e-5, 1e-5)

  # Vector helpers & normalization errors
  let v1 = m.worldDirection(3, 4, 0)
  doAssert m.approxEq(m.length(v1), 5.0'f32)
  let n1 = m.normalize(v1)
  doAssert n1.isOk()
  doAssert m.approxEq(n1.value, m.worldDirection(0.6, 0.8, 0))
  doAssert m.approxEq(m.cross(m.worldDirection(1, 0, 0), m.worldDirection(0, 1, 0)), m.worldDirection(0, 0, 1))

  assertMathError(m.normalize(m.worldDirection(0, 0, 0)), "normalize")
  assertMathError(m.normalize(m.worldDirection(NaN, 1, 0)), "normalize")
  assertMathError(m.normalize(m.worldDirection(Inf, 0, 0)), "normalize")

  echo "[PASS] point vs direction, composition order, inverse, vector helpers"

proc testNonuniformScaleAndObliqueNormal() =
  # Nonuniform scale + rotation + shear + translation
  let scaleM = m.scaling[Local, Local](2.5, 0.35, 1.8)
  let rotM = m.compose(
    m.rotationY[Local, Local](m.toRadians(m.degrees(37))),
    m.rotationX[Local, Local](m.toRadians(m.degrees(-23)))
  )
  let shearM = m.fromColumns[Local, World](
    [1'f32, 0.25'f32, -0.15'f32, 0'f32],
    [0.4'f32, 1'f32, 0.2'f32, 0'f32],
    [-0.1'f32, 0.3'f32, 1'f32, 0'f32],
    [3.5'f32, -2.0'f32, 7.25'f32, 1'f32],
  )
  let fullM = m.compose(shearM, m.compose(rotM, scaleM))

  # Oblique normal and two independent orthogonal tangents in Local space
  let nLocalRep = m.unitNormal[Local](1.2, -2.3, 0.9)
  doAssert nLocalRep.isOk()
  let nLocal = nLocalRep.value

  let t1Raw = m.cross(m.direction[Local](m.rawVec3(nLocal)), m.localOffset(0, 0, 1))
  let t1Rep = m.normalize(t1Raw)
  doAssert t1Rep.isOk()
  let t1 = t1Rep.value
  let t2Rep = m.normalize(m.cross(m.direction[Local](m.rawVec3(nLocal)), t1))
  doAssert t2Rep.isOk()
  let t2 = t2Rep.value

  doAssert abs(m.dot(nLocal, t1)) < 1e-6'f32
  doAssert abs(m.dot(nLocal, t2)) < 1e-6'f32

  # Transform normal via inverse transpose & tangents via forward affine
  let nWorldRep = m.transformNormal(fullM, nLocal)
  doAssert nWorldRep.isOk()
  let nWorld = nWorldRep.value
  doAssert abs(m.length(nWorld) - 1.0'f32) < 1e-6'f32

  let t1World = m.normalize(m.apply(fullM, t1)).value
  let t2World = m.normalize(m.apply(fullM, t2)).value

  let dot1 = abs(m.dot(nWorld, t1World))
  let dot2 = abs(m.dot(nWorld, t2World))
  doAssert dot1 < 1e-5'f32, "transformed normal not orthogonal to tangent 1: " & $dot1
  doAssert dot2 < 1e-5'f32, "transformed normal not orthogonal to tangent 2: " & $dot2

  # Verify naive forward transform of normal FAILS orthogonality (proves test sensitivity)
  let naiveN = m.normalize(m.apply(fullM, m.direction[Local](m.rawVec3(nLocal)))).value
  let naiveErr = max(abs(m.dot(naiveN, t1World)), abs(m.dot(naiveN, t2World)))
  doAssert naiveErr > 0.1'f32, "expected naive normal transform to break orthogonality"

  # Reflection (negative determinant) also preserves orthogonality
  let reflM = m.scaling[Local, World](-1.5, 0.5, 2.0)
  let nRefl = m.transformNormal(reflM, nLocal)
  doAssert nRefl.isOk()
  let t1Refl = m.normalize(m.apply(reflM, t1)).value
  let t2Refl = m.normalize(m.apply(reflM, t2)).value
  doAssert abs(m.dot(nRefl.value, t1Refl)) < 1e-5'f32
  doAssert abs(m.dot(nRefl.value, t2Refl)) < 1e-5'f32

  # Singular, ill-conditioned, and nonfinite rejections (MATH001)
  let singularScale = m.scaling[Local, World](2, 0, 1)
  assertMathError(m.transformNormal(singularScale, nLocal), "transformNormal")
  assertMathError(m.inverse(singularScale), "inverse")

  let rank2 = m.fromColumns[Local, World](
    [1'f32, 2'f32, 3'f32, 0'f32],
    [2'f32, 4'f32, 6'f32, 0'f32],
    [0'f32, 0'f32, 1'f32, 0'f32],
    [0'f32, 0'f32, 0'f32, 1'f32],
  )
  assertMathError(m.transformNormal(rank2, nLocal), "transformNormal")
  assertMathError(m.inverse(rank2), "inverse")

  let illCond = m.scaling[Local, World](1e4'f32, 1'f32, 1e-4'f32)
  assertMathError(m.transformNormal(illCond, nLocal), "transformNormal")
  assertMathError(m.inverse(illCond), "inverse")

  let nanMat = m.scaling[Local, World](NaN, 1, 1)
  assertMathError(m.transformNormal(nanMat, nLocal), "transformNormal")
  assertMathError(m.inverse(nanMat), "inverse")

  let infMat = m.translation[Local, World]([float32(Inf), 0'f32, 0'f32])
  assertMathError(m.transformNormal(infMat, nLocal), "transformNormal")
  assertMathError(m.inverse(infMat), "inverse")

  assertMathError(m.transformNormal(fullM, m.localNormal(0, 0, 0)), "transformNormal")
  assertMathError(m.transformNormal(fullM, m.localNormal(NaN, 1, 0)), "transformNormal")

  echo "[PASS] nonuniform scale/shear/reflection oblique normal & singular/ill-conditioned MATH001"

proc testCameraBasisAndProjection() =
  # Canonical transfer camera from contracts/transfer.json
  let camRep = m.makeCamera(
    eye = m.worldPoint(4, 3.3, 7),
    target = m.worldPoint(0, 1, 0),
    up = m.worldDirection(0, 1, 0),
    vfov = m.radians(0.62'f32),
    nearM = m.metres(0.1'f32),
    farM = m.metres(40.0'f32),
  )
  doAssert camRep.isOk()
  let cam = camRep.value

  let basisRep = m.cameraBasis(cam)
  doAssert basisRep.isOk()
  let b = basisRep.value

  # Orthonormality and right-handedness: cross(right, correctedUp) == -forward
  doAssert abs(m.length(b.forward) - 1.0'f32) < 1e-6'f32
  doAssert abs(m.length(b.right) - 1.0'f32) < 1e-6'f32
  doAssert abs(m.length(b.correctedUp) - 1.0'f32) < 1e-6'f32
  doAssert abs(m.dot(b.forward, b.right)) < 1e-6'f32
  doAssert abs(m.dot(b.forward, b.correctedUp)) < 1e-6'f32
  doAssert abs(m.dot(b.right, b.correctedUp)) < 1e-6'f32
  doAssert m.approxEq(m.cross(b.right, b.correctedUp), -b.forward, 1e-5, 1e-5)

  # View matrix checks
  let viewRep = m.viewMatrix(cam)
  doAssert viewRep.isOk()
  let V = viewRep.value
  let dist = m.length(cam.target - cam.eye)

  doAssert m.approxEq(m.apply(V, cam.eye), m.viewPoint(0, 0, 0), 1e-5, 1e-5)
  let targetView = m.apply(V, cam.target)
  doAssert m.approxEq(targetView, m.viewPoint(0, 0, -dist), 1e-5, 1e-5)
  doAssert m.z(targetView) < 0'f32 # in front has negative Z
  doAssert m.approxEq(m.apply(V, cam.eye + b.right), m.viewPoint(1, 0, 0), 1e-5, 1e-5)
  doAssert m.approxEq(m.apply(V, cam.eye + b.correctedUp), m.viewPoint(0, 1, 0), 1e-5, 1e-5)

  # Projection matrix & target projects to exact image center
  let width = 640'i32
  let height = 360'i32
  let aspect = float32(width) / float32(height)
  let projRep = m.projectionMatrix(cam, aspect)
  doAssert projRep.isOk()
  let P = projRep.value

  let clipTarget = m.project(targetView, P)
  doAssert clipTarget == m.project(P, targetView)
  doAssert m.approxEq(clipTarget[0], 0'f32, 1e-5, 1e-5)
  doAssert m.approxEq(clipTarget[1], 0'f32, 1e-5, 1e-5)
  doAssert m.approxEq(clipTarget[3], dist, 1e-5, 1e-5)

  let ndcTargetRep = m.perspectiveDivide(clipTarget)
  doAssert ndcTargetRep.isOk()
  let ndcTarget = ndcTargetRep.value
  doAssert m.approxEq(ndcTarget[0], 0'f32, 1e-5, 1e-5)
  doAssert m.approxEq(ndcTarget[1], 0'f32, 1e-5, 1e-5)
  doAssert ndcTarget[2] > -1'f32 and ndcTarget[2] < 1'f32

  let pxTarget = m.ndcToPixel(ndcTarget, width, height)
  doAssert m.approxEq(pxTarget[0], 320.0'f32, 1e-4, 1e-5)
  doAssert m.approxEq(pxTarget[1], 180.0'f32, 1e-4, 1e-5)

  # Near and far planes map to OpenGL NDC depth -1 and +1
  let nearNdc = m.perspectiveDivide(m.project(m.viewPoint(0, 0, -cam.nearM), P)).value
  let farNdc = m.perspectiveDivide(m.project(m.viewPoint(0, 0, -cam.farM), P)).value
  doAssert m.approxEq(nearNdc, [0'f32, 0'f32, -1'f32], 1e-5, 1e-5)
  doAssert m.approxEq(farNdc, [0'f32, 0'f32, 1'f32], 1e-5, 1e-5)

  # Frustum corners verify vertical FOV and row-0-at-top image convention
  let halfH = float32(float64(cam.nearM) * tan(0.5'f64 * float64(cam.vfovRad)))
  let halfW = halfH * aspect
  let topRightNdc = m.perspectiveDivide(m.project(m.viewPoint(halfW, halfH, -cam.nearM), P)).value
  doAssert m.approxEq(topRightNdc, [1'f32, 1'f32, -1'f32], 1e-5, 1e-5)
  let pxTR = m.ndcToPixel(topRightNdc, width, height)
  doAssert m.approxEq(pxTR[0], float32(width), 1e-4, 1e-5)
  doAssert m.approxEq(pxTR[1], 0'f32, 1e-4, 1e-5) # row 0 is top

  # view * model composition maps Local -> View
  let model = m.translation[Local, World]([0'f32, 1'f32, 0'f32]) # target position
  let modelView = m.compose(V, model)
  doAssert m.approxEq(m.apply(modelView, m.localPoint(0, 0, 0)), targetView, 1e-5, 1e-5)

  # Perspective divide w = 0 and NaN rejections
  assertMathError(m.perspectiveDivide([1'f32, 2'f32, 3'f32, 0'f32]), "perspectiveDivide")
  assertMathError(m.perspectiveDivide([float32(NaN), 0'f32, 0'f32, 1'f32]), "perspectiveDivide")

  # Invalid camera rejections (MATH001)
  var badCam = cam
  badCam.target = badCam.eye
  assertMathError(m.cameraBasis(badCam), "cameraBasis")

  badCam = cam
  badCam.up = b.forward
  assertMathError(m.cameraBasis(badCam), "cameraBasis")

  badCam = cam
  badCam.up = -b.forward
  assertMathError(m.cameraBasis(badCam), "cameraBasis")

  badCam = cam
  badCam.up = m.worldDirection(0, 0, 0)
  assertMathError(m.cameraBasis(badCam), "cameraBasis")

  badCam = cam
  badCam.vfovRad = 0'f32
  assertMathError(m.cameraBasis(badCam), "cameraBasis")

  badCam = cam
  badCam.vfovRad = float32(PI)
  assertMathError(m.cameraBasis(badCam), "cameraBasis")

  badCam = cam
  badCam.nearM = 0'f32
  assertMathError(m.cameraBasis(badCam), "cameraBasis")

  badCam = cam
  badCam.nearM = 10'f32
  badCam.farM = 10'f32
  assertMathError(m.cameraBasis(badCam), "cameraBasis")

  badCam = cam
  badCam.nearM = 12'f32
  badCam.farM = 10'f32
  assertMathError(m.cameraBasis(badCam), "cameraBasis")

  badCam = cam
  badCam.eye = m.worldPoint(NaN, 1, 2)
  assertMathError(m.cameraBasis(badCam), "cameraBasis")

  badCam = cam
  badCam.farM = Inf
  assertMathError(m.cameraBasis(badCam), "cameraBasis")

  assertMathError(m.projectionMatrix(cam, 0'f32), "perspective")
  assertMathError(m.projectionMatrix(cam, -1.5'f32), "perspective")
  assertMathError(m.projectionMatrix(cam, NaN), "perspective")

  # NaN / Inf tolerance comparisons must always fail (SPEC §3.3)
  doAssert not m.approxEq(NaN, NaN)
  doAssert not m.approxEq(Inf, Inf)
  doAssert not m.approxEq(-Inf, -Inf)
  doAssert not m.approxEq(1.0'f32, float32(NaN))
  doAssert not m.approxEq(m.worldPoint(NaN, 0, 0), m.worldPoint(NaN, 0, 0))

  echo "[PASS] camera basis, view/projection matrices, target->center & invalid camera MATH001"

proc runNimCheckSnippet(name, body: string, expectCompile: bool) =
  let tmpDir = "/tmp/nim_math_compile_tests"
  createDir(tmpDir)
  let srcPath = tmpDir / (name & ".nim")
  let cacheDir = "/tmp/nimcache_math_check_" & name
  let fullCode = """
import contracts/v1
import src/math/api as m

let worldToView = m.identity[World, View]()
let localToWorld = m.identity[Local, World]()
let proj = m.perspective(m.radians(0.62'f32), 1.5'f32, m.metres(0.1'f32), m.metres(40.0'f32)).value
""" & body & "\n"
  writeFile(srcPath, fullCode)
  let (output, exitCode) = execCmdEx(
    "nim check --mm:orc --hints:off --path:. --nimcache:" & quoteShell(cacheDir) & " " & quoteShell(srcPath)
  )
  if expectCompile:
    doAssert exitCode == 0,
      "POSITIVE CONTROL FAILED (" & name & ") exit=" & $exitCode & ":\n" & output
  else:
    doAssert exitCode != 0,
      "NEGATIVE TEST UNEXPECTEDLY COMPILED (" & name & "):\n" & fullCode

proc testCompileRejectionWithPositiveControls() =
  # Positive controls proving the harness imports and valid forms compile cleanly
  runNimCheckSnippet("pos_apply_point", "discard m.apply(worldToView, m.worldPoint(1, 2, 3))", true)
  runNimCheckSnippet("pos_apply_dir", "discard m.apply(localToWorld, m.localOffset(1, 0, 0))", true)
  runNimCheckSnippet("pos_transform_normal", "discard m.transformNormal(localToWorld, m.localNormal(0, 1, 0))", true)
  runNimCheckSnippet("pos_compose_order", "discard m.compose(worldToView, localToWorld)", true)
  runNimCheckSnippet("pos_project_view", "discard m.project(m.viewPoint(0, 0, -5), proj)", true)
  runNimCheckSnippet("pos_angle_rad", "discard m.rotationX[Local, World](m.toRadians(m.degrees(90.0)))", true)
  runNimCheckSnippet("pos_point_plus_dir", "discard m.worldPoint(1, 2, 3) + m.worldDirection(1, 0, 0)", true)
  # Unqualified import check: Severity.error stays completely distinct
  let tmpDir = "/tmp/nim_math_compile_tests"
  createDir(tmpDir)
  let unqualPath = tmpDir / "pos_unqual_severity.nim"
  writeFile(unqualPath, """
import contracts/v1
import src/math/api
let s: Severity = error
let s2: Severity = Severity.error
doAssert s == s2
discard worldPoint(-1, 0.7, 0)
discard localOffset(0, -0.4, 0)
""")
  let (uOut, uCode) = execCmdEx(
    "nim check --mm:orc --hints:off --path:. --nimcache:/tmp/nimcache_math_check_unqual " & quoteShell(unqualPath)
  )
  doAssert uCode == 0, "Unqualified Severity.error check failed:\n" & uOut

  # Compile-rejection tests for every invalid space / semantic / unit misuse
  runNimCheckSnippet("neg_wrong_point_space", "discard m.apply(worldToView, m.localPoint(1, 2, 3))", false)
  runNimCheckSnippet("neg_wrong_dir_space", "discard m.apply(localToWorld, m.worldDirection(1, 0, 0))", false)
  runNimCheckSnippet("neg_normal_as_point", "discard m.apply(localToWorld, m.localNormal(0, 1, 0))", false)
  runNimCheckSnippet("neg_point_plus_wrong_dir", "discard m.worldPoint(1, 2, 3) + m.localOffset(1, 0, 0)", false)
  runNimCheckSnippet("neg_point_plus_point", "discard m.worldPoint(1, 2, 3) + m.worldPoint(4, 5, 6)", false)
  runNimCheckSnippet("neg_point_minus_wrong_space", "discard m.worldPoint(1, 2, 3) - m.localPoint(1, 2, 3)", false)
  runNimCheckSnippet("neg_bad_compose_order", "discard m.compose(localToWorld, worldToView)", false)
  runNimCheckSnippet("neg_project_world_point", "discard m.project(m.worldPoint(0, 0, -5), proj)", false)
  runNimCheckSnippet("neg_wrong_angle_degrees", "discard m.rotationX[Local, World](m.degrees(90.0))", false)
  runNimCheckSnippet("neg_wrong_angle_raw_float", "discard m.rotationX[Local, World](1.57'f32)", false)
  runNimCheckSnippet("neg_implicit_space_assign", "let p: Point[World] = m.localPoint(1, 2, 3); discard p", false)
  runNimCheckSnippet("neg_normal_as_direction", "let d: Direction[World] = m.worldNormal(0, 1, 0); discard d", false)
  runNimCheckSnippet("neg_mix_metres_seconds", "let x = m.metres(1.0) + m.seconds(1.0); discard x", false)
  runNimCheckSnippet("neg_mix_rad_deg", "let a = m.radians(1.0) + m.degrees(1.0); discard a", false)

  echo "[PASS] compile-rejection suite (7 positive controls + 14 negative tests via nim check)"

when isMainModule:
  testLayoutAndColumnIndexing()
  testUnitsAndConversions()
  testAffinePointsDirectionsAndOrder()
  testNonuniformScaleAndObliqueNormal()
  testCameraBasisAndProjection()
  testCompileRejectionWithPositiveControls()
  echo "ALL MATH TESTS PASSED"
