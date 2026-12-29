import strain_displacement_lib

let rest = @[
  [0.0'f32, 0.0'f32, 0.0'f32],
  [0.05'f32, 0.0'f32, 0.0'f32],
  [0.0'f32, 0.05'f32, 0.0'f32],
]
let flexed = @[
  [0.0'f32, 0.0'f32, 0.0'f32],
  [0.058'f32, 0.0'f32, 0.0'f32],
  [0.0'f32, 0.044'f32, 0.0'f32],
]
let st = computeMeshStrain(rest, flexed, [[0'i32, 1'i32, 2'i32]])
let bio = livingSkinResponse(0.035'f32, 0.44'f32, st[0])
echo "Vertex 0 strain: comp=", st[0].compression, " stretch=", st[0].stretch
echo "Living skin response: hb=", bio.hemoglobin, " rough=", bio.roughness, " wrinkleM=", bio.wrinkleHeightM

let metric=surfaceMetrics(rest,flexed,[[0'i32,1,2]])[0]
echo "Across X ",metric.directionalStrain([1'f32,0,0])
echo "Across Y ",metric.directionalStrain([0'f32,1,0])
