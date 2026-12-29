## Alpine Helipad Deployment — 5-Bus Physical & Real-Foley Stem Renderer (48 kHz Stereo Nim)
##
## Renders 5 isolated 48 kHz stereo float32 stems (5.00 s, 240,000 samples, 120 frames @ 24 fps)
## into `build/alpine_helipad/stems/` for studio mastering by `helipad_mix.py`:
##   1. `bus1_alpine_wind.f32`  — High-altitude wind gusts, concrete deck shear, comms-cable hum & cold mountain tail
##   2. `bus2_thrusters.f32`    — Vectored turbine descent (y = 4.8 m -> 0.0 m) via `universal_engine_acoustics_nim`
##                                 physical Doppler (`renderRetardedPass`), ground-effect low-end swell & idle spindown
##   3. `bus3_touchdown.f32`    — 12-ton armored concrete slam at t = 1.35 s: 40-90 Hz sub thump, concrete gravel
##                                 scatter, steel armor clank, hydraulic knee compression (1.35-1.95 s) & valley echo
##   4. `bus4_mech_deploy.f32`  — 4.2 m torso lift hydraulic servo whine (1.95-3.25 s), staggered pneumatic/metallic
##                                 locks (2.15, 2.38, 2.62, 2.90, 3.18 s), and searchlight power relay hum (3.25 s)
##   5. `bus5_pit_crew.f32`     — Foreground pit crew marshall concrete-grit boots (1.55, 1.90 s) & helmet VHF chirp (3.70 s)

import std/[json, math, os, strutils, tables]
import ../../cg/universal_engine_acoustics_nim/src/engine_acoustics_lib as ea
import ../../cg/universal_foley_sampler_nim/src/foley_sampler_lib as fs
import ../../cg/universal_transform_acoustics_nim/src/transform_acoustics_lib as ta

const
  SampleRate* = 48000
  DurationSec* = 5.0
  TotalSamples* = int(round(DurationSec * float64(SampleRate)))
  TwoPi = 2.0 * PI

  # 12-ton armored alpine rescue mech chassis acoustics
  RescueMechSpec = ta.MechSpec(
    name: "AlpineRescueMech12Ton",
    massScale: 2.15,
    metalBrightness: 1.12,
    servoBaseHz: 185.0,
    servoGain: 0.44,
    ratchetPitchScale: 1.00,
    ratchetGain: 0.44,
    plateGain: 0.72,
    scrapeGain: 0.70,
    pneumaticGain: 0.56,
    subWeight: 1.00,
    morphGain: 0.48,
    roomWet: 0.0,
    roomDecay: 0.30
  )

static:
  doAssert ta.validateMechSpec(RescueMechSpec)

# ---------------------------------------------------------------------------
# 1. Vectored Jet Turbine Core (`defineEngine AlpineVectoredTurbine`)
# ---------------------------------------------------------------------------

ea.defineEngine AlpineVectoredTurbine:
  cylinders = 8
  banks = 2
  vAngleDeg = 90.0
  firingOrder = @[1, 3, 7, 2, 6, 5, 4, 8]
  primaryLengthsM = @[0.62, 0.68, 0.64, 0.70, 0.63, 0.69, 0.65, 0.71]
  collectorLengthM = 1.68
  exhaustSoundSpeedMs = 610.0
  collectorReflection = 0.46
  collectorDampHz = 2150.0
  waveSteepenDrive = 1.72
  exhaustHighpassHz = 30.0
  bankBalanceL = 1.00
  bankBalanceR = 0.96
  bankDelayMs = 0.24
  intakeFreq1Hz = 520.0
  intakeFreq2Hz = 1620.0
  intakeLevel = 0.30
  turbulenceLevel = 0.82
  gearboxWhineLevel = 0.032
  gearboxToothFactor = 20.0
  overrunPopLevel = 0.04
  shiftBarkLevel = 0.10
  engineBrakeRasp = 0.14
  cycleDispersion = 0.18
  blowdownWidthDeg = 62.0
  idleRpm = 620.0
  redlineRpm = 6200.0
  upshiftCutMs = 24.0
  gearRatios = @[1.85, 1.35, 1.00]
  # Deep roaring vectored nozzle sub-chest weight + combustor midrange + turbine air
  formant(56.0,  0.90, 9.2)
  formant(108.0, 0.95, 7.6)
  formant(260.0, 1.10, 4.2)
  formant(780.0, 1.20, 2.2)
  formant(2100.0, 1.10, 1.4)

# ---------------------------------------------------------------------------
# 2. Compile-Time Catalog-Bound Acoustic Rig (`AlpineHelipadRig`)
# ---------------------------------------------------------------------------

fs.bindFoleyCatalog(StudioAtom, staticRead("../../departments/sound-design/foley_lib/catalog.json"))

fs.defineAcousticRig AlpineHelipadRig, StudioAtom:
  environment:
    ground = surfDryConcrete
    roomWet = 0.0
    roomDecay = 0.32
    roomDampHz = 4600.0
    rangeRefM = 6.5
    rangeOffsetM = 3.8
    cutFadeMs = 6.0
    duckActuatorsDb = 0.0
    duckAmbienceDb = 0.0
    slapbackDelayMs = 0.0
    slapbackWet = 0.0
    distanceWetScale = 0.0

  # --- Continuous Actuators ---
  actuator avKneeCompress, space = msLocalRelative, speedThreshold = 0.05:
    grain faMechHydraulicMotorBed, rate = 0.72, gain = 0.26, grainSec = 0.24, pitchDepth = 0.22, lpHz = 2600.0, hpHz = 65.0
    grain faMechHandleCreakClick1, rate = 0.64, gain = 0.20, grainSec = 0.20, pitchDepth = 0.18, lpHz = 2100.0, hpHz = 90.0
    grain faCafeEspressoSteamBed,  rate = 0.68, gain = 0.20, grainSec = 0.24, pitchDepth = 0.16, lpHz = 4200.0, hpHz = 360.0

  actuator avTorsoServo, space = msLocalRelative, speedThreshold = 0.06:
    grain faMechHydraulicMotorBed,  rate = 0.94, gain = 0.30, grainSec = 0.28, pitchDepth = 0.26, lpHz = 3200.0, hpHz = 80.0
    grain faMechChainDriveRev,      rate = 0.80, gain = 0.22, grainSec = 0.26, pitchDepth = 0.24, lpHz = 2900.0, hpHz = 70.0
    grain faMechCompressorMotorBed, rate = 0.88, gain = 0.18, grainSec = 0.28, pitchDepth = 0.18, lpHz = 2200.0, hpHz = 55.0
    grain faMechRatchetLoop,        rate = 1.06, gain = 0.12, grainSec = 0.18, pitchDepth = 0.22, lpHz = 5200.0, hpHz = 520.0

  actuator avSpineHydraulic, space = msLocalRelative, speedThreshold = 0.06:
    grain faScifiCommuterRailBed,   rate = 1.08, gain = 0.18, grainSec = 0.28, pitchDepth = 0.22, lpHz = 3400.0, hpHz = 160.0
    grain faMechHydraulicMotorBed,  rate = 1.16, gain = 0.20, grainSec = 0.24, pitchDepth = 0.24, lpHz = 3600.0, hpHz = 110.0

  actuator avPneumatic, space = msNormalizedLoad, pulseAir = true:
    airPool @[faMechPneumaticBurst1, faMechPneumaticBurst2, faMechPneumaticBurst3], tail = faCafeEspressoSteamBed, gain = 0.38

  # --- Mechanical & Surface Contacts ---
  contact evTouchdown, fromSurface = surfDrySteel, toSurface = surfDryConcrete:
    layer faMechHeavyDoorSlam1,      rate = 0.42, gain = 0.88, span = 0.36, lpHz = 2400.0, hpHz = 26.0
    layer faMechHeavyLockImpact,     rate = 0.38, gain = 0.78, span = 0.26, lpHz = 1750.0, hpHz = 26.0
    layer faScifiDeepHullGong,       rate = 0.34, gain = 0.42, span = 0.22, delay = 0.004, lpHz = 360.0, hpHz = 28.0
    roundRobin @[faMechMetalClang1, faMechMetalClang2, faMechMetalClang4], rate = 0.78, gain = 0.48, span = 0.28, delay = 0.003, lpHz = 5200.0, hpHz = 180.0
    layer faMechHydraulicClunk1,     rate = 0.56, gain = 0.44, span = 0.24, delay = 0.010, lpHz = 2400.0, hpHz = 55.0
    layer faOutdoorsGravelStepCrisp, rate = 0.62, gain = 0.62, span = 0.28, delay = 0.008, hpHz = 200.0, lpHz = 5600.0
    layer faCafeClothBrushSoft,      rate = 0.50, gain = 0.36, span = 0.26, delay = 0.014, hpHz = 240.0, lpHz = 3800.0
    seismic 0.82

  contact evKneeHiss, fromSurface = surfTitanium, toSurface = surfAir:
    roundRobin @[faMechPneumaticBurst2, faMechPneumaticBurst3, faMechPneumaticBurst1], rate = 0.78, gain = 0.52, span = 0.34, hpHz = 320.0, lpHz = 5800.0
    layer faCafeEspressoSteamBed,    rate = 0.76, gain = 0.38, span = 0.38, delay = 0.022, hpHz = 380.0, lpHz = 5200.0
    layer faMechHydraulicClunk2,     rate = 0.80, gain = 0.28, span = 0.18, delay = 0.010, hpHz = 120.0, lpHz = 3200.0

  contact evFinLock, fromSurface = surfTitanium, toSurface = surfDrySteel:
    layer faMechLatchSlamTight,      rate = 1.08, gain = 0.60, span = 0.18, lpHz = 5800.0, hpHz = 110.0
    roundRobin @[faMechRatchetWrench1, faMechRatchetWrench2, faMechRatchetWrench3, faMechRatchetWrench4], rate = 1.04, gain = 0.44, span = 0.14, delay = 0.008, hpHz = 480.0, lpHz = 7200.0
    roundRobin @[faMechPneumaticBurst2, faMechPneumaticBurst3, faMechPneumaticBurst1], rate = 1.04, gain = 0.56, span = 0.24, delay = 0.014, hpHz = 380.0, lpHz = 6800.0
    roundRobin @[faMechMetalClang1, faMechMetalClang2, faMechMetalClang3], rate = 1.14, gain = 0.40, span = 0.18, delay = 0.005, hpHz = 320.0, lpHz = 6000.0
    seismic 0.22

  contact evCollarLock, fromSurface = surfTitanium, toSurface = surfDrySteel:
    layer faMechHeavyLockImpact,     rate = 0.80, gain = 0.70, span = 0.24, lpHz = 4400.0, hpHz = 45.0
    layer faMechHydraulicClunk1,     rate = 0.76, gain = 0.50, span = 0.22, delay = 0.006, lpHz = 3600.0, hpHz = 65.0
    layer faScifiAirlockDoorClose,   rate = 1.06, gain = 0.48, span = 0.30, delay = 0.012, lpHz = 5000.0, hpHz = 95.0
    roundRobin @[faMechRatchetWrench3, faMechRatchetWrench4], rate = 0.98, gain = 0.36, span = 0.12, delay = 0.010, hpHz = 450.0, lpHz = 6400.0
    seismic 0.38

  contact evCheekGuard, fromSurface = surfTitanium, toSurface = surfTitanium:
    layer faMechLatchSlamTight,      rate = 1.18, gain = 0.58, span = 0.15, lpHz = 6400.0, hpHz = 160.0
    layer faMechMetalDropBolt,       rate = 1.16, gain = 0.44, span = 0.14, delay = 0.004, hpHz = 540.0, lpHz = 7000.0
    layer faMechPneumaticBurst1,     rate = 1.10, gain = 0.50, span = 0.20, delay = 0.012, hpHz = 520.0, lpHz = 7400.0
    layer faMechRatchetWrench4,      rate = 1.14, gain = 0.34, span = 0.10, delay = 0.016, hpHz = 520.0, lpHz = 6600.0
    seismic 0.20

  contact evVisorLock, fromSurface = surfTitanium, toSurface = surfTitanium:
    layer faScifiAirlockDoorClose,   rate = 1.14, gain = 0.62, span = 0.34, lpHz = 5400.0, hpHz = 85.0
    layer faMechHeavyLockImpact,     rate = 0.90, gain = 0.66, span = 0.22, delay = 0.005, lpHz = 5000.0, hpHz = 50.0
    layer faScifiConsoleSwitchClick, rate = 1.10, gain = 0.50, span = 0.14, delay = 0.002, hpHz = 680.0, lpHz = 7800.0
    layer faMechPneumaticBurst2,     rate = 0.98, gain = 0.44, span = 0.24, delay = 0.018, hpHz = 420.0, lpHz = 6600.0
    seismic 0.34

  contact evSearchlightRelay, fromSurface = surfTitanium, toSurface = surfAir:
    layer faScifiConsoleSwitchClick,  rate = 1.04, gain = 0.66, span = 0.15, lpHz = 7600.0, hpHz = 420.0
    layer faMechLatchSlamTight,       rate = 1.26, gain = 0.38, span = 0.09, delay = 0.003, lpHz = 5400.0, hpHz = 280.0
    layer faMechHeavyCompressorStart, rate = 0.90, gain = 0.36, span = 0.58, delay = 0.012, lpHz = 3600.0, hpHz = 100.0
    layer faScifiBowedMetalDrone1,    rate = 0.72, gain = 0.30, span = 0.68, delay = 0.020, lpHz = 2200.0, hpHz = 95.0
    layer faScifiCommuterRailBed,     rate = 0.84, gain = 0.22, span = 0.72, delay = 0.028, lpHz = 1850.0, hpHz = 105.0

  contact evMarshallBoot, fromSurface = surfGravel, toSurface = surfDryConcrete:
    layer faOutdoorsGravelStepCrisp,  rate = 0.98, gain = 0.92, span = 0.24, hpHz = 240.0, lpHz = 6600.0
    layer faOutdoorsWoodStepDry,      rate = 0.56, gain = 0.54, span = 0.14, delay = 0.002, hpHz = 65.0, lpHz = 820.0
    layer faCafeClothRustleSwish,     rate = 0.84, gain = 0.34, span = 0.18, delay = 0.008, hpHz = 320.0, lpHz = 4400.0

# ---------------------------------------------------------------------------
# Helpers: Bank Loader, Stereo Buffer Ops, Envelope & Stem I/O
# ---------------------------------------------------------------------------

proc newStereo(n: int = TotalSamples): fs.StereoPcm =
  fs.StereoPcm(
    sampleRate: SampleRate,
    left: newSeq[float64](n),
    right: newSeq[float64](n)
  )

proc loadStudioBank(): fs.FoleyBank =
  result = fs.initBank()
  let libRoot =
    if dirExists("departments/sound-design/foley_lib"): "departments/sound-design/foley_lib"
    else: ".cartograph/departments/sound-design/foley_lib"
  for pack in ["mech", "cafe", "outdoors", "scifi"]:
    let pDir = libRoot / pack
    if dirExists(pDir):
      for kind, path in walkDir(pDir):
        if kind == pcFile and path.endsWith(".wav"):
          let key = pack & "/" & splitFile(path).name
          result.loadAtomIntoBank(key, path)

proc addControlRow(arr: var JsonNode, tSec, value, pan, distM: float64) =
  let tick = clamp(int(round(tSec * float64(SampleRate))), 0, TotalSamples)
  arr.add(%* [tick, value, pan, distM])

proc addImpactSynced(arr: var JsonNode, id: AlpineHelipadRigContact,
                     screenSec, impulse, pan, distM: float64) =
  ## Compensates for `renderAcousticRigStage`'s `d / 343.0` air propagation delay
  ## so transients land on the exact screen frame timestamp!
  let emitSec = max(0.0, screenSec - distM / 343.0)
  let tick = clamp(int(round(emitSec * float64(SampleRate))), 0, TotalSamples - 1)
  arr.add(%* {
    "id": $id,
    "tick": tick,
    "impulse": impulse,
    "pan": pan,
    "distance": distM
  })

proc stemStats(pcm: fs.StereoPcm): tuple[rmsDb, peakDb: float64] =
  var sumSq = 0.0
  var pk = 1e-12
  let n = pcm.left.len
  for i in 0 ..< n:
    let l = pcm.left[i]
    let r = pcm.right[i]
    sumSq += 0.5 * (l * l + r * r)
    let m = max(abs(l), abs(r))
    if m > pk: pk = m
  let rms = sqrt(sumSq / float64(max(1, n)))
  (rmsDb: 20.0 * log10(max(rms, 1e-9)), peakDb: 20.0 * log10(pk))

proc writeStereoF32(path: string, pcm: fs.StereoPcm) =
  let n = pcm.left.len
  var interleaved = newSeq[array[2, float32]](n)
  for i in 0 ..< n:
    interleaved[i] = [pcm.left[i].float32, pcm.right[i].float32]
  let f = open(path, fmWrite)
  defer: f.close()
  let nBytes = n * sizeof(interleaved[0])
  if f.writeBuffer(addr interleaved[0], nBytes) != nBytes:
    raise newException(IOError, "Incomplete stereo float32 write: " & path)

proc sampleAtomLoop(atom: fs.AudioAtom, pos: float64): float64 {.inline.} =
  let n = atom.samples.len
  if n < 4: return 0.0
  let usable = float64(n - 2)
  var p = pos - usable * floor(pos / usable)
  let i1 = int(floor(p))
  let t = p - float64(i1)
  let i0 = (i1 - 1 + n) mod n
  let i2 = (i1 + 1) mod n
  let i3 = (i1 + 2) mod n
  let y0 = atom.samples[i0]
  let y1 = atom.samples[i1]
  let y2 = atom.samples[i2]
  let y3 = atom.samples[i3]
  let c0 = y1
  let c1 = 0.5 * (y2 - y0)
  let c2 = y0 - 2.5 * y1 + 2.0 * y2 - 0.5 * y3
  let c3 = 0.5 * (y3 - y0) + 1.5 * (y1 - y2)
  ((c3 * t + c2) * t + c1) * t + c0

# ---------------------------------------------------------------------------
# Bus 1: Alpine Mountain Wind & Altitude Bed (0.00 - 5.00 s)
# ---------------------------------------------------------------------------

proc renderBus1AlpineWind(bank: fs.FoleyBank): fs.StereoPcm =
  ## Crisp high-altitude wind gusting across concrete deck & comms cables + cold mountain tail.
  ## Built 100% from real recorded dry foley atoms (zero synthetic white-noise hiss!).
  result = newStereo()
  let sr = float64(SampleRate)

  let airAtom   = bank.atoms[resolveAtomKey(StudioAtom, faCafeEspressoSteamBed)]
  let rainAtom  = bank.atoms[resolveAtomKey(StudioAtom, faOutdoorsWoodsRainBed)]
  let lowAtom   = bank.atoms[resolveAtomKey(StudioAtom, faOutdoorsThunderRumbleBed)]
  let wireAtom  = bank.atoms[resolveAtomKey(StudioAtom, faScifiBowedMetalDrone1)]
  let railAtom  = bank.atoms[resolveAtomKey(StudioAtom, faScifiCommuterRailBed)]

  var bpL1 = fs.makeBiquad(fs.bmBandpass, 540.0, 1.25, sr)
  var bpR1 = fs.makeBiquad(fs.bmBandpass, 610.0, 1.25, sr)
  var bpL2 = fs.makeBiquad(fs.bmBandpass, 1520.0, 1.65, sr)
  var bpR2 = fs.makeBiquad(fs.bmBandpass, 1740.0, 1.65, sr)
  var lowLpL = fs.makeBiquad(fs.bmLowpass, 230.0, 0.75, sr)
  var lowLpR = fs.makeBiquad(fs.bmLowpass, 215.0, 0.75, sr)
  var wireBpL = fs.makeBiquad(fs.bmBandpass, 780.0, 4.0, sr)
  var wireBpR = fs.makeBiquad(fs.bmBandpass, 930.0, 4.2, sr)
  var hpL = fs.makeBiquad(fs.bmHighpass, 38.0, 0.707, sr)
  var hpR = fs.makeBiquad(fs.bmHighpass, 38.0, 0.707, sr)

  let gAirLen  = int(0.85 * sr)
  let gRainLen = int(1.10 * sr)
  let gLowLen  = int(1.35 * sr)
  let gWireLen = int(1.20 * sr)

  var pAirL  = [0.0, float64(airAtom.samples.len) * 0.42]
  var pAirR  = [float64(airAtom.samples.len) * 0.21, float64(airAtom.samples.len) * 0.67]
  var pRainL = [0.0, float64(rainAtom.samples.len) * 0.48]
  var pRainR = [float64(rainAtom.samples.len) * 0.27, float64(rainAtom.samples.len) * 0.74]
  var pLowL  = [0.0, float64(lowAtom.samples.len) * 0.45]
  var pLowR  = [float64(lowAtom.samples.len) * 0.24, float64(lowAtom.samples.len) * 0.71]
  var pWire  = [0.0, float64(wireAtom.samples.len) * 0.50]
  var pRail  = [0.0, float64(railAtom.samples.len) * 0.38]

  for i in 0 ..< TotalSamples:
    let t = float64(i) / sr

    let gustL = clamp(0.56 + 0.28 * sin(TwoPi * (0.29 * t + 0.12)) +
                      0.14 * sin(TwoPi * (0.71 * t + 0.37)) +
                      0.08 * sin(TwoPi * (1.34 * t + 0.09)), 0.22, 1.08)
    let gustR = clamp(0.56 + 0.28 * sin(TwoPi * (0.29 * t - 0.05)) +
                      0.14 * sin(TwoPi * (0.71 * t + 0.19)) +
                      0.08 * sin(TwoPi * (1.27 * t + 0.52)), 0.22, 1.08)

    if (i and 31) == 0:
      bpL1.updateBiquadCoeffs(fs.bmBandpass, 360.0 + 580.0 * gustL, 1.20, sr)
      bpR1.updateBiquadCoeffs(fs.bmBandpass, 390.0 + 610.0 * gustR, 1.20, sr)
      bpL2.updateBiquadCoeffs(fs.bmBandpass, 1100.0 + 1550.0 * gustL, 1.55, sr)
      bpR2.updateBiquadCoeffs(fs.bmBandpass, 1240.0 + 1620.0 * gustR, 1.55, sr)
      wireBpL.updateBiquadCoeffs(fs.bmBandpass, 640.0 + 280.0 * gustL, 3.8, sr)
      wireBpR.updateBiquadCoeffs(fs.bmBandpass, 810.0 + 310.0 * gustR, 4.0, sr)

    var airL, airR, rainL, rainR, lowL, lowR, wireSig, railSig = 0.0
    let airStepL = 0.58 + 0.16 * gustL
    let airStepR = 0.61 + 0.16 * gustR
    let rainStepL = 0.68 + 0.14 * gustL
    let rainStepR = 0.71 + 0.14 * gustR

    for v in 0 .. 1:
      let uA = float64((i + v * (gAirLen div 2)) mod gAirLen) / float64(gAirLen)
      let wA = 0.5 * (1.0 - cos(TwoPi * uA))
      airL += sampleAtomLoop(airAtom, pAirL[v]) * wA
      airR += sampleAtomLoop(airAtom, pAirR[v]) * wA
      pAirL[v] += airStepL
      pAirR[v] += airStepR

      let uR = float64((i + v * (gRainLen div 2)) mod gRainLen) / float64(gRainLen)
      let wR = 0.5 * (1.0 - cos(TwoPi * uR))
      rainL += sampleAtomLoop(rainAtom, pRainL[v]) * wR
      rainR += sampleAtomLoop(rainAtom, pRainR[v]) * wR
      pRainL[v] += rainStepL
      pRainR[v] += rainStepR

      let uL = float64((i + v * (gLowLen div 2)) mod gLowLen) / float64(gLowLen)
      let wL = 0.5 * (1.0 - cos(TwoPi * uL))
      lowL += sampleAtomLoop(lowAtom, pLowL[v]) * wL
      lowR += sampleAtomLoop(lowAtom, pLowR[v]) * wL
      pLowL[v] += 0.78
      pLowR[v] += 0.81

      let uW = float64((i + v * (gWireLen div 2)) mod gWireLen) / float64(gWireLen)
      let wW = 0.5 * (1.0 - cos(TwoPi * uW))
      wireSig += sampleAtomLoop(wireAtom, pWire[v]) * wW
      railSig += sampleAtomLoop(railAtom, pRail[v]) * wW
      pWire[v] += 0.76 + 0.08 * gustL
      pRail[v] += 0.66 + 0.06 * gustR

    # Balanced cold alpine ridge air + crisp deck shear + subtle comms-cable tension
    let subAirL = lowLpL.tick(lowL) * (0.28 + 0.18 * gustL)
    let subAirR = lowLpR.tick(lowR) * (0.28 + 0.18 * gustR)

    let shearL = bpL1.tick(airL * 0.65 + rainL * 0.35) * (0.36 * gustL) +
                 bpL2.tick(airL * 0.55 + rainL * 0.45) * (0.22 * gustL * gustL)
    let shearR = bpR1.tick(airR * 0.65 + rainR * 0.35) * (0.36 * gustR) +
                 bpR2.tick(airR * 0.55 + rainR * 0.45) * (0.22 * gustR * gustR)

    let cableL = wireBpL.tick(wireSig * 0.65 + railSig * 0.35) * (0.075 * gustL * gustL)
    let cableR = wireBpR.tick(wireSig * 0.55 + railSig * 0.45) * (0.070 * gustR * gustR)

    # Exposed alpine wind swell as the mech settles into ready stance (4.10 - 4.95 s)
    let tailGust = 1.0 + 0.42 * exp(-pow((t - 4.45) / 0.58, 2.0))

    result.left[i]  = hpL.tick((subAirL + shearL + cableL) * tailGust)
    result.right[i] = hpR.tick((subAirR + shearR + cableR) * tailGust)

  fs.applyExteriorSlapback(result, delayMs = 152.0, wet = 0.14, dampHz = 2400.0)
  fs.applyAcousticSpace(result, wet = 0.16, decay = 0.44, dampHz = 3600.0)
  fs.applyEdgeFades(result, 24.0, 140.0)

# ---------------------------------------------------------------------------
# Bus 2: Vectored Thruster Descent, Doppler Wash & Spindown (0.00 - 2.65 s)
# ---------------------------------------------------------------------------

func buildThrusterPerformance(): ea.DrivePerformance =
  ## Vectored thruster power schedule:
  ##   0.00 - 0.85 s: High-power descent burn (y = 4.8 m -> 1.6 m)
  ##   0.85 - 1.35 s: Intense retro-flare hover deceleration right into concrete pad
  ##   1.35 - 2.60 s: Smooth throttle cutoff & idle turbine spindown
  result = ea.DrivePerformance(name: "alpine_vectored_thruster_descent")
  result.appendSegment(0.00, 3200.0, 0.80, 2, false, false)
  result.appendSegment(0.42, 3550.0, 0.86, 2, false, false)
  result.appendSegment(0.84, 3950.0, 0.92, 2, false, false)
  # Retro-burn flare surge peaking right before t = 1.35 s touchdown
  result.appendSegment(1.20, 4450.0, 1.00, 2, false, false)
  result.appendSegment(1.34, 4150.0, 0.94, 2, false, false)
  # Smooth throttle-down at touchdown into turbine spindown (1.35 - 2.60 s)
  result.appendSegment(1.48, 2950.0, 0.36, 1, false, false)
  result.appendSegment(1.80, 1850.0, 0.18, 1, false, false)
  result.appendSegment(2.20, 1120.0, 0.08, 1, false, false)
  result.appendSegment(2.60, 720.0,  0.03, 0, false, false)
  result.appendSegment(2.85, 640.0,  0.02, 0, false, false)

func altitudeAt(tSec: float64): float64 =
  ## Vertical descent from y = 4.8 m -> 0.0 m at t = 1.35 s with realistic retro-flare cushion.
  if tSec <= 0.0: return 4.8
  if tSec >= 1.35: return 0.0
  let u = tSec / 1.35
  4.8 * pow(1.0 - u, 1.55)

func thrustEnvelopeAt(tSec: float64): float64 =
  if tSec < 0.0: return 0.0
  if tSec <= 0.85:
    return 0.72 + 0.18 * (tSec / 0.85)
  elif tSec <= 1.34:
    let u = (tSec - 0.85) / 0.49
    return 0.90 + 0.15 * sin(PI * 0.5 * u)
  elif tSec <= 2.62:
    let u = (tSec - 1.34) / 1.28
    return 0.92 * pow(1.0 - u, 1.75)
  else:
    return 0.0

proc renderBus2Thrusters(bank: fs.FoleyBank): fs.StereoPcm =
  result = newStereo()
  let sr = float64(SampleRate)
  let perf = buildThrusterPerformance()

  # 1) Core turbine combustion roar synthesized with `universal_engine_acoustics_nim`
  var core = ea.synthesizeEngine(AlpineVectoredTurbine, perf, sampleRate = SampleRate, seed = 20261229'u64)

  # 2) Layer deep nozzle sub-roar + turbine compressor spool whine + real foley broadband downwash
  #    BEFORE passing through `renderRetardedPass` so EVERYTHING receives real physical Doppler!
  let airAtom   = bank.atoms[resolveAtomKey(StudioAtom, faCafeEspressoSteamBed)]
  let compAtom  = bank.atoms[resolveAtomKey(StudioAtom, faMechHeavyCompressorStart)]
  let lowAtom   = bank.atoms[resolveAtomKey(StudioAtom, faOutdoorsThunderRumbleBed)]
  let motorAtom = bank.atoms[resolveAtomKey(StudioAtom, faMechCompressorMotorBed)]

  var jetSubLp = fs.makeBiquad(fs.bmLowpass, 145.0, 0.85, sr)
  var jetMidBp = fs.makeBiquad(fs.bmBandpass, 520.0, 0.70, sr)
  var jetHiBp  = fs.makeBiquad(fs.bmBandpass, 1850.0, 0.90, sr)
  var spoolBp  = fs.makeBiquad(fs.bmBandpass, 1250.0, 2.2, sr)
  var nozzLp   = fs.makeBiquad(fs.bmLowpass, 4800.0, 0.707, sr)
  var nozzHp   = fs.makeBiquad(fs.bmHighpass, 32.0, 0.707, sr)

  var phN1 = 0.0
  var phN2 = 0.0
  var rng = 0x7412B1CE'u64
  let nCore = core.left.len
  var srcMono = newSeq[float64](nCore)

  var pAir = [0.0, float64(airAtom.samples.len) * 0.45]
  var pComp = [0.0, float64(compAtom.samples.len) * 0.48]
  var pLow = [0.0, float64(lowAtom.samples.len) * 0.52]
  var pMot = [0.0, float64(motorAtom.samples.len) * 0.40]
  let gLen = int(0.42 * sr)

  for i in 0 ..< nCore:
    let t = float64(i) / sr
    let df = ea.sampleDriveAt(perf, t)
    let rpmNorm = clamp((df.rpm - 600.0) / 4000.0, 0.0, 1.15)
    let thrust = thrustEnvelopeAt(t)

    rng = rng xor (rng shl 13)
    rng = rng xor (rng shr 7)
    rng = rng xor (rng shl 17)
    let jitterN = float64(rng shr 11) * (2.0 / 9007199254740992.0) - 1.0

    var sAir, sComp, sLow, sMot = 0.0
    let jetRate = 0.68 + 0.44 * rpmNorm
    for v in 0 .. 1:
      let uG = float64((i + v * (gLen div 2)) mod gLen) / float64(gLen)
      let wG = 0.5 * (1.0 - cos(TwoPi * uG))
      sAir  += sampleAtomLoop(airAtom, pAir[v]) * wG
      sComp += sampleAtomLoop(compAtom, pComp[v]) * wG
      sLow  += sampleAtomLoop(lowAtom, pLow[v]) * wG
      sMot  += sampleAtomLoop(motorAtom, pMot[v]) * wG
      pAir[v]  += jetRate
      pComp[v] += 0.60 + 0.40 * rpmNorm
      pLow[v]  += 0.48 + 0.16 * rpmNorm
      pMot[v]  += 0.54 + 0.52 * rpmNorm

    if (i and 31) == 0:
      jetMidBp.updateBiquadCoeffs(fs.bmBandpass, 310.0 + 540.0 * rpmNorm, 0.70, sr)
      jetHiBp.updateBiquadCoeffs(fs.bmBandpass, 950.0 + 1650.0 * rpmNorm, 0.85, sr)
      spoolBp.updateBiquadCoeffs(fs.bmBandpass, 340.0 + 1480.0 * rpmNorm, 2.0, sr)

    # Turbine N1/N2 compressor blade-pass whine (spins down smoothly 1.35 -> 2.60 s)
    let fN1 = clamp(260.0 + 1380.0 * rpmNorm, 220.0, 1950.0)
    let jMod = 1.0 + 0.015 * jitterN
    phN1 += TwoPi * fN1 * jMod / sr
    if phN1 > TwoPi: phN1 -= TwoPi
    phN2 += TwoPi * (fN1 * 1.48) * jMod / sr
    if phN2 > TwoPi: phN2 -= TwoPi
    let bladeSig = (0.55 * sin(phN1) + 0.25 * sin(phN2) + 0.20 * tanh(1.6 * sin(phN1))) * (0.62 + 0.38 * abs(sAir))
    let spoolEnv =
      if t <= 1.35: 0.22 * pow(rpmNorm, 0.85)
      elif t <= 2.66:
        let u = (t - 1.35) / 1.31
        0.34 * pow(1.0 - u, 1.25) * (0.45 + 0.55 * rpmNorm)
      else: 0.0
    let spool = spoolBp.tick(bladeSig + sComp * 0.20) * spoolEnv

    # Deep roaring vectored nozzle plume (heavy low-end combustor rumble + mid/hi air shear)
    let jetSub = jetSubLp.tick(sLow * 0.72 + sMot * 0.58) * (1.28 * thrust)
    let jetMid = jetMidBp.tick(sAir * 0.58 + sComp * 0.42) * (0.64 * thrust)
    let jetHi  = jetHiBp.tick(sAir * 0.55 + sComp * 0.45) * (0.26 * thrust)

    let coreMono = 0.5 * (core.left[i] + core.right[i])
    let cutEnv =
      if t <= 2.48: 1.0
      elif t <= 2.82: 0.5 * (1.0 + cos(PI * (t - 2.48) / 0.34))
      else: 0.0
    let rawMix = coreMono * 0.48 * (0.25 + 0.75 * thrust) + jetSub + jetMid + jetHi + spool * 0.68
    srcMono[i] = nozzHp.tick(nozzLp.tick(tanh(rawMix * 0.85))) * cutEnv

  # 3) Real physical 3D Doppler descent pass via `renderRetardedPass`
  var retTrack: seq[ea.RetardedPassSample] = @[]
  const Steps = 100
  for k in 0 .. Steps:
    let t = (float64(nCore) / sr) * float64(k) / float64(Steps)
    let y = altitudeAt(t)
    let x = if t <= 1.35: -3.8 * pow(1.0 - t / 1.35, 1.35) else: 0.0
    let z = 4.6
    let dy = y - 1.45
    let distM = sqrt(x * x + dy * dy + z * z)
    let pan = clamp(x / 6.5, -0.58, 0.0)
    retTrack.add (timeSec: t, distanceM: distM, pan: pan)

  var dopplerPassed = ea.renderRetardedPass(
    srcMono, SampleRate, retTrack,
    refDistM = 6.2,
    distOffsetM = 2.8,
    micHeightM = 1.45,
    sourceHeightM = 0.85,
    groundReflection = 0.38,
    cutJumpDistM = 2.0,
    cutFadeMs = 6.0
  )
  ea.normalizePeak(dopplerPassed, 0.72)

  # 4) Ground-Effect Low-End Swell & Concrete Deck Downwash Buffeting (0.65 - 1.65 s)
  var geLpL = fs.makeBiquad(fs.bmLowpass, 122.0, 0.95, sr)
  var geLpR = fs.makeBiquad(fs.bmLowpass, 116.0, 0.95, sr)
  var geHpL = fs.makeBiquad(fs.bmHighpass, 32.0, 0.707, sr)
  var geHpR = fs.makeBiquad(fs.bmHighpass, 32.0, 0.707, sr)
  var washBpL = fs.makeBiquad(fs.bmBandpass, 440.0, 0.75, sr)
  var washBpR = fs.makeBiquad(fs.bmBandpass, 510.0, 0.75, sr)

  var pGeLowL = [0.0, float64(lowAtom.samples.len) * 0.44]
  var pGeLowR = [float64(lowAtom.samples.len) * 0.23, float64(lowAtom.samples.len) * 0.69]
  var pGeMotL = [0.0, float64(motorAtom.samples.len) * 0.48]
  var pGeMotR = [float64(motorAtom.samples.len) * 0.25, float64(motorAtom.samples.len) * 0.72]
  var pGeAirL = [0.0, float64(airAtom.samples.len) * 0.51]
  var pGeAirR = [float64(airAtom.samples.len) * 0.29, float64(airAtom.samples.len) * 0.77]
  let gGeLen = int(0.55 * sr)

  let nCopy = min(TotalSamples, dopplerPassed.left.len)
  for i in 0 ..< nCopy:
    let t = float64(i) / sr
    let y = altitudeAt(t)
    # Ground-effect acoustic loading rises sharply as y -> 0 right before t = 1.35 s
    let proximity = clamp(1.0 / pow(y + 0.52, 1.40) - 0.12, 0.0, 1.95)
    let geDecay =
      if t <= 1.35: 1.0
      elif t <= 1.85: pow(1.0 - (t - 1.35) / 0.50, 1.8)
      else: 0.0
    let geEnv = proximity * geDecay * clamp(t / 0.35, 0.0, 1.0)

    var glL, glR, gmL, gmR, gaL, gaR = 0.0
    for v in 0 .. 1:
      let uG = float64((i + v * (gGeLen div 2)) mod gGeLen) / float64(gGeLen)
      let wG = 0.5 * (1.0 - cos(TwoPi * uG))
      glL += sampleAtomLoop(lowAtom, pGeLowL[v]) * wG
      glR += sampleAtomLoop(lowAtom, pGeLowR[v]) * wG
      gmL += sampleAtomLoop(motorAtom, pGeMotL[v]) * wG
      gmR += sampleAtomLoop(motorAtom, pGeMotR[v]) * wG
      gaL += sampleAtomLoop(airAtom, pGeAirL[v]) * wG
      gaR += sampleAtomLoop(airAtom, pGeAirR[v]) * wG
      pGeLowL[v] += 0.44
      pGeLowR[v] += 0.46
      pGeMotL[v] += 0.52
      pGeMotR[v] += 0.55
      pGeAirL[v] += 0.72
      pGeAirR[v] += 0.76

    let flutterL = 0.80 + 0.20 * sin(TwoPi * 19.5 * t)
    let flutterR = 0.80 + 0.20 * sin(TwoPi * 21.0 * t + 1.1)
    let geSubL = geHpL.tick(geLpL.tick(glL * 0.65 + gmL * 0.55)) * geEnv * 0.86 * flutterL
    let geSubR = geHpR.tick(geLpR.tick(glR * 0.65 + gmR * 0.55)) * geEnv * 0.86 * flutterR
    let geWashL = washBpL.tick(gaL) * geEnv * 0.20
    let geWashR = washBpR.tick(gaR) * geEnv * 0.20

    result.left[i]  = dopplerPassed.left[i] * 0.84 + geSubL + geWashL
    result.right[i] = dopplerPassed.right[i] * 0.84 + geSubR + geWashR

  fs.applyExteriorSlapback(result, delayMs = 142.0, wet = 0.14, dampHz = 2100.0)
  fs.applyEdgeFades(result, 18.0, 180.0)

# ---------------------------------------------------------------------------
# Bus 3: Heavy Concrete Touchdown Impact & Compression (1.35 - 1.95 s)
# ---------------------------------------------------------------------------

proc renderBus3Touchdown(bank: fs.FoleyBank): fs.StereoPcm =
  var controls = newJObject()
  var impacts = newJArray()

  # Hydraulic knee/ankle shock-absorber compression load curve (1.35 - 1.95 s)
  var kneeL = newJArray()
  var kneeR = newJArray()
  for pair in [
    (0.00, 0.00), (1.34, 0.00), (1.37, 1.75), (1.50, 1.48),
    (1.68, 0.98), (1.84, 0.42), (1.96, 0.00), (DurationSec, 0.00)
  ]:
    kneeL.addControlRow(pair[0], pair[1], -0.34, 4.4)
    kneeR.addControlRow(pair[0], pair[1] * 0.94, 0.34, 4.4)
  controls[$avKneeCompress & ".L"] = kneeL
  controls[$avKneeCompress & ".R"] = kneeR

  # Pneumatic pressure dump pulse as 12-ton legs squat into hydraulic stops
  var pneu = newJArray()
  for pair in [
    (0.00, 0.00, 0.00), (1.35, 0.00, 0.00), (1.39, 0.96, -0.28),
    (1.56, 0.58, 0.24), (1.76, 0.24, -0.16), (1.95, 0.00, 0.00), (DurationSec, 0.00, 0.00)
  ]:
    pneu.addControlRow(pair[0], pair[1], pair[2], 4.4)
  controls[$avPneumatic] = pneu

  # Primary 12-ton armored boot slam at exact t = 1.350 s (left boot primary + right boot 18 ms heel settle)
  impacts.addImpactSynced(evTouchdown, 1.350, 1.85, -0.14, 4.4)
  impacts.addImpactSynced(evTouchdown, 1.368, 1.38,  0.18, 4.4)
  # Hydraulic knee compression bleed hisses
  impacts.addImpactSynced(evKneeHiss,  1.385, 1.18, -0.34, 4.4)
  impacts.addImpactSynced(evKneeHiss,  1.432, 1.06,  0.34, 4.4)
  impacts.addImpactSynced(evKneeHiss,  1.650, 0.64,  0.04, 4.4)

  var rendered = fs.renderAcousticRigStage(
    AlpineHelipadRig, bank, controls, impacts, TotalSamples, SampleRate,
    customActuators = initTable[string, seq[float64]](),
    strictIds = true, baseSeed = 1350'u64
  )
  result = rendered.pcm

  # Physical `universal_transform_acoustics_nim` 40-90 Hz concrete sub-slam + heavy damped armor clank
  var accent = ta.StereoPcm(
    sampleRate: SampleRate,
    left: newSeq[float64](TotalSamples),
    right: newSeq[float64](TotalSamples)
  )
  ta.addSubLock(accent, RescueMechSpec, 1.350, -0.12, 1.75, 0x1350A1'u64)
  ta.addSubLock(accent, RescueMechSpec, 1.370,  0.14, 1.35, 0x1350A2'u64)
  ta.addModalPlate(accent, RescueMechSpec, 1.352, ta.msHeavyChassis, -0.20, 0.88, 0.0, 3, 0x1350B1'u64)
  ta.addModalPlate(accent, RescueMechSpec, 1.374, ta.msArmorPanel,    0.22, 0.70, 0.0, 2, 0x1350B2'u64)
  ta.addModalPlate(accent, RescueMechSpec, 1.445, ta.msHeavyChassis,  0.00, 0.42, 0.0, 2, 0x1350B3'u64)

  # Dedicated 42-88 Hz physical concrete slab shockwave thump (commanding sub-120 Hz weight, tight 0.48 s decay)
  let sr = float64(SampleRate)
  let i0 = int(round(1.350 * sr))
  let nSlab = min(TotalSamples - i0, int(round(0.50 * sr)))
  for k in 0 ..< nSlab:
    let dt = float64(k) / sr
    let att = min(1.0, dt / 0.0028)
    let ph1 = TwoPi * (44.0 * dt + 44.0 * 0.044 * (1.0 - exp(-dt / 0.044)))
    let ph2 = TwoPi * (72.0 * dt + 36.0 * 0.030 * (1.0 - exp(-dt / 0.030)))
    let ph3 = TwoPi * (56.0 * dt + 22.0 * 0.055 * (1.0 - exp(-dt / 0.055)))
    let slab = (0.78 * sin(ph1) * exp(-dt / 0.165) +
                0.38 * sin(ph2) * exp(-dt / 0.088) +
                0.42 * sin(ph3) * exp(-dt / 0.195)) * att
    let thump = tanh(slab * 1.15) * 1.18
    result.left[i0 + k]  += thump * 0.98
    result.right[i0 + k] += thump * 0.96

  # Real concrete gravel & rock spall scatter radiating outward across the helipad (1.355 - 1.88 s)
  let gravelAtom  = bank.atoms[resolveAtomKey(StudioAtom, faOutdoorsGravelStepCrisp)]
  let chipAtom    = bank.atoms[resolveAtomKey(StudioAtom, faOutdoorsWoodStepDry)]
  let crackleAtom = bank.atoms[resolveAtomKey(StudioAtom, faOutdoorsCampfireCrackleBed)]
  let gravelScatter = [
    (1.356, 0.64, -0.52, 0.46, 0.00, 0.24),
    (1.378, 0.78,  0.56, 0.42, 0.04, 0.22),
    (1.415, 0.96, -0.68, 0.34, 0.08, 0.20),
    (1.462, 1.14,  0.64, 0.28, 0.12, 0.18),
    (1.525, 1.26, -0.44, 0.22, 0.15, 0.16),
    (1.610, 1.38,  0.48, 0.16, 0.18, 0.14),
    (1.720, 1.18, -0.32, 0.11, 0.20, 0.12)
  ]
  for g in gravelScatter:
    fs.triggerAtom(result, gravelAtom, g[0], rate = g[1], pan = g[2], gain = g[3],
                   lpHz = 5800.0, hpHz = 220.0, sliceStartSec = g[4], sliceDurSec = g[5],
                   fadeInMs = 2.0, fadeOutMs = 26.0)
  for c in [
    (1.364, 0.72, -0.38, 0.26), (1.396, 0.94, 0.42, 0.22),
    (1.448, 1.18, -0.58, 0.16), (1.512, 1.34, 0.52, 0.12)
  ]:
    fs.triggerAtom(result, chipAtom, c[0], rate = c[1], pan = c[2], gain = c[3],
                   lpHz = 3400.0, hpHz = 260.0, sliceStartSec = 0.0, sliceDurSec = 0.13,
                   fadeInMs = 1.5, fadeOutMs = 18.0)
  fs.triggerAtom(result, crackleAtom, 1.365, rate = 1.18, pan = -0.35, gain = 0.26,
                 lpHz = 6600.0, hpHz = 850.0, sliceStartSec = 0.15, sliceDurSec = 0.38,
                 fadeInMs = 4.0, fadeOutMs = 90.0)
  fs.triggerAtom(result, crackleAtom, 1.385, rate = 1.32, pan = 0.38, gain = 0.24,
                 lpHz = 7000.0, hpHz = 950.0, sliceStartSec = 0.72, sliceDurSec = 0.34,
                 fadeInMs = 4.0, fadeOutMs = 90.0)

  for i in 0 ..< TotalSamples:
    result.left[i]  = tanh((result.left[i] + accent.left[i] * 0.88) * 0.72) * 1.28
    result.right[i] = tanh((result.right[i] + accent.right[i] * 0.88) * 0.72) * 1.28

  # Alpine valley double-ridge slapback echo so the concrete slam rings across the mountain peaks
  fs.applyExteriorSlapback(result, delayMs = 178.0, wet = 0.24, dampHz = 1950.0)
  fs.applyExteriorSlapback(result, delayMs = 342.0, wet = 0.12, dampHz = 1150.0)
  fs.applyAcousticSpace(result, wet = 0.14, decay = 0.42, dampHz = 3600.0)
  fs.normalizePeak(result, 0.94)
  fs.applyEdgeFades(result, 12.0, 140.0)

# ---------------------------------------------------------------------------
# Bus 4: Power-Up Rise & Staggered Pneumatic Deployment (1.95 - 3.60 s+)
# ---------------------------------------------------------------------------

proc renderBus4MechDeploy(bank: fs.FoleyBank): fs.StereoPcm =
  var controls = newJObject()
  var impacts = newJArray()

  # Heavy hydraulic torso lift servo whine (1.95 - 3.30 s) lifting the 4.2 m torso upright
  var torsoL = newJArray()
  var torsoR = newJArray()
  for pair in [
    (0.00, 0.00), (1.93, 0.00), (2.00, 1.35), (2.26, 1.72),
    (2.54, 1.88), (2.82, 1.62), (3.08, 1.15), (3.24, 0.42),
    (3.34, 0.00), (DurationSec, 0.00)
  ]:
    torsoL.addControlRow(pair[0], pair[1], -0.28, 4.2)
    torsoR.addControlRow(pair[0], pair[1] * 0.96, 0.28, 4.2)
  controls[$avTorsoServo & ".L"] = torsoL
  controls[$avTorsoServo & ".R"] = torsoR

  # Upper spine & shoulder collar extension actuator (2.10 - 3.22 s)
  var spineL = newJArray()
  var spineR = newJArray()
  for pair in [
    (0.00, 0.00), (2.08, 0.00), (2.18, 1.22), (2.48, 1.56),
    (2.76, 1.48), (3.02, 1.12), (3.20, 0.28), (3.28, 0.00),
    (DurationSec, 0.00)
  ]:
    spineL.addControlRow(pair[0], pair[1], -0.38, 4.3)
    spineR.addControlRow(pair[0], pair[1] * 0.95, 0.38, 4.3)
  controls[$avSpineHydraulic & ".L"] = spineL
  controls[$avSpineHydraulic & ".R"] = spineR

  # Staggered pneumatic exhaust pulses aligned to the 5 deployment locks
  var pneu = newJArray()
  for pair in [
    (0.00, 0.00,  0.00), (2.13, 0.00, -0.42), (2.16, 0.88, -0.42), (2.26, 0.04, -0.42),
    (2.36, 0.02,  0.42), (2.39, 0.86,  0.42), (2.49, 0.04,  0.42),
    (2.60, 0.02, -0.22), (2.63, 0.92, -0.22), (2.74, 0.04, -0.22),
    (2.88, 0.02,  0.18), (2.91, 0.82,  0.18), (3.02, 0.04,  0.18),
    (3.16, 0.02,  0.00), (3.19, 0.78,  0.00), (3.32, 0.00,  0.00),
    (DurationSec, 0.00, 0.00)
  ]:
    pneu.addControlRow(pair[0], pair[1], pair[2], 4.2)
  controls[$avPneumatic] = pneu

  # Exact staggered lock timestamps: t = 2.15, 2.38, 2.62, 2.90, 3.18 s + searchlight relay at 3.25 s!
  impacts.addImpactSynced(evFinLock,          2.150, 1.36, -0.42, 4.2)  # Left dorsal fin lock
  impacts.addImpactSynced(evFinLock,          2.380, 1.40,  0.42, 4.2)  # Right dorsal fin lock
  impacts.addImpactSynced(evCollarLock,       2.620, 1.52, -0.20, 4.2)  # Pectoral/shoulder collar lock
  impacts.addImpactSynced(evCheekGuard,       2.900, 1.42,  0.18, 4.1)  # Helmet cheek-guard snap
  impacts.addImpactSynced(evVisorLock,        3.180, 1.56,  0.00, 4.0)  # Visor shield pin lock
  impacts.addImpactSynced(evSearchlightRelay, 3.250, 1.38,  0.00, 4.0)  # Searchlight power relay hum

  var rendered = fs.renderAcousticRigStage(
    AlpineHelipadRig, bank, controls, impacts, TotalSamples, SampleRate,
    customActuators = initTable[string, seq[float64]](),
    strictIds = true, baseSeed = 2150'u64
  )
  result = rendered.pcm

  # Physical `universal_transform_acoustics_nim` planetary gearmotor torso lift + titanium slides + locks
  var mechPhys = ta.StereoPcm(
    sampleRate: SampleRate,
    left: newSeq[float64](TotalSamples),
    right: newSeq[float64](TotalSamples)
  )
  ta.addServoSweep(mechPhys, RescueMechSpec, 1.96, 1.12, 165.0, 295.0, -0.22, 0.72, withRatchets = true, seed = 0x2001'u64)
  ta.addServoSweep(mechPhys, RescueMechSpec, 2.04, 1.06, 182.0, 320.0,  0.22, 0.68, withRatchets = true, seed = 0x2002'u64)

  ta.addMetalScrape(mechPhys, RescueMechSpec, 2.06, 0.10, 740.0, 1580.0, -0.40, 0.44, 0x2150'u64)
  ta.addMetalScrape(mechPhys, RescueMechSpec, 2.29, 0.10, 780.0, 1640.0,  0.40, 0.44, 0x2380'u64)
  ta.addMetalScrape(mechPhys, RescueMechSpec, 2.51, 0.12, 620.0, 1380.0, -0.18, 0.48, 0x2620'u64)
  ta.addMetalScrape(mechPhys, RescueMechSpec, 2.81, 0.10, 920.0, 1920.0,  0.18, 0.42, 0x2900'u64)
  ta.addMetalScrape(mechPhys, RescueMechSpec, 3.08, 0.11, 860.0, 1780.0,  0.00, 0.46, 0x3180'u64)

  ta.addModalPlate(mechPhys, RescueMechSpec, 2.150, ta.msArmorPanel, -0.42, 0.76, 0.0, 2, 0x3001'u64)
  ta.addModalPlate(mechPhys, RescueMechSpec, 2.380, ta.msArmorPanel,  0.42, 0.78, 0.0, 2, 0x3002'u64)
  ta.addSubLock(mechPhys,    RescueMechSpec, 2.620, -0.18, 0.70, 0x3003'u64)
  ta.addModalPlate(mechPhys, RescueMechSpec, 2.900, ta.msSmallPin,    0.18, 0.84, 0.0, 3, 0x3004'u64)
  ta.addSubLock(mechPhys,    RescueMechSpec, 3.180,  0.00, 0.68, 0x3005'u64)
  ta.addModalPlate(mechPhys, RescueMechSpec, 3.180, ta.msArmorPanel,  0.00, 0.80, 0.0, 2, 0x3006'u64)

  for i in 0 ..< TotalSamples:
    result.left[i]  += mechPhys.left[i] * 0.84
    result.right[i] += mechPhys.right[i] * 0.84

  # Searchlight high-voltage ballast power relay hum (t = 3.25 - 4.80 s)
  let sr = float64(SampleRate)
  let railAtom = bank.atoms[resolveAtomKey(StudioAtom, faScifiCommuterRailBed)]
  var humBp = fs.makeBiquad(fs.bmBandpass, 240.0, 1.4, sr)
  let iRelay = int(round(3.250 * sr))
  for i in iRelay ..< TotalSamples:
    let dt = float64(i - iRelay) / sr
    let attack = 1.0 - exp(-dt / 0.038)
    let surge  = 0.35 + 1.05 * exp(-dt / 0.32)
    let tailFade = if dt < 1.15: 1.0 else: max(0.0, 1.0 - (dt - 1.15) / 0.55)
    let env = attack * surge * tailFade * 0.13
    let tex = sampleAtomLoop(railAtom, float64(i - iRelay) * 0.84)
    let mains = 0.52 * sin(TwoPi * 120.0 * dt) + 0.28 * sin(TwoPi * 240.0 * dt + 0.4) + 0.14 * sin(TwoPi * 360.0 * dt)
    let ballast = humBp.tick(mains * (0.68 + 0.32 * abs(tex)) + tex * 0.42) * env
    result.left[i]  += ballast * 0.96
    result.right[i] += ballast * 1.04

  fs.applyExteriorSlapback(result, delayMs = 158.0, wet = 0.15, dampHz = 2800.0)
  fs.applyAcousticSpace(result, wet = 0.12, decay = 0.36, dampHz = 4200.0)
  fs.normalizePeak(result, 0.86)
  fs.applyEdgeFades(result, 12.0, 160.0)

# ---------------------------------------------------------------------------
# Bus 5: Pit Crew Marshall Grounded Presence (1.45 - 4.50 s)
# ---------------------------------------------------------------------------

proc renderBus5PitCrew(bank: fs.FoleyBank): fs.StereoPcm =
  var controls = newJObject()
  var impacts = newJArray()

  # Heavy marshall boots stepping back on concrete grit (t = 1.55 s, 1.90 s, subtle settle 2.24 s)
  impacts.addImpactSynced(evMarshallBoot, 1.550, 1.24, 0.50, 2.6)
  impacts.addImpactSynced(evMarshallBoot, 1.900, 1.14, 0.58, 2.8)
  impacts.addImpactSynced(evMarshallBoot, 2.240, 0.62, 0.56, 2.9)

  var rendered = fs.renderAcousticRigStage(
    AlpineHelipadRig, bank, controls, impacts, TotalSamples, SampleRate,
    customActuators = initTable[string, seq[float64]](),
    strictIds = true, baseSeed = 1550'u64
  )
  result = rendered.pcm

  let gravelAtom = bank.atoms[resolveAtomKey(StudioAtom, faOutdoorsGravelStepCrisp)]
  let clothAtom  = bank.atoms[resolveAtomKey(StudioAtom, faCafeClothBrushSoft)]
  fs.triggerAtom(result, gravelAtom, 1.568, rate = 1.14, pan = 0.52, gain = 0.40,
                 lpHz = 6200.0, hpHz = 420.0, sliceStartSec = 0.10, sliceDurSec = 0.16,
                 fadeInMs = 2.0, fadeOutMs = 24.0)
  fs.triggerAtom(result, gravelAtom, 1.918, rate = 0.88, pan = 0.60, gain = 0.38,
                 lpHz = 5800.0, hpHz = 360.0, sliceStartSec = 0.18, sliceDurSec = 0.18,
                 fadeInMs = 2.0, fadeOutMs = 24.0)
  fs.triggerAtom(result, clothAtom, 3.635, rate = 0.92, pan = 0.54, gain = 0.28,
                 lpHz = 3800.0, hpHz = 280.0, sliceStartSec = 0.05, sliceDurSec = 0.18,
                 fadeInMs = 8.0, fadeOutMs = 30.0)
  fs.triggerAtom(result, gravelAtom, 4.180, rate = 1.04, pan = 0.56, gain = 0.22,
                 lpHz = 4800.0, hpHz = 340.0, sliceStartSec = 0.06, sliceDurSec = 0.14,
                 fadeInMs = 3.0, fadeOutMs = 26.0)

  # Faint Helmet VHF Radio Squelch & Status Chirp (t = 3.70 s)
  # Crisp, subtle human-scale foreground VHF transmission (680-3250 Hz bandpass)
  var radio = newStereo()
  let switchAtom = bank.atoms[resolveAtomKey(StudioAtom, faScifiConsoleSwitchClick)]
  let bellAtom   = bank.atoms[resolveAtomKey(StudioAtom, faCafeRegisterBellClick)]
  let alarmAtom  = bank.atoms[resolveAtomKey(StudioAtom, faScifiHullWarningAlarm)]
  let airAtom    = bank.atoms[resolveAtomKey(StudioAtom, faCafeEspressoSteamBed)]

  # PTT key-up click (t = 3.700 s)
  fs.triggerAtom(radio, switchAtom, 3.700, rate = 1.38, pan = 0.52, gain = 0.72,
                 lpHz = 3600.0, hpHz = 850.0, sliceStartSec = 0.0, sliceDurSec = 0.030,
                 fadeInMs = 1.0, fadeOutMs = 6.0)
  # Dual-pulse VHF roger/telemetry chirp (3.716 s & 3.782 s)
  fs.triggerAtom(radio, alarmAtom, 3.716, rate = 0.94, pan = 0.52, gain = 0.56,
                 lpHz = 3100.0, hpHz = 900.0, sliceStartSec = 0.08, sliceDurSec = 0.052,
                 fadeInMs = 2.0, fadeOutMs = 10.0)
  fs.triggerAtom(radio, bellAtom, 3.782, rate = 0.72, pan = 0.52, gain = 0.52,
                 lpHz = 3200.0, hpHz = 950.0, sliceStartSec = 0.02, sliceDurSec = 0.060,
                 fadeInMs = 2.0, fadeOutMs = 12.0)
  # VHF carrier squelch tail ("kshht", 3.850 - 3.945 s)
  fs.triggerAtom(radio, airAtom, 3.850, rate = 1.18, pan = 0.52, gain = 0.62,
                 lpHz = 3400.0, hpHz = 720.0, sliceStartSec = 0.35, sliceDurSec = 0.095,
                 fadeInMs = 2.0, fadeOutMs = 20.0)

  let sr = float64(SampleRate)
  var vhfHpL = fs.makeBiquad(fs.bmHighpass, 680.0, 0.85, sr)
  var vhfHpR = fs.makeBiquad(fs.bmHighpass, 680.0, 0.85, sr)
  var vhfLpL = fs.makeBiquad(fs.bmLowpass, 3250.0, 0.85, sr)
  var vhfLpR = fs.makeBiquad(fs.bmLowpass, 3250.0, 0.85, sr)
  for i in 0 ..< TotalSamples:
    let rl = tanh(vhfLpL.tick(vhfHpL.tick(radio.left[i])) * 2.4) * 0.52
    let rr = tanh(vhfLpR.tick(vhfHpR.tick(radio.right[i])) * 2.4) * 0.52
    result.left[i]  += rl
    result.right[i] += rr

  fs.applyAcousticSpace(result, wet = 0.07, decay = 0.26, dampHz = 4400.0)
  fs.applyEdgeFades(result, 12.0, 120.0)

# ---------------------------------------------------------------------------
# Main Runner -> `build/alpine_helipad/stems/*.f32` + `stems_manifest.json`
# ---------------------------------------------------------------------------

proc main() =
  let outDir =
    if paramCount() >= 1: paramStr(1)
    else: "build/alpine_helipad/stems"
  createDir(outDir)

  let bank = loadStudioBank()

  let stems = [
    ("bus1_alpine_wind", renderBus1AlpineWind(bank)),
    ("bus2_thrusters",   renderBus2Thrusters(bank)),
    ("bus3_touchdown",   renderBus3Touchdown(bank)),
    ("bus4_mech_deploy", renderBus4MechDeploy(bank)),
    ("bus5_pit_crew",    renderBus5PitCrew(bank))
  ]

  var manifestStems = newJArray()
  for item in stems:
    let (name, pcm) = item
    let path = outDir / (name & ".f32")
    writeStereoF32(path, pcm)
    let st = stemStats(pcm)
    echo "Rendered stem: ", path, " (rms=", formatFloat(st.rmsDb, ffDecimal, 2),
         " dBFS, peak=", formatFloat(st.peakDb, ffDecimal, 2), " dBFS)"
    manifestStems.add(%* {
      "name": name,
      "file": name & ".f32",
      "rms_dbfs": round(st.rmsDb * 100.0) / 100.0,
      "peak_dbfs": round(st.peakDb * 100.0) / 100.0
    })

  let manifest = %* {
    "scene": "alpine_helipad",
    "rate": SampleRate,
    "channels": 2,
    "samples": TotalSamples,
    "duration_s": DurationSec,
    "fps": 24,
    "frames": 120,
    "stems": manifestStems,
    "cues": {
      "wind_bed": [0.00, 5.00],
      "thruster_descent": [0.00, 1.50],
      "thruster_spindown": [1.35, 2.60],
      "touchdown_impact": 1.35,
      "knee_compression": [1.35, 1.95],
      "torso_rise": [1.95, 3.25],
      "pneumatic_locks": [2.15, 2.38, 2.62, 2.90, 3.18],
      "searchlight_relay": 3.25,
      "marshall_boots": [1.55, 1.90],
      "helmet_radio_chirp": 3.70
    }
  }
  writeFile(outDir / "stems_manifest.json", pretty(manifest))
  echo "Alpine Helipad 5-bus stems ready in ", outDir, " (", TotalSamples, " samples @ ", SampleRate, " Hz)"

when isMainModule:
  main()
