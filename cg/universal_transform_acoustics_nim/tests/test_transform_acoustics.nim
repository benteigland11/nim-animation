import std/[math, unittest]
import ../src/transform_acoustics_lib

defineMech SampleMech:
  massScale = 1.25
  metalBrightness = 1.05
  servoBaseHz = 240.0
  servoGain = 0.88
  ratchetGain = 0.92
  plateGain = 0.95
  scrapeGain = 0.72
  pneumaticGain = 0.80
  subWeight = 0.95
  morphGain = 0.85
  roomWet = 0.22
  roomDecay = 0.48

suite "transform_acoustics_lib":
  test "compile-time defineMech validates mechanism spec":
    check validateMechSpec(SampleMech)
    check SampleMech.massScale == 1.25

  test "transformSequence macro builds and renders finite non-silent 48kHz stereo PCM":
    transformSequence DemoUnfold, SampleMech:
      latch 0.00, msSmallPin, -0.30, 0.85, 2
      servo 0.04, 0.55, 190.0, 620.0, -0.45, 0.90, true
      morph 0.12, 0.68, true, 5, 0.0, 0.85
      scrape 0.25, 0.38, 520.0, 1450.0, 0.35, 0.75
      pneumatic 0.72, 0.24, 0.20, 0.88
      latch 0.85, msHeavyChassis, 0.0, 1.0, 2
      subLock 0.85, 0.0, 1.0

    var pcm = synthesizeTransform(SampleMech, DemoUnfold, sampleRate = 48000)
    normalizePeak(pcm, 0.84)
    check pcm.left.len == pcm.right.len
    check pcm.left.len > 48000
    var peak = 0.0
    for i in 0 ..< pcm.left.len:
      check classify(pcm.left[i]) notin {fcNan, fcInf, fcNegInf}
      check classify(pcm.right[i]) notin {fcNan, fcInf, fcNegInf}
      peak = max(peak, max(abs(pcm.left[i]), abs(pcm.right[i])))
    check peak > 0.80 and peak <= 0.85

  test "synthesizeFromRigTracks drives synchronized audio from hinge velocity curves":
    let trL = JointTrack(
      name: "wing_l", pan: -0.45, scale: msArmorPanel, pitchRatio: 0.97,
      samples: @[
        JointSample(timeSec: 0.0, speedRadS: 0.0),
        JointSample(timeSec: 0.2, speedRadS: 0.0),
        JointSample(timeSec: 0.35, speedRadS: 3.1),
        JointSample(timeSec: 0.85, speedRadS: 2.6),
        JointSample(timeSec: 1.05, speedRadS: 0.0),
        JointSample(timeSec: 1.4, speedRadS: 0.0)
      ]
    )
    let trR = JointTrack(
      name: "wing_r", pan: 0.45, scale: msArmorPanel, pitchRatio: 1.03,
      samples: @[
        JointSample(timeSec: 0.0, speedRadS: 0.0),
        JointSample(timeSec: 0.22, speedRadS: 0.0),
        JointSample(timeSec: 0.38, speedRadS: 3.0),
        JointSample(timeSec: 0.88, speedRadS: 2.5),
        JointSample(timeSec: 1.08, speedRadS: 0.0),
        JointSample(timeSec: 1.4, speedRadS: 0.0)
      ]
    )
    var pcm = synthesizeFromRigTracks(SampleMech, @[trL, trR], totalSec = 1.6, sampleRate = 48000)
    normalizePeak(pcm, 0.84)
    check pcm.left.len == int(round(1.6 * 48000.0))
    var diffSum = 0.0
    for i in 0 ..< pcm.left.len:
      diffSum += abs(pcm.left[i] - pcm.right[i])
    check diffSum > 100.0  # True stereo separation between mirrored hinges!
