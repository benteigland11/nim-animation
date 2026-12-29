## Standalone unit & property test suite for Ticket T (src/clock/api.nim).
import std/[strutils, tables]
import ../../contracts/v1
import ../../src/clock/api as clock

# ---------------------------------------------------------------------------
# Independent 128-bit exact rational oracle (no shared code with src/clock)
# ---------------------------------------------------------------------------
type
  UInt128 = object
    hi, lo: uint64

proc u128From(x: uint64): UInt128 =
  UInt128(hi: 0'u64, lo: x)

proc u128Add(a, b: UInt128): UInt128 =
  let lo = a.lo + b.lo
  let carry = if lo < a.lo: 1'u64 else: 0'u64
  UInt128(hi: a.hi + b.hi + carry, lo: lo)

proc u128Mul64(a, b: uint64): UInt128 =
  let aLo = a and 0xFFFF_FFFF'u64
  let aHi = a shr 32
  let bLo = b and 0xFFFF_FFFF'u64
  let bHi = b shr 32

  let p0 = aLo * bLo
  let p1 = aLo * bHi
  let p2 = aHi * bLo
  let p3 = aHi * bHi

  let mid = (p0 shr 32) + (p1 and 0xFFFF_FFFF'u64) + (p2 and 0xFFFF_FFFF'u64)
  let lo = (p0 and 0xFFFF_FFFF'u64) or (mid shl 32)
  let hi = p3 + (p1 shr 32) + (p2 shr 32) + (mid shr 32)
  UInt128(hi: hi, lo: lo)

proc u128Mul(a: UInt128, b: uint64): UInt128 =
  let loProd = u128Mul64(a.lo, b)
  let hiProd = a.hi * b
  UInt128(hi: loProd.hi + hiProd, lo: loProd.lo)

proc u128DivMod(a: UInt128, d: uint64): tuple[q: UInt128, r: uint64] =
  doAssert d > 0'u64
  var qHi = 0'u64
  var qLo = 0'u64
  var rem = 0'u64
  for bit in countdown(127, 0):
    let inBit =
      if bit >= 64: (a.hi shr (bit - 64)) and 1'u64
      else: (a.lo shr bit) and 1'u64
    let remOverflow = (rem shr 63) != 0'u64
    rem = (rem shl 1) or inBit
    if remOverflow or rem >= d:
      rem = rem - d
      if bit >= 64:
        qHi = qHi or (1'u64 shl (bit - 64))
      else:
        qLo = qLo or (1'u64 shl bit)
  (UInt128(hi: qHi, lo: qLo), rem)

proc oracleTickAt(frame: int64, rate: Rate): int64 =
  ## Exact rational round-half-up: round(frame * 48000 * den / num)
  ## Implemented independently via 128-bit quotient/remainder comparison:
  ## 2 * rem >= num => q + 1, else q.
  doAssert frame >= 0'i64 and rate.num > 0'i32 and rate.den > 0'i32
  let num128 = u128Mul(u128Mul64(uint64(frame), 48000'u64), uint64(rate.den))
  let den = uint64(rate.num)
  let dm = u128DivMod(num128, den)
  # Compare 2 * r >= den without overflow using 128-bit addition r + r
  let twoR = u128Add(u128From(dm.r), u128From(dm.r))
  let roundUp = twoR.hi > 0'u64 or twoR.lo >= den
  var q = dm.q
  if roundUp:
    q = u128Add(q, u128From(1'u64))
  doAssert q.hi == 0'u64 and q.lo <= uint64(high(int64))
  int64(q.lo)

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
proc hasErrors(issues: seq[Issue]): bool =
  for iss in issues:
    if iss.severity == Severity.error:
      return true
  false

proc assertValidIssueSchema(iss: Issue) =
  doAssert iss.severity in {Severity.info, Severity.warning, Severity.error}
  doAssert iss.stage in ["read", "plan", "sample", "kernel", "layout", "render", "inspect", "export", "bake"]
  doAssert iss.code.len >= 4
  doAssert iss.message.len > 0
  doAssert iss.hint.len > 0
  doAssert int64(iss.tick) >= -1'i64
  doAssert iss.source.line >= 0'i32
  doAssert iss.source.column >= 0'i32

proc assertErrorCode(issues: seq[Issue], expectedCode: string): Issue =
  doAssert hasErrors(issues), "Expected error issues containing " & expectedCode
  for iss in issues:
    assertValidIssueSchema(iss)
    if iss.code == expectedCode and iss.severity == Severity.error:
      return iss
  doAssert false, "Did not find expected error code " & expectedCode & " in issues: " & $issues

proc makeSpan(path: string, line, col: int32): Span =
  Span(path: path, line: line, column: col)

proc fe(id, after: string, frames: int64, line: int32 = 1'i32, col: int32 = 1'i32, path: string = "test.json"): FrameEvent =
  FrameEvent(id: Id(id), after: Id(after), frames: frames, source: makeSpan(path, line, col))

proc eventsEqual(a, b: seq[Event]): bool =
  if a.len != b.len:
    return false
  for i in 0 ..< a.len:
    if string(a[i].id) != string(b[i].id): return false
    if string(a[i].after) != string(b[i].after): return false
    if int64(a[i].delta) != int64(b[i].delta): return false
    if a[i].source != b[i].source: return false
  true

proc issuesEqual(a, b: seq[Issue]): bool =
  if a.len != b.len:
    return false
  for i in 0 ..< a.len:
    if a[i].code != b[i].code: return false
    if a[i].message != b[i].message: return false
    if a[i].hint != b[i].hint: return false
    if a[i].stage != b[i].stage: return false
    if a[i].severity != b[i].severity: return false
    if string(a[i].subject) != string(b[i].subject): return false
    if a[i].source != b[i].source: return false
    if int64(a[i].tick) != int64(b[i].tick): return false
  true

proc resolveAbsoluteTicks(events: seq[Event]): Table[string, int64] =
  result = initTable[string, int64]()
  for ev in events:
    let base =
      if string(ev.after).len == 0: 0'i64
      else: result[string(ev.after)]
    result[string(ev.id)] = base + int64(ev.delta)

proc deterministicShuffle[T](items: seq[T], seed: uint64): seq[T] =
  result = items
  var s = seed
  for i in countdown(result.len - 1, 1):
    s = s * 6364136223846793005'u64 + 1442695040888963407'u64
    let j = int((s shr 33) mod uint64(i + 1))
    swap(result[i], result[j])

# ---------------------------------------------------------------------------
# Test 1: Rate reduction & bounds
# ---------------------------------------------------------------------------
proc testReduceRate() =
  doAssert clock.TicksPerSecond == 48000'i64

  # Valid reductions
  block:
    let r = clock.reduceRate(Rate(num: 60, den: 2))
    doAssert not hasErrors(r.issues)
    doAssert r.value.num == 30 and r.value.den == 1

  block:
    let r = clock.reduceRate(Rate(num: 90000, den: 3003))
    doAssert not hasErrors(r.issues)
    doAssert r.value.num == 30000 and r.value.den == 1001

  block:
    let r = clock.reduceRate(Rate(num: 1, den: 1))
    doAssert not hasErrors(r.issues)
    doAssert r.value.num == 1 and r.value.den == 1

  block:
    let r = clock.reduceRate(Rate(num: 240, den: 1))
    doAssert not hasErrors(r.issues)
    doAssert r.value.num == 240 and r.value.den == 1

  block:
    let r = clock.reduceRate(Rate(num: high(int32), den: high(int32)))
    doAssert not hasErrors(r.issues)
    doAssert r.value.num == 1 and r.value.den == 1

  block:
    let r = clock.reduceRate(Rate(num: 240000, den: 1001))
    doAssert not hasErrors(r.issues)
    doAssert r.value.num == 240000 and r.value.den == 1001

  # Invalid rates -> TIME002
  let badRates = @[
    Rate(num: 0, den: 1),
    Rate(num: -30, den: 1),
    Rate(num: 30, den: 0),
    Rate(num: 30, den: -1),
    Rate(num: -30, den: -1),
    Rate(num: low(int32), den: 1),
    Rate(num: 1, den: low(int32)),
    Rate(num: 1, den: 2),          # 0.5 fps < 1
    Rate(num: 999, den: 1000),     # 0.999 fps < 1
    Rate(num: 241, den: 1),        # 241 fps > 240
    Rate(num: 240001, den: 1000),  # 240.001 fps > 240
    Rate(num: high(int32), den: 1),
  ]
  for br in badRates:
    let r = clock.reduceRate(br)
    discard assertErrorCode(r.issues, "TIME002")

# ---------------------------------------------------------------------------
# Test 2: Exact tickAt checks & exact half-tick round-up cases
# ---------------------------------------------------------------------------
proc testTickAtExactAndHalfUp() =
  # Spec §5 explicit examples
  block:
    let r = clock.tickAt(44'i64, Rate(num: 30, den: 1))
    doAssert not hasErrors(r.issues)
    doAssert int64(r.value) == 70400'i64

  block:
    let r = clock.tickAt(30000'i64, Rate(num: 30000, den: 1001))
    doAssert not hasErrors(r.issues)
    doAssert int64(r.value) == 48048000'i64

  # Origin frame 0
  for rate in [Rate(num: 1, den: 1), Rate(num: 30, den: 1), Rate(num: 24000, den: 1001), Rate(num: 240, den: 1)]:
    let r = clock.tickAt(0'i64, rate)
    doAssert not hasErrors(r.issues)
    doAssert int64(r.value) == 0'i64

  # Unreduced equivalent rate
  block:
    let r = clock.tickAt(44'i64, Rate(num: 90, den: 3))
    doAssert not hasErrors(r.issues)
    doAssert int64(r.value) == 70400'i64

  # Exact half-tick cases: 256/3 fps => 1 frame = 48000 * 3 / 256 = 562.5 ticks
  block:
    let rate = Rate(num: 256, den: 3)
    doAssert int64(clock.tickAt(1'i64, rate).value) == 563'i64    # 562.5 -> 563 (round up)
    doAssert int64(clock.tickAt(2'i64, rate).value) == 1125'i64   # 1125.0 -> 1125
    doAssert int64(clock.tickAt(3'i64, rate).value) == 1688'i64   # 1687.5 -> 1688 (round up)
    doAssert int64(clock.tickAt(4'i64, rate).value) == 2250'i64   # 2250.0 -> 2250

  # Exact half-tick & quarter-tick cases: 512/5 fps => 1 frame = 468.75 ticks
  block:
    let rate = Rate(num: 512, den: 5)
    doAssert int64(clock.tickAt(1'i64, rate).value) == 469'i64    # 468.75 -> 469
    doAssert int64(clock.tickAt(2'i64, rate).value) == 938'i64    # 937.50 -> 938 (exact half up)
    doAssert int64(clock.tickAt(3'i64, rate).value) == 1406'i64   # 1406.25 -> 1406 (down)
    doAssert int64(clock.tickAt(4'i64, rate).value) == 1875'i64   # 1875.00 -> 1875

  # Odd denominator near-half cases: 7/1 fps => 48000/7 = 6857 + 1/7
  block:
    let rate = Rate(num: 7, den: 1)
    doAssert int64(clock.tickAt(3'i64, rate).value) == 20571'i64  # 20571 + 3/7 < 0.5 -> down
    doAssert int64(clock.tickAt(4'i64, rate).value) == 27429'i64  # 27428 + 4/7 > 0.5 -> up

# ---------------------------------------------------------------------------
# Test 3: Independent rational oracle over long fractional timelines
# ---------------------------------------------------------------------------
proc testRationalOracle() =
  let rates = @[
    Rate(num: 24000, den: 1001),
    Rate(num: 30000, den: 1001),
    Rate(num: 2997, den: 100),
    Rate(num: 60000, den: 1001),
    Rate(num: 256, den: 3),
    Rate(num: 23976, den: 1000),
    Rate(num: 1, den: 1),
    Rate(num: 240, den: 1),
  ]

  for rate in rates:
    var prevTick = -1'i64
    for f in 0'i64 .. 5000'i64:
      let rep = clock.tickAt(f, rate)
      doAssert not hasErrors(rep.issues)
      let got = int64(rep.value)
      let expected = oracleTickAt(f, rate)
      doAssert got == expected, "Mismatch at rate " & $rate & " frame " & $f & ": got " & $got & " expected " & $expected
      doAssert got >= prevTick, "Non-monotonic tick at frame " & $f
      prevTick = got

    for f in [10_000'i64, 24_000'i64, 30_000'i64, 60_000'i64, 100_000'i64, 1_000_000'i64]:
      let rep = clock.tickAt(f, rate)
      doAssert not hasErrors(rep.issues)
      let got = int64(rep.value)
      let expected = oracleTickAt(f, rate)
      doAssert got == expected, "Long-timeline mismatch at rate " & $rate & " frame " & $f

  # Also check normalize() on a 2000-event chain for each broadcast fractional rate
  for rate in [Rate(num: 24000, den: 1001), Rate(num: 30000, den: 1001), Rate(num: 2997, den: 100), Rate(num: 60000, den: 1001)]:
    var chain: seq[FrameEvent] = @[]
    chain.add(fe("e0000", "", 0, 1))
    var curFrame = 0'i64
    for i in 1 .. 2000:
      let step = int64((i mod 7) + 1)
      curFrame += step
      let id = "e" & align($i, 4, '0')
      let prevId = "e" & align($(i - 1), 4, '0')
      chain.add(fe(id, prevId, step, int32(i + 1)))
    let rep = clock.normalize(chain, rate, int32(curFrame))
    doAssert not hasErrors(rep.issues)
    doAssert rep.value.len == chain.len
    let absTicks = resolveAbsoluteTicks(rep.value)
    var expectedFrame = 0'i64
    for i in 0 .. 2000:
      if i > 0:
        expectedFrame += int64((i mod 7) + 1)
      let id = "e" & align($i, 4, '0')
      let expectedTick = oracleTickAt(expectedFrame, rate)
      doAssert absTicks[id] == expectedTick

# ---------------------------------------------------------------------------
# Test 4: Explicit rounding-divergence test (absolute vs summed single-frame)
# ---------------------------------------------------------------------------
proc testRoundingDivergence() =
  # Case A: 30000/1001 fps (1 frame = 1601.6 -> rounds to 1602)
  block:
    let rate = Rate(num: 30000, den: 1001)
    let singleFrameTick = int64(clock.tickAt(1'i64, rate).value)
    doAssert singleFrameTick == 1602'i64

    let steps = 100
    var events: seq[FrameEvent] = @[fe("f000", "", 0, 1)]
    for i in 1 .. steps:
      events.add(fe("f" & align($i, 3, '0'), "f" & align($(i - 1), 3, '0'), 1, int32(i + 1)))

    let norm = clock.normalize(events, rate, int32(steps))
    doAssert not hasErrors(norm.issues)

    var sumNormalizedDeltas = 0'i64
    for ev in norm.value:
      sumNormalizedDeltas += int64(ev.delta)

    let naiveSum = int64(steps) * singleFrameTick   # 100 * 1602 = 160200
    let exactAbs = int64(clock.tickAt(int64(steps), rate).value) # 160160
    doAssert exactAbs == 160160'i64
    doAssert naiveSum == 160200'i64
    doAssert exactAbs != naiveSum, "Rounding divergence did not trigger"
    doAssert sumNormalizedDeltas == exactAbs,
      "Normalized event deltas must telescope to absolute tick, not naive sum"
    # Verify individual step deltas alternate (1602 and 1601), proving no drift accumulation
    doAssert int64(norm.value[1].delta) == 1602'i64
    doAssert int64(norm.value[2].delta) == 1601'i64

  # Case B: Exact half-tick rate 256/3 fps (1 frame = 562.5 -> rounds up to 563)
  block:
    let rate = Rate(num: 256, den: 3)
    let singleFrameTick = int64(clock.tickAt(1'i64, rate).value)
    doAssert singleFrameTick == 563'i64

    let steps = 10
    var events: seq[FrameEvent] = @[fe("h00", "", 0, 1)]
    for i in 1 .. steps:
      events.add(fe("h" & align($i, 2, '0'), "h" & align($(i - 1), 2, '0'), 1, int32(i + 1)))

    let norm = clock.normalize(events, rate, int32(steps))
    doAssert not hasErrors(norm.issues)
    let absTicks = resolveAbsoluteTicks(norm.value)
    let naiveSum = int64(steps) * singleFrameTick # 5630
    let exactAbs = 5625'i64
    doAssert absTicks["h10"] == exactAbs
    doAssert absTicks["h10"] != naiveSum
    # Step deltas alternate 563, 562, 563, 562, ...
    for i in 1 .. steps:
      let expectedDelta = if (i mod 2) == 1: 563'i64 else: 562'i64
      doAssert int64(norm.value[i].delta) == expectedDelta

# ---------------------------------------------------------------------------
# Test 5: Canonical transfer shot & shuffled input order invariance
# ---------------------------------------------------------------------------
proc testTransferAndShuffleInvariance() =
  let transferEvents = @[
    fe("start", "", 0, 10, 5, "transfer.json"),
    fe("contact", "start", 36, 10, 21, "transfer.json"),
    fe("locked", "contact", 6, 10, 44, "transfer.json"),
    fe("lift", "locked", 2, 11, 5, "transfer.json"),
    fe("high", "lift", 30, 11, 25, "transfer.json"),
    fe("cross", "high", 10, 11, 44, "transfer.json"),
    fe("arrive", "cross", 60, 12, 5, "transfer.json"),
    fe("lower", "arrive", 10, 12, 27, "transfer.json"),
    fe("land", "lower", 30, 12, 48, "transfer.json"),
    fe("release", "land", 6, 13, 5, "transfer.json"),
    fe("clear", "release", 6, 13, 27, "transfer.json"),
    fe("park", "clear", 30, 13, 47, "transfer.json"),
  ]
  let rate = Rate(num: 30, den: 1)
  let base = clock.normalize(transferEvents, rate, 240'i32)
  doAssert not hasErrors(base.issues)
  doAssert base.value.len == 12
  let ticks = resolveAbsoluteTicks(base.value)
  doAssert ticks["start"] == 0'i64
  doAssert ticks["contact"] == 57600'i64
  doAssert ticks["locked"] == 67200'i64
  doAssert ticks["lift"] == 70400'i64
  doAssert ticks["high"] == 118400'i64
  doAssert ticks["park"] == 361600'i64
  # Preserve spans
  doAssert base.value[3].source == makeSpan("transfer.json", 11, 5)

  # Endpoint landing exactly at frames == 240 must be accepted
  block:
    var withEnd = transferEvents
    withEnd.add(fe("end_of_shot", "park", 14, 14, 1, "transfer.json")) # 226 + 14 = 240
    let rep = clock.normalize(withEnd, rate, 240'i32)
    doAssert not hasErrors(rep.issues)
    let t2 = resolveAbsoluteTicks(rep.value)
    doAssert t2["end_of_shot"] == 384000'i64

  # Unreduced equivalent rate produces identical normalized output
  block:
    let repUnreduced = clock.normalize(transferEvents, Rate(num: 60, den: 2), 240'i32)
    doAssert not hasErrors(repUnreduced.issues)
    doAssert eventsEqual(repUnreduced.value, base.value)

  # Empty event list with valid rate & positive frames -> empty ok
  block:
    let rep = clock.normalize(@[], rate, 240'i32)
    doAssert not hasErrors(rep.issues)
    doAssert rep.value.len == 0

  # Multi-root branching forest with ASCII tie-breaking ("A" < "a" < "b" < "m" < "z")
  let forest = @[
    fe("z", "", 5, 1),
    fe("b", "z", 3, 2),
    fe("a", "", 0, 3),
    fe("m", "a", 10, 4),
    fe("A", "", 2, 5),
    fe("c", "A", 4, 6),
    fe("d", "m", 1, 7),
  ]
  let canonRep = clock.normalize(forest, Rate(num: 30000, den: 1001), 100'i32)
  doAssert not hasErrors(canonRep.issues)
  # Expected Kahn ASCII order:
  # Ready {A, a, z} -> pop A -> push c -> Ready {a, c, z} -> pop a -> push m
  # -> Ready {c, m, z} -> pop c -> Ready {m, z} -> pop m -> push d
  # -> Ready {d, z} -> pop d -> Ready {z} -> pop z -> push b -> pop b
  let expectedOrder = @["A", "a", "c", "m", "d", "z", "b"]
  doAssert canonRep.value.len == expectedOrder.len
  for i, id in expectedOrder:
    doAssert string(canonRep.value[i].id) == id

  # Shuffle invariance across 32 permutations on both transfer and forest
  for seed in 1'u64 .. 32'u64:
    let permT = deterministicShuffle(transferEvents, seed)
    let repT = clock.normalize(permT, rate, 240'i32)
    doAssert not hasErrors(repT.issues)
    doAssert eventsEqual(repT.value, base.value)

    let permF = deterministicShuffle(forest, seed * 97'u64)
    let repF = clock.normalize(permF, Rate(num: 30000, den: 1001), 100'i32)
    doAssert not hasErrors(repF.issues)
    doAssert eventsEqual(repF.value, canonRep.value)

# ---------------------------------------------------------------------------
# Test 6: Negative tests (REF001, TIME001, TIME002, overflow)
# ---------------------------------------------------------------------------
proc testNegativeCases() =
  let rate30 = Rate(num: 30, den: 1)

  # 6.1 Duplicate IDs -> REF001 (shuffle-invariant)
  block:
    let dupA = @[
      fe("start", "", 0, 1, 1),
      fe("dup", "start", 10, 2, 5),
      fe("dup", "start", 12, 9, 3),
    ]
    let repA = clock.normalize(dupA, rate30, 240'i32)
    let iss = assertErrorCode(repA.issues, "REF001")
    doAssert string(iss.subject) == "dup"
    doAssert "dup" in iss.message
    doAssert repA.value.len == 0

    let dupB = deterministicShuffle(dupA, 13'u64)
    let repB = clock.normalize(dupB, rate30, 240'i32)
    doAssert issuesEqual(repA.issues, repB.issues)

  # 6.2 Empty event ID -> REF001
  block:
    let rep = clock.normalize(@[fe("", "", 0, 3, 2)], rate30, 240'i32)
    discard assertErrorCode(rep.issues, "REF001")
    doAssert rep.value.len == 0

  # 6.3 Missing predecessor -> REF001 (with downstream dependent suppressed from false cycle)
  block:
    let evs = @[
      fe("a", "ghost", 5, 4, 2),
      fe("b", "a", 5, 5, 2),
    ]
    let rep = clock.normalize(evs, rate30, 240'i32)
    let iss = assertErrorCode(rep.issues, "REF001")
    doAssert string(iss.subject) == "a"
    doAssert "ghost" in iss.message
    doAssert "a" in iss.message
    doAssert iss.source == makeSpan("test.json", 4, 2)
    # Must NOT emit a bogus TIME001 cycle for 'b'
    for x in rep.issues:
      doAssert x.code != "TIME001"
    doAssert rep.value.len == 0

  # 6.4 Cycles -> TIME001 with ordered predecessor path
  # Self-cycle: a -> a
  block:
    let rep = clock.normalize(@[fe("a", "a", 0, 7, 1)], rate30, 240'i32)
    let iss = assertErrorCode(rep.issues, "TIME001")
    doAssert string(iss.subject) == "a"
    doAssert "a -> a" in iss.message
    doAssert rep.value.len == 0

  # 2-cycle: a -> b -> a
  block:
    let rep = clock.normalize(@[
      fe("b", "a", 2, 2, 1),
      fe("a", "b", 3, 1, 1),
    ], rate30, 240'i32)
    let iss = assertErrorCode(rep.issues, "TIME001")
    doAssert string(iss.subject) == "a"
    doAssert "a -> b -> a" in iss.message

  # 3-cycle + lead-in tail: a.after=c, c.after=b, b.after=a, tail.after=c
  # Ordered predecessor path from canonical min ID 'a': a -> c -> b -> a (tail excluded!)
  block:
    let cyc = @[
      fe("tail", "c", 5, 10, 1),
      fe("c", "b", 2, 3, 1),
      fe("b", "a", 4, 2, 1),
      fe("a", "c", 1, 1, 1),
    ]
    let rep = clock.normalize(cyc, rate30, 240'i32)
    let iss = assertErrorCode(rep.issues, "TIME001")
    doAssert rep.issues.len == 1
    doAssert string(iss.subject) == "a"
    doAssert "a -> c -> b -> a" in iss.message
    doAssert "tail" notin iss.message
    doAssert iss.source == makeSpan("test.json", 1, 1)

    for seed in 1'u64 .. 16'u64:
      let repShuf = clock.normalize(deterministicShuffle(cyc, seed), rate30, 240'i32)
      doAssert issuesEqual(rep.issues, repShuf.issues)

  # Two disjoint cycles
  block:
    let twoCyc = @[
      fe("y", "x", 1, 4, 1),
      fe("x", "y", 1, 3, 1),
      fe("b", "a", 1, 2, 1),
      fe("a", "b", 1, 1, 1),
    ]
    let rep = clock.normalize(twoCyc, rate30, 240'i32)
    doAssert rep.issues.len == 2
    doAssert rep.issues[0].code == "TIME001" and string(rep.issues[0].subject) == "a"
    doAssert "a -> b -> a" in rep.issues[0].message
    doAssert rep.issues[1].code == "TIME001" and string(rep.issues[1].subject) == "x"
    doAssert "x -> y -> x" in rep.issues[1].message

  # 6.5 Negative frame delta (including low(int64)) -> TIME002
  block:
    let evs = @[
      fe("start", "", 0, 1, 1),
      fe("bad", "start", -3, 2, 4),
    ]
    let rep = clock.normalize(evs, rate30, 240'i32)
    let iss = assertErrorCode(rep.issues, "TIME002")
    doAssert string(iss.subject) == "bad"
    doAssert iss.source == makeSpan("test.json", 2, 4)
    doAssert rep.value.len == 0

  block:
    let rep = clock.normalize(@[fe("min_i64", "", low(int64), 2, 1)], rate30, 240'i32)
    let iss = assertErrorCode(rep.issues, "TIME002")
    doAssert string(iss.subject) == "min_i64"
    doAssert rep.value.len == 0

  # 6.6 Out-of-range frame (> frames, including high(int64) root) -> TIME002
  block:
    let evs = @[
      fe("start", "", 0, 1, 1),
      fe("mid", "start", 200, 2, 1),
      fe("too_late", "mid", 41, 3, 7), # 241 > 240
    ]
    let rep = clock.normalize(evs, rate30, 240'i32)
    let iss = assertErrorCode(rep.issues, "TIME002")
    doAssert string(iss.subject) == "too_late"
    doAssert "241" in iss.message
    doAssert iss.source == makeSpan("test.json", 3, 7)
    doAssert rep.value.len == 0

  block:
    let rep = clock.normalize(@[fe("huge", "", high(int64), 3, 1)], rate30, 240'i32)
    let iss = assertErrorCode(rep.issues, "TIME002")
    doAssert string(iss.subject) == "huge"
    doAssert rep.value.len == 0

  # 6.7 Nonpositive shot frames -> TIME002
  for badFrames in [0'i32, -1'i32, -240'i32]:
    let rep = clock.normalize(@[], rate30, badFrames)
    discard assertErrorCode(rep.issues, "TIME002")

  # 6.8 Bad rate in normalize -> TIME002
  block:
    let rep = clock.normalize(@[fe("start", "", 0)], Rate(num: 300, den: 1), 240'i32)
    discard assertErrorCode(rep.issues, "TIME002")
    doAssert rep.value.len == 0

  # 6.9 Overflow & negative frame tests in tickAt and normalize -> TIME002
  # Negative frame in tickAt
  block:
    discard assertErrorCode(clock.tickAt(-1'i64, rate30).issues, "TIME002")
    discard assertErrorCode(clock.tickAt(low(int64), rate30).issues, "TIME002")

  # Step 1 overflow: frame * 48000 > high(int64)
  block:
    let fOverflow1 = (high(int64) div 48000'i64) + 1'i64
    discard assertErrorCode(clock.tickAt(fOverflow1, Rate(num: 1, den: 1)).issues, "TIME002")
    discard assertErrorCode(clock.tickAt(high(int64), Rate(num: 240, den: 1)).issues, "TIME002")

  # Step 2 overflow: frame * 48000 fits, (frame * 48000) * den > high(int64)
  block:
    let fOverflow2 = 192_000_000_000'i64 # * 48000 = 9.216e15 (fits); * 1001 = 9.225e18 > high(int64)
    doAssert fOverflow2 <= high(int64) div 48000'i64
    let rep = clock.tickAt(fOverflow2, Rate(num: 30000, den: 1001))
    discard assertErrorCode(rep.issues, "TIME002")

  # Step 3 overflow: frame * 48000 * den fits, + floor(n/2) > high(int64)
  block:
    # Search for a valid reduced rate n/d (1 <= n/d <= 240) where
    # p2 = floor(high(int64) / (48000 * d)) * (48000 * d) fits, and p2 + (n div 2) > high(int64).
    var found = false
    for d in 8_900_000'i64 .. 8_947_848'i64:
      let step = 48000'i64 * d
      let rem = high(int64) mod step
      let n = 240'i64 * d - 1'i64 # odd, gcd(n, d) = 1 since n = 240*d - 1
      let halfN = n div 2'i64
      if rem < halfN and n <= int64(high(int32)):
        let f = high(int64) div step
        let p2 = f * step
        doAssert p2 <= high(int64)
        doAssert high(int64) - p2 < halfN
        let rep = clock.tickAt(f, Rate(num: int32(n), den: int32(d)))
        discard assertErrorCode(rep.issues, "TIME002")
        # Also check f - 1 succeeds!
        let repPrev = clock.tickAt(f - 1'i64, Rate(num: int32(n), den: int32(d)))
        doAssert not hasErrors(repPrev.issues)
        found = true
        break
    doAssert found, "Failed to construct step-3 addition overflow test case"

  # Frame addition overflow inside normalize (absFrame[pred] + ev.frames)
  block:
    let evs = @[
      fe("a", "", 10, 1, 1),
      fe("b", "a", high(int64) - 5'i64, 2, 1),
    ]
    let rep = clock.normalize(evs, rate30, 240'i32)
    let iss = assertErrorCode(rep.issues, "TIME002")
    doAssert string(iss.subject) == "b"
    doAssert rep.value.len == 0

  # Shot endpoint tick(frames) overflow inside normalize
  block:
    # frames = high(int32), rate = 2_147_483_647 / 100_000_000 (~21.47 fps, coprime)
    # int64(high(int32)) * 48000 * 100_000_000 overflows int64
    let rep = clock.normalize(@[fe("a", "", 0)], Rate(num: high(int32), den: 100_000_000'i32), high(int32))
    discard assertErrorCode(rep.issues, "TIME002")
    doAssert rep.value.len == 0

when isMainModule:
  testReduceRate()
  testTickAtExactAndHalfUp()
  testRationalOracle()
  testRoundingDivergence()
  testTransferAndShuffleInvariance()
  testNegativeCases()
  echo "PASS: clock suite (reduceRate, tickAt, rational oracle, rounding divergence, transfer+shuffle, REF001/TIME001/TIME002/overflow)"
