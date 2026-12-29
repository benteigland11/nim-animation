import std/math
import ../src/transform_acoustics_lib

defineMech ExampleBot:
  massScale = 1.1
  metalBrightness = 1.05
  servoBaseHz = 250.0
  roomWet = 0.20

transformSequence ExampleUnfold, ExampleBot:
  latch 0.00, msSmallPin, -0.3, 0.8, 2
  servo 0.04, 0.48, 200.0, 580.0, -0.4, 0.9, true
  morph 0.10, 0.62, true, 5, 0.0, 0.85
  pneumatic 0.68, 0.22, 0.25, 0.8
  latch 0.78, msArmorPanel, 0.0, 1.0, 2
  subLock 0.78, 0.0, 0.9

var pcm = synthesizeTransform(ExampleBot, ExampleUnfold, sampleRate = 48000)
normalizePeak(pcm, 0.84)
echo "Synthesized ", pcm.left.len, " stereo samples (", round(float64(pcm.left.len) / 48000.0, 2), "s)"
