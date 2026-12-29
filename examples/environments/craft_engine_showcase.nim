## General CraftStyle & Architectural Treatment Engine Showcase
##
## Proves that ONE unified Nim metaprogramming engine (`sculpt/craft` + `sculpt/architecture` +
## `sculpt/carving` + `cg/modeling_moulding_profile_nim`) upgrades completely different object
## classes out of the "blocky clay" ceiling:
##
##   1. `styledTownhouseHero`: The exact same 16-line `parisianTownhouse` `facade` macro
##      compiled with `baroqueMuseumStyle()` — full 3D chiseled ashlar masonry, Corinthian
##      acanthus+volute capitals, egg-and-dart archivolts, crisp fluted scallop console keystones,
##      forged iron arabesque fanlights, wavy glass + draped curtains, and weathered limestone!
##   2. `crispKeystoneMacro`: 52mm macro proving razor-crisp parametric fluted Baroque scallop
##      shell (`scallopShellMesh`) + torus-framed cabochon + ear volutes + chiseled abacus!
##   3. `romanticSalonFireplace`: A completely separate interior object class — a Romantic
##      Parisian museum salon (`addStyledSalonWall` + `addStyledFireplaceMantel`) with veined
##      Statuario marble Corinthian pilasters, carved marble laurel swags, water-gilded Baroque
##      overmantel mirror frame, bolection walnut wainscoting, and warm hearth firelight!
import std/[os, math, monotimes, times, strutils]
import ../../src/sculpt/[environment, craft]
from ../../src/sculpt/denoise import denoise

craftStyle pub parisianSalonStyle:
  order = aoRomanticBeauxArts
  masonry = mtChiseledAshlar
  capitals = ctCorinthianAcanthus
  arches = atEggAndDartVoussoirs
  keystone = ktBaroqueConsole
  spandrels = stLaurelSwags
  transoms = ttForgedIronArabesque
  detailTier = dtMuseumMacro
  ageYears = 185.0
  soot = 0.84
  edgeChip = 3.0.mm

facade pub grandParisianHouse:
  width = 8.4.m
  depth = 4.2.m
  wallDepth = 0.44.m
  plinth height = 0.72.m, rusticated = true
  story ground, height = 3.60.m, bays = 3, quoinWidth = 0.44.m:
    center = portal(width = 1.62.m, height = 2.98.m, archRise = 0.64.m, steps = 3)
    flanks = archedWindow(width = 1.24.m, sill = 0.88.m, height = 2.26.m, archRise = 0.46.m, shutters = true)
    pilasters = true
  beltCourse height = 0.34.m
  story pianoNobile, height = 3.72.m, bays = 3, quoinWidth = 0.40.m:
    all = archedWindow(width = 1.28.m, sill = 0.74.m, height = 2.42.m, archRise = 0.50.m, balcony = true, pediment = true)
    pilasters = true
  entablature height = 0.78.m, dentils = true, corbels = true
  roof mansard, height = 2.55.m, dormers = 3, cresting = true

## French herringbone oiled oak museum salon parquet!
material parquetChevronFloor:
  stationary
  base:
    albedo = vec3(0.24, 0.13, 0.062)
    roughness = 0.28
    metal = 0.0
    coat = 0.44
    coatRoughness = 0.15
  field:
    let w = world
    let strip = floor(w[0] / 0.36'f32)
    let parity = strip - 2.0'f32 * floor(strip * 0.5'f32)
    let sx = w[0] / 0.36'f32 - strip
    let diag = if parity < 0.5'f32: w[2] / 0.11'f32 + sx * 1.4'f32 else: w[2] / 0.11'f32 - sx * 1.4'f32
    let plank = floor(diag)
    let pf = diag - plank
    let seamX = 1.0'f32 - smoothstep(0.012'f32, 0.032'f32, min(sx, 1.0'f32 - sx))
    let seamZ = 1.0'f32 - smoothstep(0.03'f32, 0.08'f32, min(pf, 1.0'f32 - pf))
    let seam = max(seamX, seamZ)
    let grain = sin(diag * 18.0'f32 + fbm3(w * 6.0'f32, 2, seed = 3109'u32) * 3.0'f32) * 0.5'f32 + 0.5'f32
  relief(eps = 0.0007'f32):
    -seam * 0.00055'f32 + grain * 0.00018'f32
  surface:
    let tone = valueNoise3(vec3(strip * 5.1'f32, plank * 7.3'f32, 0.3'f32), seed = 3163'u32) * 0.5'f32 + 0.5'f32
    var col = lerp(vec3(0.15, 0.078, 0.036), vec3(0.32, 0.185, 0.092), 0.35'f32 + 0.65'f32 * tone)
    col = col * (0.86'f32 + 0.18'f32 * grain) * (1.0'f32 - seam * 0.65'f32)
    albedo = col
    roughness = clamp(0.24'f32 + seam * 0.35'f32 + (1.0'f32 - grain) * 0.10'f32, 0.18'f32, 0.72'f32)

material streetCobble:
  stationary
  base:
    albedo = vec3(0.22, 0.21, 0.20)
    roughness = 0.54
    metal = 0.0
    coat = 0.22
    coatRoughness = 0.24
  field:
    let w = world
    let cell = voronoi2(w[0] * 5.2'f32, w[2] * 5.2'f32, jitter = 0.42'f32, seed = 1229'u32)
    let dome = smoothstep(0.04'f32, 0.22'f32, cell.edgeDist)
  relief(eps = 0.0014'f32):
    dome * 0.0082'f32
  surface:
    let sv = sin(cell.cellId * 37.3'f32) * 0.5'f32 + 0.5'f32
    albedo = lerp(vec3(0.07, 0.068, 0.065), lerp(vec3(0.18, 0.185, 0.195), vec3(0.28, 0.25, 0.22), sv), dome)
    roughness = clamp(lerp(0.86'f32, 0.36'f32, dome), 0.28'f32, 0.88'f32)

proc museumGoldenSky(eye: Point[World], dir: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  let y = clamp(dir.y, 0.0'f32, 1.0'f32)
  lerp(lerp(vec3(0.88, 0.64, 0.44), vec3(0.24, 0.38, 0.68), pow(y, 0.48'f32)), vec3(0.09, 0.18, 0.42), pow(y, 1.3'f32))

# ---------------------------------------------------------------------------
# Environment A: Full Baroque Museum Styled Facade + Crisp Keystone Macro
# ---------------------------------------------------------------------------
environment pub styledFacadeEnv:
  params:
    seed: uint32 = 1882'u32

  climate:
    sunDir = unit(vec3(-0.78, 0.45, 0.43))
    sunColor = vec3(11.2, 7.5, 4.3)
    sunDiameter = 0.55
    sunKelvin = 4400.0
    spectral = true
    entropyRadius = 0.10
    skyHorizon = vec3(0.62, 0.48, 0.36)
    skyZenith = vec3(0.11, 0.21, 0.46)
    ambient = vec3(0.09, 0.12, 0.18)
    exposure = 1.04
    film = fmAgXPunchy
    bounces = 4
    bloom = 0.05
    halation = 0.04
    grain = 0.009
    vignette = 0.16

  sky: museumGoldenSky

  marks:
    facadeCenter:
      at = worldPoint(0.0, 5.7, 0.0)
      facing = worldDirection(0, 0, 1)
    keystoneMark:
      at = worldPoint(0.0, 3.85, 0.14)
      facing = worldDirection(0, 0, 1)

  lights:
    point "foyerWarm":
      at = worldPoint(0.0, 3.45, -0.52)
      power = vec3(28.0, 14.0, 4.5)
      radius = 0.20

  setups:
    styledTownhouseHero:
      eye = worldPoint(4.8, 3.2, 14.6)
      aim = facadeCenter
      aimOffset = vec3(-0.25, 0.15, 0.0)
      focus = facadeCenter
      mm = 28.0
      stop = 7.1
      duration = 1.0

    crispKeystoneMacro:
      eye = worldPoint(1.22, 3.72, 2.72)
      aim = keystoneMark
      aimOffset = vec3(-0.18, 0.02, 0.0)
      focus = keystoneMark
      mm = 50.0
      stop = 4.5
      duration = 1.0

  static:
    let style = parisianSalonStyle()
    let pal = makeCraftPalette(style)
    art.put(rootMount, "street", blockMesh(vec3(36.0, 0.20, 24.0)), streetCobble(), moveBy(0'f32, -0.26'f32, 9.0'f32))
    art.put(rootMount, "sidewalk", blockMesh(vec3(28.0, 0.16, 3.4), metres(0.016'f32), 2), pal.arch.plinthStone, moveBy(0'f32, -0.08'f32, 1.15'f32))
    # ONE CALL: compiles the 16-line `grandParisianHouse` blueprint through `baroqueMuseumStyle()`!
    buildStyledFacade(art, rootMount.child("hero_house", moveBy(0'f32, 0'f32, 0'f32)), grandParisianHouseSpec(), style)

# ---------------------------------------------------------------------------
# Environment B: Completely Different Object Class — Romantic Museum Salon & Fireplace Mantel!
# ---------------------------------------------------------------------------
environment pub romanticSalonEnv:
  params:
    seed: uint32 = 1889'u32

  climate:
    sunDir = unit(vec3(-0.75, 0.36, 0.55))
    sunColor = vec3(3.2, 2.5, 1.8)
    sunDiameter = 1.0
    sunKelvin = 4700.0
    spectral = true
    entropyRadius = 0.08
    skyHorizon = vec3(0.16, 0.18, 0.22)
    skyZenith = vec3(0.08, 0.11, 0.16)
    ambient = vec3(0.07, 0.08, 0.10)
    exposure = 1.18
    film = fmAgXPunchy
    bounces = 4
    bloom = 0.07
    halation = 0.05
    grain = 0.008
    vignette = 0.20

  marks:
    mantelHero:
      at = worldPoint(0.0, 1.72, 0.35)
      facing = worldDirection(0, 0, 1)

  lights:
    # Tall left-side French salon window casting crisp raking daylight across the marble carving & gilded frame!
    spot "salonWindowSun":
      at = worldPoint(-3.4, 2.55, 2.35)
      aim = worldPoint(0.1, 1.45, 0.20)
      power = vec3(240.0, 198.0, 152.0)
      angle = 36.0
      softness = 0.35
      radius = 0.55
    # Warm flickering hearth firelight rising inside the marble fireplace arch!
    point "hearthFire":
      at = worldPoint(0.0, 0.42, 0.26)
      power = vec3(26.0, 9.2, 2.2)
      radius = 0.14
    # Soft cool upper salon fill bounce
    point "salonFill":
      at = worldPoint(2.2, 3.1, 2.8)
      power = vec3(16.0, 18.0, 22.0)
      radius = 0.85

  setups:
    romanticSalonFireplace:
      eye = worldPoint(1.85, 1.62, 4.95)
      aim = mantelHero
      aimOffset = vec3(-0.08, 0.05, 0.0)
      focus = mantelHero
      mm = 28.0
      stop = 4.5
      duration = 1.0

  static:
    let style = parisianSalonStyle()
    let pal = makeCraftPalette(style)
    # Chevron parquet salon floor & coffered plaster ceiling
    art.put(rootMount, "floor", blockMesh(vec3(8.0, 0.12, 7.0)), parquetChevronFloor(), moveBy(0'f32, -0.06'f32, 3.2'f32))
    art.put(rootMount, "ceiling", blockMesh(vec3(8.0, 0.12, 7.0)), pal.arch.trimStone, moveBy(0'f32, 3.91'f32, 3.2'f32))
    # Rear salon boiserie wall, side return wall, AND opposite wall behind camera so mirror reflects the room!
    art.addStyledSalonWall(rootMount.child("back_wall", moveBy(0'f32, 0'f32, 0'f32)), 6.4'f32, 3.85'f32, 4, style)
    art.addStyledSalonWall(rootMount.child("right_wall", moveBy(3.2'f32, 0'f32, 3.2'f32) * yaw(radians(-float32(PI) * 0.5'f32))),
                           6.4'f32, 3.85'f32, 4, style)
    art.addStyledSalonWall(rootMount.child("opposite_wall", moveBy(0'f32, 0'f32, 6.4'f32) * yaw(radians(float32(PI)))),
                           6.4'f32, 3.85'f32, 4, style)
    # Grand carved veined-marble Romantic fireplace mantel & water-gilded Baroque overmantel mirror!
    art.addStyledFireplaceMantel(rootMount.child("fireplace", moveBy(0'f32, 0'f32, 0'f32)),
                                 width = 2.02'f32, height = 1.52'f32, depth = 0.46'f32, style = style)

proc oidnFinish(img: var Image, g: Guides) =
  denoise(img, g)

when isMainModule:
  let outDir = if paramCount() >= 1: paramStr(1) else: "build/craft_showcase"
  let width = if paramCount() >= 2: parseInt(paramStr(2)) else: 1120
  let spp = if paramCount() >= 3: parseInt(paramStr(3)) else: 32
  let workers = if paramCount() >= 4: parseInt(paramStr(4)) else: 12
  createDir(outDir)
  let cfg = take(width = width, samples = spp, workers = workers, slices = 1)

  let tA = getMonoTime()
  let envA = styledFacadeEnv()
  echo "Built Styled Facade Env in ", inMilliseconds(getMonoTime() - tA), " ms | pieces: ", envA.staticPieces.len
  for setup in [StyledFacadeEnvSetup.styledTownhouseHero, StyledFacadeEnvSetup.crispKeystoneMacro]:
    let ts = getMonoTime()
    let rf = expose(envA.setupComposition(setup), 0, cfg, finish = oidnFinish)
    writeFrame(rf, outDir / $setup)
    echo "Rendered ", $setup, " -> ", outDir / ($setup & ".ppm"),
         " (", rf.faces, " tris, ", inMilliseconds(getMonoTime() - ts), " ms)"

  let tB = getMonoTime()
  let envB = romanticSalonEnv()
  echo "Built Romantic Salon Env in ", inMilliseconds(getMonoTime() - tB), " ms | pieces: ", envB.staticPieces.len
  let tsB = getMonoTime()
  let rfB = expose(envB.setupComposition(RomanticSalonEnvSetup.romanticSalonFireplace), 0, cfg, finish = oidnFinish)
  writeFrame(rfB, outDir / "romanticSalonFireplace")
  echo "Rendered romanticSalonFireplace -> ", outDir / "romanticSalonFireplace.ppm",
       " (", rfB.faces, " tris, ", inMilliseconds(getMonoTime() - tsB), " ms)"
