## Orthogonal Museum Material Layer Engine (`sculpt/craft_materials`).
##
## Compiles declarative `craftMaterial` blocks out of orthogonal, stackable physical
## primitives into a single CPU + GPU `dualSurface` (`paired:`) shader with automatic
## 3-tap micro-normal `relief` perturbation and `bakeSceneEntropy` patina coupling:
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

proc symNameEq(n: NimNode, target: string): bool {.compileTime.} =
  case n.kind
  of nnkIdent, nnkSym: n.strVal == target
  of nnkOpenSymChoice, nnkClosedSymChoice: n.len > 0 and n[0].strVal == target
  else: false

proc asScalar(n: NimNode): NimNode {.compileTime.} =
  case n.kind
  of nnkFloatLit..nnkFloat64Lit:
    result = newLit(float32(n.floatVal))
  of nnkIntLit..nnkUInt64Lit:
    result = newLit(float32(n.intVal))
  of nnkCall:
    if n.len == 2 and symNameEq(n[0], "float32"):
      return asScalar(n[1])
    result = copyNimNode(n)
    for ch in n: result.add asScalar(ch)
  of nnkPar, nnkPrefix, nnkInfix:
    result = copyNimNode(n)
    for i, ch in n:
      result.add(if i == 0 and n.kind in {nnkPrefix, nnkInfix}: ch else: asScalar(ch))
  else:
    result = n

proc splitVec3(n: NimNode): array[3, NimNode] {.compileTime.} =
  if n.kind == nnkCall and n.len == 4 and symNameEq(n[0], "vec3"):
    return [asScalar(n[1]), asScalar(n[2]), asScalar(n[3])]
  if n.kind == nnkBracket and n.len == 3:
    return [asScalar(n[0]), asScalar(n[1]), asScalar(n[2])]
  error("Expected `vec3(r, g, b)` or `[r, g, b]` color literal in craftMaterial", n)

proc seedVal(n: NimNode): uint32 {.compileTime.} =
  let c = tryMatFloat(n)
  if c.ok: uint32(int64(c.val) and 0x7fffffff'i64)
  else: 101'u32

proc seedShift(seed, salt: uint32): array[3, NimNode] {.compileTime.} =
  var h = (seed xor (salt * 0x9e3779b9'u32)) * 0x85ebca6b'u32
  h = h xor (h shr 13)
  let ox = float32(int(h mod 197'u32) - 98) * 0.63'f32
  let oy = float32(int((h div 197'u32) mod 193'u32) - 96) * 0.67'f32
  let oz = float32(int((h div 38021'u32) mod 191'u32) - 95) * 0.71'f32
  [newLit(ox), newLit(oy), newLit(oz)]

proc addFlatStmts(dst, src: NimNode) {.compileTime.} =
  if src.kind == nnkStmtList:
    for ch in src: addFlatStmts(dst, ch)
  elif src.kind == nnkBlockStmt and src.len == 2:
    addFlatStmts(dst, src[1])
  else:
    dst.add src

proc dualCall3(fnName: string, x, y, z: NimNode): NimNode {.compileTime.} =
  newCall(ident(fnName), x, y, z)

proc addLet(dst: NimNode, name: string, val: NimNode) {.compileTime.} =
  dst.add newLetStmt(ident(name), val)

proc addAsgn(dst: NimNode, channel: string, val: NimNode) {.compileTime.} =
  dst.add newAssignment(ident(channel), val)

proc addSetRgb(dst: NimNode, r, g, b: NimNode) {.compileTime.} =
  dst.addAsgn("red", r)
  dst.addAsgn("green", g)
  dst.addAsgn("blue", b)

proc addMixRgb(dst: NimNode, r, g, b, t: NimNode) {.compileTime.} =
  dst.addAsgn("red", newCall(ident("mix"), ident("red"), r, t))
  dst.addAsgn("green", newCall(ident("mix"), ident("green"), g, t))
  dst.addAsgn("blue", newCall(ident("mix"), ident("blue"), b, t))

proc addScaleRgb(dst: NimNode, f: NimNode) {.compileTime.} =
  dst.addAsgn("red", infix(ident("red"), "*", f))
  dst.addAsgn("green", infix(ident("green"), "*", f))
  dst.addAsgn("blue", infix(ident("blue"), "*", f))

proc addSetEmit(dst: NimNode, r, g, b: NimNode) {.compileTime.} =
  dst.addAsgn("emitRed", r)
  dst.addAsgn("emitGreen", g)
  dst.addAsgn("emitBlue", b)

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

  # Unhygienic identifiers used in `surface.material`'s `base:` block
  let iAlbedo = ident("albedo")
  let iRough = ident("roughness")
  let iMetal = ident("metal")
  let iCoat = ident("coat")
  let iCoatRough = ident("coatRoughness")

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

  # Assemble `base:` and dual CPU+GPU `paired:` AST by composing substrate + toolings + patinas!
  var isStationary = true
  var baseBlock = newStmtList()
  var fieldStmts = newStmtList()
  var surfStmts = newStmtList()
  var reliefTerms: seq[NimNode]

  let baseSeed = seedVal(seedNode)
  let scaleSc = asScalar(scaleNode)

  let wx = ident("cm_wx")
  let wy = ident("cm_wy")
  let wz = ident("cm_wz")
  let ewS = ident("cm_edgeWear")
  let crS = ident("cm_crevice")
  let ctS = ident("cm_contact")
  let upS = ident("cm_upFace")
  let dnS = ident("cm_downFace")

  fieldStmts.addLet("cm_wx", infix(ident("worldX"), "*", scaleSc))
  fieldStmts.addLet("cm_wy", infix(ident("worldY"), "*", scaleSc))
  fieldStmts.addLet("cm_wz", infix(ident("worldZ"), "*", scaleSc))

  surfStmts.addLet("cm_edgeWear", newCall(ident("saturate"), ident("varyingX")))
  surfStmts.addLet("cm_crevice", newCall(ident("saturate"), ident("varyingY")))
  surfStmts.addLet("cm_contact", newCall(ident("saturate"), ident("varyingZ")))
  surfStmts.addLet("cm_upFace", newCall(ident("saturate"), ident("normalY")))
  surfStmts.addLet("cm_downFace", newCall(ident("saturate"), prefix(ident("normalY"), "-")))

  template shifted(fnName: string, sx, sy, sz: float32, salt: uint32): NimNode =
    block:
      let sh = seedShift(baseSeed, salt)
      dualCall3(fnName,
        infix(infix(wx, "*", newLit(sx)), "+", sh[0]),
        infix(infix(wy, "*", newLit(sy)), "+", sh[1]),
        infix(infix(wz, "*", newLit(sz)), "+", sh[2]))

  template shiftedDyn(fnName: string, sx, sy, sz: NimNode, salt: uint32): NimNode =
    block:
      let sh = seedShift(baseSeed, salt)
      dualCall3(fnName,
        infix(infix(wx, "*", sx), "+", sh[0]),
        infix(infix(wy, "*", sy), "+", sh[1]),
        infix(infix(wz, "*", sz), "+", sh[2]))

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
    let bRgb = splitVec3(b); let hiRgb = splitVec3(hi)
    let rgSc = asScalar(rg); let mtSc = asScalar(mt)
    addFlatStmts(baseBlock, quote do:
      `iAlbedo` = `b`; `iRough` = float32(`rg`); `iMetal` = float32(`mt`)
      `iCoat` = 0.06'f32; `iCoatRough` = 0.22'f32
      filmThicknessNm = float32(`fnm`); filmIor = float32(`fior`))
    let cmScratch = ident("cm_mScratch")
    fieldStmts.addLet("cm_mScratch", shifted("noise", 185.0'f32, 48.0'f32, 185.0'f32, 17'u32))
    reliefTerms.add quote do: `cmScratch` * 0.00085'f32
    let subVarN = shifted("fbm", 11.5'f32, 11.5'f32, 11.5'f32, 11'u32)
    surfStmts.addLet("cm_subVar", quote do: `subVarN` * 0.5'f32 + 0.5'f32)
    let subVar = ident("cm_subVar")
    surfStmts.addLet("cm_burnish", quote do: smoothstep(0.30'f32, 0.86'f32, `ewS` * (0.78'f32 + 0.26'f32 * `subVar`)))
    let burnish = ident("cm_burnish")
    surfStmts.addLet("cm_subTone", quote do: 0.64'f32 + 0.50'f32 * `subVar`)
    let subTone = ident("cm_subTone")
    surfStmts.addLet("cm_burnMix", quote do: `burnish` * 0.88'f32)
    let burnMix = ident("cm_burnMix")
    let (br, bg, bb) = (bRgb[0], bRgb[1], bRgb[2])
    let (hr, hg, hb) = (hiRgb[0], hiRgb[1], hiRgb[2])
    surfStmts.addSetRgb(
      quote do: mix(`br` * `subTone`, `hr`, `burnMix`),
      quote do: mix(`bg` * `subTone`, `hg`, `burnMix`),
      quote do: mix(`bb` * `subTone`, `hb`, `burnMix`),
    )
    surfStmts.addAsgn("roughness", quote do: clamp(`rgSc` + (`subVar` - 0.5'f32) * 0.22'f32 + `cmScratch` * 0.08'f32 - `burnish` * 0.16'f32, 0.10'f32, 0.90'f32))
    surfStmts.addAsgn("metal", mtSc)

  of "veinedMarble":
    validateAllowedKws(subKind, subArgs, ["base", "vein", "goldVein", "polish", "sss"], subCall)
    let b = kwOr(subArgs, "base", quote do: vec3(0.010'f32, 0.036'f32, 0.024'f32))
    let vn = kwOr(subArgs, "vein", quote do: vec3(0.82'f32, 0.84'f32, 0.80'f32))
    let gv = kwOr(subArgs, "goldVein", quote do: vec3(0.38'f32, 0.42'f32, 0.24'f32))
    let pol = kwOr(subArgs, "polish", newLit(0.88'f32))
    let sssN = kwOr(subArgs, "sss", newLit(0.18'f32))
    checkUnitBound("polish", pol); checkUnitBound("sss", sssN)
    let bRgb = splitVec3(b); let vnRgb = splitVec3(vn); let gvRgb = splitVec3(gv)
    let polSc = asScalar(pol)
    addFlatStmts(baseBlock, quote do:
      albedo = `b`; roughness = 0.16'f32; metal = 0.0'f32
      coat = 0.46'f32; coatRoughness = 0.06'f32
      sss = float32(`sssN`); sssRadius = vec3(0.008'f32, 0.007'f32, 0.005'f32))
    let shFlow = seedShift(baseSeed, 1'u32)
    let shCurl = seedShift(baseSeed, 19'u32)
    let shBand = seedShift(baseSeed, 37'u32)
    let shVA = seedShift(baseSeed, 53'u32)
    let shVB = seedShift(baseSeed, 107'u32)
    let mFlow = ident("cm_mFlow"); let mCurl = ident("cm_mCurl")
    let shearX = ident("cm_mShearX"); let shearZ = ident("cm_mShearZ")
    let mBand = ident("cm_mBand"); let vA = ident("cm_mVeinA"); let vB = ident("cm_mVeinB"); let mCr = ident("cm_mCryst")
    let (fx0, fy0, fz0) = (shFlow[0], shFlow[1], shFlow[2])
    let (cx0, cy0, cz0) = (shCurl[0], shCurl[1], shCurl[2])
    let (bx0, by0, bz0) = (shBand[0], shBand[1], shBand[2])
    let (ax0, ay0, az0) = (shVA[0], shVA[1], shVA[2])
    let (ux0, uy0, uz0) = (shVB[0], shVB[1], shVB[2])
    fieldStmts.addLet("cm_mFlow", quote do: fbm2(`wx` * 1.4'f32 + `fx0`, `wy` * 1.6'f32 + `fy0`, `wz` * 1.4'f32 + `fz0`))
    fieldStmts.addLet("cm_mCurl", quote do: fbm2(`wx` * 4.2'f32 + `mFlow` * 1.8'f32 + `cx0`, `wy` * 3.8'f32 + `cy0`, `wz` * 4.2'f32 - `mFlow` * 1.6'f32 + `cz0`))
    fieldStmts.addLet("cm_mShearX", quote do: (`wx` * 0.78'f32 + `wz` * 0.62'f32) * 1.9'f32 + `mFlow` * 2.1'f32 + `mCurl` * 0.55'f32)
    fieldStmts.addLet("cm_mShearZ", quote do: (-`wx` * 0.62'f32 + `wz` * 0.78'f32) * 5.4'f32 - `mFlow` * 1.5'f32 + `mCurl` * 0.85'f32)
    fieldStmts.addLet("cm_mBand", quote do: fbm2(`shearX` * 0.85'f32 + `bx0`, `wy` * 2.2'f32 + `mFlow` + `by0`, `shearZ` * 0.45'f32 + `bz0`) * 0.5'f32 + 0.5'f32)
    fieldStmts.addLet("cm_mRawVA", quote do: ridged(`shearX` + `ax0`, `wy` * 2.4'f32 + `mCurl` + `ay0`, `shearZ` * 0.52'f32 + `az0`))
    fieldStmts.addLet("cm_mVeinA", quote do: pow(saturate(cm_mRawVA), 7.5'f32))
    fieldStmts.addLet("cm_mRawVB", quote do: ridged2(`shearX` * 2.6'f32 + `ux0`, `wy` * 6.5'f32 - `mFlow` + `uy0`, `shearZ` * 1.4'f32 + `uz0`))
    fieldStmts.addLet("cm_mVeinB", quote do: pow(saturate(cm_mRawVB), 9.0'f32))
    fieldStmts.addLet("cm_mCryst", shifted("noise", 210.0'f32, 210.0'f32, 210.0'f32, 163'u32))
    reliefTerms.add quote do: -(`vA` * 0.00095'f32 + `vB` * 0.00055'f32) + `mCr` * 0.00045'f32
    surfStmts.addLet("cm_mMain", quote do: smoothstep(0.18'f32, 0.78'f32, `vA`))
    surfStmts.addLet("cm_mWisp", quote do: smoothstep(0.45'f32, 0.88'f32, `mBand`) * 0.34'f32)
    surfStmts.addLet("cm_mFine", quote do: smoothstep(0.16'f32, 0.74'f32, `vB`) * 0.65'f32)
    let mMain = ident("cm_mMain"); let mWisp = ident("cm_mWisp"); let mFine = ident("cm_mFine")
    surfStmts.addLet("cm_mVeinT", quote do: clamp(`mMain` * 0.80'f32 + `mFine` * 0.52'f32 + `mWisp` * 0.25'f32, 0.0'f32, 0.90'f32))
    surfStmts.addLet("cm_mGoldT", quote do: smoothstep(0.38'f32, 0.86'f32, `vA`) * 0.42'f32)
    surfStmts.addLet("cm_mTone", quote do: 0.62'f32 + 0.74'f32 * `mBand`)
    surfStmts.addLet("cm_mEdgeT", quote do: `ewS` * 0.20'f32)
    let (br, bg, bb) = (bRgb[0], bRgb[1], bRgb[2])
    let (vnR, vnG, vnB) = (vnRgb[0], vnRgb[1], vnRgb[2])
    let (gr, gg, gb) = (gvRgb[0], gvRgb[1], gvRgb[2])
    surfStmts.addSetRgb(quote do: `br` * cm_mTone, quote do: `bg` * cm_mTone, quote do: `bb` * cm_mTone)
    surfStmts.addMixRgb(vnR, vnG, vnB, ident("cm_mVeinT"))
    surfStmts.addMixRgb(gr, gg, gb, ident("cm_mGoldT"))
    surfStmts.addMixRgb(quote do: red * 1.15'f32 + 0.02'f32, quote do: green * 1.15'f32 + 0.02'f32, quote do: blue * 1.15'f32 + 0.018'f32, ident("cm_mEdgeT"))
    surfStmts.addAsgn("roughness", quote do: clamp(mix(0.34'f32, 0.10'f32, `polSc`) + `mMain` * 0.22'f32 + (`mCr` * 0.5'f32 + 0.5'f32) * 0.07'f32, 0.08'f32, 0.76'f32))
    surfStmts.addAsgn("coat", quote do: clamp(`polSc` * 0.48'f32 * (1.0'f32 - `mMain` * 0.45'f32), 0.02'f32, 0.56'f32))
    surfStmts.addAsgn("coatRoughness", quote do: clamp(mix(0.16'f32, 0.045'f32, `polSc`) + `mMain` * 0.12'f32, 0.035'f32, 0.42'f32))

  of "porphyry":
    validateAllowedKws(subKind, subArgs, ["base", "crystal", "vein", "polish"], subCall)
    let b = kwOr(subArgs, "base", quote do: vec3(0.095'f32, 0.018'f32, 0.028'f32))
    let cr = kwOr(subArgs, "crystal", quote do: vec3(0.68'f32, 0.52'f32, 0.50'f32))
    let vn = kwOr(subArgs, "vein", quote do: vec3(0.32'f32, 0.12'f32, 0.14'f32))
    let pol = kwOr(subArgs, "polish", newLit(0.88'f32))
    checkUnitBound("polish", pol)
    let bRgb = splitVec3(b); let crRgb = splitVec3(cr); let vnRgb = splitVec3(vn)
    let polSc = asScalar(pol)
    addFlatStmts(baseBlock, quote do:
      albedo = `b`; roughness = 0.20'f32; metal = 0.0'f32; coat = 0.68'f32; coatRoughness = 0.07'f32)
    let shA = seedShift(baseSeed, 5'u32); let shB = seedShift(baseSeed, 37'u32)
    let (ax, ay, az) = (shA[0], shA[1], shA[2])
    let (bx, by, bz) = (shB[0], shB[1], shB[2])
    let spA = ident("cm_pSpeckA"); let spB = ident("cm_pSpeckB"); let pMic = ident("cm_pMicro")
    fieldStmts.addLet("cm_pAx", quote do: (`wx` + `wz` * 0.6'f32) * 145.0'f32 + `ax`)
    fieldStmts.addLet("cm_pAy", quote do: (`wy` + `wz` * 0.8'f32) * 145.0'f32 + `ay`)
    fieldStmts.addLet("cm_pDistA", quote do: voronoi2(cm_pAx, cm_pAy, `az`))
    fieldStmts.addLet("cm_pMicro", shifted("fbm2", 32.0'f32, 32.0'f32, 32.0'f32, 79'u32))
    reliefTerms.add quote do: (1.0'f32 - smoothstep(0.10'f32, 0.26'f32, cm_pDistA)) * 0.00025'f32 + `pMic` * 0.00020'f32
    surfStmts.addLet("cm_pIdA", quote do: voronoi2Cell(cm_pAx, cm_pAy, `az`))
    surfStmts.addLet("cm_pSpeckA", quote do: (1.0'f32 - smoothstep(0.10'f32, 0.26'f32, cm_pDistA)) * smoothstep(0.62'f32, 0.74'f32, cm_pIdA))
    surfStmts.addLet("cm_pBx", quote do: (`wx` * 0.7'f32 - `wz`) * 240.0'f32 + `bx`)
    surfStmts.addLet("cm_pBy", quote do: (`wy` * 0.9'f32 + `wx` * 0.4'f32) * 240.0'f32 + `by`)
    surfStmts.addLet("cm_pDistB", quote do: voronoi2(cm_pBx, cm_pBy, `bz`))
    surfStmts.addLet("cm_pIdB", quote do: voronoi2Cell(cm_pBx, cm_pBy, `bz`))
    surfStmts.addLet("cm_pSpeckB", quote do: (1.0'f32 - smoothstep(0.09'f32, 0.22'f32, cm_pDistB)) * smoothstep(0.56'f32, 0.68'f32, cm_pIdB))
    surfStmts.addLet("cm_pPheno", quote do: clamp(`spA` * 0.92'f32 + `spB` * 0.55'f32, 0.0'f32, 1.0'f32))
    let pVeinR = shifted("ridged2", 6.5'f32, 6.5'f32, 6.5'f32, 131'u32)
    surfStmts.addLet("cm_pVein", quote do: smoothstep(0.84'f32, 0.97'f32, `pVeinR`))
    surfStmts.addLet("cm_pTone", quote do: 0.85'f32 + 0.30'f32 * (`pMic` * 0.5'f32 + 0.5'f32))
    let (br, bg, bb) = (bRgb[0], bRgb[1], bRgb[2])
    surfStmts.addSetRgb(quote do: `br` * cm_pTone, quote do: `bg` * cm_pTone, quote do: `bb` * cm_pTone)
    surfStmts.addMixRgb(crRgb[0], crRgb[1], crRgb[2], quote do: cm_pPheno * 0.86'f32)
    surfStmts.addMixRgb(vnRgb[0], vnRgb[1], vnRgb[2], quote do: cm_pVein * 0.45'f32)
    surfStmts.addScaleRgb(quote do: 1.0'f32 + `ewS` * 0.28'f32 * 0.22'f32)
    surfStmts.addAsgn("roughness", quote do: clamp(mix(0.36'f32, 0.14'f32, `polSc`) + cm_pPheno * 0.10'f32, 0.11'f32, 0.76'f32))
    surfStmts.addAsgn("coat", quote do: clamp(`polSc` * 0.74'f32, 0.05'f32, 0.80'f32))

  of "limestone":
    validateAllowedKws(subKind, subArgs, ["cool", "warm", "roughness"], subCall)
    let cl = kwOr(subArgs, "cool", quote do: vec3(0.40'f32, 0.385'f32, 0.355'f32))
    let wm = kwOr(subArgs, "warm", quote do: vec3(0.60'f32, 0.56'f32, 0.49'f32))
    let rg = kwOr(subArgs, "roughness", newLit(0.86'f32))
    checkUnitBound("roughness", rg)
    let clRgb = splitVec3(cl); let wmRgb = splitVec3(wm); let rgSc = asScalar(rg)
    addFlatStmts(baseBlock, quote do:
      albedo = `wm`; roughness = float32(`rg`); metal = 0.0'f32)
    let lMac = ident("cm_lMacro"); let lMes = ident("cm_lMeso"); let lGrit = ident("cm_lGrit")
    fieldStmts.addLet("cm_lMacro", shifted("fbm2", 1.6'f32, 1.6'f32, 1.6'f32, 3'u32))
    fieldStmts.addLet("cm_lMeso", shifted("fbm2", 8.5'f32, 8.5'f32, 8.5'f32, 23'u32))
    fieldStmts.addLet("cm_lGrit", shifted("noise", 165.0'f32, 165.0'f32, 165.0'f32, 47'u32))
    reliefTerms.add quote do: `lMes` * 0.0042'f32 + `lGrit` * 0.0022'f32
    surfStmts.addLet("cm_lMix", quote do: saturate(0.46'f32 + 0.42'f32 * `lMac` + 0.20'f32 * `lMes`))
    surfStmts.addLet("cm_lGrain", quote do: 0.90'f32 + 0.20'f32 * `lGrit`)
    let (cr, cg, cb) = (clRgb[0], clRgb[1], clRgb[2])
    let (wr, wg, wb) = (wmRgb[0], wmRgb[1], wmRgb[2])
    surfStmts.addSetRgb(
      quote do: mix(`cr`, `wr`, cm_lMix) * cm_lGrain,
      quote do: mix(`cg`, `wg`, cm_lMix) * cm_lGrain,
      quote do: mix(`cb`, `wb`, cm_lMix) * cm_lGrain,
    )
    surfStmts.addAsgn("roughness", quote do: clamp(`rgSc` + `lGrit` * 0.14'f32, 0.42'f32, 0.98'f32))

  of "carvedWood":
    validateAllowedKws(subKind, subArgs, ["base", "sap", "polish"], subCall)
    let b = kwOr(subArgs, "base", quote do: vec3(0.042'f32, 0.015'f32, 0.006'f32))
    let sp = kwOr(subArgs, "sap", quote do: vec3(0.135'f32, 0.052'f32, 0.018'f32))
    let pol = kwOr(subArgs, "polish", newLit(0.84'f32))
    checkUnitBound("polish", pol)
    let bRgb = splitVec3(b); let spRgb = splitVec3(sp); let polSc = asScalar(pol)
    addFlatStmts(baseBlock, quote do:
      albedo = `b`; roughness = 0.26'f32; metal = 0.0'f32; coat = 0.48'f32; coatRoughness = 0.12'f32)
    let shKnot = seedShift(baseSeed, 29'u32)
    let (kx, ky, kz) = (shKnot[0], shKnot[1], shKnot[2])
    let wRg = ident("cm_wRing"); let wFib = ident("cm_wFiber")
    fieldStmts.addLet("cm_wBurl", shifted("fbm2", 5.6'f32, 5.6'f32, 5.6'f32, 7'u32))
    fieldStmts.addLet("cm_wKnot", quote do: fbm2(`wx` * 13.5'f32 + cm_wBurl * 1.8'f32 + `kx`, `wy` * 13.5'f32 + cm_wBurl * 1.2'f32 + `ky`, `wz` * 13.5'f32 - cm_wBurl + `kz`))
    fieldStmts.addLet("cm_wRing", quote do: pow(sin((`wx` * 48.0'f32 + `wz` * 48.0'f32 + `wy` * 9.0'f32) + cm_wBurl * 7.8'f32 + cm_wKnot * 4.5'f32) * 0.5'f32 + 0.5'f32, 1.8'f32))
    fieldStmts.addLet("cm_wFiber", shifted("noise", 240.0'f32, 26.0'f32, 240.0'f32, 67'u32))
    reliefTerms.add quote do: `wRg` * 0.0011'f32 + `wFib` * 0.0012'f32
    surfStmts.addLet("cm_wT", quote do: `wRg` * 0.85'f32)
    surfStmts.addLet("cm_wF", quote do: 0.86'f32 + 0.26'f32 * (`wFib` * 0.5'f32 + 0.5'f32))
    let (br, bg, bb) = (bRgb[0], bRgb[1], bRgb[2])
    let (sr, sg, sb) = (spRgb[0], spRgb[1], spRgb[2])
    surfStmts.addSetRgb(
      quote do: mix(`br`, `sr`, cm_wT) * cm_wF,
      quote do: mix(`bg`, `sg`, cm_wT) * cm_wF,
      quote do: mix(`bb`, `sb`, cm_wT) * cm_wF,
    )
    surfStmts.addAsgn("roughness", quote do: clamp(mix(0.46'f32, 0.18'f32, `polSc`) + (1.0'f32 - `wRg`) * 0.16'f32 + (0.5'f32 - `wFib` * 0.5'f32) * 0.14'f32, 0.14'f32, 0.86'f32))
    surfStmts.addAsgn("coat", quote do: clamp(`polSc` * 0.52'f32 * (0.65'f32 + 0.35'f32 * `wRg`), 0.04'f32, 0.60'f32))
    surfStmts.addAsgn("coatRoughness", quote do: clamp(mix(0.24'f32, 0.09'f32, `polSc`) + (1.0'f32 - `wRg`) * 0.10'f32, 0.06'f32, 0.48'f32))

  of "terracotta":
    validateAllowedKws(subKind, subArgs, ["clay", "roughness"], subCall)
    let cl = kwOr(subArgs, "clay", quote do: vec3(0.36'f32, 0.155'f32, 0.085'f32))
    let rg = kwOr(subArgs, "roughness", newLit(0.84'f32))
    checkUnitBound("roughness", rg)
    let clRgb = splitVec3(cl); let rgSc = asScalar(rg)
    addFlatStmts(baseBlock, quote do:
      albedo = `cl`; roughness = float32(`rg`); metal = 0.0'f32)
    let tGr = ident("cm_tGrog")
    fieldStmts.addLet("cm_tGrog", shifted("noise", 110.0'f32, 110.0'f32, 110.0'f32, 89'u32))
    reliefTerms.add quote do: `tGr` * 0.00022'f32
    surfStmts.addLet("cm_tTone", quote do: 0.85'f32 + 0.28'f32 * `tGr`)
    let (cr, cg, cb) = (clRgb[0], clRgb[1], clRgb[2])
    surfStmts.addSetRgb(quote do: `cr` * cm_tTone, quote do: `cg` * cm_tTone, quote do: `cb` * cm_tTone)
    surfStmts.addAsgn("roughness", rgSc)

  of "velvetPile":
    isStationary = false
    validateAllowedKws(subKind, subArgs, ["base", "sheenColor", "pileDepth"], subCall)
    let b = kwOr(subArgs, "base", quote do: vec3(0.085'f32, 0.005'f32, 0.009'f32))
    let sh = kwOr(subArgs, "sheenColor", quote do: vec3(0.42'f32, 0.036'f32, 0.042'f32))
    let pd = kwOr(subArgs, "pileDepth", newLit(0.88'f32))
    checkUnitBound("pileDepth", pd)
    let bRgb = splitVec3(b); let shRgb = splitVec3(sh); let pdSc = asScalar(pd)
    addFlatStmts(baseBlock, quote do:
      albedo = `b`; roughness = 0.86'f32; metal = 0.0'f32; sheen = 0.94'f32; grazing = `sh`)
    let vNp = ident("cm_vNap"); let vPl = ident("cm_vPile")
    let napN = shifted("fbm", 7.5'f32, 7.5'f32, 7.5'f32, 13'u32)
    fieldStmts.addLet("cm_vNap", quote do: `napN` * 0.5'f32 + 0.5'f32)
    fieldStmts.addLet("cm_vPile", shifted("noise", 240.0'f32, 240.0'f32, 240.0'f32, 41'u32))
    reliefTerms.add quote do: `vNp` * 0.00045'f32 + `vPl` * 0.00018'f32
    surfStmts.addLet("cm_vGraze", quote do: pow(1.0'f32 - saturate(facing), 2.15'f32))
    surfStmts.addLet("cm_vCrush", quote do: 0.75'f32 + 0.50'f32 * `vNp`)
    surfStmts.addLet("cm_vCore", quote do: 0.48'f32 + 0.52'f32 * `vNp`)
    surfStmts.addLet("cm_vT", quote do: saturate(cm_vGraze * (0.72'f32 + 0.42'f32 * `pdSc`)))
    surfStmts.addLet("cm_vFold", quote do: saturate(`crS` * 0.85'f32 + `ctS` * 0.80'f32))
    surfStmts.addLet("cm_vFoldMul", quote do: 1.0'f32 - cm_vFold * 0.78'f32)
    let (br, bg, bb) = (bRgb[0], bRgb[1], bRgb[2])
    let (sr, sg, sb) = (shRgb[0], shRgb[1], shRgb[2])
    surfStmts.addSetRgb(
      quote do: mix(`br` * cm_vCore, `sr` * cm_vCrush, cm_vT) * cm_vFoldMul,
      quote do: mix(`bg` * cm_vCore, `sg` * cm_vCrush, cm_vT) * cm_vFoldMul,
      quote do: mix(`bb` * cm_vCore, `sb` * cm_vCrush, cm_vT) * cm_vFoldMul,
    )
    surfStmts.addAsgn("roughness", quote do: clamp(0.88'f32 - cm_vGraze * 0.24'f32 + cm_vFold * 0.08'f32, 0.56'f32, 0.96'f32))
    surfStmts.addAsgn("sheen", quote do: clamp(0.95'f32 * (1.0'f32 - cm_vFold * 0.5'f32), 0.30'f32, 0.98'f32))

  of "jacquardDamask":
    isStationary = false
    validateAllowedKws(subKind, subArgs, ["ground", "motif", "highlight", "scale"], subCall)
    let gr = kwOr(subArgs, "ground", quote do: vec3(0.014'f32, 0.026'f32, 0.062'f32))
    let mf = kwOr(subArgs, "motif", quote do: vec3(0.44'f32, 0.31'f32, 0.105'f32))
    let hi = kwOr(subArgs, "highlight", quote do: vec3(0.76'f32, 0.58'f32, 0.22'f32))
    let sc = kwOr(subArgs, "scale", newLit(34.0'f32))
    let grRgb = splitVec3(gr); let mfRgb = splitVec3(mf); let hiRgb = splitVec3(hi); let scSc = asScalar(sc)
    addFlatStmts(baseBlock, quote do:
      albedo = `gr`; roughness = 0.58'f32; metal = 0.0'f32; sheen = 0.55'f32)
    let dMt = ident("cm_dMotif"); let dWv = ident("cm_dWeave")
    fieldStmts.addLet("cm_dUx", quote do: (`wx` + `wz` * 0.85'f32) * `scSc`)
    fieldStmts.addLet("cm_dUy", quote do: (`wy` + `wz` * 0.85'f32) * `scSc`)
    fieldStmts.addLet("cm_dLat", quote do: abs(sin(cm_dUx) + sin(cm_dUy)))
    fieldStmts.addLet("cm_dTrel", quote do: 1.0'f32 - smoothstep(0.12'f32, 0.26'f32, abs(cm_dLat - 1.0'f32)))
    fieldStmts.addLet("cm_dRos", quote do: smoothstep(0.52'f32, 0.76'f32, cos(cm_dUx) * cos(cm_dUy) + 0.35'f32 * cos(cm_dUx * 3.0'f32) * cos(cm_dUy * 3.0'f32)))
    fieldStmts.addLet("cm_dMotif", quote do: clamp(max(cm_dTrel * 0.85'f32, cm_dRos), 0.0'f32, 1.0'f32))
    fieldStmts.addLet("cm_dWeave", quote do: sin((`wx` + `wz`) * 480.0'f32) * sin((`wy` + `wz`) * 480.0'f32))
    reliefTerms.add quote do: `dMt` * 0.00045'f32 + `dWv` * 0.00012'f32
    surfStmts.addLet("cm_dGraze", quote do: pow(1.0'f32 - saturate(facing), 1.8'f32) * 0.55'f32)
    surfStmts.addLet("cm_dMul", quote do: (0.94'f32 + 0.08'f32 * `dWv`) * (1.0'f32 - saturate(`crS` * 0.65'f32 + `ctS` * 0.65'f32) * 0.62'f32))
    let (grR, grG, grB) = (grRgb[0], grRgb[1], grRgb[2])
    let (mfR, mfG, mfB) = (mfRgb[0], mfRgb[1], mfRgb[2])
    let (hiR, hiG, hiB) = (hiRgb[0], hiRgb[1], hiRgb[2])
    surfStmts.addSetRgb(
      quote do: mix(`grR`, mix(`mfR`, `hiR`, cm_dGraze), `dMt`) * cm_dMul,
      quote do: mix(`grG`, mix(`mfG`, `hiG`, cm_dGraze), `dMt`) * cm_dMul,
      quote do: mix(`grB`, mix(`mfB`, `hiB`, cm_dGraze), `dMt`) * cm_dMul,
    )
    surfStmts.addAsgn("roughness", quote do: clamp(mix(0.80'f32, 0.24'f32, `dMt`), 0.20'f32, 0.86'f32))
    surfStmts.addAsgn("metal", quote do: `dMt` * 0.22'f32)
    surfStmts.addAsgn("sheen", quote do: mix(0.35'f32, 0.85'f32, `dMt`))

  of "pebbledLeather":
    validateAllowedKws(subKind, subArgs, ["base", "pullup"], subCall)
    let b = kwOr(subArgs, "base", quote do: vec3(0.072'f32, 0.012'f32, 0.009'f32))
    let pu = kwOr(subArgs, "pullup", quote do: vec3(0.22'f32, 0.044'f32, 0.022'f32))
    let bRgb = splitVec3(b); let puRgb = splitVec3(pu)
    addFlatStmts(baseBlock, quote do:
      albedo = `b`; roughness = 0.34'f32; metal = 0.0'f32; coat = 0.34'f32; coatRoughness = 0.17'f32)
    let shP = seedShift(baseSeed, 17'u32)
    let (px, py, pz) = (shP[0], shP[1], shP[2])
    let lPb = ident("cm_lPeb"); let lWr = ident("cm_lWrink")
    fieldStmts.addLet("cm_lEdge", quote do: plates((`wx` + `wz` * 0.7'f32) * 210.0'f32 + `px`, (`wy` + `wz` * 0.6'f32) * 210.0'f32 + `py`, `pz`))
    fieldStmts.addLet("cm_lPeb", quote do: smoothstep(0.08'f32, 0.38'f32, cm_lEdge))
    fieldStmts.addLet("cm_lWrink", shifted("ridged", 24.0'f32, 24.0'f32, 24.0'f32, 61'u32))
    reliefTerms.add quote do: `lPb` * 0.00032'f32 - smoothstep(0.75'f32, 0.94'f32, `lWr`) * 0.00028'f32
    let lRubN = shifted("fbm", 6.5'f32, 6.5'f32, 6.5'f32, 109'u32)
    surfStmts.addLet("cm_lRub", quote do: `lRubN` * 0.5'f32 + 0.5'f32)
    surfStmts.addLet("cm_lT", quote do: saturate(`ewS` * 0.68'f32 + cm_lRub * 0.22'f32))
    surfStmts.addLet("cm_lMul", quote do: 0.84'f32 + 0.20'f32 * `lPb`)
    let (br, bg, bb) = (bRgb[0], bRgb[1], bRgb[2])
    let (pr, pg, pb) = (puRgb[0], puRgb[1], puRgb[2])
    surfStmts.addSetRgb(
      quote do: mix(`br`, `pr`, cm_lT) * cm_lMul,
      quote do: mix(`bg`, `pg`, cm_lT) * cm_lMul,
      quote do: mix(`bb`, `pb`, cm_lT) * cm_lMul,
    )
    surfStmts.addAsgn("roughness", quote do: clamp(0.26'f32 + (1.0'f32 - `lPb`) * 0.18'f32 - `ewS` * 0.08'f32, 0.16'f32, 0.80'f32))
    surfStmts.addAsgn("coat", newLit(0.38'f32))

  of "cathedralGlass":
    isStationary = false
    validateAllowedKws(subKind, subArgs, ["colorA", "colorB", "colorC", "glowScale"], subCall)
    let cA = kwOr(subArgs, "colorA", quote do: vec3(0.46'f32, 0.36'f32, 0.21'f32))
    let cB = kwOr(subArgs, "colorB", quote do: vec3(0.24'f32, 0.30'f32, 0.27'f32))
    let cC = kwOr(subArgs, "colorC", quote do: vec3(0.26'f32, 0.29'f32, 0.36'f32))
    let gs = kwOr(subArgs, "glowScale", newLit(0.48'f32))
    let aRgb = splitVec3(cA); let bRgb = splitVec3(cB); let cRgb = splitVec3(cC); let gsSc = asScalar(gs)
    addFlatStmts(baseBlock, quote do:
      albedo = `cA`; roughness = 0.08'f32; metal = 0.0'f32; coat = 0.94'f32; coatRoughness = 0.04'f32
      refract = 0.76'f32; ior = 1.54'f32; abbe = 42.0'f32)
    let gIU = ident("cm_gIu"); let gIV = ident("cm_gIv"); let gLd = ident("cm_gLead"); let gEdge = ident("cm_gEdge")
    fieldStmts.addLet("cm_gU", quote do: (`wx` + `wy`) * 4.2'f32)
    fieldStmts.addLet("cm_gV", quote do: (`wx` - `wy`) * 4.2'f32)
    fieldStmts.addLet("cm_gIu", quote do: floor(cm_gU))
    fieldStmts.addLet("cm_gIv", quote do: floor(cm_gV))
    fieldStmts.addLet("cm_gFu", quote do: cm_gU - `gIU`)
    fieldStmts.addLet("cm_gFv", quote do: cm_gV - `gIV`)
    fieldStmts.addLet("cm_gEdgeD", quote do: min(min(cm_gFu, 1.0'f32 - cm_gFu), min(cm_gFv, 1.0'f32 - cm_gFv)))
    fieldStmts.addLet("cm_gLead", quote do: 1.0'f32 - smoothstep(0.026'f32, 0.052'f32, cm_gEdgeD))
    fieldStmts.addLet("cm_gEdge", quote do: 1.0'f32 - smoothstep(0.05'f32, 0.24'f32, cm_gEdgeD))
    reliefTerms.add quote do: `gLd` * 0.0042'f32
    let glassCloudN = shifted("fbm", 11.0'f32, 11.0'f32, 11.0'f32, 71'u32)
    surfStmts.addLet("cm_gCid", quote do: sin(`gIU` * 19.7'f32 + `gIV` * 43.1'f32) * 0.5'f32 + 0.5'f32)
    surfStmts.addLet("cm_gCloud", quote do: `glassCloudN` * 0.5'f32 + 0.5'f32)
    surfStmts.addLet("cm_gIsB", quote do: step(0.45'f32, cm_gCid) * (1.0'f32 - step(0.78'f32, cm_gCid)))
    surfStmts.addLet("cm_gIsC", quote do: step(0.78'f32, cm_gCid))
    surfStmts.addLet("cm_gIsA", quote do: 1.0'f32 - cm_gIsB - cm_gIsC)
    surfStmts.addLet("cm_gPaneMul", quote do: (0.76'f32 + 0.44'f32 * cm_gCloud) * (1.0'f32 - `gEdge` * 0.42'f32))
    let (cAr, cAg, cAb) = (aRgb[0], aRgb[1], aRgb[2])
    let (cBr, cBg, cBb) = (bRgb[0], bRgb[1], bRgb[2])
    let (cCr, cCg, cCb) = (cRgb[0], cRgb[1], cRgb[2])
    surfStmts.addLet("cm_gPaneR", quote do: (`cAr` * cm_gIsA + `cBr` * cm_gIsB + `cCr` * cm_gIsC) * cm_gPaneMul)
    surfStmts.addLet("cm_gPaneG", quote do: (`cAg` * cm_gIsA + `cBg` * cm_gIsB + `cCg` * cm_gIsC) * cm_gPaneMul)
    surfStmts.addLet("cm_gPaneB", quote do: (`cAb` * cm_gIsA + `cBb` * cm_gIsB + `cCb` * cm_gIsC) * cm_gPaneMul)
    surfStmts.addSetRgb(
      quote do: mix(cm_gPaneR, 0.032'f32, `gLd`),
      quote do: mix(cm_gPaneG, 0.034'f32, `gLd`),
      quote do: mix(cm_gPaneB, 0.036'f32, `gLd`),
    )
    surfStmts.addLet("cm_gGlowK", quote do: (1.0'f32 - `gLd`) * (0.28'f32 + 0.65'f32 * `gsSc`) * (0.72'f32 + 0.45'f32 * cm_gCloud))
    surfStmts.addSetEmit(quote do: cm_gPaneR * cm_gGlowK, quote do: cm_gPaneG * cm_gGlowK, quote do: cm_gPaneB * cm_gGlowK)
    surfStmts.addAsgn("metal", quote do: `gLd` * 0.82'f32)
    surfStmts.addAsgn("roughness", quote do: clamp(mix(0.06'f32 + `gEdge` * 0.26'f32, 0.48'f32, `gLd`), 0.04'f32, 0.65'f32))
    surfStmts.addAsgn("coat", quote do: clamp((1.0'f32 - `gLd` * 0.88'f32) * (1.0'f32 - `gEdge` * 0.45'f32), 0.04'f32, 0.95'f32))

  of "emberCoal":
    isStationary = false
    validateAllowedKws(subKind, subArgs, ["charColor", "glowColor", "glowPower", "crackScale"], subCall)
    let chC = kwOr(subArgs, "charColor", quote do: vec3(0.028'f32, 0.024'f32, 0.022'f32))
    let glC = kwOr(subArgs, "glowColor", quote do: vec3(1.0'f32, 0.34'f32, 0.04'f32))
    let glP = kwOr(subArgs, "glowPower", newLit(11.5'f32))
    let csN = kwOr(subArgs, "crackScale", newLit(28.0'f32))
    let chRgb = splitVec3(chC); let glRgb = splitVec3(glC); let glPSc = asScalar(glP); let csSc = asScalar(csN)
    addFlatStmts(baseBlock, quote do:
      albedo = `chC`; roughness = 0.94'f32; metal = 0.0'f32)
    let eCrk = ident("cm_eCrack"); let eAsh = ident("cm_eAsh"); let eCh = ident("cm_eChunk")
    fieldStmts.addLet("cm_eCrack", shiftedDyn("ridged", csSc, csSc, csSc, 5'u32))
    let eChN = shiftedDyn("fbm", quote do: `csSc` * 0.55'f32, quote do: `csSc` * 0.55'f32, quote do: `csSc` * 0.55'f32, 37'u32)
    fieldStmts.addLet("cm_eChunk", quote do: `eChN` * 0.5'f32 + 0.5'f32)
    let eAshN = shiftedDyn("fbm", quote do: `csSc` * 1.4'f32, quote do: `csSc` * 1.4'f32, quote do: `csSc` * 1.4'f32, 79'u32)
    fieldStmts.addLet("cm_eAsh", quote do: smoothstep(0.62'f32, 0.90'f32, `eAshN` * 0.5'f32 + 0.5'f32))
    reliefTerms.add quote do: (1.0'f32 - smoothstep(0.58'f32, 0.92'f32, `eCrk`)) * 0.0028'f32 + `eCh` * 0.0014'f32
    surfStmts.addLet("cm_eFiss", quote do: smoothstep(0.56'f32, 0.88'f32, `eCrk` * 0.82'f32 + `crS` * 0.32'f32))
    surfStmts.addLet("cm_eHot", quote do: smoothstep(0.76'f32, 0.96'f32, `eCrk` * 0.88'f32 + `crS` * 0.25'f32))
    surfStmts.addLet("cm_eAshT", quote do: `eAsh` * 0.55'f32 * (1.0'f32 - cm_eFiss))
    surfStmts.addLet("cm_eChMul", quote do: 0.65'f32 + 0.65'f32 * `eCh`)
    let (cr, cg, cb) = (chRgb[0], chRgb[1], chRgb[2])
    let (gr, gg, gb) = (glRgb[0], glRgb[1], glRgb[2])
    surfStmts.addSetRgb(
      quote do: mix(mix(`cr` * cm_eChMul, 0.18'f32, cm_eAshT), `gr` * 0.45'f32, cm_eFiss * 0.72'f32),
      quote do: mix(mix(`cg` * cm_eChMul, 0.165'f32, cm_eAshT), `gg` * 0.45'f32, cm_eFiss * 0.72'f32),
      quote do: mix(mix(`cb` * cm_eChMul, 0.155'f32, cm_eAshT), `gb` * 0.45'f32, cm_eFiss * 0.72'f32),
    )
    surfStmts.addLet("cm_ePow", quote do: pow(cm_eFiss, 1.55'f32) * `glPSc` * (0.45'f32 + 0.85'f32 * cm_eHot))
    surfStmts.addSetEmit(
      quote do: mix(`gr`, 1.0'f32, cm_eHot * 0.68'f32) * cm_ePow,
      quote do: mix(`gg`, 0.74'f32, cm_eHot * 0.68'f32) * cm_ePow,
      quote do: mix(`gb`, 0.26'f32, cm_eHot * 0.68'f32) * cm_ePow,
    )
    surfStmts.addAsgn("roughness", quote do: clamp(0.95'f32 - cm_eFiss * 0.22'f32, 0.68'f32, 0.98'f32))
  else:
    error("Unknown substrate primitive `" & subKind & "`", subCall)

  # --- Stage 2: Stackable Tooling Primitives (Contribute to `relief` + micro-masks) ---
  for idx, tc in toolCalls:
    let tk = tc[0].strVal
    let tArgs = extractKwArgs(tc)
    let salt = uint32(idx * 59 + 17)
    let tag = "cm_t" & $idx & "_"
    case tk
    of "chiselPits":
      validateAllowedKws(tk, tArgs, ["depth", "freq"], tc)
      let dp = asScalar(kwOr(tArgs, "depth", newLit(0.0048'f32)))
      let fr = asScalar(kwOr(tArgs, "freq", newLit(38.0'f32)))
      let pitName = tag & "pit"
      let pitSym = ident(pitName)
      let pitN = shiftedDyn("fbm2", fr, fr, fr, salt)
      fieldStmts.addLet(pitName, quote do: smoothstep(0.60'f32, 0.89'f32, `pitN` * 0.5'f32 + 0.5'f32))
      reliefTerms.add quote do: -`pitSym` * `dp` * 2.2'f32
      surfStmts.addScaleRgb(quote do: 1.0'f32 - `pitSym` * 0.42'f32)
      surfStmts.addAsgn("roughness", quote do: clamp(roughness + `pitSym` * 0.16'f32, 0.06'f32, 0.98'f32))

    of "hammerPeen":
      validateAllowedKws(tk, tArgs, ["scale", "depth", "strength"], tc)
      let sc = asScalar(kwOr(tArgs, "scale", newLit(34.0'f32)))
      let dp = asScalar(kwOr(tArgs, "depth", newLit(0.0028'f32)))
      let st = asScalar(kwOr(tArgs, "strength", newLit(0.85'f32)))
      let sh = seedShift(baseSeed, salt)
      let (hx, hy, hz) = (sh[0], sh[1], sh[2])
      let distName = tag & "pDist"; let dimpName = tag & "dimp"
      let distSym = ident(distName); let dimpSym = ident(dimpName)
      fieldStmts.addLet(distName, quote do: voronoi2((`wx` + `wz` * 0.7'f32) * `sc` + `hx`, (`wy` + `wz` * 0.5'f32) * `sc` + `hy`, `hz`))
      fieldStmts.addLet(dimpName, quote do: (1.0'f32 - `distSym` * `distSym`) * `st`)
      reliefTerms.add quote do: -`dimpSym` * `dp` * 2.4'f32

    of "kilnCraze":
      validateAllowedKws(tk, tArgs, ["scale", "strength"], tc)
      let sc = asScalar(kwOr(tArgs, "scale", newLit(58.0'f32)))
      let st = asScalar(kwOr(tArgs, "strength", newLit(0.80'f32)))
      let crName = tag & "craze"
      let crSym = ident(crName)
      let crN = shiftedDyn("ridged2", sc, sc, sc, salt)
      fieldStmts.addLet(crName, quote do: smoothstep(0.84'f32, 0.97'f32, `crN`) * `st`)
      reliefTerms.add quote do: -`crSym` * 0.0014'f32
      surfStmts.addMixRgb(newLit(0.035'f32), newLit(0.030'f32), newLit(0.025'f32), quote do: `crSym` * 0.58'f32)
      surfStmts.addAsgn("roughness", quote do: clamp(roughness + `crSym` * 0.24'f32, 0.06'f32, 0.95'f32))

    of "openWoodPores":
      validateAllowedKws(tk, tArgs, ["strength"], tc)
      let st = asScalar(kwOr(tArgs, "strength", newLit(0.46'f32)))
      let poName = tag & "pore"
      let poSym = ident(poName)
      let poN = shifted("noise", 175.0'f32, 28.0'f32, 175.0'f32, salt)
      fieldStmts.addLet(poName, quote do: smoothstep(0.58'f32, 0.88'f32, `poN` * 0.5'f32 + 0.5'f32))
      reliefTerms.add quote do: -`poSym` * 0.0018'f32
      surfStmts.addScaleRgb(quote do: 1.0'f32 - `poSym` * `st`)
      surfStmts.addAsgn("roughness", quote do: clamp(roughness + `poSym` * 0.28'f32, 0.10'f32, 0.92'f32))
      surfStmts.addAsgn("coat", quote do: clamp(coat * (1.0'f32 - `poSym` * 0.72'f32), 0.02'f32, 0.95'f32))

    of "crownRipple":
      validateAllowedKws(tk, tArgs, ["scale", "depth"], tc)
      let sc = asScalar(kwOr(tArgs, "scale", newLit(14.0'f32)))
      let dp = asScalar(kwOr(tArgs, "depth", newLit(0.0045'f32)))
      let ripName = tag & "ripple"
      let ripSym = ident(ripName)
      fieldStmts.addLet(ripName, shiftedDyn("fbm2", sc, sc, sc, salt))
      reliefTerms.add quote do: `ripSym` * `dp` * 2.5'f32

    of "sandblast":
      validateAllowedKws(tk, tArgs, ["scale", "depth", "strength"], tc)
      let sc = asScalar(kwOr(tArgs, "scale", newLit(85.0'f32)))
      let dp = asScalar(kwOr(tArgs, "depth", newLit(0.00055'f32)))
      let stRaw = kwOr(tArgs, "strength", newLit(0.65'f32))
      checkUnitBound("strength", stRaw)
      let st = asScalar(stRaw)
      let grName = tag & "sbGrit"; let scName = tag & "sbScore"; let varName = tag & "sbVar"
      let sbGr = ident(grName); let sbSc = ident(scName); let sbVar = ident(varName)
      fieldStmts.addLet(grName, shiftedDyn("noise", sc, sc, sc, salt))
      fieldStmts.addLet(scName, shiftedDyn("fbm2", quote do: `sc` * 0.18'f32, quote do: `sc` * 1.35'f32, quote do: `sc` * 0.24'f32, salt + 31'u32))
      reliefTerms.add quote do: (`sbGr` * 0.55'f32 + `sbSc` * 0.45'f32) * `dp` * `st`
      surfStmts.addLet(varName, quote do: (`sbGr` * 0.5'f32 + 0.5'f32) * `st`)
      surfStmts.addAsgn("roughness", quote do: clamp(roughness + `sbVar` * 0.16'f32 - `ewS` * 0.08'f32, 0.12'f32, 0.94'f32))
    else:
      error("Unknown tooling primitive `" & tk & "`", tc)

  # --- Stage 3: Stackable Patina / Weathering Primitives ---
  for idx, pc in patCalls:
    let pk = pc[0].strVal
    let pArgs = extractKwArgs(pc)
    let salt = uint32(idx * 73 + 211)
    let tag = "cm_p" & $idx & "_"
    case pk
    of "verdigris":
      validateAllowedKws(pk, pArgs, ["color", "strength", "age"], pc)
      let colRgb = splitVec3(kwOr(pArgs, "color", quote do: vec3(0.085'f32, 0.31'f32, 0.24'f32)))
      let stRaw = kwOr(pArgs, "strength", newLit(0.74'f32))
      let ageRaw = kwOr(pArgs, "age", newLit(0.84'f32))
      checkUnitBound("strength", stRaw); checkUnitBound("age", ageRaw)
      let stN = asScalar(stRaw); let ageN = asScalar(ageRaw)
      let vDripN = shifted("fbm2", 6.5'f32, 1.1'f32, 6.5'f32, salt)
      let vBlotchN = shifted("fbm2", 8.5'f32, 8.5'f32, 8.5'f32, salt + 19'u32)
      let drip = ident(tag & "vDrip"); let blotch = ident(tag & "vBlotch")
      let mask = ident(tag & "vMask"); let amt = ident(tag & "vAmt"); let tone = ident(tag & "vTone")
      surfStmts.addLet(tag & "vDrip", quote do: smoothstep(0.42'f32, 0.86'f32, `vDripN` * 0.5'f32 + 0.5'f32))
      surfStmts.addLet(tag & "vBlotch", quote do: `vBlotchN` * 0.5'f32 + 0.5'f32)
      surfStmts.addLet(tag & "vMask", quote do: saturate((`crS` * 0.92'f32 + `ctS` * 0.62'f32 + `upS` * 0.22'f32 * `blotch` + `drip` * 0.26'f32) * `stN` * (0.40'f32 + 0.55'f32 * `ageN`) - `ewS` * 0.72'f32))
      surfStmts.addLet(tag & "vAmt", quote do: smoothstep(0.32'f32, 0.84'f32, `mask`))
      surfStmts.addLet(tag & "vTone", quote do: 0.76'f32 + 0.36'f32 * `blotch`)
      let (cr, cg, cb) = (colRgb[0], colRgb[1], colRgb[2])
      surfStmts.addMixRgb(quote do: `cr` * `tone`, quote do: `cg` * `tone`, quote do: `cb` * `tone`, quote do: `amt` * 0.88'f32)
      surfStmts.addAsgn("metal", quote do: clamp(mix(metal, 0.06'f32, `amt`), 0.04'f32, 0.96'f32))
      surfStmts.addAsgn("roughness", quote do: clamp(mix(roughness, 0.88'f32, `amt`), 0.10'f32, 0.95'f32))
      surfStmts.addAsgn("coat", quote do: clamp(coat * (1.0'f32 - `amt` * 0.85'f32), 0.0'f32, 0.95'f32))

    of "cupriteTarnish":
      validateAllowedKws(pk, pArgs, ["color", "strength"], pc)
      let colRgb = splitVec3(kwOr(pArgs, "color", quote do: vec3(0.28'f32, 0.11'f32, 0.095'f32)))
      let stRaw = kwOr(pArgs, "strength", newLit(0.68'f32))
      checkUnitBound("strength", stRaw)
      let stN = asScalar(stRaw)
      let cTarn = ident(tag & "cTarn")
      surfStmts.addLet(tag & "cTarn", quote do: saturate((`crS` * 0.82'f32 + `ctS` * 0.76'f32) * `stN`))
      surfStmts.addMixRgb(colRgb[0], colRgb[1], colRgb[2], quote do: `cTarn` * 0.68'f32)
      surfStmts.addAsgn("roughness", quote do: clamp(roughness + `cTarn` * 0.32'f32, 0.10'f32, 0.92'f32))

    of "sulfurSoot":
      validateAllowedKws(pk, pArgs, ["strength"], pc)
      let stRaw = kwOr(pArgs, "strength", newLit(0.75'f32))
      checkUnitBound("strength", stRaw)
      let stN = asScalar(stRaw)
      let sDripN = shifted("fbm2", 3.8'f32, 0.42'f32, 3.8'f32, salt)
      let sDrip = ident(tag & "sDrip"); let sMask = ident(tag & "sMask"); let sAmt = ident(tag & "sAmt")
      surfStmts.addLet(tag & "sDrip", quote do: smoothstep(0.46'f32, 0.86'f32, `sDripN` * 0.5'f32 + 0.5'f32))
      surfStmts.addLet(tag & "sMask", quote do: saturate((`dnS` * 0.54'f32 + `crS` * 0.80'f32 + `ctS` * 0.72'f32 + `sDrip` * 0.28'f32) * `stN`))
      surfStmts.addLet(tag & "sAmt", quote do: clamp(pow(`sMask`, 1.15'f32) * 0.82'f32, 0.0'f32, 0.86'f32))
      surfStmts.addMixRgb(newLit(0.06'f32), newLit(0.056'f32), newLit(0.052'f32), sAmt)
      surfStmts.addAsgn("roughness", quote do: clamp(roughness + `sAmt` * 0.34'f32, 0.10'f32, 0.98'f32))
      surfStmts.addAsgn("coat", quote do: clamp(coat * (1.0'f32 - `sAmt` * 0.78'f32), 0.0'f32, 0.95'f32))

    of "lichenMoss":
      validateAllowedKws(pk, pArgs, ["color", "strength"], pc)
      let colRgb = splitVec3(kwOr(pArgs, "color", quote do: vec3(0.14'f32, 0.21'f32, 0.095'f32)))
      let stRaw = kwOr(pArgs, "strength", newLit(0.58'f32))
      checkUnitBound("strength", stRaw)
      let stN = asScalar(stRaw)
      let mPatchN = shifted("fbm2", 7.5'f32, 7.5'f32, 7.5'f32, salt)
      let mPatch = ident(tag & "mPatch"); let mHost = ident(tag & "mHost"); let mAmt = ident(tag & "mAmt"); let mTone = ident(tag & "mTone")
      surfStmts.addLet(tag & "mPatch", quote do: `mPatchN` * 0.5'f32 + 0.5'f32)
      surfStmts.addLet(tag & "mHost", quote do: saturate(`upS` * 0.85'f32 + `crS` * 0.90'f32 + `ctS` * 0.70'f32))
      surfStmts.addLet(tag & "mAmt", quote do: smoothstep(0.38'f32, 0.74'f32, `mPatch` * 0.85'f32 + `mHost` * 0.55'f32) * `mHost` * `stN`)
      surfStmts.addLet(tag & "mTone", quote do: 0.72'f32 + 0.45'f32 * `mPatch`)
      let (cr, cg, cb) = (colRgb[0], colRgb[1], colRgb[2])
      surfStmts.addMixRgb(quote do: `cr` * `mTone`, quote do: `cg` * `mTone`, quote do: `cb` * `mTone`, mAmt)
      surfStmts.addAsgn("roughness", quote do: clamp(mix(roughness, 0.95'f32, `mAmt`), 0.10'f32, 0.98'f32))
      surfStmts.addAsgn("coat", quote do: clamp(coat * (1.0'f32 - `mAmt` * 0.94'f32), 0.0'f32, 0.95'f32))
      surfStmts.addAsgn("metal", quote do: clamp(metal * (1.0'f32 - `mAmt` * 0.94'f32), 0.0'f32, 0.96'f32))

    of "glazeBreak":
      validateAllowedKws(pk, pArgs, ["glaze", "highlight", "breakEdge"], pc)
      let glRgb = splitVec3(kwOr(pArgs, "glaze", quote do: vec3(0.016'f32, 0.145'f32, 0.105'f32)))
      let hiRgb = splitVec3(kwOr(pArgs, "highlight", quote do: vec3(0.045'f32, 0.24'f32, 0.17'f32)))
      let brRaw = kwOr(pArgs, "breakEdge", newLit(0.80'f32))
      checkUnitBound("breakEdge", brRaw)
      let brN = asScalar(brRaw)
      let gWave = ident(tag & "gWave"); let rawSub = ident(tag & "rawSub")
      let poolT = ident(tag & "poolThick"); let midT = ident(tag & "midT"); let cov = ident(tag & "glazeCov")
      surfStmts.addLet(tag & "gWave", shifted("fbm2", 14.0'f32, 14.0'f32, 14.0'f32, salt))
      surfStmts.addLet(tag & "rawSub", quote do: smoothstep(0.36'f32, 0.82'f32, `ewS` * (0.72'f32 + 0.45'f32 * `brN`) + `gWave` * 0.12'f32))
      surfStmts.addLet(tag & "poolThick", quote do: saturate(`crS` * 0.85'f32 + `ctS` * 0.72'f32))
      surfStmts.addLet(tag & "midT", quote do: 0.25'f32 + 0.35'f32 * (`gWave` * 0.5'f32 + 0.5'f32))
      surfStmts.addLet(tag & "glazeCov", quote do: 1.0'f32 - `rawSub` * 0.90'f32)
      let (gr, gg, gb) = (glRgb[0], glRgb[1], glRgb[2])
      let (hr, hg, hb) = (hiRgb[0], hiRgb[1], hiRgb[2])
      surfStmts.addMixRgb(
        quote do: mix(mix(`gr`, `hr`, `midT`), `gr` * 0.28'f32, `poolT` * 0.82'f32),
        quote do: mix(mix(`gg`, `hg`, `midT`), `gg` * 0.28'f32, `poolT` * 0.82'f32),
        quote do: mix(mix(`gb`, `hb`, `midT`), `gb` * 0.28'f32, `poolT` * 0.82'f32),
        cov,
      )
      surfStmts.addAsgn("roughness", quote do: clamp(mix(roughness, 0.11'f32, `cov`), 0.07'f32, 0.94'f32))
      surfStmts.addAsgn("coat", quote do: clamp(mix(coat, 0.95'f32, `cov`), 0.04'f32, 0.96'f32))
      surfStmts.addAsgn("coatRoughness", quote do: clamp(mix(0.34'f32, 0.045'f32, `cov`), 0.03'f32, 0.45'f32))
      surfStmts.addAsgn("metal", quote do: clamp(metal * (1.0'f32 - `cov` * 0.95'f32), 0.0'f32, 0.96'f32))

    of "boleWear":
      validateAllowedKws(pk, pArgs, ["bole", "strength"], pc)
      let boRgb = splitVec3(kwOr(pArgs, "bole", quote do: vec3(0.32'f32, 0.11'f32, 0.06'f32)))
      let stRaw = kwOr(pArgs, "strength", newLit(0.45'f32))
      checkUnitBound("strength", stRaw)
      let stN = asScalar(stRaw)
      let bRubN = shifted("fbm2", 18.0'f32, 18.0'f32, 18.0'f32, salt)
      let bRub = ident(tag & "bRub"); let bMask = ident(tag & "bMask")
      surfStmts.addLet(tag & "bRub", quote do: `bRubN` * 0.5'f32 + 0.5'f32)
      surfStmts.addLet(tag & "bMask", quote do: smoothstep(0.62'f32, 0.94'f32, `ewS` * (0.75'f32 + 0.35'f32 * `bRub`)) * `stN`)
      surfStmts.addMixRgb(boRgb[0], boRgb[1], boRgb[2], bMask)
      surfStmts.addAsgn("metal", quote do: clamp(metal * (1.0'f32 - `bMask` * 0.85'f32), 0.0'f32, 0.96'f32))
      surfStmts.addAsgn("roughness", quote do: clamp(mix(roughness, 0.72'f32, `bMask`), 0.10'f32, 0.92'f32))

    of "beeswaxCrevice":
      validateAllowedKws(pk, pArgs, ["strength", "highlight"], pc)
      let stRaw = kwOr(pArgs, "strength", newLit(0.74'f32))
      let hiRgb = splitVec3(kwOr(pArgs, "highlight", quote do: vec3(0.24'f32, 0.11'f32, 0.042'f32)))
      checkUnitBound("strength", stRaw)
      let stN = asScalar(stRaw)
      let wax = ident(tag & "wax")
      surfStmts.addMixRgb(hiRgb[0], hiRgb[1], hiRgb[2], quote do: `ewS` * 0.44'f32)
      surfStmts.addLet(tag & "wax", quote do: saturate(`crS` * 0.82'f32 + `ctS` * 0.76'f32) * `stN`)
      surfStmts.addScaleRgb(quote do: 1.0'f32 - `wax` * 0.74'f32)
      surfStmts.addAsgn("roughness", quote do: clamp(roughness + `wax` * 0.36'f32 - `ewS` * 0.07'f32, 0.14'f32, 0.84'f32))
      surfStmts.addAsgn("coat", quote do: clamp(coat * (1.0'f32 - `wax` * 0.75'f32), 0.04'f32, 0.80'f32))

    of "pullupCrease":
      validateAllowedKws(pk, pArgs, ["dark", "strength"], pc)
      let dkRgb = splitVec3(kwOr(pArgs, "dark", quote do: vec3(0.018'f32, 0.005'f32, 0.004'f32)))
      let stRaw = kwOr(pArgs, "strength", newLit(0.82'f32))
      checkUnitBound("strength", stRaw)
      let stN = asScalar(stRaw)
      let fold = ident(tag & "fold")
      surfStmts.addLet(tag & "fold", quote do: saturate(`crS` * 0.85'f32 + `ctS` * 0.80'f32) * `stN`)
      surfStmts.addMixRgb(dkRgb[0], dkRgb[1], dkRgb[2], fold)
      surfStmts.addAsgn("roughness", quote do: clamp(roughness + `fold` * 0.42'f32, 0.14'f32, 0.86'f32))
      surfStmts.addAsgn("coat", quote do: clamp(coat * (1.0'f32 - `fold` * 0.78'f32), 0.04'f32, 0.48'f32))

    of "sandDust":
      validateAllowedKws(pk, pArgs, ["color", "strength"], pc)
      let colRgb = splitVec3(kwOr(pArgs, "color", quote do: vec3(0.64'f32, 0.42'f32, 0.22'f32)))
      let stRaw = kwOr(pArgs, "strength", newLit(0.72'f32))
      checkUnitBound("strength", stRaw)
      let stN = asScalar(stRaw)
      let dCloudN = shifted("fbm2", 16.0'f32, 16.0'f32, 16.0'f32, salt)
      let dCloud = ident(tag & "dCloud"); let dTrap = ident(tag & "dTrap")
      let dAmt = ident(tag & "dAmt"); let dTone = ident(tag & "dTone")
      surfStmts.addLet(tag & "dCloud", quote do: `dCloudN` * 0.5'f32 + 0.5'f32)
      surfStmts.addLet(tag & "dTrap", quote do: saturate(`crS` * 0.92'f32 + `ctS` * 0.86'f32 + `upS` * 0.36'f32 * `dCloud` - `ewS` * 0.65'f32))
      surfStmts.addLet(tag & "dAmt", quote do: smoothstep(0.24'f32, 0.82'f32, `dTrap`) * `stN`)
      surfStmts.addLet(tag & "dTone", quote do: 0.82'f32 + 0.30'f32 * `dCloud`)
      let (cr, cg, cb) = (colRgb[0], colRgb[1], colRgb[2])
      surfStmts.addMixRgb(quote do: `cr` * `dTone`, quote do: `cg` * `dTone`, quote do: `cb` * `dTone`, quote do: `dAmt` * 0.86'f32)
      surfStmts.addAsgn("metal", quote do: clamp(metal * (1.0'f32 - `dAmt` * 0.92'f32), 0.0'f32, 0.96'f32))
      surfStmts.addAsgn("roughness", quote do: clamp(mix(roughness, 0.92'f32, `dAmt`), 0.10'f32, 0.96'f32))
      surfStmts.addAsgn("coat", quote do: clamp(coat * (1.0'f32 - `dAmt` * 0.88'f32), 0.0'f32, 0.95'f32))

    of "ironRust":
      validateAllowedKws(pk, pArgs, ["color", "strength"], pc)
      let colRgb = splitVec3(kwOr(pArgs, "color", quote do: vec3(0.24'f32, 0.082'f32, 0.032'f32)))
      let stRaw = kwOr(pArgs, "strength", newLit(0.62'f32))
      checkUnitBound("strength", stRaw)
      let stN = asScalar(stRaw)
      let rPatchN = shifted("fbm2", 14.0'f32, 14.0'f32, 14.0'f32, salt)
      let rFlakeN = shifted("fbm2", 36.0'f32, 36.0'f32, 36.0'f32, salt + 41'u32)
      let rPatch = ident(tag & "rPatch"); let rFlake = ident(tag & "rFlake")
      let rMask = ident(tag & "rMask"); let rAmt = ident(tag & "rAmt"); let rFlkT = ident(tag & "rFlkT")
      surfStmts.addLet(tag & "rPatch", quote do: `rPatchN` * 0.5'f32 + 0.5'f32)
      surfStmts.addLet(tag & "rFlake", quote do: `rFlakeN` * 0.5'f32 + 0.5'f32)
      surfStmts.addLet(tag & "rMask", quote do: saturate((`crS` * 0.80'f32 + `ctS` * 0.72'f32 + `rPatch` * 0.55'f32 - `ewS` * 0.42'f32) * `stN`))
      surfStmts.addLet(tag & "rAmt", quote do: smoothstep(0.30'f32, 0.78'f32, `rMask`))
      surfStmts.addLet(tag & "rFlkT", quote do: `rFlake` * 0.65'f32)
      let (cr, cg, cb) = (colRgb[0], colRgb[1], colRgb[2])
      surfStmts.addMixRgb(
        quote do: mix(`cr`, 0.36'f32, `rFlkT`),
        quote do: mix(`cg`, 0.135'f32, `rFlkT`),
        quote do: mix(`cb`, 0.042'f32, `rFlkT`),
        quote do: `rAmt` * 0.88'f32,
      )
      surfStmts.addAsgn("metal", quote do: clamp(mix(metal, 0.08'f32, `rAmt`), 0.04'f32, 0.96'f32))
      surfStmts.addAsgn("roughness", quote do: clamp(mix(roughness, 0.93'f32, `rAmt`), 0.12'f32, 0.97'f32))
      surfStmts.addAsgn("coat", quote do: clamp(coat * (1.0'f32 - `rAmt` * 0.90'f32), 0.0'f32, 0.95'f32))
    else:
      error("Unknown patina primitive `" & pk & "`", pc)

  # Assemble final `material` block backed by `paired:` (`dualSurface`) for CPU + GPU parity!
  var matBody = newStmtList()
  if isStationary:
    matBody.add ident("stationary")
  var flatBase = newStmtList()
  for ch in baseBlock:
    if ch.kind == nnkAsgn:
      flatBase.add newTree(nnkAsgn, ident(ch[0].strVal), ch[1])
    else:
      flatBase.add ch
  var pairedStmts = newStmtList()
  addFlatStmts(pairedStmts, fieldStmts)
  if reliefTerms.len > 0:
    var sumExpr = reliefTerms[0]
    for i in 1..<reliefTerms.len:
      sumExpr = infix(sumExpr, "+", reliefTerms[i])
    pairedStmts.addAsgn("relief", sumExpr)
  addFlatStmts(pairedStmts, surfStmts)
  matBody.add newTree(nnkCall, ident("base"), flatBase)
  matBody.add newTree(nnkCall, ident("paired"), pairedStmts)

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
