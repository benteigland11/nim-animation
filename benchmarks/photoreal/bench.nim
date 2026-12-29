## Canonical 5-shot Photorealism Benchmark Suite (Gate P0 -> P5).
## Renders linear float32 RGB (.lin), lossless PNG (.png), and semantic passes
## (.ids, .depth, .json) plus a machine-readable bench_run.json manifest.
import std/[os, strutils, math, monotimes, times, json]
import sculpt
import sculpt/cinema
import sculpt/denoise
import sculpt/temporal
import media/png as pngOut
import output/api as outApi
import examples/sculpt/wetstone
import examples/sculpt/portrait
import examples/outskirts/light as officeLight
import examples/outskirts/records as recScene

proc saveLin(image: Image, path: string) =
  let n = image.width.int * image.height.int
  var buf = newString(12 + n * 12)
  buf[0] = 'L'; buf[1] = 'I'; buf[2] = 'N'; buf[3] = '1'
  var w = image.width
  var h = image.height
  copyMem(addr buf[4], addr w, 4)
  copyMem(addr buf[8], addr h, 4)
  var pos = 12
  for i in 0..<n:
    var rgb = [image.rgba[i][0], image.rgba[i][1], image.rgba[i][2]]
    copyMem(addr buf[pos], addr rgb[0], 12)
    pos += 12
  writeFile(path, buf)

proc savePasses(frame: RenderedFrame, stem: string) =
  discard outApi.saveIds(frame.image, stem & ".ids")
  discard outApi.saveDepth(frame.image, stem & ".depth")
  var counts = newSeq[int](frame.names.len + 1)
  for label in frame.image.labels: inc counts[label]
  var records = newJArray()
  for i, name in frame.names:
    let span = frame.sources[i]
    records.add %*{"label": i + 1, "path": string(name), "pixels": counts[i + 1],
                   "file": span.path, "line": span.line, "column": span.column}
  let meta = %*{"tick": int64(frame.tick), "width": frame.image.width, "height": frame.image.height,
                "backgroundPixels": counts[0], "triangles": frame.faces, "pieces": records}
  writeFile(stem & ".json", $meta & "\n")

# Standard 24-patch ColorChecker linear sRGB reflectances (BabelColor / X-Rite D65 reference)
const MacbethPatches: array[24, tuple[name: string, rgb: Vec3]] = [
  ("dark_skin",      [0.171'f32, 0.082'f32, 0.056'f32]),
  ("light_skin",     [0.546'f32, 0.305'f32, 0.220'f32]),
  ("blue_sky",       [0.120'f32, 0.205'f32, 0.340'f32]),
  ("foliage",        [0.105'f32, 0.145'f32, 0.054'f32]),
  ("blue_flower",    [0.230'f32, 0.215'f32, 0.440'f32]),
  ("bluish_green",   [0.132'f32, 0.510'f32, 0.405'f32]),
  ("orange",         [0.715'f32, 0.200'f32, 0.026'f32]),
  ("purplish_blue",  [0.068'f32, 0.095'f32, 0.390'f32]),
  ("moderate_red",   [0.530'f32, 0.088'f32, 0.112'f32]),
  ("purple",         [0.110'f32, 0.044'f32, 0.140'f32]),
  ("yellow_green",   [0.345'f32, 0.500'f32, 0.052'f32]),
  ("orange_yellow",  [0.785'f32, 0.365'f32, 0.028'f32]),
  ("blue",           [0.036'f32, 0.052'f32, 0.320'f32]),
  ("green",          [0.068'f32, 0.315'f32, 0.072'f32]),
  ("red",            [0.445'f32, 0.038'f32, 0.042'f32]),
  ("yellow",         [0.840'f32, 0.575'f32, 0.015'f32]),
  ("magenta",        [0.480'f32, 0.088'f32, 0.310'f32]),
  ("cyan",           [0.012'f32, 0.245'f32, 0.380'f32]),
  ("white_95",       [0.890'f32, 0.890'f32, 0.880'f32]),
  ("neutral_8",      [0.590'f32, 0.590'f32, 0.590'f32]),
  ("neutral_65",     [0.360'f32, 0.360'f32, 0.360'f32]),
  ("neutral_5",      [0.195'f32, 0.195'f32, 0.195'f32]),
  ("neutral_35",     [0.090'f32, 0.090'f32, 0.090'f32]),
  ("black_2",        [0.031'f32, 0.031'f32, 0.031'f32]),
]

material oakBenchTop:
  base:
    albedo = vec3(0.24, 0.145, 0.078)
    roughness = 0.52
    metal = 0.0
    coat = 0.22
    coatRoughness = 0.14
  field:
    let grain = fbm3(vec3(local[0] * 3.5'f32, local[1] * 18'f32, local[2] * 28'f32), 4, seed = 19'u32)
    let ring = sin(local[2] * 62'f32 + 3.2'f32 * grain) * 0.5'f32 + 0.5'f32
    let pores = valueNoise3(local * 140'f32, seed = 73'u32)
  surface:
    albedo = albedo * (0.76'f32 + 0.38'f32 * ring + 0.06'f32 * pores)
    roughness = clamp(roughness + 0.12'f32 * (1'f32 - ring) + 0.05'f32 * pores, 0.28'f32, 0.82'f32)
  relief(eps = 0.0012'f32):
    0.00055'f32 * ring + 0.00018'f32 * pores

proc colorcheckerShot*(t: Tick, kdwarf: bool, bounces = 2, spectralP1 = false): Exposure =
  result = composeShot(t, worldPoint(0.0, 0.34, 1.38), worldPoint(0.0, 0.17, -0.05), degrees(28))
  result.light = meshLights(bounces)
  result.light.bloom = 0.035'f32
  result.light.focus = 1.36'f32
  result.light.aperture = 0.003'f32
  result.light.stratifyLens = true
  if spectralP1:
    result.light.spectral = true
    result.light.film = fmAgX
    result.light.halation = 0.045'f32

  let keyPanel = patch(1, 1, proc(u, v: float32): Point[Local] =
    localPoint((u - 0.5'f32) * 0.72'f32, (v - 0.5'f32) * 0.72'f32, 0))
  let fillPanel = patch(1, 1, proc(u, v: float32): Point[Local] =
    localPoint((u - 0.5'f32) * 0.90'f32, (v - 0.5'f32) * 0.80'f32, 0))

  # Matched normal luminance (~10.5), contrasting spectral illuminant profiles:
  # K-dwarf amber-gold (~4200 K) + pale slate fill vs pure G2V white (~5778 K)
  let keyGlow = if kdwarf: vec3(15.2, 8.6, 3.6) else: vec3(10.6, 10.5, 10.2)
  let fillGlow = if kdwarf: vec3(0.95, 1.35, 1.85) else: vec3(1.15, 1.25, 1.42)
  let keyKelvin = if spectralP1: (if kdwarf: 4200.0'f32 else: 5778.0'f32) else: 0'f32
  let keyMat = enamel(vec3(0, 0, 0), metal = 0, glow = keyGlow, emitterKelvin = keyKelvin)
  let fillMat = enamel(vec3(0, 0, 0), metal = 0, glow = fillGlow)
  let backdrop = enamel(vec3(0.11, 0.11, 0.115), metal = 0, roughness = 0.92)
  let frameMat = enamel(vec3(0.025, 0.025, 0.027), metal = 0, roughness = 0.85)
  let greyMat = enamel(vec3(0.18, 0.18, 0.18), metal = 0, roughness = 0.78)
  let chromeMat = enamel(vec3(0.92, 0.91, 0.89), metal = 1.0, roughness = 0.04)
  let glassMat = enamel(vec3(0.96, 0.985, 0.975), metal = 0.0, roughness = 0.02,
                        refract = 1.0, ior = 1.52,
                        abbe = (if spectralP1: 42.0'f32 else: 0'f32),
                        filmThicknessNm = (if spectralP1: 95.0'f32 else: 0'f32),
                        filmIor = 1.38'f32)

  let sph = ball(0.072, 48, 32)
  let patchTile = blockMesh(vec3(0.056, 0.056, 0.006))

  assembly result.art, root():
    part "table", blockMesh(vec3(2.4, 0.08, 1.8)), oakBenchTop(), moveBy(0, -0.04, 0.0)
    part "backwall", blockMesh(vec3(2.8, 1.8, 0.08)), backdrop, moveBy(0, 0.86, -0.78)
    part "keyLight", keyPanel, keyMat, moveBy(-0.82, 0.92, 0.72) * yaw(degrees(-42).toRadians) * pitch(degrees(32).toRadians)
    part "fillLight", fillPanel, fillMat, moveBy(0.98, 0.56, 0.65) * yaw(degrees(52).toRadians) * pitch(degrees(18).toRadians)
    # Macbeth board tilted slightly back at z = -0.22
    group "macbeth", moveBy(0, 0.19, -0.22) * pitch(degrees(-8).toRadians):
      part "board", blockMesh(vec3(0.42, 0.295, 0.014)), frameMat, moveBy(0, 0, -0.008)
    # Reference spheres on tabletop (y = radius = 0.072)
    part "sphere_grey", sph, greyMat, moveBy(-0.24, 0.072, 0.18)
    part "sphere_chrome", sph, chromeMat, moveBy(0.0, 0.072, 0.20)
    part "sphere_glass", sph, glassMat, moveBy(0.24, 0.072, 0.18)

  let boardMount = root().child("macbeth", moveBy(0, 0.19, -0.22) * pitch(degrees(-8).toRadians))
  for idx, p in MacbethPatches:
    let col = idx mod 6
    let row = idx div 6
    let px = (float32(col) - 2.5'f32) * 0.064'f32
    let py = (1.5'f32 - float32(row)) * 0.064'f32
    let m = enamel(p.rgb, metal = 0.0, roughness = 0.88)
    result.art.put(boardMount, "patch_" & p.name, patchTile, m, moveBy(px, py, 0.0))

proc runStill(name: string, shot: Composition, frameIdx: int, cfg: Take, outDir: string,
              useOidn: bool, capMorning: bool, bloom: float32, film: FilmEmulsion,
              halation, grain: float32, manifest: var JsonNode) =
  let t0 = getMonoTime()
  var linearCopy: Image
  let fin: LinearFinish = proc(image: var Image, guides: Guides) =
    if capMorning:
      officeLight.sensor(image, true)
    linearCopy = image
    if useOidn:
      image.denoise(guides)
  let rendered = shot.expose(frameIdx, cfg, linearOutput = true, finish = fin)
  let elapsedMs = (getMonoTime() - t0).inMilliseconds
  let stem = outDir / name
  saveLin(linearCopy, stem & ".lin")
  var disp = rendered.image
  disp.develop(bloom, film = film, halation = halation, grain = grain, grainSeed = uint32(frameIdx + 1) * 7919'u32)
  let pngIssues = pngOut.savePng(disp, stem & ".png")
  if pngIssues.len > 0: raise newException(IOError, pngIssues[0].message)
  var passFrame = rendered
  passFrame.image = disp
  savePasses(passFrame, stem)
  manifest["shots"][name] = %*{
    "kind": "still",
    "width": cfg.width,
    "height": cfg.height,
    "spp": cfg.samples,
    "render_ms": elapsedMs,
    "triangles": rendered.faces,
    "parts": rendered.names.len,
    "png": stem & ".png",
    "lin": stem & ".lin",
  }
  echo "[bench] ", name, " ", cfg.width, "x", cfg.height, " spp=", cfg.samples,
       " ", rendered.faces, " tris ", elapsedMs, " ms"

proc main() =
  let args = commandLineParams()
  if args.len != 11:
    quit "usage: bench outDir shots width spp portraitSpp portraitCells portraitHair motionFrames motionSpp bounces workers", 2
  let outDir = args[0]
  let shotList = args[1].split(',')
  let width = parseInt(args[2])
  let spp = parseInt(args[3])
  let portraitSpp = parseInt(args[4])
  let portraitCells = parseInt(args[5])
  let portraitHair = parseInt(args[6])
  let motionFrames = parseInt(args[7])
  let motionSpp = parseInt(args[8])
  let bounces = parseInt(args[9])
  let workers = parseInt(args[10])
  createDir(outDir)

  let stage = getEnv("BENCH_STAGE", "p0").toLowerAscii()
  let spectralP1 = stage != "p0"
  let temporalP2 = stage in ["p2", "p3", "p4", "p5"]
  let filmMode = if spectralP1: fmAgX else: fmAcesLegacy
  var manifest = %*{"stage": stage, "shots": newJObject()}

  for s in shotList:
    case s.strip()
    of "colorchecker":
      let cfg = take(width = width, height = width * 9 div 16, samples = spp, workers = workers, slices = 1)
      runStill("bench_colorchecker_kdwarf",
        proc(t: Tick): Exposure = colorcheckerShot(t, kdwarf = true, bounces = bounces, spectralP1 = spectralP1),
        0, cfg, outDir, useOidn = false, capMorning = false, bloom = 0.035'f32,
        film = filmMode, halation = (if spectralP1: 0.045'f32 else: 0'f32), grain = 0'f32, manifest = manifest)
      runStill("bench_colorchecker_g2v",
        proc(t: Tick): Exposure = colorcheckerShot(t, kdwarf = false, bounces = bounces, spectralP1 = spectralP1),
        0, cfg, outDir, useOidn = false, capMorning = false, bloom = 0.035'f32,
        film = filmMode, halation = (if spectralP1: 0.045'f32 else: 0'f32), grain = 0'f32, manifest = manifest)
    of "wetstone":
      let cfg = take(width = width, height = width * 9 div 16, samples = spp, workers = workers, slices = 1)
      runStill("bench_wetstone",
        proc(t: Tick): Exposure =
          result = wetstone(t, bounces = bounces)
          if spectralP1:
            result.light.spectral = true
            result.light.film = fmAgX
            result.light.halation = 0.055'f32,
        48, cfg, outDir, useOidn = false, capMorning = false, bloom = 0.05'f32,
        film = filmMode, halation = (if spectralP1: 0.055'f32 else: 0'f32), grain = 0'f32, manifest = manifest)
    of "portrait":
      let pWidth = max(320, (width * 2 div 3) and not 15)
      let cfg = take(width = pWidth, height = pWidth * 5 div 4, samples = portraitSpp, workers = workers, slices = 1)
      runStill("bench_portrait",
        proc(t: Tick): Exposure =
          result = portrait(t, cells = portraitCells, hairStrands = portraitHair, bounces = bounces)
          if spectralP1:
            result.light.spectral = true
            result.light.film = fmAgX
            result.light.halation = 0.035'f32
            result.light.grain = 0.008'f32
            for p in result.art.pieces.mitems:
              let nmStr = string(p.id)
              if nmStr.endsWith("/head"):
                p.finish.melanin = 0.055'f32
                p.finish.hemoglobin = 0.024'f32
                p.finish.oxygenSat = 0.78'f32
              elif nmStr.endsWith("_cornea"):
                p.finish.abbe = 56.0'f32
                p.finish.filmThicknessNm = 85.0'f32
                p.finish.filmIor = 1.34'f32
              elif nmStr.endsWith("keyBox"):
                p.finish.emitterKelvin = 5200.0'f32
              elif nmStr.endsWith("rimBack"):
                p.finish.emitterKelvin = 3600.0'f32,
        0, cfg, outDir, useOidn = false, capMorning = false, bloom = 0.012'f32,
        film = filmMode, halation = (if spectralP1: 0.035'f32 else: 0'f32),
        grain = (if spectralP1: 0.008'f32 else: 0'f32), manifest = manifest)
    of "window_volume":
      let h240 = width * 5 div 12
      let cfg = take(width = width, height = h240, samples = spp, workers = workers, slices = 1)
      let baseShot = officeLight.litOffice(morning = true, bounces = bounces)
      let shot: Composition = proc(t: Tick): Exposure =
        result = baseShot(t)
        if spectralP1:
          result.light.spectral = true
          result.light.sunKelvin = 4200.0'f32
          result.light.film = fmAgX
          result.light.halation = 0.05'f32
      runStill("bench_window_volume", shot, 0, cfg, outDir,
        useOidn = true, capMorning = true, bloom = 0.075'f32,
        film = filmMode, halation = (if spectralP1: 0.05'f32 else: 0'f32),
        grain = (if spectralP1: 0.006'f32 else: 0'f32), manifest = manifest)
    of "motion":
      let seqDir = outDir / "bench_motion"
      createDir(seqDir)
      let t0 = getMonoTime()
      var framePaths = newJArray()
      var firstLin = ""
      var totalTris = 0
      let startFrame = 96
      var tHist: TemporalHistory
      for i in 0..<motionFrames:
        let fIdx = startFrame + i
        let cfg = take(width = width, height = width * 5 div 12, samples = motionSpp, workers = workers, slices = 1)
        let motShot: Composition = proc(t: Tick): Exposure =
          result = recScene.records(t)
          if spectralP1:
            result.light.spectral = true
            result.light.sunKelvin = 4200.0'f32
            result.light.film = fmAgX
        var linCopy: Image
        let curTick = Tick(int64(fIdx) * 2000'i64)
        let curSceneForMv = if temporalP2: motShot(curTick).art else: Sculpture()
        let fin: LinearFinish = proc(image: var Image, g: Guides) =
          for c in image.rgba.mitems:
            for k in 0..2: c[k] = min(15'f32, c[k])
          if temporalP2:
            accumulateTemporal(tHist, curSceneForMv, image, g, maxHistory = 6, varianceGamma = 1.25'f32)
          linCopy = image
          image.denoise(g)
        let rendered = expose(motShot, fIdx, cfg, linearOutput = true, finish = fin)
        if i == 0:
          firstLin = seqDir / "frame_0000.lin"
          saveLin(linCopy, firstLin)
          totalTris = rendered.faces
        var disp = rendered.image
        disp.develop(0.081'f32, film = filmMode, halation = (if spectralP1: 0.10'f32 else: 0'f32))
        let pngPath = seqDir / ("frame_" & align($i, 4, '0') & ".png")
        let issues = pngOut.savePng(disp, pngPath)
        if issues.len > 0: raise newException(IOError, issues[0].message)
        framePaths.add %pngPath
      let elapsedMs = (getMonoTime() - t0).inMilliseconds
      manifest["shots"]["bench_motion"] = %*{
        "kind": "sequence",
        "width": width,
        "height": width * 5 div 12,
        "spp": motionSpp,
        "frame_count": motionFrames,
        "start_frame": startFrame,
        "render_ms": elapsedMs,
        "triangles": totalTris,
        "first_lin": firstLin,
        "frames": framePaths,
      }
      echo "[bench] bench_motion ", motionFrames, "f @ ", width, "x", width * 5 div 12,
           " spp=", motionSpp, " ", elapsedMs, " ms"
    else:
      quit "Unknown benchmark shot: " & s, 2

  writeFile(outDir / "bench_run.json", $manifest & "\n")

main()
