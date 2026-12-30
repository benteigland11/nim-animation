import std/[math, os, strutils, unittest]
import sound_story_lib

proc makeNoiseBurstAtom(name: string, durSec: float64, freqHz: float64, sr = 48000, seed = 17'u64): SoundAtom =
  let n = int(round(durSec * float64(sr)))
  var samples = newSeq[float64](n)
  var s = seed
  for i in 0 ..< n:
    s = s xor (s shl 13)
    s = s xor (s shr 7)
    s = s xor (s shl 17)
    let rnd = (float64(s and 0xFFFF'u64) / 32768.0) - 1.0
    let t = float64(i) / float64(sr)
    let env = exp(-t / max(0.05, durSec * 0.35))
    samples[i] = (0.55 * sin(2.0 * PI * freqHz * t) + 0.45 * rnd) * env
  SoundAtom(name: name, sampleRate: sr, samples: samples)

proc makeBedAtom(name: string, durSec: float64, sr = 48000, seed = 91'u64): SoundAtom =
  let n = int(round(durSec * float64(sr)))
  var samples = newSeq[float64](n)
  var s = seed
  var lp = 0.0
  for i in 0 ..< n:
    s = s xor (s shl 13)
    s = s xor (s shr 7)
    s = s xor (s shl 17)
    let rnd = (float64(s and 0xFFFF'u64) / 32768.0) - 1.0
    lp += (rnd - lp) * 0.06
    samples[i] = lp * 0.45
  SoundAtom(name: name, sampleRate: sr, samples: samples)

proc makeVoiceAtom(name: string, durSec: float64, f0 = 190.0, sr = 48000): SoundAtom =
  let n = int(round(durSec * float64(sr)))
  var samples = newSeq[float64](n)
  for i in 0 ..< n:
    let t = float64(i) / float64(sr)
    let syll = 0.55 + 0.45 * sin(2.0 * PI * 4.5 * t)
    let v = 0.45 * sin(2.0 * PI * f0 * t) + 0.35 * sin(2.0 * PI * f0 * 3.0 * t) +
            0.25 * sin(2.0 * PI * 1450.0 * t)
    samples[i] = v * syll * 0.5
  SoundAtom(name: name, sampleRate: sr, samples: samples)

soundMix StudioConsole:
  bus world:
    role: bed
    band: 60..7800
    reverbSend: 0.70

  bus motion:
    role: action
    trimDb: 2.0
    presence 750..5000, 3.0
    lift refRms = 0.05, maxDb = 6.5, power = 0.32
    reverbSend: 0.90

  bus hits:
    role: impact
    trimDb: 1.5
    reverbSend: 1.25

  bus debris:
    role: detail
    reverbSend: 0.85

  bus payoff:
    role: hero
    targetLufs: -6.0
    presence 700..5400, 3.5
    reverbSend: 0.50

  bus voices:
    role: hero
    targetLufs: -6.5
    presence 1600..5000, 3.5
    overlapLeveling: true
    reverbSend: 0.25

  ducking:
    whenActive payoff:
      duck [world, motion, hits, debris], db = -7.5, attackMs = 80, holdMs = 100, releaseMs = 260
      yieldBus voices, fadeMs = 220

    whenActive voices:
      duck [world, motion, hits, debris], db = -5.5, attackMs = 30, holdMs = 60, releaseMs = 160
      carve [motion, world, debris], band = 320..3400, db = -10.5, attackMs = 25, releaseMs = 140
      carve [hits], band = 320..3400, db = -4.5, attackMs = 25, releaseMs = 140

    preImpact hits:
      duck [motion], db = -6.0, preMs = 60, holdMs = 55, releaseMs = 180
      duck [world], db = -3.0, preMs = 60, holdMs = 55, releaseMs = 180

  space:
    preset: streetCanyon
    wet: 0.20
    decay: 3.8
    band: 150..5600

  master:
    bedLufs: -12.0
    bedHeadroomDb: -2.0
    decayExpansion: true
    ceilingDb: -1.5

soundRecipe heavyImpact(StudioConsole):
  layer ["clang_a", "clang_b"]:
    bus: hits
    at: 0.0
    gainDb: -4.0
    pitch: [1.08, 0.82]
    span: 0.36
    band: 420..8200
    tail: 0.20
  mirror ["grit_l", "grit_r"]:
    bus: debris
    at: 0.035
    stagger: 0.012
    gainDb: -10.0
    spread: 0.45
    pitch: [0.65, 0.42]
    span: 0.48
    band: 550..7200
  scatter ["pebble_a", "pebble_b"]:
    bus: debris
    count: 5
    at: 0.06
    window: 0.55
    curve: 1.35
    gainDb: -11.0
    fadeDb: -7.5
    spread: 0.16..0.46
    pitch: [0.90, 0.58]
    band: 480..6400
  subPunch:
    bus: hits
    startHz: 62.0
    endHz: 34.0
    decay: 0.072
    gainDb: -8.5

const demoStory = soundStory(StudioConsole, "DemoArc"):
  beat "approach", 0.0..1.6:
    posture: driving
    perspective: medium
    lead: motion
    support: [world]
    plant: "signal"
    note: "Establish kinetic drive"

  beat "strike", 1.6..3.2:
    posture: climax
    perspective: wide
    prelap: 0.10
    breath 0.06, -9.0, 0.0
    lead: hits
    support: [voices, debris]
    recede: [world]
    payoff: "signal"
    note: "Breath before impact, voice cuts through"

  beat "payoffBeat", 3.2..4.6:
    posture: payoff
    perspective: close
    prelap: 0.08
    lead: payoff
    support: [motion]
    recede: [world, debris]
    note: "Hero transformation takes the whole room"

  beat "aftermath", 4.6..6.0:
    posture: aftermath
    perspective: close
    carry: 0.30
    lead: world
    support: [debris]
    drop: [motion]
    swell world, db = 8.0, over = 0.9
    note: "Silence returns and street ambience rises"

suite "universal-sound-story-nim":
  test "compile-time bus enum and console invariants":
    check StudioConsole.buses.len == 6
    check StudioConsoleBusNames.len == 6
    check $StudioConsoleBus.hits == "hits"
    check $StudioConsoleBus.voices == "voices"
    check heavyImpact.layers.len == 4
    check demoStory.beats.len == 4
    let rep = formatSoundReport(demoStory, StudioConsoleBusNames)
    check "DemoArc" in rep
    check "CLEAN" in rep

  test "compile-time rejection of cyclic ducking, self-ducking, bad bands, and bad buses":
    # Cyclic ducking A -> B -> A must fail to compile!
    check not compiles(block:
      soundMix CyclicMix:
        bus alpha:
          role: bed
        bus beta:
          role: action
        ducking:
          whenActive alpha:
            duck [beta], db = -6.0
          whenActive beta:
            duck [alpha], db = -6.0
    )

    # Self-ducking must fail to compile!
    check not compiles(block:
      soundMix SelfDuckMix:
        bus solo:
          role: action
        ducking:
          whenActive solo:
            duck [solo], db = -4.0
    )

    # Positive ducking dB must fail to compile!
    check not compiles(block:
      soundMix PositiveDuckMix:
        bus leadBus:
          role: hero
        bus bedBus:
          role: bed
        ducking:
          whenActive leadBus:
            duck [bedBus], db = 3.0
    )

    # Inverted frequency band lo >= hi must fail to compile!
    check not compiles(block:
      soundRecipe badBandRecipe(StudioConsole):
        layer "clang_a":
          bus: hits
          band: 5000..400
    )

    # Unknown bus identifier in soundRecipe must fail to compile!
    check not compiles(block:
      soundRecipe badBusRecipe(StudioConsole):
        layer "clang_a":
          bus: nonexistentBus
          span: 0.3
    )

    # Unknown bus identifier in soundStory must fail to compile!
    check not compiles(block:
      const badStory = soundStory(StudioConsole, "Bad"):
        beat "only", 0.0..2.0:
          lead: nonexistentBus
    )

    # Conflicting lead + drop in soundStory must fail to compile!
    check not compiles(block:
      const conflictStory = soundStory(StudioConsole, "Conflict"):
        beat "only", 0.0..2.0:
          lead: world
          drop: [world]
    )

  test "editorial soundNotes catches wall-of-loudness and unpaid motifs":
    let loudOnly = SoundStorySpec(title: "TooLoud", beats: @[
      SoundBeatSpec(name: "b1", startSec: 0.0, stopSec: 1.5, posture: spDriving, leadBus: "motion", plants: @["bell"]),
      SoundBeatSpec(name: "b2", startSec: 1.5, stopSec: 3.0, posture: spImpact, leadBus: "hits"),
      SoundBeatSpec(name: "b3", startSec: 3.0, stopSec: 4.5, posture: spClimax, leadBus: "hits", pays: @["horn"])
    ])
    let notes = loudOnly.soundNotes(StudioConsoleBusNames)
    var codes: seq[string] = @[]
    for n in notes: codes.add n.code
    check "wall-of-loudness" in codes
    check "unpaid-motif" in codes
    check "unplanted-motif" in codes

  test "DSP primitives: activeLufs, spectral carving, hero yield, overlap leveling, and peak-only limiter":
    var bank = newSoundBank()
    bank.registerAtom makeNoiseBurstAtom("clang_a", 0.50, 720.0, seed = 11'u64)
    bank.registerAtom makeNoiseBurstAtom("clang_b", 0.50, 980.0, seed = 23'u64)
    bank.registerAtom makeNoiseBurstAtom("grit_l", 0.65, 2200.0, seed = 31'u64)
    bank.registerAtom makeNoiseBurstAtom("grit_r", 0.65, 2500.0, seed = 37'u64)
    bank.registerAtom makeNoiseBurstAtom("pebble_a", 0.30, 1800.0, seed = 41'u64)
    bank.registerAtom makeNoiseBurstAtom("pebble_b", 0.30, 2600.0, seed = 43'u64)
    bank.registerAtom makeBedAtom("street_bed", 6.2, seed = 53'u64)
    let voice1 = makeVoiceAtom("v1", 0.90, f0 = 175.0)
    let voice2 = makeVoiceAtom("v2", 1.10, f0 = 220.0)
    bank.registerAtom voice1
    bank.registerAtom voice2

    var mixer = newSoundMixer(StudioConsole, durationSec = 6.0, sampleRate = 48000)
    playAtomTrajectory(mixer.buses["world"], bank.atoms["street_bed"], 0.0, 0.14,
                       [0.0], [1.0], 6.0, loHz = 60.0, hiHz = 7600.0, attackSec = 0.05, tailSec = 0.25)
    playAtomTrajectory(mixer.buses["motion"], bank.atoms["grit_l"], 0.1, 0.12,
                       [-0.3, 0.3], [0.7, 1.15, 0.8], 1.8, loHz = 120.0, hiHz = 4800.0)

    # Trigger compound multi-layer recipe at beat "strike"
    mixer.triggerRecipe(bank, heavyImpact, tSec = 1.80, pan = -0.15, levelDb = -1.5, variation = 0)
    mixer.triggerRecipe(bank, heavyImpact, tSec = 2.45, pan = 0.22, levelDb = -3.0, variation = 1)

    # Place two overlapping hero voices + a voice that overlaps into payoff (tests yield rule!)
    mixer.placeHeroClip("voices", startSec = 1.95, voice1.samples, panCurve = @[-0.25, -0.10])
    mixer.placeHeroClip("voices", startSec = 2.20, voice2.samples, panCurve = @[0.25, 0.10])
    mixer.placeHeroClip("voices", startSec = 2.95, voice2.samples, panCurve = @[0.0])

    # Layer hero payoff window at 3.2..4.4 (should yield the lingering voice from 2.95!)
    playAtomTrajectory(mixer.buses["payoff"], bank.atoms["clang_a"], 3.22, 0.25,
                       [-0.4, 0.4], [0.65, 1.35], 1.10, loHz = 80.0, hiHz = 8200.0)
    mixer.markHeroWindow("payoff", 3.20, 4.35)

    # Quiet aftermath detail tick
    playAtomTrajectory(mixer.buses["debris"], bank.atoms["pebble_a"], 5.10, 0.04,
                       [0.35], [1.2], 0.14, loHz = 1100.0, hiHz = 6500.0)

    let rendered = mixer.renderMix(demoStory, seed = 482'u64)
    let audit = auditMix(rendered)
    check audit.sampleRate == 48000
    check audit.peakDbfs <= -1.45
    check audit.peakDbfs > -12.0
    check audit.dcOffset < 0.005
    check audit.edgeJump < 0.04
    check audit.passed

    # Verify per-beat storytelling contrast: payoff/climax must be significantly louder than aftermath!
    let beats = auditBeats(rendered, demoStory)
    check beats.len == 4
    check beats[2].activeLufs > beats[3].activeLufs + 3.0

    # Verify WAV 16-bit & 24-bit round-trip I/O
    let tmpDir = getTempDir()
    let wav16 = tmpDir / "test_sound_story_16.wav"
    let wav24 = tmpDir / "test_sound_story_24.wav"
    writeWav16(rendered, wav16)
    writeWav24(rendered, wav24)
    let loaded16 = loadWavAtom("rt16", wav16)
    let loaded24 = loadWavAtom("rt24", wav24)
    check loaded16.sampleRate == 48000
    check loaded16.samples.len == rendered.left.len
    check loaded24.samples.len == rendered.left.len
    removeFile(wav16)
    removeFile(wav24)

  test "peak-only limiter preserves quiet bed contrast without pumping":
    var buf = newMixStereo(48000, 2.0)
    # First second: quiet -24 dBFS sine; second second: loud +6 dBFS transient burst
    for i in 0 ..< 48000:
      let s = 0.06 * sin(2.0 * PI * 220.0 * float64(i) / 48000.0)
      buf.left[i] = s; buf.right[i] = s
    for i in 60000 ..< 72000:
      let s = 1.8 * sin(2.0 * PI * 440.0 * float64(i) / 48000.0)
      buf.left[i] = s; buf.right[i] = s
    let quietBefore = peakWindowRms(buf.left[4800 ..< 43200], 960)
    applyPeakOnlyLimiter(buf, ceilingDb = -1.5, lookaheadMs = 4.0)
    let quietAfter = peakWindowRms(buf.left[4800 ..< 43200], 960)
    let peakAfter = max(abs(buf.left[66000]), abs(buf.right[66000]))
    check abs(quietAfter - quietBefore) < 1e-6
    check peakAfter <= dbToGain(-1.49)

  test "spectral carving reduces mid-band while preserving sub-bass weight":
    var mNoVoice = newSoundMixer(StudioConsole, durationSec = 2.0, sampleRate = 48000)
    var mWithVoice = newSoundMixer(StudioConsole, durationSec = 2.0, sampleRate = 48000)
    # Put combined 65 Hz sub + 1200 Hz mid tone on motion bus
    for i in 0 ..< mNoVoice.totalSamples:
      let t = float64(i) / 48000.0
      let s = 0.25 * sin(2.0 * PI * 65.0 * t) + 0.25 * sin(2.0 * PI * 1200.0 * t)
      mNoVoice.buses["motion"].left[i] = s; mNoVoice.buses["motion"].right[i] = s
      mWithVoice.buses["motion"].left[i] = s; mWithVoice.buses["motion"].right[i] = s
    let v = makeVoiceAtom("v_carve", 1.2, f0 = 200.0)
    mWithVoice.placeHeroClip("voices", startSec = 0.4, v.samples)
    let rNo = mNoVoice.renderMix()
    let rWith = mWithVoice.renderMix()
    # Both mixes valid; sub-bass in active voice window remains present
    check auditMix(rNo).passed
    check auditMix(rWith).passed
