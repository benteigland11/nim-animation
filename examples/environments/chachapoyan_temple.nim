## Chachapoyan Idol Temple ("Raiders of the Lost Ark") — Programmatic Realism Edition
##
## Built on `sculpt/environment` with full physical & geometric compounding:
## - Compile-time checked `environment` macro (`ChachapoyanTempleParams`, `Mark`, `Setup`)
## - Automatic per-vertex geometric entropy baking (`edgeConvexity`, `creviceDust`, `contactGrime`)
## - Continuous smooth-blended implicit SDF cast-gold Fertility Idol (`sculpt/implicit` surface nets)
## - Fractured/spalled stone masonry (`weatheredBlock`, `addWeatheredFlagstoneFloor`, `addWeatheredAshlarWall`)
## - Physical standing rainwater puddles (`IOR = 1.333`) with capillary wet-stone darkening halos
## - Gnarled sweeping jungle tree roots, Embree 4 curve fern rosettes, swaying vines & cobwebs
## - Hero-wavelength spectral path transport (`spectral = true`, Planckian `sunKelvin`) + AgX Punchy
## - Four validated cinema camera setups (`establishing`, `idolHero`, `oculusShaft`, `trapFloorLow`)
import std/math
import ../../src/sculpt/environment
import ../../src/sculpt/implicit
import ../../src/sculpt/asset_craft
import ../../src/sculpt/craft_materials
export environment

craftMaterial pub chachapoyanJade:
  ## Deep Mesoamerican carved emerald-jade serpentine with dark soot in carved recesses
  substrate veinedMarble(base = vec3(0.022, 0.115, 0.068), vein = vec3(0.28, 0.52, 0.34), goldVein = vec3(0.18, 0.34, 0.14), polish = 0.86, sss = 0.32)
  patina sulfurSoot(strength = 0.45)
  seed = 1936'u32

craftMaterial pub chachapoyanHammeredGold:
  ## Ancient lost-wax hammered ceremonial gold with micro-peen facets, warm bole wear & dark temple soot
  substrate castMetal(base = vec3(0.68, 0.48, 0.12), highlight = vec3(0.98, 0.82, 0.34), roughness = 0.22, metal = 0.96)
  tooling hammerPeen(scale = 52.0, depth = 0.00055, strength = 0.62)
  patina boleWear(bole = vec3(0.26, 0.12, 0.04), strength = 0.28)
  patina sulfurSoot(strength = 0.54)
  seed = 1937'u32

# ---------------------------------------------------------------------------
# Compiled Entropy-Coupled Procedural Materials (Zero External Textures)
# ---------------------------------------------------------------------------

material pub templeLimestone:
  stationary
  base:
    albedo = vec3(0.22, 0.195, 0.155)
    roughness = 0.80
    metal = 0.0
    coat = 0.08
    coatRoughness = 0.22
  field:
    let w = world
    let strat = fbm3(vec3(w[0] * 0.72'f32, w[1] * 3.4'f32, w[2] * 0.72'f32), 4, seed = 101'u32)
    let chisel = ridged3(vec3(w[0] * 7.2'f32, w[1] * 10.5'f32, w[2] * 7.2'f32), 3, seed = 211'u32)
    let pits = smoothstep(0.64'f32, 0.93'f32, fbm3(w * 15.5'f32, 3, seed = 307'u32) * 0.5'f32 + 0.5'f32)
    let crag = fbm3(w * 2.4'f32, 3, seed = 409'u32)
  relief:
    strat * 0.012'f32 + chisel * 0.0065'f32 - pits * 0.009'f32 + crag * 0.007'f32
  surface:
    # Baked geometric entropy channels from `bakeSceneEntropy`:
    # varying[0] = edgeConvexity (chipped worn edges)
    # varying[1] = creviceDust   (upward moss/silt in recesses)
    # varying[2] = contactGrime  (capillary darkening at stone/floor/column contacts)
    let edgeWear = saturate(varying[0])
    let crevice = saturate(varying[1])
    let contact = saturate(varying[2])
    let upFacing = saturate(normal[1])

    let mossNoise = fbm3(w * 1.9'f32 + vec3(0.4'f32, 0.0'f32, -0.7'f32), 4, seed = 521'u32) * 0.5'f32 + 0.5'f32
    # Capillary ground-moisture wicking near the damp floor + vertical water seepage streaks
    let capillary = 1.0'f32 - smoothstep(-0.02'f32, 0.42'f32, w[1])
    let seepage = smoothstep(0.54'f32, 0.88'f32,
      fbm3(vec3(w[0] * 1.55'f32, w[1] * 0.30'f32, w[2] * 1.55'f32), 3, seed = 613'u32) * 0.5'f32 + 0.5'f32)
    let damp = saturate(capillary * 0.88'f32 + seepage * 0.48'f32 + contact * 0.42'f32)

    let mossMask = smoothstep(0.44'f32, 0.78'f32,
      mossNoise + upFacing * 0.24'f32 + crevice * 0.34'f32 + damp * 0.14'f32 - edgeWear * 0.22'f32) *
      (0.20'f32 + 0.80'f32 * max(upFacing, crevice))

    let darkStone = vec3(0.155, 0.135, 0.105)
    let warmStone = vec3(0.295, 0.250, 0.188)
    let chippedEdge = vec3(0.365, 0.315, 0.240)
    let stone0 = lerp(darkStone, warmStone, saturate(strat * 0.5'f32 + 0.5'f32))
    let stone1 = lerp(stone0, chippedEdge, edgeWear * 0.42'f32)
    let mossCol = lerp(vec3(0.036, 0.072, 0.024), vec3(0.088, 0.132, 0.044), saturate(crag * 0.5'f32 + 0.5'f32))
    let col0 = lerp(stone1, mossCol, mossMask * 0.78'f32)

    # Real porous wetting darkening + contact grime occlusion (keep dry upper stone authentically matte!)
    let wetDark = lerp(1.0'f32, 0.48'f32, damp * 0.82'f32)
    let grimeDark = lerp(1.0'f32, 0.55'f32, contact * 0.72'f32 + crevice * 0.28'f32)
    albedo = col0 * wetDark * grimeDark * (1.0'f32 - pits * 0.34'f32)
    roughness = clamp(lerp(0.88'f32, 0.32'f32, capillary * 0.85'f32 + seepage * 0.35'f32) + mossMask * 0.16'f32 - edgeWear * 0.06'f32,
                      0.24'f32, 0.96'f32)
    coat = (capillary * 0.44'f32 + seepage * 0.12'f32) * (1.0'f32 - mossMask * 0.88'f32)
    coatRoughness = lerp(0.28'f32, 0.07'f32, capillary)

material pub templeCarvedTrim:
  stationary
  base:
    albedo = vec3(0.24, 0.19, 0.13)
    roughness = 0.72
    metal = 0.0
    coat = 0.08
    coatRoughness = 0.22
  field:
    let w = world
    let band = abs(sin(w[1] * 14.0'f32))
    let stepGroove = smoothstep(0.06'f32, 0.22'f32, band)
    let flute = smoothstep(0.15'f32, 0.72'f32, abs(sin((w[0] + w[2]) * 18.0'f32))) * stepGroove
    let chisel = ridged3(vec3(w[0] * 7.5'f32, w[1] * 12.0'f32, w[2] * 7.5'f32), 3, seed = 719'u32)
    let grain = fbm3(w * 6.5'f32, 3, seed = 733'u32)
  relief:
    stepGroove * 0.008'f32 + flute * 0.004'f32 + chisel * 0.0048'f32 + grain * 0.004'f32
  surface:
    let edgeWear = saturate(varying[0])
    let crevice = saturate(varying[1])
    let contact = saturate(varying[2])
    let pat = fbm3(w * 2.1'f32, 3, seed = 809'u32) * 0.5'f32 + 0.5'f32
    let ochre = lerp(vec3(0.15, 0.115, 0.075), vec3(0.32, 0.24, 0.155), pat)
    let worn = lerp(ochre, vec3(0.38, 0.30, 0.205), edgeWear * 0.38'f32)
    let grime = saturate((1.0'f32 - stepGroove) * 0.42'f32 + contact * 0.48'f32 + crevice * 0.30'f32)
    albedo = worn * (1.0'f32 - grime * 0.68'f32)
    roughness = clamp(0.70'f32 - edgeWear * 0.12'f32 + grime * 0.20'f32, 0.32'f32, 0.94'f32)

material pub templeTrapTile:
  stationary
  base:
    albedo = vec3(0.145, 0.130, 0.112)
    roughness = 0.46
    metal = 0.02
    coat = 0.34
    coatRoughness = 0.12
  field:
    let p = local
    let w = world
    let edge = max(abs(p[0]), abs(p[2]))
    let borderGroove = smoothstep(0.28'f32, 0.32'f32, edge) * (1.0'f32 - smoothstep(0.34'f32, 0.38'f32, edge))
    let glyph = sin(p[0] * 36.0'f32) * cos(p[2] * 36.0'f32) * (1.0'f32 - smoothstep(0.18'f32, 0.26'f32, edge))
    let chip = fbm3(w * 9.5'f32, 3, seed = 907'u32)
  relief:
    -borderGroove * 0.009'f32 + glyph * 0.0038'f32 + chip * 0.0045'f32
  surface:
    let edgeWear = saturate(varying[0])
    let contact = saturate(varying[2])
    let damp = saturate(fbm3(w * 1.7'f32, 3, seed = 953'u32) * 0.5'f32 + 0.58'f32)
    let wear = 1.0'f32 - smoothstep(0.08'f32, 0.34'f32, sqrt(p[0] * p[0] + p[2] * p[2]))
    let baseStone = lerp(vec3(0.105, 0.092, 0.078), vec3(0.21, 0.18, 0.145), saturate(wear * 0.6'f32 + edgeWear * 0.35'f32))
    albedo = baseStone * (1.0'f32 - borderGroove * 0.48'f32) * lerp(1.0'f32, 0.56'f32, damp * 0.7'f32 + contact * 0.25'f32)
    roughness = clamp(lerp(0.56'f32, 0.14'f32, damp * 0.78'f32 + wear * 0.20'f32), 0.10'f32, 0.82'f32)
    coat = damp * 0.62'f32
    coatRoughness = lerp(0.14'f32, 0.035'f32, damp)

material pub templeRainPuddle:
  stationary
  base:
    albedo = vec3(0.025, 0.032, 0.026)
    roughness = 0.028
    metal = 0.0
    refract = 0.62
    ior = 1.333
    coat = 0.94
    coatRoughness = 0.020
  field:
    let w = world
    # Ultra-subtle surface tension micro-ripples & concentric cavern-drip wavelets
    let r1 = sqrt((w[0] - 0.55'f32) * (w[0] - 0.55'f32) + (w[2] - 1.95'f32) * (w[2] - 1.95'f32))
    let dripRing = sin(r1 * 48.0'f32) * exp(-r1 * 3.8'f32) * 0.00045'f32
    let breeze = fbm3(vec3(w[0] * 4.5'f32, 0.2'f32, w[2] * 4.5'f32), 2, seed = 1601'u32) * 0.00025'f32
  relief:
    dripRing + breeze
  surface:
    let silt = smoothstep(0.45'f32, 0.92'f32, fbm3(w * 3.2'f32, 3, seed = 1627'u32) * 0.5'f32 + 0.5'f32) * 0.22'f32
    albedo = lerp(vec3(0.018, 0.024, 0.020), vec3(0.065, 0.060, 0.042), silt)
    roughness = lerp(0.022'f32, 0.095'f32, silt)

material pub obsidianPlinth:
  stationary
  base:
    albedo = vec3(0.028, 0.026, 0.030)
    roughness = 0.16
    metal = 0.08
    coat = 0.72
    coatRoughness = 0.07
  field:
    let w = world
    let micro = fbm3(w * 24.0'f32, 2, seed = 1013'u32)
  relief:
    micro * 0.0015'f32
  surface:
    let contact = saturate(varying[2])
    let dustRim = smoothstep(0.42'f32, 0.85'f32, fbm3(w * 6.5'f32, 3, seed = 1049'u32) * 0.5'f32 + 0.5'f32) * 0.24'f32 + contact * 0.25'f32
    albedo = lerp(vec3(0.022, 0.021, 0.025), vec3(0.11, 0.095, 0.070), saturate(dustRim))
    roughness = lerp(0.12'f32, 0.56'f32, saturate(dustRim))

material pub chachapoyanGold:
  stationary
  base:
    albedo = vec3(0.99, 0.75, 0.21)
    roughness = 0.22
    metal = 0.98
    coat = 0.20
    coatRoughness = 0.12
  field:
    let p = local
    # Artisanal hand-peened casting dimples + micro-scratches from centuries of handling
    let peen = abs(fbm3(p * 62.0'f32, 3, seed = 1151'u32))
    let scratch = ridged3(vec3(p[0] * 48.0'f32 + p[1] * 24.0'f32, p[1] * 70.0'f32, p[2] * 48.0'f32), 2, seed = 1217'u32)
  relief:
    peen * 0.0018'f32 + scratch * 0.0006'f32
  surface:
    # Entropy-driven casting realism:
    # Raised ridges (varying[0]) burnish to radiant 22k gold;
    # Hollows & contact seams (varying[1], varying[2]) hold dark oxidized antique bronze patina!
    let polish = saturate(varying[0])
    let crevice = saturate(varying[1])
    let contact = saturate(varying[2])
    let tarnishNoise = fbm3(p * 20.0'f32, 3, seed = 1289'u32) * 0.5'f32 + 0.5'f32
    let patina = saturate(crevice * 0.65'f32 + contact * 0.55'f32 + smoothstep(0.58'f32, 0.90'f32, tarnishNoise) * 0.30'f32 - polish * 0.45'f32)
    let pureGold = vec3(1.00, 0.77, 0.23)
    let darkBronze = vec3(0.28, 0.16, 0.04)
    albedo = lerp(pureGold, darkBronze, patina * 0.62'f32)
    roughness = clamp(0.15'f32 + peen * 0.11'f32 + patina * 0.34'f32 - polish * 0.05'f32, 0.11'f32, 0.58'f32)
    metal = lerp(0.99'f32, 0.65'f32, patina * 0.58'f32)

material pub rootBark:
  stationary
  base:
    albedo = vec3(0.10, 0.072, 0.044)
    roughness = 0.82
    metal = 0.0
    coat = 0.12
    coatRoughness = 0.28
  field:
    let w = world
    let barkRidge = ridged3(vec3(w[0] * 14.0'f32, w[1] * 4.2'f32, w[2] * 14.0'f32), 3, seed = 1367'u32)
    let moss = fbm3(w * 4.5'f32, 3, seed = 1381'u32)
  relief:
    barkRidge * 0.008'f32 + moss * 0.003'f32
  surface:
    let up = saturate(normal[1])
    let mossMask = smoothstep(0.35'f32, 0.75'f32, (moss * 0.5'f32 + 0.5'f32) + up * 0.35'f32) * up
    let wetBark = lerp(vec3(0.068, 0.048, 0.028), vec3(0.14, 0.098, 0.056), barkRidge)
    albedo = lerp(wetBark, vec3(0.045, 0.088, 0.028), mossMask * 0.72'f32)
    roughness = clamp(0.84'f32 - barkRidge * 0.14'f32 + mossMask * 0.08'f32, 0.45'f32, 0.95'f32)

material pub jungleVine:
  stationary
  base:
    albedo = vec3(0.058, 0.088, 0.032)
    roughness = 0.62
    metal = 0.0
    sss = 0.22
    sssRadius = vec3(0.008, 0.016, 0.004)
    coat = 0.18
    coatRoughness = 0.24
  field:
    let w = world
    let bark = fbm3(vec3(w[0] * 14.0'f32, w[1] * 4.5'f32, w[2] * 14.0'f32), 3, seed = 1409'u32)
  surface:
    let t = saturate(bark * 0.5'f32 + 0.5'f32)
    albedo = lerp(vec3(0.048, 0.044, 0.022), vec3(0.088, 0.132, 0.038), t)
    roughness = lerp(0.70'f32, 0.40'f32, t)

material pub jungleFern:
  stationary
  base:
    albedo = vec3(0.062, 0.125, 0.034)
    roughness = 0.48
    metal = 0.0
    sss = 0.32
    sssRadius = vec3(0.010, 0.022, 0.005)
    coat = 0.28
    coatRoughness = 0.18
  surface:
    let tip = saturate(uv[1])
    albedo = lerp(vec3(0.035, 0.075, 0.020), vec3(0.11, 0.19, 0.048), tip)

material pub cobwebSilk:
  stationary
  base:
    albedo = vec3(0.68, 0.65, 0.58)
    roughness = 0.38
    metal = 0.0
    sheen = 0.90
    grazing = vec3(0.95, 0.90, 0.80)
  surface:
    albedo = vec3(0.76, 0.72, 0.64)

material pub dustMoteFinish:
  base:
    albedo = vec3(0.95, 0.80, 0.48)
    roughness = 0.45
    metal = 0.0
    sheen = 0.65
  surface:
    let glowBoost = 0.16'f32 + 0.26'f32 * saturate(varying[2])
    albedo = vec3(0.96, 0.82, 0.52)
    glow = vec3(0.42, 0.30, 0.13) * glowBoost

# ---------------------------------------------------------------------------
# Organic Cast-Gold Fertility Idol via Implicit SDF Surface Nets (`implicit.nim`)
# ---------------------------------------------------------------------------

func sdEllipsoid(p, c, r: Vec3): float32 {.inline.} =
  let q = p - c
  let k0 = length(vec3(q[0] / r[0], q[1] / r[1], q[2] / r[2]))
  if k0 < 1e-6'f32: return -min(r[0], min(r[1], r[2]))
  let k1 = length(vec3(q[0] / (r[0] * r[0]), q[1] / (r[1] * r[1]), q[2] / (r[2] * r[2])))
  k0 * (k0 - 1.0'f32) / max(k1, 1e-6'f32)

func sdCapsule(p, a, b: Vec3, r: float32): float32 {.inline.} =
  let pa = p - a
  let ba = b - a
  let h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-8'f32), 0'f32, 1'f32)
  length(pa - ba * h) - r

func sdRoundBox(p, c, b: Vec3, r: float32): float32 {.inline.} =
  let q = vec3(abs(p[0] - c[0]) - b[0], abs(p[1] - c[1]) - b[1], abs(p[2] - c[2]) - b[2])
  length(vec3(max(q[0], 0'f32), max(q[1], 0'f32), max(q[2], 0'f32))) +
    min(max(q[0], max(q[1], q[2])), 0'f32) - r

func sdTorusZ(p, c: Vec3, majorR, minorR: float32): float32 {.inline.} =
  let q = p - c
  let radial = sqrt(q[0] * q[0] + q[1] * q[1]) - majorR
  sqrt(radial * radial + q[2] * q[2]) - minorR

func smin(a, b, k: float32): float32 {.inline.} =
  let h = clamp(0.5'f32 + 0.5'f32 * (b - a) / k, 0'f32, 1'f32)
  lerp(b, a, h) - k * h * (1.0'f32 - h)

func smax(a, b, k: float32): float32 {.inline.} =
  -smin(-a, -b, k)

func chachapoyanIdolField(p: Vec3): float32 =
  ## Continuous organic SDF for the iconic Chachapoyan Golden Fertility Idol (~0.33m tall).
  ## Sculpted as one cast-metal piece: squat base, seated knees, cradled forearms, broad skull,
  ## heavy overhanging brow, deep eye hollows, wide grimacing mouth, earspools & curved crown.
  let symX = abs(p[0])
  let ps = vec3(symX, p[1], p[2])

  # 1. Flared circular seated plinth base & crouched torso
  let baseDisc = sdEllipsoid(p, vec3(0.0, 0.022, 0.0), vec3(0.072, 0.026, 0.068))
  let belly = sdEllipsoid(p, vec3(0.0, 0.078, 0.008), vec3(0.058, 0.066, 0.056))
  let shoulders = sdEllipsoid(p, vec3(0.0, 0.122, 0.002), vec3(0.068, 0.032, 0.048))
  let neck = sdCapsule(p, vec3(0, 0.125, 0.002), vec3(0, 0.158, 0.004), 0.036'f32)
  var d = smin(baseDisc, belly, 0.018'f32)
  d = smin(d, shoulders, 0.016'f32)
  d = smin(d, neck, 0.014'f32)

  # Folded squatting thighs/knees + cradled arms/hands
  let knee = sdEllipsoid(ps, vec3(0.046, 0.046, 0.032), vec3(0.034, 0.036, 0.040))
  let arm = sdCapsule(ps, vec3(0.062, 0.118, 0.008), vec3(0.042, 0.072, 0.046), 0.018'f32)
  d = smin(d, knee, 0.014'f32)
  d = smin(d, arm, 0.012'f32)

  # 2. Iconic wide sculptural head, heavy brow, broad cheekbones, nose & jaw
  let skull = sdEllipsoid(p, vec3(0.0, 0.212, 0.004), vec3(0.068, 0.066, 0.062))
  let jaw = sdEllipsoid(p, vec3(0.0, 0.174, 0.014), vec3(0.058, 0.034, 0.054))
  let cheek = sdEllipsoid(ps, vec3(0.038, 0.198, 0.044), vec3(0.028, 0.024, 0.026))
  let brow = sdCapsule(ps, vec3(0.0, 0.236, 0.052), vec3(0.044, 0.232, 0.042), 0.014'f32)
  let nose = sdCapsule(p, vec3(0.0, 0.228, 0.058), vec3(0.0, 0.198, 0.068), 0.012'f32)
  var head = smin(skull, jaw, 0.016'f32)
  head = smin(head, cheek, 0.014'f32)
  head = smin(head, brow, 0.010'f32)
  head = smin(head, nose, 0.009'f32)

  # Carve deep expressive eye sockets & wide grimacing mouth cavity!
  let eyeHollow = sdEllipsoid(ps, vec3(0.025, 0.214, 0.062), vec3(0.016, 0.011, 0.022))
  let mouthHollow = sdRoundBox(p, vec3(0.0, 0.176, 0.062), vec3(0.024, 0.007, 0.018), 0.006'f32)
  head = smax(head, -eyeHollow, 0.006'f32)
  head = smax(head, -mouthHollow, 0.005'f32)

  # Prominent rimmed grimacing lips framing the carved mouth
  let upperLip = sdCapsule(ps, vec3(0.0, 0.186, 0.060), vec3(0.028, 0.184, 0.052), 0.0065'f32)
  let lowerLip = sdCapsule(ps, vec3(0.0, 0.165, 0.059), vec3(0.026, 0.167, 0.052), 0.0065'f32)
  head = smin(head, upperLip, 0.005'f32)
  head = smin(head, lowerLip, 0.005'f32)

  # Flared ceremonial earspools organically cast into the head sides
  let earSpool = sdTorusZ(ps, vec3(0.072, 0.202, 0.006), 0.017'f32, 0.0065'f32)
  head = smin(head, earSpool, 0.006'f32)

  # 3. Sculpted curved Inca/Chachapoyan ceremonial crown crest
  let crownRim = sdEllipsoid(p, vec3(0.0, 0.272, 0.003), vec3(0.080, 0.018, 0.064))
  let crownTier = sdEllipsoid(p, vec3(0.0, 0.296, 0.003), vec3(0.062, 0.024, 0.050))
  let crownCrest = sdEllipsoid(p, vec3(0.0, 0.318, 0.003), vec3(0.034, 0.018, 0.028))
  var crown = smin(crownRim, crownTier, 0.008'f32)
  crown = smin(crown, crownCrest, 0.008'f32)
  head = smin(head, crown, 0.009'f32)

  d = smin(d, head, 0.012'f32)

  # Flatten exact underside cleanly at y = 0.0 so the idol seats solidly on the obsidian plinth!
  d = smax(d, -p[1], 0.004'f32)
  # Subtle organic hand-cast waviness
  d + fbm3(p * 34.0'f32, 2, seed = 1981'u32) * 0.0008'f32

proc buildCastGoldIdolMesh*(): Mesh =
  ## Extract the seamless cast-gold idol mesh via `sculpt/implicit` surface nets (64^3).
  let vol: Volume = proc(inputs: seq[Vec4]): seq[Jet] =
    result = newSeq[Jet](inputs.len)
    const eps = 0.0012'f32
    for i, inp in inputs:
      let p = vec3(inp[0], inp[1], inp[2])
      let v = chachapoyanIdolField(p)
      let gx = (chachapoyanIdolField(p + vec3(eps, 0, 0)) - chachapoyanIdolField(p - vec3(eps, 0, 0))) / (2'f32 * eps)
      let gy = (chachapoyanIdolField(p + vec3(0, eps, 0)) - chachapoyanIdolField(p - vec3(0, eps, 0))) / (2'f32 * eps)
      let gz = (chachapoyanIdolField(p + vec3(0, 0, eps)) - chachapoyanIdolField(p - vec3(0, 0, eps))) / (2'f32 * eps)
      result[i] = Jet(value: v, d: [gx, gy, gz, 0'f32])
  contour(vol, localPoint(-0.115, -0.020, -0.095), localPoint(0.115, 0.365, 0.105),
          cells = 62, at = seconds(0))

proc buildTempleAltar*(art: var Sculpture, parent: Mount, keepOuts: var seq[KeepOut],
                       x, z: float32, stoneMat, trimMat, obsidianMat, goldMat: Finish,
                       seed: uint32) =
  ## Three-tier weathered sanctuary dais + carved Pre-Columbian stepped-fret pedestal +
  ## mitered altar mouldings + studded obsidian trigger plinth + filigree-crowned SDF Golden Idol.
  keepOuts.add KeepOut(name: "idolAltar", center: vec3(x, 0, z), radius: 0.72'f32)
  let m = parent.child("sanctuaryAltar", moveBy(x, 0, z))

  # Stepped weathered sanctuary dais (fractured/chipped stone blocks + carved front fret frieze!)
  let dais1 = weatheredBlock(vec3(3.84, 0.21, 2.74), chipAmp = 0.022'f32, roughAmp = 0.009'f32, sub = 6, seed = seed + 1'u32)
  let dais2 = weatheredBlock(vec3(3.02, 0.21, 2.12), chipAmp = 0.020'f32, roughAmp = 0.008'f32, sub = 6, seed = seed + 2'u32)
  let dais3 = weatheredBlock(vec3(2.22, 0.21, 1.56), chipAmp = 0.018'f32, roughAmp = 0.008'f32, sub = 6, seed = seed + 3'u32)
  art.put(m, "dais1", dais1, stoneMat, moveBy(0, 0.10, 0))
  art.put(m, "dais2", dais2, trimMat, moveBy(0, 0.30, -0.08))
  art.put(m, "dais3", dais3, stoneMat, moveBy(0, 0.50, -0.14))
  art.addSteppedFretFrieze(m.child("daisFret", moveBy(0'f32, 0.50'f32, 0.635'f32)),
                           width = 2.02'f32, height = 0.165'f32, reliefDepth = 0.032'f32,
                           cells = 6, finish = trimMat, seed = seed + 19'u32)

  # Chipped carved altar pedestal rising from y=0.60 to y=1.35 + mitered stepped mouldings!
  let pedBase = weatheredBlock(vec3(0.76, 0.17, 0.76), chipAmp = 0.016'f32, roughAmp = 0.007'f32, sub = 5, seed = seed + 4'u32)
  let pedShaft = taper(weatheredBlock(vec3(0.56, 0.48, 0.56), chipAmp = 0.014'f32, roughAmp = 0.007'f32, sub = 5, seed = seed + 5'u32),
                       metres(-0.24'f32), metres(0.24'f32), 1.07'f32, 0.88'f32)
  let pedCap = weatheredBlock(vec3(0.67, 0.13, 0.67), chipAmp = 0.014'f32, roughAmp = 0.006'f32, sub = 5, seed = seed + 6'u32)
  let pedCollar = weatheredBlock(vec3(0.51, 0.055, 0.51), chipAmp = 0.009'f32, roughAmp = 0.004'f32, sub = 5, seed = seed + 7'u32)
  art.put(m, "pedBase", pedBase, stoneMat, moveBy(0, 0.68, -0.10))
  art.put(m, "pedShaft", pedShaft, trimMat, moveBy(0, 0.98, -0.10))
  art.put(m, "pedCap", pedCap, stoneMat, moveBy(0, 1.26, -0.10))
  art.put(m, "pedCollar", pedCollar, trimMat, moveBy(0, 1.338, -0.10))

  # Mitered carved stone mouldings wrapping the pedestal base and cornice crown
  let pedSite = m.child("pedCraft", moveBy(0'f32, 0'f32, -0.10'f32))
  art.addSteppedAltarMoulding(pedSite.child("baseMould", moveBy(0, 0, 0)), 0.78'f32, 0.78'f32, 0.72'f32, trimMat, scale = 0.72'f32, seed = seed + 25'u32)
  art.addSteppedAltarMoulding(pedSite.child("capMould", moveBy(0, 0, 0)), 0.66'f32, 0.66'f32, 1.20'f32, stoneMat, scale = 0.85'f32, seed = seed + 26'u32)

  # 3D carved Pre-Columbian stepped-fret relief panels on the front & sides of the pedestal shaft
  art.addSteppedFretFrieze(pedSite.child("pedFretFront", moveBy(0'f32, 0.98'f32, 0.275'f32)),
                           width = 0.50'f32, height = 0.25'f32, reliefDepth = 0.036'f32,
                           cells = 2, finish = stoneMat, seed = seed + 27'u32)
  for sIdx, sgn in [-1.0'f32, 1.0'f32]:
    art.addSteppedFretFrieze(pedSite.child("pedFretSide_" & $sIdx,
                                           moveBy(sgn * 0.275'f32, 0.98'f32, 0'f32) * yaw(radians(sgn * float32(PI) * 0.5'f32))),
                             width = 0.48'f32, height = 0.24'f32, reliefDepth = 0.030'f32,
                             cells = 2, finish = stoneMat, seed = seed + uint32(28 + sIdx))

  # Carved corner scroll bosses tucked right beneath the pedestal cornice lip
  let cornerScroll = chiselSculptMesh(ionicVoluteMesh(0.048'f32, 0.026'f32, 1.65'f32, 24),
                                      chipAmp = 0.0022'f32, freq = 24.0'f32, seed = seed + 33'u32)
  for cIdx, sgn in [-1.0'f32, 1.0'f32]:
    art.put(pedSite, "capScroll_" & $cIdx, cornerScroll, trimMat,
            moveBy(sgn * 0.28'f32, 1.165'f32, 0.295'f32) * stretch(sgn, 1'f32, 1'f32))

  # Recessed pressure-sensitive obsidian trigger plate & studded hammered golden collar ring
  let pressurePlate = revolve(@[
    (0.000'f32, 0.000'f32),
    (0.165'f32, 0.000'f32),
    (0.172'f32, 0.016'f32),
    (0.156'f32, 0.030'f32),
    (0.000'f32, 0.030'f32),
  ], sides = 36)
  let goldRing = torus(0.178'f32, 0.0095'f32, sides = 40, slices = 12)
  art.put(m, "pressurePlate", pressurePlate, obsidianMat, moveBy(0, 1.358, -0.10))
  art.put(m, "pressureRing", goldRing, goldMat, moveBy(0, 1.366, -0.10))
  let ringStud = ball(0.0082'f32, 10, 8)
  for k in 0..<12:
    let a = float32(k) * float32(2.0 * PI) / 12.0'f32
    art.put(m, "ringStud_" & $k, ringStud, goldMat,
            moveBy(cos(a) * 0.178'f32, 1.374'f32, -0.10'f32 + sin(a) * 0.178'f32))

  # Seamless organic cast-gold Fertility Idol + lost-wax ceremonial filigree crown, ear-spools & jade pectoral!
  let idolSite = m.child("fertilityIdolGroup", moveBy(0, 1.386, -0.10))
  let idolMesh = buildCastGoldIdolMesh()
  let jadeMat = chachapoyanJade()
  let filigreeGold = chachapoyanHammeredGold()
  art.put(idolSite, "fertilityIdol", idolMesh, goldMat)
  art.addIdolFiligreeCrown(idolSite.child("filigree", moveBy(0, 0, 0)), filigreeGold, jadeMat)

proc buildShrineBackwallRelief*(art: var Sculpture, parent: Mount, zPos: float32,
                                stoneMat, trimMat: Finish, seed: uint32) =
  ## Monumental weathered stone sanctuary frame, 3D carved stepped-fret lintel frieze,
  ## and multi-tiered Mesoamerican carved solar calendar medallion behind the idol.
  let m = parent.child("shrineRelief", moveBy(0, 0, zPos))
  for idx, side in [-1.0'f32, 1.0'f32]:
    let pilaster = weatheredBlock(vec3(0.68, 5.4, 0.58), chipAmp = 0.022'f32, roughAmp = 0.010'f32, sub = 5, seed = seed + uint32(idx * 17 + 10))
    let cheek = weatheredBlock(vec3(0.45, 3.8, 0.42), chipAmp = 0.018'f32, roughAmp = 0.008'f32, sub = 5, seed = seed + uint32(idx * 17 + 11))
    art.put(m, (if side < 0: "pilasterL" else: "pilasterR"), pilaster, stoneMat, moveBy(side * 1.95, 2.7, 0.25))
    art.put(m, (if side < 0: "cheekL" else: "cheekR"), cheek, trimMat, moveBy(side * 1.42, 1.9, 0.18))

  let lintel1 = weatheredBlock(vec3(4.52, 0.49, 0.65), chipAmp = 0.022'f32, roughAmp = 0.010'f32, sub = 5, seed = seed + 30'u32)
  let lintel2 = weatheredBlock(vec3(3.62, 0.41, 0.57), chipAmp = 0.020'f32, roughAmp = 0.009'f32, sub = 5, seed = seed + 31'u32)
  art.put(m, "nicheLintelLow", lintel2, trimMat, moveBy(0, 4.02, 0.24))
  art.put(m, "nicheLintelTop", lintel1, stoneMat, moveBy(0, 4.46, 0.28))

  # True 3D carved Pre-Columbian stepped-fret frieze running across the sanctuary lintel!
  art.addSteppedFretFrieze(m.child("lintelFret", moveBy(0'f32, 4.02'f32, 0.52'f32)),
                           width = 3.45'f32, height = 0.34'f32, reliefDepth = 0.065'f32,
                           cells = 6, finish = stoneMat, seed = seed + 39'u32)

  # High-relief Mesoamerican carved stone solar calendar disc behind the golden idol!
  art.addCarvedSunMedallion(m.child("solarMedallion", moveBy(0'f32, 2.38'f32, 0.06'f32)),
                            outerRadius = 1.08'f32, reliefDepth = 0.16'f32,
                            stoneMat = stoneMat, trimMat = trimMat, seed = seed + 41'u32)

proc buildWallBrazier*(art: var Sculpture, parent: Mount, name: string,
                       x, y, z: float32, stoneMat, emberMat: Finish,
                       ironMat, goldMat, woodMat: Finish,
                       yawAngle = 0.0'f32, seed: uint32 = 41'u32) =
  let m = parent.child(name, moveBy(x, y, z) * yaw(radians(yawAngle)))
  art.addForgedIronBrazier(m, ironMat, goldMat, emberMat, woodMat, scale = 1.05'f32, seed = seed)

# ---------------------------------------------------------------------------
# Volumetric Air Modulation & Floor Height Query
# ---------------------------------------------------------------------------

func templeAirModulation*(p: Point[World], t: Tick): float32 {.nimcall, gcsafe, raises: [].} =
  let sec = float32(int64(t)) / 48000'f32
  let v = p.rawVec3
  let drift = vec3(sec * 0.08'f32, -sec * 0.035'f32, sec * 0.05'f32)
  let wisp = fbm3((v + drift) * 0.55'f32, 3, seed = 3119'u32) * 0.5'f32 + 0.5'f32
  let fine = valueNoise3((v - drift * 1.6'f32) * 1.45'f32, seed = 3191'u32) * 0.5'f32 + 0.5'f32
  let dx = v[0] - lerp(0.0'f32, 0.52'f32, clamp(v[1] / 6.0'f32, 0'f32, 1'f32))
  let dz = v[2] - lerp(-3.30'f32, -2.55'f32, clamp(v[1] / 6.0'f32, 0'f32, 1'f32))
  let rBeam = sqrt(dx * dx + dz * dz)
  let shaftBoost = 0.25'f32 + 1.95'f32 * exp(-rBeam * rBeam * 0.85'f32)
  let floorMist = 0.26'f32 * exp(-max(0'f32, v[1]) * 1.15'f32)
  max(0.04'f32, (0.42'f32 + 0.65'f32 * wisp + 0.22'f32 * fine) * shaftBoost + floorMist)

func templeSky*(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  let y = clamp(ray.rawVec3[1], 0'f32, 1'f32)
  lerp(vec3(0.28, 0.38, 0.32), vec3(0.50, 0.72, 0.90), pow(y, 0.65'f32)) * 2.1'f32

func templeFloorHeight*(x, z: float32): float32 {.inline, raises: [].} =
  if abs(x) <= 1.1'f32 and z >= -4.12'f32 and z <= -2.56'f32: return 0.60'f32
  if abs(x) <= 1.5'f32 and z >= -4.35'f32 and z <= -2.25'f32: return 0.40'f32
  if abs(x) <= 1.9'f32 and z >= -4.55'f32 and z <= -1.85'f32: return 0.20'f32
  0.0'f32

# ---------------------------------------------------------------------------
# Compiled Live Environment Declaration (Programmatic Realism)
# ---------------------------------------------------------------------------

environment pub chachapoyanTemple:
  params:
    dust: float32 = 1.0
    sunPower: float32 = 1.0
    sunShiftX: float32 = 0.68      ## Causal parameter: moves sun & oculus beam laterally!
    torchStrength: float32 = 1.0
    waterLevel: float32 = -0.013   ## Causal parameter: NaN = dry floor, -0.013 = natural rainwater pools!
    spectral: bool = true          ## 4-lane hero-wavelength spectral path transport!
    vineCount: int = 24
    moteCount: int = 340
    seed: uint32 = 1981

  climate:
    sunDir = unit(vec3(params.sunShiftX, 6.53'f32, 0.88'f32))
    sunColor = vec3(24.0, 16.5, 8.6) * params.sunPower
    sunDiameter = 1.2
    skyHorizon = vec3(0.035, 0.055, 0.055)
    skyZenith = vec3(0.012, 0.026, 0.036)
    wind = vec3(0.16, 0.0, 0.08)
    humidity = 0.82
    dust = params.dust
    waterLevel = params.waterLevel
    exposure = 1.24
    film = fmAgXPunchy
    bounces = 2
    bloom = 0.038
    halation = 0.028
    grain = 0.006
    vignette = 0.34
    contactRange = 0.65
    spectral = params.spectral
    sunKelvin = 5200.0
    entropyRadius = 0.14

  ground(x, z):
    templeFloorHeight(x, z)

  sky: templeSky

  marks:
    threshold:
      at = worldPoint(0.0, 0.0, 5.2)
      facing = worldDirection(0, 0, -1)
      grounded = true
    trapTiles:
      at = worldPoint(0.0, 0.0, 1.55)
      facing = worldDirection(0, 0, -1)
      grounded = true
    sanctuaryStep:
      at = worldPoint(0.0, 0.20, -1.95)
      facing = worldDirection(0, 0, -1)
      grounded = true
    pedestal:
      at = worldPoint(0.0, 1.28, -3.30)
      facing = worldDirection(0, 0, 1)
    idol:
      at = worldPoint(0.0, 1.57, -3.30)
      facing = worldDirection(0, 0, 1)
    oculus:
      at = worldPoint(0.42, 5.85, -2.85)
      facing = worldDirection(0, -1, 0)
    foreColumn:
      at = worldPoint(-1.95, 1.45, 0.35)
      facing = worldDirection(1, 0, 0)
    beamForeground:
      at = worldPoint(0.46, 1.56, -2.50)
      facing = worldDirection(0, 0, -1)

  lights:
    spot "oculusSun":
      at = worldPoint(params.sunShiftX, 7.85, -2.42)
      aim = worldPoint(0.0, 1.32, -3.30)
      power = vec3(450.0, 298.0, 146.0) * params.sunPower
      angle = 14.5
      softness = 0.28
      radius = 0.24
    point "sunBounce":
      at = worldPoint(0.04, 1.65, -2.75)
      power = vec3(5.0, 3.5, 1.7) * params.sunPower
      radius = 0.42
    spot "jungleEntranceFill":
      at = worldPoint(-0.45, 2.85, 7.4)
      aim = worldPoint(0.0, 1.05, 0.2)
      power = vec3(32.0, 58.0, 56.0)
      angle = 38.0
      softness = 0.65
      radius = 0.85
    point "brazierLeft":
      at = worldPoint(-3.35, 1.92, -1.85)
      power = vec3(15.5, 5.8, 1.4) * params.torchStrength
      radius = 0.14
      flicker = (0.14, 5.8)
      phase = 0.4
    point "brazierRight":
      at = worldPoint(3.35, 1.92, -1.85)
      power = vec3(15.5, 5.8, 1.4) * params.torchStrength
      radius = 0.14
      flicker = (0.14, 6.3)
      phase = 2.1

  atmosphere:
    bounds = (worldPoint(-4.4, -0.1, -5.8), worldPoint(4.4, 6.8, 6.4))
    extinction = 0.022 * params.dust
    ambient = vec3(0.0007, 0.0011, 0.0013)
    resolution = [96, 76, 112]
    step = 0.09
    albedo = 0.88
    modulation = templeAirModulation

  sound:
    roomReverb = 0.88
    airGain = 0.32
    windGain = 0.14
    dripRateHz = 0.42
    rumbleGain = 0.18
    seed = params.seed

  setups:
    establishing:
      eye = worldPoint(0.14, 1.44, 4.75)
      aim = idol
      aimOffset = vec3(0.0, -0.16, 0.0)
      focus = idol
      mm = 25.0
      stop = 4.0
      duration = 4.0
      move(0.0..4.0, advance = 1.05, rise = -0.05, slide = -0.08)

    idolHero:
      eye = worldPoint(0.66, 1.54, -1.96)
      aim = idol
      aimOffset = vec3(0.0, -0.02, 0.0)
      focus = rack(beamForeground, idol, 0.25..1.55)
      mm = 58.0
      stop = 2.6
      duration = 3.5
      exposureScale = 0.96
      support = Support.shoulder
      move(0.0..3.5, arc = -11.0, advance = 0.16, rise = 0.04)

    oculusShaft:
      eye = worldPoint(-2.05, 3.72, 1.18)
      aim = pedestal
      aimOffset = vec3(0.10, 0.36, 0.0)
      focus = idol
      mm = 32.0
      stop = 4.5
      duration = 3.5
      exposureScale = 1.06
      move(0.0..3.5, slide = 0.46, rise = -0.26, pan = -2.5)

    trapFloorLow:
      eye = worldPoint(-0.88, 0.44, 2.75)
      aim = idol
      aimOffset = vec3(0.0, 0.06, 0.0)
      focus = rack(trapTiles, idol, 0.3..1.9)
      mm = 28.0
      stop = 3.2
      duration = 3.5
      exposureScale = 1.08
      move(0.0..3.5, slide = 0.34, advance = 0.42, rise = 0.08)

  static:
    let stoneMat = templeLimestone()
    let trimMat = templeCarvedTrim()
    let trapMat = templeTrapTile()
    let puddleMat = templeRainPuddle()
    let obsMat = obsidianPlinth()
    let goldMat = chachapoyanGold()
    let barkMat = rootBark()
    let emberMat = crackedBrazierEmbers()

    # 1. Fractured/chipped flagstone pavement + standing rainwater puddles in subsided hollows!
    addWeatheredFlagstoneFloor(
      art, rootMount, "flagstone",
      cols = 10, rows = 15,
      tileW = 0.84'f32, tileD = 0.84'f32, thickness = 0.15'f32,
      originX = -4.2'f32, originZ = -5.6'f32, baseY = 0.0'f32,
      finish = stoneMat, trapFinish = trapMat, puddleFinish = puddleMat,
      waterLevel = climate.waterLevel,
      trapMask = proc(ix, iz: int): bool =
        (ix in 3..6) and (iz in 6..11) and (((ix + iz) and 1) == 0),
      gap = 0.024'f32, wear = 0.90'f32, seed = params.seed
    )

    # 2. Irregular ancient cyclopean / Inca megalithic chamber walls with recessed dark mortar!
    addCyclopeanWall(art, rootMount, "wallWest", 12.6'f32, 6.2'f32, 0.62'f32,
                     finish = stoneMat,
                     pose = moveBy(-4.15, 0, 0.4) * yaw(radians(float32(PI) * 0.5)),
                     reliefDepth = 0.062'f32, wear = 0.92'f32, seed = params.seed + 11'u32)
    addCyclopeanWall(art, rootMount, "wallEast", 12.6'f32, 6.2'f32, 0.62'f32,
                     finish = stoneMat,
                     pose = moveBy(4.15, 0, 0.4) * yaw(radians(-float32(PI) * 0.5)),
                     reliefDepth = 0.062'f32, wear = 0.92'f32, seed = params.seed + 23'u32)
    addCyclopeanWall(art, rootMount, "wallNorth", 8.8'f32, 6.2'f32, 0.68'f32,
                     finish = stoneMat,
                     pose = moveBy(0, 0, -5.55),
                     reliefDepth = 0.056'f32, wear = 0.92'f32, seed = params.seed + 37'u32)

    let entryPillar = weatheredBlock(vec3(2.45, 5.8, 0.78), chipAmp = 0.026'f32, roughAmp = 0.012'f32, sub = 4, seed = params.seed + 70'u32)
    let entryLintel = weatheredBlock(vec3(8.8, 1.9, 0.86), chipAmp = 0.026'f32, roughAmp = 0.012'f32, sub = 4, seed = params.seed + 71'u32)
    art.put(rootMount, "entryWallL", entryPillar, stoneMat, moveBy(-3.05, 2.9, 6.45))
    art.put(rootMount, "entryWallR", entryPillar, stoneMat, moveBy(3.05, 2.9, 6.45))
    art.put(rootMount, "entryLintel", entryLintel, trimMat, moveBy(0, 5.15, 6.45))

    buildShrineBackwallRelief(art, rootMount, -5.18'f32, stoneMat, trimMat, params.seed + 100'u32)

    # 3. Six monumental carved Chachapoyan colonnade pillars + 3D stepped-fret capital collars!
    let colZ = [3.15'f32, 0.35'f32, -2.35'f32]
    for idx, zc in colZ:
      addCarvedColumn(art, rootMount, keepOuts, "colL_" & $idx, -2.55'f32, 0.0'f32, zc,
                      5.75'f32, 0.36'f32, stoneMat, trimMat, seed = params.seed + uint32(idx * 41 + 101))
      addCarvedColumn(art, rootMount, keepOuts, "colR_" & $idx, 2.55'f32, 0.0'f32, zc,
                      5.75'f32, 0.36'f32, stoneMat, trimMat, seed = params.seed + uint32(idx * 41 + 203))
      # Dress each pillar plinth & capital with mitered Pre-Columbian mouldings + nave-facing fret reliefs!
      for sIdx, cx in [-2.55'f32, 2.55'f32]:
        let sgn = if cx < 0'f32: 1.0'f32 else: -1.0'f32
        let pMount = rootMount.child("colCraft_" & $idx & "_" & $sIdx, moveBy(cx, 0'f32, zc))
        art.addSteppedAltarMoulding(pMount.child("plinthMould", moveBy(0, 0, 0)), 0.92'f32, 0.92'f32, 0.44'f32,
                                    trimMat, scale = 0.72'f32, seed = params.seed + uint32(idx * 17 + sIdx))
        art.addSteppedAltarMoulding(pMount.child("capMould", moveBy(0, 0, 0)), 0.88'f32, 0.88'f32, 4.92'f32,
                                    trimMat, scale = 0.80'f32, seed = params.seed + uint32(idx * 19 + sIdx))
        art.addSteppedFretFrieze(pMount.child("plinthFret",
                                              moveBy(sgn * 0.46'f32, 0.24'f32, 0'f32) * yaw(radians(sgn * float32(PI) * 0.5'f32))),
                                 width = 0.72'f32, height = 0.24'f32, reliefDepth = 0.032'f32,
                                 cells = 2, finish = stoneMat, seed = params.seed + uint32(idx * 23 + sIdx))

    # 3b. Carved Mesoamerican Dart-Trap Stone Guardian Masks lining the side chamber walls!
    let maskBase = chiseledStoneBlock(vec3(0.56'f32, 0.72'f32, 0.14'f32), bevel = 0.018'f32, chipAmp = 0.008'f32, subdivSteps = 3, seed = params.seed + 611'u32)
    let maskBrow = chiseledStoneBlock(vec3(0.46'f32, 0.12'f32, 0.10'f32), bevel = 0.012'f32, chipAmp = 0.005'f32, subdivSteps = 2, seed = params.seed + 612'u32)
    let maskScroll = chiselSculptMesh(ionicVoluteMesh(0.085'f32, 0.042'f32, 1.7'f32, 24), chipAmp = 0.003'f32, freq = 20.0'f32, seed = params.seed + 613'u32)
    let dartHole = cylinderMesh(0.045'f32, 0.12'f32, sides = 18)
    for mIdx, zm in [1.75'f32, -0.65'f32]:
      for sIdx, sx in [-3.78'f32, 3.78'f32]:
        let facingYaw = if sx < 0'f32: float32(PI) * 0.5'f32 else: -float32(PI) * 0.5'f32
        let mm = rootMount.child("dartMask_" & $mIdx & "_" & $sIdx, moveBy(sx, 1.85'f32, zm) * yaw(radians(facingYaw)))
        art.put(mm, "plaque", maskBase, trimMat)
        art.put(mm, "brow", maskBrow, stoneMat, moveBy(0'f32, 0.18'f32, 0.08'f32))
        art.put(mm, "cheekL", maskScroll, stoneMat, moveBy(-0.18'f32, -0.04'f32, 0.08'f32) * stretch(-1'f32, 1'f32, 1'f32))
        art.put(mm, "cheekR", maskScroll, stoneMat, moveBy( 0.18'f32, -0.04'f32, 0.08'f32))
        art.put(mm, "dartBore", dartHole, obsMat, moveBy(0'f32, -0.14'f32, 0.04'f32) * pitch(radians(float32(PI) * 0.5'f32)))

    # 3c. Ancient terracotta offering amphorae & 3D veined broad-leaf jungle plants flanking the dais!
    let offerClay = enamel(vec3(0.28, 0.15, 0.09), roughness = 0.72'f32, coat = 0.10'f32)
    let offerLeaf = jungleFern()
    art.addCeramicAmphora(rootMount.child("offerJarL", moveBy(-1.62'f32, 0.20'f32, -2.02'f32) * yaw(radians(0.42'f32))),
                          clayMat = offerClay, height = 0.42'f32, seed = params.seed + 631'u32)
    art.addCeramicAmphora(rootMount.child("offerJarR", moveBy( 1.68'f32, 0.20'f32, -2.14'f32) * yaw(radians(-0.65'f32))),
                          clayMat = offerClay, height = 0.34'f32, seed = params.seed + 632'u32)
    for tIdx, tp in [(-1.95'f32, 0.0'f32, -1.70'f32, 0.82'f32), (1.98'f32, 0.0'f32, -1.78'f32, 0.78'f32),
                     (-2.22'f32, 0.0'f32,  2.65'f32, 0.90'f32), (2.25'f32, 0.0'f32,  2.75'f32, 0.85'f32)]:
      art.addTropicalPlantCluster(rootMount.child("templeTaro_" & $tIdx, moveBy(tp[0], tp[1], tp[2])),
                                  leafMat = offerLeaf, stemMat = barkMat, leaves = 6, scale = tp[3],
                                  seed = params.seed + uint32(640 + tIdx * 17))

    let architrave = weatheredBlock(vec3(0.68, 0.56, 12.2), chipAmp = 0.022'f32, roughAmp = 0.010'f32, sub = 4, seed = params.seed + 81'u32)
    art.put(rootMount, "architraveL", architrave, trimMat, moveBy(-2.55, 5.52, 0.4))
    art.put(rootMount, "architraveR", architrave, trimMat, moveBy(2.55, 5.52, 0.4))
    for idx, zb in [3.15'f32, 0.35'f32, -0.95'f32, -4.45'f32]:
      let beam = weatheredBlock(vec3(8.4, 0.48, 0.52), chipAmp = 0.022'f32, roughAmp = 0.010'f32, sub = 4, seed = params.seed + uint32(82 + idx))
      art.put(rootMount, "roofBeam_" & $idx, beam, stoneMat, moveBy(0, 5.58, zb))

    # 4. Physical stone ceiling with carved skylight oculus
    addOculusCeiling(
      art, rootMount, "templeRoof",
      widthM = 9.0'f32, depthM = 12.8'f32, ceilingY = 5.82'f32, slabThick = 0.48'f32,
      centerX = 0.0'f32, centerZ = 0.4'f32,
      oculusX = 0.42'f32, oculusZ = -2.85'f32, oculusW = 1.55'f32, oculusD = 1.55'f32,
      stoneFinish = stoneMat, rimFinish = trimMat
    )

    # 5. Stepped chipped dais, obsidian plinth & continuous cast-gold SDF Fertility Idol
    buildTempleAltar(art, rootMount, keepOuts, 0.0'f32, -3.20'f32, stoneMat, trimMat, obsMat, goldMat, params.seed + 200'u32)

    # 6. Flanking hand-forged wrought-iron temple wall braziers (hammered rusted iron + cracked glowing embers!)
    let ironMat = weatheredForgedIron()
    let brazierBrass = rodinVerdigrisBronze()
    buildWallBrazier(art, rootMount, "brazierL", -3.48'f32, 1.82'f32, -1.85'f32, trimMat, emberMat,
                     ironMat, brazierBrass, barkMat, yawAngle = float32(PI) * 0.5'f32, seed = params.seed + 241'u32)
    buildWallBrazier(art, rootMount, "brazierR",  3.48'f32, 1.82'f32, -1.85'f32, trimMat, emberMat,
                     ironMat, brazierBrass, barkMat, yawAngle = -float32(PI) * 0.5'f32, seed = params.seed + 242'u32)

    # 7. Recursive branching strangler-fig roots hugging stone pilasters & masonry corners!
    addBranchingRoot(art, rootMount, "oculusRootL", @[
      vec3(-0.32'f32, 6.18'f32, -3.65'f32),
      vec3(-1.05'f32, 5.25'f32, -4.55'f32),
      vec3(-1.92'f32, 4.35'f32, -4.96'f32),
      vec3(-2.18'f32, 2.95'f32, -5.06'f32),
      vec3(-2.32'f32, 1.35'f32, -5.10'f32),
      vec3(-2.45'f32, 0.02'f32, -4.65'f32),
    ], rStart = 0.115'f32, rEnd = 0.028'f32, barkFinish = barkMat,
       forks = 3, depth = 2, spread = 0.62'f32, seed = params.seed + 301'u32)

    addBranchingRoot(art, rootMount, "oculusRootR", @[
      vec3(1.15'f32, 6.18'f32, -3.55'f32),
      vec3(1.62'f32, 5.10'f32, -4.58'f32),
      vec3(2.12'f32, 3.85'f32, -5.05'f32),
      vec3(2.35'f32, 2.25'f32, -5.12'f32),
      vec3(2.58'f32, 0.95'f32, -5.08'f32),
      vec3(2.85'f32, 0.02'f32, -4.55'f32),
    ], rStart = 0.11'f32, rEnd = 0.025'f32, barkFinish = barkMat,
       forks = 3, depth = 2, spread = 0.58'f32, seed = params.seed + 302'u32)

    addBranchingRoot(art, rootMount, "columnRootL", @[
      vec3(-2.75'f32, 5.45'f32, 0.35'f32),
      vec3(-2.88'f32, 4.05'f32, 0.52'f32),
      vec3(-2.82'f32, 2.55'f32, 0.62'f32),
      vec3(-2.65'f32, 1.15'f32, 0.58'f32),
      vec3(-2.48'f32, 0.04'f32, 0.78'f32),
    ], rStart = 0.075'f32, rEnd = 0.022'f32, barkFinish = barkMat,
       forks = 3, depth = 1, spread = 0.45'f32, seed = params.seed + 303'u32)

    # 8. Chipped fallen limestone debris & spalled masonry chunks along wall bases
    let rubbleSpots = [
      (-3.35'f32, 0.07'f32, 3.6'f32, 0.4'f32, 1.15'f32),
      (-3.10'f32, 0.06'f32, 2.2'f32, 1.1'f32, 0.82'f32),
      (3.30'f32, 0.08'f32, 1.8'f32, -0.7'f32, 1.28'f32),
      (3.15'f32, 0.06'f32, -0.6'f32, 0.3'f32, 0.90'f32),
      (-2.95'f32, 0.07'f32, -3.9'f32, -1.2'f32, 1.18'f32),
      (2.85'f32, 0.07'f32, -4.1'f32, 0.9'f32, 1.08'f32),
      (1.75'f32, 0.25'f32, -2.05'f32, 0.6'f32, 0.55'f32),
      (-1.62'f32, 0.25'f32, -2.18'f32, -0.5'f32, 0.48'f32),
    ]
    for i, r in rubbleSpots:
      let chunk = weatheredBlock(vec3(0.28, 0.16, 0.22), chipAmp = 0.032'f32, roughAmp = 0.015'f32, sub = 3, seed = params.seed + uint32(400 + i))
      art.put(rootMount, "rubble_" & $i, chunk, stoneMat,
              moveBy(r[0], r[1], r[2]) * yaw(radians(r[3])) * stretch(r[4], r[4] * 0.85'f32, r[4]))

  live(t):
    let sec = float32(int64(t)) / 48000'f32
    let vineMat = jungleVine()
    let fernMat = jungleFern()
    let webMat = cobwebSilk()
    let moteMat = dustMoteFinish()

    # 1. Hanging Peruvian jungle vines draping through the sunlit ceiling oculus & lintels
    var vineAnchors: seq[tuple[pos: Vec3, length, rRoot, rTip: float32]]
    let nVines = max(4, params.vineCount)
    for i in 0..<nVines:
      let h0 = float32((uint32(i) * 2654435761'u32 xor params.seed) and 0xFFFF'u32) / 65535'f32
      let h1 = float32(((uint32(i) + 17'u32) * 2246822519'u32 xor params.seed) and 0xFFFF'u32) / 65535'f32
      if i < (nVines * 2) div 3:
        let ang = h0 * float32(2.0 * PI)
        let ox = 0.42'f32 + cos(ang) * (0.62'f32 + 0.16'f32 * h1)
        let oz = -2.85'f32 + sin(ang) * (0.62'f32 + 0.16'f32 * h1)
        vineAnchors.add (vec3(ox, 5.95'f32, oz), 1.45'f32 + 1.95'f32 * h1, 0.016'f32, 0.004'f32)
      else:
        let side = if (i and 1) == 0: -1.0'f32 else: 1.0'f32
        let vx = side * (1.25'f32 + 1.35'f32 * h0)
        let vz = 2.15'f32 + h1 * 2.1'f32
        vineAnchors.add (vec3(vx, 5.38'f32, vz), 1.05'f32 + 1.45'f32 * h0, 0.010'f32, 0.003'f32)
    let vinesMesh = buildHangingVines(vineAnchors, climate.wind, sec, seed = params.seed + 503'u32)
    art.put(rootMount, "jungleVines", vinesMesh, vineMat)

    # 2. Damp jungle fern rosettes sprouting around the sunlit dais corners & wet floor edges!
    if climate.humidity > 0.35'f32:
      let fernScale = clamp(climate.humidity, 0.4'f32, 1.15'f32)
      let fernSpots = [
        (vec3(-1.82'f32, 0.02'f32, -1.78'f32), 1.05'f32 * fernScale),
        (vec3(1.86'f32, 0.02'f32, -1.82'f32), 0.95'f32 * fernScale),
        (vec3(-1.42'f32, 0.22'f32, -2.18'f32), 0.72'f32 * fernScale),
        (vec3(1.46'f32, 0.22'f32, -2.22'f32), 0.68'f32 * fernScale),
        (vec3(-2.12'f32, 0.02'f32, 0.78'f32), 0.90'f32 * fernScale),
        (vec3(2.15'f32, 0.02'f32, 0.85'f32), 0.88'f32 * fernScale),
        (vec3(-2.15'f32, 0.02'f32, 3.45'f32), 1.12'f32 * fernScale),
        (vec3(2.18'f32, 0.02'f32, 3.52'f32), 1.08'f32 * fernScale),
      ]
      let ferns = buildJungleFerns(fernSpots, climate.wind, sec, seed = params.seed + 719'u32)
      art.put(rootMount, "templeFerns", ferns, fernMat)

    # 3. Delicate ancient cobwebs spanning pillar capitals & foreground architraves
    let webs = [
      (vec3(-2.15'f32, 2.35'f32, 3.15'f32), vec3(-3.65'f32, 2.65'f32, 3.45'f32), 0.24'f32),
      (vec3(2.15'f32, 2.25'f32, 3.15'f32), vec3(3.65'f32, 2.55'f32, 3.35'f32), 0.22'f32),
      (vec3(-2.20'f32, 4.65'f32, 0.35'f32), vec3(-1.35'f32, 5.25'f32, 0.35'f32), 0.18'f32),
      (vec3(2.20'f32, 4.75'f32, 0.35'f32), vec3(1.25'f32, 5.25'f32, 0.35'f32), 0.20'f32),
      (vec3(-2.18'f32, 4.45'f32, -2.35'f32), vec3(-0.85'f32, 5.35'f32, -2.45'f32), 0.26'f32),
      (vec3(2.18'f32, 4.55'f32, -2.35'f32), vec3(1.05'f32, 5.35'f32, -2.55'f32), 0.25'f32),
      (vec3(-1.55'f32, 3.95'f32, -4.85'f32), vec3(-0.65'f32, 4.25'f32, -4.90'f32), 0.16'f32),
      (vec3(1.55'f32, 3.95'f32, -4.85'f32), vec3(0.65'f32, 4.25'f32, -4.90'f32), 0.16'f32),
    ]
    let cobwebMesh = buildCobwebStrands(webs, climate.wind, sec, seed = params.seed + 887'u32)
    art.put(rootMount, "cobwebs", cobwebMesh, webMat)

    # 4. Drifting 3D golden dust motes illuminated inside the oculus light shaft
    if params.moteCount > 0 and climate.dust > 0.05'f32:
      let motes = buildDustMotes(
        centerBottom = vec3(0.0'f32, 0.95'f32, -3.30'f32),
        centerTop = vec3(params.sunShiftX * 0.68'f32, 5.55'f32, -2.78'f32),
        radiusBottom = 1.22'f32,
        radiusTop = 0.78'f32,
        count = params.moteCount,
        timeSec = sec,
        wind = climate.wind,
        minRad = 0.0022'f32,
        maxRad = 0.0062'f32,
        seed = params.seed + 1301'u32,
      )
      if motes.triangles.len > 0:
        art.put(rootMount, "shaftDustMotes", motes, moteMat)
