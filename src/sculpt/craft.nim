## General Architectural & Sculptural Craft Treatment Engine (`sculpt/craft`).
##
## Turns our classical mouldings (`sculpt/architecture`), 3D organic carvings
## (`sculpt/carving`), seam-safe chisel displacement (`cg/modeling_moulding_profile_nim`),
## and weathered chiaroscuro materials (`sculpt/surface`) into a single, reusable
## style & treatment engine applicable across facades, museum interiors, furniture,
## fireplaces, wainscoting, and arbitrary `Sculpture` scenes.
##
## Core vocabulary:
## - `craftStyle` macro: compile-time checked architectural/craft temperament declaration
## - Built-in presets: `modernStarterStyle`, `haussmannBoulevardStyle`, `baroqueMuseumStyle`, `gothicRevivalStyle`
## - `buildStyledFacade`: compiles any `FacadeSpec` (`facade` macro) under a `CraftStyle`
## - `addStyledSalonWall`: transforms any interior wall into a museum-grade panelled salon wall
## - `addStyledFireplaceMantel`: grand Romantic carved fireplace mantel & gilded overmantel mirror
## - `applyCraftChiselPass`: universal seam-safe CAD-edge breaker for any `Sculpture`
import std/[macros, math, sets, strutils]
import ./[api, forms, surface, architecture, carving, ornament_ops, craft_materials]
export api, forms, surface, architecture, carving, ornament_ops, craft_materials

type
  MasonryTreatment* = enum
    mtFlatSlab            ## Plain modern box wall
    mtChiseledAshlar      ## Real 3D beveled, hand-chiseled ashlar stone blocks + recessed dark mortar
    mtRusticatedBugnato   ## Deeply pillowed rusticated stone courses

  CapitalTreatment* = enum
    ctNone
    ctTurnedLathe         ## Fast classical turned echinus/abacus (for distant tiers)
    ctCorinthianAcanthus  ## Full 3D bead-and-reel + 16 curling acanthus leaves + 8 volutes + concave abacus

  ArchTreatment* = enum
    atFlatLintel
    atPlainVoussoirs
    atDraftedVoussoirs    ## Beveled drafted-margin pillow-faced voussoirs + swept archivolt
    atEggAndDartVoussoirs ## Drafted voussoirs + 3D carved egg-and-dart marching around archivolt

  KeystoneTreatment* = enum
    ktNone
    ktRosette             ## Tapering stone keystone + carved floral rosette
    ktBaroqueConsole      ## Grand S-scroll console + cheek volutes + belly acanthus + fluted scallop shell + egg-and-dart cap

  SpandrelTreatment* = enum
    stBare
    stRosettes
    stLaurelSwags         ## Dense overlapping 3D carved stone laurel festoons & ribbons

  TransomTreatment* = enum
    ttPlainGlass
    ttWoodFanlight
    ttForgedIronArabesque ## Forged wrought-iron logarithmic-spiral arabesques + wavy glass + 3D draped curtains

  DetailTier* = enum
    dtMassing             ## Lightweight street-block silhouette
    dtHero                ## Full building / establishing view
    dtMuseumMacro         ## Full close-up museum sculptural density

  CraftStyle* = object
    name*: string
    order*: ArchitecturalOrder
    masonry*: MasonryTreatment
    capitals*: CapitalTreatment
    arches*: ArchTreatment
    keystone*: KeystoneTreatment
    spandrels*: SpandrelTreatment
    transoms*: TransomTreatment
    detailTier*: DetailTier
    ageYears*: float32    ## 0..400 years: drives weathering, pitting, patina & soot
    soot*: float32        ## 0..1 sheltered underside chiaroscuro darkening
    edgeChipM*: float32   ## 0..0.015 m: 3D hand-chisel displacement amplitude on carved stone
    seed*: uint32

  CraftPalette* = object
    arch*: ArchitecturalPalette
    mortar*: Finish
    curtain*: Finish
    gilded*: Finish
    marble*: Finish
    mirror*: Finish
    plaster*: Finish
    fireEmber*: Finish

# ---------------------------------------------------------------------------
# 1. Compile-Time `craftStyle` Metaprogramming Macro
# ---------------------------------------------------------------------------
proc parseCraftName(head: NimNode): tuple[isPub: bool, name: NimNode] {.compileTime.} =
  if head.kind == nnkIdent: return (false, head)
  if head.kind == nnkCommand and head.len == 2 and head[0].kind == nnkIdent and head[0].strVal == "pub":
    return (true, head[1])
  if head.kind == nnkPostfix and head.len == 2 and head[0].strVal == "*":
    return (true, head[1])
  error("Expected `craftStyle <name>:` or `craftStyle pub <name>:`", head)

proc tryCraftFloat(n: NimNode): tuple[ok: bool, val: float64] {.compileTime.} =
  case n.kind
  of nnkFloatLit..nnkFloat64Lit: (true, n.floatVal)
  of nnkIntLit..nnkUInt64Lit: (true, float64(n.intVal))
  of nnkPrefix:
    if n.len == 2 and n[0].kind == nnkIdent:
      let inner = tryCraftFloat(n[1])
      if inner.ok:
        if n[0].strVal == "-": return (true, -inner.val)
        if n[0].strVal == "+": return (true, inner.val)
    (false, 0.0)
  of nnkDotExpr:
    if n.len == 2 and n[1].kind == nnkIdent:
      let inner = tryCraftFloat(n[0])
      if inner.ok:
        case n[1].strVal
        of "mm": return (true, inner.val * 0.001)
        of "cm": return (true, inner.val * 0.01)
        of "m": return (true, inner.val)
        else: discard
    (false, 0.0)
  else: (false, 0.0)

proc checkCraftBound(label: string, n: NimNode, lo, hi: float64) {.compileTime.} =
  let c = tryCraftFloat(n)
  if c.ok and (c.val < lo or c.val > hi):
    error("Compile-time craftStyle error: `" & label & "` = " & $c.val &
          " outside physical range [" & $lo & " .. " & $hi & "]", n)

macro craftStyle*(head: untyped, body: untyped): untyped =
  ## Compile-time validated architectural & sculptural treatment style DSL.
  ## Validates physical bounds (`ageYears` in 0..500, `soot` in 0..1, `edgeChip` in 0..15mm)
  ## and emits a zero-overhead `func <name>(): CraftStyle`.
  let (isPub, nameNode) = parseCraftName(head)
  if body.kind != nnkStmtList or body.len == 0:
    error("craftStyle body cannot be empty", body)

  var orderNode = ident("aoRomanticBeauxArts")
  var masonryNode = ident("mtChiseledAshlar")
  var capitalsNode = ident("ctCorinthianAcanthus")
  var archesNode = ident("atEggAndDartVoussoirs")
  var keystoneNode = ident("ktBaroqueConsole")
  var spandrelsNode = ident("stLaurelSwags")
  var transomsNode = ident("ttForgedIronArabesque")
  var detailNode = ident("dtHero")
  var ageNode = newLit(150.0'f32)
  var sootNode = newLit(0.78'f32)
  var chipNode = newLit(0.0030'f32)
  var seedNode = newLit(1875'u32)
  var seen = initHashSet[string]()

  for st in body:
    if st.kind == nnkCommentStmt: continue
    if st.kind != nnkAsgn or st[0].kind != nnkIdent:
      error("Expected `field = value` assignment inside craftStyle", st)
    let k = st[0].strVal
    if seen.containsOrIncl(k):
      error("Duplicate craftStyle field `" & k & "`", st)
    let v = st[1]
    case k
    of "order": orderNode = v
    of "masonry": masonryNode = v
    of "capitals": capitalsNode = v
    of "arches": archesNode = v
    of "keystone": keystoneNode = v
    of "spandrels": spandrelsNode = v
    of "transoms": transomsNode = v
    of "detailTier": detailNode = v
    of "ageYears":
      checkCraftBound("ageYears", v, 0.0, 500.0)
      ageNode = v
    of "soot":
      checkCraftBound("soot", v, 0.0, 1.0)
      sootNode = v
    of "edgeChip":
      checkCraftBound("edgeChip", v, 0.0, 0.015)
      chipNode = v
    of "seed":
      seedNode = v
    else:
      error("Unknown craftStyle field `" & k & "`", st)

  let fnName = if isPub: postfix(nameNode, "*") else: nameNode
  let styleNameLit = newLit(nameNode.strVal)
  result = quote do:
    func `fnName`(): CraftStyle =
      CraftStyle(
        name: `styleNameLit`,
        order: `orderNode`,
        masonry: `masonryNode`,
        capitals: `capitalsNode`,
        arches: `archesNode`,
        keystone: `keystoneNode`,
        spandrels: `spandrelsNode`,
        transoms: `transomsNode`,
        detailTier: `detailNode`,
        ageYears: float32(`ageNode`),
        soot: float32(`sootNode`),
        edgeChipM: float32(`chipNode`),
        seed: uint32(`seedNode`)
      )

# ---------------------------------------------------------------------------
# 2. Built-in Compiled CraftStyle Presets
# ---------------------------------------------------------------------------
craftStyle pub modernStarterStyle:
  order = aoModernStarter
  masonry = mtFlatSlab
  capitals = ctNone
  arches = atFlatLintel
  keystone = ktNone
  spandrels = stBare
  transoms = ttPlainGlass
  detailTier = dtMassing
  ageYears = 5.0
  soot = 0.08
  edgeChip = 0.0.mm

craftStyle pub haussmannBoulevardStyle:
  order = aoRomanticBeauxArts
  masonry = mtChiseledAshlar
  capitals = ctCorinthianAcanthus
  arches = atDraftedVoussoirs
  keystone = ktBaroqueConsole
  spandrels = stRosettes
  transoms = ttForgedIronArabesque
  detailTier = dtHero
  ageYears = 135.0
  soot = 0.68
  edgeChip = 2.8.mm

craftStyle pub baroqueMuseumStyle:
  order = aoRomanticBeauxArts
  masonry = mtChiseledAshlar
  capitals = ctCorinthianAcanthus
  arches = atEggAndDartVoussoirs
  keystone = ktBaroqueConsole
  spandrels = stLaurelSwags
  transoms = ttForgedIronArabesque
  detailTier = dtMuseumMacro
  ageYears = 185.0
  soot = 0.85
  edgeChip = 3.2.mm

craftStyle pub gothicRevivalStyle:
  order = aoVictorianGothic
  masonry = mtChiseledAshlar
  capitals = ctCorinthianAcanthus
  arches = atDraftedVoussoirs
  keystone = ktRosette
  spandrels = stRosettes
  transoms = ttForgedIronArabesque
  detailTier = dtHero
  ageYears = 220.0
  soot = 0.88
  edgeChip = 4.0.mm

# ---------------------------------------------------------------------------
# 3. Compiled Chiaroscuro Architectural & Museum Interior Materials
# ---------------------------------------------------------------------------
material craftLimestoneWeathered:
  stationary
  base:
    albedo = vec3(0.54, 0.51, 0.45)
    roughness = 0.88
    metal = 0.0
  paired:
    let macroVar = fbm2(worldX * 1.15 + 7.3, worldY * 1.15 - 4.1, worldZ * 1.15 + 9.2)
    let meso = fbm2(worldX * 5.8 - 13.7, worldY * 5.8 + 8.4, worldZ * 5.8 - 6.1)
    let chisel = ridged(worldX * 18.0 + 19.4, worldY * 26.0 - 11.2, worldZ * 18.0 + 5.8)
    let pits = smoothstep(0.62, 0.91, fbm2(worldX * 34.0 - 22.1, worldY * 34.0 + 15.3, worldZ * 34.0 - 17.9) * 0.5 + 0.5)
    let fineGrit = noise(worldX * 82.0 + 29.6, worldY * 82.0 - 18.4, worldZ * 82.0 + 12.7)
    relief = meso * 0.0024 + chisel * 0.0014 - pits * 0.0040 + fineGrit * 0.00065
    let edgeWear = saturate(varyingX)
    let crevice = saturate(varyingY)
    let contact = saturate(varyingZ)
    let upFace = saturate(normalY)
    let downFace = saturate(-normalY)
    let drip = smoothstep(0.46, 0.86, fbm2(worldX * 3.8 + 31.2, worldY * 0.42 - 14.8, worldZ * 3.8 + 21.5) * 0.5 + 0.5)
    let bleached = saturate(edgeWear * 0.72 + upFace * 0.30 * (1.0 - crevice))
    let soot = saturate(downFace * 0.56 + crevice * 0.78 + contact * 0.70 + drip * 0.30)
    let lichen = smoothstep(0.62, 0.86, fbm2(worldX * 6.5 - 27.3, worldY * 6.5 + 19.1, worldZ * 6.5 - 11.4) * 0.5 + 0.5 + upFace * 0.24 + crevice * 0.26) * upFace * 0.48
    let baseT = saturate(0.45 + 0.45 * macroVar + 0.22 * meso)
    let sootAmt = clamp(pow(soot, 1.15) * 0.80, 0.0, 0.85)
    let pitMul = 1.0 - pits * 0.40
    red = mix(mix(mix(mix(0.40, 0.58, baseT), 0.76, bleached * 0.56), 0.16, lichen), 0.065, sootAmt) * pitMul
    green = mix(mix(mix(mix(0.385, 0.545, baseT), 0.735, bleached * 0.56), 0.19, lichen), 0.060, sootAmt) * pitMul
    blue = mix(mix(mix(mix(0.355, 0.475, baseT), 0.665, bleached * 0.56), 0.11, lichen), 0.056, sootAmt) * pitMul
    roughness = clamp(0.84 + sootAmt * 0.12 + pits * 0.08 - bleached * 0.06, 0.72, 0.98)

material pub craftCarvedTrim:
  stationary
  base:
    albedo = vec3(0.56, 0.52, 0.45)
    roughness = 0.78
    metal = 0.0
  paired:
    let strata = fbm2(worldX * 1.4 + 14.2, worldY * 5.2 - 9.7, worldZ * 1.4 + 6.3)
    let claw = sin((worldX * 135.0 + worldZ * 135.0 + worldY * 45.0) + strata * 3.8) * 0.5 + 0.5
    let pores = smoothstep(0.64, 0.90, fbm2(worldX * 48.0 - 18.6, worldY * 48.0 + 12.1, worldZ * 48.0 - 8.5) * 0.5 + 0.5)
    let oolite = noise(worldX * 165.0 + 25.3, worldY * 165.0 - 16.9, worldZ * 165.0 + 14.7)
    let mica = smoothstep(0.84, 0.96, noise(worldX * 280.0 - 31.4, worldY * 280.0 + 22.8, worldZ * 280.0 - 19.2) * 0.5 + 0.5)
    relief = strata * 0.0038 + claw * 0.0014 - pores * 0.0046 + oolite * 0.0020
    let edgeWear = saturate(varyingX)
    let crevice = saturate(varyingY)
    let contact = saturate(varyingZ)
    let downFace = saturate(-normalY)
    let upFace = saturate(normalY)
    let blockTone = fbm2(worldX * 1.35 + 37.1, worldY * 1.35 - 24.5, worldZ * 1.35 + 16.8) * 0.5 + 0.5
    let fossil = smoothstep(0.76, 0.94, oolite * 0.5 + 0.5)
    let baseT = saturate(blockTone * 0.72 + (strata * 0.5 + 0.5) * 0.28)
    let wearT = saturate(edgeWear * 0.62 + upFace * 0.16)
    let undercut = saturate(crevice * 0.86 + contact * 0.78 + downFace * 0.52)
    let ucAmt = clamp(pow(undercut, 1.15) * 0.78, 0.0, 0.84)
    let mul = (1.0 - pores * 0.42) * (0.94 + 0.12 * claw)
    red = mix(mix(mix(mix(0.41, 0.60, baseT), 0.32, fossil * 0.36), 0.76, wearT), 0.085, ucAmt) * mul
    green = mix(mix(mix(mix(0.385, 0.555, baseT), 0.30, fossil * 0.36), 0.725, wearT), 0.078, ucAmt) * mul
    blue = mix(mix(mix(mix(0.338, 0.475, baseT), 0.265, fossil * 0.36), 0.645, wearT), 0.068, ucAmt) * mul
    roughness = clamp(0.76 + undercut * 0.18 + pores * 0.14 - edgeWear * 0.18 - mica * 0.34, 0.38, 0.98)

## Warm veined Italian Statuario / Breche marble for museum fireplaces, columns & plinths!
material craftCarvedMarble:
  stationary
  base:
    albedo = vec3(0.74, 0.71, 0.65)
    roughness = 0.20
    metal = 0.0
    coat = 0.36
    coatRoughness = 0.12
  paired:
    let drift = fbm2(worldX * 2.6 + 8.9, worldY * 2.6 - 5.4, worldZ * 2.6 + 11.7)
    let rawVein = ridged(worldX * 3.6 + drift * 1.9 + 17.2, worldY * 3.0 - drift * 1.5 - 12.6, worldZ * 3.4 + drift * 1.2 + 9.1)
    let vein = pow(saturate(rawVein), 5.0)
    let fineVein = pow(saturate(ridged2(worldX * 11.5 + drift * 1.4 - 23.4, worldY * 11.5 - drift + 16.8, worldZ * 11.5 + drift - 14.3)), 6.0)
    let cryst = noise(worldX * 185.0 + 31.7, worldY * 185.0 - 21.3, worldZ * 185.0 + 18.9)
    relief = -(vein * 0.0014 + fineVein * 0.0008) + cryst * 0.00065
    let edgeWear = saturate(varyingX)
    let crevice = saturate(varyingY)
    let contact = saturate(varyingZ)
    let vStrong = smoothstep(0.18, 0.72, vein + fineVein * 0.65)
    let vGold = smoothstep(0.45, 0.88, vein)
    let cloud = fbm2(worldX * 4.5 - 29.1, worldY * 4.5 + 14.2, worldZ * 4.5 - 22.8) * 0.5 + 0.5
    let darkT = cloud * 0.16 + vStrong * 0.72
    let pat = saturate(crevice * 0.75 + contact * 0.68)
    red = mix(mix(mix(mix(0.78, 0.28, darkT), 0.48, vGold * 0.48), 0.86, edgeWear * 0.28), 0.10, pat * 0.64)
    green = mix(mix(mix(mix(0.75, 0.27, darkT), 0.37, vGold * 0.48), 0.84, edgeWear * 0.28), 0.09, pat * 0.64)
    blue = mix(mix(mix(mix(0.69, 0.25, darkT), 0.22, vGold * 0.48), 0.79, edgeWear * 0.28), 0.08, pat * 0.64)
    roughness = clamp(0.14 + vStrong * 0.24 + pat * 0.42 + (cryst * 0.5 + 0.5) * 0.08 - edgeWear * 0.05, 0.09, 0.76)
    coat = clamp(0.38 * (1.0 - pat * 0.75 - vStrong * 0.45), 0.02, 0.44)

## Antique water-gilded museum frame gold & patinated ormolu bronze!
material pub craftGildedBronze:
  stationary
  base:
    albedo = vec3(0.78, 0.58, 0.22)
    roughness = 0.26
    metal = 0.94
  paired:
    let burnish = fbm2(worldX * 24.0 + 16.4, worldY * 24.0 - 11.8, worldZ * 24.0 + 7.2) * 0.5 + 0.5
    relief = burnish * 0.00020
    let edgeWear = saturate(varyingX)
    let crevice = saturate(varyingY)
    let contact = saturate(varyingZ)
    let baseT = saturate(0.45 + 0.40 * burnish + 0.35 * edgeWear)
    let boleT = smoothstep(0.68, 0.95, edgeWear * burnish) * 0.38
    let patT = saturate(crevice * 0.80 + contact * 0.72) * 0.78
    red = mix(mix(mix(0.11, 0.88, baseT), 0.32, boleT), 0.11, patT)
    green = mix(mix(mix(0.085, 0.68, baseT), 0.11, boleT), 0.085, patT)
    blue = mix(mix(mix(0.045, 0.26, baseT), 0.06, boleT), 0.045, patT)
    roughness = clamp(0.22 + contact * 0.34 - edgeWear * 0.08, 0.14, 0.68)

## Heritage Haussmann duck-egg / warm mineral French lime plaster for interior salon panels!
material craftSalonPlaster:
  stationary
  base:
    albedo = vec3(0.24, 0.29, 0.27)
    roughness = 0.76
    metal = 0.0
  paired:
    let trowel = fbm2(worldX * 2.8 - 12.3, worldY * 2.8 + 18.7, worldZ * 2.8 - 9.4)
    let grit = noise(worldX * 55.0 + 21.1, worldY * 55.0 - 15.9, worldZ * 55.0 + 13.6)
    relief = trowel * 0.0012 + grit * 0.00035
    let edgeWear = saturate(varyingX)
    let contact = saturate(varyingZ)
    let t = saturate(trowel * 0.5 + 0.5)
    let mul = 1.0 - contact * 0.42
    red = mix(mix(0.18, 0.29, t), 0.38, edgeWear * 0.28) * mul
    green = mix(mix(0.23, 0.35, t), 0.42, edgeWear * 0.28) * mul
    blue = mix(mix(0.215, 0.32, t), 0.39, edgeWear * 0.28) * mul
    roughness = clamp(0.74 + contact * 0.16, 0.58, 0.92)

material craftAntiqueWalnut:
  stationary
  base:
    albedo = vec3(0.10, 0.044, 0.022)
    roughness = 0.32
    metal = 0.0
    coat = 0.46
    coatRoughness = 0.16
  paired:
    let warp = fbm2(worldX * 2.8 + 15.1, worldY * 0.7 - 8.3, worldZ * 2.8 + 12.4)
    let grain = sin(worldX * 115.0 + worldZ * 115.0 + warp * 2.0) * 0.5 + 0.5
    let pores = noise(worldX * 210.0 - 19.7, worldY * 32.0 + 13.5, worldZ * 210.0 - 7.8) * 0.5 + 0.5
    relief = grain * 0.00018 - pores * 0.00016
    let edgeWear = saturate(varyingX)
    let crevice = saturate(varyingY)
    let contact = saturate(varyingZ)
    let gpT = grain * 0.65 + pores * 0.35
    let mul = 1.0 - saturate(crevice * 0.7 + contact * 0.65) * 0.70
    red = mix(mix(0.055, 0.13, gpT), 0.24, edgeWear * 0.34) * mul
    green = mix(mix(0.022, 0.058, gpT), 0.13, edgeWear * 0.34) * mul
    blue = mix(mix(0.011, 0.028, gpT), 0.068, edgeWear * 0.34) * mul
    roughness = clamp(0.28 + contact * 0.30 - edgeWear * 0.08, 0.16, 0.72)

material pub craftForgedIron:
  stationary
  base:
    albedo = vec3(0.042, 0.045, 0.048)
    roughness = 0.38
    metal = 0.88
  paired:
    let hammer = fbm2(worldX * 42.0 + 23.4, worldY * 42.0 - 17.2, worldZ * 42.0 + 9.8)
    relief = hammer * 0.00055
    let edgeWear = saturate(varyingX)
    let contact = saturate(varyingZ)
    red = mix(mix(0.032, 0.11, edgeWear * 0.65), 0.14, contact * 0.36)
    green = mix(mix(0.034, 0.115, edgeWear * 0.65), 0.072, contact * 0.36)
    blue = mix(mix(0.038, 0.12, edgeWear * 0.65), 0.038, contact * 0.36)
    roughness = clamp(0.32 + contact * 0.30 - edgeWear * 0.14, 0.16, 0.76)

material craftWavyGlass:
  stationary
  base:
    albedo = vec3(0.018, 0.028, 0.036)
    roughness = 0.035
    metal = 0.0
    coat = 0.98
    coatRoughness = 0.025
    refract = 0.68
    ior = 1.52
  paired:
    let wave = fbm2(worldX * 3.5 + 11.1, worldY * 2.2 - 7.7, worldZ * 3.5 + 13.3)
    relief = wave * 0.00095
    red = 0.018
    green = 0.028
    blue = 0.036

material craftSlateRoof:
  stationary
  base:
    albedo = vec3(0.12, 0.14, 0.17)
    roughness = 0.48
    metal = 0.04
    coat = 0.16
    coatRoughness = 0.28
  paired:
    let row = floor(worldY / 0.24)
    let rFrac = worldY / 0.24 - row
    let stag = (row - 2.0 * floor(row * 0.5)) * 0.5
    let col = floor((worldX + worldZ) / 0.22 + stag)
    let cFrac = (worldX + worldZ) / 0.22 + stag - col
    let lapStep = smoothstep(0.0, 0.12, rFrac)
    let seam = 1.0 - smoothstep(0.02, 0.06, min(cFrac, 1.0 - cFrac))
    let flake = fbm2(worldX * 9.0 - 16.2, worldY * 9.0 + 11.9, worldZ * 9.0 - 8.4)
    relief = lapStep * 0.0038 - seam * 0.0022 + flake * 0.0014
    let h = noise(col * 4.1 + 19.3, row * 6.7 - 12.7, 0.5) * 0.5 + 0.5
    let mul = 1.0 - seam * 0.44
    red = mix(0.09, 0.17, h) * mul
    green = mix(0.105, 0.19, h) * mul
    blue = mix(0.13, 0.22, h) * mul
    roughness = clamp(0.42 + h * 0.16, 0.30, 0.68)

material craftShutterSage:
  stationary
  base:
    albedo = vec3(0.11, 0.175, 0.145)
    roughness = 0.60
    metal = 0.0
  paired:
    let grain = noise(worldX * 16.0 + 14.8, worldY * 85.0 - 9.3, worldZ * 16.0 + 21.6)
    let flake = fbm2(worldX * 14.0 - 22.5, worldY * 14.0 + 17.1, worldZ * 14.0 - 13.9) * 0.5 + 0.5
    relief = grain * 0.00032 - smoothstep(0.72, 0.90, flake) * 0.00045
    let edgeWear = saturate(varyingX)
    let contact = saturate(varyingZ)
    let gT = grain * 0.5 + 0.5
    let chipT = smoothstep(0.45, 0.85, edgeWear * 0.75 + flake * 0.35) * 0.62
    let mul = 1.0 - contact * 0.52
    red = mix(mix(0.075, 0.145, gT), 0.28, chipT) * mul
    green = mix(mix(0.135, 0.215, gT), 0.22, chipT) * mul
    blue = mix(mix(0.110, 0.175, gT), 0.16, chipT) * mul
    roughness = clamp(0.58 + contact * 0.25, 0.38, 0.88)

material pub craftDarkMortar:
  stationary
  base:
    albedo = vec3(0.38, 0.355, 0.31)
    roughness = 0.96
    metal = 0.0
  paired:
    let grit = fbm2(worldX * 55.0 + 27.3, worldY * 55.0 - 19.8, worldZ * 55.0 + 11.2)
    let sand = noise(worldX * 190.0 - 14.6, worldY * 190.0 + 23.1, worldZ * 190.0 - 16.4)
    relief = grit * 0.0042 + sand * 0.0018
    let mul = (0.80 + 0.34 * (grit * 0.5 + 0.5)) * (0.90 + 0.20 * sand)
    red = 0.38 * mul
    green = 0.355 * mul
    blue = 0.31 * mul

proc makeCraftPalette*(style: CraftStyle): CraftPalette =
  ## Synthesizes a complete, cohesive architectural & interior material palette for `style`.
  let stoneMat =
    if style.order == aoModernStarter:
      enamel(vec3(0.76, 0.74, 0.70), 0.0'f32, 0.82'f32)
    else:
      craftLimestoneWeathered()
  let trimMat =
    if style.order == aoModernStarter:
      enamel(vec3(0.68, 0.67, 0.65), 0.0'f32, 0.78'f32)
    else:
      craftCarvedTrim()
  let plinthMat =
    if style.order == aoModernStarter:
      enamel(vec3(0.52, 0.51, 0.49), 0.0'f32, 0.86'f32)
    else:
      craftLimestoneWeathered()

  let arch = ArchitecturalPalette(
    stone: stoneMat,
    trimStone: trimMat,
    plinthStone: plinthMat,
    wood: craftAntiqueWalnut(),
    shutterWood: craftShutterSage(),
    iron: craftForgedIron(),
    brass: craftGildedBronze(),
    slate: craftSlateRoof(),
    zinc: enamel(vec3(0.30, 0.34, 0.38), metal = 0.74'f32, roughness = 0.42'f32),
    glass: craftWavyGlass(),
    interiorGlow: enamel(vec3(0.95, 0.64, 0.28), metal = 0.0'f32, roughness = 0.85'f32, glow = vec3(3.4, 1.75, 0.52))
  )
  CraftPalette(
    arch: arch,
    mortar: craftDarkMortar(),
    curtain: enamel(vec3(0.72, 0.64, 0.50), metal = 0.0'f32, roughness = 0.88'f32, sheen = 0.65'f32),
    gilded: craftGildedBronze(),
    marble: craftCarvedMarble(),
    mirror: enamel(vec3(0.86, 0.88, 0.86), metal = 0.96'f32, roughness = 0.045'f32),
    plaster: craftSalonPlaster(),
    fireEmber: enamel(vec3(0.95, 0.38, 0.08), metal = 0.0'f32, roughness = 0.85'f32, glow = vec3(16.0, 5.2, 0.95))
  )

# ---------------------------------------------------------------------------
# 4. General Styled Facade Compiler (Upgrades ANY `facade` Macro Blueprint!)
# ---------------------------------------------------------------------------
proc addStyledBayAshlar(art: var Sculpture, site: Mount,
                        bayWidth, storyHeight, openW, sillY, springY, archRise, wallDepth: float32,
                        style: CraftStyle, pal: CraftPalette, baySeed: uint32) =
  ## Delegates chiseled 3D bay stonework to the general `addMasonryField` primitive
  ## (powered by Cartograph `modeling-ornament-layout-nim`) + dark mortar reveal backing!
  let halfW = bayWidth * 0.5'f32
  let openHalf = openW * 0.5'f32
  if sillY > 0.02'f32:
    art.put(site, "mortar_apron", blockMesh(vec3(bayWidth, sillY, wallDepth - 0.025'f32)),
            pal.mortar, moveBy(0'f32, sillY * 0.5'f32, -wallDepth * 0.5'f32 - 0.012'f32))
  let jambW = max(0.06'f32, halfW - openHalf)
  let jambH = max(0.2'f32, springY - sillY)
  for sIdx, sgn in [-1'f32, 1'f32]:
    art.put(site, "mortar_jamb_" & $sIdx, blockMesh(vec3(jambW, jambH, wallDepth - 0.025'f32)),
            pal.mortar, moveBy(sgn * (openHalf + jambW * 0.5'f32), sillY + jambH * 0.5'f32, -wallDepth * 0.5'f32 - 0.012'f32))
  art.addConcaveArchSpandrel(site.child("mortar_spandrel", moveBy(0'f32, springY, -0.020'f32)),
                             bayWidth, openW + 0.02'f32, archRise + 0.01'f32,
                             max(0.12'f32, storyHeight - (springY + archRise)),
                             wallDepth - 0.020'f32,
                             (if style.order == aoVictorianGothic: akPointedGothic else: akSemicircular),
                             pal.mortar)
  let opKind = if style.order == aoVictorianGothic: woPointedArch else: woSemicircularArch
  let openings = [WallOpening(kind: opKind, centerX: 0'f32, sillY: sillY, springY: springY, width: openW, archRise: archRise)]
  art.addMasonryField(site, bayWidth, storyHeight, wallDepth, courseH = 0.36'f32, blockW = 0.66'f32,
                      mortarGap = 0.011'f32, openings = openings,
                      stoneFinish = pal.arch.stone, mortarFinish = pal.mortar,
                      chipAmp = style.edgeChipM,
                      subdivSteps = (if style.detailTier == dtMuseumMacro: 3 else: 2),
                      seed = baySeed, emitBacking = false)

proc buildStyledFacade*(art: var Sculpture, site: Mount, spec: FacadeSpec,
                        style: CraftStyle, paletteOverride: ptr CraftPalette = nil) =
  ## General CraftStyle compiler for ANY `facade` macro blueprint!
  ## Applies chiseled 3D masonry, Corinthian acanthus capitals, drafted voussoirs,
  ## 3D egg-and-dart archivolts, crisp Baroque scallop console keystones, laurel swags,
  ## forged wrought-iron arabesque fanlights, wavy glass + draped curtains, and seam-safe
  ## chisel treatment across the entire building.
  let pal = if paletteOverride != nil: paletteOverride[] else: makeCraftPalette(style)
  if style.order == aoModernStarter:
    buildFacade(art, site, spec, aoModernStarter, pal.arch)
    return

  let corbelMesh = scrollCorbelMesh(0.32'f32, 0.24'f32, 0.135'f32)
  let rosetteMesh = carvedRosetteMesh(0.068'f32, 0.032'f32, 22)
  let hw = spec.width * 0.5'f32
  let chip = style.edgeChipM
  let archKind = if style.order == aoVictorianGothic: akPointedGothic else: akSemicircular

  var curY = 0.0'f32
  var totalWallH = 0.0'f32
  for b in spec.bands:
    case b.kind
    of fbPlinth: totalWallH += b.plinthHeight
    of fbStory: totalWallH += b.story.height
    of fbBeltCourse: totalWallH += b.beltHeight
    of fbEntablature: totalWallH += b.entablatureHeight
    of fbRoof: discard

  # Solid architectural side/rear massing
  let sideWall = blockMesh(vec3(spec.wallDepth, totalWallH, spec.depth - spec.wallDepth), metres(0.008'f32), 1)
  art.put(site, "side_wall_L", sideWall, pal.arch.stone,
          moveBy(-hw + spec.wallDepth * 0.5'f32, totalWallH * 0.5'f32, -(spec.depth + spec.wallDepth) * 0.5'f32))
  art.put(site, "side_wall_R", sideWall, pal.arch.stone,
          moveBy( hw - spec.wallDepth * 0.5'f32, totalWallH * 0.5'f32, -(spec.depth + spec.wallDepth) * 0.5'f32))
  art.put(site, "rear_wall", blockMesh(vec3(spec.width, totalWallH, spec.wallDepth)), pal.arch.stone,
          moveBy(0'f32, totalWallH * 0.5'f32, -spec.depth + spec.wallDepth * 0.5'f32))

  for bandIdx, band in spec.bands:
    case band.kind
    of fbPlinth:
      let pH = band.plinthHeight
      let pSite = site.child("plinth_" & $bandIdx, moveBy(0'f32, curY, 0'f32))
      art.put(pSite, "base_core", blockMesh(vec3(spec.width + 0.06'f32, pH, spec.depth + 0.06'f32)),
              pal.mortar, moveBy(0'f32, pH * 0.5'f32, -spec.depth * 0.5'f32 + 0.01'f32))
      let nCourses = max(2, int(round(pH / 0.24'f32)))
      let cH = pH / float32(nCourses)
      let nBlocks = max(6, int(round(spec.width / 0.72'f32)))
      let bW = spec.width / float32(nBlocks)
      for r in 0..<nCourses:
        let stag = if r mod 2 == 1: bW * 0.5'f32 else: 0'f32
        for c in 0..<nBlocks:
          let bx = -hw + (float32(c) + 0.5'f32) * bW + (if stag > 0'f32 and c < nBlocks - 1: stag else: 0'f32)
          if abs(bx) > hw - bW * 0.35'f32: continue
          let blk = chiseledStoneBlock(vec3(bW - 0.016'f32, cH - 0.014'f32, 0.075'f32),
                                       0.013'f32, chip * 1.15'f32, 2, style.seed + uint32(r * 41 + c * 17))
          art.put(pSite, "plinth_ashlar_" & $r & "_" & $c, blk, pal.arch.plinthStone,
                  moveBy(bx, (float32(r) + 0.5'f32) * cH, 0.042'f32))
      let capPath = [vec3(-hw - 0.02'f32, pH - 0.14'f32, -spec.depth), vec3(-hw - 0.02'f32, pH - 0.14'f32, 0'f32),
                     vec3( hw + 0.02'f32, pH - 0.14'f32, 0'f32), vec3( hw + 0.02'f32, pH - 0.14'f32, -spec.depth)]
      art.put(pSite, "plinth_cap", chiselSculptMesh(sweepMouldingMesh(plinthCapProfile(), capPath), chip * 0.6'f32, 16.0'f32, style.seed + 5'u32),
              pal.arch.trimStone)
      curY += pH

    of fbBeltCourse:
      let bH = band.beltHeight
      let bSite = site.child("belt_" & $bandIdx, moveBy(0'f32, curY, 0'f32))
      art.put(bSite, "belt_wall", blockMesh(vec3(spec.width, bH, spec.wallDepth)), pal.arch.stone,
              moveBy(0'f32, bH * 0.5'f32, -spec.wallDepth * 0.5'f32))
      let beltPath = [vec3(-hw - 0.01'f32, 0.02'f32, -spec.depth), vec3(-hw - 0.01'f32, 0.02'f32, 0'f32),
                      vec3( hw + 0.01'f32, 0.02'f32, 0'f32), vec3( hw + 0.01'f32, 0.02'f32, -spec.depth)]
      art.put(bSite, "belt_moulding",
              chiselSculptMesh(sweepMouldingMesh(beltCourseProfile(), beltPath), chip * 0.55'f32, 16.0'f32, style.seed + uint32(bandIdx * 23)),
              pal.arch.trimStone)
      if style.arches == atEggAndDartVoussoirs and style.detailTier != dtMassing:
        art.addEggAndDartRow(bSite.child("belt_ed", moveBy(0'f32, bH * 0.62'f32, 0.088'f32)),
                             spec.width * 0.96'f32, 0.115'f32, 0.072'f32, 0.052'f32, pal.arch.trimStone)
      curY += bH

    of fbStory:
      let st = band.story
      let stSite = site.child("story_" & st.name, moveBy(0'f32, curY, 0'f32))
      let qW = st.quoinWidth
      if qW > 0.05'f32:
        let cornerWall = blockMesh(vec3(qW, st.height, spec.wallDepth))
        for sIdx, sgn in [-1'f32, 1'f32]:
          art.put(stSite, "corner_wall_" & $sIdx, cornerWall, pal.mortar,
                  moveBy(sgn * (hw - qW * 0.5'f32), st.height * 0.5'f32, -spec.wallDepth * 0.5'f32))
          # Chiseled alternating long-short corner quoins
          let qSite = stSite.child("quoins_" & $sIdx, moveBy(sgn * hw, 0'f32, 0'f32))
          let nQ = max(4, int(round(st.height / 0.36'f32)))
          let qH = st.height / float32(nQ)
          for qi in 0..<nQ:
            let w = if (qi mod 2 == 0): qW * 1.14'f32 else: qW * 0.74'f32
            let qm = chiseledStoneBlock(vec3(w, qH - 0.013'f32, 0.42'f32), 0.015'f32, chip, 2,
                                        style.seed + uint32(bandIdx * 300 + sIdx * 90 + qi * 11))
            art.put(qSite, "quoin_" & $qi, qm, pal.arch.trimStone,
                    moveBy(-sgn * (w * 0.5'f32 - 0.024'f32), (float32(qi) + 0.5'f32) * qH, -0.155'f32))

      let innerW = spec.width - 2.0'f32 * qW
      let bayW = innerW / float32(st.bays)
      let centerBay = st.bays div 2

      for b in 0..<st.bays:
        let bx = -innerW * 0.5'f32 + (float32(b) + 0.5'f32) * bayW
        let bSite = stSite.child("bay_" & $b, moveBy(bx, 0'f32, 0'f32))
        let op = if st.hasCenter and b == centerBay: st.centerOpening else: st.flankOpening
        let w = op.width
        let sillY = if op.kind == okPortal: 0.0'f32 else: op.sill
        let effRise = op.archRise
        let rectH = max(0.6'f32, op.height - effRise)
        let springY = sillY + rectH
        let archMount = bSite.child("arch", moveBy(0'f32, springY, 0'f32))

        # 1. Masonry surround (Chiseled 3D Ashlar vs Smooth Slab)
        if style.masonry in {mtChiseledAshlar, mtRusticatedBugnato}:
          art.addStyledBayAshlar(bSite, bayW, st.height, w, sillY, springY, effRise, spec.wallDepth,
                                 style, pal, style.seed + uint32(bandIdx * 700 + b * 113))
        else:
          if sillY > 0.02'f32:
            art.put(bSite, "apron", blockMesh(vec3(bayW, sillY, spec.wallDepth)), pal.arch.stone,
                    moveBy(0'f32, sillY * 0.5'f32, -spec.wallDepth * 0.5'f32))
          let jambW = max(0.08'f32, (bayW - w) * 0.5'f32)
          for sIdx, sgn in [-1'f32, 1'f32]:
            art.put(bSite, "jamb_" & $sIdx, blockMesh(vec3(jambW, rectH, spec.wallDepth)), pal.arch.stone,
                    moveBy(sgn * (w * 0.5'f32 + jambW * 0.5'f32), sillY + rectH * 0.5'f32, -spec.wallDepth * 0.5'f32))
          art.addConcaveArchSpandrel(archMount, bayW, w, effRise, max(0.14'f32, st.height - (springY + effRise)),
                                     spec.wallDepth, archKind, pal.arch.stone)

        # 2. Arch enrichment (drafted voussoirs + swept archivolt + 3D egg-and-dart + impost cornices!)
        let ringW = if op.kind == okPortal: 0.175'f32 else: 0.145'f32
        let proj = if op.kind == okPortal: 0.068'f32 else: 0.056'f32
        if style.arches in {atDraftedVoussoirs, atEggAndDartVoussoirs}:
          art.addChiseledVoussoirs(archMount, w, effRise, ringW, proj, archKind,
                                   (if op.kind == okPortal: 11 else: 9), pal.arch.trimStone,
                                   style.seed + uint32(bandIdx * 53 + b * 19))
        else:
          art.addRadiatingVoussoirs(archMount, w, effRise, ringW, proj, archKind, 9, style.order, pal.arch)

        let hood = sweepArchMesh(archivoltProfile(), w + ringW * 2.04'f32, effRise + ringW * 1.02'f32, archKind, 30)
        art.put(archMount, "archivolt", chiselSculptMesh(hood, chip * 0.45'f32, 18.0'f32, style.seed + uint32(b)),
                pal.arch.trimStone, moveBy(0'f32, 0'f32, 0.008'f32))

        if style.arches == atEggAndDartVoussoirs and style.detailTier != dtMassing:
          art.addEggAndDartArch(archMount.child("arch_ed", moveBy(0'f32, 0'f32, 0.050'f32)),
                                w + ringW * 2.48'f32, effRise + ringW * 1.24'f32,
                                0.092'f32, 0.062'f32, 0.042'f32, archKind, pal.arch.trimStone)

        # Moulded impost blocks terminating arch springlines cleanly
        for sIdx, sgn in [-1'f32, 1'f32]:
          let ix = sgn * (w * 0.5'f32 + ringW + 0.01'f32)
          let impSite = archMount.child("impost_" & $sIdx, moveBy(ix, -0.02'f32, 0'f32))
          let impM = sweepMouldingMesh(windowSillProfile(), [vec3(-0.17'f32, -0.095'f32, 0'f32), vec3(0.17'f32, -0.095'f32, 0'f32)])
          art.put(impSite, "impost_mould", impM, pal.arch.trimStone)

        # 3. Sculpted Keystone (Baroque fluted-shell console vs Rosette)
        case style.keystone
        of ktBaroqueConsole:
          let kw = if op.kind == okPortal: 0.30'f32 else: 0.23'f32
          let kh = if op.kind == okPortal: 0.50'f32 else: 0.38'f32
          let kd = if op.kind == okPortal: 0.21'f32 else: 0.16'f32
          art.addSculptedConsoleKeystone(archMount.child("keystone", moveBy(0'f32, effRise + ringW * 0.96'f32, 0'f32)),
                                         kw, kh, kd, pal.arch.trimStone)
        of ktRosette:
          art.addCarvedKeystone(archMount.child("keystone", moveBy(0'f32, effRise + ringW * 0.85'f32, 0'f32)),
                                0.24'f32, 0.36'f32, 0.14'f32, style.order, pal.arch, rosetteMesh)
        of ktNone: discard

        # 4. Spandrel Enrichment (Carved Laurel Swags or Floral Rosettes)
        if style.spandrels == stLaurelSwags and style.detailTier == dtMuseumMacro and op.kind == okPortal:
          for sIdx, sgn in [-1'f32, 1'f32]:
            let swSite = archMount.child("spandrel_swag_" & $sIdx,
                                         moveBy(sgn * (w * 0.48'f32), effRise + 0.42'f32, 0.018'f32) * roll(radians(-sgn * 0.46'f32)))
            art.addLaurelSwag(swSite, span = 0.58'f32, sag = 0.14'f32, reliefZ = 0.048'f32, finish = pal.arch.trimStone)
        elif style.spandrels in {stRosettes, stLaurelSwags}:
          for sIdx, sgn in [-1'f32, 1'f32]:
            art.put(archMount, "spandrel_ros_" & $sIdx, rosetteMesh, pal.arch.trimStone,
                    moveBy(sgn * (w * 0.44'f32), effRise + 0.10'f32, 0.022'f32))

        # 5. Opening Fill: Portal Doors + Wrought-Iron Arabesque Fanlight OR Arched Casement Window!
        let sashZ = -spec.wallDepth * 0.56'f32
        if op.kind == okPortal:
          # Carved bolection double walnut doors + forged iron arabesque fanlight + draped foyer curtains!
          let leafW = w * 0.5'f32 - 0.010'f32
          let stileW = 0.12'f32
          let panelW = max(0.18'f32, leafW - stileW * 2.0'f32)
          let bolecProf = bolectionProfile()
          let doorRos = carvedRosetteMesh(0.034'f32, 0.016'f32, 18)
          for lIdx, sgn in [-1'f32, 1'f32]:
            let lf = bSite.child("door_leaf_" & $lIdx, moveBy(sgn * (leafW * 0.5'f32 + 0.005'f32), 0'f32, sashZ))
            art.put(lf, "core", blockMesh(vec3(leafW, rectH, 0.042'f32)), pal.arch.wood, moveBy(0'f32, rectH * 0.5'f32, -0.02'f32))
            let stile = blockMesh(vec3(stileW, rectH, 0.072'f32), metres(0.006'f32), 2)
            art.put(lf, "stile_L", stile, pal.arch.wood, moveBy(-leafW * 0.5'f32 + stileW * 0.5'f32, rectH * 0.5'f32, 0'f32))
            art.put(lf, "stile_R", stile, pal.arch.wood, moveBy( leafW * 0.5'f32 - stileW * 0.5'f32, rectH * 0.5'f32, 0'f32))
            art.put(lf, "rail_bot", blockMesh(vec3(leafW, 0.24'f32, 0.074'f32), metres(0.006'f32), 2), pal.arch.wood, moveBy(0'f32, 0.12'f32, 0'f32))
            art.put(lf, "rail_mid", blockMesh(vec3(leafW, 0.20'f32, 0.074'f32), metres(0.006'f32), 2), pal.arch.wood, moveBy(0'f32, 0.94'f32, 0'f32))
            art.put(lf, "rail_top", blockMesh(vec3(leafW, 0.18'f32, 0.074'f32), metres(0.006'f32), 2), pal.arch.wood, moveBy(0'f32, rectH - 0.09'f32, 0'f32))
            for pIdx, pb in [(y0: 0.26'f32, y1: 0.82'f32), (y0: 1.06'f32, y1: rectH - 0.20'f32)]:
              let pH = pb.y1 - pb.y0
              art.put(lf, "raised_" & $pIdx, blockMesh(vec3(panelW - 0.05'f32, pH - 0.05'f32, 0.038'f32), metres(0.015'f32), 2),
                      pal.arch.wood, moveBy(0'f32, (pb.y0 + pb.y1) * 0.5'f32, 0.020'f32))
              art.put(lf, "bolec_t_" & $pIdx, sweepMouldingMesh(bolecProf, [vec3(-panelW * 0.48'f32, pb.y1 - 0.035'f32, 0.012'f32), vec3(panelW * 0.48'f32, pb.y1 - 0.035'f32, 0.012'f32)]), pal.arch.wood)
              art.put(lf, "bolec_b_" & $pIdx, sweepMouldingMesh(bolecProf, [vec3(-panelW * 0.48'f32, pb.y0, 0.012'f32), vec3(panelW * 0.48'f32, pb.y0, 0.012'f32)]), pal.arch.wood)
              if pIdx == 1:
                for cIdx, pt in [(-panelW * 0.44'f32, pb.y1 - 0.04'f32), (panelW * 0.44'f32, pb.y1 - 0.04'f32)]:
                  art.put(lf, "ros_" & $cIdx, doorRos, pal.arch.wood, moveBy(pt[0], pt[1], 0.038'f32))
            # Sculpted bronze scallop-shell knocker & heavy drop ring
            art.put(lf, "knocker_shell", scallopShellMesh(0.052'f32, 0.022'f32, 7, 24, 8), pal.gilded,
                    moveBy(0'f32, 1.40'f32, 0.040'f32))
            art.put(lf, "knocker_ring", torus(0.054'f32, 0.011'f32, 20, 8), pal.gilded,
                    moveBy(0'f32, 1.34'f32, 0.062'f32) * pitch(radians(float32(PI) * 0.5'f32)))

          art.put(bSite, "transom", blockMesh(vec3(w, 0.11'f32, 0.14'f32), metres(0.009'f32), 2), pal.arch.wood, moveBy(0'f32, rectH, sashZ + 0.02'f32))
          if style.transoms == ttForgedIronArabesque:
            art.addWroughtIronArchGrille(archMount.child("iron_grille", moveBy(0'f32, 0.03'f32, sashZ + 0.06'f32)),
                                         w - 0.06'f32, effRise - 0.03'f32, pal.arch.iron, pal.gilded)
          art.put(archMount, "glass", blockMesh(vec3(w + 0.04'f32, effRise + 0.06'f32, 0.012'f32)), pal.arch.glass,
                  moveBy(0'f32, effRise * 0.5'f32, sashZ - 0.02'f32))
          art.addDrapedInteriorCurtains(archMount.child("curtains", moveBy(0'f32, -0.04'f32, sashZ - 0.18'f32)),
                                        w * 1.02'f32, effRise + 0.25'f32, pal.curtain)
          art.put(archMount, "glow", blockMesh(vec3(w + 0.08'f32, effRise + 0.08'f32, 0.02'f32)), pal.arch.interiorGlow,
                  moveBy(0'f32, effRise * 0.5'f32, -spec.wallDepth - 0.35'f32))

          if op.steps > 0:
            let stepH = 0.165'f32; let stepRun = 0.34'f32
            for s in 0..<op.steps:
              let sw = w + 0.52'f32 + float32(s) * 0.22'f32
              let sd = float32(s + 1) * stepRun + 0.20'f32
              art.put(bSite, "step_" & $s,
                      chiseledStoneBlock(vec3(sw, stepH, sd), 0.012'f32, chip, 2, style.seed + uint32(s * 31)),
                      pal.arch.plinthStone, moveBy(0'f32, -float32(s) * stepH - stepH * 0.5'f32, sd * 0.5'f32 - 0.18'f32))
        else:
          # Arched window sash + forged iron arabesque fanlight + wavy glass + draped interior curtains!
          let frameW = 0.062'f32
          let vJamb = blockMesh(vec3(frameW, rectH, 0.08'f32), metres(0.005'f32), 2)
          art.put(bSite, "sash_L", vJamb, pal.arch.wood, moveBy(-w * 0.5'f32 + frameW * 0.5'f32, sillY + rectH * 0.5'f32, sashZ))
          art.put(bSite, "sash_R", vJamb, pal.arch.wood, moveBy( w * 0.5'f32 - frameW * 0.5'f32, sillY + rectH * 0.5'f32, sashZ))
          art.put(bSite, "sash_bot", blockMesh(vec3(w, frameW, 0.08'f32), metres(0.005'f32), 2), pal.arch.wood, moveBy(0'f32, sillY + frameW * 0.5'f32, sashZ))
          art.put(bSite, "sash_transom", blockMesh(vec3(w, 0.075'f32, 0.09'f32), metres(0.006'f32), 2), pal.arch.wood, moveBy(0'f32, springY, sashZ + 0.01'f32))
          art.put(bSite, "mullion_c", blockMesh(vec3(0.044'f32, rectH, 0.065'f32), metres(0.005'f32), 2), pal.arch.wood, moveBy(0'f32, sillY + rectH * 0.5'f32, sashZ))
          for mIdx in 1..2:
            art.put(bSite, "muntin_" & $mIdx, blockMesh(vec3(w - 0.06'f32, 0.024'f32, 0.04'f32), metres(0.003'f32), 1),
                    pal.arch.wood, moveBy(0'f32, sillY + rectH * float32(mIdx) / 3.0'f32, sashZ))
          if style.transoms == ttForgedIronArabesque:
            art.addWroughtIronArchGrille(archMount.child("win_grille", moveBy(0'f32, 0.03'f32, sashZ + 0.05'f32)),
                                         w - 0.06'f32, effRise - 0.03'f32, pal.arch.iron, pal.gilded)
          let totH = rectH + effRise
          art.put(bSite, "glass", blockMesh(vec3(w + 0.04'f32, totH + 0.04'f32, 0.012'f32)), pal.arch.glass,
                  moveBy(0'f32, sillY + totH * 0.5'f32, sashZ - 0.025'f32))
          art.addDrapedInteriorCurtains(bSite.child("win_curtains", moveBy(0'f32, sillY, sashZ - 0.16'f32)),
                                        w * 0.98'f32, totH * 0.96'f32, pal.curtain)
          art.put(bSite, "room_glow", blockMesh(vec3(w + 0.08'f32, totH + 0.08'f32, 0.02'f32)), pal.arch.interiorGlow,
                  moveBy(0'f32, sillY + totH * 0.5'f32, -spec.wallDepth - 0.35'f32))

          if op.balcony:
            art.addWroughtIronBalcony(bSite.child("balcony", moveBy(0'f32, sillY, 0'f32)),
                                      w + 0.24'f32, 0.42'f32, pal.arch, corbelMesh)
          else:
            let sillM = sweepMouldingMesh(windowSillProfile(), [vec3(-(w * 0.5'f32 + 0.14'f32), sillY - 0.095'f32, 0'f32),
                                                                vec3( (w * 0.5'f32 + 0.14'f32), sillY - 0.095'f32, 0'f32)])
            art.put(bSite, "sill", chiselSculptMesh(sillM, chip * 0.5'f32, 18.0'f32, style.seed + uint32(b)), pal.arch.trimStone)
            art.put(bSite, "sill_cap", chiseledStoneBlock(vec3(w + 0.28'f32, 0.048'f32, 0.18'f32), 0.008'f32, chip * 0.7'f32, 2, style.seed + uint32(b + 7)),
                    pal.arch.trimStone, moveBy(0'f32, sillY - 0.01'f32, 0.05'f32))
            for cIdx, sgn in [-1'f32, 1'f32]:
              art.put(bSite, "sill_corb_" & $cIdx, corbelMesh, pal.arch.trimStone,
                      moveBy(sgn * (w * 0.42'f32), sillY - 0.09'f32, 0'f32) * stretch(0.82'f32, 0.72'f32, 0.72'f32))

          if op.pediment:
            let pedY = springY + effRise + 0.27'f32
            let pedHalf = w * 0.5'f32 + 0.26'f32
            let pedPeak = 0.28'f32
            art.put(bSite, "ped_crown",
                    chiselSculptMesh(sweepMouldingMesh(pedimentCrownProfile(),
                      [vec3(-pedHalf, pedY, 0.04'f32), vec3(0'f32, pedY + pedPeak, 0.04'f32), vec3(pedHalf, pedY, 0.04'f32)]),
                      chip * 0.5'f32, 18.0'f32, style.seed + uint32(b + 13)), pal.arch.trimStone)
            art.put(bSite, "ped_bed", sweepMouldingMesh(windowSillProfile(),
                    [vec3(-pedHalf * 0.96'f32, pedY - 0.095'f32, 0.02'f32), vec3(pedHalf * 0.96'f32, pedY - 0.095'f32, 0.02'f32)]), pal.arch.trimStone)
            art.put(bSite, "ped_tymp", extrudeConcaveMesh([[-pedHalf * 0.90'f32, 0'f32], [pedHalf * 0.90'f32, 0'f32], [0'f32, pedPeak * 0.88'f32]], 0.09'f32, 0'f32),
                    pal.arch.stone, moveBy(0'f32, pedY, 0'f32))

          if op.shutters:
            let jambW = max(0.08'f32, (bayW - w) * 0.5'f32)
            let shutW = min(w * 0.36'f32, max(0.24'f32, jambW * 0.76'f32))
            let shutH = rectH * 0.96'f32
            let stileM = blockMesh(vec3(0.055'f32, shutH, 0.036'f32), metres(0.004'f32), 1)
            let railM = blockMesh(vec3(shutW, 0.065'f32, 0.036'f32), metres(0.004'f32), 1)
            let louverM = blockMesh(vec3(shutW - 0.09'f32, 0.026'f32, 0.032'f32), metres(0.003'f32), 1)
            let nL = max(8, int(shutH / 0.075'f32))
            for sIdx, sgn in [-1'f32, 1'f32]:
              let shSite = bSite.child("shutter_" & $sIdx,
                                       moveBy(sgn * (w * 0.5'f32 + 0.08'f32 + shutW * 0.5'f32), sillY + shutH * 0.5'f32, 0.035'f32) * yaw(radians(-sgn * 0.09'f32)))
              art.put(shSite, "st_o", stileM, pal.arch.shutterWood, moveBy( sgn * (shutW * 0.5'f32 - 0.028'f32), 0'f32, 0'f32))
              art.put(shSite, "st_i", stileM, pal.arch.shutterWood, moveBy(-sgn * (shutW * 0.5'f32 - 0.028'f32), 0'f32, 0'f32))
              art.put(shSite, "r_t", railM, pal.arch.shutterWood, moveBy(0'f32,  shutH * 0.5'f32 - 0.032'f32, 0'f32))
              art.put(shSite, "r_m", railM, pal.arch.shutterWood, moveBy(0'f32,  0'f32, 0'f32))
              art.put(shSite, "r_b", railM, pal.arch.shutterWood, moveBy(0'f32, -shutH * 0.5'f32 + 0.032'f32, 0'f32))
              for lv in 0..<nL:
                let ly = -shutH * 0.44'f32 + float32(lv) / float32(nL - 1) * (shutH * 0.88'f32)
                if abs(ly) < 0.045'f32: continue
                art.put(shSite, "lv_" & $lv, louverM, pal.arch.shutterWood, moveBy(0'f32, ly, 0'f32) * pitch(radians(0.45'f32)))

      # 6. Fluted Corinthian Pilasters with Full Carved 3D Acanthus & Volute Capitals!
      if st.pilasters and style.capitals != ctNone:
        let colR = 0.12'f32
        let plinthH = 0.14'f32
        let baseProfH = 0.24'f32
        let capH = 0.40'f32
        let shaftH = max(0.5'f32, st.height - plinthH - baseProfH - capH)
        let shaftMesh = flutedColumnMesh(shaftH, colR * 1.02'f32, colR * 0.90'f32, flutes = 18, fluteDepth = 0.012'f32, entasis = 0.036'f32, sides = 56)
        let baseMesh = turnedBalusterMesh(pilasterBaseProfile(), sides = 32)
        for p in 0..st.bays:
          let px = -innerW * 0.5'f32 + float32(p) * bayW
          let pSite = stSite.child("pilaster_" & $p, moveBy(px, 0'f32, 0.03'f32))
          if style.capitals == ctCorinthianAcanthus:
            art.put(pSite, "plinth", chiseledStoneBlock(vec3(colR * 3.1'f32, plinthH, colR * 2.2'f32), 0.008'f32, chip * 0.8'f32, 2, style.seed + uint32(p * 19)),
                    pal.arch.trimStone, moveBy(0'f32, plinthH * 0.5'f32, colR * 0.28'f32))
            art.put(pSite, "base", baseMesh, pal.arch.trimStone, moveBy(0'f32, plinthH, 0'f32) * stretch(colR / 0.12'f32, 1'f32, colR / 0.12'f32))
            art.put(pSite, "shaft", shaftMesh, pal.arch.trimStone, moveBy(0'f32, plinthH + baseProfH - 0.01'f32, 0'f32))
            art.addCorinthianCapital(pSite.child("cap", moveBy(0'f32, plinthH + baseProfH + shaftH - 0.02'f32, 0'f32)),
                                     shaftRadius = colR * 0.90'f32, height = capH, finish = pal.arch.trimStone)
          else:
            art.addFlutedPilaster(pSite, st.height, colR, style.order, pal.arch)
      curY += st.height

    of fbEntablature:
      let eSite = site.child("entablature_" & $bandIdx, moveBy(0'f32, curY, 0'f32))
      art.addEntablatureBand(eSite, spec.width, spec.depth, band.entablatureHeight,
                             band.dentils, band.corbels, style.order, pal.arch, corbelMesh)
      if style.arches == atEggAndDartVoussoirs and style.detailTier != dtMassing:
        art.addEggAndDartRow(eSite.child("ent_ed", moveBy(0'f32, band.entablatureHeight * 0.36'f32, 0.092'f32)),
                             spec.width * 0.96'f32, 0.12'f32, 0.072'f32, 0.052'f32, pal.arch.trimStone)
      curY += band.entablatureHeight

    of fbRoof:
      let rSite = site.child("roof_" & $bandIdx, moveBy(0'f32, curY, 0'f32))
      if band.roofKind == rkMansard:
        art.addMansardRoofBand(rSite, spec.width, spec.depth, band.roofHeight,
                               band.dormers, band.cresting, style.order, pal.arch, corbelMesh)
      else:
        art.put(rSite, "parapet", chiseledStoneBlock(vec3(spec.width, band.roofHeight, 0.36'f32), 0.012'f32, chip, 2, style.seed + 91'u32),
                pal.arch.trimStone, moveBy(0'f32, band.roofHeight * 0.5'f32, -0.18'f32))
      curY += band.roofHeight

# ---------------------------------------------------------------------------
# 5. General Non-Facade Object Builders (Museum Salon Wainscoting & Fireplace Mantel!)
# ---------------------------------------------------------------------------
proc addStyledFireplaceMantel*(art: var Sculpture, site: Mount,
                               width = 1.95'f32, height = 1.48'f32, depth = 0.44'f32,
                               style: CraftStyle, paletteOverride: ptr CraftPalette = nil) =
  ## Grand carved Romantic/Baroque fireplace mantel & gilded overmantel mirror frame
  ## built from the EXACT SAME `CraftStyle`, `moulding`, `carving`, and `chiselSculptMesh` engine!
  let pal = if paletteOverride != nil: paletteOverride[] else: makeCraftPalette(style)
  let mat = if style.order == aoModernStarter: pal.arch.stone else: pal.marble
  let chip = style.edgeChipM * 0.55'f32
  let openW = width * 0.52'f32
  let openH = height * 0.64'f32

  # Beveled hearth slab on floor
  art.put(site, "hearth_slab",
          chiseledStoneBlock(vec3(width + 0.44'f32, 0.065'f32, depth + 0.48'f32), 0.010'f32, chip, 2, style.seed + 1'u32),
          mat, moveBy(0'f32, 0.032'f32, depth * 0.5'f32 + 0.16'f32))

  if style.order == aoModernStarter:
    # Plain boxy drywall/concrete modern fireplace surround
    let jW = (width - openW) * 0.5'f32
    for sIdx, sgn in [-1'f32, 1'f32]:
      art.put(site, "jamb_" & $sIdx, blockMesh(vec3(jW, openH, depth)), mat,
              moveBy(sgn * (openW * 0.5'f32 + jW * 0.5'f32), openH * 0.5'f32 + 0.065'f32, depth * 0.5'f32))
    art.put(site, "header", blockMesh(vec3(width, height - openH, depth)), mat,
            moveBy(0'f32, openH + (height - openH) * 0.5'f32 + 0.065'f32, depth * 0.5'f32))
    art.put(site, "firebox_back", blockMesh(vec3(openW, openH, 0.06'f32)), pal.arch.iron,
            moveBy(0'f32, openH * 0.5'f32 + 0.065'f32, 0.04'f32))
    return

  # 1. Recessed blackened cast-iron firebox & glowing hearth coals + ornate wrought-iron andirons!
  art.put(site, "firebox_back", blockMesh(vec3(openW + 0.06'f32, openH + 0.04'f32, 0.06'f32)), pal.arch.iron,
          moveBy(0'f32, openH * 0.5'f32 + 0.065'f32, 0.04'f32))
  for sIdx, sgn in [-1'f32, 1'f32]:
    art.put(site, "firebox_cheek_" & $sIdx, blockMesh(vec3(0.05'f32, openH, depth * 0.85'f32)), pal.arch.iron,
            moveBy(sgn * (openW * 0.5'f32), openH * 0.5'f32 + 0.065'f32, depth * 0.42'f32))
  # Cast-iron embossed fireback medallion + glowing log ember bed
  art.put(site, "fireback_shell", scallopShellMesh(0.24'f32, 0.036'f32, 11, 32, 10), pal.arch.iron,
          moveBy(0'f32, openH * 0.42'f32 + 0.065'f32, 0.08'f32))
  for e in 0..4:
    let ex = (float32(e) - 2.0'f32) * 0.11'f32
    art.put(site, "ember_" & $e, ball(0.052'f32, 10, 8), pal.fireEmber,
            moveBy(ex, 0.13'f32, 0.22'f32) * stretch(1.3'f32, 0.65'f32, 1.1'f32))
  # Pair of turned bronze & wrought-iron Baroque andirons (fire dogs)
  let andironPost = turnedBalusterMesh(classicBalusterProfile(), 20)
  for sIdx, sgn in [-1'f32, 1'f32]:
    art.put(site, "andiron_" & $sIdx, andironPost, pal.gilded,
            moveBy(sgn * (openW * 0.34'f32), 0.065'f32, 0.36'f32) * stretch(0.68'f32, 0.82'f32, 0.68'f32))

  # 2. Carved Marble Mantel Body + Arched Firebox Spandrel + Fluted Corinthian Pilasters!
  let jambW = (width - openW) * 0.5'f32
  let archRise = 0.16'f32
  let springY = 0.065'f32 + openH - archRise
  for sIdx, sgn in [-1'f32, 1'f32]:
    let jx = sgn * (openW * 0.5'f32 + jambW * 0.5'f32)
    art.put(site, "jamb_block_" & $sIdx,
            chiseledStoneBlock(vec3(jambW, openH - archRise, depth), 0.010'f32, chip, 2, style.seed + uint32(sIdx * 13)),
            mat, moveBy(jx, 0.065'f32 + (openH - archRise) * 0.5'f32, depth * 0.5'f32))
    # Engaged fluted Corinthian half-column flanking each fireplace cheek!
    let colR = 0.082'f32
    let pSite = site.child("mantel_col_" & $sIdx, moveBy(sgn * (width * 0.5'f32 - 0.18'f32), 0.065'f32, depth))
    art.put(pSite, "plinth", blockMesh(vec3(colR * 2.9'f32, 0.10'f32, colR * 2.0'f32), metres(0.006'f32), 2),
            mat, moveBy(0'f32, 0.05'f32, colR * 0.22'f32))
    art.put(pSite, "base", turnedBalusterMesh(pilasterBaseProfile(), 24), mat,
            moveBy(0'f32, 0.10'f32, 0'f32) * stretch(colR / 0.13'f32, 0.62'f32, colR / 0.13'f32))
    let shaftH = height - 0.64'f32
    art.put(pSite, "shaft", flutedColumnMesh(shaftH, colR * 1.02'f32, colR * 0.90'f32, 16, 0.009'f32, 0.032'f32, 48),
            mat, moveBy(0'f32, 0.24'f32, 0'f32))
    art.addCorinthianCapital(pSite.child("cap", moveBy(0'f32, 0.24'f32 + shaftH - 0.01'f32, 0'f32)),
                             shaftRadius = colR * 0.90'f32, height = 0.26'f32, finish = mat)

  # Concave segmental arch spandrel & swept firebox arch moulding + crisp scallop shell keystone!
  let fArch = site.child("fire_arch", moveBy(0'f32, springY, depth))
  art.addConcaveArchSpandrel(fArch, width, openW, archRise, max(0.24'f32, height - (openH + 0.065'f32) + 0.04'f32),
                             depth, akSegmental, mat)
  art.put(fArch, "fire_mould", sweepArchMesh(bolectionProfile(), openW + 0.08'f32, archRise + 0.04'f32, akSegmental, 28),
          mat, moveBy(0'f32, 0'f32, 0.006'f32))
  if style.arches == atEggAndDartVoussoirs:
    art.addEggAndDartArch(fArch.child("fire_ed", moveBy(0'f32, 0'f32, 0.028'f32)),
                          openW + 0.16'f32, archRise + 0.08'f32, 0.068'f32, 0.042'f32, 0.028'f32, akSegmental, mat)

  # Central Baroque fluted scallop shell & carved laurel frieze swags across the mantel breast!
  art.put(site, "mantel_shell", scallopShellMesh(0.145'f32, 0.048'f32, 9, 36, 12), mat,
          moveBy(0'f32, springY + archRise + 0.04'f32, depth + 0.025'f32))
  for sIdx, sgn in [-1'f32, 1'f32]:
    art.addLaurelSwag(site.child("mantel_swag_" & $sIdx, moveBy(sgn * 0.44'f32, springY + archRise + 0.22'f32, depth + 0.015'f32)),
                      span = 0.56'f32, sag = 0.11'f32, reliefZ = 0.036'f32, finish = mat)

  # 3. Deeply Projecting Swept Cyma-Recta Mantel Shelf + Carved Corbels + Egg-and-Dart Bed!
  let shelfY = height - 0.16'f32
  let shHW = width * 0.5'f32 + 0.12'f32
  let shelfPath = [vec3(-shHW, shelfY, 0'f32), vec3(-shHW, shelfY, depth + 0.04'f32),
                   vec3( shHW, shelfY, depth + 0.04'f32), vec3( shHW, shelfY, 0'f32)]
  art.put(site, "mantel_cornice",
          chiselSculptMesh(sweepMouldingMesh(beltCourseProfile(), shelfPath), chip * 0.5'f32, 20.0'f32, style.seed + 29'u32), mat)
  art.put(site, "mantel_top_slab",
          chiseledStoneBlock(vec3(width + 0.42'f32, 0.065'f32, depth + 0.24'f32), 0.010'f32, chip, 2, style.seed + 37'u32),
          mat, moveBy(0'f32, height + 0.02'f32, depth * 0.5'f32 + 0.08'f32))
  art.addEggAndDartRow(site.child("mantel_ed", moveBy(0'f32, height - 0.065'f32, depth + 0.13'f32)),
                       width + 0.20'f32, 0.072'f32, 0.048'f32, 0.036'f32, mat)

  # 4. Ornate Water-Gilded Baroque Overmantel Mirror Frame (Composed Purely From `addPanelFrame`!)
  let mirW = width * 0.72'f32
  let mirH = 1.62'f32
  var mirSpec = initPanelFrame(mirW, mirH, pal.gilded, pal.mirror, pal.gilded, bolectionProfile())
  mirSpec.raisedCore = false
  mirSpec.coreDepth = 0.018'f32
  mirSpec.frameInset = 0.06'f32
  mirSpec.zOffset = 0.02'f32
  mirSpec.cornerRosettes = true
  mirSpec.rosetteRadius = 0.052'f32
  mirSpec.crestShell = true
  mirSpec.crestVolutes = true
  mirSpec.crestAcanthus = true
  mirSpec.crestScale = 1.08'f32
  art.addPanelFrame(site.child("overmantel_mirror", moveBy(0'f32, height + 0.055'f32, 0.04'f32)), mirSpec)

proc addStyledSalonWall*(art: var Sculpture, site: Mount,
                         width = 6.2'f32, height = 3.85'f32, panels = 4,
                         style: CraftStyle, paletteOverride: ptr CraftPalette = nil) =
  ## Transforms a plain interior wall into a Romantic Parisian museum salon wall:
  ## swept classical baseboard, bolection-panelled walnut wainscoting, dado chair rail,
  ## upper plaster boiserie frames with gilded corner rosettes, and egg-and-dart crown cornice!
  let pal = if paletteOverride != nil: paletteOverride[] else: makeCraftPalette(style)
  let hw = width * 0.5'f32
  # Base wall backing
  art.put(site, "salon_plaster", blockMesh(vec3(width, height, 0.20'f32)), pal.plaster,
          moveBy(0'f32, height * 0.5'f32, -0.10'f32))
  if style.order == aoModernStarter: return

  let dadoY = 0.96'f32
  let basePath = [vec3(-hw, 0.0'f32, 0'f32), vec3(hw, 0.0'f32, 0'f32)]
  # Swept walnut wainscot baseboard + chair rail
  art.put(site, "baseboard", sweepMouldingMesh(plinthCapProfile(), basePath), pal.arch.wood)
  art.put(site, "wainscot_band", blockMesh(vec3(width, dadoY, 0.032'f32)), pal.arch.wood,
          moveBy(0'f32, dadoY * 0.5'f32, 0.016'f32))
  art.put(site, "dado_rail", sweepMouldingMesh(windowSillProfile(), basePath), pal.arch.wood,
          moveBy(0'f32, dadoY - 0.06'f32, 0.02'f32))

  # Recessed bolection panels across wainscoting AND upper plaster boiserie frames via `addPanelFrame`!
  let cellW = width / float32(max(2, panels))
  let bolec = bolectionProfile()
  for i in 0..<panels:
    let cx = -hw + (float32(i) + 0.5'f32) * cellW
    let pW = cellW - 0.28'f32
    var wainSpec = initPanelFrame(pW, 0.58'f32, pal.arch.wood, pal.arch.wood, pal.gilded, bolec)
    wainSpec.coreDepth = 0.024'f32; wainSpec.coreBevel = 0.010'f32
    wainSpec.zOffset = 0.022'f32; wainSpec.frameInset = 0.045'f32
    art.addPanelFrame(site.child("wain_" & $i, moveBy(cx, 0.24'f32, 0'f32)), wainSpec)

    let uBot = dadoY + 0.26'f32
    let uH = max(0.6'f32, height - 0.52'f32 - uBot)
    var boisSpec = initPanelFrame(pW, uH, pal.arch.trimStone, pal.plaster, pal.gilded, bolec)
    boisSpec.hasCore = false; boisSpec.zOffset = 0.004'f32; boisSpec.frameInset = 0.05'f32
    boisSpec.cornerRosettes = true; boisSpec.topRosettesOnly = true; boisSpec.rosetteRadius = 0.038'f32
    art.addPanelFrame(site.child("bois_" & $i, moveBy(cx, uBot, 0'f32)), boisSpec)

  # Grand ceiling crown cornice + 3D carved egg-and-dart band!
  art.put(site, "crown_cornice", sweepMouldingMesh(romanticCorniceProfile(), basePath), pal.arch.trimStone,
          moveBy(0'f32, height - 0.34'f32, 0'f32))
  art.addEggAndDartRow(site.child("crown_ed", moveBy(0'f32, height - 0.25'f32, 0.088'f32)),
                       width * 0.96'f32, 0.095'f32, 0.062'f32, 0.044'f32, pal.arch.trimStone)

# ---------------------------------------------------------------------------
# 6. Universal Sculpture Chisel Treatment Pass (Works on ANY Scene!)
# ---------------------------------------------------------------------------
proc applyCraftChiselPass*(art: var Sculpture, chipAmpM = 0.0025'f32,
                           freq = 18.0'f32, seed: uint32 = 101'u32,
                           includePattern = "") =
  ## Universal post-assembly craft pass: walks any `Sculpture` and applies seam-safe
  ## hand-chiseled displacement to stone/architectural meshes (skipping glass, iron,
  ## and fine curve hair/foliage), preserving watertight creases and valid normals.
  if chipAmpM <= 1e-6'f32: return
  for i in 0..<art.pieces.len:
    let id = art.pieces[i].id.string
    if includePattern.len > 0 and includePattern notin id: continue
    if "glass" in id or "mirror" in id or "glow" in id or "iron" in id or "grille" in id: continue
    if art.pieces[i].mesh == nil or art.pieces[i].mesh.triangles.len == 0: continue
    if art.pieces[i].mesh.vertices.len > 2500: continue # Skip dense sculpted organics already carved
    art.pieces[i].mesh = chiselSculptMesh(art.pieces[i].mesh, chipAmpM, freq, seed + uint32(i * 19))

# ---------------------------------------------------------------------------
# 7. Museum Sculptural Vessels & Carved Furniture (Urns, Tufted Cushions, Benches)
# ---------------------------------------------------------------------------
proc addBaroqueUrn*(art: var Sculpture, site: Mount, height = 0.72'f32,
                    bodyFinish, trimFinish: Finish) =
  ## Classical Medici / Baroque sculpted urn: moulded pedestal foot, fluted krater bowl,
  ## ring of 8 curving 3D acanthus leaves wrapping the calyx, bead-and-reel necking,
  ## swept flaring lip, and paired logarithmic-spiral volute handles!
  let s = height / 0.72'f32
  # Moulded square plinth base
  art.put(site, "urn_plinth",
          blockMesh(vec3(0.28'f32 * s, 0.065'f32 * s, 0.28'f32 * s), metres(0.008'f32 * s), 2),
          bodyFinish, moveBy(0'f32, 0.032'f32 * s, 0'f32))
  # Classical turned krater silhouette (foot -> waist -> generous bowl -> neck -> flared lip)
  let kraterProfile = @[
    (0.125'f32 * s, 0.065'f32 * s),
    (0.118'f32 * s, 0.095'f32 * s),
    (0.065'f32 * s, 0.145'f32 * s),
    (0.056'f32 * s, 0.195'f32 * s),
    (0.088'f32 * s, 0.235'f32 * s),
    (0.175'f32 * s, 0.305'f32 * s),
    (0.215'f32 * s, 0.405'f32 * s),
    (0.205'f32 * s, 0.495'f32 * s),
    (0.162'f32 * s, 0.565'f32 * s),
    (0.156'f32 * s, 0.615'f32 * s),
    (0.218'f32 * s, 0.680'f32 * s),
    (0.226'f32 * s, 0.708'f32 * s),
    (0.198'f32 * s, 0.720'f32 * s),
    (0.168'f32 * s, 0.665'f32 * s),
    (0.138'f32 * s, 0.550'f32 * s),
  ]
  art.put(site, "urn_body", revolve(kraterProfile, 48), bodyFinish)

  # Ring of 8 curving 3D acanthus leaves hugging the lower krater calyx via `stampRing`!
  let calyxLeaf = acanthusLeafMesh(length = 0.23'f32 * s, width = 0.125'f32 * s,
                                   curlForward = 0.048'f32 * s, droopTip = 0.018'f32 * s,
                                   thickness = 0.014'f32 * s, lobes = 4, nu = 12, nv = 16)
  art.stampRing(site, "urn_calyx", radius = 0.125'f32 * s, count = 8, yOffset = 0.225'f32 * s,
                emit = proc(a: var Sculpture, slot: Mount, f: StampFrame) =
                  a.put(slot, "leaf", calyxLeaf, bodyFinish, pitch(radians(0.22'f32))))

  # Bead-and-reel gilded/bronze collar around the urn neck + decorative rim torus!
  art.addBeadAndReelRing(site.child("urn_neck_bead", moveBy(0'f32, 0.575'f32 * s, 0'f32)),
                         0.164'f32 * s, 0.011'f32 * s, 20, trimFinish)
  art.put(site, "urn_rim_ring", torus(0.222'f32 * s, 0.013'f32 * s, 40, 10), trimFinish,
          moveBy(0'f32, 0.702'f32 * s, 0'f32))

  # Paired sweeping Baroque S-scroll handles with curled volute ends!
  let hScroll = ionicVoluteMesh(outerRadius = 0.072'f32 * s, thickness = 0.028'f32 * s, turns = 1.95'f32, steps = 36)
  for sIdx, sgn in [-1'f32, 1'f32]:
    let handleArm = sweep(proc(t: float32): Point[Local] =
      let x = sgn * (0.185'f32 + 0.105'f32 * sin(t * float32(PI)) + 0.035'f32 * sin(t * float32(2.0 * PI))) * s
      let y = (0.36'f32 + 0.26'f32 * t + 0.032'f32 * sin(t * float32(PI))) * s
      localPoint(x, y, 0'f32),
      proc(t: float32): float32 = (0.014'f32 + 0.008'f32 * sin(t * float32(PI))) * s, 24, 10)
    art.put(site, "urn_handle_" & $sIdx, handleArm, trimFinish)
    art.put(site, "urn_handle_vol_" & $sIdx, hScroll, trimFinish,
            moveBy(sgn * 0.245'f32 * s, 0.59'f32 * s, 0'f32) * stretch(sgn, 1'f32, 1'f32))

proc addTuftedCushion*(art: var Sculpture, site: Mount,
                       width = 1.15'f32, depth = 0.52'f32, thickness = 0.14'f32,
                       tuftCols = 4, tuftRows = 2,
                       cushionFinish, buttonFinish: Finish) =
  ## Real 3D diamond-tufted Baroque upholstery cushion (puffed diamond pillows, recessed
  ## button dimples, radiating fabric fold creases, and fitted tuft buttons)!
  let hw = width * 0.5'f32
  let hd = depth * 0.5'f32
  let tC = max(2, tuftCols)
  let tR = max(1, tuftRows)
  var tuftPts: seq[array[2, float32]]
  for r in 0..<tR:
    let zf = if tR == 1: 0.0'f32 else: -0.52'f32 + float32(r) / float32(tR - 1) * 1.04'f32
    for c in 0..<tC:
      let xf = -0.74'f32 + float32(c) / float32(tC - 1) * 1.48'f32
      tuftPts.add [xf * hw, zf * hd]

  # Smoothly rounded, deeply diamond-tufted cushion top & sides!
  let cushionMesh = patch(64, 36, proc(u, v: float32): Point[Local] =
    let su = (u - 0.5'f32) * 2.0'f32  # -1..+1
    let sv = (v - 0.5'f32) * 2.0'f32  # -1..+1
    # Rounded pillow profile (superellipse droop at perimeter)
    let rx = abs(su); let rz = abs(sv)
    let edgeDrop = max(0'f32, 1.0'f32 - pow(rx, 4.0'f32)) * max(0'f32, 1.0'f32 - pow(rz, 4.0'f32))
    let dome = pow(edgeDrop, 0.36'f32)
    let px = su * hw
    let pz = sv * hd

    # Compute tuft dimple pull & diagonal diamond fold creases!
    var dimple = 0.0'f32
    var crease = 0.0'f32
    for tp in tuftPts:
      let dx = px - tp[0]
      let dz = pz - tp[1]
      let d2 = dx * dx + dz * dz
      dimple += exp(-d2 / (0.0042'f32))
      # Diagonal 45-degree radiating fold pleats from each tuft button!
      let dDiag1 = abs(dx - dz) * 0.7071'f32
      let dDiag2 = abs(dx + dz) * 0.7071'f32
      let reach = exp(-d2 / 0.022'f32)
      crease += (exp(-dDiag1 * dDiag1 / 0.00028'f32) + exp(-dDiag2 * dDiag2 / 0.00028'f32)) * reach * 0.24'f32

    let puff = 0.016'f32 * (1.0'f32 - clamp(dimple, 0'f32, 1'f32)) * edgeDrop
    let y = max(0.008'f32, thickness * dome + puff - thickness * 0.44'f32 * clamp(dimple, 0'f32, 1.0'f32) - thickness * 0.14'f32 * clamp(crease, 0'f32, 1.0'f32))
    localPoint(px, y, pz))
  art.put(site, "tufted_cushion", cushionMesh, cushionFinish)
  # Solid dark underside welt piping & base trim
  art.put(site, "cushion_base", blockMesh(vec3(width * 0.98'f32, 0.028'f32, depth * 0.98'f32), metres(0.010'f32), 2),
          cushionFinish, moveBy(0'f32, 0.014'f32, 0'f32))
  # Nestled tuft buttons inside every dimple!
  let btn = ball(0.016'f32, 12, 8)
  for i, tp in tuftPts:
    art.put(site, "tuft_btn_" & $i, btn, buttonFinish,
            moveBy(tp[0], thickness * 0.56'f32, tp[1]) * stretch(1.0'f32, 0.55'f32, 1.0'f32))

proc addCarvedGalleryBench*(art: var Sculpture, site: Mount,
                            width = 1.24'f32, depth = 0.56'f32, seatH = 0.44'f32,
                            woodFinish, upholsteryFinish, brassFinish: Finish) =
  ## Hand-carved Baroque burled-walnut museum gallery bench:
  ## 4 curved S-scroll cabriole legs, bolection seat apron with carved central scallop shell
  ## & corner rosettes, gilded brass mounts, and a 3D diamond-tufted velvet/leather cushion!
  let hw = width * 0.5'f32
  let hd = depth * 0.5'f32
  let apronY = seatH - 0.12'f32

  # Moulded carved wood seat frame rails
  let railPath = [
    vec3(-hw, apronY,  hd),
    vec3( hw, apronY,  hd),
    vec3( hw, apronY, -hd),
    vec3(-hw, apronY, -hd)
  ]
  art.put(site, "bench_apron_mould", sweepMouldingMesh(windowSillProfile(), railPath, closed = true), woodFinish)
  art.put(site, "bench_apron_core", blockMesh(vec3(width - 0.02'f32, 0.11'f32, depth - 0.02'f32), metres(0.008'f32), 2),
          woodFinish, moveBy(0'f32, apronY + 0.055'f32, 0'f32))

  # Carved central scallop shell & rosettes on the front apron!
  art.put(site, "apron_shell", scallopShellMesh(0.088'f32, 0.032'f32, 9, 28, 10), woodFinish,
          moveBy(0'f32, apronY + 0.02'f32, hd + 0.032'f32) * pitch(radians(float32(PI))))
  let cRos = carvedRosetteMesh(0.036'f32, 0.018'f32, 18)
  for sIdx, sgn in [-1'f32, 1'f32]:
    art.put(site, "apron_ros_" & $sIdx, cRos, brassFinish, moveBy(sgn * (hw - 0.07'f32), apronY + 0.055'f32, hd + 0.042'f32))

  # 4 Swept S-curve Baroque Cabriole legs with brass sabot feet!
  let legH = apronY + 0.02'f32
  let cabLeg = sweep(proc(t: float32): Point[Local] =
    # Classic French cabriole S-curve: proud upper knee curving into slender ankle & flared scroll foot!
    let sCurve = 0.038'f32 * sin(t * float32(PI) * 1.45'f32) - 0.018'f32 * (1.0'f32 - t)
    localPoint(sCurve, t * legH, sCurve),
    proc(t: float32): float32 =
      # Thick carved knee at top, slender ankle at 25%, scrolled foot pad at 0%
      0.018'f32 + 0.024'f32 * pow(t, 1.3'f32) + 0.010'f32 * exp(-t * 14.0'f32),
    24, 12)
  let sabot = ball(0.028'f32, 14, 10)
  for i, pt in [(-1'f32, 1'f32), (1'f32, 1'f32), (-1'f32, -1'f32), (1'f32, -1'f32)]:
    let lx = pt[0] * (hw - 0.08'f32)
    let lz = pt[1] * (hd - 0.08'f32)
    let rotY = arctan2(pt[0], pt[1]) - float32(PI) * 0.25'f32
    art.put(site, "cabriole_leg_" & $i, cabLeg, woodFinish, moveBy(lx, 0'f32, lz) * yaw(radians(rotY)))
    art.put(site, "sabot_foot_" & $i, sabot, brassFinish, moveBy(lx, 0.018'f32, lz) * stretch(1.1'f32, 0.72'f32, 1.1'f32))

  # Diamond-tufted velvet/leather cushion sitting atop the carved walnut frame!
  art.addTuftedCushion(site.child("cushion", moveBy(0'f32, seatH - 0.015'f32, 0'f32)),
                       width - 0.04'f32, depth - 0.04'f32, 0.145'f32, 4, 2,
                       upholsteryFinish, brassFinish)

