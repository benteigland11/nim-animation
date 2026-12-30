## "No Hands" — Pass 6 Full Cut (10.8s @ 24 fps = 260 frames, 4:5 phone-native)
## Three escalating sharp-jolt beats driven by sculpt/vehicle_frame + sculpt/recovery:
##   Shot 1 (0.0-3.5s): Reach -> hesitate -> deliberate refusal at Yellow Pole #1 -> -6.0 m/s^2 braking lunge + aisle walk
##   Shot 2 (3.5-6.8s): +5.0 m/s^2 sideways whipback catch across the aisle with wide counterbalance arms
##   Shot 3 (6.8-10.8s): Hardest -6.3 m/s^2 braking jolt throws passenger to Yellow Pole #2 -> finally grabs it & smirks!
import std/[math, os, strutils, strformat, json]
import sculpt/compose
import sculpt/vehicle_frame
import sculpt/fittedcast
import sculpt/stagecast
import sculpt/wardroberack
import sculpt/casting
import sculpt/skinfinish
import sculpt/effects
import sculpt/bodyaction
import sculpt/recovery
import ./train_car

const
  sceneDurationSec* = 8.05'f32
  sceneFps* = 24
  totalFrames* = int(round(sceneDurationSec * float32(sceneFps)))
  shot1EndSec* = 3.20'f32
  shot2EndSec* = 5.25'f32
  grabAudioSec* = 6.14'f32

  actorPos1* = vec3(-0.12'f32, 0.0'f32, -1.40'f32)
  actorPos2* = vec3( 0.12'f32, 0.0'f32, -0.35'f32)
  actorPos3* = vec3(-0.12'f32, 0.0'f32,  0.20'f32)
  actorYaw*  = 0.0'f32

  pole1WorldX* = actorPos1[0] + 0.56'f32
  pole1WorldZ* = actorPos1[2] + 0.08'f32
  pole2WorldX* = actorPos3[0] + 0.51'f32
  pole2WorldZ* = actorPos3[2] + 0.68'f32

let
  neutralAdult = readPerformer(readFile("examples/outskirts/adult.mesh"), readFile("examples/outskirts/adult.acting"))
  adultBasis = readBasis(neutralAdult, readFile("examples/outskirts/adult.shapes"))
  adultPigment = pigmentMap(readFile("examples/outskirts/adult.pigment"))
  commuterBaseSkin = enamel(vec3(0.32'f32, 0.145'f32, 0.095'f32), 0'f32, 0.48'f32, sss = 0.34'f32,
                            sssRadius = vec3(0.0021'f32, 0.00092'f32, 0.00049'f32))

material commuterFaceMat:
  finish skinLayer(adultPigment, tint = vec3(0.76'f32, 0.78'f32, 0.80'f32), beard = 0.13'f32)

const commuterFaceShape = FaceShape(
  jaw: 0.54'f32, chin: 0.38'f32, cleft: 0.15'f32, angular: 0.35'f32,
  cheekbones: 0.44'f32, hollow: 0.24'f32, noseWidth: 0.52'f32, nostrils: 0.34'f32,
  noseDepth: 0.36'f32, noseTip: 0.20'f32, crook: 0.08'f32, brow: 0.42'f32,
  asymmetry: 0.18'f32, lip: 0.48'f32, lowerLip: 0.52'f32, smileLines: 0.20'f32, underEye: 0.12'f32
)

proc buildCommuterFace(): CastFace =
  castFace(
    adultBasis, commuterFaceShape, commuterBaseSkin.coated(shader = commuterFaceMatShader),
    iris = vec3(0.075'f32, 0.044'f32, 0.022'f32),
    hair = vec3(0.024'f32, 0.016'f32, 0.012'f32),
    style = shortCrop, hairs = 24000, stubbleMm = 1.0'f32,
    eyeFinish = softFilm, lidLift = [0.06'f32, 0.08'f32]
  )

proc commuterOutfit(): Outfit =
  let denim = trouserPattern(15, 0.56, bend = 0.008, line = trouserLine(388, 456, 0, 9))
  let trainers = shoePair(vec3(0.045, 0.050, 0.062), 0.78, ShoeStyle.trainer)
  let workFit = fitProfile(chest=22, waist=21, hem=21, front=14, blade=17, shortenFront=7,
                           sleeve=8, crown=2.93, underarm=5.54, scye=0.59, roll=4)
  let fieldBlock = patterns[flight].withShoulderEase(9, 14, 6).withCanvas(3, 0, 26).withTurnDown(fall=39, spread=60)
  let creamShirt = shirtPiece(suiting(vec3(0.11, 0.13, 0.065), weight=0.84, flex=1.7, stretch=2.1, grip=0.72),
                              ease=9, shortenFront=14, sleeves=shirtSleeve(ease=3, gap=3.5, cuff=12))
  assemble(
    upperPiece(garment(flight, fieldBlock, support = ShoulderSupport.responsive),
               workFit, suiting(vec3(0.13, 0.155, 0.075), SuitWeave.twill, weight=1.10, flex=0.65, roughness=0.82),
               GarmentDetail.field),
    trouserPiece(denim, vec3(0.032, 0.052, 0.085)),
    trainers,
    shirt = creamShirt,
    front = CoatFront.buttoned
  ).changePieces(headwear = Headwear.beanie)

proc masterTrainMotion(): VehicleMotion =
  VehicleMotion(
    initialSpeedMps: 7.2'f32,
    pulses: @[
      accelPulse(1.50'f32, 0.17'f32,  0.0'f32, -6.0'f32, rampSec = 0.04'f32),
      accelPulse(3.45'f32, 0.17'f32,  5.0'f32, -1.2'f32, rampSec = 0.04'f32),
      accelPulse(5.50'f32, 0.17'f32,  0.0'f32, -6.3'f32, rampSec = 0.04'f32),
    ]
  )

func smoothstep(a, b, x: float32): float32 =
  let u = clamp((x - a) / (b - a), 0'f32, 1'f32)
  u * u * (3'f32 - 2'f32 * u)

func refusalCurve(s: float32): float32 =
  if s < 0.45'f32:
    return smoothstep(0.05'f32, 0.45'f32, s)
  elif s < 0.95'f32:
    return 1.0'f32
  elif s < 1.45'f32:
    return 1.0'f32 - smoothstep(0.95'f32, 1.45'f32, s)
  else:
    return 0.0'f32

func grabCurveL(localS: float32): float32 =
  smoothstep(0.60'f32, 0.92'f32, localS)

func grabCurveR(localS: float32): float32 =
  smoothstep(0.68'f32, 1.02'f32, localS)

proc nightTrainLook(): SceneLook =
  var look = lookNightPort()
  look.climate.exposure = 3.05'f32
  look.climate.ambient = vec3(0.048'f32, 0.044'f32, 0.042'f32)
  look

proc buildNoHands() =
  let vm = masterTrainMotion()
  let durTick = secToTick(sceneDurationSec)
  let mats = initTrainMaterials()

  var straps = newSeq[PendulumTrack](12)
  for i in 0..<12:
    let lenM = 0.30'f32 + 0.018'f32 * float32(i mod 3)
    let damp = 0.038'f32 + 0.008'f32 * float32(i mod 4)
    let gain = 2.45'f32 + 0.16'f32 * float32(i mod 3)
    straps[i] = vm.pendulumSwing(lengthM = lenM, damping = damp, gain = gain, duration = durTick)

  let canTrack = vm.floorRoll(x0 = 0'f32, z0 = 0'f32, radiusM = 0.034'f32,
                              muRoll = 0.015'f32, drag = 0.2'f32,
                              minX = -0.6'f32, maxX = 0.6'f32, minZ = -2.0'f32, maxZ = 2.0'f32,
                              restitution = 0.4'f32, duration = durTick)

  let (build, style) = defaultActorStyle(abAverage)
  let heroFace = buildCommuterFace()
  let mb = ModelBlock(build: build, style: style)
  let actor = walkingModel(heroFace, mb, vec3(0.36'f32, 0.20'f32, 0.13'f32))
  let outfit = commuterOutfit()

  let hoverArm = solveArmGoal(build, style.grade, vec3(0.45'f32, -0.24'f32, 0.22'f32), elbowOut = 0.20'f32)
  let grabArmL = solveArmGoal(build, style.grade, vec3(0.44'f32, -0.14'f32, 0.40'f32), elbowOut = 0.22'f32)
  let grabArmR = ArmPose(swing: 0.56'f32, flexion: 0.94'f32, outward: -0.34'f32, carry: 0.34'f32)

  let rulesStand = balanceRules(mass = 73.0, height = 0.94, width = 0.19, clearance = 0.082, maxSteps = 12)
  let rulesWalk  = balanceRules(mass = 73.0, height = 0.94, width = 0.19, clearance = 0.082, maxSteps = 16)
  const walkAfter = walkingIntent(loose, speed = 0.78, afterRecovery = true)

  let dur1 = secToTick(shot1EndSec + 0.1'f32)
  let vm1 = VehicleMotion(initialSpeedMps: 7.2'f32, pulses: @[
    accelPulse(1.50'f32, 0.17'f32, 0.0'f32, -6.0'f32, rampSec = 0.04'f32)
  ])
  let tk1 = dynamicWalk(vm1.toPushTrack(73.0'f32), dur1, style, build, walkAfter, rules = rulesWalk)

  let dur2 = secToTick(shot2EndSec - shot1EndSec + 0.1'f32)
  let vm2 = VehicleMotion(initialSpeedMps: 6.2'f32, pulses: @[
    accelPulse(0.25'f32, 0.17'f32, 5.0'f32, -1.2'f32, rampSec = 0.04'f32)
  ])
  let tk2 = recoverArticulated(vm2.toPushTrack(73.0'f32), dur2, style, build, rules = rulesStand, close = regroup())

  let dur3 = secToTick(sceneDurationSec - shot2EndSec + 0.1'f32)
  let vm3 = VehicleMotion(initialSpeedMps: 6.0'f32, pulses: @[
    accelPulse(0.25'f32, 0.17'f32, 0.0'f32, -6.3'f32, rampSec = 0.04'f32)
  ])
  let tk3 = recoverArticulated(vm3.toPushTrack(73.0'f32), dur3, style, build, rules = rulesStand, close = regroup())

  let st = style; let ha = hoverArm; let grL = grabArmL; let grR = grabArmR

  let m1 = func(t: Tick): WalkBeat =
    let s = float32(int64(t)) / 48000.0'f32
    result = tk1.recoveryBeat(st, t)
    let r = refusalCurve(s)
    if r > 0.001'f32:
      var a = result.stance.arms[1]
      a.swing   = a.swing   + (ha.swing   - a.swing)   * r
      a.flexion = a.flexion + (ha.flexion - a.flexion) * r
      a.outward = a.outward + (ha.outward - a.outward) * r
      a.carry   = a.carry   + (ha.carry   - a.carry)   * r
      result.stance.arms[1] = a
      result.greeting[1] = clamp(0.68'f32 * r, 0'f32, 0.72'f32)
  let d1: WalkDirection = func(t: Tick, body: WalkBeat): ActingPose =
    let s = float32(int64(t)) / 48000.0'f32
    let brace = clamp(tk1.balanceAt(t).response.float32, 0'f32, 1'f32)
    let lookX = if s < 1.00'f32: 1.05'f32 elif s < 1.58'f32: -0.25'f32 else: 0.05'f32
    let lookY = if s < 1.00'f32: -0.14'f32 elif s < 1.58'f32: 0.04'f32 else: -0.08'f32 - 0.14'f32 * brace
    let smile = if s > 1.05'f32 and s < 1.62'f32: 0.20'f32 else: 0.03'f32
    let blink = blinkAt(s, 1.08'f32, 0.13'f32)
    let mark = worldPoint(lookX, lookY, 1.9'f32)
    shiftFocus(mark, mark, 0).directLook(heroFace.role, t, expression(blink = blink, smile = smile),
      Reaction(breath: 0.34'f32 + 0.22'f32 * brace), bank = body.stance.bank * 0.45'f32)
  let wt1 = actor.performModel(m1, dur1, direction = d1, motors = tk1.recoveryMotors)
  let fit1 = wt1.fitOutfit(outfit)

  let m2 = func(t: Tick): WalkBeat = tk2.recoveryBeat(st, t)
  let d2: WalkDirection = func(t: Tick, body: WalkBeat): ActingPose =
    let s = float32(int64(t)) / 48000.0'f32
    let f = tk2.balanceAt(t)
    let brace = clamp(f.response.float32, 0'f32, 1'f32)
    let lookX = clamp(-f.commandVelocity[0].float32 * 0.7'f32, -0.55'f32, 0.55'f32)
    let mark = worldPoint(lookX, -0.06'f32 - 0.14'f32 * brace, 1.9'f32)
    shiftFocus(mark, mark, 0).directLook(heroFace.role, t, expression(blink = blinkAt(s, 1.80'f32, 0.13'f32), smile = 0.04'f32),
      Reaction(breath: 0.38'f32 + 0.24'f32 * brace), bank = body.stance.bank * 0.45'f32)
  let wt2 = actor.performModel(m2, dur2, direction = d2, motors = tk2.recoveryMotors)
  let fit2 = wt2.fitOutfit(outfit)

  let m3 = func(t: Tick): WalkBeat =
    let s = float32(int64(t)) / 48000.0'f32
    result = tk3.recoveryBeat(st, t)
    let gL = grabCurveL(s)
    let gR = grabCurveR(s)
    if gL > 0.001'f32:
      var a = result.stance.arms[1]
      a.swing   = a.swing   + (grL.swing   - a.swing)   * gL
      a.flexion = a.flexion + (grL.flexion - a.flexion) * gL
      a.outward = a.outward + (grL.outward - a.outward) * gL
      a.carry   = a.carry   + (grL.carry   - a.carry)   * gL
      result.stance.arms[1] = a
      result.greeting[1] = 0.0'f32
      result.grasp[1] = smoothstep(0.28'f32, 0.92'f32, gL)
      result.stance.bank = result.stance.bank + 0.145'f32 * gL
    discard gR; discard grR
  let d3: WalkDirection = func(t: Tick, body: WalkBeat): ActingPose =
    let s = float32(int64(t)) / 48000.0'f32
    let brace = clamp(tk3.balanceAt(t).response.float32, 0'f32, 1'f32)
    let lookX = if s < 0.95'f32: 0.12'f32 elif s < 2.05'f32: 0.95'f32 else: -0.35'f32
    let lookY = if s < 0.95'f32: -0.10'f32 - 0.14'f32 * brace elif s < 2.05'f32: -0.24'f32 else: 0.04'f32
    let smile = if s > 2.20'f32: smoothstep(2.20'f32, 2.95'f32, s) * 0.34'f32 else: 0.02'f32
    let blink = max(blinkAt(s, 1.85'f32, 0.13'f32), blinkAt(s, 3.20'f32, 0.13'f32))
    let mark = worldPoint(lookX, lookY, 1.9'f32)
    shiftFocus(mark, mark, 0).directLook(heroFace.role, t, expression(blink = blink, smile = smile),
      Reaction(breath: 0.36'f32 + 0.24'f32 * brace + 0.08'f32 * sin(2.6'f32 * s)),
      bank = body.stance.bank * 0.45'f32)
  let wt3 = actor.performModel(m3, dur3, direction = d3, motors = tk3.recoveryMotors)
  let fit3 = wt3.fitOutfit(outfit)

  let site1 = root().child("p1", moveBy(actorPos1[0], actorPos1[1], actorPos1[2]) * yaw(radians(actorYaw)))
  let site2 = root().child("p2", moveBy(actorPos2[0], actorPos2[1], actorPos2[2]) * yaw(radians(actorYaw)))
  let site3 = root().child("p3", moveBy(actorPos3[0], actorPos3[1], actorPos3[2]) * yaw(radians(actorYaw)))

  let tCut1 = secToTick(shot1EndSec)
  let tCut2 = secToTick(shot2EndSec)

  let sc = composeScene("no_hands"):
    look nightTrainLook()
    layer:
      emitTrainCar(ex, ctx.tick, vm, straps, canTrack, mats,
                   heroPoleX = pole1WorldX, heroPoleZ = pole1WorldZ,
                   heroPole2X = pole2WorldX, heroPole2Z = pole2WorldZ,
                   showCan = false)
      if ctx.tick < tCut1:
        ex.art.addModel(site1, fit1, ctx.tick)
      elif ctx.tick < tCut2:
        ex.art.addModel(site2, fit2, Tick(int64(ctx.tick) - int64(tCut1)))
      else:
        ex.art.addModel(site3, fit3, Tick(int64(ctx.tick) - int64(tCut2)))

  proc smoothPelvisZ(tk: BalanceTake, baseZ: float32, tLocal: Tick, maxT: Tick): float32 =
    var s = 0'f32
    for j in -6..6:
      let tj = Tick(clamp(int64(tLocal) + int64(j) * 2000, 0'i64, int64(maxT)))
      s += tk.balanceAt(tj).state.position[1].float32
    baseZ + s / 13.0'f32

  let eye1: PointTrack = func(t: Tick): Point[World] =
    let az = smoothPelvisZ(tk1, actorPos1[2], t, dur1)
    let off = vm.cameraVibration(t)
    worldPoint(-0.82'f32 + off[0], 1.06'f32 + off[1], az + 1.98'f32 + off[2])
  let tgt1: PointTrack = func(t: Tick): Point[World] =
    let az = smoothPelvisZ(tk1, actorPos1[2], t, dur1)
    worldPoint(0.08'f32, 0.96'f32, az + 0.10'f32)

  let eye2: PointTrack = func(t: Tick): Point[World] =
    let off = vm.cameraVibration(t)
    # Low, wide, nearly frontal full-body view: lateral recovery reads across the screen.
    worldPoint(-0.64'f32 + off[0], 0.50'f32 + off[1], 1.78'f32 + off[2])
  let tgt2: PointTrack = func(t: Tick): Point[World] =
    worldPoint(-0.04'f32, 0.91'f32, -0.30'f32)

  let eye3: PointTrack = func(t: Tick): Point[World] =
    let tl = Tick(max(0'i64, int64(t) - int64(tCut2)))
    let s3 = float32(int64(tl)) / 48000.0'f32
    let uPush = smoothstep(0.65'f32, 1.55'f32, s3)
    let az = smoothPelvisZ(tk3, actorPos3[2], tl, dur3)
    let off = vm.cameraVibration(t)
    worldPoint((-0.58'f32 + 0.06'f32 * uPush) + off[0],
               (1.12'f32 + 0.10'f32 * uPush) + off[1],
               az + (1.98'f32 - 0.42'f32 * uPush) + off[2])
  let tgt3: PointTrack = func(t: Tick): Point[World] =
    let tl = Tick(max(0'i64, int64(t) - int64(tCut2)))
    let s3 = float32(int64(tl)) / 48000.0'f32
    let uPush = smoothstep(0.65'f32, 1.55'f32, s3)
    let az = smoothPelvisZ(tk3, actorPos3[2], tl, dur3)
    # Centered comfortably so head, BOTH shoulders, right arm, and closed fist on Pole #2 all breathe cleanly!
    worldPoint(-0.02'f32 + 0.06'f32 * uPush,
               1.00'f32 + 0.18'f32 * uPush,
               az + 0.14'f32 + 0.06'f32 * uPush)

  discard sc.stage.addShot("s1_refusal_lunge", secToTick(0.0'f32),     eye1, tgt1, mm = 30.0'f32, stop = 3.5'f32, gateMm = 36.0'f32)
  discard sc.stage.addShot("s2_lateral_whip",  secToTick(shot1EndSec), eye2, tgt2, mm = 25.0'f32, stop = 4.0'f32, gateMm = 36.0'f32)
  discard sc.stage.addShot("s3_pole2_grab",    secToTick(shot2EndSec), eye3, tgt3, mm = 31.0'f32, stop = 3.5'f32, gateMm = 36.0'f32)

  proc runCheck() =
    let ok1 = int64(tk1.lastBalanceTick) >= int64(dur1) and tk1.balanceAt(dur1).phase != lost
    let ok2 = int64(tk2.lastBalanceTick) >= int64(dur2) and tk2.balanceAt(dur2).phase != lost
    let ok3 = int64(tk3.lastBalanceTick) >= int64(dur3) and tk3.balanceAt(dur3).phase != lost
    let clr1 = wt1.human.checkCylinderClearance(actorPos1, actorYaw, pole1WorldX, pole1WorldZ)
    let clr3 = wt3.human.checkCylinderClearance(actorPos3, actorYaw, pole2WorldX, pole2WorldZ)
    let hs1 = wt1.human.sampleHuman(secToTick(0.70'f32))
    let w1 = vec3(actorPos1[0] + hs1.joints[JointId.wristL][0], hs1.joints[JointId.wristL][1], actorPos1[2] + hs1.joints[JointId.wristL][2])
    let d1p = hypot(w1[0] - pole1WorldX, w1[2] - pole1WorldZ)
    let hs3 = wt3.human.sampleHuman(secToTick(1.40'f32))
    let w3L = vec3(actorPos3[0] + hs3.joints[JointId.wristL][0], hs3.joints[JointId.wristL][1], actorPos3[2] + hs3.joints[JointId.wristL][2])
    let w3R = vec3(actorPos3[0] + hs3.joints[JointId.wristR][0], hs3.joints[JointId.wristR][1], actorPos3[2] + hs3.joints[JointId.wristR][2])
    let d3L = hypot(w3L[0] - pole2WorldX, w3L[2] - pole2WorldZ)
    let d3R = hypot(w3R[0] - pole2WorldX, w3R[2] - pole2WorldZ)
    echo "=== PASS 7 POLISH CUT CHECK ==="
    echo fmt"Takes survived: T1={ok1} ({tk1.extractFootContacts().len} steps), T2={ok2} ({tk2.extractFootContacts().len} steps), T3={ok3} ({tk3.extractFootContacts().len} steps)"
    echo fmt"Pole #1 ({pole1WorldX:.2f},{pole1WorldZ:.2f}): minBody={clr1.minBodyDistM:.3f}m | hover @ 0.70s wrist=({w1[0]:.3f},{w1[2]:.3f}) dist={d1p:.3f}m (gap={d1p-0.015'f32:.3f}m)"
    echo fmt"Pole #2 ({pole2WorldX:.2f},{pole2WorldZ:.2f}): minBody={clr3.minBodyDistM:.3f}m | grabL @ 6.65s wrist=({w3L[0]:.3f},{w3L[2]:.3f}) dist={d3L:.3f}m | grabR wrist=({w3R[0]:.3f},{w3R[2]:.3f}) dist={d3R:.3f}m"
    doAssert ok1 and ok2 and ok3, "A solver take lost balance!"
    doAssert clr1.minBodyDistM >= 0.24'f32, fmt"Shot 1 body too close to Pole #1: {clr1.minBodyDistM:.3f}m"
    doAssert clr3.minBodyDistM >= 0.24'f32, fmt"Shot 3 body too close to Pole #2: {clr3.minBodyDistM:.3f}m"
    echo "ALL PASS 7 CHECKS PASSED!"

  proc writeCues(path: string) =
    var jContacts = newJArray()
    for (tk, offSec, limitSec) in [(tk1, 0.0'f32, shot1EndSec), (tk2, shot1EndSec, shot2EndSec - shot1EndSec), (tk3, shot2EndSec, sceneDurationSec - shot2EndSec)]:
      for c in tk.extractFootContacts():
        let ls = float32(int64(c.tick)) / 48000.0'f32
        if ls <= limitSec:
          jContacts.add(%*{"tSec": offSec + ls, "foot": c.foot, "impact": c.impactSpeed})
    var jPulses = newJArray()
    for p in vm.pulses:
      jPulses.add(%*{"startSec": float32(int64(p.startTick))/48000.0'f32, "stopSec": float32(int64(p.stopTick))/48000.0'f32,
                     "ax": p.accel[0], "az": p.accel[2]})
    var jCurve = newJArray()
    for step in 0..int(sceneDurationSec * 20.0'f32):
      let s = float32(step) * 0.05'f32
      let tk = secToTick(s)
      let tr = vm.carTravelAt(tk)
      let ac = vm.carAccelAt(tk)
      jCurve.add(%*{"tSec": s, "speedMps": tr.speedMps, "distM": tr.distM,
                    "ax": ac[0], "az": ac[2], "canSpeed": 0.0})
    let doc = %*{
      "durationSec": sceneDurationSec, "fps": sceneFps, "grabSec": grabAudioSec,
      "doorOpenStartSec": 99.0, "doorOpenEndSec": 100.0,
      "footContacts": jContacts, "canBounces": newJArray(), "pulses": jPulses, "curve20Hz": jCurve
    }
    createDir(parentDir(path))
    writeFile(path, doc.pretty())
    echo fmt"Wrote {path}: {jContacts.len} total foot contacts, {vm.pulses.len} sharp jolts"

  var mode = "check"
  var outDir = "build/no_hands/p6_scout"
  var width = 288
  var height = 360
  var samples = 2
  var workers = 4
  var firstF = 0
  var pastF = totalFrames
  var frameList: seq[int] = @[16, 48, 104, 180, 214, 248]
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
      inc i; frameList = @[]
      for tok in paramStr(i).split(','): frameList.add(parseInt(tok.strip()))
    inc i

  if mode == "check":
    runCheck(); return
  if mode == "cues":
    runCheck(); writeCues(outDir); return

  runCheck()
  createDir(outDir)
  when defined(animWithGl):
    if mode == "stills":
      for f in frameList:
        let subDir = outDir / ("f_" & $f)
        createDir(subDir)
        let n = sc.renderGpuMovie(subDir, f, f + 1,
                                  width = width, height = height,
                                  samples = samples, workers = workers)
        echo "Rendered still frame ", f, " (", n, ")"
    elif mode == "movie":
      let n = sc.renderGpuMovie(outDir, firstF, pastF,
                                width = width, height = height,
                                samples = samples, workers = workers)
      echo "Rendered movie frames ", firstF, "..<", pastF, " (", n, ")"

buildNoHands()
