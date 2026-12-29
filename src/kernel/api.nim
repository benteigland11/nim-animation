## Ticket K: Numerical graph, validation, typed builder, restricted field macro,
## forward-mode automatic differentiation, normal/speed evaluation, and graph dump.
## Pure standard library + shared contracts/v1 only. No global mutable state.

import std/[macros, math, strutils]
import ../../contracts/v1

const
  MaxKernelOps* = 4096'i32
  KernelStage* = "kernel"
  MaxFiniteFloat32 = 3.4028234663852886e38'f64

type
  NodeRef* = distinct int32

  KernelBuilder* = object
    id*: Id
    ops*: seq[Instr]
    issues*: seq[Issue]

  NormalSpeed* = object
    normal*: Vec3
    speed*: float32
    gradLength*: float32

func `==`*(a, b: NodeRef): bool {.borrow.}
func `$`*(a: NodeRef): string = "v" & $int32(a)

func isFinite32*(x: float32): bool {.inline.} =
  classify(x) notin {fcNan, fcInf, fcNegInf}

func isFinite64(x: float64): bool {.inline.} =
  classify(x) notin {fcNan, fcInf, fcNegInf}

func isZero32(x: float32): bool {.inline.} =
  classify(x) in {fcZero, fcNegZero}

func hasErrors*(issues: openArray[Issue]): bool =
  for iss in issues:
    if iss.severity == Severity.error:
      return true
  false

func isOk*[T](r: Report[T]): bool {.inline.} =
  not hasErrors(r.issues)

func stripTrailingSep(p: string): string =
  result = p.replace('\\', '/')
  while result.len > 1 and result[^1] == '/':
    result.setLen(result.len - 1)

func parentDirPure(p: string): string =
  let clean = stripTrailingSep(p)
  let idx = clean.rfind('/')
  if idx < 0:
    return ""
  if idx == 0:
    return "/"
  clean[0 ..< idx]

const
  PackageRoot = parentDirPure(parentDirPure(parentDirPure(currentSourcePath())))

func normalizeSourcePath*(rawPath: string): string =
  ## Converts compile-time or caller paths to package-relative UTF-8 paths.
  ## Never emits local absolute paths.
  if rawPath.len == 0:
    return ""
  let norm = rawPath.replace('\\', '/')
  if PackageRoot.len > 0:
    let prefix = PackageRoot & "/"
    if norm.startsWith(prefix):
      return norm[prefix.len .. ^1]
  if norm.startsWith("/") or (norm.len >= 2 and norm[1] == ':'):
    let idx = norm.rfind('/')
    if idx >= 0 and idx + 1 < norm.len:
      return norm[idx + 1 .. ^1]
    return ""
  norm

func makeSpan*(rawPath: string, line, columnZeroBased: int): Span =
  ## Builds a 1-based Span from Nim lineInfo/instantiationInfo coordinates.
  let rel = normalizeSourcePath(rawPath)
  if rel.len == 0 and line <= 0:
    return Span(path: "", line: 0'i32, column: 0'i32)
  let l = if line > 0: int32(line) else: 1'i32
  let c = if columnZeroBased >= 0: int32(columnZeroBased + 1) else: 1'i32
  Span(path: rel, line: l, column: c)

func sanitizeSpan(s: Span): Span =
  Span(
    path: normalizeSourcePath(s.path),
    line: if s.line < 0'i32: 0'i32 else: s.line,
    column: if s.column < 0'i32: 0'i32 else: s.column
  )

func formatSpan*(s: Span): string =
  if s.path.len == 0 and s.line == 0 and s.column == 0:
    return "<generated>"
  let p = if s.path.len > 0: s.path else: "<unknown>"
  p & ":" & $s.line & ":" & $s.column

func makeIssue(code, message, hint: string, subject: Id, source: Span,
               severity: Severity = Severity.error): Issue =
  Issue(
    code: code,
    message: message,
    hint: hint,
    stage: KernelStage,
    severity: severity,
    subject: subject,
    source: sanitizeSpan(source),
    tick: Tick(-1)
  )

# ---------------------------------------------------------------------------
# Port 1: validate (contracts/ports.nim Validate)
# ---------------------------------------------------------------------------

proc validate*(kernel: Kernel): seq[Issue] =
  ## Validates kernel ID, instruction count bounds, operand indices,
  ## non-literal constant constraints, finite literals, and valid spans.
  result = @[]
  if string(kernel.id).len == 0:
    result.add(makeIssue(
      "KERN002",
      "Kernel id is empty; expected a non-empty stable kernel identifier.",
      "Provide a non-empty kernel ID (for example \"sphere\" or \"disk\").",
      kernel.id,
      Span()
    ))

  if kernel.ops.len == 0:
    result.add(makeIssue(
      "KERN002",
      "Kernel instruction list is empty (0 ops); expected at least 1 instruction.",
      "Emit at least one input, literal, or arithmetic instruction so the last node is the result.",
      kernel.id,
      Span()
    ))
    return

  if kernel.ops.len > int(MaxKernelOps):
    result.add(makeIssue(
      "KERN002",
      "Kernel node count " & $kernel.ops.len & " exceeds limit " & $MaxKernelOps & " at node index " & $MaxKernelOps & ".",
      "Simplify the expression or split it so the kernel graph has at most " & $MaxKernelOps & " instructions.",
      kernel.id,
      sanitizeSpan(kernel.ops[int(MaxKernelOps)].source)
    ))

  let checkLimit = min(kernel.ops.len, int(MaxKernelOps))
  for i in 0 ..< checkLimit:
    let ins = kernel.ops[i]
    let sp = sanitizeSpan(ins.source)

    if ins.source.line < 0'i32 or ins.source.column < 0'i32:
      result.add(makeIssue(
        "KERN002",
        "Node " & $i & " has negative source span coordinates (line=" & $ins.source.line &
        ", column=" & $ins.source.column & "); expected nonnegative values.",
        "Use 1-based source coordinates or (0, 0) for generated nodes.",
        kernel.id,
        sp
      ))

    case ins.op
    of Op.inputX, Op.inputY, Op.inputZ, Op.inputT:
      if ins.a != -1'i32 or ins.b != -1'i32:
        result.add(makeIssue(
          "KERN002",
          "Node " & $i & " (" & $ins.op & ") has operands (a=" & $ins.a & ", b=" & $ins.b &
          "); input ops require a=-1 and b=-1.",
          "Set both unused operands a and b to -1 for input instructions.",
          kernel.id,
          sp
        ))
      if not isZero32(ins.k):
        result.add(makeIssue(
          "KERN002",
          "Node " & $i & " (" & $ins.op & ") has non-zero constant k=" & $ins.k &
          "; non-literal ops require k=0.0.",
          "Set k to 0.0'f32 for all non-literal instructions.",
          kernel.id,
          sp
        ))
    of Op.literal:
      if ins.a != -1'i32 or ins.b != -1'i32:
        result.add(makeIssue(
          "KERN002",
          "Node " & $i & " (literal) has operands (a=" & $ins.a & ", b=" & $ins.b &
          "); literal ops require a=-1 and b=-1.",
          "Set both unused operands a and b to -1 for literal instructions.",
          kernel.id,
          sp
        ))
      if not isFinite32(ins.k):
        result.add(makeIssue(
          "KERN002",
          "Node " & $i & " (literal) has non-finite constant k=" & $ins.k &
          "; expected a finite float32.",
          "Replace NaN/Inf constants with finite float32 literals.",
          kernel.id,
          sp
        ))
    of Op.add, Op.sub, Op.mul:
      if ins.a < 0'i32 or ins.a >= int32(i):
        result.add(makeIssue(
          "KERN002",
          "Node " & $i & " (" & $ins.op & ") has invalid operand a=" & $ins.a &
          "; expected 0 <= a < " & $i & ".",
          "Ensure operand a refers to a strictly earlier node index in topological order.",
          kernel.id,
          sp
        ))
      if ins.b < 0'i32 or ins.b >= int32(i):
        result.add(makeIssue(
          "KERN002",
          "Node " & $i & " (" & $ins.op & ") has invalid operand b=" & $ins.b &
          "; expected 0 <= b < " & $i & ".",
          "Ensure operand b refers to a strictly earlier node index in topological order.",
          kernel.id,
          sp
        ))
      if not isZero32(ins.k):
        result.add(makeIssue(
          "KERN002",
          "Node " & $i & " (" & $ins.op & ") has non-zero constant k=" & $ins.k &
          "; non-literal ops require k=0.0.",
          "Set k to 0.0'f32 for arithmetic instructions.",
          kernel.id,
          sp
        ))

# ---------------------------------------------------------------------------
# Internal finite checks & evaluation kernels
# ---------------------------------------------------------------------------

const AxisNames = ["x", "y", "z", "t"]
const JetLaneNames = ["value", "dx", "dy", "dz", "dt"]

func formatVec4(v: Vec4): string =
  "(" & $v[0] & ", " & $v[1] & ", " & $v[2] & ", " & $v[3] & ")"

func checkFiniteInput(kernel: Kernel, xyzt: Vec4): seq[Issue] =
  result = @[]
  for axis in 0 .. 3:
    if not isFinite32(xyzt[axis]):
      result.add(makeIssue(
        "NUM001",
        "Non-finite input at sample " & formatVec4(xyzt) & " lane " & AxisNames[axis] &
        ": expected finite float32, observed " & $xyzt[axis] & " (tolerance: finite).",
        "Supply finite float32 coordinates for (x, y, z, t).",
        kernel.id,
        if kernel.ops.len > 0: kernel.ops[^1].source else: Span()
      ))

func isFiniteJet(j: Jet): bool {.inline.} =
  isFinite32(j.value) and
  isFinite32(j.d[0]) and isFinite32(j.d[1]) and
  isFinite32(j.d[2]) and isFinite32(j.d[3])

proc evalJetUnchecked(kernel: Kernel, xyzt: Vec4, jets: var seq[Jet]): Report[Jet] =
  let n = kernel.ops.len
  if jets.len < n:
    jets.setLen(n)

  for i in 0 ..< n:
    let ins = kernel.ops[i]
    case ins.op
    of Op.inputX:
      jets[i] = Jet(value: xyzt[0], d: [1.0'f32, 0.0'f32, 0.0'f32, 0.0'f32])
    of Op.inputY:
      jets[i] = Jet(value: xyzt[1], d: [0.0'f32, 1.0'f32, 0.0'f32, 0.0'f32])
    of Op.inputZ:
      jets[i] = Jet(value: xyzt[2], d: [0.0'f32, 0.0'f32, 1.0'f32, 0.0'f32])
    of Op.inputT:
      jets[i] = Jet(value: xyzt[3], d: [0.0'f32, 0.0'f32, 0.0'f32, 1.0'f32])
    of Op.literal:
      jets[i] = Jet(value: ins.k, d: [0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32])
    of Op.add:
      let va = jets[ins.a]
      let vb = jets[ins.b]
      jets[i] = Jet(
        value: va.value + vb.value,
        d: [
          va.d[0] + vb.d[0],
          va.d[1] + vb.d[1],
          va.d[2] + vb.d[2],
          va.d[3] + vb.d[3]
        ]
      )
    of Op.sub:
      let va = jets[ins.a]
      let vb = jets[ins.b]
      jets[i] = Jet(
        value: va.value - vb.value,
        d: [
          va.d[0] - vb.d[0],
          va.d[1] - vb.d[1],
          va.d[2] - vb.d[2],
          va.d[3] - vb.d[3]
        ]
      )
    of Op.mul:
      let va = jets[ins.a]
      let vb = jets[ins.b]
      jets[i] = Jet(
        value: va.value * vb.value,
        d: [
          vb.value * va.d[0] + va.value * vb.d[0],
          vb.value * va.d[1] + va.value * vb.d[1],
          vb.value * va.d[2] + va.value * vb.d[2],
          vb.value * va.d[3] + va.value * vb.d[3]
        ]
      )

  let res = jets[n - 1]
  if not isFiniteJet(res):
    # Locate the first node where non-finiteness appeared for localized diagnostics.
    var offender = n - 1
    var lane = 0
    var badVal = res.value
    for i in 0 ..< n:
      if not isFinite32(jets[i].value):
        offender = i
        lane = 0
        badVal = jets[i].value
        break
      var foundLane = false
      for k in 0 .. 3:
        if not isFinite32(jets[i].d[k]):
          offender = i
          lane = k + 1
          badVal = jets[i].d[k]
          foundLane = true
          break
      if foundLane:
        break
    return Report[Jet](issues: @[makeIssue(
      "NUM001",
      "Non-finite kernel output at sample " & formatVec4(xyzt) &
      " node v" & $offender & " (" & $kernel.ops[offender].op & ") lane " & JetLaneNames[lane] &
      ": expected finite float32, observed " & $badVal & " (tolerance: finite).",
      "Keep sample coordinates and intermediate products within finite float32 range.",
      kernel.id,
      kernel.ops[offender].source
    )])

  Report[Jet](value: res, issues: @[])

proc evalValueUnchecked(kernel: Kernel, xyzt: Vec4, vals: var seq[float32]): Report[float32] =
  let n = kernel.ops.len
  if vals.len < n:
    vals.setLen(n)

  for i in 0 ..< n:
    let ins = kernel.ops[i]
    case ins.op
    of Op.inputX:
      vals[i] = xyzt[0]
    of Op.inputY:
      vals[i] = xyzt[1]
    of Op.inputZ:
      vals[i] = xyzt[2]
    of Op.inputT:
      vals[i] = xyzt[3]
    of Op.literal:
      vals[i] = ins.k
    of Op.add:
      vals[i] = vals[ins.a] + vals[ins.b]
    of Op.sub:
      vals[i] = vals[ins.a] - vals[ins.b]
    of Op.mul:
      vals[i] = vals[ins.a] * vals[ins.b]

  let res = vals[n - 1]
  if not isFinite32(res):
    var offender = n - 1
    var badVal = res
    for i in 0 ..< n:
      if not isFinite32(vals[i]):
        offender = i
        badVal = vals[i]
        break
    return Report[float32](issues: @[makeIssue(
      "NUM001",
      "Non-finite kernel primal value at sample " & formatVec4(xyzt) &
      " node v" & $offender & " (" & $kernel.ops[offender].op & ") lane value" &
      ": expected finite float32, observed " & $badVal & " (tolerance: finite).",
      "Keep sample coordinates and intermediate products within finite float32 range.",
      kernel.id,
      kernel.ops[offender].source
    )])

  Report[float32](value: res, issues: @[])

# ---------------------------------------------------------------------------
# Port 2: evaluate (contracts/ports.nim Evaluate) + value-only & batch paths
# ---------------------------------------------------------------------------

proc evaluate*(kernel: Kernel, xyzt: Vec4): Report[Jet] =
  ## Validates kernel, checks finite inputs, and evaluates primal value + 4 partials
  ## in (dx, dy, dz, dt) order using forward-mode AD in float32.
  let valIssues = validate(kernel)
  if hasErrors(valIssues):
    return Report[Jet](issues: valIssues)

  let inIssues = checkFiniteInput(kernel, xyzt)
  if hasErrors(inIssues):
    return Report[Jet](issues: inIssues)

  var jets = newSeq[Jet](kernel.ops.len)
  evalJetUnchecked(kernel, xyzt, jets)

proc evaluateValue*(kernel: Kernel, xyzt: Vec4): Report[float32] =
  ## Validates kernel, checks finite inputs, and evaluates only the primal float32 value
  ## without propagating derivatives (used for value-only vs derivative cost comparison).
  let valIssues = validate(kernel)
  if hasErrors(valIssues):
    return Report[float32](issues: valIssues)

  let inIssues = checkFiniteInput(kernel, xyzt)
  if hasErrors(inIssues):
    return Report[float32](issues: inIssues)

  var vals = newSeq[float32](kernel.ops.len)
  evalValueUnchecked(kernel, xyzt, vals)

proc evaluateBatch*(kernel: Kernel, inputs: openArray[Vec4]): Report[seq[Jet]] =
  ## Validates kernel once and evaluates a batch of samples with forward-mode AD.
  let valIssues = validate(kernel)
  if hasErrors(valIssues):
    return Report[seq[Jet]](issues: valIssues)

  var outputs = newSeq[Jet](inputs.len)
  if inputs.len == 0:
    return Report[seq[Jet]](value: outputs, issues: @[])

  var jets = newSeq[Jet](kernel.ops.len)
  for idx in 0 ..< inputs.len:
    let p = inputs[idx]
    let inIssues = checkFiniteInput(kernel, p)
    if hasErrors(inIssues):
      return Report[seq[Jet]](issues: inIssues)
    let r = evalJetUnchecked(kernel, p, jets)
    if hasErrors(r.issues):
      return Report[seq[Jet]](issues: r.issues)
    outputs[idx] = r.value

  Report[seq[Jet]](value: outputs, issues: @[])

proc evaluateValueBatch*(kernel: Kernel, inputs: openArray[Vec4]): Report[seq[float32]] =
  ## Validates kernel once and evaluates primal values only for a batch of samples.
  let valIssues = validate(kernel)
  if hasErrors(valIssues):
    return Report[seq[float32]](issues: valIssues)

  var outputs = newSeq[float32](inputs.len)
  if inputs.len == 0:
    return Report[seq[float32]](value: outputs, issues: @[])

  var vals = newSeq[float32](kernel.ops.len)
  for idx in 0 ..< inputs.len:
    let p = inputs[idx]
    let inIssues = checkFiniteInput(kernel, p)
    if hasErrors(inIssues):
      return Report[seq[float32]](issues: inIssues)
    let r = evalValueUnchecked(kernel, p, vals)
    if hasErrors(r.issues):
      return Report[seq[float32]](issues: r.issues)
    outputs[idx] = r.value

  Report[seq[float32]](value: outputs, issues: @[])

# ---------------------------------------------------------------------------
# Normal and signed normal speed helper (SPEC §7.2)
# ---------------------------------------------------------------------------

proc normalAndSpeed*(j: Jet, gradEps: float32 = 1e-7'f32,
                     subject: Id = Id(""), source: Span = Span()): Report[NormalSpeed] =
  ## Computes outward unit normal normalize(g) and signed normal speed -Ft / |g|
  ## from a Jet. Reports MATH001 when spatial gradient magnitude <= gradEps.
  if not isFinite32(gradEps) or gradEps <= 0.0'f32:
    return Report[NormalSpeed](issues: @[makeIssue(
      "MATH001",
      "normalAndSpeed received invalid gradEps=" & $gradEps & "; expected finite positive threshold.",
      "Pass a positive finite gradient threshold (default 1e-7'f32).",
      subject,
      source
    )])

  if not isFiniteJet(j):
    return Report[NormalSpeed](issues: @[makeIssue(
      "NUM001",
      "normalAndSpeed received non-finite Jet (value=" & $j.value & ", d=" & formatVec4(j.d) & ").",
      "Ensure kernel evaluation succeeds with finite outputs before computing surface normal.",
      subject,
      source
    )])

  let gx = float64(j.d[0])
  let gy = float64(j.d[1])
  let gz = float64(j.d[2])
  let gt = float64(j.d[3])
  let gLen = sqrt(gx * gx + gy * gy + gz * gz)

  if not isFinite64(gLen) or gLen <= float64(gradEps):
    return Report[NormalSpeed](issues: @[makeIssue(
      "MATH001",
      "Invalid normal in normalAndSpeed: spatial gradient magnitude " & $gLen &
      " is at or below threshold " & $gradEps & " (degenerate/zero gradient).",
      "Evaluate normals away from critical points where grad F = 0 (e.g., sphere center).",
      subject,
      source
    )])

  let nx = float32(gx / gLen)
  let ny = float32(gy / gLen)
  let nz = float32(gz / gLen)
  let sp = float32(-gt / gLen)
  let gl = float32(gLen)

  if not (isFinite32(nx) and isFinite32(ny) and isFinite32(nz) and isFinite32(sp) and isFinite32(gl)):
    return Report[NormalSpeed](issues: @[makeIssue(
      "NUM001",
      "normalAndSpeed produced non-finite normalized output for gradient magnitude " & $gLen & ".",
      "Check field scaling and inputs to keep normal and speed within finite float32 range.",
      subject,
      source
    )])

  Report[NormalSpeed](
    value: NormalSpeed(normal: [nx, ny, nz], speed: sp, gradLength: gl),
    issues: @[]
  )

# ---------------------------------------------------------------------------
# Plain typed builder API (SPEC §7.1)
# ---------------------------------------------------------------------------

proc initKernelBuilder*(id: string): KernelBuilder =
  KernelBuilder(id: Id(id), ops: @[], issues: @[])

proc initKernelBuilder*(id: Id): KernelBuilder =
  KernelBuilder(id: id, ops: @[], issues: @[])

proc emitNode(b: var KernelBuilder, ins: Instr): NodeRef =
  let idx = int32(b.ops.len)
  b.ops.add(ins)
  NodeRef(idx)

proc inputX*(b: var KernelBuilder, source: Span): NodeRef =
  b.emitNode(Instr(op: Op.inputX, a: -1'i32, b: -1'i32, k: 0.0'f32, source: sanitizeSpan(source)))

proc inputY*(b: var KernelBuilder, source: Span): NodeRef =
  b.emitNode(Instr(op: Op.inputY, a: -1'i32, b: -1'i32, k: 0.0'f32, source: sanitizeSpan(source)))

proc inputZ*(b: var KernelBuilder, source: Span): NodeRef =
  b.emitNode(Instr(op: Op.inputZ, a: -1'i32, b: -1'i32, k: 0.0'f32, source: sanitizeSpan(source)))

proc inputT*(b: var KernelBuilder, source: Span): NodeRef =
  b.emitNode(Instr(op: Op.inputT, a: -1'i32, b: -1'i32, k: 0.0'f32, source: sanitizeSpan(source)))

proc lit*(b: var KernelBuilder, value: float32, source: Span): NodeRef =
  b.emitNode(Instr(op: Op.literal, a: -1'i32, b: -1'i32, k: value, source: sanitizeSpan(source)))

proc add*(b: var KernelBuilder, a, c: NodeRef, source: Span): NodeRef =
  b.emitNode(Instr(op: Op.add, a: int32(a), b: int32(c), k: 0.0'f32, source: sanitizeSpan(source)))

proc sub*(b: var KernelBuilder, a, c: NodeRef, source: Span): NodeRef =
  b.emitNode(Instr(op: Op.sub, a: int32(a), b: int32(c), k: 0.0'f32, source: sanitizeSpan(source)))

proc mul*(b: var KernelBuilder, a, c: NodeRef, source: Span): NodeRef =
  b.emitNode(Instr(op: Op.mul, a: int32(a), b: int32(c), k: 0.0'f32, source: sanitizeSpan(source)))

proc neg*(b: var KernelBuilder, a: NodeRef, source: Span): NodeRef =
  ## Lowers unary negation as 0.0'f32 - a per SPEC §7.1.
  let sp = sanitizeSpan(source)
  let zero = b.lit(0.0'f32, sp)
  b.sub(zero, a, sp)

template inputX*(b: var KernelBuilder): NodeRef =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    inputX(b, makeSpan(info.filename, info.line, info.column))

template inputY*(b: var KernelBuilder): NodeRef =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    inputY(b, makeSpan(info.filename, info.line, info.column))

template inputZ*(b: var KernelBuilder): NodeRef =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    inputZ(b, makeSpan(info.filename, info.line, info.column))

template inputT*(b: var KernelBuilder): NodeRef =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    inputT(b, makeSpan(info.filename, info.line, info.column))

template lit*(b: var KernelBuilder, value: float32): NodeRef =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    lit(b, value, makeSpan(info.filename, info.line, info.column))

template add*(b: var KernelBuilder, a, c: NodeRef): NodeRef =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    add(b, a, c, makeSpan(info.filename, info.line, info.column))

template sub*(b: var KernelBuilder, a, c: NodeRef): NodeRef =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    sub(b, a, c, makeSpan(info.filename, info.line, info.column))

template mul*(b: var KernelBuilder, a, c: NodeRef): NodeRef =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    mul(b, a, c, makeSpan(info.filename, info.line, info.column))

template neg*(b: var KernelBuilder, a: NodeRef): NodeRef =
  block:
    let info = instantiationInfo(index = -1, fullPaths = true)
    neg(b, a, makeSpan(info.filename, info.line, info.column))

proc toKernel*(b: KernelBuilder): Kernel =
  Kernel(id: b.id, ops: b.ops)

proc finish*(b: KernelBuilder): Report[Kernel] =
  let k = b.toKernel()
  var allIssues = b.issues
  let valIssues = validate(k)
  for iss in valIssues:
    allIssues.add(iss)
  if hasErrors(allIssues):
    return Report[Kernel](issues: allIssues)
  Report[Kernel](value: k, issues: allIssues)

# ---------------------------------------------------------------------------
# Minimal restricted `field` macro (SPEC §7.1)
# ---------------------------------------------------------------------------

proc nodeSpan(n: NimNode): Span {.compileTime.} =
  let info = lineInfoObj(n)
  makeSpan(info.filename, info.line, info.column)

proc rejectKern001(n: NimNode, detail: string) {.compileTime.} =
  let sp = nodeSpan(n)
  macros.error("KERN001 [" & formatSpan(sp) & "]: " & detail, n)

proc rejectKern002(n: NimNode, detail: string) {.compileTime.} =
  let sp = nodeSpan(n)
  macros.error("KERN002 [" & formatSpan(sp) & "]: " & detail, n)

proc lowerAst(n: NimNode, ops: var seq[Instr]): int32 {.compileTime.} =
  case n.kind
  of nnkPar:
    if n.len != 1:
      rejectKern001(n, "tuples or empty parentheses are not allowed; expected a single parenthesized scalar expression")
    return lowerAst(n[0], ops)

  of nnkIdent:
    let name = n.strVal
    let sp = nodeSpan(n)
    if name == "x":
      ops.add(Instr(op: Op.inputX, a: -1'i32, b: -1'i32, k: 0.0'f32, source: sp))
    elif name == "y":
      ops.add(Instr(op: Op.inputY, a: -1'i32, b: -1'i32, k: 0.0'f32, source: sp))
    elif name == "z":
      ops.add(Instr(op: Op.inputZ, a: -1'i32, b: -1'i32, k: 0.0'f32, source: sp))
    elif name == "t":
      ops.add(Instr(op: Op.inputT, a: -1'i32, b: -1'i32, k: 0.0'f32, source: sp))
    else:
      rejectKern001(n, "captured or unknown variable '" & name & "' is not allowed (only x, y, z, t are permitted)")
    return int32(ops.len - 1)

  of nnkFloat32Lit, nnkFloatLit:
    let raw = n.floatVal
    if not isFinite64(raw) or abs(raw) > MaxFiniteFloat32:
      rejectKern002(n, "non-finite float32 literal '" & $raw & "' (must be finite in float32)")
    let v = float32(raw)
    if not isFinite32(v):
      rejectKern002(n, "non-finite float32 literal '" & $raw & "' (must be finite in float32)")
    ops.add(Instr(op: Op.literal, a: -1'i32, b: -1'i32, k: v, source: nodeSpan(n)))
    return int32(ops.len - 1)

  of nnkFloat64Lit, nnkFloat128Lit:
    rejectKern001(n, "float64/float128 literal '" & repr(n) & "' is not allowed (use a finite float32 literal)")

  of nnkIntLit .. nnkUInt64Lit:
    rejectKern001(n, "implicit integer conversion/literal '" & repr(n) & "' is not allowed (use an explicit float32 literal like " & repr(n) & ".0'f32)")

  of nnkPrefix:
    if n.len == 2 and n[0].kind == nnkIdent and n[0].strVal == "-":
      let sp = nodeSpan(n)
      let zeroIdx = int32(ops.len)
      ops.add(Instr(op: Op.literal, a: -1'i32, b: -1'i32, k: 0.0'f32, source: sp))
      let rhsIdx = lowerAst(n[1], ops)
      ops.add(Instr(op: Op.sub, a: zeroIdx, b: rhsIdx, k: 0.0'f32, source: sp))
      return int32(ops.len - 1)
    let opName = if n.len > 0: repr(n[0]) else: "<prefix>"
    rejectKern001(n, "unsupported unary operator '" & opName & "' (only unary '-' is allowed)")

  of nnkInfix:
    if n.len == 3 and n[0].kind == nnkIdent:
      let opName = n[0].strVal
      var opKind: Op
      if opName == "+":
        opKind = Op.add
      elif opName == "-":
        opKind = Op.sub
      elif opName == "*":
        opKind = Op.mul
      else:
        rejectKern001(n, "unsupported binary operator '" & opName & "' (only +, -, * are allowed)")
      let lhsIdx = lowerAst(n[1], ops)
      let rhsIdx = lowerAst(n[2], ops)
      ops.add(Instr(op: opKind, a: lhsIdx, b: rhsIdx, k: 0.0'f32, source: nodeSpan(n)))
      return int32(ops.len - 1)
    rejectKern001(n, "unsupported infix operator '" & repr(n) & "'")

  of nnkCall, nnkCommand, nnkCallStrLit:
    let callee = if n.len > 0: repr(n[0]) else: repr(n)
    rejectKern001(n, "function calls are not allowed in kernel expressions (found call '" & callee & "')")

  of nnkBracketExpr:
    rejectKern001(n, "indexing '[...]' is not allowed in kernel expressions (found '" & repr(n) & "')")

  of nnkAsgn, nnkVarSection, nnkLetSection, nnkConstSection:
    rejectKern001(n, "mutation/assignment is not allowed in kernel expressions (found '" & repr(n) & "')")

  of nnkForStmt, nnkWhileStmt:
    rejectKern001(n, "runtime loops are not allowed in kernel expressions (found '" & $n.kind & "')")

  of nnkAddr, nnkDerefExpr, nnkPtrTy, nnkRefTy, nnkHiddenAddr, nnkHiddenDeref:
    rejectKern001(n, "pointers and addresses are not allowed in kernel expressions (found '" & repr(n) & "')")

  of nnkDotExpr:
    rejectKern001(n, "field/method access '.' is not allowed in kernel expressions (found '" & repr(n) & "')")

  else:
    rejectKern001(n, "unsupported syntax '" & $n.kind & "' ('" & repr(n) & "') outside the restricted G3 kernel subset")

proc opToIdent(op: Op): NimNode {.compileTime.} =
  case op
  of Op.inputX: bindSym("inputX")
  of Op.inputY: bindSym("inputY")
  of Op.inputZ: bindSym("inputZ")
  of Op.inputT: bindSym("inputT")
  of Op.literal: bindSym("literal")
  of Op.add: bindSym("add")
  of Op.sub: bindSym("sub")
  of Op.mul: bindSym("mul")

macro field*(id: static[string], expr: untyped): Kernel =
  ## Parses a restricted scalar expression over (x, y, z, t) without executing
  ## arbitrary Nim code, lowering directly to a validated Kernel record with source spans.
  if id.len == 0:
    rejectKern002(expr, "kernel id must be non-empty")

  var ops: seq[Instr] = @[]
  discard lowerAst(expr, ops)

  if ops.len == 0:
    rejectKern002(expr, "empty kernel expression")
  if ops.len > int(MaxKernelOps):
    rejectKern002(expr, "kernel expression expanded to " & $ops.len & " ops, exceeding limit " & $MaxKernelOps)

  let kernelSym = bindSym("Kernel")
  let idSym = bindSym("Id")
  let instrSym = bindSym("Instr")
  let spanSym = bindSym("Span")

  var opsLit = newNimNode(nnkBracket)
  for ins in ops:
    let spanNode = nnkObjConstr.newTree(
      spanSym,
      nnkExprColonExpr.newTree(ident("path"), newLit(ins.source.path)),
      nnkExprColonExpr.newTree(ident("line"), newLit(ins.source.line)),
      nnkExprColonExpr.newTree(ident("column"), newLit(ins.source.column))
    )
    let instrNode = nnkObjConstr.newTree(
      instrSym,
      nnkExprColonExpr.newTree(ident("op"), opToIdent(ins.op)),
      nnkExprColonExpr.newTree(ident("a"), newLit(ins.a)),
      nnkExprColonExpr.newTree(ident("b"), newLit(ins.b)),
      nnkExprColonExpr.newTree(ident("k"), newLit(ins.k)),
      nnkExprColonExpr.newTree(ident("source"), spanNode)
    )
    opsLit.add(instrNode)

  let opsSeq = nnkPrefix.newTree(ident("@"), opsLit)
  result = nnkObjConstr.newTree(
    kernelSym,
    nnkExprColonExpr.newTree(ident("id"), nnkCall.newTree(idSym, newLit(id))),
    nnkExprColonExpr.newTree(ident("ops"), opsSeq)
  )

# ---------------------------------------------------------------------------
# Runtime restricted expression parser (for structured KERN001 diagnostics)
# ---------------------------------------------------------------------------

type
  TokKind = enum
    tkEof, tkIdent, tkFloat32, tkInt, tkPlus, tkMinus, tkStar, tkLParen, tkRParen, tkInvalid

  Token = object
    kind: TokKind
    text: string
    fval: float32
    line, col: int32
    invalidReason: string

  ExprParser = object
    id: Id
    srcPath: string
    tokens: seq[Token]
    pos: int
    ops: seq[Instr]
    issues: seq[Issue]

proc tokenizeFieldExpr(src: string, baseLine, baseCol: int32): seq[Token] =
  result = @[]
  var i = 0
  var line = baseLine
  var col = baseCol

  while i < src.len:
    let ch = src[i]
    if ch in {' ', '\t', '\r'}:
      inc i
      inc col
      continue
    if ch == '\n':
      inc i
      inc line
      col = 1'i32
      continue

    let startLine = line
    let startCol = col

    if ch == '+':
      if i + 1 < src.len and src[i + 1] == '=':
        result.add(Token(kind: tkInvalid, text: "+=", line: startLine, col: startCol,
                         invalidReason: "mutation operator '+=' is not allowed"))
        inc i, 2; inc col, 2
      else:
        result.add(Token(kind: tkPlus, text: "+", line: startLine, col: startCol))
        inc i; inc col
    elif ch == '-':
      if i + 1 < src.len and src[i + 1] == '=':
        result.add(Token(kind: tkInvalid, text: "-=", line: startLine, col: startCol,
                         invalidReason: "mutation operator '-=' is not allowed"))
        inc i, 2; inc col, 2
      else:
        result.add(Token(kind: tkMinus, text: "-", line: startLine, col: startCol))
        inc i; inc col
    elif ch == '*':
      if i + 1 < src.len and src[i + 1] == '*':
        result.add(Token(kind: tkInvalid, text: "**", line: startLine, col: startCol,
                         invalidReason: "unsupported operator '**' (only +, -, * are allowed)"))
        inc i, 2; inc col, 2
      elif i + 1 < src.len and src[i + 1] == '=':
        result.add(Token(kind: tkInvalid, text: "*=", line: startLine, col: startCol,
                         invalidReason: "mutation operator '*=' is not allowed"))
        inc i, 2; inc col, 2
      else:
        result.add(Token(kind: tkStar, text: "*", line: startLine, col: startCol))
        inc i; inc col
    elif ch == '(':
      result.add(Token(kind: tkLParen, text: "(", line: startLine, col: startCol))
      inc i; inc col
    elif ch == ')':
      result.add(Token(kind: tkRParen, text: ")", line: startLine, col: startCol))
      inc i; inc col
    elif ch == '/':
      result.add(Token(kind: tkInvalid, text: "/", line: startLine, col: startCol,
                       invalidReason: "division operator '/' is not allowed in G3 kernel expressions"))
      inc i; inc col
    elif ch == '=':
      result.add(Token(kind: tkInvalid, text: "=", line: startLine, col: startCol,
                       invalidReason: "mutation/assignment '=' is not allowed in kernel expressions"))
      inc i; inc col
    elif ch == '[' or ch == ']':
      result.add(Token(kind: tkInvalid, text: $ch, line: startLine, col: startCol,
                       invalidReason: "indexing/pointer syntax '" & $ch & "' is not allowed in kernel expressions"))
      inc i; inc col
    elif ch in {'a'..'z', 'A'..'Z', '_'}:
      let start = i
      while i < src.len and src[i] in {'a'..'z', 'A'..'Z', '0'..'9', '_'}:
        inc i; inc col
      let word = src[start ..< i]
      result.add(Token(kind: tkIdent, text: word, line: startLine, col: startCol))
    elif ch in {'0'..'9'}:
      let start = i
      var hasDot = false
      var hasExp = false
      while i < src.len and src[i] in {'0'..'9'}:
        inc i; inc col
      if i < src.len and src[i] == '.':
        hasDot = true
        inc i; inc col
        while i < src.len and src[i] in {'0'..'9'}:
          inc i; inc col
      if i < src.len and src[i] in {'e', 'E'}:
        hasExp = true
        inc i; inc col
        if i < src.len and src[i] in {'+', '-'}:
          inc i; inc col
        while i < src.len and src[i] in {'0'..'9'}:
          inc i; inc col
      let numPart = src[start ..< i]
      var suffix = ""
      if i < src.len and src[i] == '\'':
        let sufStart = i
        inc i; inc col
        while i < src.len and src[i] in {'a'..'z', 'A'..'Z', '0'..'9'}:
          inc i; inc col
        suffix = src[sufStart ..< i]
      let fullText = numPart & suffix
      if suffix.len > 0 and suffix != "'f32":
        result.add(Token(kind: tkInvalid, text: fullText, line: startLine, col: startCol,
                         invalidReason: "literal suffix '" & suffix & "' is not allowed (use 'f32)"))
      elif not hasDot and not hasExp and suffix != "'f32":
        result.add(Token(kind: tkInt, text: fullText, line: startLine, col: startCol))
      else:
        try:
          let parsed = parseFloat(numPart)
          if not isFinite64(parsed) or abs(parsed) > MaxFiniteFloat32:
            result.add(Token(kind: tkInvalid, text: fullText, line: startLine, col: startCol,
                             invalidReason: "non-finite float32 literal '" & fullText & "'"))
          else:
            let f32 = float32(parsed)
            if not isFinite32(f32):
              result.add(Token(kind: tkInvalid, text: fullText, line: startLine, col: startCol,
                               invalidReason: "non-finite float32 literal '" & fullText & "'"))
            else:
              result.add(Token(kind: tkFloat32, text: fullText, fval: f32, line: startLine, col: startCol))
        except ValueError:
          result.add(Token(kind: tkInvalid, text: fullText, line: startLine, col: startCol,
                           invalidReason: "malformed float32 literal '" & fullText & "'"))
    else:
      result.add(Token(kind: tkInvalid, text: $ch, line: startLine, col: startCol,
                       invalidReason: "unsupported character/operator '" & $ch & "' in kernel expression"))
      inc i; inc col

  result.add(Token(kind: tkEof, text: "<eof>", line: line, col: col))

proc curTok(p: ExprParser): Token {.inline.} =
  p.tokens[p.pos]

proc tokSpan(p: ExprParser, t: Token): Span {.inline.} =
  Span(path: p.srcPath, line: t.line, column: t.col)

proc failTok(p: var ExprParser, t: Token, code, msg, hint: string): int32 =
  if p.issues.len == 0:
    p.issues.add(makeIssue(code, msg, hint, p.id, p.tokSpan(t)))
  -1'i32

proc parseExpr(p: var ExprParser): int32

proc parsePrimary(p: var ExprParser): int32 =
  let t = p.curTok()
  case t.kind
  of tkLParen:
    inc p.pos
    if p.curTok().kind == tkRParen:
      return p.failTok(t, "KERN001", "Empty parentheses '()' are not allowed in kernel expressions.",
                       "Supply a scalar expression inside parentheses.")
    let inner = p.parseExpr()
    if inner < 0:
      return -1'i32
    if p.curTok().kind != tkRParen:
      let got = p.curTok()
      if got.kind == tkInvalid:
        return p.failTok(got, "KERN001", got.invalidReason & ".",
                         "Use only x, y, z, t, finite float32 literals, parentheses, unary -, and +, -, *.")
      return p.failTok(got, "KERN001", "Expected ')' to close parenthesized expression, found '" & got.text & "'.",
                       "Check parentheses and supported binary operators (+, -, *).")
    inc p.pos
    inner

  of tkFloat32:
    inc p.pos
    p.ops.add(Instr(op: Op.literal, a: -1'i32, b: -1'i32, k: t.fval, source: p.tokSpan(t)))
    int32(p.ops.len - 1)

  of tkInt:
    p.failTok(t, "KERN001",
      "Implicit integer conversion/literal '" & t.text & "' is not allowed in kernel expressions.",
      "Write an explicit float32 literal such as " & t.text & ".0'f32.")

  of tkIdent:
    inc p.pos
    if t.text in ["for", "while"]:
      return p.failTok(t, "KERN001",
        "Runtime loop keyword '" & t.text & "' is not allowed in kernel expressions.",
        "Express the field as a closed-form acyclic scalar expression without loops.")
    if t.text in ["var", "let", "const"]:
      return p.failTok(t, "KERN001",
        "Declaration/mutation keyword '" & t.text & "' is not allowed in kernel expressions.",
        "Use a pure scalar expression over x, y, z, t.")
    if t.text == "addr":
      return p.failTok(t, "KERN001",
        "Pointer/address operator 'addr' is not allowed in kernel expressions.",
        "Remove pointer operations from the kernel expression.")
    if p.curTok().kind == tkLParen:
      return p.failTok(t, "KERN001",
        "Function call '" & t.text & "(...)' is not allowed in G3 kernel expressions.",
        "Use only +, -, *, unary -, parentheses, x, y, z, t, and finite float32 literals.")
    if p.curTok().kind == tkInvalid and p.curTok().text == "[":
      return p.failTok(p.curTok(), "KERN001",
        "Indexing '" & t.text & "[...]' is not allowed in kernel expressions.",
        "Remove indexing and use scalar inputs x, y, z, t directly.")
    let sp = p.tokSpan(t)
    if t.text == "x":
      p.ops.add(Instr(op: Op.inputX, a: -1'i32, b: -1'i32, k: 0.0'f32, source: sp))
    elif t.text == "y":
      p.ops.add(Instr(op: Op.inputY, a: -1'i32, b: -1'i32, k: 0.0'f32, source: sp))
    elif t.text == "z":
      p.ops.add(Instr(op: Op.inputZ, a: -1'i32, b: -1'i32, k: 0.0'f32, source: sp))
    elif t.text == "t":
      p.ops.add(Instr(op: Op.inputT, a: -1'i32, b: -1'i32, k: 0.0'f32, source: sp))
    else:
      return p.failTok(t, "KERN001",
        "Captured or unknown variable '" & t.text & "' is not allowed (only x, y, z, t are permitted).",
        "Replace '" & t.text & "' with x, y, z, t or a finite float32 literal.")
    int32(p.ops.len - 1)

  of tkInvalid:
    let code = if t.invalidReason.startsWith("non-finite"): "KERN002" else: "KERN001"
    p.failTok(t, code, t.invalidReason & ".",
      "Restrict kernel expressions to x, y, z, t, finite float32 literals, parentheses, unary -, and +, -, *.")

  else:
    p.failTok(t, "KERN001",
      "Unexpected token '" & t.text & "' while parsing kernel expression.",
      "Expected x, y, z, t, a finite float32 literal, unary '-', or '('.")

proc parseUnary(p: var ExprParser): int32 =
  let t = p.curTok()
  if t.kind == tkMinus:
    inc p.pos
    let sp = p.tokSpan(t)
    let zeroIdx = int32(p.ops.len)
    p.ops.add(Instr(op: Op.literal, a: -1'i32, b: -1'i32, k: 0.0'f32, source: sp))
    let rhs = p.parseUnary()
    if rhs < 0:
      return -1'i32
    p.ops.add(Instr(op: Op.sub, a: zeroIdx, b: rhs, k: 0.0'f32, source: sp))
    return int32(p.ops.len - 1)
  if t.kind == tkPlus:
    return p.failTok(t, "KERN001",
      "Unsupported unary operator '+' (only unary '-' is allowed).",
      "Remove the leading unary '+'.")
  p.parsePrimary()

proc parseMul(p: var ExprParser): int32 =
  var lhs = p.parseUnary()
  if lhs < 0:
    return -1'i32
  while p.curTok().kind == tkStar:
    let opTok = p.curTok()
    inc p.pos
    let rhs = p.parseUnary()
    if rhs < 0:
      return -1'i32
    p.ops.add(Instr(op: Op.mul, a: lhs, b: rhs, k: 0.0'f32, source: p.tokSpan(opTok)))
    lhs = int32(p.ops.len - 1)
  lhs

proc parseExpr(p: var ExprParser): int32 =
  var lhs = p.parseMul()
  if lhs < 0:
    return -1'i32
  while p.curTok().kind in {tkPlus, tkMinus}:
    let opTok = p.curTok()
    inc p.pos
    let rhs = p.parseMul()
    if rhs < 0:
      return -1'i32
    let opKind = if opTok.kind == tkPlus: Op.add else: Op.sub
    p.ops.add(Instr(op: opKind, a: lhs, b: rhs, k: 0.0'f32, source: p.tokSpan(opTok)))
    lhs = int32(p.ops.len - 1)
  lhs

proc parseFieldExpr*(id: string, expr: string, sourcePath: string = "",
                     baseLine: int32 = 1'i32, baseCol: int32 = 1'i32): Report[Kernel] =
  ## Runtime parser for the restricted G3 kernel expression grammar.
  ## Returns structured KERN001/KERN002 issues with source spans on invalid syntax.
  let kid = Id(id)
  let relPath = normalizeSourcePath(sourcePath)
  let bLine = if baseLine > 0'i32: baseLine else: 1'i32
  let bCol = if baseCol > 0'i32: baseCol else: 1'i32

  if id.len == 0:
    return Report[Kernel](issues: @[makeIssue(
      "KERN002",
      "Kernel id is empty; expected a non-empty stable kernel identifier.",
      "Provide a non-empty kernel id.",
      kid,
      Span(path: relPath, line: bLine, column: bCol)
    )])

  var parser = ExprParser(
    id: kid,
    srcPath: relPath,
    tokens: tokenizeFieldExpr(expr, bLine, bCol),
    pos: 0,
    ops: @[],
    issues: @[]
  )

  if parser.curTok().kind == tkEof:
    return Report[Kernel](issues: @[makeIssue(
      "KERN001",
      "Empty kernel expression; expected a scalar expression over x, y, z, t.",
      "Provide a valid scalar expression such as 'x * x + y * y - 1.0'f32'.",
      kid,
      Span(path: relPath, line: bLine, column: bCol)
    )])

  let root = parser.parseExpr()
  if hasErrors(parser.issues) or root < 0:
    return Report[Kernel](issues: parser.issues)

  if parser.curTok().kind != tkEof:
    let extra = parser.curTok()
    let msg =
      if extra.kind == tkInvalid:
        extra.invalidReason & "."
      else:
        "Unexpected trailing token '" & extra.text & "' in kernel expression."
    let code =
      if extra.kind == tkInvalid and extra.invalidReason.startsWith("non-finite"):
        "KERN002"
      else:
        "KERN001"
    return Report[Kernel](issues: @[makeIssue(
      code,
      msg,
      "Use only x, y, z, t, finite float32 literals, parentheses, unary -, and +, -, *.",
      kid,
      parser.tokSpan(extra)
    )])

  let k = Kernel(id: kid, ops: parser.ops)
  let valIssues = validate(k)
  if hasErrors(valIssues):
    return Report[Kernel](issues: valIssues)

  Report[Kernel](value: k, issues: @[])

# ---------------------------------------------------------------------------
# Built-in G3 & G4 Kernels (SPEC §§7.1, 9.2)
# ---------------------------------------------------------------------------

proc sphere*(): Kernel =
  ## G3 canonical moving & expanding sphere field:
  ## F(x, y, z, t) = (x - 2*t)^2 + y^2 + z^2 - (1 + 0.5*t)^2
  field("sphere",
    (x - 2.0'f32 * t) * (x - 2.0'f32 * t) + y * y + z * z -
    (1.0'f32 + 0.5'f32 * t) * (1.0'f32 + 0.5'f32 * t))

proc disk*(): Kernel =
  ## G4 procedural indicator disk field in normalized local coordinates:
  ## F(x, y, z, t) = x^2 + y^2 - 1
  field("disk", x * x + y * y - 1.0'f32)

# ---------------------------------------------------------------------------
# Graph dump (for `anim kernel --dump` and Ticket E)
# ---------------------------------------------------------------------------

func formatFloat32Literal*(v: float32): string =
  ## Formats a float32 with a decimal point or exponent so it round-trips to the same float32.
  if not isFinite32(v):
    return $v
  result = $v
  if '.' notin result and 'e' notin result and 'E' notin result:
    result.add(".0")

proc dumpGraph*(kernel: Kernel): string =
  ## Returns a deterministic, LF-delimited text dump of a Kernel graph and its source spans.
  var lines: seq[string] = @[]
  let resName = if kernel.ops.len > 0: "v" & $(kernel.ops.len - 1) else: "none"
  lines.add("kernel " & string(kernel.id) & " (ops: " & $kernel.ops.len & ", result: " & resName & ")")

  for i, ins in kernel.ops:
    let rhs =
      case ins.op
      of Op.inputX: "inputX"
      of Op.inputY: "inputY"
      of Op.inputZ: "inputZ"
      of Op.inputT: "inputT"
      of Op.literal: "literal " & formatFloat32Literal(ins.k)
      of Op.add: "add(v" & $ins.a & ", v" & $ins.b & ")"
      of Op.sub: "sub(v" & $ins.a & ", v" & $ins.b & ")"
      of Op.mul: "mul(v" & $ins.a & ", v" & $ins.b & ")"
    let spStr = formatSpan(sanitizeSpan(ins.source))
    lines.add("  v" & $i & " = " & rhs & "  # " & spStr)

  let issues = validate(kernel)
  if issues.len > 0:
    lines.add("# validation: " & $issues.len & " issue(s)")
    for iss in issues:
      lines.add("#   " & iss.code & " [" & formatSpan(iss.source) & "]: " & iss.message)

  lines.join("\n") & "\n"
