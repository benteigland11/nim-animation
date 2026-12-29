import sobol_sampler_lib

let sx = pixelScrambleSeed(10'u32, 20'u32, 0'u32, 0'u32)
let sy = pixelScrambleSeed(10'u32, 20'u32, 1'u32, 0'u32)
echo "Owen-Sobol sample 0..3:"
for i in 0'u32..3'u32:
  echo "  ", i, ": ", sobolSample2D(i, 0, sx, sy)

var entries = @[
  LightEntry(center: [0.0'f32, 2.0'f32, 0.0'f32], power: 20.0'f32, emitterIdx: 0),
  LightEntry(center: [10.0'f32, 2.0'f32, 0.0'f32], power: 5.0'f32, emitterIdx: 1),
  LightEntry(center: [-8.0'f32, 3.0'f32, 4.0'f32], power: 8.0'f32, emitterIdx: 2),
]
let bvh = buildLightBvh(entries)
let pick = sampleLightBvh(bvh, [0.5'f32, 0.0'f32, 0.5'f32], 0.3'f32)
echo "LightBVH pick: emitter=", pick.emitterIdx, " pdf=", pick.pdf
