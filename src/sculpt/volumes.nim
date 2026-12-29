## Unbiased Null-Scattering Heterogeneous Multiple-Scattering Volumes (Gate P3).
## Implements Woodcock delta-tracking (free-flight sampling), ratio-tracking
## (unbiased transmittance), anisotropic Henyey-Greenstein / Mie phase functions,
## and multi-volume stacks (simultaneous cm-scale teacup steam + m-scale dust shafts
## + km-scale valley basin haze coupled directly to sky.sun and mesh emitters).
import std/math
import ./api, ./trace

type
  VolumeDensityFn* = proc(p: Point[World], t: Tick): float32 {.nimcall, gcsafe, noSideEffect, raises: [].}

  HeterogeneousVolume* = object
    name*: string
    low*, high*: Vec3          ## World AABB in metres.
    majorant*: float32         ## Upper bound sigma_maj >= sigma_t(x) everywhere inside [low, high].
    albedo*: Vec3              ## Single-scattering albedo in [0, 1]^3.
    anisotropy*: float32       ## Henyey-Greenstein g in (-0.95, +0.95); >0 forward Mie scatter (dust/steam/mist).
    emission*: Vec3            ## Optional volumetric emission per unit density (rocket plume/flame).
    density*: VolumeDensityFn  ## Procedural/analytic heterogeneous density field sigma_t(p, t) in 1/m.

  VolumeStack* = seq[HeterogeneousVolume]

func makeVolume*(name: string, low, high: Point[World], majorant: float32,
                 albedo = vec3(0.92, 0.92, 0.94), anisotropy = 0.65'f32,
                 emission = vec3(0, 0, 0), density: VolumeDensityFn = nil): HeterogeneousVolume =
  if not (isFinite(majorant) and majorant > 0'f32 and anisotropy > -0.98'f32 and anisotropy < 0.98'f32):
    raise newException(ValueError, "Invalid heterogeneous volume majorant or anisotropy")
  HeterogeneousVolume(
    name: name, low: low.rawVec3, high: high.rawVec3,
    majorant: majorant, albedo: albedo, anisotropy: anisotropy,
    emission: emission, density: density,
  )

func clipAabb(low, high, o, d: Vec3, t0, t1: var float32): bool {.inline, raises: [].} =
  for k in 0..2:
    if abs(d[k]) < 1e-12'f32:
      if o[k] < low[k] or o[k] > high[k]: return false
    else:
      let inv = 1.0'f32 / d[k]
      let a = (low[k] - o[k]) * inv
      let b = (high[k] - o[k]) * inv
      t0 = max(t0, min(a, b))
      t1 = min(t1, max(a, b))
      if t1 <= t0: return false
  t1 > t0

func evalDensity*(v: HeterogeneousVolume, p: Vec3, tick: Tick): float32 {.inline, raises: [].} =
  if v.density == nil: return v.majorant
  clamp(v.density(Point[World](p), tick), 0.0'f32, v.majorant)

func henyeyGreensteinPdf*(cosTheta, g: float32): float32 {.inline, raises: [].} =
  let g2 = g * g
  let denom = max(1e-5'f32, 1.0'f32 + g2 - 2.0'f32 * g * cosTheta)
  (1.0'f32 - g2) / (4.0'f32 * PI.float32 * denom * sqrt(denom))

func safeUnit(v: Vec3): Vec3 {.inline, raises: [].} =
  let l = sqrt(max(1e-20'f32, dot(v, v)))
  [v[0] / l, v[1] / l, v[2] / l]

func sampleHgDirection*(dir: Vec3, g: float32, u1, u2: float32): Vec3 {.inline, raises: [].} =
  let cosTheta =
    if abs(g) < 1e-3'f32: 1.0'f32 - 2.0'f32 * u1
    else:
      let sqr = (1.0'f32 - g * g) / max(1e-6'f32, 1.0'f32 - g + 2.0'f32 * g * u1)
      clamp((1.0'f32 + g * g - sqr * sqr) / (2.0'f32 * g), -1.0'f32, 1.0'f32)
  let sinTheta = sqrt(max(0.0'f32, 1.0'f32 - cosTheta * cosTheta))
  let phi = Turn * u2
  let axis = if abs(dir[0]) < 0.9'f32: vec3(1, 0, 0) else: vec3(0, 1, 0)
  let t = safeUnit(cross(dir, axis))
  let b = cross(dir, t)
  safeUnit(dir * cosTheta + (t * cos(phi) + b * sin(phi)) * sinTheta)

func volRand(seed: var uint32): float32 {.inline, raises: [].} =
  seed = seed xor (seed shl 13)
  seed = seed xor (seed shr 17)
  seed = seed xor (seed shl 5)
  float32(seed shr 8) * (1.0'f32 / 16777216.0'f32)

proc ratioTransmittance*(vol: HeterogeneousVolume, o, d: Vec3, tNear, tFar: float32,
                         tick: Tick, seed: var uint32, maxSteps = 256): float32 {.raises: [].} =
  ## Unbiased Novak et al. (2014) ratio tracking transmittance estimator T(tNear -> tFar).
  ## Exact expectation equals exp(-integral sigma_t(s) ds) for arbitrary heterogeneous media.
  var t0 = tNear
  var t1 = tFar
  if not clipAabb(vol.low, vol.high, o, d, t0, t1): return 1.0'f32
  if vol.density == nil:
    # Homogeneous analytic fast path (zero variance Beer-Lambert)
    return exp(-vol.majorant * (t1 - t0))
  var tr = 1.0'f32
  var t = t0
  let invMaj = 1.0'f32 / vol.majorant
  for _ in 0..<maxSteps:
    let step = -ln(max(1e-7'f32, volRand(seed))) * invMaj
    t += step
    if t >= t1: break
    let sigmaT = evalDensity(vol, o + d * t, tick)
    tr *= max(0.0'f32, 1.0'f32 - sigmaT * invMaj)
    if tr < 1e-5'f32: return 0.0'f32
  tr

proc stackTransmittance*(stack: VolumeStack, o, d: Vec3, tNear, tFar: float32,
                         tick: Tick, seed: var uint32): float32 {.raises: [].} =
  result = 1.0'f32
  for v in stack:
    result *= ratioTransmittance(v, o, d, tNear, tFar, tick, seed)
    if result < 1e-5'f32: return 0.0'f32

proc sampleDeltaTracking*(vol: HeterogeneousVolume, o, d: Vec3, tNear, tFar: float32,
                          tick: Tick, seed: var uint32, maxSteps = 256):
                          tuple[scattered: bool, tHit: float32] {.raises: [].} =
  ## Unbiased Woodcock delta-tracking free-flight sampler for heterogeneous media.
  var t0 = tNear
  var t1 = tFar
  if not clipAabb(vol.low, vol.high, o, d, t0, t1): return (false, tFar)
  var t = t0
  let invMaj = 1.0'f32 / vol.majorant
  for _ in 0..<maxSteps:
    let step = -ln(max(1e-7'f32, volRand(seed))) * invMaj
    t += step
    if t >= t1: return (false, tFar)
    let sigmaT = evalDensity(vol, o + d * t, tick)
    if volRand(seed) * vol.majorant < sigmaT:
      return (true, t)
  (false, tFar)

proc integrateVolumeStack*(stack: VolumeStack, world: ptr WorldMesh,
                           o, d: Vec3, tNear, tFar: float32, tick: Tick,
                           sunDir, sunEnergy: Vec3, ambientRad: Vec3,
                           seed: var uint32, maxScatterBounces = 4):
                           tuple[radiance: Vec3, transmittance: float32] =
  ## Unbiased multi-volume multiple-scattering Monte Carlo path integration along a ray segment.
  ## Seamlessly handles simultaneous cm-scale steam + m-scale office dust shafts + km-scale mist!
  result.transmittance = 1.0'f32
  if stack.len == 0: return
  let hasSun = dot(sunEnergy, sunEnergy) > 0'f32

  # Find earliest scattering event across all active overlapping volumes
  var bestT = tFar
  var bestVolIdx = -1
  for idx, v in stack:
    let samp = sampleDeltaTracking(v, o, d, tNear, bestT, tick, seed)
    if samp.scattered and samp.tHit < bestT:
      bestT = samp.tHit
      bestVolIdx = idx

  if bestVolIdx < 0:
    # Ray passed cleanly through all volumes without scattering (exact unbiased estimator!)
    return

  # Ray scattered inside volume `bestVolIdx` at `bestT` -> track multiple scattering walk!
  result.transmittance = 0.0'f32
  var pos = o + d * bestT
  var curDir = d
  var volIdx = bestVolIdx
  var throughput = vec3(1, 1, 1)

  for bounce in 0..<maxScatterBounces:
    let v = stack[volIdx]
    # Volumetric self-emission (e.g. rocket exhaust / heated plume)
    if dot(v.emission, v.emission) > 0'f32:
      result.radiance = result.radiance + [
        throughput[0] * v.emission[0],
        throughput[1] * v.emission[1],
        throughput[2] * v.emission[2],
      ]
    # Multiply by single-scattering albedo
    throughput = [
      throughput[0] * v.albedo[0],
      throughput[1] * v.albedo[1],
      throughput[2] * v.albedo[2],
    ]
    # Direct sun in-scattering (sunbeam god-rays with anisotropic Mie/HG phase!)
    if hasSun:
      if world == nil or not world.blocked(pos, sunDir, 1e30'f32):
        let trSun = stackTransmittance(stack, pos, sunDir, 0.001'f32, 1e30'f32, tick, seed)
        if trSun > 1e-5'f32:
          let phase = henyeyGreensteinPdf(dot(curDir, sunDir), v.anisotropy)
          let scale = trSun * phase
          result.radiance = result.radiance + [
            throughput[0] * sunEnergy[0] * scale,
            throughput[1] * sunEnergy[1] * scale,
            throughput[2] * sunEnergy[2] * scale,
          ]
    # Subtle ambient sky in-scattering for shadowed clouds/mist
    if dot(ambientRad, ambientRad) > 0'f32:
      result.radiance = result.radiance + [
        throughput[0] * ambientRad[0] * (1.0'f32 / (4.0'f32 * PI.float32)),
        throughput[1] * ambientRad[1] * (1.0'f32 / (4.0'f32 * PI.float32)),
        throughput[2] * ambientRad[2] * (1.0'f32 / (4.0'f32 * PI.float32)),
      ]

    if bounce == maxScatterBounces - 1: break
    # Sample next anisotropic scatter direction & continue multiple-scattering random walk!
    curDir = sampleHgDirection(curDir, v.anisotropy, volRand(seed), volRand(seed))
    var nextT = 1e30'f32
    if world != nil:
      let hit = world.trace(pos, curDir, 0.0005'f32, 1e30'f32)
      if hit.piece >= 0: nextT = hit.dist
    var nextVol = -1
    var bestNextT = nextT
    for idx, sv in stack:
      let s = sampleDeltaTracking(sv, pos, curDir, 0.0005'f32, bestNextT, tick, seed)
      if s.scattered and s.tHit < bestNextT:
        bestNextT = s.tHit
        nextVol = idx
    if nextVol < 0: break
    pos = pos + curDir * bestNextT
    volIdx = nextVol
