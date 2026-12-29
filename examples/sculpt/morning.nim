## "Morning Window" — A real cinematic close-up shot of a living person in sunlit morning air.
## Pure programmatic realism in Nim (`sculpt` engine):
## - Un-retouched living skin (freckles, beauty marks, pores, capillary warmth, matte-velvety SSS)
## - Soulful chestnut-hazel eyes with direct eye contact, natural eye-lead turn, & transition blink
## - Refined gravity-draped shoulder-length hair catching backlit golden window sunlight
## - Lived-in sunlit morning room: walnut table, speckled stoneware coffee mug + volumetric steam,
##   mullioned morning window with windowsill foliage, warm plaster wall, walnut bookshelf & brass lamp
## - 85mm f/3.5 cinema lens with organic handheld breath, AgX film roll-off, halation, & 35mm grain.
import std/math
import ../../src/sculpt

# ---------------------------------------------------------------------------
# Tactile Procedural Materials (Compile-Time `material` Macro)
# ---------------------------------------------------------------------------
## Warm heather-oatmeal ribbed-knit scoop-neck sweater with organic yarn variation.
material oatmealKnit:
  base:
    albedo = vec3(0.44, 0.39, 0.33)
    roughness = 0.90
    metal = 0.0
    sheen = 0.82
    sss = 0.14
    sssRadius = vec3(0.0020'f32, 0.0016'f32, 0.0012'f32)
  field:
    let warp = fbm3(local * 42'f32, 2, seed = 19'u32)
    let rib = sin(local[0] * 1350'f32 + 0.55'f32 * warp) * 0.5'f32 + 0.5'f32
    let stitch = sin(local[1] * 1950'f32 + 1.6'f32 * rib) * 0.5'f32 + 0.5'f32
    let weave = rib * 0.62'f32 + stitch * 0.38'f32
    let heather = fbm3(local * 180'f32, 2, seed = 67'u32)
  surface:
    albedo = albedo * (0.82'f32 + 0.24'f32 * weave + 0.10'f32 * heather)
    roughness = clamp(0.84'f32 + 0.12'f32 * (1'f32 - weave), 0.76'f32, 0.96'f32)
  relief(eps = 0.00035'f32):
    0.00040'f32 * weave + 0.00009'f32 * heather

## Rich oiled walnut furniture grain for the morning table, window trim, and bookshelf.
material walnutWood:
  base:
    albedo = vec3(0.115, 0.056, 0.026)
    roughness = 0.42
    metal = 0.0
    coat = 0.22
    coatRoughness = 0.28
  field:
    let warp = fbm3(world * 3.2'f32, 3, seed = 31'u32)
    let ring = sin((world[2] * 28'f32 + world[0] * 6'f32) + 3.0'f32 * warp) * 0.5'f32 + 0.5'f32
    let fiber = fbm3(vec3(world[0] * 6'f32, world[1] * 24'f32, world[2] * 85'f32), 2, seed = 79'u32)
  surface:
    albedo = albedo * (0.68'f32 + 0.34'f32 * ring + 0.14'f32 * fiber)
    roughness = clamp(0.38'f32 + 0.16'f32 * (1'f32 - ring), 0.28'f32, 0.62'f32)
  relief(eps = 0.0008'f32):
    0.00025'f32 * ring + 0.00014'f32 * fiber

## Hand-troweled sunlit cream-ochre interior plaster wall catching a soft window sun patch.
material warmPlaster:
  base:
    albedo = vec3(0.46, 0.39, 0.31)
    roughness = 0.90
    metal = 0.0
  field:
    let mottle = fbm3(world * 1.6'f32, 3, seed = 83'u32)
    let fine = fbm3(world * 18'f32, 2, seed = 149'u32)
    # Soft diagonal morning sunbeam falling across the rear plaster wall
    let diag = world[0] * 0.78'f32 + world[1] * 0.62'f32
    let sunBand = smoothstep(-0.35'f32, 0.15'f32, diag) * (1'f32 - smoothstep(0.35'f32, 0.85'f32, diag))
  surface:
    albedo = albedo * (0.88'f32 + 0.12'f32 * mottle + 0.04'f32 * fine)
    albedo = lerp(albedo, vec3(0.72, 0.58, 0.42), sunBand * 0.34'f32)
  relief(eps = 0.002'f32):
    0.00035'f32 * fine + 0.00020'f32 * mottle

## Hand-thrown speckled ceramic stoneware mug (raw terracotta foot + satin cream glaze).
material stonewareMug:
  base:
    albedo = vec3(0.58, 0.52, 0.43)
    roughness = 0.28
    metal = 0.0
    coat = 0.48
    coatRoughness = 0.16
  field:
    let mottle = fbm3(local * 44'f32, 2, seed = 11'u32) * 0.5'f32 + 0.5'f32
    let speck = smoothstep(0.74'f32, 0.90'f32, fbm3(local * 380'f32, 2, seed = 37'u32) * 0.5'f32 + 0.5'f32)
    let glaze = smoothstep(0.012'f32, 0.017'f32, local[1])
  surface:
    let clay = vec3(0.38, 0.22, 0.12)
    let cream = vec3(0.62, 0.56, 0.46)
    albedo = lerp(clay, cream, glaze) * (0.78'f32 + 0.28'f32 * mottle - 0.44'f32 * speck)
    coat = 0.48'f32 * glaze
    roughness = clamp(0.56'f32 - 0.30'f32 * glaze, 0.20'f32, 0.65'f32)

## Warm backlit sunlit indoor plant leaves on the window sill.
material morningFoliage:
  base:
    albedo = vec3(0.085, 0.145, 0.045)
    roughness = 0.46
    metal = 0.0
    coat = 0.24
    coatRoughness = 0.28
    sss = 0.65
    sssRadius = vec3(0.004'f32, 0.006'f32, 0.001'f32)
  field:
    let varTone = fbm3(world * 12'f32, 2, seed = 91'u32) * 0.5'f32 + 0.5'f32
  surface:
    albedo = albedo * (0.75'f32 + 0.48'f32 * varTone)

# ---------------------------------------------------------------------------
# Heterogeneous Volumetric Morning Coffee Steam (Woodcock Delta-Tracking)
# ---------------------------------------------------------------------------
const
  MugPos = vec3(-0.185'f32, -0.218'f32, 0.36'f32)
  MugRimY = MugPos[1] + 0.095'f32

func coffeeSteamDensity(p: Point[World], t: Tick): float32 {.nimcall, gcsafe, noSideEffect, raises: [].} =
  let sec = float32(int64(t)) / 48000'f32
  let q = p.rawVec3
  let h = q[1] - MugRimY
  if h < 0'f32 or h > 0.22'f32: return 0'f32
  let hn = h / 0.22'f32
  # Gentle curling drift upward and slightly right in the warm window air current
  let driftX = 0.022'f32 * hn + 0.011'f32 * sin(h * 28'f32 - sec * 2.2'f32)
  let driftZ = 0.008'f32 * cos(h * 22'f32 - sec * 1.9'f32)
  let dx = (q[0] - MugPos[0]) - driftX
  let dz = (q[2] - MugPos[2]) - driftZ
  let rad = 0.022'f32 + 0.038'f32 * hn
  let radial = exp(-(dx * dx + dz * dz) / (rad * rad))
  let vert = smoothstep(0.0'f32, 0.12'f32, hn) * (1'f32 - smoothstep(0.55'f32, 1.0'f32, hn))
  let wisp = fbm3(vec3(q[0] * 34'f32, q[1] * 24'f32 - sec * 1.9'f32, q[2] * 34'f32), 3, seed = 211'u32) * 0.5'f32 + 0.5'f32
  let ribbons = smoothstep(0.32'f32, 0.74'f32, wisp)
  4.2'f32 * radial * vert * ribbons

# ---------------------------------------------------------------------------
# Reusable Architectural Room Props
# ---------------------------------------------------------------------------
let
  mugBodyMesh = revolve(@[
    (0.0'f32, 0.004'f32), (0.030'f32, 0.004'f32), (0.032'f32, 0.0'f32),
    (0.036'f32, 0.0'f32), (0.043'f32, 0.014'f32), (0.044'f32, 0.052'f32),
    (0.042'f32, 0.095'f32), (0.039'f32, 0.096'f32), (0.037'f32, 0.088'f32),
    (0.038'f32, 0.018'f32), (0.031'f32, 0.012'f32), (0.0'f32, 0.012'f32)
  ], 40)
  mugHandleMesh = sweep(proc(v: float32): Point[Local] =
    localPoint(-0.040'f32 - 0.026'f32 * sin(float32(PI) * v),
               0.052'f32 + 0.026'f32 * cos(float32(PI) * v), 0.0'f32),
    0.0050'f32, 20, 8)
  coffeeDiscMesh = revolve(@[(0.037'f32, 0.078'f32), (0.0'f32, 0.078'f32)], 28)
  lampShadeMesh = revolve(@[
    (0.0'f32, 0.112'f32), (0.052'f32, 0.112'f32), (0.095'f32, 0.088'f32),
    (0.155'f32, 0.008'f32), (0.160'f32, 0.0'f32), (0.148'f32, 0.0'f32),
    (0.088'f32, 0.082'f32), (0.048'f32, 0.104'f32), (0.0'f32, 0.104'f32)
  ], 28)
  lampStemMesh = revolve(@[
    (0.0'f32, 0.0'f32), (0.082'f32, 0.0'f32), (0.078'f32, 0.016'f32),
    (0.036'f32, 0.032'f32), (0.014'f32, 0.075'f32), (0.011'f32, 0.285'f32),
    (0.018'f32, 0.305'f32), (0.0'f32, 0.305'f32)
  ], 20)
  leafBladeMesh = patch(8, 6, proc(u, v: float32): Point[Local] =
    let w = sin(v * float32(PI)) * 0.028'f32
    let x = (u - 0.5'f32) * 2'f32 * w
    let y = v * 0.105'f32
    let z = -0.022'f32 * v * v + 0.004'f32 * (1'f32 - abs(u - 0.5'f32) * 2'f32)
    localPoint(x, y, z))

# ---------------------------------------------------------------------------
# Natural Human Blink Pulse Helper
# ---------------------------------------------------------------------------
func blinkPulse(sec, center, dur: float32): float32 =
  let u = (sec - center) / (dur * 0.5'f32)
  if abs(u) >= 1'f32: return 0'f32
  # Fast close (0.38 of duration), smooth natural reopen (0.62 of duration)
  let t = (u + 1'f32) * 0.5'f32
  if t < 0.38'f32:
    smoothstep(0'f32, 0.38'f32, t)
  else:
    1'f32 - smoothstep(0.38'f32, 1'f32, t)

# ---------------------------------------------------------------------------
# Hero Shot: "Morning Window" (4.0 seconds @ 24 fps = 96 frames)
# ---------------------------------------------------------------------------
proc morningShot*(t: Tick, hairStrands = 12500, bounces = 2): Exposure =
  let sec = float32(int64(t)) / 48000'f32

  # 1. Authentic human acting timeline:
  #    - 0.0..1.15s: Quiet morning reverie gazing toward the sunlit window on camera-left
  #    - 1.15..2.55s: Eyes lead first -> natural transition blink -> unhurried head turn to lens
  #    - 2.55..4.00s: Warm Duchenne smile blooming into cheeks & eyes, calm breath & micro-saccades
  let eyeLead = ease(1.08'f32, 2.02'f32, sec)
  let headTurn = ease(1.26'f32, 2.58'f32, sec)
  let smileCue = ease(2.22'f32, 3.38'f32, sec)
  let breathVal = breath(sec, 0.22'f32)
  let blinkVal = clamp(blinkPulse(sec, 0.68'f32, 0.19'f32) + blinkPulse(sec, 1.62'f32, 0.21'f32), 0'f32, 1'f32)

  # Subtle handheld cinema operator breathing drift (living camera, never frozen tripod!)
  let camX = 0.048'f32 + 0.0045'f32 * sin(sec * 0.92'f32) - 0.012'f32 * headTurn
  let camY = -0.024'f32 + 0.0032'f32 * cos(sec * 1.18'f32)
  let camZ = 0.915'f32 - 0.020'f32 * ease(1.8'f32, 3.8'f32, sec)
  let camEye = worldPoint(camX, camY, camZ)
  let camTarget = worldPoint(-0.022'f32 + 0.010'f32 * headTurn, -0.056'f32, 0.0'f32)

  # Head orientation & natural eye-contact kinematics
  let headYaw = lerp(-17.5'f32, 4.2'f32, headTurn) + 0.55'f32 * sin(sec * 0.85'f32)
  let headPitch = lerp(-2.2'f32, 1.0'f32, headTurn) + (breathVal - 0.5'f32) * 1.2'f32
  let headRoll = lerp(2.2'f32, -1.6'f32, headTurn) + 0.45'f32 * sin(sec * 0.65'f32 + 0.8'f32)

  # Camera bearing in degrees from subject's eyes so eye contact locks right into the 85mm lens!
  let camBearingYaw = arctan2(camX, camZ - 0.061'f32) * (180'f32 / float32(PI))
  let camBearingPitch = arctan2(camY - 0.005'f32, camZ - 0.061'f32) * (180'f32 / float32(PI))
  let microSaccadeX = 0.35'f32 * sin(sec * 2.4'f32) * smoothstep(2.0'f32, 2.8'f32, sec)
  let microSaccadeY = 0.22'f32 * cos(sec * 1.9'f32) * smoothstep(2.0'f32, 2.8'f32, sec)
  let worldGazeYaw = lerp(-28.0'f32, camBearingYaw, eyeLead) + microSaccadeX
  let worldGazePitch = lerp(-3.2'f32, camBearingPitch + 0.4'f32, eyeLead) + microSaccadeY

  let state = HeadState(
    headYawDeg: headYaw,
    headPitchDeg: headPitch,
    headRollDeg: headRoll,
    gazeYawDeg: clamp(worldGazeYaw - headYaw, -26'f32, 26'f32),
    gazePitchDeg: clamp(worldGazePitch - headPitch, -18'f32, 18'f32),
    blink: blinkVal,
    smile: lerp(0.08'f32, 0.56'f32, smileCue),
    browLift: lerp(-0.02'f32, 0.14'f32, smileCue) + 0.04'f32 * smoothstep(1.2'f32, 1.8'f32, sec) * (1'f32 - smoothstep(1.8'f32, 2.5'f32, sec)),
    breathPhase: breathVal,
    asymmetry: 1.0'f32,
  )

  # 2. 85mm f/3.4 cinema portrait camera with exact eye-plane focus + AgX filmic color!
  let eyeWorldZ = 0.061'f32 * cos(headYaw * (float32(PI) / 180'f32))
  let focusDist = sqrt(camX * camX + (camY - 0.005'f32) * (camY - 0.005'f32) + (camZ - eyeWorldZ) * (camZ - eyeWorldZ))
  result = composeShot(t, camEye, camTarget, degrees(25.5))
  result.light = meshLights(bounces)
  result.light.film = fmAgX
  result.light.exposure = 1.08'f32
  result.light.focus = focusDist
  result.light.aperture = 0.0054'f32
  result.light.stratifyLens = true
  result.light.bloom = 0.020'f32
  result.light.halation = 0.042'f32
  result.light.grain = 0.008'f32
  result.light.vignette = 0.26'f32
  result.light.volumes.add makeVolume(
    "coffeeSteam",
    worldPoint(MugPos[0] - 0.08'f32, MugRimY - 0.005'f32, MugPos[2] - 0.08'f32),
    worldPoint(MugPos[0] + 0.11'f32, MugRimY + 0.23'f32, MugPos[2] + 0.08'f32),
    majorant = 4.5'f32,
    albedo = vec3(0.98, 0.96, 0.92),
    anisotropy = 0.58'f32,
    density = coffeeSteamDensity,
  )

  # 3. Motivated natural morning window lighting (10 emitter triangles <= 12 deterministic MIS cap!):
  #    - Warm golden morning sun streaming from tall camera-left window (10:30 catchlight + cheek sun)
  #    - Cool soft morning sky fill through upper window bay (chromatic sky-vs-sun realism!)
  #    - Warm interior plaster bounce fill on shadow side
  #    - Visible sunlit morning window pane behind-left (dreamy bokeh frame + golden hair backlight!)
  #    - Warm backlit morning sun-kiss rim on right hair edge & shoulder
  let sunPane = patch(1, 1, proc(u, v: float32): Point[Local] =
    localPoint((u - 0.5'f32) * 0.44'f32, (v - 0.5'f32) * 0.62'f32, 0))
  let skyPane = patch(1, 1, proc(u, v: float32): Point[Local] =
    localPoint((u - 0.5'f32) * 0.68'f32, (v - 0.5'f32) * 0.54'f32, 0))
  let bounceWall = patch(1, 1, proc(u, v: float32): Point[Local] =
    localPoint((u - 0.5'f32) * 0.84'f32, (v - 0.5'f32) * 0.84'f32, 0))
  let backWindowGlass = patch(1, 1, proc(u, v: float32): Point[Local] =
    localPoint((u - 0.5'f32) * 0.72'f32, (v - 0.5'f32) * 1.15'f32, 0))
  let rimSunStrip = patch(1, 1, proc(u, v: float32): Point[Local] =
    localPoint((u - 0.5'f32) * 0.26'f32, (v - 0.5'f32) * 0.62'f32, 0))

  let morningSunGlow = enamel(vec3(0, 0, 0), metal = 0, glow = vec3(17.8, 12.8, 8.2))
  let coolSkyGlow = enamel(vec3(0, 0, 0), metal = 0, glow = vec3(2.1, 2.7, 3.8))
  let warmBounceGlow = enamel(vec3(0, 0, 0), metal = 0, glow = vec3(0.68, 0.56, 0.46))
  let backWindowSky = enamel(vec3(0, 0, 0), metal = 0, glow = vec3(3.4, 2.85, 2.25))
  let rimSunGlow = enamel(vec3(0, 0, 0), metal = 0, glow = vec3(18.0, 12.4, 7.2))

  let plaster = warmPlaster()
  let walnut = walnutWood()
  let stoneware = stonewareMug()
  let foliage = morningFoliage()
  let brass = enamel(vec3(0.72, 0.48, 0.18), metal = 0.88, roughness = 0.26)
  let greenShade = enamel(vec3(0.032, 0.105, 0.058), metal = 0.05, roughness = 0.24, coat = 0.45)
  let coffeeLiquid = enamel(vec3(0.035, 0.015, 0.006), metal = 0.02, roughness = 0.08, coat = 0.85, coatRoughness = 0.04)
  let linenCurtain = enamel(vec3(0.74, 0.69, 0.60), metal = 0.0, roughness = 0.92, sheen = 0.65)
  let terracotta = enamel(vec3(0.42, 0.18, 0.10), metal = 0.0, roughness = 0.82)
  let bookCols = [
    enamel(vec3(0.18, 0.055, 0.035), metal = 0, roughness = 0.78),
    enamel(vec3(0.055, 0.095, 0.072), metal = 0, roughness = 0.80),
    enamel(vec3(0.055, 0.075, 0.125), metal = 0, roughness = 0.76),
    enamel(vec3(0.28, 0.18, 0.08), metal = 0, roughness = 0.82),
    enamel(vec3(0.36, 0.30, 0.22), metal = 0, roughness = 0.86),
    enamel(vec3(0.12, 0.065, 0.045), metal = 0, roughness = 0.78),
  ]

  assembly result.art, root():
    # Motivated morning light sources (10 tris total)
    part "morningSunKey", sunPane, morningSunGlow,
      moveBy(-0.66, 0.23, 0.54) * yaw(degrees(-44).toRadians) * pitch(degrees(18).toRadians)
    part "coolSkyFill", skyPane, coolSkyGlow,
      moveBy(-0.48, 0.56, 0.72) * yaw(degrees(-22).toRadians) * pitch(degrees(32).toRadians)
    part "roomBounce", bounceWall, warmBounceGlow,
      moveBy(0.84, 0.04, 0.48) * yaw(degrees(56).toRadians)
    part "rimHairSun", rimSunStrip, rimSunGlow,
      moveBy(0.56, 0.18, -0.26) * yaw(degrees(124).toRadians)

    # Rear architectural morning room (z = -1.52m, rich soft bokeh behind subject)
    part "rearWallRight", blockMesh(vec3(2.2, 2.2, 0.08)), plaster, moveBy(0.78, 0.10, -1.52)
    part "rearWallTop", blockMesh(vec3(1.6, 0.72, 0.08)), plaster, moveBy(-0.62, 0.96, -1.52)
    part "rearWallBottom", blockMesh(vec3(1.6, 0.72, 0.08)), plaster, moveBy(-0.62, -0.68, -1.52)
    part "rearWallFarLeft", blockMesh(vec3(0.9, 2.2, 0.08)), plaster, moveBy(-1.42, 0.10, -1.52)
    part "sideWallLeft", blockMesh(vec3(0.08, 2.2, 2.4)), plaster, moveBy(-1.28, 0.10, -0.45)

    # Tall sunlit walnut-framed mullioned window in background left (soft creamy morning glow!)
    group "backWindow", moveBy(-0.62, 0.14, -1.50):
      part "glassGlow", backWindowGlass, backWindowSky, moveBy(0, 0, -0.06)
      part "sill", blockMesh(vec3(0.86, 0.045, 0.18), metres(0.005), 2), walnut, moveBy(0, -0.50, 0.03)
      part "frameTop", blockMesh(vec3(0.82, 0.045, 0.10)), walnut, moveBy(0, 0.49, 0.0)
      part "frameLeft", blockMesh(vec3(0.048, 1.02, 0.10)), walnut, moveBy(-0.37, 0.0, 0.0)
      part "frameRight", blockMesh(vec3(0.048, 1.02, 0.10)), walnut, moveBy(0.37, 0.0, 0.0)
      part "mullionV", blockMesh(vec3(0.022, 0.98, 0.04)), walnut, moveBy(0.0, 0.0, -0.01)
      part "mullionH1", blockMesh(vec3(0.74, 0.022, 0.04)), walnut, moveBy(0.0, 0.14, -0.01)
      part "mullionH2", blockMesh(vec3(0.74, 0.022, 0.04)), walnut, moveBy(0.0, -0.18, -0.01)
      # Soft pleated cream linen curtain framing the right edge of the window
      part "curtain", blockMesh(vec3(0.14, 1.16, 0.06), metres(0.018), 2), linenCurtain, moveBy(0.32, 0.02, 0.08)
      # Small terracotta windowsill plant catching sunlit bokeh
      part "pot", revolve(@[(0.0'f32, 0.0'f32), (0.046'f32, 0.0'f32), (0.060'f32, 0.095'f32), (0.052'f32, 0.095'f32), (0.040'f32, 0.012'f32), (0.0'f32, 0.012'f32)], 20),
        terracotta, moveBy(-0.10, -0.478, 0.04)
      repeatAlong "leaf", 7, i, moveBy(-0.10, -0.392, 0.04) * yaw(radians(float32(i) * 0.90'f32)) * pitch(radians(0.28'f32 + 0.06'f32 * float32(i mod 3))):
        part "blade", leafBladeMesh, foliage, stretch(1.25'f32, 1.15'f32 + 0.12'f32 * float32(i mod 3), 1.0'f32)

    # Built-in walnut bookshelf & vintage brass desk lamp in background right (cozy lived-in depth!)
    group "bookshelf", moveBy(0.52, -0.04, -1.36):
      part "sideL", blockMesh(vec3(0.032, 0.96, 0.26)), walnut, moveBy(-0.36, 0.0, 0.0)
      part "sideR", blockMesh(vec3(0.032, 0.96, 0.26)), walnut, moveBy(0.36, 0.0, 0.0)
      part "shelfTop", blockMesh(vec3(0.75, 0.028, 0.27)), walnut, moveBy(0.0, 0.34, 0.0)
      part "shelfMid", blockMesh(vec3(0.75, 0.028, 0.27)), walnut, moveBy(0.0, 0.02, 0.0)
      part "shelfLow", blockMesh(vec3(0.75, 0.028, 0.27)), walnut, moveBy(0.0, -0.30, 0.0)
      repeatAlong "bookRow1", 9, i, moveBy(-0.28 + float32(i) * 0.056'f32, 0.145, 0.01):
        part "vol", blockMesh(vec3(0.044, 0.21 + 0.035'f32 * float32(i mod 3), 0.18), metres(0.004), 1),
          bookCols[i mod bookCols.len]
      repeatAlong "bookRow2", 7, i, moveBy(-0.26 + float32(i) * 0.062'f32, -0.175, 0.01):
        part "vol", blockMesh(vec3(0.048, 0.20 + 0.04'f32 * float32((i + 1) mod 3), 0.18), metres(0.004), 1),
          bookCols[(i + 2) mod bookCols.len]
      # Vintage brass & emerald-glass lamp resting on the middle shelf
      group "lamp", moveBy(0.24, -0.286, 0.02) * stretch(0.68, 0.68, 0.68):
        part "stem", lampStemMesh, brass
        part "shade", lampShadeMesh, greenShade, moveBy(0, 0.295, 0)
        part "rim", torus(0.156'f32, 0.004'f32, 24, 6), brass, moveBy(0, 0.296, 0)

    # Foreground walnut morning table & steaming stoneware coffee mug (creamy foreground bokeh!)
    group "foregroundTable", moveBy(0.0, -0.240, 0.38):
      part "top", blockMesh(vec3(1.25, 0.044, 0.56), metres(0.008), 2), walnut
    group "coffeeMug", moveBy(MugPos[0], MugPos[1], MugPos[2]) * yaw(degrees(38).toRadians):
      part "body", mugBodyMesh, stoneware
      part "handle", mugHandleMesh, stoneware
      part "coffee", coffeeDiscMesh, coffeeLiquid

  # 4. Assemble our living human subject (Catmull-Clark + FACS + living skin + soulful eyes + refined hair)
  addHumanHead(result.art, root(), "subject", state, hairStrands = hairStrands)

  # 5. Warm heather-oatmeal ribbed-knit scoop-neck sweater matched cleanly to her shoulders & breath!
  let sweater = patch(48, 18, proc(u, v: float32): Point[Local] =
    let ang = u * Turn
    let sa = sin(ang)
    let ca = cos(ang)
    let frontDip = max(0'f32, ca)
    let neckY = -0.164'f32 - 0.020'f32 * frontDip * frontDip
    let y = lerp(neckY, -0.258'f32, v)
    let rx = lerp(0.114'f32, 0.202'f32, pow(v, 0.65'f32))
    let fz = lerp(0.056'f32, 0.092'f32, v)
    let bz = lerp(-0.076'f32, -0.102'f32, v)
    let x = rx * sa
    let z = if ca >= 0'f32: fz * ca else: -bz * ca
    let collarPuff = 0.0046'f32 * exp(-pow(v / 0.15'f32, 2'f32))
    localPoint(x * (1'f32 + collarPuff * 2'f32), y, z + (if ca >= 0'f32: collarPuff else: -collarPuff)))
  let bodyPose = moveBy(0, (state.breathPhase - 0.5'f32) * 0.004'f32, 0) *
                 yaw(degrees(state.headYawDeg * 0.35'f32).toRadians) *
                 pitch(degrees(-state.headPitchDeg * 0.25'f32).toRadians) *
                 roll(degrees(state.headRollDeg * 0.25'f32).toRadians)
  # Wait: keep neck/upper shoulders locked cleanly to the head mesh bust pose so neck never clips!
  let fullPose = moveBy(0, (state.breathPhase - 0.5'f32) * 0.004'f32, 0) *
                 yaw(degrees(state.headYawDeg).toRadians) *
                 pitch(degrees(-state.headPitchDeg).toRadians) *
                 roll(degrees(state.headRollDeg).toRadians)
  discard bodyPose
  result.art.put(root(), "wardrobe", sweater, oatmealKnit(), fullPose)

when isMainModule:
  film(proc(t: Tick): Exposure = morningShot(t))
