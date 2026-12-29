import std/[math, unittest]
import momentum_choreo_lib

proc hasViolation(vs: seq[PhysicsViolation], kind: PhysicsViolationKind): bool =
  for v in vs:
    if v.kind == kind:
      return true
  false

suite "Momentum & Catch Choreography (Nim)":
  test "ballisticFlight matches exact parabola and conserves angular momentum":
    const dur = 1.6'f32
    let startPos: ChoreoVec3 = [0'f32, 2.0'f32, 0'f32]
    let startVel: ChoreoVec3 = [0'f32, 8.0'f32, 10.0'f32]
    let initOmega: ChoreoVec3 = [3.0'f32, 0'f32, 0'f32]
    let inertiaCurve: InertiaScaleFn = func(t: float32): float32 =
      tuckExtendCurve(t, dur, tuckScale = 0.40'f32, extendScale = 1.25'f32)

    let res = ballisticFlight(
      startPos, startVel, dur,
      initialAngVel = initOmega,
      inertiaFn = inertiaCurve,
      sampleHz = 60.0'f32,
      gravity = 9.81'f32,
    )
    check res.samples.len > 60
    # Exact final parabolic position
    let expZ = startPos[2] + startVel[2] * dur
    let expY = startPos[1] + startVel[1] * dur - 0.5'f32 * 9.81'f32 * dur * dur
    check abs(res.landingPos[2] - expZ) < 1e-4'f32
    check abs(res.landingPos[1] - expY) < 1e-4'f32
    # Tuck speedup > 2.5x extend angular speed
    check res.peakAngSpeedRad > 2.5'f32 * res.minAngSpeedRad
    # Conserved angular momentum L = I(t) * omega(t) across all samples
    for s in res.samples:
      let lx = s.inertiaScale * s.angVel[0]
      check abs(lx - res.conservedAngMomentum[0]) < 1e-4'f32
    check auditTrajectoryPhysics(res.samples).len == 0

  test "skidArrest achieves exact Coulomb stopping distance, lean, and slipPower decay":
    let v0 = 14.0'f32
    let mu = 0.65'f32
    let g = 9.81'f32
    let expectedStopDist = (v0 * v0) / (2.0'f32 * mu * g)
    let res = skidArrest(
      entryPos = [0'f32, 1.4'f32, 0'f32],
      entryVel = [0'f32, -4.0'f32, v0],
      mu = mu,
      massKg = 10000.0'f32,
      strokeM = 0.55'f32,
      gravity = g,
    )
    let actualDist = res.samples[^1].pos[2] - res.samples[0].pos[2]
    check abs(actualDist - expectedStopDist) / expectedStopDist < 0.005'f32
    check res.peakCompressionM > 0.05'f32 and res.peakCompressionM <= 0.551'f32
    # Body leans into braking vector (-Z) while braking
    let mid = res.samples[res.samples.len div 2]
    check mid.upAxis[2] < -0.25'f32
    # Slip power peaks near impact and decays to 0 at stop
    check res.samples[0].slipPower > 0.5'f32 * res.peakSlipPowerW
    check res.samples[^1].slipPower < 1e-3'f32
    check auditTrajectoryPhysics(res.samples).len == 0

  test "palmCatch arrests forward tumble via reach-ahead contact and recovers upright":
    let res = palmCatch(
      entryPos = [0'f32, 1.4'f32, 0'f32],
      entryVel = [0'f32, -3.5'f32, 12.0'f32],
      entryPitchRad = 0.65'f32,
      entryPitchRateRad = 2.4'f32,
      massKg = 10000.0'f32,
      reachAheadM = 1.4'f32,
      mu = 0.72'f32,
      strokeM = 0.60'f32,
    )
    check res.initialContactPos[2] > res.samples[0].pos[2] + 1.35'f32
    check res.arrestTimeSec > 0.0'f32 and res.arrestTimeSec < res.totalDurationSec
    check abs(res.finalPitchRad) < 0.15'f32
    check res.footPlantPhase[0] <= 0.05'f32
    check res.footPlantPhase[^1] >= 0.95'f32
    check res.sparkDustImpulseJ > 100000.0'f32
    check auditTrajectoryPhysics(res.samples).len == 0

  test "grabPivot converts linear speed into circular swing with centripetal lean and tangent release":
    let anchor: ChoreoVec3 = [0'f32, 2.0'f32, 0'f32]
    let armLen = 3.0'f32
    let res = grabPivot(
      entryPos = [armLen, 2.0'f32, 0'f32],
      entryVel = [2.0'f32, 0'f32, 12.0'f32],
      anchorPos = anchor,
      armLen = armLen,
      dragCoeff = 0.15'f32,
      releaseAngleRad = 1.5707964'f32,
    )
    check abs(res.initialTangentialSpeed - 12.0'f32) < 1e-4'f32
    check abs(res.releaseAngleRad - 1.5707964'f32) < 0.05'f32
    # Exact circular radius on every sample
    for s in res.samples:
      let dx = s.pos[0] - anchor[0]
      let dy = s.pos[1] - anchor[1]
      let dz = s.pos[2] - anchor[2]
      check abs(sqrt(dx * dx + dy * dy + dz * dz) - armLen) < 1e-3'f32
    # Release velocity strictly tangent to radial vector
    let relR = [res.releasePos[0] - anchor[0], res.releasePos[1] - anchor[1], res.releasePos[2] - anchor[2]]
    let dotRV = relR[0] * res.releaseVel[0] + relR[1] * res.releaseVel[1] + relR[2] * res.releaseVel[2]
    check abs(dotRV) < 1e-2'f32
    check auditTrajectoryPhysics(res.samples).len == 0

  test "auditTrajectoryPhysics catches all four unphysical choreography violations":
    # 1. PHANTOM_AIR_FORCE: airborne trajectory decelerates horizontally with zero thrust
    var phantom: seq[MotionSample]
    for i in 0 .. 12:
      let t = float32(i) / 24.0'f32
      let z = 12.0'f32 * t - 6.0'f32 * t * t
      let y = 4.0'f32 - 0.5'f32 * 9.81'f32 * t * t
      phantom.add MotionSample(
        tSec: t, pos: [0'f32, y, z], vel: [0'f32, -9.81'f32 * t, 12.0'f32 - 12.0'f32 * t],
        upAxis: [0'f32, 1'f32, 0'f32], inertiaScale: 1.0'f32, grounded: false, anchorActive: false,
      )
    check hasViolation(auditTrajectoryPhysics(phantom), pvPhantomAirForce)

    # 2. INSTANT_STOP_VIOLATION: 1-frame dead stop from 18 m/s
    var instantStop: seq[MotionSample]
    for i in 0 .. 8:
      let t = float32(i) / 24.0'f32
      let z = if i <= 4: 18.0'f32 * t else: 18.0'f32 * (4.0'f32 / 24.0'f32)
      instantStop.add MotionSample(
        tSec: t, pos: [0'f32, 1.0'f32, z], upAxis: [0'f32, 1'f32, 0'f32],
        inertiaScale: 1.0'f32, grounded: true, compressionM: 0.0'f32,
      )
    check hasViolation(auditTrajectoryPhysics(instantStop), pvInstantStop)

    # 3. WRONG_LEAN_DIRECTION: braking along -Z while leaning forward (+Z)
    var wrongLean = skidArrest([0'f32, 1.4'f32, 0'f32], [0'f32, 0'f32, 12.0'f32]).samples
    for i in 0 ..< wrongLean.len:
      wrongLean[i].upAxis = [0'f32, 0.80'f32, 0.60'f32]
      wrongLean[i].contactPos = [wrongLean[i].pos[0], 0.0'f32, wrongLean[i].pos[2]]
    check hasViolation(auditTrajectoryPhysics(wrongLean), pvWrongLeanDirection)

    # 4. UNEARNED_AIR_SPIN: airborne angular velocity reverses mid-flight with constant inertia
    var badSpin = ballisticFlight(
      [0'f32, 2.0'f32, 0'f32], [0'f32, 7.0'f32, 8.0'f32], 1.0'f32,
      initialAngVel = [3.0'f32, 0'f32, 0'f32],
    ).samples
    for i in (badSpin.len div 2) ..< badSpin.len:
      badSpin[i].angVel = [-3.0'f32, 0'f32, 0'f32]
    check hasViolation(auditTrajectoryPhysics(badSpin), pvUnearnedAirSpin)
