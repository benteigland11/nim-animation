## Sky and distance that outdoor scenes get without asking for them.
##
## A sky with one smooth fade from top to bottom, and far things as crisp as near
## ones, both say "computer graphics". `OpenAir` sits on top of whatever sky a
## scene has. It adds clouds lit by the scene's own sun, and haze that thins with
## height and fades far things into the horizon behind them.
##
## `SceneStage` and `composeScene` fill it in from the climate's `clouds` and
## `visibility`. Skies that already have clouds are left alone (`isBlankSky`).
import std/math
import ./[api, surface]
from ../../cg/modeling_height_haze_nim/src/height_haze_lib import columnLength

type
  SkyDome* = proc(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].}
  OpenAir* = object
    ## All zero does nothing.
    cover*: float32       ## Cloud cover, 0 clear to 1 overcast.
    sunDir*: Vec3         ## Unit direction toward the sun.
    sunColor*: Vec3       ## The sun's irradiance, as in `EnvClimate.sunColor`.
    wind*: Vec3           ## Metres per second. Clouds drift with it.
    fade*: bool           ## Use `horizon` and `zenith` in place of the scene's sky function.
    horizon*, zenith*: Vec3
    haze*: Vec3           ## Extinction per metre at eye height.
    hazeHeight*: float32  ## Rise in metres that thins haze by e. Zero turns this haze off.

const
  cloudBase = 1100'f32    ## Metres above the lens, for drift and parallax.
  farSight* = 9000'f32    ## Camera far limit in metres for a scene with open air.
  clearRange = 3.912'f32  ## Optical depth at which a dark object fades to 2 percent contrast.

func active*(a: OpenAir): bool = a.cover > 0 or a.fade
func hazy*(a: OpenAir): bool = a.hazeHeight > 0 and a.haze != default(Vec3)

func hazeFor*(visibility: float32): Vec3 =
  ## Extinction for a visual range in metres. Blue light scatters most.
  if not (visibility > 0): return default(Vec3)
  vec3(0.78, 1.0, 1.34) * (clearRange / visibility)

func fadeSky(horizon, zenith, d: Vec3): Vec3 =
  let h = max(0'f32, d[1])
  lerp(zenith, horizon, exp(-h * 6.5'f32))

func cloudy*(a: OpenAir; sky: Vec3; eye: Point[World]; d: Vec3; tick: Tick): Vec3 {.raises: [].} =
  ## Lay clouds over the sky radiance `sky` seen along `d`.
  let h = d[1]
  if a.cover <= 0 or h <= 0.012'f32: return sky
  let seconds = float32(float64(int64(tick)) / 48000)
  let shift = (vec3(eye.rawVec3[0], 0, eye.rawVec3[2]) - vec3(a.wind[0], 0, a.wind[2]) * seconds) * (1 / cloudBase)
  # The layer flattens toward the horizon, so banks close up there.
  let flat = vec3(d[0], 0, d[2]) * (1 / (h + 0.13'f32)) + shift
  let p = vec3(flat[0] * 1.15'f32, 0.31'f32, flat[2] * 1.55'f32)
  let body = fbm3(p, 5, 38'u32)
  let edge = 0.62'f32 - 1.05'f32 * a.cover
  let bank = smoothstep(edge - 0.16'f32, edge + 0.20'f32, body + 0.16'f32) * smoothstep(0.012'f32, 0.13'f32, h)
  if bank <= 0: return sky
  # Density a step nearer the sun shades this point.
  let level = max(1e-3'f32, sqrt(a.sunDir[0] * a.sunDir[0] + a.sunDir[2] * a.sunDir[2]))
  let toward = vec3(a.sunDir[0], 0, a.sunDir[2]) * (0.16'f32 / level)
  let screen = fbm3(p + toward, 3, 38'u32)
  let deep = smoothstep(edge, edge + 0.55'f32, body + 0.16'f32)
  let lit = clamp(0.62'f32 - 1.5'f32 * (screen - body) - 0.55'f32 * deep, 0.06'f32, 1.15'f32)
  let near = max(0'f32, dot(d, a.sunDir))
  let rim = (1 - bank) * (0.6'f32 * pow(near, 5'f32) + 2.2'f32 * pow(near, 40'f32))
  let grey = (sky + vec3(1, 1, 1) * (0.2126'f32 * sky[0] + 0.7152'f32 * sky[1] + 0.0722'f32 * sky[2])) * 0.5'f32
  let above = max(0'f32, a.sunDir[1])
  # Cloud is white. High up, sunlight has lost less blue than at the ground.
  let sunLuma = 0.2126'f32 * a.sunColor[0] + 0.7152'f32 * a.sunColor[1] + 0.0722'f32 * a.sunColor[2]
  let sunlit = lerp(a.sunColor, vec3(sunLuma, sunLuma, sunLuma), 0.55'f32)
  let cloud = grey * (0.70'f32 - 0.26'f32 * deep) + sunlit * (sqrt(above) * 0.15'f32) * (lit + rim)
  lerp(sky, cloud, bank * (0.80'f32 + 0.18'f32 * deep))

func cloudLanes*(a: OpenAir; eye: Point[World]; tick: Tick): array[3, Vec4] =
  ## `cloudy` for the GPU: sun direction and cover, sunlight on cloud, then drift.
  ## The shader copy is `cloudsOver` in gpu_trace.nim. Change both together.
  let seconds = float32(float64(int64(tick)) / 48000)
  let shift = (vec3(eye.rawVec3[0], 0, eye.rawVec3[2]) - vec3(a.wind[0], 0, a.wind[2]) * seconds) * (1 / cloudBase)
  let luma = 0.2126'f32 * a.sunColor[0] + 0.7152'f32 * a.sunColor[1] + 0.0722'f32 * a.sunColor[2]
  let sunlit = lerp(a.sunColor, vec3(luma, luma, luma), 0.55'f32) * (sqrt(max(0'f32, a.sunDir[1])) * 0.15'f32)
  [[a.sunDir[0], a.sunDir[1], a.sunDir[2], a.cover], [sunlit[0], sunlit[1], sunlit[2], 0'f32],
   [shift[0], shift[2], 0'f32, 0'f32]]

proc skyThrough*(a: OpenAir; dome: SkyDome; eye: Point[World]; ray: Direction[World]; tick: Tick): Vec3 {.gcsafe, raises: [].} =
  ## The sky a ray meets, with clouds.
  let d = ray.rawVec3
  let base = if a.fade or dome == nil: fadeSky(a.horizon, a.zenith, d) else: dome(eye, ray, tick)
  if a.cover > 0: a.cloudy(base, eye, d, tick) else: base

proc horizonAir*(a: OpenAir; dome: SkyDome; eye: Point[World]; across: Vec3; tick: Tick): Vec3 {.gcsafe.} =
  ## The colour distance fades into, looking along the level unit vector `across`.
  let low = unit(across + vec3(0, 0.02, 0))
  if a.fade or dome == nil: fadeSky(a.horizon, a.zenith, low) else: dome(eye, Direction[World](low), tick)

proc veil*(a: OpenAir; dome: SkyDome; eye: Point[World]; d: Vec3;
           distance, start: float32; tick: Tick): tuple[air, clear: Vec3] {.gcsafe.} =
  ## The air between `eye` and a point `distance` along unit `d`: the light it
  ## adds, and the share of the light behind it that comes through.
  result.clear = vec3(1, 1, 1)
  let path = max(0'f32, distance - start)
  if path <= 0: return
  let depth = columnLength(path, 0, d[1] * distance, a.hazeHeight)
  var low = vec3(d[0], 0, d[2])
  let across = length(low)
  if across < 1e-4'f32: return
  let air = a.horizonAir(dome, eye, low * (1 / across), tick)
  for k in 0..2:
    result.clear[k] = exp(-a.haze[k] * depth)
    result.air[k] = air[k] * (1 - result.clear[k])

proc hazed*(a: OpenAir; surface: Vec3; dome: SkyDome; eye: Point[World]; d: Vec3;
            distance, start: float32; tick: Tick): Vec3 {.gcsafe.} =
  ## Fade a surface into the horizon behind it. `distance` is along unit `d`.
  let v = a.veil(dome, eye, d, distance, start, tick)
  for k in 0..2: result[k] = v.air[k] + surface[k] * v.clear[k]

proc isBlankSky*(dome: SkyDome; tick = Tick(0)): bool =
  ## True when brightness changes only slowly around the sky, as in a plain fade.
  if dome == nil: return true
  const steps = 48
  for height in [0.20'f32, 0.42'f32, 0.70'f32]:
    var ring: array[steps, float32]
    let across = sqrt(1 - height * height)
    for i in 0..<steps:
      let turn = Turn * i.float32 / steps
      let c = dome(worldPoint(0, 1.5, 0), Direction[World](vec3(across * sin(turn), height, across * cos(turn))), tick)
      ring[i] = 0.2126'f32 * c[0] + 0.7152'f32 * c[1] + 0.0722'f32 * c[2]
    for i in 0..<steps:
      let smooth = (ring[(i + steps - 1) mod steps] + ring[(i + 1) mod steps]) * 0.5'f32
      # A sun's glow bends the ring once. Clouds bend it everywhere.
      if abs(ring[i] - smooth) > 0.035'f32 * max(1e-5'f32, ring[i]): return false
  true

proc airOver*(dome: SkyDome; sunDir, sunColor: Vec3; horizon = vec3(0, 0, 0); zenith = vec3(0, 0, 0);
              wind = vec3(0, 0, 0); clouds = 0.36'f32; extinction = vec3(0, 0, 0);
              visibility = 3200'f32): OpenAir =
  ## The air every way of building a scene shares. A nil `dome` uses `horizon` and
  ## `zenith`. A sky with its own clouds keeps them. Your own `extinction` wins
  ## over `visibility`.
  result.fade = dome == nil
  result.horizon = horizon
  result.zenith = zenith
  result.sunDir = unit(sunDir)
  result.sunColor = sunColor
  result.wind = wind
  if dome.isBlankSky: result.cover = clouds
  result.haze = if extinction == default(Vec3): hazeFor(visibility) else: extinction
  result.hazeHeight = if result.haze == default(Vec3): 0'f32 else: 260'f32
