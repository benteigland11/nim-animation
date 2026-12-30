## Unit & integration tests for `sculpt/cue_sheet` and `sculpt/scene_cli`.
import std/[json, math, os, tables]
import sculpt/[compose, cue_sheet, scene_cli]

proc assertNear(a, b: float32, eps = 1e-4'f32, msg = "") =
  doAssert abs(a - b) <= eps, msg & " expected " & $b & " got " & $a

proc testCueSheet() =
  var cs = newCueSheet("freight_elevator", fps = 24, frames = 120)
  cs.addShot("establish", 0, 48, lensMm = 28.0'f32)
  cs.addShot("slam_cu", 48, 120, lensMm = 50.0'f32)

  cs.addImpact("cable_snap", "cable", "pulley", 0.5'f32, vec3(0.0'f32, 3.2'f32, 0.0'f32),
               vec3(0.0'f32, -1.0'f32, 0.0'f32), strength = 0.65'f32)
  cs.addImpact("dog_catch", "cab", "rail_L", 2.0'f32, vec3(-1.25'f32, 0.24'f32, 0.1'f32),
               vec3(1.0'f32, 0.0'f32, 0.0'f32), strength = 0.95'f32)
  cs.addImpact("spark_burst", "dog", "rail_L", 2.125'f32, vec3(-1.25'f32, 0.20'f32, 0.1'f32),
               vec3(0.0'f32, 1.0'f32, 0.0'f32), strength = 0.80'f32)
  cs.setCurve("cab_speed", @[0.0'f32, 2.0'f32, 6.0'f32, 0.0'f32])

  # Auto-derived frame indices
  doAssert cs.impacts[0].frame == 12
  doAssert cs.impacts[1].frame == 48
  doAssert cs.impacts[2].frame == 51

  # impactsInWindow queries
  let winAll = cs.impactsInWindow(1.8'f32, 2.2'f32)
  doAssert winAll.len == 2
  doAssert winAll[0].kind == "dog_catch"
  doAssert winAll[1].kind == "spark_burst"

  let winKind = cs.impactsInWindow(0.0'f32, 3.0'f32, kind = "cable_snap")
  doAssert winKind.len == 1
  doAssert winKind[0].source == "cable"

  doAssert cs.impactsInWindow(2.5'f32, 2.0'f32).len == 0

  # curveAt interpolation & clamping
  assertNear(cs.curveAt("cab_speed", 0.0'f32), 0.0'f32, msg = "t=0")
  assertNear(cs.curveAt("cab_speed", 0.5'f32 / 24.0'f32), 1.0'f32, msg = "half-frame lerp")
  assertNear(cs.curveAt("cab_speed", 1.5'f32 / 24.0'f32), 4.0'f32, msg = "frame 1.5 lerp")
  assertNear(cs.curveAt("cab_speed", 2.0'f32 / 24.0'f32), 6.0'f32, msg = "frame 2 peak")
  assertNear(cs.curveAt("cab_speed", 99.0'f32), 0.0'f32, msg = "clamp high")
  assertNear(cs.curveAt("missing", 0.5'f32, defaultVal = -1.5'f32), -1.5'f32, msg = "missing curve")

  # JSON round-trip in memory and on disk
  let tmpBase = getEnv("TMPDIR", "build/ci_tmp") / "wave_a3_cues"
  createDir(tmpBase)
  defer: removeDir(tmpBase)

  let cuesPath = tmpBase / "cues.json"
  cs.writeCuesJson(cuesPath)
  doAssert fileExists(cuesPath)

  let loaded = readCuesJson(cuesPath)
  doAssert loaded.title == cs.title
  doAssert loaded.fps == cs.fps
  doAssert loaded.frames == cs.frames
  doAssert loaded.shots.len == 2
  doAssert loaded.shots[0].name == "establish"
  doAssert loaded.shots[1].pastFrame == 120
  assertNear(loaded.shots[1].lensMm, 50.0'f32)
  doAssert loaded.impacts.len == 3
  assertNear(loaded.impacts[1].pos[0], -1.25'f32)
  assertNear(loaded.impacts[1].strength, 0.95'f32)
  doAssert loaded.curves.len == 1
  assertNear(loaded.curveAt("cab_speed", 1.5'f32 / 24.0'f32), 4.0'f32)

  # Validation check
  var raised = false
  try:
    discard newCueSheet("bad", fps = 0)
  except ValueError:
    raised = true
  doAssert raised, "Expected ValueError for fps = 0"

proc testParseSceneCliArgs() =
  let a1 = parseSceneCliArgs([
    "--playblast", "--arcs", "--frames=0,12,24",
    "--width=320", "--height=180", "--spp=2",
    "--out=build/pb", "--fps=30", "--no-linear", "--json",
  ])
  doAssert a1.mode == scmPlayblast
  doAssert a1.playblast and a1.arcs and a1.asJson
  doAssert not a1.writeLinear
  doAssert a1.frames == @[0, 12, 24]
  doAssert a1.width == 320 and a1.height == 180 and a1.spp == 2 and a1.fps == 30
  doAssert a1.outDir == "build/pb"

  let a2 = parseSceneCliArgs([
    "--render", "--start", "4", "--end", "8",
    "--slices=3", "--grade=dusk", "--linear",
  ])
  doAssert a2.mode == scmRender
  doAssert a2.slices == 3
  doAssert a2.grade == "dusk"
  doAssert a2.writeLinear
  doAssert resolveTargetFrames(a2) == @[4, 5, 6, 7]

  let a3 = parseSceneCliArgs(["--light-sweep", "--frames=6"])
  doAssert a3.mode == scmLightSweep
  doAssert resolveTargetFrames(a3) == @[6]

  let a4 = parseSceneCliArgs(["--inspect"])
  doAssert a4.mode == scmInspect
  doAssert resolveTargetFrames(a4, [0, 24]) == @[0, 24]

  var badGrade = false
  try:
    discard parseSceneCliArgs(["--grade=invalid_look"])
  except ValueError:
    badGrade = true
  doAssert badGrade, "Expected ValueError on unknown --grade"

proc buildMinimalScene(): ComposedScene =
  composeScene("cli_test_scene"):
    look lookIndustrialYard()
    set:
      yard size = 16.0, finish = weatheredAsphalt()
    hero:
      vessel "mug", at = (0.0, 0.78, 0.0), finish = ceramicWhite()
    cameras:
      cut "wide", at = secs(0.0), eye = (1.6, 1.25, 2.4), aim = (0.0, 0.78, 0.0), mm = 35, fstop = 4.0

proc testRunSceneCliDispatch() =
  let tmpBase = getEnv("TMPDIR", "build/ci_tmp") / "wave_a3_scene_cli"
  createDir(tmpBase)
  defer: removeDir(tmpBase)

  var sc = buildMinimalScene()
  let arc = @[
    MotionArcPoint(pos: vec3(-0.3'f32, 0.78'f32, 0.0'f32), isContact: true, speedMps: 0.0'f32),
    MotionArcPoint(pos: vec3( 0.0'f32, 1.05'f32, 0.0'f32), isContact: false, speedMps: 1.8'f32),
    MotionArcPoint(pos: vec3( 0.3'f32, 0.78'f32, 0.0'f32), isContact: true, speedMps: 0.4'f32),
  ]

  # 1. --inspect
  let inspectRes = runSceneCli(
    sc,
    defaultFrames = [0],
    cliArgs = parseSceneCliArgs(["--inspect", "--frames=0", "--json"]),
    exitOnAuditFail = false,
  )
  doAssert inspectRes.hasKey("sceneName")
  doAssert inspectRes["sceneName"].getStr() == "cli_test_scene"
  doAssert inspectRes["frames"].len == 1

  # 2. --playblast + --arcs
  let pbDir = tmpBase / "playblast"
  let pbRes = runSceneCli(
    sc,
    defaultFrames = [0],
    arcs = @[arc],
    cliArgs = parseSceneCliArgs([
      "--playblast", "--arcs", "--frames=0",
      "--width=160", "--height=90", "--spp=1",
      "--out=" & pbDir, "--json",
    ]),
  )
  doAssert pbRes["mode"].getStr() == "playblast"
  doAssert pbRes["arcTracks"].getInt() == 1
  doAssert pbRes["frames"].len == 1
  doAssert fileExists(pbRes["frames"][0].getStr())

  # 3. --aov + --grade=dusk
  let aovDir = tmpBase / "aov"
  let aovRes = runSceneCli(
    sc,
    defaultFrames = [0],
    cliArgs = parseSceneCliArgs([
      "--aov", "--frames=0",
      "--width=160", "--height=90", "--spp=1",
      "--grade=dusk", "--out=" & aovDir, "--json",
    ]),
  )
  doAssert aovRes["mode"].getStr() == "aov"
  doAssert aovRes["grade"].getStr() == "dusk"
  doAssert fileExists(aovDir / "beauty.lin")
  doAssert fileExists(aovDir / "depth.lin")
  doAssert fileExists(aovDir / "aov_manifest.json")
  doAssert fileExists(aovDir / "graded.png")
  doAssert fileExists(aovDir / "graded.lin")

when isMainModule:
  testCueSheet()
  testParseSceneCliArgs()
  testRunSceneCliDispatch()
  echo "PASS: scene_cli_and_cues"
