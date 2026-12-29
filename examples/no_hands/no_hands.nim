## "No Hands" — Pass 2 (17.0s @ 24 fps = 408 frames, 4:5 phone-native)
## One shared VehicleMotion timeline drives the autonomous balance solver,
## 14 large overhead pendulum straps, a rolling aluminum soda can, integrated
## tunnel/station travel, sliding commuter doors, camera vibration, and synced audio.
import std/[math, os, strutils, strformat, json]
import sculpt/compose
import sculpt/vehicle_frame
import sculpt/fittedcast
import sculpt/stagecast
import ./train_car

const
  sceneDurationSec* = 17.0'f32
  sceneFps* = 24
  totalFrames* = int(round(sceneDurationSec * float32(sceneFps))) ## 408

proc nightTrainMotion*(): VehicleMotion =
  ## 6 escalating horizontal car-acceleration pulses opening ON MOTION at 0.15s:
  ## 1) 0.15s opening jolt (triggers reach-toward-pole -> deliberate refusal!)
  ## 2) 3.40s sharp left curve (low-angle footwork & rolling can shot)
  ## 3) 6.50s S-curve whipback right (hero still 3/4 dynamic shot)
  ## 4) 10.20s station approach hard brake (side-profile forward-inertia shot)
  ## 5) 12.10s final heavy stop brake into illuminated station platform
  ## 6) 14.15s cheeky air-brake release micro-jolt after relaxing, right before doors open!
  VehicleMotion(
    initialSpeedMps: 14.2'f32,
    pulses: @[
      accelPulse(0.15'f32, 0.62'f32,  1.40'f32, -0.30'f32, rampSec = 0.05'f32),
      accelPulse(3.40'f32, 0.72'f32, -1.72'f32, -0.25'f32, rampSec = 0.06'f32),
      accelPulse(6.50'f32, 0.72'f32,  1.82'f32, -0.30'f32, rampSec = 0.06'f32),
      accelPulse(10.20'f32, 0.85'f32, -0.15'f32, -1.78'f32, rampSec = 0.07'f32),
      accelPulse(12.10'f32, 0.82'f32,  0.18'f32, -1.68'f32, rampSec = 0.07'f32),
      accelPulse(14.15'f32, 0.42'f32, -1.18'f32,  0.38'f32, rampSec = 0.04'f32),
    ]
  )

func poleRefusalCurve(s: float32): float32 =
  ## Hand instinctively darts toward the grab pole on the opening jolt (0.28..0.85s),
  ## hovers inches away (0.85..1.18s), then deliberately pulls back (1.18..1.65s)!
  if s < 0.28'f32 or s > 1.68'f32: return 0'f32
  if s < 0.85'f32:
    let u = (s - 0.28'f32) / 0.57'f32
    return 0.90'f32 * u * u * (3'f32 - 2'f32 * u)
  if s < 1.18'f32:
    return 0.90'f32
  let u = (1.68'f32 - s) / 0.50'f32
  return 0.90'f32 * u * u * (3'f32 - 2'f32 * u)

proc nightTrainLook(): SceneLook =
  lookNightPort()

proc buildNoHandsScene*(): tuple[sc: ComposedScene, take: BalanceTake, vm: VehicleMotion, canTrack: FloorRollTrack] =
  let vm = nightTrainMotion()
  let durTick = Tick(int64(round((sceneDurationSec + 0.5'f32) * 48000.0'f32)))
  let mats = initTrainMaterials()

  # 14 large overhead pendulum grab-straps driven by the shared car acceleration!
  var straps = newSeq[PendulumTrack](14)
  for i in 0 ..< 14:
    let lenM = 0.44'f32 + 0.018'f32 * float32(i mod 3)
    let damp = 0.065'f32 + 0.012'f32 * float32(i mod 4)
    let gain = 1.95'f32 + 0.14'f32 * float32(i mod 3)
    straps[i] = vm.pendulumSwing(lengthM = lenM, damping = damp, duration = durTick, gain = gain)

  # Rolling red-and-silver aluminum soda can on its side driven by the SAME acceleration!
  let canTrack = vm.floorRoll(
    x0 = -0.18'f32, z0 = 0.42'f32,
    radiusM = 0.033'f32, kInertia = 0.65'f32,
    muRoll = 0.012'f32, drag = 0.16'f32,
    minX = -0.66'f32, maxX = 0.66'f32,
    minZ = -1.65'f32, maxZ = 1.65'f32,
    restitution = 0.48'f32, duration = durTick
  )

  # Hero passenger: ofCasual pullover (tight clean wrist cuff, responsive shoulders!)
  let (build, style) = defaultActorStyle(abAverage)
  let heroFace = defaultActor("commuter", ofCasual).face
  let mb = ModelBlock(build: build, style: style)
  let actor = walkingModel(heroFace, mb, defaultSkinAlbedo(0.55'f32))

  let actorYaw = -0.16'f32
  let rules = balanceRules(mass = 73.0, height = 0.94, width = 0.21, clearance = 0.082, maxSteps = 12)
  let bTake = recoverArticulated(vm.toPushTrack(73.0'f32, actorYawRad = actorYaw), durTick, style, build,
                                 rules, ticks = 100, close = regroup(width = 0.19, duration = 0.42, clearance = 0.055))

  let savedTake = bTake
  let savedStyle = style
  let motion: MotionIntent = func(t: Tick): WalkBeat =
    let s = float32(int64(t)) / 48000.0'f32
    let reach = poleRefusalCurve(s)
    savedTake.naturalBalanceBeat(savedStyle, t, armFlexBias = 0.20'f32, poleSide = 1.0'f32, poleReach = reach)

  # Head/gaze acting: glances at the pole during refusal (0.3..1.7s), shakes chin slightly,
  # tracks the car jolts, and glances left toward the opening doors at 14.9..17.0s!
  let dirLook: WalkDirection = func(t: Tick, body: WalkBeat): ActingPose =
    let s = float32(int64(t)) / 48000.0'f32
    let f = savedTake.balanceAt(t)
    let brace = clamp(f.response.float32, 0'f32, 1'f32)
    let lookX =
      if s < 1.25'f32: 0.72'f32    ## Eyes on the tempting pole!
      elif s < 2.2'f32: -0.18'f32  ## Deliberate turn away ("nope")
      elif s > 14.7'f32: -0.85'f32 ## Glance toward the opening station doors
      else: clamp(-f.commandVelocity[0].float32 * 0.70'f32, -0.45'f32, 0.55'f32)
    let lookY = if s > 1.15'f32 and s < 2.0'f32: 0.06'f32 else: -0.08'f32 - 0.10'f32 * brace
    let mark = worldPoint(lookX, lookY, 2.1'f32)
    let face = expression(blink = blinkAt(s, 2.8'f32, 0.14'f32), smile = if s > 14.6'f32: 0.18'f32 else: 0.02'f32)
    shiftFocus(mark, mark, 0).directLook(heroFace.role, t, face,
      Reaction(breath: 0.34'f32 + 0.18'f32 * brace + 0.10'f32 * sin(2.4'f32 * s)),
      bank = body.stance.bank * 0.50'f32)

  let walkTake = actor.performModel(motion, durTick, direction = dirLook, motors = bTake.recoveryMotors)
  let outfitFit = walkTake.fitOutfit(defaultOutfit(ofCasual))
  let actorSite = root().child("passenger", moveBy(-0.04'f32, 0.0'f32, -0.10'f32) * yaw(radians(actorYaw)))

  # Check foot clearances against bench edges (benches start at |x| = 0.75m)
  var maxFootX = 0'f32
  for k in 0 ..< 170:
    let f = bTake.balanceAt(secToTick(float32(k) * 0.1'f32))
    for fi in 0..1:
      let wx = -0.04'f32 + f.soles[fi][0] * cos(actorYaw) - f.soles[fi][2] * sin(actorYaw)
      maxFootX = max(maxFootX, abs(wx))
  echo fmt"Solver survived to {float32(int64(bTake.lastBalanceTick))/48000.0:.2f}s | max|footX|={maxFootX:.3f}m (bench at 0.75m) | canBounces={canTrack.bounces.len}"

  let capturedVm = vm
  let capturedStraps = straps
  let capturedCan = canTrack
  let capturedMats = mats
  let capturedFit = outfitFit
  let capturedSite = actorSite

  let sc = composeScene("no_hands"):
    look nightTrainLook()
    layer:
      emitTrainCar(ex, ctx.tick, capturedVm, capturedStraps, capturedCan, capturedMats)
      ex.art.addModel(capturedSite, capturedFit, ctx.tick)

  proc vibEye(base: Vec3): PointTrack =
    let vmRef = capturedVm
    let b = base
    result = func(t: Tick): Point[World] =
      let p = b + vmRef.cameraVibration(t)
      worldPoint(p[0], p[1], p[2])

  discard sc.stage.addShot("s1_refusal",       secToTick(0.0'f32),  vibEye(vec3(-0.32'f32, 1.38'f32, 1.62'f32)), worldPoint( 0.12'f32, 1.30'f32, -0.06'f32), mm = 44.0'f32, stop = 4.0'f32)
  discard sc.stage.addShot("s2_low_feet",      secToTick(3.1'f32),  vibEye(vec3( 0.42'f32, 0.34'f32, 1.55'f32)), worldPoint(-0.08'f32, 0.78'f32, -0.08'f32), mm = 34.0'f32, stop = 4.0'f32)
  discard sc.stage.addShot("s3_whipback_hero", secToTick(6.2'f32),  vibEye(vec3(-0.46'f32, 1.18'f32, 2.08'f32)), worldPoint( 0.06'f32, 1.06'f32, -0.10'f32), mm = 36.0'f32, stop = 4.0'f32)
  discard sc.stage.addShot("s4_side_brake",    secToTick(9.8'f32),  vibEye(vec3(-0.74'f32, 1.12'f32, 0.88'f32)), worldPoint( 0.16'f32, 1.02'f32, -0.18'f32), mm = 32.0'f32, stop = 4.0'f32)
  discard sc.stage.addShot("s5_door_payoff",   secToTick(13.6'f32), vibEye(vec3( 0.44'f32, 1.24'f32, 1.88'f32)), worldPoint(-0.24'f32, 1.10'f32, -0.72'f32), mm = 34.0'f32, stop = 4.0'f32)

  (sc, bTake, vm, canTrack)

proc exportAudioCues(path: string, take: BalanceTake, vm: VehicleMotion, canTrack: FloorRollTrack) =
  let contacts = take.extractFootContacts()
  var jContacts = newJArray()
  for c in contacts:
    jContacts.add %*{"tSec": float32(int64(c.tick)) / 48000.0'f32, "foot": c.foot, "impact": c.impactSpeed}
  var jBounces = newJArray()
  for b in canTrack.bounces:
    jBounces.add %*{"tSec": float32(int64(b.tick)) / 48000.0'f32, "speed": b.speedMps, "axis": b.axis}
  var jPulses = newJArray()
  for p in vm.pulses:
    jPulses.add %*{
      "startSec": float32(int64(p.startTick)) / 48000.0'f32,
      "stopSec": float32(int64(p.stopTick)) / 48000.0'f32,
      "ax": p.accel[0], "az": p.accel[2],
    }
  var jCurve = newJArray()
  let steps = int(sceneDurationSec * 20.0'f32)
  for k in 0 .. steps:
    let s = float32(k) * 0.05'f32
    let t = secToTick(s)
    let tr = vm.carTravelAt(t)
    let a = vm.carAccelAt(t)
    let rs = canTrack.floorRollAt(t)
    jCurve.add %*{
      "tSec": s, "speedMps": tr.speedMps, "distM": tr.distM,
      "ax": a[0], "az": a[2],
      "canSpeed": hypot(rs.vx, rs.vz),
    }
  let doc = %*{
    "durationSec": sceneDurationSec,
    "fps": sceneFps,
    "doorOpenStartSec": 14.90,
    "doorOpenEndSec": 16.25,
    "footContacts": jContacts,
    "canBounces": jBounces,
    "pulses": jPulses,
    "curve20Hz": jCurve,
  }
  writeFile(path, doc.pretty())
  echo fmt"Wrote audio cues to {path}: {contacts.len} foot contacts, {canTrack.bounces.len} can bounces"

when isMainModule:
  var mode = "stills"
  var outDir = "build/no_hands/scout_p2"
  var width = 576
  var height = 720
  var samples = 4
  var workers = 4
  var firstF = 0
  var pastF = totalFrames
  var frameList: seq[int] = @[20, 94, 168, 258, 386]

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
    elif arg == "--frames" and i < paramCount():
      inc i
      frameList = @[]
      for tok in paramStr(i).split(','):
        if tok.len > 0: frameList.add parseInt(tok)
    inc i

  let (sc, bTake, vm, canTrack) = buildNoHandsScene()

  if mode == "cues":
    createDir(parentDir(outDir))
    exportAudioCues(outDir, bTake, vm, canTrack)
    quit 0

  createDir(outDir)
  when defined(animWithGl):
    if mode == "stills":
      for f in frameList:
        let n = sc.renderGpuMovie(outDir, f, f + 1,
                                  width = width div 2, height = height div 2,
                                  samples = samples, workers = workers,
                                  hip = false, resident = true, pipeline = false)
        echo "Rendered still frame ", f, " (", n, ")"
    elif mode == "movie":
      let n = sc.renderGpuMovie(outDir, firstF, pastF,
                                width = width div 2, height = height div 2,
                                samples = samples, workers = workers,
                                hip = false, resident = true, pipeline = false)
      echo "Rendered movie ", n, " frames (", width, "x", height, " @ ", samples, " spp)"
    else:
      quit "Unknown mode: " & mode
  else:
    quit "Compile with -d:animWithGl for GPU rendering"
