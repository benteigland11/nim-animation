import std/[unittest, math, strutils]
import diff_calibrate_lib

proc buildProbeObservations(truth: MaterialParams): seq[BrdfObservation] =
  let n: Vec3f = [0.0'f32, 0.0'f32, 1.0'f32]
  let irr: Vec3f = [8.0'f32, 7.6'f32, 7.2'f32]
  for thetaV in [0.15'f32, 0.55'f32, 1.05'f32, 1.32'f32]:
    let v: Vec3f = [sin(thetaV), 0.0'f32, cos(thetaV)]
    for thetaL in [-1.25'f32, -0.75'f32, -0.25'f32, 0.25'f32, 0.75'f32]:
      let l: Vec3f = [sin(thetaL), 0.0'f32, cos(thetaL)]
      var obs = BrdfObservation(normal: n, view: v, light: l, irradiance: irr)
      obs.observedRgb = predictRadiance(truth, obs)
      result.add obs

suite "Differentiable BSDF Material Calibrator":
  test "recovers coated ceramic material parameters to < 1% error":
    let truth = MaterialParams(
      albedo: [0.62'f32, 0.54'f32, 0.46'f32],
      roughness: 0.72'f32,
      metal: 0.0'f32,
      coat: 0.65'f32,
      coatRoughness: 0.09'f32,
    )
    let obs = buildProbeObservations(truth)
    let res = calibrateMaterial(obs, steps = 600, learningRate = 0.04)
    check res.finalLoss < 1e-6
    check abs(res.params.albedo[0] - truth.albedo[0]) < 0.01'f32
    check abs(res.params.albedo[1] - truth.albedo[1]) < 0.01'f32
    check abs(res.params.albedo[2] - truth.albedo[2]) < 0.01'f32
    check abs(res.params.roughness - truth.roughness) < 0.01'f32
    check abs(res.params.metal - truth.metal) < 0.01'f32
    check abs(res.params.coat - truth.coat) < 0.01'f32
    check abs(res.params.coatRoughness - truth.coatRoughness) < 0.01'f32

  test "recovers weathered metallic bronze parameters to < 1% error":
    let truth = MaterialParams(
      albedo: [0.76'f32, 0.48'f32, 0.22'f32],
      roughness: 0.26'f32,
      metal: 0.92'f32,
      coat: 0.0'f32,
      coatRoughness: 0.15'f32,
    )
    let obs = buildProbeObservations(truth)
    let res = calibrateMaterial(obs, steps = 600, learningRate = 0.04)
    check res.finalLoss < 1e-6
    check abs(res.params.albedo[0] - truth.albedo[0]) < 0.01'f32
    check abs(res.params.roughness - truth.roughness) < 0.01'f32
    check abs(res.params.metal - truth.metal) < 0.01'f32
    let code = emitMaterialCode("calibratedBronze", res.params)
    check "material pub calibratedBronze:" in code
    check "roughness =" in code
