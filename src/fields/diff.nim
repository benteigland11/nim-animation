## Three differentiation engines for Ticket G5-KERN & SPEC §7.2 Optimization Experiment:
## 1. Forward-mode AD over the DAG (`evalForward`, `evalForwardBatch`)
## 2. Simplified Symbolic Derivative shared DAG (`buildSymbolicGrad`, `evalSymbolic`, `evalSymbolicBatch`)
## 3. Central-difference baseline (`evalCentralDiff`, `evalCentralDiffBatch`)
## Plus value-only evaluator (`evalValue`) and exact liveness temporary-pressure analysis.

import std/[math, tables]
import ../../contracts/v1
import ../kernel/api as kernelApi
import ./types

const AxisNames = ["x", "y", "z", "t"]

func formatVec4(v: Vec4): string =
  "(" & $v[0] & ", " & $v[1] & ", " & $v[2] & ", " & $v[3] & ")"

func checkFiniteInput(id: Id, opsLen: int, lastSpan: Span, xyzt: Vec4): seq[Issue] =
  result = @[]
  for axis in 0 .. 3:
    if not isFiniteField32(xyzt[axis]):
      result.add(makeFieldIssue(
        "NUM001",
        "Non-finite input at sample " & formatVec4(xyzt) & " lane " & AxisNames[axis] &
        ": expected finite float32, observed " & $xyzt[axis] & ".",
        "Supply finite float32 (x, y, z, t) coordinates.",
        id,
        if opsLen > 0: lastSpan else: Span()
      ))

# ---------------------------------------------------------------------------
# Value-only primal evaluator
# ---------------------------------------------------------------------------

proc evalValueUnchecked(g: FieldGraph, xyzt: Vec4, vals: var seq[float32]): Report[float32] =
  let n = g.ops.len
  if vals.len < n:
    vals.setLen(n)

  for i in 0 ..< n:
    let ins = g.ops[i]
    case ins.op
    of fInputX: vals[i] = xyzt[0]
    of fInputY: vals[i] = xyzt[1]
    of fInputZ: vals[i] = xyzt[2]
    of fInputT: vals[i] = xyzt[3]
    of fLiteral: vals[i] = ins.k
    of fAdd: vals[i] = vals[ins.a] + vals[ins.b]
    of fSub: vals[i] = vals[ins.a] - vals[ins.b]
    of fMul: vals[i] = vals[ins.a] * vals[ins.b]
    of fDiv:
      let vb = vals[ins.b]
      if isZero32(vb):
        return Report[float32](issues: @[makeFieldIssue(
          "NUM001",
          "Division by zero at sample " & formatVec4(xyzt) & " node v" & $i & ".",
          "Guard divisors away from zero or adjust field domain.",
          g.id, ins.source
        )])
      vals[i] = vals[ins.a] / vb
    of fSqrt:
      let va = vals[ins.a]
      if va < 0.0'f32:
        return Report[float32](issues: @[makeFieldIssue(
          "NUM001",
          "Negative sqrt domain error (" & $va & ") at sample " & formatVec4(xyzt) & " node v" & $i & ".",
          "Ensure sqrt argument is non-negative.",
          g.id, ins.source
        )])
      vals[i] = sqrt(va)
    of fSin: vals[i] = sin(vals[ins.a])
    of fCos: vals[i] = cos(vals[ins.a])
    of fAbs: vals[i] = abs(vals[ins.a])
    of fMin:
      let va = vals[ins.a]
      let vb = vals[ins.b]
      vals[i] = if va <= vb: va else: vb
    of fMax:
      let va = vals[ins.a]
      let vb = vals[ins.b]
      vals[i] = if va >= vb: va else: vb
    of fSmoothMin:
      let va = vals[ins.a]
      let vb = vals[ins.b]
      let vk = vals[ins.c]
      if vk <= 0.0'f32:
        return Report[float32](issues: @[makeFieldIssue(
          "NUM001",
          "Non-positive smin smoothing radius k=" & $vk & " at sample " & formatVec4(xyzt) & " node v" & $i & ".",
          "Provide strictly positive smoothing radius k > 0.",
          g.id, ins.source
        )])
      let u = 0.5'f32 + 0.5'f32 * (vb - va) / vk
      let h = if u < 0.0'f32: 0.0'f32 elif u > 1.0'f32: 1.0'f32 else: u
      vals[i] = vb + h * (va - vb) - vk * h * (1.0'f32 - h)
    of fSmoothMax:
      let va = vals[ins.a]
      let vb = vals[ins.b]
      let vk = vals[ins.c]
      if vk <= 0.0'f32:
        return Report[float32](issues: @[makeFieldIssue(
          "NUM001",
          "Non-positive smax smoothing radius k=" & $vk & " at sample " & formatVec4(xyzt) & " node v" & $i & ".",
          "Provide strictly positive smoothing radius k > 0.",
          g.id, ins.source
        )])
      let u = 0.5'f32 + 0.5'f32 * (va - vb) / vk
      let h = if u < 0.0'f32: 0.0'f32 elif u > 1.0'f32: 1.0'f32 else: u
      vals[i] = vb + h * (va - vb) + vk * h * (1.0'f32 - h)
    of fClamp:
      let vx = vals[ins.a]
      let lo = vals[ins.b]
      let hi = vals[ins.c]
      if lo > hi:
        return Report[float32](issues: @[makeFieldIssue(
          "NUM001",
          "Invalid clamp bounds lo=" & $lo & " > hi=" & $hi & " at sample " & formatVec4(xyzt) & " node v" & $i & ".",
          "Ensure clamp satisfies lo <= hi.",
          g.id, ins.source
        )])
      vals[i] = if vx < lo: lo elif vx > hi: hi else: vx

  let res = vals[n - 1]
  if not isFiniteField32(res):
    var offender = n - 1
    for i in 0 ..< n:
      if not isFiniteField32(vals[i]):
        offender = i
        break
    return Report[float32](issues: @[makeFieldIssue(
      "NUM001",
      "Non-finite field value " & $vals[offender] & " at sample " & formatVec4(xyzt) & " node v" & $offender & ".",
      "Keep inputs and intermediate values in finite float32 range.",
      g.id, g.ops[offender].source
    )])
  Report[float32](value: res, issues: @[])

proc evalValue*(g: FieldGraph, xyzt: Vec4): Report[float32] =
  let valIssues = validateField(g)
  if kernelApi.hasErrors(valIssues):
    return Report[float32](issues: valIssues)
  let inIssues = checkFiniteInput(g.id, g.ops.len, g.ops[^1].source, xyzt)
  if kernelApi.hasErrors(inIssues):
    return Report[float32](issues: inIssues)
  var vals = newSeq[float32](g.ops.len)
  evalValueUnchecked(g, xyzt, vals)

# ---------------------------------------------------------------------------
# Engine 1: Forward-mode AD over the DAG
# ---------------------------------------------------------------------------

proc evalForwardUnchecked(g: FieldGraph, xyzt: Vec4, jets: var seq[FieldJet]): Report[FieldJet] =
  let n = g.ops.len
  if jets.len < n:
    jets.setLen(n)

  for i in 0 ..< n:
    let ins = g.ops[i]
    case ins.op
    of fInputX:
      jets[i] = FieldJet(value: xyzt[0], d: [1.0'f32, 0.0'f32, 0.0'f32, 0.0'f32], derivUndefined: false)
    of fInputY:
      jets[i] = FieldJet(value: xyzt[1], d: [0.0'f32, 1.0'f32, 0.0'f32, 0.0'f32], derivUndefined: false)
    of fInputZ:
      jets[i] = FieldJet(value: xyzt[2], d: [0.0'f32, 0.0'f32, 1.0'f32, 0.0'f32], derivUndefined: false)
    of fInputT:
      jets[i] = FieldJet(value: xyzt[3], d: [0.0'f32, 0.0'f32, 0.0'f32, 1.0'f32], derivUndefined: false)
    of fLiteral:
      jets[i] = FieldJet(value: ins.k, d: [0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32], derivUndefined: false)
    of fAdd:
      let ja = jets[ins.a]
      let jb = jets[ins.b]
      jets[i] = FieldJet(
        value: ja.value + jb.value,
        d: [ja.d[0] + jb.d[0], ja.d[1] + jb.d[1], ja.d[2] + jb.d[2], ja.d[3] + jb.d[3]],
        derivUndefined: ja.derivUndefined or jb.derivUndefined
      )
    of fSub:
      let ja = jets[ins.a]
      let jb = jets[ins.b]
      jets[i] = FieldJet(
        value: ja.value - jb.value,
        d: [ja.d[0] - jb.d[0], ja.d[1] - jb.d[1], ja.d[2] - jb.d[2], ja.d[3] - jb.d[3]],
        derivUndefined: ja.derivUndefined or jb.derivUndefined
      )
    of fMul:
      let ja = jets[ins.a]
      let jb = jets[ins.b]
      jets[i] = FieldJet(
        value: ja.value * jb.value,
        d: [
          jb.value * ja.d[0] + ja.value * jb.d[0],
          jb.value * ja.d[1] + ja.value * jb.d[1],
          jb.value * ja.d[2] + ja.value * jb.d[2],
          jb.value * ja.d[3] + ja.value * jb.d[3]
        ],
        derivUndefined: ja.derivUndefined or jb.derivUndefined
      )
    of fDiv:
      let ja = jets[ins.a]
      let jb = jets[ins.b]
      if isZero32(jb.value):
        return Report[FieldJet](issues: @[makeFieldIssue(
          "NUM001",
          "Division by zero at sample " & formatVec4(xyzt) & " node v" & $i & ".",
          "Guard divisors away from zero or adjust field domain.",
          g.id, ins.source
        )])
      let q = ja.value / jb.value
      jets[i] = FieldJet(
        value: q,
        d: [
          (ja.d[0] - q * jb.d[0]) / jb.value,
          (ja.d[1] - q * jb.d[1]) / jb.value,
          (ja.d[2] - q * jb.d[2]) / jb.value,
          (ja.d[3] - q * jb.d[3]) / jb.value
        ],
        derivUndefined: ja.derivUndefined or jb.derivUndefined
      )
    of fSqrt:
      let ja = jets[ins.a]
      if ja.value < 0.0'f32:
        return Report[FieldJet](issues: @[makeFieldIssue(
          "NUM001",
          "Negative sqrt domain error (" & $ja.value & ") at sample " & formatVec4(xyzt) & " node v" & $i & ".",
          "Ensure sqrt argument is non-negative.",
          g.id, ins.source
        )])
      if isZero32(ja.value):
        jets[i] = FieldJet(
          value: 0.0'f32,
          d: [0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32],
          derivUndefined: true
        )
      else:
        let s = sqrt(ja.value)
        let inv2s = 0.5'f32 / s
        jets[i] = FieldJet(
          value: s,
          d: [inv2s * ja.d[0], inv2s * ja.d[1], inv2s * ja.d[2], inv2s * ja.d[3]],
          derivUndefined: ja.derivUndefined
        )
    of fSin:
      let ja = jets[ins.a]
      let sv = sin(ja.value)
      let cv = cos(ja.value)
      jets[i] = FieldJet(
        value: sv,
        d: [cv * ja.d[0], cv * ja.d[1], cv * ja.d[2], cv * ja.d[3]],
        derivUndefined: ja.derivUndefined
      )
    of fCos:
      let ja = jets[ins.a]
      let cv = cos(ja.value)
      let nsv = -sin(ja.value)
      jets[i] = FieldJet(
        value: cv,
        d: [nsv * ja.d[0], nsv * ja.d[1], nsv * ja.d[2], nsv * ja.d[3]],
        derivUndefined: ja.derivUndefined
      )
    of fAbs:
      let ja = jets[ins.a]
      if ja.value > 0.0'f32:
        jets[i] = FieldJet(value: ja.value, d: ja.d, derivUndefined: ja.derivUndefined)
      elif ja.value < 0.0'f32:
        jets[i] = FieldJet(
          value: -ja.value,
          d: [-ja.d[0], -ja.d[1], -ja.d[2], -ja.d[3]],
          derivUndefined: ja.derivUndefined
        )
      else:
        # Deterministic tie winner (+1) with derivUndefined flagged
        jets[i] = FieldJet(value: 0.0'f32, d: ja.d, derivUndefined: true)
    of fMin:
      let ja = jets[ins.a]
      let jb = jets[ins.b]
      if ja.value < jb.value:
        jets[i] = ja
      elif jb.value < ja.value:
        jets[i] = jb
      else:
        # Deterministic CSG tie winner: a wins, derivative flagged undefined
        jets[i] = FieldJet(value: ja.value, d: ja.d, derivUndefined: true)
    of fMax:
      let ja = jets[ins.a]
      let jb = jets[ins.b]
      if ja.value > jb.value:
        jets[i] = ja
      elif jb.value > ja.value:
        jets[i] = jb
      else:
        # Deterministic CSG tie winner: a wins, derivative flagged undefined
        jets[i] = FieldJet(value: ja.value, d: ja.d, derivUndefined: true)
    of fSmoothMin:
      let ja = jets[ins.a]
      let jb = jets[ins.b]
      let jk = jets[ins.c]
      if jk.value <= 0.0'f32:
        return Report[FieldJet](issues: @[makeFieldIssue(
          "NUM001",
          "Non-positive smin smoothing radius k=" & $jk.value & " at sample " & formatVec4(xyzt) & " node v" & $i & ".",
          "Provide strictly positive smoothing radius k > 0.",
          g.id, ins.source
        )])
      let u = 0.5'f32 + 0.5'f32 * (jb.value - ja.value) / jk.value
      let h = if u < 0.0'f32: 0.0'f32 elif u > 1.0'f32: 1.0'f32 else: u
      let omh = 1.0'f32 - h
      let hOmh = h * omh
      let v = jb.value + h * (ja.value - jb.value) - jk.value * hOmh
      # Exact C1 envelope-theorem derivative: h*da + (1-h)*db - h*(1-h)*dk
      let undef =
        (if h > 0.0'f32: ja.derivUndefined else: false) or
        (if omh > 0.0'f32: jb.derivUndefined else: false) or
        (if hOmh > 0.0'f32: jk.derivUndefined else: false)
      jets[i] = FieldJet(
        value: v,
        d: [
          h * ja.d[0] + omh * jb.d[0] - hOmh * jk.d[0],
          h * ja.d[1] + omh * jb.d[1] - hOmh * jk.d[1],
          h * ja.d[2] + omh * jb.d[2] - hOmh * jk.d[2],
          h * ja.d[3] + omh * jb.d[3] - hOmh * jk.d[3]
        ],
        derivUndefined: undef
      )
    of fSmoothMax:
      let ja = jets[ins.a]
      let jb = jets[ins.b]
      let jk = jets[ins.c]
      if jk.value <= 0.0'f32:
        return Report[FieldJet](issues: @[makeFieldIssue(
          "NUM001",
          "Non-positive smax smoothing radius k=" & $jk.value & " at sample " & formatVec4(xyzt) & " node v" & $i & ".",
          "Provide strictly positive smoothing radius k > 0.",
          g.id, ins.source
        )])
      let u = 0.5'f32 + 0.5'f32 * (ja.value - jb.value) / jk.value
      let h = if u < 0.0'f32: 0.0'f32 elif u > 1.0'f32: 1.0'f32 else: u
      let omh = 1.0'f32 - h
      let hOmh = h * omh
      let v = jb.value + h * (ja.value - jb.value) + jk.value * hOmh
      let undef =
        (if h > 0.0'f32: ja.derivUndefined else: false) or
        (if omh > 0.0'f32: jb.derivUndefined else: false) or
        (if hOmh > 0.0'f32: jk.derivUndefined else: false)
      jets[i] = FieldJet(
        value: v,
        d: [
          h * ja.d[0] + omh * jb.d[0] + hOmh * jk.d[0],
          h * ja.d[1] + omh * jb.d[1] + hOmh * jk.d[1],
          h * ja.d[2] + omh * jb.d[2] + hOmh * jk.d[2],
          h * ja.d[3] + omh * jb.d[3] + hOmh * jk.d[3]
        ],
        derivUndefined: undef
      )
    of fClamp:
      let jx = jets[ins.a]
      let jlo = jets[ins.b]
      let jhi = jets[ins.c]
      if jlo.value > jhi.value:
        return Report[FieldJet](issues: @[makeFieldIssue(
          "NUM001",
          "Invalid clamp bounds lo=" & $jlo.value & " > hi=" & $jhi.value & " at sample " & formatVec4(xyzt) & " node v" & $i & ".",
          "Ensure clamp satisfies lo <= hi.",
          g.id, ins.source
        )])
      if jx.value < jlo.value:
        jets[i] = jlo
      elif jx.value > jhi.value:
        jets[i] = jhi
      elif jx.value == jlo.value or jx.value == jhi.value:
        jets[i] = FieldJet(value: jx.value, d: jx.d, derivUndefined: true)
      else:
        jets[i] = jx

  let res = jets[n - 1]
  if not isFiniteFieldJet(res):
    var offender = n - 1
    for i in 0 ..< n:
      if not isFiniteFieldJet(jets[i]):
        offender = i
        break
    return Report[FieldJet](issues: @[makeFieldIssue(
      "NUM001",
      "Non-finite field Jet at sample " & formatVec4(xyzt) & " node v" & $offender & ".",
      "Keep inputs and intermediate derivatives in finite float32 range.",
      g.id, g.ops[offender].source
    )])

  Report[FieldJet](value: res, issues: @[])

proc evalForward*(g: FieldGraph, xyzt: Vec4): Report[FieldJet] =
  let valIssues = validateField(g)
  if kernelApi.hasErrors(valIssues):
    return Report[FieldJet](issues: valIssues)
  let inIssues = checkFiniteInput(g.id, g.ops.len, g.ops[^1].source, xyzt)
  if kernelApi.hasErrors(inIssues):
    return Report[FieldJet](issues: inIssues)
  var jets = newSeq[FieldJet](g.ops.len)
  evalForwardUnchecked(g, xyzt, jets)

proc evalForwardBatch*(g: FieldGraph, inputs: openArray[Vec4]): Report[seq[FieldJet]] =
  let valIssues = validateField(g)
  if kernelApi.hasErrors(valIssues):
    return Report[seq[FieldJet]](issues: valIssues)
  var outJets = newSeq[FieldJet](inputs.len)
  if inputs.len == 0:
    return Report[seq[FieldJet]](value: outJets, issues: @[])
  var scratch = newSeq[FieldJet](g.ops.len)
  for idx, p in inputs:
    let inIssues = checkFiniteInput(g.id, g.ops.len, g.ops[^1].source, p)
    if kernelApi.hasErrors(inIssues):
      return Report[seq[FieldJet]](issues: inIssues)
    let r = evalForwardUnchecked(g, p, scratch)
    if kernelApi.hasErrors(r.issues):
      return Report[seq[FieldJet]](issues: r.issues)
    outJets[idx] = r.value
  Report[seq[FieldJet]](value: outJets, issues: @[])

# ---------------------------------------------------------------------------
# Engine 2: Simplified Symbolic Derivative Shared DAG (SPEC §7.2)
# ---------------------------------------------------------------------------

type
  SymKey = object
    op: SymOp
    a, b, c, d: int32
    kBits: uint32

  SymBuilder = object
    ops: seq[SymInstr]
    cse: Table[SymKey, int32]
    zeroIdx: int32
    oneIdx: int32
    negOneIdx: int32
    halfIdx: int32

func f32Bits(v: float32): uint32 {.inline.} =
  cast[uint32](v)

proc emitSym(sb: var SymBuilder, op: SymOp, a, b, c, d: int32, k: float32, sp: Span): int32 =
  let key = SymKey(op: op, a: a, b: b, c: c, d: d, kBits: if op == soLiteral: f32Bits(k) else: 0'u32)
  if sb.cse.hasKey(key):
    return sb.cse[key]
  let idx = int32(sb.ops.len)
  sb.ops.add(SymInstr(op: op, a: a, b: b, c: c, d: d, k: k, source: sanitizeFieldSpan(sp)))
  sb.cse[key] = idx
  idx

proc symLit(sb: var SymBuilder, v: float32, sp: Span = Span()): int32 =
  sb.emitSym(soLiteral, -1, -1, -1, -1, v, sp)

func isLitVal(sb: SymBuilder, idx: int32, target: float32): bool {.inline.} =
  sb.ops[idx].op == soLiteral and sb.ops[idx].k == target

func isLitZero(sb: SymBuilder, idx: int32): bool {.inline.} =
  sb.ops[idx].op == soLiteral and isZero32(sb.ops[idx].k)

proc symNeg(sb: var SymBuilder, a: int32, sp: Span): int32 =
  if sb.isLitZero(a): return sb.zeroIdx
  if sb.ops[a].op == soLiteral:
    return sb.symLit(-sb.ops[a].k, sp)
  if sb.ops[a].op == soNeg:
    return sb.ops[a].a
  sb.emitSym(soNeg, a, -1, -1, -1, 0.0'f32, sp)

proc symAdd(sb: var SymBuilder, a, b: int32, sp: Span): int32 =
  if sb.isLitZero(a): return b
  if sb.isLitZero(b): return a
  if sb.ops[a].op == soLiteral and sb.ops[b].op == soLiteral:
    let s = sb.ops[a].k + sb.ops[b].k
    if isFiniteField32(s): return sb.symLit(s, sp)
  sb.emitSym(soAdd, a, b, -1, -1, 0.0'f32, sp)

proc symSub(sb: var SymBuilder, a, b: int32, sp: Span): int32 =
  if sb.isLitZero(b): return a
  if a == b: return sb.zeroIdx
  if sb.isLitZero(a): return sb.symNeg(b, sp)
  if sb.ops[a].op == soLiteral and sb.ops[b].op == soLiteral:
    let s = sb.ops[a].k - sb.ops[b].k
    if isFiniteField32(s): return sb.symLit(s, sp)
  sb.emitSym(soSub, a, b, -1, -1, 0.0'f32, sp)

proc symMul(sb: var SymBuilder, a, b: int32, sp: Span): int32 =
  if sb.isLitZero(a) or sb.isLitZero(b): return sb.zeroIdx
  if sb.isLitVal(a, 1.0'f32): return b
  if sb.isLitVal(b, 1.0'f32): return a
  if sb.isLitVal(a, -1.0'f32): return sb.symNeg(b, sp)
  if sb.isLitVal(b, -1.0'f32): return sb.symNeg(a, sp)
  if sb.ops[a].op == soLiteral and sb.ops[b].op == soLiteral:
    let p = sb.ops[a].k * sb.ops[b].k
    if isFiniteField32(p): return sb.symLit(p, sp)
  sb.emitSym(soMul, a, b, -1, -1, 0.0'f32, sp)

proc symDiv(sb: var SymBuilder, a, b: int32, sp: Span): int32 =
  if sb.isLitZero(a) and sb.ops[b].op == soLiteral and not isZero32(sb.ops[b].k):
    return sb.zeroIdx
  if sb.isLitVal(b, 1.0'f32): return a
  if sb.isLitVal(b, -1.0'f32): return sb.symNeg(a, sp)
  if sb.ops[a].op == soLiteral and sb.ops[b].op == soLiteral and not isZero32(sb.ops[b].k):
    let q = sb.ops[a].k / sb.ops[b].k
    if isFiniteField32(q): return sb.symLit(q, sp)
  sb.emitSym(soDiv, a, b, -1, -1, 0.0'f32, sp)

proc symSelect(sb: var SymBuilder, op: SymOp, ca, cb, tVal, fVal: int32, sp: Span): int32 =
  if tVal == fVal:
    return tVal
  sb.emitSym(op, ca, cb, tVal, fVal, 0.0'f32, sp)

func symArity(op: SymOp): int {.inline.} =
  case op
  of soInputX, soInputY, soInputZ, soInputT, soLiteral: 0
  of soSqrt, soSin, soCos, soAbs, soNeg, soSqrtInvHalf: 1
  of soAdd, soSub, soMul, soDiv, soMin, soMax: 2
  of soSmoothMin, soSmoothMax, soClamp, soSmoothMinH, soSmoothMaxH: 3
  of soSelectLe, soSelectGe, soSelectLt, soSelectGt: 4

proc buildSymbolicGrad*(g: FieldGraph): Report[SymbolicGrad] =
  ## Builds a single shared simplified symbolic DAG computing primal value +
  ## all four partial derivatives (dx, dy, dz, dt) with algebraic simplification,
  ## CSE, and dead-node compaction.
  let valIssues = validateField(g)
  if kernelApi.hasErrors(valIssues):
    return Report[SymbolicGrad](issues: valIssues)

  var sb = SymBuilder(ops: @[], cse: initTable[SymKey, int32]())
  sb.zeroIdx = sb.symLit(0.0'f32)
  sb.oneIdx = sb.symLit(1.0'f32)
  sb.negOneIdx = sb.symLit(-1.0'f32)
  sb.halfIdx = sb.symLit(0.5'f32)

  let n = g.ops.len
  var pIdx = newSeq[int32](n)
  var dIdx = newSeq[array[4, int32]](n)
  var tieChecks: seq[tuple[op: FieldOp, a, b, c: int32]] = @[]

  for i, ins in g.ops:
    let sp = ins.source
    case ins.op
    of fInputX:
      pIdx[i] = sb.emitSym(soInputX, -1, -1, -1, -1, 0.0'f32, sp)
      dIdx[i] = [sb.oneIdx, sb.zeroIdx, sb.zeroIdx, sb.zeroIdx]
    of fInputY:
      pIdx[i] = sb.emitSym(soInputY, -1, -1, -1, -1, 0.0'f32, sp)
      dIdx[i] = [sb.zeroIdx, sb.oneIdx, sb.zeroIdx, sb.zeroIdx]
    of fInputZ:
      pIdx[i] = sb.emitSym(soInputZ, -1, -1, -1, -1, 0.0'f32, sp)
      dIdx[i] = [sb.zeroIdx, sb.zeroIdx, sb.oneIdx, sb.zeroIdx]
    of fInputT:
      pIdx[i] = sb.emitSym(soInputT, -1, -1, -1, -1, 0.0'f32, sp)
      dIdx[i] = [sb.zeroIdx, sb.zeroIdx, sb.zeroIdx, sb.oneIdx]
    of fLiteral:
      pIdx[i] = sb.symLit(ins.k, sp)
      dIdx[i] = [sb.zeroIdx, sb.zeroIdx, sb.zeroIdx, sb.zeroIdx]
    of fAdd:
      let pa = pIdx[ins.a]; let pb = pIdx[ins.b]
      pIdx[i] = sb.symAdd(pa, pb, sp)
      for ax in 0 .. 3:
        dIdx[i][ax] = sb.symAdd(dIdx[ins.a][ax], dIdx[ins.b][ax], sp)
    of fSub:
      let pa = pIdx[ins.a]; let pb = pIdx[ins.b]
      pIdx[i] = sb.symSub(pa, pb, sp)
      for ax in 0 .. 3:
        dIdx[i][ax] = sb.symSub(dIdx[ins.a][ax], dIdx[ins.b][ax], sp)
    of fMul:
      let pa = pIdx[ins.a]; let pb = pIdx[ins.b]
      pIdx[i] = sb.symMul(pa, pb, sp)
      for ax in 0 .. 3:
        let t1 = sb.symMul(pb, dIdx[ins.a][ax], sp)
        let t2 = sb.symMul(pa, dIdx[ins.b][ax], sp)
        dIdx[i][ax] = sb.symAdd(t1, t2, sp)
    of fDiv:
      let pa = pIdx[ins.a]; let pb = pIdx[ins.b]
      let q = sb.symDiv(pa, pb, sp)
      pIdx[i] = q
      for ax in 0 .. 3:
        let num = sb.symSub(dIdx[ins.a][ax], sb.symMul(q, dIdx[ins.b][ax], sp), sp)
        dIdx[i][ax] = sb.symDiv(num, pb, sp)
    of fSqrt:
      let pa = pIdx[ins.a]
      pIdx[i] = sb.emitSym(soSqrt, pa, -1, -1, -1, 0.0'f32, sp)
      tieChecks.add((fSqrt, pa, -1'i32, -1'i32))
      var anyNonZero = false
      for ax in 0 .. 3:
        if not sb.isLitZero(dIdx[ins.a][ax]): anyNonZero = true
      if anyNonZero:
        let invHalf = sb.emitSym(soSqrtInvHalf, pa, -1, -1, -1, 0.0'f32, sp)
        for ax in 0 .. 3:
          dIdx[i][ax] = sb.symMul(invHalf, dIdx[ins.a][ax], sp)
      else:
        dIdx[i] = [sb.zeroIdx, sb.zeroIdx, sb.zeroIdx, sb.zeroIdx]
    of fSin:
      let pa = pIdx[ins.a]
      pIdx[i] = sb.emitSym(soSin, pa, -1, -1, -1, 0.0'f32, sp)
      var anyNonZero = false
      for ax in 0 .. 3:
        if not sb.isLitZero(dIdx[ins.a][ax]): anyNonZero = true
      if anyNonZero:
        let cNode = sb.emitSym(soCos, pa, -1, -1, -1, 0.0'f32, sp)
        for ax in 0 .. 3:
          dIdx[i][ax] = sb.symMul(cNode, dIdx[ins.a][ax], sp)
      else:
        dIdx[i] = [sb.zeroIdx, sb.zeroIdx, sb.zeroIdx, sb.zeroIdx]
    of fCos:
      let pa = pIdx[ins.a]
      pIdx[i] = sb.emitSym(soCos, pa, -1, -1, -1, 0.0'f32, sp)
      var anyNonZero = false
      for ax in 0 .. 3:
        if not sb.isLitZero(dIdx[ins.a][ax]): anyNonZero = true
      if anyNonZero:
        let negS = sb.symNeg(sb.emitSym(soSin, pa, -1, -1, -1, 0.0'f32, sp), sp)
        for ax in 0 .. 3:
          dIdx[i][ax] = sb.symMul(negS, dIdx[ins.a][ax], sp)
      else:
        dIdx[i] = [sb.zeroIdx, sb.zeroIdx, sb.zeroIdx, sb.zeroIdx]
    of fAbs:
      let pa = pIdx[ins.a]
      pIdx[i] = sb.emitSym(soAbs, pa, -1, -1, -1, 0.0'f32, sp)
      tieChecks.add((fAbs, pa, -1'i32, -1'i32))
      for ax in 0 .. 3:
        let da = dIdx[ins.a][ax]
        let negDa = sb.symNeg(da, sp)
        dIdx[i][ax] = sb.symSelect(soSelectGe, pa, sb.zeroIdx, da, negDa, sp)
    of fMin:
      let pa = pIdx[ins.a]; let pb = pIdx[ins.b]
      pIdx[i] = sb.emitSym(soMin, pa, pb, -1, -1, 0.0'f32, sp)
      tieChecks.add((fMin, pa, pb, -1'i32))
      for ax in 0 .. 3:
        dIdx[i][ax] = sb.symSelect(soSelectLe, pa, pb, dIdx[ins.a][ax], dIdx[ins.b][ax], sp)
    of fMax:
      let pa = pIdx[ins.a]; let pb = pIdx[ins.b]
      pIdx[i] = sb.emitSym(soMax, pa, pb, -1, -1, 0.0'f32, sp)
      tieChecks.add((fMax, pa, pb, -1'i32))
      for ax in 0 .. 3:
        dIdx[i][ax] = sb.symSelect(soSelectGe, pa, pb, dIdx[ins.a][ax], dIdx[ins.b][ax], sp)
    of fSmoothMin:
      let pa = pIdx[ins.a]; let pb = pIdx[ins.b]; let pk = pIdx[ins.c]
      pIdx[i] = sb.emitSym(soSmoothMin, pa, pb, pk, -1, 0.0'f32, sp)
      let h = sb.emitSym(soSmoothMinH, pa, pb, pk, -1, 0.0'f32, sp)
      let omh = sb.symSub(sb.oneIdx, h, sp)
      var anyDk = false
      for ax in 0 .. 3:
        if not sb.isLitZero(dIdx[ins.c][ax]): anyDk = true
      let hOmh = if anyDk: sb.symMul(h, omh, sp) else: sb.zeroIdx
      for ax in 0 .. 3:
        let tA = sb.symMul(h, dIdx[ins.a][ax], sp)
        let tB = sb.symMul(omh, dIdx[ins.b][ax], sp)
        let ab = sb.symAdd(tA, tB, sp)
        if anyDk:
          dIdx[i][ax] = sb.symSub(ab, sb.symMul(hOmh, dIdx[ins.c][ax], sp), sp)
        else:
          dIdx[i][ax] = ab
    of fSmoothMax:
      let pa = pIdx[ins.a]; let pb = pIdx[ins.b]; let pk = pIdx[ins.c]
      pIdx[i] = sb.emitSym(soSmoothMax, pa, pb, pk, -1, 0.0'f32, sp)
      let h = sb.emitSym(soSmoothMaxH, pa, pb, pk, -1, 0.0'f32, sp)
      let omh = sb.symSub(sb.oneIdx, h, sp)
      var anyDk = false
      for ax in 0 .. 3:
        if not sb.isLitZero(dIdx[ins.c][ax]): anyDk = true
      let hOmh = if anyDk: sb.symMul(h, omh, sp) else: sb.zeroIdx
      for ax in 0 .. 3:
        let tA = sb.symMul(h, dIdx[ins.a][ax], sp)
        let tB = sb.symMul(omh, dIdx[ins.b][ax], sp)
        let ab = sb.symAdd(tA, tB, sp)
        if anyDk:
          dIdx[i][ax] = sb.symAdd(ab, sb.symMul(hOmh, dIdx[ins.c][ax], sp), sp)
        else:
          dIdx[i][ax] = ab
    of fClamp:
      let px = pIdx[ins.a]; let plo = pIdx[ins.b]; let phi = pIdx[ins.c]
      pIdx[i] = sb.emitSym(soClamp, px, plo, phi, -1, 0.0'f32, sp)
      tieChecks.add((fClamp, px, plo, phi))
      for ax in 0 .. 3:
        let hiSel = sb.symSelect(soSelectGt, px, phi, dIdx[ins.c][ax], dIdx[ins.a][ax], sp)
        dIdx[i][ax] = sb.symSelect(soSelectLt, px, plo, dIdx[ins.b][ax], hiSel, sp)

  # Compact dead nodes (keep only nodes reachable from primal root, 4 partials, and tie checks)
  let rawValIdx = pIdx[n - 1]
  let rawGradIdx = dIdx[n - 1]
  var live = newSeq[bool](sb.ops.len)
  live[rawValIdx] = true
  for ax in 0 .. 3:
    live[rawGradIdx[ax]] = true
  for tc in tieChecks:
    if tc.a >= 0: live[tc.a] = true
    if tc.b >= 0: live[tc.b] = true
    if tc.c >= 0: live[tc.c] = true

  for i in countdown(sb.ops.len - 1, 0):
    if not live[i]:
      continue
    let ins = sb.ops[i]
    let ar = symArity(ins.op)
    if ar >= 1: live[ins.a] = true
    if ar >= 2: live[ins.b] = true
    if ar >= 3: live[ins.c] = true
    if ar >= 4: live[ins.d] = true

  var compactOps: seq[SymInstr] = @[]
  var cmap = newSeq[int32](sb.ops.len)
  for i in 0 ..< sb.ops.len:
    if not live[i]:
      cmap[i] = -1'i32
      continue
    var ins = sb.ops[i]
    let ar = symArity(ins.op)
    if ar >= 1: ins.a = cmap[ins.a]
    if ar >= 2: ins.b = cmap[ins.b]
    if ar >= 3: ins.c = cmap[ins.c]
    if ar >= 4: ins.d = cmap[ins.d]
    cmap[i] = int32(compactOps.len)
    compactOps.add(ins)

  var mappedTies: seq[tuple[op: FieldOp, a, b, c: int32]] = @[]
  for tc in tieChecks:
    mappedTies.add((
      tc.op,
      if tc.a >= 0: cmap[tc.a] else: -1'i32,
      if tc.b >= 0: cmap[tc.b] else: -1'i32,
      if tc.c >= 0: cmap[tc.c] else: -1'i32
    ))

  let sg = SymbolicGrad(
    id: g.id,
    class: g.class,
    ops: compactOps,
    valIdx: cmap[rawValIdx],
    gradIdx: [cmap[rawGradIdx[0]], cmap[rawGradIdx[1]], cmap[rawGradIdx[2]], cmap[rawGradIdx[3]]],
    tieCheckNodes: mappedTies
  )
  Report[SymbolicGrad](value: sg, issues: @[])

proc evalSymbolicUnchecked(sg: SymbolicGrad, xyzt: Vec4, vals: var seq[float32]): Report[FieldJet] =
  let n = sg.ops.len
  if vals.len < n:
    vals.setLen(n)

  for i in 0 ..< n:
    let ins = sg.ops[i]
    case ins.op
    of soInputX: vals[i] = xyzt[0]
    of soInputY: vals[i] = xyzt[1]
    of soInputZ: vals[i] = xyzt[2]
    of soInputT: vals[i] = xyzt[3]
    of soLiteral: vals[i] = ins.k
    of soAdd: vals[i] = vals[ins.a] + vals[ins.b]
    of soSub: vals[i] = vals[ins.a] - vals[ins.b]
    of soMul: vals[i] = vals[ins.a] * vals[ins.b]
    of soDiv:
      let vb = vals[ins.b]
      if isZero32(vb):
        return Report[FieldJet](issues: @[makeFieldIssue(
          "NUM001",
          "Division by zero in symbolic DAG at sample " & formatVec4(xyzt) & " node s" & $i & ".",
          "Guard divisors away from zero.",
          sg.id, ins.source
        )])
      vals[i] = vals[ins.a] / vb
    of soSqrt:
      let va = vals[ins.a]
      if va < 0.0'f32:
        return Report[FieldJet](issues: @[makeFieldIssue(
          "NUM001",
          "Negative sqrt domain error in symbolic DAG (" & $va & ") at sample " & formatVec4(xyzt) & ".",
          "Ensure sqrt input is non-negative.",
          sg.id, ins.source
        )])
      vals[i] = sqrt(va)
    of soSin: vals[i] = sin(vals[ins.a])
    of soCos: vals[i] = cos(vals[ins.a])
    of soAbs: vals[i] = abs(vals[ins.a])
    of soMin:
      let va = vals[ins.a]; let vb = vals[ins.b]
      vals[i] = if va <= vb: va else: vb
    of soMax:
      let va = vals[ins.a]; let vb = vals[ins.b]
      vals[i] = if va >= vb: va else: vb
    of soSmoothMin:
      let va = vals[ins.a]; let vb = vals[ins.b]; let vk = vals[ins.c]
      if vk <= 0.0'f32:
        return Report[FieldJet](issues: @[makeFieldIssue(
          "NUM001",
          "Non-positive smin k=" & $vk & " in symbolic DAG.",
          "Provide k > 0.",
          sg.id, ins.source
        )])
      let u = 0.5'f32 + 0.5'f32 * (vb - va) / vk
      let h = if u < 0.0'f32: 0.0'f32 elif u > 1.0'f32: 1.0'f32 else: u
      vals[i] = vb + h * (va - vb) - vk * h * (1.0'f32 - h)
    of soSmoothMax:
      let va = vals[ins.a]; let vb = vals[ins.b]; let vk = vals[ins.c]
      if vk <= 0.0'f32:
        return Report[FieldJet](issues: @[makeFieldIssue(
          "NUM001",
          "Non-positive smax k=" & $vk & " in symbolic DAG.",
          "Provide k > 0.",
          sg.id, ins.source
        )])
      let u = 0.5'f32 + 0.5'f32 * (va - vb) / vk
      let h = if u < 0.0'f32: 0.0'f32 elif u > 1.0'f32: 1.0'f32 else: u
      vals[i] = vb + h * (va - vb) + vk * h * (1.0'f32 - h)
    of soClamp:
      let vx = vals[ins.a]; let lo = vals[ins.b]; let hi = vals[ins.c]
      if lo > hi:
        return Report[FieldJet](issues: @[makeFieldIssue(
          "NUM001",
          "Invalid clamp lo=" & $lo & " > hi=" & $hi & " in symbolic DAG.",
          "Ensure lo <= hi.",
          sg.id, ins.source
        )])
      vals[i] = if vx < lo: lo elif vx > hi: hi else: vx
    of soNeg:
      vals[i] = -vals[ins.a]
    of soSelectLe:
      vals[i] = if vals[ins.a] <= vals[ins.b]: vals[ins.c] else: vals[ins.d]
    of soSelectGe:
      vals[i] = if vals[ins.a] >= vals[ins.b]: vals[ins.c] else: vals[ins.d]
    of soSelectLt:
      vals[i] = if vals[ins.a] < vals[ins.b]: vals[ins.c] else: vals[ins.d]
    of soSelectGt:
      vals[i] = if vals[ins.a] > vals[ins.b]: vals[ins.c] else: vals[ins.d]
    of soSqrtInvHalf:
      let va = vals[ins.a]
      if va < 0.0'f32:
        return Report[FieldJet](issues: @[makeFieldIssue(
          "NUM001",
          "Negative sqrt domain error in symbolic derivative.",
          "Ensure sqrt input is non-negative.",
          sg.id, ins.source
        )])
      vals[i] = if va > 0.0'f32: 0.5'f32 / sqrt(va) else: 0.0'f32
    of soSmoothMinH:
      let va = vals[ins.a]; let vb = vals[ins.b]; let vk = vals[ins.c]
      if vk <= 0.0'f32:
        return Report[FieldJet](issues: @[makeFieldIssue(
          "NUM001",
          "Non-positive smin k=" & $vk & " in symbolic derivative.",
          "Provide k > 0.",
          sg.id, ins.source
        )])
      let u = 0.5'f32 + 0.5'f32 * (vb - va) / vk
      vals[i] = if u < 0.0'f32: 0.0'f32 elif u > 1.0'f32: 1.0'f32 else: u
    of soSmoothMaxH:
      let va = vals[ins.a]; let vb = vals[ins.b]; let vk = vals[ins.c]
      if vk <= 0.0'f32:
        return Report[FieldJet](issues: @[makeFieldIssue(
          "NUM001",
          "Non-positive smax k=" & $vk & " in symbolic derivative.",
          "Provide k > 0.",
          sg.id, ins.source
        )])
      let u = 0.5'f32 + 0.5'f32 * (va - vb) / vk
      vals[i] = if u < 0.0'f32: 0.0'f32 elif u > 1.0'f32: 1.0'f32 else: u

  var undef = false
  for tc in sg.tieCheckNodes:
    case tc.op
    of fSqrt, fAbs:
      if isZero32(vals[tc.a]): undef = true
    of fMin, fMax:
      if vals[tc.a] == vals[tc.b]: undef = true
    of fClamp:
      if vals[tc.a] == vals[tc.b] or vals[tc.a] == vals[tc.c]: undef = true
    else: discard

  let res = FieldJet(
    value: vals[sg.valIdx],
    d: [vals[sg.gradIdx[0]], vals[sg.gradIdx[1]], vals[sg.gradIdx[2]], vals[sg.gradIdx[3]]],
    derivUndefined: undef
  )
  if not isFiniteFieldJet(res):
    return Report[FieldJet](issues: @[makeFieldIssue(
      "NUM001",
      "Non-finite symbolic DAG output at sample " & formatVec4(xyzt) & ".",
      "Keep inputs and intermediate derivatives finite.",
      sg.id, if sg.ops.len > 0: sg.ops[sg.valIdx].source else: Span()
    )])
  Report[FieldJet](value: res, issues: @[])

proc evalSymbolic*(sg: SymbolicGrad, xyzt: Vec4): Report[FieldJet] =
  if sg.ops.len == 0:
    return Report[FieldJet](issues: @[makeFieldIssue(
      "KERN002", "Empty SymbolicGrad DAG.", "Build SymbolicGrad from a valid FieldGraph.", sg.id, Span()
    )])
  let inIssues = checkFiniteInput(sg.id, sg.ops.len, sg.ops[sg.valIdx].source, xyzt)
  if kernelApi.hasErrors(inIssues):
    return Report[FieldJet](issues: inIssues)
  var vals = newSeq[float32](sg.ops.len)
  evalSymbolicUnchecked(sg, xyzt, vals)

proc evalSymbolicBatch*(sg: SymbolicGrad, inputs: openArray[Vec4]): Report[seq[FieldJet]] =
  if sg.ops.len == 0:
    return Report[seq[FieldJet]](issues: @[makeFieldIssue(
      "KERN002", "Empty SymbolicGrad DAG.", "Build SymbolicGrad from a valid FieldGraph.", sg.id, Span()
    )])
  var outJets = newSeq[FieldJet](inputs.len)
  if inputs.len == 0:
    return Report[seq[FieldJet]](value: outJets, issues: @[])
  var scratch = newSeq[float32](sg.ops.len)
  for idx, p in inputs:
    let inIssues = checkFiniteInput(sg.id, sg.ops.len, sg.ops[sg.valIdx].source, p)
    if kernelApi.hasErrors(inIssues):
      return Report[seq[FieldJet]](issues: inIssues)
    let r = evalSymbolicUnchecked(sg, p, scratch)
    if kernelApi.hasErrors(r.issues):
      return Report[seq[FieldJet]](issues: r.issues)
    outJets[idx] = r.value
  Report[seq[FieldJet]](value: outJets, issues: @[])

# ---------------------------------------------------------------------------
# Engine 3: Central-difference baseline (SPEC §7.2)
# ---------------------------------------------------------------------------

proc evalCentralDiffUnchecked(g: FieldGraph, xyzt: Vec4, eps: float32,
                              vals: var seq[float32]): Report[FieldJet] =
  let center = evalValueUnchecked(g, xyzt, vals)
  if kernelApi.hasErrors(center.issues):
    return Report[FieldJet](issues: center.issues)

  var grad: Vec4
  let inv2Eps = 1.0 / (2.0 * float64(eps))
  for ax in 0 .. 3:
    var pPlus = xyzt
    var pMinus = xyzt
    pPlus[ax] += eps
    pMinus[ax] -= eps
    let vp = evalValueUnchecked(g, pPlus, vals)
    if kernelApi.hasErrors(vp.issues):
      return Report[FieldJet](issues: vp.issues)
    let vm = evalValueUnchecked(g, pMinus, vals)
    if kernelApi.hasErrors(vm.issues):
      return Report[FieldJet](issues: vm.issues)
    grad[ax] = float32((float64(vp.value) - float64(vm.value)) * inv2Eps)

  let res = FieldJet(value: center.value, d: grad, derivUndefined: false)
  if not isFiniteFieldJet(res):
    return Report[FieldJet](issues: @[makeFieldIssue(
      "NUM001",
      "Non-finite central-difference output at sample " & formatVec4(xyzt) & ".",
      "Check eps and field domain.",
      g.id, g.ops[^1].source
    )])
  Report[FieldJet](value: res, issues: @[])

proc evalCentralDiff*(g: FieldGraph, xyzt: Vec4, eps: float32 = 1e-4'f32): Report[FieldJet] =
  let valIssues = validateField(g)
  if kernelApi.hasErrors(valIssues):
    return Report[FieldJet](issues: valIssues)
  if not isFiniteField32(eps) or eps <= 0.0'f32:
    return Report[FieldJet](issues: @[makeFieldIssue(
      "MATH001",
      "Invalid central-difference step eps=" & $eps & "; expected finite positive float32.",
      "Use positive eps (default 1e-4'f32).",
      g.id, g.ops[^1].source
    )])
  let inIssues = checkFiniteInput(g.id, g.ops.len, g.ops[^1].source, xyzt)
  if kernelApi.hasErrors(inIssues):
    return Report[FieldJet](issues: inIssues)
  var vals = newSeq[float32](g.ops.len)
  evalCentralDiffUnchecked(g, xyzt, eps, vals)

proc evalCentralDiffBatch*(g: FieldGraph, inputs: openArray[Vec4],
                           eps: float32 = 1e-4'f32): Report[seq[FieldJet]] =
  let valIssues = validateField(g)
  if kernelApi.hasErrors(valIssues):
    return Report[seq[FieldJet]](issues: valIssues)
  if not isFiniteField32(eps) or eps <= 0.0'f32:
    return Report[seq[FieldJet]](issues: @[makeFieldIssue(
      "MATH001", "Invalid central-difference step eps=" & $eps & ".", "Use positive eps.", g.id, g.ops[^1].source
    )])
  var outJets = newSeq[FieldJet](inputs.len)
  if inputs.len == 0:
    return Report[seq[FieldJet]](value: outJets, issues: @[])
  var scratch = newSeq[float32](g.ops.len)
  for idx, p in inputs:
    let inIssues = checkFiniteInput(g.id, g.ops.len, g.ops[^1].source, p)
    if kernelApi.hasErrors(inIssues):
      return Report[seq[FieldJet]](issues: inIssues)
    let r = evalCentralDiffUnchecked(g, p, eps, scratch)
    if kernelApi.hasErrors(r.issues):
      return Report[seq[FieldJet]](issues: r.issues)
    outJets[idx] = r.value
  Report[seq[FieldJet]](value: outJets, issues: @[])

# ---------------------------------------------------------------------------
# Liveness temporary pressure analysis (peak live float32 scalar slots)
# ---------------------------------------------------------------------------

proc computeFieldTempPressure*(g: FieldGraph, scalarsPerNode: int): int =
  ## Exact peak live float32 scalar slots across topological evaluation of `g`.
  let n = g.ops.len
  if n == 0: return 0
  var lastUse = newSeq[int](n)
  for i in 0 ..< n: lastUse[i] = i
  for i, ins in g.ops:
    let ar = arity(ins.op)
    if ar >= 1: lastUse[ins.a] = max(lastUse[ins.a], i)
    if ar >= 2: lastUse[ins.b] = max(lastUse[ins.b], i)
    if ar >= 3: lastUse[ins.c] = max(lastUse[ins.c], i)
  lastUse[n - 1] = n # root stays live until store

  var liveCount = 0
  var peak = 0
  var deaths = newSeq[int](n + 1)
  for i in 0 ..< n:
    inc deaths[lastUse[i]]
  for i in 0 ..< n:
    inc liveCount
    if liveCount > peak: peak = liveCount
    liveCount -= deaths[i]
  peak * scalarsPerNode

proc computeSymbolicTempPressure*(sg: SymbolicGrad): int =
  ## Exact peak live float32 scalar slots across topological evaluation of `sg`.
  let n = sg.ops.len
  if n == 0: return 0
  var lastUse = newSeq[int](n)
  for i in 0 ..< n: lastUse[i] = i
  for i, ins in sg.ops:
    let ar = symArity(ins.op)
    if ar >= 1: lastUse[ins.a] = max(lastUse[ins.a], i)
    if ar >= 2: lastUse[ins.b] = max(lastUse[ins.b], i)
    if ar >= 3: lastUse[ins.c] = max(lastUse[ins.c], i)
    if ar >= 4: lastUse[ins.d] = max(lastUse[ins.d], i)
  lastUse[sg.valIdx] = n
  for ax in 0 .. 3:
    lastUse[sg.gradIdx[ax]] = n

  var liveCount = 0
  var peak = 0
  var deaths = newSeq[int](n + 1)
  for i in 0 ..< n:
    inc deaths[lastUse[i]]
  for i in 0 ..< n:
    inc liveCount
    if liveCount > peak: peak = liveCount
    liveCount -= deaths[i]
  peak
