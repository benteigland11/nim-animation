## Declarative `architecturalRoom` Macro, `cinemaLook` Presets & Lived-In Dressing (`sculpt/room_dsl`).
##
## Import: `import sculpt/room_dsl` (or via `import sculpt/compose`).
##
## Grammar (`architecturalRoom [pub] <name>:` -> emits `<name>Spec(): RoomSpec` & `<name>(art, site [, overrides])`):
## - `style = cs...`, `size = (width, depth, height)` (guards: `w >= 4.0`, `d >= 4.0`, `h >= 3.4`; `h >= 4.6` w/ mezzanine)
## - `ceiling = ckGroinVault | ckRibbedDome | ckCoffered`, `vaultBays = N`, `chandelier = bool`
## - `floor = fkInlaidMarble | fkWarmWalnut`, `tileSize = 0.25..1.5`, `seed = N'u32`
## - `wall left|right|back|rear: frenchArchWindows|walnutBoiserie|fireplaceMantel|archedStoneGallery|enclosedPlaster(...)`
##   Wall options: `count`/`windowCount`, `drapes`, `streetBackdrop`, `mirror`, `mezzanine`, `sconces`
## - Lighting: `cinemaLookClimate(clMorningWindowSun|clGoldenHourAtelier|clCandlelitSalon|clOvercastGallery, wsLeft)`
##
## Quick example:
##   import sculpt/room_dsl
##   architecturalRoom cafeSalon:
##     size = (7.2, 8.4, 4.8)
##     ceiling = ckGroinVault
##     vaultBays = 2
##     floor = fkInlaidMarble
##     wall left: frenchArchWindows(count = 2, drapes = true, streetBackdrop = true)
##     wall back: walnutBoiserie(mirror = true, sconces = true)
##   let spec = cafeSalonSpec()  # build via `cafeSalon(art, root())` or `set: room spec`
import std/[macros, math, sets]
import ./[api, forms, environment, craft, ornament_ops, craft_materials, cafecraft, bouquet, volumes, buildings, palette]
export forms, cafecraft, volumes
export api except Vec3f
export environment except Vec3f
export craft except Vec3f
export ornament_ops except Vec3f
export craft_materials except Vec3f
export bouquet except Vec3f

type
  WallSide* = enum
    wsLeft
    wsRight
    wsBack
    wsRear

  WallTreatment* = enum
    wtEnclosedPlaster
    wtFrenchArchWindows
    wtWalnutBoiserie
    wtFireplaceMantel
    wtArchedStoneGallery

  CeilingKind* = enum
    ckGroinVault
    ckRibbedDome
    ckCoffered

  FloorKind* = enum
    fkInlaidMarble
    fkWarmWalnut

  CinemaLookKind* = enum
    clMorningWindowSun
    clGoldenHourAtelier
    clCandlelitSalon
    clOvercastGallery

  WallConfig* = object
    treatment*: WallTreatment
    windowCount*: int
    drapes*: bool
    streetBackdrop*: bool
    mirror*: bool
    mezzanine*: bool
    sconces*: bool

  RoomSpec* = object
    name*: string
    style*: CraftStyle
    width*, depth*, height*: float32
    ceiling*: CeilingKind
    vaultBays*: int
    chandelier*: bool
    floor*: FloorKind
    tileSize*: float32
    walls*: array[WallSide, WallConfig]
    seed*: uint32

  RoomPalette* = object
    plaster*: Finish
    marbleFloor*: Finish
    wainscot*: Finish
    brass*: Finish
    darkMarble*: Finish
    glass*: Finish
    drapery*: Finish
    velvet*: Finish
    walnut*: Finish

  WallBuilder* = proc(art: var Sculpture, wallSite: Mount, spec: RoomSpec, palette: RoomPalette) {.closure.}

  RoomOverrides* = object
    palette*: RoomPalette
    hasPalette*: bool
    wallBuilders*: array[WallSide, WallBuilder]
    plainStreet*: bool     ## Glowing panels outside the windows, as older films had.
    streetLamps*: float32  ## Share of rooms across the street with a lamp on, 0..1.

  BuiltRoom* = object
    spec*: RoomSpec
    walls*: array[WallSide, Mount]
    chandelierAnchor*: Vec3
    hearthAnchor*: Vec3
    windowSides*: set[WallSide]
    keepOuts*: seq[KeepOut]
    practicalLights*: seq[tuple[name: string, at: Vec3, power: Vec3, radius: float32]]

# ---------------------------------------------------------------------------
# 1. Shared Photorealistic Interior & Tabletop Materials
# ---------------------------------------------------------------------------
craftMaterial pub parisianCreamPorcelain:
  substrate terracotta(clay = vec3(0.58, 0.54, 0.48))
  patina glazeBreak(glaze = vec3(0.84, 0.81, 0.74), highlight = vec3(0.92, 0.90, 0.85), breakEdge = 0.22)
  seed = 1411'u32

craftMaterial pub cafeBrushedSilver:
  substrate castMetal(base = vec3(0.76, 0.76, 0.74), highlight = vec3(0.94, 0.94, 0.92), roughness = 0.18, metal = 0.96)
  seed = 1451'u32

material pub warmVaultPlaster:
  stationary
  base:
    albedo = vec3(0.62, 0.57, 0.49)
    roughness = 0.88
    metal = 0.0
  field:
    let w = world * 1.1'f32
    let trowel = fbm3(w * 2.2'f32, 3, seed = 41'u32)
    let stroke = fbm3(vec3(w[0] * 8.5'f32, w[1] * 2.4'f32, w[2] * 8.5'f32), 3, seed = 67'u32)
    let sand = valueNoise3(world * 175.0'f32, seed = 97'u32)
  relief(eps = 0.0008'f32):
    trowel * 0.0038'f32 + stroke * 0.0024'f32 + sand * 0.0018'f32
  surface:
    let cr = saturate(varying[1])
    let m = trowel * 0.5'f32 + 0.5'f32
    var c = lerp(vec3(0.50, 0.455, 0.385), vec3(0.68, 0.635, 0.545), m)
    c = c * (0.92'f32 + 0.15'f32 * (sand * 0.5'f32 + 0.5'f32)) * (1.0'f32 - cr * 0.42'f32)
    albedo = c
    roughness = clamp(0.84'f32 + cr * 0.12'f32 + sand * 0.10'f32, 0.70'f32, 0.98'f32)

material pub goldenCroissantCrust:
  stationary
  base:
    albedo = vec3(0.36, 0.14, 0.032)
    roughness = 0.48
    metal = 0.0
    coat = 0.24
    coatRoughness = 0.22
  field:
    let w = world * 95.0'f32
    let flake = ridged3(w * 1.8'f32, 3, seed = 513'u32)
    let blister = valueNoise3(w * 4.5'f32, seed = 557'u32)
    let crumb = valueNoise3(w * 9.0'f32, seed = 599'u32)
  relief(eps = 0.00035'f32):
    flake * 0.0026'f32 + blister * 0.0014'f32 + crumb * 0.0007'f32
  surface:
    let cr = saturate(varying[1])
    let ew = saturate(varying[0])
    let up = saturate(normal[1])
    let toast = smoothstep(0.18'f32, 0.80'f32, up * 0.62'f32 + flake * 0.42'f32 + ew * 0.25'f32 - cr * 0.55'f32)
    var c = lerp(vec3(0.64, 0.40, 0.13), vec3(0.24, 0.072, 0.015), toast)
    c = lerp(c, vec3(0.11, 0.035, 0.008), smoothstep(0.72'f32, 0.96'f32, toast * (0.6'f32 + 0.5'f32 * blister)) * 0.65'f32)
    c = c * (1.0'f32 - cr * 0.58'f32) * (0.88'f32 + 0.24'f32 * (crumb * 0.5'f32 + 0.5'f32))
    albedo = c
    roughness = clamp(0.28'f32 + (1.0'f32 - toast) * 0.42'f32 + cr * 0.36'f32, 0.22'f32, 0.92'f32)
    coat = clamp(toast * 0.34'f32 * (1.0'f32 - cr * 0.85'f32), 0.02'f32, 0.38'f32)

material pub cafeLinenCloth:
  stationary
  base:
    albedo = vec3(0.68, 0.63, 0.54)
    roughness = 0.92
    metal = 0.0
    sheen = 0.58
  field:
    let w = world * 190.0'f32
    let weave = sin(w[0]) * sin(w[1] + w[2])
  relief(eps = 0.00045'f32):
    weave * 0.00038'f32
  surface:
    let cr = saturate(varying[1])
    albedo = vec3(0.68, 0.63, 0.54) * (0.93'f32 + 0.10'f32 * weave) * (1.0'f32 - cr * 0.45'f32)

material pub drapedWindowLinen:
  stationary
  base:
    albedo = vec3(0.58, 0.52, 0.43)
    roughness = 0.94
    metal = 0.0
    sheen = 0.62
  field:
    let w = world * 120.0'f32
    let slub = fbm3(vec3(w[0] * 1.4'f32, w[1] * 0.25'f32, w[2] * 1.4'f32), 2, seed = 733'u32)
  relief(eps = 0.0008'f32):
    slub * 0.00085'f32
  surface:
    let cr = saturate(varying[1])
    albedo = lerp(vec3(0.46, 0.41, 0.34), vec3(0.66, 0.60, 0.50), slub * 0.5'f32 + 0.5'f32) * (1.0'f32 - cr * 0.48'f32)

material pub clearBistroGlass:
  stationary
  base:
    albedo = vec3(0.95, 0.98, 0.99)
    roughness = 0.025
    metal = 0.0
    coat = 0.98
    coatRoughness = 0.02
    refract = 0.92
    ior = 1.52
    abbe = 54.0

material pub richEspressoFoam:
  stationary
  base:
    albedo = vec3(0.10, 0.044, 0.016)
    roughness = 0.18
    metal = 0.0
    coat = 0.85
    coatRoughness = 0.08

proc opalLampGlobe*(intensity = 1.0'f32): Finish =
  enamel(vec3(1.0, 0.88, 0.68), metal = 0.0'f32, roughness = 0.35'f32,
         glow = vec3(14.0, 8.8, 3.8) * intensity)

# ---------------------------------------------------------------------------
# 2. Director-Level `cinemaLook` Lighting & Optics Presets
# ---------------------------------------------------------------------------
func cinemaLookClimate*(kind: CinemaLookKind, windowSide = wsLeft): EnvClimate =
  ## Returns a physically calibrated 35mm filmic `EnvClimate` aligned to `windowSide`
  ## (high-energy physical sun streaming through open windows, real contact shadows,
  ## subtle morning/golden-hour haze, spectral dispersion, and AgX Punchy film stock).
  result = defaultEnvClimate()
  let xSign = case windowSide
    of wsLeft: -1.0'f32
    of wsRight: 1.0'f32
    else: -0.35'f32
  let zSign = case windowSide
    of wsBack: -0.82'f32
    of wsRear:  0.82'f32
    else: -0.22'f32

  result.clouds = 0      # The room's light is balanced for the sky function it is given.
  result.visibility = 0
  result.film = fmAgXPunchy
  result.bounces = 4
  result.spectral = true
  result.entropyRadius = 0.09'f32
  result.contactRange = 0.48'f32
  result.grain = 0.008'f32

  case kind
  of clMorningWindowSun:
    result.sunDir = unit(vec3(xSign * 0.78'f32, 0.42'f32, zSign))
    result.sunColor = vec3(38.0, 27.5, 16.5)
    result.sunDiameterDeg = 1.4'f32
    result.sunKelvin = 4600.0'f32
    result.skyHorizon = vec3(7.2, 6.5, 5.6)
    result.skyZenith = vec3(2.4, 3.8, 6.2)
    result.ambient = vec3(0.010, 0.013, 0.018)
    result.exposure = 0.88'f32
    result.bloom = 0.048'f32
    result.halation = 0.036'f32
    result.vignette = 0.24'f32
    result.extinction = vec3(0.009, 0.0075, 0.006)
    result.hazeStart = 1.6'f32

  of clGoldenHourAtelier:
    result.sunDir = unit(vec3(xSign * 0.86'f32, 0.30'f32, zSign * 1.1'f32))
    result.sunColor = vec3(46.0, 25.5, 10.5)
    result.sunDiameterDeg = 1.7'f32
    result.sunKelvin = 3650.0'f32
    result.skyHorizon = vec3(8.5, 5.6, 3.4)
    result.skyZenith = vec3(1.6, 2.5, 4.8)
    result.ambient = vec3(0.012, 0.011, 0.016)
    result.exposure = 0.84'f32
    result.bloom = 0.056'f32
    result.halation = 0.046'f32
    result.vignette = 0.28'f32
    result.extinction = vec3(0.012, 0.0095, 0.007)
    result.hazeStart = 1.4'f32

  of clCandlelitSalon:
    result.sunDir = unit(vec3(xSign * 0.72'f32, 0.45'f32, zSign))
    result.sunColor = vec3(2.4, 3.4, 6.2)
    result.sunDiameterDeg = 2.4'f32
    result.sunKelvin = 7200.0'f32
    result.skyHorizon = vec3(0.55, 0.75, 1.35)
    result.skyZenith = vec3(0.14, 0.24, 0.56)
    result.ambient = vec3(0.008, 0.009, 0.015)
    result.exposure = 1.05'f32
    result.bloom = 0.068'f32
    result.halation = 0.055'f32
    result.vignette = 0.32'f32
    result.extinction = vec3(0.010, 0.008, 0.0065)
    result.hazeStart = 1.8'f32

  of clOvercastGallery:
    result.sunDir = unit(vec3(xSign * 0.65'f32, 0.68'f32, zSign))
    result.sunColor = vec3(12.0, 12.6, 13.5)
    result.sunDiameterDeg = 12.0'f32
    result.sunKelvin = 6200.0'f32
    result.skyHorizon = vec3(6.8, 7.2, 7.8)
    result.skyZenith = vec3(4.5, 5.2, 6.2)
    result.ambient = vec3(0.018, 0.020, 0.024)
    result.exposure = 0.94'f32
    result.bloom = 0.036'f32
    result.halation = 0.024'f32
    result.vignette = 0.20'f32
    result.extinction = vec3(0.005, 0.005, 0.005)
    result.hazeStart = 2.2'f32

  # Haze lifts every shadow and a hot orange sun erases surface colour. Keep the
  # air almost clear and expose for the sunlit surfaces.
  when not defined(sculptPristine):
    result.extinction = result.extinction * 0.1'f32
    case kind
    of clGoldenHourAtelier:
      result.sunColor = vec3(38.0, 28.0, 18.5)
      result.sunKelvin = 4700.0'f32
      result.skyHorizon = vec3(6.0, 5.6, 5.4)
      result.exposure = 0.36'f32
    of clMorningWindowSun:
      result.sunColor = vec3(36.0, 29.5, 22.5)
      result.sunKelvin = 5200.0'f32
      result.exposure = 0.40'f32
    of clCandlelitSalon, clOvercastGallery: discard

proc applyCinemaLook*[M, S](env: WorldEnvironment[M, S], kind: CinemaLookKind,
                            windowSide = wsLeft) =
  ## One-line director lookdev helper: applies physically calibrated `cinemaLookClimate`
  ## directly onto any compiled `WorldEnvironment`.
  env.climate = cinemaLookClimate(kind, windowSide)

# ---------------------------------------------------------------------------
# 3. Practical Fixtures & Lived-In Dressing Combinators
# ---------------------------------------------------------------------------
proc hashRoomU32(a, seed: uint32): float32 {.inline.} =
  var h = a * 0x27d4eb2d'u32 xor (seed * 0x9e3779b9'u32)
  h = (h xor (h shr 16)) * 0x7feb352d'u32
  h = (h xor (h shr 15)) * 0x846ca68b'u32
  float32((h xor (h shr 16)) and 0xFFFF'u32) / 65535.0'f32

proc smoothVaseMesh*(): Mesh =
  ## Smoothly turned ceramic table vase (56 radial x cosine-interpolated vertical stations).
  const ctrl = [
    (0.001'f32, 0.000'f32), (0.036'f32, 0.000'f32), (0.040'f32, 0.010'f32),
    (0.052'f32, 0.042'f32), (0.059'f32, 0.080'f32), (0.054'f32, 0.118'f32),
    (0.038'f32, 0.148'f32), (0.033'f32, 0.165'f32), (0.041'f32, 0.184'f32),
    (0.037'f32, 0.187'f32), (0.029'f32, 0.162'f32), (0.001'f32, 0.020'f32)
  ]
  var section: seq[Profile]
  for i in 0..<(ctrl.len - 1):
    let steps = if i in 2..7: 5 else: 2
    for s in 0..<steps:
      let t = float32(s) / float32(steps)
      let st = t * t * (3.0'f32 - 2.0'f32 * t)
      section.add (ctrl[i][0] + (ctrl[i + 1][0] - ctrl[i][0]) * st,
                   ctrl[i][1] + (ctrl[i + 1][1] - ctrl[i][1]) * t)
  section.add (ctrl[^1][0], ctrl[^1][1])
  result = revolve(section, 56)
  result.validate()

proc espressoMugBodyMesh*(): Mesh =
  const prof = [
    (0.0008'f32, 0.000'f32), (0.036'f32, 0.000'f32), (0.038'f32, 0.004'f32),
    (0.041'f32, 0.014'f32), (0.043'f32, 0.044'f32), (0.043'f32, 0.080'f32),
    (0.044'f32, 0.086'f32), (0.041'f32, 0.089'f32), (0.038'f32, 0.086'f32),
    (0.037'f32, 0.068'f32), (0.035'f32, 0.014'f32), (0.0008'f32, 0.012'f32)
  ]
  var section: seq[Profile]
  for p in prof: section.add (p[0], p[1])
  result = revolve(section, 40)
  result.validate()

proc pastryPlateMesh*(): Mesh =
  const prof = [
    (0.001'f32, 0.000'f32), (0.062'f32, 0.000'f32), (0.068'f32, 0.004'f32),
    (0.104'f32, 0.012'f32), (0.114'f32, 0.018'f32), (0.112'f32, 0.020'f32),
    (0.098'f32, 0.014'f32), (0.064'f32, 0.006'f32), (0.001'f32, 0.005'f32)
  ]
  var section: seq[Profile]
  for p in prof: section.add (p[0], p[1])
  result = revolve(section, 48)
  result.validate()

proc addWallSconce*(art: var Sculpture, site: Mount,
                    brassFinish, globeFinish: Finish) =
  ## Practical Parisian brass wall sconce (origin against wall at `(0, 0, 0)`, facing `+Z`):
  ## carved rosette backplate, curved swan arm, turned bobeche cup, and glowing milk-glass globe.
  art.put(site, "backplate", carvedRosetteMesh(0.068'f32, 0.022'f32, 16), brassFinish, moveBy(0'f32, 0'f32, 0.008'f32))
  var armPts, armNrms: seq[RibArc3D]
  discard armNrms
  var pts, nrms: seq[array[3, float32]]
  for i in 0..10:
    let t = float32(i) / 10.0'f32
    let z = 0.018'f32 + t * 0.165'f32
    let y = -0.04'f32 * sin(t * float32(PI)) + 0.075'f32 * t
    pts.add [0'f32, y, z]
    nrms.add [0'f32, 1'f32, 0'f32]
  art.put(site, "arm", sweepRib3DMesh(RibArc3D(kind: rkTransverse, pts: pts, normals: nrms), 0.016'f32, 0.016'f32), brassFinish)
  art.put(site, "cup", flutedBalusterMesh(0.055'f32, 0.034'f32, flutes = 0, sides = 20), brassFinish, moveBy(0'f32, 0.065'f32, 0.183'f32))
  art.put(site, "globe", ball(0.062'f32, 22, 14), globeFinish, moveBy(0'f32, 0.155'f32, 0.183'f32))

proc dressCafeTable*(art: var Sculpture, site: Mount, style: CraftStyle,
                     seed: uint32 = 101'u32, chairs = 2,
                     hasFlowers = true, darkMarbleTop = true) =
  ## One-line lived-in café vignette: turned-leg marble bistro table + organically askew
  ## Parisian bentwood chairs + `sculpt/cafecraft` espresso/croissant/Picardie service +
  ## optional backlit fresh floral `sculpt/bouquet` in a smooth ceramic vase!
  let pal = makeCraftPalette(style)
  let walnut = burledFrenchWalnut()
  let gold = gildedAntiqueBoleGold()
  let topMat = if darkMarbleTop: verdeAlpiMarble() else: pal.marble
  let seatMat = tuftedOxbloodLeather()
  let porcelain = parisianCreamPorcelain()
  let silver = cafeBrushedSilver()
  let pastry = goldenCroissantCrust()
  let linen = cafeLinenCloth()
  let glass = clearBistroGlass()
  let espresso = richEspressoFoam()

  let tblH = 0.76'f32
  art.addTurnedBistroTable(site, width = 1.12'f32, depth = 0.74'f32, height = tblH,
                           topFinish = topMat, woodFinish = walnut, brassFinish = gold)

  # Deterministic organic chair scatter (never robotically aligned!)
  let j0 = (hashRoomU32(1'u32, seed) - 0.5'f32) * 0.36'f32
  let j1 = (hashRoomU32(2'u32, seed) - 0.5'f32) * 0.36'f32
  let j2 = (hashRoomU32(3'u32, seed) - 0.5'f32) * 0.28'f32
  if chairs >= 1:
    art.addParisianChair(site.child("chair_0", moveBy(-0.42'f32, 0'f32, -0.56'f32) * yaw(radians(0.42'f32 + j0))),
                         woodFinish = walnut, seatFinish = seatMat, brassFinish = gold)
  if chairs >= 2:
    art.addParisianChair(site.child("chair_1", moveBy(0.40'f32, 0'f32, -0.52'f32) * yaw(radians(-0.26'f32 + j1))),
                         woodFinish = walnut, seatFinish = seatMat, brassFinish = gold)
  if chairs >= 3:
    art.addParisianChair(site.child("chair_2", moveBy(0.05'f32, 0'f32, 0.56'f32) * yaw(radians(float32(PI) + j2))),
                         woodFinish = walnut, seatFinish = seatMat, brassFinish = gold)

  # Tabletop `sculpt/cafecraft` service
  let topSite = site.child("service", moveBy(0'f32, tblH, 0'f32))
  let mugSite = topSite.child("mug", moveBy(-0.20'f32, 0'f32, 0.08'f32) * yaw(radians(0.55'f32 + j0)))
  art.put(mugSite, "body", espressoMugBodyMesh(), porcelain)
  art.put(mugSite, "handle", pulledMugHandle(), porcelain)
  let coffeeDisc = revolve(@[(0.001'f32, 0'f32), (0.0365'f32, 0'f32), (0.0365'f32, 0.003'f32), (0.001'f32, 0.003'f32)], 32)
  art.put(mugSite, "coffee", coffeeDisc, espresso, moveBy(0'f32, 0.072'f32, 0'f32))
  art.put(topSite, "picardie", picardieTumbler(), glass, moveBy(-0.02'f32, 0'f32, -0.10'f32))

  let plateSite = topSite.child("pastry", moveBy(0.14'f32, 0'f32, 0.06'f32) * yaw(radians(-0.42'f32 + j1)))
  art.put(plateSite, "plate", pastryPlateMesh(), porcelain)
  art.put(plateSite, "croissant", feuilletageCroissant(), pastry,
          moveBy(0'f32, 0.006'f32, 0'f32) * stretch(1.22'f32, 1.22'f32, 1.22'f32))
  let crumb = flakyPastryShard()
  for cIdx, cp in [(-0.044'f32, 0.030'f32), (0.050'f32, 0.022'f32), (0.020'f32, -0.046'f32)]:
    art.put(plateSite, "crumb_" & $cIdx, crumb, pastry, moveBy(cp[0], 0.006'f32, cp[1]) * yaw(radians(float32(cIdx) * 1.1'f32)))

  let napSite = topSite.child("napkin", moveBy(0.36'f32, 0'f32, 0.04'f32) * yaw(radians(0.14'f32 + j2 * 0.5'f32)))
  art.put(napSite, "cloth", foldedLinenNapkin(), linen)
  art.put(napSite, "spoon", bistroDemitasseSpoon(), silver, moveBy(-0.01'f32, 0.0055'f32, 0'f32) * yaw(radians(0.08'f32)))

  if hasFlowers:
    let vaseSite = topSite.child("vase", moveBy(-0.38'f32, 0'f32, -0.18'f32))
    art.put(vaseSite, "body", smoothVaseMesh(), porcelain)
    let flowers = bunch(metres(0.28'f32), vec3(0.88, 0.72, 0.56), seed = seed, stems = 18)
    art.arrange(vaseSite.child("bouquet", moveBy(0'f32, 0.165'f32, 0'f32)), flowers, radians(0.04'f32), radians(0.02'f32))

proc dressSalonAlcove*(art: var Sculpture, site: Mount, style: CraftStyle,
                        urnFinish: Finish, seed: uint32 = 202'u32,
                        pedestalHeight = 0.92'f32, urnHeight = 0.58'f32) =
  ## One-line museum corner vignette: paneled `addClassicalPedestal` + sculpted `addBaroqueUrn`!
  discard style
  discard seed
  let stone = craftCarvedTrim()
  let gold = gildedAntiqueBoleGold()
  art.addClassicalPedestal(site, width = 0.44'f32, height = pedestalHeight,
                           stoneFinish = stone, trimFinish = stone, accentFinish = gold)
  art.addBaroqueUrn(site.child("urn", moveBy(0'f32, pedestalHeight, 0'f32)),
                    height = urnHeight, bodyFinish = urnFinish, trimFinish = gold)

# ---------------------------------------------------------------------------
# 4. Plain-Proc Architectural Room Compiler (`buildArchitecturalRoom`)
# ---------------------------------------------------------------------------
proc defaultRoomPalette*(style: CraftStyle = baroqueMuseumStyle()): RoomPalette =
  ## Exact default material palette used by `buildArchitecturalRoom`.
  ## Clone and modify individual slots with `RoomOverrides(palette: ..., hasPalette: true)`
  ## to customize surfaces without altering untouched slots.
  let pal = makeCraftPalette(style)
  RoomPalette(
    plaster: warmVaultPlaster(),
    marbleFloor: pal.marble,
    wainscot: burledFrenchWalnut(),
    brass: gildedAntiqueBoleGold(),
    darkMarble: neroMarquinaMarble(),
    glass: clearBistroGlass(),
    drapery: drapedWindowLinen(),
    velvet: crimsonSilkVelvet(),
    walnut: burledFrenchWalnut()
  )

func defaultRoomSpec*(name = "room"): RoomSpec =
  RoomSpec(
    name: name,
    style: baroqueMuseumStyle(),
    width: 7.8'f32, depth: 9.6'f32, height: 4.8'f32,
    ceiling: ckGroinVault, vaultBays: 2, chandelier: true,
    floor: fkInlaidMarble, tileSize: 0.62'f32,
    walls: [
      WallConfig(treatment: wtFrenchArchWindows, windowCount: 2, drapes: true, streetBackdrop: true),
      WallConfig(treatment: wtEnclosedPlaster),
      WallConfig(treatment: wtWalnutBoiserie, mirror: true, sconces: true),
      WallConfig(treatment: wtEnclosedPlaster)
    ],
    seed: 1885'u32
  )

func roomWallMetrics(spec: RoomSpec): array[WallSide, tuple[pose: Pose, span: float32]] =
  let hw = spec.width * 0.5'f32
  let hd = spec.depth * 0.5'f32
  [
    (moveBy(-hw, 0'f32, 0'f32) * yaw(radians(float32(PI) * 0.5'f32)),  spec.depth), # wsLeft
    (moveBy( hw, 0'f32, 0'f32) * yaw(radians(-float32(PI) * 0.5'f32)), spec.depth), # wsRight
    (moveBy(0'f32, 0'f32, -hd),                                         spec.width), # wsBack
    (moveBy(0'f32, 0'f32,  hd) * yaw(radians(float32(PI))),             spec.width)  # wsRear (behind camera)
  ]

func roomCeilingAnchorY(spec: RoomSpec): float32 =
  let hw = spec.width * 0.5'f32
  let hd = spec.depth * 0.5'f32
  case spec.ceiling
  of ckGroinVault:
    let rise = min(1.55'f32, spec.width * 0.20'f32)
    let springY = spec.height - rise * 0.55'f32
    springY + rise - 0.10'f32
  of ckRibbedDome:
    let rad = min(hw, hd) * 0.92'f32
    let rise = rad * 0.68'f32
    let springY = spec.height - rise * 0.45'f32
    springY + rise - 0.15'f32
  of ckCoffered:
    spec.height - 0.04'f32

func roomAnchors*(spec: RoomSpec, site: Mount = root()): BuiltRoom =
  ## Pure geometry computation of all 4 wall mounts, chandelier/hearth practical
  ## light anchors, window sides, and physical keep-out obstacles in world space.
  result.spec = spec
  let wallTransforms = roomWallMetrics(spec)
  for side in WallSide:
    let wt = wallTransforms[side]
    let wMount = site.child("wall_" & $side, wt.pose)
    result.walls[side] = wMount
    let cfg = spec.walls[side]
    case cfg.treatment
    of wtFrenchArchWindows:
      result.windowSides.incl side
    of wtWalnutBoiserie, wtArchedStoneGallery:
      if cfg.sconces:
        for sIdx, sgn in [-1'f32, 1'f32]:
          let sPos = wMount.worldPoint(localPoint(sgn * 1.18'f32, 2.205'f32, 0.203'f32)).rawVec3
          result.practicalLights.add (
            name: "sconce_" & $side & "_" & $sIdx,
            at: sPos,
            power: vec3(9.5, 5.8, 2.5),
            radius: 0.08'f32
          )
      if cfg.mezzanine:
        for cIdx, frac in [-0.36'f32, 0.08'f32, 0.36'f32]:
          let cPos = wMount.worldPoint(localPoint(frac * wt.span, 0'f32, 1.38'f32)).rawVec3
          result.keepOuts.add KeepOut(
            name: "mezz_col_" & $side & "_" & $cIdx,
            center: cPos,
            radius: 0.28'f32
          )
    of wtFireplaceMantel:
      let hearthPos = wMount.worldPoint(localPoint(0'f32, 0.32'f32, 0.28'f32)).rawVec3
      result.hearthAnchor = hearthPos
      result.practicalLights.add (
        name: "hearth_" & $side,
        at: hearthPos,
        power: vec3(28.0, 11.5, 3.2),
        radius: 0.24'f32
      )
      let hKeep = wMount.worldPoint(localPoint(0'f32, 0'f32, 0.42'f32)).rawVec3
      result.keepOuts.add KeepOut(
        name: "hearth_" & $side,
        center: hKeep,
        radius: 0.72'f32
      )
      if cfg.sconces:
        for sIdx, sgn in [-1'f32, 1'f32]:
          let sPos = wMount.worldPoint(localPoint(sgn * 1.42'f32, 2.235'f32, 0.203'f32)).rawVec3
          result.practicalLights.add (
            name: "sconce_" & $side & "_" & $sIdx,
            at: sPos,
            power: vec3(9.5, 5.8, 2.5),
            radius: 0.08'f32
          )
    of wtEnclosedPlaster:
      discard

  let chCeilingY = roomCeilingAnchorY(spec)
  if spec.chandelier:
    let drop = clamp(chCeilingY - 2.95'f32, 0.85'f32, 2.55'f32)
    let chPos = site.worldPoint(localPoint(0'f32, chCeilingY - drop + 0.18'f32, 0'f32)).rawVec3
    result.chandelierAnchor = chPos
    result.practicalLights.add (
      name: "chandelier",
      at: chPos,
      power: vec3(42.0, 26.0, 11.0),
      radius: 0.48'f32
    )
  else:
    result.chandelierAnchor = site.worldPoint(localPoint(0'f32, chCeilingY, 0'f32)).rawVec3

const shaftDensity = when defined(sculptPristine): 0.035'f32 else: 0.006'f32

func roomSunShaftVolume*(spec: RoomSpec, density = shaftDensity, anisotropy = 0.62'f32,
                         site: Mount = root()): HeterogeneousVolume =
  ## One-line calibrated interior sunlit dust-shaft `HeterogeneousVolume` bounded to `spec`.
  ## Pairs with open `wtFrenchArchWindows` and `cinemaLookClimate` to carve physical
  ## forward-scattered Mie god-rays across the room interior.
  let inset = 0.05'f32
  let hw = max(0.1'f32, spec.width * 0.5'f32 - inset)
  let hd = max(0.1'f32, spec.depth * 0.5'f32 - inset)
  let topY = max(0.2'f32, spec.height - inset)
  let corners = [
    localPoint(-hw, inset, -hd), localPoint(hw, inset, -hd),
    localPoint(-hw, inset,  hd), localPoint(hw, inset,  hd),
    localPoint(-hw, topY,  -hd), localPoint(hw, topY,  -hd),
    localPoint(-hw, topY,   hd), localPoint(hw, topY,   hd)
  ]
  var lo = site.worldPoint(corners[0]).rawVec3
  var hi = lo
  for i in 1..<corners.len:
    let p = site.worldPoint(corners[i]).rawVec3
    for k in 0..2:
      lo[k] = min(lo[k], p[k])
      hi[k] = max(hi[k], p[k])
  makeVolume(
    name = spec.name & "_sun_shafts",
    low = worldPoint(lo[0], lo[1], lo[2]),
    high = worldPoint(hi[0], hi[1], hi[2]),
    majorant = density,
    albedo = vec3(0.95, 0.91, 0.84),
    anisotropy = anisotropy
  )

proc buildRoomWall(art: var Sculpture, wSite: Mount, side: WallSide, cfg: WallConfig,
                   wallW, wallH: float32, spec: RoomSpec,
                   pal: CraftPalette, rpal: RoomPalette,
                   stone, mortar, iron, globe: Finish; plainStreet: bool; streetLamps: float32) =
  let plaster = rpal.plaster
  let wainscot = rpal.wainscot
  let walnut = rpal.walnut
  let gold = rpal.brass
  let drapeMat = rpal.drapery
  let glassMat = rpal.glass
  case cfg.treatment
  of wtEnclosedPlaster:
    art.put(wSite, "wall_body", blockMesh(vec3(wallW + 0.30'f32, wallH + 1.2'f32, 0.28'f32)),
            plaster, moveBy(0'f32, (wallH + 1.2'f32) * 0.5'f32, -0.14'f32))
    art.put(wSite, "dado_wood", blockMesh(vec3(wallW, 1.18'f32, 0.06'f32)),
            wainscot, moveBy(0'f32, 0.59'f32, 0.02'f32))
    art.put(wSite, "skirting", sweepMouldingMesh(plinthCapProfile(), [vec3(-wallW * 0.5'f32, 0'f32, 0.04'f32), vec3(wallW * 0.5'f32, 0'f32, 0.04'f32)]), wainscot)
    art.put(wSite, "dado_rail", sweepMouldingMesh(bolectionProfile(), [vec3(-wallW * 0.5'f32, 1.18'f32, 0.04'f32), vec3(wallW * 0.5'f32, 1.18'f32, 0.04'f32)]), wainscot)

  of wtFrenchArchWindows:
    let nWin = clamp(cfg.windowCount, 1, 3)
    let winW = min(1.58'f32, (wallW - 1.4'f32) / float32(nWin) * 0.62'f32)
    let archR = winW * 0.48'f32
    let sillY = 0.68'f32
    let springY = min(wallH - archR - 0.55'f32, 3.15'f32)
    var ops: seq[WallOpening]
    let span = wallW - 2.2'f32
    for i in 0..<nWin:
      let cx = if nWin == 1: 0.0'f32
               else: -span * 0.5'f32 + (float32(i) + 0.5'f32) * (span / float32(nWin))
      ops.add WallOpening(kind: woSemicircularArch, centerX: cx, sillY: sillY, springY: springY, width: winW, archRise: archR)
    art.addMasonryField(wSite, width = wallW + 0.2'f32, height = wallH + 0.8'f32, wallDepth = 0.36'f32,
                        courseH = 0.42'f32, blockW = 0.78'f32, mortarGap = 0.003'f32,
                        openings = ops, stoneFinish = stone, mortarFinish = mortar,
                        chipAmp = 0.0018'f32, subdivSteps = 2, seed = spec.seed + uint32(ord(side) * 31), emitBacking = false)
    # Recessed mortar backing piers strictly outside the open window cutouts (zero pinhole light leaks!)
    let halfW = wallW * 0.5'f32 + 0.1'f32
    var prevX = -halfW
    for pIdx, op in ops:
      let cutL = op.centerX - op.width * 0.5'f32
      let cutR = op.centerX + op.width * 0.5'f32
      if cutL > prevX + 0.02'f32:
        let pw = cutL - prevX
        art.put(wSite, "mortar_pier_" & $pIdx, blockMesh(vec3(pw, wallH + 0.8'f32, 0.24'f32)),
                mortar, moveBy((prevX + cutL) * 0.5'f32, (wallH + 0.8'f32) * 0.5'f32, -0.18'f32))
      prevX = cutR
    if halfW > prevX + 0.02'f32:
      let pw = halfW - prevX
      art.put(wSite, "mortar_pier_end", blockMesh(vec3(pw, wallH + 0.8'f32, 0.24'f32)),
              mortar, moveBy((prevX + halfW) * 0.5'f32, (wallH + 0.8'f32) * 0.5'f32, -0.18'f32))
    let headerY0 = springY + archR + 0.02'f32
    let headerH = max(0.10'f32, (wallH + 0.8'f32) - headerY0)
    art.put(wSite, "mortar_header", blockMesh(vec3(wallW + 0.2'f32, headerH, 0.24'f32)),
            mortar, moveBy(0'f32, headerY0 + headerH * 0.5'f32, -0.18'f32))
    art.put(wSite, "skirting", sweepMouldingMesh(plinthCapProfile(), [vec3(-wallW * 0.5'f32, 0'f32, 0.03'f32), vec3(wallW * 0.5'f32, 0'f32, 0.03'f32)]), stone)
    for wIdx, op in ops:
      let wx = op.centerX
      let winSite = wSite.child("win_" & $wIdx, moveBy(wx, springY, 0.01'f32))
      art.addMullionedArchWindow(winSite.child("mullions", moveBy(0'f32, 0'f32, -0.06'f32)),
                                 width = winW, rectHeight = springY - sillY, archRise = archR,
                                 ironFinish = iron, glassFinish = glassMat,
                                 mullionCols = 3, transomRows = 4, fanSpokes = 5, emitGlass = false)
      art.put(winSite, "sill", chiseledStoneBlock(vec3(winW + 0.24'f32, 0.085'f32, 0.24'f32), 0.008'f32, 0.0014'f32, 2, spec.seed + uint32(wIdx * 17)),
              stone, moveBy(0'f32, -(springY - sillY) - 0.03'f32, 0.02'f32))
      # Automatic solid dressed stone sill apron (eliminates sky gaps under sills!)
      art.put(winSite, "sill_apron", blockMesh(vec3(winW + 0.12'f32, sillY + 0.04'f32, 0.34'f32)),
              stone, moveBy(0'f32, -(springY - sillY * 0.5'f32), -0.14'f32))
      art.put(winSite, "archivolt", sweepArchMesh(archivoltProfile(), winW + 0.10'f32, archR + 0.04'f32, akSemicircular, 24), stone)
      if cfg.drapes:
        let drapeH = springY + archR + 0.04'f32
        art.addDrapedArchCurtain(wSite.child("drape_L_" & $wIdx, moveBy(wx - winW * 0.58'f32, 0'f32, 0.06'f32)),
                                 width = 0.52'f32, height = drapeH, clothFinish = drapeMat, sideSign = -1.0'f32, seed = float32(wIdx) * 2.1'f32)
        art.addDrapedArchCurtain(wSite.child("drape_R_" & $wIdx, moveBy(wx + winW * 0.58'f32, 0'f32, 0.06'f32)),
                                 width = 0.52'f32, height = drapeH, clothFinish = drapeMat, sideSign =  1.0'f32, seed = float32(wIdx) * 3.7'f32 + 1.0'f32)
    if cfg.streetBackdrop and plainStreet:
      # Glowing panels. Only for finished films that were lit with them.
      let streetWarm = enamel(vec3(0.95, 0.86, 0.70), metal = 0.0'f32, roughness = 0.88'f32, glow = vec3(5.8, 4.7, 3.4))
      let skyGlow = enamel(vec3(0.96, 0.97, 1.0), metal = 0.0'f32, roughness = 0.95'f32, glow = vec3(11.5, 11.2, 10.6))
      let outSite = wSite.child("street_backdrop", moveBy(0'f32, 0'f32, -8.2'f32))
      art.put(outSite, "street_facade", blockMesh(vec3(28.0'f32, 4.5'f32, 0.4'f32)), streetWarm, moveBy(0'f32, 1.85'f32, 0'f32))
      art.put(outSite, "street_cornice", blockMesh(vec3(28.0'f32, 0.24'f32, 0.65'f32)), stone, moveBy(0'f32, 3.92'f32, 0.2'f32))
      for sw in -5..5:
        art.put(outSite, "street_win_" & $sw, blockMesh(vec3(1.1'f32, 1.9'f32, 0.12'f32)), iron, moveBy(float32(sw) * 2.2'f32, 2.1'f32, 0.24'f32))
      art.put(wSite, "sky_haze", blockMesh(vec3(32.0'f32, 4.2'f32, 0.1'f32)), skyGlow, moveBy(0'f32, 5.4'f32, -11.5'f32))
    elif cfg.streetBackdrop:
      # The far side of a street, seen from a floor up and lit by the scene's own
      # sun and sky. Its roofs stay under the sun's path into the room.
      let outSite = wSite.child("street_backdrop", moveBy(0'f32, -3.2'f32, -8.2'f32))
      let seed = spec.seed + uint32(ord(side) * 31)
      for k, kind in [terrace, renderedFlats, terrace]:
        var plan = planBuilding(kind, 9.6'f32, 3'f32, 6.2'f32 + 0.3'f32 * float32((k + ord(side)) mod 3), seed * 7 + uint32(k) + 2, streetLamps)
        plan.roof = flatRoof
        plan.bareRoof = true
        # Pale paint: by day a street is brighter than the room it lights.
        plan.tone = lerp(plan.tone, vec3(0.66, 0.61, 0.52), if k == 1: 0.95'f32 else: 0.80'f32)
        art.putBuilding(outSite, "house_" & $k, building(plan), moveBy(9.6'f32 * float32(k - 1), 0'f32, -1.5'f32))
      art.put(outSite, "street_road", blockMesh(vec3(60'f32, 0.2'f32, 5.6'f32)), weatheredAsphalt(), moveBy(0'f32, -0.14'f32, 4.4'f32))
      art.put(outSite, "street_kerb", blockMesh(vec3(60'f32, 0.2'f32, 1.6'f32)), slabPaving(0.9'f32), moveBy(0'f32, -0.02'f32, 0.8'f32))

  of wtWalnutBoiserie, wtArchedStoneGallery:
    art.put(wSite, "plaster_core", blockMesh(vec3(wallW + 0.30'f32, wallH + 1.2'f32, 0.28'f32)),
            plaster, moveBy(0'f32, (wallH + 1.2'f32) * 0.5'f32, -0.14'f32))
    art.put(wSite, "skirting", sweepMouldingMesh(plinthCapProfile(), [vec3(-wallW * 0.5'f32, 0'f32, 0.04'f32), vec3(wallW * 0.5'f32, 0'f32, 0.04'f32)]), wainscot)
    art.put(wSite, "dado_rail", sweepMouldingMesh(bolectionProfile(), [vec3(-wallW * 0.5'f32, 1.18'f32, 0.04'f32), vec3(wallW * 0.5'f32, 1.18'f32, 0.04'f32)]), wainscot)
    let nPan = max(2, int(round(wallW / 1.85'f32)))
    let panSpan = (wallW - 0.8'f32) / float32(nPan)
    for pIdx in 0..<nPan:
      let px = -(wallW - 0.8'f32) * 0.5'f32 + (float32(pIdx) + 0.5'f32) * panSpan
      var wain = initPanelFrame(panSpan - 0.24'f32, 0.94'f32, wainscot, wainscot, gold, bolectionProfile())
      wain.frameInset = 0.045'f32; wain.zOffset = 0.015'f32
      art.addPanelFrame(wSite.child("wainscot_" & $pIdx, moveBy(px, 0.18'f32, 0.02'f32)), wain)
    if cfg.mirror:
      var mir = initPanelFrame(1.42'f32, 2.02'f32, gold, pal.mirror, gold, bolectionProfile())
      mir.raisedCore = false; mir.coreDepth = 0.016'f32
      mir.cornerRosettes = true; mir.rosetteRadius = 0.030'f32
      mir.crestShell = true; mir.crestVolutes = true; mir.crestScale = 0.76'f32
      art.addPanelFrame(wSite.child("boiserie_mirror", moveBy(0'f32, 1.24'f32, 0.03'f32)), mir)
    if cfg.sconces:
      for sIdx, sgn in [-1'f32, 1'f32]:
        art.addWallSconce(wSite.child("sconce_" & $sIdx, moveBy(sgn * 1.18'f32, 2.05'f32, 0.02'f32)), gold, globe)
    if cfg.mezzanine:
      let mezzY = wallH - 1.35'f32
      art.put(wSite, "mezz_slab", blockMesh(vec3(wallW, 0.24'f32, 1.45'f32), metres(0.010'f32), 2),
              stone, moveBy(0'f32, mezzY - 0.12'f32, 0.72'f32))
      art.put(wSite, "mezz_cornice",
              sweepMouldingMesh(romanticCorniceProfile(), [vec3(-wallW * 0.5'f32, mezzY - 0.24'f32, 1.44'f32),
                                                           vec3( wallW * 0.5'f32, mezzY - 0.24'f32, 1.44'f32)]), stone)
      let colH = mezzY - 0.78'f32
      let colShaft = flutedColumnMesh(height = colH, baseRadius = 0.132'f32, topRadius = 0.115'f32, flutes = 16)
      let colBase = turnedBalusterMesh(pilasterBaseProfile(), sides = 28)
      for cIdx, frac in [-0.36'f32, 0.08'f32, 0.36'f32]:
        let cSite = wSite.child("mezz_col_" & $cIdx, moveBy(frac * wallW, 0'f32, 1.38'f32))
        art.put(cSite, "plinth", blockMesh(vec3(0.36'f32, 0.28'f32, 0.36'f32), metres(0.008'f32), 1), stone, moveBy(0'f32, 0.14'f32, 0'f32))
        art.put(cSite, "base", colBase, stone, moveBy(0'f32, 0.28'f32, 0'f32) * stretch(1.32'f32, 1.12'f32, 1.32'f32))
        art.put(cSite, "shaft", colShaft, stone, moveBy(0'f32, 0.38'f32, 0'f32))
        art.addCorinthianCapital(cSite.child("cap", moveBy(0'f32, 0.38'f32 + colH - 0.04'f32, 0'f32)), shaftRadius = 0.118'f32, height = 0.28'f32, finish = stone)
      art.addBalustrade(wSite.child("mezz_balustrade", moveBy(0'f32, mezzY, 1.40'f32)),
                        vec3(-wallW * 0.44'f32, 0'f32, 0'f32), vec3(wallW * 0.44'f32, 0'f32, 0'f32),
                        height = 0.88'f32, balusterPitch = 0.20'f32, newelWidth = 0.19'f32,
                        maxSpanBetweenNewels = 2.40'f32, stoneFinish = stone, railFinish = walnut, accentFinish = stone)

  of wtFireplaceMantel:
    art.put(wSite, "plaster_core", blockMesh(vec3(wallW + 0.30'f32, wallH + 1.2'f32, 0.28'f32)),
            plaster, moveBy(0'f32, (wallH + 1.2'f32) * 0.5'f32, -0.14'f32))
    art.put(wSite, "skirting", sweepMouldingMesh(plinthCapProfile(), [vec3(-wallW * 0.5'f32, 0'f32, 0.04'f32), vec3(wallW * 0.5'f32, 0'f32, 0.04'f32)]), wainscot)
    art.addStyledFireplaceMantel(wSite.child("hearth", moveBy(0'f32, 0'f32, 0.02'f32)), style = spec.style)
    if cfg.sconces:
      for sIdx, sgn in [-1'f32, 1'f32]:
        art.addWallSconce(wSite.child("sconce_" & $sIdx, moveBy(sgn * 1.42'f32, 2.08'f32, 0.02'f32)), gold, globe)

proc buildArchitecturalRoom*(art: var Sculpture, site: Mount, spec: RoomSpec,
                             overrides: RoomOverrides): BuiltRoom {.discardable.} =
  ## Compiles a full 360°-enclosed, human-scale Romantic architectural interior from `RoomSpec`
  ## with progressive-disclosure `RoomOverrides` (custom material palette and/or per-wall builders),
  ## returning `BuiltRoom` wall mounts, practical light anchors, window sides, and keep-outs.
  result = roomAnchors(spec, site)
  let pal = makeCraftPalette(spec.style)
  let rpal = if overrides.hasPalette: overrides.palette else: defaultRoomPalette(spec.style)
  let stone = craftCarvedTrim()
  let mortar = craftDarkMortar()
  let plaster = rpal.plaster
  let walnut = rpal.walnut
  let gold = rpal.brass
  let nero = rpal.darkMarble
  let iron = craftForgedIron()
  let globe = opalLampGlobe(1.0'f32)

  let hw = spec.width * 0.5'f32
  let hd = spec.depth * 0.5'f32

  # 1. Grounded Inlaid Floor
  case spec.floor
  of fkInlaidMarble:
    art.addInlaidMarbleFloor(site.child("floor", moveBy(0'f32, 0'f32, 0'f32)),
                             width = spec.width + 0.6'f32, depth = spec.depth + 0.6'f32,
                             tileSize = spec.tileSize, lightTile = rpal.marbleFloor, darkTile = nero,
                             groutFinish = mortar, groutGap = 0.006'f32, seed = spec.seed)
  of fkWarmWalnut:
    art.put(site, "walnut_floor", blockMesh(vec3(spec.width + 0.6'f32, 0.10'f32, spec.depth + 0.6'f32)),
            walnut, moveBy(0'f32, -0.05'f32, 0'f32))

  # 2. All 4 Walls (Guaranteed 360° Enclosure — With Per-Wall Custom Builder Escape Hatches!)
  let wallTransforms = roomWallMetrics(spec)
  for side in WallSide:
    let wSite = result.walls[side]
    if overrides.wallBuilders[side] != nil:
      overrides.wallBuilders[side](art, wSite, spec, rpal)
    else:
      art.buildRoomWall(wSite, side, spec.walls[side],
                        wallTransforms[side].span, spec.height, spec, pal, rpal,
                        stone, mortar, iron, globe,
                        overrides.plainStreet or defined(sculptPristine), overrides.streetLamps)

  # 3. Structural Ceiling (Groin Vaults / Ribbed Dome / Coffered Walnut) + Suspended Chandelier
  var chAnchorY = spec.height
  case spec.ceiling
  of ckGroinVault:
    let bays = max(1, spec.vaultBays)
    let bayD = spec.depth / float32(bays)
    let rise = min(1.55'f32, spec.width * 0.20'f32)
    let springY = spec.height - rise * 0.55'f32
    for b in 0..<bays:
      let bz = -hd + (float32(b) + 0.5'f32) * bayD
      art.addGroinVault(site.child("vault_" & $b, moveBy(0'f32, springY, bz)),
                        spanX = spec.width, spanZ = bayD, rise = rise,
                        webFinish = plaster, ribFinish = stone, bossFinish = gold,
                        pointed = false, ribWidth = 0.17'f32, ribDepth = 0.12'f32)
    chAnchorY = springY + rise - 0.10'f32
  of ckRibbedDome:
    let rad = min(hw, hd) * 0.92'f32
    let rise = rad * 0.68'f32
    let springY = spec.height - rise * 0.45'f32
    art.put(site, "dome_spandrel_deck", blockMesh(vec3(spec.width + 0.4'f32, 0.18'f32, spec.depth + 0.4'f32)),
            plaster, moveBy(0'f32, springY + rise + 0.20'f32, 0'f32))
    art.addRibbedDome(site.child("cupola_dome", moveBy(0'f32, springY, 0'f32)),
                      radius = rad, rise = rise, oculusRadius = rad * 0.24'f32, numRibs = 12,
                      shellFinish = plaster, ribFinish = stone, accentFinish = gold)
    chAnchorY = springY + rise - 0.15'f32
  of ckCoffered:
    let cols = max(2, int(round(spec.width / 1.95'f32)))
    let rows = max(2, int(round(spec.depth / 2.25'f32)))
    art.addCofferedCeiling(site.child("coffered_ceiling", moveBy(0'f32, spec.height - 0.22'f32, 0'f32)),
                           width = spec.width + 0.2'f32, depth = spec.depth + 0.2'f32,
                           cols = cols, rows = rows,
                           beamFinish = walnut, panelFinish = plaster, rosetteFinish = gold)
    chAnchorY = spec.height - 0.04'f32

  if spec.chandelier:
    let drop = clamp(chAnchorY - 2.95'f32, 0.85'f32, 2.55'f32)
    art.addBrassChandelier(site.child("chandelier", moveBy(0'f32, chAnchorY, 0'f32)),
                           dropHeight = drop, ringRadius = 0.60'f32, arms = 8,
                           brassFinish = gold, globeGlowFinish = globe)

proc buildArchitecturalRoom*(art: var Sculpture, site: Mount, spec: RoomSpec) =
  ## Compiles a full 360°-enclosed, human-scale Romantic architectural interior from `RoomSpec`.
  discard buildArchitecturalRoom(art, site, spec, RoomOverrides())

# ---------------------------------------------------------------------------
# 5. Compile-Time Validated `architecturalRoom` Metaprogramming Macro
# ---------------------------------------------------------------------------
proc tryRoomFloat(n: NimNode): tuple[ok: bool, val: float64] {.compileTime.} =
  case n.kind
  of nnkFloatLit..nnkFloat64Lit: (true, n.floatVal)
  of nnkIntLit..nnkUInt64Lit: (true, float64(n.intVal))
  of nnkPrefix:
    if n.len == 2 and n[0].kind == nnkIdent:
      let inner = tryRoomFloat(n[1])
      if inner.ok:
        if n[0].strVal == "-": return (true, -inner.val)
        if n[0].strVal == "+": return (true, inner.val)
    (false, 0.0)
  of nnkDotExpr:
    if n.len == 2 and n[1].kind == nnkIdent:
      let inner = tryRoomFloat(n[0])
      if inner.ok:
        case n[1].strVal
        of "mm": return (true, inner.val * 0.001)
        of "cm": return (true, inner.val * 0.01)
        of "m": return (true, inner.val)
        else: discard
    (false, 0.0)
  else: (false, 0.0)

proc parseRoomHeader(head: NimNode): tuple[isPub: bool, name: NimNode] {.compileTime.} =
  if head.kind == nnkIdent: return (false, head)
  if head.kind in {nnkCommand, nnkCall} and head.len == 2 and head[0].kind == nnkIdent and head[0].strVal == "pub":
    return (true, head[1])
  if head.kind == nnkPostfix and head.len == 2 and head[0].strVal == "*":
    return (true, head[1])
  error("Expected `architecturalRoom <name>:` or `architecturalRoom pub <name>:`", head)

macro architecturalRoom*(head: untyped, body: untyped): untyped =
  ## Compile-time checked declarative interior room DSL.
  ## Enforces monumental human-scale proportions (prevents "dollhouse" ceilings/mezzanines)
  ## and lowers to a zero-overhead `proc <name>(art: var Sculpture, site: Mount)` plus
  ## `func <name>Spec(): RoomSpec`.
  let (isPub, nameNode) = parseRoomHeader(head)
  if body.kind != nnkStmtList or body.len == 0:
    error("architecturalRoom body cannot be empty", body)

  let specSym = genSym(nskVar, "roomSpec")
  var initStmts = newStmtList()
  let nameLit = newLit(nameNode.strVal)
  initStmts.add quote do:
    var `specSym` = defaultRoomSpec(`nameLit`)

  var knownH = (ok: true, val: 4.8)
  var hasMezz = false
  var mezzNode: NimNode = nil
  var seenSides = initHashSet[string]()
  var seenFields = initHashSet[string]()

  for st in body:
    if st.kind == nnkCommentStmt: continue
    if st.kind == nnkAsgn and st[0].kind == nnkIdent:
      let k = st[0].strVal
      if seenFields.containsOrIncl(k):
        error("Duplicate architecturalRoom directive `" & k & "`", st)
      let v = st[1]
      case k
      of "style":
        initStmts.add quote do: `specSym`.style = `v`
      of "size":
        if v.kind != nnkTupleConstr or v.len != 3:
          error("`size` expects a 3-tuple `(width, depth, height)` in metres", v)
        let cw = tryRoomFloat(v[0]); let cd = tryRoomFloat(v[1]); let ch = tryRoomFloat(v[2])
        if cw.ok and cw.val < 4.0:
          error("Compile-time scale error: room width (" & $cw.val & "m) must be >= 4.0m to avoid cramped diorama proportions", v[0])
        if cd.ok and cd.val < 4.0:
          error("Compile-time scale error: room depth (" & $cd.val & "m) must be >= 4.0m", v[1])
        if ch.ok and ch.val < 3.4:
          error("Compile-time scale error: room height (" & $ch.val & "m) must be >= 3.4m for monumental classical proportions", v[2])
        if ch.ok: knownH = ch
        let wN = v[0]; let dN = v[1]; let hN = v[2]
        initStmts.add quote do:
          `specSym`.width = float32(`wN`)
          `specSym`.depth = float32(`dN`)
          `specSym`.height = float32(`hN`)
      of "ceiling":
        initStmts.add quote do: `specSym`.ceiling = `v`
      of "vaultBays":
        initStmts.add quote do: `specSym`.vaultBays = `v`
      of "chandelier":
        initStmts.add quote do: `specSym`.chandelier = `v`
      of "floor":
        initStmts.add quote do: `specSym`.floor = `v`
      of "tileSize":
        let ct = tryRoomFloat(v)
        if ct.ok and (ct.val < 0.25 or ct.val > 1.5):
          error("Compile-time scale error: `tileSize` must be in [0.25m .. 1.5m]", v)
        initStmts.add quote do: `specSym`.tileSize = float32(`v`)
      of "seed":
        initStmts.add quote do: `specSym`.seed = uint32(`v`)
      else:
        error("Unknown architecturalRoom field `" & k & "`", st)

    elif st.kind == nnkCommand and st.len >= 3 and st[0].kind == nnkIdent and st[0].strVal == "wall":
      # Syntax: `wall left: frenchArchWindows(count = 2, drapes = true)`
      let sideIdent = st[1]
      if sideIdent.kind != nnkIdent:
        error("Expected wall side (`left`, `right`, `back`, or `rear`)", sideIdent)
      let sName = sideIdent.strVal
      if seenSides.containsOrIncl(sName):
        error("Duplicate wall declaration for `" & sName & "`", sideIdent)
      let sideEnum = case sName
        of "left": ident("wsLeft")
        of "right": ident("wsRight")
        of "back": ident("wsBack")
        of "rear": ident("wsRear")
        else:
          error("Unknown wall side `" & sName & "` (expected left, right, back, or rear)", sideIdent)
      var callNode = st[2]
      if callNode.kind == nnkStmtList and callNode.len == 1:
        callNode = callNode[0]
      if callNode.kind notin {nnkCall, nnkIdent}:
        error("Expected wall treatment call (e.g. `frenchArchWindows(...)`, `walnutBoiserie(...)`, `fireplaceMantel(...)`, `enclosedPlaster()`)", callNode)
      let treatName = if callNode.kind == nnkIdent: callNode.strVal else: callNode[0].strVal
      let treatEnum = case treatName
        of "enclosedPlaster": ident("wtEnclosedPlaster")
        of "frenchArchWindows": ident("wtFrenchArchWindows")
        of "walnutBoiserie": ident("wtWalnutBoiserie")
        of "fireplaceMantel": ident("wtFireplaceMantel")
        of "archedStoneGallery": ident("wtArchedStoneGallery")
        else:
          error("Unknown wall treatment `" & treatName & "`", callNode)
      var wcStmts = newStmtList()
      wcStmts.add quote do:
        `specSym`.walls[`sideEnum`] = WallConfig(treatment: `treatEnum`, windowCount: 2, drapes: true, streetBackdrop: true)
      if callNode.kind == nnkCall:
        for i in 1..<callNode.len:
          let arg = callNode[i]
          if arg.kind != nnkExprEqExpr or arg[0].kind != nnkIdent:
            error("Wall treatment arguments must be named `key = value`", arg)
          let ak = arg[0].strVal
          let av = arg[1]
          case ak
          of "count", "windowCount":
            wcStmts.add quote do: `specSym`.walls[`sideEnum`].windowCount = `av`
          of "drapes":
            wcStmts.add quote do: `specSym`.walls[`sideEnum`].drapes = `av`
          of "streetBackdrop":
            wcStmts.add quote do: `specSym`.walls[`sideEnum`].streetBackdrop = `av`
          of "mirror":
            wcStmts.add quote do: `specSym`.walls[`sideEnum`].mirror = `av`
          of "mezzanine":
            if av.kind == nnkIdent and av.strVal == "true":
              hasMezz = true
              mezzNode = arg
            wcStmts.add quote do: `specSym`.walls[`sideEnum`].mezzanine = `av`
          of "sconces":
            wcStmts.add quote do: `specSym`.walls[`sideEnum`].sconces = `av`
          else:
            error("Unknown wall treatment option `" & ak & "`", arg)
      initStmts.add wcStmts
    else:
      error("Expected `field = value` or `wall <side>: <treatment>(...)` inside architecturalRoom", st)

  if hasMezz and knownH.ok and knownH.val < 4.6:
    error("Compile-time headroom error: `mezzanine = true` requires room height >= 4.6m (got " &
          $knownH.val & "m) to avoid cramped dollhouse proportions", mezzNode)

  let specFnName = ident(nameNode.strVal & "Spec")
  let exportedProc = if isPub: postfix(nameNode, "*") else: nameNode
  let exportedSpec = if isPub: postfix(specFnName, "*") else: specFnName
  let artSym = ident("art")
  let siteSym = ident("site")
  let ovSym = ident("overrides")

  result = quote do:
    func `exportedSpec`(): RoomSpec =
      `initStmts`
      `specSym`

    proc `exportedProc`(`artSym`: var Sculpture, `siteSym`: Mount) =
      buildArchitecturalRoom(`artSym`, `siteSym`, `specFnName`())

    proc `exportedProc`(`artSym`: var Sculpture, `siteSym`: Mount,
                        `ovSym`: RoomOverrides): BuiltRoom {.discardable.} =
      buildArchitecturalRoom(`artSym`, `siteSym`, `specFnName`(), `ovSym`)
