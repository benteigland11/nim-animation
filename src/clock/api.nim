## Time and event normalization (Ticket T).
## Implements SPEC §§4.1, 5, and 12 without mutable global state.
import std/[algorithm, heapqueue, strutils, tables]
import ../../contracts/v1

const
  TicksPerSecond* = 48000'i64
  MinFps* = 1'i64
  MaxFps* = 240'i64

type
  FrameEvent* = object
    id*, after*: Id
    frames*: int64
    source*: Span

  ReadyItem = object
    id: string
    idx: int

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

proc hasErrorIssues(issues: openArray[Issue]): bool =
  for iss in issues:
    if iss.severity == Severity.error:
      return true
  false

proc gcdInt64(a, b: int64): int64 =
  var x = a
  var y = b
  while y != 0'i64:
    let r = x mod y
    x = y
    y = r
  x

proc checkedMulNonNeg(a, b: int64): tuple[ok: bool, val: int64] {.inline.} =
  if a < 0'i64 or b < 0'i64:
    return (false, 0'i64)
  if a == 0'i64 or b == 0'i64:
    return (true, 0'i64)
  if a > high(int64) div b:
    return (false, 0'i64)
  (true, a * b)

proc checkedAddNonNeg(a, b: int64): tuple[ok: bool, val: int64] {.inline.} =
  if a < 0'i64 or b < 0'i64:
    return (false, 0'i64)
  if a > high(int64) - b:
    return (false, 0'i64)
  (true, a + b)

proc formatRate(rate: Rate): string {.inline.} =
  $rate.num & "/" & $rate.den

proc reduceRate*(rate: Rate): Report[Rate] =
  ## Reduces a rational frame rate by gcd and enforces positive components
  ## within [1, 240] fps per SPEC §§4.1 and 5.
  if rate.num <= 0'i32 or rate.den <= 0'i32:
    result.issues.add(
      makeIssue(
        code = "TIME002",
        message = "Invalid frame rate " & formatRate(rate) &
          ": expected positive numerator and denominator within 1..240 fps.",
        hint = "Provide a rational rate [num, den] with num > 0, den > 0, and 1 <= num/den <= 240.",
      )
    )
    return

  let n64 = int64(rate.num)
  let d64 = int64(rate.den)
  let g = gcdInt64(n64, d64)
  let rn = n64 div g
  let rd = d64 div g

  if rn < MinFps * rd or rn > MaxFps * rd:
    result.issues.add(
      makeIssue(
        code = "TIME002",
        message = "Frame rate " & formatRate(rate) & " (reduced " & $rn & "/" & $rd &
          ") is outside the supported interval [1, 240] fps.",
        hint = "Use a frame rate between 1 and 240 frames per second (for example 30/1 or 30000/1001).",
      )
    )
    return

  result.value = Rate(num: int32(rn), den: int32(rd))

proc tickAt*(frame: int64, rate: Rate): Report[Tick] =
  ## Converts a nonnegative frame index to the nearest tick at 48,000 ticks/s:
  ## floor((frame * 48000 * d + floor(n / 2)) / n) for reduced rate n/d.
  ## Exact halves round up; all intermediate products and additions are overflow-checked.
  let rateRep = reduceRate(rate)
  if hasErrorIssues(rateRep.issues):
    result.issues = rateRep.issues
    return

  let r = rateRep.value
  if frame < 0'i64:
    result.issues.add(
      makeIssue(
        code = "TIME002",
        message = "Frame " & $frame & " at rate " & formatRate(r) &
          " is negative; expected a nonnegative frame index in [0, frames].",
        hint = "Use a nonnegative frame index or adjust predecessor frame deltas.",
      )
    )
    return

  let n = int64(r.num)
  let d = int64(r.den)

  let p1 = checkedMulNonNeg(frame, TicksPerSecond)
  if not p1.ok:
    result.issues.add(
      makeIssue(
        code = "TIME002",
        message = "Integer overflow converting frame " & $frame & " at rate " &
          formatRate(r) & " (frame * 48000 exceeds int64 range).",
        hint = "Reduce the frame index or use a smaller rational rate representation.",
      )
    )
    return

  let p2 = checkedMulNonNeg(p1.val, d)
  if not p2.ok:
    result.issues.add(
      makeIssue(
        code = "TIME002",
        message = "Integer overflow converting frame " & $frame & " at rate " &
          formatRate(r) & " (frame * 48000 * den exceeds int64 range).",
        hint = "Reduce the frame index or rate denominator so intermediate tick products fit in int64.",
      )
    )
    return

  let halfN = n div 2'i64
  let numer = checkedAddNonNeg(p2.val, halfN)
  if not numer.ok:
    result.issues.add(
      makeIssue(
        code = "TIME002",
        message = "Integer overflow converting frame " & $frame & " at rate " &
          formatRate(r) & " (rounding numerator exceeds int64 range).",
        hint = "Reduce the frame index or rate denominator so tick rounding fits in int64.",
      )
    )
    return

  result.value = Tick(numer.val div n)

proc cmpFrameEventForCanon(a, b: FrameEvent): int =
  result = asciiCmp(string(a.id), string(b.id))
  if result != 0: return
  result = asciiCmp(a.source.path, b.source.path)
  if result != 0: return
  result = cmp(a.source.line, b.source.line)
  if result != 0: return
  result = cmp(a.source.column, b.source.column)
  if result != 0: return
  result = asciiCmp(string(a.after), string(b.after))
  if result != 0: return
  result = cmp(a.frames, b.frames)

proc normalize*(events: seq[FrameEvent], rate: Rate, frames: int32): Report[seq[Event]] =
  ## Resolves frame-based events into deterministic tick-delta Events per SPEC §§4.1 and 5.
  ## Validates rate, shot frame count, IDs, references, cycles, shot domain [0, frames],
  ## and overflow, converting absolute frames to rounded ticks before subtracting predecessor ticks.
  var issues: seq[Issue] = @[]

  let rateRep = reduceRate(rate)
  var rateValid = not hasErrorIssues(rateRep.issues)
  var reducedRate = rateRep.value
  if not rateValid:
    for iss in rateRep.issues:
      issues.add(iss)

  if frames <= 0'i32:
    issues.add(
      makeIssue(
        code = "TIME002",
        message = "Shot frame count " & $frames & " at rate " & formatRate(rate) &
          " is nonpositive; expected frames > 0 for interval [0, frames].",
        hint = "Set shot frames to a positive integer.",
      )
    )
  elif rateValid:
    let endTickRep = tickAt(int64(frames), reducedRate)
    if hasErrorIssues(endTickRep.issues):
      for iss in endTickRep.issues:
        issues.add(iss)

  # Canonicalize input order before validation so diagnostics are shuffle-invariant.
  var canon = events
  canon.sort(cmpFrameEventForCanon)

  var idToIdx = initTable[string, int](canon.len * 2 + 1)
  var hasIdErrors = false

  for i, ev in canon:
    let idStr = string(ev.id)
    if idStr.len == 0:
      hasIdErrors = true
      issues.add(
        makeIssue(
          code = "REF001",
          message = "Event at index " & $i & " has an empty ID; expected a non-empty unique event ID.",
          hint = "Assign a non-empty unique identifier to every event.",
          subject = ev.id,
          source = ev.source,
        )
      )
      continue

    if idToIdx.hasKey(idStr):
      hasIdErrors = true
      let firstIdx = idToIdx[idStr]
      let firstSpan = canon[firstIdx].source
      var locNote = ""
      if firstSpan.path.len > 0 or firstSpan.line > 0 or firstSpan.column > 0:
        locNote = " (first declared at " & firstSpan.path & ":" & $firstSpan.line & ":" & $firstSpan.column & ")"
      issues.add(
        makeIssue(
          code = "REF001",
          message = "Duplicate event ID '" & idStr & "' in event record" & locNote & ".",
          hint = "Rename or remove the duplicate event so each event ID is unique.",
          subject = ev.id,
          source = ev.source,
        )
      )
    else:
      idToIdx[idStr] = i

  if hasIdErrors:
    sortIssues(issues)
    result.issues = issues
    return

  let n = canon.len
  var predIdx = newSeq[int](n)
  var children = newSeq[seq[int]](n)
  var inDeg = newSeq[int](n)
  var hasMissingPred = newSeq[bool](n)
  var hasNegDelta = newSeq[bool](n)

  for i in 0 ..< n:
    predIdx[i] = -1
    let ev = canon[i]
    if ev.frames < 0'i64:
      hasNegDelta[i] = true
      issues.add(
        makeIssue(
          code = "TIME002",
          message = "Event '" & string(ev.id) & "' has negative frame delta " & $ev.frames &
            " at rate " & formatRate(if rateValid: reducedRate else: rate) &
            "; expected delta >= 0 within shot interval [0, " & $frames & "].",
          hint = "Use a nonnegative frame delta or reorder the event dependency.",
          subject = ev.id,
          source = ev.source,
        )
      )

    let afterStr = string(ev.after)
    if afterStr.len > 0:
      if not idToIdx.hasKey(afterStr):
        hasMissingPred[i] = true
        issues.add(
          makeIssue(
            code = "REF001",
            message = "Event '" & string(ev.id) & "' references missing predecessor '" & afterStr & "'.",
            hint = "Declare event '" & afterStr & "' or update '" & string(ev.id) & "'.after to an existing event ID or empty origin.",
            subject = ev.id,
            source = ev.source,
          )
        )
      else:
        let p = idToIdx[afterStr]
        predIdx[i] = p
        children[p].add(i)
        inDeg[i] = 1

  # Stable topological traversal (Kahn's algorithm with ASCII ID min-heap).
  var ready = initHeapQueue[ReadyItem]()
  for i in 0 ..< n:
    if inDeg[i] == 0:
      ready.push(ReadyItem(id: string(canon[i].id), idx: i))

  var topoOrder = newSeqOfCap[int](n)
  var visited = newSeq[bool](n)

  while ready.len > 0:
    let item = ready.pop()
    let u = item.idx
    visited[u] = true
    topoOrder.add(u)
    for child in children[u]:
      dec inDeg[child]
      if inDeg[child] == 0:
        ready.push(ReadyItem(id: string(canon[child].id), idx: child))

  # Detect cycles among unvisited nodes and emit concrete ordered predecessor paths.
  if topoOrder.len < n:
    var state = newSeq[int8](n) # 0 = unvisited, 1 = active walk, 2 = closed
    for i in 0 ..< n:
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
        # Canonicalize cycle start to the lexicographically smallest ASCII ID.
        var minPos = 0
        for k in 1 ..< cycleSlice.len:
          if asciiCmp(string(canon[cycleSlice[k]].id), string(canon[cycleSlice[minPos]].id)) < 0:
            minPos = k
        var pathParts = newSeqOfCap[string](cycleSlice.len + 1)
        for k in 0 ..< cycleSlice.len:
          let nodeIdx = cycleSlice[(minPos + k) mod cycleSlice.len]
          pathParts.add(string(canon[nodeIdx].id))
        let anchorIdx = cycleSlice[minPos]
        pathParts.add(string(canon[anchorIdx].id))
        let pathStr = pathParts.join(" -> ")
        issues.add(
          makeIssue(
            code = "TIME001",
            message = "Cycle in event dependencies along ordered predecessor path: " & pathStr & ".",
            hint = "Break the cycle by changing '" & string(canon[anchorIdx].id) &
              "'.after to an earlier acyclic event or empty origin.",
            subject = canon[anchorIdx].id,
            source = canon[anchorIdx].source,
          )
        )

      for nodeIdx in walk:
        state[nodeIdx] = 2'i8

  # Resolve absolute frames and enforce shot domain [0, frames] BEFORE tick conversion.
  var absFrame = newSeq[int64](n)
  var nodeFailed = newSeq[bool](n)
  let maxFrame = int64(frames)

  for u in topoOrder:
    let ev = canon[u]
    let p = predIdx[u]
    if hasMissingPred[u] or hasNegDelta[u]:
      nodeFailed[u] = true
      continue
    if p >= 0 and nodeFailed[p]:
      nodeFailed[u] = true
      continue

    if p < 0:
      absFrame[u] = ev.frames
    else:
      let sum = checkedAddNonNeg(absFrame[p], ev.frames)
      if not sum.ok:
        nodeFailed[u] = true
        issues.add(
          makeIssue(
            code = "TIME002",
            message = "Integer overflow resolving frame for event '" & string(ev.id) &
              "' (predecessor '" & string(canon[p].id) & "' frame " & $absFrame[p] &
              " + delta " & $ev.frames & ") at rate " &
              formatRate(if rateValid: reducedRate else: rate) &
              " in shot interval [0, " & $frames & "].",
            hint = "Reduce the event frame delta so the resolved frame stays within [0, " & $frames & "].",
            subject = ev.id,
            source = ev.source,
          )
        )
        continue
      absFrame[u] = sum.val

    if frames > 0'i32 and (absFrame[u] < 0'i64 or absFrame[u] > maxFrame):
      nodeFailed[u] = true
      issues.add(
        makeIssue(
          code = "TIME002",
          message = "Event '" & string(ev.id) & "' resolves to frame " & $absFrame[u] &
            " at rate " & formatRate(if rateValid: reducedRate else: rate) &
            ", outside shot interval [0, " & $frames & "].",
          hint = "Adjust '" & string(ev.id) & "' or its predecessors so the resolved frame lies in [0, " & $frames & "], or increase shot frames.",
          subject = ev.id,
          source = ev.source,
        )
      )

  if hasErrorIssues(issues):
    sortIssues(issues)
    result.issues = issues
    return

  # Convert absolute frames to nearest ticks and store Event.delta as absTick(ev) - absTick(pred).
  var absTick = newSeq[int64](n)
  var normalized = newSeqOfCap[Event](n)

  for u in topoOrder:
    let ev = canon[u]
    let tRep = tickAt(absFrame[u], reducedRate)
    if hasErrorIssues(tRep.issues):
      for iss in tRep.issues:
        issues.add(
          makeIssue(
            code = iss.code,
            message = "Event '" & string(ev.id) & "': " & iss.message,
            hint = iss.hint,
            subject = ev.id,
            source = ev.source,
            tick = iss.tick,
            stage = iss.stage,
            severity = iss.severity,
          )
        )
      continue

    let curTick = int64(tRep.value)
    absTick[u] = curTick
    let p = predIdx[u]
    let predTick = if p < 0: 0'i64 else: absTick[p]
    let deltaTick = curTick - predTick
    normalized.add(
      Event(
        id: ev.id,
        after: ev.after,
        delta: Tick(deltaTick),
        source: ev.source,
      )
    )

  if hasErrorIssues(issues):
    sortIssues(issues)
    result.issues = issues
    return

  result.value = normalized
