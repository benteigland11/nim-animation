## Plain typed FieldBuilder and compile-time Nim metaprogramming macro `sdfField`
## for Ticket G5-KERN (src/fields/dsl.nim).
## Expands scalar math + SDF combinators (vec3, dot, length, sdSphere, sdBox,
## sdTorus, smoothUnion, smoothSubtract, translate, twistY) directly into a
## validated topological FieldGraph DAG with package-relative source Spans.

import std/macros
import ../../contracts/v1
import ../kernel/api as kernelApi
import ./types

type
  FNode* = distinct int32

  FieldBuilder* = object
    id*: Id
    class*: FieldClass
    ops*: seq[FieldInstr]

func `==`*(a, b: FNode): bool {.borrow.}
func `$`*(a: FNode): string = "v" & $int32(a)

proc initFieldBuilder*(id: string, class: FieldClass = fcGeneralImplicit): FieldBuilder =
  FieldBuilder(id: Id(id), class: class, ops: @[])

proc emit(b: var FieldBuilder, ins: FieldInstr): FNode =
  let idx = int32(b.ops.len)
  b.ops.add(ins)
  FNode(idx)

proc inputX*(b: var FieldBuilder, sp: Span): FNode =
  b.emit(FieldInstr(op: fInputX, a: -1'i32, b: -1'i32, c: -1'i32, k: 0.0'f32, source: sanitizeFieldSpan(sp)))

proc inputY*(b: var FieldBuilder, sp: Span): FNode =
  b.emit(FieldInstr(op: fInputY, a: -1'i32, b: -1'i32, c: -1'i32, k: 0.0'f32, source: sanitizeFieldSpan(sp)))

proc inputZ*(b: var FieldBuilder, sp: Span): FNode =
  b.emit(FieldInstr(op: fInputZ, a: -1'i32, b: -1'i32, c: -1'i32, k: 0.0'f32, source: sanitizeFieldSpan(sp)))

proc inputT*(b: var FieldBuilder, sp: Span): FNode =
  b.emit(FieldInstr(op: fInputT, a: -1'i32, b: -1'i32, c: -1'i32, k: 0.0'f32, source: sanitizeFieldSpan(sp)))

proc lit*(b: var FieldBuilder, val: float32, sp: Span): FNode =
  b.emit(FieldInstr(op: fLiteral, a: -1'i32, b: -1'i32, c: -1'i32, k: val, source: sanitizeFieldSpan(sp)))

proc add*(b: var FieldBuilder, a, c: FNode, sp: Span): FNode =
  b.emit(FieldInstr(op: fAdd, a: int32(a), b: int32(c), c: -1'i32, k: 0.0'f32, source: sanitizeFieldSpan(sp)))

proc sub*(b: var FieldBuilder, a, c: FNode, sp: Span): FNode =
  b.emit(FieldInstr(op: fSub, a: int32(a), b: int32(c), c: -1'i32, k: 0.0'f32, source: sanitizeFieldSpan(sp)))

proc mul*(b: var FieldBuilder, a, c: FNode, sp: Span): FNode =
  b.emit(FieldInstr(op: fMul, a: int32(a), b: int32(c), c: -1'i32, k: 0.0'f32, source: sanitizeFieldSpan(sp)))

proc fdiv*(b: var FieldBuilder, a, c: FNode, sp: Span): FNode =
  b.emit(FieldInstr(op: FieldOp.fDiv, a: int32(a), b: int32(c), c: -1'i32, k: 0.0'f32, source: sanitizeFieldSpan(sp)))

proc neg*(b: var FieldBuilder, a: FNode, sp: Span): FNode =
  let z = b.lit(0.0'f32, sp)
  b.sub(z, a, sp)

proc fsqrt*(b: var FieldBuilder, a: FNode, sp: Span): FNode =
  b.emit(FieldInstr(op: FieldOp.fSqrt, a: int32(a), b: -1'i32, c: -1'i32, k: 0.0'f32, source: sanitizeFieldSpan(sp)))

proc fsin*(b: var FieldBuilder, a: FNode, sp: Span): FNode =
  b.emit(FieldInstr(op: FieldOp.fSin, a: int32(a), b: -1'i32, c: -1'i32, k: 0.0'f32, source: sanitizeFieldSpan(sp)))

proc fcos*(b: var FieldBuilder, a: FNode, sp: Span): FNode =
  b.emit(FieldInstr(op: FieldOp.fCos, a: int32(a), b: -1'i32, c: -1'i32, k: 0.0'f32, source: sanitizeFieldSpan(sp)))

proc fabs*(b: var FieldBuilder, a: FNode, sp: Span): FNode =
  b.emit(FieldInstr(op: FieldOp.fAbs, a: int32(a), b: -1'i32, c: -1'i32, k: 0.0'f32, source: sanitizeFieldSpan(sp)))

proc fmin*(b: var FieldBuilder, a, c: FNode, sp: Span): FNode =
  b.emit(FieldInstr(op: FieldOp.fMin, a: int32(a), b: int32(c), c: -1'i32, k: 0.0'f32, source: sanitizeFieldSpan(sp)))

proc fmax*(b: var FieldBuilder, a, c: FNode, sp: Span): FNode =
  b.emit(FieldInstr(op: FieldOp.fMax, a: int32(a), b: int32(c), c: -1'i32, k: 0.0'f32, source: sanitizeFieldSpan(sp)))

proc smin*(b: var FieldBuilder, a, c, k: FNode, sp: Span): FNode =
  b.emit(FieldInstr(op: FieldOp.fSmoothMin, a: int32(a), b: int32(c), c: int32(k), k: 0.0'f32, source: sanitizeFieldSpan(sp)))

proc smax*(b: var FieldBuilder, a, c, k: FNode, sp: Span): FNode =
  b.emit(FieldInstr(op: FieldOp.fSmoothMax, a: int32(a), b: int32(c), c: int32(k), k: 0.0'f32, source: sanitizeFieldSpan(sp)))

proc fclamp*(b: var FieldBuilder, x, lo, hi: FNode, sp: Span): FNode =
  b.emit(FieldInstr(op: FieldOp.fClamp, a: int32(x), b: int32(lo), c: int32(hi), k: 0.0'f32, source: sanitizeFieldSpan(sp)))

# Call-site Span capturing templates
template inputX*(b: var FieldBuilder): FNode =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    inputX(b, kernelApi.makeSpan(info.filename, info.line, info.column))

template inputY*(b: var FieldBuilder): FNode =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    inputY(b, kernelApi.makeSpan(info.filename, info.line, info.column))

template inputZ*(b: var FieldBuilder): FNode =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    inputZ(b, kernelApi.makeSpan(info.filename, info.line, info.column))

template inputT*(b: var FieldBuilder): FNode =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    inputT(b, kernelApi.makeSpan(info.filename, info.line, info.column))

template lit*(b: var FieldBuilder, val: float32): FNode =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    lit(b, val, kernelApi.makeSpan(info.filename, info.line, info.column))

template add*(b: var FieldBuilder, a, c: FNode): FNode =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    add(b, a, c, kernelApi.makeSpan(info.filename, info.line, info.column))

template sub*(b: var FieldBuilder, a, c: FNode): FNode =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    sub(b, a, c, kernelApi.makeSpan(info.filename, info.line, info.column))

template mul*(b: var FieldBuilder, a, c: FNode): FNode =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    mul(b, a, c, kernelApi.makeSpan(info.filename, info.line, info.column))

template fdiv*(b: var FieldBuilder, a, c: FNode): FNode =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    fdiv(b, a, c, kernelApi.makeSpan(info.filename, info.line, info.column))

template neg*(b: var FieldBuilder, a: FNode): FNode =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    neg(b, a, kernelApi.makeSpan(info.filename, info.line, info.column))

template fsqrt*(b: var FieldBuilder, a: FNode): FNode =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    fsqrt(b, a, kernelApi.makeSpan(info.filename, info.line, info.column))

template fsin*(b: var FieldBuilder, a: FNode): FNode =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    fsin(b, a, kernelApi.makeSpan(info.filename, info.line, info.column))

template fcos*(b: var FieldBuilder, a: FNode): FNode =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    fcos(b, a, kernelApi.makeSpan(info.filename, info.line, info.column))

template fabs*(b: var FieldBuilder, a: FNode): FNode =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    fabs(b, a, kernelApi.makeSpan(info.filename, info.line, info.column))

template fmin*(b: var FieldBuilder, a, c: FNode): FNode =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    fmin(b, a, c, kernelApi.makeSpan(info.filename, info.line, info.column))

template fmax*(b: var FieldBuilder, a, c: FNode): FNode =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    fmax(b, a, c, kernelApi.makeSpan(info.filename, info.line, info.column))

template smin*(b: var FieldBuilder, a, c, k: FNode): FNode =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    smin(b, a, c, k, kernelApi.makeSpan(info.filename, info.line, info.column))

template smax*(b: var FieldBuilder, a, c, k: FNode): FNode =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    smax(b, a, c, k, kernelApi.makeSpan(info.filename, info.line, info.column))

template fclamp*(b: var FieldBuilder, x, lo, hi: FNode): FNode =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    fclamp(b, x, lo, hi, kernelApi.makeSpan(info.filename, info.line, info.column))

proc finish*(b: FieldBuilder): Report[FieldGraph] =
  let g = FieldGraph(id: b.id, class: b.class, ops: b.ops)
  let iss = validateField(g)
  if kernelApi.hasErrors(iss):
    return Report[FieldGraph](issues: iss)
  Report[FieldGraph](value: g, issues: iss)

# ---------------------------------------------------------------------------
# Compile-time Nim macro `sdfField` with SDF library combinators
# ---------------------------------------------------------------------------

type
  CtVal = object
    isVec3: bool
    s: int32
    v: array[3, int32]

proc ctSpan(n: NimNode): Span {.compileTime.} =
  let info = lineInfoObj(n)
  kernelApi.makeSpan(info.filename, info.line, info.column)

proc failKern001(n: NimNode, msg: string) {.compileTime.} =
  macros.error("KERN001 [" & kernelApi.formatSpan(ctSpan(n)) & "]: " & msg, n)

proc failKern002(n: NimNode, msg: string) {.compileTime.} =
  macros.error("KERN002 [" & kernelApi.formatSpan(ctSpan(n)) & "]: " & msg, n)

proc emitOp(ops: var seq[FieldInstr], op: FieldOp, a, b, c: int32, k: float32, sp: Span): int32 {.compileTime.} =
  let idx = int32(ops.len)
  ops.add(FieldInstr(op: op, a: a, b: b, c: c, k: k, source: sp, mergedSources: @[]))
  idx

proc emitLit(ops: var seq[FieldInstr], v: float32, sp: Span): int32 {.compileTime.} =
  emitOp(ops, fLiteral, -1'i32, -1'i32, -1'i32, v, sp)

proc emitUnary(ops: var seq[FieldInstr], op: FieldOp, a: int32, sp: Span): int32 {.compileTime.} =
  emitOp(ops, op, a, -1'i32, -1'i32, 0.0'f32, sp)

proc emitBin(ops: var seq[FieldInstr], op: FieldOp, a, b: int32, sp: Span): int32 {.compileTime.} =
  emitOp(ops, op, a, b, -1'i32, 0.0'f32, sp)

proc emitTri(ops: var seq[FieldInstr], op: FieldOp, a, b, c: int32, sp: Span): int32 {.compileTime.} =
  emitOp(ops, op, a, b, c, 0.0'f32, sp)

proc emitNegScalar(ops: var seq[FieldInstr], a: int32, sp: Span): int32 {.compileTime.} =
  let z = emitLit(ops, 0.0'f32, sp)
  emitBin(ops, fSub, z, a, sp)

proc requireScalar(v: CtVal, n: NimNode, ctx: string): int32 {.compileTime.} =
  if v.isVec3:
    failKern001(n, ctx & " expects a scalar expression, got vec3")
  v.s

proc requireVec3(v: CtVal, n: NimNode, ctx: string): array[3, int32] {.compileTime.} =
  if not v.isVec3:
    failKern001(n, ctx & " expects a vec3 expression, got scalar")
  v.v

proc lowerFieldAst(n: NimNode, ops: var seq[FieldInstr]): CtVal {.compileTime.} =
  case n.kind
  of nnkPar:
    if n.len != 1:
      failKern001(n, "tuples or empty parentheses are not allowed in sdfField")
    return lowerFieldAst(n[0], ops)

  of nnkIdent:
    let name = n.strVal
    let sp = ctSpan(n)
    if name == "x": return CtVal(isVec3: false, s: emitOp(ops, fInputX, -1, -1, -1, 0.0'f32, sp))
    if name == "y": return CtVal(isVec3: false, s: emitOp(ops, fInputY, -1, -1, -1, 0.0'f32, sp))
    if name == "z": return CtVal(isVec3: false, s: emitOp(ops, fInputZ, -1, -1, -1, 0.0'f32, sp))
    if name == "t": return CtVal(isVec3: false, s: emitOp(ops, fInputT, -1, -1, -1, 0.0'f32, sp))
    failKern001(n, "captured or unknown variable '" & name & "' is not allowed (only x, y, z, t are permitted)")

  of nnkFloat32Lit, nnkFloatLit:
    let raw = n.floatVal
    if not isFinite64(raw) or abs(raw) > MaxFiniteFloat32:
      failKern002(n, "non-finite float32 literal '" & $raw & "'")
    let v = float32(raw)
    if not isFiniteField32(v):
      failKern002(n, "non-finite float32 literal '" & $raw & "'")
    return CtVal(isVec3: false, s: emitLit(ops, v, ctSpan(n)))

  of nnkFloat64Lit, nnkFloat128Lit:
    failKern001(n, "float64/float128 literal '" & repr(n) & "' is not allowed (use float32 literal)")

  of nnkIntLit .. nnkUInt64Lit:
    failKern001(n, "implicit integer literal '" & repr(n) & "' is not allowed (use explicit float32 literal)")

  of nnkPrefix:
    if n.len == 2 and n[0].kind == nnkIdent and n[0].strVal == "-":
      let sp = ctSpan(n)
      let inner = lowerFieldAst(n[1], ops)
      if inner.isVec3:
        return CtVal(isVec3: true, v: [
          emitNegScalar(ops, inner.v[0], sp),
          emitNegScalar(ops, inner.v[1], sp),
          emitNegScalar(ops, inner.v[2], sp)
        ])
      return CtVal(isVec3: false, s: emitNegScalar(ops, inner.s, sp))
    let opName = if n.len > 0: repr(n[0]) else: "<prefix>"
    failKern001(n, "unsupported unary operator '" & opName & "' (only unary '-' is allowed)")

  of nnkInfix:
    if n.len != 3 or n[0].kind != nnkIdent:
      failKern001(n, "unsupported infix expression '" & repr(n) & "'")
    let opName = n[0].strVal
    var fop: FieldOp
    if opName == "+": fop = FieldOp.fAdd
    elif opName == "-": fop = FieldOp.fSub
    elif opName == "*": fop = FieldOp.fMul
    elif opName == "/": fop = FieldOp.fDiv
    else:
      failKern001(n, "unsupported binary operator '" & opName & "' (only +, -, *, / are allowed)")

    let sp = ctSpan(n)
    let lhs = lowerFieldAst(n[1], ops)
    let rhs = lowerFieldAst(n[2], ops)
    if not lhs.isVec3 and not rhs.isVec3:
      return CtVal(isVec3: false, s: emitBin(ops, fop, lhs.s, rhs.s, sp))
    if lhs.isVec3 and rhs.isVec3:
      return CtVal(isVec3: true, v: [
        emitBin(ops, fop, lhs.v[0], rhs.v[0], sp),
        emitBin(ops, fop, lhs.v[1], rhs.v[1], sp),
        emitBin(ops, fop, lhs.v[2], rhs.v[2], sp)
      ])
    if lhs.isVec3 and not rhs.isVec3:
      return CtVal(isVec3: true, v: [
        emitBin(ops, fop, lhs.v[0], rhs.s, sp),
        emitBin(ops, fop, lhs.v[1], rhs.s, sp),
        emitBin(ops, fop, lhs.v[2], rhs.s, sp)
      ])
    # scalar op vec3
    return CtVal(isVec3: true, v: [
      emitBin(ops, fop, lhs.s, rhs.v[0], sp),
      emitBin(ops, fop, lhs.s, rhs.v[1], sp),
      emitBin(ops, fop, lhs.s, rhs.v[2], sp)
    ])

  of nnkCall:
    if n.len < 1 or n[0].kind != nnkIdent:
      failKern001(n, "unsupported call syntax '" & repr(n) & "' in sdfField")
    let fn = n[0].strVal
    let sp = ctSpan(n)
    let argc = n.len - 1

    template expectArgs(expected: int) =
      if argc != expected:
        failKern001(n, "'" & fn & "' expects " & $expected & " argument(s), got " & $argc)

    case fn
    of "sqrt", "sin", "cos":
      expectArgs(1)
      let a = requireScalar(lowerFieldAst(n[1], ops), n[1], fn)
      let op = if fn == "sqrt": FieldOp.fSqrt elif fn == "sin": FieldOp.fSin else: FieldOp.fCos
      return CtVal(isVec3: false, s: emitUnary(ops, op, a, sp))

    of "abs":
      expectArgs(1)
      let arg = lowerFieldAst(n[1], ops)
      if arg.isVec3:
        return CtVal(isVec3: true, v: [
          emitUnary(ops, FieldOp.fAbs, arg.v[0], sp),
          emitUnary(ops, FieldOp.fAbs, arg.v[1], sp),
          emitUnary(ops, FieldOp.fAbs, arg.v[2], sp)
        ])
      return CtVal(isVec3: false, s: emitUnary(ops, FieldOp.fAbs, arg.s, sp))

    of "min", "max":
      expectArgs(2)
      let op = if fn == "min": FieldOp.fMin else: FieldOp.fMax
      let a = lowerFieldAst(n[1], ops)
      let b = lowerFieldAst(n[2], ops)
      if not a.isVec3 and not b.isVec3:
        return CtVal(isVec3: false, s: emitBin(ops, op, a.s, b.s, sp))
      if a.isVec3 and b.isVec3:
        return CtVal(isVec3: true, v: [
          emitBin(ops, op, a.v[0], b.v[0], sp),
          emitBin(ops, op, a.v[1], b.v[1], sp),
          emitBin(ops, op, a.v[2], b.v[2], sp)
        ])
      if a.isVec3 and not b.isVec3:
        return CtVal(isVec3: true, v: [
          emitBin(ops, op, a.v[0], b.s, sp),
          emitBin(ops, op, a.v[1], b.s, sp),
          emitBin(ops, op, a.v[2], b.s, sp)
        ])
      return CtVal(isVec3: true, v: [
        emitBin(ops, op, a.s, b.v[0], sp),
        emitBin(ops, op, a.s, b.v[1], sp),
        emitBin(ops, op, a.s, b.v[2], sp)
      ])

    of "smin", "smoothUnion":
      expectArgs(3)
      let a = requireScalar(lowerFieldAst(n[1], ops), n[1], fn)
      let b = requireScalar(lowerFieldAst(n[2], ops), n[2], fn)
      let k = requireScalar(lowerFieldAst(n[3], ops), n[3], fn)
      return CtVal(isVec3: false, s: emitTri(ops, fSmoothMin, a, b, k, sp))

    of "smax":
      expectArgs(3)
      let a = requireScalar(lowerFieldAst(n[1], ops), n[1], fn)
      let b = requireScalar(lowerFieldAst(n[2], ops), n[2], fn)
      let k = requireScalar(lowerFieldAst(n[3], ops), n[3], fn)
      return CtVal(isVec3: false, s: emitTri(ops, fSmoothMax, a, b, k, sp))

    of "smoothSubtract":
      ## Subtracts SDF b from SDF a with C1 smooth blend radius k: smax(a, -b, k)
      expectArgs(3)
      let a = requireScalar(lowerFieldAst(n[1], ops), n[1], fn)
      let b = requireScalar(lowerFieldAst(n[2], ops), n[2], fn)
      let k = requireScalar(lowerFieldAst(n[3], ops), n[3], fn)
      let negB = emitNegScalar(ops, b, sp)
      return CtVal(isVec3: false, s: emitTri(ops, fSmoothMax, a, negB, k, sp))

    of "clamp":
      expectArgs(3)
      let xv = requireScalar(lowerFieldAst(n[1], ops), n[1], fn)
      let lo = requireScalar(lowerFieldAst(n[2], ops), n[2], fn)
      let hi = requireScalar(lowerFieldAst(n[3], ops), n[3], fn)
      return CtVal(isVec3: false, s: emitTri(ops, FieldOp.fClamp, xv, lo, hi, sp))

    of "vec3":
      expectArgs(3)
      let vx = requireScalar(lowerFieldAst(n[1], ops), n[1], "vec3")
      let vy = requireScalar(lowerFieldAst(n[2], ops), n[2], "vec3")
      let vz = requireScalar(lowerFieldAst(n[3], ops), n[3], "vec3")
      return CtVal(isVec3: true, v: [vx, vy, vz])

    of "dot":
      expectArgs(2)
      let u = requireVec3(lowerFieldAst(n[1], ops), n[1], "dot")
      let v = requireVec3(lowerFieldAst(n[2], ops), n[2], "dot")
      let px = emitBin(ops, fMul, u[0], v[0], sp)
      let py = emitBin(ops, fMul, u[1], v[1], sp)
      let pz = emitBin(ops, fMul, u[2], v[2], sp)
      let s1 = emitBin(ops, fAdd, px, py, sp)
      return CtVal(isVec3: false, s: emitBin(ops, fAdd, s1, pz, sp))

    of "length":
      expectArgs(1)
      let u = requireVec3(lowerFieldAst(n[1], ops), n[1], "length")
      let px = emitBin(ops, fMul, u[0], u[0], sp)
      let py = emitBin(ops, fMul, u[1], u[1], sp)
      let pz = emitBin(ops, fMul, u[2], u[2], sp)
      let s1 = emitBin(ops, fAdd, px, py, sp)
      let s2 = emitBin(ops, fAdd, s1, pz, sp)
      return CtVal(isVec3: false, s: emitUnary(ops, FieldOp.fSqrt, s2, sp))

    of "translate":
      expectArgs(2)
      let p = requireVec3(lowerFieldAst(n[1], ops), n[1], "translate")
      let off = requireVec3(lowerFieldAst(n[2], ops), n[2], "translate")
      return CtVal(isVec3: true, v: [
        emitBin(ops, fSub, p[0], off[0], sp),
        emitBin(ops, fSub, p[1], off[1], sp),
        emitBin(ops, fSub, p[2], off[2], sp)
      ])

    of "twistY":
      expectArgs(2)
      let p = requireVec3(lowerFieldAst(n[1], ops), n[1], "twistY")
      let k = requireScalar(lowerFieldAst(n[2], ops), n[2], "twistY")
      let ang = emitBin(ops, fMul, k, p[1], sp)
      let ca = emitUnary(ops, FieldOp.fCos, ang, sp)
      let sa = emitUnary(ops, FieldOp.fSin, ang, sp)
      let cx = emitBin(ops, fMul, ca, p[0], sp)
      let sz = emitBin(ops, fMul, sa, p[2], sp)
      let nx = emitBin(ops, fSub, cx, sz, sp)
      let sx = emitBin(ops, fMul, sa, p[0], sp)
      let cz = emitBin(ops, fMul, ca, p[2], sp)
      let nz = emitBin(ops, fAdd, sx, cz, sp)
      return CtVal(isVec3: true, v: [nx, p[1], nz])

    of "sdSphere":
      expectArgs(2)
      let p = requireVec3(lowerFieldAst(n[1], ops), n[1], "sdSphere")
      let r = requireScalar(lowerFieldAst(n[2], ops), n[2], "sdSphere")
      let px = emitBin(ops, fMul, p[0], p[0], sp)
      let py = emitBin(ops, fMul, p[1], p[1], sp)
      let pz = emitBin(ops, fMul, p[2], p[2], sp)
      let d2 = emitBin(ops, fAdd, emitBin(ops, fAdd, px, py, sp), pz, sp)
      let lenP = emitUnary(ops, FieldOp.fSqrt, d2, sp)
      return CtVal(isVec3: false, s: emitBin(ops, fSub, lenP, r, sp))

    of "sdBox":
      expectArgs(2)
      let p = requireVec3(lowerFieldAst(n[1], ops), n[1], "sdBox")
      let b = requireVec3(lowerFieldAst(n[2], ops), n[2], "sdBox")
      let qx = emitBin(ops, fSub, emitUnary(ops, FieldOp.fAbs, p[0], sp), b[0], sp)
      let qy = emitBin(ops, fSub, emitUnary(ops, FieldOp.fAbs, p[1], sp), b[1], sp)
      let qz = emitBin(ops, fSub, emitUnary(ops, FieldOp.fAbs, p[2], sp), b[2], sp)
      let zero = emitLit(ops, 0.0'f32, sp)
      let ox = emitBin(ops, FieldOp.fMax, qx, zero, sp)
      let oy = emitBin(ops, FieldOp.fMax, qy, zero, sp)
      let oz = emitBin(ops, FieldOp.fMax, qz, zero, sp)
      let o2 = emitBin(ops, fAdd,
                       emitBin(ops, fAdd, emitBin(ops, fMul, ox, ox, sp), emitBin(ops, fMul, oy, oy, sp), sp),
                       emitBin(ops, fMul, oz, oz, sp), sp)
      let outside = emitUnary(ops, FieldOp.fSqrt, o2, sp)
      let maxQ = emitBin(ops, FieldOp.fMax, qx, emitBin(ops, FieldOp.fMax, qy, qz, sp), sp)
      let inside = emitBin(ops, FieldOp.fMin, maxQ, zero, sp)
      return CtVal(isVec3: false, s: emitBin(ops, fAdd, outside, inside, sp))

    of "sdTorus":
      expectArgs(3)
      let p = requireVec3(lowerFieldAst(n[1], ops), n[1], "sdTorus")
      let r1 = requireScalar(lowerFieldAst(n[2], ops), n[2], "sdTorus")
      let r2 = requireScalar(lowerFieldAst(n[3], ops), n[3], "sdTorus")
      let xz2 = emitBin(ops, fAdd, emitBin(ops, fMul, p[0], p[0], sp), emitBin(ops, fMul, p[2], p[2], sp), sp)
      let qx = emitBin(ops, fSub, emitUnary(ops, FieldOp.fSqrt, xz2, sp), r1, sp)
      let q2 = emitBin(ops, fAdd, emitBin(ops, fMul, qx, qx, sp), emitBin(ops, fMul, p[1], p[1], sp), sp)
      let dist = emitUnary(ops, FieldOp.fSqrt, q2, sp)
      return CtVal(isVec3: false, s: emitBin(ops, fSub, dist, r2, sp))

    else:
      failKern001(n, "unsupported function call '" & fn & "(...)' in sdfField")

  of nnkForStmt, nnkWhileStmt:
    failKern001(n, "runtime loops are not allowed in sdfField")

  of nnkAsgn, nnkVarSection, nnkLetSection, nnkConstSection:
    failKern001(n, "mutation/assignment is not allowed in sdfField")

  of nnkBracketExpr:
    failKern001(n, "indexing '[...]' is not allowed in sdfField")

  of nnkAddr, nnkDerefExpr, nnkPtrTy, nnkRefTy:
    failKern001(n, "pointers/addresses are not allowed in sdfField")

  of nnkDotExpr:
    failKern001(n, "field/method access '.' is not allowed in sdfField")

  else:
    failKern001(n, "unsupported syntax '" & $n.kind & "' ('" & repr(n) & "') in sdfField")

proc fieldOpSym(op: FieldOp): NimNode {.compileTime.} =
  let enumSym = bindSym("FieldOp")
  let memberName =
    case op
    of FieldOp.fInputX: "fInputX"
    of FieldOp.fInputY: "fInputY"
    of FieldOp.fInputZ: "fInputZ"
    of FieldOp.fInputT: "fInputT"
    of FieldOp.fLiteral: "fLiteral"
    of FieldOp.fAdd: "fAdd"
    of FieldOp.fSub: "fSub"
    of FieldOp.fMul: "fMul"
    of FieldOp.fDiv: "fDiv"
    of FieldOp.fSqrt: "fSqrt"
    of FieldOp.fSin: "fSin"
    of FieldOp.fCos: "fCos"
    of FieldOp.fAbs: "fAbs"
    of FieldOp.fMin: "fMin"
    of FieldOp.fMax: "fMax"
    of FieldOp.fSmoothMin: "fSmoothMin"
    of FieldOp.fSmoothMax: "fSmoothMax"
    of FieldOp.fClamp: "fClamp"
  nnkDotExpr.newTree(enumSym, ident(memberName))

proc fieldClassSym(c: FieldClass): NimNode {.compileTime.} =
  case c
  of fcExactSdf: bindSym("fcExactSdf")
  of fcConservativeBound: bindSym("fcConservativeBound")
  of fcGeneralImplicit: bindSym("fcGeneralImplicit")

proc buildFieldGraphAst(id: string, class: FieldClass, expr: NimNode): NimNode {.compileTime.} =
  if id.len == 0:
    failKern002(expr, "sdfField id must be non-empty")

  var ops: seq[FieldInstr] = @[]
  let rootVal = lowerFieldAst(expr, ops)
  if rootVal.isVec3:
    failKern001(expr, "sdfField top-level expression must evaluate to a scalar, got vec3")
  if ops.len == 0:
    failKern002(expr, "empty sdfField expression")
  if ops.len > int(MaxFieldOps):
    failKern002(expr, "sdfField expanded to " & $ops.len & " ops, exceeding limit " & $MaxFieldOps)

  let fgSym = bindSym("FieldGraph")
  let idSym = bindSym("Id")
  let fiSym = bindSym("FieldInstr")
  let spSym = bindSym("Span")

  var opsLit = newNimNode(nnkBracket)
  for ins in ops:
    let spanNode = nnkObjConstr.newTree(
      spSym,
      nnkExprColonExpr.newTree(ident("path"), newLit(ins.source.path)),
      nnkExprColonExpr.newTree(ident("line"), newLit(ins.source.line)),
      nnkExprColonExpr.newTree(ident("column"), newLit(ins.source.column))
    )
    let instrNode = nnkObjConstr.newTree(
      fiSym,
      nnkExprColonExpr.newTree(ident("op"), fieldOpSym(ins.op)),
      nnkExprColonExpr.newTree(ident("a"), newLit(ins.a)),
      nnkExprColonExpr.newTree(ident("b"), newLit(ins.b)),
      nnkExprColonExpr.newTree(ident("c"), newLit(ins.c)),
      nnkExprColonExpr.newTree(ident("k"), newLit(ins.k)),
      nnkExprColonExpr.newTree(ident("source"), spanNode),
      nnkExprColonExpr.newTree(ident("mergedSources"), nnkPrefix.newTree(ident("@"), newNimNode(nnkBracket)))
    )
    opsLit.add(instrNode)

  let opsSeq = nnkPrefix.newTree(ident("@"), opsLit)
  nnkObjConstr.newTree(
    fgSym,
    nnkExprColonExpr.newTree(ident("id"), nnkCall.newTree(idSym, newLit(id))),
    nnkExprColonExpr.newTree(ident("class"), fieldClassSym(class)),
    nnkExprColonExpr.newTree(ident("ops"), opsSeq)
  )

proc parseFieldClassNode(n: NimNode): FieldClass {.compileTime.} =
  if n.kind == nnkIdent:
    case n.strVal
    of "fcExactSdf": return fcExactSdf
    of "fcConservativeBound": return fcConservativeBound
    of "fcGeneralImplicit": return fcGeneralImplicit
    else: discard
  elif n.kind == nnkDotExpr and n.len == 2 and n[1].kind == nnkIdent:
    case n[1].strVal
    of "fcExactSdf": return fcExactSdf
    of "fcConservativeBound": return fcConservativeBound
    of "fcGeneralImplicit": return fcGeneralImplicit
    else: discard
  failKern001(n, "expected FieldClass (fcExactSdf, fcConservativeBound, or fcGeneralImplicit), got '" & repr(n) & "'")

macro sdfField*(id: static[string], args: varargs[untyped]): FieldGraph =
  ## Compile-time differentiable SDF/field macro.
  ## Forms:
  ##   sdfField("name", expr)                   # defaults to fcGeneralImplicit
  ##   sdfField("name", fcExactSdf, expr)       # explicit SPEC §7.2 FieldClass
  if args.len == 1:
    result = buildFieldGraphAst(id, fcGeneralImplicit, args[0])
  elif args.len == 2:
    let cls = parseFieldClassNode(args[0])
    result = buildFieldGraphAst(id, cls, args[1])
  else:
    macros.error("KERN001: sdfField expects (id, expr) or (id, class, expr), got " & $(args.len + 1) & " arguments", args)
