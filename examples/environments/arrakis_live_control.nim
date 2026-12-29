## Live Metaprogrammed Environment Control Showcase: Arrakis ("Dune")
##
## Same compile-time `envControl` macro driving a kilometre-scale desert planetary storm live:
## - Beat 1 (0.0..2.0s, `thumperHero`): Fremen Thumper pounds rhythmically into the sunlit dune crest
##   as wind accelerates (`windScale: 0.45 -> 2.4`), whipping golden saltating sand past the lens!
## - Beat 2 (2.0..3.5s, `ergWide`): Monumental wide crane rise as an encroaching amber Coriolis dust wall
##   thickens (`dust: 0.55 -> 2.35`) and the desert sun shifts lower across the star-dune slip faces!
## - Beat 3 (3.5..5.0s, `slipFaceLow`): Knife-edge dune skim cutting through surging sand streamers
##   with coupled 48 kHz stereo audio (sub-bass thumper strikes + howling desert wind + dry sand hiss)!
import std/[os, strutils, math, monotimes, times]
from ../../src/sculpt/denoise import denoise
import ./arrakis_desert

envControl pub arrakisLiveChoreography, ArrakisDesertSetup:
  at 0.0..2.0:
    setup thumperHero
    sweep windScale, 0.45 -> 2.35
    sweep dust, 0.45 -> 1.35
    sweep sunShiftX, -2.0 -> 1.8
    sweep sunPower, 1.15 -> 0.95

  at 2.0..3.5:
    setup ergWide
    sweep windScale, 2.35 -> 3.10
    sweep dust, 1.35 -> 2.45
    sweep sunShiftX, 1.8 -> 4.2
    sweep sunPower, 0.95 -> 0.78

  at 3.5..5.0:
    setup slipFaceLow
    sweep windScale, 3.10 -> 1.85
    sweep dust, 2.45 -> 1.60
    sweep sunShiftX, 4.2 -> 1.2
    sweep sunPower, 0.78 -> 1.05

proc oidnFinish(img: var Image, g: Guides) =
  denoise(img, g)

proc writeArrakisStereoWav(path: string, durSec: float32) =
  ## Coupled 48 kHz 16-bit PCM stereo Arrakis soundtrack:
  ## Deep rhythmic Fremen Thumper sub-bass strikes synced sample-for-sample to `thumperStroke(sec)`
  ## + roaring Coriolis wind shear + crisp dry windblown sand-grain hiss driven by `windScale`!
  const rate = 48000
  let totalSamples = int(round(durSec * float32(rate)))
  var pcm = newSeq[int16](totalSamples * 2)
  var rng = 19650801'u32
  var windL, windR, hissL, hissR, subL, subR = 0'f32

  for i in 0..<totalSamples:
    let sec = float32(i) / float32(rate)
    let st = arrakisLiveChoreographyState(sec)
    let c = st.ctrl
    let ws = clamp(c.windScale, 0.2'f32, 4.0'f32)
    rng = rng xor (rng shl 13); rng = rng xor (rng shr 17); rng = rng xor (rng shl 5)
    let nL = (float32(rng and 0xFFFF'u32) / 32767.5'f32) - 1'f32
    let nR = (float32((rng shr 16) and 0xFFFF'u32) / 32767.5'f32) - 1'f32

    # 1. Howling desert wind roar (cutoff & gain rise dynamically with `windScale`!)
    let aWind = 0.008'f32 + 0.012'f32 * clamp(ws * 0.35'f32, 0'f32, 1'f32)
    windL += aWind * (nL - windL)
    windR += aWind * (nR - windR)
    let gustMod = 0.75'f32 + 0.25'f32 * sin(sec * 2.8'f32 + 0.6'f32)
    let windGain = (0.14'f32 + 0.14'f32 * ws) * gustMod

    # 2. High-frequency dry saltating quartz sand hiss sweeping left-to-right!
    hissL += 0.14'f32 * (nL - hissL)
    hissR += 0.14'f32 * (nR - hissR)
    let hissHighL = nL - hissL
    let hissHighR = nR - hissR
    let hissGain = 0.025'f32 * ws * (0.65'f32 + 0.35'f32 * sin(sec * 5.2'f32))

    # 3. Low desert horizon sub-rumble
    subL += 0.0018'f32 * (nL - subL)
    subR += 0.0018'f32 * (nR - subR)

    # 4. Iconic rhythmic Fremen Thumper mechanical SLAM synced exactly to `thumperStroke(sec)`!
    const period = 0.80'f32
    let ph = (sec mod period) / period
    var thump = 0'f32
    if ph >= 0.84'f32:
      let dt = (ph - 0.84'f32) * period
      # Deep 58 Hz -> 34 Hz sand-damped sub-bass shockwave + metallic click transient
      let fThump = 58.0'f32 * exp(-dt * 9.0'f32) + 32.0'f32
      let body = sin(float32(2.0 * PI) * fThump * dt) * exp(-dt * 11.0'f32) * 0.42'f32
      let click = sin(float32(2.0 * PI) * 420.0'f32 * dt) * exp(-dt * 65.0'f32) * 0.14'f32
      # Louder up close in Beat 1, slightly more distant in wide/skim shots!
      let distGain = if st.setup == ArrakisDesertSetup.thumperHero: 1.0'f32 else: 0.48'f32
      thump = (body + click) * distGain

    let fade = smoothstep(0.0'f32, 0.16'f32, sec) * (1.0'f32 - smoothstep(durSec - 0.20'f32, durSec, sec))
    let sL = clamp((windL * windGain + hissHighL * hissGain + subL * 0.45'f32 + thump * 0.92'f32) * fade, -0.95'f32, 0.95'f32)
    let sR = clamp((windR * windGain + hissHighR * hissGain * 1.15'f32 + subR * 0.45'f32 + thump * 1.0'f32) * fade, -0.95'f32, 0.95'f32)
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
    quit "usage: arrakis_live_control <outDir> [width=640] [spp=4] [workers=12] [maxFrames=0]", 2
  let outDir = args[0]
  let width = if args.len >= 2: parseInt(args[1]) else: 640
  let spp = if args.len >= 3: parseInt(args[2]) else: 4
  let workers = if args.len >= 4: parseInt(args[3]) else: 12
  let maxFrames = if args.len >= 5: parseInt(args[4]) else: 0

  let framesDir = outDir / "frames"
  createDir(framesDir)
  let tBuild0 = getMonoTime()
  let desert = arrakisDesert()
  echo "Compiled environment: ", desert.name, " (", desert.staticPieces.len, " pieces, ",
       inMilliseconds(getMonoTime() - tBuild0), " ms)"
  doAssert validateEnvironment(desert).len == 0

  let comp = desert.arrakisLiveChoreography()
  let totalFrames = if maxFrames > 0: maxFrames else: int(round(arrakisLiveChoreographyDurationSec * 24.0'f32))
  let cfg = take(width = width, samples = spp, workers = workers, slices = 1)

  writeArrakisStereoWav(outDir / "soundtrack.wav", arrakisLiveChoreographyDurationSec)
  echo "Synthesized coupled 48 kHz Arrakis stereo audio -> ", outDir / "soundtrack.wav"
  echo "Rendering ", totalFrames, " frames (", arrakisLiveChoreographyDurationSec,
       "s @ 24 fps, ", width, "px, ", spp, " SPP, spectral + OIDN 2)..."

  let tStart = getMonoTime()
  for f in 0..<totalFrames:
    let t0 = getMonoTime()
    let rf = expose(comp, f, cfg, finish = oidnFinish)
    writeFrame(rf, framesDir / align($f, 4, '0'))
    if f == 0 or (f mod 12) == 0 or f == totalFrames - 1:
      let st = arrakisLiveChoreographyState(float32(f) / 24.0'f32)
      echo "  frame ", f, "/", totalFrames, " [", st.setup,
           " wind=", formatFloat(st.ctrl.windScale, ffDecimal, 2),
           " dust=", formatFloat(st.ctrl.dustScale, ffDecimal, 2),
           " sunX=", formatFloat(st.ctrl.sunShiftX, ffDecimal, 2),
           "] (", inMilliseconds(getMonoTime() - t0), " ms)"
  echo "Total render time: ", inSeconds(getMonoTime() - tStart), " s"
