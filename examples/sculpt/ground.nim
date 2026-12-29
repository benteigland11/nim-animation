## "After the Rain" — Hyper-realistic programmatic ground terrain study (`sculpt/terrain`).
## Pure compiled Nim (zero external scans, zero heightmaps, zero textures):
## - Declarative `biome` macro -> coupled hydraulic/thermal/sediment/puddle erosion
## - Wet capillary mud halos, clear Fresnel IOR=1.333 rainwater puddles revealing submerged pebbles
## - 55 fractured mossy bedrock outcrops, 520 water-sorted river cobbles, 3,200 gravel pebbles
## - 28,000+ native Embree curve wild grass/sedge blades & 4,200 fallen pine needles/twigs
## - Low-angle golden raking morning sun, physical sky dome with distant ridge mist, AgX film.
import std/math
import ../../src/sculpt
import ../../src/sculpt/[cinema, alpine]

biome pub creekTrail:
  grid = (260, 260)
  span = (9.5, 11.5)
  origin = (-4.75, -9.2)
  seed = 7309
  erosion:
    droplets = 28000
    maxSteps = 48
    inertia = 0.28
    capacityFactor = 3.6
    erodeRate = 0.22
    depositRate = 0.36
    thermalIters = 14
    talusAngleDeg = 36.0
    puddleFill = 0.96
    capillaryPasses = 12
    seed = 7309
  outcrops:
    count = 68
    scale = 0.14..0.44
    roundness = 0.22
    preferFlow = 0.12
    preferSlope = 0.88
    embed = 0.54
    minSlope = 0.12
    maxSlope = 2.6
  cobbles:
    count = 960
    scale = 0.026..0.095
    roundness = 0.72
    preferFlow = 0.78
    preferSlope = 0.22
    embed = 0.46
    minSlope = 0.0
    maxSlope = 1.5
  pebbles:
    count = 6800
    scale = 0.006..0.026
    roundness = 0.62
    preferFlow = 0.68
    preferSlope = 0.26
    embed = 0.40
    minSlope = 0.0
    maxSlope = 1.6
  grass:
    clumps = 1150
    bladesPerClump = 46
    height = 0.065..0.25
    bladeRadius = 0.0019
    minWet = 0.04
    maxWet = 0.92
    maxWaterDepth = 0.005
    maxSlope = 0.88
    dryFraction = 0.24
  litter:
    count = 7500
    length = 0.030..0.105
    radius = 0.00088
    maxWaterDepth = 0.005
  leaves:
    count = 540
    size = 0.024..0.060
    maxWaterDepth = 0.007

func trailCenterX(z: float32): float32 {.inline.} =
  0.14'f32 * cos(z * 0.36'f32) + 0.55'f32 * sin(z * 0.46'f32 + 0.55'f32)

func trailUplift(x, z: float32): float32 =
  let cx = trailCenterX(z)
  let dx = x - cx
  let p = vec3(x, 0.0'f32, z)
  # Gentle stepped trail grade with broad flat natural terraces so Barnes priority-flood
  # fills two wide, organic, mirror-flat rainwater puddles with glistening capillary wet mud rims!
  let baseGrade = max(0.0'f32, -z + 1.5'f32) * 0.018'f32
  let stepRise = 0.14'f32 * smoothstep(-2.8'f32, -3.7'f32, z) + 0.22'f32 * smoothstep(-6.2'f32, -8.2'f32, z)
  let valley = 0.48'f32 * (1.0'f32 - exp(-(dx * dx) / 1.45'f32)) + 0.24'f32 * smoothstep(1.15'f32, 3.6'f32, abs(dx))
  # Multi-scale natural earth undulation, mud clods, & rocky bank ribs
  let broad = 0.12'f32 * fbm3(p * 0.30'f32, 4, seed = 41'u32) * smoothstep(0.45'f32, 1.4'f32, abs(dx))
  let medium = 0.042'f32 * fbm3(p * 1.25'f32, 3, seed = 97'u32)
  let clods = 0.014'f32 * fbm3(p * 4.8'f32, 2, seed = 131'u32)
  let ridge = 0.055'f32 * (ridged3(p * 0.65'f32, 3, seed = 163'u32) - 0.5'f32) * smoothstep(0.70'f32, 2.2'f32, abs(dx))
  # Hero foreground rainwater puddle basin (z ~ -1.55m, ~1.5m long x 0.95m wide) held cleanly by a mud sill!
  let px1 = x - (trailCenterX(-1.55'f32) + 0.02'f32)
  let pz1 = z + 1.55'f32
  let pWarp1 = 0.24'f32 * fbm3(p * 1.7'f32, 2, seed = 277'u32)
  let puddle1 = -0.175'f32 * exp(-(px1 * px1) / (0.42'f32 + pWarp1 * 0.12'f32) - (pz1 * pz1) / (0.88'f32 + pWarp1 * 0.22'f32))
  let sill1 = 0.075'f32 * exp(-pow((z + 0.20'f32) / 0.42'f32, 2'f32)) * exp(-(dx * dx) / 1.8'f32)
  # Midground reflective creek pool (z ~ -4.85m, leading the eye toward the misty mountains!)
  let px2 = x - (trailCenterX(-4.85'f32) - 0.05'f32)
  let pz2 = z + 4.85'f32
  let puddle2 = -0.195'f32 * exp(-(px2 * px2) / 0.58'f32 - (pz2 * pz2) / 1.25'f32)
  let sill2 = 0.070'f32 * exp(-pow((z + 3.15'f32) / 0.40'f32, 2'f32)) * exp(-(dx * dx) / 1.8'f32)
  # Subtle muddy wheel/foot ruts flanking the trail center
  let rutL = -0.026'f32 * exp(-pow((dx + 0.40'f32) / 0.15'f32, 2'f32)) * smoothstep(-7.2'f32, -0.2'f32, z)
  let rutR = -0.020'f32 * exp(-pow((dx - 0.44'f32) / 0.17'f32, 2'f32)) * smoothstep(-7.2'f32, -0.2'f32, z)
  baseGrade + stepRise + valley + broad + medium + clods + ridge + puddle1 + sill1 + puddle2 + sill2 + rutL + rutR

func trailGrassMask(x, z: float32): float32 =
  ## Keep the central worn mud/cobble/puddle trail open so glistening puddles & submerged stones
  ## read dramatically, while lush wild grass & sedge banks spill organically over both edges!
  let cx = trailCenterX(z)
  let wisp = 0.22'f32 * fbm3(vec3(x * 1.4'f32, 0.0'f32, z * 1.4'f32), 2, seed = 431'u32)
  let distFromTrack = abs(x - cx) + wisp
  smoothstep(0.42'f32, 0.92'f32, distFromTrack)

func trailHardness(x, z: float32): float32 =
  let cx = trailCenterX(z)
  let dx = abs(x - cx)
  let n = fbm3(vec3(x * 0.72'f32, 0.0'f32, z * 0.72'f32), 3, seed = 251'u32) * 0.5'f32 + 0.5'f32
  # Harder slate bedrock along outer banks and occasional rocky ribs; soft loam/silt in the hollow
  let bankRock = smoothstep(0.85'f32, 2.4'f32, dx) * smoothstep(0.38'f32, 0.76'f32, n)
  let ribRock = smoothstep(0.68'f32, 0.88'f32, ridged3(vec3(x * 0.45'f32, 0.0'f32, z * 0.45'f32), 2, seed = 313'u32)) * 0.75'f32
  clamp(max(bankRock, ribRock), 0.0'f32, 0.92'f32)

const
  SunDir = unit(vec3(-0.76'f32, 0.34'f32, -0.55'f32)) # Low 20-deg golden raking backlit morning sun!
  SunEnergy = vec3(9.4'f32, 6.6'f32, 4.1'f32)
  DistantLight = AlpineLight(
    sun: SunDir,
    irradiance: vec3(7.6, 5.4, 3.6),
    sky: vec3(0.45, 0.68, 1.05),
    haze: vec3(0.54, 0.58, 0.62),
    snowline: 680.0'f32,
    extinction: 0.00024'f32,
  )

var distantRange: Massif
let distantLand = addr distantRange
var rangeReady = false

func distantPeaks(x, d: float32): float32 =
  let p = vec3(x, 0.0'f32, d)
  let fold = fbm3(p * 0.0009'f32, 4, seed = 410'u32)
  let xx = x + 140'f32 * fold
  func peak(px, pd, w, h, k: float32): float32 =
    h - sqrt(px * px + w * pd * pd) * k
  let far = max(max(peak(xx + 1650, d - 5600, 1.2, 880, 0.55), peak(xx - 220, d - 4900, 0.85, 960, 0.64)),
                peak(xx - 1900, d - 5200, 1.05, 820, 0.58))
  let mid = max(peak(xx + 850, d - 2800, 0.9, 320, 0.42), peak(xx - 1050, d - 3100, 0.95, 360, 0.45))
  let cracks = ridged3(vec3(xx * 0.0018'f32, fold, d * 0.0016'f32), 6, seed = 54'u32, 2.08'f32, 0.54'f32)
  let rough = fbm3(p * 0.0065'f32, 4, seed = 623'u32)
  max(far, mid) + 120'f32 * fold + (cracks - 0.55'f32) * 210'f32 + rough * 42'f32

proc ensureDistantRange() =
  if not rangeReady:
    distantRange = carveRange(-3600'f32, 900'f32, 28.0'f32, 260, 220, distantPeaks, steps = 3, incision = 0.045'f32)
    rangeReady = true

proc morningSky(eye: Point[World], ray: Direction[World], t: Tick): Vec3 {.gcsafe, raises: [].} =
  ## Crisp post-rain morning sky dome + real ray-traced eroded distant mountain range in valley mist!
  discard t
  let d = ray.rawVec3
  let elev = d[1]
  let sunCos = max(0.0'f32, dot(d, SunDir))
  # Check real ray-traced eroded distant alpine massif first!
  let h = distantLand.probe(eye.rawVec3, d)
  if h.piece >= 0:
    var mtn = distantLand.slopeLight(h, DistantLight)
    # Warm golden morning valley mist veil near horizon
    let lowMist = exp(-max(0.0'f32, elev) * 18.0'f32)
    let mistCol = lerp(vec3(0.58, 0.61, 0.64), vec3(0.95, 0.78, 0.58), pow(sunCos, 2.5'f32))
    return lerp(mtn, mistCol, clamp(lowMist * 0.42'f32, 0.0'f32, 0.65'f32))

  # Sky gradient: cool pale-warm misty horizon -> crisp cerulean zenith
  let horizonCol = vec3(0.68, 0.69, 0.67)
  let zenithCol = vec3(0.14, 0.30, 0.58)
  var sky = lerp(horizonCol, zenithCol, smoothstep(-0.02'f32, 0.48'f32, elev))
  # Warm golden atmospheric scattering around the low morning sun
  let mieWide = pow(sunCos, 6.0'f32) * 0.55'f32
  let mieTight = pow(sunCos, 48.0'f32) * 1.45'f32
  sky = sky + vec3(1.0, 0.72, 0.42) * (mieWide + mieTight)
  # Soft sunlit post-rain morning cloud wisps high above the horizon
  if elev > 0.04'f32:
    let cloudUv = vec3(d[0] / (elev + 0.14'f32) * 0.45'f32, 0.0'f32, d[2] / (elev + 0.14'f32) * 0.45'f32)
    let cN = fbm3(cloudUv, 4, seed = 509'u32) * 0.5'f32 + 0.5'f32
    let cloud = smoothstep(0.46'f32, 0.78'f32, cN) * smoothstep(0.04'f32, 0.22'f32, elev) * (1.0'f32 - smoothstep(0.55'f32, 0.90'f32, elev))
    let cloudCol = lerp(vec3(0.55, 0.58, 0.62), vec3(1.18, 0.98, 0.78), 0.35'f32 + 0.65'f32 * pow(sunCos, 3.0'f32))
    sky = lerp(sky, cloudCol, cloud * 0.62'f32)
  sky

var cachedPatch: GroundPatch
var patchReady = false

proc getGroundPatch*(): GroundPatch =
  if not patchReady:
    cachedPatch = buildGroundPatch(creekTrail(), trailUplift, trailHardness)
    patchReady = true
  cachedPatch

proc setupGroundShot(t: Tick, eye, target: Point[World], fovDeg: float32,
                     focusDist, aperture: float32, bounces = 2): Exposure =
  ensureDistantRange()
  let patch = getGroundPatch()
  result = composeShot(t, eye, target, degrees(fovDeg))
  result.light.illuminate(sunlight(Direction[World](SunDir), SunEnergy, degrees(1.1)), morningSky, bounces)
  result.light.film = fmAgXPunchy
  result.light.exposure = 1.04'f32
  result.light.focus = focusDist
  result.light.aperture = aperture
  result.light.stratifyLens = true
  result.light.bloom = 0.024'f32
  result.light.halation = 0.022'f32
  result.light.grain = 0.006'f32
  result.light.vignette = 0.24'f32
  result.light.extinction = vec3(0.010, 0.011, 0.013)
  result.light.hazeStart = 4.2'f32
  addGroundTerrain(result.art, root(), "creekBank", patch, grassMask = trailGrassMask)

proc groundMacro*(t: Tick, bounces = 2): Exposure =
  ## Low grazing cinema macro (28cm high): looks straight down the open wet muddy track across
  ## the mirror-flat rainwater puddle, submerged wet cobbles, fallen autumn leaves, & backlit grass banks!
  let patch = getGroundPatch()
  let ex = trailCenterX(0.15'f32) + 0.18'f32
  let ez = 0.15'f32
  let eg = sampleGround(patch, ex, ez)
  let tx = trailCenterX(-1.60'f32) + 0.02'f32
  let tz = -1.60'f32
  let tg = sampleGround(patch, tx, tz)
  let eye = worldPoint(ex, eg.height + 0.30'f32, ez)
  let target = worldPoint(tx, tg.height + 0.04'f32, tz)
  let focusDist = length((target - eye).rawVec3)
  setupGroundShot(t, eye, target, fovDeg = 36.0'f32, focusDist = focusDist, aperture = 0.0055'f32, bounces = bounces)

proc groundOverview*(t: Tick, bounces = 2): Exposure =
  ## Elevated trail & creek bank view (1.35m high): shows geomorphological drainage rills,
  ## dual rainwater puddles, cobble bars, mossy banks, and misty morning ridge.
  let patch = getGroundPatch()
  let ex = 0.85'f32
  let ez = 1.75'f32
  let eg = sampleGround(patch, ex, ez)
  let tx = trailCenterX(-3.6'f32)
  let tz = -3.6'f32
  let tg = sampleGround(patch, tx, tz)
  let eye = worldPoint(ex, eg.height + 1.32'f32, ez)
  let target = worldPoint(tx, tg.height + 0.12'f32, tz)
  let focusDist = length((target - eye).rawVec3)
  setupGroundShot(t, eye, target, fovDeg = 38.0'f32, focusDist = focusDist, aperture = 0.0045'f32, bounces = bounces)

when isMainModule:
  film(proc(t: Tick): Exposure = groundMacro(t))
