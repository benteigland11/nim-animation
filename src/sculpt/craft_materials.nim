## Orthogonal Museum Material Layer Engine (`sculpt/craft_materials`).
##
## Compiles declarative `craftMaterial` blocks out of orthogonal, stackable physical
## primitives into a single zero-allocation `sculpt/surface.material` shader with
## combined multi-layer `relief:` micro-geometry and `bakeSceneEntropy` patina coupling:
##
##   1. `substrate <kind>(...)` — base physical optics & pattern
##      (`limestone`, `veinedMarble`, `porphyry`, `castMetal`, `carvedWood`,
##       `terracotta`, `velvetPile`, `jacquardDamask`, `pebbledLeather`,
##       `cathedralGlass`, `emberCoal`)
##   2. `tooling <kind>(...)`   — stackable micro-geometry & surface relief
##      (`chiselPits`, `hammerPeen`, `kilnCraze`, `openWoodPores`, `crownRipple`,
##       `sandblast`)
##   3. `patina <kind>(...)`    — stackable geometry-driven aging & weathering layers
##      (`verdigris`, `cupriteTarnish`, `sulfurSoot`, `lichenMoss`, `glazeBreak`,
##       `boleWear`, `beeswaxCrevice`, `pullupCrease`, `sandDust`, `ironRust`)
##
## Also preserves full backward compatibility with the shorthand `archetype = ma...` form.
import std/[macros, math, sets]
import ./[api, surface]
export api, surface

type
  MaterialArchetype* = enum
    maVerdigrisBronze
    maRepousseCopper
    maMajolicaGlaze
    maVeinedMarble
    maPorphyry
    maCarvedWood
    maSilkVelvet
    maSilkDamask
    maTuftedLeather
    maStainedGlass

# ---------------------------------------------------------------------------
# Compile-Time Helpers
# ---------------------------------------------------------------------------
proc parseMatHead(head: NimNode): tuple[isPub: bool, name: NimNode] {.compileTime.} =
  if head.kind == nnkIdent: return (false, head)
  if head.kind == nnkCommand and head.len == 2 and head[0].kind == nnkIdent and head[0].strVal == "pub":
    return (true, head[1])
  if head.kind == nnkPostfix and head.len == 2 and head[0].strVal == "*":
    return (true, head[1])
  error("Expected `craftMaterial <name>:` or `craftMaterial pub <name>:`", head)

proc tryMatFloat(n: NimNode): tuple[ok: bool, val: float64] {.compileTime.} =
  case n.kind
  of nnkFloatLit..nnkFloat64Lit: (true, n.floatVal)
  of nnkIntLit..nnkUInt64Lit: (true, float64(n.intVal))
  of nnkPrefix:
    if n.len == 2 and n[0].kind == nnkIdent:
      let inner = tryMatFloat(n[1])
      if inner.ok:
        if n[0].strVal == "-": return (true, -inner.val)
        if n[0].strVal == "+": return (true, inner.val)
    (false, 0.0)
  else: (false, 0.0)

proc checkUnitBound(label: string, n: NimNode) {.compileTime.} =
  let c = tryMatFloat(n)
  if c.ok and (c.val < 0.0 or c.val > 1.0):
    error("Compile-time craftMaterial error: `" & label & "` = " & $c.val & " must be in [0.0 .. 1.0]", n)

proc checkPosBound(label: string, n: NimNode) {.compileTime.} =
  let c = tryMatFloat(n)
  if c.ok and c.val <= 0.0:
    error("Compile-time craftMaterial error: `" & label & "` must be positive (got " & $c.val & ")", n)

proc extractKwArgs(callNode: NimNode): seq[tuple[k: string, v: NimNode]] {.compileTime.} =
  for i in 1..<callNode.len:
    let a = callNode[i]
    if a.kind == nnkExprEqExpr and a[0].kind == nnkIdent:
      result.add (a[0].strVal, a[1])
    else:
      error("Expected named parameter `key = value` inside " & callNode[0].strVal & "(...)", a)

proc kwOr(args: seq[tuple[k: string, v: NimNode]], key: string, defaultNode: NimNode): NimNode {.compileTime.} =
  for kv in args:
    if kv.k == key: return kv.v
  defaultNode

proc validateAllowedKws(cmd: string, args: seq[tuple[k: string, v: NimNode]],
                        allowed: openArray[string], site: NimNode) {.compileTime.} =
  for kv in args:
    if kv.k notin allowed:
      error("Unknown parameter `" & kv.k & "` for `" & cmd & "`", site)

# ---------------------------------------------------------------------------
# Orthogonal Composable Material Compiler (`craftMaterial` Macro)
# ---------------------------------------------------------------------------
macro craftMaterial*(head: untyped, body: untyped): untyped =
  ## Compiles either:
  ## - Composable orthogonal stack: `substrate ...`, `tooling ...`, `patina ...`
  ## - Shorthand archetype syntax: `archetype = ma...`, `baseColor = ...`, etc.
  ## into a zero-allocation `surface.material` shader with stacked `relief:` normals.
  let (isPub, nameNode) = parseMatHead(head)
  if body.kind != nnkStmtList or body.len == 0:
    error("craftMaterial body cannot be empty", body)

  let matHeader = if isPub: newTree(nnkCommand, ident("pub"), nameNode) else: nameNode

  # Unhygienic identifiers injected by `surface.material`
  let iWorld = ident("world")
  let iVarying = ident("varying")
  let iNormal = ident("normal")
  let iFacing = ident("facing")
  let iAlbedo = ident("albedo")
  let iRough = ident("roughness")
  let iMetal = ident("metal")
  let iCoat = ident("coat")
  let iCoatRough = ident("coatRoughness")
  let iSheen = ident("sheen")
  let iGlow = ident("glow")

  # Detect whether this block uses orthogonal layers (`substrate`/`tooling`/`patina`)
  # or legacy `archetype = ma...` shorthand!
  var isLayered = false
  for st in body:
    if st.kind in {nnkCall, nnkCommand} and st[0].kind == nnkIdent and
       st[0].strVal in ["substrate", "tooling", "patina"]:
      isLayered = true
      break

  var scaleNode = newLit(1.0'f32)
  var seedNode = newLit(101'u32)
  var subCall: NimNode = nil
  var toolCalls: seq[NimNode]
  var patCalls: seq[NimNode]

  if isLayered:
    var seenOpts = initHashSet[string]()
    for st in body:
      if st.kind == nnkCommentStmt: continue
      if st.kind == nnkAsgn and st[0].kind == nnkIdent:
        let k = st[0].strVal
        if seenOpts.containsOrIncl(k): error("Duplicate craftMaterial option `" & k & "`", st)
        case k
        of "scale": checkPosBound("scale", st[1]); scaleNode = st[1]
        of "seed": seedNode = st[1]
        else: error("Unknown craftMaterial option `" & k & "`", st)
      elif st.kind in {nnkCall, nnkCommand} and st.len == 2 and st[0].kind == nnkIdent:
        let dir = st[0].strVal
        let inner = st[1]
        if inner.kind notin {nnkCall, nnkCommand} or inner[0].kind != nnkIdent:
          error("Expected `" & dir & " <kind>(...)`", st)
        case dir
        of "substrate":
          if subCall != nil: error("Duplicate `substrate` directive in craftMaterial", st)
          subCall = inner
        of "tooling": toolCalls.add inner
        of "patina": patCalls.add inner
        else: error("Unknown craftMaterial directive `" & dir & "`", st)
      else:
        error("Expected `substrate`, `tooling`, `patina`, `scale = ...`, or `seed = ...`", st)
    if subCall == nil:
      error("Layered craftMaterial `" & nameNode.strVal & "` must declare a `substrate`", body)
  else:
    # Lower shorthand `archetype = ma...` directly onto the exact same orthogonal primitives!
    var archName = ""
    var baseCol, secCol, wearCol: NimNode = nil
    var ageN = newLit(0.75'f32); var patN = newLit(0.72'f32); var polN = newLit(0.75'f32)
    var seen = initHashSet[string]()
    for st in body:
      if st.kind == nnkCommentStmt: continue
      if st.kind != nnkAsgn or st[0].kind != nnkIdent:
        error("Expected `field = value` inside craftMaterial", st)
      let k = st[0].strVal
      if seen.containsOrIncl(k): error("Duplicate craftMaterial field `" & k & "`", st)
      let v = st[1]
      case k
      of "archetype":
        if v.kind != nnkIdent: error("archetype must be a MaterialArchetype identifier", v)
        archName = v.strVal
      of "baseColor": baseCol = v
      of "patinaColor", "clayColor", "veinColor", "sheenColor", "motifColor", "sapColor", "phenocrystColor", "accentColor":
        secCol = v
      of "wearColor", "goldVein", "pullupColor": wearCol = v
      of "age": checkUnitBound("age", v); ageN = v
      of "patina", "glazeBreak", "craze", "pileDepth", "hammer": checkUnitBound(k, v); patN = v
      of "polish": checkUnitBound("polish", v); polN = v
      of "scale": checkPosBound("scale", v); scaleNode = v
      of "seed": seedNode = v
      else: error("Unknown craftMaterial field `" & k & "`", st)
    if archName.len == 0:
      error("craftMaterial `" & nameNode.strVal & "` must specify `archetype = ...` or `substrate ...`", body)
    let bC = if baseCol != nil: baseCol else: quote do: vec3(0.20'f32, 0.16'f32, 0.12'f32)
    let sC = if secCol != nil: secCol else: quote do: vec3(0.16'f32, 0.44'f32, 0.36'f32)
    let wC = if wearCol != nil: wearCol else: quote do: vec3(0.82'f32, 0.65'f32, 0.28'f32)
    case archName
    of "maVerdigrisBronze":
      subCall = quote do: castMetal(base = `bC`, highlight = `wC`, roughness = 0.34'f32, metal = 0.92'f32)
      toolCalls.add quote do: chiselPits(depth = 0.00055'f32, freq = 24.0'f32)
      patCalls.add quote do: verdigris(color = `sC`, strength = `patN`, age = `ageN`)
    of "maRepousseCopper":
      subCall = quote do: castMetal(base = `bC`, highlight = `wC`, roughness = 0.20'f32, metal = 0.95'f32, filmNm = 340.0'f32)
      toolCalls.add quote do: hammerPeen(scale = 34.0'f32, depth = 0.0011'f32, strength = `patN`)
      patCalls.add quote do: cupriteTarnish(strength = `ageN`)
      patCalls.add quote do: verdigris(color = `sC`, strength = 0.55'f32, age = `ageN`)
    of "maMajolicaGlaze":
      subCall = quote do: terracotta(clay = `sC`)
      toolCalls.add quote do: kilnCraze(scale = 58.0'f32, strength = `patN`)
      patCalls.add quote do: glazeBreak(glaze = `bC`, highlight = `wC`, breakEdge = `patN`)
    of "maVeinedMarble":
      subCall = quote do: veinedMarble(base = `bC`, vein = `sC`, goldVein = `wC`, polish = `polN`)
      patCalls.add quote do: sulfurSoot(strength = `ageN` * 0.65'f32)
    of "maPorphyry":
      subCall = quote do: porphyry(base = `bC`, crystal = `sC`, vein = `wC`, polish = `polN`)
      patCalls.add quote do: sulfurSoot(strength = `ageN` * 0.55'f32)
    of "maCarvedWood":
      subCall = quote do: carvedWood(base = `bC`, sap = `sC`, polish = `polN`)
      toolCalls.add quote do: openWoodPores(strength = 0.42'f32)
      patCalls.add quote do: beeswaxCrevice(strength = `ageN`, highlight = `wC`)
    of "maSilkVelvet":
      subCall = quote do: velvetPile(base = `bC`, sheenColor = `sC`, pileDepth = `patN`)
    of "maSilkDamask":
      subCall = quote do: jacquardDamask(ground = `bC`, motif = `sC`, highlight = `wC`)
    of "maTuftedLeather":
      subCall = quote do: pebbledLeather(base = `bC`, pullup = `wC`)
      patCalls.add quote do: pullupCrease(dark = `sC`, strength = 0.82'f32)
    of "maStainedGlass":
      subCall = quote do: cathedralGlass(colorA = `bC`, colorB = `sC`, colorC = `wC`, glowScale = `patN`)
      toolCalls.add quote do: crownRipple(scale = 12.0'f32, depth = 0.00075'f32)
    else:
      error("Unknown MaterialArchetype `" & archName & "`", body)

  # Assemble base:, field:, relief:, surface: AST by composing substrate + toolings + patinas!
  var isStationary = true
  var baseBlock = newStmtList()
  proc addBaseStmts(dst, blockNode: NimNode) {.compileTime.} =
    if blockNode.kind == nnkStmtList:
      for ch in blockNode: dst.add ch
    else:
      dst.add blockNode
  var fieldStmts = newStmtList()
  var surfStmts = newStmtList()
  var reliefTerms: seq[NimNode]
  var reliefEps = newLit(0.00048'f32)

  # Shared unhygienic identifiers (plain `ident`, NOT `genSym`!) so `surface.nim`'s
  # `copyNimTree(fieldStmts)` into `evalRelief` binds locals independently in each proc
  # without cross-proc closure capture.
  let wS = ident("cm_w")
  let ewS = ident("cm_edgeWear")
  let crS = ident("cm_crevice")
  let ctS = ident("cm_contact")
  let upS = ident("cm_upFace")
  let dnS = ident("cm_downFace")

  fieldStmts.add quote do:
    let `wS` = `iWorld` * float32(`scaleNode`)
  surfStmts.add quote do:
    let `ewS` = saturate(`iVarying`[0])
    let `crS` = saturate(`iVarying`[1])
    let `ctS` = saturate(`iVarying`[2])
    let `upS` = saturate(`iNormal`[1])
    let `dnS` = saturate(-`iNormal`[1])

  # --- Stage 1: Substrate Primitive ---
  let subKind = subCall[0].strVal
  let subArgs = extractKwArgs(subCall)
  case subKind
  of "castMetal":
    validateAllowedKws(subKind, subArgs, ["base", "highlight", "roughness", "metal", "filmNm", "filmIor"], subCall)
    let b = kwOr(subArgs, "base", quote do: vec3(0.08'f32, 0.055'f32, 0.032'f32))
    let hi = kwOr(subArgs, "highlight", quote do: vec3(0.80'f32, 0.60'f32, 0.24'f32))
    let rg = kwOr(subArgs, "roughness", newLit(0.30'f32))
    let mt = kwOr(subArgs, "metal", newLit(0.92'f32))
    let fnm = kwOr(subArgs, "filmNm", newLit(0.0'f32))
    let fior = kwOr(subArgs, "filmIor", newLit(1.65'f32))
    checkUnitBound("roughness", rg); checkUnitBound("metal", mt)
    let cmScratch = ident("cm_mScratch")
    addBaseStmts(baseBlock, quote do:
      `iAlbedo` = `b`; `iRough` = float32(`rg`); `iMetal` = float32(`mt`)
      `iCoat` = 0.06'f32; `iCoatRough` = 0.22'f32
      filmThicknessNm = float32(`fnm`); filmIor = float32(`fior`))
    fieldStmts.add quote do:
      let `cmScratch` = valueNoise3(vec3(`wS`[0] * 185.0'f32, `wS`[1] * 48.0'f32, `wS`[2] * 185.0'f32), seed = uint32(`seedNode`) + 17'u32)
    reliefTerms.add quote do:
      `cmScratch` * 0.00085'f32
    surfStmts.add quote do:
      let subVar = fbm3(`wS` * 11.5'f32, 3, seed = uint32(`seedNode`) + 11'u32) * 0.5'f32 + 0.5'f32
      let burnish = smoothstep(0.30'f32, 0.86'f32, `ewS` * (0.78'f32 + 0.26'f32 * subVar))
      `iAlbedo` = lerp(`b` * (0.64'f32 + 0.50'f32 * subVar), `hi`, burnish * 0.88'f32)
      `iRough` = clamp(float32(`rg`) + (subVar - 0.5'f32) * 0.22'f32 + `cmScratch` * 0.08'f32 - burnish * 0.16'f32, 0.10'f32, 0.90'f32)
      `iMetal` = float32(`mt`)

  of "veinedMarble":
    validateAllowedKws(subKind, subArgs, ["base", "vein", "goldVein", "polish", "sss"], subCall)
    let b = kwOr(subArgs, "base", quote do: vec3(0.010'f32, 0.036'f32, 0.024'f32))
    let vn = kwOr(subArgs, "vein", quote do: vec3(0.82'f32, 0.84'f32, 0.80'f32))
    let gv = kwOr(subArgs, "goldVein", quote do: vec3(0.38'f32, 0.42'f32, 0.24'f32))
    let pol = kwOr(subArgs, "polish", newLit(0.88'f32))
    let sssN = kwOr(subArgs, "sss", newLit(0.18'f32))
    checkUnitBound("polish", pol); checkUnitBound("sss", sssN)
    let vA = ident("cm_mVeinA"); let vB = ident("cm_mVeinB"); let mCr = ident("cm_mCryst"); let mBand = ident("cm_mBand")
    baseBlock.add quote do:
      albedo = `b`; roughness = 0.16'f32; metal = 0.0'f32
      coat = 0.46'f32; coatRoughness = 0.06'f32
      sss = float32(`sssN`); sssRadius = vec3(0.008'f32, 0.007'f32, 0.005'f32)
    fieldStmts.add quote do:
      # Directional geological shear flow (anisotropic domain-warped bands — ZERO Voronoi polygons!)
      let mFlow = fbm3(vec3(`wS`[0] * 1.4'f32, `wS`[1] * 1.6'f32, `wS`[2] * 1.4'f32), 3, seed = uint32(`seedNode`))
      let mCurl = fbm3(vec3(`wS`[0] * 4.2'f32 + mFlow * 1.8'f32, `wS`[1] * 3.8'f32, `wS`[2] * 4.2'f32 - mFlow * 1.6'f32), 3, seed = uint32(`seedNode`) + 19'u32)
      let shearX = (`wS`[0] * 0.78'f32 + `wS`[2] * 0.62'f32) * 1.9'f32 + mFlow * 2.1'f32 + mCurl * 0.55'f32
      let shearZ = (-`wS`[0] * 0.62'f32 + `wS`[2] * 0.78'f32) * 5.4'f32 - mFlow * 1.5'f32 + mCurl * 0.85'f32
      let `mBand` = fbm3(vec3(shearX * 0.85'f32, `wS`[1] * 2.2'f32 + mFlow, shearZ * 0.45'f32), 3, seed = uint32(`seedNode`) + 37'u32) * 0.5'f32 + 0.5'f32
      let rawVA = ridged3(vec3(shearX, `wS`[1] * 2.4'f32 + mCurl, shearZ * 0.52'f32), 4, seed = uint32(`seedNode`) + 53'u32)
      let `vA` = pow(saturate(rawVA), 7.5'f32)
      let rawVB = ridged3(vec3(shearX * 2.6'f32, `wS`[1] * 6.5'f32 - mFlow, shearZ * 1.4'f32), 3, seed = uint32(`seedNode`) + 107'u32)
      let `vB` = pow(saturate(rawVB), 9.0'f32)
      let `mCr` = valueNoise3(`wS` * 210.0'f32, seed = uint32(`seedNode`) + 163'u32)
    reliefTerms.add quote do:
      -(`vA` * 0.00095'f32 + `vB` * 0.00055'f32) + `mCr` * 0.00045'f32
    surfStmts.add quote do:
      let polF = float32(`pol`)
      let mMain = smoothstep(0.18'f32, 0.78'f32, `vA`)
      let mWisp = smoothstep(0.45'f32, 0.88'f32, `mBand`) * 0.34'f32
      let mFine = smoothstep(0.16'f32, 0.74'f32, `vB`) * 0.65'f32
      var mc = `b` * (0.62'f32 + 0.74'f32 * `mBand`)
      mc = lerp(mc, `vn`, clamp(mMain * 0.80'f32 + mFine * 0.52'f32 + mWisp * 0.25'f32, 0.0'f32, 0.90'f32))
      mc = lerp(mc, `gv`, smoothstep(0.38'f32, 0.86'f32, `vA`) * 0.42'f32)
      `iAlbedo` = lerp(mc, mc * 1.15'f32 + vec3(0.02'f32, 0.02'f32, 0.018'f32), `ewS` * 0.20'f32)
      `iRough` = clamp(lerp(0.34'f32, 0.10'f32, polF) + mMain * 0.22'f32 + (`mCr` * 0.5'f32 + 0.5'f32) * 0.07'f32, 0.08'f32, 0.76'f32)
      `iCoat` = clamp(polF * 0.48'f32 * (1.0'f32 - mMain * 0.45'f32), 0.02'f32, 0.56'f32)
      `iCoatRough` = clamp(lerp(0.16'f32, 0.045'f32, polF) + mMain * 0.12'f32, 0.035'f32, 0.42'f32)

  of "porphyry":
    validateAllowedKws(subKind, subArgs, ["base", "crystal", "vein", "polish"], subCall)
    let b = kwOr(subArgs, "base", quote do: vec3(0.095'f32, 0.018'f32, 0.028'f32))
    let cr = kwOr(subArgs, "crystal", quote do: vec3(0.68'f32, 0.52'f32, 0.50'f32))
    let vn = kwOr(subArgs, "vein", quote do: vec3(0.32'f32, 0.12'f32, 0.14'f32))
    let pol = kwOr(subArgs, "polish", newLit(0.88'f32))
    checkUnitBound("polish", pol)
    let spA = ident("cm_pSpeckA"); let spB = ident("cm_pSpeckB"); let pMic = ident("cm_pMicro")
    baseBlock.add quote do:
      albedo = `b`; roughness = 0.20'f32; metal = 0.0'f32; coat = 0.68'f32; coatRoughness = 0.07'f32
    fieldStmts.add quote do:
      let pCellA = voronoi2((`wS`[0] + `wS`[2] * 0.6'f32) * 145.0'f32, (`wS`[1] + `wS`[2] * 0.8'f32) * 145.0'f32, jitter = 0.94'f32, seed = uint32(`seedNode`))
      let pCellB = voronoi2((`wS`[0] * 0.7'f32 - `wS`[2]) * 240.0'f32, (`wS`[1] * 0.9'f32 + `wS`[0] * 0.4'f32) * 240.0'f32, jitter = 0.92'f32, seed = uint32(`seedNode`) + 37'u32)
      let `spA` = (1.0'f32 - smoothstep(0.10'f32, 0.24'f32, pCellA.dist)) * smoothstep(0.62'f32, 0.72'f32, sin(pCellA.cellId * 71.3'f32) * 0.5'f32 + 0.5'f32)
      let `spB` = (1.0'f32 - smoothstep(0.09'f32, 0.20'f32, pCellB.dist)) * smoothstep(0.56'f32, 0.66'f32, sin(pCellB.cellId * 53.7'f32) * 0.5'f32 + 0.5'f32)
      let `pMic` = fbm3(`wS` * 32.0'f32, 2, seed = uint32(`seedNode`) + 79'u32)
    reliefTerms.add quote do:
      (`spA` + `spB` * 0.6'f32) * 0.00025'f32 + `pMic` * 0.00020'f32
    surfStmts.add quote do:
      let polF = float32(`pol`)
      let pheno = clamp(`spA` * 0.92'f32 + `spB` * 0.55'f32, 0.0'f32, 1.0'f32)
      let pVein = smoothstep(0.84'f32, 0.97'f32, ridged3(`wS` * 6.5'f32, 2, seed = uint32(`seedNode`) + 131'u32))
      var pc = `b` * (0.85'f32 + 0.30'f32 * (`pMic` * 0.5'f32 + 0.5'f32))
      pc = lerp(pc, `cr`, pheno * 0.86'f32)
      pc = lerp(pc, `vn`, pVein * 0.45'f32)
      `iAlbedo` = lerp(pc, pc * 1.22'f32, `ewS` * 0.28'f32)
      `iRough` = clamp(lerp(0.36'f32, 0.14'f32, polF) + pheno * 0.10'f32, 0.11'f32, 0.76'f32)
      `iCoat` = clamp(polF * 0.74'f32, 0.05'f32, 0.80'f32)

  of "limestone":
    validateAllowedKws(subKind, subArgs, ["cool", "warm", "roughness"], subCall)
    let cl = kwOr(subArgs, "cool", quote do: vec3(0.40'f32, 0.385'f32, 0.355'f32))
    let wm = kwOr(subArgs, "warm", quote do: vec3(0.60'f32, 0.56'f32, 0.49'f32))
    let rg = kwOr(subArgs, "roughness", newLit(0.86'f32))
    checkUnitBound("roughness", rg)
    let lMac = ident("cm_lMacro"); let lMes = ident("cm_lMeso"); let lGrit = ident("cm_lGrit")
    baseBlock.add quote do:
      albedo = `wm`; roughness = float32(`rg`); metal = 0.0'f32
    fieldStmts.add quote do:
      let `lMac` = fbm3(`wS` * 1.6'f32, 3, seed = uint32(`seedNode`))
      let `lMes` = fbm3(`wS` * 8.5'f32, 3, seed = uint32(`seedNode`) + 23'u32)
      let `lGrit` = valueNoise3(`wS` * 165.0'f32, seed = uint32(`seedNode`) + 47'u32)
    reliefTerms.add quote do:
      `lMes` * 0.0042'f32 + `lGrit` * 0.0022'f32
    surfStmts.add quote do:
      `iAlbedo` = lerp(`cl`, `wm`, saturate(0.46'f32 + 0.42'f32 * `lMac` + 0.20'f32 * `lMes`)) * (0.90'f32 + 0.20'f32 * `lGrit`)
      `iRough` = clamp(float32(`rg`) + `lGrit` * 0.14'f32, 0.42'f32, 0.98'f32)

  of "carvedWood":
    validateAllowedKws(subKind, subArgs, ["base", "sap", "polish"], subCall)
    let b = kwOr(subArgs, "base", quote do: vec3(0.042'f32, 0.015'f32, 0.006'f32))
    let sp = kwOr(subArgs, "sap", quote do: vec3(0.135'f32, 0.052'f32, 0.018'f32))
    let pol = kwOr(subArgs, "polish", newLit(0.84'f32))
    checkUnitBound("polish", pol)
    let wRg = ident("cm_wRing"); let wFib = ident("cm_wFiber")
    baseBlock.add quote do:
      albedo = `b`; roughness = 0.26'f32; metal = 0.0'f32; coat = 0.48'f32; coatRoughness = 0.12'f32
    fieldStmts.add quote do:
      let wBurl = fbm3(`wS` * 5.6'f32, 3, seed = uint32(`seedNode`))
      let wKnot = fbm3(`wS` * 13.5'f32 + vec3(wBurl * 1.8'f32, wBurl * 1.2'f32, -wBurl), 3, seed = uint32(`seedNode`) + 29'u32)
      let `wRg` = pow(sin((`wS`[0] * 48.0'f32 + `wS`[2] * 48.0'f32 + `wS`[1] * 9.0'f32) + wBurl * 7.8'f32 + wKnot * 4.5'f32) * 0.5'f32 + 0.5'f32, 1.8'f32)
      let `wFib` = valueNoise3(vec3(`wS`[0] * 240.0'f32, `wS`[1] * 26.0'f32, `wS`[2] * 240.0'f32), seed = uint32(`seedNode`) + 67'u32)
    reliefTerms.add quote do:
      `wRg` * 0.0011'f32 + `wFib` * 0.0012'f32
    surfStmts.add quote do:
      let polF = float32(`pol`)
      `iAlbedo` = lerp(`b`, `sp`, `wRg` * 0.85'f32) * (0.86'f32 + 0.26'f32 * (`wFib` * 0.5'f32 + 0.5'f32))
      `iRough` = clamp(lerp(0.46'f32, 0.18'f32, polF) + (1.0'f32 - `wRg`) * 0.16'f32 + (0.5'f32 - `wFib` * 0.5'f32) * 0.14'f32, 0.14'f32, 0.86'f32)
      `iCoat` = clamp(polF * 0.52'f32 * (0.65'f32 + 0.35'f32 * `wRg`), 0.04'f32, 0.60'f32)
      `iCoatRough` = clamp(lerp(0.24'f32, 0.09'f32, polF) + (1.0'f32 - `wRg`) * 0.10'f32, 0.06'f32, 0.48'f32)

  of "terracotta":
    validateAllowedKws(subKind, subArgs, ["clay", "roughness"], subCall)
    let cl = kwOr(subArgs, "clay", quote do: vec3(0.36'f32, 0.155'f32, 0.085'f32))
    let rg = kwOr(subArgs, "roughness", newLit(0.84'f32))
    checkUnitBound("roughness", rg)
    let tGr = ident("cm_tGrog")
    baseBlock.add quote do:
      albedo = `cl`; roughness = float32(`rg`); metal = 0.0'f32
    fieldStmts.add quote do:
      let `tGr` = valueNoise3(`wS` * 110.0'f32, seed = uint32(`seedNode`) + 89'u32)
    reliefTerms.add quote do:
      `tGr` * 0.00022'f32
    surfStmts.add quote do:
      `iAlbedo` = `cl` * (0.85'f32 + 0.28'f32 * `tGr`)
      `iRough` = float32(`rg`)

  of "velvetPile":
    isStationary = false
    validateAllowedKws(subKind, subArgs, ["base", "sheenColor", "pileDepth"], subCall)
    let b = kwOr(subArgs, "base", quote do: vec3(0.085'f32, 0.005'f32, 0.009'f32))
    let sh = kwOr(subArgs, "sheenColor", quote do: vec3(0.42'f32, 0.036'f32, 0.042'f32))
    let pd = kwOr(subArgs, "pileDepth", newLit(0.88'f32))
    checkUnitBound("pileDepth", pd)
    let vNp = ident("cm_vNap"); let vPl = ident("cm_vPile")
    baseBlock.add quote do:
      albedo = `b`; roughness = 0.86'f32; metal = 0.0'f32; sheen = 0.94'f32; grazing = `sh`
    fieldStmts.add quote do:
      let `vNp` = fbm3(`wS` * 7.5'f32, 3, seed = uint32(`seedNode`)) * 0.5'f32 + 0.5'f32
      let `vPl` = valueNoise3(`wS` * 240.0'f32, seed = uint32(`seedNode`) + 41'u32)
    reliefTerms.add quote do:
      `vNp` * 0.00045'f32 + `vPl` * 0.00018'f32
    surfStmts.add quote do:
      let graze = pow(1.0'f32 - saturate(`iFacing`), 2.15'f32)
      let crush = 0.75'f32 + 0.50'f32 * `vNp`
      let deepCore = `b` * (0.48'f32 + 0.52'f32 * `vNp`)
      var vc = lerp(deepCore, `sh` * crush, saturate(graze * (0.72'f32 + 0.42'f32 * float32(`pd`))))
      let fold = saturate(`crS` * 0.85'f32 + `ctS` * 0.80'f32)
      `iAlbedo` = vc * (1.0'f32 - fold * 0.78'f32)
      `iRough` = clamp(0.88'f32 - graze * 0.24'f32 + fold * 0.08'f32, 0.56'f32, 0.96'f32)
      `iSheen` = clamp(0.95'f32 * (1.0'f32 - fold * 0.5'f32), 0.30'f32, 0.98'f32)

  of "jacquardDamask":
    isStationary = false
    validateAllowedKws(subKind, subArgs, ["ground", "motif", "highlight", "scale"], subCall)
    let gr = kwOr(subArgs, "ground", quote do: vec3(0.014'f32, 0.026'f32, 0.062'f32))
    let mf = kwOr(subArgs, "motif", quote do: vec3(0.44'f32, 0.31'f32, 0.105'f32))
    let hi = kwOr(subArgs, "highlight", quote do: vec3(0.76'f32, 0.58'f32, 0.22'f32))
    let sc = kwOr(subArgs, "scale", newLit(34.0'f32))
    let dMt = ident("cm_dMotif"); let dWv = ident("cm_dWeave")
    baseBlock.add quote do:
      albedo = `gr`; roughness = 0.58'f32; metal = 0.0'f32; sheen = 0.55'f32
    fieldStmts.add quote do:
      let dUx = (`wS`[0] + `wS`[2] * 0.85'f32) * float32(`sc`)
      let dUy = (`wS`[1] + `wS`[2] * 0.85'f32) * float32(`sc`)
      let dLat = abs(sin(dUx) + sin(dUy))
      let dTrel = 1.0'f32 - smoothstep(0.12'f32, 0.26'f32, abs(dLat - 1.0'f32))
      let dRos = smoothstep(0.52'f32, 0.76'f32, cos(dUx) * cos(dUy) + 0.35'f32 * cos(dUx * 3.0'f32) * cos(dUy * 3.0'f32))
      let `dMt` = clamp(max(dTrel * 0.85'f32, dRos), 0.0'f32, 1.0'f32)
      let `dWv` = sin((`wS`[0] + `wS`[2]) * 480.0'f32) * sin((`wS`[1] + `wS`[2]) * 480.0'f32)
    reliefTerms.add quote do:
      `dMt` * 0.00045'f32 + `dWv` * 0.00012'f32
    surfStmts.add quote do:
      let graze = pow(1.0'f32 - saturate(`iFacing`), 1.8'f32)
      let silkM = lerp(`mf`, `hi`, graze * 0.55'f32)
      var dc = lerp(`gr`, silkM, `dMt`)
      `iAlbedo` = dc * (0.94'f32 + 0.08'f32 * `dWv`) * (1.0'f32 - saturate(`crS` * 0.65'f32 + `ctS` * 0.65'f32) * 0.62'f32)
      `iRough` = clamp(lerp(0.80'f32, 0.24'f32, `dMt`), 0.20'f32, 0.86'f32)
      `iMetal` = `dMt` * 0.22'f32
      `iSheen` = lerp(0.35'f32, 0.85'f32, `dMt`)

  of "pebbledLeather":
    validateAllowedKws(subKind, subArgs, ["base", "pullup"], subCall)
    let b = kwOr(subArgs, "base", quote do: vec3(0.072'f32, 0.012'f32, 0.009'f32))
    let pu = kwOr(subArgs, "pullup", quote do: vec3(0.22'f32, 0.044'f32, 0.022'f32))
    let lPb = ident("cm_lPeb"); let lWr = ident("cm_lWrink")
    baseBlock.add quote do:
      albedo = `b`; roughness = 0.34'f32; metal = 0.0'f32; coat = 0.34'f32; coatRoughness = 0.17'f32
    fieldStmts.add quote do:
      let lGrain = voronoi2((`wS`[0] + `wS`[2] * 0.7'f32) * 210.0'f32, (`wS`[1] + `wS`[2] * 0.6'f32) * 210.0'f32, jitter = 0.85'f32, seed = uint32(`seedNode`))
      let `lPb` = smoothstep(0.08'f32, 0.38'f32, lGrain.edgeDist)
      let `lWr` = ridged3(`wS` * 24.0'f32, 2, seed = uint32(`seedNode`) + 61'u32)
    reliefTerms.add quote do:
      `lPb` * 0.00032'f32 - smoothstep(0.75'f32, 0.94'f32, `lWr`) * 0.00028'f32
    surfStmts.add quote do:
      let lRub = fbm3(`wS` * 6.5'f32, 2, seed = uint32(`seedNode`) + 109'u32) * 0.5'f32 + 0.5'f32
      `iAlbedo` = lerp(`b`, `pu`, saturate(`ewS` * 0.68'f32 + lRub * 0.22'f32)) * (0.84'f32 + 0.20'f32 * `lPb`)
      `iRough` = clamp(0.26'f32 + (1.0'f32 - `lPb`) * 0.18'f32 - `ewS` * 0.08'f32, 0.16'f32, 0.80'f32)
      `iCoat` = 0.38'f32

  of "cathedralGlass":
    isStationary = false
    validateAllowedKws(subKind, subArgs, ["colorA", "colorB", "colorC", "glowScale"], subCall)
    let cA = kwOr(subArgs, "colorA", quote do: vec3(0.46'f32, 0.36'f32, 0.21'f32))
    let cB = kwOr(subArgs, "colorB", quote do: vec3(0.24'f32, 0.30'f32, 0.27'f32))
    let cC = kwOr(subArgs, "colorC", quote do: vec3(0.26'f32, 0.29'f32, 0.36'f32))
    let gs = kwOr(subArgs, "glowScale", newLit(0.48'f32))
    let gIU = ident("cm_gIu"); let gIV = ident("cm_gIv"); let gLd = ident("cm_gLead"); let gEdge = ident("cm_gEdge")
    baseBlock.add quote do:
      albedo = `cA`; roughness = 0.08'f32; metal = 0.0'f32; coat = 0.94'f32; coatRoughness = 0.04'f32
      refract = 0.76'f32; ior = 1.54'f32; abbe = 42.0'f32
    fieldStmts.add quote do:
      let gU = (`wS`[0] + `wS`[1]) * 4.2'f32
      let gV = (`wS`[0] - `wS`[1]) * 4.2'f32
      let `gIU` = floor(gU); let `gIV` = floor(gV)
      let gFu = gU - `gIU`; let gFv = gV - `gIV`
      let edgeD = min(min(gFu, 1.0'f32 - gFu), min(gFv, 1.0'f32 - gFv))
      let `gLd` = 1.0'f32 - smoothstep(0.026'f32, 0.052'f32, edgeD)
      let `gEdge` = 1.0'f32 - smoothstep(0.05'f32, 0.24'f32, edgeD)
    reliefTerms.add quote do:
      `gLd` * 0.0042'f32
    reliefEps = newLit(0.0010'f32)
    surfStmts.add quote do:
      let cid = sin(`gIU` * 19.7'f32 + `gIV` * 43.1'f32) * 0.5'f32 + 0.5'f32
      let glassCloud = fbm3(`wS` * 11.0'f32, 3, seed = uint32(`seedNode`) + 71'u32) * 0.5'f32 + 0.5'f32
      let basePane = if cid < 0.45'f32: `cA` elif cid < 0.78'f32: `cB` else: `cC`
      # Edge-darkened flashed antique patina & dust pooling near every oxidized lead came!
      let pane = basePane * (0.76'f32 + 0.44'f32 * glassCloud) * (1.0'f32 - `gEdge` * 0.42'f32)
      `iAlbedo` = lerp(pane, vec3(0.032'f32, 0.034'f32, 0.036'f32), `gLd`)
      `iGlow` = pane * (1.0'f32 - `gLd`) * (0.28'f32 + 0.65'f32 * float32(`gs`)) * (0.72'f32 + 0.45'f32 * glassCloud)
      `iMetal` = `gLd` * 0.82'f32
      `iRough` = clamp(lerp(0.06'f32 + `gEdge` * 0.26'f32, 0.48'f32, `gLd`), 0.04'f32, 0.65'f32)
      `iCoat` = clamp((1.0'f32 - `gLd` * 0.88'f32) * (1.0'f32 - `gEdge` * 0.45'f32), 0.04'f32, 0.95'f32)

  of "emberCoal":
    isStationary = false
    validateAllowedKws(subKind, subArgs, ["charColor", "glowColor", "glowPower", "crackScale"], subCall)
    let chC = kwOr(subArgs, "charColor", quote do: vec3(0.028'f32, 0.024'f32, 0.022'f32))
    let glC = kwOr(subArgs, "glowColor", quote do: vec3(1.0'f32, 0.34'f32, 0.04'f32))
    let glP = kwOr(subArgs, "glowPower", newLit(11.5'f32))
    let csN = kwOr(subArgs, "crackScale", newLit(28.0'f32))
    let eCrk = ident("cm_eCrack"); let eAsh = ident("cm_eAsh"); let eCh = ident("cm_eChunk")
    baseBlock.add quote do:
      albedo = `chC`; roughness = 0.94'f32; metal = 0.0'f32
    fieldStmts.add quote do:
      let `eCrk` = ridged3(`wS` * float32(`csN`), 3, seed = uint32(`seedNode`))
      let `eCh` = fbm3(`wS` * float32(`csN`) * 0.55'f32, 3, seed = uint32(`seedNode`) + 37'u32) * 0.5'f32 + 0.5'f32
      let `eAsh` = smoothstep(0.62'f32, 0.90'f32, fbm3(`wS` * float32(`csN`) * 1.4'f32, 2, seed = uint32(`seedNode`) + 79'u32) * 0.5'f32 + 0.5'f32)
    reliefTerms.add quote do:
      (1.0'f32 - smoothstep(0.58'f32, 0.92'f32, `eCrk`)) * 0.0028'f32 + `eCh` * 0.0014'f32
    reliefEps = newLit(0.0009'f32)
    surfStmts.add quote do:
      let fissure = smoothstep(0.56'f32, 0.88'f32, `eCrk` * 0.82'f32 + `crS` * 0.32'f32)
      let hotCore = smoothstep(0.76'f32, 0.96'f32, `eCrk` * 0.88'f32 + `crS` * 0.25'f32)
      let ashCol = vec3(0.18'f32, 0.165'f32, 0.155'f32)
      let crust = lerp(`chC` * (0.65'f32 + 0.65'f32 * `eCh`), ashCol, `eAsh` * 0.55'f32 * (1.0'f32 - fissure))
      `iAlbedo` = lerp(crust, `glC` * 0.45'f32, fissure * 0.72'f32)
      let glowTint = lerp(`glC`, vec3(1.0'f32, 0.74'f32, 0.26'f32), hotCore * 0.68'f32)
      `iGlow` = glowTint * (pow(fissure, 1.55'f32) * float32(`glP`) * (0.45'f32 + 0.85'f32 * hotCore))
      `iRough` = clamp(0.95'f32 - fissure * 0.22'f32, 0.68'f32, 0.98'f32)
  else:
    error("Unknown substrate primitive `" & subKind & "`", subCall)

  # --- Stage 2: Stackable Tooling Primitives (Contribute to `relief:` + micro-masks) ---
  for idx, tc in toolCalls:
    let tk = tc[0].strVal
    let tArgs = extractKwArgs(tc)
    let salt = uint32(idx * 59 + 17)
    case tk
    of "chiselPits":
      validateAllowedKws(tk, tArgs, ["depth", "freq"], tc)
      let dp = kwOr(tArgs, "depth", newLit(0.0048'f32))
      let fr = kwOr(tArgs, "freq", newLit(38.0'f32))
      let pitSym = ident("cm_pitMask_" & $idx)
      fieldStmts.add quote do:
        let `pitSym` = smoothstep(0.60'f32, 0.89'f32, fbm3(`wS` * float32(`fr`), 3, seed = uint32(`seedNode`) + `salt`) * 0.5'f32 + 0.5'f32)
      reliefTerms.add quote do:
        -`pitSym` * float32(`dp`) * 2.2'f32
      surfStmts.add quote do:
        `iAlbedo` = `iAlbedo` * (1.0'f32 - `pitSym` * 0.42'f32)
        `iRough` = clamp(`iRough` + `pitSym` * 0.16'f32, 0.06'f32, 0.98'f32)

    of "hammerPeen":
      validateAllowedKws(tk, tArgs, ["scale", "depth", "strength"], tc)
      let sc = kwOr(tArgs, "scale", newLit(34.0'f32))
      let dp = kwOr(tArgs, "depth", newLit(0.0028'f32))
      let st = kwOr(tArgs, "strength", newLit(0.85'f32))
      let cellSym = ident("cm_peenCell_" & $idx)
      let dimpSym = ident("cm_peenDimple_" & $idx)
      fieldStmts.add quote do:
        let `cellSym` = voronoi2((`wS`[0] + `wS`[2] * 0.7'f32) * float32(`sc`), (`wS`[1] + `wS`[2] * 0.5'f32) * float32(`sc`),
                                 jitter = 0.82'f32, seed = uint32(`seedNode`) + `salt`)
        let `dimpSym` = (1.0'f32 - `cellSym`.dist * `cellSym`.dist) * float32(`st`)
      reliefTerms.add quote do:
        -`dimpSym` * float32(`dp`) * 2.4'f32

    of "kilnCraze":
      validateAllowedKws(tk, tArgs, ["scale", "strength"], tc)
      let sc = kwOr(tArgs, "scale", newLit(58.0'f32))
      let st = kwOr(tArgs, "strength", newLit(0.80'f32))
      let crSym = ident("cm_crazeCrack_" & $idx)
      fieldStmts.add quote do:
        let `crSym` = smoothstep(0.84'f32, 0.97'f32, ridged3(`wS` * float32(`sc`), 2, seed = uint32(`seedNode`) + `salt`)) * float32(`st`)
      reliefTerms.add quote do:
        -`crSym` * 0.0014'f32
      surfStmts.add quote do:
        `iAlbedo` = lerp(`iAlbedo`, vec3(0.035'f32, 0.030'f32, 0.025'f32), `crSym` * 0.58'f32)
        `iRough` = clamp(`iRough` + `crSym` * 0.24'f32, 0.06'f32, 0.95'f32)

    of "openWoodPores":
      validateAllowedKws(tk, tArgs, ["strength"], tc)
      let st = kwOr(tArgs, "strength", newLit(0.46'f32))
      let poSym = ident("cm_woodPore_" & $idx)
      fieldStmts.add quote do:
        let `poSym` = smoothstep(0.58'f32, 0.88'f32,
          valueNoise3(vec3(`wS`[0] * 175.0'f32, `wS`[1] * 28.0'f32, `wS`[2] * 175.0'f32), seed = uint32(`seedNode`) + `salt`) * 0.5'f32 + 0.5'f32)
      reliefTerms.add quote do:
        -`poSym` * 0.0018'f32
      surfStmts.add quote do:
        `iAlbedo` = `iAlbedo` * (1.0'f32 - `poSym` * float32(`st`))
        `iRough` = clamp(`iRough` + `poSym` * 0.28'f32, 0.10'f32, 0.92'f32)
        `iCoat` = clamp(`iCoat` * (1.0'f32 - `poSym` * 0.72'f32), 0.02'f32, 0.95'f32)

    of "crownRipple":
      validateAllowedKws(tk, tArgs, ["scale", "depth"], tc)
      let sc = kwOr(tArgs, "scale", newLit(14.0'f32))
      let dp = kwOr(tArgs, "depth", newLit(0.0045'f32))
      let ripSym = ident("cm_ripple_" & $idx)
      fieldStmts.add quote do:
        let `ripSym` = fbm3(`wS` * float32(`sc`), 3, seed = uint32(`seedNode`) + `salt`)
      reliefTerms.add quote do:
        `ripSym` * float32(`dp`) * 2.5'f32

    of "sandblast":
      validateAllowedKws(tk, tArgs, ["scale", "depth", "strength"], tc)
      let sc = kwOr(tArgs, "scale", newLit(85.0'f32))
      let dp = kwOr(tArgs, "depth", newLit(0.00055'f32))
      let st = kwOr(tArgs, "strength", newLit(0.65'f32))
      checkUnitBound("strength", st)
      let sbGr = ident("cm_sbGrit_" & $idx)
      let sbSc = ident("cm_sbScore_" & $idx)
      fieldStmts.add quote do:
        let `sbGr` = valueNoise3(`wS` * float32(`sc`), seed = uint32(`seedNode`) + `salt`)
        let `sbSc` = fbm3(vec3(`wS`[0] * float32(`sc`) * 0.18'f32, `wS`[1] * float32(`sc`) * 1.35'f32, `wS`[2] * float32(`sc`) * 0.24'f32),
                          2, seed = uint32(`seedNode`) + `salt` + 31'u32)
      reliefTerms.add quote do:
        (`sbGr` * 0.55'f32 + `sbSc` * 0.45'f32) * float32(`dp`) * float32(`st`)
      surfStmts.add quote do:
        let sbVar = (`sbGr` * 0.5'f32 + 0.5'f32) * float32(`st`)
        `iRough` = clamp(`iRough` + sbVar * 0.16'f32 - `ewS` * 0.08'f32, 0.12'f32, 0.94'f32)
    else:
      error("Unknown tooling primitive `" & tk & "`", tc)

  # --- Stage 3: Stackable Patina / Weathering Primitives ---
  for idx, pc in patCalls:
    let pk = pc[0].strVal
    let pArgs = extractKwArgs(pc)
    let salt = uint32(idx * 73 + 211)
    case pk
    of "verdigris":
      validateAllowedKws(pk, pArgs, ["color", "strength", "age"], pc)
      let colN = kwOr(pArgs, "color", quote do: vec3(0.085'f32, 0.31'f32, 0.24'f32))
      let stN = kwOr(pArgs, "strength", newLit(0.74'f32))
      let ageN = kwOr(pArgs, "age", newLit(0.84'f32))
      checkUnitBound("strength", stN); checkUnitBound("age", ageN)
      surfStmts.add quote do:
        let vDrip = smoothstep(0.42'f32, 0.86'f32,
          fbm3(vec3(`wS`[0] * 6.5'f32, `wS`[1] * 1.1'f32, `wS`[2] * 6.5'f32), 3, seed = uint32(`seedNode`) + `salt`) * 0.5'f32 + 0.5'f32)
        let vBlotch = fbm3(`wS` * 8.5'f32, 3, seed = uint32(`seedNode`) + `salt` + 19'u32) * 0.5'f32 + 0.5'f32
        let vMask = saturate((`crS` * 0.92'f32 + `ctS` * 0.62'f32 + `upS` * 0.22'f32 * vBlotch + vDrip * 0.26'f32) *
                             float32(`stN`) * (0.40'f32 + 0.55'f32 * float32(`ageN`)) - `ewS` * 0.72'f32)
        let vAmt = smoothstep(0.32'f32, 0.84'f32, vMask)
        `iAlbedo` = lerp(`iAlbedo`, `colN` * (0.76'f32 + 0.36'f32 * vBlotch), vAmt * 0.88'f32)
        `iMetal` = clamp(lerp(`iMetal`, 0.06'f32, vAmt), 0.04'f32, 0.96'f32)
        `iRough` = clamp(lerp(`iRough`, 0.88'f32, vAmt), 0.10'f32, 0.95'f32)
        `iCoat` = clamp(`iCoat` * (1.0'f32 - vAmt * 0.85'f32), 0.0'f32, 0.95'f32)

    of "cupriteTarnish":
      validateAllowedKws(pk, pArgs, ["color", "strength"], pc)
      let colN = kwOr(pArgs, "color", quote do: vec3(0.28'f32, 0.11'f32, 0.095'f32))
      let stN = kwOr(pArgs, "strength", newLit(0.68'f32))
      checkUnitBound("strength", stN)
      surfStmts.add quote do:
        let cTarn = saturate((`crS` * 0.82'f32 + `ctS` * 0.76'f32) * float32(`stN`))
        `iAlbedo` = lerp(`iAlbedo`, `colN`, cTarn * 0.68'f32)
        `iRough` = clamp(`iRough` + cTarn * 0.32'f32, 0.10'f32, 0.92'f32)

    of "sulfurSoot":
      validateAllowedKws(pk, pArgs, ["strength"], pc)
      let stN = kwOr(pArgs, "strength", newLit(0.75'f32))
      checkUnitBound("strength", stN)
      surfStmts.add quote do:
        let sDrip = smoothstep(0.46'f32, 0.86'f32,
          fbm3(vec3(`wS`[0] * 3.8'f32, `wS`[1] * 0.42'f32, `wS`[2] * 3.8'f32), 3, seed = uint32(`seedNode`) + `salt`) * 0.5'f32 + 0.5'f32)
        let sMask = saturate((`dnS` * 0.54'f32 + `crS` * 0.80'f32 + `ctS` * 0.72'f32 + sDrip * 0.28'f32) * float32(`stN`))
        let sAmt = clamp(pow(sMask, 1.15'f32) * 0.82'f32, 0.0'f32, 0.86'f32)
        `iAlbedo` = lerp(`iAlbedo`, vec3(0.06'f32, 0.056'f32, 0.052'f32), sAmt)
        `iRough` = clamp(`iRough` + sAmt * 0.34'f32, 0.10'f32, 0.98'f32)
        `iCoat` = clamp(`iCoat` * (1.0'f32 - sAmt * 0.78'f32), 0.0'f32, 0.95'f32)

    of "lichenMoss":
      validateAllowedKws(pk, pArgs, ["color", "strength"], pc)
      let colN = kwOr(pArgs, "color", quote do: vec3(0.14'f32, 0.21'f32, 0.095'f32))
      let stN = kwOr(pArgs, "strength", newLit(0.58'f32))
      checkUnitBound("strength", stN)
      surfStmts.add quote do:
        block:
          let mPatch = fbm3(`wS` * 7.5'f32 + vec3(1.7'f32, 0.0'f32, -2.3'f32), 3, seed = uint32(`seedNode`) + `salt`) * 0.5'f32 + 0.5'f32
          let mHost = saturate(`upS` * 0.85'f32 + `crS` * 0.90'f32 + `ctS` * 0.70'f32)
          let mAmt = smoothstep(0.38'f32, 0.74'f32, mPatch * 0.85'f32 + mHost * 0.55'f32) * mHost * float32(`stN`)
          `iAlbedo` = lerp(`iAlbedo`, `colN` * (0.72'f32 + 0.45'f32 * mPatch), mAmt)
          `iRough` = clamp(lerp(`iRough`, 0.95'f32, mAmt), 0.10'f32, 0.98'f32)
          `iCoat` = clamp(`iCoat` * (1.0'f32 - mAmt * 0.94'f32), 0.0'f32, 0.95'f32)
          `iMetal` = clamp(`iMetal` * (1.0'f32 - mAmt * 0.94'f32), 0.0'f32, 0.96'f32)

    of "glazeBreak":
      validateAllowedKws(pk, pArgs, ["glaze", "highlight", "breakEdge"], pc)
      let glN = kwOr(pArgs, "glaze", quote do: vec3(0.016'f32, 0.145'f32, 0.105'f32))
      let hiN = kwOr(pArgs, "highlight", quote do: vec3(0.045'f32, 0.24'f32, 0.17'f32))
      let brN = kwOr(pArgs, "breakEdge", newLit(0.80'f32))
      checkUnitBound("breakEdge", brN)
      surfStmts.add quote do:
        let gWave = fbm3(`wS` * 14.0'f32, 2, seed = uint32(`seedNode`) + `salt`)
        let rawSubMask = smoothstep(0.36'f32, 0.82'f32, `ewS` * (0.72'f32 + 0.45'f32 * float32(`brN`)) + gWave * 0.12'f32)
        let poolThick = saturate(`crS` * 0.85'f32 + `ctS` * 0.72'f32)
        let midGlaze = lerp(`glN`, `hiN`, 0.25'f32 + 0.35'f32 * (gWave * 0.5'f32 + 0.5'f32))
        let glazeCol = lerp(midGlaze, `glN` * 0.28'f32, poolThick * 0.82'f32)
        let glazeCov = 1.0'f32 - rawSubMask * 0.90'f32
        `iAlbedo` = lerp(`iAlbedo`, glazeCol, glazeCov)
        `iRough` = clamp(lerp(`iRough`, 0.11'f32, glazeCov), 0.07'f32, 0.94'f32)
        `iCoat` = clamp(lerp(`iCoat`, 0.95'f32, glazeCov), 0.04'f32, 0.96'f32)
        `iCoatRough` = clamp(lerp(0.34'f32, 0.045'f32, glazeCov), 0.03'f32, 0.45'f32)
        `iMetal` = clamp(`iMetal` * (1.0'f32 - glazeCov * 0.95'f32), 0.0'f32, 0.96'f32)

    of "boleWear":
      validateAllowedKws(pk, pArgs, ["bole", "strength"], pc)
      let boN = kwOr(pArgs, "bole", quote do: vec3(0.32'f32, 0.11'f32, 0.06'f32))
      let stN = kwOr(pArgs, "strength", newLit(0.45'f32))
      checkUnitBound("strength", stN)
      surfStmts.add quote do:
        let bRub = fbm3(`wS` * 18.0'f32, 2, seed = uint32(`seedNode`) + `salt`) * 0.5'f32 + 0.5'f32
        let bMask = smoothstep(0.62'f32, 0.94'f32, `ewS` * (0.75'f32 + 0.35'f32 * bRub)) * float32(`stN`)
        `iAlbedo` = lerp(`iAlbedo`, `boN`, bMask)
        `iMetal` = clamp(`iMetal` * (1.0'f32 - bMask * 0.85'f32), 0.0'f32, 0.96'f32)
        `iRough` = clamp(lerp(`iRough`, 0.72'f32, bMask), 0.10'f32, 0.92'f32)

    of "beeswaxCrevice":
      validateAllowedKws(pk, pArgs, ["strength", "highlight"], pc)
      let stN = kwOr(pArgs, "strength", newLit(0.74'f32))
      let hiN = kwOr(pArgs, "highlight", quote do: vec3(0.24'f32, 0.11'f32, 0.042'f32))
      checkUnitBound("strength", stN)
      surfStmts.add quote do:
        `iAlbedo` = lerp(`iAlbedo`, `hiN`, `ewS` * 0.44'f32)
        let wax = saturate(`crS` * 0.82'f32 + `ctS` * 0.76'f32) * float32(`stN`)
        `iAlbedo` = `iAlbedo` * (1.0'f32 - wax * 0.74'f32)
        `iRough` = clamp(`iRough` + wax * 0.36'f32 - `ewS` * 0.07'f32, 0.14'f32, 0.84'f32)
        `iCoat` = clamp(`iCoat` * (1.0'f32 - wax * 0.75'f32), 0.04'f32, 0.80'f32)

    of "pullupCrease":
      validateAllowedKws(pk, pArgs, ["dark", "strength"], pc)
      let dkN = kwOr(pArgs, "dark", quote do: vec3(0.018'f32, 0.005'f32, 0.004'f32))
      let stN = kwOr(pArgs, "strength", newLit(0.82'f32))
      checkUnitBound("strength", stN)
      surfStmts.add quote do:
        let fold = saturate(`crS` * 0.85'f32 + `ctS` * 0.80'f32) * float32(`stN`)
        `iAlbedo` = lerp(`iAlbedo`, `dkN`, fold)
        `iRough` = clamp(`iRough` + fold * 0.42'f32, 0.14'f32, 0.86'f32)
        `iCoat` = clamp(`iCoat` * (1.0'f32 - fold * 0.78'f32), 0.04'f32, 0.48'f32)

    of "sandDust":
      validateAllowedKws(pk, pArgs, ["color", "strength"], pc)
      let colN = kwOr(pArgs, "color", quote do: vec3(0.64'f32, 0.42'f32, 0.22'f32))
      let stN = kwOr(pArgs, "strength", newLit(0.72'f32))
      checkUnitBound("strength", stN)
      surfStmts.add quote do:
        block:
          let dCloud = fbm3(`wS` * 16.0'f32, 3, seed = uint32(`seedNode`) + `salt`) * 0.5'f32 + 0.5'f32
          let dTrap = saturate(`crS` * 0.92'f32 + `ctS` * 0.86'f32 + `upS` * 0.36'f32 * dCloud - `ewS` * 0.65'f32)
          let dAmt = smoothstep(0.24'f32, 0.82'f32, dTrap) * float32(`stN`)
          `iAlbedo` = lerp(`iAlbedo`, `colN` * (0.82'f32 + 0.30'f32 * dCloud), dAmt * 0.86'f32)
          `iMetal` = clamp(`iMetal` * (1.0'f32 - dAmt * 0.92'f32), 0.0'f32, 0.96'f32)
          `iRough` = clamp(lerp(`iRough`, 0.92'f32, dAmt), 0.10'f32, 0.96'f32)
          `iCoat` = clamp(`iCoat` * (1.0'f32 - dAmt * 0.88'f32), 0.0'f32, 0.95'f32)

    of "ironRust":
      validateAllowedKws(pk, pArgs, ["color", "strength"], pc)
      let colN = kwOr(pArgs, "color", quote do: vec3(0.24'f32, 0.082'f32, 0.032'f32))
      let stN = kwOr(pArgs, "strength", newLit(0.62'f32))
      checkUnitBound("strength", stN)
      surfStmts.add quote do:
        block:
          let rPatch = fbm3(`wS` * 14.0'f32, 3, seed = uint32(`seedNode`) + `salt`) * 0.5'f32 + 0.5'f32
          let rFlake = fbm3(`wS` * 36.0'f32, 2, seed = uint32(`seedNode`) + `salt` + 41'u32) * 0.5'f32 + 0.5'f32
          let rMask = saturate((`crS` * 0.80'f32 + `ctS` * 0.72'f32 + rPatch * 0.55'f32 - `ewS` * 0.42'f32) * float32(`stN`))
          let rAmt = smoothstep(0.30'f32, 0.78'f32, rMask)
          let rustTint = lerp(`colN`, vec3(0.36'f32, 0.135'f32, 0.042'f32), rFlake * 0.65'f32)
          `iAlbedo` = lerp(`iAlbedo`, rustTint, rAmt * 0.88'f32)
          `iMetal` = clamp(lerp(`iMetal`, 0.08'f32, rAmt), 0.04'f32, 0.96'f32)
          `iRough` = clamp(lerp(`iRough`, 0.93'f32, rAmt), 0.12'f32, 0.97'f32)
          `iCoat` = clamp(`iCoat` * (1.0'f32 - rAmt * 0.90'f32), 0.0'f32, 0.95'f32)
    else:
      error("Unknown patina primitive `" & pk & "`", pc)

  # Combine all additive relief height terms cleanly
  var matBody = newStmtList()
  if isStationary:
    matBody.add ident("stationary")
  var flatBase = newStmtList()
  for ch in baseBlock:
    if ch.kind == nnkStmtList:
      for s in ch:
        if s.kind == nnkAsgn:
          flatBase.add newTree(nnkAsgn, ident(s[0].strVal), s[1])
        else:
          flatBase.add s
    elif ch.kind == nnkAsgn:
      flatBase.add newTree(nnkAsgn, ident(ch[0].strVal), ch[1])
    else:
      flatBase.add ch
  var flatField = newStmtList()
  for ch in fieldStmts:
    if ch.kind == nnkStmtList:
      for s in ch: flatField.add s
    else:
      flatField.add ch
  var flatSurf = newStmtList()
  for ch in surfStmts:
    if ch.kind == nnkStmtList:
      for s in ch: flatSurf.add s
    else:
      flatSurf.add ch
  matBody.add newTree(nnkCall, ident("base"), flatBase)
  matBody.add newTree(nnkCall, ident("field"), flatField)
  if reliefTerms.len > 0:
    var sumExpr = reliefTerms[0]
    for i in 1..<reliefTerms.len:
      sumExpr = infix(sumExpr, "+", reliefTerms[i])
    matBody.add quote do:
      relief(eps = `reliefEps`):
        `sumExpr`
  matBody.add newTree(nnkCall, ident("surface"), flatSurf)

  result = newTree(nnkCall, ident("material"), matHeader, matBody)

# ---------------------------------------------------------------------------
# Built-In Museum Presets (Composed Cleanly From Orthogonal Primitives!)
# ---------------------------------------------------------------------------
craftMaterial pub rodinVerdigrisBronze:
  substrate castMetal(base = vec3(0.068, 0.046, 0.028), highlight = vec3(0.76, 0.56, 0.22), roughness = 0.34, metal = 0.92)
  tooling chiselPits(depth = 0.00055, freq = 24.0)
  patina verdigris(color = vec3(0.085, 0.31, 0.24), strength = 0.74, age = 0.84)
  seed = 101'u32

craftMaterial pub hammeredRepousseCopper:
  substrate castMetal(base = vec3(0.62, 0.24, 0.12), highlight = vec3(0.88, 0.48, 0.26), roughness = 0.20, metal = 0.95, filmNm = 340.0)
  tooling hammerPeen(scale = 34.0, depth = 0.0011, strength = 0.85)
  patina cupriteTarnish(strength = 0.72)
  patina verdigris(color = vec3(0.09, 0.32, 0.25), strength = 0.52, age = 0.72)
  seed = 202'u32

craftMaterial pub emeraldMajolicaGlaze:
  substrate terracotta(clay = vec3(0.36, 0.155, 0.085))
  tooling kilnCraze(scale = 58.0, strength = 0.80)
  patina glazeBreak(glaze = vec3(0.016, 0.145, 0.105), highlight = vec3(0.045, 0.24, 0.17), breakEdge = 0.80)
  seed = 303'u32

craftMaterial pub cobaltDelftMajolica:
  substrate terracotta(clay = vec3(0.38, 0.19, 0.11))
  tooling kilnCraze(scale = 58.0, strength = 0.76)
  patina glazeBreak(glaze = vec3(0.022, 0.068, 0.24), highlight = vec3(0.08, 0.18, 0.42), breakEdge = 0.76)
  seed = 347'u32

craftMaterial pub verdeAlpiMarble:
  substrate veinedMarble(base = vec3(0.007, 0.028, 0.017), vein = vec3(0.80, 0.84, 0.78), goldVein = vec3(0.26, 0.34, 0.19), polish = 0.90)
  patina sulfurSoot(strength = 0.38)
  seed = 404'u32

craftMaterial pub neroMarquinaMarble:
  substrate veinedMarble(base = vec3(0.022, 0.024, 0.028), vein = vec3(0.82, 0.80, 0.74), goldVein = vec3(0.58, 0.44, 0.20), polish = 0.92)
  patina sulfurSoot(strength = 0.35)
  seed = 457'u32

craftMaterial pub imperialRedPorphyry:
  substrate porphyry(base = vec3(0.095, 0.018, 0.028), crystal = vec3(0.68, 0.52, 0.50), vein = vec3(0.32, 0.12, 0.14), polish = 0.88)
  patina sulfurSoot(strength = 0.42)
  seed = 505'u32

craftMaterial pub burledFrenchWalnut:
  substrate carvedWood(base = vec3(0.048, 0.017, 0.007), sap = vec3(0.135, 0.054, 0.020), polish = 0.86)
  tooling openWoodPores(strength = 0.42)
  patina beeswaxCrevice(strength = 0.74, highlight = vec3(0.24, 0.11, 0.042))
  seed = 606'u32

craftMaterial pub crimsonSilkVelvet:
  substrate velvetPile(base = vec3(0.085, 0.005, 0.009), sheenColor = vec3(0.42, 0.036, 0.042), pileDepth = 0.88)
  seed = 707'u32

craftMaterial pub royalGoldDamask:
  substrate jacquardDamask(ground = vec3(0.014, 0.026, 0.062), motif = vec3(0.44, 0.31, 0.105), highlight = vec3(0.76, 0.58, 0.22))
  seed = 808'u32

craftMaterial pub tuftedOxbloodLeather:
  substrate pebbledLeather(base = vec3(0.072, 0.012, 0.009), pullup = vec3(0.22, 0.044, 0.022))
  patina pullupCrease(dark = vec3(0.018, 0.005, 0.004), strength = 0.82)
  seed = 909'u32

craftMaterial pub cathedralJewelGlass:
  substrate cathedralGlass(colorA = vec3(0.46, 0.36, 0.21), colorB = vec3(0.24, 0.31, 0.28), colorC = vec3(0.25, 0.30, 0.38), glowScale = 0.45)
  tooling crownRipple(scale = 14.0, depth = 0.0042)
  seed = 1001'u32

# --- Novel Cross-Pollinated Materials (Impossible Before Orthogonal Composition!) ---
craftMaterial pub cloisonneEnamelBronze:
  ## Hammered cast bronze inlaid with crazed cobalt kiln enamel & aged verdigris!
  substrate castMetal(base = vec3(0.14, 0.095, 0.045), highlight = vec3(0.86, 0.68, 0.28), roughness = 0.24, metal = 0.94)
  tooling hammerPeen(scale = 42.0, depth = 0.0009, strength = 0.72)
  tooling kilnCraze(scale = 64.0, strength = 0.70)
  patina glazeBreak(glaze = vec3(0.018, 0.072, 0.26), highlight = vec3(0.075, 0.22, 0.48), breakEdge = 0.74)
  patina verdigris(color = vec3(0.08, 0.30, 0.23), strength = 0.42, age = 0.75)
  seed = 1201'u32

craftMaterial pub mossyGardenMarble:
  ## Weathered Roman veined marble with chiseled pits, rainwater soot & damp velvety garden moss!
  substrate veinedMarble(base = vec3(0.66, 0.63, 0.57), vein = vec3(0.24, 0.22, 0.20), goldVein = vec3(0.46, 0.37, 0.22), polish = 0.64)
  tooling chiselPits(depth = 0.0018, freq = 30.0)
  patina sulfurSoot(strength = 0.58)
  patina lichenMoss(color = vec3(0.085, 0.22, 0.065), strength = 0.90)
  seed = 1249'u32

craftMaterial pub gildedAntiqueBoleGold:
  ## Aged museum pale-champagne water-gilded gold leaf over red Armenian bole & dark patina!
  substrate castMetal(base = vec3(0.50, 0.37, 0.15), highlight = vec3(0.76, 0.62, 0.31), roughness = 0.32, metal = 0.90)
  patina boleWear(bole = vec3(0.28, 0.095, 0.050), strength = 0.52)
  patina sulfurSoot(strength = 0.70)
  seed = 1307'u32

craftMaterial pub crackedBrazierEmbers:
  ## Charred black coal chunks split by blazing orange-red incandescent fissures!
  substrate emberCoal(charColor = vec3(0.025, 0.022, 0.020), glowColor = vec3(1.0, 0.30, 0.03), glowPower = 13.5, crackScale = 26.0)
  seed = 1361'u32

craftMaterial pub weatheredForgedIron:
  ## Hand-hammered blackened wrought iron with hydrated orange-brown rust & forge soot in crevices!
  substrate castMetal(base = vec3(0.068, 0.064, 0.060), highlight = vec3(0.28, 0.26, 0.24), roughness = 0.42, metal = 0.90)
  tooling hammerPeen(scale = 44.0, depth = 0.00085, strength = 0.78)
  patina ironRust(color = vec3(0.26, 0.088, 0.032), strength = 0.58)
  patina sulfurSoot(strength = 0.65)
  seed = 1399'u32

craftMaterial pub sandblastedDesertSteel:
  ## Wind-scoured gunmetal desert hardware with golden silica sand packed into crevices & bolt collars!
  substrate castMetal(base = vec3(0.22, 0.195, 0.170), highlight = vec3(0.68, 0.63, 0.56), roughness = 0.32, metal = 0.90)
  tooling sandblast(scale = 92.0, depth = 0.00055, strength = 0.72)
  patina sandDust(color = vec3(0.66, 0.43, 0.22), strength = 0.78)
  patina sulfurSoot(strength = 0.40)
  seed = 1423'u32
