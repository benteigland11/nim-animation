## Standalone test suite for Ticket S (src/sampler/api.nim).
## Run:
##   nim c -r --mm:orc --path:. --nimcache:/tmp/nimcache_sampler -o:/tmp/nimbin_sampler_run tests/sampler/run.nim
##   nim c -r -d:release --mm:orc --path:. --nimcache:/tmp/nimcache_sampler_rel -o:/tmp/nimbin_sampler_run_rel tests/sampler/run.nim

import std/math
import contracts/[v1, ports]
import src/math/api as m
import src/clock/api as clk
import src/sampler/api as samp

# Compile-time port verification (SWARM.md)
let portCheckSample: ports.Sample = samp.sample
doAssert not portCheckSample.isNil

const
  TicksPerFrame30 = 1600'i64
  ValidSchemaStages = [
    "read", "plan", "sample", "kernel", "layout", "render", "inspect", "export", "bake"
  ]

proc makeTransferPlan(contactFrame: int64 = 36, lockOffsetY: float32 = -0.4'f32): Plan =
  let rate = Rate(num: 30'i32, den: 1'i32)
  let frameEvents = @[
    clk.FrameEvent(id: Id("start"),   after: Id(""),        frames: 0),
    clk.FrameEvent(id: Id("contact"), after: Id("start"),   frames: contactFrame),
    clk.FrameEvent(id: Id("locked"),  after: Id("contact"), frames: 6),
    clk.FrameEvent(id: Id("lift"),    after: Id("locked"),  frames: 2),
    clk.FrameEvent(id: Id("high"),    after: Id("lift"),    frames: 30),
    clk.FrameEvent(id: Id("cross"),   after: Id("high"),    frames: 10),
    clk.FrameEvent(id: Id("arrive"),  after: Id("cross"),   frames: 60),
    clk.FrameEvent(id: Id("lower"),   after: Id("arrive"),  frames: 10),
    clk.FrameEvent(id: Id("land"),    after: Id("lower"),   frames: 30),
    clk.FrameEvent(id: Id("release"), after: Id("land"),    frames: 6),
    clk.FrameEvent(id: Id("clear"),   after: Id("release"), frames: 6),
    clk.FrameEvent(id: Id("park"),    after: Id("clear"),   frames: 30),
  ]
  let normRep = clk.normalize(frameEvents, rate, 240'i32)
  doAssert not m.hasErrors(normRep), "normalize failed"

  # Resolve cues from normalized events (all chained linearly in frameEvents)
  var cues: seq[Cue] = @[]
  var absByName: seq[(string, int64)] = @[]
  for ev in normRep.value:
    var baseTick = 0'i64
    if string(ev.after).len > 0:
      for (k, v) in absByName:
        if k == string(ev.after):
          baseTick = v
          break
    let t = baseTick + int64(ev.delta)
    absByName.add((string(ev.id), t))
    cues.add Cue(id: ev.id, tick: Tick(t))

  let cam = Camera(
    eye: m.worldPoint(4, 3.3, 7),
    target: m.worldPoint(0, 1, 0),
    up: m.worldDirection(0, 1, 0),
    vfovRad: 0.62'f32,
    nearM: 0.1'f32,
    farM: 40.0'f32,
  )

  # Deliberately pass boxes in unsorted order to verify ASCII sorting in Snapshot
  let shot = Shot(
    id: Id("transfer"),
    rate: rate,
    frames: 240'i32,
    camera: cam,
    boxes: @[
      Box(id: Id("head"),  home: m.worldPoint(-1, 1.7, 0),  extent: [0.52'f32, 0.2'f32, 0.46'f32], albedo: [0.08'f32, 0.55'f32, 0.55'f32]),
      Box(id: Id("cargo"), home: m.worldPoint(-1, 0.3, 0),  extent: [0.8'f32, 0.6'f32, 0.6'f32],   albedo: [0.9'f32, 0.3'f32, 0.04'f32]),
      Box(id: Id("floor"), home: m.worldPoint(0, -0.05, 0), extent: [12'f32, 0.1'f32, 12'f32],     albedo: [0.12'f32, 0.15'f32, 0.2'f32]),
    ],
    events: normRep.value,
    tracks: @[
      Segment(target: Id("head"), first: Id("start"),   last: Id("contact"), a: m.worldPoint(-1, 1.7, 0), b: m.worldPoint(-1, 0.7, 0)),
      Segment(target: Id("head"), first: Id("lift"),    last: Id("high"),    a: m.worldPoint(-1, 0.7, 0), b: m.worldPoint(-1, 1.7, 0)),
      Segment(target: Id("head"), first: Id("cross"),   last: Id("arrive"),  a: m.worldPoint(-1, 1.7, 0), b: m.worldPoint(1, 1.7, 0)),
      Segment(target: Id("head"), first: Id("lower"),   last: Id("land"),    a: m.worldPoint(1, 1.7, 0),  b: m.worldPoint(1, 0.7, 0)),
      Segment(target: Id("head"), first: Id("clear"),   last: Id("park"),    a: m.worldPoint(1, 0.7, 0),  b: m.worldPoint(1, 1.7, 0)),
    ],
    bindings: @[
      Attachment(parent: Id("head"), child: Id("cargo"), first: Id("locked"), last: Id("release"), offset: m.localOffset(0, lockOffsetY, 0)),
    ],
  )
  Plan(shot: shot, cues: cues)

proc findInst(snap: Snapshot, name: string): Instance =
  for inst in snap.instances:
    if string(inst.id) == name:
      return inst
  doAssert false, "missing instance: " & name

proc instCenter(inst: Instance): Point[World] =
  # Verify translation via src/math/api.nim apply(toWorld, localPoint(0,0,0))
  m.apply(inst.toWorld, m.localPoint(0, 0, 0))

proc assertPosNear(actual: Point[World], ex, ey, ez: float32, tol: float64 = 1e-5) =
  let expected = m.worldPoint(ex, ey, ez)
  let err = m.length64(actual - expected)
  doAssert m.isFinite(err) and err <= tol,
    "position mismatch: got " & $m.rawVec3(actual) & " expected " & $m.rawVec3(expected) & " err=" & $err

proc assertSnapshotsBitwiseEqual(a, b: Snapshot) =
  doAssert int64(a.tick) == int64(b.tick)
  doAssert a.camera == b.camera
  doAssert a.instances.len == b.instances.len
  for i in 0 ..< a.instances.len:
    doAssert string(a.instances[i].id) == string(b.instances[i].id)
    doAssert a.instances[i].extent == b.instances[i].extent
    doAssert a.instances[i].albedo == b.instances[i].albedo
    for col in 0..3:
      for row in 0..3:
        doAssert cast[uint32](a.instances[i].toWorld.cols[col][row]) ==
                 cast[uint32](b.instances[i].toWorld.cols[col][row])

proc assertErrorCode[T](rep: Report[T], expectedCode: string) =
  doAssert m.hasErrors(rep), "expected error " & expectedCode
  doAssert rep.issues.len >= 1
  let iss = rep.issues[0]
  doAssert iss.code == expectedCode, "expected " & expectedCode & ", got " & iss.code
  doAssert iss.severity == Severity.error
  doAssert iss.stage in ValidSchemaStages
  doAssert iss.message.len > 0 and iss.hint.len > 0

proc testAllSpec6AnchorsAndMatrixOrientation() =
  let plan = makeTransferPlan()

  type Anchor = tuple[frame: int, hx, hy, cx, cy: float32]
  let anchors: seq[Anchor] = @[
    (0,   -1.0'f32, 1.7'f32, -1.0'f32, 0.3'f32),
    (36,  -1.0'f32, 0.7'f32, -1.0'f32, 0.3'f32),
    (42,  -1.0'f32, 0.7'f32, -1.0'f32, 0.3'f32),
    (44,  -1.0'f32, 0.7'f32, -1.0'f32, 0.3'f32),
    (59,  -1.0'f32, 1.2'f32, -1.0'f32, 0.8'f32),
    (74,  -1.0'f32, 1.7'f32, -1.0'f32, 1.3'f32),
    (84,  -1.0'f32, 1.7'f32, -1.0'f32, 1.3'f32),
    (114,  0.0'f32, 1.7'f32,  0.0'f32, 1.3'f32),
    (144,  1.0'f32, 1.7'f32,  1.0'f32, 1.3'f32),
    (154,  1.0'f32, 1.7'f32,  1.0'f32, 1.3'f32),
    (169,  1.0'f32, 1.2'f32,  1.0'f32, 0.8'f32),
    (184,  1.0'f32, 0.7'f32,  1.0'f32, 0.3'f32),
    (190,  1.0'f32, 0.7'f32,  1.0'f32, 0.3'f32),
    (196,  1.0'f32, 0.7'f32,  1.0'f32, 0.3'f32),
    (226,  1.0'f32, 1.7'f32,  1.0'f32, 0.3'f32),
    (239,  1.0'f32, 1.7'f32,  1.0'f32, 0.3'f32),
  ]

  for a in anchors:
    let rep = samp.sample(plan, Tick(int64(a.frame) * TicksPerFrame30))
    doAssert m.isOk(rep), "sample failed at frame " & $a.frame
    let snap = rep.value
    # Verify ascending ASCII ID order: cargo < floor < head
    doAssert snap.instances.len == 3
    doAssert string(snap.instances[0].id) == "cargo"
    doAssert string(snap.instances[1].id) == "floor"
    doAssert string(snap.instances[2].id) == "head"

    let cargo = snap.instances[0]
    let floor = snap.instances[1]
    let head  = snap.instances[2]

    assertPosNear(instCenter(head),  a.hx, a.hy, 0'f32)
    assertPosNear(instCenter(cargo), a.cx, a.cy, 0'f32)
    assertPosNear(instCenter(floor), 0'f32, -0.05'f32, 0'f32)

    # Verify M's column-indexed cols[column][row] matrix orientation on every instance
    for inst in snap.instances:
      doAssert inst.toWorld.cols[0] == [1'f32, 0'f32, 0'f32, 0'f32]
      doAssert inst.toWorld.cols[1] == [0'f32, 1'f32, 0'f32, 0'f32]
      doAssert inst.toWorld.cols[2] == [0'f32, 0'f32, 1'f32, 0'f32]
      doAssert inst.toWorld.cols[3][3] == 1'f32
      let pLocal = m.localPoint(0.25, -0.5, 0.75)
      let pWorld = m.apply(inst.toWorld, pLocal)
      let cWorld = instCenter(inst)
      doAssert m.approxEq(pWorld, cWorld + m.worldDirection(0.25, -0.5, 0.75))
      # Direction is invariant under translation (w = 0)
      let dLocal = m.localOffset(1, 2, 3)
      doAssert m.approxEq(m.apply(inst.toWorld, dLocal), m.worldDirection(1, 2, 3))
      # Normal is invariant under pure translation
      let nRep = m.transformNormal(inst.toWorld, m.localNormal(0, 1, 0))
      doAssert m.isOk(nRep) and m.approxEq(nRep.value, m.worldNormal(0, 1, 0))

  # Also check entire high hold 74..84, over destination 144..154, and final hold 226..239
  for f in 74..84:
    let snap = samp.sample(plan, Tick(int64(f) * TicksPerFrame30)).value
    assertPosNear(instCenter(findInst(snap, "head")),  -1.0, 1.7, 0.0)
    assertPosNear(instCenter(findInst(snap, "cargo")), -1.0, 1.3, 0.0)
  for f in 144..154:
    let snap = samp.sample(plan, Tick(int64(f) * TicksPerFrame30)).value
    assertPosNear(instCenter(findInst(snap, "head")),  1.0, 1.7, 0.0)
    assertPosNear(instCenter(findInst(snap, "cargo")), 1.0, 1.3, 0.0)
  for f in 226..239:
    let snap = samp.sample(plan, Tick(int64(f) * TicksPerFrame30)).value
    assertPosNear(instCenter(findInst(snap, "head")),  1.0, 1.7, 0.0)
    assertPosNear(instCenter(findInst(snap, "cargo")), 1.0, 0.3, 0.0)

  echo "[PASS] all SPEC §6 anchors, hold ranges, ASCII ordering & M matrix orientation"

proc testColdSeekAndOrderIndependence() =
  let plan = makeTransferPlan()

  # Cold seeks directly via fresh stateless sample() calls BEFORE any forward sweep
  let cold239 = samp.sample(plan, Tick(239'i64 * TicksPerFrame30)).value
  let cold190 = samp.sample(plan, Tick(190'i64 * TicksPerFrame30)).value
  let cold114 = samp.sample(plan, Tick(114'i64 * TicksPerFrame30)).value
  assertPosNear(instCenter(findInst(cold239, "cargo")), 1.0, 0.3, 0.0)
  assertPosNear(instCenter(findInst(cold190, "cargo")), 1.0, 0.3, 0.0)
  assertPosNear(instCenter(findInst(cold114, "cargo")), 0.0, 1.3, 0.0)

  # Forward sweep via prepared plan
  let cpRep = samp.preparePlan(plan)
  doAssert m.isOk(cpRep)
  let cp = cpRep.value

  var forwardSnaps = newSeq[Snapshot](240)
  for f in 0 ..< 240:
    let rep = samp.samplePrepared(cp, Tick(int64(f) * TicksPerFrame30))
    doAssert m.isOk(rep)
    forwardSnaps[f] = rep.value

  # Cold seeks must match forward sweep bitwise
  assertSnapshotsBitwiseEqual(cold239, forwardSnaps[239])
  assertSnapshotsBitwiseEqual(cold190, forwardSnaps[190])
  assertSnapshotsBitwiseEqual(cold114, forwardSnaps[114])

  # Reverse sweep via stateless sample() must match bitwise
  for f in countdown(239, 0):
    let revSnap = samp.sample(plan, Tick(int64(f) * TicksPerFrame30)).value
    assertSnapshotsBitwiseEqual(revSnap, forwardSnaps[f])

  # Deterministic coprime permutation of all 240 frames (step 73, gcd(73, 240) = 1)
  var seen = newSeq[bool](240)
  for k in 0 ..< 240:
    let f = (k * 73 + 17) mod 240
    seen[f] = true
    let permSnap = samp.sample(plan, Tick(int64(f) * TicksPerFrame30)).value
    assertSnapshotsBitwiseEqual(permSnap, forwardSnaps[f])
  for f in 0 ..< 240:
    doAssert seen[f]

  echo "[PASS] cold seek (239/190/114), reverse & 240-frame permutation bitwise invariance"

proc testQuarterTicksAndExactEdges() =
  let plan = makeTransferPlan()
  let cp = samp.preparePlan(plan).value
  let shotEnd = 240'i64 * TicksPerFrame30
  let lockedTick = 42'i64 * TicksPerFrame30
  let releaseTick = 190'i64 * TicksPerFrame30

  # 960 quarter-frame samples across [0, 240)
  let qStep = TicksPerFrame30 div 4 # 400 ticks per quarter frame
  for q in 0 ..< 960:
    let t = int64(q) * qStep
    let rep = samp.samplePrepared(cp, Tick(t))
    doAssert m.isOk(rep)
    let snap = rep.value
    let cargo = findInst(snap, "cargo")
    let head  = findInst(snap, "head")
    let cPos  = instCenter(cargo)
    let hPos  = instCenter(head)

    let cargoBottomY = float64(m.y(cPos)) - 0.5'f64 * float64(cargo.extent[1])
    let cargoTopY    = float64(m.y(cPos)) + 0.5'f64 * float64(cargo.extent[1])
    let headBottomY  = float64(m.y(hPos)) - 0.5'f64 * float64(head.extent[1])

    # Floor top is at y = 0; no penetration > 1e-5 m
    doAssert cargoBottomY >= -1e-5'f64, "cargo penetrates floor at q=" & $q & ": " & $cargoBottomY
    doAssert headBottomY  >= -1e-5'f64, "head penetrates floor at q=" & $q & ": " & $headBottomY
    # Head never penetrates cargo top > 1e-5 m
    doAssert headBottomY >= cargoTopY - 1e-5'f64,
      "head penetrates cargo at q=" & $q & ": headBot=" & $headBottomY & " cargoTop=" & $cargoTopY

    # Zero separation while locked [lockedTick, releaseTick)
    if t >= lockedTick and t < releaseTick:
      let expectedCargo = hPos + m.worldDirection(0, -0.4, 0)
      let sep = m.length64(cPos - expectedCargo)
      doAssert sep <= 1e-5'f64, "separation while locked at t=" & $t & ": " & $sep

  # Exact tick edges
  let edgeTicks = @[
    0'i64,
    36'i64 * TicksPerFrame30,
    lockedTick - 1'i64,
    lockedTick,
    releaseTick - 1'i64,
    releaseTick,
    shotEnd - 1'i64,
  ]
  for et in edgeTicks:
    let rep = samp.samplePrepared(cp, Tick(et))
    doAssert m.isOk(rep), "failed at valid edge tick " & $et

  # Out-of-range ticks rejected with TIME002
  assertErrorCode(samp.sample(plan, Tick(-1'i64)), "TIME002")
  assertErrorCode(samp.sample(plan, Tick(shotEnd)), "TIME002")
  assertErrorCode(samp.sample(plan, Tick(shotEnd + 1'i64)), "TIME002")

  echo "[PASS] 960 quarter-tick collision/lock invariants & exact tick edges / TIME002 bounds"

proc testEditAShiftAndInvariants() =
  let basePlan = makeTransferPlan(contactFrame = 36)
  let editPlan = makeTransferPlan(contactFrame = 42)
  let baseCp = samp.preparePlan(basePlan).value
  let editCp = samp.preparePlan(editPlan).value

  # SPEC §6 Edit A:
  # For f = 0..233, revised cargo(f + 6) == baseline cargo(f).
  # Head matches under that shift from baseline frame 36..233.
  # Camera, floor, albedos, IDs unchanged for all frames.
  for f in 0 .. 233:
    let baseSnap = samp.samplePrepared(baseCp, Tick(int64(f) * TicksPerFrame30)).value
    let revSnap  = samp.samplePrepared(editCp, Tick(int64(f + 6) * TicksPerFrame30)).value

    doAssert revSnap.camera == baseSnap.camera
    doAssert revSnap.instances.len == baseSnap.instances.len
    for i in 0 ..< baseSnap.instances.len:
      doAssert string(revSnap.instances[i].id) == string(baseSnap.instances[i].id)
      doAssert revSnap.instances[i].albedo == baseSnap.instances[i].albedo
      doAssert revSnap.instances[i].extent == baseSnap.instances[i].extent

    let baseCargo = instCenter(findInst(baseSnap, "cargo"))
    let revCargo  = instCenter(findInst(revSnap, "cargo"))
    doAssert m.length64(revCargo - baseCargo) <= 1e-6'f64,
      "Edit A cargo shift mismatch at f=" & $f

    let baseFloor = instCenter(findInst(baseSnap, "floor"))
    let revFloor  = instCenter(findInst(revSnap, "floor"))
    doAssert m.length64(revFloor - baseFloor) == 0.0'f64

    if f >= 36:
      let baseHead = instCenter(findInst(baseSnap, "head"))
      let revHead  = instCenter(findInst(revSnap, "head"))
      doAssert m.length64(revHead - baseHead) <= 1e-6'f64,
        "Edit A head shift mismatch at f=" & $f

  # Confirm stretched descent differs during frames 1..35 (e.g. frame 18)
  let base18 = instCenter(findInst(samp.samplePrepared(baseCp, Tick(18'i64 * TicksPerFrame30)).value, "head"))
  let rev18  = instCenter(findInst(samp.samplePrepared(editCp, Tick(18'i64 * TicksPerFrame30)).value, "head"))
  doAssert m.y(rev18) > m.y(base18) + 0.05'f32 # Edit A descends more slowly

  echo "[PASS] Edit A (contact 36 -> 42) cargo/head shift & untouched invariants"

proc testHomeHeldReleasedDistinctionAndNegativeCases() =
  # Distinct home vs held endpoint vs released pose on cargo
  let plan = makeTransferPlan()
  let cp = samp.preparePlan(plan).value
  let cargoHome = instCenter(findInst(samp.samplePrepared(cp, Tick(0)).value, "cargo"))
  let cargoHeld = instCenter(findInst(samp.samplePrepared(cp, Tick(100'i64 * TicksPerFrame30)).value, "cargo"))
  let cargoRel  = instCenter(findInst(samp.samplePrepared(cp, Tick(230'i64 * TicksPerFrame30)).value, "cargo"))
  doAssert not m.approxEq(cargoHome, cargoHeld)
  doAssert not m.approxEq(cargoHeld, cargoRel)
  doAssert not m.approxEq(cargoHome, cargoRel)

  # Verify exact cubic smoothstep curve s = u^2 * (3 - 2*u) at u = 0.25 and u = 0.75
  # On lift [44, 74) (30 frames = 48000 ticks), quarter way is +12000 ticks -> u=0.25, s=0.15625
  let liftStart = 44'i64 * TicksPerFrame30
  let liftQ1 = instCenter(findInst(samp.samplePrepared(cp, Tick(liftStart + 12000'i64)).value, "head"))
  let liftQ3 = instCenter(findInst(samp.samplePrepared(cp, Tick(liftStart + 36000'i64)).value, "head"))
  assertPosNear(liftQ1, -1.0'f32, 0.7'f32 + 0.15625'f32, 0.0'f32, 1e-6)
  assertPosNear(liftQ3, -1.0'f32, 0.7'f32 + 0.84375'f32, 0.0'f32, 1e-6)

  # Verify pre-first-segment home hold + terminal-tick endpoint (lastTick == shotEnd)
  var delayedPlan = makeTransferPlan()
  let endTick = 240'i64 * TicksPerFrame30
  delayedPlan.cues.add Cue(id: Id("end"), tick: Tick(endTick))
  delayedPlan.shot.tracks = @[
    Segment(target: Id("head"), first: Id("contact"), last: Id("end"), a: m.worldPoint(-1, 1.7, 0), b: m.worldPoint(2, 1.7, 0))
  ]
  delayedPlan.shot.bindings = @[]
  let delayedCp = samp.preparePlan(delayedPlan).value
  # Before first segment (frame 10 < 36): stays at home
  assertPosNear(instCenter(findInst(samp.samplePrepared(delayedCp, Tick(10'i64 * TicksPerFrame30)).value, "head")), -1.0, 1.7, 0.0)
  # At tick = shotEnd - 1: valid and close to endpoint (2, 1.7, 0)
  let nearEnd = instCenter(findInst(samp.samplePrepared(delayedCp, Tick(endTick - 1'i64)).value, "head"))
  doAssert m.x(nearEnd) > 1.999'f32 and m.x(nearEnd) <= 2.0'f32
  # Sampling at exact shotEnd still rejected with TIME002
  assertErrorCode(samp.samplePrepared(delayedCp, Tick(endTick)), "TIME002")

  # Negative: attachment jump > 1e-5 m at bind tick -> BIND001
  let badJumpPlan = makeTransferPlan(contactFrame = 36, lockOffsetY = -0.4005'f32) # 0.5 mm jump > 1e-5 m
  assertErrorCode(samp.sample(badJumpPlan, Tick(0)), "BIND001")

  # Negative: missing cue referenced by track -> REF001
  var missingCuePlan = makeTransferPlan()
  missingCuePlan.shot.tracks[0].last = Id("nonexistent_cue")
  assertErrorCode(samp.sample(missingCuePlan, Tick(0)), "REF001")

  # Negative: track discontinuity > 1e-6 m -> TRACK001
  var badTrackPlan = makeTransferPlan()
  badTrackPlan.shot.tracks[1].a = m.worldPoint(-1, 0.71, 0)
  assertErrorCode(samp.sample(badTrackPlan, Tick(0)), "TRACK001")

  # Negative: invalid camera -> MATH001
  var badCamPlan = makeTransferPlan()
  badCamPlan.shot.camera.target = badCamPlan.shot.camera.eye
  assertErrorCode(samp.sample(badCamPlan, Tick(0)), "MATH001")

  # Negative: invalid shot rate -> TIME002
  var badRatePlan = makeTransferPlan()
  badRatePlan.shot.rate = Rate(num: 0'i32, den: 1'i32)
  assertErrorCode(samp.sample(badRatePlan, Tick(0)), "TIME002")

  echo "[PASS] home/held/released distinction & negative cases (BIND001/REF001/TRACK001/MATH001/TIME002)"

when isMainModule:
  testAllSpec6AnchorsAndMatrixOrientation()
  testColdSeekAndOrderIndependence()
  testQuarterTicksAndExactEdges()
  testEditAShiftAndInvariants()
  testHomeHeldReleasedDistinctionAndNegativeCases()
  echo "ALL SAMPLER TESTS PASSED"
