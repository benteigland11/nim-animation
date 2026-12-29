## Breakwater Unified Audio-Visual Rig Declaration (Single Source of Truth).
##
## Compile-time verified via `bindFoleyCatalog` + `defineAcousticRig`:
##   - Generates typed `BreakwaterRigActuator` (`avDiesel`, `avTireSpray`, `avStress`, `avHoist`, ...)
##     and `BreakwaterRigContact` (`evPalm`, `evPlant`, `evSparkSkid`, `evCatch`, ...) enums imported
##     directly by `rehearse.nim` (the 3D physics pass).
##   - Generates `BreakwaterRig` (`AcousticRigSpec`) rendered directly by `mix.nim`
##     via `renderAcousticRigStage` — eliminating manual string switchboards and
##     making video<->audio drift a compile-time error!

import ../../cg/universal_foley_sampler_nim/src/foley_sampler_lib

bindFoleyCatalog(StudioAtom, staticRead("../../departments/sound-design/foley_lib/catalog.json"))

defineAcousticRig BreakwaterRig, StudioAtom:
  environment:
    ground = surfWetConcrete
    roomWet = 0.16
    roomDecay = 0.42
    roomDampHz = 5200.0
    rangeRefM = 11.0
    rangeOffsetM = 6.5
    cutFadeMs = 6.0
    duckActuatorsDb = -4.2
    duckAmbienceDb = -3.5
    slapbackDelayMs = 96.0
    slapbackWet = 0.16
    distanceWetScale = 0.015
    # Layered wet night-shift container-terminal ambience:
    # deep storm/harbor air + distant low-passed crane/rail hum + gentle apron rain
    ambience faOutdoorsThunderRumbleBed, rate = 0.82, gain = 0.095, lpHz = 260.0, hpHz = 28.0, dur = 3.0, step = 2.20
    ambience faScifiCommuterRailBed,     rate = 0.55, gain = 0.055, lpHz = 420.0, hpHz = 42.0, dur = 3.1, step = 2.30
    ambience faOutdoorsWoodsRainBed,     rate = 0.94, gain = 0.046, lpHz = 4600.0, hpHz = 260.0, dur = 3.0, step = 2.25

  # --- Continuous Physics-Driven Actuators ---
  actuator avDiesel, space = msWorldSpeed, customEngine = true, customGain = 0.92
  actuator avAir, space = msNormalizedLoad, pulseAir = true:
    airPool @[faMechPneumaticBurst1, faMechPneumaticBurst2, faMechPneumaticBurst3], tail = faCafeEspressoSteamBed, gain = 0.30
  actuator avTireSpray, space = msWorldSpeed, speedThreshold = 0.08:
    grain faCafeWaterPourBed,      rate = 0.74, gain = 0.32, grainSec = 0.36, pitchDepth = 0.24, lpHz = 5200.0, hpHz = 280.0
    grain faOutdoorsRainWindowBed, rate = 0.86, gain = 0.24, grainSec = 0.40, pitchDepth = 0.18, lpHz = 3600.0, hpHz = 280.0
  actuator avPalmDrag, space = msWorldSpeed, speedThreshold = 0.05:
    grain faCafeClothBrushSoft,   rate = 0.38, gain = 0.59, grainSec = 0.18, pitchDepth = 0.37, lpHz = 3100.0, hpHz = 110.0
    grain faCafeClothRustleSwish, rate = 0.44, gain = 0.41, grainSec = 0.26, pitchDepth = 0.31, lpHz = 2400.0, hpHz = 145.0
  actuator avStress, space = msLocalRelative, speedThreshold = 0.22:
    grain faMechHandleCreakClick1, rate = 0.54, gain = 0.34, grainSec = 0.22, pitchDepth = 0.20, lpHz = 1800.0, hpHz = 65.0
    grain faCafeChairCreak1,       rate = 0.48, gain = 0.28, grainSec = 0.26, pitchDepth = 0.18, lpHz = 1650.0, hpHz = 55.0
  actuator avSuspension, space = msLocalRelative:
    grain faMechHydraulicMotorBed, rate = 0.68, gain = 0.24, grainSec = 0.36, pitchDepth = 0.18, lpHz = 2400.0, hpHz = 55.0
    grain faMechHandleCreakClick1, rate = 0.56, gain = 0.18, grainSec = 0.22, pitchDepth = 0.16, lpHz = 1800.0, hpHz = 70.0
    grain faCafeChairCreak1,       rate = 0.52, gain = 0.14, grainSec = 0.24, pitchDepth = 0.15, lpHz = 1600.0, hpHz = 65.0
  actuator avBoom, space = msLocalRelative, gateStartSec = 1.85, gateRampSec = 0.30:
    grain faMechChainDriveIdleBed,  rate = 0.62, gain = 0.26, grainSec = 0.38, pitchDepth = 0.22, lpHz = 2800.0, hpHz = 50.0
    grain faMechCompressorMotorBed, rate = 0.82, gain = 0.22, grainSec = 0.34, pitchDepth = 0.16, lpHz = 2200.0, hpHz = 45.0
    grain faMechHydraulicMotorBed,  rate = 0.78, gain = 0.18, grainSec = 0.36, pitchDepth = 0.18, lpHz = 2600.0, hpHz = 70.0
  actuator avAnkle, space = msLocalRelative, gateStartSec = 1.85, gateRampSec = 0.30:
    grain faMechChainDriveRev,      rate = 0.68, gain = 0.28, grainSec = 0.34, pitchDepth = 0.24, lpHz = 2800.0, hpHz = 55.0
    grain faMechCompressorMotorBed, rate = 0.86, gain = 0.22, grainSec = 0.32, pitchDepth = 0.18, lpHz = 2400.0, hpHz = 50.0
    grain faMechRatchetLoop,        rate = 0.84, gain = 0.10, grainSec = 0.22, pitchDepth = 0.22, lpHz = 4600.0, hpHz = 380.0
  actuator avHoist, space = msLocalRelative:
    grain faMechChainDriveIdleBed,  rate = 0.66, gain = 0.38, grainSec = 0.30, pitchDepth = 0.22, lpHz = 2800.0, hpHz = 48.0
    grain faMechChainDriveRev,      rate = 0.58, gain = 0.26, grainSec = 0.28, pitchDepth = 0.24, lpHz = 2600.0, hpHz = 55.0
    grain faMechCompressorMotorBed, rate = 0.68, gain = 0.30, grainSec = 0.32, pitchDepth = 0.15, lpHz = 2000.0, hpHz = 42.0
  actuator avBolt, space = msLocalRelative:
    grain faScifiCommuterRailBed,  rate = 1.08, gain = 0.24, grainSec = 0.22, pitchDepth = 0.18, lpHz = 3600.0, hpHz = 180.0
    grain faMechHydraulicMotorBed, rate = 1.14, gain = 0.16, grainSec = 0.16, pitchDepth = 0.14, lpHz = 3200.0, hpHz = 140.0
  actuator avDoor, space = msLocalRelative:
    grain faScifiAirlockDoorClose, rate = 0.82, gain = 0.30, grainSec = 0.34, pitchDepth = 0.20, lpHz = 3800.0, hpHz = 85.0
    grain faMechRatchetLoop,       rate = 0.96, gain = 0.16, grainSec = 0.20, pitchDepth = 0.22, lpHz = 4400.0, hpHz = 360.0
  actuator avSlide, space = msLocalRelative:
    grain faScifiCommuterRailBed,  rate = 0.88, gain = 0.24, grainSec = 0.36, pitchDepth = 0.20, lpHz = 3600.0, hpHz = 180.0
    grain faMechHydraulicMotorBed, rate = 0.96, gain = 0.12, grainSec = 0.34, pitchDepth = 0.16, lpHz = 2800.0, hpHz = 110.0
  actuator avTraverse, space = msLocalRelative:
    grain faScifiCommuterRailBed,   rate = 0.96, gain = 0.22, grainSec = 0.32, pitchDepth = 0.22, lpHz = 3600.0, hpHz = 180.0
    grain faMechCompressorMotorBed, rate = 1.02, gain = 0.14, grainSec = 0.30, pitchDepth = 0.16, lpHz = 2600.0, hpHz = 80.0
  actuator avWindow, space = msLocalRelative:
    grain faMechRatchetLoop, rate = 1.16, gain = 0.15, grainSec = 0.18, pitchDepth = 0.20, lpHz = 4800.0, hpHz = 420.0
  actuator avHatch, space = msLocalRelative:
    grain faScifiAirlockDoorClose,  rate = 0.88, gain = 0.24, grainSec = 0.34, pitchDepth = 0.18, lpHz = 3400.0, hpHz = 80.0
    grain faMechCompressorMotorBed, rate = 0.98, gain = 0.14, grainSec = 0.32, pitchDepth = 0.16, lpHz = 2400.0, hpHz = 70.0
  actuator avDrive, space = msLocalRelative, gateStartSec = 1.85, gateRampSec = 0.30:
    grain faMechHydraulicMotorBed,  rate = 0.76, gain = 0.18, grainSec = 0.36, pitchDepth = 0.20, lpHz = 2600.0, hpHz = 65.0
    grain faMechCompressorMotorBed, rate = 0.86, gain = 0.12, grainSec = 0.34, pitchDepth = 0.16, lpHz = 2200.0, hpHz = 55.0

  # --- Mechanical Contacts & Ground/Material Impacts ---
  contact evPalm, fromSurface = surfDrySteel, toSurface = surfWetConcrete:
    layer faMechHeavyDoorSlam1,  rate = 0.44, gain = 0.84, lpHz = 3800.0
    roundRobin @[faMechMetalClang1, faMechMetalClang2, faMechMetalClang3, faMechMetalClang4], rate = 0.86, gain = 0.40, span = 0.26, delay = 0.004, lpHz = 5400.0
    layer faMechHydraulicClunk1, rate = 0.56, gain = 0.38, span = 0.18, delay = 0.014, lpHz = 3200.0
    layer faScifiDeepHullGong,   rate = 0.32, gain = 0.34, span = 0.65, delay = 0.008, lpHz = 480.0
    layer faMechPneumaticBurst2, rate = 0.74, gain = 0.24, span = 0.18, delay = 0.034, hpHz = 420.0
    splash @[faCafeWaterSplashPour2, faCafeWaterSplashPour1], rate = 0.84, gain = 0.40, span = 0.30, delay = 0.016
    seismic 0.62

  contact evUnload, fromSurface = surfDrySteel, toSurface = surfDrySteel:
    layer faMechLatchSlamTight,  rate = 1.00, gain = 0.36, span = 0.14, lpHz = 4800.0
    layer faMechHeavyLockImpact, rate = 0.72, gain = 0.40, span = 0.16, delay = 0.004, lpHz = 4400.0
    layer faMechPneumaticBurst3, rate = 0.80, gain = 0.38, span = 0.20, delay = 0.012, hpHz = 420.0

  contact evPlant, fromSurface = surfDrySteel, toSurface = surfWetConcrete:
    layer faMechHeavyDoorSlam1,  rate = 0.44, gain = 0.94, lpHz = 3000.0
    layer faMechHeavyLockImpact, rate = 0.36, gain = 0.80, lpHz = 1850.0
    roundRobin @[faMechMetalClang1, faMechMetalClang2, faMechMetalClang3, faMechMetalClang4], rate = 0.80, gain = 0.52, span = 0.34, delay = 0.004, lpHz = 4800.0
    layer faScifiDeepHullGong,   rate = 0.30, gain = 0.44, span = 0.80, delay = 0.006, lpHz = 460.0
    layer faMechPneumaticBurst1, rate = 0.62, gain = 0.26, span = 0.28, delay = 0.055, hpHz = 380.0
    splash @[faCafeWaterSplashPour1, faCafeWaterSplashPour2], rate = 0.76, gain = 0.50, span = 0.42, delay = 0.014
    seismic 0.92

  contact evRelease, fromSurface = surfDrySteel, toSurface = surfAir:
    layer faMechLatchSlamTight, rate = 1.02, gain = 0.44, span = 0.16, lpHz = 5200.0
    roundRobin @[faMechHydraulicClunk1, faMechHeavyLockImpact, faMechHydraulicClunk2], rate = 0.72, gain = 0.38, span = 0.22, delay = 0.008, lpHz = 4200.0
    roundRobin @[faMechPneumaticBurst2, faMechPneumaticBurst3, faMechPneumaticBurst1], rate = 0.88, gain = 0.44, span = 0.34, delay = 0.012, hpHz = 420.0

  contact evSparkSkid, fromSurface = surfDrySteel, toSurface = surfWetConcrete:
    roundRobin @[faMechMetalClang1, faMechMetalClang3, faMechMetalClang2, faMechMetalClang4], rate = 1.38, gain = 0.44, span = 0.16, hpHz = 620.0, lpHz = 6800.0
    layer faMechMetalDropBolt,        rate = 1.32, gain = 0.38, span = 0.14, delay = 0.002, hpHz = 900.0, lpHz = 7400.0
    layer faScifiCommuterRailBed,     rate = 1.65, gain = 0.36, span = 0.34, delay = 0.006, hpHz = 850.0, lpHz = 5800.0
    layer faOutdoorsCampfireCrackleBed, rate = 1.48, gain = 0.72, span = 0.36, delay = 0.004, hpHz = 1200.0, lpHz = 9200.0
    seismic 0.22

  contact evPower, fromSurface = surfTitanium, toSurface = surfAir:
    layer faScifiConsoleSwitchClick,  rate = 1.08, gain = 0.52, span = 0.22, lpHz = 7200.0
    layer faMechHeavyCompressorStart, rate = 0.80, gain = 0.44, span = 0.82, delay = 0.02, lpHz = 4400.0
    layer faScifiBowedMetalDrone1,    rate = 0.86, gain = 0.46, span = 1.15, delay = 0.03, lpHz = 3600.0, hpHz = 95.0
    layer faScifiBowedMetalDrone2,    rate = 0.64, gain = 0.32, span = 1.25, delay = 0.055, lpHz = 2800.0, hpHz = 120.0

  contact evCatch, fromSurface = surfDrySteel, toSurface = surfDrySteel:
    layer faMechLatchSlamTight, rate = 0.94, gain = 0.42, span = 0.18, offset = 0.020, lpHz = 4800.0
    roundRobin @[faMechHydraulicClunk1, faMechHeavyLockImpact, faMechHydraulicClunk2], rate = 0.70, gain = 0.54, span = 0.26, delay = 0.008, lpHz = 3800.0
    roundRobin @[faMechMetalClang1, faMechMetalClang2, faMechMetalClang3, faMechMetalClang4], rate = 0.92, gain = 0.34, span = 0.24, delay = 0.014, lpHz = 5200.0
    layer faMechHeavyDoorSlam2, rate = 0.54, gain = 0.54, span = 0.38, delay = 0.022, lpHz = 3400.0, minImpulse = 1.15
    layer faScifiDeepHullGong,  rate = 0.34, gain = 0.38, span = 0.65, delay = 0.010, lpHz = 520.0, minImpulse = 1.00
    seismic 0.48

  contact evBuffer, fromSurface = surfDrySteel, toSurface = surfDrySteel:
    layer faMechLatchSlamTight, rate = 0.94, gain = 0.42, span = 0.18, offset = 0.020, lpHz = 4800.0
    roundRobin @[faMechHydraulicClunk1, faMechHeavyLockImpact, faMechHydraulicClunk2], rate = 0.70, gain = 0.54, span = 0.26, delay = 0.008, lpHz = 3800.0
    roundRobin @[faMechMetalClang1, faMechMetalClang2, faMechMetalClang3, faMechMetalClang4], rate = 0.92, gain = 0.34, span = 0.24, delay = 0.014, lpHz = 5200.0
    layer faMechHeavyDoorSlam2, rate = 0.54, gain = 0.54, span = 0.38, delay = 0.022, lpHz = 3400.0, minImpulse = 1.15
    layer faScifiDeepHullGong,  rate = 0.34, gain = 0.44, span = 0.72, delay = 0.008, lpHz = 520.0
    layer faMechPneumaticBurst2, rate = 1.06, gain = 0.30, span = 0.18, delay = 0.024, hpHz = 600.0
    seismic 0.58

  contact evDetent, fromSurface = surfDrySteel, toSurface = surfDrySteel:
    layer faMechLatchSlamTight, rate = 0.98, gain = 0.46, span = 0.14, offset = 0.022, lpHz = 4600.0
    roundRobin @[faMechRatchetWrench1, faMechRatchetWrench3, faMechRatchetWrench2, faMechRatchetWrench4], rate = 0.92, gain = 0.28, span = 0.11, delay = 0.014, hpHz = 420.0, lpHz = 4800.0

  contact evPinSeat, fromSurface = surfDrySteel, toSurface = surfDrySteel:
    layer faMechHeavyLockImpact, rate = 0.80, gain = 0.66, span = 0.29, lpHz = 4400.0
    roundRobin @[faMechHydraulicClunk1, faMechHeavyDoorSlam2, faMechHydraulicClunk2], rate = 0.66, gain = 0.44, span = 0.25, delay = 0.008, lpHz = 3600.0
    layer faScifiDeepHullGong,   rate = 0.34, gain = 0.40, span = 0.68, delay = 0.008, lpHz = 520.0
    layer faMechMetalDropBolt,   rate = 0.79, gain = 0.22, span = 0.128, delay = 0.014, hpHz = 500.0, lpHz = 5400.0
    seismic 0.50

  contact evRatchet, fromSurface = surfDrySteel, toSurface = surfDrySteel:
    roundRobin @[faMechRatchetWrench1, faMechRatchetWrench3, faMechRatchetWrench2, faMechRatchetWrench4], rate = 0.96, gain = 0.16, span = 0.068, hpHz = 520.0, lpHz = 3800.0

  contact evRoofLock, fromSurface = surfDrySteel, toSurface = surfDrySteel:
    layer faMechLatchSlamTight, rate = 0.90, gain = 0.36, span = 0.11, offset = 0.018, lpHz = 4800.0
    roundRobin @[faMechMetalClang1, faMechMetalClang2, faMechMetalClang3, faMechMetalClang4], rate = 1.02, gain = 0.24, span = 0.12, delay = 0.006, hpHz = 280.0, lpHz = 5400.0

  contact evCuffLock, fromSurface = surfDrySteel, toSurface = surfDrySteel:
    roundRobin @[faMechRatchetWrench1, faMechRatchetWrench3, faMechRatchetWrench2, faMechRatchetWrench4], rate = 0.88, gain = 0.30, span = 0.085, hpHz = 420.0, lpHz = 5200.0
    layer faMechMetalDropBolt, rate = 1.02, gain = 0.20, span = 0.09, delay = 0.005, hpHz = 450.0, lpHz = 5600.0

  contact evGillLock, fromSurface = surfTitanium, toSurface = surfTitanium:
    layer faScifiConsoleSwitchClick, rate = 1.18, gain = 0.28, span = 0.075, hpHz = 750.0, lpHz = 6200.0
    layer faMechMetalDropBolt,       rate = 1.28, gain = 0.20, span = 0.085, delay = 0.004, hpHz = 900.0, lpHz = 6200.0

  contact evFinLock, fromSurface = surfDrySteel, toSurface = surfDrySteel:
    roundRobin @[faMechRatchetWrench1, faMechRatchetWrench3, faMechRatchetWrench2, faMechRatchetWrench4], rate = 1.08, gain = 0.15, span = 0.062, hpHz = 580.0, lpHz = 3400.0

  contact evSkinLock, fromSurface = surfDrySteel, toSurface = surfDrySteel:
    roundRobin @[faMechHydraulicClunk1, faMechHeavyLockImpact, faMechHydraulicClunk2], rate = 0.80, gain = 0.36, span = 0.136, lpHz = 4400.0
    roundRobin @[faMechRatchetWrench1, faMechRatchetWrench3, faMechRatchetWrench2, faMechRatchetWrench4], rate = 0.98, gain = 0.20, span = 0.080, delay = 0.011, hpHz = 420.0, lpHz = 4600.0
