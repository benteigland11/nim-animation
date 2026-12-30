## Progressive-Disclosure Scene Composer (`sculpt/compose`).
##
## Import: `import sculpt/compose` (re-exports `palette`, `scene_stage`, `grounded_rig`,
## `vehicle_shell`, `morph_plan`, `stagecast`, `fracture_vfx`, `cinematic`, `finishbatch`,
## `airflow`, `sparks`, `math except sec`).
## Helpers: `secs(s)`/`sec(s)` -> `Tick`, `pt(x,y,z)`, `vec(x,y,z)`, `yawDeg(d)`/`pitchDeg(d)`/`rollDeg(d)` -> `Pose`,
## `degRad(d)` -> `Radians`, `defaultActor(name, outfit, build, skinTone)`, plus Breakwater `palette` finishes.
##
## Grammar (`composeScene("name"):`):
## - `look <SceneLook | EnvClimate> [, sky = <envFn>] [, faceLight = 0..1]` (dark faces are lit by default, 0 keeps a silhouette)
## - `set:` (`room <spec> [...]`, `world <WorldEnvironment> [...]`, `ground <heightFn>`, `yard|floor [...]`, `anchor ...`)
## - `hero:` (`transformer ...`, `rigid ...`, `vessel "<name>" [, at = (x,y,z), ...] | vessel <spec>, <poseAt>, ...`, `fracture ...`)
## - `actors:` (or `` `cast`: ``; `cast` is a Nim keyword): `actor <name>, at, facing, outfit, build, skinTone = 0..1, face = woman|man`
##   (`still = true` for a statue or a body: others shift their weight, blink and look about by themselves), `walk`, `grab`, `lookAt`, `say`
## - `fx:` (`entropy <r>`, `opticalPrint`, `opticalLens`, `volume`, `caustic`, `burst`, `overrideFinish`)
## - `cameras:` (`cut <name>, at = <tick>, eye = (x,y,z)|Point|Track, aim = ..., mm = 35, fstop = 4.0`; aimed at a head it focuses on the eyes, `focus = <metres>` sets it by hand)
## - Escape hatches: `overrideFinish`, `anchor`, `channel`, `layer:` (`ex`, `ctx`), `raw:` (`scene`, `stage`)
##
## Quick example:
##   import sculpt/compose
##   let sc = composeScene("cafe_shot"):
##     look lookGoldenHourSalon()
##     set:
##       yard size = 16.0
##     hero:
##       vessel "mug", at = (0.8, 0.78, 0.0)
##     actors:
##       actor "maya", at = (0.0, 0.0, 1.2), facing = (0.0, 0.0, 0.0), outfit = ofBarista
##       walk "maya", to = (0.8, 0.0, 0.4), fromSec = 0.0, toSec = 1.6
##       grab "maya", prop = "mug", atSec = 1.6
##       say "maya", "Fresh pour.", atSec = 0.3, duration = 1.2
##     cameras:
##       cut "wide", at = secs(0.0), eye = (2.4, 1.4, 2.8), aim = (0.4, 1.0, 0.4), mm = 35, fstop = 4.0
import std/[algorithm, json, macros, math, os, osproc, strutils, tables]
import ./[palette, scene_stage, grounded_rig, vehicle_shell, morph_plan, fracture_vfx,
          stagecast, livedin, realism, surface, buildings, saltflat, finishbatch, airflow, sparks,
          cue_sheet]
from ./story import Story, at, ending, amount, frameAt, frameCount, reviewFrames, lightAt,
                    relight, storyTick, start, stop, duration
from ./speech import Phone, speechTrack, SpeechTrack
from ./denoise import cinematic

export palette, grounded_rig, vehicle_shell, morph_plan, cinematic
export finishbatch, airflow, sparks, cue_sheet
export Story, at, ending, amount, frameAt, frameCount, reviewFrames, lightAt, relight, storyTick
export scene_stage except Vec3f
export stagecast except Vec3f
export buildings, saltflat
export livedin.neighbours, livedin.fieldStone, livedin.openCountry, livedin.putCountry, livedin.Country, livedin.unseenRoom, livedin.skyPane
export math except sec
export fracture_vfx except FacePosX, FaceNegX, FacePosY, FaceNegY, FacePosZ, FaceNegZ, Vec3f

when defined(sculptDevelopment) and defined(animWithGl):
  import ./finalrender
  import ../clock/api as clock
  import ../output/api as writer
  export finalrender

# Non-colliding aliases for fracture shard face indices (0..5) alongside `sg.FaceDir`.
const
  shardFacePosX* = fracture_vfx.FacePosX
  shardFaceNegX* = fracture_vfx.FaceNegX
  shardFacePosY* = fracture_vfx.FacePosY
  shardFaceNegY* = fracture_vfx.FaceNegY
  shardFacePosZ* = fracture_vfx.FacePosZ
  shardFaceNegZ* = fracture_vfx.FaceNegZ

# ---------------------------------------------------------------------------
# 1. Natural Unit & Geometry Helpers
# ---------------------------------------------------------------------------

func sec*(s: float32): Tick {.inline.} =
  ## Convert seconds to 48 kHz scene clock `Tick`.
  if not isFinite(s) or s < 0'f32:
    raise newException(ValueError, "sec() requires finite nonnegative seconds")
  Tick(int64(round(float64(s) * 48000.0)))

func secs*(s: float32): Tick {.inline.} =
  ## Convert seconds to 48 kHz scene clock `Tick` (never collides with `std/math.sec`).
  sec(s)

func secs*(s: float64): Tick {.inline.} =
  ## Convert `float64` seconds to 48 kHz scene clock `Tick` (never collides with `std/math.sec`).
  if not isFinite(s) or s < 0.0:
    raise newException(ValueError, "secs() requires finite nonnegative seconds")
  Tick(int64(round(s * 48000.0)))

func pt*(x, y, z: float32): Point[World] {.inline.} =
  ## Construct a world-space point in metres.
  worldPoint(x, y, z)

func vec*(x, y, z: float32): Vec3 {.inline.} =
  ## Construct a 3D vector (`Vec3`).
  vec3(x, y, z)

func deg*(d: float32): float32 {.inline.} =
  ## Convert degrees to radians (`float32`). Prefer `degRad`, `yawDeg`, `pitchDeg`, `rollDeg`.
  degToRad(d)

func degRad*(d: float32): Radians {.inline.} =
  ## Convert degrees directly to typed `Radians` (for `yaw`, `pitch`, `roll`).
  radians(degToRad(d))

func yawDeg*(d: float32): Pose {.inline.} =
  ## Rotation about local +Y by `d` degrees.
  yaw(radians(degToRad(d)))

func pitchDeg*(d: float32): Pose {.inline.} =
  ## Rotation about local +X by `d` degrees.
  pitch(radians(degToRad(d)))

func rollDeg*(d: float32): Pose {.inline.} =
  ## Rotation about local +Z by `d` degrees.
  roll(radians(degToRad(d)))

proc toComposeWorldPoint*(p: Point[World]): Point[World] {.inline.} = p
proc toComposeWorldPoint*(v: Vec3): Point[World] {.inline.} = worldPoint(v[0], v[1], v[2])
proc toComposeWorldPoint*(t: (float32, float32, float32)): Point[World] {.inline.} =
  worldPoint(t[0], t[1], t[2])

proc toComposePointTrack*(p: Point[World]): PointTrack {.inline.} = toPointTrack(p)
proc toComposePointTrack*(fn: PointTrack): PointTrack {.inline.} = toPointTrack(fn)
proc toComposePointTrack*(v: Vec3): PointTrack {.inline.} =
  toPointTrack(worldPoint(v[0], v[1], v[2]))
proc toComposePointTrack*(t: (float32, float32, float32)): PointTrack {.inline.} =
  toPointTrack(worldPoint(t[0], t[1], t[2]))

proc toComposeVec3*(v: Vec3): Vec3 {.inline.} = v
proc toComposeVec3*(p: Point[World]): Vec3 {.inline.} = p.rawVec3
proc toComposeVec3*(t: (float32, float32, float32)): Vec3 {.inline.} =
  vec3(t[0], t[1], t[2])

# ---------------------------------------------------------------------------
# 2. Named Lighting Look & Environment Presets (`SceneLook`)
# ---------------------------------------------------------------------------

type
  SceneLook* = object
    name*: string
    climate*: EnvClimate
    sky*: Environment
    hasPrintStock*: bool
    printGrade*: PrintStock

proc goldenHourSalonSky(eye: Point[World], ray: Direction[World], t: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  discard eye; discard t
  let y = pow(clamp(ray.rawVec3[1], 0'f32, 1'f32), 0.52'f32)
  when defined(sculptPristine): lerp(vec3(1.15, 0.78, 0.48), vec3(0.22, 0.34, 0.62), y)
  else: lerp(vec3(2.1, 2.0, 1.95), vec3(0.75, 1.15, 1.95), y)  # Cool fill against a warm sun.

proc industrialYardSky(eye: Point[World], ray: Direction[World], t: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  discard eye; discard t
  let up = clamp(ray.rawVec3[1], 0'f32, 1'f32)
  when defined(sculptPristine): lerp(vec3(0.76, 0.62, 0.48), vec3(0.18, 0.28, 0.46), pow(up, 0.55'f32))
  else: lerp(vec3(0.15, 0.27, 0.50), vec3(0.76, 0.64, 0.52), exp(-6.5'f32 * up))  # Warm only near the horizon.

proc nightPortSky(eye: Point[World], ray: Direction[World], t: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  discard eye; discard t
  let y = pow(clamp(ray.rawVec3[1], 0'f32, 1'f32), 0.48'f32)
  lerp(vec3(0.14, 0.20, 0.32), vec3(0.015, 0.030, 0.072), y)

proc desertDuskSky(eye: Point[World], ray: Direction[World], t: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  discard eye; discard t
  let y = pow(clamp(ray.rawVec3[1], 0'f32, 1'f32), 0.50'f32)
  lerp(vec3(0.95, 0.48, 0.24), vec3(0.09, 0.12, 0.26), y)

proc overcastStudioSky(eye: Point[World], ray: Direction[World], t: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  discard eye; discard t
  let y = pow(clamp(ray.rawVec3[1], 0'f32, 1'f32), 0.60'f32)
  lerp(vec3(0.70, 0.72, 0.75), vec3(0.46, 0.50, 0.56), y)

proc lookGoldenHourSalon*(windowSide = wsLeft): SceneLook =
  ## Warm golden-hour architectural interior look with sun streaming through `windowSide`.
  SceneLook(
    name: "golden_hour_salon",
    climate: cinemaLookClimate(clGoldenHourAtelier, windowSide),
    sky: goldenHourSalonSky,
    hasPrintStock: true,
    printGrade: printStock(streak = 0.10'f32, span = 0.035'f32, contrast = 1.02'f32),
  )

proc lookIndustrialYard*(sunAzimuthDeg = 42'f32, sunElevDeg = 18'f32): SceneLook =
  ## Crisp raking golden-afternoon industrial yard lighting with warm haze and cool zenith fill.
  var cl = defaultEnvClimate()
  cl.sunDir = sunFromAngles(sunAzimuthDeg, sunElevDeg)
  cl.sunColor = vec3(12.2, 8.8, 5.8)
  cl.sunDiameterDeg = 1.6'f32
  cl.sunKelvin = 4500'f32
  cl.skyHorizon = vec3(0.76, 0.62, 0.48)
  cl.skyZenith = vec3(0.18, 0.28, 0.46)
  cl.bounces = 3
  cl.exposure = 1.05'f32
  cl.bloom = 0.028'f32
  cl.halation = 0.018'f32
  cl.grain = 0.004'f32
  cl.vignette = 0.18'f32
  cl.contactRange = 0.45'f32
  cl.entropyRadius = 0.08'f32
  SceneLook(
    name: "industrial_yard",
    climate: checkedClimate(cl),
    sky: industrialYardSky,
    hasPrintStock: true,
    printGrade: printStock(streak = 0.14'f32, span = 0.04'f32, contrast = 1.03'f32),
  )

proc lookDaylight*(ahead = vec3(0, 0, -1)): SceneLook =
  ## Clear daytime with a side light for a lens facing `ahead`. A scene without a
  ## look gets this, turned to its first shot.
  SceneLook(name: "daylight", climate: checkedClimate(daylightClimate(ahead)))

proc lookSaltFlat*(sunAzimuthDeg = -62'f32, sunElevDeg = 50'f32): SceneLook =
  ## Hard high sun on white salt, exposed for the white, so the sky goes deep blue
  ## as it does in photographs. The air is dry and far hills stay in sight.
  var cl = daylightClimate()
  cl.sunDir = sunFromAngles(sunAzimuthDeg, sunElevDeg)
  cl.sunColor = vec3(11.4, 10.5, 9.3)
  cl.sunKelvin = 5500
  cl.sunDiameterDeg = 0.53
  cl.skyHorizon = vec3(1.02, 1.16, 1.30)
  cl.skyZenith = vec3(0.16, 0.34, 0.74)
  cl.exposure = 0.50
  cl.clouds = 0.40
  cl.visibility = 42000
  cl.bloom = 0.02
  SceneLook(name: "salt_flat", climate: checkedClimate(cl))

proc lookDesertGold*(sunAzimuthDeg = 78'f32, sunElevDeg = 16'f32): SceneLook =
  ## Low gold sun across sand or red rock, with cool blue in the shadows. Set the
  ## azimuth so the light crosses the shot, or ridges lose their dark side.
  var cl = daylightClimate()
  cl.sunDir = sunFromAngles(sunAzimuthDeg, sunElevDeg)
  cl.sunColor = vec3(12.6, 8.2, 4.6)
  cl.sunKelvin = 4100
  cl.sunDiameterDeg = 0.53
  cl.skyHorizon = vec3(1.02, 0.86, 0.68)
  cl.skyZenith = vec3(0.17, 0.29, 0.52)
  cl.exposure = 0.80
  cl.clouds = 0.22
  cl.visibility = 16000
  cl.bloom = 0.03
  SceneLook(name: "desert_gold", climate: checkedClimate(cl))

proc lookSunBlades*(sunAzimuthDeg = 176'f32, sunElevDeg = 66'f32): SceneLook =
  ## High sun into a deep slot of red rock. Light bounces from wall to wall and
  ## turns from gold to plum on its way down. Give `canyon` this look's sun, so its
  ## `blades` line up. The eye has opened up for the shade, so sunlit rock burns out.
  var cl = daylightClimate()
  cl.sunDir = sunFromAngles(sunAzimuthDeg, sunElevDeg)
  cl.sunColor = vec3(12.4, 10.6, 8.2)
  cl.sunKelvin = 5200
  cl.sunDiameterDeg = 0.53
  cl.skyHorizon = vec3(0.98, 1.00, 1.02)
  cl.skyZenith = vec3(0.17, 0.33, 0.68)
  cl.bounces = 6
  cl.exposure = 3.4
  cl.clouds = 0.12
  cl.visibility = 24000
  cl.bloom = 0.05
  SceneLook(name: "sun_blades", climate: checkedClimate(cl))

proc lookDustStorm*(visibility = 130'f32, gloom = 0'f32): SceneLook =
  ## The sun lost behind a brown wall of dust. Everything fades within `visibility`
  ## metres, so build sets in layers: near, twenty metres, sixty, gone. Raise `gloom`
  ## to 1 when headlights and lightning should carry the shot. `stormAir`, `headlight`
  ## and `lightning` in `sculpt/duststorm` fill the air.
  if not (visibility in 10'f32..5000'f32 and gloom in 0'f32..1'f32):
    raise newException(ValueError, "A dust storm needs 10 to 5000 metres of visibility and gloom in 0..1")
  var cl = daylightClimate()
  let day = 1'f32 - 0.80'f32 * gloom
  cl.sunDir = sunFromAngles(150, 40)
  cl.sunColor = vec3(0.95, 0.52, 0.24) * day
  cl.sunKelvin = 3000
  cl.sunDiameterDeg = 24
  cl.skyHorizon = vec3(0.225, 0.146, 0.090) * day
  cl.skyZenith = vec3(0.300, 0.200, 0.128) * day
  # Dust grains are coarser than the wavelengths, so they dim all colours nearly alike.
  cl.extinction = vec3(0.92, 1.0, 1.12) * (3.912'f32 / visibility)
  cl.visibility = visibility
  cl.exposure = 0.80'f32 + 0.75'f32 * gloom
  cl.clouds = 0
  cl.bloom = 0.10
  SceneLook(name: "dust_storm", climate: checkedClimate(cl))

proc lookDesertNight*(moonAzimuthDeg = 60'f32, moonElevDeg = 38'f32): SceneLook =
  ## Moonlight on open ground, dim and blue, with room for headlights and lamps to be
  ## the brightest things in the shot. Hang `starDome` from `sculpt/stars` over it.
  var cl = daylightClimate()
  cl.sunDir = sunFromAngles(moonAzimuthDeg, moonElevDeg)
  cl.sunColor = vec3(0.30, 0.40, 0.60)
  cl.sunKelvin = 8200
  cl.sunDiameterDeg = 0.53
  cl.skyHorizon = vec3(0.040, 0.055, 0.092)
  cl.skyZenith = vec3(0.007, 0.012, 0.028)
  cl.exposure = 1.15
  cl.clouds = 0
  cl.visibility = 30000
  cl.bloom = 0.09
  SceneLook(name: "desert_night", climate: checkedClimate(cl))

proc lookFirstLight*(sunAzimuthDeg = 120'f32, sunElevDeg = 2.5'f32): SceneLook =
  ## The minutes round sunrise: a rose edge to a deep blue sky, soft blue shade and a
  ## first thin sun, still weaker than a floodlight. Raise the elevation for more sun.
  var cl = daylightClimate()
  let up = smoothstep(-1'f32, 9'f32, sunElevDeg)
  cl.sunDir = sunFromAngles(sunAzimuthDeg, max(0.6'f32, sunElevDeg))
  cl.sunColor = vec3(9.5, 4.6, 2.0) * (up * (0.30'f32 + 0.70'f32 * up))
  cl.sunKelvin = 2700
  cl.sunDiameterDeg = 0.53
  cl.skyHorizon = lerp(vec3(0.42, 0.27, 0.25), vec3(0.95, 0.62, 0.42), up)
  cl.skyZenith = lerp(vec3(0.045, 0.075, 0.175), vec3(0.13, 0.20, 0.38), up)
  cl.exposure = 1.15'f32 - 0.25'f32 * up
  cl.clouds = 0.26
  cl.visibility = 14000
  cl.bloom = 0.07
  SceneLook(name: "first_light", climate: checkedClimate(cl))

proc lookNightPort*(): SceneLook =
  ## High-contrast moonlit blue-cyan industrial waterfront look for glowing practicals and wet steel.
  var cl = defaultEnvClimate()
  cl.sunDir = sunFromAngles(-55'f32, 24'f32)
  cl.sunColor = vec3(2.4, 3.8, 6.8)
  cl.sunDiameterDeg = 2.6'f32
  cl.sunKelvin = 7800'f32
  cl.skyHorizon = vec3(0.14, 0.20, 0.32)
  cl.skyZenith = vec3(0.015, 0.030, 0.072)
  cl.ambient = vec3(0.010, 0.014, 0.024)
  cl.bounces = 3
  cl.exposure = 1.08'f32
  cl.bloom = 0.055'f32
  cl.halation = 0.042'f32
  cl.grain = 0.006'f32
  cl.vignette = 0.30'f32
  when defined(sculptPristine): cl.extinction = vec3(0.010, 0.012, 0.016)
  else: cl.extinction = vec3(0.0016, 0.0020, 0.0027)
  cl.hazeStart = 2.0'f32
  cl.contactRange = 0.50'f32
  SceneLook(
    name: "night_port",
    climate: checkedClimate(cl),
    sky: nightPortSky,
    hasPrintStock: true,
    printGrade: printStock(streak = 0.22'f32, span = 0.05'f32, contrast = 1.04'f32),
  )

proc lookDesertDusk*(): SceneLook =
  ## Low terracotta desert sunset with long shadows, warm atmospheric dust, and deep twilight zenith.
  var cl = defaultEnvClimate()
  cl.sunDir = sunFromAngles(112'f32, 11'f32)
  when defined(sculptPristine): cl.sunColor = vec3(22.0, 10.5, 4.2)
  else: cl.sunColor = vec3(18.5, 11.2, 6.2)
  cl.sunDiameterDeg = 2.1'f32
  cl.sunKelvin = 3300'f32
  cl.skyHorizon = vec3(0.95, 0.48, 0.24)
  cl.skyZenith = vec3(0.09, 0.12, 0.26)
  cl.ambient = vec3(0.014, 0.011, 0.015)
  cl.bounces = 3
  cl.exposure = 0.96'f32
  cl.bloom = 0.048'f32
  cl.halation = 0.038'f32
  cl.grain = 0.005'f32
  cl.vignette = 0.26'f32
  when defined(sculptPristine): cl.extinction = vec3(0.014, 0.010, 0.007)
  else: cl.extinction = vec3(0.0026, 0.0023, 0.0020)
  cl.hazeStart = 2.5'f32
  cl.contactRange = 0.45'f32
  SceneLook(
    name: "desert_dusk",
    climate: checkedClimate(cl),
    sky: desertDuskSky,
    hasPrintStock: true,
    printGrade: printStock(streak = 0.16'f32, span = 0.04'f32, contrast = 1.03'f32),
  )

proc lookOvercastStudio*(): SceneLook =
  ## Clean neutral studio/overcast cyclorama look for asset inspection and balanced tonal separation.
  var cl = cinemaLookClimate(clOvercastGallery, wsLeft)
  cl.bounces = 3
  cl.exposure = 0.98'f32
  cl.bloom = 0.022'f32
  cl.halation = 0.014'f32
  cl.grain = 0.004'f32
  cl.vignette = 0.16'f32
  cl.extinction = vec3(0, 0, 0)
  cl.clouds = 0.85'f32
  cl.visibility = 2600'f32
  SceneLook(
    name: "overcast_studio",
    climate: checkedClimate(cl),
    sky: overcastStudioSky,
    hasPrintStock: false,
    printGrade: printStock(),
  )

# ---------------------------------------------------------------------------
# 3. Named Rig Style Presets (`RigCladStyle`)
# ---------------------------------------------------------------------------

proc styleHeavyIndustrial*(): RigCladStyle =
  ## Caterpillar amber lacquer over weathered gunmetal steel, brass fittings,
  ## chrome piston rods, lofted armor hulls, hydraulic hoses, and cooling louvres.
  result = defaultRigCladStyle(
    armorFinish = enamel(vec3(0.18, 0.20, 0.23), metal = 0.78, roughness = 0.32).brushedStock,
    frameFinish = enamel(vec3(0.10, 0.11, 0.13), metal = 0.84, roughness = 0.30).turnedSteel,
    accentFinish = enamel(vec3(0.86, 0.56, 0.06), metal = 0.18, roughness = 0.24, coat = 0.85).coachPaint,
    hardwareFinish = enamel(vec3(0.78, 0.62, 0.24), metal = 0.94, roughness = 0.20).turnedSteel,
    rodFinish = enamel(vec3(0.90, 0.92, 0.95), metal = 0.98, roughness = 0.07),
    hullKind = hkLoftedArmor)
  result.addHoses = true
  result.addLouvres = true
  result.addFasteners = false

proc styleRescueRed*(): RigCladStyle =
  ## Gloss rescue crimson coach-paint armor, dark steel chassis, crisp white-silver accents,
  ## anodized aluminum fittings, tapered caps, hydraulic hoses, and cooling louvres.
  result = defaultRigCladStyle(
    armorFinish = enamel(vec3(0.76, 0.08, 0.06), metal = 0.14, roughness = 0.20, coat = 0.92).coachPaint,
    frameFinish = enamel(vec3(0.11, 0.12, 0.14), metal = 0.82, roughness = 0.32).turnedSteel,
    accentFinish = enamel(vec3(0.88, 0.89, 0.91), metal = 0.22, roughness = 0.22, coat = 0.80).coachPaint,
    hardwareFinish = enamel(vec3(0.74, 0.76, 0.80), metal = 0.92, roughness = 0.22).turnedSteel,
    rodFinish = enamel(vec3(0.92, 0.94, 0.96), metal = 0.98, roughness = 0.06),
    hullKind = hkTaperedCap)
  result.addHoses = true
  result.addLouvres = true
  result.addFasteners = true

proc styleGildedSalon*(): RigCladStyle =
  ## Warm ivory enamel, dark walnut-bronze framing, antique gilded brass accents,
  ## and polished gold fasteners tailored for architectural salon interiors.
  result = defaultRigCladStyle(
    armorFinish = enamel(vec3(0.84, 0.80, 0.72), metal = 0.05, roughness = 0.22, coat = 0.88).coachPaint,
    frameFinish = enamel(vec3(0.16, 0.11, 0.08), metal = 0.65, roughness = 0.34).brushedStock,
    accentFinish = enamel(vec3(0.86, 0.68, 0.24), metal = 0.95, roughness = 0.18).turnedSteel,
    hardwareFinish = enamel(vec3(0.90, 0.74, 0.28), metal = 0.96, roughness = 0.16).turnedSteel,
    rodFinish = enamel(vec3(0.86, 0.80, 0.68), metal = 0.94, roughness = 0.12),
    hullKind = hkBeveledBox)
  result.addHoses = false
  result.addLouvres = true
  result.addFasteners = true

# ---------------------------------------------------------------------------
# 4. `ComposedScene` Model & High-Level Domain Wiring
# ---------------------------------------------------------------------------

type
  TransformerMorphHook* = proc(ex: var Exposure, rootMount: Mount,
                               poses: openArray[Pose],
                               tracks: openArray[MorphTrackPose],
                               ctx: SceneContext) {.closure.}

  TransformerBinding* = object
    name*: string
    recipe*: Recipe
    take*: RigidTake
    ground*: GroundedRigPlan
    shell*: VehicleShellPlan
    morph*: MorphPlan
    style*: RigCladStyle
    overrides*: RigDressOverrides
    upperBodyParts*: seq[string]
    site*: Mount
    autoDust*: bool
    autoSound*: bool
    groundEvents*: seq[ContactEventSample]
    morphVfx*: seq[MorphVfxCue]

  FractureBinding* = object
    shards*: seq[ShardBody]
    take*: RigidTake
    style*: FractureVisualStyle
    site*: Mount
    foleyMaterial*: string
    minImpulse*: float32
    debounceTicks*: int64

  GroundingIssue* = object
    transformerName*: string
    frame*: int
    tick*: Tick
    hoverErrorM*: float32
    activeSupport*: string

  ClearanceFrameIssue* = object
    transformerName*: string
    frame*: int
    tick*: Tick
    violations*: seq[ClearanceViolation]

  ComposedVerification* = object
    ok*: bool
    checkedFrames*: int
    checkedTransformers*: int
    maxHoverErrorM*: float32
    groundingIssues*: seq[GroundingIssue]
    clearanceIssues*: seq[ClearanceFrameIssue]
    summary*: string

  ComposeSoloActor = enum
    csaActor

  ComposeSoloProp = enum
    csp0, csp1, csp2, csp3

  ComposeSoloView = enum
    csvMain

  CastWalkAction* = object
    to*: Vec3
    fromSec*: float32
    toSec*: float32

  CastGrabAction* = object
    propName*: string
    atSec*: float32
    hand*: string

  CastLookAction* = object
    atSec*: float32
    hasTargetName*: bool
    targetName*: string
    targetPos*: Vec3

  CastDialogueAction* = object
    take: RecordedSpeech
    line*: string
    atSec*: float32
    durationSec*: float32

  CastSipAction* = object
    propName*: string
    atSec*: float32
    durationSec*: float32
    tiltDeg*: float32

  VesselShock* = object
    atSec*: float32
    durationSec*: float32
    amplitude*: Vec3

  CastActorEntry* = object
    name*: string
    preset*: StageActor
    startPos*: Vec3
    facing*: Vec3
    still*: bool
    walks*: seq[CastWalkAction]
    grabs*: seq[CastGrabAction]
    looks*: seq[CastLookAction]
    dialogues*: seq[CastDialogueAction]
    sips*: seq[CastSipAction]

  ComposedVesselEntry* = object
    name*: string
    spec*: PropSpec
    poseAt*: proc(t: Tick): Pose {.closure.}
    hasStaticPos*: bool
    staticPos*: Vec3
    bodyFinish*: Finish
    handleFinish*: Finish
    duration*: Tick
    site*: Mount
    stepTicks*: int
    splashEnergyThreshold*: float32
    shocks*: seq[VesselShock]

  TimeWarpKnot = ReadingKnot

  CompiledCastActor = ref object
    name: string
    preset: StageActor
    plan: StagePlan[ComposeSoloActor, ComposeSoloProp, ComposeSoloView]
    timeKnots: seq[TimeWarpKnot]
    propMap: Table[string, ComposeSoloProp]
    slotToProp: Table[ComposeSoloProp, string]
    sloshTracks: Table[string, SloshTrack]
    take: StageTake
    takeBaked: bool

  WorldAudioBinding = object
    sound: EnvSoundProfile
    wind: Vec3

  ComposedScene* = ref object
    name*: string
    stage*: SceneStage
    transformers*: seq[TransformerBinding]
    fractures*: seq[FractureBinding]
    castActors*: seq[CastActorEntry]
    namedVessels*: seq[ComposedVesselEntry]
    groundHeightFn*: EnvHeightFn
    worldAudio*: seq[WorldAudioBinding]
    airflowField*: AirflowField
    sparkFlights*: seq[SparkFlight]
    sparkGain*: float32
    sparkLayerRegistered: bool
    sparkFieldDirty: bool
    compiledSparkField: SparkField
    castLayerRegistered: bool
    castDirty: bool
    compiledCast: seq[CompiledCastActor]
    grabbedVesselOwners: Table[string, int]
    freeVesselSlosh: Table[string, SloshTrack]
    compiledDuration: Tick

proc initComposedScene*(name = "scene"): ComposedScene =
  if name.len == 0:
    raise newException(ValueError, "ComposedScene requires a non-empty name")
  ComposedScene(
    name: name,
    stage: initSceneStage(),
    transformers: @[],
    fractures: @[],
    castActors: @[],
    namedVessels: @[],
    worldAudio: @[],
    airflowField: newAirflowField(),
    sparkFlights: @[],
    sparkGain: 15000'f32,
    sparkLayerRegistered: false,
    sparkFieldDirty: true,
    castDirty: true,
    grabbedVesselOwners: initTable[string, int](),
    freeVesselSlosh: initTable[string, SloshTrack](),
  )

proc groundY*(sc: ComposedScene, x, z: float32, fallbackY = 0'f32): float32 {.inline.} =
  ## Query mounted outdoor terrain height at `(x, z)`, or `fallbackY` when flat.
  if sc != nil and sc.groundHeightFn != nil:
    return sc.groundHeightFn(x, z)
  fallbackY

proc setGroundHeight*(sc: ComposedScene, heightFn: EnvHeightFn): ComposedScene {.discardable.} =
  ## Attach a terrain elevation callback `y = heightFn(x, z)` used automatically to ground actors & props.
  if sc == nil:
    raise newException(ValueError, "setGroundHeight requires a non-nil ComposedScene")
  sc.groundHeightFn = heightFn
  sc.castDirty = true
  sc

# ---------------------------------------------------------------------------
# 4a. Unified Airflow Force Bus & Shutter-Streaked Sparks on `ComposedScene`
# ---------------------------------------------------------------------------

proc setAirflow*(sc: ComposedScene, field: AirflowField): ComposedScene {.discardable.} =
  ## Attach a world `AirflowField` shared by cloth, plumes, sparks, and scene queries.
  if sc == nil:
    raise newException(ValueError, "setAirflow requires a non-nil ComposedScene")
  sc.airflowField = field
  sc

proc setAirflow*(sc: ComposedScene, source: AirflowSource): ComposedScene {.discardable.} =
  ## Attach a single `AirflowSource` as `sc`'s world `AirflowField`.
  if sc == nil:
    raise newException(ValueError, "setAirflow requires a non-nil ComposedScene")
  sc.airflowField = newAirflowField([source])
  sc

proc addAirflow*(sc: ComposedScene, source: AirflowSource): ComposedScene {.discardable.} =
  ## Append an additional `AirflowSource` onto `sc`'s world `AirflowField`.
  if sc == nil:
    raise newException(ValueError, "addAirflow requires a non-nil ComposedScene")
  sc.airflowField.add(source)
  sc

proc sampleAirflow*(sc: ComposedScene, pos: Vec3, tSec: float32): Vec3 =
  ## Sample `sc`'s unified world `AirflowField` velocity (m/s) at `pos` and `tSec`.
  if sc == nil: return vec3(0'f32, 0'f32, 0'f32)
  sampleAirflow(sc.airflowField, pos, tSec)

proc ensureSparkField*(sc: ComposedScene): SparkField =
  ## Lazily gather all registered `sparkFlights` into a time-indexed `SparkField`.
  if sc == nil or sc.sparkFlights.len == 0:
    return SparkField()
  if sc.sparkFieldDirty:
    var copyFlights = sc.sparkFlights
    sc.compiledSparkField = gather(copyFlights)
    sc.sparkFieldDirty = false
  sc.compiledSparkField

proc ensureSparkLayerRegistered(sc: ComposedScene) =
  if sc.sparkLayerRegistered: return
  sc.sparkLayerRegistered = true
  let savedSc = sc
  sc.stage.addLayer(proc(ex: var Exposure, ctx: SceneContext) =
    if savedSc.sparkFlights.len == 0 or ctx.probing:
      return
    let field = savedSc.ensureSparkField()
    ex.art.sparkLight(field, ctx.seconds, gain = savedSc.sparkGain)
  )

proc sparkOverlay*(sc: ComposedScene, gain = -1'f32): LinearOverlay =
  ## Build a shutter-sampled `LinearOverlay` that draws all `sc.sparkFlights` through
  ## the active stage camera with axial depth occlusion and optical depth-of-field blur.
  let savedSc = sc
  let overrideGain = gain
  result = proc(image: var Image, frame: int, open, close: Tick) =
    discard frame
    if savedSc == nil or savedSc.sparkFlights.len == 0 or savedSc.stage.shots.len == 0:
      return
    let field = savedSc.ensureSparkField()
    let tOpen = int64(open)
    let tClose = int64(close)
    if tClose <= tOpen: return
    let midTick = Tick((tOpen + tClose) div 2)
    let shot = savedSc.stage.activeShotAt(midTick)
    let gate = if shot.gateMm > 0'f32: shot.gateMm else: 18'f32
    let mm = if shot.mm > 0'f32: shot.mm else: 35'f32
    let stop = if shot.stop > 0'f32: shot.stop else: 4.0'f32
    var eyes: seq[SparkEye]
    var focusM = 0'f32
    var apertureM = 0'f32
    for k in 0 .. 8:
      let tk = Tick(tOpen + (tClose - tOpen) * int64(k) div 8)
      let eyePos = shot.eye(tk)
      let aimPos = shot.aim(tk)
      var ex = composeShot(tk, eyePos, aimPos)
      let rawFocus = if shot.focusDist > 0'f32: shot.focusDist else: length((aimPos - eyePos).rawVec3)
      let safeFocus = max(rawFocus, mm * 0.001'f32 + 0.02'f32)
      ex.photograph(lens(mm, gate, stop), metres(safeFocus))
      if k == 4:
        focusM = ex.light.focus
        apertureM = ex.light.aperture
      let tSec = float32(int64(tk)) / 48000.0'f32
      if eyes.len == 0 or tSec > eyes[^1].t:
        eyes.add (tSec, ex.art.camera)
    if eyes.len >= 2:
      let useGain = if overrideGain > 0'f32: overrideGain else: savedSc.sparkGain
      discard image.streaks(field, eyes, gain = useGain, focus = focusM, aperture = apertureM)

proc addSparkBurst*(
    sc: ComposedScene,
    at: Vec3,
    normal = vec3(0'f32, 1'f32, 0'f32),
    slip = vec3(0'f32, 0'f32, 0'f32),
    tSec = 0.0'f32,
    energy = 120_000'f32,
    speed = 10.0'f32,
    floorY = 0.0'f32,
    seed = 17'u32,
    amount = 1.0'f32,
    gain = 15000'f32,
    spec = sparkSpec(start = 1980)
): ComposedScene {.discardable.} =
  ## Emit a physically based burning-metal spark burst onto `sc` with automatic
  ## `sparkLight` dynamic lighting and shutter-streaked `LinearOverlay` rendering.
  if sc == nil:
    raise newException(ValueError, "addSparkBurst requires a non-nil ComposedScene")
  let flights = spec.strike(at, normal, slip, tSec, energy, speed, seed, floor = floorY, amount = amount)
  if flights.len > 0:
    sc.sparkFlights.add flights
    if gain > 0'f32: sc.sparkGain = gain
    sc.sparkFieldDirty = true
    sc.ensureSparkLayerRegistered()
  sc

proc addSparkStream*(
    sc: ComposedScene,
    pathAt: proc(t: float32): tuple[pos, vel: Vec3],
    t0, t1: float32,
    ratePerSec = 120.0'f32,
    floorY = 0.0'f32,
    seed = 17'u32,
    gain = 15000'f32,
    spec = sparkSpec(start = 1980),
    spread = 2.4'f32
): ComposedScene {.discardable.} =
  ## Emit a continuous airflow-advected spark stream along `pathAt(t)` over `[t0, t1]`
  ## onto `sc` with automatic `sparkLight` dynamic lighting and shutter-streaked rendering.
  if sc == nil:
    raise newException(ValueError, "addSparkStream requires a non-nil ComposedScene")
  let flights = sparkStream(pathAt, t0, t1, ratePerSec = ratePerSec, floorY = floorY,
                            seed = seed, airflow = sc.airflowField, spec = spec, spread = spread)
  if flights.len > 0:
    sc.sparkFlights.add flights
    if gain > 0'f32: sc.sparkGain = gain
    sc.sparkFieldDirty = true
    sc.ensureSparkLayerRegistered()
  sc

proc applyLook*(sc: ComposedScene, lk: SceneLook): ComposedScene {.discardable.} =
  ## Apply a named `SceneLook` preset (climate, sky, and optional film print stock).
  sc.stage.withClimate(lk.climate, sky = lk.sky)
  if lk.hasPrintStock:
    sc.stage.withOpticalPrint(lk.printGrade)
  sc

proc applyStory*(sc: ComposedScene, plan: Story, relight = true,
                 fromLeft = false, lightChange = 0.8): ComposedScene {.discardable.} =
  ## Bind a `sculpt/story` beat plan directly to `sc` so camera cuts, actor timings,
  ## motivated lighting (`relight`), review frames, duration, and `exportCueSheet`
  ## all derive from one source of truth.
  if sc == nil:
    raise newException(ValueError, "applyStory requires a non-nil ComposedScene")
  sc.stage.withStory(plan, relight = relight, fromLeft = fromLeft, lightChange = lightChange)
  sc

func hasStory*(sc: ComposedScene): bool {.inline.} =
  sc != nil and sc.stage != nil and sc.stage.hasStory

func storyPlan*(sc: ComposedScene): Story =
  if not sc.hasStory:
    raise newException(ValueError, "Scene `" & (if sc != nil: sc.name else: "<nil>") & "` has no attached story plan")
  sc.stage.storyPlan

func beatTick*(sc: ComposedScene, beatName: string, after = 0.0): Tick =
  ## Resolve a named beat on `sc`'s attached `Story` plan into a 48 kHz `Tick`.
  at(sc.storyPlan(), beatName, after = after)

func beatStartSec*(sc: ComposedScene, beatName: string, after = 0.0): float32 =
  ## Resolve the start of `beatName` (+ `after` seconds) on `sc`'s attached `Story`.
  float32(start(sc.storyPlan(), beatName) + after)

func beatStopSec*(sc: ComposedScene, beatName: string, before = 0.0): float32 =
  ## Resolve the end of `beatName` (- `before` seconds) on `sc`'s attached `Story`.
  float32(stop(sc.storyPlan(), beatName) - before)

func beatAmount*(sc: ComposedScene, beatName: string, t: Tick, after = 0.0, over = 0.0): float32 =
  ## Eased `0..1` action progress for `beatName` on `sc`'s attached `Story`.
  amount(sc.storyPlan(), beatName, t, after = after, over = over)

proc durationSec*(sc: ComposedScene, fallbackSec = 4.0'f32): float32 =
  ## Infer scene duration in seconds from the attached `Story`, compiled cast/rig
  ## duration, last camera cut, or `fallbackSec`.
  if sc == nil:
    return fallbackSec
  if sc.hasStory:
    return float32(duration(sc.stage.storyPlan))
  if int64(sc.compiledDuration) > 0:
    return float32(int64(sc.compiledDuration)) / 48000'f32
  var maxSec = 0'f32
  for tr in sc.transformers:
    if int64(tr.morph.duration) > 0:
      maxSec = max(maxSec, float32(int64(tr.morph.duration)) / 48000'f32)
  for v in sc.namedVessels:
    if int64(v.duration) > 0:
      maxSec = max(maxSec, float32(int64(v.duration)) / 48000'f32)
  for s in sc.stage.shots:
    maxSec = max(maxSec, float32(int64(s.startTick)) / 48000'f32 + 2.0'f32)
  if maxSec > 0'f32: maxSec else: fallbackSec

proc reviewFrames*(sc: ComposedScene, fps = 24): seq[int] =
  ## Recommended review frames for `sc`: `storyPlan.reviewFrames(fps)` when a `Story`
  ## is bound, otherwise the sorted shot start frames (or `[0, fps]`).
  if sc == nil or fps <= 0:
    return @[0]
  if sc.hasStory:
    return reviewFrames(sc.stage.storyPlan, fps = fps)
  if sc.stage.shots.len > 0:
    let ticksPerFrame = 48000'i64 div int64(fps)
    var seen = initTable[int, bool]()
    var frames: seq[int]
    for s in sc.stage.shots:
      let f = max(0, int(int64(s.startTick) div max(1'i64, ticksPerFrame)))
      if f notin seen:
        seen[f] = true
        frames.add f
    frames.sort()
    return frames
  @[0, fps]

proc addBeatCut*(sc: ComposedScene, name, beatName: string,
                 eye, aim: PointTrack, after = 0.0,
                 mm = 35'f32, stop = 4'f32,
                 focusDist = 0'f32, gateMm = 18'f32): ComposedScene {.discardable.} =
  ## Register a camera cut anchored directly to `beatName` on `sc`'s attached `Story`.
  let tk = sc.beatTick(beatName, after = after)
  discard addShot(sc.stage, name, tk, eye, aim, mm = mm, stop = stop,
                  focusDist = focusDist, gateMm = gateMm)
  sc

proc applyLook*(sc: ComposedScene, cl: EnvClimate,
                sky: Environment = nil): ComposedScene {.discardable.} =
  ## Apply a raw `EnvClimate` (and optional sky callback) onto `sc`.
  sc.stage.withClimate(cl, sky = sky)
  sc

proc defaultYardFloorFinish*(): Finish =
  enamel(vec3(0.28, 0.28, 0.27), metal = 0.0, roughness = 0.86).sandCast

proc addYardFloor*(sc: ComposedScene, size = 32.0'f32,
                   finish = defaultYardFloorFinish(),
                   y = 0.0'f32, centerZ = 0.0'f32,
                   site = root(), surroundings = true): ComposedScene {.discardable.} =
  ## Add a grounded concrete/asphalt yard slab whose top surface lies flush at `y`.
  ## Buildings and open ground stand around it unless `surroundings` is false or
  ## the stage is pristine.
  if not (isFinite(size) and size > 0'f32 and isFinite(y) and isFinite(centerZ)):
    raise newException(ValueError, "addYardFloor requires positive finite size and finite coordinates")
  let floorMesh = beveledBoxMesh(
    makeBox([0'f32, y - 0.05'f32, centerZ], [size, 0.10'f32, size], "yard_floor"),
    0.002'f32)
  let savedSite = site
  # A cast finish is for objects. On a floor it reads as one flat tone.
  let paved = finish.isPlain or finish.program.host == defaultYardFloorFinish().program.host
  let savedFinish =
    if paved and finish.metal < 0.3'f32 and not sc.stage.pristine: slabPaving(tone = finish.base * 0.46'f32) else: finish  # Outdoor grime.
  let savedSc = sc
  let clear = max(9'f32, size * 0.5'f32)
  sc.stage.addLayer(proc(ex: var Exposure, ctx: SceneContext) =
    discard ctx
    ex.art.put(savedSite, "yard_floor", floorMesh, savedFinish)
    if surroundings and not savedSc.stage.pristine:
      ex.art.neighbours(savedSite.child("yard_around", moveBy(0, 0, centerZ)), clear,
                        savedSc.stage.climate.sunDir, y,
                        lit = lampsLit(savedSc.stage.climate.sunDir, savedSc.stage.climate.skyZenith, savedSc.stage.climate.sunColor))
  )
  sc

proc addSaltFlat*(sc: ComposedScene; water = 0.004'f32; plate = 1.6'f32; dirt = 0.12'f32;
                  wallAt = 0'f32; wallHeight = 305'f32; mountains = true; seed = 1'u32;
                  sand = duneSand()): ComposedScene {.discardable.} =
  ## A salt flat at Y = 0 out to the horizon. `water` is its level in metres: -0.03
  ## dry, 0 pools, 0.012 ridges in a mirror, 0.04 an unbroken mirror. `wallAt` puts
  ## a wall of dunes that many metres down -Z. Goes with `lookSaltFlat()`.
  if sc == nil: raise newException(ValueError, "addSaltFlat requires a non-nil ComposedScene")
  let flat = saltFlat(seed, wallAt, wallHeight, mountains)
  let crust = saltCrust(water, plate, dirt)
  sc.stage.addLayer(proc(ex: var Exposure, ctx: SceneContext) =
    discard ctx
    ex.art.putSaltFlat(root(), flat, crust, sand))
  sc

proc addTransformer*(
    sc: ComposedScene,
    recipe: Recipe,
    take: RigidTake,
    ground: GroundedRigPlan,
    shell: VehicleShellPlan,
    morph: MorphPlan,
    style: RigCladStyle,
    overrides = default(RigDressOverrides),
    upperBodyParts: openArray[string] = [],
    autoDust = true,
    autoSound = true,
    site = root(),
    name = "",
    morphHook: TransformerMorphHook = nil
): ComposedScene {.discardable.} =
  ## Wire a complete grounded, vehicle-first transforming rig in ONE call:
  ## 1. Solves exact grounded poses (`solveGroundedPose`) on the 48 kHz scene clock
  ## 2. Dresses every physics body + telescoping struts + hydraulic hoses (`cladPoseTable`)
  ## 3. Overlays the closed-vehicle silhouette & clipped livery bands (`emitVehicleShell`)
  ## 4. Evaluates & mounts beat-anchored `MorphPlan` tracks (with optional `morphHook`)
  ## 5. Injects volumetric dust bursts at `groundedContactEvents` + `compileMorphVfx`
  ## 6. Registers `compileMorphSound` + grounding impacts for `sc.compileAudio(duration)`
  ## 7. Registers grounding hover (< 0.5 mm) & `auditMorphClearance` audits for `sc.verify()`
  if take == nil:
    raise newException(ValueError, "addTransformer requires a non-nil RigidTake")
  if shell.zones.len > 0:
    shell.validateVehicleShell()
  let hasMorph = morph.tracks.len > 0
  if hasMorph:
    morph.validateMorphPlan()

  let trName =
    if name.len > 0: name
    elif shell.name.len > 0: shell.name
    elif morph.name.len > 0: morph.name
    else: "transformer_" & $sc.transformers.len
  let upperSeq = @upperBodyParts
  let contacts = groundedContactEvents(ground, recipe, take)

  let poseAtIdx = proc(idx: int, t: Tick): Pose =
    solveGroundedPose(ground, recipe, take, t, upperSeq).poses[idx]
  let morphVfx =
    if hasMorph: compileMorphVfx(morph, recipe, poseAtIdx)
    else: @[]

  if autoDust:
    for c in contacts:
      let wp = site.worldPoint(localPoint(
        c.worldPos[0],
        max(ground.floorY + 0.12'f32, c.worldPos[1] + 0.12'f32),
        c.worldPos[2]))
      let rad = clamp(0.65'f32 + c.impulse * 0.30'f32, 0.55'f32, 1.45'f32)
      let dens = clamp(0.45'f32 + c.impulse * 0.28'f32, 0.35'f32, 1.25'f32)
      sc.stage.addVfxBurst(
        c.tick, wp,
        dustRadius = rad,
        dustDensity = dens,
        dustDuration = 1.1'f32,
        foleyTag = trName & "_" & c.name,
        impulse = max(0.25'f32, c.impulse))
    for idx, mv in morphVfx:
      let wp = site.worldPoint(localPoint(mv.worldPos[0], mv.worldPos[1], mv.worldPos[2]))
      sc.stage.addVfxBurst(
        mv.tick, wp,
        dustRadius = max(0.14'f32, mv.radius),
        dustDensity = 0.38'f32,
        dustDuration = 0.65'f32,
        foleyTag = trName & "_" & mv.tag & "_" & $idx,
        impulse = max(0.25'f32, mv.intensity))

  # Pre-build clean reusable default morph hardware meshes so secondary tracks are
  # visibly articulated even when no custom `morphHook` is supplied.
  let defaultPeelMesh = beveledBoxMesh(makeBox([0'f32, 0'f32, 0'f32], [0.06'f32, 0.26'f32, 0.52'f32], "peel"), 0.006'f32)
  let defaultRailMesh = beveledBoxMesh(makeBox([0'f32, 0'f32, 0'f32], [0.10'f32, 0.16'f32, 0.40'f32], "rail"), 0.006'f32)
  let defaultSlideMesh = beveledBoxMesh(makeBox([0'f32, 0'f32, 0'f32], [0.34'f32, 0.22'f32, 0.28'f32], "slide"), 0.008'f32)
  let defaultFoldMesh = beveledBoxMesh(makeBox([0'f32, 0'f32, 0'f32], [0.24'f32, 0.18'f32, 0.04'f32], "fold"), 0.004'f32)

  var morphParentIndices = newSeq[int](morph.tracks.len)
  for i, tr in morph.tracks:
    morphParentIndices[i] = recipe.partIndex(tr.parentPart)

  let savedRecipe = recipe
  let savedTake = take
  let savedGround = ground
  let savedShell = shell
  let savedMorph = morph
  let savedStyle = style
  let savedOverrides = overrides
  let savedSite = site
  let savedHook = morphHook
  let savedParentIdx = morphParentIndices
  let savedTrName = trName

  sc.stage.addLayer(proc(ex: var Exposure, ctx: SceneContext) =
    let g = solveGroundedPose(savedGround, savedRecipe, savedTake, ctx.tick, upperSeq)
    let trRoot = savedSite.child(savedTrName, identity[Local, Local]())
    ex.art.cladPoseTable(trRoot, savedRecipe, g.poses, savedStyle, savedOverrides)
    if savedShell.zones.len > 0:
      discard ex.art.emitVehicleShell(trRoot, savedShell, savedRecipe, g.poses, ctx.tick)
    if hasMorph:
      let sampled = savedMorph.sampleMorph(ctx.tick)
      if savedHook != nil:
        savedHook(ex, trRoot, g.poses, sampled, ctx)
      else:
        for i, tp in sampled:
          let parentPose = g.poses[savedParentIdx[i]]
          let trackKind = savedMorph.tracks[i].kind
          case trackKind
          of mtPeel:
            ex.art.put(trRoot.child(tp.name, parentPose * tp.localPose),
                       "plate", defaultPeelMesh, savedStyle.accentFinish)
          of mtRail:
            ex.art.put(trRoot.child(tp.name, parentPose * tp.localPose),
                       "vane", defaultRailMesh, savedStyle.frameFinish)
          of mtSlide:
            let pSize = savedRecipe.parts[savedParentIdx[i]].size
            let topBias = savedMorph.tracks[i].slideAxis * (pSize[1] * 0.5'f32)
            let slidePose = parentPose * moveBy(topBias[0], topBias[1], topBias[2]) * tp.localPose
            ex.art.put(trRoot.child(tp.name, slidePose),
                       "carriage", defaultSlideMesh, savedStyle.armorFinish)
          of mtFold:
            let leaves = sampleFoldLeaves(savedMorph.tracks[i], ctx.tick)
            for li, lf in leaves:
              ex.art.put(trRoot.child(tp.name & "_leaf_" & $li, parentPose * lf.pose),
                         "leaf", defaultFoldMesh, savedStyle.accentFinish)
  )

  sc.transformers.add TransformerBinding(
    name: trName,
    recipe: recipe,
    take: take,
    ground: ground,
    shell: shell,
    morph: morph,
    style: style,
    overrides: overrides,
    upperBodyParts: upperSeq,
    site: site,
    autoDust: autoDust,
    autoSound: autoSound,
    groundEvents: contacts,
    morphVfx: morphVfx,
  )
  sc

proc addFracture*(
    sc: ComposedScene,
    shards: seq[ShardBody],
    take: RigidTake,
    style = defaultFractureStyle(),
    foleyMaterial = "stone_debris",
    minImpulse = 1.2'f32,
    debounceTicks = 1800'i64,
    site = root()
): ComposedScene {.discardable.} =
  ## Wire a fractured rigid-body destruction take (dual-material chipped shards +
  ## volumetric dust + ballistic sparks + 48 kHz foley impacts) in ONE call.
  if take == nil:
    raise newException(ValueError, "addFracture requires a non-nil RigidTake")
  let savedShards = shards
  let savedTake = take
  let savedStyle = style
  let savedSite = site
  let savedMinImp = minImpulse
  let savedDebounce = debounceTicks
  sc.stage.addLayer(proc(ex: var Exposure, ctx: SceneContext) =
    ex.emitFracturedTake(savedSite, savedShards, savedTake, ctx.tick, savedStyle,
                         minImpulse = savedMinImp, debounceTicks = savedDebounce)
  )
  sc.fractures.add FractureBinding(
    shards: shards,
    take: take,
    style: style,
    site: site,
    foleyMaterial: foleyMaterial,
    minImpulse: minImpulse,
    debounceTicks: debounceTicks,
  )
  sc

# ---------------------------------------------------------------------------
# 4b. Native Outdoor `WorldEnvironment` Mounting (`setWorld` / `addWorldLayer`)
# ---------------------------------------------------------------------------

func composeMountWorldPose(site: Mount): Pose =
  let o = site.worldPoint(localPoint(0'f32, 0'f32, 0'f32)).rawVec3
  let ex = site.worldPoint(localPoint(1'f32, 0'f32, 0'f32)).rawVec3 - o
  let ey = site.worldPoint(localPoint(0'f32, 1'f32, 0'f32)).rawVec3 - o
  let ez = site.worldPoint(localPoint(0'f32, 0'f32, 1'f32)).rawVec3 - o
  fromColumns[Local, Local](
    vec4(ex[0], ex[1], ex[2], 0'f32),
    vec4(ey[0], ey[1], ey[2], 0'f32),
    vec4(ez[0], ez[1], ez[2], 0'f32),
    vec4(o[0], o[1], o[2], 1'f32),
  )

func composeMountWorldAffine(site: Mount): Affine[World, World] =
  let o = site.worldPoint(localPoint(0'f32, 0'f32, 0'f32)).rawVec3
  let ex = site.worldPoint(localPoint(1'f32, 0'f32, 0'f32)).rawVec3 - o
  let ey = site.worldPoint(localPoint(0'f32, 1'f32, 0'f32)).rawVec3 - o
  let ez = site.worldPoint(localPoint(0'f32, 0'f32, 1'f32)).rawVec3 - o
  fromColumns[World, World](
    vec4(ex[0], ex[1], ex[2], 0'f32),
    vec4(ey[0], ey[1], ey[2], 0'f32),
    vec4(ez[0], ez[1], ez[2], 0'f32),
    vec4(o[0], o[1], o[2], 1'f32),
  )

proc upsertStageAnchor(stage: SceneStage, name: string, mount: Mount, keepOutRadius = 0'f32) =
  if name.len == 0: return
  for i in 0 ..< stage.anchors.len:
    if stage.anchors[i].name == name:
      stage.anchors[i] = SceneAnchor(name: name, mount: mount, keepOutRadius: keepOutRadius)
      return
  stage.anchors.add SceneAnchor(name: name, mount: mount, keepOutRadius: keepOutRadius)

func worldLightFlicker(l: EnvLight, sec: float32): float32 {.inline.} =
  if l.flickerAmp <= 0'f32 or l.flickerHz <= 0'f32: return 1'f32
  let w = float32(2.0 * PI) * l.flickerHz * sec + l.phase
  let wave = 0.55'f32 * sin(w) + 0.30'f32 * sin(w * 2.17'f32 + 1.3'f32) + 0.15'f32 * sin(w * 3.71'f32 - 0.7'f32)
  max(0.2'f32, 1'f32 + l.flickerAmp * wave)

proc setWorld*[M, S](
    sc: ComposedScene,
    env: WorldEnvironment[M, S],
    applyClimate = true,
    overrideLook = false,
    mountLights = true,
    mountAir = true,
    mountAudio = true,
    site = root(),
    country = true
): ComposedScene {.discardable.} =
  ## Mount an authored `WorldEnvironment[M, S]` (static terrain/props, live 48 kHz layer,
  ## `heightFn` for automatic actor/prop grounding, atmospheric mist, flickering practical/sun
  ## lights, anchors/keepOuts, and ambient sound) directly onto `sc`'s unified `effects.Edit` timeline.
  ## Plain dry terrain gets land out to the horizon (`landAround`) unless `country` is false.
  if sc == nil:
    raise newException(ValueError, "setWorld requires a non-nil ComposedScene")
  if env == nil:
    raise newException(ValueError, "setWorld requires a non-nil WorldEnvironment")

  if env.heightFn != nil:
    sc.groundHeightFn = env.heightFn
    sc.castDirty = true

  if applyClimate and (overrideLook or not sc.stage.hasClimate):
    let sky = if env.skyFn != nil: env.skyFn else: defaultEnvSky
    sc.stage.withClimate(env.climate, sky = sky)

  for m in M:
    let mk = env.marks[m]
    if mk.name.len > 0:
      let p = mk.position.rawVec3
      sc.stage.upsertStageAnchor(mk.name, site.child(mk.name, moveBy(p[0], p[1], p[2])))
  for ko in env.keepOuts:
    sc.stage.upsertStageAnchor(
      ko.name,
      site.child(ko.name, moveBy(ko.center[0], ko.center[1], ko.center[2])),
      keepOutRadius = ko.radius,
    )

  if mountAudio:
    sc.worldAudio.add WorldAudioBinding(sound: env.sound, wind: env.climate.wind)

  let isRootSite = (site == root())
  let siteWorld = if isRootSite: identity[World, World]() else: composeMountWorldAffine(site)
  var worldPieces = env.staticPieces
  if country and not sc.stage.pristine and not env.pristine:
    worldPieces.add landAround(env.staticPieces, env.heightFn, env.climate.waterLevel)
  var cachedPieces = newSeqOfCap[Piece](worldPieces.len)
  for p in worldPieces:
    var q = p
    if not isRootSite:
      q.toWorld = compose(siteWorld, p.toWorld)
    cachedPieces.add q

  let savedEnv = env
  let savedMountAir = mountAir
  let savedMountLights = mountLights
  let savedSiteWorld = siteWorld
  let savedIsRoot = isRootSite
  sc.stage.addLayer(proc(ex: var Exposure, ctx: SceneContext) =
    for p in cachedPieces:
      ex.art.pieces.add p
    if savedEnv.liveFn != nil:
      let startIdx = ex.art.pieces.len
      savedEnv.liveFn(ex.art, savedEnv.climate, ctx.tick)
      if not savedIsRoot:
        for idx in startIdx ..< ex.art.pieces.len:
          ex.art.pieces[idx].toWorld = compose(savedSiteWorld, ex.art.pieces[idx].toWorld)
    if savedMountAir and savedEnv.air.enabled:
      let lowPt = if savedIsRoot: savedEnv.air.low else: apply(savedSiteWorld, savedEnv.air.low)
      let highPt = if savedIsRoot: savedEnv.air.high else: apply(savedSiteWorld, savedEnv.air.high)
      ex.light.air = mist(
        lowPt, highPt,
        savedEnv.air.extinction, savedEnv.air.ambient,
        savedEnv.air.resolution, metres(savedEnv.air.step),
        savedEnv.air.albedo, savedEnv.air.modulation,
      )
      ex.light.air.sunScatter = savedEnv.air.sunScatter
    if savedMountLights:
      for l in savedEnv.lights:
        let flk = worldLightFlicker(l, ctx.seconds)
        let pos = if savedIsRoot: l.position else: apply(savedSiteWorld, l.position)
        case l.kind
        of EnvLightKind.spot:
          let tgt = if savedIsRoot: l.target else: apply(savedSiteWorld, l.target)
          ex.light.air.spotlight(pos, tgt, l.power * flk, degrees(l.angleDeg), l.softness, metres(l.radius))
        of EnvLightKind.point:
          ex.light.air.pointLight(pos, l.power * flk, metres(l.radius))
  )
  sc

proc addWorldLayer*[M, S](
    sc: ComposedScene,
    env: WorldEnvironment[M, S],
    applyClimate = true,
    overrideLook = false,
    mountLights = true,
    mountAir = true,
    mountAudio = true,
    site = root()
): ComposedScene {.discardable.} =
  ## Alias for `setWorld` mounting a compiled `WorldEnvironment[M, S]` onto `sc`.
  sc.setWorld(env, applyClimate = applyClimate, overrideLook = overrideLook,
              mountLights = mountLights, mountAir = mountAir,
              mountAudio = mountAudio, site = site)

proc addWorldLayer*(
    sc: ComposedScene,
    heightFn: EnvHeightFn,
    staticPieces: openArray[Piece] = [],
    liveFn: EnvLiveFn = nil,
    climate = defaultEnvClimate(),
    applyClimate = false,
    site = root()
): ComposedScene {.discardable.} =
  ## Mount an outdoor terrain height function plus optional static/live world geometry directly onto `sc`.
  if sc == nil:
    raise newException(ValueError, "addWorldLayer requires a non-nil ComposedScene")
  if heightFn != nil:
    sc.groundHeightFn = heightFn
    sc.castDirty = true
  if applyClimate:
    sc.stage.withClimate(climate)
  let isRootSite = (site == root())
  let siteWorld = if isRootSite: identity[World, World]() else: composeMountWorldAffine(site)
  var cached = newSeqOfCap[Piece](staticPieces.len)
  for p in staticPieces:
    var q = p
    if not isRootSite:
      q.toWorld = compose(siteWorld, p.toWorld)
    cached.add q
  let savedLive = liveFn
  let savedClimate = climate
  if cached.len > 0 or savedLive != nil:
    sc.stage.addLayer(proc(ex: var Exposure, ctx: SceneContext) =
      for p in cached:
        ex.art.pieces.add p
      if savedLive != nil:
        let startIdx = ex.art.pieces.len
        savedLive(ex.art, savedClimate, ctx.tick)
        if not isRootSite:
          for idx in startIdx ..< ex.art.pieces.len:
            ex.art.pieces[idx].toWorld = compose(siteWorld, ex.art.pieces[idx].toWorld)
    )
  sc

# ---------------------------------------------------------------------------
# 4c. Native Human Cast & Interactive Prop Compilation
# ---------------------------------------------------------------------------

func mapSceneToPlan(knots: openArray[TimeWarpKnot], sceneTick: Tick, maxPlanTick: int64): Tick =
  let s = max(0'i64, int64(sceneTick))
  if knots.len == 0:
    return Tick(clamp(s, 0'i64, maxPlanTick))
  if s <= knots[0].sceneTick:
    return Tick(clamp(knots[0].planTick, 0'i64, maxPlanTick))
  for i in 1 ..< knots.len:
    let a = knots[i - 1]
    let b = knots[i]
    if s <= b.sceneTick:
      let ds = b.sceneTick - a.sceneTick
      if ds <= 0'i64:
        return Tick(clamp(b.planTick, 0'i64, maxPlanTick))
      let u = float64(s - a.sceneTick) / float64(ds)
      let p = a.planTick + int64(round(u * float64(b.planTick - a.planTick)))
      return Tick(clamp(p, 0'i64, maxPlanTick))
  let last = knots[^1]
  Tick(clamp(last.planTick + (s - last.sceneTick), 0'i64, maxPlanTick))

proc ensureCastCompiled*(sc: ComposedScene, durationHint = Tick(0))

proc ensureCastLayerRegistered(sc: ComposedScene) =
  if sc.castLayerRegistered: return
  sc.castLayerRegistered = true
  let savedSc = sc
  sc.stage.faces = proc(t: Tick): seq[FaceMark] =
    for actor in savedSc.compiledCast:
      let last = max(0'i64, int64(actor.plan.stageDuration) - 1)
      let pose = actor.plan.stageAt(csaActor, mapSceneToPlan(actor.timeKnots, t, last))
      if not pose.visible: continue
      let head = apply(pose.body.placement, Point[Local](pose.body.lift + vec3(0, -0.01, 0.02))).rawVec3
      result.add FaceMark(at: head, forward: pose.focus - head)
  sc.stage.addLayer(proc(ex: var Exposure, ctx: SceneContext) =
    if savedSc.castActors.len == 0 and savedSc.namedVessels.len == 0:
      return
    savedSc.ensureCastCompiled()
    for actor in savedSc.compiledCast:
      if ctx.probing:
        # Bodies and cloth always change shape. Props in hand do not.
        for vName, _ in actor.propMap.pairs:
          for v in savedSc.namedVessels:
            if v.name == vName:
              ex.art.emitProp(root(), v.spec, moveBy(0, 0, 0), v.bodyFinish,
                              handleFinish = v.handleFinish, mountName = v.name)
              break
        continue
      if not actor.takeBaked:
        let binding = bindStageCastPreview(actor.preset, faceLevels = 1)
        actor.take = actor.plan.rehearseStage(csaActor, binding, Tick(0), actor.plan.stageDuration)
        actor.takeBaked = true
      let maxTick = max(0'i64, int64(actor.plan.stageDuration) - 1)
      let planTick = mapSceneToPlan(actor.timeKnots, ctx.tick, maxTick)
      let firstPiece = ex.art.pieces.len
      ex.art.playStage(actor.name, actor.take, planTick)
      if not savedSc.stage.pristine:
        for p in ex.art.pieces.toOpenArray(firstPiece, ex.art.pieces.high).mitems:
          let name = string(p.id)
          if name.endsWith("/trouser0") or name.endsWith("/trouser1") or name.endsWith("/seat"):
            p.finish = p.finish.everydayCloth(name)
      for vName, cpSlot in actor.propMap.pairs:
        for v in savedSc.namedVessels:
          if v.name == vName:
            let mPose = actor.plan.propPose(cpSlot, planTick)
            let slosh =
              if v.spec.hasCavity and vName in actor.sloshTracks:
                sloshAt(actor.sloshTracks[vName], ctx.tick)
              else:
                default(SloshSample)
            ex.art.emitProp(root(), v.spec, mPose, v.bodyFinish,
                            slosh = slosh, handleFinish = v.handleFinish,
                            mountName = v.name)
            break
    for v in savedSc.namedVessels:
      if v.name in savedSc.grabbedVesselOwners:
        continue
      let localPose =
        if v.poseAt != nil: v.poseAt(ctx.tick)
        else: moveBy(v.staticPos[0], v.staticPos[1], v.staticPos[2])
      let slosh =
        if v.spec.hasCavity and v.name in savedSc.freeVesselSlosh:
          sloshAt(savedSc.freeVesselSlosh[v.name], ctx.tick)
        else:
          default(SloshSample)
      ex.art.emitProp(v.site, v.spec, localPose, v.bodyFinish,
                      slosh = slosh, handleFinish = v.handleFinish,
                      mountName = v.name)
  )

proc addNamedVessel*(
    sc: ComposedScene,
    name: string,
    spec = ceramicMugSpec(hot = true),
    at = vec3(0'f32, 0.78'f32, 0'f32),
    bodyFinish = parisianCreamPorcelain(),
    handleFinish = bodyFinish,
    site = root(),
    duration = Tick(0),
    stepTicks = 480,
    splashEnergyThreshold = 0.0025'f32
): ComposedScene {.discardable.} =
  ## Register a named vessel/prop resting at `at` that can be rendered statically or
  ## grabbed and carried with live 3D inertial slosh by any `cast` / `actors` performer.
  if sc == nil:
    raise newException(ValueError, "addNamedVessel requires a non-nil ComposedScene")
  if name.len == 0:
    raise newException(ValueError, "addNamedVessel requires a non-empty name")
  validatePropSpec(spec)
  if not isFinite(at):
    raise newException(ValueError, "addNamedVessel requires a finite position")
  for v in sc.namedVessels:
    if v.name == name:
      raise newException(ValueError, "Duplicate named vessel `" & name & "`")
  sc.ensureCastLayerRegistered()
  sc.namedVessels.add ComposedVesselEntry(
    name: name,
    spec: spec,
    poseAt: nil,
    hasStaticPos: true,
    staticPos: at,
    bodyFinish: bodyFinish,
    handleFinish: handleFinish,
    duration: duration,
    site: site,
    stepTicks: stepTicks,
    splashEnergyThreshold: splashEnergyThreshold,
  )
  sc.castDirty = true
  sc

proc addComposedVessel*(
    sc: ComposedScene,
    spec: PropSpec,
    poseAt: proc(t: Tick): Pose {.closure.},
    bodyFinish: Finish,
    duration: Tick,
    handleFinish = bodyFinish,
    site = root(),
    mountName = "",
    stepTicks = 480,
    splashEnergyThreshold = 0.0025'f32
): ComposedScene {.discardable.} =
  ## Register a trajectory-driven vessel on `sc`. If grabbed via `addGrab`, the actor's
  ## hand seamlessly drives the vessel's 6-DOF pose and live 3D slosh.
  if sc == nil:
    raise newException(ValueError, "addComposedVessel requires a non-nil ComposedScene")
  validatePropSpec(spec)
  if poseAt == nil:
    raise newException(ValueError, "addComposedVessel requires a non-nil poseAt trajectory")
  let resolvedName = if mountName.len > 0: mountName else: spec.name
  for v in sc.namedVessels:
    if v.name == resolvedName:
      raise newException(ValueError, "Duplicate named vessel `" & resolvedName & "`")
  sc.ensureCastLayerRegistered()
  sc.namedVessels.add ComposedVesselEntry(
    name: resolvedName,
    spec: spec,
    poseAt: poseAt,
    hasStaticPos: false,
    staticPos: vec3(0'f32, 0'f32, 0'f32),
    bodyFinish: bodyFinish,
    handleFinish: handleFinish,
    duration: duration,
    site: site,
    stepTicks: stepTicks,
    splashEnergyThreshold: splashEnergyThreshold,
  )
  sc.castDirty = true
  sc

proc findActorIdx(sc: ComposedScene, actorName: string): int =
  for i, a in sc.castActors:
    if a.name == actorName: return i
  raise newException(ValueError, "Unknown actor `" & actorName & "` (declare with addActor / actor first)")

proc addActor*(
    sc: ComposedScene,
    name: string,
    at: Vec3,
    facing = vec3(0'f32, 0'f32, 1'f32),
    outfit = ofCasual,
    build = abAverage,
    skinTone = 0.5'f32,
    spectacles = false,
    temperament = Temperament.settled,
    still = false,
    face = byName
): ComposedScene {.discardable.} =
  ## Add a production-ready human actor preset at world position `at` onto `sc`.
  ## Waiting people live by themselves. `still` stops that, for a statue or a body.
  if sc == nil:
    raise newException(ValueError, "addActor requires a non-nil ComposedScene")
  if name.len == 0:
    raise newException(ValueError, "addActor requires a non-empty actor name")
  if not isFinite(at) or not isFinite(facing):
    raise newException(ValueError, "addActor requires finite coordinates")
  for a in sc.castActors:
    if a.name == name:
      raise newException(ValueError, "Duplicate actor `" & name & "`")
  sc.ensureCastLayerRegistered()
  sc.castActors.add CastActorEntry(
    name: name,
    preset: defaultActor(name, outfit = outfit, build = build, skinTone = skinTone,
                         spectacles = spectacles, temperament = temperament, face = face),
    startPos: at,
    facing: facing,
    still: still,
  )
  sc.castDirty = true
  sc

proc setFaceLight*(sc: ComposedScene, amount: float32) =
  ## How far to light faces that the set leaves dark: 1 fully, 0 not at all.
  if sc == nil: raise newException(ValueError, "setFaceLight requires a non-nil ComposedScene")
  if not (amount in 0'f32..1'f32): raise newException(ValueError, "faceLight must be in 0..1")
  sc.stage.faceLight = amount

proc addWalk*(sc: ComposedScene, actorName: string, to: Vec3, fromSec, toSec: float32): ComposedScene {.discardable.} =
  ## Schedule a physically balanced walk for `actorName` to world mark `to` starting at `fromSec`.
  if sc == nil:
    raise newException(ValueError, "addWalk requires a non-nil ComposedScene")
  if not isFinite(to) or not isFinite(fromSec) or not isFinite(toSec) or fromSec < 0'f32 or toSec < fromSec:
    raise newException(ValueError, "addWalk requires finite destination and 0 <= fromSec <= toSec")
  let idx = sc.findActorIdx(actorName)
  sc.castActors[idx].walks.add CastWalkAction(to: to, fromSec: fromSec, toSec: toSec)
  sc.castDirty = true
  sc

proc addGrab*(sc: ComposedScene, actorName: string, propName: string,
              atSec: float32, hand = "right"): ComposedScene {.discardable.} =
  ## Schedule `actorName` to reach for and pick up named vessel/prop `propName` at `atSec`,
  ## binding its `PropSpec` grip socket and driving live 3D slosh during lift & carry.
  if sc == nil:
    raise newException(ValueError, "addGrab requires a non-nil ComposedScene")
  if propName.len == 0:
    raise newException(ValueError, "addGrab requires a non-empty propName")
  if not isFinite(atSec) or atSec < 0'f32:
    raise newException(ValueError, "addGrab requires finite nonnegative atSec")
  let idx = sc.findActorIdx(actorName)
  sc.castActors[idx].grabs.add CastGrabAction(propName: propName, atSec: atSec, hand: hand)
  sc.castDirty = true
  sc

proc addSip*(sc: ComposedScene, actorName, propName: string, atSec: float32,
             duration = 1.4'f32, tiltDeg = 22.0'f32): ComposedScene {.discardable.} =
  ## Schedule a calm vessel sip: actorName raises held propName to their mouth and lowers it.
  if sc == nil: raise newException(ValueError, "addSip requires a non-nil ComposedScene")
  if propName.len == 0: raise newException(ValueError, "addSip requires a non-empty propName")
  if not isFinite(atSec) or atSec < 0'f32 or not isFinite(duration) or duration <= 0.2'f32:
    raise newException(ValueError, "addSip requires valid atSec and duration > 0.2")
  let idx = sc.findActorIdx(actorName)
  sc.castActors[idx].sips.add CastSipAction(
    propName: propName, atSec: atSec, durationSec: duration, tiltDeg: tiltDeg)
  sc.castDirty = true
  sc

proc addVesselShock*(sc: ComposedScene, propName: string, atSec: float32,
                     amplitude: Vec3, duration = 0.55'f32): ComposedScene {.discardable.} =
  ## Inject an impact shockwave into propName recorded 3D liquid slosh.
  if sc == nil: raise newException(ValueError, "addVesselShock requires a non-nil ComposedScene")
  var vIdx = -1
  for i, v in sc.namedVessels:
    if v.name == propName: vIdx = i; break
  if vIdx < 0: raise newException(ValueError, "Unknown named vessel: " & propName)
  sc.namedVessels[vIdx].shocks.add VesselShock(
    atSec: atSec, durationSec: duration, amplitude: amplitude)
  sc.castDirty = true
  sc

proc actorPropPose*(sc: ComposedScene, actorName, propName: string, t: Tick): Pose =
  ## Query the live 6-DOF world pose of propName carried by actorName at tick t.
  if sc == nil: raise newException(ValueError, "actorPropPose requires a non-nil ComposedScene")
  sc.ensureCastCompiled(durationHint = Tick(int64(t) + 24000'i64))
  for actor in sc.compiledCast:
    if actor.name == actorName:
      if propName notin actor.propMap:
        raise newException(ValueError, "Actor does not own prop: " & propName)
      let maxTick = max(0'i64, int64(actor.plan.stageDuration) - 1)
      let planTick = mapSceneToPlan(actor.timeKnots, t, maxTick)
      return actor.plan.propPose(actor.propMap[propName], planTick)
  raise newException(ValueError, "Unknown actor: " & actorName)

proc addLookAt*(sc: ComposedScene, actorName: string, target: Vec3, atSec = 0.0'f32): ComposedScene {.discardable.} =
  ## Direct `actorName`'s gaze and head toward world point `target` starting at `atSec`.
  if sc == nil:
    raise newException(ValueError, "addLookAt requires a non-nil ComposedScene")
  if not isFinite(target) or not isFinite(atSec) or atSec < 0'f32:
    raise newException(ValueError, "addLookAt requires finite target and nonnegative atSec")
  let idx = sc.findActorIdx(actorName)
  sc.castActors[idx].looks.add CastLookAction(
    atSec: atSec, hasTargetName: false, targetName: "", targetPos: target)
  sc.castDirty = true
  sc

proc addLookAt*(sc: ComposedScene, actorName: string, targetName: string, atSec = 0.0'f32): ComposedScene {.discardable.} =
  ## Direct `actorName`'s gaze toward a named prop, actor, or anchor starting at `atSec`.
  if sc == nil:
    raise newException(ValueError, "addLookAt requires a non-nil ComposedScene")
  if targetName.len == 0:
    raise newException(ValueError, "addLookAt requires a non-empty targetName")
  if not isFinite(atSec) or atSec < 0'f32:
    raise newException(ValueError, "addLookAt requires finite nonnegative atSec")
  let idx = sc.findActorIdx(actorName)
  sc.castActors[idx].looks.add CastLookAction(
    atSec: atSec, hasTargetName: true, targetName: targetName, targetPos: vec3(0, 0, 0))
  sc.castDirty = true
  sc

proc addDialogue*(sc: ComposedScene, actorName: string, line: string,
                  atSec: float32, durationSec = 1.5'f32): ComposedScene {.discardable.} =
  ## Text-only blocking without a soundtrack. Pass RecordedSpeech to sync a take.
  if sc == nil:
    raise newException(ValueError, "addDialogue requires a non-nil ComposedScene")
  if not isFinite(atSec) or atSec < 0'f32 or not isFinite(durationSec) or durationSec <= 0'f32:
    raise newException(ValueError, "addDialogue requires nonnegative atSec and positive durationSec")
  let idx = sc.findActorIdx(actorName)
  sc.castActors[idx].dialogues.add CastDialogueAction(
    line: line, atSec: atSec, durationSec: durationSec)
  sc.castDirty = true
  sc

proc addDialogue*(sc: ComposedScene, actorName: string, take: RecordedSpeech,
                  atSec: float32): ComposedScene {.discardable.} =
  ## Recorded dialogue keeps its measured duration through changes of walk speed.
  if take.sampleCount <= 0:
    raise newException(ValueError, "Expected a recorded line with audio")
  discard sc.addDialogue(actorName, "", atSec, take.sampleCount.float32/48000)
  sc.castActors[sc.findActorIdx(actorName)].dialogues[^1].take = take
  sc

func resolveFacingYaw(at, facing: Vec3): float32 =
  if hypot(facing[0], facing[2]) < 1e-4'f32:
    let d = facing - at
    if hypot(d[0], d[2]) > 1e-4'f32:
      return arctan2(d[0], d[2])
    return 0'f32
  arctan2(facing[0], facing[2])

func rehearseText(line: string, durTicks: int): tuple[track: SpeechTrack, prosody: Prosody] =
  let safeDur = max(1, durTicks)
  var symbols: seq[string]
  let lower = line.toLowerAscii()
  var i = 0
  while i < lower.len:
    let ch = lower[i]
    if ch in {' ', '\t', '\n', ',', ';', '.', '!', '?'}:
      if symbols.len == 0 or symbols[^1] != "_":
        symbols.add "_"
      inc i
      continue
    if i + 1 < lower.len:
      let di = lower[i .. i + 1]
      if di in ["oo", "ou", "ow"]:
        symbols.add "u:"
        i += 2
        continue
      elif di in ["ee", "ea"]:
        symbols.add "i:"
        i += 2
        continue
      elif di in ["sh", "ch"]:
        symbols.add "S"
        i += 2
        continue
      elif di == "th":
        symbols.add "t"
        i += 2
        continue
    case ch
    of 'p', 'b', 'm': symbols.add $ch
    of 'f', 'v': symbols.add $ch
    of 'o', 'u', 'w': symbols.add "oU"
    of 'a': symbols.add "A:"
    of 'e': symbols.add "E"
    of 'i', 'y': symbols.add "I"
    of 'r', 's', 'z', 'k', 'l', 'n', 'd', 'g', 't', 'h': symbols.add $ch
    else:
      if ch in {'a'..'z'}: symbols.add "t"
    inc i
  if symbols.len == 0:
    symbols = @["A:", "_"]
  var phones = newSeqOfCap[Phone](symbols.len + 1)
  # A silent read-through has no signal. Give vowels more room than stops
  # and respect the requested duration even for a very short pickup.
  func units(sym:string):int =
    case sym
    of "A:", "oU", "u:", "E", "I", "i:": 5
    of "s", "S", "f", "v", "z", "m", "n": 3
    else: 2
  var total, elapsed: int
  for sym in symbols: total += units(sym)
  for sym in symbols:
    let tk = elapsed * safeDur div total
    if phones.len == 0 or tk > phones[^1].tick:
      phones.add (tk, sym)
    elapsed += units(sym)
  let trk = speechTrack(phones, safeDur)
  var accents: seq[VocalAccent]
  let words = line.splitWhitespace()
  let accentCount = clamp(words.len, 1, 3)
  let inflections = [Inflection.offer, Inflection.insist, Inflection.qualify]
  for k in 0 ..< accentCount:
    let frac = (float32(k) + 0.35'f32) / float32(accentCount)
    let tk = clamp(int(round(frac * float32(safeDur))), 0, safeDur - 1)
    if accents.len == 0 or tk > accents[^1].tick:
      accents.add VocalAccent(
        tick: tk,
        gesture: inflections[k mod inflections.len],
        weight: 0.72'f32,
        level: 0.78'f32,
        slope: if (k and 1) == 0: 1.4'f32 else: -1.2'f32,
      )
  var beats = newSeqOfCap[SpeechBeat](accents.len)
  for a in accents:
    beats.add inflect(a.tick, a.gesture, a.weight)
  let pros = Prosody(accents: accents, motion: speechMotion(beats), pause: (0, 0))
  (trk, pros)

proc vesselRestCenter(v: ComposedVesselEntry): Vec3 =
  if v.hasStaticPos:
    let p = v.site.worldPoint(localPoint(v.staticPos[0], v.staticPos[1] + v.spec.boundsCenter[1], v.staticPos[2]))
    return p.rawVec3
  let worldPose = composeMountWorldPose(v.site) * v.poseAt(Tick(0))
  apply(worldPose, localPoint(0'f32, v.spec.boundsCenter[1], 0'f32)).rawVec3

proc resolveVesselByName(sc: ComposedScene, name: string): int =
  for i, v in sc.namedVessels:
    if v.name == name: return i
  -1

proc resolveGrabMode(spec: PropSpec, hand: string): GraspMode =
  let h = hand.toLowerAscii()
  let hasHandle = spec.handleTorus.hasHandle
  if h in ["left", "l", "lefthand", "lefthandle"]:
    if hasHandle: leftHandle else: leftHand
  elif h in ["both", "bothhands"]:
    bothHands
  else:
    if hasHandle: rightHandle else: rightHand

proc adjustReachStop(sc: ComposedScene, stopPos, propCenter: Vec3, hand: string): tuple[pos: Vec3, yaw: float32] =
  let dx = propCenter[0] - stopPos[0]
  let dz = propCenter[2] - stopPos[2]
  let horiz = hypot(dx, dz)
  var fwd: Vec3
  if horiz > 1e-4'f32:
    fwd = vec3(dx / horiz, 0'f32, dz / horiz)
  else:
    fwd = vec3(0'f32, 0'f32, 1'f32)
  let yawAngle = arctan2(fwd[0], fwd[2])
  var pos = stopPos
  if horiz < 0.30'f32 or horiz > 0.45'f32:
    let rightVec = vec3(-fwd[2], 0'f32, fwd[0])
    let sideBias = if hand.toLowerAscii() in ["left", "l"]: 0.06'f32 else: -0.06'f32
    let p = propCenter - fwd * 0.40'f32 + rightVec * sideBias
    pos = vec3(p[0], sc.groundY(p[0], p[2], stopPos[1]), p[2])
  else:
    pos[1] = sc.groundY(pos[0], pos[2], stopPos[1])
  (pos, yawAngle)

proc ensureCastCompiled*(sc: ComposedScene, durationHint = Tick(0)) =
  ## Idempotently compile all `castActors` into `StagePlan`s + live 3D `SloshTrack`s
  ## (lazily deferring heavy XPBD `rehearseStage` cloth/body bakes until first render).
  if sc == nil: return
  if not sc.castDirty and int64(durationHint) <= int64(sc.compiledDuration):
    return

  var targetDurTicks = max(int64(durationHint), int64(sc.compiledDuration))
  for s in sc.stage.shots:
    targetDurTicks = max(targetDurTicks, int64(s.startTick) + 48000'i64)
  for v in sc.namedVessels:
    targetDurTicks = max(targetDurTicks, int64(v.duration))
  for a in sc.castActors:
    for w in a.walks:
      targetDurTicks = max(targetDurTicks, int64(sec(w.toSec)) + 24000'i64)
    for g in a.grabs:
      targetDurTicks = max(targetDurTicks, int64(sec(g.atSec)) + 72000'i64)
    for d in a.dialogues:
      targetDurTicks = max(targetDurTicks, int64(sec(d.atSec + d.durationSec)) + 24000'i64)
  if targetDurTicks < 48000'i64:
    targetDurTicks = 48000'i64

  sc.compiledCast.setLen(0)
  sc.grabbedVesselOwners.clear()
  sc.freeVesselSlosh.clear()

  type
    CastEventKind = enum
      cekLook, cekWalk, cekGrab, cekSip
    CastEvent = object
      atSec: float32
      kind: CastEventKind
      idx: int

  for actorIdx, entry in sc.castActors:
    var b: StageBuilder[ComposeSoloActor, ComposeSoloProp, ComposeSoloView]
    if sc.groundHeightFn != nil:
      let gfn = sc.groundHeightFn
      b.setHeightFn(proc(x, z: float32): float32 {.closure.} = gfn(x, z))

    var startPos = entry.startPos
    startPos[1] = sc.groundY(startPos[0], startPos[2], startPos[1])
    var startYaw = resolveFacingYaw(startPos, entry.facing)

    # Check if actor grabs immediately with no preceding walk; orient toward prop for clean reach
    if entry.walks.len == 0 and entry.grabs.len > 0:
      let vIdx = sc.resolveVesselByName(entry.grabs[0].propName)
      if vIdx >= 0:
        let restC = vesselRestCenter(sc.namedVessels[vIdx])
        let adj = sc.adjustReachStop(startPos, restC, entry.grabs[0].hand)
        startPos = adj.pos
        startYaw = adj.yaw

    b.castAt(csaActor, entry.preset.stageRole(startPos, startYaw), entry.preset.profile)
    if sc.stage.pristine or entry.still: b.holdsStill(csaActor)

    var propMap = initTable[string, ComposeSoloProp]()
    var slotToProp = initTable[ComposeSoloProp, string]()
    var nextSlot = 0
    for g in entry.grabs:
      if g.propName in propMap: continue
      if nextSlot > ord(high(ComposeSoloProp)):
        raise newException(ValueError, "Actor `" & entry.name & "` exceeds max 4 grabbed props")
      let vIdx = sc.resolveVesselByName(g.propName)
      if vIdx < 0:
        raise newException(ValueError, "Actor `" & entry.name & "` cannot grab unknown prop `" & g.propName & "`")
      if g.propName in sc.grabbedVesselOwners:
        raise newException(ValueError, "Prop `" & g.propName & "` is already claimed by another actor")
      let slot = ComposeSoloProp(nextSlot)
      inc nextSlot
      propMap[g.propName] = slot
      slotToProp[slot] = g.propName
      sc.grabbedVesselOwners[g.propName] = actorIdx
      let v = sc.namedVessels[vIdx]
      b.bindProp(slot, v.spec)
      b.resting(slot, vesselRestCenter(v))

    for k in nextSlot .. ord(high(ComposeSoloProp)):
      b.resting(ComposeSoloProp(k), vec3(0'f32, -100'f32, 0'f32))

    b.cutTo(csvMain)

    var events: seq[CastEvent]
    for i, lk in entry.looks:
      events.add CastEvent(atSec: lk.atSec, kind: cekLook, idx: i)
    for i, wk in entry.walks:
      events.add CastEvent(atSec: wk.fromSec, kind: cekWalk, idx: i)
    for i, gr in entry.grabs:
      events.add CastEvent(atSec: gr.atSec, kind: cekGrab, idx: i)
    for i, sp in entry.sips:
      events.add CastEvent(atSec: sp.atSec, kind: cekSip, idx: i)
    events.sort(proc(a, b: CastEvent): int =
      result = cmp(a.atSec, b.atSec)
      if result == 0:
        result = cmp(ord(a.kind), ord(b.kind))
    )

    var knots: seq[TimeWarpKnot] = @[(0'i64, 0'i64)]
    var lastSceneTick = 0'i64
    proc addKnot(sTick, pTick: int64) =
      if sTick > knots[^1].sceneTick and pTick >= knots[^1].planTick:
        knots.add (sTick, pTick)
      elif sTick == knots[^1].sceneTick and pTick > knots[^1].planTick:
        knots[^1].planTick = pTick

    proc advanceSceneGap(targetSceneTick: int64) =
      if targetSceneTick > lastSceneTick:
        let gap = targetSceneTick - lastSceneTick
        b.pauseFor(float64(gap) / 48000.0)
        lastSceneTick = targetSceneTick
        addKnot(lastSceneTick, int64(b.stageDuration))

    var curPos = startPos
    var curYaw = startYaw
    for evIdx, ev in events:
      case ev.kind
      of cekLook:
        let lk = entry.looks[ev.idx]
        let sTick = int64(sec(lk.atSec))
        if sTick > lastSceneTick:
          advanceSceneGap(sTick)
        if lk.hasTargetName:
          if lk.targetName in propMap:
            b.notices(csaActor, propMap[lk.targetName])
          else:
            let vIdx = sc.resolveVesselByName(lk.targetName)
            if vIdx >= 0:
              b.looksAt(csaActor, vesselRestCenter(sc.namedVessels[vIdx]))
            else:
              var resolved = false
              for other in sc.castActors:
                if other.name == lk.targetName:
                  let oy = sc.groundY(other.startPos[0], other.startPos[2], other.startPos[1])
                  b.looksAt(csaActor, vec3(other.startPos[0], oy + 1.55'f32, other.startPos[2]))
                  resolved = true
                  break
              if not resolved:
                for anc in sc.stage.anchors:
                  if anc.name == lk.targetName:
                    b.looksAt(csaActor, anc.mount.worldPoint(localPoint(0, 0, 0)).rawVec3)
                    resolved = true
                    break
              if not resolved:
                raise newException(ValueError, "Unknown lookAt target `" & lk.targetName & "`")
        else:
          b.looksAt(csaActor, lk.targetPos)

      of cekWalk:
        let wk = entry.walks[ev.idx]
        let sStart = int64(sec(wk.fromSec))
        if sStart > lastSceneTick:
          advanceSceneGap(sStart)
        var dest = wk.to
        dest[1] = sc.groundY(dest[0], dest[2], dest[1])
        var destYaw =
          if hypot(dest[0] - curPos[0], dest[2] - curPos[2]) > 0.02'f32:
            arctan2(dest[0] - curPos[0], dest[2] - curPos[2])
          else:
            curYaw
        # Look ahead: if the next action is a grab, orient and align within natural arm reach!
        for j in (evIdx + 1) ..< events.len:
          if events[j].kind == cekWalk: break
          if events[j].kind == cekGrab:
            let nextGrab = entry.grabs[events[j].idx]
            let vIdx = sc.resolveVesselByName(nextGrab.propName)
            if vIdx >= 0:
              let restC = vesselRestCenter(sc.namedVessels[vIdx])
              let adj = sc.adjustReachStop(dest, restC, nextGrab.hand)
              dest = adj.pos
              destYaw = adj.yaw
            break
        if hypot(dest[0] - curPos[0], dest[2] - curPos[2]) > 0.01'f32 or abs(destYaw - curYaw) > 0.02'f32:
          b.walkTo(csaActor, stageMarkAt(dest, destYaw))
          curPos = dest
          curYaw = destYaw
          let planEnd = int64(b.stageDuration)
          let desiredSceneEnd = int64(sec(wk.toSec))
          let sEnd = if desiredSceneEnd > lastSceneTick: desiredSceneEnd else: lastSceneTick + max(4800'i64, planEnd - knots[^1].planTick)
          lastSceneTick = sEnd
          addKnot(lastSceneTick, planEnd)

      of cekGrab:
        let gr = entry.grabs[ev.idx]
        let sGrab = int64(sec(gr.atSec))
        if sGrab > lastSceneTick:
          advanceSceneGap(sGrab)
        let planBefore = int64(b.stageDuration)
        let slot = propMap[gr.propName]
        let vIdx = sc.resolveVesselByName(gr.propName)
        let gripMode = resolveGrabMode(sc.namedVessels[vIdx].spec, gr.hand)
        b.picksUp(csaActor, slot, grip = gripMode, seconds = 0.72)
        let planAfter = int64(b.stageDuration)
        lastSceneTick += max(1'i64, planAfter - planBefore)
        addKnot(lastSceneTick, planAfter)

      of cekSip:
        let sp = entry.sips[ev.idx]
        let sSip = int64(sec(sp.atSec))
        if sSip > lastSceneTick:
          advanceSceneGap(sSip)
        let planBefore = int64(b.stageDuration)
        let slot = propMap[sp.propName]
        b.sips(csaActor, slot, seconds = float64(sp.durationSec), tiltDeg = sp.tiltDeg)
        let planAfter = int64(b.stageDuration)
        lastSceneTick += max(1'i64, planAfter - planBefore)
        addKnot(lastSceneTick, planAfter)

    let tailGap = max(24000'i64, targetDurTicks - lastSceneTick)
    b.pauseFor(float64(tailGap) / 48000.0)
    lastSceneTick += tailGap
    addKnot(lastSceneTick, int64(b.stageDuration))

    # Keep dialogue on the original recording clock through walking, stops
    # and holds. Mapping just the endpoints stretches individual syllables.
    if entry.dialogues.len > 0:
      var sortedDlg = entry.dialogues
      sortedDlg.sort(proc(a, b: CastDialogueAction): int = cmp(a.atSec, b.atSec))
      var lines = newSeqOfCap[ActorLine[ComposeSoloActor]](sortedDlg.len)
      for d in sortedDlg:
        let at = int(sec(d.atSec))
        if d.take.sampleCount > 0:
          lines.add actorLine(csaActor, at, d.take)
        else:
          let (trk, pros) = rehearseText(d.line, int(sec(d.durationSec)))
          lines.add actorLine(csaActor, at, pros, trk)
      b.reading(lines, knots)

    let plan = finishStage(b)
    let planMaxTick = max(0'i64, int64(plan.stageDuration) - 1)
    let savedPlan = plan
    let savedKnots = knots
    let sloshDur = Tick(max(targetDurTicks, lastSceneTick))
    var sloshTracks = initTable[string, SloshTrack]()
    for vName, cpSlot in propMap.pairs:
      let vIdx = sc.resolveVesselByName(vName)
      let v = sc.namedVessels[vIdx]
      if v.spec.hasCavity:
        let savedSlot = cpSlot
        let savedShocks = v.shocks
        sloshTracks[vName] = recordContainerSlosh(
          v.spec,
          proc(t: Tick): Pose {.closure.} =
            var p = savedPlan.propPose(savedSlot, mapSceneToPlan(savedKnots, t, planMaxTick))
            if savedShocks.len > 0:
              let s = float32(int64(t)) / 48000.0'f32
              var dx = 0.0'f32
              var dz = 0.0'f32
              for sh in savedShocks:
                if s >= sh.atSec and s <= sh.atSec + sh.durationSec:
                  let dt = s - sh.atSec
                  let env = sin(clamp(dt / sh.durationSec, 0'f32, 1'f32) * PI.float32)
                  dx += sh.amplitude[0] * sin(dt * 11.5'f32) * env
                  dz += sh.amplitude[2] * cos(dt * 10.5'f32) * env
              if dx != 0.0'f32 or dz != 0.0'f32:
                p = moveBy(dx, 0.0'f32, dz) * p
            p,
          sloshDur,
          stepTicks = v.stepTicks,
        )

    sc.compiledCast.add CompiledCastActor(
      name: entry.name,
      preset: entry.preset,
      plan: plan,
      timeKnots: knots,
      propMap: propMap,
      slotToProp: slotToProp,
      sloshTracks: sloshTracks,
      takeBaked: false,
    )

  # Pre-record slosh for any ungrabbed dynamic/static named vessels
  for v in sc.namedVessels:
    if v.name in sc.grabbedVesselOwners: continue
    if not v.spec.hasCavity: continue
    let dur = if int64(v.duration) > 0: v.duration else: Tick(targetDurTicks)
    let sitePose = composeMountWorldPose(v.site)
    let savedPoseAt = v.poseAt
    let savedStatic = v.staticPos
    let worldPoseAt = proc(t: Tick): Pose =
      if savedPoseAt != nil: sitePose * savedPoseAt(t)
      else: sitePose * moveBy(savedStatic[0], savedStatic[1], savedStatic[2])
    sc.freeVesselSlosh[v.name] = recordContainerSlosh(v.spec, worldPoseAt, dur, stepTicks = v.stepTicks)

  sc.compiledDuration = Tick(targetDurTicks)
  sc.castDirty = false

proc compileEdit*(sc: ComposedScene): Edit =
  ## Compile `sc` (including cast blocking, mounted `WorldEnvironment`, and camera cuts)
  ## into an `effects.Edit` preserving exact cut boundaries for temporal denoising.
  if sc == nil:
    raise newException(ValueError, "compileEdit requires a non-nil ComposedScene")
  sc.ensureCastCompiled()
  sc.stage.compileEdit()

proc actorPoseAt*(sc: ComposedScene, name: string, t: Tick): StagePose =
  ## Query an actor's solved 3D `StagePose` (grounded placement, wrist IK, gaze, lip articulation) at `t`.
  if sc == nil:
    raise newException(ValueError, "actorPoseAt requires a non-nil ComposedScene")
  sc.ensureCastCompiled(durationHint = Tick(int64(t) + 24000'i64))
  for a in sc.compiledCast:
    if a.name == name:
      let maxTick = max(0'i64, int64(a.plan.stageDuration) - 1)
      let planTick = mapSceneToPlan(a.timeKnots, t, maxTick)
      return a.plan.stageAt(csaActor, planTick)
  raise newException(ValueError, "Unknown actor `" & name & "`")

proc vesselPoseAt*(sc: ComposedScene, name: string, t: Tick): Pose =
  ## Query the 6-DOF world pose of named vessel `name` at tick `t` (tracking the carrying hand if grabbed).
  if sc == nil:
    raise newException(ValueError, "vesselPoseAt requires a non-nil ComposedScene")
  sc.ensureCastCompiled(durationHint = Tick(int64(t) + 24000'i64))
  if name in sc.grabbedVesselOwners:
    let a = sc.compiledCast[sc.grabbedVesselOwners[name]]
    let maxTick = max(0'i64, int64(a.plan.stageDuration) - 1)
    let planTick = mapSceneToPlan(a.timeKnots, t, maxTick)
    return a.plan.propPose(a.propMap[name], planTick)
  let vIdx = sc.resolveVesselByName(name)
  if vIdx < 0:
    raise newException(ValueError, "Unknown vessel `" & name & "`")
  let v = sc.namedVessels[vIdx]
  if v.poseAt != nil:
    composeMountWorldPose(v.site) * v.poseAt(t)
  else:
    composeMountWorldPose(v.site) * moveBy(v.staticPos[0], v.staticPos[1], v.staticPos[2])

proc vesselSloshAt*(sc: ComposedScene, name: string, t: Tick): SloshSample =
  ## Query the live 3D slosh state (`slopeX`, `slopeZ`, `ripple`, `waveEnergy`) of named vessel `name` at `t`.
  if sc == nil:
    raise newException(ValueError, "vesselSloshAt requires a non-nil ComposedScene")
  sc.ensureCastCompiled(durationHint = Tick(int64(t) + 24000'i64))
  if name in sc.grabbedVesselOwners:
    let a = sc.compiledCast[sc.grabbedVesselOwners[name]]
    if name in a.sloshTracks:
      return sloshAt(a.sloshTracks[name], t)
  if name in sc.freeVesselSlosh:
    return sloshAt(sc.freeVesselSlosh[name], t)
  default(SloshSample)

# ---------------------------------------------------------------------------
# 5. Automated Verification (`verify`), Merged Audio (`compileAudio`) & Render
# ---------------------------------------------------------------------------

proc verify*(
    sc: ComposedScene,
    sampleFrames: openArray[int] = [0, 24, 48, 72, 96],
    fps = 24,
    maxHoverM = 0.0005'f32,
    minClearanceGap = 0.0'f32
): ComposedVerification =
  ## Run automated grounding hover (< 0.5 mm) and topology-aware `auditMorphClearance`
  ## checks across every registered transformer at `sampleFrames`.
  if sc == nil:
    raise newException(ValueError, "verify requires a non-nil ComposedScene")
  if fps <= 0:
    raise newException(ValueError, "verify requires fps > 0")
  if not (isFinite(maxHoverM) and maxHoverM >= 0'f32):
    raise newException(ValueError, "verify requires finite nonnegative maxHoverM")

  let ticksPerFrame = 48000'i64 div int64(fps)
  result.checkedFrames = sampleFrames.len
  result.checkedTransformers = sc.transformers.len
  result.maxHoverErrorM = 0'f32

  for tr in sc.transformers:
    let recipeDur = int64(tr.recipe.stepTicks) * int64(tr.recipe.steps)
    for frame in sampleFrames:
      let rawTick = max(0'i64, int64(frame) * ticksPerFrame)
      let clampedTick =
        if recipeDur > 0'i64: min(rawTick, recipeDur)
        else: rawTick
      let t = Tick(clampedTick)
      let g = solveGroundedPose(tr.ground, tr.recipe, tr.take, t, tr.upperBodyParts)
      let hoverErr = abs(g.lowestSupportY - tr.ground.floorY)
      if hoverErr > result.maxHoverErrorM:
        result.maxHoverErrorM = hoverErr
      if hoverErr > maxHoverM:
        result.groundingIssues.add GroundingIssue(
          transformerName: tr.name,
          frame: frame,
          tick: t,
          hoverErrorM: hoverErr,
          activeSupport: g.activeSupport)

      if tr.shell.zones.len > 0:
        var tmpArt: Sculpture
        let tagged = tmpArt.emitVehicleShell(tr.site, tr.shell, tr.recipe, g.poses, t)
        let rep = auditMorphClearance(tagged, tr.recipe, minGap = minClearanceGap)
        if not rep.ok:
          result.clearanceIssues.add ClearanceFrameIssue(
            transformerName: tr.name,
            frame: frame,
            tick: t,
            violations: rep.violations)

  result.ok = result.groundingIssues.len == 0 and result.clearanceIssues.len == 0
  let hoverMm = formatFloat(result.maxHoverErrorM * 1000.0'f32, ffDecimal, 3)
  if result.ok:
    result.summary = "PASS: " & $result.checkedTransformers & " transformer(s), " &
      $result.checkedFrames & " frames, max hover " & hoverMm & " mm, 0 clearance violations"
  else:
    result.summary = "FAIL: " & $result.groundingIssues.len & " grounding issue(s) (max hover " &
      hoverMm & " mm), " & $result.clearanceIssues.len & " clearance frame issue(s)"

proc syntheticSourceForPanDist(stage: SceneStage, t: Tick, pan, dist: float32): Point[World] =
  let (eye, aim) =
    if stage != nil and stage.shots.len > 0:
      let s = stage.activeShotAt(t)
      (s.eye(t), s.aim(t))
    else:
      (worldPoint(0, 1.5, 3.0), worldPoint(0, 0.5, 0))
  let up = vec3(0'f32, 1'f32, 0'f32)
  let right = unit(cross((aim - eye).rawVec3, up))
  let fwd = unit(cross(up, right))
  let clampedPan = clamp(pan, -1'f32, 1'f32)
  let d = max(0'f32, dist)
  let ortho = sqrt(max(0'f32, 1'f32 - clampedPan * clampedPan))
  let offset = right * (clampedPan * d) + fwd * (ortho * d)
  let p = eye.rawVec3 + offset
  worldPoint(p[0], p[1], p[2])

proc compileAudio*(sc: ComposedScene, duration: Tick): SoundStage =
  ## Merge all scene sound sources (`rigidAudio`, `vesselAudio`, `vfxBursts`,
  ## registered fracture impacts, cast footsteps/grips + carried vessel slosh,
  ## outdoor `WorldEnvironment` ambiance, and every transformer's `compileMorphSound`
  ## + `groundedContactEvents`) into ONE camera-tracked 48 kHz `SoundStage`.
  if sc == nil:
    raise newException(ValueError, "compileAudio requires a non-nil ComposedScene")
  sc.ensureCastCompiled(durationHint = duration)
  result = sc.stage.compileSoundStage(duration)
  let durTicks = int64(duration)

  # 1. Fracture destruction impacts
  for fb in sc.fractures:
    result.addFractureFoley(
      fb.take,
      materialTag = fb.foleyMaterial,
      minImpulse = fb.minImpulse,
      debounceTicks = fb.debounceTicks,
      mic = sc.stage.listenerAt(Tick(0)),
      rootMount = fb.site)

  # 2. Aggregated control-curve table so multi-source tracks stay strictly tick-ordered.
  type CurveSample = object
    level: float32
    pan: float32
    dist: float32
    bestLevel: float32

  var mergedCurves = initTable[string, Table[int64, CurveSample]]()
  var curveOrder: seq[string]

  proc absorbSubStage(dest: var SoundStage, sub: SoundStage, impactPrefix = "") =
    let sheet = sub.cueSheet()
    for h in sheet["impacts"]:
      let tk = h["tick"].getBiggestInt
      if tk < 0'i64 or tk >= durTicks: continue
      let id = impactPrefix & h["id"].getStr
      let imp = float32(h["impulse"].getFloat)
      let pan = float32(h["pan"].getFloat)
      let dist = float32(h["distance"].getFloat)
      let t = Tick(tk)
      let mic = sc.stage.listenerAt(t)
      let src = syntheticSourceForPanDist(sc.stage, t, pan, dist)
      dest.impact(id, t, max(0.0'f32, imp), mic, src)
    for key, arr in sheet["controls"].pairs:
      if key notin mergedCurves:
        curveOrder.add key
        mergedCurves[key] = initTable[int64, CurveSample]()
      for ptNode in arr:
        let tk = ptNode[0].getBiggestInt
        if tk < 0'i64 or tk >= durTicks: continue
        let lvl = float32(ptNode[1].getFloat)
        let pan = float32(ptNode[2].getFloat)
        let dist = float32(ptNode[3].getFloat)
        if tk notin mergedCurves[key]:
          mergedCurves[key][tk] = CurveSample(level: lvl, pan: pan, dist: dist, bestLevel: lvl)
        else:
          var prev = mergedCurves[key][tk]
          prev.level += lvl
          if lvl > prev.bestLevel:
            prev.bestLevel = lvl
            prev.pan = pan
            prev.dist = dist
          mergedCurves[key][tk] = prev

  # 2a. Transformer grounding impacts + morph actuator curves & detent/seat impacts
  for tr in sc.transformers:
    if not tr.autoSound: continue
    for c in tr.groundEvents:
      let tk = int64(c.tick)
      if tk < 0'i64 or tk >= durTicks: continue
      let mic = sc.stage.listenerAt(c.tick)
      let src = tr.site.worldPoint(localPoint(c.worldPos[0], c.worldPos[1], c.worldPos[2]))
      result.impact("ground." & tr.name & "." & c.name, c.tick, max(0.01'f32, c.impulse), mic, src)

    if tr.morph.tracks.len > 0:
      let savedTr = tr
      let poseAtIdx = proc(idx: int, t: Tick): Pose =
        solveGroundedPose(savedTr.ground, savedTr.recipe, savedTr.take, t, savedTr.upperBodyParts).poses[idx]
      let listenerFn = proc(t: Tick): Listener =
        sc.stage.listenerAt(t)
      let morphStage = compileMorphSound(savedTr.morph, savedTr.recipe, poseAtIdx, listenerFn)
      absorbSubStage(result, morphStage, impactPrefix = "morph." & tr.name & ".")

  # 2b. Cast actor footsteps, prop grips, and live carried-vessel slosh foley
  for actor in sc.compiledCast:
    let actorMaxPlan = max(0'i64, int64(actor.plan.stageDuration) - 1)
    for h in actor.plan.contacts:
      let sceneHitTick = mapPlanToScene(actor.timeKnots, h.at)
      let tk = int64(sceneHitTick)
      if tk < 0'i64 or tk >= durTicks: continue
      var soundId = h.id
      if soundId == "sole":
        soundId = "sole." & actor.name
      elif soundId.startsWith("grip.") or soundId.startsWith("set."):
        let dotPos = soundId.find('.')
        let prefix = soundId[0 .. dotPos]
        let slotName = soundId[dotPos + 1 .. ^1]
        for slot, propName in actor.slotToProp.pairs:
          if $slot == slotName:
            soundId = prefix & propName
            break
      let mic = sc.stage.listenerAt(sceneHitTick)
      result.impact(soundId, sceneHitTick, h.strength, mic, Point[World](h.point))

    for vName, cpSlot in actor.propMap.pairs:
      if vName notin actor.sloshTracks: continue
      let vIdx = sc.resolveVesselByName(vName)
      if vIdx < 0: continue
      let v = sc.namedVessels[vIdx]
      var clampedTrack = actor.sloshTracks[vName]
      if int64(clampedTrack.duration) > durTicks:
        clampedTrack.duration = duration
      var sub = soundStage(duration)
      let mic = sc.stage.listenerAt(Tick(0))
      let savedActor = actor
      let savedSlot = cpSlot
      sub.addSloshFoley(
        v.spec,
        clampedTrack,
        proc(t: Tick): Pose {.closure.} =
          savedActor.plan.propPose(savedSlot, mapSceneToPlan(savedActor.timeKnots, t, actorMaxPlan)),
        mic = mic,
        splashEnergyThreshold = v.splashEnergyThreshold,
      )
      absorbSubStage(result, sub)

  # 2c. Ungrabbed named vessels slosh foley
  for v in sc.namedVessels:
    if v.name in sc.grabbedVesselOwners: continue
    if not v.spec.hasCavity or v.name notin sc.freeVesselSlosh: continue
    var clampedTrack = sc.freeVesselSlosh[v.name]
    if int64(clampedTrack.duration) > durTicks:
      clampedTrack.duration = duration
    let sitePose = composeMountWorldPose(v.site)
    let savedPoseAt = v.poseAt
    let savedStatic = v.staticPos
    let worldPoseAt = proc(t: Tick): Pose =
      if savedPoseAt != nil: sitePose * savedPoseAt(t)
      else: sitePose * moveBy(savedStatic[0], savedStatic[1], savedStatic[2])
    var sub = soundStage(duration)
    sub.addSloshFoley(v.spec, clampedTrack, worldPoseAt,
                      mic = sc.stage.listenerAt(Tick(0)),
                      splashEnergyThreshold = v.splashEnergyThreshold)
    absorbSubStage(result, sub)

  # 2d. Mounted WorldEnvironment ambient sound beds & drips
  let durSec = float32(durTicks) / 48000'f32
  for wa in sc.worldAudio:
    if durSec <= 0'f32: continue
    var sub = soundStage(duration)
    let stepSec = 0.25'f32
    let steps = max(1, int(ceil(durSec / stepSec)))
    let windMag = length(wa.wind)
    for i in 0 ..< steps:
      let s = min(durSec - 0.01'f32, float32(i) * stepSec)
      let t = Tick(int64(round(max(0'f32, s) * 48000'f32)))
      let mic = sc.stage.listenerAt(t)
      let airOrigin = worldPoint(0'f32, 2.0'f32, -2.0'f32)
      if wa.sound.airGain > 0'f32:
        sub.control("cavernAir", t, wa.sound.airGain * (0.85'f32 + 0.15'f32 * sin(s * 0.9'f32)), mic, airOrigin)
      if wa.sound.windGain > 0'f32 and windMag > 0'f32:
        sub.control("windBed", t, wa.sound.windGain * clamp(windMag * 0.35'f32, 0.1'f32, 1.0'f32), mic, airOrigin)
    if wa.sound.dripRateHz > 0'f32:
      var seed = wa.sound.seed xor 0x9e3779b9'u32
      var tSec = 0.35'f32
      while tSec < durSec - 0.15'f32:
        seed = seed * 1664525'u32 + 1013904223'u32
        let u1 = float32((seed shr 8) and 0xFFFF'u32) / 65535'f32
        seed = seed * 1664525'u32 + 1013904223'u32
        let u2 = float32((seed shr 8) and 0xFFFF'u32) / 65535'f32
        let tTick = Tick(int64(round(tSec * 48000'f32)))
        let mic = sc.stage.listenerAt(tTick)
        let dripPos = worldPoint((u1 - 0.5'f32) * 5.2'f32, 0.05'f32, (u2 - 0.5'f32) * 6.5'f32 - 1.0'f32)
        sub.impact("stoneDrip", tTick, 0.25'f32 + 0.45'f32 * u1, mic, dripPos)
        tSec += (0.55'f32 + 0.9'f32 * u2) / wa.sound.dripRateHz
    absorbSubStage(result, sub)

  # Emit aggregated control curves in strictly ascending tick order.
  for key in curveOrder:
    var ticks = newSeqOfCap[int64](mergedCurves[key].len)
    for tk in mergedCurves[key].keys:
      ticks.add tk
    ticks.sort()
    for tk in ticks:
      let s = mergedCurves[key][tk]
      let t = Tick(tk)
      let mic = sc.stage.listenerAt(t)
      let src = syntheticSourceForPanDist(sc.stage, t, s.pan, s.dist)
      result.control(key, t, max(0'f32, s.level), mic, src)

proc exportCueSheet*(sc: ComposedScene, fps = 24, duration = Tick(0)): CueSheet =
  ## Compile `sc` into a canonical `sculpt.cues.v1` `CueSheet` uniting camera shots,
  ## VFX bursts, merged 48 kHz audio impacts, and frame-sampled scene channels.
  if sc == nil:
    raise newException(ValueError, "exportCueSheet requires a non-nil ComposedScene")
  if fps <= 0:
    raise newException(ValueError, "exportCueSheet requires fps > 0")
  let effDur =
    if int64(duration) > 0: duration
    else: secs(sc.durationSec())
  let effSec = max(1.0'f32 / float32(fps), float32(int64(effDur)) / 48000'f32)
  let totalFrames =
    if int64(duration) <= 0 and sc.hasStory:
      max(1, frameCount(sc.stage.storyPlan, fps = fps))
    else:
      max(1, int(round(float64(effSec) * float64(fps))))
  result = newCueSheet(sc.name, fps = fps, frames = totalFrames)

  # 1. Camera shots as half-open [firstFrame, pastFrame) intervals
  if sc.stage.shots.len > 0:
    var ordered = sc.stage.shots
    ordered.sort(proc(a, b: StageShot): int = cmp(int64(a.startTick), int64(b.startTick)))
    let ticksPerFrame = max(1'i64, 48000'i64 div int64(fps))
    for i, s in ordered:
      let firstF = max(0, int(int64(s.startTick) div ticksPerFrame))
      let nextF =
        if i + 1 < ordered.len:
          max(firstF + 1, int(int64(ordered[i + 1].startTick) div ticksPerFrame))
        else:
          max(firstF + 1, totalFrames)
      let mm = if s.mm > 0'f32: s.mm else: 35'f32
      result.addShot(s.name, firstF, nextF, lensMm = mm)
  else:
    result.addShot("main", 0, totalFrames, lensMm = 35'f32)

  # 2. VFX bursts (direct world coordinates + strength)
  var burstKeys = initTable[string, bool]()
  for b in sc.stage.vfxBursts:
    let tSec = float32(int64(b.triggerTick)) / 48000'f32
    result.addImpact(
      kind = "vfx_burst",
      source = b.foleyTag,
      target = "scene",
      tSec = tSec,
      pos = b.origin.rawVec3,
      normal = vec3(0'f32, 1'f32, 0'f32),
      strength = b.impulse,
    )
    burstKeys["vfx." & b.foleyTag & "@" & $int64(b.triggerTick)] = true

  # 3. Audio impacts from compileAudio (skipping duplicate vfx.* entries already emitted)
  let audioStage = sc.compileAudio(effDur)
  let audioSheet = audioStage.cueSheet()
  if audioSheet.hasKey("impacts") and audioSheet["impacts"].kind == JArray:
    for h in audioSheet["impacts"]:
      let id = h["id"].getStr
      let tk = h["tick"].getBiggestInt
      if (id & "@" & $tk) in burstKeys:
        continue
      let tSec = float32(tk) / 48000'f32
      let imp = max(0'f32, float32(h["impulse"].getFloat))
      let pan = float32(h["pan"].getFloat)
      let dist = float32(h["distance"].getFloat)
      let srcPt = syntheticSourceForPanDist(sc.stage, Tick(tk), pan, dist)
      let dotIdx = id.find('.')
      let kind = if dotIdx > 0: id[0 ..< dotIdx] else: id
      let srcName = if dotIdx > 0 and dotIdx + 1 < id.len: id[dotIdx + 1 .. ^1] else: id
      result.addImpact(
        kind = kind,
        source = srcName,
        target = "scene",
        tSec = tSec,
        pos = srcPt.rawVec3,
        normal = vec3(0'f32, 1'f32, 0'f32),
        strength = imp,
      )

  # 4. Sampled scene scalar channels at `fps`
  let ticksPerFrame = 48000'i64 div int64(fps)
  for ch in sc.stage.channels:
    if ch.track == nil or ch.name.len == 0: continue
    var samples = newSeqOfCap[float32](totalFrames)
    for f in 0 ..< totalFrames:
      samples.add ch.track(Tick(int64(f) * ticksPerFrame))
    result.setCurve(ch.name, samples)

proc bakeRig*(plan: Recipe, cacheDir: string, name = "rig"): RigidTake =
  ## Write `plan` to `<cacheDir>/<name>_plan.json`, invoke the pinned `nim-physics`
  ## baker (`SCULPT_BAKER`, defaulting to `build/rigid/bake`), and return the baked `RigidTake`.
  createDir(cacheDir)
  let planPath = cacheDir / (name & "_plan.json")
  let takePath = cacheDir / (name & "_take.json")
  let baker = getEnv("SCULPT_BAKER", "build/rigid/bake")
  plan.writePlan(planPath)
  let cmd = quoteShell(baker) & " " & quoteShell(planPath) & " " & quoteShell(takePath)
  if execShellCmd(cmd) != 0:
    raise newException(IOError, "Failed to bake rigid plan `" & name & "` with " & baker)
  plan.readRigid(takePath)

proc audioSummary*(s: SoundStage): tuple[impacts: int, controlTracks: int, samples: int64] =
  ## Return quick impact count, control-track count, and total 48 kHz samples for a `SoundStage`.
  let sheet = s.cueSheet()
  (
    impacts: sheet["impacts"].len,
    controlTracks: sheet["controls"].len,
    samples: sheet["samples"].getBiggestInt,
  )

proc renderFrame*(sc: ComposedScene, frame: int, settings: Take,
                  outPrefix = "", exportPng = false): RenderedFrame =
  ## Render a single frame of `sc`, applying configured optical print grading and
  ## optionally writing `<outPrefix>.ppm` (and lossless pure-Nim `<outPrefix>.png` when `exportPng = true`).
  sc.ensureCastCompiled()
  let effectiveTake =
    if sc.sparkFlights.len > 0: settings.overlaid(sc.sparkOverlay())
    else: settings
  result = sc.stage.renderStageFrame(frame, effectiveTake, outPrefix = outPrefix)
  if exportPng and outPrefix.len > 0:
    savePng(result, outPrefix & ".png")

proc renderStills*(sc: ComposedScene, outDir: string, frames: openArray[int],
                   settings: Take, prefix = "frame",
                   exportPng = true): seq[RenderedFrame] {.discardable.} =
  ## Render a sequence of review stills into `outDir` (`<prefix>_<frame>.ppm` + optional `.png`).
  createDir(outDir)
  result = newSeqOfCap[RenderedFrame](frames.len)
  for f in frames:
    let base = outDir / (prefix & "_" & align($f, 4, '0'))
    result.add sc.renderFrame(f, settings, outPrefix = base, exportPng = exportPng)

type
  RenderTier* = enum
    rtGpuHip
    rtGpuCpuOidn
    rtCpu

var gLastRenderTier = rtCpu

proc lastRenderTier*(): RenderTier =
  ## Return the execution tier used by the most recent GPU/fallback render call.
  gLastRenderTier

func isHipOidnError*(msg: string): bool =
  ## True when `msg` indicates a HIP OIDN or GL-HIP buffer-sharing failure that can
  ## cleanly step down to Tier-2 Vulkan ray-query trace + CPU OIDN.
  let low = msg.toLowerAscii()
  if "discrete gpu unavailable" in low or "cap001:" in low or
     "vkcreate" in low or "vulkan" in low or "egl" in low:
    return false
  "hip" in low or "oidn" in low or "buffer sharing" in low or "openimagedenoise" in low

proc executeTierCascade*(
    tryTier1: proc(): int,
    tryTier2: proc(): int,
    runTier3: proc(): int,
    allowTier1 = true,
    onTier1Fail: proc() = nil,
    onTier2Fail: proc() = nil
): int =
  ## Execute the 3-tier render fallback cascade in order:
  ## - Tier 1: `rtGpuHip` (Vulkan + HIP)
  ## - Tier 2: `rtGpuCpuOidn` (Vulkan trace + CPU OIDN) when Tier 1 raises a HIP/OIDN error
  ## - Tier 3: `rtCpu` (CPU Embree + CPU OIDN) when Vulkan/GPU itself is unavailable
  var stepToTier2 = not allowTier1
  var fallbackReason = ""
  if allowTier1 and tryTier1 != nil:
    try:
      result = tryTier1()
      gLastRenderTier = rtGpuHip
      return
    except CatchableError as err:
      if onTier1Fail != nil:
        onTier1Fail()
      if isHipOidnError(err.msg):
        echo "[compose] HIP OIDN unavailable (", err.msg, "), stepping down to Tier-2 Vulkan trace + CPU OIDN"
        stepToTier2 = true
      else:
        fallbackReason = err.msg
        stepToTier2 = false
  if stepToTier2 and tryTier2 != nil:
    try:
      result = tryTier2()
      gLastRenderTier = rtGpuCpuOidn
      return
    except CatchableError as err:
      if onTier2Fail != nil:
        onTier2Fail()
      fallbackReason = err.msg
  echo "[compose] GPU unavailable (", fallbackReason, "), falling back to CPU cinematic"
  gLastRenderTier = rtCpu
  result = runTier3()

when defined(sculptDevelopment) and defined(animWithGl):
  type
    GpuMaterialBinding* = typeof(Finish().shader)

  proc resolveGpuDevice(device: string): string {.inline.} =
    if device.len > 0: device else: getEnv("SCULPT_GPU", "7900 XTX")

  proc applyPrintStockToPpm(ppmPath: string, stock: PrintStock) =
    let plate = writer.readPpmP6(ppmPath)
    if plate.issues.len > 0:
      raise newException(IOError, "Cannot read rendered GPU still `" & ppmPath & "`: " & plate.issues[0].message)
    let graded = lensPrint(plate.value, stock)
    let issues = writer.saveRgb8(graded.width, graded.height, graded.rgb, ppmPath)
    if issues.len > 0:
      raise newException(IOError, "Cannot write graded GPU still `" & ppmPath & "`: " & issues[0].message)

  proc renderGpuStills*(
      sc: ComposedScene,
      outDir: string,
      frames: openArray[int],
      device = "",
      width = 960,
      height = 540,
      samples = 8,
      workers = 12,
      extraMaterialGlsl = "",
      shaderBindings: openArray[GpuMaterialBinding] = @[]
  ): int {.discardable.} =
    ## Render review stills on the discrete GPU with automatic 3-tier fallback:
    ## - Tier 1: Full fused `Vulkan + HIP` (`renderGpuSurvey`)
    ## - Tier 2: Hybrid `Vulkan + CPU-OIDN` (`renderGpuFinal(..., pipeline = false, hip = false, resident = true)`)
    ## - Tier 3: CPU `.cinematic` Embree + CPU OIDN (only if Vulkan device creation itself fails)
    ## `width`/`height` are base preview dimensions doubled by `.finalRender`.
    ## Applies `sc.stage.printGrade` when `sc.stage.usePrintGrade` is enabled.
    if sc == nil:
      raise newException(ValueError, "renderGpuStills requires a non-nil ComposedScene")
    if frames.len == 0:
      raise newException(ValueError, "renderGpuStills requires at least one frame")
    let resolvedDevice = resolveGpuDevice(device)
    let movie = sc.compileEdit()
    let basePreset = take(width, samples, workers, height = height).finalRender
    let preset =
      if sc.sparkFlights.len > 0: basePreset.withOverlay("compose-sparks", sc.sparkOverlay())
      else: basePreset
    let bindings = @shaderBindings
    createDir(outDir)
    var activeTier = rtGpuHip
    if frames.len > 1:
      # All of them in one session. A failure falls through to the loop below,
      # which finds out what is wrong and steps down one still at a time.
      var dirs: seq[string]
      for f in frames:
        dirs.add outDir / $f / "01"
        if dirExists(dirs[^1]): removeDir(dirs[^1])
      try:
        result = movie.renderGpuFrames(dirs, frames, resolvedDevice, preset,
                                       extraMaterialGlsl = extraMaterialGlsl, shaderBindings = bindings)
        gLastRenderTier = rtGpuHip
        if sc.stage.usePrintGrade:
          for i, f in frames:
            applyPrintStockToPpm(dirs[i] / (align($f, 4, '0') & ".ppm"), sc.stage.printGrade)
        return
      except CatchableError:
        result = 0
        for d in dirs:
          if dirExists(d): removeDir(d)
    for f in frames:
      let tickRep = clock.tickAt(int64(f), preset.settings.fps)
      if tickRep.issues.len > 0:
        raise newException(ValueError, tickRep.issues[0].message)
      let frameDir = outDir / $f
      let subDir = frameDir / "01"
      let ppmBase = subDir / align($f, 4, '0')
      let activeView = movie.compositionAt(tickRep.value)
      if activeTier == rtGpuHip:
        try:
          result += @[activeView].renderGpuSurvey(
            frameDir, f, resolvedDevice, preset,
            extraMaterialGlsl = extraMaterialGlsl,
            shaderBindings = bindings,
          )
          gLastRenderTier = rtGpuHip
          if sc.stage.usePrintGrade:
            applyPrintStockToPpm(ppmBase & ".ppm", sc.stage.printGrade)
          continue
        except CatchableError as err:
          if dirExists(frameDir):
            try: removeDir(frameDir) except CatchableError: discard
          if isHipOidnError(err.msg):
            echo "[compose] HIP OIDN unavailable (", err.msg, "), stepping down to Tier-2 Vulkan trace + CPU OIDN"
            activeTier = rtGpuCpuOidn
          else:
            echo "[compose] GPU unavailable (", err.msg, "), falling back to CPU cinematic"
            activeTier = rtCpu
      if activeTier == rtGpuCpuOidn:
        try:
          if dirExists(subDir):
            removeDir(subDir)
          let cue = Beat(tick: tickRep.value, name: "scout")
          let singleMovie = if f == 0: edit(activeView) else: edit(activeView, cue.cut(activeView))
          result += singleMovie.renderGpuFinal(
            subDir, f, f + 1, resolvedDevice, preset,
            resume = false,
            extraMaterialGlsl = extraMaterialGlsl,
            shaderBindings = bindings,
            hip = false,
            resident = true,
            pipeline = false,
            hero = false,
            overlap = false,
            adaptive = false,
            uncertainty = false,
          )
          gLastRenderTier = rtGpuCpuOidn
          if sc.stage.usePrintGrade:
            applyPrintStockToPpm(ppmBase & ".ppm", sc.stage.printGrade)
          continue
        except CatchableError as err:
          echo "[compose] GPU unavailable (", err.msg, "), falling back to CPU cinematic"
          if dirExists(frameDir):
            try: removeDir(frameDir) except CatchableError: discard
          activeTier = rtCpu
      gLastRenderTier = rtCpu
      let cpuTake = take(width = width, samples = samples, workers = workers, height = height).cinematic
      discard sc.renderFrame(f, cpuTake, outPrefix = ppmBase)
      inc result

  proc renderGpuMovie*(
      sc: ComposedScene,
      outDir: string,
      firstFrame, pastFrame: int,
      device = "",
      width = 960,
      height = 540,
      samples = 8,
      workers = 12,
      slices = 1,
      shutterDeg = 180'f32,
      hip = true,
      resident = true,
      pipeline = true,
      overlap = true,
      resume = false,
      extraMaterialGlsl = "",
      shaderBindings: openArray[GpuMaterialBinding] = @[]
  ): int {.discardable.} =
    ## Render `[firstFrame, pastFrame)` on the discrete GPU with automatic 3-tier fallback:
    ## - Tier 1: Full fused `Vulkan + HIP`, with any number of shutter slices. The next frame is
    ##   prepared while the card traces (`overlap`). Leave `hip`, `resident` and `pipeline` alone:
    ##   turning them off moves the denoiser to the CPU and costs most of the frame time.
    ## - Tier 2: Hybrid `Vulkan + CPU-OIDN` (`pipeline = false, hip = false, resident = true`) on HIP OIDN failure
    ## - Tier 3: CPU `.cinematic` Embree + CPU OIDN only if Vulkan device creation itself fails
    ## `width`/`height` are doubled by `.finalRender`.
    if sc == nil:
      raise newException(ValueError, "renderGpuMovie requires a non-nil ComposedScene")
    if firstFrame < 0 or pastFrame <= firstFrame:
      raise newException(ValueError, "renderGpuMovie requires 0 <= firstFrame < pastFrame")
    let resolvedDevice = resolveGpuDevice(device)
    let movie = sc.compileEdit()
    let basePreset = take(width, samples, workers, slices = slices, height = height,
                          shutter = degrees(shutterDeg)).finalRender
    let preset =
      if sc.sparkFlights.len > 0: basePreset.withOverlay("compose-sparks", sc.sparkOverlay())
      else: basePreset
    let bindings = @shaderBindings
    let manifestPath = outDir / "final.json"
    let hadManifestBefore = fileExists(manifestPath)
    let cleanStaleManifest = proc() =
      if not hadManifestBefore and fileExists(manifestPath):
        try: removeFile(manifestPath) except CatchableError: discard

    let runTier1 = proc(): int =
      movie.renderGpuFinal(
        outDir, firstFrame, pastFrame, resolvedDevice, preset,
        resume = resume,
        extraMaterialGlsl = extraMaterialGlsl,
        shaderBindings = bindings,
        pipeline = pipeline,
        overlap = overlap,
        hip = true,
        resident = resident,
        hero = false,
        adaptive = false,
        uncertainty = false,
      )
    let runTier2 = proc(): int =
      movie.renderGpuFinal(
        outDir, firstFrame, pastFrame, resolvedDevice, preset,
        resume = resume,
        extraMaterialGlsl = extraMaterialGlsl,
        shaderBindings = bindings,
        pipeline = false,
        overlap = false,
        hip = false,
        resident = true,
        hero = false,
        adaptive = false,
        uncertainty = false,
      )
    let runTier3 = proc(): int =
      createDir(outDir)
      let cpuTake = take(width = width, samples = samples, workers = workers,
                         slices = slices, height = height,
                         shutter = degrees(shutterDeg)).cinematic
      for f in firstFrame ..< pastFrame:
        let outBase = outDir / align($f, 4, '0')
        if resume and fileExists(outBase & ".ppm"):
          continue
        discard sc.renderFrame(f, cpuTake, outPrefix = outBase)
        inc result
    result = executeTierCascade(
      tryTier1 = runTier1,
      tryTier2 = runTier2,
      runTier3 = runTier3,
      allowTier1 = hip,
      onTier1Fail = cleanStaleManifest,
      onTier2Fail = cleanStaleManifest,
    )

# ---------------------------------------------------------------------------
# 6. Compile-Time Declarative Macro: `composeScene`
# ---------------------------------------------------------------------------

proc directiveVerb(n: NimNode): string {.compileTime.} =
  if n.kind == nnkIdent:
    return n.strVal
  if n.kind == nnkAccQuoted and n.len == 1 and n[0].kind == nnkIdent:
    return n[0].strVal
  ""

proc vec3ExprFromNode(n: NimNode): NimNode {.compileTime.} =
  if n.kind == nnkTupleConstr and n.len == 3:
    let x = n[0]; let y = n[1]; let z = n[2]
    result = quote do:
      vec3(float32(`x`), float32(`y`), float32(`z`))
    result.copyLineInfo(n)
  else:
    result = newCall(bindSym"toComposeVec3", n)
    result.copyLineInfo(n)

proc worldPointExprFromNode(n: NimNode): NimNode {.compileTime.} =
  if n.kind == nnkTupleConstr and n.len == 3:
    let x = n[0]; let y = n[1]; let z = n[2]
    result = quote do:
      worldPoint(float32(`x`), float32(`y`), float32(`z`))
    result.copyLineInfo(n)
  else:
    result = newCall(bindSym"toComposeWorldPoint", n)
    result.copyLineInfo(n)

proc pointTrackExprFromNode(n: NimNode): NimNode {.compileTime.} =
  if n.kind == nnkTupleConstr and n.len == 3:
    let x = n[0]; let y = n[1]; let z = n[2]
    result = quote do:
      toPointTrack(worldPoint(float32(`x`), float32(`y`), float32(`z`)))
    result.copyLineInfo(n)
  else:
    result = newCall(bindSym"toComposePointTrack", n)
    result.copyLineInfo(n)

proc expandSetBlock(body, scSym: NimNode): NimNode {.compileTime.} =
  result = newStmtList()
  for st in body:
    if st.kind == nnkCommentStmt: continue
    if st.kind == nnkIdent and st.strVal in ["yard", "floor"]:
      var call = newCall(bindSym"addYardFloor", scSym)
      call.copyLineInfo(st)
      result.add newTree(nnkDiscardStmt, call)
      continue
    if st.kind notin {nnkCall, nnkCommand} or st[0].kind != nnkIdent:
      error("Inside `set:`, expected `room`, `yard`, `floor`, `anchor`, or `raw:`", st)
    let verb = st[0].strVal
    case verb
    of "room":
      if st.len < 2:
        error("`room` expects `<specExpr> [, site = ..., overrides = ..., sunShaft = ..., practicalLights = ...]`", st)
      var call = newCall(bindSym"addRoom", newDotExpr(scSym, ident"stage"), st[1])
      for i in 2 ..< st.len:
        let arg = st[i]
        if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent:
          let k = arg[0].strVal
          case k
          of "site": call.add newTree(nnkExprEqExpr, ident"site", arg[1])
          of "overrides": call.add newTree(nnkExprEqExpr, ident"overrides", arg[1])
          of "sunShaft", "addSunShaft": call.add newTree(nnkExprEqExpr, ident"addSunShaft", arg[1])
          of "practicalLights", "addPracticalLights": call.add newTree(nnkExprEqExpr, ident"addPracticalLights", arg[1])
          else: error("Unknown `room` option `" & k & "`", arg)
        else:
          error("`room` options must be named `key = value`", arg)
      call.copyLineInfo(st)
      result.add newTree(nnkDiscardStmt, call)
    of "yard", "floor":
      var call = newCall(bindSym"addYardFloor", scSym)
      for i in 1 ..< st.len:
        let arg = st[i]
        if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent:
          let k = arg[0].strVal
          case k
          of "size": call.add newTree(nnkExprEqExpr, ident"size", newCall(bindSym"float32", arg[1]))
          of "finish": call.add newTree(nnkExprEqExpr, ident"finish", arg[1])
          of "y": call.add newTree(nnkExprEqExpr, ident"y", newCall(bindSym"float32", arg[1]))
          of "centerZ": call.add newTree(nnkExprEqExpr, ident"centerZ", newCall(bindSym"float32", arg[1]))
          of "site": call.add newTree(nnkExprEqExpr, ident"site", arg[1])
          of "surroundings": call.add newTree(nnkExprEqExpr, ident"surroundings", arg[1])
          else: error("Unknown `" & verb & "` option `" & k & "`", arg)
        else:
          call.add arg
      call.copyLineInfo(st)
      result.add newTree(nnkDiscardStmt, call)
    of "anchor":
      if st.len notin 3..4:
        error("`anchor` expects `<name>, <mountExpr> [, keepOut = ...]`", st)
      var call = newCall(bindSym"withAnchor", newDotExpr(scSym, ident"stage"), st[1], st[2])
      if st.len == 4:
        let arg = st[3]
        if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent and arg[0].strVal in ["keepOut", "keepOutRadius"]:
          call.add newTree(nnkExprEqExpr, ident"keepOutRadius", newCall(bindSym"float32", arg[1]))
        else:
          call.add newTree(nnkExprEqExpr, ident"keepOutRadius", newCall(bindSym"float32", arg))
      call.copyLineInfo(st)
      result.add newTree(nnkDiscardStmt, call)
    of "world":
      if st.len < 2:
        error("`world` expects `<worldEnvExpr> [, applyClimate = ..., overrideLook = ..., mountLights = ..., mountAir = ..., mountAudio = ..., site = ..., country = ...]`", st)
      var call = newCall(bindSym"setWorld", scSym, st[1])
      for i in 2 ..< st.len:
        let arg = st[i]
        if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent:
          let k = arg[0].strVal
          case k
          of "applyClimate": call.add newTree(nnkExprEqExpr, ident"applyClimate", arg[1])
          of "overrideLook": call.add newTree(nnkExprEqExpr, ident"overrideLook", arg[1])
          of "mountLights", "lights": call.add newTree(nnkExprEqExpr, ident"mountLights", arg[1])
          of "mountAir", "air": call.add newTree(nnkExprEqExpr, ident"mountAir", arg[1])
          of "mountAudio", "audio": call.add newTree(nnkExprEqExpr, ident"mountAudio", arg[1])
          of "site": call.add newTree(nnkExprEqExpr, ident"site", arg[1])
          of "country": call.add newTree(nnkExprEqExpr, ident"country", arg[1])
          else: error("Unknown `world` option `" & k & "`", arg)
        else:
          error("`world` options must be named `key = value`", arg)
      call.copyLineInfo(st)
      result.add newTree(nnkDiscardStmt, call)
    of "ground":
      if st.len != 2:
        error("`ground` expects a height callback `proc(x, z: float32): float32`", st)
      var call = newCall(bindSym"setGroundHeight", scSym, st[1])
      call.copyLineInfo(st)
      result.add newTree(nnkDiscardStmt, call)
    else:
      error("Unknown `set:` directive `" & verb & "` (expected `room`, `world`, `ground`, `yard`, `floor`, or `anchor`)", st)

proc expandHeroBlock(body, scSym: NimNode): NimNode {.compileTime.} =
  result = newStmtList()
  for st in body:
    if st.kind == nnkCommentStmt: continue
    if st.kind notin {nnkCall, nnkCommand} or st[0].kind != nnkIdent:
      error("Inside `hero:`, expected `transformer`, `rigid`, `vessel`, or `fracture`", st)
    let verb = st[0].strVal
    case verb
    of "transformer":
      if st.len < 7:
        error("`transformer` expects `<recipe>, <take>, <ground>, <shell>, <morph>, <style> [, overrides = ..., upperBodyParts = ..., autoDust = ..., autoSound = ..., site = ..., name = ..., morphHook = ...]`", st)
      var call = newCall(bindSym"addTransformer", scSym)
      for i in 1 ..< st.len:
        call.add st[i]
      call.copyLineInfo(st)
      result.add newTree(nnkDiscardStmt, call)
    of "rigid":
      if st.len < 4:
        error("`rigid` expects `<recipe>, <take>, <style> [, site = ..., overrides = ..., foleyMaterial = ..., minImpulse = ..., debounceTicks = ...]`", st)
      var call = newCall(bindSym"addRigid", newDotExpr(scSym, ident"stage"), st[1], st[2], st[3])
      for i in 4 ..< st.len:
        let arg = st[i]
        if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent:
          let k = arg[0].strVal
          case k
          of "site": call.add newTree(nnkExprEqExpr, ident"site", arg[1])
          of "overrides": call.add newTree(nnkExprEqExpr, ident"overrides", arg[1])
          of "foleyMaterial", "material": call.add newTree(nnkExprEqExpr, ident"foleyMaterial", arg[1])
          of "minImpulse": call.add newTree(nnkExprEqExpr, ident"minImpulse", newCall(bindSym"float32", arg[1]))
          of "debounceTicks": call.add newTree(nnkExprEqExpr, ident"debounceTicks", newCall(bindSym"int64", arg[1]))
          else: error("Unknown `rigid` option `" & k & "`", arg)
        else:
          error("`rigid` options after style must be named `key = value`", arg)
      call.copyLineInfo(st)
      result.add newTree(nnkDiscardStmt, call)
    of "vessel":
      if st.len >= 2 and st[1].kind in {nnkStrLit, nnkRStrLit, nnkTripleStrLit}:
        # Named shorthand: `vessel "mug" [, <spec>, at = (x,y,z), finish = ..., handleFinish = ..., site = ..., duration = ...]`
        var call = newCall(bindSym"addNamedVessel", scSym, st[1])
        var idx = 2
        if idx < st.len and st[idx].kind != nnkExprEqExpr:
          call.add newTree(nnkExprEqExpr, ident"spec", st[idx])
          inc idx
        for i in idx ..< st.len:
          let arg = st[i]
          if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent:
            let k = arg[0].strVal
            case k
            of "spec": call.add newTree(nnkExprEqExpr, ident"spec", arg[1])
            of "at", "pos": call.add newTree(nnkExprEqExpr, ident"at", vec3ExprFromNode(arg[1]))
            of "finish", "bodyFinish": call.add newTree(nnkExprEqExpr, ident"bodyFinish", arg[1])
            of "handleFinish": call.add newTree(nnkExprEqExpr, ident"handleFinish", arg[1])
            of "site": call.add newTree(nnkExprEqExpr, ident"site", arg[1])
            of "duration": call.add newTree(nnkExprEqExpr, ident"duration", arg[1])
            of "stepTicks": call.add newTree(nnkExprEqExpr, ident"stepTicks", arg[1])
            of "splashEnergyThreshold":
              call.add newTree(nnkExprEqExpr, ident"splashEnergyThreshold", newCall(bindSym"float32", arg[1]))
            else: error("Unknown named `vessel` option `" & k & "`", arg)
          else:
            error("Named `vessel` options must be `key = value`", arg)
        call.copyLineInfo(st)
        result.add newTree(nnkDiscardStmt, call)
      else:
        if st.len < 5:
          error("`vessel` expects `\"<name>\" [, at = ..., spec = ..., finish = ...]` or `<spec>, <poseAt>, <finish>, <duration> [, ...]`", st)
        var call = newCall(bindSym"addComposedVessel", scSym, st[1], st[2], st[3], st[4])
        for i in 5 ..< st.len:
          let arg = st[i]
          if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent:
            let k = arg[0].strVal
            case k
            of "handleFinish": call.add newTree(nnkExprEqExpr, ident"handleFinish", arg[1])
            of "site": call.add newTree(nnkExprEqExpr, ident"site", arg[1])
            of "mountName", "name": call.add newTree(nnkExprEqExpr, ident"mountName", arg[1])
            of "stepTicks": call.add newTree(nnkExprEqExpr, ident"stepTicks", arg[1])
            of "splashEnergyThreshold": call.add newTree(nnkExprEqExpr, ident"splashEnergyThreshold", newCall(bindSym"float32", arg[1]))
            else: error("Unknown `vessel` option `" & k & "`", arg)
          else:
            error("`vessel` options after duration must be named `key = value`", arg)
        call.copyLineInfo(st)
        result.add newTree(nnkDiscardStmt, call)
    of "fracture":
      if st.len < 3:
        error("`fracture` expects `<shards>, <take> [, <style>, foleyMaterial = ..., minImpulse = ..., debounceTicks = ..., site = ...]`", st)
      var call = newCall(bindSym"addFracture", scSym)
      for i in 1 ..< st.len:
        let arg = st[i]
        if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent:
          let k = arg[0].strVal
          case k
          of "style": call.add newTree(nnkExprEqExpr, ident"style", arg[1])
          of "foleyMaterial", "material": call.add newTree(nnkExprEqExpr, ident"foleyMaterial", arg[1])
          of "minImpulse": call.add newTree(nnkExprEqExpr, ident"minImpulse", newCall(bindSym"float32", arg[1]))
          of "debounceTicks": call.add newTree(nnkExprEqExpr, ident"debounceTicks", newCall(bindSym"int64", arg[1]))
          of "site": call.add newTree(nnkExprEqExpr, ident"site", arg[1])
          else: error("Unknown `fracture` option `" & k & "`", arg)
        else:
          call.add arg
      call.copyLineInfo(st)
      result.add newTree(nnkDiscardStmt, call)
    else:
      error("Unknown `hero:` directive `" & verb & "` (expected `transformer`, `rigid`, `vessel`, or `fracture`)", st)

proc expandFxBlock(body, scSym: NimNode): NimNode {.compileTime.} =
  result = newStmtList()
  let stageExpr = newDotExpr(scSym, ident"stage")
  for st in body:
    if st.kind == nnkCommentStmt: continue
    if st.kind notin {nnkCall, nnkCommand} or st[0].kind != nnkIdent:
      error("Inside `fx:`, expected `entropy`, `opticalPrint`, `opticalLens`, `volume`, `caustic`, `burst`, or `overrideFinish`", st)
    let verb = st[0].strVal
    case verb
    of "entropy":
      if st.len != 2:
        error("`entropy` expects a radius in metres (e.g. `entropy 0.08`)", st)
      let r = st[1]
      let stmt = quote do:
        discard withEntropy(`scSym`.stage, float32(`r`))
      stmt.copyLineInfo(st)
      result.add stmt
    of "opticalPrint":
      if st.len != 2:
        error("`opticalPrint` expects a PrintStock expression", st)
      var call = newCall(bindSym"withOpticalPrint", stageExpr.copyNimTree, st[1])
      call.copyLineInfo(st)
      result.add newTree(nnkDiscardStmt, call)
    of "opticalLens":
      if st.len notin 2..3:
        error("`opticalLens` expects `<prescriptionExpr> [, sensorHeightMm = ...]`", st)
      var call = newCall(bindSym"withOpticalLens", stageExpr.copyNimTree, st[1])
      if st.len == 3: call.add st[2]
      call.copyLineInfo(st)
      result.add newTree(nnkDiscardStmt, call)
    of "volume":
      if st.len != 2:
        error("`volume` expects a HeterogeneousVolume expression", st)
      var call = newCall(bindSym"addVolume", stageExpr.copyNimTree, st[1])
      call.copyLineInfo(st)
      result.add newTree(nnkDiscardStmt, call)
    of "caustic":
      if st.len != 2:
        error("`caustic` expects a RefractiveCaster expression", st)
      var call = newCall(bindSym"addCaustic", stageExpr.copyNimTree, st[1])
      call.copyLineInfo(st)
      result.add newTree(nnkDiscardStmt, call)
    of "burst":
      if st.len < 3:
        error("`burst` expects `<tick> | beat = <name>, <pos> [, after = 0.0, dustRadius = ..., dustDensity = ..., dustDuration = ..., foleyTag = ..., impulse = ...]`", st)
      var tickExpr: NimNode = nil
      var beatExpr: NimNode = nil
      var afterExpr: NimNode = newLit(0.0)
      var posExpr: NimNode = nil
      if st[1].kind == nnkExprEqExpr and st[1][0].kind == nnkIdent and st[1][0].strVal == "beat":
        beatExpr = st[1][1]
        posExpr = worldPointExprFromNode(st[2])
      else:
        tickExpr = st[1]
        posExpr = worldPointExprFromNode(st[2])
      var extraArgs: seq[NimNode]
      for i in 3 ..< st.len:
        let arg = st[i]
        if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent:
          let k = arg[0].strVal
          case k
          of "after": afterExpr = newCall(bindSym"float", arg[1])
          of "dustRadius", "radius": extraArgs.add newTree(nnkExprEqExpr, ident"dustRadius", newCall(bindSym"float32", arg[1]))
          of "dustDensity", "density": extraArgs.add newTree(nnkExprEqExpr, ident"dustDensity", newCall(bindSym"float32", arg[1]))
          of "dustDuration", "duration": extraArgs.add newTree(nnkExprEqExpr, ident"dustDuration", newCall(bindSym"float32", arg[1]))
          of "foleyTag", "tag": extraArgs.add newTree(nnkExprEqExpr, ident"foleyTag", arg[1])
          of "impulse": extraArgs.add newTree(nnkExprEqExpr, ident"impulse", newCall(bindSym"float32", arg[1]))
          else: error("Unknown `burst` option `" & k & "`", arg)
        else:
          error("`burst` options after pos must be named `key = value`", arg)
      if beatExpr != nil:
        tickExpr = newCall(bindSym"beatTick", scSym, beatExpr, newTree(nnkExprEqExpr, ident"after", afterExpr))
      var call = newCall(bindSym"addVfxBurst", stageExpr.copyNimTree, tickExpr, posExpr)
      for a in extraArgs: call.add a
      call.copyLineInfo(st)
      result.add newTree(nnkDiscardStmt, call)
    of "overrideFinish":
      if st.len != 3:
        error("`overrideFinish` expects `<prefix>, <finishExpr>`", st)
      var call = newCall(bindSym"overrideFinish", stageExpr.copyNimTree, st[1], st[2])
      call.copyLineInfo(st)
      result.add newTree(nnkDiscardStmt, call)
    of "airflow":
      if st.len != 2:
        error("`airflow` expects an `AirflowField` or `AirflowSource` expression", st)
      var call = newCall(bindSym"setAirflow", scSym, st[1])
      call.copyLineInfo(st)
      result.add newTree(nnkDiscardStmt, call)
    of "sparkBurst":
      if st.len < 2:
        error("`sparkBurst` expects `<at> [, normal = ..., slip = ..., tSec = ..., energy = ..., speed = ..., floorY = ..., seed = ..., amount = ..., gain = ...]`", st)
      var call = newCall(bindSym"addSparkBurst", scSym, vec3ExprFromNode(st[1]))
      for i in 2 ..< st.len:
        let arg = st[i]
        if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent:
          let k = arg[0].strVal
          case k
          of "normal": call.add newTree(nnkExprEqExpr, ident"normal", vec3ExprFromNode(arg[1]))
          of "slip": call.add newTree(nnkExprEqExpr, ident"slip", vec3ExprFromNode(arg[1]))
          of "tSec", "t": call.add newTree(nnkExprEqExpr, ident"tSec", newCall(bindSym"float32", arg[1]))
          of "energy": call.add newTree(nnkExprEqExpr, ident"energy", newCall(bindSym"float32", arg[1]))
          of "speed": call.add newTree(nnkExprEqExpr, ident"speed", newCall(bindSym"float32", arg[1]))
          of "floorY", "floor": call.add newTree(nnkExprEqExpr, ident"floorY", newCall(bindSym"float32", arg[1]))
          of "seed": call.add newTree(nnkExprEqExpr, ident"seed", newCall(bindSym"uint32", arg[1]))
          of "amount": call.add newTree(nnkExprEqExpr, ident"amount", newCall(bindSym"float32", arg[1]))
          of "gain": call.add newTree(nnkExprEqExpr, ident"gain", newCall(bindSym"float32", arg[1]))
          else: error("Unknown `sparkBurst` option `" & k & "`", arg)
        else:
          error("`sparkBurst` options after `at` must be named `key = value`", arg)
      call.copyLineInfo(st)
      result.add newTree(nnkDiscardStmt, call)
    of "sparkStream":
      if st.len < 4:
        error("`sparkStream` expects `<pathAt>, <t0>, <t1> [, ratePerSec = ..., floorY = ..., seed = ..., gain = ..., spread = ...]`", st)
      var call = newCall(bindSym"addSparkStream", scSym, st[1],
                         newCall(bindSym"float32", st[2]), newCall(bindSym"float32", st[3]))
      for i in 4 ..< st.len:
        let arg = st[i]
        if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent:
          let k = arg[0].strVal
          case k
          of "ratePerSec", "rate": call.add newTree(nnkExprEqExpr, ident"ratePerSec", newCall(bindSym"float32", arg[1]))
          of "floorY", "floor": call.add newTree(nnkExprEqExpr, ident"floorY", newCall(bindSym"float32", arg[1]))
          of "seed": call.add newTree(nnkExprEqExpr, ident"seed", newCall(bindSym"uint32", arg[1]))
          of "gain": call.add newTree(nnkExprEqExpr, ident"gain", newCall(bindSym"float32", arg[1]))
          of "spread": call.add newTree(nnkExprEqExpr, ident"spread", newCall(bindSym"float32", arg[1]))
          else: error("Unknown `sparkStream` option `" & k & "`", arg)
        else:
          error("`sparkStream` options after `t1` must be named `key = value`", arg)
      call.copyLineInfo(st)
      result.add newTree(nnkDiscardStmt, call)
    else:
      error("Unknown `fx:` directive `" & verb & "`", st)

proc expandCastBlock(body, scSym: NimNode): NimNode {.compileTime.} =
  result = newStmtList()
  for st in body:
    if st.kind == nnkCommentStmt: continue
    if st.kind notin {nnkCall, nnkCommand}:
      error("Inside `actors:` / `` `cast`: ``, expected `actor`, `walk`, `grab`, `lookAt`, or `say`", st)
    let verb = directiveVerb(st[0])
    case verb
    of "actor":
      if st.len < 2:
        error("`actor` expects `<name> [, at = (x,y,z), facing = (x,y,z), outfit = ..., build = ..., skinTone = ..., spectacles = ..., temperament = ..., face = woman|man, still = ...]`", st)
      let nameNode = st[1]
      var atNode: NimNode = quote do: vec3(0'f32, 0'f32, 0'f32)
      var call = newCall(bindSym"addActor", scSym, nameNode)
      var namedArgs: seq[NimNode]
      for i in 2 ..< st.len:
        let arg = st[i]
        if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent:
          let k = arg[0].strVal
          case k
          of "at", "pos": atNode = vec3ExprFromNode(arg[1])
          of "facing": namedArgs.add newTree(nnkExprEqExpr, ident"facing", vec3ExprFromNode(arg[1]))
          of "outfit": namedArgs.add newTree(nnkExprEqExpr, ident"outfit", arg[1])
          of "build": namedArgs.add newTree(nnkExprEqExpr, ident"build", arg[1])
          of "skinTone": namedArgs.add newTree(nnkExprEqExpr, ident"skinTone", newCall(bindSym"float32", arg[1]))
          of "spectacles": namedArgs.add newTree(nnkExprEqExpr, ident"spectacles", arg[1])
          of "temperament": namedArgs.add newTree(nnkExprEqExpr, ident"temperament", arg[1])
          of "face": namedArgs.add newTree(nnkExprEqExpr, ident"face", arg[1])
          of "still": namedArgs.add newTree(nnkExprEqExpr, ident"still", arg[1])
          else: error("Unknown `actor` option `" & k & "`", arg)
        else:
          error("`actor` options after name must be named `key = value`", arg)
      call.add atNode
      for na in namedArgs: call.add na
      call.copyLineInfo(st)
      result.add newTree(nnkDiscardStmt, call)

    of "walk":
      if st.len < 3:
        error("`walk` expects `<actorName>, to = (x,y,z) [, fromSec = ..., toSec = ... | fromBeat = ..., toBeat = ...]`", st)
      let actorNode = st[1]
      var toNode: NimNode = nil
      var fromNode: NimNode = newLit(0.0'f32)
      var toSecNode: NimNode = newLit(1.5'f32)
      var hasFromSec, hasToSec = false
      var fromBeatNode, toBeatNode: NimNode = nil
      var afterNode: NimNode = newLit(0.0)
      var idx = 2
      if idx < st.len and st[idx].kind != nnkExprEqExpr:
        toNode = vec3ExprFromNode(st[idx])
        inc idx
      for i in idx ..< st.len:
        let arg = st[i]
        if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent:
          let k = arg[0].strVal
          case k
          of "to", "dest": toNode = vec3ExprFromNode(arg[1])
          of "fromSec", "start":
            hasFromSec = true
            fromNode = newCall(bindSym"float32", arg[1])
          of "toSec", "finish", "endSec":
            hasToSec = true
            toSecNode = newCall(bindSym"float32", arg[1])
          of "fromBeat", "beat": fromBeatNode = arg[1]
          of "toBeat": toBeatNode = arg[1]
          of "after": afterNode = newCall(bindSym"float", arg[1])
          else: error("Unknown `walk` option `" & k & "`", arg)
        else:
          error("`walk` options must be named `key = value`", arg)
      if toNode == nil:
        error("`walk` requires `to = (x, y, z)` destination", st)
      if fromBeatNode != nil and hasFromSec:
        error("`walk` cannot specify both `fromBeat` and `fromSec`", st)
      if toBeatNode != nil and hasToSec:
        error("`walk` cannot specify both `toBeat` and `toSec`", st)
      if fromBeatNode != nil:
        fromNode = newCall(bindSym"beatStartSec", scSym, fromBeatNode,
                           newTree(nnkExprEqExpr, ident"after", afterNode))
        if toBeatNode == nil and not hasToSec:
          toSecNode = newCall(bindSym"beatStopSec", scSym, fromBeatNode)
      if toBeatNode != nil:
        toSecNode = newCall(bindSym"beatStartSec", scSym, toBeatNode)
      var call = newCall(bindSym"addWalk", scSym, actorNode, toNode, fromNode, toSecNode)
      call.copyLineInfo(st)
      result.add newTree(nnkDiscardStmt, call)

    of "grab":
      if st.len < 3:
        error("`grab` expects `<actorName>, prop = <propName> [, atSec = ... | beat = <beatName>, after = 0.0, hand = \"right\"]`", st)
      let actorNode = st[1]
      var propNode: NimNode = nil
      var atSecNode: NimNode = newLit(0.0'f32)
      var hasAtSec = false
      var beatNode: NimNode = nil
      var afterNode: NimNode = newLit(0.0)
      var handNode: NimNode = newLit("right")
      var idx = 2
      if idx < st.len and st[idx].kind != nnkExprEqExpr:
        propNode = st[idx]
        inc idx
      for i in idx ..< st.len:
        let arg = st[i]
        if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent:
          let k = arg[0].strVal
          case k
          of "prop", "propName": propNode = arg[1]
          of "atSec", "at":
            hasAtSec = true
            atSecNode = newCall(bindSym"float32", arg[1])
          of "beat", "atBeat": beatNode = arg[1]
          of "after": afterNode = newCall(bindSym"float", arg[1])
          of "hand": handNode = arg[1]
          else: error("Unknown `grab` option `" & k & "`", arg)
        else:
          error("`grab` options must be named `key = value`", arg)
      if propNode == nil:
        error("`grab` requires `prop = <propName>`", st)
      if beatNode != nil and hasAtSec:
        error("`grab` cannot specify both `beat` and `atSec`", st)
      if beatNode != nil:
        atSecNode = newCall(bindSym"beatStartSec", scSym, beatNode,
                            newTree(nnkExprEqExpr, ident"after", afterNode))
      var call = newCall(bindSym"addGrab", scSym, actorNode, propNode, atSecNode,
                         newTree(nnkExprEqExpr, ident"hand", handNode))
      call.copyLineInfo(st)
      result.add newTree(nnkDiscardStmt, call)

    of "lookAt":
      if st.len < 3:
        error("`lookAt` expects `<actorName>, <targetName | (x,y,z)> [, atSec = 0.0 | beat = <beatName>, after = 0.0]`", st)
      let actorNode = st[1]
      var targetNode: NimNode = nil
      var atSecNode: NimNode = newLit(0.0'f32)
      var hasAtSec = false
      var beatNode: NimNode = nil
      var afterNode: NimNode = newLit(0.0)
      var idx = 2
      if idx < st.len and st[idx].kind != nnkExprEqExpr:
        targetNode = st[idx]
        inc idx
      for i in idx ..< st.len:
        let arg = st[i]
        if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent:
          let k = arg[0].strVal
          case k
          of "target", "to": targetNode = arg[1]
          of "atSec", "at":
            hasAtSec = true
            atSecNode = newCall(bindSym"float32", arg[1])
          of "beat", "atBeat": beatNode = arg[1]
          of "after": afterNode = newCall(bindSym"float", arg[1])
          else: error("Unknown `lookAt` option `" & k & "`", arg)
        else:
          error("`lookAt` options must be named `key = value`", arg)
      if targetNode == nil:
        error("`lookAt` requires a target name or `(x, y, z)` point", st)
      if beatNode != nil and hasAtSec:
        error("`lookAt` cannot specify both `beat` and `atSec`", st)
      if beatNode != nil:
        atSecNode = newCall(bindSym"beatStartSec", scSym, beatNode,
                            newTree(nnkExprEqExpr, ident"after", afterNode))
      let resolvedTarget =
        if targetNode.kind == nnkTupleConstr and targetNode.len == 3:
          vec3ExprFromNode(targetNode)
        else:
          targetNode
      var call = newCall(bindSym"addLookAt", scSym, actorNode, resolvedTarget,
                         newTree(nnkExprEqExpr, ident"atSec", atSecNode))
      call.copyLineInfo(st)
      result.add newTree(nnkDiscardStmt, call)

    of "say", "dialogue":
      if st.len < 3:
        error("`say` expects `<actorName>, <line> [, atSec = 0.0 | beat = <beatName>, after = 0.0, duration = 1.5]`", st)
      let actorNode = st[1]
      let lineNode = st[2]
      var atSecNode: NimNode = newLit(0.0'f32)
      var hasAtSec = false
      var beatNode: NimNode = nil
      var afterNode: NimNode = newLit(0.0)
      var durNode: NimNode = nil
      for i in 3 ..< st.len:
        let arg = st[i]
        if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent:
          let k = arg[0].strVal
          case k
          of "atSec", "at":
            hasAtSec = true
            atSecNode = newCall(bindSym"float32", arg[1])
          of "beat", "atBeat": beatNode = arg[1]
          of "after": afterNode = newCall(bindSym"float", arg[1])
          of "duration", "durationSec": durNode = newCall(bindSym"float32", arg[1])
          else: error("Unknown `say` option `" & k & "`", arg)
        else:
          error("`say` options must be named `key = value`", arg)
      if beatNode != nil and hasAtSec:
        error("`say` cannot specify both `beat` and `atSec`", st)
      if beatNode != nil:
        atSecNode = newCall(bindSym"beatStartSec", scSym, beatNode,
                            newTree(nnkExprEqExpr, ident"after", afterNode))
      var call = newCall(bindSym"addDialogue", scSym, actorNode, lineNode, atSecNode)
      if durNode != nil:
        call.add newTree(nnkExprEqExpr, ident"durationSec", durNode)
      call.copyLineInfo(st)
      result.add newTree(nnkDiscardStmt, call)

    else:
      error("Unknown cast directive `" & verb & "` (expected `actor`, `walk`, `grab`, `lookAt`, or `say`)", st)

proc expandCamerasBlock(body, scSym: NimNode): NimNode {.compileTime.} =
  result = newStmtList()
  for st in body:
    if st.kind == nnkCommentStmt: continue
    if st.kind notin {nnkCall, nnkCommand} or st[0].kind != nnkIdent:
      error("Inside `cameras:`, expected `cut <name>, ...` or `beat <beatName>, ...`", st)
    let verb = st[0].strVal
    if verb notin ["cut", "shot", "beat"]:
      error("Unknown `cameras:` directive `" & verb & "` (expected `cut` or `beat`)", st)
    if st.len < 4:
      error("`" & verb & "` expects `<name>, eye = ..., aim = ... [, at = <tick> | beat = <beatName>, after = 0.0, mm = ..., fstop = ..., focus = ..., gateMm = ...]`", st)

    var nameNode = st[1]
    var atNode: NimNode = quote do: Tick(0)
    var hasAt = false
    var beatNode: NimNode = if verb == "beat": st[1] else: nil
    var afterNode: NimNode = newLit(0.0)
    var eyeNode: NimNode = nil
    var aimNode: NimNode = nil
    var mmNode: NimNode = newLit(35.0'f32)
    var stopNode: NimNode = newLit(4.0'f32)
    var focusNode: NimNode = newLit(0.0'f32)
    var gateNode: NimNode = newLit(18.0'f32)

    for i in 2 ..< st.len:
      let arg = st[i]
      if arg.kind != nnkExprEqExpr or arg[0].kind != nnkIdent:
        error("`" & verb & "` options after name must be named `key = value`", arg)
      let k = arg[0].strVal
      let v = arg[1]
      case k
      of "at", "startTick":
        hasAt = true
        atNode = v
      of "beat":
        if verb == "beat":
          error("`beat <beatName>` already names the beat; do not pass `beat = ...` again", arg)
        beatNode = v
      of "name":
        nameNode = v
      of "after":
        afterNode = newCall(bindSym"float", v)
      of "eye": eyeNode = pointTrackExprFromNode(v)
      of "aim": aimNode = pointTrackExprFromNode(v)
      of "mm": mmNode = newCall(bindSym"float32", v)
      of "fstop", "stop": stopNode = newCall(bindSym"float32", v)
      of "focus", "focusDist": focusNode = newCall(bindSym"float32", v)
      of "gateMm", "gate": gateNode = newCall(bindSym"float32", v)
      else:
        error("Unknown `" & verb & "` option `" & k & "`", arg)

    if hasAt and beatNode != nil:
      error("Camera `" & verb & "` cannot specify both `at = ...` and `beat = ...`", st)
    if eyeNode == nil:
      error("`" & verb & "` requires `eye = ...`", st)
    if aimNode == nil:
      error("`" & verb & "` requires `aim = ...`", st)

    let shotStmt =
      if beatNode != nil:
        quote do:
          discard addBeatCut(
            `scSym`, `nameNode`, `beatNode`,
            `eyeNode`, `aimNode`,
            after = `afterNode`,
            mm = `mmNode`, stop = `stopNode`,
            focusDist = `focusNode`, gateMm = `gateNode`
          )
      else:
        quote do:
          discard addShot(
            `scSym`.stage, `nameNode`, `atNode`,
            `eyeNode`, `aimNode`,
            mm = `mmNode`, stop = `stopNode`,
            focusDist = `focusNode`, gateMm = `gateNode`
          )
    shotStmt.copyLineInfo(st)
    result.add shotStmt

macro composeScene*(name: string, body: untyped): ComposedScene =
  ## Progressive-disclosure film-director scene composition macro.
  ## Every section is optional and composable in any order:
  ## - `story <Story expr> [, relight = true, fromLeft = false, change = 0.8]`
  ## - `look <SceneLook or EnvClimate expr> [, sky = <envFn>]`
  ## - `set:` (`room`, `yard`, `floor`, `anchor`)
  ## - `hero:` (`transformer`, `rigid`, `vessel`, `fracture`)
  ## - `fx:` (`entropy`, `opticalPrint`, `opticalLens`, `volume`, `caustic`, `burst`)
  ## - `cameras:` (`cut <name>, at = <tick> | beat = <beatName>, eye = ..., aim = ...` or `beat <beatName>, eye = ..., aim = ...`)
  ## - `overrideFinish <prefix>, <finish>`
  ## - `anchor <name>, <mount> [, keepOut = ...]`
  ## - `channel <name>, <track>`
  ## - `layer:` (`ex: var Exposure`, `ctx: SceneContext` in scope)
  ## - `raw:` (`scene: ComposedScene`, `stage: SceneStage` in scope)
  if body.kind != nnkStmtList or body.len == 0:
    error("composeScene body cannot be empty", body)

  let scSym = genSym(nskLet, "composedSceneVal")
  var initStmts = newStmtList()
  var storyStmts = newStmtList()
  var stmts = newStmtList()
  var hasStoryDirective = false
  initStmts.add quote do:
    let `scSym` = initComposedScene(`name`)

  for st in body:
    if st.kind == nnkCommentStmt: continue
    if st.kind notin {nnkCall, nnkCommand}:
      error("Expected composeScene directive (`story`, `look`, `set:`, `hero:`, `actors:`/`` `cast`: ``, `fx:`, `cameras:`, `overrideFinish`, `anchor`, `channel`, `layer:`, `raw:`)", st)
    let verb = directiveVerb(st[0])
    if verb.len == 0:
      error("Expected composeScene directive (`story`, `look`, `set:`, `hero:`, `actors:`/`` `cast`: ``, `fx:`, `cameras:`, `overrideFinish`, `anchor`, `channel`, `layer:`, `raw:`)", st)
    case verb
    of "story":
      if hasStoryDirective:
        error("Duplicate `story` directive in composeScene", st)
      hasStoryDirective = true
      if st.len < 2:
        error("`story` expects `<Story expr> [, relight = true, fromLeft = false, change = 0.8]`", st)
      var call = newCall(bindSym"applyStory", scSym, st[1])
      for i in 2 ..< st.len:
        let arg = st[i]
        if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent:
          let k = arg[0].strVal
          case k
          of "relight": call.add newTree(nnkExprEqExpr, ident"relight", arg[1])
          of "fromLeft": call.add newTree(nnkExprEqExpr, ident"fromLeft", arg[1])
          of "change", "lightChange": call.add newTree(nnkExprEqExpr, ident"lightChange", newCall(bindSym"float", arg[1]))
          else: error("Unknown `story` option `" & k & "` (expected `relight`, `fromLeft`, `change`)", arg)
        else:
          error("`story` options after plan must be named `key = value`", arg)
      call.copyLineInfo(st)
      storyStmts.add newTree(nnkDiscardStmt, call)

    of "look":
      if st.len notin 2..4:
        error("`look` expects `<SceneLook or EnvClimate expr> [, sky = <envFn>] [, faceLight = 0..1]`", st)
      var call = newCall(bindSym"applyLook", scSym, st[1])
      var faces: NimNode = nil
      for i in 2 ..< st.len:
        if st[i].kind == nnkExprEqExpr and st[i][0].eqIdent("sky"):
          call.add st[i]
        elif st[i].kind == nnkExprEqExpr and st[i][0].eqIdent("faceLight"):
          faces = newCall(bindSym"setFaceLight", scSym, newCall(bindSym"float32", st[i][1]))
          faces.copyLineInfo(st)
        elif st[i].kind != nnkExprEqExpr:
          call.add newTree(nnkExprEqExpr, ident"sky", st[i])
        else:
          error("Unknown `look` option (expected `sky = ...` or `faceLight = ...`)", st[i])
      call.copyLineInfo(st)
      stmts.add newTree(nnkDiscardStmt, call)
      if faces != nil: stmts.add faces

    of "set":
      if st.len != 2 or st[1].kind != nnkStmtList:
        error("Use `set:` followed by an indented block (`room`, `yard`, `floor`, `anchor`)", st)
      stmts.add expandSetBlock(st[1], scSym)

    of "hero":
      if st.len != 2 or st[1].kind != nnkStmtList:
        error("Use `hero:` followed by an indented block (`transformer`, `rigid`, `vessel`, `fracture`)", st)
      stmts.add expandHeroBlock(st[1], scSym)

    of "actors", "cast", "performers", "stageCast":
      if st.len != 2 or st[1].kind != nnkStmtList:
        error("Use `actors:` (or `` `cast`: ``) followed by an indented block (`actor`, `walk`, `grab`, `lookAt`, `say`)", st)
      stmts.add expandCastBlock(st[1], scSym)

    of "fx":
      if st.len != 2 or st[1].kind != nnkStmtList:
        error("Use `fx:` followed by an indented block (`entropy`, `opticalPrint`, `volume`, `caustic`, `burst`)", st)
      stmts.add expandFxBlock(st[1], scSym)

    of "cameras":
      if st.len != 2 or st[1].kind != nnkStmtList:
        error("Use `cameras:` followed by an indented block of `cut` directives", st)
      stmts.add expandCamerasBlock(st[1], scSym)

    of "overrideFinish":
      if st.len != 3:
        error("`overrideFinish` expects `<prefix>, <finishExpr>`", st)
      var call = newCall(bindSym"overrideFinish", newDotExpr(scSym, ident"stage"), st[1], st[2])
      call.copyLineInfo(st)
      stmts.add newTree(nnkDiscardStmt, call)

    of "anchor":
      if st.len notin 3..4:
        error("`anchor` expects `<name>, <mountExpr> [, keepOut = ...]`", st)
      var call = newCall(bindSym"withAnchor", newDotExpr(scSym, ident"stage"), st[1], st[2])
      if st.len == 4:
        let arg = st[3]
        if arg.kind == nnkExprEqExpr and arg[0].kind == nnkIdent and arg[0].strVal in ["keepOut", "keepOutRadius"]:
          call.add newTree(nnkExprEqExpr, ident"keepOutRadius", newCall(bindSym"float32", arg[1]))
        else:
          call.add newTree(nnkExprEqExpr, ident"keepOutRadius", newCall(bindSym"float32", arg))
      call.copyLineInfo(st)
      stmts.add newTree(nnkDiscardStmt, call)

    of "channel":
      if st.len != 3:
        error("`channel` expects `<name>, <proc(t: Tick): float32>`", st)
      var call = newCall(bindSym"withChannel", newDotExpr(scSym, ident"stage"), st[1], st[2])
      call.copyLineInfo(st)
      stmts.add newTree(nnkDiscardStmt, call)

    of "layer":
      if st.len == 2 and st[1].kind == nnkStmtList:
        let exIdent = ident"ex"
        let ctxIdent = ident"ctx"
        let exType = bindSym"Exposure"
        let ctxType = bindSym"SceneContext"
        let layerBody = st[1]
        let layerStmt = quote do:
          discard addLayer(`scSym`.stage, proc(`exIdent`: var `exType`, `ctxIdent`: `ctxType`) =
            `layerBody`
          )
        layerStmt.copyLineInfo(st)
        stmts.add layerStmt
      elif st.len == 3 and st[2].kind == nnkStmtList:
        let exIdent = ident"ex"
        let ctxIdent = ident"ctx"
        let exType = bindSym"Exposure"
        let ctxType = bindSym"SceneContext"
        let layerBody = st[2]
        let layerStmt = quote do:
          discard addLayer(`scSym`.stage, proc(`exIdent`: var `exType`, `ctxIdent`: `ctxType`) =
            `layerBody`
          )
        layerStmt.copyLineInfo(st)
        stmts.add layerStmt
      else:
        error("Use `layer:` followed by an indented block with `ex` and `ctx` in scope", st)

    of "raw":
      if st.len != 2 or st[1].kind != nnkStmtList:
        error("Use `raw:` followed by an indented block with `scene` and `stage` in scope", st)
      let sceneIdent = ident"scene"
      let stageIdent = ident"stage"
      let rawBody = st[1]
      let rawStmt = quote do:
        block:
          let `sceneIdent` {.used.} = `scSym`
          let `stageIdent` {.used.} = `scSym`.stage
          `rawBody`
      rawStmt.copyLineInfo(st)
      stmts.add rawStmt

    else:
      error("Unknown composeScene directive `" & verb & "` (expected `story`, `look`, `set:`, `hero:`, `actors:`/`` `cast`: ``, `fx:`, `cameras:`, `overrideFinish`, `anchor`, `channel`, `layer:`, `raw:`)", st)

  var allStmts = newStmtList()
  for s in initStmts: allStmts.add s
  for s in storyStmts: allStmts.add s
  for s in stmts: allStmts.add s
  result = quote do:
    block:
      `allStmts`
      `scSym`
