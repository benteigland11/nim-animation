## Standalone test suite for Ticket G5-DSL (src/dsl/).
## Run:
##   nim c -r --mm:orc --path:. --nimcache:/tmp/nimcache_dsl -o:/tmp/nimbin_dsl_run tests/dsl/run.nim
##   nim c -r -d:release --mm:orc --path:. --nimcache:/tmp/nimcache_dsl_rel -o:/tmp/nimbin_dsl_run_rel tests/dsl/run.nim

import std/[json, macros, os, osproc, strformat, strutils]
import ../../contracts/v1
import ../../src/dsl/api as dslApi
import ../../src/author/api as authorApi
import ../../src/reader/api as readerApi
import ../../src/planner/api as plannerApi
import ../../src/sampler/api as samplerApi
import ../../src/inspection/api as inspectionApi
import ../../src/clock/api as clockApi
import ../../src/math/api as mathApi

proc hasErrors(issues: openArray[Issue]): bool =
  for iss in issues:
    if iss.severity == Severity.error:
      return true
  false

proc f32Bits(x: float32): uint32 {.inline.} =
  cast[uint32](x)

proc vec3BitEq(a, b: Vec3): bool =
  f32Bits(a[0]) == f32Bits(b[0]) and
  f32Bits(a[1]) == f32Bits(b[1]) and
  f32Bits(a[2]) == f32Bits(b[2])

proc camBitEq(a, b: Camera): bool =
  vec3BitEq(Vec3(a.eye), Vec3(b.eye)) and
  vec3BitEq(Vec3(a.target), Vec3(b.target)) and
  vec3BitEq(Vec3(a.up), Vec3(b.up)) and
  f32Bits(a.vfovRad) == f32Bits(b.vfovRad) and
  f32Bits(a.nearM) == f32Bits(b.nearM) and
  f32Bits(a.farM) == f32Bits(b.farM)

proc affineBitEq(a, b: Affine[Local, World]): bool =
  for c in 0..3:
    for r in 0..3:
      if f32Bits(a.cols[c][r]) != f32Bits(b.cols[c][r]):
        return false
  true

proc shotsContentEqual(a, b: Shot): bool =
  ## Compares normalized Shot records excluding source Spans.
  if string(a.id) != string(b.id): return false
  if a.rate != b.rate or a.frames != b.frames: return false
  if not camBitEq(a.camera, b.camera): return false
  if a.boxes.len != b.boxes.len: return false
  for i in 0 ..< a.boxes.len:
    if string(a.boxes[i].id) != string(b.boxes[i].id): return false
    if not vec3BitEq(Vec3(a.boxes[i].home), Vec3(b.boxes[i].home)): return false
    if not vec3BitEq(a.boxes[i].extent, b.boxes[i].extent): return false
    if not vec3BitEq(a.boxes[i].albedo, b.boxes[i].albedo): return false
  if a.events.len != b.events.len: return false
  for i in 0 ..< a.events.len:
    if string(a.events[i].id) != string(b.events[i].id): return false
    if string(a.events[i].after) != string(b.events[i].after): return false
    if int64(a.events[i].delta) != int64(b.events[i].delta): return false
  if a.tracks.len != b.tracks.len: return false
  for i in 0 ..< a.tracks.len:
    if string(a.tracks[i].target) != string(b.tracks[i].target): return false
    if string(a.tracks[i].first) != string(b.tracks[i].first): return false
    if string(a.tracks[i].last) != string(b.tracks[i].last): return false
    if not vec3BitEq(Vec3(a.tracks[i].a), Vec3(b.tracks[i].a)): return false
    if not vec3BitEq(Vec3(a.tracks[i].b), Vec3(b.tracks[i].b)): return false
  if a.bindings.len != b.bindings.len: return false
  for i in 0 ..< a.bindings.len:
    if string(a.bindings[i].parent) != string(b.bindings[i].parent): return false
    if string(a.bindings[i].child) != string(b.bindings[i].child): return false
    if string(a.bindings[i].first) != string(b.bindings[i].first): return false
    if string(a.bindings[i].last) != string(b.bindings[i].last): return false
    if not vec3BitEq(Vec3(a.bindings[i].offset), Vec3(b.bindings[i].offset)): return false
  true

proc snapshotsBitEqual(a, b: Snapshot): bool =
  if int64(a.tick) != int64(b.tick): return false
  if not camBitEq(a.camera, b.camera): return false
  if a.instances.len != b.instances.len: return false
  for i in 0 ..< a.instances.len:
    if string(a.instances[i].id) != string(b.instances[i].id): return false
    if not affineBitEq(a.instances[i].toWorld, b.instances[i].toWorld): return false
    if not vec3BitEq(a.instances[i].extent, b.instances[i].extent): return false
    if not vec3BitEq(a.instances[i].albedo, b.instances[i].albedo): return false
  true

# Compact defineShot form test (generates exported typed proc with inferred param types)
dslApi.defineShot compactTransferDsl(
    contactFrame = 36'i64,
    cargoAlbedo = [0.9'f32, 0.3'f32, 0.04'f32]
), name = "transfer", fps = 30, frames = 240:
  camera eye = (4, 3.3, 7), target = (0, 1, 0), up = (0, 1, 0), vfov = 0.62, near = 0.1, far = 40
  box cargo, at = (-1, 0.3, 0), size = (0.8, 0.6, 0.6), color = cargoAlbedo
  box floor, at = (0, -0.05, 0), size = (12, 0.1, 12), color = (0.12, 0.15, 0.2)
  box head,  at = (-1, 1.7, 0), size = (0.52, 0.2, 0.46), color = (0.08, 0.55, 0.55)
  at start = 0
  after contact = start + contactFrame
  after locked  = contact + 6
  after lift    = locked + 2
  after high    = lift + 30
  after cross   = high + 10
  after arrive  = cross + 60
  after lower   = arrive + 10
  after land    = lower + 30
  after release = land + 6
  after clear   = release + 6
  after park    = clear + 30
  move head, start -> contact, (-1, 1.7, 0) -> (-1, 0.7, 0)
  move head, lift  -> high,    (-1, 0.7, 0) -> (-1, 1.7, 0)
  move head, cross -> arrive,  (-1, 1.7, 0) -> (1, 1.7, 0)
  move head, lower -> land,    (1, 1.7, 0)  -> (1, 0.7, 0)
  move head, clear -> park,    (1, 0.7, 0)  -> (1, 1.7, 0)
  attach cargo to head, locked .. release, offset = (0, -0.4, 0)

# ---------------------------------------------------------------------------
# TEST 1: Exact Bitwise Equivalence (DSL == JSON reader == Nim author across 240 frames)
# ---------------------------------------------------------------------------
block testExactEquivalence:
  let jsonText = readFile("contracts/transfer.json")
  let jsonShotRep = readerApi.readShot(jsonText, "contracts/transfer.json")
  doAssert not hasErrors(jsonShotRep.issues)

  let authorShotRep = authorApi.buildShot()
  doAssert not hasErrors(authorShotRep.issues)

  let dslShotRep = dslApi.buildTransferDsl()
  doAssert not hasErrors(dslShotRep.issues)

  let compactShotRep = compactTransferDsl()
  doAssert not hasErrors(compactShotRep.issues)

  doAssert shotsContentEqual(dslShotRep.value, jsonShotRep.value),
    "buildTransferDsl() normalized Shot differs from contracts/transfer.json!"
  doAssert shotsContentEqual(dslShotRep.value, authorShotRep.value),
    "buildTransferDsl() normalized Shot differs from author.buildShot()!"
  doAssert shotsContentEqual(compactShotRep.value, jsonShotRep.value),
    "compactTransferDsl() normalized Shot differs from contracts/transfer.json!"

  # Check package-relative spans on DSL events
  for ev in dslShotRep.value.events:
    doAssert ev.source.path == "src/dsl/api.nim", "Unexpected DSL span path: " & ev.source.path
    doAssert ev.source.line > 0'i32 and ev.source.column > 0'i32
    doAssert not ev.source.path.startsWith("/")

  let jsonPlanRep = plannerApi.resolve(jsonShotRep.value)
  let authorPlanRep = plannerApi.resolve(authorShotRep.value)
  let dslPlanRep = plannerApi.resolve(dslShotRep.value)
  doAssert not hasErrors(jsonPlanRep.issues)
  doAssert not hasErrors(authorPlanRep.issues)
  doAssert not hasErrors(dslPlanRep.issues)
  doAssert dslPlanRep.value.cues.len == jsonPlanRep.value.cues.len
  for i in 0 ..< dslPlanRep.value.cues.len:
    doAssert string(dslPlanRep.value.cues[i].id) == string(jsonPlanRep.value.cues[i].id)
    doAssert int64(dslPlanRep.value.cues[i].tick) == int64(jsonPlanRep.value.cues[i].tick)

  # Bitwise comparison of all 240 Snapshots across DSL, JSON, and Author!
  for f in 0 ..< 240:
    let t = clockApi.tickAt(int64(f), Rate(num: 30, den: 1)).value
    let sJson = samplerApi.sample(jsonPlanRep.value, t).value
    let sAuth = samplerApi.sample(authorPlanRep.value, t).value
    let sDsl  = samplerApi.sample(dslPlanRep.value, t).value
    doAssert snapshotsBitEqual(sDsl, sJson), fmt"Bitwise Snapshot mismatch DSL vs JSON at frame {f}"
    doAssert snapshotsBitEqual(sDsl, sAuth), fmt"Bitwise Snapshot mismatch DSL vs Author at frame {f}"

  echo "[PASS] Test 1: buildTransferDsl() == contracts/transfer.json == author.buildShot() bitwise across Shot, Plan & all 240 Snapshots"

# ---------------------------------------------------------------------------
# TEST 2: Parametric Edit A (+6 frames) & Edit C (albedo-only) via DSL
# ---------------------------------------------------------------------------
block testParametricEdits:
  let basePlan = plannerApi.resolve(dslApi.buildTransferDsl().value).value
  let editAShotRep = dslApi.buildTransferDsl(contactFrame = 42)
  doAssert not hasErrors(editAShotRep.issues)
  let editAPlan = plannerApi.resolve(editAShotRep.value).value
  doAssert inspectionApi.transferAssertions(editAPlan).len == 0

  # Verify Edit A matches authorApi.buildTransfer(contactFrame = 42)
  let authorEditA = authorApi.buildTransfer(contactFrame = 42).value
  doAssert shotsContentEqual(editAShotRep.value, authorEditA)

  let newAlbedo: Vec3 = [0.15'f32, 0.75'f32, 0.25'f32]
  let editCShotRep = dslApi.buildTransferDsl(cargoAlbedo = newAlbedo)
  doAssert not hasErrors(editCShotRep.issues)
  let editCPlan = plannerApi.resolve(editCShotRep.value).value
  let authorEditC = authorApi.buildTransfer(cargoAlbedo = newAlbedo).value
  doAssert shotsContentEqual(editCShotRep.value, authorEditC)

  var baseSnaps, editASnaps, editCSnaps = newSeq[Snapshot](240)
  for f in 0 ..< 240:
    let t = clockApi.tickAt(int64(f), Rate(num: 30, den: 1)).value
    baseSnaps[f] = samplerApi.sample(basePlan, t).value
    editASnaps[f] = samplerApi.sample(editAPlan, t).value
    editCSnaps[f] = samplerApi.sample(editCPlan, t).value

  doAssert inspectionApi.compareShots(basePlan, editAPlan, baseSnaps, editASnaps, "contact-plus-six").len == 0
  doAssert inspectionApi.compareShots(basePlan, editCPlan, baseSnaps, editCSnaps, "albedo-only").len == 0
  echo "[PASS] Test 2: Parametric Edit A (contactFrame=42) & Edit C (cargoAlbedo) verified across 240 frames"

# ---------------------------------------------------------------------------
# TEST 3: `expect` Ordering Assertions (pass on valid shot, TIME003 on Edit B)
# ---------------------------------------------------------------------------
block testExpectAssertions:
  # Valid shotSpec passes verifyShotSpec cleanly
  let validSpec = dslApi.buildTransferSpecDsl(contactFrame = 42)
  doAssert validSpec.rules.len == 5
  let verifiedPlan = dslApi.verifyShotSpec(validSpec)
  doAssert not hasErrors(verifiedPlan.issues), "Expected valid ShotSpec, got: " & $verifiedPlan.issues

  # Broken ordering (Edit B: contact=42 -> locked=48, lift pinned to start+44)
  let cFrame = 42'i64
  let brokenSpec = dslApi.shotSpec("transfer_edit_b", fps = 30, frames = 240):
    camera eye = (4, 3.3, 7), target = (0, 1, 0), up = (0, 1, 0), vfov = 0.62, near = 0.1, far = 40
    box cargo, at = (-1, 0.3, 0), size = (0.8, 0.6, 0.6), color = (0.9, 0.3, 0.04)
    box floor, at = (0, -0.05, 0), size = (12, 0.1, 12), color = (0.12, 0.15, 0.2)
    box head,  at = (-1, 1.7, 0), size = (0.52, 0.2, 0.46), color = (0.08, 0.55, 0.55)
    at start = 0
    after contact = start + cFrame
    after locked  = contact + 6
    after lift    = start + 44
    after high    = lift + 30
    after release = high + 10
    expect contact <= locked
    expect locked <= lift, delta = 2

  doAssert not hasErrors(brokenSpec.shot.issues)
  let brokenPlanRep = dslApi.verifyShotSpec(brokenSpec)
  doAssert hasErrors(brokenPlanRep.issues), "Expected TIME003 on broken Edit B ShotSpec"
  doAssert brokenPlanRep.issues[0].code == "TIME003"
  doAssert string(brokenPlanRep.issues[0].subject) == "lift"
  doAssert int64(brokenPlanRep.issues[0].tick) == 70400'i64
  doAssert brokenPlanRep.issues[0].message == "Lift starts at frame 44, four frames before lock at 48."
  doAssert brokenPlanRep.issues[0].hint == "Set lift.after to locked and lift.delta to 2 frames."
  doAssert brokenPlanRep.issues[0].source.path == "tests/dsl/run.nim"
  doAssert brokenPlanRep.issues[0].source.line > 0'i32
  echo "[PASS] Test 3: expect rules pass on valid ShotSpec and emit exact TIME003 with caller Span on Edit B"

# ---------------------------------------------------------------------------
# TEST 4: Macro Expansion Readability & Plain-Proc Equivalence (SPEC §2.2)
# ---------------------------------------------------------------------------
macro captureExpandedStr(expr: typed): string =
  newLit(repr(expr))

block testMacroExpansionAndPlainProc:
  # Verify macro expands to clean, readable calls to authorApi/mathApi procs
  let expanded = captureExpandedStr:
    dslApi.shot("mini", fps = (30000, 1001), frames = 60):
      camera eye = (0, 2, 5), target = (0, 0, 0), vfov = 0.7
      box cube, at = (0, 0.5, 0), size = (1, 1, 1), color = (0.2, 0.6, 0.8)
      at t0 = 0
      after t1 = t0 + 30
      move cube, t0 -> t1, (0, 0.5, 0) -> (2, 0.5, 0)
  doAssert "initShot" in expanded and "makeCamera" in expanded and "finish" in expanded,
    "Expanded DSL AST should cleanly lower to plain builder procs, got:\n" & expanded

  # Direct equivalence against hand-written plain-proc ShotBuilder
  let dslMini = dslApi.shot("mini", fps = (30000, 1001), frames = 60):
    camera eye = (0, 2, 5), target = (0, 0, 0), vfov = 0.7
    box cube, at = (0, 0.5, 0), size = (1, 1, 1), color = (0.2, 0.6, 0.8)
    at t0 = 0
    after t1 = t0 + 30
    move cube, t0 -> t1, (0, 0.5, 0) -> (2, 0.5, 0)

  let cam = mathApi.makeCamera(
    mathApi.worldPoint(0, 2, 5), mathApi.worldPoint(0, 0, 0),
    mathApi.worldDirection(0, 1, 0), mathApi.radians(0.7'f32),
    mathApi.metres(0.1'f32), mathApi.metres(40.0'f32)
  ).value
  var b = authorApi.initShot("mini", Rate(num: 30000, den: 1001), 60, cam)
  let c = b.box("cube", mathApi.worldPoint(0, 0.5, 0), [1.0'f32, 1.0'f32, 1.0'f32], [0.2'f32, 0.6'f32, 0.8'f32])
  let e0 = b.at("t0", 0)
  let e1 = b.after("t1", e0, 30)
  b.move(c, e0, e1, mathApi.worldPoint(0, 0.5, 0), mathApi.worldPoint(2, 0.5, 0))
  let plainMini = b.finish()

  doAssert not hasErrors(dslMini.issues) and not hasErrors(plainMini.issues)
  doAssert shotsContentEqual(dslMini.value, plainMini.value)
  echo "[PASS] Test 4: Readable macro expansion & plain-proc ShotBuilder equivalence (incl. 30000/1001 rational fps)"

# ---------------------------------------------------------------------------
# TEST 5: Compile-Rejection Negative Suite via `nim check` (+ Positive Controls)
# ---------------------------------------------------------------------------
block testCompileRejections:
  let tmpDir = "/tmp/nim_dsl_compile_tests"
  createDir(tmpDir)
  let repoRoot = getCurrentDir()

  proc runNimCheck(name, body: string, expectSuccess: bool, expectedSubstr: string = "") =
    let fpath = tmpDir / (name & ".nim")
    let src = "import \"" & repoRoot / "src/dsl/api" & "\"\n" & body & "\n"
    writeFile(fpath, src)
    let cmd = fmt"nim check --mm:orc --path:{quoteShell(repoRoot)} --nimcache:/tmp/nimcache_dsl_neg {quoteShell(fpath)}"
    let (output, code) = execCmdEx(cmd)
    if expectSuccess:
      doAssert code == 0, fmt"Positive control '{name}' failed nim check (exit {code}):\n{output}"
    else:
      doAssert code != 0, fmt"Negative test '{name}' unexpectedly PASSED nim check!\n{output}"
      if expectedSubstr.len > 0:
        doAssert expectedSubstr in output,
          fmt"Negative test '{name}' failed, but missing expected diagnostic '{expectedSubstr}':\n{output}"

  # Positive controls (importing ONLY src/dsl/api!)
  runNimCheck("pos_basic_shot", """
let r = shot("ok_shot", fps = 30, frames = 120):
  camera eye = (4, 3, 7), target = (0, 1, 0), vfov = 0.62
  box a, at = (0, 0.5, 0), size = (1, 1, 1), color = (0.5, 0.5, 0.5)
  box b, at = (0, 1.5, 0), size = (0.5, 0.5, 0.5), color = (0.2, 0.7, 0.7)
  at s = 0
  after e = s + 30
  move b, s -> e, (0, 1.5, 0) -> (1, 1.5, 0)
  attach a to b, s .. e, offset = (0, -1, 0)
  expect s < e
discard r
""", expectSuccess = true)

  runNimCheck("pos_define_shot", """
defineShot("ok_def", fps = 30, frames = 120):
  proc buildOk*(delta: int64 = 10): Report[Shot] =
    camera eye = (4, 3, 7), target = (0, 1, 0), vfov = 0.62
    box a, at = (0, 0.5, 0), size = (1, 1, 1), color = (0.5, 0.5, 0.5)
    at s = 0
    after e = s + delta
discard buildOk()
""", expectSuccess = true)

  # Negative 1: undeclared box in move
  runNimCheck("neg_undecl_box_move", """
let r = shot("bad", fps = 30, frames = 120):
  camera eye = (4, 3, 7), target = (0, 1, 0), vfov = 0.62
  at s = 0
  after e = s + 10
  move ghost, s -> e, (0, 0, 0) -> (1, 0, 0)
discard r
""", expectSuccess = false, expectedSubstr = "REF001")

  # Negative 2: undeclared predecessor event in after
  runNimCheck("neg_undecl_ev_after", """
let r = shot("bad", fps = 30, frames = 120):
  camera eye = (4, 3, 7), target = (0, 1, 0), vfov = 0.62
  after e = missingPred + 10
discard r
""", expectSuccess = false, expectedSubstr = "REF001")

  # Negative 3: undeclared event in move
  runNimCheck("neg_undecl_ev_move", """
let r = shot("bad", fps = 30, frames = 120):
  camera eye = (4, 3, 7), target = (0, 1, 0), vfov = 0.62
  box a, at = (0, 0, 0), size = (1, 1, 1), color = (0.5, 0.5, 0.5)
  at s = 0
  move a, s -> missingEnd, (0, 0, 0) -> (1, 0, 0)
discard r
""", expectSuccess = false, expectedSubstr = "REF001")

  # Negative 4: undeclared event in attach
  runNimCheck("neg_undecl_ev_attach", """
let r = shot("bad", fps = 30, frames = 120):
  camera eye = (4, 3, 7), target = (0, 1, 0), vfov = 0.62
  box a, at = (0, 0, 0), size = (1, 1, 1), color = (0.5, 0.5, 0.5)
  box b, at = (0, 1, 0), size = (1, 1, 1), color = (0.5, 0.5, 0.5)
  at s = 0
  attach a to b, s .. missingRel, offset = (0, -1, 0)
discard r
""", expectSuccess = false, expectedSubstr = "REF001")

  # Negative 5: undeclared event in expect
  runNimCheck("neg_undecl_ev_expect", """
let r = shotSpec("bad", fps = 30, frames = 120):
  camera eye = (4, 3, 7), target = (0, 1, 0), vfov = 0.62
  at s = 0
  expect s < missingEv
discard r
""", expectSuccess = false, expectedSubstr = "REF001")

  # Negative 6: duplicate box ID
  runNimCheck("neg_dup_box", """
let r = shot("bad", fps = 30, frames = 120):
  camera eye = (4, 3, 7), target = (0, 1, 0), vfov = 0.62
  box a, at = (0, 0, 0), size = (1, 1, 1), color = (0.5, 0.5, 0.5)
  box a, at = (1, 0, 0), size = (1, 1, 1), color = (0.5, 0.5, 0.5)
discard r
""", expectSuccess = false, expectedSubstr = "REF001")

  # Negative 7: duplicate event ID
  runNimCheck("neg_dup_event", """
let r = shot("bad", fps = 30, frames = 120):
  camera eye = (4, 3, 7), target = (0, 1, 0), vfov = 0.62
  at s = 0
  after s = s + 5
discard r
""", expectSuccess = false, expectedSubstr = "REF001")

  # Negative 8: self-attach (attach head to head)
  runNimCheck("neg_self_attach", """
let r = shot("bad", fps = 30, frames = 120):
  camera eye = (4, 3, 7), target = (0, 1, 0), vfov = 0.62
  box head, at = (0, 1, 0), size = (1, 1, 1), color = (0.5, 0.5, 0.5)
  at s = 0
  after e = s + 10
  attach head to head, s .. e, offset = (0, 0, 0)
discard r
""", expectSuccess = false, expectedSubstr = "BIND001")

  # Negative 9a & 9b: negative literal frame delta
  runNimCheck("neg_negative_delta_add", """
let r = shot("bad", fps = 30, frames = 120):
  camera eye = (4, 3, 7), target = (0, 1, 0), vfov = 0.62
  at s = 10
  after e = s + -2
discard r
""", expectSuccess = false, expectedSubstr = "TIME002")

  runNimCheck("neg_negative_delta_sub", """
let r = shot("bad", fps = 30, frames = 120):
  camera eye = (4, 3, 7), target = (0, 1, 0), vfov = 0.62
  at s = 10
  after e = s - 2
discard r
""", expectSuccess = false, expectedSubstr = "TIME002")

  # Negative 10: out-of-range literal frame (> shot frames)
  runNimCheck("neg_oob_frame", """
let r = shot("bad", fps = 30, frames = 120):
  camera eye = (4, 3, 7), target = (0, 1, 0), vfov = 0.62
  at s = 0
  after e = s + 200
discard r
""", expectSuccess = false, expectedSubstr = "TIME002")

  # Negative 11: self-cycle on fresh event
  runNimCheck("neg_self_cycle", """
let r = shot("bad", fps = 30, frames = 120):
  camera eye = (4, 3, 7), target = (0, 1, 0), vfov = 0.62
  after loop = loop + 1
discard r
""", expectSuccess = false, expectedSubstr = "TIME001")

  # Negative 12: invalid camera at compile time (coincident eye/target)
  runNimCheck("neg_bad_camera", """
let r = shot("bad", fps = 30, frames = 120):
  camera eye = (1, 1, 1), target = (1, 1, 1), vfov = 0.62
  at s = 0
discard r
""", expectSuccess = false, expectedSubstr = "MATH001")

  echo "[PASS] Test 5: Compile-rejection suite (2 positive controls + 13 negative tests via nim check)"

# ---------------------------------------------------------------------------
# TEST 6: LLM Model-Facing API Index Generator (Markdown + JSON, SPEC §13)
# ---------------------------------------------------------------------------
block testLlmApiIndex:
  let md = dslApi.generateLlmApiIndex()
  let jsText = dslApi.generateLlmApiIndexJson()
  let js = parseJson(jsText)

  doAssert js["version"].getInt == 1
  doAssert js["conventions"]["handedness"].getStr == "right-handed"
  doAssert js["conventions"]["upAxis"].getStr == "+Y"
  doAssert js["conventions"]["ticksPerSecond"].getInt == 48000
  doAssert js["contractTypes"].len == 13
  doAssert js["primitives"].len >= 10
  doAssert js["diagnostics"].len == 17

  # Every primitive documents space, units, valid/invalid examples, and localized repair
  for p in js["primitives"]:
    doAssert p["coordinateSpace"].getStr.len > 0
    doAssert p["units"].getStr.len > 0
    doAssert p["validExample"].getStr.len > 0
    doAssert p["invalidExample"].getStr.len > 0
    doAssert p["localizedRepair"].getStr.len > 0

  # All 17 SPEC §12 diagnostic codes present in BOTH Markdown and JSON
  const All17Codes = [
    "READ001", "REF001", "TIME001", "TIME002", "TIME003", "TRACK001",
    "BIND001", "MATH001", "KERN001", "KERN002", "LAYOUT001", "GL001",
    "NUM001", "VIEW001", "CONTACT001", "IO001", "CAP001"
  ]
  for code in All17Codes:
    doAssert code in md, "Missing diagnostic code in Markdown API index: " & code
    var foundJson = false
    for d in js["diagnostics"]:
      if d["code"].getStr == code:
        foundJson = true
        break
    doAssert foundJson, "Missing diagnostic code in JSON API index: " & code

  doAssert "cols[column][row]" in md and "48,000" in md and "Point[World]" in md
  let primCount = js["primitives"].len
  echo fmt"[PASS] Test 6: LLM API Index verified (Markdown={md.len}B, JSON={jsText.len}B, 13 reflected types, {primCount} primitives, 17/17 diagnostic codes)"

echo "ALL G5-DSL TESTS PASSED."
