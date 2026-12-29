## Heavy 6-wheel airport rescue truck diesel V8 approach, Jake-brake & idle settle.
import std/math
import ../../cg/universal_engine_acoustics_nim/src/engine_acoustics_lib

type
  DieselStereoPcm* = StereoPcm
  DieselTrackSample* = tuple[t, load, pan, distM: float64]

defineEngine RescueV8:
  cylinders = 8
  banks = 2
  vAngleDeg = 90.0
  firingOrder = @[1, 8, 4, 3, 6, 5, 7, 2]
  primaryLengthsM = @[0.62, 0.78, 0.68, 0.74, 0.86, 0.80, 0.90, 0.83]
  collectorLengthM = 1.65
  exhaustSoundSpeedMs = 520.0
  collectorReflection = 0.54
  collectorDampHz = 1850.0
  waveSteepenDrive = 1.85
  # Preserve deep 48-90 Hz heavy diesel V8 chest rumble!
  exhaustHighpassHz = 32.0
  # Balanced heavy dual-exhaust truck rumble (no single-bank putt-putt stutter!)
  bankBalanceL = 1.00
  bankBalanceR = 0.92
  bankDelayMs = 0.14
  intakeFreq1Hz = 280.0
  intakeFreq2Hz = 860.0
  intakeLevel = 0.18
  turbulenceLevel = 0.44
  gearboxWhineLevel = 0.018
  gearboxToothFactor = 14.0
  overrunPopLevel = 0.22
  shiftBarkLevel = 0.35
  engineBrakeRasp = 0.65
  cycleDispersion = 0.12
  # Broad muffled diesel blowdown pulses -> smooth deep low-end V8 torque rumble!
  blowdownWidthDeg = 58.0
  idleRpm = 680.0
  redlineRpm = 2850.0
  gearRatios = @[3.8, 2.1]
  formant(62.0, 1.15, 4.4)
  formant(92.0, 1.05, 5.5)
  formant(215.0, 1.15, 4.0)
  formant(540.0, 1.30, 2.0)
  formant(1450.0, 1.10, -2.5)

proc approachStereo*(controls: openArray[tuple[t, load: float64]],
                     sampleRate: int = 48000): DieselStereoPcm =
  var performance = DrivePerformance(name: "approach")
  for key in controls:
    # Smooth heavy diesel deceleration from ~2050 RPM down to deep 720 RPM idle rumble
    let rpm = 720.0 + 1320.0 * key.load
    let thr = if key.load > 0.55: 0.18 + 0.64 * key.load else: 0.08 + 0.30 * key.load
    performance.appendSegment(key.t, rpm, thr, 2, false, false)
    if key.load <= 0.0:
      break
  result = synthesizeEngine(RescueV8, performance, sampleRate = sampleRate, seed = 2026'u64)
  result.applyEdgeFades(18.0, 180.0)
  result.normalizePeak(0.84)

proc approach*(controls: openArray[tuple[t, load: float64]]): seq[float64] =
  let motor = approachStereo(controls, sampleRate = 48000)
  result = newSeq[float64](motor.left.len)
  for i in 0 ..< motor.left.len:
    result[i] = 0.5 * (motor.left[i] + motor.right[i])

func sampleLoadEnvelope(controls: openArray[DieselTrackSample], tSec: float64): float64 {.inline.} =
  if controls.len == 0:
    return 0.0
  if tSec <= controls[0].t:
    return clamp(controls[0].load, 0.0, 1.0)
  if tSec >= controls[^1].t:
    return clamp(controls[^1].load, 0.0, 1.0)
  var lo = 0
  var hi = controls.high
  while hi - lo > 1:
    let mid = (lo + hi) shr 1
    if controls[mid].t <= tSec:
      lo = mid
    else:
      hi = mid
  let a = controls[lo]
  let b = controls[hi]
  let dt = max(1e-6, b.t - a.t)
  let u = clamp((tSec - a.t) / dt, 0.0, 1.0)
  clamp(a.load + u * (b.load - a.load), 0.0, 1.0)

proc approachRetardedPass*(controls: openArray[DieselTrackSample],
                           sampleRate: int = 48000,
                           refDistM: float64 = 11.0,
                           distOffsetM: float64 = 6.5,
                           micHeightM: float64 = 1.45,
                           sourceHeightM: float64 = 0.65,
                           groundReflection: float64 = 0.38,
                           cutJumpDistM: float64 = 1.5,
                           cutFadeMs: float64 = 6.0): DieselStereoPcm =
  ## Renders the braking RescueV8 diesel with physical continuous Doppler pitch-down,
  ## 2-path wet-asphalt (or desert sand) ground reflection comb filtering, air absorption,
  ## and click-free camera-cut crossfades from the 3D cab-to-camera distance track.
  if controls.len == 0:
    return DieselStereoPcm(sampleRate: sampleRate, left: @[], right: @[])

  var loadCurve = newSeqOfCap[tuple[t, load: float64]](controls.len)
  var track = newSeqOfCap[RetardedPassSample](controls.len)
  for key in controls:
    loadCurve.add (key.t, key.load)
    track.add (
      timeSec: key.t,
      distanceM: max(0.5, key.distM),
      pan: clamp(key.pan * 1.35, -1.0, 1.0)
    )

  var motor = approachStereo(loadCurve, sampleRate = sampleRate)
  # Apply physical throttle/shutdown emission envelope at the source before propagation
  let sr = float64(sampleRate)
  for i in 0 ..< motor.left.len:
    let env = sampleLoadEnvelope(controls, float64(i) / sr)
    motor.left[i] *= env
    motor.right[i] *= env

  result = renderRetardedPass(
    motor, sampleRate, track,
    refDistM = refDistM,
    distOffsetM = distOffsetM,
    micHeightM = micHeightM,
    sourceHeightM = sourceHeightM,
    groundReflection = groundReflection,
    cutJumpDistM = cutJumpDistM,
    cutFadeMs = cutFadeMs
  )
  result.applyEdgeFades(18.0, 160.0)
