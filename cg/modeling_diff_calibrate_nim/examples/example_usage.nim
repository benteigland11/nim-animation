import std/math
import diff_calibrate_lib

let target = MaterialParams(
  albedo: [0.58'f32, 0.25'f32, 0.14'f32],
  roughness: 0.64'f32,
  metal: 0.0'f32,
  coat: 0.35'f32,
  coatRoughness: 0.11'f32,
)
var obs: seq[BrdfObservation]
for tv in [0.2'f32, 0.7'f32, 1.15'f32]:
  for tl in [-1.1'f32, -0.5'f32, 0.1'f32, 0.6'f32]:
    var o = BrdfObservation(normal: [0.0'f32, 0.0'f32, 1.0'f32],
                            view: [sin(tv), 0.0'f32, cos(tv)],
                            light: [sin(tl), 0.0'f32, cos(tl)],
                            irradiance: [6.0'f32, 5.8'f32, 5.5'f32])
    o.observedRgb = predictRadiance(target, o)
    obs.add o

let fit = calibrateMaterial(obs, steps = 400)
echo "Loss: ", fit.initialLoss, " -> ", fit.finalLoss
echo emitMaterialCode("calibratedClay", fit.params)
