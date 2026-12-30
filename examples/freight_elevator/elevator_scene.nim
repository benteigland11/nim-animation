## Prompt #15: "Freight Elevator Drop" — Master 21:9 Cinema Scene & VFX Studio Pipeline Driver.
##
## Combines Stage-1 verified modules:
## - `shaft_set.nim`: Vintage freight elevator cab, scrolling weathered brick shaft, T-guide rails,
##   brass control box, swinging bare filament cage-bulb, and catch sparks.
## - `cart_props.nim`: Hero vintage red mechanic's tool cart, battered teal/ochre toolboxes,
##   8 forged tools, and exact 240 Hz coupled freefall/catch/bounce/pendulum physics.
##
## Timeline: 8.000 s / 192 frames @ 24 fps, 21:9 cinema widescreen (`2.333:1`).
## - Cut 1 (`descent`,           0.00..2.30 s, f 0..54):   Intimate 3/4 cab descent with rail rumble.
## - Cut 2 (`freefall_and_slam`, 2.30..4.35 s, f 55..103): Low ground-level close-wide freefall, catch sparks & rebounds.
## - Cut 3 (`swinging_aftermath`,4.35..8.00 s, f 104..191): Slow thriller push-in under wildly swinging cage-bulb shadows.
##
## CLI Modes:
##   --inspect   [--frames=18,62,66,74,96,148]
##   --playblast [--frames=18,62,66,74,96,148] [--width=480] [--height=206] [--spp=2] [--out=...]
##   --scout     [--frames=18,62,66,74,96,148] [--width=672] [--height=288] [--spp=4] [--out=...]
##   --aov       [--frames=66,132] [--width=840] [--height=360] [--spp=8] [--out=...]
##   --render    [--start=0] [--end=191] [--frames=...] [--width=1280] [--height=548]
##               [--spp=16] [--slices=3] [--grade=freight_noir] [--write-lin] [--out=...]

import std/math except sec
import sculpt/[compose, scene_cli]
import ./shaft_set
import ./cart_props

const
  CartOrigin* = vec3(-0.22'f32, 0.0'f32, -0.18'f32)
  SparkRailZ = -0.05'f32
  DefaultHeroFrames = @[18, 62, 66, 74, 96, 148]
  DefaultAovFrames = @[66, 132]

  # 3-Cut cinema edit timestamps (seconds @ 24 fps)
  Cut2StartSec* = 2.30'f32  # f 55
  Cut3StartSec* = 4.35'f32  # f 104

# ---------------------------------------------------------------------------
# 1. Stage-3 Locked Non-Destructive Cinema Grade (`CompGrade`)
# ---------------------------------------------------------------------------

func gradeFreightNoir*(): CompGrade =
  ## Stage-3 locked cinema grade for "Freight Elevator Drop" (`freight_noir`):
  ## Verified via `./sculpt comp` + `diff_comp_f0066.png` / `diff_comp_f0132.png`
  ## (f0066 DR 10.06 stops, clip_w 4.53%, clip_b 0.0%; f0132 DR 5.57 stops, clip_w 0.04%, clip_b 0.0%).
  ## Deep chiaroscuro charcoal shadows, cool-teal/crimson enamel separation, subtle dark
  ## shaft depth haze, and tight incandescent tungsten/spark optical bloom.
  CompGrade(
    exposureStops: 0.06'f32,
    lift: vec3(-0.004'f32, -0.003'f32, 0.0025'f32),
    gamma: vec3(0.97'f32, 0.99'f32, 1.05'f32),
    gain: vec3(1.05'f32, 1.01'f32, 0.96'f32),
    contrast: 1.20'f32,
    saturation: 1.13'f32,
    skyGain: vec3(1.0'f32, 1.0'f32, 1.0'f32),
    fogColor: vec3(0.012'f32, 0.018'f32, 0.028'f32),
    fogStartM: 2.0'f32,
    fogDensity: 0.040'f32,
    bloomStrength: 0.042'f32,
    bloomThreshold: 1.85'f32,
    vignette: 0.25'f32,
    useAgx: true,
  )

# ---------------------------------------------------------------------------
# 2. Continuous Cinema Camera Tracks (with Rail Rumble & Catch Shock)
# ---------------------------------------------------------------------------

proc tickToSec(t: Tick): float32 {.inline.} =
  clamp(float32(int64(t)) / 48000.0'f32, 0.0'f32, ElevatorDurationSec)

func railRumble(t: float32): Vec3 {.inline.} =
  ## Subtle continuous freight-elevator guide-rail camera vibration during steady descent.
  vec3(
    0.0022'f32 * sin(Turn * 11.3'f32 * t) + 0.0010'f32 * sin(Turn * 23.7'f32 * t + 0.6'f32),
    0.0018'f32 * sin(Turn * 15.1'f32 * t + 1.2'f32),
    0.0014'f32 * cos(Turn * 9.7'f32 * t + 0.4'f32),
  )

proc cut1Eye(t: Tick): Point[World] =
  ## Cut 1 (`descent`, 0.00..2.30 s): Intimate low-to-mid 3/4 cab view framing cart, toolboxes,
  ## left brass control box + dial, overhead bare cage-bulb, and scrolling brick shaft with rail rumble.
  let s = tickToSec(t)
  let u = clamp(s / Cut2StartSec, 0.0'f32, 1.0'f32)
  let base = lerp(vec3(0.64'f32, 1.10'f32, 1.92'f32), vec3(0.58'f32, 1.06'f32, 1.80'f32), u)
  let st = elevatorPhysicsAt(s)
  let pos = base + railRumble(s) + st.cabShudder * 0.55'f32
  worldPoint(pos[0], pos[1], pos[2])

proc cut1Aim(t: Tick): Point[World] =
  let s = tickToSec(t)
  let u = clamp(s / Cut2StartSec, 0.0'f32, 1.0'f32)
  let base = lerp(vec3(-0.18'f32, 1.06'f32, -0.20'f32), vec3(-0.20'f32, 1.02'f32, -0.20'f32), u)
  let pos = base + railRumble(s) * 0.35'f32
  worldPoint(pos[0], pos[1], pos[2])

proc cut2Eye(t: Tick): Point[World] =
  ## Cut 2 (`freefall_and_slam`, 2.30..4.35 s): Visceral low ground-level close-wide inches off treadplate!
  ## Captures +7 cm caster freefall lift, 39.5 deg Box A lid pop, dual side spark vents, and floor-hopping tools.
  let s = tickToSec(t)
  let st = elevatorPhysicsAt(s)
  let u = clamp((s - Cut2StartSec) / (Cut3StartSec - Cut2StartSec), 0.0'f32, 1.0'f32)
  let base = lerp(vec3(0.56'f32, 0.46'f32, 1.62'f32), vec3(0.50'f32, 0.44'f32, 1.54'f32), smoothstep(0.0'f32, 1.0'f32, u))
  let shock = st.cabShudder * 1.45'f32
  let pos = vec3(base[0] + shock[0], max(0.18'f32, base[1] + shock[1]), base[2] + shock[2])
  worldPoint(pos[0], pos[1], pos[2])

proc cut2Aim(t: Tick): Point[World] =
  let s = tickToSec(t)
  let st = elevatorPhysicsAt(s)
  let u = clamp((s - Cut2StartSec) / (Cut3StartSec - Cut2StartSec), 0.0'f32, 1.0'f32)
  # Subtle upward follow as boxes float weightless, then dip slightly to showcase fallen tools on deck!
  let floatLift = clamp((st.boxA.pos[1] - CartHeightM) * 0.35'f32, 0.0'f32, 0.08'f32)
  let settleDip = smoothstep(0.45'f32, 0.90'f32, u) * 0.08'f32
  let base = vec3(-0.16'f32, 0.64'f32 + floatLift - settleDip, -0.14'f32)
  let shock = st.cabShudder * 0.75'f32
  worldPoint(base[0] + shock[0], base[1] + shock[1], base[2] + shock[2])

proc cut3Eye(t: Tick): Point[World] =
  ## Cut 3 (`swinging_aftermath`, 4.35..8.00 s): Slow moody thriller push-in from opposite angle
  ## capturing fallen floor tools, crooked teal toolbox, chipped red cart, and sweeping cage shadows.
  let s = tickToSec(t)
  let u = clamp((s - Cut3StartSec) / (ElevatorDurationSec - Cut3StartSec), 0.0'f32, 1.0'f32)
  let easeU = smoothstep(0.0'f32, 1.0'f32, u)
  let pos = lerp(vec3(-0.56'f32, 0.88'f32, 1.66'f32), vec3(-0.40'f32, 0.78'f32, 1.36'f32), easeU)
  worldPoint(pos[0], pos[1], pos[2])

proc cut3Aim(t: Tick): Point[World] =
  let s = tickToSec(t)
  let u = clamp((s - Cut3StartSec) / (ElevatorDurationSec - Cut3StartSec), 0.0'f32, 1.0'f32)
  let easeU = smoothstep(0.0'f32, 1.0'f32, u)
  let pos = lerp(vec3(-0.12'f32, 0.64'f32, -0.06'f32), vec3(-0.14'f32, 0.56'f32, -0.02'f32), easeU)
  worldPoint(pos[0], pos[1], pos[2])

# ---------------------------------------------------------------------------
# 3. Master Composed Scene (`buildElevatorScene`)
# ---------------------------------------------------------------------------

proc buildElevatorScene*(): ComposedScene =
  composeScene("freight_elevator_drop"):
    cameras:
      # `composeScene` uses an 18 mm Super-35 cinema gate (0.75x full-frame 24 mm):
      # 18.5 mm / 18.5 mm / 21.5 mm give true 21:9 cinema wide-to-medium framing inside the 2.7 m cab.
      cut "descent", at = secs(0.0),
          eye = cut1Eye, aim = cut1Aim,
          mm = 18.5'f32, fstop = 4.0'f32
      cut "freefall_and_slam", at = secs(Cut2StartSec),
          eye = cut2Eye, aim = cut2Aim,
          mm = 18.5'f32, fstop = 4.0'f32
      cut "swinging_aftermath", at = secs(Cut3StartSec),
          eye = cut3Eye, aim = cut3Aim,
          mm = 21.5'f32, fstop = 3.2'f32
    layer:
      let tSec = tickToSec(ctx.tick)
      let st = elevatorPhysicsAt(tSec)
      # `cart_props` outputs pendulum angles in DEGREES; `shaft_set` takes RADIANS.
      let bulbAxRad = degToRad(st.bulbAngleX)
      let bulbAzRad = degToRad(st.bulbAngleZ)
      # Cab descends (`st.shaftOffsetY` negative) -> shaft brick walls scroll UP (`-st.shaftOffsetY`).
      emitFreightElevator(
        ex.art,
        shaftOffsetY = -st.shaftOffsetY,
        bulbAngleX = bulbAxRad,
        bulbAngleZ = bulbAzRad,
        bulbFlicker = st.bulbFlicker,
        sparkIntensity = st.sparkIntensity,
        timeSec = tSec,
      )
      emitCartAndTools(ex.art, st, cartOrigin = CartOrigin)

      let bPos = bulbWorldPos(bulbAxRad, bulbAzRad)
      configureElevatorLight(ex.light, bPos, bulbFlicker = st.bulbFlicker)
      # Bump enclosed-set GI bounces to 6: warm Victorian brick bounce fills lower cab corners
      # cleanly (clearing `FEW_BOUNCES`) while keeping dramatic tungsten chiaroscuro contrast!
      ex.light.diffuseBounces = 6

      # Dynamic incandescent spark bounce flashes at both side safety-dog brake slots during catch slam.
      if st.sparkIntensity > 0.05'f32:
        let sparkCol = vec3(13.5'f32, 5.2'f32, 1.05'f32) * st.sparkIntensity
        ex.light.air.pointLight(worldPoint(-1.25'f32, 0.24'f32, SparkRailZ), sparkCol, radius = metres(0.08'f32))
        ex.light.air.pointLight(worldPoint( 1.25'f32, 0.24'f32, SparkRailZ), sparkCol, radius = metres(0.08'f32))

# ---------------------------------------------------------------------------
# 4. Unified CLI Entrypoint (`sculpt/scene_cli`)
# ---------------------------------------------------------------------------

when isMainModule:
  let customGrades = [("freight_noir", gradeFreightNoir())]
  let cli = parseSceneCliArgs(customGrades = customGrades)
  var sc = buildElevatorScene()
  let defaultDir =
    case (if cli.hasExplicitMode: cli.mode else: scmInspect)
    of scmPlayblast: "build/freight_elevator/playblast"
    of scmScout, scmLightSweep: "build/freight_elevator/scout"
    of scmAov: "build/freight_elevator/aovs"
    else: "build/freight_elevator/frames"
  runSceneCli(
    sc,
    defaultFrames = DefaultHeroFrames,
    arcs = extractMotionArcs(CartOrigin),
    defaultGrade = gradeFreightNoir(),
    defaultOutDir = defaultDir,
    fps = ElevatorFps,
    cliArgs = cli,
    customGrades = customGrades,
    applyDefaultGradeInRender = true,
    defaultWidth = 1280,
    defaultHeight = 548,
    defaultSpp = 16,
    defaultSlices = 3,
    defaultShutterDeg = 180.0'f32,
    defaultPlayblastWidth = 480,
    defaultPlayblastHeight = 206,
    defaultPlayblastSpp = 2,
    playblastStripVolumes = false,
    defaultScoutWidth = 672,
    defaultScoutHeight = 288,
    defaultScoutSpp = 4,
    defaultAovWidth = 840,
    defaultAovHeight = 360,
    defaultAovSpp = 8,
    defaultAovFrames = DefaultAovFrames,
    defaultMode = scmInspect,
    audioDurationSec = ElevatorDurationSec,
    totalFrames = ElevatorFrameCount,
  )
