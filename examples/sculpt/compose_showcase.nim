## Progressive-Disclosure Scene Composer Showcase (`examples/sculpt/compose_showcase.nim`).
## Stages Ironclad (grounded transforming crane-walker) + foreground Parisian bistro table
## with a live sloshing coffee mug + industrial yard lighting + 2 camera cuts + optical print +
## automated grounding/clearance verification + merged 48 kHz spatial audio in ~40 lines.
import sculpt/compose
from ../ironclad/ironclad import
  ironcladRig, ironcladDuration, ironcladUpperBody,
  ironcladGrounding, ironcladShell, ironcladMorph

proc buildComposeShowcase*(rigTake: RigidTake): ComposedScene =
  let mug = ceramicMugSpec(fillFraction = 0.84'f32, hot = true)
  let tableSite = root().child("cafe_table", moveBy(1.42, 0.0, 4.05) * yaw(radians(deg(-22))))
  let mugPose = proc(t: Tick): Pose =
    let s = float32(int64(t)) / 48000'f32
    # Live tremor wave triggered by Ironclad's heavy 3.55 s lock-in shockwave!
    let dt = max(0'f32, s - 3.55'f32)
    let tremor = exp(-dt * 1.4'f32) * sin(dt * 16.0'f32) * (if s >= 3.55'f32: 1'f32 else: 0'f32)
    moveBy(0.14'f32 + 0.014'f32 * tremor, 0.76'f32, 0.08'f32) *
      yaw(radians(deg(38))) * roll(radians(0.065'f32 * tremor))

  composeScene("ironclad_cafe_yard"):
    look lookIndustrialYard(sunAzimuthDeg = 128'f32, sunElevDeg = 22'f32)
    set:
      yard size = 32.0, centerZ = -1.5
    hero:
      transformer ironcladRig, rigTake, ironcladGrounding(), ironcladShell(),
                  ironcladMorph(), styleHeavyIndustrial(),
                  upperBodyParts = ironcladUpperBody
      vessel mug, mugPose, parisianCreamPorcelain(), ironcladDuration,
             site = tableSite, mountName = "coffee_mug"
    fx:
      opticalPrint printStock(streak = 0.14'f32, span = 0.04'f32, contrast = 1.03'f32)
    cameras:
      cut "approach", at = sec(0.0), eye = (3.15, 1.18, -0.55), aim = (0.0, 0.78, -3.95), mm = 32, fstop = 5.6
      cut "standing", at = sec(3.5), eye = (3.35, 1.52, 6.05),  aim = (-0.08, 1.58, 0.10), mm = 26, fstop = 5.6
    layer:
      ex.art.addTurnedBistroTable(tableSite, width = 1.12'f32, depth = 0.74'f32, height = 0.76'f32,
                                  topFinish = verdeAlpiMarble(), woodFinish = burledFrenchWalnut(),
                                  brassFinish = gildedAntiqueBoleGold())
      ex.art.addParisianChair(tableSite.child("chair", moveBy(-0.56, 0.0, -0.30) * yaw(radians(deg(42)))),
                              woodFinish = burledFrenchWalnut(), seatFinish = tuftedOxbloodLeather(),
                              brassFinish = gildedAntiqueBoleGold())

when isMainModule:
  const outDir = "build/compose_showcase"
  let rigTake = bakeRig(ironcladRig, outDir, "ironclad")
  let scene = buildComposeShowcase(rigTake)
  let check = scene.verify()
  echo check.summary
  doAssert check.ok, check.summary
  let audio = scene.compileAudio(ironcladDuration)
  let stats = audio.audioSummary()
  echo "Merged 48 kHz audio: ", stats.impacts, " impacts, ", stats.controlTracks, " control tracks"
  let cfg = take(width = 720, samples = 16, workers = 8, height = 440).cinematic
  let rf = scene.renderFrame(108, cfg, outDir & "/still", exportPng = true)
  echo "Rendered build/compose_showcase/still.png (tris=", rf.faces, ", shot=", rf.cameraCue, ")"
