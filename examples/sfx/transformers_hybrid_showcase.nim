## Hybrid Real-Foley + Nim Physics Transformers & Kestrel Showcase!
##
## Uses `cg/universal_foley_sampler_nim` to drive 22 REAL CC/Public-Domain recorded
## hardware atoms (`departments/sound-design/foley_lib/mech/`): real garage steel ratchets,
## real hydraulic elevator motors & relays, real metal clangs & dropped steel bolts, real
## door/latch slams, real compressed-air pneumatic blasts, and pitched-down lock impacts —
## layered with cubic Hermite varispeed, granular velocity tracking, and stereo bay reflections!
##
## Usage:
##   transformers_hybrid_showcase <atomDir> <outDir>
##   transformers_hybrid_showcase --motors-json <atomDir> <motors.json> <out.wav>

import std/[json, math, os, streams, strutils]
import ../../cg/universal_foley_sampler_nim/src/foley_sampler_lib

# Compile-time catalog binding: validates every MechAtom name & profile field before compiling!
bindFoleyCatalog(MechAtom, staticRead("../../departments/sound-design/foley_lib/mech/manifest.json"))

proc writeWav16(path: string, pcm: StereoPcm) =
  let n = pcm.left.len
  let dataBytes = uint32(n * 4)
  let riffBytes = uint32(36 + dataBytes)
  var fs = newFileStream(path, fmWrite)
  if fs.isNil:
    raise newException(IOError, "Cannot open WAV for writing: " & path)
  fs.write("RIFF"); fs.write(riffBytes); fs.write("WAVEfmt ")
  fs.write(16'u32); fs.write(1'u16); fs.write(2'u16)
  fs.write(uint32(pcm.sampleRate)); fs.write(uint32(pcm.sampleRate * 4))
  fs.write(4'u16); fs.write(16'u16); fs.write("data"); fs.write(dataBytes)
  for i in 0 ..< n:
    let l16 = int16(clamp(round(pcm.left[i] * 32767.0), -32767.0, 32767.0))
    let r16 = int16(clamp(round(pcm.right[i] * 32767.0), -32767.0, 32767.0))
    fs.write(l16); fs.write(r16)
  fs.close()

proc loadMechBank(atomDir: string): FoleyBank =
  result = initBank()
  for kind, path in walkDir(atomDir):
    if kind == pcFile and path.endsWith(".wav"):
      let name = splitFile(path).name
      result.loadAtomIntoBank(name, path)

func makeBellPulse(tStart, tEnd, peakSpeed: float64, samples: var seq[RigJointSample]) =
  let nPts = 20
  for k in 0 .. nPts:
    let u = float64(k) / float64(nPts)
    let t = tStart + (tEnd - tStart) * u
    let v = peakSpeed * sin(PI * pow(u, 0.85))
    samples.add RigJointSample(timeSec: t, speedRadS: max(0.0, v))

proc buildKestrelRigTracks(): seq[RigJointTrack] =
  ## Exact 168-frame (7.0s @ 48 kHz) `podRig` hinge schedule from `examples/cafe/scout_bot.nim`!
  let defs = [
    ("guard_l", -0.52, false, 0.96, @[(0.30, 1.00, 3.8), (5.85, 6.60, 3.6)]),
    ("guard_r",  0.52, false, 1.04, @[(0.31, 1.01, 3.8), (5.86, 6.61, 3.6)]),
    ("wing_l",  -0.68, true,  0.92, @[(0.85, 1.90, 2.9), (2.95, 3.40, 1.6), (4.05, 4.95, 1.7), (5.05, 6.10, 2.8)]),
    ("wing_r",   0.68, true,  1.01, @[(0.86, 1.91, 2.9), (2.96, 3.41, 1.6), (4.06, 4.96, 1.7), (5.06, 6.11, 2.8)]),
    ("tip_l",   -0.82, false, 1.12, @[(1.425, 2.35, 3.4), (4.55, 5.475, 3.3)]),
    ("tip_r",    0.82, false, 1.20, @[(1.435, 2.36, 3.4), (4.56, 5.485, 3.3)]),
    ("sensor",   0.00, true,  1.05, @[(1.75, 2.70, 3.5), (4.10, 4.925, 3.4)])
  ]
  for (name, pan, heavy, pr, moves) in defs:
    var pts: seq[RigJointSample] = @[RigJointSample(timeSec: 0.0, speedRadS: 0.0)]
    for (s, e, pk) in moves:
      pts.add RigJointSample(timeSec: max(0.0, s - 0.01), speedRadS: 0.0)
      makeBellPulse(s, e, pk, pts)
      pts.add RigJointSample(timeSec: e + 0.01, speedRadS: 0.0)
    pts.add RigJointSample(timeSec: 7.0, speedRadS: 0.0)
    result.add RigJointTrack(name: name, pan: pan, pitchRatio: pr, isHeavy: heavy, samples: pts)

defineRigAtomProfile KestrelProfile, MechAtom:
  unlatchAtoms = @[faLatchSlamTight, faHandleCreakClick2, faMetalDropBolt]
  lockLightAtoms = @[faLatchSlamTight, faMetalClang2, faMetalClang4, faMetalDropBolt]
  lockHeavyAtoms = @[faHeavyDoorSlam1, faHydraulicClunk2, faMetalClang1, faHeavyDoorSlam2]
  pneumaticAtoms = @[faPneumaticBurst1, faPneumaticBurst2, faPneumaticBurst3]
  motorTextureAtom = faHydraulicMotorBed
  ratchetTextureAtom = faRatchetLoop
  baseRate = 1.05
  motorGain = 0.24
  ratchetGain = 0.22
  impactGain = 0.92
  pneumaticGain = 0.42
  roomWet = 0.14
  roomDecay = 0.36

proc renderFromMotorsJson(atomDir, jsonPath, outWav: string) =
  let bank = loadMechBank(atomDir)
  let root = parseJson(readFile(jsonPath))
  let sr = root["rate"].getInt(48000)
  let totalSec = float64(root["samples"].getInt(336000)) / float64(sr)
  var tracks: seq[RigJointTrack] = @[]
  var idx = 0
  for key, arr in root["controls"].pairs:
    let pan = if key.endsWith("_l") or key.contains("left"): -0.60
              elif key.endsWith("_r") or key.contains("right"): 0.60
              else: 0.0
    let heavy = key.startsWith("wing") or key == "sensor"
    let pr = 0.94 + 0.03 * float64(idx mod 6)
    var pts: seq[RigJointSample] = @[]
    for item in arr:
      pts.add RigJointSample(timeSec: item[0].getFloat() / float64(sr), speedRadS: abs(item[1].getFloat()))
    tracks.add RigJointTrack(name: key, pan: pan, pitchRatio: pr, isHeavy: heavy, samples: pts)
    inc idx
  var pcm = synthesizeRigFromAtoms(bank, KestrelProfile, tracks, totalSec, sr, speedThreshold = 0.18, seed = 853'u64)
  normalizePeak(pcm, 0.84)
  writeWav16(outWav, pcm)
  echo "Rendered hybrid real-foley rig WAV: ", outWav, " (", round(totalSec, 2), "s)"

when isMainModule:
  if paramCount() >= 4 and paramStr(1) == "--motors-json":
    renderFromMotorsJson(paramStr(2), paramStr(3), paramStr(4))
    quit(0)

  let atomDir = if paramCount() >= 1: paramStr(1) else: "departments/sound-design/foley_lib/mech"
  let outDir = if paramCount() >= 2: paramStr(2) else: "."
  createDir(outDir)
  let bank = loadMechBank(atomDir)

  # 1) HEAVY LIVE-ACTION TRANSFORMER HERO (Vehicle -> Robot Unfold + Robot -> Vehicle Fold)
  #    Every single sound is a REAL recorded mechanical atom varispeed-layered & spatialized in Nim!
  foleyCueSheet HeavyRealTransform, MechAtom:
    # === ACT 1: HEAVY VEHICLE -> ROBOT UNFOLD (0.00s .. 2.75s) ===
    # Chassis latches pop + pressurized hydraulic air-brake vent
    hit 0.00, "latch_slam_tight", 1.15, -0.45, 0.72
    hit 0.05, "latch_slam_tight", 0.95,  0.45, 0.75
    hitFiltered 0.08, "pneumatic_burst_1", 0.78, 0.10, 0.72, 9500.0, 400.0
    # Heavy hydraulic drive motor engages + stereo steel doors crack open
    sliceHit 0.10, "hydraulic_motor_bed", 0.88, -0.35, 0.42, 0.10, 1.85
    sliceHit 0.16, "hydraulic_motor_bed", 1.12,  0.35, 0.36, 0.65, 1.75
    hitFiltered 0.14, "heavy_door_slam_1", 0.62, -0.40, 0.92, 4200.0, 40.0
    hit 0.22, "ratchet_wrench_1", 0.78, -0.55, 0.85
    # Cascading interlocking steel plates, wrench ratchets & bolt clanks (ascending pitch = unfolding!)
    hit 0.38, "metal_clang_1", 0.58,  0.42, 0.88
    hit 0.46, "handle_creak_click_2", 0.82, -0.30, 0.78
    hit 0.54, "ratchet_wrench_2", 0.92,  0.50, 0.88
    hitFiltered 0.68, "hydraulic_clunk_1", 0.68, -0.25, 0.96, 3800.0, 35.0
    hit 0.78, "metal_clang_2", 0.74, -0.48, 0.86
    hit 0.92, "ratchet_wrench_3", 1.08,  0.45, 0.88
    hit 1.04, "metal_drop_bolt", 0.85,  0.30, 0.84
    hitFiltered 1.14, "heavy_door_slam_2", 0.72,  0.35, 0.95, 5200.0, 40.0
    # Upper torso, arms & shoulder armor snapping into position (faster, tighter pitch!)
    hit 1.28, "ratchet_wrench_4", 1.22, -0.42, 0.88
    hit 1.42, "metal_clang_3", 0.95,  0.38, 0.86
    hit 1.54, "latch_slam_tight", 1.28, -0.55, 0.82
    hit 1.64, "metal_clang_4", 1.12,  0.25, 0.84
    hitFiltered 1.72, "pneumatic_burst_2", 0.92, -0.30, 0.76, 9500.0, 450.0
    hit 1.78, "ratchet_wrench_1", 1.35,  0.20, 0.82
    hit 1.96, "hydraulic_clunk_2", 0.85, -0.15, 0.92
    # MASSIVE CHEST/STANCE LOCK-IN (layered pitched-down door slam + heavy lock impact + metal clang!)
    hitFiltered 2.12, "heavy_door_slam_1", 0.44,  0.00, 1.25, 2600.0, 32.0
    hitFiltered 2.12, "heavy_lock_impact", 0.36,  0.00, 1.10, 1650.0, 32.0
    hitFiltered 2.13, "metal_clang_1",     0.48,  0.12, 0.95, 4500.0, 60.0
    # Final crisp helmet/visor snap + hydraulic pressure settle!
    hit 2.34, "latch_slam_tight", 1.32,  0.05, 0.86
    hitFiltered 2.38, "pneumatic_burst_3", 0.82,  0.00, 0.70, 8800.0, 380.0

    # === ACT 2: ROBOT -> VEHICLE COMPACT FOLD-DOWN (3.85s .. 6.15s) ===
    hitFiltered 3.85, "pneumatic_burst_1", 0.95,  0.25, 0.74, 9500.0, 420.0
    hit 3.90, "latch_slam_tight", 1.30,  0.00, 0.80
    sliceHit 3.94, "hydraulic_motor_bed", 1.14,  0.35, 0.40, 0.40, 1.70
    sliceHit 3.98, "hydraulic_motor_bed", 0.84, -0.35, 0.42, 0.85, 1.65
    # Descending pitch cascade (outer limbs folding back into dense heavy vehicle chassis!)
    hit 4.02, "ratchet_wrench_4", 1.28,  0.48, 0.86
    hit 4.14, "metal_clang_4", 1.14, -0.42, 0.84
    hit 4.28, "metal_drop_bolt", 0.96,  0.35, 0.84
    hit 4.38, "ratchet_wrench_2", 1.02, -0.50, 0.88
    hit 4.54, "metal_clang_2", 0.82,  0.45, 0.88
    hitFiltered 4.68, "heavy_door_slam_2", 0.76, -0.35, 0.94, 4800.0, 40.0
    hit 4.82, "ratchet_wrench_3", 0.80,  0.38, 0.88
    hit 4.98, "handle_creak_click_1", 0.78, -0.25, 0.78
    hit 5.10, "metal_clang_3", 0.62,  0.30, 0.90
    hitFiltered 5.24, "hydraulic_clunk_1", 0.64, -0.20, 0.96, 3600.0, 35.0
    hit 5.36, "ratchet_wrench_1", 0.68,  0.15, 0.85
    # Heavy chassis suspension slam + truck air-brake release!
    hitFiltered 5.56, "heavy_door_slam_1", 0.42,  0.00, 1.28, 2400.0, 32.0
    hitFiltered 5.56, "heavy_lock_impact", 0.34,  0.00, 1.12, 1500.0, 32.0
    hitFiltered 5.58, "metal_clang_1",     0.44, -0.10, 0.92, 4200.0, 50.0
    hitFiltered 5.66, "pneumatic_burst_2", 0.72,  0.00, 0.82, 8500.0, 350.0

  var heavyPcm = renderFoleySheet(bank, HeavyRealTransform, sampleRate = 48000, tailSec = 0.55,
                                  roomWet = 0.16, roomDecay = 0.40)
  normalizePeak(heavyPcm, 0.84)
  writeWav16(outDir / "tf_hybrid_hero_v3.wav", heavyPcm)

  # 2) PHYSICS-SYNCED KESTREL (`examples/cafe/scout_bot.nim`) DRIVEN BY REAL RECORDED ATOMS!
  let kestrelTracks = buildKestrelRigTracks()
  var kestrelPcm = synthesizeRigFromAtoms(bank, KestrelProfile, kestrelTracks, totalSec = 7.0,
                                          sampleRate = 48000, speedThreshold = 0.22, seed = 853'u64)
  normalizePeak(kestrelPcm, 0.84)
  writeWav16(outDir / "tf_hybrid_kestrel_v3.wav", kestrelPcm)

  echo "Rendered Hybrid Real-Foley Showcase in ", outDir,
       " (hero=", round(float64(heavyPcm.left.len)/48000.0, 2),
       "s, kestrel=", round(float64(kestrelPcm.left.len)/48000.0, 2), "s)"
