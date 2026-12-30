## APEX-GT 48 kHz stereo. Compile with -d:gtRace to follow the track edit.
##
## Combines all three Cartograph v1.3.0 audio widgets in a single compile-time verified pipeline:
##   1. `universal_engine_acoustics_nim`: 5.4L Supercharged DOHC V8 (`defineEngine FordGtV8`)
##      with Eaton 2.3L Lysholm supercharger whine, rev-match downshift blip, and physical
##      Doppler + dry-asphalt 2-path ground reflection via `renderRetardedPass`.
##   2. `universal_foley_sampler_nim`: Compile-time catalog-bound `defineAcousticRig ApexGtRig`
##      with sunlit racetrack paddock ambience, 5-bus sidechain ducking, exterior slapback,
##      and distance-scaled spatial glue via `renderAcousticRigStage`.
##   3. `universal_transform_acoustics_nim`: Rigid non-bouncy structural `addSubLock` &
##      titanium/steel sliding `addMetalScrape` accents synced to the exact transformation beats.

import std/[json, math, os, strutils, tables]
import ../../cg/universal_engine_acoustics_nim/src/engine_acoustics_lib
import ../../cg/universal_foley_sampler_nim/src/foley_sampler_lib
import ../../cg/universal_transform_acoustics_nim/src/transform_acoustics_lib as ta

when defined(gtRace):
  import std/algorithm
  import ./timing
  from ./transmission import fins
  from sculpt/compose import Tick
  from ./circuit import engineDistance, drive
  from sculpt/landinggear import bottomOutAt
  const cueOffset = timing.shift
  const releaseAt = screenTime(launch)
else:
  const cueOffset = 0.0
  func screenTime(cue: float64):float64 = cue

const
  SampleRate* = 48000
  DurationSec* = when defined(gtRace): timing.duration else: 4.5
  TotalSamples* = int(round(DurationSec * float64(SampleRate)))

  ApexMechSpec = ta.MechSpec(
    name: "ApexGtCarbonTitaniumChassis",
    massScale: 1.55,
    metalBrightness: 1.18,
    servoBaseHz: 245.0,
    servoGain: 0.48,
    ratchetPitchScale: 1.06,
    ratchetGain: 0.50,
    plateGain: 0.78,
    scrapeGain: 0.82,
    pneumaticGain: 0.56,
    subWeight: 0.96,
    morphGain: 0.60,
    roomWet: 0.0,
    roomDecay: 0.24
  )

static:
  doAssert ta.validateMechSpec(ApexMechSpec)

# ---------------------------------------------------------------------------
# 1. 5.4L Supercharged DOHC V8 Engine Declaration (`defineEngine FordGtV8`)
# ---------------------------------------------------------------------------

defineEngine FordGtV8:
  cylinders = 8
  banks = 2
  vAngleDeg = 90.0
  # Authentic Ford 5.4L Modular DOHC V8 firing order
  firingOrder = @[1, 3, 7, 2, 6, 5, 4, 8]
  # Mid-engine compact unequal-length tubular 4-into-1 primaries (meters)
  primaryLengthsM = @[0.54, 0.62, 0.57, 0.65, 0.56, 0.64, 0.59, 0.67]
  collectorLengthM = 1.12
  exhaustSoundSpeedMs = 575.0
  collectorReflection = 0.48
  collectorDampHz = 2850.0
  waveSteepenDrive = 1.92
  # Preserve deep muscular American V8 chest rumble (34-120 Hz)
  exhaustHighpassHz = 34.0
  bankBalanceL = 1.00
  bankBalanceR = 0.94
  bankDelayMs = 0.16
  intakeFreq1Hz = 440.0
  intakeFreq2Hz = 1280.0
  intakeLevel = 0.26
  turbulenceLevel = 0.36
  gearboxWhineLevel = 0.036
  gearboxToothFactor = 18.5
  overrunPopLevel = 0.34
  shiftBarkLevel = 0.58
  engineBrakeRasp = 0.72
  cycleDispersion = 0.10
  blowdownWidthDeg = 44.0
  idleRpm = 800.0
  redlineRpm = 6800.0
  upshiftCutMs = 34.0
  # Real 2005-2006 Ford GT Ricardo 6-speed transaxle gear ratios
  gearRatios = @[2.61, 1.71, 1.23, 0.94, 0.77, 0.63]
  # Deep muscular V8 chest rumble + crisp mid-upper harmonics
  formant(56.0, 1.05, 6.8)
  formant(96.0, 1.05, 6.4)
  formant(255.0, 1.20, 3.8)
  formant(720.0, 1.30, 2.8)
  formant(1920.0, 1.20, 2.2)

# ---------------------------------------------------------------------------
# 2. Compile-Time Catalog-Verified Hybrid Foley Rig (`ApexGtRig`)
# ---------------------------------------------------------------------------

bindFoleyCatalog(StudioAtom, staticRead("../../departments/sound-design/foley_lib/catalog.json"))

defineAcousticRig ApexGtRig, StudioAtom:
  environment:
    ground = surfDryConcrete
    roomWet = 0.11
    roomDecay = 0.28
    roomDampHz = 5600.0
    rangeRefM = 7.5
    rangeOffsetM = 4.5
    cutFadeMs = 6.0
    duckActuatorsDb = -4.2
    duckAmbienceDb = -3.5
    slapbackDelayMs = 78.0
    slapbackWet = 0.08
    distanceWetScale = 0.012
    # Subtle daytime sunlit racetrack paddock ambience: distant outdoor breeze + warm tarmac air
    ambience faOutdoorsThunderRumbleBed, rate = 0.86, gain = 0.028, lpHz = 210.0, hpHz = 34.0, dur = 3.0, step = 2.20
    ambience faOutdoorsWoodsRainBed,     rate = 0.72, gain = 0.022, lpHz = 2500.0, hpHz = 280.0, dur = 3.0, step = 2.25

  # --- Continuous Actuators ---
  actuator avEngine, space = msWorldSpeed, customEngine = true, customGain = 1.28

  actuator avTireScrub, space = msWorldSpeed, speedThreshold = 0.06:
    grain faCafeClothRustleSwish,  rate = 0.56, gain = 0.30, grainSec = 0.28, pitchDepth = 0.22, lpHz = 2700.0, hpHz = 210.0
    grain faCafeClothBrushSoft,    rate = 0.44, gain = 0.24, grainSec = 0.30, pitchDepth = 0.18, lpHz = 2200.0, hpHz = 150.0
    grain faMechHandleCreakClick2, rate = 0.88, gain = 0.20, grainSec = 0.22, pitchDepth = 0.18, lpHz = 3100.0, hpHz = 380.0

  actuator avClamshellServo, space = msLocalRelative, speedThreshold = 0.08:
    grain faMechChainDriveRev,     rate = 0.84, gain = 0.24, grainSec = 0.28, pitchDepth = 0.26, lpHz = 2800.0, hpHz = 65.0
    grain faMechHydraulicMotorBed, rate = 0.96, gain = 0.20, grainSec = 0.30, pitchDepth = 0.22, lpHz = 2500.0, hpHz = 75.0
    grain faMechRatchetLoop,       rate = 1.12, gain = 0.09, grainSec = 0.18, pitchDepth = 0.22, lpHz = 4200.0, hpHz = 480.0

  actuator avArmServo, space = msLocalRelative, speedThreshold = 0.08:
    grain faMechHydraulicMotorBed, rate = 1.16, gain = 0.21, grainSec = 0.26, pitchDepth = 0.24, lpHz = 3100.0, hpHz = 105.0
    grain faScifiCommuterRailBed,  rate = 1.24, gain = 0.16, grainSec = 0.28, pitchDepth = 0.24, lpHz = 3500.0, hpHz = 190.0
    grain faMechRatchetLoop,       rate = 1.22, gain = 0.10, grainSec = 0.16, pitchDepth = 0.20, lpHz = 4500.0, hpHz = 520.0

  actuator avPneumatic, space = msNormalizedLoad, pulseAir = true:
    airPool @[faMechPneumaticBurst1, faMechPneumaticBurst2, faMechPneumaticBurst3], tail = faCafeEspressoSteamBed, gain = 0.34

  # --- Mechanical Contacts & Ground/Material Impacts ---
  contact evBrakeSquat, fromSurface = surfDrySteel, toSurface = surfDryConcrete:
    layer faMechHeavyDoorSlam1,    rate = 0.52, gain = 0.66, lpHz = 2200.0
    layer faMechHydraulicClunk1,   rate = 0.70, gain = 0.44, span = 0.22, delay = 0.012, lpHz = 2800.0
    roundRobin @[faMechMetalClang2, faMechMetalClang3], rate = 1.24, gain = 0.34, span = 0.18, delay = 0.003, hpHz = 520.0, lpHz = 5400.0
    layer faOutdoorsGravelStepCrisp, rate = 0.74, gain = 0.32, span = 0.22, delay = 0.008, hpHz = 210.0, lpHz = 4200.0
    seismic 0.50

  contact evClamshellUnlatch, fromSurface = surfTitanium, toSurface = surfAir:
    layer faScifiAirlockDoorClose, rate = 0.94, gain = 0.70, span = 0.52, lpHz = 4400.0, hpHz = 65.0
    layer faMechLatchSlamTight,    rate = 1.06, gain = 0.50, span = 0.16, lpHz = 5200.0
    layer faMechPneumaticBurst2,   rate = 0.96, gain = 0.42, span = 0.28, delay = 0.018, hpHz = 380.0, lpHz = 6200.0
    seismic 0.32

  contact evLatchLock, fromSurface = surfTitanium, toSurface = surfDrySteel:
    layer faMechLatchSlamTight,    rate = 1.04, gain = 0.48, span = 0.16, offset = 0.016, lpHz = 5200.0
    roundRobin @[faMechHydraulicClunk1, faMechHeavyLockImpact, faMechHydraulicClunk2], rate = 0.84, gain = 0.52, span = 0.22, delay = 0.006, lpHz = 4200.0
    roundRobin @[faMechRatchetWrench1, faMechRatchetWrench2, faMechRatchetWrench3, faMechRatchetWrench4], rate = 1.02, gain = 0.26, span = 0.10, delay = 0.012, hpHz = 460.0, lpHz = 5400.0
    roundRobin @[faMechMetalClang1, faMechMetalClang2, faMechMetalClang3, faMechMetalClang4], rate = 1.04, gain = 0.30, span = 0.18, delay = 0.008, lpHz = 5600.0
    seismic 0.36

  contact evBootPlant, fromSurface = surfDrySteel, toSurface = surfDryConcrete:
    layer faMechHeavyDoorSlam1,      rate = 0.40, gain = 1.08, lpHz = 2600.0
    layer faMechHeavyLockImpact,     rate = 0.36, gain = 0.88, lpHz = 1800.0
    layer faScifiDeepHullGong,       rate = 0.28, gain = 0.66, span = 0.82, delay = 0.005, lpHz = 440.0
    roundRobin @[faMechMetalClang1, faMechMetalClang2, faMechMetalClang4], rate = 0.80, gain = 0.48, span = 0.30, delay = 0.004, lpHz = 4800.0
    layer faOutdoorsGravelStepCrisp, rate = 0.62, gain = 0.50, span = 0.30, delay = 0.010, hpHz = 180.0, lpHz = 4600.0
    layer faCafeClothBrushSoft,      rate = 0.48, gain = 0.34, span = 0.28, delay = 0.012, hpHz = 220.0, lpHz = 3200.0
    seismic 0.82

  contact evDoorWingFlare, fromSurface = surfTitanium, toSurface = surfDrySteel:
    layer faScifiAirlockDoorClose, rate = 1.06, gain = 0.64, span = 0.48, lpHz = 4600.0, hpHz = 70.0
    roundRobin @[faMechPneumaticBurst1, faMechPneumaticBurst2, faMechPneumaticBurst3], rate = 0.94, gain = 0.58, span = 0.34, delay = 0.014, hpHz = 360.0, lpHz = 6800.0
    layer faMechHeavyDoorSlam2,    rate = 0.64, gain = 0.56, span = 0.32, delay = 0.008, lpHz = 3800.0
    roundRobin @[faMechMetalClang2, faMechMetalClang3, faMechMetalClang1], rate = 0.98, gain = 0.38, span = 0.22, delay = 0.006, lpHz = 5400.0
    seismic 0.46

  contact evPinSeat, fromSurface = surfTitanium, toSurface = surfTitanium:
    layer faMechHeavyLockImpact,   rate = 0.84, gain = 0.70, span = 0.28, lpHz = 4600.0
    roundRobin @[faMechHydraulicClunk1, faMechHeavyDoorSlam2, faMechHydraulicClunk2], rate = 0.72, gain = 0.48, span = 0.24, delay = 0.007, lpHz = 3800.0
    layer faScifiDeepHullGong,     rate = 0.36, gain = 0.40, span = 0.60, delay = 0.008, lpHz = 520.0
    layer faMechMetalDropBolt,     rate = 0.88, gain = 0.28, span = 0.14, delay = 0.012, hpHz = 520.0, lpHz = 5800.0
    seismic 0.54

  contact evVisorPower, fromSurface = surfTitanium, toSurface = surfAir:
    layer faScifiConsoleSwitchClick,  rate = 1.14, gain = 0.54, span = 0.20, lpHz = 7400.0
    layer faMechHeavyCompressorStart, rate = 0.88, gain = 0.32, span = 0.54, delay = 0.016, lpHz = 4200.0
    layer faScifiBowedMetalDrone1,    rate = 0.96, gain = 0.44, span = 0.62, delay = 0.024, lpHz = 3600.0, hpHz = 115.0
    layer faScifiBowedMetalDrone2,    rate = 0.76, gain = 0.32, span = 0.64, delay = 0.048, lpHz = 3200.0, hpHz = 155.0

# ---------------------------------------------------------------------------
# 3. 5.4L V8 + Eaton 2.3L Supercharger Whine + Physical Doppler Pass
# ---------------------------------------------------------------------------

func buildFordGtPerformance(): DrivePerformance =
  ## Screaming approach (5600 RPM -> 3800 RPM rev-match downshift -> 850 RPM idle stall at 1.25 s).
  result = DrivePerformance(name: "apex_gt_paddock_approach")
  # High-speed paddock lane entry in 3rd gear under supercharger boost
  result.appendSegment(0.00, 5600.0, 0.90, 3, false, false)
  result.appendSegment(0.24, 5420.0, 0.84, 3, false, false)
  # Lift off into heavy braking zone -> overrun exhaust crackle
  result.appendSegment(0.29, 5180.0, 0.08, 3, false, true)
  result.appendSegment(0.45, 4120.0, 0.05, 3, false, false)
  # Crisp heel-toe rev-match downshift blip into 2nd gear
  result.appendSegment(0.47, 4380.0, 0.94, 2, false, false)
  result.appendSegment(0.54, 4960.0, 0.98, 2, false, false)
  result.appendSegment(0.57, 4760.0, 0.06, 2, false, true)
  when defined(gtRace):
    # Roll onto the throttle exiting the apex, unload at launch, disconnect drive.
    result.appendSegment(screenTime(0.94), 4370.0, 0.27, 2, false, false)
    result.appendSegment(screenTime(1.27), 4780.0, 0.72, 2, false, false)
    result.appendSegment(screenTime(1.81), 5260.0, 0.89, 2, false, false)
    result.appendSegment(screenTime(2.31), 6020.0, 0.98, 2, false, false)
    result.appendSegment(releaseAt, 6340.0, 1.0, 2, false, false)
    result.appendSegment(releaseAt+0.12, 6560.0, 0.06, 2, false, true)
    result.appendSegment(releaseAt+0.45, 2360.0, 0.02, 0, false, false)
  else:
    # Screaming down from 4760 -> 3800 RPM under hard braking
    result.appendSegment(0.88, 3800.0, 0.05, 2, false, false)
    # Final clutch-in & braking deceleration to 850 RPM idle stall at 1.25 s
    result.appendSegment(1.06, 2150.0, 0.06, 1, false, false)
    result.appendSegment(1.25, 850.0,  0.07, 1, false, false)
    result.appendSegment(1.48, 800.0,  0.03, 0, false, false)

func addEatonSuperchargerWhine*(pcm: var engine_acoustics_lib.StereoPcm, perf: DrivePerformance,
                               seed: uint64 = 0x5400F04D'u64) =
  ## Physically models the Ford GT's 2.3L Eaton/Lysholm twin-screw supercharger helical rotor whine:
  ## RPM-locked rotor lobe orders + boost-pressure air compression shear + slight mechanical jitter.
  let sr = float64(pcm.sampleRate)
  var rng = if seed == 0'u64: 0x9E3779B97F4A7C15'u64 else: seed
  var phase1 = 0.0
  var phase2 = 0.0
  var rotorBp = foley_sampler_lib.makeBiquad(foley_sampler_lib.bmBandpass, 2400.0, 1.35, sr)
  var airBp = foley_sampler_lib.makeBiquad(foley_sampler_lib.bmBandpass, 3600.0, 0.85, sr)
  var whineLp = foley_sampler_lib.makeBiquad(foley_sampler_lib.bmLowpass, 5800.0, 0.72, sr)

  for i in 0 ..< pcm.left.len:
    let tSec = float64(i) / sr
    let df = sampleDriveAt(perf, tSec)
    let rpmNorm = clamp((df.rpm - 800.0) / 5600.0, 0.0, 1.1)
    if rpmNorm <= 0.01:
      continue
    # Xorshift64 deterministic air-compression turbulence
    rng = rng xor (rng shl 13)
    rng = rng xor (rng shr 7)
    rng = rng xor (rng shl 17)
    let noise = float64(rng shr 11) * (2.0 / 9007199254740992.0) - 1.0

    # Helical screw-lobe meshing orders (~0.40 * RPM primary + ~0.80 * RPM 2nd harmonic)
    let fLobe = clamp(df.rpm * 0.41, 320.0, 3400.0)
    let jitter = 1.0 + 0.008 * noise
    phase1 += (2.0 * PI * fLobe * jitter) / sr
    if phase1 > 2.0 * PI: phase1 -= 2.0 * PI
    phase2 += (2.0 * PI * (fLobe * 2.015) * jitter) / sr
    if phase2 > 2.0 * PI: phase2 -= 2.0 * PI

    # Boost-dependent presence: fierce under throttle/rev-match, taut mechanical overrun whine under braking
    let boostGate = (0.34 + 0.66 * pow(clamp(df.throttle, 0.0, 1.0), 0.70)) * pow(rpmNorm, 1.18)
    let lobeSig = sin(phase1) * 0.58 + sin(phase2) * 0.24 + 0.18 * tanh(1.8 * sin(phase1))
    let airShear = airBp.tick(noise) * (0.42 + 0.58 * clamp(df.throttle, 0.0, 1.0))
    let shaped = whineLp.tick(rotorBp.tick(lobeSig * 0.82 + airShear * 0.68))
    let whine = shaped * boostGate * 0.24
    pcm.left[i] += whine * 0.96
    pcm.right[i] += whine * 1.04

func renderFordGtRetardedPass(sampleRate: int): tuple[
    pcm: engine_acoustics_lib.StereoPcm,
    distTrack: seq[tuple[t, load, pan, distM: float64]]
  ] =
  let perf = buildFordGtPerformance()
  var motor = synthesizeEngine(FordGtV8, perf, sampleRate = sampleRate, seed = 20052006'u64)
  motor.addEatonSuperchargerWhine(perf, seed = 0x5400F04D'u64)
  engine_acoustics_lib.applyEdgeFades(motor, 14.0, 140.0)
  engine_acoustics_lib.normalizePeak(motor, 0.86)

  let cutoff = when defined(gtRace): releaseAt+0.13 else: 1.18
  let sr = float64(sampleRate)
  for i in 0 ..< motor.left.len:
    let tSec = float64(i) / sr
    let env =
      if tSec <= cutoff: 1.0
      elif tSec < cutoff+0.26:
        let u = (tSec - cutoff) / 0.26
        0.5 * (1.0 + cos(PI * u))
      else: 0.0
    motor.left[i] *= env
    motor.right[i] *= env

  # Real 3D paddock approach track: longitudinal 5.5 m -> 0.0 m to camera braking mark
  # (lateral camera clearance 1.10 m so 3D distance sweeps smoothly from ~5.61 m -> 1.10 m,
  # then holds on the braking mark through 4.50 s for distance-scaled rig acoustics).
  var retTrack: seq[RetardedPassSample] = @[]
  var distTrack: seq[tuple[t, load, pan, distM: float64]] = @[]
  const Steps = when defined(gtRace): 240 else: 90
  for k in 0 .. Steps:
    let t = DurationSec * float64(k) / float64(Steps)
    when defined(gtRace):
      let distM=engineDistance(t)
      let pan=0.15-0.31*clamp((t-0.24)/2.23,0.0,1.0)
    else:
      let xLong =
        if t <= 1.15:
          # Decelerating approach curve from 5.5 m down to 0.0 m at t = 1.15 s
          let u = t / 1.15
          5.5 * pow(1.0 - u, 1.42)
        else:
          0.0
      let lateralM = 1.10
      let distM = sqrt(xLong * xLong + lateralM * lateralM)
      let pan = clamp(-xLong / 8.5, -0.68, 0.0)
    let load =
      if t <= cutoff: 1.0
      elif t < cutoff+0.26: 1.0 - (t - cutoff) / 0.26
      else: 0.0
    distTrack.add (t: t, load: load, pan: pan, distM: distM)
    if t <= perf.durationSec + 0.05:
      retTrack.add (timeSec: t, distanceM: distM, pan: pan)

  var passed = renderRetardedPass(
    motor, sampleRate, retTrack,
    refDistM = 6.2,
    distOffsetM = 3.8,
    micHeightM = 1.35,
    sourceHeightM = 0.42,
    groundReflection = 0.34,
    cutJumpDistM = 1.5,
    cutFadeMs = 6.0
  )
  engine_acoustics_lib.applyEdgeFades(passed, 14.0, 140.0)
  (pcm: passed, distTrack: distTrack)

# ---------------------------------------------------------------------------
# 4. 4.5 s APEX-GT Transformation Choreography Builder (Controls + Impacts)
# ---------------------------------------------------------------------------

proc addControlRow(arr: var JsonNode, tSec, value, pan, distM: float64) =
  let tick = clamp(int(round(tSec * float64(SampleRate))), 0, TotalSamples)
  arr.add(%* [tick, value, pan, distM])

proc addImpact(arr: var JsonNode, id: ApexGtRigContact, tSec, impulse, pan, distM: float64) =
  var screen=tSec+cueOffset
  when defined(gtRace):
    if id==evBrakeSquat and tSec==0.72:screen=0.46
    screen=screenTime(screen)
  let tick = clamp(int(round(screen * float64(SampleRate))), 0, TotalSamples - 1)
  arr.add(%* {
    "id": $id,
    "tick": tick,
    "impulse": impulse,
    "pan": pan,
    "distance": distM
  })

proc buildChoreographySheet(engineDist: seq[tuple[t, load, pan, distM: float64]]): JsonNode =
  var controls = newJObject()
  var impacts = newJArray()

  # Distance-tracking engine actuator (audio rendered via renderRetardedPass)
  var engRows = newJArray()
  for pt in engineDist:
    engRows.addControlRow(pt.t, pt.load, pt.pan, pt.distM)
  controls[$avEngine] = engRows

  # 0.65 - 1.15 s: Hard braking tire scrub on dry sunlit paddock asphalt
  var tireL = newJArray()
  var tireR = newJArray()
  for pair in [
    (0.00, 0.00), (0.62, 0.00), (0.68, 0.72), (0.82, 1.05),
    (0.98, 0.92), (1.10, 0.48), (1.17, 0.00), (DurationSec, 0.00)
  ]:
    let d = if pair[0] <= 1.15: 1.10 + 2.4 * (1.0 - pair[0] / 1.15) else: 1.10
    tireL.addControlRow(pair[0], pair[1], -0.26, d)
    tireR.addControlRow(pair[0], pair[1] * 0.94, 0.22, d)
  controls[$avTireScrub & ".L"] = tireL
  controls[$avTireScrub & ".R"] = tireR

  # 1.20 - 2.40 s: Rear clamshell + leg deployment high-torque carbon/titanium servo sweeps
  var clamL = newJArray()
  var clamR = newJArray()
  for pair in [
    (0.00, 0.00), (1.18, 0.00), (1.24, 1.45), (1.42, 1.80),
    (1.58, 1.30), (1.76, 1.65), (1.84, 0.22), (1.94, 1.55),
    (2.22, 1.40), (2.36, 0.45), (2.44, 0.00), (DurationSec, 0.00)
  ]:
    clamL.addControlRow(pair[0], pair[1], -0.34, 2.2)
    clamR.addControlRow(pair[0], pair[1] * 0.96, 0.34, 2.2)
  controls[$avClamshellServo & ".L"] = clamL
  controls[$avClamshellServo & ".R"] = clamR

  # 2.40 - 3.80 s: Hood-to-chest fold, articulated shoulder/forearm servo whine & helmet slide
  var armL = newJArray()
  var armR = newJArray()
  for pair in [
    (0.00, 0.00), (2.38, 0.00), (2.46, 1.55), (2.78, 1.72),
    (2.94, 1.25), (3.14, 1.65), (3.44, 1.42), (3.60, 0.55),
    (3.66, 1.20), (3.74, 0.12), (3.80, 0.00), (DurationSec, 0.00)
  ]:
    armL.addControlRow(pair[0], pair[1], -0.40, 2.4)
    armR.addControlRow(pair[0], pair[1] * 0.97, 0.40, 2.4)
  controls[$avArmServo & ".L"] = armL
  controls[$avArmServo & ".R"] = armR

  # Pneumatic valve flare pulses (clamshell release + crimson GT40 door-wing flare)
  var pneu = newJArray()
  for pair in [
    (0.00, 0.00, 0.00), (1.19, 0.00, 0.00), (1.22, 0.72, -0.10), (1.30, 0.04, -0.10),
    (2.40, 0.02, -0.32), (2.44, 0.92, -0.36), (2.53, 0.04, -0.36),
    (2.56, 0.02,  0.34), (2.60, 0.88,  0.36), (2.70, 0.04,  0.36),
    (3.64, 0.02,  0.00), (3.68, 0.56,  0.00), (3.76, 0.00,  0.00),
    (DurationSec, 0.00, 0.00)
  ]:
    pneu.addControlRow(pair[0], pair[1], pair[2], 2.2)
  controls[$avPneumatic] = pneu

  when defined(gtRace):
    # Mechanism cues live in take time. Shift only the interior keys.
    for name,curve in controls.pairs:
      if name == $avEngine:continue
      for i in 1 ..< curve.len-1:
        curve[i].elems[0]= %(curve[i][0].getInt+int(cueOffset*SampleRate))
    # Precharge, then vent the two outriggers as their rollers clear the ground.
    let valves=controls[$avPneumatic]
    var pulse=newJArray()
    pulse.add valves[0]
    pulse.addControlRow(rollersDown-0.13,0.0,-0.22,2.9)
    pulse.addControlRow(rollersDown,0.48,-0.22,2.7)
    pulse.addControlRow(thrust,0.12,0,2.7)
    pulse.addControlRow(thrust+0.046,0.95,0.18,2.7)
    pulse.addControlRow(launch-0.04,0.09,0.18,2.8)
    for i in 1..<valves.len:pulse.add valves[i]
    controls[$avPneumatic]=pulse
    for side in [".L",".R"]:
      let curve=controls[$avTireScrub & side]
      let pan=if side==".L": -0.25 else:0.25
      var skid=newJArray()
      for i in 0..<curve.len-1:skid.add curve[i]
      let plant=if side==".L":touch else:catchToe
      skid.addControlRow(plant,0,pan,3.8)
      skid.addControlRow(plant+0.035,1.5,pan,3.4)
      skid.addControlRow(plant+0.38,1.12,pan,3.6)
      skid.addControlRow(stop,0,pan,4.2)
      skid.addControlRow(DurationSec,0,pan,4.2)
      controls[$avTireScrub & side]=skid

    # Neck tracking, then the small focus adjustment in the portrait.
    for side in [".L",".R"]:
      let name= $avArmServo & side
      let pan=if side==".L": -0.22 else:0.22
      var turn=newJArray()
      for i in 0..<controls[name].len-1:turn.add controls[name][i]
      for (s,gain) in [(6.34,0.0),(6.83,0.28),(7.33,0.0),(7.41,0.0),
                       (8.16,0.23),(8.50,0.05),(8.74,0.16),(8.88,0.04),(9.14,0.10),(9.39,0.0)]:
        turn.addControlRow(s,gain,pan,3.2)
      turn.addControlRow(DurationSec,0,pan,3.2)
      controls[name]=turn
    for name,curve in controls.pairs:
      if name == $avEngine:continue
      for i in 1..<curve.len-1:
        let t=curve[i][0].getInt.float64/SampleRate
        curve[i].elems[0]= %int(round(screenTime(t)*SampleRate))

  # --- Synced Choreography Impacts ---
  # 0.65 - 1.15 s: Caliper bite & suspension squat thud
  impacts.addImpact(evBrakeSquat, 0.72, 0.82, -0.14, 2.4)
  impacts.addImpact(evBrakeSquat, 1.06, 1.18,  0.02, 1.6)

  # 1.20 - 2.40 s: Rear clamshell unlatch + staggered latch locks
  impacts.addImpact(evClamshellUnlatch, 1.20, 1.22, -0.06, 2.0)
  impacts.addImpact(evLatchLock,        1.42, 0.96, -0.34, 2.1)
  impacts.addImpact(evLatchLock,        1.58, 1.04,  0.34, 2.1)
  impacts.addImpact(evLatchLock,        1.72, 0.92, -0.22, 2.1)

  # 1.85 s: Heavy grounded boot plant (seismic 0.82 + deep_hull_gong + addSubLock + tarmac grit)
  when defined(gtRace):
    # Toe impacts carry the mass. Quieter mechanism seats mark the heel rolls.
    impacts.addImpact(evBootPlant,touch-cueOffset,1.6,-0.27,1.8)
    impacts.addImpact(evPinSeat,leadHeel-cueOffset,0.51,-0.26,2.3)
    impacts.addImpact(evBootPlant,catchToe-cueOffset,0.87,0.32,2.6)
    impacts.addImpact(evLatchLock,catchHeel-cueOffset,0.63,0.29,2.6)
  else:
    impacts.addImpact(evBootPlant,1.85,1.55,0.0,1.8)

  # Post-plant hip/knee lock stagger
  impacts.addImpact(evLatchLock,        2.10, 1.10,  0.26, 2.1)
  impacts.addImpact(evLatchLock,        2.28, 1.16, -0.24, 2.2)

  # 2.40 - 3.80 s: Hood-to-chest fold + crimson GT40 door-wing pneumatic flare + arm locks
  impacts.addImpact(evDoorWingFlare,    2.44, 1.28, -0.38, 2.3)
  impacts.addImpact(evDoorWingFlare,    2.58, 1.24,  0.38, 2.3)
  impacts.addImpact(evLatchLock,        2.86, 1.32,  0.00, 2.2)
  impacts.addImpact(evLatchLock,        3.16, 1.06, -0.42, 2.4)
  impacts.addImpact(evLatchLock,        3.44, 1.12,  0.42, 2.4)

  # 3.65 - 4.15 s: Racing-helmet pinnedSlide lock-in + ice-blue visor power-up harmonic chord
  impacts.addImpact(evPinSeat,          3.72, 1.38,  0.00, 2.0)
  impacts.addImpact(evVisorPower,       3.86, 1.15,  0.00, 1.9)

  when defined(gtRace):
    impacts.addImpact(evLatchLock,rollersDown-cueOffset,0.92,-0.24,3.4)
    impacts.addImpact(evPinSeat,thrust-cueOffset,1.21,0.19,3.2)
    impacts.addImpact(evPinSeat,launch-cueOffset,1.55,-0.06,3.1)
    impacts.addImpact(evLatchLock,foldEnd-cueOffset,0.78,0.23,3.8)
    for j in 0..3:
      impacts.addImpact(evLatchLock,5.21+0.132*j.float64-cueOffset,0.41+0.043*j.float64,
        if j mod 2==0: -0.26 else:0.26,3.2)
    impacts.addImpact(evLatchLock,stop-cueOffset,0.78,0.12,2.9)
    let bottom=touch+drive.bottomOutAt.float64/replayRate
    impacts.addImpact(evBrakeSquat,bottom-cueOffset,1.19,-0.10,2.6)
    for j in [0,2,3,6]:
      let side=if j mod 3==0: -1.0 else:1.0
      let seat=fins.inward[j].seat.float64+side*finOffset
      impacts.addImpact(evLatchLock,seat-cueOffset,0.32,side*0.41,3.8)
    for j in [1,4,7]:
      impacts.addImpact(evLatchLock,grilleSeat+j.float64*grilleStagger-cueOffset,0.28,0,2.3)
    impacts.addImpact(evLatchLock,7.36-cueOffset,0.16,0.11,3.4)
    impacts.addImpact(evLatchLock,9.13-cueOffset,0.11,-0.07,3.0)
    var ordered=impacts.getElems
    ordered.sort(proc(a,b:JsonNode):int=cmp(a["tick"].getInt,b["tick"].getInt))
    impacts= %ordered

  %* {
    "rate": SampleRate,
    "samples": TotalSamples,
    "duration_s": DurationSec,
    "controls": controls,
    "impacts": impacts
  }

# ---------------------------------------------------------------------------
# 5. Main Render Runner -> `build/ford_gt_scene/apex_gt.f32`
# ---------------------------------------------------------------------------

proc loadStudioBank(): FoleyBank =
  result = initBank()
  let libRoot =
    if dirExists("departments/sound-design/foley_lib"): "departments/sound-design/foley_lib"
    else: ".cartograph/departments/sound-design/foley_lib"
  for pack in ["mech", "cafe", "outdoors", "scifi"]:
    let pDir = libRoot / pack
    if dirExists(pDir):
      for kind, path in walkDir(pDir):
        if kind == pcFile and path.endsWith(".wav"):
          let key=pack & "/" & splitFile(path).name
          when defined(gtRace):
            # Retain the existing rig slots, with the circuit's own sound palette.
            # Use the workshop mechanical bank and the public-domain outdoor bed.
            let source=case key
              of "outdoors/thunder_rumble_bed": "mech/compressor_motor_bed"
              of "outdoors/woods_rain_bed": "outdoors/rain_window_bed"
              of "scifi/airlock_door_close": "mech/pneumatic_burst_3"
              of "scifi/commuter_rail_bed": "mech/chain_drive_idle_bed"
              of "scifi/bowed_metal_drone_1": "scifi/deep_hull_gong"
              of "scifi/bowed_metal_drone_2": "mech/metal_clang_3"
              of "mech/heavy_compressor_start": "mech/compressor_motor_bed"
              else:key
            result.loadAtomIntoBank(key,libRoot / (source & ".wav"))
          else:
            result.loadAtomIntoBank(key,path)

proc main() =
  let outDir =
    if paramCount() >= 1: paramStr(1)
    elif defined(gtRace): "build/gt_race"
    else: "build/ford_gt_scene"
  createDir(outDir)

  let bank = loadStudioBank()
  let (enginePass, engineDist) = renderFordGtRetardedPass(SampleRate)
  let sheet = buildChoreographySheet(engineDist)
  writeFile(outDir / "apex_sounds.json", pretty(sheet))

  # 1) Render 5-bus hybrid real-foley rig stage (ducking, slapback, distance-scaled FDN)
  var rendered = renderAcousticRigStage(
    ApexGtRig, bank, sheet["controls"], sheet["impacts"], TotalSamples, SampleRate,
    customActuators = initTable[string, seq[float64]](),
    strictIds = true, baseSeed = 2006'u64
  )

  # 2) Sum physical Doppler + 2-path dry-asphalt 5.4L Supercharged V8 pass
  let engGain =
    if ApexGtRig.actuators.hasKey($avEngine): ApexGtRig.actuators[$avEngine].customGain
    else: 0.94
  var engBus = foley_sampler_lib.StereoPcm(
    sampleRate: SampleRate,
    left: newSeq[float64](TotalSamples),
    right: newSeq[float64](TotalSamples)
  )
  let nEng = min(TotalSamples, enginePass.left.len)
  for i in 0 ..< nEng:
    engBus.left[i] = enginePass.left[i] * engGain
    engBus.right[i] = enginePass.right[i] * engGain
  engBus.applyExteriorSlapback(
    delayMs = ApexGtRig.slapbackDelayMs,
    wet = ApexGtRig.slapbackWet * 0.70,
    dampHz = 3000.0
  )
  for i in 0 ..< TotalSamples:
    rendered.pcm.left[i] += engBus.left[i]
    rendered.pcm.right[i] += engBus.right[i]

  # 3) Physical `universal_transform_acoustics_nim` structural `addSubLock` & `addMetalScrape` accents
  var accentBus = ta.StereoPcm(
    sampleRate: SampleRate,
    left: newSeq[float64](TotalSamples),
    right: newSeq[float64](TotalSamples)
  )
  for idx, e in sheet["impacts"].getElems:
    let id = e["id"].getStr
    let d = e["distance"].getFloat
    let t = float64(e["tick"].getInt) / float64(SampleRate) + d / 343.0
    let pan = clamp(e["pan"].getFloat * 1.35, -1.0, 1.0)
    let imp = e["impulse"].getFloat
    let lvl = rigRangeGain(ApexGtRig, d) * pow(max(0.05, imp), 0.42)
    let evSeed = 0xA9E467'u64 xor (uint64(idx + 1) * 2654435761'u64)

    if id == $evBootPlant:
      ta.addSubLock(accentBus, ApexMechSpec, t + 0.003, pan, lvl * 1.05, evSeed)
    elif id == $evPinSeat:
      ta.addSubLock(accentBus, ApexMechSpec, t + 0.004, pan, lvl * 0.56, evSeed)
      ta.addMetalScrape(accentBus, ApexMechSpec, max(0.0, t - 0.085), 0.095,
                        980.0, 1850.0, pan, lvl * 0.42, evSeed xor 0x33'u64)
    elif id == $evDoorWingFlare:
      ta.addMetalScrape(accentBus, ApexMechSpec, t + 0.010, 0.22,
                        680.0, 1520.0, pan, lvl * 0.54, evSeed)
    elif id == $evLatchLock and imp >= 1.25:
      ta.addSubLock(accentBus, ApexMechSpec, t + 0.005, pan, lvl * 0.48, evSeed)
      ta.addMetalScrape(accentBus, ApexMechSpec, t + 0.025, 0.16,
                        820.0, 1680.0, pan, lvl * 0.36, evSeed xor 0x55'u64)

  # Dedicated forearm rail slide scrape accent during upper-body lock-in
  when defined(gtRace):
    for i in 0..4:
      let strike=if i mod 2==0:touch else:catchToe
      ta.addMetalScrape(accentBus,ApexMechSpec,screenTime(strike+0.018+(i div 2).float64*0.31),0.24,
        1280-130*i.float64,2620-240*i.float64,if i mod 2==0: -0.36 else:0.36,
        0.42-0.061*i.float64,0x7fa4'u64+uint64(i))
  ta.addMetalScrape(accentBus, ApexMechSpec, screenTime(3.04+cueOffset), 0.20, 740.0, 1620.0, -0.28, 0.44, 0xF04D304'u64)

  when defined(gtRace):
    # Excite the two pump housings at tooth engagement, using the same
    # shaft phase as the visible gears. Filtered air follows louvre opening.
    var noise=0x89af2213'u32
    var air,rumble,prev:float64
    var last=[-1.0,-1.0]
    for i in int(screenTime(5.15)*SampleRate)..<TotalSamples:
      let sec=i.float64/SampleRate
      let s=actionTime(Tick(i))
      let angle=pumpDegrees(s).float64/360
      let energy=clamp((s.float64-5.15)/0.54,0.0,1.0)
      let load=cooling(s).float64
      noise=noise*1664525'u32+1013904223'u32
      let input=noise.float64/2147483648.0-1
      air+=0.19*(input-air)
      rumble+=0.018*(input-rumble)
      var pair:array[2,float64]
      for j in 0..1:
        let offset=0.50*j.float64
        let tooth=26*angle+offset
        if floor(tooth)>floor(26*prev+offset):last[j]=sec
        let age=sec-last[j]
        let tap=exp(-age*63)*(sin(2*PI*(618+67*j.float64)*age)+0.48*sin(2*PI*1421*age))
        let breath=(0.48+load)*(air-rumble)
        let motor=sin(2*PI*(angle*286+0.064*input+offset*0.35))
        pair[j]=energy*(0.013*tap+0.012*breath+0.053*rumble+0.003*motor)
      accentBus.left[i]+=pair[0]*0.80+pair[1]*0.20
      accentBus.right[i]+=pair[1]*0.80+pair[0]*0.20
      prev=angle

  var accentGlue = foley_sampler_lib.StereoPcm(
    sampleRate: SampleRate,
    left: move(accentBus.left),
    right: move(accentBus.right)
  )
  accentGlue.applyExteriorSlapback(
    delayMs = ApexGtRig.slapbackDelayMs,
    wet = ApexGtRig.slapbackWet * 0.65,
    dampHz = 3200.0
  )
  for i in 0 ..< TotalSamples:
    rendered.pcm.left[i] += accentGlue.left[i]
    rendered.pcm.right[i] += accentGlue.right[i]

  foley_sampler_lib.applyEdgeFades(rendered.pcm, 16.0, 200.0)

  # Write interleaved float32 stereo PCM (`build/ford_gt_scene/apex_gt.f32`)
  let outPath = outDir / "apex_gt.f32"
  var interleaved = newSeq[array[2, float32]](TotalSamples)
  for i in 0 ..< TotalSamples:
    interleaved[i] = [rendered.pcm.left[i].float32, rendered.pcm.right[i].float32]
  let f = open(outPath, fmWrite)
  defer: f.close()
  let nBytes = TotalSamples * sizeof(interleaved[0])
  if f.writeBuffer(addr interleaved[0], nBytes) != nBytes:
    raise newException(IOError, "Incomplete stereo float32 write: " & outPath)

  echo "APEX-GT soundscape rendered: ", outPath, " (", TotalSamples, " frames @ ", SampleRate, " Hz)"
  echo "Scored contacts: ", rendered.counts

when isMainModule:
  main()
