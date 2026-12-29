## Class-A Catmull-Clark 2005-2006 Ford GT Sunlit Tarmac Photographic Proof Study.
## Renders 4 high-contrast outdoor tarmac views (`960x540`, 24 spp `.cinematic` + `opticalPrint`)
## under `automotiveDaylightSky` + crisp sun + overhead reflection light-banks:
## - `build/ford_gt_study/front34.png`                 (front 3/4 hero view)
## - `build/ford_gt_study/rear34.png`                  (rear 3/4 hero view)
## - `build/ford_gt_study/side_profile.png`            (low pure side profile silhouette check)
## - `build/ford_gt_study/headlight_wheel_closeup.png` (flush clear-glass teardrop headlight +
##                                                      curved pontoon fender + 10-spoke BBS wheel
##                                                      & red Brembo brake assembly!)
import std/os
import sculpt/compose
import sculpt/auto_body

proc buildFordGtStudy*(): ComposedScene =
  let tarmacMat = weatheredAsphaltFinish()
  var daylight = defaultEnvClimate()
  daylight.sunDir = sunFromAngles(38'f32, 30'f32)
  daylight.sunColor = vec3(15.5'f32, 14.4'f32, 12.8'f32)
  daylight.sunDiameterDeg = 1.2'f32
  daylight.sunKelvin = 5600'f32
  daylight.skyHorizon = vec3(1.52'f32, 1.58'f32, 1.70'f32)
  daylight.skyZenith = vec3(0.06'f32, 0.18'f32, 0.54'f32)
  daylight.bounces = 3
  daylight.exposure = 0.96'f32
  daylight.bloom = 0.026'f32
  daylight.halation = 0.014'f32
  daylight.grain = 0.003'f32
  daylight.vignette = 0.14'f32
  daylight.contactRange = 0.45'f32
  daylight.entropyRadius = 0.0'f32

  let autoLook = SceneLook(
    name: "automotive_daylight_tarmac",
    climate: checkedClimate(daylight),
    sky: automotiveDaylightSky,
    hasPrintStock: true,
    printGrade: printStock(streak = 0.10'f32, span = 0.032'f32, contrast = 1.05'f32),
  )

  composeScene("ford_gt_vehicle_study"):
    look autoLook
    set:
      yard size = 240.0, finish = tarmacMat, centerZ = 0.0
    fx:
      opticalPrint printStock(streak = 0.10'f32, span = 0.032'f32, contrast = 1.05'f32)
    cameras:
      # Frame 0: Front 3/4 hero view (low automotive press angle matching Photos #3/#4)
      cut "front34",      at = sec(0.0), eye = (3.85, 1.04, 4.95), aim = (-0.05, 0.48, 0.12), mm = 44, fstop = 5.6
      # Frame 24: Rear 3/4 hero view (matching Photo #2 — full rear fascia & both taillights in frame!)
      cut "rear34",       at = sec(1.0), eye = (4.15, 1.06, -5.25), aim = (-0.18, 0.48, -0.15), mm = 42, fstop = 5.6
      # Frame 48: Low pure side profile checking full 4.64 m x 1.12 m Ford GT silhouette & wheel proportions
      cut "side_profile", at = sec(2.0), eye = (8.90, 0.78, 0.00), aim = (0.0, 0.52, 0.00), mm = 50, fstop = 8.0
      # Frame 72: Close-up of flush clear-glass teardrop headlight + curved pontoon fender + BBS wheel/Brembo brake
      cut "closeup",      at = sec(3.0), eye = (2.25, 0.84, 2.75), aim = (0.58, 0.46, 1.56), mm = 50, fstop = 5.6
    layer:
      ex.art.emitFordGtVehicle(root())
      ex.art.addAutomotiveReflectionRig(root())

when isMainModule:
  const outDir = "build/ford_gt_study"
  createDir(outDir)
  let scene = buildFordGtStudy()
  let cfg = take(width = 960, samples = 22, workers = 8, height = 540).cinematic
  let rfFront = scene.renderFrame(0, cfg, outDir & "/front34", exportPng = true)
  echo "Rendered ", outDir, "/front34.png (tris=", rfFront.faces, ", shot=", rfFront.cameraCue, ")"
  let rfRear = scene.renderFrame(24, cfg, outDir & "/rear34", exportPng = true)
  echo "Rendered ", outDir, "/rear34.png (tris=", rfRear.faces, ", shot=", rfRear.cameraCue, ")"
  let rfSide = scene.renderFrame(48, cfg, outDir & "/side_profile", exportPng = true)
  echo "Rendered ", outDir, "/side_profile.png (tris=", rfSide.faces, ", shot=", rfSide.cameraCue, ")"
  let rfClose = scene.renderFrame(72, cfg, outDir & "/headlight_wheel_closeup", exportPng = true)
  echo "Rendered ", outDir, "/headlight_wheel_closeup.png (tris=", rfClose.faces, ", shot=", rfClose.cameraCue, ")"
