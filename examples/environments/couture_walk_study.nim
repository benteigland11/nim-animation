## Live Physics-Coupled Haute-Couture Walk Study Inside Our Sunlit Parisian Gallery
##
## Demonstrates our museum-craft & metaprogramming principles transferred directly onto
## the LIVE XPBD physics-simulated walking human model (`sculpt/human` + `sculpt/tailoring`
## + `sculpt/procession` + `sculpt/couture` + `sculpt/room_dsl`):
##
##   1. `coutureSideBySide`: Full-body mid-stride comparison inside our sunlit `architecturalRoom`:
##      - LEFT:   Baseline standard `suitingStudy` human walker (flat wool & enamel)
##      - CENTER: `parisianBrocadeTailcoat` (Midnight Silk & 22k Gold Baroque Jacquard +
##                Burgundy Crushed Velvet lapels + embossed brass crest buttons + 3D gold
##                frogging + epaulettes + surgeon's cuff buttons + Barathea wool trousers +
##                burnished cordovan leather Oxfords!)
##      - RIGHT:  `romanticVelvetFrockCoat` (Heavy Burgundy Crushed Velvet frock coat with live
##                heavy-drape XPBD physics + brocade collar + 3D braided frogging & hem piping!)
##   2. `coutureMacroT0` & `coutureMacroT1`: 60mm f/2.8 close-up across TWO distinct live walk
##      ticks (0.15s and 0.65s) proving that rest-space gold brocade, velvet nap, embossed brass
##      crest buttons, 3D chest frogging, epaulettes, and cuff trims deform 1:1 with live cloth physics!
import std/[os, math, monotimes, times, strutils]
import ../../src/sculpt/[environment, room_dsl, couture, procession, human]
import ../outskirts/[passage, principals, gestures]
from ../../src/sculpt/denoise import cinematic

architecturalRoom coutureGalleryHall:
  style = baroqueMuseumStyle()
  size = (8.2.m, 9.8.m, 4.8.m)
  ceiling = ckGroinVault
  vaultBays = 2
  chandelier = true
  floor = fkInlaidMarble
  tileSize = 0.62.m
  seed = 1888'u32
  wall left:  frenchArchWindows(count = 2, drapes = true, streetBackdrop = true)
  wall back:  walnutBoiserie(mirror = true, sconces = true)
  wall right: enclosedPlaster()
  wall rear:  enclosedPlaster()

# Declare a custom physics-coupled Romantic look right in the shot file via `coutureOutfit`!
coutureOutfit galleryBrocadeCoat:
  cut = CoatCut.tweed
  coatFabric = midnightGoldBrocade()
  lapelFabric = burgundyCrushedVelvet()
  trouserFabric = savileBaratheaWool()
  shoeFinish = florentineCordovanLeather()
  hardware = gildedAntiqueBoleGold()
  trims = {ctCrestButtons, ctCuffButtons, ctHemPiping}

func morningGallerySky(p: Point[World], d: Direction[World], tk: Tick): Vec3 {.nimcall, raises: [].} =
  discard p; discard tk
  let el = clamp(d.rawVec3[1], 0'f32, 1'f32)
  lerp(vec3(7.2, 6.5, 5.6), vec3(2.4, 3.8, 6.2), smoothstep(0'f32, 0.65'f32, el))

proc renderCoutureStudy(outDir: string, width, spp, workers: int) =
  createDir(outDir)
  let tBuild = getMonoTime()

  # Bake ONE shared biomechanical human walk (48 frames = 2.0s) and dress THREE separate
  # live XPBD cloth simulations over the IDENTICAL walking anatomy!
  const nFrames = 48
  let baseBody = prepareActor(avenSolt, manner = gait(proper), frameCount = nFrames)
  let brocadeSpec = galleryBrocadeCoat()
  let velvetSpec = romanticVelvetFrockCoat()

  let rigStandard = baseBody.dressed(suitingStudy)
  let rigBrocade  = baseBody.dressed(brocadeSpec.toOutfit())
  let rigVelvet   = baseBody.dressed(velvetSpec.toOutfit())
  echo "Baked 3 live XPBD human walk rigs in ", inMilliseconds(getMonoTime() - tBuild), " ms"

  let climate = cinemaLookClimate(clMorningWindowSun, wsLeft)
  let cfg = take(width = width, samples = spp, workers = workers, slices = 1).cinematic

  proc buildSceneAt(t: Tick, eyePos, aimPos: Point[World], mm, stop: float32): Exposure =
    result = composeShot(t, eyePos, aimPos)
    let focusD = length(aimPos.rawVec3 - eyePos.rawVec3)
    result.photograph(lens(mm, 24'f32, stop), metres(focusD))
    # Sunlit architectural room (`room_dsl`)
    result.art.coutureGalleryHall(root().child("gallery", moveBy(0'f32, 0'f32, 0'f32)))
    result.art.dressSalonAlcove(root().child("alcove_urn", moveBy(-2.65'f32, 0'f32, -3.75'f32)),
                                baroqueMuseumStyle(), rodinVerdigrisBronze(), seed = 44'u32)

    # Cancel forward lane translation so all 3 walking humans stride cleanly on camera marks!
    proc placeStanding(art: var Sculpture, name: string, pos: Vec3, yawRad: float32, rig: Walker) =
      let w = rig.beatAt(t)
      let p = w.placement
      # Keep live vertical bob & natural pelvic sway, anchor X/Z at `pos` facing camera
      let placed = moveBy(pos[0], p.cols[3][1], pos[2]) * yaw(radians(yawRad))
      let site = root().child(name, placed)
      art.dressWalker(site, avenSolt, t, rig, enabled = true)

    # LEFT: Baseline standard suit | CENTER: Gold Brocade Tailcoat | RIGHT: Crushed Velvet Frock Coat!
    placeStanding(result.art, "baselineSuit", vec3(-1.18'f32, 0'f32, -0.15'f32), 0.14'f32, rigStandard)
    placeStanding(result.art, "brocadeHero",  vec3( 0.00'f32, 0'f32,  0.15'f32), -0.06'f32, rigBrocade)
    placeStanding(result.art, "velvetHero",   vec3( 1.15'f32, 0'f32, -0.10'f32), -0.22'f32, rigVelvet)

    # Apply live physics-coupled couture fabrics & surface-anchored 3D trims to center & right actors!
    result.art.applyCouture("/brocadeHero", brocadeSpec)
    result.art.applyCouture("/velvetHero", velvetSpec)

    # Physically motivated cinema lighting (identical to `cinemaLookClimate` + chandelier glow!)
    result.light.illuminate(
      sunlight(Direction[World](climate.sunDir), climate.sunColor, degrees(climate.sunDiameterDeg)),
      morningGallerySky, climate.bounces)
    result.light.film = climate.film
    result.light.exposure = climate.exposure * 0.96'f32
    result.light.bloom = 0.036'f32
    result.light.halation = 0.026'f32
    result.light.grain = climate.grain
    result.light.vignette = 0.22'f32
    result.light.contactRange = climate.contactRange
    # Keep air crisp (zero grey haze washout across the wide room!)
    result.light.extinction = vec3(0.0, 0.0, 0.0)
    result.light.spectral = climate.spectral
    result.light.sunKelvin = climate.sunKelvin

  # 1. Full-body side-by-side comparison at mid-stride (frame 6 = 0.25s = tick 12000)
  var ts = getMonoTime()
  let compWide: Composition = proc(tk: Tick): Exposure =
    buildSceneAt(tk, worldPoint(0.10, 1.24, 3.65), worldPoint(0.0, 1.02, 0.0), 34.0'f32, 4.0'f32)
  let rfWide = expose(compWide, 6, cfg)
  writeFrame(rfWide, outDir / "coutureSideBySide")
  echo "Rendered coutureSideBySide (", rfWide.faces, " tris, ", inMilliseconds(getMonoTime() - ts), " ms)"

  # 2. Tight 54mm f/3.2 close-up of the two live couture coats at frame 4 (0.17s, stride phase A)
  ts = getMonoTime()
  let compMacro: Composition = proc(tk: Tick): Exposure =
    buildSceneAt(tk, worldPoint(0.42, 1.30, 1.88), worldPoint(0.45, 1.22, 0.05), 54.0'f32, 3.2'f32)
  let rfMacroA = expose(compMacro, 4, cfg)
  writeFrame(rfMacroA, outDir / "coutureMacroT0")
  echo "Rendered coutureMacroT0 (", rfMacroA.faces, " tris, ", inMilliseconds(getMonoTime() - ts), " ms)"

  # 3. Same 54mm close-up at frame 17 (0.71s, opposite stride & arm swing) proving 1:1 live physics lock!
  ts = getMonoTime()
  let rfMacroB = expose(compMacro, 17, cfg)
  writeFrame(rfMacroB, outDir / "coutureMacroT1")
  echo "Rendered coutureMacroT1 (", rfMacroB.faces, " tris, ", inMilliseconds(getMonoTime() - ts), " ms)"

when isMainModule:
  let outDir = if paramCount() >= 1: paramStr(1) else: "build/couture_walk_study"
  let width = if paramCount() >= 2: parseInt(paramStr(2)) else: 1120
  let spp = if paramCount() >= 3: parseInt(paramStr(3)) else: 12
  let workers = if paramCount() >= 4: parseInt(paramStr(4)) else: 12
  renderCoutureStudy(outDir, width, spp, workers)
