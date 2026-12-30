## Offline demonstration of universal-sound-story-nim:
## Declares a typed mixing console, a multi-layer compound sound recipe, and a
## 4-beat narrative sound story, renders a 48 kHz stereo mix, and prints audit telemetry.

import std/[math, strutils]
import sound_story_lib

proc synthAtom(name: string, durSec, freqHz: float64, seed = 101'u64): SoundAtom =
  let sr = 48000
  let n = int(round(durSec * float64(sr)))
  var samples = newSeq[float64](n)
  var s = seed
  for i in 0 ..< n:
    s = s xor (s shl 13)
    s = s xor (s shr 7)
    s = s xor (s shl 17)
    let rnd = (float64(s and 0xFFFF'u64) / 32768.0) - 1.0
    let t = float64(i) / float64(sr)
    samples[i] = (0.5 * sin(2.0 * PI * freqHz * t) + 0.5 * rnd) * exp(-t / max(0.06, durSec * 0.4))
  SoundAtom(name: name, sampleRate: sr, samples: samples)

soundMix CinemaConsole:
  bus ambience:
    role: bed
    band: 60..7800
    reverbSend: 0.70
  bus motion:
    role: action
    trimDb: 1.5
    presence 800..4800, 3.0
    reverbSend: 0.90
  bus hits:
    role: impact
    trimDb: 2.0
    reverbSend: 1.30
  bus detail:
    role: detail
    reverbSend: 0.80
  bus hero:
    role: hero
    targetLufs: -6.0
    reverbSend: 0.45

  ducking:
    whenActive hero:
      duck [ambience, motion, hits, detail], db = -7.0, attackMs = 60, holdMs = 80, releaseMs = 220
    preImpact hits:
      duck [motion, ambience], db = -5.5, preMs = 60, holdMs = 55, releaseMs = 160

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

soundRecipe impactBurst(CinemaConsole):
  layer "metal_hit":
    bus: hits
    at: 0.0
    gainDb: -3.5
    pitch: [1.05, 0.80]
    span: 0.34
    band: 400..8200
  scatter ["debris_a", "debris_b"]:
    bus: detail
    count: 5
    at: 0.05
    window: 0.50
    curve: 1.3
    gainDb: -11.0
    fadeDb: -7.0
    spread: 0.15..0.45
    pitch: [0.92, 0.60]
    band: 500..6500
  subPunch:
    bus: hits
    startHz: 60.0
    endHz: 34.0
    decay: 0.07
    gainDb: -8.0

const storyPlan = soundStory(CinemaConsole, "OfflineDemo"):
  beat "setup", 0.0..1.4:
    posture: driving
    perspective: medium
    lead: motion
    support: [ambience]
    plant: "pulse"
  beat "impact", 1.4..2.8:
    posture: climax
    perspective: wide
    breath 0.06, -8.5, 0.0
    lead: hits
    support: [detail]
    recede: [ambience]
    payoff: "pulse"
  beat "payoff", 2.8..4.0:
    posture: payoff
    perspective: close
    prelap: 0.08
    lead: hero
    recede: [ambience, motion]
  beat "settle", 4.0..5.2:
    posture: aftermath
    perspective: close
    carry: 0.25
    lead: ambience
    support: [detail]
    drop: [motion]
    swell ambience, db = 7.5, over = 0.8

var bank = newSoundBank()
bank.registerAtom synthAtom("metal_hit", 0.45, 760.0, 11'u64)
bank.registerAtom synthAtom("debris_a", 0.25, 1900.0, 29'u64)
bank.registerAtom synthAtom("debris_b", 0.25, 2700.0, 37'u64)
bank.registerAtom synthAtom("amb_bed", 5.5, 180.0, 59'u64)
bank.registerAtom synthAtom("hero_cue", 1.0, 520.0, 71'u64)

var mixer = newSoundMixer(CinemaConsole, durationSec = 5.2, sampleRate = 48000)
playAtomTrajectory(mixer.buses["ambience"], bank.atoms["amb_bed"], 0.0, 0.14, [0.0], [1.0], 5.2, 60.0, 7500.0)
playAtomTrajectory(mixer.buses["motion"], bank.atoms["debris_a"], 0.1, 0.10, [-0.3, 0.3], [0.7, 1.1], 1.3, 120.0, 4600.0)
mixer.triggerRecipe(bank, impactBurst, tSec = 1.60, pan = -0.1, levelDb = -1.0)
playAtomTrajectory(mixer.buses["hero"], bank.atoms["hero_cue"], 2.85, 0.25, [-0.3, 0.3], [0.75, 1.30], 1.0, 120.0, 7800.0)
mixer.markHeroWindow("hero", 2.82, 3.88)

let mix = mixer.renderMix(storyPlan)
let audit = auditMix(mix)
echo formatSoundReport(storyPlan, CinemaConsoleBusNames)
echo "Audit: passed=", audit.passed, " peak=", formatFloat(audit.peakDbfs, ffDecimal, 2),
     " dBFS lufs=", formatFloat(audit.integratedLufs, ffDecimal, 2),
     " span=", formatFloat(audit.dynamicSpanDb, ffDecimal, 1), " dB"
for ba in auditBeats(mix, storyPlan):
  echo "  beat ", ba.name, ": activeLufs=", formatFloat(ba.activeLufs, ffDecimal, 2),
       " peak=", formatFloat(ba.peakDbfs, ffDecimal, 2), " dBFS"
