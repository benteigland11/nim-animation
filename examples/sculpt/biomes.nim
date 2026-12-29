## Hyper-Realistic Multi-Biome Ground Terrain Atlas (`sculpt/terrain`):
## Four radically distinct real-world ground surfaces built with zero external scans or textures:
## 1. `icelandBasalt`: Wet black volcanic basalt sand, hexagonal shelves, tide pool, wool moss & silver driftwood
## 2. `mojavePlaya`: 3D curled polygonal alkali mud cracks, wind-rippled red sand, desert-varnish boulders & scrub
## 3. `alpineFirstSnow`: Cool-blue SSS wind-drifted snow, snow-capped granite scree, meltwater pool & golden tussocks
## 4. `forestFerns`: Old-growth Pacific Northwest mossy creek bank with 3D sword ferns, gnarled roots & fallen leaves
import std/math
import ../../src/sculpt
import ../../src/sculpt/[cinema, alpine]

# ===========================================================================
# Shared Distant Ray-Traced Alpine Massif Helper
# ===========================================================================
var
  sharedRange: Massif
  sharedRangeReady = false

let sharedLand = addr sharedRange

func sharedPeaks(x, d: float32): float32 =
  let p = vec3(x, 0.0'f32, d)
  let fold = fbm3(p * 0.0009'f32, 4, seed = 410'u32)
  let xx = x + 140'f32 * fold
  func peak(px, pd, w, h, k: float32): float32 =
    h - sqrt(px * px + w * pd * pd) * k
  let far = max(max(peak(xx + 1750, d - 5400, 1.15, 920, 0.56), peak(xx - 180, d - 4700, 0.85, 1020, 0.65)),
                peak(xx - 1850, d - 5100, 1.05, 860, 0.58))
  let mid = max(peak(xx + 900, d - 2700, 0.9, 340, 0.44), peak(xx - 1020, d - 3000, 0.95, 390, 0.46))
  let cracks = ridged3(vec3(xx * 0.0018'f32, fold, d * 0.0016'f32), 6, seed = 54'u32, 2.08'f32, 0.54'f32)
  let rough = fbm3(p * 0.0065'f32, 4, seed = 623'u32)
  max(far, mid) + 125'f32 * fold + (cracks - 0.55'f32) * 215'f32 + rough * 44'f32

proc ensureSharedRange() =
  if not sharedRangeReady:
    sharedRange = carveRange(-3600'f32, 900'f32, 28.0'f32, 240, 200, sharedPeaks, steps = 3, incision = 0.045'f32)
    sharedRangeReady = true

# ===========================================================================
# BIOME 1: Icelandic Black Basalt Tide Pool, Wool Moss & Silver Driftwood
# ===========================================================================
biome pub icelandBiome:
  grid = (250, 250)
  span = (9.0, 11.0)
  origin = (-4.5, -8.8)
  seed = 1907
  erosion:
    droplets = 20000
    maxSteps = 44
    inertia = 0.30
    capacityFactor = 3.4
    erodeRate = 0.20
    depositRate = 0.35
    thermalIters = 12
    talusAngleDeg = 40.0
    puddleFill = 0.96
    capillaryPasses = 12
    seed = 1907
  outcrops:
    count = 64
    scale = 0.15..0.46
    roundness = 0.14
    preferFlow = 0.15
    preferSlope = 0.85
    embed = 0.52
    minSlope = 0.08
    maxSlope = 2.8
  cobbles:
    count = 980
    scale = 0.025..0.092
    roundness = 0.78
    preferFlow = 0.82
    preferSlope = 0.22
    embed = 0.45
    minSlope = 0.0
    maxSlope = 1.6
  pebbles:
    count = 6200
    scale = 0.006..0.024
    roundness = 0.72
    preferFlow = 0.74
    preferSlope = 0.22
    embed = 0.38
    minSlope = 0.0
    maxSlope = 1.6
  grass:
    clumps = 220
    bladesPerClump = 34
    height = 0.05..0.18
    bladeRadius = 0.0018
    minWet = 0.02
    maxWet = 0.65
    maxWaterDepth = 0.003
    maxSlope = 0.75
    dryFraction = 0.48
  litter:
    count = 1400
    length = 0.03..0.09
    radius = 0.0008
    maxWaterDepth = 0.004
  leaves:
    count = 0

func icelandUplift(x, z: float32): float32 =
  let p = vec3(x, 0.0'f32, z)
  let cx = 0.25'f32 * sin(z * 0.42'f32 + 0.4'f32)
  let dx = x - cx
  let grade = max(0.0'f32, -z + 1.5'f32) * 0.016'f32
  let bank = 0.42'f32 * (1.0'f32 - exp(-(dx * dx) / 1.65'f32)) + 0.22'f32 * smoothstep(1.2'f32, 3.6'f32, abs(dx))
  # Stepped hexagonal volcanic basalt ledges along outer banks
  let hex = voronoi2(x * 2.2'f32, z * 2.2'f32, jitter = 0.32'f32, seed = 88'u32)
  let basaltStep = (floor(hex.cellId * 4.0'f32) * 0.035'f32) * smoothstep(0.75'f32, 2.0'f32, abs(dx))
  let undul = 0.09'f32 * fbm3(p * 0.45'f32, 3, seed = 41'u32) + 0.028'f32 * fbm3(p * 1.6'f32, 3, seed = 97'u32)
  # Wide glossy volcanic tide pool in foreground + upper pool behind!
  let px1 = x - (cx + 0.05'f32)
  let pz1 = z + 1.65'f32
  let pool1 = -0.185'f32 * exp(-(px1 * px1) / 0.56'f32 - (pz1 * pz1) / 1.15'f32)
  let sill1 = 0.072'f32 * exp(-pow((z + 0.08'f32) / 0.40'f32, 2'f32)) * exp(-(dx * dx) / 2.0'f32)
  let pz2 = z + 4.95'f32
  let pool2 = -0.175'f32 * exp(-(dx * dx) / 0.65'f32 - (pz2 * pz2) / 1.10'f32)
  let sill2 = 0.068'f32 * exp(-pow((z + 3.30'f32) / 0.38'f32, 2'f32)) * exp(-(dx * dx) / 2.0'f32)
  grade + bank + basaltStep + undul + pool1 + sill1 + pool2 + sill2

func icelandHardness(x, z: float32): float32 =
  let cx = 0.25'f32 * sin(z * 0.42'f32 + 0.4'f32)
  let dx = abs(x - cx)
  clamp(smoothstep(0.65'f32, 1.85'f32, dx) * 0.85'f32, 0.0'f32, 0.90'f32)

const
  IcelandSunDir = unit(vec3(-0.82'f32, 0.25'f32, -0.51'f32)) # Dramatic low 14-deg sub-arctic golden sun!
  IcelandSunEnergy = vec3(9.6'f32, 5.8'f32, 3.1'f32)
  IcelandAlpine = AlpineLight(
    sun: IcelandSunDir,
    irradiance: vec3(7.4, 4.4, 2.5),
    sky: vec3(0.32, 0.48, 0.78),
    haze: vec3(0.40, 0.44, 0.50),
    snowline: 360.0'f32,
    extinction: 0.00025'f32,
  )

proc icelandSky(eye: Point[World], ray: Direction[World], t: Tick): Vec3 {.gcsafe, raises: [].} =
  discard t
  let d = ray.rawVec3
  let elev = d[1]
  let sunCos = max(0.0'f32, dot(d, IcelandSunDir))
  let h = sharedLand.probe(eye.rawVec3, d)
  if h.piece >= 0:
    var mtn = sharedLand.slopeLight(h, IcelandAlpine)
    let lowMist = exp(-max(0.0'f32, elev) * 16.0'f32)
    let mistCol = lerp(vec3(0.38, 0.42, 0.48), vec3(0.85, 0.56, 0.34), pow(sunCos, 2.2'f32))
    return lerp(mtn, mistCol, clamp(lowMist * 0.46'f32, 0.0'f32, 0.70'f32))
  let horizon = lerp(vec3(0.48, 0.50, 0.54), vec3(0.95, 0.62, 0.36), pow(sunCos, 2.0'f32) * 0.75'f32)
  let zenith = vec3(0.08, 0.16, 0.34)
  var sky = lerp(horizon, zenith, smoothstep(-0.02'f32, 0.45'f32, elev))
  sky = sky + vec3(1.1, 0.62, 0.28) * (pow(sunCos, 8.0'f32) * 0.65'f32 + pow(sunCos, 54.0'f32) * 1.8'f32)
  if elev > 0.03'f32:
    let uv = vec3(d[0] / (elev + 0.12'f32) * 0.38'f32, 0.0'f32, d[2] / (elev + 0.12'f32) * 0.38'f32)
    let cN = fbm3(uv, 4, seed = 613'u32) * 0.5'f32 + 0.5'f32
    let cloud = smoothstep(0.38'f32, 0.72'f32, cN) * smoothstep(0.03'f32, 0.18'f32, elev) * (1.0'f32 - smoothstep(0.55'f32, 0.90'f32, elev))
    let stormCol = lerp(vec3(0.16, 0.19, 0.24), vec3(1.05, 0.64, 0.34), pow(sunCos, 2.4'f32))
    sky = lerp(sky, stormCol, cloud * 0.78'f32)
  sky

var icelandPatch: GroundPatch
var icelandReady = false

proc icelandBasalt*(t: Tick, bounces = 2): Exposure =
  ensureSharedRange()
  if not icelandReady:
    icelandPatch = buildGroundPatch(icelandBiome(), icelandUplift, icelandHardness)
    icelandReady = true
  let ex = -0.18'f32
  let ez = 0.52'f32
  let eg = sampleGround(icelandPatch, ex, ez)
  let tx = 0.05'f32
  let tz = -1.75'f32
  let tg = sampleGround(icelandPatch, tx, tz)
  let eye = worldPoint(ex, eg.height + 0.56'f32, ez)
  let target = worldPoint(tx, tg.height + 0.05'f32, tz)
  result = composeShot(t, eye, target, degrees(36))
  result.light.illuminate(sunlight(Direction[World](IcelandSunDir), IcelandSunEnergy, degrees(1.2)), icelandSky, bounces)
  result.light.film = fmAgXPunchy
  result.light.exposure = 1.12'f32
  result.light.focus = length((target - eye).rawVec3)
  result.light.aperture = 0.0052'f32
  result.light.stratifyLens = true
  result.light.bloom = 0.028'f32
  result.light.halation = 0.026'f32
  result.light.grain = 0.006'f32
  result.light.vignette = 0.26'f32
  result.light.extinction = vec3(0.011, 0.012, 0.015)
  result.light.hazeStart = 3.8'f32
  let grassMask: GroundUplift = proc(x, z: float32): float32 =
    let cx = 0.25'f32 * sin(z * 0.42'f32 + 0.4'f32)
    smoothstep(0.68'f32, 1.35'f32, abs(x - cx))
  addGroundTerrain(result.art, root(), "iceland", icelandPatch,
                   groundFinish = volcanicGround(),
                   stoneFinish = volcanicBasaltStone(),
                   grassFinish = alpineTussock(),
                   grassMask = grassMask)
  # Weathered pale silver driftwood limbs washed onto the black volcanic shoreline!
  let driftMask: GroundUplift = proc(x, z: float32): float32 =
    exp(-pow((z + 1.55'f32) / 1.6'f32, 2'f32)) * smoothstep(0.25'f32, 0.85'f32, abs(x)) * (1.0'f32 - smoothstep(1.4'f32, 2.2'f32, abs(x)))
  let driftwood = scatterBranches(icelandPatch, count = 8, minLen = 0.55'f32, maxLen = 1.35'f32,
                                  minRad = 0.016'f32, maxRad = 0.044'f32, seed = 1999'u32, maskFn = driftMask, embed = 0.40'f32)
  if driftwood.triangles.len > 0:
    result.art.put(root(), "driftwood", driftwood, driftwoodBark())

# ===========================================================================
# BIOME 2: Mojave Cracked Alkali Playa, Wind-Rippled Red Sand & Varnished Boulders
# ===========================================================================
biome pub mojaveBiome:
  grid = (280, 280)
  span = (8.5, 10.5)
  origin = (-4.25, -8.4)
  seed = 3109
  erosion:
    droplets = 14000
    maxSteps = 40
    inertia = 0.35
    capacityFactor = 3.2
    erodeRate = 0.16
    depositRate = 0.38
    thermalIters = 10
    talusAngleDeg = 34.0
    puddleFill = 0.0
    capillaryPasses = 0
    seed = 3109
  outcrops:
    count = 46
    scale = 0.16..0.48
    roundness = 0.12
    preferFlow = 0.05
    preferSlope = 0.90
    embed = 0.48
    minSlope = 0.10
    maxSlope = 2.8
  cobbles:
    count = 580
    scale = 0.022..0.088
    roundness = 0.28
    preferFlow = 0.35
    preferSlope = 0.65
    embed = 0.38
    minSlope = 0.0
    maxSlope = 1.8
  pebbles:
    count = 4800
    scale = 0.006..0.024
    roundness = 0.25
    preferFlow = 0.45
    preferSlope = 0.45
    embed = 0.32
    minSlope = 0.0
    maxSlope = 1.8
  grass:
    clumps = 160
    bladesPerClump = 28
    height = 0.06..0.20
    bladeRadius = 0.0017
    minWet = 0.0
    maxWet = 1.0
    maxWaterDepth = 0.01
    maxSlope = 0.72
    dryFraction = 0.62
  litter:
    count = 900
    length = 0.04..0.11
    radius = 0.0010
    maxWaterDepth = 0.01
  leaves:
    count = 0

func mojaveUplift(x, z: float32): float32 =
  let p = vec3(x, 0.0'f32, z)
  let cx = 0.35'f32 * sin(z * 0.38'f32)
  let dx = x - cx
  let grade = max(0.0'f32, -z + 1.2'f32) * 0.022'f32
  let wash = 0.34'f32 * (1.0'f32 - exp(-(dx * dx) / 2.2'f32)) + 0.24'f32 * smoothstep(1.6'f32, 3.8'f32, abs(dx))
  let dunes = 0.065'f32 * fbm3(p * 0.45'f32, 3, seed = 67'u32) +
              0.018'f32 * sin(x * 3.5'f32 + z * 7.2'f32 + 2.0'f32 * fbm3(p * 0.9'f32, 2, seed = 101'u32)) * smoothstep(0.6'f32, 2.2'f32, abs(dx))
  # Real 3D geometric polygonal desiccation mud-crack plates right across the dried alkali flat!
  let flatMask = exp(-(dx * dx) / 1.55'f32)
  let warp = fbm3(p * 1.4'f32, 2, seed = 31'u32) * 0.16'f32
  let p1 = voronoi2(x * 3.4'f32 + warp, z * 3.4'f32 - warp, jitter = 0.82'f32, seed = 43'u32)
  let fissure = -0.022'f32 * (1.0'f32 - smoothstep(0.018'f32, 0.085'f32, p1.edgeDist)) * flatMask
  let plateCup = 0.0085'f32 * (1.0'f32 - smoothstep(0.06'f32, 0.32'f32, p1.edgeDist)) * smoothstep(0.02'f32, 0.08'f32, p1.edgeDist) * flatMask
  grade + wash + dunes + fissure + plateCup

func mojaveHardness(x, z: float32): float32 =
  let cx = 0.35'f32 * sin(z * 0.38'f32)
  clamp(smoothstep(1.1'f32, 2.6'f32, abs(x - cx)) * 0.82'f32, 0.0'f32, 0.88'f32)

const
  MojaveSunDir = unit(vec3(-0.84'f32, 0.28'f32, -0.46'f32)) # Raking 16-deg late-afternoon red desert sun!
  MojaveSunEnergy = vec3(11.4'f32, 7.6'f32, 4.4'f32)

proc mojaveSky(eye: Point[World], ray: Direction[World], t: Tick): Vec3 {.gcsafe, raises: [].} =
  discard eye; discard t
  let d = ray.rawVec3
  let elev = d[1]
  let sunCos = max(0.0'f32, dot(d, MojaveSunDir))
  let horizon = lerp(vec3(0.84, 0.68, 0.52), vec3(1.18, 0.78, 0.42), pow(sunCos, 2.0'f32) * 0.65'f32)
  let zenith = vec3(0.12, 0.30, 0.64)
  var sky = lerp(horizon, zenith, smoothstep(-0.02'f32, 0.44'f32, elev))
  sky = sky + vec3(1.15, 0.78, 0.42) * (pow(sunCos, 8.0'f32) * 0.55'f32 + pow(sunCos, 52.0'f32) * 1.5'f32)
  # Flat-topped red desert mesas in warm dusty horizon haze!
  let az = arctan2(d[0], -d[2])
  let rawMesa = 0.072'f32 + 0.048'f32 * fbm3(vec3(az * 2.8'f32, 0.0'f32, 4.1'f32), 4, seed = 733'u32)
  let mesaH = min(rawMesa, 0.088'f32 + 0.008'f32 * sin(az * 3.1'f32))
  if elev < mesaH:
    let haze = smoothstep(-0.02'f32, mesaH, elev)
    let mesaCol = lerp(vec3(0.32, 0.17, 0.11), vec3(0.68, 0.46, 0.32), haze * 0.72'f32)
    sky = lerp(mesaCol, sky, smoothstep(mesaH - 0.004'f32, mesaH, elev))
  sky

var mojavePatch: GroundPatch
var mojaveReady = false

proc mojavePlaya*(t: Tick, bounces = 2): Exposure =
  if not mojaveReady:
    mojavePatch = buildGroundPatch(mojaveBiome(), mojaveUplift, mojaveHardness)
    mojaveReady = true
  let ex = 0.28'f32
  let ez = 0.35'f32
  let eg = sampleGround(mojavePatch, ex, ez)
  let tx = 0.0'f32
  let tz = -1.65'f32
  let tg = sampleGround(mojavePatch, tx, tz)
  let eye = worldPoint(ex, eg.height + 0.34'f32, ez)
  let target = worldPoint(tx, tg.height + 0.04'f32, tz)
  result = composeShot(t, eye, target, degrees(36))
  result.light.illuminate(sunlight(Direction[World](MojaveSunDir), MojaveSunEnergy, degrees(1.0)), mojaveSky, bounces)
  result.light.film = fmAgXPunchy
  result.light.exposure = 0.96'f32
  result.light.focus = length((target - eye).rawVec3)
  result.light.aperture = 0.0052'f32
  result.light.stratifyLens = true
  result.light.bloom = 0.020'f32
  result.light.halation = 0.018'f32
  result.light.grain = 0.006'f32
  result.light.vignette = 0.22'f32
  result.light.extinction = vec3(0.008, 0.010, 0.014)
  result.light.hazeStart = 4.5'f32
  let scrubMask: GroundUplift = proc(x, z: float32): float32 =
    let cx = 0.35'f32 * sin(z * 0.38'f32)
    smoothstep(0.95'f32, 1.85'f32, abs(x - cx))
  addGroundTerrain(result.art, root(), "mojave", mojavePatch,
                   groundFinish = desertPlayaGround(),
                   stoneFinish = desertSandstone(),
                   grassFinish = desertScrub(),
                   grassMask = scrubMask)

# ===========================================================================
# BIOME 3: First Snow on the Alpine Scree (SSS Snowdrifts + Melt Pool + Tussocks)
# ===========================================================================
biome pub alpineSnowBiome:
  grid = (250, 250)
  span = (9.5, 11.5)
  origin = (-4.75, -9.0)
  seed = 5209
  erosion:
    droplets = 22000
    maxSteps = 46
    inertia = 0.30
    capacityFactor = 3.5
    erodeRate = 0.20
    depositRate = 0.36
    thermalIters = 14
    talusAngleDeg = 37.0
    puddleFill = 0.94
    capillaryPasses = 10
    seed = 5209
  outcrops:
    count = 72
    scale = 0.16..0.48
    roundness = 0.16
    preferFlow = 0.12
    preferSlope = 0.88
    embed = 0.50
    minSlope = 0.10
    maxSlope = 2.8
  cobbles:
    count = 880
    scale = 0.026..0.096
    roundness = 0.42
    preferFlow = 0.65
    preferSlope = 0.45
    embed = 0.44
    minSlope = 0.0
    maxSlope = 1.6
  pebbles:
    count = 5400
    scale = 0.007..0.026
    roundness = 0.38
    preferFlow = 0.60
    preferSlope = 0.40
    embed = 0.38
    minSlope = 0.0
    maxSlope = 1.6
  grass:
    clumps = 460
    bladesPerClump = 40
    height = 0.08..0.26
    bladeRadius = 0.0019
    minWet = 0.0
    maxWet = 0.86
    maxWaterDepth = 0.004
    maxSlope = 0.80
    dryFraction = 0.85
  litter:
    count = 1600
    length = 0.03..0.09
    radius = 0.00085
    maxWaterDepth = 0.004
  leaves:
    count = 0

func alpineUplift(x, z: float32): float32 =
  let p = vec3(x, 0.0'f32, z)
  let cx = 0.32'f32 * sin(z * 0.44'f32 + 0.3'f32)
  let dx = x - cx
  let grade = max(0.0'f32, -z + 1.5'f32) * 0.022'f32
  let bank = 0.48'f32 * (1.0'f32 - exp(-(dx * dx) / 1.55'f32)) + 0.25'f32 * smoothstep(1.2'f32, 3.6'f32, abs(dx))
  # Wind-sculpted sastrugi snowdrift swells on the flanks!
  let drift = 0.085'f32 * fbm3(vec3(x * 0.55'f32, 0.0'f32, z * 0.95'f32), 3, seed = 151'u32) +
              0.025'f32 * sin(x * 2.4'f32 + z * 4.8'f32) * smoothstep(0.6'f32, 1.8'f32, abs(dx))
  let px1 = x - cx
  let pz1 = z + 1.60'f32
  let pool1 = -0.175'f32 * exp(-(px1 * px1) / 0.42'f32 - (pz1 * pz1) / 0.92'f32)
  let sill1 = 0.072'f32 * exp(-pow((z + 0.15'f32) / 0.40'f32, 2'f32)) * exp(-(dx * dx) / 1.9'f32)
  let pz2 = z + 4.90'f32
  let pool2 = -0.180'f32 * exp(-(dx * dx) / 0.55'f32 - (pz2 * pz2) / 1.15'f32)
  let sill2 = 0.068'f32 * exp(-pow((z + 3.20'f32) / 0.38'f32, 2'f32)) * exp(-(dx * dx) / 1.9'f32)
  grade + bank + drift + pool1 + sill1 + pool2 + sill2

func alpineHardness(x, z: float32): float32 =
  let cx = 0.32'f32 * sin(z * 0.44'f32 + 0.3'f32)
  clamp(smoothstep(0.75'f32, 2.1'f32, abs(x - cx)) * 0.80'f32, 0.0'f32, 0.88'f32)

const
  AlpineSunDir = unit(vec3(-0.78'f32, 0.29'f32, -0.55'f32)) # Crisp 17-deg winter alpenglow sun!
  AlpineSunEnergy = vec3(9.8'f32, 6.8'f32, 4.9'f32)
  WinterAlpine = AlpineLight(
    sun: AlpineSunDir,
    irradiance: vec3(8.0, 5.6, 4.2),
    sky: vec3(0.45, 0.72, 1.25),
    haze: vec3(0.55, 0.62, 0.74),
    snowline: 140.0'f32,
    extinction: 0.00020'f32,
  )

proc winterSky(eye: Point[World], ray: Direction[World], t: Tick): Vec3 {.gcsafe, raises: [].} =
  discard t
  let d = ray.rawVec3
  let elev = d[1]
  let sunCos = max(0.0'f32, dot(d, AlpineSunDir))
  let h = sharedLand.probe(eye.rawVec3, d)
  if h.piece >= 0:
    var mtn = sharedLand.slopeLight(h, WinterAlpine)
    let lowMist = exp(-max(0.0'f32, elev) * 18.0'f32)
    let mistCol = lerp(vec3(0.58, 0.64, 0.74), vec3(1.0, 0.78, 0.64), pow(sunCos, 2.5'f32))
    return lerp(mtn, mistCol, clamp(lowMist * 0.38'f32, 0.0'f32, 0.60'f32))
  let horizon = lerp(vec3(0.72, 0.74, 0.80), vec3(1.08, 0.82, 0.64), pow(sunCos, 2.2'f32) * 0.6'f32)
  let zenith = vec3(0.10, 0.24, 0.56)
  var sky = lerp(horizon, zenith, smoothstep(-0.02'f32, 0.46'f32, elev))
  sky = sky + vec3(1.05, 0.76, 0.52) * (pow(sunCos, 8.0'f32) * 0.45'f32 + pow(sunCos, 56.0'f32) * 1.4'f32)
  sky

var alpinePatch: GroundPatch
var alpineReady = false

proc alpineFirstSnow*(t: Tick, bounces = 2): Exposure =
  ensureSharedRange()
  if not alpineReady:
    alpinePatch = buildGroundPatch(alpineSnowBiome(), alpineUplift, alpineHardness)
    alpineReady = true
  let ex = 0.42'f32
  let ez = 0.65'f32
  let eg = sampleGround(alpinePatch, ex, ez)
  let tx = -0.05'f32
  let tz = -1.75'f32
  let tg = sampleGround(alpinePatch, tx, tz)
  let eye = worldPoint(ex, eg.height + 0.52'f32, ez)
  let target = worldPoint(tx, tg.height + 0.06'f32, tz)
  result = composeShot(t, eye, target, degrees(36))
  result.light.illuminate(sunlight(Direction[World](AlpineSunDir), AlpineSunEnergy, degrees(1.1)), winterSky, bounces)
  result.light.film = fmAgXPunchy
  result.light.exposure = 0.96'f32
  result.light.focus = length((target - eye).rawVec3)
  result.light.aperture = 0.0052'f32
  result.light.stratifyLens = true
  result.light.bloom = 0.026'f32
  result.light.halation = 0.020'f32
  result.light.grain = 0.005'f32
  result.light.vignette = 0.22'f32
  result.light.extinction = vec3(0.008, 0.010, 0.014)
  result.light.hazeStart = 4.5'f32
  let tussockMask: GroundUplift = proc(x, z: float32): float32 =
    let cx = 0.32'f32 * sin(z * 0.44'f32 + 0.3'f32)
    smoothstep(0.45'f32, 1.05'f32, abs(x - cx))
  addGroundTerrain(result.art, root(), "alpineSnow", alpinePatch,
                   groundFinish = alpineSnowGround(),
                   stoneFinish = alpineGraniteStone(),
                   grassFinish = alpineTussock(),
                   grassMask = tussockMask)

# ===========================================================================
# BIOME 4: Old-Growth Pacific Northwest Fern & Mossy Root Creek Floor
# ===========================================================================
biome pub fernCreekBiome:
  grid = (240, 240)
  span = (8.5, 10.5)
  origin = (-4.25, -8.2)
  seed = 8821
  erosion:
    droplets = 26000
    maxSteps = 48
    inertia = 0.28
    capacityFactor = 3.8
    erodeRate = 0.22
    depositRate = 0.36
    thermalIters = 14
    talusAngleDeg = 36.0
    puddleFill = 0.96
    capillaryPasses = 12
    seed = 8821
  outcrops:
    count = 54
    scale = 0.14..0.40
    roundness = 0.26
    preferFlow = 0.14
    preferSlope = 0.85
    embed = 0.52
    minSlope = 0.10
    maxSlope = 2.6
  cobbles:
    count = 920
    scale = 0.024..0.090
    roundness = 0.76
    preferFlow = 0.82
    preferSlope = 0.22
    embed = 0.46
    minSlope = 0.0
    maxSlope = 1.5
  pebbles:
    count = 6400
    scale = 0.006..0.024
    roundness = 0.68
    preferFlow = 0.72
    preferSlope = 0.24
    embed = 0.40
    minSlope = 0.0
    maxSlope = 1.6
  grass:
    clumps = 620
    bladesPerClump = 40
    height = 0.06..0.22
    bladeRadius = 0.0018
    minWet = 0.05
    maxWet = 0.90
    maxWaterDepth = 0.005
    maxSlope = 0.85
    dryFraction = 0.18
  litter:
    count = 8500
    length = 0.032..0.11
    radius = 0.0009
    maxWaterDepth = 0.005
  leaves:
    count = 950
    size = 0.024..0.062
    maxWaterDepth = 0.008

func fernUplift(x, z: float32): float32 =
  let p = vec3(x, 0.0'f32, z)
  let cx = 0.36'f32 * sin(z * 0.48'f32 + 0.5'f32)
  let dx = x - cx
  let grade = max(0.0'f32, -z + 1.2'f32) * 0.020'f32
  let bank = 0.52'f32 * (1.0'f32 - exp(-(dx * dx) / 1.35'f32)) + 0.24'f32 * smoothstep(1.1'f32, 3.4'f32, abs(dx))
  let hummocks = 0.10'f32 * fbm3(p * 0.55'f32, 3, seed = 211'u32) + 0.032'f32 * fbm3(p * 1.8'f32, 3, seed = 313'u32)
  let px1 = x - cx
  let pz1 = z + 1.55'f32
  let pool1 = -0.185'f32 * exp(-(px1 * px1) / 0.46'f32 - (pz1 * pz1) / 1.05'f32)
  let sill1 = 0.078'f32 * exp(-pow((z + 0.15'f32) / 0.38'f32, 2'f32)) * exp(-(dx * dx) / 1.8'f32)
  let pz2 = z + 4.70'f32
  let pool2 = -0.185'f32 * exp(-(dx * dx) / 0.56'f32 - (pz2 * pz2) / 1.15'f32)
  let sill2 = 0.072'f32 * exp(-pow((z + 3.05'f32) / 0.38'f32, 2'f32)) * exp(-(dx * dx) / 1.8'f32)
  grade + bank + hummocks + pool1 + sill1 + pool2 + sill2

const
  ForestSunDir = unit(vec3(-0.62'f32, 0.42'f32, -0.66'f32)) # Warm dappled golden woodland morning light!
  ForestSunEnergy = vec3(8.8'f32, 6.4'f32, 3.9'f32)
  ForestAlpine = AlpineLight(
    sun: ForestSunDir,
    irradiance: vec3(6.2, 4.6, 2.8),
    sky: vec3(0.32, 0.48, 0.58),
    haze: vec3(0.36, 0.42, 0.40),
    snowline: 980.0'f32,
    extinction: 0.00032'f32,
  )

proc forestSky(eye: Point[World], ray: Direction[World], t: Tick): Vec3 {.gcsafe, raises: [].} =
  discard t
  let d = ray.rawVec3
  let elev = d[1]
  let sunCos = max(0.0'f32, dot(d, ForestSunDir))
  let h = sharedLand.probe(eye.rawVec3, d)
  if h.piece >= 0:
    var mtn = sharedLand.slopeLight(h, ForestAlpine)
    # Soft misty Pacific Northwest cedar-valley atmosphere!
    let mistCol = lerp(vec3(0.32, 0.38, 0.36), vec3(0.76, 0.66, 0.48), pow(sunCos, 2.5'f32))
    let lowMist = exp(-max(0.0'f32, elev) * 14.0'f32)
    let tinted = [mtn[0] * 0.72'f32, mtn[1] * 0.88'f32, mtn[2] * 0.72'f32]
    return lerp(tinted, mistCol, clamp(0.35'f32 + 0.45'f32 * lowMist, 0.0'f32, 0.82'f32))
  let horizon = lerp(vec3(0.56, 0.60, 0.58), vec3(0.92, 0.76, 0.52), pow(sunCos, 2.4'f32) * 0.55'f32)
  let zenith = vec3(0.16, 0.32, 0.56)
  var sky = lerp(horizon, zenith, smoothstep(-0.02'f32, 0.48'f32, elev))
  sky + vec3(1.0, 0.78, 0.48) * pow(sunCos, 14.0'f32) * 0.85'f32

var fernPatch: GroundPatch
var fernReady = false

proc forestFerns*(t: Tick, bounces = 2): Exposure =
  ensureSharedRange()
  if not fernReady:
    fernPatch = buildGroundPatch(fernCreekBiome(), fernUplift)
    fernReady = true
  let ex = 0.24'f32
  let ez = 0.42'f32
  let eg = sampleGround(fernPatch, ex, ez)
  let tx = 0.06'f32
  let tz = -1.65'f32
  let tg = sampleGround(fernPatch, tx, tz)
  let eye = worldPoint(ex, eg.height + 0.46'f32, ez)
  let target = worldPoint(tx, tg.height + 0.06'f32, tz)
  result = composeShot(t, eye, target, degrees(38))
  result.light.illuminate(sunlight(Direction[World](ForestSunDir), ForestSunEnergy, degrees(1.5)), forestSky, bounces)
  result.light.film = fmAgXPunchy
  result.light.exposure = 1.12'f32
  result.light.focus = length((target - eye).rawVec3)
  result.light.aperture = 0.0052'f32
  result.light.stratifyLens = true
  result.light.bloom = 0.024'f32
  result.light.halation = 0.020'f32
  result.light.grain = 0.006'f32
  result.light.vignette = 0.26'f32
  result.light.extinction = vec3(0.014, 0.016, 0.015)
  result.light.hazeStart = 3.2'f32
  let bankMask: GroundUplift = proc(x, z: float32): float32 =
    let cx = 0.36'f32 * sin(z * 0.48'f32 + 0.5'f32)
    smoothstep(0.48'f32, 1.05'f32, abs(x - cx))
  addGroundTerrain(result.art, root(), "fernCreek", fernPatch, grassMask = bankMask)
  # Gnarled mossy tree roots & fallen woodland limbs hugging the creek banks!
  let rootMask: GroundUplift = proc(x, z: float32): float32 =
    let cx = 0.36'f32 * sin(z * 0.48'f32 + 0.5'f32)
    smoothstep(0.35'f32, 0.95'f32, abs(x - cx)) * (1.0'f32 - smoothstep(1.8'f32, 2.8'f32, abs(x - cx)))
  let roots = scatterBranches(fernPatch, count = 18, minLen = 0.65'f32, maxLen = 1.65'f32,
                              minRad = 0.015'f32, maxRad = 0.048'f32, seed = 8899'u32, maskFn = rootMask, embed = 0.42'f32)
  if roots.triangles.len > 0:
    result.art.put(root(), "mossyRoots", roots, driftwoodBark())
  # Lush arching 3D emerald sword ferns overhanging both mossy creek banks!
  let ferns = scatterFerns(fernPatch, clumps = 52, frondsPerClump = 10, minLen = 0.26'f32, maxLen = 0.48'f32,
                           seed = 8923'u32, maskFn = bankMask)
  if ferns.triangles.len > 0:
    result.art.put(root(), "swordFerns", ferns, fernFrond())

when isMainModule:
  film(proc(t: Tick): Exposure = icelandBasalt(t))
