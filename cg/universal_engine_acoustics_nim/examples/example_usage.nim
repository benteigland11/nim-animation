import std/math
import ../src/engine_acoustics_lib

defineEngine SampleTenCyl:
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

driveSequence DemoRev, SampleTenCyl:
  idle 0.15, 4200.0
  blip 11000.0, 140.0, 300.0
  pull 8500.0, 17500.0, 1, 3, @[0.6, 0.7, 0.8]
  brake 3, 2, 240.0, 40.0

var pcm = synthesizeEngine(SampleTenCyl, DemoRev, sampleRate = 48000)
normalizePeak(pcm, 0.84)
echo "Synthesized ", pcm.left.len, " stereo samples (", round(float64(pcm.left.len) / 48000.0, 2), "s)"
