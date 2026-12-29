## Live Arrakis Subsurface Sand Disturbance ("Worm-Sign") — Dune: Part Two Liwa Desert Reel
##
## Demonstrates live, compiled physics-coupled desert dynamics driven by a single Nim clock:
## - `SubsurfaceWake` (`src/sculpt/terrain.nim`) deforms the Liwa megadune sea live every frame:
##   3.6m heaving sand bow-wave + 1.95m collapsed V-trench + twin raised displaced sand berms +
##   shattered churned-sand shader transitions (`varying[0] = churnMask`)!
## - Terrain-shadowed volumetric solar scattering (`sunScatter = 3.6`) drives a towering 13m
##   billowing golden-white dust rooster-tail erupting off the surging disturbance head!
## - 3,600 live ballistic dry-sand clods & avalanche spray droplets (`buildWakeEjectaMesh`)
##   bursting upward off the moving prow under gravity + live pounding Fremen Thumper (`1.25 Hz`)!
## - Synchronized 48 kHz stereo seismic rumble + cascading sand avalanche + metallic thumper slams!
##
## Usage:
##   ./arrakis_wormsign_reel --keyframes build/arrakis_wormsign/kf 960 20
##   ./arrakis_wormsign_reel --mp4       build/arrakis_wormsign/reel 800 10 24 4.5
import std/[os, strutils, math, times, osproc]
from ../../src/sculpt/denoise import denoise
import ./arrakis_desert
import ../../src/sculpt/[studio, atmosphere, craft_materials, terrain]

proc oidnFinish(img: var Image, g: Guides) =
  denoise(img, g)

const
  ErgCols = 281
  ErgRows = 320
  ArrakisSunDir = unit(vec3(-0.80'f32, 0.365'f32, -0.475'f32))
  DesertWind = vec3(3.2'f32, 0.0'f32, 0.65'f32)

  # Colossal subterranean sand disturbance cutting across the wide sunlit Liwa valley
  # directly toward the pounding Fremen Thumper — sleek fluid sand-wave proportions!
  WormWake = SubsurfaceWake(
    startX: 24.0'f32,
    startZ: -64.0'f32,
    endX: 1.5'f32,
    endZ: -9.5'f32,
    durationSec: 4.0'f32,
    swayAmp: 3.2'f32,
    swayCycles: 1.25'f32,
    headRadius: 5.0'f32,
    heaveHeight: 2.30'f32,
    troughDepth: 1.45'f32,
    bermHeight: 1.00'f32,
    wakeLength: 88.0'f32,
    fractureAmp: 0.0'f32,
    plumeHeight: 11.5'f32,
    seed: 1965'u32,
  )

# ---------------------------------------------------------------------------
# Volumetric Atmosphere Modulation: Warm Champagne-Gold Dust Rooster-Tail!
# ---------------------------------------------------------------------------
func wormSignDustModulation*(p: Point[World], t: Tick): float32 {.nimcall, gcsafe, raises: [].} =
  let sec = float32(int64(t)) / 48000'f32
  let v = p.rawVec3
  let ws = sampleSubsurfaceWake(WormWake, v[0], v[2], sec)
  let deformedY = arrakisHeroHeight(v[0], v[2]) + ws.dh
  let above = v[1] - deformedY
  if above < 0.55'f32 or above > 22.0'f32: return 0.0'f32

  # 1. Warm sunlit golden-ochre billowing dust rooster-tail cleanly above deformed sand (zero voxel bleed!)
  let wakePlume = sampleWakePlumeDensity(WormWake, v, deformedY, sec, DesertWind) * 24.0'f32

  # 2. Delicate wind-ripped dune-crest spindrift curtains across the sunlit megadunes
  let drift = vec3(-sec * 3.8'f32, 0.0'f32, sec * 0.7'f32)
  let wisp = fbm3(vec3((v[0] + drift[0]) * 0.09'f32, v[1] * 0.30'f32, (v[2] + drift[2]) * 0.16'f32), 3, seed = 6607'u32) * 0.5'f32 + 0.5'f32
  let dx1 = v[0] - duneCrest1X(v[2])
  let crest1 = smoothstep(-0.6'f32, 0.3'f32, dx1) * (1.0'f32 - smoothstep(1.8'f32, 11.0'f32, dx1)) *
               smoothstep(0.55'f32, 1.5'f32, above) * exp(-max(0.0'f32, above - 0.5'f32) * 0.55'f32) *
               smoothstep(-65.0'f32, -8.0'f32, v[2])
  let crestDust = crest1 * 2.4'f32 * smoothstep(0.28'f32, 0.82'f32, wisp)

  let fx = 1.0'f32 - smoothstep(64.0'f32, 92.0'f32, abs(v[0]))
  let fy = 1.0'f32 - smoothstep(30.0'f32, 48.0'f32, v[1])
  let fz = smoothstep(-135.0'f32, -95.0'f32, v[2]) * (1.0'f32 - smoothstep(10.0'f32, 22.0'f32, v[2]))
  max(0.0'f32, (wakePlume + crestDust) * fx * fy * fz)

# ---------------------------------------------------------------------------
# Prebuild Static Base Erg Once
# ---------------------------------------------------------------------------
proc buildBaseErgMesh(tp: Vec3): Mesh =
  buildCrestAlignedDuneMesh(
    crestXFn = proc(z: float32): float32 = duneCrest1X(z),
    sampleFn = proc(wx, wz: float32): tuple[h, slipMask: float32] =
      let s = arrakisDuneSample(wx, wz)
      var h = s.h
      let dxT = wx - tp[0]
      let dzT = wz - tp[2]
      let dist = hypot(dxT, dzT)
      if dist < 3.4'f32:
        let ang = arctan2(dzT, dxT)
        let rimNoise = 0.72'f32 + 0.48'f32 * sin(ang * 3.0'f32 + 0.9'f32) * cos(ang * 2.0'f32 - 0.4'f32)
        let blend = 1.0'f32 - smoothstep(1.6'f32, 3.0'f32, dist)
        let pit = -0.056'f32 * exp(-dist * dist / (0.18'f32 * 0.18'f32))
        let rim =  0.036'f32 * rimNoise * exp(-pow((dist - 0.28'f32) / 0.13'f32, 2.0'f32))
        h += (pit + rim) * blend
      (h, s.slipMask),
    halfSpanX = 165.0'f32, minZ = -260.0'f32, maxZ = 28.0'f32, heroZ = -26.0'f32,
    cols = ErgCols, rows = ErgRows, crestFocus = 0.42'f32, zFocus = 0.42'f32
  )

# ---------------------------------------------------------------------------
# Build Live Frame Scene at `timeSec` (Deformed Dunes + Volumetric Plume + Ejecta)
# ---------------------------------------------------------------------------
proc buildWormSignFrame(
    baseErg: Mesh,
    tp: Vec3,
    sandMat, steelMat, brassMat, grainMat: Finish,
    sec: float32,
    durationSec: float32,
): Exposure =
  let tick = Tick(int64(round(sec * 48000.0'f32)))
  let u = clamp(sec / max(1e-3'f32, durationSec), 0.0'f32, 1.0'f32)
  let head = wakeHeadState(WormWake, sec)
  let headGroundY = arrakisHeroHeight(head.x, head.z) + WormWake.heaveHeight * 0.75'f32

  # Iconic Dune: Part Two high-angle overlook vantage (keeps the pounding Fremen Thumper clearly visible
  # in the lower foreground across the entire 4.5s shot while watching the colossal disturbance surge down the valley!):
  let baseEyeX = -11.5'f32 + u * 2.2'f32
  let baseEyeZ = 11.2'f32 - u * 2.4'f32
  let baseEyeY = arrakisHeroHeight(baseEyeX, baseEyeZ) + 19.0'f32 - u * 2.0'f32

  # Subtle seismic camera tremor growing as the subterranean disturbance surges closer!
  let distToCam = hypot(head.x - baseEyeX, head.z - baseEyeZ)
  let quake = smoothstep(75.0'f32, 20.0'f32, distToCam) * 0.055'f32
  let jx = quake * (sin(sec * 37.0'f32) * 0.6'f32 + cos(sec * 61.0'f32) * 0.4'f32)
  let jy = quake * (cos(sec * 43.0'f32) * 0.65'f32 + sin(sec * 73.0'f32) * 0.35'f32)

  let eyePos = worldPoint(baseEyeX + jx, baseEyeY + jy, baseEyeZ)
  # Steady cinematic framing down across the valley — keeps the pounding thumper cleanly inside the lower-right third!
  let aimX = lerp(6.8'f32, 2.4'f32, u)
  let aimZ = lerp(-20.0'f32, -12.0'f32, u)
  let aimY = arrakisHeroHeight(aimX, aimZ) - 0.8'f32
  let aimPos = worldPoint(aimX, aimY, aimZ)

  var shot = composeShot(tick, eyePos, aimPos, degrees(40.0'f32))
  let rootM = root()

  # 1. Live deformed Liwa megadune erg carrying real 3D bow-wave heave, V-trench & churnMask!
  let dynErg = deformGridMeshWithWake(baseErg, ErgCols, ErgRows, WormWake, sec)
  shot.art.put(rootM, "arrakisErgDynamic", dynErg, sandMat)

  # 2. Pounding Fremen Thumper anchored on the foreground sunlit crest!
  let stroke = thumperStroke(sec)
  addFremenThumperStatic(shot.art, rootM, tp, steelMat, brassMat)
  addFremenThumperPiston(shot.art, rootM, tp, stroke.liftM, steelMat, brassMat)

  # 3. 3,800 fine shimmering granular sand-spray mist droplets hugging the surging prow!
  let baseFn: GroundUplift = proc(wx, wz: float32): float32 = arrakisHeroHeight(wx, wz)
  let ejecta = buildWakeEjectaMesh(
    WormWake, baseFn, sec, DesertWind,
    count = 3800, minRad = 0.008'f32, maxRad = 0.028'f32, seed = 9187'u32
  )
  if ejecta.triangles.len > 0:
    shot.art.put(rootM, "wormWakeEjecta", ejecta, sandMat)

  # 4. Foreground thumper shock-burst motes on impact!
  if stroke.impactFlash > 0.08'f32:
    let burst = buildDustMotes(
      centerBottom = tp + vec3(0, 0.02'f32, 0),
      centerTop = tp + vec3(0, 0.10'f32 + 0.42'f32 * (1.0'f32 - stroke.impactFlash), 0),
      radiusBottom = 0.16'f32 + 0.28'f32 * (1.0'f32 - stroke.impactFlash),
      radiusTop = 0.36'f32 + 0.50'f32 * (1.0'f32 - stroke.impactFlash),
      count = 220, timeSec = sec, wind = DesertWind,
      minRad = 0.0024'f32, maxRad = 0.0056'f32, seed = 2963'u32)
    if burst.triangles.len > 0:
      shot.art.put(rootM, "thumperBurst", burst, grainMat)

  var light = shot.light
  light.illuminate(
    sunlight(Direction[World](ArrakisSunDir), vec3(33.5, 26.2, 18.0), degrees(0.58'f32)),
    arrakisDesertSky, 4)
  light.horizon = vec3(0.92, 0.79, 0.62)
  light.zenith = vec3(0.26, 0.36, 0.50)
  light.bounceSky = true
  light.shadeReflections = true
  light.exposure = 0.86'f32
  light.film = fmAgXPunchy
  light.bloom = 0.042'f32
  light.halation = 0.026'f32
  light.grain = 0.009'f32
  light.vignette = 0.22'f32
  light.extinction = vec3(0.0011, 0.00145, 0.00205)
  light.hazeStart = 0.0'f32
  light.contactRange = 0.55'f32
  light.spectral = true
  light.sunKelvin = 5150.0'f32
  light.focus = clamp(length((aimPos - eyePos).rawVec3) * 0.82'f32, 2.0'f32, 90.0'f32)
  light.aperture = 0.0022'f32
  light.stratifyLens = true

  # Warm multiple-scattering champagne-ochre volumetric sand-dust rooster-tail (NEVER dark diesel smoke!)
  light.air = mist(
    worldPoint(-95.0, -4.0, -140.0), worldPoint(95.0, 52.0, 26.0),
    extinction = 0.011'f32, ambient = vec3(0.54, 0.42, 0.29),
    resolution = [124, 52, 132], step = metres(0.40'f32),
    albedo = 0.94'f32, modulation = wormSignDustModulation
  )
  light.air.sunScatter = 2.80'f32

  shot.light = light
  shot

# ---------------------------------------------------------------------------
# Synchronized 48 kHz Stereo Seismic Sand-Avalanche + Fremen Thumper Audio
# ---------------------------------------------------------------------------
proc renderWormSignAudio(wavPath: string, durationSec: float32) =
  const sr = 48000
  let total = int(round(durationSec * float32(sr)))
  var pcm = newSeq[int16](total * 2)
  var rng = 0x5E15A1C3'u32
  proc white(): float32 =
    rng = rng xor (rng shl 13); rng = rng xor (rng shr 17); rng = rng xor (rng shl 5)
    (float32(rng and 0xFFFF'u32) / 32767.5'f32) - 1.0'f32

  var lpWind, lpAval, lpSub1, lpSub2, lpSub3, hpHiss: float32
  var prevW: float32
  var phSub1, phSub2: float64
  let tp = thumperGroundPos()

  for i in 0..<total:
    let sec = float32(i) / float32(sr)
    let head = wakeHeadState(WormWake, sec)
    let dist = max(6.0'f32, hypot(head.x - tp[0], head.z - tp[2]))
    let prox = clamp(24.0'f32 / dist, 0.18'f32, 1.45'f32)
    let pan = clamp((head.x - tp[0]) / 42.0'f32, -0.75'f32, 0.75'f32)
    let gL = sqrt(0.5'f32 * (1.0'f32 - pan))
    let gR = sqrt(0.5'f32 * (1.0'f32 + pan))

    let w = white()
    lpSub1 += 0.0085'f32 * (w - lpSub1)
    lpSub2 += 0.0042'f32 * (lpSub1 - lpSub2)
    lpSub3 += 0.018'f32 * (w - lpSub3)
    phSub1 += 2.0 * PI * (34.0 + 9.0 * sin(sec * 1.9)) / float64(sr)
    phSub2 += 2.0 * PI * (51.5 + 6.0 * cos(sec * 2.7)) / float64(sr)
    let subTone = float32(sin(phSub1) * 0.55 + sin(phSub2) * 0.35)
    let tectonic = (lpSub2 * 5.8'f32 + lpSub3 * 1.6'f32 + subTone * 0.24'f32) * prox * prox * 0.42'f32

    let diff = w - prevW
    prevW = w
    hpHiss += 0.14'f32 * (diff - hpHiss)
    lpAval += 0.055'f32 * (w - lpAval)
    let surge = 0.78'f32 + 0.22'f32 * sin(sec * 4.2'f32 + sin(sec * 1.7'f32))
    let sandRoar = (lpAval * 0.55'f32 + hpHiss * 0.28'f32) * prox * surge * 0.34'f32

    lpWind += 0.014'f32 * (w - lpWind)
    let wind = lpWind * (0.24'f32 + 0.08'f32 * sin(sec * 0.85'f32))

    const period = 0.80'f32
    let ph = (sec mod period) / period
    var thump = 0.0'f32
    if ph >= 0.84'f32:
      let dt = (ph - 0.84'f32) * period
      let thud = sin(2.0'f32 * float32(PI) * (78.0'f32 * exp(-dt * 12.0'f32) + 42.0'f32) * dt) * exp(-dt * 18.0'f32)
      let clang = (sin(2.0'f32 * float32(PI) * 312.0'f32 * dt) * 0.45'f32 +
                   sin(2.0'f32 * float32(PI) * 588.0'f32 * dt) * 0.25'f32) * exp(-dt * 28.0'f32)
      let sandSpray = hpHiss * exp(-dt * 16.0'f32) * 0.45'f32
      thump = (thud * 0.65'f32 + clang * 0.28'f32 + sandSpray) * 0.58'f32

    let env = smoothstep(0.0'f32, 0.08'f32, sec) * (1.0'f32 - smoothstep(durationSec - 0.12'f32, durationSec, sec))
    let sL = tanh(((tectonic + sandRoar) * gL + wind * 0.72'f32 + thump * 0.82'f32) * env * 1.15'f32) * 0.90'f32
    let sR = tanh(((tectonic + sandRoar) * gR + wind * 0.68'f32 + thump * 0.48'f32) * env * 1.15'f32) * 0.90'f32
    pcm[i * 2] = int16(round(clamp(sL, -0.98'f32, 0.98'f32) * 32767.0'f32))
    pcm[i * 2 + 1] = int16(round(clamp(sR, -0.98'f32, 0.98'f32) * 32767.0'f32))

  let dataBytes = uint32(pcm.len * 2)
  let riffBytes = 36'u32 + dataBytes
  var f = open(wavPath, fmWrite)
  defer: f.close()
  proc wStr(s: string) = discard f.writeBuffer(unsafeAddr s[0], s.len)
  proc wU32(v: uint32) =
    var x = v; discard f.writeBuffer(addr x, 4)
  proc wU16(v: uint16) =
    var x = v; discard f.writeBuffer(addr x, 2)
  wStr("RIFF"); wU32(riffBytes); wStr("WAVE")
  wStr("fmt "); wU32(16'u32); wU16(1'u16); wU16(2'u16)
  wU32(uint32(sr)); wU32(uint32(sr * 4)); wU16(4'u16); wU16(16'u16)
  wStr("data"); wU32(dataBytes)
  discard f.writeBuffer(addr pcm[0], int(dataBytes))

# ---------------------------------------------------------------------------
# Main CLI
# ---------------------------------------------------------------------------
when isMainModule:
  let mode = if paramCount() >= 1: paramStr(1) else: "--keyframes"
  let outDir = if paramCount() >= 2: paramStr(2) else: "build/arrakis_wormsign/kf"
  let width = if paramCount() >= 3: parseInt(paramStr(3)) else: (if mode == "--mp4": 800 else: 960)
  let spp = if paramCount() >= 4: parseInt(paramStr(4)) else: (if mode == "--mp4": 10 else: 20)
  let fps = if paramCount() >= 5: parseInt(paramStr(5)) else: 24
  let durationSec = if paramCount() >= 6: parseFloat(paramStr(6)).float32 else: 4.5'f32
  let height = (width * 9) div 16
  let workers = 12

  createDir(outDir)
  let t0 = epochTime()
  let tp = thumperGroundPos()
  let baseErg = buildBaseErgMesh(tp)
  let sandMat = arrakisPhotoSand()
  let steelMat = sandblastedDesertSteel()
  let brassMat = arrakisThumperBrass()
  let grainMat = sandGrain()
  echo "Prebuilt base Liwa erg (", baseErg.triangles.len, " tris) in ", int((epochTime() - t0) * 1000), " ms"

  let cfg = take(width = width, samples = spp, workers = workers, slices = 1)
  let comp: Composition = proc(t: Tick): Exposure =
    let sec = float32(int64(t)) / 48000.0'f32
    buildWormSignFrame(baseErg, tp, sandMat, steelMat, brassMat, grainMat, sec, durationSec)

  if mode == "--keyframes":
    let frameIndices = [10, 40, 71, 100]
    for idx, fIdx in frameIndices:
      let sec = float32(fIdx) / float32(fps)
      let ft0 = epochTime()
      let rf = expose(comp, fIdx, cfg, finish = oidnFinish)
      let stem = outDir / ("kf_" & $idx & "_t" & formatFloat(sec, ffDecimal, 2))
      writeFrame(rf, stem)
      echo "Rendered keyframe ", idx, " (t=", formatFloat(sec, ffDecimal, 2), "s) -> ", stem & ".ppm",
           " in ", int((epochTime() - ft0) * 1000), " ms"
  elif mode == "--mp4":
    let framesDir = outDir / "frames"
    createDir(framesDir)
    let totalFrames = int(round(durationSec * float32(fps)))
    let wavPath = outDir / "wormsign_audio.wav"
    renderWormSignAudio(wavPath, durationSec)
    echo "Synthesized 48 kHz stereo seismic audio -> ", wavPath

    for f in 0..<totalFrames:
      let sec = float32(f) / float32(fps)
      let ft0 = epochTime()
      let rf = expose(comp, f, cfg, finish = oidnFinish)
      writeFrame(rf, framesDir / ("frame_" & align($f, 4, '0')))
      if f mod 12 == 0 or f == totalFrames - 1:
        echo "Frame ", f + 1, "/", totalFrames, " (t=", formatFloat(sec, ffDecimal, 2), "s) in ",
             int((epochTime() - ft0) * 1000), " ms"

    let mp4Path = outDir / "arrakis_sand_disturbance.mp4"
    let ffCmd = "ffmpeg -y -framerate " & $fps & " -i " & framesDir & "/frame_%04d.ppm -i " & wavPath &
                " -c:v libx264 -pix_fmt yuv420p -crf 17 -preset medium -c:a aac -b:a 192k -shortest " & mp4Path
    echo "Encoding MP4: ", ffCmd
    let rc = execCmd(ffCmd)
    doAssert rc == 0, "ffmpeg failed with exit code " & $rc
    echo "Done! Live sand disturbance MP4 -> ", mp4Path
  else:
    echo "Unknown mode: ", mode
    quit(1)
