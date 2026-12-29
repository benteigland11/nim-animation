## Example: Evaluating garment cutouts and generating a live pleated skirt mesh.
import std/math
import ../src/garment_pattern_lib

proc main() =
  let gown = GarmentCutSpec(
    neckline: nkVNeck,
    sleeves: slNone,
    hem: hmFloorGown,
    lower: lcNone,
    skirtFlareM: 0.26'f32,
    pleatCount: 16,
    pleatDepthM: 0.024'f32
  )
  doAssert validateCutSpec(gown)
  doAssert not evaluateTorsoCutout(gown, 0.0'f32, 0.20'f32).keep
  doAssert evaluateTorsoCutout(gown, 0.0'f32, 0.55'f32).keep

  var waist: seq[Vec3f]
  var normals: seq[Vec3f]
  for i in 0 ..< 48:
    let a = TwoPi * i.float32 / 48.0'f32
    waist.add [0.16'f32 * sin(a), 0.98'f32, 0.13'f32 * cos(a)]
    normals.add [sin(a), 0.0'f32, cos(a)]

  let mesh = generateSkirtGrid(waist, normals, defaultSkirtLength(gown.hem),
                               gown.skirtFlareM, gown.pleatCount, gown.pleatDepthM,
                               legSwingL = 0.18'f32, legSwingR = -0.14'f32)
  doAssert mesh.triangles.len > 1000

main()
