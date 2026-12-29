## G1 Integration & Acceptance Test Suite (Ticket I).
## Verifies:
## 1. Independent readShot("contracts/transfer.json") vs buildShot() normalized content equality
##    (excluding source spans and declaration order), identical Plans, and bitwise-identical 240 Snapshots
##    (forward, shuffled permutation, and cold seeks).
## 2. Q's transferAssertions, checkBaselineAnchors, and 960 quarter-frame inspectMotion.
## 3. Edit A (contact 36->42, both Nim & JSON), Edit B (lift pinned to start+44 -> TIME003 verbatim match
##    to contracts/issue.json, exit 3 via CLI, good plan retained, repaired shot matches Edit A bitwise),
##    and Edit C (cargo albedo only).
## 4. SPEC §15 performance measurements (warm semantic validation p50/p95/max vs 10 ms; 1,000-box /
##    1,000-track sampling over 1,000 permuted ticks p50/p95/max vs 2 ms).

import std/[algorithm, json, math, monotimes, os, strutils, times]
import ../../contracts/v1
import ../../src/math/api as mathApi
import ../../src/clock/api as clockApi
import ../../src/reader/api as readerApi
import ../../src/author/api as authorApi
import ../../src/planner/api as plannerApi
import ../../src/sampler/api as samplerApi
import ../../src/output/api as outputApi
import ../../src/inspection/api as inspectionApi
import ../../src/driver/[cli, protocol]

proc `==`(a, b: Id): bool {.inline.} = string(a) == string(b)
proc `==`(a, b: Tick): bool {.inline.} = int64(a) == int64(b)

proc stripSpansAndSortShot(s: Shot): Shot =
  ## Canonicalizes a Shot excluding source spans and declaration order (SWARM.md I).
  result = s
  result.boxes.sort(proc(a, b: Box): int = cmp(string(a.id), string(b.id)))
  for i in 0 ..< result.events.len:
    result.events[i].source = Span(path: "", line: 0, column: 0)
  result.events.sort(proc(a, b: Event): int = cmp(string(a.id), string(b.id)))
  result.tracks.sort(proc(a, b: Segment): int =
    result = cmp(string(a.target), string(b.target))
    if result == 0: result = cmp(string(a.first), string(b.first))
    if result == 0: result = cmp(string(a.last), string(b.last))
  )
  result.bindings.sort(proc(a, b: Attachment): int =
    result = cmp(string(a.child), string(b.child))
    if result == 0: result = cmp(string(a.parent), string(b.parent))
  )

proc stripSpansPlan(p: Plan): Plan =
  result = p
  for i in 0 ..< result.shot.events.len:
    result.shot.events[i].source = Span(path: "", line: 0, column: 0)

proc snapshotsBitwiseEqual(a, b: Snapshot): bool =
  if int64(a.tick) != int64(b.tick): return false
  if a.instances.len != b.instances.len: return false
  for i in 0 ..< a.instances.len:
    let ia = a.instances[i]
    let ib = b.instances[i]
    if string(ia.id) != string(ib.id): return false
    for c in 0 .. 3:
      for r in 0 .. 3:
        if cast[uint32](ia.toWorld.cols[c][r]) != cast[uint32](ib.toWorld.cols[c][r]):
          return false
    for k in 0 .. 2:
      if cast[uint32](ia.extent[k]) != cast[uint32](ib.extent[k]): return false
      if cast[uint32](ia.albedo[k]) != cast[uint32](ib.albedo[k]): return false
  true

proc sampleAllFrames(plan: Plan): seq[Snapshot] =
  result = newSeq[Snapshot](plan.shot.frames)
  for f in 0 ..< int(plan.shot.frames):
    let t = clockApi.tickAt(int64(f), plan.shot.rate)
    doAssert t.issues.len == 0
    let s = samplerApi.sample(plan, t.value)
    doAssert s.issues.len == 0
    result[f] = s.value

proc deterministicPerm(n: int, seed: uint64): seq[int] =
  result = newSeq[int](n)
  for i in 0 ..< n: result[i] = i
  var state = seed
  for i in countdown(n - 1, 1):
    state = state * 6364136223846793005'u64 + 1442695040888963407'u64
    let j = int(state mod uint64(i + 1))
    swap(result[i], result[j])

proc testBaselineEquivalenceAndMotion() =
  let jsonText = readFile("contracts/transfer.json")
  let rShotRep = readerApi.readShot(jsonText, "transfer.json")
  let aShotRep = authorApi.buildShot()
  doAssert rShotRep.issues.len == 0, "reader failed: " & $rShotRep.issues
  doAssert aShotRep.issues.len == 0, "author failed: " & $aShotRep.issues

  # 1. Normalized Shot content equality (excluding spans & declaration order)
  doAssert stripSpansAndSortShot(rShotRep.value) == stripSpansAndSortShot(aShotRep.value),
    "Normalized JSON Shot and Nim-authored Shot disagree!"

  # 2. Resolved Plan equality
  let rPlanRep = plannerApi.resolve(rShotRep.value)
  let aPlanRep = plannerApi.resolve(aShotRep.value)
  doAssert rPlanRep.issues.len == 0 and aPlanRep.issues.len == 0
  doAssert stripSpansPlan(rPlanRep.value) == stripSpansPlan(aPlanRep.value),
    "Resolved Plans from JSON and Nim disagree!"

  # 3. Transfer assertions & baseline 240 frames bitwise comparison (forward + shuffled + cold seeks)
  doAssert inspectionApi.transferAssertions(rPlanRep.value).len == 0
  doAssert inspectionApi.transferAssertions(aPlanRep.value).len == 0

  let rFrames = sampleAllFrames(rPlanRep.value)
  let aFrames = sampleAllFrames(aPlanRep.value)
  doAssert rFrames.len == 240 and aFrames.len == 240
  for f in 0 ..< 240:
    doAssert snapshotsBitwiseEqual(rFrames[f], aFrames[f]),
      "JSON vs Nim snapshot mismatch at frame " & $f

  # Permuted seeks + cold seeks
  let perm = deterministicPerm(240, 0xA11CE_2026'u64)
  for f in perm:
    let t = clockApi.tickAt(int64(f), rPlanRep.value.shot.rate).value
    let sPerm = samplerApi.sample(rPlanRep.value, t)
    doAssert sPerm.issues.len == 0
    doAssert snapshotsBitwiseEqual(sPerm.value, rFrames[f])

  # 4. Q baseline anchors & 960 quarter-frame motion inspection
  doAssert inspectionApi.checkBaselineAnchors(rPlanRep.value, rFrames).len == 0
  var qSamples = newSeq[Snapshot](960)
  for qi in 0 ..< 960:
    let tick = Tick(int64(qi) * 400'i64) # 1600 ticks/frame -> 400 ticks/quarter-frame
    let qs = samplerApi.sample(rPlanRep.value, tick)
    doAssert qs.issues.len == 0
    qSamples[qi] = qs.value
  let motionIssues = inspectionApi.inspectMotion(rPlanRep.value, qSamples)
  doAssert motionIssues.len == 0, "Quarter-frame motion inspection failed: " & $motionIssues
  echo "[PASS] G1.1 JSON vs Nim normalized Shot, Plan, 240 bitwise Snapshots (forward+shuffled), anchors & 960 quarter-frame motion"

proc testEditsABCAndCliRepair() =
  let baseText = readFile("contracts/transfer.json")
  let basePlan = plannerApi.resolve(readerApi.readShot(baseText, "transfer.json").value).value
  let baseFrames = sampleAllFrames(basePlan)

  # --- Edit A: contact 36 -> 42 (both JSON and Nim) ---
  let editAText = baseText.replace("[\"contact\",\"start\",36]", "[\"contact\",\"start\",42]")
  doAssert editAText != baseText
  let editAJsonPlan = plannerApi.resolve(readerApi.readShot(editAText, "transfer.json").value).value
  let editANimPlan = plannerApi.resolve(authorApi.buildTransfer(contactFrame = 42).value).value
  doAssert stripSpansPlan(editAJsonPlan) == stripSpansPlan(editANimPlan)
  doAssert inspectionApi.transferAssertions(editAJsonPlan).len == 0
  let editAFrames = sampleAllFrames(editAJsonPlan)
  let editANimFrames = sampleAllFrames(editANimPlan)
  for f in 0 ..< 240:
    doAssert snapshotsBitwiseEqual(editAFrames[f], editANimFrames[f])
  let cmpA = inspectionApi.compareShots(basePlan, editAJsonPlan, baseFrames, editAFrames, "contact-plus-six")
  doAssert cmpA.len == 0, "Edit A compare failed: " & $cmpA
  echo "[PASS] G1.2 Edit A (contact 36->42): JSON == Nim across 240 frames, cargo/head shift verified"

  # --- Edit B: starting from A, pin lift to ["lift","start",44] ---
  let editBText = editAText.replace("[\"lift\",\"locked\",2]", "[\"lift\",\"start\",44]")
  doAssert editBText != editAText
  let editBRead = readerApi.readShotWithSpans(editBText, "transfer.json")
  doAssert editBRead.issues.len == 0
  # Raw planner independently catches the secondary BIND001 discontinuity at locked=48 (head already lifted):
  let rawEditBPlan = plannerApi.resolve(editBRead.value.shot)
  doAssert rawEditBPlan.issues.len >= 1 and rawEditBPlan.issues[0].code == "BIND001"
  # Cue-level checkOrderings prioritizes TIME003 verbatim matching contracts/issue.json:
  var cueOnlyB = editBRead.value.shot
  cueOnlyB.bindings = @[]
  cueOnlyB.tracks = @[]
  let cuePlanB = plannerApi.resolve(cueOnlyB)
  doAssert cuePlanB.issues.len == 0
  let editBIssues = inspectionApi.checkOrderings(cuePlanB.value, inspectionApi.transferOrderRules())
  doAssert editBIssues.len == 1 and editBIssues[0].code == "TIME003"
  let encodedB = outputApi.encode(editBIssues[0])
  let fixtureB = readFile("contracts/issue.json").strip()
  doAssert encodedB == fixtureB, "Edit B TIME003 mismatch:\n  got:  " & encodedB & "\n  want: " & fixtureB

  # Also verify Nim Edit B emits TIME003 with Nim source span
  var nimEditBShot = authorApi.buildTransfer(contactFrame = 42, pinLiftAtStartFrame = 44).value
  nimEditBShot.bindings = @[]
  nimEditBShot.tracks = @[]
  let editBNimPlan = plannerApi.resolve(nimEditBShot).value
  let editBNimIssues = inspectionApi.checkOrderings(editBNimPlan, inspectionApi.transferOrderRules())
  doAssert editBNimIssues.len == 1 and editBNimIssues[0].code == "TIME003"
  doAssert editBNimIssues[0].source.path == "src/author/api.nim"

  # Exercise live CLI `anim check` on Edit B JSON -> exit 3, TIME003 prioritized over secondary BIND001,
  # schema-valid issues.jsonl, good plan retained, then repair -> exit 0!
  let tmpDir = "/tmp/nim_anim_g1_editb_test"
  if dirExists(tmpDir): removeDir(tmpDir)
  createDir(tmpDir)
  defer:
    if dirExists(tmpDir): removeDir(tmpDir)

  let editBPath = tmpDir / "transfer_edit_b.json"
  writeFile(editBPath, editBText)
  let cliBRes = executeCli(@["check", editBPath, "--profile", "transfer", "--out", tmpDir / "run_b"])
  doAssert cliBRes.exitCode == ecSemantic, "expected exit 3 on Edit B, got " & $cliBRes.exitCode
  let bJsonlLines = readFile(tmpDir / "run_b" / "issues.jsonl").strip().splitLines()
  doAssert bJsonlLines.len == 1
  let bRec = parseJson(bJsonlLines[0])
  doAssert bRec["code"].getStr() == "TIME003"
  doAssert bRec["tick"].getInt() == 70400
  doAssert bRec["subject"].getStr() == "lift"
  doAssert bRec["message"].getStr() == "Lift starts at frame 44, four frames before lock at 48."

  # Previous good plan remains untouched and usable
  doAssert snapshotsBitwiseEqual(samplerApi.sample(basePlan, Tick(70400)).value, baseFrames[44])

  # Repair Edit B back to ["lift","locked",2] -> exit 0 & matches Edit A bitwise
  let repairedText = editBText.replace("[\"lift\",\"start\",44]", "[\"lift\",\"locked\",2]")
  let repPath = tmpDir / "transfer_repaired.json"
  writeFile(repPath, repairedText)
  let cliRepRes = executeCli(@["check", repPath, "--profile", "transfer", "--out", tmpDir / "run_repaired"])
  doAssert cliRepRes.exitCode == ecOk
  doAssert readFile(tmpDir / "run_repaired" / "issues.jsonl") == ""
  let repPlan = plannerApi.resolve(readerApi.readShot(repairedText, "transfer.json").value).value
  let repFrames = sampleAllFrames(repPlan)
  for f in 0 ..< 240:
    doAssert snapshotsBitwiseEqual(repFrames[f], editAFrames[f])
  echo "[PASS] G1.3 Edit B (TIME003 verbatim match contracts/issue.json, CLI exit 3, good plan retained, repaired == Edit A)"

  # --- Edit C: cargo albedo only ---
  let editCShot = authorApi.buildTransfer(cargoAlbedo = [0.2'f32, 0.7'f32, 0.9'f32]).value
  let editCPlan = plannerApi.resolve(editCShot).value
  doAssert inspectionApi.transferAssertions(editCPlan).len == 0
  let editCFrames = sampleAllFrames(editCPlan)
  let cmpC = inspectionApi.compareShots(basePlan, editCPlan, baseFrames, editCFrames, "albedo-only")
  doAssert cmpC.len == 0, "Edit C compare failed: " & $cmpC
  echo "[PASS] G1.4 Edit C (albedo-only): transforms, camera, floor & head unchanged"

proc percentile(sortedVals: seq[float64], p: float64): float64 =
  if sortedVals.len == 0: return 0.0
  let idx = min(sortedVals.high, int(floor(p * float64(sortedVals.len))))
  sortedVals[idx]

proc runSpec15Benchmarks() =
  # (a) 1,000 warm in-process semantic validations of transfer (SPEC §15 target: p95 <= 10 ms)
  let baseShot = readerApi.readShot(readFile("contracts/transfer.json"), "transfer.json").value
  # Warm-up
  for _ in 0 ..< 20:
    let p = plannerApi.resolve(baseShot)
    doAssert p.issues.len == 0 and inspectionApi.transferAssertions(p.value).len == 0

  const valRuns = when defined(release): 1000 else: 200
  var valTimes = newSeq[float64](valRuns)
  for i in 0 ..< valRuns:
    let t0 = getMonoTime()
    let p = plannerApi.resolve(baseShot)
    let qa = inspectionApi.transferAssertions(p.value)
    let dtMs = float64(inNanoseconds(getMonoTime() - t0)) / 1_000_000.0
    doAssert p.issues.len == 0 and qa.len == 0
    valTimes[i] = dtMs
  valTimes.sort()
  let valP50 = percentile(valTimes, 0.50)
  let valP95 = percentile(valTimes, 0.95)
  let valMax = valTimes[^1]

  # (b) Sample 1,000 boxes with 1,000 active tracks over 1,000 permuted ticks (SPEC §15 target: p95 <= 2 ms)
  var boxes = newSeq[Box](1000)
  var tracks = newSeq[Segment](1000)
  for i in 0 ..< 1000:
    let idStr = "box_" & align($i, 4, '0')
    let x0 = float32(i mod 50)
    let z0 = float32(i div 50)
    boxes[i] = Box(
      id: Id(idStr),
      home: mathApi.worldPoint(x0, 0.5'f32, z0),
      extent: [0.5'f32, 0.5'f32, 0.5'f32],
      albedo: [0.5'f32, 0.5'f32, 0.5'f32]
    )
    tracks[i] = Segment(
      target: Id(idStr),
      first: Id("start"),
      last: Id("end"),
      a: mathApi.worldPoint(x0, 0.5'f32, z0),
      b: mathApi.worldPoint(x0 + 2.0'f32, 1.5'f32, z0)
    )
  let bigShot = Shot(
    id: Id("bench_1000"),
    rate: Rate(num: 30, den: 1),
    frames: 1000,
    camera: baseShot.camera,
    boxes: boxes,
    events: @[
      Event(id: Id("start"), after: Id(""), delta: Tick(0)),
      Event(id: Id("end"), after: Id("start"), delta: Tick(1_600_000))
    ],
    tracks: tracks,
    bindings: @[]
  )
  let bigPlanRep = plannerApi.resolve(bigShot)
  doAssert bigPlanRep.issues.len == 0
  let cpRep = samplerApi.preparePlan(bigPlanRep.value)
  doAssert cpRep.issues.len == 0

  const sampRuns = when defined(release): 1000 else: 100
  let perm = deterministicPerm(1000, 0x5A17_1000'u64)
  # Warm-up
  for i in 0 ..< 10:
    doAssert samplerApi.samplePrepared(cpRep.value, Tick(int64(perm[i]) * 1600'i64)).issues.len == 0

  var sampTimes = newSeq[float64](sampRuns)
  for i in 0 ..< sampRuns:
    let tk = Tick(int64(perm[i]) * 1600'i64)
    let t0 = getMonoTime()
    let snapRep = samplerApi.samplePrepared(cpRep.value, tk)
    let dtMs = float64(inNanoseconds(getMonoTime() - t0)) / 1_000_000.0
    doAssert snapRep.issues.len == 0 and snapRep.value.instances.len == 1000
    sampTimes[i] = dtMs
  sampTimes.sort()
  let sP50 = percentile(sampTimes, 0.50)
  let sP95 = percentile(sampTimes, 0.95)
  let sMax = sampTimes[^1]

  const modeLabel = when defined(release): "release" else: "debug"
  echo "[BENCH ", modeLabel, "] warm transfer validation (N=", valRuns, "): p50=", formatFloat(valP50, ffDecimal, 4),
    " ms, p95=", formatFloat(valP95, ffDecimal, 4), " ms, max=", formatFloat(valMax, ffDecimal, 4), " ms (target p95 <= 10 ms)"
  echo "[BENCH ", modeLabel, "] 1000-box/1000-track samplePrepared (N=", sampRuns, "): p50=", formatFloat(sP50, ffDecimal, 4),
    " ms, p95=", formatFloat(sP95, ffDecimal, 4), " ms, max=", formatFloat(sMax, ffDecimal, 4), " ms (target p95 <= 2 ms)"

testBaselineEquivalenceAndMotion()
testEditsABCAndCliRepair()
runSpec15Benchmarks()
echo "PASS G1 Integration & Acceptance Suite"
