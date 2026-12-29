## Airbus H145 Alpine Rescue Helicopter Landing — 5-Bus Physical & Real-Foley Stem Renderer (48 kHz Stereo Nim)
##
## Renders 5 isolated 48 kHz stereo float32 stems (6.000 s, 288,000 samples, 144 frames @ 24 fps)
## into `build/alpine_helipad/heli_stems/` for studio mastering by `heli_mix.py`:
##   1. `bus1_alpine_wind.f32`       — High-altitude mountain wind & rotor-downwash buffeting (`downwashPower(t)`)
##   2. `bus2_main_rotor.f32`        — 5-blade H145 main rotor (~385 RPM = 32.1 Hz BPF) hybrid real-foley BVI slap,
##                                     aerodynamic thump, 3D Doppler (`renderRetardedPass`), IGE cushion & collective-down whirr
##   3. `bus3_turbines_fenestron.f32`— Twin Arriel 2E turboshaft spool wash + signature Fenestron shrouded tail-fan hum
##                                     (520-780 Hz yaw-trim modulated) routed through matched 3D Doppler
##   4. `bus4_skid_touchdown.f32`    — Rear-heel first tubular-steel skid touchdown (`t = 3.35 s`) & front-skid
##                                     rock-down with subtle cross-tube flex settle (`t = 3.62 s`)
##   5. `bus5_marshall_echo.f32`     — Foreground pit crew marshall concrete-grit shifts (`t = 2.40, 3.80 s`),
##                                     alpine valley ridge slapback (`170 ms` & `340 ms` on rotor BVI + touchdown),
##                                     and crisp VHF-bandpassed helmet radio squelch/chirp (`t = 4.65 s`)

import std/[json, math, os, strutils, tables]
import ../../cg/universal_engine_acoustics_nim/src/engine_acoustics_lib as ea
import ../../cg/universal_foley_sampler_nim/src/foley_sampler_lib as fs
import ../../cg/universal_transform_acoustics_nim/src/transform_acoustics_lib as ta

const
  SampleRate* = 48000
  DurationSec* = 6.0
  TotalSamples* = int(round(DurationSec * float64(SampleRate)))
  TwoPi = 2.0 * PI

  # 3.5-ton Airbus H145 tubular steel skid & airframe acoustics (much lighter than 12-ton armored mech!)
  HeliAirframeSpec = ta.MechSpec(
    name: "AirbusH145Airframe3p5Ton",
    massScale: 0.92,
    metalBrightness: 0.78,
    servoBaseHz: 240.0,
    servoGain: 0.16,
    ratchetPitchScale: 0.92,
    ratchetGain: 0.12,
    plateGain: 0.44,
    scrapeGain: 0.48,
    pneumaticGain: 0.18,
    subWeight: 0.46,
    morphGain: 0.20,
    roomWet: 0.0,
    roomDecay: 0.26
  )

static:
  doAssert ta.validateMechSpec(HeliAirframeSpec)

# ---------------------------------------------------------------------------
# 1. Twin Arriel 2E Turboshaft & Main Gearbox Acoustic Core (`defineEngine`)
# ---------------------------------------------------------------------------

ea.defineEngine Arriel2ETurboshaft:
  cylinders = 6
  banks = 2
  vAngleDeg = 60.0
  firingOrder = @[1, 4, 2, 5, 3, 6]
  primaryLengthsM = @[0.44, 0.46, 0.45, 0.47, 0.45, 0.46]
  collectorLengthM = 1.12
  exhaustSoundSpeedMs = 590.0
  collectorReflection = 0.28
  collectorDampHz = 2800.0
  waveSteepenDrive = 1.18
  exhaustHighpassHz = 65.0
  bankBalanceL = 1.00
  bankBalanceR = 0.98
  bankDelayMs = 0.16
  intakeFreq1Hz = 640.0
  intakeFreq2Hz = 1920.0
  intakeLevel = 0.42
  turbulenceLevel = 0.88
  gearboxWhineLevel = 0.026
  gearboxToothFactor = 18.0
  overrunPopLevel = 0.0
  shiftBarkLevel = 0.0
  engineBrakeRasp = 0.04
  cycleDispersion = 0.24
  blowdownWidthDeg = 78.0
  idleRpm = 2400.0
  redlineRpm = 6200.0
  upshiftCutMs = 10.0
  gearRatios = @[1.00]
  # Smooth turbine exhaust breath + main transmission gearbox midrange (zero harsh resonance)
  formant(145.0,  0.85, 3.6)
  formant(420.0,  1.05, 2.8)
  formant(660.0,  1.15, 2.4)
  formant(1580.0, 1.25, 1.8)
  formant(2350.0, 1.30, 1.2)

# ---------------------------------------------------------------------------
# 2. Compile-Time Catalog-Bound Acoustic Rig (`HeliLandingRig`)
# ---------------------------------------------------------------------------

fs.bindFoleyCatalog(StudioAtom, staticRead("../../departments/sound-design/foley_lib/catalog.json"))

fs.defineAcousticRig HeliLandingRig, StudioAtom:
  environment:
    ground = surfDryConcrete
    roomWet = 0.0
    roomDecay = 0.28
    roomDampHz = 4200.0
    rangeRefM = 6.2
    rangeOffsetM = 3.2
    cutFadeMs = 6.0
    duckActuatorsDb = 0.0
    duckAmbienceDb = 0.0
    slapbackDelayMs = 0.0
    slapbackWet = 0.0
    distanceWetScale = 0.0

  # Rear-heel tubular steel skid & bear-paw touchdown (3.5-ton aircraft weight, NOT a 12-ton crash)
  contact evSkidRearTouch, fromSurface = surfDrySteel, toSurface = surfDryConcrete:
    roundRobin @[faMechMetalClang1, faMechMetalClang2, faMechMetalClang4], rate = 0.82, gain = 0.62, span = 0.24, lpHz = 1380.0, hpHz = 90.0
    layer faOutdoorsGravelStepCrisp, rate = 0.78, gain = 0.74, span = 0.26, delay = 0.005, hpHz = 210.0, lpHz = 5200.0
    layer faMechHydraulicClunk1,     rate = 0.72, gain = 0.68, span = 0.22, delay = 0.002, lpHz = 1480.0, hpHz = 52.0
    layer faMechHeavyDoorSlam1,      rate = 0.64, gain = 0.52, span = 0.24, delay = 0.000, lpHz = 860.0,  hpHz = 38.0
    layer faCafeClothBrushSoft,      rate = 0.62, gain = 0.28, span = 0.20, delay = 0.012, hpHz = 280.0, lpHz = 3600.0
    seismic 0.24

  # Front skid rock-down onto concrete deck with lighter secondary bite
  contact evSkidFrontSettle, fromSurface = surfDrySteel, toSurface = surfDryConcrete:
    roundRobin @[faMechMetalClang3, faMechMetalClang1], rate = 0.90, gain = 0.46, span = 0.20, lpHz = 1520.0, hpHz = 110.0
    layer faOutdoorsGravelStepCrisp, rate = 0.92, gain = 0.56, span = 0.22, delay = 0.004, hpHz = 240.0, lpHz = 5400.0
    layer faMechHydraulicClunk2,     rate = 0.84, gain = 0.54, span = 0.18, delay = 0.002, lpHz = 1650.0, hpHz = 60.0
    layer faMechHandleCreakClick1,   rate = 0.72, gain = 0.44, span = 0.22, delay = 0.014, lpHz = 1750.0, hpHz = 160.0
    seismic 0.14

  # Tubular steel crosstube flex & airframe weight settle creak
  contact evSkidFlexCreak, fromSurface = surfDrySteel, toSurface = surfDrySteel:
    roundRobin @[faMechHandleCreakClick1, faMechHandleCreakClick2], rate = 0.68, gain = 0.54, span = 0.26, lpHz = 1680.0, hpHz = 150.0
    roundRobin @[faCafeChairCreak1, faCafeChairCreak2],             rate = 0.74, gain = 0.42, span = 0.28, delay = 0.018, lpHz = 1450.0, hpHz = 180.0

  # Foreground pit crew marshall boots shifting on concrete grit
  contact evMarshallShift, fromSurface = surfGravel, toSurface = surfDryConcrete:
    layer faOutdoorsGravelStepCrisp, rate = 0.96, gain = 0.90, span = 0.24, hpHz = 230.0, lpHz = 6400.0
    layer faOutdoorsWoodStepDry,     rate = 0.58, gain = 0.50, span = 0.14, delay = 0.002, hpHz = 70.0, lpHz = 840.0
    layer faCafeClothRustleSwish,    rate = 0.88, gain = 0.36, span = 0.18, delay = 0.008, hpHz = 340.0, lpHz = 4600.0

# ---------------------------------------------------------------------------
# 3. Exact 6.000 s Airbus H145 Flight Kinematics & Aerodynamic Envelopes
# ---------------------------------------------------------------------------

func clamp01(x: float64): float64 {.inline.} =
  clamp(x, 0.0, 1.0)

func smoothstep(a, b, x: float64): float64 {.inline.} =
  if b <= a: return (if x >= a: 1.0 else: 0.0)
  let t = clamp01((x - a) / (b - a))
  t * t * (3.0 - 2.0 * t)

func heliPosAt(tSec: float64): tuple[x, y, z: float64] =
  ## Exact glide path from (-11.5, 4.4, -8.5) at t = 0.0 s to (0.0, 0.0, 0.0) at t = 3.35 s,
  ## with smooth aerodynamic flare deceleration (1.30-2.40 s) and hover-to-IGE settle (2.40-3.35 s).
  if tSec <= 0.0:
    return (-11.5, 4.4, -8.5)
  if tSec >= 3.35:
    return (0.0, 0.0, 0.0)

  # Horizontal glide progress: fast approach -> heavy deceleration through +13.5 deg flare -> hover center
  let horizProg =
    if tSec < 1.30:
      0.56 * (tSec / 1.30)
    elif tSec < 2.40:
      let u = (tSec - 1.30) / 1.10
      # Decelerating flare curve (derivative smoothly matches 0.56/1.30 = 0.431 at u=0 and eases to ~0.04 at u=1)
      0.56 + 0.40 * (1.0 - pow(1.0 - u, 2.25))
    else:
      let u = (tSec - 2.40) / 0.95
      0.96 + 0.04 * smoothstep(0.0, 1.0, u)

  # Altitude descent: steady glide (4.4 -> 2.35 m), flare hold/slow descent (2.35 -> 1.02 m), IGE settle (1.02 -> 0.0 m)
  let y =
    if tSec < 1.30:
      let u = tSec / 1.30
      4.4 - 2.05 * u
    elif tSec < 2.40:
      let u = (tSec - 1.30) / 1.10
      2.35 - 1.33 * smoothstep(0.0, 1.0, u)
    else:
      let u = (tSec - 2.40) / 0.95
      1.02 * pow(1.0 - u, 1.38)

  (x: -11.5 * (1.0 - horizProg), y: y, z: -8.5 * (1.0 - horizProg))

func downwashPower*(tSec: float64): float64 =
  ## Normalized rotor downwash hitting the alpine helipad & windsock:
  ##   0.0-1.5 s: crisp cold mountain wind (low pad downwash)
  ##   1.8-3.8 s: swirling turbulent downwash whipping pad & windsock
  ##   3.9-6.0 s: collective drops -> downwash settles cleanly
  let rise = smoothstep(1.25, 2.25, tSec)
  let igeBoost = 0.24 * smoothstep(2.25, 3.15, tSec) * (1.0 - smoothstep(3.55, 4.30, tSec))
  let settle = 1.0 - 0.80 * smoothstep(3.82, 5.25, tSec)
  clamp(0.06 + (0.86 * rise + igeBoost) * settle, 0.05, 1.08)

func bviFlareIntensity(tSec: float64): float64 =
  ## Blade-Vortex Interaction (BVI) aerodynamic slap intensity peaking during the +13.5 deg flare (1.3-2.4 s).
  let approachBase = 0.34 * (1.0 - smoothstep(1.15, 1.45, tSec))
  let flarePeak = 1.00 * smoothstep(1.18, 1.56, tSec) * (1.0 - smoothstep(2.18, 2.68, tSec))
  let hoverResidual = 0.28 * smoothstep(2.15, 2.55, tSec) * (1.0 - smoothstep(3.38, 4.05, tSec))
  let idleResidual = 0.05 * smoothstep(3.80, 4.40, tSec)
  clamp(approachBase + flarePeak + hoverResidual + idleResidual, 0.04, 1.05)

func collectiveLoad(tSec: float64): float64 =
  ## Aerodynamic main-rotor blade pitch / thrust load:
  ## High during approach, flare & IGE hover; smoothly unloads as collective drops at 3.85-6.00 s.
  let approach = 0.72
  let flareLift = 0.26 * smoothstep(1.25, 1.75, tSec) * (1.0 - smoothstep(2.30, 2.75, tSec))
  let hoverCushion = 0.20 * smoothstep(2.35, 3.05, tSec) * (1.0 - smoothstep(3.35, 3.85, tSec))
  let unload = 1.0 - 0.68 * smoothstep(3.85, 5.15, tSec)
  clamp((approach + flareLift + hoverCushion) * unload, 0.22, 1.05)

func mainRotorBpfHz(tSec: float64): float64 =
  ## H145 5-blade main rotor: ~385 RPM = 32.08 Hz governed BPF, relaxing subtly to ~368 RPM (30.67 Hz)
  ## as collective drops into flight-idle trim (3.85-6.00 s).
  let flareTransient = 0.45 * smoothstep(1.30, 1.75, tSec) * (1.0 - smoothstep(2.10, 2.65, tSec))
  let idleDrop = 1.42 * smoothstep(3.85, 5.45, tSec)
  32.08 + flareTransient - idleDrop

func fenestronYawLoad(tSec: float64): float64 =
  ## Anti-torque tail-fan load + pilot yaw trim modulation aligning over the helipad H-circle.
  let base = collectiveLoad(tSec)
  let trim1 = 0.14 * sin(TwoPi * 0.85 * (tSec - 1.90)) * smoothstep(1.75, 2.25, tSec) * (1.0 - smoothstep(3.30, 3.70, tSec))
  let trim2 = 0.09 * sin(TwoPi * 1.45 * (tSec - 2.40)) * smoothstep(2.30, 2.70, tSec) * (1.0 - smoothstep(3.35, 3.65, tSec))
  clamp(base + trim1 + trim2, 0.20, 1.12)

func buildGlideRetardedTrack(nSamples: int, sr: float64): seq[ea.RetardedPassSample] =
  ## Builds smooth 3D listener distance & stereo pan track along (-11.5, 4.4, -8.5) -> (0, 0, 0)
  ## relative to foreground helipad camera/marshall mic at (2.1, 1.55, 6.0).
  const Steps = 160
  let dur = float64(nSamples) / sr
  result = newSeqOfCap[ea.RetardedPassSample](Steps + 1)
  for k in 0 .. Steps:
    let t = dur * float64(k) / float64(Steps)
    let p = heliPosAt(t)
    let dx = p.x - 2.1
    let dy = p.y - 1.55
    let dz = p.z - 6.0
    let distM = sqrt(dx * dx + dy * dy + dz * dz)
    # Pan glides from left-valley approach (-0.64) smoothly into dead-center H-pad touchdown (0.00)
    let pan = clamp(p.x / 17.5, -0.66, 0.0)
    result.add (timeSec: t, distanceM: distM, pan: pan)

# ---------------------------------------------------------------------------
# 4. Shared Helpers: Bank Loader, Stereo Buffer Ops, Envelope & Stem I/O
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

proc addImpactSynced(arr: var JsonNode, id: HeliLandingRigContact,
                     screenSec, impulse, pan, distM: float64) =
  ## Compensates for `renderAcousticRigStage`'s `d / 343.0` air propagation delay
  ## so transients land on the exact frame timestamp.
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
  let p = pos - usable * floor(pos / usable)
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
# Bus 1: High-Altitude Alpine Wind & Rotor-Downwash Buffeting (0.00 - 6.00 s)
# ---------------------------------------------------------------------------

proc renderBus1AlpineWind(bank: fs.FoleyBank): fs.StereoPcm =
  ## Real recorded foley wind & turbulent downwash beds dynamically driven by `downwashPower(t)`:
  ##   0.0-1.5 s: crisp cold mountain wind across exposed helipad
  ##   1.8-3.8 s: swirling turbulent downwash whipping pad concrete & windsock
  ##   3.9-6.0 s: collective drops -> downwash subsides back to crisp alpine breeze
  result = newStereo()
  let sr = float64(SampleRate)

  let rainAtom  = bank.atoms[resolveAtomKey(StudioAtom, faOutdoorsWoodsRainBed)]
  let steamAtom = bank.atoms[resolveAtomKey(StudioAtom, faCafeEspressoSteamBed)]
  let lowAtom   = bank.atoms[resolveAtomKey(StudioAtom, faOutdoorsThunderRumbleBed)]
  let clothAtom = bank.atoms[resolveAtomKey(StudioAtom, faCafeClothRustleSwish)]
  let brushAtom = bank.atoms[resolveAtomKey(StudioAtom, faCafeClothBrushSoft)]
  let wireAtom  = bank.atoms[resolveAtomKey(StudioAtom, faScifiBowedMetalDrone1)]

  var windBpL1 = fs.makeBiquad(fs.bmBandpass, 520.0, 1.15, sr)
  var windBpR1 = fs.makeBiquad(fs.bmBandpass, 590.0, 1.15, sr)
  var windBpL2 = fs.makeBiquad(fs.bmBandpass, 1580.0, 1.45, sr)
  var windBpR2 = fs.makeBiquad(fs.bmBandpass, 1790.0, 1.45, sr)
  var washBpL  = fs.makeBiquad(fs.bmBandpass, 360.0, 0.85, sr)
  var washBpR  = fs.makeBiquad(fs.bmBandpass, 415.0, 0.85, sr)
  var lowLpL   = fs.makeBiquad(fs.bmLowpass, 195.0, 0.80, sr)
  var lowLpR   = fs.makeBiquad(fs.bmLowpass, 180.0, 0.80, sr)
  var wireBpL  = fs.makeBiquad(fs.bmBandpass, 790.0, 3.6, sr)
  var wireBpR  = fs.makeBiquad(fs.bmBandpass, 920.0, 3.8, sr)
  var hpL = fs.makeBiquad(fs.bmHighpass, 34.0, 0.707, sr)
  var hpR = fs.makeBiquad(fs.bmHighpass, 34.0, 0.707, sr)

  let gRainLen  = int(1.05 * sr)
  let gSteamLen = int(0.82 * sr)
  let gLowLen   = int(1.25 * sr)
  let gSockLen  = int(0.46 * sr)
  let gWireLen  = int(1.18 * sr)

  var pRainL  = [0.0, float64(rainAtom.samples.len) * 0.47]
  var pRainR  = [float64(rainAtom.samples.len) * 0.26, float64(rainAtom.samples.len) * 0.73]
  var pSteamL = [0.0, float64(steamAtom.samples.len) * 0.43]
  var pSteamR = [float64(steamAtom.samples.len) * 0.21, float64(steamAtom.samples.len) * 0.68]
  var pLowL   = [0.0, float64(lowAtom.samples.len) * 0.45]
  var pLowR   = [float64(lowAtom.samples.len) * 0.23, float64(lowAtom.samples.len) * 0.70]
  var pSockL  = [0.0, float64(clothAtom.samples.len) * 0.50]
  var pSockR  = [float64(brushAtom.samples.len) * 0.30, float64(brushAtom.samples.len) * 0.75]
  var pWire   = [0.0, float64(wireAtom.samples.len) * 0.48]

  for i in 0 ..< TotalSamples:
    let t = float64(i) / sr
    let dw = downwashPower(t)

    # Organic high-altitude ridge gusts + chaotic swirling downwash vortex eddies
    let gustL = clamp(0.55 + 0.24 * sin(TwoPi * (0.27 * t + 0.11)) +
                      0.14 * sin(TwoPi * (0.68 * t + 0.34)) +
                      0.09 * sin(TwoPi * (1.42 * t + 0.17)), 0.22, 1.08)
    let gustR = clamp(0.55 + 0.24 * sin(TwoPi * (0.27 * t - 0.07)) +
                      0.14 * sin(TwoPi * (0.68 * t + 0.16)) +
                      0.09 * sin(TwoPi * (1.35 * t + 0.53)), 0.22, 1.08)

    # Rotor-downwash turbulent swirl (6.4 Hz 1/rev vortex + asynchronous turbulent gusts)
    let swirlL = 0.76 + 0.16 * sin(TwoPi * (6.42 * t + 0.25)) + 0.12 * sin(TwoPi * (2.85 * t + 0.4))
    let swirlR = 0.76 + 0.16 * sin(TwoPi * (6.42 * t + 1.85)) + 0.12 * sin(TwoPi * (3.12 * t - 0.2))

    if (i and 31) == 0:
      windBpL1.updateBiquadCoeffs(fs.bmBandpass, 380.0 + 520.0 * gustL + 240.0 * dw, 1.15, sr)
      windBpR1.updateBiquadCoeffs(fs.bmBandpass, 420.0 + 540.0 * gustR + 260.0 * dw, 1.15, sr)
      windBpL2.updateBiquadCoeffs(fs.bmBandpass, 1180.0 + 1350.0 * gustL + 580.0 * dw, 1.40, sr)
      windBpR2.updateBiquadCoeffs(fs.bmBandpass, 1320.0 + 1420.0 * gustR + 620.0 * dw, 1.40, sr)
      washBpL.updateBiquadCoeffs(fs.bmBandpass, 240.0 + 340.0 * dw * swirlL, 0.85, sr)
      washBpR.updateBiquadCoeffs(fs.bmBandpass, 275.0 + 360.0 * dw * swirlR, 0.85, sr)
      wireBpL.updateBiquadCoeffs(fs.bmBandpass, 660.0 + 260.0 * gustL, 3.6, sr)
      wireBpR.updateBiquadCoeffs(fs.bmBandpass, 820.0 + 290.0 * gustR, 3.8, sr)

    var rainL, rainR, steamL, steamR, lowL, lowR, sockL, sockR, wireSig = 0.0
    let steamRateL = 0.56 + 0.14 * gustL + 0.28 * dw
    let steamRateR = 0.59 + 0.14 * gustR + 0.28 * dw
    let rainRateL  = 0.66 + 0.12 * gustL + 0.22 * dw
    let rainRateR  = 0.69 + 0.12 * gustR + 0.22 * dw

    for v in 0 .. 1:
      let uR = float64((i + v * (gRainLen div 2)) mod gRainLen) / float64(gRainLen)
      let wR = 0.5 * (1.0 - cos(TwoPi * uR))
      rainL += sampleAtomLoop(rainAtom, pRainL[v]) * wR
      rainR += sampleAtomLoop(rainAtom, pRainR[v]) * wR
      pRainL[v] += rainRateL
      pRainR[v] += rainRateR

      let uS = float64((i + v * (gSteamLen div 2)) mod gSteamLen) / float64(gSteamLen)
      let wS = 0.5 * (1.0 - cos(TwoPi * uS))
      steamL += sampleAtomLoop(steamAtom, pSteamL[v]) * wS
      steamR += sampleAtomLoop(steamAtom, pSteamR[v]) * wS
      pSteamL[v] += steamRateL
      pSteamR[v] += steamRateR

      let uL = float64((i + v * (gLowLen div 2)) mod gLowLen) / float64(gLowLen)
      let wL = 0.5 * (1.0 - cos(TwoPi * uL))
      lowL += sampleAtomLoop(lowAtom, pLowL[v]) * wL
      lowR += sampleAtomLoop(lowAtom, pLowR[v]) * wL
      pLowL[v] += 0.64 + 0.18 * dw
      pLowR[v] += 0.67 + 0.18 * dw

      let uK = float64((i + v * (gSockLen div 2)) mod gSockLen) / float64(gSockLen)
      let wK = 0.5 * (1.0 - cos(TwoPi * uK))
      sockL += sampleAtomLoop(clothAtom, pSockL[v]) * wK
      sockR += sampleAtomLoop(brushAtom, pSockR[v]) * wK
      pSockL[v] += 0.78 + 0.44 * dw
      pSockR[v] += 0.72 + 0.40 * dw

      let uW = float64((i + v * (gWireLen div 2)) mod gWireLen) / float64(gWireLen)
      let wW = 0.5 * (1.0 - cos(TwoPi * uW))
      wireSig += sampleAtomLoop(wireAtom, pWire[v]) * wW
      pWire[v] += 0.74 + 0.08 * gustL

    # Cold alpine wind base (always present, exposed & crisp 0.0-1.5 s and 4.2-6.0 s)
    let mountainAirL = windBpL1.tick(steamL * 0.55 + rainL * 0.45) * (0.26 * gustL) +
                       windBpL2.tick(rainL * 0.55 + steamL * 0.45) * (0.18 * gustL * gustL)
    let mountainAirR = windBpR1.tick(steamR * 0.55 + rainR * 0.45) * (0.26 * gustR) +
                       windBpR2.tick(rainR * 0.55 + steamR * 0.45) * (0.18 * gustR * gustR)

    # Turbulent rotor downwash whipping pad concrete & windsock (peaking 1.8-3.8 s)
    let washSubL  = lowLpL.tick(lowL) * (0.18 + 0.56 * dw * swirlL)
    let washSubR  = lowLpR.tick(lowR) * (0.18 + 0.56 * dw * swirlR)
    let washMidL  = washBpL.tick(steamL * 0.62 + rainL * 0.38) * (0.52 * dw * swirlL)
    let washMidR  = washBpR.tick(steamR * 0.62 + rainR * 0.38) * (0.52 * dw * swirlR)
    let sockWhipL = sockL * (0.22 * dw * dw * swirlL)
    let sockWhipR = sockR * (0.22 * dw * dw * swirlR)

    # Subtle high-altitude railing/cable wind whisper
    let cableL = wireBpL.tick(wireSig) * (0.045 * gustL * gustL)
    let cableR = wireBpR.tick(wireSig) * (0.042 * gustR * gustR)

    # Crisp exposed alpine breeze returning cleanly after collective drops (4.6-6.0 s)
    let tailBreeze = 1.0 + 0.24 * smoothstep(4.50, 5.45, t)

    result.left[i]  = hpL.tick((mountainAirL * tailBreeze + washSubL + washMidL + sockWhipL + cableL)) * 1.55
    result.right[i] = hpR.tick((mountainAirR * tailBreeze + washSubR + washMidR + sockWhipR + cableR)) * 1.55

  # Add a few discrete windsock canvas flutter snaps on left-edge pole during peak downwash (2.0-3.5 s)
  for k, tSnap in [2.04, 2.38, 2.74, 3.08, 3.44]:
    let rate = 0.88 + 0.08 * float64(k mod 3)
    fs.triggerAtom(result, clothAtom, tSnap, rate = rate, pan = -0.58, gain = 0.26,
                   lpHz = 3600.0, hpHz = 260.0, sliceStartSec = 0.03 * float64(k mod 4),
                   sliceDurSec = 0.16, fadeInMs = 8.0, fadeOutMs = 45.0)

  fs.applyExteriorSlapback(result, delayMs = 170.0, wet = 0.09, dampHz = 2100.0)
  fs.applyAcousticSpace(result, wet = 0.12, decay = 0.38, dampHz = 3400.0)
  fs.applyEdgeFades(result, 24.0, 140.0)

# ---------------------------------------------------------------------------
# Bus 2: 5-Blade Main Rotor BVI Slap & Aerodynamic Thump (0.00 - 6.00 s)
# ---------------------------------------------------------------------------

proc renderBus2MainRotor(bank: fs.FoleyBank,
                         bviEchoTapOut: var seq[float64]): fs.StereoPcm =
  ## Authentic Airbus H145 5-blade main rotor (~385 RPM = 32.1 Hz BPF):
  ## - Hybrid real-foley per-blade aerodynamic BVI slap transients (NEVER square-wave buzz!)
  ## - Continuous broadband blade-tip aerodynamic air slice modulated at exact 5-blade phase
  ## - Turbulence-coupled aerodynamic lift thickness thump (32.1 / 64.2 / 96.3 Hz)
  ## - Physical 3D Doppler propagation along (-11.5, 4.4, -8.5) -> (0, 0, 0) via `renderRetardedPass`
  ## - Deep In-Ground-Effect (IGE) bass cushion (2.5-3.4 s) + smooth collective-down unloading (3.85-6.0 s)
  result = newStereo()
  let sr = float64(SampleRate)

  let clothSwish = bank.atoms[resolveAtomKey(StudioAtom, faCafeClothRustleSwish)]
  let clothBrush = bank.atoms[resolveAtomKey(StudioAtom, faCafeClothBrushSoft)]
  let pneu1      = bank.atoms[resolveAtomKey(StudioAtom, faMechPneumaticBurst1)]
  let pneu2      = bank.atoms[resolveAtomKey(StudioAtom, faMechPneumaticBurst2)]
  let pneu3      = bank.atoms[resolveAtomKey(StudioAtom, faMechPneumaticBurst3)]
  let woodStep   = bank.atoms[resolveAtomKey(StudioAtom, faOutdoorsWoodStepDry)]
  let slamAtom   = bank.atoms[resolveAtomKey(StudioAtom, faMechHeavyDoorSlam1)]
  let steamAtom  = bank.atoms[resolveAtomKey(StudioAtom, faCafeEspressoSteamBed)]
  let rainAtom   = bank.atoms[resolveAtomKey(StudioAtom, faOutdoorsWoodsRainBed)]
  let lowAtom    = bank.atoms[resolveAtomKey(StudioAtom, faOutdoorsThunderRumbleBed)]
  let motorAtom  = bank.atoms[resolveAtomKey(StudioAtom, faMechCompressorMotorBed)]

  # 1) Generate exact 5-blade passage timestamps over 6.000 s by integrating mainRotorBpfHz(t)
  var bladeMonoBuf = fs.StereoPcm(
    sampleRate: SampleRate,
    left: newSeq[float64](TotalSamples),
    right: newSeq[float64](TotalSamples)
  )
  var bladePhase = 0.0
  var bladeIdx = 0
  var rng = 0x5B1ADE45'u64

  # Track per-sample blade phase for continuous broadband air slice & thickness thump
  var phaseSeq = newSeq[float64](TotalSamples)
  for i in 0 ..< TotalSamples:
    let t = float64(i) / sr
    let bpf = mainRotorBpfHz(t)
    let prevFloor = int(floor(bladePhase))
    bladePhase += bpf / sr
    phaseSeq[i] = bladePhase
    let curFloor = int(floor(bladePhase))
    if curFloor > prevFloor:
      # Trigger organic real-foley BVI aerodynamic blade slap at exact blade passage!
      rng = rng xor (rng shl 13)
      rng = rng xor (rng shr 7)
      rng = rng xor (rng shl 17)
      let uRand = float64(rng and 0xFFFF'u64) / 65535.0

      let bvi = bviFlareIntensity(t)
      let load = collectiveLoad(t)
      # Subtle 1/rev rotor tracking asymmetry across the 5 blades (gives authentic helicopter cadence!)
      let bladeTrack = 0.90 + 0.14 * sin(TwoPi * float64(bladeIdx mod 5) / 5.0 + 0.4)
      let jitterRate = 0.96 + 0.08 * uRand

      # (a) Aerodynamic BVI vortex-pop transient (peaks intensely during +13.5 deg flare 1.3-2.4 s!)
      let slapGain = (0.14 + 0.88 * bvi) * (0.42 + 0.58 * load) * bladeTrack
      if slapGain > 0.04:
        # Tight low-mid aerodynamic pop from pitched-down dry wood & door air-thump (100-720 Hz)
        fs.triggerAtom(
          bladeMonoBuf, woodStep, t,
          rate = (0.40 + 0.14 * bvi) * jitterRate,
          pan = 0.0,
          gain = slapGain * 0.58,
          lpHz = 460.0 + 620.0 * bvi,
          hpHz = 75.0,
          sliceStartSec = 0.002,
          sliceDurSec = 0.028 + 0.014 * (1.0 - bvi),
          fadeInMs = 1.4,
          fadeOutMs = 16.0
        )
        # Warm chest-slap body from heavily damped door-air impulse (65-340 Hz)
        fs.triggerAtom(
          bladeMonoBuf, slamAtom, t,
          rate = (0.52 + 0.12 * bvi) * jitterRate,
          pan = 0.0,
          gain = slapGain * (0.34 + 0.46 * bvi),
          lpHz = 280.0 + 340.0 * bvi,
          hpHz = 46.0,
          sliceStartSec = 0.004,
          sliceDurSec = 0.032,
          fadeInMs = 1.6,
          fadeOutMs = 18.0
        )
        # Crisp air-shear slap whip from real cloth swish & pneumatic air bursts (260-2400 Hz)
        let airPick = bladeIdx mod 3
        let pneuAtom = if airPick == 0: pneu1 elif airPick == 1: pneu2 else: pneu3
        fs.triggerAtom(
          bladeMonoBuf, clothSwish, t + 0.002,
          rate = (0.78 + 0.24 * bvi) * jitterRate,
          pan = 0.0,
          gain = (0.18 + 0.52 * bvi) * bladeTrack,
          lpHz = 1150.0 + 1650.0 * bvi,
          hpHz = 220.0,
          sliceStartSec = 0.015 + 0.012 * float64(bladeIdx mod 4),
          sliceDurSec = 0.030,
          fadeInMs = 2.0,
          fadeOutMs = 15.0
        )
        if bvi > 0.22:
          fs.triggerAtom(
            bladeMonoBuf, pneuAtom, t + 0.001,
            rate = (0.64 + 0.18 * bvi) * jitterRate,
            pan = 0.0,
            gain = 0.42 * bvi * bladeTrack,
            lpHz = 1650.0,
            hpHz = 240.0,
            sliceStartSec = 0.010 + 0.010 * float64(bladeIdx mod 3),
            sliceDurSec = 0.026,
            fadeInMs = 1.8,
            fadeOutMs = 14.0
          )

      inc bladeIdx

  # 2) Continuous aerodynamic rotor source (mono before 3D Doppler):
  #    Combines foley BVI slap impulses + blade-pass modulated broadband blade-tip air whirr
  #    + turbulence-coupled 32.1 / 64.2 / 96.3 Hz lift loading thickness wave.
  var srcMono = newSeq[float64](TotalSamples)
  bviEchoTapOut = newSeq[float64](TotalSamples)

  var whooshBp = fs.makeBiquad(fs.bmBandpass, 680.0, 0.85, sr)
  var airHiBp  = fs.makeBiquad(fs.bmBandpass, 1850.0, 1.05, sr)
  var subLp    = fs.makeBiquad(fs.bmLowpass, 138.0, 0.82, sr)
  var bviMidBp = fs.makeBiquad(fs.bmBandpass, 340.0, 0.90, sr)
  var distLp   = fs.makeBiquad(fs.bmLowpass, 950.0, 0.707, sr)
  var outHp    = fs.makeBiquad(fs.bmHighpass, 26.0, 0.707, sr)

  var pSteam = [0.0, float64(steamAtom.samples.len) * 0.46]
  var pRain  = [0.0, float64(rainAtom.samples.len) * 0.51]
  var pBrush = [0.0, float64(clothBrush.samples.len) * 0.44]
  var pLow   = [0.0, float64(lowAtom.samples.len) * 0.49]
  let gLen   = int(0.48 * sr)

  for i in 0 ..< TotalSamples:
    let t = float64(i) / sr
    let phi = TwoPi * phaseSeq[i]
    let revPhi = phi / 5.0
    let bvi = bviFlareIntensity(t)
    let load = collectiveLoad(t)

    # Distance-dependent high-frequency atmospheric absorption (opens from mountain thump to close slap)
    let p = heliPosAt(t)
    let dMic = sqrt(pow(p.x - 2.1, 2.0) + pow(p.y - 1.55, 2.0) + pow(p.z - 6.0, 2.0))
    let airCutHz = clamp(5600.0 - 210.0 * max(0.0, dMic - 6.2), 1050.0, 5600.0)

    if (i and 31) == 0:
      whooshBp.updateBiquadCoeffs(fs.bmBandpass, 420.0 + 460.0 * load + 280.0 * bvi, 0.85, sr)
      airHiBp.updateBiquadCoeffs(fs.bmBandpass, 1450.0 + 950.0 * (0.4 + 0.6 * load), 1.05, sr)
      bviMidBp.updateBiquadCoeffs(fs.bmBandpass, 240.0 + 240.0 * bvi, 0.88, sr)
      distLp.updateBiquadCoeffs(fs.bmLowpass, airCutHz, 0.707, sr)

    var sSteam, sRain, sBrush, sLow = 0.0
    let tipRate = 0.74 + 0.24 * load
    for v in 0 .. 1:
      let uG = float64((i + v * (gLen div 2)) mod gLen) / float64(gLen)
      let wG = 0.5 * (1.0 - cos(TwoPi * uG))
      sSteam += sampleAtomLoop(steamAtom, pSteam[v]) * wG
      sRain  += sampleAtomLoop(rainAtom,  pRain[v])  * wG
      sBrush += sampleAtomLoop(clothBrush, pBrush[v]) * wG
      sLow   += sampleAtomLoop(lowAtom,   pLow[v])   * wG
      pSteam[v] += tipRate
      pRain[v]  += 0.82 + 0.16 * load
      pBrush[v] += 0.90 + 0.20 * load
      pLow[v]   += 0.52 + 0.12 * load

    # Smooth aerodynamic blade-pass envelope: sharp impulsive peak during flare, soft velvety whirr at flat collective!
    let halfCos = 0.5 + 0.5 * cos(phi)
    let pulseSharp = pow(halfCos, 1.8 + 4.8 * bvi)
    let pulseSoft  = 0.42 + 0.58 * pow(halfCos, 1.35)
    let track1Rev  = 0.92 + 0.08 * sin(revPhi)

    # (1) Broadband aerodynamic blade-tip whirr (stays smooth & velvety when collective drops 3.85-6.0 s!)
    let unloadedWhirrBoost = 0.46 + 0.54 * smoothstep(3.75, 4.75, t)
    let tipWhoosh = whooshBp.tick(sSteam * 0.45 + sRain * 0.30 + sBrush * 0.25) *
                    (0.30 + 0.55 * load + 0.34 * unloadedWhirrBoost) * pulseSoft * track1Rev
    let tipAir    = airHiBp.tick(sSteam * 0.55 + sRain * 0.45) *
                    (0.16 + 0.26 * unloadedWhirrBoost + 0.22 * bvi) * (0.55 + 0.45 * pulseSharp)

    # (2) Real-foley BVI impulsive slap waveform + resonant mid-punch
    let foleySlap = 0.5 * (bladeMonoBuf.left[i] + bladeMonoBuf.right[i])
    let slapShaped = foleySlap * (0.72 + 0.65 * bvi) + bviMidBp.tick(foleySlap) * (0.48 * bvi)

    # (3) Turbulence-modulated aerodynamic lift/thickness pressure wave (32.1 Hz + 64.2 Hz + 96.3 Hz)
    #     Coupled with real `thunder_rumble_bed` so low-end breathes organically (never bare sine!)
    let turbMod = 0.72 + 0.38 * clamp(sLow * 1.4, -0.55, 0.55)
    let thicknessWave = (0.54 * sin(phi) +
                         0.36 * sin(2.0 * phi - 0.35) * (0.45 + 0.55 * load) +
                         0.20 * sin(3.0 * phi - 0.65) * (0.25 + 0.75 * bvi)) *
                        turbMod * track1Rev
    let subLoading = (thicknessWave * (0.28 + 0.62 * load + 0.24 * bvi) +
                      subLp.tick(sLow) * (0.58 + 0.62 * load) * pulseSoft) *
                     (0.45 + 0.55 * load)

    let rawRotor = subLoading * 1.12 + slapShaped * 0.96 + tipWhoosh * 0.72 + tipAir * 0.52
    let shaped = outHp.tick(distLp.tick(tanh(rawRotor * 0.82)))
    srcMono[i] = shaped

    # Clean BVI slap + mid-thump tap fed to Bus 5 for realistic 170 ms & 340 ms alpine valley ridge echoes!
    bviEchoTapOut[i] = (slapShaped * 0.85 + tipWhoosh * 0.28) * (0.45 + 0.55 * bvi)

  # 3) Real physical 3D Doppler along (-11.5, 4.4, -8.5) -> (0, 0, 0) via `renderRetardedPass`
  let retTrack = buildGlideRetardedTrack(TotalSamples, sr)
  var dopplerPassed = ea.renderRetardedPass(
    srcMono, SampleRate, retTrack,
    refDistM = 7.4,
    distOffsetM = 3.8,
    micHeightM = 1.55,
    sourceHeightM = 2.65,
    groundReflection = 0.34,
    cutJumpDistM = 4.0,
    cutFadeMs = 6.0
  )
  ea.normalizePeak(dopplerPassed, 0.76)

  # 4) In-Ground-Effect (IGE) Deep Bass Cushion (2.40 - 3.65 s as skids settle over concrete deck)
  var igeLpL = fs.makeBiquad(fs.bmLowpass, 118.0, 0.90, sr)
  var igeLpR = fs.makeBiquad(fs.bmLowpass, 112.0, 0.90, sr)
  var igeHpL = fs.makeBiquad(fs.bmHighpass, 28.0, 0.707, sr)
  var igeHpR = fs.makeBiquad(fs.bmHighpass, 28.0, 0.707, sr)

  var pIgeLowL = [0.0, float64(lowAtom.samples.len) * 0.44]
  var pIgeLowR = [float64(lowAtom.samples.len) * 0.22, float64(lowAtom.samples.len) * 0.69]
  var pIgeMotL = [0.0, float64(motorAtom.samples.len) * 0.48]
  var pIgeMotR = [float64(motorAtom.samples.len) * 0.27, float64(motorAtom.samples.len) * 0.73]
  let gIgeLen  = int(0.54 * sr)

  for i in 0 ..< TotalSamples:
    let t = float64(i) / sr
    let p = heliPosAt(t)
    let load = collectiveLoad(t)
    # IGE acoustic cushion blooms when altitude < 1.35 m and collective is still loaded (2.5 - 3.45 s)
    let groundProx = clamp((1.45 - p.y) / 1.45, 0.0, 1.0)
    let igeEnv = pow(groundProx, 1.45) * smoothstep(2.15, 2.60, t) * (1.0 - 0.88 * smoothstep(3.40, 4.15, t)) * load

    var glL, glR, gmL, gmR = 0.0
    for v in 0 .. 1:
      let uG = float64((i + v * (gIgeLen div 2)) mod gIgeLen) / float64(gIgeLen)
      let wG = 0.5 * (1.0 - cos(TwoPi * uG))
      glL += sampleAtomLoop(lowAtom,   pIgeLowL[v]) * wG
      glR += sampleAtomLoop(lowAtom,   pIgeLowR[v]) * wG
      gmL += sampleAtomLoop(motorAtom, pIgeMotL[v]) * wG
      gmR += sampleAtomLoop(motorAtom, pIgeMotR[v]) * wG
      pIgeLowL[v] += 0.42
      pIgeLowR[v] += 0.44
      pIgeMotL[v] += 0.50
      pIgeMotR[v] += 0.53

    let phi = TwoPi * phaseSeq[i]
    let pulseL = 0.58 + 0.42 * pow(0.5 + 0.5 * cos(phi), 1.6)
    let pulseR = 0.58 + 0.42 * pow(0.5 + 0.5 * cos(phi + 0.22), 1.6)
    let igeL = igeHpL.tick(igeLpL.tick(glL * 0.68 + gmL * 0.48)) * igeEnv * 0.72 * pulseL
    let igeR = igeHpR.tick(igeLpR.tick(glR * 0.68 + gmR * 0.48)) * igeEnv * 0.72 * pulseR

    result.left[i]  = dopplerPassed.left[i] * 0.88 + igeL
    result.right[i] = dopplerPassed.right[i] * 0.88 + igeR

  fs.applyAcousticSpace(result, wet = 0.11, decay = 0.36, dampHz = 2800.0)
  fs.applyEdgeFades(result, 22.0, 140.0)

# ---------------------------------------------------------------------------
# Bus 3: Twin Arriel 2E Turbines & Signature Fenestron Tail-Fan (0.00 - 6.00 s)
# ---------------------------------------------------------------------------

func buildArrielPerformance(): ea.DrivePerformance =
  ## Twin Safran Arriel 2E turboshaft torque & N1 schedule:
  ## High torque through approach, flare & IGE hover -> smooth easing into flight-idle after collective down.
  result = ea.DrivePerformance(name: "h145_twin_arriel_2e_landing")
  result.appendSegment(0.00, 4650.0, 0.74, 0, false, false)
  result.appendSegment(1.30, 4800.0, 0.78, 0, false, false)
  result.appendSegment(1.90, 5200.0, 0.90, 0, false, false)
  result.appendSegment(2.75, 5100.0, 0.86, 0, false, false)
  result.appendSegment(3.35, 4950.0, 0.80, 0, false, false)
  result.appendSegment(3.85, 4700.0, 0.68, 0, false, false)
  result.appendSegment(4.60, 3950.0, 0.40, 0, false, false)
  result.appendSegment(5.40, 3550.0, 0.28, 0, false, false)
  result.appendSegment(6.00, 3450.0, 0.24, 0, false, false)

proc renderBus3TurbinesFenestron(bank: fs.FoleyBank): fs.StereoPcm =
  ## Authentic Airbus H145 propulsion signature:
  ## - Twin Safran Arriel 2E turboshaft N1/N2 spool wash (~1.4-2.6 kHz, softly air-modulated, never shrill!)
  ## - Signature Fenestron shrouded tail-fan smooth tonal wash (~520-780 Hz) modulated by yaw trim!
  ## - Routed through matched 3D Doppler (`renderRetardedPass`) along the exact glide path.
  result = newStereo()
  let sr = float64(SampleRate)

  let perf = buildArrielPerformance()
  let core = ea.synthesizeEngine(Arriel2ETurboshaft, perf, sampleRate = SampleRate, seed = 20260145'u64)

  let steamAtom = bank.atoms[resolveAtomKey(StudioAtom, faCafeEspressoSteamBed)]
  let compAtom  = bank.atoms[resolveAtomKey(StudioAtom, faMechCompressorMotorBed)]
  let hydAtom   = bank.atoms[resolveAtomKey(StudioAtom, faMechHydraulicMotorBed)]
  let startAtom = bank.atoms[resolveAtomKey(StudioAtom, faMechHeavyCompressorStart)]
  let railAtom  = bank.atoms[resolveAtomKey(StudioAtom, faScifiCommuterRailBed)]

  # Multi-band Fenestron asymmetric shrouded-duct formant filters (520-780 Hz distributed tonal wash)
  var fenBp1 = fs.makeBiquad(fs.bmBandpass, 545.0, 3.2, sr)
  var fenBp2 = fs.makeBiquad(fs.bmBandpass, 645.0, 3.0, sr)
  var fenBp3 = fs.makeBiquad(fs.bmBandpass, 755.0, 3.4, sr)
  var fenAir = fs.makeBiquad(fs.bmBandpass, 1120.0, 1.2, sr)

  # Softly-filtered twin Arriel 2E N1/N2 compressor & turbine breath (1.4-2.6 kHz, velvety Q)
  var turbBp1 = fs.makeBiquad(fs.bmBandpass, 1520.0, 2.8, sr)
  var turbBp2 = fs.makeBiquad(fs.bmBandpass, 2180.0, 2.6, sr)
  var jetBp   = fs.makeBiquad(fs.bmBandpass, 460.0, 0.85, sr)
  var outLp   = fs.makeBiquad(fs.bmLowpass, 5200.0, 0.707, sr)
  var outHp   = fs.makeBiquad(fs.bmHighpass, 95.0, 0.707, sr)

  var pSteam = [0.0, float64(steamAtom.samples.len) * 0.44]
  var pComp  = [0.0, float64(compAtom.samples.len) * 0.48]
  var pHyd   = [0.0, float64(hydAtom.samples.len) * 0.42]
  var pStart = [0.0, float64(startAtom.samples.len) * 0.50]
  var pRail  = [0.0, float64(railAtom.samples.len) * 0.46]
  let gLen   = int(0.45 * sr)

  var phN1a, phN1b, phN2, phFen1, phFen2 = 0.0
  var rng = 0xA21E12E'u64
  var srcMono = newSeq[float64](TotalSamples)

  for i in 0 ..< TotalSamples:
    let t = float64(i) / sr
    let load = collectiveLoad(t)
    let yaw = fenestronYawLoad(t)

    # Twin-engine N1 speed ratio (0.72 -> 1.00 during flare/hover -> 0.64 at flight-idle)
    let n1Norm = clamp(0.62 + 0.36 * load, 0.58, 1.04)

    rng = rng xor (rng shl 13)
    rng = rng xor (rng shr 7)
    rng = rng xor (rng shl 17)
    let jit = float64(rng shr 11) * (2.0 / 9007199254740992.0) - 1.0

    var sSteam, sComp, sHyd, sStart, sRail = 0.0
    for v in 0 .. 1:
      let uG = float64((i + v * (gLen div 2)) mod gLen) / float64(gLen)
      let wG = 0.5 * (1.0 - cos(TwoPi * uG))
      sSteam += sampleAtomLoop(steamAtom, pSteam[v]) * wG
      sComp  += sampleAtomLoop(compAtom,  pComp[v])  * wG
      sHyd   += sampleAtomLoop(hydAtom,   pHyd[v])   * wG
      sStart += sampleAtomLoop(startAtom, pStart[v]) * wG
      sRail  += sampleAtomLoop(railAtom,  pRail[v])  * wG
      pSteam[v] += 0.85 + 0.35 * n1Norm
      pComp[v]  += 0.78 + 0.32 * n1Norm
      pHyd[v]   += 0.88 + 0.28 * n1Norm
      pStart[v] += 0.76 + 0.30 * n1Norm
      pRail[v]  += 0.84 + 0.26 * yaw

    # Smoothly track Fenestron shroud formants (520-780 Hz) with yaw trim & torque
    let fenBase = 530.0 + 135.0 * yaw
    let turbF1  = 1420.0 + 460.0 * n1Norm
    let turbF2  = 1960.0 + 580.0 * n1Norm

    if (i and 31) == 0:
      fenBp1.updateBiquadCoeffs(fs.bmBandpass, fenBase, 3.2, sr)
      fenBp2.updateBiquadCoeffs(fs.bmBandpass, fenBase * 1.15, 3.0, sr)
      fenBp3.updateBiquadCoeffs(fs.bmBandpass, clamp(fenBase * 1.32, 520.0, 820.0), 3.2, sr)
      fenAir.updateBiquadCoeffs(fs.bmBandpass, 980.0 + 420.0 * yaw, 1.25, sr)
      turbBp1.updateBiquadCoeffs(fs.bmBandpass, turbF1, 2.8, sr)
      turbBp2.updateBiquadCoeffs(fs.bmBandpass, turbF2, 2.6, sr)
      jetBp.updateBiquadCoeffs(fs.bmBandpass, 360.0 + 260.0 * n1Norm, 0.85, sr)

    # Subtle air-modulated Fenestron shrouded blade-pass texture (asymmetric phase-modulated fan!)
    let jMod = 1.0 + 0.018 * jit
    phFen1 += TwoPi * (fenBase * 1.04) * jMod / sr
    if phFen1 > TwoPi: phFen1 -= TwoPi
    phFen2 += TwoPi * (fenBase * 1.23) * jMod / sr
    if phFen2 > TwoPi: phFen2 -= TwoPi
    let fenExcite = (sSteam * 0.48 + sRail * 0.30 + sComp * 0.22) +
                    (0.11 * sin(phFen1) + 0.08 * sin(phFen2)) * (0.45 + 0.55 * abs(sSteam))
    let fenWash = (fenBp1.tick(fenExcite) * 0.46 +
                   fenBp2.tick(fenExcite) * 0.36 +
                   fenBp3.tick(fenExcite) * 0.24 +
                   fenAir.tick(sSteam * 0.65 + sHyd * 0.35) * 0.22) * (0.42 + 0.72 * yaw)

    # Twin Arriel 2E spool whine: two slightly detuned engines (0.7% twin-spool beat) heavily air-modulated
    phN1a += TwoPi * turbF1 * jMod / sr
    if phN1a > TwoPi: phN1a -= TwoPi
    phN1b += TwoPi * (turbF1 * 1.007) * jMod / sr
    if phN1b > TwoPi: phN1b -= TwoPi
    phN2 += TwoPi * turbF2 * jMod / sr
    if phN2 > TwoPi: phN2 -= TwoPi
    let twinBeat = (0.08 * sin(phN1a) + 0.07 * sin(phN1b) + 0.05 * sin(phN2)) * (0.42 + 0.58 * abs(sSteam + sStart))
    let turbRaw = sSteam * 0.44 + sStart * 0.32 + sHyd * 0.24 + twinBeat
    let turbWhine = (turbBp1.tick(turbRaw) * 0.48 + turbBp2.tick(turbRaw) * 0.34) * (0.36 + 0.52 * n1Norm)

    # Warm turboshaft exhaust jet & main gearbox blend
    let jetWash = jetBp.tick(sSteam * 0.55 + sComp * 0.45) * (0.30 + 0.42 * load)
    let coreIdx = min(i, core.left.len - 1)
    let coreMono = 0.5 * (core.left[coreIdx] + core.right[coreIdx]) * (0.20 + 0.24 * load)

    let rawMix = fenWash * 0.92 + turbWhine * 0.64 + jetWash * 0.44 + coreMono * 0.36
    srcMono[i] = outHp.tick(outLp.tick(tanh(rawMix * 0.85)))

  # Route through identical 3D glide-path Doppler (`renderRetardedPass`)
  let retTrack = buildGlideRetardedTrack(TotalSamples, sr)
  var dopplerPassed = ea.renderRetardedPass(
    srcMono, SampleRate, retTrack,
    refDistM = 7.4,
    distOffsetM = 3.8,
    micHeightM = 1.55,
    sourceHeightM = 2.15,
    groundReflection = 0.28,
    cutJumpDistM = 4.0,
    cutFadeMs = 6.0
  )
  ea.normalizePeak(dopplerPassed, 0.72)

  let nCopy = min(TotalSamples, dopplerPassed.left.len)
  for i in 0 ..< nCopy:
    result.left[i]  = dopplerPassed.left[i]
    result.right[i] = dopplerPassed.right[i]
  fs.applyExteriorSlapback(result, delayMs = 170.0, wet = 0.11, dampHz = 1850.0)
  fs.applyAcousticSpace(result, wet = 0.12, decay = 0.34, dampHz = 3200.0)
  fs.applyEdgeFades(result, 24.0, 140.0)

# ---------------------------------------------------------------------------
# Bus 4: Rear-Heel First Skid Touchdown & Concrete Settle (t = 3.35, 3.62 s)
# ---------------------------------------------------------------------------

proc renderBus4SkidTouchdown(bank: fs.FoleyBank,
                             skidEchoTapOut: var seq[float64]): fs.StereoPcm =
  ## Crisp, tactile 3.5-ton tubular-steel skid-on-concrete touchdown:
  ## - t = 3.350 s: Rear skids / alpine bear-paws kiss concrete first (L rear 3.350 s, R rear 3.366 s)
  ## - t = 3.620 s: Front skids rock down gently onto deck + tubular crosstube flex creak & settle
  var controls = newJObject()
  var impacts = newJArray()

  # Rear-heel bear-paw contact (t = 3.350 s & 16 ms right-skid settle)
  impacts.addImpactSynced(evSkidRearTouch,   3.350, 1.38, -0.10, 6.2)
  impacts.addImpactSynced(evSkidRearTouch,   3.366, 1.04,  0.12, 6.2)
  # Front skid rock-down (t = 3.620 s & 18 ms right-toe settle)
  impacts.addImpactSynced(evSkidFrontSettle, 3.620, 1.12, -0.06, 6.0)
  impacts.addImpactSynced(evSkidFrontSettle, 3.638, 0.84,  0.08, 6.0)
  # Tubular-steel crosstube flex creak & airframe suspension settle
  impacts.addImpactSynced(evSkidFlexCreak,   3.665, 0.92, -0.08, 6.0)
  impacts.addImpactSynced(evSkidFlexCreak,   3.790, 0.62,  0.06, 6.0)

  var rendered = fs.renderAcousticRigStage(
    HeliLandingRig, bank, controls, impacts, TotalSamples, SampleRate,
    customActuators = initTable[string, seq[float64]](),
    strictIds = true, baseSeed = 3350'u64
  )
  result = rendered.pcm

  # Subtle damped tubular-steel resonance via `universal_transform_acoustics_nim`
  var accent = ta.StereoPcm(
    sampleRate: SampleRate,
    left: newSeq[float64](TotalSamples),
    right: newSeq[float64](TotalSamples)
  )
  ta.addModalPlate(accent, HeliAirframeSpec, 3.350, ta.msArmorPanel, -0.10, 0.46, 0.0, 2, 0x3350A1'u64)
  ta.addModalPlate(accent, HeliAirframeSpec, 3.366, ta.msArmorPanel,  0.12, 0.36, 0.0, 2, 0x3350A2'u64)
  ta.addModalPlate(accent, HeliAirframeSpec, 3.620, ta.msArmorPanel, -0.06, 0.34, 0.0, 2, 0x3620A1'u64)
  ta.addSubLock(accent,    HeliAirframeSpec, 3.350, -0.04, 0.56, 0x3350B1'u64)
  ta.addSubLock(accent,    HeliAirframeSpec, 3.620,  0.02, 0.38, 0x3620B1'u64)

  # Tight, authentic 3.5-ton airframe & concrete deck thud (68-120 Hz, damped ~0.11 s — NOT a giant mech explosion!)
  let sr = float64(SampleRate)
  for hit in [(3.350, 0.52, 0.105), (3.620, 0.36, 0.088)]:
    let (tHit, amp, tau) = hit
    let i0 = int(round(tHit * sr))
    let nHit = min(TotalSamples - i0, int(round(0.26 * sr)))
    for k in 0 ..< nHit:
      let dt = float64(k) / sr
      let att = min(1.0, dt / 0.0022)
      let ph1 = TwoPi * (68.0 * dt + 26.0 * 0.020 * (1.0 - exp(-dt / 0.020)))
      let ph2 = TwoPi * (112.0 * dt + 22.0 * 0.015 * (1.0 - exp(-dt / 0.015)))
      let body = (0.68 * sin(ph1) * exp(-dt / tau) +
                  0.36 * sin(ph2) * exp(-dt / (tau * 0.50))) * att * amp
      result.left[i0 + k]  += body
      result.right[i0 + k] += body

  # Short concrete grit slide under bear-paws & front skid shoes (3.35 - 3.74 s)
  let gravelAtom = bank.atoms[resolveAtomKey(StudioAtom, faOutdoorsGravelStepCrisp)]
  let creakAtom  = bank.atoms[resolveAtomKey(StudioAtom, faMechHandleCreakClick2)]
  let clangAtom  = bank.atoms[resolveAtomKey(StudioAtom, faMechMetalClang2)]
  for g in [
    (3.352, 0.82, -0.18, 0.44, 0.02, 0.18),
    (3.374, 0.94,  0.20, 0.36, 0.08, 0.16),
    (3.622, 0.88, -0.12, 0.34, 0.04, 0.16),
    (3.646, 1.02,  0.14, 0.28, 0.11, 0.14)
  ]:
    fs.triggerAtom(result, gravelAtom, g[0], rate = g[1], pan = g[2], gain = g[3],
                   lpHz = 4900.0, hpHz = 240.0, sliceStartSec = g[4], sliceDurSec = g[5],
                   fadeInMs = 2.0, fadeOutMs = 26.0)

  # Heavily low-passed tubular steel kiss accent peaking right on exact rear (3.35 s) & front (3.62 s) contact
  fs.triggerAtom(result, clangAtom, 3.350, rate = 0.76, pan = -0.08, gain = 0.72,
                 lpHz = 1240.0, hpHz = 85.0, sliceStartSec = 0.0, sliceDurSec = 0.18,
                 fadeInMs = 1.2, fadeOutMs = 36.0)
  fs.triggerAtom(result, clangAtom, 3.620, rate = 0.86, pan = 0.06, gain = 0.52,
                 lpHz = 1360.0, hpHz = 105.0, sliceStartSec = 0.0, sliceDurSec = 0.15,
                 fadeInMs = 1.2, fadeOutMs = 30.0)

  # Subtle tubular steel crosstube settle groan as collective starts dropping
  fs.triggerAtom(result, creakAtom, 3.675, rate = 0.64, pan = -0.06, gain = 0.34,
                 lpHz = 1480.0, hpHz = 140.0, sliceStartSec = 0.0, sliceDurSec = 0.24,
                 fadeInMs = 6.0, fadeOutMs = 45.0)

  var lpAccL = fs.makeBiquad(fs.bmLowpass, 1750.0, 0.707, sr)
  var lpAccR = fs.makeBiquad(fs.bmLowpass, 1750.0, 0.707, sr)
  skidEchoTapOut = newSeq[float64](TotalSamples)
  for i in 0 ..< TotalSamples:
    let l = tanh((result.left[i] + lpAccL.tick(accent.left[i]) * 0.65) * 0.82) * 1.12
    let r = tanh((result.right[i] + lpAccR.tick(accent.right[i]) * 0.65) * 0.82) * 1.12
    result.left[i] = l
    result.right[i] = r
    skidEchoTapOut[i] = 0.5 * (l + r)

  fs.applyAcousticSpace(result, wet = 0.10, decay = 0.30, dampHz = 3200.0)
  fs.normalizePeak(result, 0.88)
  fs.applyEdgeFades(result, 12.0, 120.0)

# ---------------------------------------------------------------------------
# Bus 5: Pit Crew Marshall & Alpine Valley Echo (0.00 - 6.00 s)
# ---------------------------------------------------------------------------

proc renderBus5MarshallEcho(bank: fs.FoleyBank,
                            bviEchoTap, skidEchoTap: openArray[float64]): fs.StereoPcm =
  ## - Foreground pit crew marshall concrete-grit footing shifts (`t = 2.40 s` & `t = 3.80 s`)
  ## - Realistic alpine valley ridge slapback (`170 ms` & `340 ms` reflections on rotor BVI & touchdown!)
  ## - Crisp VHF-bandpassed helmet radio squelch / chirp (`t = 4.65 s`)
  var controls = newJObject()
  var impacts = newJArray()

  # Marshall footing shifts synced to end of flare (2.40 s) & post-touchdown settle (3.80 s)
  impacts.addImpactSynced(evMarshallShift, 2.400, 1.18, 0.52, 2.6)
  impacts.addImpactSynced(evMarshallShift, 3.800, 1.12, 0.56, 2.7)

  var rendered = fs.renderAcousticRigStage(
    HeliLandingRig, bank, controls, impacts, TotalSamples, SampleRate,
    customActuators = initTable[string, seq[float64]](),
    strictIds = true, baseSeed = 2400'u64
  )
  result = rendered.pcm

  let gravelAtom = bank.atoms[resolveAtomKey(StudioAtom, faOutdoorsGravelStepCrisp)]
  let clothAtom  = bank.atoms[resolveAtomKey(StudioAtom, faCafeClothBrushSoft)]
  fs.triggerAtom(result, gravelAtom, 2.420, rate = 1.08, pan = 0.54, gain = 0.36,
                 lpHz = 6000.0, hpHz = 380.0, sliceStartSec = 0.08, sliceDurSec = 0.16,
                 fadeInMs = 2.0, fadeOutMs = 24.0)
  fs.triggerAtom(result, gravelAtom, 3.822, rate = 0.92, pan = 0.58, gain = 0.34,
                 lpHz = 5600.0, hpHz = 340.0, sliceStartSec = 0.14, sliceDurSec = 0.18,
                 fadeInMs = 2.0, fadeOutMs = 24.0)
  fs.triggerAtom(result, clothAtom, 4.580, rate = 0.94, pan = 0.48, gain = 0.24,
                 lpHz = 3800.0, hpHz = 280.0, sliceStartSec = 0.04, sliceDurSec = 0.16,
                 fadeInMs = 8.0, fadeOutMs = 28.0)

  # 1) Realistic Alpine Valley Ridge Slapback (170 ms near granite wall & 340 ms far valley wall)
  #    Fed from Bus 2 rotor BVI tap + Bus 4 skid touchdown tap with stereo decorrelation & air damping!
  let sr = float64(SampleRate)
  let d1L = int(round(0.166 * sr)) # ~170 ms L
  let d1R = int(round(0.174 * sr)) # ~170 ms R
  let d2L = int(round(0.334 * sr)) # ~340 ms L
  let d2R = int(round(0.346 * sr)) # ~340 ms R

  var echoLp1L = fs.makeBiquad(fs.bmLowpass, 1650.0, 0.72, sr)
  var echoLp1R = fs.makeBiquad(fs.bmLowpass, 1520.0, 0.72, sr)
  var echoLp2L = fs.makeBiquad(fs.bmLowpass, 980.0,  0.72, sr)
  var echoLp2R = fs.makeBiquad(fs.bmLowpass, 920.0,  0.72, sr)
  var echoHpL  = fs.makeBiquad(fs.bmHighpass, 90.0,  0.707, sr)
  var echoHpR  = fs.makeBiquad(fs.bmHighpass, 90.0,  0.707, sr)

  for i in 0 ..< TotalSamples:
    let t = float64(i) / sr
    # Valley echo is strongest on distant approach + dramatic +13.5 deg BVI flare, then softens cleanly at idle
    let valleyPresence = 0.85 * (1.0 - 0.55 * smoothstep(3.90, 5.20, t))

    let src1L = if i >= d1L: bviEchoTap[i - d1L] * 0.42 + skidEchoTap[i - d1L] * 0.38 else: 0.0
    let src1R = if i >= d1R: bviEchoTap[i - d1R] * 0.40 + skidEchoTap[i - d1R] * 0.36 else: 0.0
    let src2L = if i >= d2L: bviEchoTap[i - d2L] * 0.24 + skidEchoTap[i - d2L] * 0.22 else: 0.0
    let src2R = if i >= d2R: bviEchoTap[i - d2R] * 0.26 + skidEchoTap[i - d2R] * 0.24 else: 0.0

    # Cross-valley stereo reflection image (first wall slightly right, far ridge slightly left)
    let eL = echoHpL.tick(echoLp1L.tick(src1L) * 0.74 + echoLp2L.tick(src2L) * 0.82) * valleyPresence
    let eR = echoHpR.tick(echoLp1R.tick(src1R) * 0.84 + echoLp2R.tick(src2R) * 0.72) * valleyPresence

    result.left[i]  += eL
    result.right[i] += eR

  # 2) Crisp VHF-Bandpassed Helmet Radio Squelch & Chirp (t = 4.65 s)
  var radio = newStereo()
  let switchAtom = bank.atoms[resolveAtomKey(StudioAtom, faScifiConsoleSwitchClick)]
  let bellAtom   = bank.atoms[resolveAtomKey(StudioAtom, faCafeRegisterBellClick)]
  let alarmAtom  = bank.atoms[resolveAtomKey(StudioAtom, faScifiHullWarningAlarm)]
  let airAtom    = bank.atoms[resolveAtomKey(StudioAtom, faCafeEspressoSteamBed)]

  # PTT key-up click (t = 4.650 s)
  fs.triggerAtom(radio, switchAtom, 4.650, rate = 1.36, pan = 0.48, gain = 0.76,
                 lpHz = 3400.0, hpHz = 820.0, sliceStartSec = 0.0, sliceDurSec = 0.028,
                 fadeInMs = 1.0, fadeOutMs = 6.0)
  # Crisp dual-tone aviation VHF roger chirp (4.668 s & 4.732 s)
  fs.triggerAtom(radio, alarmAtom, 4.668, rate = 0.96, pan = 0.48, gain = 0.58,
                 lpHz = 3050.0, hpHz = 880.0, sliceStartSec = 0.08, sliceDurSec = 0.048,
                 fadeInMs = 2.0, fadeOutMs = 10.0)
  fs.triggerAtom(radio, bellAtom, 4.732, rate = 0.76, pan = 0.48, gain = 0.54,
                 lpHz = 3150.0, hpHz = 920.0, sliceStartSec = 0.02, sliceDurSec = 0.056,
                 fadeInMs = 2.0, fadeOutMs = 12.0)
  # Authentic VHF carrier squelch tail ("kshht", 4.795 - 4.895 s)
  fs.triggerAtom(radio, airAtom, 4.795, rate = 1.22, pan = 0.48, gain = 0.66,
                 lpHz = 3350.0, hpHz = 720.0, sliceStartSec = 0.34, sliceDurSec = 0.098,
                 fadeInMs = 2.0, fadeOutMs = 20.0)

  var vhfHpL = fs.makeBiquad(fs.bmHighpass, 660.0, 0.85, sr)
  var vhfHpR = fs.makeBiquad(fs.bmHighpass, 660.0, 0.85, sr)
  var vhfLpL = fs.makeBiquad(fs.bmLowpass, 3150.0, 0.85, sr)
  var vhfLpR = fs.makeBiquad(fs.bmLowpass, 3150.0, 0.85, sr)
  for i in 0 ..< TotalSamples:
    let rl = tanh(vhfLpL.tick(vhfHpL.tick(radio.left[i])) * 3.0) * 1.12
    let rr = tanh(vhfLpR.tick(vhfHpR.tick(radio.right[i])) * 3.0) * 1.12
    result.left[i]  += rl
    result.right[i] += rr

  fs.applyAcousticSpace(result, wet = 0.08, decay = 0.28, dampHz = 4000.0)
  fs.normalizePeak(result, 0.82)
  fs.applyEdgeFades(result, 16.0, 140.0)

# ---------------------------------------------------------------------------
# Main Runner -> `build/alpine_helipad/heli_stems/*.f32` + `stems_manifest.json`
# ---------------------------------------------------------------------------

proc main() =
  let outDir =
    if paramCount() >= 1: paramStr(1)
    else: "build/alpine_helipad/heli_stems"
  createDir(outDir)

  let bank = loadStudioBank()

  var bviEchoTap: seq[float64]
  var skidEchoTap: seq[float64]

  let bus1 = renderBus1AlpineWind(bank)
  let bus2 = renderBus2MainRotor(bank, bviEchoTap)
  let bus3 = renderBus3TurbinesFenestron(bank)
  let bus4 = renderBus4SkidTouchdown(bank, skidEchoTap)
  let bus5 = renderBus5MarshallEcho(bank, bviEchoTap, skidEchoTap)

  let stems = [
    ("bus1_alpine_wind",        bus1),
    ("bus2_main_rotor",         bus2),
    ("bus3_turbines_fenestron", bus3),
    ("bus4_skid_touchdown",     bus4),
    ("bus5_marshall_echo",      bus5)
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
    "scene": "alpine_helipad_h145_landing",
    "aircraft": "Airbus H145 (5-blade main rotor, twin Arriel 2E, Fenestron)",
    "rate": SampleRate,
    "channels": 2,
    "samples": TotalSamples,
    "duration_s": DurationSec,
    "fps": 24,
    "frames": 144,
    "stems": manifestStems,
    "cues": {
      "alpine_wind_downwash": [0.00, 6.00],
      "downwash_peak": [1.80, 3.80],
      "valley_approach": [0.00, 1.30],
      "bvi_flare_13p5_deg": [1.30, 2.40],
      "ground_effect_cushion": [2.50, 3.40],
      "skid_rear_touchdown": 3.35,
      "skid_front_settle": 3.62,
      "collective_down_unload": [3.85, 6.00],
      "marshall_shifts": [2.40, 3.80],
      "alpine_ridge_slapback_ms": [170, 340],
      "helmet_vhf_chirp": 4.65
    }
  }
  writeFile(outDir / "stems_manifest.json", pretty(manifest))
  echo "Airbus H145 5-bus stems ready in ", outDir, " (", TotalSamples, " samples @ ", SampleRate, " Hz)"

when isMainModule:
  main()
