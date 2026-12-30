## Freight Elevator Drop — 5-Bus Industrial Thriller Stem Renderer (48 kHz Stereo Nim)
##
## Renders 5 isolated 48 kHz stereo float32 stems (8.000 s, 384,000 samples, 192 frames @ 24 fps)
## into `build/freight_elevator/stems/` for studio mastering by `elevator_mix.py`:
##   1. `bus1_shaft_motor.f32`    — 0.00-2.40 s vintage traction hoist motor, steel guide-rail rollers &
##                                  hollow brick shaft cavern; 2.40-2.68 s breathless freefall silence drop
##                                  & rising shaft wind whoosh; 2.68-8.00 s dead stopped shaft stillness,
##                                  faint 60 Hz filament buzz & distant brick-shaft water drips / cable settle
##   2. `bus2_snap_catch.f32`     — t = 2.40 s sharp whip-crack steel cable snap; t = 2.68 s massive
##                                  emergency-catch slam (iron safety dogs biting steel T-rails, 42-85 Hz
##                                  shaft sub shockwave, metallic rail screech/sparks & 140/290 ms shaft echoes)
##   3. `bus3_cart_toolboxes.f32` — t = 2.74 s heavy wheeled steel cart slam onto treadplate + t = 2.88 s
##                                  secondary hop & caster roll; t = 2.78, 2.94, 3.16, 3.42 s staggered hollow
##                                  enameled steel toolbox slams & Box A hinged lid slam shut
##   4. `bus4_tool_cascade.f32`   — 2.76-4.65 s stereo-panned cascading clatter of 8 forged steel wrenches,
##                                  ball-peen hammer & brass oil can bouncing and skittering to rest
##   5. `bus5_lamp_creaks.f32`    — 2.68-2.90 s delicate electrical filament flicker crackle; periodic damped
##                                  overhead lamp-guard chain creaks at pendulum apices (t = 3.10, 3.82, 4.55,
##                                  5.28, 6.02, 6.76, 7.48 s) & subtle filament hum

import std/[json, math, os, strutils, tables]
import ../../cg/universal_engine_acoustics_nim/src/engine_acoustics_lib as ea
import ../../cg/universal_foley_sampler_nim/src/foley_sampler_lib as fs
import ../../cg/universal_transform_acoustics_nim/src/transform_acoustics_lib as ta

const
  SampleRate* = 48000
  DurationSec* = 8.0
  TotalSamples* = int(round(DurationSec * float64(SampleRate)))
  TwoPi = 2.0 * PI

  # Vintage riveted steel freight elevator cage & cast-iron safety dogs spec
  FreightCageSpec = ta.MechSpec(
    name: "VintageFreightElevatorCage",
    massScale: 2.35,
    metalBrightness: 1.18,
    servoBaseHz: 118.0,
    servoGain: 0.42,
    ratchetPitchScale: 1.05,
    ratchetGain: 0.48,
    plateGain: 0.84,
    scrapeGain: 0.88,
    pneumaticGain: 0.52,
    subWeight: 1.00,
    morphGain: 0.40,
    roomWet: 0.0,
    roomDecay: 0.36
  )

static:
  doAssert ta.validateMechSpec(FreightCageSpec)

# ---------------------------------------------------------------------------
# 1. Vintage Overhead Hoist Traction Motor & Worm-Gear Sheave (`defineEngine`)
# ---------------------------------------------------------------------------

ea.defineEngine VintageHoistMotor:
  cylinders = 6
  banks = 1
  vAngleDeg = 0.0
  firingOrder = @[1, 5, 3, 6, 2, 4]
  primaryLengthsM = @[0.92, 0.94, 0.91, 0.95, 0.93, 0.96]
  collectorLengthM = 2.10
  exhaustSoundSpeedMs = 460.0
  collectorReflection = 0.52
  collectorDampHz = 1280.0
  waveSteepenDrive = 1.35
  exhaustHighpassHz = 28.0
  bankBalanceL = 1.00
  bankBalanceR = 0.95
  bankDelayMs = 0.35
  intakeFreq1Hz = 240.0
  intakeFreq2Hz = 680.0
  intakeLevel = 0.22
  turbulenceLevel = 0.34
  gearboxWhineLevel = 0.055
  gearboxToothFactor = 14.0
  overrunPopLevel = 0.00
  shiftBarkLevel = 0.00
  engineBrakeRasp = 0.08
  cycleDispersion = 0.14
  blowdownWidthDeg = 74.0
  idleRpm = 420.0
  redlineRpm = 2400.0
  upshiftCutMs = 20.0
  gearRatios = @[1.00]
  # Cast-iron hoist room & brick shaft resonance formants
  formant(58.0,  0.95, 8.8)
  formant(116.0, 1.05, 7.2)
  formant(235.0, 1.15, 4.0)
  formant(540.0, 1.25, 2.0)

# ---------------------------------------------------------------------------
# 2. Compile-Time Catalog-Bound Acoustic Rig (`FreightElevatorRig`)
# ---------------------------------------------------------------------------

fs.bindFoleyCatalog(StudioAtom, staticRead("../../departments/sound-design/foley_lib/catalog.json"))

fs.defineAcousticRig FreightElevatorRig, StudioAtom:
  environment:
    ground = surfDryConcrete
    roomWet = 0.0
    roomDecay = 0.38
    roomDampHz = 3600.0
    rangeRefM = 4.2
    rangeOffsetM = 2.2
    cutFadeMs = 4.0
    duckActuatorsDb = 0.0
    duckAmbienceDb = 0.0
    slapbackDelayMs = 0.0
    slapbackWet = 0.0
    distanceWetScale = 0.0

  # --- Continuous Actuators ---
  actuator avGuideRollers, space = msLocalRelative, speedThreshold = 0.04:
    grain faScifiCommuterRailBed,   rate = 0.78, gain = 0.30, grainSec = 0.34, pitchDepth = 0.12, lpHz = 1850.0, hpHz = 45.0
    grain faMechCompressorMotorBed, rate = 0.74, gain = 0.26, grainSec = 0.38, pitchDepth = 0.10, lpHz = 1400.0, hpHz = 38.0
    grain faMechChainDriveIdleBed,  rate = 0.62, gain = 0.16, grainSec = 0.30, pitchDepth = 0.14, lpHz = 2400.0, hpHz = 140.0

  actuator avCasterRoll, space = msLocalRelative, speedThreshold = 0.04:
    grain faScifiCommuterRailBed,   rate = 1.24, gain = 0.24, grainSec = 0.20, pitchDepth = 0.18, lpHz = 3200.0, hpHz = 220.0
    grain faMechRatchetLoop,        rate = 0.78, gain = 0.14, grainSec = 0.16, pitchDepth = 0.20, lpHz = 4600.0, hpHz = 560.0
    grain faMechHandleCreakClick2,  rate = 0.92, gain = 0.18, grainSec = 0.18, pitchDepth = 0.16, lpHz = 3600.0, hpHz = 340.0

  # --- Mechanical & Surface Contacts ---
  contact evCableSnap, fromSurface = surfDrySteel, toSurface = surfAir:
    layer faMechPneumaticBurst1,    rate = 1.48, gain = 0.92, span = 0.16, lpHz = 9800.0, hpHz = 420.0
    layer faMechMetalClang3,        rate = 1.38, gain = 0.86, span = 0.22, delay = 0.002, lpHz = 8600.0, hpHz = 280.0
    layer faMechLatchSlamTight,     rate = 1.18, gain = 0.78, span = 0.14, delay = 0.001, lpHz = 6800.0, hpHz = 160.0
    layer faMechPneumaticBurst3,    rate = 1.22, gain = 0.54, span = 0.18, delay = 0.008, lpHz = 5600.0, hpHz = 260.0
    layer faMechHeavyLockImpact,    rate = 0.88, gain = 0.52, span = 0.16, delay = 0.004, lpHz = 3800.0, hpHz = 80.0
    seismic 0.30

  contact evEmergencyCatch, fromSurface = surfDrySteel, toSurface = surfDrySteel:
    layer faMechHeavyDoorSlam1,     rate = 0.38, gain = 0.96, span = 0.42, lpHz = 2600.0, hpHz = 26.0
    layer faMechHeavyLockImpact,    rate = 0.40, gain = 0.90, span = 0.32, delay = 0.002, lpHz = 2200.0, hpHz = 26.0
    layer faScifiDeepHullGong,      rate = 0.32, gain = 0.52, span = 0.34, delay = 0.005, lpHz = 480.0,  hpHz = 28.0
    roundRobin @[faMechMetalClang1, faMechMetalClang2, faMechMetalClang4], rate = 0.74, gain = 0.68, span = 0.34, delay = 0.003, lpHz = 6400.0, hpHz = 210.0
    layer faMechHydraulicClunk1,    rate = 0.52, gain = 0.54, span = 0.28, delay = 0.010, lpHz = 2800.0, hpHz = 55.0
    layer faMechHeavyDoorSlam2,     rate = 0.68, gain = 0.48, span = 0.28, delay = 0.006, lpHz = 5400.0, hpHz = 220.0
    seismic 0.95

  contact evCartSlam, fromSurface = surfDrySteel, toSurface = surfDrySteel:
    layer faMechHeavyDoorSlam1,     rate = 0.56, gain = 0.92, span = 0.34, lpHz = 3400.0, hpHz = 34.0
    layer faMechHeavyLockImpact,    rate = 0.62, gain = 0.76, span = 0.24, delay = 0.003, lpHz = 2800.0, hpHz = 42.0
    roundRobin @[faMechMetalClang1, faMechMetalClang2], rate = 0.82, gain = 0.54, span = 0.28, delay = 0.005, lpHz = 5400.0, hpHz = 180.0
    layer faMechHydraulicClunk2,    rate = 0.72, gain = 0.42, span = 0.22, delay = 0.012, lpHz = 3100.0, hpHz = 90.0
    seismic 0.60

  contact evToolboxSlam, fromSurface = surfDrySteel, toSurface = surfDrySteel:
    roundRobin @[faMechMetalClang1, faMechMetalClang2, faMechMetalClang3, faMechMetalClang4], rate = 0.98, gain = 0.84, span = 0.26, lpHz = 6200.0, hpHz = 160.0
    layer faMechHeavyDoorSlam2,     rate = 0.88, gain = 0.62, span = 0.24, delay = 0.003, lpHz = 4800.0, hpHz = 120.0
    layer faMechLatchSlamTight,     rate = 1.04, gain = 0.56, span = 0.16, delay = 0.006, lpHz = 5800.0, hpHz = 190.0
    layer faMechHydraulicClunk2,    rate = 0.96, gain = 0.36, span = 0.16, delay = 0.008, lpHz = 2600.0, hpHz = 95.0
    seismic 0.22

  contact evToolboxLidShut, fromSurface = surfDrySteel, toSurface = surfDrySteel:
    layer faMechLatchSlamTight,     rate = 1.24, gain = 0.88, span = 0.18, lpHz = 7200.0, hpHz = 240.0
    layer faMechMetalClang3,        rate = 1.16, gain = 0.64, span = 0.22, delay = 0.002, lpHz = 6800.0, hpHz = 280.0
    layer faMechHandleCreakClick2,  rate = 1.18, gain = 0.42, span = 0.14, delay = 0.005, lpHz = 5600.0, hpHz = 360.0
    seismic 0.12

# ---------------------------------------------------------------------------
# Helpers: Bank Loader, Stereo Buffer Ops, Shaft Reflections & Stem I/O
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

proc addImpactSynced(arr: var JsonNode, id: FreightElevatorRigContact,
                     screenSec, impulse, pan, distM: float64) =
  ## Compensates for `renderAcousticRigStage`'s `d / 343.0` air propagation delay
  ## so transients land on the exact screen frame timestamp.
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

proc addStereoSlap(pcm: var fs.StereoPcm, delayMs, wet, dampHz, hpHz, panInvert: float64) =
  ## Vertical brick-shaft masonry slapback echo (bounces up/down the shaft with slight stereo crossfeed).
  let sr = float64(pcm.sampleRate)
  let dSampL = max(1, int(round((delayMs * 1e-3) * sr)))
  let dSampR = max(1, int(round(((delayMs + 4.5) * 1e-3) * sr)))
  let n = pcm.left.len
  var wetL = newSeq[float64](n)
  var wetR = newSeq[float64](n)
  var lpL = fs.makeBiquad(fs.bmLowpass, dampHz, 0.72, sr)
  var lpR = fs.makeBiquad(fs.bmLowpass, dampHz * 0.96, 0.72, sr)
  var hpL = fs.makeBiquad(fs.bmHighpass, hpHz, 0.707, sr)
  var hpR = fs.makeBiquad(fs.bmHighpass, hpHz, 0.707, sr)
  for i in 0 ..< n:
    let srcL = if i >= dSampL: pcm.left[i - dSampL] * (1.0 - panInvert) + pcm.right[i - dSampL] * panInvert else: 0.0
    let srcR = if i >= dSampR: pcm.right[i - dSampR] * (1.0 - panInvert) + pcm.left[i - dSampR] * panInvert else: 0.0
    wetL[i] = hpL.tick(lpL.tick(srcL))
    wetR[i] = hpR.tick(lpR.tick(srcR))
  for i in 0 ..< n:
    pcm.left[i]  += wetL[i] * wet
    pcm.right[i] += wetR[i] * wet

# ---------------------------------------------------------------------------
# Bus 1: Brick Shaft Room Tone, Traction Motor, Freefall Whoosh & Stillness
# ---------------------------------------------------------------------------

func buildHoistPerformance(): ea.DrivePerformance =
  ## Steady vintage hoist motor descent (0.00 - 2.40 s) then immediate slip-cut.
  result = ea.DrivePerformance(name: "vintage_hoist_descent")
  result.appendSegment(0.00, 760.0, 0.62, 0, false, false)
  result.appendSegment(1.20, 775.0, 0.64, 0, false, false)
  result.appendSegment(2.38, 790.0, 0.66, 0, false, false)
  result.appendSegment(2.46, 440.0, 0.02, 0, false, false)
  result.appendSegment(2.60, 420.0, 0.00, 0, false, false)

proc renderBus1ShaftMotor(bank: fs.FoleyBank): fs.StereoPcm =
  result = newStereo()
  let sr = float64(SampleRate)

  # 1) Overhead traction hoist motor via `universal_engine_acoustics_nim` (cuts sharply at t = 2.40 s!)
  let hoistPerf = buildHoistPerformance()
  var hoistPcm = ea.synthesizeEngine(VintageHoistMotor, hoistPerf, sampleRate = SampleRate, seed = 20261230'u64)
  ea.normalizePeak(hoistPcm, 0.42)

  # 2) Continuous guide-rail roller rumble via `defineAcousticRig` (0.00 - 2.40 s)
  var controls = newJObject()
  var impacts = newJArray()
  var rollL = newJArray()
  var rollR = newJArray()
  for pair in [
    (0.00, 1.05), (0.60, 1.12), (1.35, 1.15), (2.37, 1.18),
    (2.405, 0.00), (DurationSec, 0.00)
  ]:
    rollL.addControlRow(pair[0], pair[1], -0.46, 2.4)
    rollR.addControlRow(pair[0], pair[1] * 0.96, 0.46, 2.4)
  controls[$avGuideRollers & ".L"] = rollL
  controls[$avGuideRollers & ".R"] = rollR

  let rollerStage = fs.renderAcousticRigStage(
    FreightElevatorRig, bank, controls, impacts, TotalSamples, SampleRate,
    customActuators = initTable[string, seq[float64]](),
    strictIds = true, baseSeed = 1001'u64
  )

  # 3) Real recorded foley layers for:
  #    - Brick shaft cavern air (`outdoors/thunder_rumble_bed`)
  #    - Steel cable tension & rail resonance (`scifi/commuter_rail_bed`, `scifi/bowed_metal_drone_1`)
  #    - Freefall shaft-wind rush (`cafe/espresso_steam_bed`, `outdoors/woods_rain_bed`)
  let railAtom  = bank.atoms[resolveAtomKey(StudioAtom, faScifiCommuterRailBed)]
  let bowAtom   = bank.atoms[resolveAtomKey(StudioAtom, faScifiBowedMetalDrone1)]
  let cavAtom   = bank.atoms[resolveAtomKey(StudioAtom, faOutdoorsThunderRumbleBed)]
  let steamAtom = bank.atoms[resolveAtomKey(StudioAtom, faCafeEspressoSteamBed)]
  let rainAtom  = bank.atoms[resolveAtomKey(StudioAtom, faOutdoorsWoodsRainBed)]
  let compAtom  = bank.atoms[resolveAtomKey(StudioAtom, faMechCompressorMotorBed)]

  var hoistLpL = fs.makeBiquad(fs.bmLowpass, 520.0, 0.80, sr)
  var hoistLpR = fs.makeBiquad(fs.bmLowpass, 500.0, 0.80, sr)
  var cavLpL   = fs.makeBiquad(fs.bmLowpass, 210.0, 0.78, sr)
  var cavLpR   = fs.makeBiquad(fs.bmLowpass, 198.0, 0.78, sr)
  var bowBpL   = fs.makeBiquad(fs.bmBandpass, 420.0, 2.6, sr)
  var bowBpR   = fs.makeBiquad(fs.bmBandpass, 465.0, 2.6, sr)
  var rushBpL  = fs.makeBiquad(fs.bmBandpass, 360.0, 1.15, sr)
  var rushBpR  = fs.makeBiquad(fs.bmBandpass, 395.0, 1.15, sr)
  var rushHiL  = fs.makeBiquad(fs.bmBandpass, 1180.0, 1.25, sr)
  var rushHiR  = fs.makeBiquad(fs.bmBandpass, 1290.0, 1.25, sr)
  var humBpL   = fs.makeBiquad(fs.bmBandpass, 145.0, 1.6, sr)
  var humBpR   = fs.makeBiquad(fs.bmBandpass, 150.0, 1.6, sr)
  var hpL      = fs.makeBiquad(fs.bmHighpass, 34.0, 0.707, sr)
  var hpR      = fs.makeBiquad(fs.bmHighpass, 34.0, 0.707, sr)

  let gCavLen  = int(1.40 * sr)
  let gBowLen  = int(1.25 * sr)
  let gAirLen  = int(0.65 * sr)

  var pCavL  = [0.0, float64(cavAtom.samples.len) * 0.44]
  var pCavR  = [float64(cavAtom.samples.len) * 0.23, float64(cavAtom.samples.len) * 0.71]
  var pBowL  = [0.0, float64(bowAtom.samples.len) * 0.47]
  var pBowR  = [float64(bowAtom.samples.len) * 0.26, float64(bowAtom.samples.len) * 0.74]
  var pRailL = [0.0, float64(railAtom.samples.len) * 0.41]
  var pRailR = [float64(railAtom.samples.len) * 0.21, float64(railAtom.samples.len) * 0.68]
  var pCompL = [0.0, float64(compAtom.samples.len) * 0.50]
  var pCompR = [float64(compAtom.samples.len) * 0.25, float64(compAtom.samples.len) * 0.75]
  var pAirL  = [0.0, float64(steamAtom.samples.len) * 0.46]
  var pAirR  = [float64(steamAtom.samples.len) * 0.22, float64(steamAtom.samples.len) * 0.70]
  var pRainL = [0.0, float64(rainAtom.samples.len) * 0.48]
  var pRainR = [float64(rainAtom.samples.len) * 0.29, float64(rainAtom.samples.len) * 0.77]

  let nHoist = hoistPcm.left.len
  for i in 0 ..< TotalSamples:
    let t = float64(i) / sr

    # --- Phase envelopes ---
    # Steady descent motor/rollers (0.00 -> 2.40 s), then instant cut on slip!
    let descentEnv =
      if t < 2.385: 1.0
      elif t < 2.412: 0.5 * (1.0 + cos(PI * (t - 2.385) / 0.027))
      else: 0.0

    # Breathless freefall silence drop (2.40 - 2.68 s): rising shaft wind whoosh accelerates into slam!
    let freefallU = clamp((t - 2.408) / 0.268, 0.0, 1.0)

    # Dead stopped brick-shaft stillness (2.68 - 8.00 s): quiet cavernous hush + subtle 60 Hz filament buzz
    let stillEnv =
      if t < 2.68: 0.0
      elif t < 2.95: (t - 2.68) / 0.27
      else: 1.0

    # Subtle brick-shaft air modulation
    let shaftDraftL = 0.85 + 0.15 * sin(TwoPi * 0.31 * t + 0.2)
    let shaftDraftR = 0.85 + 0.15 * sin(TwoPi * 0.29 * t + 1.4)

    if (i and 31) == 0:
      # Sweep the freefall rushing shaft air upward sharply as drop velocity peaks right before t = 2.68 s
      let fLow = 190.0 + 720.0 * pow(freefallU, 1.35)
      let fHi  = 640.0 + 1850.0 * pow(freefallU, 1.45)
      rushBpL.updateBiquadCoeffs(fs.bmBandpass, fLow, 1.10, sr)
      rushBpR.updateBiquadCoeffs(fs.bmBandpass, fLow * 1.07, 1.10, sr)
      rushHiL.updateBiquadCoeffs(fs.bmBandpass, fHi, 1.25, sr)
      rushHiR.updateBiquadCoeffs(fs.bmBandpass, fHi * 1.08, 1.25, sr)
      # Gentle tension creep on steel hoist cable bow-drone during descent
      let tensionShift = if t < 2.40: (t / 2.40) * 95.0 else: 0.0
      bowBpL.updateBiquadCoeffs(fs.bmBandpass, 380.0 + tensionShift, 2.8, sr)
      bowBpR.updateBiquadCoeffs(fs.bmBandpass, 425.0 + tensionShift * 1.05, 2.8, sr)

    var cavL, cavR, bowL, bowR, railL, railR, compL, compR, airL, airR, rainL, rainR = 0.0
    let airRate = 0.54 + 0.62 * freefallU
    for v in 0 .. 1:
      let uC = float64((i + v * (gCavLen div 2)) mod gCavLen) / float64(gCavLen)
      let wC = 0.5 * (1.0 - cos(TwoPi * uC))
      cavL  += sampleAtomLoop(cavAtom, pCavL[v]) * wC
      cavR  += sampleAtomLoop(cavAtom, pCavR[v]) * wC
      railL += sampleAtomLoop(railAtom, pRailL[v]) * wC
      railR += sampleAtomLoop(railAtom, pRailR[v]) * wC
      compL += sampleAtomLoop(compAtom, pCompL[v]) * wC
      compR += sampleAtomLoop(compAtom, pCompR[v]) * wC
      pCavL[v]  += 0.62
      pCavR[v]  += 0.65
      pRailL[v] += 0.72
      pRailR[v] += 0.75
      pCompL[v] += 0.68
      pCompR[v] += 0.71

      let uB = float64((i + v * (gBowLen div 2)) mod gBowLen) / float64(gBowLen)
      let wB = 0.5 * (1.0 - cos(TwoPi * uB))
      bowL += sampleAtomLoop(bowAtom, pBowL[v]) * wB
      bowR += sampleAtomLoop(bowAtom, pBowR[v]) * wB
      pBowL[v] += 0.56 + 0.10 * (if t < 2.40: t / 2.40 else: 0.0)
      pBowR[v] += 0.59 + 0.10 * (if t < 2.40: t / 2.40 else: 0.0)

      let uA = float64((i + v * (gAirLen div 2)) mod gAirLen) / float64(gAirLen)
      let wA = 0.5 * (1.0 - cos(TwoPi * uA))
      airL  += sampleAtomLoop(steamAtom, pAirL[v]) * wA
      airR  += sampleAtomLoop(steamAtom, pAirR[v]) * wA
      rainL += sampleAtomLoop(rainAtom, pRainL[v]) * wA
      rainR += sampleAtomLoop(rainAtom, pRainR[v]) * wA
      pAirL[v]  += airRate
      pAirR[v]  += airRate * 1.04
      pRainL[v] += airRate * 0.92
      pRainR[v] += airRate * 0.96

    # (A) 0.00 - 2.40 s: Vintage hoist motor + guide-rail rollers + brick-shaft air + cable hum
    let hRawL = if i < nHoist: hoistPcm.left[i] else: 0.0
    let hRawR = if i < nHoist: hoistPcm.right[i] else: 0.0
    let hoistL = hoistLpL.tick(hRawL) * 0.62
    let hoistR = hoistLpR.tick(hRawR) * 0.62

    let cavSubL = cavLpL.tick(cavL * 0.72 + compL * 0.34)
    let cavSubR = cavLpR.tick(cavR * 0.72 + compR * 0.34)

    let cableResL = bowBpL.tick(bowL * 0.65 + railL * 0.35) * (0.20 + 0.14 * (if t < 2.40: t / 2.40 else: 0.0))
    let cableResR = bowBpR.tick(bowR * 0.65 + railR * 0.35) * (0.20 + 0.14 * (if t < 2.40: t / 2.40 else: 0.0))

    let activeDescentL = (hoistL + rollerStage.pcm.left[i] * 1.15 + cavSubL * 0.80 + cableResL) * descentEnv
    let activeDescentR = (hoistR + rollerStage.pcm.right[i] * 1.15 + cavSubR * 0.80 + cableResR) * descentEnv

    # (B) 2.40 - 2.68 s: Breathless freefall silence drop + sharply rising shaft wind whoosh
    #     Drops quiet right after snap (2.42 - 2.53 s), then surges steeply (2.53 - 2.68 s) into slam!
    let rushSurge = pow(freefallU, 2.30) * clamp((t - 2.480) / 0.045, 0.0, 1.0)
    let rushCut =
      if t <= 2.678: 1.0
      elif t <= 2.705: 1.0 - (t - 2.678) / 0.027
      else: 0.0
    let rushEnv = rushSurge * rushCut
    let rushL = (rushBpL.tick(airL * 0.62 + rainL * 0.38) * 2.25 +
                 rushHiL.tick(airL * 0.55 + rainL * 0.45) * 1.65 +
                 cavSubL * 0.85) * rushEnv
    let rushR = (rushBpR.tick(airR * 0.62 + rainR * 0.38) * 2.25 +
                 rushHiR.tick(airR * 0.55 + rainR * 0.45) * 1.65 +
                 cavSubR * 0.85) * rushEnv

    # (C) 2.68 - 8.00 s: Dead stopped shaft stillness + faint 60 Hz filament/ballast buzz
    #     Phase-decorrelated stereo cavern + subtle textured 60/120/180 Hz hum
    let mainsWaveL = 0.56 * sin(TwoPi * 60.0 * t) + 0.28 * sin(TwoPi * 120.0 * t + 0.4) + 0.16 * sin(TwoPi * 180.0 * t + 1.1)
    let mainsWaveR = 0.56 * sin(TwoPi * 60.0 * t + 0.35) + 0.28 * sin(TwoPi * 120.0 * t + 1.05) + 0.16 * sin(TwoPi * 180.0 * t + 1.9)
    let filBuzzL = humBpL.tick(mainsWaveL * (0.40 + 0.60 * abs(railL)) + railL * 0.26) * 0.032 * stillEnv
    let filBuzzR = humBpR.tick(mainsWaveR * (0.40 + 0.60 * abs(railR)) + railR * 0.26) * 0.030 * stillEnv
    let shaftStillL = cavSubL * 0.075 * shaftDraftL * stillEnv + filBuzzL
    let shaftStillR = cavSubR * 0.075 * shaftDraftR * stillEnv + filBuzzR

    result.left[i]  = hpL.tick(activeDescentL + rushL + shaftStillL)
    result.right[i] = hpR.tick(activeDescentR + rushR + shaftStillR)

  # 4) Rhythmic guide-rail fishplate seam ticks & subtle cable tension creaks during descent (0.00 - 2.35 s)
  let clunkAtom = bank.atoms[resolveAtomKey(StudioAtom, faMechHydraulicClunk1)]
  let creakAtom = bank.atoms[resolveAtomKey(StudioAtom, faMechHandleCreakClick1)]
  let drip1Atom = bank.atoms[resolveAtomKey(StudioAtom, faCafeWaterSplashPour1)]
  let drip2Atom = bank.atoms[resolveAtomKey(StudioAtom, faCafeWaterSplashPour2)]

  # Steel guide-rail fishplate seams passing every ~0.58 s (builds rhythmic momentum before the drop)
  for seam in [
    (0.38, -0.58, 0.26, 0.72),
    (0.96,  0.56, 0.28, 0.76),
    (1.54, -0.54, 0.30, 0.78),
    (2.12,  0.58, 0.32, 0.82)
  ]:
    fs.triggerAtom(result, clunkAtom, seam[0], rate = seam[3], pan = seam[1], gain = seam[2],
                   lpHz = 1450.0, hpHz = 65.0, sliceStartSec = 0.0, sliceDurSec = 0.14,
                   fadeInMs = 2.0, fadeOutMs = 28.0)

  # Subtle strained steel hoist-cable tension creaks right before failure (1.15 s, 1.88 s, 2.26 s)
  for creak in [
    (1.18, 0.86, -0.18, 0.18),
    (1.86, 0.96,  0.22, 0.24),
    (2.26, 1.12, -0.08, 0.30)
  ]:
    fs.triggerAtom(result, creakAtom, creak[0], rate = creak[1], pan = creak[2], gain = creak[3],
                   lpHz = 2800.0, hpHz = 160.0, sliceStartSec = 0.04, sliceDurSec = 0.19,
                   fadeInMs = 6.0, fadeOutMs = 36.0)

  # Distant brick-shaft water drips & masonry settle in the dead stillness (4.92, 6.18, 7.26 s)
  for drip in [
    (4.92, 1.65, -0.68, 0.095, 0.08),
    (6.18, 1.82,  0.64, 0.082, 0.14),
    (7.26, 1.54, -0.56, 0.070, 0.05)
  ]:
    let a = if drip[2] < 0.0: drip1Atom else: drip2Atom
    fs.triggerAtom(result, a, drip[0], rate = drip[1], pan = drip[2], gain = drip[3],
                   lpHz = 4200.0, hpHz = 820.0, sliceStartSec = drip[4], sliceDurSec = 0.032,
                   fadeInMs = 1.5, fadeOutMs = 16.0)

  # Faint stressed cable groan / structural brick settle at t = 5.58 s
  fs.triggerAtom(result, creakAtom, 5.58, rate = 0.62, pan = 0.38, gain = 0.085,
                 lpHz = 1650.0, hpHz = 110.0, sliceStartSec = 0.06, sliceDurSec = 0.24,
                 fadeInMs = 12.0, fadeOutMs = 65.0)

  # Brick-shaft vertical acoustic glue (gate slapback softly during 2.41 - 2.66 s freefall drop!)
  var post = newStereo()
  for i in 0 ..< TotalSamples:
    post.left[i] = result.left[i]
    post.right[i] = result.right[i]
  post.addStereoSlap(delayMs = 140.0, wet = 0.14, dampHz = 1800.0, hpHz = 120.0, panInvert = 0.35)
  fs.applyAcousticSpace(post, wet = 0.16, decay = 0.44, dampHz = 2800.0)
  for i in 0 ..< TotalSamples:
    let t = float64(i) / sr
    # Keep the 2.41 - 2.55 s freefall drop genuinely breathless before the rushing wind swells!
    let dropGate =
      if t >= 2.410 and t < 2.540: 0.18 + 0.82 * pow((t - 2.410) / 0.130, 2.0)
      else: 1.0
    result.left[i]  = post.left[i] * dropGate
    result.right[i] = post.right[i] * dropGate
  fs.applyEdgeFades(result, 24.0, 180.0)

# ---------------------------------------------------------------------------
# Bus 2: Cable Snap (t = 2.40 s) & Emergency-Catch Slam (t = 2.68 s)
# ---------------------------------------------------------------------------

proc renderBus2SnapAndCatch(bank: fs.FoleyBank): fs.StereoPcm =
  let sr = float64(SampleRate)

  # --- Part A: Razor-sharp dry STEEL CABLE SNAP at t = 2.400 s ---
  # Rendered separately with tight decay so t = 2.46 - 2.66 s stays a breathless freefall silence drop!
  var snapControls = newJObject()
  var snapImpacts = newJArray()
  snapImpacts.addImpactSynced(evCableSnap, 2.400, 1.38, -0.16, 2.2)
  var snapPcm = fs.renderAcousticRigStage(
    FreightElevatorRig, bank, snapControls, snapImpacts, TotalSamples, SampleRate,
    customActuators = initTable[string, seq[float64]](),
    strictIds = true, baseSeed = 2400'u64
  ).pcm

  var snapPhys = ta.StereoPcm(
    sampleRate: SampleRate,
    left: newSeq[float64](TotalSamples),
    right: newSeq[float64](TotalSamples)
  )
  ta.addModalPlate(snapPhys, FreightCageSpec, 2.400, ta.msSmallPin, -0.18, 0.88, 0.0, 2, 0x2400A1'u64)
  ta.addMetalScrape(snapPhys, FreightCageSpec, 2.402, 0.048, 1750.0, 4400.0, 0.28, 0.72, 0x2400A2'u64)

  let boltAtom = bank.atoms[resolveAtomKey(StudioAtom, faMechMetalDropBolt)]
  fs.triggerAtom(snapPcm, boltAtom, 2.401, rate = 1.68, pan = 0.22, gain = 0.62,
                 lpHz = 8600.0, hpHz = 560.0, sliceStartSec = 0.0, sliceDurSec = 0.085,
                 fadeInMs = 0.8, fadeOutMs = 18.0)

  # Tightly gate cable-snap tail after 2.465 s so the 0.28 s freefall drop hits breathless silence!
  for i in 0 ..< TotalSamples:
    let t = float64(i) / sr
    let snapGate =
      if t < 2.445: 1.0
      elif t < 2.505: 0.5 * (1.0 + cos(PI * (t - 2.445) / 0.060))
      else: 0.0
    snapPcm.left[i]  = tanh((snapPcm.left[i] + snapPhys.left[i] * 0.75) * 0.72) * 0.92 * snapGate
    snapPcm.right[i] = tanh((snapPcm.right[i] + snapPhys.right[i] * 0.75) * 0.72) * 0.92 * snapGate
  # Tiny dry overhead shaft reflection only (no long boom muddying the freefall drop)
  fs.applyAcousticSpace(snapPcm, wet = 0.08, decay = 0.22, dampHz = 3600.0)

  # --- Part B: MASSIVE EMERGENCY-CATCH SLAM at t = 2.680 s ---
  var catchControls = newJObject()
  var catchImpacts = newJArray()
  catchImpacts.addImpactSynced(evEmergencyCatch, 2.680, 1.98, -0.18, 2.2)
  catchImpacts.addImpactSynced(evEmergencyCatch, 2.694, 1.60,  0.22, 2.2)

  var catchPcm = fs.renderAcousticRigStage(
    FreightElevatorRig, bank, catchControls, catchImpacts, TotalSamples, SampleRate,
    customActuators = initTable[string, seq[float64]](),
    strictIds = true, baseSeed = 2680'u64
  ).pcm

  var phys = ta.StereoPcm(
    sampleRate: SampleRate,
    left: newSeq[float64](TotalSamples),
    right: newSeq[float64](TotalSamples)
  )
  # Fierce iron safety-dog screech biting vertical steel T-rails (2.656 -> 2.755 s)
  ta.addMetalScrape(phys, FreightCageSpec, 2.656, 0.092, 1480.0, 3850.0, -0.70, 1.15, 0x2652A1'u64)
  ta.addMetalScrape(phys, FreightCageSpec, 2.662, 0.098, 1620.0, 4150.0,  0.70, 1.12, 0x2658A2'u64)

  # Massive emergency-catch structural sub-locks & riveted cage impact (t = 2.680 s)
  ta.addSubLock(phys,    FreightCageSpec, 2.680, -0.14, 1.95, 0x2680B1'u64)
  ta.addSubLock(phys,    FreightCageSpec, 2.694,  0.16, 1.55, 0x2680B2'u64)
  ta.addModalPlate(phys, FreightCageSpec, 2.680, ta.msHeavyChassis, -0.22, 1.12, 0.0, 3, 0x2680C1'u64)
  ta.addModalPlate(phys, FreightCageSpec, 2.694, ta.msHeavyChassis,  0.24, 0.98, 0.0, 2, 0x2680C2'u64)
  ta.addModalPlate(phys, FreightCageSpec, 2.728, ta.msArmorPanel,    0.00, 0.62, 0.0, 2, 0x2680C3'u64)

  # Real foley metallic rail-bite shriek & iron-spark crackle layered at 2.658 - 2.78 s
  let bow2Atom    = bank.atoms[resolveAtomKey(StudioAtom, faScifiBowedMetalDrone2)]
  let clang4Atom  = bank.atoms[resolveAtomKey(StudioAtom, faMechMetalClang4)]
  let clang2Atom  = bank.atoms[resolveAtomKey(StudioAtom, faMechMetalClang2)]
  let crackleAtom = bank.atoms[resolveAtomKey(StudioAtom, faOutdoorsCampfireCrackleBed)]

  # Fierce steel-on-steel safety-dog rail screech (left & right T-rails)
  fs.triggerAtom(catchPcm, bow2Atom, 2.658, rate = 1.34, pan = -0.68, gain = 0.78,
                 lpHz = 6800.0, hpHz = 1150.0, sliceStartSec = 0.12, sliceDurSec = 0.135,
                 fadeInMs = 8.0, fadeOutMs = 45.0)
  fs.triggerAtom(catchPcm, bow2Atom, 2.664, rate = 1.48, pan = 0.68, gain = 0.74,
                 lpHz = 7000.0, hpHz = 1250.0, sliceStartSec = 0.34, sliceDurSec = 0.130,
                 fadeInMs = 8.0, fadeOutMs = 45.0)
  # Steel-bite spark burst & shear clangs right at catch lock
  fs.triggerAtom(catchPcm, clang4Atom, 2.678, rate = 1.24, pan = -0.56, gain = 0.86,
                 lpHz = 8400.0, hpHz = 480.0, sliceStartSec = 0.0, sliceDurSec = 0.24,
                 fadeInMs = 1.0, fadeOutMs = 40.0)
  fs.triggerAtom(catchPcm, clang2Atom, 2.690, rate = 0.94, pan = 0.56, gain = 0.82,
                 lpHz = 7800.0, hpHz = 360.0, sliceStartSec = 0.0, sliceDurSec = 0.26,
                 fadeInMs = 1.0, fadeOutMs = 44.0)
  fs.triggerAtom(catchPcm, crackleAtom, 2.668, rate = 1.44, pan = -0.62, gain = 0.64,
                 lpHz = 9600.0, hpHz = 1600.0, sliceStartSec = 0.18, sliceDurSec = 0.22,
                 fadeInMs = 2.0, fadeOutMs = 55.0)
  fs.triggerAtom(catchPcm, crackleAtom, 2.676, rate = 1.58, pan = 0.62, gain = 0.62,
                 lpHz = 9800.0, hpHz = 1750.0, sliceStartSec = 0.85, sliceDurSec = 0.22,
                 fadeInMs = 2.0, fadeOutMs = 55.0)

  # Dedicated 42-85 Hz brick-shaft structural sub-bass shockwave at t = 2.680 s
  let i0 = int(round(2.680 * sr))
  let nShock = min(TotalSamples - i0, int(round(0.62 * sr)))
  for k in 0 ..< nShock:
    let dt = float64(k) / sr
    let att = min(1.0, dt / 0.0024)
    let ph1 = TwoPi * (44.0 * dt + 14.0 * 0.022 * (1.0 - exp(-dt / 0.022)))
    let ph2 = TwoPi * (62.0 * dt + 12.0 * 0.018 * (1.0 - exp(-dt / 0.018)))
    let ph3 = TwoPi * (81.0 * dt + 10.0 * 0.016 * (1.0 - exp(-dt / 0.016)))
    let shock = (0.80 * sin(ph1) * exp(-dt / 0.195) +
                 0.46 * sin(ph2) * exp(-dt / 0.135) +
                 0.36 * sin(ph3) * exp(-dt / 0.095)) * att
    let sub = tanh(shock * 1.15) * 1.18
    catchPcm.left[i0 + k]  += sub * 0.99
    catchPcm.right[i0 + k] += sub * 0.97

  for i in 0 ..< TotalSamples:
    catchPcm.left[i]  = tanh((catchPcm.left[i] + phys.left[i] * 0.92) * 0.72) * 1.28
    catchPcm.right[i] = tanh((catchPcm.right[i] + phys.right[i] * 0.92) * 0.72) * 1.28

  # Booming brick-shaft vertical slapback echoes at EXACT 140 ms & 290 ms on the emergency-catch slam!
  catchPcm.addStereoSlap(delayMs = 140.0, wet = 0.30, dampHz = 1850.0, hpHz = 55.0, panInvert = 0.42)
  catchPcm.addStereoSlap(delayMs = 290.0, wet = 0.17, dampHz = 1080.0, hpHz = 60.0, panInvert = 0.58)
  fs.applyAcousticSpace(catchPcm, wet = 0.22, decay = 0.52, dampHz = 3100.0)
  fs.normalizePeak(catchPcm, 0.95)

  # Combine tight dry cable snap (2.40 s) + booming catch slam (2.68 s)
  result = newStereo()
  for i in 0 ..< TotalSamples:
    result.left[i]  = snapPcm.left[i] * 0.78 + catchPcm.left[i]
    result.right[i] = snapPcm.right[i] * 0.78 + catchPcm.right[i]
  fs.normalizePeak(result, 0.95)
  fs.applyEdgeFades(result, 12.0, 140.0)

# ---------------------------------------------------------------------------
# Bus 3: Heavy Cart & Battered Metal Toolbox Slams (2.74 - 3.75 s)
# ---------------------------------------------------------------------------

proc renderBus3CartAndToolboxes(bank: fs.FoleyBank): fs.StereoPcm =
  var controls = newJObject()
  var impacts = newJArray()

  # Heavy wheeled steel cart caster roll & shudder across diamond treadplate (2.86 - 3.60 s)
  var casterL = newJArray()
  var casterR = newJArray()
  for pair in [
    (0.00, 0.00), (2.84, 0.00), (2.89, 1.32), (3.06, 1.04),
    (3.26, 0.68), (3.44, 0.34), (3.62, 0.00), (DurationSec, 0.00)
  ]:
    casterL.addControlRow(pair[0], pair[1], -0.26, 2.3)
    casterR.addControlRow(pair[0], pair[1] * 0.92, -0.04, 2.3)
  controls[$avCasterRoll & ".L"] = casterL
  controls[$avCasterRoll & ".R"] = casterR

  # t = 2.740 s: Heavy wheeled steel cart slams back onto steel treadplate!
  impacts.addImpactSynced(evCartSlam,       2.740, 1.72, -0.18, 2.2)
  # t = 2.880 s: Secondary heavy cart hop / front caster bounce!
  impacts.addImpactSynced(evCartSlam,       2.880, 1.04, -0.12, 2.2)

  # Staggered hollow enameled steel toolbox impacts + Box A hinged lid slamming shut:
  # t = 2.78, 2.94, 3.16, 3.42 s
  impacts.addImpactSynced(evToolboxSlam,    2.780, 1.48,  0.26, 2.2)  # Box A main slam onto cart deck
  impacts.addImpactSynced(evToolboxSlam,    2.940, 1.34, -0.34, 2.3)  # Box B hollow steel floor impact
  impacts.addImpactSynced(evToolboxLidShut, 3.160, 1.42,  0.30, 2.1)  # Box A hinged lid slams shut!
  impacts.addImpactSynced(evToolboxSlam,    3.420, 0.88, -0.28, 2.3)  # Box B wobble-settle & latch clank

  var rendered = fs.renderAcousticRigStage(
    FreightElevatorRig, bank, controls, impacts, TotalSamples, SampleRate,
    customActuators = initTable[string, seq[float64]](),
    strictIds = true, baseSeed = 2740'u64
  )
  result = rendered.pcm

  # Physical `universal_transform_acoustics_nim` treadplate plate boom & toolbox sheet-metal panels
  var phys = ta.StereoPcm(
    sampleRate: SampleRate,
    left: newSeq[float64](TotalSamples),
    right: newSeq[float64](TotalSamples)
  )
  # Cart slam damped steel treadplate boom (2.740 s) + secondary hop (2.880 s)
  ta.addSubLock(phys,    FreightCageSpec, 2.740, -0.18, 1.18, 0x2740A1'u64)
  ta.addModalPlate(phys, FreightCageSpec, 2.740, ta.msHeavyChassis, -0.18, 0.96, 0.0, 2, 0x2740A2'u64)
  ta.addModalPlate(phys, FreightCageSpec, 2.880, ta.msArmorPanel,   -0.12, 0.68, 0.0, 2, 0x2880A1'u64)

  # Hollow enameled steel toolbox sheet-metal resonances & lid clasp
  ta.addModalPlate(phys, FreightCageSpec, 2.780, ta.msArmorPanel,    0.26, 0.82, 0.0, 2, 0x2780A1'u64)
  ta.addModalPlate(phys, FreightCageSpec, 2.940, ta.msArmorPanel,   -0.34, 0.74, 0.0, 2, 0x2940A1'u64)
  ta.addModalPlate(phys, FreightCageSpec, 3.160, ta.msSmallPin,      0.30, 0.94, 0.0, 3, 0x3160A1'u64)
  ta.addModalPlate(phys, FreightCageSpec, 3.420, ta.msSmallPin,     -0.28, 0.62, 0.0, 2, 0x3420A1'u64)

  # Subtle extra sheet-metal lid-clasp rattle on Box A at 3.160 s and caster shudder settle at 3.58 s
  let latchAtom = bank.atoms[resolveAtomKey(StudioAtom, faMechLatchSlamTight)]
  let clang1    = bank.atoms[resolveAtomKey(StudioAtom, faMechMetalClang1)]
  let creak2    = bank.atoms[resolveAtomKey(StudioAtom, faMechHandleCreakClick2)]

  fs.triggerAtom(result, latchAtom, 3.176, rate = 1.38, pan = 0.32, gain = 0.44,
                 lpHz = 7600.0, hpHz = 420.0, sliceStartSec = 0.0, sliceDurSec = 0.11,
                 fadeInMs = 1.0, fadeOutMs = 18.0)
  fs.triggerAtom(result, clang1, 3.436, rate = 1.18, pan = -0.30, gain = 0.34,
                 lpHz = 5600.0, hpHz = 280.0, sliceStartSec = 0.0, sliceDurSec = 0.16,
                 fadeInMs = 1.5, fadeOutMs = 26.0)
  fs.triggerAtom(result, creak2, 3.560, rate = 0.88, pan = -0.15, gain = 0.24,
                 lpHz = 3400.0, hpHz = 240.0, sliceStartSec = 0.05, sliceDurSec = 0.18,
                 fadeInMs = 4.0, fadeOutMs = 36.0)

  for i in 0 ..< TotalSamples:
    result.left[i]  = tanh((result.left[i] + phys.left[i] * 0.82) * 0.78) * 1.20
    result.right[i] = tanh((result.right[i] + phys.right[i] * 0.82) * 0.78) * 1.20

  result.addStereoSlap(delayMs = 140.0, wet = 0.18, dampHz = 1950.0, hpHz = 95.0, panInvert = 0.35)
  fs.applyAcousticSpace(result, wet = 0.18, decay = 0.44, dampHz = 3300.0)
  fs.normalizePeak(result, 0.90)
  fs.applyEdgeFades(result, 12.0, 140.0)

# ---------------------------------------------------------------------------
# Bus 4: Cascading Clattering Wrenches, Hammer & Brass Oil Can (2.76 - 4.65 s)
# ---------------------------------------------------------------------------

proc renderBus4ToolCascade(bank: fs.FoleyBank): fs.StereoPcm =
  result = newStereo()

  let clangs = [
    bank.atoms[resolveAtomKey(StudioAtom, faMechMetalClang1)],
    bank.atoms[resolveAtomKey(StudioAtom, faMechMetalClang2)],
    bank.atoms[resolveAtomKey(StudioAtom, faMechMetalClang3)],
    bank.atoms[resolveAtomKey(StudioAtom, faMechMetalClang4)]
  ]
  let boltAtom   = bank.atoms[resolveAtomKey(StudioAtom, faMechMetalDropBolt)]
  let ratchets   = [
    bank.atoms[resolveAtomKey(StudioAtom, faMechRatchetWrench1)],
    bank.atoms[resolveAtomKey(StudioAtom, faMechRatchetWrench2)],
    bank.atoms[resolveAtomKey(StudioAtom, faMechRatchetWrench3)],
    bank.atoms[resolveAtomKey(StudioAtom, faMechRatchetWrench4)]
  ]
  let creak1     = bank.atoms[resolveAtomKey(StudioAtom, faMechHandleCreakClick1)]
  let creak2     = bank.atoms[resolveAtomKey(StudioAtom, faMechHandleCreakClick2)]
  let lockAtom   = bank.atoms[resolveAtomKey(StudioAtom, faMechHeavyLockImpact)]
  let woodAtom   = bank.atoms[resolveAtomKey(StudioAtom, faOutdoorsWoodStepDry)]
  let tapAtom    = bank.atoms[resolveAtomKey(StudioAtom, faCafeTableTapWood)]
  let clinkAtom  = bank.atoms[resolveAtomKey(StudioAtom, faCafeCupClinkSoft)]
  let bellAtom   = bank.atoms[resolveAtomKey(StudioAtom, faCafeRegisterBellClick)]
  let gravelAtom = bank.atoms[resolveAtomKey(StudioAtom, faOutdoorsGravelStepCrisp)]

  # 1) 8 individual forged steel wrenches (varying sizes from heavy 24 mm -> 10 mm spanner),
  #    each with 4 naturally accelerating, amplitude-decaying physics bounces across stereo!
  #    (startSec, baseRate, startPan, panDrift, baseGain, dt1, atomIdx)
  let wrenches = [
    (2.765, 0.84, -0.58, -0.06, 0.72, 0.205, 0),  # Wrench 1: heavy 24 mm box spanner (left tray -> floor)
    (2.815, 0.96,  0.42,  0.07, 0.68, 0.190, 1),  # Wrench 2: 21 mm combo wrench (right cart lip)
    (2.870, 1.12, -0.22, -0.05, 0.64, 0.175, 2),  # Wrench 3: 19 mm open-end wrench (center-left)
    (2.935, 1.26,  0.62,  0.04, 0.58, 0.165, 3),  # Wrench 4: 17 mm wrench (far right treadplate)
    (3.010, 1.04, -0.68,  0.05, 0.56, 0.185, 0),  # Wrench 5: socket ratchet handle (far left)
    (3.105, 1.38,  0.14,  0.08, 0.50, 0.160, 1),  # Wrench 6: 14 mm spanner (center-right)
    (3.225, 1.52, -0.38, -0.06, 0.44, 0.155, 2),  # Wrench 7: 12 mm spanner (mid-left)
    (3.380, 1.66,  0.48,  0.05, 0.38, 0.150, 3)   # Wrench 8: small 10 mm spanner (right tray rattle)
  ]

  for wi, w in wrenches:
    var tHit = w[0]
    var dt   = w[5]
    var gain = w[4]
    var pan  = w[2]
    for b in 0 ..< 4:
      if tHit > 4.60: break
      let clangIdx = (w[6] + b) mod 4
      let rate = w[1] * (1.0 + 0.055 * float64(b))
      let sliceDur = max(0.065, 0.24 - 0.04 * float64(b))
      # Forged steel wrench ring + bolt contact clack
      fs.triggerAtom(result, clangs[clangIdx], tHit, rate = rate, pan = clamp(pan, -0.82, 0.82),
                     gain = gain * 0.72, lpHz = 8200.0, hpHz = 360.0,
                     sliceStartSec = 0.0, sliceDurSec = sliceDur,
                     fadeInMs = 0.8, fadeOutMs = 22.0)
      fs.triggerAtom(result, boltAtom, tHit + 0.002, rate = rate * 1.12,
                     pan = clamp(pan + 0.03, -0.82, 0.82), gain = gain * 0.52,
                     lpHz = 9600.0, hpHz = 620.0, sliceStartSec = 0.0, sliceDurSec = sliceDur * 0.75,
                     fadeInMs = 0.6, fadeOutMs = 16.0)
      # Ratchet/handle secondary click on bounce 1 & 2
      if b == 1 or b == 2:
        let rAtom = ratchets[(wi + b) mod 4]
        fs.triggerAtom(result, rAtom, tHit + 0.006, rate = rate * 0.94,
                       pan = clamp(pan, -0.82, 0.82), gain = gain * 0.24,
                       lpHz = 8800.0, hpHz = 950.0, sliceStartSec = 0.02, sliceDurSec = 0.075,
                       fadeInMs = 1.0, fadeOutMs = 14.0)
      tHit += dt
      dt *= 0.62
      gain *= 0.60
      pan += w[3]

  # 2) Ball-Peen Hammer (heavy forged steel head + hickory handle double-clack)
  #    Bounces at t = 2.84, 3.07, 3.24, 3.36 s (panning -0.44 -> -0.54)
  let hammerHits = [
    (2.840, 0.78, -0.44, 0.86, 0.24),
    (3.070, 0.84, -0.48, 0.54, 0.18),
    (3.240, 0.90, -0.51, 0.34, 0.14),
    (3.365, 0.96, -0.54, 0.20, 0.10)
  ]
  for idx, h in hammerHits:
    # Heavy steel head thud-clang
    fs.triggerAtom(result, lockAtom, h[0], rate = h[1], pan = h[2], gain = h[3] * 0.66,
                   lpHz = 3600.0, hpHz = 110.0, sliceStartSec = 0.0, sliceDurSec = h[4],
                   fadeInMs = 0.8, fadeOutMs = 20.0)
    fs.triggerAtom(result, clangs[idx mod 4], h[0] + 0.002, rate = h[1] * 0.92, pan = h[2],
                   gain = h[3] * 0.54, lpHz = 5600.0, hpHz = 240.0,
                   sliceStartSec = 0.0, sliceDurSec = h[4], fadeInMs = 0.8, fadeOutMs = 22.0)
    # Hickory handle slap 16 ms after steel head hit
    let wAtom = if (idx and 1) == 0: woodAtom else: tapAtom
    fs.triggerAtom(result, wAtom, h[0] + 0.016, rate = 1.08 + 0.08 * float64(idx),
                   pan = h[2] - 0.05, gain = h[3] * 0.48, lpHz = 4200.0, hpHz = 260.0,
                   sliceStartSec = 0.0, sliceDurSec = 0.11, fadeInMs = 1.0, fadeOutMs = 16.0)

  # 3) Hollow Brass Oil Can (bright resonant brass ping + long rolling wobble to t = 4.64 s!)
  let oilCanHits = [
    (2.910, 0.92, 0.30, 0.70, 0.26),
    (3.215, 0.98, 0.38, 0.48, 0.22),
    (3.485, 1.04, 0.45, 0.34, 0.18),
    (3.735, 1.10, 0.50, 0.24, 0.15),
    (3.980, 1.15, 0.55, 0.18, 0.13),
    (4.215, 1.20, 0.59, 0.13, 0.11),
    (4.430, 1.24, 0.62, 0.095, 0.10),
    (4.605, 1.28, 0.64, 0.068, 0.085)  # Final dying brass settle right at 4.60-4.65 s!
  ]
  for oi, oc in oilCanHits:
    fs.triggerAtom(result, clinkAtom, oc[0], rate = oc[1], pan = oc[2], gain = oc[3] * 0.64,
                   lpHz = 7800.0, hpHz = 680.0, sliceStartSec = 0.0, sliceDurSec = oc[4],
                   fadeInMs = 1.0, fadeOutMs = 24.0)
    fs.triggerAtom(result, boltAtom, oc[0] + 0.003, rate = oc[1] * 0.88, pan = oc[2],
                   gain = oc[3] * 0.42, lpHz = 6800.0, hpHz = 520.0,
                   sliceStartSec = 0.0, sliceDurSec = oc[4] * 0.75, fadeInMs = 0.8, fadeOutMs = 18.0)
    if oi < 4:
      fs.triggerAtom(result, bellAtom, oc[0] + 0.002, rate = oc[1] * 0.56, pan = oc[2],
                     gain = oc[3] * 0.24, lpHz = 5400.0, hpHz = 950.0,
                     sliceStartSec = 0.01, sliceDurSec = 0.09, fadeInMs = 1.2, fadeOutMs = 22.0)

  # 4) High-passed metallic skitter (loose bolts, washers, nuts rattling across steel treadplate)
  let skitters = [
    (2.790, 1.22, -0.50, 0.44, 0.00, 0.22),
    (2.855, 1.38,  0.48, 0.40, 0.05, 0.20),
    (2.965, 1.48, -0.32, 0.34, 0.08, 0.18),
    (3.120, 1.56,  0.54, 0.28, 0.12, 0.16),
    (3.310, 1.62, -0.44, 0.22, 0.04, 0.15),
    (3.540, 1.70,  0.36, 0.17, 0.10, 0.14),
    (3.810, 1.78, -0.26, 0.12, 0.14, 0.12),
    (4.120, 1.84,  0.42, 0.085, 0.06, 0.11),
    (4.460, 1.92, -0.18, 0.058, 0.16, 0.09)
  ]
  for sk in skitters:
    fs.triggerAtom(result, gravelAtom, sk[0], rate = sk[1], pan = sk[2], gain = sk[3],
                   lpHz = 8600.0, hpHz = 920.0, sliceStartSec = sk[4], sliceDurSec = sk[5],
                   fadeInMs = 2.0, fadeOutMs = 24.0)

  # Final small spanner handle settle clicks around 4.30 - 4.56 s
  fs.triggerAtom(result, creak1, 4.295, rate = 1.42, pan = -0.36, gain = 0.14,
                 lpHz = 6200.0, hpHz = 480.0, sliceStartSec = 0.02, sliceDurSec = 0.09,
                 fadeInMs = 1.5, fadeOutMs = 18.0)
  fs.triggerAtom(result, creak2, 4.540, rate = 1.56, pan = -0.24, gain = 0.10,
                 lpHz = 6600.0, hpHz = 560.0, sliceStartSec = 0.04, sliceDurSec = 0.08,
                 fadeInMs = 1.5, fadeOutMs = 18.0)

  # Brick-shaft early reflections & vertical slapback glue
  result.addStereoSlap(delayMs = 140.0, wet = 0.16, dampHz = 2400.0, hpHz = 320.0, panInvert = 0.45)
  fs.applyAcousticSpace(result, wet = 0.16, decay = 0.42, dampHz = 4200.0)
  fs.normalizePeak(result, 0.88)
  fs.applyEdgeFades(result, 12.0, 140.0)

# ---------------------------------------------------------------------------
# Bus 5: Swinging Bulb Guard Chain Creaks & Filament Flicker Hum (2.68 - 7.80 s)
# ---------------------------------------------------------------------------

proc renderBus5LampCreaksAndFlicker(bank: fs.FoleyBank): fs.StereoPcm =
  result = newStereo()
  let sr = float64(SampleRate)

  let crackleAtom = bank.atoms[resolveAtomKey(StudioAtom, faOutdoorsCampfireCrackleBed)]
  let switchAtom  = bank.atoms[resolveAtomKey(StudioAtom, faScifiConsoleSwitchClick)]
  let steamAtom   = bank.atoms[resolveAtomKey(StudioAtom, faCafeEspressoSteamBed)]
  let railAtom    = bank.atoms[resolveAtomKey(StudioAtom, faScifiCommuterRailBed)]
  let creak1      = bank.atoms[resolveAtomKey(StudioAtom, faMechHandleCreakClick1)]
  let creak2      = bank.atoms[resolveAtomKey(StudioAtom, faMechHandleCreakClick2)]
  let chair1      = bank.atoms[resolveAtomKey(StudioAtom, faCafeChairCreak1)]
  let chair2      = bank.atoms[resolveAtomKey(StudioAtom, faCafeChairCreak2)]
  let boltAtom    = bank.atoms[resolveAtomKey(StudioAtom, faMechMetalDropBolt)]
  let clinkAtom   = bank.atoms[resolveAtomKey(StudioAtom, faCafeCupClinkSoft)]

  # 1) Delicate electrical tungsten filament flicker crackle right at t = 2.68 .. 2.92 s
  #    (plus one nervous micro-flicker at t = 4.55 s during the quiet aftermath!)
  let flickers = [
    (2.685, 1.55,  0.04, 0.56, 0.08, 0.055),
    (2.748, 1.72, -0.05, 0.48, 0.24, 0.048),
    (2.812, 1.62,  0.06, 0.44, 0.52, 0.052),
    (2.874, 1.80, -0.03, 0.36, 0.88, 0.044),
    (4.546, 1.74,  0.02, 0.20, 0.40, 0.034)
  ]
  for fl in flickers:
    fs.triggerAtom(result, crackleAtom, fl[0], rate = fl[1], pan = fl[2], gain = fl[3],
                   lpHz = 7400.0, hpHz = 1450.0, sliceStartSec = fl[4], sliceDurSec = fl[5],
                   fadeInMs = 1.5, fadeOutMs = 14.0)
    fs.triggerAtom(result, switchAtom, fl[0] + 0.003, rate = 1.48, pan = fl[2], gain = fl[3] * 0.36,
                   lpHz = 6800.0, hpHz = 1600.0, sliceStartSec = 0.0, sliceDurSec = 0.022,
                   fadeInMs = 0.8, fadeOutMs = 6.0)
    fs.triggerAtom(result, steamAtom, fl[0] + 0.006, rate = 1.32, pan = fl[2], gain = fl[3] * 0.22,
                   lpHz = 5600.0, hpHz = 1850.0, sliceStartSec = 0.15, sliceDurSec = 0.038,
                   fadeInMs = 2.0, fadeOutMs = 12.0)

  # 2) Periodic damped metallic chain/wire-guard creaks at exact pendulum apices:
  #    t = 3.10, 3.82, 4.55, 5.28, 6.02, 6.76 s (+ final subtle breath at 7.48 s)
  #    Alternating left-right overhead stereo sway, organically decaying in amplitude & width!
  let apices = [
    (3.10, -0.44, 0.72, 1.42, 0.22, 0),
    (3.82,  0.38, 0.58, 1.52, 0.21, 1),
    (4.55, -0.32, 0.46, 1.46, 0.20, 0),
    (5.28,  0.26, 0.35, 1.58, 0.19, 1),
    (6.02, -0.20, 0.26, 1.50, 0.18, 0),
    (6.76,  0.14, 0.18, 1.62, 0.17, 1),
    (7.48, -0.09, 0.11, 1.55, 0.15, 0)
  ]
  for idx, ap in apices:
    let tCreak = ap[0]
    let pan    = ap[1]
    let gain   = ap[2]
    let rate   = ap[3]
    let dur    = ap[4]
    let mAtom  = if ap[5] == 0: creak1 else: creak2
    let cAtom  = if ap[5] == 0: chair1 else: chair2

    # Steel hook & conduit ring torsion creak (HP 480 Hz so it reads as crisp taut iron wire/chain)
    fs.triggerAtom(result, mAtom, tCreak - 0.030, rate = rate, pan = pan, gain = gain * 0.76,
                   lpHz = 5200.0, hpHz = 480.0, sliceStartSec = 0.03, sliceDurSec = dur,
                   fadeInMs = 14.0, fadeOutMs = 46.0)
    fs.triggerAtom(result, cAtom, tCreak - 0.015, rate = rate * 1.38, pan = pan * 0.90,
                   gain = gain * 0.44, lpHz = 4600.0, hpHz = 680.0,
                   sliceStartSec = 0.05, sliceDurSec = dur * 0.88,
                   fadeInMs = 16.0, fadeOutMs = 42.0)

    # Tiny wire bulb-guard link tick right at the apex turnaround
    fs.triggerAtom(result, boltAtom, tCreak + 0.012, rate = 1.92 + 0.07 * float64(idx),
                   pan = pan, gain = gain * 0.20, lpHz = 8600.0, hpHz = 1400.0,
                   sliceStartSec = 0.0, sliceDurSec = 0.055,
                   fadeInMs = 1.0, fadeOutMs = 16.0)
    if idx < 5:
      fs.triggerAtom(result, clinkAtom, tCreak + 0.024, rate = 1.44 + 0.05 * float64(idx),
                     pan = pan, gain = gain * 0.14, lpHz = 7400.0, hpHz = 1200.0,
                     sliceStartSec = 0.0, sliceDurSec = 0.080,
                     fadeInMs = 1.5, fadeOutMs = 20.0)

  # 3) Subtle overhead caged incandescent bulb filament flicker hum (2.72 - 7.80 s)
  #    Sways subtly across stereo synced to the ~1.46 s pendulum period (T/2 = 0.73 s)!
  var filBpL = fs.makeBiquad(fs.bmBandpass, 240.0, 1.5, sr)
  var filBpR = fs.makeBiquad(fs.bmBandpass, 245.0, 1.5, sr)
  let iStart = int(round(2.680 * sr))
  let iEnd   = int(round(7.850 * sr))
  for i in iStart ..< min(TotalSamples, iEnd):
    let t = float64(i) / sr
    let dt = t - 2.680
    # Rapid tungsten voltage jitter right after slam (2.68 - 2.94 s), then steady eerie filament glow
    let flickerMod =
      if dt < 0.26:
        0.35 + 0.65 * abs(sin(TwoPi * 17.5 * dt)) * (0.55 + 0.45 * sin(TwoPi * 31.0 * dt))
      elif t > 4.52 and t < 4.62:
        0.55 + 0.45 * sin(TwoPi * 24.0 * (t - 4.52))
      else:
        1.0
    let fadeOut =
      if t < 7.20: 1.0
      else: max(0.0, 1.0 - (t - 7.20) / 0.65)
    let env = clamp(dt / 0.03, 0.0, 1.0) * flickerMod * fadeOut * 0.055

    let texL = sampleAtomLoop(railAtom, float64(i - iStart) * 0.88)
    let texR = sampleAtomLoop(railAtom, float64(i - iStart) * 0.91 + 18500.0)
    # 60/120/180/300 Hz incandescent tungsten buzz textured by real rail hum (zero bare-sine purity)
    let buzzL = 0.40 * sin(TwoPi * 60.0 * t) +
                0.32 * sin(TwoPi * 120.0 * t + 0.5) +
                0.18 * sin(TwoPi * 180.0 * t + 1.2) +
                0.10 * sin(TwoPi * 300.0 * t + 0.3)
    let buzzR = 0.40 * sin(TwoPi * 60.0 * t + 0.4) +
                0.32 * sin(TwoPi * 120.0 * t + 1.1) +
                0.18 * sin(TwoPi * 180.0 * t + 1.9) +
                0.10 * sin(TwoPi * 300.0 * t + 0.8)
    let sigL = buzzL * (0.45 + 0.55 * abs(texL)) + texL * 0.30
    let sigR = buzzR * (0.45 + 0.55 * abs(texR)) + texR * 0.30

    # Stereo pendulum sway (T = 1.46 s, dampens smoothly over 5 seconds)
    let pan = -0.34 * exp(-dt / 3.8) * cos(TwoPi * (dt - 0.42) / 1.46)
    let ang = (pan + 1.0) * (PI * 0.25)
    result.left[i]  += filBpL.tick(sigL) * env * cos(ang)
    result.right[i] += filBpR.tick(sigR) * env * sin(ang)

  # Subtle brick-shaft overhead echo
  result.addStereoSlap(delayMs = 140.0, wet = 0.14, dampHz = 2600.0, hpHz = 320.0, panInvert = 0.45)
  fs.applyAcousticSpace(result, wet = 0.16, decay = 0.46, dampHz = 3600.0)
  fs.normalizePeak(result, 0.52)
  fs.applyEdgeFades(result, 12.0, 160.0)

# ---------------------------------------------------------------------------
# Main Runner -> `build/freight_elevator/stems/*.f32` + `stems_manifest.json`
# ---------------------------------------------------------------------------

proc main() =
  let outDir =
    if paramCount() >= 1: paramStr(1)
    else: "build/freight_elevator/stems"
  createDir(outDir)

  let bank = loadStudioBank()

  let stems = [
    ("bus1_shaft_motor",    renderBus1ShaftMotor(bank)),
    ("bus2_snap_catch",     renderBus2SnapAndCatch(bank)),
    ("bus3_cart_toolboxes", renderBus3CartAndToolboxes(bank)),
    ("bus4_tool_cascade",   renderBus4ToolCascade(bank)),
    ("bus5_lamp_creaks",    renderBus5LampCreaksAndFlicker(bank))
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
    "scene": "freight_elevator",
    "rate": SampleRate,
    "channels": 2,
    "samples": TotalSamples,
    "duration_s": DurationSec,
    "fps": 24,
    "frames": 192,
    "stems": manifestStems,
    "cues": {
      "steady_descent_motor": [0.00, 2.40],
      "cable_snap": 2.40,
      "freefall_silence_whoosh": [2.40, 2.68],
      "emergency_catch_slam": 2.68,
      "cart_slam_and_hop": [2.74, 2.88],
      "toolbox_slams_and_lid": [2.78, 2.94, 3.16, 3.42],
      "tool_cascade": [2.76, 4.65],
      "filament_flicker": [2.68, 2.90],
      "lamp_chain_creaks": [3.10, 3.82, 4.55, 5.28, 6.02, 6.76, 7.48],
      "shaft_stillness": [2.68, 8.00]
    }
  }
  writeFile(outDir / "stems_manifest.json", pretty(manifest))
  echo "Freight Elevator 5-bus stems ready in ", outDir, " (", TotalSamples, " samples @ ", SampleRate, " Hz)"

when isMainModule:
  main()
