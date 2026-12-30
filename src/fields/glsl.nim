## GLSL 430 compute shader lowering for Ticket G5-KERN (src/fields/glsl.nim).
## Emits the exact SPEC §8.2 three-buffer std430 contract (bindings 0, 1, 2)
## GLSL text lowering is kept. The old OpenGL dispatch in src/device was removed.
## Supports:
## - Forward-mode AD (`lowerField`, `lowerFieldWithBudget`)
## - Value-only (`lowerFieldValueOnly`)
## - Simplified Symbolic shared DAG (`lowerSymbolic`)
## - Central-difference baseline (`lowerCentralDiff`)

import std/strutils
import ../../contracts/v1
import ../kernel/api as kernelApi
import ../emitter/api as emitterApi
import ./types

const
  MaxFieldShaderBytes* = emitterApi.MaxShaderBytes ## 1 MiB budget (SPEC §7.1)

proc lowerFieldWithBudget*(g: FieldGraph, maxBytes: int = MaxFieldShaderBytes,
                           valueOnly: bool = false): Report[Shader] =
  let valIssues = validateField(g)
  if kernelApi.hasErrors(valIssues):
    return Report[Shader](issues: valIssues)

  if maxBytes <= 0:
    return Report[Shader](issues: @[makeFieldIssue(
      "KERN002",
      "Invalid shader byte budget " & $maxBytes & "; expected positive limit.",
      "Use a positive byte budget up to " & $MaxFieldShaderBytes & ".",
      g.id, g.ops[0].source
    )])

  var codeLines: seq[string] = @[]
  var spanLines: seq[Span] = @[]
  var bytesUsed = 0

  proc pushLine(line: string, sp: Span, nodeIdx: int): seq[Issue] =
    let addBytes = line.len + (if codeLines.len > 0: 1 else: 0)
    if bytesUsed + addBytes > maxBytes:
      let where = if nodeIdx >= 0: " while lowering node v" & $nodeIdx else: " in shader boilerplate"
      return @[makeFieldIssue(
        "KERN002",
        "Generated GLSL shader size (" & $(bytesUsed + addBytes) & " bytes) exceeds budget of " &
        $maxBytes & " bytes" & where & ".",
        "Run optimizeField or simplify the field graph to stay within " & $maxBytes & " bytes.",
        g.id, sp
      )]
    bytesUsed += addBytes
    codeLines.add(line)
    spanLines.add(sanitizeFieldSpan(sp))
    @[]

  let emptySpan = Span(path: "", line: 0'i32, column: 0'i32)

  var header = @[
    "#version 430 core",
    "layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;",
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
    if err.len > 0: return Report[Shader](issues: err)

  for i, ins in g.ops:
    let v = "v" & $i
    let d = "d" & $i
    let sp = ins.source
    case ins.op
    of fInputX:
      let e1 = pushLine("  float " & v & " = p.x;", sp, i)
      if e1.len > 0: return Report[Shader](issues: e1)
      if not valueOnly:
        let e2 = pushLine("  vec4 " & d & " = vec4(1.0, 0.0, 0.0, 0.0);", sp, i)
        if e2.len > 0: return Report[Shader](issues: e2)
    of fInputY:
      let e1 = pushLine("  float " & v & " = p.y;", sp, i)
      if e1.len > 0: return Report[Shader](issues: e1)
      if not valueOnly:
        let e2 = pushLine("  vec4 " & d & " = vec4(0.0, 1.0, 0.0, 0.0);", sp, i)
        if e2.len > 0: return Report[Shader](issues: e2)
    of fInputZ:
      let e1 = pushLine("  float " & v & " = p.z;", sp, i)
      if e1.len > 0: return Report[Shader](issues: e1)
      if not valueOnly:
        let e2 = pushLine("  vec4 " & d & " = vec4(0.0, 0.0, 1.0, 0.0);", sp, i)
        if e2.len > 0: return Report[Shader](issues: e2)
    of fInputT:
      let e1 = pushLine("  float " & v & " = p.w;", sp, i)
      if e1.len > 0: return Report[Shader](issues: e1)
      if not valueOnly:
        let e2 = pushLine("  vec4 " & d & " = vec4(0.0, 0.0, 0.0, 1.0);", sp, i)
        if e2.len > 0: return Report[Shader](issues: e2)
    of fLiteral:
      let e1 = pushLine("  float " & v & " = " & emitterApi.formatGlslFloat32(ins.k) & ";", sp, i)
      if e1.len > 0: return Report[Shader](issues: e1)
      if not valueOnly:
        let e2 = pushLine("  vec4 " & d & " = vec4(0.0, 0.0, 0.0, 0.0);", sp, i)
        if e2.len > 0: return Report[Shader](issues: e2)
    of fAdd:
      let e1 = pushLine("  float " & v & " = (v" & $ins.a & " + v" & $ins.b & ");", sp, i)
      if e1.len > 0: return Report[Shader](issues: e1)
      if not valueOnly:
        let e2 = pushLine("  vec4 " & d & " = (d" & $ins.a & " + d" & $ins.b & ");", sp, i)
        if e2.len > 0: return Report[Shader](issues: e2)
    of fSub:
      let e1 = pushLine("  float " & v & " = (v" & $ins.a & " - v" & $ins.b & ");", sp, i)
      if e1.len > 0: return Report[Shader](issues: e1)
      if not valueOnly:
        let e2 = pushLine("  vec4 " & d & " = (d" & $ins.a & " - d" & $ins.b & ");", sp, i)
        if e2.len > 0: return Report[Shader](issues: e2)
    of fMul:
      let e1 = pushLine("  float " & v & " = (v" & $ins.a & " * v" & $ins.b & ");", sp, i)
      if e1.len > 0: return Report[Shader](issues: e1)
      if not valueOnly:
        let e2 = pushLine("  vec4 " & d & " = ((v" & $ins.b & " * d" & $ins.a & ") + (v" & $ins.a & " * d" & $ins.b & "));", sp, i)
        if e2.len > 0: return Report[Shader](issues: e2)
    of fDiv:
      let e1 = pushLine("  float " & v & " = (v" & $ins.a & " / v" & $ins.b & ");", sp, i)
      if e1.len > 0: return Report[Shader](issues: e1)
      if not valueOnly:
        let e2 = pushLine("  vec4 " & d & " = ((d" & $ins.a & " - (" & v & " * d" & $ins.b & ")) / v" & $ins.b & ");", sp, i)
        if e2.len > 0: return Report[Shader](issues: e2)
    of fSqrt:
      let e1 = pushLine("  float " & v & " = sqrt(v" & $ins.a & ");", sp, i)
      if e1.len > 0: return Report[Shader](issues: e1)
      if not valueOnly:
        let e2 = pushLine("  vec4 " & d & " = (v" & $ins.a & " > 0.0) ? ((0.5 / " & v & ") * d" & $ins.a &
                          ") : ((v" & $ins.a & " == 0.0) ? vec4(0.0) : vec4(" & v & "));", sp, i)
        if e2.len > 0: return Report[Shader](issues: e2)
    of fSin:
      let e1 = pushLine("  float " & v & " = sin(v" & $ins.a & ");", sp, i)
      if e1.len > 0: return Report[Shader](issues: e1)
      if not valueOnly:
        let e2 = pushLine("  vec4 " & d & " = (cos(v" & $ins.a & ") * d" & $ins.a & ");", sp, i)
        if e2.len > 0: return Report[Shader](issues: e2)
    of fCos:
      let e1 = pushLine("  float " & v & " = cos(v" & $ins.a & ");", sp, i)
      if e1.len > 0: return Report[Shader](issues: e1)
      if not valueOnly:
        let e2 = pushLine("  vec4 " & d & " = ((-sin(v" & $ins.a & ")) * d" & $ins.a & ");", sp, i)
        if e2.len > 0: return Report[Shader](issues: e2)
    of fAbs:
      let e1 = pushLine("  float " & v & " = abs(v" & $ins.a & ");", sp, i)
      if e1.len > 0: return Report[Shader](issues: e1)
      if not valueOnly:
        let e2 = pushLine("  vec4 " & d & " = ((v" & $ins.a & " >= 0.0) ? d" & $ins.a & " : (-d" & $ins.a & "));", sp, i)
        if e2.len > 0: return Report[Shader](issues: e2)
    of fMin:
      let e1 = pushLine("  float " & v & " = ((v" & $ins.a & " <= v" & $ins.b & ") ? v" & $ins.a & " : v" & $ins.b & ");", sp, i)
      if e1.len > 0: return Report[Shader](issues: e1)
      if not valueOnly:
        let e2 = pushLine("  vec4 " & d & " = ((v" & $ins.a & " <= v" & $ins.b & ") ? d" & $ins.a & " : d" & $ins.b & ");", sp, i)
        if e2.len > 0: return Report[Shader](issues: e2)
    of fMax:
      let e1 = pushLine("  float " & v & " = ((v" & $ins.a & " >= v" & $ins.b & ") ? v" & $ins.a & " : v" & $ins.b & ");", sp, i)
      if e1.len > 0: return Report[Shader](issues: e1)
      if not valueOnly:
        let e2 = pushLine("  vec4 " & d & " = ((v" & $ins.a & " >= v" & $ins.b & ") ? d" & $ins.a & " : d" & $ins.b & ");", sp, i)
        if e2.len > 0: return Report[Shader](issues: e2)
    of fSmoothMin:
      let h = "h" & $i
      let e0 = pushLine("  float " & h & " = clamp((0.5 + (0.5 * ((v" & $ins.b & " - v" & $ins.a & ") / v" & $ins.c & "))), 0.0, 1.0);", sp, i)
      if e0.len > 0: return Report[Shader](issues: e0)
      let e1 = pushLine("  float " & v & " = ((v" & $ins.b & " + (" & h & " * (v" & $ins.a & " - v" & $ins.b & "))) - ((v" & $ins.c & " * " & h & ") * (1.0 - " & h & ")));", sp, i)
      if e1.len > 0: return Report[Shader](issues: e1)
      if not valueOnly:
        let e2 = pushLine("  vec4 " & d & " = (((" & h & " * d" & $ins.a & ") + ((1.0 - " & h & ") * d" & $ins.b & ")) - ((" & h & " * (1.0 - " & h & ")) * d" & $ins.c & "));", sp, i)
        if e2.len > 0: return Report[Shader](issues: e2)
    of fSmoothMax:
      let h = "h" & $i
      let e0 = pushLine("  float " & h & " = clamp((0.5 + (0.5 * ((v" & $ins.a & " - v" & $ins.b & ") / v" & $ins.c & "))), 0.0, 1.0);", sp, i)
      if e0.len > 0: return Report[Shader](issues: e0)
      let e1 = pushLine("  float " & v & " = ((v" & $ins.b & " + (" & h & " * (v" & $ins.a & " - v" & $ins.b & "))) + ((v" & $ins.c & " * " & h & ") * (1.0 - " & h & ")));", sp, i)
      if e1.len > 0: return Report[Shader](issues: e1)
      if not valueOnly:
        let e2 = pushLine("  vec4 " & d & " = (((" & h & " * d" & $ins.a & ") + ((1.0 - " & h & ") * d" & $ins.b & ")) + ((" & h & " * (1.0 - " & h & ")) * d" & $ins.c & "));", sp, i)
        if e2.len > 0: return Report[Shader](issues: e2)
    of fClamp:
      let e1 = pushLine("  float " & v & " = clamp(v" & $ins.a & ", v" & $ins.b & ", v" & $ins.c & ");", sp, i)
      if e1.len > 0: return Report[Shader](issues: e1)
      if not valueOnly:
        let e2 = pushLine("  vec4 " & d & " = ((v" & $ins.a & " < v" & $ins.b & ") ? d" & $ins.b &
                          " : ((v" & $ins.a & " > v" & $ins.c & ") ? d" & $ins.c & " : d" & $ins.a & "));", sp, i)
        if e2.len > 0: return Report[Shader](issues: e2)

  let lastIdx = g.ops.len - 1
  let eOutV = pushLine("  values[idx] = v" & $lastIdx & ";", emptySpan, lastIdx)
  if eOutV.len > 0: return Report[Shader](issues: eOutV)
  if not valueOnly:
    let eOutD = pushLine("  grads[idx] = d" & $lastIdx & ";", emptySpan, lastIdx)
    if eOutD.len > 0: return Report[Shader](issues: eOutD)
  let eEnd = pushLine("}", emptySpan, lastIdx)
  if eEnd.len > 0: return Report[Shader](issues: eEnd)

  Report[Shader](value: Shader(glsl: codeLines.join("\n"), lines: spanLines), issues: @[])

proc lowerField*(g: FieldGraph): Report[Shader] =
  lowerFieldWithBudget(g, MaxFieldShaderBytes, valueOnly = false)

proc lowerFieldValueOnly*(g: FieldGraph): Report[Shader] =
  lowerFieldWithBudget(g, MaxFieldShaderBytes, valueOnly = true)

# ---------------------------------------------------------------------------
# Simplified Symbolic DAG GLSL 430 lowering (SPEC §7.2 GPU comparison)
# ---------------------------------------------------------------------------

proc lowerSymbolic*(sg: SymbolicGrad, maxBytes: int = MaxFieldShaderBytes): Report[Shader] =
  if sg.ops.len == 0:
    return Report[Shader](issues: @[makeFieldIssue(
      "KERN002", "Empty SymbolicGrad DAG.", "Build SymbolicGrad from a valid FieldGraph.", sg.id, Span()
    )])

  var codeLines: seq[string] = @[]
  var spanLines: seq[Span] = @[]
  var bytesUsed = 0

  proc pushLine(line: string, sp: Span): seq[Issue] =
    let addBytes = line.len + (if codeLines.len > 0: 1 else: 0)
    if bytesUsed + addBytes > maxBytes:
      return @[makeFieldIssue(
        "KERN002",
        "Symbolic GLSL shader size (" & $(bytesUsed + addBytes) & " bytes) exceeds budget " & $maxBytes & ".",
        "Simplify expression or use forward-mode lowering.",
        sg.id, sp
      )]
    bytesUsed += addBytes
    codeLines.add(line)
    spanLines.add(sanitizeFieldSpan(sp))
    @[]

  let emptySpan = Span()
  for h in [
    "#version 430 core",
    "layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;",
    "layout(std430, binding = 0) readonly buffer Inputs { vec4 samples[]; };",
    "layout(std430, binding = 1) writeonly buffer Primal { float values[]; };",
    "layout(std430, binding = 2) writeonly buffer Deriv { vec4 grads[]; };",
    "void main() {",
    "  uint idx = gl_GlobalInvocationID.x;",
    "  if (idx >= uint(samples.length())) { return; }",
    "  vec4 p = samples[idx];"
  ]:
    let e = pushLine(h, emptySpan)
    if e.len > 0: return Report[Shader](issues: e)

  for i, ins in sg.ops:
    let s = "s" & $i
    let expr =
      case ins.op
      of soInputX: "p.x"
      of soInputY: "p.y"
      of soInputZ: "p.z"
      of soInputT: "p.w"
      of soLiteral: emitterApi.formatGlslFloat32(ins.k)
      of soAdd: "(s" & $ins.a & " + s" & $ins.b & ")"
      of soSub: "(s" & $ins.a & " - s" & $ins.b & ")"
      of soMul: "(s" & $ins.a & " * s" & $ins.b & ")"
      of soDiv: "(s" & $ins.a & " / s" & $ins.b & ")"
      of soSqrt: "sqrt(s" & $ins.a & ")"
      of soSin: "sin(s" & $ins.a & ")"
      of soCos: "cos(s" & $ins.a & ")"
      of soAbs: "abs(s" & $ins.a & ")"
      of soMin: "((s" & $ins.a & " <= s" & $ins.b & ") ? s" & $ins.a & " : s" & $ins.b & ")"
      of soMax: "((s" & $ins.a & " >= s" & $ins.b & ") ? s" & $ins.a & " : s" & $ins.b & ")"
      of soSmoothMin:
        "((s" & $ins.b & " + (clamp((0.5 + (0.5 * ((s" & $ins.b & " - s" & $ins.a & ") / s" & $ins.c & "))), 0.0, 1.0) * (s" & $ins.a & " - s" & $ins.b & "))) - " &
        "((s" & $ins.c & " * clamp((0.5 + (0.5 * ((s" & $ins.b & " - s" & $ins.a & ") / s" & $ins.c & "))), 0.0, 1.0)) * (1.0 - clamp((0.5 + (0.5 * ((s" & $ins.b & " - s" & $ins.a & ") / s" & $ins.c & "))), 0.0, 1.0))))"
      of soSmoothMax:
        "((s" & $ins.b & " + (clamp((0.5 + (0.5 * ((s" & $ins.a & " - s" & $ins.b & ") / s" & $ins.c & "))), 0.0, 1.0) * (s" & $ins.a & " - s" & $ins.b & "))) + " &
        "((s" & $ins.c & " * clamp((0.5 + (0.5 * ((s" & $ins.a & " - s" & $ins.b & ") / s" & $ins.c & "))), 0.0, 1.0)) * (1.0 - clamp((0.5 + (0.5 * ((s" & $ins.a & " - s" & $ins.b & ") / s" & $ins.c & "))), 0.0, 1.0))))"
      of soClamp: "clamp(s" & $ins.a & ", s" & $ins.b & ", s" & $ins.c & ")"
      of soNeg: "(-s" & $ins.a & ")"
      of soSelectLe: "((s" & $ins.a & " <= s" & $ins.b & ") ? s" & $ins.c & " : s" & $ins.d & ")"
      of soSelectGe: "((s" & $ins.a & " >= s" & $ins.b & ") ? s" & $ins.c & " : s" & $ins.d & ")"
      of soSelectLt: "((s" & $ins.a & " < s" & $ins.b & ") ? s" & $ins.c & " : s" & $ins.d & ")"
      of soSelectGt: "((s" & $ins.a & " > s" & $ins.b & ") ? s" & $ins.c & " : s" & $ins.d & ")"
      of soSqrtInvHalf: "((s" & $ins.a & " > 0.0) ? (0.5 / sqrt(s" & $ins.a & ")) : ((s" & $ins.a & " == 0.0) ? 0.0 : sqrt(s" & $ins.a & ")))"
      of soSmoothMinH: "clamp((0.5 + (0.5 * ((s" & $ins.b & " - s" & $ins.a & ") / s" & $ins.c & "))), 0.0, 1.0)"
      of soSmoothMaxH: "clamp((0.5 + (0.5 * ((s" & $ins.a & " - s" & $ins.b & ") / s" & $ins.c & "))), 0.0, 1.0)"
    let e = pushLine("  float " & s & " = " & expr & ";", ins.source)
    if e.len > 0: return Report[Shader](issues: e)

  for tail in [
    "  values[idx] = s" & $sg.valIdx & ";",
    "  grads[idx] = vec4(s" & $sg.gradIdx[0] & ", s" & $sg.gradIdx[1] & ", s" & $sg.gradIdx[2] & ", s" & $sg.gradIdx[3] & ");",
    "}"
  ]:
    let e = pushLine(tail, emptySpan)
    if e.len > 0: return Report[Shader](issues: e)

  Report[Shader](value: Shader(glsl: codeLines.join("\n"), lines: spanLines), issues: @[])

# ---------------------------------------------------------------------------
# Central-difference baseline GLSL 430 lowering (SPEC §7.2 GPU comparison)
# ---------------------------------------------------------------------------

proc lowerCentralDiff*(g: FieldGraph, eps: float32 = 1e-4'f32,
                       maxBytes: int = MaxFieldShaderBytes): Report[Shader] =
  let valIssues = validateField(g)
  if kernelApi.hasErrors(valIssues):
    return Report[Shader](issues: valIssues)
  if not isFiniteField32(eps) or eps <= 0.0'f32:
    return Report[Shader](issues: @[makeFieldIssue(
      "MATH001", "Invalid central-diff eps=" & $eps & ".", "Use positive eps.", g.id, g.ops[0].source
    )])

  var codeLines: seq[string] = @[]
  var spanLines: seq[Span] = @[]
  var bytesUsed = 0

  proc pushLine(line: string, sp: Span): seq[Issue] =
    let addBytes = line.len + (if codeLines.len > 0: 1 else: 0)
    if bytesUsed + addBytes > maxBytes:
      return @[makeFieldIssue(
        "KERN002",
        "Central-diff GLSL shader size (" & $(bytesUsed + addBytes) & " bytes) exceeds budget " & $maxBytes & ".",
        "Simplify expression.",
        g.id, sp
      )]
    bytesUsed += addBytes
    codeLines.add(line)
    spanLines.add(sanitizeFieldSpan(sp))
    @[]

  let emptySpan = Span()
  for h in [
    "#version 430 core",
    "layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;",
    "layout(std430, binding = 0) readonly buffer Inputs { vec4 samples[]; };",
    "layout(std430, binding = 1) writeonly buffer Primal { float values[]; };",
    "layout(std430, binding = 2) writeonly buffer Deriv { vec4 grads[]; };",
    "float evalPrimal(vec4 p) {"
  ]:
    let e = pushLine(h, emptySpan)
    if e.len > 0: return Report[Shader](issues: e)

  for i, ins in g.ops:
    let v = "v" & $i
    let sp = ins.source
    case ins.op
    of fInputX:
      let e = pushLine("  float " & v & " = p.x;", sp); if e.len > 0: return Report[Shader](issues: e)
    of fInputY:
      let e = pushLine("  float " & v & " = p.y;", sp); if e.len > 0: return Report[Shader](issues: e)
    of fInputZ:
      let e = pushLine("  float " & v & " = p.z;", sp); if e.len > 0: return Report[Shader](issues: e)
    of fInputT:
      let e = pushLine("  float " & v & " = p.w;", sp); if e.len > 0: return Report[Shader](issues: e)
    of fLiteral:
      let e = pushLine("  float " & v & " = " & emitterApi.formatGlslFloat32(ins.k) & ";", sp); if e.len > 0: return Report[Shader](issues: e)
    of fAdd:
      let e = pushLine("  float " & v & " = (v" & $ins.a & " + v" & $ins.b & ");", sp); if e.len > 0: return Report[Shader](issues: e)
    of fSub:
      let e = pushLine("  float " & v & " = (v" & $ins.a & " - v" & $ins.b & ");", sp); if e.len > 0: return Report[Shader](issues: e)
    of fMul:
      let e = pushLine("  float " & v & " = (v" & $ins.a & " * v" & $ins.b & ");", sp); if e.len > 0: return Report[Shader](issues: e)
    of fDiv:
      let e = pushLine("  float " & v & " = (v" & $ins.a & " / v" & $ins.b & ");", sp); if e.len > 0: return Report[Shader](issues: e)
    of fSqrt:
      let e = pushLine("  float " & v & " = sqrt(v" & $ins.a & ");", sp); if e.len > 0: return Report[Shader](issues: e)
    of fSin:
      let e = pushLine("  float " & v & " = sin(v" & $ins.a & ");", sp); if e.len > 0: return Report[Shader](issues: e)
    of fCos:
      let e = pushLine("  float " & v & " = cos(v" & $ins.a & ");", sp); if e.len > 0: return Report[Shader](issues: e)
    of fAbs:
      let e = pushLine("  float " & v & " = abs(v" & $ins.a & ");", sp); if e.len > 0: return Report[Shader](issues: e)
    of fMin:
      let e = pushLine("  float " & v & " = ((v" & $ins.a & " <= v" & $ins.b & ") ? v" & $ins.a & " : v" & $ins.b & ");", sp); if e.len > 0: return Report[Shader](issues: e)
    of fMax:
      let e = pushLine("  float " & v & " = ((v" & $ins.a & " >= v" & $ins.b & ") ? v" & $ins.a & " : v" & $ins.b & ");", sp); if e.len > 0: return Report[Shader](issues: e)
    of fSmoothMin:
      let h = "h" & $i
      let e0 = pushLine("  float " & h & " = clamp((0.5 + (0.5 * ((v" & $ins.b & " - v" & $ins.a & ") / v" & $ins.c & "))), 0.0, 1.0);", sp)
      if e0.len > 0: return Report[Shader](issues: e0)
      let e1 = pushLine("  float " & v & " = ((v" & $ins.b & " + (" & h & " * (v" & $ins.a & " - v" & $ins.b & "))) - ((v" & $ins.c & " * " & h & ") * (1.0 - " & h & ")));", sp)
      if e1.len > 0: return Report[Shader](issues: e1)
    of fSmoothMax:
      let h = "h" & $i
      let e0 = pushLine("  float " & h & " = clamp((0.5 + (0.5 * ((v" & $ins.a & " - v" & $ins.b & ") / v" & $ins.c & "))), 0.0, 1.0);", sp)
      if e0.len > 0: return Report[Shader](issues: e0)
      let e1 = pushLine("  float " & v & " = ((v" & $ins.b & " + (" & h & " * (v" & $ins.a & " - v" & $ins.b & "))) + ((v" & $ins.c & " * " & h & ") * (1.0 - " & h & ")));", sp)
      if e1.len > 0: return Report[Shader](issues: e1)
    of fClamp:
      let e = pushLine("  float " & v & " = clamp(v" & $ins.a & ", v" & $ins.b & ", v" & $ins.c & ");", sp); if e.len > 0: return Report[Shader](issues: e)

  let epsLit = emitterApi.formatGlslFloat32(eps)
  let inv2EpsLit = emitterApi.formatGlslFloat32(0.5'f32 / eps)
  for tail in [
    "  return v" & $(g.ops.len - 1) & ";",
    "}",
    "void main() {",
    "  uint idx = gl_GlobalInvocationID.x;",
    "  if (idx >= uint(samples.length())) { return; }",
    "  vec4 p = samples[idx];",
    "  float e = " & epsLit & ";",
    "  float inv2e = " & inv2EpsLit & ";",
    "  values[idx] = evalPrimal(p);",
    "  float dx = (evalPrimal(p + vec4(e, 0.0, 0.0, 0.0)) - evalPrimal(p - vec4(e, 0.0, 0.0, 0.0))) * inv2e;",
    "  float dy = (evalPrimal(p + vec4(0.0, e, 0.0, 0.0)) - evalPrimal(p - vec4(0.0, e, 0.0, 0.0))) * inv2e;",
    "  float dz = (evalPrimal(p + vec4(0.0, 0.0, e, 0.0)) - evalPrimal(p - vec4(0.0, 0.0, e, 0.0))) * inv2e;",
    "  float dt = (evalPrimal(p + vec4(0.0, 0.0, 0.0, e)) - evalPrimal(p - vec4(0.0, 0.0, 0.0, e))) * inv2e;",
    "  grads[idx] = vec4(dx, dy, dz, dt);",
    "}"
  ]:
    let e = pushLine(tail, emptySpan)
    if e.len > 0: return Report[Shader](issues: e)

  Report[Shader](value: Shader(glsl: codeLines.join("\n"), lines: spanLines), issues: @[])
