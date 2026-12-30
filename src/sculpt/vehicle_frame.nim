## Inertial Vehicle Frame Coupling (sculpt/vehicle_frame).
## Drives a passenger autonomous balance solver (sculpt/recovery), hanging
## pendulum straps, Coulomb-friction sliding props, rolling cylindrical props
## (e.g. an aluminum can on its side), exact solver foot-contact extraction,
## integrated vehicle travel speed/distance, and subtle camera vibration from
## ONE shared horizontal car-acceleration timeline on the 48 kHz Tick clock.
import std/math
import ./[recovery, procession, skeletaldynamics, stride, human]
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

func applyKneeCrouch*(beat: var WalkBeat, style: WalkStyle, dropM: float32) =
  ## Lower pelvis and re-solve both knees cleanly without altering foot/ankle positions.
  if dropM <= 1e-4'f32: return
  let reach = style.thigh + style.shin
  let minSpan = abs(style.thigh - style.shin) + 0.08'f32
  var safeDrop = dropM
  for leg in beat.gait.legs:
    let d = leg.ankle - leg.hip
    let horiz2 = d[0]*d[0] + d[2]*d[2]
    let maxHorizY = -sqrt(max(0.01'f32, minSpan*minSpan - horiz2))
    let maxDropForLeg = max(0'f32, maxHorizY - d[1])
    safeDrop = min(safeDrop, maxDropForLeg)
  if safeDrop <= 1e-4'f32: return
  beat.gait.pelvis[1] -= safeDrop
  beat.lift[1] -= safeDrop
  for leg in beat.gait.legs.mitems:
    let span = leg.ankle - leg.hip
    let pole = leg.knee - leg.hip
    let aim = pole - span * (dot(pole, span) / max(1e-6'f32, dot(span, span)))
    leg.hip[1] -= safeDrop
    let newDelta = leg.ankle - leg.hip
    if dot(newDelta, newDelta) < reach * reach * 0.996'f32:
      leg.solveKnee(style.thigh, style.shin, aim)

func naturalBalanceBeat*(take: BalanceTake, style: WalkStyle, t: Tick,
                         armFlexBias = 0.22'f32,
                         poleSide = 1'f32,
                         poleReach = 0'f32,
                         crouchBias = 0.0'f32,
                         reachArm = ArmPose(),
                         useReachArm = false): WalkBeat =
  ## Enhances recoveryBeat with solver-driven torso lean, pitch, hip/shoulder
  ## counter-rotation, athletic knee crouch, delayed follow-through, and clean
  ## elbow/wrist articulation while preserving solver foot/ankle trajectories.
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
  let breath = 0.016'f32 * sin(s * 2.1'f32)
  let footDrift = f.soles[1][2] - f.soles[0][2]
  let footSpan  = f.soles[1][0] - f.soles[0][0]

  # 0. Subtle weighted knee cushion (opt-in via crouchBias > 0)
  if crouchBias > 0.0001'f32:
    let dynCrouch = crouchBias + 0.022'f32 * brace + 0.008'f32 * min(1.0'f32, hypot(fx, fz) * 0.5'f32)
    result.applyKneeCrouch(style, min(0.055'f32, dynCrouch))

  # 1. Anatomically coherent torso lean (bank) & pitch (incline) — avoids garment waist shear
  let dynBank = clamp(-fx * 0.048'f32 - sideV * 0.095'f32 + sideLag * 0.035'f32, -0.11'f32, 0.11'f32)
  let dynIncline = clamp(fz * 0.048'f32 + fwdV * 0.11'f32 - fwdLag * 0.035'f32 + 0.036'f32 * brace + crouchBias * 0.45'f32, -0.10'f32, 0.16'f32)
  result.stance.bank = clamp(result.stance.bank + dynBank, -0.12'f32, 0.12'f32)
  result.stance.incline = clamp(result.stance.incline + dynIncline, -0.10'f32, 0.18'f32)
  result.stance.rounding = clamp(result.stance.rounding + 0.032'f32 * brace + breath, -0.02'f32, 0.10'f32)

  # 2. Coherent hip & shoulder rotation (pelvis follows bank softly, never fighting chest twist)
  let hipTurn = clamp(-footDrift * 0.14'f32 + sideV * 0.08'f32, -0.11'f32, 0.11'f32)
  let hipBank = clamp(dynBank * 0.25'f32 + (f.leftShare.float32 - 0.5'f32) * 0.03'f32, -0.05'f32, 0.05'f32)
  let shoulderTurn = clamp(-sideV * 0.11'f32 + footDrift * 0.16'f32 + poleReach * poleSide * 0.12'f32, -0.16'f32, 0.16'f32)
  result.stance.pelvicTurn = clamp(result.stance.pelvicTurn + hipTurn, -0.12'f32, 0.12'f32)
  result.stance.pelvicBank = clamp(result.stance.pelvicBank + hipBank, -0.05'f32, 0.05'f32)
  result.stance.turn = clamp(result.stance.turn + shoulderTurn, -0.18'f32, 0.18'f32)

  # 3. Natural counterbalance arms + optional IK pole-reach/refusal gesture with relaxed open hand
  let reach = clamp(poleReach, 0'f32, 1'f32)
  for i in 0..1:
    let sign = if i == 0: -1'f32 else: 1'f32
    let isPoleArm = (sign * poleSide > 0'f32)
    var a = result.stance.arms[i]
    let extraFlex = armFlexBias + 0.18'f32 * brace + 0.06'f32 * abs(sideV)
    a.flexion = clamp(a.flexion + extraFlex, 0.22'f32, 0.72'f32)
    let counterOut = max(0'f32, -sign * sideV * 0.32'f32) + max(0'f32, -sign * fx * 0.09'f32) +
                     0.14'f32 * brace + max(0'f32, footSpan - 0.22'f32) * 0.20'f32
    a.outward = clamp(0.11'f32 + counterOut * 0.85'f32, 0.09'f32, 0.48'f32)
    a.swing = clamp(-0.04'f32 - fwdV * 0.36'f32 + sign * sideV * 0.18'f32 - fx * 0.06'f32 + 0.10'f32 * brace, -0.38'f32, 0.52'f32)
    a.carry = clamp(0.12'f32 + 0.08'f32 * brace, 0.08'f32, 0.24'f32)
    if isPoleArm and reach > 0.001'f32:
      if useReachArm:
        a.outward = a.outward + (reachArm.outward - a.outward) * reach
        a.swing   = a.swing   + (reachArm.swing   - a.swing)   * reach
        a.flexion = a.flexion + (reachArm.flexion - a.flexion) * reach
        a.carry   = a.carry   + (reachArm.carry   - a.carry)   * reach
      else:
        a.outward = a.outward + (0.62'f32 - a.outward) * reach
        a.swing   = a.swing   + (0.38'f32 - a.swing)   * reach
        a.flexion = a.flexion + (0.34'f32 - a.flexion) * reach
        a.carry   = a.carry   + (0.14'f32 - a.carry)   * reach
      result.greeting[i] = clamp(0.45'f32 * reach, 0'f32, 0.55'f32)
    result.stance.arms[i] = a

type
  CylinderClearance* = object
    minBodyDistM*: float32     ## Min horizontal center-to-center dist for torso/head/legs
    worstBodyJoint*: JointId
    worstBodyTick*: Tick
    minArmDistM*: float32      ## Min horizontal center-to-center dist for elbows/wrists
    worstArmJoint*: JointId
    worstArmTick*: Tick

proc checkCylinderClearance*(take: HumanTake, actorPos: Vec3, actorYawRad: float32,
                             cylX, cylZ: float32,
                             stepTicks = 2000'i64): CylinderClearance =
  ## Measures minimum 2D horizontal distance from every rendered skeleton joint
  ## to a vertical pole/cylinder axis (cylX, cylZ) over the full take.
  result.minBodyDistM = 1e9'f32
  result.minArmDistM = 1e9'f32
  let c = cos(actorYawRad)
  let s = sin(actorYawRad)
  var t = 0'i64
  while t <= int64(take.last):
    let hs = take.sampleHuman(Tick(t))
    for j in JointId:
      let p = hs.joints[j]
      let wx = actorPos[0] + p[0] * c + p[2] * s
      let wz = actorPos[2] - p[0] * s + p[2] * c
      let d = hypot(wx - cylX, wz - cylZ)
      if j in {JointId.elbowL, JointId.elbowR, JointId.wristL, JointId.wristR}:
        if d < result.minArmDistM:
          result.minArmDistM = d
          result.worstArmJoint = j
          result.worstArmTick = Tick(t)
      else:
        if d < result.minBodyDistM:
          result.minBodyDistM = d
          result.worstBodyJoint = j
          result.worstBodyTick = Tick(t)
    t += stepTicks

# ---------------------------------------------------------------------------
# Full 3D Inertial Frame + Exact Rotated-AABB Bounce Solver (Freefall & Catch)
# ---------------------------------------------------------------------------

type
  FrameAccel3D* = proc(tSec: float32): Vec3 {.closure.}
    ## Full 3D vehicle/elevator/cab acceleration `(ax, ay, az)` in m/s^2 in world frame.
    ## Freefall is `ay = -9.81`; an emergency arrest catch is `ay > 0`.

  LocalBox3D* = object
    minPt*, maxPt*: Vec3

  LooseBodySample3D* = object
    tSec*: float32
    pos*: Vec3       ## Body origin in moving frame (metres)
    vel*: Vec3       ## Linear velocity in moving frame (m/s)
    rotDeg*: Vec3    ## (pitchDeg, yawDeg, rollDeg) for `yaw * pitch * roll`
    angVelDeg*: Vec3 ## Angular velocity in deg/s
    minY*: float32   ## Exact lowest rotated AABB corner Y (`pos[1] + lowestRotatedY(box, rotDeg)`)
    airborne*: bool  ## True when `minY > floorY + 0.0005`
    bounces*: int    ## Cumulative floor bounce count up to this sample

func lowestRotatedY*(box: LocalBox3D, rotDeg: Vec3): float32 {.inline.} =
  ## Exact minimum Y of `box` under `yawDeg(rotDeg[1]) * pitchDeg(rotDeg[0]) * rollDeg(rotDeg[2])`.
  ## Since yaw around Y preserves Y, `y'(lx, ly, lz) = (lx*sin(rz) + ly*cos(rz))*cos(rx) - lz*sin(rx)`.
  let rx = degToRad(rotDeg[0])
  let rz = degToRad(rotDeg[2])
  let cX = cos(rx)
  let sX = sin(rx)
  let cZ = cos(rz)
  let sZ = sin(rz)
  let aX = sZ * cX
  let aY = cZ * cX
  let aZ = -sX
  (if aX >= 0.0'f32: aX * box.minPt[0] else: aX * box.maxPt[0]) +
  (if aY >= 0.0'f32: aY * box.minPt[1] else: aY * box.maxPt[1]) +
  (if aZ >= 0.0'f32: aZ * box.minPt[2] else: aZ * box.maxPt[2])

func minSupportOriginY*(floorY: float32, box: LocalBox3D, rotDeg: Vec3): float32 {.inline.} =
  ## Minimum body origin Y so every rotated corner of `box` satisfies `y >= floorY`.
  floorY - lowestRotatedY(box, rotDeg)

proc simulateLooseBounce3D*(
    initialPos: Vec3,
    box: LocalBox3D,
    floorY: float32,
    frameAccel: FrameAccel3D,
    tStart, tEnd: float32,
    restitution = 0.38'f32,
    friction = 0.55'f32,
    hz = 240,
    initialVel = vec3(0'f32, 0'f32, 0'f32),
    initialRotDeg = vec3(0'f32, 0'f32, 0'f32),
    initialAngVelDeg = vec3(0'f32, 0'f32, 0'f32)
): seq[LooseBodySample3D] =
  ## Simulate a loose rigid prop inside a 3D accelerating frame (elevator cab, aircraft bay,
  ## vehicle deck) with exact rotated-AABB floor contact (`minY >= floorY`), elastic contact
  ## unloading on sudden freefall release (`ay <= -9.46`), Coulomb friction, and staggered bounces.
  if frameAccel == nil:
    raise newException(ValueError, "simulateLooseBounce3D requires a non-nil frameAccel callback")
  if not (isFinite(initialPos) and isFinite(box.minPt) and isFinite(box.maxPt) and
          isFinite(floorY) and isFinite(tStart) and isFinite(tEnd) and tEnd > tStart):
    raise newException(ValueError, "simulateLooseBounce3D requires finite inputs and tEnd > tStart")
  if not (restitution in 0'f32..1'f32 and friction >= 0'f32 and isFinite(friction)):
    raise newException(ValueError, "simulateLooseBounce3D requires restitution in 0..1 and friction >= 0")
  if hz < 24 or hz > 2400:
    raise newException(ValueError, "simulateLooseBounce3D requires hz in 24..2400")

  const g = 9.81'f32
  let dt = 1.0'f32 / float32(hz)
  let n = max(1, int(ceil((tEnd - tStart) * float32(hz))))
  result = newSeqOfCap[LooseBodySample3D](n + 1)

  var pos = initialPos
  var vel = initialVel
  var rot = initialRotDeg
  var angVel = initialAngVelDeg
  let startFloorOrig = minSupportOriginY(floorY, box, rot)
  if pos[1] < startFloorOrig:
    pos[1] = startFloorOrig

  let ext = box.maxPt - box.minPt
  let spanX = max(0.04'f32, abs(ext[0]))
  let spanZ = max(0.04'f32, abs(ext[2]))
  # Slight deterministic tumble asymmetry derived from box aspect ratio
  let aspectBias = clamp((spanX - spanZ) / (spanX + spanZ) + 0.35'f32, -0.8'f32, 0.8'f32)

  var bounceCount = 0
  var loadedOnFloor = (pos[1] <= startFloorOrig + 0.001'f32)
  var lastLoadedGEff = -g

  for i in 0 .. n:
    let t = min(tEnd, tStart + float32(i) * dt)
    let curMinY = pos[1] + lowestRotatedY(box, rot)
    result.add LooseBodySample3D(
      tSec: t,
      pos: pos,
      vel: vel,
      rotDeg: rot,
      angVelDeg: angVel,
      minY: curMinY,
      airborne: curMinY > floorY + 0.0005'f32,
      bounces: bounceCount,
    )
    if i == n: break

    let aFrame = frameAccel(t)
    let gEffX = -aFrame[0]
    let gEffY = -g - aFrame[1]
    let gEffZ = -aFrame[2]

    let floorOrigBefore = minSupportOriginY(floorY, box, rot)
    let isNearFloor = (pos[1] <= floorOrigBefore + 0.0012'f32)

    if isNearFloor and gEffY < -3.0'f32:
      loadedOnFloor = true
      lastLoadedGEff = gEffY
    elif loadedOnFloor and isNearFloor and gEffY >= -0.35'f32:
      # Sudden transition from gravity-loaded floor contact into freefall/microgravity:
      # elastic deck/rubber contact decompression imparts realistic upward lift & slight tumble.
      let dG = max(0'f32, gEffY - lastLoadedGEff)
      let vUnload = clamp(0.032'f32 * dG, 0.14'f32, 0.52'f32)
      vel[1] = max(vel[1], vUnload)
      angVel[0] += 18.0'f32 * aspectBias
      angVel[1] += 7.5'f32 * (if aspectBias >= 0'f32: 1'f32 else: -1'f32)
      angVel[2] -= 22.0'f32 * (0.6'f32 + 0.4'f32 * abs(aspectBias))
      loadedOnFloor = false

    let airborneNow = (pos[1] > floorOrigBefore + 0.0005'f32) or (vel[1] > 0.005'f32) or (gEffY > 0.0'f32)
    if airborneNow:
      vel[0] += gEffX * dt
      vel[1] += gEffY * dt
      vel[2] += gEffZ * dt
      # Light aerodynamic damping in flight
      let airDamp = exp(-0.12'f32 * dt)
      vel = vel * airDamp
      angVel = angVel * exp(-0.35'f32 * dt)
      pos = pos + vel * dt
      rot = rot + angVel * dt
      rot[0] = clamp(rot[0], -55.0'f32, 55.0'f32)
      rot[2] = clamp(rot[2], -55.0'f32, 55.0'f32)

      let floorOrigAfter = minSupportOriginY(floorY, box, rot)
      if pos[1] <= floorOrigAfter:
        pos[1] = floorOrigAfter
        let impactVy = -vel[1]
        if impactVy > 0.14'f32:
          inc bounceCount
          vel[1] = impactVy * restitution
          # Coulomb tangential friction impulse at impact
          let horizSpd = hypot(vel[0], vel[2])
          let maxFricDv = friction * (1.0'f32 + restitution) * impactVy
          if horizSpd > 1e-5'f32:
            let keep = max(0'f32, horizSpd - maxFricDv) / horizSpd
            vel[0] *= keep
            vel[2] *= keep
          # Corner slap righting kick + rotational damping
          angVel[0] = angVel[0] * 0.35'f32 - rot[0] * (5.5'f32 + 2.5'f32 * restitution)
          angVel[1] *= 0.55'f32
          angVel[2] = angVel[2] * 0.35'f32 - rot[2] * (5.5'f32 + 2.5'f32 * restitution)
        else:
          vel[1] = 0'f32
          rot[0] *= exp(-16.0'f32 * dt)
          rot[2] *= exp(-16.0'f32 * dt)
          angVel = angVel * exp(-18.0'f32 * dt)
          pos[1] = minSupportOriginY(floorY, box, rot)
          if gEffY < -3.0'f32:
            loadedOnFloor = true
            lastLoadedGEff = gEffY
    else:
      # Resting/sliding on floor under normal force N = max(0, -gEffY)
      let normalAcc = max(0'f32, -gEffY)
      let horizSpd = hypot(vel[0], vel[2])
      let pushMag = hypot(gEffX, gEffZ)
      if horizSpd < 0.005'f32:
        if pushMag > friction * normalAcc:
          let excess = (pushMag - friction * normalAcc) / max(1e-5'f32, pushMag)
          vel[0] += gEffX * excess * dt
          vel[2] += gEffZ * excess * dt
        else:
          vel[0] = 0'f32
          vel[2] = 0'f32
      else:
        let fricAcc = friction * normalAcc
        let nvx = vel[0] + (gEffX - (vel[0] / horizSpd) * fricAcc) * dt
        let nvz = vel[2] + (gEffZ - (vel[2] / horizSpd) * fricAcc) * dt
        if nvx * vel[0] + nvz * vel[2] <= 0'f32 and pushMag <= friction * normalAcc:
          vel[0] = 0'f32
          vel[2] = 0'f32
        else:
          vel[0] = nvx
          vel[2] = nvz
      vel[1] = 0'f32
      pos[0] += vel[0] * dt
      pos[2] += vel[2] * dt
      # Smooth gravity righting on flat floor
      rot[0] *= exp(-18.0'f32 * dt)
      rot[2] *= exp(-18.0'f32 * dt)
      angVel = angVel * exp(-20.0'f32 * dt)
      pos[1] = minSupportOriginY(floorY, box, rot)

    # Hard geometric invariant: no rotated corner may ever penetrate below `floorY`
    let strictMinOrigY = minSupportOriginY(floorY, box, rot)
    if pos[1] < strictMinOrigY:
      pos[1] = strictMinOrigY

func sampleLooseBounce3D*(samples: openArray[LooseBodySample3D], tSec: float32): LooseBodySample3D =
  ## Linearly interpolate a simulated `LooseBodySample3D` track at `tSec`.
  if samples.len == 0: return LooseBodySample3D()
  if tSec <= samples[0].tSec or samples.len == 1: return samples[0]
  if tSec >= samples[^1].tSec: return samples[^1]
  let span = samples[^1].tSec - samples[0].tSec
  if span <= 0'f32: return samples[0]
  let f = clamp((tSec - samples[0].tSec) / span, 0'f32, 1'f32) * float32(samples.high)
  let i0 = min(samples.high, int(floor(f)))
  let i1 = min(samples.high, i0 + 1)
  let u = clamp(f - float32(i0), 0'f32, 1'f32)
  let a = samples[i0]
  let b = samples[i1]
  LooseBodySample3D(
    tSec: tSec,
    pos: a.pos + (b.pos - a.pos) * u,
    vel: a.vel + (b.vel - a.vel) * u,
    rotDeg: a.rotDeg + (b.rotDeg - a.rotDeg) * u,
    angVelDeg: a.angVelDeg + (b.angVelDeg - a.angVelDeg) * u,
    minY: a.minY + (b.minY - a.minY) * u,
    airborne: a.airborne or b.airborne,
    bounces: max(a.bounces, b.bounces),
  )
