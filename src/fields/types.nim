## Core types, validation, and graph dumping for Ticket G5-KERN (src/fields).
## Extends the G3 scalar kernel vocabulary into a full differentiable SDF/field DAG.
## Pure standard library + contracts/v1 + src/kernel/api. No global mutable state.

import std/[math, strutils]
import ../../contracts/v1
import ../kernel/api as kernelApi

const
  MaxFieldOps* = 8192'i32
  FieldStage* = "kernel"
  MaxFiniteFloat32* = 3.4028234663852886e38'f64

type
  FieldOp* = enum
    fInputX, fInputY, fInputZ, fInputT,
    fLiteral,
    fAdd, fSub, fMul, fDiv,
    fSqrt, fSin, fCos, fAbs,
    fMin, fMax,
    fSmoothMin, fSmoothMax,
    fClamp

  FieldClass* = enum
    fcExactSdf = "exact-sdf"
    fcConservativeBound = "conservative-bound"
    fcGeneralImplicit = "general-implicit"

  FieldInstr* = object
    op*: FieldOp
    a*, b*, c*: int32 ## prior topological indices, -1 when unused
    k*: float32 ## constant value for fLiteral, 0.0 otherwise
    source*: Span ## primary originating Span
    mergedSources*: seq[Span] ## additional spans preserved when CSE merges nodes

  FieldGraph* = object
    id*: Id
    class*: FieldClass
    ops*: seq[FieldInstr] ## last index is scalar output

  FieldJet* = object
    value*: float32
    d*: Vec4 ## (dx, dy, dz, dt)
    derivUndefined*: bool ## true at hard CSG ties (min/max/clamp/abs(0)) or sqrt(0)

  SymOp* = enum
    soInputX, soInputY, soInputZ, soInputT,
    soLiteral,
    soAdd, soSub, soMul, soDiv,
    soSqrt, soSin, soCos, soAbs,
    soMin, soMax,
    soSmoothMin, soSmoothMax,
    soClamp,
    soNeg,
    soSelectLe, ## if v[a] <= v[b]: v[c] else: v[d]
    soSelectGe, ## if v[a] >= v[b]: v[c] else: v[d]
    soSelectLt, ## if v[a] < v[b]: v[c] else: v[d]
    soSelectGt, ## if v[a] > v[b]: v[c] else: v[d]
    soSqrtInvHalf, ## if v[a] > 0: 0.5 / sqrt(v[a]) else: 0.0 (sets derivUndefined on == 0)
    soSmoothMinH, ## clamp(0.5 + 0.5 * (b - a) / k, 0, 1)
    soSmoothMaxH  ## clamp(0.5 + 0.5 * (a - b) / k, 0, 1)

  SymInstr* = object
    op*: SymOp
    a*, b*, c*, d*: int32
    k*: float32
    source*: Span

  SymbolicGrad* = object
    id*: Id
    class*: FieldClass
    ops*: seq[SymInstr]
    valIdx*: int32
    gradIdx*: array[4, int32]
    tieCheckNodes*: seq[tuple[op: FieldOp, a, b, c: int32]] ## primal node refs for tie/singularity flagging

  OptStats* = object
    originalOps*: int
    optimizedOps*: int
    cseMerges*: int
    constFolds*: int
    deadPruned*: int

  DiffMethod* = enum
    dmForward = "forward-dag"
    dmSymbolic = "symbolic-dag"
    dmCentralDiff = "central-diff"

  FieldBenchRow* = object
    methodKind*: DiffMethod
    buildMs*: float64
    instrCount*: int
    tempPressure*: int ## peak live float32 scalar slots across topological pass
    cpuEvalMs*: float64
    gpuDispatchMs*: float64 ## -1.0 when GPU not run
    gpuExecuted*: bool
    gpuRenderer*: string
    maxValErr*: float64
    maxNormalErr*: float64
    samples*: int

  FieldExperimentReport* = object
    fieldId*: string
    fieldClass*: FieldClass
    rows*: seq[FieldBenchRow]

func arity*(op: FieldOp): int {.inline.} =
  case op
  of fInputX, fInputY, fInputZ, fInputT, fLiteral: 0
  of fSqrt, fSin, fCos, fAbs: 1
  of fAdd, fSub, fMul, fDiv, fMin, fMax: 2
  of fSmoothMin, fSmoothMax, fClamp: 3

func isFiniteField32*(x: float32): bool {.inline.} =
  kernelApi.isFinite32(x)

func isFinite64*(x: float64): bool {.inline.} =
  classify(x) notin {fcNan, fcInf, fcNegInf}

func isZero32*(x: float32): bool {.inline.} =
  classify(x) in {fcZero, fcNegZero}

func sanitizeFieldSpan*(s: Span): Span =
  Span(
    path: kernelApi.normalizeSourcePath(s.path),
    line: if s.line < 0'i32: 0'i32 else: s.line,
    column: if s.column < 0'i32: 0'i32 else: s.column
  )

func makeFieldIssue*(code, message, hint: string, subject: Id, source: Span,
                     severity: Severity = Severity.error): Issue =
  Issue(
    code: code,
    message: message,
    hint: hint,
    stage: FieldStage,
    severity: severity,
    subject: subject,
    source: sanitizeFieldSpan(source),
    tick: Tick(-1)
  )

func toJet*(fj: FieldJet): Jet {.inline.} =
  Jet(value: fj.value, d: fj.d)

func isFiniteFieldJet*(j: FieldJet): bool {.inline.} =
  isFiniteField32(j.value) and
  isFiniteField32(j.d[0]) and isFiniteField32(j.d[1]) and
  isFiniteField32(j.d[2]) and isFiniteField32(j.d[3])

proc validateField*(g: FieldGraph): seq[Issue] =
  ## Validates a FieldGraph's ID, size limit, operand arities & topological bounds,
  ## finite constants, static domain errors (literal div-by-0, literal sqrt<0,
  ## literal smin/smax k<=0), and span coordinates.
  result = @[]
  if string(g.id).len == 0:
    result.add(makeFieldIssue(
      "KERN002",
      "FieldGraph id is empty; expected a non-empty stable field identifier.",
      "Provide a non-empty field ID.",
      g.id,
      Span()
    ))

  if g.ops.len == 0:
    result.add(makeFieldIssue(
      "KERN002",
      "FieldGraph instruction list is empty (0 ops); expected at least 1 instruction.",
      "Emit at least one input, literal, or operator node.",
      g.id,
      Span()
    ))
    return

  if g.ops.len > int(MaxFieldOps):
    result.add(makeFieldIssue(
      "KERN002",
      "FieldGraph node count " & $g.ops.len & " exceeds limit " & $MaxFieldOps & ".",
      "Simplify the expression or run optimizeField to reduce DAG size.",
      g.id,
      g.ops[int(MaxFieldOps)].source
    ))

  let limit = min(g.ops.len, int(MaxFieldOps))
  for i in 0 ..< limit:
    let ins = g.ops[i]
    let sp = sanitizeFieldSpan(ins.source)

    if ins.source.line < 0'i32 or ins.source.column < 0'i32:
      result.add(makeFieldIssue(
        "KERN002",
        "Node v" & $i & " has negative span coordinates.",
        "Use 1-based source spans or (0, 0) for generated nodes.",
        g.id,
        sp
      ))

    let ar = arity(ins.op)
    if ins.op == fLiteral:
      if not isFiniteField32(ins.k):
        result.add(makeFieldIssue(
          "KERN002",
          "Node v" & $i & " (fLiteral) has non-finite constant k=" & $ins.k & ".",
          "Use only finite float32 literals.",
          g.id,
          sp
        ))
    else:
      if not isZero32(ins.k):
        result.add(makeFieldIssue(
          "KERN002",
          "Node v" & $i & " (" & $ins.op & ") has non-zero constant k=" & $ins.k & ".",
          "Set k to 0.0'f32 on non-literal nodes.",
          g.id,
          sp
        ))

    template checkOperand(idxVal: int32, name: string, active: bool) =
      if active:
        if idxVal < 0'i32 or idxVal >= int32(i):
          result.add(makeFieldIssue(
            "KERN002",
            "Node v" & $i & " (" & $ins.op & ") has invalid operand " & name & "=" & $idxVal &
            "; expected 0 <= " & name & " < " & $i & ".",
            "Ensure operands reference strictly earlier nodes in topological order.",
            g.id,
            sp
          ))
      else:
        if idxVal != -1'i32:
          result.add(makeFieldIssue(
            "KERN002",
            "Node v" & $i & " (" & $ins.op & ") has unused operand " & name & "=" & $idxVal &
            "; expected -1.",
            "Set unused operands to -1.",
            g.id,
            sp
          ))

    checkOperand(ins.a, "a", ar >= 1)
    checkOperand(ins.b, "b", ar >= 2)
    checkOperand(ins.c, "c", ar >= 3)

    # Static domain checks when operands are known valid literals
    if ins.op == fDiv and ins.b >= 0'i32 and ins.b < int32(i):
      let rhs = g.ops[ins.b]
      if rhs.op == fLiteral and isZero32(rhs.k):
        result.add(makeFieldIssue(
          "KERN002",
          "Node v" & $i & " (fDiv) divides by constant zero literal v" & $ins.b & ".",
          "Use a non-zero divisor.",
          g.id,
          sp
        ))
    elif ins.op == fSqrt and ins.a >= 0'i32 and ins.a < int32(i):
      let arg = g.ops[ins.a]
      if arg.op == fLiteral and isFiniteField32(arg.k) and arg.k < 0.0'f32:
        result.add(makeFieldIssue(
          "KERN002",
          "Node v" & $i & " (fSqrt) takes negative constant literal " & $arg.k & ".",
          "Ensure sqrt input is non-negative.",
          g.id,
          sp
        ))
    elif ins.op in {fSmoothMin, fSmoothMax} and ins.c >= 0'i32 and ins.c < int32(i):
      let kNode = g.ops[ins.c]
      if kNode.op == fLiteral and isFiniteField32(kNode.k) and kNode.k <= 0.0'f32:
        result.add(makeFieldIssue(
          "KERN002",
          "Node v" & $i & " (" & $ins.op & ") has non-positive smoothing radius k=" & $kNode.k & ".",
          "Smoothing radius k must be strictly positive (> 0.0).",
          g.id,
          sp
        ))

proc dumpFieldGraph*(g: FieldGraph): string =
  ## Deterministic LF-delimited text dump of a FieldGraph including class and merged spans.
  var lines: seq[string] = @[]
  let resName = if g.ops.len > 0: "v" & $(g.ops.len - 1) else: "none"
  lines.add("field " & string(g.id) & " [" & $g.class & "] (ops: " & $g.ops.len & ", result: " & resName & ")")
  for i, ins in g.ops:
    let rhs =
      case ins.op
      of fInputX: "inputX"
      of fInputY: "inputY"
      of fInputZ: "inputZ"
      of fInputT: "inputT"
      of fLiteral: "literal " & kernelApi.formatFloat32Literal(ins.k)
      of fAdd: "add(v" & $ins.a & ", v" & $ins.b & ")"
      of fSub: "sub(v" & $ins.a & ", v" & $ins.b & ")"
      of fMul: "mul(v" & $ins.a & ", v" & $ins.b & ")"
      of fDiv: "div(v" & $ins.a & ", v" & $ins.b & ")"
      of fSqrt: "sqrt(v" & $ins.a & ")"
      of fSin: "sin(v" & $ins.a & ")"
      of fCos: "cos(v" & $ins.a & ")"
      of fAbs: "abs(v" & $ins.a & ")"
      of fMin: "min(v" & $ins.a & ", v" & $ins.b & ")"
      of fMax: "max(v" & $ins.a & ", v" & $ins.b & ")"
      of fSmoothMin: "smin(v" & $ins.a & ", v" & $ins.b & ", v" & $ins.c & ")"
      of fSmoothMax: "smax(v" & $ins.a & ", v" & $ins.b & ", v" & $ins.c & ")"
      of fClamp: "clamp(v" & $ins.a & ", v" & $ins.b & ", v" & $ins.c & ")"
    var spanNote = kernelApi.formatSpan(sanitizeFieldSpan(ins.source))
    if ins.mergedSources.len > 0:
      spanNote.add(" (+" & $ins.mergedSources.len & " merged)")
    lines.add("  v" & $i & " = " & rhs & "  # " & spanNote)

  let issues = validateField(g)
  if issues.len > 0:
    lines.add("# validation: " & $issues.len & " issue(s)")
    for iss in issues:
      lines.add("#   " & iss.code & " [" & kernelApi.formatSpan(iss.source) & "]: " & iss.message)

  lines.join("\n") & "\n"
