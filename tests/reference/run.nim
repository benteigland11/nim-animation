## Standalone verification & throughput suite for Ticket V (src/reference/api.nim).
## Run (debug):
##   nim c -r --mm:orc --path:. --nimcache:/tmp/nimcache_reference -o:/tmp/nimbin_reference_run tests/reference/run.nim
## Run (release):
##   nim c -r -d:release --mm:orc --path:. --nimcache:/tmp/nimcache_reference_rel -o:/tmp/nimbin_reference_run_rel tests/reference/run.nim

import std/[algorithm, math, monotimes, strformat, times]
import ../../contracts/v1
import ../../contracts/ports
import ../../src/math/api as mathApi
import ../../src/reference/api as refApi

proc approxEq32(a, b: float32, tol: float64 = 1e-5): bool =
  mathApi.isFinite(a) and mathApi.isFinite(b) and abs(float64(a) - float64(b)) <= tol

proc approxEqVec4(a, b: Vec4, tol: float64 = 1e-5): bool =
  approxEq32(a[0], b[0], tol) and
  approxEq32(a[1], b[1], tol) and
  approxEq32(a[2], b[2], tol) and
  approxEq32(a[3], b[3], tol)

proc makeBoxInstance(id: string, center: Vec3, extent: Vec3, albedo: Vec3): Instance =
  Instance(
    id: Id(id),
    toWorld: mathApi.translation[Local, World](center),
    extent: extent,
    albedo: albedo,
  )

proc transferCamera(): Camera =
  Camera(
    eye: mathApi.worldPoint(4.0'f32, 3.3'f32, 7.0'f32),
    target: mathApi.worldPoint(0.0'f32, 1.0'f32, 0.0'f32),
    up: mathApi.worldDirection(0.0'f32, 1.0'f32, 0.0'f32),
    vfovRad: 0.62'f32,
    nearM: 0.1'f32,
    farM: 40.0'f32,
  )

proc makeTransferSnapshot(tick: Tick, headPos, cargoPos: Vec3): Snapshot =
  # Ascending ASCII ID order: cargo (label 1), floor (label 2), head (label 3).
  Snapshot(
    tick: tick,
    camera: transferCamera(),
    instances: @[
      makeBoxInstance("cargo", cargoPos, [0.8'f32, 0.6'f32, 0.6'f32], [0.9'f32, 0.3'f32, 0.04'f32]),
      makeBoxInstance("floor", [0.0'f32, -0.05'f32, 0.0'f32], [12.0'f32, 0.1'f32, 12.0'f32], [0.12'f32, 0.15'f32, 0.2'f32]),
      makeBoxInstance("head", headPos, [0.52'f32, 0.2'f32, 0.46'f32], [0.08'f32, 0.55'f32, 0.55'f32]),
    ],
  )

proc expectedLambert(nx, ny, nz: float64, albedo: Vec3): Vec4 =
  let invLen = 1.0'f64 / sqrt(50.0'f64)
  let lx = -3.0'f64 * invLen
  let ly =  5.0'f64 * invLen
  let lz =  4.0'f64 * invLen
  let ndotl = max(0.0'f64, nx * lx + ny * ly + nz * lz)
  let d = 0.22'f64 + 0.78'f64 * ndotl
  [float32(d * float64(albedo[0])), float32(d * float64(albedo[1])), float32(d * float64(albedo[2])), 1.0'f32]

proc verifyImageInvariants(frame: Snapshot, img: Image) =
  let expectedLen = int(img.width) * int(img.height)
  doAssert img.rgba.len == expectedLen
  doAssert img.depthM.len == expectedLen
  doAssert img.labels.len == expectedLen

  let maxLabel = uint32(frame.instances.len)
  for idx in 0 ..< expectedLen:
    let c = img.rgba[idx]
    let d = img.depthM[idx]
    let lbl = img.labels[idx]
    doAssert mathApi.isFinite(c), "Nonfinite RGBA at pixel " & $idx
    doAssert mathApi.isFinite(d), "Nonfinite depth at pixel " & $idx
    doAssert c[3] == 1.0'f32, "Alpha must be 1.0"
    doAssert lbl <= maxLabel, "Invalid label " & $lbl & " > " & $maxLabel
    if lbl == 0'u32:
      doAssert d == 0.0'f32, "Background pixel must have depth 0.0"
      doAssert c == refApi.BackgroundColor, "Background pixel color mismatch"
    else:
      doAssert d > 0.0'f32, "Foreground pixel must have positive depth"
      doAssert d >= frame.camera.nearM and d <= frame.camera.farM,
        "Foreground depth " & $d & " outside [" & $frame.camera.nearM & ", " & $frame.camera.farM & "]"

# ---------------------------------------------------------------------------
# Test 1: Compile-time port check & Severity.error hygiene
# ---------------------------------------------------------------------------
proc testPortAssignment() =
  let check: ports.Draw = refApi.draw
  let snap = Snapshot(
    tick: Tick(0),
    camera: transferCamera(),
    instances: @[],
  )
  let rep = check(snap, 8, 6)
  doAssert not mathApi.hasErrors(rep)
  doAssert rep.value.width == 8 and rep.value.height == 6
  doAssert rep.value.rgba.len == 48
  # Ensure Severity.error is unshadowed and matches expected enum.
  let sev: Severity = Severity.error
  doAssert sev == Severity.error
  echo "[PASS] compile-time ports.Draw assignment & empty-scene render"

# ---------------------------------------------------------------------------
# Test 2: Analytic box scene — central & corner rays, view depth vs ray length,
#         vertical/horizontal origin, all 6 outward face normals & shading
# ---------------------------------------------------------------------------
proc testAnalyticSceneAndOrientation() =
  # Part A: Large flat wall perpendicular to camera forward (-Z).
  # Every ray hitting the front face at z = +1.0 must have EXACTLY linear view depth = 4.0,
  # even at the corners where ray length is > 5.5 m!
  let cam = Camera(
    eye: mathApi.worldPoint(0.0'f32, 0.0'f32, 5.0'f32),
    target: mathApi.worldPoint(0.0'f32, 0.0'f32, 0.0'f32),
    up: mathApi.worldDirection(0.0'f32, 1.0'f32, 0.0'f32),
    vfovRad: float32(PI * 0.5), # tan(vfov/2) = 1.0
    nearM: 0.5'f32,
    farM: 20.0'f32,
  )
  let wallAlbedo: Vec3 = [0.8'f32, 0.4'f32, 0.2'f32]
  let wallSnap = Snapshot(
    tick: Tick(0),
    camera: cam,
    instances: @[
      makeBoxInstance("wall", [0.0'f32, 0.0'f32, 0.0'f32], [40.0'f32, 40.0'f32, 2.0'f32], wallAlbedo),
    ],
  )
  let w = 161'i32
  let h = 101'i32
  let rep = refApi.draw(wallSnap, w, h)
  doAssert not mathApi.hasErrors(rep)
  let img = rep.value
  verifyImageInvariants(wallSnap, img)

  let expectedFrontColor = expectedLambert(0.0, 0.0, 1.0, wallAlbedo)
  let testPixels = [
    (w div 2, h div 2), # exact center
    (0'i32, 0'i32),     # top-left corner
    (w - 1, 0'i32),     # top-right corner
    (0'i32, h - 1),     # bottom-left corner
    (w - 1, h - 1),     # bottom-right corner
  ]
  for (px, py) in testPixels:
    let idx = int(py) * int(w) + int(px)
    doAssert img.labels[idx] == 1'u32
    # Linear view depth MUST be 4.0 everywhere on plane z=1 from eye z=5.
    doAssert approxEq32(img.depthM[idx], 4.0'f32, 1e-5),
      &"Pixel ({px},{py}) depth={img.depthM[idx]} expected 4.0"
    doAssert approxEqVec4(img.rgba[idx], expectedFrontColor, 1e-5),
      &"Pixel ({px},{py}) color mismatch"

    # Cross-check with pixelRay: ray length t at corners is strictly > 4.0 while depthM == 4.0!
    let rayRep = refApi.pixelRay(cam, w, h, px, py)
    doAssert not mathApi.hasErrors(rayRep)
    let dir = mathApi.rawVec3(rayRep.value.direction)
    let tHit = (1.0'f64 - 5.0'f64) / float64(dir[2])
    let hitZ = 5.0'f64 + tHit * float64(dir[2])
    doAssert abs(hitZ - 1.0'f64) < 1e-5
    if px != w div 2 or py != h div 2:
      doAssert tHit > 5.5'f64, &"Expected corner ray length > 5.5 m, got {tHit}"
      doAssert abs(tHit - float64(img.depthM[idx])) > 1.5'f64,
        "Corner ray length must be distinct from linear view depth"

  # Part B: Vertical origin (row 0 = top = +Y, bottom row = -Y) & horizontal (+X right).
  let orientSnap = Snapshot(
    tick: Tick(0),
    camera: cam,
    instances: @[
      makeBoxInstance("bot",   [ 0.0'f32, -2.0'f32, 0.0'f32], [1.0'f32, 1.0'f32, 1.0'f32], [0.0'f32, 0.0'f32, 1.0'f32]), # label 1
      makeBoxInstance("left",  [-2.0'f32,  0.0'f32, 0.0'f32], [1.0'f32, 1.0'f32, 1.0'f32], [0.0'f32, 1.0'f32, 0.0'f32]), # label 2
      makeBoxInstance("right", [ 2.0'f32,  0.0'f32, 0.0'f32], [1.0'f32, 1.0'f32, 1.0'f32], [1.0'f32, 1.0'f32, 0.0'f32]), # label 3
      makeBoxInstance("top",   [ 0.0'f32,  2.0'f32, 0.0'f32], [1.0'f32, 1.0'f32, 1.0'f32], [1.0'f32, 0.0'f32, 0.0'f32]), # label 4
    ],
  )
  let oRep = refApi.draw(orientSnap, 101, 101)
  doAssert not mathApi.hasErrors(oRep)
  let oImg = oRep.value
  verifyImageInvariants(orientSnap, oImg)
  # Check centroids of each label
  var sumX, sumY: array[5, float64]
  var cnt: array[5, int]
  for j in 0 ..< 101:
    for i in 0 ..< 101:
      let lbl = int(oImg.labels[j * 101 + i])
      if lbl > 0:
        sumX[lbl] += float64(i)
        sumY[lbl] += float64(j)
        inc cnt[lbl]
  for lbl in 1..4:
    doAssert cnt[lbl] > 10, &"Label {lbl} not visible"
  let botY = sumY[1] / float64(cnt[1])
  let topY = sumY[4] / float64(cnt[4])
  let leftX = sumX[2] / float64(cnt[2])
  let rightX = sumX[3] / float64(cnt[3])
  doAssert topY < 50.0 and botY > 50.0, &"Vertical origin inverted: topY={topY}, botY={botY}"
  doAssert leftX < 50.0 and rightX > 50.0, &"Horizontal origin inverted: leftX={leftX}, rightX={rightX}"

  # Part C: All 6 outward face normals (+/-X, +/-Y, +/-Z) shaded accurately.
  let unitAlbedo: Vec3 = [1.0'f32, 0.5'f32, 0.25'f32]
  let unitBox = makeBoxInstance("cube", [0.0'f32, 0.0'f32, 0.0'f32], [2.0'f32, 2.0'f32, 2.0'f32], unitAlbedo)
  let faceCases = [
    (eye: [-5.0'f32, 0.0'f32, 0.0'f32], up: [0.0'f32, 1.0'f32, 0.0'f32], n: [-1.0'f64,  0.0'f64,  0.0'f64]), # -X (lit)
    (eye: [ 5.0'f32, 0.0'f32, 0.0'f32], up: [0.0'f32, 1.0'f32, 0.0'f32], n: [ 1.0'f64,  0.0'f64,  0.0'f64]), # +X (ambient 0.22)
    (eye: [ 0.0'f32,-5.0'f32, 0.0'f32], up: [0.0'f32, 0.0'f32, 1.0'f32], n: [ 0.0'f64, -1.0'f64,  0.0'f64]), # -Y (ambient 0.22)
    (eye: [ 0.0'f32, 5.0'f32, 0.0'f32], up: [0.0'f32, 0.0'f32,-1.0'f32], n: [ 0.0'f64,  1.0'f64,  0.0'f64]), # +Y (lit)
    (eye: [ 0.0'f32, 0.0'f32,-5.0'f32], up: [0.0'f32, 1.0'f32, 0.0'f32], n: [ 0.0'f64,  0.0'f64, -1.0'f64]), # -Z (ambient 0.22)
    (eye: [ 0.0'f32, 0.0'f32, 5.0'f32], up: [0.0'f32, 1.0'f32, 0.0'f32], n: [ 0.0'f64,  0.0'f64,  1.0'f64]), # +Z (lit)
  ]
  for fc in faceCases:
    let fCam = Camera(
      eye: mathApi.worldPoint(fc.eye[0], fc.eye[1], fc.eye[2]),
      target: mathApi.worldPoint(0.0'f32, 0.0'f32, 0.0'f32),
      up: mathApi.worldDirection(fc.up[0], fc.up[1], fc.up[2]),
      vfovRad: 0.8'f32,
      nearM: 0.1'f32,
      farM: 20.0'f32,
    )
    let fRep = refApi.draw(Snapshot(tick: Tick(0), camera: fCam, instances: @[unitBox]), 5, 5)
    doAssert not mathApi.hasErrors(fRep)
    let centerIdx = 2 * 5 + 2
    doAssert fRep.value.labels[centerIdx] == 1'u32
    doAssert approxEq32(fRep.value.depthM[centerIdx], 4.0'f32, 1e-5)
    let expColor = expectedLambert(fc.n[0], fc.n[1], fc.n[2], unitAlbedo)
    doAssert approxEqVec4(fRep.value.rgba[centerIdx], expColor, 1e-5),
      &"Face normal {fc.n} shading mismatch: got {fRep.value.rgba[centerIdx]} expected {expColor}"

  echo "[PASS] analytic box scene, corner view depth vs ray length, vertical origin, all 6 face normals"

# ---------------------------------------------------------------------------
# Test 3: Parallel slab rays (dir.x == 0, dir.y == 0, dir.z == 0, inside & outside)
#         and camera inside box
# ---------------------------------------------------------------------------
proc testParallelSlabsAndInsideBox() =
  let albedo: Vec3 = [0.5'f32, 0.5'f32, 0.5'f32]

  # Center pixel (1,1) of 3x3 has exact u = 0, v = 0 -> exact axis-aligned direction.
  # Case 1: dir = (0, 0, -1) -> dir.x == 0 and dir.y == 0.
  let camZ = Camera(
    eye: mathApi.worldPoint(0.0'f32, 0.0'f32, 5.0'f32),
    target: mathApi.worldPoint(0.0'f32, 0.0'f32, 0.0'f32),
    up: mathApi.worldDirection(0.0'f32, 1.0'f32, 0.0'f32),
    vfovRad: 0.5'f32, nearM: 0.1'f32, farM: 20.0'f32,
  )
  let rZ = refApi.pixelRay(camZ, 3, 3, 1, 1)
  doAssert mathApi.rawVec3(rZ.value.direction) == [0.0'f32, 0.0'f32, -1.0'f32]

  # Inside X and Y slabs -> hit
  let hitZ = refApi.draw(Snapshot(tick: Tick(0), camera: camZ,
    instances: @[makeBoxInstance("b", [0.0'f32, 0.0'f32, 0.0'f32], [2.0'f32, 2.0'f32, 2.0'f32], albedo)]), 3, 3)
  doAssert hitZ.value.labels[4] == 1'u32 and approxEq32(hitZ.value.depthM[4], 4.0'f32)

  # Outside X slab -> miss
  let missX = refApi.draw(Snapshot(tick: Tick(0), camera: camZ,
    instances: @[makeBoxInstance("b", [3.0'f32, 0.0'f32, 0.0'f32], [2.0'f32, 2.0'f32, 2.0'f32], albedo)]), 3, 3)
  doAssert missX.value.labels[4] == 0'u32 and missX.value.depthM[4] == 0.0'f32

  # Outside Y slab -> miss
  let missY = refApi.draw(Snapshot(tick: Tick(0), camera: camZ,
    instances: @[makeBoxInstance("b", [0.0'f32, 3.0'f32, 0.0'f32], [2.0'f32, 2.0'f32, 2.0'f32], albedo)]), 3, 3)
  doAssert missY.value.labels[4] == 0'u32 and missY.value.depthM[4] == 0.0'f32

  # Exactly on X slab boundary (eye.x == minX == 0.0) -> hit
  let onBoundaryX = refApi.draw(Snapshot(tick: Tick(0), camera: camZ,
    instances: @[makeBoxInstance("b", [1.0'f32, 0.0'f32, 0.0'f32], [2.0'f32, 2.0'f32, 2.0'f32], albedo)]), 3, 3)
  doAssert onBoundaryX.value.labels[4] == 1'u32 and approxEq32(onBoundaryX.value.depthM[4], 4.0'f32)

  # Case 2: dir = (-1, 0, 0) -> dir.y == 0 and dir.z == 0.
  let camX = Camera(
    eye: mathApi.worldPoint(5.0'f32, 0.0'f32, 0.0'f32),
    target: mathApi.worldPoint(0.0'f32, 0.0'f32, 0.0'f32),
    up: mathApi.worldDirection(0.0'f32, 1.0'f32, 0.0'f32),
    vfovRad: 0.5'f32, nearM: 0.1'f32, farM: 20.0'f32,
  )
  let hitX = refApi.draw(Snapshot(tick: Tick(0), camera: camX,
    instances: @[makeBoxInstance("b", [0.0'f32, 0.0'f32, 0.0'f32], [2.0'f32, 2.0'f32, 2.0'f32], albedo)]), 3, 3)
  doAssert hitX.value.labels[4] == 1'u32 and approxEq32(hitX.value.depthM[4], 4.0'f32)
  let missZ = refApi.draw(Snapshot(tick: Tick(0), camera: camX,
    instances: @[makeBoxInstance("b", [0.0'f32, 0.0'f32, 4.0'f32], [2.0'f32, 2.0'f32, 2.0'f32], albedo)]), 3, 3)
  doAssert missZ.value.labels[4] == 0'u32

  # Case 3: dir = (0, -1, 0) -> dir.x == 0 and dir.z == 0.
  let camY = Camera(
    eye: mathApi.worldPoint(0.0'f32, 5.0'f32, 0.0'f32),
    target: mathApi.worldPoint(0.0'f32, 0.0'f32, 0.0'f32),
    up: mathApi.worldDirection(0.0'f32, 0.0'f32, -1.0'f32),
    vfovRad: 0.5'f32, nearM: 0.1'f32, farM: 20.0'f32,
  )
  let hitY = refApi.draw(Snapshot(tick: Tick(0), camera: camY,
    instances: @[makeBoxInstance("b", [0.0'f32, 0.0'f32, 0.0'f32], [2.0'f32, 2.0'f32, 2.0'f32], albedo)]), 3, 3)
  doAssert hitY.value.labels[4] == 1'u32 and approxEq32(hitY.value.depthM[4], 4.0'f32)
  let missYOut = refApi.draw(Snapshot(tick: Tick(0), camera: camY,
    instances: @[makeBoxInstance("b", [4.0'f32, 0.0'f32, 0.0'f32], [2.0'f32, 2.0'f32, 2.0'f32], albedo)]), 3, 3)
  doAssert missYOut.value.labels[4] == 0'u32

  # Case 4: Camera strictly inside a box -> deterministically hits exit face (-Z) with outward normal.
  let camInside = Camera(
    eye: mathApi.worldPoint(0.0'f32, 0.0'f32, 0.0'f32),
    target: mathApi.worldPoint(0.0'f32, 0.0'f32, -1.0'f32),
    up: mathApi.worldDirection(0.0'f32, 1.0'f32, 0.0'f32),
    vfovRad: 0.5'f32, nearM: 0.1'f32, farM: 20.0'f32,
  )
  let insideRep = refApi.draw(Snapshot(tick: Tick(0), camera: camInside,
    instances: @[makeBoxInstance("enclosure", [0.0'f32, 0.0'f32, 0.0'f32], [10.0'f32, 10.0'f32, 10.0'f32], albedo)]), 3, 3)
  doAssert not mathApi.hasErrors(insideRep)
  doAssert insideRep.value.labels[4] == 1'u32
  doAssert approxEq32(insideRep.value.depthM[4], 5.0'f32, 1e-5)
  doAssert approxEqVec4(insideRep.value.rgba[4], expectedLambert(0.0, 0.0, -1.0, albedo), 1e-5)

  echo "[PASS] parallel slab tests (dir.x/y/z == 0, inside/outside/boundary) & inside-box exit"

# ---------------------------------------------------------------------------
# Test 4: Overlapping / exact coplanar tie-break (ascending instance index wins)
# ---------------------------------------------------------------------------
proc testCoplanarTieBreak() =
  let cam = Camera(
    eye: mathApi.worldPoint(0.0'f32, 0.0'f32, 5.0'f32),
    target: mathApi.worldPoint(0.0'f32, 0.0'f32, 0.0'f32),
    up: mathApi.worldDirection(0.0'f32, 1.0'f32, 0.0'f32),
    vfovRad: 0.9'f32, nearM: 0.1'f32, farM: 20.0'f32,
  )
  let red: Vec3 = [1.0'f32, 0.1'f32, 0.1'f32]
  let blue: Vec3 = [0.1'f32, 0.2'f32, 1.0'f32]
  # Both boxes have front face at EXACTLY z = +1.0; boxB is wider so its wings remain visible.
  let boxA = makeBoxInstance("alpha", [0.0'f32, 0.0'f32, 0.0'f32], [1.0'f32, 1.0'f32, 2.0'f32], red)
  let boxB = makeBoxInstance("beta",  [0.0'f32, 0.0'f32, 0.5'f32], [3.0'f32, 1.0'f32, 1.0'f32], blue)

  let rep1 = refApi.draw(Snapshot(tick: Tick(0), camera: cam, instances: @[boxA, boxB]), 61, 31)
  doAssert not mathApi.hasErrors(rep1)
  let img1 = rep1.value
  let centerIdx = 15 * 61 + 30
  doAssert img1.labels[centerIdx] == 1'u32, "Ascending index 0 (alpha) must win coplanar tie"
  doAssert approxEqVec4(img1.rgba[centerIdx], expectedLambert(0.0, 0.0, 1.0, red), 1e-5)
  # Check that beta is visible outside the overlap (e.g., to the right of alpha)
  var sawBeta = false
  for i in 0 ..< 61:
    if img1.labels[15 * 61 + i] == 2'u32:
      sawBeta = true
  doAssert sawBeta, "Non-overlapping wing of beta should have label 2"

  # Reverse order: beta at index 0, alpha at index 1 -> beta must now win the exact tie.
  let rep2 = refApi.draw(Snapshot(tick: Tick(0), camera: cam, instances: @[boxB, boxA]), 61, 31)
  doAssert not mathApi.hasErrors(rep2)
  let img2 = rep2.value
  doAssert img2.labels[centerIdx] == 1'u32, "Ascending index 0 (beta) must win coplanar tie"
  doAssert approxEqVec4(img2.rgba[centerIdx], expectedLambert(0.0, 0.0, 1.0, blue), 1e-5)

  echo "[PASS] overlapping coplanar tie-break (stable ascending instance index)"

# ---------------------------------------------------------------------------
# Test 5: Near/far clipping (closer than nearM, beyond farM, straddling, behind)
# ---------------------------------------------------------------------------
proc testNearFarClipping() =
  let cam = Camera(
    eye: mathApi.worldPoint(0.0'f32, 0.0'f32, 10.0'f32),
    target: mathApi.worldPoint(0.0'f32, 0.0'f32, 0.0'f32),
    up: mathApi.worldDirection(0.0'f32, 1.0'f32, 0.0'f32),
    vfovRad: 0.6'f32, nearM: 2.0'f32, farM: 8.0'f32,
  )
  let alb: Vec3 = [0.6'f32, 0.6'f32, 0.6'f32]

  # Closer than nearM: depth [0.5, 1.5] < 2.0 -> clipped
  let tooNear = refApi.draw(Snapshot(tick: Tick(0), camera: cam,
    instances: @[makeBoxInstance("near_box", [0.0'f32, 0.0'f32, 9.0'f32], [2.0'f32, 2.0'f32, 1.0'f32], alb)]), 5, 5)
  doAssert tooNear.value.labels[12] == 0'u32 and tooNear.value.depthM[12] == 0.0'f32

  # Beyond farM: depth [9.5, 10.5] > 8.0 -> clipped
  let tooFar = refApi.draw(Snapshot(tick: Tick(0), camera: cam,
    instances: @[makeBoxInstance("far_box", [0.0'f32, 0.0'f32, 0.0'f32], [2.0'f32, 2.0'f32, 1.0'f32], alb)]), 5, 5)
  doAssert tooFar.value.labels[12] == 0'u32 and tooFar.value.depthM[12] == 0.0'f32

  # Behind camera: z = 15 > eye.z = 10 -> clipped
  let behind = refApi.draw(Snapshot(tick: Tick(0), camera: cam,
    instances: @[makeBoxInstance("behind_box", [0.0'f32, 0.0'f32, 15.0'f32], [2.0'f32, 2.0'f32, 2.0'f32], alb)]), 5, 5)
  doAssert behind.value.labels[12] == 0'u32

  # Straddling nearM: entry at depth 1.0 (< 2.0), exit at depth 3.0 (in [2.0, 8.0]) -> hits exit at depth 3.0
  let straddleNear = refApi.draw(Snapshot(tick: Tick(0), camera: cam,
    instances: @[makeBoxInstance("straddle_near", [0.0'f32, 0.0'f32, 8.0'f32], [4.0'f32, 4.0'f32, 2.0'f32], alb)]), 5, 5)
  doAssert straddleNear.value.labels[12] == 1'u32 and approxEq32(straddleNear.value.depthM[12], 3.0'f32, 1e-5)

  # Straddling farM: entry at depth 7.0 (in [2.0, 8.0]), exit at depth 9.0 (> 8.0) -> hits entry at depth 7.0
  let straddleFar = refApi.draw(Snapshot(tick: Tick(0), camera: cam,
    instances: @[makeBoxInstance("straddle_far", [0.0'f32, 0.0'f32, 2.0'f32], [4.0'f32, 4.0'f32, 2.0'f32], alb)]), 5, 5)
  doAssert straddleFar.value.labels[12] == 1'u32 and approxEq32(straddleFar.value.depthM[12], 7.0'f32, 1e-5)

  echo "[PASS] near/far clipping tests"

# ---------------------------------------------------------------------------
# Test 6: General invertible affine transforms (rotation, nonuniform scale, reflection)
# ---------------------------------------------------------------------------
proc testGeneralAffineTransforms() =
  let cam = Camera(
    eye: mathApi.worldPoint(0.0'f32, 0.0'f32, 5.0'f32),
    target: mathApi.worldPoint(0.0'f32, 0.0'f32, 0.0'f32),
    up: mathApi.worldDirection(0.0'f32, 1.0'f32, 0.0'f32),
    vfovRad: 0.8'f32, nearM: 0.1'f32, farM: 20.0'f32,
  )
  let alb: Vec3 = [0.8'f32, 0.6'f32, 0.4'f32]

  # Rotate a 2x2x2 cube by 45 degrees around Y.
  # Front vertical edge is at z = +sqrt(2); center pixel hits at depth = 5 - sqrt(2).
  let rot45 = mathApi.rotationY[Local, World](mathApi.radians(float32(PI / 4.0)))
  let rotInst = Instance(
    id: Id("rot_cube"),
    toWorld: rot45,
    extent: [2.0'f32, 2.0'f32, 2.0'f32],
    albedo: alb,
  )
  let rRep = refApi.draw(Snapshot(tick: Tick(0), camera: cam, instances: @[rotInst]), 41, 41)
  doAssert not mathApi.hasErrors(rRep)
  let rImg = rRep.value
  verifyImageInvariants(Snapshot(tick: Tick(0), camera: cam, instances: @[rotInst]), rImg)
  let midRow = 20 * 41
  doAssert rImg.labels[midRow + 20] == 1'u32
  doAssert approxEq32(rImg.depthM[midRow + 20], float32(5.0 - sqrt(2.0)), 1e-4)
  # Pixel slightly to the right (i = 23) hits local +Z face rotated to (+sin45, 0, +cos45).
  let s45 = sqrt(0.5'f64)
  doAssert rImg.labels[midRow + 23] == 1'u32
  doAssert approxEqVec4(rImg.rgba[midRow + 23], expectedLambert(s45, 0.0, s45, alb), 1e-4)
  # Pixel slightly to the left (i = 17) hits local -X face rotated to (-cos45, 0, +sin45).
  doAssert rImg.labels[midRow + 17] == 1'u32
  doAssert approxEqVec4(rImg.rgba[midRow + 17], expectedLambert(-s45, 0.0, s45, alb), 1e-4)

  # Reflection transform scaling(-1, 1, 1): outward normal at front +Z is still (0, 0, +1).
  let reflInst = Instance(
    id: Id("refl_cube"),
    toWorld: mathApi.scaling[Local, World](-1.0'f32, 1.0'f32, 1.0'f32),
    extent: [2.0'f32, 2.0'f32, 2.0'f32],
    albedo: alb,
  )
  let rfRep = refApi.draw(Snapshot(tick: Tick(0), camera: cam, instances: @[reflInst]), 5, 5)
  doAssert not mathApi.hasErrors(rfRep)
  doAssert rfRep.value.labels[12] == 1'u32
  doAssert approxEq32(rfRep.value.depthM[12], 4.0'f32, 1e-5)
  doAssert approxEqVec4(rfRep.value.rgba[12], expectedLambert(0.0, 0.0, 1.0, alb), 1e-5)

  echo "[PASS] general invertible affine transforms (rotation, reflection, normal transform)"

# ---------------------------------------------------------------------------
# Test 7: Transfer scene ID/depth consistency, coverage/margin, & off-camera cargo
# ---------------------------------------------------------------------------
proc testTransferSceneAndOffCamera() =
  let w = 640'i32
  let h = 360'i32
  let snap = makeTransferSnapshot(Tick(0), [-1.0'f32, 1.7'f32, 0.0'f32], [-1.0'f32, 0.3'f32, 0.0'f32])
  let rep = refApi.draw(snap, w, h)
  doAssert not mathApi.hasErrors(rep)
  let img = rep.value
  verifyImageInvariants(snap, img)

  # Verify drawInto matches draw bitwise!
  var img2: Image
  var scratch: refApi.RenderScratch
  let issues = refApi.drawInto(snap, w, h, img2, scratch)
  doAssert issues.len == 0
  doAssert img2.width == img.width and img2.height == img.height
  doAssert img2.rgba == img.rgba
  doAssert img2.depthM == img.depthM
  doAssert img2.labels == img.labels

  # Check coverage >= 0.05% and 2-pixel border margin for cargo (label 1) and head (label 3) (SPEC §9.1).
  var counts: array[4, int]
  var minX = [w, w, w, w]
  var maxX = [-1'i32, -1'i32, -1'i32, -1'i32]
  var minY = [h, h, h, h]
  var maxY = [-1'i32, -1'i32, -1'i32, -1'i32]
  for j in 0'i32 ..< h:
    for i in 0'i32 ..< w:
      let lbl = int(img.labels[int(j) * int(w) + int(i)])
      inc counts[lbl]
      if i < minX[lbl]: minX[lbl] = i
      if i > maxX[lbl]: maxX[lbl] = i
      if j < minY[lbl]: minY[lbl] = j
      if j > maxY[lbl]: maxY[lbl] = j

  let totalPx = float64(w) * float64(h)
  for lbl in [1, 3]:
    let cov = float64(counts[lbl]) / totalPx
    doAssert cov >= 0.0005, &"Label {lbl} coverage {cov} < 0.0005"
    doAssert minX[lbl] >= 2 and maxX[lbl] <= w - 3, &"Label {lbl} X margin violated"
    doAssert minY[lbl] >= 2 and maxY[lbl] <= h - 3, &"Label {lbl} Y margin violated"

  # Off-camera box test: move cargo far off-camera -> cargo coverage must be 0.
  let offSnap = makeTransferSnapshot(Tick(0), [-1.0'f32, 1.7'f32, 0.0'f32], [50.0'f32, 0.3'f32, 0.0'f32])
  let offRep = refApi.draw(offSnap, w, h)
  doAssert not mathApi.hasErrors(offRep)
  verifyImageInvariants(offSnap, offRep.value)
  var offCargoCount = 0
  var offHeadCount = 0
  for lbl in offRep.value.labels:
    if lbl == 1'u32: inc offCargoCount
    elif lbl == 3'u32: inc offHeadCount
  doAssert offCargoCount == 0, &"Off-camera cargo should have 0 pixels, got {offCargoCount}"
  doAssert offHeadCount > 100, "Head should still be visible when cargo is off-camera"

  echo &"[PASS] transfer scene (cargo={counts[1]}px, floor={counts[2]}px, head={counts[3]}px), drawInto equivalence & off-camera cargo"

# ---------------------------------------------------------------------------
# Test 8: Negative validation tests (CAP001, MATH001, untouched target on error)
# ---------------------------------------------------------------------------
proc testNegativeValidation() =
  let validSnap = makeTransferSnapshot(Tick(0), [-1.0'f32, 1.7'f32, 0.0'f32], [-1.0'f32, 0.3'f32, 0.0'f32])

  # Invalid dimensions & pixel cap (> 16,777,216) -> CAP001
  for (w, h) in [(0'i32, 10'i32), (-4'i32, 10'i32), (10'i32, 0'i32), (10'i32, -1'i32),
                 (4097'i32, 4096'i32), (100_000'i32, 100_000'i32)]:
    let r = refApi.draw(validSnap, w, h)
    doAssert mathApi.hasErrors(r)
    doAssert r.issues[0].code == "CAP001", &"Expected CAP001 for {w}x{h}, got {r.issues[0].code}"
    doAssert r.issues[0].stage == "render"
    doAssert r.issues[0].severity == Severity.error

  # Byte budget exceeded -> CAP001
  var tightOpts = refApi.defaultRenderOptions()
  tightOpts.maxBytes = 1024'i64 # 16x16 requires 256 * 24 = 6144 bytes
  let budgetRep = refApi.drawWithOptions(validSnap, 16, 16, tightOpts)
  doAssert mathApi.hasErrors(budgetRep)
  doAssert budgetRep.issues[0].code == "CAP001"

  # Instance cap exceeded -> CAP001
  var instOpts = refApi.defaultRenderOptions()
  instOpts.maxInstances = 2'i32
  let instCapRep = refApi.drawWithOptions(validSnap, 16, 16, instOpts)
  doAssert mathApi.hasErrors(instCapRep)
  doAssert instCapRep.issues[0].code == "CAP001"

  # Invalid camera -> MATH001
  var badCams: seq[Camera] = @[]
  var c1 = transferCamera(); c1.target = c1.eye; badCams.add c1 # coincident
  var c2 = transferCamera(); c2.up = mathApi.worldDirection(-4.0'f32, -2.3'f32, -7.0'f32); badCams.add c2 # parallel up
  var c3 = transferCamera(); c3.eye = mathApi.worldPoint(NaN.float32, 1.0'f32, 2.0'f32); badCams.add c3 # NaN eye
  var c4 = transferCamera(); c4.vfovRad = 0.0'f32; badCams.add c4 # vfov <= 0
  var c5 = transferCamera(); c5.vfovRad = float32(PI); badCams.add c5 # vfov >= PI
  var c6 = transferCamera(); c6.nearM = 10.0'f32; c6.farM = 5.0'f32; badCams.add c6 # near >= far
  var c7 = transferCamera(); c7.nearM = -0.1'f32; badCams.add c7 # near <= 0
  for bc in badCams:
    let r = refApi.draw(Snapshot(tick: Tick(1600), camera: bc, instances: @[]), 16, 16)
    doAssert mathApi.hasErrors(r)
    doAssert r.issues[0].code == "MATH001"
    doAssert r.issues[0].stage == "render"
    doAssert int64(r.issues[0].tick) == 1600'i64

  # Invalid instance geometry/albedo/transform -> MATH001 with subject == inst.id
  var badInsts: seq[Instance] = @[
    makeBoxInstance("zero_ext", [0.0'f32, 0.0'f32, 0.0'f32], [0.0'f32, 1.0'f32, 1.0'f32], [0.5'f32, 0.5'f32, 0.5'f32]),
    makeBoxInstance("neg_ext",  [0.0'f32, 0.0'f32, 0.0'f32], [1.0'f32, -0.5'f32, 1.0'f32], [0.5'f32, 0.5'f32, 0.5'f32]),
    makeBoxInstance("nan_ext",  [0.0'f32, 0.0'f32, 0.0'f32], [NaN.float32, 1.0'f32, 1.0'f32], [0.5'f32, 0.5'f32, 0.5'f32]),
    makeBoxInstance("nan_alb",  [0.0'f32, 0.0'f32, 0.0'f32], [1.0'f32, 1.0'f32, 1.0'f32], [Inf.float32, 0.5'f32, 0.5'f32]),
    Instance(id: Id("singular"), toWorld: mathApi.scaling[Local, World](0.0'f32, 1.0'f32, 1.0'f32),
             extent: [1.0'f32, 1.0'f32, 1.0'f32], albedo: [0.5'f32, 0.5'f32, 0.5'f32]),
    Instance(id: Id("non_affine"),
             toWorld: mathApi.fromColumns[Local, World](
               [1.0'f32, 0.0'f32, 0.0'f32, 0.5'f32],
               [0.0'f32, 1.0'f32, 0.0'f32, 0.0'f32],
               [0.0'f32, 0.0'f32, 1.0'f32, 0.0'f32],
               [0.0'f32, 0.0'f32, 0.0'f32, 1.0'f32],
             ),
             extent: [1.0'f32, 1.0'f32, 1.0'f32], albedo: [0.5'f32, 0.5'f32, 0.5'f32]),
  ]
  for bi in badInsts:
    let r = refApi.draw(Snapshot(tick: Tick(0), camera: transferCamera(), instances: @[bi]), 8, 8)
    doAssert mathApi.hasErrors(r)
    doAssert r.issues[0].code == "MATH001", &"Expected MATH001 for {string(bi.id)}, got {r.issues[0].code}"
    doAssert string(r.issues[0].subject) == string(bi.id)

  # Verify drawInto does NOT mutate target on validation failure.
  var existingImg = Image(width: 2, height: 2, rgba: newSeq[Vec4](4), depthM: newSeq[float32](4), labels: @[9'u32, 9'u32, 9'u32, 9'u32])
  var scratch: refApi.RenderScratch
  let failIssues = refApi.drawInto(validSnap, 0, 10, existingImg, scratch)
  doAssert failIssues.len > 0 and failIssues[0].code == "CAP001"
  doAssert existingImg.width == 2 and existingImg.labels == @[9'u32, 9'u32, 9'u32, 9'u32]

  echo "[PASS] negative validation tests (CAP001 dimensions/pixel-cap/byte-budget, MATH001 camera/geometry/transform)"

# ---------------------------------------------------------------------------
# Test 9: 240-frame throughput benchmark at 640x360 with 3 transfer boxes (SPEC §15)
# ---------------------------------------------------------------------------
proc smoothstep(u: float64): float64 =
  let c = clamp(u, 0.0'f64, 1.0'f64)
  c * c * (3.0'f64 - 2.0'f64 * c)

proc build240TransferFrames(): seq[Snapshot] =
  result = newSeq[Snapshot](240)
  for f in 0 ..< 240:
    var headPos: Vec3
    if f <= 36:
      let s = smoothstep(float64(f) / 36.0'f64)
      headPos = [-1.0'f32, float32(1.7 - 1.0 * s), 0.0'f32]
    elif f <= 44:
      headPos = [-1.0'f32, 0.7'f32, 0.0'f32]
    elif f <= 74:
      let s = smoothstep(float64(f - 44) / 30.0'f64)
      headPos = [-1.0'f32, float32(0.7 + 1.0 * s), 0.0'f32]
    elif f <= 84:
      headPos = [-1.0'f32, 1.7'f32, 0.0'f32]
    elif f <= 144:
      let s = smoothstep(float64(f - 84) / 60.0'f64)
      headPos = [float32(-1.0 + 2.0 * s), 1.7'f32, 0.0'f32]
    elif f <= 154:
      headPos = [1.0'f32, 1.7'f32, 0.0'f32]
    elif f <= 184:
      let s = smoothstep(float64(f - 154) / 30.0'f64)
      headPos = [1.0'f32, float32(1.7 - 1.0 * s), 0.0'f32]
    elif f <= 196:
      headPos = [1.0'f32, 0.7'f32, 0.0'f32]
    elif f <= 226:
      let s = smoothstep(float64(f - 196) / 30.0'f64)
      headPos = [1.0'f32, float32(0.7 + 1.0 * s), 0.0'f32]
    else:
      headPos = [1.0'f32, 1.7'f32, 0.0'f32]

    let cargoPos: Vec3 =
      if f < 42: [-1.0'f32, 0.3'f32, 0.0'f32]
      elif f < 190: [headPos[0], headPos[1] - 0.4'f32, headPos[2]]
      else: [1.0'f32, 0.3'f32, 0.0'f32]

    result[f] = makeTransferSnapshot(Tick(int64(f) * 1600'i64), headPos, cargoPos)

proc reportTimingStats(label: string, timesMs: seq[float64]): tuple[first, median, p95, maxMs, total: float64] =
  var sorted = timesMs
  sorted.sort()
  let n = sorted.len
  let med = (sorted[n div 2 - 1] + sorted[n div 2]) * 0.5'f64
  let p95Idx = min(n - 1, int(ceil(0.95 * float64(n))) - 1)
  var sum = 0.0'f64
  for t in timesMs: sum += t
  result = (timesMs[0], med, sorted[p95Idx], sorted[n - 1], sum)
  echo &"[BENCH] {label} (240 frames @ 640x360, 3 boxes): " &
       &"first={result.first:.3f} ms, median={result.median:.3f} ms, " &
       &"p95={result.p95:.3f} ms, max={result.maxMs:.3f} ms, total={result.total:.1f} ms"

proc testThroughput240Frames() =
  let frames = build240TransferFrames()
  const W = 640'i32
  const H = 360'i32

  # Benchmark 1: ports.Draw (allocating fresh Image each frame)
  var drawTimes = newSeq[float64](frames.len)
  var checksum = 0'u64
  for f in 0 ..< frames.len:
    let t0 = getMonoTime()
    let rep = refApi.draw(frames[f], W, H)
    let t1 = getMonoTime()
    doAssert not mathApi.hasErrors(rep)
    drawTimes[f] = float64(inNanoseconds(t1 - t0)) / 1_000_000.0'f64
    checksum += uint64(rep.value.labels[180 * 640 + 320])

  # Benchmark 2: drawInto (reusing Image + RenderScratch across 240 frames)
  var img: Image
  var scratch: refApi.RenderScratch
  var reuseTimes = newSeq[float64](frames.len)
  var checksum2 = 0'u64
  for f in 0 ..< frames.len:
    let t0 = getMonoTime()
    let issues = refApi.drawInto(frames[f], W, H, img, scratch)
    let t1 = getMonoTime()
    doAssert issues.len == 0
    reuseTimes[f] = float64(inNanoseconds(t1 - t0)) / 1_000_000.0'f64
    checksum2 += uint64(img.labels[180 * 640 + 320])

  doAssert checksum == checksum2

  let statsDraw = reportTimingStats("draw (ports.Draw)", drawTimes)
  let statsReuse = reportTimingStats("drawInto (reusable scratch)", reuseTimes)

  when defined(release):
    doAssert statsDraw.median <= 50.0, &"ports.Draw median {statsDraw.median:.3f} ms exceeded 50 ms budget!"
    doAssert statsReuse.median <= 50.0, &"drawInto median {statsReuse.median:.3f} ms exceeded 50 ms budget!"
    echo "[PASS] release throughput meets SPEC §15 budget (median <= 50 ms/frame)"
  else:
    doAssert statsDraw.median > 0.0 and statsReuse.median > 0.0
    echo "[PASS] debug 240-frame throughput run completed (SPEC §15 50 ms target checked in -d:release)"

when isMainModule:
  testPortAssignment()
  testAnalyticSceneAndOrientation()
  testParallelSlabsAndInsideBox()
  testCoplanarTieBreak()
  testNearFarClipping()
  testGeneralAffineTransforms()
  testTransferSceneAndOffCamera()
  testNegativeValidation()
  testThroughput240Frames()
  echo "ALL REFERENCE RENDERER TESTS PASSED."
