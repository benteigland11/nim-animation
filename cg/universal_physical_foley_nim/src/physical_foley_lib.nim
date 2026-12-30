## Copyright-Free Physical Foley & Organic Sound Synthesizer (48 kHz Pure Nim).
##
## Generates 100% original, sample-free, dry 48 kHz mono float64 audio atoms via
## physical modeling (modal resonator banks excited by broadband contact hammers,
## Minnaert rising-chirp bubble streams, stick-slip friction trains, stochastic
## droplet clouds, supersonic N-wave thunder, and mechanical steel/hydraulic models).
##
## Zero third-party audio files -> zero copyright or share-alike license obligations.
## Includes compile-time `defineModalBody` macro for authoring new physical materials.

import std/[macros, math, strutils]

const
  TwoPi = 2.0 * PI

type
  SynthBiquadKind* = enum
    sbLowpass, sbHighpass, sbBandpass

  SynthBiquad = object
    b0, b1, b2, a1, a2: float64
    z1, z2: float64

  RngState = object
    s: uint64

  ModalModeSpec* = object
    freqHz*: float64
    amp*: float64
    decaySec*: float64

  ModalBodySpec* = object
    name*: string
    modes*: seq[ModalModeSpec]
    strikeMs*: float64
    noiseGain*: float64
    noiseLoHz*: float64
    noiseHiHz*: float64
    dispersion*: float64

# =============================================================================
# 1. Deterministic PRNG, Biquads & Normalization Helpers
# =============================================================================

func initRng(seed: uint64): RngState {.inline.} =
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

func nextSigned(r: var RngState): float64 {.inline.} =
  2.0 * r.nextUnit() - 1.0

func nextGauss(r: var RngState): float64 {.inline.} =
  ## Fast approximate zero-mean unit-variance Gaussian via sum of 4 uniforms.
  (r.nextSigned() + r.nextSigned() + r.nextSigned() + r.nextSigned()) * 0.8660254

func makeBq(kind: SynthBiquadKind, freqHz, q, sr: float64): SynthBiquad =
  let fc = clamp(freqHz, 16.0, sr * 0.46)
  let qs = max(0.25, q)
  let w0 = TwoPi * fc / sr
  let cw = cos(w0)
  let sw = sin(w0)
  let alpha = sw / (2.0 * qs)
  var b0, b1, b2, a0, a1, a2: float64
  case kind
  of sbLowpass:
    b0 = (1.0 - cw) * 0.5; b1 = 1.0 - cw; b2 = (1.0 - cw) * 0.5
    a0 = 1.0 + alpha; a1 = -2.0 * cw; a2 = 1.0 - alpha
  of sbHighpass:
    b0 = (1.0 + cw) * 0.5; b1 = -(1.0 + cw); b2 = (1.0 + cw) * 0.5
    a0 = 1.0 + alpha; a1 = -2.0 * cw; a2 = 1.0 - alpha
  of sbBandpass:
    b0 = alpha; b1 = 0.0; b2 = -alpha
    a0 = 1.0 + alpha; a1 = -2.0 * cw; a2 = 1.0 - alpha
  SynthBiquad(b0: b0 / a0, b1: b1 / a0, b2: b2 / a0, a1: a1 / a0, a2: a2 / a0)

func tick(bq: var SynthBiquad, x: float64): float64 {.inline.} =
  let y = bq.b0 * x + bq.z1
  bq.z1 = bq.b1 * x - bq.a1 * y + bq.z2
  bq.z2 = bq.b2 * x - bq.a2 * y
  y

func filterBand(x: openArray[float64], loHz, hiHz, sr: float64): seq[float64] =
  result = newSeq[float64](x.len)
  let useHp = loHz > 16.0
  let useLp = hiHz > 30.0 and hiHz < sr * 0.47
  var hp = if useHp: makeBq(sbHighpass, loHz, 0.70710678, sr) else: SynthBiquad()
  var lp = if useLp: makeBq(sbLowpass, hiHz, 0.70710678, sr) else: SynthBiquad()
  for i in 0 ..< x.len:
    var s = x[i]
    if useHp: s = hp.tick(s)
    if useLp: s = lp.tick(s)
    result[i] = s

func finalizeDryAtom*(buf: var seq[float64], sr = 48000, targetPeak = 0.84,
                      fadeInMs = 2.0, fadeOutMs = 18.0, hpHz = 28.0) =
  ## DC-blocks, applies click-free raised-cosine fades, and normalizes peak to `targetPeak`.
  let n = buf.len
  if n < 4: return
  let srF = float64(max(8000, sr))
  var mean = 0.0
  for v in buf: mean += v
  mean /= float64(n)
  var hp = makeBq(sbHighpass, hpHz, 0.70710678, srF)
  for i in 0 ..< n:
    buf[i] = hp.tick(buf[i] - mean)
  let nIn = min(n div 3, max(1, int(round(srF * fadeInMs * 0.001))))
  let nOut = min(n div 3, max(1, int(round(srF * fadeOutMs * 0.001))))
  for i in 0 ..< nIn:
    let g = 0.5 * (1.0 - cos(PI * float64(i) / float64(nIn)))
    buf[i] *= g
  for i in 0 ..< nOut:
    let g = 0.5 * (1.0 - cos(PI * float64(i) / float64(nOut)))
    buf[n - 1 - i] *= g
  var peak = 0.0
  for v in buf:
    let a = abs(v)
    if a > peak: peak = a
  if peak > 1e-9:
    let sc = targetPeak / peak
    for i in 0 ..< n: buf[i] *= sc

# =============================================================================
# 2. Modal Body Validation, Excitation & Compile-Time `defineModalBody` Macro
# =============================================================================

func validateModalBody*(body: ModalBodySpec): ModalBodySpec =
  if body.name.len == 0:
    raise newException(ValueError, "ModalBodySpec requires a non-empty name")
  if body.modes.len == 0:
    raise newException(ValueError, "ModalBodySpec '" & body.name & "' requires at least one mode")
  for i, m in body.modes:
    if not (m.freqHz >= 20.0 and m.freqHz <= 20000.0):
      raise newException(ValueError, "Mode #" & $(i + 1) & " freqHz out of range (20..20000) in " & body.name)
    if m.amp <= 0.0:
      raise newException(ValueError, "Mode #" & $(i + 1) & " amp must be > 0 in " & body.name)
    if m.decaySec <= 0.001:
      raise newException(ValueError, "Mode #" & $(i + 1) & " decaySec must be > 0.001 in " & body.name)
  if body.strikeMs <= 0.1 or body.strikeMs > 80.0:
    raise newException(ValueError, "strikeMs out of range (0.1..80) in " & body.name)
  if body.noiseHiHz > 0.0 and body.noiseLoHz >= body.noiseHiHz:
    raise newException(ValueError, "noiseLoHz must be < noiseHiHz in " & body.name)
  body

func strikeModal*(body: ModalBodySpec, durSec: float64, pitchScale = 1.0,
                  hardness = 1.0, sr = 48000, seed = 101'u64): seq[float64] =
  ## Excites a modal resonator bank using a physical contact-hammer pulse + broadband
  ## micro-roughness burst (recursive 2-pole resonators -> organic attack & zero bare-sine artifacts).
  let srF = float64(max(8000, sr))
  let n = max(64, int(round(max(0.02, durSec) * srF)))
  result = newSeq[float64](n)
  var rng = initRng(seed)

  # Build contact excitation pulse (half-sine hammer + gritty surface contact noise)
  let strikeSamples = max(4, int(round((body.strikeMs / max(0.25, hardness)) * 0.001 * srF)))
  var exc = newSeq[float64](n)
  for i in 0 ..< min(n, strikeSamples * 3):
    let t = float64(i) / srF
    let hammer = if i < strikeSamples: sin(PI * float64(i) / float64(strikeSamples)) else: 0.0
    let grit = rng.nextGauss() * exp(-t / max(0.0008, body.strikeMs * 0.0012))
    exc[i] = hammer * 1.15 + grit * 0.55

  # Excite parallel 2-pole modal resonators (y[n] = g*x[n] + a1*y[n-1] + a2*y[n-2])
  for m in body.modes:
    let jit = 1.0 + body.dispersion * rng.nextSigned()
    let f = clamp(m.freqHz * pitchScale * jit, 24.0, srF * 0.45)
    let tau = max(0.003, m.decaySec / max(0.3, sqrt(pitchScale)))
    let r = exp(-1.0 / (tau * srF))
    let w = TwoPi * f / srF
    let a1 = 2.0 * r * cos(w)
    let a2 = -(r * r)
    let gain = m.amp * (1.0 - r) * (0.45 + 0.55 * min(1.8, hardness))
    var y1 = 0.0
    var y2 = 0.0
    for i in 0 ..< n:
      let y = gain * exc[i] + a1 * y1 + a2 * y2
      result[i] += y
      y2 = y1
      y1 = y

  # Add band-limited surface impact transient (tactile contact bite)
  if body.noiseGain > 0.001:
    let noiseLen = min(n, max(32, strikeSamples * 8))
    var rawNoise = newSeq[float64](noiseLen)
    let tauN = max(0.002, body.strikeMs * 0.0018)
    for i in 0 ..< noiseLen:
      let t = float64(i) / srF
      rawNoise[i] = rng.nextGauss() * exp(-t / tauN)
    let filt = filterBand(rawNoise, body.noiseLoHz, body.noiseHiHz, srF)
    var nPeak = 1e-6
    for v in filt:
      if abs(v) > nPeak: nPeak = abs(v)
    var mPeak = 1e-6
    for v in result:
      if abs(v) > mPeak: mPeak = abs(v)
    let sc = (mPeak * body.noiseGain) / nPeak
    for i in 0 ..< noiseLen:
      result[i] += filt[i] * sc

  finalizeDryAtom(result, sr, targetPeak = 0.84, fadeInMs = 1.2, fadeOutMs = min(35.0, durSec * 150.0))

macro defineModalBody*(bodyIdent: untyped, body: untyped): untyped =
  ## Compile-time validated physical modal resonator declaration.
  ## Example:
  ##   defineModalBody StonewareCup:
  ##     strikeMs: 1.8
  ##     noise: 0.42, 900..6800
  ##     dispersion: 0.012
  ##     mode 1480.0, 0.85, 0.065
  ##     mode 2860.0, 0.55, 0.042
  body.expectKind nnkStmtList
  let mSym = genSym(nskVar, "modalSpec")
  let nameLit = newLit(bodyIdent.strVal)
  var stmts = newStmtList()

  for line in body:
    if line.kind notin {nnkCall, nnkCommand}:
      error("defineModalBody expects `mode`, `strikeMs`, `noise`, or `dispersion`", line)
    let kw = line[0].strVal
    case kw
    of "mode":
      if line.len != 4:
        error("mode expects: mode freqHz, amp, decaySec", line)
      let fE = line[1]; let aE = line[2]; let dE = line[3]
      stmts.add quote do:
        `mSym`.modes.add ModalModeSpec(freqHz: float64(`fE`), amp: float64(`aE`), decaySec: float64(`dE`))
    of "noise":
      if line.len != 3 or line[2].kind != nnkInfix or line[2][0].strVal != "..":
        error("noise expects: noise gain, loHz..hiHz", line)
      let gE = line[1]; let loE = line[2][1]; let hiE = line[2][2]
      stmts.add quote do:
        `mSym`.noiseGain = float64(`gE`)
        `mSym`.noiseLoHz = float64(`loE`)
        `mSym`.noiseHiHz = float64(`hiE`)
    of "strikeMs":
      let vE = if line.len == 2 and line[1].kind == nnkStmtList: line[1][0] else: line[1]
      stmts.add quote do:
        `mSym`.strikeMs = float64(`vE`)
    of "dispersion":
      let vE = if line.len == 2 and line[1].kind == nnkStmtList: line[1][0] else: line[1]
      stmts.add quote do:
        `mSym`.dispersion = float64(`vE`)
    else:
      error("Unknown defineModalBody directive '" & kw & "'", line)

  result = quote do:
    const `bodyIdent`* = block:
      var `mSym` = ModalBodySpec(
        name: `nameLit`, strikeMs: 2.2, noiseGain: 0.35,
        noiseLoHz: 400.0, noiseHiHz: 6500.0, dispersion: 0.015
      )
      `stmts`
      validateModalBody(`mSym`)

# =============================================================================
# 3. Calibrated Physical Modal Bodies (Ceramic, Porcelain, Crystal, Bell, Steel)
# =============================================================================

defineModalBody StonewareMugBody:
  strikeMs: 1.6
  noise 0.45, 950..7200
  dispersion: 0.014
  mode 820.0,  0.48, 0.055
  mode 1540.0, 0.92, 0.068
  mode 2690.0, 0.74, 0.048
  mode 4180.0, 0.46, 0.032
  mode 5940.0, 0.24, 0.020

defineModalBody PorcelainPlateBody:
  strikeMs: 2.4
  noise 0.52, 500..4800
  dispersion: 0.012
  mode 410.0,  0.60, 0.050
  mode 1180.0, 0.88, 0.062
  mode 2340.0, 0.56, 0.044
  mode 3820.0, 0.32, 0.026

defineModalBody WoodTableBody:
  strikeMs: 3.8
  noise 0.65, 180..2400
  dispersion: 0.025
  mode 112.0, 0.95, 0.068
  mode 248.0, 0.78, 0.052
  mode 470.0, 0.48, 0.034
  mode 890.0, 0.25, 0.020

defineModalBody CrystalGlassBody:
  strikeMs: 0.95
  noise 0.28, 2200..10500
  dispersion: 0.004
  mode 1694.0, 0.95, 0.28
  mode 1698.5, 0.55, 0.26
  mode 3562.0, 0.62, 0.19
  mode 5290.0, 0.30, 0.11
  mode 7420.0, 0.14, 0.06

defineModalBody BronzeBellBody:
  strikeMs: 3.2
  noise 0.24, 300..3800
  dispersion: 0.006
  # Classic bronze bell partial ratios relative to 392 Hz prime
  mode 196.0,  0.72, 1.85   # hum (0.5x)
  mode 392.0,  1.00, 1.45   # prime (1.0x)
  mode 465.7,  0.84, 1.20   # minor third tierce (1.188x)
  mode 588.0,  0.54, 0.92   # quint (1.5x)
  mode 784.0,  0.78, 0.75   # nominal (2.0x)
  mode 1172.0, 0.36, 0.45   # superquint (2.99x)
  mode 1568.0, 0.20, 0.28   # octave nominal (4.0x)

defineModalBody ForgedSteelPlateBody:
  strikeMs: 1.4
  noise 0.72, 420..8800
  dispersion: 0.028
  mode 218.0,  0.85, 0.16
  mode 486.0,  0.96, 0.14
  mode 912.0,  0.88, 0.12
  mode 1575.0, 0.74, 0.095
  mode 2490.0, 0.58, 0.072
  mode 3840.0, 0.40, 0.048
  mode 5420.0, 0.24, 0.032

defineModalBody SteelLatchBody:
  strikeMs: 0.85
  noise 0.78, 700..9600
  dispersion: 0.022
  mode 640.0,  0.70, 0.048
  mode 1380.0, 0.95, 0.042
  mode 2620.0, 0.80, 0.034
  mode 4350.0, 0.55, 0.024
  mode 6800.0, 0.30, 0.016

# =============================================================================
# 4. Copyright-Free Physical Sound Generators (100% Procedural Nim DSP)
# =============================================================================

func mixAdd(dest: var seq[float64], src: openArray[float64], offsetSamples: int, gain: float64) =
  let a = max(0, -offsetSamples)
  let b = min(src.len, dest.len - offsetSamples)
  for i in a ..< b:
    dest[offsetSamples + i] += src[i] * gain

func synthCeramicClink*(durSec = 0.42, pitch = 1.0, hardness = 1.0, sr = 48000, seed = 101'u64): seq[float64] =
  ## Crisp stoneware ceramic mug contact clink.
  strikeModal(StonewareMugBody, durSec, pitchScale = pitch, hardness = hardness, sr = sr, seed = seed)

func synthCeramicScoot*(durSec = 0.36, pitch = 1.0, sr = 48000, seed = 102'u64): seq[float64] =
  ## Unglazed stoneware mug base sliding across a wooden shelf (stick-slip friction + settle tap).
  let srF = float64(sr)
  let n = max(128, int(round(max(0.10, durSec) * srF)))
  result = newSeq[float64](n)
  var rng = initRng(seed)

  # Granular rough-bottom friction (micro stick-slip impulses shaped by shelf + ceramic body)
  let slipDur = int(float64(n) * 0.72)
  var raw = newSeq[float64](n)
  var phase = 0.0
  for i in 0 ..< slipDur:
    let u = float64(i) / float64(max(1, slipDur))
    let env = sin(PI * u) * (0.65 + 0.35 * sin(PI * 2.5 * u))
    let rateHz = (95.0 + 70.0 * sin(PI * u)) * pitch
    phase += rateHz / srF
    var pulse = 0.0
    if phase >= 1.0:
      phase -= 1.0
      pulse = 0.8 + 0.4 * rng.nextUnit()
    raw[i] = (pulse * 0.65 + rng.nextGauss() * 0.45) * env

  let friction = filterBand(raw, 340.0 * pitch, 3400.0 * pitch, srF)
  let bodyRes = filterBand(raw, 720.0 * pitch, 1950.0 * pitch, srF)
  for i in 0 ..< n:
    result[i] = friction[i] * 0.75 + bodyRes[i] * 0.45

  # Soft ceramic-on-wood settle at end of scoot
  let tap = strikeModal(WoodTableBody, 0.16, pitchScale = 1.05 * pitch, hardness = 0.65, sr = sr, seed = seed xor 7'u64)
  let rim = strikeModal(StonewareMugBody, 0.16, pitchScale = 0.85 * pitch, hardness = 0.55, sr = sr, seed = seed xor 13'u64)
  let off = int(float64(n) * 0.62)
  mixAdd(result, tap, off, 0.38)
  mixAdd(result, rim, off + int(0.008 * srF), 0.24)
  finalizeDryAtom(result, sr, targetPeak = 0.84, fadeInMs = 12.0, fadeOutMs = 40.0)

func synthPorcelainSetdown*(durSec = 0.42, pitch = 1.0, sr = 48000, seed = 103'u64): seq[float64] =
  ## Subtle porcelain dessert plate landing onto linen cloth over a walnut table.
  let srF = float64(sr)
  let n = max(128, int(round(durSec * srF)))
  result = newSeq[float64](n)
  var rng = initRng(seed)

  # Subtle linen brush right before rim contact
  var brush = newSeq[float64](int(0.14 * srF))
  for i in 0 ..< brush.len:
    let u = float64(i) / float64(brush.len)
    brush[i] = rng.nextGauss() * sin(PI * u)
  let brushFilt = filterBand(brush, 420.0, 3200.0, srF)
  mixAdd(result, brushFilt, 0, 0.20)

  let wood = strikeModal(WoodTableBody, 0.28, pitchScale = 0.92 * pitch, hardness = 0.55, sr = sr, seed = seed xor 19'u64)
  let plate = strikeModal(PorcelainPlateBody, 0.30, pitchScale = pitch, hardness = 0.65, sr = sr, seed = seed xor 29'u64)
  mixAdd(result, wood, int(0.032 * srF), 0.55)
  mixAdd(result, plate, int(0.035 * srF), 0.72)
  finalizeDryAtom(result, sr, targetPeak = 0.84, fadeInMs = 4.0, fadeOutMs = 45.0)

func synthCrystalToast*(durSec = 0.85, pitch = 1.0, sr = 48000, seed = 104'u64): seq[float64] =
  ## Delicate crystal wineglass clink with natural twin-glass acoustic shimmer.
  let srF = float64(sr)
  let n = max(128, int(round(durSec * srF)))
  result = newSeq[float64](n)
  let g1 = strikeModal(CrystalGlassBody, durSec, pitchScale = pitch, hardness = 1.15, sr = sr, seed = seed)
  let g2 = strikeModal(CrystalGlassBody, durSec, pitchScale = pitch * 1.006, hardness = 0.90, sr = sr, seed = seed xor 41'u64)
  for i in 0 ..< n:
    result[i] = g1[i] * 0.72 + g2[i] * 0.42
  finalizeDryAtom(result, sr, targetPeak = 0.84, fadeInMs = 1.0, fadeOutMs = 60.0)

func synthWoodStep*(durSec = 0.24, heel = true, pitch = 1.0, sr = 48000, seed = 201'u64): seq[float64] =
  ## Footstep on wooden floorboards (leather heel strike + hollow board thud + sole scuff).
  let srF = float64(sr)
  let n = max(128, int(round(durSec * srF)))
  result = newSeq[float64](n)
  var rng = initRng(seed)

  let thud = strikeModal(WoodTableBody, 0.20, pitchScale = (if heel: 0.82 else: 0.96) * pitch,
                         hardness = (if heel: 0.95 else: 0.65), sr = sr, seed = seed)
  mixAdd(result, thud, 0, 0.85)
  if heel:
    # Secondary sole roll-down ~38 ms after heel strike
    let sole = strikeModal(WoodTableBody, 0.14, pitchScale = 1.12 * pitch, hardness = 0.50, sr = sr, seed = seed xor 17'u64)
    mixAdd(result, sole, int(0.038 * srF), 0.42)
  # Subtle sole-to-wood scuff texture
  var scuff = newSeq[float64](int(0.09 * srF))
  for i in 0 ..< scuff.len:
    let u = float64(i) / float64(scuff.len)
    scuff[i] = rng.nextGauss() * sin(PI * u) * exp(-u * 1.8)
  let scuffFilt = filterBand(scuff, 450.0, 2900.0, srF)
  mixAdd(result, scuffFilt, int(0.008 * srF), 0.22)
  finalizeDryAtom(result, sr, targetPeak = 0.84, fadeInMs = 1.5, fadeOutMs = 28.0)

func synthDoorClose*(durSec = 0.65, heavy = false, pitch = 1.0, sr = 48000, seed = 202'u64): seq[float64] =
  ## Wooden or heavy door closure: latch click + jamb impact + low air pressure thump.
  let srF = float64(sr)
  let n = max(128, int(round(durSec * srF)))
  result = newSeq[float64](n)
  let latch = strikeModal(SteelLatchBody, 0.14, pitchScale = (if heavy: 0.72 else: 1.05) * pitch,
                          hardness = 1.1, sr = sr, seed = seed)
  let jamb = strikeModal(WoodTableBody, 0.45, pitchScale = (if heavy: 0.55 else: 0.80) * pitch,
                         hardness = (if heavy: 1.25 else: 0.85), sr = sr, seed = seed xor 23'u64)
  mixAdd(result, latch, 0, 0.48)
  mixAdd(result, jamb, int(0.018 * srF), 0.92)
  # Low air-cavity thump
  var thump = newSeq[float64](int(0.24 * srF))
  for i in 0 ..< thump.len:
    let t = float64(i) / srF
    let f = (if heavy: 52.0 else: 74.0) * pitch
    thump[i] = sin(TwoPi * f * t) * exp(-t / (if heavy: 0.085 else: 0.055))
  mixAdd(result, thump, int(0.016 * srF), if heavy: 0.65 else: 0.38)
  finalizeDryAtom(result, sr, targetPeak = 0.84, fadeInMs = 1.5, fadeOutMs = 60.0)

func synthLampSwitch*(durSec = 0.22, pitch = 1.0, sr = 48000, seed = 203'u64): seq[float64] =
  ## Tactile rotary/toggle lamp switch: spring pre-tension tick + crisp brass snap 14 ms later.
  let srF = float64(sr)
  let n = max(128, int(round(durSec * srF)))
  result = newSeq[float64](n)
  let pre = strikeModal(SteelLatchBody, 0.06, pitchScale = 1.55 * pitch, hardness = 1.2, sr = sr, seed = seed)
  let snap = strikeModal(SteelLatchBody, 0.14, pitchScale = 1.28 * pitch, hardness = 1.4, sr = sr, seed = seed xor 31'u64)
  let body = strikeModal(WoodTableBody, 0.10, pitchScale = 1.85 * pitch, hardness = 0.7, sr = sr, seed = seed xor 43'u64)
  mixAdd(result, pre, 0, 0.32)
  mixAdd(result, snap, int(0.014 * srF), 0.92)
  mixAdd(result, body, int(0.015 * srF), 0.28)
  finalizeDryAtom(result, sr, targetPeak = 0.84, fadeInMs = 0.6, fadeOutMs = 22.0)

func synthChairCreak*(durSec = 0.48, pitch = 1.0, sr = 48000, seed = 204'u64): seq[float64] =
  ## Organic stick-slip bentwood chair creak (varying slip pulse train through wood formants).
  let srF = float64(sr)
  let n = max(128, int(round(durSec * srF)))
  var exc = newSeq[float64](n)
  var rng = initRng(seed)
  var phase = 0.0
  for i in 0 ..< n:
    let u = float64(i) / float64(max(1, n - 1))
    let env = sin(PI * u) * (0.72 + 0.28 * sin(TwoPi * 2.2 * u + 0.4))
    let slipHz = (46.0 + 48.0 * sin(PI * pow(u, 0.75)) - 14.0 * u) * pitch
    phase += max(18.0, slipHz) / srF
    var pulse = 0.0
    if phase >= 1.0:
      phase -= 1.0
      pulse = 0.9 + 0.3 * rng.nextSigned()
    exc[i] = (pulse + 0.18 * rng.nextGauss()) * env

  # Dual bentwood body formants
  var f1 = makeBq(sbBandpass, 360.0 * pitch, 3.2, srF)
  var f2 = makeBq(sbBandpass, 860.0 * pitch, 2.8, srF)
  var f3 = makeBq(sbBandpass, 1520.0 * pitch, 2.4, srF)
  result = newSeq[float64](n)
  for i in 0 ..< n:
    result[i] = f1.tick(exc[i]) * 0.55 + f2.tick(exc[i]) * 0.70 + f3.tick(exc[i]) * 0.35
  finalizeDryAtom(result, sr, targetPeak = 0.84, fadeInMs = 15.0, fadeOutMs = 45.0)

func synthClothRustle*(durSec = 0.42, crisp = false, sr = 48000, seed = 205'u64): seq[float64] =
  ## Soft linen/wool cloth brush or sleeve swish (multi-band granular fiber friction).
  let srF = float64(sr)
  let n = max(128, int(round(durSec * srF)))
  var raw = newSeq[float64](n)
  var rng = initRng(seed)
  let modFreq = if crisp: 11.5 else: 6.2
  for i in 0 ..< n:
    let u = float64(i) / float64(max(1, n - 1))
    let env = sin(PI * u) * (0.62 + 0.38 * sin(TwoPi * modFreq * u + 0.7))
    raw[i] = rng.nextGauss() * env
  let lo = if crisp: 520.0 else: 280.0
  let hi = if crisp: 5800.0 else: 3800.0
  result = filterBand(raw, lo, hi, srF)
  finalizeDryAtom(result, sr, targetPeak = 0.84, fadeInMs = 20.0, fadeOutMs = 55.0)

func synthBronzeBell*(durSec = 3.2, baseHz = 392.0, distance = 0.6, sr = 48000, seed = 301'u64): seq[float64] =
  ## Distant church/campus bronze bell with authentic inharmonic partials & air rolloff.
  let scale = clamp(baseHz / 392.0, 0.35, 2.8)
  result = strikeModal(BronzeBellBody, durSec, pitchScale = scale,
                       hardness = clamp(1.1 - 0.5 * distance, 0.35, 1.2), sr = sr, seed = seed)
  let airCut = clamp(5200.0 - 3200.0 * clamp(distance, 0.0, 1.0), 1400.0, 6200.0)
  result = filterBand(result, 90.0, airCut, float64(sr))
  finalizeDryAtom(result, sr, targetPeak = 0.84, fadeInMs = 2.0, fadeOutMs = 280.0)

func synthLiquidPour*(durSec = 2.4, fillRise = 0.55, sr = 48000, seed = 302'u64): seq[float64] =
  ## Physical Minnaert bubble-resonator liquid pour into a ceramic mug!
  ## Hundreds of short rising-pitch air bubbles (`f(t) = f0 * (1 + k*t)`) inside a
  ## rising cavity resonance plus continuous splashing stream sheet.
  let srF = float64(sr)
  let n = max(256, int(round(max(0.4, durSec) * srF)))
  result = newSeq[float64](n)
  var rng = initRng(seed)

  # 1. Continuous turbulent stream splash bed with slowly rising mug-cavity formant
  var streamRaw = newSeq[float64](n)
  for i in 0 ..< n:
    let u = float64(i) / float64(n)
    let env = clamp(u / 0.06, 0.0, 1.0) * clamp((1.0 - u) / 0.14, 0.0, 1.0)
    streamRaw[i] = rng.nextGauss() * env
  let splashHigh = filterBand(streamRaw, 1200.0, 6800.0, srF)
  let splashMid = filterBand(streamRaw, 380.0, 1400.0, srF)
  for i in 0 ..< n:
    let u = float64(i) / float64(n)
    result[i] = splashHigh[i] * 0.24 + splashMid[i] * (0.18 + 0.16 * u * fillRise)

  # 2. Stochastic Minnaert bubble pops (rising frequency chirp per bubble, rising pitch as cup fills!)
  let nBubbles = int(round(durSec * 125.0))
  for _ in 0 ..< nBubbles:
    let uPos = 0.03 + 0.88 * rng.nextUnit()
    let i0 = int(round(uPos * float64(n)))
    # Bubble radius distribution -> frequency 420..2600 Hz, shifting upward as cup fills
    let baseF = (420.0 + 1850.0 * pow(rng.nextUnit(), 1.6)) * (1.0 + fillRise * 0.68 * uPos)
    let tau = clamp(12.0 / baseF, 0.005, 0.026)
    let bLen = min(n - i0, max(24, int(round(tau * 4.5 * srF))))
    if bLen <= 8: continue
    let amp = (0.35 + 0.65 * rng.nextUnit()) * (0.7 + 0.3 * sin(PI * uPos))
    let chirpSlope = 0.14 + 0.12 * rng.nextUnit()
    var phase = 0.0
    for k in 0 ..< bLen:
      let t = float64(k) / srF
      let fInst = baseF * (1.0 + chirpSlope * (t / max(0.004, tau)))
      phase += TwoPi * fInst / srF
      let atk = clamp(t / 0.0012, 0.0, 1.0)
      result[i0 + k] += sin(phase) * atk * exp(-t / tau) * amp * 0.34

  result = filterBand(result, 180.0, 7400.0, srF)
  finalizeDryAtom(result, sr, targetPeak = 0.84, fadeInMs = 35.0, fadeOutMs = 180.0)

func synthRainBed*(durSec = 4.0, onWindow = true, intensity = 0.7, sr = 48000, seed = 303'u64): seq[float64] =
  ## Stochastic droplet rain bed (glass pane taps + diffuse foliage/air rain wash).
  let srF = float64(sr)
  let n = max(512, int(round(max(0.5, durSec) * srF)))
  result = newSeq[float64](n)
  var rng = initRng(seed)

  # Diffuse continuous rain wash with slow non-periodic swells
  var raw = newSeq[float64](n)
  for i in 0 ..< n:
    let t = float64(i) / srF
    let swell = 0.82 + 0.12 * sin(TwoPi * 0.27 * t + 0.5) + 0.06 * sin(TwoPi * 0.61 * t + 1.9)
    raw[i] = rng.nextGauss() * swell
  let wash = filterBand(raw, if onWindow: 220.0 else: 160.0, if onWindow: 6400.0 else: 5200.0, srF)
  for i in 0 ..< n:
    result[i] = wash[i] * (0.48 + 0.30 * intensity)

  # Individual raindrop micro-impacts (glass pane ticks if onWindow)
  let nDrops = int(round(durSec * (if onWindow: 68.0 else: 45.0) * max(0.25, intensity)))
  for _ in 0 ..< nDrops:
    let i0 = int(rng.nextUnit() * float64(n - 64))
    let fDrop = if onWindow: 1200.0 + 3800.0 * pow(rng.nextUnit(), 1.4)
                else: 700.0 + 2400.0 * pow(rng.nextUnit(), 1.5)
    let tau = clamp(3.5 / fDrop, 0.0018, 0.011)
    let dLen = min(n - i0, max(16, int(round(tau * 5.0 * srF))))
    let amp = (0.18 + 0.55 * pow(rng.nextUnit(), 2.0)) * (if onWindow: 0.52 else: 0.30)
    for k in 0 ..< dLen:
      let t = float64(k) / srF
      result[i0 + k] += (sin(TwoPi * fDrop * t) * 0.6 + rng.nextGauss() * 0.4) * exp(-t / tau) * amp

  finalizeDryAtom(result, sr, targetPeak = 0.84, fadeInMs = 120.0, fadeOutMs = 180.0)

func synthThunder*(durSec = 4.2, closeness = 0.7, nRolls = 10, sr = 48000, seed = 304'u64): seq[float64] =
  ## Physical thunder: initial supersonic crack + fractal multi-distance low-pass sky echoes.
  let srF = float64(sr)
  let n = max(512, int(round(max(1.0, durSec) * srF)))
  result = newSeq[float64](n)
  var rng = initRng(seed)
  let c = clamp(closeness, 0.0, 1.0)
  let rollCount = max(1, nRolls)

  # 1. Close lightning crack (sharp broadband pressure tear)
  if c > 0.25:
    let cLen = min(n, int(0.45 * srF))
    var crack = newSeq[float64](cLen)
    for i in 0 ..< cLen:
      let t = float64(i) / srF
      let atk = clamp(t / 0.003, 0.0, 1.0)
      crack[i] = rng.nextGauss() * atk * exp(-t / (0.065 + 0.06 * c))
    let crackF = filterBand(crack, 95.0, 1400.0 + 3800.0 * c, srF)
    mixAdd(result, crackF, 0, 0.85 * c)

  # 2. Multi-distance rolling thunder bursts (progressively darker & slower)
  for k in 0 ..< rollCount:
    let u = float64(k) / float64(rollCount)
    let startSec = 0.04 + (durSec * 0.58) * pow(u, 1.25) + 0.06 * rng.nextUnit()
    let i0 = int(round(startSec * srF))
    if i0 >= n - 64: continue
    let rDur = clamp(0.65 + 0.95 * u, 0.4, durSec - startSec)
    let rLen = min(n - i0, int(round(rDur * srF)))
    var burst = newSeq[float64](rLen)
    for i in 0 ..< rLen:
      let t = float64(i) / srF
      let atk = clamp(t / (0.035 + 0.08 * u), 0.0, 1.0)
      burst[i] = rng.nextGauss() * atk * exp(-t / (0.28 + 0.55 * u))
    let hiCut = clamp((950.0 + 900.0 * c) * exp(-1.8 * u), 120.0, 2200.0)
    let loCut = clamp(32.0 + 18.0 * (1.0 - u), 28.0, 60.0)
    let bFilt = filterBand(burst, loCut, hiCut, srF)
    mixAdd(result, bFilt, i0, (0.72 - 0.35 * u) * (0.65 + 0.35 * rng.nextUnit()))

  finalizeDryAtom(result, sr, targetPeak = 0.84, fadeInMs = 8.0, fadeOutMs = 380.0, hpHz = 26.0)

func synthStormWind*(durSec = 5.0, gustiness = 0.7, sr = 48000, seed = 305'u64): seq[float64] =
  ## Sweeping exterior storm wind (low turbulent heave + nonlinearly gated airy whistle).
  let srF = float64(sr)
  let n = max(512, int(round(max(0.5, durSec) * srF)))
  var rawLow = newSeq[float64](n)
  var rawMid = newSeq[float64](n)
  var rawWhis = newSeq[float64](n)
  var rng = initRng(seed)
  let g = clamp(gustiness, 0.1, 1.0)

  for i in 0 ..< n:
    let t = float64(i) / srF
    let heave = 0.55 + 0.30 * g * sin(TwoPi * 0.23 * t + 0.4) + 0.15 * g * sin(TwoPi * 0.57 * t + 2.1)
    let gust = pow(clamp(0.45 + 0.55 * sin(TwoPi * 0.38 * t + 1.1) * cos(TwoPi * 0.17 * t), 0.0, 1.0), 1.8)
    let w = rng.nextGauss()
    rawLow[i] = w * heave
    rawMid[i] = w * (0.4 + 0.6 * gust)
    rawWhis[i] = w * gust * gust

  let lowB = filterBand(rawLow, 42.0, 340.0, srF)
  let midB = filterBand(rawMid, 240.0, 1150.0, srF)
  let whisB = filterBand(rawWhis, 820.0, 1480.0, srF)
  result = newSeq[float64](n)
  for i in 0 ..< n:
    result[i] = lowB[i] * 0.62 + midB[i] * 0.34 + whisB[i] * (0.14 * g)
  finalizeDryAtom(result, sr, targetPeak = 0.84, fadeInMs = 120.0, fadeOutMs = 200.0)

func synthBistroRoom*(durSec = 6.0, murmur = 0.55, sr = 48000, seed = 306'u64): seq[float64] =
  ## Intimate room air + slow non-repeating distant formant murmur + soft candle warmth.
  let srF = float64(sr)
  let n = max(512, int(round(max(0.5, durSec) * srF)))
  var rawAir = newSeq[float64](n)
  var rawM1 = newSeq[float64](n)
  var rawM2 = newSeq[float64](n)
  var rng = initRng(seed)

  for i in 0 ..< n:
    let t = float64(i) / srF
    let w1 = rng.nextGauss()
    let w2 = rng.nextGauss()
    let mod1 = 0.65 + 0.22 * sin(TwoPi * 0.19 * t + 0.8) + 0.13 * sin(TwoPi * 0.43 * t + 1.7)
    let mod2 = 0.60 + 0.25 * sin(TwoPi * 0.31 * t + 2.1) + 0.15 * sin(TwoPi * 0.71 * t + 0.3)
    rawAir[i] = w1
    rawM1[i] = w2 * mod1
    rawM2[i] = w2 * mod2

  let air = filterBand(rawAir, 55.0, 480.0, srF)
  let m1 = filterBand(rawM1, 210.0, 560.0, srF)
  let m2 = filterBand(rawM2, 580.0, 1180.0, srF)
  result = newSeq[float64](n)
  for i in 0 ..< n:
    result[i] = air[i] * 0.55 + (m1[i] * 0.42 + m2[i] * 0.18) * clamp(murmur, 0.0, 1.0)
  finalizeDryAtom(result, sr, targetPeak = 0.84, fadeInMs = 150.0, fadeOutMs = 220.0)

func synthSteelImpact*(durSec = 0.58, weight = 1.0, pitch = 1.0, sr = 48000, seed = 401'u64): seq[float64] =
  ## Heavy forged-steel armor slam (modal plate ring + gritty shear + damped chassis punch).
  let srF = float64(sr)
  let n = max(128, int(round(durSec * srF)))
  result = strikeModal(ForgedSteelPlateBody, durSec, pitchScale = pitch / pow(max(0.4, weight), 0.25),
                       hardness = 0.95 + 0.35 * weight, sr = sr, seed = seed)
  # Add damped chassis low-end impact punch
  let punchLen = min(n, int(0.22 * srF))
  var punch = newSeq[float64](punchLen)
  var phase = 0.0
  for i in 0 ..< punchLen:
    let t = float64(i) / srF
    let f = (46.0 + 48.0 * exp(-t / 0.032)) * clamp(pitch, 0.5, 1.8)
    phase += TwoPi * f / srF
    punch[i] = sin(phase) * exp(-t / (0.055 * max(0.5, weight)))
  mixAdd(result, punch, 0, 0.52 * clamp(weight, 0.3, 1.5))
  finalizeDryAtom(result, sr, targetPeak = 0.84, fadeInMs = 1.0, fadeOutMs = 45.0)

func synthSteelLatch*(durSec = 0.24, pitch = 1.0, sr = 48000, seed = 402'u64): seq[float64] =
  ## Two-stage hardened steel bolt lock & mechanical detent snap.
  let srF = float64(sr)
  let n = max(128, int(round(durSec * srF)))
  result = newSeq[float64](n)
  let slide = strikeModal(SteelLatchBody, 0.09, pitchScale = 1.25 * pitch, hardness = 0.85, sr = sr, seed = seed)
  let lock = strikeModal(SteelLatchBody, 0.18, pitchScale = 0.92 * pitch, hardness = 1.35, sr = sr, seed = seed xor 53'u64)
  mixAdd(result, slide, 0, 0.48)
  mixAdd(result, lock, int(0.022 * srF), 0.95)
  finalizeDryAtom(result, sr, targetPeak = 0.84, fadeInMs = 0.8, fadeOutMs = 24.0)

func synthHydraulicClunk*(durSec = 0.34, pitch = 1.0, sr = 48000, seed = 403'u64): seq[float64] =
  ## Heavy hydraulic actuator stop: damped iron valve thud + short oil-cavity knock.
  let srF = float64(sr)
  let n = max(128, int(round(durSec * srF)))
  result = strikeModal(ForgedSteelPlateBody, durSec, pitchScale = 0.68 * pitch, hardness = 0.72, sr = sr, seed = seed)
  result = filterBand(result, 48.0, 2600.0, srF)
  let detent = strikeModal(SteelLatchBody, 0.12, pitchScale = 0.78 * pitch, hardness = 1.0, sr = sr, seed = seed xor 61'u64)
  mixAdd(result, detent, int(0.008 * srF), 0.46)
  finalizeDryAtom(result, sr, targetPeak = 0.84, fadeInMs = 1.2, fadeOutMs = 35.0)

func synthPneumaticBurst*(durSec = 0.40, pitch = 1.0, sr = 48000, seed = 404'u64): seq[float64] =
  ## Compressed-air valve release hiss with decaying high-frequency nozzle pressure sweep.
  let srF = float64(sr)
  let n = max(128, int(round(durSec * srF)))
  result = newSeq[float64](n)
  var rng = initRng(seed)
  var lp = makeBq(sbLowpass, clamp(6800.0 * pitch, 1800.0, 12000.0), 0.707, srF)
  var hp = makeBq(sbHighpass, clamp(340.0 * pitch, 180.0, 1200.0), 0.707, srF)
  for i in 0 ..< n:
    let u = float64(i) / float64(max(1, n - 1))
    let env = clamp(u / 0.025, 0.0, 1.0) * exp(-u * 3.4)
    let x = rng.nextGauss() * env
    result[i] = lp.tick(hp.tick(x))
  let click = strikeModal(SteelLatchBody, 0.05, pitchScale = 1.4 * pitch, hardness = 0.9, sr = sr, seed = seed xor 71'u64)
  mixAdd(result, click, 0, 0.25)
  finalizeDryAtom(result, sr, targetPeak = 0.84, fadeInMs = 2.0, fadeOutMs = 45.0)

func synthSandSlide*(durSec = 3.5, coarse = 0.7, sr = 48000, seed = 405'u64): seq[float64] =
  ## High-speed tyre abrasion on desert salt/sand (granular grit + tread flutter).
  let srF = float64(sr)
  let n = max(256, int(round(durSec * srF)))
  var raw = newSeq[float64](n)
  var rng = initRng(seed)
  for i in 0 ..< n:
    let t = float64(i) / srF
    let flutter = 0.72 + 0.28 * sin(TwoPi * 29.0 * t + 0.5 * sin(TwoPi * 7.3 * t))
    raw[i] = rng.nextGauss() * flutter
  let body = filterBand(raw, 160.0, 1650.0, srF)
  let grit = filterBand(raw, 1200.0, 6200.0, srF)
  result = newSeq[float64](n)
  for i in 0 ..< n:
    result[i] = body[i] * 0.65 + grit[i] * (0.28 + 0.28 * clamp(coarse, 0.0, 1.0))
  finalizeDryAtom(result, sr, targetPeak = 0.84, fadeInMs = 40.0, fadeOutMs = 90.0)

func synthServoSweep*(durSec = 1.6, pitchStart = 0.7, pitchEnd = 1.4, sr = 48000, seed = 406'u64): seq[float64] =
  ## Mechanical actuator / gear-train drive sweep (tooth pulses + hydraulic whine + steel body).
  let srF = float64(sr)
  let n = max(256, int(round(durSec * srF)))
  var raw = newSeq[float64](n)
  var rng = initRng(seed)
  var toothPhase = 0.0
  var motorPhase = 0.0
  for i in 0 ..< n:
    let u = float64(i) / float64(max(1, n - 1))
    let env = clamp(u / 0.05, 0.0, 1.0) * clamp((1.0 - u) / 0.12, 0.0, 1.0)
    let p = pitchStart + (pitchEnd - pitchStart) * u
    toothPhase += (38.0 * p) / srF
    motorPhase += TwoPi * (165.0 * p) / srF
    var tooth = 0.0
    if toothPhase >= 1.0:
      toothPhase -= 1.0
      tooth = 0.85 + 0.30 * rng.nextSigned()
    let hum = (0.5 * sin(motorPhase) + 0.28 * sin(2.0 * motorPhase) + 0.18 * sin(3.0 * motorPhase))
    raw[i] = (tooth * 0.60 + hum * 0.25 + rng.nextGauss() * 0.38) * env

  result = filterBand(raw, 85.0, 5600.0, srF)
  finalizeDryAtom(result, sr, targetPeak = 0.84, fadeInMs = 20.0, fadeOutMs = 70.0)
