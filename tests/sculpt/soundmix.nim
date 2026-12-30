## Integration & Compile-Time Rejection Tests for `sculpt/soundmix`
import std/unittest
import sculpt/[story, cue_sheet, soundmix]

bindFoleyCatalog(TestStudioAtom, staticRead("../../departments/sound-design/foley_lib/catalog.json"))

const testFilm = story(
  "Duel Test",
  want = "win",
  obstacle = "mass",
  question = "how?",
  beats = [
    beat("open", 1.8, "Approach on wet road.", link = opening, tension = 0.3,
         light = light("sun", side = 70, height = 20, ratio = 2.5, warmth = 0.3, level = 0.5),
         plants = @["valve"]),
    beat("shift", 1.8, "Transform up.", link = so, tension = 0.75, size = close),
    beat("hit", 1.8, "Strike lands.", link = so, tension = 0.95, size = wide, turn = true, hold = 0.8,
         pays = @["valve"]),
    beat("calm", 2.0, "Quiet aftermath.", link = so, tension = 0.15, size = close, hold = 1.0)
  ]
).approved

soundMix TestConsole:
  bus world:
    role: bed
    band: 60..7600
    reverbSend: 0.70
  bus motion:
    role: action
    trimDb: 2.0
    presence 750..5000, 3.0
    reverbSend: 0.90
  bus hits:
    role: impact
    trimDb: 1.5
    reverbSend: 1.30
  bus debris:
    role: detail
    reverbSend: 0.85
  bus change:
    role: hero
    targetLufs: -6.0
    reverbSend: 0.50

  ducking:
    whenActive change:
      duck [world, motion, hits, debris], db = -7.5, attackMs = 80, holdMs = 100, releaseMs = 240
    preImpact hits:
      duck [motion, world], db = -5.5, preMs = 60, holdMs = 55, releaseMs = 170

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

catalogSoundRecipe testCrater, TestConsole, TestStudioAtom:
  layer [faMechMetalClang1, faMechMetalClang2]:
    bus: hits
    at: 0.0
    gainDb: -3.0
    pitch: [1.05, 0.85]
    span: 0.36
    band: 480..8600
  scatter [faOutdoorsGravelStepCrisp, faMechMetalDropBolt]:
    bus: debris
    count: 5
    at: 0.05
    window: 0.50
    curve: 1.3
    gainDb: -11.0
    fadeDb: -7.5
    spread: 0.15..0.45
    pitch: [0.90, 0.55]
    band: 450..6200
  subPunch:
    bus: hits
    startHz: 60.0
    endHz: 34.0
    decay: 0.07
    gainDb: -8.0

const boundAudio = bindSoundStory(TestConsole, testFilm):
  beat "open":
    posture: driving
    perspective: medium
    lead: motion
    support: [world]
    plant: "valve"
  beat "shift":
    posture: payoff
    perspective: close
    prelap: 0.10
    lead: change
    recede: [world, motion]
  beat "hit":
    posture: climax
    perspective: wide
    breath 0.06, -9.0, 0.0
    lead: hits
    support: [debris]
    recede: [world]
    payoff: "valve"
  beat "calm":
    posture: aftermath
    perspective: close
    carry: 0.30
    lead: world
    support: [debris]
    drop: [motion]
    swell world, db = 8.0, over = 0.9

suite "sculpt/soundmix integration":
  test "bindSoundStory locks beat timings to Story plan with zero drift":
    check boundAudio.title == "Duel Test"
    check boundAudio.beats.len == 4
    check abs(boundAudio.beats[0].startSec - testFilm.start("open")) < 1e-6
    check abs(boundAudio.beats[2].startSec - testFilm.start("hit")) < 1e-6
    check abs(boundAudio.beats[3].stopSec - testFilm.duration) < 1e-6
    check boundAudio.soundNotes(TestConsoleBusNames).len == 0

  test "compile-time rejection on unknown Story beat, unknown atom, or unknown bus":
    # Beat name not in `testFilm` fails at compile time inside `const`!
    check not compiles(block:
      const badBeat = bindSoundStory(TestConsole, testFilm):
        beat "missing_beat":
          lead: world
    )

    # Typo in foley catalog atom fails at compile time!
    check not compiles(block:
      catalogSoundRecipe badAtom, TestConsole, TestStudioAtom:
        layer "mech/metal_clangg_99":
          bus: hits
          span: 0.3
    )

    # Unknown bus in catalogSoundRecipe fails at compile time!
    check not compiles(block:
      catalogSoundRecipe badBus, TestConsole, TestStudioAtom:
        layer faMechMetalClang1:
          bus: imaginaryBus
          span: 0.3
    )

  test "end-to-end 48 kHz mixdown with real foley_lib atoms and CueSheet impacts":
    let bank = loadStudioSoundBank()
    check bank.hasAtom("mech/metal_clang_1")
    check bank.hasAtom("outdoors/woods_rain_bed")

    var mixer = newSoundMixer(TestConsole, durationSec = testFilm.duration, sampleRate = 48000)
    var t = 0.0
    while t < testFilm.duration:
      playAtomTrajectory(mixer.bus(TestConsoleBus.world), bank.atom("outdoors/woods_rain_bed"),
                         t, 0.11, [-0.2, 0.2], [0.98], 3.0, loHz = 110.0, hiHz = 7000.0,
                         attackSec = 0.25, tailSec = 0.35)
      t += 2.2
    playAtomTrajectory(mixer.bus(TestConsoleBus.motion), bank.atom("mech/chain_drive_rev"),
                       0.1, 0.16, [-0.4, 0.4], [0.8, 1.3], 1.6, loHz = 120.0, hiHz = 4800.0)

    var cs = newCueSheet("Duel Test", fps = 24, frames = testFilm.frameCount(24))
    cs.addImpact("crater", "a", "b", float32(testFilm.start("hit") + 0.15),
                 vec3(0.2'f32, 0'f32, 0'f32), strength = 0.95'f32)
    mixer.triggerOnCueImpacts(bank, cs, testCrater, kindFilter = "crater", baseLevelDb = -1.5)

    let tShift = testFilm.start("shift")
    playAtomTrajectory(mixer.bus(TestConsoleBus.change), bank.atom("mech/heavy_door_slam_1"),
                       tShift, 0.28, [-0.3, 0.3], [0.70, 0.52], 0.45, loHz = 60.0, hiHz = 5600.0)
    playAtomTrajectory(mixer.bus(TestConsoleBus.change), bank.atom("mech/chain_drive_rev"),
                       tShift + 0.10, 0.22, [0.3, -0.3], [0.75, 1.45], 1.35, loHz = 140.0, hiHz = 5600.0)
    mixer.markHeroWindow("change", tShift, testFilm.stop("shift") - 0.12)

    let mix = mixer.renderMix(boundAudio, seed = 482'u64)
    let audit = auditMix(mix)
    check audit.passed
    check audit.peakDbfs <= -1.45
    check audit.dynamicSpanDb >= 6.0
    let beats = auditBeats(mix, boundAudio)
    check beats.len == 4
    check beats[1].activeLufs > beats[3].activeLufs + 5.0
    check beats[2].activeLufs > beats[3].activeLufs + 5.0
