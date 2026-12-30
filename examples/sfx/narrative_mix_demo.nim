## Narrative Sound Design Flagship Demo (`sculpt/soundmix`)
##
## Demonstrates all three compile-time sound metaprogramming primitives working on
## real 48 kHz dry foley atoms from `departments/sound-design/foley_lib/`:
##   1. `soundMix`           — Typed bus console, independent hero LUFS mastering,
##                             spectral presence carving, pre-impact breaths & peak-only limiter
##   2. `catalogSoundRecipe` — Multi-layer compound recipes (`layer`, `mirror`, `scatter`,
##                             `subPunch`) verified against BOTH bus enum & foley catalog
##   3. `bindSoundStory`     — Narrative sound direction locked to a `sculpt/story.Story`
##                             plan (zero duplicated timestamps, editorial contrast linting)
##
## Usage:
##   nim c -r -d:release -p:src examples/sfx/narrative_mix_demo.nim /tmp/narrative_mix_demo.wav

import std/[os, math]
import sculpt/[story, cue_sheet, soundmix]

# Compile-time catalog binding: 55 curated 48 kHz dry atoms verified at `nim c`!
bindFoleyCatalog(StudioAtom, staticRead("../../departments/sound-design/foley_lib/catalog.json"))

# 1. Single-source Story Plan (shared by picture, lighting, and sound!)
const filmPlan* = story(
  "Street Standoff",
  want = "outmaneuver the heavy machine",
  obstacle = "forty tonnes of steel blocking the avenue",
  question = "can speed beat brute mass?",
  beats = [
    beat("arrival", 2.4, "The sleek car threads into the wet avenue as heavy iron looms.",
         link = opening, mood = 0.0, tension = 0.35, size = wide, place = "avenue",
         light = light("low sun", side = 75, height = 18, ratio = 2.6, warmth = 0.35, level = 0.55),
         plants = @["hydraulic_hiss"]),
    beat("dodge", 2.2, "It slides beneath a sweeping strike, sparking across wet asphalt.",
         link = but, mood = -0.2, tension = 0.65, size = medium, action = 1.6, hold = 0.3,
         light = light("low sun", side = 105, height = 16, ratio = 3.2, warmth = 0.25, level = 0.48)),
    beat("transform", 2.2, "Panels split and ratchet up into fighting posture.",
         link = so, mood = 0.35, tension = 0.80, size = close, action = 1.8, hold = 0.2,
         light = light("low sun", side = 120, height = 14, ratio = 3.6, warmth = 0.40, level = 0.52)),
    beat("knockout", 2.4, "A full-weight counterstrike cracks the pavement and drops the giant.",
         link = so, mood = 0.65, tension = 0.95, size = wide, turn = true, action = 1.4, hold = 0.9,
         light = light("low sun", side = 135, height = 12, ratio = 4.2, warmth = 0.45, level = 0.62),
         pays = @["hydraulic_hiss"]),
    beat("aftermath", 2.8, "Silence returns to the wet street; hot metal ticks as the giant lies still.",
         link = so, mood = 0.40, tension = 0.15, size = close, action = 0.6, hold = 1.4,
         light = light("low sun", side = 80, height = 10, ratio = 2.2, warmth = 0.55, level = 0.42))
  ]
).approved

# 2. Pillar 2 — Volume Control & Mix Hierarchy (compile-time cycle-checked DAG!)
soundMix ShowdownConsole:
  bus world:
    role: bed
    band: 60..7900
    reverbSend: 0.72

  bus motion:
    role: action
    trimDb: 2.5
    presence 750..5200, 3.2
    lift refRms = 0.05, maxDb = 6.8, power = 0.34
    reverbSend: 0.95

  bus hits:
    role: impact
    trimDb: 2.0
    reverbSend: 1.38

  bus debris:
    role: detail
    reverbSend: 0.95

  # Hero payoff bus: mastered INDEPENDENTLY from bed so transformations are never flattened!
  bus change:
    role: hero
    targetLufs: -6.0
    presence 700..5600, 3.8
    reverbSend: 0.55

  ducking:
    whenActive change:
      duck [world, motion, hits, debris], db = -7.5, attackMs = 90, holdMs = 110, releaseMs = 280
    preImpact hits:
      duck [motion], db = -6.0, preMs = 65, holdMs = 60, releaseMs = 190
      duck [world], db = -3.5, preMs = 65, holdMs = 60, releaseMs = 190

  space:
    preset: streetCanyon
    wet: 0.20
    decay: 4.0
    band: 150..5600

  master:
    bedLufs: -12.2
    bedHeadroomDb: -2.0
    decayExpansion: true
    ceilingDb: -1.5

# 3. Pillar 1 — Multi-Layer Compound Sound Recipes (bus + foley-catalog verified!)
catalogSoundRecipe asphaltCrater, ShowdownConsole, StudioAtom:
  layer faMechHeavyLockImpact:
    bus: hits
    at: 0.0
    gainDb: -4.0
    pitch: [0.84, 0.50]
    span: 0.26
    band: 210..6400
    tail: 0.14
  layer [faMechMetalClang1, faMechMetalClang2, faMechMetalClang3, faMechMetalClang4]:
    bus: hits
    at: 0.004
    gainDb: -2.5
    pitch: [1.06, 0.86]
    span: 0.44
    band: 520..8800
    tail: 0.28
  layer faScifiDeepHullGong:
    bus: hits
    at: 0.008
    gainDb: -6.5
    pitch: [1.14, 0.90]
    span: 0.62
    band: 340..5200
    tail: 0.42
  mirror [faCafeClothBrushSoft, faCafeClothRustleSwish]:
    bus: debris
    at: 0.040
    stagger: 0.014
    gainDb: -12.5
    spread: 0.46
    pitch: [0.54, 0.36]
    span: 0.62
    band: 580..7400
  scatter [faOutdoorsGravelStepCrisp, faMechMetalDropBolt, faMechHeavyDoorSlam2]:
    bus: debris
    count: 7
    at: 0.070
    window: 0.78
    curve: 1.35
    gainDb: -11.5
    fadeDb: -8.5
    spread: 0.16..0.46
    pitch: [0.86, 0.52]
    band: 460..6200
  subPunch:
    bus: hits
    startHz: 62.0
    endHz: 34.0
    decay: 0.072
    gainDb: -8.0

catalogSoundRecipe transformPayoff, ShowdownConsole, StudioAtom:
  layer faMechHeavyDoorSlam1:
    bus: change
    at: 0.0
    gainDb: -3.5
    pitch: [0.74, 0.56]
    span: 0.38
    band: 60..5200
    tail: 0.18
  layer faMechPneumaticBurst2:
    bus: change
    at: 0.03
    gainDb: -8.5
    pitch: [0.85, 0.52]
    span: 0.34
    band: 320..8200
  scatter [faMechHydraulicClunk1, faMechHeavyLockImpact, faMechRatchetWrench1, faMechHydraulicClunk2]:
    bus: change
    count: 9
    at: 0.12
    window: 1.38
    curve: 0.65
    gainDb: -5.0
    fadeDb: 2.5
    spread: 0.18..0.52
    pitch: [0.62, 1.12]
    span: 0.18
    band: 110..8400
  layer faMechChainDriveRev:
    bus: change
    at: 0.08
    gainDb: -7.5
    pitch: [0.60, 1.05, 1.55]
    pan: [-0.30, 0.30]
    span: 1.55
    band: 140..5400
    attack: 0.05
    tail: 0.15
  layer faMechHeavyDoorSlam1:
    bus: change
    at: 1.62
    gainDb: -1.5
    pitch: [0.62, 0.48]
    span: 0.52
    band: 48..5600
    tail: 0.28
  layer faMechPneumaticBurst3:
    bus: change
    at: 1.70
    gainDb: -9.0
    pitch: [0.90, 0.55]
    span: 0.36
    band: 280..8600

catalogSoundRecipe hotMetalTick, ShowdownConsole, StudioAtom:
  layer faScifiConsoleSwitchClick:
    bus: debris
    at: 0.0
    gainDb: -14.0
    pitch: [1.18]
    span: 0.09
    band: 1050..6600
    tail: 0.05
  layer faCafeCupClinkSoft:
    bus: debris
    at: 0.002
    gainDb: -18.5
    pitch: [1.44]
    span: 0.095
    band: 1500..7000
    tail: 0.06

# 4. Pillar 3 — Narrative Sound Direction (locked directly to `filmPlan`!)
const soundPlan* = bindSoundStory(ShowdownConsole, filmPlan):
  beat "arrival":
    posture: driving
    perspective: medium
    lead: motion
    support: [world]
    plant: "hydraulic_hiss"
    note: "Establish street rain bed and kinetic approach"

  beat "dodge":
    posture: building
    perspective: medium
    lead: motion
    support: [hits, debris]
    recede: [world]
    note: "Near-miss strike and pneumatic bleed"

  beat "transform":
    posture: payoff
    perspective: close
    prelap: 0.12
    lead: change
    support: [motion]
    recede: [world, debris]
    note: "J-cut unlock pulls ear into hero transformation payoff"

  beat "knockout":
    posture: climax
    perspective: wide
    breath 0.065, -9.5, 0.0
    lead: hits
    support: [debris, motion]
    recede: [world]
    payoff: "hydraulic_hiss"
    note: "65 ms pre-impact breath before knockout crater hit"

  beat "aftermath":
    posture: aftermath
    perspective: close
    carry: 0.40
    lead: world
    support: [debris]
    drop: [motion]
    swell world, db = 10.0, over = 1.1
    note: "L-cut canyon tail fades; rain rises; tiny hot-metal ticks seal the silence"

when isMainModule:
  let outPath = if paramCount() >= 1: paramStr(1) else: "/tmp/narrative_mix_demo.wav"
  let bank = loadStudioSoundBank()
  let totalSec = filmPlan.duration
  var mixer = newSoundMixer(ShowdownConsole, durationSec = totalSec, sampleRate = 48000)

  # Continuous outside world bed (seamless overlapping dry rain/rail layers)
  var tBed = 0.0
  var bIdx = 0
  while tBed < totalSec:
    let side = if (bIdx mod 2) == 0: -0.25 else: 0.25
    playAtomTrajectory(mixer.bus(ShowdownConsoleBus.world), bank.atom("outdoors/woods_rain_bed"),
                       tBed, 0.10, [side, -side], [0.96 + 0.05 * float64(bIdx mod 2)],
                       3.2, loHz = 110.0, hiHz = 7200.0, attackSec = 0.35, tailSec = 0.45)
    playAtomTrajectory(mixer.bus(ShowdownConsoleBus.world), bank.atom("scifi/commuter_rail_bed"),
                       tBed, 0.075, [-side, side], [0.82],
                       3.2, loHz = 55.0, hiHz = 1400.0, attackSec = 0.35, tailSec = 0.45)
    tBed += 2.3
    inc bIdx

  # Kinetic arrival & dodge motion
  playAtomTrajectory(mixer.bus(ShowdownConsoleBus.motion), bank.atom("mech/chain_drive_rev"),
                     0.15, 0.18, [-0.55, 0.35], [0.75, 1.35, 1.10], 2.1, loHz = 110.0, hiHz = 4800.0)
  playAtomTrajectory(mixer.bus(ShowdownConsoleBus.motion), bank.atom("mech/compressor_motor_bed"),
                     2.30, 0.14, [0.35, -0.45], [0.95, 1.28, 0.88], 2.0, loHz = 85.0, hiHz = 3600.0)
  playAtomTrajectory(mixer.bus(ShowdownConsoleBus.motion), bank.atom("mech/pneumatic_burst_1"),
                     filmPlan.start("dodge") + 0.35, 0.14, [-0.2, 0.2], [1.05, 0.72], 0.36, loHz = 420.0, hiHz = 5200.0)

  # Single-source CueSheet drives crater impacts automatically!
  var cs = newCueSheet("Street Standoff", fps = 24, frames = filmPlan.frameCount(24))
  cs.addImpact("crater", "heavy", "road", float32(filmPlan.start("dodge") + 0.85),
               vec3(-1.2'f32, 0.0'f32, 0.0'f32), strength = 0.72'f32)
  cs.addImpact("crater", "hero", "heavy", float32(filmPlan.start("knockout") + 0.12),
               vec3(0.4'f32, 0.0'f32, 0.0'f32), strength = 1.0'f32)
  mixer.triggerOnCueImpacts(bank, cs, asphaltCrater, kindFilter = "crater", baseLevelDb = -1.5)

  # Hero transformation payoff anchored to beat "transform"
  let tTrans = filmPlan.start("transform")
  mixer.triggerRecipe(bank, transformPayoff, tSec = tTrans, pan = 0.05, levelDb = 0.0)
  mixer.markHeroWindow("change", tTrans, filmPlan.stop("transform") - 0.15)

  # Intimate aftermath detail ticks in the quiet street
  let tStill = filmPlan.start("aftermath")
  mixer.triggerRecipe(bank, hotMetalTick, tSec = tStill + 0.95, pan = 0.28, levelDb = 0.0, variation = 0)
  mixer.triggerRecipe(bank, hotMetalTick, tSec = tStill + 1.85, pan = 0.24, levelDb = -2.5, variation = 1)

  let mix = mixer.renderMix(soundPlan, seed = 482'u64)
  writeWav24(mix, outPath)
  printSoundMixReport(mix, soundPlan, ShowdownConsoleBusNames)
  echo "Wrote ", outPath
