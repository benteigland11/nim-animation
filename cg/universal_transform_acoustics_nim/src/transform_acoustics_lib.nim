## Physical Acoustics & Procedural Sound Engine for Transforming Mechanisms & Robotics.
##
## Models real machined steel hardware & articulated mechanical transformations at 48 kHz stereo
## (zero musical sine sweeps, zero ringing bells, zero bouncy 808 pitch drops):
##   - Dead-damped 3-stage forged steel latches & deadbolts (`tck-CLUNK-chk` in ~26 ms)
##   - Flat-plateau industrial planetary gearmotors (gritty bearing/tooth-mesh friction + subtle stator buzz)
##   - Hardened-steel ratchet pawls & gear racks (3.5-6.8 kHz steel clicks with natural torque jitter)
##   - Dry steel-on-steel sliding rail & track abrasion (damped stick-slip friction)
##   - High-pressure choked-orifice pneumatic air-brake / hydraulic valve releases
##   - Rigid-body multi-ton steel chassis slam impacts (non-sweeping structural shock, 45-220 Hz)
##   - Pure mechanical-hardware staggered 5-step gear-rack cascade (ascending unfold / descending fold)
##   - Concrete/steel test-bay early-reflection spatial tail & direct `sculpt/rigid` joint-speed bridge

import std/[macros, math]

const
  TwoPi = 2.0 * PI

type
  BiquadMode* = enum
    bmLowpass, bmHighpass, bmBandpass, bmPeaking

  Biquad* = object
    b0, b1, b2, a1, a2: float64
    z1, z2: float64

  MetalScale* = enum
    msSmallPin, msArmorPanel, msHeavyChassis

  MechSpec* = object
    name*: string
    massScale*: float64           ## 0.35 (compact precision pod) .. 2.5 (heavy multi-ton rig)
    metalBrightness*: float64     ## 0.4 .. 1.6 spectral brightness of steel & ratchets
    servoBaseHz*: float64         ## Steady gearmotor shaft/stator fundamental (Hz)
    servoGain*: float64           ## Planetary gearmotor & actuator loudness weight
    ratchetPitchScale*: float64   ## Pitch multiplier for 3.5-6.8 kHz steel pawl clicks
    ratchetGain*: float64         ## Hardened-steel ratchet & cog click loudness weight
    plateGain*: float64           ## Damped steel latch / deadbolt / armor clunk loudness weight
    scrapeGain*: float64          ## Dry steel-on-steel rail slide friction loudness weight
    pneumaticGain*: float64       ## High-pressure pneumatic/hydraulic release loudness weight
    subWeight*: float64           ## Rigid structural chassis impact weight (non-bouncy)
    morphGain*: float64           ## Staggered multi-step mechanical gear cascade weight
    roomWet*: float64             ## Concrete/steel warehouse early-reflection mix (0.0..0.55)
    roomDecay*: float64           ## Reflection tail feedback factor (0.10..0.72)

  MechEventKind* = enum
    meLatch, meServo, meRatchet, meScrape, mePneumatic, meSubLock, meMorph

  MechEvent* = object
    kind*: MechEventKind
    startSec*: float64
    durSec*: float64
    pan*: float64                 ## Stereo azimuth [-1.0 left .. +1.0 right]
    gain*: float64                ## Event amplitude multiplier
    fStartHz*: float64            ## Nominal mechanical frequency / start frequency (Hz)
    fEndHz*: float64              ## End frequency (Hz)
    rateStartHz*: float64         ## Ratchet click cadence start (Hz) or cascade step count
    rateEndHz*: float64           ## Ratchet click cadence end (Hz)
    scale*: MetalScale            ## Physical scale for damped steel latches & plates
    ascending*: bool              ## True = unfold/open cascade, False = fold/close cascade
    withRatchets*: bool           ## Couple steel ratchet clicks onto gearmotor motion
    bounceCount*: int             ## Mechanical seating stages (1 = single pin, 2+ = deadbolt `tck-CLUNK-chk`)

  TransformScore* = object
    name*: string
    events*: seq[MechEvent]
    durationSec*: float64

  JointSample* = object
    timeSec*: float64
    speedRadS*: float64           ## Measured relative hinge angular speed (rad/s)

  JointTrack* = object
    name*: string
    pan*: float64
    scale*: MetalScale
    pitchRatio*: float64          ## Micro-detune per hinge so mirrored gearboxes never phase-lock
    samples*: seq[JointSample]

  StereoPcm* = object
    sampleRate*: int
    left*: seq[float64]
    right*: seq[float64]

  RngState = object
    s: uint64

  DelayLine = object
    buf: seq[float64]
    wIdx: int

# --- Deterministic PRNG & DSP Primitives ---

func initRng(seed: uint64): RngState =
  RngState(s: if seed == 0'u64: 0x9E3779B97F4A7C15'u64 else: seed)

func nextU64(r: var RngState): uint64 {.inline.} =
  var x = r.s
  x = x xor (x shl 13)
  x = x xor (x shr 7)
  x = x xor (x shl 17)
  r.s = x
  x

func nextUnit(r: var RngState): float64 {.inline.} =
  float64(r.nextU64() shr 11) * (1.0 / 9007199254740992.0)

func nextUniform(r: var RngState): float64 {.inline.} =
  2.0 * r.nextUnit() - 1.0

func makeBiquad*(mode: BiquadMode, freqHz, q, gainDb, sr: float64): Biquad =
  let fc = clamp(freqHz, 15.0, sr * 0.45)
  let qSafe = max(0.12, q)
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
    let aAmp = pow(10.0, gainDb / 40.0)
    b0 = 1.0 + alpha * aAmp
    b1 = -2.0 * cw
    b2 = 1.0 - alpha * aAmp
    a0 = 1.0 + alpha / aAmp
    a1 = -2.0 * cw
    a2 = 1.0 - alpha / aAmp
  result = Biquad(
    b0: b0 / a0, b1: b1 / a0, b2: b2 / a0,
    a1: a1 / a0, a2: a2 / a0, z1: 0.0, z2: 0.0
  )

func tick*(bq: var Biquad, x: float64): float64 {.inline.} =
  let y = bq.b0 * x + bq.z1
  bq.z1 = bq.b1 * x - bq.a1 * y + bq.z2
  bq.z2 = bq.b2 * x - bq.a2 * y
  y

func initDelayLine(maxSamples: int): DelayLine =
  DelayLine(buf: newSeq[float64](max(16, maxSamples)), wIdx: 0)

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

func panGains(pan: float64): tuple[l, r: float64] {.inline.} =
  let p = clamp(pan, -1.0, 1.0)
  let ang = (p + 1.0) * (PI / 4.0)
  (cos(ang), sin(ang))

func smoothEnv(u, attackFrac, releaseFrac: float64): float64 {.inline.} =
  if u <= 0.0 or u >= 1.0:
    return 0.0
  var g = 1.0
  if attackFrac > 0.0 and u < attackFrac:
    g = 0.5 * (1.0 - cos(PI * u / attackFrac))
  if releaseFrac > 0.0 and u > (1.0 - releaseFrac):
    let r = (1.0 - u) / releaseFrac
    g *= 0.5 * (1.0 - cos(PI * r))
  g

# --- Validation & Physical Invariants ---

func validateMechSpec*(spec: MechSpec): bool =
  ## Compile-time & runtime physical invariant validation for a mechanism acoustic spec.
  if spec.massScale < 0.20 or spec.massScale > 4.0:
    return false
  if spec.metalBrightness < 0.25 or spec.metalBrightness > 2.5:
    return false
  if spec.servoBaseHz < 40.0 or spec.servoBaseHz > 2400.0:
    return false
  if spec.ratchetPitchScale < 0.35 or spec.ratchetPitchScale > 2.5:
    return false
  if spec.roomWet < 0.0 or spec.roomWet > 0.70:
    return false
  if spec.roomDecay < 0.05 or spec.roomDecay > 0.85:
    return false
  true

# --- Core Real-Hardware Physical Synthesis Renderers ---

func addDampedSteelHit(pcm: var StereoPcm, spec: MechSpec, startSec: float64,
                       fBaseHz, decaySec, bodyLowHz, pan, gain: float64, seed: uint64) =
  ## Single dead-damped rigid steel-on-steel impact (heavy deadbolt / car door / iron block):
  ## physical half-sine contact force impulse exciting tightly damped steel-housing resonators
  ## (14-58 ms decay) + brief 1.5 ms steel-contact snap. Zero hiss, zero bell sustain, zero boing!
  let sr = float64(pcm.sampleRate)
  let iStart = max(0, int(round(startSec * sr)))
  let durSec = clamp(decaySec * 5.0 + 0.04, 0.05, 0.36)
  let nSamp = min(pcm.left.len - iStart, int(round(durSec * sr)))
  if nSamp <= 0:
    return
  var rng = initRng(seed)
  let (gL, gR) = panGains(pan)

  # Five tightly damped solid-steel block modes (Q = 4.5..7.5 -> solid iron CLUNK, not musical chime!)
  const Ratios = [1.00, 1.53, 2.38, 3.71, 5.42]
  const Weights = [1.00, 0.78, 0.58, 0.42, 0.28]
  var modes: array[5, Biquad]
  for m in 0 ..< 5:
    let det = 1.0 + 0.03 * rng.nextUniform()
    let fc = clamp(fBaseHz * Ratios[m] * det * spec.metalBrightness, 85.0, sr * 0.40)
    modes[m] = makeBiquad(bmBandpass, fc, 4.8 + 0.7 * float64(m), 0.0, sr)

  var bodyLo = makeBiquad(bmBandpass, clamp(bodyLowHz, 55.0, 320.0), 2.1, 0.0, sr)
  var snapHi = makeBiquad(bmBandpass, clamp(3800.0 * spec.metalBrightness, 1800.0, 9200.0), 1.6, 0.0, sr)

  let pulseSamp = max(8, int(round(clamp(0.0007 * sqrt(spec.massScale), 0.0004, 0.0022) * sr)))
  var snapEnv = 1.0
  let snapDec = exp(-1.0 / (0.0014 * sr))
  var tailEnv = 1.0
  let tailDec = exp(-1.0 / (max(0.010, decaySec) * sr))

  for i in 0 ..< nSamp:
    # Physical steel-on-steel Hertzian contact force pulse (clean impulsive knock, not white noise!)
    let contactForce = if i < pulseSamp:
      sin(PI * float64(i) / float64(pulseSamp)) * 2.8
    else:
      0.0
    let microGrit = rng.nextUniform() * snapEnv * 0.55
    let exc = contactForce + microGrit
    snapEnv *= snapDec

    var steel = 0.0
    for m in 0 ..< 5:
      steel += modes[m].tick(exc) * Weights[m] * 1.9
    let thud = bodyLo.tick(contactForce * 1.75 + microGrit * 0.35) * 2.4
    let snap = snapHi.tick(contactForce * 1.05 + microGrit * 2.10) * 1.45

    let sig = tanh((steel * 0.44 + thud * 0.48 + snap * 0.34) * 1.55) * tailEnv * gain * 0.62
    tailEnv *= tailDec
    pcm.left[iStart + i] += sig * gL
    pcm.right[iStart + i] += sig * gR

func addModalPlate*(pcm: var StereoPcm, spec: MechSpec, startSec: float64,
                    scale: MetalScale, pan: float64 = 0.0, gain: float64 = 1.0,
                    baseFreqOverrideHz: float64 = 0.0, bounceCount: int = 2,
                    seed: uint64 = 101'u64) =
  ## Synthesizes a dead-damped multi-stage forged steel latch / deadbolt / armor clunk
  ## (`tck-CLUNK-chk` in ~24 ms for bounceCount >= 2): solid iron mass with zero bell ring.
  var rng = initRng(seed)
  let massInv = 1.0 / pow(spec.massScale, 0.36)
  let fMain = if baseFreqOverrideHz > 20.0: baseFreqOverrideHz
              else: (case scale
                of msSmallPin: 1850.0 * massInv
                of msArmorPanel: 520.0 * massInv
                of msHeavyChassis: 260.0 * massInv)
  let decMain = case scale
    of msSmallPin: 0.014 * sqrt(spec.massScale)
    of msArmorPanel: 0.032 * sqrt(spec.massScale)
    of msHeavyChassis: 0.056 * sqrt(spec.massScale)
  let bodyLo = case scale
    of msSmallPin: 320.0 * massInv
    of msArmorPanel: 165.0 * massInv
    of msHeavyChassis: 92.0 * massInv

  let nStages = clamp(bounceCount, 1, 4)
  if nStages >= 2:
    # Stage 1 (t = 0): crisp striker-pin contact (`tck`)
    addDampedSteelHit(pcm, spec, startSec, fMain * 2.2, 0.008, bodyLo * 1.8,
                      pan, gain * spec.plateGain * 0.62, seed xor 0x1111'u64)
    # Stage 2 (t = +8ms): heavy rigid steel stop slam (`CLUNK`)
    let dt2 = (0.007 + 0.003 * rng.nextUnit()) * sqrt(spec.massScale)
    addDampedSteelHit(pcm, spec, startSec + dt2, fMain, decMain, bodyLo,
                      pan, gain * spec.plateGain * 1.05, seed xor 0x2222'u64)
    # Stage 3 (t = +20ms): spring-loaded locking pawl snap home (`chk!`)
    let dt3 = dt2 + (0.011 + 0.005 * rng.nextUnit()) * sqrt(spec.massScale)
    addDampedSteelHit(pcm, spec, startSec + dt3, clamp(fMain * 2.8, 1400.0, 4800.0), 0.010,
                      clamp(bodyLo * 2.1, 180.0, 420.0), pan, gain * spec.plateGain * 0.72,
                      seed xor 0x3333'u64)
    if nStages >= 3:
      let dt4 = dt3 + 0.014 * sqrt(spec.massScale)
      addDampedSteelHit(pcm, spec, startSec + dt4, fMain * 1.9, 0.009, bodyLo * 1.6,
                        pan, gain * spec.plateGain * 0.40, seed xor 0x4444'u64)
  else:
    addDampedSteelHit(pcm, spec, startSec, fMain, decMain, bodyLo,
                      pan, gain * spec.plateGain, seed)

func addRatchetBurst*(pcm: var StereoPcm, spec: MechSpec, startSec, durSec: float64,
                      rateStartHz: float64 = 32.0, rateEndHz: float64 = 68.0,
                      pan: float64 = 0.0, gain: float64 = 1.0, seed: uint64 = 202'u64) =
  ## Synthesizes a dry, dead-damped hardened-steel industrial ratchet / gear-rack click burst
  ## (calibrated to real 3.5-6.8 kHz steel pawl spectra + solid steel housing knock, natural torque jitter).
  let sr = float64(pcm.sampleRate)
  let iStart = max(0, int(round(startSec * sr)))
  let nSamp = min(pcm.left.len - iStart, int(round(max(0.02, durSec) * sr)))
  if nSamp <= 0:
    return
  var rng = initRng(seed)
  let (gL, gR) = panGains(pan)
  let pScale = spec.ratchetPitchScale * spec.metalBrightness / pow(spec.massScale, 0.22)

  # Hardened steel pawl click resonators driven by sharp physical pawl impulses (zero hiss!)
  var pawl1 = makeBiquad(bmBandpass, clamp(3550.0 * pScale, 1200.0, 10500.0), 6.2, 0.0, sr)
  var pawl2 = makeBiquad(bmBandpass, clamp(5850.0 * pScale, 1800.0, 13000.0), 6.8, 0.0, sr)
  var housing = makeBiquad(bmBandpass, clamp(860.0 * pScale, 260.0, 2600.0), 3.4, 0.0, sr)
  var body = makeBiquad(bmBandpass, clamp(340.0 * pScale, 140.0, 950.0), 2.5, 0.0, sr)

  var toothPhase = 0.0
  var nextThresh = 1.0
  var pulseRem = 0
  var pulseAmp = 0.0
  let pulseLen = max(4, int(round(0.00038 * sr)))

  for i in 0 ..< nSamp:
    let u = float64(i) / float64(max(1, nSamp - 1))
    let env = smoothEnv(u, 0.05, 0.10)
    let curRate = max(6.0, rateStartHz + (rateEndHz - rateStartHz) * u)
    toothPhase += curRate / sr
    if toothPhase >= nextThresh:
      toothPhase -= nextThresh
      nextThresh = 0.88 + 0.24 * rng.nextUnit()
      pulseRem = pulseLen
      pulseAmp = 0.72 + 0.38 * rng.nextUnit()
    var exc = 0.0
    if pulseRem > 0:
      let pPos = float64(pulseLen - pulseRem) / float64(pulseLen)
      exc = (sin(PI * pPos) * 2.4 + rng.nextUniform() * 0.45) * pulseAmp
      dec pulseRem
    let click = pawl1.tick(exc) * 2.25 + pawl2.tick(exc) * 2.15 + housing.tick(exc) * 1.85 + body.tick(exc) * 1.20
    let sig = tanh(click * 1.35) * env * gain * spec.ratchetGain * 0.58
    pcm.left[iStart + i] += sig * gL
    pcm.right[iStart + i] += sig * gR

func addServoSweep*(pcm: var StereoPcm, spec: MechSpec, startSec, durSec: float64,
                    fStartHz, fEndHz: float64, pan: float64 = 0.0, gain: float64 = 1.0,
                    withRatchets: bool = true, seed: uint64 = 303'u64) =
  ## Synthesizes a REAL industrial planetary gearmotor / linear actuator (NO bouncy slide-whistle
  ## sine arcs!): fast 28ms spin-up to a steady mechanical plateau dominated by gritty bearing
  ## friction + gear-tooth mesh pulse modulation + subtle stator buzz + crisp electromagnetic brake stop.
  let sr = float64(pcm.sampleRate)
  let iStart = max(0, int(round(startSec * sr)))
  let nSamp = min(pcm.left.len - iStart, int(round(max(0.03, durSec) * sr)))
  if nSamp <= 0:
    return
  var rng = initRng(seed)
  let (gL, gR) = panGains(pan)
  let detune = 0.96 + 0.08 * rng.nextUnit()
  let nominalHz = clamp(0.5 * (fStartHz + fEndHz) * detune, 65.0, 1400.0)
  # Subtle realistic load-sag pitch drift (±8% max, NEVER a giant cartoon pitch arch!)
  let driftSpan = clamp((fEndHz - fStartHz) * 0.14, -nominalHz * 0.16, nominalHz * 0.16)

  var caseLo = makeBiquad(bmBandpass, clamp(nominalHz * 1.15, 130.0, 750.0), 2.2, 0.0, sr)
  var caseMid = makeBiquad(bmBandpass, clamp(nominalHz * 3.10, 360.0, 2100.0), 2.5, 0.0, sr)
  var toothHi = makeBiquad(bmBandpass, clamp(2850.0 * spec.metalBrightness, 1400.0, 6200.0), 2.0, 0.0, sr)
  var gearLp = makeBiquad(bmLowpass, clamp(4800.0 * spec.metalBrightness, 2200.0, 7500.0), 0.7, 0.0, sr)

  var toothPh = rng.nextUnit()
  var toothNext = 1.0
  var toothAmp = 1.0
  var commPh = rng.nextUnit()
  let spinUpSamp = max(1.0, min(float64(nSamp) * 0.25, sr * 0.026))
  let brakeSamp = max(1.0, min(float64(nSamp) * 0.25, sr * 0.022))

  for i in 0 ..< nSamp:
    let u = float64(i) / float64(max(1, nSamp - 1))
    # Real industrial gearmotor: fast 26ms spin-up -> steady plateau -> crisp 22ms electromagnetic brake!
    var vel = 1.0
    if float64(i) < spinUpSamp:
      vel = float64(i) / spinUpSamp
    elif float64(nSamp - 1 - i) < brakeSamp:
      vel = float64(nSamp - 1 - i) / brakeSamp
    let motorFreq = clamp((nominalHz + driftSpan * u) * (0.76 + 0.24 * vel), 55.0, 1200.0)

    # Physical planetary gear-tooth & brush-commutator pulse train with per-tooth mechanical jitter (zero electronic buzz!)
    let toothHz = clamp(motorFreq * 0.42, 32.0, 420.0)
    toothPh += toothHz / sr
    if toothPh >= toothNext:
      toothPh -= toothNext
      toothNext = 0.88 + 0.24 * rng.nextUnit()
      toothAmp = 0.72 + 0.52 * rng.nextUnit()
    commPh += (motorFreq * 1.0) / sr
    if commPh >= 1.0: commPh -= 1.0

    let toothPulse = (exp(-14.0 * toothPh) * 2.2 - 0.16) * toothAmp
    let commBuzz = (2.0 * commPh - 1.0) * 0.36 + sin(TwoPi * commPh) * 0.22
    let bearGrit = rng.nextUniform() * 0.36 * (0.45 + 0.55 * exp(-8.0 * toothPh))
    let rawExc = toothPulse + commBuzz + bearGrit

    let shaped = caseLo.tick(rawExc) * 1.65 + caseMid.tick(rawExc) * 1.55 + toothHi.tick(rawExc) * 0.95
    let sig = tanh(gearLp.tick(shaped) * 1.45) * pow(vel, 0.65) * gain * spec.servoGain * 0.44
    pcm.left[iStart + i] += sig * gL
    pcm.right[iStart + i] += sig * gR

  # Subtle electromagnetic brake-shoe click on motor stop!
  addDampedSteelHit(pcm, spec, startSec + durSec - 0.012, 2400.0, 0.008, 340.0,
                    pan, gain * spec.servoGain * 0.32, seed xor 0xB4A4E'u64)

  if withRatchets:
    let rNom = clamp(nominalHz * 0.16, 22.0, 82.0)
    addRatchetBurst(pcm, spec, startSec + 0.015, max(0.03, durSec - 0.03),
                    rNom * 0.85, rNom * 1.10, pan, gain * 0.58, seed xor 0x55AA33'u64)

func addMetalScrape*(pcm: var StereoPcm, spec: MechSpec, startSec, durSec: float64,
                     fStartHz: float64 = 550.0, fEndHz: float64 = 1250.0,
                     pan: float64 = 0.0, gain: float64 = 1.0, seed: uint64 = 404'u64) =
  ## Synthesizes dry steel-on-steel rail / track sliding friction (damped low-Q metallic grain
  ## + irregular slip-stick micro-catches, zero whistling synth resonance).
  let sr = float64(pcm.sampleRate)
  let iStart = max(0, int(round(startSec * sr)))
  let nSamp = min(pcm.left.len - iStart, int(round(max(0.02, durSec) * sr)))
  if nSamp <= 0:
    return
  var rng = initRng(seed)
  let (gL, gR) = panGains(pan)
  let massInv = 1.0 / pow(spec.massScale, 0.28)

  var bq1 = makeBiquad(bmBandpass, clamp(fStartHz * massInv, 180.0, 2200.0), 4.0, 0.0, sr)
  var bq2 = makeBiquad(bmBandpass, clamp(fStartHz * 1.95 * massInv, 450.0, 4800.0), 4.5, 0.0, sr)
  var railLp = makeBiquad(bmLowpass, clamp(4200.0 * spec.metalBrightness, 1800.0, 6800.0), 0.7, 0.0, sr)
  var slipEnv = 0.5

  for i in 0 ..< nSamp:
    let u = float64(i) / float64(max(1, nSamp - 1))
    let env = smoothEnv(u, 0.08, 0.14)
    if (i and 63) == 0:
      let fc = clamp((fStartHz + (fEndHz - fStartHz) * 0.35 * u) * massInv * spec.metalBrightness, 180.0, 2400.0)
      bq1 = makeBiquad(bmBandpass, fc, 4.0, 0.0, sr)
      bq2 = makeBiquad(bmBandpass, clamp(fc * 1.95, 450.0, 5200.0), 4.5, 0.0, sr)
    if rng.nextUnit() < 0.0040:
      slipEnv = 0.65 + 0.65 * rng.nextUnit()
    slipEnv = 0.22 + (slipEnv - 0.22) * exp(-1.0 / (0.006 * sr))
    let exc = rng.nextUniform() * slipEnv
    let res = railLp.tick(bq1.tick(exc) * 2.1 + bq2.tick(exc) * 1.4)
    let sig = tanh(res * 1.25) * env * gain * spec.scrapeGain * 0.34
    pcm.left[iStart + i] += sig * gL
    pcm.right[iStart + i] += sig * gR

func addPneumaticRelease*(pcm: var StereoPcm, spec: MechSpec, startSec, durSec: float64,
                          pan: float64 = 0.0, gain: float64 = 1.0, seed: uint64 = 505'u64) =
  ## Synthesizes a pressurized 120-PSI air-brake / hydraulic valve release: crisp brass solenoid
  ## clack + choked-orifice dual-band compressed-air blast with realistic pressure drop.
  let sr = float64(pcm.sampleRate)
  let iStart = max(0, int(round(startSec * sr)))
  let nSamp = min(pcm.left.len - iStart, int(round(max(0.03, durSec) * sr)))
  if nSamp <= 0:
    return
  var rng = initRng(seed)
  let (gL, gR) = panGains(pan)

  var nozzleLo = makeBiquad(bmBandpass, 1950.0, 1.3, 0.0, sr)
  var nozzleHi = makeBiquad(bmBandpass, 6600.0, 0.95, 0.0, sr)
  var valveTick = makeBiquad(bmBandpass, 4100.0, 4.2, 0.0, sr)
  var tickEnv = 1.0
  let tickDec = exp(-1.0 / (0.0022 * sr))

  for i in 0 ..< nSamp:
    let u = float64(i) / float64(max(1, nSamp - 1))
    if (i and 63) == 0:
      let fLo = clamp((2150.0 - 750.0 * u) * spec.metalBrightness, 700.0, 4600.0)
      let fHi = clamp((7100.0 - 2200.0 * u) * spec.metalBrightness, 2200.0, 14000.0)
      nozzleLo = makeBiquad(bmBandpass, fLo, 1.3, 0.0, sr)
      nozzleHi = makeBiquad(bmBandpass, fHi, 0.95, 0.0, sr)
    let att = min(1.0, (float64(i) / sr) / 0.003)
    let bleed = exp(-3.1 * u) * (1.0 - pow(u, 4.0))
    let n1 = rng.nextUniform()
    let n2 = rng.nextUniform()
    let air = (nozzleLo.tick(n1) * 1.30 + nozzleHi.tick(n2) * 2.05) * att * bleed
    let vClick = valveTick.tick(rng.nextUniform() * tickEnv) * 2.30
    tickEnv *= tickDec
    let sig = tanh((air + vClick * 0.55) * 1.15) * gain * spec.pneumaticGain * 0.44
    pcm.left[iStart + i] += sig * gL
    pcm.right[iStart + i] += sig * gR

func addSubLock*(pcm: var StereoPcm, spec: MechSpec, startSec: float64,
                 pan: float64 = 0.0, gain: float64 = 1.0, seed: uint64 = 606'u64) =
  ## Synthesizes a SOLID, NON-BOUNCY multi-ton rigid steel chassis slam: tightly damped
  ## non-sweeping low-end structural shock (45-210 Hz, dies in ~55 ms) + steel contact crunch.
  ## Zero 808 sine pitch-drop boing!
  let sr = float64(pcm.sampleRate)
  let iStart = max(0, int(round(startSec * sr)))
  let durSec = clamp(0.22 * sqrt(spec.massScale), 0.12, 0.42)
  let nSamp = min(pcm.left.len - iStart, int(round(durSec * sr)))
  if nSamp <= 0:
    return
  var rng = initRng(seed)
  let (gL, gR) = panGains(pan)
  let massInv = 1.0 / pow(spec.massScale, 0.34)

  # Rigid non-sweeping low-frequency structural shock excited by a solid physical force pulse!
  var subShock = makeBiquad(bmLowpass, clamp(135.0 * massInv, 65.0, 210.0), 0.90, 0.0, sr)
  var frame1 = makeBiquad(bmBandpass, clamp(68.0 * massInv, 40.0, 125.0), 2.4, 0.0, sr)
  var frame2 = makeBiquad(bmBandpass, clamp(136.0 * massInv, 75.0, 240.0), 2.6, 0.0, sr)
  var crunchBp = makeBiquad(bmBandpass, clamp(540.0 * spec.metalBrightness, 260.0, 1600.0), 1.4, 0.0, sr)

  let impactSamp = max(24, int(round(0.0038 * sqrt(spec.massScale) * sr)))
  var crunchEnv = 1.0
  let crunchDec = exp(-1.0 / (0.008 * sr))
  var tailEnv = 1.0
  let tailDec = exp(-1.0 / (0.055 * sqrt(spec.massScale) * sr))

  for i in 0 ..< nSamp:
    # Solid physical mass-impact force pulse (ZERO pitch-drop 808 bounce, ZERO white-noise swoosh!)
    let forcePulse = if i < impactSamp:
      sin(PI * float64(i) / float64(impactSamp)) * 5.2
    else:
      0.0
    let grit = rng.nextUniform() * crunchEnv * 0.85
    crunchEnv *= crunchDec

    let lowCore = subShock.tick(forcePulse * 1.4 + grit * 0.25) * 2.4 +
                  frame1.tick(forcePulse * 1.6) * 2.8 +
                  frame2.tick(forcePulse * 1.3) * 2.0
    let crunch = crunchBp.tick(forcePulse * 0.45 + grit) * 1.15
    let sig = tanh((lowCore * 0.78 + crunch * 0.26) * 1.35) * tailEnv * gain * spec.subWeight * 0.78
    tailEnv *= tailDec
    pcm.left[iStart + i] += sig * gL
    pcm.right[iStart + i] += sig * gR

func addMorphSignature*(pcm: var StereoPcm, spec: MechSpec, startSec, durSec: float64,
                        ascending: bool = true, pulses: int = 5,
                        pan: float64 = 0.0, gain: float64 = 1.0, seed: uint64 = 707'u64) =
  ## Synthesizes a 100% REAL-HARDWARE staggered multi-step mechanical gear-rack cascade
  ## (ascending unfold / descending fold): rapid interlocking steel latch snaps + stepped
  ## high-torque gearbox grind bursts + terminal heavy deadbolt lock — ZERO cartoon FM synth!
  let nPulses = clamp(pulses, 3, 9)
  let stepDur = max(0.055, durSec / float64(nPulses))
  let massInv = 1.0 / pow(spec.massScale, 0.30)

  for p in 0 ..< nPulses:
    let frac = float64(p) / float64(max(1, nPulses - 1))
    let stepPos = if ascending: frac else: (1.0 - frac)
    let tP = startSec + float64(p) * stepDur
    let pPan = clamp(pan + (if (p mod 2 == 0): -0.28 else: 0.28), -0.92, 0.92)
    let pSeed = seed xor (uint64(p + 1) * 0x45D9F3B'u64)
    let isLast = (p == nPulses - 1)

    # Physical stepped steel housing pitch (smaller outer panels vs heavier core chassis!)
    let stepFreq = clamp((360.0 + 1350.0 * stepPos) * massInv, 180.0, 2600.0)
    let gearRate = clamp(32.0 + 54.0 * stepPos, 24.0, 95.0)

    if isLast:
      # Terminal heavy deadbolt lock (`tck-CLUNK-chk!`)
      addModalPlate(pcm, spec, tP, msArmorPanel, pan, gain * spec.morphGain * 1.10,
                    stepFreq * 0.72, 3, pSeed)
      addSubLock(pcm, spec, tP + 0.008, pan, gain * spec.morphGain * 0.55, pSeed xor 0x99'u64)
    else:
      # Crisp steel pawl catch + short gritty high-torque gear-rack burst!
      addDampedSteelHit(pcm, spec, tP, stepFreq, 0.018, clamp(stepFreq * 0.32, 95.0, 340.0),
                        pPan, gain * spec.morphGain * 0.86, pSeed)
      addRatchetBurst(pcm, spec, tP + 0.006, stepDur * 0.78, gearRate, gearRate * 1.12,
                      pPan, gain * spec.morphGain * 0.76, pSeed xor 0x77'u64)
      addMetalScrape(pcm, spec, tP + 0.004, stepDur * 0.72, stepFreq * 0.85, stepFreq * 1.05,
                     pPan, gain * spec.morphGain * 0.52, pSeed xor 0x55'u64)

# --- Spatial Environment Tail & Mastering Helpers ---

func applyMechRoom*(pcm: var StereoPcm, wet: float64 = 0.18, decay: float64 = 0.42) =
  ## Applies a tight concrete/steel test-bay early-reflection tail so rapid hardware transients
  ## sit naturally in physical space without washing out crisp mechanical punch.
  let w = clamp(wet, 0.0, 0.65)
  if w <= 0.001 or pcm.left.len == 0:
    return
  let sr = float64(pcm.sampleRate)
  let fb = clamp(decay, 0.08, 0.74)
  var d1 = initDelayLine(int(sr * 0.025))
  var d2 = initDelayLine(int(sr * 0.040))
  var d3 = initDelayLine(int(sr * 0.055))
  var d4 = initDelayLine(int(sr * 0.075))
  let t1 = sr * 0.0143
  let t2 = sr * 0.0247
  let t3 = sr * 0.0379
  let t4 = sr * 0.0531
  var lpL = makeBiquad(bmLowpass, 5800.0, 0.65, 0.0, sr)
  var lpR = makeBiquad(bmLowpass, 5300.0, 0.65, 0.0, sr)
  var hpL = makeBiquad(bmHighpass, 38.0, 0.707, 0.0, sr)
  var hpR = makeBiquad(bmHighpass, 38.0, 0.707, 0.0, sr)

  for i in 0 ..< pcm.left.len:
    let inL = pcm.left[i]
    let inR = pcm.right[i]
    let m = 0.5 * (inL + inR)
    let r1 = d1.readFrac(t1)
    let r2 = d2.readFrac(t2)
    let r3 = d3.readFrac(t3)
    let r4 = d4.readFrac(t4)
    d1.push(m + fb * r4)
    d2.push(m + fb * r1)
    d3.push(m + fb * r2)
    d4.push(m + fb * r3)
    let tailL = lpL.tick(0.35 * r1 + 0.25 * r2 + 0.25 * r3 + 0.20 * r4)
    let tailR = lpR.tick(0.25 * r1 + 0.35 * r2 + 0.20 * r3 + 0.25 * r4)
    pcm.left[i] = hpL.tick(inL + w * tailL)
    pcm.right[i] = hpR.tick(inR + w * tailR)

func applyEdgeFades*(pcm: var StereoPcm, fadeInMs: float64 = 12.0, fadeOutMs: float64 = 120.0) =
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
  var peak = 0.0
  for i in 0 ..< pcm.left.len:
    let a = max(abs(pcm.left[i]), abs(pcm.right[i]))
    if a > peak: peak = a
  if peak > 1e-9:
    let sc = targetPeak / peak
    for i in 0 ..< pcm.left.len:
      pcm.left[i] *= sc
      pcm.right[i] *= sc

# --- Score & Physics-Driven Synthesizers ---

func addEvent*(score: var TransformScore, ev: MechEvent) =
  score.events.add ev
  let evEnd = ev.startSec + max(0.30, ev.durSec)
  if evEnd > score.durationSec:
    score.durationSec = evEnd

func synthesizeTransform*(spec: MechSpec, score: TransformScore,
                          sampleRate: int = 48000, tailSec: float64 = 0.45,
                          seed: uint64 = 2007'u64): StereoPcm =
  ## Renders a complete multi-layered real-hardware transformation soundscape at 48 kHz stereo.
  doAssert validateMechSpec(spec), "Invalid MechSpec: " & spec.name
  let totalSec = max(0.25, score.durationSec + tailSec)
  let nSamples = int(round(totalSec * float64(sampleRate)))
  result = StereoPcm(
    sampleRate: sampleRate,
    left: newSeq[float64](nSamples),
    right: newSeq[float64](nSamples)
  )

  for idx, ev in score.events:
    let evSeed = seed xor (uint64(idx + 1) * 0x9E3779B97F4A7C15'u64)
    case ev.kind
    of meLatch:
      addModalPlate(result, spec, ev.startSec, ev.scale, ev.pan, ev.gain,
                    ev.fStartHz, ev.bounceCount, evSeed)
    of meServo:
      addServoSweep(result, spec, ev.startSec, ev.durSec, ev.fStartHz, ev.fEndHz,
                    ev.pan, ev.gain, ev.withRatchets, evSeed)
    of meRatchet:
      addRatchetBurst(result, spec, ev.startSec, ev.durSec, ev.rateStartHz, ev.rateEndHz,
                      ev.pan, ev.gain, evSeed)
    of meScrape:
      addMetalScrape(result, spec, ev.startSec, ev.durSec, ev.fStartHz, ev.fEndHz,
                     ev.pan, ev.gain, evSeed)
    of mePneumatic:
      addPneumaticRelease(result, spec, ev.startSec, ev.durSec, ev.pan, ev.gain, evSeed)
    of meSubLock:
      addSubLock(result, spec, ev.startSec, ev.pan, ev.gain, evSeed)
    of meMorph:
      addMorphSignature(result, spec, ev.startSec, ev.durSec, ev.ascending,
                        max(3, int(round(ev.rateStartHz))), ev.pan, ev.gain, evSeed)

  applyMechRoom(result, spec.roomWet, spec.roomDecay)
  applyEdgeFades(result, 10.0, 120.0)

func sampleJointSpeed(samples: seq[JointSample], tSec: float64): float64 {.inline.} =
  if samples.len == 0: return 0.0
  if tSec <= samples[0].timeSec: return samples[0].speedRadS
  if tSec >= samples[^1].timeSec: return samples[^1].speedRadS
  var lo = 0
  var hi = samples.high
  while hi - lo > 1:
    let mid = (lo + hi) shr 1
    if samples[mid].timeSec <= tSec: lo = mid
    else: hi = mid
  let a = samples[lo]
  let b = samples[hi]
  let dt = max(1e-6, b.timeSec - a.timeSec)
  let u = clamp((tSec - a.timeSec) / dt, 0.0, 1.0)
  a.speedRadS + u * (b.speedRadS - a.speedRadS)

func synthesizeFromRigTracks*(spec: MechSpec, tracks: seq[JointTrack],
                              totalSec: float64, sampleRate: int = 48000,
                              speedThreshold: float64 = 0.22,
                              morphOnStages: bool = false,
                              stageScanStepSec: float64 = 0.02,
                              seed: uint64 = 853'u64): StereoPcm =
  ## Physics-driven real-hardware robotics synthesizer: drives steady-pitch planetary gearmotors,
  ## angular-speed coupled hardened-steel ratchet pawls, dry sliding rail friction, crisp start
  ## unlatch pins, and dead-damped 3-stage steel lock-ins + pneumatic valve releases at stops!
  doAssert validateMechSpec(spec), "Invalid MechSpec: " & spec.name
  let sr = float64(sampleRate)
  let nSamples = max(1, int(round(max(0.25, totalSec) * sr)))
  result = StereoPcm(
    sampleRate: sampleRate,
    left: newSeq[float64](nSamples),
    right: newSeq[float64](nSamples)
  )

  for tIdx, tr in tracks:
    var rng = initRng(seed xor (uint64(tIdx + 1) * 0x517CC1B727220A95'u64))
    let (gL, gR) = panGains(tr.pan)
    let ratio = if tr.pitchRatio > 0.1: tr.pitchRatio else: 1.0
    let pScale = spec.ratchetPitchScale * spec.metalBrightness * ratio / pow(spec.massScale, 0.22)
    let motorNominalHz = clamp(spec.servoBaseHz * ratio, 90.0, 1200.0)

    var pawl1 = makeBiquad(bmBandpass, clamp(3550.0 * pScale, 1200.0, 10500.0), 6.2, 0.0, sr)
    var pawl2 = makeBiquad(bmBandpass, clamp(5850.0 * pScale, 1800.0, 13000.0), 6.8, 0.0, sr)
    var housing = makeBiquad(bmBandpass, clamp(860.0 * pScale, 260.0, 2600.0), 3.4, 0.0, sr)
    var body = makeBiquad(bmBandpass, clamp(340.0 * pScale, 140.0, 950.0), 2.5, 0.0, sr)
    var caseLo = makeBiquad(bmBandpass, clamp(motorNominalHz * 1.15, 130.0, 750.0), 2.2, 0.0, sr)
    var caseMid = makeBiquad(bmBandpass, clamp(motorNominalHz * 3.10, 360.0, 2100.0), 2.5, 0.0, sr)
    var toothHi = makeBiquad(bmBandpass, clamp(2850.0 * spec.metalBrightness, 1400.0, 6200.0), 2.0, 0.0, sr)
    var gearLp = makeBiquad(bmLowpass, clamp(4800.0 * spec.metalBrightness, 2200.0, 7500.0), 0.7, 0.0, sr)

    var commPh = rng.nextUnit()
    var toothPh = rng.nextUnit()
    var toothNext = 1.0
    var toothAmp = 1.0
    var clickPhase = 0.0
    var nextThresh = 1.0
    var pulseRem = 0
    var pulseAmp = 0.0
    let pulseLen = max(4, int(round(0.00038 * sr)))
    var speedSmooth = 0.0
    let smoothA = 1.0 - exp(-1.0 / (0.007 * sr))

    var inMotion = false
    var motionStartSec = 0.0
    var peakSpeed = 0.0

    for i in 0 ..< nSamples:
      let tSec = float64(i) / sr
      let rawSpd = max(0.0, sampleJointSpeed(tr.samples, tSec))
      speedSmooth += (rawSpd - speedSmooth) * smoothA

      if not inMotion and speedSmooth > speedThreshold:
        inMotion = true
        motionStartSec = tSec
        peakSpeed = speedSmooth
        # Crisp hardened-steel unlatch pin release when a folded panel breaks free!
        addModalPlate(result, spec, tSec, msSmallPin, tr.pan, 0.85, 0.0, 1,
                      seed + uint64(tIdx * 97 + i))
      elif inMotion:
        if speedSmooth > peakSpeed: peakSpeed = speedSmooth
        if speedSmooth < speedThreshold * 0.45 and (tSec - motionStartSec) > 0.08:
          inMotion = false
          let impactGain = clamp(0.65 + 0.16 * peakSpeed, 0.65, 1.20)
          # Solid 3-stage deadbolt steel lock-in (`tck-CLUNK-chk!`) at physical end-stop!
          addModalPlate(result, spec, tSec, tr.scale, tr.pan, impactGain, 0.0, 2,
                        seed + uint64(tIdx * 131 + i))
          if tr.scale != msSmallPin:
            addPneumaticRelease(result, spec, tSec + 0.010, 0.14, tr.pan, impactGain * 0.36,
                                seed + uint64(tIdx * 173 + i))
          if tr.scale == msHeavyChassis or peakSpeed > 2.4:
            addSubLock(result, spec, tSec + 0.007, tr.pan, impactGain * 0.78,
                       seed + uint64(tIdx * 199 + i))

      let act = clamp((speedSmooth - speedThreshold * 0.25) / 3.2, 0.0, 1.15)
      if act > 0.003:
        let actGain = pow(min(1.0, act), 0.55)
        # Steady flat-plateau industrial gearmotor (impulse-driven planetary gears, zero hiss, zero sine arch!)
        let freq = motorNominalHz * (0.90 + 0.12 * min(1.2, act))
        let toothHz = clamp(freq * 0.42 * (0.70 + 0.30 * min(1.2, act)), 28.0, 360.0)
        toothPh += toothHz / sr
        if toothPh >= toothNext:
          toothPh -= toothNext
          toothNext = 0.88 + 0.24 * rng.nextUnit()
          toothAmp = 0.72 + 0.52 * rng.nextUnit()
        commPh += freq / sr
        if commPh >= 1.0: commPh -= 1.0

        let toothPulse = (exp(-14.0 * toothPh) * 2.2 - 0.16) * toothAmp
        let commBuzz = (2.0 * commPh - 1.0) * 0.34 + sin(TwoPi * commPh) * 0.20
        let bearGrit = rng.nextUniform() * 0.34 * (0.45 + 0.55 * exp(-8.0 * toothPh))
        let rawExc = toothPulse + commBuzz + bearGrit
        let shaped = caseLo.tick(rawExc) * 1.55 + caseMid.tick(rawExc) * 1.55 + toothHi.tick(rawExc) * 0.92
        let motorSig = tanh(gearLp.tick(shaped) * 1.35) * spec.servoGain * 0.28

        # Angular-speed locked hardened-steel ratchet pawl impulses!
        let clickRate = clamp(16.0 + 16.0 * speedSmooth, 12.0, 92.0)
        clickPhase += clickRate / sr
        if clickPhase >= nextThresh:
          clickPhase -= nextThresh
          nextThresh = 0.88 + 0.24 * rng.nextUnit()
          pulseRem = pulseLen
          pulseAmp = 0.70 + 0.38 * rng.nextUnit()
        var pExc = 0.0
        if pulseRem > 0:
          let pPos = float64(pulseLen - pulseRem) / float64(pulseLen)
          pExc = (sin(PI * pPos) * 2.4 + rng.nextUniform() * 0.45) * pulseAmp
          dec pulseRem
        let pawlSig = (pawl1.tick(pExc) * 2.25 + pawl2.tick(pExc) * 2.10 +
                       housing.tick(pExc) * 1.80 + body.tick(pExc) * 1.15) * spec.ratchetGain * 0.42

        let sig = (motorSig + pawlSig) * actGain
        result.left[i] += sig * gL
        result.right[i] += sig * gR

  if morphOnStages and spec.morphGain > 0.05 and tracks.len > 0:
    var activeWindows: seq[tuple[s, e: float64]] = @[]
    var curOn = false
    var wStart = 0.0
    let scanStep = max(0.005, stageScanStepSec)
    var t = 0.0
    while t < totalSec:
      var sumSpd = 0.0
      for tr in tracks:
        sumSpd += sampleJointSpeed(tr.samples, t)
      if not curOn and sumSpd > speedThreshold * 1.4:
        curOn = true
        wStart = t
      elif curOn and sumSpd < speedThreshold * 0.5:
        if t - wStart > 0.35:
          activeWindows.add (wStart, t)
        curOn = false
      t += scanStep
    if curOn and (totalSec - wStart) > 0.35:
      activeWindows.add (wStart, totalSec)

    for wIdx, w in activeWindows:
      let asc = (wIdx mod 2 == 0)
      let mDur = clamp((w.e - w.s) * 0.45, 0.38, 0.95)
      addMorphSignature(result, spec, w.s + 0.06, mDur, asc, 5, 0.0, 0.62,
                        seed xor uint64(wIdx * 911 + 7))

  applyMechRoom(result, spec.roomWet, spec.roomDecay)
  applyEdgeFades(result, 10.0, 120.0)

# --- Compile-Time Nim Metaprogramming Macros ---

macro defineMech*(mechIdent: untyped, body: untyped): untyped =
  ## Compile-time validated declarative transforming mechanism acoustic spec DSL.
  var obj = newNimNode(nnkObjConstr)
  obj.add ident("MechSpec")
  var hasName, hasMass, hasBright, hasServoHz, hasServoG = false
  var hasRatP, hasRatG, hasPlate, hasScrape, hasPneu, hasSub, hasMorph, hasWet, hasDec = false

  for stmt in body:
    if stmt.kind == nnkAsgn:
      let k = stmt[0].strVal
      let v = stmt[1]
      if k == "name": hasName = true
      elif k == "massScale": hasMass = true
      elif k == "metalBrightness": hasBright = true
      elif k == "servoBaseHz": hasServoHz = true
      elif k == "servoGain": hasServoG = true
      elif k == "ratchetPitchScale": hasRatP = true
      elif k == "ratchetGain": hasRatG = true
      elif k == "plateGain": hasPlate = true
      elif k == "scrapeGain": hasScrape = true
      elif k == "pneumaticGain": hasPneu = true
      elif k == "subWeight": hasSub = true
      elif k == "morphGain": hasMorph = true
      elif k == "roomWet": hasWet = true
      elif k == "roomDecay": hasDec = true
      obj.add newColonExpr(stmt[0], v)
    else:
      error("defineMech expects `field = value` assignments", stmt)

  if not hasName: obj.add newColonExpr(ident("name"), newLit(mechIdent.strVal))
  if not hasMass: obj.add newColonExpr(ident("massScale"), newLit(1.0))
  if not hasBright: obj.add newColonExpr(ident("metalBrightness"), newLit(1.0))
  if not hasServoHz: obj.add newColonExpr(ident("servoBaseHz"), newLit(260.0))
  if not hasServoG: obj.add newColonExpr(ident("servoGain"), newLit(0.85))
  if not hasRatP: obj.add newColonExpr(ident("ratchetPitchScale"), newLit(1.0))
  if not hasRatG: obj.add newColonExpr(ident("ratchetGain"), newLit(0.95))
  if not hasPlate: obj.add newColonExpr(ident("plateGain"), newLit(1.00))
  if not hasScrape: obj.add newColonExpr(ident("scrapeGain"), newLit(0.80))
  if not hasPneu: obj.add newColonExpr(ident("pneumaticGain"), newLit(0.85))
  if not hasSub: obj.add newColonExpr(ident("subWeight"), newLit(0.95))
  if not hasMorph: obj.add newColonExpr(ident("morphGain"), newLit(0.85))
  if not hasWet: obj.add newColonExpr(ident("roomWet"), newLit(0.18))
  if not hasDec: obj.add newColonExpr(ident("roomDecay"), newLit(0.42))

  result = quote do:
    const `mechIdent`* = block:
      let specVal = `obj`
      doAssert validateMechSpec(specVal), "Invalid MechSpec for " & specVal.name
      specVal

macro transformSequence*(seqIdent: untyped, mechSym: untyped, body: untyped): untyped =
  ## Declarative compile-time checked transforming choreography DSL.
  let sSym = genSym(nskVar, "score")
  let nameLit = newLit(seqIdent.strVal)
  var stmts = newStmtList()

  for stmt in body:
    if stmt.kind notin {nnkCommand, nnkCall} or stmt.len < 2:
      error("transformSequence expects latch, servo, ratchet, scrape, pneumatic, subLock, or morph", stmt)
    let cmd = stmt[0].strVal
    case cmd
    of "latch":
      if stmt.len != 6: error("latch expects: latch tSec, scale, pan, gain, bounces", stmt)
      let tE = stmt[1]; let scE = stmt[2]; let pE = stmt[3]; let gE = stmt[4]; let bE = stmt[5]
      stmts.add quote do:
        doAssert float64(`tE`) >= 0.0, "latch time must be non-negative"
        `sSym`.addEvent MechEvent(kind: meLatch, startSec: float64(`tE`), durSec: 0.30,
                                  scale: `scE`, pan: float64(`pE`), gain: float64(`gE`),
                                  bounceCount: int(`bE`))
    of "servo":
      if stmt.len != 8: error("servo expects: servo tSec, durSec, fStartHz, fEndHz, pan, gain, withRatchets", stmt)
      let tE = stmt[1]; let dE = stmt[2]; let f0 = stmt[3]; let f1 = stmt[4]
      let pE = stmt[5]; let gE = stmt[6]; let rE = stmt[7]
      stmts.add quote do:
        doAssert float64(`dE`) > 0.01, "servo duration must be > 0.01s"
        `sSym`.addEvent MechEvent(kind: meServo, startSec: float64(`tE`), durSec: float64(`dE`),
                                  fStartHz: float64(`f0`), fEndHz: float64(`f1`),
                                  pan: float64(`pE`), gain: float64(`gE`), withRatchets: bool(`rE`))
    of "ratchet":
      if stmt.len != 7: error("ratchet expects: ratchet tSec, durSec, rateStartHz, rateEndHz, pan, gain", stmt)
      let tE = stmt[1]; let dE = stmt[2]; let r0 = stmt[3]; let r1 = stmt[4]
      let pE = stmt[5]; let gE = stmt[6]
      stmts.add quote do:
        doAssert float64(`dE`) > 0.01, "ratchet duration must be > 0.01s"
        `sSym`.addEvent MechEvent(kind: meRatchet, startSec: float64(`tE`), durSec: float64(`dE`),
                                  rateStartHz: float64(`r0`), rateEndHz: float64(`r1`),
                                  pan: float64(`pE`), gain: float64(`gE`))
    of "scrape":
      if stmt.len != 7: error("scrape expects: scrape tSec, durSec, fStartHz, fEndHz, pan, gain", stmt)
      let tE = stmt[1]; let dE = stmt[2]; let f0 = stmt[3]; let f1 = stmt[4]
      let pE = stmt[5]; let gE = stmt[6]
      stmts.add quote do:
        doAssert float64(`dE`) > 0.01, "scrape duration must be > 0.01s"
        `sSym`.addEvent MechEvent(kind: meScrape, startSec: float64(`tE`), durSec: float64(`dE`),
                                  fStartHz: float64(`f0`), fEndHz: float64(`f1`),
                                  pan: float64(`pE`), gain: float64(`gE`))
    of "pneumatic":
      if stmt.len != 5: error("pneumatic expects: pneumatic tSec, durSec, pan, gain", stmt)
      let tE = stmt[1]; let dE = stmt[2]; let pE = stmt[3]; let gE = stmt[4]
      stmts.add quote do:
        doAssert float64(`dE`) > 0.02, "pneumatic duration must be > 0.02s"
        `sSym`.addEvent MechEvent(kind: mePneumatic, startSec: float64(`tE`), durSec: float64(`dE`),
                                  pan: float64(`pE`), gain: float64(`gE`))
    of "subLock":
      if stmt.len != 4: error("subLock expects: subLock tSec, pan, gain", stmt)
      let tE = stmt[1]; let pE = stmt[2]; let gE = stmt[3]
      stmts.add quote do:
        doAssert float64(`tE`) >= 0.0, "subLock time must be non-negative"
        `sSym`.addEvent MechEvent(kind: meSubLock, startSec: float64(`tE`), durSec: 0.35,
                                  pan: float64(`pE`), gain: float64(`gE`))
    of "morph":
      if stmt.len != 7: error("morph expects: morph tSec, durSec, ascending, pulses, pan, gain", stmt)
      let tE = stmt[1]; let dE = stmt[2]; let ascE = stmt[3]; let pulE = stmt[4]
      let pE = stmt[5]; let gE = stmt[6]
      stmts.add quote do:
        doAssert float64(`dE`) >= 0.18, "morph duration must be >= 0.18s"
        `sSym`.addEvent MechEvent(kind: meMorph, startSec: float64(`tE`), durSec: float64(`dE`),
                                  ascending: bool(`ascE`), rateStartHz: float64(`pulE`),
                                  pan: float64(`pE`), gain: float64(`gE`))
    else:
      error("Unknown transformSequence command: " & cmd, stmt)

  result = quote do:
    let `seqIdent` = block:
      doAssert validateMechSpec(`mechSym`), "Invalid MechSpec for transformSequence"
      var `sSym` = TransformScore(name: `nameLit`)
      `stmts`
      `sSym`
