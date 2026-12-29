## Tests for `sculpt/palette`, `sculpt/compose` Wave 1 ergonomics, and zero widget ambiguity.
import std/[math, os, tempfiles]
import sculpt/compose
import sculpt/spatial_grammar
import sculpt/fracture_vfx
from ../../cg/modeling_fracture_shards_nim/src/fracture_shards_lib import Vec3f

# 1. Zero-ambiguity import verification (`std/math`, `compose`, `spatial_grammar`, `fracture_vfx`, widget `Vec3f`)
block testZeroAmbiguityImports:
  # `Vec3f` imported from a cg widget must NOT collide with `spatial_grammar` or `compose`!
  let wv: Vec3f = [1.0'f32, 2.0'f32, 3.0'f32]
  doAssert wv[1] == 2.0'f32

  # `facePosX` (spatial_grammar FaceDir), `FacePosX` (fracture_vfx), and `shardFacePosX` (compose) coexist cleanly!
  doAssert ord(facePosX) == 0
  doAssert FacePosX == 0
  doAssert shardFacePosX == 0
  doAssert ord(faceNegZ) == 5 and FaceNegZ == 5 and shardFaceNegZ == 5

  # `secs` works cleanly alongside `import std/math` with zero trig `sec` collision!
  doAssert int64(secs(0.0)) == 0'i64
  doAssert int64(secs(1.5)) == 72000'i64
  doAssert int64(secs(1.5'f32)) == 72000'i64
  doAssert int64(secs(2.25)) == 108000'i64
  doAssert abs(math.sec(0.0) - 1.0) < 1e-9

# 2. Angle & Pose ergonomics (`degRad`, `yawDeg`, `pitchDeg`, `rollDeg`, backward-compatible `deg`)
block testAngleErgonomics:
  doAssert abs(deg(180'f32) - float32(PI)) < 1e-5'f32
  doAssert abs(float32(degRad(90'f32)) - float32(PI * 0.5)) < 1e-5'f32
  doAssert abs(float32(degRad(-45'f32)) + float32(PI * 0.25)) < 1e-5'f32

  # `yawDeg(90)` rotates +Z -> +X; `pitchDeg(90)` rotates +Y -> +Z; `rollDeg(90)` rotates +X -> +Y.
  let yv = apply(yawDeg(90'f32), localPoint(0, 0, 1)).rawVec3
  doAssert abs(yv[0] - 1'f32) < 1e-5'f32 and abs(yv[1]) < 1e-5'f32 and abs(yv[2]) < 1e-5'f32

  let pv = apply(pitchDeg(90'f32), localPoint(0, 1, 0)).rawVec3
  doAssert abs(pv[0]) < 1e-5'f32 and abs(pv[1]) < 1e-5'f32 and abs(pv[2] - 1'f32) < 1e-5'f32

  let rv = apply(rollDeg(90'f32), localPoint(1, 0, 0)).rawVec3
  doAssert abs(rv[0]) < 1e-5'f32 and abs(rv[1] - 1'f32) < 1e-5'f32 and abs(rv[2]) < 1e-5'f32

  # Exact equivalence with verbose `yaw(radians(deg(...)))`
  let pOld = apply(yaw(radians(deg(37'f32))), localPoint(1, 0.5, -0.25)).rawVec3
  let pNew = apply(yawDeg(37'f32), localPoint(1, 0.5, -0.25)).rawVec3
  doAssert length(pOld - pNew) < 1e-6'f32

# 3. Linear-RGB sRGB & Hex color conversion
block testSrgbAndHexConversion:
  const cHexConst = hexColor("#C41E1A")
  doAssert cHexConst[0] > 0.50'f32 and cHexConst[0] < 0.60'f32
  doAssert cHexConst[1] > 0.010'f32 and cHexConst[1] < 0.020'f32
  doAssert cHexConst[2] > 0.008'f32 and cHexConst[2] < 0.016'f32

  doAssert abs(srgbToLinear(0.0'f32)) < 1e-7'f32
  doAssert abs(srgbToLinear(1.0'f32) - 1.0'f32) < 1e-6'f32
  doAssert abs(srgbToLinear(0.04045'f32) - (0.04045'f32 / 12.92'f32)) < 1e-6'f32
  doAssert abs(srgbToLinear(0.5'f32) - 0.214041'f32) < 1e-4'f32

  let cLower = hexColor("c41e1a")
  let cPrefix = hexColor("0xC41E1A")
  doAssert length(cHexConst - cLower) < 1e-6'f32
  doAssert length(cHexConst - cPrefix) < 1e-6'f32

  let cShort = hexColor("#F80")
  let cFull = hexColor("#FF8800")
  doAssert length(cShort - cFull) < 1e-6'f32

  let midGrey = srgb(0.5'f32, 0.5'f32, 0.5'f32)
  doAssert abs(midGrey[0] - 0.214041'f32) < 1e-4'f32

  let fSrgb = enamelSrgb(0.8'f32, 0.2'f32, 0.1'f32, roughness = 0.28'f32, metallic = 0.15'f32, coat = 0.85'f32)
  doAssert abs(fSrgb.base[0] - srgbToLinear(0.8'f32)) < 1e-6'f32
  doAssert abs(fSrgb.roughness - 0.28'f32) < 1e-6'f32
  doAssert abs(fSrgb.metal - 0.15'f32) < 1e-6'f32
  doAssert abs(fSrgb.coat - 0.85'f32) < 1e-6'f32

  let fHex = enamelHex("#C41E1A", roughness = 0.18'f32, metallic = 0.20'f32, coat = 0.95'f32)
  doAssert length(fHex.base - cHexConst) < 1e-6'f32
  doAssert abs(fHex.coat - 0.95'f32) < 1e-6'f32

  # Validation checks
  var caughtBadHex = false
  try: discard hexColor("#ZZZZZZ")
  except ValueError: caughtBadHex = true
  doAssert caughtBadHex

  var caughtNegSrgb = false
  try: discard srgbToLinear(-0.1'f32)
  except ValueError: caughtNegSrgb = true
  doAssert caughtNegSrgb

# 4. Breakwater-Calibrated Linear-RGB Finish Presets
block testBreakwaterPaletteCalibration:
  let paints = [
    paintMarkIVRed(), paintCrimson(), paintNavy(), paintRacingGreen(),
    paintSlateBlue(), paintWarmWhite(), paintMatteBlack()
  ]
  for p in paints:
    doAssert isFinite(p.base)
    doAssert p.roughness >= 0'f32 and p.roughness <= 1'f32

  # Linear calibration checks: rich automotive/rescue reds stay < 0.35 in linear space (never washed-out > 0.6!)
  let crimson = paintCrimson()
  let markIV = paintMarkIVRed()
  doAssert crimson.base[0] > 0.10'f32 and crimson.base[0] < 0.35'f32
  doAssert crimson.base[1] < 0.05'f32 and crimson.base[2] < 0.05'f32
  doAssert crimson.coat >= 0.90'f32
  doAssert markIV.base[0] > 0.15'f32 and markIV.base[0] < 0.35'f32
  doAssert markIV.coat == 1.0'f32 and markIV.coatRoughness <= 0.025'f32

  doAssert paintMatteBlack().base[0] < 0.04'f32
  doAssert paintWarmWhite().base[0] > 0.45'f32 and paintWarmWhite().base[0] < 0.75'f32
  doAssert paintNavy().base[2] > paintNavy().base[0] and paintNavy().base[2] < 0.20'f32
  doAssert paintRacingGreen().base[1] > paintRacingGreen().base[0] and paintRacingGreen().base[1] < 0.15'f32

  # Metals
  let metals = [brushedAluminum(), machinedSteel(), chromeTrim(), agedBrass(), castIron()]
  for m in metals:
    doAssert m.metal >= 0.80'f32
  doAssert chromeTrim().roughness <= 0.06'f32
  doAssert agedBrass().base[0] > agedBrass().base[1] and agedBrass().base[1] > agedBrass().base[2]

  # Architectural & ground
  let arch = [rawConcrete(), weatheredAsphalt(), wetAsphalt(), warmOak(), plasterWall(), ceramicWhite()]
  for a in arch:
    doAssert a.metal <= 0.05'f32
  doAssert weatheredAsphalt().base[0] < 0.15'f32
  doAssert wetAsphalt().coat > weatheredAsphalt().coat
  doAssert wetAsphalt().roughness < weatheredAsphalt().roughness

  # Optic & rubber
  doAssert rubberTire().base[0] < 0.04'f32 and rubberTire().roughness >= 0.55'f32
  doAssert smokedGlass().refract >= 0.70'f32 and smokedGlass().ior >= 1.5'f32
  doAssert clearGlass().refract >= 0.90'f32 and clearGlass().abbe >= 50.0'f32

# 5. Calibrated Volumetric Media Helpers
block testCalibratedDustDensity:
  doAssert abs(opticalDepth(0.25'f32, 1.8'f32) - 0.45'f32) < 1e-6'f32
  let dDefault = calibratedDustDensity()
  doAssert abs(dDefault - 0.25'f32) < 1e-6'f32
  doAssert abs(opticalDepth(dDefault, 1.8'f32) - 0.45'f32) < 1e-6'f32

  # Overlapping layers scale down linearly so stacked clouds never turn into an opaque grey wall
  let dStacked = calibratedDustDensity(targetTau = 0.45'f32, cloudThicknessM = 1.8'f32, overlappingLayers = 8)
  doAssert abs(opticalDepth(dStacked, 1.8'f32 * 8.0'f32) - 0.45'f32) < 1e-5'f32
  doAssert dStacked < 0.05'f32

  # Excessive requested optical depth is safely clamped
  let dClamped = calibratedDustDensity(targetTau = 12.0'f32, cloudThicknessM = 1.0'f32)
  doAssert dClamped <= 2.25'f32

  var caughtBadThick = false
  try: discard calibratedDustDensity(0.45'f32, 0.0'f32)
  except ValueError: caughtBadThick = true
  doAssert caughtBadThick

# 6. End-to-end mini `composeScene` using `palette`, `secs`, `yawDeg`, and `calibratedDustDensity`
block testComposeEndToEndWithPalette:
  let tmpDir = createTempDir("sculpt_palette_ergo_", "")
  defer: removeDir(tmpDir)

  let dustSigma = calibratedDustDensity(targetTau = 0.45'f32, cloudThicknessM = 1.2'f32)
  let sc = composeScene("palette_smoke"):
    look lookIndustrialYard()
    set:
      yard size = 16.0, finish = weatheredAsphalt()
    fx:
      burst secs(0.0), (0.0, 0.4, 0.0), dustRadius = 0.6, dustDensity = dustSigma, foleyTag = "dust"
    cameras:
      cut "hero", at = secs(0.0), eye = (2.4, 1.2, 3.2), aim = (0.0, 0.5, 0.0), mm = 35, fstop = 4.0
    layer:
      ex.art.put(root(), "chassis", blockMesh(), paintCrimson(),
                 moveBy(0, 0.45, 0) * yawDeg(30'f32) * stretch(0.9, 0.5, 1.2))
      ex.art.put(root(), "bumper", blockMesh(), brushedAluminum(),
                 moveBy(0, 0.25, 0.72) * pitchDeg(-5'f32) * stretch(0.92, 0.16, 0.12))

  let fastTake = take(width = 96, samples = 1, workers = 4, height = 64)
  let rf = sc.renderFrame(0, fastTake, outPrefix = tmpDir / "palette_still")
  doAssert fileExists(tmpDir / "palette_still.ppm")
  doAssert rf.image.width == 96 and rf.image.height == 64

echo "PASS sculpt/palette_ergonomics"
