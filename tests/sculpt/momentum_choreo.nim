## Comprehensive quantitative tests for `sculpt/momentum_choreo` and `preflight.auditMotionPhysics`.
## Verifies:
## 1. `ballisticFlight`: exact parabola, optional thruster curve, tuck speedup
##    (`omega_tuck > 2.0 * omega_extend`), angular momentum conservation, and 0 violations.
## 2. `skidArrest`: exact Coulomb stopping distance `v^2 / (2 * mu * g)` (< 1% error),
##    gravito-inertial lean into braking vector, spring-damper compression, `slipPower` peak
##    at impact decaying smoothly to 0 at stop, and 0 violations.
## 3. `palmCatch`: reach-ahead contact point arrests forward tumble pitch rate, transitions
##    cleanly through `footPlantPhase` (`0..1`) to upright recovery, and 0 violations.
## 4. `grabPivot`: perpendicular linear->tangential conversion, exact circular radius,
##    radial tension `m * v_t^2 / R`, centripetal lean, tangent release velocity, and 0 violations.
## 5. Sculpt bridge ergonomics: `leanPoseFromUp`, `sampleAt`, `poseAt`, and zero `Vec3f`
##    collision when importing `sculpt/[compose, momentum_choreo, preflight]`.
## 6. Negative preflight tests: `auditMotionPhysics` catches all 4 violations:
##    `PHANTOM_AIR_FORCE`, `INSTANT_STOP_VIOLATION`, `WRONG_LEAN_DIRECTION`, `UNEARNED_AIR_SPIN`.

import std/[math, strutils, unittest]
import sculpt/[compose, momentum_choreo, preflight]

proc hasCode(issues: seq[PreflightIssue], code: string): bool =
  for iss in issues:
    if iss.code == code:
      return true
  false

proc findCode(issues: seq[PreflightIssue], code: string): PreflightIssue =
  for iss in issues:
    if iss.code == code:
      return iss
  raise newException(KeyError, "PreflightIssue code not found: " & code)

func poseDet3x3(p: Pose): float32 =
  let
    a = p.cols[0][0]
    b = p.cols[1][0]
    c = p.cols[2][0]
    d = p.cols[0][1]
    e = p.cols[1][1]
    f = p.cols[2][1]
    g = p.cols[0][2]
    h = p.cols[1][2]
    i = p.cols[2][2]
  a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g)

suite "Momentum & Catch Choreography + Preflight Physics Auditor":
  test "1. ballisticFlight: exact parabola, tuck speedup (>2x), thruster support, 0 violations":
    let dur = 1.6'f32
    let startPos = vec(0.0'f32, 2.2'f32, 0.0'f32)
    let startVel = vec(1.5'f32, 8.2'f32, 11.0'f32)
    let initOmega = vec(3.2'f32, 0.0'f32, 0.0'f32)
    let g = 9.81'f32

    let flight = ballisticFlight(
      startPos = startPos,
      startVel = startVel,
      durationSec = dur,
      initialAngVel = initOmega,
      inertiaFn = proc(t: float32): float32 =
        tuckExtendCurve(t, dur, tuckScale = 0.38'f32, extendScale = 1.28'f32),
      sampleHz = 60.0'f32,
      gravity = g,
    )

    check flight.samples.len >= 96
    # Verify exact parabolic CoM trajectory at every sample
    for s in flight.samples:
      let t = s.tSec
      let expX = startPos[0] + startVel[0] * t
      let expY = startPos[1] + startVel[1] * t - 0.5'f32 * g * t * t
      let expZ = startPos[2] + startVel[2] * t
      check abs(s.pos[0] - expX) < 1e-4'f32
      check abs(s.pos[1] - expY) < 1e-4'f32
      check abs(s.pos[2] - expZ) < 1e-4'f32
      # Exact angular momentum conservation L = I(t) * omega(t)
      let lx = s.inertiaScale * s.angVel[0]
      check abs(lx - flight.conservedAngMomentum[0]) < 1e-4'f32

    # Tuck speedup: omega_tuck > 2.0 * omega_extend (1.28 / 0.38 = 3.37x)
    check flight.peakAngSpeedRad > 2.0'f32 * flight.minAngSpeedRad
    check flight.totalRotationRad > 3.0'f32

    # Zero violations in both raw auditor and preflight bridge
    check auditTrajectoryPhysics(flight.samples).len == 0
    check auditMotionPhysics(flight.samples, fps = 24, maxGs = 6.0'f32).len == 0

    # Explicit vectored thruster burn also passes with 0 violations
    let thrustFlight = ballisticFlight(
      startPos = vec(0.0'f32, 3.0'f32, 0.0'f32),
      startVel = vec(0.0'f32, 2.0'f32, 10.0'f32),
      durationSec = 1.0'f32,
      thrustFn = proc(t: float32): Vec3 =
        vec(0.0'f32, 4.5'f32, -3.0'f32),
      sampleHz = 60.0'f32,
    )
    check auditMotionPhysics(thrustFlight.samples, fps = 24, maxGs = 6.0'f32).len == 0

  test "2. skidArrest: exact v^2/(2*mu*g) stop distance (<1%), braking lean, slipPower decay, 0 violations":
    let vH = 14.5'f32
    let mu = 0.65'f32
    let g = 9.81'f32
    let expectedStopDist = (vH * vH) / (2.0'f32 * mu * g)
    let expectedStopDur = vH / (mu * g)

    let skid = skidArrest(
      entryPos = vec(0.0'f32, 1.45'f32, 0.0'f32),
      entryVel = vec(0.0'f32, -4.0'f32, vH),
      mu = mu,
      massKg = 10000.0'f32,
      strokeM = 0.55'f32,
      naturalFreqHz = 1.8'f32,
      dampingRatio = 0.72'f32,
      gravity = g,
    )

    let actualDist = skid.samples[^1].pos[2] - skid.samples[0].pos[2]
    check abs(skid.stopDistanceM - expectedStopDist) / expectedStopDist < 0.001'f32
    check abs(actualDist - expectedStopDist) / expectedStopDist < 0.01'f32
    check abs(skid.stopDurationSec - expectedStopDur) / expectedStopDur < 0.001'f32

    # Spring-damper compression absorbs vertical impact within physical strokeM
    check skid.peakCompressionM > 0.05'f32
    check skid.peakCompressionM <= 0.551'f32

    # Gravito-inertial lean vector tilts into the braking direction (-Z) by atan(a_h / g)
    let mid = skid.samples[skid.samples.len div 2]
    let expectedLeanAngle = arctan(mu)
    let measuredLeanAngle = arccos(clamp(mid.upAxis[1], -1.0'f32, 1.0'f32))
    check mid.upAxis[2] < -0.35'f32
    check abs(measuredLeanAngle - expectedLeanAngle) < 0.12'f32

    # slipPower peaks near initial impact and decays smoothly to 0 at stop
    var peakIdx = 0
    for i, s in skid.samples:
      if s.slipPower > skid.samples[peakIdx].slipPower:
        peakIdx = i
    check peakIdx <= 3
    check skid.peakSlipPowerW > 500000.0'f32
    check skid.samples[^1].slipPower <= 1e-3'f32
    # Verify monotonic decay across the second half of the skid
    let halfIdx = skid.samples.len div 2
    for i in (halfIdx + 1) ..< skid.samples.len:
      check skid.samples[i].slipPower <= skid.samples[i - 1].slipPower + 1e-2'f32

    check auditTrajectoryPhysics(skid.samples).len == 0
    check auditMotionPhysics(skid.samples, fps = 24, maxGs = 6.0'f32).len == 0

  test "3. palmCatch: reach-ahead contact arrests forward tumble pitch and recovers upright with 0 violations":
    let entryPos = vec(0.0'f32, 1.40'f32, 0.0'f32)
    let entryVel = vec(0.0'f32, -3.2'f32, 12.5'f32)
    let reachAhead = 1.4'f32
    let catchRes = palmCatch(
      entryPos = entryPos,
      entryVel = entryVel,
      entryPitchRad = 0.62'f32,
      entryPitchRateRad = 2.6'f32,
      massKg = 10000.0'f32,
      reachAheadM = reachAhead,
      mu = 0.72'f32,
      strokeM = 0.60'f32,
      gravity = 9.81'f32,
    )

    # Exact reach-ahead palm contact ahead of CoM along horizontal velocity (+Z)
    check abs((catchRes.initialContactPos[2] - entryPos[2]) - reachAhead) < 1e-4'f32
    check catchRes.initialContactPos[1] == 0.0'f32

    # Forward pitch rate starts positive, crosses zero (arrested), reverses negative, then settles upright
    check catchRes.pitchRateRad[0] > 2.0'f32
    check catchRes.arrestTimeSec > 0.02'f32 and catchRes.arrestTimeSec < catchRes.totalDurationSec * 0.6'f32
    var sawNegativePitchRate = false
    for r in catchRes.pitchRateRad:
      if r < -0.25'f32:
        sawNegativePitchRate = true
        break
    check sawNegativePitchRate
    check abs(catchRes.finalPitchRad) < 0.12'f32
    check abs(catchRes.pitchRateRad[^1]) < 0.35'f32

    # Follow-through foot-plant phase progresses cleanly 0 -> 1 and energy impulse is substantial
    check catchRes.footPlantPhase[0] <= 0.05'f32
    check catchRes.footPlantPhase[^1] >= 0.95'f32
    check catchRes.peakCompressionM > 0.05'f32 and catchRes.peakCompressionM <= 0.601'f32
    check catchRes.sparkDustImpulseJ > 500000.0'f32

    check auditTrajectoryPhysics(catchRes.samples).len == 0
    check auditMotionPhysics(catchRes.samples, fps = 24, maxGs = 6.0'f32).len == 0

  test "4. grabPivot: exact circular swing, centripetal lean, radial tension, tangent release, 0 violations":
    let anchor = vec(0.0'f32, 2.2'f32, 0.0'f32)
    let armLen = 3.2'f32
    let massKg = 10000.0'f32
    let entryPos = vec(armLen, 2.2'f32, 0.0'f32)
    # Include a non-zero radial velocity component (+3.5 m/s along +X) to verify exact perpendicular projection
    let entryVel = vec(3.5'f32, 0.0'f32, 11.0'f32)
    let targetRelease = float32(PI * 0.5)

    let swing = grabPivot(
      entryPos = entryPos,
      entryVel = entryVel,
      anchorPos = anchor,
      armLen = armLen,
      dragCoeff = 0.15'f32,
      releaseAngleRad = targetRelease,
      gravity = 9.81'f32,
      massKg = massKg,
    )

    # Exact perpendicular projection strips radial component (+3.5), keeping exact tangential 11.0 m/s
    check abs(swing.initialTangentialSpeed - 11.0'f32) < 1e-4'f32
    let expectedInitTension = massKg * (11.0'f32 * 11.0'f32) / armLen
    check abs(swing.centripetalTensionN[0] - expectedInitTension) / expectedInitTension < 0.002'f32
    check abs(swing.releaseAngleRad - targetRelease) < 0.03'f32

    # Every sample lies on exact circle of radius armLen and leans inward toward anchor
    for i, s in swing.samples:
      let rVec = vec(s.pos[0] - anchor[0], s.pos[1] - anchor[1], s.pos[2] - anchor[2])
      check abs(length(rVec) - armLen) < 1e-3'f32
      let inward = vec(-rVec[0], 0.0'f32, -rVec[2])
      let upHoriz = vec(s.upAxis[0], 0.0'f32, s.upAxis[2])
      check dot(upHoriz, inward) > 0.5'f32
      if i > 0:
        check swing.swingAnglesRad[i] > swing.swingAnglesRad[i - 1]

    # Exact tangent release velocity (orthogonal to radial vector at release)
    let relRad = vec(swing.releasePos[0] - anchor[0], swing.releasePos[1] - anchor[1], swing.releasePos[2] - anchor[2])
    let relRadUnit = unit(relRad)
    let relVelUnit = unit(swing.releaseVel)
    check abs(dot(relRadUnit, relVelUnit)) < 1e-3'f32
    # After 90 deg sweep from +X toward +Z, release velocity points along -X
    check relVelUnit[0] < -0.98'f32

    check auditTrajectoryPhysics(swing.samples).len == 0
    check auditMotionPhysics(swing.samples, fps = 24, maxGs = 6.0'f32).len == 0

  test "5. Sculpt bridge: leanPoseFromUp orthonormal Pose and 48 kHz Tick sampling":
    let skid = skidArrest(vec(1.0'f32, 1.4'f32, -2.0'f32), vec(0.0'f32, -2.0'f32, 12.0'f32))
    let s = sampleAt(skid, secs(0.45))
    let p = leanPoseFromUp(s)
    let det = poseDet3x3(p)
    check abs(det - 1.0'f32) < 1e-4'f32
    # Pose translation matches sampled CoM position
    check abs(p.cols[3][0] - s.pos[0]) < 1e-4'f32
    check abs(p.cols[3][1] - s.pos[1]) < 1e-4'f32
    check abs(p.cols[3][2] - s.pos[2]) < 1e-4'f32
    # Pose local +Y matches sample upAxis
    let colY = vec(p.cols[1][0], p.cols[1][1], p.cols[1][2])
    check abs(dot(colY, unit(s.upAxis)) - 1.0'f32) < 1e-4'f32
    # Direct poseAt helper matches
    let p2 = poseAt(skid.samples, secs(0.45))
    check abs(p2.cols[3][2] - p.cols[3][2]) < 1e-5'f32

  test "6. Negative tests: auditMotionPhysics catches ALL FOUR physics violations":
    # (a) PHANTOM_AIR_FORCE: hand-keyed mid-air magic horizontal braking with zero thrust
    var phantomAir: seq[MotionSample]
    for i in 0 .. 16:
      let t = float32(i) / 24.0'f32
      let z = 14.0'f32 * t - 8.0'f32 * t * t # -16 m/s^2 phantom air brake!
      let y = 5.0'f32 + 4.0'f32 * t - 0.5'f32 * 9.81'f32 * t * t
      phantomAir.add MotionSample(
        tSec: t,
        pos: vec(0.0'f32, y, z),
        vel: vec(0.0'f32, 4.0'f32 - 9.81'f32 * t, 14.0'f32 - 16.0'f32 * t),
        upAxis: vec(0.0'f32, 1.0'f32, 0.0'f32),
        inertiaScale: 1.0'f32,
        grounded: false,
        thrustAccel: vec(0.0'f32, 0.0'f32, 0.0'f32),
        anchorActive: false,
      )
    let airIssues = auditMotionPhysics(phantomAir, fps = 24, maxGs = 6.0'f32, piece = "hero_jump")
    check hasCode(airIssues, "PHANTOM_AIR_FORCE")
    let airIss = findCode(airIssues, "PHANTOM_AIR_FORCE")
    check airIss.severity == pfError
    check airIss.piece == "hero_jump"
    check "ballisticFlight" in airIss.hint

    # (b) INSTANT_STOP_VIOLATION: 1-frame dead stop from 20 m/s with no anchor or compression
    var instantStop: seq[MotionSample]
    for i in 0 .. 10:
      let t = float32(i) / 24.0'f32
      let z = if i <= 5: 20.0'f32 * t else: 20.0'f32 * (5.0'f32 / 24.0'f32)
      instantStop.add MotionSample(
        tSec: t,
        pos: vec(0.0'f32, 1.2'f32, z),
        upAxis: vec(0.0'f32, 1.0'f32, 0.0'f32),
        inertiaScale: 1.0'f32,
        grounded: true,
        anchorActive: false,
        compressionM: 0.0'f32,
      )
    let stopIssues = auditMotionPhysics(instantStop, fps = 24, maxGs = 6.0'f32, piece = "hero_stop")
    check hasCode(stopIssues, "INSTANT_STOP_VIOLATION")
    let stopIss = findCode(stopIssues, "INSTANT_STOP_VIOLATION")
    check stopIss.severity == pfError
    check "skidArrest" in stopIss.hint

    # (c) WRONG_LEAN_DIRECTION: leaning the wrong way while braking (tilting +Z opposite braking -Z)
    var wrongLean = skidArrest(
      vec(0.0'f32, 1.4'f32, 0.0'f32),
      vec(0.0'f32, 0.0'f32, 13.0'f32),
      mu = 0.65'f32,
    ).samples
    for i in 0 ..< wrongLean.len:
      # Flip horizontal lean component away from braking vector (-Z -> +Z) with feet directly underneath
      wrongLean[i].upAxis = unit(vec(0.0'f32, 0.78'f32, 0.62'f32))
      wrongLean[i].contactPos = vec(wrongLean[i].pos[0], 0.0'f32, wrongLean[i].pos[2])
    let leanIssues = auditMotionPhysics(wrongLean, fps = 24, maxGs = 6.0'f32, piece = "hero_skid")
    check hasCode(leanIssues, "WRONG_LEAN_DIRECTION")
    let leanIss = findCode(leanIssues, "WRONG_LEAN_DIRECTION")
    check leanIss.severity == pfError
    check "gravitoInertialUp" in leanIss.hint

    # (d) UNEARNED_AIR_SPIN: magic mid-air spin reversal without thrusters or contact
    var badSpin = ballisticFlight(
      vec(0.0'f32, 2.5'f32, 0.0'f32),
      vec(0.0'f32, 7.5'f32, 9.0'f32),
      1.2'f32,
      initialAngVel = vec(3.5'f32, 0.0'f32, 0.0'f32),
      sampleHz = 24.0'f32,
    ).samples
    for i in (badSpin.len div 2) ..< badSpin.len:
      badSpin[i].angVel = vec(-3.5'f32, 0.0'f32, 0.0'f32)
    let spinIssues = auditMotionPhysics(badSpin, fps = 24, maxGs = 6.0'f32, piece = "hero_flip")
    check hasCode(spinIssues, "UNEARNED_AIR_SPIN")
    let spinIss = findCode(spinIssues, "UNEARNED_AIR_SPIN")
    check spinIss.severity == pfError
    check "inertiaScale" in spinIss.hint
