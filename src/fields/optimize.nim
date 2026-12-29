## DAG optimizer for Ticket G5-KERN (src/fields/optimize.nim):
## - Exact constant folding (matching float32 target semantics, no unsafe reordering)
## - Common Subexpression Elimination (CSE) preserving all merged source Spans
## - Dead-node pruning (compacting to reachable subgraph from the output root)

import std/[math, tables]
import ../../contracts/v1
import ../kernel/api as kernelApi
import ./types

type
  CseKey = object
    op: FieldOp
    a, b, c: int32
    kBits: uint32

func float32Bits(v: float32): uint32 {.inline.} =
  cast[uint32](v)

proc addMergedSpan(dst: var FieldInstr, sp: Span) =
  let clean = sanitizeFieldSpan(sp)
  if clean == dst.source:
    return
  if clean.path.len == 0 and clean.line == 0'i32 and clean.column == 0'i32:
    return
  for existing in dst.mergedSources:
    if existing == clean:
      return
  dst.mergedSources.add(clean)

proc mergeAllSpans(dst: var FieldInstr, src: FieldInstr) =
  addMergedSpan(dst, src.source)
  for s in src.mergedSources:
    addMergedSpan(dst, s)

func tryFoldConst(op: FieldOp, ops: seq[FieldInstr], a, b, c: int32): tuple[folded: bool, val: float32] =
  ## Folds operations whose operands are all finite literals and whose float32
  ## result is finite and well-defined in domain. Does not reorder arithmetic.
  case op
  of fAdd, fSub, fMul, fDiv, fMin, fMax:
    if ops[a].op != fLiteral or ops[b].op != fLiteral:
      return (false, 0.0'f32)
    let ka = ops[a].k
    let kb = ops[b].k
    var res: float32
    case op
    of fAdd: res = ka + kb
    of fSub: res = ka - kb
    of fMul: res = ka * kb
    of fDiv:
      if isZero32(kb): return (false, 0.0'f32)
      res = ka / kb
    of fMin: res = if ka <= kb: ka else: kb
    of fMax: res = if ka >= kb: ka else: kb
    else: return (false, 0.0'f32)
    if isFiniteField32(res):
      return (true, res)
    (false, 0.0'f32)

  of fSqrt, fSin, fCos, fAbs:
    if ops[a].op != fLiteral:
      return (false, 0.0'f32)
    let ka = ops[a].k
    var res: float32
    case op
    of fSqrt:
      if ka < 0.0'f32: return (false, 0.0'f32)
      res = sqrt(ka)
    of fSin: res = sin(ka)
    of fCos: res = cos(ka)
    of fAbs: res = abs(ka)
    else: return (false, 0.0'f32)
    if isFiniteField32(res):
      return (true, res)
    (false, 0.0'f32)

  of fSmoothMin, fSmoothMax, fClamp:
    if ops[a].op != fLiteral or ops[b].op != fLiteral or ops[c].op != fLiteral:
      return (false, 0.0'f32)
    let ka = ops[a].k
    let kb = ops[b].k
    let kc = ops[c].k
    var res: float32
    case op
    of fSmoothMin:
      if kc <= 0.0'f32: return (false, 0.0'f32)
      let u = 0.5'f32 + 0.5'f32 * (kb - ka) / kc
      let h = if u < 0.0'f32: 0.0'f32 elif u > 1.0'f32: 1.0'f32 else: u
      res = kb + h * (ka - kb) - kc * h * (1.0'f32 - h)
    of fSmoothMax:
      if kc <= 0.0'f32: return (false, 0.0'f32)
      let u = 0.5'f32 + 0.5'f32 * (ka - kb) / kc
      let h = if u < 0.0'f32: 0.0'f32 elif u > 1.0'f32: 1.0'f32 else: u
      res = kb + h * (ka - kb) + kc * h * (1.0'f32 - h)
    of fClamp:
      if kb > kc: return (false, 0.0'f32)
      res = if ka < kb: kb elif ka > kc: kc else: ka
    else: return (false, 0.0'f32)
    if isFiniteField32(res):
      return (true, res)
    (false, 0.0'f32)

  else:
    (false, 0.0'f32)

proc optimizeFieldWithStats*(g: FieldGraph): Report[tuple[graph: FieldGraph, stats: OptStats]] =
  ## Runs exact constant folding + CSE (preserving all merged source spans) +
  ## dead-node pruning on a validated FieldGraph.
  let valIssues = validateField(g)
  if kernelApi.hasErrors(valIssues):
    return Report[tuple[graph: FieldGraph, stats: OptStats]](issues: valIssues)

  var stats = OptStats(originalOps: g.ops.len)
  var newOps: seq[FieldInstr] = @[]
  var remap = newSeq[int32](g.ops.len)
  var cseTable = initTable[CseKey, int32]()

  for i, orig in g.ops:
    let ar = arity(orig.op)
    let na = if ar >= 1: remap[orig.a] else: -1'i32
    let nb = if ar >= 2: remap[orig.b] else: -1'i32
    let nc = if ar >= 3: remap[orig.c] else: -1'i32

    var candidate = FieldInstr(
      op: orig.op,
      a: na,
      b: nb,
      c: nc,
      k: orig.k,
      source: sanitizeFieldSpan(orig.source),
      mergedSources: orig.mergedSources
    )

    # 1. Exact constant folding (preserving source spans)
    if ar >= 1:
      let (folded, fval) = tryFoldConst(orig.op, newOps, na, nb, nc)
      if folded:
        inc stats.constFolds
        candidate = FieldInstr(
          op: fLiteral,
          a: -1'i32,
          b: -1'i32,
          c: -1'i32,
          k: fval,
          source: sanitizeFieldSpan(orig.source),
          mergedSources: orig.mergedSources
        )
        if ar >= 1: mergeAllSpans(candidate, newOps[na])
        if ar >= 2: mergeAllSpans(candidate, newOps[nb])
        if ar >= 3: mergeAllSpans(candidate, newOps[nc])

    # 2. Exact CSE (no commutative reordering that could change IEEE tie/NaN behavior)
    let key = CseKey(
      op: candidate.op,
      a: candidate.a,
      b: candidate.b,
      c: candidate.c,
      kBits: if candidate.op == fLiteral: float32Bits(candidate.k) else: 0'u32
    )
    if cseTable.hasKey(key):
      let existingIdx = cseTable[key]
      mergeAllSpans(newOps[existingIdx], candidate)
      remap[i] = existingIdx
      inc stats.cseMerges
    else:
      let idx = int32(newOps.len)
      newOps.add(candidate)
      cseTable[key] = idx
      remap[i] = idx

  # 3. Dead-node pruning (walk backwards from root output node)
  let rootIdx = remap[g.ops.len - 1]
  var live = newSeq[bool](newOps.len)
  live[rootIdx] = true
  for i in countdown(int(rootIdx), 0):
    if not live[i]:
      continue
    let ins = newOps[i]
    let ar = arity(ins.op)
    if ar >= 1: live[ins.a] = true
    if ar >= 2: live[ins.b] = true
    if ar >= 3: live[ins.c] = true

  var compactOps: seq[FieldInstr] = @[]
  var compactMap = newSeq[int32](newOps.len)
  for i in 0 ..< newOps.len:
    if not live[i]:
      inc stats.deadPruned
      compactMap[i] = -1'i32
      continue
    var ins = newOps[i]
    let ar = arity(ins.op)
    if ar >= 1: ins.a = compactMap[ins.a]
    if ar >= 2: ins.b = compactMap[ins.b]
    if ar >= 3: ins.c = compactMap[ins.c]
    compactMap[i] = int32(compactOps.len)
    compactOps.add(ins)

  stats.optimizedOps = compactOps.len
  let outGraph = FieldGraph(id: g.id, class: g.class, ops: compactOps)
  Report[tuple[graph: FieldGraph, stats: OptStats]](
    value: (outGraph, stats),
    issues: @[]
  )

proc optimizeField*(g: FieldGraph): Report[FieldGraph] =
  let rep = optimizeFieldWithStats(g)
  if kernelApi.hasErrors(rep.issues):
    return Report[FieldGraph](issues: rep.issues)
  Report[FieldGraph](value: rep.value.graph, issues: @[])
