## Verification suite for Wave C1:
## 1. Depth-Aware Tile-Max (`tileSize = 16`) VectorBlur (synthetic + real `renderAovs` motion vectors).
## 2. Scene-Linear LPE Split AOVs (`diffuse`, `specular`, `emission`) non-destructive relighting in < 50 ms.
## 3. Anti-Aliased Lightweight Cryptomatte (`idManifest` + `cryptoIds`/`cryptoWeights` + `extractPieceMask`)
##    and full `saveAovBundle`/`loadAovBundle` round-trip.
## 4. `tools/sculpt_comp.py` CLI (`--vector-blur`, `--emission-gain`, `--isolate-piece`, `--isolate-gain`,
##    `--meter`, `--json`) + exact Nim-vs-Python linear parity.
import std/[json, math, monotimes, os, osproc, strutils, tables, times, unittest]
import ../../src/sculpt/[aov_comp, cinema]

const OutDir = "build/ci_tmp/wave_c1_test"

proc testSkyDome(eye: Point[World], ray: Direction[World], tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  let y = clamp(ray.rawVec3[1], 0.0'f32, 1.0'f32)
  [0.14'f32 + 0.08'f32 * y, 0.16'f32 + 0.10'f32 * y, 0.22'f32 + 0.16'f32 * y]

proc buildRelightScene(boxOffsetX: float32 = 0.0'f32): Exposure =
  ## Clean controlled 3D stage containing:
  ## - Matte diffuse back wall (`bg_wall`, metal = 0, roughness = 0.9)
  ## - Glowing emissive lamp (`hero_lamp`, glow = (6, 4.5, 2.5))
  ## - Glossy metal ball (`chrome_ball`, metal = 0.98, roughness = 0.12)
  ## - Named hero cube (`hero_box`, displaced horizontally by `boxOffsetX` for velocity AOV test)
  result = composeShot(
    tick = Tick(0),
    eye = worldPoint(0.0'f32, 1.2'f32, 5.4'f32),
    target = worldPoint(0.0'f32, 1.0'f32, 0.0'f32),
    fov = degrees(38.0'f32),
    near = metres(0.05'f32),
    far = metres(100.0'f32),
  )

  let sunDir = unit(vec3(-0.45'f32, 0.58'f32, 0.68'f32))
  let sun = sunlight(Direction[World](sunDir), vec3(4.5'f32, 4.2'f32, 3.8'f32), degrees(2.0'f32))
  result.light.illuminate(sun, testSkyDome, bounces = 2)
  result.light.exposure = 1.0'f32
  result.light.vignette = 0.0'f32
  result.light.bloom = 0.0'f32

  let wallFinish = enamel(vec3(0.55'f32, 0.53'f32, 0.50'f32), metal = 0.0'f32, roughness = 0.92'f32)
  let lampFinish = enamel(vec3(0.0'f32, 0.0'f32, 0.0'f32), metal = 0.0'f32, roughness = 0.9'f32,
                          glow = vec3(6.0'f32, 4.5'f32, 2.5'f32))
  let metalFinish = enamel(vec3(0.88'f32, 0.84'f32, 0.78'f32), metal = 0.98'f32, roughness = 0.12'f32)
  let boxFinish = enamel(vec3(0.28'f32, 0.52'f32, 0.74'f32), metal = 0.0'f32, roughness = 0.65'f32)

  assembly result.art, root():
    part "bg_wall", blockMesh(vec3(14.0'f32, 8.0'f32, 0.4'f32)), wallFinish, moveBy(0.0'f32, 1.5'f32, -3.2'f32)
    part "hero_lamp", ball(0.42'f32, 20, 14), lampFinish, moveBy(-1.45'f32, 1.15'f32, -0.4'f32)
    part "chrome_ball", ball(0.48'f32, 24, 16), metalFinish, moveBy(1.35'f32, 1.05'f32, -0.2'f32)
    part "hero_box", blockMesh(vec3(0.85'f32, 0.85'f32, 0.85'f32)), boxFinish, moveBy(boxOffsetX, 0.95'f32, 0.9'f32)

proc meanRgbForPiece(pixels: seq[Vec3], pieceIds: seq[int32], targetPid: int32): tuple[count: int, mean: Vec3] =
  var acc = [0.0, 0.0, 0.0]
  var cnt = 0
  for i, pid in pieceIds:
    if pid == targetPid:
      acc[0] += float64(pixels[i][0])
      acc[1] += float64(pixels[i][1])
      acc[2] += float64(pixels[i][2])
      inc cnt
  if cnt > 0:
    result = (cnt, [float32(acc[0] / float64(cnt)), float32(acc[1] / float64(cnt)), float32(acc[2] / float64(cnt))])

proc findPieceId(manifest: Table[int32, string], name: string): int32 =
  let target = name.strip(leading = true, trailing = false, chars = {'/'})
  for k, v in manifest:
    if v.strip(leading = true, trailing = false, chars = {'/'}) == target:
      return k
  return -1'i32

suite "Wave C1: Velocity AOV, Tile-Max VectorBlur, LPE Split AOVs & Lightweight Cryptomatte":
  test "1. Depth-Aware Tile-Max VectorBlur smears moving fg box >= 6px while leaving static bg untouched":
    const w = 160
    const h = 96
    const n = w * h
    var bundle = AovBundle(
      width: w,
      height: h,
      beauty: newSeq[Vec3](n),
      depth: newSeq[float32](n),
      velocity: newSeq[array[2, float32]](n),
      farSkyDepthM: DefaultFarSkyDepthM,
    )

    # Static background wall (depth = 12 m, velocity = (0, 0), cool blue-grey)
    let bgCol = [0.15'f32, 0.25'f32, 0.65'f32]
    let fgCol = [0.95'f32, 0.12'f32, 0.08'f32]
    for y in 0 ..< h:
      for x in 0 ..< w:
        let idx = y * w + x
        bundle.beauty[idx] = bgCol
        bundle.depth[idx] = 12.0'f32
        bundle.velocity[idx] = [0.0'f32, 0.0'f32]

    # Moving foreground box (x in 56..95, y in 28..67, depth = 4 m, velocity = (18, 0) px/frame)
    for y in 28 .. 67:
      for x in 56 .. 95:
        let idx = y * w + x
        bundle.beauty[idx] = fgCol
        bundle.depth[idx] = 4.0'f32
        bundle.velocity[idx] = [18.0'f32, 0.0'f32]

    var baseGrade = defaultCompGrade()
    baseGrade.bloomStrength = 0.0'f32
    baseGrade.vignette = 0.0'f32
    baseGrade.vectorBlurShutter = 0.0'f32

    var blurGrade = baseGrade
    blurGrade.vectorBlurShutter = 0.5'f32

    let (linBase, _) = applyCompGrade(bundle, baseGrade)
    let (linBlur, _) = applyCompGrade(bundle, blurGrade)

    # Measure horizontal smear width across the right vertical edge of the box (around x = 95, y = 48)
    let row = 48
    var smearedRightEdgePx = 0
    for x in 86 .. 106:
      let p = linBlur[row * w + x]
      # A smeared pixel blends between bgCol[0]=0.15 and fgCol[0]=0.95
      if p[0] > bgCol[0] + 0.03'f32 and p[0] < fgCol[0] - 0.03'f32:
        inc smearedRightEdgePx
    var smearedLeftEdgePx = 0
    for x in 46 .. 66:
      let p = linBlur[row * w + x]
      if p[0] > bgCol[0] + 0.03'f32 and p[0] < fgCol[0] - 0.03'f32:
        inc smearedLeftEdgePx

    echo "[test1] VectorBlur smeared edge widths (px): left=", smearedLeftEdgePx, " right=", smearedRightEdgePx
    check smearedRightEdgePx >= 6
    check smearedLeftEdgePx >= 6

    # Assert unoccluded static background pixels are completely untouched (delta < 1e-4)
    # Check both distant tiles AND static background pixels in the same neighbor-max band
    # outside the 4.5px horizontal sweep (x >= 103, x <= 48, and rows above/below box y <= 25 / y >= 70).
    var maxBgDelta = 0.0'f32
    for y in 0 ..< h:
      for x in 0 ..< w:
        let inVerticalBand = y >= 28 and y <= 67
        let inSweepX = x >= 50 and x <= 102
        if not (inVerticalBand and inSweepX):
          let idx = y * w + x
          for k in 0 .. 2:
            maxBgDelta = max(maxBgDelta, abs(linBlur[idx][k] - linBase[idx][k]))
    echo "[test1] max unoccluded static background delta: ", formatFloat(maxBgDelta, ffScientific, 3)
    check maxBgDelta < 1e-4'f32

    # Bonus depth-occlusion check: sharp static foreground pillar in front of moving background
    var occBundle = AovBundle(
      width: w,
      height: h,
      beauty: newSeq[Vec3](n),
      depth: newSeq[float32](n),
      velocity: newSeq[array[2, float32]](n),
      farSkyDepthM: DefaultFarSkyDepthM,
    )
    for y in 0 ..< h:
      for x in 0 ..< w:
        let idx = y * w + x
        occBundle.beauty[idx] = [0.2'f32, 0.8'f32, 0.2'f32]
        occBundle.depth[idx] = 14.0'f32
        occBundle.velocity[idx] = [18.0'f32, 0.0'f32]
    for y in 24 .. 72:
      for x in 68 .. 92:
        let idx = y * w + x
        occBundle.beauty[idx] = [0.9'f32, 0.9'f32, 0.1'f32]
        occBundle.depth[idx] = 3.0'f32
        occBundle.velocity[idx] = [0.0'f32, 0.0'f32]

    let (occBase, _) = applyCompGrade(occBundle, baseGrade)
    let (occBlur, _) = applyCompGrade(occBundle, blurGrade)
    var maxStaticFgDelta = 0.0'f32
    for y in 24 .. 72:
      for x in 68 .. 92:
        let idx = y * w + x
        for k in 0 .. 2:
          maxStaticFgDelta = max(maxStaticFgDelta, abs(occBlur[idx][k] - occBase[idx][k]))
    echo "[test1] max static foreground occlusion delta (moving bg behind static fg): ",
      formatFloat(maxStaticFgDelta, ffScientific, 3)
    check maxStaticFgDelta < 1e-4'f32

  test "2. LPE Split AOVs relight emission/specular/diffuse independently in < 50ms & default matches beauty":
    let exPrev = buildRelightScene(boxOffsetX = -0.35'f32)
    let exCur = buildRelightScene(boxOffsetX = 0.0'f32)

    let aovs = renderAovs(
      exCur, width = 200, height = 112, samples = 4,
      denoiseBeauty = true,
      prevExposure = exPrev,
      hasPrev = true,
    )

    let n = aovs.width * aovs.height
    check aovs.diffuse.len == n
    check aovs.specular.len == n
    check aovs.emission.len == n
    check aovs.velocity.len == n

    # Verify exact energy conservation: beauty == diffuse + specular + emission
    var maxEnergyErr = 0.0'f32
    for i in 0 ..< n:
      for k in 0 .. 2:
        let recon = aovs.diffuse[i][k] + aovs.specular[i][k] + aovs.emission[i][k]
        maxEnergyErr = max(maxEnergyErr, abs(recon - aovs.beauty[i][k]))
    echo "[test2] max |beauty - (diffuse + specular + emission)|: ", formatFloat(maxEnergyErr, ffScientific, 3)
    check maxEnergyErr < 1e-5'f32

    # Verify real motion vector AOV populated via temporal.computeMotionVectors
    let pidBox = findPieceId(aovs.idManifest, "hero_box")
    let pidWall = findPieceId(aovs.idManifest, "bg_wall")
    let pidLamp = findPieceId(aovs.idManifest, "hero_lamp")
    let pidMetal = findPieceId(aovs.idManifest, "chrome_ball")
    check pidBox >= 0
    check pidWall >= 0
    check pidLamp >= 0
    check pidMetal >= 0

    var boxVxSum = 0.0
    var boxCount = 0
    var wallMaxV = 0.0'f32
    for i in 0 ..< n:
      if aovs.pieceId[i] == pidBox:
        boxVxSum += float64(aovs.velocity[i][0])
        inc boxCount
      elif aovs.pieceId[i] == pidWall:
        wallMaxV = max(wallMaxV, hypot(aovs.velocity[i][0], aovs.velocity[i][1]))
    check boxCount > 100
    let boxMeanVx = boxVxSum / float64(boxCount)
    echo "[test2] renderAovs motion vectors: hero_box mean vx=", formatFloat(boxMeanVx, ffDecimal, 2),
      " px/frame, bg_wall max |v|=", formatFloat(wallMaxV, ffScientific, 2)
    check boxMeanVx > 5.0
    check wallMaxV < 1e-3'f32

    # Verify default (1,1,1) LPE gains match beauty bit-for-bit
    var neutralGrade = defaultCompGrade()
    neutralGrade.bloomStrength = 0.0'f32
    neutralGrade.vignette = 0.0'f32

    let t0 = getMonoTime()
    let (linNeutral, _) = applyCompGrade(aovs, neutralGrade)

    var emGrade = neutralGrade
    emGrade.emissionGain = vec3(3.0'f32, 3.0'f32, 3.0'f32)
    let (linEm, _) = applyCompGrade(aovs, emGrade)

    var specGrade = neutralGrade
    specGrade.specularGain = vec3(2.5'f32, 2.5'f32, 2.5'f32)
    let (linSpec, _) = applyCompGrade(aovs, specGrade)
    let elapsedMs = float64((getMonoTime() - t0).inNanoseconds) / 1_000_000.0
    echo "[test2] 3 LPE relight grades elapsed: ", formatFloat(elapsedMs, ffDecimal, 2), " ms"
    check elapsedMs < 50.0

    # Default (1,1,1) reproduces beauty bit-for-bit
    check linNeutral == aovs.beauty

    # emissionGain = (3,3,3) boosts emissive lamp strongly while leaving diffuse wall unchanged
    let lampBase = meanRgbForPiece(linNeutral, aovs.pieceId, pidLamp)
    let lampBoost = meanRgbForPiece(linEm, aovs.pieceId, pidLamp)
    let wallBase = meanRgbForPiece(linNeutral, aovs.pieceId, pidWall)
    let wallAfterEm = meanRgbForPiece(linEm, aovs.pieceId, pidWall)
    check lampBase.count > 50
    check wallBase.count > 500
    let lampRatio = (lampBoost.mean[0] + lampBoost.mean[1] + lampBoost.mean[2]) /
                    max(1e-5'f32, lampBase.mean[0] + lampBase.mean[1] + lampBase.mean[2])
    let wallEmDelta = max(abs(wallAfterEm.mean[0] - wallBase.mean[0]),
                      max(abs(wallAfterEm.mean[1] - wallBase.mean[1]),
                          abs(wallAfterEm.mean[2] - wallBase.mean[2])))
    echo "[test2] emissionGain=3x: lamp brightness ratio=", formatFloat(lampRatio, ffDecimal, 3),
      " diffuse wall delta=", formatFloat(wallEmDelta, ffScientific, 3)
    check lampRatio > 2.4'f32
    check wallEmDelta < 1e-3'f32

    # specularGain = 2.5x boosts glossy chrome ball strongly while barely affecting matte wall
    let metalBase = meanRgbForPiece(linNeutral, aovs.pieceId, pidMetal)
    let metalBoost = meanRgbForPiece(linSpec, aovs.pieceId, pidMetal)
    let wallAfterSpec = meanRgbForPiece(linSpec, aovs.pieceId, pidWall)
    let metalRatio = (metalBoost.mean[0] + metalBoost.mean[1] + metalBoost.mean[2]) /
                     max(1e-5'f32, metalBase.mean[0] + metalBase.mean[1] + metalBase.mean[2])
    let wallSpecRatio = (wallAfterSpec.mean[0] + wallAfterSpec.mean[1] + wallAfterSpec.mean[2]) /
                        max(1e-5'f32, wallBase.mean[0] + wallBase.mean[1] + wallBase.mean[2])
    echo "[test2] specularGain=2.5x: chrome_ball ratio=", formatFloat(metalRatio, ffDecimal, 3),
      " matte wall ratio=", formatFloat(wallSpecRatio, ffDecimal, 3)
    check metalRatio > 2.2'f32
    check wallSpecRatio < 1.25'f32

  test "3. Cryptomatte idManifest, anti-aliased extractPieceMask, isolateGain & save/load round-trip":
    if dirExists(OutDir):
      removeDir(OutDir)
    createDir(OutDir)

    let exPrev = buildRelightScene(boxOffsetX = -0.35'f32)
    let exCur = buildRelightScene(boxOffsetX = 0.0'f32)
    let aovs = renderAovs(
      exCur, width = 200, height = 112, samples = 4,
      denoiseBeauty = true,
      prevExposure = exPrev,
      hasPrev = true,
    )

    saveAovBundle(aovs, OutDir)
    check fileExists(OutDir / "velocity.lin")
    check fileExists(OutDir / "diffuse.lin")
    check fileExists(OutDir / "specular.lin")
    check fileExists(OutDir / "emission.lin")
    check fileExists(OutDir / "crypto.bin")
    check fileExists(OutDir / "aov_manifest.json")

    let manifestJson = parseJson(readFile(OutDir / "aov_manifest.json"))
    check manifestJson.hasKey("idManifest")

    let loaded = loadAovBundle(OutDir)
    check loaded.width == aovs.width
    check loaded.height == aovs.height
    check loaded.velocity == aovs.velocity
    check loaded.diffuse == aovs.diffuse
    check loaded.specular == aovs.specular
    check loaded.emission == aovs.emission
    check loaded.cryptoIds == aovs.cryptoIds
    check loaded.cryptoWeights == aovs.cryptoWeights
    check loaded.idManifest == aovs.idManifest

    let mask = extractPieceMask(loaded, "hero_box")
    check mask.len == loaded.width * loaded.height

    var interiorCount = 0
    var exteriorCount = 0
    var edgeCount = 0
    for m in mask:
      check m >= 0.0'f32 and m <= 1.0'f32
      if m >= 0.9999'f32: inc interiorCount
      elif m <= 0.0001'f32: inc exteriorCount
      else: inc edgeCount

    echo "[test3] hero_box Cryptomatte mask: interior(1.0)=", interiorCount,
      " edge(0<m<1)=", edgeCount, " exterior(0.0)=", exteriorCount
    check interiorCount > 200
    check exteriorCount > 1000
    check edgeCount > 20

    # Verify isolateGain = (2.0, 0.5, 0.5) tints ONLY hero_box
    var baseGrade = defaultCompGrade()
    baseGrade.bloomStrength = 0.0'f32
    baseGrade.vignette = 0.0'f32

    var isoGrade = baseGrade
    isoGrade.isolatePrefix = "hero_box"
    isoGrade.isolateGain = vec3(2.0'f32, 0.5'f32, 0.5'f32)

    let (linBase, _) = applyCompGrade(loaded, baseGrade)
    let (linIso, _) = applyCompGrade(loaded, isoGrade)

    var maxExtDelta = 0.0'f32
    var maxIntErr = 0.0'f32
    for i in 0 ..< mask.len:
      let m = mask[i]
      if m == 0.0'f32:
        for k in 0 .. 2:
          maxExtDelta = max(maxExtDelta, abs(linIso[i][k] - linBase[i][k]))
      elif m >= 0.9999'f32:
        maxIntErr = max(maxIntErr, abs(linIso[i][0] - linBase[i][0] * 2.0'f32))
        maxIntErr = max(maxIntErr, abs(linIso[i][1] - linBase[i][1] * 0.5'f32))
        maxIntErr = max(maxIntErr, abs(linIso[i][2] - linBase[i][2] * 0.5'f32))

    echo "[test3] isolateGain=(2,0.5,0.5): max exterior delta=", formatFloat(maxExtDelta, ffScientific, 3),
      " max interior gain err=", formatFloat(maxIntErr, ffScientific, 3)
    check maxExtDelta < 1e-6'f32
    check maxIntErr < 1e-5'f32

    # Also test fallback to pieceId when cryptoIds is empty
    var noCrypto = loaded
    noCrypto.cryptoIds = @[]
    noCrypto.cryptoWeights = @[]
    let fallbackMask = extractPieceMask(noCrypto, "hero_box")
    var fbOnes = 0
    for m in fallbackMask:
      if m == 1.0'f32: inc fbOnes
    check fbOnes > 200

  test "4. tools/sculpt_comp.py CLI runs VectorBlur + LPE + Cryptomatte isolate with Nim parity & nonfinite=0":
    check dirExists(OutDir)
    let loaded = loadAovBundle(OutDir)

    let outPng = OutDir / "cli_wave_c1.png"
    let outLin = OutDir / "cli_wave_c1.lin"
    let cmd =
      "python3 tools/sculpt_comp.py " & quoteShell(OutDir) &
      " --out " & quoteShell(outPng) &
      " --out-lin " & quoteShell(outLin) &
      " --vector-blur 0.5" &
      " --emission-gain 2.0,1.5,1.0" &
      " --isolate-piece hero_box" &
      " --isolate-gain 1.5,1.0,1.0" &
      " --meter --json"
    let (cliOut, cliCode) = execCmdEx(cmd)
    if cliCode != 0:
      echo "[test4] sculpt_comp.py failed:\n", cliOut
    check cliCode == 0
    check fileExists(outPng)
    check fileExists(outLin)

    let cliJson = parseJson(cliOut)
    check cliJson["ok"].getBool() == true
    check cliJson["has_velocity"].getBool() == true
    check cliJson["has_lpe"].getBool() == true
    check cliJson["has_crypto"].getBool() == true
    check cliJson.hasKey("metrics")
    check cliJson["metrics"]["linear"]["nonfinite"].getInt() == 0
    echo "[test4] sculpt_comp.py grade_ms=", cliJson["grade_ms"].getFloat(),
      " nonfinite=", cliJson["metrics"]["linear"]["nonfinite"].getInt()

    # Exact Nim-vs-Python linear parity check across ALL new features combined
    var nimGrade = defaultCompGrade()
    nimGrade.vectorBlurShutter = 0.5'f32
    nimGrade.emissionGain = vec3(2.0'f32, 1.5'f32, 1.0'f32)
    nimGrade.isolatePrefix = "hero_box"
    nimGrade.isolateGain = vec3(1.5'f32, 1.0'f32, 1.0'f32)
    let (nimLin, _) = applyCompGrade(loaded, nimGrade)
    let pyLin = readLin1(outLin)
    check pyLin.pixels.len == nimLin.len

    var maxDiff = 0.0'f32
    for i in 0 ..< nimLin.len:
      for k in 0 .. 2:
        maxDiff = max(maxDiff, abs(nimLin[i][k] - pyLin.pixels[i][k]))
    echo "[test4] Nim vs Python combined VectorBlur+LPE+Cryptomatte max linear delta: ",
      formatFloat(maxDiff, ffScientific, 3)
    check maxDiff < 1e-4'f32
