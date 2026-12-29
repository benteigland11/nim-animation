## Museum Material & Craft Gallery Showcase
##
## Showcases all 10 `craftMaterial` physical archetypes on bespoke sculptural museum pieces
## (zero plain primitive spheres!) in a sunlit Beaux-Arts gallery alcove:
##   1. Monumental Verdigris Bronze Baroque Urn (`rodinVerdigrisBronze`) atop a fluted
##      Verde Alpi Serpentine Marble Pedestal (`verdeAlpiMarble` + `craftGildedBronze`)
##   2. Emerald Tin-Glazed Majolica Corinthian Capital (`emeraldMajolicaGlaze`) breaking
##      warm terracotta clay along every carved acanthus leaf tip & volute rim
##   3. Imperial Red Porphyry Tablet (`imperialRedPorphyry`) framing a peened Hammered
##      Repousse Copper Baroque Scallop Shell (`hammeredRepousseCopper`)
##   4. Cobalt Delft Majolica Urn (`cobaltDelftMajolica`)
##   5. Draped Jacquard Royal Gold-on-Navy Silk Damask Tablecloth (`royalGoldDamask`)
##   6. Carved Burled French Walnut Cabriole Gallery Bench (`burledFrenchWalnut`) with
##      3D Diamond-Tufted Crimson Silk Velvet Cushion (`crimsonSilkVelvet`)
##   7. Hand-Rubbed Tufted Oxblood Chesterfield Leather Footstool (`tuftedOxbloodLeather`)
##   8. Cathedral Leaded Stained-Glass Arched Gallery Window (`cathedralJewelGlass`)
##   9. Checkered Nero Marquina & Statuario Veined Marble Gallery Floor
import std/[os, math, monotimes, times, strutils]
import ../../src/sculpt/[environment, craft, craft_materials]
from ../../src/sculpt/denoise import denoise

# Demonstrate custom `craftMaterial` right in the showcase file!
craftMaterial galleryAntiqueBrass:
  archetype = maVerdigrisBronze
  baseColor = vec3(0.56, 0.42, 0.17)
  patinaColor = vec3(0.14, 0.30, 0.24)
  wearColor = vec3(0.90, 0.74, 0.34)
  age = 0.58
  patina = 0.48
  seed = 1411'u32

## Checkered museum gallery floor alternating honed Nero Marquina & Statuario marble tiles
material museumCheckerMarble:
  stationary
  base:
    albedo = vec3(0.65, 0.63, 0.59)
    roughness = 0.16
    metal = 0.0
    coat = 0.72
    coatRoughness = 0.06
  field:
    let w = world
    let tx = floor((w[0] + w[2]) / 0.72'f32)
    let tz = floor((w[0] - w[2]) / 0.72'f32)
    let fx = (w[0] + w[2]) / 0.72'f32 - tx
    let fz = (w[0] - w[2]) / 0.72'f32 - tz
    let seam = 1.0'f32 - smoothstep(0.008'f32, 0.022'f32, min(fx, 1.0'f32 - fx)) *
                         smoothstep(0.008'f32, 0.022'f32, min(fz, 1.0'f32 - fz))
    let drift = fbm3(w * 2.6'f32, 2, seed = 4101'u32)
    let vein = smoothstep(0.76'f32, 0.95'f32, ridged3(vec3(w[0] * 3.0'f32 + drift * 1.4'f32, 0.2'f32, w[2] * 3.0'f32 - drift * 1.2'f32), 2, seed = 4157'u32))
  relief(eps = 0.0008'f32):
    -seam * 0.00075'f32 - vein * 0.00018'f32
  surface:
    let checker = abs((tx + tz) - 2.0'f32 * floor((tx + tz) * 0.5'f32))
    let darkTile = lerp(vec3(0.032, 0.035, 0.040), vec3(0.78, 0.76, 0.70), vein * 0.65'f32)
    let lightTile = lerp(vec3(0.76, 0.73, 0.67), vec3(0.36, 0.35, 0.33), vein * 0.58'f32)
    var col = lerp(darkTile, lightTile, checker)
    col = lerp(col, vec3(0.14, 0.135, 0.125), seam * 0.85'f32)
    albedo = col
    roughness = clamp(0.14'f32 + seam * 0.52'f32 + vein * 0.08'f32, 0.10'f32, 0.76'f32)
    coat = clamp(0.76'f32 * (1.0'f32 - seam * 0.88'f32), 0.05'f32, 0.78'f32)

proc addDrapedDamaskTablecloth(art: var Sculpture, site: Mount,
                               width, depth, dropH: float32,
                               clothMat: Finish) =
  ## Softly draped Jacquard damask gallery exhibition cloth cascading over the table edges
  ## with natural corner gathers and undulating folds!
  let hw = width * 0.5'f32
  let hd = depth * 0.5'f32
  # Flat top cloth surface with gentle woven settle
  let topPatch = patch(28, 18, proc(u, v: float32): Point[Local] =
    let x = (u - 0.5'f32) * width
    let z = (v - 0.5'f32) * depth
    let ripple = 0.004'f32 * sin(u * 12.0'f32) * cos(v * 9.0'f32)
    localPoint(x, ripple, z))
  art.put(site, "cloth_top", topPatch, clothMat)

  # Front cascading drape skirt with undulating soft pleat folds!
  let frontDrape = patch(48, 18, proc(u, v: float32): Point[Local] =
    let s = (u - 0.5'f32) * 2.0'f32
    let x = s * hw * (1.0'f32 + 0.04'f32 * v)
    let y = -v * dropH
    let pleats = (0.028'f32 * sin(u * float32(PI) * 9.0'f32) + 0.014'f32 * sin(u * float32(PI) * 17.0'f32)) * pow(v, 0.85'f32)
    let cornerFlare = 0.032'f32 * pow(abs(s), 2.4'f32) * v
    localPoint(x, y, hd + 0.010'f32 + pleats + cornerFlare))
  art.put(site, "cloth_front", frontDrape, clothMat)

  # Side drapes
  for sIdx, sgn in [-1'f32, 1'f32]:
    let sideDrape = patch(24, 16, proc(u, v: float32): Point[Local] =
      let s = (u - 0.5'f32) * 2.0'f32
      let z = s * hd * (1.0'f32 + 0.04'f32 * v)
      let y = -v * dropH
      let pleats = 0.024'f32 * sin(u * float32(PI) * 7.0'f32) * pow(v, 0.85'f32)
      localPoint(sgn * (hw + 0.010'f32 + pleats), y, z))
    art.put(site, "cloth_side_" & $sIdx, sideDrape, clothMat)

environment pub materialGalleryEnv:
  params:
    seed: uint32 = 1894'u32

  climate:
    sunDir = unit(vec3(-0.74, 0.42, 0.52))
    sunColor = vec3(2.2, 1.7, 1.2)
    sunDiameter = 1.0
    sunKelvin = 4550.0
    spectral = true
    entropyRadius = 0.075
    skyHorizon = vec3(0.10, 0.12, 0.16)
    skyZenith = vec3(0.05, 0.07, 0.11)
    ambient = vec3(0.035, 0.042, 0.055)
    exposure = 0.76
    film = fmAgXPunchy
    bounces = 4
    bloom = 0.05
    halation = 0.035
    grain = 0.008
    vignette = 0.22

  marks:
    galleryCenter:
      at = worldPoint(0.0, 1.05, 0.15)
      facing = worldDirection(0, 0, 1)
    vesselsHero:
      at = worldPoint(-0.55, 1.24, 0.05)
      facing = worldDirection(0, 0, 1)
    benchHero:
      at = worldPoint(0.95, 0.46, 0.85)
      facing = worldDirection(0, 0, 1)

  lights:
    # Tall raking gallery clerestory window light: dramatic Louvre chiaroscuro without overexposure!
    spot "galleryKeySun":
      at = worldPoint(-3.8, 3.1, 2.8)
      aim = worldPoint(0.15, 0.95, 0.10)
      power = vec3(155.0, 126.0, 94.0)
      angle = 38.0
      softness = 0.36
      radius = 0.52
    # Warm museum spotlight highlighting the verdigris bronze urn, majolica capital & copper shell!
    spot "museumAccent":
      at = worldPoint(1.2, 3.45, 2.1)
      aim = worldPoint(-0.45, 1.15, 0.0)
      power = vec3(68.0, 52.0, 36.0)
      angle = 34.0
      softness = 0.50
      radius = 0.35
    # Cool sky fill from right gallery corridor for rich specular reflections on marble & bronze
    point "coolGalleryFill":
      at = worldPoint(3.4, 2.4, 2.9)
      power = vec3(14.0, 18.0, 26.0)
      radius = 0.95

  setups:
    galleryWide:
      # Complete museum gallery showcase: all 10 material archetypes in one curated composition!
      eye = worldPoint(0.35, 1.48, 3.85)
      aim = galleryCenter
      aimOffset = vec3(0.0, 0.06, 0.0)
      focus = galleryCenter
      mm = 30.0
      stop = 5.6
      duration = 1.0

    bronzeAndMajolicaMacro:
      # Tight 55mm museum macro: Rodin verdigris bronze urn + Verde Alpi marble column +
      # Emerald glazed majolica Corinthian capital + Red Porphyry & hammered repousse copper shell!
      eye = worldPoint(-0.22, 1.44, 1.88)
      aim = vesselsHero
      aimOffset = vec3(0.24, -0.02, 0.0)
      focus = vesselsHero
      mm = 46.0
      stop = 4.5
      duration = 1.0

    velvetWoodLeatherMacro:
      # Tight 50mm material study: Burled French walnut cabriole bench + diamond-tufted crimson silk velvet +
      # pulled-up oxblood Chesterfield leather footstool + draped Jacquard gold-on-navy silk damask!
      eye = worldPoint(1.55, 1.12, 2.28)
      aim = benchHero
      aimOffset = vec3(-0.28, 0.06, -0.15)
      focus = benchHero
      mm = 45.0
      stop = 4.0
      duration = 1.0

  static:
    let style = baroqueMuseumStyle()
    let bronzeMat = rodinVerdigrisBronze()
    let copperMat = hammeredRepousseCopper()
    let majolicaMat = emeraldMajolicaGlaze()
    let cobaltMat = cobaltDelftMajolica()
    let verdeMat = verdeAlpiMarble()
    let porphyryMat = imperialRedPorphyry()
    let walnutMat = burledFrenchWalnut()
    let velvetMat = crimsonSilkVelvet()
    let damaskMat = royalGoldDamask()
    let leatherMat = tuftedOxbloodLeather()
    let stainedMat = cathedralJewelGlass()
    let ormoluMat = craftGildedBronze()
    let brassMat = galleryAntiqueBrass()

    # 1. Checkered Nero Marquina & Statuario Veined Marble Floor + Salon Boiserie Back Wall
    art.put(rootMount, "checker_floor", blockMesh(vec3(9.0, 0.14, 8.0)), museumCheckerMarble(),
            moveBy(0'f32, -0.07'f32, 2.2'f32))
    art.put(rootMount, "ceiling", blockMesh(vec3(9.0, 0.14, 8.0)), craftCarvedTrim(),
            moveBy(0'f32, 3.92'f32, 2.2'f32))
    art.addStyledSalonWall(rootMount.child("gallery_wall", moveBy(0'f32, 0'f32, -1.15'f32)), 7.4'f32, 3.85'f32, 4, style)

    # 2. Cathedral Leaded Stained-Glass Arched Gallery Window recessed in back center wall!
    let winSite = rootMount.child("stained_window", moveBy(0.0'f32, 1.38'f32, -1.04'f32))
    let winW = 1.48'f32; let winH = 1.35'f32; let winRise = 0.62'f32
    art.put(winSite, "stained_pane", blockMesh(vec3(winW, winH + winRise, 0.025'f32)), stainedMat,
            moveBy(0'f32, (winH + winRise) * 0.5'f32, 0'f32))
    art.put(winSite, "win_frame_L", blockMesh(vec3(0.08'f32, winH, 0.12'f32), metres(0.008'f32), 2), walnutMat, moveBy(-winW * 0.5'f32, winH * 0.5'f32, 0.04'f32))
    art.put(winSite, "win_frame_R", blockMesh(vec3(0.08'f32, winH, 0.12'f32), metres(0.008'f32), 2), walnutMat, moveBy( winW * 0.5'f32, winH * 0.5'f32, 0.04'f32))
    art.put(winSite, "win_sill", sweepMouldingMesh(windowSillProfile(), [vec3(-winW * 0.56'f32, -0.08'f32, 0.02'f32), vec3(winW * 0.56'f32, -0.08'f32, 0.02'f32)]), craftCarvedTrim())
    art.put(winSite, "win_arch", sweepArchMesh(archivoltProfile(), winW + 0.12'f32, winRise + 0.06'f32, akSemicircular, 28),
            craftCarvedTrim(), moveBy(0'f32, winH, 0.04'f32))
    art.addWroughtIronArchGrille(winSite.child("win_iron", moveBy(0'f32, winH, 0.06'f32)),
                                 winW - 0.04'f32, winRise - 0.02'f32, craftForgedIron(), ormoluMat)

    # 3. LEFT HERO: Fluted Verde Alpi Serpentine Marble Pedestal Column + Rodin Verdigris Bronze Baroque Urn!
    let pedSite = rootMount.child("verde_pedestal", moveBy(-1.18'f32, 0.0'f32, 0.12'f32))
    art.put(pedSite, "ped_plinth", chiseledStoneBlock(vec3(0.46'f32, 0.14'f32, 0.46'f32), 0.010'f32, 0.002'f32, 2, 11'u32),
            verdeMat, moveBy(0'f32, 0.07'f32, 0'f32))
    art.put(pedSite, "ped_ormolu_base", turnedBalusterMesh(pilasterBaseProfile(), 32), ormoluMat,
            moveBy(0'f32, 0.14'f32, 0'f32) * stretch(1.18'f32, 0.65'f32, 1.18'f32))
    art.put(pedSite, "ped_shaft", flutedColumnMesh(0.70'f32, 0.165'f32, 0.155'f32, 18, 0.011'f32, 0.024'f32, 56),
            verdeMat, moveBy(0'f32, 0.28'f32, 0'f32))
    art.addBeadAndReelRing(pedSite.child("ped_collar", moveBy(0'f32, 0.96'f32, 0'f32)), 0.162'f32, 0.012'f32, 20, ormoluMat)
    art.put(pedSite, "ped_cap", chiseledStoneBlock(vec3(0.44'f32, 0.075'f32, 0.44'f32), 0.009'f32, 0.002'f32, 2, 23'u32),
            verdeMat, moveBy(0'f32, 1.015'f32, 0'f32))
    # Monumental Rodin Verdigris Bronze Baroque Urn with gilded bronze handles & collar!
    art.addBaroqueUrn(pedSite.child("bronze_urn", moveBy(0'f32, 1.052'f32, 0'f32) * yaw(radians(0.28'f32))),
                      height = 0.72'f32, bodyFinish = bronzeMat, trimFinish = brassMat)

    # 4. CENTER HERO TABLE: Draped in Jacquard Royal Gold-on-Navy Silk Damask!
    let tblY = 0.84'f32
    let tblSite = rootMount.child("gallery_table", moveBy(0.0'f32, tblY, -0.08'f32))
    art.put(tblSite, "table_slab", blockMesh(vec3(1.56'f32, 0.055'f32, 0.82'f32), metres(0.010'f32), 2), walnutMat, moveBy(0'f32, -0.028'f32, 0'f32))
    art.addDrapedDamaskTablecloth(tblSite.child("damask", moveBy(0'f32, 0.006'f32, 0'f32)), 1.58'f32, 0.84'f32, 0.62'f32, damaskMat)
    # Four carved walnut table legs seated cleanly UNDER the table slab (zero poke-through!)
    let tblLeg = turnedBalusterMesh(classicBalusterProfile(), 20)
    for li, pt in [(-0.68'f32, 0.34'f32), (0.68'f32, 0.34'f32), (-0.68'f32, -0.34'f32), (0.68'f32, -0.34'f32)]:
      art.put(tblSite, "tbl_leg_" & $li, tblLeg, walnutMat, moveBy(pt[0], -tblY, pt[1]) * stretch(0.65'f32, (tblY - 0.06'f32) / 0.45'f32, 0.65'f32))

    # 4a. Emerald Tin-Glazed Majolica Corinthian Capital Study (Center-Left on Table!)
    let majSite = tblSite.child("majolica_capital", moveBy(-0.44'f32, 0.012'f32, 0.08'f32) * yaw(radians(0.35'f32)))
    art.put(majSite, "plinth", blockMesh(vec3(0.32'f32, 0.05'f32, 0.32'f32), metres(0.007'f32), 2), walnutMat, moveBy(0'f32, 0.025'f32, 0'f32))
    art.put(majSite, "neck", flutedColumnMesh(0.14'f32, 0.115'f32, 0.112'f32, 16, 0.009'f32, 0.0'f32, 48), majolicaMat, moveBy(0'f32, 0.05'f32, 0'f32))
    art.addCorinthianCapital(majSite.child("cap", moveBy(0'f32, 0.185'f32, 0'f32)), shaftRadius = 0.112'f32, height = 0.38'f32, finish = majolicaMat)

    # 4b. Imperial Red Porphyry Tablet & Peened Hammered Repousse Copper Baroque Scallop Relief (Center-Back on Table!)
    let porSite = tblSite.child("porphyry_copper", moveBy(0.12'f32, 0.012'f32, -0.08'f32) * yaw(radians(-0.18'f32)) * pitch(radians(-0.16'f32)))
    art.put(porSite, "porphyry_plaque",
            chiseledStoneBlock(vec3(0.46'f32, 0.56'f32, 0.075'f32), 0.014'f32, 0.0022'f32, 3, 55'u32),
            porphyryMat, moveBy(0'f32, 0.28'f32, 0'f32))
    art.put(porSite, "copper_shell", scallopShellMesh(0.185'f32, 0.068'f32, 11, 44, 14), copperMat,
            moveBy(0'f32, 0.29'f32, 0.042'f32))
    let cVol = ionicVoluteMesh(0.075'f32, 0.028'f32, 2.0'f32, 36)
    for sIdx, sgn in [-1'f32, 1'f32]:
      art.put(porSite, "copper_vol_" & $sIdx, cVol, copperMat,
              moveBy(sgn * 0.145'f32, 0.15'f32, 0.048'f32) * stretch(sgn, 1'f32, 1'f32))
    art.put(porSite, "porphyry_frame_ring", torus(0.195'f32, 0.016'f32, 32, 10), ormoluMat,
            moveBy(0'f32, 0.29'f32, 0.038'f32) * pitch(radians(float32(PI) * 0.5'f32)) * stretch(1.05'f32, 1.0'f32, 1.18'f32))

    # 4c. Cobalt Delft Majolica Baroque Urn (Right on Table!)
    art.addBaroqueUrn(tblSite.child("cobalt_urn", moveBy(0.56'f32, 0.012'f32, 0.12'f32) * yaw(radians(-0.32'f32))),
                      height = 0.46'f32, bodyFinish = cobaltMat, trimFinish = ormoluMat)

    # 5. FOREGROUND RIGHT: Carved Burled French Walnut Cabriole Gallery Bench + Diamond-Tufted Crimson Silk Velvet!
    art.addCarvedGalleryBench(
      rootMount.child("velvet_bench", moveBy(1.12'f32, 0.0'f32, 0.86'f32) * yaw(radians(-0.48'f32))),
      width = 1.24'f32, depth = 0.56'f32, seatH = 0.44'f32,
      woodFinish = walnutMat, upholsteryFinish = velvetMat, brassFinish = ormoluMat
    )

    # 6. FOREGROUND CENTER-RIGHT: Hand-Rubbed Tufted Oxblood Chesterfield Leather Footstool!
    let stoolSite = rootMount.child("leather_stool", moveBy(0.32'f32, 0.0'f32, 1.22'f32) * yaw(radians(-0.22'f32)))
    art.addCarvedGalleryBench(
      stoolSite, width = 0.62'f32, depth = 0.48'f32, seatH = 0.30'f32,
      woodFinish = walnutMat, upholsteryFinish = leatherMat, brassFinish = brassMat
    )

proc oidnFinish(img: var Image, g: Guides) =
  denoise(img, g)

when isMainModule:
  let outDir = if paramCount() >= 1: paramStr(1) else: "build/material_gallery"
  let width = if paramCount() >= 2: parseInt(paramStr(2)) else: 1120
  let spp = if paramCount() >= 3: parseInt(paramStr(3)) else: 32
  let workers = if paramCount() >= 4: parseInt(paramStr(4)) else: 12
  createDir(outDir)
  let cfg = take(width = width, samples = spp, workers = workers, slices = 1)

  let t0 = getMonoTime()
  let env = materialGalleryEnv()
  echo "Built Museum Material Gallery in ", inMilliseconds(getMonoTime() - t0), " ms | pieces: ", env.staticPieces.len
  for setup in [MaterialGalleryEnvSetup.galleryWide,
                MaterialGalleryEnvSetup.bronzeAndMajolicaMacro,
                MaterialGalleryEnvSetup.velvetWoodLeatherMacro]:
    let ts = getMonoTime()
    let rf = expose(env.setupComposition(setup), 0, cfg, finish = oidnFinish)
    writeFrame(rf, outDir / $setup)
    echo "Rendered ", $setup, " -> ", outDir / ($setup & ".ppm"),
         " (", rf.faces, " tris, ", inMilliseconds(getMonoTime() - ts), " ms)"
