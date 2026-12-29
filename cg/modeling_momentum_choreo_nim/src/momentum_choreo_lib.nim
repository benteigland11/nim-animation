## Pure-Nim Rigid-Body Momentum, Catch & Action Choreography Library.
##
## Coordinate frame: right-handed Cartesian.
## - Origin: world ground reference at `(0, 0, 0)` (metres).
## - `+X`: right (metres).
## - `+Y`: vertical up, opposing gravity `(0, -g, 0)` (metres).
## - `+Z`: forward (metres).
## - Units: lengths in metres (m), time in seconds (s), angles in radians (rad),
##   mass in kilograms (kg), forces in newtons (N), power in watts (W), energy in joules (J).

import std/[math, strutils]

type
  ChoreoVec3* = array[3, float32]

  ThrustAccelFn* = proc(tSec: float32): ChoreoVec3 {.closure.}
  InertiaScaleFn* = proc(tSec: float32): float32 {.closure.}

  MotionSample* = object
    tSec*: float32
    pos*: ChoreoVec3
    vel*: ChoreoVec3
    acc*: ChoreoVec3
    upAxis*: ChoreoVec3
    angVel*: ChoreoVec3
    inertiaScale*: float32
    grounded*: bool
    thrustAccel*: ChoreoVec3
    anchorActive*: bool
    slipPower*: float32
    compressionM*: float32
    contactPos*: ChoreoVec3

  BallisticFlightResult* = object
    samples*: seq[MotionSample]
    durationSec*: float32
    apexTimeSec*: float32
    apexPos*: ChoreoVec3
    landingPos*: ChoreoVec3
    landingVel*: ChoreoVec3
    conservedAngMomentum*: ChoreoVec3
    totalRotationRad*: float32
    peakAngSpeedRad*: float32
    minAngSpeedRad*: float32

  SkidArrestResult* = object
    samples*: seq[MotionSample]
    stopDistanceM*: float32
    stopDurationSec*: float32
    totalDurationSec*: float32
    peakCompressionM*: float32
    peakSlipPowerW*: float32
    peakLeanRad*: float32
    dissipatedEnergyJ*: float32

  PalmCatchResult* = object
    samples*: seq[MotionSample]
    pitchRad*: seq[float32]
    pitchRateRad*: seq[float32]
    footPlantPhase*: seq[float32]
    initialContactPos*: ChoreoVec3
    stopDistanceM*: float32
    skidDurationSec*: float32
    totalDurationSec*: float32
    arrestTimeSec*: float32
    peakForwardPitchRad*: float32
    finalPitchRad*: float32
    peakCompressionM*: float32
    peakSlipPowerW*: float32
    sparkDustImpulseJ*: float32

  GrabPivotResult* = object
    samples*: seq[MotionSample]
    swingAnglesRad*: seq[float32]
    tensionN*: seq[float32]
    centripetalTensionN*: seq[float32]
    initialTangentialSpeed*: float32
    releasePos*: ChoreoVec3
    releaseVel*: ChoreoVec3
    releaseAngleRad*: float32
    durationSec*: float32
    peakTensionN*: float32
    peakCentripetalTensionN*: float32

  PhysicsViolationKind* = enum
    pvPhantomAirForce = "PHANTOM_AIR_FORCE"
    pvInstantStop = "INSTANT_STOP_VIOLATION"
    pvWrongLeanDirection = "WRONG_LEAN_DIRECTION"
    pvUnearnedAirSpin = "UNEARNED_AIR_SPIN"

  PhysicsViolation* = object
    kind*: PhysicsViolationKind
    code*: string
    sampleIndex*: int
    tSec*: float32
    measured*: float32
    limit*: float32
    message*: string
    hint*: string

const
  MinInertiaScale* = 0.35'f32
  MaxInertiaScale* = 1.60'f32

# ---------------------------------------------------------------------------
# Internal Vector & Math Utilities (Pure, Zero Dependencies)
# ---------------------------------------------------------------------------

func isFiniteVal(x: float32): bool {.inline.} =
  classify(x) notin {fcNan, fcInf, fcNegInf}

func isFiniteVec(v: ChoreoVec3): bool {.inline.} =
  isFiniteVal(v[0]) and isFiniteVal(v[1]) and isFiniteVal(v[2])

func vAdd(a, b: ChoreoVec3): ChoreoVec3 {.inline.} =
  [a[0] + b[0], a[1] + b[1], a[2] + b[2]]

func vSub(a, b: ChoreoVec3): ChoreoVec3 {.inline.} =
  [a[0] - b[0], a[1] - b[1], a[2] - b[2]]

func vScale(v: ChoreoVec3, s: float32): ChoreoVec3 {.inline.} =
  [v[0] * s, v[1] * s, v[2] * s]

func vDot(a, b: ChoreoVec3): float32 {.inline.} =
  a[0] * b[0] + a[1] * b[1] + a[2] * b[2]

func vCross(a, b: ChoreoVec3): ChoreoVec3 {.inline.} =
  [
    a[1] * b[2] - a[2] * b[1],
    a[2] * b[0] - a[0] * b[2],
    a[0] * b[1] - a[1] * b[0],
  ]

func vLen(v: ChoreoVec3): float32 {.inline.} =
  sqrt(vDot(v, v))

func vSafeUnit(v: ChoreoVec3, fallback: ChoreoVec3 = [0'f32, 1'f32, 0'f32]): ChoreoVec3 {.inline.} =
  let n = vLen(v)
  if n <= 1e-8'f32 or not isFiniteVal(n):
    return fallback
  vScale(v, 1.0'f32 / n)

func vLerp(a, b: ChoreoVec3, u: float32): ChoreoVec3 {.inline.} =
  [
    a[0] + (b[0] - a[0]) * u,
    a[1] + (b[1] - a[1]) * u,
    a[2] + (b[2] - a[2]) * u,
  ]

func smoothStep(edge0, edge1, x: float32): float32 {.inline.} =
  if edge1 <= edge0:
    return if x >= edge1: 1.0'f32 else: 0.0'f32
  let t = clamp((x - edge0) / (edge1 - edge0), 0.0'f32, 1.0'f32)
  t * t * (3.0'f32 - 2.0'f32 * t)

func rotateRodrigues(v, axisUnit: ChoreoVec3, angleRad: float32): ChoreoVec3 =
  if abs(angleRad) < 1e-8'f32:
    return v
  let c = cos(angleRad)
  let s = sin(angleRad)
  let kDotV = vDot(axisUnit, v)
  let kCrossV = vCross(axisUnit, v)
  [
    v[0] * c + kCrossV[0] * s + axisUnit[0] * kDotV * (1.0'f32 - c),
    v[1] * c + kCrossV[1] * s + axisUnit[1] * kDotV * (1.0'f32 - c),
    v[2] * c + kCrossV[2] * s + axisUnit[2] * kDotV * (1.0'f32 - c),
  ]

func fmtDec(x: float32, prec = 2): string {.inline.} =
  if not isFiniteVal(x):
    return "NaN"
  formatFloat(x, ffDecimal, prec)

func evalSpringCompression(
    t: float32,
    amp: float32,
    omegaN: float32,
    zeta: float32
): tuple[c, cDot, cDDot: float32] =
  ## Evaluate damped 2nd-order vertical compression `c(t)` (metres downward >= 0
  ## at peak) with initial `c(0) = 0`. Supports underdamped, critically damped,
  ## and overdamped regimes smoothly.
  if amp <= 1e-7'f32 or t <= 0.0'f32:
    if amp <= 1e-7'f32:
      return (0.0'f32, 0.0'f32, 0.0'f32)
    # Exact analytical t = 0 derivatives
    let c0Dot =
      if zeta < 0.999'f32:
        amp * omegaN * sqrt(1.0'f32 - zeta * zeta)
      elif zeta <= 1.001'f32:
        amp
      else:
        let s = omegaN * sqrt(zeta * zeta - 1.0'f32)
        amp * 2.0'f32 * s
    return (0.0'f32, c0Dot, -2.0'f32 * zeta * omegaN * c0Dot)

  if zeta < 0.999'f32:
    let omegaD = omegaN * sqrt(1.0'f32 - zeta * zeta)
    let env = exp(-zeta * omegaN * t)
    let sn = sin(omegaD * t)
    let cs = cos(omegaD * t)
    let c = amp * env * sn
    let cDot = amp * env * (omegaD * cs - zeta * omegaN * sn)
    let cDDot = -2.0'f32 * zeta * omegaN * cDot - omegaN * omegaN * c
    return (c, cDot, cDDot)
  elif zeta <= 1.001'f32:
    let env = exp(-omegaN * t)
    let c = amp * t * env
    let cDot = amp * env * (1.0'f32 - omegaN * t)
    let cDDot = -2.0'f32 * omegaN * cDot - omegaN * omegaN * c
    return (c, cDot, cDDot)
  else:
    let s = omegaN * sqrt(zeta * zeta - 1.0'f32)
    let r1 = -zeta * omegaN + s
    let r2 = -zeta * omegaN - s
    let e1 = exp(r1 * t)
    let e2 = exp(r2 * t)
    let c = amp * (e1 - e2)
    let cDot = amp * (r1 * e1 - r2 * e2)
    let cDDot = amp * (r1 * r1 * e1 - r2 * r2 * e2)
    return (c, cDot, cDDot)

func solveStrokeLimitedAmp(
    vDown: float32,
    strokeM: float32,
    omegaN: float32,
    zeta: float32
): float32 =
  ## Compute spring-damper amplitude so initial rate matches `vDown` (m/s)
  ## without exceeding physical compression travel `strokeM` (m).
  if vDown <= 1e-6'f32 or strokeM <= 1e-6'f32:
    return 0.0'f32
  if zeta < 0.999'f32:
    let root = sqrt(1.0'f32 - zeta * zeta)
    let omegaD = omegaN * root
    let tPeak = arccos(clamp(zeta, -0.999'f32, 0.999'f32)) / omegaD
    let rawAmp = vDown / omegaD
    let rawPeak = rawAmp * exp(-zeta * omegaN * tPeak) * sin(omegaD * tPeak)
    let scale = if rawPeak > strokeM: strokeM / rawPeak else: 1.0'f32
    return rawAmp * scale
  elif zeta <= 1.001'f32:
    let rawPeak = vDown / (omegaN * E.float32)
    let scale = if rawPeak > strokeM: strokeM / rawPeak else: 1.0'f32
    return vDown * scale
  else:
    let s = omegaN * sqrt(zeta * zeta - 1.0'f32)
    let r1 = -zeta * omegaN + s
    let r2 = -zeta * omegaN - s
    let tPeak = ln(r2 / r1) / (r1 - r2)
    let rawAmp = vDown / (2.0'f32 * s)
    let rawPeak = rawAmp * (exp(r1 * tPeak) - exp(r2 * tPeak))
    let scale = if rawPeak > strokeM: strokeM / rawPeak else: 1.0'f32
    return rawAmp * scale

func gravitoInertialUp*(acc: ChoreoVec3, gravity: float32 = 9.81'f32): ChoreoVec3 =
  ## Compute unit gravito-inertial support up-axis `unit(a_x, g + a_y, a_z)` opposing
  ## apparent gravity `g_eff = (0, -g, 0) - a`. Leaning along this axis balances
  ## ground reaction or anchor tension torques without unintended tipping.
  let vert = max(gravity + acc[1], 0.25'f32 * gravity)
  vSafeUnit([acc[0], vert, acc[2]], [0'f32, 1'f32, 0'f32])

func tuckExtendCurve*(
    tSec: float32,
    durationSec: float32,
    tuckScale: float32 = 0.40'f32,
    extendScale: float32 = 1.25'f32,
    tuckStartFrac: float32 = 0.12'f32,
    tuckEndFrac: float32 = 0.72'f32
): float32 =
  ## Smooth limb tuck-and-extend inertia multiplier curve in `[0.35..1.6]`.
  ## Starts near `1.0`, tucks tightly to `tuckScale` mid-flight to accelerate
  ## angular speed via `L = I * omega`, then opens to `extendScale` before landing.
  if durationSec <= 1e-6'f32:
    return clamp(extendScale, MinInertiaScale, MaxInertiaScale)
  let u = clamp(tSec / durationSec, 0.0'f32, 1.0'f32)
  let tLow = clamp(tuckScale, MinInertiaScale, MaxInertiaScale)
  let tHigh = clamp(extendScale, MinInertiaScale, MaxInertiaScale)
  let a = clamp(tuckStartFrac, 0.02'f32, 0.45'f32)
  let b = clamp(tuckEndFrac, a + 0.08'f32, 0.92'f32)
  if u < a:
    let w = smoothStep(0.0'f32, a, u)
    return clamp(1.0'f32 + (tLow - 1.0'f32) * w, MinInertiaScale, MaxInertiaScale)
  elif u <= b:
    return tLow
  else:
    let w = smoothStep(b, 1.0'f32, u)
    return clamp(tLow + (tHigh - tLow) * w, MinInertiaScale, MaxInertiaScale)

# ---------------------------------------------------------------------------
# 1. Ballistic Flight Solver (Exact Parabola + Angular Momentum Conservation)
# ---------------------------------------------------------------------------

proc ballisticFlight*(
    startPos: ChoreoVec3,
    startVel: ChoreoVec3,
    durationSec: float32,
    initialAngVel: ChoreoVec3 = [0'f32, 0'f32, 0'f32],
    initialUp: ChoreoVec3 = [0'f32, 1'f32, 0'f32],
    inertiaFn: InertiaScaleFn = nil,
    thrustFn: ThrustAccelFn = nil,
    sampleHz: float32 = 60.0'f32,
    gravity: float32 = 9.81'f32,
    subSteps: int = 4
): BallisticFlightResult =
  ## Solve an airborne ballistic trajectory with optional vectored thruster curve
  ## `thrustFn(tSec)` (m/s^2) and exact angular momentum conservation `L = I(t) * omega(t)`
  ## for a limb tuck/extend inertia multiplier `inertiaFn(tSec) in [0.35..1.6]`.
  ## - `startPos`: initial CoM position (m).
  ## - `startVel`: initial CoM velocity (m/s).
  ## - `durationSec`: flight duration (> 0 s).
  ## - `initialAngVel`: initial angular velocity vector (rad/s).
  ## - `sampleHz`: output sampling rate (Hz, >= 5).
  ## - `gravity`: downward gravitational acceleration magnitude (m/s^2, > 0).
  if not (isFiniteVec(startPos) and isFiniteVec(startVel) and isFiniteVec(initialAngVel) and isFiniteVec(initialUp)):
    raise newException(ValueError, "ballisticFlight requires finite input vectors")
  if not isFiniteVal(durationSec) or durationSec <= 0.0'f32:
    raise newException(ValueError, "ballisticFlight requires durationSec > 0")
  if not isFiniteVal(sampleHz) or sampleHz < 5.0'f32:
    raise newException(ValueError, "ballisticFlight requires sampleHz >= 5")
  if not isFiniteVal(gravity) or gravity <= 0.0'f32:
    raise newException(ValueError, "ballisticFlight requires gravity > 0")

  let steps = max(2, int(ceil(durationSec * sampleHz)))
  let dt = durationSec / float32(steps)
  let gVec: ChoreoVec3 = [0'f32, -gravity, 0'f32]

  let i0 =
    if inertiaFn != nil: clamp(inertiaFn(0.0'f32), MinInertiaScale, MaxInertiaScale)
    else: 1.0'f32
  let angMom = vScale(initialAngVel, i0)

  result = BallisticFlightResult(
    samples: newSeqOfCap[MotionSample](steps + 1),
    durationSec: durationSec,
    apexTimeSec: 0.0'f32,
    apexPos: startPos,
    conservedAngMomentum: angMom,
    totalRotationRad: 0.0'f32,
    peakAngSpeedRad: 0.0'f32,
    minAngSpeedRad: Inf.float32,
  )

  var curPos = startPos
  var curVel = startVel
  var curUp = vSafeUnit(initialUp, [0'f32, 1'f32, 0'f32])

  for idx in 0 .. steps:
    let t = if idx == steps: durationSec else: float32(idx) * dt
    let inertia =
      if inertiaFn != nil: clamp(inertiaFn(t), MinInertiaScale, MaxInertiaScale)
      else: 1.0'f32
    let omega = vScale(angMom, 1.0'f32 / inertia)
    let omegaMag = vLen(omega)
    result.peakAngSpeedRad = max(result.peakAngSpeedRad, omegaMag)
    result.minAngSpeedRad = min(result.minAngSpeedRad, omegaMag)

    let thrust = if thrustFn != nil: thrustFn(t) else: [0'f32, 0'f32, 0'f32]
    let acc = vAdd(gVec, thrust)

    if thrustFn == nil:
      # Exact analytical parabola
      curPos = [
        startPos[0] + startVel[0] * t,
        startPos[1] + startVel[1] * t - 0.5'f32 * gravity * t * t,
        startPos[2] + startVel[2] * t,
      ]
      curVel = [
        startVel[0],
        startVel[1] - gravity * t,
        startVel[2],
      ]

    if curPos[1] >= result.apexPos[1]:
      result.apexPos = curPos
      result.apexTimeSec = t

    result.samples.add MotionSample(
      tSec: t,
      pos: curPos,
      vel: curVel,
      acc: acc,
      upAxis: curUp,
      angVel: omega,
      inertiaScale: inertia,
      grounded: false,
      thrustAccel: thrust,
      anchorActive: false,
      slipPower: 0.0'f32,
      compressionM: 0.0'f32,
      contactPos: [curPos[0], 0.0'f32, curPos[2]],
    )

    if idx < steps:
      let nSub = max(1, subSteps)
      let h = dt / float32(nSub)
      for s in 0 ..< nSub:
        let ts = t + float32(s) * h
        let tMid = ts + 0.5'f32 * h
        if thrustFn != nil:
          # RK4 integration of position and velocity under gravity + thrustFn
          let a1 = vAdd(gVec, thrustFn(ts))
          let v2 = vAdd(curVel, vScale(a1, 0.5'f32 * h))
          let a2 = vAdd(gVec, thrustFn(tMid))
          let v3 = vAdd(curVel, vScale(a2, 0.5'f32 * h))
          let a3 = a2
          let v4 = vAdd(curVel, vScale(a3, h))
          let a4 = vAdd(gVec, thrustFn(ts + h))
          curPos = vAdd(curPos, vScale(vAdd(vAdd(curVel, vScale(v2, 2.0'f32)), vAdd(vScale(v3, 2.0'f32), v4)), h / 6.0'f32))
          curVel = vAdd(curVel, vScale(vAdd(vAdd(a1, vScale(a2, 2.0'f32)), vAdd(vScale(a3, 2.0'f32), a4)), h / 6.0'f32))

        let iMid =
          if inertiaFn != nil: clamp(inertiaFn(tMid), MinInertiaScale, MaxInertiaScale)
          else: 1.0'f32
        let wMid = vScale(angMom, 1.0'f32 / iMid)
        let wMidMag = vLen(wMid)
        if wMidMag > 1e-6'f32:
          let dAngle = wMidMag * h
          result.totalRotationRad += dAngle
          curUp = vSafeUnit(rotateRodrigues(curUp, vScale(wMid, 1.0'f32 / wMidMag), dAngle), curUp)

  if result.samples.len > 0:
    result.landingPos = result.samples[^1].pos
    result.landingVel = result.samples[^1].vel
  if not isFiniteVal(result.minAngSpeedRad):
    result.minAngSpeedRad = 0.0'f32

# ---------------------------------------------------------------------------
# 2. Heavy-Body Skid Arrest Solver (Coulomb Braking + Spring-Damper + Lean)
# ---------------------------------------------------------------------------

func skidArrest*(
    entryPos: ChoreoVec3,
    entryVel: ChoreoVec3,
    mu: float32 = 0.65'f32,
    massKg: float32 = 10000.0'f32,
    strokeM: float32 = 0.55'f32,
    naturalFreqHz: float32 = 1.8'f32,
    dampingRatio: float32 = 0.72'f32,
    gravity: float32 = 9.81'f32,
    settleSec: float32 = 0.0'f32,
    groundY: float32 = 0.0'f32,
    sampleHz: float32 = 60.0'f32
): SkidArrestResult =
  ## Solve a finite heavy-body Coulomb friction skid arrest from `(entryPos, entryVel)`:
  ## - Exact stopping distance `d_stop = v_h^2 / (2 * mu * g)` (m) and duration `T_stop = v_h / (mu * g)` (s).
  ## - Gravito-inertial lean `upAxis = unit(a_x, g + a_y, a_z)` tilting into the braking vector by `atan(a_h / g)`.
  ## - Damped 2nd-order vertical compression & rebound (`compressionM` <= `strokeM`).
  ## - Friction `slipPower = mu * F_N * v_slip` (W) peaking on impact and decaying cleanly to 0 at stop.
  if not (isFiniteVec(entryPos) and isFiniteVec(entryVel)):
    raise newException(ValueError, "skidArrest requires finite entryPos and entryVel")
  if not isFiniteVal(mu) or mu <= 0.0'f32:
    raise newException(ValueError, "skidArrest requires mu > 0")
  if not isFiniteVal(massKg) or massKg <= 0.0'f32:
    raise newException(ValueError, "skidArrest requires massKg > 0")
  if not isFiniteVal(strokeM) or strokeM < 0.0'f32:
    raise newException(ValueError, "skidArrest requires strokeM >= 0")
  if not isFiniteVal(naturalFreqHz) or naturalFreqHz <= 0.0'f32:
    raise newException(ValueError, "skidArrest requires naturalFreqHz > 0")
  if not isFiniteVal(dampingRatio) or dampingRatio <= 0.0'f32:
    raise newException(ValueError, "skidArrest requires dampingRatio > 0")
  if not isFiniteVal(gravity) or gravity <= 0.0'f32:
    raise newException(ValueError, "skidArrest requires gravity > 0")
  if not isFiniteVal(settleSec) or settleSec < 0.0'f32:
    raise newException(ValueError, "skidArrest requires settleSec >= 0")
  if not isFiniteVal(sampleHz) or sampleHz < 5.0'f32:
    raise newException(ValueError, "skidArrest requires sampleHz >= 5")

  let vh0 = hypot(entryVel[0], entryVel[2])
  let travelDir: ChoreoVec3 =
    if vh0 > 1e-6'f32: [entryVel[0] / vh0, 0.0'f32, entryVel[2] / vh0]
    else: [0.0'f32, 0.0'f32, 1.0'f32]
  let decelMag = mu * gravity
  let stopDist = if vh0 > 1e-6'f32: (vh0 * vh0) / (2.0'f32 * decelMag) else: 0.0'f32
  let stopDur = if vh0 > 1e-6'f32: vh0 / decelMag else: 0.0'f32
  let totalDur = max(stopDur + settleSec, 0.05'f32)
  let steps = max(4, int(ceil(totalDur * sampleHz)))
  let dt = totalDur / float32(steps)

  let omegaN = float32(2.0 * PI) * naturalFreqHz
  let availClearance =
    if entryPos[1] > groundY + 0.20'f32: entryPos[1] - groundY - 0.10'f32
    else: strokeM
  let effStroke = min(strokeM, max(0.0'f32, availClearance))
  let vDown =
    if entryVel[1] < -0.05'f32: -entryVel[1]
    elif vh0 > 0.5'f32: min(1.2'f32, 0.12'f32 * vh0)
    else: 0.0'f32
  let compAmp = solveStrokeLimitedAmp(vDown, effStroke, omegaN, dampingRatio)

  result = SkidArrestResult(
    samples: newSeqOfCap[MotionSample](steps + 1),
    stopDistanceM: stopDist,
    stopDurationSec: stopDur,
    totalDurationSec: totalDur,
    peakCompressionM: 0.0'f32,
    peakSlipPowerW: 0.0'f32,
    peakLeanRad: 0.0'f32,
    dissipatedEnergyJ: 0.5'f32 * massKg * vh0 * vh0,
  )

  for idx in 0 .. steps:
    let t = if idx == steps: totalDur else: float32(idx) * dt
    var sPosH: float32
    var vH: float32
    var aHMag: float32
    if stopDur > 1e-6'f32 and t < stopDur:
      sPosH = vh0 * t - 0.5'f32 * decelMag * t * t
      vH = max(0.0'f32, vh0 - decelMag * t)
      aHMag = -decelMag
    else:
      sPosH = stopDist
      vH = 0.0'f32
      aHMag = 0.0'f32

    let (comp, compDot, compDDot) = evalSpringCompression(t, compAmp, omegaN, dampingRatio)
    let posY = entryPos[1] - comp
    let velY = -compDot
    let accY = -compDDot

    let pos: ChoreoVec3 = [
      entryPos[0] + travelDir[0] * sPosH,
      posY,
      entryPos[2] + travelDir[2] * sPosH,
    ]
    let vel: ChoreoVec3 = [
      travelDir[0] * vH,
      velY,
      travelDir[2] * vH,
    ]
    let acc: ChoreoVec3 = [
      travelDir[0] * aHMag,
      accY,
      travelDir[2] * aHMag,
    ]

    let normalForce = max(0.0'f32, massKg * (gravity + accY))
    let slipPower = mu * normalForce * vH

    # Smooth return to vertical after stopping if settleSec > 0
    let leanAcc: ChoreoVec3 =
      if stopDur > 1e-6'f32 and t < stopDur:
        acc
      elif settleSec > 1e-5'f32:
        let u = 1.0'f32 - smoothStep(stopDur, totalDur, t)
        [travelDir[0] * (-decelMag * u), accY, travelDir[2] * (-decelMag * u)]
      else:
        [0.0'f32, accY, 0.0'f32]
    let upAxis = gravitoInertialUp(leanAcc, gravity)
    let leanRad = arccos(clamp(upAxis[1], -1.0'f32, 1.0'f32))

    # Ground contact point directly along the support line below CoM
    let hAboveGround = max(0.0'f32, posY - groundY)
    let contactPos: ChoreoVec3 = [
      pos[0] - upAxis[0] * hAboveGround / max(upAxis[1], 0.25'f32),
      groundY,
      pos[2] - upAxis[2] * hAboveGround / max(upAxis[1], 0.25'f32),
    ]

    result.peakCompressionM = max(result.peakCompressionM, comp)
    result.peakSlipPowerW = max(result.peakSlipPowerW, slipPower)
    result.peakLeanRad = max(result.peakLeanRad, leanRad)

    result.samples.add MotionSample(
      tSec: t,
      pos: pos,
      vel: vel,
      acc: acc,
      upAxis: upAxis,
      angVel: [0.0'f32, 0.0'f32, 0.0'f32],
      inertiaScale: 1.0'f32,
      grounded: true,
      thrustAccel: [0.0'f32, 0.0'f32, 0.0'f32],
      anchorActive: false,
      slipPower: slipPower,
      compressionM: comp,
      contactPos: contactPos,
    )

# ---------------------------------------------------------------------------
# 3. Heavy-Body 3-Point Palm Catch Solver
# ---------------------------------------------------------------------------

func palmCatch*(
    entryPos: ChoreoVec3,
    entryVel: ChoreoVec3,
    entryPitchRad: float32,
    entryPitchRateRad: float32,
    massKg: float32 = 10000.0'f32,
    reachAheadM: float32 = 1.4'f32,
    mu: float32 = 0.72'f32,
    strokeM: float32 = 0.60'f32,
    gravity: float32 = 9.81'f32,
    naturalFreqHz: float32 = 1.6'f32,
    dampingRatio: float32 = 0.78'f32,
    groundY: float32 = 0.0'f32,
    sampleHz: float32 = 60.0'f32,
    subSteps: int = 8
): PalmCatchResult =
  ## Solve a heavy-body 3-point palm catch for a forward-tumbling body:
  ## - Plants a reach-ahead palm contact point `reachAheadM` ahead of CoM along
  ##   horizontal velocity so normal ground reaction creates an arresting pitch torque.
  ## - Solves finite palm/boot skid deceleration (`d = v_h^2 / (2 * mu * g)`),
  ##   pitch-rate reversal from forward tumble back to upright recovery, damped
  ##   vertical compression + rebound, follow-through `footPlantPhase` (`0..1`),
  ##   and total `sparkDustImpulseJ` energy (J).
  if not (isFiniteVec(entryPos) and isFiniteVec(entryVel)):
    raise newException(ValueError, "palmCatch requires finite entryPos and entryVel")
  if not (isFiniteVal(entryPitchRad) and isFiniteVal(entryPitchRateRad)):
    raise newException(ValueError, "palmCatch requires finite pitch and pitch rate")
  if not isFiniteVal(massKg) or massKg <= 0.0'f32:
    raise newException(ValueError, "palmCatch requires massKg > 0")
  if not isFiniteVal(reachAheadM) or reachAheadM <= 0.0'f32:
    raise newException(ValueError, "palmCatch requires reachAheadM > 0")
  if not isFiniteVal(mu) or mu <= 0.0'f32:
    raise newException(ValueError, "palmCatch requires mu > 0")
  if not isFiniteVal(strokeM) or strokeM < 0.0'f32:
    raise newException(ValueError, "palmCatch requires strokeM >= 0")
  if not isFiniteVal(gravity) or gravity <= 0.0'f32:
    raise newException(ValueError, "palmCatch requires gravity > 0")
  if not isFiniteVal(sampleHz) or sampleHz < 5.0'f32:
    raise newException(ValueError, "palmCatch requires sampleHz >= 5")

  let vh0 = hypot(entryVel[0], entryVel[2])
  let travelDir: ChoreoVec3 =
    if vh0 > 1e-6'f32: [entryVel[0] / vh0, 0.0'f32, entryVel[2] / vh0]
    else: [0.0'f32, 0.0'f32, 1.0'f32]
  # Right-handed pitch axis: rotating +Y by positive pitch tilts top toward +travelDir.
  let pitchAxis = vSafeUnit(vCross([0'f32, 1'f32, 0'f32], travelDir), [1'f32, 0'f32, 0'f32])

  let decelMag = mu * gravity
  let stopDist = if vh0 > 1e-6'f32: (vh0 * vh0) / (2.0'f32 * decelMag) else: 0.0'f32
  let skidDur = if vh0 > 1e-6'f32: vh0 / decelMag else: 0.0'f32
  let recoveryTailSec = 0.65'f32
  let totalDur = max(skidDur + recoveryTailSec, 1.2'f32)
  let steps = max(8, int(ceil(totalDur * sampleHz)))
  let dt = totalDur / float32(steps)

  let omegaN = float32(2.0 * PI) * naturalFreqHz
  let availClearance =
    if entryPos[1] > groundY + 0.25'f32: entryPos[1] - groundY - 0.15'f32
    else: strokeM
  let effStroke = min(strokeM, max(0.0'f32, availClearance))
  let vDown =
    if entryVel[1] < -0.05'f32: -entryVel[1]
    else: min(2.0'f32, 0.16'f32 * vh0 + 0.5'f32)
  let compAmp = solveStrokeLimitedAmp(vDown, effStroke, omegaN, dampingRatio)

  let comHeight0 = max(0.6'f32, entryPos[1] - groundY)
  let radiusGyr = max(0.55'f32, 0.50'f32 * comHeight0)
  let momentI = massKg * radiusGyr * radiusGyr
  # Natural recovery frequency calibrated so upright settle finishes smoothly within totalDur
  let omegaRec = max(4.2'f32, 4.5'f32 / max(recoveryTailSec, 0.45'f32))
  let zetaRec = 0.92'f32

  let initContact: ChoreoVec3 = [
    entryPos[0] + travelDir[0] * reachAheadM,
    groundY,
    entryPos[2] + travelDir[2] * reachAheadM,
  ]

  result = PalmCatchResult(
    samples: newSeqOfCap[MotionSample](steps + 1),
    pitchRad: newSeqOfCap[float32](steps + 1),
    pitchRateRad: newSeqOfCap[float32](steps + 1),
    footPlantPhase: newSeqOfCap[float32](steps + 1),
    initialContactPos: initContact,
    stopDistanceM: stopDist,
    skidDurationSec: skidDur,
    totalDurationSec: totalDur,
    arrestTimeSec: totalDur,
    peakForwardPitchRad: entryPitchRad,
    finalPitchRad: 0.0'f32,
    peakCompressionM: 0.0'f32,
    peakSlipPowerW: 0.0'f32,
    sparkDustImpulseJ: 0.5'f32 * massKg * (vh0 * vh0 + vDown * vDown),
  )

  var theta = entryPitchRad
  var thetaDot = entryPitchRateRad
  var arrested = (entryPitchRateRad <= 0.0'f32)
  if arrested:
    result.arrestTimeSec = 0.0'f32

  for idx in 0 .. steps:
    let t = if idx == steps: totalDur else: float32(idx) * dt
    var sPosH: float32
    var vH: float32
    var aHMag: float32
    if skidDur > 1e-6'f32 and t < skidDur:
      sPosH = vh0 * t - 0.5'f32 * decelMag * t * t
      vH = max(0.0'f32, vh0 - decelMag * t)
      aHMag = -decelMag
    else:
      sPosH = stopDist
      vH = 0.0'f32
      aHMag = 0.0'f32

    let (comp, compDot, compDDot) = evalSpringCompression(t, compAmp, omegaN, dampingRatio)
    let posY = entryPos[1] - comp
    let velY = -compDot
    let accY = -compDDot

    let pos: ChoreoVec3 = [
      entryPos[0] + travelDir[0] * sPosH,
      posY,
      entryPos[2] + travelDir[2] * sPosH,
    ]
    let vel: ChoreoVec3 = [
      travelDir[0] * vH,
      velY,
      travelDir[2] * vH,
    ]
    let acc: ChoreoVec3 = [
      travelDir[0] * aHMag,
      accY,
      travelDir[2] * aHMag,
    ]

    let normalForce = max(0.15'f32 * massKg * gravity, massKg * (gravity + accY))
    let slipPower = mu * normalForce * vH

    # Foot-plant follow-through phase transitions smoothly from 0 (initial palm impact)
    # to 1 (full two-foot grounded recovery stance).
    let footPlant = smoothStep(0.12'f32 * totalDur, max(skidDur + 0.25'f32, 0.78'f32 * totalDur), t)
    let reachNow = reachAheadM * (1.0'f32 - 0.70'f32 * smoothStep(skidDur, totalDur, t))
    let contactPos: ChoreoVec3 = [
      pos[0] + travelDir[0] * reachNow,
      groundY,
      pos[2] + travelDir[2] * reachNow,
    ]

    let sinT = sin(theta)
    let cosT = cos(theta)
    let upAxis = vSafeUnit([
      travelDir[0] * sinT,
      cosT,
      travelDir[2] * sinT,
    ], [0'f32, 1'f32, 0'f32])
    let angVel = vScale(pitchAxis, thetaDot)

    result.peakForwardPitchRad = max(result.peakForwardPitchRad, theta)
    result.peakCompressionM = max(result.peakCompressionM, comp)
    result.peakSlipPowerW = max(result.peakSlipPowerW, slipPower)
    result.pitchRad.add theta
    result.pitchRateRad.add thetaDot
    result.footPlantPhase.add footPlant

    result.samples.add MotionSample(
      tSec: t,
      pos: pos,
      vel: vel,
      acc: acc,
      upAxis: upAxis,
      angVel: angVel,
      inertiaScale: 1.0'f32,
      grounded: true,
      thrustAccel: [0.0'f32, 0.0'f32, 0.0'f32],
      anchorActive: false,
      slipPower: slipPower,
      compressionM: comp,
      contactPos: contactPos,
    )

    # Sub-stepped pitch ODE integration
    if idx < steps:
      let nSub = max(1, subSteps)
      let h = dt / float32(nSub)
      for s in 0 ..< nSub:
        let ts = t + float32(s) * h
        let (cSub, _, cDDSub) = evalSpringCompression(ts, compAmp, omegaN, dampingRatio)
        let fnSub = max(0.15'f32 * massKg * gravity, massKg * (gravity - cDDSub))
        let hSub = max(0.35'f32, (entryPos[1] - cSub) - groundY)
        let rSub = reachAheadM * (1.0'f32 - 0.70'f32 * smoothStep(skidDur, totalDur, ts))
        let prevDot = thetaDot

        # Arresting ground-reaction torque while tumbling forward, smoothly handing off
        # to critically damped upright recovery once forward tumble rate is arrested.
        let alpha =
          if not arrested and thetaDot > 0.0'f32:
            let effLever = max(rSub - mu * hSub, 0.35'f32 * rSub)
            let catchTorque = -fnSub * effLever
            let arrestAlpha = catchTorque / momentI
            # Add viscous wrist/elbow damping so arrest is brisk and physical
            arrestAlpha - 2.2'f32 * thetaDot
          else:
            -omegaRec * omegaRec * theta - 2.0'f32 * zetaRec * omegaRec * thetaDot

        thetaDot += alpha * h
        theta += thetaDot * h
        if not arrested and prevDot > 0.0'f32 and thetaDot <= 0.0'f32:
          arrested = true
          result.arrestTimeSec = ts + h

  result.finalPitchRad = theta

# ---------------------------------------------------------------------------
# 4. Anchored Grab-Pivot Swing Solver
# ---------------------------------------------------------------------------

func grabPivot*(
    entryPos: ChoreoVec3,
    entryVel: ChoreoVec3,
    anchorPos: ChoreoVec3,
    armLen: float32,
    dragCoeff: float32 = 0.15'f32,
    releaseAngleRad: float32 = 1.5707964'f32,
    gravity: float32 = 9.81'f32,
    massKg: float32 = 10000.0'f32,
    sampleHz: float32 = 60.0'f32,
    subSteps: int = 4
): GrabPivotResult =
  ## Convert incoming linear momentum into an anchored circular/pendulum swing around `anchorPos`:
  ## - Exact tangential projection `v_t = |v - (v . r_hat) r_hat|`.
  ## - Exact circular constraint `|pos(t) - anchorPos| = armLen`.
  ## - Exact radial centripetal load `m * v_t^2 / R` (plus gravity radial component).
  ## - Body centripetal lean along the tension + gravity resultant `unit(a_x, g + a_y, a_z)`.
  ## - Exact tangent release velocity at `releaseAngleRad`.
  if not (isFiniteVec(entryPos) and isFiniteVec(entryVel) and isFiniteVec(anchorPos)):
    raise newException(ValueError, "grabPivot requires finite entryPos, entryVel, and anchorPos")
  if not isFiniteVal(armLen) or armLen <= 0.05'f32:
    raise newException(ValueError, "grabPivot requires armLen > 0.05 m")
  if not isFiniteVal(dragCoeff) or dragCoeff < 0.0'f32:
    raise newException(ValueError, "grabPivot requires dragCoeff >= 0")
  if not isFiniteVal(releaseAngleRad) or releaseAngleRad <= 0.01'f32:
    raise newException(ValueError, "grabPivot requires releaseAngleRad > 0.01 rad")
  if not isFiniteVal(gravity) or gravity <= 0.0'f32:
    raise newException(ValueError, "grabPivot requires gravity > 0")
  if not isFiniteVal(massKg) or massKg <= 0.0'f32:
    raise newException(ValueError, "grabPivot requires massKg > 0")
  if not isFiniteVal(sampleHz) or sampleHz < 5.0'f32:
    raise newException(ValueError, "grabPivot requires sampleHz >= 5")

  let r0Raw = vSub(entryPos, anchorPos)
  let u0 = vSafeUnit(r0Raw, [1'f32, 0'f32, 0'f32])
  let vRadScalar = vDot(entryVel, u0)
  let vTangVec = vSub(entryVel, vScale(u0, vRadScalar))
  let vt0 = vLen(vTangVec)
  if vt0 <= 1e-4'f32:
    raise newException(ValueError, "grabPivot requires non-zero tangential velocity component relative to anchorPos")
  let w0 = vScale(vTangVec, 1.0'f32 / vt0)
  let planeNormal = vSafeUnit(vCross(u0, w0), [0'f32, 1'f32, 0'f32])
  let gVec: ChoreoVec3 = [0'f32, -gravity, 0'f32]

  # Pre-integrate ODE with fine steps to determine exact duration to reach releaseAngleRad
  let dtFine = 1.0'f32 / max(sampleHz * 8.0'f32, 240.0'f32)
  let maxSimSec = max(12.0'f32, (releaseAngleRad * armLen / max(vt0, 0.25'f32)) * 6.0'f32)

  func swingAccel(phi, phiDot: float32): float32 =
    let tHat = vAdd(vScale(u0, -sin(phi)), vScale(w0, cos(phi)))
    let vt = armLen * phiDot
    let aTang = vDot(gVec, tHat) - dragCoeff * vt
    aTang / armLen

  var phiSim = 0.0'f32
  var phiDotSim = vt0 / armLen
  var tSim = 0.0'f32
  while tSim < maxSimSec and phiSim < releaseAngleRad:
    let k1p = phiDotSim
    let k1v = swingAccel(phiSim, phiDotSim)
    let k2p = phiDotSim + 0.5'f32 * dtFine * k1v
    let k2v = swingAccel(phiSim + 0.5'f32 * dtFine * k1p, k2p)
    let k3p = phiDotSim + 0.5'f32 * dtFine * k2v
    let k3v = swingAccel(phiSim + 0.5'f32 * dtFine * k2p, k3p)
    let k4p = phiDotSim + dtFine * k3v
    let k4v = swingAccel(phiSim + dtFine * k3p, k4p)
    let nextPhi = phiSim + (dtFine / 6.0'f32) * (k1p + 2.0'f32 * k2p + 2.0'f32 * k3p + k4p)
    let nextPhiDot = phiDotSim + (dtFine / 6.0'f32) * (k1v + 2.0'f32 * k2v + 2.0'f32 * k3v + k4v)
    if nextPhi >= releaseAngleRad:
      let frac = clamp((releaseAngleRad - phiSim) / max(nextPhi - phiSim, 1e-7'f32), 0.0'f32, 1.0'f32)
      tSim += dtFine * frac
      phiSim = releaseAngleRad
      break
    if nextPhiDot <= 1e-4'f32 and nextPhi <= phiSim:
      break
    phiSim = nextPhi
    phiDotSim = nextPhiDot
    tSim += dtFine

  let totalDur = max(tSim, 0.05'f32)
  let steps = max(4, int(ceil(totalDur * sampleHz)))
  let dt = totalDur / float32(steps)

  result = GrabPivotResult(
    samples: newSeqOfCap[MotionSample](steps + 1),
    swingAnglesRad: newSeqOfCap[float32](steps + 1),
    tensionN: newSeqOfCap[float32](steps + 1),
    centripetalTensionN: newSeqOfCap[float32](steps + 1),
    initialTangentialSpeed: vt0,
    releaseAngleRad: phiSim,
    durationSec: totalDur,
    peakTensionN: 0.0'f32,
    peakCentripetalTensionN: 0.0'f32,
  )

  var phi = 0.0'f32
  var phiDot = vt0 / armLen

  for idx in 0 .. steps:
    let t = if idx == steps: totalDur else: float32(idx) * dt
    let rHat = vAdd(vScale(u0, cos(phi)), vScale(w0, sin(phi)))
    let tHat = vAdd(vScale(u0, -sin(phi)), vScale(w0, cos(phi)))
    let pos = vAdd(anchorPos, vScale(rHat, armLen))
    let vt = armLen * phiDot
    let vel = vScale(tHat, vt)
    let aTang = vDot(gVec, tHat) - dragCoeff * vt
    let aCent = -(vt * vt) / armLen
    let acc = vAdd(vScale(rHat, aCent), vScale(tHat, aTang))

    let centTension = massKg * (vt * vt) / armLen
    let totalTension = max(0.0'f32, centTension + massKg * vDot(gVec, rHat))
    let upAxis = gravitoInertialUp(acc, gravity)
    let angVel = vScale(planeNormal, phiDot)

    result.peakTensionN = max(result.peakTensionN, totalTension)
    result.peakCentripetalTensionN = max(result.peakCentripetalTensionN, centTension)
    result.swingAnglesRad.add phi
    result.tensionN.add totalTension
    result.centripetalTensionN.add centTension

    result.samples.add MotionSample(
      tSec: t,
      pos: pos,
      vel: vel,
      acc: acc,
      upAxis: upAxis,
      angVel: angVel,
      inertiaScale: 1.0'f32,
      grounded: false,
      thrustAccel: [0.0'f32, 0.0'f32, 0.0'f32],
      anchorActive: true,
      slipPower: 0.0'f32,
      compressionM: 0.0'f32,
      contactPos: anchorPos,
    )

    if idx < steps:
      let nSub = max(1, subSteps)
      let h = dt / float32(nSub)
      for s in 0 ..< nSub:
        let k1p = phiDot
        let k1v = swingAccel(phi, phiDot)
        let k2p = phiDot + 0.5'f32 * h * k1v
        let k2v = swingAccel(phi + 0.5'f32 * h * k1p, k2p)
        let k3p = phiDot + 0.5'f32 * h * k2v
        let k3v = swingAccel(phi + 0.5'f32 * h * k2p, k3p)
        let k4p = phiDot + h * k3v
        let k4v = swingAccel(phi + h * k3p, k4p)
        phi += (h / 6.0'f32) * (k1p + 2.0'f32 * k2p + 2.0'f32 * k3p + k4p)
        phiDot += (h / 6.0'f32) * (k1v + 2.0'f32 * k2v + 2.0'f32 * k3v + k4v)

  if result.samples.len > 0:
    result.releasePos = result.samples[^1].pos
    result.releaseVel = result.samples[^1].vel
    result.releaseAngleRad = result.swingAnglesRad[^1]

# ---------------------------------------------------------------------------
# 5. Trajectory Interpolation Helper
# ---------------------------------------------------------------------------

func sampleMotionAt*(samples: openArray[MotionSample], tSec: float32): MotionSample =
  ## Linearly interpolate a `MotionSample` sequence at continuous time `tSec` (s),
  ## clamping cleanly to the endpoints.
  if samples.len == 0:
    raise newException(ValueError, "sampleMotionAt requires at least one MotionSample")
  if samples.len == 1 or tSec <= samples[0].tSec:
    return samples[0]
  if tSec >= samples[^1].tSec:
    return samples[^1]

  var lo = 0
  var hi = samples.len - 1
  while hi - lo > 1:
    let mid = (lo + hi) shr 1
    if samples[mid].tSec <= tSec:
      lo = mid
    else:
      hi = mid

  let a = samples[lo]
  let b = samples[hi]
  let span = b.tSec - a.tSec
  let u = if span > 1e-7'f32: clamp((tSec - a.tSec) / span, 0.0'f32, 1.0'f32) else: 0.0'f32
  MotionSample(
    tSec: tSec,
    pos: vLerp(a.pos, b.pos, u),
    vel: vLerp(a.vel, b.vel, u),
    acc: vLerp(a.acc, b.acc, u),
    upAxis: vSafeUnit(vLerp(a.upAxis, b.upAxis, u), a.upAxis),
    angVel: vLerp(a.angVel, b.angVel, u),
    inertiaScale: a.inertiaScale + (b.inertiaScale - a.inertiaScale) * u,
    grounded: (if u < 0.5'f32: a.grounded else: b.grounded),
    thrustAccel: vLerp(a.thrustAccel, b.thrustAccel, u),
    anchorActive: (if u < 0.5'f32: a.anchorActive else: b.anchorActive),
    slipPower: a.slipPower + (b.slipPower - a.slipPower) * u,
    compressionM: a.compressionM + (b.compressionM - a.compressionM) * u,
    contactPos: vLerp(a.contactPos, b.contactPos, u),
  )

# ---------------------------------------------------------------------------
# 6. Pure Finite-Difference Trajectory Physics Auditor
# ---------------------------------------------------------------------------

func auditTrajectoryPhysics*(
    samples: openArray[MotionSample],
    maxGs: float32 = 6.0'f32,
    gravity: float32 = 9.81'f32,
    maxAirForceErr: float32 = 1.5'f32,
    minLeanAccel: float32 = 2.5'f32,
    leanDotThreshold: float32 = -0.15'f32,
    maxAirSpinDriftFrac: float32 = 0.20'f32
): seq[PhysicsViolation] =
  ## Pure finite-difference trajectory physics verifier catching:
  ## 1. `PHANTOM_AIR_FORCE`: airborne (`not grounded and not anchorActive`) CoM
  ##    acceleration deviates from `(0, -g, 0) + thrustAccel` by `> maxAirForceErr` (1.5 m/s^2).
  ## 2. `INSTANT_STOP_VIOLATION`: horizontal or vertical deceleration exceeds `maxGs * g`
  ##    without matching anchor/compression support.
  ## 3. `WRONG_LEAN_DIRECTION`: under substantial horizontal acceleration (`|a_horiz| > 2.5 m/s^2`),
  ##    `upAxis` leans away from the gravito-inertial support resultant `(a_x, g + a_y, a_z)`
  ##    (`dot(leanHoriz, unit(a_horiz)) < -0.15`) without a reach-ahead palm brace.
  ## 4. `UNEARNED_AIR_SPIN`: airborne angular momentum `L(t) = I(t) * omega(t)` changes by
  ##    `> 20%` without thruster torque or ground/anchor contact.
  if samples.len < 2:
    return @[]
  if not isFiniteVal(maxGs) or maxGs <= 0.0'f32:
    raise newException(ValueError, "auditTrajectoryPhysics requires maxGs > 0")
  if not isFiniteVal(gravity) or gravity <= 0.0'f32:
    raise newException(ValueError, "auditTrajectoryPhysics requires gravity > 0")

  let maxDecel = maxGs * gravity
  var airSegmentActive = false
  var airStartAngMom: ChoreoVec3 = [0'f32, 0'f32, 0'f32]

  # Track continuous thruster-free airborne segments for UNEARNED_AIR_SPIN
  for i in 0 ..< samples.len:
    let s = samples[i]
    let freeAir = (not s.grounded) and (not s.anchorActive) and (vLen(s.thrustAccel) < 0.05'f32)
    let effI = if isFiniteVal(s.inertiaScale) and s.inertiaScale > 1e-4'f32: s.inertiaScale else: 1.0'f32
    let angMom = vScale(s.angVel, effI)

    if not freeAir:
      airSegmentActive = false
    elif not airSegmentActive:
      airSegmentActive = true
      airStartAngMom = angMom
    else:
      let prev = samples[i - 1]
      let prevI = if isFiniteVal(prev.inertiaScale) and prev.inertiaScale > 1e-4'f32: prev.inertiaScale else: 1.0'f32
      let prevMom = vScale(prev.angVel, prevI)

      let stepRef = max(vLen(prevMom), vLen(angMom))
      let stepFrac = if stepRef > 0.05'f32: vLen(vSub(angMom, prevMom)) / stepRef else: 0.0'f32

      let segRef = max(vLen(airStartAngMom), vLen(angMom))
      let segFrac = if segRef > 0.05'f32: vLen(vSub(angMom, airStartAngMom)) / segRef else: 0.0'f32

      let worstFrac = max(stepFrac, segFrac)
      if worstFrac > maxAirSpinDriftFrac:
        result.add PhysicsViolation(
          kind: pvUnearnedAirSpin,
          code: $pvUnearnedAirSpin,
          sampleIndex: i,
          tSec: s.tSec,
          measured: worstFrac,
          limit: maxAirSpinDriftFrac,
          message: "Airborne angular momentum L=I*omega changed by " &
            fmtDec(worstFrac * 100.0'f32, 1) & "% (> " &
            fmtDec(maxAirSpinDriftFrac * 100.0'f32, 0) & "%) at t=" & fmtDec(s.tSec, 3) &
            "s without ground/anchor contact or thruster torque",
          hint: "Drive mid-air flips with ballisticFlight() and an inertiaScale(t) tuck/extend curve so L = I(t)*omega(t) stays constant",
        )
        # Reset baseline after reporting so subsequent drift is still measurable cleanly
        airStartAngMom = angMom

  if samples.len < 3:
    return

  for i in 1 ..< samples.len - 1:
    let prev = samples[i - 1]
    let curr = samples[i]
    let next = samples[i + 1]
    let dtPrev = curr.tSec - prev.tSec
    let dtNext = next.tSec - curr.tSec
    if dtPrev <= 1e-5'f32 or dtNext <= 1e-5'f32:
      continue

    let vPrev = vScale(vSub(curr.pos, prev.pos), 1.0'f32 / dtPrev)
    let vNext = vScale(vSub(next.pos, curr.pos), 1.0'f32 / dtNext)
    let dtAvg = 0.5'f32 * (dtPrev + dtNext)
    let aFd = vScale(vSub(vNext, vPrev), 1.0'f32 / dtAvg)

    # 1. PHANTOM_AIR_FORCE: airborne CoM acceleration must match (0, -g, 0) + thrustAccel
    let stencilAirborne =
      (not prev.grounded) and (not prev.anchorActive) and
      (not curr.grounded) and (not curr.anchorActive) and
      (not next.grounded) and (not next.anchorActive)
    if stencilAirborne:
      let expectedAcc: ChoreoVec3 = [
        curr.thrustAccel[0],
        -gravity + curr.thrustAccel[1],
        curr.thrustAccel[2],
      ]
      let airErr = vLen(vSub(aFd, expectedAcc))
      if airErr > maxAirForceErr:
        result.add PhysicsViolation(
          kind: pvPhantomAirForce,
          code: $pvPhantomAirForce,
          sampleIndex: i,
          tSec: curr.tSec,
          measured: airErr,
          limit: maxAirForceErr,
          message: "Airborne CoM acceleration deviates from gravity+thrust by " &
            fmtDec(airErr, 2) & " m/s^2 (> " & fmtDec(maxAirForceErr, 2) &
            " m/s^2) at t=" & fmtDec(curr.tSec, 3) & "s",
          hint: "Replace hand-keyed mid-air velocity edits with ballisticFlight() or declare explicit thrustAccel",
        )

    # 2. INSTANT_STOP_VIOLATION: excessive horizontal or vertical deceleration without anchor/compression
    let vPrevH: ChoreoVec3 = [vPrev[0], 0.0'f32, vPrev[2]]
    let vNextH: ChoreoVec3 = [vNext[0], 0.0'f32, vNext[2]]
    let aFdH: ChoreoVec3 = [aFd[0], 0.0'f32, aFd[2]]
    let vhPrev = vLen(vPrevH)
    let vhNext = vLen(vNextH)
    let speedDropDecel = max(0.0'f32, (vhPrev - vhNext) / dtAvg)
    let brakingAccH =
      if vhPrev > 0.1'f32 and vDot(aFdH, vPrevH) < 0.0'f32: vLen(aFdH)
      else: 0.0'f32
    let horizDecel = max(speedDropDecel, brakingAccH)

    let vertDecel =
      if vPrev[1] < -0.1'f32 and aFd[1] > 0.0'f32: aFd[1]
      elif vPrev[1] > 0.1'f32 and aFd[1] < -gravity: -(aFd[1] + gravity)
      else: 0.0'f32

    let hasAnchor = prev.anchorActive or curr.anchorActive or next.anchorActive
    let hasCompression =
      abs(curr.compressionM) > 0.015'f32 or
      abs(next.compressionM - curr.compressionM) > 0.005'f32 or
      abs(curr.compressionM - prev.compressionM) > 0.005'f32

    if horizDecel > maxDecel and not hasAnchor:
      result.add PhysicsViolation(
        kind: pvInstantStop,
        code: $pvInstantStop,
        sampleIndex: i,
        tSec: curr.tSec,
        measured: horizDecel / gravity,
        limit: maxGs,
        message: "Horizontal deceleration " & fmtDec(horizDecel / gravity, 2) &
          "g (" & fmtDec(horizDecel, 1) & " m/s^2) exceeds maxGs=" & fmtDec(maxGs, 1) &
          "g at t=" & fmtDec(curr.tSec, 3) & "s without anchor arrest",
        hint: "Use skidArrest() or palmCatch() for finite Coulomb braking distance v^2/(2*mu*g), or grabPivot() for anchored stops",
      )
    elif vertDecel > maxDecel and not hasAnchor and not hasCompression:
      result.add PhysicsViolation(
        kind: pvInstantStop,
        code: $pvInstantStop,
        sampleIndex: i,
        tSec: curr.tSec,
        measured: vertDecel / gravity,
        limit: maxGs,
        message: "Vertical impact deceleration " & fmtDec(vertDecel / gravity, 2) &
          "g (" & fmtDec(vertDecel, 1) & " m/s^2) exceeds maxGs=" & fmtDec(maxGs, 1) &
          "g at t=" & fmtDec(curr.tSec, 3) & "s without compression stroke or anchor",
        hint: "Absorb landing vertical momentum with skidArrest() or palmCatch() spring-damper compression stroke",
      )

    # 3. WRONG_LEAN_DIRECTION: under grounded/anchored horizontal accel, upAxis must not lean away
    # from the gravito-inertial support resultant (a_x, g + a_y, a_z) unless a reach-ahead palm brace is active.
    let accHMag = vLen(aFdH)
    if (curr.grounded or curr.anchorActive) and accHMag > minLeanAccel:
      let aHDir = vScale(aFdH, 1.0'f32 / accHMag)
      let upUnit = vSafeUnit(curr.upAxis, [0'f32, 1'f32, 0'f32])
      let leanHoriz: ChoreoVec3 = [upUnit[0], 0.0'f32, upUnit[2]]
      let align = vDot(leanHoriz, aHDir)

      # Check if an explicit reach-ahead palm catch contact is bracing the forward tumble:
      let contactOffH: ChoreoVec3 = [
        curr.pos[0] - curr.contactPos[0],
        0.0'f32,
        curr.pos[2] - curr.contactPos[2],
      ]
      let contactDistH = vLen(contactOffH)
      let isReachAheadBrace =
        curr.grounded and
        contactDistH >= 0.25'f32 and contactDistH <= 3.0'f32 and
        (curr.pos[1] - curr.contactPos[1]) > 0.15'f32 and
        vDot(vScale(contactOffH, 1.0'f32 / contactDistH), aHDir) > 0.35'f32 and
        (curr.contactPos[0] != 0.0'f32 or curr.contactPos[1] != 0.0'f32 or curr.contactPos[2] != 0.0'f32)

      if align < leanDotThreshold and not isReachAheadBrace:
        result.add PhysicsViolation(
          kind: pvWrongLeanDirection,
          code: $pvWrongLeanDirection,
          sampleIndex: i,
          tSec: curr.tSec,
          measured: align,
          limit: leanDotThreshold,
          message: "Body upAxis leans away from gravito-inertial support resultant (dot=" &
            fmtDec(align, 3) & " < " & fmtDec(leanDotThreshold, 2) &
            ") under |a_horiz|=" & fmtDec(accHMag, 2) & " m/s^2 at t=" & fmtDec(curr.tSec, 3) & "s",
          hint: "Align upAxis with gravitoInertialUp(acc, g) = unit(a_x, g + a_y, a_z) via skidArrest() or grabPivot()",
        )
