## Standalone unit & fixture test suite for Ticket P (src/planner/api.nim).
import std/[math, strutils]
import ../../contracts/v1
import ../../contracts/ports
import ../../src/clock/api as clockApi
import ../../src/math/api as mathApi
import ../../src/planner/api as planner

# Compile-time port contract verification (SWARM.md)
let checkResolvePort: ports.Resolve = planner.resolve

# ---------------------------------------------------------------------------
# Test helpers
# ---------------------------------------------------------------------------
proc hasErrors(issues: seq[Issue]): bool =
  for iss in issues:
    if iss.severity == Severity.error:
      return true
  false

proc assertValidIssueSchema(iss: Issue) =
  doAssert iss.severity in {Severity.info, Severity.warning, Severity.error}
  doAssert iss.stage == "plan", "Expected planner stage 'plan', got: " & iss.stage
  doAssert iss.code.len >= 4
  doAssert iss.message.len > 0
  doAssert iss.hint.len > 0
  doAssert int64(iss.tick) >= -1'i64
  doAssert iss.source.line >= 0'i32
  doAssert iss.source.column >= 0'i32

proc assertErrorCode(issues: seq[Issue], expectedCode: string): Issue =
  doAssert hasErrors(issues), "Expected error code " & expectedCode & ", got no errors"
  for iss in issues:
    assertValidIssueSchema(iss)
    if iss.code == expectedCode and iss.severity == Severity.error:
      return iss
  doAssert false, "Expected error code " & expectedCode & " in issues: " & $issues

proc assertPlanEmptyOnFailure(rep: Report[Plan]) =
  doAssert hasErrors(rep.issues)
  doAssert rep.value.cues.len == 0
  doAssert rep.value.shot.boxes.len == 0
  doAssert rep.value.shot.events.len == 0
  doAssert rep.value.shot.tracks.len == 0
  doAssert rep.value.shot.bindings.len == 0

proc validCamera(): Camera =
  Camera(
    eye: mathApi.worldPoint(4'f32, 3.3'f32, 7'f32),
    target: mathApi.worldPoint(0'f32, 1'f32, 0'f32),
    up: mathApi.worldDirection(0'f32, 1'f32, 0'f32),
    vfovRad: 0.62'f32,
    nearM: 0.1'f32,
    farM: 40'f32,
  )

proc makeTransferShot(rate: Rate = Rate(num: 30, den: 1)): Shot =
  let fe = @[
    FrameEvent(id: Id("start"), after: Id(""), frames: 0, source: Span(path: "transfer.json", line: 10, column: 5)),
    FrameEvent(id: Id("contact"), after: Id("start"), frames: 36, source: Span(path: "transfer.json", line: 10, column: 21)),
    FrameEvent(id: Id("locked"), after: Id("contact"), frames: 6, source: Span(path: "transfer.json", line: 10, column: 44)),
    FrameEvent(id: Id("lift"), after: Id("locked"), frames: 2, source: Span(path: "transfer.json", line: 11, column: 5)),
    FrameEvent(id: Id("high"), after: Id("lift"), frames: 30, source: Span(path: "transfer.json", line: 11, column: 25)),
    FrameEvent(id: Id("cross"), after: Id("high"), frames: 10, source: Span(path: "transfer.json", line: 11, column: 44)),
    FrameEvent(id: Id("arrive"), after: Id("cross"), frames: 60, source: Span(path: "transfer.json", line: 12, column: 5)),
    FrameEvent(id: Id("lower"), after: Id("arrive"), frames: 10, source: Span(path: "transfer.json", line: 12, column: 27)),
    FrameEvent(id: Id("land"), after: Id("lower"), frames: 30, source: Span(path: "transfer.json", line: 12, column: 48)),
    FrameEvent(id: Id("release"), after: Id("land"), frames: 6, source: Span(path: "transfer.json", line: 13, column: 5)),
    FrameEvent(id: Id("clear"), after: Id("release"), frames: 6, source: Span(path: "transfer.json", line: 13, column: 27)),
    FrameEvent(id: Id("park"), after: Id("clear"), frames: 30, source: Span(path: "transfer.json", line: 13, column: 47)),
  ]
  let norm = clockApi.normalize(fe, rate, 240'i32)
  doAssert not hasErrors(norm.issues)

  Shot(
    id: Id("transfer"),
    rate: rate,
    frames: 240'i32,
    camera: validCamera(),
    boxes: @[
      Box(id: Id("head"), home: mathApi.worldPoint(-1, 1.7, 0), extent: [0.52'f32, 0.2'f32, 0.46'f32], albedo: [0.08'f32, 0.55'f32, 0.55'f32]),
      Box(id: Id("cargo"), home: mathApi.worldPoint(-1, 0.3, 0), extent: [0.8'f32, 0.6'f32, 0.6'f32], albedo: [0.9'f32, 0.3'f32, 0.04'f32]),
      Box(id: Id("floor"), home: mathApi.worldPoint(0, -0.05, 0), extent: [12'f32, 0.1'f32, 12'f32], albedo: [0.12'f32, 0.15'f32, 0.2'f32]),
    ],
    events: norm.value,
    tracks: @[
      Segment(target: Id("head"), first: Id("start"), last: Id("contact"), a: mathApi.worldPoint(-1, 1.7, 0), b: mathApi.worldPoint(-1, 0.7, 0)),
      Segment(target: Id("head"), first: Id("lift"), last: Id("high"), a: mathApi.worldPoint(-1, 0.7, 0), b: mathApi.worldPoint(-1, 1.7, 0)),
      Segment(target: Id("head"), first: Id("cross"), last: Id("arrive"), a: mathApi.worldPoint(-1, 1.7, 0), b: mathApi.worldPoint(1, 1.7, 0)),
      Segment(target: Id("head"), first: Id("lower"), last: Id("land"), a: mathApi.worldPoint(1, 1.7, 0), b: mathApi.worldPoint(1, 0.7, 0)),
      Segment(target: Id("head"), first: Id("clear"), last: Id("park"), a: mathApi.worldPoint(1, 0.7, 0), b: mathApi.worldPoint(1, 1.7, 0)),
    ],
    bindings: @[
      Attachment(parent: Id("head"), child: Id("cargo"), first: Id("locked"), last: Id("release"), offset: mathApi.localOffset(0, -0.4, 0)),
    ],
  )

proc deterministicShuffle[T](items: seq[T], seed: uint64): seq[T] =
  result = items
  var s = seed
  for i in countdown(result.len - 1, 1):
    s = s * 6364136223846793005'u64 + 1442695040888963407'u64
    let j = int((s shr 33) mod uint64(i + 1))
    swap(result[i], result[j])

proc plansEqual(a, b: Plan): bool =
  if string(a.shot.id) != string(b.shot.id): return false
  if a.shot.rate != b.shot.rate or a.shot.frames != b.shot.frames: return false
  if a.cues.len != b.cues.len: return false
  for i in 0 ..< a.cues.len:
    if string(a.cues[i].id) != string(b.cues[i].id): return false
    if int64(a.cues[i].tick) != int64(b.cues[i].tick): return false
  if a.shot.boxes.len != b.shot.boxes.len: return false
  for i in 0 ..< a.shot.boxes.len:
    if string(a.shot.boxes[i].id) != string(b.shot.boxes[i].id): return false
    if Vec3(a.shot.boxes[i].home) != Vec3(b.shot.boxes[i].home): return false
  if a.shot.events.len != b.shot.events.len: return false
  for i in 0 ..< a.shot.events.len:
    if string(a.shot.events[i].id) != string(b.shot.events[i].id): return false
    if string(a.shot.events[i].after) != string(b.shot.events[i].after): return false
    if int64(a.shot.events[i].delta) != int64(b.shot.events[i].delta): return false
    if a.shot.events[i].source != b.shot.events[i].source: return false
  if a.shot.tracks.len != b.shot.tracks.len: return false
  for i in 0 ..< a.shot.tracks.len:
    if string(a.shot.tracks[i].target) != string(b.shot.tracks[i].target): return false
    if string(a.shot.tracks[i].first) != string(b.shot.tracks[i].first): return false
    if string(a.shot.tracks[i].last) != string(b.shot.tracks[i].last): return false
    if Vec3(a.shot.tracks[i].a) != Vec3(b.shot.tracks[i].a): return false
    if Vec3(a.shot.tracks[i].b) != Vec3(b.shot.tracks[i].b): return false
  if a.shot.bindings.len != b.shot.bindings.len: return false
  for i in 0 ..< a.shot.bindings.len:
    if string(a.shot.bindings[i].parent) != string(b.shot.bindings[i].parent): return false
    if string(a.shot.bindings[i].child) != string(b.shot.bindings[i].child): return false
    if string(a.shot.bindings[i].first) != string(b.shot.bindings[i].first): return false
    if string(a.shot.bindings[i].last) != string(b.shot.bindings[i].last): return false
    if Vec3(a.shot.bindings[i].offset) != Vec3(b.shot.bindings[i].offset): return false
  true

proc issuesEqual(a, b: seq[Issue]): bool =
  if a.len != b.len: return false
  for i in 0 ..< a.len:
    if a[i].code != b[i].code or a[i].message != b[i].message or
       a[i].stage != b[i].stage or a[i].severity != b[i].severity or
       string(a[i].subject) != string(b[i].subject) or
       int64(a[i].tick) != int64(b[i].tick) or
       a[i].source != b[i].source:
      return false
  true

# ---------------------------------------------------------------------------
# Test 1: Valid transfer plan & declaration-order shuffle invariance
# ---------------------------------------------------------------------------
proc testTransferAndShuffle() =
  let baseShot = makeTransferShot()
  let rep = checkResolvePort(baseShot)
  doAssert not hasErrors(rep.issues)
  let plan = rep.value

  # Boxes sorted by ascending ASCII ID: cargo, floor, head
  doAssert plan.shot.boxes.len == 3
  doAssert string(plan.shot.boxes[0].id) == "cargo"
  doAssert string(plan.shot.boxes[1].id) == "floor"
  doAssert string(plan.shot.boxes[2].id) == "head"

  # Cues sorted by (tick, id)
  doAssert plan.cues.len == 12
  doAssert string(plan.cues[0].id) == "start" and int64(plan.cues[0].tick) == 0'i64
  doAssert string(plan.cues[1].id) == "contact" and int64(plan.cues[1].tick) == 57600'i64
  doAssert string(plan.cues[2].id) == "locked" and int64(plan.cues[2].tick) == 67200'i64
  doAssert string(plan.cues[3].id) == "lift" and int64(plan.cues[3].tick) == 70400'i64
  doAssert string(plan.cues[11].id) == "park" and int64(plan.cues[11].tick) == 361600'i64

  # Tracks sorted by (target, firstTick)
  doAssert plan.shot.tracks.len == 5
  doAssert string(plan.shot.tracks[0].first) == "start"
  doAssert string(plan.shot.tracks[1].first) == "lift"
  doAssert string(plan.shot.tracks[2].first) == "cross"
  doAssert string(plan.shot.tracks[3].first) == "lower"
  doAssert string(plan.shot.tracks[4].first) == "clear"

  # Caller's original boxes order was not mutated
  doAssert string(baseShot.boxes[0].id) == "head"

  # Rate reduction preserved in Plan.shot.rate
  block:
    let unreducedShot = makeTransferShot(Rate(num: 60, den: 2))
    let r2 = planner.resolve(unreducedShot)
    doAssert not hasErrors(r2.issues)
    doAssert r2.value.shot.rate == Rate(num: 30, den: 1)
    doAssert plansEqual(r2.value, plan)

  # 24 permutations of boxes, events, tracks, bindings -> identical frozen Plan
  for seed in 1'u64 .. 24'u64:
    var sh = baseShot
    sh.boxes = deterministicShuffle(baseShot.boxes, seed)
    sh.events = deterministicShuffle(baseShot.events, seed * 31'u64)
    sh.tracks = deterministicShuffle(baseShot.tracks, seed * 67'u64)
    sh.bindings = deterministicShuffle(baseShot.bindings, seed * 101'u64)
    let r = planner.resolve(sh)
    doAssert not hasErrors(r.issues)
    doAssert plansEqual(r.value, plan)

  # Touching half-open tracks [t0, t1) and [t1, t2) + terminal event at tick(frames) + mid-cubic bind
  block:
    var sh = Shot(
      id: Id("cubic_bind"),
      rate: Rate(num: 30, den: 1),
      frames: 100'i32,
      camera: validCamera(),
      boxes: @[
        Box(id: Id("parent"), home: mathApi.worldPoint(0, 0, 0), extent: [1'f32, 1'f32, 1'f32], albedo: [0.5'f32, 0.5'f32, 0.5'f32]),
        # At mid-track u=0.5, s = 0.25*(3-1) = 0.5, parent is at (0, 2.0, 0); child at (0, 1.5, 0) with offset (0, -0.5, 0)
        Box(id: Id("child"), home: mathApi.worldPoint(0, 1.5, 0), extent: [0.5'f32, 0.5'f32, 0.5'f32], albedo: [0.2'f32, 0.6'f32, 0.2'f32]),
      ],
      events: @[
        Event(id: Id("e0"), after: Id(""), delta: Tick(0)),
        Event(id: Id("eMid"), after: Id("e0"), delta: Tick(32000)),     # frame 20 (midway of 0..40)
        Event(id: Id("e1"), after: Id("e0"), delta: Tick(64000)),       # frame 40
        Event(id: Id("eEnd"), after: Id("e1"), delta: Tick(96000)),     # frame 100 == shotEnd (160000)
      ],
      tracks: @[
        Segment(target: Id("parent"), first: Id("e0"), last: Id("e1"), a: mathApi.worldPoint(0, 0, 0), b: mathApi.worldPoint(0, 4, 0)),
        Segment(target: Id("parent"), first: Id("e1"), last: Id("eEnd"), a: mathApi.worldPoint(0, 4, 0), b: mathApi.worldPoint(2, 4, 0)),
      ],
      bindings: @[
        Attachment(parent: Id("parent"), child: Id("child"), first: Id("eMid"), last: Id("eEnd"), offset: mathApi.localOffset(0, -0.5, 0)),
      ],
    )
    let r = planner.resolve(sh)
    doAssert not hasErrors(r.issues), "Expected valid mid-cubic bind & touching tracks, got: " & $r.issues

# ---------------------------------------------------------------------------
# Test 2: Fixture 1 - Same-tick independent events (stable ASCII tie-break)
# ---------------------------------------------------------------------------
proc testSameTickIndependentEvents() =
  let baseEvents = @[
    Event(id: Id("z_ev"), after: Id(""), delta: Tick(16000)),
    Event(id: Id("a_ev"), after: Id(""), delta: Tick(16000)),
    Event(id: Id("A_ev"), after: Id(""), delta: Tick(16000)),
    Event(id: Id("m_ev"), after: Id("a_ev"), delta: Tick(0)), # same tick via 0-delta child
    Event(id: Id("early"), after: Id(""), delta: Tick(0)),
  ]
  var sh = Shot(
    id: Id("same_tick"),
    rate: Rate(num: 30, den: 1),
    frames: 30'i32,
    camera: validCamera(),
    boxes: @[],
    events: baseEvents,
    tracks: @[],
    bindings: @[],
  )
  let baseRep = planner.resolve(sh)
  doAssert not hasErrors(baseRep.issues)
  let expectedIds = @["early", "A_ev", "a_ev", "m_ev", "z_ev"]
  doAssert baseRep.value.cues.len == expectedIds.len
  for i, id in expectedIds:
    doAssert string(baseRep.value.cues[i].id) == id

  for seed in 1'u64 .. 16'u64:
    sh.events = deterministicShuffle(baseEvents, seed)
    let r = planner.resolve(sh)
    doAssert not hasErrors(r.issues)
    doAssert plansEqual(r.value, baseRep.value)

# ---------------------------------------------------------------------------
# Test 3: Fixture 2 - Event cycles (TIME001 with ordered predecessor path)
# ---------------------------------------------------------------------------
proc testEventCycles() =
  # 3-node cycle + lead-in tail
  let cycEvents = @[
    Event(id: Id("tail"), after: Id("c"), delta: Tick(1600), source: Span(path: "cyc.json", line: 9, column: 1)),
    Event(id: Id("c"), after: Id("b"), delta: Tick(1600), source: Span(path: "cyc.json", line: 3, column: 1)),
    Event(id: Id("b"), after: Id("a"), delta: Tick(1600), source: Span(path: "cyc.json", line: 2, column: 1)),
    Event(id: Id("a"), after: Id("c"), delta: Tick(1600), source: Span(path: "cyc.json", line: 1, column: 1)),
  ]
  var sh = Shot(
    id: Id("cycle_shot"),
    rate: Rate(num: 30, den: 1),
    frames: 60'i32,
    camera: validCamera(),
    boxes: @[],
    events: cycEvents,
    tracks: @[],
    bindings: @[],
  )
  let rep = planner.resolve(sh)
  assertPlanEmptyOnFailure(rep)
  let iss = assertErrorCode(rep.issues, "TIME001")
  doAssert string(iss.subject) == "a"
  doAssert "a -> c -> b -> a" in iss.message
  doAssert "tail" notin iss.message
  doAssert iss.source == Span(path: "cyc.json", line: 1, column: 1)

  for seed in 1'u64 .. 12'u64:
    sh.events = deterministicShuffle(cycEvents, seed)
    let r = planner.resolve(sh)
    doAssert issuesEqual(r.issues, rep.issues)

  # Self-cycle
  sh.events = @[Event(id: Id("solo"), after: Id("solo"), delta: Tick(0))]
  let repSelf = planner.resolve(sh)
  assertPlanEmptyOnFailure(repSelf)
  let issSelf = assertErrorCode(repSelf.issues, "TIME001")
  doAssert "solo -> solo" in issSelf.message

# ---------------------------------------------------------------------------
# Test 4: Fixture 3 - Dangling box / event references (REF001) & span preservation
# ---------------------------------------------------------------------------
proc testDanglingReferences() =
  # Dangling event predecessor
  block:
    var sh = makeTransferShot()
    sh.events.add(Event(id: Id("orphan"), after: Id("nonexistent_ev"), delta: Tick(1600)))
    let rep = planner.resolve(sh)
    assertPlanEmptyOnFailure(rep)
    let iss = assertErrorCode(rep.issues, "REF001")
    doAssert string(iss.subject) == "orphan"
    doAssert "nonexistent_ev" in iss.message
    doAssert iss.source == Span(path: "", line: 0, column: 0) # unknown span marked zero

  # Dangling box reference in track (unknown span vs resolveWithSpans)
  block:
    var sh = makeTransferShot()
    sh.tracks.add(Segment(
      target: Id("ghost_box"),
      first: Id("start"),
      last: Id("contact"),
      a: mathApi.worldPoint(0, 0, 0),
      b: mathApi.worldPoint(1, 0, 0),
    ))
    let rep = planner.resolve(sh)
    assertPlanEmptyOnFailure(rep)
    let iss = assertErrorCode(rep.issues, "REF001")
    doAssert string(iss.subject) == "ghost_box"
    doAssert "ghost_box" in iss.message
    doAssert iss.source == Span(path: "", line: 0, column: 0)

    var sp = PlanSpans(tracks: newSeq[Span](sh.tracks.len))
    sp.tracks[^1] = Span(path: "scene.json", line: 42, column: 7)
    let repSp = planner.resolveWithSpans(sh, sp)
    let issSp = assertErrorCode(repSp.issues, "REF001")
    doAssert issSp.source == Span(path: "scene.json", line: 42, column: 7)

  # Dangling event reference in track & dangling box/event in binding
  block:
    var sh = makeTransferShot()
    sh.tracks[0].last = Id("missing_cue")
    sh.bindings[0].parent = Id("missing_parent")
    sh.bindings[0].last = Id("missing_release")
    let rep = planner.resolve(sh)
    assertPlanEmptyOnFailure(rep)
    var refCount = 0
    for iss in rep.issues:
      assertValidIssueSchema(iss)
      if iss.code == "REF001":
        inc refCount
    doAssert refCount >= 3

# ---------------------------------------------------------------------------
# Test 5: Fixture 4 - Bindings (nested, cyclic, self, multi, child track, jump)
# ---------------------------------------------------------------------------
proc testBindingErrors() =
  # Nested binding: a -> b -> c (BIND001)
  block:
    let sh = Shot(
      id: Id("nested_bind"),
      rate: Rate(num: 30, den: 1),
      frames: 60'i32,
      camera: validCamera(),
      boxes: @[
        Box(id: Id("a"), home: mathApi.worldPoint(0, 0, 0), extent: [1'f32, 1'f32, 1'f32], albedo: [0.5'f32, 0.5'f32, 0.5'f32]),
        Box(id: Id("b"), home: mathApi.worldPoint(0, 1, 0), extent: [1'f32, 1'f32, 1'f32], albedo: [0.5'f32, 0.5'f32, 0.5'f32]),
        Box(id: Id("c"), home: mathApi.worldPoint(0, 2, 0), extent: [1'f32, 1'f32, 1'f32], albedo: [0.5'f32, 0.5'f32, 0.5'f32]),
      ],
      events: @[
        Event(id: Id("e0"), after: Id(""), delta: Tick(0)),
        Event(id: Id("e1"), after: Id("e0"), delta: Tick(16000)),
      ],
      tracks: @[],
      bindings: @[
        Attachment(parent: Id("a"), child: Id("b"), first: Id("e0"), last: Id("e1"), offset: mathApi.localOffset(0, 1, 0)),
        Attachment(parent: Id("b"), child: Id("c"), first: Id("e0"), last: Id("e1"), offset: mathApi.localOffset(0, 1, 0)),
      ],
    )
    let rep = planner.resolve(sh)
    assertPlanEmptyOnFailure(rep)
    discard assertErrorCode(rep.issues, "BIND001")

  # Binding cycle: a -> b and b -> a (BIND001)
  block:
    let sh = Shot(
      id: Id("cycle_bind"),
      rate: Rate(num: 30, den: 1),
      frames: 60'i32,
      camera: validCamera(),
      boxes: @[
        Box(id: Id("a"), home: mathApi.worldPoint(0, 0, 0), extent: [1'f32, 1'f32, 1'f32], albedo: [0.5'f32, 0.5'f32, 0.5'f32]),
        Box(id: Id("b"), home: mathApi.worldPoint(0, 0, 0), extent: [1'f32, 1'f32, 1'f32], albedo: [0.5'f32, 0.5'f32, 0.5'f32]),
      ],
      events: @[
        Event(id: Id("e0"), after: Id(""), delta: Tick(0)),
        Event(id: Id("e1"), after: Id("e0"), delta: Tick(16000)),
      ],
      tracks: @[],
      bindings: @[
        Attachment(parent: Id("a"), child: Id("b"), first: Id("e0"), last: Id("e1"), offset: mathApi.localOffset(0, 0, 0)),
        Attachment(parent: Id("b"), child: Id("a"), first: Id("e0"), last: Id("e1"), offset: mathApi.localOffset(0, 0, 0)),
      ],
    )
    let rep = planner.resolve(sh)
    assertPlanEmptyOnFailure(rep)
    discard assertErrorCode(rep.issues, "BIND001")

  # Self-binding (BIND001)
  block:
    var sh = makeTransferShot()
    sh.bindings = @[Attachment(parent: Id("head"), child: Id("head"), first: Id("locked"), last: Id("release"), offset: mathApi.localOffset(0, 0, 0))]
    let rep = planner.resolve(sh)
    assertPlanEmptyOnFailure(rep)
    discard assertErrorCode(rep.issues, "BIND001")

  # Multiple bindings on same child (BIND001)
  block:
    var sh = makeTransferShot()
    sh.bindings.add(Attachment(parent: Id("floor"), child: Id("cargo"), first: Id("locked"), last: Id("release"), offset: mathApi.localOffset(-1, 0.35, 0)))
    let rep = planner.resolve(sh)
    assertPlanEmptyOnFailure(rep)
    discard assertErrorCode(rep.issues, "BIND001")

  # Bound child also has a track (BIND001)
  block:
    var sh = makeTransferShot()
    sh.tracks.add(Segment(
      target: Id("cargo"),
      first: Id("start"),
      last: Id("contact"),
      a: mathApi.worldPoint(-1, 0.3, 0),
      b: mathApi.worldPoint(-1, 0.3, 0),
    ))
    let rep = planner.resolve(sh)
    assertPlanEmptyOnFailure(rep)
    let iss = assertErrorCode(rep.issues, "BIND001")
    doAssert string(iss.subject) == "cargo"

  # Attach discontinuity > 1e-5 m -> BIND001 with pair & gap witness
  block:
    var sh = makeTransferShot()
    sh.bindings[0].offset = mathApi.localOffset(0, -0.4001'f32, 0) # gap = 1e-4 m > 1e-5 m
    let rep = planner.resolve(sh)
    assertPlanEmptyOnFailure(rep)
    let iss = assertErrorCode(rep.issues, "BIND001")
    doAssert string(iss.subject) == "cargo"
    doAssert "head" in iss.message and "cargo" in iss.message
    doAssert "gap" in iss.message
    doAssert int64(iss.tick) == 67200'i64

  # Attach gap within 1e-5 m tolerance -> PASSES
  block:
    var sh = makeTransferShot()
    sh.bindings[0].offset = mathApi.localOffset(0, -0.400005'f32, 0) # gap = 5e-6 m <= 1e-5 m
    let rep = planner.resolve(sh)
    doAssert not hasErrors(rep.issues)

  # Reversed binding interval -> TIME002
  block:
    var sh = makeTransferShot()
    sh.bindings[0].first = Id("release")
    sh.bindings[0].last = Id("locked")
    let rep = planner.resolve(sh)
    assertPlanEmptyOnFailure(rep)
    discard assertErrorCode(rep.issues, "TIME002")

  # Nonfinite binding offset -> BIND001
  block:
    var sh = makeTransferShot()
    sh.bindings[0].offset = mathApi.localOffset(0, NaN.float32, 0)
    let rep = planner.resolve(sh)
    assertPlanEmptyOnFailure(rep)
    discard assertErrorCode(rep.issues, "BIND001")

# ---------------------------------------------------------------------------
# Test 6: Fixture 5 - Tracks (overlap, discontinuity, empty/reversed, NaN)
# ---------------------------------------------------------------------------
proc testTrackErrors() =
  # Two competing overlapping writers -> TRACK001
  block:
    var sh = makeTransferShot()
    # Add overlapping track on head [start..locked) overlapping [start..contact)
    sh.tracks.add(Segment(
      target: Id("head"),
      first: Id("start"),
      last: Id("locked"),
      a: mathApi.worldPoint(-1, 1.7, 0),
      b: mathApi.worldPoint(-1, 0.7, 0),
    ))
    let rep = planner.resolve(sh)
    assertPlanEmptyOnFailure(rep)
    let iss = assertErrorCode(rep.issues, "TRACK001")
    doAssert string(iss.subject) == "head"
    doAssert "head" in iss.message
    doAssert "start..contact" in iss.message and "start..locked" in iss.message

  # First segment start != box.home (> 1e-6 m) -> TRACK001
  block:
    var sh = makeTransferShot()
    sh.tracks[0].a = mathApi.worldPoint(-1, 1.7001'f32, 0)
    let rep = planner.resolve(sh)
    assertPlanEmptyOnFailure(rep)
    let iss = assertErrorCode(rep.issues, "TRACK001")
    doAssert string(iss.subject) == "head"
    doAssert "home" in iss.message

  # Consecutive track discontinuity > 1e-6 m -> TRACK001
  block:
    var sh = makeTransferShot()
    sh.tracks[2].a = mathApi.worldPoint(-1, 1.70001'f32, 0) # gap 1e-5 m > 1e-6 m
    let rep = planner.resolve(sh)
    assertPlanEmptyOnFailure(rep)
    let iss = assertErrorCode(rep.issues, "TRACK001")
    doAssert string(iss.subject) == "head"
    doAssert "lift..high" in iss.message and "cross..arrive" in iss.message

  # Track gap <= 1e-6 m -> PASSES
  block:
    var sh = makeTransferShot()
    sh.tracks[2].a = mathApi.worldPoint(-1, 1.7000005'f32, 0)
    let rep = planner.resolve(sh)
    doAssert not hasErrors(rep.issues)

  # Empty (first == last) and reversed (last < first) track intervals -> TIME002
  block:
    var sh = makeTransferShot()
    sh.tracks[0].last = Id("start")
    let repEmpty = planner.resolve(sh)
    assertPlanEmptyOnFailure(repEmpty)
    discard assertErrorCode(repEmpty.issues, "TIME002")

    sh.tracks[0].first = Id("contact")
    sh.tracks[0].last = Id("start")
    let repRev = planner.resolve(sh)
    assertPlanEmptyOnFailure(repRev)
    discard assertErrorCode(repRev.issues, "TIME002")

  # Nonfinite track endpoints -> NUM001
  block:
    var sh = makeTransferShot()
    sh.tracks[0].b = mathApi.worldPoint(-1, Inf.float32, 0)
    let rep = planner.resolve(sh)
    assertPlanEmptyOnFailure(rep)
    discard assertErrorCode(rep.issues, "NUM001")

# ---------------------------------------------------------------------------
# Test 7: Fixture 6 - Camera (MATH001), Box geometry, and Time domain/overflow
# ---------------------------------------------------------------------------
proc testCameraBoxAndTimeErrors() =
  # Invalid camera (coincident eye & target) -> MATH001 (stage = "plan")
  block:
    var sh = makeTransferShot()
    sh.camera.target = sh.camera.eye
    let rep = planner.resolve(sh)
    assertPlanEmptyOnFailure(rep)
    let iss = assertErrorCode(rep.issues, "MATH001")
    doAssert iss.stage == "plan"

  # Parallel up -> MATH001
  block:
    var sh = makeTransferShot()
    sh.camera.eye = mathApi.worldPoint(0, 0, 0)
    sh.camera.target = mathApi.worldPoint(0, 5, 0)
    sh.camera.up = mathApi.worldDirection(0, 1, 0)
    let rep = planner.resolve(sh)
    assertPlanEmptyOnFailure(rep)
    discard assertErrorCode(rep.issues, "MATH001")

  # Bad vfov / clipping -> MATH001
  block:
    var sh = makeTransferShot()
    sh.camera.vfovRad = 3.5'f32
    let rep1 = planner.resolve(sh)
    assertPlanEmptyOnFailure(rep1)
    discard assertErrorCode(rep1.issues, "MATH001")

    sh = makeTransferShot()
    sh.camera.nearM = 10'f32
    sh.camera.farM = 5'f32
    let rep2 = planner.resolve(sh)
    assertPlanEmptyOnFailure(rep2)
    discard assertErrorCode(rep2.issues, "MATH001")

  # Invalid boxes: duplicate ID, empty ID, nonpositive extent, bad albedo, NaN home
  block:
    var sh = makeTransferShot()
    sh.boxes.add(Box(id: Id("head"), home: mathApi.worldPoint(0, 0, 0), extent: [1'f32, 1'f32, 1'f32], albedo: [0.5'f32, 0.5'f32, 0.5'f32]))
    let repDup = planner.resolve(sh)
    assertPlanEmptyOnFailure(repDup)
    discard assertErrorCode(repDup.issues, "REF001")

    sh = makeTransferShot()
    sh.boxes[0].extent = [0'f32, 1'f32, 1'f32]
    let repExt = planner.resolve(sh)
    assertPlanEmptyOnFailure(repExt)
    discard assertErrorCode(repExt.issues, "MATH001")

    sh = makeTransferShot()
    sh.boxes[0].albedo = [1.2'f32, 0.5'f32, 0.5'f32]
    let repAlb = planner.resolve(sh)
    assertPlanEmptyOnFailure(repAlb)
    discard assertErrorCode(repAlb.issues, "MATH001")

    sh = makeTransferShot()
    sh.boxes[0].home = mathApi.worldPoint(NaN.float32, 0, 0)
    let repNaN = planner.resolve(sh)
    assertPlanEmptyOnFailure(repNaN)
    discard assertErrorCode(repNaN.issues, "MATH001")

  # Time errors on arbitrary in-memory Shot: negative delta, tick > shotEnd, overflow, bad rate, frames <= 0
  block:
    var sh = makeTransferShot()
    sh.events.add(Event(id: Id("neg"), after: Id("start"), delta: Tick(-1)))
    let repNeg = planner.resolve(sh)
    assertPlanEmptyOnFailure(repNeg)
    discard assertErrorCode(repNeg.issues, "TIME002")

    sh = makeTransferShot()
    sh.events.add(Event(id: Id("past_end"), after: Id("park"), delta: Tick(24000))) # 361600 + 24000 = 385600 > 384000
    let repLate = planner.resolve(sh)
    assertPlanEmptyOnFailure(repLate)
    let issLate = assertErrorCode(repLate.issues, "TIME002")
    doAssert string(issLate.subject) == "past_end"

    sh = makeTransferShot()
    sh.events.add(Event(id: Id("ovf"), after: Id("park"), delta: Tick(high(int64) - 10'i64)))
    let repOvf = planner.resolve(sh)
    assertPlanEmptyOnFailure(repOvf)
    discard assertErrorCode(repOvf.issues, "TIME002")

    sh = makeTransferShot()
    sh.rate = Rate(num: 0, den: 1)
    let repRate = planner.resolve(sh)
    assertPlanEmptyOnFailure(repRate)
    discard assertErrorCode(repRate.issues, "TIME002")

    sh = makeTransferShot()
    sh.frames = 0'i32
    let repFrames = planner.resolve(sh)
    assertPlanEmptyOnFailure(repFrames)
    discard assertErrorCode(repFrames.issues, "TIME002")

    sh = makeTransferShot()
    sh.events.add(Event(id: Id("start"), after: Id(""), delta: Tick(0)))
    let repDupEv = planner.resolve(sh)
    assertPlanEmptyOnFailure(repDupEv)
    discard assertErrorCode(repDupEv.issues, "REF001")

when isMainModule:
  testTransferAndShuffle()
  testSameTickIndependentEvents()
  testEventCycles()
  testDanglingReferences()
  testBindingErrors()
  testTrackErrors()
  testCameraBoxAndTimeErrors()
  echo "PASS: planner suite (port check, transfer+shuffle, same-tick cues, cycles, dangling refs, bindings, tracks, camera+box+time)"
