## Standalone unit & acceptance tests for Ticket A (src/author/).
## Run:
##   nim c -r --mm:orc --path:. --nimcache:/tmp/nimcache_author -o:/tmp/nimbin_author_run tests/author/run.nim
##   nim c -r -d:release --mm:orc --path:. --nimcache:/tmp/nimcache_author_rel -o:/tmp/nimbin_author_run_rel tests/author/run.nim

import std/[strformat, strutils, tables]
import ../../contracts/v1
import ../../contracts/ports
import ../../src/author/api
import ../../src/clock/api as clockApi
import ../../src/math/api as mathApi

# ---------------------------------------------------------------------------
# Compile-time port contract verification (SWARM.md)
# ---------------------------------------------------------------------------
let portCheckBuildShot: ports.BuildShot = api.buildShot
doAssert not portCheckBuildShot.isNil

# Helper to compute absolute ticks from normalized Event deltas
proc resolveAbsTicks(events: seq[Event]): Table[string, int64] =
  result = initTable[string, int64]()
  for e in events:
    let base = if string(e.after).len == 0: 0'i64 else: result[string(e.after)]
    result[string(e.id)] = base + int64(e.delta)

proc eventMap(events: seq[Event]): Table[string, Event] =
  result = initTable[string, Event]()
  for e in events:
    result[string(e.id)] = e

proc hasError(issues: seq[Issue]): bool =
  for iss in issues:
    if iss.severity == Severity.error:
      return true
  false

# ---------------------------------------------------------------------------
# TEST 1: Baseline canonical transfer via buildShot()
# ---------------------------------------------------------------------------
block testBaseline:
  let rep = api.buildShot()
  doAssert not hasError(rep.issues), "Expected valid baseline Shot, got: " & $rep.issues
  let s = rep.value

  doAssert string(s.id) == "transfer"
  doAssert s.rate.num == 30'i32 and s.rate.den == 1'i32
  doAssert s.frames == 240'i32

  # Camera verification
  doAssert Vec3(s.camera.eye) == [4.0'f32, 3.3'f32, 7.0'f32]
  doAssert Vec3(s.camera.target) == [0.0'f32, 1.0'f32, 0.0'f32]
  doAssert Vec3(s.camera.up) == [0.0'f32, 1.0'f32, 0.0'f32]
  doAssert abs(s.camera.vfovRad - 0.62'f32) < 1e-6'f32
  doAssert abs(s.camera.nearM - 0.1'f32) < 1e-6'f32
  doAssert abs(s.camera.farM - 40.0'f32) < 1e-6'f32

  # Boxes verification (cargo, floor, head)
  doAssert s.boxes.len == 3
  doAssert string(s.boxes[0].id) == "cargo"
  doAssert Vec3(s.boxes[0].home) == [-1.0'f32, 0.3'f32, 0.0'f32]
  doAssert s.boxes[0].extent == [0.8'f32, 0.6'f32, 0.6'f32]
  doAssert s.boxes[0].albedo == [0.9'f32, 0.3'f32, 0.04'f32]

  doAssert string(s.boxes[1].id) == "floor"
  doAssert Vec3(s.boxes[1].home) == [0.0'f32, -0.05'f32, 0.0'f32]
  doAssert s.boxes[1].extent == [12.0'f32, 0.1'f32, 12.0'f32]
  doAssert s.boxes[1].albedo == [0.12'f32, 0.15'f32, 0.2'f32]

  doAssert string(s.boxes[2].id) == "head"
  doAssert Vec3(s.boxes[2].home) == [-1.0'f32, 1.7'f32, 0.0'f32]
  doAssert s.boxes[2].extent == [0.52'f32, 0.2'f32, 0.46'f32]
  doAssert s.boxes[2].albedo == [0.08'f32, 0.55'f32, 0.55'f32]

  # All 12 normalized events & exact ticks
  doAssert s.events.len == 12
  let absTicks = resolveAbsTicks(s.events)
  let expectedFrames = [
    ("start", 0'i64), ("contact", 36'i64), ("locked", 42'i64),
    ("lift", 44'i64), ("high", 74'i64), ("cross", 84'i64),
    ("arrive", 144'i64), ("lower", 154'i64), ("land", 184'i64),
    ("release", 190'i64), ("clear", 196'i64), ("park", 226'i64)
  ]
  for (name, f) in expectedFrames:
    let expTick = f * 1600'i64
    doAssert absTicks[name] == expTick, fmt"Event {name}: expected {expTick}, got {absTicks[name]}"

  # Verify exact deltas and predecessors
  let evs = eventMap(s.events)
  doAssert string(evs["start"].after) == "" and int64(evs["start"].delta) == 0
  doAssert string(evs["contact"].after) == "start" and int64(evs["contact"].delta) == 57600
  doAssert string(evs["locked"].after) == "contact" and int64(evs["locked"].delta) == 9600
  doAssert string(evs["lift"].after) == "locked" and int64(evs["lift"].delta) == 3200
  doAssert absTicks["lift"] == 70400 and absTicks["park"] == 361600

  # Verify package-relative source spans on every event
  for e in s.events:
    doAssert e.source.path == "src/author/api.nim", "Unexpected span path: " & e.source.path
    doAssert e.source.line > 0'i32 and e.source.column > 0'i32, "Expected 1-based line/col"
    doAssert not e.source.path.startsWith("/"), "Absolute host path leaked into Span"

  # Tracks & bindings
  doAssert s.tracks.len == 5
  doAssert string(s.tracks[0].target) == "head" and string(s.tracks[0].first) == "start" and string(s.tracks[0].last) == "contact"
  doAssert Vec3(s.tracks[0].a) == [-1.0'f32, 1.7'f32, 0.0'f32] and Vec3(s.tracks[0].b) == [-1.0'f32, 0.7'f32, 0.0'f32]
  doAssert string(s.tracks[4].first) == "clear" and string(s.tracks[4].last) == "park"

  doAssert s.bindings.len == 1
  doAssert string(s.bindings[0].parent) == "head" and string(s.bindings[0].child) == "cargo"
  doAssert string(s.bindings[0].first) == "locked" and string(s.bindings[0].last) == "release"
  doAssert Vec3(s.bindings[0].offset) == [0.0'f32, -0.4'f32, 0.0'f32]
  echo "[PASS] Test 1: buildShot() canonical baseline (12 events, 5 tracks, 1 binding, exact ticks & spans)"

# ---------------------------------------------------------------------------
# TEST 2: Edit A (contactFrame = 42) shifts ALL downstream events by +6 frames
# ---------------------------------------------------------------------------
block testEditA:
  let base = api.buildShot().value
  let editARep = api.buildTransfer(contactFrame = 42)
  doAssert not hasError(editARep.issues), "Expected valid Edit A, got: " & $editARep.issues
  let rev = editARep.value

  let baseTicks = resolveAbsTicks(base.events)
  let revTicks = resolveAbsTicks(rev.events)

  doAssert revTicks["start"] == 0'i64
  for name in ["contact", "locked", "lift", "high", "cross", "arrive",
               "lower", "land", "release", "clear", "park"]:
    doAssert revTicks[name] == baseTicks[name] + 6'i64 * 1600'i64,
      fmt"Edit A event '{name}': expected {baseTicks[name] + 9600}, got {revTicks[name]}"

  doAssert revTicks["contact"] == 42 * 1600
  doAssert revTicks["locked"] == 48 * 1600
  doAssert revTicks["lift"] == 50 * 1600
  doAssert revTicks["park"] == 232 * 1600

  # Camera, boxes, albedos, IDs, rate, frames untouched
  doAssert rev.rate == base.rate
  doAssert rev.frames == base.frames
  doAssert Vec3(rev.camera.eye) == Vec3(base.camera.eye)
  doAssert Vec3(rev.camera.target) == Vec3(base.camera.target)
  doAssert rev.boxes.len == base.boxes.len
  for i in 0 ..< base.boxes.len:
    doAssert string(rev.boxes[i].id) == string(base.boxes[i].id)
    doAssert Vec3(rev.boxes[i].home) == Vec3(base.boxes[i].home)
    doAssert rev.boxes[i].extent == base.boxes[i].extent
    doAssert rev.boxes[i].albedo == base.boxes[i].albedo
  echo "[PASS] Test 2: Edit A (contact=42) shifts all downstream events +6 frames (+9600 ticks), preserves invariants"

# ---------------------------------------------------------------------------
# TEST 3: Edit B (contact=42, lift pinned to start+44) and repair
# ---------------------------------------------------------------------------
block testEditB:
  let editBRep = api.buildTransfer(contactFrame = 42, pinLiftAtStartFrame = 44)
  doAssert not hasError(editBRep.issues), "Edit B is clock-valid (caught by Q transferAssertions), got: " & $editBRep.issues
  let bShot = editBRep.value
  let evs = eventMap(bShot.events)
  let absTicks = resolveAbsTicks(bShot.events)

  doAssert string(evs["lift"].after) == "start"
  doAssert int64(evs["lift"].delta) == 70400'i64
  doAssert absTicks["lift"] == 70400'i64
  doAssert absTicks["contact"] == 67200'i64
  doAssert absTicks["locked"] == 76800'i64
  doAssert evs["lift"].source.path == "src/author/api.nim"
  doAssert evs["lift"].source.line > 0'i32 and evs["lift"].source.column > 0'i32

  # Repair (pinLiftAtStartFrame = -1) matches Edit A identically
  let repaired = api.buildTransfer(contactFrame = 42, pinLiftAtStartFrame = -1).value
  let editA = api.buildTransfer(contactFrame = 42).value
  doAssert resolveAbsTicks(repaired.events) == resolveAbsTicks(editA.events)
  echo "[PASS] Test 3: Edit B (lift=start+44 -> tick 70400 while locked=76800) & repair match Edit A"

# ---------------------------------------------------------------------------
# TEST 4: Edit C (albedo-only) changes only cargo.albedo
# ---------------------------------------------------------------------------
block testEditC:
  let base = api.buildShot().value
  let newAlbedo: Vec3 = [0.15'f32, 0.55'f32, 0.85'f32]
  let editCRep = api.buildTransfer(cargoAlbedo = newAlbedo)
  doAssert not hasError(editCRep.issues)
  let rev = editCRep.value

  doAssert rev.boxes[0].albedo == newAlbedo
  doAssert rev.boxes[1].albedo == base.boxes[1].albedo
  doAssert rev.boxes[2].albedo == base.boxes[2].albedo
  doAssert resolveAbsTicks(rev.events) == resolveAbsTicks(base.events)
  doAssert rev.tracks.len == base.tracks.len
  doAssert rev.bindings.len == base.bindings.len
  echo "[PASS] Test 4: Edit C changes only cargo.albedo"

# ---------------------------------------------------------------------------
# TEST 5: Call-site Span capture from external caller + plain proc alternative
# ---------------------------------------------------------------------------
block testCallerSpans:
  let cam = mathApi.makeCamera(
    mathApi.worldPoint(0, 2, 5),
    mathApi.worldPoint(0, 0, 0),
    mathApi.worldDirection(0, 1, 0),
    mathApi.radians(0.7'f32),
    mathApi.metres(0.1'f32),
    mathApi.metres(50.0'f32)
  ).value

  var b = api.initShot("custom", Rate(num: 30000, den: 1001), 100, cam)
  let e0 = b.at("e0", frame = 0) # line check below
  let e1 = b.after("e1", e0, frames = 30)
  let explicitSpan = Span(path: "custom/scene.nim", line: 42'i32, column: 9'i32)
  let e2 = b.afterWithSpan("e2", e1, 10, explicitSpan)
  let boxA = b.box("a", mathApi.worldPoint(0, 0, 0), [1.0'f32, 1.0'f32, 1.0'f32], [0.5'f32, 0.5'f32, 0.5'f32])
  b.move(boxA, e0, e2, mathApi.worldPoint(0, 0, 0), mathApi.worldPoint(2, 0, 0))

  let rep = b.finish()
  doAssert not hasError(rep.issues), "Expected valid custom fractional-rate shot, got: " & $rep.issues
  let evs = eventMap(rep.value.events)
  doAssert evs["e0"].source.path == "tests/author/run.nim"
  doAssert evs["e0"].source.line > 150'i32 and evs["e0"].source.column > 0'i32
  doAssert evs["e1"].source.path == "tests/author/run.nim"
  doAssert evs["e1"].source.line == evs["e0"].source.line + 1'i32
  doAssert evs["e2"].source == explicitSpan

  # Verify exact fractional clock normalization via clockApi.tickAt
  let t30 = clockApi.tickAt(30, Rate(num: 30000, den: 1001)).value
  let t40 = clockApi.tickAt(40, Rate(num: 30000, den: 1001)).value
  doAssert int64(evs["e1"].delta) == int64(t30)
  doAssert int64(evs["e2"].delta) == int64(t40) - int64(t30)
  let e0Src = evs["e0"].source
  echo fmt"[PASS] Test 5: Call-site Span capture ({e0Src.path}:{e0Src.line}:{e0Src.column}) & plain proc + fractional rate verified"

# ---------------------------------------------------------------------------
# TEST 6: Negative tests (out-of-range contactFrame, negative delta, duplicate event ID, bad rate)
# ---------------------------------------------------------------------------
block testNegatives:
  # 6a. Out-of-range contactFrame -> park > 240 -> TIME002
  let oorRep = api.buildTransfer(contactFrame = 100)
  doAssert hasError(oorRep.issues), "Expected TIME002 for contactFrame=100 (park=290 > 240)"
  var foundTime002 = false
  for iss in oorRep.issues:
    if iss.code == "TIME002":
      foundTime002 = true
  doAssert foundTime002, "Expected TIME002, got: " & $oorRep.issues

  # 6b. Negative frame delta -> TIME002
  let negRep = api.buildTransfer(contactFrame = -5)
  doAssert hasError(negRep.issues)
  doAssert negRep.issues[0].code == "TIME002"

  # 6c. Duplicate event ID -> REF001 with accurate caller span
  let cam = api.buildShot().value.camera
  var dupB = api.initShot("dup_test", Rate(num: 30, den: 1), 100, cam)
  discard dupB.at("dup", frame = 0)
  discard dupB.at("dup", frame = 10)
  let dupRep = dupB.finish()
  doAssert hasError(dupRep.issues)
  var foundRef001 = false
  for iss in dupRep.issues:
    if iss.code == "REF001" and iss.source.path == "tests/author/run.nim":
      foundRef001 = true
  doAssert foundRef001, "Expected REF001 with tests/author/run.nim span, got: " & $dupRep.issues

  # 6d. Invalid rate -> TIME002
  var badRateB = api.initShot("bad_rate", Rate(num: 0, den: 1), 100, cam)
  discard badRateB.at("start", frame = 0)
  let badRateRep = badRateB.finish()
  doAssert hasError(badRateRep.issues)
  doAssert badRateRep.issues[0].code == "TIME002"

  echo "[PASS] Test 6: Negative cases (out-of-range, negative delta, duplicate ID REF001, bad rate TIME002)"

echo "ALL AUTHOR TESTS PASSED."
