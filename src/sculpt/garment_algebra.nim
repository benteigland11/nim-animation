## Parametric Garment Algebra, `fabricCraft` & `garmentStyle` DSLs, and Auto-Exposed Anatomical Skin (`sculpt/garment_algebra`).
##
## Unlocks ANY clothing category (dri-fit athletic tees & running shorts, sleeveless gym
## muscle tanks / racerbacks, swimwear, flowing pleated dresses & evening gowns) on top of
## the live XPBD physics-simulated walking human system in ~10 lines of declarative Nim!
##
## Three orthogonal, composable axes:
##   1. **`fabricCraft` Macro & Rest-Space Textile Shaders:**
##      Couples real mechanical XPBD cloth physics (`Swatch` + `TrouserPattern`) with
##      rest-space (`p.varying`) tangent-frame physical micro-structure shaders:
##      - Birdseye micro-perforated Dri-Fit performance mesh (`kkMicroMesh`)
##      - 2x2 vertical ribbed athletic jersey (`kkRibKnit`)
##      - Taut wet-sheen compression spandex (`kkSmoothCompression`)
##      - Liquid anisotropic silk charmeuse (`kkSatinWeave`)
##      - Soft slub cotton jersey (`kkJerseyKnit`)
##   2. **`garmentStyle` Macro & Parametric Cut Algebra (`modeling-garment-pattern-nim`):**
##      Declaratively specifies `neckline`, `sleeves`, `hem`, `skirtFlare`, `pleats`,
##      `pleatDepth`, `lower`, `upperFabric`, `lowerFabric`, `skirtFabric`, `trimFinish`,
##      and `shoeFinish` with compile-time validation.
##   3. **Iso-Contour Cloth Clipping + 3D Bound Piping + Dynamic Leg-Cleared Skirts +
##      Auto-Exposed Anatomical Skin (`applyGarmentStyle`):**
##      - Clips live XPBD `coat`, `sleeve-1`/`sleeve1`, and `trouser0`/`trouser1` meshes
##        along exact mathematical `d = 0` iso-contours (zero jagged stair-steps!),
##        preserving rest-space `varying` coordinates so patterns never swim.
##      - Sweeps 3D bound hem / neckline / armhole piping beads along every clipped cut edge.
##      - Generates live waist-anchored pleated skirts/gowns (`generateSkirtGrid`) with
##        per-vertex thigh/knee/shin capsule clearance so walking legs billow the skirt
##        realistically without ever poking through.
##      - Emits the full welded anatomical `bodySurface(..., throat)` skin underneath and
##        blends the head neck seam via `studyHead`, exposing shoulders, deltoids, arms,
##        collarbones, thighs, and calves seamlessly!
import std/[macros, math, sets, strutils, tables]
import ./[api, forms, surface, tailoring, costume, wardroberack, couture, procession,
          anatomyview, ornament_ops, craft_materials]
import ../../cg/modeling_garment_pattern_nim/src/garment_pattern_lib

export couture, garment_pattern_lib

type
  FiberKind* = enum
    fkPolyDriFit       ## Lightweight moisture-wicking polyester performance fabric.
    fkNylonSpandex     ## High-stretch taut compression swimwear / activewear elastane.
    fkCottonJersey     ## Soft breathable combed cotton jersey / gym knit.
    fkSilkCharmeuse    ## Fluid bias-drape mulberry silk charmeuse for dresses & gowns.
    fkCrushedVelvet    ## Heavy plush silk-pile velvet.
    fkWoolWorsted      ## Tailored structured worsted wool.
    fkLinenWeave       ## Crisp airy summer linen.

  KnitPatternKind* = enum
    kkMicroMesh        ## Hexagonal birdseye Dri-Fit performance micro-perforations.
    kkRibKnit          ## Fine vertical 2x2 athletic rib-knit channels.
    kkSmoothCompression ## Ultra-fine taut spandex / swimwear compression knit.
    kkSatinWeave       ## Anisotropic liquid-luster silk satin weave.
    kkJerseyKnit       ## Organic combed cotton jersey slub weave.

  FabricFinishKind* = enum
    fsMatteAthletic    ## Low-glare matte technical athletic surface.
    fsWetSwimSheen     ## Sleek high-stretch swimwear clearcoat sheen.
    fsIridescentSilk   ## Luminous grazing silk-satin anisotropy.
    fsSoftNatural      ## Natural soft matte fiber sheen.

  GarmentStyleSpec* = object
    name*: string
    cut*: GarmentCutSpec
    fit*: FitProfile
    upperFabric*: CoutureFabric
    lowerFabric*: CoutureFabric
    skirtFabric*: CoutureFabric
    trimFinish*: Finish
    shoeStyle*: ShoeStyle
    shoeFinish*: Finish
    soleFinish*: Finish
    sockFinish*: Finish
    showSocks*: bool
    exposeSkin*: bool
    hemPipingRadiusMm*: float32

# ---------------------------------------------------------------------------
# 1. Rest-Space Tangent-Frame Physical Fabric Shaders (Athletic, Swim, Silk)
# ---------------------------------------------------------------------------
func restCoord(p: ShadingPoint): Vec3 {.inline, raises: [].} =
  let v = p.varying
  if abs(v[0]) + abs(v[1]) + abs(v[2]) > 1e-5'f32: v
  else: p.local.rawVec3

func applyMicroBump(p: ShadingPoint, s: var SurfaceResponse,
                    h0, hU, hV, stepM, strength: float32) {.inline, raises: [].} =
  let n = p.normal.rawVec3
  let fr = tangentFrame(n)
  let dT = (hU - h0) / stepM
  let dB = (hV - h0) / stepM
  s.normal = Normal[World](perturbNormal(n, fr.t, fr.b, dT, dB, strength))

func driFitMeshHeight(q: Vec3): tuple[pore, rib: float32] {.inline, raises: [].} =
  ## Crisp hexagonal birdseye Dri-Fit performance mesh (~2.8 mm micro-perforations + interlock knit).
  let u = (q[0] + q[2] * 0.68'f32) * 355.0'f32
  let v = q[1] * 355.0'f32
  let gA = cos(u * TwoPi) * cos(v * TwoPi)
  let gB = cos((u + 0.5'f32) * TwoPi) * cos((v + 0.5'f32) * TwoPi)
  let hexCell = max(gA, gB)
  let pore = smoothstep(0.36'f32, 0.84'f32, hexCell)
  let rib = sin((q[0] + q[2] * 0.68'f32) * 2400.0'f32) * 0.5'f32 + 0.5'f32
  (pore, rib)

func driFitMicroMeshShader*(p: ShadingPoint, s: var SurfaceResponse) {.nimcall, gcsafe, raises: [].} =
  let q = restCoord(p)
  let eps = 0.00040'f32
  let m0 = driFitMeshHeight(q)
  let mU = driFitMeshHeight(q + vec3(eps, 0'f32, 0'f32))
  let mV = driFitMeshHeight(q + vec3(0'f32, eps, 0'f32))
  let graze = pow(1.0'f32 - saturate(p.facing), 2.1'f32)
  # Distinct moisture-wicking birdseye mesh pores + subtle athletic side ventilation panel
  let sideD = min(abs(p.u - 0.25'f32), abs(p.u - 0.75'f32))
  let sideVent = 1.0'f32 - smoothstep(0.045'f32, 0.068'f32, sideD)
  let poreDepth = 0.44'f32 + 0.22'f32 * sideVent
  let poreShade = 1.0'f32 - poreDepth * m0.pore
  let sheenLift = vec3(0.055, 0.078, 0.115) * graze * (1.0'f32 - 0.5'f32 * m0.pore)
  s.dye = s.dye * (1.0'f32 - 0.24'f32 * sideVent) * poreShade * (0.92'f32 + 0.12'f32 * m0.rib) + sheenLift
  s.roughness = clamp(0.56'f32 + 0.24'f32 * m0.pore - 0.12'f32 * graze, 0.34'f32, 0.88'f32)
  s.sheen = 0.48'f32 * (1.0'f32 - 0.35'f32 * m0.pore)
  applyMicroBump(p, s,
    -m0.pore * 0.00052'f32 + m0.rib * 0.00010'f32,
    -mU.pore * 0.00052'f32 + mU.rib * 0.00010'f32,
    -mV.pore * 0.00052'f32 + mV.rib * 0.00010'f32, eps, 1.30'f32)

func ribKnitHeight(q: Vec3, uGarment: float32): tuple[wale, course: float32] {.inline, raises: [].} =
  ## Crisp 2x2 vertical athletic rib-knit channels (~3.0 mm pitch) + fine horizontal yarn loops.
  let wale = 0.5'f32 + 0.5'f32 * cos(uGarment * TwoPi * 175.0'f32 + sin(q[1] * 28.0'f32) * 0.25'f32)
  let course = 0.5'f32 + 0.5'f32 * cos(q[1] * 2400.0'f32)
  (wale, course)

func ribKnitJerseyShader*(p: ShadingPoint, s: var SurfaceResponse) {.nimcall, gcsafe, raises: [].} =
  let q = restCoord(p)
  let eps = 0.00038'f32
  let r0 = ribKnitHeight(q, p.u)
  let rU = ribKnitHeight(q + vec3(eps, 0'f32, 0'f32), p.u + 0.00045'f32)
  let rV = ribKnitHeight(q + vec3(0'f32, eps, 0'f32), p.u)
  let heather = fbm3(q * 260.0'f32, 2, seed = 733'u32) * 0.5'f32 + 0.5'f32
  let graze = pow(1.0'f32 - saturate(p.facing), 2.35'f32)
  let channelShade = 0.72'f32 + 0.34'f32 * r0.wale
  s.dye = s.dye * channelShade * (0.88'f32 + 0.24'f32 * heather) +
          (s.dye * 0.55'f32 + vec3(0.032, 0.034, 0.038)) * graze
  s.roughness = clamp(0.86'f32 - 0.14'f32 * r0.wale - 0.10'f32 * graze, 0.54'f32, 0.96'f32)
  s.sheen = 0.62'f32
  applyMicroBump(p, s,
    r0.wale * 0.00046'f32 + r0.course * 0.00009'f32,
    rU.wale * 0.00046'f32 + rU.course * 0.00009'f32,
    rV.wale * 0.00046'f32 + rV.course * 0.00009'f32, eps, 1.20'f32)

func spandexSwimShader*(p: ShadingPoint, s: var SurfaceResponse) {.nimcall, gcsafe, raises: [].} =
  ## High-stretch nylon-elastane swimwear: ultra-fine taut knit + sleek wet-sheen clearcoat!
  let q = restCoord(p)
  let eps = 0.00032'f32
  let w0 = sin((q[0] + q[2] * 0.65'f32) * 3400.0'f32) * cos(q[1] * 3400.0'f32)
  let wU = sin((q[0] + eps + q[2] * 0.65'f32) * 3400.0'f32) * cos(q[1] * 3400.0'f32)
  let wV = sin((q[0] + q[2] * 0.65'f32) * 3400.0'f32) * cos((q[1] + eps) * 3400.0'f32)
  let graze = pow(1.0'f32 - saturate(p.facing), 1.85'f32)
  # Subtle sporty side-panel racing stripe along outer seam (u ~ 0.25 and 0.75 on shorts/singlet)
  let sideD = min(abs(p.u - 0.25'f32), abs(p.u - 0.75'f32))
  let stripe = 1.0'f32 - smoothstep(0.016'f32, 0.022'f32, sideD)
  var c = s.dye * (0.86'f32 + 0.24'f32 * graze + 0.04'f32 * w0)
  c = lerp(c, vec3(0.76, 0.78, 0.80) * (0.78'f32 + 0.22'f32 * graze), stripe * 0.85'f32)
  s.dye = c
  s.roughness = clamp(0.28'f32 - 0.10'f32 * graze + 0.04'f32 * stripe, 0.14'f32, 0.48'f32)
  s.coat = 0.52'f32
  s.coatRoughness = 0.18'f32
  s.sheen = 0.68'f32
  applyMicroBump(p, s, w0 * 0.00010'f32, wU * 0.00010'f32, wV * 0.00010'f32, eps, 0.65'f32)

func silkCharmeuseShader*(p: ShadingPoint, s: var SurfaceResponse) {.nimcall, gcsafe, raises: [].} =
  ## Woven mulberry silk charmeuse: deep jewel-tone troughs + luminous soft anisotropic sheen
  ## (authentic woven textile highlight, never glossy plastic/vinyl!).
  let q = restCoord(p)
  let eps = 0.00032'f32
  let warp0 = sin((q[0] + q[2] * 0.55'f32) * 3400.0'f32) * 0.55'f32 + sin(q[1] * 2100.0'f32) * 0.45'f32
  let warpU = sin((q[0] + eps + q[2] * 0.55'f32) * 3400.0'f32) * 0.55'f32 + sin(q[1] * 2100.0'f32) * 0.45'f32
  let warpV = sin((q[0] + q[2] * 0.55'f32) * 3400.0'f32) * 0.55'f32 + sin((q[1] + eps) * 2100.0'f32) * 0.45'f32
  let slub = fbm3(q * 55.0'f32, 2, seed = 919'u32) * 0.5'f32 + 0.5'f32
  let graze = pow(1.0'f32 - saturate(p.facing), 1.85'f32)
  # Deep rich emerald shadow core, woven pearlescent silk sheen on fold crests
  let core = s.dye * (0.56'f32 + 0.30'f32 * slub)
  let crest = vec3(
    min(1.0'f32, s.dye[0] * 2.6'f32 + 0.025'f32),
    min(1.0'f32, s.dye[1] * 3.0'f32 + 0.062'f32),
    min(1.0'f32, s.dye[2] * 2.7'f32 + 0.040'f32)
  )
  s.dye = lerp(core, crest, saturate(graze * 0.98'f32)) * (0.94'f32 + 0.09'f32 * warp0)
  s.roughness = clamp(0.42'f32 - 0.14'f32 * graze + 0.06'f32 * (1.0'f32 - slub), 0.24'f32, 0.58'f32)
  s.coat = 0.08'f32
  s.coatRoughness = 0.34'f32
  s.sheen = 0.96'f32
  applyMicroBump(p, s, warp0 * 0.00018'f32, warpU * 0.00018'f32, warpV * 0.00018'f32, eps, 0.92'f32)

func cottonJerseyShader*(p: ShadingPoint, s: var SurfaceResponse) {.nimcall, gcsafe, raises: [].} =
  ## Soft breathable cotton jersey / technical ripstop weave with matte tactile fiber depth.
  let q = restCoord(p)
  let eps = 0.00040'f32
  let g0 = cos((q[0] + q[2] * 0.6'f32) * 1850.0'f32) * cos(q[1] * 1850.0'f32)
  let gU = cos((q[0] + eps + q[2] * 0.6'f32) * 1850.0'f32) * cos(q[1] * 1850.0'f32)
  let gV = cos((q[0] + q[2] * 0.6'f32) * 1850.0'f32) * cos((q[1] + eps) * 1850.0'f32)
  let slub = fbm3(q * 220.0'f32, 2, seed = 523'u32) * 0.5'f32 + 0.5'f32
  let graze = pow(1.0'f32 - saturate(p.facing), 2.4'f32)
  s.dye = s.dye * (0.90'f32 + 0.14'f32 * slub + 0.06'f32 * g0) + vec3(0.025, 0.027, 0.030) * graze
  s.roughness = clamp(0.82'f32 - 0.10'f32 * graze, 0.60'f32, 0.94'f32)
  s.sheen = 0.45'f32
  applyMicroBump(p, s, g0 * 0.00018'f32, gU * 0.00018'f32, gV * 0.00018'f32, eps, 0.85'f32)

# ---------------------------------------------------------------------------
# 2. Orthogonal `buildCraftedFabric` + Declarative `fabricCraft` Macro
# ---------------------------------------------------------------------------
func buildCraftedFabric*(name: string, color: Vec3, fiber: FiberKind,
                         knit: KnitPatternKind, finishKind: FabricFinishKind,
                         weight = -1.0'f32, flex = -1.0'f32, stretch = -1.0'f32,
                         easeMm = -1.0'f32): CoutureFabric =
  ## Lowers orthogonal `(fiber, knit, finishKind)` parameters into a live physics-coupled
  ## `CoutureFabric` (XPBD `Swatch` + `TrouserPattern` + rest-space tangent-frame shader).
  var defWeight, defFlex, defStretch, defGrip, defEase, defMass, defBend: float32
  case fiber
  of fkPolyDriFit:
    defWeight = 0.58'f32; defFlex = 1.42'f32; defStretch = 1.12'f32; defGrip = 0.72'f32
    defEase = 12.0'f32; defMass = 0.32'f32; defBend = 0.0035'f32
  of fkNylonSpandex:
    defWeight = 0.64'f32; defFlex = 1.55'f32; defStretch = 1.38'f32; defGrip = 0.68'f32
    defEase = 5.0'f32; defMass = 0.28'f32; defBend = 0.0028'f32
  of fkCottonJersey:
    defWeight = 0.78'f32; defFlex = 1.24'f32; defStretch = 1.05'f32; defGrip = 0.96'f32
    defEase = 11.0'f32; defMass = 0.40'f32; defBend = 0.0052'f32
  of fkSilkCharmeuse:
    defWeight = 0.52'f32; defFlex = 1.65'f32; defStretch = 0.92'f32; defGrip = 0.58'f32
    defEase = 14.0'f32; defMass = 0.26'f32; defBend = 0.0022'f32
  of fkCrushedVelvet:
    defWeight = 1.44'f32; defFlex = 0.76'f32; defStretch = 0.88'f32; defGrip = 1.26'f32
    defEase = 16.0'f32; defMass = 0.62'f32; defBend = 0.0090'f32
  of fkWoolWorsted:
    defWeight = 1.12'f32; defFlex = 0.84'f32; defStretch = 0.72'f32; defGrip = 1.08'f32
    defEase = 15.0'f32; defMass = 0.54'f32; defBend = 0.0068'f32
  of fkLinenWeave:
    defWeight = 0.86'f32; defFlex = 1.06'f32; defStretch = 0.78'f32; defGrip = 0.94'f32
    defEase = 16.0'f32; defMass = 0.44'f32; defBend = 0.0055'f32

  let w = if weight > 0.0'f32: weight else: defWeight
  let fl = if flex > 0.0'f32: flex else: defFlex
  let st = if stretch > 0.0'f32: stretch else: defStretch
  let ea = if easeMm >= 0.0'f32: easeMm else: defEase

  let (baseRough, baseSheen, baseCoat) = case finishKind
    of fsMatteAthletic: (0.58'f32, 0.42'f32, 0.0'f32)
    of fsWetSwimSheen: (0.24'f32, 0.68'f32, 0.50'f32)
    of fsIridescentSilk: (0.22'f32, 0.94'f32, 0.36'f32)
    of fsSoftNatural: (0.82'f32, 0.46'f32, 0.0'f32)

  let sh = case knit
    of kkMicroMesh: driFitMicroMeshShader
    of kkRibKnit: ribKnitJerseyShader
    of kkSmoothCompression: spandexSwimShader
    of kkSatinWeave: silkCharmeuseShader
    of kkJerseyKnit: cottonJerseyShader

  CoutureFabric(
    name: name,
    swatch: suiting(color, SuitWeave.plain, weight = w, flex = fl,
                    roughness = baseRough, sheen = baseSheen, stretch = st, grip = defGrip),
    legPattern: trouserPattern(easeMm = ea, massKg = defMass, stretch = 0.000035'f32, bend = defBend),
    finish: enamel(color, 0'f32, baseRough, coat = baseCoat, sheen = baseSheen).coated(shader = sh)
  )

macro fabricCraft*(name: untyped, body: untyped): untyped =
  ## Compile-time validated declarative textile DSL. Emits `func <name>*(): CoutureFabric`.
  ##
  ## Supported directives:
  ##   `color = vec3(...)`, `fiber = fkPolyDriFit`, `knit = kkMicroMesh`,
  ##   `finish = fsMatteAthletic`, `weight = 0.58`, `flex = 1.42`,
  ##   `stretch = 1.12`, `easeMm = 10.0`
  if name.kind != nnkIdent:
    error("fabricCraft expects an identifier name", name)
  if body.kind != nnkStmtList:
    error("fabricCraft expects a statement block", body)

  var seen = initHashSet[string]()
  var colorExpr: NimNode = newCall(ident("vec3"), newLit(0.08'f32), newLit(0.14'f32), newLit(0.28'f32))
  var fiberExpr: NimNode = ident("fkPolyDriFit")
  var knitExpr: NimNode = ident("kkMicroMesh")
  var finishExpr: NimNode = ident("fsMatteAthletic")
  var weightExpr: NimNode = newLit(-1.0'f32)
  var flexExpr: NimNode = newLit(-1.0'f32)
  var stretchExpr: NimNode = newLit(-1.0'f32)
  var easeExpr: NimNode = newLit(-1.0'f32)

  for stmt in body:
    if stmt.kind == nnkCommentStmt: continue
    if stmt.kind != nnkAsgn or stmt[0].kind != nnkIdent:
      error("fabricCraft expects `field = value` assignments", stmt)
    let key = stmt[0].strVal
    if key in seen:
      error("Duplicate fabricCraft directive: " & key, stmt[0])
    seen.incl key
    let val = stmt[1]
    case key
    of "color": colorExpr = val
    of "fiber": fiberExpr = val
    of "knit": knitExpr = val
    of "finish": finishExpr = val
    of "weight":
      if val.kind in {nnkFloatLit, nnkFloat32Lit, nnkIntLit} and val.floatVal <= 0.0:
        error("fabricCraft `weight` must be positive", val)
      if val.kind == nnkPrefix and val[0].strVal == "-":
        error("fabricCraft `weight` must be positive", val)
      weightExpr = val
    of "flex":
      if val.kind == nnkPrefix and val[0].strVal == "-":
        error("fabricCraft `flex` must be positive", val)
      flexExpr = val
    of "stretch":
      if val.kind == nnkPrefix and val[0].strVal == "-":
        error("fabricCraft `stretch` must be positive", val)
      stretchExpr = val
    of "easeMm":
      if val.kind == nnkPrefix and val[0].strVal == "-":
        error("fabricCraft `easeMm` cannot be negative", val)
      easeExpr = val
    else:
      error("Unknown fabricCraft directive '" & key &
            "'. Expected: color, fiber, knit, finish, weight, flex, stretch, easeMm", stmt[0])

  let nameStr = newLit(name.strVal)
  let fnName = postfix(name, "*")
  result = quote do:
    func `fnName`(): CoutureFabric =
      buildCraftedFabric(`nameStr`, `colorExpr`, `fiberExpr`, `knitExpr`, `finishExpr`,
                         weight = float32(`weightExpr`), flex = float32(`flexExpr`),
                         stretch = float32(`stretchExpr`), easeMm = float32(`easeExpr`))

# Built-in Physics-Coupled Modern / Athletic / Swimwear / Evening Fabrics
fabricCraft cobaltDriFitMesh:
  color = vec3(0.022, 0.140, 0.440)
  fiber = fkPolyDriFit
  knit = kkMicroMesh
  finish = fsMatteAthletic
  weight = 0.56
  flex = 1.48

fabricCraft obsidianTechShort:
  color = vec3(0.018, 0.021, 0.028)
  fiber = fkPolyDriFit
  knit = kkJerseyKnit
  finish = fsMatteAthletic
  easeMm = 14.0

fabricCraft charcoalRibbedJersey:
  color = vec3(0.115, 0.122, 0.135)
  fiber = fkCottonJersey
  knit = kkRibKnit
  finish = fsSoftNatural
  weight = 0.72
  flex = 1.30

fabricCraft rivieraNavySpandex:
  color = vec3(0.012, 0.056, 0.165)
  fiber = fkNylonSpandex
  knit = kkSmoothCompression
  finish = fsWetSwimSheen
  weight = 0.62
  flex = 1.56
  easeMm = 6.0

fabricCraft emeraldSilkCharmeuse:
  color = vec3(0.008, 0.118, 0.072)
  fiber = fkSilkCharmeuse
  knit = kkSatinWeave
  finish = fsIridescentSilk
  weight = 0.50
  flex = 1.68

fabricCraft burgundySilkCharmeuse:
  color = vec3(0.165, 0.014, 0.028)
  fiber = fkSilkCharmeuse
  knit = kkSatinWeave
  finish = fsIridescentSilk
  weight = 0.50
  flex = 1.68

# ---------------------------------------------------------------------------
# 3. Declarative `garmentStyle` Macro & Built-in Category Presets
# ---------------------------------------------------------------------------
func defaultGarmentStyleSpec*(name = "customGarment"): GarmentStyleSpec =
  let baseFab = cobaltDriFitMesh()
  let shortFab = obsidianTechShort()
  GarmentStyleSpec(
    name: name,
    cut: GarmentCutSpec(
      neckline: nkCrew,
      sleeves: slShortTee,
      hem: hmHip,
      lower: lcAthleticShort,
      skirtFlareM: 0.24'f32,
      pleatCount: 16,
      pleatDepthM: 0.020'f32
    ),
    fit: fitProfile(chest = 12, waist = 13, hem = 13, front = 11, blade = 13, shortenFront = 4,
                    sleeve = 5, crown = 2.86, underarm = 5.77, scye = 0.71, roll = 4),
    upperFabric: baseFab,
    lowerFabric: shortFab,
    skirtFabric: baseFab,
    trimFinish: enamel(vec3(0.76, 0.78, 0.80), 0'f32, 0.62'f32, sheen = 0.35'f32),
    shoeStyle: ShoeStyle.trainer,
    shoeFinish: enamel(vec3(0.78, 0.80, 0.82), 0'f32, 0.52'f32, sheen = 0.20'f32),
    soleFinish: enamel(vec3(0.84, 0.85, 0.86), 0'f32, 0.68'f32),
    sockFinish: enamel(vec3(0.80, 0.81, 0.82), 0'f32, 0.88'f32),
    showSocks: true,
    exposeSkin: true,
    hemPipingRadiusMm: 2.0'f32
  )

func toOutfit*(spec: GarmentStyleSpec): Outfit =
  ## Compiles a `GarmentStyleSpec` into a live XPBD `Outfit` using `CoatCut.pullover`
  ## PLUS the engine's native `SleeveLength`, `LegLength`, and `ShoeStyle` so short sleeves,
  ## shorts, laced trainers, exposed arms/legs, and `bareWrist` hands are solved natively!
  let sLen = case spec.cut.sleeves
    of slFull: SleeveLength.full
    of slThreeQuarter: SleeveLength.threeQuarter
    of slCap, slShortTee, slNone, slRacerTank: SleeveLength.short
  let lLen = case spec.cut.lower
    of lcTrouser, lcCompressionLegging: LegLength.full
    of lcAthleticShort: LegLength.bermuda
    of lcSwimTrunk, lcSwimBrief, lcNone: LegLength.midThigh
  let basePat = patterns[CoatCut.pullover].withSleeveLength(sLen)
  let legPat = spec.lowerFabric.legPattern.hemmed(lLen)
  assemble(
    upperPiece(garment(CoatCut.pullover, basePat, spec.upperFabric.swatch, ShoulderSupport.basic),
               spec.fit, spec.upperFabric.swatch, GarmentDetail.standard),
    trouserPiece(legPat, spec.lowerFabric.finish.base),
    shoePair(spec.shoeFinish.base, spec.shoeFinish.roughness, style = spec.shoeStyle)
  )

macro garmentStyle*(name: untyped, body: untyped): untyped =
  ## Compile-time validated declarative garment topology + fabric DSL.
  ## Emits `func <name>*(): GarmentStyleSpec`.
  ##
  ## Supported directives:
  ##   `neckline`, `sleeves`, `hem`, `lower`, `neckDepth`, `armholeDepth`,
  ##   `skirtLength`, `skirtFlare`, `pleats`, `pleatDepth`, `fit`,
  ##   `upperFabric`, `lowerFabric`, `skirtFabric`, `trimFinish`,
  ##   `shoeFinish`, `soleFinish`, `sockFinish`, `showSocks`, `exposeSkin`,
  ##   `hemPipingMm`
  if name.kind != nnkIdent:
    error("garmentStyle expects an identifier name", name)
  if body.kind != nnkStmtList:
    error("garmentStyle expects a statement block", body)

  let specSym = genSym(nskVar, "gSpec")
  var stmts = newStmtList()
  let nameStr = newLit(name.strVal)
  stmts.add quote do:
    var `specSym` = defaultGarmentStyleSpec(`nameStr`)

  var seen = initHashSet[string]()
  for stmt in body:
    if stmt.kind == nnkCommentStmt: continue
    if stmt.kind != nnkAsgn or stmt[0].kind != nnkIdent:
      error("garmentStyle expects `field = value` assignments", stmt)
    let key = stmt[0].strVal
    if key in seen:
      error("Duplicate garmentStyle directive: " & key, stmt[0])
    seen.incl key
    let v = stmt[1]
    case key
    of "neckline":
      stmts.add quote do:
        `specSym`.cut.neckline = `v`
    of "sleeves":
      stmts.add quote do:
        `specSym`.cut.sleeves = `v`
    of "hem":
      stmts.add quote do:
        `specSym`.cut.hem = `v`
    of "lower":
      stmts.add quote do:
        `specSym`.cut.lower = `v`
    of "neckDepth":
      stmts.add quote do:
        `specSym`.cut.neckDepth = float32(`v`)
    of "armholeDepth":
      stmts.add quote do:
        `specSym`.cut.armholeDepth = float32(`v`)
    of "skirtLength":
      if v.kind == nnkPrefix and v[0].strVal == "-":
        error("garmentStyle `skirtLength` cannot be negative", v)
      stmts.add quote do:
        `specSym`.cut.skirtLengthM = float32(`v`)
    of "skirtFlare":
      if v.kind == nnkPrefix and v[0].strVal == "-":
        error("garmentStyle `skirtFlare` cannot be negative", v)
      stmts.add quote do:
        `specSym`.cut.skirtFlareM = float32(`v`)
    of "pleats":
      if v.kind == nnkPrefix and v[0].strVal == "-":
        error("garmentStyle `pleats` cannot be negative", v)
      stmts.add quote do:
        `specSym`.cut.pleatCount = int(`v`)
    of "pleatDepth":
      if v.kind == nnkPrefix and v[0].strVal == "-":
        error("garmentStyle `pleatDepth` cannot be negative", v)
      stmts.add quote do:
        `specSym`.cut.pleatDepthM = float32(`v`)
    of "fit":
      stmts.add quote do:
        `specSym`.fit = `v`
    of "upperFabric":
      stmts.add quote do:
        `specSym`.upperFabric = `v`
    of "lowerFabric":
      stmts.add quote do:
        `specSym`.lowerFabric = `v`
    of "skirtFabric":
      stmts.add quote do:
        `specSym`.skirtFabric = `v`
    of "trimFinish":
      stmts.add quote do:
        `specSym`.trimFinish = `v`
    of "shoeStyle":
      stmts.add quote do:
        `specSym`.shoeStyle = `v`
    of "shoeFinish":
      stmts.add quote do:
        `specSym`.shoeFinish = `v`
    of "soleFinish":
      stmts.add quote do:
        `specSym`.soleFinish = `v`
    of "sockFinish":
      stmts.add quote do:
        `specSym`.sockFinish = `v`
    of "showSocks":
      stmts.add quote do:
        `specSym`.showSocks = bool(`v`)
    of "exposeSkin":
      stmts.add quote do:
        `specSym`.exposeSkin = bool(`v`)
    of "hemPipingMm":
      if v.kind == nnkPrefix and v[0].strVal == "-":
        error("garmentStyle `hemPipingMm` cannot be negative", v)
      stmts.add quote do:
        `specSym`.hemPipingRadiusMm = float32(`v`)
    else:
      error("Unknown garmentStyle directive '" & key &
            "'. Expected: neckline, sleeves, hem, lower, neckDepth, armholeDepth, " &
            "skirtLength, skirtFlare, pleats, pleatDepth, fit, upperFabric, lowerFabric, " &
            "skirtFabric, trimFinish, shoeFinish, soleFinish, sockFinish, showSocks, " &
            "exposeSkin, hemPipingMm", stmt[0])

  let fnName = postfix(name, "*")
  result = quote do:
    func `fnName`(): GarmentStyleSpec =
      `stmts`
      if not validateCutSpec(`specSym`.cut):
        raise newException(ValueError, "Invalid GarmentCutSpec in " & `nameStr`)
      `specSym`

# Four Iconic Built-In Category Presets (Each ~10 Lines of Declarative Intent!)
garmentStyle driFitRunnerKit:
  neckline = nkCrew
  sleeves = slShortTee
  hem = hmHip
  lower = lcAthleticShort
  upperFabric = cobaltDriFitMesh()
  lowerFabric = obsidianTechShort()
  trimFinish = enamel(vec3(0.015, 0.088, 0.295), 0'f32, 0.50'f32, sheen = 0.45'f32)
  shoeStyle = ShoeStyle.trainer
  shoeFinish = enamel(vec3(0.76, 0.80, 0.86), 0'f32, 0.44'f32, sheen = 0.22'f32)
  soleFinish = enamel(vec3(0.88, 0.89, 0.90), 0'f32, 0.62'f32)
  showSocks = true

garmentStyle gymMuscleTank:
  neckline = nkRacerback
  sleeves = slRacerTank
  hem = hmHip
  lower = lcAthleticShort
  neckDepth = 0.01
  armholeDepth = 0.02
  upperFabric = charcoalRibbedJersey()
  lowerFabric = obsidianTechShort()
  trimFinish = enamel(vec3(0.068, 0.072, 0.080), 0'f32, 0.84'f32, sheen = 0.55'f32)
  shoeStyle = ShoeStyle.trainer
  shoeFinish = enamel(vec3(0.032, 0.035, 0.042), 0'f32, 0.48'f32, sheen = 0.18'f32)
  soleFinish = enamel(vec3(0.78, 0.80, 0.82), 0'f32, 0.65'f32)
  showSocks = true

garmentStyle rivieraSwimwear:
  neckline = nkScoop
  sleeves = slNone
  hem = hmHip
  lower = lcSwimTrunk
  neckDepth = 0.01
  armholeDepth = 0.01
  upperFabric = rivieraNavySpandex()
  lowerFabric = rivieraNavySpandex()
  trimFinish = enamel(vec3(0.80, 0.82, 0.84), 0'f32, 0.30'f32, coat = 0.35'f32, sheen = 0.50'f32)
  shoeStyle = ShoeStyle.trainer
  shoeFinish = enamel(vec3(0.022, 0.055, 0.125), 0'f32, 0.46'f32)
  soleFinish = enamel(vec3(0.84, 0.82, 0.78), 0'f32, 0.72'f32)
  showSocks = false

garmentStyle eveningSilkGown:
  neckline = nkVNeck
  sleeves = slNone
  hem = hmFloorGown
  lower = lcNone
  neckDepth = 0.02
  skirtFlare = 0.22
  pleats = 18
  pleatDepth = 0.018
  upperFabric = emeraldSilkCharmeuse()
  lowerFabric = emeraldSilkCharmeuse()
  skirtFabric = emeraldSilkCharmeuse()
  trimFinish = gildedAntiqueBoleGold()
  shoeStyle = ShoeStyle.oxford
  shoeFinish = enamel(vec3(0.015, 0.014, 0.016), 0'f32, 0.14'f32, coat = 0.65'f32, coatRoughness = 0.08'f32)
  soleFinish = enamel(vec3(0.014, 0.012, 0.012), 0'f32, 0.55'f32)
  showSocks = false

# ---------------------------------------------------------------------------
# 4. Exact Iso-Contour Mesh Clipping + 3D Bound Hem Piping Builder
# ---------------------------------------------------------------------------
type
  BoundarySeg = object
    a, b: Vec3
    na, nb: Vec3

  ClippedResult* = object
    mesh*: Mesh
    piping*: Mesh

func buildPipingMesh(segs: seq[BoundarySeg], radiusM: float32): Mesh =
  ## Sweeps a clean 6-sided 3D cylindrical piping bead along every exact clipped cut edge
  ## so necklines, sleeveless armholes, short sleeves, and running-short hems read as
  ## genuinely folded & bound fabric seams instead of razor-thin paper edges!
  if segs.len == 0 or radiusM <= 0.0001'f32:
    return nil
  const sides = 6
  result = Mesh()
  result.vertices = newSeqOfCap[Point[Local]](segs.len * sides * 2)
  result.normals = newSeqOfCap[Normal[Local]](segs.len * sides * 2)
  result.uv = newSeqOfCap[array[2, float32]](segs.len * sides * 2)
  result.triangles = newSeqOfCap[array[3, int32]](segs.len * sides * 2)

  var lastTangent = vec3(1.0'f32, 0.0'f32, 0.0'f32)
  for seg in segs:
    let dir = seg.b - seg.a
    let segLen = length(dir)
    # Keep deterministic vertex/triangle count across animation frames for GPU warm-refit.
    let tAxis =
      if segLen >= 1e-5'f32:
        let t = dir * (1.0'f32 / segLen)
        lastTangent = t
        t
      else:
        lastTangent
    let nSum = seg.na + seg.nb
    let nAvg = if length(nSum) >= 1e-5'f32: unit(nSum) else: tangentFrame(tAxis).t
    var bAxis = cross(tAxis, nAvg)
    if length(bAxis) < 1e-4'f32:
      bAxis = tangentFrame(tAxis).b
    else:
      bAxis = unit(bAxis)
    let uAxis = unit(cross(bAxis, tAxis))
    # Slight outward bias (+0.45*radius along surface normal) so binding hugs the outside of cloth
    let ca = seg.a + seg.na * (radiusM * 0.45'f32)
    var cb = seg.b + seg.nb * (radiusM * 0.45'f32)
    if length(cb - ca) < 1e-5'f32:
      cb = ca + tAxis * 1e-5'f32
    let baseIdx = int32(result.vertices.len)
    for k in 0 ..< sides:
      let ang = TwoPi * k.float32 / sides.float32
      let off = (uAxis * cos(ang) + bAxis * sin(ang))
      let nOut = unit(off)
      result.vertices.add Point[Local](ca + off * radiusM)
      result.normals.add Normal[Local](nOut)
      result.uv.add [k.float32 / sides.float32, 0.0'f32]
      result.vertices.add Point[Local](cb + off * radiusM)
      result.normals.add Normal[Local](nOut)
      result.uv.add [k.float32 / sides.float32, 1.0'f32]
    for k in 0 ..< sides:
      let kNext = (k + 1) mod sides
      let a0 = baseIdx + int32(k * 2)
      let b0 = a0 + 1
      let a1 = baseIdx + int32(kNext * 2)
      let b1 = a1 + 1
      result.triangles.add [a0, b0, b1]
      result.triangles.add [a0, b1, a1]

proc clipGarmentMesh*(mesh: Mesh, signedDist: proc(u, v: float32): float32,
                      pipingRadiusM = 0.0022'f32): ClippedResult =
  ## Clips a live XPBD cloth mesh along the exact `signedDist(u, v) >= 0` iso-contour,
  ## linearly interpolating positions, normals, UV, and rest-space `varying` across straddling
  ## triangles for mathematically smooth necklines, armholes, short sleeves, and shorts!
  if mesh == nil or mesh.vertices.len == 0:
    return ClippedResult(mesh: nil, piping: nil)
  let nVerts = mesh.vertices.len
  let hasVarying = mesh.varying.len == nVerts
  var dists = newSeq[float32](nVerts)
  for i in 0 ..< nVerts:
    let uv = mesh.uv[i]
    dists[i] = signedDist(uv[0], uv[1])

  var outMesh = Mesh()
  var remap = newSeq[int32](nVerts)
  for i in 0 ..< nVerts: remap[i] = -1'i32

  proc copyVert(idx: int32): int32 =
    if remap[idx] >= 0: return remap[idx]
    let nid = int32(outMesh.vertices.len)
    remap[idx] = nid
    outMesh.vertices.add mesh.vertices[idx]
    outMesh.normals.add mesh.normals[idx]
    outMesh.uv.add mesh.uv[idx]
    if hasVarying: outMesh.varying.add mesh.varying[idx]
    nid

  var edgeCache = initTable[uint64, int32]()
  proc interpVert(ia, ib: int32): int32 =
    let lo = min(ia, ib).uint64
    let hi = max(ia, ib).uint64
    let key = (lo shl 32) or hi
    if key in edgeCache: return edgeCache[key]
    let da = dists[ia]
    let db = dists[ib]
    let denom = da - db
    let t = if abs(denom) > 1e-7'f32: clamp(da / denom, 0.0'f32, 1.0'f32) else: 0.5'f32
    let p = lerp(mesh.vertices[ia].rawVec3, mesh.vertices[ib].rawVec3, t)
    let n = unit(lerp(mesh.normals[ia].rawVec3, mesh.normals[ib].rawVec3, t))
    let uvA = mesh.uv[ia]
    let uvB = mesh.uv[ib]
    let uv: array[2, float32] = [uvA[0] + (uvB[0] - uvA[0]) * t, uvA[1] + (uvB[1] - uvA[1]) * t]
    let nid = int32(outMesh.vertices.len)
    outMesh.vertices.add Point[Local](p)
    outMesh.normals.add Normal[Local](n)
    outMesh.uv.add uv
    if hasVarying:
      outMesh.varying.add lerp(mesh.varying[ia], mesh.varying[ib], t)
    edgeCache[key] = nid
    nid

  var segs: seq[BoundarySeg]
  for tri in mesh.triangles:
    let i0 = tri[0]; let i1 = tri[1]; let i2 = tri[2]
    let k0 = dists[i0] >= 0.0'f32
    let k1 = dists[i1] >= 0.0'f32
    let k2 = dists[i2] >= 0.0'f32
    let count = int(k0) + int(k1) + int(k2)
    if count == 0:
      continue
    elif count == 3:
      outMesh.triangles.add [copyVert(i0), copyVert(i1), copyVert(i2)]
    elif count == 1:
      var a, b, c: int32
      if k0: (a, b, c) = (i0, i1, i2)
      elif k1: (a, b, c) = (i1, i2, i0)
      else: (a, b, c) = (i2, i0, i1)
      let na = copyVert(a)
      let nab = interpVert(a, b)
      let nac = interpVert(a, c)
      outMesh.triangles.add [na, nab, nac]
      segs.add BoundarySeg(a: outMesh.vertices[nab].rawVec3, b: outMesh.vertices[nac].rawVec3,
                           na: outMesh.normals[nab].rawVec3, nb: outMesh.normals[nac].rawVec3)
    else: # count == 2
      var a, b, c: int32
      if not k2: (a, b, c) = (i0, i1, i2)
      elif not k0: (a, b, c) = (i1, i2, i0)
      else: (a, b, c) = (i2, i0, i1)
      let na = copyVert(a)
      let nb = copyVert(b)
      let nac = interpVert(a, c)
      let nbc = interpVert(b, c)
      outMesh.triangles.add [na, nb, nbc]
      outMesh.triangles.add [na, nbc, nac]
      segs.add BoundarySeg(a: outMesh.vertices[nbc].rawVec3, b: outMesh.vertices[nac].rawVec3,
                           na: outMesh.normals[nbc].rawVec3, nb: outMesh.normals[nac].rawVec3)

  ClippedResult(
    mesh: if outMesh.triangles.len > 0: outMesh else: nil,
    piping: if pipingRadiusM > 0.0'f32: buildPipingMesh(segs, pipingRadiusM) else: nil
  )

# ---------------------------------------------------------------------------
# 5. Live Waist-Anchored Pleated Skirt Builder (with Zero-Poke-Through Leg Clearance!)
# ---------------------------------------------------------------------------
func pushOutOfCapsule(p: Vec3, a, b: Vec3, rA, rB: float32): Vec3 {.inline.} =
  ## Ensures skirt vertex `p` stays outside the live anatomical limb capsule `(a -> b)`.
  let ab = b - a
  let abLen2 = dot(ab, ab)
  if abLen2 < 1e-6'f32: return p
  let t = clamp(dot(p - a, ab) / abLen2, 0.0'f32, 1.0'f32)
  let closest = a + ab * t
  let rad = rA + (rB - rA) * t
  let diff = p - closest
  let d = length(diff)
  if d < rad and d > 1e-5'f32:
    return closest + diff * (rad / d)
  p

proc buildLiveSkirtMesh*(coatMesh: Mesh, coatToSite: Affine[Local, Local],
                         beat: WalkBeat, cut: GarmentCutSpec): tuple[skirt, waistBelt: Mesh] =
  ## Samples the live XPBD waist ring from `coatMesh`, transforms it into actor `site` space,
  ## invokes `generateSkirtGrid` from `modeling-garment-pattern-nim`, enforces per-vertex
  ## live pelvis/femur/tibia capsule clearance so knees never poke through, and returns both
  ## the pleated skirt mesh (with rest-space `varying`) and a 3D waist sash piping ring!
  const nCols = 96
  let vWaist = max(0.55'f32, torsoHemV(cut.hem) - 0.018'f32)
  var ringPts = newSeq[garment_pattern_lib.Vec3f](nCols)
  var ringNorms = newSeq[garment_pattern_lib.Vec3f](nCols)
  var beltSegs = newSeq[BoundarySeg](nCols)

  for c in 0 ..< nCols:
    let u = c.float32 / nCols.float32
    let s = sampleClothSurface(coatMesh, u, vWaist)
    let pSite = apply(coatToSite, Point[Local](s.pos)).rawVec3
    let nSite = unit(apply(coatToSite, Direction[Local](s.normal)).rawVec3)
    # Flush +1.5 mm at waist seam so the bodice flows seamlessly into the skirt (zero shelf!)
    let pOut = pSite + nSite * 0.0015'f32
    ringPts[c] = [pOut[0], pOut[1], pOut[2]]
    ringNorms[c] = [nSite[0], nSite[1], nSite[2]]

  for c in 0 ..< nCols:
    let cNext = (c + 1) mod nCols
    let pa = vec3(ringPts[c][0], ringPts[c][1], ringPts[c][2])
    let pb = vec3(ringPts[cNext][0], ringPts[cNext][1], ringPts[cNext][2])
    let na = vec3(ringNorms[c][0], ringNorms[c][1], ringNorms[c][2])
    let nb = vec3(ringNorms[cNext][0], ringNorms[cNext][1], ringNorms[cNext][2])
    beltSegs[c] = BoundarySeg(a: pa, b: pb, na: na, nb: nb)

  # Measure live left/right leg stride advance relative to pelvis in `site` space
  let pelv = beat.gait.pelvis
  let legR = beat.gait.legs[0]
  let legL = beat.gait.legs[1]
  let swingR = 0.58'f32 * (legR.knee[2] - pelv[2]) + 0.42'f32 * (legR.ankle[2] - pelv[2])
  let swingL = 0.58'f32 * (legL.knee[2] - pelv[2]) + 0.42'f32 * (legL.ankle[2] - pelv[2])

  let lengthM = if cut.skirtLengthM > 0.01'f32: cut.skirtLengthM else: defaultSkirtLength(cut.hem)
  let raw = generateSkirtGrid(ringPts, ringNorms, lengthM, cut.skirtFlareM,
                              cut.pleatCount, cut.pleatDepthM,
                              legSwingL = swingL, legSwingR = swingR, rows = 30)
  if raw.triangles.len == 0:
    return (nil, nil)

  var mesh = Mesh()
  let nV = raw.vertices.len
  mesh.vertices = newSeq[Point[Local]](nV)
  mesh.normals = newSeq[Normal[Local]](nV)
  mesh.uv = newSeq[array[2, float32]](nV)
  mesh.varying = newSeq[Vec3](nV)
  mesh.triangles = raw.triangles

  # Push any hip/thigh/knee/shin-intersecting vertices smoothly outside anatomical leg capsules
  for i in 0 ..< nV:
    var p = vec3(raw.vertices[i][0], raw.vertices[i][1], raw.vertices[i][2])
    let uv = raw.uvs[i]
    # Subtle hip ease (trimmed back so swinging bare arms clear outside the skirt!)
    let hipBand = exp(-pow((p[1] - (pelv[1] - 0.04'f32)) / 0.13'f32, 2.0'f32))
    let horiz = vec3(p[0] - pelv[0], 0.0'f32, p[2] - pelv[2])
    let hLen = length(horiz)
    if hLen > 1e-4'f32:
      p = p + horiz * ((0.014'f32 * hipBand) / hLen)
    # Enforce clearance against both legs (femur + tibia capsules with +14mm fabric ease)
    for leg in beat.gait.legs:
      p = pushOutOfCapsule(p, leg.hip + vec3(0'f32, 0.02'f32, 0'f32), leg.knee, 0.104'f32, 0.078'f32)
      p = pushOutOfCapsule(p, leg.knee, leg.ankle, 0.076'f32, 0.058'f32)
    # Clamp slightly above floor (y >= 0.025 m) so floor gown sweeps cleanly without sinking into marble!
    if p[1] < 0.025'f32:
      p[1] = 0.025'f32
    mesh.vertices[i] = Point[Local](p)
    mesh.uv[i] = [uv[0], uv[1]]
    # Cylindrical rest-space coordinate so rest-space silk/velvet shaders never stretch or swim!
    let ang = TwoPi * uv[0]
    mesh.varying[i] = vec3(0.22'f32 * sin(ang), -uv[1] * lengthM, 0.22'f32 * cos(ang))

  # Recompute smooth vertex normals after anatomical capsule clearance
  var accum = newSeq[Vec3](nV)
  for tri in mesh.triangles:
    let p0 = mesh.vertices[tri[0]].rawVec3
    let p1 = mesh.vertices[tri[1]].rawVec3
    let p2 = mesh.vertices[tri[2]].rawVec3
    let fn = cross(p1 - p0, p2 - p0)
    accum[tri[0]] = accum[tri[0]] + fn
    accum[tri[1]] = accum[tri[1]] + fn
    accum[tri[2]] = accum[tri[2]] + fn

  # Stitch wrap seam normals (column 0 and column nCols)
  let strideCols = nCols + 1
  for r in 0 .. 30:
    let i0 = r * strideCols
    let iE = r * strideCols + nCols
    let m = accum[i0] + accum[iE]
    accum[i0] = m
    accum[iE] = m

  for i in 0 ..< nV:
    let l = length(accum[i])
    mesh.normals[i] = Normal[Local](if l > 1e-7'f32: accum[i] * (1.0'f32 / l) else: vec3(0, 1, 0))

  (mesh, buildPipingMesh(beltSegs, 0.0055'f32))

# ---------------------------------------------------------------------------
# 6. Full Live Integration Pass (`applyGarmentStyle`)
# ---------------------------------------------------------------------------
func piecePose(a: Affine[Local, World]): Pose {.inline.} =
  Pose(cols: a.cols)

type
  SiteTri = object
    a, b, c: Vec3
    fn: Vec3

func cellKey(ix, iy, iz: int32): int64 {.inline.} =
  ((ix.int64 and 0x1FFFFF'i64) shl 42) or ((iy.int64 and 0x1FFFFF'i64) shl 21) or (iz.int64 and 0x1FFFFF'i64)

func buildSpatialGrid(tris: openArray[SiteTri], searchRadiusM, invCell: float32): Table[int64, seq[int32]] =
  result = initTable[int64, seq[int32]]()
  for tid, t in tris:
    let minX = min(t.a[0], min(t.b[0], t.c[0])) - searchRadiusM
    let minY = min(t.a[1], min(t.b[1], t.c[1])) - searchRadiusM
    let minZ = min(t.a[2], min(t.b[2], t.c[2])) - searchRadiusM
    let maxX = max(t.a[0], max(t.b[0], t.c[0])) + searchRadiusM
    let maxY = max(t.a[1], max(t.b[1], t.c[1])) + searchRadiusM
    let maxZ = max(t.a[2], max(t.b[2], t.c[2])) + searchRadiusM
    let x0 = int32(floor(minX * invCell)); let x1 = int32(floor(maxX * invCell))
    let y0 = int32(floor(minY * invCell)); let y1 = int32(floor(maxY * invCell))
    let z0 = int32(floor(minZ * invCell)); let z1 = int32(floor(maxZ * invCell))
    for ix in x0 .. x1:
      for iy in y0 .. y1:
        for iz in z0 .. z1:
          let k = cellKey(ix, iy, iz)
          result.mgetOrPut(k, @[]).add int32(tid)

func drapeClothOverSkin*(clothMesh: Mesh, clothToSite: Affine[Local, Local],
                         skinMesh: Mesh, clearanceM = 0.0040'f32,
                         searchRadiusM = 0.055'f32): Mesh =
  ## Exact 3D anatomical cloth-over-skin wrapper: keeps the human body (`skinMesh`)
  ## 100% untouched and pushes any penetrating or too-close cloth vertex smoothly
  ## outward to sit strictly `clearanceM` outside the real anatomical skin surface
  ## (trapezius, collarbones, pectorals, deltoids, hips), followed by 3 Laplacian
  ## smoothing passes so straps and hems drape seamlessly over the real body contour!
  if clothMesh == nil or clothMesh.vertices.len == 0 or skinMesh == nil or skinMesh.triangles.len == 0:
    return clothMesh

  let siteToCloth = inverse(clothToSite).value
  const cellSize = 0.040'f32
  const invCell = 1.0'f32 / cellSize

  var skinTris = newSeqOfCap[SiteTri](skinMesh.triangles.len)
  for tri in skinMesh.triangles:
    let pa = skinMesh.vertices[tri[0]].rawVec3
    let pb = skinMesh.vertices[tri[1]].rawVec3
    let pc = skinMesh.vertices[tri[2]].rawVec3
    let cr = cross(pb - pa, pc - pa)
    let crLen = length(cr)
    if crLen < 1e-8'f32: continue
    skinTris.add SiteTri(a: pa, b: pb, c: pc, fn: cr * (1.0'f32 / crLen))

  if skinTris.len == 0: return clothMesh
  let grid = buildSpatialGrid(skinTris, searchRadiusM, invCell)

  let nV = clothMesh.vertices.len
  var sitePts = newSeq[Vec3](nV)
  var basePush = newSeq[Vec3](nV)
  var pushFn = newSeq[Vec3](nV)
  var minPush = newSeq[float32](nV)
  var hitMask = newSeq[bool](nV)
  var anyHit = false

  for vi in 0 ..< nV:
    let p = apply(clothToSite, clothMesh.vertices[vi]).rawVec3
    sitePts[vi] = p
    let n = unit(apply(clothToSite, Direction[Local](clothMesh.normals[vi].rawVec3)).rawVec3)
    let k = cellKey(int32(floor(p[0] * invCell)),
                    int32(floor(p[1] * invCell)),
                    int32(floor(p[2] * invCell)))
    if k notin grid: continue

    var worstDeficit = 0.0'f32
    var bestFn = vec3(0'f32, 0'f32, 0'f32)
    var hit = false

    for tid in grid[k]:
      let t = skinTris[tid]
      if dot(n, t.fn) < -0.05'f32: continue
      let signed = dot(p - t.a, t.fn)
      if signed >= clearanceM or signed < -searchRadiusM: continue
      let proj = p - t.fn * signed
      let v0 = t.b - t.a
      let v1 = t.c - t.a
      let v2 = proj - t.a
      let d00 = dot(v0, v0)
      let d01 = dot(v0, v1)
      let d11 = dot(v1, v1)
      let d20 = dot(v2, v0)
      let d21 = dot(v2, v1)
      let denom = d00 * d11 - d01 * d01
      if abs(denom) < 1e-10'f32: continue
      let invD = 1.0'f32 / denom
      let bu = (d11 * d20 - d01 * d21) * invD
      let bv = (d00 * d21 - d01 * d20) * invD
      let bw = 1.0'f32 - bu - bv
      if bu >= -0.08'f32 and bv >= -0.08'f32 and bw >= -0.08'f32:
        let deficit = clearanceM - signed
        if deficit > worstDeficit:
          worstDeficit = deficit
          bestFn = t.fn
          hit = true

    if hit and worstDeficit > 0.0'f32:
      basePush[vi] = bestFn * worstDeficit
      pushFn[vi] = bestFn
      minPush[vi] = worstDeficit
      hitMask[vi] = true
      anyHit = true

  result = Mesh(
    vertices: clothMesh.vertices,
    normals: clothMesh.normals,
    uv: clothMesh.uv,
    varying: clothMesh.varying,
    triangles: clothMesh.triangles,
    wrapU: clothMesh.wrapU
  )
  if not anyHit: return

  # Smooth the cloth outward wrap over 3 Laplacian passes while preserving strict >= clearanceM
  var adj = newSeq[seq[int32]](nV)
  for tri in clothMesh.triangles:
    let a = tri[0]; let b = tri[1]; let c = tri[2]
    adj[a].add b; adj[a].add c
    adj[b].add a; adj[b].add c
    adj[c].add a; adj[c].add b

  var curDisp = basePush
  var nextDisp = newSeq[Vec3](nV)
  for pass in 0 ..< 3:
    for vi in 0 ..< nV:
      if adj[vi].len == 0:
        nextDisp[vi] = curDisp[vi]
        continue
      var sum = curDisp[vi] * 2.0'f32
      for nb in adj[vi]:
        sum = sum + curDisp[nb]
      var smoothed = sum * (1.0'f32 / float32(adj[vi].len + 2))
      if hitMask[vi]:
        let curOut = dot(smoothed, pushFn[vi])
        if curOut < minPush[vi]:
          smoothed = smoothed + pushFn[vi] * (minPush[vi] - curOut)
      nextDisp[vi] = smoothed
    curDisp = nextDisp

  for vi in 0 ..< nV:
    if length(curDisp[vi]) > 1e-6'f32:
      let pSiteNew = sitePts[vi] + curDisp[vi]
      result.vertices[vi] = apply(siteToCloth, Point[Local](pSiteNew))

  # Recompute smooth cloth normals after draping over anatomical skin
  var accum = newSeq[Vec3](nV)
  for tri in result.triangles:
    let p0 = result.vertices[tri[0]].rawVec3
    let p1 = result.vertices[tri[1]].rawVec3
    let p2 = result.vertices[tri[2]].rawVec3
    let fn = cross(p1 - p0, p2 - p0)
    accum[tri[0]] = accum[tri[0]] + fn
    accum[tri[1]] = accum[tri[1]] + fn
    accum[tri[2]] = accum[tri[2]] + fn
  for i in 0 ..< nV:
    let l = length(accum[i])
    if l > 1e-7'f32:
      result.normals[i] = Normal[Local](accum[i] * (1.0'f32 / l))

func weldBareWrist(mesh: Mesh) =
  ## Restores a smooth anatomical wrist-to-forearm radius (~26 mm) on bare-arm hands
  ## whenever `walkingHands` fell back to `tuckWrist`, eliminating the wrist notch!
  if mesh == nil or mesh.vertices.len == 0: return
  for i in 0 ..< mesh.vertices.len:
    let p = mesh.vertices[i].rawVec3
    if p[1] >= 0.010'f32: continue
    let r = sqrt(p[0] * p[0] + p[2] * p[2])
    if r < 1e-4'f32: continue
    let blend = smoothstep(0.010'f32, -0.022'f32, p[1])
    let targetR = 0.0265'f32
    let newR = lerp(r, max(r, targetR), blend)
    let k = newR / r
    mesh.vertices[i] = Point[Local](vec3(p[0] * k, p[1] - 0.008'f32 * blend, p[2] * k))

proc applyGarmentStyle*(art: var Sculpture, site: Mount, actorPrefix: string,
                        actor: BodyTake, legs: LegTake, t: Tick, beat: WalkBeat,
                        throat: seq[Point[Local]], headPose: Pose, collarPose: Pose,
                        skinFinish: Finish, style: GarmentStyleSpec) =
  ## Transforms a live XPBD `dressWalker` actor (baked with `style.toOutfit()`) into any
  ## parametric garment category with ZERO cloth-through-skin interpenetration and 100%
  ## untouched anatomical human skin:
  ##   1. Uses native engine short sleeves, bermuda/mid-thigh shorts, `bareArm`, `bareLeg`,
  ##      `lowSock`, laced `trainer` footwear, and `weldBareWrist` wherever topology matches.
  ##   2. For sleeveless / custom-neckline / skirt styles, builds the untouched anatomical
  ##      `bodySurface(..., throat)`, wraps kept cloth smoothly `+4.0 mm` OUTSIDE `bodySurface`
  ##      via exact 3D spatial-hash `drapeClothOverSkin`, then clips exact iso-contours and
  ##      sweeps 3D bound piping hugging the real shoulder/neckline/armhole contour!
  ##   3. Attaches a flush waist-anchored dynamic pleated skirt when `hasSkirt(style.cut.hem)`.
  let prefix = if actorPrefix.endsWith("/"): actorPrefix[0 ..< ^1] else: actorPrefix
  let sleeveCut = evaluateSleeveCut(style.cut)
  let lowerCut = evaluateLowerCut(style.cut)
  let pipRad = style.hemPipingRadiusMm * 0.001'f32

  let needsCustomUpper = (not sleeveCut.active) or
                         (style.cut.neckline != nkCrew) or
                         (style.cut.hem != hmHip) or
                         (style.cut.sleeves == slCap)
  let needsBodySurface = style.exposeSkin and (needsCustomUpper or not lowerCut.active)

  # Build untouched anatomical skin FIRST so cloth wraps smoothly over it!
  var skinMesh: Mesh = nil
  if needsBodySurface and actor != nil and legs != nil:
    skinMesh = actor.bodySurface(legs, t, beat, layer = adipose, throat = throat)
    art.put(site, "anatomicalSkin", skinMesh, skinFinish)

  var toRemove: seq[int]
  var coatMeshOrig: Mesh = nil
  var pipingMeshes: seq[tuple[name: string, mesh: Mesh, pose: Pose, fin: Finish]]

  let specCut = style.cut
  for i in 0 ..< art.pieces.len:
    let idStr = art.pieces[i].id.string
    if not idStr.startsWith(prefix & "/"):
      continue
    let rel = idStr[prefix.len + 1 .. ^1]

    # Drop duplicate `bareArm*` / `bareLeg*` when we emit unified welded `bodySurface`
    if needsBodySurface and (rel.startsWith("bareArm") or rel.startsWith("bareLeg")):
      toRemove.add i
      continue

    # Seamless bare wrist weld on exposed-forearm garments
    if (not sleeveCut.active or sleeveCut.vMax < 0.90'f32) and (rel == "flesh" or rel.endsWith("/flesh")):
      weldBareWrist(art.pieces[i].mesh)
      continue

    # Seamless neck blend on head/face mesh when exposing bare collarbones/neck
    if needsBodySurface and throat.len > 0 and (rel == "face" or rel.endsWith("/face")):
      art.pieces[i].mesh = art.pieces[i].mesh.studyHead(headPose, throat)
      continue

    # Pullover knit bands: KEEP & restyle on native crew-neck tees; drop on custom clipped cuts
    if rel.endsWith("/neckband") or rel.endsWith("/waistband") or
       rel.endsWith("/wristband-1") or rel.endsWith("/wristband1") or
       rel == "neckband" or rel == "waistband":
      if needsCustomUpper:
        toRemove.add i
      else:
        art.pieces[i].finish = style.trimFinish
      continue

    # Footwear styling
    if rel.endsWith("/sock") or rel.startsWith("ankle"):
      if not style.showSocks:
        toRemove.add i
      else:
        art.pieces[i].finish = style.sockFinish
      continue
    if rel.endsWith("/upper"):
      art.pieces[i].finish = style.shoeFinish
      continue
    if rel.endsWith("/sole"):
      art.pieces[i].finish = style.soleFinish
      continue

    # Live XPBD Coat / Bodice: wrap smoothly over real `bodySurface` FIRST, then clip & pipe!
    if rel == "coat" or rel == "tunic":
      let wrappedCoat =
        if skinMesh != nil:
          drapeClothOverSkin(art.pieces[i].mesh, collarPose, skinMesh, clearanceM = 0.0040'f32)
        else:
          art.pieces[i].mesh
      coatMeshOrig = wrappedCoat
      if needsCustomUpper:
        let clipped = clipGarmentMesh(wrappedCoat,
          proc(u, v: float32): float32 = evaluateTorsoCutout(specCut, u, v).edgeDist,
          pipingRadiusM = pipRad)
        if clipped.mesh != nil:
          art.pieces[i].mesh = clipped.mesh
          art.pieces[i].finish = style.upperFabric.finish
          if clipped.piping != nil:
            pipingMeshes.add ("coatPiping", clipped.piping, piecePose(art.pieces[i].toWorld), style.trimFinish)
        else:
          toRemove.add i
      else:
        art.pieces[i].mesh = wrappedCoat
        art.pieces[i].finish = style.upperFabric.finish
      continue

    # Live XPBD Sleeves
    if rel.endsWith("/sleeve-1") or rel.endsWith("/sleeve1"):
      if not sleeveCut.active:
        toRemove.add i
      elif style.cut.sleeves == slCap:
        let wrappedSl =
          if skinMesh != nil:
            drapeClothOverSkin(art.pieces[i].mesh, collarPose, skinMesh, clearanceM = 0.0040'f32)
          else:
            art.pieces[i].mesh
        let vMax = sleeveCut.vMax
        let clipped = clipGarmentMesh(wrappedSl,
          proc(u, v: float32): float32 = vMax - v,
          pipingRadiusM = pipRad * 0.95'f32)
        if clipped.mesh != nil:
          art.pieces[i].mesh = clipped.mesh
          art.pieces[i].finish = style.upperFabric.finish
          if clipped.piping != nil:
            let sTag = if rel.endsWith("-1"): "R" else: "L"
            pipingMeshes.add ("sleevePiping" & sTag, clipped.piping,
                              piecePose(art.pieces[i].toWorld), style.trimFinish)
        else:
          toRemove.add i
      else:
        art.pieces[i].finish = style.upperFabric.finish
      continue

    # Live XPBD Seat, Trousers & Native Leg Hems
    if rel == "seat":
      if not lowerCut.active:
        toRemove.add i
      else:
        if skinMesh != nil:
          art.pieces[i].mesh = drapeClothOverSkin(art.pieces[i].mesh, identity[Local, Local](), skinMesh, clearanceM = 0.0035'f32)
        art.pieces[i].finish = style.lowerFabric.finish
      continue
    if rel.startsWith("legHem"):
      if not lowerCut.active:
        toRemove.add i
      else:
        art.pieces[i].finish = style.trimFinish
      continue
    if rel == "trouser0" or rel == "trouser1":
      if not lowerCut.active:
        toRemove.add i
      else:
        let wrappedLeg =
          if skinMesh != nil:
            drapeClothOverSkin(art.pieces[i].mesh, identity[Local, Local](), skinMesh, clearanceM = 0.0035'f32)
          else:
            art.pieces[i].mesh
        if style.cut.lower == lcSwimBrief:
          let vMin = lowerCut.vMin
          let clipped = clipGarmentMesh(wrappedLeg,
            proc(u, v: float32): float32 = v - vMin,
            pipingRadiusM = pipRad)
          if clipped.mesh != nil:
            art.pieces[i].mesh = clipped.mesh
            art.pieces[i].finish = style.lowerFabric.finish
            if clipped.piping != nil:
              pipingMeshes.add (rel & "Piping", clipped.piping,
                                piecePose(art.pieces[i].toWorld), style.trimFinish)
          else:
            toRemove.add i
        else:
          art.pieces[i].mesh = wrappedLeg
          art.pieces[i].finish = style.lowerFabric.finish
      continue

  # Remove omitted pieces in reverse index order
  for k in countdown(toRemove.len - 1, 0):
    art.pieces.delete(toRemove[k])

  # Mount exact 3D bound piping rings along clipped edges
  let cleanTag = prefix.strip(chars = {'/'})
  for item in pipingMeshes:
    let m = root().child(cleanTag & "_" & item.name, item.pose)
    art.put(m, "bead", item.mesh, item.fin)

  # Attach live waist-anchored pleated skirt / floor gown if specified
  if hasSkirt(style.cut.hem) and coatMeshOrig != nil:
    let (skirtMesh, beltMesh) = buildLiveSkirtMesh(coatMeshOrig, collarPose, beat, style.cut)
    if skirtMesh != nil:
      let wrappedSkirt =
        if skinMesh != nil:
          drapeClothOverSkin(skirtMesh, identity[Local, Local](), skinMesh, clearanceM = 0.0050'f32)
        else:
          skirtMesh
      art.put(site, "pleatedSkirt", wrappedSkirt, style.skirtFabric.finish)
    if beltMesh != nil:
      art.put(site, "waistSash", beltMesh, style.trimFinish)
