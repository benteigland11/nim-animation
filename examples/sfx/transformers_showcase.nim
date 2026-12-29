## Transformers & Articulated Transforming Rig Physical Acoustics Showcase (Nim)
##
## Built declaratively on top of `cg/universal_transform_acoustics_nim`:
##   1) Heavy Autobot-class Hero Vehicle <-> Robot transformation (3.2s unfold + 2.8s fold)
##   2) Agile Scout-class rapid transformation (bright high-speed servos + tight morph)
##   3) Physics-synced Kestrel (`examples/cafe/scout_bot.nim`) 7.0s unfold/fold soundtrack,
##      plus `--motors-json <motors.json> <out.wav>` CLI bridge for direct `scout_bot_player` pairing!

import std/[json, math, os, streams, strutils]
import ../../cg/universal_transform_acoustics_nim/src/transform_acoustics_lib

# 1. Heavy Prime-class multi-ton transforming rig
defineMech HeavyPrimeMech:
  massScale = 1.65
  metalBrightness = 0.96
  servoBaseHz = 195.0
  servoGain = 0.86
  ratchetPitchScale = 0.92
  ratchetGain = 0.95
  plateGain = 1.05
  scrapeGain = 0.78
  pneumaticGain = 0.92
  subWeight = 1.15
  morphGain = 0.92
  roomWet = 0.24
  roomDecay = 0.50

# 2. Agile Scout-class fast transforming robot
defineMech AgileScoutMech:
  massScale = 0.68
  metalBrightness = 1.28
  servoBaseHz = 340.0
  servoGain = 0.92
  ratchetPitchScale = 1.18
  ratchetGain = 0.96
  plateGain = 0.92
  scrapeGain = 0.72
  pneumaticGain = 0.75
  subWeight = 0.72
  morphGain = 0.96
  roomWet = 0.20
  roomDecay = 0.44

# 3. Kestrel precision articulated inspection pod (`examples/cafe/scout_bot.nim`)
defineMech KestrelPodMech:
  massScale = 0.88
  metalBrightness = 1.16
  servoBaseHz = 275.0
  servoGain = 0.88
  ratchetPitchScale = 1.08
  ratchetGain = 0.92
  plateGain = 0.96
  scrapeGain = 0.66
  pneumaticGain = 0.84
  subWeight = 0.78
  morphGain = 0.68
  roomWet = 0.22
  roomDecay = 0.48

proc writeWav16(path: string, pcm: StereoPcm) =
  let n = pcm.left.len
  let dataBytes = uint32(n * 4)
  let riffBytes = uint32(36 + dataBytes)
  var fs = newFileStream(path, fmWrite)
  if fs.isNil:
    raise newException(IOError, "Cannot open WAV for writing: " & path)
  fs.write("RIFF")
  fs.write(riffBytes)
  fs.write("WAVEfmt ")
  fs.write(16'u32)
  fs.write(1'u16)
  fs.write(2'u16)
  fs.write(uint32(pcm.sampleRate))
  fs.write(uint32(pcm.sampleRate * 4))
  fs.write(4'u16)
  fs.write(16'u16)
  fs.write("data")
  fs.write(dataBytes)
  for i in 0 ..< n:
    let l16 = int16(clamp(round(pcm.left[i] * 32767.0), -32767.0, 32767.0))
    let r16 = int16(clamp(round(pcm.right[i] * 32767.0), -32767.0, 32767.0))
    fs.write(l16)
    fs.write(r16)
  fs.close()

func makeBellPulse(tStart, tEnd, peakSpeed: float64, samples: var seq[JointSample]) =
  ## Smooth physical hinge velocity profile matching a `driveHinge` torque move.
  let nPts = 20
  for k in 0 .. nPts:
    let u = float64(k) / float64(nPts)
    let t = tStart + (tEnd - tStart) * u
    # Asymmetric acceleration + cushioned end-stop deceleration
    let v = peakSpeed * sin(PI * pow(u, 0.85))
    samples.add JointSample(timeSec: t, speedRadS: max(0.0, v))

proc buildKestrelScheduleTracks(): seq[JointTrack] =
  ## Exact 168-frame (7.0s @ 48 kHz) `podRig` hinge schedule from `examples/cafe/scout_bot.nim`!
  # Tick(48000) == 1.0 second
  let defs = [
    ("guard_l", -0.52, msArmorPanel, 0.965, @[(0.30, 1.00, 3.8), (5.85, 6.60, 3.6)]),
    ("guard_r",  0.52, msArmorPanel, 1.032, @[(0.31, 1.01, 3.8), (5.86, 6.61, 3.6)]),
    ("wing_l",  -0.68, msHeavyChassis, 0.972, @[(0.85, 1.90, 2.9), (2.95, 3.40, 1.6), (4.05, 4.95, 1.7), (5.05, 6.10, 2.8)]),
    ("wing_r",   0.68, msHeavyChassis, 1.028, @[(0.86, 1.91, 2.9), (2.96, 3.41, 1.6), (4.06, 4.96, 1.7), (5.06, 6.11, 2.8)]),
    ("tip_l",   -0.82, msSmallPin, 0.958, @[(1.425, 2.35, 3.4), (4.55, 5.475, 3.3)]),
    ("tip_r",    0.82, msSmallPin, 1.044, @[(1.435, 2.36, 3.4), (4.56, 5.485, 3.3)]),
    ("sensor",   0.00, msArmorPanel, 1.000, @[(1.75, 2.70, 3.5), (4.10, 4.925, 3.4)])
  ]
  for (name, pan, sc, pr, moves) in defs:
    var pts: seq[JointSample] = @[JointSample(timeSec: 0.0, speedRadS: 0.0)]
    for (s, e, pk) in moves:
      pts.add JointSample(timeSec: max(0.0, s - 0.01), speedRadS: 0.0)
      makeBellPulse(s, e, pk, pts)
      pts.add JointSample(timeSec: e + 0.01, speedRadS: 0.0)
    pts.add JointSample(timeSec: 7.0, speedRadS: 0.0)
    result.add JointTrack(name: name, pan: pan, scale: sc, pitchRatio: pr, samples: pts)

proc renderFromMotorsJson(jsonPath, outWav: string) =
  ## Direct physics bridge for `examples/cafe/scout_bot_player.nim` (`motors.json` -> stereo WAV)!
  let root = parseJson(readFile(jsonPath))
  let sr = root["rate"].getInt(48000)
  let totalSec = float64(root["samples"].getInt(336000)) / float64(sr)
  var tracks: seq[JointTrack] = @[]
  var idx = 0
  for key, arr in root["controls"].pairs:
    let pan = if key.endsWith("_l") or key.contains("left"): -0.60
              elif key.endsWith("_r") or key.contains("right"): 0.60
              else: 0.0
    let sc = if key.startsWith("wing"): msHeavyChassis
             elif key.startsWith("tip"): msSmallPin
             else: msArmorPanel
    let pr = 0.96 + 0.015 * float64(idx mod 6)
    var pts: seq[JointSample] = @[]
    for item in arr:
      let t = item[0].getFloat() / float64(sr)
      let spd = abs(item[1].getFloat())
      pts.add JointSample(timeSec: t, speedRadS: spd)
    tracks.add JointTrack(name: key, pan: pan, scale: sc, pitchRatio: pr, samples: pts)
    inc idx
  var pcm = synthesizeFromRigTracks(KestrelPodMech, tracks, totalSec, sr, speedThreshold = 0.18,
                                    morphOnStages = true, seed = 853'u64)
  normalizePeak(pcm, 0.84)
  writeWav16(outWav, pcm)
  echo "Rendered physics-driven rig audio: ", outWav, " (", round(totalSec, 2), "s from ", tracks.len, " joints)"

when isMainModule:
  if paramCount() >= 3 and paramStr(1) == "--motors-json":
    renderFromMotorsJson(paramStr(2), paramStr(3))
    quit(0)

  let outDir = if paramCount() >= 1: paramStr(1) else: "."
  createDir(outDir)

  # 1) Heavy Prime-Class Hero Transformation (Vehicle -> Robot Unfold, then Robot -> Vehicle Fold)
  transformSequence HeavyHeroDemo, HeavyPrimeMech:
    # --- ACT 1: Vehicle -> Robot Unfold (0.00s .. 2.75s) ---
    latch 0.02, msSmallPin, -0.45, 0.82, 2
    latch 0.07, msSmallPin,  0.45, 0.82, 2
    pneumatic 0.09, 0.34, 0.0, 0.95
    latch 0.16, msArmorPanel, -0.30, 0.95, 2
    servo 0.14, 0.72, 145.0, 480.0, -0.50, 0.92, true
    servo 0.18, 0.74, 155.0, 510.0,  0.50, 0.92, true
    scrape 0.24, 0.52, 380.0, 1180.0, -0.35, 0.82
    # Iconic 5-pulse ascending Cybertronian morph fused into the steel unfolding!
    morph 0.34, 0.82, true, 5, 0.0, 0.92
    ratchet 0.82, 0.48, 32.0, 88.0, 0.42, 0.88
    latch 0.96, msArmorPanel, 0.38, 0.90, 2
    servo 1.05, 0.68, 220.0, 690.0, 0.25, 0.88, true
    scrape 1.15, 0.46, 520.0, 1480.0, 0.30, 0.78
    latch 1.38, msSmallPin, -0.55, 0.84, 3
    latch 1.54, msArmorPanel, -0.20, 0.96, 2
    servo 1.62, 0.64, 420.0, 880.0, -0.25, 0.85, true
    scrape 1.82, 0.44, 680.0, 1850.0, 0.22, 0.82
    pneumatic 1.88, 0.38, -0.30, 0.92
    ratchet 1.90, 0.36, 78.0, 32.0, 0.15, 0.96
    # Heavy chest/chassis lock-in impact + visor/head final snap!
    latch 2.24, msHeavyChassis, 0.0, 1.15, 2
    subLock 2.24, 0.0, 1.15
    latch 2.44, msSmallPin, 0.10, 0.92, 2
    pneumatic 2.46, 0.36, 0.0, 0.80

    # --- ACT 2: Robot -> Vehicle Compact Fold-Down (3.85s .. 6.25s) ---
    pneumatic 3.85, 0.28, 0.20, 0.88
    latch 3.92, msSmallPin, 0.0, 0.85, 2
    servo 3.96, 0.76, 740.0, 220.0, -0.45, 0.90, true
    servo 4.00, 0.78, 710.0, 205.0,  0.45, 0.90, true
    scrape 4.08, 0.50, 1380.0, 420.0, 0.35, 0.84
    # Iconic 5-pulse descending morph for compact vehicle nesting!
    morph 4.18, 0.84, false, 5, 0.0, 0.96
    ratchet 4.78, 0.48, 84.0, 26.0, -0.35, 0.92
    latch 4.98, msArmorPanel, -0.35, 0.96, 2
    servo 5.04, 0.62, 480.0, 140.0, 0.20, 0.88, true
    scrape 5.20, 0.46, 1100.0, 360.0, -0.25, 0.80
    latch 5.38, msArmorPanel, 0.35, 0.95, 2
    latch 5.64, msHeavyChassis, 0.0, 1.12, 2
    subLock 5.64, 0.0, 1.10
    pneumatic 5.70, 0.44, 0.0, 0.94

  var heavyPcm = synthesizeTransform(HeavyPrimeMech, HeavyHeroDemo, sampleRate = 48000, tailSec = 0.55, seed = 200701'u64)
  normalizePeak(heavyPcm, 0.84)
  writeWav16(outDir / "tf_heavy_hero_v2.wav", heavyPcm)

  # 2) Agile Scout-Class Rapid Unfold + Fold (~4.3s)
  transformSequence AgileScoutDemo, AgileScoutMech:
    # Fast Unfold (0.02s .. 1.25s)
    latch 0.02, msSmallPin, -0.40, 0.85, 2
    servo 0.04, 0.52, 320.0, 980.0, -0.35, 0.92, true
    morph 0.10, 0.68, true, 6, 0.0, 0.96
    scrape 0.22, 0.34, 720.0, 2100.0, 0.38, 0.78
    servo 0.55, 0.49, 520.0, 1200.0, 0.40, 0.88, true
    ratchet 0.70, 0.34, 92.0, 38.0, -0.25, 0.96
    latch 1.02, msArmorPanel, 0.0, 1.10, 2
    subLock 1.02, 0.0, 0.90
    pneumatic 1.05, 0.24, 0.15, 0.82
    latch 1.18, msSmallPin, 0.0, 0.88, 2

    # Fast Fold (2.35s .. 3.55s)
    pneumatic 2.35, 0.18, -0.15, 0.76
    servo 2.38, 0.54, 1080.0, 310.0, 0.35, 0.92, true
    morph 2.44, 0.66, false, 6, 0.0, 0.98
    scrape 2.58, 0.36, 1950.0, 620.0, -0.35, 0.82
    ratchet 2.92, 0.34, 92.0, 30.0, 0.25, 0.94
    latch 3.24, msArmorPanel, 0.0, 1.06, 2
    subLock 3.24, 0.0, 0.86
    pneumatic 3.27, 0.28, 0.0, 0.84

  var scoutPcm = synthesizeTransform(AgileScoutMech, AgileScoutDemo, sampleRate = 48000, tailSec = 0.48, seed = 200702'u64)
  normalizePeak(scoutPcm, 0.84)
  writeWav16(outDir / "tf_agile_scout_v2.wav", scoutPcm)

  # 3) Physics-Synced Kestrel (`examples/cafe/scout_bot.nim`) 7.0s Unfold & Fold (pure machined hardware!)
  let kestrelTracks = buildKestrelScheduleTracks()
  var kestrelPcm = synthesizeFromRigTracks(KestrelPodMech, kestrelTracks, totalSec = 7.0,
                                           sampleRate = 48000, speedThreshold = 0.22,
                                           morphOnStages = false, seed = 853'u64)
  normalizePeak(kestrelPcm, 0.84)
  writeWav16(outDir / "tf_kestrel_pod_synced_v2.wav", kestrelPcm)

  echo "Rendered Transformers SFX in ", outDir,
       " (heavy=", round(float64(heavyPcm.left.len)/48000.0, 2),
       "s, scout=", round(float64(scoutPcm.left.len)/48000.0, 2),
       "s, kestrel=", round(float64(kestrelPcm.left.len)/48000.0, 2), "s)"
