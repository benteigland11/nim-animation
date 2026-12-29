## Romantic-Era Beaux-Arts Architecture Showcase & Side-by-Side Proof
##
## Demonstrates the full Nim metaprogramming architectural stack:
## - `moulding` macro: classical 2D profiles (cyma recta, ovolo, cavetto, scotia, torus)
## - `facade` macro: compile-time checked split grammar (bay spacing, arch headroom, quoins)
## - `material` macro + `bakeSceneEntropy`: per-vertex edge wear, crevice soot & contact grime
## - `sculpt/implicit`: SDF-carved 8-petal baroque floral rosette inset into stone keystones
## - `environment` macro: multi-setup cinema camera rig + spectral golden-hour lighting + OIDN 2
##
## Compiles the EXACT same 16-line `facade` blueprint into BOTH:
##   1. `aoModernStarter` (left) — flat modern starter box
##   2. `aoRomanticBeauxArts` (right) — Romantic-era Parisian limestone townhouse
##
## Run:
##   nim c -r -d:release -d:animWithOidn --path:src examples/environments/romantic_villa.nim
import std/[os, math, monotimes, times, strutils]
import ../../src/sculpt/[environment, architecture]
from ../../src/sculpt/denoise import denoise

# ---------------------------------------------------------------------------
# 1. Custom Street Lantern Profile (Authored in the `moulding` DSL)
# ---------------------------------------------------------------------------
moulding lanternPostProfile:
  start outward = 0.145'f32
  fillet 0.16'f32
  chamfer 0.06'f32, projection = -0.028'f32
  torus 0.020'f32, height = 0.036'f32
  scotia 0.018'f32, height = 0.055'f32
  ovolo 0.12'f32, projection = -0.032'f32
  astragal 0.014'f32
  fillet 0.42'f32
  cymaReversa 0.14'f32, projection = -0.028'f32
  astragal 0.011'f32
  fillet 1.95'f32
  cavetto 0.09'f32, projection = 0.032'f32
  torus 0.015'f32, height = 0.028'f32
  fillet 0.04'f32

# ---------------------------------------------------------------------------
# 2. The Townhouse Blueprint (16-Line Compile-Time Checked `facade` Grammar)
# ---------------------------------------------------------------------------
facade pub parisianTownhouse:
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

# ---------------------------------------------------------------------------
# 3. Entropy-Coupled Architectural Materials (Pure `material` DSL)
# ---------------------------------------------------------------------------
material parisianLimestone:
  stationary
  base:
    albedo = vec3(0.56, 0.50, 0.40)
    roughness = 0.78
    metal = 0.0
    coat = 0.04
    coatRoughness = 0.38
  field:
    let w = world
    # Horizontal ashlar stone masonry courses + staggered vertical mortar joints
    let row = floor(w[1] / 0.38'f32)
    let rowFrac = w[1] / 0.38'f32 - row
    let stag = (row - 2.0'f32 * floor(row * 0.5'f32)) * 0.5'f32
    let col = floor((w[0] + w[2]) / 0.82'f32 + stag)
    let colFrac = (w[0] + w[2]) / 0.82'f32 + stag - col
    let edgeY = min(rowFrac, 1.0'f32 - rowFrac)
    let edgeX = min(colFrac, 1.0'f32 - colFrac)
    let mortar = 1.0'f32 - smoothstep(0.010'f32, 0.026'f32, edgeY) * smoothstep(0.008'f32, 0.020'f32, edgeX)
    let grain = fbm3(w * 3.8'f32, 3, seed = 107'u32)
    let finePits = ridged3(w * 16.0'f32, 2, seed = 223'u32)
  relief(eps = 0.0012'f32):
    -mortar * 0.0048'f32 + grain * 0.0028'f32 - finePits * 0.0014'f32
  surface:
    let edgeWear = saturate(varying[0])
    let crevice = saturate(varying[1])
    let contact = saturate(varying[2])
    let blockTone = valueNoise3(vec3(col * 3.7'f32, row * 5.3'f32, 1.1'f32), seed = 311'u32) * 0.5'f32 + 0.5'f32
    let rainStreak = smoothstep(0.45'f32, 0.90'f32,
      fbm3(vec3(w[0] * 1.9'f32, w[1] * 0.28'f32, w[2] * 1.9'f32), 3, seed = 419'u32) * 0.5'f32 + 0.5'f32)
    let honey = vec3(0.64, 0.56, 0.44)
    let warmOchre = vec3(0.49, 0.42, 0.33)
    let paleEdge = vec3(0.76, 0.70, 0.59)
    var c = lerp(warmOchre, honey, 0.35'f32 + 0.65'f32 * blockTone + grain * 0.14'f32)
    c = lerp(c, paleEdge, edgeWear * 0.42'f32)
    let soot = saturate(crevice * 0.58'f32 + contact * 0.54'f32 + mortar * 0.48'f32 + rainStreak * 0.22'f32)
    albedo = c * (1.0'f32 - soot * 0.52'f32)
    roughness = clamp(0.74'f32 + soot * 0.16'f32 - edgeWear * 0.08'f32, 0.48'f32, 0.94'f32)

material dressedTrimStone:
  stationary
  base:
    albedo = vec3(0.68, 0.62, 0.52)
    roughness = 0.66
    metal = 0.0
    coat = 0.06
    coatRoughness = 0.32
  field:
    let w = world
    let chisel = fbm3(w * 6.5'f32, 3, seed = 509'u32)
    let micro = ridged3(w * 24.0'f32, 2, seed = 601'u32)
  relief(eps = 0.0009'f32):
    chisel * 0.0018'f32 - micro * 0.0008'f32
  surface:
    let edgeWear = saturate(varying[0])
    let crevice = saturate(varying[1])
    let contact = saturate(varying[2])
    let pat = fbm3(w * 2.2'f32, 2, seed = 701'u32) * 0.5'f32 + 0.5'f32
    var c = lerp(vec3(0.58, 0.52, 0.42), vec3(0.76, 0.70, 0.59), pat)
    c = lerp(c, vec3(0.84, 0.79, 0.68), edgeWear * 0.44'f32)
    let dark = saturate(crevice * 0.66'f32 + contact * 0.56'f32)
    albedo = c * (1.0'f32 - dark * 0.56'f32)
    roughness = clamp(0.62'f32 + dark * 0.22'f32 - edgeWear * 0.10'f32, 0.38'f32, 0.92'f32)

material rusticatedPlinthGranite:
  stationary
  base:
    albedo = vec3(0.32, 0.30, 0.27)
    roughness = 0.76
    metal = 0.0
    coat = 0.10
    coatRoughness = 0.26
  field:
    let w = world
    let crag = fbm3(w * 7.5'f32, 3, seed = 811'u32)
    let speck = ridged3(w * 34.0'f32, 2, seed = 853'u32)
  relief(eps = 0.0011'f32):
    crag * 0.0038'f32 + speck * 0.0014'f32
  surface:
    let edgeWear = saturate(varying[0])
    let contact = saturate(varying[2])
    let damp = 1.0'f32 - smoothstep(-0.02'f32, 0.42'f32, w[1])
    var c = lerp(vec3(0.24, 0.225, 0.205), vec3(0.40, 0.375, 0.335), saturate(crag * 0.5'f32 + 0.5'f32))
    c = lerp(c, vec3(0.48, 0.45, 0.40), edgeWear * 0.35'f32)
    albedo = c * lerp(1.0'f32, 0.52'f32, saturate(damp * 0.65'f32 + contact * 0.55'f32))
    roughness = clamp(lerp(0.78'f32, 0.36'f32, damp * 0.7'f32), 0.28'f32, 0.92'f32)
    coat = damp * 0.35'f32

material oiledMahogany:
  stationary
  base:
    albedo = vec3(0.14, 0.046, 0.024)
    roughness = 0.28
    metal = 0.0
    coat = 0.48
    coatRoughness = 0.14
  field:
    let w = world
    # Tight vertical fine French mahogany cathedral grain (subtle, never zebra-striped!)
    let warp = fbm3(vec3(w[0] * 3.2'f32, w[1] * 0.8'f32, w[2] * 3.2'f32), 2, seed = 919'u32)
    let grain = sin(w[0] * 92.0'f32 + w[2] * 92.0'f32 + warp * 2.2'f32) * 0.5'f32 + 0.5'f32
    let pores = valueNoise3(vec3(w[0] * 180.0'f32, w[1] * 28.0'f32, w[2] * 180.0'f32), seed = 947'u32) * 0.5'f32 + 0.5'f32
  relief(eps = 0.0005'f32):
    grain * 0.00018'f32 - pores * 0.00012'f32
  surface:
    let edgeWear = saturate(varying[0])
    let contact = saturate(varying[2])
    var c = lerp(vec3(0.105, 0.032, 0.016), vec3(0.175, 0.062, 0.032), grain * 0.65'f32 + pores * 0.35'f32)
    c = lerp(c, vec3(0.28, 0.12, 0.062), edgeWear * 0.24'f32)
    albedo = c * (1.0'f32 - contact * 0.45'f32)
    roughness = clamp(0.26'f32 + contact * 0.24'f32 - edgeWear * 0.06'f32, 0.16'f32, 0.62'f32)

material heritageShutterGreen:
  stationary
  base:
    albedo = vec3(0.11, 0.19, 0.15)
    roughness = 0.52
    metal = 0.0
    coat = 0.16
    coatRoughness = 0.26
  field:
    let w = world
    let brush = valueNoise3(vec3(w[0] * 14.0'f32, w[1] * 92.0'f32, w[2] * 14.0'f32), seed = 977'u32)
  relief(eps = 0.0007'f32):
    brush * 0.00028'f32
  surface:
    let edgeWear = saturate(varying[0])
    let contact = saturate(varying[2])
    var c = lerp(vec3(0.08, 0.15, 0.12), vec3(0.15, 0.25, 0.19), brush * 0.5'f32 + 0.5'f32)
    c = lerp(c, vec3(0.30, 0.24, 0.17), edgeWear * 0.30'f32)
    albedo = c * (1.0'f32 - contact * 0.38'f32)
    roughness = clamp(0.48'f32 + contact * 0.22'f32, 0.30'f32, 0.80'f32)

material forgedWroughtIron:
  stationary
  base:
    albedo = vec3(0.055, 0.058, 0.062)
    roughness = 0.36
    metal = 0.86
    coat = 0.12
    coatRoughness = 0.22
  field:
    let w = world
    let hammer = fbm3(w * 28.0'f32, 2, seed = 1031'u32)
  relief(eps = 0.0005'f32):
    hammer * 0.00045'f32
  surface:
    let edgeWear = saturate(varying[0])
    let contact = saturate(varying[2])
    var c = lerp(vec3(0.04, 0.042, 0.046), vec3(0.09, 0.092, 0.096), edgeWear * 0.55'f32)
    # Subtle warm oxidized iron patina in sheltered joints
    c = lerp(c, vec3(0.14, 0.075, 0.045), contact * 0.30'f32)
    albedo = c
    roughness = clamp(0.34'f32 + contact * 0.26'f32 - edgeWear * 0.12'f32, 0.18'f32, 0.72'f32)

material agedPatinatedBrass:
  stationary
  base:
    albedo = vec3(0.76, 0.58, 0.26)
    roughness = 0.26
    metal = 0.92
    coat = 0.14
    coatRoughness = 0.16
  field:
    let w = world
    let rub = fbm3(w * 18.0'f32, 2, seed = 1091'u32) * 0.5'f32 + 0.5'f32
  relief(eps = 0.0004'f32):
    rub * 0.00018'f32
  surface:
    let edgeWear = saturate(varying[0])
    let contact = saturate(varying[2])
    var c = lerp(vec3(0.42, 0.32, 0.14), vec3(0.84, 0.67, 0.32), saturate(rub * 0.55'f32 + edgeWear * 0.55'f32))
    c = lerp(c, vec3(0.16, 0.14, 0.09), contact * 0.45'f32)
    albedo = c
    roughness = clamp(0.24'f32 + contact * 0.28'f32 - edgeWear * 0.08'f32, 0.14'f32, 0.62'f32)

material mansardSlate:
  stationary
  base:
    albedo = vec3(0.13, 0.15, 0.18)
    roughness = 0.48
    metal = 0.04
    coat = 0.18
    coatRoughness = 0.28
  field:
    let w = world
    let row = floor(w[1] / 0.24'f32)
    let rFrac = w[1] / 0.24'f32 - row
    let stag = (row - 2.0'f32 * floor(row * 0.5'f32)) * 0.5'f32
    let col = floor((w[0] + w[2]) / 0.22'f32 + stag)
    let cFrac = (w[0] + w[2]) / 0.22'f32 + stag - col
    let lapStep = smoothstep(0.0'f32, 0.12'f32, rFrac)
    let seam = 1.0'f32 - smoothstep(0.02'f32, 0.06'f32, min(cFrac, 1.0'f32 - cFrac))
    let flake = fbm3(w * 9.0'f32, 2, seed = 1151'u32)
  relief(eps = 0.0010'f32):
    lapStep * 0.0038'f32 - seam * 0.0022'f32 + flake * 0.0014'f32
  surface:
    let h = valueNoise3(vec3(col * 4.1'f32, row * 6.7'f32, 0.5'f32), seed = 1181'u32) * 0.5'f32 + 0.5'f32
    let slateA = vec3(0.095, 0.112, 0.138)
    let slateB = vec3(0.175, 0.195, 0.225)
    albedo = lerp(slateA, slateB, h) * (1.0'f32 - seam * 0.42'f32)
    roughness = clamp(0.42'f32 + h * 0.16'f32, 0.30'f32, 0.68'f32)

material parisianCobble:
  stationary
  base:
    albedo = vec3(0.24, 0.23, 0.215)
    roughness = 0.52
    metal = 0.0
    coat = 0.24
    coatRoughness = 0.22
  field:
    let w = world
    let cell = voronoi2(w[0] * 5.2'f32, w[2] * 5.2'f32, jitter = 0.42'f32, seed = 1229'u32)
    let dome = smoothstep(0.04'f32, 0.22'f32, cell.edgeDist)
    let grit = fbm3(w * 14.0'f32, 2, seed = 1277'u32)
  relief(eps = 0.0015'f32):
    dome * 0.0085'f32 + grit * 0.0018'f32
  surface:
    let stoneVar = sin(cell.cellId * 37.3'f32) * 0.5'f32 + 0.5'f32
    let coolGranite = vec3(0.19, 0.195, 0.205)
    let warmPorphyry = vec3(0.29, 0.26, 0.23)
    var c = lerp(coolGranite, warmPorphyry, stoneVar)
    c = lerp(vec3(0.08, 0.075, 0.07), c, dome)
    albedo = c
    roughness = clamp(lerp(0.84'f32, 0.34'f32, dome), 0.26'f32, 0.88'f32)
    coat = dome * 0.32'f32

# ---------------------------------------------------------------------------
# 4. Ornate Parisian Street Lantern Helper
# ---------------------------------------------------------------------------
proc addParisianLampPost(art: var Sculpture, site: Mount, pal: ArchitecturalPalette) =
  let postMesh = turnedBalusterMesh(lanternPostProfile(), sides = 24)
  art.put(site, "lamp_post", postMesh, pal.iron)
  # Hexagonal glass lantern cage atop post
  let cageY = 3.06'f32
  let cageH = 0.52'f32
  for i in 0..<6:
    let a = float32(i) * float32(PI) / 3.0'f32
    let rib = sweep(proc(t: float32): Point[Local] =
      let r = 0.11'f32 + 0.075'f32 * t
      localPoint(cos(a) * r, cageY + t * cageH, sin(a) * r),
      proc(t: float32): float32 = 0.009'f32, 8, 5)
    art.put(site, "cage_rib_" & $i, rib, pal.iron)
  # Warm incandescent gas mantle bulb inside lantern
  art.put(site, "gas_mantle", ball(0.062'f32, 14, 10), pal.interiorGlow,
          moveBy(0'f32, cageY + cageH * 0.52'f32, 0'f32))
  # Stepped pagoda lantern cap + brass spire finial
  let cap = revolve(@[(0.22'f32, 0.0'f32), (0.14'f32, 0.10'f32), (0.04'f32, 0.22'f32), (0.005'f32, 0.34'f32)], 12)
  art.put(site, "lantern_cap", cap, pal.iron, moveBy(0'f32, cageY + cageH, 0'f32))
  art.put(site, "lantern_finial", ball(0.025'f32, 12, 8), pal.brass,
          moveBy(0'f32, cageY + cageH + 0.35'f32, 0'f32))

# ---------------------------------------------------------------------------
# 5. Sky & Environment Definition
# ---------------------------------------------------------------------------
proc goldenParisSky(eye: Point[World], dir: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  let y = clamp(dir.y, 0.0'f32, 1.0'f32)
  let horizon = vec3(1.18, 0.84, 0.58)
  let midSky = vec3(0.42, 0.56, 0.82)
  let zenith = vec3(0.16, 0.28, 0.54)
  let t1 = pow(y, 0.42'f32)
  let t2 = pow(y, 1.25'f32)
  lerp(lerp(horizon, midSky, t1), zenith, t2)

environment pub romanticVillaEnv:
  params:
    seed: uint32 = 42'u32

  climate:
    # Raking golden-hour afternoon sun from upper-left-front: carves deep shadows under every cornice & flute!
    sunDir = unit(vec3(-0.74, 0.46, 0.49))
    sunColor = vec3(7.6, 5.2, 3.1)
    sunDiameter = 0.65
    sunKelvin = 4550.0
    spectral = true
    entropyRadius = 0.09
    skyHorizon = vec3(0.95, 0.72, 0.50)
    skyZenith = vec3(0.18, 0.30, 0.56)
    ambient = vec3(0.24, 0.28, 0.36)
    exposure = 1.02
    film = fmAgXPunchy
    bounces = 4
    bloom = 0.08
    halation = 0.06
    grain = 0.008
    vignette = 0.14

  sky: goldenParisSky

  marks:
    compareCenter:
      at = worldPoint(0.0, 5.8, 0.0)
      facing = worldDirection(0, 0, 1)
    romanticCenter:
      at = worldPoint(4.75, 5.9, 0.0)
      facing = worldDirection(0, 0, 1)
    portalHero:
      at = worldPoint(4.75, 2.95, 0.05)
      facing = worldDirection(0, 0, 1)

  lights:
    point "lanternGlow":
      at = worldPoint(0.25, 3.35, 2.35)
      power = vec3(18.0, 10.5, 4.2)
      radius = 0.09
    point "foyerWarmth":
      at = worldPoint(4.75, 3.15, -0.35)
      power = vec3(14.0, 7.2, 2.4)
      radius = 0.18

  setups:
    sideBySide:
      # Same 16-line facade blueprint: ModernStarter (left) vs RomanticBeauxArts (right), full roof & cresting!
      eye = worldPoint(0.9, 3.8, 22.8)
      aim = compareCenter
      aimOffset = vec3(0.0, 0.25, 0.0)
      focus = compareCenter
      mm = 28.0
      stop = 8.0
      duration = 1.0

    heroFacade:
      # Full architectural portrait of the Romantic Beaux-Arts townhouse from entry steps to mansard cresting
      eye = worldPoint(9.2, 2.8, 14.8)
      aim = romanticCenter
      aimOffset = vec3(-0.30, 0.10, 0.0)
      focus = romanticCenter
      mm = 28.0
      stop = 6.3
      duration = 1.0

    portalCloseup:
      # Museum-grade close-up: bolection mahogany doors, brass knockers, radial fanlight,
      # radiating stone voussoirs, SDF-carved rosette keystone, fluted pilaster capitals & belt course!
      eye = worldPoint(6.65, 2.55, 5.05)
      aim = portalHero
      aimOffset = vec3(-0.12, 0.08, 0.0)
      focus = portalHero
      mm = 38.0
      stop = 4.5
      duration = 1.0

  static:
    let pal = ArchitecturalPalette(
      stone: parisianLimestone(),
      trimStone: dressedTrimStone(),
      plinthStone: rusticatedPlinthGranite(),
      wood: oiledMahogany(),
      shutterWood: heritageShutterGreen(),
      iron: forgedWroughtIron(),
      brass: agedPatinatedBrass(),
      slate: mansardSlate(),
      zinc: enamel(vec3(0.32, 0.36, 0.40), metal = 0.72'f32, roughness = 0.42'f32),
      glass: enamel(vec3(0.025, 0.04, 0.055), metal = 0.0'f32, roughness = 0.04'f32, coat = 0.96'f32, coatRoughness = 0.03'f32),
      interiorGlow: enamel(vec3(0.95, 0.64, 0.28), metal = 0.0'f32, roughness = 0.85'f32, glow = vec3(3.6, 1.85, 0.58))
    )

    # Cobblestone Parisian street + dressed granite sidewalk curb
    let cobbleMat = parisianCobble()
    art.put(rootMount, "street", blockMesh(vec3(42.0, 0.20, 28.0)), cobbleMat,
            moveBy(0.0, -0.26, 9.0))
    art.put(rootMount, "sidewalk", blockMesh(vec3(36.0, 0.16, 3.4), metres(0.018'f32), 2),
            pal.plinthStone, moveBy(0.0, -0.08, 1.15))

    # LEFT (x = -4.75): Exact same `parisianTownhouse` blueprint compiled as `aoModernStarter`!
    art.parisianTownhouse(rootMount.child("starter_house", moveBy(-4.75, 0.0, 0.0)),
                          order = aoModernStarter, palette = pal)

    # RIGHT (x = +4.75): Exact same `parisianTownhouse` blueprint compiled as `aoRomanticBeauxArts`!
    art.parisianTownhouse(rootMount.child("romantic_house", moveBy(4.75, 0.0, 0.0)),
                          order = aoRomanticBeauxArts, palette = pal)

    # Subtle background street continuation stone wing far right so hero shot feels grounded
    art.put(rootMount, "neighbor_wing", blockMesh(vec3(6.5, 9.4, 4.2), metres(0.012'f32), 1),
            pal.stone, moveBy(12.35, 4.7, -2.35))

    # Cast-iron Parisian street lantern standing at the sidewalk curb between the two facades
    art.addParisianLampPost(rootMount.child("street_lamp", moveBy(0.25, 0.0, 2.35)), pal)

proc oidnFinish(img: var Image, g: Guides) =
  denoise(img, g)

when isMainModule:
  let outDir = if paramCount() >= 1: paramStr(1) else: "build/romantic_villa"
  let width = if paramCount() >= 2: parseInt(paramStr(2)) else: 960
  let spp = if paramCount() >= 3: parseInt(paramStr(3)) else: 24
  let workers = if paramCount() >= 4: parseInt(paramStr(4)) else: 12

  createDir(outDir)
  let t0 = getMonoTime()
  let env = romanticVillaEnv()
  let buildMs = inMilliseconds(getMonoTime() - t0)
  echo "Built Romantic Villa Showcase in ", buildMs, " ms | static pieces: ", env.staticPieces.len

  let cfg = take(width = width, samples = spp, workers = workers, slices = 1)
  for setup in [RomanticVillaEnvSetup.sideBySide,
                RomanticVillaEnvSetup.heroFacade,
                RomanticVillaEnvSetup.portalCloseup]:
    let ts = getMonoTime()
    let comp = env.setupComposition(setup)
    let rf = expose(comp, 0, cfg, finish = oidnFinish)
    let stem = outDir / $setup
    writeFrame(rf, stem)
    echo "Rendered ", $setup, " -> ", stem & ".ppm",
         " (", rf.faces, " tris, ", inMilliseconds(getMonoTime() - ts), " ms)"
