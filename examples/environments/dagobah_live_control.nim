## Live Metaprogrammed Environment Control Showcase: Dagobah Swamp ("The Empire Strikes Back")
##
## Uses the exact same compile-time `envControl` macro as Chachapoyan Temple to choreograph
## a 55m × 65m mesoscale misty mangrove swamp live on one continuous 48 kHz clock:
## - Beat 1 (0.0..2.2s, `establishing`): Flooded dawn bog water recedes live (`waterDeltaY: +0.12 -> -0.05`)
##   revealing glistening mud banks & cypress knees as thick swamp fog clears (`dust: 1.65 -> 0.72`)
##   and pale canopy shafts sweep diagonally across the misty root cathedral!
## - Beat 2 (2.2..3.6s, `waterSkim`): Mirror-water skim across cypress knees as rack focus pulls
##   from the foreground root arch straight to Yoda's glowing mud-hut doorway!
## - Beat 3 (3.6..5.0s, `hutSanctuary`): Intimate shoulder arc toward the organic SDF mud-hut as
##   hearth firelight swells warm (`practicalPower: 1.15 -> 2.25`) and glowing fireflies drift upward!
import std/[os, strutils, math, monotimes, times]
from ../../src/sculpt/denoise import denoise
import ./dagobah_swamp

envControl pub dagobahLiveChoreography, DagobahSwampSetup:
  at 0.0..2.2:
    setup establishing
    sweep waterDeltaY, 0.12 -> -0.05
    sweep dust, 1.65 -> 0.72
    sweep sunShiftX, -3.2 -> 2.2
    sweep sunPower, 0.75 -> 1.45
    sweep practicalPower, 1.85 -> 1.15
    sweep windScale, 0.6 -> 1.8

  at 2.2..3.6:
    setup waterSkim
    sweep waterDeltaY, -0.05 -> -0.02
    sweep dust, 0.72 -> 0.95
    sweep sunShiftX, 2.2 -> 0.4
    sweep sunPower, 1.45 -> 1.15
    sweep practicalPower, 1.15 -> 1.55
    sweep windScale, 1.8 -> 1.2

  at 3.6..5.0:
    setup hutSanctuary
    hold waterDeltaY, -0.02
    sweep dust, 0.95 -> 1.25
    sweep sunShiftX, 0.4 -> -1.2
    sweep sunPower, 1.15 -> 0.85
    sweep practicalPower, 1.55 -> 2.35
    sweep windScale, 1.2 -> 0.9

proc oidnFinish(img: var Image, g: Guides) =
  denoise(img, g)

proc writeDagobahStereoWav(path: string, durSec: float32) =
  ## Deterministic 48 kHz 16-bit PCM stereo swamp soundscape directly coupled to `dagobahLiveChoreographyState`!
  const rate = 48000
  let totalSamples = int(round(durSec * float32(rate)))
  var pcm = newSeq[int16](totalSamples * 2)
  var rng = 19800521'u32
  var lpL, lpR, waterL, waterR, humL, humR = 0'f32
  let dripTimes = [0.28'f32, 0.74'f32, 1.18'f32, 1.62'f32, 2.05'f32, 2.58'f32, 3.12'f32, 3.78'f32, 4.42'f32]
  let dripPans  = [-0.55'f32, 0.42'f32, -0.18'f32, 0.62'f32, -0.40'f32, 0.25'f32, -0.60'f32, 0.48'f32, -0.32'f32]
  let frogTimes = [0.65'f32, 1.95'f32, 3.25'f32, 4.15'f32]
  let frogPans  = [-0.62'f32, 0.55'f32, -0.35'f32, 0.45'f32]

  for i in 0..<totalSamples:
    let sec = float32(i) / float32(rate)
    let st = dagobahLiveChoreographyState(sec)
    let c = st.ctrl
    rng = rng xor (rng shl 13); rng = rng xor (rng shr 17); rng = rng xor (rng shl 5)
    let nL = (float32(rng and 0xFFFF'u32) / 32767.5'f32) - 1'f32
    let nR = (float32((rng shr 16) and 0xFFFF'u32) / 32767.5'f32) - 1'f32

    # 1. Humid canopy breeze rustling Spanish moss (scales with `windScale`)
    let aWind = 0.008'f32 + 0.006'f32 * clamp(c.windScale * 0.5'f32, 0'f32, 1'f32)
    lpL += aWind * (nL - lpL)
    lpR += aWind * (nR - lpR)
    let windGain = 0.16'f32 + 0.10'f32 * clamp(c.windScale * 0.45'f32, 0'f32, 1.2'f32)

    # 2. Gentle bog water lapping + soft receding trickle
    waterL += 0.025'f32 * (nL - waterL)
    waterR += 0.025'f32 * (nR - waterR)
    let lap = 0.042'f32 * (0.65'f32 + 0.35'f32 * sin(sec * 2.4'f32))

    # 3. Warm mud-hut hearth crackle & low shelter hum (swells in Beat 3 with `practicalPower`)
    humL += 0.0022'f32 * (nL - humL)
    humR += 0.0022'f32 * (nR - humR)
    let fireGain = 0.14'f32 * clamp(c.practicalPower * 0.6'f32, 0'f32, 1.6'f32) *
                   (0.75'f32 + 0.25'f32 * sin(sec * 18.0'f32))

    # 4. Swamp canopy water drops + resonant twilight bog croaks & distant cicada shimmer
    var eL, eR = 0'f32
    for k in 0..<dripTimes.len:
      let dt = sec - dripTimes[k]
      if dt > 0'f32 and dt < 0.18'f32:
        let freq = 760'f32 + 95'f32 * float32(k mod 4) + dt * 980'f32
        let env = exp(-dt * 28.0'f32) * sin(float32(2.0 * PI) * freq * dt) * 0.14'f32
        eL += env * (0.5'f32 - 0.4'f32 * dripPans[k])
        eR += env * (0.5'f32 + 0.4'f32 * dripPans[k])
    for k in 0..<frogTimes.len:
      let dt = sec - frogTimes[k]
      if dt > 0'f32 and dt < 0.32'f32:
        let pulse = sin(float32(2.0 * PI) * 28.0'f32 * dt)
        let tone = sin(float32(2.0 * PI) * (185.0'f32 - 35.0'f32 * dt) * dt)
        let env = sin(dt / 0.32'f32 * float32(PI)) * (0.55'f32 + 0.45'f32 * pulse) * tone * 0.055'f32
        eL += env * (0.5'f32 - 0.42'f32 * frogPans[k])
        eR += env * (0.5'f32 + 0.42'f32 * frogPans[k])
    let cicada = sin(float32(2.0 * PI) * 3420.0'f32 * sec) * (0.5'f32 + 0.5'f32 * sin(sec * 16.0'f32)) * 0.008'f32

    let fade = smoothstep(0.0'f32, 0.18'f32, sec) * (1.0'f32 - smoothstep(durSec - 0.22'f32, durSec, sec))
    let sL = clamp((lpL * windGain + waterL * lap + humL * (0.35'f32 + fireGain) + eL + cicada) * fade, -0.95'f32, 0.95'f32)
    let sR = clamp((lpR * windGain + waterR * lap + humR * (0.35'f32 + fireGain) + eR + cicada * 0.85'f32) * fade, -0.95'f32, 0.95'f32)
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
    quit "usage: dagobah_live_control <outDir> [width=640] [spp=4] [workers=12] [maxFrames=0]", 2
  let outDir = args[0]
  let width = if args.len >= 2: parseInt(args[1]) else: 640
  let spp = if args.len >= 3: parseInt(args[2]) else: 4
  let workers = if args.len >= 4: parseInt(args[3]) else: 12
  let maxFrames = if args.len >= 5: parseInt(args[4]) else: 0

  let framesDir = outDir / "frames"
  createDir(framesDir)
  let tBuild0 = getMonoTime()
  let swamp = dagobahSwamp()
  echo "Compiled environment: ", swamp.name, " (", swamp.staticPieces.len, " pieces, ",
       inMilliseconds(getMonoTime() - tBuild0), " ms)"
  doAssert validateEnvironment(swamp).len == 0

  let comp = swamp.dagobahLiveChoreography()
  let totalFrames = if maxFrames > 0: maxFrames else: int(round(dagobahLiveChoreographyDurationSec * 24.0'f32))
  let cfg = take(width = width, samples = spp, workers = workers, slices = 1)

  writeDagobahStereoWav(outDir / "soundtrack.wav", dagobahLiveChoreographyDurationSec)
  echo "Synthesized coupled 48 kHz Dagobah stereo audio -> ", outDir / "soundtrack.wav"
  echo "Rendering ", totalFrames, " frames (", dagobahLiveChoreographyDurationSec,
       "s @ 24 fps, ", width, "px, ", spp, " SPP, spectral + OIDN 2)..."

  let tStart = getMonoTime()
  for f in 0..<totalFrames:
    let t0 = getMonoTime()
    let rf = expose(comp, f, cfg, finish = oidnFinish)
    writeFrame(rf, framesDir / align($f, 4, '0'))
    if f == 0 or (f mod 12) == 0 or f == totalFrames - 1:
      let st = dagobahLiveChoreographyState(float32(f) / 24.0'f32)
      echo "  frame ", f, "/", totalFrames, " [", st.setup,
           " waterDY=", formatFloat(st.ctrl.waterDeltaY, ffDecimal, 3),
           " mist=", formatFloat(st.ctrl.dustScale, ffDecimal, 2),
           " sunX=", formatFloat(st.ctrl.sunShiftX, ffDecimal, 2),
           " hearth=", formatFloat(st.ctrl.practicalPower, ffDecimal, 2),
           "] (", inMilliseconds(getMonoTime() - t0), " ms)"
  echo "Total render time: ", inSeconds(getMonoTime() - tStart), " s"
