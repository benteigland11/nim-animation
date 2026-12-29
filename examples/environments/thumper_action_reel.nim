## Live Fremen Thumper Action Reel ("Dune" — `sculpt/asset_craft` + `sculpt/craft_materials` + `envControl`)
##
## 4.0s (96 frames @ 24 fps) spectral + OIDN 2 action reel with coupled 48 kHz stereo audio:
## - Beat 1 (0.0..2.4s, 3 full thumper slams): Slow orbiting 42mm hero close-up showing the full
##   sandblasted steel & oxidized brass Fremen Thumper from displaced sand crater & stabilizer fins
##   up through the 8-bolt anvil flange, ventilated louvre shroud, trigger housing + braided tether,
##   pounding knurled hammer, live-compressing 3D helical coil spring, and apex pull-ring!
## - Beat 2 (2.4..4.0s, 2 full thumper slams): Tight 56mm mechanical macro rising smoothly along
##   the barrel onto the pounding shock flange, hex bolts, and snapping 3D recoil spring as the
##   Coriolis desert wind accelerates (`windScale: 0.65 -> 2.65`, `dust: 0.65 -> 2.15`)!
import std/[os, strutils, math, monotimes, times]
from ../../src/sculpt/denoise import denoise
import ./arrakis_desert

envControl pub thumperActionScore, ArrakisDesertSetup:
  at 0.0..2.4:
    setup thumperHero
    sweep windScale, 0.65 -> 2.10
    sweep dust, 0.60 -> 1.35
    sweep sunShiftX, -1.6 -> 1.4
    sweep sunPower, 1.12 -> 1.00

  at 2.4..4.0:
    setup thumperHero
    sweep windScale, 2.10 -> 2.75
    sweep dust, 1.35 -> 2.10
    sweep sunShiftX, 1.4 -> 3.2
    sweep sunPower, 1.00 -> 0.88

proc oidnFinish(img: var Image, g: Guides) =
  denoise(img, g)

proc writeThumperActionWav(path: string, durSec: float32) =
  ## Coupled 48 kHz 16-bit PCM stereo audio:
  ## - Mechanical ratchet wind-up ticks as the hammer climbs (`0.00..0.76` of each 0.80s period)
  ## - Deep 58 Hz -> 32 Hz sub-bass thumper slam + metallic anvil strike at `ph >= 0.84`
  ## - Roaring Coriolis wind shear + dry saltating quartz hiss driven live by `windScale`!
  const rate = 48000
  let totalSamples = int(round(durSec * float32(rate)))
  var pcm = newSeq[int16](totalSamples * 2)
  var rng = 19650802'u32
  var windL, windR, hissL, hissR, subL, subR = 0'f32

  for i in 0..<totalSamples:
    let sec = float32(i) / float32(rate)
    let st = thumperActionScoreState(sec)
    let ws = clamp(st.ctrl.windScale, 0.3'f32, 4.0'f32)
    rng = rng xor (rng shl 13); rng = rng xor (rng shr 17); rng = rng xor (rng shl 5)
    let nL = (float32(rng and 0xFFFF'u32) / 32767.5'f32) - 1'f32
    let nR = (float32((rng shr 16) and 0xFFFF'u32) / 32767.5'f32) - 1'f32

    # 1. Desert wind roar + dry blowing sand hiss
    let aWind = 0.008'f32 + 0.012'f32 * clamp(ws * 0.35'f32, 0'f32, 1'f32)
    windL += aWind * (nL - windL)
    windR += aWind * (nR - windR)
    let gustMod = 0.78'f32 + 0.22'f32 * sin(sec * 3.1'f32 + 0.4'f32)
    let windGain = (0.12'f32 + 0.13'f32 * ws) * gustMod

    hissL += 0.14'f32 * (nL - hissL)
    hissR += 0.14'f32 * (nR - hissR)
    let hissGain = 0.022'f32 * ws * (0.70'f32 + 0.30'f32 * sin(sec * 5.6'f32))

    subL += 0.0018'f32 * (nL - subL)
    subR += 0.0018'f32 * (nR - subR)

    # 2. Ratchet climb clicks + heavy sub-bass mechanical SLAM synced exact to `thumperStroke(sec)`!
    const period = 0.80'f32
    let ph = (sec mod period) / period
    var mech = 0'f32
    # Subtle mechanical spring-ratchet ticks during hammer lift (`0.12..0.72`)
    if ph >= 0.12'f32 and ph <= 0.72'f32:
      let clickPhase = ((ph - 0.12'f32) * 8.0'f32) mod 1.0'f32
      let dtC = clickPhase * (period / 8.0'f32)
      mech += sin(float32(2.0 * PI) * 1450.0'f32 * dtC) * exp(-dtC * 160.0'f32) * 0.055'f32
    # Heavy hammer SLAM onto the brass shock anvil & dune crest (`ph >= 0.84`)
    if ph >= 0.84'f32:
      let dt = (ph - 0.84'f32) * period
      let fThump = 60.0'f32 * exp(-dt * 8.5'f32) + 32.0'f32
      let body = sin(float32(2.0 * PI) * fThump * dt) * exp(-dt * 10.5'f32) * 0.48'f32
      let clang = sin(float32(2.0 * PI) * 510.0'f32 * dt) * exp(-dt * 48.0'f32) * 0.16'f32
      let grit = (nL + nR) * 0.5'f32 * exp(-dt * 26.0'f32) * 0.10'f32
      mech += body + clang + grit

    let fade = smoothstep(0.0'f32, 0.12'f32, sec) * (1.0'f32 - smoothstep(durSec - 0.18'f32, durSec, sec))
    let sL = clamp((windL * windGain + (nL - hissL) * hissGain + subL * 0.38'f32 + mech * 0.94'f32) * fade, -0.95'f32, 0.95'f32)
    let sR = clamp((windR * windGain + (nR - hissR) * hissGain * 1.12'f32 + subR * 0.38'f32 + mech * 1.0'f32) * fade, -0.95'f32, 0.95'f32)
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
  let outDir = if args.len >= 1: args[0] else: "build/thumper_action"
  let width = if args.len >= 2: parseInt(args[1]) else: 768
  let spp = if args.len >= 3: parseInt(args[2]) else: 6
  let workers = if args.len >= 4: parseInt(args[3]) else: 12

  let framesDir = outDir / "frames"
  createDir(framesDir)

  let tBuild0 = getMonoTime()
  let desert = arrakisDesert()
  echo "Compiled Arrakis with upgraded Fremen Thumper (", desert.staticPieces.len, " static pieces, ",
       inMilliseconds(getMonoTime() - tBuild0), " ms)"
  doAssert validateEnvironment(desert).len == 0

  let tp = thumperGroundPos()
  let durSec = thumperActionScoreDurationSec
  let totalFrames = int(round(durSec * 24.0'f32))

  # Live two-beat hero action camera locked directly to the Fremen Thumper & `envControl` score!
  let comp: Composition = proc(t: Tick): Exposure =
    let sec = float32(int64(t)) / 48000'f32
    let st = thumperActionScoreState(sec)
    result = desert.renderLive(st.setup, t, st.ctrl, localSecOverride = st.localSec)

    var eyePos, aimPos: Vec3
    var mm, stop: float32
    if sec < 2.4'f32:
      # Beat 1 (0.0..2.4s): Smooth 22-deg hero orbit showing crater, fins, bolts, louvres, hammer & 3D coil spring!
      let u = clamp(sec / 2.4'f32, 0'f32, 1'f32)
      let ang = 0.72'f32 - u * 0.38'f32
      let rad = lerp(1.78'f32, 1.56'f32, u)
      eyePos = tp + vec3(sin(ang) * rad, lerp(0.56'f32, 0.48'f32, u), cos(ang) * rad)
      aimPos = tp + vec3(0.0'f32, 0.41'f32, 0.0'f32)
      mm = 40.0'f32
      stop = 3.5'f32
    else:
      # Beat 2 (2.4..4.0s): Tight 56mm mechanical macro rising smoothly onto the pounding hammer & snapping coil spring!
      let u = clamp((sec - 2.4'f32) / 1.6'f32, 0'f32, 1'f32)
      let ang = 0.48'f32 + u * 0.24'f32
      let rad = lerp(1.18'f32, 1.06'f32, u)
      eyePos = tp + vec3(sin(ang) * rad, lerp(0.46'f32, 0.68'f32, u), cos(ang) * rad)
      aimPos = tp + vec3(0.0'f32, lerp(0.42'f32, 0.56'f32, u), 0.0'f32)
      mm = 54.0'f32
      stop = 2.8'f32

    let fovDeg = float32(2.0 * radToDeg(arctan(10.125 / float64(mm))))
    let focusM = length(aimPos - eyePos)
    let shot = composeShot(t, worldPoint(eyePos[0], eyePos[1], eyePos[2]),
                           worldPoint(aimPos[0], aimPos[1], aimPos[2]), degrees(fovDeg))
    result.art.camera = shot.art.camera
    result.light.focus = focusM
    result.light.aperture = (mm * 0.001'f32) / stop
    result.light.exposure = result.light.exposure * 1.03'f32

  writeThumperActionWav(outDir / "soundtrack.wav", durSec)
  echo "Synthesized coupled 48 kHz Fremen Thumper stereo audio -> ", outDir / "soundtrack.wav"
  echo "Rendering ", totalFrames, " frames (", durSec, "s @ 24 fps, ", width, "px, ", spp, " SPP, spectral + OIDN 2)..."

  let cfg = take(width = width, samples = spp, workers = workers, slices = 1)
  let tStart = getMonoTime()
  for f in 0..<totalFrames:
    let t0 = getMonoTime()
    let rf = expose(comp, f, cfg, finish = oidnFinish)
    writeFrame(rf, framesDir / align($f, 4, '0'))
    if f == 0 or (f mod 12) == 0 or f == totalFrames - 1:
      let sec = float32(f) / 24.0'f32
      let st = thumperActionScoreState(sec)
      let stk = thumperStroke(sec)
      echo "  frame ", f, "/", totalFrames,
           " [lift=", formatFloat(stk.liftM, ffDecimal, 3),
           "m impact=", formatFloat(stk.impactFlash, ffDecimal, 2),
           " wind=", formatFloat(st.ctrl.windScale, ffDecimal, 2),
           " dust=", formatFloat(st.ctrl.dustScale, ffDecimal, 2),
           "] (", inMilliseconds(getMonoTime() - t0), " ms)"
  echo "Total render time: ", inSeconds(getMonoTime() - tStart), " s"
