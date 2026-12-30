## Chipped — 100% Copyright-Free Narrative Rescore (`sculpt/soundmix` + verified CC0 studio Foley).
##
## Uses 100% verified CC0 1.0 / Public Domain studio recordings (`loadCc0SoundBank()` via
## `departments/sound-design/ingest_cc0.py` — BigSoundBank.com by Joseph SARDIN + Wikimedia Commons)
## directed from `examples/chipped/beats.nim` via `bindSoundStory` (zero duplicated timestamps).
##
## Usage:
##   nim c -r -d:release --path:src --path:. examples/chipped/rescore.nim build/chipped/Chipped-Rescore.wav

import std/[os, math]
import sculpt/[story, soundmix]
import ./beats

const
  Settle = 0.25

# 1. Mixing Console & Loudness Hierarchy (compile-time DAG validated!)
soundMix ChippedConsole:
  bus room:
    role: bed
    band: 48..1200
    reverbSend: 0.45

  bus weather:
    role: bed
    band: 40..6800
    reverbSend: 0.85

  bus mug:
    role: detail
    trimDb: 1.5
    presence 800..4200, 1.8
    reverbSend: 0.55

  bus offscreen:
    role: action
    trimDb: 1.0
    reverbSend: 0.90

  # Hero story-turning moments (opening/closing church bell, rolling thunder, desk lamp click, J-cut mug pour)
  bus storyEvent:
    role: hero
    targetLufs: -13.5
    softClipCeiling: 0.84
    reverbSend: 0.65

  ducking:
    whenActive storyEvent:
      duck [room, weather], db = -3.5, attackMs = 60, holdMs = 90, releaseMs = 300
      carve [weather, room], band = 350..3400, db = -4.5, attackMs = 35, releaseMs = 200
    whenActive mug:
      duck [room], db = -2.0, attackMs = 30, holdMs = 50, releaseMs = 180

  space:
    preset: room
    wet: 0.24
    decay: 0.48
    band: 120..5200

  master:
    bedLufs: -19.5
    bedHeadroomDb: -2.0
    decayExpansion: true
    ceilingDb: -1.5
    fadeInMs: 80.0
    fadeOutMs: 750.0

# 2. Multi-Layer Studio CC0 Recipes (constant natural pitch on rigid objects — zero bounce!)
#    Emotional acting contrast: `mugHideJitter` = tight nervous micro-scoot; `mugBraveTurn` = one slow weighty pivot!
soundRecipe mugHideJitter(ChippedConsole):
  layer ["ceramic_slide_2", "ceramic_slide_1"]:
    bus: mug
    at: 0.0
    gainDb: -5.0
    pitch: [1.02]
    span: 0.20
    band: 320..4600
    attack: 0.012
    tail: 0.06

soundRecipe mugBraveTurn(ChippedConsole):
  layer "ceramic_slide_1":
    bus: mug
    at: 0.0
    gainDb: -1.5
    pitch: [0.92]
    span: 0.62
    band: 160..4200
    attack: 0.035
    tail: 0.14
  layer "ceramic_slide_2":
    bus: mug
    at: 0.05
    gainDb: -5.5
    pitch: [0.95]
    span: 0.56
    band: 420..5400
    attack: 0.030
    tail: 0.12
  layer "cup_setdown":
    bus: mug
    at: 0.54
    gainDb: -10.0
    pitch: [0.92]
    span: 0.26
    band: 110..3400
    attack: 0.005
    tail: 0.09

soundRecipe mugPickup(ChippedConsole):
  # Dry ceramic friction release + hand cloth (NOT a hollow set-down thump!)
  layer "ceramic_slide_2":
    bus: offscreen
    at: 0.0
    gainDb: -9.5
    pitch: [1.08]
    span: 0.16
    band: 520..5800
    attack: 0.006
    tail: 0.06
  layer ["cloth_rustle_1", "cloth_rustle_2"]:
    bus: offscreen
    at: 0.015
    gainDb: -10.5
    pitch: [0.98]
    span: 0.28
    band: 320..4600
    attack: 0.018
    tail: 0.09

soundRecipe mugSetdown(ChippedConsole):
  layer "cup_setdown":
    bus: mug
    at: 0.0
    gainDb: -4.5
    pitch: [0.94]
    span: 0.42
    band: 110..5600
    attack: 0.003
    tail: 0.12

# 3. Single-Source Narrative Sound Plan locked to `examples/chipped/beats.nim`!
const chippedAudioPlan* = bindSoundStory(ChippedConsole, plan):
  beat "shelf":
    posture: quiet
    perspective: wide
    lead: room
    support: [storyEvent]
    plant: "distant_bell"
    note: "Morning stillness on the shelf; distant church bell opens the world"

  beat "hide":
    posture: intimate
    perspective: close
    lead: mug
    support: [room]
    note: "Close-mic stoneware slides nervously along the wooden shelf to hide its chip"

  beat "three":
    posture: building
    perspective: medium
    prelap: 0.14
    lead: offscreen
    support: [mug, room]
    note: "J-cut ceramic lift tells us another mug was chosen"

  beat "two":
    posture: building
    perspective: medium
    prelap: 0.14
    lead: offscreen
    support: [mug, room]
    note: "Second mug taken; quiet rings left in the dust"

  beat "alone":
    posture: quiet
    perspective: wide
    carry: 0.35
    lead: room
    support: [offscreen]
    recede: [mug]
    note: "Third mug gone, heavy wooden door closes; blue dusk loneliness"

  beat "storm":
    posture: impact
    perspective: wide
    prelap: 0.25
    lead: weather
    support: [storyEvent, room]
    note: "Night storm breaks on the windowpane with rolling thunder"

  beat "lamp":
    posture: payoff
    perspective: medium
    breath 0.06, -7.5, 0.0
    lead: storyEvent
    support: [offscreen, weather]
    note: "Wooden floorboards creak with approaching footsteps, then crisp desk-lamp switch click"

  beat "turn":
    posture: intimate
    perspective: close
    carry: 0.30
    lead: mug
    support: [offscreen, weather]
    note: "Hesitant test slide, then brave full turn putting the chip in warm light"

  beat "sill":
    posture: aftermath
    perspective: medium
    prelap: 0.65
    lead: storyEvent
    support: [mug, room]
    drop: [weather]
    payoff: "distant_bell"
    note: "J-cut hot coffee pour enters before dawn cut; opening church bell returns in peace"

when isMainModule:
  let outPath = if paramCount() >= 1: paramStr(1) else: "build/chipped/Chipped-Rescore.wav"
  createDir(outPath.parentDir)

  # Match exact frame count of build/chipped/chipped.mp4 (535 frames @ 24 fps = 22.291667 s)
  const exactSec = 535.0 / 24.0
  let bank = loadCc0SoundBank()
  var mixer = newSoundMixer(ChippedConsole, durationSec = exactSec, sampleRate = 48000)

  # 1. Continuous gentle kitchen room tone across the entire 22.3s film (audible warmth, never digital black!)
  var t = 0.0
  var k = 0
  while t < exactSec:
    let side = if (k and 1) == 0: -0.22 else: 0.22
    playAtomTrajectory(mixer.bus(ChippedConsoleBus.room), bank.atom("house_room_tone"),
                       t, 0.24, [side, -side], [1.0],
                       7.0, loHz = 65.0, hiHz = 950.0, attackSec = 0.65, tailSec = 0.75)
    t += 5.8
    inc k

  # 2. Real rain pattering on windowpane + outdoor storm rain bed (soft exterior low-pass + gradual swell/fade)
  let night = plan.start("storm")
  let dawn = plan.start("sill")
  var tRain = night - 0.55
  var rIdx = 0
  while tRain < dawn + 0.35:
    let span = min(5.0, dawn + 0.45 - tRain)
    let p = if (rIdx and 1) == 0: -0.32 else: 0.32
    playAtomTrajectory(mixer.bus(ChippedConsoleBus.weather), bank.atom("rain_window"),
                       tRain, 0.18, [p, -p], [1.0],
                       span, loHz = 320.0, hiHz = 4200.0, attackSec = 0.65, tailSec = 0.75)
    playAtomTrajectory(mixer.bus(ChippedConsoleBus.weather), bank.atom("rain_storm_bed"),
                       tRain + 0.15, 0.14, [-p, p], [1.0],
                       max(0.4, span - 0.15), loHz = 85.0, hiHz = 2400.0, attackSec = 0.70, tailSec = 0.80)
    tRain += 4.0
    inc rIdx

  # 3. Hero Story Moments: distant church bell (low-passed + diffuse exterior reverb), thunder, lamp click, mug pour!
  let openBell = filterBandMono(bank.atom("church_bell").samples, 110.0, 1450.0, 48000.0)
  mixer.placeHeroClip("storyEvent", 0.30, openBell,
                      panCurve = @[-0.52], attackSec = 0.03, tailSec = 0.95, reverbScale = 2.2)

  let stormThunder = filterBandMono(bank.atom("thunder_roll").samples, 38.0, 1400.0, 48000.0)
  mixer.placeHeroClip("storyEvent", night + 0.05, stormThunder[0 ..< min(stormThunder.len, int(2.6 * 48000.0))],
                      panCurve = @[-0.30, 0.35], attackSec = 0.08, tailSec = 0.85, reverbScale = 1.45)

  let lampT = plan.start("lamp")
  mixer.placeHeroClip("storyEvent", lampT - 0.02, bank.atom("lamp_switch").samples,
                      panCurve = @[0.48], attackSec = 0.002, tailSec = 0.05, reverbScale = 1.15)

  # J-cut real hot water pouring into ceramic mug enters 0.65 s BEFORE dawn cut!
  mixer.placeHeroClip("storyEvent", dawn - 0.65, bank.atom("pour_mug").samples,
                      panCurve = @[0.06], attackSec = 0.09, tailSec = 0.45, reverbScale = 0.80)

  let closeLen = min(openBell.len, int(2.40 * 48000.0))
  mixer.placeHeroClip("storyEvent", dawn + 1.85, openBell[0 ..< closeLen],
                      panCurve = @[-0.52], attackSec = 0.03, tailSec = 0.85, reverbScale = 2.2)

  # 4. Mug acting contrast: nervous tight micro-jitters in `hide`, then one hesitant test + one slow weighty brave pivot in `turn`!
  let hideAction = plan.beats[plan.find("hide")].action
  for i, frac in [0.10, 0.36, 0.56, 0.82]:
    let at = plan.start("hide") + Settle + hideAction * frac
    let p = -0.18 + 0.11 * float64(i)
    mixer.triggerRecipe(bank, mugHideJitter, tSec = at, pan = p, levelDb = -2.0 + 0.5 * float64(i),
                        pitchScale = 0.98 + 0.03 * float64(i mod 2), variation = i)

  let turnAction = plan.beats[plan.find("turn")].action
  let turnStart = plan.start("turn") + Settle
  # Small hesitant test nudge first...
  mixer.triggerRecipe(bank, mugHideJitter, tSec = turnStart + 0.08, pan = 0.14, levelDb = -5.5,
                      pitchScale = 1.04, variation = 4)
  # ...pause... then ONE deliberate, weighty ceramic turn into the warm light!
  mixer.triggerRecipe(bank, mugBraveTurn, tSec = turnStart + turnAction * 0.42, pan = 0.06, levelDb = 0.5,
                      pitchScale = 0.96, variation = 5)

  # 5. Offscreen human story: dry mug lifts, crisp interior wooden door with latch, unmistakable wooden footsteps + floorboard creak!
  mixer.triggerRecipe(bank, mugPickup, tSec = plan.start("three") - 0.10, pan = -0.52, levelDb = -1.5, pitchScale = 1.03, variation = 0)
  mixer.triggerRecipe(bank, mugPickup, tSec = plan.start("two") - 0.10, pan = 0.50, levelDb = -1.5, pitchScale = 0.97, variation = 1)
  mixer.triggerRecipe(bank, mugPickup, tSec = plan.start("alone") - 0.10, pan = -0.22, levelDb = -1.5, pitchScale = 1.00, variation = 2)

  playAtomTrajectory(mixer.bus(ChippedConsoleBus.offscreen), bank.atom("door_close_1"),
                     plan.start("alone") + 0.65, 0.46, [0.58], [0.96],
                     0.95, loHz = 50.0, hiHz = 3600.0, attackSec = 0.004, tailSec = 0.22)

  # Approaching wooden-floor footsteps + creak clearly audible before the lamp switch click!
  for i, dt in [-1.10, -0.52]:
    let nm = if (i and 1) == 0: "footstep_wood_1" else: "footstep_wood_2"
    playAtomTrajectory(mixer.bus(ChippedConsoleBus.offscreen), bank.atom(nm),
                       lampT + dt, 0.36 + 0.14 * float64(i), [0.68 - 0.12 * float64(i)], [0.98],
                       0.28, loHz = 65.0, hiHz = 2400.0 + 700.0 * float64(i), attackSec = 0.003, tailSec = 0.07)
  playAtomTrajectory(mixer.bus(ChippedConsoleBus.offscreen), bank.atom("parquet_creak_1"),
                     lampT - 0.46, 0.22, [0.54], [0.96],
                     0.38, loHz = 140.0, hiHz = 2600.0, attackSec = 0.015, tailSec = 0.09)
  for i, dt in [0.45, 0.98]:
    let nm = if (i and 1) == 0: "footstep_wood_2" else: "footstep_wood_1"
    playAtomTrajectory(mixer.bus(ChippedConsoleBus.offscreen), bank.atom(nm),
                       lampT + dt, 0.38 + 0.08 * float64(i), [0.44 - 0.16 * float64(i)], [1.00],
                       0.28, loHz = 65.0, hiHz = 3000.0, attackSec = 0.003, tailSec = 0.07)

  mixer.triggerRecipe(bank, mugSetdown, tSec = dawn + 1.65, pan = 0.02, levelDb = -1.5, variation = 0)

  let mix = mixer.renderMix(chippedAudioPlan, seed = 482'u64)
  writeWav24(mix, outPath)
  printSoundMixReport(mix, chippedAudioPlan, ChippedConsoleBusNames)
  echo "Wrote ", outPath
