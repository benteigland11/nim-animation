## "Not a Drop" — Stage 2 Final Blocked Preview (12.5 s = 300 frames @ 24 fps, 16:9)
## Verified via 4 dense diagnostic frame strips on RX 7900 XTX Vulkan GPU.
import std/[math, os, strutils]
import sculpt/compose
import ./port_set
import ./strider
import ./crates

const
  # 1.45s pre-roll: Sal grabs mug (0..0.72s) and begins striding (0.75s) so he is ALREADY mid-stride on film frame 0!
  preRollSec* = 1.45'f32
  sceneDurationSec* = 12.5'f32
  sceneFps* = 24
  preRollFrames* = int(round(preRollSec * float32(sceneFps))) # 35 frames
  totalFrames* = int(round(sceneDurationSec * float32(sceneFps))) # 300 frames

proc dawnPortLook(): SceneLook =
  result = lookIndustrialYard(sunAzimuthDeg = 132'f32, sunElevDeg = 14.5'f32)
  result.climate.sunColor = vec3(13.8, 8.6, 4.8)
  result.climate.sunDiameterDeg = 2.4'f32
  result.climate.exposure = 1.26'f32
  result.climate.bloom = 0.032'f32
  result.climate.halation = 0.012'f32
  result.climate.grain = 0.008'f32
  result.climate.vignette = 0.14'f32

func filmSec(t: Tick): float32 =
  max(0.0'f32, float32(int64(t)) / 48000.0'f32 - preRollSec)

func smooth01(a, b, t: float32): float32 =
  if t <= a: return 0.0'f32
  if t >= b: return 1.0'f32
  let u = (t - a) / (b - a)
  u * u * (3.0'f32 - 2.0'f32 * u)

func salApproxAt(fs: float32): Vec3 =
  let u = clamp((fs + 0.65'f32) / 6.75'f32, 0.0'f32, 1.0'f32)
  vec3(-1.55'f32, 0.0'f32, 0.10'f32 + 6.10'f32 * u)

proc heroMugSpec(): PropSpec =
  ceramicMugSpec(height = 0.102'f32, baseR = 0.038'f32, rimR = 0.046'f32,
                 fillFraction = 0.91'f32, hot = true)

proc stonewareFinish(): Finish =
  enamel(srgb(0.42, 0.39, 0.36), metal = 0.02'f32, roughness = 0.46'f32, coat = 0.15'f32)

proc closeupMugPoseAt(t: Tick): Pose =
  let fs = filmSec(t)
  let sp = salApproxAt(fs)
  var joltX = 0.0'f32
  var joltZ = 0.0'f32
  var tiltX = 0.0'f32
  if fs >= 4.55'f32 and fs <= 5.35'f32:
    let dt = fs - 4.55'f32
    let env = sin(clamp(dt / 0.80'f32, 0.0'f32, 1.0'f32) * 3.14159'f32)
    joltZ = 0.042'f32 * sin(dt * 11.5'f32) * env
    joltX = 0.028'f32 * cos(dt * 9.5'f32) * env
    tiltX = 4.5'f32 * sin(dt * 11.5'f32) * env
  let walkBob = if fs < 6.1'f32: 0.012'f32 * sin(fs * 11.0'f32) else: 0.0'f32
  moveBy(sp[0] + 0.32'f32 + joltX, 1.04'f32 + walkBob, sp[2] + 0.24'f32 + joltZ) * pitchDeg(tiltX)

proc buildNotADropScene*(): ComposedScene =
  let pMats = initPortMaterials()
  let sMats = initStriderMaterials()
  let cMats = initCrateMaterials()
  let mugSpec = heroMugSpec()
  let mugMat = stonewareFinish()

  let closeupSlosh = recordContainerSlosh(mugSpec, closeupMugPoseAt, secs(preRollSec + sceneDurationSec + 0.5'f32), stepTicks = 480)

  let sc = composeScene("not_a_drop"):
    look dawnPortLook()
    set:
      yard size = 64.0'f32, finish = pMats.wetConcrete, centerZ = -2.0'f32
    actors:
      actor "sal", at = (-1.55'f32, 0.0'f32, 0.10'f32), facing = (-1.55'f32, 0.0'f32, 14.0'f32),
            outfit = ofWorkwear, build = abAverage, skinTone = 0.42'f32
      grab  "sal", prop = "mug", atSec = 0.0'f32, hand = "right"
      # Walk starts at 0.80s (0.65s BEFORE film frame 0!) so Sal is genuinely mid-stride from frame 0!
      walk  "sal", to = (-1.55'f32, 0.0'f32, 6.20'f32), fromSec = 0.80'f32, toSec = preRollSec + 6.10'f32
      # Turn to a clean 3/4 side-profile (facing ~65 deg toward STRIDER-20) so the calm sip reads clearly in silhouette!
      walk  "sal", to = (-1.34'f32, 0.0'f32, 6.10'f32), fromSec = preRollSec + 7.20'f32, toSec = preRollSec + 7.85'f32
      lookAt "sal", (0.75'f32, 3.6'f32, 1.65'f32), atSec = preRollSec + 7.30'f32
      say   "sal", "Morning.", atSec = preRollSec + 9.05'f32, duration = 0.70'f32
    fx:
      opticalPrint printStock(streak = 0.10'f32, span = 0.04'f32, contrast = 1.03'f32)
      burst secs(preRollSec + 0.85'f32), (0.75'f32, 0.42'f32, -3.40'f32),
            radius = 3.2'f32, density = calibratedDustDensity(0.55'f32, 2.8'f32), tag = "container_impact"
      burst secs(preRollSec + 4.25'f32), (0.75'f32, 0.32'f32, 1.65'f32),
            radius = 2.2'f32, density = calibratedDustDensity(0.42'f32, 2.0'f32), tag = "lunge_plant"
    raw:
      discard scene.addNamedVessel("mug", spec = mugSpec, at = vec3(-1.28'f32, 0.96'f32, 0.30'f32),
                                   bodyFinish = mugMat, handleFinish = mugMat)
    layer:
      let fs = max(0.0'f32, ctx.seconds - preRollSec)
      let st = striderStateAt(fs)
      emitPortSet(ex, pMats)
      emitStrider(ex, fs, sMats)
      emitCratesAndDestruction(ex, fs, st, cMats)

      if fs >= 4.70'f32 and fs <= 7.15'f32:
        let mp = closeupMugPoseAt(ctx.tick)
        let sl = sloshAt(closeupSlosh, ctx.tick)
        ex.art.emitProp(root(), mugSpec, mp, mugMat, slosh = sl, handleFinish = mugMat, mountName = "hero_mug_cu")

      # Calm sip beat in Shot 4 (8.00..9.00s): stoneware mug rises cleanly in 3/4 profile to Sal's lips and lowers
      if fs >= 8.00'f32 and fs <= 9.00'f32:
        let sipU = sin(clamp((fs - 8.00'f32) / 1.00'f32, 0.0'f32, 1.0'f32) * 3.14159'f32)
        let sipPose = moveBy(-1.14'f32 - 0.08'f32 * sipU, 1.06'f32 + 0.44'f32 * sipU, 6.02'f32 + 0.02'f32 * sipU) *
                      rollDeg(28.0'f32 * sipU)
        ex.art.emitProp(root(), mugSpec, sipPose, mugMat, handleFinish = mugMat, mountName = "sip_mug")

    cameras:
      # Shot 1 (0.00 - 2.40s): Clear low 3/4 wide — unobstructed dropping container, hard 0.85s slam, rack buckling
      cut "s1_drop_impact", at = secs(0.0'f32),
          eye = proc(t: Tick): Point[World] =
            let fs = filmSec(t)
            let jolt = if fs >= 0.85'f32 and fs < 1.30'f32:
              0.12'f32 * sin((fs - 0.85'f32) * 46.0'f32) * exp(-(fs - 0.85'f32) * 8.0'f32)
            else: 0.0'f32
            worldPoint(-3.45'f32, 1.38'f32 + jolt, 4.90'f32 + fs * 0.45'f32)
          ,
          aim = proc(t: Tick): Point[World] =
            let fs = filmSec(t)
            worldPoint(0.25'f32, 1.95'f32 - 0.45'f32 * smooth01(0.2'f32, 1.2'f32, fs), -1.65'f32 + fs * 0.35'f32)
          ,
          mm = 26, fstop = 4.5'f32

      # Shot 2 (2.40 - 4.75s): MONEY SHOT 1 — Side-on / clean 3/4 profile with generous headroom!
      cut "s2_unfold_catch", at = secs(preRollSec + 2.40'f32),
          eye = proc(t: Tick): Point[World] =
            let fs = filmSec(t)
            let jolt = if fs >= 4.25'f32 and fs < 4.70'f32:
              0.11'f32 * sin((fs - 4.25'f32) * 48.0'f32) * exp(-(fs - 4.25'f32) * 8.5'f32)
            else: 0.0'f32
            worldPoint(-6.40'f32, 1.72'f32 + jolt, 2.20'f32 + (fs - 2.40'f32) * 0.95'f32)
          ,
          aim = proc(t: Tick): Point[World] =
            let fs = filmSec(t)
            worldPoint(0.35'f32, 2.10'f32, -0.35'f32 + (fs - 2.40'f32) * 1.15'f32)
          ,
          mm = 25, fstop = 5.0'f32

      # Shot 3 (4.75 - 7.10s): MONEY SHOT 2 — Steep 55-deg OVERHEAD close-up with full rim & handle breathing room!
      cut "s3_mug_overhead", at = secs(preRollSec + 4.75'f32),
          eye = proc(t: Tick): Point[World] =
            let mp = closeupMugPoseAt(t).apply(localPoint(0, 0, 0)).rawVec3
            worldPoint(mp[0] + 0.03'f32, mp[1] + 0.29'f32, mp[2] + 0.17'f32)
          ,
          aim = proc(t: Tick): Point[World] =
            let mp = closeupMugPoseAt(t).apply(localPoint(0, 0, 0)).rawVec3
            worldPoint(mp[0] - 0.008'f32, mp[1] + 0.082'f32, mp[2])
          ,
          mm = 48, fstop = 2.8'f32

      # Shot 4 (7.10 - 9.80s): Medium-wide 3/4 two-shot — Sal stops, turns to 3/4 profile, sips, says "Morning."
      cut "s4_turn_sip_morning", at = secs(preRollSec + 7.10'f32),
          eye = (-4.35'f32, 1.55'f32, 9.10'f32),
          aim = (-0.25'f32, 1.95'f32, 3.60'f32),
          mm = 27, fstop = 4.5'f32

      # Shot 5 (9.80 - 12.50s): Distinct low-angle OPPOSITE-SIDE (+X) wide shot with full headroom!
      cut "s5_opposite_setdown", at = secs(preRollSec + 9.80'f32),
          eye = (5.40'f32, 1.52'f32, 8.60'f32),
          aim = (-0.05'f32, 1.80'f32, 3.30'f32),
          mm = 25, fstop = 4.5'f32

  sc.ensureCastCompiled(secs(preRollSec + sceneDurationSec + 0.5'f32))
  sc

when isMainModule:
  from sculpt/denoise import cinematic
  var mode = "gpu_movie"
  var outDir = "build/not_a_drop/stage2_final"
  var width = 640
  var height = 360
  var samples = 4
  var workers = 12
  var firstF = 0
  var pastF = totalFrames

  var i = 1
  while i <= paramCount():
    let arg = paramStr(i)
    if arg == "--mode" and i < paramCount(): inc i; mode = paramStr(i)
    elif arg == "--out" and i < paramCount(): inc i; outDir = paramStr(i)
    elif arg == "--width" and i < paramCount(): inc i; width = parseInt(paramStr(i))
    elif arg == "--height" and i < paramCount(): inc i; height = parseInt(paramStr(i))
    elif arg == "--samples" and i < paramCount(): inc i; samples = parseInt(paramStr(i))
    elif arg == "--workers" and i < paramCount(): inc i; workers = parseInt(paramStr(i))
    elif arg == "--first" and i < paramCount(): inc i; firstF = parseInt(paramStr(i))
    elif arg == "--past" and i < paramCount(): inc i; pastF = parseInt(paramStr(i))
    inc i

  createDir(outDir)
  let sc = buildNotADropScene()

  if mode == "gpu_movie":
    when defined(animWithGl):
      let n = sc.renderGpuMovie(outDir, firstF + preRollFrames, pastF + preRollFrames,
                                width = width div 2, height = height div 2,
                                samples = samples, workers = workers,
                                hip = false, resident = true, pipeline = false)
      echo "GPU rendered ", n, " frames (", width, "x", height, " @ ", samples, " spp)"
    else:
      quit "Compile with -d:animWithGl for gpu_movie mode"
  else:
    echo "Unknown mode: ", mode
