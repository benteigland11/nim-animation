## 4-Pack Studio Foley Library Audition Reel (Native Nim Hybrid Engine)
##
## Exercises all 4 curated 48 kHz dry atom packs in `departments/sound-design/foley_lib/`:
##   1) `pack_cafe_vignette.wav`     — Morning café: door close, footsteps, chair creak, pour, espresso steam, cup clink
##   2) `pack_outdoors_vignette.wav` — Storm & ridge: rain, thunder, campfire crackle, crisp gravel/wood steps
##   3) `pack_scifi_vignette.wav`    — Outskirts transit & airlock: commuter rail hum, airlock door, console clicks, bowed metal
##   4) `pack_mech_vignette.wav`     — Heavy industrial rig: compressor startup, chain drive, steel ratchets, armor lock

import std/[math, os, streams, strutils]
import ../../cg/universal_foley_sampler_nim/src/foley_sampler_lib

# Compile-time catalog binding: generates typed enum `StudioAtom` (55 atoms) directly from catalog.json!
bindFoleyCatalog(StudioAtom, staticRead("../../departments/sound-design/foley_lib/catalog.json"))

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

proc loadAllPacks(libRoot: string): FoleyBank =
  result = initBank()
  for pack in ["mech", "cafe", "outdoors", "scifi"]:
    let pDir = libRoot / pack
    if dirExists(pDir):
      for kind, path in walkDir(pDir):
        if kind == pcFile and path.endsWith(".wav"):
          result.loadAtomIntoBank(pack & "/" & splitFile(path).name, path)

when isMainModule:
  let libRoot = if paramCount() >= 1: paramStr(1) else: "departments/sound-design/foley_lib"
  let outDir = if paramCount() >= 2: paramStr(2) else: "."
  createDir(outDir)
  let bank = loadAllPacks(libRoot)

  # 1) CAFE PACK VIGNETTE (~5.5s): compile-time checked against `StudioAtom`!
  foleyCueSheet CafeVignette, StudioAtom:
    hit 0.05, faCafeCafeDoorClose1, 1.00, -0.55, 0.72
    hit 0.35, faCafeClothRustleSwish, 0.92, -0.30, 0.42
    hit 0.78, faCafeChairCreak1, 0.96, -0.15, 0.78
    hitFiltered 1.25, faCafeEspressoSteamBed, 1.18, 0.55, 0.40, 8200.0, 500.0
    sliceHit 1.60, faCafeWaterPourBed, 0.92, 0.20, 0.68, 0.0, 1.95
    hit 2.10, faCafeWaterSplashPour1, 1.04, 0.22, 0.55
    hit 3.15, faCafeRegisterBellClick, 1.00, 0.60, 0.45
    hit 3.65, faCafeTableTapWood, 0.72, 0.05, 0.85
    hitFiltered 3.67, faCafeCupClinkSoft, 0.95, 0.05, 0.55, 7500.0, 350.0
    hit 4.35, faCafeWoodKnock1, 0.96, -0.25, 0.76
    hit 4.68, faCafeClothBrushSoft, 0.88, -0.10, 0.48

  var cafePcm = renderFoleySheet(bank, CafeVignette, sampleRate = 48000, tailSec = 0.5, roomWet = 0.14, roomDecay = 0.34)
  normalizePeak(cafePcm, 0.84)
  writeWav16(outDir / "pack_cafe_vignette.wav", cafePcm)

  # 2) OUTDOORS PACK VIGNETTE (~5.5s): compile-time checked against `StudioAtom`!
  foleyCueSheet OutdoorsVignette, StudioAtom:
    sliceHit 0.00, faOutdoorsWoodsRainBed, 0.98, -0.35, 0.52, 0.0, 3.2
    sliceHit 2.10, faOutdoorsWoodsRainBed, 1.02,  0.35, 0.50, 0.2, 3.0
    sliceHit 0.15, faOutdoorsCampfireCrackleBed, 0.96, 0.45, 0.48, 0.0, 3.0
    sliceHit 2.40, faOutdoorsCampfireCrackleBed, 1.04, 0.40, 0.44, 0.1, 2.7
    hitFiltered 0.65, faOutdoorsThunderRumbleBed, 0.78, -0.20, 0.88, 1200.0, 32.0
    hit 1.45, faOutdoorsGravelStepCrisp, 0.86, -0.45, 0.65
    hit 1.98, faOutdoorsWoodStepDry,     0.82, -0.25, 0.62
    hit 2.52, faOutdoorsGravelStepCrisp, 0.94,  0.00, 0.68
    hit 3.04, faOutdoorsWoodStepDry,     0.88,  0.25, 0.64
    hit 3.58, faOutdoorsGravelStepCrisp, 0.90,  0.45, 0.60

  var outPcm = renderFoleySheet(bank, OutdoorsVignette, sampleRate = 48000, tailSec = 0.5, roomWet = 0.18, roomDecay = 0.46)
  normalizePeak(outPcm, 0.84)
  writeWav16(outDir / "pack_outdoors_vignette.wav", outPcm)

  # 3) SCI-FI / ARRIVAL PACK VIGNETTE (~6.0s): compile-time checked against `StudioAtom`!
  foleyCueSheet ScifiVignette, StudioAtom:
    sliceHit 0.00, faScifiCommuterRailBed, 0.84, -0.40, 0.62, 0.0, 3.4
    sliceHit 2.20, faScifiCommuterRailBed, 0.80,  0.30, 0.55, 0.2, 3.2
    hit 0.55, faScifiConsoleSwitchClick, 1.15, -0.25, 0.65
    hit 0.88, faScifiConsoleSwitchClick, 0.92,  0.20, 0.62
    hit 1.25, faScifiAirlockDoorClose,   0.88,  0.00, 0.95
    hitFiltered 2.40, faScifiDeepHullGong, 0.55, 0.00, 0.78, 1800.0, 32.0
    hitFiltered 2.65, faScifiDistantCampusBell, 0.72, -0.35, 0.52, 2400.0, 60.0
    hitFiltered 2.95, faScifiBowedMetalDrone1, 0.78,  0.30, 0.68, 3600.0, 60.0

  var scifiPcm = renderFoleySheet(bank, ScifiVignette, sampleRate = 48000, tailSec = 0.6, roomWet = 0.26, roomDecay = 0.58)
  normalizePeak(scifiPcm, 0.84)
  writeWav16(outDir / "pack_scifi_vignette.wav", scifiPcm)

  # 4) EXPANDED MECH PACK VIGNETTE (~5.5s): compile-time checked against `StudioAtom`!
  foleyCueSheet MechVignette, StudioAtom:
    hit 0.04, faMechLatchSlamTight, 1.05, -0.45, 0.78
    sliceHit 0.12, faMechHeavyCompressorStart, 0.82, -0.25, 0.68, 0.0, 3.0
    sliceHit 0.45, faMechCompressorMotorBed,   0.92,  0.35, 0.48, 0.0, 2.5
    sliceHit 1.15, faMechChainDriveRev,        0.72,  0.40, 0.52, 0.0, 1.8
    hit 1.35, faMechRatchetWrench1, 0.85, -0.50, 0.88
    hit 1.75, faMechMetalClang2,    0.66,  0.42, 0.92
    hit 2.25, faMechRatchetWrench3, 1.08, -0.30, 0.88
    hitFiltered 2.85, faMechHeavyDoorSlam1, 0.46, 0.00, 1.20, 2600.0, 32.0
    hitFiltered 2.85, faMechHeavyLockImpact, 0.36, 0.00, 1.05, 1600.0, 32.0
    hitFiltered 3.05, faMechPneumaticBurst1, 0.78, 0.15, 0.82, 9200.0, 380.0

  var mechPcm = renderFoleySheet(bank, MechVignette, sampleRate = 48000, tailSec = 0.55, roomWet = 0.18, roomDecay = 0.42)
  normalizePeak(mechPcm, 0.84)
  writeWav16(outDir / "pack_mech_vignette.wav", mechPcm)

  echo "Rendered 4-pack studio foley vignettes in ", outDir
