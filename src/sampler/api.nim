## Stateless scene sampler (Ticket S).
## Implements SPEC §§4.1, 5, 6, and 12 with zero mutable globals.
##
## Public boundary:
## - `sample*(plan: Plan, at: Tick): Report[Snapshot]` matching `ports.Sample`.
## - `preparePlan*(plan: Plan): Report[CompiledPlan]` +
##   `samplePrepared*(cp: CompiledPlan, at: Tick): Report[Snapshot]` for fast
##   stateless batch sampling without any shared mutable cache.

import std/[algorithm, tables]
import ../../contracts/v1
import ../math/api as mathApi
import ../clock/api as clockApi

const
  TrackContinuityTolM* = 1e-6'f64
  BindContinuityTolM* = 1e-5'f64

type
  ResolvedSegment* = object
    firstTick*, lastTick*: int64
    a*, b*: Point[World]

  ResolvedBinding* = object
    parentIdx*, childIdx*: int
    firstTick*, lastTick*: int64
    offset*: Direction[Local]
    releasePos*: Point[World] ## Exact pose frozen at lastTick (cold-seek safe)

  ResolvedEntity* = object
    id*: Id
    home*: Point[World]
    extent*, albedo*: Vec3
    segments*: seq[ResolvedSegment] ## Sorted ascending by (firstTick, lastTick)
    bindingIdx*: int ## -1 if unbound, else index in CompiledPlan.bindings

  CompiledPlan* = object
    shotEndTick*: int64
    camera*: Camera
    entities*: seq[ResolvedEntity] ## Sorted by ascending ASCII ID
    bindings*: seq[ResolvedBinding]

# ---------------------------------------------------------------------------
# Internal helpers (pure, deterministic, zero global state)
# ---------------------------------------------------------------------------

func asciiCmp(a, b: string): int {.inline.} =
  let n = min(a.len, b.len)
  for i in 0 ..< n:
    let ca = ord(a[i])
    let cb = ord(b[i])
    if ca != cb:
      return if ca < cb: -1 else: 1
  if a.len < b.len: -1
  elif a.len > b.len: 1
  else: 0

func stageRank(stage: string): int {.inline.} =
  case stage
  of "read": 0
  of "plan": 1
  of "sample": 2
  of "kernel": 3
  of "layout": 4
  of "render": 5
  of "inspect": 6
  of "export": 7
  of "bake": 8
  else: 9

func cmpIssue(a, b: Issue): int =
  result = cmp(stageRank(a.stage), stageRank(b.stage))
  if result != 0: return
  result = cmp(int64(a.tick), int64(b.tick))
  if result != 0: return
  result = asciiCmp(string(a.subject), string(b.subject))
  if result != 0: return
  result = asciiCmp(a.code, b.code)
  if result != 0: return
  result = asciiCmp(a.source.path, b.source.path)
  if result != 0: return
  result = cmp(a.source.line, b.source.line)
  if result != 0: return
  result = cmp(a.source.column, b.source.column)
  if result != 0: return
  result = asciiCmp(a.message, b.message)

proc sortIssues(issues: var seq[Issue]) =
  if issues.len > 1:
    issues.sort(cmpIssue)

func makeSampleIssue(
    code, message, hint: string,
    subject: Id = Id(""),
    source: Span = Span(path: "", line: 0'i32, column: 0'i32),
    tick: Tick = Tick(-1'i64),
    stage: string = "sample",
    severity: Severity = Severity.error,
): Issue {.inline.} =
  Issue(
    code: code,
    message: message,
    hint: hint,
    stage: stage,
    severity: severity,
    subject: subject,
    source: source,
    tick: tick,
  )

func hasErrorIssues(issues: openArray[Issue]): bool {.inline.} =
  for iss in issues:
    if iss.severity == Severity.error:
      return true
  false

func cmpSegment(a, b: ResolvedSegment): int =
  result = cmp(a.firstTick, b.firstTick)
  if result != 0: return
  result = cmp(a.lastTick, b.lastTick)

func applyParentLocalOffset(parentPos: Point[World], offset: Direction[Local]): Point[World] {.inline.} =
  ## Slice 1 instances contain translation only; map parent-local offset via
  ## the parent's Local -> World translation matrix.
  let parentToWorld = mathApi.translation[Local, World](mathApi.rawVec3(parentPos))
  let localPt = mathApi.localPoint(mathApi.x(offset), mathApi.y(offset), mathApi.z(offset))
  mathApi.apply(parentToWorld, localPt)

func smoothstep64(u: float64): float64 {.inline.} =
  let c = clamp(u, 0.0'f64, 1.0'f64)
  c * c * (3.0'f64 - 2.0'f64 * c)

func evalUnconstrainedPos*(entity: ResolvedEntity, tick: int64): Point[World] =
  ## Evaluate an entity's track motion at any tick in [0, shotEndTick] inclusive.
  ## - No tracks or before first segment -> home
  ## - Inside half-open [firstTick, lastTick) -> exact start at firstTick, cubic smoothstep inside
  ## - In post-segment gaps or at/after final lastTick -> exact previous segment endpoint b
  if entity.segments.len == 0:
    return entity.home
  if tick < entity.segments[0].firstTick:
    return entity.home

  var held = entity.home
  for seg in entity.segments:
    if tick < seg.firstTick:
      return held
    if tick < seg.lastTick:
      if tick == seg.firstTick:
        return seg.a
      let u = float64(tick - seg.firstTick) / float64(seg.lastTick - seg.firstTick)
      let s = smoothstep64(u)
      return mathApi.lerp(seg.a, seg.b, s)
    held = seg.b

  held

# ---------------------------------------------------------------------------
# Plan preparation (pure immutable precomputation)
# ---------------------------------------------------------------------------

proc preparePlan*(plan: Plan): Report[CompiledPlan] =
  ## Validates a Plan and builds an immutable, cold-seek-safe CompiledPlan.
  var issues: seq[Issue] = @[]

  if plan.shot.frames <= 0'i32:
    issues.add makeSampleIssue(
      code = "TIME002",
      message = "Shot frame count " & $plan.shot.frames & " is nonpositive; expected frames > 0.",
      hint = "Ensure the shot has at least 1 frame before sampling.",
    )
    sortIssues(issues)
    return Report[CompiledPlan](issues: issues)

  let endTickRep = clockApi.tickAt(int64(plan.shot.frames), plan.shot.rate)
  if mathApi.hasErrors(endTickRep):
    for iss in endTickRep.issues:
      issues.add makeSampleIssue(
        code = iss.code,
        message = iss.message,
        hint = iss.hint,
        subject = iss.subject,
        source = iss.source,
        tick = iss.tick,
        stage = "sample",
        severity = iss.severity,
      )
    sortIssues(issues)
    return Report[CompiledPlan](issues: issues)

  let shotEndTick = int64(endTickRep.value)

  let camRep = mathApi.cameraBasis(plan.shot.camera)
  if mathApi.hasErrors(camRep):
    for iss in camRep.issues:
      issues.add makeSampleIssue(
        code = iss.code,
        message = iss.message,
        hint = iss.hint,
        subject = iss.subject,
        source = iss.source,
        tick = iss.tick,
        stage = "sample",
        severity = iss.severity,
      )

  # Index cues
  var cueTicks = initTable[string, int64](plan.cues.len * 2 + 1)
  for cue in plan.cues:
    let cid = string(cue.id)
    if cid.len == 0:
      issues.add makeSampleIssue(
        code = "REF001",
        message = "Plan contains a cue with an empty ID.",
        hint = "Resolve the shot through the planner so all cues have non-empty unique IDs.",
        tick = cue.tick,
      )
      continue
    if cueTicks.hasKey(cid):
      issues.add makeSampleIssue(
        code = "REF001",
        message = "Plan contains duplicate cue ID '" & cid & "'.",
        hint = "Ensure every cue ID in Plan.cues is unique.",
        subject = cue.id,
        tick = cue.tick,
      )
      continue
    let ct = int64(cue.tick)
    if ct < 0'i64 or ct > shotEndTick:
      issues.add makeSampleIssue(
        code = "TIME002",
        message = "Cue '" & cid & "' tick " & $ct & " is outside valid domain [0, " & $shotEndTick & "].",
        hint = "Keep all cues within [0, tick(frames)].",
        subject = cue.id,
        tick = cue.tick,
      )
      continue
    cueTicks[cid] = ct

  # Sort boxes by ascending ASCII ID for stable label assignment (SPEC §4)
  var sortedBoxes = plan.shot.boxes
  sortedBoxes.sort(proc(a, b: Box): int = asciiCmp(string(a.id), string(b.id)))

  var entities = newSeqOfCap[ResolvedEntity](sortedBoxes.len)
  var entityIdx = initTable[string, int](sortedBoxes.len * 2 + 1)

  for box in sortedBoxes:
    let bid = string(box.id)
    if bid.len == 0:
      issues.add makeSampleIssue(
        code = "REF001",
        message = "Box has an empty ID.",
        hint = "Assign a non-empty unique ID to every box.",
      )
      continue
    if entityIdx.hasKey(bid):
      issues.add makeSampleIssue(
        code = "REF001",
        message = "Duplicate box ID '" & bid & "' in plan.",
        hint = "Ensure every box ID is unique.",
        subject = box.id,
      )
      continue
    if not mathApi.isFinite(box.home):
      issues.add makeSampleIssue(
        code = "MATH001",
        message = "Box '" & bid & "' has nonfinite home position.",
        hint = "Provide finite world coordinates for box.home.",
        subject = box.id,
      )
    if not mathApi.isFinite(box.extent) or
       box.extent[0] <= 0'f32 or box.extent[1] <= 0'f32 or box.extent[2] <= 0'f32:
      issues.add makeSampleIssue(
        code = "MATH001",
        message = "Box '" & bid & "' has nonfinite or nonpositive extent.",
        hint = "Provide finite positive extent dimensions in metres.",
        subject = box.id,
      )
    if not mathApi.isFinite(box.albedo):
      issues.add makeSampleIssue(
        code = "MATH001",
        message = "Box '" & bid & "' has nonfinite albedo.",
        hint = "Provide finite linear RGB albedo components.",
        subject = box.id,
      )
    entityIdx[bid] = entities.len
    entities.add ResolvedEntity(
      id: box.id,
      home: box.home,
      extent: box.extent,
      albedo: box.albedo,
      segments: @[],
      bindingIdx: -1,
    )

  if hasErrorIssues(issues):
    sortIssues(issues)
    return Report[CompiledPlan](issues: issues)

  # Resolve tracks
  for seg in plan.shot.tracks:
    let tid = string(seg.target)
    if not entityIdx.hasKey(tid):
      issues.add makeSampleIssue(
        code = "REF001",
        message = "Track references missing box ID '" & tid & "'.",
        hint = "Ensure every track target matches a declared box.",
        subject = seg.target,
      )
      continue
    let fId = string(seg.first)
    let lId = string(seg.last)
    var missingCue = false
    if not cueTicks.hasKey(fId):
      missingCue = true
      issues.add makeSampleIssue(
        code = "REF001",
        message = "Track on '" & tid & "' references missing start cue '" & fId & "'.",
        hint = "Ensure track start event exists in Plan.cues.",
        subject = seg.target,
      )
    if not cueTicks.hasKey(lId):
      missingCue = true
      issues.add makeSampleIssue(
        code = "REF001",
        message = "Track on '" & tid & "' references missing end cue '" & lId & "'.",
        hint = "Ensure track end event exists in Plan.cues.",
        subject = seg.target,
      )
    if missingCue:
      continue

    let ft = cueTicks[fId]
    let lt = cueTicks[lId]
    if lt <= ft:
      issues.add makeSampleIssue(
        code = "TIME002",
        message = "Track on '" & tid & "' has empty or reversed interval [" & $ft & ", " & $lt & ") (" & fId & " -> " & lId & ").",
        hint = "Ensure the track end cue occurs strictly after the start cue.",
        subject = seg.target,
        tick = Tick(ft),
      )
      continue
    if not mathApi.isFinite(seg.a) or not mathApi.isFinite(seg.b):
      issues.add makeSampleIssue(
        code = "MATH001",
        message = "Track on '" & tid & "' has nonfinite endpoint coordinates.",
        hint = "Provide finite world endpoints for every track segment.",
        subject = seg.target,
        tick = Tick(ft),
      )
      continue

    let eIdx = entityIdx[tid]
    entities[eIdx].segments.add ResolvedSegment(
      firstTick: ft,
      lastTick: lt,
      a: seg.a,
      b: seg.b,
    )

  # Sort segments per entity and validate non-overlap and continuity
  for i in 0 ..< entities.len:
    if entities[i].segments.len == 0:
      continue
    entities[i].segments.sort(cmpSegment)
    let startGap = mathApi.length64(entities[i].segments[0].a - entities[i].home)
    if not mathApi.isFinite(startGap) or startGap > TrackContinuityTolM:
      issues.add makeSampleIssue(
        code = "TRACK001",
        message = "First track segment on '" & string(entities[i].id) &
          "' starts " & $startGap & " m from box home (tolerance " & $TrackContinuityTolM & " m).",
        hint = "Match the first segment start position to box.home within 1e-6 m.",
        subject = entities[i].id,
        tick = Tick(entities[i].segments[0].firstTick),
      )
    for k in 1 ..< entities[i].segments.len:
      let prevSeg = entities[i].segments[k - 1]
      let curSeg = entities[i].segments[k]
      if curSeg.firstTick < prevSeg.lastTick:
        issues.add makeSampleIssue(
          code = "TRACK001",
          message = "Overlapping track intervals on '" & string(entities[i].id) &
            "': [" & $prevSeg.firstTick & ", " & $prevSeg.lastTick & ") overlaps [" &
            $curSeg.firstTick & ", " & $curSeg.lastTick & ").",
          hint = "Separate or trim overlapping segments on the same target.",
          subject = entities[i].id,
          tick = Tick(curSeg.firstTick),
        )
      else:
        let gap = mathApi.length64(curSeg.a - prevSeg.b)
        if not mathApi.isFinite(gap) or gap > TrackContinuityTolM:
          issues.add makeSampleIssue(
            code = "TRACK001",
            message = "Track discontinuity on '" & string(entities[i].id) &
              "' at tick " & $curSeg.firstTick & ": gap is " & $gap &
              " m (tolerance " & $TrackContinuityTolM & " m).",
            hint = "Match consecutive segment endpoints within 1e-6 m.",
            subject = entities[i].id,
            tick = Tick(curSeg.firstTick),
          )

  # Resolve bindings (G1: at most one binding per child, no nested bindings, no tracks on bound child)
  var bindings = newSeqOfCap[ResolvedBinding](plan.shot.bindings.len)
  for att in plan.shot.bindings:
    let pid = string(att.parent)
    let cid = string(att.child)
    var missingRef = false
    if not entityIdx.hasKey(pid):
      missingRef = true
      issues.add makeSampleIssue(
        code = "REF001",
        message = "Binding references missing parent box '" & pid & "'.",
        hint = "Ensure attachment parent matches a declared box ID.",
        subject = att.child,
      )
    if not entityIdx.hasKey(cid):
      missingRef = true
      issues.add makeSampleIssue(
        code = "REF001",
        message = "Binding references missing child box '" & cid & "'.",
        hint = "Ensure attachment child matches a declared box ID.",
        subject = att.child,
      )
    let fId = string(att.first)
    let lId = string(att.last)
    if not cueTicks.hasKey(fId):
      missingRef = true
      issues.add makeSampleIssue(
        code = "REF001",
        message = "Binding (" & pid & " -> " & cid & ") references missing start cue '" & fId & "'.",
        hint = "Ensure binding start event exists in Plan.cues.",
        subject = att.child,
      )
    if not cueTicks.hasKey(lId):
      missingRef = true
      issues.add makeSampleIssue(
        code = "REF001",
        message = "Binding (" & pid & " -> " & cid & ") references missing end cue '" & lId & "'.",
        hint = "Ensure binding end event exists in Plan.cues.",
        subject = att.child,
      )
    if missingRef:
      continue

    let pIdx = entityIdx[pid]
    let cIdx = entityIdx[cid]
    let ft = cueTicks[fId]
    let lt = cueTicks[lId]

    if pIdx == cIdx:
      issues.add makeSampleIssue(
        code = "BIND001",
        message = "Self-binding on entity '" & pid & "' is not allowed.",
        hint = "Bind distinct parent and child entities.",
        subject = att.child,
        tick = Tick(ft),
      )
      continue
    if lt <= ft:
      issues.add makeSampleIssue(
        code = "TIME002",
        message = "Binding (" & pid & " -> " & cid & ") has empty or reversed interval [" & $ft & ", " & $lt & ").",
        hint = "Ensure binding release cue occurs strictly after bind cue.",
        subject = att.child,
        tick = Tick(ft),
      )
      continue
    if not mathApi.isFinite(att.offset):
      issues.add makeSampleIssue(
        code = "MATH001",
        message = "Binding (" & pid & " -> " & cid & ") has nonfinite local offset.",
        hint = "Provide finite metres for binding offset.",
        subject = att.child,
        tick = Tick(ft),
      )
      continue
    if entities[cIdx].bindingIdx >= 0:
      issues.add makeSampleIssue(
        code = "BIND001",
        message = "Child '" & cid & "' has multiple bindings; G1 permits at most one binding per child.",
        hint = "Remove extra bindings on child '" & cid & "'.",
        subject = att.child,
        tick = Tick(ft),
      )
      continue
    if entities[cIdx].segments.len > 0:
      issues.add makeSampleIssue(
        code = "BIND001",
        message = "Bound child '" & cid & "' also has authored tracks; G1 forbids tracks on a bound child.",
        hint = "Remove tracks on '" & cid & "' or remove its binding.",
        subject = att.child,
        tick = Tick(ft),
      )
      continue

    entities[cIdx].bindingIdx = bindings.len
    bindings.add ResolvedBinding(
      parentIdx: pIdx,
      childIdx: cIdx,
      firstTick: ft,
      lastTick: lt,
      offset: att.offset,
    )

  # Check nested bindings & validate bind continuity + compute exact release pose
  for i in 0 ..< bindings.len:
    let b = bindings[i]
    let pId = string(entities[b.parentIdx].id)
    let cId = string(entities[b.childIdx].id)
    if entities[b.parentIdx].bindingIdx >= 0:
      issues.add makeSampleIssue(
        code = "BIND001",
        message = "Nested binding (" & pId & " -> " & cId & ") where parent '" & pId & "' is itself bound; G1 forbids nested bindings.",
        hint = "Flatten the attachment hierarchy so bound parents are not themselves children.",
        subject = entities[b.childIdx].id,
        tick = Tick(b.firstTick),
      )
      continue

    let parentAtBind = evalUnconstrainedPos(entities[b.parentIdx], b.firstTick)
    let boundChildAtBind = applyParentLocalOffset(parentAtBind, b.offset)
    let childUnconstrainedAtBind = evalUnconstrainedPos(entities[b.childIdx], b.firstTick)
    let bindGap = mathApi.length64(boundChildAtBind - childUnconstrainedAtBind)
    if not mathApi.isFinite(bindGap) or bindGap > BindContinuityTolM:
      issues.add makeSampleIssue(
        code = "BIND001",
        message = "Attachment jump on pair (" & pId & ", " & cId & ") at bind tick " & $b.firstTick &
          ": measured gap " & $bindGap & " m exceeds tolerance " & $BindContinuityTolM & " m.",
        hint = "Align parent pose + local offset with the unconstrained child pose at the bind tick.",
        subject = entities[b.childIdx].id,
        tick = Tick(b.firstTick),
      )
      continue

    # Cold-seek exact release pose at exact lastTick (terminal tick allowed internally)
    let parentAtRelease = evalUnconstrainedPos(entities[b.parentIdx], b.lastTick)
    bindings[i].releasePos = applyParentLocalOffset(parentAtRelease, b.offset)

  if hasErrorIssues(issues):
    sortIssues(issues)
    return Report[CompiledPlan](issues: issues)

  Report[CompiledPlan](
    value: CompiledPlan(
      shotEndTick: shotEndTick,
      camera: plan.shot.camera,
      entities: entities,
      bindings: bindings,
    ),
    issues: @[],
  )

# ---------------------------------------------------------------------------
# Stateless sampling (SPEC §§4.1, 5)
# ---------------------------------------------------------------------------

proc samplePrepared*(cp: CompiledPlan, at: Tick): Report[Snapshot] =
  ## Samples a prepared immutable plan at tick `at` in [0, cp.shotEndTick).
  let t = int64(at)
  if t < 0'i64 or t >= cp.shotEndTick:
    return Report[Snapshot](
      issues: @[
        makeSampleIssue(
          code = "TIME002",
          message = "Requested sample tick " & $t & " is outside shot sampling interval [0, " & $cp.shotEndTick & ").",
          hint = "Sample at an integer tick in [0, tick(frames)).",
          tick = at,
        )
      ]
    )

  var instances = newSeqOfCap[Instance](cp.entities.len)
  for ent in cp.entities:
    var pos: Point[World]
    if ent.bindingIdx < 0:
      pos = evalUnconstrainedPos(ent, t)
    else:
      let b = cp.bindings[ent.bindingIdx]
      if t < b.firstTick:
        pos = ent.home
      elif t < b.lastTick:
        let parentPos = evalUnconstrainedPos(cp.entities[b.parentIdx], t)
        pos = applyParentLocalOffset(parentPos, b.offset)
      else:
        pos = b.releasePos

    instances.add Instance(
      id: ent.id,
      toWorld: mathApi.translation[Local, World](mathApi.rawVec3(pos)),
      extent: ent.extent,
      albedo: ent.albedo,
    )

  Report[Snapshot](
    value: Snapshot(
      tick: at,
      camera: cp.camera,
      instances: instances,
    ),
    issues: @[],
  )

proc sample*(plan: Plan, at: Tick): Report[Snapshot] =
  ## Exact port implementation for `ports.Sample`.
  ## Pure and stateless: evaluates any tick in [0, tick(frames)) identically
  ## regardless of call order or cold seeks.
  let cpRep = preparePlan(plan)
  if hasErrorIssues(cpRep.issues):
    return Report[Snapshot](issues: cpRep.issues)
  samplePrepared(cpRep.value, at)
