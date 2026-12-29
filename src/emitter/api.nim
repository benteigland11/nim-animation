## Ticket E: Direct GLSL 430 compute shader emitter and source line mapping.
## Consumes Ticket K's validated Kernel graph and lowers it to the exact SPEC §8.2
## three-buffer std430 contract with forward-mode automatic differentiation.
## Backend: direct-glsl-430 (Shady adapter is not used; SPEC §8.1 fallback baseline).
## Pure standard library + contracts/v1 + src/kernel/api. No global mutable state.

import std/[math, strutils]
import ../../contracts/v1
import ../kernel/api as kernelApi

const
  EmitterBackend* = "direct-glsl-430"
  ShadyAdapterUsed* = false
  MaxShaderBytes* = 1_048_576 ## 1 MiB generated shader budget (SPEC §7.1)
  WorkgroupSizeX* = 64'i32
  ImplementedOps* = [
    Op.inputX, Op.inputY, Op.inputZ, Op.inputT,
    Op.literal, Op.add, Op.sub, Op.mul
  ]
  UnimplementedOps* = [
    "div", "sqrt", "sin", "cos", "abs", "min", "max", "dot", "length", "smoothUnion"
  ]

func sanitizeSpan(s: Span): Span =
  Span(
    path: kernelApi.normalizeSourcePath(s.path),
    line: if s.line < 0'i32: 0'i32 else: s.line,
    column: if s.column < 0'i32: 0'i32 else: s.column
  )

func makeEmitterIssue(code, message, hint: string, subject: Id, source: Span): Issue =
  Issue(
    code: code,
    message: message,
    hint: hint,
    stage: kernelApi.KernelStage,
    severity: Severity.error,
    subject: subject,
    source: sanitizeSpan(source),
    tick: Tick(-1)
  )

func formatGlslFloat32*(v: float32): string =
  ## Formats a finite float32 as a GLSL 430 float literal guaranteed to have a
  ## decimal point or exponent and round-trip identically to the same IEEE float32.
  if not kernelApi.isFinite32(v):
    return "0.0"
  if classify(v) == fcNegZero:
    return "-0.0"
  if classify(v) == fcZero:
    return "0.0"
  result = $v
  if '.' notin result and 'e' notin result and 'E' notin result:
    result.add(".0")

proc lowerWithBudget*(kernel: Kernel, maxBytes: int = MaxShaderBytes,
                      valueOnly: bool = false): Report[Shader] =
  ## Validates `kernel` via Ticket K, then lowers to desktop GLSL 430 compute source
  ## and a 1:1 `Shader.lines` source map. Rejects expansion exceeding `maxBytes`
  ## with `KERN002` and the contributing instruction's source span.
  let valIssues = kernelApi.validate(kernel)
  if kernelApi.hasErrors(valIssues):
    return Report[Shader](issues: valIssues)

  if maxBytes <= 0:
    let sp = if kernel.ops.len > 0: kernel.ops[0].source else: Span()
    return Report[Shader](issues: @[makeEmitterIssue(
      "KERN002",
      "Invalid shader byte budget " & $maxBytes & "; expected a positive byte limit.",
      "Use a positive byte budget up to " & $MaxShaderBytes & " bytes.",
      kernel.id,
      sp
    )])

  var codeLines: seq[string] = @[]
  var spanLines: seq[Span] = @[]
  var bytesUsed = 0

  proc pushLine(line: string, sp: Span, nodeIdx: int): seq[Issue] =
    let addBytes = line.len + (if codeLines.len > 0: 1 else: 0)
    if bytesUsed + addBytes > maxBytes:
      let nodeDesc =
        if nodeIdx >= 0: " while lowering node v" & $nodeIdx
        else: " while emitting shader boilerplate"
      return @[makeEmitterIssue(
        "KERN002",
        "Generated GLSL shader size (" & $(bytesUsed + addBytes) & " bytes) exceeds budget of " &
        $maxBytes & " bytes" & nodeDesc & ".",
        "Simplify the kernel graph or reduce node count so generated GLSL fits within " &
        $maxBytes & " bytes.",
        kernel.id,
        sp
      )]
    bytesUsed += addBytes
    codeLines.add(line)
    spanLines.add(sanitizeSpan(sp))
    @[]

  let emptySpan = Span(path: "", line: 0'i32, column: 0'i32)

  # Boilerplate header (SPEC §8.2 exact three-buffer std430 contract)
  var header: seq[string] = @[
    "#version 430 core",
    "layout(local_size_x = " & $WorkgroupSizeX & ", local_size_y = 1, local_size_z = 1) in;",
    "layout(std430, binding = 0) readonly buffer Inputs { vec4 samples[]; };",
    "layout(std430, binding = 1) writeonly buffer Primal { float values[]; };"
  ]
  if not valueOnly:
    header.add("layout(std430, binding = 2) writeonly buffer Deriv { vec4 grads[]; };")
  header.add("void main() {")
  header.add("  uint idx = gl_GlobalInvocationID.x;")
  header.add("  if (idx >= uint(samples.length())) { return; }")
  header.add("  vec4 p = samples[idx];")

  for h in header:
    let err = pushLine(h, emptySpan, -1)
    if err.len > 0:
      return Report[Shader](issues: err)

  # Topological instruction lowering with explicit parentheses and no reordering
  for i, ins in kernel.ops:
    let vName = "v" & $i
    let dName = "d" & $i
    var valExpr = ""
    var derivExpr = ""

    case ins.op
    of Op.inputX:
      valExpr = "p.x"
      derivExpr = "vec4(1.0, 0.0, 0.0, 0.0)"
    of Op.inputY:
      valExpr = "p.y"
      derivExpr = "vec4(0.0, 1.0, 0.0, 0.0)"
    of Op.inputZ:
      valExpr = "p.z"
      derivExpr = "vec4(0.0, 0.0, 1.0, 0.0)"
    of Op.inputT:
      valExpr = "p.w"
      derivExpr = "vec4(0.0, 0.0, 0.0, 1.0)"
    of Op.literal:
      valExpr = formatGlslFloat32(ins.k)
      derivExpr = "vec4(0.0, 0.0, 0.0, 0.0)"
    of Op.add:
      valExpr = "(v" & $ins.a & " + v" & $ins.b & ")"
      derivExpr = "(d" & $ins.a & " + d" & $ins.b & ")"
    of Op.sub:
      valExpr = "(v" & $ins.a & " - v" & $ins.b & ")"
      derivExpr = "(d" & $ins.a & " - d" & $ins.b & ")"
    of Op.mul:
      valExpr = "(v" & $ins.a & " * v" & $ins.b & ")"
      derivExpr = "((v" & $ins.b & " * d" & $ins.a & ") + (v" & $ins.a & " * d" & $ins.b & "))"

    let errV = pushLine("  float " & vName & " = " & valExpr & ";", ins.source, i)
    if errV.len > 0:
      return Report[Shader](issues: errV)

    if not valueOnly:
      let errD = pushLine("  vec4 " & dName & " = " & derivExpr & ";", ins.source, i)
      if errD.len > 0:
        return Report[Shader](issues: errD)

  let lastIdx = kernel.ops.len - 1
  let lastSpan = kernel.ops[lastIdx].source

  let errOutV = pushLine("  values[idx] = v" & $lastIdx & ";", emptySpan, lastIdx)
  if errOutV.len > 0:
    return Report[Shader](issues: @[makeEmitterIssue(
      "KERN002",
      errOutV[0].message,
      errOutV[0].hint,
      kernel.id,
      lastSpan
    )])

  if not valueOnly:
    let errOutD = pushLine("  grads[idx] = d" & $lastIdx & ";", emptySpan, lastIdx)
    if errOutD.len > 0:
      return Report[Shader](issues: @[makeEmitterIssue(
        "KERN002",
        errOutD[0].message,
        errOutD[0].hint,
        kernel.id,
        lastSpan
      )])

  let errClose = pushLine("}", emptySpan, lastIdx)
  if errClose.len > 0:
    return Report[Shader](issues: @[makeEmitterIssue(
      "KERN002",
      errClose[0].message,
      errClose[0].hint,
      kernel.id,
      lastSpan
    )])

  Report[Shader](
    value: Shader(glsl: codeLines.join("\n"), lines: spanLines),
    issues: @[]
  )

# ---------------------------------------------------------------------------
# Port: lower (contracts/ports.nim Lower) + value-only lowering
# ---------------------------------------------------------------------------

proc lower*(kernel: Kernel): Report[Shader] =
  ## Lowers a validated Kernel to desktop GLSL 430 compute shader with forward-mode AD
  ## (3 std430 buffers: samples, values, grads) within the 1 MiB budget.
  lowerWithBudget(kernel, MaxShaderBytes, valueOnly = false)

proc lowerValueOnly*(kernel: Kernel): Report[Shader] =
  ## Lowers a validated Kernel to a value-only GLSL 430 compute shader
  ## (2 std430 buffers: samples, values) for workloads not requesting derivatives.
  lowerWithBudget(kernel, MaxShaderBytes, valueOnly = true)

# ---------------------------------------------------------------------------
# Source line mapping and GLSL compile-log annotation
# ---------------------------------------------------------------------------

func mapShaderLine*(shader: Shader, line1Based: int32): Span =
  ## Maps a 1-based generated GLSL line number to its originating author Span.
  ## Returns an empty Span for boilerplate or out-of-range lines.
  if line1Based < 1'i32 or int(line1Based) > shader.lines.len:
    return Span(path: "", line: 0'i32, column: 0'i32)
  shader.lines[int(line1Based) - 1]

func parsePositiveIntPrefix(s: string, startIdx: int): tuple[val: int32, endIdx: int] =
  var i = startIdx
  if i >= s.len or s[i] notin {'0'..'9'}:
    return (0'i32, startIdx)
  var acc = 0'i64
  while i < s.len and s[i] in {'0'..'9'}:
    acc = acc * 10 + int64(ord(s[i]) - ord('0'))
    if acc > int64(high(int32)):
      return (0'i32, startIdx)
    inc i
  (int32(acc), i)

func parseGlslErrorLine*(line: string): int32 =
  ## Extracts a 1-based GLSL line number from glslangValidator, Mesa, or NVIDIA logs.
  ## Returns 0 if no compiler line reference is present.
  let s = line.strip()
  if s.len == 0:
    return 0'i32

  # Format 1: glslangValidator "ERROR: <file-or-0>:<line>: ..." or "WARNING: <file-or-0>:<line>: ..."
  var rest = s
  if rest.startsWith("ERROR:"):
    rest = rest[6 .. ^1].strip(leading = true, trailing = false)
  elif rest.startsWith("WARNING:"):
    rest = rest[8 .. ^1].strip(leading = true, trailing = false)

  # Try `<prefix>:<line>:` or `<prefix>:<line>(<col>):`
  var colonPos = rest.find(':')
  while colonPos >= 0 and colonPos + 1 < rest.len:
    let (num, endPos) = parsePositiveIntPrefix(rest, colonPos + 1)
    if num > 0'i32 and endPos < rest.len and rest[endPos] in {':', '(', ' '}:
      return num
    colonPos = rest.find(':', colonPos + 1)

  # Format 2: NVIDIA "0(14) : error ..."
  let (srcNum, afterSrc) = parsePositiveIntPrefix(rest, 0)
  if afterSrc > 0 and afterSrc < rest.len and rest[afterSrc] == '(':
    discard srcNum
    let (lineNum, afterLine) = parsePositiveIntPrefix(rest, afterSrc + 1)
    if lineNum > 0'i32 and afterLine < rest.len and rest[afterLine] == ')':
      return lineNum

  0'i32

func isAuthorSpan(sp: Span): bool {.inline.} =
  sp.path.len > 0 or sp.line > 0'i32 or sp.column > 0'i32

proc mapGlslLog*(shader: Shader, log: string): string =
  ## Annotates every GLSL compiler diagnostic line with its mapped author Span
  ## from `shader.lines`. Preserves original log text verbatim.
  if log.len == 0:
    return ""
  var outLines: seq[string] = @[]
  for rawLine in log.splitLines():
    let glslLine = parseGlslErrorLine(rawLine)
    if glslLine > 0'i32:
      let sp = mapShaderLine(shader, glslLine)
      if isAuthorSpan(sp):
        outLines.add(rawLine & " [source: " & kernelApi.formatSpan(sp) & "]")
      else:
        outLines.add(rawLine & " [source: <boilerplate>]")
    else:
      outLines.add(rawLine)
  outLines.join("\n")

proc firstMappedSpan*(shader: Shader, log: string): tuple[glslLine: int32, span: Span] =
  ## Returns the first generated GLSL line number and mapped author Span found in `log`.
  ## Falls back to the first parsed GLSL line (with empty Span) if only boilerplate lines match.
  var firstAnyLine = 0'i32
  for rawLine in log.splitLines():
    let glslLine = parseGlslErrorLine(rawLine)
    if glslLine > 0'i32:
      if firstAnyLine == 0'i32:
        firstAnyLine = glslLine
      let sp = mapShaderLine(shader, glslLine)
      if isAuthorSpan(sp):
        return (glslLine, sp)
  (firstAnyLine, Span(path: "", line: 0'i32, column: 0'i32))

proc dumpSourceMap*(shader: Shader): string =
  ## Formats generated GLSL lines paired with 1-based line numbers and mapped author spans.
  let codeLines = shader.glsl.split('\n')
  var outLines: seq[string] = @[]
  for i, line in codeLines:
    let sp = if i < shader.lines.len: shader.lines[i] else: Span()
    outLines.add(align($(i + 1), 4) & " | " & line & "  // " & kernelApi.formatSpan(sp))
  outLines.join("\n") & "\n"
