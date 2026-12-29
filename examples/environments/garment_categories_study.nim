## Live Multi-Category Garment Algebra Showcase Inside Our Sunlit Parisian Gallery
##
## Proves that an LLM can declare ANY clothing category on live XPBD walking humans
## in ~10 lines of declarative Nim (`fabricCraft` + `garmentStyle` + `applyGarmentStyle`),
## with auto-exposed anatomical skin (`bodySurface` + `studyHead`), exact iso-contour
## clipping, 3D bound hem piping, and dynamic leg-cleared pleated skirts!
##
## Four live XPBD walking humans side-by-side in one sunlit gallery:
##   1. FAR LEFT  — Dri-Fit Runner Kit (`driFitRunnerKit`): cobalt micro-perforated Dri-Fit
##                  short-sleeve tee + matte black running shorts + exposed forearms & calves!
##   2. MID LEFT  — Gym Muscle Tank (`gymMuscleTank`): charcoal 2x2 ribbed racerback muscle
##                  tank with deep athletic armholes + running shorts + exposed deltoids & arms!
##   3. MID RIGHT — Riviera Swimwear (`rivieraSwimwear`): wet-sheen navy compression spandex
##                  scoop-neck athletic swim singlet + fitted mid-upper-thigh swim trunks!
##   4. FAR RIGHT — Evening Silk Gown (`eveningSilkGown`): deep V-neck sleeveless Venetian
##                  emerald liquid silk charmeuse bodice + flowing 16-pleat floor gown with
##                  antique gold neckline & waist piping responding live to walking stride!
import std/[os, math, monotimes, times, strutils]
import ../../src/sculpt/[environment, room_dsl, garment_algebra, procession, human]
import ../outskirts/[passage, principals, gestures]
from ../../src/sculpt/denoise import cinematic

architecturalRoom fashionAtelierHall:
  style = baroqueMuseumStyle()
  size = (9.6.m, 10.2.m, 4.9.m)
  ceiling = ckGroinVault
  vaultBays = 2
  chandelier = true
  floor = fkInlaidMarble
  tileSize = 0.62.m
  seed = 1904'u32
  wall left:  frenchArchWindows(count = 2, drapes = true, streetBackdrop = true)
  wall back:  walnutBoiserie(mirror = true, sconces = true)
  wall right: enclosedPlaster()
  wall rear:  enclosedPlaster()

# Custom shot-level 10-line textile + gown declaration demonstrating LLM ergonomics!
fabricCraft venetianEmeraldSilk:
  color = vec3(0.008, 0.122, 0.074)
  fiber = fkSilkCharmeuse
  knit = kkSatinWeave
  finish = fsIridescentSilk
  weight = 0.50
  flex = 1.68

garmentStyle atelierSilkGown:
  neckline = nkVNeck
  sleeves = slNone
  hem = hmFloorGown
  lower = lcNone
  neckDepth = 0.03
  skirtFlare = 0.22
  pleats = 18
  pleatDepth = 0.018
  upperFabric = venetianEmeraldSilk()
  lowerFabric = venetianEmeraldSilk()
  skirtFabric = venetianEmeraldSilk()
  trimFinish = gildedAntiqueBoleGold()
  shoeStyle = ShoeStyle.oxford
  shoeFinish = enamel(vec3(0.015, 0.014, 0.016), 0'f32, 0.14'f32, coat = 0.65'f32, coatRoughness = 0.08'f32)
  soleFinish = enamel(vec3(0.014, 0.012, 0.012), 0'f32, 0.55'f32)
  showSocks = false

func morningGallerySky(p: Point[World], d: Direction[World], tk: Tick): Vec3 {.nimcall, raises: [].} =
  discard p; discard tk
  let el = clamp(d.rawVec3[1], 0'f32, 1'f32)
  lerp(vec3(7.4, 6.7, 5.8), vec3(2.5, 3.9, 6.3), smoothstep(0'f32, 0.65'f32, el))

proc renderGarmentStudy(outDir: string, width, spp, workers: int) =
  createDir(outDir)
  let tBuild = getMonoTime()

  # Bake ONE shared 36-frame live biomechanical human walk and dress 4 distinct
  # clothing categories over the identical walking anatomy!
  const nFrames = 36
  let baseBody = prepareActor(avenSolt, manner = gait(proper), frameCount = nFrames)

  let specRunner = driFitRunnerKit()
  let specTank   = gymMuscleTank()
  let specSwim   = rivieraSwimwear()
  let specGown   = atelierSilkGown()

  let rigRunner = baseBody.dressed(specRunner.toOutfit())
  let rigTank   = baseBody.dressed(specTank.toOutfit())
  let rigSwim   = baseBody.dressed(specSwim.toOutfit())
  let rigGown   = baseBody.dressed(specGown.toOutfit())
  echo "Baked 4 live XPBD human walk rigs across 4 garment categories in ",
       inMilliseconds(getMonoTime() - tBuild), " ms"

  let climate = cinemaLookClimate(clMorningWindowSun, wsLeft)
  let cfg = take(width = width, samples = spp, workers = workers, slices = 1).cinematic

  proc buildSceneAt(t: Tick, eyePos, aimPos: Point[World], mm, stop: float32): Exposure =
    result = composeShot(t, eyePos, aimPos)
    let focusD = length(aimPos.rawVec3 - eyePos.rawVec3)
    result.photograph(lens(mm, 24'f32, stop), metres(focusD))

    # Sunlit architectural atelier hall (`room_dsl`)
    result.art.fashionAtelierHall(root().child("gallery", moveBy(0'f32, 0'f32, 0'f32)))
    result.art.dressSalonAlcove(root().child("alcove_urn", moveBy(-3.25'f32, 0'f32, -3.95'f32)),
                                baroqueMuseumStyle(), rodinVerdigrisBronze(), seed = 55'u32)

    proc placeStyledActor(art: var Sculpture, name: string, pos: Vec3, yawRad: float32,
                          rig: Walker, style: GarmentStyleSpec) =
      let w = rig.beatAt(t)
      let note = rig.actingAt(t)
      let role = castList[avenSolt].role
      let neck = role.throatSections(note, w.stance.neckSeat)
      let placed = moveBy(pos[0], w.placement.cols[3][1], pos[2]) * yaw(radians(yawRad))
      let site = root().child(name, placed)
      # `dressWalker` now uses native `SleeveLength.short`, `LegLength.bermuda`/`midThigh`,
      # `ShoeStyle.trainer`, `addExposedArms`, `bareLeg`, and `bareWrist` automatically!
      art.dressWalker(site, avenSolt, t, rig, enabled = true)
      art.applyGarmentStyle(site, "/" & name, rig.actor, rig.tissue, t, w,
                            neck, note.body.head, note.body.collar, avenSolt.handSkin, style)

    # 4 Live Walking Categories Side-by-Side!
    placeStyledActor(result.art, "runner", vec3(-1.62'f32, 0'f32, -0.05'f32),  0.16'f32, rigRunner, specRunner)
    placeStyledActor(result.art, "tank",   vec3(-0.54'f32, 0'f32,  0.12'f32),  0.05'f32, rigTank,   specTank)
    placeStyledActor(result.art, "swim",   vec3( 0.56'f32, 0'f32,  0.12'f32), -0.08'f32, rigSwim,   specSwim)
    placeStyledActor(result.art, "gown",   vec3( 1.66'f32, 0'f32, -0.04'f32), -0.18'f32, rigGown,   specGown)

    # Crisp physically motivated daylight (zero interior fog washout)
    result.light.illuminate(
      sunlight(Direction[World](climate.sunDir), climate.sunColor, degrees(climate.sunDiameterDeg)),
      morningGallerySky, climate.bounces)
    result.light.film = climate.film
    result.light.exposure = climate.exposure * 0.98'f32
    result.light.bloom = 0.032'f32
    result.light.halation = 0.022'f32
    result.light.grain = climate.grain
    result.light.vignette = 0.20'f32
    result.light.contactRange = climate.contactRange
    result.light.extinction = vec3(0.0, 0.0, 0.0)
    result.light.spectral = climate.spectral
    result.light.sunKelvin = climate.sunKelvin

  # 1. Full 4-category wide lineup at mid-stride (frame 6 = 0.25s)
  var ts = getMonoTime()
  let compLineup: Composition = proc(tk: Tick): Exposure =
    buildSceneAt(tk, worldPoint(0.02, 1.18, 4.35), worldPoint(0.02, 0.98, 0.02), 32.0'f32, 4.0'f32)
  let rfLineup = expose(compLineup, 6, cfg)
  writeFrame(rfLineup, outDir / "garmentLineup")
  echo "Rendered garmentLineup (", rfLineup.faces, " tris, ", inMilliseconds(getMonoTime() - ts), " ms)"

  # 2. Close-up 52mm f/3.2 on Athletic Pair (Dri-Fit Runner + Gym Muscle Tank) at frame 6
  ts = getMonoTime()
  let compAth: Composition = proc(tk: Tick): Exposure =
    buildSceneAt(tk, worldPoint(-1.05, 1.24, 2.38), worldPoint(-1.08, 1.14, 0.05), 50.0'f32, 3.2'f32)
  let rfAth = expose(compAth, 6, cfg)
  writeFrame(rfAth, outDir / "garmentMacroAthletic")
  echo "Rendered garmentMacroAthletic (", rfAth.faces, " tris, ", inMilliseconds(getMonoTime() - ts), " ms)"

  # 3. Close-up 50mm f/3.2 on Swimwear + Evening Silk Gown at frame 14 (opposite stride phase!)
  ts = getMonoTime()
  let compDress: Composition = proc(tk: Tick): Exposure =
    buildSceneAt(tk, worldPoint(1.12, 1.12, 2.55), worldPoint(1.10, 1.00, 0.04), 48.0'f32, 3.2'f32)
  let rfDress = expose(compDress, 14, cfg)
  writeFrame(rfDress, outDir / "garmentMacroSwimDress")
  echo "Rendered garmentMacroSwimDress (", rfDress.faces, " tris, ", inMilliseconds(getMonoTime() - ts), " ms)"

when isMainModule:
  let outDir = if paramCount() >= 1: paramStr(1) else: "build/garment_categories_study"
  let width = if paramCount() >= 2: parseInt(paramStr(2)) else: 1120
  let spp = if paramCount() >= 3: parseInt(paramStr(3)) else: 12
  let workers = if paramCount() >= 4: parseInt(paramStr(4)) else: 12
  renderGarmentStudy(outDir, width, spp, workers)
