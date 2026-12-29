## Four lighting and atmosphere presets for the shared sets.
##   Era 1: Outskirts (amber-gold daylight, pale slate sky, moonless star-dense night)
##   Era 2: Clinical Downtown (cool white-blue strips, zero warm amber indoors)
##   Era 3: Deep Space (pitch-black void, distant amber star)
##   Era 4: Stark White Sun (pure-white solar limb, zero amber cast)

import std/math
import sculpt/cinema
import ./materials
export cinema

type
  WorldEra* = enum
    eraOutskirtsMorning
    eraOutskirtsAfternoon
    eraOutskirtsDusk
    eraOutskirtsNight
    eraDowntownClinical
    eraShipBayIndustrial
    eraShipCrossing
    eraStarkWhiteReveal

# ---------------------------------------------------------------------------
# Procedural Environment Skies (all gcsafe, raises:[])
# ---------------------------------------------------------------------------

func starfield*(d: Vec3, densityBoost = 1.0'f32): Vec3 {.gcsafe, raises: [].} =
  ## Star-dense sky with no moon.
  let u = arctan2(d[0], -d[2]) * 95.0'f32
  let v = arcsin(clamp(d[1], -1.0'f32, 1.0'f32)) * 95.0'f32
  let cell = tile(389, int32(floor(u)), int32(floor(v)))
  let dx = (u - floor(u)) - cell.draw(1, 0.18'f32, 0.82'f32)
  let dy = (v - floor(v)) - cell.draw(2, 0.18'f32, 0.82'f32)
  let pt = max(0.0'f32, 1.0'f32 - (dx * dx + dy * dy) * 72.0'f32)
  let mag = ease(0.84'f32, 1.0'f32, cell.draw(0)) * pt * pt * 2.4'f32 * densityBoost
  let tint = if cell.draw(3) > 0.65'f32: vec3(0.88'f32, 0.84'f32, 0.72'f32)
             else: vec3(0.76'f32, 0.84'f32, 0.96'f32)
  tint * mag

func kDwarfSky*(ray: Direction[World], t: Tick, sunDir: Vec3, warmAmt, discGain: float32): Vec3 {.gcsafe, raises: [].} =
  ## Cooler K-dwarf daylight: pale slate sky, amber-gold horizon & glare.
  let d = ray.rawVec3
  let h = max(-0.04'f32, d[1])
  let low = exp(-max(0.0'f32, h) * 11.0'f32)
  let sunCos = clamp(dot(d, sunDir), -1.0'f32, 1.0'f32)
  let sunDist = sqrt(max(0.0'f32, 2.0'f32 - 2.0'f32 * sunCos))
  let glow = exp(-sunDist * 4.8'f32)
  let p = vec3(d[0] * 5.2'f32 + 0.012'f32 * secs(t), h * 17.0'f32 + 0.35'f32 * d[0], 4.13'f32)
  let n = noise3(p) * 0.62'f32 + noise3(p * 2.4'f32) * 0.27'f32 + noise3(p * 5.8'f32) * 0.11'f32
  let cloud = ease(0.45'f32, 0.78'f32, n) * ease(0.02'f32, 0.12'f32, h)
  let slate = vec3(0.195'f32, 0.345'f32, 0.475'f32)
  let milk = vec3(1.12'f32, 0.76'f32, 0.42'f32) * warmAmt
  let base = slate + (milk - slate) * low + vec3(0.86'f32, 0.38'f32, 0.08'f32) * (glow * warmAmt)
  let disc = (exp(-sunDist * 26.0'f32) + ease(0.016'f32, 0.012'f32, sunDist) * discGain) * (1.0'f32 - 0.58'f32 * cloud)
  clampColor(base * (1.0'f32 - 0.55'f32 * cloud) + vec3(0.62'f32, 0.53'f32, 0.48'f32) * cloud +
             vec3(1.85'f32, 0.96'f32, 0.30'f32) * (disc * warmAmt))

func kDwarfMorningSky*(eye: Point[World], ray: Direction[World], t: Tick): Vec3 {.gcsafe, raises: [].} =
  const sunDir = unit(vec3(-0.34'f32, 0.24'f32, -0.91'f32))
  kDwarfSky(ray, t, sunDir, 1.05'f32, 3.2'f32)

func kDwarfAfternoonSky*(eye: Point[World], ray: Direction[World], t: Tick): Vec3 {.gcsafe, raises: [].} =
  const sunDir = unit(vec3(0.42'f32, 0.44'f32, -0.79'f32))
  kDwarfSky(ray, t, sunDir, 0.96'f32, 2.8'f32)

func kDwarfDuskSky*(eye: Point[World], ray: Direction[World], t: Tick): Vec3 {.gcsafe, raises: [].} =
  let d = ray.rawVec3
  let h = max(0.0'f32, d[1])
  let low = exp(-h * 13.0'f32)
  const sunDir = unit(vec3(-0.24'f32, 0.075'f32, -0.96'f32))
  let glow = exp(-length(d - sunDir) * 5.8'f32)
  let n = noise3(vec3(d[0] * 7.5'f32, d[1] * 32.0'f32, d[2] * 3.0'f32 + secs(t) * 0.01'f32))
  let zenith = vec3(0.068'f32, 0.115'f32, 0.185'f32)
  let amber = vec3(0.95'f32, 0.36'f32, 0.085'f32) * (0.62'f32 * low + glow * 1.95'f32) * (0.55'f32 + 0.72'f32 * n)
  let stars = starfield(d, 0.45'f32) * ease(0.18'f32, 0.48'f32, h)
  clampColor(zenith * (1.0'f32 + 0.35'f32 * n) + amber + stars)

func moonlessNightSky*(eye: Point[World], ray: Direction[World], t: Tick): Vec3 {.gcsafe, raises: [].} =
  ## Moonless night sky. Dense stars over deep indigo.
  let d = ray.rawVec3
  let h = max(0.0'f32, d[1])
  let low = exp(-h * 14.0'f32)
  let base = vec3(0.004'f32, 0.008'f32, 0.022'f32) + vec3(0.018'f32, 0.026'f32, 0.044'f32) * low
  let stars = starfield(d, 1.85'f32) * ease(0.01'f32, 0.14'f32, h)
  clampColor(base + stars)

func downtownInteriorSky*(eye: Point[World], ray: Direction[World], t: Tick): Vec3 {.gcsafe, raises: [].} =
  ## Cool clinical ambient bounce for enclosed downtown chambers.
  let d = ray.rawVec3
  let up = clamp(d[1] * 0.5'f32 + 0.5'f32, 0.0'f32, 1.0'f32)
  vec3(0.18'f32, 0.23'f32, 0.29'f32) * (0.65'f32 + 0.55'f32 * up)

func deepSpaceSky*(eye: Point[World], ray: Direction[World], t: Tick): Vec3 {.gcsafe, raises: [].} =
  ## Intergalactic void (Sc. 37): pitch black, dense distant stars, faint receding amber home star astern (+Z).
  let d = ray.rawVec3
  let stars = starfield(d, 1.2'f32)
  # Faint receding amber home star toward +Z (astern)
  const homeDir = unit(vec3(0.12'f32, 0.09'f32, 0.988'f32))
  let dist = length(d - homeDir)
  let ember = vec3(1.6'f32, 0.72'f32, 0.18'f32) * (exp(-dist * 140.0'f32) + 0.25'f32 * exp(-dist * 32.0'f32))
  clampColor(vec3(0.001'f32, 0.0015'f32, 0.0025'f32) + stars + ember)

func starkWhiteSolarSky*(eye: Point[World], ray: Direction[World], t: Tick): Vec3 {.gcsafe, raises: [].} =
  ## Sc. 40-41: Blinding pure WHITE G2V sun limb & crisp black orbital space. ZERO amber cast.
  let d = ray.rawVec3
  let stars = starfield(d, 1.15'f32)
  const limbDir = unit(vec3(-0.38'f32, 0.20'f32, -0.903'f32))
  let dist = length(d - limbDir)
  let corona = exp(-dist * 24.0'f32) * 2.4'f32 + exp(-dist * 8.0'f32) * 0.22'f32
  let disc = ease(0.026'f32, 0.016'f32, dist) * 14.0'f32
  clampColor(vec3(0.001'f32, 0.0015'f32, 0.0025'f32) + stars + StarkSolar * (corona + disc))

# ---------------------------------------------------------------------------
# Studio Lighting Rig Configurators (one call configures a shot cleanly)
# ---------------------------------------------------------------------------

proc applyWorldLight*(s: var Exposure, era: WorldEra, bounces = 2) =
  template L: untyped = s.light
  L.roughnessAttenuation = true
  L.vignette = 0.46'f32
  L.bloom = 0.085'f32
  case era
  of eraOutskirtsMorning:
    let sun = sunlight(worldDirection(-0.34'f32, 0.24'f32, -0.91'f32), vec3(5.6'f32, 3.35'f32, 1.48'f32), degrees(1.1))
    L.illuminate(sun, kDwarfMorningSky, bounces = bounces)
    L.extinction = vec3(0.00038'f32, 0.00046'f32, 0.00054'f32)
    L.hazeStart = 18.0'f32
    L.exposure = 0.88'f32
  of eraOutskirtsAfternoon:
    let sun = sunlight(worldDirection(0.42'f32, 0.44'f32, -0.79'f32), vec3(5.2'f32, 3.15'f32, 1.42'f32), degrees(1.2))
    L.illuminate(sun, kDwarfAfternoonSky, bounces = bounces)
    L.extinction = vec3(0.00034'f32, 0.00042'f32, 0.00050'f32)
    L.hazeStart = 20.0'f32
    L.exposure = 0.90'f32
  of eraOutskirtsDusk:
    let sun = sunlight(worldDirection(-0.24'f32, 0.075'f32, -0.96'f32), vec3(6.1'f32, 2.72'f32, 0.95'f32), degrees(1.3))
    L.illuminate(sun, kDwarfDuskSky, bounces = bounces)
    L.extinction = vec3(0.00045'f32, 0.00058'f32, 0.00072'f32)
    L.hazeStart = 12.0'f32
    L.exposure = 0.96'f32
  of eraOutskirtsNight:
    L.illuminate(default(Sun), moonlessNightSky, bounces = bounces)
    L.extinction = vec3(0.00022'f32, 0.00028'f32, 0.00038'f32)
    L.hazeStart = 15.0'f32
    L.exposure = 1.15'f32
  of eraDowntownClinical:
    # Cool clinical strip-lit facility: zero warm amber interior bounce.
    L.illuminate(default(Sun), downtownInteriorSky, bounces = bounces)
    L.exposure = 0.92'f32
    L.bloom = 0.065'f32
    L.vignette = 0.38'f32
  of eraShipBayIndustrial:
    let highBay = sunlight(worldDirection(0.18'f32, 0.92'f32, 0.34'f32), vec3(2.8'f32, 3.2'f32, 3.7'f32), degrees(8.0))
    L.illuminate(highBay, downtownInteriorSky, bounces = bounces)
    L.extinction = vec3(0.0014'f32, 0.0016'f32, 0.0019'f32)
    L.hazeStart = 8.0'f32
    L.exposure = 0.88'f32
  of eraShipCrossing:
    L.illuminate(default(Sun), deepSpaceSky, bounces = bounces)
    L.exposure = 1.05'f32
    L.bloom = 0.10'f32
    L.vignette = 0.52'f32
  of eraStarkWhiteReveal:
    # Blinding pure WHITE G2V sun (zero amber!) positioned so Atlantic/Europe/Sahara blaze in
    # crisp daylight while the golden sunset terminator sweeps across Egypt/Nile/Arabia into night!
    let g2v = sunlight(worldDirection(-0.96'f32, 0.14'f32, 0.24'f32), StarkSolar * 5.2'f32, degrees(0.55))
    L.illuminate(g2v, starkWhiteSolarSky, bounces = bounces)
    L.exposure = 0.86'f32
    L.bloom = 0.11'f32
    L.vignette = 0.34'f32
