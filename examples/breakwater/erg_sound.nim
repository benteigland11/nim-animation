## Dry Arrakis desert contact variant of the rescue rig.
## Preserves every actuator and timing while replacing wet port acoustics with
## wide open-desert dry air, yielding loose-sand granular impacts, and crosswind.
import std/[math, tables]
import ../../cg/universal_foley_sampler_nim/src/foley_sampler_lib
import ./sound_rig

proc desertRig*(bank: var FoleyBank, size, rate: int): AcousticRigSpec =
  result = BreakwaterRig
  result.roomWet = 0.036
  result.roomDecay = 0.19
  result.roomDampHz = 4200.0
  result.slapbackWet = 0.02
  result.duckActuatorsDb = -4.0
  result.duckAmbienceDb = -3.0
  result.distanceWetScale = 0.006
  result.groundSurface = surfGravel
  result.ambience.setLen(0)

  const sandBrush = StudioAtom.resolveAtomKey(faCafeClothBrushSoft)
  const sandSwish = StudioAtom.resolveAtomKey(faCafeClothRustleSwish)
  doAssert bank.atoms.hasKey(sandBrush)
  doAssert bank.atoms.hasKey(sandSwish)

  # Swap wet tire water spray to dry loose-sand tire wake on the desert hardpan
  if result.actuators.hasKey($avTireSpray):
    var spray = result.actuators[$avTireSpray]
    spray.grains = @[
      GrainLayerSpec(atomKey: sandBrush, rate: 0.42, gain: 0.34, grainSec: 0.32, pitchDepth: 0.24, lpHz: 2400.0, hpHz: 140.0),
      GrainLayerSpec(atomKey: sandSwish, rate: 0.54, gain: 0.26, grainSec: 0.36, pitchDepth: 0.20, lpHz: 2100.0, hpHz: 120.0)
    ]
    result.actuators[$avTireSpray] = spray

  # Replace wet concrete impacts with granular loose-sand impacts/rushes + deep yielding seismic thud
  for id in [$evPalm, $evPlant]:
    var voice = result.contacts[id]
    voice.toSurface = surfGravel
    voice.splashGain = 0.0
    voice.seismicGain = if id == $evPlant: 0.90 else: 0.68
    for layer in voice.layers.mitems:
      layer.gain *= 0.78
    voice.layers.add ContactLayerSpec(
      atomKeys: @[sandBrush, sandSwish],
      rate: 0.34, gain: 0.88, delaySec: 0.003, spanSec: 0.48, hpHz: 95.0, lpHz: 2400.0
    )
    voice.layers.add ContactLayerSpec(
      atomKeys: @[sandSwish, sandBrush],
      rate: 0.46, gain: 0.62, delaySec: 0.042, spanSec: 0.52, hpHz: 140.0, lpHz: 2200.0
    )
    voice.layers.add ContactLayerSpec(
      atomKeys: @[sandBrush],
      rate: 0.58, gain: 0.44, delaySec: 0.108, spanSec: 0.46, hpHz: 180.0, lpHz: 2400.0
    )
    result.contacts[id] = voice

  if result.contacts.hasKey($evSparkSkid):
    var skid = result.contacts[$evSparkSkid]
    skid.toSurface = surfGravel
    skid.layers.add ContactLayerSpec(
      atomKeys: @[sandSwish, sandBrush],
      rate: 0.50, gain: 0.48, delaySec: 0.008, spanSec: 0.36, hpHz: 160.0, lpHz: 2400.0
    )
    result.contacts[$evSparkSkid] = skid

  # Adapt the Arrakis live-control gust and grain filters. Excite a
  # crosswind resonance at the cab, then let the diesel fall away.
  for side in 0..1:
    let key = "erg/wind" & $side
    var stream = AudioAtom(name: key, sampleRate: rate, samples: newSeq[float64](size))
    var rng = 19650801'u32 + uint32(side)
    var wind, sub, hiss: float64
    var duct = makeBiquad(bmBandpass, 209.0 + side.float64 * 14.0, 2.6, rate.float64)
    for i in 0 ..< size:
      let sec = i.float64 / rate.float64
      let surge = 0.5 + 0.5 * sin(sec * 2.8 + side.float64 * 0.37 + 0.6)
      let speed = 0.93 + 0.48 * surge + 0.85 * max(0.0, 1.0 - sec / 2.7)
      rng = rng xor (rng shl 13)
      rng = rng xor (rng shr 17)
      rng = rng xor (rng shl 5)
      let n = (rng and 0xffff'u32).float64 / 32767.5 - 1.0
      wind += (0.008 + 0.012 * speed * 0.35) * (n - wind)
      hiss += 0.14 * (n - hiss)
      sub += 0.0018 * (n - sub)
      stream.samples[i] = speed * (0.27 * wind + 0.17 * duct.tick(wind) + 0.42 * sub + 0.036 * (hiss - wind))
    bank.registerAtom(stream)
    result.ambience.add AmbienceBedSpec(
      atomKey: key, rate: 1.0, gain: 0.58, lpHz: 5800.0, hpHz: 38.0,
      sliceDurSec: size.float64 / rate.float64
    )
