## Brand-new ~52yo distinguished Parisian maître d' Marcel, Hero Anniversary Dessert Prop,
## Collision-Free Bistro Keep-Outs, and Single-Hand Palm-Up Service Stage Builder ("Table for Two").
##
## Exports:
## - `marcelHair*`, `marcelDesign*`, `marcelCandleDermis*`, `marcelWaistcoatSwatch*`,
##   `marcelTorsoBuild*`, `marcelTorsoGrade*`, `marcelFit*`, `marcelWaistcoatPattern*`,
##   `marcelOutfit*`, `marcelDressHooks*()`, `buildWaiterCast*(hairs = 18000, faceDetail = 2)`
## - `dessertPropSpec*()`, `emitAnniversaryDessert*(art, site, pose, name)`
## - `BistroKeepOuts*`, `MarcelStartMark*`, `MarcelStopMark*`, `MarcelExitMark*`,
##   `DessertLandingPos*`
## - `WaiterActor*`, `WaiterProp*`, `WaiterView*`, `WaiterCast*`, `MarcelStage*`
## - `planMarcelStage*(...)`, `buildMarcelStage*(...)`, `emitMarcelOnStage*(...)`,
##   `emitMarcelUpperBody*(...)`, `verifyMarcelStage*(...)`
import std/[math, options, strutils]
import sculpt/[
  cinema, casting, skinfinish, coiffure, tailoring, subtext,
  stagecast, staging, wardroberack, prop_affordance, room_dsl,
  palette, dermis, handrig
]
import ../outskirts/[adult, principals]

export casting, tailoring, stagecast, staging, prop_affordance

# ---------------------------------------------------------------------------
# 1. Brand-New 52yo Distinguished Parisian Maître d' Marcel (Hair, Dermis & FaceDesign)
# ---------------------------------------------------------------------------

const
  marcelHair* = groom:
    taper(guardMm = 4.5, crownMm = 32, frontMm = 42, fade = 0.42, flow = sweptBack, templeGrey = 0.85, whorl = 0.35)
    texture looseWaves
    part right
    density 0.82
    clumping 0.78
    frizz 0.10
    recession 0.40
    grey 0.72
    highlights silver
    seed 7813

  candleDermisMarcel* = DermisProfile(
    pigment: 0.96'f32, vessels: 1.04'f32, relief: 1.04'f32, oil: 1.06'f32, depth: 1.06'f32
  )

  marcelDesign* = faceDesign(
    structure = FacialStructure(
      breadth: -0.24, temples: -0.18, fullness: -0.20, chinLength: 0.24,
      noseLength: 0.30, bridge: 0.36, mouthWidth: 0.12, cupid: 0.06,
      bowWidth: 0.04, corners: 0.20, upperHeight: -0.02, lowerHeight: 0.02,
      philtrum: 0.08, earFlare: 0.12, lobes: 0.10, aging: 0.72
    ),
    shape = FaceShape(
      jaw: -0.16, chin: 0.14, cleft: 0.0, angular: 0.24, cheekbones: 0.26,
      hollow: 0.42, noseWidth: -0.10, nostrils: 0.04, noseTip: 0.14,
      noseDepth: 0.18, crook: 0.14, brow: 0.18, asymmetry: 0.08,
      lip: -0.04, lowerLip: 0.04, smileLines: 0.72, underEye: 0.46
    ),
    brow = BrowStyle(
      tint: vec3(0.11, 0.10, 0.095),
      thickness: 0.96, archMm: 0.2, heightMm: -0.8, spreadMm: 0.6
    ),
    hair = vec3(0.16, 0.155, 0.15),
    haircut = marcelHair,
    iris = vec3(0.060, 0.034, 0.016),
    spacingMm = 0.6,
    tiltDeg = 0.4,
    maturity = 0.88'f32,
    stubbleMm = 2.2'f32,
    lidLift = [0.03'f32, 0.03'f32],
    orbit = OrbitFit(heightMm: 0.3, depthMm: 0.30, lidBias: 0.0),
    neck = neckShape(0.92, 0.82, 5.0),
    pattern = SkinPattern(seed: 7813, freckles: 0.06, flush: 0.14, weathering: 0.34),
    # Lift `soltPigment` (`cheek = (0.181, 0.032, 0.010)`) via `dye[k] = pigment[k]*tint[k] + pigment[0]*undertone[k]`
    # into a warm, seasoned olive-tan Parisian complexion (`dye ~= (0.313, 0.165, 0.098)`) that catches
    # bistro candlelight clearly under his brows/spectacles alongside Lucas & Claire while staying unmistakably older/tanner.
    tint = vec3(1.65'f32, 1.85'f32, 1.85'f32),
    undertone = vec3(0.08'f32, 0.58'f32, 0.44'f32)
  )

  # Seasoned warm-olive hand base calibrated to `soltPigment * marcelDesign.tint + pigment[0] * undertone`
  marcelSkinBase* = vec3(0.32'f32, 0.17'f32, 0.10'f32)

skinProgram marcelCandleDermis, candleDermisMarcel

# ---------------------------------------------------------------------------
# 2. Tailored Parisian Bistro Waiter Wardrobe & StageDressHooks
# ---------------------------------------------------------------------------

const
  marcelWaistcoatSwatch* = suiting(
    vec3(0.009, 0.009, 0.012),
    SuitWeave.twill,
    weight = 1.04,
    flex = 0.94,
    roughness = 0.84,
    sheen = 0.08
  )

  # Compact masculine torso block (projection = 0) graded to a lean ~52yo Parisian maître d':
  # calibrated `eyeToSocket = 245 mm` gives a natural relaxed male shoulder height (zero cone
  # shoulders!) while slim `sockets = 354, upperArm = 304, forearm = 256` keeps sleeves tailored.
  marcelTorsoBuild* = TorsoBuild.compact
  marcelTorsoGrade* = fittedTorso(
    marcelTorsoBuild, sockets = 354, eyeToSocket = 245, upperArm = 304, forearm = 256,
    chest = 296, waist = 286, eyeToHem = 734, hips = 334
  ).fitHips(226, 568).fitNeck(374)

  marcelWalkStyle* = walkStyle(
    0.566'f32, 0.21'f32, 0.24'f32, 0.057'f32, scale = 1.038'f32,
    grade = marcelTorsoGrade,
    balance = strideBalance(follow = 0.90'f32),
    carriage = armCarriage(lead = 0.062'f32, room = 29'f32)
  ).standingFit(1635, 900, 488)

  # Slim eased waistcoat + crisp slim dress-shirt sleeve pattern:
  # `withCanvas(1, 0, 26)` uses the minimum legal 1 mm extension (`withCanvas` validates `extension in 1..23`)
  # with ZERO shoulder pad (`pad = 0`) and clean 26 mm collar drop (`neckDrop = 26`) so the black vest
  # transitions smoothly into the slim white dress-shirt sleeves with zero stepped shoulder overhang.
  marcelFit* = fitProfile(
    chest = 14, waist = 7, hem = 10, front = 8, blade = 10, shortenFront = 6,
    sleeve = 3, crown = 2.90, underarm = 5.34, scye = 0.54, roll = 6
  )

  marcelWaistcoatPattern* = easedCut(cutPattern(21, 22, 24, 2.90, 5.36, 0.54, 7.5), 6, 11, 5)
    .withCanvas(1, 0, 26)
    .withSuitFinish(quarterRise = 34, cuffShow = 8, collarRoll = 8)

  marcelOutfit* = makeOutfit(
    garment(CoatCut.tweed, marcelWaistcoatPattern, support = ShoulderSupport.responsive),
    marcelFit,
    marcelWaistcoatSwatch,
    trousers = vec3(0.012, 0.012, 0.016),
    shoes = vec3(0.012, 0.011, 0.013),
    detail = GarmentDetail.evening
  )

func marcelShirtPoplin*(): Finish =
  ## Crisp woven warm ivory-white Parisian cotton dress-shirt poplin (real `textile` micro-weave
  ## shading + calibrated non-clipping reflectance so folds read cleanly under key light).
  coatCloth(CoatCut.pullover, suiting(
    srgb(0.76, 0.74, 0.70), SuitWeave.plain,
    weight = 0.84, flex = 1.35, roughness = 0.82, sheen = 0.16
  ))

func marcelSatinTie*(): Finish =
  ## Tailored deep-black satin silk tie & knot for Parisian bistro service.
  enamel(vec3(0.008, 0.008, 0.011), 0'f32, 0.36'f32, sheen = 0.34'f32)

func isMarcelLapelStripTarget(rel: string): bool =
  ## Identify outer suit jacket lapel & collar-roll pieces under `tailoring/` that are
  ## removed so the black torso reads cleanly as a collarless Parisian black waistcoat
  ## while preserving the crisp white dress-shirt collar points, turnover, bib, and tie.
  if not rel.startsWith("tailoring/"):
    return false
  let sub = rel["tailoring/".len .. ^1]
  if sub in ["roll", "rollEdge", "rollStitch"]:
    return true
  if sub.startsWith("lapel-1/") or sub.startsWith("lapel1/"):
    let leaf = sub[sub.find('/') + 1 .. ^1]
    if leaf in ["face", "pickStitch", "buttonhole", "gorge"] or
       leaf.startsWith("welt") or leaf.startsWith("return"):
      return true
  false

proc applyMarcelWardrobePost*(art: var Sculpture, firstPiece: int, actorPrefix = "") =
  ## Shared post-pass (usable by both `StageDressHooks.afterBody` and upper-body turntables):
  ## re-finishes white dress-shirt sleeves/cuffs/bib/collar + black satin tie, and strips
  ## outer jacket lapels/collar-roll strictly within Marcel's piece namespace.
  if art.pieces.len <= firstPiece:
    return
  var prefix = actorPrefix
  if prefix.len == 0:
    let lastId = art.pieces[^1].id.string
    let secondSlash = lastId.find('/', 1)
    if secondSlash > 0:
      prefix = lastId[0 .. secondSlash]
    else:
      prefix = "/"

  let poplin = marcelShirtPoplin()
  let satinTie = marcelSatinTie()
  const shirtPrefixes = [
    "tailoring/sleeve-1", "tailoring/sleeve1",
    "tailoring/side-1/sleeve", "tailoring/side1/sleeve",
    "tailoring/cuff/",
    "tailoring/quarter-1/shirt", "tailoring/quarter1/shirt",
    "tailoring/bib", "tailoring/lining", "tailoring/shirtFold", "tailoring/turnover",
    "tailoring/lapel-1/linen", "tailoring/lapel-1/turned", "tailoring/lapel-1/press",
    "tailoring/lapel1/linen", "tailoring/lapel1/turned", "tailoring/lapel1/press",
  ]

  for idx in countdown(art.pieces.high, firstPiece):
    let idStr = art.pieces[idx].id.string
    if not idStr.startsWith(prefix):
      continue
    let rel = idStr[prefix.len .. ^1]
    if isMarcelLapelStripTarget(rel):
      art.pieces.delete(idx)
      continue
    if rel == "tailoring/tie" or rel == "tailoring/knot":
      art.pieces[idx].finish = satinTie
      continue
    for sp in shirtPrefixes:
      if rel.startsWith(sp):
        art.pieces[idx].finish = poplin
        break

proc marcelDressHooks*(): StageDressHooks =
  ## `StageDressHooks` transforming Marcel's `CoatCut.tweed` + `GarmentDetail.evening`
  ## into a sharp collarless black Parisian waiter waistcoat over crisp white dress-shirt
  ## poplin sleeves, cuffs, collar & bib with a black satin silk tie.
  let poplin = marcelShirtPoplin()
  let satinTie = marcelSatinTie()
  StageDressHooks(
    finishOverrides: @[
      ("tailoring/sleeve-1", poplin),
      ("tailoring/sleeve1", poplin),
      ("tailoring/side-1/sleeve", poplin),
      ("tailoring/side1/sleeve", poplin),
      ("tailoring/cuff/", poplin),
      ("tailoring/quarter-1/shirt", poplin),
      ("tailoring/quarter1/shirt", poplin),
      ("tailoring/bib", poplin),
      ("tailoring/lining", poplin),
      ("tailoring/shirtFold", poplin),
      ("tailoring/turnover", poplin),
      ("tailoring/lapel-1/linen", poplin),
      ("tailoring/lapel-1/turned", poplin),
      ("tailoring/lapel-1/press", poplin),
      ("tailoring/lapel1/linen", poplin),
      ("tailoring/lapel1/turned", poplin),
      ("tailoring/lapel1/press", poplin),
      ("tailoring/tie", satinTie),
      ("tailoring/knot", satinTie),
    ],
    afterBody: proc(art: var Sculpture, site: Mount, actorIndex: int, t: Tick) {.closure.} =
      discard site
      discard actorIndex
      discard t
      if art.pieces.len == 0:
        return
      # Identify Marcel's exact namespace from the last piece emitted by `playStage`
      # so Lucas's navy blazer lapels are never touched when both share one `Sculpture`.
      let lastId = art.pieces[^1].id.string
      let secondSlash = lastId.find('/', 1)
      let actorPrefix = if secondSlash > 0: lastId[0 .. secondSlash] else: "/"
      for i in countdown(art.pieces.high, 0):
        let idStr = art.pieces[i].id.string
        if not idStr.startsWith(actorPrefix):
          continue
        let rel = idStr[actorPrefix.len .. ^1]
        if isMarcelLapelStripTarget(rel):
          art.pieces.delete(i)
  )

# ---------------------------------------------------------------------------
# 3. Hero Complimentary Anniversary Dessert Prop (Plate + Chocolate Berry Tart)
# ---------------------------------------------------------------------------
# ZERO static `m.glow > 0` on every dessert material so `/candle_flame_light`
# keeps 99.98% of direct NEE importance sampling!

const
  DessertPlateRadiusM* = 0.090'f32  ## 18 cm diameter footed Parisian porcelain patisserie platter
  DessertRimHeightM* = 0.044'f32    ## Sculpted footed gold-rimmed lip height above base (y = 0.0)
  DessertWellY* = 0.026'f32         ## Elevated porcelain platter deck where the hero tart rests
  DessertTartRadiusM* = 0.047'f32   ## Hero chocolate ganache tart outer radius (9.4 cm diameter)
  DessertTartHeightM* = 0.050'f32   ## Tart ganache dome height above well (crown at y = 0.076 m)

# Warm golden baked French shortcrust micro-crumb & lightly browned fluted edge grain.
dualSurface pateSucreeCrust:
  let gx = worldX * 190.0
  let gy = worldY * 190.0
  let gz = worldZ * 190.0
  let crumb = fbm(gx, gy, gz)
  let fine = noise(gx * 3.1 + 7.4, gy * 3.1 - 4.2, gz * 3.1 + 11.8)
  let toast = clamp(varyingY, 0.0, 1.0)
  relief = 0.00024 * crumb + 0.00014 * fine
  let bakeTone = (0.96 - 0.24 * toast) * (0.94 + 0.09 * crumb + 0.05 * fine)
  red = clamp(red * bakeTone, 0.04, 0.85)
  green = clamp(green * bakeTone * (1.0 - 0.08 * toast), 0.02, 0.65)
  blue = clamp(blue * bakeTone * (1.0 - 0.14 * toast), 0.01, 0.42)
  roughness = clamp(0.74 + 0.10 * crumb + 0.06 * fine, 0.58, 0.92)

func dessertPlateGoldRim*(): Finish =
  ## Subtle 18k brushed gold plate rim band & edible gold leaf garnish accent (glow = 0).
  enamel(srgb(0.90, 0.72, 0.26), metal = 0.94'f32, roughness = 0.22'f32)

func dessertPastryFinish*(): Finish =
  ## Crisp baked golden pâte sucrée shortcrust shell (glow = 0).
  enamel(
    srgb(0.66, 0.42, 0.18),
    metal = 0.0'f32, roughness = 0.74'f32,
    sss = 0.12'f32, sssRadius = vec3(0.0016'f32, 0.0009'f32, 0.0004'f32)
  ).withSurface(pateSucreeCrust)

func dessertChocolateGlaze*(): Finish =
  ## Glossy 70% Valrhona dark-chocolate ganache mirror glaze catching candlelight (glow = 0).
  enamel(
    srgb(0.105, 0.046, 0.026),
    metal = 0.0'f32, roughness = 0.13'f32,
    coat = 0.90'f32, coatRoughness = 0.045'f32,
    sss = 0.08'f32, sssRadius = vec3(0.0009'f32, 0.0004'f32, 0.0002'f32)
  )

func dessertChocolateShard*(): Finish =
  ## Tempered satin dark-chocolate garnish curl with subtle cocoa dusting (glow = 0).
  enamel(
    srgb(0.13, 0.058, 0.032),
    metal = 0.0'f32, roughness = 0.28'f32,
    coat = 0.42'f32, coatRoughness = 0.14'f32
  )

func dessertRaspberryFinish*(): Finish =
  ## Plump glossy crimson-ruby raspberry with velvety sheen and warm subsurface scatter (glow = 0).
  enamel(
    srgb(0.50, 0.018, 0.038),
    metal = 0.0'f32, roughness = 0.26'f32,
    coat = 0.76'f32, coatRoughness = 0.08'f32,
    sheen = 0.26'f32,
    sss = 0.36'f32, sssRadius = vec3(0.0030'f32, 0.0005'f32, 0.0006'f32)
  )

func dessertCoulisFinish*(): Finish =
  ## Glossy raspberry coulis plating accents (glow = 0).
  enamel(
    srgb(0.42, 0.014, 0.030),
    metal = 0.0'f32, roughness = 0.08'f32,
    coat = 0.92'f32, coatRoughness = 0.03'f32
  )

func dessertMintFinish*(): Finish =
  ## Fresh Parisian garden mint leaf accent (glow = 0).
  enamel(
    srgb(0.11, 0.30, 0.08),
    metal = 0.0'f32, roughness = 0.44'f32,
    coat = 0.28'f32, coatRoughness = 0.16'f32,
    sss = 0.24'f32, sssRadius = vec3(0.0010'f32, 0.0022'f32, 0.0005'f32)
  )

proc dessertPlateMesh*(): Mesh =
  ## 19 cm (R = 0.095 m) footed Parisian cream-porcelain patisserie platter:
  ## pedestal foot base dead-flush at local y = 0.000 m, sculpted stem lifting deck to
  ## y = 0.026 m, and graceful upturned gold-rimmed lip at y = 0.044 m (matching waiter palms!).
  const prof = [
    (0.0008'f32, 0.0000'f32),
    (0.0450'f32, 0.0000'f32),
    (0.0500'f32, 0.0000'f32),
    (0.0505'f32, 0.0026'f32),
    (0.0415'f32, 0.0068'f32),
    (0.0365'f32, 0.0125'f32),
    (0.0425'f32, 0.0175'f32),
    (0.0630'f32, 0.0235'f32),
    (0.0795'f32, 0.0325'f32),
    (0.0885'f32, 0.0410'f32),
    (0.0900'f32, 0.0438'f32),
    (0.0892'f32, 0.0446'f32),
    (0.0865'f32, 0.0440'f32),
    (0.0735'f32, 0.0348'f32),
    (0.0585'f32, 0.0278'f32),
    (0.0510'f32, DessertWellY),
    (0.0008'f32, DessertWellY),
  ]
  var section: seq[Profile]
  for p in prof: section.add (p[0], p[1])
  result = revolve(section, 64)
  result.validate()

proc dessertPlateGoldRimMesh*(): Mesh =
  ## Crisp 18k brushed gold rim band hugging the outer edge of the 19 cm footed porcelain platter.
  const prof = [
    (0.0898'f32, 0.0432'f32),
    (0.0904'f32, 0.0440'f32),
    (0.0894'f32, 0.0450'f32),
    (0.0862'f32, 0.0444'f32),
    (0.0852'f32, 0.0438'f32),
    (0.0868'f32, 0.0441'f32),
    (0.0892'f32, 0.0445'f32),
    (0.0898'f32, 0.0432'f32),
  ]
  var section: seq[Profile]
  for p in prof: section.add (p[0], p[1])
  result = revolve(section, 64)
  result.validate()

proc flutedPastryShellMesh*(): Mesh =
  ## Crisp 24-flute golden pâte sucrée tartlet crust shell (R = 0.047 m, base at y = 0.0258 m,
  ## scalloped lip crest at y = 0.0520 m).
  const
    baseY = DessertWellY - 0.0002'f32
    lipY = DessertWellY + 0.0260'f32
    profile = [
      (0.0010'f32, baseY,           0.0'f32),
      (0.0415'f32, baseY,           0.0'f32),
      (0.0436'f32, baseY + 0.0030'f32, 0.35'f32),
      (0.0454'f32, baseY + 0.0110'f32, 0.78'f32),
      (0.0468'f32, baseY + 0.0210'f32, 1.00'f32),
      (0.0470'f32, lipY - 0.0012'f32,  1.00'f32),
      (0.0450'f32, lipY + 0.0005'f32,  0.85'f32),
      (0.0422'f32, lipY - 0.0008'f32,  0.40'f32),
      (0.0410'f32, baseY + 0.0145'f32, 0.0'f32),
      (0.0010'f32, baseY + 0.0140'f32, 0.0'f32),
    ]
  result = patch(96, profile.len * 2 - 1, proc(u, v: float32): Point[Local] =
    let ang = u * Turn
    let fIdx = v * float32(profile.len - 1)
    let i0 = min(profile.len - 2, int(floor(fIdx)))
    let frac = fIdx - float32(i0)
    let r0 = profile[i0][0] + (profile[i0 + 1][0] - profile[i0][0]) * frac
    let y0 = profile[i0][1] + (profile[i0 + 1][1] - profile[i0][1]) * frac
    let fluteAmt = profile[i0][2] + (profile[i0 + 1][2] - profile[i0][2]) * frac
    let wave = cos(ang * 24.0'f32)
    let r = r0 + 0.00175'f32 * fluteAmt * wave
    let y = y0 + 0.00070'f32 * fluteAmt * smoothstep(0.018'f32, 0.025'f32, y0 - baseY) * wave
    localPoint(r * cos(ang), y, -r * sin(ang)), wrapU = true)
  result.varying = newSeq[Vec3](result.vertices.len)
  for idx, pt in result.vertices:
    let p = pt.rawVec3
    let edgeToast = smoothstep(baseY + 0.012'f32, lipY + 0.0005'f32, p[1])
    result.varying[idx] = vec3(p[0], edgeToast, p[2])
  result.validate()

proc chocolateGanacheDomeMesh*(): Mesh =
  ## Silky glossy dark-chocolate ganache mousse tart core rising cleanly inside the crust
  ## from y = 0.041 m to a beveled crown at y = DessertWellY + 0.050 m = 0.076 m.
  let topY = DessertWellY + DessertTartHeightM
  let prof = [
    (0.0415'f32, DessertWellY + 0.0155'f32),
    (0.0428'f32, DessertWellY + 0.0250'f32),
    (0.0434'f32, DessertWellY + 0.0345'f32),
    (0.0422'f32, DessertWellY + 0.0420'f32),
    (0.0385'f32, DessertWellY + 0.0468'f32),
    (0.0315'f32, DessertWellY + 0.0490'f32),
    (0.0180'f32, topY - 0.0003'f32),
    (0.0008'f32, topY),
  ]
  var section: seq[Profile]
  for p in prof: section.add (p[0], p[1])
  result = revolve(section, 64)
  result.validate()

proc ganacheCrownRosetteMesh*(): Mesh =
  ## Delicate piped dark-chocolate ganache cushion ring centering the raspberry crown.
  let baseY = DessertWellY + DessertTartHeightM - 0.0014'f32
  result = patch(48, 16, proc(u, v: float32): Point[Local] =
    let ang = u * Turn
    let tubeAng = v * Turn
    let majR = 0.0175'f32 + 0.0013'f32 * sin(ang * 8.0'f32)
    let minR = 0.0046'f32 * (0.90'f32 + 0.14'f32 * cos(ang * 8.0'f32))
    let r = majR + minR * cos(tubeAng)
    let y = baseY + minR * (0.65'f32 + 0.85'f32 * sin(tubeAng))
    localPoint(r * cos(ang), y, -r * sin(ang)), wrapU = true, wrapV = true)
  result.validate()

proc raspberryMesh*(): Mesh =
  ## Sculpted plump Parisian raspberry (~16.5 mm wide x 17.5 mm tall) with bumpy drupelet lobes
  ## and a slight natural conical-rounded silhouette (base centered at local y = 0).
  result = patch(40, 24, proc(u, v: float32): Point[Local] =
    let ang = u * Turn
    let theta = 0.035'f32 + v * (float32(PI) - 0.070'f32)
    let sinT = sin(theta)
    let cosT = cos(theta)
    let hFrac = 0.5'f32 * (1.0'f32 - cosT)
    let coneProfile = 1.06'f32 - 0.22'f32 * smoothstep(0.35'f32, 0.95'f32, hFrac)
    let row = hFrac * 4.8'f32
    let phaseShift = 0.5'f32 * float32(PI) * sin(row * float32(PI))
    let drupe = pow(max(0.0'f32, abs(cos(ang * 4.5'f32 + phaseShift)) * sin(row * float32(PI)).abs), 0.72'f32)
    let bump = 0.00145'f32 * drupe * smoothstep(0.04'f32, 0.16'f32, sinT)
    let rx = (0.0080'f32 * coneProfile * sinT) + bump
    let yRaw = 0.0088'f32 * (1.0'f32 - cosT)
    let dimple = 0.0014'f32 * smoothstep(0.88'f32, 1.0'f32, hFrac)
    let y = max(0.0'f32, yRaw - dimple + bump * 0.35'f32 * (-cosT))
    localPoint(rx * cos(ang), y, -rx * sin(ang)), wrapU = true)
  result.validate()

proc mintLeafMesh*(lengthM = 0.018'f32, widthM = 0.010'f32): Mesh =
  ## Thin arched garden mint leaf extending along +Z with central midrib crease & fine serration.
  result = patch(14, 18, proc(u, v: float32): Point[Local] =
    # u across width (-1..1), v along length (0 stem -> 1 pointed tip)
    let su = (u - 0.5'f32) * 2.0'f32
    let leafEnv = (0.06'f32 + 0.94'f32 * sin(v * float32(PI))) * pow(max(0.05'f32, 1.0'f32 - 0.30'f32 * v), 0.55'f32)
    let serrate = 1.0'f32 + 0.075'f32 * sin(v * 22.0'f32) * smoothstep(0.12'f32, 0.88'f32, v)
    let x = su * widthM * 0.5'f32 * leafEnv * serrate
    let z = v * lengthM
    # Graceful outward arch + subtle V-fold along midrib
    let archY = 0.0042'f32 * sin(v * float32(PI) * 0.88'f32) - 0.0012'f32 * v * v
    let vFold = 0.0012'f32 * abs(su) * leafEnv
    localPoint(x, archY + vFold, z))
  result.validate()

proc chocolateGarnishCurlMesh*(isGoldAccent = false): Mesh =
  ## Tall sculptural arched dark-chocolate patisserie wafer sail (or matching brushed 24k gold-leaf ribbon)
  ## rising proudly above the raspberry crown so the tart gleams unmistakably even while Marcel carries it.
  let halfW = if isGoldAccent: 0.0042'f32 else: 0.0105'f32
  let yBoost = if isGoldAccent: 0.00035'f32 else: 0.0'f32
  let lenM = if isGoldAccent: 0.040'f32 else: 0.048'f32
  let uOffset = if isGoldAccent: 0.0024'f32 else: 0.0'f32
  result = patch(10, 22, proc(u, v: float32): Point[Local] =
    let su = (u - 0.5'f32) * 2.0'f32
    let taper = 0.34'f32 + 0.66'f32 * sin(clamp(v, 0.02'f32, 0.98'f32) * float32(PI))
    let x = uOffset + su * halfW * taper
    let curveZ = 0.0075'f32 * sin(v * float32(PI)) + yBoost
    let y = v * lenM
    localPoint(x, y, curveZ))
  result.validate()

type DessertMeshes = object
  initialized: bool
  plate: Mesh
  goldRim: Mesh
  crust: Mesh
  ganache: Mesh
  rosette: Mesh
  raspberry: Mesh
  mintLarge: Mesh
  mintSmall: Mesh
  chocCurl: Mesh
  goldAccent: Mesh
  coulisDrop: Mesh

var cachedDessertMeshes: DessertMeshes

proc getDessertMeshes(): ptr DessertMeshes =
  if not cachedDessertMeshes.initialized:
    cachedDessertMeshes = DessertMeshes(
      initialized: true,
      plate: dessertPlateMesh(),
      goldRim: dessertPlateGoldRimMesh(),
      crust: flutedPastryShellMesh(),
      ganache: chocolateGanacheDomeMesh(),
      rosette: ganacheCrownRosetteMesh(),
      raspberry: raspberryMesh(),
      mintLarge: mintLeafMesh(0.0260'f32, 0.0150'f32),
      mintSmall: mintLeafMesh(0.0195'f32, 0.0115'f32),
      chocCurl: chocolateGarnishCurlMesh(isGoldAccent = false),
      goldAccent: chocolateGarnishCurlMesh(isGoldAccent = true),
      coulisDrop: ball(1.0'f32, 16, 10)
    )
  addr cachedDessertMeshes

func dessertPropSpec*(): PropSpec =
  ## Single-source-of-truth `PropSpec` for the complimentary 18 cm footed anniversary dessert platter.
  ## Primary socket is `gkCradleSupport` (`localPos = (0, -0.004, 0)`, `palmNormal = +Y`) so
  ## `staging.nim` carries the platter naturally palm-UP underneath on Marcel's left hand and sets
  ## the foot dead-flush on `y = ClothSurfaceY = 0.763 m`.
  let cradle = GripSocket(
    name: "cradle",
    kind: gkCradleSupport,
    localPos: vec3(0'f32, -0.004'f32, 0'f32),
    approachDir: vec3(0'f32, -1'f32, 0'f32),
    palmNormal: vec3(0'f32, 1'f32, 0'f32),
    axisU: vec3(1'f32, 0'f32, 0'f32),
    upV: vec3(0'f32, 0'f32, 1'f32),
    aperture: vec3(DessertPlateRadiusM * 2.0'f32, 0.044'f32, DessertPlateRadiusM * 2.0'f32),
    sides: {hsRight, hsLeft},
    priority: 100,
    hotSafe: true
  )
  let rimRight = GripSocket(
    name: "rim_right",
    kind: gkRimPinch,
    localPos: vec3(DessertPlateRadiusM + 0.004'f32, 0.0285'f32, 0'f32),
    approachDir: unit(vec3(1'f32, 0.22'f32, 0'f32)),
    palmNormal: vec3(-1'f32, 0'f32, 0'f32),
    axisU: vec3(0'f32, 0'f32, 1'f32),
    upV: vec3(0'f32, 1'f32, 0'f32),
    aperture: vec3(0.012'f32, 0.018'f32, 0.036'f32),
    sides: {hsRight, hsLeft},
    priority: 60,
    hotSafe: true
  )
  let rimLeft = GripSocket(
    name: "rim_left",
    kind: gkRimPinch,
    localPos: vec3(-(DessertPlateRadiusM + 0.004'f32), 0.0285'f32, 0'f32),
    approachDir: unit(vec3(-1'f32, 0.22'f32, 0'f32)),
    palmNormal: vec3(1'f32, 0'f32, 0'f32),
    axisU: vec3(0'f32, 0'f32, 1'f32),
    upV: vec3(0'f32, 1'f32, 0'f32),
    aperture: vec3(0.012'f32, 0.018'f32, 0.036'f32),
    sides: {hsLeft, hsRight},
    priority: 50,
    hotSafe: true
  )
  result = PropSpec(
    name: "anniversary_dessert",
    boundsCenter: vec3(0.0'f32, DessertRimHeightM, 0.0'f32),
    boundsSize: vec3(DessertPlateRadiusM * 2.0'f32, 0.118'f32, DessertPlateRadiusM * 2.0'f32),
    rest: RestBase(footprintRadius: 0.052'f32, hold: 0.48'f32, drag: 0.36'f32),
    massKg: 0.44'f32,
    hot: false,
    sockets: @[cradle, rimRight, rimLeft],
    hasCavity: false,
    keepOutCyl: (r: DessertTartRadiusM + 0.005'f32, yMin: DessertWellY, yMax: 0.116'f32),
    handleTorus: (hasHandle: false, center: vec3(0, 0, 0), majorR: 0'f32, minorR: 0'f32)
  )
  validatePropSpec(result)

proc emitAnniversaryDessert*(art: var Sculpture, site: Mount,
                             pose: Pose = identity[Local, Local](),
                             name = "anniversary_dessert") =
  ## Emit the hero complimentary Parisian anniversary dessert:
  ## 16 cm cream-porcelain plate with thin gold rim band (bottom at local y = 0.0),
  ## fluted golden pastry crust, glossy dark-chocolate ganache mousse tart,
  ## 3 plump glossy red raspberries, fresh mint leaves, and a dusted-gold chocolate garnish.
  let m = getDessertMeshes()
  let dSite = site.child(name, pose)

  let porcelain = parisianCreamPorcelain()
  let gold = dessertPlateGoldRim()
  let crust = dessertPastryFinish()
  let choc = dessertChocolateGlaze()
  let shard = dessertChocolateShard()
  let berry = dessertRaspberryFinish()
  let coulis = dessertCoulisFinish()
  let mint = dessertMintFinish()

  # 1. 16 cm cream-porcelain plate + thin 18k gold rim band (bottom flush at local y = 0.0)
  art.put(dSite, "plate", m.plate, porcelain)
  art.put(dSite, "gold_rim", m.goldRim, gold)

  # 2. Fluted golden pâte sucrée crust + glossy dark-chocolate ganache mousse tart + piped rosette
  art.put(dSite, "pastry_crust", m.crust, crust)
  art.put(dSite, "ganache_mousse", m.ganache, choc)
  art.put(dSite, "ganache_rosette", m.rosette, choc)

  # 3. Lush crown of 5 plump glossy red raspberries nestled cleanly into the ganache top
  let crownY = DessertWellY + DessertTartHeightM - 0.0018'f32
  const berryPlacements = [
    (pos: vec3(-0.0130'f32, 0.0000'f32,  0.0110'f32), yAng:  0.35'f32, pAng:  0.22'f32, rAng:  0.16'f32, sc: 1.05'f32),
    (pos: vec3( 0.0135'f32, 0.0000'f32,  0.0095'f32), yAng:  2.25'f32, pAng:  0.18'f32, rAng: -0.20'f32, sc: 1.00'f32),
    (pos: vec3(-0.0115'f32, 0.0004'f32, -0.0115'f32), yAng: -1.15'f32, pAng: -0.20'f32, rAng:  0.12'f32, sc: 1.02'f32),
    (pos: vec3( 0.0120'f32, 0.0004'f32, -0.0105'f32), yAng:  1.45'f32, pAng: -0.18'f32, rAng: -0.14'f32, sc: 0.98'f32),
    (pos: vec3( 0.0004'f32, 0.0085'f32,  0.0006'f32), yAng:  0.75'f32, pAng:  0.08'f32, rAng:  0.06'f32, sc: 1.08'f32),
  ]
  for k, b in berryPlacements:
    let bPose = moveBy(b.pos[0], crownY + b.pos[1], b.pos[2]) *
                yaw(radians(b.yAng)) * pitch(radians(b.pAng)) * roll(radians(b.rAng)) *
                stretch(b.sc, b.sc, b.sc)
    art.put(dSite, "raspberry_" & $k, m.raspberry, berry, bPose)

  # 4. Pair of fresh garden mint leaves arching vividly beside the raspberry cluster
  art.put(dSite, "mint_leaf_0", m.mintLarge, mint,
          moveBy(0.0155'f32, crownY + 0.0035'f32, -0.0030'f32) *
          yaw(radians(1.18'f32)) * pitch(radians(-0.26'f32)) * roll(radians(-0.18'f32)))
  art.put(dSite, "mint_leaf_1", m.mintSmall, mint,
          moveBy(-0.0145'f32, crownY + 0.0032'f32, -0.0045'f32) *
          yaw(radians(-1.42'f32)) * pitch(radians(-0.20'f32)) * roll(radians(0.22'f32)))

  # 5. Tall sculpted dark-chocolate patisserie sail garnish + brushed 24k gold-leaf accent ribbon
  let garnishPose = moveBy(-0.0035'f32, crownY - 0.0030'f32, -0.0205'f32) *
                    yaw(radians(0.38'f32)) * pitch(radians(-0.34'f32)) * roll(radians(0.12'f32))
  art.put(dSite, "chocolate_garnish", m.chocCurl, shard, garnishPose)
  art.put(dSite, "gold_leaf_accent", m.goldAccent, gold, garnishPose)

  # 6. Delicate crescent of 3 glossy raspberry coulis droplets on the elevated cream-porcelain marli
  const coulisDots = [
    (ang: 0.62'f32, rad: 0.068'f32, rxy: 0.0052'f32, ry: 0.0014'f32, y: 0.0312'f32),
    (ang: 0.90'f32, rad: 0.070'f32, rxy: 0.0039'f32, ry: 0.0011'f32, y: 0.0322'f32),
    (ang: 1.14'f32, rad: 0.072'f32, rxy: 0.0028'f32, ry: 0.0009'f32, y: 0.0330'f32),
  ]
  for k, d in coulisDots:
    art.put(dSite, "coulis_dot_" & $k, m.coulisDrop, coulis,
            moveBy(d.rad * cos(d.ang), d.y, d.rad * sin(d.ang)) * stretch(d.rxy, d.ry, d.rxy))

# ---------------------------------------------------------------------------
# 4. Exported Collision-Free Bistro Layout Constants & Stage Types
# ---------------------------------------------------------------------------

const
  ClothSurfaceY* = 0.763'f32

  BistroKeepOuts* = [
    KeepOut(name: "hero_table_west", center: vec3(-0.18'f32, 0'f32,  0.00'f32), radius: 0.39'f32),
    KeepOut(name: "hero_table_east", center: vec3( 0.18'f32, 0'f32,  0.00'f32), radius: 0.39'f32),
    KeepOut(name: "lucas_chair",     center: vec3(-0.58'f32, 0'f32,  0.00'f32), radius: 0.34'f32),
    KeepOut(name: "claire_chair",    center: vec3( 0.58'f32, 0'f32,  0.00'f32), radius: 0.34'f32),
    KeepOut(name: "bg_table_left",   center: vec3(-1.82'f32, 0'f32, -2.35'f32), radius: 0.60'f32),
    KeepOut(name: "bg_table_right",  center: vec3( 1.92'f32, 0'f32, -1.78'f32), radius: 0.60'f32),
  ]

  MarcelStartMark* = stageMark(vec3(2.10'f32, 0'f32, -0.58'f32), -float32(PI) * 0.5'f32)
  # Natural Parisian waiter stance: torso centered cleanly behind the couple (`z = -0.80 m`,
  # >55 mm clear of `BistroKeepOuts`) with subtle `-0.18 rad` service angle bringing his
  # dessert-carrying left shoulder gracefully forward toward `DessertLandingPos`!
  MarcelStopMark*  = stageMark(vec3(0.00'f32, 0'f32, -0.80'f32), -0.18'f32)
  MarcelExitMark*  = stageMark(vec3(2.15'f32, 0'f32, -0.62'f32),  float32(PI) * 0.5'f32)
  # Positioned strictly clear of ALL bistro tabletop props (`wine_bottle` at (0.22, -0.26) +35 mm,
  # `claire_tumbler` at (0.18, -0.16) +41 mm, `hero_candlestick` at (0.00, -0.05) +83 mm,
  # `bud_vase` at (-0.18, -0.22) +126 mm, `claire_plate` at (0.35, -0.01) +199 mm) AND clearly
  # unobstructed to the right of the taper candlestick in the 3-shot!
  DessertLandingPos* = vec3(0.056'f32, ClothSurfaceY, -0.272'f32)

  # Gaze targets matching `defaultBistroLayout()` eye coordinates for Lucas & Claire
  LucasGazeTarget* = vec3(-0.55'f32, 1.18'f32, 0.0'f32)
  ClaireGazeTarget* = vec3(0.55'f32, 1.18'f32, 0.0'f32)

type
  WaiterActor* = enum
    waMarcel

  WaiterProp* = enum
    wpDessert

  WaiterView* = enum
    wvApproach
    wvService
    wvDeparture

  WaiterCast* = object
    marcel*: CastFace
    marcelHandSkin*: Finish
    marcelOutfit*: Outfit
    marcelRole*: StageRole
    marcelProfile*: ActorProfile
    dessertSpec*: PropSpec
    dressHooks*: StageDressHooks

  MarcelLookCue* = tuple[holdSec: float64, target: Vec3, nodAfter: bool]

  MarcelStage* = object
    plan*: StagePlan[WaiterActor, WaiterProp, WaiterView]
    take*: StageTake
    binding*: StageCast
    dressHooks*: StageDressHooks
    dessertSpec*: PropSpec
    entryTick*: Tick
    arrivalTick*: Tick
    touchdownTick*: Tick
    servedTick*: Tick
    departTick*: Tick
    goneTick*: Tick
    rehearseFirstTick*: Tick
    rehearseLastTick*: Tick

# ---------------------------------------------------------------------------
# 5. Public Cast Builder, Upper-Body Emitter & Walking Stage Builder
# ---------------------------------------------------------------------------

proc buildWaiterCast*(hairs = 18000, faceDetail = 2): WaiterCast =
  ## Initialize brand-new 52yo Parisian maître d' Marcel (`pairedAdultBasis` topology paired
  ## with seasoned warm-olive `soltPigment` atlas + `marcelDesign.tint`, silver-fox swept-back
  ## groom, candlelight dermis, slim eased black waistcoat + slim white poplin sleeves, fitted
  ## spectacles, and single-hand palm-up `gkCradleSupport` anniversary dessert `PropSpec`).
  let marcel = castFromAtlas(pairedAdultBasis, soltPigment, baseSkin, marcelDesign)
    .withHair(marcelHair, hairs)
    .withDermis(marcelCandleDermis)
    .withFaceDetail(faceDetail)

  # Match Marcel's hand skin directly to his rendered `soltPigment * tint + undertone` cheek tone!
  let cheek = marcel.role.cheekColour(soltPigment)
  let dyed = vec3(
    cheek[0] * marcelDesign.tint[0] + cheek[0] * marcelDesign.undertone[0],
    cheek[1] * marcelDesign.tint[1] + cheek[0] * marcelDesign.undertone[1],
    cheek[2] * marcelDesign.tint[2] + cheek[0] * marcelDesign.undertone[2]
  )
  let handTone = vec3(
    clamp(dyed[0] * 1.12'f32, 0.06'f32, 0.72'f32),
    clamp(dyed[1] * 1.08'f32, 0.03'f32, 0.52'f32),
    clamp(dyed[2] * 1.05'f32, 0.02'f32, 0.42'f32)
  )

  WaiterCast(
    marcel: marcel,
    marcelHandSkin: castSkin(handTone),
    marcelOutfit: marcelOutfit,
    marcelRole: StageRole(
      style: marcelWalkStyle,
      build: marcelTorsoBuild,
      mark: MarcelStartMark,
      leftDominant: false,
      routeMode: RouteMode.dynamic
    ),
    marcelProfile: actorProfile(7813'u32, Temperament.settled),
    dessertSpec: dessertPropSpec(),
    dressHooks: marcelDressHooks()
  )

proc emitMarcelUpperBody*(art: var Sculpture, site: Mount, castData: WaiterCast,
                          body: BodyPose, mark: Point[World], crown: Pose,
                          stance = Stance(), hairLoad = HairLoad(),
                          sleeves = true, boundCollar = false) =
  ## Emit Marcel's upper body (collarless black waistcoat over crisp white dress-shirt
  ## poplin sleeves/collar/bib, black satin silk tie, and living candlelight head/hair)
  ## using the exact same wardrobe overrides and lapel-stripping rules as `marcelDressHooks()`.
  let first = art.pieces.len
  art.dressTorso(
    site, CoatCut.tweed,
    breath = body.response.breath,
    brace = body.response.brace,
    collar = body.collar,
    boundCollar = boundCollar,
    sleeves = sleeves,
    build = marcelTorsoBuild,
    stance = stance,
    pattern = marcelOutfit.outerGarment.pattern,
    swatch = marcelWaistcoatSwatch,
    detail = GarmentDetail.evening
  )
  art.addReaction(site, castData.marcel, body, mark, crown, hairLoad)
  art.applyMarcelWardrobePost(first)

proc planMarcelStage*(
    castData: WaiterCast,
    entryHoldSec = 0.40'f64,
    preSetDownSec = 0.35'f64,
    setDownSec = 1.15'f64,
    postServeHoldSec = 14.0'f64,
    exitHoldSec = 0.50'f64,
    lines: openArray[ActorLine[WaiterActor]] = [],
    readingClock: openArray[ReadingKnot] = [],
    lookCues: openArray[MarcelLookCue] = []
): StagePlan[WaiterActor, WaiterProp, WaiterView] =
  ## Compile Marcel's full collision-free bistro service trajectory:
  ## enters from off-screen right carrying the dessert platter palm-UP on his camera-facing left
  ## hand while his right arm swings naturally -> walks smoothly around `BistroKeepOuts` to
  ## `MarcelStopMark` -> bows graciously and sets the platter dead-flush onto `DessertLandingPos`
  ## -> shares warm hospitality looks & nod with Claire and Lucas -> exits cleanly to `MarcelExitMark`.
  let dessertGripCenter = DessertLandingPos + vec3(0'f32, castData.dessertSpec.boundsCenter[1], 0'f32)
  let lookHoldA = max(0.8'f64, postServeHoldSec * 0.28'f64)
  let lookHoldB = max(0.8'f64, postServeHoldSec * 0.32'f64)
  let lookHoldC = max(0.8'f64, postServeHoldSec * 0.22'f64)
  let tailHold = max(0.4'f64, postServeHoldSec - lookHoldA - lookHoldB - lookHoldC - 0.56'f64)
  let localLines = @lines
  let localClock = @readingClock
  let localLooks = @lookCues

  directScene(WaiterActor, WaiterProp, WaiterView):
    castAt waMarcel, castData.marcelRole, castData.marcelProfile
    prop wpDessert, castData.dessertSpec
    carries waMarcel, wpDessert, leftHand
    raw:
      if localLines.len > 0:
        stage.reading(localLines, localClock)
    cutTo wvApproach
    labelBeat "entry"
    pauseFor entryHoldSec
    waMarcel.looksAt DessertLandingPos
    waMarcel.walkTo MarcelStopMark, obstacles = BistroKeepOuts
    labelBeat "arrived"
    cutTo wvService
    waMarcel.looksAt ClaireGazeTarget
    waMarcel.feels feeling(Emotion.relieved, 0.58'f32), float32(preSetDownSec + setDownSec + postServeHoldSec + 1.2'f64)
    pauseFor preSetDownSec
    waMarcel.looksAt DessertLandingPos
    waMarcel.setsDown wpDessert, dessertGripCenter, seconds = setDownSec, manner = HandlingStyle.careful
    labelBeat "served"
    raw:
      if localLooks.len > 0:
        var used = 0.0'f64
        for cue in localLooks:
          stage.looksAt(waMarcel, cue.target)
          if cue.holdSec > 0.01'f64:
            stage.pauseFor(cue.holdSec)
            used += cue.holdSec
          if cue.nodAfter:
            stage.nods(waMarcel)
            used += 0.56'f64
        let rem = postServeHoldSec - used
        if rem > 0.01'f64:
          stage.pauseFor(rem)
      else:
        stage.looksAt(waMarcel, ClaireGazeTarget)
        stage.pauseFor(lookHoldA)
        stage.looksAt(waMarcel, LucasGazeTarget)
        stage.pauseFor(lookHoldB)
        stage.looksAt(waMarcel, ClaireGazeTarget)
        stage.pauseFor(lookHoldC)
        stage.nods(waMarcel)
        stage.pauseFor(tailHold)
    labelBeat "depart"
    cutTo wvDeparture
    waMarcel.exitTo MarcelExitMark
    labelBeat "gone"
    pauseFor exitHoldSec

proc bindMarcelStageCast*(castData: WaiterCast, faceDetail = 2, spectacles = true): StageCast =
  ## Bind Marcel's `CastFace`, `Outfit`, fitted Parisian spectacles, and hand `Finish`
  ## for `rehearseStage` / `playStage`.
  if faceDetail == 2:
    let preset = take(width = 512, height = 512, samples = 8, workers = 4, slices = 1).finalRender()
    preset.bindStageCast(castData.marcel, castData.marcelOutfit, castData.marcelHandSkin,
                         spectacles = spectacles)
  else:
    let actor = StageActor(
      name: "marcel",
      outfitKind: ofFormal,
      buildKind: abAverage,
      skinTone: 0.42'f32,
      build: marcelTorsoBuild,
      style: marcelWalkStyle,
      outfit: castData.marcelOutfit,
      skin: castData.marcelHandSkin,
      face: castData.marcel,
      profile: castData.marcelProfile,
      spectacles: spectacles
    )
    actor.bindStageCastPreview(faceLevels = faceDetail)

proc buildMarcelStage*(
    castData: WaiterCast,
    entryHoldSec = 0.40'f64,
    preSetDownSec = 0.35'f64,
    setDownSec = 1.15'f64,
    postServeHoldSec = 14.0'f64,
    exitHoldSec = 0.50'f64,
    lines: openArray[ActorLine[WaiterActor]] = [],
    readingClock: openArray[ReadingKnot] = [],
    lookCues: openArray[MarcelLookCue] = [],
    faceDetail = 2,
    rehearse = true,
    stillAt = Tick(-1),
    rehearseFirst = Tick(0),
    rehearseDuration = Tick(-1)
): MarcelStage =
  ## Build Marcel's compiled `StagePlan`, `StageCast` binding, and (optionally) baked `StageTake`
  ## via `directScene` + `rehearseStage`. Ready to run standalone or plug directly into `dinner_short.nim`.
  let plan = planMarcelStage(
    castData,
    entryHoldSec = entryHoldSec,
    preSetDownSec = preSetDownSec,
    setDownSec = setDownSec,
    postServeHoldSec = postServeHoldSec,
    exitHoldSec = exitHoldSec,
    lines = lines,
    readingClock = readingClock,
    lookCues = lookCues
  )
  let binding = bindMarcelStageCast(castData, faceDetail = faceDetail)
  let totalDur = plan.stageDuration
  let rFirst = Tick(clamp(int64(rehearseFirst), 0'i64, max(0'i64, int64(totalDur) - 1'i64)))
  let maxDur = max(1'i64, int64(totalDur) - int64(rFirst))
  let rDur = if int64(rehearseDuration) > 0'i64: Tick(min(int64(rehearseDuration), maxDur)) else: Tick(maxDur)
  var takeRig: StageTake = nil
  if rehearse:
    if int64(stillAt) >= 0:
      takeRig = plan.rehearseStage(waMarcel, binding, stillAt, Tick(4000), still = true)
    else:
      takeRig = plan.rehearseStage(waMarcel, binding, rFirst, rDur)

  let servedTk = plan.beatAt("served")
  # `setsDown` has a fixed `reachTicks = 24000` (0.50 s) retraction tail after plate touchdown.
  let tdTk = Tick(max(0'i64, int64(servedTk) - 24000'i64))
  MarcelStage(
    plan: plan,
    take: takeRig,
    binding: binding,
    dressHooks: castData.dressHooks,
    dessertSpec: castData.dessertSpec,
    entryTick: plan.beatAt("entry"),
    arrivalTick: plan.beatAt("arrived"),
    touchdownTick: tdTk,
    servedTick: servedTk,
    departTick: plan.beatAt("depart"),
    goneTick: plan.beatAt("gone"),
    rehearseFirstTick: if int64(stillAt) >= 0: stillAt else: rFirst,
    rehearseLastTick: if int64(stillAt) >= 0: Tick(int64(stillAt) + 4000'i64) else: Tick(int64(rFirst) + int64(rDur))
  )

func marcelWorldEye*(stage: MarcelStage, t: Tick): Option[Vec3] =
  ## Exact live world-space eye position of Marcel at stage tick `t` (none when off-stage/invisible).
  if int64(t) < 0'i64 or int64(t) >= int64(stage.plan.stageDuration):
    return none(Vec3)
  let pose = stage.plan.stageAt(waMarcel, t)
  if not pose.visible:
    return none(Vec3)
  let w = pose.body
  some(apply(w.placement, Point[Local](w.lift)).rawVec3)

proc emitMarcelOnStage*(art: var Sculpture, stage: MarcelStage, t: Tick,
                        name = "marcel", emitDessert = true) =
  ## Emit Marcel (dressed via `marcelDressHooks()`) and the live-tracked anniversary dessert
  ## plate at stage tick `t`, strictly guarded within Marcel's rehearsed window.
  if stage.take != nil and int64(t) >= int64(stage.rehearseFirstTick) and int64(t) < int64(stage.rehearseLastTick):
    let pose = stage.plan.stageAt(waMarcel, t)
    if pose.visible:
      art.playStage(name, stage.take, t, hooks = stage.dressHooks)
  if emitDessert:
    let clampedT = Tick(clamp(int64(t), 0'i64, max(0'i64, int64(stage.plan.stageDuration) - 1'i64)))
    let dPose = stage.plan.propPose(wpDessert, clampedT)
    art.emitAnniversaryDessert(root(), dPose, name = "anniversary_dessert")

proc verifyMarcelStage*(stage: MarcelStage, sampleHz = 24): tuple[
    ok: bool,
    samplesChecked: int,
    minObstacleGapM: float32,
    worstObstacle: string,
    restingBottomY: float32,
    restingErrorMm: float32,
    restingXZErrorMm: float32,
    minCarryPalmDotUp: float32
] =
  ## Exhaustively verify every frame of Marcel's walk, set-down, table service, and exit:
  ## - Zero wrist IK or route exceptions on `stage.plan.stageAt(waMarcel, t)`
  ## - Positive `floorGap` clearance against ALL `BistroKeepOuts` on every visible sample
  ## - Left hand palm-UP orientation (`dot(palmN, +Y) > 0.85`) throughout single-hand cradle carry
  ## - Exact resting plate bottom elevation (`y == ClothSurfaceY == 0.763 m`) after `setsDown`
  let stepTicks = max(1'i64, 48000'i64 div int64(sampleHz))
  let dur = int64(stage.plan.stageDuration)
  result.ok = true
  result.minObstacleGapM = 1e9'f32
  result.worstObstacle = "none"
  result.minCarryPalmDotUp = 1.0'f32
  var carrySamples = 0

  for n in countup(0'i64, dur, stepTicks):
    let t = Tick(n)
    let pose = stage.plan.stageAt(waMarcel, t)
    inc result.samplesChecked
    if pose.visible:
      for ko in BistroKeepOuts:
        let g = pose.body.floorGap(ko)
        if g < result.minObstacleGapM:
          result.minObstacleGapM = g
          result.worstObstacle = ko.name
        if g < 0'f32:
          result.ok = false
      # Audit palm-up waiter cradle orientation on left hand (`i = 1`) throughout carry -> touchdown
      if n <= int64(stage.touchdownTick) and pose.cradle[1] >= 0.98'f32:
        let collar = translation[Local, Local](pose.body.lift + pose.performance.posture.stance.shift)
        let hands = marcelTorsoBuild.fittedHands(marcelTorsoGrade, TorsoPose(collar: collar, stance: pose.body.stance))
        let (mount, _) = pose.stagePalm(hands, 1)
        let worldMount = pose.body.placement * mount
        let palmN = unit(apply(worldMount, Direction[Local](vec3(0'f32, 0'f32, 1'f32))).rawVec3)
        let dotUp = dot(palmN, vec3(0'f32, 1'f32, 0'f32))
        if dotUp < result.minCarryPalmDotUp:
          result.minCarryPalmDotUp = dotUp
        inc carrySamples
  if carrySamples == 0 or result.minCarryPalmDotUp <= 0.85'f32:
    result.ok = false

  # Measure exact world-space lowest vertex of the dessert plate at rest after `setsDown`.
  let restTick = Tick(min(dur, int64(stage.servedTick) + 12000'i64))
  let restState = stage.plan.propAt(wpDessert, restTick)
  doAssert not restState.held, "Dessert should be released on tabletop after setsDown"
  let restPose = stage.plan.propPose(wpDessert, restTick)
  var probeArt: Sculpture
  probeArt.emitAnniversaryDessert(root(), restPose, name = "verify_dessert")
  var minWorldY = 1e9'f32
  for p in probeArt.pieces:
    # Verify ZERO static m.glow > 0 on every dessert piece (preserves 99.98% candle NEE!)
    let g = p.finish.glow
    doAssert max(g[0], max(g[1], g[2])) == 0'f32,
      "Non-zero static glow on dessert piece: " & p.id.string
    for v in p.mesh.vertices:
      let wp = apply(p.toWorld, v).rawVec3
      if wp[1] < minWorldY:
        minWorldY = wp[1]

  let pos = restPose.translationPart
  result.restingBottomY = minWorldY
  result.restingErrorMm = abs(minWorldY - ClothSurfaceY) * 1000.0'f32
  result.restingXZErrorMm = hypot(pos[0] - DessertLandingPos[0], pos[2] - DessertLandingPos[2]) * 1000.0'f32
  if result.restingErrorMm > 0.05'f32 or result.restingXZErrorMm > 0.05'f32:
    result.ok = false

# ---------------------------------------------------------------------------
# 6. Standalone Smoke Test (`when isMainModule`)
# ---------------------------------------------------------------------------

when isMainModule:
  import std/strformat
  echo "[waiter_cast] Building WaiterCast (hairs=2000, faceDetail=1 for fast smoke test)..."
  let castData = buildWaiterCast(hairs = 2000, faceDetail = 1)
  echo "[waiter_cast] Compiling and rehearsing full Marcel walk + set-down + exit stage..."
  let stage = buildMarcelStage(
    castData,
    entryHoldSec = 0.40,
    preSetDownSec = 0.35,
    setDownSec = 1.15,
    postServeHoldSec = 4.0,
    exitHoldSec = 0.40,
    faceDetail = 1,
    rehearse = true
  )
  let audit = verifyMarcelStage(stage, sampleHz = 24)
  echo fmt"[waiter_cast] Stage duration: {float64(int64(stage.plan.stageDuration)) / 48000.0:.2f} s"
  echo fmt"[waiter_cast] Beats: entry={float64(int64(stage.entryTick))/48000.0:.2f}s, " &
       fmt"arrived={float64(int64(stage.arrivalTick))/48000.0:.2f}s, " &
       fmt"touchdown={float64(int64(stage.touchdownTick))/48000.0:.2f}s, " &
       fmt"served={float64(int64(stage.servedTick))/48000.0:.2f}s, " &
       fmt"depart={float64(int64(stage.departTick))/48000.0:.2f}s, " &
       fmt"gone={float64(int64(stage.goneTick))/48000.0:.2f}s"
  echo fmt"[waiter_cast] Audited {audit.samplesChecked} samples: minObstacleGap={audit.minObstacleGapM*1000.0:.1f} mm ({audit.worstObstacle}), minCarryPalmDotUp={audit.minCarryPalmDotUp:.4f}"
  echo fmt"[waiter_cast] Resting plate bottom Y = {audit.restingBottomY:.6f} m (target={ClothSurfaceY:.6f} m, err={audit.restingErrorMm:.3f} mm, xzErr={audit.restingXZErrorMm:.3f} mm)"
  doAssert audit.ok, "Marcel stage verification failed!"

  # Also verify `emitMarcelOnStage` runs cleanly at approach, set-down, served, and exit ticks
  # and confirms zero outer lapel pieces survive `marcelDressHooks()`.
  for (label, tick) in [
    ("approach", Tick((int64(stage.entryTick) + int64(stage.arrivalTick)) div 2)),
    ("set_down", Tick(int64(stage.servedTick) - 18000'i64)),
    ("served",   Tick(int64(stage.servedTick) + 24000'i64)),
    ("depart",   Tick(int64(stage.departTick) + 24000'i64)),
  ]:
    var art: Sculpture
    art.emitMarcelOnStage(stage, tick)
    var lapelCount = 0
    for p in art.pieces:
      let idStr = p.id.string
      if idStr.startsWith("/marcel/"):
        if isMarcelLapelStripTarget(idStr["/marcel/".len .. ^1]):
          inc lapelCount
    doAssert lapelCount == 0, "Outer jacket lapel leaked at " & label
    echo fmt"[waiter_cast] emitMarcelOnStage({label} @ {float64(int64(tick))/48000.0:.2f}s): {art.pieces.len} pieces, 0 outer lapels"

  echo "[waiter_cast] SMOKE TEST PASSED!"
