## Sunlit Grand Parisian Café — Real Photographic Daylight, True Scale & Lived-In Primitives
##
## Solves the "PS4 game level" problem systematically through compounding primitives:
##   1. Real open French mullioned arched windows (`addMullionedArchWindow(..., emitGlass = false)`)
##      with blindingly bright outdoor sky portals (`lightPanel`) + low-angle morning sunlight
##      casting genuine crisp window-mullion sunbeams across the inlaid checkerboard floor & table!
##   2. Physically motivated warm interior light from a real suspended Parisian brass chandelier
##      (`addBrassChandelier` with glowing incandescent opal glass globes).
##   3. True full-scale European proportions (4.2m slender fluted stone colonnade with monolithic
##      carved stone capitals, tall groin-vaulted plaster bays, elevated rear mezzanine balustrade).
##   4. Complete 360° enclosed architectural room so the antique gilded mirror reflects real
##      paneled walls, sunlit windows, and chandelier globes (zero exterior skybox void!).
##   5. Asymmetric lived-in human storytelling: askew bentwood `addParisianChair`s, draped linen
##      window curtains (`addDrapedArchCurtain`), real `sculpt/cafecraft` pastry & coffee service,
##      and a backlit fresh floral `bouquet` on the sunlit marble table — shot on 35mm & 50mm lenses!
import std/[os, math, monotimes, times, strutils]
import ../../src/sculpt/[environment, craft, ornament_ops, craft_materials, cafecraft, bouquet]
from ../../src/sculpt/denoise import denoise, cinematic

craftMaterial parisianCreamPorcelain:
  substrate terracotta(clay = vec3(0.58, 0.54, 0.48))
  patina glazeBreak(glaze = vec3(0.84, 0.81, 0.74), highlight = vec3(0.92, 0.90, 0.85), breakEdge = 0.22)
  seed = 1411'u32

craftMaterial cafeBrushedSilver:
  substrate castMetal(base = vec3(0.76, 0.76, 0.74), highlight = vec3(0.94, 0.94, 0.92), roughness = 0.18, metal = 0.96)
  seed = 1451'u32

material warmVaultPlaster:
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

material goldenCroissantCrust:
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

material cafeLinenCloth:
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

material drapedWindowLinen:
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

material clearBistroGlass:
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

material richEspressoFoam:
  stationary
  base:
    albedo = vec3(0.10, 0.044, 0.016)
    roughness = 0.18
    metal = 0.0
    coat = 0.85
    coatRoughness = 0.08

proc espressoMugBodyMesh(): Mesh =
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

proc tableVaseMesh(): Mesh =
  ## Smoothly turned ceramic table vase (48 radial x 32 vertical cosine-interpolated stations).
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

proc pastryPlateMesh(): Mesh =
  const prof = [
    (0.001'f32, 0.000'f32), (0.062'f32, 0.000'f32), (0.068'f32, 0.004'f32),
    (0.104'f32, 0.012'f32), (0.114'f32, 0.018'f32), (0.112'f32, 0.020'f32),
    (0.098'f32, 0.014'f32), (0.064'f32, 0.006'f32), (0.001'f32, 0.005'f32)
  ]
  var section: seq[Profile]
  for p in prof: section.add (p[0], p[1])
  result = revolve(section, 48)
  result.validate()

environment pub vaultedCafeRotundaEnv:
  params:
    seed: uint32 = 2026'u32

  climate:
    # Real low-angle golden Parisian morning sun streaming DIRECTLY through the open left French windows!
    sunDir = unit(vec3(-0.78, 0.42, -0.22))
    sunColor = vec3(38.0, 27.5, 16.5)
    sunDiameter = 1.4
    sunKelvin = 4600.0
    spectral = true
    entropyRadius = 0.09
    skyHorizon = vec3(7.2, 6.5, 5.6)
    skyZenith = vec3(2.4, 3.8, 6.2)
    ambient = vec3(0.010, 0.013, 0.018)
    exposure = 0.88
    film = fmAgXPunchy
    bounces = 4
    bloom = 0.048
    halation = 0.036
    grain = 0.008
    vignette = 0.24
    contactRange = 0.48
    extinction = vec3(0.009, 0.0075, 0.006)
    hazeStart = 1.6

  marks:
    cafeAnchor:
      at = worldPoint(-0.45, 1.38, -0.45)
      facing = worldDirection(0, 0, 1)
    tableHero:
      at = worldPoint(-0.55, 0.84, 0.65)
      facing = worldDirection(0, 0, 1)

  # ZERO fake floating game-engine spotlights — ALL light comes from real outdoor sky/sun
  # pouring through the open arched windows + the real glowing chandelier globes!
  lights:
    point "chandelierWarm":
      at = worldPoint(0.15, 3.05, -0.35)
      power = vec3(42.0, 26.0, 11.0)
      radius = 0.35

  setups:
    rotundaHero:
      # Authentic 35mm cinema composition: off-center human-eye perspective looking diagonally
      # across the sunlit marble café table & askew Parisian chairs toward the blazing French
      # arched windows, hanging brass chandelier, groin-vault ribs & elevated rear balustrade!
      eye = worldPoint(2.25, 1.48, 3.65)
      aim = cafeAnchor
      aimOffset = vec3(-0.28, 0.12, -0.25)
      focus = tableHero
      mm = 32.0
      stop = 4.0
      duration = 1.0

    bistroBalustradeMacro:
      # Intimate 50mm f/2.8 cinema prime framing the sunlit Verde Alpi marble table, croissant,
      # coffee mug, Picardie glass & backlit fresh floral bouquet against glowing arched mullions!
      eye = worldPoint(0.74, 1.08, 1.88)
      aim = tableHero
      aimOffset = vec3(-0.08, 0.02, -0.05)
      focus = tableHero
      mm = 48.0
      stop = 2.8
      duration = 1.0

  static:
    let pal = makeCraftPalette(baroqueMuseumStyle())
    let stone = craftCarvedTrim()
    let mortar = craftDarkMortar()
    let plaster = warmVaultPlaster()
    let walnut = burledFrenchWalnut()
    let gold = gildedAntiqueBoleGold()
    let verde = verdeAlpiMarble()
    let nero = neroMarquinaMarble()
    let iron = craftForgedIron()
    let oxblood = tuftedOxbloodLeather()
    let rodin = rodinVerdigrisBronze()
    let porcelain = parisianCreamPorcelain()
    let silver = cafeBrushedSilver()
    let pastry = goldenCroissantCrust()
    let linen = cafeLinenCloth()
    let drapeMat = drapedWindowLinen()
    let bistroGlass = clearBistroGlass()
    let espresso = richEspressoFoam()
    let opalGlobe = enamel(vec3(1.0, 0.88, 0.68), metal = 0.0'f32, roughness = 0.35'f32, glow = vec3(14.0, 8.8, 3.8))

    # 1. Full-Scale Inlaid Checkerboard Marble Floor (`addInlaidMarbleFloor`)
    art.addInlaidMarbleFloor(rootMount.child("checker_floor", moveBy(0'f32, 0'f32, 0.6'f32)),
                             width = 8.4'f32, depth = 10.6'f32, tileSize = 0.62'f32,
                             lightTile = pal.marble, darkTile = nero, groutFinish = mortar, groutGap = 0.006'f32, seed = params.seed)

    # 2. LEFT WALL (`x = -3.65m`): Two Tall OPEN Sunlit French Arched Windows (`addMasonryField` + `addMullionedArchWindow` + `addDrapedArchCurtain`)!
    let leftSite = rootMount.child("left_window_wall", moveBy(-3.65'f32, 0'f32, 0.6'f32) * yaw(radians(float32(PI) * 0.5'f32)))
    let winOps = [
      WallOpening(kind: woSemicircularArch, centerX: -1.65'f32, sillY: 0.68'f32, springY: 3.15'f32, width: 1.56'f32, archRise: 0.76'f32),
      WallOpening(kind: woSemicircularArch, centerX:  1.45'f32, sillY: 0.68'f32, springY: 3.15'f32, width: 1.56'f32, archRise: 0.76'f32)
    ]
    # Tight 3mm hairline dressed Lutetian limestone ashlar (no black cartoon outlines!)
    art.addMasonryField(leftSite, width = 9.8'f32, height = 5.4'f32, wallDepth = 0.36'f32,
                        courseH = 0.42'f32, blockW = 0.78'f32, mortarGap = 0.003'f32,
                        openings = winOps, stoneFinish = stone, mortarFinish = mortar,
                        chipAmp = 0.0018'f32, subdivSteps = 2, seed = params.seed, emitBacking = false)
    art.put(leftSite, "skirting", sweepMouldingMesh(plinthCapProfile(), [vec3(-4.9'f32, 0'f32, 0.03'f32), vec3(4.9'f32, 0'f32, 0.03'f32)]), stone)
    # Recessed deep limestone jambs & sills + OPEN 3D dark wrought-iron mullions + tall draped linen curtains!
    for wIdx, wx in [-1.65'f32, 1.45'f32]:
      let wSite = leftSite.child("french_win_" & $wIdx, moveBy(wx, 3.15'f32, 0.01'f32))
      art.addMullionedArchWindow(wSite.child("iron_mullions", moveBy(0'f32, 0'f32, -0.06'f32)),
                                 width = 1.56'f32, rectHeight = 2.47'f32, archRise = 0.76'f32,
                                 ironFinish = iron, glassFinish = bistroGlass,
                                 mullionCols = 3, transomRows = 4, fanSpokes = 5, emitGlass = false)
      art.put(wSite, "sill", chiseledStoneBlock(vec3(1.82'f32, 0.085'f32, 0.24'f32), 0.008'f32, 0.0014'f32, 2, 411'u32 + uint32(wIdx)),
              stone, moveBy(0'f32, -2.50'f32, 0.02'f32))
      # Solid dressed limestone apron wall sealing cleanly under the sill down to the floor (zero sky leak!)
      art.put(wSite, "sill_apron", blockMesh(vec3(1.68'f32, 0.72'f32, 0.34'f32)), stone, moveBy(0'f32, -2.86'f32, -0.14'f32))
      art.put(wSite, "archivolt", sweepArchMesh(archivoltProfile(), 1.66'f32, 0.80'f32, akSemicircular, 24), stone)
      # Floor-to-ceiling gathered heavy linen curtains framing each arched window!
      art.addDrapedArchCurtain(leftSite.child("curtain_L_" & $wIdx, moveBy(wx - 0.92'f32, 0.0'f32, 0.06'f32)),
                               width = 0.52'f32, height = 3.92'f32, clothFinish = drapeMat, sideSign = -1.0'f32, seed = float32(wIdx) * 2.1'f32)
      art.addDrapedArchCurtain(leftSite.child("curtain_R_" & $wIdx, moveBy(wx + 0.92'f32, 0.0'f32, 0.06'f32)),
                               width = 0.52'f32, height = 3.92'f32, clothFinish = drapeMat, sideSign =  1.0'f32, seed = float32(wIdx) * 3.7'f32 + 1.0'f32)

    # Distant Sunlit Parisian Street Facade & Bright Morning Sky Haze visible in creamy bokeh outside
    # the open French windows (sits at x = -11.5m, below the incoming sunbeam height y = 6.6m so
    # direct morning sunlight pours 100% unobstructed through the window mullions!)
    let streetWarm = enamel(vec3(0.95, 0.86, 0.70), metal = 0.0'f32, roughness = 0.88'f32, glow = vec3(5.8, 4.7, 3.4))
    let skyGlow = enamel(vec3(0.96, 0.97, 1.0), metal = 0.0'f32, roughness = 0.95'f32, glow = vec3(11.5, 11.2, 10.6))
    let streetSite = rootMount.child("paris_street_across", moveBy(-11.8'f32, 0'f32, 0.6'f32) * yaw(radians(float32(PI) * 0.5'f32)))
    art.put(streetSite, "street_facade", blockMesh(vec3(16.0'f32, 4.4'f32, 0.4'f32)), streetWarm, moveBy(0'f32, 1.8'f32, 0'f32))
    # Subtle cornice & dark Parisian shutter silhouettes on the distant facade for realistic outdoor bokeh!
    art.put(streetSite, "street_cornice", blockMesh(vec3(16.0'f32, 0.24'f32, 0.65'f32)), stone, moveBy(0'f32, 3.85'f32, 0.2'f32))
    for sw in -3..3:
      art.put(streetSite, "street_win_" & $sw, blockMesh(vec3(1.1'f32, 1.9'f32, 0.12'f32)), iron, moveBy(float32(sw) * 2.1'f32, 2.1'f32, 0.24'f32))
    # Bright hazy morning sky strip above the opposite roofline (well behind at x = -15.5m, stays below direct sun at y < 7.8m!)
    art.put(rootMount, "morning_sky_haze", blockMesh(vec3(0.1'f32, 3.8'f32, 18.0'f32)), skyGlow, moveBy(-15.5'f32, 5.4'f32, 0.6'f32))

    # 3. BACK SALON WALL (`z = -3.85m`): Warm Dressed Stone + Burled Walnut Boiserie Wainscoting + Antique Gilded Mirror!
    let backSite = rootMount.child("back_salon_wall", moveBy(0'f32, 0'f32, -3.85'f32))
    art.put(backSite, "plaster_backing", blockMesh(vec3(8.4'f32, 5.8'f32, 0.28'f32)), plaster, moveBy(0'f32, 2.9'f32, -0.14'f32))
    art.put(backSite, "skirting", sweepMouldingMesh(plinthCapProfile(), [vec3(-4.1'f32, 0'f32, 0.04'f32), vec3(4.1'f32, 0'f32, 0.04'f32)]), walnut)
    art.put(backSite, "dado_rail", sweepMouldingMesh(bolectionProfile(), [vec3(-4.1'f32, 1.18'f32, 0.04'f32), vec3(4.1'f32, 1.18'f32, 0.04'f32)]), walnut)
    for bIdx, bx in [-2.45'f32, -0.85'f32, 0.85'f32, 2.45'f32]:
      var wain = initPanelFrame(1.38'f32, 0.94'f32, walnut, walnut, gold, bolectionProfile())
      wain.frameInset = 0.045'f32; wain.zOffset = 0.015'f32
      art.addPanelFrame(backSite.child("wainscot_" & $bIdx, moveBy(bx, 0.18'f32, 0.02'f32)), wain)

    # Tall antique Parisian wall mirror (`addPanelFrame` with delicate champagne-gold patina!)
    var salonMir = initPanelFrame(1.42'f32, 2.05'f32, gold, pal.mirror, gold, bolectionProfile())
    salonMir.raisedCore = false; salonMir.coreDepth = 0.016'f32
    salonMir.cornerRosettes = true; salonMir.rosetteRadius = 0.032'f32
    salonMir.crestShell = true; salonMir.crestVolutes = true; salonMir.crestScale = 0.78'f32
    art.addPanelFrame(backSite.child("salon_mirror", moveBy(-0.55'f32, 1.24'f32, 0.03'f32)), salonMir)

    # Elevated Real-Scale Mezzanine Gallery Balcony (`y = 3.55m`) across the far rear wall!
    let mezzY = 3.55'f32
    let mezzZ = -2.45'f32
    art.put(rootMount, "mezzanine_slab", blockMesh(vec3(8.2'f32, 0.24'f32, 1.50'f32), metres(0.010'f32), 2),
            stone, moveBy(0'f32, mezzY - 0.12'f32, -3.15'f32))
    art.put(rootMount, "mezzanine_cornice",
            sweepMouldingMesh(romanticCorniceProfile(), [vec3(-4.1'f32, mezzY - 0.24'f32, mezzZ + 0.06'f32),
                                                         vec3( 4.1'f32, mezzY - 0.24'f32, mezzZ + 0.06'f32)]), stone)
    let smallRos = carvedRosetteMesh(0.028'f32, 0.014'f32, 16)
    art.stampAlong(rootMount, "mezz_frieze_ros",
                   vec3(-3.4'f32, mezzY - 0.12'f32, mezzZ + 0.24'f32),
                   vec3( 3.4'f32, mezzY - 0.12'f32, mezzZ + 0.24'f32),
                   pitch = 0.44'f32,
                   emit = proc(a: var Sculpture, slot: Mount, f: StampFrame) =
                     a.put(slot, "r", smallRos, stone))
    # Monolithic carved stone slender fluted columns supporting the high mezzanine (`3.4m` clear!)
    let colShaft = flutedColumnMesh(height = 2.68'f32, baseRadius = 0.135'f32, topRadius = 0.118'f32, flutes = 16)
    let colBase = turnedBalusterMesh(pilasterBaseProfile(), sides = 28)
    for cIdx, cx in [-2.35'f32, 0.45'f32, 2.85'f32]:
      let cSite = rootMount.child("col_" & $cIdx, moveBy(cx, 0'f32, mezzZ))
      art.put(cSite, "plinth", blockMesh(vec3(0.38'f32, 0.30'f32, 0.38'f32), metres(0.008'f32), 1), stone, moveBy(0'f32, 0.15'f32, 0'f32))
      art.put(cSite, "base", colBase, stone, moveBy(0'f32, 0.30'f32, 0'f32) * stretch(1.35'f32, 1.15'f32, 1.35'f32))
      art.put(cSite, "shaft", colShaft, stone, moveBy(0'f32, 0.40'f32, 0'f32))
      # Monolithic carved stone capital matching the column shaft (authentic Parisian limestone!)
      art.addCorinthianCapital(cSite.child("cap", moveBy(0'f32, 3.04'f32, 0'f32)), shaftRadius = 0.122'f32, height = 0.28'f32, finish = stone)

    art.addBalustrade(rootMount.child("mezz_balustrade", moveBy(0'f32, mezzY, mezzZ + 0.02'f32)),
                      vec3(-3.45'f32, 0'f32, 0'f32), vec3(3.45'f32, 0'f32, 0'f32),
                      height = 0.88'f32, balusterPitch = 0.20'f32, newelWidth = 0.19'f32,
                      maxSpanBetweenNewels = 2.40'f32,
                      stoneFinish = stone, railFinish = walnut, accentFinish = stone)

    # 4. RIGHT WALL & COMPLETE CAMERA-SIDE REAR WALL (`z = +5.6m`) — 360° Enclosed Room (ZERO Mirror Void!)
    art.put(rootMount, "right_wall", blockMesh(vec3(0.28'f32, 6.2'f32, 10.6'f32)), plaster, moveBy(3.95'f32, 3.1'f32, 0.8'f32))
    art.put(rootMount, "camera_rear_wall", blockMesh(vec3(8.6'f32, 6.2'f32, 0.28'f32)), plaster, moveBy(0'f32, 3.1'f32, 5.65'f32))
    art.put(rootMount, "camera_rear_dado", blockMesh(vec3(8.4'f32, 1.25'f32, 0.08'f32)), walnut, moveBy(0'f32, 0.625'f32, 5.48'f32))

    # 5. SOARING GROIN-VAULTED CEILING (`addGroinVault`) + REAL SUSPENDED BRASS CHANDELIER (`addBrassChandelier`)!
    art.addGroinVault(rootMount.child("main_groin_vault", moveBy(0.15'f32, 4.25'f32, -0.35'f32)),
                      spanX = 7.6'f32, spanZ = 5.4'f32, rise = 1.45'f32,
                      webFinish = plaster, ribFinish = stone, bossFinish = gold,
                      pointed = false, ribWidth = 0.18'f32, ribDepth = 0.13'f32)
    art.addGroinVault(rootMount.child("front_groin_vault", moveBy(0.15'f32, 4.25'f32, 4.95'f32)),
                      spanX = 7.6'f32, spanZ = 5.4'f32, rise = 1.45'f32,
                      webFinish = plaster, ribFinish = stone, bossFinish = gold,
                      pointed = false, ribWidth = 0.18'f32, ribDepth = 0.13'f32)
    art.put(rootMount, "rear_vault_seal", blockMesh(vec3(8.4'f32, 0.20'f32, 2.2'f32)), plaster, moveBy(0'f32, 5.45'f32, -3.2'f32))

    # Hanging Parisian Brass Chandelier suspended from the main vault boss with glowing opal globes!
    art.addBrassChandelier(rootMount.child("hero_chandelier", moveBy(0.15'f32, 5.55'f32, -0.35'f32)),
                           dropHeight = 2.48'f32, ringRadius = 0.62'f32, arms = 8,
                           brassFinish = gold, globeGlowFinish = opalGlobe)

    # 6. ASYMMETRIC, LIVED-IN FOREGROUND CAFÉ TABLE + ASKEW PARISIAN CHAIRS + REAL `cafecraft` & `bouquet`!
    let tblSite = rootMount.child("hero_bistro_table", moveBy(-0.55'f32, 0.0'f32, 0.65'f32) * yaw(radians(-0.18'f32)))
    let tblH = 0.76'f32
    art.addTurnedBistroTable(tblSite, width = 1.12'f32, depth = 0.74'f32, height = tblH,
                             topFinish = verde, woodFinish = walnut, brassFinish = gold)
    # Two Parisian bentwood chairs pulled organically askew around the sunlit table!
    art.addParisianChair(tblSite.child("chair_left", moveBy(-0.44'f32, 0'f32, -0.58'f32) * yaw(radians(0.46'f32))),
                         woodFinish = walnut, seatFinish = oxblood, brassFinish = gold)
    art.addParisianChair(tblSite.child("chair_right", moveBy(0.42'f32, 0'f32, -0.52'f32) * yaw(radians(-0.28'f32))),
                         woodFinish = walnut, seatFinish = oxblood, brassFinish = gold)

    # Real `sculpt/cafecraft` breakfast service + backlit fresh floral `bouquet` on top of the marble slab!
    let topSite = tblSite.child("cafe_service", moveBy(0'f32, tblH, 0'f32))
    let mugSite = topSite.child("espresso_mug", moveBy(-0.20'f32, 0.0'f32, 0.08'f32) * yaw(radians(0.55'f32)))
    art.put(mugSite, "body", espressoMugBodyMesh(), porcelain)
    art.put(mugSite, "handle", pulledMugHandle(), porcelain)
    let coffeeDisc = revolve(@[(0.001'f32, 0.0'f32), (0.0365'f32, 0.0'f32), (0.0365'f32, 0.003'f32), (0.001'f32, 0.003'f32)], 32)
    art.put(mugSite, "coffee", coffeeDisc, espresso, moveBy(0'f32, 0.072'f32, 0'f32))

    art.put(topSite, "picardie_glass", picardieTumbler(), bistroGlass, moveBy(-0.02'f32, 0.0'f32, -0.10'f32))

    let plateSite = topSite.child("pastry_plate", moveBy(0.14'f32, 0.0'f32, 0.06'f32) * yaw(radians(-0.42'f32)))
    art.put(plateSite, "plate", pastryPlateMesh(), porcelain)
    art.put(plateSite, "croissant", feuilletageCroissant(), pastry,
            moveBy(0.0'f32, 0.006'f32, 0.0'f32) * stretch(1.22'f32, 1.22'f32, 1.22'f32))
    let crumb = flakyPastryShard()
    for cIdx, cp in [(-0.045'f32, 0.032'f32), (0.052'f32, 0.024'f32), (0.022'f32, -0.048'f32), (-0.032'f32, -0.038'f32)]:
      art.put(plateSite, "crumb_" & $cIdx, crumb, pastry, moveBy(cp[0], 0.006'f32, cp[1]) * yaw(radians(float32(cIdx) * 1.1'f32)))

    let napSite = topSite.child("linen_napkin", moveBy(0.36'f32, 0.0'f32, 0.04'f32) * yaw(radians(0.14'f32)))
    art.put(napSite, "napkin", foldedLinenNapkin(), linen)
    art.put(napSite, "spoon", bistroDemitasseSpoon(), silver, moveBy(-0.01'f32, 0.0055'f32, 0.0'f32) * yaw(radians(0.08'f32)))

    # Fresh backlit cream-blush flowers (`sculpt/bouquet`) in a porcelain vase on the rear-left corner of the table!
    let vaseSite = topSite.child("table_vase", moveBy(-0.38'f32, 0.0'f32, -0.18'f32))
    art.put(vaseSite, "vase", tableVaseMesh(), porcelain)
    let flowers = bunch(metres(0.28'f32), vec3(0.88, 0.72, 0.56), seed = 77'u32, stems = 18)
    art.arrange(vaseSite.child("bouquet", moveBy(0'f32, 0.165'f32, 0'f32)), flowers, radians(0.04'f32), radians(0.02'f32))

    # 7. Background Depth Layer: Second Café Table + Chairs + Curated Single Rodin Bronze Urn on Paneled Pedestal!
    let bgTbl = rootMount.child("bg_bistro_table", moveBy(1.55'f32, 0.0'f32, -1.55'f32) * yaw(radians(0.22'f32)))
    art.addTurnedBistroTable(bgTbl, width = 1.05'f32, depth = 0.70'f32, height = 0.76'f32,
                             topFinish = pal.marble, woodFinish = walnut, brassFinish = gold)
    art.addParisianChair(bgTbl.child("bg_chair_1", moveBy(-0.42'f32, 0'f32, 0.52'f32) * yaw(radians(float32(PI) - 0.35'f32))),
                         woodFinish = walnut, seatFinish = oxblood, brassFinish = gold)
    art.addParisianChair(bgTbl.child("bg_chair_2", moveBy(0.38'f32, 0'f32, -0.52'f32) * yaw(radians(0.18'f32))),
                         woodFinish = walnut, seatFinish = oxblood, brassFinish = gold)

    let pedSite = rootMount.child("curated_urn_ped", moveBy(-2.05'f32, 0'f32, -2.55'f32))
    art.addClassicalPedestal(pedSite, width = 0.44'f32, height = 0.92'f32,
                             stoneFinish = stone, trimFinish = stone, accentFinish = gold)
    art.addBaroqueUrn(pedSite.child("rodin_urn", moveBy(0'f32, 0.92'f32, 0'f32)),
                      height = 0.58'f32, bodyFinish = rodin, trimFinish = gold)

when isMainModule:
  let outDir = if paramCount() >= 1: paramStr(1) else: "build/vaulted_cafe_rotunda"
  let width = if paramCount() >= 2: parseInt(paramStr(2)) else: 1120
  let spp = if paramCount() >= 3: parseInt(paramStr(3)) else: 12
  let workers = if paramCount() >= 4: parseInt(paramStr(4)) else: 12
  createDir(outDir)
  let cfg = take(width = width, samples = spp, workers = workers, slices = 1).cinematic

  let t0 = getMonoTime()
  let env = vaultedCafeRotundaEnv()
  echo "Built Sunlit Parisian Café in ", inMilliseconds(getMonoTime() - t0), " ms | pieces: ", env.staticPieces.len
  for setup in [VaultedCafeRotundaEnvSetup.rotundaHero,
                VaultedCafeRotundaEnvSetup.bistroBalustradeMacro]:
    let ts = getMonoTime()
    let rf = expose(env.setupComposition(setup), 0, cfg)
    writeFrame(rf, outDir / $setup)
    echo "Rendered ", $setup, " -> ", outDir / ($setup & ".ppm"),
         " (", rf.faces, " tris, ", inMilliseconds(getMonoTime() - ts), " ms)"
