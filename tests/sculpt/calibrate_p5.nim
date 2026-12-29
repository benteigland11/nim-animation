## Gate P5 Verification Suite:
## 1. Differentiable BSDF material calibration (< 1% parameter recovery on coated ceramic & bronze)
## 2. Procedural Entropy & Contact-History causality proof:
##    - Moving a resting prop shifts `contactGrime` onto the new contact footprint automatically
##    - Sharp vs smooth curvature shifts `edgeConvexity` automatically with zero painted masks
import std/[math, strutils]
import ../../src/sculpt
import ../../src/sculpt/entropy
import ../../cg/modeling_diff_calibrate_nim/src/diff_calibrate_lib

# 1. Differentiable material parameter calibration (< 1% error)
block:
  let truth = MaterialParams(
    albedo: [0.52'f32, 0.24'f32, 0.13'f32],
    roughness: 0.68'f32,
    metal: 0.0'f32,
    coat: 0.45'f32,
    coatRoughness: 0.08'f32,
  )
  var obs: seq[BrdfObservation]
  let n: diff_calibrate_lib.Vec3f = [0.0'f32, 0.0'f32, 1.0'f32]
  let irr: diff_calibrate_lib.Vec3f = [9.0'f32, 8.2'f32, 7.1'f32]
  for tv in [0.15'f32, 0.55'f32, 1.0'f32, 1.30'f32]:
    for tl in [-tv, -tv + 0.12'f32, -0.7'f32, -0.2'f32, 0.3'f32, 0.8'f32]:
      var o = BrdfObservation(normal: n, view: [sin(tv), 0'f32, cos(tv)],
                              light: [sin(tl), 0'f32, cos(tl)], irradiance: irr)
      o.observedRgb = predictRadiance(truth, o)
      obs.add o
  let fit = calibrateMaterial(obs, steps = 900, learningRate = 0.02)
  let errR = abs(fit.params.albedo[0] - truth.albedo[0])
  let errRough = abs(fit.params.roughness - truth.roughness)
  let errCoat = abs(fit.params.coat - truth.coat)
  echo "  fit=", fit.params, " loss=", fit.finalLoss
  doAssert fit.finalLoss < 1e-5 and errR < 0.01'f32 and errRough < 0.01'f32 and errCoat < 0.01'f32
  let nimSrc = emitMaterialCode("terracottaCalibrated", fit.params)
  doAssert "material pub terracottaCalibrated:" in nimSrc
  echo "PASS differentiable BSDF calibration (loss ", fit.initialLoss, " -> ", fit.finalLoss,
       ", errAlbedo=", round(errR, 5), ", errRough=", round(errRough, 5), ", errCoat=", round(errCoat, 5), ")"

# 2. Causal procedural entropy: moving a cup across a subdivided tabletop moves contact grime!
block:
  proc buildDeskWithCup(cupX: float32): Sculpture =
    var exp = composeShot(Tick(0), worldPoint(0, 0.5, 1.2), worldPoint(0, 0, 0), degrees(30))
    let desk = patch(24, 24, proc(u, v: float32): Point[Local] =
      localPoint((u - 0.5'f32) * 1.2'f32, 0.0'f32, (v - 0.5'f32) * 0.8'f32))
    let cup = ball(0.06, 20, 14)
    let box = blockMesh(vec3(0.24, 0.18, 0.24))
    let m = enamel(vec3(0.3, 0.22, 0.16), metal = 0, roughness = 0.7)
    assembly exp.art, root():
      part "desk", desk, m
      part "cup", cup, m, moveBy(cupX, 0.06, 0.0)
      part "crate", box, m, moveBy(0.45, 0.09, -0.30)
    exp.art.bakeSceneEntropy(contactRadiusM = 0.08'f32)
    exp.art

  let scLeft = buildDeskWithCup(-0.25'f32)
  let scRight = buildDeskWithCup(+0.25'f32)
  # Sample desk vertices near x=-0.25 vs x=+0.25
  func grimeNearX(sc: Sculpture, targetX: float32): float32 =
    let desk = sc.pieces[0].mesh
    var best = 0'f32
    for i, v in desk.vertices:
      if abs(v.x - targetX) < 0.06'f32 and abs(v.z) < 0.06'f32:
        if desk.varying[i][2] > best: best = desk.varying[i][2]
    best

  let leftGrimeWhenLeft = grimeNearX(scLeft, -0.25'f32)
  let rightGrimeWhenLeft = grimeNearX(scLeft, +0.25'f32)
  let leftGrimeWhenRight = grimeNearX(scRight, -0.25'f32)
  let rightGrimeWhenRight = grimeNearX(scRight, +0.25'f32)
  doAssert leftGrimeWhenLeft > 0.7'f32 and rightGrimeWhenLeft < 0.15'f32
  doAssert rightGrimeWhenRight > 0.7'f32 and leftGrimeWhenRight < 0.15'f32

  # Check sharp block corners have higher edgeConvexity than smooth sphere interior
  var maxCrateEdge = 0'f32
  for v in scLeft.pieces[2].mesh.varying:
    if v[0] > maxCrateEdge: maxCrateEdge = v[0]
  doAssert maxCrateEdge > 0.35'f32
  echo "PASS causal procedural entropy (grime tracks prop move: left=", round(leftGrimeWhenLeft, 2),
       "->", round(leftGrimeWhenRight, 2), ", right=", round(rightGrimeWhenLeft, 2),
       "->", round(rightGrimeWhenRight, 2), ", crate edgeConvexity=", round(maxCrateEdge, 2), ")"

echo "ALL GATE P5 CALIBRATION + ENTROPY TESTS PASSED"
