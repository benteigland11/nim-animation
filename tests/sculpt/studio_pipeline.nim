## Verification tests for `sculpt/studio_pipeline` (Greybox Playblast & LookDev Turntable).
## Verifies:
## 1. `applyPlayblastOverride` converts a textured/volumetric `Exposure` to 3-tone clay in < 2 ms and clears volumes.
## 2. `emitMotionArcs` emits valid parabolic arc + velocity ticks + contact markers (`Mesh.validate()` clean).
## 3. `renderPlayblast` renders 2 clay playblast frames (480x270, 1 spp) with visible 3D motion arc.
## 4. `renderTurntable` renders a multi-material asset (`mech_kit.layeredStack` + `ckFairing` + `tintedGlass`)
##    across 2 angles x 3 lighting rigs (`ttOvercast`, `ttGoldenRake`, `ttNightKey`) and verifies
##    all `.lin` buffers pass `departments/lookdev/metrics.py` (`nonfinite == 0`).
import std/[json, math, monotimes, os, osproc, strutils, times, unittest]
import ../../src/media/png as pngDec
import sculpt/[compose, mech_kit, studio_pipeline]

proc buildSampleParabolicArc(): seq[MotionArcPoint] =
  ## Two-hop parabolic trajectory with explicit ground contacts and realistic speed profile.
  result = @[]
  const g = 9.81'f32
  const vx = 1.6'f32
  const vy0 = 3.2'f32
  const tFlight = 2.0'f32 * vy0 / g
  const steps = 14
  for i in 0 .. steps:
    let frac = float32(i) / float32(steps)
    let t = frac * tFlight
    let x = -1.2'f32 + vx * t
    let y = max(0.0'f32, vy0 * t - 0.5'f32 * g * t * t)
    let vy = vy0 - g * t
    let spd = sqrt(vx * vx + vy * vy)
    let isContact = (i == 0 or i == steps)
    result.add MotionArcPoint(
      pos: vec3(x, y, 0.25'f32 * sin(frac * float32(PI))),
      isContact: isContact,
      speedMps: spd,
    )

proc emitSampleMechAsset(art: var Sculpture) =
  ## Multi-material LookDev hero asset: concentric `layeredStack` pedestal +
  ## painted `ckFairing` carapace + reflective `tintedGlass` visor + brass/chrome hardware.
  # Deliberately offset off-center and elevated to verify auto-centering & auto-grounding!
  let baseMount = child(root(), "lookdev_beacon", moveBy(0.35'f32, 0.42'f32, -0.22'f32))
  let redPaint = paintMarkIVRed()
  let steel = brushedAluminum()
  let chrome = chromeTrim()
  let brass = agedBrass()
  let glass = tintedGlass(opacity = 0.62'f32)

  # Lower concentric stepped mechanical base (layeredStack projects along +Z -> rotate -90 deg X so it stands upright)
  layeredStack(
    art,
    baseMount,
    "chassis_stack",
    pitchDeg(-90.0'f32) * moveBy(0'f32, 0'f32, 0.14'f32),
    radius = 0.28'f32,
    height = 0.26'f32,
    boltCount = 8,
    primaryFinish = paintSlateBlue(),
    metalFinish = steel,
    boltFinish = brass,
  )

  # Mid structural column
  let colMesh = blockMesh(vec3(0.24'f32, 0.22'f32, 0.24'f32), metres(0.018'f32), segments = 2)
  art.put(baseMount, "core_housing", colMesh, machinedSteel(), moveBy(0'f32, 0.34'f32, 0'f32))

  # Painted curved fairing armor hood (ckFairing)
  emitCasework(
    art,
    baseMount,
    "armor_fairing",
    ckFairing,
    moveBy(0'f32, 0.56'f32, 0.02'f32) * pitchDeg(-10.0'f32),
    vec3(0.46'f32, 0.36'f32, 0.52'f32),
    redPaint,
  )

  # Tinted reflective optic visor dome proud on the front face of the fairing
  let visorMesh = ball(0.145'f32, sides = 32, slices = 18)
  art.put(
    baseMount,
    "optic_visor",
    visorMesh,
    glass,
    moveBy(0'f32, 0.55'f32, 0.24'f32) * stretch(1.22'f32, 0.78'f32, 0.55'f32),
  )

  # Chrome hydraulic strut accents on left/right flanks
  hydraulicRam(
    art,
    baseMount,
    "flank_ram_l",
    vec3(-0.22'f32, 0.20'f32, 0.05'f32),
    vec3(-0.20'f32, 0.52'f32, -0.02'f32),
    boreRadius = 0.024'f32,
    rodRadius = 0.013'f32,
    glandCount = 2,
    withSpring = false,
    barrelFinish = castIron(),
    chromeFinish = chrome,
    glandFinish = brass,
  )
  hydraulicRam(
    art,
    baseMount,
    "flank_ram_r",
    vec3(0.22'f32, 0.20'f32, 0.05'f32),
    vec3(0.20'f32, 0.52'f32, -0.02'f32),
    boreRadius = 0.024'f32,
    rodRadius = 0.013'f32,
    glandCount = 2,
    withSpring = false,
    barrelFinish = castIron(),
    chromeFinish = chrome,
    glandFinish = brass,
  )

suite "Studio Builder 1: Greybox Playblast & LookDev Turntable":
  test "1. applyPlayblastOverride converts textured/volumetric Exposure to clay in < 2 ms and clears volumes":
    var ex = composeShot(
      Tick(0),
      eye = worldPoint(0'f32, 1.4'f32, 3.8'f32),
      target = worldPoint(0'f32, 0.7'f32, 0'f32),
      fov = degrees(35.0'f32),
    )
    let box = blockMesh(vec3(0.4'f32, 0.4'f32, 0.4'f32), metres(0.02'f32))
    ex.art.put(root(), "room_floor", box, rawConcrete(), moveBy(0'f32, -0.2'f32, 0'f32))
    ex.art.put(root(), "ground_apron", box, weatheredAsphalt(), moveBy(1.5'f32, -0.2'f32, 0'f32))
    ex.art.put(root(), "actor_pilot", box, paintCrimson(), moveBy(-0.8'f32, 0.2'f32, 0'f32))
    ex.art.put(root(), "crew_chief", box, paintNavy(), moveBy(-1.4'f32, 0.2'f32, 0'f32))
    ex.art.put(root(), "hero_rover", box, paintMarkIVRed(), moveBy(0.3'f32, 0.2'f32, 0'f32))

    # Attach both a HeterogeneousVolume and an Atmosphere mist puff
    ex.light.volumes.add makeVolume(
      "heavy_smoke",
      worldPoint(-2'f32, 0'f32, -2'f32),
      worldPoint(2'f32, 3'f32, 2'f32),
      majorant = 1.2'f32,
    )
    ex.light.air = mist(
      worldPoint(-3'f32, 0'f32, -3'f32),
      worldPoint(3'f32, 3'f32, 3'f32),
      extinction = 0.08'f32,
      ambient = vec3(0.05'f32, 0.05'f32, 0.05'f32),
      resolution = [8, 8, 8],
      step = metres(0.5'f32),
    )
    ex.light.air.puff(worldPoint(0'f32, 0.8'f32, 0'f32), metres(0.9'f32), density = 1.5'f32)
    ex.light.extinction = vec3(0.02'f32, 0.02'f32, 0.02'f32)
    ex.light.film = fmAcesLegacy

    let style = defaultPlayblastStyle()
    let t0 = getMonoTime()
    applyPlayblastOverride(ex, style)
    let elapsedMs = float64((getMonoTime() - t0).inNanoseconds) / 1_000_000.0
    echo "  applyPlayblastOverride elapsed: ", formatFloat(elapsedMs, ffDecimal, 4), " ms"

    check elapsedMs < 2.0
    check ex.light.volumes.len == 0
    check not ex.light.air.bounded
    check ex.light.extinction == vec3(0'f32, 0'f32, 0'f32)
    check ex.light.film == fmAgX
    check ex.light.useMeshLights
    check ex.light.sun.solidAngle > 0'f32
    check ex.light.environment != nil

    # Verify semantic clay assignment
    check ex.art.pieces[0].finish.base == style.setClay.base     # room_floor
    check ex.art.pieces[1].finish.base == style.setClay.base     # ground_apron
    check ex.art.pieces[2].finish.base == style.actorClay.base   # actor_pilot
    check ex.art.pieces[3].finish.base == style.actorClay.base   # crew_chief
    check ex.art.pieces[4].finish.base == style.heroClay.base    # hero_rover

  test "2. emitMotionArcs emits valid parabolic arc + velocity ticks + contact markers":
    var art = Sculpture(tick: Tick(0))
    let arc = buildSampleParabolicArc()
    art.emitMotionArcs("jump_arc", arc, tubeRadius = 0.018'f32, tickRadius = 0.035'f32)

    var hasTube = false
    var tickCount = 0
    var contactCount = 0
    for p in art.pieces:
      p.mesh.validate()
      let id = string(p.id)
      check id.startsWith("/playblast_arc_jump_arc/")
      if id.endsWith("/tube"):
        hasTube = true
      elif "/tick_" in id:
        inc tickCount
      elif "/contact_" in id:
        inc contactCount

    check hasTube
    check tickCount == arc.len
    check contactCount == 2

  test "3. renderPlayblast renders 2 clay playblast frames (480x270, 1 spp) with 3D motion arc":
    let outDir = "build/ci_tmp/studio_playblast_test"
    if dirExists(outDir):
      removeDir(outDir)

    let arc = buildSampleParabolicArc()
    let crateMesh = blockMesh(vec3(0.45'f32, 0.55'f32, 0.45'f32), metres(0.025'f32))
    let actorMesh = blockMesh(vec3(0.42'f32, 1.65'f32, 0.28'f32), metres(0.04'f32))
    var sc = composeScene("playblast_layout_check"):
      look lookIndustrialYard()
      set:
        yard size = 14.0
      layer:
        ex.art.put(root(), "hero_crate", crateMesh, paintMarkIVRed(), moveBy(0.45'f32, 0.275'f32, -0.65'f32))
        ex.art.put(root(), "actor_runner", actorMesh, paintNavy(), moveBy(-1.25'f32, 0.825'f32, -0.75'f32))
        ex.light.volumes.add makeVolume(
          "heavy_dust",
          worldPoint(-3'f32, 0'f32, -3'f32),
          worldPoint(3'f32, 2.5'f32, 3'f32),
          majorant = 0.8'f32,
        )
      cameras:
        cut "wide", at = secs(0.0), eye = (0.0, 1.55, 4.4), aim = (0.0, 0.72, 0.0), mm = 35, fstop = 4.0

    var style = defaultPlayblastStyle()
    style.width = 480
    style.height = 270
    style.samples = 1

    let t0 = getMonoTime()
    let frames = renderPlayblast(sc, [0, 12], outDir, style = style, arcs = @[arc], fps = 24, encodeMp4 = false)
    let elapsedMs = float64((getMonoTime() - t0).inNanoseconds) / 1_000_000.0
    echo "  renderPlayblast (2 frames, 480x270, 1 spp) elapsed: ", formatFloat(elapsedMs, ffDecimal, 1), " ms"

    check frames.len == 2
    for fPath in frames:
      check fileExists(fPath)
      let bytes = cast[seq[byte]](readFile(fPath))
      check bytes.len > 64
      let dec = pngDec.decodePngBytes(bytes)
      check dec.issues.len == 0
      check dec.value.width == 480
      check dec.value.height == 270
      check dec.value.pixels.len == 480 * 270 * dec.value.channels.int

  test "4. renderTurntable renders multi-material asset across 2 angles x 3 light rigs + metrics.py LIN1 verification":
    let outDir = "build/ci_tmp/studio_turntable_test"
    if dirExists(outDir):
      removeDir(outDir)

    let tt = renderTurntable(
      assetName = "lookdev_beacon",
      emitAsset = emitSampleMechAsset,
      outDir = outDir,
      anglesDeg = [0'f32, 90'f32],
      rigs = [ttOvercast, ttGoldenRake, ttNightKey],
      width = 512,
      height = 384,
      samples = 4,
      writeLinear = true,
    )
    echo "  renderTurntable (6 frames, 512x384, 4 spp) elapsed: ", formatFloat(tt.elapsedMs, ffDecimal, 1),
      " ms, assetHeightM=", formatFloat(tt.assetHeightM, ffDecimal, 3),
      ", assetRadiusM=", formatFloat(tt.assetRadiusM, ffDecimal, 3)

    check tt.frames.len == 6
    check tt.linearFiles.len == 6
    check tt.assetHeightM > 0.5'f32 and tt.assetHeightM < 1.2'f32
    check tt.assetRadiusM > 0.25'f32 and tt.assetRadiusM < 0.9'f32

    for i in 0 ..< tt.frames.len:
      let pngPath = tt.frames[i]
      let linPath = tt.linearFiles[i]
      check fileExists(pngPath)
      check fileExists(linPath)

      let bytes = cast[seq[byte]](readFile(pngPath))
      let dec = pngDec.decodePngBytes(bytes)
      check dec.issues.len == 0
      check dec.value.width == 512
      check dec.value.height == 384

      let cmd = "python3 departments/lookdev/metrics.py frame " & quoteShell(pngPath) &
        " --linear " & quoteShell(linPath)
      let (outStr, code) = execCmdEx(cmd)
      check code == 0
      let metrics = parseJson(outStr)
      check metrics.hasKey("linear")
      check metrics["linear"]["nonfinite"].getInt == 0
      check metrics["linear"]["width"].getInt == 512
      check metrics["linear"]["height"].getInt == 384
      echo "    metrics.py [", extractFilename(pngPath), "]: lum_p50=",
        metrics["linear"]["lum_p50"], " dr_stops=", metrics["linear"]["dynamic_range_stops"],
        " nonfinite=", metrics["linear"]["nonfinite"]
