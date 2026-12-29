import std/[math, unittest]
import ../src/engine_acoustics_lib

defineEngine TestTenCyl:
  cylinders = 10
  banks = 2
  vAngleDeg = 72.0
  firingOrder = @[1, 6, 5, 10, 2, 7, 3, 8, 4, 9]
  primaryLengthsM = @[0.44, 0.46, 0.48, 0.45, 0.49, 0.45, 0.47, 0.49, 0.46, 0.50]
  collectorLengthM = 0.58
  idleRpm = 4000.0
  redlineRpm = 19000.0
  gearRatios = @[2.90, 2.24, 1.78, 1.46, 1.24, 1.07, 0.94]
  formant(680.0, 1.8, 5.5)
  formant(1350.0, 2.2, 6.0)
  formant(1950.0, 2.5, 4.5)

defineEngine TestDieselV8DefaultHp:
  cylinders = 8
  banks = 2
  vAngleDeg = 90.0
  firingOrder = @[1, 8, 4, 3, 6, 5, 7, 2]
  primaryLengthsM = @[0.62, 0.78, 0.68, 0.74, 0.86, 0.80, 0.90, 0.83]
  collectorLengthM = 1.65
  exhaustSoundSpeedMs = 520.0
  collectorReflection = 0.54
  collectorDampHz = 1850.0
  blowdownWidthDeg = 58.0
  idleRpm = 680.0
  redlineRpm = 2850.0
  gearRatios = @[3.8, 2.1]
  formant(92.0, 1.05, 5.5)

defineEngine TestDieselV8LowHp:
  cylinders = 8
  banks = 2
  vAngleDeg = 90.0
  firingOrder = @[1, 8, 4, 3, 6, 5, 7, 2]
  primaryLengthsM = @[0.62, 0.78, 0.68, 0.74, 0.86, 0.80, 0.90, 0.83]
  collectorLengthM = 1.65
  exhaustSoundSpeedMs = 520.0
  collectorReflection = 0.54
  collectorDampHz = 1850.0
  blowdownWidthDeg = 58.0
  exhaustHighpassHz = 32.0
  idleRpm = 680.0
  redlineRpm = 2850.0
  gearRatios = @[3.8, 2.1]
  formant(92.0, 1.05, 5.5)

func bandPowerSub80Hz(samples: openArray[float64], sr: float64): float64 =
  ## Measures RMS power in the 25..80 Hz sub-rumble band via exact DFT bins.
  let n = samples.len
  if n == 0: return 0.0
  var total = 0.0
  var f = 25.0
  while f <= 80.0:
    var re = 0.0
    var im = 0.0
    let w = 2.0 * PI * f / sr
    for i in 0 ..< n:
      let ang = w * float64(i)
      re += samples[i] * cos(ang)
      im -= samples[i] * sin(ang)
    total += (re * re + im * im) / (float64(n) * float64(n))
    f += 2.5
  total

func estimateZeroCrossFreqHz(samples: openArray[float64], iStart, iEnd: int, sr: float64): float64 =
  var crossings = 0
  for i in max(1, iStart) ..< min(samples.len, iEnd):
    if samples[i - 1] <= 0.0 and samples[i] > 0.0:
      inc crossings
  let durSec = float64(max(1, min(samples.len, iEnd) - max(1, iStart))) / sr
  float64(crossings) / durSec

suite "engine_acoustics_lib":
  test "compile-time defineEngine validates geometry and firing orders":
    check validateEngineSpec(TestTenCyl)
    check abs(firingFrequencyHz(TestTenCyl, 19000.0) - 1583.3333) < 0.1
    check abs(bankFrequencyHz(TestTenCyl, 19000.0) - 791.6667) < 0.1
    let angles = computeFiringAnglesDeg(TestTenCyl)
    check angles.len == 10
    check abs(angles[0] - 0.0) < 1e-6
    check abs(angles[5] - 72.0) < 1e-6

  test "synthesizeEngine produces finite non-silent 48kHz stereo PCM with shifts":
    var perf = DrivePerformance(name: "unit_run")
    perf.addThrottleBlip(0.0, 4200.0, 10500.0, 0.12, 0.28)
    perf.addUpshiftRun(TestTenCyl, 0.45, 9500.0, 18500.0, 1, 3, @[0.25, 0.25, 0.25])
    perf.addDownshiftBrake(TestTenCyl, perf.durationSec + 0.02, 18500.0, 3, 2, 0.16, 0.05)
    var pcm = synthesizeEngine(TestTenCyl, perf, sampleRate = 48000, seed = 42'u64)
    check pcm.left.len == pcm.right.len
    check pcm.left.len > 48000
    normalizePeak(pcm, 0.84)
    var peak = 0.0
    for i in 0 ..< pcm.left.len:
      check classify(pcm.left[i]) notin {fcNan, fcInf, fcNegInf}
      peak = max(peak, abs(pcm.left[i]))
    check abs(peak - 0.84) < 0.05

  test "driveSequence macro builds validated telemetry with shifts and blips":
    driveSequence SampleLap, TestTenCyl:
      idle 0.15, 4200.0
      blip 11000.0, 95.0, 220.0
      pull 9800.0, 18800.0, 1, 3, @[0.22, 0.24, 0.26]
      brake 3, 2, 210.0, 40.0
      coast 0.20, 12000.0
    check SampleLap.frames.len > 20
    check SampleLap.durationSec > 1.2
    var pcm = synthesizeEngine(TestTenCyl, SampleLap, sampleRate = 48000, seed = 99'u64)
    applyEdgeFades(pcm, 20.0, 60.0)
    normalizePeak(pcm, 0.84)
    check pcm.left.len > 48000

  test "renderTracksidePass applies physical Doppler attenuation and stereo pan":
    var perf = DrivePerformance(name: "pass_run")
    perf.appendSegment(0.0, 16500.0, 1.0, 5, false)
    perf.appendSegment(1.2, 17500.0, 1.0, 5, false)
    let raw = synthesizeEngine(TestTenCyl, perf, sampleRate = 48000, seed = 7'u64)
    var fly = renderTracksidePass(raw, passTimeSec = 0.6, speedMs = 75.0, lateralDistM = 12.0)
    normalizePeak(fly, 0.84)
    # Approaching audio should be louder on left channel; receding louder on right channel
    var lEarly, rEarly, lLate, rLate = 0.0
    for i in 6000 ..< 14000:
      lEarly += fly.left[i] * fly.left[i]
      rEarly += fly.right[i] * fly.right[i]
    for i in 42000 ..< 50000:
      lLate += fly.left[i] * fly.left[i]
      rLate += fly.right[i] * fly.right[i]
    check lEarly > rEarly
    check rLate > lLate

  test "exhaustHighpassHz = 32.0 preserves >= 6 dB more sub-80 Hz energy on 800 RPM V8 than 95.0":
    check TestDieselV8DefaultHp.exhaustHighpassHz == 0.0
    check abs(TestDieselV8LowHp.exhaustHighpassHz - 32.0) < 1e-6

    var perf = DrivePerformance(name: "diesel_idle")
    perf.appendSegment(0.0, 800.0, 0.25, 1, false)
    perf.appendSegment(0.6, 800.0, 0.25, 1, false)

    let pcm95 = synthesizeEngine(TestDieselV8DefaultHp, perf, sampleRate = 48000, seed = 321'u64)
    let pcm32 = synthesizeEngine(TestDieselV8LowHp, perf, sampleRate = 48000, seed = 321'u64)

    # Confirm explicit 95.0 Hz matches default 0.0 Hz bit-for-bit
    var explicitSpec = TestDieselV8DefaultHp
    explicitSpec.exhaustHighpassHz = 95.0
    let pcmExplicit95 = synthesizeEngine(explicitSpec, perf, sampleRate = 48000, seed = 321'u64)
    check pcm95.left[10000] == pcmExplicit95.left[10000]

    # Measure steady-state sub-80 Hz power after startup transient (0.15s..0.55s)
    let p95 = bandPowerSub80Hz(pcm95.left[7200 ..< 26400], 48000.0)
    let p32 = bandPowerSub80Hz(pcm32.left[7200 ..< 26400], 48000.0)
    check p95 > 0.0
    let gainDb = 10.0 * log10(p32 / max(1e-18, p95))
    check gainDb >= 6.0

  test "renderRetardedPass applies approaching/receding Doppler shift and click-free camera cuts":
    const sr = 48000
    const n = sr # 1.0 s steady 500 Hz tone
    var tone = StereoBuffer(sampleRate: sr, left: newSeq[float64](n), right: newSeq[float64](n))
    for i in 0 ..< n:
      let s = 0.6 * sin(2.0 * PI * 500.0 * float64(i) / float64(sr))
      tone.left[i] = s
      tone.right[i] = s

    # 1) Continuous approaching -> apex -> receding pass-by at 60 m/s
    let passTrack: seq[RetardedPassSample] = @[
      (timeSec: 0.0, distanceM: 35.0, pan: -0.75),
      (timeSec: 0.5, distanceM: 5.0,  pan:  0.00),
      (timeSec: 1.0, distanceM: 35.0, pan:  0.75)
    ]
    let doppler = renderRetardedPass(tone, sr, passTrack, groundReflection = 0.25)
    check doppler.left.len == n
    let fApproach = estimateZeroCrossFreqHz(doppler.left, int(0.10 * float64(sr)), int(0.40 * float64(sr)), float64(sr))
    let fRecede = estimateZeroCrossFreqHz(doppler.right, int(0.60 * float64(sr)), int(0.90 * float64(sr)), float64(sr))
    check fApproach > 545.0
    check fRecede < 455.0

    # Verify stereo pan tracks approach (left) -> recede (right)
    var lApp, rApp, lRec, rRec = 0.0
    for i in 6000 ..< 16000:
      lApp += doppler.left[i] * doppler.left[i]
      rApp += doppler.right[i] * doppler.right[i]
    for i in 32000 ..< 42000:
      lRec += doppler.left[i] * doppler.left[i]
      rRec += doppler.right[i] * doppler.right[i]
    check lApp > rApp
    check rRec > lRec

    # 2) Abrupt camera-cut jump (|delta d| = 18 m in 4 ms) must crossfade click-free
    let cutTrack: seq[RetardedPassSample] = @[
      (timeSec: 0.000, distanceM: 4.0,  pan: -0.60),
      (timeSec: 0.400, distanceM: 4.0,  pan: -0.60),
      (timeSec: 0.404, distanceM: 22.0, pan:  0.60),
      (timeSec: 1.000, distanceM: 22.0, pan:  0.60)
    ]
    let cutOut = renderRetardedPass(tone, cutTrack, cutFadeMs = 8.0)
    var baseMaxDiff = 0.0
    for i in 4800 ..< 14400:
      baseMaxDiff = max(baseMaxDiff, abs(cutOut.left[i] - cutOut.left[i - 1]))
    var cutMaxDiff = 0.0
    for i in 18800 ..< 20400:
      check classify(cutOut.left[i]) notin {fcNan, fcInf, fcNegInf}
      check classify(cutOut.right[i]) notin {fcNan, fcInf, fcNegInf}
      cutMaxDiff = max(cutMaxDiff, abs(cutOut.left[i] - cutOut.left[i - 1]))
      cutMaxDiff = max(cutMaxDiff, abs(cutOut.right[i] - cutOut.right[i - 1]))
    check baseMaxDiff > 0.005
    check cutMaxDiff < baseMaxDiff * 2.0
