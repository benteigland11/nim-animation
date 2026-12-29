## Top-Down Progressive-Disclosure Full-World Scene Showcase (`sculpt/scene_stage`).
##
## Unifies EVERY Sculpt subsystem in ONE ~30-line declarative `sceneStage:` block:
## - `room_dsl` 360-degree architectural salon + `RoomOverrides` custom palette + sun shaft + practical lights
## - `spatial_grammar` + `nim-physics` baked transforming rig + `RigDressOverrides` per-part gold cladding
## - `prop_affordance` live 3D sloshing coffee mug on a foreground marble café table
## - Clock-locked volumetric `vfxBurst` dust plume + `opticalPrint` film finish
## - Multi-cut `effects.Edit` (`wide` & `tabletop`) + camera-tracked 48 kHz `SoundStage`
##   merging rigid impacts + coffee slosh/splash + volumetric burst cues.
import std/[math, tables]
import sculpt/scene_stage
from ./spatial_rig_demo import podAssembly, rigDuration, addPedestalConsole, addMastSensorPod, rigStyle

architecturalRoom goldenSalon:
  style = baroqueMuseumStyle()
  size = (7.4.m, 8.8.m, 4.6.m)
  ceiling = ckCoffered
  chandelier = true
  floor = fkInlaidMarble
  tileSize = 0.62.m
  wall left:  frenchArchWindows(count = 2, drapes = true, streetBackdrop = true)
  wall back:  walnutBoiserie(mirror = true, sconces = true)
  wall right: fireplaceMantel(sconces = true)
  wall rear:  enclosedPlaster()

proc mugPoseAt*(t: Tick): Pose =
  ## Grounded tabletop jolt & slide impulse synchronized to the rig's 1.0 s vent burst.
  ## Pure horizontal table-plane acceleration drives vigorous 3D coffee slosh with zero hover.
  let s = float32(int64(t)) / 48000.0'f32
  let env = ease(0.85'f32, 1.05'f32, s) * (1.0'f32 - 0.30'f32 * ease(2.4'f32, 3.6'f32, s))
  let dx = 0.068'f32 * sin((s - 0.85'f32) * 8.2'f32) * env
  let dz = 0.032'f32 * cos((s - 0.85'f32) * 6.0'f32) * env
  moveBy(dx, 0.0'f32, dz) * yaw(radians(0.55'f32))

proc buildFullWorldStage*(podTake: RigidTake): SceneStage =
  var salonPalette = defaultRoomPalette(baroqueMuseumStyle())
  salonPalette.darkMarble = verdeAlpiMarble()
  let roomOv = RoomOverrides(palette: salonPalette, hasPalette: true)

  var gildedWingStyle = rigStyle()
  gildedWingStyle.armorFinish = gildedAntiqueBoleGold()
  var customOverrides = initRigDressOverrides()
  customOverrides.partStyles["wing.R"] = gildedWingStyle
  customOverrides.partStyles["wing.L"] = gildedWingStyle

  let podSite = root().child("pod", moveBy(-0.46, 0.0, -0.32))
  let tableSite = root().child("cafe_table", moveBy(0.92, 0.0, 1.15))
  let mugSite = tableSite.child("mug_spot", moveBy(-0.14, 0.76, 0.04))
  let mugSpec = ceramicMugSpec(height = 0.105'f32, baseR = 0.038'f32, rimR = 0.047'f32, fillFraction = 0.84'f32)
  let ceramicFinish = parisianCreamPorcelain()
  let style = rigStyle()

  sceneStage:
    climate cinemaLookClimate(clGoldenHourAtelier, wsLeft)
    entropy 0.08
    opticalPrint printStock(streak = 0.16, span = 0.04, contrast = 1.04)
    room goldenSalonSpec(), overrides = roomOv, sunShaft = true, practicalLights = true
    rigid podAssembly, podTake, style, site = podSite, overrides = customOverrides, foleyMaterial = "steel", minImpulse = 0.05
    vessel mugSpec, mugPoseAt, ceramicFinish, rigDuration, site = mugSite
    vfxBurst Tick(48000), worldPoint(0.0, 0.35, 0.0), dustRadius = 0.78, dustDensity = 0.36, dustDuration = 1.2, foleyTag = "pod_vent"
    shot "wide", at = Tick(0),
         eye = worldPoint(2.05, 1.56, 3.12), aim = worldPoint(-0.02, 0.90, -0.04),
         mm = 28, stop = 4.0
    shot "tabletop", at = Tick(72000),
         eye = worldPoint(1.12, 1.17, 1.54), aim = worldPoint(0.79, 0.83, 1.19),
         mm = 48, stop = 2.8
    layer:
      ex.art.addPedestalConsole(podSite)
      ex.art.addMastSensorPod(podSite, podTake, ctx.tick, style)
      ex.art.addTurnedBistroTable(tableSite, width = 1.06'f32, depth = 0.70'f32, height = 0.76'f32,
                                  topFinish = verdeAlpiMarble(), woodFinish = burledFrenchWalnut(),
                                  brassFinish = gildedAntiqueBoleGold())
      let topSite = tableSite.child("service", moveBy(0'f32, 0.76'f32, 0'f32))
      ex.art.put(topSite, "plate", pastryPlateMesh(), ceramicFinish, moveBy(0.14'f32, 0'f32, -0.02'f32))
      ex.art.put(topSite, "croissant", feuilletageCroissant(), goldenCroissantCrust(),
                 moveBy(0.14'f32, 0.006'f32, -0.02'f32) * stretch(1.18'f32, 1.18'f32, 1.18'f32))
      ex.art.put(topSite, "napkin", foldedLinenNapkin(), cafeLinenCloth(),
                 moveBy(0.34'f32, 0'f32, 0.06'f32) * yaw(radians(0.18'f32)))

when isMainModule:
  import std/[json, os, osproc]
  from sculpt/denoise import cinematic
  let outDir = if paramCount() >= 1: paramStr(1) else: "build/full_world_scene"
  createDir(outDir)
  let baker = getEnv("SCULPT_BAKER", "build/rigid/bake")
  if not fileExists(baker):
    quit "Missing nim-physics baker binary at " & baker

  let planPath = outDir / "pod_plan.json"
  let takePath = outDir / "pod_take.json"
  podAssembly.writePlan(planPath)
  let rc = execCmd(quoteShell(baker) & " " & quoteShell(planPath) & " " & quoteShell(takePath))
  if rc != 0:
    quit "Physics baker failed with code " & $rc

  let podTake = podAssembly.readRigid(takePath)
  let stage = buildFullWorldStage(podTake)
  let sound = stage.compileSoundStage(rigDuration)
  let sheet = sound.cueSheet()
  writeFile(outDir / "sound_cues.json", pretty(sheet))

  let cfgWide = take(width = 640, samples = 12, workers = 8, height = 360).cinematic
  let cfgClose = take(width = 640, samples = 12, workers = 8, height = 360).cinematic
  # Frame 28 (t = 1.167 s): wide cut with wings deploying + volumetric dust burst active
  let rfWide = stage.renderStageFrame(28, cfgWide, outDir / "wide")
  # Frame 40 (t = 1.667 s): tabletop cut with mug tilted and coffee sloshing
  let rfClose = stage.renderStageFrame(40, cfgClose, outDir / "tabletop")

  # Convert PPM proofs to PNG for direct visual inspection
  for stem in ["wide", "tabletop"]:
    let ppmPath = outDir / (stem & ".ppm")
    let pngPath = outDir / (stem & ".png")
    discard execCmd("ffmpeg -y -loglevel error -i " & quoteShell(ppmPath) & " " & quoteShell(pngPath))

  echo "Rendered full_world_scene_demo -> ", outDir / "wide.png", " (", rfWide.faces,
       " tris, cue=", rfWide.cameraCue, ") and ", outDir / "tabletop.png", " (",
       rfClose.faces, " tris, cue=", rfClose.cameraCue, ")"
  echo "SoundStage cues -> impacts=", sheet["impacts"].len,
       ", controls=", sheet["controls"].len
