## Composed-Primitives Proof: Zero Custom Assemblies, Pure Orthogonal Composition
##
## Builds brand-new museum architecture & brand-new cross-pollinated materials purely by
## composing our orthogonal primitives (`addPanelFrame`, `stampAlong`, `stampRing`,
## `stampArch`, `addMasonryField`, `addCofferedCeiling`, and layered `craftMaterial`):
##
##   1. Coffered Baroque Walnut & Gilded-Rosette Ceiling (`addCofferedCeiling` -> `addPanelFrame`)
##   2. Carved Burled-Walnut Baroque Credenza Cabinet built in ~20 lines from `addPanelFrame`
##      + `stampAlong` + swept `moulding` cornice + gilded rosettes
##   3. Twin Arched Stone Gallery Wall built in 1 call to `addMasonryField` + `stampArch`
##   4. Brand-new cross-pollinated orthogonal `craftMaterial`s:
##      - `cloisonneEnamelBronze` (castMetal + hammerPeen + kilnCraze + glazeBreak + verdigris)
##      - `mossyGardenMarble`     (veinedMarble + chiselPits + sulfurSoot + lichenMoss)
##      - `gildedAntiqueBoleGold` (castMetal + boleWear + sulfurSoot)
import std/[os, math, monotimes, times, strutils]
import ../../src/sculpt/[environment, craft, ornament_ops, craft_materials]
from ../../src/sculpt/denoise import denoise

environment pub primitivesShowcaseEnv:
  params:
    seed: uint32 = 1900'u32

  climate:
    sunDir = unit(vec3(-0.72, 0.38, 0.58))
    sunColor = vec3(2.4, 1.9, 1.3)
    sunDiameter = 1.0
    sunKelvin = 4500.0
    spectral = true
    entropyRadius = 0.08
    skyHorizon = vec3(0.10, 0.12, 0.16)
    skyZenith = vec3(0.04, 0.06, 0.10)
    ambient = vec3(0.04, 0.048, 0.062)
    exposure = 0.88
    film = fmAgXPunchy
    bounces = 4
    bloom = 0.05
    halation = 0.035
    grain = 0.008
    vignette = 0.20

  marks:
    cabinetCenter:
      at = worldPoint(0.0, 1.62, -0.15)
      facing = worldDirection(0, 0, 1)
    urnMacro:
      at = worldPoint(0.0, 1.42, -0.14)
      facing = worldDirection(0, 0, 1)

  lights:
    spot "galleryWindow":
      at = worldPoint(-3.4, 2.75, 3.3)
      aim = worldPoint(0.0, 1.38, -0.15)
      power = vec3(195.0, 162.0, 122.0)
      angle = 44.0
      softness = 0.42
      radius = 0.55
    point "ceilingBounce":
      at = worldPoint(-1.75, 2.42, 2.65)
      power = vec3(34.0, 28.0, 20.0)
      radius = 0.85
    point "coolFill":
      at = worldPoint(3.0, 1.9, 3.0)
      power = vec3(16.0, 20.0, 28.0)
      radius = 0.90

  setups:
    composedGallery:
      # Shows Coffered Ceiling + Multi-Opening Chiseled Masonry Wall + Stained-Glass Arches +
      # Carved Credenza Cabinet + Cloisonne & Mossy Marble Urns + Gilded Bole Framed Mirror!
      eye = worldPoint(0.42, 1.56, 4.45)
      aim = cabinetCenter
      aimOffset = vec3(-0.04, 0.22, 0.0)
      focus = cabinetCenter
      mm = 22.0
      stop = 5.6
      duration = 1.0

    crossMaterialMacro:
      # Tight 40mm macro framing BOTH full urns side by side atop burled walnut & Carrara marble:
      # Cloisonne Enamel-Bronze (left) & Mossy Garden Veined Marble (right)!
      eye = worldPoint(0.0, 1.50, 2.02)
      aim = urnMacro
      aimOffset = vec3(0.0, 0.02, 0.0)
      focus = urnMacro
      mm = 38.0
      stop = 4.8
      duration = 1.0

  static:
    let walnut = burledFrenchWalnut()
    let gold = gildedAntiqueBoleGold()
    let cloisonne = cloisonneEnamelBronze()
    let mossy = mossyGardenMarble()
    let stone = craftCarvedTrim()
    let mortar = craftDarkMortar()
    let glass = cathedralJewelGlass()
    let pal = makeCraftPalette(baroqueMuseumStyle())

    # 1. Floor, Enclosed Return Walls & Coffered Baroque Ceiling (1 call to `addCofferedCeiling`!)
    art.put(rootMount, "floor", blockMesh(vec3(8.0, 0.12, 7.6)), pal.marble, moveBy(0'f32, -0.06'f32, 2.2'f32))
    art.put(rootMount, "left_return_wall", blockMesh(vec3(0.18, 3.25, 6.4)), pal.plaster, moveBy(-3.22'f32, 1.625'f32, 2.2'f32))
    art.put(rootMount, "right_return_wall", blockMesh(vec3(0.18, 3.25, 6.4)), pal.plaster, moveBy(3.22'f32, 1.625'f32, 2.2'f32))
    art.addCofferedCeiling(rootMount.child("coffered_ceiling", moveBy(0'f32, 3.04'f32, 1.95'f32)),
                           width = 6.4'f32, depth = 5.0'f32, cols = 4, rows = 3,
                           beamFinish = walnut, panelFinish = pal.plaster, rosetteFinish = gold)

    # 2. Twin-Arch Chiseled Stone Wall (1 call to `addMasonryField` + `stampArch`!)
    let wallSite = rootMount.child("arcade_wall", moveBy(0'f32, 0'f32, -0.55'f32))
    let ops = [
      WallOpening(kind: woSemicircularArch, centerX: -1.65'f32, sillY: 0.72'f32, springY: 2.05'f32, width: 1.05'f32, archRise: 0.50'f32),
      WallOpening(kind: woSemicircularArch, centerX:  1.65'f32, sillY: 0.72'f32, springY: 2.05'f32, width: 1.05'f32, archRise: 0.50'f32)
    ]
    art.addMasonryField(wallSite, width = 6.4'f32, height = 3.25'f32, wallDepth = 0.42'f32,
                        courseH = 0.34'f32, blockW = 0.64'f32, mortarGap = 0.011'f32,
                        openings = ops, stoneFinish = stone, mortarFinish = mortar,
                        chipAmp = 0.0028'f32, subdivSteps = 2, seed = params.seed, emitBacking = false)
    art.put(wallSite, "mortar_wall_core", blockMesh(vec3(6.4'f32, 3.25'f32, 0.32'f32)), mortar, moveBy(0'f32, 1.625'f32, -0.27'f32))
    let archRos = carvedRosetteMesh(0.036'f32, 0.018'f32, 16)
    for idx, ox in [-1.65'f32, 1.65'f32]:
      let aSite = wallSite.child("arch_" & $idx, moveBy(ox, 2.05'f32, 0.01'f32))
      art.put(aSite, "stained", blockMesh(vec3(1.08'f32, 1.88'f32, 0.02'f32)), glass, moveBy(0'f32, -0.40'f32, -0.08'f32))
      art.put(aSite, "sill", chiseledStoneBlock(vec3(1.24'f32, 0.075'f32, 0.16'f32), 0.010'f32, 0.0020'f32, 2, 211'u32 + uint32(idx)),
              stone, moveBy(0'f32, -1.36'f32, 0.03'f32))
      art.put(aSite, "hood", sweepArchMesh(archivoltProfile(), 1.18'f32, 0.56'f32, akSemicircular, 24), stone)
      art.stampArch(aSite, "arch_ros", 1.28'f32, 0.62'f32, akSemicircular, pitch = 0.16'f32, zOffset = 0.06'f32,
                    emit = proc(a: var Sculpture, slot: Mount, f: StampFrame) =
                      a.put(slot, "r", archRos, gold))

    # 3. Carved Burled-Walnut Baroque Credenza Cabinet (Built Purely From `addPanelFrame` + `stampAlong` + `moulding`!)
    let cabW = 1.92'f32; let cabH = 0.98'f32; let cabD = 0.56'f32
    let cabSite = rootMount.child("credenza", moveBy(0'f32, 0'f32, -0.18'f32))
    art.put(cabSite, "carcass", blockMesh(vec3(cabW - 0.04'f32, cabH - 0.14'f32, cabD), metres(0.008'f32), 2),
            walnut, moveBy(0'f32, 0.14'f32 + (cabH - 0.14'f32) * 0.5'f32, 0'f32))
    # Swept plinth & crowning marble top slab
    let basePath = [vec3(-cabW * 0.5'f32, 0.04'f32, -cabD * 0.5'f32), vec3(-cabW * 0.5'f32, 0.04'f32, cabD * 0.5'f32),
                    vec3( cabW * 0.5'f32, 0.04'f32,  cabD * 0.5'f32), vec3( cabW * 0.5'f32, 0.04'f32, -cabD * 0.5'f32)]
    art.put(cabSite, "plinth", sweepMouldingMesh(plinthCapProfile(), basePath), walnut)
    art.put(cabSite, "marble_top", chiseledStoneBlock(vec3(cabW + 0.08'f32, 0.055'f32, cabD + 0.08'f32), 0.010'f32, 0.0015'f32, 2, 77'u32),
            pal.marble, moveBy(0'f32, cabH + 0.028'f32, 0'f32))
    # 3 Carved Cabinet Doors via `addPanelFrame` + gilded dentil/rosette frieze via `stampAlong`!
    for d in 0..<3:
      let dx = (float32(d) - 1.0'f32) * 0.60'f32
      var doorP = initPanelFrame(0.54'f32, 0.66'f32, walnut, walnut, gold, bolectionProfile())
      doorP.cornerRosettes = true; doorP.rosetteRadius = 0.026'f32
      doorP.frameInset = 0.04'f32; doorP.zOffset = 0.008'f32
      art.addPanelFrame(cabSite.child("door_" & $d, moveBy(dx, 0.18'f32, cabD * 0.5'f32)), doorP)
    art.stampAlong(cabSite, "frieze_ros", vec3(-cabW * 0.44'f32, cabH - 0.055'f32, cabD * 0.5'f32 + 0.012'f32),
                   vec3(cabW * 0.44'f32, cabH - 0.055'f32, cabD * 0.5'f32 + 0.012'f32), pitch = 0.16'f32,
                   emit = proc(a: var Sculpture, slot: Mount, f: StampFrame) =
                     a.put(slot, "r", archRos, gold, stretch(0.75'f32, 0.75'f32, 0.75'f32)))

    # 4. Over-Cabinet Gilded Antique-Bole Mirror via `addPanelFrame`!
    var mirP = initPanelFrame(1.08'f32, 1.32'f32, gold, pal.mirror, gold, bolectionProfile())
    mirP.raisedCore = false; mirP.coreDepth = 0.016'f32
    mirP.cornerRosettes = true; mirP.rosetteRadius = 0.044'f32
    mirP.crestShell = true; mirP.crestVolutes = true; mirP.crestAcanthus = true; mirP.crestScale = 0.92'f32
    art.addPanelFrame(rootMount.child("bole_mirror", moveBy(0'f32, cabH + 0.16'f32, -0.52'f32)), mirP)

    # 5. Hero Sculptural Vessels Showcasing the Brand-New Cross-Pollinated Orthogonal Materials!
    # LEFT: Cloisonne Hammered Bronze + Crazed Cobalt Enamel + Verdigris!
    art.addBaroqueUrn(rootMount.child("cloisonne_urn", moveBy(-0.56'f32, cabH + 0.055'f32, -0.14'f32) * yaw(radians(0.28'f32))),
                      height = 0.66'f32, bodyFinish = cloisonne, trimFinish = gold)
    # RIGHT: Mossy Garden Verde Alpi Marble (Chisel Pits + Sulfur Soot + Crevice Moss)!
    art.addBaroqueUrn(rootMount.child("mossy_marble_urn", moveBy(0.56'f32, cabH + 0.055'f32, -0.14'f32) * yaw(radians(-0.28'f32))),
                      height = 0.66'f32, bodyFinish = mossy, trimFinish = gold)

proc oidnFinish(img: var Image, g: Guides) =
  denoise(img, g)

when isMainModule:
  let outDir = if paramCount() >= 1: paramStr(1) else: "build/primitives_showcase"
  let width = if paramCount() >= 2: parseInt(paramStr(2)) else: 1120
  let spp = if paramCount() >= 3: parseInt(paramStr(3)) else: 32
  let workers = if paramCount() >= 4: parseInt(paramStr(4)) else: 12
  createDir(outDir)
  let cfg = take(width = width, samples = spp, workers = workers, slices = 1)

  let t0 = getMonoTime()
  let env = primitivesShowcaseEnv()
  echo "Built Composed-Primitives Showcase in ", inMilliseconds(getMonoTime() - t0), " ms | pieces: ", env.staticPieces.len
  for setup in [PrimitivesShowcaseEnvSetup.composedGallery,
                PrimitivesShowcaseEnvSetup.crossMaterialMacro]:
    let ts = getMonoTime()
    let rf = expose(env.setupComposition(setup), 0, cfg, finish = oidnFinish)
    writeFrame(rf, outDir / $setup)
    echo "Rendered ", $setup, " -> ", outDir / ($setup & ".ppm"),
         " (", rf.faces, " tris, ", inMilliseconds(getMonoTime() - ts), " ms)"
