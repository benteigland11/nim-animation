## Wave B2 Verification Suite:
## 1. Enclosed Interior Anti-Saturation Proof (4m x 4m x 4m closed room / freight elevator cab)
## 2. Concave Crevice vs Convex Ridge (L-bracket inner 90-deg corner, curved cylinder & ckFairing rim)
## 3. Geometry-agnostic `varyingChippedPaint` & `varyingPatina` (CPU + GPU dualSurface lowering & shading)
## 4. 50k-triangle raytraced AO timing benchmark (< 200 ms target)
import std/[math, monotimes, strutils, times]
import ../../src/sculpt
import ../../src/sculpt/[entropy, industrial, mech_kit, surface]

# ---------------------------------------------------------------------------
# Test 1: Enclosed Interior Anti-Saturation Proof (4m x 4m x 4m closed room)
# ---------------------------------------------------------------------------
block:
  # 1a. Closed 4m x 4m x 4m room built from 6 structural slabs + centered 0.5m cube on floor
  var art: Sculpture
  let wallMat = enamel(vec3(0.45, 0.45, 0.47), metal = 0.1, roughness = 0.7)
  let cubeMat = enamel(vec3(0.24, 0.42, 0.62), metal = 0.2, roughness = 0.35)
  let floorSlab = blockMesh(vec3(4.2, 0.2, 4.2))
  let wallX = blockMesh(vec3(0.2, 4.0, 4.2))
  let wallZ = blockMesh(vec3(4.2, 4.0, 0.2))
  let cube = blockMesh(vec3(0.5, 0.5, 0.5))

  assembly art, root():
    part "floor", floorSlab, wallMat, moveBy(0, -0.1, 0)
    part "ceiling", floorSlab, wallMat, moveBy(0, 4.1, 0)
    part "wall_l", wallX, wallMat, moveBy(-2.1, 2.0, 0)
    part "wall_r", wallX, wallMat, moveBy(2.1, 2.0, 0)
    part "wall_b", wallZ, wallMat, moveBy(0, 2.0, -2.1)
    part "wall_f", wallZ, wallMat, moveBy(0, 2.0, 2.1)
    part "crate", cube, cubeMat, moveBy(0, 0.25, 0)

  art.bakeSceneEntropy(useRaytracedAo = true)

  let crateMesh = art.pieces[^1].mesh
  doAssert crateMesh.varying.len == crateMesh.vertices.len
  var topSum, botSum = 0.0'f32
  var topCnt, botCnt = 0
  for i, n in crateMesh.normals:
    if n.y > 0.9'f32:
      topSum += crateMesh.varying[i][2]
      inc topCnt
    elif n.y < -0.9'f32:
      botSum += crateMesh.varying[i][2]
      inc botCnt
  doAssert topCnt > 0 and botCnt > 0
  let topContactAo = topSum / float32(topCnt)
  let botContactAo = botSum / float32(botCnt)
  echo "  [Test 1a 6-slab room] topContactAo=", round(topContactAo, 3),
       " botContactAo=", round(botContactAo, 3)
  doAssert topContactAo < 0.35'f32, "Top face inside 4m room saturated: " & $topContactAo
  doAssert botContactAo > 0.60'f32, "Bottom face resting on floor too low: " & $botContactAo

  # 1b. Single-mesh enclosed 4m x 4m x 4m room (exact case where AABB box hack returned 1.0!)
  var artBox: Sculpture
  let roomShell = blockMesh(vec3(4.0, 4.0, 4.0))
  assembly artBox, root():
    part "cab_shell", roomShell, wallMat, moveBy(0, 2.0, 0)
    part "crate", cube, cubeMat, moveBy(0, 0.25, 0)

  artBox.bakeSceneEntropy(useRaytracedAo = true)
  let crateBox = artBox.pieces[^1].mesh
  var topBoxSum, botBoxSum = 0.0'f32
  var topBoxCnt, botBoxCnt = 0
  for i, n in crateBox.normals:
    if n.y > 0.9'f32:
      topBoxSum += crateBox.varying[i][2]
      inc topBoxCnt
    elif n.y < -0.9'f32:
      botBoxSum += crateBox.varying[i][2]
      inc botBoxCnt
  let topBoxAo = topBoxSum / float32(topBoxCnt)
  let botBoxAo = botBoxSum / float32(botBoxCnt)
  echo "  [Test 1b single-mesh cab] topContactAo=", round(topBoxAo, 3),
       " botContactAo=", round(botBoxAo, 3)
  doAssert topBoxAo < 0.35'f32, "Top face inside single-mesh 4m room saturated: " & $topBoxAo
  doAssert botBoxAo > 0.60'f32, "Bottom face resting on single-mesh floor too low: " & $botBoxAo
  echo "PASS Test 1: Enclosed 4m x 4m x 4m interior anti-saturation proof"

# ---------------------------------------------------------------------------
# Test 2: Concave Crevice vs Convex Ridge (L-bracket + cylinder + ckFairing)
# ---------------------------------------------------------------------------
block:
  var art: Sculpture
  let mat = enamel(vec3(0.45, 0.42, 0.38), metal = 0.3, roughness = 0.4)

  # L-bracket: horizontal foot (x in [0.1, 0.7], y in [0, 0.1]) abutting vertical wall (x in [0, 0.1], y in [0, 0.7])
  # Inner 90-degree concave corner runs along x = 0.1, y = 0.1.
  let foot = blockMesh(vec3(0.6, 0.1, 0.6))
  let upright = blockMesh(vec3(0.1, 0.7, 0.6))
  let fairing = caseworkMesh(ckFairing)
  let cyl = revolve(@[
    (0.0'f32, -0.25'f32),
    (0.15'f32, -0.25'f32),
    (0.15'f32,  0.25'f32),
    (0.0'f32,  0.25'f32),
  ], sides = 32)
  # Single unified L-sheet (zero inter-piece flush contact -> tests pure self-raytraced cavityAo + concavity!)
  # u in [0, 0.5]: vertical wall x = 0, y from 0.5 down to 0; u in [0.5, 1.0]: horizontal floor y = 0, x from 0 to 0.5
  let singleL = patch(16, 8, proc(u, v: float32): Point[Local] =
    let z = (0.5'f32 - v) * 0.6'f32
    if u <= 0.5'f32:
      localPoint(0.0'f32, (0.5'f32 - u) * 1.0'f32, z)
    else:
      localPoint((u - 0.5'f32) * 1.0'f32, 0.0'f32, z))

  # Test standalone `bakeMeshCurvature` on curved `ckFairing` and flat plane
  var fairingCopy = caseworkMesh(ckFairing)
  fairingCopy.bakeMeshCurvature(smoothPasses = 2)
  doAssert fairingCopy.varying.len == fairingCopy.vertices.len
  var maxStandaloneRimConv = 0.0'f32
  var minFlatCapConv = 1.0'f32
  var flatCapCnt = 0
  for i, v in fairingCopy.vertices:
    let c = fairingCopy.varying[i][0]
    if abs(v.z) > 0.30'f32 and abs(v.z) < 0.49'f32:
      if c > maxStandaloneRimConv: maxStandaloneRimConv = c
    if abs(v.z) > 0.499'f32 and abs(v.x) < 0.05'f32:
      if c < minFlatCapConv: minFlatCapConv = c
      inc flatCapCnt
  doAssert flatCapCnt > 0
  var flatPlate = patch(8, 8, proc(u, v: float32): Point[Local] =
    localPoint((u - 0.5'f32), 0.0'f32, (v - 0.5'f32)))
  flatPlate.bakeMeshCurvature(smoothPasses = 2)
  var maxFlatPlaneConv = 0.0'f32
  for v in flatPlate.varying:
    if v[0] > maxFlatPlaneConv: maxFlatPlaneConv = v[0]
  echo "  [Test 2a standalone bakeMeshCurvature ckFairing] rimConv=",
       round(maxStandaloneRimConv, 3), " flatCapConv=", round(minFlatCapConv, 3),
       " flatPlaneConv=", round(maxFlatPlaneConv, 3)
  doAssert maxStandaloneRimConv > 0.35'f32, "Fairing convex rim too weak: " & $maxStandaloneRimConv
  doAssert minFlatCapConv < 0.15'f32, "Fairing flat cap center too high: " & $minFlatCapConv
  doAssert maxFlatPlaneConv < 0.01'f32, "Flat plane convexity should be ~0: " & $maxFlatPlaneConv

  assembly art, root():
    part "l_foot", foot, mat, moveBy(0.4, 0.05, 0)
    part "l_wall", upright, mat, moveBy(0.05, 0.35, 0)
    part "fairing", fairing, mat, moveBy(2.5, 0.4, 0) * stretch(0.6, 0.4, 0.8)
    part "cylinder", cyl, mat, moveBy(-2.5, 0.25, 0)
    part "single_l", singleL, mat, moveBy(0.0, 0.0, -3.0)

  art.bakeSceneEntropy(useRaytracedAo = true)

  # Inspect L-bracket horizontal foot top face: inner 90-deg corner (x ~ 0.1) vs open outer edge (x ~ 0.7)
  let footMesh = art.pieces[0].mesh
  var cornerCavSum, openCavSum = 0.0'f32
  var cornerCnt, openCnt = 0
  for i, v in footMesh.vertices:
    if footMesh.normals[i].y > 0.9'f32:
      let wx = v.x + 0.4'f32
      if wx < 0.15'f32:
        cornerCavSum += footMesh.varying[i][1]
        inc cornerCnt
      elif wx > 0.65'f32:
        openCavSum += footMesh.varying[i][1]
        inc openCnt
  doAssert cornerCnt > 0 and openCnt > 0
  let innerCornerCavity = cornerCavSum / float32(cornerCnt)
  let openFlatCavity = openCavSum / float32(openCnt)

  # Inspect curved ckFairing convex rim after scene bake
  let bakedFairing = art.pieces[2].mesh
  var maxSceneFairingConv = 0.0'f32
  for i, v in bakedFairing.vertices:
    if abs(v.z) > 0.30'f32 and abs(v.z) < 0.49'f32:
      if bakedFairing.varying[i][0] > maxSceneFairingConv:
        maxSceneFairingConv = bakedFairing.varying[i][0]

  # Inspect revolved cylinder rim convexity
  let bakedCyl = art.pieces[3].mesh
  var maxCylConv = 0.0'f32
  for v in bakedCyl.varying:
    if v[0] > maxCylConv: maxCylConv = v[0]

  # Inspect single-piece folded L-sheet (pure self-raytraced AO, zero inter-piece flush contact)
  let bakedSingleL = art.pieces[4].mesh
  var singleCreaseSum, singleWingSum = 0.0'f32
  var singleCreaseCnt, singleWingCnt = 0
  for i, v in bakedSingleL.vertices:
    if abs(v.z) < 0.15'f32:
      if v.x < 0.02'f32 and v.y < 0.02'f32:
        singleCreaseSum += bakedSingleL.varying[i][1]
        inc singleCreaseCnt
      elif v.x > 0.42'f32 and v.y < 0.02'f32:
        singleWingSum += bakedSingleL.varying[i][1]
        inc singleWingCnt
  doAssert singleCreaseCnt > 0 and singleWingCnt > 0
  let singleCreaseCav = singleCreaseSum / float32(singleCreaseCnt)
  let singleWingCav = singleWingSum / float32(singleWingCnt)

  echo "  [Test 2b scene entropy] innerCornerCavity=", round(innerCornerCavity, 3),
       " openFlatCavity=", round(openFlatCavity, 3),
       " singleLCrease=", round(singleCreaseCav, 3),
       " singleLWing=", round(singleWingCav, 3),
       " fairingRimConv=", round(maxSceneFairingConv, 3),
       " cylRimConv=", round(maxCylConv, 3)
  doAssert innerCornerCavity > 0.45'f32, "Inner concave 90-deg corner cavityAo too low: " & $innerCornerCavity
  doAssert openFlatCavity < 0.15'f32, "Open flat face cavityAo too high: " & $openFlatCavity
  doAssert singleCreaseCav > 0.45'f32, "Single-mesh L-crease cavityAo too low: " & $singleCreaseCav
  doAssert singleWingCav < 0.15'f32, "Single-mesh L-wing open cavityAo too high: " & $singleWingCav
  doAssert maxSceneFairingConv > 0.35'f32, "Baked ckFairing rim convexity too low: " & $maxSceneFairingConv
  doAssert maxCylConv > 0.35'f32, "Revolved cylinder rim convexity too low: " & $maxCylConv
  echo "PASS Test 2: Concave crevice AO vs convex curved-mesh ridge convexity"

# ---------------------------------------------------------------------------
# Test 3: `varyingChippedPaint` & `varyingPatina` (CPU + GPU dualSurface)
# ---------------------------------------------------------------------------
block:
  let basePaint = enamel(vec3(0.55, 0.12, 0.08), metal = 0.10, roughness = 0.35,
                         coat = 0.85, coatRoughness = 0.10)
  let bareCol = vec3(0.42, 0.44, 0.46)
  let chipped = basePaint.varyingChippedPaint(chipStrength = 0.65'f32, grimeStrength = 0.50'f32,
                                              bareMetalColor = bareCol)

  let baseBronze = enamel(vec3(0.52, 0.38, 0.22), metal = 0.78, roughness = 0.42,
                          coat = 0.15, coatRoughness = 0.16)
  let patinated = baseBronze.varyingPatina(cavityDarken = 0.55'f32, edgePolish = 0.45'f32)

  # Verify dualSurface metadata & GLSL lowering (GPU compatibility)
  for f in [chipped, patinated]:
    doAssert f.program.readsVarying, "Expected dualSurface.readsVarying == true"
    doAssert f.program.independentOfUV, "Expected dualSurface.independentOfUV == true"
    let glsl = f.program.glsl()
    doAssert "varyingP.x" in glsl and "varyingP.y" in glsl and "varyingP.z" in glsl
    doAssert "medium.params" in glsl

  proc evalAt(f: Finish, v: Vec3, loc = localPoint(0.13, -0.07, 0.21)): SurfaceResponse =
    result = SurfaceResponse(dye: f.base, roughness: f.roughness, metal: f.metal,
                             coat: f.coat, coatRoughness: f.coatRoughness)
    let pt = ShadingPoint(local: loc, position: worldPoint(loc.x, loc.y, loc.z),
                          varying: v, params: f.params, pixelSpan: 0.001)
    f.shader(pt, result)
    doAssert result.roughness in 0'f32..1'f32
    doAssert result.metal in 0'f32..1'f32
    doAssert result.coat in 0'f32..1'f32
    doAssert result.coatRoughness in 0'f32..1'f32

  # 3a. varyingChippedPaint: flat center vs convex edge vs cavity vs contact
  let chipFlat = evalAt(chipped, vec3(0.0, 0.0, 0.0))
  let chipEdge = evalAt(chipped, vec3(0.9, 0.0, 0.0))
  let chipCav  = evalAt(chipped, vec3(0.0, 0.85, 0.0))
  let chipCon  = evalAt(chipped, vec3(0.0, 0.0, 0.85))

  echo "  [Test 3a varyingChippedPaint] flat=(rgb=", chipFlat.dye, ", r=", round(chipFlat.roughness, 3),
       ", m=", round(chipFlat.metal, 3), ", c=", round(chipFlat.coat, 3), ")"
  echo "    edge=(rgb=", chipEdge.dye, ", r=", round(chipEdge.roughness, 3),
       ", m=", round(chipEdge.metal, 3), ", c=", round(chipEdge.coat, 3), ")"
  echo "    cav =(rgb=", chipCav.dye, ", r=", round(chipCav.roughness, 3),
       ", m=", round(chipCav.metal, 3), ", c=", round(chipCav.coat, 3), ")"

  # Convex edge exposes bare metal (higher metal, brighter blue/green toward bareMetalColor, stripped coat)
  doAssert chipEdge.metal > chipFlat.metal + 0.25'f32
  doAssert chipEdge.dye[2] > chipFlat.dye[2] + 0.08'f32
  doAssert chipEdge.coat < chipFlat.coat - 0.30'f32
  # Cavity & contact darken paint and increase roughness
  doAssert chipCav.dye[0] < chipFlat.dye[0] - 0.08'f32
  doAssert chipCav.roughness > chipFlat.roughness + 0.15'f32
  doAssert chipCon.dye[0] < chipFlat.dye[0] - 0.08'f32
  doAssert chipCon.roughness > chipFlat.roughness + 0.15'f32

  # 3b. varyingPatina: flat center vs convex edge (polished) vs cavity (darkened/tarnished)
  let patFlat = evalAt(patinated, vec3(0.0, 0.0, 0.0))
  let patEdge = evalAt(patinated, vec3(0.9, 0.0, 0.0))
  let patCav  = evalAt(patinated, vec3(0.0, 0.85, 0.0))

  echo "  [Test 3b varyingPatina] flat=(rgb=", patFlat.dye, ", r=", round(patFlat.roughness, 3),
       ", m=", round(patFlat.metal, 3), ")"
  echo "    edge=(rgb=", patEdge.dye, ", r=", round(patEdge.roughness, 3),
       ", m=", round(patEdge.metal, 3), ")"
  echo "    cav =(rgb=", patCav.dye, ", r=", round(patCav.roughness, 3),
       ", m=", round(patCav.metal, 3), ")"

  # Raised convex edge is polished (lower roughness, slightly brighter)
  doAssert patEdge.roughness < patFlat.roughness - 0.05'f32
  doAssert patEdge.dye[0] > patFlat.dye[0] + 0.02'f32
  # Cavity is darkened and rougher (tarnish/dust)
  doAssert patCav.dye[0] < patFlat.dye[0] - 0.08'f32
  doAssert patCav.roughness > patFlat.roughness + 0.15'f32
  doAssert patCav.metal < patFlat.metal - 0.15'f32

  # Parameter validation checks
  template rejects(code: untyped) =
    try:
      code
      doAssert false
    except ValueError: discard
  rejects: discard basePaint.varyingChippedPaint(chipStrength = -0.1'f32)
  rejects: discard basePaint.varyingChippedPaint(bareMetalColor = vec3(1.5, 0.2, 0.2))
  rejects: discard baseBronze.varyingPatina(cavityDarken = NaN.float32)

  echo "PASS Test 3: varyingChippedPaint & varyingPatina (CPU + GPU dualSurface)"

# ---------------------------------------------------------------------------
# Test 4: 50k-Triangle Raytraced Multi-Scale AO Timing Benchmark
# ---------------------------------------------------------------------------
block:
  var benchArt: Sculpture
  let mat = enamel(vec3(0.4, 0.4, 0.42), metal = 0.2, roughness = 0.45)
  let floorM = blockMesh(vec3(8.0, 0.2, 8.0))
  # Each ball(0.22, 32, 16) has 960 triangles -> 54 spheres + floor = 51,852 triangles!
  let sphereM = ball(0.22, 32, 16)
  benchArt.put(root(), "floor", floorM, mat, moveBy(0, -0.1, 0))
  var totalTris = floorM.triangles.len
  for i in 0..<54:
    let gx = float32(i mod 8) * 0.72'f32 - 2.52'f32
    let gz = float32(i div 8) * 0.72'f32 - 2.16'f32
    benchArt.put(root(), "orb_" & $i, sphereM, mat, moveBy(gx, 0.22, gz))
    totalTris += sphereM.triangles.len

  let t0 = getMonoTime()
  benchArt.bakeSceneEntropy(aoSamples = 20, cavityRadiusM = 0.25'f32,
                            contactRadiusM = 0.65'f32, useRaytracedAo = true)
  let elapsedMs = float64(inMicroseconds(getMonoTime() - t0)) / 1000.0
  echo "  [Test 4 benchmark] tris=", totalTris, " elapsedMs=", round(elapsedMs, 2)
  doAssert totalTris >= 50000
  doAssert elapsedMs < 200.0, "50k-tri AO bake exceeded 200 ms budget: " & $elapsedMs
  echo "PASS Test 4: 50k-triangle raytraced AO timing benchmark (< 200 ms)"

echo "ALL WAVE B2 CAVITY AO & CURVED-MESH WEAR TESTS PASSED"
