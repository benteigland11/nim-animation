## Verification suite for `sculpt/aov_comp` & `tools/sculpt_comp.py`:
## 1. Renders a 3D scene ONCE via `renderAovs` (320x180, 4 spp, foreground + distant background + sky)
##    and writes LIN1 AOV bundle into `build/ci_tmp/aov_comp_test/`.
## 2. Verifies exact `loadAovBundle` round-trip (`width`, `height`, `beauty`, `albedo`, `normal`,
##    valid finite `depth` with foreground < 20 m and sky >= `farSkyDepthM`).
## 3. Applies 3 distinct grades (`gradeNeutral`, `gradeDeepDusk`, `gradeHighContrastCinema`) from
##    the SAME AOVs in < 0.5 s total, asserting distinct outputs & LookDev `metrics.py` `nonfinite = 0`.
## 4. Verifies `tools/sculpt_comp.py` CLI (`--preset cinema --fog-density 0.02 --sky-gain 0.75,0.82,0.95 --meter --json`)
##    plus Nim-vs-Python grade parity and direct-light (`useMeshLights = false`) fallback.
import std/[json, math, monotimes, os, osproc, strutils, times, unittest]
import ../../src/media/png as pngDec
import ../../src/sculpt/[aov_comp, cinema]

const OutDir = "build/ci_tmp/aov_comp_test"

proc testSkyDome(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  let y = clamp(ray.rawVec3[1], 0.0'f32, 1.0'f32)
  let t = pow(y, 0.55'f32)
  let horizon = vec3(1.15'f32, 0.96'f32, 0.78'f32)
  let zenith = vec3(0.24'f32, 0.46'f32, 0.92'f32)
  [
    horizon[0] + (zenith[0] - horizon[0]) * t,
    horizon[1] + (zenith[1] - horizon[1]) * t,
    horizon[2] + (zenith[2] - horizon[2]) * t,
  ]

proc buildTestExposure(): Exposure =
  ## Clean outdoor-like 3D scene:
  ## - Ground slab
  ## - Foreground hero sphere & terracotta pedestal (~4 m from camera)
  ## - Distant slate monolith (~26 m from camera) to exercise depth-based Beer-Lambert fog
  ## - Open upper horizon revealing genuine physical sky pixels (`depth >= farSkyDepthM`)
  result = composeShot(
    tick = Tick(0),
    eye = worldPoint(0.0'f32, 1.45'f32, 5.2'f32),
    target = worldPoint(0.0'f32, 1.35'f32, -8.0'f32),
    fov = degrees(42.0'f32),
    near = metres(0.05'f32),
    far = metres(250.0'f32),
  )

  # Physical sky + warm low sun via path lighting
  let sunDir = unit(vec3(-0.62'f32, 0.34'f32, 0.70'f32))
  let sun = sunlight(Direction[World](sunDir), vec3(7.5'f32, 5.6'f32, 3.8'f32), degrees(1.2'f32))
  result.light.illuminate(sun, testSkyDome, bounces = 2)
  result.light.exposure = 1.0'f32
  result.light.vignette = 0.0'f32
  result.light.bloom = 0.0'f32

  let groundFinish = enamel(vec3(0.24'f32, 0.22'f32, 0.19'f32), roughness = 0.85'f32)
  let heroFinish = enamel(vec3(0.68'f32, 0.24'f32, 0.14'f32), roughness = 0.35'f32, coat = 0.4'f32)
  let accentFinish = enamel(vec3(0.82'f32, 0.64'f32, 0.30'f32), metal = 0.85'f32, roughness = 0.25'f32)
  let farTowerFinish = enamel(vec3(0.28'f32, 0.31'f32, 0.36'f32), roughness = 0.78'f32)

  assembly result.art, root():
    # Ground plane extending from foreground to distant midground
    part "ground", blockMesh(vec3(40.0'f32, 0.2'f32, 48.0'f32)), groundFinish, moveBy(0.0'f32, -0.1'f32, -14.0'f32)
    # Foreground hero pedestal + crimson ceramic sphere (~4.2 m from camera)
    part "hero_plinth", blockMesh(vec3(0.85'f32, 0.72'f32, 0.85'f32)), groundFinish, moveBy(-0.75'f32, 0.36'f32, 1.0'f32)
    part "hero_orb", ball(0.46'f32, 24, 16), heroFinish, moveBy(-0.75'f32, 1.18'f32, 1.0'f32)
    # Foreground brass cylinder (~4.5 m from camera)
    part "hero_brass", ball(0.32'f32, 20, 14), accentFinish, moveBy(0.65'f32, 0.32'f32, 0.7'f32)
    # Distant stone monolith (~26 m from camera)
    part "far_monolith", blockMesh(vec3(3.6'f32, 6.2'f32, 2.2'f32)), farTowerFinish, moveBy(2.8'f32, 3.1'f32, -21.0'f32)

proc meanAbsLinearDelta(a, b: seq[Vec3]): float64 =
  doAssert a.len == b.len and a.len > 0
  var sum = 0.0
  for i in 0 ..< a.len:
    for k in 0..2:
      sum += abs(float64(a[i][k]) - float64(b[i][k]))
  sum / float64(a.len * 3)

proc meanAbsPngDelta(pathA, pathB: string): float64 =
  let rawA = readFile(pathA)
  let rawB = readFile(pathB)
  let ra = pngDec.decodePngBytes(rawA.toOpenArrayByte(0, rawA.high))
  let rb = pngDec.decodePngBytes(rawB.toOpenArrayByte(0, rawB.high))
  doAssert ra.issues.len == 0 and rb.issues.len == 0
  let a = ra.value
  let b = rb.value
  doAssert a.width == b.width and a.height == b.height and a.channels == b.channels
  doAssert a.pixels.len == b.pixels.len and a.pixels.len > 0
  var sum = 0.0
  for i in 0 ..< a.pixels.len:
    sum += abs(float64(a.pixels[i]) - float64(b.pixels[i]))
  sum / float64(a.pixels.len)

suite "Studio Builder 2: Linear AOV Export & 1-Second Non-Destructive Comp/Grade":
  test "1. Single-pass renderAovs, LIN1 round-trip, 3 grades < 0.5s, LookDev metrics & Python CLI":
    if dirExists(OutDir):
      removeDir(OutDir)
    createDir(OutDir)

    # 1. Render ONCE via renderAovs (320x180, 4 spp, OIDN beauty denoise)
    let ex = buildTestExposure()
    let tRender0 = getMonoTime()
    let aovs = renderAovs(ex, width = 320, height = 180, samples = 4, denoiseBeauty = true)
    let renderMs = float64((getMonoTime() - tRender0).inNanoseconds) / 1_000_000.0
    echo "[test] renderAovs 320x180x4spp + OIDN: ", formatFloat(renderMs, ffDecimal, 1), " ms"

    check aovs.width == 320
    check aovs.height == 180
    check aovs.beauty.len == 320 * 180
    check aovs.albedo.len == 320 * 180
    check aovs.normal.len == 320 * 180
    check aovs.depth.len == 320 * 180
    check aovs.pieceId.len == 320 * 180

    # Save AOV bundle (LIN1 + manifest) & reload
    saveAovBundle(aovs, OutDir)
    check fileExists(OutDir / "beauty.lin")
    check fileExists(OutDir / "albedo.lin")
    check fileExists(OutDir / "normal.lin")
    check fileExists(OutDir / "depth.lin")
    check fileExists(OutDir / "aov_manifest.json")

    let loaded = loadAovBundle(OutDir)
    check loaded.width == aovs.width
    check loaded.height == aovs.height
    check loaded.farSkyDepthM == aovs.farSkyDepthM
    check loaded.beauty == aovs.beauty
    check loaded.albedo == aovs.albedo
    check loaded.normal == aovs.normal
    check loaded.depth == aovs.depth
    check loaded.pieceId == aovs.pieceId

    # Verify depth distribution: foreground (< 20 m), distant monolith (> 15 m & < farSky), sky (>= farSky)
    var fgCount = 0
    var farGeomCount = 0
    var skyCount = 0
    var nonZeroAlbedo = 0
    var nonZeroNormal = 0
    for i in 0 ..< loaded.depth.len:
      let d = loaded.depth[i]
      check isFinite(d)
      if d >= loaded.farSkyDepthM:
        inc skyCount
      else:
        check d > 0.0'f32
        if d < 20.0'f32: inc fgCount
        if d > 15.0'f32: inc farGeomCount
      if loaded.albedo[i][0] + loaded.albedo[i][1] + loaded.albedo[i][2] > 0.01'f32:
        inc nonZeroAlbedo
      if length(loaded.normal[i]) > 0.5'f32:
        inc nonZeroNormal

    echo "[test] depth distribution: fg(<20m)=", fgCount, " farGeom(>15m)=", farGeomCount,
      " sky(>=", loaded.farSkyDepthM, ")=", skyCount
    check fgCount > 1000
    check farGeomCount > 100
    check skyCount > 1000
    check nonZeroAlbedo > 1000
    check nonZeroNormal > 1000

    # 2. Run 3 distinct grades from the SAME AOVs in < 0.5 s total
    let gNeutral = gradeNeutral()
    let gDusk = gradeDeepDusk()
    let gCinema = gradeHighContrastCinema()

    let neutralPng = OutDir / "grade_neutral.png"
    let neutralLin = OutDir / "grade_neutral.lin"
    let duskPng = OutDir / "grade_dusk.png"
    let duskLin = OutDir / "grade_dusk.lin"
    let cinemaPng = OutDir / "grade_cinema.png"
    let cinemaLin = OutDir / "grade_cinema.lin"

    let tGrade0 = getMonoTime()
    saveGradedOutput(loaded, gNeutral, neutralPng, neutralLin)
    saveGradedOutput(loaded, gDusk, duskPng, duskLin)
    saveGradedOutput(loaded, gCinema, cinemaPng, cinemaLin)
    let threeGradesMs = float64((getMonoTime() - tGrade0).inNanoseconds) / 1_000_000.0
    echo "[test] 3 grades (comp + PNG + LIN1) total: ", formatFloat(threeGradesMs, ffDecimal, 2), " ms"

    check threeGradesMs < 500.0
    for p in [neutralPng, neutralLin, duskPng, duskLin, cinemaPng, cinemaLin]:
      check fileExists(p)
      check getFileSize(p) > 100

    # Verify all 3 grades produce measurably distinct outputs
    let dNeutralDusk = meanAbsPngDelta(neutralPng, duskPng)
    let dNeutralCinema = meanAbsPngDelta(neutralPng, cinemaPng)
    let dDuskCinema = meanAbsPngDelta(duskPng, cinemaPng)
    echo "[test] 8-bit mean pixel deltas: neutral<->dusk=", formatFloat(dNeutralDusk, ffDecimal, 2),
      " neutral<->cinema=", formatFloat(dNeutralCinema, ffDecimal, 2),
      " dusk<->cinema=", formatFloat(dDuskCinema, ffDecimal, 2)
    check dNeutralDusk > 5.0
    check dNeutralCinema > 3.0
    check dDuskCinema > 5.0

    # Also verify pure in-memory applyCompGrade delta & speed
    let (linN, _) = applyCompGrade(loaded, gNeutral)
    let (linD, _) = applyCompGrade(loaded, gDusk)
    check meanAbsLinearDelta(linN, linD) > 0.02

    # 3. Verify departments/lookdev/metrics.py on all 3 graded .lin outputs with nonfinite == 0
    for pair in [(neutralPng, neutralLin), (duskPng, duskLin), (cinemaPng, cinemaLin)]:
      let (outStr, code) = execCmdEx(
        "python3 departments/lookdev/metrics.py frame " &
        quoteShell(pair[0]) & " --linear " & quoteShell(pair[1])
      )
      check code == 0
      let mj = parseJson(outStr)
      check mj.hasKey("linear")
      check mj["linear"]["nonfinite"].getInt() == 0
      check mj["linear"]["width"].getInt() == 320
      check mj["linear"]["height"].getInt() == 180

    # 4. Verify tools/sculpt_comp.py CLI with preset + fog + sky-gain + --meter + --json
    let cliPng = OutDir / "cli_grade.png"
    let cliCmd =
      "python3 tools/sculpt_comp.py " & quoteShell(OutDir) &
      " --out " & quoteShell(cliPng) &
      " --preset cinema --fog-density 0.02 --sky-gain 0.75,0.82,0.95 --meter --json"
    let (cliOut, cliCode) = execCmdEx(cliCmd)
    if cliCode != 0:
      echo "[test] sculpt_comp.py failed:\n", cliOut
    check cliCode == 0
    check fileExists(cliPng)
    check getFileSize(cliPng) > 100
    let cliJson = parseJson(cliOut)
    check cliJson["ok"].getBool() == true
    check cliJson["width"].getInt() == 320
    check cliJson["height"].getInt() == 180
    check cliJson["preset"].getStr() == "cinema"
    check cliJson.hasKey("metrics")
    check cliJson["metrics"]["linear"]["nonfinite"].getInt() == 0
    echo "[test] sculpt_comp.py grade_ms=", cliJson["grade_ms"].getFloat(),
      " elapsed_ms=", cliJson["elapsed_ms"].getFloat()

    # 5. Verify Nim vs Python parity on exact same preset (`cinema`)
    let pyCinemaPng = OutDir / "py_cinema.png"
    let (_, pyCode) = execCmdEx(
      "python3 tools/sculpt_comp.py " & quoteShell(OutDir) &
      " --out " & quoteShell(pyCinemaPng) & " --preset cinema --json"
    )
    check pyCode == 0
    let parityDelta = meanAbsPngDelta(cinemaPng, pyCinemaPng)
    echo "[test] Nim vs Python exact preset parity mean 8-bit delta: ", formatFloat(parityDelta, ffDecimal, 4)
    check parityDelta < 0.5

  test "2. Direct-light (useMeshLights = false) fallback populates all AOVs cleanly":
    var ex = composeShot(
      tick = Tick(0),
      eye = worldPoint(0.0'f32, 1.0'f32, 3.2'f32),
      target = worldPoint(0.0'f32, 0.5'f32, 0.0'f32),
      fov = degrees(40.0'f32),
    )
    assembly ex.art, root():
      part "cube", blockMesh(vec3(1.0'f32, 1.0'f32, 1.0'f32)), enamel(vec3(0.5'f32, 0.3'f32, 0.2'f32)), moveBy(0.0'f32, 0.5'f32, 0.0'f32)
    let aovs = renderAovs(ex, width = 96, height = 54, samples = 2, denoiseBeauty = true)
    check aovs.width == 96
    check aovs.height == 54
    let (lin, img) = applyCompGrade(aovs, gradeAlpineCrisp())
    check lin.len == 96 * 54
    check img.rgba.len == 96 * 54

  test "3. applyCompGradeToLight transfers CompGrade onto Studio and matches develop":
    var light = atelier()
    light.exposure = 1.0'f32
    let g = gradeCandlelight()
    light.applyCompGradeToLight(g)
    check light.gradeActive
    check abs(light.exposure - pow(2.0'f32, g.exposureStops)) < 1e-5'f32
    check light.gradeLift == g.lift
    check light.gradeGamma == g.gamma
    check light.gradeGain == g.gain
    check abs(light.gradeContrast - g.contrast) < 1e-6'f32
    check abs(light.gradeSaturation - g.saturation) < 1e-6'f32
    check abs(light.bloom - g.bloomStrength) < 1e-6'f32
    check abs(light.gradeBloomThreshold - g.bloomThreshold) < 1e-6'f32
    check abs(light.vignette - g.vignette) < 1e-6'f32
    check light.film == fmAgX

    # Verify native `develop` matches `applyCompGrade` (without CA/vignette/exposure which live in tracer)
    var gSimple = g
    gSimple.exposureStops = 0.0'f32
    gSimple.vignette = 0.0'f32
    gSimple.bloomStrength = 0.0'f32
    gSimple.chromaAberration = 0.0'f32
    var img = Image(width: 8, height: 8, rgba: newSeq[Vec4](64))
    var bundle = AovBundle(width: 8, height: 8, beauty: newSeq[Vec3](64), farSkyDepthM: DefaultFarSkyDepthM)
    for i in 0 ..< 64:
      let r = float32(i mod 8) * 0.14'f32 + 0.02'f32
      let gr = float32(i div 8) * 0.11'f32 + 0.03'f32
      let b = 0.05'f32 + 0.08'f32 * float32((i * 3) mod 7)
      img.rgba[i] = [r, gr, b, 1.0'f32]
      bundle.beauty[i] = [r, gr, b]
    let (_, refImg) = applyCompGrade(bundle, gSimple)
    img.develop(0.0'f32, film = fmAgX, gradeActive = true,
                gradeLift = gSimple.lift, gradeGamma = gSimple.gamma,
                gradeGain = gSimple.gain, gradeContrast = gSimple.contrast,
                gradeSaturation = gSimple.saturation, bloomThreshold = gSimple.bloomThreshold)
    for i in 0 ..< 64:
      for k in 0..2:
        check abs(img.rgba[i][k] - refImg.rgba[i][k]) < 1e-5'f32
