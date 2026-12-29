## Live Physics-Coupled Haute-Couture Tailoring & Rest-Space Textile Craft (`sculpt/couture`).
##
## Transfers our museum-craft & Nim metaprogramming principles directly onto the live
## XPBD physics-simulated human clothing system (`sculpt/tailoring`, `sculpt/costume`,
## `sculpt/wardroberack`, `sculpt/procession`):
##
## 1. **Physics-Coupled Couture Fabrics (`CoutureFabric`):**
##    Pairs each heritage textile's real mechanical drape parameters (`Swatch`: weight,
##    bending flex, stretch, sliding friction; `TrouserPattern`: mass, press, bend) with
##    a rest-space (`p.varying`) tangent-frame physical micro-weave & embroidery shader
##    (`burgundyCrushedVelvet`, `midnightGoldBrocade`, `emeraldVelvetDamask`,
##    `heritageDonegalTweed`, `savileBaratheaWool`, `florentineCordovanLeather`,
##    `champagneSilkJacquard`). Patterns bend, crease, and swing 1:1 with simulated folds
##    without ever swimming!
##
## 2. **Live Surface-Anchored 3D Couture Trims (`sampleClothSurface`, `applyCouture`):**
##    Queries the live physics-deformed cloth meshes (`coat`, `sleeve-1`, `sleeve1`, `trouser*`)
##    to anchor 3D sculpted brass crest buttons (`coutureCrestButtonMesh`), 3D braided gold
##    passementerie chest frogging, shoulder epaulettes, French surgeon's cuff button rows,
##    and undulating hem soutache piping directly onto the moving cloth surface!
##
## 3. **Declarative `coutureOutfit` Macro:**
##    Compile-time checked wardrobe specification that compiles BOTH the physics-ready
##    `Outfit` (for `prepareActor(...).dressed(...)`) AND the live 3D couture trim pass.
import std/[macros, math, sets, strutils]
import ./[api, forms, surface, tailoring, costume, wardroberack, ornament_ops, craft_materials]
export api, forms, surface, tailoring, costume, wardroberack, ornament_ops, craft_materials

type
  CoutureTrimFlag* = enum
    ctCrestButtons    ## Replace flat buttons with embossed turned brass crest buttons.
    ctChestFrogging   ## 3D braided gold passementerie cords & toggles across the live chest.
    ctEpaulettes      ## 3D braided shoulder cords & buttons riding on the live shoulders.
    ctCuffButtons     ## 3D braided cuff rings & 3-button surgeon's cuff rows on live sleeves.
    ctHemPiping       ## 3D soutache piping tracing the live undulating coat hem.
    ctTrouserGalon    ## Woven silk-satin tuxedo stripe along the outer trouser seam.

  CoutureFabric* = object
    name*: string
    swatch*: Swatch            ## Feeds live XPBD coat & sleeve cloth physics (weight, flex, stretch, grip).
    legPattern*: TrouserPattern ## Feeds live XPBD trouser cloth physics (mass, bend, crease press).
    finish*: Finish            ## Rest-space tangent-frame physical weave/embroidery shader.

  CoutureOutfitSpec* = object
    name*: string
    cut*: CoatCut
    fit*: FitProfile
    support*: ShoulderSupport
    detail*: GarmentDetail
    coatFabric*: CoutureFabric
    lapelFabric*: CoutureFabric
    trouserFabric*: CoutureFabric
    shoeFinish*: Finish
    hardwareFinish*: Finish
    trims*: set[CoutureTrimFlag]

  ClothSurfaceSample* = object
    pos*: Vec3      ## Live deformed 3D position in piece local space.
    normal*: Vec3   ## Live unit outward surface normal.
    tangentU*: Vec3 ## Live unit tangent along increasing U (weft / circumference).
    tangentV*: Vec3 ## Live unit tangent along increasing V (warp / down garment).

# ---------------------------------------------------------------------------
# 1. Rest-Space Tangent-Frame Physical Couture Fabric Shaders
#    (Evaluate in `p.varying` rest-cloth coordinates -> zero texture swimming!)
# ---------------------------------------------------------------------------
func clothRestCoord(p: ShadingPoint): Vec3 {.inline, raises: [].} =
  ## Uses rest-space cloth coordinates `p.varying` whenever populated by `tailoring.nim`,
  ## falling back cleanly to `p.local` for trousers/shoes/accessories.
  let v = p.varying
  if abs(v[0]) + abs(v[1]) + abs(v[2]) > 1e-5'f32: v
  else: p.local.rawVec3

func applyClothBump(p: ShadingPoint, s: var SurfaceResponse,
                    h0, hU, hV, stepM, strength: float32) {.inline, raises: [].} =
  let n = p.normal.rawVec3
  let fr = tangentFrame(n)
  let dT = (hU - h0) / stepM
  let dB = (hV - h0) / stepM
  s.normal = Normal[World](perturbNormal(n, fr.t, fr.b, dT, dB, strength))

func velvetPileShader(p: ShadingPoint, s: var SurfaceResponse) {.nimcall, gcsafe, raises: [].} =
  let q = clothRestCoord(p)
  let napA = fbm3(q * 18.0'f32, 3, seed = 411'u32) * 0.5'f32 + 0.5'f32
  let napB = fbm3(q * 62.0'f32 + vec3(napA * 0.8'f32, 0'f32, -napA * 0.6'f32), 2, seed = 439'u32)
  let pile0 = valueNoise3(q * 520.0'f32, seed = 461'u32)
  let pileU = valueNoise3((q + vec3(0.0004'f32, 0'f32, 0'f32)) * 520.0'f32, seed = 461'u32)
  let pileV = valueNoise3((q + vec3(0'f32, 0.0004'f32, 0'f32)) * 520.0'f32, seed = 461'u32)
  let graze = pow(1.0'f32 - saturate(p.facing), 2.15'f32)
  let core = s.dye * (0.42'f32 + 0.52'f32 * napA)
  let luster = vec3(min(1.0'f32, s.dye[0] * 4.8'f32 + 0.04'f32),
                    min(1.0'f32, s.dye[1] * 4.2'f32 + 0.012'f32),
                    min(1.0'f32, s.dye[2] * 4.4'f32 + 0.016'f32))
  let crush = 0.72'f32 + 0.48'f32 * napA + 0.14'f32 * napB
  s.dye = lerp(core, luster * crush, saturate(graze * 1.18'f32))
  s.roughness = clamp(0.88'f32 - graze * 0.28'f32 + (1.0'f32 - napA) * 0.08'f32, 0.50'f32, 0.96'f32)
  s.sheen = clamp(0.92'f32 * (0.78'f32 + 0.22'f32 * napA), 0.55'f32, 0.98'f32)
  applyClothBump(p, s, pile0 * 0.00018'f32 + napB * 0.00022'f32,
                 pileU * 0.00018'f32 + napB * 0.00022'f32,
                 pileV * 0.00018'f32 + napB * 0.00022'f32, 0.0004'f32, 0.85'f32)

func brocadeMotifAt(p: ShadingPoint, q: Vec3): tuple[motif, weave: float32] {.inline, raises: [].} =
  ## Fine Lyon Baroque jacquard damask (~2.8 cm intricate scroll & floral medallion repeat)
  ## evaluated smoothly in garment UV (`p.u`, `p.v`) + rest-space weave yarns so sleeves
  ## never stretch horizontally and patterns deform 1:1 with live XPBD cloth folds!
  let u = p.u * 78.0'f32
  let v = p.v * 68.0'f32
  let lat = abs(sin(u) + sin(v))
  let ogee = 1.0'f32 - smoothstep(0.06'f32, 0.17'f32, abs(lat - 1.0'f32))
  let fleur = smoothstep(0.60'f32, 0.82'f32, cos(u) * cos(v) + 0.42'f32 * cos(u * 3.0'f32) * cos(v * 3.0'f32))
  let vine = smoothstep(0.76'f32, 0.92'f32, sin(u * 2.0'f32 + sin(v * 2.0'f32)) * cos(v * 2.0'f32))
  let motif = clamp(max(max(ogee * 0.72'f32, fleur * 0.95'f32), vine * 0.68'f32), 0.0'f32, 1.0'f32)
  let wv = sin((q[0] + q[2] * 0.6'f32) * 3200.0'f32) * sin(q[1] * 3200.0'f32)
  (motif, wv)

func goldBrocadeShader(p: ShadingPoint, s: var SurfaceResponse) {.nimcall, gcsafe, raises: [].} =
  let q = clothRestCoord(p)
  let eps = 0.00040'f32
  let m0 = brocadeMotifAt(p, q)
  var pU = p; pU.u += 0.0006'f32
  var pV = p; pV.v += 0.0006'f32
  let mU = brocadeMotifAt(pU, q + vec3(eps, 0'f32, 0'f32))
  let mV = brocadeMotifAt(pV, q + vec3(0'f32, eps, 0'f32))
  let graze = pow(1.0'f32 - saturate(p.facing), 1.9'f32)
  let silkGround = s.dye * (0.82'f32 + 0.28'f32 * graze) * (0.94'f32 + 0.08'f32 * m0.weave)
  # Antique muted champagne-gold Lyon silk thread (restrained museum luxury, never neon yellow!)
  let goldThread = lerp(vec3(0.32, 0.24, 0.10), vec3(0.66, 0.52, 0.26), graze * 0.62'f32 + (m0.weave * 0.5'f32 + 0.5'f32) * 0.22'f32)
  s.dye = lerp(silkGround, goldThread, m0.motif * 0.84'f32)
  s.metal = m0.motif * 0.58'f32
  s.roughness = clamp(lerp(0.68'f32, 0.26'f32, m0.motif) - graze * 0.08'f32, 0.20'f32, 0.86'f32)
  s.sheen = lerp(0.54'f32, 0.88'f32, m0.motif)
  applyClothBump(p, s, m0.motif * 0.00050'f32 + m0.weave * 0.00009'f32,
                 mU.motif * 0.00050'f32 + mU.weave * 0.00009'f32,
                 mV.motif * 0.00050'f32 + mV.weave * 0.00009'f32, eps, 1.10'f32)

func tweedHeightAt(q: Vec3): float32 {.inline, raises: [].} =
  let chev = abs(arcsin(sin(220.0'f32 * (q[0] + 0.52'f32 * q[2]))))
  let twill = cos(1650.0'f32 * q[1] + chev * 6.0'f32)
  let slub = fbm3(q * 340.0'f32, 2, seed = 617'u32)
  twill * 0.00026'f32 + slub * 0.00022'f32

func donegalTweedShader(p: ShadingPoint, s: var SurfaceResponse) {.nimcall, gcsafe, raises: [].} =
  let q = clothRestCoord(p)
  let eps = 0.00045'f32
  let h0 = tweedHeightAt(q)
  let hU = tweedHeightAt(q + vec3(eps, 0'f32, 0'f32))
  let hV = tweedHeightAt(q + vec3(0'f32, eps, 0'f32))
  let chev = abs(arcsin(sin(220.0'f32 * (q[0] + 0.52'f32 * q[2]))))
  let twill = cos(1650.0'f32 * q[1] + chev * 6.0'f32)
  let nepA = smoothstep(0.84'f32, 0.96'f32, valueNoise3(q * 210.0'f32, seed = 641'u32) * 0.5'f32 + 0.5'f32)
  let nepB = smoothstep(0.86'f32, 0.97'f32, valueNoise3(q * 260.0'f32, seed = 683'u32) * 0.5'f32 + 0.5'f32)
  var c = s.dye * (0.90'f32 + 0.18'f32 * twill)
  c = lerp(c, vec3(0.48, 0.34, 0.16), nepA * 0.72'f32) # warm ochre Donegal wool nep
  c = lerp(c, vec3(0.32, 0.12, 0.08), nepB * 0.62'f32) # russet heather wool nep
  let graze = pow(1.0'f32 - saturate(p.facing), 2.4'f32)
  s.dye = c + vec3(0.055, 0.050, 0.042) * graze
  s.roughness = clamp(0.88'f32 - 0.12'f32 * twill, 0.68'f32, 0.96'f32)
  s.sheen = 0.42'f32
  applyClothBump(p, s, h0, hU, hV, eps, 1.15'f32)

func baratheaWoolShader(p: ShadingPoint, s: var SurfaceResponse) {.nimcall, gcsafe, raises: [].} =
  let q = clothRestCoord(p)
  let eps = 0.0004'f32
  let rib0 = cos(1920.0'f32 * (q[0] + q[1] * 0.82'f32 + q[2] * 0.48'f32))
  let ribU = cos(1920.0'f32 * (q[0] + eps + q[1] * 0.82'f32 + q[2] * 0.48'f32))
  let ribV = cos(1920.0'f32 * (q[0] + (q[1] + eps) * 0.82'f32 + q[2] * 0.48'f32))
  let graze = pow(1.0'f32 - saturate(p.facing), 2.3'f32)
  # Subtle woven silk tuxedo galon stripe along outer trouser seam (`p.u` near 0.25 or 0.75)
  let galonD = min(abs(p.u - 0.25'f32), abs(p.u - 0.75'f32))
  let galon = 1.0'f32 - smoothstep(0.012'f32, 0.018'f32, galonD)
  var c = s.dye * (0.92'f32 + 0.12'f32 * rib0) + s.dye * (0.35'f32 * graze)
  c = lerp(c, s.dye * 0.55'f32 + vec3(0.015, 0.018, 0.024) * (0.5'f32 + graze), galon * 0.82'f32)
  s.dye = c
  s.roughness = clamp(lerp(0.76'f32 - 0.08'f32 * rib0, 0.26'f32, galon), 0.22'f32, 0.90'f32)
  s.sheen = lerp(0.32'f32, 0.78'f32, galon)
  applyClothBump(p, s, rib0 * 0.00018'f32, ribU * 0.00018'f32, ribV * 0.00018'f32, eps, 0.95'f32)

func silkJacquardShader(p: ShadingPoint, s: var SurfaceResponse) {.nimcall, gcsafe, raises: [].} =
  let q = clothRestCoord(p)
  let eps = 0.00035'f32
  let r0 = sin(2400.0'f32 * (q[0] * 0.75'f32 + q[1]))
  let rU = sin(2400.0'f32 * ((q[0] + eps) * 0.75'f32 + q[1]))
  let rV = sin(2400.0'f32 * (q[0] * 0.75'f32 + q[1] + eps))
  let graze = pow(1.0'f32 - saturate(p.facing), 1.8'f32)
  s.dye = s.dye * (0.86'f32 + 0.28'f32 * graze + 0.07'f32 * r0)
  s.roughness = clamp(0.34'f32 - 0.12'f32 * graze, 0.18'f32, 0.56'f32)
  s.sheen = 0.85'f32
  applyClothBump(p, s, r0 * 0.00012'f32, rU * 0.00012'f32, rV * 0.00012'f32, eps, 0.75'f32)

func cordovanLeatherShader(p: ShadingPoint, s: var SurfaceResponse) {.nimcall, gcsafe, raises: [].} =
  let q = clothRestCoord(p)
  let eps = 0.0004'f32
  let g0 = voronoi2((q[0] + q[2] * 0.7'f32) * 320.0'f32, (q[1] + q[2] * 0.6'f32) * 320.0'f32, jitter = 0.84'f32, seed = 811'u32)
  let gU = voronoi2((q[0] + eps + q[2] * 0.7'f32) * 320.0'f32, (q[1] + q[2] * 0.6'f32) * 320.0'f32, jitter = 0.84'f32, seed = 811'u32)
  let gV = voronoi2((q[0] + q[2] * 0.7'f32) * 320.0'f32, (q[1] + eps + q[2] * 0.6'f32) * 320.0'f32, jitter = 0.84'f32, seed = 811'u32)
  let p0 = smoothstep(0.08'f32, 0.36'f32, g0.edgeDist)
  let pU = smoothstep(0.08'f32, 0.36'f32, gU.edgeDist)
  let pV = smoothstep(0.08'f32, 0.36'f32, gV.edgeDist)
  let burnish = saturate(p.normal.rawVec3[1] * 0.75'f32 + 0.25'f32)
  s.dye = lerp(s.dye * 0.72'f32, s.dye * 1.45'f32 + vec3(0.04, 0.012, 0.006), burnish * 0.55'f32) * (0.86'f32 + 0.18'f32 * p0)
  s.roughness = clamp(0.22'f32 + (1.0'f32 - p0) * 0.18'f32 + (1.0'f32 - burnish) * 0.16'f32, 0.14'f32, 0.62'f32)
  s.coat = 0.42'f32 * burnish
  s.coatRoughness = 0.12'f32
  applyClothBump(p, s, p0 * 0.00022'f32, pU * 0.00022'f32, pV * 0.00022'f32, eps, 0.90'f32)

# ---------------------------------------------------------------------------
# 2. Built-In Physics-Coupled Couture Fabrics (Physics + Shader Unified!)
# ---------------------------------------------------------------------------
func burgundyCrushedVelvet*(): CoutureFabric =
  ## Heavy silk-pile burgundy velvet: heavy drape, deep supple folds, high friction, luminous pile sheen.
  let dye = vec3(0.072, 0.006, 0.012)
  CoutureFabric(
    name: "burgundyCrushedVelvet",
    swatch: suiting(dye, SuitWeave.plain, weight = 1.46'f32, flex = 0.74'f32,
                    roughness = 0.86'f32, sheen = 0.92'f32, stretch = 0.88'f32, grip = 1.26'f32),
    legPattern: trouserPattern(easeMm = 16'f32, massKg = 0.62'f32, stretch = 0.000035'f32, bend = 0.009'f32),
    finish: enamel(dye, 0'f32, 0.86'f32, sheen = 0.92'f32).coated(shader = velvetPileShader)
  )

func midnightGoldBrocade*(): CoutureFabric =
  ## Crisp Baroque midnight-silk & metallic 22k gold-thread jacquard damask (holds sculptural folds!).
  let dye = vec3(0.012, 0.020, 0.048)
  CoutureFabric(
    name: "midnightGoldBrocade",
    swatch: suiting(dye, SuitWeave.twill, weight = 1.24'f32, flex = 0.44'f32,
                    roughness = 0.56'f32, sheen = 0.65'f32, stretch = 0.55'f32, grip = 1.12'f32),
    legPattern: trouserPattern(easeMm = 15'f32, massKg = 0.56'f32, stretch = 0.000024'f32, bend = 0.006'f32),
    finish: enamel(dye, 0'f32, 0.58'f32, sheen = 0.65'f32).coated(shader = goldBrocadeShader)
  )

func emeraldVelvetDamask*(): CoutureFabric =
  ## Deep Venetian emerald velvet with heavy fluid physics & luminous grazing sheen.
  let dye = vec3(0.006, 0.052, 0.032)
  CoutureFabric(
    name: "emeraldVelvetDamask",
    swatch: suiting(dye, SuitWeave.plain, weight = 1.42'f32, flex = 0.76'f32,
                    roughness = 0.85'f32, sheen = 0.90'f32, stretch = 0.90'f32, grip = 1.22'f32),
    legPattern: trouserPattern(easeMm = 16'f32, massKg = 0.60'f32, stretch = 0.000035'f32, bend = 0.009'f32),
    finish: enamel(dye, 0'f32, 0.85'f32, sheen = 0.90'f32).coated(shader = velvetPileShader)
  )

func heritageDonegalTweed*(): CoutureFabric =
  ## Dense heavy Scottish/Irish hand-loomed tweed with colored Donegal wool neps & sturdy drape.
  let dye = vec3(0.088, 0.072, 0.052)
  CoutureFabric(
    name: "heritageDonegalTweed",
    swatch: suiting(dye, SuitWeave.herringbone, weight = 1.54'f32, flex = 0.56'f32,
                    roughness = 0.88'f32, sheen = 0.36'f32, stretch = 0.72'f32, grip = 1.34'f32),
    legPattern: trouserPattern(easeMm = 16'f32, massKg = 0.66'f32, stretch = 0.000028'f32, bend = 0.007'f32),
    finish: enamel(dye, 0'f32, 0.88'f32, sheen = 0.38'f32).coated(shader = donegalTweedShader)
  )

func savileBaratheaWool*(dye = vec3(0.018, 0.022, 0.032)): CoutureFabric =
  ## Tailored Savile Row worsted wool with pressed crease line & woven satin tuxedo side-galon.
  CoutureFabric(
    name: "savileBaratheaWool",
    swatch: suiting(dye, SuitWeave.twill, weight = 1.08'f32, flex = 0.88'f32,
                    roughness = 0.74'f32, sheen = 0.32'f32, stretch = 0.88'f32, grip = 1.04'f32),
    legPattern: trouserPattern(easeMm = 15'f32, massKg = 0.52'f32, stretch = 0.000036'f32, bend = 0.010'f32,
                               line = trouserLine(402, 464, pressMm = 5.0'f32, breakMm = 7.0'f32)),
    finish: enamel(dye, 0'f32, 0.74'f32, sheen = 0.32'f32).coated(shader = baratheaWoolShader)
  )

func champagneSilkJacquard*(dye = vec3(0.44, 0.36, 0.24)): CoutureFabric =
  ## High-sheen woven silk twill for lapels, waistcoats, and cravats.
  CoutureFabric(
    name: "champagneSilkJacquard",
    swatch: suiting(dye, SuitWeave.twill, weight = 0.74'f32, flex = 1.38'f32,
                    roughness = 0.34'f32, sheen = 0.85'f32, stretch = 0.92'f32, grip = 0.76'f32),
    legPattern: trouserPattern(easeMm = 14'f32, massKg = 0.38'f32),
    finish: enamel(dye, 0'f32, 0.34'f32, sheen = 0.85'f32).coated(shader = silkJacquardShader)
  )

func florentineCordovanLeather*(dye = vec3(0.056, 0.014, 0.010)): Finish =
  ## Burnished museum oxblood-cordovan calfskin leather for Oxford shoes & leather straps.
  enamel(dye, 0'f32, 0.26'f32, coat = 0.38'f32, coatRoughness = 0.14'f32).coated(shader = cordovanLeatherShader)

# ---------------------------------------------------------------------------
# 3. Live Simulated Cloth Surface Sampler & 3D Couture Hardware/Trim Builders
# ---------------------------------------------------------------------------
proc sampleClothSurface*(mesh: Mesh, targetU, targetV: float32): ClothSurfaceSample =
  ## Queries ANY live physics-deformed UV-mapped cloth `Mesh` (`coat`, `sleeve-1`, `sleeve1`,
  ## `trouser*`) at `(targetU, targetV)` in `[0, 1]^2`, returning the exact live deformed 3D
  ## position, unit outward surface normal, and tangent basis `(tangentU, tangentV)`.
  let uWrap = if mesh.wrapU: (targetU - floor(targetU)) else: clamp(targetU, 0.0'f32, 1.0'f32)
  let vClamped = clamp(targetV, 0.0'f32, 1.0'f32)
  # Locate closest triangle in UV space (fast exact barycentric interpolation on live cloth mesh!)
  var bestIdx = 0
  var bestDist = 1e30'f32
  var bestBary = [1.0'f32, 0.0'f32, 0.0'f32]
  for ti, tri in mesh.triangles:
    let uv0 = mesh.uv[tri[0]]
    let uv1 = mesh.uv[tri[1]]
    let uv2 = mesh.uv[tri[2]]
    let cu = (uv0[0] + uv1[0] + uv2[0]) * (1.0'f32 / 3.0'f32)
    let cv = (uv0[1] + uv1[1] + uv2[1]) * (1.0'f32 / 3.0'f32)
    var du = uWrap - cu
    if mesh.wrapU:
      if du > 0.5'f32: du -= 1.0'f32
      elif du < -0.5'f32: du += 1.0'f32
    let dv = vClamped - cv
    let d2 = du * du + dv * dv
    if d2 < bestDist:
      # Compute barycentric coords in UV
      let e1u = uv1[0] - uv0[0]; let e1v = uv1[1] - uv0[1]
      let e2u = uv2[0] - uv0[0]; let e2v = uv2[1] - uv0[1]
      let det = e1u * e2v - e1v * e2u
      if abs(det) > 1e-10'f32:
        let pu = uWrap - uv0[0]; let pv = vClamped - uv0[1]
        let b1 = (pu * e2v - pv * e2u) / det
        let b2 = (e1u * pv - e1v * pu) / det
        let b0 = 1.0'f32 - b1 - b2
        if b0 >= -0.05'f32 and b1 >= -0.05'f32 and b2 >= -0.05'f32:
          bestIdx = ti
          bestDist = -1.0'f32 # exact containing triangle found!
          bestBary = [clamp(b0, 0'f32, 1'f32), clamp(b1, 0'f32, 1'f32), clamp(b2, 0'f32, 1'f32)]
          let sB = bestBary[0] + bestBary[1] + bestBary[2]
          if sB > 1e-6'f32:
            bestBary[0] /= sB; bestBary[1] /= sB; bestBary[2] /= sB
          break
      bestIdx = ti
      bestDist = d2
      bestBary = [1.0'f32 / 3.0'f32, 1.0'f32 / 3.0'f32, 1.0'f32 / 3.0'f32]

  let tri = mesh.triangles[bestIdx]
  let p0 = mesh.vertices[tri[0]].rawVec3
  let p1 = mesh.vertices[tri[1]].rawVec3
  let p2 = mesh.vertices[tri[2]].rawVec3
  let n0 = mesh.normals[tri[0]].rawVec3
  let n1 = mesh.normals[tri[1]].rawVec3
  let n2 = mesh.normals[tri[2]].rawVec3
  let pos = p0 * bestBary[0] + p1 * bestBary[1] + p2 * bestBary[2]
  let nRaw = n0 * bestBary[0] + n1 * bestBary[1] + n2 * bestBary[2]
  let nrm = if length(nRaw) > 1e-6'f32: unit(nRaw) else: vec3(0, 0, 1)

  # Derive live orthonormal (tangentU, tangentV) from triangle UV Jacobian
  let uv0 = mesh.uv[tri[0]]; let uv1 = mesh.uv[tri[1]]; let uv2 = mesh.uv[tri[2]]
  let dU1 = uv1[0] - uv0[0]; let dV1 = uv1[1] - uv0[1]
  let dU2 = uv2[0] - uv0[0]; let dV2 = uv2[1] - uv0[1]
  let dp1 = p1 - p0; let dp2 = p2 - p0
  let det = dU1 * dV2 - dU2 * dV1
  var tU, tV: Vec3
  if abs(det) > 1e-10'f32:
    let invD = 1.0'f32 / det
    let rawU = (dp1 * dV2 - dp2 * dV1) * invD
    let projU = rawU - nrm * dot(rawU, nrm)
    tU = if length(projU) > 1e-6'f32: unit(projU) else: tangentFrame(nrm).t
  else:
    tU = tangentFrame(nrm).t
  tV = unit(cross(nrm, tU))
  ClothSurfaceSample(pos: pos, normal: nrm, tangentU: tU, tangentV: tV)

func surfaceFramePose*(s: ClothSurfaceSample, normalOffset = 0.0'f32): Pose =
  ## Builds a right-handed `Pose` anchored at `s.pos + s.normal * normalOffset` with
  ## local +X = tangentU, +Y = tangentV, +Z = outward cloth normal!
  let p = s.pos + s.normal * normalOffset
  Pose(cols: [
    [s.tangentU[0], s.tangentU[1], s.tangentU[2], 0'f32],
    [s.tangentV[0], s.tangentV[1], s.tangentV[2], 0'f32],
    [s.normal[0],   s.normal[1],   s.normal[2],   0'f32],
    [p[0],          p[1],          p[2],          1'f32]
  ])

proc coutureCrestButtonMesh*(radius = 0.0095'f32): Mesh =
  ## Sculpted museum-grade embossed brass crest button (turned bevelled dome + raised rim
  ## + central engraved relief boss via `creaseNormals` — replaces flat squashed balls!).
  const stations = [
    (0.0008'f32, 0.0000'f32), (0.55'f32, 0.0000'f32), (0.96'f32, 0.0012'f32),
    (1.00'f32, 0.0022'f32),   (0.92'f32, 0.0036'f32), (0.78'f32, 0.0038'f32),
    (0.72'f32, 0.0029'f32),   (0.45'f32, 0.0044'f32), (0.20'f32, 0.0049'f32),
    (0.0008'f32, 0.0050'f32)
  ]
  let rows = stations.len - 1
  # Build in +Z outward button frame (revolve around Z) with 8-lobed floral crest embossing!
  let raw = patch(28, rows, proc(u, v: float32): Point[Local] =
    let ang = u * Turn
    let fIdx = v * float32(rows)
    let i0 = min(rows - 1, int(floor(fIdx)))
    let t = fIdx - float32(i0)
    let rFrac = stations[i0][0] + (stations[i0 + 1][0] - stations[i0][0]) * t
    var z = stations[i0][1] + (stations[i0 + 1][1] - stations[i0][1]) * t
    # Subtle 8-petal heraldic relief on the inner dome
    if rFrac > 0.15'f32 and rFrac < 0.72'f32 and z > 0.0025'f32:
      z += 0.00055'f32 * sin(ang * 8.0'f32) * sin(clamp((rFrac - 0.15'f32) / 0.57'f32, 0'f32, 1'f32) * float32(PI))
    let r = max(0.0001'f32, radius * rFrac)
    localPoint(r * cos(ang), r * sin(ang), z), wrapU = true, wrapV = false)
  result = creaseNormals(raw, 40.0'f32)
  result.validate()

proc braidedCordTubeMesh*(pts, nrms: openArray[Vec3], radius = 0.0026'f32, twistTurns = 14.0'f32): Mesh =
  ## Sweeps a 3D twisted metallic passementerie cord directly along live cloth surface points!
  let n = pts.len
  if n < 2 or nrms.len != n:
    raise newException(ValueError, "braidedCordTubeMesh needs matching pts and nrms (>= 2)")
  var rings = newSeq[seq[Point[Local]]](n)
  for i in 0..<n:
    let pPrev = pts[max(0, i - 1)]
    let pNext = pts[min(n - 1, i + 1)]
    let tVec = unit(pNext - pPrev)
    let rawN = nrms[i]
    let nProj = rawN - tVec * dot(rawN, tVec)
    let nVec = if length(nProj) > 1e-5'f32: unit(nProj) else: tangentFrame(tVec).t
    let bVec = unit(cross(tVec, nVec))
    let twist = float32(i) / float32(max(1, n - 1)) * Turn * twistTurns
    var ring = newSeq[Point[Local]](10)
    for k in 0..<10:
      let th = float32(k) / 10.0'f32 * Turn
      # 2-strand helical braid profile modulation!
      let r = radius * (1.0'f32 + 0.18'f32 * cos(2.0'f32 * (th + twist)))
      let q = pts[i] + bVec * (cos(th) * r) + nVec * (sin(th) * r)
      ring[k] = localPoint(q[0], q[1], q[2])
    rings[i] = ring
  result = loft(rings, closed = true)
  result.validate()

proc addCoutureChestFrogging*(art: var Sculpture, coatSite: Mount, coatMesh: Mesh,
                              braidFinish, buttonFinish: Finish,
                              rows = 4, vStart = 0.42'f32, vEnd = 0.72'f32) =
  ## Anchors paired symmetric 3D braided gold passementerie frogging cords & embossed brass
  ## crest buttons directly onto the LIVE simulated `coatMesh` chest surface!
  let btn = coutureCrestButtonMesh(0.0085'f32)
  for r in 0..<rows:
    let frac = if rows == 1: 0.5'f32 else: float32(r) / float32(rows - 1)
    let vCenter = vStart + (vEnd - vStart) * frac
    let uSpan = 0.082'f32 - 0.012'f32 * frac # tapers subtly toward the waist!
    for sIdx, sgn in [-1'f32, 1'f32]:
      # Sample curved frogging loop across live cloth surface (`u` from near placket out to chest)
      var pts, nrms: seq[Vec3]
      let uBase = if sgn < 0: 0.036'f32 else: 1.0'f32 - 0.036'f32
      let uDir = if sgn < 0: 1.0'f32 else: -1.0'f32
      const steps = 16
      for k in 0..steps:
        let t = float32(k) / float32(steps)
        let u = uBase + uDir * uSpan * t
        # Classic curved Hussar/Romantic passementerie flourish loop at the outer end
        let dv = 0.0085'f32 * sin(t * float32(PI) * 2.0'f32)
        let s = sampleClothSurface(coatMesh, u, vCenter + dv)
        pts.add s.pos + s.normal * 0.0038'f32
        nrms.add s.normal
      art.put(coatSite, "frog_cord_" & $r & "_" & $sIdx, braidedCordTubeMesh(pts, nrms, 0.0024'f32, 12.0'f32), braidFinish)
      # Embossed brass crest toggle button at outer anchor + placket button at inner end
      let sOuter = sampleClothSurface(coatMesh, uBase + uDir * uSpan, vCenter)
      art.put(coatSite, "frog_btn_out_" & $r & "_" & $sIdx, btn, buttonFinish, surfaceFramePose(sOuter, 0.0032'f32))
      let sInner = sampleClothSurface(coatMesh, uBase, vCenter)
      art.put(coatSite, "frog_btn_in_" & $r & "_" & $sIdx, btn, buttonFinish, surfaceFramePose(sInner, 0.0034'f32))

proc addCoutureShoulderEpaulettes*(art: var Sculpture, coatSite: Mount, coatMesh: Mesh,
                                   braidFinish, buttonFinish: Finish) =
  ## Anchors paired 3D braided gold shoulder epaulettes & anchor buttons directly onto the
  ## live simulated flat shoulder ridges (`v = 0.14..0.24`, seated cleanly clear of the collar)!
  let btn = coutureCrestButtonMesh(0.0074'f32)
  for sIdx, uCenter in [0.245'f32, 0.755'f32]:
    for strand in [-1'f32, 0'f32, 1'f32]:
      var pts, nrms: seq[Vec3]
      for k in 0..14:
        let t = float32(k) / 14.0'f32
        let u = uCenter + strand * 0.013'f32 * (0.75'f32 + 0.45'f32 * t)
        let v = 0.135'f32 + 0.115'f32 * t
        let s = sampleClothSurface(coatMesh, u, v)
        pts.add s.pos + s.normal * 0.0038'f32
        nrms.add s.normal
      art.put(coatSite, "epaulette_" & $sIdx & "_" & $int(strand + 1),
              braidedCordTubeMesh(pts, nrms, 0.0023'f32, 10.0'f32), braidFinish)
    let sBtn = sampleClothSurface(coatMesh, uCenter, 0.148'f32)
    art.put(coatSite, "epaulette_btn_" & $sIdx, btn, buttonFinish, surfaceFramePose(sBtn, 0.0040'f32))

proc addCoutureCuffTrim*(art: var Sculpture, sleeveSite: Mount, sleeveMesh: Mesh,
                         braidFinish, buttonFinish: Finish, isLeft: bool) =
  ## Wraps two parallel 3D braided metallic cuff bands + 3 embossed brass surgeon's cuff
  ## buttons around a LIVE simulated moving sleeve (`sleeve-1` / `sleeve1`)!
  for bIdx, vBand in [0.915'f32, 0.955'f32]:
    var pts, nrms: seq[Vec3]
    const ringSteps = 32
    for k in 0..ringSteps:
      let u = float32(k) / float32(ringSteps)
      let s = sampleClothSurface(sleeveMesh, u, vBand)
      pts.add s.pos + s.normal * 0.0030'f32
      nrms.add s.normal
    art.put(sleeveSite, "cuff_braid_" & $bIdx, braidedCordTubeMesh(pts, nrms, 0.0021'f32, 22.0'f32), braidFinish)
  # 3 embossed brass surgeon's cuff buttons aligned along the outer lateral forearm!
  let btn = coutureCrestButtonMesh(0.0068'f32)
  let uOuter = if isLeft: 0.74'f32 else: 0.26'f32
  for k in 0..<3:
    let vB = 0.855'f32 + float32(k) * 0.038'f32
    let s = sampleClothSurface(sleeveMesh, uOuter, vB)
    art.put(sleeveSite, "cuff_btn_" & $k, btn, buttonFinish, surfaceFramePose(s, 0.0028'f32))

proc addCoutureHemPiping*(art: var Sculpture, coatSite: Mount, coatMesh: Mesh,
                          braidFinish: Finish) =
  ## Sweeps a continuous 3D metallic soutache piping cord along the live undulating coat hem!
  var pts, nrms: seq[Vec3]
  const steps = 48
  for k in 0..steps:
    let u = 0.03'f32 + 0.94'f32 * (float32(k) / float32(steps))
    let s = sampleClothSurface(coatMesh, u, 0.985'f32)
    pts.add s.pos + s.normal * 0.0030'f32
    nrms.add s.normal
  art.put(coatSite, "hem_piping", braidedCordTubeMesh(pts, nrms, 0.0023'f32, 36.0'f32), braidFinish)

# ---------------------------------------------------------------------------
# 4. Outfit Bridge (`toOutfit`) & Live Physics Couture Application (`applyCouture`)
# ---------------------------------------------------------------------------
func toOutfit*(spec: CoutureOutfitSpec): Outfit =
  ## Compiles a `CoutureOutfitSpec` into a physics-ready `wardroberack.Outfit` so
  ## `prepareActor(...).dressed(spec.toOutfit())` simulates the exact fabric weight,
  ## bending flex, stretch, friction, and trouser crease press in XPBD!
  assemble(
    upperPiece(garment(spec.cut, patterns[spec.cut], spec.coatFabric.swatch, spec.support),
               spec.fit, spec.coatFabric.swatch, spec.detail),
    trouserPiece(spec.trouserFabric.legPattern, spec.trouserFabric.finish.base),
    shoePair(spec.shoeFinish.base, spec.shoeFinish.roughness)
  )

func toPose(a: Affine[Local, World]): Pose {.inline.} =
  Pose(cols: a.cols)

proc applyCouture*(art: var Sculpture, actorPrefix: string, spec: CoutureOutfitSpec) =
  ## Upgrades a live physics-simulated actor's garment meshes in `art` (matching `actorPrefix`,
  ## e.g. `"/edrinVale"` or `"/coutureHero"`) with rest-space couture fabrics AND anchors
  ## 3D live-physics couture trims & embossed hardware directly onto the simulated cloth!
  var coatIdx = -1
  var sleeveRIdx = -1
  var sleeveLIdx = -1
  var buttonReplacements: seq[tuple[path: string, pose: Pose]]

  for i in 0..<art.pieces.len:
    let idStr = art.pieces[i].id.string
    if not idStr.startsWith(actorPrefix & "/") and idStr != actorPrefix:
      continue
    let tail = idStr.rsplit('/', maxsplit = 1)[^1]
    if tail == "coat" or tail == "tunic":
      art.pieces[i].finish = spec.coatFabric.finish
      coatIdx = i
    elif tail == "sleeve-1":
      art.pieces[i].finish = spec.coatFabric.finish
      sleeveRIdx = i
    elif tail == "sleeve1":
      art.pieces[i].finish = spec.coatFabric.finish
      sleeveLIdx = i
    elif tail in ["face", "return0", "return1", "roll", "stand", "turnDown"] and ("lapel" in idStr or "tailoring/" in idStr):
      art.pieces[i].finish = spec.lapelFabric.finish
    elif tail in ["placket", "welt", "bellows", "flap", "underFlap", "gusset0", "gusset1", "strap", "facing-1", "facing1", "patch"]:
      art.pieces[i].finish = spec.coatFabric.finish
    elif tail in ["tie", "knot"]:
      art.pieces[i].finish = champagneSilkJacquard(vec3(0.28, 0.035, 0.045)).finish
    elif tail in ["seat", "trouser0", "trouser1"]:
      art.pieces[i].finish = spec.trouserFabric.finish
    elif tail == "upper":
      art.pieces[i].finish = spec.shoeFinish
    elif tail == "rim" and "button" in idStr:
      if ctCrestButtons in spec.trims:
        art.pieces[i].finish = spec.hardwareFinish
        buttonReplacements.add (idStr, art.pieces[i].toWorld.toPose)
    elif tail in ["inset", "thread-1", "thread1"] and "button" in idStr:
      if ctCrestButtons in spec.trims:
        art.pieces[i].finish = spec.hardwareFinish

  # Replace flat enamel buttons with sculpted embossed brass crest buttons at exact live poses!
  if ctCrestButtons in spec.trims and buttonReplacements.len > 0:
    let crestBtn = coutureCrestButtonMesh(0.0095'f32)
    let btnRoot = root().child(actorPrefix.strip(chars = {'/'}) & "_couture_btns", identity[Local, Local]())
    for bIdx, br in buttonReplacements:
      # Strip the 8mm x 8mm x 3mm sphere stretch baked into tailoring's button pose so our
      # real-scale embossed crest button renders at true 9.5mm physical radius!
      let c0 = unit(vec3(br.pose.cols[0][0], br.pose.cols[0][1], br.pose.cols[0][2]))
      let c1 = unit(vec3(br.pose.cols[1][0], br.pose.cols[1][1], br.pose.cols[1][2]))
      let c2 = unit(cross(c0, c1))
      let uPose = Pose(cols: [
        [c0[0], c0[1], c0[2], 0'f32],
        [c1[0], c1[1], c1[2], 0'f32],
        [c2[0], c2[1], c2[2], 0'f32],
        br.pose.cols[3]
      ])
      art.put(btnRoot, "crest_" & $bIdx, crestBtn, spec.hardwareFinish, uPose)

  # Anchor 3D live-physics trims directly onto the simulated coat & sleeve meshes!
  let baseTag = actorPrefix.strip(chars = {'/'}) & "_couture"
  if coatIdx >= 0:
    let coatMesh = art.pieces[coatIdx].mesh
    let coatSite = root().child(baseTag & "_coat", art.pieces[coatIdx].toWorld.toPose)
    if ctChestFrogging in spec.trims:
      let vStart = if spec.cut == tweed: 0.56'f32 else: 0.34'f32
      let vEnd   = if spec.cut == tweed: 0.80'f32 else: 0.68'f32
      let nRows  = if spec.cut == tweed: 3 else: 4
      art.addCoutureChestFrogging(coatSite, coatMesh, spec.hardwareFinish, spec.hardwareFinish,
                                  rows = nRows, vStart = vStart, vEnd = vEnd)
    if ctEpaulettes in spec.trims:
      art.addCoutureShoulderEpaulettes(coatSite, coatMesh, spec.hardwareFinish, spec.hardwareFinish)
    if ctHemPiping in spec.trims:
      art.addCoutureHemPiping(coatSite, coatMesh, spec.hardwareFinish)

  if ctCuffButtons in spec.trims:
    if sleeveRIdx >= 0:
      let sSite = root().child(baseTag & "_cuffR", art.pieces[sleeveRIdx].toWorld.toPose)
      art.addCoutureCuffTrim(sSite, art.pieces[sleeveRIdx].mesh, spec.hardwareFinish, spec.hardwareFinish, isLeft = false)
    if sleeveLIdx >= 0:
      let sSite = root().child(baseTag & "_cuffL", art.pieces[sleeveLIdx].toWorld.toPose)
      art.addCoutureCuffTrim(sSite, art.pieces[sleeveLIdx].mesh, spec.hardwareFinish, spec.hardwareFinish, isLeft = true)

# ---------------------------------------------------------------------------
# 5. Compile-Time Validated `coutureOutfit` Macro & Built-In Romantic Looks
# ---------------------------------------------------------------------------
macro coutureOutfit*(head: untyped, body: untyped): untyped =
  ## Declarative compile-time checked haute-couture wardrobe macro.
  ## Generates a zero-overhead `func <name>(): CoutureOutfitSpec` whose `.toOutfit()`
  ## drives live XPBD cloth physics and whose `applyCouture()` anchors 3D trims to the live cloth!
  var isPub = false
  var nameNode: NimNode
  if head.kind == nnkIdent:
    nameNode = head
  elif head.kind in {nnkCommand, nnkCall} and head.len == 2 and head[0].kind == nnkIdent and head[0].strVal == "pub":
    isPub = true; nameNode = head[1]
  elif head.kind == nnkPostfix and head.len == 2 and head[0].strVal == "*":
    isPub = true; nameNode = head[1]
  else:
    error("Expected `coutureOutfit <name>:` or `coutureOutfit pub <name>:`", head)

  if body.kind != nnkStmtList or body.len == 0:
    error("coutureOutfit body cannot be empty", body)

  let specSym = genSym(nskVar, "cSpec")
  let nameLit = newLit(nameNode.strVal)
  var stmts = newStmtList()
  stmts.add quote do:
    var `specSym` = CoutureOutfitSpec(
      name: `nameLit`,
      cut: CoatCut.tweed,
      fit: fitProfile(chest = 18, waist = 16, hem = 17, front = 18, blade = 13, shortenFront = 5,
                      sleeve = 6, crown = 2.88, underarm = 5.40, scye = 0.58, roll = 9),
      support: ShoulderSupport.responsive,
      detail: GarmentDetail.standard,
      coatFabric: burgundyCrushedVelvet(),
      lapelFabric: burgundyCrushedVelvet(),
      trouserFabric: savileBaratheaWool(),
      shoeFinish: florentineCordovanLeather(),
      hardwareFinish: gildedAntiqueBoleGold(),
      trims: {ctCrestButtons, ctChestFrogging, ctCuffButtons}
    )

  var seen = initHashSet[string]()
  for st in body:
    if st.kind == nnkCommentStmt: continue
    if st.kind != nnkAsgn or st[0].kind != nnkIdent:
      error("Expected `field = value` inside coutureOutfit", st)
    let k = st[0].strVal
    if seen.containsOrIncl(k):
      error("Duplicate coutureOutfit field `" & k & "`", st)
    let v = st[1]
    case k
    of "cut":
      stmts.add quote do:
        `specSym`.cut = `v`
    of "fit":
      stmts.add quote do:
        `specSym`.fit = `v`
    of "support":
      stmts.add quote do:
        `specSym`.support = `v`
    of "detail":
      stmts.add quote do:
        `specSym`.detail = `v`
    of "coatFabric":
      stmts.add quote do:
        `specSym`.coatFabric = `v`
    of "lapelFabric":
      stmts.add quote do:
        `specSym`.lapelFabric = `v`
    of "trouserFabric":
      stmts.add quote do:
        `specSym`.trouserFabric = `v`
    of "shoeFinish":
      stmts.add quote do:
        `specSym`.shoeFinish = `v`
    of "hardware":
      stmts.add quote do:
        `specSym`.hardwareFinish = `v`
    of "trims":
      stmts.add quote do:
        `specSym`.trims = `v`
    else:
      error("Unknown coutureOutfit directive `" & k & "`", st)

  let fnName = if isPub: postfix(nameNode, "*") else: nameNode
  result = quote do:
    func `fnName`(): CoutureOutfitSpec =
      `stmts`
      `specSym`

# Built-in signature Romantic / museum-grade physics-coupled couture presets!
coutureOutfit pub parisianBrocadeTailcoat:
  cut = CoatCut.tweed
  coatFabric = midnightGoldBrocade()
  lapelFabric = burgundyCrushedVelvet()
  trouserFabric = savileBaratheaWool()
  shoeFinish = florentineCordovanLeather()
  hardware = gildedAntiqueBoleGold()
  trims = {ctCrestButtons, ctCuffButtons, ctHemPiping}

coutureOutfit pub romanticVelvetFrockCoat:
  cut = CoatCut.uniform
  coatFabric = burgundyCrushedVelvet()
  lapelFabric = midnightGoldBrocade()
  trouserFabric = savileBaratheaWool(vec3(0.022, 0.024, 0.028))
  shoeFinish = florentineCordovanLeather()
  hardware = gildedAntiqueBoleGold()
  trims = {ctCrestButtons, ctChestFrogging, ctEpaulettes, ctCuffButtons, ctHemPiping}

coutureOutfit pub heritageDonegalCoat:
  cut = CoatCut.tweed
  coatFabric = heritageDonegalTweed()
  lapelFabric = heritageDonegalTweed()
  trouserFabric = savileBaratheaWool(vec3(0.042, 0.038, 0.032))
  shoeFinish = florentineCordovanLeather(vec3(0.068, 0.028, 0.012))
  hardware = gildedAntiqueBoleGold()
  trims = {ctCrestButtons, ctCuffButtons}
