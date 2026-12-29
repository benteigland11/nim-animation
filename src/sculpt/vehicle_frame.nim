## Inertial Vehicle Frame Coupling (sculpt/vehicle_frame).
## Drives a passenger autonomous balance solver (sculpt/recovery), hanging
## pendulum straps, Coulomb-friction sliding props, rolling cylindrical props
## (e.g. an aluminum can on its side), exact solver foot-contact extraction,
## integrated vehicle travel speed/distance, and subtle camera vibration from
## ONE shared horizontal car-acceleration timeline on the 48 kHz Tick clock.
import std/math
import ./[recovery, procession, skeletaldynamics]
export recovery, procession, skeletaldynamics

type
  AccelPulse* = object
    startTick*, fullTick*, releaseTick*, stopTick*: Tick
    accel*: Vec3 ## Horizontal car acceleration (ax, 0, az) in m/s^2 in car frame

  VehicleMotion* = object
    initialSpeedMps*: float32
    pulses*: seq[AccelPulse]

  PendulumSample* = object
    thetaX*, thetaZ*: float32
    omegaX*, omegaZ*: float32

  PendulumTrack* = object
    stepTicks*: int64
    lengthM*: float32
    samples*: seq[PendulumSample]

  FloorSlideSample* = object
    x*, z*, vx*, vz*: float32
    sliding*: bool

  FloorSlideTrack* = object
    stepTicks*: int64
    samples*: seq[FloorSlideSample]

  RollBounce* = object
    tick*: Tick
    x*, z*: float32
    speedMps*: float32
    axis*: int ## 0 = X wall/kickplate, 1 = Z bulkhead

  RollSample* = object
    x*, z*, vx*, vz*: float32
    rollAngle*, headingRad*: float32
    rolling*: bool

  FloorRollTrack* = object
    stepTicks*: int64
    radiusM*: float32
    samples*: seq[RollSample]
    bounces*: seq[RollBounce]

  FootContact* = object
    tick*: Tick
    foot*: int ## 0 = right, 1 = left
    pos*: Vec3
    impactSpeed*: float32

func secToTick*(s: float32): Tick =
  Tick(int64(round(s * 48000.0'f32)))

func accelPulse*(startSec, durSec, ax, az: float32, rampSec = 0.045'f32): AccelPulse =
  let r = min(rampSec, durSec * 0.35'f32)
  AccelPulse(
    startTick:   secToTick(startSec),
    fullTick:    secToTick(startSec + r),
    releaseTick: secToTick(startSec + durSec - r),
    stopTick:    secToTick(startSec + durSec),
    accel:       vec3(ax, 0'f32, az),
  )

func smooth01(u: float32): float32 =
  let x = clamp(u, 0'f32, 1'f32)
  x * x * (3'f32 - 2'f32 * x)

func pulseEnv(p: AccelPulse, t: Tick): float32 =
  if t <= p.startTick or t >= p.stopTick: return 0'f32
  if t < p.fullTick:
    let d = max(1'i64, int64(p.fullTick) - int64(p.startTick))
    return smooth01(float32(int64(t) - int64(p.startTick)) / float32(d))
  if t > p.releaseTick:
    let d = max(1'i64, int64(p.stopTick) - int64(p.releaseTick))
    return smooth01(float32(int64(p.stopTick) - int64(t)) / float32(d))
  1'f32

func carAccelAt*(v: VehicleMotion, t: Tick): Vec3 =
  result = vec3(0'f32, 0'f32, 0'f32)
  for p in v.pulses:
    let e = pulseEnv(p, t)
    if e > 0'f32:
      result = result + p.accel * e

func inertialForceAt*(v: VehicleMotion, t: Tick, massKg: float32,
                      actorYawRad = 0'f32): Vec3 =
  let a = carAccelAt(v, t)
  let fx = -a[0] * massKg
  let fz = -a[2] * massKg
  if abs(actorYawRad) < 1e-5'f32:
    return vec3(fx, 0'f32, fz)
  let c = cos(actorYawRad)
  let s = sin(actorYawRad)
  vec3(fx * c - fz * s, 0'f32, fx * s + fz * c)

func toPushTrack*(v: VehicleMotion, massKg = 73.0'f32, actorYawRad = 0'f32): PushTrack =
  let captured = v
  let m = massKg
  let y = actorYawRad
  result = func(t: Tick): Vec3 =
    inertialForceAt(captured, t, m, y)

proc pendulumSwing*(v: VehicleMotion, lengthM = 0.36'f32, damping = 0.14'f32,
                    duration = Tick(48000 * 18), stepTicks = 200'i64,
                    gain = 1.0'f32): PendulumTrack =
  let g = 9.81'f32
  let dt = float32(stepTicks) / 48000.0'f32
  let invL = 1.0'f32 / max(0.08'f32, lengthM)
  let n = int(int64(duration) div stepTicks) + 2
  result = PendulumTrack(stepTicks: stepTicks, lengthM: lengthM,
                         samples: newSeq[PendulumSample](n))
  var tx, tz, wx, wz = 0'f32
  for i in 0 ..< n:
    result.samples[i] = PendulumSample(thetaX: tx, thetaZ: tz, omegaX: wx, omegaZ: wz)
    let t = Tick(int64(i) * stepTicks)
    let a = carAccelAt(v, t)
    let ax = a[0] * gain
    let az = a[2] * gain
    let alphaX = (-g * sin(tx) - ax * cos(tx)) * invL - 2.0'f32 * damping * sqrt(g * invL) * wx
    let alphaZ = (-g * sin(tz) - az * cos(tz)) * invL - 2.0'f32 * damping * sqrt(g * invL) * wz
    wx += alphaX * dt
    wz += alphaZ * dt
    tx = clamp(tx + wx * dt, -1.25'f32, 1.25'f32)
    tz = clamp(tz + wz * dt, -1.25'f32, 1.25'f32)

func pendulumAt*(tr: PendulumTrack, t: Tick): PendulumSample =
  if tr.samples.len == 0: return PendulumSample()
  let f = float32(max(0'i64, int64(t))) / float32(tr.stepTicks)
  let i0 = min(tr.samples.high, int(floor(f)))
  let i1 = min(tr.samples.high, i0 + 1)
  let u = clamp(f - float32(i0), 0'f32, 1'f32)
  let a = tr.samples[i0]
  let b = tr.samples[i1]
  PendulumSample(
    thetaX: a.thetaX + (b.thetaX - a.thetaX) * u,
    thetaZ: a.thetaZ + (b.thetaZ - a.thetaZ) * u,
    omegaX: a.omegaX + (b.omegaX - a.omegaX) * u,
    omegaZ: a.omegaZ + (b.omegaZ - a.omegaZ) * u,
  )

proc floorSlide*(v: VehicleMotion, x0, z0: float32,
                 muStatic = 0.20'f32, muKinetic = 0.14'f32,
                 minX = -0.95'f32, maxX = 0.95'f32,
                 minZ = -3.0'f32, maxZ = 3.0'f32,
                 restitution = 0.28'f32,
                 duration = Tick(48000 * 18), stepTicks = 200'i64): FloorSlideTrack =
  let g = 9.81'f32
  let dt = float32(stepTicks) / 48000.0'f32
  let n = int(int64(duration) div stepTicks) + 2
  result = FloorSlideTrack(stepTicks: stepTicks, samples: newSeq[FloorSlideSample](n))
  var x = x0; var z = z0; var vx = 0'f32; var vz = 0'f32
  for i in 0 ..< n:
    let spd = hypot(vx, vz)
    result.samples[i] = FloorSlideSample(x: x, z: z, vx: vx, vz: vz, sliding: spd > 0.008'f32)
    let t = Tick(int64(i) * stepTicks)
    let a = carAccelAt(v, t)
    let fx = -a[0]; let fz = -a[2]
    let fMag = hypot(fx, fz)
    if spd < 0.005'f32:
      if fMag > muStatic * g:
        let excess = (fMag - muKinetic * g) / max(1e-5'f32, fMag)
        vx += fx * excess * dt
        vz += fz * excess * dt
      else:
        vx = 0'f32; vz = 0'f32
    else:
      let fricX = -(vx / spd) * muKinetic * g
      let fricZ = -(vz / spd) * muKinetic * g
      let nvx = vx + (fx + fricX) * dt
      let nvz = vz + (fz + fricZ) * dt
      if nvx * vx + nvz * vz <= 0'f32 and fMag <= muStatic * g:
        vx = 0'f32; vz = 0'f32
      else:
        vx = nvx; vz = nvz
    x += vx * dt
    z += vz * dt
    if x < minX: x = minX; vx = abs(vx) * restitution
    elif x > maxX: x = maxX; vx = -abs(vx) * restitution
    if z < minZ: z = minZ; vz = abs(vz) * restitution
    elif z > maxZ: z = maxZ; vz = -abs(vz) * restitution

func floorSlideAt*(tr: FloorSlideTrack, t: Tick): FloorSlideSample =
  if tr.samples.len == 0: return FloorSlideSample()
  let f = float32(max(0'i64, int64(t))) / float32(tr.stepTicks)
  let i0 = min(tr.samples.high, int(floor(f)))
  let i1 = min(tr.samples.high, i0 + 1)
  let u = clamp(f - float32(i0), 0'f32, 1'f32)
  let a = tr.samples[i0]
  let b = tr.samples[i1]
  FloorSlideSample(
    x: a.x + (b.x - a.x) * u,
    z: a.z + (b.z - a.z) * u,
    vx: a.vx + (b.vx - a.vx) * u,
    vz: a.vz + (b.vz - a.vz) * u,
    sliding: a.sliding or b.sliding,
  )

proc floorRoll*(v: VehicleMotion, x0, z0: float32,
                radiusM = 0.033'f32, kInertia = 0.65'f32,
                muRoll = 0.014'f32, drag = 0.18'f32,
                minX = -0.68'f32, maxX = 0.68'f32,
                minZ = -1.80'f32, maxZ = 1.65'f32,
                restitution = 0.44'f32,
                duration = Tick(48000 * 18), stepTicks = 200'i64): FloorRollTrack =
  ## Simulates a lightweight cylinder (e.g. an aluminum soda can on its side)
  ## rolling across the car floor under the shared inertial vehicle acceleration.
  ## Effective rolling acceleration is -a_car / (1 + kInertia), with low rolling
  ## resistance, bench-kickplate bounces, and cumulative roll angle & heading.
  let g = 9.81'f32
  let dt = float32(stepTicks) / 48000.0'f32
  let invR = 1.0'f32 / max(0.008'f32, radiusM)
  let rollFactor = 1.0'f32 / (1.0'f32 + max(0'f32, kInertia))
  let n = int(int64(duration) div stepTicks) + 2
  result = FloorRollTrack(
    stepTicks: stepTicks,
    radiusM: radiusM,
    samples: newSeq[RollSample](n),
    bounces: @[],
  )
  var x = x0; var z = z0
  var vx = 0'f32; var vz = 0'f32
  var rollAngle = 0'f32
  var heading = 0.25'f32
  var lastBounceTick = Tick(-48000)
  for i in 0 ..< n:
    let spd = hypot(vx, vz)
    result.samples[i] = RollSample(
      x: x, z: z, vx: vx, vz: vz,
      rollAngle: rollAngle, headingRad: heading,
      rolling: spd > 0.01'f32,
    )
    let t = Tick(int64(i) * stepTicks)
    let a = carAccelAt(v, t)
    let fx = -a[0] * rollFactor
    let fz = -a[2] * rollFactor
    let fMag = hypot(fx, fz)
    if spd < 0.004'f32:
      if fMag > muRoll * g:
        let ex = (fMag - muRoll * g) / max(1e-5'f32, fMag)
        vx += fx * ex * dt
        vz += fz * ex * dt
      else:
        vx = 0'f32; vz = 0'f32
    else:
      let fricX = -(vx / spd) * muRoll * g - vx * drag
      let fricZ = -(vz / spd) * muRoll * g - vz * drag
      vx += (fx + fricX) * dt
      vz += (fz + fricZ) * dt
      if hypot(vx, vz) < 0.004'f32 and fMag <= muRoll * g:
        vx = 0'f32; vz = 0'f32

    let dx = vx * dt
    let dz = vz * dt
    x += dx
    z += dz
    let dDist = hypot(dx, dz)
    if dDist > 1e-5'f32:
      let targetHead = arctan2(vx, vz)
      var dh = targetHead - heading
      while dh > PI.float32: dh -= 2'f32 * PI.float32
      while dh < -PI.float32: dh += 2'f32 * PI.float32
      heading += dh * min(1'f32, 6.0'f32 * dt)
      rollAngle += dDist * invR

    if x < minX:
      let imp = abs(vx)
      x = minX; vx = imp * restitution
      if imp > 0.08'f32 and int64(t) - int64(lastBounceTick) > 6000'i64:
        result.bounces.add RollBounce(tick: t, x: x, z: z, speedMps: imp, axis: 0)
        lastBounceTick = t
    elif x > maxX:
      let imp = abs(vx)
      x = maxX; vx = -imp * restitution
      if imp > 0.08'f32 and int64(t) - int64(lastBounceTick) > 6000'i64:
        result.bounces.add RollBounce(tick: t, x: x, z: z, speedMps: imp, axis: 0)
        lastBounceTick = t
    if z < minZ:
      let imp = abs(vz)
      z = minZ; vz = imp * restitution
      if imp > 0.08'f32 and int64(t) - int64(lastBounceTick) > 6000'i64:
        result.bounces.add RollBounce(tick: t, x: x, z: z, speedMps: imp, axis: 1)
        lastBounceTick = t
    elif z > maxZ:
      let imp = abs(vz)
      z = maxZ; vz = -imp * restitution
      if imp > 0.08'f32 and int64(t) - int64(lastBounceTick) > 6000'i64:
        result.bounces.add RollBounce(tick: t, x: x, z: z, speedMps: imp, axis: 1)
        lastBounceTick = t

func floorRollAt*(tr: FloorRollTrack, t: Tick): RollSample =
  if tr.samples.len == 0: return RollSample()
  let f = float32(max(0'i64, int64(t))) / float32(tr.stepTicks)
  let i0 = min(tr.samples.high, int(floor(f)))
  let i1 = min(tr.samples.high, i0 + 1)
  let u = clamp(f - float32(i0), 0'f32, 1'f32)
  let a = tr.samples[i0]
  let b = tr.samples[i1]
  RollSample(
    x: a.x + (b.x - a.x) * u,
    z: a.z + (b.z - a.z) * u,
    vx: a.vx + (b.vx - a.vx) * u,
    vz: a.vz + (b.vz - a.vz) * u,
    rollAngle: a.rollAngle + (b.rollAngle - a.rollAngle) * u,
    headingRad: a.headingRad + (b.headingRad - a.headingRad) * u,
    rolling: a.rolling or b.rolling,
  )

proc extractFootContacts*(take: BalanceTake, stepTicks = 200'i64): seq[FootContact] =
  ## Scan a solved BalanceTake on the 48 kHz clock and return exact footstep
  ## touchdown events whenever the solver increments its landing counter.
  result = @[]
  let last = take.lastBalanceTick
  if int64(last) <= 0: return
  var prev = take.balanceAt(Tick(0))
  var curTick = stepTicks
  while curTick <= int64(last):
    let f = take.balanceAt(Tick(curTick))
    if f.landings > prev.landings:
      let footIdx = clamp(f.foot, 0, 1)
      let spd = float32(hypot(f.commandVelocity[0], f.commandVelocity[1])) +
                float32(hypot(f.state.velocity[0], f.state.velocity[1]))
      result.add FootContact(
        tick: Tick(curTick),
        foot: footIdx,
        pos: f.soles[footIdx],
        impactSpeed: max(0.35'f32, spd),
      )
    prev = f
    curTick += stepTicks

func carTravelAt*(v: VehicleMotion, t: Tick, stepSec = 0.02'f32): tuple[speedMps, distM: float32] =
  let endSec = max(0'f32, float32(int64(t)) / 48000.0'f32)
  var s = 0'f32
  var vel = v.initialSpeedMps
  var dist = 0'f32
  while s < endSec:
    let dt = min(stepSec, endSec - s)
    let a = carAccelAt(v, secToTick(s + 0.5'f32 * dt))
    vel = max(0'f32, vel + a[2] * dt)
    dist += vel * dt
    s += dt
  (vel, dist)

func cameraVibration*(v: VehicleMotion, t: Tick): Vec3 =
  let s = float32(int64(t)) / 48000.0'f32
  let a = carAccelAt(v, t)
  let tr = carTravelAt(v, t)
  let speedScale = clamp(tr.speedMps / 14.0'f32, 0'f32, 1.2'f32)
  let joltMag = hypot(a[0], a[2])
  let railClack = sin(tr.distM * 0.52'f32)
  let rumbleY = (0.0022'f32 * sin(s * 29.0'f32) + 0.0018'f32 * railClack * railClack) * speedScale
  let rumbleX = 0.0024'f32 * sin(s * 11.7'f32) * speedScale - a[0] * 0.007'f32
  let rumbleZ = -a[2] * 0.008'f32 + 0.0012'f32 * sin(s * 17.3'f32) * joltMag
  vec3(rumbleX, rumbleY, rumbleZ)

func naturalBalanceBeat*(take: BalanceTake, style: WalkStyle, t: Tick,
                         armFlexBias = 0.22'f32,
                         poleSide = 1'f32,
                         poleReach = 0'f32): WalkBeat =
  ## Enhances recoveryBeat with solver-driven torso lean, pitch, hip/shoulder
  ## counter-rotation, delayed follow-through, and clean elbow/wrist articulation
  ## while preserving every solver-computed foot/ankle trajectory verbatim.
  ## Optional poleReach in 0..1 extends the pole-side arm toward the grab pole
  ## (and retracts it cleanly as poleReach returns to 0).
  result = take.recoveryBeat(style, t)
  let f = take.balanceAt(t)
  let tLag = Tick(max(0'i64, int64(t) - 6720'i64)) ## 140 ms inertial follow-through
  let fLag = take.balanceAt(tLag)

  let s = float32(int64(t)) / 48000.0'f32
  let brace = clamp(f.response.float32, 0'f32, 1'f32)
  let sideV = f.commandVelocity[0].float32
  let fwdV  = f.commandVelocity[1].float32
  let sideLag = fLag.commandVelocity[0].float32
  let fwdLag  = fLag.commandVelocity[1].float32
  let fx = f.force[0].float32 / 73.0'f32
  let fz = f.force[1].float32 / 73.0'f32
  let breath = 0.014'f32 * sin(s * 2.1'f32)
  let footDrift = f.soles[1][2] - f.soles[0][2]
  let footSpan  = f.soles[1][0] - f.soles[0][0]

  # 1. Expressive torso lean (bank) & pitch (incline) with follow-through:
  # Lean subtly with inertial force, counter-lean as the catch foot plants.
  let dynBank = clamp(-fx * 0.075'f32 - sideV * 0.16'f32 + sideLag * 0.08'f32, -0.24'f32, 0.24'f32)
  let dynIncline = clamp(fz * 0.065'f32 + fwdV * 0.18'f32 - fwdLag * 0.07'f32 + 0.05'f32 * brace, -0.18'f32, 0.28'f32)
  result.stance.bank = clamp(result.stance.bank + dynBank, -0.28'f32, 0.28'f32)
  result.stance.incline = clamp(result.stance.incline + dynIncline, -0.18'f32, 0.32'f32)
  result.stance.rounding = clamp(result.stance.rounding + 0.042'f32 * brace + breath, -0.04'f32, 0.16'f32)

  # 2. Hip & shoulder counter-rotation driven by step drift and catch velocity
  let hipTurn = clamp(-footDrift * 0.35'f32 + sideV * 0.16'f32, -0.30'f32, 0.30'f32)
  let hipBank = clamp(sideV * 0.10'f32 + (f.leftShare.float32 - 0.5'f32) * 0.09'f32, -0.12'f32, 0.12'f32)
  let shoulderTurn = clamp(-sideV * 0.22'f32 + footDrift * 0.42'f32 + poleReach * poleSide * 0.18'f32, -0.42'f32, 0.42'f32)
  result.stance.pelvicTurn = clamp(result.stance.pelvicTurn + hipTurn, -0.34'f32, 0.34'f32)
  result.stance.pelvicBank = clamp(result.stance.pelvicBank + hipBank, -0.14'f32, 0.14'f32)
  result.stance.turn = clamp(result.stance.turn + shoulderTurn, -0.45'f32, 0.45'f32)

  # 3. Clean, human arm counterbalance + optional pole-reach/refusal gesture
  let reach = clamp(poleReach, 0'f32, 1'f32)
  for i in 0..1:
    let sign = if i == 0: -1'f32 else: 1'f32
    let isPoleArm = (sign * poleSide > 0'f32)
    var a = result.stance.arms[i]
    let extraFlex = armFlexBias + 0.18'f32 * brace + 0.06'f32 * abs(sideV)
    a.flexion = clamp(a.flexion + extraFlex, 0.20'f32, 0.54'f32)
    let counterOut = max(0'f32, -sign * sideV * 0.34'f32) + 0.15'f32 * brace + max(0'f32, footSpan - 0.24'f32) * 0.25'f32
    a.outward = clamp(0.08'f32 + counterOut * 0.85'f32, 0.06'f32, 0.50'f32)
    a.swing = clamp(-0.06'f32 - fwdV * 0.42'f32 + sign * sideV * 0.20'f32 - fx * 0.06'f32, -0.46'f32, 0.58'f32)
    a.carry = clamp(0.12'f32 + 0.09'f32 * brace, 0.08'f32, 0.24'f32)
    if isPoleArm and reach > 0.001'f32:
      # Hand instinctively reaches out toward the pole, then pulls sharply back when reach -> 0
      a.outward = a.outward + (0.62'f32 - a.outward) * reach
      a.swing   = a.swing   + (0.38'f32 - a.swing)   * reach
      a.flexion = a.flexion + (0.34'f32 - a.flexion) * reach
      a.carry   = a.carry   + (0.14'f32 - a.carry)   * reach
    result.stance.arms[i] = a
