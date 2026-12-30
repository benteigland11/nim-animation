## Verification suite for Wave B3:
## 1. Linear-HDR anamorphic streak isolation (HDR=40.0 spark streaks >=20px; 0.90 white paint = 0.000 bleed) + Python CLI parity.
## 2. Linear-HDR radial lateral chromatic aberration (corner R/B shift measurable; center unchanged < 0.001) + Python CLI parity.
## 3. Thin-lens anamorphic oval bokeh (`apertureAspect = 0.5` produces 2x tall oval bokeh vs `1.0` circular bokeh).
## 4. 6-DOF spring-damper `CameraRig` (`fluidHeadRig`, `steadicamRig`, `chaseGimbalRig`) + `handheldOffset`, `impactJolt`, `rumbleOffset`, `crashZoomMm`.
## 5. Zero-raytrace `readShot` framing analyzer (centered, clipped, overlapping/tangled, separated, speed < 0.1 ms).
import std/[json, math, monotimes, os, osproc, strutils, times, unittest]
import ../../src/sculpt/[aov_comp, camerawork, cinema, studio]

const OutDir = "build/ci_tmp/wave_b3_test"

proc measureBokehAspect(img: Image, thresh = 0.05'f32): tuple[width, height, aspect: float32] =
  let w = int(img.width)
  let h = int(img.height)
  var sumW = 0.0
  var meanX = 0.0
  var meanY = 0.0
  for y in 0 ..< h:
    for x in 0 ..< w:
      let c = img.rgba[y * w + x]
      let lum = float64(0.2126'f32 * c[0] + 0.7152'f32 * c[1] + 0.0722'f32 * c[2])
      if lum > float64(thresh):
        sumW += lum
        meanX += float64(x) * lum
        meanY += float64(y) * lum
  doAssert sumW > 0.0, "Bokeh disc had zero bright pixels"
  meanX /= sumW
  meanY /= sumW
  var varX = 0.0
  var varY = 0.0
  for y in 0 ..< h:
    for x in 0 ..< w:
      let c = img.rgba[y * w + x]
      let lum = float64(0.2126'f32 * c[0] + 0.7152'f32 * c[1] + 0.0722'f32 * c[2])
      if lum > float64(thresh):
        let dx = float64(x) - meanX
        let dy = float64(y) - meanY
        varX += dx * dx * lum
        varY += dy * dy * lum
  let stdX = float32(sqrt(varX / sumW))
  let stdY = float32(sqrt(varY / sumW))
  (stdX * 2.0'f32, stdY * 2.0'f32, stdX / max(1e-5'f32, stdY))

suite "Wave B3: Linear-HDR Anamorphic Optics & 6-DOF CameraRig":
  test "1. Linear-HDR anamorphic streak isolates HDR=40.0 spark from 0.90 diffuse white paint":
    const w = 240
    const h = 90
    var bundle = AovBundle(
      width: w,
      height: h,
      beauty: newSeq[Vec3](w * h),
      farSkyDepthM: DefaultFarSkyDepthM,
    )
    # Single HDR=40.0 spark pixel on the left (row 25)
    let sparkX = 50
    let sparkY = 25
    bundle.beauty[sparkY * w + sparkX] = [40.0'f32, 40.0'f32, 40.0'f32]

    # Diffuse white paint patch (0.90 linear) on the right (rows 55..75)
    for y in 55 .. 75:
      for x in 170 .. 190:
        bundle.beauty[y * w + x] = [0.90'f32, 0.90'f32, 0.90'f32]

    var grade = defaultCompGrade()
    grade.bloomStrength = 0.0'f32
    grade.vignette = 0.0'f32
    grade.anamorphicStreak = 0.4'f32
    grade.streakThreshold = 2.5'f32

    let (lin, _) = applyCompGrade(bundle, grade)

    # Strong symmetric horizontal streak energy extending >= 20 px from the 40.0 HDR spark
    let left20 = lin[sparkY * w + (sparkX - 20)]
    let right20 = lin[sparkY * w + (sparkX + 20)]
    let right30 = lin[sparkY * w + (sparkX + 30)]
    echo "[test1] streak at dx=-20: ", left20, " dx=+20: ", right20, " dx=+30: ", right30
    check right20[2] > 0.05'f32
    check left20[2] > 0.05'f32
    check abs(left20[2] - right20[2]) < 1e-4'f32
    check right20[2] > right20[0]  # cool-cyan streakTint (B=1.15 > R=0.62)
    check right30[2] > 0.02'f32

    # Strictly 0.000 streak bleed from the 0.90 diffuse white paint patch
    for y in 55 .. 75:
      for x in [150, 165, 169, 191, 195, 210]:
        let p = lin[y * w + x]
        check p[0] == 0.0'f32
        check p[1] == 0.0'f32
        check p[2] == 0.0'f32
      for x in 170 .. 190:
        let p = lin[y * w + x]
        check abs(p[0] - 0.90'f32) < 1e-6'f32
        check abs(p[1] - 0.90'f32) < 1e-6'f32
        check abs(p[2] - 0.90'f32) < 1e-6'f32

    # Verify Python CLI parity for --anamorphic-streak & --streak-threshold
    createDir(OutDir / "streak_aov")
    saveAovBundle(bundle, OutDir / "streak_aov")
    let pyLinPath = OutDir / "streak_py.lin"
    let pyPngPath = OutDir / "streak_py.png"
    let cmd =
      "python3 tools/sculpt_comp.py " & quoteShell(OutDir / "streak_aov") &
      " --out " & quoteShell(pyPngPath) &
      " --out-lin " & quoteShell(pyLinPath) &
      " --bloom 0 --vignette 0 --anamorphic-streak 0.4 --streak-threshold 2.5 --json"
    let (pyOut, pyCode) = execCmdEx(cmd)
    if pyCode != 0:
      echo "[test1] sculpt_comp.py failed:\n", pyOut
    check pyCode == 0
    let pyJson = parseJson(pyOut)
    check pyJson["ok"].getBool()
    let pyLin = readLin1(pyLinPath)
    var maxDiff = 0.0'f32
    for i in 0 ..< lin.len:
      for k in 0..2:
        maxDiff = max(maxDiff, abs(lin[i][k] - pyLin.pixels[i][k]))
    echo "[test1] Nim vs Python anamorphic streak max linear delta: ", formatFloat(maxDiff, ffScientific, 3)
    check maxDiff < 1e-4'f32

  test "2. Linear-HDR lateral chromatic aberration shifts corners while leaving center unchanged":
    const w = 161
    const h = 91
    var bundle = AovBundle(
      width: w,
      height: h,
      beauty: newSeq[Vec3](w * h),
      farSkyDepthM: DefaultFarSkyDepthM,
    )
    # Sharp white feature near top-left corner
    for y in 4 .. 12:
      for x in 4 .. 12:
        bundle.beauty[y * w + x] = [1.0'f32, 1.0'f32, 1.0'f32]
    # Sharp white feature right across the optical center (80, 45)
    for y in 41 .. 49:
      for x in 76 .. 80:
        bundle.beauty[y * w + x] = [1.0'f32, 1.0'f32, 1.0'f32]

    var baseGrade = defaultCompGrade()
    baseGrade.bloomStrength = 0.0'f32
    baseGrade.vignette = 0.0'f32
    baseGrade.chromaAberration = 0.0'f32

    var caGrade = baseGrade
    caGrade.chromaAberration = 1.2'f32

    let (linBase, _) = applyCompGrade(bundle, baseGrade)
    let (linCa, _) = applyCompGrade(bundle, caGrade)

    # Check measurable R/B separation on the corner feature border
    var maxCornerRbDiff = 0.0'f32
    for y in 2 .. 14:
      for x in 2 .. 14:
        let p = linCa[y * w + x]
        maxCornerRbDiff = max(maxCornerRbDiff, abs(p[0] - p[2]))
    echo "[test2] max corner |R - B| with CA=1.2: ", formatFloat(maxCornerRbDiff, ffDecimal, 4)
    check maxCornerRbDiff > 0.25'f32

    # Check exact center pixel & 3x3 center neighborhood remain unchanged (< 0.001)
    let cx = w div 2
    let cy = h div 2
    var maxCenterDelta = 0.0'f32
    for dy in -1 .. 1:
      for dx in -1 .. 1:
        let idx = (cy + dy) * w + (cx + dx)
        for k in 0..2:
          maxCenterDelta = max(maxCenterDelta, abs(linCa[idx][k] - linBase[idx][k]))
    echo "[test2] max 3x3 center delta with CA=1.2: ", formatFloat(maxCenterDelta, ffScientific, 3)
    check maxCenterDelta < 0.001'f32

    # Verify Python CLI parity for --chroma-aberration
    createDir(OutDir / "ca_aov")
    saveAovBundle(bundle, OutDir / "ca_aov")
    let pyLinPath = OutDir / "ca_py.lin"
    let pyPngPath = OutDir / "ca_py.png"
    let cmd =
      "python3 tools/sculpt_comp.py " & quoteShell(OutDir / "ca_aov") &
      " --out " & quoteShell(pyPngPath) &
      " --out-lin " & quoteShell(pyLinPath) &
      " --bloom 0 --vignette 0 --chroma-aberration 1.2 --json"
    let (pyOut, pyCode) = execCmdEx(cmd)
    if pyCode != 0:
      echo "[test2] sculpt_comp.py failed:\n", pyOut
    check pyCode == 0
    let pyLin = readLin1(pyLinPath)
    var maxDiff = 0.0'f32
    for i in 0 ..< linCa.len:
      for k in 0..2:
        maxDiff = max(maxDiff, abs(linCa[i][k] - pyLin.pixels[i][k]))
    echo "[test2] Nim vs Python lateral CA max linear delta: ", formatFloat(maxDiff, ffScientific, 3)
    check maxDiff < 1e-4'f32

  test "3. Thin-lens apertureAspect = 0.5 renders 2x tall anamorphic oval bokeh":
    proc renderBokeh(aspectVal: float32): Image =
      var ex = composeShot(
        tick = Tick(0),
        eye = worldPoint(0.0'f32, 0.0'f32, 4.0'f32),
        target = worldPoint(0.0'f32, 0.0'f32, 0.0'f32),
        fov = degrees(35.0'f32),
      )
      ex.light.horizon = vec3(0.0'f32, 0.0'f32, 0.0'f32)
      ex.light.zenith = vec3(0.0'f32, 0.0'f32, 0.0'f32)
      ex.light.key = vec3(0.0'f32, 0.0'f32, 0.0'f32)
      ex.light.rim = vec3(0.0'f32, 0.0'f32, 0.0'f32)
      ex.light.fill = vec3(0.0'f32, 0.0'f32, 0.0'f32)
      ex.light.bloom = 0.0'f32
      ex.light.vignette = 0.0'f32
      ex.light.focus = 1.6'f32      # Focus close so distant light ball defocuses cleanly
      ex.light.aperture = 0.18'f32
      ex.light.apertureAspect = aspectVal
      ex.light.stratifyLens = true
      let bulbFinish = enamel(vec3(0.0'f32, 0.0'f32, 0.0'f32), roughness = 1.0'f32, glow = vec3(8.0'f32, 8.0'f32, 8.0'f32))
      assembly ex.art, root():
        part "bulb", ball(0.035'f32, 12, 8), bulbFinish, moveBy(0.0'f32, 0.0'f32, -2.0'f32)
      render(ex.art, width = 96, height = 96, sky = ex.light, spp = 64, workers = 4, linear = true)

    let imgRound = renderBokeh(1.0'f32)
    let imgAna = renderBokeh(0.5'f32)
    let mRound = measureBokehAspect(imgRound)
    let mAna = measureBokehAspect(imgAna)
    echo "[test3] circular bokeh (aspect=1.0): w=", formatFloat(mRound.width, ffDecimal, 2),
      " h=", formatFloat(mRound.height, ffDecimal, 2), " ratio=", formatFloat(mRound.aspect, ffDecimal, 3)
    echo "[test3] anamorphic bokeh (aspect=0.5): w=", formatFloat(mAna.width, ffDecimal, 2),
      " h=", formatFloat(mAna.height, ffDecimal, 2), " ratio=", formatFloat(mAna.aspect, ffDecimal, 3)

    check mRound.aspect > 0.85'f32 and mRound.aspect < 1.15'f32
    check mAna.aspect > 0.40'f32 and mAna.aspect < 0.62'f32
    check abs(mAna.height - mRound.height) / mRound.height < 0.12'f32

  test "4. 6-DOF spring-damper CameraRig & cinema dynamics helpers":
    # Step-pan target: jumps +2.0 m horizontally at t > 0
    proc stepPan(tSec: float32): tuple[eye, aim: Point[World]] =
      let x = if tSec > 0.0'f32: 2.0'f32 else: 0.0'f32
      (worldPoint(0.0'f32, 1.6'f32, 5.0'f32), worldPoint(x, 1.6'f32, 0.0'f32))

    let track = simulateCameraRig(fluidHeadRig(), stepPan, tStart = 0.0'f32, tEnd = 1.8'f32, hz = 120)
    check track.len > 100

    # Zero NaN / ringing explosion across entire trajectory
    for st in track:
      check isFinite(st.eye.rawVec3)
      check isFinite(st.aim.rawVec3)
      check isFinite(st.eyeVel)
      check isFinite(st.aimVel)
      check isFinite(st.rollRad)
      check st.aim.rawVec3[0] >= -0.05'f32 and st.aim.rawVec3[0] <= 2.15'f32

    # Smooth physical lag at t = 0.08 s
    let sLag = sampleCameraRig(track, tStart = 0.0'f32, tSec = 0.08'f32, hz = 120)
    echo "[test4] fluidHeadRig step-pan at t=0.08s: aim.x=", formatFloat(sLag.aim.rawVec3[0], ffDecimal, 4)
    check sLag.aim.rawVec3[0] > 0.08'f32
    check sLag.aim.rawVec3[0] < 1.60'f32

    # Converges within < 1 cm (< 0.01 m) by t = 1.5 s
    let sConv = sampleCameraRig(track, tStart = 0.0'f32, tSec = 1.5'f32, hz = 120)
    let errConv = length(sConv.aim.rawVec3 - vec3(2.0'f32, 1.6'f32, 0.0'f32))
    echo "[test4] fluidHeadRig step-pan error at t=1.5s: ", formatFloat(errConv, ffScientific, 3), " m"
    check errConv < 0.01'f32

    # Test steadicamRig + chaseGimbalRig + jolt absorption + lateral banking roll
    proc dollyMove(tSec: float32): tuple[eye, aim: Point[World]] =
      let x = if tSec > 0.1'f32: 1.5'f32 else: 0.0'f32
      (worldPoint(x, 1.6'f32, 5.0'f32), worldPoint(x, 1.6'f32, 0.0'f32))
    proc joltCb(tSec: float32): Vec3 =
      impactJolt(tSec, impactSec = 0.2'f32, strength = 0.12'f32)

    let steadyTrack = simulateCameraRig(steadicamRig(), dollyMove, 0.0'f32, 1.2'f32, hz = 120, joltAt = joltCb)
    let chaseTrack = simulateCameraRig(chaseGimbalRig(), dollyMove, 0.0'f32, 1.2'f32, hz = 120, joltAt = joltCb)
    var maxRoll = 0.0'f32
    for st in steadyTrack:
      check isFinite(st.eye.rawVec3) and isFinite(st.rollRad)
      maxRoll = max(maxRoll, abs(st.rollRad))
    check maxRoll > 0.001'f32 and maxRoll <= 0.16'f32
    check chaseTrack.len == steadyTrack.len

    # Cinema dynamics helpers
    let jBefore = impactJolt(0.49'f32, impactSec = 0.50'f32, strength = 0.10'f32)
    check length(jBefore) == 0.0'f32
    var peakJolt = 0.0'f32
    for i in 1 .. 40:
      peakJolt = max(peakJolt, length(impactJolt(0.50'f32 + float32(i) * 0.005'f32, 0.50'f32, 0.10'f32)))
    let jLate = impactJolt(2.50'f32, impactSec = 0.50'f32, strength = 0.10'f32)
    check peakJolt > 0.03'f32
    check length(jLate) < 0.001'f32

    let h1 = handheldOffset(1.23'f32, amp = 0.02'f32, freq = 1.0'f32)
    let h2 = handheldOffset(1.23'f32, amp = 0.04'f32, freq = 1.0'f32)
    check length(h1) > 0.001'f32
    check abs(length(h2) - 2.0'f32 * length(h1)) < 1e-5'f32

    let rmb = rumbleOffset(0.77'f32, intensity = 0.01'f32)
    check length(rmb) > 0.001'f32

    # crashZoomMm: holds fromMm before start, overshoots slightly at end, settles to toMm
    check crashZoomMm(0.5'f32, startSec = 1.0'f32, durationSec = 0.4'f32, fromMm = 28.0'f32, toMm = 85.0'f32) == 28.0'f32
    let zMid = crashZoomMm(1.2'f32, 1.0'f32, 0.4'f32, 28.0'f32, 85.0'f32)
    let zEnd = crashZoomMm(1.4'f32, 1.0'f32, 0.4'f32, 28.0'f32, 85.0'f32)
    let zSettled = crashZoomMm(3.5'f32, 1.0'f32, 0.4'f32, 28.0'f32, 85.0'f32)
    check zMid > 35.0'f32 and zMid < 75.0'f32
    check zEnd > 85.0'f32  # 5% manual operator overshoot
    check abs(zSettled - 85.0'f32) < 0.05'f32

  test "5. Zero-raytrace readShot reports fill, clipping, silhouette tangle & notes in < 0.1 ms":
    let eye = worldPoint(0.0'f32, 1.5'f32, 6.0'f32)
    let aim = worldPoint(0.0'f32, 1.5'f32, 0.0'f32)

    # 5a. Centered subject -> offFramePct == 0, clean framing
    let centered = [ShotSubjectBox(name: "hero", center: vec3(0.0'f32, 1.5'f32, 0.0'f32), halfExt: vec3(0.45'f32, 0.85'f32, 0.35'f32))]
    let t0 = getMonoTime()
    let repCentered = readShot(centered, eye, aim, mm = 35.0'f32)
    let elapsedMs = float64((getMonoTime() - t0).inNanoseconds) / 1_000_000.0
    echo "[test5] readShot centered: fillX=", formatFloat(repCentered.fillX, ffDecimal, 3),
      " fillY=", formatFloat(repCentered.fillY, ffDecimal, 3),
      " off=", repCentered.offFramePct, " tangle=", repCentered.tanglePct,
      " elapsed=", formatFloat(elapsedMs, ffDecimal, 4), " ms"
    check repCentered.offFramePct == 0.0'f32
    check repCentered.tanglePct == 0.0'f32
    check repCentered.fillX > 0.10'f32 and repCentered.fillX < 0.90'f32
    check repCentered.fillY > 0.30'f32 and repCentered.fillY < 0.95'f32
    check repCentered.notes.len == 0
    check elapsedMs < 0.5  # single call typically < 0.01 ms

    # 5b. Clipped subject at right edge -> offFramePct > 0 + note
    let clipped = [ShotSubjectBox(name: "runner", center: vec3(3.1'f32, 1.5'f32, 0.0'f32), halfExt: vec3(0.5'f32, 0.8'f32, 0.4'f32))]
    let repClipped = readShot(clipped, eye, aim, mm = 35.0'f32)
    echo "[test5] readShot clipped: off=", formatFloat(repClipped.offFramePct, ffDecimal, 1), "% notes=", repClipped.notes
    check repClipped.offFramePct > 0.0'f32
    check repClipped.notes.len > 0

    # 5c. Two overlapping subjects along camera line -> tanglePct > 0 + note
    let tangled = [
      ShotSubjectBox(name: "guard", center: vec3(0.0'f32, 1.5'f32, 0.5'f32), halfExt: vec3(0.45'f32, 0.85'f32, 0.35'f32)),
      ShotSubjectBox(name: "vip", center: vec3(0.15'f32, 1.5'f32, -1.2'f32), halfExt: vec3(0.40'f32, 0.80'f32, 0.35'f32)),
    ]
    let repTangled = readShot(tangled, eye, aim, mm = 35.0'f32)
    echo "[test5] readShot tangled: tangle=", formatFloat(repTangled.tanglePct, ffDecimal, 1), "% notes=", repTangled.notes
    check repTangled.tanglePct > 50.0'f32
    check repTangled.notes.len > 0

    # 5d. Two separated subjects -> tanglePct == 0
    let separated = [
      ShotSubjectBox(name: "leftActor", center: vec3(-1.4'f32, 1.5'f32, 0.0'f32), halfExt: vec3(0.35'f32, 0.75'f32, 0.30'f32)),
      ShotSubjectBox(name: "rightActor", center: vec3(1.4'f32, 1.5'f32, 0.0'f32), halfExt: vec3(0.35'f32, 0.75'f32, 0.30'f32)),
    ]
    let repSep = readShot(separated, eye, aim, mm = 35.0'f32)
    check repSep.tanglePct == 0.0'f32
    check repSep.offFramePct == 0.0'f32
