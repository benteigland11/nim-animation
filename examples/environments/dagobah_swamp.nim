## Dagobah Swamp ("The Empire Strikes Back") — Mesoscale Compiled Live Nim Environment
##
## Built on `sculpt/environment` to prove the exact same compiled Nim architecture scales
## cleanly from a 10m stone chamber up to a 55m × 65m mesoscale misty mangrove ecosystem:
## - Continuous procedural bog terrain & mud hummocks + black-tea mirror swamp water (`IOR = 1.333`)
## - 14 monumental gnarled mangrove trees (`addSwampMangrove`) with arching prop roots, twisted trunks & KeepOuts
## - Continuous organic clay-and-root Mud-Hut sanctuary (`sculpt/implicit` SDF surface nets) with warm hearth glow
## - Dense layered volumetric ground mist (`atmosphere:`) pierced by diagonal filtered canopy sunbeams
## - Live 48 kHz swaying Spanish moss curtains, bog ferns, cypress knees & glowing swamp fireflies/spores
## - Hero-wavelength spectral transport + baked geometric entropy + 4 validated cinema setups (incl. Double Gauss 50mm)
import std/math
import ../../src/sculpt/environment
import ../../src/sculpt/implicit
import ../../src/sculpt/asset_craft
import ../../src/sculpt/craft_materials
export environment

craftMaterial pub dagobahSwampPottery:
  ## Hand-thrown wood-fired swamp stoneware with crazed olive-ochre kiln glaze & damp crevice moss
  substrate terracotta(clay = vec3(0.32, 0.18, 0.115), roughness = 0.78)
  tooling kilnCraze(scale = 52.0, strength = 0.72)
  patina glazeBreak(glaze = vec3(0.11, 0.16, 0.095), highlight = vec3(0.24, 0.28, 0.16), breakEdge = 0.76)
  patina lichenMoss(color = vec3(0.08, 0.19, 0.065), strength = 0.72)
  seed = 1980'u32

# ---------------------------------------------------------------------------
# Compiled Entropy-Coupled Swamp Materials (Zero External Textures)
# ---------------------------------------------------------------------------

material pub swampPeatMud:
  stationary
  base:
    albedo = vec3(0.065, 0.058, 0.042)
    roughness = 0.72
    metal = 0.0
    coat = 0.32
    coatRoughness = 0.14
  field:
    let w = world
    let lumps = fbm3(w * 1.4'f32, 4, seed = 4101'u32)
    let grit = ridged3(w * 6.8'f32, 3, seed = 4127'u32)
    let roots = smoothstep(0.62'f32, 0.90'f32, ridged3(vec3(w[0] * 2.8'f32, w[1] * 1.2'f32, w[2] * 2.8'f32), 3, seed = 4153'u32))
  relief:
    lumps * 0.018'f32 + grit * 0.007'f32 + roots * 0.008'f32
  surface:
    let up = saturate(normal[1])
    let wetLine = 1.0'f32 - smoothstep(-0.04'f32, 0.42'f32, w[1])
    let mossNoise = fbm3(w * 0.95'f32 + vec3(2.1'f32, 0, -1.4'f32), 4, seed = 4177'u32) * 0.5'f32 + 0.5'f32
    let mossMask = smoothstep(0.38'f32, 0.74'f32, mossNoise + up * 0.25'f32 - wetLine * 0.45'f32) *
                   smoothstep(0.06'f32, 0.28'f32, w[1]) * up
    let darkPeat = vec3(0.042, 0.036, 0.026)
    let clayMud = vec3(0.095, 0.078, 0.052)
    let bogMoss = lerp(vec3(0.032, 0.068, 0.024), vec3(0.075, 0.118, 0.038), saturate(lumps * 0.5'f32 + 0.5'f32))
    let soil = lerp(darkPeat, clayMud, saturate(lumps * 0.5'f32 + 0.5'f32))
    let col0 = lerp(soil, bogMoss, mossMask * 0.85'f32)
    albedo = col0 * lerp(1.0'f32, 0.42'f32, wetLine)
    roughness = clamp(lerp(0.84'f32, 0.16'f32, wetLine) + mossMask * 0.14'f32, 0.12'f32, 0.95'f32)
    coat = wetLine * 0.78'f32 * (1.0'f32 - mossMask * 0.8'f32)
    coatRoughness = lerp(0.18'f32, 0.035'f32, wetLine)

material pub dagobahBlackWater:
  stationary
  base:
    albedo = vec3(0.012, 0.020, 0.016)
    roughness = 0.026
    metal = 0.0
    refract = 0.42
    ior = 1.333
    coat = 0.96
    coatRoughness = 0.018
  field:
    let w = world
    # Slow organic bog breeze wavelets + subtle root-wake ripples
    let r1 = fbm3(vec3(w[0] * 1.45'f32, 0.1'f32, w[2] * 1.85'f32), 3, seed = 4201'u32) * 0.0014'f32
    let r2 = sin(w[0] * 5.2'f32 + w[2] * 3.7'f32) * 0.00035'f32
    let scumNoise = fbm3(vec3(w[0] * 0.48'f32, 0.0'f32, w[2] * 0.48'f32), 3, seed = 4231'u32) * 0.5'f32 + 0.5'f32
  relief:
    r1 + r2
  surface:
    # Subtle floating duckweed / peat film patches near mossy shorelines
    let scum = smoothstep(0.68'f32, 0.90'f32, scumNoise) * 0.42'f32
    let waterCol = vec3(0.010, 0.018, 0.014)
    let duckweed = vec3(0.055, 0.088, 0.032)
    albedo = lerp(waterCol, duckweed, scum)
    roughness = lerp(0.022'f32, 0.34'f32, scum)
    coat = lerp(0.96'f32, 0.35'f32, scum)

material pub mangroveBark:
  stationary
  base:
    albedo = vec3(0.082, 0.068, 0.048)
    roughness = 0.80
    metal = 0.0
    coat = 0.16
    coatRoughness = 0.22
  field:
    let w = world
    let furrow = ridged3(vec3(w[0] * 9.5'f32, w[1] * 2.4'f32, w[2] * 9.5'f32), 3, seed = 4301'u32)
    let grain = fbm3(w * 4.2'f32, 3, seed = 4327'u32)
  relief:
    furrow * 0.014'f32 + grain * 0.005'f32
  surface:
    let edge = saturate(varying[0])
    let crevice = saturate(varying[1])
    let contact = saturate(varying[2])
    let up = saturate(normal[1])
    let wetZone = 1.0'f32 - smoothstep(-0.05'f32, 0.65'f32, w[1])
    let mossNoise = fbm3(w * 1.35'f32, 3, seed = 4357'u32) * 0.5'f32 + 0.5'f32
    let moss = smoothstep(0.38'f32, 0.76'f32, mossNoise + up * 0.36'f32 + crevice * 0.25'f32) *
               (0.18'f32 + 0.82'f32 * up) * smoothstep(0.12'f32, 0.45'f32, w[1])
    let barkCol = lerp(vec3(0.052, 0.042, 0.030), vec3(0.125, 0.105, 0.075), saturate(furrow * 0.7'f32 + edge * 0.3'f32))
    let mossCol = lerp(vec3(0.032, 0.064, 0.026), vec3(0.072, 0.115, 0.042), saturate(grain * 0.5'f32 + 0.5'f32))
    let col0 = lerp(barkCol, mossCol, moss * 0.78'f32)
    albedo = col0 * lerp(1.0'f32, 0.44'f32, wetZone * 0.85'f32 + contact * 0.25'f32)
    roughness = clamp(lerp(0.85'f32, 0.20'f32, wetZone * 0.88'f32) + moss * 0.12'f32, 0.15'f32, 0.96'f32)
    coat = wetZone * 0.68'f32 * (1.0'f32 - moss * 0.8'f32)
    coatRoughness = lerp(0.22'f32, 0.04'f32, wetZone)

material pub swampCanopyFoliage:
  stationary
  base:
    albedo = vec3(0.045, 0.078, 0.034)
    roughness = 0.62
    metal = 0.0
    sss = 0.34
    sssRadius = vec3(0.012, 0.026, 0.008)
    coat = 0.18
    coatRoughness = 0.24
  field:
    let w = world
    let leaf = fbm3(w * 2.8'f32, 3, seed = 4409'u32)
  relief:
    leaf * 0.024'f32
  surface:
    let t = saturate(leaf * 0.5'f32 + 0.5'f32)
    albedo = lerp(vec3(0.026, 0.052, 0.024), vec3(0.072, 0.118, 0.044), t)
    roughness = lerp(0.72'f32, 0.44'f32, t)

material pub spanishMossMat:
  stationary
  base:
    albedo = vec3(0.105, 0.132, 0.086)
    roughness = 0.76
    metal = 0.0
    sheen = 0.55
    sss = 0.30
    sssRadius = vec3(0.010, 0.018, 0.008)
  field:
    let w = world
    let clump = fbm3(w * 4.5'f32, 2, seed = 4451'u32)
  surface:
    let t = saturate(clump * 0.5'f32 + 0.5'f32)
    albedo = lerp(vec3(0.068, 0.086, 0.058), vec3(0.155, 0.185, 0.125), t)

material pub mudHutClay:
  stationary
  base:
    albedo = vec3(0.165, 0.135, 0.095)
    roughness = 0.84
    metal = 0.0
    coat = 0.08
    coatRoughness = 0.28
  field:
    let w = world
    let daub = fbm3(w * 4.8'f32, 4, seed = 4507'u32)
    let crack = ridged3(w * 8.5'f32, 3, seed = 4523'u32)
  relief:
    daub * 0.015'f32 - crack * 0.006'f32
  surface:
    let up = saturate(normal[1])
    let contact = saturate(varying[2])
    let mossNoise = fbm3(w * 2.0'f32, 3, seed = 4549'u32) * 0.5'f32 + 0.5'f32
    let moss = smoothstep(0.40'f32, 0.74'f32, mossNoise + up * 0.35'f32) * up
    let clay = lerp(vec3(0.115, 0.092, 0.064), vec3(0.21, 0.17, 0.118), saturate(daub * 0.5'f32 + 0.5'f32))
    let roofMoss = vec3(0.042, 0.082, 0.030)
    albedo = lerp(clay, roofMoss, moss * 0.82'f32) * lerp(1.0'f32, 0.58'f32, contact * 0.7'f32)
    roughness = clamp(0.84'f32 - contact * 0.22'f32, 0.45'f32, 0.95'f32)

material pub bogFernMat:
  stationary
  base:
    albedo = vec3(0.052, 0.112, 0.034)
    roughness = 0.48
    metal = 0.0
    sss = 0.32
    sssRadius = vec3(0.010, 0.022, 0.005)
    coat = 0.24
    coatRoughness = 0.18
  surface:
    let tip = saturate(uv[1])
    albedo = lerp(vec3(0.028, 0.062, 0.020), vec3(0.092, 0.165, 0.045), tip)

material pub swampFireflyMat:
  base:
    albedo = vec3(0.95, 0.88, 0.52)
    roughness = 0.35
    metal = 0.0
  surface:
    let pulse = 0.35'f32 + 0.65'f32 * saturate(varying[1])
    albedo = vec3(0.98, 0.90, 0.56)
    glow = vec3(1.65, 1.38, 0.58) * pulse

# ---------------------------------------------------------------------------
# Procedural Bog Terrain & Organic SDF Mud-Hut Sanctuary
# ---------------------------------------------------------------------------

func dagobahGroundHeight*(x, z: float32): float32 {.inline, raises: [].} =
  ## Continuous mesoscale swamp bathymetry & mud hummock uplift:
  ## - Central flooded winding black-water channel (`y ≈ -0.28m`) running from z=+16 to z=-28
  ## - Flanking mossy peat islands (`y = +0.25..+1.35m`) supporting giant mangrove root arches
  ## - Raised mossy sanctuary mound at `(2.4, -13.8)` cradling the organic mud-hut!
  let channelCenterX = 1.6'f32 * sin(z * 0.14'f32 + 0.4'f32) - 0.8'f32
  let distFromChannel = abs(x - channelCenterX)
  let channelCut = -0.34'f32 * exp(-pow(distFromChannel / 4.2'f32, 2.0'f32))

  let bankRise = smoothstep(3.2'f32, 11.5'f32, distFromChannel) * 0.82'f32
  let hummocks = fbm3(vec3(x * 0.13'f32, 0.0'f32, z * 0.13'f32), 4, seed = 4603'u32) * 0.52'f32
  let micro = fbm3(vec3(x * 0.62'f32, 0.0'f32, z * 0.62'f32), 3, seed = 4637'u32) * 0.10'f32

  # Raised island mound for the sanctuary mud-hut at (2.6, -13.6)
  let dxH = x - 2.6'f32
  let dzH = z + 13.6'f32
  let hutMound = 0.92'f32 * exp(-(dxH * dxH + dzH * dzH) / 14.5'f32)

  # Foreground mossy root hummock on camera-left & camera-right
  let dxFL = x + 4.8'f32; let dzFL = z - 3.2'f32
  let foreL = 0.55'f32 * exp(-(dxFL * dxFL + dzFL * dzFL) / 10.0'f32)
  let dxFR = x - 5.2'f32; let dzFR = z - 2.2'f32
  let foreR = 0.52'f32 * exp(-(dxFR * dxFR + dzFR * dzFR) / 11.0'f32)

  channelCut + bankRise + hummocks + micro + hutMound + foreL + foreR - 0.06'f32

func sdHutEllipsoid(p, c, r: Vec3): float32 {.inline.} =
  let q = p - c
  let k0 = length(vec3(q[0] / r[0], q[1] / r[1], q[2] / r[2]))
  if k0 < 1e-6'f32: return -min(r[0], min(r[1], r[2]))
  let k1 = length(vec3(q[0] / (r[0] * r[0]), q[1] / (r[1] * r[1]), q[2] / (r[2] * r[2])))
  k0 * (k0 - 1.0'f32) / max(k1, 1e-6'f32)

func hutSmin(a, b, k: float32): float32 {.inline.} =
  let h = clamp(0.5'f32 + 0.5'f32 * (b - a) / k, 0'f32, 1'f32)
  lerp(b, a, h) - k * h * (1.0'f32 - h)

func hutSmax(a, b, k: float32): float32 {.inline.} =
  -hutSmin(-a, -b, k)

func mudHutField(p: Vec3): float32 =
  ## Organic clay-and-root Dagobah sanctuary hut (~3.6m wide, 2.3m tall) with arched doorway
  ## & round glowing side window carved cleanly via SDF difference!
  let dome = sdHutEllipsoid(p, vec3(0.0, 0.55, 0.0), vec3(1.85, 1.55, 1.75))
  let porch = sdHutEllipsoid(p, vec3(-0.35, 0.45, 1.25), vec3(0.82, 0.78, 0.85))
  let chimney = sdHutEllipsoid(p, vec3(0.65, 1.85, -0.35), vec3(0.32, 0.55, 0.32))
  var d = hutSmin(dome, porch, 0.28'f32)
  d = hutSmin(d, chimney, 0.22'f32)

  # Carve hollowed interior + arched entrance doorway facing (-0.28, 0, +0.96) toward the bog clearing
  let interior = sdHutEllipsoid(p, vec3(0.0, 0.58, 0.0), vec3(1.42, 1.18, 1.32))
  let doorCut = sdHutEllipsoid(p, vec3(-0.42, 0.48, 1.52), vec3(0.42, 0.62, 0.85))
  let winCut = sdHutEllipsoid(p, vec3(-1.45, 0.82, 0.45), vec3(0.65, 0.28, 0.30))
  d = hutSmax(d, -interior, 0.08'f32)
  d = hutSmax(d, -doorCut, 0.09'f32)
  d = hutSmax(d, -winCut, 0.07'f32)
  d = hutSmax(d, -p[1] - 0.15'f32, 0.06'f32)
  d + fbm3(p * 2.4'f32, 3, seed = 4703'u32) * 0.055'f32

proc buildMudHutMesh*(): Mesh =
  let vol: Volume = proc(inputs: seq[Vec4]): seq[Jet] =
    result = newSeq[Jet](inputs.len)
    const eps = 0.015'f32
    for i, inp in inputs:
      let p = vec3(inp[0], inp[1], inp[2])
      let v = mudHutField(p)
      let gx = (mudHutField(p + vec3(eps, 0, 0)) - mudHutField(p - vec3(eps, 0, 0))) / (2'f32 * eps)
      let gy = (mudHutField(p + vec3(0, eps, 0)) - mudHutField(p - vec3(0, eps, 0))) / (2'f32 * eps)
      let gz = (mudHutField(p + vec3(0, 0, eps)) - mudHutField(p - vec3(0, 0, eps))) / (2'f32 * eps)
      result[i] = Jet(value: v, d: [gx, gy, gz, 0'f32])
  contour(vol, localPoint(-2.35, -0.35, -2.25), localPoint(2.35, 2.75, 2.45),
          cells = 56, at = seconds(0))

# ---------------------------------------------------------------------------
# Layered Volumetric Bog Mist & Overcast Dagobah Sky
# ---------------------------------------------------------------------------

func dagobahMistModulation*(p: Point[World], t: Tick): float32 {.nimcall, gcsafe, raises: [].} =
  ## Signature *Empire Strikes Back* Dagobah fog:
  ## Thick swirling banks clinging to the dark water surface (`y = 0..2.6m`),
  ## thinning smoothly up into the canopy so diagonal sunlight shafts slice cleanly through!
  let sec = float32(int64(t)) / 48000'f32
  let v = p.rawVec3
  let drift = vec3(sec * 0.22'f32, 0.0'f32, sec * 0.12'f32)
  let bank1 = fbm3((v + drift) * 0.18'f32, 3, seed = 4801'u32) * 0.5'f32 + 0.5'f32
  let wisp = fbm3((v - drift * 1.4'f32) * 0.52'f32, 3, seed = 4831'u32) * 0.5'f32 + 0.5'f32
  let lowFog = exp(-max(0'f32, v[1] - 0.15'f32) * 0.42'f32)
  let canopyAir = 0.26'f32 * exp(-max(0'f32, v[1] - 2.5'f32) * 0.16'f32)
  let density = (0.35'f32 + 0.95'f32 * bank1 + 0.35'f32 * wisp) * (lowFog * 1.15'f32 + canopyAir)
  max(0.05'f32, density)

func dagobahSky*(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  ## Pale overcast misty-jade/slate Dagobah sky breaking softly through high swamp canopy!
  let y = clamp(ray.rawVec3[1], 0'f32, 1'f32)
  let horiz = vec3(0.24, 0.32, 0.30)
  let zen = vec3(0.36, 0.46, 0.48)
  lerp(horiz, zen, pow(y, 0.55'f32)) * 1.65'f32

# ---------------------------------------------------------------------------
# Compiled Live Environment Declaration: Dagobah
# ---------------------------------------------------------------------------

environment pub dagobahSwamp:
  params:
    mistDensity: float32 = 1.0
    sunPower: float32 = 1.0
    hearthPower: float32 = 1.0
    waterLevel: float32 = 0.0      ## Causal parameter: raise/lower swamp water table (metres)!
    windSpeed: float32 = 0.45
    sporeCount: int = 260
    seed: uint32 = 1980

  climate:
    sunDir = sunFromAngles(azimuthDeg = -34.0, elevationDeg = 46.0)
    sunColor = vec3(13.5, 14.8, 12.6) * params.sunPower
    sunDiameter = 2.6
    skyHorizon = vec3(0.14, 0.20, 0.19)
    skyZenith = vec3(0.18, 0.25, 0.27)
    wind = vec3(params.windSpeed, 0.0, params.windSpeed * 0.35'f32)
    humidity = 0.96
    dust = params.mistDensity
    waterLevel = params.waterLevel
    exposure = 1.12
    film = fmAgXPunchy
    bounces = 2
    bloom = 0.048
    halation = 0.026
    grain = 0.006
    vignette = 0.30
    extinction = vec3(0.020, 0.016, 0.015) * params.mistDensity
    hazeStart = 4.5
    contactRange = 0.75
    spectral = true
    sunKelvin = 6100.0
    entropyRadius = 0.16

  ground(x, z):
    dagobahGroundHeight(x, z)

  sky: dagobahSky

  marks:
    bogEdge:
      at = worldPoint(-0.6, 0.20, 8.8)
      facing = worldDirection(0, 0, -1)
    clearingWater:
      at = worldPoint(0.2, 0.08, -4.5)
      facing = worldDirection(0, 0, -1)
    mudHut:
      at = worldPoint(2.2, 1.32, -12.6)
      facing = worldDirection(-0.3, 0, 0.95)
    hutDoor:
      at = worldPoint(2.1, 1.02, -12.1)
      facing = worldDirection(-0.3, 0, 0.95)
    foreArch:
      at = worldPoint(-1.8, 0.95, 1.2)
      facing = worldDirection(0.4, 0, -0.9)
    canopyGap:
      at = worldPoint(-1.2, 6.5, -7.2)
      facing = worldDirection(0, -1, 0)

  lights:
    # Punchy diagonal pale silvery-emerald canopy sunbeams slicing cleanly through layered bog mist!
    spot "canopyBreakA":
      at = worldPoint(-6.8, 14.5, -2.5)
      aim = worldPoint(0.2, 0.0, -6.5)
      power = vec3(1180.0, 1420.0, 1220.0) * params.sunPower
      angle = 16.5
      softness = 0.38
      radius = 0.65
    spot "canopyBreakB":
      at = worldPoint(-3.6, 14.0, -9.8)
      aim = worldPoint(2.2, 0.9, -13.2)
      power = vec3(1040.0, 1200.0, 980.0) * params.sunPower
      angle = 15.5
      softness = 0.36
      radius = 0.60
    spot "canopyBreakC":
      at = worldPoint(5.2, 13.8, 3.0)
      aim = worldPoint(-0.6, 0.0, 0.8)
      power = vec3(520.0, 640.0, 580.0) * params.sunPower
      angle = 19.0
      softness = 0.48
      radius = 0.72
    # Warm inviting hearth firelight glowing from inside the recessed mud-hut chamber!
    point "hutHearth":
      at = worldPoint(2.85, 0.95, -13.75)
      power = vec3(64.0, 27.5, 7.2) * params.hearthPower
      radius = 0.24
      flicker = (0.12, 4.8)
      phase = 0.7
    point "hutWindowSpill":
      at = worldPoint(1.25, 1.32, -13.25)
      power = vec3(22.0, 9.6, 2.6) * params.hearthPower
      radius = 0.18
      flicker = (0.10, 5.4)
      phase = 1.9

  atmosphere:
    bounds = (worldPoint(-22.0, -0.3, -32.0), worldPoint(22.0, 13.5, 14.0))
    extinction = 0.036 * params.mistDensity
    ambient = vec3(0.0045, 0.0072, 0.0070)
    resolution = [96, 60, 112]
    step = 0.22
    albedo = 0.90
    modulation = dagobahMistModulation

  sound:
    roomReverb = 0.38
    airGain = 0.40
    windGain = 0.35
    dripRateHz = 0.85
    rumbleGain = 0.12
    seed = params.seed

  setups:
    # Setup 1: Iconic wide swamp establishing shot gliding down the arching root channel toward the glowing hut
    establishing:
      eye = worldPoint(-0.65, 1.48, 9.6)
      aim = hutDoor
      aimOffset = vec3(-0.35, 0.22, 0.0)
      focus = clearingWater
      mm = 26.0
      stop = 4.0
      duration = 4.0
      move(0.0..4.0, advance = 1.65, rise = -0.10, slide = 0.22)

    # Setup 2: Mirror-water skimming low shot clear of foreground roots right across cypress knees!
    waterSkim:
      eye = worldPoint(-1.15, 0.34, 4.6)
      aim = hutDoor
      aimOffset = vec3(0.0, 0.16, 0.0)
      focus = rack(foreArch, hutDoor, 0.35..2.0)
      mm = 34.0
      stop = 2.8
      duration = 3.5
      exposureScale = 1.06
      move(0.0..3.5, slide = 0.75, advance = 0.95, rise = 0.08)

    # Setup 3: Intimate 42mm sanctuary portrait framing the full mud-hut, mother roots & water reflection!
    hutSanctuary:
      eye = worldPoint(-2.85, 1.44, -5.6)
      aim = mudHut
      aimOffset = vec3(-0.25, -0.15, 0.25)
      focus = hutDoor
      mm = 42.0
      stop = 2.8
      duration = 3.5
      exposureScale = 1.06
      support = Support.shoulder
      move(0.0..3.5, arc = 8.0, advance = 0.45, rise = -0.05)

    # Setup 4: Elevated diagonal clear of mangrove_1 looking across mangrove boughs, moss & canopy shafts!
    canopyShafts:
      eye = worldPoint(3.1, 3.45, 5.4)
      aim = clearingWater
      aimOffset = vec3(-0.4, 1.05, -2.5)
      focus = clearingWater
      mm = 28.0
      stop = 4.0
      duration = 3.5
      exposureScale = 1.02
      move(0.0..3.5, slide = -0.65, rise = -0.25, advance = 0.55)

  static:
    let mudMat = swampPeatMud()
    let waterMat = dagobahBlackWater()
    let barkMat = mangroveBark()
    let canopyMat = swampCanopyFoliage()
    let hutMat = mudHutClay()
    let emberMat = crackedBrazierEmbers()

    # 1. Mesoscale sculpted bog terrain (52m × 62m)
    let terrainMesh = patch(112, 128, proc(u, v: float32): Point[Local] =
      let wx = lerp(-26.0'f32, 26.0'f32, u)
      let wz = lerp(-42.0'f32, 18.0'f32, v)
      localPoint(wx, dagobahGroundHeight(wx, wz), wz)
    )
    art.put(rootMount, "bogTerrain", terrainMesh, mudMat)

    # 2. Black-tea mirror swamp water surface (coupled directly to `climate.waterLevel`!)
    if classify(climate.waterLevel) notin {fcNan, fcInf, fcNegInf}:
      let waterMesh = patch(48, 56, proc(u, v: float32): Point[Local] =
        let wx = lerp(-26.0'f32, 26.0'f32, u)
        let wz = lerp(-42.0'f32, 18.0'f32, v)
        localPoint(wx, climate.waterLevel, wz)
      )
      art.put(rootMount, "swampWater", waterMesh, waterMat)

    # 3. 14 Monumental gnarled swamp mangroves framing foreground arch, clearing & misty horizon!
    #    (Every tree registers its trunk KeepOut & hanging Spanish moss anchors automatically!)
    var staticMossAnchors: seq[tuple[pos: Vec3, length, rRoot, rTip: float32]]
    let treeSpecs = [
      # Foreground framing cathedral archway (left & right of bog channel!)
      (-5.4'f32,  3.2'f32, 11.8'f32, 0.62'f32, 7, 5),
      ( 5.6'f32,  2.4'f32, 12.2'f32, 0.64'f32, 7, 5),
      # Midground bog guardians & canopy break framers
      (-7.2'f32, -4.5'f32, 13.4'f32, 0.72'f32, 7, 6),
      ( 7.0'f32, -5.2'f32, 12.8'f32, 0.68'f32, 6, 5),
      (-5.8'f32, -11.5'f32, 13.6'f32, 0.76'f32, 7, 6),
      # Giant ancient mother mangrove towering right behind & over the organic mud-hut (clear of doorway!)
      ( 5.4'f32, -16.1'f32, 14.8'f32, 0.88'f32, 8, 6),
      (-10.5'f32, -16.2'f32, 14.2'f32, 0.82'f32, 6, 5),
      ( 9.8'f32, -12.8'f32, 13.0'f32, 0.70'f32, 6, 5),
      # Background misty silhouette cathedral receding into the Dagobah fog
      (-3.2'f32, -22.5'f32, 15.2'f32, 0.86'f32, 6, 5),
      ( 5.4'f32, -24.0'f32, 14.6'f32, 0.80'f32, 6, 5),
      (-12.8'f32, -25.5'f32, 15.0'f32, 0.85'f32, 5, 5),
      ( 13.2'f32, -22.0'f32, 14.4'f32, 0.78'f32, 5, 5),
      (-1.5'f32, -31.0'f32, 16.0'f32, 0.92'f32, 5, 5),
      ( 9.5'f32, -32.5'f32, 15.5'f32, 0.88'f32, 5, 5),
    ]
    for idx, ts in treeSpecs:
      let gy = dagobahGroundHeight(ts[0], ts[1])
      addSwampMangrove(
        art, rootMount, keepOuts, "mangrove_" & $idx,
        x = ts[0], baseY = min(gy, 0.15'f32), z = ts[1],
        heightM = ts[2], trunkRad = ts[3],
        barkFinish = barkMat, canopyFinish = canopyMat,
        vineAnchors = staticMossAnchors,
        propRoots = ts[4], boughs = ts[5],
        seed = params.seed + uint32(idx * 67 + 101),
        avoidCenter = vec3(2.6'f32, 0'f32, -13.6'f32),
        avoidRadius = 2.65'f32
      )

    # 4. Iconic sculpted SDF organic Mud-Hut + vernacular timber/clay/lantern craft!
    let hutY = dagobahGroundHeight(2.6'f32, -13.6'f32) - 0.12'f32
    let hutMesh = buildMudHutMesh()
    keepOuts.add KeepOut(name: "mudHut", center: vec3(2.6'f32, hutY, -13.6'f32), radius: 2.1'f32)
    let hutMount = rootMount.child("mudHutSanctuary", moveBy(2.6'f32, hutY, -13.6'f32) * yaw(radians(-0.28'f32)))
    art.put(hutMount, "mudHut", hutMesh, hutMat)

    # Hand-hewn crooked driftwood doorway frame, vine lashings & recessed mullioned round window!
    let vineBindMat = spanishMossMat()
    let lanternBrass = rodinVerdigrisBronze()
    let lanternIron = weatheredForgedIron()
    let lanternGlow = enamel(vec3(0.95, 0.62, 0.20), roughness = 0.20'f32,
                             glow = vec3(14.0, 7.6, 2.2) * params.hearthPower)
    let parchmentPane = enamel(vec3(0.72, 0.46, 0.18), roughness = 0.35'f32,
                               glow = vec3(5.8, 3.1, 0.95) * params.hearthPower)
    let potteryClay = dagobahSwampPottery()

    art.addWovenTimberDoorframe(hutMount.child("doorCraft", moveBy(-0.42'f32, 0.02'f32, 1.88'f32)),
                                openWidth = 0.90'f32, openHeight = 1.12'f32,
                                timberMat = barkMat, vineMat = vineBindMat, seed = params.seed + 811'u32)
    art.addMullionedRoundWindow(hutMount.child("windowCraft",
                                               moveBy(-1.60'f32, 0.82'f32, 0.50'f32) * yaw(radians(-1.26'f32))),
                                radius = 0.31'f32, timberMat = barkMat, glowPaneMat = parchmentPane)
    art.addSwampLanternOnHook(hutMount.child("porchLantern",
                                             moveBy(0.24'f32, 1.26'f32, 1.62'f32) * yaw(radians(0.18'f32))),
                              woodMat = barkMat, ironMat = lanternIron, brassMat = lanternBrass,
                              glowMat = lanternGlow, scale = 0.92'f32)

    # Rustic hand-thrown ceramic amphorae & stoneware water jars beside the hut threshold
    art.addCeramicAmphora(hutMount.child("amphoraLarge", moveBy(0.46'f32, 0.04'f32, 1.92'f32) * yaw(radians(0.55'f32))),
                          clayMat = potteryClay, height = 0.44'f32, seed = params.seed + 821'u32)
    art.addCeramicAmphora(hutMount.child("amphoraSmall", moveBy(0.78'f32, 0.02'f32, 1.74'f32) * yaw(radians(-0.72'f32))),
                          clayMat = potteryClay, height = 0.30'f32, seed = params.seed + 822'u32)

    # Hollowed coiled-clay chimney flue crowning the hut roof lump
    let flueM = cylinderMesh(0.20'f32, 0.46'f32, sides = 18)
    let flueRim = torus(0.215'f32, 0.036'f32, sides = 20, slices = 8)
    art.put(hutMount, "chimneyFlue", flueM, hutMat, moveBy(0.65'f32, 2.30'f32, -0.35'f32))
    art.put(hutMount, "chimneyRim", flueRim, potteryClay, moveBy(0.65'f32, 2.52'f32, -0.35'f32))

    # Low recessed stone fire-pit & nestled glowing coals deep inside the hut (no floating glowing ball!)
    let coalBed = deform(ball(0.28'f32, sides = 18, slices = 12),
      proc(p: Point[Local], u, v: float32): Point[Local] {.closure.} =
        let q = p.rawVec3
        localPoint(q[0] * 1.2'f32, q[1] * 0.32'f32, q[2] * 1.2'f32))
    art.put(rootMount, "hutHearthCoals", coalBed, emberMat, moveBy(2.92'f32, hutY + 0.14'f32, -13.92'f32))

    # Sweeping mangrove roots physically clasping the mud-hut crown (clear of doorway & window!)
    addBranchingRoot(art, rootMount, "hutRootClaspA", @[
      vec3(4.5'f32, hutY + 3.6'f32, -15.2'f32),
      vec3(3.6'f32, hutY + 2.38'f32, -14.3'f32),
      vec3(2.6'f32, hutY + 2.12'f32, -13.6'f32),
      vec3(1.55'f32, hutY + 1.72'f32, -14.25'f32),
      vec3(0.65'f32, -0.25'f32, -14.6'f32),
    ], rStart = 0.24'f32, rEnd = 0.05'f32, barkFinish = barkMat,
       forks = 3, depth = 1, spread = 0.90'f32, seed = params.seed + 901'u32)

    # 4b. Rich 3D veined broad-leaf tropical swamp flora, floating water-lily eddies & bark bracket fungi!
    let tropicalLeafMat = bogFernMat()
    let lilyPadMat = enamel(vec3(0.085, 0.145, 0.055), roughness = 0.28'f32, coat = 0.42'f32, coatRoughness = 0.16'f32)
    let lilyBudMat = enamel(vec3(0.62, 0.56, 0.44), roughness = 0.38'f32)
    let fungiMat = enamel(vec3(0.36, 0.26, 0.16), roughness = 0.52'f32, coat = 0.25'f32)

    let plantSpots = [
      ( 0.85'f32, -11.55'f32, 1.05'f32),
      ( 3.95'f32, -12.15'f32, 0.95'f32),
      ( 1.95'f32, -11.05'f32, 0.82'f32),
      (-3.15'f32,   2.85'f32, 1.20'f32),
      ( 3.45'f32,   2.15'f32, 1.15'f32),
      (-4.10'f32,  -2.20'f32, 1.25'f32),
    ]
    for pIdx, ps in plantSpots:
      let py = max(dagobahGroundHeight(ps[0], ps[1]), -0.02'f32)
      art.addTropicalPlantCluster(rootMount.child("taro_" & $pIdx, moveBy(ps[0], py, ps[1])),
                                  leafMat = tropicalLeafMat, stemMat = barkMat,
                                  leaves = 7, scale = ps[2], seed = params.seed + uint32(840 + pIdx * 13))

    # Floating V-notched water-lily patches resting on calm mirror channel eddies
    if classify(climate.waterLevel) notin {fcNan, fcInf, fcNegInf}:
      let wlStatic = climate.waterLevel
      art.addWaterLilyPatch(rootMount.child("lilyEddyForeL", moveBy(0, 0, 0)), -1.65'f32, 1.45'f32, wlStatic, 1.35'f32,
                            count = 8, padMat = lilyPadMat, budMat = lilyBudMat, seed = params.seed + 861'u32)
      art.addWaterLilyPatch(rootMount.child("lilyEddyMidR", moveBy(0, 0, 0)), 1.75'f32, -3.20'f32, wlStatic, 1.50'f32,
                            count = 9, padMat = lilyPadMat, budMat = lilyBudMat, seed = params.seed + 862'u32)
      art.addWaterLilyPatch(rootMount.child("lilyEddyHut", moveBy(0, 0, 0)), -0.35'f32, -9.20'f32, wlStatic, 1.65'f32,
                            count = 10, padMat = lilyPadMat, budMat = lilyBudMat, seed = params.seed + 863'u32)

    # Terraced polypore bracket shelf fungi sprouting on foreground mangrove trunks!
    art.addBarkShelfFungi(rootMount.child("fungiMangrove0", moveBy(0, 0, 0)), -5.4'f32, 3.2'f32, 0.62'f32, 0.85'f32,
                          facingYawRad = 1.15'f32, count = 6, fungusMat = fungiMat, seed = params.seed + 871'u32)
    art.addBarkShelfFungi(rootMount.child("fungiMangrove1", moveBy(0, 0, 0)), 5.6'f32, 2.4'f32, 0.64'f32, 0.92'f32,
                          facingYawRad = -1.25'f32, count = 6, fungusMat = fungiMat, seed = params.seed + 872'u32)

    # 4c. Tangled shoreline surface roots, fallen mossy branches & weathered boulders breaking up mud banks!
    let bogGround = proc(wx, wz: float32): float32 = dagobahGroundHeight(wx, wz)
    let bankRockMat = enamel(vec3(0.085, 0.105, 0.068), roughness = 0.72'f32, coat = 0.28'f32)
    addRockDebrisField(art, rootMount, "hutBankHummocks", 2.4'f32, -11.4'f32, 0.4'f32, 2.8'f32,
                       count = 12, minSize = 0.16'f32, maxSize = 0.48'f32,
                       groundFn = bogGround, rockFinish = bankRockMat, seed = params.seed + 883'u32)
    # Gnarled creeping surface roots lacing across the mud-hut bank into the black water
    addBranchingRoot(art, rootMount, "shoreRootWebA", @[
      vec3(0.55'f32, dagobahGroundHeight(0.55, -13.2) + 0.14'f32, -13.2'f32),
      vec3(0.15'f32, dagobahGroundHeight(0.15, -12.1) + 0.09'f32, -12.1'f32),
      vec3(-0.35'f32, dagobahGroundHeight(-0.35, -11.0) + 0.04'f32, -11.0'f32),
      vec3(-0.75'f32, -0.18'f32, -10.1'f32),
    ], rStart = 0.11'f32, rEnd = 0.025'f32, barkFinish = barkMat,
       forks = 3, depth = 1, spread = 0.55'f32, seed = params.seed + 887'u32)
    addBranchingRoot(art, rootMount, "shoreRootWebB", @[
      vec3(4.35'f32, dagobahGroundHeight(4.35, -13.4) + 0.16'f32, -13.4'f32),
      vec3(3.85'f32, dagobahGroundHeight(3.85, -12.0) + 0.08'f32, -12.0'f32),
      vec3(3.30'f32, dagobahGroundHeight(3.30, -10.9) + 0.03'f32, -10.9'f32),
      vec3(2.80'f32, -0.20'f32, -9.9'f32),
    ], rStart = 0.12'f32, rEnd = 0.028'f32, barkFinish = barkMat,
       forks = 3, depth = 1, spread = 0.58'f32, seed = params.seed + 889'u32)

    # Hang static-anchored Spanish moss curtains straight from the real mangrove boughs!
    if staticMossAnchors.len > 0:
      let staticMoss = buildHangingVines(staticMossAnchors, climate.wind, 0.0'f32, seed = params.seed + 607'u32)
      art.put(rootMount, "canopySpanishMoss", staticMoss, spanishMossMat())

    # 5. Half-submerged mossy fallen swamp logs & sculptural cypress knees poking out of the bog!
    addBranchingRoot(art, rootMount, "fallenLogA", @[
      vec3(-4.8'f32, 0.42'f32, -1.2'f32),
      vec3(-2.6'f32, 0.20'f32, -2.4'f32),
      vec3(-0.8'f32, -0.02'f32, -3.6'f32),
      vec3(0.6'f32, -0.22'f32, -4.4'f32),
    ], rStart = 0.26'f32, rEnd = 0.12'f32, barkFinish = barkMat,
       forks = 2, depth = 1, spread = 0.65'f32, seed = params.seed + 951'u32)

    let kneeProfile = revolve(@[
      (0.14'f32, -0.25'f32),
      (0.11'f32, 0.05'f32),
      (0.085'f32, 0.28'f32),
      (0.055'f32, 0.48'f32),
      (0.024'f32, 0.58'f32),
      (0.000'f32, 0.61'f32),
    ], sides = 14)
    let kneeSpots = [
      (-3.1'f32, 2.6'f32, 1.1'f32), (-2.6'f32, 1.9'f32, 0.78'f32), (-3.5'f32, 1.4'f32, 0.92'f32),
      ( 3.2'f32, 1.8'f32, 1.05'f32), ( 2.7'f32, 0.9'f32, 0.84'f32), ( 3.6'f32, -1.8'f32, 1.15'f32),
      (-3.8'f32, -6.2'f32, 1.25'f32), ( 3.1'f32, -7.8'f32, 0.95'f32), (-1.4'f32, -9.4'f32, 0.88'f32),
      ( 0.8'f32, -10.8'f32, 0.76'f32), (-2.2'f32, 5.2'f32, 0.85'f32), ( 2.5'f32, 4.8'f32, 0.95'f32),
    ]
    for i, ks in kneeSpots:
      let ky = min(dagobahGroundHeight(ks[0], ks[1]), -0.05'f32)
      art.put(rootMount, "cypressKnee_" & $i, kneeProfile, barkMat,
              moveBy(ks[0], ky, ks[1]) * stretch(ks[2], ks[2] * 1.15'f32, ks[2]))

  live(t):
    let sec = float32(int64(t)) / 48000'f32
    let mossMat = spanishMossMat()
    let fernMat = bogFernMat()
    let sporeMat = swampFireflyMat()

    # 1. Foreground high-canopy swaying moss anchored high in the upper mangrove boughs (zero floating tips!)
    var mossAnchors: seq[tuple[pos: Vec3, length, rRoot, rTip: float32]]
    let highBoughPts = [
      vec3(-3.8'f32, 9.6'f32, 2.2'f32), vec3(-2.6'f32, 10.2'f32, 1.4'f32),
      vec3( 3.9'f32, 9.8'f32, 1.8'f32), vec3( 2.8'f32, 10.4'f32, 0.9'f32),
      vec3(-4.6'f32, 10.6'f32, -4.8'f32), vec3( 4.8'f32, 10.5'f32, -5.2'f32),
      vec3(-2.2'f32, 11.0'f32, -10.5'f32), vec3( 2.6'f32, 11.4'f32, -12.2'f32),
    ]
    for idx, bp in highBoughPts:
      for k in 0..<4:
        let hk = float32(((uint32(idx * 13 + k) * 2654435761'u32) xor params.seed) and 0xFFFF'u32) / 65535'f32
        let off = vec3((hk - 0.5'f32) * 1.4'f32, 0.0'f32, (float32(k) - 1.5'f32) * 0.45'f32)
        mossAnchors.add (bp + off, 3.2'f32 + 2.4'f32 * hk, 0.024'f32, 0.004'f32)
    let mossMesh = buildHangingVines(mossAnchors, climate.wind, sec, seed = params.seed + 601'u32)
    art.put(rootMount, "spanishMoss", mossMesh, mossMat)

    # 2. Bog fern rosettes sprouting organically along dry/damp mud hummocks above `waterLevel`!
    var fernSpots: seq[tuple[pos: Vec3, scale: float32]]
    let candidateFerns = [
      (-3.8'f32, 3.8'f32, 1.45'f32), (-4.4'f32, 2.2'f32, 1.35'f32),
      ( 4.1'f32, 3.2'f32, 1.50'f32), ( 4.6'f32, 1.6'f32, 1.30'f32),
      (-5.2'f32, -2.5'f32, 1.65'f32), ( 5.1'f32, -3.4'f32, 1.55'f32),
      (-4.6'f32, -8.2'f32, 1.50'f32), ( 4.4'f32, -9.8'f32, 1.45'f32),
      ( 0.8'f32, -11.4'f32, 1.25'f32), ( 1.4'f32, -12.2'f32, 1.15'f32),
      ( 3.9'f32, -11.8'f32, 1.35'f32), (-3.2'f32, -13.2'f32, 1.40'f32),
    ]
    let wl = if classify(climate.waterLevel) in {fcNan, fcInf, fcNegInf}: -99'f32 else: climate.waterLevel
    for cf in candidateFerns:
      let gy = dagobahGroundHeight(cf[0], cf[1])
      if gy > wl + 0.04'f32:
        fernSpots.add (vec3(cf[0], gy, cf[1]), cf[2])
    if fernSpots.len > 0:
      let fernMesh = buildJungleFerns(fernSpots, climate.wind, sec, seed = params.seed + 709'u32)
      art.put(rootMount, "bogFerns", fernMesh, fernMat)

    # 2b. Dense shoreline sedge & cattail reed beds framing foreground channel banks & hut island!
    let cattailMat = enamel(vec3(0.14, 0.072, 0.032), roughness = 0.92'f32)
    var reedSpots: seq[tuple[pos: Vec3, scale: float32]]
    let candidateReeds = [
      (-2.85'f32,  3.55'f32, 1.15'f32), (-3.45'f32,  1.25'f32, 1.05'f32),
      ( 2.95'f32,  2.85'f32, 1.20'f32), ( 3.35'f32,  0.45'f32, 1.10'f32),
      (-3.60'f32, -2.95'f32, 1.25'f32), ( 3.40'f32, -4.15'f32, 1.18'f32),
      (-2.25'f32, -7.85'f32, 1.12'f32), ( 2.55'f32, -8.45'f32, 1.08'f32),
      ( 0.15'f32, -10.85'f32, 0.95'f32), ( 4.25'f32, -11.45'f32, 1.05'f32),
      (-0.65'f32, -11.85'f32, 0.92'f32), ( 3.45'f32, -10.45'f32, 0.96'f32),
    ]
    for cr in candidateReeds:
      let gy = dagobahGroundHeight(cr[0], cr[1])
      if gy > wl - 0.18'f32:
        reedSpots.add (vec3(cr[0], max(gy, wl - 0.12'f32), cr[1]), cr[2])
    if reedSpots.len > 0:
      addSwampReeds(art, rootMount, "shorelineReeds", reedSpots, climate.wind, sec,
                    bladeFinish = fernMat, cattailFinish = cattailMat, seed = params.seed + 733'u32)

    # 3. Drifting glowing swamp spores / fireflies above the misty black water!
    if params.sporeCount > 0:
      let spores = buildDustMotes(
        centerBottom = vec3(0.4'f32, 0.35'f32, -9.5'f32),
        centerTop = vec3(-0.2'f32, 4.2'f32, -4.5'f32),
        radiusBottom = 8.5'f32,
        radiusTop = 7.2'f32,
        count = params.sporeCount,
        timeSec = sec,
        wind = climate.wind,
        minRad = 0.0055'f32,
        maxRad = 0.0135'f32,
        seed = params.seed + 1117'u32,
      )
      if spores.triangles.len > 0:
        art.put(rootMount, "swampFireflies", spores, sporeMat)
