## Narrative Sound Design, Multi-Layer Recipe & Mix Compiler (48 kHz Stereo Nim).
##
## Three composable metaprogramming primitives built over pure typed Nim data & DSP:
##   1. `soundMix`    — Typed bus hierarchy (`{.pure.}` bus enum), independent hero LUFS
##                      mastering, spectral presence-band sidechain carving, pre-impact
##                      breath ducking, overlap voice leveling, peak-only lookahead limiting,
##                      and compile-time ducking DAG cycle validation.
##   2. `soundRecipe` — Multi-layer compound sound grammar (`layer`, `mirror`, `scatter`,
##                      `subPunch`) with per-layer bus routing, frequency band carving,
##                      time-varying pitch/pan trajectories, and 20 ms peak-RMS calibration.
##   3. `soundStory`  — Story-beat sound direction (`lead`/`support`/`recede`/`drop` focus,
##                      dynamic postures, acoustic perspective, J-cut `prelap`, L-cut `carry`,
##                      dramatic `breath`, aftermath `swell`, audio motifs, and compile-time
##                      narrative contrast linting via `soundNotes` / `approved`).
##
## Every macro lowers to plain typed objects and directly callable `func`/`proc`s.

import std/[algorithm, macros, math, streams, strutils, tables]
export tables.`[]`, tables.hasKey

const
  TwoPi = 2.0 * PI

# =============================================================================
# 1. Core Audio Buffers, Sample Bank & Unit Helpers
# =============================================================================

type
  MixStereo* = object
    sampleRate*: int
    left*: seq[float64]
    right*: seq[float64]

  SoundAtom* = object
    name*: string
    sampleRate*: int
    samples*: seq[float64]

  SoundBank* = object
    atoms*: Table[string, SoundAtom]

  BiquadMode* = enum
    bmLowpass, bmHighpass, bmBandpass, bmHighShelf

  Biquad* = object
    b0, b1, b2, a1, a2: float64
    z1, z2: float64

  RngState = object
    s: uint64

func dbToGain*(db: float64): float64 {.inline.} =
  ## Converts decibels to linear amplitude multiplier.
  pow(10.0, db / 20.0)

func gainToDb*(gain: float64): float64 {.inline.} =
  ## Converts linear amplitude multiplier to decibels (floored at -120 dB).
  if gain <= 1e-6: -120.0 else: 20.0 * log10(gain)

func isFiniteVal(x: float64): bool {.inline.} =
  classify(x) notin {fcNan, fcInf, fcNegInf}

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

func newMixStereo*(sampleRate: int, durationSec: float64): MixStereo =
  let sr = max(8000, sampleRate)
  let n = max(1, int(round(max(0.01, durationSec) * float64(sr))))
  MixStereo(sampleRate: sr, left: newSeq[float64](n), right: newSeq[float64](n))

func newMixStereoSamples*(sampleRate, nSamples: int): MixStereo =
  let sr = max(8000, sampleRate)
  let n = max(1, nSamples)
  MixStereo(sampleRate: sr, left: newSeq[float64](n), right: newSeq[float64](n))

func durationSec*(pcm: MixStereo): float64 {.inline.} =
  if pcm.sampleRate <= 0: 0.0 else: float64(pcm.left.len) / float64(pcm.sampleRate)

func newSoundBank*(): SoundBank =
  SoundBank(atoms: initTable[string, SoundAtom]())

func registerAtom*(bank: var SoundBank, atom: SoundAtom) =
  bank.atoms[atom.name] = atom

func hasAtom*(bank: SoundBank, name: string): bool {.inline.} =
  bank.atoms.hasKey(name)

# =============================================================================
# 2. Pure-Nim WAV I/O (16-bit PCM Reader, 16-bit & 24-bit Stereo Writers)
# =============================================================================

proc writeU16LE(fs: Stream, v: uint16) =
  fs.write(uint8(v and 0xFF'u16))
  fs.write(uint8((v shr 8) and 0xFF'u16))

proc writeU32LE(fs: Stream, v: uint32) =
  fs.write(uint8(v and 0xFF'u32))
  fs.write(uint8((v shr 8) and 0xFF'u32))
  fs.write(uint8((v shr 16) and 0xFF'u32))
  fs.write(uint8((v shr 24) and 0xFF'u32))

proc readU16LE(fs: Stream): uint16 =
  let b0 = uint16(fs.readUint8())
  let b1 = uint16(fs.readUint8())
  b0 or (b1 shl 8)

proc readU32LE(fs: Stream): uint32 =
  let b0 = uint32(fs.readUint8())
  let b1 = uint32(fs.readUint8())
  let b2 = uint32(fs.readUint8())
  let b3 = uint32(fs.readUint8())
  b0 or (b1 shl 8) or (b2 shl 16) or (b3 shl 24)

proc readI16LE(fs: Stream): int16 =
  let u = readU16LE(fs)
  if u >= 0x8000'u16: int16(int(u) - 65536) else: int16(u)

proc loadWavAtom*(name, path: string): SoundAtom =
  ## Loads a 16-bit or 24-bit PCM RIFF/WAVE file into a mono normalized float64 SoundAtom.
  var fs = newFileStream(path, fmRead)
  if fs.isNil:
    raise newException(IOError, "Cannot open WAV atom: " & path)
  defer: fs.close()

  if fs.readStr(4) != "RIFF":
    raise newException(ValueError, "Not a RIFF WAV file: " & path)
  discard readU32LE(fs)
  if fs.readStr(4) != "WAVE":
    raise newException(ValueError, "Missing WAVE header: " & path)

  var sr = 48000
  var channels = 1
  var bitsPerSample = 16
  var pcmSamples: seq[float64] = @[]

  while not fs.atEnd:
    let chunkId = fs.readStr(4)
    if chunkId.len < 4: break
    let chunkSize = int(readU32LE(fs))
    if chunkId == "fmt ":
      let audioFmt = int(readU16LE(fs))
      channels = int(readU16LE(fs))
      sr = int(readU32LE(fs))
      discard readU32LE(fs)
      discard readU16LE(fs)
      bitsPerSample = int(readU16LE(fs))
      if audioFmt != 1 or bitsPerSample notin [16, 24]:
        raise newException(ValueError, "Only 16-bit or 24-bit PCM WAV supported: " & path)
      let rem = chunkSize - 16
      if rem > 0:
        fs.setPosition(fs.getPosition() + rem)
    elif chunkId == "data":
      let bytesPerSamp = bitsPerSample div 8
      let nFrames = chunkSize div max(1, channels * bytesPerSamp)
      pcmSamples = newSeq[float64](nFrames)
      for i in 0 ..< nFrames:
        var acc = 0.0
        for ch in 0 ..< channels:
          if bitsPerSample == 16:
            acc += float64(readI16LE(fs)) / 32768.0
          else:
            let b0 = int(fs.readUint8())
            let b1 = int(fs.readUint8())
            let b2 = int(fs.readUint8())
            var v = b0 or (b1 shl 8) or (b2 shl 16)
            if (v and 0x800000) != 0: v = v - 0x1000000
            acc += float64(v) / 8388608.0
        pcmSamples[i] = acc / float64(max(1, channels))
      break
    else:
      let skip = chunkSize + (chunkSize and 1)
      fs.setPosition(fs.getPosition() + skip)

  SoundAtom(name: name, sampleRate: sr, samples: pcmSamples)

proc writeWav16*(pcm: MixStereo, path: string) =
  ## Writes stereo 16-bit PCM WAV to `path`.
  let n = min(pcm.left.len, pcm.right.len)
  let sr = uint32(max(8000, pcm.sampleRate))
  let dataBytes = uint32(n * 4)
  var fs = newFileStream(path, fmWrite)
  if fs.isNil:
    raise newException(IOError, "Cannot open WAV for writing: " & path)
  defer: fs.close()
  fs.write("RIFF")
  writeU32LE(fs, 36'u32 + dataBytes)
  fs.write("WAVEfmt ")
  writeU32LE(fs, 16'u32)
  writeU16LE(fs, 1'u16)
  writeU16LE(fs, 2'u16)
  writeU32LE(fs, sr)
  writeU32LE(fs, sr * 4'u32)
  writeU16LE(fs, 4'u16)
  writeU16LE(fs, 16'u16)
  fs.write("data")
  writeU32LE(fs, dataBytes)
  for i in 0 ..< n:
    let sL = int(round(clamp(pcm.left[i], -1.0, 1.0) * 32767.0))
    let sR = int(round(clamp(pcm.right[i], -1.0, 1.0) * 32767.0))
    let uL = uint16(if sL < 0: sL + 65536 else: sL)
    let uR = uint16(if sR < 0: sR + 65536 else: sR)
    writeU16LE(fs, uL)
    writeU16LE(fs, uR)

proc writeWav24*(pcm: MixStereo, path: string) =
  ## Writes stereo 24-bit PCM WAV to `path`.
  let n = min(pcm.left.len, pcm.right.len)
  let sr = uint32(max(8000, pcm.sampleRate))
  let dataBytes = uint32(n * 6)
  var fs = newFileStream(path, fmWrite)
  if fs.isNil:
    raise newException(IOError, "Cannot open WAV for writing: " & path)
  defer: fs.close()
  fs.write("RIFF")
  writeU32LE(fs, 36'u32 + dataBytes)
  fs.write("WAVEfmt ")
  writeU32LE(fs, 16'u32)
  writeU16LE(fs, 1'u16)
  writeU16LE(fs, 2'u16)
  writeU32LE(fs, sr)
  writeU32LE(fs, sr * 6'u32)
  writeU16LE(fs, 6'u16)
  writeU16LE(fs, 24'u16)
  fs.write("data")
  writeU32LE(fs, dataBytes)
  for i in 0 ..< n:
    for sample in [pcm.left[i], pcm.right[i]]:
      var v = int(round(clamp(sample, -1.0, 1.0) * 8388607.0))
      if v < 0: v += 0x1000000
      fs.write(uint8(v and 0xFF))
      fs.write(uint8((v shr 8) and 0xFF))
      fs.write(uint8((v shr 16) and 0xFF))

# =============================================================================
# 3. Core DSP, Filtering, Loudness (ITU-R BS.1770 K-Weighting) & Dynamics
# =============================================================================

func makeBiquad*(mode: BiquadMode, freqHz, q, sr: float64, gainDb = 0.0): Biquad =
  let fc = clamp(freqHz, 16.0, sr * 0.46)
  let qSafe = max(0.2, q)
  let w0 = TwoPi * fc / sr
  let cw = cos(w0)
  let sw = sin(w0)
  var b0, b1, b2, a0, a1, a2: float64
  case mode
  of bmLowpass:
    let alpha = sw / (2.0 * qSafe)
    b0 = (1.0 - cw) * 0.5; b1 = 1.0 - cw; b2 = (1.0 - cw) * 0.5
    a0 = 1.0 + alpha; a1 = -2.0 * cw; a2 = 1.0 - alpha
  of bmHighpass:
    let alpha = sw / (2.0 * qSafe)
    b0 = (1.0 + cw) * 0.5; b1 = -(1.0 + cw); b2 = (1.0 + cw) * 0.5
    a0 = 1.0 + alpha; a1 = -2.0 * cw; a2 = 1.0 - alpha
  of bmBandpass:
    let alpha = sw / (2.0 * qSafe)
    b0 = alpha; b1 = 0.0; b2 = -alpha
    a0 = 1.0 + alpha; a1 = -2.0 * cw; a2 = 1.0 - alpha
  of bmHighShelf:
    let a = pow(10.0, gainDb / 40.0)
    let alpha = sw / 2.0 * sqrt((a + 1.0 / a) * (1.0 / qSafe - 1.0) + 2.0)
    let sqA2 = 2.0 * sqrt(a) * alpha
    b0 = a * ((a + 1.0) + (a - 1.0) * cw + sqA2)
    b1 = -2.0 * a * ((a - 1.0) + (a + 1.0) * cw)
    b2 = a * ((a + 1.0) + (a - 1.0) * cw - sqA2)
    a0 = (a + 1.0) - (a - 1.0) * cw + sqA2
    a1 = 2.0 * ((a - 1.0) - (a + 1.0) * cw)
    a2 = (a + 1.0) - (a - 1.0) * cw - sqA2
  Biquad(b0: b0 / a0, b1: b1 / a0, b2: b2 / a0, a1: a1 / a0, a2: a2 / a0)

func tick*(bq: var Biquad, x: float64): float64 {.inline.} =
  let y = bq.b0 * x + bq.z1
  bq.z1 = bq.b1 * x - bq.a1 * y + bq.z2
  bq.z2 = bq.b2 * x - bq.a2 * y
  y

func filterBandMono*(x: openArray[float64], loHz, hiHz, sr: float64): seq[float64] =
  ## 2nd-order Butterworth HP/LP band filter (set loHz <= 0 or hiHz <= 0 to bypass that edge).
  result = newSeq[float64](x.len)
  let useHp = loHz > 16.0
  let useLp = hiHz > 30.0 and hiHz < sr * 0.48
  var hp = if useHp: makeBiquad(bmHighpass, loHz, 0.70710678, sr) else: Biquad()
  var lp = if useLp: makeBiquad(bmLowpass, hiHz, 0.70710678, sr) else: Biquad()
  for i in 0 ..< x.len:
    var s = x[i]
    if useHp: s = hp.tick(s)
    if useLp: s = lp.tick(s)
    result[i] = s

func filterBandStereo*(pcm: MixStereo, loHz, hiHz: float64): MixStereo =
  let sr = float64(pcm.sampleRate)
  MixStereo(
    sampleRate: pcm.sampleRate,
    left: filterBandMono(pcm.left, loHz, hiHz, sr),
    right: filterBandMono(pcm.right, loHz, hiHz, sr)
  )

func filterBandInPlace*(pcm: var MixStereo, loHz, hiHz: float64) =
  let sr = float64(pcm.sampleRate)
  let useHp = loHz > 16.0
  let useLp = hiHz > 30.0 and hiHz < sr * 0.48
  if not useHp and not useLp: return
  var hpL = if useHp: makeBiquad(bmHighpass, loHz, 0.70710678, sr) else: Biquad()
  var hpR = if useHp: makeBiquad(bmHighpass, loHz, 0.70710678, sr) else: Biquad()
  var lpL = if useLp: makeBiquad(bmLowpass, hiHz, 0.70710678, sr) else: Biquad()
  var lpR = if useLp: makeBiquad(bmLowpass, hiHz, 0.70710678, sr) else: Biquad()
  for i in 0 ..< pcm.left.len:
    var l = pcm.left[i]
    var r = pcm.right[i]
    if useHp:
      l = hpL.tick(l)
      r = hpR.tick(r)
    if useLp:
      l = lpL.tick(l)
      r = lpR.tick(r)
    pcm.left[i] = l
    pcm.right[i] = r

func sampleHermite(buf: openArray[float64], pos: float64): float64 {.inline.} =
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

func evalCurve*(pts: openArray[float64], u: float64): float64 {.inline.} =
  ## Linearly interpolates an evenly spaced parameter trajectory over u in [0, 1].
  if pts.len == 0: return 0.0
  if pts.len == 1: return pts[0]
  let uc = clamp(u, 0.0, 1.0) * float64(pts.len - 1)
  let i0 = min(pts.len - 2, int(floor(uc)))
  let frac = uc - float64(i0)
  pts[i0] + frac * (pts[i0 + 1] - pts[i0])

func peakWindowRms*(x: openArray[float64], windowSamples: int): float64 =
  ## Computes peak windowed RMS (e.g., 20 ms = 960 samples at 48 kHz) for calibrated placement.
  let n = x.len
  if n == 0: return 0.0
  let w = max(1, min(windowSamples, n))
  var best = 0.0
  var idx = 0
  while idx < n:
    let stop = min(n, idx + w)
    var sumSq = 0.0
    for k in idx ..< stop:
      sumSq += x[k] * x[k]
    let rms = sqrt(sumSq / float64(w))
    if rms > best: best = rms
    idx += w
  best

func placeMonoCalibrated*(bus: var MixStereo, startSec: float64, mono: openArray[float64],
                          gain: float64, panCurve: openArray[float64],
                          attackSec = 0.002, tailSec = 0.04,
                          rmsCalibrated = true) =
  ## Places a mono clip into `bus` with raised-cosine^2 fades, optional 20 ms peak-RMS
  ## loudness calibration, and a time-varying constant-power stereo pan trajectory.
  let n = mono.len
  if n == 0 or bus.left.len == 0 or abs(gain) < 1e-9: return
  let sr = float64(bus.sampleRate)
  let k = int(round(startSec * sr))
  let a = max(0, -k)
  let b = min(n, bus.left.len - k)
  if a >= b: return

  let atkSamp = max(1.0, sr * max(0.0005, attackSec))
  let tailSamp = max(1.0, sr * max(0.001, tailSec))
  var shaped = newSeq[float64](n)
  for i in 0 ..< n:
    let envLin = min(1.0, min(float64(i) / atkSamp, float64(n - 1 - i) / tailSamp))
    let s = sin(clamp(envLin, 0.0, 1.0) * (PI * 0.5))
    shaped[i] = mono[i] * (s * s)

  var scale = gain
  if rmsCalibrated:
    let win20ms = max(16, int(round(0.020 * sr)))
    let rms = peakWindowRms(shaped, win20ms)
    if rms <= 1e-8: return
    scale = gain / rms

  let denom = float64(max(1, n - 1))
  for i in a ..< b:
    let u = float64(i) / denom
    let p = clamp(if panCurve.len > 0: evalCurve(panCurve, u) else: 0.0, -0.94, 0.94)
    let gL = sqrt(1.0 - p)
    let gR = sqrt(1.0 + p)
    let v = shaped[i] * scale
    bus.left[k + i] += v * gL
    bus.right[k + i] += v * gR

func playAtomTrajectory*(bus: var MixStereo, atom: SoundAtom, startSec: float64,
                         gain: float64, panCurve: openArray[float64],
                         speedCurve: openArray[float64], spanSec: float64,
                         loHz = 0.0, hiHz = 0.0, sliceStartSec = 0.0,
                         attackSec = 0.002, tailSec = 0.04,
                         rmsCalibrated = true) =
  ## Variable-rate anti-aliased atom playback with band carving and RMS-calibrated gain.
  if atom.samples.len < 8 or bus.left.len == 0 or spanSec <= 0.001: return
  let srOut = float64(bus.sampleRate)
  let srAtom = float64(max(8000, atom.sampleRate))

  var maxSpeed = 0.0
  if speedCurve.len == 0:
    maxSpeed = 1.0
  else:
    for v in speedCurve:
      if v > maxSpeed: maxSpeed = v
  maxSpeed = clamp(maxSpeed, 0.12, 4.5)

  # Anti-alias pre-filter when pitching up above 1.0x
  var src: seq[float64]
  if maxSpeed > 1.02:
    let aaCut = min(srAtom * 0.45, 19000.0 / maxSpeed)
    src = filterBandMono(atom.samples, 0.0, aaCut, srAtom)
  else:
    src = atom.samples

  let nOutMax = max(1, int(round(spanSec * srOut)))
  var rendered = newSeqOfCap[float64](nOutMax)
  var pos = clamp(sliceStartSec * srAtom, 0.0, float64(src.len - 2))
  let srRatio = srAtom / srOut
  let denom = float64(max(1, nOutMax - 1))
  for i in 0 ..< nOutMax:
    if pos >= float64(src.len - 1): break
    rendered.add sampleHermite(src, pos)
    let spd = clamp(if speedCurve.len > 0: evalCurve(speedCurve, float64(i) / denom) else: 1.0, 0.10, 4.5)
    pos += spd * srRatio

  if rendered.len < 4: return
  if loHz > 16.0 or (hiHz > 30.0 and hiHz < srOut * 0.48):
    rendered = filterBandMono(rendered, loHz, hiHz, srOut)
  placeMonoCalibrated(bus, startSec, rendered, gain, panCurve, attackSec, tailSec, rmsCalibrated)

func addSubPunch*(bus: var MixStereo, startSec, pan, gain: float64,
                  startHz = 88.0, endHz = 46.0, decaySec = 0.068,
                  spanSec = 0.24, textureSamples: openArray[float64] = @[]) =
  ## Rigid, non-sweeping multi-ton structural sub-shock (felt in chest, zero 808 pitch-drop bounce).
  let sr = float64(bus.sampleRate)
  let n = max(32, int(round(max(0.08, spanSec) * sr)))
  var body = newSeq[float64](n)
  let lowHz = clamp(min(startHz, endHz), 28.0, 95.0)
  let midHz = clamp(max(startHz, endHz), lowHz + 12.0, 180.0)
  var subLp = makeBiquad(bmLowpass, clamp(midHz * 1.08, 70.0, 210.0), 0.85, sr)
  var mode1 = makeBiquad(bmBandpass, lowHz, 2.2, sr)
  var mode2 = makeBiquad(bmBandpass, midHz, 2.3, sr)
  let pulseSamp = max(8, int(round(0.0045 * sr)))
  let dec = exp(-1.0 / (max(0.015, decaySec) * sr))
  var env = 1.0
  var rng = initRng(0xB4EA47A7E4'u64)

  var envLp = makeBiquad(bmLowpass, 24.0, 0.707, sr)
  var texPeak = 1e-6
  var texEnv = newSeq[float64](n)
  if textureSamples.len > 0:
    for i in 0 ..< n:
      let s = if i < textureSamples.len: abs(textureSamples[i]) else: 0.0
      let e = max(0.0, envLp.tick(s))
      texEnv[i] = e
      if e > texPeak: texPeak = e

  for i in 0 ..< n:
    let rnd = rng.nextSigned()
    let fPulse = if i < pulseSamp: sin(PI * float64(i) / float64(pulseSamp)) * 5.2 else: 0.0
    let exc = fPulse + rnd * (if i < pulseSamp * 3: 0.60 else: 0.0)
    let low = subLp.tick(exc) * 2.0 + mode1.tick(exc) * 2.6 + mode2.tick(exc) * 1.7
    let texMod = if textureSamples.len > 0: (0.45 + 0.55 * (texEnv[i] / texPeak)) else: 1.0
    body[i] = tanh(low * 0.82) * texMod * env
    env *= dec

  body = filterBandMono(body, 28.0, clamp(midHz * 1.25, 85.0, 220.0), sr)
  placeMonoCalibrated(bus, startSec, body, gain, [clamp(pan * 0.22, -0.35, 0.35)],
                      attackSec = 0.002, tailSec = min(spanSec * 0.55, 0.14), rmsCalibrated = true)

# --- ITU-R BS.1770 K-Weighted Loudness ---

func makeKWeightFilters(sr: float64): tuple[preL, preR, rlbL, rlbR: Biquad] =
  # ITU-R BS.1770-4 Stage 1 (+4 dB acoustic head high-shelf) + Stage 2 (RLB 38 Hz HP)
  let preL = makeBiquad(bmHighShelf, 1681.974450955533, 0.7071752369554196, sr, gainDb = 3.999843853973347)
  let preR = makeBiquad(bmHighShelf, 1681.974450955533, 0.7071752369554196, sr, gainDb = 3.999843853973347)
  let rlbL = makeBiquad(bmHighpass, 38.13547087602444, 0.5003270373238773, sr)
  let rlbR = makeBiquad(bmHighpass, 38.13547087602444, 0.5003270373238773, sr)
  (preL, preR, rlbL, rlbR)

func kWeightedPower*(pcm: MixStereo): seq[float64] =
  let n = min(pcm.left.len, pcm.right.len)
  result = newSeq[float64](n)
  if n == 0: return
  var (preL, preR, rlbL, rlbR) = makeKWeightFilters(float64(pcm.sampleRate))
  for i in 0 ..< n:
    let l = rlbL.tick(preL.tick(pcm.left[i]))
    let r = rlbR.tick(preR.tick(pcm.right[i]))
    result[i] = l * l + r * r

func integratedLufs*(pcm: MixStereo): float64 =
  ## ITU-R BS.1770 K-weighted integrated loudness (with -70 LUFS absolute & -10 LU relative gating).
  let pwr = kWeightedPower(pcm)
  let n = pwr.len
  if n == 0: return -120.0
  let sr = max(8000, pcm.sampleRate)
  let blk = max(1, (sr * 4) div 10)  # 400 ms block
  let hop = max(1, sr div 10)        # 100 ms overlap step
  if n < blk:
    var total = 0.0
    for v in pwr: total += v
    let meanP = total / float64(n)
    return if meanP <= 1e-12: -120.0 else: -0.691 + 10.0 * log10(meanP)

  var blockPowers: seq[float64] = @[]
  var prefix = newSeq[float64](n + 1)
  for i in 0 ..< n: prefix[i + 1] = prefix[i] + pwr[i]
  var pos = 0
  while pos + blk <= n:
    let mp = (prefix[pos + blk] - prefix[pos]) / float64(blk)
    if mp > 1e-12:
      let lk = -0.691 + 10.0 * log10(mp)
      if lk > -70.0:
        blockPowers.add mp
    pos += hop
  if blockPowers.len == 0: return -120.0
  var avg1 = 0.0
  for mp in blockPowers: avg1 += mp
  avg1 /= float64(blockPowers.len)
  let relThresh = -0.691 + 10.0 * log10(avg1) - 10.0
  var avg2 = 0.0
  var cnt2 = 0
  for mp in blockPowers:
    if -0.691 + 10.0 * log10(mp) >= relThresh:
      avg2 += mp
      inc cnt2
  if cnt2 == 0: return -120.0
  -0.691 + 10.0 * log10(avg2 / float64(cnt2))

func activeLufs*(pcm: MixStereo, windowMs = 50.0, activeFrac = 0.06): float64 =
  ## K-weighted LUFS measured ONLY over samples where the sound is actively sounding.
  ## Ideal for mastering short dialogue lines, grunts, and dramatic payoffs consistently.
  let pwr = kWeightedPower(pcm)
  let n = pwr.len
  if n == 0: return -120.0
  let w = max(16, int(round(windowMs * 0.001 * float64(pcm.sampleRate))))
  let half = w div 2
  var prefix = newSeq[float64](n + 1)
  for i in 0 ..< n: prefix[i + 1] = prefix[i] + pwr[i]
  var slow = newSeq[float64](n)
  var maxSlow = 0.0
  for i in 0 ..< n:
    let a = max(0, i - half)
    let b = min(n, i + half + 1)
    let avg = (prefix[b] - prefix[a]) / float64(b - a)
    slow[i] = avg
    if avg > maxSlow: maxSlow = avg
  if maxSlow <= 1e-12: return -120.0
  let thresh = activeFrac * maxSlow
  var acc = 0.0
  var cnt = 0
  for i in 0 ..< n:
    if slow[i] > thresh:
      acc += pwr[i]
      inc cnt
  if cnt == 0: return -120.0
  -0.691 + 10.0 * log10(acc / float64(cnt))

# --- Envelope Smoothers & Dynamics Processors ---

func smoothBoxEnvelope(power: openArray[float64], winSamples: int): seq[float64] =
  ## O(N) zero-phase moving average + triangular double-pass smoother (Hanning-like).
  let n = power.len
  result = newSeq[float64](n)
  if n == 0: return
  let w = max(1, winSamples)
  let half = w div 2
  var prefix = newSeq[float64](n + 1)
  for i in 0 ..< n: prefix[i + 1] = prefix[i] + power[i]
  var pass1 = newSeq[float64](n)
  for i in 0 ..< n:
    let a = max(0, i - half)
    let b = min(n, i + half + 1)
    pass1[i] = (prefix[b] - prefix[a]) / float64(b - a)
  prefix[0] = 0.0
  for i in 0 ..< n: prefix[i + 1] = prefix[i] + pass1[i]
  for i in 0 ..< n:
    let a = max(0, i - half)
    let b = min(n, i + half + 1)
    result[i] = max(0.0, (prefix[b] - prefix[a]) / float64(b - a))

func rmsEnvelopeStereo*(pcm: MixStereo, windowMs = 60.0): seq[float64] =
  let n = min(pcm.left.len, pcm.right.len)
  var pwr = newSeq[float64](n)
  for i in 0 ..< n:
    pwr[i] = 0.5 * (pcm.left[i] * pcm.left[i] + pcm.right[i] * pcm.right[i])
  let w = max(16, int(round(windowMs * 0.001 * float64(pcm.sampleRate))))
  let sm = smoothBoxEnvelope(pwr, w)
  result = newSeq[float64](n)
  for i in 0 ..< n: result[i] = sqrt(sm[i])

func attackReleaseEnvelope*(signal: openArray[float64], sr, attackMs, holdMs, releaseMs: float64): seq[float64] =
  ## Peak/envelope follower with attack, hold, and release in milliseconds.
  let n = signal.len
  result = newSeq[float64](n)
  if n == 0: return
  let atkA = 1.0 - exp(-1.0 / (max(0.0005, attackMs * 0.001) * sr))
  let relA = 1.0 - exp(-1.0 / (max(0.002, releaseMs * 0.001) * sr))
  let holdSamp = max(0, int(round(holdMs * 0.001 * sr)))
  var env = 0.0
  var holdLeft = 0
  for i in 0 ..< n:
    let x = signal[i]
    if x >= env:
      env += (x - env) * atkA
      holdLeft = holdSamp
    elif holdLeft > 0:
      dec holdLeft
    else:
      env += (x - env) * relA
    result[i] = env

func liftQuietMotion*(pcm: var MixStereo, refRms = 0.05, maxGain = 2.4, power = 0.34) =
  ## Upward-lifts quiet motion details toward `refRms` while keeping true silence silent.
  if pcm.left.len == 0 or refRms <= 1e-6: return
  let env = rmsEnvelopeStereo(pcm, windowMs = 70.0)
  for i in 0 ..< pcm.left.len:
    let e = max(env[i], 1e-7)
    let g = clamp(pow(refRms / e, power), 0.7, maxGain) * clamp(env[i] / (0.06 * refRms), 0.0, 1.0)
    pcm.left[i] *= g
    pcm.right[i] *= g

func applyDecayExpansion*(pcm: var MixStereo) =
  ## Gentle stereo-linked downward expansion on decays so tails recede cleanly and mixes breathe.
  let n = pcm.left.len
  if n == 0: return
  let mid = filterBandStereo(pcm, 112.0, 7600.0)
  let rms = rmsEnvelopeStereo(mid, windowMs = 90.0)
  for i in 0 ..< n:
    let r = rms[i]
    let g =
      if r <= 0.013: 0.86 + (0.70 - 0.86) * (r / 0.013)
      elif r <= 0.051: 0.70 + (0.91 - 0.70) * ((r - 0.013) / (0.051 - 0.013))
      elif r <= 0.105: 0.91 + (1.04 - 0.91) * ((r - 0.051) / (0.105 - 0.051))
      else: 1.04
    pcm.left[i] *= g
    pcm.right[i] *= g

func applySoftClip*(pcm: var MixStereo, ceiling = 0.80) =
  let c = max(0.05, ceiling)
  for i in 0 ..< pcm.left.len:
    pcm.left[i] = c * tanh(pcm.left[i] / c)
    pcm.right[i] = c * tanh(pcm.right[i] / c)

func applyPeakOnlyLimiter*(pcm: var MixStereo, ceilingDb = -1.5, lookaheadMs = 4.0) =
  ## Peak-only lookahead limiter: catches transient peaks above `ceilingDb` without ever
  ## pumping quiet beds up (preserves intentional contrast between bed and hero payoffs).
  let n = pcm.left.len
  if n == 0: return
  let top = dbToGain(ceilingDb)
  let near = max(1, int(round(max(0.5, lookaheadMs) * 0.001 * float64(pcm.sampleRate))))
  var need = newSeq[float64](n)
  for i in 0 ..< n:
    let pk = max(abs(pcm.left[i]), abs(pcm.right[i]))
    need[i] = if pk > top: top / pk else: 1.0

  # O(N) sliding-window minimum via monotone deque over [i - near .. i + near]
  let win = 2 * near + 1
  var minNeed = newSeq[float64](n)
  var dqIdx = newSeq[int](n + win)
  var head = 0
  var tail = 0
  for i in 0 ..< (n + near):
    let srcIdx = min(n - 1, i)
    let val = need[srcIdx]
    while tail > head and need[dqIdx[tail - 1]] >= val:
      dec tail
    dqIdx[tail] = srcIdx
    inc tail
    let outIdx = i - near
    if outIdx >= 0:
      let leftBound = max(0, outIdx - near)
      while head < tail and dqIdx[head] < leftBound:
        inc head
      minNeed[outIdx] = need[dqIdx[head]]

  let smoothGain = smoothBoxEnvelope(minNeed, win)
  for i in 0 ..< n:
    let g = min(1.0, smoothGain[i])
    pcm.left[i] = clamp(pcm.left[i] * g, -top, top)
    pcm.right[i] = clamp(pcm.right[i] * g, -top, top)

func applyEdgeFades*(pcm: var MixStereo, fadeInMs = 25.0, fadeOutMs = 450.0) =
  let n = pcm.left.len
  if n == 0: return
  let sr = float64(pcm.sampleRate)
  let nIn = min(n div 3, max(0, int(round(sr * fadeInMs * 0.001))))
  let nOut = min(n div 3, max(0, int(round(sr * fadeOutMs * 0.001))))
  for i in 0 ..< nIn:
    let g = float64(i) / float64(max(1, nIn))
    pcm.left[i] *= g
    pcm.right[i] *= g
  for i in 0 ..< nOut:
    let g = pow(float64(i) / float64(max(1, nOut)), 1.5)
    let idx = n - 1 - i
    pcm.left[idx] *= g
    pcm.right[idx] *= g

# --- Stereo Space / Canyon / Room Reflections ---

type
  SpacePreset* = enum
    spDry, spRoom, spConcreteBay, spStreetCanyon

  DelayLine = object
    buf: seq[float64]
    wIdx: int

func initDelayLine(maxSamples: int): DelayLine =
  DelayLine(buf: newSeq[float64](max(32, maxSamples)), wIdx: 0)

func push(dl: var DelayLine, x: float64) {.inline.} =
  dl.buf[dl.wIdx] = x
  inc dl.wIdx
  if dl.wIdx >= dl.buf.len: dl.wIdx = 0

func readTap(dl: DelayLine, delaySamples: int): float64 {.inline.} =
  let n = dl.buf.len
  let d = clamp(delaySamples, 1, n - 2)
  var idx = dl.wIdx - 1 - d
  if idx < 0: idx += n
  dl.buf[idx]

func renderStereoSpace*(src: MixStereo, preset: SpacePreset, wet, decay, loHz, hiHz: float64,
                        seed = 482'u64): MixStereo =
  ## Renders wet stereo spatial returns (cross-channel canyon reflections + FDN tail).
  let n = src.left.len
  result = newMixStereoSamples(src.sampleRate, n)
  if preset == spDry or wet <= 0.0005 or n == 0: return
  let sr = float64(src.sampleRate)
  var rng = initRng(seed)

  # Early reflection tap geometry by physical environment
  let tapDelaysMs = case preset
    of spRoom:        [11.0, 19.0, 31.0, 47.0, 68.0]
    of spConcreteBay: [18.0, 37.0, 61.0, 94.0, 145.0]
    of spStreetCanyon:[39.0, 82.0, 126.0, 214.0, 362.0]
    of spDry:         [10.0, 20.0, 30.0, 40.0, 50.0]
  let tapGains = [0.22, 0.165, 0.130, 0.092, 0.048]
  let fb = clamp(case preset
    of spRoom: 0.36
    of spConcreteBay: 0.50
    of spStreetCanyon: min(0.68, 0.25 + 0.075 * decay)
    of spDry: 0.0, 0.10, 0.72)

  var tapsL, tapsR: array[5, int]
  var maxTap = 64
  for k in 0 ..< 5:
    let jitL = (rng.nextSigned() * 4.0)
    let jitR = (rng.nextSigned() * 4.0)
    tapsL[k] = max(8, int(round((tapDelaysMs[k] + jitL) * 0.001 * sr)))
    tapsR[k] = max(8, int(round((tapDelaysMs[k] + jitR) * 0.001 * sr)))
    maxTap = max(maxTap, max(tapsL[k], tapsR[k]))

  var erL = initDelayLine(maxTap + 16)
  var erR = initDelayLine(maxTap + 16)
  # 4-line FDN diffuse tail
  let fdnScale = case preset
    of spRoom: 0.55
    of spConcreteBay: 0.90
    of spStreetCanyon: 1.45
    of spDry: 0.5
  let dT1 = max(16, int(round(0.0173 * fdnScale * sr)))
  let dT2 = max(16, int(round(0.0297 * fdnScale * sr)))
  let dT3 = max(16, int(round(0.0449 * fdnScale * sr)))
  let dT4 = max(16, int(round(0.0631 * fdnScale * sr)))
  var f1 = initDelayLine(dT1 + 16)
  var f2 = initDelayLine(dT2 + 16)
  var f3 = initDelayLine(dT3 + 16)
  var f4 = initDelayLine(dT4 + 16)
  var dampL = makeBiquad(bmLowpass, clamp(if hiHz > 100.0: hiHz else: 5600.0, 800.0, 14000.0), 0.707, sr)
  var dampR = makeBiquad(bmLowpass, clamp(if hiHz > 100.0: hiHz * 0.94 else: 5200.0, 800.0, 14000.0), 0.707, sr)
  var hpL = makeBiquad(bmHighpass, clamp(if loHz > 20.0: loHz else: 150.0, 30.0, 800.0), 0.707, sr)
  var hpR = makeBiquad(bmHighpass, clamp(if loHz > 20.0: loHz else: 150.0, 30.0, 800.0), 0.707, sr)

  for i in 0 ..< n:
    let inL = src.left[i]
    let inR = src.right[i]
    # Opposite-side early reflections (shopfronts answer from across the street)
    erL.push(inR)
    erR.push(inL)
    var reflL = 0.0
    var reflR = 0.0
    for k in 0 ..< 5:
      reflL += erL.readTap(tapsL[k]) * tapGains[k]
      reflR += erR.readTap(tapsR[k]) * tapGains[k]
    let m = 0.5 * (inL + inR)
    let r1 = f1.readTap(dT1)
    let r2 = f2.readTap(dT2)
    let r3 = f3.readTap(dT3)
    let r4 = f4.readTap(dT4)
    f1.push(m + fb * (0.5 * r1 - 0.5 * r2 + 0.5 * r3 - 0.5 * r4))
    f2.push(m + fb * (0.5 * r1 + 0.5 * r2 - 0.5 * r3 - 0.5 * r4))
    f3.push(m + fb * (0.5 * r1 - 0.5 * r2 - 0.5 * r3 + 0.5 * r4))
    f4.push(m + fb * (0.5 * r1 + 0.5 * r2 + 0.5 * r3 + 0.5 * r4))
    let diffL = 0.34 * r1 + 0.26 * r2 + 0.22 * r3 + 0.18 * r4
    let diffR = 0.24 * r1 + 0.34 * r2 + 0.18 * r3 + 0.24 * r4
    result.left[i] = hpL.tick(dampL.tick(wet * (reflL + 0.55 * diffL)))
    result.right[i] = hpR.tick(dampR.tick(wet * (reflR + 0.55 * diffR)))

# =============================================================================
# 4. Pillar 1, 2, 3 Data Models & Compile-Time Validators (NimVM-Safe!)
# =============================================================================

type
  # --- Pillar 2: Mix Architecture & Volume Control ---
  BusRole* = enum
    brBed, brAction, brImpact, brDetail, brHero

  BusSpec* = object
    name*: string
    role*: BusRole
    trimDb*: float64
    loHz*, hiHz*: float64
    presenceLoHz*, presenceHiHz*, presenceBoostDb*: float64
    liftEnabled*: bool
    liftRefRms*, liftMaxDb*, liftPower*: float64
    reverbSend*: float64
    targetLufs*: float64        ## Active-window LUFS target (used when role == brHero)
    softClipCeiling*: float64   ## Soft-clipper ceiling for hero buses (default 0.82)
    overlapLeveling*: bool      ## Keep N simultaneous hero clips at the loudness of 1 (1/sqrt(N))

  DuckRuleKind* = enum
    drBroadband, drSpectralCarve, drPreImpact, drYield

  DuckRuleSpec* = object
    kind*: DuckRuleKind
    sourceBus*: string
    targetBuses*: seq[string]
    depthDb*: float64           ## Negative dB attenuation for broadband/carve/preImpact
    loHz*, hiHz*: float64       ## Band for spectral carving
    attackMs*, holdMs*, releaseMs*: float64
    preMs*: float64             ## Pre-impact lookahead breath time (ms)
    fadeMs*: float64            ## Yield fade-out duration (ms)

  SpaceSpec* = object
    preset*: SpacePreset
    wet*: float64
    decay*: float64
    loHz*, hiHz*: float64

  MasterSpec* = object
    bedLufs*: float64
    bedHeadroomDb*: float64
    decayExpansion*: bool
    ceilingDb*: float64
    lookaheadMs*: float64
    fadeInMs*: float64
    fadeOutMs*: float64

  SoundMixSpec* = object
    name*: string
    buses*: seq[BusSpec]
    duckRules*: seq[DuckRuleSpec]
    space*: SpaceSpec
    master*: MasterSpec

  # --- Pillar 1: Compound Multi-Layer Sound Recipes ---
  RecipeLayerKind* = enum
    rlkAtom, rlkMirror, rlkScatter, rlkSubPunch

  RecipeLayerSpec* = object
    kind*: RecipeLayerKind
    busName*: string
    atoms*: seq[string]
    atSec*: float64
    staggerSec*: float64
    spanSec*: float64
    sliceStartSec*: float64
    gainDb*: float64
    fadeDb*: float64
    pitchCurve*: seq[float64]
    panCurve*: seq[float64]
    spreadStart*, spreadEnd*: float64
    loHz*, hiHz*: float64
    attackSec*, tailSec*: float64
    count*: int
    windowSec*, curveExp*: float64
    startHz*, endHz*, decaySec*: float64
    rmsCalibrated*: bool

  SoundRecipeSpec* = object
    name*: string
    layers*: seq[RecipeLayerSpec]

  # --- Pillar 3: Narrative Sound Direction (Story) ---
  SoundPosture* = enum
    spHush, spIntimate, spQuiet, spBuilding, spDriving, spImpact, spClimax, spPayoff, spAftermath

  SoundPerspective* = enum
    persClose, persMedium, persWide, persDistant, persSubjective

  BreathCue* = object
    atOffsetSec*: float64
    durationSec*: float64
    depthDb*: float64

  SwellCue* = object
    busName*: string
    deltaDb*: float64
    overSec*: float64
    delaySec*: float64

  BusOverride* = object
    busName*: string
    gainDb*: float64

  SoundBeatSpec* = object
    name*: string
    startSec*, stopSec*: float64
    cut*: bool
    posture*: SoundPosture
    perspective*: SoundPerspective
    leadBus*: string
    supportBuses*: seq[string]
    recedeBuses*: seq[string]
    dropBuses*: seq[string]
    overrides*: seq[BusOverride]
    prelapSec*: float64
    carrySec*: float64
    breaths*: seq[BreathCue]
    swells*: seq[SwellCue]
    plants*: seq[string]
    pays*: seq[string]
    allows*: seq[string]
    note*: string

  SoundStorySpec* = object
    title*: string
    beats*: seq[SoundBeatSpec]

  SoundNoteSeverity* = enum
    snSuggestion, snWarning, snProblem

  SoundNote* = object
    code*, beat*, message*, fix*: string
    severity*: SoundNoteSeverity

  SoundStoryRules* = object
    minBeatsForContrast*: int
    requireFocus*: bool
    checkMotifs*: bool
    checkPayoffPrep*: bool

const
  defaultSoundRules* = SoundStoryRules(
    minBeatsForContrast: 3,
    requireFocus: true,
    checkMotifs: true,
    checkPayoffPrep: true
  )

func defaultSpaceSpec*(): SpaceSpec =
  SpaceSpec(preset: spStreetCanyon, wet: 0.22, decay: 4.0, loHz: 150.0, hiHz: 5600.0)

func defaultMasterSpec*(): MasterSpec =
  MasterSpec(
    bedLufs: -12.0,
    bedHeadroomDb: -2.0,
    decayExpansion: true,
    ceilingDb: -1.5,
    lookaheadMs: 4.0,
    fadeInMs: 25.0,
    fadeOutMs: 450.0
  )

func defaultBusSpec*(name: string, role = brBed): BusSpec =
  BusSpec(
    name: name,
    role: role,
    trimDb: 0.0,
    loHz: 0.0,
    hiHz: 0.0,
    presenceLoHz: 0.0,
    presenceHiHz: 0.0,
    presenceBoostDb: 0.0,
    liftEnabled: false,
    liftRefRms: 0.05,
    liftMaxDb: 7.5,
    liftPower: 0.34,
    reverbSend: 0.8,
    targetLufs: -6.0,
    softClipCeiling: 0.82,
    overlapLeveling: false
  )

func busIndex*(spec: SoundMixSpec, name: string): int =
  for i, b in spec.buses:
    if b.name == name: return i
  -1

func busNames*(spec: SoundMixSpec): seq[string] =
  result = newSeqOfCap[string](spec.buses.len)
  for b in spec.buses: result.add b.name

# --- Compile-Time Validators (Run inside `const` / `static:` AND runtime!) ---

func validateBand(loHz, hiHz: float64, label: string) =
  if not isFiniteVal(loHz) or not isFiniteVal(hiHz):
    raise newException(ValueError, "Non-finite frequency band in " & label)
  if loHz < 0.0 or hiHz < 0.0:
    raise newException(ValueError, "Negative frequency in " & label)
  if loHz > 0.0 and hiHz > 0.0 and loHz >= hiHz:
    raise newException(ValueError, "Band loHz (" & $loHz & ") must be < hiHz (" & $hiHz & ") in " & label)
  if hiHz > 23500.0:
    raise newException(ValueError, "Band hiHz (" & $hiHz & ") exceeds 48 kHz Nyquist safety bound in " & label)

func detectDuckCycle(buses: seq[string], adj: seq[seq[int]]): seq[string] =
  ## 3-color DFS returning the cycle path if any cyclic ducking dependency exists.
  let n = buses.len
  var state = newSeq[int](n) # 0=unvisited, 1=visiting, 2=done
  var stack: seq[int] = @[]
  proc dfs(u: int): seq[string] =
    state[u] = 1
    stack.add u
    for v in adj[u]:
      if state[v] == 1:
        var cyc: seq[string] = @[]
        var started = false
        for s in stack:
          if s == v: started = true
          if started: cyc.add buses[s]
        cyc.add buses[v]
        return cyc
      elif state[v] == 0:
        let res = dfs(v)
        if res.len > 0: return res
    discard stack.pop()
    state[u] = 2
    @[]
  for i in 0 ..< n:
    if state[i] == 0:
      let cyc = dfs(i)
      if cyc.len > 0: return cyc
  @[]

func validateMixSpec*(spec: SoundMixSpec): SoundMixSpec =
  ## Validates bus uniqueness, frequency/gain/LUFS bounds, and verifies the ducking graph is a DAG.
  if spec.buses.len == 0:
    raise newException(ValueError, "SoundMix '" & spec.name & "' requires at least one bus")
  var names: seq[string] = @[]
  for b in spec.buses:
    if b.name.len == 0:
      raise newException(ValueError, "Bus name cannot be empty in " & spec.name)
    if b.name in names:
      raise newException(ValueError, "Duplicate bus '" & b.name & "' in " & spec.name)
    names.add b.name
    validateBand(b.loHz, b.hiHz, "bus '" & b.name & "'")
    validateBand(b.presenceLoHz, b.presenceHiHz, "presence on bus '" & b.name & "'")
    if b.reverbSend < 0.0 or b.reverbSend > 4.0:
      raise newException(ValueError, "reverbSend out of range (0..4) on bus '" & b.name & "'")
    if b.role == brHero:
      if b.targetLufs < -36.0 or b.targetLufs > -1.0:
        raise newException(ValueError, "Hero bus '" & b.name & "' targetLufs must be in -36..-1 LUFS")
      if b.softClipCeiling <= 0.05 or b.softClipCeiling > 1.5:
        raise newException(ValueError, "Hero bus '" & b.name & "' softClipCeiling must be in 0.05..1.5")

  validateBand(spec.space.loHz, spec.space.hiHz, "space in " & spec.name)
  if spec.space.wet < 0.0 or spec.space.wet > 1.5:
    raise newException(ValueError, "space wet must be in 0..1.5 in " & spec.name)
  if spec.master.ceilingDb > -0.1 or spec.master.ceilingDb < -18.0:
    raise newException(ValueError, "master ceilingDb must be in -18..-0.1 dBFS in " & spec.name)
  if spec.master.bedLufs < -36.0 or spec.master.bedLufs > -3.0:
    raise newException(ValueError, "master bedLufs must be in -36..-3 LUFS in " & spec.name)

  # Build directed ducking graph and verify acyclic DAG
  var adj = newSeq[seq[int]](names.len)
  for r in spec.duckRules:
    let srcIdx = spec.busIndex(r.sourceBus)
    if srcIdx < 0:
      raise newException(ValueError, "Unknown ducking source bus '" & r.sourceBus & "' in " & spec.name)
    if r.targetBuses.len == 0:
      raise newException(ValueError, "Ducking rule from '" & r.sourceBus & "' has no target buses")
    if r.kind in {drBroadband, drSpectralCarve, drPreImpact}:
      if not (r.depthDb < 0.0 and r.depthDb >= -60.0):
        raise newException(ValueError, "Ducking depthDb from '" & r.sourceBus & "' must be negative (-60..<0 dB), got " & $r.depthDb)
    if r.kind == drSpectralCarve:
      if r.loHz <= 16.0 or r.hiHz <= r.loHz:
        raise newException(ValueError, "Spectral carve from '" & r.sourceBus & "' requires valid band loHz < hiHz")
      validateBand(r.loHz, r.hiHz, "spectral carve from '" & r.sourceBus & "'")
    if r.kind == drPreImpact and r.preMs <= 0.0:
      raise newException(ValueError, "preImpact rule from '" & r.sourceBus & "' requires preMs > 0")
    if r.kind == drYield and r.fadeMs <= 0.0:
      raise newException(ValueError, "yieldBus rule from '" & r.sourceBus & "' requires fadeMs > 0")
    for tb in r.targetBuses:
      let dstIdx = spec.busIndex(tb)
      if dstIdx < 0:
        raise newException(ValueError, "Unknown ducking target bus '" & tb & "' in " & spec.name)
      if dstIdx == srcIdx:
        raise newException(ValueError, "Self-ducking is forbidden on bus '" & tb & "' in " & spec.name)
      if r.kind == drYield and spec.buses[dstIdx].role != brHero:
        raise newException(ValueError, "yieldBus target '" & tb & "' must have role brHero")
      if dstIdx notin adj[srcIdx]:
        adj[srcIdx].add dstIdx

  let cycle = detectDuckCycle(names, adj)
  if cycle.len > 0:
    raise newException(ValueError, "Cyclic ducking dependency in " & spec.name & ": " & cycle.join(" -> "))
  spec

func validateRecipe*(spec: SoundRecipeSpec, validBuses: openArray[string] = @[]): SoundRecipeSpec =
  ## Validates a compound sound recipe (buses, bands, spans, scatter counts).
  if spec.name.len == 0:
    raise newException(ValueError, "SoundRecipe requires a name")
  if spec.layers.len == 0:
    raise newException(ValueError, "SoundRecipe '" & spec.name & "' requires at least one layer")
  for idx, lyr in spec.layers:
    let lbl = "recipe '" & spec.name & "' layer #" & $(idx + 1)
    if lyr.busName.len == 0:
      raise newException(ValueError, "Missing bus in " & lbl)
    if validBuses.len > 0 and lyr.busName notin validBuses:
      raise newException(ValueError, "Unknown bus '" & lyr.busName & "' in " & lbl)
    validateBand(lyr.loHz, lyr.hiHz, lbl)
    if lyr.attackSec < 0.0 or lyr.tailSec < 0.0:
      raise newException(ValueError, "Negative attack/tail in " & lbl)
    case lyr.kind
    of rlkAtom, rlkMirror:
      if lyr.atoms.len == 0:
        raise newException(ValueError, "Missing atom(s) in " & lbl)
      if lyr.spanSec <= 0.002:
        raise newException(ValueError, "span must be > 0.002 s in " & lbl)
    of rlkScatter:
      if lyr.atoms.len == 0:
        raise newException(ValueError, "Missing atom pool in " & lbl)
      if lyr.count < 1:
        raise newException(ValueError, "scatter count must be >= 1 in " & lbl)
      if lyr.windowSec <= 0.005:
        raise newException(ValueError, "scatter window must be > 0.005 s in " & lbl)
      if lyr.curveExp <= 0.05:
        raise newException(ValueError, "scatter curve must be > 0.05 in " & lbl)
    of rlkSubPunch:
      if lyr.startHz < lyr.endHz or lyr.endHz < 16.0:
        raise newException(ValueError, "subPunch requires startHz >= endHz >= 16 Hz in " & lbl)
      if lyr.decaySec <= 0.005:
        raise newException(ValueError, "subPunch decay must be > 0.005 s in " & lbl)
  spec

# --- Narrative Sound Editor (Compile-Time Editorial Linter!) ---

func isHighEnergy(p: SoundPosture): bool {.inline.} =
  p in {spDriving, spImpact, spClimax, spPayoff}

func isContrastQuiet(p: SoundPosture): bool {.inline.} =
  p in {spHush, spIntimate, spQuiet, spAftermath}

func soundNotes*(story: SoundStorySpec, validBuses: openArray[string] = @[],
                 rules = defaultSoundRules): seq[SoundNote] =
  ## Audits a `SoundStorySpec` for structural bugs, bus conflicts, dynamic contrast,
  ## payoff preparation, and audio motif plant/payoff continuity. Runs at compile time!
  if story.beats.len == 0:
    result.add SoundNote(code: "empty", message: "Sound story has no beats.",
                         fix: "Add at least one beat.", severity: snProblem)
    return

  var seenNames: seq[string] = @[]
  var planted: seq[tuple[motif, beat: string]] = @[]
  var paid: seq[tuple[motif, beat: string]] = @[]
  var highCount = 0
  var quietCount = 0
  var hasAnyBreath = false

  template allowed(b: SoundBeatSpec, code: string): bool =
    code in b.allows

  for i, b in story.beats:
    if b.name.len == 0:
      result.add SoundNote(code: "unnamed-beat", message: "Beat #" & $(i + 1) & " has no name.",
                           fix: "Give every beat a distinct name.", severity: snProblem)
    elif b.name in seenNames:
      result.add SoundNote(code: "duplicate-beat", beat: b.name,
                           message: "Duplicate beat name '" & b.name & "'.",
                           fix: "Rename one of the beats.", severity: snProblem)
    else:
      seenNames.add b.name

    let dur = b.stopSec - b.startSec
    if dur <= 0.0:
      result.add SoundNote(code: "bad-span", beat: b.name,
                           message: "Beat duration must be positive (" & $b.startSec & ".." & $b.stopSec & ").",
                           fix: "Set stopSec > startSec.", severity: snProblem)
    if i > 0 and b.startSec < story.beats[i - 1].stopSec - 1e-6:
      result.add SoundNote(code: "overlap", beat: b.name,
                           message: "Beat starts before previous beat ends.",
                           fix: "Order beats monotonically or use prelap/carry for J/L-cuts.", severity: snProblem)
    if b.prelapSec < 0.0 or b.carrySec < 0.0:
      result.add SoundNote(code: "bad-transition", beat: b.name,
                           message: "prelap and carry must be >= 0.",
                           fix: "Use nonnegative J-cut/L-cut durations.", severity: snProblem)
    if i > 0 and b.prelapSec > (story.beats[i - 1].stopSec - story.beats[i - 1].startSec):
      result.add SoundNote(code: "bad-transition", beat: b.name,
                           message: "J-cut prelap exceeds the previous beat's duration.",
                           fix: "Shorten prelap so it stays inside the prior beat.", severity: snWarning)
    if b.carrySec > dur and dur > 0.0:
      result.add SoundNote(code: "bad-transition", beat: b.name,
                           message: "L-cut carry exceeds the current beat's duration.",
                           fix: "Shorten carry to fit within this beat.", severity: snWarning)

    # Bus validity & role conflict checks
    if validBuses.len > 0:
      if b.leadBus.len > 0 and b.leadBus notin validBuses:
        result.add SoundNote(code: "unknown-bus", beat: b.name,
                             message: "Unknown lead bus '" & b.leadBus & "'.",
                             fix: "Pick a bus declared in the console.", severity: snProblem)
      for bn in b.supportBuses:
        if bn notin validBuses:
          result.add SoundNote(code: "unknown-bus", beat: b.name,
                               message: "Unknown support bus '" & bn & "'.",
                               fix: "Pick a bus declared in the console.", severity: snProblem)
      for bn in b.recedeBuses:
        if bn notin validBuses:
          result.add SoundNote(code: "unknown-bus", beat: b.name,
                               message: "Unknown recede bus '" & bn & "'.",
                               fix: "Pick a bus declared in the console.", severity: snProblem)
      for bn in b.dropBuses:
        if bn notin validBuses:
          result.add SoundNote(code: "unknown-bus", beat: b.name,
                               message: "Unknown drop bus '" & bn & "'.",
                               fix: "Pick a bus declared in the console.", severity: snProblem)
      for ov in b.overrides:
        if ov.busName notin validBuses:
          result.add SoundNote(code: "unknown-bus", beat: b.name,
                               message: "Unknown override bus '" & ov.busName & "'.",
                               fix: "Pick a bus declared in the console.", severity: snProblem)
      for sw in b.swells:
        if sw.busName notin validBuses:
          result.add SoundNote(code: "unknown-bus", beat: b.name,
                               message: "Unknown swell bus '" & sw.busName & "'.",
                               fix: "Pick a bus declared in the console.", severity: snProblem)

    if b.leadBus.len > 0 and (b.leadBus in b.recedeBuses or b.leadBus in b.dropBuses):
      result.add SoundNote(code: "bus-conflict", beat: b.name,
                           message: "Bus '" & b.leadBus & "' cannot both lead and recede/drop.",
                           fix: "Keep each bus in one narrative tier per beat.", severity: snProblem)
    for sb in b.supportBuses:
      if sb in b.dropBuses:
        result.add SoundNote(code: "bus-conflict", beat: b.name,
                             message: "Bus '" & sb & "' cannot both support and drop.",
                             fix: "Remove '" & sb & "' from support or drop.", severity: snProblem)

    if rules.requireFocus and b.posture != spHush and b.leadBus.len == 0 and not allowed(b, "missing-focus"):
      result.add SoundNote(code: "missing-focus", beat: b.name,
                           message: "Beat has no foreground lead bus (who owns the ear?).",
                           fix: "Set `lead: <bus>` or use `posture: hush`.", severity: snProblem)

    if b.posture.isHighEnergy: inc highCount
    if b.posture.isContrastQuiet: inc quietCount
    if b.breaths.len > 0: hasAnyBreath = true

    if rules.checkPayoffPrep and b.posture in {spClimax, spPayoff} and not allowed(b, "unprepared-payoff"):
      let prevLower = (i > 0) and (story.beats[i - 1].posture notin {spClimax, spPayoff})
      if not prevLower and b.breaths.len == 0 and b.prelapSec <= 0.0:
        result.add SoundNote(code: "unprepared-payoff", beat: b.name,
                             message: "Climax/payoff beat has no contrast setup, breath, or J-cut prelap.",
                             fix: "Add a short `breath`, a `prelap`, or lower the preceding beat's posture.",
                             severity: snWarning)

    for m in b.plants: planted.add (m, b.name)
    for m in b.pays: paid.add (m, b.name)

  # Dynamic contrast across the story (prevent wall-of-loudness)
  if story.beats.len >= rules.minBeatsForContrast and highCount == story.beats.len and not hasAnyBreath:
    var anyAllow = false
    for b in story.beats:
      if allowed(b, "wall-of-loudness"): anyAllow = true
    if not anyAllow:
      result.add SoundNote(code: "wall-of-loudness",
                           message: "Every beat is high-energy with no quiet/aftermath contrast or breath.",
                           fix: "Give at least one beat a quiet/intimate/aftermath posture or dramatic breath so the climax feels huge.",
                           severity: snWarning)

  if rules.checkMotifs:
    for p in planted:
      var found = false
      for q in paid:
        if q.motif == p.motif: found = true
      if not found:
        result.add SoundNote(code: "unpaid-motif", beat: p.beat,
                             message: "Planted audio motif '" & p.motif & "' is never paid off.",
                             fix: "Add `payoff: \"" & p.motif & "\"` in a later beat or remove the plant.",
                             severity: snWarning)
    for q in paid:
      var found = false
      for p in planted:
        if p.motif == q.motif: found = true
      if not found:
        result.add SoundNote(code: "unplanted-motif", beat: q.beat,
                             message: "Audio motif '" & q.motif & "' pays off without being planted earlier.",
                             fix: "Add `plant: \"" & q.motif & "\"` in an earlier beat.",
                             severity: snWarning)

func approved*(story: SoundStorySpec, validBuses: openArray[string] = @[],
               rules = defaultSoundRules): SoundStorySpec =
  ## Refuses a sound story with any `snProblem` editorial note. In a `const`, stops compilation!
  for n in story.soundNotes(validBuses, rules):
    if n.severity == snProblem:
      let loc = if n.beat.len > 0: " in '" & n.beat & "'" else: ""
      raise newException(ValueError, n.code & loc & ": " & n.message & " " & n.fix)
  story

func formatSoundReport*(story: SoundStorySpec, validBuses: openArray[string] = @[],
                        rules = defaultSoundRules): string =
  ## Formats a human-readable sound spotting sheet and editorial review.
  var lines: seq[string] = @[]
  let totalDur = if story.beats.len > 0: story.beats[^1].stopSec else: 0.0
  lines.add "Sound Story: " & story.title & " (" & formatFloat(totalDur, ffDecimal, 2) & " s, " & $story.beats.len & " beats)"
  for b in story.beats:
    let spanStr = formatFloat(b.startSec, ffDecimal, 2) & ".." & formatFloat(b.stopSec, ffDecimal, 2) & "s"
    var detail = "  [" & spanStr & "] " & b.name & "  posture=" & $b.posture & "  persp=" & $b.perspective
    if b.leadBus.len > 0: detail.add "  lead=" & b.leadBus
    if b.recedeBuses.len > 0: detail.add "  recede=" & b.recedeBuses.join(",")
    if b.dropBuses.len > 0: detail.add "  drop=" & b.dropBuses.join(",")
    if b.prelapSec > 0.0: detail.add "  J-cut=-" & formatFloat(b.prelapSec, ffDecimal, 2) & "s"
    if b.carrySec > 0.0: detail.add "  L-cut=+" & formatFloat(b.carrySec, ffDecimal, 2) & "s"
    lines.add detail
    if b.note.len > 0:
      lines.add "      note: " & b.note
  let notes = story.soundNotes(validBuses, rules)
  if notes.len == 0:
    lines.add "  Editorial check: CLEAN (0 notes)"
  else:
    for n in notes:
      let loc = if n.beat.len > 0: " (" & n.beat & ")" else: ""
      lines.add "  [" & $n.severity & "] " & n.code & loc & ": " & n.message & " " & n.fix
  lines.join("\n")

# =============================================================================
# 5. Runtime Mixer, Recipe Triggering & Narrative Automation Renderer
# =============================================================================

type
  FaderPoint* = object
    tSec*: float64
    gainDb*: float64

  HeroClip* = object
    busName*: string
    startSec*: float64
    samples*: seq[float64]
    panCurve*: seq[float64]
    attackSec*, tailSec*: float64
    reverbScale*: float64

  HeroWindow* = object
    busName*: string
    startSec*, stopSec*: float64
    reverbScale*: float64

  ImpactMarker* = object
    busName*: string
    tSec*: float64
    weight*: float64

  SoundMixer* = object
    spec*: SoundMixSpec
    sampleRate*: int
    totalSamples*: int
    buses*: Table[string, MixStereo]
    heroClips*: seq[HeroClip]
    heroWindows*: seq[HeroWindow]
    impacts*: seq[ImpactMarker]
    rides*: Table[string, seq[FaderPoint]]

func newSoundMixer*(spec: SoundMixSpec, durationSec: float64, sampleRate = 48000): SoundMixer =
  discard validateMixSpec(spec)
  let sr = max(8000, sampleRate)
  let n = max(1, int(round(max(0.05, durationSec) * float64(sr))))
  result = SoundMixer(
    spec: spec,
    sampleRate: sr,
    totalSamples: n,
    buses: initTable[string, MixStereo](),
    rides: initTable[string, seq[FaderPoint]]()
  )
  for b in spec.buses:
    result.buses[b.name] = newMixStereoSamples(sr, n)

func requireBus(mixer: SoundMixer, busName: string) =
  if not mixer.buses.hasKey(busName):
    raise newException(ValueError, "Unknown bus '" & busName & "' in mixer '" & mixer.spec.name & "'")

func bus*(mixer: var SoundMixer, name: string): var MixStereo {.inline.} =
  mixer.requireBus(name)
  mixer.buses[name]

func bus*[B: enum](mixer: var SoundMixer, b: B): var MixStereo {.inline.} =
  mixer.bus($b)

func atom*(bank: SoundBank, name: string): SoundAtom {.inline.} =
  bank.atoms[name]

func addStem*(mixer: var SoundMixer, busName: string, stem: MixStereo, gainDb = 0.0, offsetSec = 0.0) =
  ## Mixes a pre-rendered stereo stem into `busName`.
  mixer.requireBus(busName)
  let g = dbToGain(gainDb)
  let k0 = int(round(offsetSec * float64(mixer.sampleRate)))
  let srcLen = min(stem.left.len, stem.right.len)
  let a = max(0, -k0)
  let b = min(srcLen, mixer.totalSamples - k0)
  if a >= b: return
  for i in a ..< b:
    mixer.buses[busName].left[k0 + i] += stem.left[i] * g
    mixer.buses[busName].right[k0 + i] += stem.right[i] * g

func addFaderRide*(mixer: var SoundMixer, busName: string, points: openArray[FaderPoint]) =
  mixer.requireBus(busName)
  var sortedPts = @points
  sortedPts.sort(proc(a, b: FaderPoint): int = cmp(a.tSec, b.tSec))
  mixer.rides[busName] = sortedPts

func markImpact*(mixer: var SoundMixer, busName: string, tSec: float64, weight = 1.0) =
  mixer.requireBus(busName)
  mixer.impacts.add ImpactMarker(busName: busName, tSec: tSec, weight: clamp(weight, 0.1, 2.0))

func placeHeroClip*(mixer: var SoundMixer, busName: string, startSec: float64,
                    mono: openArray[float64], panCurve: openArray[float64] = @[0.0],
                    attackSec = 0.008, tailSec = 0.05, reverbScale = 1.0) =
  ## Registers an individual hero clip (e.g. a voice line or grunt) to be independently
  ## active-window LUFS mastered, overlap-leveled, and overlaid above the mastered bed.
  mixer.requireBus(busName)
  let idx = mixer.spec.busIndex(busName)
  if mixer.spec.buses[idx].role != brHero:
    raise newException(ValueError, "placeHeroClip requires a brHero bus, got '" & busName & "'")
  mixer.heroClips.add HeroClip(
    busName: busName,
    startSec: startSec,
    samples: @mono,
    panCurve: if panCurve.len > 0: @panCurve else: @[0.0],
    attackSec: attackSec,
    tailSec: tailSec,
    reverbScale: reverbScale
  )

func markHeroWindow*(mixer: var SoundMixer, busName: string, startSec, stopSec: float64, reverbScale = 1.0) =
  ## Marks an explicit time window on a `brHero` bus (e.g. a transformation payoff) so
  ## everything layered into that bus during `startSec..stopSec` is independently mastered.
  mixer.requireBus(busName)
  let idx = mixer.spec.busIndex(busName)
  if mixer.spec.buses[idx].role != brHero:
    raise newException(ValueError, "markHeroWindow requires a brHero bus, got '" & busName & "'")
  if stopSec <= startSec:
    raise newException(ValueError, "markHeroWindow requires stopSec > startSec")
  mixer.heroWindows.add HeroWindow(busName: busName, startSec: startSec, stopSec: stopSec, reverbScale: reverbScale)

func triggerRecipe*(mixer: var SoundMixer, bank: SoundBank, recipe: SoundRecipeSpec,
                    tSec: float64, pan = 0.0, levelDb = 0.0,
                    pitchScale = 1.0, spanScale = 1.0,
                    variation = 0, seed = 482'u64, recordImpact = true) =
  ## Triggers all layers of a compound `SoundRecipeSpec` onto their respective buses.
  var rng = initRng(seed xor uint64((variation + 1) * 2654435761))
  let masterGain = dbToGain(levelDb)
  var impactRecorded: seq[string] = @[]

  for lIdx, lyr in recipe.layers:
    mixer.requireBus(lyr.busName)
    let bIdx = mixer.spec.busIndex(lyr.busName)
    if recordImpact and mixer.spec.buses[bIdx].role == brImpact and lyr.busName notin impactRecorded:
      mixer.impacts.add ImpactMarker(busName: lyr.busName, tSec: tSec, weight: clamp(masterGain, 0.2, 2.0))
      impactRecorded.add lyr.busName

    let lyrGain = dbToGain(lyr.gainDb) * masterGain
    let spanEff = max(0.01, lyr.spanSec * spanScale)
    var scaledPitch = newSeqOfCap[float64](max(1, lyr.pitchCurve.len))
    if lyr.pitchCurve.len == 0:
      scaledPitch.add max(0.12, pitchScale)
    else:
      for pv in lyr.pitchCurve:
        scaledPitch.add max(0.12, pv * pitchScale)

    case lyr.kind
    of rlkAtom:
      let aName = lyr.atoms[(variation + lIdx) mod lyr.atoms.len]
      if not bank.hasAtom(aName): continue
      var panPts = newSeqOfCap[float64](max(1, lyr.panCurve.len))
      if lyr.panCurve.len == 0:
        panPts.add clamp(pan, -0.94, 0.94)
      else:
        for po in lyr.panCurve:
          panPts.add clamp(pan + po, -0.94, 0.94)
      playAtomTrajectory(
        mixer.buses[lyr.busName], bank.atoms[aName],
        tSec + lyr.atSec, lyrGain, panPts, scaledPitch, spanEff,
        loHz = lyr.loHz, hiHz = lyr.hiHz, sliceStartSec = lyr.sliceStartSec,
        attackSec = lyr.attackSec, tailSec = lyr.tailSec,
        rmsCalibrated = lyr.rmsCalibrated
      )

    of rlkMirror:
      # Opposing stereo pair fanning out to pan - spread and pan + spread with slight pitch decorrelation
      for sideIdx in 0 .. 1:
        let aName = lyr.atoms[(variation + sideIdx) mod lyr.atoms.len]
        if not bank.hasAtom(aName): continue
        let sign = if sideIdx == 0: -1.0 else: 1.0
        let detune = if sideIdx == 0: 0.97 else: 1.03
        var sidePitch = newSeq[float64](scaledPitch.len)
        for k, pv in scaledPitch: sidePitch[k] = pv * detune
        let panStart = clamp(pan, -0.94, 0.94)
        let panEnd = clamp(pan + sign * lyr.spreadEnd, -0.94, 0.94)
        playAtomTrajectory(
          mixer.buses[lyr.busName], bank.atoms[aName],
          tSec + lyr.atSec + float64(sideIdx) * lyr.staggerSec,
          lyrGain * (if sideIdx == 0: 1.0 else: 0.88),
          [panStart, panEnd], sidePitch, spanEff,
          loHz = lyr.loHz, hiHz = lyr.hiHz, sliceStartSec = lyr.sliceStartSec,
          attackSec = lyr.attackSec, tailSec = lyr.tailSec,
          rmsCalibrated = lyr.rmsCalibrated
        )

    of rlkScatter:
      # Cascading discrete grains/chunks over windowSec with power curve, alternating stereo spread & roll-off
      let cnt = max(1, lyr.count)
      for k in 0 ..< cnt:
        let frac = (float64(k) + 0.4) / float64(cnt)
        let dt = lyr.atSec + lyr.windowSec * pow(frac, lyr.curveExp)
        let aName = lyr.atoms[(variation + k) mod lyr.atoms.len]
        if not bank.hasAtom(aName): continue
        let sign = if ((variation + k) and 1) == 0: 1.0 else: -1.0
        let spread = lyr.spreadStart + (lyr.spreadEnd - lyr.spreadStart) * frac
        let p0 = clamp(pan + sign * (spread * 0.45), -0.94, 0.94)
        let p1 = clamp(pan + sign * spread, -0.94, 0.94)
        let spd0 = evalCurve(scaledPitch, frac) * (1.0 + 0.04 * rng.nextSigned())
        let gK = lyrGain * dbToGain(lyr.fadeDb * frac)
        let grainSpan = max(0.04, if lyr.spanSec > 0.01: lyr.spanSec * spanScale else: 0.24)
        playAtomTrajectory(
          mixer.buses[lyr.busName], bank.atoms[aName],
          tSec + dt, gK, [p0, p1], [spd0], grainSpan,
          loHz = lyr.loHz, hiHz = lyr.hiHz, sliceStartSec = lyr.sliceStartSec,
          attackSec = max(0.002, lyr.attackSec), tailSec = max(0.04, min(lyr.tailSec, grainSpan * 0.65)),
          rmsCalibrated = lyr.rmsCalibrated
        )

    of rlkSubPunch:
      var tex: seq[float64] = @[]
      if lyr.atoms.len > 0 and bank.hasAtom(lyr.atoms[0]):
        tex = bank.atoms[lyr.atoms[0]].samples
      addSubPunch(
        mixer.buses[lyr.busName], tSec + lyr.atSec, pan, lyrGain,
        startHz = lyr.startHz, endHz = lyr.endHz,
        decaySec = lyr.decaySec, spanSec = if lyr.spanSec > 0.02: lyr.spanSec else: 0.24,
        textureSamples = tex
      )

# --- Story Automation Compilation ---

func postureBaseDb(p: SoundPosture, role: BusRole): float64 =
  case p
  of spHush:      -14.0
  of spIntimate:  (if role == brDetail: 1.5 elif role == brBed: -6.0 else: -4.0)
  of spQuiet:     (if role == brBed: -4.0 else: -5.0)
  of spBuilding:  (if role == brAction: 0.5 else: -1.5)
  of spDriving:   0.0
  of spImpact:    (if role == brImpact: 1.5 else: 0.0)
  of spClimax:    (if role in {brImpact, brAction}: 2.0 else: 0.5)
  of spPayoff:    (if role == brHero: 0.0 else: -2.5)
  of spAftermath: (if role == brBed: 2.0 elif role == brDetail: 1.0 else: -7.0)

func perspectiveParams(p: SoundPerspective): tuple[wetScale, lpHz: float64] =
  case p
  of persClose:      (0.55, 16500.0)
  of persMedium:     (1.00, 14000.0)
  of persWide:       (1.40, 9800.0)
  of persDistant:    (1.80, 5200.0)
  of persSubjective: (1.25, 1900.0)

func beatBusTargetDb(b: SoundBeatSpec, bus: BusSpec): float64 =
  # Explicit override always wins
  for ov in b.overrides:
    if ov.busName == bus.name:
      return ov.gainDb
  let base = postureBaseDb(b.posture, bus.role)
  if bus.name in b.dropBuses: return -48.0
  if bus.name == b.leadBus: return base + 1.5
  if bus.name in b.supportBuses: return base - 2.0
  if bus.name in b.recedeBuses: return base - 9.0
  base - 4.0

func evalFaderRideDb(pts: openArray[FaderPoint], tSec: float64): float64 =
  if pts.len == 0: return 0.0
  if tSec <= pts[0].tSec: return pts[0].gainDb
  if tSec >= pts[^1].tSec: return pts[^1].gainDb
  var lo = 0
  var hi = pts.high
  while hi - lo > 1:
    let mid = (lo + hi) shr 1
    if pts[mid].tSec <= tSec: lo = mid
    else: hi = mid
  let a = pts[lo]
  let b = pts[hi]
  let dt = max(1e-6, b.tSec - a.tSec)
  let u = clamp((tSec - a.tSec) / dt, 0.0, 1.0)
  a.gainDb + u * (b.gainDb - a.gainDb)

func applyStoryAutomation(buses: var Table[string, MixStereo], spec: SoundMixSpec,
                          story: SoundStorySpec, sr, n: int): seq[float64] =
  ## Applies beat-level focus/posture/J-cut/L-cut/breath/swell automation curves to non-hero
  ## buses and returns per-sample perspective `wetScale` curve for the spatial send.
  result = newSeq[float64](n)
  for i in 0 ..< n: result[i] = 1.0
  if story.beats.len == 0: return
  let srF = float64(sr)

  # Perspective wet-scale curve
  for i in 0 ..< n:
    let t = float64(i) / srF
    var bi = story.beats.high
    for k, b in story.beats:
      if t < b.stopSec:
        bi = k
        break
    let b = story.beats[bi]
    let (wCur, _) = perspectiveParams(b.perspective)
    if bi > 0 and not b.cut:
      let (wPrev, _) = perspectiveParams(story.beats[bi - 1].perspective)
      let glide = clamp((t - b.startSec) / 0.45, 0.0, 1.0)
      let sm = glide * glide * (3.0 - 2.0 * glide)
      result[i] = wPrev + (wCur - wPrev) * sm
    else:
      result[i] = wCur

  # Per-bus narrative gain automation
  for bus in spec.buses:
    if bus.role == brHero: continue
    var gainCurve = newSeq[float64](n)
    # Compute base target dB per beat with smooth J-cut (prelap) / L-cut (carry) transitions
    var beatTargets = newSeq[float64](story.beats.len)
    for k, b in story.beats:
      beatTargets[k] = beatBusTargetDb(b, bus)

    for i in 0 ..< n:
      let t = float64(i) / srF
      var bi = story.beats.high
      for k, b in story.beats:
        if t < b.stopSec:
          bi = k
          break
      var db = beatTargets[bi]
      let b = story.beats[bi]

      # J-cut prelap: if next beat wants this bus to lead/support early, ramp in before cut
      if bi + 1 < story.beats.len:
        let nxt = story.beats[bi + 1]
        if nxt.prelapSec > 0.005 and t >= nxt.startSec - nxt.prelapSec:
          let u = clamp((t - (nxt.startSec - nxt.prelapSec)) / nxt.prelapSec, 0.0, 1.0)
          let sm = u * u * (3.0 - 2.0 * u)
          if beatTargets[bi + 1] > db:
            db = db + (beatTargets[bi + 1] - db) * sm

      # L-cut carry: if previous beat was louder and carries past cut, ease down gracefully
      if bi > 0:
        let carrySpan = max(0.08, b.carrySec)
        if t < b.startSec + carrySpan:
          let u = clamp((t - b.startSec) / carrySpan, 0.0, 1.0)
          let sm = u * u * (3.0 - 2.0 * u)
          db = beatTargets[bi - 1] + (db - beatTargets[bi - 1]) * sm

      # Swells within beat (e.g., aftermath street rise)
      for sw in b.swells:
        if sw.busName == bus.name:
          let swStart = b.startSec + sw.delaySec
          if t >= swStart:
            let u = clamp((t - swStart) / max(0.02, sw.overSec), 0.0, 1.0)
            let sm = u * u * (3.0 - 2.0 * u)
            db += sw.deltaDb * sm

      # Dramatic breaths (brief pre-impact / pre-turn vacuum)
      for br in b.breaths:
        let t0 = b.startSec + br.atOffsetSec
        let dur = max(0.015, br.durationSec)
        let rel = max(0.04, dur * 1.6)
        if t >= t0 and t <= t0 + dur + rel:
          var env = 0.0
          if t <= t0 + dur * 0.35:
            env = (t - t0) / max(0.004, dur * 0.35)
          elif t <= t0 + dur:
            env = 1.0
          else:
            env = 1.0 - (t - (t0 + dur)) / rel
          db += br.depthDb * clamp(env, 0.0, 1.0)

      gainCurve[i] = dbToGain(db)

    for i in 0 ..< n:
      buses[bus.name].left[i] *= gainCurve[i]
      buses[bus.name].right[i] *= gainCurve[i]

func renderMix*(mixer: SoundMixer, story = SoundStorySpec(), seed = 482'u64): MixStereo =
  ## Executes the full multi-stage narrative mixdown:
  ##   1. Per-bus tone shaping, presence boosts, dynamic lift, and trims
  ##   2. Story-beat focus/posture/J-L-cut/breath/swell automation + manual fader rides
  ##   3. Pre-impact breath masks and non-hero sidechain ducking
  ##   4. Hero spectral presence-band carving (scoops mid-band while preserving sub & transients)
  ##   5. Bed stereo canyon/room space + decay expansion + LUFS mastering (with headroom)
  ##   6. Independent hero clip & window mastering (active-window LUFS, overlap leveling, yield rules)
  ##   7. Hero-to-bed priority ducking + hero overlay + peak-only lookahead limiter
  let sr = mixer.sampleRate
  let srF = float64(sr)
  let n = mixer.totalSamples
  let spec = mixer.spec

  # Clone working buses so `mixer` stays immutable & re-renderable
  var work = initTable[string, MixStereo]()
  for b in spec.buses:
    work[b.name] = mixer.buses[b.name]

  # 1. Per-bus conditioning (band filter, presence boost, lift, trim)
  for b in spec.buses:
    if b.loHz > 16.0 or b.hiHz > 30.0:
      filterBandInPlace(work[b.name], b.loHz, b.hiHz)
    if b.liftEnabled:
      liftQuietMotion(work[b.name], b.liftRefRms, dbToGain(b.liftMaxDb), b.liftPower)
    if b.presenceBoostDb > 0.05 and b.presenceHiHz > b.presenceLoHz:
      let pres = filterBandStereo(work[b.name], b.presenceLoHz, b.presenceHiHz)
      let addGain = dbToGain(b.presenceBoostDb) - 1.0
      for i in 0 ..< n:
        work[b.name].left[i] += pres.left[i] * addGain
        work[b.name].right[i] += pres.right[i] * addGain
    if abs(b.trimDb) > 1e-4 and b.role != brHero:
      let g = dbToGain(b.trimDb)
      for i in 0 ..< n:
        work[b.name].left[i] *= g
        work[b.name].right[i] *= g

  # 2. Story-beat automation + explicit fader rides
  let wetScaleCurve = applyStoryAutomation(work, spec, story, sr, n)
  for busName, pts in mixer.rides.pairs:
    if pts.len == 0 or not work.hasKey(busName): continue
    for i in 0 ..< n:
      let g = dbToGain(evalFaderRideDb(pts, float64(i) / srF))
      work[busName].left[i] *= g
      work[busName].right[i] *= g

  # 3. Pre-impact breath masks (short pre-dip right before big hits so the transient cuts clear)
  for rule in spec.duckRules:
    if rule.kind != drPreImpact: continue
    let minGain = dbToGain(rule.depthDb)
    var mask = newSeq[float64](n)
    for i in 0 ..< n: mask[i] = 1.0
    let preS = max(0.01, rule.preMs * 0.001)
    let holdS = max(0.01, rule.holdMs * 0.001)
    let relS = max(0.02, rule.releaseMs * 0.001)
    for imp in mixer.impacts:
      if imp.busName != rule.sourceBus: continue
      let t = imp.tSec
      let i0 = max(0, int(floor((t - preS) * srF)))
      let i1 = min(n - 1, int(ceil((t + holdS + relS) * srF)))
      for i in i0 .. i1:
        let ts = float64(i) / srF
        var env = 0.0
        if ts < t - 0.010:
          env = clamp((ts - (t - preS)) / max(0.005, preS - 0.010), 0.0, 1.0)
        elif ts <= t + holdS:
          env = 1.0
        else:
          env = clamp(1.0 - (ts - (t + holdS)) / relS, 0.0, 1.0)
        let dip = 1.0 - (1.0 - minGain) * env * clamp(imp.weight, 0.35, 1.0)
        mask[i] *= dip
    for tb in rule.targetBuses:
      if spec.buses[spec.busIndex(tb)].role == brHero: continue
      for i in 0 ..< n:
        work[tb].left[i] *= mask[i]
        work[tb].right[i] *= mask[i]

  # 4. Pre-compute hero activity envelopes (needed for spectral carving & yield rules BEFORE mastering bed)
  var heroYieldStarts = initTable[string, seq[float64]]()
  for b in spec.buses:
    if b.role == brHero: heroYieldStarts[b.name] = @[]
  for hw in mixer.heroWindows:
    heroYieldStarts[hw.busName].add hw.startSec
  for hc in mixer.heroClips:
    heroYieldStarts[hc.busName].add hc.startSec

  # Build mastered hero stems & hero activity curves
  var heroMastered = initTable[string, MixStereo]()
  var heroEchoSend = initTable[string, MixStereo]()
  var heroActivity = initTable[string, seq[float64]]()

  for b in spec.buses:
    if b.role != brHero: continue
    var lead = newMixStereoSamples(sr, n)
    var echoSrc = newMixStereoSamples(sr, n)
    var overlapCount = newSeq[float64](n)
    var actMask = newSeq[float64](n)

    # Gather yield trigger times from higher-priority heroes
    var yielders: seq[tuple[tStart, fadeSec: float64]] = @[]
    for rule in spec.duckRules:
      if rule.kind == drYield and b.name in rule.targetBuses:
        for ts in heroYieldStarts.getOrDefault(rule.sourceBus, @[]):
          yielders.add (ts, rule.fadeMs * 0.001)

    # 4a. Individual hero clips (e.g., dialogue lines / grunts)
    for clip in mixer.heroClips:
      if clip.busName != b.name or clip.samples.len < 8: continue
      var lineBuf = newMixStereoSamples(sr, n)
      placeMonoCalibrated(lineBuf, clip.startSec, clip.samples, 1.0, clip.panCurve,
                          clip.attackSec, clip.tailSec, rmsCalibrated = true)
      let i0 = max(0, int(floor((clip.startSec - 0.02) * srF)))
      var i1 = min(n, int(ceil(clip.startSec * srF)) + clip.samples.len + sr div 50)
      if i1 <= i0 + 8: continue

      # Apply yield fade-out if a higher-priority hero starts while this clip is speaking
      for y in yielders:
        if clip.startSec < y.tStart and y.tStart < float64(i1) / srF:
          let cutSamp = min(i1, int(round((y.tStart + y.fadeSec * 1.15) * srF)))
          let fadeSamp = max(16, int(round(y.fadeSec * srF)))
          let fStart = max(i0, cutSamp - fadeSamp)
          for k in fStart ..< cutSamp:
            let g = pow(float64(cutSamp - 1 - k) / float64(max(1, cutSamp - fStart)), 1.5)
            lineBuf.left[k] *= g
            lineBuf.right[k] *= g
          i1 = cutSamp

      var seg = MixStereo(sampleRate: sr, left: lineBuf.left[i0 ..< i1], right: lineBuf.right[i0 ..< i1])
      if b.presenceBoostDb > 0.05 and b.presenceHiHz > b.presenceLoHz:
        let pres = filterBandStereo(seg, b.presenceLoHz, b.presenceHiHz)
        let addG = dbToGain(b.presenceBoostDb) - 1.0
        for k in 0 ..< seg.left.len:
          seg.left[k] += pres.left[k] * addG
          seg.right[k] += pres.right[k] * addG
      # Gentle syllable leveling (soft syllables come up toward loud ones)
      let env = rmsEnvelopeStereo(seg, windowMs = 60.0)
      var envMax = 1e-6
      for v in env:
        if v > envMax: envMax = v
      for k in 0 ..< seg.left.len:
        let g = clamp(pow(envMax / max(env[k], 1e-6), 0.35), 1.0, 2.2)
        seg.left[k] *= g
        seg.right[k] *= g
      # Iteratively match active-window LUFS + soft-clip
      for _ in 0 ..< 4:
        let curLufs = activeLufs(seg)
        if curLufs > -100.0:
          let sc = dbToGain(b.targetLufs - curLufs)
          for k in 0 ..< seg.left.len:
            seg.left[k] *= sc
            seg.right[k] *= sc
        applySoftClip(seg, b.softClipCeiling)

      for k in 0 ..< seg.left.len:
        lead.left[i0 + k] += seg.left[k]
        lead.right[i0 + k] += seg.right[k]
        echoSrc.left[i0 + k] += seg.left[k] * b.reverbSend * clip.reverbScale
        echoSrc.right[i0 + k] += seg.right[k] * b.reverbSend * clip.reverbScale
        overlapCount[i0 + k] += 1.0
        actMask[i0 + k] = 1.0

    # 4b. Marked hero windows on layered bus (e.g. transformations)
    for hw in mixer.heroWindows:
      if hw.busName != b.name: continue
      let i0 = max(0, int(floor((hw.startSec - 0.05) * srF)))
      let i1 = min(n, int(ceil((hw.stopSec + 0.65) * srF)))
      if i1 <= i0 + 32: continue
      var seg = MixStereo(sampleRate: sr, left: work[b.name].left[i0 ..< i1], right: work[b.name].right[i0 ..< i1])
      let coreEnd = min(seg.left.len, max(32, int(round((hw.stopSec - hw.startSec + 0.06) * srF))))
      # Bring quiet internal panels slightly up toward the loudest ones
      let env = rmsEnvelopeStereo(seg, windowMs = 90.0)
      var coreSq = 0.0
      for k in 0 ..< coreEnd:
        coreSq += 0.5 * (seg.left[k] * seg.left[k] + seg.right[k] * seg.right[k])
      let loud = max(1e-6, sqrt(coreSq / float64(coreEnd)))
      for k in 0 ..< seg.left.len:
        let g = clamp(pow(loud / max(env[k], 1e-6), 0.15), 0.8, 1.5)
        seg.left[k] = tanh((seg.left[k] * g) / (3.4 * loud))
        seg.right[k] = tanh((seg.right[k] * g) / (3.4 * loud))
      # Smooth entry & release envelope
      let nSeg = seg.left.len
      for k in 0 ..< nSeg:
        let tRel = float64(k) / srF
        let tRem = float64(nSeg - 1 - k) / srF
        let wEnv = clamp(tRel / 0.02, 0.0, 1.0) * pow(clamp(tRem / 0.42, 0.0, 1.0), 1.5)
        seg.left[k] *= wEnv
        seg.right[k] *= wEnv
      let coreSlice = MixStereo(sampleRate: sr, left: seg.left[0 ..< coreEnd], right: seg.right[0 ..< coreEnd])
      let curLufs = activeLufs(coreSlice)
      if curLufs > -100.0:
        let sc = dbToGain(b.targetLufs - curLufs)
        for k in 0 ..< nSeg:
          seg.left[k] *= sc
          seg.right[k] *= sc
      applySoftClip(seg, b.softClipCeiling)
      for k in 0 ..< nSeg:
        lead.left[i0 + k] += seg.left[k]
        lead.right[i0 + k] += seg.right[k]
        echoSrc.left[i0 + k] += seg.left[k] * b.reverbSend * hw.reverbScale
        echoSrc.right[i0 + k] += seg.right[k] * b.reverbSend * hw.reverbScale
        overlapCount[i0 + k] += 1.0
      let a0 = max(0, int(floor(hw.startSec * srF)))
      let a1 = min(n, int(ceil(hw.stopSec * srF)))
      for k in a0 ..< a1: actMask[k] = 1.0

    # Overlap leveling (two voices at once stay as loud as one!)
    if b.overlapLeveling:
      let smOverlap = smoothBoxEnvelope(overlapCount, max(16, int(round(0.12 * srF))))
      for i in 0 ..< n:
        let denom = sqrt(max(1.0, smOverlap[i]))
        lead.left[i] /= denom
        lead.right[i] /= denom
        echoSrc.left[i] /= denom
        echoSrc.right[i] /= denom

    heroMastered[b.name] = lead
    heroEchoSend[b.name] = echoSrc
    heroActivity[b.name] = actMask

  # 5. Spectral Presence-Band Carving (e.g., voices carve 320..3400 Hz out of beds, keeping sub & transients!)
  for rule in spec.duckRules:
    if rule.kind != drSpectralCarve: continue
    var ctrl = newSeq[float64](n)
    if heroMastered.hasKey(rule.sourceBus):
      let h = heroMastered[rule.sourceBus]
      let hEnv = rmsEnvelopeStereo(h, windowMs = max(25.0, rule.attackMs + 20.0))
      let shaped = attackReleaseEnvelope(hEnv, srF, rule.attackMs, rule.holdMs, rule.releaseMs)
      for i in 0 ..< n: ctrl[i] = clamp(shaped[i] / 0.08, 0.0, 1.0)
    else:
      let sEnv = rmsEnvelopeStereo(work[rule.sourceBus], windowMs = 45.0)
      let shaped = attackReleaseEnvelope(sEnv, srF, rule.attackMs, rule.holdMs, rule.releaseMs)
      for i in 0 ..< n: ctrl[i] = clamp(shaped[i] / 0.08, 0.0, 1.0)

    let depthFrac = 1.0 - dbToGain(rule.depthDb) # e.g., -11 dB -> carve ~72% of mid band
    for tb in rule.targetBuses:
      if spec.buses[spec.busIndex(tb)].role == brHero: continue
      let carvedBand = filterBandStereo(work[tb], rule.loHz, rule.hiHz)
      for i in 0 ..< n:
        let amt = depthFrac * ctrl[i]
        work[tb].left[i] -= carvedBand.left[i] * amt
        work[tb].right[i] -= carvedBand.right[i] * amt

  # 6. Non-hero-to-non-hero broadband ducking
  for rule in spec.duckRules:
    if rule.kind != drBroadband: continue
    if spec.buses[spec.busIndex(rule.sourceBus)].role == brHero: continue
    let sEnv = rmsEnvelopeStereo(work[rule.sourceBus], windowMs = 45.0)
    let shaped = attackReleaseEnvelope(sEnv, srF, rule.attackMs, rule.holdMs, rule.releaseMs)
    let minG = dbToGain(rule.depthDb)
    for tb in rule.targetBuses:
      if spec.buses[spec.busIndex(tb)].role == brHero: continue
      for i in 0 ..< n:
        let c = clamp(shaped[i] / 0.08, 0.0, 1.0)
        let g = 1.0 - (1.0 - minG) * c
        work[tb].left[i] *= g
        work[tb].right[i] *= g

  # 7. Sum non-hero buses -> dry bed + stereo canyon/room space -> bed LUFS master
  var dryBed = newMixStereoSamples(sr, n)
  var wetSend = newMixStereoSamples(sr, n)
  for b in spec.buses:
    if b.role == brHero: continue
    let buf = work[b.name]
    let sendG = b.reverbSend
    for i in 0 ..< n:
      dryBed.left[i] += buf.left[i]
      dryBed.right[i] += buf.right[i]
      if sendG > 0.001:
        wetSend.left[i] += buf.left[i] * sendG * wetScaleCurve[i]
        wetSend.right[i] += buf.right[i] * sendG * wetScaleCurve[i]

  let wetReturn = renderStereoSpace(wetSend, spec.space.preset, spec.space.wet,
                                    spec.space.decay, spec.space.loHz, spec.space.hiHz, seed)
  var bed = newMixStereoSamples(sr, n)
  for i in 0 ..< n:
    bed.left[i] = dryBed.left[i] + wetReturn.left[i]
    bed.right[i] = dryBed.right[i] + wetReturn.right[i]
  filterBandInPlace(bed, 30.0, 16200.0)

  if spec.master.decayExpansion:
    applyDecayExpansion(bed)
  applyEdgeFades(bed, spec.master.fadeInMs, spec.master.fadeOutMs)

  # Master bed to bedLufs + bedHeadroomDb (leaving clean room underneath hero payoffs!)
  let bedCurLufs = integratedLufs(bed)
  if bedCurLufs > -95.0:
    let bedScale = dbToGain(spec.master.bedLufs - bedCurLufs)
    for i in 0 ..< n:
      bed.left[i] *= bedScale
      bed.right[i] *= bedScale
    applySoftClip(bed, 0.88)
    let headroom = dbToGain(spec.master.bedHeadroomDb)
    for i in 0 ..< n:
      bed.left[i] *= headroom
      bed.right[i] *= headroom

  # 8. Hero-to-bed priority ducking + hero spatial returns + hero overlay!
  for rule in spec.duckRules:
    if rule.kind != drBroadband: continue
    if not heroActivity.hasKey(rule.sourceBus): continue
    let act = attackReleaseEnvelope(heroActivity[rule.sourceBus], srF,
                                    rule.attackMs, rule.holdMs, rule.releaseMs)
    let minG = dbToGain(rule.depthDb)
    # Apply proportional ducking onto the mastered bed
    var targetsNonHero = false
    for tb in rule.targetBuses:
      if spec.buses[spec.busIndex(tb)].role != brHero:
        targetsNonHero = true
        break
    if targetsNonHero:
      for i in 0 ..< n:
        let c = clamp(act[i], 0.0, 1.0)
        let g = 1.0 - (1.0 - minG) * c
        bed.left[i] *= g
        bed.right[i] *= g

  result = bed
  for b in spec.buses:
    if b.role != brHero: continue
    let hLead = heroMastered[b.name]
    let hWet = renderStereoSpace(heroEchoSend[b.name], spec.space.preset, spec.space.wet,
                                 spec.space.decay, spec.space.loHz, spec.space.hiHz, seed xor 997'u64)
    for i in 0 ..< n:
      result.left[i] += hLead.left[i] + hWet.left[i]
      result.right[i] += hLead.right[i] + hWet.right[i]

  # 9. Peak-only lookahead limiter (catches peaks ONLY, never raises quiet beds!)
  applyPeakOnlyLimiter(result, spec.master.ceilingDb, spec.master.lookaheadMs)

# =============================================================================
# 6. Clarity & Mix Quality Telemetry (Pure Nim!)
# =============================================================================

type
  MixAudit* = object
    sampleRate*: int
    durationSec*: float64
    peakDbfs*: float64
    rmsDbfs*: float64
    integratedLufs*: float64
    dynamicSpanDb*: float64     ## Median per-second P95-P20 (< 6 dB = wall of noise)
    busyRatio*: float64         ## Fraction of time within 9 dB of P95 (> 0.80 = fatiguing)
    clearHitsPerSec*: float64   ## Transients rising > 8 dB in 40 ms
    bareClicksPerSec*: float64  ## Isolated > 4 kHz clicks with no body (< 4 dB body rise)
    dcOffset*: float64
    edgeJump*: float64
    warnings*: seq[string]
    passed*: bool

  BeatAudit* = object
    name*: string
    startSec*, stopSec*: float64
    activeLufs*: float64
    peakDbfs*: float64
    dynamicSpanDb*: float64
    busyRatio*: float64

func percentileSorted(sortedVals: openArray[float64], p: float64): float64 =
  if sortedVals.len == 0: return 0.0
  let pos = clamp(p / 100.0, 0.0, 1.0) * float64(sortedVals.len - 1)
  let i0 = int(floor(pos))
  let i1 = min(sortedVals.high, i0 + 1)
  let frac = pos - float64(i0)
  sortedVals[i0] + frac * (sortedVals[i1] - sortedVals[i0])

func bandLevelDb10ms(pcm: MixStereo, loHz, hiHz: float64): seq[float64] =
  let filt = filterBandStereo(pcm, loHz, hiHz)
  let hop = max(1, pcm.sampleRate div 100)
  let nFrames = filt.left.len div hop
  result = newSeq[float64](nFrames)
  for f in 0 ..< nFrames:
    var sumSq = 0.0
    let base = f * hop
    for k in 0 ..< hop:
      let l = filt.left[base + k]
      let r = filt.right[base + k]
      sumSq += 0.5 * (l * l + r * r)
    result[f] = 10.0 * log10(sumSq / float64(hop) + 1e-10)

func detectOnsets(lvl: openArray[float64], riseDb, floorDb: float64): seq[int] =
  for i in 4 ..< lvl.len:
    var prevMin = lvl[i - 4]
    for k in (i - 3) ..< i:
      if lvl[k] < prevMin: prevMin = lvl[k]
    if (lvl[i] - prevMin) > riseDb and lvl[i] > floorDb and (result.len == 0 or i - result[^1] > 8):
      result.add i

func auditMix*(pcm: MixStereo): MixAudit =
  ## Full mix quality & clarity audit (peak, LUFS, dynamic span, busy %, clear hits, bare clicks).
  let n = min(pcm.left.len, pcm.right.len)
  result.sampleRate = pcm.sampleRate
  result.durationSec = pcm.durationSec
  if n == 0:
    result.warnings.add "empty buffer"
    result.passed = false
    return

  var peak = 0.0
  var sumSq = 0.0
  var sumL = 0.0
  var sumR = 0.0
  for i in 0 ..< n:
    let l = pcm.left[i]
    let r = pcm.right[i]
    peak = max(peak, max(abs(l), abs(r)))
    sumSq += 0.5 * (l * l + r * r)
    sumL += l
    sumR += r
  result.peakDbfs = gainToDb(peak)
  result.rmsDbfs = gainToDb(sqrt(sumSq / float64(n)))
  result.integratedLufs = integratedLufs(pcm)
  result.dcOffset = max(abs(sumL / float64(n)), abs(sumR / float64(n)))
  result.edgeJump = max(max(abs(pcm.left[0]), abs(pcm.right[0])),
                        max(abs(pcm.left[n - 1]), abs(pcm.right[n - 1])))

  # Clarity metrics (matching departments/sound-design/clarity.py)
  let whole = bandLevelDb10ms(pcm, 120.0, 9000.0)
  if whole.len >= 10:
    var wholeSorted = whole
    wholeSorted.sort()
    let top95 = percentileSorted(wholeSorted, 95.0)
    let win = min(100, whole.len)
    var spans: seq[float64] = @[]
    var k = 0
    while k + win <= whole.len:
      var sl = whole[k ..< (k + win)]
      sl.sort()
      spans.add(percentileSorted(sl, 95.0) - percentileSorted(sl, 20.0))
      k += 50
    if spans.len > 0:
      spans.sort()
      result.dynamicSpanDb = percentileSorted(spans, 50.0)
    var busyCnt = 0
    for v in whole:
      if v > top95 - 9.0: inc busyCnt
    result.busyRatio = float64(busyCnt) / float64(whole.len)
    let secs = max(0.01, float64(whole.len) / 100.0)
    result.clearHitsPerSec = float64(detectOnsets(whole, 8.0, top95 - 16.0).len) / secs

    let body = bandLevelDb10ms(pcm, 150.0, 1200.0)
    let edge = bandLevelDb10ms(pcm, 4000.0, 14000.0)
    var edgeSorted = edge
    edgeSorted.sort()
    let edgeTop = percentileSorted(edgeSorted, 95.0)
    var bareCnt = 0
    for idx in detectOnsets(edge, 10.0, edgeTop - 14.0):
      var bodyMax = -120.0
      for j in idx ..< min(body.len, idx + 4):
        if body[j] > bodyMax: bodyMax = body[j]
      var bodyMin = 120.0
      for j in max(0, idx - 6) ..< idx:
        if body[j] < bodyMin: bodyMin = body[j]
      if (bodyMax - bodyMin) < 4.0: inc bareCnt
    result.bareClicksPerSec = float64(bareCnt) / secs

  if pcm.sampleRate != 48000:
    result.warnings.add "sample_rate=" & $pcm.sampleRate & " (expected 48000)"
  if result.peakDbfs > -0.5:
    result.warnings.add "peak=" & formatFloat(result.peakDbfs, ffDecimal, 2) & " dBFS (clipping risk)"
  if result.peakDbfs < -36.0:
    result.warnings.add "peak=" & formatFloat(result.peakDbfs, ffDecimal, 2) & " dBFS (near-silent)"
  if result.dcOffset > 0.005:
    result.warnings.add "dc_offset=" & formatFloat(result.dcOffset, ffDecimal, 4)
  if result.edgeJump > 0.04:
    result.warnings.add "edge_click=" & formatFloat(result.edgeJump, ffDecimal, 4)
  result.passed = result.warnings.len == 0

func auditBeats*(pcm: MixStereo, story: SoundStorySpec): seq[BeatAudit] =
  ## Measures per-beat active LUFS, peak dBFS, dynamic span, and busy ratio so you can
  ## verify that quiet/aftermath beats truly contrast with climax/payoff beats.
  let srF = float64(pcm.sampleRate)
  let n = min(pcm.left.len, pcm.right.len)
  for b in story.beats:
    let i0 = clamp(int(round(b.startSec * srF)), 0, n)
    let i1 = clamp(int(round(b.stopSec * srF)), i0, n)
    if i1 <= i0 + 32:
      result.add BeatAudit(name: b.name, startSec: b.startSec, stopSec: b.stopSec,
                           activeLufs: -120.0, peakDbfs: -120.0)
      continue
    let slice = MixStereo(sampleRate: pcm.sampleRate, left: pcm.left[i0 ..< i1], right: pcm.right[i0 ..< i1])
    let a = auditMix(slice)
    result.add BeatAudit(
      name: b.name, startSec: b.startSec, stopSec: b.stopSec,
      activeLufs: activeLufs(slice), peakDbfs: a.peakDbfs,
      dynamicSpanDb: a.dynamicSpanDb, busyRatio: a.busyRatio
    )

# =============================================================================
# 7. Compile-Time Metaprogramming Macros (`soundMix`, `soundRecipe`, `soundStory`)
# =============================================================================

proc parseBandRange(n: NimNode): tuple[lo, hi: NimNode] =
  if n.kind == nnkInfix and n[0].strVal == "..":
    return (n[1], n[2])
  error("Expected frequency range `lo..hi` (e.g. 120..5600)", n)

proc parseFloatSeqNode(n: NimNode): NimNode =
  ## Accepts either a single scalar expression (`0.8`) or a bracket list (`[0.8, 0.5]`).
  let arr = newNimNode(nnkBracket)
  arr.copyLineInfo(n)
  if n.kind == nnkBracket:
    for el in n:
      arr.add quote do: float64(`el`)
  elif n.kind == nnkPrefix and n[0].strVal == "@" and n[1].kind == nnkBracket:
    for el in n[1]:
      arr.add quote do: float64(`el`)
  else:
    arr.add quote do: float64(`n`)
  result = prefix(arr, "@")

proc parseStringSeqNode(n: NimNode): NimNode =
  let arr = newNimNode(nnkBracket)
  arr.copyLineInfo(n)
  if n.kind == nnkBracket:
    for el in n: arr.add el
  elif n.kind == nnkPrefix and n[0].strVal == "@" and n[1].kind == nnkBracket:
    for el in n[1]: arr.add el
  else:
    arr.add n
  result = prefix(arr, "@")

proc resolveBusRef(consoleType, busNode: NimNode): NimNode =
  ## Resolves a bare bus identifier (`hits`) against `<Console>Bus.hits` for compile-time checking!
  if consoleType.kind == nnkEmpty:
    if busNode.kind in {nnkIdent, nnkStrLit}:
      return newLit(busNode.strVal)
    error("Expected bus identifier or string", busNode)
  let busEnumTy = ident(consoleType.strVal & "Bus")
  if busNode.kind == nnkIdent:
    let dot = newDotExpr(busEnumTy, busNode)
    dot.copyLineInfo(busNode)
    return quote do: $`dot`
  elif busNode.kind == nnkDotExpr:
    return quote do: $`busNode`
  else:
    error("Expected typed bus identifier from " & consoleType.strVal, busNode)

proc parseBusListRef(consoleType, listNode: NimNode): NimNode =
  let arr = newNimNode(nnkBracket)
  arr.copyLineInfo(listNode)
  if listNode.kind == nnkBracket:
    for el in listNode: arr.add resolveBusRef(consoleType, el)
  elif listNode.kind == nnkPrefix and listNode[0].strVal == "@" and listNode[1].kind == nnkBracket:
    for el in listNode[1]: arr.add resolveBusRef(consoleType, el)
  else:
    arr.add resolveBusRef(consoleType, listNode)
  result = prefix(arr, "@")

proc parseRoleIdent(n: NimNode): NimNode =
  if n.kind != nnkIdent: error("Expected bus role (bed, action, impact, detail, hero)", n)
  let s = n.strVal.toLowerAscii
  case s
  of "bed", "brbed": bindSym"brBed"
  of "action", "braction": bindSym"brAction"
  of "impact", "brimpact": bindSym"brImpact"
  of "detail", "brdetail": bindSym"brDetail"
  of "hero", "brhero": bindSym"brHero"
  else: error("Unknown bus role '" & n.strVal & "' (expected bed, action, impact, detail, hero)", n)

proc parseSpacePresetIdent(n: NimNode): NimNode =
  if n.kind != nnkIdent: error("Expected space preset (dry, room, concreteBay, streetCanyon)", n)
  let s = n.strVal.toLowerAscii
  case s
  of "dry", "spdry": bindSym"spDry"
  of "room", "sproom": bindSym"spRoom"
  of "concretebay", "bay", "spconcretebay": bindSym"spConcreteBay"
  of "streetcanyon", "canyon", "spstreetcanyon": bindSym"spStreetCanyon"
  else: error("Unknown space preset '" & n.strVal & "'", n)

proc parsePostureIdent(n: NimNode): NimNode =
  if n.kind != nnkIdent: error("Expected posture (hush, intimate, quiet, building, driving, impact, climax, payoff, aftermath)", n)
  let s = n.strVal.toLowerAscii
  case s
  of "hush", "sphush": bindSym"spHush"
  of "intimate", "spintimate": bindSym"spIntimate"
  of "quiet", "spquiet": bindSym"spQuiet"
  of "building", "spbuilding": bindSym"spBuilding"
  of "driving", "spdriving": bindSym"spDriving"
  of "impact", "spimpact": bindSym"spImpact"
  of "climax", "spclimax": bindSym"spClimax"
  of "payoff", "sppayoff": bindSym"spPayoff"
  of "aftermath", "spaftermath": bindSym"spAftermath"
  else: error("Unknown sound posture '" & n.strVal & "'", n)

proc parsePerspectiveIdent(n: NimNode): NimNode =
  if n.kind != nnkIdent: error("Expected perspective (close, medium, wide, distant, subjective)", n)
  let s = n.strVal.toLowerAscii
  case s
  of "close", "persclose": bindSym"persClose"
  of "medium", "persmedium": bindSym"persMedium"
  of "wide", "perswide": bindSym"persWide"
  of "distant", "persdistant": bindSym"persDistant"
  of "subjective", "perssubjective": bindSym"persSubjective"
  else: error("Unknown acoustic perspective '" & n.strVal & "'", n)

proc unpackColonOrAssign(stmt: NimNode): tuple[key: string, val: NimNode] =
  ## Accepts `key: value`, `key = value`, or `key value` inside DSL blocks.
  if stmt.kind == nnkCall and stmt.len == 2 and stmt[0].kind == nnkIdent and stmt[1].kind == nnkStmtList and stmt[1].len == 1:
    return (stmt[0].strVal, stmt[1][0])
  if stmt.kind in {nnkAsgn, nnkExprEqExpr} and stmt[0].kind == nnkIdent:
    return (stmt[0].strVal, stmt[1])
  if stmt.kind in {nnkCommand, nnkCall} and stmt.len == 2 and stmt[0].kind == nnkIdent:
    return (stmt[0].strVal, stmt[1])
  error("Expected `key: value` directive", stmt)

macro soundMix*(mixIdent: untyped, body: untyped): untyped =
  ## Compile-time checked mixing console & volume hierarchy DSL.
  ## Generates:
  ##   - `type <Mix>Bus* {.pure.} = enum ...` (compile-time checked bus identifiers)
  ##   - `const <Mix>BusNames* = @[...]`
  ##   - `const <Mix>* = validateMixSpec(...)` (runs DAG cycle & invariant checks at `nim c`!)
  body.expectKind nnkStmtList
  let mixNameStr = mixIdent.strVal
  let busEnumIdent = ident(mixNameStr & "Bus")
  let busNamesIdent = ident(mixNameStr & "BusNames")
  let sSym = genSym(nskVar, "mixSpec")

  var busEnumTy = newNimNode(nnkEnumTy).add(newEmptyNode())
  var busNameBracket = newNimNode(nnkBracket)
  var declaredBuses: seq[string] = @[]
  var stmts = newStmtList()

  for top in body:
    if top.kind notin {nnkCall, nnkCommand}:
      error("soundMix expects `bus`, `ducking`, `space`, or `master` blocks", top)
    let kw = top[0].strVal
    case kw
    of "bus":
      if top.len < 2 or top[1].kind != nnkIdent:
        error("Expected `bus <name>:`", top)
      let bIdent = top[1]
      let bName = bIdent.strVal
      if bName in declaredBuses:
        error("Duplicate bus '" & bName & "' in soundMix " & mixNameStr, bIdent)
      declaredBuses.add bName
      busEnumTy.add newNimNode(nnkEnumFieldDef).add(ident(bName), newLit(bName))
      busNameBracket.add newLit(bName)

      let bSym = genSym(nskVar, "busSpec")
      let bLit = newLit(bName)
      var bStmts = newStmtList()
      if top.len >= 3 and top[^1].kind == nnkStmtList:
        for line in top[^1]:
          if line.kind in {nnkCall, nnkCommand} and line[0].kind == nnkIdent and line[0].strVal == "presence":
            # presence: 750..5200, +3.5  OR  presence 750..5200, 3.5
            var args: seq[NimNode] = @[]
            if line.len == 2 and line[1].kind == nnkStmtList and line[1].len == 1 and line[1][0].kind == nnkTupleConstr:
              for el in line[1][0]: args.add el
            elif line.len == 3:
              args.add line[1]; args.add line[2]
            else:
              error("presence expects: presence lo..hi, boostDb", line)
            let (loN, hiN) = parseBandRange(args[0])
            let boostN = args[1]
            bStmts.add quote do:
              `bSym`.presenceLoHz = float64(`loN`)
              `bSym`.presenceHiHz = float64(`hiN`)
              `bSym`.presenceBoostDb = float64(`boostN`)
          elif line.kind in {nnkCall, nnkCommand} and line[0].kind == nnkIdent and line[0].strVal == "lift":
            bStmts.add quote do:
              `bSym`.liftEnabled = true
            for k in 1 ..< line.len:
              if line[k].kind == nnkExprEqExpr:
                let opt = line[k][0].strVal
                let val = line[k][1]
                case opt
                of "refRms":
                  bStmts.add quote do:
                    `bSym`.liftRefRms = float64(`val`)
                of "maxDb":
                  bStmts.add quote do:
                    `bSym`.liftMaxDb = float64(`val`)
                of "power":
                  bStmts.add quote do:
                    `bSym`.liftPower = float64(`val`)
                else: error("Unknown lift option: " & opt, line[k])
              elif line[k].kind == nnkStmtList:
                for sub in line[k]:
                  let (opt, val) = unpackColonOrAssign(sub)
                  case opt
                  of "refRms":
                    bStmts.add quote do:
                      `bSym`.liftRefRms = float64(`val`)
                  of "maxDb":
                    bStmts.add quote do:
                      `bSym`.liftMaxDb = float64(`val`)
                  of "power":
                    bStmts.add quote do:
                      `bSym`.liftPower = float64(`val`)
                  else: error("Unknown lift option: " & opt, sub)
          else:
            let (k, v) = unpackColonOrAssign(line)
            case k
            of "role":
              let rSym = parseRoleIdent(v)
              bStmts.add quote do:
                `bSym`.role = `rSym`
            of "trimDb":
              bStmts.add quote do:
                `bSym`.trimDb = float64(`v`)
            of "band":
              let (loN, hiN) = parseBandRange(v)
              bStmts.add quote do:
                `bSym`.loHz = float64(`loN`)
                `bSym`.hiHz = float64(`hiN`)
            of "reverbSend":
              bStmts.add quote do:
                `bSym`.reverbSend = float64(`v`)
            of "targetLufs":
              bStmts.add quote do:
                `bSym`.targetLufs = float64(`v`)
            of "softClipCeiling":
              bStmts.add quote do:
                `bSym`.softClipCeiling = float64(`v`)
            of "overlapLeveling":
              bStmts.add quote do:
                `bSym`.overlapLeveling = bool(`v`)
            else:
              error("Unknown bus directive '" & k & "'", line)

      stmts.add quote do:
        block:
          var `bSym` = defaultBusSpec(`bLit`)
          `bStmts`
          `sSym`.buses.add `bSym`

    of "ducking":
      let blk = top[^1]
      blk.expectKind nnkStmtList
      for group in blk:
        if group.kind notin {nnkCall, nnkCommand} or group.len < 3:
          error("ducking expects `whenActive <bus>:` or `preImpact <bus>:`", group)
        let gKind = group[0].strVal
        let srcBus = group[1]
        if srcBus.kind != nnkIdent:
          error("Expected source bus identifier", srcBus)
        let srcLit = newLit(srcBus.strVal)
        let gBody = group[^1]
        gBody.expectKind nnkStmtList
        case gKind
        of "whenActive":
          for ruleLine in gBody:
            if ruleLine.kind notin {nnkCall, nnkCommand} or ruleLine.len < 2:
              error("whenActive expects `duck`, `carve`, or `yieldBus`", ruleLine)
            let rCmd = ruleLine[0].strVal
            let rSym = genSym(nskVar, "rule")
            case rCmd
            of "duck":
              let targetsNode = parseBusListRef(newEmptyNode(), ruleLine[1])
              var depthE = newLit(-6.0); var atkE = newLit(40.0); var holdE = newLit(80.0); var relE = newLit(200.0)
              for k in 2 ..< ruleLine.len:
                if ruleLine[k].kind == nnkExprEqExpr:
                  case ruleLine[k][0].strVal
                  of "db", "depthDb", "by": depthE = ruleLine[k][1]
                  of "attackMs": atkE = ruleLine[k][1]
                  of "holdMs": holdE = ruleLine[k][1]
                  of "releaseMs": relE = ruleLine[k][1]
                  else: error("Unknown duck option: " & ruleLine[k][0].strVal, ruleLine[k])
                elif k == 2:
                  depthE = ruleLine[k]
              stmts.add quote do:
                block:
                  var `rSym` = DuckRuleSpec(
                    kind: drBroadband, sourceBus: `srcLit`, targetBuses: `targetsNode`,
                    depthDb: float64(`depthE`), attackMs: float64(`atkE`),
                    holdMs: float64(`holdE`), releaseMs: float64(`relE`)
                  )
                  `sSym`.duckRules.add `rSym`
            of "carve":
              let targetsNode = parseBusListRef(newEmptyNode(), ruleLine[1])
              var loE = newLit(320.0); var hiE = newLit(3400.0)
              var depthE = newLit(-9.0); var atkE = newLit(25.0); var holdE = newLit(40.0); var relE = newLit(140.0)
              for k in 2 ..< ruleLine.len:
                if ruleLine[k].kind == nnkExprEqExpr:
                  case ruleLine[k][0].strVal
                  of "band":
                    let (loN, hiN) = parseBandRange(ruleLine[k][1])
                    loE = loN; hiE = hiN
                  of "db", "depthDb", "by": depthE = ruleLine[k][1]
                  of "attackMs": atkE = ruleLine[k][1]
                  of "holdMs": holdE = ruleLine[k][1]
                  of "releaseMs": relE = ruleLine[k][1]
                  else: error("Unknown carve option: " & ruleLine[k][0].strVal, ruleLine[k])
              stmts.add quote do:
                block:
                  var `rSym` = DuckRuleSpec(
                    kind: drSpectralCarve, sourceBus: `srcLit`, targetBuses: `targetsNode`,
                    depthDb: float64(`depthE`), loHz: float64(`loE`), hiHz: float64(`hiE`),
                    attackMs: float64(`atkE`), holdMs: float64(`holdE`), releaseMs: float64(`relE`)
                  )
                  `sSym`.duckRules.add `rSym`
            of "yieldBus":
              let targetsNode = parseBusListRef(newEmptyNode(), ruleLine[1])
              var fadeE = newLit(250.0)
              for k in 2 ..< ruleLine.len:
                if ruleLine[k].kind == nnkExprEqExpr and ruleLine[k][0].strVal == "fadeMs":
                  fadeE = ruleLine[k][1]
                else:
                  error("yieldBus expects fadeMs = ...", ruleLine[k])
              stmts.add quote do:
                block:
                  var `rSym` = DuckRuleSpec(
                    kind: drYield, sourceBus: `srcLit`, targetBuses: `targetsNode`,
                    fadeMs: float64(`fadeE`)
                  )
                  `sSym`.duckRules.add `rSym`
            else:
              error("Unknown whenActive rule '" & rCmd & "'", ruleLine)
        of "preImpact":
          for ruleLine in gBody:
            if ruleLine.kind notin {nnkCall, nnkCommand} or ruleLine[0].strVal != "duck":
              error("preImpact expects `duck [buses], db = ..., preMs = ...`", ruleLine)
            let targetsNode = parseBusListRef(newEmptyNode(), ruleLine[1])
            var depthE = newLit(-6.0); var preE = newLit(65.0); var holdE = newLit(64.0); var relE = newLit(200.0)
            for k in 2 ..< ruleLine.len:
              if ruleLine[k].kind == nnkExprEqExpr:
                case ruleLine[k][0].strVal
                of "db", "depthDb", "by": depthE = ruleLine[k][1]
                of "preMs": preE = ruleLine[k][1]
                of "holdMs": holdE = ruleLine[k][1]
                of "releaseMs": relE = ruleLine[k][1]
                else: error("Unknown preImpact duck option: " & ruleLine[k][0].strVal, ruleLine[k])
            let rSym = genSym(nskVar, "preRule")
            stmts.add quote do:
              block:
                var `rSym` = DuckRuleSpec(
                  kind: drPreImpact, sourceBus: `srcLit`, targetBuses: `targetsNode`,
                  depthDb: float64(`depthE`), preMs: float64(`preE`),
                  holdMs: float64(`holdE`), releaseMs: float64(`relE`)
                )
                `sSym`.duckRules.add `rSym`
        else:
          error("Unknown ducking section '" & gKind & "'", group)

    of "space":
      let blk = top[^1]
      blk.expectKind nnkStmtList
      for line in blk:
        let (k, v) = unpackColonOrAssign(line)
        case k
        of "preset":
          let pSym = parseSpacePresetIdent(v)
          stmts.add quote do:
            `sSym`.space.preset = `pSym`
        of "wet":
          stmts.add quote do:
            `sSym`.space.wet = float64(`v`)
        of "decay":
          stmts.add quote do:
            `sSym`.space.decay = float64(`v`)
        of "band":
          let (loN, hiN) = parseBandRange(v)
          stmts.add quote do:
            `sSym`.space.loHz = float64(`loN`)
            `sSym`.space.hiHz = float64(`hiN`)
        else: error("Unknown space directive '" & k & "'", line)

    of "master":
      let blk = top[^1]
      blk.expectKind nnkStmtList
      for line in blk:
        let (k, v) = unpackColonOrAssign(line)
        case k
        of "bedLufs":
          stmts.add quote do:
            `sSym`.master.bedLufs = float64(`v`)
        of "bedHeadroomDb":
          stmts.add quote do:
            `sSym`.master.bedHeadroomDb = float64(`v`)
        of "decayExpansion":
          stmts.add quote do:
            `sSym`.master.decayExpansion = bool(`v`)
        of "ceilingDb":
          stmts.add quote do:
            `sSym`.master.ceilingDb = float64(`v`)
        of "lookaheadMs":
          stmts.add quote do:
            `sSym`.master.lookaheadMs = float64(`v`)
        of "fadeInMs":
          stmts.add quote do:
            `sSym`.master.fadeInMs = float64(`v`)
        of "fadeOutMs":
          stmts.add quote do:
            `sSym`.master.fadeOutMs = float64(`v`)
        else: error("Unknown master directive '" & k & "'", line)
    else:
      error("Unknown soundMix section '" & kw & "'", top)

  if declaredBuses.len == 0:
    error("soundMix '" & mixNameStr & "' requires at least one `bus` block", body)

  # Build `{.pure.}` enum type for compile-time typed bus checking
  var pragmaName = newNimNode(nnkPragmaExpr).add(
    newNimNode(nnkPostfix).add(ident("*"), busEnumIdent),
    newNimNode(nnkPragma).add(ident("pure"))
  )
  var typeSec = newNimNode(nnkTypeSection).add(
    newNimNode(nnkTypeDef).add(pragmaName, newEmptyNode(), busEnumTy)
  )
  let mixNameLit = newLit(mixNameStr)
  let valBlock = quote do:
    const `busNamesIdent`* = @`busNameBracket`
    const `mixIdent`* = block:
      var `sSym` = SoundMixSpec(
        name: `mixNameLit`,
        space: defaultSpaceSpec(),
        master: defaultMasterSpec()
      )
      `stmts`
      validateMixSpec(`sSym`)

  result = newStmtList(typeSec, valBlock)

proc buildSoundRecipeAst(recipeIdent, consoleType, body: NimNode): NimNode =
  ## Shared implementation for both `soundRecipe name(Console):` and `soundRecipe name, Console:`.
  body.expectKind nnkStmtList
  let rSym = genSym(nskVar, "recipe")
  let nameLit = newLit(recipeIdent.strVal)
  let busNamesSym = ident(consoleType.strVal & "BusNames")
  var stmts = newStmtList()

  for top in body:
    if top.kind notin {nnkCall, nnkCommand}:
      error("soundRecipe expects `layer`, `mirror`, `scatter`, or `subPunch`", top)
    let kw = top[0].strVal
    let lSym = genSym(nskVar, "lyr")
    var lStmts = newStmtList()
    let blk = top[^1]
    blk.expectKind nnkStmtList

    case kw
    of "layer":
      if top.len < 3: error("layer expects: layer \"atom\" (or [\"a\", \"b\"]):", top)
      let atomsNode = parseStringSeqNode(top[1])
      lStmts.add quote do:
        `lSym` = RecipeLayerSpec(
          kind: rlkAtom, atoms: `atomsNode`, spanSec: 0.35,
          attackSec: 0.002, tailSec: 0.08, rmsCalibrated: true
        )
    of "mirror":
      if top.len < 3: error("mirror expects: mirror [\"leftAtom\", \"rightAtom\"]:", top)
      let atomsNode = parseStringSeqNode(top[1])
      lStmts.add quote do:
        `lSym` = RecipeLayerSpec(
          kind: rlkMirror, atoms: `atomsNode`, spanSec: 0.55,
          staggerSec: 0.012, spreadEnd: 0.45,
          attackSec: 0.018, tailSec: 0.25, rmsCalibrated: true
        )
    of "scatter":
      if top.len < 3: error("scatter expects: scatter [\"atom1\", ...]:", top)
      let atomsNode = parseStringSeqNode(top[1])
      lStmts.add quote do:
        `lSym` = RecipeLayerSpec(
          kind: rlkScatter, atoms: `atomsNode`, count: 6,
          windowSec: 0.70, curveExp: 1.30, spanSec: 0.24,
          spreadStart: 0.14, spreadEnd: 0.45, fadeDb: -8.0,
          attackSec: 0.003, tailSec: 0.14, rmsCalibrated: true
        )
    of "subPunch":
      lStmts.add quote do:
        `lSym` = RecipeLayerSpec(
          kind: rlkSubPunch, startHz: 62.0, endHz: 34.0,
          decaySec: 0.072, spanSec: 0.24, rmsCalibrated: true
        )
    else:
      error("Unknown soundRecipe layer kind '" & kw & "'", top)

    for line in blk:
      let (k, v) = unpackColonOrAssign(line)
      case k
      of "bus":
        let busRef = resolveBusRef(consoleType, v)
        lStmts.add quote do:
          `lSym`.busName = `busRef`
      of "at":
        lStmts.add quote do:
          `lSym`.atSec = float64(`v`)
      of "stagger":
        lStmts.add quote do:
          `lSym`.staggerSec = float64(`v`)
      of "span":
        lStmts.add quote do:
          `lSym`.spanSec = float64(`v`)
      of "slice":
        lStmts.add quote do:
          `lSym`.sliceStartSec = float64(`v`)
      of "gainDb":
        lStmts.add quote do:
          `lSym`.gainDb = float64(`v`)
      of "fadeDb":
        lStmts.add quote do:
          `lSym`.fadeDb = float64(`v`)
      of "pitch":
        let pNode = parseFloatSeqNode(v)
        lStmts.add quote do:
          `lSym`.pitchCurve = `pNode`
      of "pan":
        let pNode = parseFloatSeqNode(v)
        lStmts.add quote do:
          `lSym`.panCurve = `pNode`
      of "spread":
        if v.kind == nnkInfix and v[0].strVal == "..":
          let s0 = v[1]; let s1 = v[2]
          lStmts.add quote do:
            `lSym`.spreadStart = float64(`s0`)
            `lSym`.spreadEnd = float64(`s1`)
        else:
          lStmts.add quote do:
            `lSym`.spreadEnd = float64(`v`)
      of "band":
        let (loN, hiN) = parseBandRange(v)
        lStmts.add quote do:
          `lSym`.loHz = float64(`loN`)
          `lSym`.hiHz = float64(`hiN`)
      of "attack":
        lStmts.add quote do:
          `lSym`.attackSec = float64(`v`)
      of "tail":
        lStmts.add quote do:
          `lSym`.tailSec = float64(`v`)
      of "count":
        lStmts.add quote do:
          `lSym`.count = int(`v`)
      of "window":
        lStmts.add quote do:
          `lSym`.windowSec = float64(`v`)
      of "curve":
        lStmts.add quote do:
          `lSym`.curveExp = float64(`v`)
      of "startHz":
        lStmts.add quote do:
          `lSym`.startHz = float64(`v`)
      of "endHz":
        lStmts.add quote do:
          `lSym`.endHz = float64(`v`)
      of "decay":
        lStmts.add quote do:
          `lSym`.decaySec = float64(`v`)
      of "texture":
        let tNode = parseStringSeqNode(v)
        lStmts.add quote do:
          `lSym`.atoms = `tNode`
      of "rmsCalibrated":
        lStmts.add quote do:
          `lSym`.rmsCalibrated = bool(`v`)
      else:
        error("Unknown recipe layer directive '" & k & "'", line)

    stmts.add quote do:
      block:
        var `lSym`: RecipeLayerSpec
        `lStmts`
        `rSym`.layers.add `lSym`

  result = quote do:
    const `recipeIdent`* = block:
      var `rSym` = SoundRecipeSpec(name: `nameLit`)
      `stmts`
      validateRecipe(`rSym`, `busNamesSym`)

macro soundRecipe*(recipeIdent: untyped, consoleType: untyped, body: untyped): untyped =
  ## Compile-time checked multi-layer compound sound recipe DSL (`soundRecipe name, Console:`).
  buildSoundRecipeAst(recipeIdent, consoleType, body)

macro soundRecipe*(head: untyped, body: untyped): untyped =
  ## Compile-time checked multi-layer compound sound recipe DSL (`soundRecipe name(Console):`).
  if head.kind != nnkCall or head.len != 2 or head[0].kind != nnkIdent or head[1].kind != nnkIdent:
    error("Expected `soundRecipe name(Console):` or `soundRecipe name, Console:`", head)
  buildSoundRecipeAst(head[0], head[1], body)

proc buildBeatStmts*(bSym, consoleType, blk: NimNode): NimNode =
  ## Shared AST builder for `beat` blocks (reused by `soundStory` and external story bridges).
  result = newStmtList()
  for line in blk:
    if line.kind in {nnkCall, nnkCommand} and line[0].kind == nnkIdent and line[0].strVal == "breath":
      # breath at = 0.0, dur = 0.068, db = -9.0  OR  breath 0.068, -9.0
      var atE = newLit(0.0); var durE = newLit(0.065); var dbE = newLit(-8.0)
      var posIdx = 0
      for k in 1 ..< line.len:
        if line[k].kind == nnkExprEqExpr:
          case line[k][0].strVal
          of "at", "offset": atE = line[k][1]
          of "dur", "duration": durE = line[k][1]
          of "db", "depthDb": dbE = line[k][1]
          else: error("Unknown breath option: " & line[k][0].strVal, line[k])
        else:
          if posIdx == 0: durE = line[k]
          elif posIdx == 1: dbE = line[k]
          elif posIdx == 2: atE = line[k]
          inc posIdx
      result.add quote do:
        `bSym`.breaths.add BreathCue(atOffsetSec: float64(`atE`), durationSec: float64(`durE`), depthDb: float64(`dbE`))
    elif line.kind in {nnkCall, nnkCommand} and line[0].kind == nnkIdent and line[0].strVal == "swell":
      # swell world, db = 11.0, over = 1.2, delay = 0.0
      if line.len < 3: error("swell expects: swell <bus>, db = ..., over = ...", line)
      let busRef = resolveBusRef(consoleType, line[1])
      var dbE = newLit(6.0); var overE = newLit(1.0); var delayE = newLit(0.0)
      for k in 2 ..< line.len:
        if line[k].kind == nnkExprEqExpr:
          case line[k][0].strVal
          of "db", "deltaDb": dbE = line[k][1]
          of "over", "overSec": overE = line[k][1]
          of "delay", "delaySec": delayE = line[k][1]
          else: error("Unknown swell option: " & line[k][0].strVal, line[k])
        elif k == 2:
          dbE = line[k]
      result.add quote do:
        `bSym`.swells.add SwellCue(busName: `busRef`, deltaDb: float64(`dbE`), overSec: float64(`overE`), delaySec: float64(`delayE`))
    elif line.kind in {nnkCall, nnkCommand} and line[0].kind == nnkIdent and line[0].strVal == "trim":
      # trim world, -3.5
      if line.len != 3: error("trim expects: trim <bus>, gainDb", line)
      let busRef = resolveBusRef(consoleType, line[1])
      let gE = line[2]
      result.add quote do:
        `bSym`.overrides.add BusOverride(busName: `busRef`, gainDb: float64(`gE`))
    else:
      let (k, v) = unpackColonOrAssign(line)
      case k
      of "posture":
        let pSym = parsePostureIdent(v)
        result.add quote do:
          `bSym`.posture = `pSym`
      of "perspective":
        let pSym = parsePerspectiveIdent(v)
        result.add quote do:
          `bSym`.perspective = `pSym`
      of "cut":
        result.add quote do:
          `bSym`.cut = bool(`v`)
      of "lead":
        let busRef = resolveBusRef(consoleType, v)
        result.add quote do:
          `bSym`.leadBus = `busRef`
      of "support":
        let listRef = parseBusListRef(consoleType, v)
        result.add quote do:
          `bSym`.supportBuses = `listRef`
      of "recede":
        let listRef = parseBusListRef(consoleType, v)
        result.add quote do:
          `bSym`.recedeBuses = `listRef`
      of "drop":
        let listRef = parseBusListRef(consoleType, v)
        result.add quote do:
          `bSym`.dropBuses = `listRef`
      of "prelap":
        result.add quote do:
          `bSym`.prelapSec = float64(`v`)
      of "carry":
        result.add quote do:
          `bSym`.carrySec = float64(`v`)
      of "plant":
        let mNode = parseStringSeqNode(v)
        result.add quote do:
          `bSym`.plants = `mNode`
      of "payoff":
        let mNode = parseStringSeqNode(v)
        result.add quote do:
          `bSym`.pays = `mNode`
      of "allow":
        let aNode = parseStringSeqNode(v)
        result.add quote do:
          `bSym`.allows = `aNode`
      of "note":
        result.add quote do:
          `bSym`.note = `v`
      else:
        error("Unknown soundStory beat directive '" & k & "'", line)

macro soundStory*(consoleType: untyped, title: string, body: untyped): untyped =
  ## Compile-time checked narrative sound direction DSL.
  ## Validates every bus reference against `<ConsoleType>Bus` and checks beat structure,
  ## focus hierarchy, motif continuity, and dynamic contrast via `approved`!
  body.expectKind nnkStmtList
  let stSym = genSym(nskVar, "soundSt")
  let busNamesSym = ident(consoleType.strVal & "BusNames")
  var stmts = newStmtList()

  for top in body:
    if top.kind notin {nnkCall, nnkCommand} or top[0].strVal != "beat" or top.len < 4:
      error("soundStory expects `beat \"name\", start..stop:`", top)
    let nameNode = top[1]
    let spanNode = top[2]
    let blk = top[^1]
    blk.expectKind nnkStmtList
    if spanNode.kind != nnkInfix or spanNode[0].strVal != "..":
      error("Expected beat time range `startSec..stopSec`", spanNode)
    let t0 = spanNode[1]
    let t1 = spanNode[2]
    let bSym = genSym(nskVar, "beatSpec")
    let bStmts = buildBeatStmts(bSym, consoleType, blk)
    stmts.add quote do:
      block:
        var `bSym` = SoundBeatSpec(
          name: `nameNode`,
          startSec: float64(`t0`),
          stopSec: float64(`t1`),
          cut: true,
          posture: spDriving,
          perspective: persMedium
        )
        `bStmts`
        `stSym`.beats.add `bSym`

  result = quote do:
    block:
      var `stSym` = SoundStorySpec(title: `title`)
      `stmts`
      approved(`stSym`, `busNamesSym`)
