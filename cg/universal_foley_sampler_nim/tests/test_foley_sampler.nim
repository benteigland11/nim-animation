import std/[json, math, tables, unittest]
import ../src/foley_sampler_lib

const SampleCatalogJson = """
{
  "sample_rate": 48000,
  "packs": {
    "demo": {
      "atoms": ["pin_click", "heavy_slam", "motor_bed"]
    }
  }
}
"""

bindFoleyCatalog(SampleAtom, SampleCatalogJson)

defineAcousticRig DemoRig, SampleAtom:
  environment:
    ground = surfWetConcrete
    roomWet = 0.14
    roomDecay = 0.36
    ambience faDemoMotorBed, rate = 0.95, gain = 0.05, dur = 0.6, step = 0.4
  actuator avArm, space = msLocalRelative:
    grain faDemoMotorBed, rate = 1.0, gain = 0.25, grainSec = 0.20, pitchDepth = 0.20
  contact evClamp, fromSurface = surfDrySteel, toSurface = surfWetConcrete:
    layer faDemoHeavySlam, rate = 0.65, gain = 0.80, lpHz = 3200.0
    roundRobin @[faDemoPinClick], rate = 1.10, gain = 0.40, delay = 0.01
    seismic 0.50

defineAcousticRig CinemaRig, SampleAtom:
  environment:
    ground = surfWetConcrete
    roomWet = 0.12
    roomDecay = 0.35
    cutFadeMs = 6.0
    duckActuatorsDb = -6.0
    duckAmbienceDb = -4.0
    slapbackDelayMs = 95.0
    slapbackWet = 0.32
    distanceWetScale = 0.80
    ambience faDemoMotorBed, rate = 0.90, gain = 0.08, dur = 0.8, step = 0.5
  actuator avServo, space = msLocalRelative, speedThreshold = 0.25:
    grain faDemoMotorBed, rate = 1.0, gain = 0.30, grainSec = 0.20, pitchDepth = 0.15, lpHz = 3200.0, hpHz = 90.0
  contact evImpact, fromSurface = surfDrySteel, toSurface = surfWetConcrete:
    layer faDemoHeavySlam, rate = 0.65, gain = 1.10, lpHz = 3200.0
    seismic 0.85

func makeSyntheticAtom(name: string, freqHz: float64, durSec: float64, sr: int = 48000): AudioAtom =
  let n = int(round(durSec * float64(sr)))
  var s = newSeq[float64](n)
  for i in 0 ..< n:
    let t = float64(i) / float64(sr)
    s[i] = sin(2.0 * PI * freqHz * t) * exp(-4.5 * t)
  AudioAtom(name: name, sampleRate: sr, samples: s)

suite "foley_sampler_lib":
  test "bindFoleyCatalog generates typed enum and compile-time verified cues":
    check $faDemoPinClick == "demo/pin_click"
    check $faDemoHeavySlam == "demo/heavy_slam"
    check SampleAtomKeys.len == 3

    var bank = initBank()
    bank.registerAtom makeSyntheticAtom("demo/pin_click", 1200.0, 0.25)
    bank.registerAtom makeSyntheticAtom("demo/heavy_slam", 220.0, 0.45)

    # Mix typed enum identifiers AND compile-time verified string literals!
    foleyCueSheet TypedSheet, SampleAtom:
      hit 0.00, faDemoPinClick, 1.2, -0.5, 0.8
      hitFiltered 0.15, "demo/heavy_slam", 0.55, 0.3, 1.0, 2400.0, 40.0
      sliceHit 0.35, faDemoPinClick, 0.85, 0.0, 0.7, 0.02, 0.12

    var pcm = renderFoleySheet(bank, TypedSheet, sampleRate = 48000)
    normalizePeak(pcm, 0.84)
    check pcm.left.len == pcm.right.len
    check pcm.left.len > 40000
    var peak = 0.0
    for i in 0 ..< pcm.left.len:
      check classify(pcm.left[i]) notin {fcNan, fcInf, fcNegInf}
      peak = max(peak, max(abs(pcm.left[i]), abs(pcm.right[i])))
    check peak > 0.80 and peak <= 0.85

  test "misspelled atom names fail at compile time":
    check not compiles(block:
      foleyCueSheet BadStringSheet, SampleAtom:
        hit 0.0, "demo/pin_clik", 1.0, 0.0, 0.8
    )
    check not compiles(block:
      foleyCueSheet BadEnumSheet, SampleAtom:
        hit 0.0, faDemoNonexistent, 1.0, 0.0, 0.8
    )
    check not compiles(block:
      defineRigAtomProfile BadProfile, SampleAtom:
        unlatchAtoms = @["demo/pin_clik"]
    )

  test "defineRigAtomProfile and synthesizeRigFromAtoms drive typed velocity textures":
    var bank = initBank()
    bank.registerAtom makeSyntheticAtom("demo/pin_click", 1800.0, 0.15)
    bank.registerAtom makeSyntheticAtom("demo/heavy_slam", 300.0, 0.30)
    bank.registerAtom makeSyntheticAtom("demo/motor_bed", 280.0, 0.60)

    defineRigAtomProfile DemoProfile, SampleAtom:
      unlatchAtoms = @[faDemoPinClick]
      lockLightAtoms = @[faDemoHeavySlam]
      lockHeavyAtoms = @["demo/heavy_slam"]
      pneumaticAtoms = @[]
      motorTextureAtom = faDemoMotorBed
      ratchetTextureAtom = ""
      baseRate = 1.0
      motorGain = 0.45
      ratchetGain = 0.0
      impactGain = 0.85
      pneumaticGain = 0.0
      roomWet = 0.15
      roomDecay = 0.38

    let tr = RigJointTrack(
      name: "hinge_a", pan: -0.45, pitchRatio: 0.98, isHeavy: true,
      samples: @[
        RigJointSample(timeSec: 0.0, speedRadS: 0.0),
        RigJointSample(timeSec: 0.15, speedRadS: 0.0),
        RigJointSample(timeSec: 0.30, speedRadS: 2.8),
        RigJointSample(timeSec: 0.75, speedRadS: 2.4),
        RigJointSample(timeSec: 0.95, speedRadS: 0.0),
        RigJointSample(timeSec: 1.30, speedRadS: 0.0)
      ]
    )
    var pcm = synthesizeRigFromAtoms(bank, DemoProfile, @[tr], totalSec = 1.4, sampleRate = 48000)
    normalizePeak(pcm, 0.84)
    check pcm.left.len == int(round(1.4 * 48000.0))
    var energy = 0.0
    for i in 0 ..< pcm.left.len:
      energy += pcm.left[i] * pcm.left[i] + pcm.right[i] * pcm.right[i]
    check energy > 10.0

  test "defineAcousticRig generates typed actuator/contact enums and renders stage":
    check $avArm == "arm"
    check $evClamp == "clamp"
    check DemoRig.actuators.hasKey("arm")
    check DemoRig.contacts.hasKey("clamp")
    check not compiles(block:
      let _ = resolveAtomKey(SampleAtom, "demo/nonexistent_atom")
    )

    var bank = initBank()
    bank.registerAtom makeSyntheticAtom("demo/pin_click", 1800.0, 0.20)
    bank.registerAtom makeSyntheticAtom("demo/heavy_slam", 260.0, 0.35)
    bank.registerAtom makeSyntheticAtom("demo/motor_bed", 320.0, 0.65)

    let controls = %*{
      $avArm: [[0, 0.0, 0.0, 4.0], [12000, 2.5, -0.3, 3.0], [36000, 0.0, 0.2, 4.0]]
    }
    let impacts = %*[
      {"id": $evClamp, "tick": 24000, "impulse": 2.0, "pan": 0.1, "distance": 3.5}
    ]
    let rendered = renderAcousticRigStage(DemoRig, bank, controls, impacts, 48000, 48000)
    check rendered.counts[$evClamp] == 1
    var pcm = rendered.pcm
    normalizePeak(pcm, 0.84)
    check pcm.left.len == 48000
    var peak = 0.0
    for i in 0 ..< pcm.left.len:
      check classify(pcm.left[i]) notin {fcNan, fcInf, fcNegInf}
      peak = max(peak, max(abs(pcm.left[i]), abs(pcm.right[i])))
    check peak > 0.80 and peak <= 0.85

  test "updateBiquadCoeffs produces click-free continuous frequency sweeps vs reset":
    const sr = 48000.0
    const n = 4800
    var bqReset = makeBiquad(bmLowpass, 9000.0, 0.707, sr)
    var bqSmooth = makeBiquad(bmLowpass, 9000.0, 0.707, sr)
    var prevReset = 0.0
    var prevSmooth = 0.0
    var maxJumpReset = 0.0
    var maxJumpSmooth = 0.0

    for i in 0 ..< n:
      let t = float64(i) / sr
      let x = sin(2.0 * PI * 320.0 * t)
      if i > 0 and (i mod 200) == 0:
        let u = float64(i) / float64(n)
        let fc = 9000.0 - 7500.0 * u
        bqReset = makeBiquad(bmLowpass, fc, 0.707, sr)
        bqSmooth.updateBiquadCoeffs(bmLowpass, fc, 0.707, sr)
      let yReset = bqReset.tick(x)
      let ySmooth = bqSmooth.tick(x)
      if i > 20:
        maxJumpReset = max(maxJumpReset, abs(yReset - prevReset))
        maxJumpSmooth = max(maxJumpSmooth, abs(ySmooth - prevSmooth))
      prevReset = yReset
      prevSmooth = ySmooth

    check maxJumpSmooth < 0.08
    check maxJumpReset > maxJumpSmooth * 4.0

  test "5-bus sidechain ducking attenuates actuator bed on contact spikes and releases cleanly":
    const sr = 48000
    const totalSamples = int(1.20 * float64(sr))
    var bank = initBank()
    # Steady non-decaying motor bed so pre/during/post RMS comparison is crisp
    var motorSamples = newSeq[float64](sr)
    for i in 0 ..< sr:
      motorSamples[i] = 0.55 * sin(2.0 * PI * 280.0 * float64(i) / float64(sr))
    bank.registerAtom AudioAtom(name: "demo/motor_bed", sampleRate: sr, samples: motorSamples)
    bank.registerAtom makeSyntheticAtom("demo/heavy_slam", 180.0, 0.14)
    bank.registerAtom makeSyntheticAtom("demo/pin_click", 1600.0, 0.10)

    var rigNoDuck = CinemaRig
    rigNoDuck.roomWet = 0.0
    rigNoDuck.slapbackWet = 0.0
    rigNoDuck.ambience = @[]
    rigNoDuck.duckActuatorsDb = 0.0
    rigNoDuck.duckAmbienceDb = 0.0

    var rigDuck = rigNoDuck
    rigDuck.duckActuatorsDb = -6.0

    let controls = %*{
      $avServo: [[0, 2.8, 0.0, 4.0], [totalSamples - 1, 2.8, 0.0, 4.0]]
    }
    let impacts = %*[
      {"id": $evImpact, "tick": int(0.40 * float64(sr)), "impulse": 4.0, "pan": 0.0, "distance": 3.5}
    ]
    let emptyControls = %*{}

    let refContact = renderAcousticRigStage(rigNoDuck, bank, emptyControls, impacts, totalSamples, sr).pcm
    let mixNoDuck = renderAcousticRigStage(rigNoDuck, bank, controls, impacts, totalSamples, sr).pcm
    let mixDuck = renderAcousticRigStage(rigDuck, bank, controls, impacts, totalSamples, sr).pcm

    func rmsDiff(a, b: seq[float64], s0, s1: int): float64 =
      var acc = 0.0
      for i in s0 ..< s1:
        let d = a[i] - b[i]
        acc += d * d
      sqrt(acc / float64(max(1, s1 - s0)))

    # Pre-impact [0.15..0.32s]: actuator bed untouched
    let preNo = rmsDiff(mixNoDuck.left, refContact.left, int(0.15 * float64(sr)), int(0.32 * float64(sr)))
    let preDu = rmsDiff(mixDuck.left, refContact.left, int(0.15 * float64(sr)), int(0.32 * float64(sr)))
    check preNo > 0.02
    check abs(preDu / preNo - 1.0) < 0.02

    # During impact [0.42..0.52s]: actuator bed significantly ducked (>= 2.5 dB attenuation)
    let hitNo = rmsDiff(mixNoDuck.left, refContact.left, int(0.42 * float64(sr)), int(0.52 * float64(sr)))
    let hitDu = rmsDiff(mixDuck.left, refContact.left, int(0.42 * float64(sr)), int(0.52 * float64(sr)))
    check hitDu / max(1e-9, hitNo) < 0.75

    # Post-release [0.90..1.05s]: actuator bed cleanly recovered
    let postNo = rmsDiff(mixNoDuck.left, refContact.left, int(0.90 * float64(sr)), int(1.05 * float64(sr)))
    let postDu = rmsDiff(mixDuck.left, refContact.left, int(0.90 * float64(sr)), int(1.05 * float64(sr)))
    check postDu / max(1e-9, postNo) > 0.90

  test "exterior slapback produces distinct echo energy around slapbackDelayMs":
    const sr = 48000
    const totalSamples = int(0.60 * float64(sr))
    var bank = initBank()
    bank.registerAtom makeSyntheticAtom("demo/heavy_slam", 650.0, 0.035)
    bank.registerAtom makeSyntheticAtom("demo/pin_click", 1200.0, 0.025)
    bank.registerAtom makeSyntheticAtom("demo/motor_bed", 260.0, 0.25)

    var rigDry = CinemaRig
    rigDry.roomWet = 0.0
    rigDry.slapbackWet = 0.0
    rigDry.ambience = @[]
    rigDry.contacts[$evImpact].seismicGain = 0.0

    var rigSlap = rigDry
    rigSlap.slapbackDelayMs = 95.0
    rigSlap.slapbackWet = 0.35

    let emptyControls = %*{}
    let tHit = 0.10
    let distM = 3.43 # propagation delay = 0.01s -> arrival at 0.11s
    let impacts = %*[
      {"id": $evImpact, "tick": int(tHit * float64(sr)), "impulse": 2.5, "pan": 0.0, "distance": distM}
    ]

    let dryPcm = renderAcousticRigStage(rigDry, bank, emptyControls, impacts, totalSamples, sr).pcm
    let slapPcm = renderAcousticRigStage(rigSlap, bank, emptyControls, impacts, totalSamples, sr).pcm

    # Direct arrival is at 0.11s (ends ~0.145s); primary slapback arrives around 0.11 + 0.095 = 0.205s
    let winStart = int(0.185 * float64(sr))
    let winEnd = int(0.235 * float64(sr))
    var dryE, slapE = 0.0
    for i in winStart ..< winEnd:
      dryE += dryPcm.left[i] * dryPcm.left[i] + dryPcm.right[i] * dryPcm.right[i]
      slapE += slapPcm.left[i] * slapPcm.left[i] + slapPcm.right[i] * slapPcm.right[i]
    check slapE > 0.05
    check slapE > dryE * 25.0
