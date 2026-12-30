## What the two machines' joints and panels are made of. Three sizes of motor to a machine,
## the click of the valve or brake that lets a joint go, and the stop that ends it.
## Hydraulics, chain and air for the fire engine. Electric drives and small locks for the car.
##
## The recordings are the ones the machines' own rigs use. Ratchets, valves and air live
## above 5 kHz, so they keep their top here. Slowing them is what makes them big.
import ../../cg/universal_foley_sampler_nim/src/foley_sampler_lib

bindFoleyCatalog(Atom,staticRead("../../departments/sound-design/foley_lib/catalog.json"))

defineAcousticRig HeavyJoints, Atom:
  environment:
    ground = surfDryConcrete
    roomWet = 0.05
    roomDecay = 0.22
    roomDampHz = 5200.0
    rangeRefM = 13.0
    rangeOffsetM = 6.5
    duckActuatorsDb = -7.0
    slapbackDelayMs = 84.0
    slapbackWet = 0.04
    distanceWetScale = 0.012
  # Hips, shoulders and waist: a winch hauling forty tonnes.
  actuator avHaul, space = msLocalRelative:
    grain faMechChainDriveIdleBed,  rate = 0.52, gain = 0.46, grainSec = 0.24, pitchDepth = 0.55, lpHz = 5200.0, hpHz = 60.0
    grain faMechHydraulicMotorBed,  rate = 0.62, gain = 0.80, grainSec = 0.26, pitchDepth = 0.60, lpHz = 5600.0, hpHz = 70.0
    grain faMechCompressorMotorBed, rate = 0.90, gain = 0.20, grainSec = 0.30, pitchDepth = 0.40, lpHz = 2400.0, hpHz = 45.0
  # Knees and elbows: rams, with the teeth of the gear showing.
  actuator avRam, space = msLocalRelative:
    grain faMechHydraulicMotorBed,  rate = 0.92, gain = 0.86, grainSec = 0.20, pitchDepth = 0.75, lpHz = 7000.0, hpHz = 110.0
    grain faMechChainDriveRev,      rate = 0.74, gain = 0.44, grainSec = 0.20, pitchDepth = 0.60, lpHz = 6500.0, hpHz = 90.0
    grain faMechRatchetLoop,        rate = 0.42, gain = 0.80, grainSec = 0.18, pitchDepth = 0.45, lpHz = 7500.0, hpHz = 260.0
  # Neck, wrists and ankles.
  actuator avWhir, space = msLocalRelative:
    grain faMechHydraulicMotorBed,  rate = 1.42, gain = 0.70, grainSec = 0.16, pitchDepth = 0.85, lpHz = 7500.0, hpHz = 240.0
    grain faScifiCommuterRailBed,   rate = 1.70, gain = 0.26, grainSec = 0.18, pitchDepth = 0.80, lpHz = 6000.0, hpHz = 260.0
  # The frame taking the strain.
  actuator avGroan, space = msLocalRelative:
    grain faMechHandleCreakClick1,  rate = 0.46, gain = 0.42, grainSec = 0.30, pitchDepth = 0.30, lpHz = 3600.0, hpHz = 60.0
    grain faCafeChairCreak2,        rate = 0.40, gain = 0.80, grainSec = 0.26, pitchDepth = 0.34, lpHz = 4200.0, hpHz = 160.0
  # A valve opens.
  contact evGo, fromSurface = surfDrySteel, toSurface = surfAir:
    layer faMechPneumaticBurst1, rate = 0.62, gain = 0.30, span = 0.13, hpHz = 420.0, lpHz = 8200.0
    roundRobin @[faMechHydraulicClunk1, faMechHydraulicClunk2, faMechHeavyLockImpact], rate = 0.66, gain = 0.52, span = 0.14, lpHz = 5200.0
  # The ram meets its stop.
  contact evStop, fromSurface = surfDrySteel, toSurface = surfDrySteel:
    layer faMechHeavyDoorSlam1, rate = 0.62, gain = 1.10, span = 0.20, lpHz = 5600.0
    roundRobin @[faMechHeavyLockImpact, faMechHydraulicClunk1, faMechHydraulicClunk2], rate = 0.58, gain = 0.74, span = 0.18, delay = 0.004, lpHz = 5600.0
    layer faMechLatchSlamTight, rate = 0.66, gain = 0.52, span = 0.13, delay = 0.016, lpHz = 6500.0
    seismic 0.24
  # Loose plate, a few frames after a blow.
  contact evRattle, fromSurface = surfDrySteel, toSurface = surfDrySteel:
    roundRobin @[faMechMetalClang2, faMechLatchSlamTight, faMechMetalClang4, faMechHydraulicClunk2, faMechMetalClang1], rate = 0.54, gain = 0.40, span = 0.09, hpHz = 150.0, lpHz = 5200.0
  # The brakes let their air go once he has settled.
  contact evSigh, fromSurface = surfDrySteel, toSurface = surfAir:
    layer faMechPneumaticBurst1, rate = 0.40, gain = 0.42, span = 0.30, hpHz = 300.0, lpHz = 7500.0
    layer faCafeEspressoSteamBed, rate = 0.80, gain = 0.30, span = 0.42, delay = 0.03, hpHz = 420.0, lpHz = 7000.0

defineAcousticRig LightJoints, Atom:
  environment:
    ground = surfDryConcrete
    roomWet = 0.05
    roomDecay = 0.20
    roomDampHz = 6200.0
    rangeRefM = 10.0
    rangeOffsetM = 5.0
    duckActuatorsDb = -7.0
    slapbackDelayMs = 84.0
    slapbackWet = 0.04
    distanceWetScale = 0.012
  actuator avHaul, space = msLocalRelative:
    grain faMechChainDriveRev,      rate = 0.96, gain = 0.46, grainSec = 0.16, pitchDepth = 0.70, lpHz = 7000.0, hpHz = 110.0
    grain faMechHydraulicMotorBed,  rate = 1.10, gain = 0.70, grainSec = 0.18, pitchDepth = 0.75, lpHz = 7000.0, hpHz = 120.0
  actuator avRam, space = msLocalRelative:
    grain faMechHydraulicMotorBed,  rate = 1.52, gain = 0.80, grainSec = 0.14, pitchDepth = 0.95, lpHz = 8500.0, hpHz = 200.0
    grain faScifiCommuterRailBed,   rate = 1.60, gain = 0.24, grainSec = 0.16, pitchDepth = 0.90, lpHz = 7000.0, hpHz = 240.0
    grain faMechRatchetLoop,        rate = 0.66, gain = 0.66, grainSec = 0.12, pitchDepth = 0.55, lpHz = 9000.0, hpHz = 420.0
  actuator avWhir, space = msLocalRelative:
    grain faMechHydraulicMotorBed,  rate = 2.05, gain = 0.62, grainSec = 0.12, pitchDepth = 0.90, lpHz = 9000.0, hpHz = 360.0
    grain faMechChainDriveRev,      rate = 1.80, gain = 0.26, grainSec = 0.12, pitchDepth = 0.80, lpHz = 8000.0, hpHz = 320.0
  # Hundreds of small parts running along their rails, and the big plates over them.
  actuator avSwarm, space = msLocalRelative:
    grain faMechRatchetLoop,        rate = 0.58, gain = 1.10, grainSec = 0.10, pitchDepth = 0.60, lpHz = 8500.0, hpHz = 300.0
    grain faMechChainDriveRev,      rate = 1.30, gain = 0.52, grainSec = 0.12, pitchDepth = 0.70, lpHz = 7500.0, hpHz = 180.0
  actuator avPlate, space = msLocalRelative:
    grain faScifiAirlockDoorClose,  rate = 0.78, gain = 0.50, grainSec = 0.20, pitchDepth = 0.60, lpHz = 6000.0, hpHz = 80.0
    grain faMechHydraulicMotorBed,  rate = 0.84, gain = 0.80, grainSec = 0.18, pitchDepth = 0.85, lpHz = 7000.0, hpHz = 90.0
  contact evGo, fromSurface = surfTitanium, toSurface = surfAir:
    layer faMechLatchSlamTight,  rate = 1.10, gain = 0.44, span = 0.09, lpHz = 8000.0
    layer faMechPneumaticBurst1, rate = 0.92, gain = 0.16, span = 0.08, hpHz = 600.0, lpHz = 9000.0
  contact evStop, fromSurface = surfTitanium, toSurface = surfDrySteel:
    roundRobin @[faMechHeavyLockImpact, faMechHydraulicClunk2, faMechHeavyLockImpact, faMechHydraulicClunk1], rate = 0.86, gain = 0.72, span = 0.13, lpHz = 7500.0
    layer faMechHeavyDoorSlam1, rate = 0.86, gain = 0.72, span = 0.14, delay = 0.003, lpHz = 6000.0
    layer faMechLatchSlamTight, rate = 0.94, gain = 0.44, span = 0.10, delay = 0.012, lpHz = 8000.0
    seismic 0.12
  contact evRattle, fromSurface = surfTitanium, toSurface = surfDrySteel:
    roundRobin @[faMechLatchSlamTight, faMechMetalClang2, faMechHydraulicClunk2, faMechMetalClang4], rate = 0.72, gain = 0.34, span = 0.07, hpHz = 200.0, lpHz = 6500.0
  # A panel home against its frame: a door-sized one, and a small one.
  contact evPanel, fromSurface = surfTitanium, toSurface = surfDrySteel:
    layer faMechHeavyDoorSlam1, rate = 0.70, gain = 1.20, span = 0.20, lpHz = 6000.0
    roundRobin @[faMechHeavyLockImpact, faMechHydraulicClunk1, faMechHydraulicClunk2], rate = 0.68, gain = 0.86, span = 0.17, delay = 0.004, lpHz = 7000.0
    roundRobin @[faMechMetalClang2, faMechMetalClang4, faMechMetalClang1], rate = 0.62, gain = 0.34, span = 0.10, delay = 0.006, hpHz = 220.0, lpHz = 6500.0
    layer faMechLatchSlamTight, rate = 0.84, gain = 0.60, span = 0.12, delay = 0.020, lpHz = 8000.0
    seismic 0.26
  contact evPin, fromSurface = surfTitanium, toSurface = surfTitanium:
    roundRobin @[faMechLatchSlamTight, faMechHeavyLockImpact, faMechRatchetWrench2], rate = 1.02, gain = 0.56, span = 0.08, lpHz = 9000.0, hpHz = 120.0
