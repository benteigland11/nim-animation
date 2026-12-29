## Parisian Golden-Hour Atelier & Fireplace Salon — Built in ~55 Lines With `sculpt/room_dsl`!
##
## Proves that our 35mm photographic Romantic architecture style now drops effortlessly into
## ANY brand-new scene via three declarative primitives:
##   1. `architecturalRoom` (12 lines -> 360° enclosed coffered salon, open French windows,
##      distant sunlit street bokeh, walnut boiserie, gilded mirror, carved marble fireplace & chandelier!)
##   2. `env.applyCinemaLook(clGoldenHourAtelier, wsLeft)` (1 line -> calibrated golden-hour sun & optics!)
##   3. `dressCafeTable` + `dressSalonAlcove` (2 lines -> lived-in askew chairs, cafecraft & backlit flowers!)
import std/[os, math, monotimes, times, strutils]
import ../../src/sculpt/[environment, room_dsl]
from ../../src/sculpt/denoise import cinematic

architecturalRoom parisianAtelierRoom:
  style = baroqueMuseumStyle()
  size = (7.6.m, 9.2.m, 4.5.m)
  ceiling = ckCoffered
  chandelier = true
  floor = fkInlaidMarble
  tileSize = 0.60.m
  seed = 1892'u32
  wall left:  frenchArchWindows(count = 2, drapes = true, streetBackdrop = true)
  wall back:  walnutBoiserie(mirror = true, sconces = true)
  wall right: fireplaceMantel(sconces = true)
  wall rear:  enclosedPlaster()

environment pub parisianAtelierEnv:
  params:
    seed: uint32 = 1892'u32

  climate:
    # Overridden in 1 line below by `env.applyCinemaLook(clGoldenHourAtelier, wsLeft)`!
    exposure = 0.84

  marks:
    salonAnchor:
      at = worldPoint(0.25, 1.32, -0.55)
      facing = worldDirection(0, 0, 1)
    tableSpot:
      at = worldPoint(-0.45, 0.84, 0.55)
      facing = worldDirection(0, 0, 1)

  # Practical warm interior fill motivated solely by the chandelier + glowing hearth!
  lights:
    point "chandelierGlow":
      at = worldPoint(0.0, 3.05, 0.0)
      power = vec3(38.0, 22.0, 9.0)
      radius = 0.35
    point "hearthEmbers":
      at = worldPoint(3.15, 0.48, 0.0)
      power = vec3(28.0, 12.0, 3.8)
      radius = 0.25

  setups:
    atelierHero:
      eye = worldPoint(-1.85, 1.48, 3.55)
      aim = salonAnchor
      aimOffset = vec3(0.45, 0.08, -0.15)
      focus = salonAnchor
      mm = 30.0
      stop = 4.0
      duration = 1.0

    salonVignette:
      eye = worldPoint(0.88, 1.12, 1.85)
      aim = tableSpot
      aimOffset = vec3(-0.08, 0.02, -0.05)
      focus = tableSpot
      mm = 46.0
      stop = 2.8
      duration = 1.0

  static:
    let st = baroqueMuseumStyle()
    # 1. Entire 360°-enclosed Golden-Hour Coffered Parisian Salon in ONE call!
    art.parisianAtelierRoom(rootMount.child("atelier", moveBy(0'f32, 0'f32, 0'f32)))
    # 2. Lived-in café table + askew chairs + cafecraft service + backlit flowers in ONE call!
    art.dressCafeTable(rootMount.child("hero_table", moveBy(-0.45'f32, 0'f32, 0.55'f32) * yaw(radians(-0.20'f32))),
                       st, seed = params.seed, chairs = 2, hasFlowers = true, darkMarbleTop = true)
    # 3. Curated salon alcove pedestal + Cloisonné Enamel-Bronze Urn in ONE call!
    art.dressSalonAlcove(rootMount.child("corner_urn", moveBy(-2.45'f32, 0'f32, -3.55'f32)),
                         st, cloisonneEnamelBronze(), seed = params.seed + 7'u32)
    # 4. Velvet gallery bench angled naturally toward the marble fireplace!
    art.addCarvedGalleryBench(rootMount.child("hearth_bench", moveBy(1.75'f32, 0'f32, -0.35'f32) * yaw(radians(-1.38'f32))),
                              width = 1.42'f32, depth = 0.54'f32, seatH = 0.46'f32,
                              woodFinish = burledFrenchWalnut(), upholsteryFinish = crimsonSilkVelvet(),
                              brassFinish = gildedAntiqueBoleGold())

when isMainModule:
  let outDir = if paramCount() >= 1: paramStr(1) else: "build/parisian_atelier"
  let width = if paramCount() >= 2: parseInt(paramStr(2)) else: 1120
  let spp = if paramCount() >= 3: parseInt(paramStr(3)) else: 12
  let workers = if paramCount() >= 4: parseInt(paramStr(4)) else: 12
  createDir(outDir)
  let cfg = take(width = width, samples = spp, workers = workers, slices = 1).cinematic

  let t0 = getMonoTime()
  let env = parisianAtelierEnv()
  # One-line director lookdev preset: golden-hour sun streaming through the left French windows!
  env.applyCinemaLook(clGoldenHourAtelier, wsLeft)
  echo "Built Parisian Atelier Salon in ", inMilliseconds(getMonoTime() - t0), " ms | pieces: ", env.staticPieces.len
  for setup in [ParisianAtelierEnvSetup.atelierHero,
                ParisianAtelierEnvSetup.salonVignette]:
    let ts = getMonoTime()
    let rf = expose(env.setupComposition(setup), 0, cfg)
    writeFrame(rf, outDir / $setup)
    echo "Rendered ", $setup, " -> ", outDir / ($setup & ".ppm"),
         " (", rf.faces, " tris, ", inMilliseconds(getMonoTime() - ts), " ms)"
