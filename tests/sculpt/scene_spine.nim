## Unified Scene Spine Test (`story` + `composeScene` + `cue_sheet` + `scene_cli`).
## Verifies that ONE `Story` plan drives `composeScene` cuts, motivated relighting,
## `SceneContext` beat state, actor beat timings, VFX bursts, `exportCueSheet`,
## and `runSceneCli` (including `--cues`, custom grades, and story default review frames),
## plus compile-time rejection of conflicting macro options.
import std/[json, math, os]
import sculpt/[compose, story, scene_cli]

const testPlan = story("Spine Check",
  want = "open the shutter before the storm hits",
  obstacle = "the latch is jammed in the dark",
  question = "Will the room see daylight?",
  beats = [
    beat("dark", 2.0, "A shadowed yard before dawn.",
         mood = -0.3, tension = 0.4, size = wide, place = "yard",
         light = light("street lamp", side = 120, height = 20, ratio = 4.0, warmth = -0.4, level = 0.2)),
    beat("turn", 2.5, "The latch gives and morning light floods in.", but,
         mood = 0.6, tension = 0.85, size = close, turn = true, action = 1.2, hold = 1.0,
         light = light("morning sun", side = 45, height = 35, ratio = 2.0, warmth = 0.6, level = 0.75)),
    beat("after", 1.5, "Warm daylight settles over the mug.", so,
         mood = 0.8, tension = 0.15, size = medium, hold = 1.2),
  ]).approved

func luma(c: Vec3): float32 =
  0.2126'f32 * c[0] + 0.7152'f32 * c[1] + 0.0722'f32 * c[2]

proc buildStoryComposedScene(): ComposedScene =
  # Intentionally place `cameras:` BEFORE `story testPlan` to prove order independence!
  composeScene("spine_proof"):
    look lookIndustrialYard()
    set:
      yard size = 16.0, finish = weatheredAsphalt(), surroundings = false
    hero:
      vessel "mug", at = (0.4, 0.78, 0.0), finish = ceramicWhite()
    actors:
      actor "maya", at = (-0.6, 0.0, 0.9), facing = (0.4, 0.0, 0.0), outfit = ofBarista, build = abAverage
      walk  "maya", to = (0.2, 0.0, 0.5), fromBeat = "dark", toBeat = "turn"
      lookAt "maya", "mug", beat = "turn", after = 0.1
      say   "maya", "Finally.", beat = "turn", after = 0.2, duration = 0.8
    fx:
      burst beat = "turn", (0.4, 0.8, 0.0), radius = 0.4, density = 0.35, duration = 0.6, tag = "latch_puff", impulse = 0.9
    cameras:
      beat "dark", eye = (2.2, 1.3, 2.8), aim = (0.0, 0.8, 0.0), mm = 32, fstop = 4.0
      cut  "reveal", beat = "turn", after = 0.1, eye = (1.1, 1.15, 1.4), aim = (0.4, 0.8, 0.0), mm = 50, fstop = 2.8
      beat "after", eye = (1.8, 1.25, 2.1), aim = (0.4, 0.8, 0.0), mm = 40, fstop = 4.0
    channel "latch_open", proc(t: Tick): float32 =
      testPlan.amount("turn", t)
    story testPlan, relight = true, fromLeft = false

proc testStoryBindingAndRelight() =
  var seenDarkBeat, seenTurnBeat = ""
  var seenTurnProgMid = -1'f32
  let sc = buildStoryComposedScene()
  discard sc.stage.addLayer(proc(ex: var Exposure, ctx: SceneContext) =
    if ctx.tick == secs(0.5):
      seenDarkBeat = ctx.beatName
    elif ctx.tick == secs(2.6):
      seenTurnBeat = ctx.beatName
      seenTurnProgMid = ctx.beatProgress
  )

  doAssert sc.hasStory
  doAssert sc.reviewFrames(24) == testPlan.reviewFrames(24)
  doAssert abs(sc.durationSec() - float32(testPlan.duration)) < 1e-4'f32
  doAssert sc.beatTick("turn") == testPlan.at("turn")
  doAssert abs(sc.beatStartSec("turn", after = 0.25) - 2.25'f32) < 1e-4'f32

  # Verify camera cuts landed on exact story ticks
  doAssert sc.stage.shots.len == 3
  doAssert sc.stage.shots[0].name == "dark" and sc.stage.shots[0].startTick == Tick(0)
  doAssert sc.stage.shots[1].name == "reveal" and sc.stage.shots[1].startTick == testPlan.at("turn", 0.1)
  doAssert sc.stage.shots[2].name == "after" and sc.stage.shots[2].startTick == testPlan.at("after")

  # Verify actor beat timings resolved from the plan
  doAssert sc.castActors.len == 1
  doAssert abs(sc.castActors[0].walks[0].fromSec - 0.0'f32) < 1e-4'f32
  doAssert abs(sc.castActors[0].walks[0].toSec - 2.0'f32) < 1e-4'f32
  doAssert abs(sc.castActors[0].looks[0].atSec - 2.1'f32) < 1e-4'f32
  doAssert abs(sc.castActors[0].dialogues[0].atSec - 2.2'f32) < 1e-4'f32

  # Verify automatic motivated relighting and SceneContext beat state
  let ed = sc.compileEdit()
  let exDark = ed.compositionAt(secs(0.5))(secs(0.5))
  let exTurn = ed.compositionAt(secs(2.6))(secs(2.6))
  doAssert seenDarkBeat == "dark", "Expected ctx.beatName='dark', got " & seenDarkBeat
  doAssert seenTurnBeat == "turn", "Expected ctx.beatName='turn', got " & seenTurnBeat
  doAssert seenTurnProgMid > 0.4'f32 and seenTurnProgMid < 0.6'f32,
    "Expected midpoint beatProgress ~0.5, got " & $seenTurnProgMid
  doAssert exTurn.light.sun.energy.luma > exDark.light.sun.energy.luma * 2.5'f32,
    "Expected story relighting to brighten sun significantly from dark (level 0.2) to turn (level 0.75)"
  doAssert dot(exTurn.light.sun.axis, exDark.light.sun.axis) < 0.95'f32,
    "Expected story relighting to shift sun azimuth/elevation between beats"

proc testCueSheetAndSceneCli() =
  var sc = buildStoryComposedScene()
  let cs = sc.exportCueSheet(fps = 24)
  doAssert cs.title == "spine_proof"
  doAssert cs.fps == 24
  doAssert cs.frames == testPlan.frameCount(24)
  doAssert cs.shots.len == 3
  doAssert cs.shots[0].name == "dark" and cs.shots[0].firstFrame == 0
  doAssert cs.shots[1].name == "reveal" and cs.shots[1].lensMm == 50.0'f32
  doAssert cs.shots[2].name == "after" and cs.shots[2].pastFrame == cs.frames

  var sawBurst = false
  for h in cs.impacts:
    if h.kind == "vfx_burst" and h.source == "latch_puff":
      sawBurst = true
      doAssert abs(h.tSec - 2.0'f32) < 1e-3'f32
  doAssert sawBurst, "Expected VFX burst in exported CueSheet"
  doAssert cs.curveAt("latch_open", 0.5'f32) < 0.01'f32
  doAssert cs.curveAt("latch_open", 3.5'f32) > 0.99'f32

  # Test `runSceneCli` with `--cues`, custom grade parsing, and story review-frame defaults
  let tmpDir = getEnv("TMPDIR", "build/ci_tmp") / "test_scene_spine"
  createDir(tmpDir)
  defer: removeDir(tmpDir)

  let customGrade = CompGrade(
    exposureStops: 0.1'f32, lift: vec3(0'f32, 0'f32, 0'f32),
    gamma: vec3(1'f32, 1'f32, 1'f32), gain: vec3(1'f32, 1'f32, 1'f32),
    contrast: 1.1'f32, saturation: 1.05'f32, skyGain: vec3(1'f32, 1'f32, 1'f32),
    useAgx: true,
  )
  let custom = [("noir_test", customGrade)]
  let parsedCustom = parseSceneCliArgs(["--render", "--grade=noir_test", "--workers=4"], customGrades = custom)
  doAssert parsedCustom.grade == "noir_test" and parsedCustom.workers == 4 and parsedCustom.hasWorkers
  let parsedNone = parseSceneCliArgs(["--render", "--grade=none"])
  doAssert isGradeDisabled(parsedNone.grade)

  let cuesPath = tmpDir / "spine_cues.json"
  let cuesRes = runSceneCli(
    sc,
    cliArgs = parseSceneCliArgs(["--cues=" & cuesPath]),
    defaultOutDir = tmpDir,
  )
  doAssert cuesRes["mode"].getStr() == "cues"
  doAssert fileExists(cuesPath)
  let loaded = readCuesJson(cuesPath)
  doAssert loaded.shots.len == 3 and loaded.frames == testPlan.frameCount(24)

  # Default frames when omitted come from the attached story plan!
  let inspectRes = runSceneCli(
    sc,
    cliArgs = parseSceneCliArgs(["--inspect", "--json"]),
    exitOnAuditFail = false,
  )
  doAssert inspectRes["frames"].len == testPlan.reviewFrames(24).len
  doAssert inspectRes.hasKey("audioImpacts")

proc testCompileTimeRejections() =
  # Duplicate `story` directive must fail at compile time
  doAssert not compiles((block:
    discard composeScene("bad_dup_story"):
      story testPlan
      story testPlan
      cameras:
        cut "w", at = secs(0.0), eye = (1.0, 1.0, 2.0), aim = (0.0, 0.5, 0.0)
  ))
  # Conflicting `at =` and `beat =` on a camera cut must fail at compile time
  doAssert not compiles((block:
    discard composeScene("bad_cut_both"):
      story testPlan
      cameras:
        cut "w", at = secs(0.0), beat = "dark", eye = (1.0, 1.0, 2.0), aim = (0.0, 0.5, 0.0)
  ))
  # Redundant `beat =` on a `beat` camera directive must fail at compile time
  doAssert not compiles((block:
    discard composeScene("bad_beat_dup"):
      story testPlan
      cameras:
        beat "dark", beat = "turn", eye = (1.0, 1.0, 2.0), aim = (0.0, 0.5, 0.0)
  ))
  # Conflicting `atSec =` and `beat =` on actor `say` must fail at compile time
  doAssert not compiles((block:
    discard composeScene("bad_say_both"):
      story testPlan
      actors:
        actor "maya", at = (0.0, 0.0, 0.0)
        say "maya", "hi", atSec = 1.0, beat = "dark"
      cameras:
        beat "dark", eye = (1.0, 1.0, 2.0), aim = (0.0, 0.5, 0.0)
  ))

when isMainModule:
  testStoryBindingAndRelight()
  testCueSheetAndSceneCli()
  testCompileTimeRejections()
  echo "PASS: scene_spine (story + composeScene + relight + exportCueSheet + scene_cli + compile-fail checks)"
