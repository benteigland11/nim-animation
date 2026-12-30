## Wave C2 World Physics Cohesion Verification (`tests/sculpt/world_physics_cohesion.nim`).
## Verifies:
## 1. Unified `AirflowField` (`rotorDownwash`, `shockwavePulse`, `ambientWind`, `jetBlast`, `vehicleWake`, `toWindFn`, `toDynamicsWind`)
## 2. Continuous airflow-advected floor-bouncing `sparkStream` in `sculpt/sparks`
## 3. Piece-generic 6-DOF `genericRattle` + `sampleRattle` in `sculpt/jank` (WITHOUT importing `brawl`!)
## 4. Full 3D `simulateLooseBounce3D` + `lowestRotatedY` on a -9.81 m/s^2 elevator drop + hard catch (`minY >= -0.0005 m`)
## 5. Zero-clip `projectOutsideBar` + crew gesture presets (`openSignalHand`, `shieldHand`, `thumbsUpHand`) in `sculpt/handrig`
## 6. Promoted `batchSet`, `setAirflow`, `addSparkBurst`, `addSparkStream`, and `sparkOverlay` in `sculpt/compose`
import std/[math, strutils]
import sculpt/[compose, jank, vehicle_frame, handrig, dynamics]

proc testAirflowField() =
  # 1a. Rotor downwash: strong downward column under hub, transitioning to radial outward outwash near floorY
  let hub = vec3(0'f32, 4.5'f32, 0'f32)
  let R = 4.0'f32
  var field = newAirflowField([
    rotorDownwash(hub, radiusM = R, thrustMps = 20.0'f32, floorY = 0.0'f32, swirl = 0.35'f32)
  ])
  let underHub = field.sampleAirflow(vec3(0.0'f32, 2.2'f32, 0.0'f32), 1.0'f32)
  doAssert underHub[1] < -10.0'f32, "Expected strong downward slipstream under hub, got " & $underHub

  let outPosX = field.sampleAirflow(vec3(R * 1.15'f32, 0.35'f32, 0.0'f32), 1.0'f32)
  let outNegX = field.sampleAirflow(vec3(-R * 1.15'f32, 0.35'f32, 0.0'f32), 1.0'f32)
  let outPosZ = field.sampleAirflow(vec3(0.0'f32, 0.35'f32, R * 1.15'f32), 1.0'f32)
  doAssert outPosX[0] > 4.0'f32 and abs(outPosX[0]) > abs(outPosX[1]),
    "Expected radial +X outwash near floorY, got " & $outPosX
  doAssert outNegX[0] < -4.0'f32, "Expected radial -X outwash near floorY, got " & $outNegX
  doAssert outPosZ[2] > 4.0'f32, "Expected radial +Z outwash near floorY, got " & $outPosZ
  doAssert abs(outPosX[2]) > 0.5'f32, "Expected non-zero tangential swirl in rotor outwash, got " & $outPosX

  # 1b. Shockwave pulse: zero before tStart, expands cleanly across probe point, decays after passing
  let shock = newAirflowField([
    shockwavePulse(vec3(0'f32, 1.0'f32, 0'f32), tStart = 1.0'f32, speedMps = 20.0'f32,
                   peakMps = 30.0'f32, thicknessM = 2.0'f32)
  ])
  let probe = vec3(10.0'f32, 1.0'f32, 0.0'f32) # dist = 10 m -> front arrives at t = 1.50 s
  let vBefore = shock.sampleAirflow(probe, 0.90'f32)
  let vEarly  = shock.sampleAirflow(probe, 1.10'f32) # rFront = 2 m (far behind)
  let vPeak   = shock.sampleAirflow(probe, 1.50'f32) # rFront = 10 m (exact peak!)
  let vAfter  = shock.sampleAirflow(probe, 2.20'f32) # rFront = 24 m (passed)
  doAssert length(vBefore) == 0.0'f32, "Shockwave must be zero before tStart"
  doAssert vPeak[0] > 10.0'f32, "Shockwave must peak strongly radially outward at front arrival, got " & $vPeak
  doAssert length(vEarly) < length(vPeak) * 0.1'f32, "Shockwave must be tiny before front arrives"
  doAssert length(vAfter) < length(vPeak) * 0.1'f32, "Shockwave must decay after front passes"

  # 1c. Ambient wind, jet blast, vehicle wake, and toWindFn / toDynamicsWind adapters
  field.add ambientWind(vec3(2.5'f32, 0.0'f32, -1.0'f32), gustAmp = 1.2'f32, gustHz = 0.5'f32)
  field.add jetBlast(vec3(0'f32, 2.0'f32, -4.0'f32), vec3(0'f32, 0'f32, 1'f32),
                     exitMps = 35.0'f32, coneDeg = 22.0'f32, rangeM = 12.0'f32)
  field.add vehicleWake(vec3(0'f32, 1.0'f32, 6.0'f32), vec3(0'f32, 0'f32, 15.0'f32),
                        radiusM = 2.0'f32, strength = 0.6'f32)

  let windFn = field.toWindFn()
  let dynFn: WindFn = field.toDynamicsWind()
  for k in 0 .. 10:
    let p = vec3(float32(k - 5) * 1.3'f32, 0.2'f32 + float32(k) * 0.4'f32, float32(k - 3) * 0.9'f32)
    let t = float32(k) * 0.35'f32
    let w1 = windFn(p, t)
    let w2 = field.sampleAirflow(p, t)
    let w3 = dynFn(localPoint(p[0], p[1], p[2]), Tick(int64(round(t * 48000.0'f32)))).rawVec3
    doAssert isFinite(w1) and length(w1 - w2) < 1e-5'f32
    doAssert isFinite(w3) and length(w3 - w2) < 0.05'f32
  echo "PASS airflow: underHub.y=", underHub[1], " outwash.x=", outPosX[0], " shockPeak.x=", vPeak[0]

proc testSparkStream() =
  let scraper = proc(t: float32): tuple[pos, vel: Vec3] =
    (vec3(0.0'f32, 0.35'f32, t * 2.5'f32), vec3(0.0'f32, 0.8'f32, -4.0'f32))
  let calm = sparkStream(scraper, 0.0'f32, 0.8'f32, ratePerSec = 150.0'f32,
                         floorY = 0.0'f32, seed = 42'u32, airflow = newAirflowField())
  let crosswind = newAirflowField([ambientWind(vec3(14.0'f32, 0.0'f32, 0.0'f32))])
  let blown = sparkStream(scraper, 0.0'f32, 0.8'f32, ratePerSec = 150.0'f32,
                          floorY = 0.0'f32, seed = 42'u32, airflow = crosswind)
  doAssert calm.len >= 100 and blown.len >= 100, "sparkStream must generate continuous sparks"

  var calmBounces = 0
  var calmSumX = 0.0'f32
  var calmAlive = 0
  for f in calm:
    if f.turns.len >= 1: inc calmBounces
    if f.alive(f.born + 0.25'f32):
      calmSumX += f.position(f.born + 0.25'f32)[0]
      inc calmAlive
  var blownSumX = 0.0'f32
  var blownAlive = 0
  for f in blown:
    if f.alive(f.born + 0.25'f32):
      blownSumX += f.position(f.born + 0.25'f32)[0]
      inc blownAlive
  doAssert calmBounces >= 10, "sparkStream grains must physically bounce off floorY, got " & $calmBounces
  doAssert calmAlive > 20 and blownAlive > 20
  let meanCalmX = calmSumX / float32(calmAlive)
  let meanBlownX = blownSumX / float32(blownAlive)
  doAssert meanBlownX > meanCalmX + 0.5'f32,
    "AirflowField crosswind must advect sparkStream downwind: calm=" & $meanCalmX & " blown=" & $meanBlownX
  echo "PASS sparkStream: count=", calm.len, " bounces=", calmBounces,
       " meanCalmX=", meanCalmX, " meanBlownX=", meanBlownX

proc testGenericRattle() =
  # Moving steadily at +3.0 m/s until t = 0.50 s, then hard stop at x = 1.50 m (no brawl imported!)
  let stopPoseAt = proc(tSec: float32): Pose =
    let x = 3.0'f32 * min(tSec, 0.50'f32)
    let yawRad = 0.6'f32 * min(tSec, 0.50'f32)
    moveBy(x, 0.5'f32, 0.0'f32) * yaw(radians(yawRad))

  let track = genericRattle(stopPoseAt, 0.0'f32, 2.5'f32, freqHz = 9.0'f32,
                            damping = 0.24'f32, maxOffsetM = 0.030'f32, maxTiltRad = 0.14'f32, hz = 120)

  # Steady motion before stop: tiny/zero lag
  let pre = track.sampleRattle(0.20'f32)
  doAssert abs(pre.translationPart[0] - 0.60'f32) < 0.004'f32,
    "Expected minimal rattle during steady cruise, got " & $pre.translationPart[0]

  # Right after hard stop at t = 0.50 s: physical forward overshoot > 1.50 m and rebound < 1.50 m!
  var maxOver = -1e9'f32
  var minUnder = 1e9'f32
  for i in 0 .. 80:
    let t = 0.50'f32 + float32(i) * 0.005'f32
    let p = track.sampleRattle(t).translationPart[0] - 1.50'f32
    maxOver = max(maxOver, p)
    minUnder = min(minUnder, p)
  doAssert maxOver > 0.008'f32 and maxOver <= 0.0305'f32,
    "Expected bounded forward overshoot on sudden stop, got " & $maxOver
  doAssert minUnder < -0.002'f32,
    "Expected physical spring-back undershoot on damped rattle, got " & $minUnder

  # Late settled state: decayed back to rest
  let settled = track.sampleRattle(2.40'f32)
  doAssert abs(settled.translationPart[0] - 1.50'f32) < 0.002'f32,
    "Expected rattle to damp out by t = 2.4 s, got " & $settled.translationPart[0]
  echo "PASS genericRattle: maxOvershootM=", maxOver, " minUndershootM=", minUnder

proc testLooseBounce3D() =
  # 4a. Verify lowestRotatedY against brute-force 8-corner yaw * pitch * roll transform
  let box = LocalBox3D(minPt: vec3(-0.22'f32, 0.0'f32, -0.14'f32),
                       maxPt: vec3( 0.22'f32, 0.18'f32,  0.14'f32))
  for rot in [vec3(15'f32, 30'f32, -22'f32), vec3(-38'f32, 115'f32, 41'f32), vec3(0'f32, 45'f32, 25'f32)]:
    let m = yawDeg(rot[1]) * pitchDeg(rot[0]) * rollDeg(rot[2])
    var bruteMinY = 1e9'f32
    for ix in 0..1:
      for iy in 0..1:
        for iz in 0..1:
          let cx = if ix == 0: box.minPt[0] else: box.maxPt[0]
          let cy = if iy == 0: box.minPt[1] else: box.maxPt[1]
          let cz = if iz == 0: box.minPt[2] else: box.maxPt[2]
          let py = apply(m, localPoint(cx, cy, cz)).rawVec3[1]
          bruteMinY = min(bruteMinY, py)
    let analytic = lowestRotatedY(box, rot)
    doAssert abs(analytic - bruteMinY) < 1e-5'f32,
      "lowestRotatedY mismatch: analytic=" & $analytic & " brute=" & $bruteMinY

  # 4b. Vertical elevator drop (-9.81 m/s^2) + hard arrest catch (+42 m/s^2)
  let elevAccel: FrameAccel3D = proc(tSec: float32): Vec3 =
    if tSec < 0.35'f32:
      vec3(0'f32, 0'f32, 0'f32)
    elif tSec < 0.80'f32:
      vec3(0.15'f32, -9.81'f32, -0.10'f32) # Freefall drop!
    elif tSec < 0.94'f32:
      vec3(0'f32, 42.0'f32, 0'f32) # Hard emergency brake catch!
    else:
      vec3(0'f32, 0'f32, 0'f32)

  let trackA = simulateLooseBounce3D(vec3(0'f32, 0'f32, 0'f32), box, 0.0'f32, elevAccel,
                                     0.0'f32, 2.5'f32, restitution = 0.48'f32, friction = 0.55'f32, hz = 240)
  let boxB = LocalBox3D(minPt: vec3(-0.14'f32, 0.0'f32, -0.04'f32),
                        maxPt: vec3( 0.14'f32, 0.04'f32,  0.04'f32))
  let trackB = simulateLooseBounce3D(vec3(0.3'f32, 0'f32, 0'f32), boxB, 0.0'f32, elevAccel,
                                     0.0'f32, 2.5'f32, restitution = 0.30'f32, friction = 0.55'f32, hz = 240)

  var maxAirY = 0.0'f32
  var minObservedY = 1e9'f32
  var airborneDuringDrop = false
  for s in trackA:
    minObservedY = min(minObservedY, s.minY)
    if s.tSec >= 0.38'f32 and s.tSec <= 0.82'f32 and s.airborne:
      airborneDuringDrop = true
      maxAirY = max(maxAirY, s.minY)
  for s in trackB:
    minObservedY = min(minObservedY, s.minY)

  doAssert airborneDuringDrop and maxAirY > 0.05'f32,
    "Prop must lift airborne during -9.81 m/s^2 elevator drop, maxAirY=" & $maxAirY
  doAssert trackA[^1].bounces >= 2,
    "Hard catch must produce multiple staggered bounces, got " & $trackA[^1].bounces
  doAssert minObservedY >= -0.0005'f32,
    "Zero floor penetration violated! minY=" & $minObservedY

  # Verify staggered bounce heights between higher-restitution A (0.48) and lower-restitution B (0.22)
  let trackB2 = simulateLooseBounce3D(vec3(0.3'f32, 0'f32, 0'f32), boxB, 0.0'f32, elevAccel,
                                      0.0'f32, 2.5'f32, restitution = 0.22'f32, friction = 0.55'f32, hz = 240)
  var maxPostA = 0.0'f32
  var maxPostB = 0.0'f32
  for s in trackA:
    if s.tSec >= 0.94'f32 and s.tSec <= 2.0'f32:
      maxPostA = max(maxPostA, s.minY)
  for s in trackB2:
    minObservedY = min(minObservedY, s.minY)
    if s.tSec >= 0.94'f32 and s.tSec <= 2.0'f32:
      maxPostB = max(maxPostB, s.minY)
  doAssert minObservedY >= -0.0005'f32, "Zero floor penetration violated! minY=" & $minObservedY
  doAssert maxPostA > maxPostB + 0.01'f32,
    "Higher restitution prop must rebound higher after catch: postA=" & $maxPostA & " postB=" & $maxPostB
  echo "PASS simulateLooseBounce3D: maxAirY=", maxAirY, " bouncesA=", trackA[^1].bounces,
       " bouncesB=", trackB2[^1].bounces, " postA=", maxPostA, " postB=", maxPostB, " minY=", minObservedY

proc testHandRigBarAndGestures() =
  # 5a. projectOutsideBar guarantees every vertex lies at radial dist >= barRadiusM + 2.5 mm
  var grip = powerGrip(radius = 0.018'f32, cells = 64, squeeze = 0.5'f32, closure = 1.0'f32)
  let barCenter = vec3(0.0'f32, 0.060'f32, 0.027'f32)
  let barAxis = vec3(1.0'f32, 0.0'f32, 0.0'f32)
  let barR = 0.022'f32
  let clearMm = 2.5'f32
  projectOutsideBar(grip.flesh, barCenter, barAxis, barR, clearanceMm = clearMm)
  let axis = unit(barAxis)
  var minRadial = 1e9'f32
  for v in grip.flesh.vertices:
    let rel = v.rawVec3 - barCenter
    let radial = rel - axis * dot(rel, axis)
    minRadial = min(minRadial, length(radial))
  doAssert minRadial >= barR + 0.0025'f32,
    "projectOutsideBar failed clearance invariant: minRadial=" & $minRadial & " expected>=" & $(barR + 0.0025'f32)

  # Also test diagonal axis + vertex right on cylinder axis!
  var blob = ball(0.05'f32, 16, 12)
  blob.vertices[0] = localPoint(0.0'f32, 0.0'f32, 0.0'f32)
  let diagAxis = vec3(1.0'f32, 1.0'f32, 0.5'f32)
  projectOutsideBar(blob, vec3(0'f32, 0'f32, 0'f32), diagAxis, 0.030'f32, clearanceMm = 2.5'f32)
  let dUnit = unit(diagAxis)
  var minDiag = 1e9'f32
  for v in blob.vertices:
    let rel = v.rawVec3
    let radial = rel - dUnit * dot(rel, dUnit)
    minDiag = min(minDiag, length(radial))
  doAssert minDiag >= 0.0325'f32, "Diagonal projectOutsideBar failed: " & $minDiag

  # 5b. Crew gesture presets
  let hOpen = openSignalHand(levels = 1)
  let hShield = shieldHand(levels = 1)
  let hThumb = thumbsUpHand(levels = 1)
  doAssert hOpen.flesh.vertices.len > 100 and hShield.flesh.vertices.len > 100 and hThumb.flesh.vertices.len > 100
  doAssert hOpen.integratedNails and hShield.integratedNails and hThumb.integratedNails
  echo "PASS handrig: minRadial=", minRadial, " minDiag=", minDiag,
       " gestureVerts=(", hOpen.flesh.vertices.len, ",", hShield.flesh.vertices.len, ",", hThumb.flesh.vertices.len, ")"

proc testComposePromotions() =
  # 6a. batchSet directly available from `import sculpt/compose`
  type SetMat = enum smSteel, smBrass
  let pal: array[SetMat, Finish] = [
    smSteel: enamel(vec3(0.4, 0.42, 0.45), metal = 0.85, roughness = 0.28),
    smBrass: enamel(vec3(0.75, 0.58, 0.22), metal = 0.92, roughness = 0.22),
  ]
  let baked = batchSet(pal, "rig_", box, stamp):
    box(smSteel, 0'f32, 0.5'f32, 0'f32, 2.0'f32, 1.0'f32, 0.2'f32)
    box(smBrass, 0'f32, 1.1'f32, 0'f32, 0.4'f32, 0.2'f32, 0.2'f32)
  doAssert baked.pieces.len == 2

  # 6b. composeScene with airflow + sparkBurst + sparkStream + automatic sparkLight & sparkOverlay
  let windBus = newAirflowField([ambientWind(vec3(4.0'f32, 0'f32, 0'f32))])
  let railPath = proc(t: float32): tuple[pos, vel: Vec3] =
    (vec3(-0.6'f32 + t * 1.2'f32, 0.4'f32, 0.0'f32), vec3(1.2'f32, 0.6'f32, 0.0'f32))
  let sc = composeScene("c2_cohesion_smoke"):
    look lookOvercastStudio()
    set:
      yard size = 10.0, surroundings = false
    fx:
      airflow windBus
      sparkBurst (0.0, 0.5, 0.0), slip = (5.0, 0.0, 0.0), tSec = 0.0, energy = 80000.0, speed = 8.0, floorY = 0.0
      sparkStream railPath, 0.0, 0.5, ratePerSec = 80.0, floorY = 0.0
    cameras:
      cut "main", at = secs(0.0), eye = (0.0, 1.4, 4.0), aim = (0.0, 0.5, 0.0), mm = 35, fstop = 4.0

  doAssert sc.sparkFlights.len > 60, "ComposedScene must hold burst + stream spark flights"
  doAssert abs(sc.sampleAirflow(vec3(0, 1, 0), 0.1'f32)[0] - 4.0'f32) < 1e-4'f32
  let ed = sc.compileEdit()
  let ex = ed.compositionAt(secs(0.1))(secs(0.1))
  var hasSparkLamp = false
  for p in ex.art.pieces:
    if "sparkLight" in string(p.id):
      hasSparkLamp = true
      break
  doAssert hasSparkLamp, "ComposedScene must automatically emit sparkLight in Exposure"
  # Render a tiny fast frame to exercise the full sparkOverlay + streaks pipeline end-to-end!
  let rf = sc.renderFrame(2, take(width = 64, samples = 1, workers = 2, height = 36))
  doAssert rf.image.width == 64 and rf.image.height == 36
  echo "PASS compose promotions: batchPieces=", baked.pieces.len,
       " sparkFlights=", sc.sparkFlights.len, " hasSparkLamp=", hasSparkLamp

when isMainModule:
  testAirflowField()
  testSparkStream()
  testGenericRattle()
  testLooseBounce3D()
  testHandRigBarAndGestures()
  testComposePromotions()
  echo "ALL WAVE C2 WORLD PHYSICS COHESION TESTS PASSED"
