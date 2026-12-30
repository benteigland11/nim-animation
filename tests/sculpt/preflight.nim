## Comprehensive tests for `sculpt/preflight` zero-ray-tracing scene preflight auditor.
## Verifies:
## 1. Clean `composeScene` room + mug + actor passes `auditScene` with `ok == true`, `errorCount == 0`,
##    `elapsedMs < 1000.0`, valid `toJson`, and readable `formatReport`.
## 2. Below-floor sinking piece (`y = -0.15`) triggers `BELOW_FLOOR` with exact mm depth.
## 3. Emissive softbox placed directly between camera and subject triggers `LIGHT_CARD_IN_FRAME`.
## 4. High-density dust puff (`density = 2.0`, radius `1.0` -> tau = 4.0 > 1.5) triggers `OPAQUE_VOLUME_TAU`
##    for both `ex.light.air.puff` and `HeterogeneousVolume`.
## 5. Off-screen camera aimed away from hero triggers `SUBJECT_OFF_SCREEN`.
## 6. `renderPreviewFrames` writes 2 low-res pure-Nim PNGs + valid `audit.json` into `/tmp/preflight_test_out`.
## 7. Lighting & albedo realism (`CARTOON_ALBEDO_HIGH`, `FLAT_FRONTAL_KEY`, `LINEAR_TONEMAP_WARN`),
##    assembly interference (`ASSEMBLY_INTERFERENCE`), inverted normals (`INVERTED_NORMALS`), and
##    camera-below-floor (`CAMERA_BELOW_FLOOR`).
import std/[json, math, os, osproc, strutils, unittest]
import ../../src/media/png as pngDec
import sculpt/[compose, preflight, surface]

dualSurface preflightBokehSurface:
  emitRed = 18.0
  emitGreen = 12.0
  emitBlue = 5.0

architecturalRoom preflightSalon:
  size = (6.4, 7.2, 4.2)
  ceiling = ckGroinVault
  vaultBays = 2
  chandelier = false
  floor = fkWarmWalnut
  wall left: frenchArchWindows(count = 1, drapes = false, streetBackdrop = false)
  wall back: walnutBoiserie(mirror = false, sconces = false)

proc hasCode(issues: seq[PreflightIssue], code: string): bool =
  for iss in issues:
    if iss.code == code:
      return true
  false

proc findByCode(issues: seq[PreflightIssue], code: string): PreflightIssue =
  for iss in issues:
    if iss.code == code:
      return iss
  raise newException(KeyError, "Issue code not found: " & code)

suite "Wave 4A Scene Preflight Auditor":
  test "1. Clean composeScene room + mug + actor passes auditScene in < 1s":
    let salonSpec = preflightSalonSpec()
    var sc = composeScene("clean_cafe_preflight"):
      look lookGoldenHourSalon(wsLeft)
      set:
        room salonSpec, sunShaft = true, practicalLights = true
      hero:
        vessel "mug", at = (0.45, 0.78, 0.0)
      actors:
        actor "maya", at = (-0.55, 0.0, 0.15), facing = (0.45, 0.0, 0.0), outfit = ofBarista
      cameras:
        cut "wide", at = secs(0.0), eye = (0.0, 1.45, 3.4), aim = (0.0, 0.90, 0.0), mm = 28, fstop = 4.0

    let rep = auditScene(sc, sampleFrames = [0], fps = 24)
    let txt = formatReport(rep)
    echo txt

    check rep.ok
    check rep.errorCount == 0
    check rep.warnCount == 0
    check rep.elapsedMs < 1000.0
    check rep.frames.len == 1
    check rep.frames[0].pieceCount > 10
    check rep.frames[0].totalTris > 100
    check rep.frames[0].framing.shotName == "wide"
    check not rep.frames[0].framing.cameraBelowFloor
    check rep.frames[0].framing.subjectCoverageX > 0.05'f32
    check rep.frames[0].framing.subjectCoverageY > 0.05'f32
    check rep.frames[0].framing.lightCardIntrusions.len == 0
    check not hasCode(rep.issues, "BELOW_FLOOR")
    check not hasCode(rep.issues, "LIGHT_CARD_IN_FRAME")
    check not hasCode(rep.issues, "OPAQUE_VOLUME_TAU")
    check not hasCode(rep.issues, "SUBJECT_OFF_SCREEN")

    # JSON round-trip validation
    let j = rep.toJson()
    let parsed = parseJson($j)
    check parsed["sceneName"].getStr == "clean_cafe_preflight"
    check parsed["ok"].getBool == true
    check parsed["errorCount"].getInt == 0
    check parsed["frames"].len == 1
    check "PREFLIGHT PASS" in txt

  test "2. Deliberate below-floor sinking piece (y = -0.15) triggers BELOW_FLOOR with mm depth":
    let boxMesh = beveledBoxMesh(makeBox([0'f32, 0'f32, 0'f32], [0.30'f32, 0.30'f32, 0.30'f32], "crate"), 0.005'f32)
    var sc = composeScene("sinking_crate"):
      look lookOvercastStudio()
      set:
        yard size = 12.0
      layer:
        # Box half-height is 0.15; placing center at y = 0.0 puts bottom at y = -0.15 (-150 mm)
        ex.art.put(root(), "sunk_crate", boxMesh, enamel(vec3(0.35, 0.28, 0.22), metal = 0.1, roughness = 0.6))
      cameras:
        cut "main", at = secs(0.0), eye = (0.0, 1.2, 3.0), aim = (0.0, 0.2, 0.0), mm = 35

    let rep = auditScene(sc, sampleFrames = [0])
    check not rep.ok
    check rep.errorCount >= 1
    check hasCode(rep.issues, "BELOW_FLOOR")
    let iss = findByCode(rep.issues, "BELOW_FLOOR")
    check iss.severity == pfError
    check "sunk_crate" in iss.piece
    check "150.0 mm" in iss.message
    check "0.150" in iss.hint

  test "3. Deliberate emissive softbox between camera and subject triggers LIGHT_CARD_IN_FRAME":
    var sc = composeScene("softbox_intrusion"):
      look lookOvercastStudio()
      set:
        yard size = 12.0
      hero:
        vessel "mug", at = (0.0, 0.80, 0.0)
      layer:
        # Place bright emissive softbox directly between camera (z=3.0) and mug (z=0.0)
        ex.art.lightPanel(
          root(), "key_softbox",
          width = metres(1.2), height = metres(0.8),
          radiance = vec3(6.0, 5.8, 5.5),
          pose = moveBy(0.0, 0.95, 1.4),
        )
      cameras:
        cut "main", at = secs(0.0), eye = (0.0, 1.0, 3.0), aim = (0.0, 0.85, 0.0), mm = 35

    let rep = auditScene(sc, sampleFrames = [0])
    check hasCode(rep.issues, "LIGHT_CARD_IN_FRAME")
    let iss = findByCode(rep.issues, "LIGHT_CARD_IN_FRAME")
    check iss.severity == pfWarn
    check "key_softbox" in iss.piece
    check "Move light card outside camera frustum" in iss.hint
    check rep.frames[0].framing.lightCardIntrusions.len == 1
    check "key_softbox" in rep.frames[0].framing.lightCardIntrusions[0]

  test "4. High-density dust puff (density = 2.0, radius = 1.0 -> tau = 4.0) triggers OPAQUE_VOLUME_TAU":
    # 4a. Atmosphere puff (ex.light.air.puff)
    var scAir = composeScene("opaque_air_puff"):
      look lookIndustrialYard()
      set:
        yard size = 12.0
      hero:
        vessel "mug", at = (0.0, 0.80, 0.0)
      layer:
        ex.light.air = mist(
          worldPoint(-4, 0, -4), worldPoint(4, 4, 4),
          extinction = 0.0'f32, ambient = vec3(0.05, 0.05, 0.05),
          resolution = [16, 16, 16], step = metres(0.5),
        )
        ex.light.air.puff(worldPoint(0.0, 1.0, 0.0), metres(1.0), density = 2.0'f32)
      cameras:
        cut "main", at = secs(0.0), eye = (0.0, 1.1, 3.2), aim = (0.0, 0.8, 0.0), mm = 35

    let repAir = auditScene(scAir, sampleFrames = [0])
    check hasCode(repAir.issues, "OPAQUE_VOLUME_TAU")
    check abs(repAir.frames[0].maxEstimatedTau - 4.0'f32) < 0.05'f32
    let issAir = findByCode(repAir.issues, "OPAQUE_VOLUME_TAU")
    check issAir.severity == pfWarn
    check "calibratedDustDensity" in issAir.hint

    # 4b. HeterogeneousVolume (makeVolume with box radius 1.0 -> extent 2.0, majorant 2.0 -> tau = 4.0)
    var scVol = composeScene("opaque_hetero_vol"):
      look lookIndustrialYard()
      set:
        yard size = 12.0
      hero:
        vessel "mug", at = (0.0, 0.80, 0.0)
      fx:
        volume makeVolume("thick_dust", worldPoint(-1.0, 0.0, -1.0), worldPoint(1.0, 2.0, 1.0), majorant = 2.0'f32)
      cameras:
        cut "main", at = secs(0.0), eye = (0.0, 1.1, 3.2), aim = (0.0, 0.8, 0.0), mm = 35

    let repVol = auditScene(scVol, sampleFrames = [0])
    check hasCode(repVol.issues, "OPAQUE_VOLUME_TAU")
    check abs(repVol.frames[0].maxEstimatedTau - 4.0'f32) < 0.05'f32

  test "5. Off-screen camera aimed away from hero triggers SUBJECT_OFF_SCREEN":
    var sc = composeScene("offscreen_hero"):
      look lookOvercastStudio()
      set:
        yard size = 12.0
      hero:
        vessel "mug", at = (0.0, 0.80, 0.0)
      cameras:
        # Camera at z=3 looking toward +Z (completely away from mug at z=0)
        cut "wrong_way", at = secs(0.0), eye = (0.0, 1.2, 3.0), aim = (0.0, 1.2, 6.0), mm = 35

    let rep = auditScene(sc, sampleFrames = [0])
    check not rep.ok
    check rep.errorCount >= 1
    check hasCode(rep.issues, "SUBJECT_OFF_SCREEN")
    let iss = findByCode(rep.issues, "SUBJECT_OFF_SCREEN")
    check iss.severity == pfError
    check rep.frames[0].framing.subjectCoverageX == 0.0'f32
    check rep.frames[0].framing.subjectCoverageY == 0.0'f32

  test "6. renderPreviewFrames produces 2 fast low-res PNGs + audit.json in /tmp/preflight_test_out":
    let outDir = "/tmp/preflight_test_out"
    if dirExists(outDir):
      removeDir(outDir)

    var sc = composeScene("preview_export_scene"):
      look lookOvercastStudio()
      set:
        yard size = 12.0
      hero:
        vessel "mug", at = (0.0, 0.78, 0.0)
      cameras:
        cut "wide", at = secs(0.0), eye = (0.0, 1.2, 2.2), aim = (0.0, 0.8, 0.0), mm = 35, fstop = 4.0

    let pngs = renderPreviewFrames(sc, frames = [0, 6], outDir = outDir, width = 320, height = 180, samples = 2, fps = 24)
    check pngs.len == 2
    for p in pngs:
      check fileExists(p)
      let bytes = cast[seq[byte]](readFile(p))
      check bytes.len > 64
      check bytes[0..7] == @[137'u8, 80, 78, 71, 13, 10, 26, 10]
      let dec = pngDec.decodePngBytes(bytes)
      check dec.issues.len == 0
      check dec.value.width == 320 and dec.value.height == 180

    let auditPath = outDir / "audit.json"
    check fileExists(auditPath)
    let j = parseJson(readFile(auditPath))
    check j["sceneName"].getStr == "preview_export_scene"
    check j["ok"].getBool == true
    check j["frames"].len == 2

  test "7. Lighting & albedo realism + interference + inverted normals + camera-below-floor":
    # 7a. Blown-out linear albedo (0.95, 0.95, 0.95) + dead-on frontal key + fmAcesLegacy
    let cubeA = beveledBoxMesh(makeBox([0'f32, 0.30'f32, 0'f32], [0.40'f32, 0.40'f32, 0.40'f32], "cubeA"), 0.004'f32)
    let cubeB = beveledBoxMesh(makeBox([0.10'f32, 0.30'f32, 0'f32], [0.40'f32, 0.40'f32, 0.40'f32], "cubeB"), 0.004'f32)
    var flippedMesh = beveledBoxMesh(makeBox([0'f32, 0.30'f32, 0'f32], [0.20'f32, 0.20'f32, 0.20'f32], "inv"), 0.004'f32)
    for i in 0 ..< flippedMesh.normals.len:
      let n = flippedMesh.normals[i].rawVec3
      flippedMesh.normals[i] = Normal[Local](n * -1.0'f32)

    var ex = composeShot(Tick(0), worldPoint(0.0, 1.0, 3.0), worldPoint(0.0, 0.3, 0.0))
    # Sun aligned straight along -camForward (flat headlamp key) and low diffuseBounces = 1
    let toCam = unit(vec3(0.0, 1.0, 3.0) - vec3(0.0, 0.3, 0.0))
    ex.light.sun = makeSun(toCam, vec3(8.0, 8.0, 8.0))
    ex.light.useMeshLights = true
    ex.light.diffuseBounces = 1
    ex.light.film = fmAcesLegacy

    ex.art.put(root(), "washed_cube", cubeA, enamel(vec3(0.95, 0.95, 0.95), metal = 0.0, roughness = 0.5))
    ex.art.put(root(), "overlapping_cube", cubeB, enamel(vec3(0.25, 0.25, 0.25), metal = 0.0, roughness = 0.5))
    ex.art.put(root(), "inside_out_prop", flippedMesh, enamel(vec3(0.30, 0.30, 0.30), metal = 0.0, roughness = 0.5),
               moveBy(0.9, 0.0, 0.0))

    let fr = auditExposure(ex, frame = 0)
    check hasCode(fr.issues, "CARTOON_ALBEDO_HIGH")
    check hasCode(fr.issues, "FLAT_FRONTAL_KEY")
    check hasCode(fr.issues, "LINEAR_TONEMAP_WARN")
    check hasCode(fr.issues, "ASSEMBLY_INTERFERENCE")
    check hasCode(fr.issues, "INVERTED_NORMALS")

    let albedoIss = findByCode(fr.issues, "CARTOON_ALBEDO_HIGH")
    check albedoIss.severity == pfWarn
    check "srgb(" in albedoIss.hint

    let keyIss = findByCode(fr.issues, "FLAT_FRONTAL_KEY")
    check keyIss.severity == pfWarn
    check "45" in keyIss.hint and "fmAgX" in keyIss.hint

    # 7b. Camera below floor check
    var exLowCam = composeShot(Tick(0), worldPoint(0.0, -0.05, 2.0), worldPoint(0.0, 0.5, 0.0))
    exLowCam.art.put(root(), "prop", cubeA, enamel(vec3(0.3, 0.3, 0.3), metal = 0.0, roughness = 0.5))
    let frLow = auditExposure(exLowCam, frame = 0, floorY = 0.0'f32)
    check frLow.framing.cameraBelowFloor
    check hasCode(frLow.issues, "CAMERA_BELOW_FLOOR")

  test "8. Procedural cloud skies, applyPhysicalAtmosphere, and calibrated glass finishes":
    # Verify exact Environment ({.nimcall, gcsafe, raises: [].}) signature compatibility
    let skies: array[3, Environment] = [
      lateAfternoonCloudSky,
      overcastCloudSky,
      goldenSunsetCloudSky,
    ]
    let dirs = [
      worldDirection(0.0, 0.99, 0.14),
      worldDirection(0.95, 0.18, 0.25),
      worldDirection(-0.80, 0.40, 0.44),
      worldDirection(0.20, 0.32, -0.92),
      worldDirection(0.0, -0.40, 0.92),
    ]
    for skyFn in skies:
      var minLum = Inf.float32
      var maxLum = -Inf.float32
      for d in dirs:
        let c = skyFn(worldPoint(0.0, 1.5, 0.0), d, Tick(0))
        check isFinite(c)
        check c[0] >= 0'f32 and c[1] >= 0'f32 and c[2] >= 0'f32
        let lum = 0.2126'f32 * c[0] + 0.7152'f32 * c[1] + 0.0722'f32 * c[2]
        minLum = min(minLum, lum)
        maxLum = max(maxLum, lum)
      # Non-uniform sky/cloud contrast across elevations and azimuths
      check maxLum - minLum > 0.15'f32

    let sDir = sunDirFromAngles(-119'f32, 24'f32)
    check abs(length(sDir) - 1.0'f32) < 1e-4'f32
    check sDir[1] > 0.35'f32 and sDir[1] < 0.45'f32

    var light: Lighting = atelier()
    applyPhysicalAtmosphere(light, sunAzimuthDeg = -119'f32, sunAltitudeDeg = 24'f32,
                            hazeStartM = 10.0'f32, sky = lateAfternoonCloudSky, bounces = 3)
    check light.useMeshLights
    check light.bounceSky
    check light.diffuseBounces >= 3
    check light.film == fmAgX
    check light.hazeStart == 10.0'f32
    check light.bloom > 0'f32 and light.halation > 0'f32 and light.grain > 0'f32
    check light.extinction[0] > 0'f32 and light.sun.solidAngle > 0'f32
    check light.environment == lateAfternoonCloudSky

    let tg = tintedGlass()
    check abs((1.0'f32 - tg.transmission) - 0.60'f32) < 1e-4'f32
    check tg.coat >= 0.95'f32 and tg.ior > 1.4'f32
    let lg = opticalLensGlass()
    check abs((1.0'f32 - lg.transmission) - 0.34'f32) < 1e-4'f32
    check lg.coat >= 0.95'f32 and lg.abbe > 40.0'f32

  test "9. CameraFramingReport.maxExtent (< 1.0 framed, > 1.0 clipped) & DRESSED_MESH_CROSSING":
    let boxMesh = beveledBoxMesh(makeBox([0'f32, 0.30'f32, 0'f32], [0.40'f32, 0.40'f32, 0.40'f32], "hero"), 0.004'f32)

    # 9a. Cleanly framed single subject -> maxExtent < 1.0
    var exFramed = composeShot(Tick(0), worldPoint(0.0, 0.6, 3.2), worldPoint(0.0, 0.3, 0.0), fov = degrees(35))
    applyPhysicalAtmosphere(exFramed.light)
    exFramed.art.put(root().child("hero_a", identity[Local, Local]()), "panel", boxMesh, paintMarkIVRed())
    let frFramed = auditExposure(exFramed, frame = 0)
    check frFramed.framing.maxExtent > 0.05'f32
    check frFramed.framing.maxExtent < 1.0'f32
    let jFramed = frFramed.toJson()
    check jFramed["framing"].hasKey("maxExtent")
    check jFramed["framing"]["maxExtent"].getFloat < 1.0

    # 9b. Camera pulled right up to subject -> clipped -> maxExtent > 1.0
    var exClipped = composeShot(Tick(0), worldPoint(0.0, 0.35, 0.45), worldPoint(0.0, 0.3, 0.0), fov = degrees(35))
    applyPhysicalAtmosphere(exClipped.light)
    exClipped.art.put(root().child("hero_a", identity[Local, Local]()), "panel", boxMesh, paintMarkIVRed())
    let frClipped = auditExposure(exClipped, frame = 0)
    check frClipped.framing.maxExtent > 1.0'f32
    check frClipped.toJson()["framing"]["maxExtent"].getFloat > 1.0

    # 9c. Two intersecting dressed hero meshes trigger DRESSED_MESH_CROSSING
    var exCross = composeShot(Tick(0), worldPoint(0.0, 0.8, 3.0), worldPoint(0.0, 0.3, 0.0), fov = degrees(35))
    applyPhysicalAtmosphere(exCross.light)
    exCross.art.put(root().child("fender_l", identity[Local, Local]()), "shell", boxMesh, paintMarkIVRed())
    exCross.art.put(root().child("door_l", moveBy(0.15, 0.0, 0.0)), "shell", boxMesh, paintSlateBlue())
    let frCross = auditExposure(exCross, frame = 0)
    check hasCode(frCross.issues, "DRESSED_MESH_CROSSING")
    let crossIss = findByCode(frCross.issues, "DRESSED_MESH_CROSSING")
    check "fender_l" in crossIss.piece and "door_l" in crossIss.piece

    # Passing the pair in bondedPairs cleanly suppresses DRESSED_MESH_CROSSING
    let frBonded = auditExposure(exCross, frame = 0, bondedPairs = [("fender_l", "door_l")])
    check not hasCode(frBonded.issues, "DRESSED_MESH_CROSSING")

  test "10. scoutScene writes OIDN PNG + LIN1 .lin + audit.json verified by lookdev/metrics.py":
    let outDir = "/tmp/preflight_scout_test"
    if dirExists(outDir):
      removeDir(outDir)

    let boxMesh = beveledBoxMesh(makeBox([0'f32, 0.25'f32, 0'f32], [0.50'f32, 0.50'f32, 0.50'f32], "block"), 0.015'f32)
    var sc = composeScene("scout_lin_test"):
      look lookIndustrialYard()
      set:
        yard size = 14.0
      layer:
        applyPhysicalAtmosphere(ex.light, sunAzimuthDeg = -119'f32, sunAltitudeDeg = 24'f32,
                                hazeStartM = 10.0'f32, sky = lateAfternoonCloudSky, bounces = 3)
        ex.art.put(root().child("car_shell", identity[Local, Local]()), "body", boxMesh, paintMarkIVRed())
        ex.art.put(root().child("canopy", moveBy(0.0, 0.52, 0.0)), "glass",
                   beveledBoxMesh(makeBox([0'f32, 0.14'f32, 0'f32], [0.36'f32, 0.24'f32, 0.36'f32], "glass"), 0.008'f32),
                   tintedGlass())
      cameras:
        cut "main", at = secs(0.0), eye = (1.6, 1.0, 2.4), aim = (0.0, 0.35, 0.0), mm = 35, fstop = 4.0

    let sr = scoutScene(sc, frames = [0], outDir = outDir, width = 320, height = 180, samples = 2, fps = 24, writeLinear = true)
    check sr.frames.len == 1
    check sr.linearFiles.len == 1
    check sr.elapsedMs > 0.0
    check sr.msPerFrame > 0.0
    check fileExists(sr.frames[0])
    check fileExists(sr.linearFiles[0])
    check fileExists(sr.auditJsonPath)

    # Verify LIN1 binary header, exact byte size, and round-trip via readLinear
    let linRaw = readFile(sr.linearFiles[0])
    check linRaw.len == 12 + 320 * 180 * 12
    check linRaw[0..3] == "LIN1"
    let linImg = readLinear(sr.linearFiles[0])
    check linImg.width == 320 and linImg.height == 180
    check linImg.rgba.len == 320 * 180
    var peakChan = 0'f32
    for px in linImg.rgba:
      check isFinite(px[0]) and isFinite(px[1]) and isFinite(px[2])
      check px[0] >= 0'f32 and px[1] >= 0'f32 and px[2] >= 0'f32
      peakChan = max(peakChan, max(px[0], max(px[1], px[2])))
    check peakChan > 0.05'f32

    # When Cartograph LookDev department is accessible, also verify via metrics.py --linear
    let metricsPy = ".cartograph/departments/lookdev/metrics.py"
    if fileExists(metricsPy):
      let cmd = "python3 " & quoteShell(metricsPy) & " frame " & quoteShell(sr.frames[0]) &
                " --linear " & quoteShell(sr.linearFiles[0])
      let (metricsOut, metricsCode) = execCmdEx(cmd)
      check metricsCode == 0
      let mj = parseJson(metricsOut)
      check mj.hasKey("display")
      check mj.hasKey("linear")
      check mj["linear"]["width"].getInt == 320
      check mj["linear"]["height"].getInt == 180
      check mj["linear"]["nonfinite"].getInt == 0
      check mj["linear"]["peak_channel"].getFloat > 0.0

  test "11. scoutLightSweep renders 4 distinct azimuth PNGs + .lin files without mutating scene":
    let outDir = "/tmp/preflight_sweep_test"
    if dirExists(outDir):
      removeDir(outDir)

    let boxMesh = beveledBoxMesh(makeBox([0'f32, 0.30'f32, 0'f32], [0.60'f32, 0.60'f32, 0.60'f32], "monolith"), 0.02'f32)
    var sc = composeScene("sweep_test"):
      look lookIndustrialYard()
      set:
        yard size = 14.0
      layer:
        ex.art.put(root().child("monolith", identity[Local, Local]()), "core", boxMesh, paintMarkIVRed())
      cameras:
        cut "main", at = secs(0.0), eye = (0.0, 1.0, 2.8), aim = (0.0, 0.35, 0.0), mm = 35, fstop = 4.0

    let sunBefore = sc.stage.climate.sunDir
    let sr = scoutLightSweep(sc, frame = 0, outDir = outDir,
                             azimuths = [-119'f32, -45'f32, 45'f32, 135'f32],
                             altitudeDeg = 24'f32, width = 320, height = 180,
                             samples = 2, fps = 24, writeLinear = true)

    check sc.stage.climate.sunDir == sunBefore
    check sr.frames.len == 4
    check sr.linearFiles.len == 4
    check fileExists(sr.auditJsonPath)
    let expectedStems = ["az_-119", "az_-45", "az_45", "az_135"]
    var pngPayloads: seq[string]
    for i, stem in expectedStems:
      let expectedPng = outDir / (stem & ".png")
      let expectedLin = outDir / (stem & ".lin")
      check sr.frames[i] == expectedPng
      check sr.linearFiles[i] == expectedLin
      check fileExists(expectedPng)
      check fileExists(expectedLin)
      let linRaw = readFile(expectedLin)
      check linRaw.len == 12 + 320 * 180 * 12
      check linRaw[0..3] == "LIN1"
      pngPayloads.add readFile(expectedPng)

    # Confirm the 4 azimuth lighting scouts are genuinely distinct renders
    check pngPayloads[0] != pngPayloads[1]
    check pngPayloads[1] != pngPayloads[2]
    check pngPayloads[2] != pngPayloads[3]
    check pngPayloads[0] != pngPayloads[3]

  test "12. Flush vertical resting contact emits RESTING_CONTACT (pfInfo) with 0 interference warnings":
    # Table top at y = 0.78 (center y = 0.39, height = 0.78 -> minY=0.0, maxY=0.78)
    let tableMesh = beveledBoxMesh(makeBox([0'f32, 0.39'f32, 0'f32], [1.20'f32, 0.78'f32, 0.80'f32], "table"), 0.004'f32)
    # Crate height = 0.30 (half = 0.15)
    let crateMesh = beveledBoxMesh(makeBox([0'f32, 0.15'f32, 0'f32], [0.30'f32, 0.30'f32, 0.30'f32], "crate"), 0.004'f32)

    # 12a. Exact flush contact (crate minY = 0.780 == table maxY = 0.780)
    var exFlush = composeShot(Tick(0), worldPoint(0.0, 1.3, 3.0), worldPoint(0.0, 0.75, 0.0), fov = degrees(35))
    applyPhysicalAtmosphere(exFlush.light)
    exFlush.art.put(root().child("work_table", identity[Local, Local]()), "top", tableMesh, paintSlateBlue())
    exFlush.art.put(root().child("cargo_box", moveBy(0.0, 0.780'f32, 0.0)), "body", crateMesh, paintMarkIVRed())

    let frFlush = auditExposure(exFlush, frame = 0)
    check not hasCode(frFlush.issues, "ASSEMBLY_INTERFERENCE")
    check not hasCode(frFlush.issues, "DRESSED_MESH_CROSSING")
    check hasCode(frFlush.issues, "RESTING_CONTACT")
    check findByCode(frFlush.issues, "RESTING_CONTACT").severity == pfInfo

    # 12b. Shallow 2.5 mm vertical settling contact (crate minY = 0.7775, within 4 mm tolerance)
    var exSettled = composeShot(Tick(0), worldPoint(0.0, 1.3, 3.0), worldPoint(0.0, 0.75, 0.0), fov = degrees(35))
    applyPhysicalAtmosphere(exSettled.light)
    exSettled.art.put(root().child("work_table", identity[Local, Local]()), "top", tableMesh, paintSlateBlue())
    exSettled.art.put(root().child("cargo_box", moveBy(0.0, 0.7775'f32, 0.0)), "body", crateMesh, paintMarkIVRed())

    let frSettled = auditExposure(exSettled, frame = 0)
    check not hasCode(frSettled.issues, "ASSEMBLY_INTERFERENCE")
    check not hasCode(frSettled.issues, "DRESSED_MESH_CROSSING")
    check hasCode(frSettled.issues, "RESTING_CONTACT")
    check findByCode(frSettled.issues, "RESTING_CONTACT").severity == pfInfo

    # 12c. Deep 25 mm sink into table STILL triggers ASSEMBLY_INTERFERENCE
    var exDeep = composeShot(Tick(0), worldPoint(0.0, 1.3, 3.0), worldPoint(0.0, 0.75, 0.0), fov = degrees(35))
    applyPhysicalAtmosphere(exDeep.light)
    exDeep.art.put(root().child("work_table", identity[Local, Local]()), "top", tableMesh, paintSlateBlue())
    exDeep.art.put(root().child("cargo_box", moveBy(0.0, 0.755'f32, 0.0)), "body", crateMesh, paintMarkIVRed())

    let frDeep = auditExposure(exDeep, frame = 0)
    check hasCode(frDeep.issues, "ASSEMBLY_INTERFERENCE")

  test "13. Vehicle & instrument practical lights emit 0 LIGHT_CARD_IN_FRAME warnings":
    let lampMesh = beveledBoxMesh(makeBox([0'f32, 0.50'f32, 0'f32], [0.22'f32, 0.22'f32, 0.22'f32], "lamp"), 0.004'f32)
    var glowFin = enamel(vec3(0.4, 0.4, 0.4), metal = 0.0, roughness = 0.4)
    glowFin.glow = vec3(8.0, 2.0, 1.0)

    var ex = composeShot(Tick(0), worldPoint(0.0, 0.8, 3.5), worldPoint(0.0, 0.5, 0.0), fov = degrees(35))
    applyPhysicalAtmosphere(ex.light)
    let practicalNames = [
      "headlight", "tail_lamp", "filament", "headlamp", "taillight",
      "strobe", "beacon", "nav_light", "dial", "gauge", "indicator",
      "panel_led", "bulb", "spark"
    ]
    for i, pname in practicalNames:
      let xOff = (float32(i) - 6.5'f32) * 0.28'f32
      ex.art.put(root().child("gt_car", moveBy(xOff, 0.0, 0.0)), pname, lampMesh, glowFin)

    let fr = auditExposure(ex, frame = 0)
    check not hasCode(fr.issues, "LIGHT_CARD_IN_FRAME")
    check fr.framing.lightCardIntrusions.len == 0

  test "14. auditScene forwards bondedPairs, minGapM, and auto-whitelists rest-bonded neighbors via baselineFrame":
    let boxMesh = beveledBoxMesh(makeBox([0'f32, 0.30'f32, 0'f32], [0.40'f32, 0.40'f32, 0.40'f32], "panel"), 0.004'f32)
    var sc = composeScene("baseline_bonded_scene"):
      look lookIndustrialYard()
      set:
        yard size = 14.0
      layer:
        # fender_l and door_l overlap at rest on frame 0 and stay bonded throughout
        ex.art.put(root().child("fender_l", identity[Local, Local]()), "shell", boxMesh, paintMarkIVRed())
        ex.art.put(root().child("door_l", moveBy(0.15'f32, 0.0, 0.0)), "shell", boxMesh, paintSlateBlue())
        # hood starts clear at x = 1.2 on frame 0, then slides into door_l by frame 12 (x = 0.25)
        let tSec = ctx.seconds
        let hoodX = 1.20'f32 - clamp(tSec / 0.5'f32, 0.0'f32, 1.0'f32) * 0.95'f32
        ex.art.put(root().child("hood", moveBy(hoodX, 0.0, 0.0)), "shell", boxMesh, paintMarkIVRed())
      cameras:
        cut "main", at = secs(0.0), eye = (0.4, 1.1, 3.8), aim = (0.4, 0.35, 0.0), mm = 35, fstop = 4.0

    # Without baselineFrame or bondedPairs, frame 0 flags fender_l <-> door_l
    let repRaw = auditScene(sc, sampleFrames = [0], fps = 24, checkLook = false)
    check hasCode(repRaw.issues, "ASSEMBLY_INTERFERENCE") or hasCode(repRaw.issues, "DRESSED_MESH_CROSSING")

    # Explicit bondedPairs forwarded through auditScene silences fender_l <-> door_l on frame 0
    let repExplicit = auditScene(sc, sampleFrames = [0], fps = 24, checkLook = false,
                                 bondedPairs = [("fender_l", "door_l")])
    check not hasCode(repExplicit.issues, "ASSEMBLY_INTERFERENCE")
    check not hasCode(repExplicit.issues, "DRESSED_MESH_CROSSING")

    # baselineFrame = 0 auto-whitelists fender_l <-> door_l on frame 0 and 12,
    # while still catching the NEW hood <-> door_l collision on frame 12!
    let repBase0 = auditScene(sc, sampleFrames = [0], fps = 24, checkLook = false, baselineFrame = 0)
    check not hasCode(repBase0.issues, "ASSEMBLY_INTERFERENCE")
    check not hasCode(repBase0.issues, "DRESSED_MESH_CROSSING")

    let repBase012 = auditScene(sc, sampleFrames = [0, 12], fps = 24, checkLook = false, baselineFrame = 0)
    var sawHoodHit = false
    var sawFenderDoorHit = false
    for iss in repBase012.issues:
      if iss.code in ["ASSEMBLY_INTERFERENCE", "DRESSED_MESH_CROSSING"]:
        if "hood" in iss.piece:
          sawHoodHit = true
        if "fender_l" in iss.piece and "door_l" in iss.piece:
          sawFenderDoorHit = true
    check not sawFenderDoorHit
    check sawHoodHit

  test "15. auditSequenceContinuity passes smooth motion and catches teleport, rotation snap, skating, focus pump (respecting cuts)":
    let boxMesh = beveledBoxMesh(makeBox([0'f32, 0.20'f32, 0'f32], [0.25'f32, 0.40'f32, 0.25'f32], "part"), 0.004'f32)
    let bootMesh = beveledBoxMesh(makeBox([0'f32, 0.10'f32, 0'f32], [0.12'f32, 0.20'f32, 0.26'f32], "boot"), 0.004'f32)
    let tireMesh = beveledBoxMesh(makeBox([0'f32, 0.30'f32, 0'f32], [0.22'f32, 0.60'f32, 0.60'f32], "tire"), 0.004'f32)

    proc makeFrame(f: int, boxX: float32, boxYawDeg: float32, bootX: float32,
                   chassisX: float32, tireX: float32, tirePitchDeg: float32,
                   sparkX: float32, focusM: float32): tuple[frame: int, ex: Exposure] =
      var ex = composeShot(Tick(f * 2000), worldPoint(0.0, 1.2, 4.0), worldPoint(0.0, 0.4, 0.0), fov = degrees(35))
      ex.light.focus = focusM
      ex.art.put(root().child("hero", moveBy(boxX, 0.0, 0.0) * yawDeg(boxYawDeg)), "crate", boxMesh, paintMarkIVRed())
      ex.art.put(root().child("actor", moveBy(bootX, 0.0, 0.0)), "boot_l", bootMesh, paintSlateBlue())
      ex.art.put(root().child("car", moveBy(chassisX, 0.0, 0.0)), "chassis", boxMesh, paintSlateBlue())
      ex.art.put(root().child("car", moveBy(tireX, 0.0, 0.0) * pitchDeg(tirePitchDeg)), "tire_fl", tireMesh, paintSlateBlue())
      ex.art.put(root().child("fx", moveBy(sparkX, 0.5, 0.0)), "spark_01", bootMesh, paintMarkIVRed())
      (frame: f, ex: ex)

    # 15a. Smooth continuous motion (including fast vehicle chassis, rolling tire, and fast spark) -> 0 issues
    var smoothSeq: seq[tuple[frame: int, ex: Exposure]]
    for f in 0 .. 4:
      let t = float32(f) / 24.0'f32
      let tireDisp = t * 4.0'f32
      let rollDeg = radToDeg(tireDisp / 0.30'f32)
      smoothSeq.add makeFrame(
        f = f,
        boxX = t * 2.0'f32,
        boxYawDeg = float32(f) * 8.0'f32,
        bootX = 0.0'f32,              # planted boot -> 0 skating
        chassisX = t * 10.0'f32,      # vehicle chassis -> exempt from skating
        tireX = tireDisp,             # rolling tire matching spin -> exempt from skating
        tirePitchDeg = rollDeg,
        sparkX = float32(f) * 5.0'f32,# dynamic spark -> exempt from teleport
        focusM = 4.0'f32 + t * 0.2'f32,
      )
    let smoothIssues = auditSequenceContinuity(smoothSeq, fps = 24)
    check smoothIssues.len == 0

    # 15b. Deliberate violations between frame 1 and frame 2:
    # - hero/crate teleports +4.0 m in 1/24 s (96 m/s > 35 m/s) AND snaps +110 deg (> 45 deg)
    # - actor/boot_l slides +0.15 m horizontally while grounded at minY = 0 (3.6 m/s > 0.8 m/s)
    # - car/tire_fl slides +0.15 m horizontally WITHOUT spinning (rotDeg = 0)
    # - camera focus jumps from 4.0 m (0.25 D) to 1.0 m (1.00 D) -> delta = 0.75 D > 0.35 D
    let badSeq = @[
      makeFrame(0, boxX = 0.0, boxYawDeg = 0.0,   bootX = 0.0,  chassisX = 0.0, tireX = 0.0,  tirePitchDeg = 0.0, sparkX = 0.0, focusM = 4.0),
      makeFrame(1, boxX = 0.1, boxYawDeg = 5.0,   bootX = 0.0,  chassisX = 0.2, tireX = 0.0,  tirePitchDeg = 0.0, sparkX = 3.0, focusM = 4.0),
      makeFrame(2, boxX = 4.1, boxYawDeg = 115.0, bootX = 0.15, chassisX = 0.4, tireX = 0.15, tirePitchDeg = 0.0, sparkX = 9.0, focusM = 1.0),
    ]
    let badIssues = auditSequenceContinuity(badSeq, fps = 24)
    check hasCode(badIssues, "PIECE_TELEPORT")
    check findByCode(badIssues, "PIECE_TELEPORT").severity == pfError
    check hasCode(badIssues, "ROTATION_SNAP")
    check findByCode(badIssues, "ROTATION_SNAP").severity == pfWarn
    check hasCode(badIssues, "CONTACT_SKATING")
    check findByCode(badIssues, "CONTACT_SKATING").severity == pfWarn
    check hasCode(badIssues, "FOCUS_PUMP")
    check findByCode(badIssues, "FOCUS_PUMP").severity == pfWarn

    # 15c. Declaring frame 2 as a cutFrame cleanly ignores ALL jumps across 1 -> 2!
    let cutIssues = auditSequenceContinuity(badSeq, fps = 24, cutFrames = [2])
    check cutIssues.len == 0

  test "16. auditCameraShutterJump & auditScene multi-cut integration":
    let boxMesh = beveledBoxMesh(makeBox([0'f32, 0.30'f32, 0'f32], [0.40'f32, 0.40'f32, 0.40'f32], "hero"), 0.004'f32)

    # 16a. Smooth fast tracking camera (20 m/s constant velocity) -> 0 shutter jump issues
    let smoothShot: Composition = proc(t: Tick): Exposure =
      let s = float32(int64(t)) / 48000.0'f32
      result = composeShot(t, worldPoint(s * 20.0'f32, 1.2, 3.0), worldPoint(s * 20.0'f32, 0.3, 0.0), fov = degrees(35))
      result.art.put(root().child("hero", moveBy(s * 20.0'f32, 0.0, 0.0)), "box", boxMesh, paintMarkIVRed())
    check auditCameraShutterJump(smoothShot, frames = [0, 12, 24], fps = 24).len == 0

    # 16b. Deliberate intra-shutter camera position jump at frame 12 (tick 24000)
    let jumpyShot: Composition = proc(t: Tick): Exposure =
      let eyeX = if int64(t) >= 24000'i64: 1.5'f32 else: 0.0'f32
      result = composeShot(t, worldPoint(eyeX, 1.2, 3.0), worldPoint(0.0, 0.3, 0.0), fov = degrees(35))
      result.art.put(root().child("hero", identity[Local, Local]()), "box", boxMesh, paintMarkIVRed())
    let jumpIssues = auditCameraShutterJump(jumpyShot, frames = [11, 12, 13], fps = 24)
    check jumpIssues.len == 1
    check jumpIssues[0].code == "CAMERA_SHUTTER_JUMP"
    check jumpIssues[0].severity == pfError
    check jumpIssues[0].frame == 12

    # 16c. auditScene automatically extracts cutFrames from compileEdit so multi-cut scenes
    # do NOT trigger false continuity alarms on cut boundaries
    var scCut = composeScene("multi_cut_continuity"):
      look lookIndustrialYard()
      set:
        yard size = 16.0
      layer:
        # Teleport happens strictly across the edit cut at t = 1.0 s (frame 24)
        let xPos = if ctx.seconds >= 1.0'f32: 5.0'f32 else: 0.0'f32
        ex.art.put(root().child("hero", moveBy(xPos, 0.0, 0.0)), "box", boxMesh, paintMarkIVRed())
      cameras:
        cut "wide_a", at = secs(0.0), eye = (0.0, 1.2, 3.4), aim = (0.0, 0.3, 0.0), mm = 35, fstop = 4.0
        cut "wide_b", at = secs(1.0), eye = (5.0, 1.2, 3.4), aim = (5.0, 0.3, 0.0), mm = 35, fstop = 4.0
    let repCut = auditScene(scCut, sampleFrames = [23, 24, 25], fps = 24, checkLook = false)
    check repCut.ok
    check not hasCode(repCut.issues, "PIECE_TELEPORT")
    check not hasCode(repCut.issues, "CAMERA_SHUTTER_JUMP")

  test "17. departments/lookdev/metrics.py sequence supports --cut-frames cleanly":
    let metricsPy = "departments/lookdev/metrics.py"
    check fileExists(metricsPy)
    let (helpOut, helpCode) = execCmdEx("python3 " & quoteShell(metricsPy) & " sequence --help")
    check helpCode == 0
    check "--cut-frames" in helpOut

    # Create a 6-frame synthetic sequence with a hard shot cut at frame 3 (dark 0..2 -> bright 3..5)
    let seqDir = "/tmp/preflight_metrics_cut_test"
    if dirExists(seqDir):
      removeDir(seqDir)
    createDir(seqDir)
    let pyGen = """
from PIL import Image
from pathlib import Path
out = Path('/tmp/preflight_metrics_cut_test')
for i in range(6):
    c = (30, 30, 30) if i < 3 else (220, 220, 220)
    Image.new('RGB', (16, 16), c).save(out / f'frame_{i:04d}.png')
"""
    let (_, genCode) = execCmdEx("python3 -c " & quoteShell(pyGen))
    check genCode == 0

    var frameArgs: seq[string]
    for i in 0 .. 5:
      frameArgs.add quoteShell(seqDir / ("frame_" & align($i, 4, '0') & ".png"))
    let baseCmd = "python3 " & quoteShell(metricsPy) & " sequence " & frameArgs.join(" ")

    # Without --cut-frames, the hard cut causes huge pair RMSE and temporal boil
    let (rawOut, rawCode) = execCmdEx(baseCmd)
    check rawCode == 0
    let jRaw = parseJson(rawOut)
    check jRaw["pair_rmse_8bit_max"].getFloat > 100.0
    check jRaw["temporal_boil_8bit_max"].getFloat > 50.0

    # With --cut-frames 3, pairs/triplets crossing frame 3 are excluded -> 0.0 boil & 0.0 RMSE
    let (cutOut, cutCode) = execCmdEx(baseCmd & " --cut-frames 3")
    check cutCode == 0
    let jCut = parseJson(cutOut)
    check jCut["pair_rmse_8bit_max"].getFloat == 0.0
    check jCut["temporal_boil_8bit_max"].getFloat == 0.0
    check jCut["skipped_cut_pairs"].getInt == 1
    check jCut["skipped_cut_triplets"].getInt == 2

  test "18. NEE_EMITTER_STARVATION warns when bright static bokeh bulbs starve a hero candle flame and stays quiet with air.pointLight + dualSurface bokeh":
    let bulbMesh = ball(0.06'f32, sides = 8, slices = 6)
    let flameMesh = ball(0.008'f32, sides = 6, slices = 4)
    let tableMesh = beveledBoxMesh(makeBox([0'f32, 0.37'f32, 0'f32], [1.0'f32, 0.74'f32, 0.8'f32], "table"), 0.005'f32)

    let heroSite = root().child("hero", identity[Local, Local]())
    let bgSite = root().child("bg", identity[Local, Local]())

    # 18a. Bad setup: 15 bright static m.glow > 0 distant bokeh bulbs starve a tiny hero candle flame (< 5% share)
    var badEx = composeShot(Tick(0), worldPoint(0.0, 1.25, 2.2), worldPoint(0.0, 0.85, 0.0), fov = degrees(38))
    badEx.light = meshLights(4)
    badEx.art.put(root(), "table", tableMesh, enamel(vec3(0.22, 0.14, 0.09), metal = 0.0, roughness = 0.5))
    badEx.art.put(
      heroSite, "candle_flame", flameMesh,
      enamel(vec3(0.95, 0.65, 0.25), metal = 0.0, roughness = 0.4, glow = vec3(14.0, 8.0, 2.5)),
      moveBy(0.0, 0.85, 0.0),
    )
    for i in 0 ..< 15:
      let x = -2.1'f32 + float32(i) * 0.30'f32
      badEx.art.put(
        bgSite, "bokeh_bulb_" & $i, bulbMesh,
        enamel(vec3(0.9, 0.7, 0.4), metal = 0.0, roughness = 0.3, glow = vec3(16.0, 11.0, 4.5)),
        moveBy(x, 1.75, -3.5),
      )

    let badRep = auditExposure(badEx, frame = 0)
    check hasCode(badRep.issues, "NEE_EMITTER_STARVATION")
    let starv = findByCode(badRep.issues, "NEE_EMITTER_STARVATION")
    check starv.severity == pfWarn
    check "candle_flame" in starv.piece
    check "%" in starv.message
    check "air.pointLight" in starv.hint
    check "dualSurface" in starv.hint

    # 18b. Good setup: practical fills via air.pointLight + decorative bokeh via dualSurface (m.glow = vec3(0))
    var goodEx = composeShot(Tick(0), worldPoint(0.0, 1.25, 2.2), worldPoint(0.0, 0.85, 0.0), fov = degrees(38))
    goodEx.light = meshLights(4)
    goodEx.art.put(root(), "table", tableMesh, enamel(vec3(0.22, 0.14, 0.09), metal = 0.0, roughness = 0.5))
    goodEx.art.put(
      heroSite, "candle_flame", flameMesh,
      enamel(vec3(0.95, 0.65, 0.25), metal = 0.0, roughness = 0.4, glow = vec3(14.0, 8.0, 2.5)),
      moveBy(0.0, 0.85, 0.0),
    )
    let bokehMat = enamel(vec3(0.02, 0.02, 0.02), metal = 0.0, roughness = 0.25, glow = vec3(0, 0, 0)).withSurface(preflightBokehSurface)
    for i in 0 ..< 15:
      let x = -2.1'f32 + float32(i) * 0.30'f32
      goodEx.art.put(bgSite, "bokeh_bulb_" & $i, bulbMesh, bokehMat, moveBy(x, 1.75, -3.5))
    goodEx.light.air.pointLight(worldPoint(-1.5, 1.75, -3.0), vec3(1.8, 1.1, 0.45), metres(0.18))
    goodEx.light.air.pointLight(worldPoint(1.5, 1.75, -3.0), vec3(1.8, 1.1, 0.45), metres(0.18))

    let goodRep = auditExposure(goodEx, frame = 0)
    check not hasCode(goodRep.issues, "NEE_EMITTER_STARVATION")
