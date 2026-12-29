## Arrakis Desert ("Dune: Part Two" Liwa Erg Benchmark — Greig Fraser / DNEG Standard)
##
## Engineered to match the searing broad-daylight Liwa Desert cinematography of *Dune: Part Two*:
## - ONE unforgiving broad-daylight planetary sun (`21.5 deg` elevation, `5150 K`, 4-bounce spectral GI,
##   high-contrast Greig Fraser highlight-to-shadow separation + 65mm film-out bloom, halation & grain)
## - Terrain-shadowed volumetric solar scattering (`sunScatter`) turning wind-ripped dune-crest spindrift
##   and thumper shock dust into blazing backlit golden-white plumes that drop sharply into dune shadow
## - Colossal 6-ridge cascading Liwa megadune sea (`560m × 470m` unified curvilinear crest-aligned erg,
##   razor-sharp `3.5cm` knife-edge crests, smooth-max saddles & 3D leeward avalanche slump tongues)
## - Multi-scale Liwa sand micro-physics: gossamer `11cm` bifurcating wind ripples + `3.5m` sastrugi swells
##   + physical boot-track approach trench, collapsed dry-sand thumper crater & scattered dry sand clods
## - Real 3D planar-fractured sandstone Fremen rocky overlook (`buildFracturedRockSlabMesh` slabs & scree)
##   framing the endless megadune ocean + far-horizon tabular Shield Wall veiled in blazing sunlit glare
import std/math
import ../../src/sculpt/environment
import ../../src/sculpt/[terrain, asset_craft, craft_materials]
import ../../cg/modeling_moulding_profile_nim/src/moulding_profile_lib as mp
export environment, terrain

# ---------------------------------------------------------------------------
# 1. Searing Liwa Desert Physical Rayleigh + Mie Sky Dome (Zero Horizon Step!)
# ---------------------------------------------------------------------------

const
  ArrakisBaseSunDir = unit(vec3(-0.80'f32, 0.365'f32, -0.475'f32))

proc arrakisDesertSky*(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  ## Greig Fraser *Dune: Part Two* broad-daylight Liwa sky:
  ## Scorching sun-bleached pale champagne-white dusty horizon rising into desaturated slate-azure zenith,
  ## with wide physical Mie forward-scattering solar glare and zero discontinuity across elev = 0!
  let d = ray.rawVec3
  let elev = d[1]
  let sunCos = max(0.0'f32, dot(d, ArrakisBaseSunDir))

  let horizon = lerp(vec3(0.92, 0.79, 0.62), vec3(1.55, 1.28, 0.94), pow(sunCos, 1.7'f32) * 0.68'f32)
  let zenith = vec3(0.26, 0.36, 0.50)
  var sky = lerp(horizon, zenith, smoothstep(-0.02'f32, 0.54'f32, elev))

  # Scorching forward-scattered solar glare aureole (clamped gently below horizon for warm aerial haze)
  let mieElev = smoothstep(-0.24'f32, 0.05'f32, elev)
  sky = sky + vec3(1.85, 1.44, 0.96) * (pow(sunCos, 5.0'f32) * 0.42'f32 + pow(sunCos, 38.0'f32) * 2.15'f32) * mieElev

  # Subtle high-altitude sun-bleached Sahara dust streaks above horizon
  if elev > 0.01'f32:
    let uv = vec3(d[0] / (elev + 0.18'f32) * 0.15'f32, 0.0'f32, d[2] / (elev + 0.18'f32) * 0.15'f32)
    let dustN = fbm3(uv, 4, seed = 757'u32) * 0.5'f32 + 0.5'f32
    let dustBand = smoothstep(0.30'f32, 0.82'f32, dustN) * exp(-elev * 4.8'f32) * smoothstep(0.01'f32, 0.08'f32, elev)
    sky = lerp(sky, lerp(vec3(0.96, 0.82, 0.64), vec3(1.48, 1.22, 0.88), pow(sunCos, 2.0'f32)), dustBand * 0.40'f32)
  sky

# ---------------------------------------------------------------------------
# 2. Multi-Scale Liwa Sand Micro-Physics & Fractured Wadi Rum Rock Shaders
# ---------------------------------------------------------------------------

## Authentic Liwa Desert / *Dune: Part Two* aeolian sand shader:
## - True monumental scale cues: gossamer `11–13cm` primary bifurcating wind ripples (hundreds per dune!)
##   layered over `3.5m` wind-planed megaripple swells & patchy wind-scoured smooth pockets
## - Razor-clean transition across every knife-edge crest (`varying[2] = slipMask`) onto velvety
##   high-contrast 33-deg shadowed avalanche slip-faces with faint gravity grain-flow ribbons
## - Sub-millimetre silica quartz crystal glints catching scorching broad daylight!
material pub arrakisPhotoSand:
  stationary
  base:
    albedo = vec3(0.56, 0.425, 0.285)
    roughness = 0.85
    metal = 0.0
    sheen = 0.10
  field:
    let w = world
    let churnMask = saturate(varying[0]) # 1.0 inside moving subsurface disturbance wake / collapsed trench!
    let slipMask = saturate(varying[2])
    let windRip = (1.0'f32 - slipMask) * (1.0'f32 - churnMask * 0.94'f32)

    # Fluidized cascading dry-sand shear ripples & avalanche striations inside active disturbances
    # (dry Liwa sand flows like fine silica/sugar — NEVER mud-clay Voronoi hexagons!)
    let churnFlow1 = fbm3(vec3(w[0] * 1.1'f32, w[1] * 2.2'f32, w[2] * 1.1'f32), 3, seed = 6361'u32)
    let churnFlow2 = fbm3(vec3(w[0] * 3.4'f32, w[1] * 4.5'f32, w[2] * 3.4'f32), 2, seed = 6379'u32)
    let churnBump = (churnFlow1 * 0.018'f32 + churnFlow2 * 0.0055'f32) * churnMask

    # Broad 3.5m wind-planed sastrugi / megaripple undulations (breaks up large sunlit dune faces!)
    let megaWarp = fbm3(vec3(w[0] * 0.06'f32, 0.0'f32, w[2] * 0.06'f32), 3, seed = 6397'u32)
    let megaRip = sin(w[0] * 0.85'f32 + w[2] * 1.45'f32 + megaWarp * 3.8'f32) * 0.5'f32 + 0.5'f32

    # Organic domain warping + patchy wind-scour intensity
    let warpLow = fbm3(vec3(w[0] * 0.14'f32, 0.0'f32, w[2] * 0.14'f32), 3, seed = 6407'u32)
    let warpMid = fbm3(vec3(w[0] * 0.46'f32, 0.0'f32, w[2] * 0.46'f32), 3, seed = 6427'u32)
    let warpHi  = fbm3(vec3(w[0] * 1.35'f32, 0.0'f32, w[2] * 1.35'f32), 2, seed = 6449'u32)

    let patchAmp = 0.22'f32 + 0.78'f32 * smoothstep(0.20'f32, 0.80'f32,
      fbm3(vec3(w[0] * 0.26'f32, 0.0'f32, w[2] * 0.18'f32), 3, seed = 6469'u32) * 0.5'f32 + 0.5'f32)

    # Fine `11–13cm` primary bifurcating wind ripples (2× finer than v7 -> sells true 50m Liwa dune scale!)
    let mixAB = smoothstep(0.20'f32, 0.80'f32,
      fbm3(vec3(w[0] * 0.38'f32 + 3.1'f32, 0.0'f32, w[2] * 0.26'f32), 3, seed = 6481'u32) * 0.5'f32 + 0.5'f32)
    let phA = w[0] * 19.5'f32 + w[2] * 46.0'f32 + 11.5'f32 * warpLow + 3.8'f32 * warpMid + 1.05'f32 * warpHi
    let phB = w[0] * 31.0'f32 + w[2] * 38.5'f32 - 9.2'f32 * warpLow + 4.1'f32 * warpMid + 0.90'f32 * warpHi
    let wA = pow(sin(phA + 0.54'f32 * sin(phA)) * 0.5'f32 + 0.5'f32, 1.50'f32)
    let wB = pow(sin(phB + 0.50'f32 * sin(phB)) * 0.5'f32 + 0.5'f32, 1.50'f32)
    let rip1 = lerp(wA, wB, mixAB) * patchAmp

    # Gossamer secondary micro-ripples & wind-swept grain streaks
    let ph2 = w[0] * 48.0'f32 + w[2] * 92.0'f32 + 9.0'f32 * warpLow + 2.4'f32 * warpMid
    let rip2 = pow(sin(ph2 + 0.32'f32 * sin(ph2)) * 0.5'f32 + 0.5'f32, 1.35'f32) * patchAmp

    # Velvety leeward avalanche slump streaks running straight down the 33-deg slip face
    let slipStreak = fbm3(vec3(w[0] * 1.4'f32, w[1] * 2.2'f32, w[2] * 8.5'f32), 3, seed = 6473'u32) * 0.5'f32 + 0.5'f32

    # Sub-millimetre quartz sand grain texture & bright solar micro-glint facets!
    let grainFine = valueNoise3(w * 360.0'f32, seed = 6491'u32)
    let glintCell = voronoi3(w * 420.0'f32, 0.94'f32, seed = 6521'u32)
    let sparkle = smoothstep(0.915'f32, 0.992'f32, sin(glintCell.cellId * 91.7'f32) * 0.5'f32 + 0.5'f32) *
                  (1.0'f32 - smoothstep(0.14'f32, 0.36'f32, glintCell.dist))
    let macroDrift = fbm3(w * 0.025'f32, 3, seed = 6553'u32) * 0.5'f32 + 0.5'f32
  relief(eps = 0.0065'f32):
    (rip1 * 0.0058'f32 + rip2 * 0.0012'f32 + megaRip * 0.014'f32) * windRip +
    slipStreak * 0.0015'f32 * slipMask * (1.0'f32 - churnMask) + churnBump + grainFine * 0.00048'f32
  surface:
    # Authentic Liwa / Rub' al Khali ochre-champagne sand (warm bleached highlights, rich terracotta-ochre lows)
    let troughSand = vec3(0.42, 0.290, 0.188)
    let midSand = vec3(0.58, 0.435, 0.295)
    let crestSand = vec3(0.71, 0.565, 0.405)
    let darkMineral = vec3(0.23, 0.160, 0.112)
    let overturnedSand = vec3(0.40, 0.265, 0.165) # freshly churned deeper subsurface sand in wake!

    var col = lerp(troughSand, midSand, 0.32'f32 + 0.68'f32 * macroDrift)
    col = lerp(col, crestSand, (rip1 * 0.38'f32 + megaRip * 0.14'f32) * windRip)
    col = lerp(col, darkMineral, (1.0'f32 - rip1) * windRip * 0.12'f32 * patchAmp)
    # Fine sorted silt on the smooth velvety avalanche face
    col = lerp(col, midSand * (0.89'f32 + 0.18'f32 * slipStreak), slipMask * (1.0'f32 - churnMask) * 0.62'f32)
    # Churned deeper subsurface ochre sand & streaming avalanche flow contrast inside active disturbances!
    let churnShade = 0.88'f32 + 0.24'f32 * (churnFlow1 * 0.5'f32 + 0.5'f32)
    col = lerp(col, overturnedSand * churnShade, churnMask * 0.68'f32)
    col = col * (0.93'f32 + 0.14'f32 * (grainFine * 0.5'f32 + 0.5'f32))

    albedo = lerp(col, vec3(0.92, 0.82, 0.68), sparkle * 0.46'f32 * (1.0'f32 - churnMask * 0.6'f32))
    roughness = clamp(0.88'f32 - sparkle * 0.60'f32 + churnMask * 0.06'f32 - rip1 * windRip * 0.03'f32, 0.18'f32, 0.96'f32)
    coat = sparkle * 0.44'f32
    coatRoughness = 0.07'f32

## Sharp-cleaved horizontally bedded Wadi Rum sandstone & sand-draped scree shader:
## Works identically on both 3D fractured overlook slabs (`buildFracturedRockSlabMesh`) and
## distant eroded tabular Shield Wall escarpments (`buildErodedMassifMesh`)!
material pub wadiRumErodedRock:
  stationary
  base:
    albedo = vec3(0.25, 0.145, 0.095)
    roughness = 0.90
    metal = 0.0
  field:
    let w = world
    let talusSand = saturate(varying[0])
    let rockExp = saturate(varying[1])
    let flowCh = saturate(varying[2])
    let rockMask = smoothstep(0.14'f32, 0.65'f32, rockExp)

    # Tilted sedimentary bedding coordinate (`8:1` horizontal aspect ratio!)
    let bedWarp = fbm3(vec3(w[0] * 0.06'f32, w[1] * 0.08'f32, w[2] * 0.06'f32), 3, seed = 6679'u32) * 1.4'f32
    let bedY = w[1] * 1.15'f32 + w[0] * 0.045'f32 - w[2] * 0.030'f32 + bedWarp

    let strataMajor = fbm3(vec3(w[0] * 0.08'f32, bedY * 0.72'f32, w[2] * 0.08'f32), 3, seed = 6691'u32)
    let bedSeam1 = pow(saturate(ridged3(vec3(w[0] * 0.12'f32, bedY * 1.45'f32, w[2] * 0.12'f32), 3, seed = 6701'u32)), 5.0'f32)
    let bedSeam2 = pow(saturate(ridged3(vec3(w[0] * 0.35'f32, bedY * 4.20'f32, w[2] * 0.35'f32), 2, seed = 6733'u32)), 4.0'f32)

    let vJoint1 = pow(saturate(ridged3(vec3(w[0] * 0.28'f32, w[1] * 0.055'f32, w[2] * 0.28'f32), 3, seed = 6749'u32)), 6.0'f32)
    let tafoni = smoothstep(0.56'f32, 0.90'f32, fbm3(w * 2.2'f32, 3, seed = 6781'u32) * 0.5'f32 + 0.5'f32)
    let grit = fbm3(w * 11.0'f32, 2, seed = 6791'u32)

    let varnishStreak = smoothstep(0.40'f32, 0.78'f32,
      fbm3(vec3(w[0] * 0.35'f32, w[1] * 0.05'f32, w[2] * 0.35'f32), 3, seed = 6823'u32) * 0.5'f32 + 0.5'f32)
  relief(eps = 0.025'f32):
    (strataMajor * 0.065'f32 - bedSeam1 * 0.095'f32 - bedSeam2 * 0.028'f32 -
     vJoint1 * 0.085'f32 - tafoni * 0.022'f32 + grit * 0.012'f32) * rockMask
  surface:
    let up = saturate(normal[1])
    let cliff = 1.0'f32 - up

    let strataBand = smoothstep(-0.55'f32, 0.55'f32, strataMajor)
    let deepSienna = vec3(0.18, 0.095, 0.062)
    let weatheredUmber = vec3(0.27, 0.155, 0.098)
    let ochreSandstone = vec3(0.39, 0.235, 0.142)
    var rockCol = lerp(deepSienna, weatheredUmber, strataBand)
    rockCol = lerp(rockCol, ochreSandstone, smoothstep(0.52'f32, 0.90'f32, strataBand) * 0.60'f32)
    rockCol = rockCol * (0.86'f32 + 0.28'f32 * (grit * 0.5'f32 + 0.5'f32))

    let varnishCol = vec3(0.068, 0.048, 0.040)
    let varnishAmt = varnishStreak * smoothstep(0.18'f32, 0.58'f32, cliff) * rockExp * 0.66'f32
    rockCol = lerp(rockCol, varnishCol, varnishAmt)

    let crackMask = clamp(bedSeam1 * 0.85'f32 + bedSeam2 * 0.38'f32 + vJoint1 * 0.82'f32 + tafoni * 0.26'f32, 0.0'f32, 1.0'f32)
    rockCol = rockCol * (1.0'f32 - crackMask * 0.68'f32)

    # Exact pale Liwa sand settling onto flat upper sandstone shelves, talus aprons & crevices!
    let desertSand = lerp(vec3(0.50, 0.375, 0.255), vec3(0.61, 0.470, 0.325), 0.5'f32 + 0.5'f32 * grit)
    let sandCover = clamp(
      (1.0'f32 - rockExp) * 0.88'f32 +
      smoothstep(0.76'f32, 0.94'f32, up) * 0.78'f32 +
      talusSand * 0.52'f32 * smoothstep(0.50'f32, 0.84'f32, up) +
      flowCh * 0.40'f32 * smoothstep(0.55'f32, 0.86'f32, up),
      0.0'f32, 1.0'f32
    )
    albedo = lerp(rockCol, desertSand, sandCover)
    roughness = clamp(lerp(0.85'f32, 0.93'f32, sandCover) - varnishAmt * 0.18'f32, 0.60'f32, 0.96'f32)

craftMaterial pub arrakisThumperBrass:
  ## Heavy-duty weathered Fremen desert brass: dark bronze patina, deep sand-blasted pitting & crusted silica dust
  substrate castMetal(base = vec3(0.42, 0.28, 0.11), highlight = vec3(0.84, 0.64, 0.26), roughness = 0.28, metal = 0.92, filmNm = 310.0)
  tooling hammerPeen(scale = 54.0, depth = 0.00055, strength = 0.56)
  tooling sandblast(scale = 110.0, depth = 0.00052, strength = 0.72)
  patina cupriteTarnish(strength = 0.54)
  patina sandDust(color = vec3(0.60, 0.45, 0.30), strength = 0.78)
  seed = 1965'u32

# ---------------------------------------------------------------------------
# 3. Colossal 6-Ridge Cascading Liwa Megadune Sea + Knife-Edge Slip-Face Mask
# ---------------------------------------------------------------------------

func duneCrest1X*(z: float32): float32 {.inline.} =
  ## Hero foreground-to-midground sweeping knife-edge S-curve crestline!
  -0.5'f32 + 5.2'f32 * sin(z * 0.052'f32 + 0.48'f32) + 2.4'f32 * cos(z * 0.024'f32)

func duneCrest2X*(z: float32): float32 {.inline.} =
  ## Towering right-flank Liwa megadune sweeping diagonally across the midground!
  24.0'f32 + 12.5'f32 * sin(z * 0.028'f32 - 0.65'f32) + 4.0'f32 * cos(z * 0.015'f32)

func duneCrest3X*(z: float32): float32 {.inline.} =
  ## Sweeping left-flank megadune curving across the valley!
  -26.0'f32 + 11.0'f32 * cos(z * 0.026'f32 + 0.80'f32) - 3.5'f32 * sin(z * 0.014'f32)

func duneCrest4Z*(x: float32): float32 {.inline.} =
  ## Transverse 26m midground Liwa star-dune wave crossing the valley at z ~ -72m!
  -72.0'f32 + 16.0'f32 * sin(x * 0.024'f32 + 0.45'f32) + 7.0'f32 * cos(x * 0.048'f32)

func duneCrest5Z*(x: float32): float32 {.inline.} =
  ## Colossal 48m deep-erg Liwa megadune ridge crossing at z ~ -168m!
  -168.0'f32 + 26.0'f32 * cos(x * 0.016'f32 - 0.55'f32) + 11.0'f32 * sin(x * 0.032'f32)

func duneCrest6Z*(x: float32): float32 {.inline.} =
  ## Horizon 74m giant Rub' al Khali star-dune wave at z ~ -295m!
  -295.0'f32 + 34.0'f32 * sin(x * 0.012'f32 + 0.90'f32)

func smoothMax(a, b, k: float32): float32 {.inline.} =
  let h = max(k - abs(a - b), 0.0'f32) / k
  max(a, b) + h * h * k * 0.25'f32

func duneRidge(coord, crest, crestH, windSlope, slipSlope, sharp, rCrest: float32): float32 {.inline.} =
  ## True razor-sharp Liwa barchan/star-dune cross-section (`rCrest = 0.035m` knife edge!):
  ## Gentle 11-deg sunlit windward climb on the windward side, crisp 33-deg shadowed slip face on lee!
  let d = coord - crest
  let ad = sqrt(d * d + rCrest * rCrest) - rCrest
  let slope = if d < 0'f32: windSlope else: slipSlope
  crestH * exp(-pow(ad * slope, sharp))

func arrakisDuneSample*(x, z: float32): tuple[h, slipMask: float32] {.inline, raises: [].} =
  ## Evaluates 6 cascading monumental Liwa megadunes + 3D leeward avalanche slump chutes
  ## and exact per-vertex `slipMask` so gossamer ripples stop cleanly at EVERY knife-edge crest!
  let c1 = duneCrest1X(z)
  let c2 = duneCrest2X(z)
  let c3 = duneCrest3X(z)
  let c4 = duneCrest4Z(x)
  let c5 = duneCrest5Z(x)
  let c6 = duneCrest6Z(x)

  # Longitudinal hero & flank megadunes (sunlit windward on -X, shadowed 33-deg slip face on +X!)
  let d1 = duneRidge(x, c1, 5.20'f32, 0.048'f32, 0.145'f32, 1.15'f32, 0.040'f32) * smoothstep(-68.0'f32, -16.0'f32, z)
  let d2 = duneRidge(x, c2, 13.5'f32, 0.028'f32, 0.095'f32, 1.14'f32, 0.25'f32) * smoothstep(14.0'f32, -24.0'f32, z)
  let d3 = duneRidge(x, c3, 14.8'f32, 0.026'f32, 0.092'f32, 1.14'f32, 0.25'f32) * smoothstep(16.0'f32, -28.0'f32, z)

  # Cascading transverse Liwa megadune waves receding into the scorching horizon!
  # Smooth natural crest radii proportional to far grid cell size -> 100% silky horizon silhouettes!
  let d4 = duneRidge(z, c4, 18.5'f32, 0.017'f32, 0.044'f32, 1.16'f32, 2.8'f32) * smoothstep(-18.0'f32, -55.0'f32, z)
  let d5 = duneRidge(z, c5, 34.0'f32, 0.012'f32, 0.030'f32, 1.16'f32, 5.2'f32) * smoothstep(-95.0'f32, -145.0'f32, z)
  let d6 = duneRidge(z, c6, 56.0'f32, 0.009'f32, 0.022'f32, 1.16'f32, 8.5'f32) * smoothstep(-200.0'f32, -265.0'f32, z)

  let longH = smoothMax(d1, smoothMax(d2, d3, 3.6'f32), 2.8'f32)
  let transH = smoothMax(d4, smoothMax(d5, d6, 9.5'f32), 7.0'f32)
  let ergH = smoothMax(longH, transH, 5.2'f32)

  # Exact leeward slip-face classifier across all 6 knife-edge crests!
  var domSlip = 0.0'f32
  var domH = d1
  domSlip = smoothstep(-0.04'f32, 0.16'f32, x - c1) * (1.0'f32 - smoothstep(11.0'f32, 20.0'f32, x - c1)) * smoothstep(0.8'f32, 2.0'f32, d1)
  if d2 > domH:
    domH = d2
    domSlip = smoothstep(-0.08'f32, 0.25'f32, x - c2) * (1.0'f32 - smoothstep(16.0'f32, 28.0'f32, x - c2)) * smoothstep(2.0'f32, 5.0'f32, d2)
  if d3 > domH:
    domH = d3
    domSlip = smoothstep(-0.08'f32, 0.25'f32, x - c3) * (1.0'f32 - smoothstep(16.0'f32, 28.0'f32, x - c3)) * smoothstep(2.0'f32, 5.0'f32, d3)
  if d4 > domH:
    domH = d4
    domSlip = smoothstep(-0.18'f32, 0.45'f32, z - c4) * (1.0'f32 - smoothstep(22.0'f32, 38.0'f32, z - c4)) * smoothstep(4.0'f32, 10.0'f32, d4)
  if d5 > domH:
    domH = d5
    domSlip = smoothstep(-0.25'f32, 0.65'f32, z - c5) * (1.0'f32 - smoothstep(30.0'f32, 52.0'f32, z - c5)) * smoothstep(8.0'f32, 18.0'f32, d5)
  if d6 > domH:
    domSlip = smoothstep(-0.35'f32, 0.85'f32, z - c6) * (1.0'f32 - smoothstep(42.0'f32, 72.0'f32, z - c6)) * smoothstep(14.0'f32, 28.0'f32, d6)

  # Subtle 3D geometric avalanche slump tongues STRICTLY down the leeward slip-face (keeps crest terminator razor-clean!)
  let slumpWave = fbm3(vec3(x * 0.14'f32, 0.0'f32, z * 0.42'f32), 2, seed = 6419'u32)
  let slumpDisp = smoothstep(0.45'f32, 0.90'f32, domSlip) * slumpWave * 0.075'f32 * smoothstep(-35.0'f32, 0.0'f32, z)

  let longSwell = 2.1'f32 * fbm3(vec3(x * 0.014'f32, 0.0'f32, z * 0.014'f32), 3, seed = 6401'u32)
  (ergH + longSwell + slumpDisp, clamp(domSlip, 0.0'f32, 1.0'f32))

func arrakisHeroHeight*(x, z: float32): float32 {.inline, raises: [].} =
  arrakisDuneSample(x, z).h

func farShieldWallUplift*(x, z: float32): float32 =
  ## Monumental far-horizon flat-topped tabular Arrakis Shield Wall escarpment (z = -370..-600m)!
  ## Sits far across the Liwa megadune sea veiled in scorching golden aerial haze (NO close toy cones!).
  let baseH = arrakisHeroHeight(x, z) - 6.0'f32

  proc tabularMesa(px, pz, cx, cz, rx, rz, peakH: float32, seed: uint32): float32 =
    let dx = (px - cx) / rx
    let dz = (pz - cz) / rz
    let r2 = dx * dx + dz * dz
    if r2 > 3.2'f32: return 0.0'f32
    let r = sqrt(r2)
    let warp = fbm3(vec3(px * 0.008'f32, 0.0'f32, pz * 0.008'f32), 3, seed = seed) * 0.28'f32
    let rw = r + warp
    let talus = peakH * 0.34'f32 * pow(smoothstep(1.65'f32, 0.65'f32, rw), 1.55'f32)
    # Flat-topped tabular plateau rim (true Shield Wall mesa profile, NOT pointy pyramid!)
    let wall = smoothstep(1.12'f32, 0.42'f32, rw)
    let rimNoise = fbm3(vec3(px * 0.014'f32, 0.0'f32, pz * 0.014'f32), 3, seed = seed + 41'u32) * 0.14'f32
    let mesaH = peakH * wall * (0.90'f32 + rimNoise)
    max(talus, mesaH)

  let mL = tabularMesa(x, z, -175.0'f32, -455.0'f32, 125.0'f32, 68.0'f32, 128.0'f32, 7103'u32)
  let mC = tabularMesa(x, z,  -10.0'f32, -520.0'f32, 145.0'f32, 72.0'f32, 138.0'f32, 7211'u32)
  let mR = tabularMesa(x, z,  185.0'f32, -468.0'f32, 130.0'f32, 68.0'f32, 122.0'f32, 7309'u32)
  baseH + max(mL, max(mC, mR))

func thumperGroundPos*(): Vec3 =
  ## Hero Fremen Thumper slammed right onto the blazing sunlit foreground razorback dune crest!
  let tz = -2.10'f32
  let tx = duneCrest1X(tz) - 0.22'f32
  vec3(tx, arrakisHeroHeight(tx, tz), tz)

func thumperStroke*(sec: float32): tuple[liftM, impactFlash: float32] =
  const period = 0.80'f32
  let ph = (sec mod period) / period
  if ph < 0.76'f32:
    let u = smoothstep(0.08'f32, 0.74'f32, ph)
    (0.135'f32 * u, 0.0'f32)
  elif ph < 0.84'f32:
    let u = (ph - 0.76'f32) / 0.08'f32
    (0.135'f32 * (1.0'f32 - u * u), 0.0'f32)
  else:
    let u = (ph - 0.84'f32) / 0.16'f32
    let flash = exp(-u * 5.2'f32)
    (0.0'f32, flash)

# ---------------------------------------------------------------------------
# 4. Museum-Grade Mechanical Fremen Thumper (`assetCraft` + `craftMaterial`)
# ---------------------------------------------------------------------------

assetCraft pub fremenThumperCraft:
  wear = 1.6.mm
  fasteners = 8
  springCoils = 7
  flutes = 24
  detailScale = 1.0
  seed = 1965

proc addFremenThumperStatic*(art: var Sculpture, parent: Mount, pos: Vec3,
                             steelMat, brassMat: Finish) =
  let spec = fremenThumperCraft()
  let m = parent.child("fremenThumperBase", moveBy(pos[0], pos[1] - 0.025'f32, pos[2]) * roll(radians(-0.07'f32)))

  var bodySpec = mp.initMouldingSpec(0.002'f32, -0.26'f32)
  mp.addSegment(bodySpec, mp.stepSeg(0.022'f32))
  mp.addSegment(bodySpec, mp.chamferSeg(0.026'f32, 0.24'f32))
  mp.addSegment(bodySpec, mp.filletSeg(0.035'f32))
  mp.addSegment(bodySpec, mp.chamferSeg(0.014'f32, 0.014'f32))
  mp.addSegment(bodySpec, mp.filletSeg(0.026'f32))
  mp.addSegment(bodySpec, mp.chamferSeg(-0.016'f32, 0.014'f32))
  mp.addSegment(bodySpec, mp.filletSeg(0.295'f32))
  mp.addSegment(bodySpec, mp.chamferSeg(0.024'f32, 0.018'f32))
  mp.addSegment(bodySpec, mp.filletSeg(0.038'f32))
  mp.addSegment(bodySpec, mp.chamferSeg(-0.044'f32, 0.016'f32))
  mp.addSegment(bodySpec, mp.filletSeg(0.325'f32))
  mp.addSegment(bodySpec, mp.chamferSeg(-0.008'f32, 0.018'f32))
  mp.addSegment(bodySpec, mp.stepSeg(-0.016'f32))
  let bodyMesh = machinedTurnedMesh(buildProfile(bodySpec), sides = 48,
                                    flutes = spec.flutes, fluteDepth = 0.0032'f32,
                                    fluteStartY = 0.085'f32, fluteEndY = 0.355'f32)
  art.put(m, "stakeBarrel", bodyMesh, steelMat)

  var anvilSpec = mp.initMouldingSpec(0.044'f32, -0.005'f32)
  mp.addSegment(anvilSpec, mp.stepSeg(0.048'f32))
  mp.addSegment(anvilSpec, mp.filletSeg(0.022'f32))
  mp.addSegment(anvilSpec, mp.chamferSeg(-0.014'f32, 0.018'f32))
  mp.addSegment(anvilSpec, mp.stepSeg(-0.034'f32))
  art.put(m, "baseAnvilCollar", machinedTurnedMesh(buildProfile(anvilSpec), sides = 40), brassMat)
  art.addBoltRing(m.child("baseBolts", moveBy(0, 0, 0)), ringRadius = 0.070'f32, yPos = 0.035'f32,
                  count = spec.fastenerCount, acrossFlats = 0.013'f32, headHeight = 0.008'f32,
                  finish = steelMat, seed = spec.seed + 1'u32)

  let finPoly = [
    [0.042'f32, -0.09'f32],
    [0.135'f32, -0.10'f32],
    [0.118'f32,  0.005'f32],
    [0.046'f32,  0.075'f32]
  ]
  let finMesh = extrudeConcaveMesh(finPoly, 0.014'f32, -0.007'f32)
  for k in 0..<4:
    let a = float32(k) * float32(PI) * 0.5'f32 + 0.42'f32
    art.put(m, "anchorFin_" & $k, finMesh, steelMat, yaw(radians(a)))

  art.addLouvreShroud(m.child("sandGuardShroud", moveBy(0'f32, 0.14'f32, 0'f32)),
                      radius = 0.056'f32, height = 0.165'f32, louvers = 10,
                      wallThick = 0.0042'f32, finish = steelMat)

  var midSpec = mp.initMouldingSpec(0.036'f32, 0.382'f32)
  mp.addSegment(midSpec, mp.stepSeg(0.034'f32))
  mp.addSegment(midSpec, mp.chamferSeg(0.006'f32, 0.010'f32))
  mp.addSegment(midSpec, mp.filletSeg(0.026'f32))
  mp.addSegment(midSpec, mp.chamferSeg(-0.008'f32, 0.010'f32))
  mp.addSegment(midSpec, mp.stepSeg(-0.032'f32))
  art.put(m, "midShockFlange", machinedTurnedMesh(buildProfile(midSpec), sides = 40), brassMat)
  art.addBoltRing(m.child("midBolts", moveBy(0, 0, 0)), ringRadius = 0.062'f32, yPos = 0.428'f32,
                  count = 6, acrossFlats = 0.011'f32, headHeight = 0.007'f32,
                  finish = steelMat, seed = spec.seed + 9'u32)

  var apexSpec = mp.initMouldingSpec(0.002'f32, 0.742'f32)
  mp.addSegment(apexSpec, mp.stepSeg(0.034'f32))
  mp.addSegment(apexSpec, mp.filletSeg(0.020'f32))
  mp.addSegment(apexSpec, mp.chamferSeg(-0.014'f32, 0.018'f32))
  mp.addSegment(apexSpec, mp.stepSeg(-0.020'f32))
  art.put(m, "spindleCap", machinedTurnedMesh(buildProfile(apexSpec), sides = 32), brassMat)
  art.put(m, "pullRing", torus(0.028'f32, 0.0055'f32, sides = 24, slices = 8), brassMat,
          moveBy(0'f32, 0.805'f32, 0'f32) * pitch(radians(float32(PI) * 0.5'f32)))

  let boxM = blockMesh(vec3(0.038'f32, 0.135'f32, 0.048'f32), metres(0.005'f32), 2)
  art.put(m, "triggerBox", boxM, steelMat, moveBy(0.058'f32, 0.32'f32, 0.010'f32))
  let leverM = blockMesh(vec3(0.014'f32, 0.095'f32, 0.016'f32), metres(0.003'f32), 1)
  art.put(m, "triggerLever", leverM, brassMat,
          moveBy(0.088'f32, 0.355'f32, 0.012'f32) * roll(radians(-0.42'f32)))
  art.put(m, "safetyRing", torus(0.022'f32, 0.0042'f32, sides = 20, slices = 8), brassMat,
          moveBy(0.082'f32, 0.255'f32, 0.024'f32) * yaw(radians(0.45'f32)))

  let tetherCurve: Curve = proc(t: float32): Point[Local] =
    let a = t * float32(PI)
    localPoint(0.072'f32 + 0.038'f32 * sin(a),
               0.255'f32 - 0.215'f32 * t - 0.035'f32 * sin(a),
               0.022'f32 + 0.025'f32 * sin(a))
  art.put(m, "tetherCable", braidedCableMesh(tetherCurve, cableRadius = 0.0045'f32, twists = 10.0'f32, steps = 28, sides = 8),
          steelMat)

proc addFremenThumperPiston*(art: var Sculpture, parent: Mount, pos: Vec3,
                             liftM: float32, steelMat, brassMat: Finish) =
  let spec = fremenThumperCraft()
  let m = parent.child("fremenThumperPiston", moveBy(pos[0], pos[1] - 0.025'f32, pos[2]) * roll(radians(-0.07'f32)))
  let y = 0.410'f32 + liftM * 0.78'f32

  let springBottomY = y + 0.195'f32
  let springTopY = 0.742'f32
  let springH = max(0.032'f32, springTopY - springBottomY)
  let coilM = helicalSpringMesh(coilRadius = 0.038'f32, wireRadius = 0.0058'f32,
                                height = springH, turns = float32(spec.springCoils),
                                stepsPerTurn = 14, wireSides = 8)
  art.put(m, "recoilSpring", coilM, steelMat, moveBy(0'f32, springBottomY, 0'f32))

  var hamSpec = mp.initMouldingSpec(0.028'f32, 0.000'f32)
  mp.addSegment(hamSpec, mp.stepSeg(0.044'f32))
  mp.addSegment(hamSpec, mp.chamferSeg(0.008'f32, 0.012'f32))
  mp.addSegment(hamSpec, mp.filletSeg(0.034'f32))
  mp.addSegment(hamSpec, mp.chamferSeg(-0.007'f32, 0.008'f32))
  mp.addSegment(hamSpec, mp.filletSeg(0.092'f32))
  mp.addSegment(hamSpec, mp.chamferSeg(0.009'f32, 0.010'f32))
  mp.addSegment(hamSpec, mp.filletSeg(0.022'f32))
  mp.addSegment(hamSpec, mp.chamferSeg(-0.018'f32, 0.018'f32))
  mp.addSegment(hamSpec, mp.stepSeg(-0.035'f32))
  let hammerMesh = machinedTurnedMesh(buildProfile(hamSpec), sides = 48,
                                      flutes = spec.flutes, fluteDepth = 0.0036'f32,
                                      fluteStartY = 0.056'f32, fluteEndY = 0.142'f32)
  let hSite = m.child("hammerGroup", moveBy(0'f32, y, 0'f32))
  art.put(hSite, "hammerHead", hammerMesh, steelMat)
  art.put(hSite, "hammerBrassRim", torus(0.072'f32, 0.0085'f32, sides = 32, slices = 10), brassMat,
          moveBy(0'f32, 0.168'f32, 0'f32))
  art.addBoltRing(hSite.child("hammerBolts", moveBy(0, 0, 0)), ringRadius = 0.052'f32, yPos = 0.194'f32,
                  count = 6, acrossFlats = 0.010'f32, headHeight = 0.006'f32,
                  finish = brassMat, seed = spec.seed + 17'u32)
  let lugM = blockMesh(vec3(0.028'f32, 0.044'f32, 0.022'f32), metres(0.004'f32), 1)
  for sIdx, sgn in [-1.0'f32, 1.0'f32]:
    art.put(hSite, "strikeLug_" & $sIdx, lugM, brassMat, moveBy(sgn * 0.074'f32, 0.095'f32, 0'f32))

# ---------------------------------------------------------------------------
# 5. Volumetric Sunlit Crest Spindrift & Billowing Thumper Dust Plumes!
# ---------------------------------------------------------------------------

var
  arrakisDummyPatch: GroundPatch
  arrakisDummyReady = false

proc ensureSaltPatch() =
  if not arrakisDummyReady:
    arrakisDummyPatch = GroundPatch(spec: defaultBiomeSpec())
    arrakisDummyReady = true

func arrakisDustModulation*(p: Point[World], t: Tick): float32 {.nimcall, gcsafe, raises: [].} =
  ## Sculpted 3D wind-ripped dune-crest spindrift curtains + billowing thumper shock plume!
  ## Illuminated by terrain-shadowed `sunScatter` so plumes blaze golden-white above sunlit crests
  ## and drop dramatically into volumetric shadow across leeward slip-faces!
  let sec = float32(int64(t)) / 48000'f32
  let v = p.rawVec3
  let groundY = arrakisHeroHeight(v[0], v[2])
  let above = v[1] - groundY
  if above < -0.5'f32 or above > 18.0'f32: return 0.0'f32

  let drift = vec3(-sec * 3.4'f32, 0.0'f32, sec * 0.65'f32)
  let wisp = fbm3(vec3((v[0] + drift[0]) * 0.09'f32, v[1] * 0.32'f32, (v[2] + drift[2]) * 0.16'f32), 3, seed = 6607'u32) * 0.5'f32 + 0.5'f32
  let curl = fbm3((v + drift * 1.4'f32) * 0.24'f32, 2, seed = 6637'u32) * 0.5'f32 + 0.5'f32

  # 1. Blazing wind-ripped spindrift sheets peeling off the razorback crests (+X downwind over slip-faces!)
  let dx1 = v[0] - duneCrest1X(v[2])
  let plume1 = smoothstep(-1.0'f32, 0.15'f32, dx1) * (1.0'f32 - smoothstep(1.8'f32, 13.0'f32, dx1)) *
               exp(-max(0.0'f32, above) * 0.58'f32) * smoothstep(-65.0'f32, -8.0'f32, v[2])

  let dx2 = v[0] - duneCrest2X(v[2])
  let plume2 = smoothstep(-2.0'f32, 0.4'f32, dx2) * (1.0'f32 - smoothstep(3.5'f32, 22.0'f32, dx2)) *
               exp(-max(0.0'f32, above) * 0.36'f32) * smoothstep(6.0'f32, -26.0'f32, v[2])

  let dz4 = v[2] - duneCrest4Z(v[0])
  let plume4 = smoothstep(-3.0'f32, 0.6'f32, dz4) * (1.0'f32 - smoothstep(4.5'f32, 28.0'f32, dz4)) *
               exp(-max(0.0'f32, above) * 0.22'f32)

  # 2. Localized sunlit shock-dust plume kicked up around the pounding Fremen Thumper & drifting +X
  let tp = thumperGroundPos()
  let dtx = (v[0] - (tp[0] + 1.1'f32)) / 2.8'f32
  let dty = (v[1] - (tp[1] + 0.55'f32)) / 1.2'f32
  let dtz = (v[2] - (tp[2] + 0.15'f32)) / 1.9'f32
  let thumperPlume = exp(-(dtx * dtx + dty * dty + dtz * dtz) * 1.35'f32) * 14.0'f32

  # 3. Subtle low-altitude basin spindrift veil fading smoothly well inside volume bounds
  let lowVeil = exp(-max(0.0'f32, above) * 0.30'f32) * 0.32'f32
  let fx = 1.0'f32 - smoothstep(78.0'f32, 118.0'f32, abs(v[0]))
  let fy = 1.0'f32 - smoothstep(32.0'f32, 54.0'f32, v[1])
  let fz = smoothstep(-195.0'f32, -145.0'f32, v[2]) * (1.0'f32 - smoothstep(14.0'f32, 26.0'f32, v[2]))

  let crestDust = (plume1 * 12.5'f32 + plume2 * 10.0'f32 + plume4 * 8.5'f32) *
                  smoothstep(0.28'f32, 0.84'f32, wisp * 0.68'f32 + curl * 0.32'f32)
  max(0.0'f32, (lowVeil + crestDust + thumperPlume * (0.42'f32 + 0.58'f32 * curl)) * fx * fy * fz)

# ---------------------------------------------------------------------------
# 6. Compiled *Dune: Part Two* Liwa Desert Environment Declaration
# ---------------------------------------------------------------------------

environment pub arrakisDesert:
  params:
    dust: float32 = 1.0            ## Causal parameter: atmospheric desert dust & backlit spindrift density!
    windSpeed: float32 = 2.2       ## Causal parameter: accelerates 3D saltation sand streams!
    sunPower: float32 = 1.0
    saltationCount: int = 9500
    seed: uint32 = 1965

  climate:
    # ONE unforgiving Greig Fraser broad-daylight Arrakis sun (`21.5 deg`, high contrast, 4-bounce GI!)
    sunDir = ArrakisBaseSunDir
    sunColor = vec3(33.5, 26.2, 18.0) * params.sunPower
    sunDiameter = 0.58
    skyHorizon = vec3(0.92, 0.79, 0.62)
    skyZenith = vec3(0.26, 0.36, 0.50)
    wind = vec3(params.windSpeed, 0.0, params.windSpeed * 0.18'f32)
    humidity = 0.03
    dust = params.dust
    exposure = 0.86
    film = fmAgXPunchy
    bounces = 4
    # Authentic 65mm film-out optical texture (creamy highlight roll-off, warm halation & fine grain!)
    bloom = 0.042
    halation = 0.026
    grain = 0.010
    vignette = 0.22
    # Scorching wavelength-dependent desert aerial perspective receding across 500m of cascading dunes!
    extinction = vec3(0.0011, 0.00145, 0.00205) * params.dust
    hazeStart = 0.0
    contactRange = 0.55
    spectral = true
    sunKelvin = 5150.0
    entropyRadius = 0.14

  ground(x, z):
    arrakisHeroHeight(x, z)

  sky: arrakisDesertSky

  marks:
    thumper:
      at = Point[World](thumperGroundPos() + vec3(0, 0.42'f32, 0))
      facing = worldDirection(0, 0, 1)
    duneCrest:
      at = worldPoint(duneCrest1X(-12.0'f32), arrakisHeroHeight(duneCrest1X(-12.0'f32), -12.0'f32) + 0.6'f32, -12.0'f32)
      facing = worldDirection(0, 0, -1)
    farErg:
      at = worldPoint(6.0, arrakisHeroHeight(6.0, -120.0) + 12.0, -120.0)
      facing = worldDirection(0, 0, -1)
    fremenOverlook:
      at = worldPoint(-14.5, arrakisHeroHeight(-14.5, -5.0) + 1.8, -5.0)
      facing = worldDirection(1, 0, -1)
    foreRipples:
      at = worldPoint(duneCrest1X(0.5'f32) - 1.2'f32, arrakisHeroHeight(duneCrest1X(0.5'f32) - 1.2'f32, 0.5'f32) + 0.08'f32, 0.5'f32)
      facing = worldDirection(0, 0, -1)

  # Terrain-shadowed volumetric sunlit crest-spindrift & thumper shock-dust atmosphere (`sunScatter = 3.2`!)
  atmosphere:
    bounds = (worldPoint(-122.0, -4.0, -200.0), worldPoint(122.0, 58.0, 28.0))
    extinction = 0.0068 * pow(max(0.05'f32, params.dust), 1.35'f32)
    ambient = vec3(0.0055, 0.0044, 0.0032)
    resolution = [112, 48, 120]
    step = 0.48
    albedo = 0.93
    sunScatter = 3.20
    modulation = arrakisDustModulation

  sound:
    roomReverb = 0.06
    airGain = 0.28
    windGain = 0.84
    dripRateHz = 0.0
    rumbleGain = 0.34
    seed = params.seed

  setups:
    # Setup 1: Visceral Alexa 65 hero close-up on the dust-crusted Fremen Thumper slammed into collapsed sand!
    thumperHero:
      eye = worldPoint(thumperGroundPos()[0] + 1.56'f32, thumperGroundPos()[1] + 0.56'f32, thumperGroundPos()[2] + 2.16'f32)
      aim = thumper
      aimOffset = vec3(0.0, -0.04, 0.0)
      focus = rack(foreRipples, thumper, 0.20..1.25)
      mm = 42.0
      stop = 3.2
      duration = 3.5
      move(0.0..3.5, arc = -8.5, rise = 0.12, advance = 0.18)

    # Setup 2: Vertiginous *Dune: Part Two* wide looking across 6 cascading knife-edge Liwa megadunes & sunlit spindrift!
    ergWide:
      eye = worldPoint(-1.5, arrakisHeroHeight(-1.5, 9.5) + 7.2, 9.5)
      aim = farErg
      aimOffset = vec3(4.0, -6.0, -40.0)
      focus = duneCrest
      mm = 28.0
      stop = 6.3
      duration = 4.0
      move(0.0..4.0, rise = 1.8, slide = 1.2, advance = 1.6)

    # Setup 3: Knife-edge slip-face skim with blazing volumetric spindrift streaming off the razor crest into shadow!
    slipFaceLow:
      eye = worldPoint(duneCrest1X(2.8'f32) + 1.55'f32, arrakisHeroHeight(duneCrest1X(2.8'f32) + 1.55'f32, 2.8'f32) + 0.90'f32, 2.8'f32)
      aim = duneCrest
      aimOffset = vec3(0.3, 0.4, -18.0)
      focus = duneCrest
      mm = 35.0
      stop = 4.5
      duration = 3.5
      move(0.0..3.5, advance = 2.0, slide = -0.45, rise = 0.22)

    # Setup 4: Fremen rocky promontory — fractured sandstone cliff ledges overlooking the endless sunlit megadune ocean!
    sietchRidge:
      eye = worldPoint(-27.0, arrakisHeroHeight(-27.0, -4.0) + 6.2, -4.0)
      aim = farErg
      aimOffset = vec3(18.0, 4.0, -35.0)
      focus = farErg
      mm = 30.0
      stop = 6.3
      duration = 3.5
      move(0.0..3.5, slide = 1.4, rise = 0.35, pan = 2.5)

  static:
    ensureSaltPatch()
    let sandMat = arrakisPhotoSand()
    let rockMat = wadiRumErodedRock()
    let steelMat = sandblastedDesertSteel()
    let brassMat = arrakisThumperBrass()
    let tp = thumperGroundPos()

    # 1. SINGLE UNIFIED 560m × 470m curvilinear crest-aligned Liwa megadune sea (`291×310`)!
    #    Center column tracks `duneCrest1X(z)` directly (razor-sharp crest!) + physical boot approach trench
    #    and collapsed asymmetric dry-sand shock crater carved right around the Fremen Thumper!
    let ergMesh = buildCrestAlignedDuneMesh(
      crestXFn = proc(z: float32): float32 = duneCrest1X(z),
      sampleFn = proc(wx, wz: float32): tuple[h, slipMask: float32] =
        let s = arrakisDuneSample(wx, wz)
        var h = s.h
        let dxT = wx - tp[0]
        let dzT = wz - tp[2]
        let dist = hypot(dxT, dzT)
        if dist < 3.6'f32:
          # Collapsed asymmetric dry-sand impact basin & broken double-lip ejecta rim around the thumper!
          let ang = arctan2(dzT, dxT)
          let rimNoise = 0.72'f32 + 0.48'f32 * sin(ang * 3.0'f32 + 0.9'f32) * cos(ang * 2.0'f32 - 0.4'f32)
          let blend = 1.0'f32 - smoothstep(1.6'f32, 3.2'f32, dist)
          let pit = -0.056'f32 * exp(-dist * dist / (0.18'f32 * 0.18'f32))
          let rim =  0.036'f32 * rimNoise * exp(-pow((dist - 0.28'f32) / 0.13'f32, 2.0'f32))
          let slumpApron = 0.012'f32 * sin(dist * 18.0'f32 + ang * 2.0'f32) * exp(-dist * 1.1'f32) * smoothstep(0.16'f32, 0.36'f32, dist)
          h += (pit + rim + slumpApron) * blend

          # Physical Fremen boot-track approach trench climbing up the sunlit windward slope to the thumper!
          for stepIdx in 1..5:
            let fx = tp[0] - float32(stepIdx) * 0.48'f32 + (if stepIdx mod 2 == 0: 0.08'f32 else: -0.08'f32)
            let fz = tp[2] + float32(stepIdx) * 0.36'f32
            let fd = hypot((wx - fx) * 1.15'f32, (wz - fz) * 0.85'f32)
            if fd < 0.32'f32:
              h -= 0.032'f32 * exp(-fd * fd / (0.11'f32 * 0.11'f32))
              h += 0.012'f32 * exp(-pow((fd - 0.17'f32) / 0.07'f32, 2.0'f32))
        (h, s.slipMask),
      halfSpanX = 250.0'f32, minZ = -440.0'f32, maxZ = 30.0'f32, heroZ = tp[2],
      cols = 291, rows = 340, crestFocus = 0.84'f32, zFocus = 0.58'f32
    )
    art.put(rootMount, "arrakisErg", ergMesh, sandMat)

    # 2. Scattered matte dry sand clods & displaced chunks right around the collapsed thumper basin & boot track!
    var clodSeed = params.seed + 311'u32
    proc nextClod(): float32 =
      clodSeed = clodSeed xor (clodSeed shl 13); clodSeed = clodSeed xor (clodSeed shr 17); clodSeed = clodSeed xor (clodSeed shl 5)
      float32(clodSeed shr 8) * (1.0'f32 / 16777216.0'f32)

    for ci in 0..<24:
      let ang = nextClod() * 2.0'f32 * float32(PI)
      let rad = 0.22'f32 + nextClod() * 0.85'f32
      let cx = tp[0] + cos(ang) * rad
      let cz = tp[2] + sin(ang) * rad
      let cy = arrakisHeroHeight(cx, cz) - 0.004'f32
      let sc = 0.45'f32 + nextClod() * 1.15'f32
      let clodM = buildFracturedRockSlabMesh(0.048'f32 * sc, 0.022'f32 * sc, 0.040'f32 * sc,
                                             strataSteps = 2, cutPlanes = 5, rings = 7, slices = 9,
                                             seed = 4111'u32 + uint32(ci) * 19'u32)
      art.put(rootMount, "sandClod_" & $ci, clodM, sandMat,
              moveBy(cx, cy, cz) * yaw(radians(nextClod() * 6.28'f32)))

    # 3. Cohesive 3D planar-fractured sandstone Fremen rocky promontory (`sietchRidge` foreground-left only!)
    #    Deeply embedded interlocking bedrock ledges keeping `ergWide` & `thumperHero` pure endless Liwa dunes!
    let overlookMount = rootMount.child("fremenOverlookRidge", moveBy(0, 0, 0))
    const slabSpecs = [
      (x: -31.5'f32, z: -10.5'f32, sx: 10.5'f32, sy: 4.8'f32, sz: 7.2'f32, yOff: 0.2'f32, yawA: 0.28'f32, seed: 8101'u32),
      (x: -26.2'f32, z: -12.0'f32, sx: 7.6'f32, sy: 3.2'f32, sz: 5.4'f32, yOff: -0.3'f32, yawA: -0.35'f32, seed: 8117'u32),
      (x: -33.0'f32, z: -16.5'f32, sx: 11.2'f32, sy: 5.4'f32, sz: 8.0'f32, yOff: 0.4'f32, yawA: 0.14'f32, seed: 8147'u32),
      (x: -24.5'f32, z: -16.0'f32, sx: 6.4'f32, sy: 2.6'f32, sz: 4.8'f32, yOff: -0.5'f32, yawA: 0.55'f32, seed: 8171'u32),
      (x: -29.5'f32, z: -6.2'f32, sx: 8.0'f32, sy: 3.4'f32, sz: 6.0'f32, yOff: -0.1'f32, yawA: -0.22'f32, seed: 8191'u32),
      (x: -22.2'f32, z: -11.4'f32, sx: 4.6'f32, sy: 1.8'f32, sz: 3.6'f32, yOff: -0.6'f32, yawA: 0.80'f32, seed: 8209'u32),
      (x: -35.5'f32, z: -22.0'f32, sx: 12.5'f32, sy: 6.2'f32, sz: 9.0'f32, yOff: 0.5'f32, yawA: 0.12'f32, seed: 8231'u32),
      (x: -27.6'f32, z: -20.5'f32, sx: 7.4'f32, sy: 3.2'f32, sz: 5.4'f32, yOff: -0.2'f32, yawA: -0.52'f32, seed: 8263'u32),
    ]
    for si, sp in slabSpecs:
      let gy = arrakisHeroHeight(sp.x, sp.z)
      let slabMesh = buildFracturedRockSlabMesh(sp.sx, sp.sy, sp.sz, strataSteps = 5, cutPlanes = 5, rings = 22, slices = 30, seed = sp.seed)
      art.put(overlookMount, "overlookSlab_" & $si, slabMesh, rockMat,
              moveBy(sp.x, gy + sp.yOff, sp.z) * yaw(radians(sp.yawA)) * pitch(radians(0.06'f32)))

    # Half-buried angular sandstone scree tucked tightly around the promontory base
    for ri in 0..<20:
      let rx = -31.5'f32 + nextClod() * 11.0'f32
      let rz = -20.5'f32 + nextClod() * 14.5'f32
      let ry = arrakisHeroHeight(rx, rz)
      let sc = 0.35'f32 + nextClod() * 1.25'f32
      let m = buildFracturedRockSlabMesh(0.75'f32 * sc, 0.34'f32 * sc, 0.60'f32 * sc,
                                         strataSteps = 3, cutPlanes = 5, rings = 10, slices = 14,
                                         seed = 8311'u32 + uint32(ri) * 37'u32)
      art.put(overlookMount, "screeClast_" & $ri, m, rockMat,
              moveBy(rx, ry - 0.04'f32 * sc, rz) * yaw(radians(nextClod() * 6.28'f32)) *
              roll(radians((nextClod() - 0.5'f32) * 0.35'f32)))

    # 4. Distant Kilometre-Scale Flat-Topped Tabular Shield Wall Escarpment (`z = -380..-610m`)!
    #    Veiled in scorching golden desert aerial perspective far across the endless Liwa megadune sea!
    let shieldWallMesh = buildErodedMassifMesh(
      originX = -320.0'f32, originZ = -615.0'f32,
      widthX = 640.0'f32, depthZ = 240.0'f32,
      cols = 220, rows = 140,
      upliftFn = proc(wx, wz: float32): float32 = farShieldWallUplift(wx, wz),
      hardnessFn = proc(wx, wz: float32): float32 =
        let h = farShieldWallUplift(wx, wz)
        0.55'f32 + 0.38'f32 * (sin(h * 0.45'f32) * 0.5'f32 + 0.5'f32),
      droplets = 48000, maxSteps = 56, thermalIters = 10, talusAngleDeg = 48.0'f32,
      rockSlopeLo = 0.28'f32, rockSlopeHi = 0.65'f32,
      strataStepM = 7.5'f32, strataStrength = 0.18'f32, brushRadius = 2,
      seed = params.seed + 503'u32
    )
    art.put(rootMount, "farShieldWall", shieldWallMesh, rockMat)

    keepOuts.add KeepOut(name: "fremenOverlookWest", center: vec3(-31.5'f32, 6.0'f32, -12.5'f32), radius: 5.5'f32)
    keepOuts.add KeepOut(name: "shieldWallWest", center: vec3(-175.0'f32, 30.0'f32, -455.0'f32), radius: 60.0'f32)
    keepOuts.add KeepOut(name: "shieldWallEast", center: vec3( 185.0'f32, 30.0'f32, -468.0'f32), radius: 60.0'f32)

    # 5. Anchored sandblasted mechanical Fremen Thumper slammed into the foreground razorback crest!
    keepOuts.add KeepOut(name: "fremenThumper", center: tp, radius: 0.25'f32)
    addFremenThumperStatic(art, rootMount, tp, steelMat, brassMat)

  live(t):
    let sec = float32(int64(t)) / 48000'f32
    let steelMat = sandblastedDesertSteel()
    let brassMat = arrakisThumperBrass()
    let grainMat = sandGrain()
    let tp = thumperGroundPos()
    let stroke = thumperStroke(sec)

    # 1. Live rhythmic pounding Fremen Thumper piston + caged 3D recoil spring!
    addFremenThumperPiston(art, rootMount, tp, stroke.liftM, steelMat, brassMat)

    # 2. Live 3D ballistic saltating sand grains whipping off the razorback crest!
    let windMag = length(climate.wind)
    let gust = clamp(windMag * 0.45'f32, 0.20'f32, 2.2'f32)
    if params.saltationCount > 0 and gust > 0.08'f32:
      let surfFn: GroundUplift = proc(wx, wz: float32): float32 =
        arrakisHeroHeight(wx, wz) + 0.005'f32
      let nearCount = (params.saltationCount * 3) div 5
      let wideCount = params.saltationCount - nearCount
      let nearSalt = scatterSaltationAt(
        arrakisDummyPatch, count = nearCount, timeSec = sec,
        windVelX = max(0.6'f32, climate.wind[0]), windVelZ = climate.wind[2],
        gustFactor = gust,
        minRad = 0.0014'f32, maxRad = 0.0034'f32,
        boxMinX = tp[0] - 4.5'f32, boxMaxX = tp[0] + 4.5'f32,
        boxMinZ = tp[2] - 5.5'f32, boxMaxZ = tp[2] + 4.5'f32,
        maxHopH = 0.24'f32 * clamp(gust, 0.5'f32, 1.8'f32),
        seed = params.seed + 701'u32, surfaceHeightFn = surfFn)
      if nearSalt.triangles.len > 0:
        art.put(rootMount, "saltationNear", nearSalt, grainMat)

      let wideSalt = scatterSaltationAt(
        arrakisDummyPatch, count = wideCount, timeSec = sec,
        windVelX = max(1.0'f32, climate.wind[0] * 1.4'f32), windVelZ = climate.wind[2] * 1.3'f32,
        gustFactor = gust,
        minRad = 0.0030'f32, maxRad = 0.0072'f32,
        boxMinX = -16.0'f32, boxMaxX = 16.0'f32, boxMinZ = -32.0'f32, boxMaxZ = 6.0'f32,
        maxHopH = 0.58'f32 * clamp(gust, 0.5'f32, 2.0'f32),
        seed = params.seed + 809'u32, surfaceHeightFn = surfFn)
      if wideSalt.triangles.len > 0:
        art.put(rootMount, "saltationWide", wideSalt, grainMat)

    # 3. Impact sand-burst ejecta kicked up right around the thumper collar on every strike!
    if stroke.impactFlash > 0.08'f32:
      let burst = buildDustMotes(
        centerBottom = tp + vec3(0, 0.02'f32, 0),
        centerTop = tp + vec3(0, 0.08'f32 + 0.40'f32 * (1.0'f32 - stroke.impactFlash), 0),
        radiusBottom = 0.16'f32 + 0.28'f32 * (1.0'f32 - stroke.impactFlash),
        radiusTop = 0.34'f32 + 0.46'f32 * (1.0'f32 - stroke.impactFlash),
        count = 220, timeSec = sec, wind = climate.wind,
        minRad = 0.0022'f32, maxRad = 0.0054'f32, seed = params.seed + 997'u32)
      if burst.triangles.len > 0:
        art.put(rootMount, "thumperSandBurst", burst, grainMat)
