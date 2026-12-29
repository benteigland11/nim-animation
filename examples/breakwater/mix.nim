## Breakwater thin audio render runner — ALL voices, surfaces, and atoms are declared
## once in `sound_rig.nim` (`defineAcousticRig BreakwaterRig, StudioAtom`) and lowered
## directly by `renderAcousticRigStage`, augmented with physical Doppler `renderRetardedPass`
## on `RescueV8` diesel and `universal_transform_acoustics_nim` structural/scrape accents!

import std/[json, math, os, strutils, tables]
import ../../cg/universal_foley_sampler_nim/src/foley_sampler_lib
import ../../cg/universal_transform_acoustics_nim/src/transform_acoustics_lib as ta
import ./[sound_rig, truck_engine]

const
  sr = 48000
  BreakwaterMechSpec = ta.MechSpec(
    name: "BreakwaterHeavyChassis",
    massScale: 2.30,
    metalBrightness: 1.05,
    servoBaseHz: 185.0,
    servoGain: 0.50,
    ratchetPitchScale: 0.92,
    ratchetGain: 0.55,
    plateGain: 0.80,
    scrapeGain: 0.88,
    pneumaticGain: 0.55,
    subWeight: 0.92,
    morphGain: 0.65,
    roomWet: 0.0,
    roomDecay: 0.28
  )

static:
  doAssert ta.validateMechSpec(BreakwaterMechSpec)

let folder = paramStr(1)
let sheet = parseFile(folder / "sounds.json")
doAssert sheet["rate"].getInt == sr
let size = sheet["samples"].getInt

var bank = initBank()
let libRoot =
  if dirExists("departments/sound-design/foley_lib"): "departments/sound-design/foley_lib"
  else: ".cartograph/departments/sound-design/foley_lib"
for pack in ["mech", "cafe", "outdoors", "scifi"]:
  let pDir = libRoot / pack
  if dirExists(pDir):
    for kind, path in walkDir(pDir):
      if kind == pcFile and path.endsWith(".wav"):
        bank.loadAtomIntoBank(pack & "/" & splitFile(path).name, path)

var rig = BreakwaterRig
var isDesert = false
when defined(breakwaterDesert):
  import ./erg_sound
  rig = desertRig(bank, size, sr)
  isDesert = true

# Render the full 5-bus rig stage (avDiesel is rendered separately below via
# `renderRetardedPass` for true continuous Doppler + 2-path ground reflection,
# while `renderAcousticRigStage` still uses avDiesel's distance track for `distanceWetScale`).
var rendered = renderAcousticRigStage(
  rig, bank, sheet["controls"], sheet["impacts"], size, sr,
  customActuators = initTable[string, seq[float64]](),
  strictIds = true, baseSeed = 371'u64
)

# 1) Physical Doppler + 2-path ground-reflection RescueV8 diesel pass
if sheet["controls"].hasKey($avDiesel):
  var dieselTrack: seq[DieselTrackSample] = @[]
  for row in sheet["controls"][$avDiesel].items:
    dieselTrack.add (
      t: float64(row[0].getInt) / float64(sr),
      load: row[1].getFloat,
      pan: row[2].getFloat,
      distM: row[3].getFloat
    )
  let gRefl = if isDesert: 0.14 else: 0.38
  let dieselPass = approachRetardedPass(
    dieselTrack, sampleRate = sr,
    refDistM = rig.rangeRefM,
    distOffsetM = rig.rangeOffsetM,
    groundReflection = gRefl,
    cutFadeMs = rig.cutFadeMs
  )
  let dieselGain =
    if rig.actuators.hasKey($avDiesel): rig.actuators[$avDiesel].customGain
    else: 0.90
  var dieselBus = foley_sampler_lib.StereoPcm(
    sampleRate: sr,
    left: newSeq[float64](size),
    right: newSeq[float64](size)
  )
  let nCopy = min(size, dieselPass.left.len)
  for i in 0 ..< nCopy:
    dieselBus.left[i] = dieselPass.left[i] * dieselGain
    dieselBus.right[i] = dieselPass.right[i] * dieselGain
  if rig.slapbackWet > 0.001 and rig.slapbackDelayMs > 5.0:
    dieselBus.applyExteriorSlapback(
      delayMs = rig.slapbackDelayMs,
      wet = rig.slapbackWet * 0.72,
      dampHz = 2800.0
    )
  for i in 0 ..< size:
    rendered.pcm.left[i] += dieselBus.left[i]
    rendered.pcm.right[i] += dieselBus.right[i]

# 2) Physical `universal_transform_acoustics_nim` metal-scrape & multi-ton sub-lock accents
if sheet.hasKey("impacts") and sheet["impacts"].kind == JArray:
  var accentBus = ta.StereoPcm(
    sampleRate: sr,
    left: newSeq[float64](size),
    right: newSeq[float64](size)
  )
  var accentCount = 0
  for idx, e in sheet["impacts"].getElems:
    let id = e["id"].getStr
    let d = e["distance"].getFloat
    let t = float64(e["tick"].getInt) / float64(sr) + d / 343.0
    let pan = clamp(e["pan"].getFloat * 1.35, -1.0, 1.0)
    let imp = e["impulse"].getFloat
    let lvl = rigRangeGain(rig, d) * pow(max(0.05, imp), 0.42)
    let evSeed = 0xB4EA47'u64 xor (uint64(idx + 1) * 2654435761'u64)
    if id == $evSparkSkid:
      ta.addMetalScrape(
        accentBus, BreakwaterMechSpec, t, 0.24,
        920.0, 2150.0, pan, lvl * 0.60, evSeed
      )
      inc accentCount
    elif (id == $evCatch and imp >= 1.20) or (id == $evPinSeat and imp >= 1.10) or (id == $evBuffer and imp >= 1.15):
      ta.addSubLock(
        accentBus, BreakwaterMechSpec, t + 0.004,
        pan, lvl * 0.44, evSeed
      )
      inc accentCount
  if accentCount > 0:
    var accentGlue = foley_sampler_lib.StereoPcm(sampleRate: sr, left: move(accentBus.left), right: move(accentBus.right))
    if rig.slapbackWet > 0.001 and rig.slapbackDelayMs > 5.0:
      accentGlue.applyExteriorSlapback(
        delayMs = rig.slapbackDelayMs,
        wet = rig.slapbackWet * 0.65,
        dampHz = 3000.0
      )
    for i in 0 ..< size:
      rendered.pcm.left[i] += accentGlue.left[i]
      rendered.pcm.right[i] += accentGlue.right[i]

foley_sampler_lib.applyEdgeFades(rendered.pcm, 18.0, 220.0)
echo "Scored ", rendered.counts

var samples = newSeq[array[2, float32]](size)
for i in 0 ..< size:
  samples[i] = [rendered.pcm.left[i].float32, rendered.pcm.right[i].float32]
let outFile = open(folder / "mix.f32", fmWrite)
let bytes = size * sizeof(samples[0])
if outFile.writeBuffer(addr samples[0], bytes) != bytes:
  raise newException(IOError, "Incomplete stereo mix")
outFile.close()
