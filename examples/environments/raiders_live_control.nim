## Live Metaprogrammed Environment Control Showcase ("Raiders of the Lost Ark")
##
## Proves that a compiled Nim environment is a LIVE programmable world — not a frozen asset:
## The `envControl` macro below compiles a checked physical-cause choreography over
## `chachapoyanTemple` on a single continuous 48 kHz clock:
## - Sweeps the diagonal oculus sunbeam live across the golden idol & cyclopean sanctuary
## - Raises standing rainwater live out of the subsided flagstone floor (`waterDeltaY`)
## - Flares ancient wall braziers (`practicalPower`), thickens volumetric dust (`dust`),
##   and surges chamber airflow (`windScale`) across live vines, ferns & 3D dust motes
## - Cuts cleanly across 3 validated camera setups (`establishing` -> `oculusShaft` -> `idolHero`)
## - Synthesizes synchronized 48 kHz stereo cavern/water/fire audio driven by the exact same state!
import std/[os, strutils, math, monotimes, times]
from ../../src/sculpt/denoise import denoise
import ./chachapoyan_temple

envControl pub raidersLiveChoreography, ChachapoyanTempleSetup:
  # Beat 1 (0.0s -> 2.5s): Wide establishing shot — dry stone floods into liquid mirrors,
  # oculus sunbeam sweeps right-to-left across the golden idol, braziers flare & dust swells!
  at 0.0..2.5:
    setup establishing
    sweep sunShiftX, -1.45 -> 0.85
    sweep sunPower, 0.80 -> 1.25
    sweep dust, 0.50 -> 1.75
    sweep practicalPower, 0.35 -> 2.10
    sweep waterDeltaY, -0.022 -> 0.011
    sweep windScale, 0.45 -> 2.50

  # Beat 2 (2.5s -> 3.75s): High architectural diagonal — sunbeam settles onto the altar
  # across hanging vines while the flooded temple floor mirrors the sanctuary below!
  at 2.5..3.75:
    setup oculusShaft
    sweep sunShiftX, 0.85 -> 0.15
    sweep sunPower, 1.25 -> 1.15
    sweep dust, 1.75 -> 1.25
    sweep practicalPower, 2.10 -> 1.45
    sweep waterDeltaY, 0.011 -> 0.008
    sweep windScale, 2.50 -> 1.40

  # Beat 3 (3.75s -> 5.0s): Hero close-up on the SDF cast-gold Fertility Idol — grazing
  # golden sunlight sweeps across hammered cheekbones as rack focus snaps sharp!
  at 3.75..5.0:
    setup idolHero
    sweep sunShiftX, 0.15 -> -0.65
    sweep sunPower, 1.15 -> 1.35
    sweep dust, 1.25 -> 1.55
    sweep practicalPower, 1.45 -> 1.95
    hold waterDeltaY, 0.008
    sweep windScale, 1.40 -> 1.90

proc oidnFinish(img: var Image, g: Guides) =
  denoise(img, g)

proc writeStereoWav(path: string, durSec: float32) =
  ## Deterministic 48 kHz 16-bit PCM stereo soundscape directly coupled to `raidersLiveChoreographyState`!
  ## As `windScale`, `practicalPower` (fire crackle/roar), and `waterDeltaY` (rising water & drips)
  ## change in the Nim choreography, the audio tracks the exact same physical causes sample-for-sample.
  const rate = 48000
  let totalSamples = int(round(durSec * float32(rate)))
  var pcm = newSeq[int16](totalSamples * 2)
  var rng = 19810612'u32
  var lpL, lpR, rumbleL, rumbleR, waterL, waterR = 0'f32

  # Deterministic cavernous water-drip timestamps
  var dripTicks = @[0.42'f32, 0.95'f32, 1.38'f32, 1.84'f32, 2.28'f32, 2.92'f32, 3.55'f32, 4.35'f32]
  var dripPans  = @[-0.45'f32, 0.52'f32, -0.22'f32, 0.60'f32, -0.58'f32, 0.35'f32, -0.30'f32, 0.40'f32]

  for i in 0..<totalSamples:
    let sec = float32(i) / float32(rate)
    let st = raidersLiveChoreographyState(sec)
    let c = st.ctrl
    # Xorshift noise pair
    rng = rng xor (rng shl 13); rng = rng xor (rng shr 17); rng = rng xor (rng shl 5)
    let nL = (float32(rng and 0xFFFF'u32) / 32767.5'f32) - 1'f32
    let nR = (float32((rng shr 16) and 0xFFFF'u32) / 32767.5'f32) - 1'f32

    # 1. Deep stone cavern airflow (scales with `windScale`!)
    let alphaAir = 0.0045'f32 + 0.0035'f32 * clamp(c.windScale * 0.4'f32, 0'f32, 1'f32)
    lpL += alphaAir * (nL - lpL)
    lpR += alphaAir * (nR - lpR)
    let airGain = 0.14'f32 + 0.10'f32 * clamp(c.windScale * 0.45'f32, 0'f32, 1.2'f32)

    # 2. Low stone temple resonance + brazier fire warmth (scales with `practicalPower`!)
    rumbleL += 0.0014'f32 * (nL - rumbleL)
    rumbleR += 0.0014'f32 * (nR - rumbleR)
    let fireMod = 0.72'f32 + 0.28'f32 * sin(sec * 21.0'f32) * sin(sec * 7.3'f32)
    let fireGain = 0.10'f32 * clamp(c.practicalPower, 0'f32, 2.5'f32) * fireMod

    # 3. Rising rainwater trickle/shimmer (peaks when waterDeltaY is actively rising in Beat 1!)
    waterL += 0.035'f32 * (nL - waterL)
    waterR += 0.035'f32 * (nR - waterR)
    let waterRise = smoothstep(-0.022'f32, 0.011'f32, c.waterDeltaY) * (1.0'f32 - smoothstep(2.3'f32, 3.4'f32, sec) * 0.65'f32)
    let waterGain = 0.045'f32 * waterRise * (0.7'f32 + 0.3'f32 * sin(sec * 13.5'f32))

    # 4. Resonant cavernous water drips with stereo panning
    var dL, dR = 0'f32
    for k in 0..<dripTicks.len:
      let dt = sec - dripTicks[k]
      if dt > 0'f32 and dt < 0.22'f32:
        let freq = 920'f32 + 120'f32 * float32(k mod 3) + dt * 1150'f32
        let env = exp(-dt * 24.0'f32) * sin(float32(2.0 * PI) * freq * dt) * 0.18'f32
        let pan = dripPans[k]
        dL += env * (0.5'f32 - 0.4'f32 * pan)
        dR += env * (0.5'f32 + 0.4'f32 * pan)

    # Smooth fade-in/out (0.15s)
    let fade = smoothstep(0.0'f32, 0.15'f32, sec) * (1.0'f32 - smoothstep(durSec - 0.20'f32, durSec, sec))
    let sL = clamp((lpL * airGain + rumbleL * (0.45'f32 + fireGain) + waterL * waterGain + dL) * fade, -0.95'f32, 0.95'f32)
    let sR = clamp((lpR * airGain + rumbleR * (0.45'f32 + fireGain) + waterR * waterGain + dR) * fade, -0.95'f32, 0.95'f32)
    pcm[i * 2] = int16(round(sL * 32767.0'f32))
    pcm[i * 2 + 1] = int16(round(sR * 32767.0'f32))

  let dataBytes = uint32(pcm.len * 2)
  let riffBytes = 36'u32 + dataBytes
  var f = open(path, fmWrite)
  defer: f.close()
  proc wStr(s: string) = discard f.writeBuffer(unsafeAddr s[0], s.len)
  proc wU32(v: uint32) =
    var x = v
    discard f.writeBuffer(addr x, 4)
  proc wU16(v: uint16) =
    var x = v
    discard f.writeBuffer(addr x, 2)
  wStr("RIFF"); wU32(riffBytes); wStr("WAVE")
  wStr("fmt "); wU32(16'u32); wU16(1'u16); wU16(2'u16)
  wU32(uint32(rate)); wU32(uint32(rate * 4)); wU16(4'u16); wU16(16'u16)
  wStr("data"); wU32(dataBytes)
  discard f.writeBuffer(addr pcm[0], int(dataBytes))

when isMainModule:
  let args = commandLineParams()
  if args.len < 1:
    quit "usage: raiders_live_control <outDir> [width=640] [spp=8] [workers=12] [maxFrames=0]", 2
  let outDir = args[0]
  let width = if args.len >= 2: parseInt(args[1]) else: 640
  let spp = if args.len >= 3: parseInt(args[2]) else: 8
  let workers = if args.len >= 4: parseInt(args[3]) else: 12
  let maxFrames = if args.len >= 5: parseInt(args[4]) else: 0

  let framesDir = outDir / "frames"
  createDir(framesDir)

  let tBuild0 = getMonoTime()
  let temple = chachapoyanTemple()
  echo "Compiled environment: ", temple.name, " (", temple.staticPieces.len, " pieces, ",
       inMilliseconds(getMonoTime() - tBuild0), " ms)"
  doAssert validateEnvironment(temple).len == 0

  let comp = temple.raidersLiveChoreography()
  let totalFrames = if maxFrames > 0: maxFrames else: int(round(raidersLiveChoreographyDurationSec * 24.0'f32))
  let cfg = take(width = width, samples = spp, workers = workers, slices = 1)

  writeStereoWav(outDir / "soundtrack.wav", raidersLiveChoreographyDurationSec)
  echo "Synthesized coupled 48 kHz stereo audio -> ", outDir / "soundtrack.wav"
  echo "Rendering ", totalFrames, " frames (", raidersLiveChoreographyDurationSec,
       "s @ 24 fps, ", width, "px, ", spp, " SPP, spectral + OIDN 2)..."

  let tStart = getMonoTime()
  for f in 0..<totalFrames:
    let t0 = getMonoTime()
    let rf = expose(comp, f, cfg, finish = oidnFinish)
    writeFrame(rf, framesDir / align($f, 4, '0'))
    if f == 0 or (f mod 12) == 0 or f == totalFrames - 1:
      let st = raidersLiveChoreographyState(float32(f) / 24.0'f32)
      echo "  frame ", f, "/", totalFrames, " [", st.setup,
           " sunX=", formatFloat(st.ctrl.sunShiftX, ffDecimal, 2),
           " waterDY=", formatFloat(st.ctrl.waterDeltaY, ffDecimal, 3),
           " dust=", formatFloat(st.ctrl.dustScale, ffDecimal, 2),
           " fire=", formatFloat(st.ctrl.practicalPower, ffDecimal, 2),
           "] (", inMilliseconds(getMonoTime() - t0), " ms)"
  echo "Total render time: ", inSeconds(getMonoTime() - tStart), " s"
