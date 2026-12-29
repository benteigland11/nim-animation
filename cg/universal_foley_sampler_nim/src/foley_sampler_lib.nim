## Hybrid Physical Foley Sampler & Physics-Driven Rig Audio Engine (48 kHz Stereo Nim).
##
## Combines real recorded dry foley atoms (WAV files) with physical DSP & Nim metaprogramming:
##   - Native 16-bit PCM WAV reader (mono or stereo -> normalized mono float64 atom)
##   - Cubic Hermite varispeed one-shot trigger with tone shaping (LP/HP), sub-slicing & stereo pan
##   - Overlap-add dual-grain velocity-driven texture engine (continuous motors, ratchets, scrapes)
##   - Physics-driven `synthesizeRigFromAtoms` bridge for articulated hinge velocity tracks
##   - Stereo 4-tap metallic/concrete acoustic room reflection glue + raised-cosine edge fades
##   - Compile-time checked `foleyCueSheet` Nim macro for clean declarative layering

import std/[json, macros, math, streams, strutils, tables]

const
  TwoPi = 2.0 * PI

type
  BiquadMode* = enum
    bmLowpass, bmHighpass, bmBandpass

  Biquad* = object
    b0, b1, b2, a1, a2: float64
    z1, z2: float64

  AudioAtom* = object
    name*: string
    sampleRate*: int
    samples*: seq[float64]

  FoleyBank* = object
    atoms*: Table[string, AudioAtom]

  FoleyCue* = object
    atomName*: string
    startSec*: float64
    rate*: float64           ## Varispeed playback ratio (0.35 = heavy pitched down, 1.4 = crisp high)
    pan*: float64            ## Stereo azimuth [-1.0 .. +1.0]
    gain*: float64           ## Amplitude multiplier
    lpHz*: float64           ## Optional low-pass cutoff Hz (<= 0 disables)
    hpHz*: float64           ## Optional high-pass cutoff Hz (<= 0 disables)
    sliceStartSec*: float64  ## Optional start offset inside atom (seconds)
    sliceDurSec*: float64    ## Optional max slice duration (<= 0 plays full atom)
    fadeInMs*: float64
    fadeOutMs*: float64

  FoleySheet* = object
    name*: string
    cues*: seq[FoleyCue]
    durationSec*: float64

  RigJointSample* = object
    timeSec*: float64
    speedRadS*: float64

  RigJointTrack* = object
    name*: string
    pan*: float64
    pitchRatio*: float64     ## Micro-detune per joint so mirrored mechanisms never phase-lock
    isHeavy*: bool
    samples*: seq[RigJointSample]

  RigAtomProfile* = object
    unlatchAtoms*: seq[string]
    lockLightAtoms*: seq[string]
    lockHeavyAtoms*: seq[string]
    pneumaticAtoms*: seq[string]
    motorTextureAtom*: string
    ratchetTextureAtom*: string
    baseRate*: float64
    motorGain*: float64
    ratchetGain*: float64
    impactGain*: float64
    pneumaticGain*: float64
    roomWet*: float64
    roomDecay*: float64

  StereoPcm* = object
    sampleRate*: int
    left*: seq[float64]
    right*: seq[float64]

  RngState = object
    s: uint64

  DelayLine = object
    buf: seq[float64]
    wIdx: int

# --- Deterministic PRNG & DSP Helpers ---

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

func updateBiquadCoeffs*(f: var Biquad, mode: BiquadMode, freqHz, q, sampleRate: float64) =
  ## Updates biquad filter coefficients in place without resetting state registers `z1`/`z2`,
  ## preventing zipper/click artifacts when modulating filter cutoff dynamically.
  let fc = clamp(freqHz, 18.0, sampleRate * 0.45)
  let qSafe = max(0.2, q)
  let w0 = TwoPi * fc / sampleRate
  let cw = cos(w0)
  let sw = sin(w0)
  let alpha = sw / (2.0 * qSafe)
  var b0, b1, b2, a0, a1, a2: float64
  case mode
  of bmLowpass:
    b0 = (1.0 - cw) * 0.5; b1 = 1.0 - cw; b2 = (1.0 - cw) * 0.5
    a0 = 1.0 + alpha; a1 = -2.0 * cw; a2 = 1.0 - alpha
  of bmHighpass:
    b0 = (1.0 + cw) * 0.5; b1 = -(1.0 + cw); b2 = (1.0 + cw) * 0.5
    a0 = 1.0 + alpha; a1 = -2.0 * cw; a2 = 1.0 - alpha
  of bmBandpass:
    b0 = alpha; b1 = 0.0; b2 = -alpha
    a0 = 1.0 + alpha; a1 = -2.0 * cw; a2 = 1.0 - alpha
  f.b0 = b0 / a0
  f.b1 = b1 / a0
  f.b2 = b2 / a0
  f.a1 = a1 / a0
  f.a2 = a2 / a0

func makeBiquad*(mode: BiquadMode, freqHz, q, sr: float64): Biquad =
  result = Biquad(z1: 0.0, z2: 0.0)
  result.updateBiquadCoeffs(mode, freqHz, q, sr)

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

func sampleHermite(buf: seq[float64], pos: float64): float64 {.inline.} =
  ## 4-point cubic Hermite interpolation for clean artifact-free varispeed pitch shifting.
  let n = buf.len
  if n == 0 or pos < 0.0 or pos >= float64(n - 1):
    return 0.0
  let i1 = int(floor(pos))
  let t = pos - float64(i1)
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

# --- Native 16-bit PCM WAV Atom Loader ---

proc loadWavAtom*(name, path: string): AudioAtom =
  ## Reads a 16-bit PCM RIFF/WAVE file (mono or stereo) into a normalized mono float64 atom.
  var fs = newFileStream(path, fmRead)
  if fs.isNil:
    raise newException(IOError, "Cannot open WAV atom: " & path)
  defer: fs.close()

  let riff = fs.readStr(4)
  if riff != "RIFF":
    raise newException(ValueError, "Not a RIFF WAV file: " & path)
  discard fs.readUint32()
  let wave = fs.readStr(4)
  if wave != "WAVE":
    raise newException(ValueError, "Missing WAVE header: " & path)

  var sr = 48000
  var channels = 1
  var bitsPerSample = 16
  var pcmSamples: seq[float64] = @[]

  while not fs.atEnd:
    let chunkId = fs.readStr(4)
    if chunkId.len < 4: break
    let chunkSize = int(fs.readUint32())
    if chunkId == "fmt ":
      let audioFmt = int(fs.readUint16())
      channels = int(fs.readUint16())
      sr = int(fs.readUint32())
      discard fs.readUint32()
      discard fs.readUint16()
      bitsPerSample = int(fs.readUint16())
      if audioFmt != 1 or bitsPerSample != 16:
        raise newException(ValueError, "Only 16-bit PCM WAV supported: " & path)
      let rem = chunkSize - 16
      if rem > 0:
        fs.setPosition(fs.getPosition() + rem)
    elif chunkId == "data":
      let nFrames = chunkSize div max(1, channels * 2)
      pcmSamples = newSeq[float64](nFrames)
      for i in 0 ..< nFrames:
        var acc = 0.0
        for ch in 0 ..< channels:
          let v = fs.readInt16()
          acc += float64(v) / 32768.0
        pcmSamples[i] = acc / float64(max(1, channels))
      break
    else:
      let skip = chunkSize + (chunkSize and 1)
      fs.setPosition(fs.getPosition() + skip)

  AudioAtom(name: name, sampleRate: sr, samples: pcmSamples)

func initBank*(): FoleyBank =
  FoleyBank(atoms: initTable[string, AudioAtom]())

func registerAtom*(bank: var FoleyBank, atom: AudioAtom) =
  bank.atoms[atom.name] = atom

proc loadAtomIntoBank*(bank: var FoleyBank, name, path: string) =
  bank.atoms[name] = loadWavAtom(name, path)

# --- Varispeed One-Shot & Granular Velocity-Tracked Renderers ---

func triggerAtom*(pcm: var StereoPcm, atom: AudioAtom, startSec: float64,
                  rate: float64 = 1.0, pan: float64 = 0.0, gain: float64 = 1.0,
                  lpHz: float64 = 0.0, hpHz: float64 = 0.0,
                  sliceStartSec: float64 = 0.0, sliceDurSec: float64 = 0.0,
                  fadeInMs: float64 = 3.0, fadeOutMs: float64 = 18.0) =
  ## Renders a real recorded audio atom with cubic Hermite varispeed pitch shifting,
  ## optional LP/HP tone shaping, sub-slicing, and constant-power stereo panning.
  if atom.samples.len < 4 or pcm.left.len == 0:
    return
  let srOut = float64(pcm.sampleRate)
  let srAtom = float64(max(8000, atom.sampleRate))
  let step = clamp(rate, 0.15, 4.0) * (srAtom / srOut)

  let srcStart = clamp(sliceStartSec * srAtom, 0.0, float64(atom.samples.len - 2))
  let srcEnd = if sliceDurSec > 0.005:
    min(float64(atom.samples.len - 1), srcStart + sliceDurSec * srAtom)
  else:
    float64(atom.samples.len - 1)
  if srcEnd <= srcStart + 2.0:
    return

  let iStart = max(0, int(round(startSec * srOut)))
  let outLenRaw = int(floor((srcEnd - srcStart) / step))
  let nSamp = min(pcm.left.len - iStart, outLenRaw)
  if nSamp <= 0:
    return

  let (gL, gR) = panGains(pan)
  let useLp = lpHz > 30.0
  let useHp = hpHz > 18.0
  var lpBq = if useLp: makeBiquad(bmLowpass, lpHz, 0.707, srOut) else: Biquad()
  var hpBq = if useHp: makeBiquad(bmHighpass, hpHz, 0.707, srOut) else: Biquad()
  let nIn = min(nSamp div 3, int(round(srOut * max(0.5, fadeInMs) / 1000.0)))
  let nOut = min(nSamp div 3, int(round(srOut * max(1.0, fadeOutMs) / 1000.0)))

  for i in 0 ..< nSamp:
    let srcPos = srcStart + float64(i) * step
    var s = sampleHermite(atom.samples, srcPos)
    if useHp: s = hpBq.tick(s)
    if useLp: s = lpBq.tick(s)
    var env = 1.0
    if nIn > 0 and i < nIn:
      env = 0.5 * (1.0 - cos(PI * float64(i) / float64(nIn)))
    if nOut > 0 and i >= (nSamp - nOut):
      let rem = nSamp - 1 - i
      env *= 0.5 * (1.0 - cos(PI * float64(rem) / float64(nOut)))
    let outVal = s * env * gain
    pcm.left[iStart + i] += outVal * gL
    pcm.right[iStart + i] += outVal * gR

func sampleJointSpeed(samples: seq[RigJointSample], tSec: float64): float64 {.inline.} =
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

func driveAtomTexture*(pcm: var StereoPcm, atom: AudioAtom, track: RigJointTrack,
                       baseRate: float64 = 1.0, speedPitchDepth: float64 = 0.18,
                       speedThreshold: float64 = 0.18, gain: float64 = 0.55,
                       grainDurSec: float64 = 0.28, seed: uint64 = 404'u64,
                       lpHz: float64 = 0.0, hpHz: float64 = 0.0) =
  ## Drives a continuous recorded audio atom (e.g. real hydraulic motor or steel ratchet loop)
  ## using 2-voice overlap-add granular varispeed controlled by measured hinge velocity `omega(t)`.
  ## Zero audible loop seams and natural speed-tracked mechanical density!
  if atom.samples.len < 64 or pcm.left.len == 0:
    return
  let srOut = float64(pcm.sampleRate)
  let srAtom = float64(max(8000, atom.sampleRate))
  let nSamples = pcm.left.len
  let writeRight = pcm.right.len >= nSamples
  let isCenterPan = abs(track.pan) < 1e-9
  let (gL, gR) = panGains(track.pan)
  var rng = initRng(seed)

  let usableLen = float64(atom.samples.len - 8)
  let grainSamples = max(64, int(round(clamp(grainDurSec, 0.06, 0.85) * srOut)))
  let maxStart = max(1.0, usableLen - float64(grainSamples) * max(1.0, baseRate * 1.35))

  let useLp = lpHz > 30.0
  let useHp = hpHz > 18.0
  var lpBq = if useLp: makeBiquad(bmLowpass, lpHz, 0.707, srOut) else: Biquad()
  var hpBq = if useHp: makeBiquad(bmHighpass, hpHz, 0.707, srOut) else: Biquad()

  # Two staggered Hanning-windowed granular playheads (180° out of phase -> constant power!)
  var gAge: array[2, int] = [0, grainSamples div 2]
  var gPos: array[2, float64] = [rng.nextUnit() * maxStart, rng.nextUnit() * maxStart]
  var speedSmooth = 0.0
  let smoothA = 1.0 - exp(-1.0 / (0.012 * srOut))

  for i in 0 ..< nSamples:
    let tSec = float64(i) / srOut
    let rawSpd = max(0.0, sampleJointSpeed(track.samples, tSec))
    speedSmooth += (rawSpd - speedSmooth) * smoothA
    let act = clamp((speedSmooth - speedThreshold * 0.35) / 2.8, 0.0, 1.25)
    let rate = clamp(baseRate * track.pitchRatio * (0.92 + speedPitchDepth * min(1.2, act)), 0.25, 3.0)
    let step = rate * (srAtom / srOut)

    var grainSum = 0.0
    for v in 0 ..< 2:
      if gAge[v] >= grainSamples:
        gAge[v] = 0
        gPos[v] = rng.nextUnit() * maxStart
      let u = float64(gAge[v]) / float64(grainSamples)
      let win = 0.5 * (1.0 - cos(TwoPi * u))
      if act > 0.004:
        var rPos = gPos[v]
        if rPos >= usableLen:
          rPos = rPos - usableLen * floor(rPos / usableLen)
        grainSum += sampleHermite(atom.samples, rPos) * win
      gPos[v] += step
      inc gAge[v]

    var outVal = if act > 0.004: grainSum * pow(min(1.0, act), 0.65) * gain else: 0.0
    if useHp: outVal = hpBq.tick(outVal)
    if useLp: outVal = lpBq.tick(outVal)

    if abs(outVal) > 1e-15:
      let vL = outVal * gL
      pcm.left[i] += vL
      if writeRight:
        if isCenterPan:
          pcm.right[i] += vL
        else:
          pcm.right[i] += outVal * gR

# --- Spatial Glue & Mastering Helpers ---

func applyAcousticSpace*(pcm: var StereoPcm, wet: float64 = 0.16, decay: float64 = 0.42,
                         dampHz: float64 = 5200.0) =
  ## Glues layered real foley atoms into one coherent stereo concrete/steel test-bay room.
  let w = clamp(wet, 0.0, 0.65)
  if w <= 0.001 or pcm.left.len == 0:
    return
  let sr = float64(pcm.sampleRate)
  let fb = clamp(decay, 0.08, 0.75)
  var d1 = initDelayLine(int(sr * 0.025))
  var d2 = initDelayLine(int(sr * 0.040))
  var d3 = initDelayLine(int(sr * 0.058))
  var d4 = initDelayLine(int(sr * 0.078))
  let t1 = sr * 0.0157
  let t2 = sr * 0.0271
  let t3 = sr * 0.0419
  let t4 = sr * 0.0587
  var lpL = makeBiquad(bmLowpass, dampHz, 0.65, sr)
  var lpR = makeBiquad(bmLowpass, dampHz * 0.92, 0.65, sr)
  var hpL = makeBiquad(bmHighpass, 34.0, 0.707, sr)
  var hpR = makeBiquad(bmHighpass, 34.0, 0.707, sr)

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

func applyAcousticSpaceDynamic*(pcm: var StereoPcm, wetPerSample: openArray[float64],
                                decay: float64 = 0.42, dampHz: float64 = 5200.0) =
  ## Time-varying FDN acoustic space whose wet level scales cleanly per sample
  ## (e.g. camera-distance scaled ambience so close-ups stay intimate while wide shots breathe).
  if pcm.left.len == 0 or wetPerSample.len < pcm.left.len:
    return
  let sr = float64(pcm.sampleRate)
  let fb = clamp(decay, 0.08, 0.75)
  var d1 = initDelayLine(int(sr * 0.025))
  var d2 = initDelayLine(int(sr * 0.040))
  var d3 = initDelayLine(int(sr * 0.058))
  var d4 = initDelayLine(int(sr * 0.078))
  let t1 = sr * 0.0157
  let t2 = sr * 0.0271
  let t3 = sr * 0.0419
  let t4 = sr * 0.0587
  var lpL = makeBiquad(bmLowpass, dampHz, 0.65, sr)
  var lpR = makeBiquad(bmLowpass, dampHz * 0.92, 0.65, sr)
  var hpL = makeBiquad(bmHighpass, 34.0, 0.707, sr)
  var hpR = makeBiquad(bmHighpass, 34.0, 0.707, sr)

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
    let w = clamp(wetPerSample[i], 0.0, 0.65)
    pcm.left[i] = hpL.tick(inL + w * tailL)
    pcm.right[i] = hpR.tick(inR + w * tailR)

func applyExteriorSlapback*(pcm: var StereoPcm, delayMs: float64 = 95.0,
                            wet: float64 = 0.16, dampHz: float64 = 3200.0) =
  ## Applies asymmetric stereo exterior wall/canyon slapback taps (primary + damped secondary
  ## cross-reflection) with band-limited air/surface absorption so low sub-bass stays tight.
  let w = clamp(wet, 0.0, 0.65)
  if w <= 0.001 or delayMs <= 5.0 or pcm.left.len == 0:
    return
  let sr = float64(pcm.sampleRate)
  let baseSec = clamp(delayMs, 10.0, 450.0) / 1000.0
  let dL1 = sr * (baseSec * 0.94)
  let dR1 = sr * (baseSec * 1.06)
  let dL2 = sr * (baseSec * 1.88)
  let dR2 = sr * (baseSec * 2.07)
  let maxSamp = int(ceil(dR2)) + 32
  var bufL = initDelayLine(maxSamp)
  var bufR = initDelayLine(maxSamp)
  var lpL = makeBiquad(bmLowpass, clamp(dampHz, 800.0, 9000.0), 0.707, sr)
  var lpR = makeBiquad(bmLowpass, clamp(dampHz * 0.93, 800.0, 9000.0), 0.707, sr)
  var hpL = makeBiquad(bmHighpass, 140.0, 0.707, sr)
  var hpR = makeBiquad(bmHighpass, 140.0, 0.707, sr)

  for i in 0 ..< pcm.left.len:
    let inL = pcm.left[i]
    let inR = pcm.right[i]
    let pL1 = bufL.readFrac(dL1)
    let pR1 = bufR.readFrac(dR1)
    let pL2 = bufR.readFrac(dL2)
    let pR2 = bufL.readFrac(dR2)
    bufL.push(inL)
    bufR.push(inR)
    let slapL = lpL.tick(hpL.tick(0.76 * pL1 + 0.24 * pR1 + 0.30 * pL2))
    let slapR = lpR.tick(hpR.tick(0.76 * pR1 + 0.24 * pL1 + 0.30 * pR2))
    pcm.left[i] = inL + w * slapL
    pcm.right[i] = inR + w * slapR

func applyEdgeFades*(pcm: var StereoPcm, fadeInMs: float64 = 10.0, fadeOutMs: float64 = 120.0) =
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

# --- High-Level Sheet & Physics-Rig Synthesizers ---

func addCue*(sheet: var FoleySheet, cue: FoleyCue) =
  sheet.cues.add cue
  let approxEnd = cue.startSec + (if cue.sliceDurSec > 0.0: cue.sliceDurSec / max(0.2, cue.rate) else: 0.75)
  if approxEnd > sheet.durationSec:
    sheet.durationSec = approxEnd

func renderFoleySheet*(bank: FoleyBank, sheet: FoleySheet, sampleRate: int = 48000,
                       tailSec: float64 = 0.55, roomWet: float64 = 0.16,
                       roomDecay: float64 = 0.42): StereoPcm =
  ## Renders a declarative `FoleySheet` of real varispeed audio atoms into 48 kHz stereo PCM.
  var maxSec = sheet.durationSec
  for cue in sheet.cues:
    if bank.atoms.hasKey(cue.atomName):
      let atom = bank.atoms[cue.atomName]
      let srcDur = if cue.sliceDurSec > 0.0: cue.sliceDurSec
                   else: max(0.0, float64(atom.samples.len) / float64(max(8000, atom.sampleRate)) - cue.sliceStartSec)
      let evEnd = cue.startSec + srcDur / clamp(cue.rate, 0.15, 4.0)
      if evEnd > maxSec: maxSec = evEnd

  let totalSec = max(0.25, maxSec + tailSec)
  let nSamples = int(round(totalSec * float64(sampleRate)))
  result = StereoPcm(sampleRate: sampleRate, left: newSeq[float64](nSamples), right: newSeq[float64](nSamples))

  for cue in sheet.cues:
    if bank.atoms.hasKey(cue.atomName):
      triggerAtom(result, bank.atoms[cue.atomName], cue.startSec, cue.rate, cue.pan, cue.gain,
                  cue.lpHz, cue.hpHz, cue.sliceStartSec, cue.sliceDurSec, cue.fadeInMs, cue.fadeOutMs)

  applyAcousticSpace(result, roomWet, roomDecay)
  applyEdgeFades(result, 10.0, 120.0)

func synthesizeRigFromAtoms*(bank: FoleyBank, profile: RigAtomProfile,
                             tracks: seq[RigJointTrack], totalSec: float64,
                             sampleRate: int = 48000, speedThreshold: float64 = 0.20,
                             seed: uint64 = 853'u64): StereoPcm =
  ## Drives real recorded foley atoms directly from measured rigid-body joint speed curves:
  ##   - Start of joint motion -> round-robin real steel unlatch atom
  ##   - During motion         -> granular varispeed real hydraulic motor + steel ratchet beds
  ##   - End of joint motion   -> velocity-scaled real metal clang/door slam + pneumatic release
  let sr = float64(sampleRate)
  let nSamples = max(1, int(round(max(0.25, totalSec) * sr)))
  result = StereoPcm(sampleRate: sampleRate, left: newSeq[float64](nSamples), right: newSeq[float64](nSamples))
  var rng = initRng(seed)

  let hasMotor = profile.motorTextureAtom.len > 0 and bank.atoms.hasKey(profile.motorTextureAtom)
  let hasRatchet = profile.ratchetTextureAtom.len > 0 and bank.atoms.hasKey(profile.ratchetTextureAtom)

  for tIdx, tr in tracks:
    # 1) Continuous real recorded hydraulic/motor + steel ratchet beds driven by hinge speed!
    if hasMotor and profile.motorGain > 0.005:
      driveAtomTexture(result, bank.atoms[profile.motorTextureAtom], tr,
                       profile.baseRate, 0.16, speedThreshold, profile.motorGain,
                       0.32, seed xor uint64((tIdx + 1) * 1009))
    if hasRatchet and profile.ratchetGain > 0.005:
      driveAtomTexture(result, bank.atoms[profile.ratchetTextureAtom], tr,
                       profile.baseRate * 0.92, 0.24, speedThreshold, profile.ratchetGain,
                       0.18, seed xor uint64((tIdx + 1) * 2027))

    # 2) Scan velocity envelope to trigger exact start-of-motion unlatches & end-stop lock-ins!
    var inMotion = false
    var motionStart = 0.0
    var peakSpd = 0.0
    var speedSmooth = 0.0
    let smoothA = 1.0 - exp(-1.0 / (0.008 * sr))
    var hitIdx = 0

    for i in 0 ..< nSamples:
      let tSec = float64(i) / sr
      let rawSpd = max(0.0, sampleJointSpeed(tr.samples, tSec))
      speedSmooth += (rawSpd - speedSmooth) * smoothA

      if not inMotion and speedSmooth > speedThreshold:
        inMotion = true
        motionStart = tSec
        peakSpd = speedSmooth
        if profile.unlatchAtoms.len > 0:
          let aName = profile.unlatchAtoms[(tIdx + hitIdx) mod profile.unlatchAtoms.len]
          if bank.atoms.hasKey(aName):
            let rJitter = 0.94 + 0.14 * rng.nextUnit()
            triggerAtom(result, bank.atoms[aName], tSec, profile.baseRate * tr.pitchRatio * rJitter,
                        tr.pan, profile.impactGain * 0.52, 0.0, 120.0, 0.0, 0.22, 2.0, 22.0)
        inc hitIdx
      elif inMotion:
        if speedSmooth > peakSpd: peakSpd = speedSmooth
        if speedSmooth < speedThreshold * 0.42 and (tSec - motionStart) > 0.08:
          inMotion = false
          let vGain = clamp(0.55 + 0.16 * peakSpd, 0.55, 1.15) * profile.impactGain
          let lockPool = if tr.isHeavy and profile.lockHeavyAtoms.len > 0: profile.lockHeavyAtoms
                         else: profile.lockLightAtoms
          if lockPool.len > 0:
            let aName = lockPool[(tIdx + hitIdx) mod lockPool.len]
            if bank.atoms.hasKey(aName):
              let rScale = (if tr.isHeavy: 0.72 else: 1.08) * tr.pitchRatio * (0.94 + 0.12 * rng.nextUnit())
              triggerAtom(result, bank.atoms[aName], tSec, profile.baseRate * rScale,
                          tr.pan, vGain, 0.0, 35.0, 0.0, 0.42, 2.0, 28.0)
          if tr.isHeavy and profile.pneumaticAtoms.len > 0 and profile.pneumaticGain > 0.01:
            let pName = profile.pneumaticAtoms[(tIdx + hitIdx) mod profile.pneumaticAtoms.len]
            if bank.atoms.hasKey(pName):
              let rScale = 0.85 + 0.24 * rng.nextUnit()
              triggerAtom(result, bank.atoms[pName], tSec + 0.015, profile.baseRate * rScale,
                          tr.pan, vGain * profile.pneumaticGain, 0.0, 450.0, 0.0, 0.26, 4.0, 32.0)
          inc hitIdx

  applyAcousticSpace(result, profile.roomWet, profile.roomDecay)
  applyEdgeFades(result, 10.0, 120.0)

# --- Compile-Time Nim Metaprogramming Macros ---

func atomKeyToIdentName(key: string): string =
  ## Converts `"cafe/cup_clink_soft"` or `"ratchet_wrench_1"` -> `"faCafeCupClinkSoft"`.
  result = "fa"
  var capNext = true
  for ch in key:
    if ch in {'a'..'z', 'A'..'Z', '0'..'9'}:
      if capNext and ch in {'a'..'z'}:
        result.add chr(ord(ch) - 32)
      else:
        result.add ch
      capNext = false
    else:
      capNext = true

func editDistanceCT*(a, b: string): int =
  let m = a.len
  let n = b.len
  var prev = newSeq[int](n + 1)
  var cur = newSeq[int](n + 1)
  for j in 0 .. n: prev[j] = j
  for i in 1 .. m:
    cur[0] = i
    for j in 1 .. n:
      let cost = if a[i - 1] == b[j - 1]: 0 else: 1
      cur[j] = min(min(prev[j] + 1, cur[j - 1] + 1), prev[j - 1] + cost)
    prev = cur
  prev[n]

func suggestAtomKeyCT*(query: string, keys: seq[string]): string =
  var best = ""
  var bestDist = high(int)
  for k in keys:
    let d = editDistanceCT(query, k)
    if d < bestDist:
      bestDist = d
      best = k
  best

proc extractCatalogKeysCT(catalogJson: string): seq[string] =
  let root = parseJson(catalogJson)
  if root.hasKey("packs") and root["packs"].kind == JObject:
    for packName, packObj in root["packs"].pairs:
      if packObj.hasKey("atoms") and packObj["atoms"].kind == JArray:
        for item in packObj["atoms"]:
          if item.kind == JString:
            result.add(packName & "/" & item.getStr())
          elif item.kind == JObject and item.hasKey("name"):
            result.add(packName & "/" & item["name"].getStr())
  elif root.hasKey("atoms") and root["atoms"].kind == JArray:
    for item in root["atoms"]:
      if item.kind == JString:
        result.add(item.getStr())
      elif item.kind == JObject and item.hasKey("name"):
        result.add(item["name"].getStr())

macro verifyAtomKeyCT*(keyLit: static[string], keys: static[seq[string]], catName: static[string]): string =
  ## Compile-time validates a string atom key against a bound catalog's keys, emitting
  ## a call-site compile error with a closest-match suggestion on typos.
  if keyLit notin keys:
    let guess = suggestAtomKeyCT(keyLit, keys)
    let hint = if guess.len > 0: " (did you mean '" & guess & "'?)" else: ""
    error("Unknown foley atom '" & keyLit & "' in " & catName & " catalog" & hint)
  result = newLit(keyLit)

macro bindFoleyCatalog*(enumIdent: untyped, catalogJson: static[string]): untyped =
  ## Parses a foley `catalog.json` or `manifest.json` at COMPILE TIME (`staticRead`) and
  ## generates:
  ##   - A typed Nim enum (`enumIdent`) with PascalCase identifiers (`faCafeCupClinkSoft`)
  ##     whose string values equal the exact atom keys (`"cafe/cup_clink_soft"`).
  ##   - Compile-time verified `resolveAtomKey` overloads for both typed enum values and
  ##     string literals (with closest-match typo suggestions at compile time!).
  let keys = extractCatalogKeysCT(catalogJson)
  if keys.len == 0:
    error("bindFoleyCatalog found 0 atoms in catalog JSON", enumIdent)

  var enumTy = newNimNode(nnkEnumTy)
  enumTy.add newEmptyNode()
  var seenIdents: seq[string] = @[]
  var keyArrNode = newNimNode(nnkBracket)

  for k in keys:
    var idName = atomKeyToIdentName(k)
    var suffix = 2
    while idName in seenIdents:
      idName = atomKeyToIdentName(k) & $suffix
      inc suffix
    seenIdents.add idName
    var fieldDef = newNimNode(nnkEnumFieldDef)
    fieldDef.add ident(idName)
    fieldDef.add newLit(k)
    enumTy.add fieldDef
    keyArrNode.add newLit(k)

  var typeDef = newNimNode(nnkTypeDef)
  typeDef.add newNimNode(nnkPostfix).add(ident("*"), enumIdent)
  typeDef.add newEmptyNode()
  typeDef.add enumTy
  var typeSec = newNimNode(nnkTypeSection).add(typeDef)

  let catNameLit = newLit(enumIdent.strVal)
  let keysConstName = ident(enumIdent.strVal & "Keys")

  let helperBlock = quote do:
    const `keysConstName`* = @`keyArrNode`

    func resolveAtomKey*(_: typedesc[`enumIdent`], atom: `enumIdent`): string {.inline.} =
      $atom

    template resolveAtomKey*(_: typedesc[`enumIdent`], keyLit: static[string]): string =
      verifyAtomKeyCT(keyLit, `keysConstName`, `catNameLit`)

  result = newStmtList(typeSec, helperBlock)

func buildCueStmtsCT(sSym: NimNode, body: NimNode, catalogType: NimNode): NimNode =
  result = newStmtList()
  let hasCat = catalogType.kind != nnkEmpty
  for stmt in body:
    if stmt.kind notin {nnkCommand, nnkCall} or stmt.len < 2:
      error("foleyCueSheet expects hit, hitFiltered, or sliceHit", stmt)
    let cmd = stmt[0].strVal
    let aNode = stmt[2]
    let atomExpr = if hasCat:
      quote do: resolveAtomKey(`catalogType`, `aNode`)
    else:
      quote do: string(`aNode`)
    case cmd
    of "hit":
      if stmt.len != 6: error("hit expects: hit tSec, atom, rate, pan, gain", stmt)
      let tE = stmt[1]; let rE = stmt[3]; let pE = stmt[4]; let gE = stmt[5]
      result.add quote do:
        doAssert float64(`tE`) >= 0.0, "hit time must be non-negative"
        doAssert float64(`rE`) > 0.1, "hit rate must be > 0.1"
        `sSym`.addCue FoleyCue(atomName: `atomExpr`, startSec: float64(`tE`),
                               rate: float64(`rE`), pan: float64(`pE`), gain: float64(`gE`),
                               fadeInMs: 3.0, fadeOutMs: 22.0)
    of "hitFiltered":
      if stmt.len != 8: error("hitFiltered expects: hitFiltered tSec, atom, rate, pan, gain, lpHz, hpHz", stmt)
      let tE = stmt[1]; let rE = stmt[3]; let pE = stmt[4]
      let gE = stmt[5]; let lpE = stmt[6]; let hpE = stmt[7]
      result.add quote do:
        doAssert float64(`tE`) >= 0.0, "hitFiltered time must be non-negative"
        `sSym`.addCue FoleyCue(atomName: `atomExpr`, startSec: float64(`tE`),
                               rate: float64(`rE`), pan: float64(`pE`), gain: float64(`gE`),
                               lpHz: float64(`lpE`), hpHz: float64(`hpE`),
                               fadeInMs: 3.0, fadeOutMs: 22.0)
    of "sliceHit":
      if stmt.len != 8: error("sliceHit expects: sliceHit tSec, atom, rate, pan, gain, sliceStartSec, sliceDurSec", stmt)
      let tE = stmt[1]; let rE = stmt[3]; let pE = stmt[4]
      let gE = stmt[5]; let ssE = stmt[6]; let sdE = stmt[7]
      result.add quote do:
        doAssert float64(`sdE`) > 0.005, "sliceDurSec must be > 0.005"
        `sSym`.addCue FoleyCue(atomName: `atomExpr`, startSec: float64(`tE`),
                               rate: float64(`rE`), pan: float64(`pE`), gain: float64(`gE`),
                               sliceStartSec: float64(`ssE`), sliceDurSec: float64(`sdE`),
                               fadeInMs: 4.0, fadeOutMs: 24.0)
    else:
      error("Unknown foleyCueSheet command: " & cmd, stmt)

macro foleyCueSheet*(sheetIdent: untyped, body: untyped): untyped =
  ## Declarative compile-time syntax-checked foley layering DSL (untyped string keys).
  let sSym = genSym(nskVar, "sheet")
  let nameLit = newLit(sheetIdent.strVal)
  let stmts = buildCueStmtsCT(sSym, body, newEmptyNode())
  result = quote do:
    let `sheetIdent` = block:
      var `sSym` = FoleySheet(name: `nameLit`)
      `stmts`
      `sSym`

macro foleyCueSheet*(sheetIdent: untyped, catalogType: untyped, body: untyped): untyped =
  ## Declarative COMPILE-TIME CATALOG-VERIFIED foley layering DSL:
  ## every atom (typed enum identifier OR string literal) is validated at compile time
  ## against `catalogType` (generated by `bindFoleyCatalog`), with closest-match typo hints!
  let sSym = genSym(nskVar, "sheet")
  let nameLit = newLit(sheetIdent.strVal)
  let stmts = buildCueStmtsCT(sSym, body, catalogType)
  result = quote do:
    let `sheetIdent` = block:
      var `sSym` = FoleySheet(name: `nameLit`)
      `stmts`
      `sSym`

macro defineRigAtomProfile*(profileIdent: untyped, catalogType: untyped, body: untyped): untyped =
  ## Compile-time catalog-verified `RigAtomProfile` DSL: verifies every unlatch, lock,
  ## pneumatic, motor, and ratchet atom against `catalogType` at compile time!
  let pSym = genSym(nskVar, "prof")
  var stmts = newStmtList()

  for stmt in body:
    if stmt.kind != nnkAsgn:
      error("defineRigAtomProfile expects `field = value` assignments", stmt)
    let k = stmt[0].strVal
    let v = stmt[1]
    if k in ["unlatchAtoms", "lockLightAtoms", "lockHeavyAtoms", "pneumaticAtoms"]:
      var items = newNimNode(nnkBracket)
      let seqNode = if v.kind == nnkPrefix and v[0].strVal == "@": v[1] else: v
      if seqNode.kind != nnkBracket:
        error(k & " expects a bracket list of atoms, e.g. @[faLatch, ...]", v)
      for el in seqNode:
        items.add quote do: resolveAtomKey(`catalogType`, `el`)
      let fld = ident(k)
      stmts.add quote do:
        `pSym`.`fld` = @`items`
    elif k in ["motorTextureAtom", "ratchetTextureAtom"]:
      let fld = ident(k)
      if v.kind == nnkStrLit and v.strVal.len == 0:
        stmts.add quote do:
          `pSym`.`fld` = ""
      else:
        stmts.add quote do:
          `pSym`.`fld` = resolveAtomKey(`catalogType`, `v`)
    else:
      let fld = ident(k)
      stmts.add quote do:
        `pSym`.`fld` = `v`

  result = quote do:
    let `profileIdent` = block:
      var `pSym` = RigAtomProfile(
        baseRate: 1.0, motorGain: 0.25, ratchetGain: 0.20,
        impactGain: 0.90, pneumaticGain: 0.40, roomWet: 0.14, roomDecay: 0.36
      )
      `stmts`
      `pSym`

# --- Unified Audio-Visual Acoustic Rig Model & Compile-Time `defineAcousticRig` DSL ---

type
  MotionSpace* = enum
    msLocalRelative, msWorldSpeed, msNormalizedLoad

  AcousticSurface* = enum
    surfDrySteel, surfTitanium, surfWetConcrete, surfDryConcrete, surfWood, surfGravel, surfAir

  GrainLayerSpec* = object
    atomKey*: string
    rate*: float64
    gain*: float64
    grainSec*: float64
    pitchDepth*: float64
    lpHz*: float64
    hpHz*: float64

  ActuatorVoiceSpec* = object
    id*: string
    space*: MotionSpace
    isPulseAir*: bool
    isCustomEngine*: bool
    customGain*: float64
    grains*: seq[GrainLayerSpec]
    airAtoms*: seq[string]
    airTailAtom*: string
    airGain*: float64
    gateStartSec*: float64
    gateRampSec*: float64
    speedThreshold*: float64

  ContactLayerSpec* = object
    atomKeys*: seq[string]
    rate*: float64
    gain*: float64
    spanSec*: float64
    offsetSec*: float64
    delaySec*: float64
    lpHz*: float64
    hpHz*: float64
    minImpulse*: float64

  ContactVoiceSpec* = object
    id*: string
    fromSurface*: AcousticSurface
    toSurface*: AcousticSurface
    layers*: seq[ContactLayerSpec]
    seismicGain*: float64
    splashGain*: float64
    splashRate*: float64
    splashSpanSec*: float64
    splashDelaySec*: float64
    splashAtoms*: seq[string]

  AmbienceBedSpec* = object
    atomKey*: string
    rate*: float64
    gain*: float64
    lpHz*: float64
    hpHz*: float64
    sliceDurSec*: float64
    overlapStepSec*: float64
    endSec*: float64

  AcousticRigSpec* = object
    name*: string
    groundSurface*: AcousticSurface
    roomWet*: float64
    roomDecay*: float64
    roomDampHz*: float64
    rangeRefM*: float64
    rangeOffsetM*: float64
    cutFadeMs*: float64
    duckActuatorsDb*: float64
    duckAmbienceDb*: float64
    slapbackDelayMs*: float64
    slapbackWet*: float64
    distanceWetScale*: float64
    ambience*: seq[AmbienceBedSpec]
    actuators*: Table[string, ActuatorVoiceSpec]
    contacts*: Table[string, ContactVoiceSpec]

func rigRangeGain*(rig: AcousticRigSpec, distM: float64): float64 {.inline.} =
  rig.rangeRefM / (rig.rangeOffsetM + max(0.5, distM))

func rigAirCutoffHz*(distM: float64): float64 {.inline.} =
  clamp(14000.0 * exp(-max(0.0, distM - 1.2) / 18.0) + 3200.0, 4200.0, 14500.0)

func addSeismicShock*(pcm: var StereoPcm, startSec, pan, gain: float64,
                      bodyLowHz: float64 = 58.0, bodyMidHz: float64 = 112.0,
                      decaySec: float64 = 0.068, seed: uint64 = 0xB4EA47A7E4'u64) =
  ## Rigid non-sweeping multi-ton structural impact shock (zero 808 pitch-drop bounce).
  let sr = float64(pcm.sampleRate)
  let iStart = max(0, int(round(startSec * sr)))
  let nSamp = min(pcm.left.len - iStart, int(round(max(0.10, decaySec * 4.2) * sr)))
  if nSamp <= 0: return
  let (gL, gR) = panGains(pan)
  var subLp = makeBiquad(bmLowpass, clamp(bodyMidHz * 1.06, 80.0, 220.0), 0.90, sr)
  var body1 = makeBiquad(bmBandpass, clamp(bodyLowHz, 35.0, 140.0), 2.3, sr)
  var body2 = makeBiquad(bmBandpass, clamp(bodyMidHz, 70.0, 240.0), 2.4, sr)
  let pulseSamp = max(8, int(round(0.0045 * sr)))
  var env = 1.0
  let dec = exp(-1.0 / (max(0.015, decaySec) * sr))
  var rng = initRng(seed)
  for i in 0 ..< nSamp:
    let rnd = 2.0 * rng.nextUnit() - 1.0
    let fPulse = if i < pulseSamp: sin(PI * float64(i) / float64(pulseSamp)) * 5.5 else: 0.0
    let exc = fPulse + rnd * (if i < pulseSamp * 3: 0.55 else: 0.0)
    let low = subLp.tick(exc) * 2.2 + body1.tick(exc) * 2.8 + body2.tick(exc) * 1.9
    let s = tanh(low * 0.85) * env * gain * 0.55
    env *= dec
    pcm.left[iStart + i] += s * gL
    pcm.right[iStart + i] += s * gR

proc renderAcousticRigStage*(rig: AcousticRigSpec, bank: FoleyBank,
                             controlsJson, impactsJson: JsonNode,
                             totalSamples: int, sampleRate: int = 48000,
                             customActuators: Table[string, seq[float64]] = initTable[string, seq[float64]](),
                             strictIds: bool = true,
                             baseSeed: uint64 = 371'u64): tuple[pcm: StereoPcm, counts: CountTable[string]] =
  ## Renders a complete physics-synced 3D stage (`controlsJson` + `impactsJson`) directly from
  ## a compile-time validated `AcousticRigSpec` (eliminating hand-written mixer switchboards).
  let sr = float64(sampleRate)
  let totalSec = float64(totalSamples) / sr
  var ambienceBus = StereoPcm(sampleRate: sampleRate, left: newSeq[float64](totalSamples), right: newSeq[float64](totalSamples))
  var engineBus = StereoPcm(sampleRate: sampleRate, left: newSeq[float64](totalSamples), right: newSeq[float64](totalSamples))
  var actuatorBus = StereoPcm(sampleRate: sampleRate, left: newSeq[float64](totalSamples), right: newSeq[float64](totalSamples))
  var contactBus = StereoPcm(sampleRate: sampleRate, left: newSeq[float64](totalSamples), right: newSeq[float64](totalSamples))
  var seismicBus = StereoPcm(sampleRate: sampleRate, left: newSeq[float64](totalSamples), right: newSeq[float64](totalSamples))

  # Optional per-sample camera distance accumulator for distance-scaled spatial wet
  let trackCamDist = rig.distanceWetScale > 0.001
  var camDistSum = if trackCamDist: newSeq[float64](totalSamples) else: @[]
  var camDistCnt = if trackCamDist: newSeq[int32](totalSamples) else: @[]

  # 1. Continuous stereo environment / weather / surface beds -> ambienceBus
  for bIdx, bed in rig.ambience:
    if not bank.atoms.hasKey(bed.atomKey):
      continue
    let endLimit = if bed.endSec > 0.0: min(totalSec, bed.endSec) else: totalSec
    if bed.overlapStepSec > 0.05:
      var t = 0.0
      var stepIdx = 0
      while t < endLimit:
        let pan = if ((stepIdx + bIdx) mod 2 == 0): -0.32 else: 0.32
        ambienceBus.triggerAtom(bank.atoms[bed.atomKey], t, bed.rate + 0.05 * float64(stepIdx mod 2),
                                pan, bed.gain, lpHz = bed.lpHz, hpHz = bed.hpHz,
                                sliceStartSec = 0.0, sliceDurSec = bed.sliceDurSec,
                                fadeInMs = 360.0, fadeOutMs = 420.0)
        t += bed.overlapStepSec
        inc stepIdx
    else:
      let pan = if (bIdx mod 2 == 0): -0.22 else: 0.22
      ambienceBus.triggerAtom(bank.atoms[bed.atomKey], 0.0, bed.rate, pan, bed.gain,
                              lpHz = bed.lpHz, hpHz = bed.hpHz,
                              sliceStartSec = 0.0, sliceDurSec = min(endLimit, bed.sliceDurSec),
                              fadeInMs = 40.0, fadeOutMs = 480.0)

  # 2. Physics-driven actuators -> engineBus (custom engines) & actuatorBus (granular/air)
  let cutFadeMsEff = if rig.cutFadeMs > 0.0: rig.cutFadeMs else: 6.0
  let cutSlewTauSec = max(0.0008, (cutFadeMsEff / 1000.0) * 0.42)
  let cutSlewAlpha = 1.0 - exp(-1.0 / (cutSlewTauSec * sr))
  var seed = baseSeed
  if not controlsJson.isNil and controlsJson.kind == JObject:
    for key, rows in controlsJson.pairs:
      let baseName = key.split('.')[0]
      if not rig.actuators.hasKey(baseName):
        if strictIds:
          raise newException(ValueError, "Undeclared acoustic actuator '" & baseName & "' in rig " & rig.name)
        else:
          continue
      let spec = rig.actuators[baseName]

      if spec.isPulseAir:
        var active = false
        var airIdx = 0
        for row in rows.items:
          let t = float64(row[0].getInt) / sr
          let v = row[1].getFloat
          let pan = clamp(row[2].getFloat * 1.35, -1.0, 1.0)
          let d = row[3].getFloat
          if not active and v > 0.22:
            active = true
            let g = rigRangeGain(rig, d) * (spec.airGain + 0.22 * v)
            if spec.airAtoms.len > 0:
              let ak = spec.airAtoms[airIdx mod spec.airAtoms.len]
              if bank.atoms.hasKey(ak):
                actuatorBus.triggerAtom(bank.atoms[ak], t, 0.86 + 0.12 * float64(airIdx mod 3), pan, g,
                                        lpHz = rigAirCutoffHz(d), hpHz = 360.0, fadeInMs = 8.0, fadeOutMs = 65.0)
            if spec.airTailAtom.len > 0 and bank.atoms.hasKey(spec.airTailAtom):
              actuatorBus.triggerAtom(bank.atoms[spec.airTailAtom], t + 0.04, 0.78, pan, g * 0.48,
                                      lpHz = 6200.0, hpHz = 450.0, sliceStartSec = 0.1, sliceDurSec = 0.55,
                                      fadeInMs = 25.0, fadeOutMs = 140.0)
            inc airIdx
          elif active and v < 0.10:
            active = false
        inc seed
        continue

      let sideDetune = if key.endsWith(".L"): 0.972 elif key.endsWith(".R"): 1.028 else: 1.0
      var tr = RigJointTrack(name: key, pitchRatio: sideDetune)
      # Mono staging buffer (`right: @[]`) avoids allocating & writing unused stereo voice memory
      var voice = StereoPcm(sampleRate: sampleRate, left: newSeq[float64](totalSamples), right: @[])

      for row in rows.items:
        let t = float64(row[0].getInt) / sr
        var v = row[1].getFloat
        if spec.gateStartSec > 0.0 and t < spec.gateStartSec:
          let rSpan = max(0.01, spec.gateRampSec)
          v *= clamp((t - (spec.gateStartSec - rSpan)) / rSpan, 0.0, 1.0)
        tr.samples.add RigJointSample(timeSec: t, speedRadS: v)

      if spec.isCustomEngine:
        if customActuators.hasKey(baseName):
          let srcBuf = customActuators[baseName]
          let nCopy = min(voice.left.len, srcBuf.len)
          for i in 0 ..< nCopy:
            voice.left[i] = srcBuf[i]
      else:
        let actThresh = if spec.speedThreshold > 0.0: spec.speedThreshold else: 0.18
        for gIdx, gl in spec.grains:
          if bank.atoms.hasKey(gl.atomKey):
            voice.driveAtomTexture(bank.atoms[gl.atomKey], tr, baseRate = gl.rate,
                                   speedPitchDepth = gl.pitchDepth,
                                   speedThreshold = actThresh,
                                   gain = gl.gain, grainDurSec = gl.grainSec,
                                   seed = seed xor uint64((gIdx + 1) * 131),
                                   lpHz = gl.lpHz, hpHz = gl.hpHz)

      let initCutHz = if rows.len > 0: rigAirCutoffHz(rows[0][3].getFloat) else: 7200.0
      var lpState = makeBiquad(bmLowpass, initCutHz, 0.707, sr)
      var hpState = makeBiquad(bmHighpass, if spec.isCustomEngine: 34.0 else: 65.0, 0.707, sr)
      var smoothCutHz = initCutHz
      var curGainL = 0.0
      var curGainR = 0.0
      var gainInit = false

      for j in 0 ..< rows.len:
        let first = rows[j][0].getInt
        let nxt = min(j + 1, rows.len - 1)
        let last = if j == nxt: totalSamples else: rows[nxt][0].getInt
        let dA = rows[j][3].getFloat
        let dB = rows[nxt][3].getFloat
        let panA = clamp(rows[j][2].getFloat * 1.35, -1.0, 1.0)
        let panB = clamp(rows[nxt][2].getFloat * 1.35, -1.0, 1.0)
        let mulA = if spec.isCustomEngine: spec.customGain * rows[j][1].getFloat else: 1.0
        let mulB = if spec.isCustomEngine: spec.customGain * rows[nxt][1].getFloat else: 1.0
        let lvlA = rigRangeGain(rig, dA) * mulA
        let lvlB = rigRangeGain(rig, dB) * mulB
        let (aL, aR) = (lvlA * cos((panA + 1.0) * (PI / 4.0)), lvlA * sin((panA + 1.0) * (PI / 4.0)))
        let (bL, bR) = (lvlB * cos((panB + 1.0) * (PI / 4.0)), lvlB * sin((panB + 1.0) * (PI / 4.0)))
        if not gainInit:
          curGainL = aL
          curGainR = aR
          gainInit = true
        # Update biquad coefficients in place without resetting z1/z2 (zero 30 Hz zipper clicks!)
        let targetCutHz = rigAirCutoffHz(dA)
        smoothCutHz += (targetCutHz - smoothCutHz) * 0.35
        lpState.updateBiquadCoeffs(bmLowpass, smoothCutHz, 0.707, sr)
        let isCutJump = (abs(dB - dA) > 1.5) or (abs(panB - panA) > 0.55)
        let denom = float64(max(1, last - first))
        for i in first ..< min(last, voice.left.len):
          let u = float64(i - first) / denom
          if trackCamDist:
            camDistSum[i] += (if isCutJump: dA else: dA + (dB - dA) * u)
            inc camDistCnt[i]
          let tgtL = if isCutJump: aL else: aL + (bL - aL) * u
          let tgtR = if isCutJump: aR else: aR + (bR - aR) * u
          curGainL += (tgtL - curGainL) * cutSlewAlpha
          curGainR += (tgtR - curGainR) * cutSlewAlpha
          let s = lpState.tick(hpState.tick(voice.left[i]))
          if spec.isCustomEngine:
            engineBus.left[i] += s * curGainL
            engineBus.right[i] += s * curGainR
          else:
            actuatorBus.left[i] += s * curGainL
            actuatorBus.right[i] += s * curGainR
      inc seed

  # 3. Physics-synced mechanical contacts -> contactBus & seismicBus
  var emitted = initCountTable[string]()
  const PitchCycle = [1.0, 0.94, 1.05, 0.97, 1.07, 0.90, 1.02]
  if not impactsJson.isNil and impactsJson.kind == JArray:
    for e in impactsJson.items:
      let name = e["id"].getStr
      if not rig.contacts.hasKey(name):
        if strictIds:
          raise newException(ValueError, "Undeclared acoustic contact '" & name & "' in rig " & rig.name)
        else:
          continue
      let spec = rig.contacts[name]
      let idx = emitted[name]
      let d = e["distance"].getFloat
      let t = float64(e["tick"].getInt) / sr + d / 343.0
      let pan = clamp(e["pan"].getFloat * 1.35, -1.0, 1.0)
      let impulse = e["impulse"].getFloat
      let level = rigRangeGain(rig, d) * pow(max(0.05, impulse), 0.42)
      let pitch = PitchCycle[idx mod PitchCycle.len]
      let cutAir = rigAirCutoffHz(d)

      for lyr in spec.layers:
        if impulse < lyr.minImpulse or lyr.atomKeys.len == 0:
          continue
        let ak = lyr.atomKeys[idx mod lyr.atomKeys.len]
        if not bank.atoms.hasKey(ak):
          continue
        let lpFinal = if lyr.lpHz > 30.0: min(lyr.lpHz, cutAir) else: cutAir
        let hpFinal = if lyr.hpHz > 18.0: lyr.hpHz else: 35.0
        contactBus.triggerAtom(bank.atoms[ak], t + lyr.delaySec, lyr.rate * pitch, pan,
                               lyr.gain * level, lpHz = lpFinal, hpHz = hpFinal,
                               sliceStartSec = lyr.offsetSec, sliceDurSec = lyr.spanSec,
                               fadeInMs = 0.8, fadeOutMs = 18.0)

      if spec.splashGain > 0.0 and spec.splashAtoms.len > 0 and
         (spec.toSurface == surfWetConcrete or rig.groundSurface == surfWetConcrete):
        let sk = spec.splashAtoms[idx mod spec.splashAtoms.len]
        if bank.atoms.hasKey(sk):
          contactBus.triggerAtom(bank.atoms[sk], t + spec.splashDelaySec, spec.splashRate * pitch, pan,
                                 spec.splashGain * level, lpHz = cutAir, hpHz = 310.0,
                                 sliceStartSec = 0.0, sliceDurSec = spec.splashSpanSec,
                                 fadeInMs = 1.0, fadeOutMs = 22.0)

      if spec.seismicGain > 0.0:
        addSeismicShock(seismicBus, t, pan, level * spec.seismicGain, seed = baseSeed xor uint64((idx + 1) * 997))

      emitted.inc name

  # 4. 5-Bus mixdown with contact+seismic sidechain ducking (5 ms attack, 90 ms release)
  var bus = StereoPcm(
    sampleRate: sampleRate,
    left: newSeq[float64](totalSamples),
    right: newSeq[float64](totalSamples)
  )
  let useDuck = (rig.duckActuatorsDb < -0.01) or (rig.duckAmbienceDb < -0.01)
  let atkCoeff = 1.0 - exp(-1.0 / (0.005 * sr))
  let relCoeff = 1.0 - exp(-1.0 / (0.090 * sr))
  var sideEnv = 0.0

  for i in 0 ..< totalSamples:
    var gAct = 1.0
    var gAmb = 1.0
    if useDuck:
      let detL = abs(contactBus.left[i] + seismicBus.left[i])
      let detR = abs(contactBus.right[i] + seismicBus.right[i])
      let det = max(detL, detR)
      if det > sideEnv:
        sideEnv += (det - sideEnv) * atkCoeff
      else:
        sideEnv += (det - sideEnv) * relCoeff
      let over = max(0.0, sideEnv - 0.03)
      let duckAmt = if over > 0.0: tanh(over / 0.18) else: 0.0
      if rig.duckActuatorsDb < -0.01:
        gAct = pow(10.0, (rig.duckActuatorsDb * duckAmt) / 20.0)
      if rig.duckAmbienceDb < -0.01:
        gAmb = pow(10.0, (rig.duckAmbienceDb * duckAmt) / 20.0)
    bus.left[i] = ambienceBus.left[i] * gAmb + engineBus.left[i] +
                  actuatorBus.left[i] * gAct + contactBus.left[i] + seismicBus.left[i]
    bus.right[i] = ambienceBus.right[i] * gAmb + engineBus.right[i] +
                   actuatorBus.right[i] * gAct + contactBus.right[i] + seismicBus.right[i]

  # 5. Exterior canyon/wall slapback + FDN acoustic space (optional distance-scaled wet)
  if rig.slapbackWet > 0.001 and rig.slapbackDelayMs > 5.0:
    let slapDamp = if rig.roomDampHz > 0.0: min(rig.roomDampHz, 3400.0) else: 3200.0
    bus.applyExteriorSlapback(delayMs = rig.slapbackDelayMs, wet = rig.slapbackWet,
                              dampHz = slapDamp)

  if trackCamDist and rig.roomWet > 0.001:
    let dRef = max(1.0, rig.rangeRefM)
    var wetCurve = newSeq[float64](totalSamples)
    var dSmooth = dRef
    let dAlpha = 1.0 - exp(-1.0 / (0.025 * sr))
    for i in 0 ..< totalSamples:
      let dInst = if camDistCnt[i] > 0: camDistSum[i] / float64(camDistCnt[i]) else: dSmooth
      dSmooth += (dInst - dSmooth) * dAlpha
      let distFactor = clamp(dSmooth / dRef, 0.25, 2.5)
      let wetMult = max(0.15, 1.0 + rig.distanceWetScale * (distFactor - 1.0) * 0.65)
      wetCurve[i] = clamp(rig.roomWet * wetMult, 0.0, 0.65)
    bus.applyAcousticSpaceDynamic(wetCurve, decay = rig.roomDecay, dampHz = rig.roomDampHz)
  else:
    bus.applyAcousticSpace(wet = rig.roomWet, decay = rig.roomDecay, dampHz = rig.roomDampHz)

  bus.applyEdgeFades(22.0, 260.0)
  (pcm: bus, counts: emitted)

func stripPrefixLower(symName, pfx: string): string =
  ## `"avPump"` with `"av"` -> `"pump"`, `"evRoofLock"` with `"ev"` -> `"roofLock"`.
  if symName.len > pfx.len and symName.startsWith(pfx):
    let rest = symName[pfx.len .. ^1]
    if rest[0] in {'A'..'Z'}:
      return chr(ord(rest[0]) + 32) & rest[1 .. ^1]
    return rest
  symName

macro defineAcousticRig*(rigIdent: untyped, catalogType: untyped, body: untyped): untyped =
  ## Unified compile-time Audio-Visual Rig DSL:
  ## Generates BOTH typed enums (`<Rig>Actuator*`, `<Rig>Contact*`) for the 3D physics
  ## simulation AND the complete compile-time atom-verified `AcousticRigSpec` (`<Rig>*`)
  ## consumed by `renderAcousticRigStage`.
  let rSym = genSym(nskVar, "rig")
  let rigNameLit = newLit(rigIdent.strVal)
  let actEnumIdent = ident(rigIdent.strVal & "Actuator")
  let conEnumIdent = ident(rigIdent.strVal & "Contact")

  var actEnumTy = newNimNode(nnkEnumTy).add(newEmptyNode())
  var conEnumTy = newNimNode(nnkEnumTy).add(newEmptyNode())
  var actCount = 0
  var conCount = 0
  var stmts = newStmtList()

  for topStmt in body:
    if topStmt.kind notin {nnkCall, nnkCommand}:
      error("defineAcousticRig expects environment, actuator, or contact blocks", topStmt)
    let kindStr = topStmt[0].strVal
    case kindStr
    of "environment":
      let blk = topStmt[^1]
      for es in blk:
        if es.kind == nnkAsgn:
          let k = es[0].strVal
          let v = es[1]
          case k
          of "ground":
            stmts.add quote do:
              `rSym`.groundSurface = `v`
          of "roomWet":
            stmts.add quote do:
              `rSym`.roomWet = float64(`v`)
          of "roomDecay":
            stmts.add quote do:
              `rSym`.roomDecay = float64(`v`)
          of "roomDampHz":
            stmts.add quote do:
              `rSym`.roomDampHz = float64(`v`)
          of "rangeRefM":
            stmts.add quote do:
              `rSym`.rangeRefM = float64(`v`)
          of "rangeOffsetM":
            stmts.add quote do:
              `rSym`.rangeOffsetM = float64(`v`)
          of "cutFadeMs":
            stmts.add quote do:
              `rSym`.cutFadeMs = float64(`v`)
          of "duckActuatorsDb":
            stmts.add quote do:
              `rSym`.duckActuatorsDb = float64(`v`)
          of "duckAmbienceDb":
            stmts.add quote do:
              `rSym`.duckAmbienceDb = float64(`v`)
          of "slapbackDelayMs":
            stmts.add quote do:
              `rSym`.slapbackDelayMs = float64(`v`)
          of "slapbackWet":
            stmts.add quote do:
              `rSym`.slapbackWet = float64(`v`)
          of "distanceWetScale":
            stmts.add quote do:
              `rSym`.distanceWetScale = float64(`v`)
          else: error("Unknown environment field: " & k, es)
        elif es.kind in {nnkCommand, nnkCall} and es[0].strVal == "ambience":
          let aAtom = es[1]
          var rateE = newLit(1.0); var gainE = newLit(0.06); var lpE = newLit(5200.0); var hpE = newLit(180.0)
          var durE = newLit(3.0); var stepE = newLit(2.25); var endE = newLit(0.0)
          for k in 2 ..< es.len:
            if es[k].kind == nnkExprEqExpr:
              case es[k][0].strVal
              of "rate": rateE = es[k][1]
              of "gain": gainE = es[k][1]
              of "lpHz": lpE = es[k][1]
              of "hpHz": hpE = es[k][1]
              of "dur": durE = es[k][1]
              of "step": stepE = es[k][1]
              of "endSec": endE = es[k][1]
              else: error("Unknown ambience option: " & es[k][0].strVal, es[k])
          stmts.add quote do:
            `rSym`.ambience.add AmbienceBedSpec(
              atomKey: resolveAtomKey(`catalogType`, `aAtom`),
              rate: float64(`rateE`), gain: float64(`gainE`),
              lpHz: float64(`lpE`), hpHz: float64(`hpE`),
              sliceDurSec: float64(`durE`), overlapStepSec: float64(`stepE`),
              endSec: float64(`endE`)
            )
        else:
          error("Unexpected statement inside environment block", es)

    of "actuator":
      let symNode = topStmt[1]
      let symName = symNode.strVal
      let wireId = stripPrefixLower(symName, "av")
      var fDef = newNimNode(nnkEnumFieldDef).add(ident(symName), newLit(wireId))
      actEnumTy.add fDef
      inc actCount

      let aSym = genSym(nskVar, "actSpec")
      let wireLit = newLit(wireId)
      var aStmts = newStmtList()
      var hasBody = topStmt[^1].kind == nnkStmtList
      let optEnd = if hasBody: topStmt.len - 1 else: topStmt.len

      for k in 2 ..< optEnd:
        if topStmt[k].kind == nnkExprEqExpr:
          let ok = topStmt[k][0].strVal
          let ov = topStmt[k][1]
          case ok
          of "space":
            aStmts.add quote do:
              `aSym`.space = `ov`
          of "pulseAir":
            aStmts.add quote do:
              `aSym`.isPulseAir = bool(`ov`)
          of "customEngine":
            aStmts.add quote do:
              `aSym`.isCustomEngine = bool(`ov`)
          of "customGain":
            aStmts.add quote do:
              `aSym`.customGain = float64(`ov`)
          of "gateStartSec":
            aStmts.add quote do:
              `aSym`.gateStartSec = float64(`ov`)
          of "gateRampSec":
            aStmts.add quote do:
              `aSym`.gateRampSec = float64(`ov`)
          of "speedThreshold":
            aStmts.add quote do:
              `aSym`.speedThreshold = float64(`ov`)
          else: error("Unknown actuator option: " & ok, topStmt[k])

      if hasBody:
        for bs in topStmt[^1]:
          if bs.kind in {nnkCommand, nnkCall} and bs[0].strVal == "grain":
            let gAtom = bs[1]
            var rateE = newLit(1.0); var gainE = newLit(0.22); var grE = newLit(0.32); var pdE = newLit(0.20)
            var lpE = newLit(0.0); var hpE = newLit(0.0)
            for k in 2 ..< bs.len:
              if bs[k].kind == nnkExprEqExpr:
                case bs[k][0].strVal
                of "rate": rateE = bs[k][1]
                of "gain": gainE = bs[k][1]
                of "grainSec": grE = bs[k][1]
                of "pitchDepth": pdE = bs[k][1]
                of "lpHz": lpE = bs[k][1]
                of "hpHz": hpE = bs[k][1]
                else: error("Unknown grain option: " & bs[k][0].strVal, bs[k])
            aStmts.add quote do:
              `aSym`.grains.add GrainLayerSpec(
                atomKey: resolveAtomKey(`catalogType`, `gAtom`),
                rate: float64(`rateE`), gain: float64(`gainE`),
                grainSec: float64(`grE`), pitchDepth: float64(`pdE`),
                lpHz: float64(`lpE`), hpHz: float64(`hpE`)
              )
          elif bs.kind in {nnkCommand, nnkCall} and bs[0].strVal == "airPool":
            let listNode = if bs[1].kind == nnkPrefix and bs[1][0].strVal == "@": bs[1][1] else: bs[1]
            var airItems = newNimNode(nnkBracket)
            for el in listNode:
              airItems.add quote do: resolveAtomKey(`catalogType`, `el`)
            var tailStmt = newEmptyNode()
            var airGainE = newLit(0.28)
            for k in 2 ..< bs.len:
              if bs[k].kind == nnkExprEqExpr:
                case bs[k][0].strVal
                of "tail":
                  let tNode = bs[k][1]
                  tailStmt = quote do:
                    `aSym`.airTailAtom = resolveAtomKey(`catalogType`, `tNode`)
                of "gain": airGainE = bs[k][1]
                else: error("Unknown airPool option: " & bs[k][0].strVal, bs[k])
            aStmts.add quote do:
              `aSym`.airAtoms = @`airItems`
              `aSym`.airGain = float64(`airGainE`)
            if tailStmt.kind != nnkEmpty: aStmts.add tailStmt
          else:
            error("Unexpected statement inside actuator block", bs)

      stmts.add quote do:
        block:
          var `aSym` = ActuatorVoiceSpec(id: `wireLit`, space: msLocalRelative, customGain: 0.85, airGain: 0.28)
          `aStmts`
          `rSym`.actuators[`wireLit`] = `aSym`

    of "contact":
      let symNode = topStmt[1]
      let symName = symNode.strVal
      let wireId = stripPrefixLower(symName, "ev")
      var fDef = newNimNode(nnkEnumFieldDef).add(ident(symName), newLit(wireId))
      conEnumTy.add fDef
      inc conCount

      let cSym = genSym(nskVar, "conSpec")
      let wireLit = newLit(wireId)
      var cStmts = newStmtList()
      let hasBody = topStmt[^1].kind == nnkStmtList
      let optEnd = if hasBody: topStmt.len - 1 else: topStmt.len

      for k in 2 ..< optEnd:
        if topStmt[k].kind == nnkExprEqExpr:
          let ok = topStmt[k][0].strVal
          let ov = topStmt[k][1]
          case ok
          of "fromSurface":
            cStmts.add quote do:
              `cSym`.fromSurface = `ov`
          of "toSurface":
            cStmts.add quote do:
              `cSym`.toSurface = `ov`
          else: error("Unknown contact option: " & ok, topStmt[k])

      if hasBody:
        for bs in topStmt[^1]:
          if bs.kind in {nnkCommand, nnkCall}:
            let bCmd = bs[0].strVal
            case bCmd
            of "layer", "roundRobin":
              var keyItems = newNimNode(nnkBracket)
              if bCmd == "layer":
                let aEl = bs[1]
                keyItems.add quote do: resolveAtomKey(`catalogType`, `aEl`)
              else:
                let listNode = if bs[1].kind == nnkPrefix and bs[1][0].strVal == "@": bs[1][1] else: bs[1]
                for el in listNode:
                  keyItems.add quote do: resolveAtomKey(`catalogType`, `el`)
              var rateE = newLit(1.0); var gainE = newLit(0.5); var spanE = newLit(0.0)
              var offE = newLit(0.0); var delE = newLit(0.0); var lpE = newLit(0.0)
              var hpE = newLit(35.0); var minImpE = newLit(0.0)
              for k in 2 ..< bs.len:
                if bs[k].kind == nnkExprEqExpr:
                  case bs[k][0].strVal
                  of "rate": rateE = bs[k][1]
                  of "gain": gainE = bs[k][1]
                  of "span": spanE = bs[k][1]
                  of "offset": offE = bs[k][1]
                  of "delay": delE = bs[k][1]
                  of "lpHz": lpE = bs[k][1]
                  of "hpHz": hpE = bs[k][1]
                  of "minImpulse": minImpE = bs[k][1]
                  else: error("Unknown layer option: " & bs[k][0].strVal, bs[k])
              cStmts.add quote do:
                `cSym`.layers.add ContactLayerSpec(
                  atomKeys: @`keyItems`, rate: float64(`rateE`), gain: float64(`gainE`),
                  spanSec: float64(`spanE`), offsetSec: float64(`offE`), delaySec: float64(`delE`),
                  lpHz: float64(`lpE`), hpHz: float64(`hpE`), minImpulse: float64(`minImpE`)
                )
            of "seismic":
              let gE = bs[1]
              cStmts.add quote do:
                `cSym`.seismicGain = float64(`gE`)
            of "splash":
              let listNode = if bs[1].kind == nnkPrefix and bs[1][0].strVal == "@": bs[1][1] else: bs[1]
              var spItems = newNimNode(nnkBracket)
              for el in listNode:
                spItems.add quote do: resolveAtomKey(`catalogType`, `el`)
              var rateE = newLit(0.82); var gainE = newLit(0.38); var spanE = newLit(0.36); var delE = newLit(0.015)
              for k in 2 ..< bs.len:
                if bs[k].kind == nnkExprEqExpr:
                  case bs[k][0].strVal
                  of "rate": rateE = bs[k][1]
                  of "gain": gainE = bs[k][1]
                  of "span": spanE = bs[k][1]
                  of "delay": delE = bs[k][1]
                  else: error("Unknown splash option: " & bs[k][0].strVal, bs[k])
              cStmts.add quote do:
                `cSym`.splashAtoms = @`spItems`
                `cSym`.splashRate = float64(`rateE`)
                `cSym`.splashGain = float64(`gainE`)
                `cSym`.splashSpanSec = float64(`spanE`)
                `cSym`.splashDelaySec = float64(`delE`)
            else:
              error("Unknown contact command: " & bCmd, bs)

      stmts.add quote do:
        block:
          var `cSym` = ContactVoiceSpec(id: `wireLit`, fromSurface: surfDrySteel, toSurface: surfDrySteel)
          `cStmts`
          `rSym`.contacts[`wireLit`] = `cSym`

    else:
      error("Unknown defineAcousticRig section: " & kindStr, topStmt)

  if actCount == 0:
    actEnumTy.add newNimNode(nnkEnumFieldDef).add(ident("avNone"), newLit("none"))
  if conCount == 0:
    conEnumTy.add newNimNode(nnkEnumFieldDef).add(ident("evNone"), newLit("none"))

  var typeSec = newNimNode(nnkTypeSection)
  typeSec.add newNimNode(nnkTypeDef).add(newNimNode(nnkPostfix).add(ident("*"), actEnumIdent), newEmptyNode(), actEnumTy)
  typeSec.add newNimNode(nnkTypeDef).add(newNimNode(nnkPostfix).add(ident("*"), conEnumIdent), newEmptyNode(), conEnumTy)

  let rigDef = quote do:
    let `rigIdent`* = block:
      var `rSym` = AcousticRigSpec(
        name: `rigNameLit`,
        groundSurface: surfDryConcrete,
        roomWet: 0.16, roomDecay: 0.40, roomDampHz: 5600.0,
        rangeRefM: 11.0, rangeOffsetM: 6.5,
        cutFadeMs: 6.0,
        actuators: initTable[string, ActuatorVoiceSpec](),
        contacts: initTable[string, ContactVoiceSpec]()
      )
      `stmts`
      `rSym`

  result = newStmtList(typeSec, rigDef)
