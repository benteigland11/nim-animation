## Table for Two — 100% Copyright-Free Studio CC0 Foley & Narrative Dialogue Rescore
## (`sculpt/soundmix` + verified BigSoundBank CC0 1.0 studio Foley).
##
## Reads the exact sample-locked 18-line performance in `build/dinner_date/full_audio/reading.json`
## (`0.wav..17.wav`), preserves exact lip-sync timestamps, and replaces ALL foley and bistro
## ambience with 100% verified CC0 1.0 studio recordings (`loadCc0SoundBank()` via `ingest_cc0.py`):
##   - `voices` hero bus: active-window BS.1770 LUFS consistency + intimate room glue (`reverbSend: 0.42`)
##     + perspective-matched waiter EQ/send so Marcel sounds standing over the table!
##   - `toast` hero bus: real crystal red wineglass cheers clink (`wine_glass_toast`) right at `toastClinkSec`
##   - `foley` detail bus: real dress-shoe footsteps on parquet/wood with genuine distance attenuation
##     and low-pass roll-off, real porcelain plate + cutlery setdown, real wooden chair creaks & cloth shifts
##   - `ambience` bed bus: continuous non-repeating real French restaurant walla (`bistro_walla_1/2`)
##     with gentle ducking so the 2.6 s awkward silence breathes naturally without noise-gate pumping
##
## Usage:
##   nim c -r -d:release --path:src --path:. examples/dinner_date/full_rescore.nim \
##     build/dinner_date/full_audio build/dinner_date/Table-for-Two-Rescore.wav

import std/[json, math, os, strutils, tables]
import sculpt/soundmix

# 1. Mixing Console & Dialogue-First Volume Hierarchy
soundMix BistroConsole:
  bus ambience:
    role: bed
    band: 65..4200
    reverbSend: 0.35

  bus foley:
    role: detail
    trimDb: 1.0
    reverbSend: 0.70

  # Dialogue hero bus: consistent intimate speech loudness + warm room glue so voices sit in the bistro!
  bus voices:
    role: hero
    targetLufs: -13.2
    presence 2200..4600, 1.4
    softClipCeiling: 0.84
    overlapLeveling: true
    reverbSend: 0.54

  # Hero story punctuation: real studio crystal red wineglass cheers clink!
  bus toast:
    role: hero
    targetLufs: -13.5
    softClipCeiling: 0.84
    reverbSend: 0.82

  # Gentle, natural ducking & carving (avoids pumping/wind-surge during the 2.6s awkward silence!)
  ducking:
    whenActive voices:
      duck [ambience], db = -2.2, attackMs = 70, holdMs = 140, releaseMs = 420
      carve [ambience], band = 350..3200, db = -3.8, attackMs = 55, releaseMs = 340
    whenActive toast:
      duck [ambience, foley], db = -3.5, attackMs = 30, holdMs = 90, releaseMs = 280

  space:
    preset: room
    wet: 0.21
    decay: 0.38
    band: 160..4400

  master:
    bedLufs: -25.5
    bedHeadroomDb: -2.0
    decayExpansion: false
    ceilingDb: -1.5
    fadeInMs: 60.0
    fadeOutMs: 220.0

# 2. Studio-Recorded CC0 1.0 Bistro Foley Recipes (constant natural pitch — zero bounce!)
soundRecipe plateSetdown(BistroConsole):
  layer "cloth_rustle_2":
    bus: foley
    at: 0.0
    gainDb: -12.0
    pitch: [0.96]
    span: 0.30
    band: 260..3800
    attack: 0.02
    tail: 0.09
  layer "plate_setdown_2":
    bus: foley
    at: 0.025
    gainDb: -3.5
    pitch: [0.98]
    span: 0.48
    band: 90..5600
    attack: 0.004
    tail: 0.12
  layer "cutlery_plate":
    bus: foley
    at: 0.055
    gainDb: -10.5
    pitch: [1.0]
    span: 0.36
    band: 380..6200
    attack: 0.004
    tail: 0.12

soundRecipe laughShift(BistroConsole):
  layer ["cloth_rustle_1", "cloth_rustle_2"]:
    bus: foley
    at: 0.0
    gainDb: -6.5
    pitch: [1.0]
    span: 0.40
    band: 240..4400
    attack: 0.02
    tail: 0.10
  layer ["chair_creak_1", "parquet_creak_1"]:
    bus: foley
    at: 0.14
    gainDb: -7.5
    pitch: [0.98]
    span: 0.44
    band: 140..2400
    attack: 0.02
    tail: 0.10

# 3. 5-Act Narrative Sound Story (matching the exact 92.08 s film structure!)
const bistroStory* = soundStory(BistroConsole, "Table for Two"):
  beat "banter", 0.0..33.37:
    posture: driving
    perspective: close
    lead: voices
    support: [foley, ambience]
    plant: "crystal_shimmer"
    note: "Warm table banter between Lucas and Claire in a real Friday-night bistro"

  beat "service", 33.37..52.21:
    posture: building
    perspective: medium
    prelap: 0.18
    lead: voices
    support: [foley, ambience]
    note: "Marcel approaches from right with real distance fade, sets down porcelain dessert plate"

  beat "awkwardSilence", 52.21..54.81:
    posture: intimate
    perspective: close
    carry: 0.20
    lead: ambience
    support: [foley]
    swell ambience, db = 1.2, over = 1.2
    note: "2.6 s silent comedy pause: steady restaurant walla & quiet sleeve shift carry the joke"

  beat "recovery", 54.81..72.00:
    posture: driving
    perspective: close
    lead: voices
    support: [foley, ambience]
    note: "Couple recovers; Marcel turns and fades naturally back into the dining room"

  beat "toast", 72.00..92.083333:
    posture: payoff
    perspective: close
    prelap: 0.10
    breath 0.04, -5.0, 17.92
    lead: toast
    support: [voices, foley, ambience]
    payoff: "crystal_shimmer"
    note: "Bright laughs build to the crisp real crystal wineglass cheers clink"

proc placeWaiterWalk(mixer: var SoundMixer, bank: SoundBank,
                     tStart, tEnd, panStart, panEnd, dbStart, dbEnd,
                     hiStartHz, hiEndHz: float64,
                     nSteps = 4, varOffset = 0) =
  ## Places real dress-shoe parquet/wood footsteps with genuine distance attenuation & air roll-off!
  let span = max(0.4, tEnd - tStart)
  let steps = ["footstep_parquet_1", "footstep_wood_1", "footstep_parquet_2", "footstep_wood_2"]
  for k in 0 ..< nSteps:
    let u = if nSteps > 1: float64(k) / float64(nSteps - 1) else: 0.5
    let t = tStart + span * (0.08 + 0.84 * u)
    let p = panStart + (panEnd - panStart) * u
    let g = dbToGain(dbStart + (dbEnd - dbStart) * u)
    let hiHz = hiStartHz + (hiEndHz - hiStartHz) * u
    let nm = steps[(varOffset + k) mod steps.len]
    playAtomTrajectory(mixer.bus(BistroConsoleBus.foley), bank.atom(nm),
                       t, g * 0.28, [p], [0.98 + 0.03 * float64(k mod 2)],
                       0.24, loHz = 65.0, hiHz = hiHz, attackSec = 0.005, tailSec = 0.07)
    playAtomTrajectory(mixer.bus(BistroConsoleBus.foley), bank.atom("cloth_rustle_2"),
                       t + 0.03, g * 0.06, [p], [0.98],
                       0.22, loHz = 300.0, hiHz = min(3400.0, hiHz + 800.0), attackSec = 0.02, tailSec = 0.07)

proc lineLaughTime(ln: JsonNode, fallbackFrac = 0.10): float64 =
  if ln.hasKey("laughPuffs") and ln["laughPuffs"].kind == JArray and ln["laughPuffs"].len > 0:
    return ln["laughPuffs"][0]["onsetSec"].getFloat
  ln["startSec"].getFloat + fallbackFrac * ln["durationSec"].getFloat

when isMainModule:
  let audioDir = if paramCount() >= 1: paramStr(1) else: "build/dinner_date/full_audio"
  let outPath = if paramCount() >= 2: paramStr(2) else: "build/dinner_date/Table-for-Two-Rescore.wav"
  createDir(outPath.parentDir)

  let score = parseJson(readFile(audioDir / "reading.json"))
  let nSamples = score["samples"].getInt
  let totalSec = float64(nSamples) / 48000.0
  let bank = loadCc0SoundBank()
  var mixer = newSoundMixer(BistroConsole, durationSec = totalSec, sampleRate = 48000)

  # 1. Dialogue Hero Bus: place all 18 lines at exact sample-locked lip-sync positions
  var byId = initTable[string, JsonNode]()
  for i, ln in score["lines"].getElems():
    let lid = ln.getOrDefault("lineId").getStr("")
    if lid.len > 0: byId[lid] = ln
    let wavName = ln.getOrDefault("wavFile").getStr($i & ".wav")
    let wavPath = audioDir / wavName
    let atom = sound_story_lib.loadWavAtom("line_" & $i, wavPath)
    let role = ln["role"].getStr.toLowerAscii
    # Perspective-matched vocal conditioning: Marcel is standing slightly off-mic over the table
    let hiCut = if role == "marcel": 7800.0 else: 13500.0
    let loCut = if role == "marcel": 115.0 else: 85.0
    let shaped = filterBandMono(atom.samples, loCut, hiCut, 48000.0)
    let pan = if role == "lucas": -0.24 elif role == "claire": 0.24 else: 0.14
    let revScale = if role == "marcel": 1.65 else: 1.00
    let startSec = float64(ln["start"].getInt) / 48000.0
    mixer.placeHeroClip("voices", startSec, shaped, panCurve = @[pan],
                        attackSec = 0.004, tailSec = 0.015, reverbScale = revScale)

  # 2. Real French Bistro Dining Room Ambience (24s + 24s alternating real studio restaurant walla!)
  var tAmb = 0.0
  var aIdx = 0
  while tAmb < totalSec:
    let nm = if (aIdx and 1) == 0: "bistro_walla_1" else: "bistro_walla_2"
    let side = if (aIdx and 1) == 0: -0.18 else: 0.18
    let span = min(22.5, totalSec - tAmb + 0.5)
    playAtomTrajectory(mixer.bus(BistroConsoleBus.ambience), bank.atom(nm),
                       tAmb, 0.11, [side, -side], [1.0],
                       span, loHz = 70.0, hiHz = 3600.0, attackSec = 0.90, tailSec = 0.95)
    tAmb += 20.5
    inc aIdx

  let marcelEnter = score["marcelEnterSec"].getFloat
  let marcelStop = score["marcelStopSec"].getFloat
  let dessertTouch = score["dessertTouchdownSec"].getFloat
  let awkStart = score["awkwardPauseStartSec"].getFloat
  let awkEnd = score["awkwardPauseEndSec"].getFloat
  let marcelDepart = score["marcelDepartStartSec"].getFloat
  let marcelExit = score["marcelExitSec"].getFloat
  let toastClink = score["toastClinkSec"].getFloat

  # Subtle off-axis distant glassware/cutlery touches in the dining room (avoiding hero moments)
  for k, tDist in [11.2, 28.4, 67.8, 82.4]:
    if abs(tDist - dessertTouch) > 2.2 and abs(tDist - toastClink) > 2.2:
      let side = if (k and 1) == 0: -0.78 else: 0.76
      let nm = if (k and 1) == 0: "glass_on_table" else: "cutlery_plate"
      playAtomTrajectory(mixer.bus(BistroConsoleBus.ambience), bank.atom(nm),
                         tDist, 0.025, [side], [0.96],
                         0.36, loHz = 320.0, hiHz = 2600.0, attackSec = 0.004, tailSec = 0.08)

  # 3. Choreographed Studio CC0 Foley Cues with Authentic Perspective
  # Marcel approaches from distant right (-15 dB, 1300 Hz) to table (-5 dB, 2800 Hz)
  placeWaiterWalk(mixer, bank, marcelEnter, marcelStop, 0.72, 0.14, -15.0, -5.5, 1300.0, 2800.0, nSteps = 4, varOffset = 0)
  mixer.triggerRecipe(bank, plateSetdown, tSec = dessertTouch, pan = 0.06, levelDb = -1.5, variation = 0)

  if byId.hasKey("F01"):
    playAtomTrajectory(mixer.bus(BistroConsoleBus.foley), bank.atom("cloth_rustle_2"),
                       byId["F01"]["startSec"].getFloat + 0.45, 0.11, [-0.28], [0.98],
                       0.36, loHz = 260.0, hiHz = 4200.0, attackSec = 0.02, tailSec = 0.08)
  if byId.hasKey("F06"):
    mixer.triggerRecipe(bank, laughShift, tSec = lineLaughTime(byId["F06"]), pan = 0.28, levelDb = -2.5, variation = 0)

  # Subtle linen sleeve shift in the middle of the 2.6 s awkward silence
  let tAwkShift = awkStart + 0.44 * (awkEnd - awkStart)
  playAtomTrajectory(mixer.bus(BistroConsoleBus.foley), bank.atom("cloth_rustle_1"),
                     tAwkShift, 0.075, [-0.24], [0.96], 0.36, loHz = 260.0, hiHz = 3600.0,
                     attackSec = 0.03, tailSec = 0.10)

  # Marcel pivots and fades progressively back into the dining room (-6 dB -> -19 dB, 2600 -> 1000 Hz)
  playAtomTrajectory(mixer.bus(BistroConsoleBus.foley), bank.atom("cloth_rustle_1"),
                     marcelDepart, 0.095, [0.12, 0.28], [1.0], 0.32, loHz = 280.0, hiHz = 3800.0,
                     attackSec = 0.02, tailSec = 0.08)
  placeWaiterWalk(mixer, bank, marcelDepart + 0.08, marcelExit, 0.14, 0.78, -6.0, -19.0, 2600.0, 1000.0, nSteps = 4, varOffset = 2)

  if byId.hasKey("F16"):
    mixer.triggerRecipe(bank, laughShift, tSec = lineLaughTime(byId["F16"]), pan = 0.28, levelDb = -2.5, variation = 1)
  if byId.hasKey("F17"):
    playAtomTrajectory(mixer.bus(BistroConsoleBus.foley), bank.atom("cloth_rustle_2"),
                       byId["F17"]["startSec"].getFloat + 0.35, 0.11, [-0.26], [0.98],
                       0.36, loHz = 260.0, hiHz = 4200.0, attackSec = 0.02, tailSec = 0.08)

  # 4. Hero Payoff: REAL Studio Crystal Red Wineglass Cheers Clink right at `toastClinkSec`!
  mixer.placeHeroClip("toast", toastClink, bank.atom("wine_glass_toast").samples,
                      panCurve = @[0.0], attackSec = 0.002, tailSec = 0.12, reverbScale = 1.25)

  let mix = mixer.renderMix(bistroStory, seed = 409'u64)
  writeWav24(mix, outPath)
  printSoundMixReport(mix, bistroStory, BistroConsoleBusNames)
  echo "Wrote ", outPath
