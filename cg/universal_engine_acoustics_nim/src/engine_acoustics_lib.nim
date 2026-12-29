## Physical Engine Acoustics & Procedural Vehicle SFX DSL (`defineEngine` & `drivePerformance`).
##
## Models multi-cylinder 4-stroke internal combustion acoustics from first principles
## at 48 kHz: per-cylinder crank-angle blowdown pulses, dual-bank primary runner delays,
## hot-gas exhaust collector waveguides with acoustic wave-steepening, fixed-frequency
## exhaust & carbon-airbox body formants, pulse-modulated turbulent jet noise, overrun
## exhaust crackle, straight-cut gearbox mesh whine, ignition-cut upshifts, ECU throttle-blip
## downshifts, and physical variable-delay Doppler + asphalt ground-reflection pass-by.

import std/[macros, math]

const
  TwoPi = 2.0 * PI
  AirSoundSpeedMs* = 343.0

type
  BiquadMode* = enum
    bmLowpass, bmHighpass, bmBandpass, bmPeaking

  Biquad* = object
    b0, b1, b2, a1, a2: float64
    z1, z2: float64

  FormantBand* = object
    freqHz*: float64
    q*: float64
    gainDb*: float64

  EngineSpec* = object
    name*: string
    cylinders*: int
    banks*: int
    vAngleDeg*: float64
    firingOrder*: seq[int]
    primaryLengthsM*: seq[float64]
    collectorLengthM*: float64
    exhaustSoundSpeedMs*: float64
    collectorReflection*: float64
    collectorDampHz*: float64
    waveSteepenDrive*: float64
    bankBalanceL*: float64
    bankBalanceR*: float64
    bankDelayMs*: float64
    intakeFreq1Hz*: float64
    intakeFreq2Hz*: float64
    intakeLevel*: float64
    turbulenceLevel*: float64
    gearboxWhineLevel*: float64
    gearboxToothFactor*: float64
    overrunPopLevel*: float64
    shiftBarkLevel*: float64
    engineBrakeRasp*: float64
    cycleDispersion*: float64
    blowdownWidthDeg*: float64
    idleRpm*: float64
    redlineRpm*: float64
    upshiftCutMs*: float64
    exhaustHighpassHz*: float64
    gearRatios*: seq[float64]
    exhaustFormants*: seq[FormantBand]

  StereoBuffer* = StereoPcm
  RetardedPassSample* = tuple[timeSec, distanceM, pan: float64]

  DriveFrame* = object
    timeSec*: float64
    rpm*: float64
    throttle*: float64
    gear*: int
    ignitionCut*: bool
    shiftBark*: bool

  DrivePerformance* = object
    name*: string
    durationSec*: float64
    frames*: seq[DriveFrame]

  StereoPcm* = object
    sampleRate*: int
    left*: seq[float64]
    right*: seq[float64]

  RngState = object
    s: uint64

func initRng(seed: uint64): RngState =
  RngState(s: if seed == 0'u64: 0x9E3779B97F4A7C15'u64 else: seed)

func nextU64(r: var RngState): uint64 {.inline.} =
  var x = r.s
  x = x xor (x shl 13)
  x = x xor (x shr 7)
  x = x xor (x shl 17)
  r.s = x
  x

func nextUniform(r: var RngState): float64 {.inline.} =
  ## Uniform in [-1.0, 1.0].
  let u = float64(r.nextU64() shr 11) * (1.0 / 9007199254740992.0)
  u * 2.0 - 1.0

func nextUnit(r: var RngState): float64 {.inline.} =
  ## Uniform in [0.0, 1.0).
  float64(r.nextU64() shr 11) * (1.0 / 9007199254740992.0)

func makeBiquad*(mode: BiquadMode, freqHz, q, gainDb, sr: float64): Biquad =
  let fc = clamp(freqHz, 20.0, sr * 0.45)
  let qSafe = max(0.15, q)
  let w0 = TwoPi * fc / sr
  let cw = cos(w0)
  let sw = sin(w0)
  let alpha = sw / (2.0 * qSafe)
  var b0, b1, b2, a0, a1, a2: float64
  case mode
  of bmLowpass:
    b0 = (1.0 - cw) * 0.5
    b1 = 1.0 - cw
    b2 = (1.0 - cw) * 0.5
    a0 = 1.0 + alpha
    a1 = -2.0 * cw
    a2 = 1.0 - alpha
  of bmHighpass:
    b0 = (1.0 + cw) * 0.5
    b1 = -(1.0 + cw)
    b2 = (1.0 + cw) * 0.5
    a0 = 1.0 + alpha
    a1 = -2.0 * cw
    a2 = 1.0 - alpha
  of bmBandpass:
    b0 = alpha
    b1 = 0.0
    b2 = -alpha
    a0 = 1.0 + alpha
    a1 = -2.0 * cw
    a2 = 1.0 - alpha
  of bmPeaking:
    let aLin = pow(10.0, gainDb / 40.0)
    b0 = 1.0 + alpha * aLin
    b1 = -2.0 * cw
    b2 = 1.0 - alpha * aLin
    a0 = 1.0 + alpha / aLin
    a1 = -2.0 * cw
    a2 = 1.0 - alpha / aLin
  Biquad(b0: b0 / a0, b1: b1 / a0, b2: b2 / a0, a1: a1 / a0, a2: a2 / a0)

func tick(bq: var Biquad, x: float64): float64 {.inline.} =
  let y = bq.b0 * x + bq.z1
  bq.z1 = bq.b1 * x - bq.a1 * y + bq.z2
  bq.z2 = bq.b2 * x - bq.a2 * y
  y

type
  DelayLine = object
    buf: seq[float64]
    wIdx: int

func initDelayLine(maxSamples: int): DelayLine =
  DelayLine(buf: newSeq[float64](max(16, maxSamples + 4)), wIdx: 0)

func push(dl: var DelayLine, x: float64) {.inline.} =
  dl.buf[dl.wIdx] = x
  inc dl.wIdx
  if dl.wIdx >= dl.buf.len:
    dl.wIdx = 0

func readFrac(dl: DelayLine, delaySamples: float64): float64 {.inline.} =
  let n = dl.buf.len
  let d = clamp(delaySamples, 1.0, float64(n - 3))
  let pos = float64(dl.wIdx) - 1.0 - d
  var i0 = int(floor(pos))
  let frac = pos - float64(i0)
  i0 = ((i0 mod n) + n) mod n
  let i1 = (i0 + 1) mod n
  dl.buf[i0] + frac * (dl.buf[i1] - dl.buf[i0])

func validateEngineSpec*(spec: EngineSpec): bool =
  ## Compile-time & runtime physical invariant validation for an engine spec.
  if spec.cylinders < 2 or spec.cylinders > 16 or (spec.cylinders mod 2 != 0 and spec.banks > 1):
    return false
  if spec.banks < 1 or spec.banks > 2:
    return false
  if spec.firingOrder.len != spec.cylinders:
    return false
  if spec.primaryLengthsM.len != spec.cylinders:
    return false
  for L in spec.primaryLengthsM:
    if L < 0.12 or L > 2.5:
      return false
  if spec.collectorLengthM < 0.10 or spec.collectorLengthM > 4.0:
    return false
  if spec.exhaustSoundSpeedMs < 300.0 or spec.exhaustSoundSpeedMs > 950.0:
    return false
  if spec.idleRpm < 400.0 or spec.redlineRpm <= spec.idleRpm or spec.redlineRpm > 25000.0:
    return false
  if spec.exhaustHighpassHz < 0.0 or spec.exhaustHighpassHz > 500.0:
    return false
  if spec.gearRatios.len == 0:
    return false
  true

func computeFiringAnglesDeg*(spec: EngineSpec): seq[float64] =
  ## Computes each cylinder's 4-stroke ignition angle in [0, 720) degrees.
  ## For a 72° V10, firing is perfectly even (every 72°). For a 90° odd-fire V10,
  ## alternating bank intervals shift slightly (e.g. 90°/54° or split-pin partial offset).
  result = newSeq[float64](spec.cylinders)
  let baseStep = 720.0 / float64(spec.cylinders)
  let perBank = spec.cylinders div spec.banks
  let evenVAngle = if spec.banks == 2: 720.0 / float64(spec.cylinders) else: 0.0
  # Split-pin F1 90° V10s typically recover most of the V-angle offset, leaving ~25% asymmetry
  let vDelta = if spec.banks == 2: (spec.vAngleDeg - evenVAngle) * 0.18 else: 0.0
  for stepIdx, cylNum in spec.firingOrder:
    let cIdx = clamp(cylNum - 1, 0, spec.cylinders - 1)
    let isBankB = (spec.banks == 2) and (cIdx >= perBank)
    var ang = float64(stepIdx) * baseStep + (if isBankB: vDelta else: 0.0)
    ang = ang - 720.0 * floor(ang / 720.0)
    result[cIdx] = ang

func firingFrequencyHz*(spec: EngineSpec, rpm: float64): float64 =
  ## Primary full-engine firing frequency (5th order for a 4-stroke V10).
  (rpm / 60.0) * (float64(spec.cylinders) / 2.0)

func bankFrequencyHz*(spec: EngineSpec, rpm: float64): float64 =
  ## Single-bank firing frequency (2.5th order for a 2-bank 4-stroke V10).
  (rpm / 60.0) * (float64(spec.cylinders) / float64(2 * spec.banks))

func sampleDriveAt*(perf: DrivePerformance, tSec: float64): DriveFrame =
  if perf.frames.len == 0:
    return DriveFrame(timeSec: tSec, rpm: 4000.0, throttle: 0.1, gear: 1, ignitionCut: false)
  if tSec <= perf.frames[0].timeSec:
    return perf.frames[0]
  if tSec >= perf.frames[^1].timeSec:
    return perf.frames[^1]
  # Binary search enclosing segment
  var lo = 0
  var hi = perf.frames.high
  while hi - lo > 1:
    let mid = (lo + hi) shr 1
    if perf.frames[mid].timeSec <= tSec:
      lo = mid
    else:
      hi = mid
  let a = perf.frames[lo]
  let b = perf.frames[hi]
  let dt = max(1e-6, b.timeSec - a.timeSec)
  let u = clamp((tSec - a.timeSec) / dt, 0.0, 1.0)
  DriveFrame(
    timeSec: tSec,
    rpm: a.rpm + u * (b.rpm - a.rpm),
    throttle: a.throttle + u * (b.throttle - a.throttle),
    gear: a.gear,
    ignitionCut: a.ignitionCut,
    shiftBark: a.shiftBark
  )

func blowdownPulse(phaseDeg, widthDeg, sharpness: float64): float64 {.inline.} =
  ## Physically shaped exhaust valve blow-down pressure waveform:
  ## sharp positive exhaust slug followed by a negative scavenging expansion trough.
  if phaseDeg < 0.0 or phaseDeg > widthDeg * 3.8:
    return 0.0
  let u = phaseDeg / max(4.0, widthDeg)
  # Fast exponential rise + asymmetric decay + negative scavenging dip
  let blow = pow(u, sharpness) * exp(sharpness * (1.0 - u))
  let scavenge = -0.34 * exp(-pow((u - 1.85) / 0.58, 2.0))
  blow + scavenge

func synthesizeEngine*(spec: EngineSpec, perf: DrivePerformance,
                       sampleRate: int = 48000, seed: uint64 = 104729'u64): StereoPcm =
  ## Renders a physically modeled multi-cylinder engine performance to 48 kHz stereo PCM
  ## (onboard perspective: Bank L slightly left, Bank R slightly right, intake center, gearbox rear).
  let sr = float64(sampleRate)
  let nSamples = max(1, int(round(perf.durationSec * sr)))
  result = StereoPcm(
    sampleRate: sampleRate,
    left: newSeq[float64](nSamples),
    right: newSeq[float64](nSamples)
  )
  let firingAngles = computeFiringAnglesDeg(spec)
  let perBank = spec.cylinders div spec.banks
  var rng = initRng(seed)

  # Per-cylinder primary runner delay lines + stochastic per-cycle amplitude/timing tables
  var cylDelays = newSeq[DelayLine](spec.cylinders)
  var cylDelaySamples = newSeq[float64](spec.cylinders)
  var cylAmp = newSeq[float64](spec.cylinders)
  var cylAngleJitter = newSeq[float64](spec.cylinders)
  var lastCycleIdx = newSeq[int](spec.cylinders)
  for c in 0 ..< spec.cylinders:
    let dSamp = (spec.primaryLengthsM[c] / spec.exhaustSoundSpeedMs) * sr
    cylDelaySamples[c] = max(2.0, dSamp)
    cylDelays[c] = initDelayLine(int(ceil(dSamp)) + 16)
    cylAmp[c] = 1.0 + spec.cycleDispersion * rng.nextUniform()
    cylAngleJitter[c] = 1.8 * rng.nextUniform()
    lastCycleIdx[c] = -1

  # Dual 5-into-1 exhaust collector waveguides (left & right banks)
  let collSamp = max(4.0, (2.0 * spec.collectorLengthM / spec.exhaustSoundSpeedMs) * sr)
  var wgL = initDelayLine(int(ceil(collSamp)) + 32)
  var wgR = initDelayLine(int(ceil(collSamp)) + 32)
  var dampL = makeBiquad(bmLowpass, spec.collectorDampHz, 0.72, 0.0, sr)
  var dampR = makeBiquad(bmLowpass, spec.collectorDampHz, 0.72, 0.0, sr)

  # Physical tailpipe separation delay line (for bank-to-bank interference at the listener)
  let bankDelayS = max(1.0, (spec.bankDelayMs / 1000.0) * sr)
  var bankSepDelay = initDelayLine(int(ceil(bankDelayS)) + 16)

  # Exhaust body fixed formant bank (left & right independent filter states)
  var formL: seq[Biquad] = @[]
  var formR: seq[Biquad] = @[]
  for fb in spec.exhaustFormants:
    formL.add makeBiquad(bmPeaking, fb.freqHz, fb.q, fb.gainDb, sr)
    formR.add makeBiquad(bmPeaking, fb.freqHz * 1.015, fb.q, fb.gainDb, sr)
  let exhaustHpHz = if spec.exhaustHighpassHz > 0.0: clamp(spec.exhaustHighpassHz, 18.0, 500.0) else: 95.0
  var hpL = makeBiquad(bmHighpass, exhaustHpHz, 0.707, 0.0, sr)
  var hpR = makeBiquad(bmHighpass, exhaustHpHz, 0.707, 0.0, sr)
  var lpAirL = makeBiquad(bmLowpass, 11500.0, 0.65, 0.0, sr)
  var lpAirR = makeBiquad(bmLowpass, 11500.0, 0.65, 0.0, sr)

  # Carbon airbox intake Helmholtz resonators
  var inBq1 = makeBiquad(bmBandpass, spec.intakeFreq1Hz, 3.2, 0.0, sr)
  var inBq2 = makeBiquad(bmBandpass, spec.intakeFreq2Hz, 2.8, 0.0, sr)

  # Dual-band turbulent exhaust jet gas-flow filters (low-mid roar + high-velocity shear) & overrun crackle
  var turbLo = makeBiquad(bmBandpass, 520.0, 0.55, 0.0, sr)
  var turbHi = makeBiquad(bmBandpass, 2800.0, 0.48, 0.0, sr)
  var turbLp = makeBiquad(bmLowpass, 9600.0, 0.707, 0.0, sr)
  var popBp = makeBiquad(bmBandpass, 1150.0, 1.4, 0.0, sr)
  var barkBp = makeBiquad(bmBandpass, 1450.0, 0.72, 0.0, sr)
  var barkLo = makeBiquad(bmLowpass, 360.0, 0.85, 0.0, sr)
  var dogClackBp = makeBiquad(bmBandpass, 2350.0, 2.2, 0.0, sr)
  var cutRumbleLp = makeBiquad(bmLowpass, 620.0, 0.75, 0.0, sr)
  var aeroBp = makeBiquad(bmBandpass, 460.0, 0.55, 0.0, sr)

  # Subtle onboard cockpit/asphalt early-reflection tail (bridges 28ms shift cuts naturally!)
  var revTap1 = initDelayLine(int(sr * 0.025))
  var revTap2 = initDelayLine(int(sr * 0.035))
  var revTap3 = initDelayLine(int(sr * 0.048))
  let revD1 = sr * 0.0113
  let revD2 = sr * 0.0197
  let revD3 = sr * 0.0311
  var revLpL = makeBiquad(bmLowpass, 3400.0, 0.65, 0.0, sr)
  var revLpR = makeBiquad(bmLowpass, 3150.0, 0.65, 0.0, sr)

  var crankDeg = 0.0
  var totalCycles = 0
  var gearPhase = 0.0
  var envTracker = 0.0
  var prevThrottle = 0.1
  var prevCut = false
  var prevBark = false
  var popEnv = 0.0
  var barkEnv = 0.0
  var clackEnv = 0.0
  var richBoost = 0.0
  var cutSmooth = 1.0

  for i in 0 ..< nSamples:
    let tSec = float64(i) / sr
    let df = sampleDriveAt(perf, tSec)
    let rpm = clamp(df.rpm, spec.idleRpm * 0.75, spec.redlineRpm * 1.05)
    let thr = clamp(df.throttle, 0.0, 1.0)
    let rpmNorm = clamp((rpm - spec.idleRpm) / max(1.0, spec.redlineRpm - spec.idleRpm), 0.0, 1.1)

    # Staggered 4.0 ms cylinder-by-cylinder ignition cut ramp (mechanical torque unload, NEVER a dry mute!)
    let cutTarget = if df.ignitionCut: 0.0 else: 1.0
    cutSmooth += (cutTarget - cutSmooth) * (1.0 - exp(-1.0 / (0.0040 * sr)))

    # Trigger collector unburnt-fuel auto-ignition CRACK/BARK + dog-ring clack on spark restoration!
    if (prevCut and not df.ignitionCut):
      barkEnv = 1.0
      clackEnv = 1.0
      richBoost = 1.0
    elif (df.shiftBark and not prevBark):
      barkEnv = max(barkEnv, 0.72)
      clackEnv = max(clackEnv, 0.45)
      richBoost = max(richBoost, 0.55)
    prevCut = df.ignitionCut
    prevBark = df.shiftBark
    barkEnv *= exp(-1.0 / (0.015 * sr))
    clackEnv *= exp(-1.0 / (0.0045 * sr))
    richBoost *= exp(-1.0 / (0.042 * sr))

    # Advance 4-stroke crankshaft angle in [0, 720)
    let degPerSample = (rpm / 60.0) * 360.0 / sr
    crankDeg += degPerSample
    if crankDeg >= 720.0:
      crankDeg -= 720.0
      inc totalCycles

    # Real exhaust manifold pressure contrast: calibrated directly to real FW18/RB1 20ms drops (-6..-9 dB)
    let isEngineBraking = (thr < 0.16 and rpm > spec.idleRpm * 1.55 and not df.ignitionCut)
    let brakePresence = if isEngineBraking: spec.engineBrakeRasp * (0.45 + 0.55 * rpmNorm) else: 0.0
    let loadGain = (0.20 + 0.80 * pow(thr, 0.78) + brakePresence * 0.28) *
                   (0.50 + 0.56 * rpmNorm) * (1.0 + 0.20 * richBoost)
    let sharpness = 1.20 + 1.05 * thr + brakePresence * 0.48
    let widthDeg = spec.blowdownWidthDeg * (1.12 - 0.24 * rpmNorm)

    var bankInL = 0.0
    var bankInR = 0.0
    var intakeExc = 0.0
    for c in 0 ..< spec.cylinders:
      var relDeg = crankDeg - (firingAngles[c] + cylAngleJitter[c])
      if relDeg < 0.0:
        relDeg += 720.0
      # Refresh per-cylinder stochastic dispersion once per 720° cycle (when far from firing)
      if relDeg > 360.0 and lastCycleIdx[c] != totalCycles:
        lastCycleIdx[c] = totalCycles
        let dispScale = spec.cycleDispersion * (1.0 + brakePresence * 1.75)
        cylAmp[c] = 1.0 + dispScale * rng.nextUniform()
        cylAngleJitter[c] = (1.8 + brakePresence * 3.0) * rng.nextUniform()

      # Staggered selective cylinder cut: engine still pumps ~475 L/s at 19k RPM (-6..-8 dB dip, NEVER silence!)
      let cutKeep = if ((c + totalCycles) mod 3 == 0): 0.64 else: 0.36
      let fireMask = cutKeep + (1.0 - cutKeep) * cutSmooth
      let pRaw = blowdownPulse(relDeg, widthDeg, sharpness) * cylAmp[c] * fireMask * loadGain
      cylDelays[c].push(pRaw)
      let delayedP = cylDelays[c].readFrac(cylDelaySamples[c])
      if spec.banks == 2 and c >= perBank:
        bankInR += delayedP
      else:
        bankInL += delayedP

      # Intake suction stays alive during WOT ignition cut (butterflies remain 100% open!)
      var inDeg = relDeg - 360.0
      if inDeg < 0.0:
        inDeg += 720.0
      if inDeg < widthDeg * 2.2:
        intakeExc += blowdownPulse(inDeg, widthDeg * 1.15, 1.4) * cylAmp[c]

    if spec.banks == 1:
      bankInR = bankInL

    # Overrun exhaust crackle/burble & violent shift collector detonation
    if isEngineBraking and rng.nextUnit() < (0.0028 * (0.45 + rpmNorm)):
      popEnv = max(popEnv, 0.72 + 0.28 * rng.nextUnit())
    elif prevThrottle > 0.55 and thr < 0.18:
      popEnv = max(popEnv, 0.96)
    popEnv *= exp(-1.0 / (0.0055 * sr))
    let popCore = popBp.tick(rng.nextUniform() * popEnv) * spec.overrunPopLevel
    let barkNoise = rng.nextUniform() * barkEnv
    let barkCore = (barkBp.tick(barkNoise) * 1.50 + barkLo.tick(barkNoise) * 1.35) * spec.shiftBarkLevel
    let clackSig = dogClackBp.tick(rng.nextUniform() * clackEnv) * (0.85 * spec.shiftBarkLevel)
    prevThrottle = thr

    # Dual 5-into-1 hot-gas exhaust waveguides + collector detonations
    let reflL = dampL.tick(wgL.readFrac(collSamp))
    let reflR = dampR.tick(wgR.readFrac(collSamp))
    let cutDamp = 0.65 + 0.35 * cutSmooth
    let rawL = bankInL + (spec.collectorReflection * cutDamp) * reflL + barkCore * 0.40 + popCore * 0.55
    let rawR = bankInR + (spec.collectorReflection * cutDamp) * reflR + barkCore * 0.36 + popCore * 0.50
    wgL.push(rawL)
    wgR.push(rawR)

    # Pulse-modulated dual-band turbulent exhaust jet (stays physically alive across cuts!)
    let nRaw1 = rng.nextUniform()
    let nRaw2 = rng.nextUniform()
    let jetCore = turbLo.tick(nRaw1) * 0.72 + turbLp.tick(turbHi.tick(nRaw2)) * 1.18
    let jetGate = (0.48 + 0.52 * cutSmooth) * (0.30 + 0.70 * pow(thr, 0.75) + brakePresence * 0.16)
    let jetDrive = jetCore * spec.turbulenceLevel * jetGate * (0.35 + 1.40 * envTracker) * (0.45 + 0.85 * rpmNorm)

    # Acoustic shock steepening dips cleanly (-6..-8 dB on cut, -9..-11 dB on off-throttle braking)
    let pressureGate = (0.64 + 0.36 * cutSmooth) * (0.46 + 0.54 * pow(thr, 0.65) + brakePresence * 0.22)
    let drv = spec.waveSteepenDrive * (0.45 + 0.75 * pressureGate)
    let mixL = rawL + jetDrive * 0.45
    let mixR = rawR + jetDrive * 0.45
    let envScale = 0.54 + 0.46 * pressureGate
    var sigL = (tanh(drv * mixL) + 0.16 * mixL * mixL * (if mixL >= 0.0: 1.0 else: -1.0)) * envScale
    var sigR = (tanh(drv * mixR) + 0.16 * mixR * mixR * (if mixR >= 0.0: 1.0 else: -1.0)) * envScale

    # Apply fixed physical exhaust body formants
    for k in 0 ..< formL.len:
      sigL = formL[k].tick(sigL)
      sigR = formR[k].tick(sigR)

    # Gritty low-mid collector unburnt-gas flutter during ignition cut
    let cutFlutter = cutRumbleLp.tick(rng.nextUniform()) * (1.0 - cutSmooth) * 1.45 * (0.5 + 0.5 * rpmNorm)

    # Track instantaneous exhaust pressure envelope for pulse-locked gas turbulence
    let instMag = 0.5 * (abs(sigL) + abs(sigR))
    envTracker += (instMag - envTracker) * (1.0 - exp(-1.0 / (0.004 * sr)))
    let turb = jetDrive * 0.85
    let popSig = popCore * 1.20 + barkCore * 4.20 + clackSig + cutFlutter

    # Carbon airbox intake Helmholtz howl (stays alive through WOT upshift cuts!)
    let intakeCutScale = 0.62 + 0.38 * cutSmooth
    let intakeSig = (inBq1.tick(intakeExc) * 1.1 + inBq2.tick(intakeExc) * 0.75) *
                    spec.intakeLevel * intakeCutScale * pow(thr, 1.30) * (0.4 + 0.75 * rpmNorm)

    # Straight-cut sequential gearbox mesh whine & speed-linked onboard chassis/aero rush
    let gIdx = clamp(df.gear - 1, 0, spec.gearRatios.high)
    let ratio = if df.gear <= 0: 4.5 else: spec.gearRatios[gIdx]
    let wheelRps = (rpm / 60.0) / max(0.3, ratio)
    let meshHz = clamp(wheelRps * spec.gearboxToothFactor, 180.0, 9500.0)
    gearPhase += TwoPi * meshHz / sr
    if gearPhase > TwoPi: gearPhase -= TwoPi
    let gearLoad = if df.gear <= 0: 0.0 else: ((0.35 + 0.65 * max(thr, 0.45)) * (0.55 + 0.45 * cutSmooth))
    let gearWhine = (sin(gearPhase) * 0.75 + sin(2.0 * gearPhase) * 0.25) *
                    spec.gearboxWhineLevel * gearLoad * (0.25 + 0.85 * rpmNorm)
    let speedNorm = if df.gear <= 0: 0.0 else: clamp(wheelRps / 300.0, 0.0, 1.2)
    let aeroBed = aeroBp.tick(rng.nextUniform()) * (0.28 * speedNorm * speedNorm)

    # Physical dual-bank spatial sum + subtle asphalt/monocoque reflection tail (zero sterile dropouts!)
    bankSepDelay.push(sigR)
    let sigRDelayed = bankSepDelay.readFrac(bankDelayS)
    let dryL = lpAirL.tick(hpL.tick(sigL * spec.bankBalanceL + sigRDelayed * (spec.bankBalanceR * 0.52))) +
               turb + popSig + intakeSig + gearWhine * 0.92 + aeroBed
    let dryR = lpAirR.tick(hpR.tick(sigR * spec.bankBalanceR + sigL * (spec.bankBalanceL * 0.52))) +
               turb * 0.96 + popSig * 0.94 + intakeSig + gearWhine * 1.08 + aeroBed

    let t1 = revTap1.readFrac(revD1)
    let t2 = revTap2.readFrac(revD2)
    let t3 = revTap3.readFrac(revD3)
    let monoDry = 0.5 * (dryL + dryR)
    revTap1.push(monoDry + 0.40 * t3)
    revTap2.push(monoDry + 0.40 * t1)
    revTap3.push(monoDry + 0.40 * t2)
    let tailL = revLpL.tick(0.45 * t1 + 0.35 * t2 + 0.25 * t3)
    let tailR = revLpR.tick(0.35 * t1 + 0.45 * t2 + 0.25 * t3)

    result.left[i] = dryL + 0.20 * tailL
    result.right[i] = dryR + 0.20 * tailR

func renderTracksidePass*(src: StereoPcm, passTimeSec, speedMs, lateralDistM: float64,
                          micHeightM: float64 = 1.5, sourceHeightM: float64 = 0.35): StereoPcm =
  ## Applies true physical variable-delay Doppler propagation, atmospheric high-frequency
  ## absorption, 2-path asphalt ground-reflection comb filtering, and stereo track panning.
  let sr = float64(src.sampleRate)
  let n = src.left.len
  result = StereoPcm(sampleRate: src.sampleRate, left: newSeq[float64](n), right: newSeq[float64](n))
  var mono = newSeq[float64](n)
  for i in 0 ..< n:
    mono[i] = 0.5 * (src.left[i] + src.right[i])

  func sampleLinear(buf: seq[float64], idx: float64): float64 {.inline.} =
    if idx < 0.0 or idx >= float64(buf.len - 1):
      return 0.0
    let i0 = int(floor(idx))
    let frac = idx - float64(i0)
    buf[i0] + frac * (buf[i0 + 1] - buf[i0])

  var lpState = 0.0
  let dMin = max(2.5, lateralDistM)
  let dhDirect = micHeightM - sourceHeightM
  let dhRefl = micHeightM + sourceHeightM

  # Pre-offset emission clock by propagation delay at t=0 so audio begins immediately (zero leading silence!)
  # while preserving 100% exact Doppler rate d(tEmit)/dt = 1 - v_radial/c!
  let xStart = -passTimeSec * speedMs
  let dStart = sqrt(xStart * xStart + dMin * dMin + dhDirect * dhDirect)
  let t0Delay = dStart / AirSoundSpeedMs

  # Open-air trackside valley/grandstand acoustic reflection network (bridges distant shifts naturally!)
  var amb1 = initDelayLine(int(sr * 0.060))
  var amb2 = initDelayLine(int(sr * 0.095))
  var amb3 = initDelayLine(int(sr * 0.145))
  var amb4 = initDelayLine(int(sr * 0.215))
  let aD1 = sr * 0.047
  let aD2 = sr * 0.079
  let aD3 = sr * 0.127
  let aD4 = sr * 0.193
  var ambLpL = makeBiquad(bmLowpass, 2350.0, 0.65, 0.0, sr)
  var ambLpR = makeBiquad(bmLowpass, 2150.0, 0.65, 0.0, sr)

  for i in 0 ..< n:
    let t = float64(i) / sr
    # Car x-position along track (negative = approaching from left, positive = receding to right)
    let x = (t - passTimeSec) * speedMs
    let dDirect = sqrt(x * x + dMin * dMin + dhDirect * dhDirect)
    let dRefl = sqrt(x * x + dMin * dMin + dhRefl * dhRefl)

    # Retarded emission time shifted by t0Delay (exact physical Doppler shift, zero leading dead-air!)
    let tEmitDir = t + t0Delay - dDirect / AirSoundSpeedMs
    let tEmitRefl = t + t0Delay - dRefl / AirSoundSpeedMs
    let sDir = sampleLinear(mono, tEmitDir * sr)
    let sRefl = sampleLinear(mono, tEmitRefl * sr)

    # Combine direct + asphalt ground reflection (subtle comb sweep as car passes apex!)
    let raw = sDir + 0.42 * sRefl

    # Distance-dependent air absorption (one-pole lowpass tightening smoothly with distance)
    let fcAir = clamp(16000.0 * exp(-dDirect / 95.0) + 1400.0, 1400.0, 17500.0)
    let alpha = 1.0 - exp(-TwoPi * fcAir / sr)
    lpState += alpha * (raw - lpState)

    # Physical inverse-distance attenuation normalized to apex distance
    let atten = dMin / dDirect
    let sig = lpState * atten

    # Open-air trackside echo scales up smoothly with distance (dry/punchy at apex, lush canyon echo afar!)
    let e1 = amb1.readFrac(aD1)
    let e2 = amb2.readFrac(aD2)
    let e3 = amb3.readFrac(aD3)
    let e4 = amb4.readFrac(aD4)
    amb1.push(sig + 0.54 * e4)
    amb2.push(sig + 0.54 * e1)
    amb3.push(sig + 0.54 * e2)
    amb4.push(sig + 0.54 * e3)
    let distWet = clamp(0.14 + 0.34 * (1.0 - exp(-(dDirect - dMin) / 65.0)), 0.14, 0.48)
    let ambL = ambLpL.tick(0.35 * e1 + 0.25 * e2 + 0.25 * e3 + 0.20 * e4) * distWet
    let ambR = ambLpR.tick(0.25 * e1 + 0.35 * e2 + 0.20 * e3 + 0.25 * e4) * distWet

    # Smooth stereo pan across track (-0.88 left -> +0.88 right)
    let pan = clamp(x / (dMin * 1.45), -0.88, 0.88)
    let ang = (pan + 1.0) * (PI / 4.0)
    result.left[i] = sig * cos(ang) + ambL
    result.right[i] = sig * sin(ang) + ambR

func sampleHermiteMono(buf: openArray[float64], idx: float64): float64 {.inline.} =
  let n = buf.len
  if n < 2 or idx < 0.0 or idx >= float64(n - 1):
    return 0.0
  let i1 = int(floor(idx))
  let t = idx - float64(i1)
  let i0 = max(0, i1 - 1)
  let i2 = min(n - 1, i1 + 1)
  let i3 = min(n - 1, i1 + 2)
  let y0 = buf[i0]
  let y1 = buf[i1]
  let y2 = buf[i2]
  let y3 = buf[i3]
  let c0 = y1
  let c1 = 0.5 * (y2 - y0)
  let c2 = y0 - 2.5 * y1 + 2.0 * y2 - 0.5 * y3
  let c3 = 0.5 * (y3 - y0) + 1.5 * (y1 - y2)
  ((c3 * t + c2) * t + c1) * t + c0

func sampleRetardedSegment(track: openArray[RetardedPassSample], loIdx, hiIdx: int,
                           tSec: float64): tuple[distM, pan: float64] {.inline.} =
  if loIdx >= hiIdx or tSec <= track[loIdx].timeSec:
    return (max(0.5, track[loIdx].distanceM), clamp(track[loIdx].pan, -1.0, 1.0))
  if tSec >= track[hiIdx].timeSec:
    return (max(0.5, track[hiIdx].distanceM), clamp(track[hiIdx].pan, -1.0, 1.0))
  var lo = loIdx
  var hi = hiIdx
  while hi - lo > 1:
    let mid = (lo + hi) shr 1
    if track[mid].timeSec <= tSec:
      lo = mid
    else:
      hi = mid
  let a = track[lo]
  let b = track[hi]
  let dt = max(1e-6, b.timeSec - a.timeSec)
  let u = clamp((tSec - a.timeSec) / dt, 0.0, 1.0)
  (max(0.5, a.distanceM + u * (b.distanceM - a.distanceM)),
   clamp(a.pan + u * (b.pan - a.pan), -1.0, 1.0))

func renderRetardedPassCore(mono: openArray[float64], sampleRate: int,
                            track: openArray[RetardedPassSample],
                            refDistM, distOffsetM, micHeightM, sourceHeightM,
                            groundReflection, cutJumpDistM, cutFadeMs: float64): StereoPcm =
  let srInt = if sampleRate > 0: sampleRate else: 48000
  let sr = float64(srInt)
  let n = mono.len
  result = StereoPcm(sampleRate: srInt, left: newSeq[float64](n), right: newSeq[float64](n))
  if n == 0:
    return
  if track.len == 0:
    let cGain = cos(PI / 4.0)
    for i in 0 ..< n:
      result.left[i] = mono[i] * cGain
      result.right[i] = mono[i] * cGain
    return

  # Partition track into continuous camera segments separated at abrupt camera-cut jumps
  # (`|delta d| > cutJumpDistM` over a short step or non-physical jump velocity).
  type SegBounds = tuple[loIdx, hiIdx: int, startTime: float64]
  var segs: seq[SegBounds] = @[]
  var curLo = 0
  let jumpThresh = max(0.25, cutJumpDistM)
  for k in 0 ..< track.len - 1:
    let dtSeg = max(0.0, track[k + 1].timeSec - track[k].timeSec)
    let ddSeg = abs(track[k + 1].distanceM - track[k].distanceM)
    let isCut = (ddSeg > jumpThresh) and (dtSeg <= 0.06 or (ddSeg / max(dtSeg, 1e-6)) > 120.0)
    if isCut:
      segs.add (loIdx: curLo, hiIdx: k, startTime: track[curLo].timeSec)
      curLo = k + 1
  segs.add (loIdx: curLo, hiIdx: track.high, startTime: track[curLo].timeSec)

  let dhDirect = micHeightM - sourceHeightM
  let dhRefl = micHeightM + sourceHeightM
  let gRefl = clamp(groundReflection, 0.0, 0.75)
  let dStart = max(0.5, track[0].distanceM)
  let t0Delay = dStart / AirSoundSpeedMs
  let nFade = max(8, int(round(clamp(cutFadeMs, 1.0, 60.0) * sr / 1000.0)))

  var segIdx = 0
  var lpState = 0.0
  var lastD = dStart
  var lastPan = clamp(track[0].pan, -1.0, 1.0)

  # Outgoing crossfade read-head state (prevents clicks and artificial pitch zips at camera cuts)
  var fadeActive = false
  var fadePos = 0
  var oldD = dStart
  var oldPan = lastPan
  var oldLpState = 0.0

  for i in 0 ..< n:
    let t = float64(i) / sr
    if segIdx + 1 < segs.len and t >= segs[segIdx + 1].startTime:
      oldD = lastD
      oldPan = lastPan
      oldLpState = lpState
      fadeActive = true
      fadePos = 0
      while segIdx + 1 < segs.len and t >= segs[segIdx + 1].startTime:
        inc segIdx
      # Warm-start incoming air-absorption filter on the new camera segment
      let (dInit, _) = sampleRetardedSegment(track, segs[segIdx].loIdx, segs[segIdx].hiIdx, t)
      let rH0 = max(0.0, dInit * dInit - dhDirect * dhDirect)
      let dRefl0 = sqrt(rH0 + dhRefl * dhRefl)
      let sDir0 = sampleHermiteMono(mono, (t + t0Delay - dInit / AirSoundSpeedMs) * sr)
      let sRefl0 = sampleHermiteMono(mono, (t + t0Delay - dRefl0 / AirSoundSpeedMs) * sr)
      lpState = sDir0 + gRefl * sRefl0

    let seg = segs[segIdx]
    let (dCur, panCur) = sampleRetardedSegment(track, seg.loIdx, seg.hiIdx, t)
    lastD = dCur
    lastPan = panCur

    let rHorizSq = max(0.0, dCur * dCur - dhDirect * dhDirect)
    let dRefl = sqrt(rHorizSq + dhRefl * dhRefl)
    let tEmitDir = t + t0Delay - dCur / AirSoundSpeedMs
    let tEmitRefl = t + t0Delay - dRefl / AirSoundSpeedMs
    let sDir = sampleHermiteMono(mono, tEmitDir * sr)
    let sRefl = sampleHermiteMono(mono, tEmitRefl * sr)
    let rawNew = sDir + gRefl * sRefl

    let fcAir = clamp(16000.0 * exp(-dCur / 95.0) + 1400.0, 1400.0, 17500.0)
    let alpha = 1.0 - exp(-TwoPi * fcAir / sr)
    lpState += alpha * (rawNew - lpState)

    let attenNew = refDistM / (distOffsetM + dCur)
    let sigNew = lpState * attenNew
    let angNew = (panCur + 1.0) * (PI / 4.0)
    var outL = sigNew * cos(angNew)
    var outR = sigNew * sin(angNew)

    if fadeActive:
      let rOldSq = max(0.0, oldD * oldD - dhDirect * dhDirect)
      let dOldRefl = sqrt(rOldSq + dhRefl * dhRefl)
      let sOldDir = sampleHermiteMono(mono, (t + t0Delay - oldD / AirSoundSpeedMs) * sr)
      let sOldRefl = sampleHermiteMono(mono, (t + t0Delay - dOldRefl / AirSoundSpeedMs) * sr)
      let rawOld = sOldDir + gRefl * sOldRefl
      let fcOld = clamp(16000.0 * exp(-oldD / 95.0) + 1400.0, 1400.0, 17500.0)
      let alphaOld = 1.0 - exp(-TwoPi * fcOld / sr)
      oldLpState += alphaOld * (rawOld - oldLpState)
      let attenOld = refDistM / (distOffsetM + oldD)
      let sigOld = oldLpState * attenOld
      let angOld = (oldPan + 1.0) * (PI / 4.0)
      let oldL = sigOld * cos(angOld)
      let oldR = sigOld * sin(angOld)

      let w = 0.5 * (1.0 - cos(PI * float64(fadePos) / float64(nFade)))
      outL = oldL * (1.0 - w) + outL * w
      outR = oldR * (1.0 - w) + outR * w
      inc fadePos
      if fadePos >= nFade:
        fadeActive = false

    result.left[i] = outL
    result.right[i] = outR

func renderRetardedPass*(src: StereoPcm, sampleRate: int,
                         track: openArray[RetardedPassSample],
                         refDistM: float64 = 10.0,
                         distOffsetM: float64 = 4.0,
                         micHeightM: float64 = 1.5,
                         sourceHeightM: float64 = 0.55,
                         groundReflection: float64 = 0.32,
                         cutJumpDistM: float64 = 1.5,
                         cutFadeMs: float64 = 8.0): StereoPcm =
  ## Generalized physical Doppler propagation (`t - d(t)/343.0`) + 2-path ground reflection
  ## comb filter + click-free raised-cosine crossfade across abrupt camera-cut distance jumps.
  let n = src.left.len
  var mono = newSeq[float64](n)
  if src.right.len == n:
    for i in 0 ..< n:
      mono[i] = 0.5 * (src.left[i] + src.right[i])
  else:
    for i in 0 ..< n:
      mono[i] = src.left[i]
  let sr = if sampleRate > 0: sampleRate else: src.sampleRate
  renderRetardedPassCore(mono, sr, track, refDistM, distOffsetM, micHeightM, sourceHeightM,
                         groundReflection, cutJumpDistM, cutFadeMs)

func renderRetardedPass*(src: StereoPcm,
                         track: openArray[RetardedPassSample],
                         refDistM: float64 = 10.0,
                         distOffsetM: float64 = 4.0,
                         micHeightM: float64 = 1.5,
                         sourceHeightM: float64 = 0.55,
                         groundReflection: float64 = 0.32,
                         cutJumpDistM: float64 = 1.5,
                         cutFadeMs: float64 = 8.0): StereoPcm =
  ## Convenience overload using `src.sampleRate`.
  renderRetardedPass(src, src.sampleRate, track, refDistM, distOffsetM, micHeightM, sourceHeightM,
                     groundReflection, cutJumpDistM, cutFadeMs)

func renderRetardedPass*(srcMono: openArray[float64], sampleRate: int,
                         track: openArray[RetardedPassSample],
                         refDistM: float64 = 10.0,
                         distOffsetM: float64 = 4.0,
                         micHeightM: float64 = 1.5,
                         sourceHeightM: float64 = 0.55,
                         groundReflection: float64 = 0.32,
                         cutJumpDistM: float64 = 1.5,
                         cutFadeMs: float64 = 8.0): StereoPcm =
  ## Convenience overload for mono source buffers.
  renderRetardedPassCore(srcMono, sampleRate, track, refDistM, distOffsetM, micHeightM, sourceHeightM,
                         groundReflection, cutJumpDistM, cutFadeMs)

func applyEdgeFades*(pcm: var StereoPcm, fadeInMs: float64 = 25.0, fadeOutMs: float64 = 90.0) =
  ## Smooth raised-cosine boundary fades preventing any non-zero edge click.
  let n = pcm.left.len
  let sr = float64(pcm.sampleRate)
  let nIn = min(n div 3, int(round(sr * fadeInMs / 1000.0)))
  let nOut = min(n div 3, int(round(sr * fadeOutMs / 1000.0)))
  for i in 0 ..< nIn:
    let g = 0.5 * (1.0 - cos(PI * float64(i) / float64(max(1, nIn))))
    pcm.left[i] *= g
    pcm.right[i] *= g
  for i in 0 ..< nOut:
    let g = 0.5 * (1.0 - cos(PI * float64(i) / float64(max(1, nOut))))
    let idx = n - 1 - i
    pcm.left[idx] *= g
    pcm.right[idx] *= g

func normalizePeak*(pcm: var StereoPcm, targetPeak: float64 = 0.84) =
  ## Normalizes stereo PCM cleanly by one constant linear gain (zero dynamic pumping).
  var mx = 1e-12
  for i in 0 ..< pcm.left.len:
    let a = abs(pcm.left[i])
    let b = abs(pcm.right[i])
    if a > mx: mx = a
    if b > mx: mx = b
  let g = targetPeak / mx
  for i in 0 ..< pcm.left.len:
    pcm.left[i] *= g
    pcm.right[i] *= g

# --- Performance Choreography Builders (Plain-Proc Path) ---

func appendSegment*(perf: var DrivePerformance, tEnd, rpmEnd, throttleEnd: float64,
                    gear: int, ignitionCut: bool = false, shiftBark: bool = false) =
  perf.frames.add DriveFrame(
    timeSec: tEnd, rpm: rpmEnd, throttle: throttleEnd, gear: gear,
    ignitionCut: ignitionCut, shiftBark: shiftBark
  )
  if tEnd > perf.durationSec:
    perf.durationSec = tEnd

func addThrottleBlip*(perf: var DrivePerformance, tStart, baseRpm, peakRpm, riseSec, fallSec: float64,
                      gear: int = 0) =
  ## Adds an ultra-sharp flywheel-less racing throttle blip (explosive rise + overrun crackle fall).
  perf.appendSegment(tStart, baseRpm, 0.08, gear, false, false)
  perf.appendSegment(tStart + riseSec * 0.18, baseRpm + (peakRpm - baseRpm) * 0.32, 0.98, gear, false, false)
  perf.appendSegment(tStart + riseSec, peakRpm, 1.00, gear, false, false)
  perf.appendSegment(tStart + riseSec + 0.016, peakRpm * 0.96, 0.04, gear, false, true)
  perf.appendSegment(tStart + riseSec + fallSec * 0.45, baseRpm + (peakRpm - baseRpm) * 0.30, 0.04, gear, false, false)
  perf.appendSegment(tStart + riseSec + fallSec, baseRpm, 0.08, gear, false, false)

func addUpshiftRun*(perf: var DrivePerformance, spec: EngineSpec, tStart, startRpm, shiftRpm: float64,
                    startGear, endGear: int, gearHoldSecs: seq[float64], curveSteps: int = 8) =
  ## Builds a realistic full-throttle acceleration sweep with non-linear aero-drag torque curves,
  ## wide-open-throttle ignition-cut shifts (`32-45ms`), collector re-ignition bark,
  ## and crisp dog-ring engagement settle!
  var t = tStart
  var curRpm = startRpm
  let cutSec = clamp(spec.upshiftCutMs / 1000.0, 0.018, 0.065)
  let nSteps = max(2, curveSteps)
  for g in startGear .. endGear:
    let idx = g - startGear
    let hold = if idx < gearHoldSecs.len: gearHoldSecs[idx] else: 1.4
    # Non-linear acceleration curve: stronger pull in lower half, aero-drag taper toward redline
    let expPow = 0.80 + 0.03 * float64(g - 1)
    for s in 0 .. nSteps:
      let u = float64(s) / float64(nSteps)
      let rpmU = curRpm + (shiftRpm - curRpm) * pow(u, expPow)
      perf.appendSegment(t + hold * u, rpmU, 1.0, g, false, false)
    t += hold
    if g < endGear:
      let rCur = spec.gearRatios[clamp(g - 1, 0, spec.gearRatios.high)]
      let rNxt = spec.gearRatios[clamp(g, 0, spec.gearRatios.high)]
      let nextRpm = clamp(shiftRpm * (rNxt / max(0.2, rCur)), spec.idleRpm * 1.8, shiftRpm * 0.95)
      # WOT ignition cut (throttle stays 1.0 so intake butterflies stay open!) + fast inertial RPM snap
      perf.appendSegment(t + 0.002, shiftRpm, 1.0, g, true, false)
      perf.appendSegment(t + cutSec * 0.60, shiftRpm - (shiftRpm - nextRpm) * 0.78, 1.0, g + 1, true, false)
      t += cutSec
      # Spark restoration -> collector unburnt-fuel CRACK/BARK + tiny 14ms driveline lash settle!
      perf.appendSegment(t, nextRpm * 0.992, 1.0, g + 1, false, true)
      t += 0.014
      perf.appendSegment(t, nextRpm, 1.0, g + 1, false, false)
      curRpm = nextRpm

func addDownshiftBrake*(perf: var DrivePerformance, spec: EngineSpec, tStart, entryRpm: float64,
                        fromGear, toGear: int, stepSec: float64 = 0.24, blipSec: float64 = 0.042) =
  ## Builds a violent 5G braking-zone downshift cascade: under hard braking, every downshift
  ## rev-match fires a 38-45ms vertical ECU throttle stab snapping RPM right back up into the
  ## screaming 16.5k-18.3k powerband (`BAP! BAP! BAP! BAP! BAP!`), separated by hollow,
  ## high-RPM engine-braking overrun rasp & exhaust crackle!
  var t = tStart
  var curRpm = entryRpm
  let totalShifts = max(1, fromGear - toGear)
  perf.appendSegment(t, curRpm, 0.03, fromGear, false, true)
  var shiftIdx = 0
  for g in countdown(fromGear, toGear + 1):
    let rCur = spec.gearRatios[clamp(g - 1, 0, spec.gearRatios.high)]
    let rLow = spec.gearRatios[clamp(g - 2, 0, spec.gearRatios.high)]
    let ratioJump = clamp(rLow / max(0.2, rCur), 1.08, 1.45)
    # Real 5G braking target: keep upper downshifts howling near redline, taper slightly into apex gear
    let progress = float64(shiftIdx) / float64(totalShifts)
    inc shiftIdx
    let targetMatch = clamp(spec.redlineRpm * (0.945 - 0.085 * progress), spec.idleRpm * 2.4, spec.redlineRpm * 0.96)
    let brakeDrop = clamp(targetMatch / ratioJump, spec.idleRpm * 1.9, curRpm * 0.92)
    # Rapid braking deceleration in current gear before paddle pull
    let decelDur = max(0.08, stepSec - blipSec - 0.018)
    t += decelDur * 0.55
    perf.appendSegment(t, curRpm - (curRpm - brakeDrop) * 0.62, 0.03, g, false, false)
    t += decelDur * 0.45
    perf.appendSegment(t, brakeDrop, 0.03, g, false, false)
    # Explosive ECU butterfly snap (6ms open -> 38-45ms vertical RPM stab -> crisp snap-shut bark!)
    t += 0.006
    perf.appendSegment(t, brakeDrop + (targetMatch - brakeDrop) * 0.40, 1.00, g - 1, false, false)
    t += blipSec
    perf.appendSegment(t, targetMatch, 1.00, g - 1, false, false)
    t += 0.012
    perf.appendSegment(t, targetMatch * 0.965, 0.03, g - 1, false, true)
    curRpm = targetMatch * 0.965
  t += stepSec * 0.95
  perf.appendSegment(t, max(spec.idleRpm * 2.5, curRpm * 0.74), 0.04, toGear, false, false)

# --- Compile-Time Nim Metaprogramming Macros ---

macro defineEngine*(engineIdent: untyped, body: untyped): untyped =
  ## Compile-time validated declarative engine acoustic architecture DSL.
  var obj = newNimNode(nnkObjConstr)
  obj.add ident("EngineSpec")
  var hasName, hasSoundSpd, hasRefl, hasDamp, hasSteepen, hasBalL, hasBalR, hasDelay = false
  var hasIn1, hasIn2, hasInLvl, hasTurb, hasGear, hasTooth, hasPop, hasBark, hasBrake, hasDisp, hasBlow, hasCut, hasExhaustHp = false
  var formantNodes: seq[NimNode] = @[]

  for stmt in body:
    if stmt.kind == nnkAsgn and stmt.len == 2:
      let k = stmt[0].strVal
      if k == "name": hasName = true
      elif k == "exhaustSoundSpeedMs": hasSoundSpd = true
      elif k == "collectorReflection": hasRefl = true
      elif k == "collectorDampHz": hasDamp = true
      elif k == "waveSteepenDrive": hasSteepen = true
      elif k == "bankBalanceL": hasBalL = true
      elif k == "bankBalanceR": hasBalR = true
      elif k == "bankDelayMs": hasDelay = true
      elif k == "intakeFreq1Hz": hasIn1 = true
      elif k == "intakeFreq2Hz": hasIn2 = true
      elif k == "intakeLevel": hasInLvl = true
      elif k == "turbulenceLevel": hasTurb = true
      elif k == "gearboxWhineLevel": hasGear = true
      elif k == "gearboxToothFactor": hasTooth = true
      elif k == "overrunPopLevel": hasPop = true
      elif k == "shiftBarkLevel": hasBark = true
      elif k == "engineBrakeRasp": hasBrake = true
      elif k == "cycleDispersion": hasDisp = true
      elif k == "blowdownWidthDeg": hasBlow = true
      elif k == "upshiftCutMs": hasCut = true
      elif k == "exhaustHighpassHz": hasExhaustHp = true
      obj.add newColonExpr(stmt[0], stmt[1])
    elif stmt.kind == nnkCall and stmt.len == 4 and stmt[0].strVal == "formant":
      let fHz = stmt[1]
      let qv = stmt[2]
      let gDb = stmt[3]
      formantNodes.add quote do:
        FormantBand(freqHz: `fHz`, q: `qv`, gainDb: `gDb`)
    else:
      error("defineEngine expects `field = value` or `formant(freqHz, q, gainDb)`", stmt)

  if not hasName: obj.add newColonExpr(ident("name"), newLit(engineIdent.strVal))
  if not hasSoundSpd: obj.add newColonExpr(ident("exhaustSoundSpeedMs"), newLit(640.0))
  if not hasRefl: obj.add newColonExpr(ident("collectorReflection"), newLit(0.36))
  if not hasDamp: obj.add newColonExpr(ident("collectorDampHz"), newLit(4400.0))
  if not hasSteepen: obj.add newColonExpr(ident("waveSteepenDrive"), newLit(1.85))
  if not hasBalL: obj.add newColonExpr(ident("bankBalanceL"), newLit(1.0))
  if not hasBalR: obj.add newColonExpr(ident("bankBalanceR"), newLit(0.62))
  if not hasDelay: obj.add newColonExpr(ident("bankDelayMs"), newLit(0.28))
  if not hasIn1: obj.add newColonExpr(ident("intakeFreq1Hz"), newLit(1050.0))
  if not hasIn2: obj.add newColonExpr(ident("intakeFreq2Hz"), newLit(2150.0))
  if not hasInLvl: obj.add newColonExpr(ident("intakeLevel"), newLit(0.28))
  if not hasTurb: obj.add newColonExpr(ident("turbulenceLevel"), newLit(0.24))
  if not hasGear: obj.add newColonExpr(ident("gearboxWhineLevel"), newLit(0.055))
  if not hasTooth: obj.add newColonExpr(ident("gearboxToothFactor"), newLit(22.0))
  if not hasPop: obj.add newColonExpr(ident("overrunPopLevel"), newLit(0.28))
  if not hasBark: obj.add newColonExpr(ident("shiftBarkLevel"), newLit(0.75))
  if not hasBrake: obj.add newColonExpr(ident("engineBrakeRasp"), newLit(0.85))
  if not hasDisp: obj.add newColonExpr(ident("cycleDispersion"), newLit(0.08))
  if not hasBlow: obj.add newColonExpr(ident("blowdownWidthDeg"), newLit(26.0))
  if not hasCut: obj.add newColonExpr(ident("upshiftCutMs"), newLit(28.0))
  if not hasExhaustHp: obj.add newColonExpr(ident("exhaustHighpassHz"), newLit(0.0))

  var fBracket = newNimNode(nnkBracket)
  for fn in formantNodes: fBracket.add fn
  var fSeq = newNimNode(nnkPrefix)
  fSeq.add ident("@")
  fSeq.add fBracket
  obj.add newColonExpr(ident("exhaustFormants"), fSeq)

  result = quote do:
    const `engineIdent`* = block:
      let specVal = `obj`
      doAssert validateEngineSpec(specVal), "Invalid EngineSpec for " & specVal.name
      specVal

macro driveSequence*(seqIdent: untyped, engineSym: untyped, body: untyped): untyped =
  ## Declarative compile-time checked driving choreography DSL.
  ##
  ## Supported commands:
  ##   - `idle durSec, rpm`
  ##   - `blip peakRpm, riseMs, fallMs`
  ##   - `pull startRpm, shiftRpm, startGear, endGear, @[gearSecs...]`
  ##   - `brake fromGear, toGear, stepMs, blipMs`
  ##   - `coast durSec, endRpm`
  let pSym = genSym(nskVar, "perf")
  let tSym = genSym(nskVar, "tCur")
  let rpmSym = genSym(nskVar, "rpmCur")
  let gearSym = genSym(nskVar, "gearCur")
  let seqNameLit = newLit(seqIdent.strVal)
  var stmts = newStmtList()

  for stmt in body:
    if stmt.kind notin {nnkCommand, nnkCall} or stmt.len < 2:
      error("driveSequence expects commands: idle, blip, pull, brake, or coast", stmt)
    let cmd = stmt[0].strVal
    case cmd
    of "idle":
      if stmt.len != 3: error("idle expects: idle durSec, rpm", stmt)
      let durE = stmt[1]
      let rE = stmt[2]
      stmts.add quote do:
        doAssert float64(`durE`) > 0.0, "idle duration must be positive"
        `pSym`.appendSegment(`tSym`, float64(`rE`), 0.08, 0, false, false)
        `tSym` += float64(`durE`)
        `rpmSym` = float64(`rE`)
        `gearSym` = 0
        `pSym`.appendSegment(`tSym`, `rpmSym`, 0.08, 0, false, false)
    of "blip":
      if stmt.len != 4: error("blip expects: blip peakRpm, riseMs, fallMs", stmt)
      let pkE = stmt[1]
      let rMs = stmt[2]
      let fMs = stmt[3]
      stmts.add quote do:
        doAssert float64(`pkE`) <= `engineSym`.redlineRpm, "blip peakRpm exceeds engine redline"
        `pSym`.addThrottleBlip(`tSym` + 0.01, `rpmSym`, float64(`pkE`),
                               float64(`rMs`) / 1000.0, float64(`fMs`) / 1000.0, `gearSym`)
        `tSym` = `pSym`.durationSec + 0.08
    of "pull":
      if stmt.len != 6: error("pull expects: pull startRpm, shiftRpm, startGear, endGear, @[gearSecs...]", stmt)
      let sRpm = stmt[1]
      let shRpm = stmt[2]
      let g0 = stmt[3]
      let g1 = stmt[4]
      let holds = stmt[5]
      stmts.add quote do:
        doAssert int(`g0`) >= 1 and int(`g1`) <= `engineSym`.gearRatios.len and int(`g0`) <= int(`g1`),
          "pull gear range out of bounds for " & `engineSym`.name
        doAssert float64(`shRpm`) <= `engineSym`.redlineRpm, "pull shiftRpm exceeds engine redline"
        `pSym`.addUpshiftRun(`engineSym`, `tSym` + 0.04, float64(`sRpm`), float64(`shRpm`),
                             int(`g0`), int(`g1`), `holds`)
        `tSym` = `pSym`.durationSec
        `rpmSym` = float64(`shRpm`)
        `gearSym` = int(`g1`)
    of "brake":
      if stmt.len != 5: error("brake expects: brake fromGear, toGear, stepMs, blipMs", stmt)
      let fg = stmt[1]
      let tg = stmt[2]
      let stMs = stmt[3]
      let blMs = stmt[4]
      stmts.add quote do:
        doAssert int(`tg`) >= 1 and int(`fg`) <= `engineSym`.gearRatios.len and int(`fg`) > int(`tg`),
          "brake gear cascade invalid for " & `engineSym`.name
        `pSym`.addDownshiftBrake(`engineSym`, `tSym` + 0.03, `rpmSym`, int(`fg`), int(`tg`),
                                 float64(`stMs`) / 1000.0, float64(`blMs`) / 1000.0)
        `tSym` = `pSym`.durationSec
        `rpmSym` = `pSym`.frames[^1].rpm
        `gearSym` = int(`tg`)
    of "coast":
      if stmt.len != 3: error("coast expects: coast durSec, endRpm", stmt)
      let durE = stmt[1]
      let eRpm = stmt[2]
      stmts.add quote do:
        `pSym`.appendSegment(`tSym` + 0.06, `rpmSym` * 0.96, 0.04, `gearSym`, false, true)
        `tSym` += float64(`durE`)
        `rpmSym` = float64(`eRpm`)
        `pSym`.appendSegment(`tSym`, `rpmSym`, 0.04, `gearSym`, false, false)
    else:
      error("Unknown driveSequence command: " & cmd, stmt)

  result = quote do:
    let `seqIdent` = block:
      var `pSym` = DrivePerformance(name: `seqNameLit`)
      var `tSym` = 0.0
      var `rpmSym` = `engineSym`.idleRpm
      var `gearSym` = 0
      `stmts`
      `pSym`
