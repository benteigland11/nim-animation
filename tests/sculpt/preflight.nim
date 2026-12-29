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
import sculpt/[compose, preflight]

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
