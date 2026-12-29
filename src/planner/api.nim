## Deterministic scene planner and validator (Ticket P).
## Implements SPEC §§4, 4.1, 5, and 12 without mutable global state.
import std/[algorithm, heapqueue, math, strutils, tables]
import ../../contracts/v1
import ../clock/api as clockApi
import ../math/api as mathApi

const
  TrackContinuityTol* = 1e-6'f64
  BindContinuityTol* = 1e-5'f64

type
  PlanSpans* = object
    shot*: Span
    rate*: Span
    camera*: Span
    boxes*: seq[Span]     ## Optional spans parallel to shot.boxes
    tracks*: seq[Span]    ## Optional spans parallel to shot.tracks
    bindings*: seq[Span]  ## Optional spans parallel to shot.bindings

  ReadyItem = object
    id: string
    idx: int

  BoxItem = object
    box: Box
    span: Span

  TrackItem = object
    seg: Segment
    span: Span
    tFirst: int64
    tLast: int64
    validInterval: bool

  BindingItem = object
    att: Attachment
    span: Span
    tFirst: int64
    tLast: int64
    valid: bool

proc asciiCmp(a, b: string): int {.inline.} =
  let n = min(a.len, b.len)
  for i in 0 ..< n:
    let ca = ord(a[i])
    let cb = ord(b[i])
    if ca != cb:
      return if ca < cb: -1 else: 1
  if a.len < b.len: -1
  elif a.len > b.len: 1
  else: 0

proc `<`(a, b: ReadyItem): bool {.inline.} =
  asciiCmp(a.id, b.id) < 0

proc emptySpan(): Span {.inline.} =
  Span(path: "", line: 0'i32, column: 0'i32)

proc spanAt(spans: seq[Span], idx: int): Span {.inline.} =
  if idx >= 0 and idx < spans.len: spans[idx]
  else: emptySpan()

proc cmpSpan(a, b: Span): int {.inline.} =
  result = asciiCmp(a.path, b.path)
  if result != 0: return
  result = cmp(a.line, b.line)
  if result != 0: return
  result = cmp(a.column, b.column)

proc makeIssue(
    code, message, hint: string,
    subject: Id = Id(""),
    source: Span = emptySpan(),
    tick: Tick = Tick(-1'i64),
    stage: string = "plan",
    severity: Severity = Severity.error,
): Issue =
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

proc stageRank(stage: string): int =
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

proc cmpIssue(a, b: Issue): int =
  result = cmp(stageRank(a.stage), stageRank(b.stage))
  if result != 0: return
  result = cmp(int64(a.tick), int64(b.tick))
  if result != 0: return
  result = asciiCmp(string(a.subject), string(b.subject))
  if result != 0: return
  result = asciiCmp(a.code, b.code)
  if result != 0: return
  result = cmpSpan(a.source, b.source)
  if result != 0: return
  result = asciiCmp(a.message, b.message)

proc sortIssues(issues: var seq[Issue]) =
  if issues.len > 1:
    issues.sort(cmpIssue)

proc hasErrorIssues(issues: openArray[Issue]): bool =
  for iss in issues:
    if iss.severity == Severity.error:
      return true
  false

proc checkedAddNonNeg(a, b: int64): tuple[ok: bool, val: int64] {.inline.} =
  if a < 0'i64 or b < 0'i64:
    return (false, 0'i64)
  if a > high(int64) - b:
    return (false, 0'i64)
  (true, a + b)

proc formatRate(rate: Rate): string {.inline.} =
  $rate.num & "/" & $rate.den

proc formatVec3(v: Vec3): string =
  "[" & $v[0] & ", " & $v[1] & ", " & $v[2] & "]"

proc formatVec3_64(v: array[3, float64]): string =
  "[" & $v[0] & ", " & $v[1] & ", " & $v[2] & "]"

proc dist64(a, b: array[3, float64]): float64 {.inline.} =
  let dx = a[0] - b[0]
  let dy = a[1] - b[1]
  let dz = a[2] - b[2]
  sqrt(dx * dx + dy * dy + dz * dz)

proc toVec3_64(p: Point[World]): array[3, float64] {.inline.} =
  let v = Vec3(p)
  [float64(v[0]), float64(v[1]), float64(v[2])]

proc cmpVec3(a, b: Vec3): int {.inline.} =
  for k in 0 .. 2:
    if a[k] < b[k]: return -1
    if a[k] > b[k]: return 1
  0

proc cmpBoxItem(a, b: BoxItem): int =
  result = asciiCmp(string(a.box.id), string(b.box.id))
  if result != 0: return
  result = cmpSpan(a.span, b.span)
  if result != 0: return
  result = cmpVec3(Vec3(a.box.home), Vec3(b.box.home))
  if result != 0: return
  result = cmpVec3(a.box.extent, b.box.extent)
  if result != 0: return
  result = cmpVec3(a.box.albedo, b.box.albedo)

proc cmpEventCanon(a, b: Event): int =
  result = asciiCmp(string(a.id), string(b.id))
  if result != 0: return
  result = cmpSpan(a.source, b.source)
  if result != 0: return
  result = asciiCmp(string(a.after), string(b.after))
  if result != 0: return
  result = cmp(int64(a.delta), int64(b.delta))

proc cmpCue(a, b: Cue): int =
  result = cmp(int64(a.tick), int64(b.tick))
  if result != 0: return
  result = asciiCmp(string(a.id), string(b.id))

proc cmpTrackItem(a, b: TrackItem): int =
  result = asciiCmp(string(a.seg.target), string(b.seg.target))
  if result != 0: return
  result = cmp(a.tFirst, b.tFirst)
  if result != 0: return
  result = cmp(a.tLast, b.tLast)
  if result != 0: return
  result = asciiCmp(string(a.seg.first), string(b.seg.first))
  if result != 0: return
  result = asciiCmp(string(a.seg.last), string(b.seg.last))
  if result != 0: return
  result = cmpVec3(Vec3(a.seg.a), Vec3(b.seg.a))
  if result != 0: return
  result = cmpVec3(Vec3(a.seg.b), Vec3(b.seg.b))
  if result != 0: return
  result = cmpSpan(a.span, b.span)

proc cmpBindingItem(a, b: BindingItem): int =
  result = asciiCmp(string(a.att.child), string(b.att.child))
  if result != 0: return
  result = asciiCmp(string(a.att.parent), string(b.att.parent))
  if result != 0: return
  result = cmp(a.tFirst, b.tFirst)
  if result != 0: return
  result = cmp(a.tLast, b.tLast)
  if result != 0: return
  result = asciiCmp(string(a.att.first), string(b.att.first))
  if result != 0: return
  result = asciiCmp(string(a.att.last), string(b.att.last))
  if result != 0: return
  result = cmpVec3(Vec3(a.att.offset), Vec3(b.att.offset))
  if result != 0: return
  result = cmpSpan(a.span, b.span)

proc sampleUnconstrainedPos64(
    home: Point[World],
    tracks: openArray[TrackItem],
    atTick: int64,
): array[3, float64] =
  ## Samples a box's unconstrained world position at `atTick` per SPEC §4.1:
  ## before first segment -> home; inside [first, last) -> cubic s=u^2(3-2u);
  ## in gaps or at/after final segment -> previous segment endpoint b.
  if tracks.len == 0 or atTick <= tracks[0].tFirst:
    return toVec3_64(home)

  var held = toVec3_64(home)
  for item in tracks:
    if atTick < item.tFirst:
      return held
    if atTick < item.tLast:
      let spanTicks = float64(item.tLast - item.tFirst)
      var u = float64(atTick - item.tFirst) / spanTicks
      if u < 0.0'f64: u = 0.0'f64
      elif u > 1.0'f64: u = 1.0'f64
      let s = u * u * (3.0'f64 - 2.0'f64 * u)
      let va = toVec3_64(item.seg.a)
      let vb = toVec3_64(item.seg.b)
      return [
        va[0] + s * (vb[0] - va[0]),
        va[1] + s * (vb[1] - va[1]),
        va[2] + s * (vb[2] - va[2]),
      ]
    held = toVec3_64(item.seg.b)
  held

proc resolveWithSpans*(shot: Shot, spans: PlanSpans): Report[Plan] =
  ## Validates an arbitrary in-memory Shot (with optional source spans) and produces
  ## a reproducible frozen Plan per SPEC §§4, 4.1, and 5.
  var issues: seq[Issue] = @[]

  # 1. Rate, frames, and shot endpoint tick
  let rateRep = clockApi.reduceRate(shot.rate)
  let rateValid = not hasErrorIssues(rateRep.issues)
  let reducedRate = if rateValid: rateRep.value else: shot.rate
  if not rateValid:
    for iss in rateRep.issues:
      issues.add(
        makeIssue(
          code = iss.code,
          message = iss.message,
          hint = iss.hint,
          subject = iss.subject,
          source = spans.rate,
          tick = Tick(-1'i64),
          stage = "plan",
          severity = iss.severity,
        )
      )

  var shotEndValid = false
  var shotEndTick = 0'i64
  if shot.frames <= 0'i32:
    issues.add(
      makeIssue(
        code = "TIME002",
        message = "Shot frame count " & $shot.frames & " at rate " & formatRate(reducedRate) &
          " is nonpositive; expected frames > 0 for interval [0, frames].",
        hint = "Set shot.frames to a positive integer.",
        subject = Id(""),
        source = spans.shot,
        tick = Tick(-1'i64),
      )
    )
  elif rateValid:
    let endRep = clockApi.tickAt(int64(shot.frames), reducedRate)
    if hasErrorIssues(endRep.issues):
      for iss in endRep.issues:
        issues.add(
          makeIssue(
            code = iss.code,
            message = iss.message,
            hint = iss.hint,
            subject = Id(""),
            source = spans.rate,
            tick = Tick(-1'i64),
            stage = "plan",
            severity = iss.severity,
          )
        )
    else:
      shotEndValid = true
      shotEndTick = int64(endRep.value)

  # 2. Camera validation via spatial math module (SPEC §3.1)
  let camRep = mathApi.cameraBasis(shot.camera)
  if hasErrorIssues(camRep.issues):
    for iss in camRep.issues:
      issues.add(
        makeIssue(
          code = iss.code,
          message = iss.message,
          hint = iss.hint,
          subject = Id(""),
          source = spans.camera,
          tick = Tick(-1'i64),
          stage = "plan",
          severity = iss.severity,
        )
      )

  # 3. Boxes validation and ASCII ID sorting
  var boxItems = newSeqOfCap[BoxItem](shot.boxes.len)
  for i, b in shot.boxes:
    boxItems.add(BoxItem(box: b, span: spanAt(spans.boxes, i)))
  boxItems.sort(cmpBoxItem)

  var boxIndexById = initTable[string, int](boxItems.len * 2 + 1)
  var dupBoxIds = initTable[string, bool]()
  var sortedBoxes = newSeqOfCap[Box](boxItems.len)
  var boxHomeFinite = newSeqOfCap[bool](boxItems.len)

  for i, item in boxItems:
    let b = item.box
    let idStr = string(b.id)
    if idStr.len == 0:
      issues.add(
        makeIssue(
          code = "REF001",
          message = "Box record at index " & $i & " has an empty ID; expected a non-empty unique box ID.",
          hint = "Assign a non-empty unique identifier to every box.",
          subject = b.id,
          source = item.span,
        )
      )
      continue

    if boxIndexById.hasKey(idStr):
      dupBoxIds[idStr] = true
      issues.add(
        makeIssue(
          code = "REF001",
          message = "Duplicate box ID '" & idStr & "' in boxes collection.",
          hint = "Ensure every box has a distinct ID.",
          subject = b.id,
          source = item.span,
        )
      )
      continue

    let bIdx = sortedBoxes.len
    boxIndexById[idStr] = bIdx
    sortedBoxes.add(b)

    let homeOk = mathApi.isFinite(b.home)
    boxHomeFinite.add(homeOk)
    if not homeOk:
      issues.add(
        makeIssue(
          code = "MATH001",
          message = "Box '" & idStr & "' has nonfinite home position " & formatVec3(Vec3(b.home)) & ".",
          hint = "Provide finite world coordinates in metres for box.home.",
          subject = b.id,
          source = item.span,
        )
      )

    if not mathApi.isFinite(b.extent) or b.extent[0] <= 0'f32 or b.extent[1] <= 0'f32 or b.extent[2] <= 0'f32:
      issues.add(
        makeIssue(
          code = "MATH001",
          message = "Box '" & idStr & "' has invalid extent " & formatVec3(b.extent) &
            "; expected finite positive dimensions in metres.",
          hint = "Set all three box.extent components to finite values > 0.",
          subject = b.id,
          source = item.span,
        )
      )

    if not mathApi.isFinite(b.albedo) or
        b.albedo[0] < 0'f32 or b.albedo[0] > 1'f32 or
        b.albedo[1] < 0'f32 or b.albedo[1] > 1'f32 or
        b.albedo[2] < 0'f32 or b.albedo[2] > 1'f32:
      issues.add(
        makeIssue(
          code = "MATH001",
          message = "Box '" & idStr & "' has invalid linear RGB albedo " & formatVec3(b.albedo) &
            "; expected finite values in [0, 1].",
          hint = "Set each box.albedo channel to a finite value within [0, 1].",
          subject = b.id,
          source = item.span,
        )
      )

  # 4. Events validation, cycle detection, topological tick resolution, and cue table
  var canonEvents = shot.events
  canonEvents.sort(cmpEventCanon)

  var eventIdxById = initTable[string, int](canonEvents.len * 2 + 1)
  var hasEventIdErrors = false

  for i, ev in canonEvents:
    let idStr = string(ev.id)
    if idStr.len == 0:
      hasEventIdErrors = true
      issues.add(
        makeIssue(
          code = "REF001",
          message = "Event record at index " & $i & " has an empty ID; expected a non-empty unique event ID.",
          hint = "Assign a non-empty unique identifier to every event.",
          subject = ev.id,
          source = ev.source,
        )
      )
      continue

    if eventIdxById.hasKey(idStr):
      hasEventIdErrors = true
      issues.add(
        makeIssue(
          code = "REF001",
          message = "Duplicate event ID '" & idStr & "' in events collection.",
          hint = "Ensure every event has a distinct ID.",
          subject = ev.id,
          source = ev.source,
        )
      )
    else:
      eventIdxById[idStr] = i

  var eventTickById = initTable[string, int64](canonEvents.len * 2 + 1)
  var topoEvents = newSeqOfCap[Event](canonEvents.len)
  var cues = newSeqOfCap[Cue](canonEvents.len)

  if not hasEventIdErrors:
    let ne = canonEvents.len
    var predIdx = newSeq[int](ne)
    var children = newSeq[seq[int]](ne)
    var inDeg = newSeq[int](ne)
    var hasMissingPred = newSeq[bool](ne)
    var hasNegDelta = newSeq[bool](ne)

    for i in 0 ..< ne:
      predIdx[i] = -1
      let ev = canonEvents[i]
      if int64(ev.delta) < 0'i64:
        hasNegDelta[i] = true
        issues.add(
          makeIssue(
            code = "TIME002",
            message = "Event '" & string(ev.id) & "' has negative tick delta " & $int64(ev.delta) &
              " at rate " & formatRate(reducedRate) & "; expected delta >= 0 in [0, " &
              (if shotEndValid: $shotEndTick else: "shotEnd") & "].",
            hint = "Use a nonnegative event delta or reorder the event dependency.",
            subject = ev.id,
            source = ev.source,
          )
        )

      let afterStr = string(ev.after)
      if afterStr.len > 0:
        if not eventIdxById.hasKey(afterStr):
          hasMissingPred[i] = true
          issues.add(
            makeIssue(
              code = "REF001",
              message = "Event '" & string(ev.id) & "' references missing predecessor '" & afterStr & "'.",
              hint = "Declare event '" & afterStr & "' or update '" & string(ev.id) & "'.after to an existing event or empty origin.",
              subject = ev.id,
              source = ev.source,
            )
          )
        else:
          let p = eventIdxById[afterStr]
          predIdx[i] = p
          children[p].add(i)
          inDeg[i] = 1

    # Stable topological traversal (Kahn's algorithm with ASCII ID min-heap)
    var ready = initHeapQueue[ReadyItem]()
    for i in 0 ..< ne:
      if inDeg[i] == 0:
        ready.push(ReadyItem(id: string(canonEvents[i].id), idx: i))

    var topoOrder = newSeqOfCap[int](ne)
    var visited = newSeq[bool](ne)

    while ready.len > 0:
      let item = ready.pop()
      let u = item.idx
      visited[u] = true
      topoOrder.add(u)
      for child in children[u]:
        dec inDeg[child]
        if inDeg[child] == 0:
          ready.push(ReadyItem(id: string(canonEvents[child].id), idx: child))

    # Cycle extraction with canonical ordered predecessor path
    if topoOrder.len < ne:
      var state = newSeq[int8](ne) # 0=unvisited, 1=active walk, 2=closed
      for i in 0 ..< ne:
        if visited[i] or state[i] != 0'i8:
          continue
        var walk: seq[int] = @[]
        var posInWalk = initTable[int, int]()
        var cur = i
        while cur >= 0 and not visited[cur] and state[cur] == 0'i8:
          state[cur] = 1'i8
          posInWalk[cur] = walk.len
          walk.add(cur)
          cur = predIdx[cur]

        if cur >= 0 and state[cur] == 1'i8:
          let startPos = posInWalk[cur]
          let cycleSlice = walk[startPos ..< walk.len]
          var minPos = 0
          for k in 1 ..< cycleSlice.len:
            if asciiCmp(string(canonEvents[cycleSlice[k]].id), string(canonEvents[cycleSlice[minPos]].id)) < 0:
              minPos = k
          var pathParts = newSeqOfCap[string](cycleSlice.len + 1)
          for k in 0 ..< cycleSlice.len:
            let nodeIdx = cycleSlice[(minPos + k) mod cycleSlice.len]
            pathParts.add(string(canonEvents[nodeIdx].id))
          let anchorIdx = cycleSlice[minPos]
          pathParts.add(string(canonEvents[anchorIdx].id))
          let pathStr = pathParts.join(" -> ")
          issues.add(
            makeIssue(
              code = "TIME001",
              message = "Cycle in event dependencies along ordered predecessor path: " & pathStr & ".",
              hint = "Break the cycle by pointing '" & string(canonEvents[anchorIdx].id) &
                "'.after to an earlier acyclic event or empty origin.",
              subject = canonEvents[anchorIdx].id,
              source = canonEvents[anchorIdx].source,
            )
          )

        for nodeIdx in walk:
          state[nodeIdx] = 2'i8

    # Resolve absolute ticks and enforce [0, shotEndTick]
    var absTick = newSeq[int64](ne)
    var nodeFailed = newSeq[bool](ne)

    for u in topoOrder:
      let ev = canonEvents[u]
      let p = predIdx[u]
      if hasMissingPred[u] or hasNegDelta[u]:
        nodeFailed[u] = true
        continue
      if p >= 0 and nodeFailed[p]:
        nodeFailed[u] = true
        continue

      if p < 0:
        absTick[u] = int64(ev.delta)
      else:
        let sum = checkedAddNonNeg(absTick[p], int64(ev.delta))
        if not sum.ok:
          nodeFailed[u] = true
          issues.add(
            makeIssue(
              code = "TIME002",
              message = "Integer overflow resolving tick for event '" & string(ev.id) &
                "' (predecessor '" & string(canonEvents[p].id) & "' tick " & $absTick[p] &
                " + delta " & $int64(ev.delta) & ") at rate " & formatRate(reducedRate) &
                " in shot interval [0, " & (if shotEndValid: $shotEndTick else: "shotEnd") & "].",
              hint = "Reduce event tick deltas so resolved ticks stay within int64 and the shot interval.",
              subject = ev.id,
              source = ev.source,
            )
          )
          continue
        absTick[u] = sum.val

      if shotEndValid and (absTick[u] < 0'i64 or absTick[u] > shotEndTick):
        nodeFailed[u] = true
        issues.add(
          makeIssue(
            code = "TIME002",
            message = "Event '" & string(ev.id) & "' resolves to tick " & $absTick[u] &
              " at rate " & formatRate(reducedRate) & ", outside shot tick interval [0, " &
              $shotEndTick & "] (frames 0.." & $shot.frames & ").",
            hint = "Adjust '" & string(ev.id) & "' or its predecessors so its tick lies in [0, " &
              $shotEndTick & "], or increase shot.frames.",
            subject = ev.id,
            source = ev.source,
          )
        )
        continue

      eventTickById[string(ev.id)] = absTick[u]
      topoEvents.add(ev)
      cues.add(Cue(id: ev.id, tick: Tick(absTick[u])))

    cues.sort(cmpCue)

  # 5. Tracks validation, grouping by (target, time), overlap, and continuity
  var rawTracks = newSeqOfCap[TrackItem](shot.tracks.len)
  var targetHasAnyTrack = initTable[string, Span]()

  for i, seg in shot.tracks:
    let segSpan = spanAt(spans.tracks, i)
    let targetStr = string(seg.target)
    let firstStr = string(seg.first)
    let lastStr = string(seg.last)
    var ok = true

    if targetStr.len == 0 or not boxIndexById.hasKey(targetStr):
      ok = false
      issues.add(
        makeIssue(
          code = "REF001",
          message = "Track (" & firstStr & ".." & lastStr & ") references missing target box '" & targetStr & "'.",
          hint = "Declare box '" & targetStr & "' or point the track to an existing box ID.",
          subject = seg.target,
          source = segSpan,
        )
      )
    else:
      if not targetHasAnyTrack.hasKey(targetStr):
        targetHasAnyTrack[targetStr] = segSpan

    var haveFirst = false
    var haveLast = false
    var tFirst = 0'i64
    var tLast = 0'i64

    if firstStr.len == 0 or (not hasEventIdErrors and not eventIdxById.hasKey(firstStr)):
      ok = false
      issues.add(
        makeIssue(
          code = "REF001",
          message = "Track on target '" & targetStr & "' references missing start event '" & firstStr & "'.",
          hint = "Declare event '" & firstStr & "' or update track.first to an existing event ID.",
          subject = seg.target,
          source = segSpan,
        )
      )
    elif eventTickById.hasKey(firstStr):
      haveFirst = true
      tFirst = eventTickById[firstStr]
    else:
      ok = false # Event failed earlier; suppress duplicate REF001

    if lastStr.len == 0 or (not hasEventIdErrors and not eventIdxById.hasKey(lastStr)):
      ok = false
      issues.add(
        makeIssue(
          code = "REF001",
          message = "Track on target '" & targetStr & "' references missing end event '" & lastStr & "'.",
          hint = "Declare event '" & lastStr & "' or update track.last to an existing event ID.",
          subject = seg.target,
          source = segSpan,
        )
      )
    elif eventTickById.hasKey(lastStr):
      haveLast = true
      tLast = eventTickById[lastStr]
    else:
      ok = false # Event failed earlier; suppress duplicate REF001

    if not mathApi.isFinite(seg.a) or not mathApi.isFinite(seg.b):
      ok = false
      issues.add(
        makeIssue(
          code = "NUM001",
          message = "Track on target '" & targetStr & "' (" & firstStr & ".." & lastStr &
            ") has nonfinite endpoints a=" & formatVec3(Vec3(seg.a)) & ", b=" & formatVec3(Vec3(seg.b)) & ".",
          hint = "Provide finite world coordinates in metres for track endpoints a and b.",
          subject = seg.target,
          source = segSpan,
          tick = if haveFirst: Tick(tFirst) else: Tick(-1'i64),
        )
      )

    var validInterval = false
    if haveFirst and haveLast:
      if tLast <= tFirst:
        ok = false
        issues.add(
          makeIssue(
            code = "TIME002",
            message = "Track on target '" & targetStr & "' has empty or reversed interval [" &
              firstStr & "@" & $tFirst & ", " & lastStr & "@" & $tLast & ") at rate " &
              formatRate(reducedRate) & "; expected last tick > first tick.",
            hint = "Ensure track end event '" & lastStr & "' occurs strictly after start event '" & firstStr & "'.",
            subject = seg.target,
            source = segSpan,
            tick = Tick(tFirst),
          )
        )
      else:
        validInterval = true

    if ok and validInterval:
      rawTracks.add(
        TrackItem(
          seg: seg,
          span: segSpan,
          tFirst: tFirst,
          tLast: tLast,
          validInterval: true,
        )
      )

  rawTracks.sort(cmpTrackItem)

  var tracksByTarget = initTable[string, seq[TrackItem]]()
  var targetHasOverlap = initTable[string, bool]()
  var sortedTracks = newSeqOfCap[Segment](rawTracks.len)

  for item in rawTracks:
    let tId = string(item.seg.target)
    if not tracksByTarget.hasKey(tId):
      tracksByTarget[tId] = @[]
    tracksByTarget[tId].add(item)
    sortedTracks.add(item.seg)

  # Overlap and continuity checks per target
  for bIdx, b in sortedBoxes:
    let tId = string(b.id)
    if not tracksByTarget.hasKey(tId):
      continue
    let segs = tracksByTarget[tId]
    var hasOverlap = false
    var activeIdx = 0
    for k in 1 ..< segs.len:
      let prev = segs[activeIdx]
      let curr = segs[k]
      if curr.tFirst < prev.tLast:
        hasOverlap = true
        let overlapEnd = min(prev.tLast, curr.tLast)
        issues.add(
          makeIssue(
            code = "TRACK001",
            message = "Conflicting overlapping track writers on target '" & tId &
              "' over tick interval [" & $curr.tFirst & ", " & $overlapEnd &
              "): writer (" & string(prev.seg.first) & ".." & string(prev.seg.last) &
              " [" & $prev.tFirst & ", " & $prev.tLast & ")) overlaps writer (" &
              string(curr.seg.first) & ".." & string(curr.seg.last) &
              " [" & $curr.tFirst & ", " & $curr.tLast & ")).",
            hint = "Adjust track start/end events on '" & tId & "' so intervals are half-open and non-overlapping.",
            subject = b.id,
            source = curr.span,
            tick = Tick(curr.tFirst),
          )
        )
      if curr.tLast > prev.tLast:
        activeIdx = k

    targetHasOverlap[tId] = hasOverlap

    # Continuity checks when target has no overlapping writers, unique ID, and finite home
    if not hasOverlap and not dupBoxIds.hasKey(tId) and boxHomeFinite[bIdx]:
      let home64 = toVec3_64(b.home)
      let firstA64 = toVec3_64(segs[0].seg.a)
      let startGap = dist64(home64, firstA64)
      if startGap > TrackContinuityTol:
        issues.add(
          makeIssue(
            code = "TRACK001",
            message = "Track discontinuity on target '" & tId & "' at tick " & $segs[0].tFirst &
              " (interval [" & $segs[0].tFirst & ", " & $segs[0].tLast &
              ")): box home " & formatVec3_64(home64) & " disagrees with first segment (" &
              string(segs[0].seg.first) & ".." & string(segs[0].seg.last) & ") start " &
              formatVec3_64(firstA64) & " by " & $startGap & " m (tolerance 1e-6 m).",
            hint = "Match the first track's start point a to box '" & tId & "'.home within 1e-6 m.",
            subject = b.id,
            source = segs[0].span,
            tick = Tick(segs[0].tFirst),
          )
        )

      for k in 1 ..< segs.len:
        let prev = segs[k - 1]
        let curr = segs[k]
        let prevB64 = toVec3_64(prev.seg.b)
        let currA64 = toVec3_64(curr.seg.a)
        let gap = dist64(prevB64, currA64)
        if gap > TrackContinuityTol:
          issues.add(
            makeIssue(
              code = "TRACK001",
              message = "Track discontinuity on target '" & tId & "' at tick " & $curr.tFirst &
                " between writer (" & string(prev.seg.first) & ".." & string(prev.seg.last) &
                ") end " & formatVec3_64(prevB64) & " and writer (" & string(curr.seg.first) &
                ".." & string(curr.seg.last) & ") start " & formatVec3_64(currA64) &
                " (gap " & $gap & " m exceeds tolerance 1e-6 m).",
              hint = "Align consecutive track endpoints on '" & tId & "' within 1e-6 m.",
              subject = b.id,
              source = curr.span,
              tick = Tick(curr.tFirst),
            )
          )

  # 6. Bindings validation, G1 topology, and attachment continuity at exact bind tick
  var bindingItems = newSeqOfCap[BindingItem](shot.bindings.len)
  var parentSet = initTable[string, seq[string]]()
  var childCounts = initTable[string, int]()

  for i, att in shot.bindings:
    let bSpan = spanAt(spans.bindings, i)
    let parentStr = string(att.parent)
    let childStr = string(att.child)
    let firstStr = string(att.first)
    let lastStr = string(att.last)
    var ok = true

    let parentExists = parentStr.len > 0 and boxIndexById.hasKey(parentStr)
    let childExists = childStr.len > 0 and boxIndexById.hasKey(childStr)

    if not parentExists:
      ok = false
      issues.add(
        makeIssue(
          code = "REF001",
          message = "Binding (" & parentStr & " -> " & childStr & ") references missing parent box '" & parentStr & "'.",
          hint = "Declare box '" & parentStr & "' or update binding.parent to an existing box ID.",
          subject = att.parent,
          source = bSpan,
        )
      )

    if not childExists:
      ok = false
      issues.add(
        makeIssue(
          code = "REF001",
          message = "Binding (" & parentStr & " -> " & childStr & ") references missing child box '" & childStr & "'.",
          hint = "Declare box '" & childStr & "' or update binding.child to an existing box ID.",
          subject = att.child,
          source = bSpan,
        )
      )

    if parentExists and childExists and parentStr == childStr:
      ok = false
      issues.add(
        makeIssue(
          code = "BIND001",
          message = "Invalid self-binding on pair (" & parentStr & ", " & childStr & "): a box cannot bind to itself.",
          hint = "Use distinct parent and child box IDs in the binding.",
          subject = att.child,
          source = bSpan,
        )
      )

    var haveFirst = false
    var haveLast = false
    var tFirst = 0'i64
    var tLast = 0'i64

    if firstStr.len == 0 or (not hasEventIdErrors and not eventIdxById.hasKey(firstStr)):
      ok = false
      issues.add(
        makeIssue(
          code = "REF001",
          message = "Binding (" & parentStr & " -> " & childStr & ") references missing bind event '" & firstStr & "'.",
          hint = "Declare event '" & firstStr & "' or update binding.first to an existing event ID.",
          subject = att.child,
          source = bSpan,
        )
      )
    elif eventTickById.hasKey(firstStr):
      haveFirst = true
      tFirst = eventTickById[firstStr]
    else:
      ok = false

    if lastStr.len == 0 or (not hasEventIdErrors and not eventIdxById.hasKey(lastStr)):
      ok = false
      issues.add(
        makeIssue(
          code = "REF001",
          message = "Binding (" & parentStr & " -> " & childStr & ") references missing release event '" & lastStr & "'.",
          hint = "Declare event '" & lastStr & "' or update binding.last to an existing event ID.",
          subject = att.child,
          source = bSpan,
        )
      )
    elif eventTickById.hasKey(lastStr):
      haveLast = true
      tLast = eventTickById[lastStr]
    else:
      ok = false

    if not mathApi.isFinite(att.offset):
      ok = false
      issues.add(
        makeIssue(
          code = "BIND001",
          message = "Binding (" & parentStr & " -> " & childStr & ") has nonfinite local offset " &
            formatVec3(Vec3(att.offset)) & ".",
          hint = "Provide finite local offset coordinates in metres.",
          subject = att.child,
          source = bSpan,
          tick = if haveFirst: Tick(tFirst) else: Tick(-1'i64),
        )
      )

    if haveFirst and haveLast:
      if tLast <= tFirst:
        ok = false
        issues.add(
          makeIssue(
            code = "TIME002",
            message = "Binding (" & parentStr & " -> " & childStr & ") has empty or reversed interval [" &
              firstStr & "@" & $tFirst & ", " & lastStr & "@" & $tLast & ") at rate " &
              formatRate(reducedRate) & "; expected release tick > bind tick.",
            hint = "Ensure binding release event '" & lastStr & "' occurs strictly after bind event '" & firstStr & "'.",
            subject = att.child,
            source = bSpan,
            tick = Tick(tFirst),
          )
        )

    if parentExists and childExists and parentStr != childStr:
      if not parentSet.hasKey(parentStr):
        parentSet[parentStr] = @[]
      parentSet[parentStr].add(childStr)
      childCounts[childStr] = childCounts.getOrDefault(childStr, 0) + 1

    bindingItems.add(
      BindingItem(
        att: att,
        span: bSpan,
        tFirst: if haveFirst: tFirst else: -1'i64,
        tLast: if haveLast: tLast else: -1'i64,
        valid: ok and haveFirst and haveLast,
      )
    )

  bindingItems.sort(cmpBindingItem)

  # G1 topology checks & attach-time continuity
  var seenChild = initTable[string, string]() # child -> first parent
  var sortedBindings = newSeqOfCap[Attachment](bindingItems.len)

  for item in bindingItems:
    let att = item.att
    let parentStr = string(att.parent)
    let childStr = string(att.child)
    var topoOk = item.valid

    if boxIndexById.hasKey(parentStr) and boxIndexById.hasKey(childStr) and parentStr != childStr:
      # Rule 1: at most one binding per child
      if seenChild.hasKey(childStr):
        topoOk = false
        issues.add(
          makeIssue(
            code = "BIND001",
            message = "Multiple bindings target child '" & childStr & "' (pair (" & parentStr & ", " &
              childStr & ") conflicts with existing parent '" & seenChild[childStr] & "'); G1 allows at most one binding per child.",
            hint = "Keep at most one binding for child '" & childStr & "'.",
            subject = att.child,
            source = item.span,
            tick = if item.tFirst >= 0'i64: Tick(item.tFirst) else: Tick(-1'i64),
          )
        )
      else:
        seenChild[childStr] = parentStr

      # Rule 2: no nested bindings or attachment cycles (parent cannot be a child; child cannot be a parent)
      let parentIsChild = childCounts.getOrDefault(parentStr, 0) > 0
      let childIsParent = parentSet.hasKey(childStr)
      if parentIsChild and childIsParent:
        topoOk = false
        issues.add(
          makeIssue(
            code = "BIND001",
            message = "Cyclic or nested binding on pair (" & parentStr & ", " & childStr &
              "): both '" & parentStr & "' and '" & childStr & "' participate as parent and child; G1 forbids nested/cyclic bindings.",
            hint = "Break the binding cycle/nesting so parents are never bound children.",
            subject = att.child,
            source = item.span,
            tick = if item.tFirst >= 0'i64: Tick(item.tFirst) else: Tick(-1'i64),
          )
        )
      elif parentIsChild:
        topoOk = false
        issues.add(
          makeIssue(
            code = "BIND001",
            message = "Nested binding on pair (" & parentStr & ", " & childStr &
              "): parent '" & parentStr & "' is itself bound as a child; G1 forbids nested bindings.",
            hint = "Bind '" & childStr & "' only to an unbound parent box.",
            subject = att.child,
            source = item.span,
            tick = if item.tFirst >= 0'i64: Tick(item.tFirst) else: Tick(-1'i64),
          )
        )
      elif childIsParent:
        topoOk = false
        issues.add(
          makeIssue(
            code = "BIND001",
            message = "Nested binding on pair (" & parentStr & ", " & childStr &
              "): child '" & childStr & "' is also used as a binding parent; G1 forbids nested bindings.",
            hint = "Remove nested bindings where '" & childStr & "' acts as a parent.",
            subject = att.child,
            source = item.span,
            tick = if item.tFirst >= 0'i64: Tick(item.tFirst) else: Tick(-1'i64),
          )
        )

      # Rule 3: no track on a bound child
      if targetHasAnyTrack.hasKey(childStr):
        topoOk = false
        issues.add(
          makeIssue(
            code = "BIND001",
            message = "Bound child '" & childStr & "' in pair (" & parentStr & ", " & childStr &
              ") also has a motion track; G1 forbids tracks on a bound child.",
            hint = "Remove tracks targeting '" & childStr & "' or remove its binding to '" & parentStr & "'.",
            subject = att.child,
            source = item.span,
            tick = if item.tFirst >= 0'i64: Tick(item.tFirst) else: Tick(-1'i64),
          )
        )

    # Rule 4: attach-time continuity |(parentPos(tFirst) + offset) - childPos(tFirst)| <= 1e-5 m
    if topoOk:
      let pIdx = boxIndexById[parentStr]
      let cIdx = boxIndexById[childStr]
      if not dupBoxIds.hasKey(parentStr) and not dupBoxIds.hasKey(childStr) and
          boxHomeFinite[pIdx] and boxHomeFinite[cIdx] and not targetHasOverlap.getOrDefault(parentStr, false):
        let pTracks = tracksByTarget.getOrDefault(parentStr, @[])
        let parentPos = sampleUnconstrainedPos64(sortedBoxes[pIdx].home, pTracks, item.tFirst)
        let off = Vec3(att.offset)
        let expectedChildPos = [
          parentPos[0] + float64(off[0]),
          parentPos[1] + float64(off[1]),
          parentPos[2] + float64(off[2]),
        ]
        let actualChildPos = toVec3_64(sortedBoxes[cIdx].home)
        let gap = dist64(expectedChildPos, actualChildPos)
        if gap > BindContinuityTol:
          issues.add(
            makeIssue(
              code = "BIND001",
              message = "Attachment continuity jump for pair (" & parentStr & ", " & childStr &
                ") at bind tick " & $item.tFirst & " (event '" & string(att.first) &
                "'): parent+offset " & formatVec3_64(expectedChildPos) &
                " differs from child pose " & formatVec3_64(actualChildPos) &
                " by gap " & $gap & " m (tolerance 1e-5 m).",
              hint = "Align binding offset, bind event '" & string(att.first) &
                "', or box '" & childStr & "'.home so the attach gap is <= 1e-5 m.",
              subject = att.child,
              source = item.span,
              tick = Tick(item.tFirst),
            )
          )

    sortedBindings.add(att)

  if hasErrorIssues(issues):
    sortIssues(issues)
    result.issues = issues
    return

  result.value = Plan(
    shot: Shot(
      id: shot.id,
      rate: reducedRate,
      frames: shot.frames,
      camera: shot.camera,
      boxes: sortedBoxes,
      events: topoEvents,
      tracks: sortedTracks,
      bindings: sortedBindings,
    ),
    cues: cues,
  )

proc resolve*(shot: Shot): Report[Plan] =
  ## Port implementation of `contracts/ports.nim` `Resolve`.
  resolveWithSpans(shot, PlanSpans())
