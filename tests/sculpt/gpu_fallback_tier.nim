## Verification suite for Wave A1:
## 1. Repo-local OIDN library auto-probing & LD_LIBRARY_PATH backward compatibility (`sculpt/denoise`)
## 2. 3-tier GPU fallback cascade: Vulkan+HIP -> Vulkan+CPU-OIDN -> CPU Embree (`sculpt/compose`)
## 3. One-call linear frame grading `gradeLinearFrame` with and without `depthM` (`sculpt/aov_comp`)
## 4. Optional `useGpu = true` dispatch + clean CPU fallback across `renderPlayblast`,
##    `renderTurntable`, and `renderAovs` in both CPU and `-d:sculptDevelopment -d:animWithGl` builds.
import std/[math, os, strutils, tempfiles, unittest]
import ../../src/sculpt/[compose, studio_pipeline, aov_comp]
import ../../src/sculpt/denoise as oidn

proc buildTinyComposedScene(): ComposedScene =
  let boxMesh = blockMesh(vec3(0.6'f32, 0.6'f32, 0.6'f32), metres(0.02'f32))
  composeScene("gpu_fallback_tiny"):
    look lookOvercastStudio()
    set:
      yard size = 10.0, surroundings = false
    layer:
      ex.art.put(root(), "hero_cube", boxMesh, paintCrimson(), moveBy(0'f32, 0.3'f32, 0'f32))
    cameras:
      cut "main", at = secs(0.0), eye = (1.6, 1.0, 2.2), aim = (0.0, 0.3, 0.0), mm = 35, fstop = 8.0

proc buildTinyExposure(): Exposure =
  result = composeShot(
    tick = Tick(0),
    eye = worldPoint(0.0'f32, 1.2'f32, 3.6'f32),
    target = worldPoint(0.0'f32, 0.6'f32, -4.0'f32),
    fov = degrees(40.0'f32),
    near = metres(0.05'f32),
    far = metres(120.0'f32),
  )
  let sunDir = unit(vec3(-0.5'f32, 0.6'f32, 0.6'f32))
  let sun = sunlight(Direction[World](sunDir), vec3(6.0'f32, 5.2'f32, 4.4'f32), degrees(1.5'f32))
  result.light.illuminate(sun, overcastCloudSky, bounces = 1)
  let floorFin = enamel(vec3(0.25'f32, 0.25'f32, 0.25'f32), roughness = 0.85'f32)
  let orbFin = enamel(vec3(0.70'f32, 0.20'f32, 0.16'f32), roughness = 0.35'f32)
  result.art.put(root(), "ground", blockMesh(vec3(16.0'f32, 0.2'f32, 16.0'f32)), floorFin, moveBy(0'f32, -0.1'f32, -2.0'f32))
  result.art.put(root(), "hero_orb", ball(0.45'f32, 16, 12), orbFin, moveBy(0'f32, 0.45'f32, 0.0'f32))

suite "Wave A1: OIDN Auto-Probe, 3-Tier GPU Fallback & Tooling GPU Dispatch":
  test "1. OIDN auto-probes repo-local build/oidn-*/lib and respects LD_LIBRARY_PATH":
    # Auto-probe repo-local build/oidn-*/lib even when LD_LIBRARY_PATH is empty
    let localLib = oidn.findOidnLibrary(ldLibraryPath = "")
    check localLib.len > 0
    if dirExists("build/oidn-2.5.1.x86_64.linux/lib"):
      check "oidn-2.5.1" in localLib
      check fileExists(localLib)
      check oidn.oidnHasHipModule(localLib)

    # Verify LD_LIBRARY_PATH override wins when it contains libOpenImageDenoise.so.2
    let tmpDir = createTempDir("oidn_probe_test_", "")
    defer: removeDir(tmpDir)
    let customDir = tmpDir / "custom_oidn"
    createDir(customDir)
    let customSo = customDir / "libOpenImageDenoise.so.2"
    writeFile(customSo, "")
    let resolvedOverride = oidn.findOidnLibrary(searchRoots = @[tmpDir], ldLibraryPath = customDir)
    check resolvedOverride == expandFilename(customSo)

    # Verify preference ordering across synthetic build/oidn-*/lib dirs:
    # HIP-equipped build beats non-HIP build; newer version beats older version.
    let vOld = tmpDir / "build" / "oidn-2.3.0.x86_64.linux" / "lib"
    let vNewNoHip = tmpDir / "build" / "oidn-2.6.0.x86_64.linux" / "lib"
    let vMidHip = tmpDir / "build" / "oidn-2.5.1.x86_64.linux" / "lib"
    createDir(vOld)
    createDir(vNewNoHip)
    createDir(vMidHip)
    writeFile(vOld / "libOpenImageDenoise.so.2", "")
    writeFile(vNewNoHip / "libOpenImageDenoise.so.2", "")
    writeFile(vMidHip / "libOpenImageDenoise.so.2", "")
    writeFile(vMidHip / "libOpenImageDenoise_device_hip.so.2.5.1", "")

    let cands = oidn.oidnLibraryCandidates(searchRoots = @[tmpDir], ldLibraryPath = "")
    check cands.len >= 4
    check cands[0] == expandFilename(vMidHip / "libOpenImageDenoise.so.2")
    check cands[1] == expandFilename(vNewNoHip / "libOpenImageDenoise.so.2")
    check cands[2] == expandFilename(vOld / "libOpenImageDenoise.so.2")
    check "libOpenImageDenoise.so.2" in cands

    # Verify real OIDN library loads cleanly and CPU denoise executes
    let loaded = oidn.loadedOidnLibraryPath()
    check loaded.len > 0
    var img = Image(width: 8, height: 8, rgba: newSeq[Vec4](64))
    var guides = Guides(albedo: newSeq[Vec3](64), normal: newSeq[Vec3](64))
    for i in 0 ..< 64:
      img.rgba[i] = [0.25'f32, 0.35'f32, 0.45'f32, 1.0'f32]
      guides.albedo[i] = [0.5'f32, 0.5'f32, 0.5'f32]
      guides.normal[i] = [0.0'f32, 1.0'f32, 0.0'f32]
    oidn.denoise(img, guides)
    for i in 0 ..< 64:
      check isFinite(img.rgba[i][0]) and isFinite(img.rgba[i][1]) and isFinite(img.rgba[i][2])

  test "2. 3-tier RenderTier fallback cascade logic and error classification":
    # Error classification
    check isHipOidnError("No OIDN HIP device named 7900 XTX. Distribution packages often omit the HIP module.")
    check isHipOidnError("OIDN: out of memory")
    check isHipOidnError("GPU buffer sharing failed validation for image 0")
    check isHipOidnError("HIP RT filter unavailable")
    check not isHipOidnError("Discrete GPU unavailable: 7900 XTX")
    check not isHipOidnError("CAP001: GPU delivery requires -d:sculptDevelopment -d:animWithGl")
    check not isHipOidnError("Vulkan vkCreateDevice failed")
    check not isHipOidnError("EGL display initialization failed")

    # Path A: Tier 1 succeeds -> rtGpuHip
    var calls: seq[string]
    let nA = executeTierCascade(
      tryTier1 = proc(): int = calls.add("t1"); 3,
      tryTier2 = proc(): int = calls.add("t2"); 2,
      runTier3 = proc(): int = calls.add("t3"); 1,
    )
    check nA == 3
    check lastRenderTier() == rtGpuHip
    check calls == @["t1"]

    # Path B: Tier 1 raises HIP OIDN error -> steps down to Tier 2 -> rtGpuCpuOidn
    calls.setLen(0)
    var cleanedT1 = false
    let nB = executeTierCascade(
      tryTier1 = proc(): int =
        calls.add("t1")
        raise newException(IOError, "No OIDN HIP device named 7900 XTX"),
      tryTier2 = proc(): int = calls.add("t2"); 5,
      runTier3 = proc(): int = calls.add("t3"); 1,
      onTier1Fail = proc() = cleanedT1 = true,
    )
    check nB == 5
    check cleanedT1
    check lastRenderTier() == rtGpuCpuOidn
    check calls == @["t1", "t2"]

    # Path C: Tier 1 raises Discrete GPU / Vulkan error -> skips Tier 2 -> Tier 3 (rtCpu)
    calls.setLen(0)
    let nC = executeTierCascade(
      tryTier1 = proc(): int =
        calls.add("t1")
        raise newException(IOError, "Discrete GPU unavailable: 7900 XTX"),
      tryTier2 = proc(): int = calls.add("t2"); 5,
      runTier3 = proc(): int = calls.add("t3"); 7,
    )
    check nC == 7
    check lastRenderTier() == rtCpu
    check calls == @["t1", "t3"]

    # Path D: Tier 1 raises HIP error -> Tier 2 raises Vulkan error -> Tier 3 (rtCpu)
    calls.setLen(0)
    var cleanedT2 = false
    let nD = executeTierCascade(
      tryTier1 = proc(): int =
        calls.add("t1")
        raise newException(IOError, "No OIDN HIP device named 7900 XTX"),
      tryTier2 = proc(): int =
        calls.add("t2")
        raise newException(IOError, "Vulkan device lost"),
      runTier3 = proc(): int = calls.add("t3"); 9,
      onTier2Fail = proc() = cleanedT2 = true,
    )
    check nD == 9
    check cleanedT2
    check lastRenderTier() == rtCpu
    check calls == @["t1", "t2", "t3"]

    # Path E: allowTier1 = false starts at Tier 2 -> rtGpuCpuOidn
    calls.setLen(0)
    let nE = executeTierCascade(
      tryTier1 = proc(): int = calls.add("t1"); 1,
      tryTier2 = proc(): int = calls.add("t2"); 4,
      runTier3 = proc(): int = calls.add("t3"); 0,
      allowTier1 = false,
    )
    check nE == 4
    check lastRenderTier() == rtGpuCpuOidn
    check calls == @["t2"]

  test "3. gradeLinearFrame grades linear Images with and without depthM":
    const W = 16
    const H = 12
    const N = W * H
    # Image with depthM + labels: top half sky (depth = 0, label = 0), bottom half far geometry (depth = 40 m)
    var imgWithDepth = Image(
      width: W, height: H,
      rgba: newSeq[Vec4](N),
      depthM: newSeq[float32](N),
      labels: newSeq[uint32](N),
    )
    for y in 0 ..< H:
      for x in 0 ..< W:
        let i = y * W + x
        imgWithDepth.rgba[i] = [0.60'f32, 0.55'f32, 0.50'f32, 1.0'f32]
        if y < H div 2:
          imgWithDepth.depthM[i] = 0.0'f32
          imgWithDepth.labels[i] = 0'u32
        else:
          imgWithDepth.depthM[i] = 40.0'f32
          imgWithDepth.labels[i] = 1'u32

    let neutral = gradeLinearFrame(imgWithDepth, gradeNeutral())
    let dusk = gradeLinearFrame(imgWithDepth, gradeDeepDusk())
    check neutral.width == W and neutral.height == H
    check dusk.width == W and dusk.height == H
    check neutral.rgba.len == N and dusk.rgba.len == N

    # Deep dusk darkens sky and shifts distant geometry toward cool indigo fog
    var skyDelta = 0.0'f32
    var geomDelta = 0.0'f32
    for y in 0 ..< H:
      for x in 0 ..< W:
        let i = y * W + x
        for k in 0 .. 2:
          check isFinite(neutral.rgba[i][k]) and neutral.rgba[i][k] >= 0.0'f32
          check isFinite(dusk.rgba[i][k]) and dusk.rgba[i][k] >= 0.0'f32
        let d = abs(neutral.rgba[i][0] - dusk.rgba[i][0]) +
                abs(neutral.rgba[i][1] - dusk.rgba[i][1]) +
                abs(neutral.rgba[i][2] - dusk.rgba[i][2])
        if y < H div 2: skyDelta += d
        else: geomDelta += d
    check skyDelta > 1.0'f32
    check geomDelta > 1.0'f32

    # Image without depthM or labels
    var imgNoDepth = Image(width: W, height: H, rgba: newSeq[Vec4](N))
    for i in 0 ..< N:
      imgNoDepth.rgba[i] = [0.22'f32, 0.22'f32, 0.22'f32, 1.0'f32]
    let baseNoDepth = gradeLinearFrame(imgNoDepth, gradeNeutral())
    var brightGrade = gradeNeutral()
    brightGrade.exposureStops = 1.2'f32
    let brightNoDepth = gradeLinearFrame(imgNoDepth, brightGrade)
    check brightNoDepth.rgba[N div 2][0] > baseNoDepth.rgba[N div 2][0] + 0.05'f32

  test "4. renderPlayblast, renderTurntable, and renderAovs with useGpu = true fall back cleanly":
    let outDir = "build/ci_tmp/wave_a1_gpu_dispatch_test"
    if dirExists(outDir):
      removeDir(outDir)
    createDir(outDir)
    defer:
      if dirExists(outDir):
        removeDir(outDir)

    let sc = buildTinyComposedScene()
    var pbStyle = defaultPlayblastStyle()
    pbStyle.width = 96
    pbStyle.height = 54
    pbStyle.samples = 1
    let pbFrames = renderPlayblast(
      sc, [0], outDir / "playblast",
      style = pbStyle,
      useGpu = true,
      gpuDevice = "NONEXISTENT_SANDBOX_GPU",
    )
    check pbFrames.len == 1
    check fileExists(pbFrames[0])
    check getFileSize(pbFrames[0]) > 100

    let cubeMesh = blockMesh(vec3(0.4'f32, 0.4'f32, 0.4'f32), metres(0.02'f32))
    let tt = renderTurntable(
      "tiny_cube",
      proc(art: var Sculpture) =
        art.put(root(), "cube", cubeMesh, paintCrimson(), moveBy(0'f32, 0.2'f32, 0'f32)),
      outDir / "turntable",
      anglesDeg = [0'f32],
      rigs = [ttOvercast],
      width = 96,
      height = 72,
      samples = 1,
      writeLinear = true,
      useGpu = true,
      gpuDevice = "NONEXISTENT_SANDBOX_GPU",
    )
    check tt.frames.len == 1
    check tt.linearFiles.len == 1
    check fileExists(tt.frames[0]) and getFileSize(tt.frames[0]) > 100
    check fileExists(tt.linearFiles[0]) and getFileSize(tt.linearFiles[0]) > 100

    let ex = buildTinyExposure()
    let aovs = renderAovs(
      ex, width = 96, height = 54, samples = 1,
      denoiseBeauty = true,
      useGpu = true,
      gpuDevice = "NONEXISTENT_SANDBOX_GPU",
    )
    check aovs.width == 96 and aovs.height == 54
    check aovs.beauty.len == 96 * 54
    check aovs.albedo.len == 96 * 54
    check aovs.normal.len == 96 * 54
    check aovs.depth.len == 96 * 54
    for i in 0 ..< aovs.beauty.len:
      check isFinite(aovs.beauty[i][0]) and isFinite(aovs.beauty[i][1]) and isFinite(aovs.beauty[i][2])

  when defined(sculptDevelopment) and defined(animWithGl):
    test "5. renderGpuStills and renderGpuMovie fall back cleanly to Tier-3 CPU when GPU unavailable":
      let outDir = "build/ci_tmp/wave_a1_gpu_compose_test"
      if dirExists(outDir):
        removeDir(outDir)
      createDir(outDir)
      defer:
        if dirExists(outDir):
          removeDir(outDir)

      let sc = buildTinyComposedScene()
      let nStills = sc.renderGpuStills(
        outDir / "stills", [0],
        device = "NONEXISTENT_SANDBOX_GPU",
        width = 48, height = 28, samples = 1, workers = 4,
      )
      check nStills == 1
      check lastRenderTier() == rtCpu
      check fileExists(outDir / "stills" / "0" / "01" / "0000.ppm")

      let nMovie = sc.renderGpuMovie(
        outDir / "movie", 0, 1,
        device = "NONEXISTENT_SANDBOX_GPU",
        width = 48, height = 28, samples = 1, workers = 4,
      )
      check nMovie == 1
      check lastRenderTier() == rtCpu
      check fileExists(outDir / "movie" / "0000.ppm")
