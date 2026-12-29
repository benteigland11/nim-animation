## Standalone verification suite for Ticket E (src/emitter/api.nim).
## Run:
##   nim c -r --mm:orc --path:. --nimcache:/tmp/nimcache_emitter -o:/tmp/nimbin_emitter_run tests/emitter/run.nim
##   nim c -r -d:release --mm:orc --path:. --nimcache:/tmp/nimcache_emitter_rel -o:/tmp/nimbin_emitter_run_rel tests/emitter/run.nim

import std/[math, os, osproc, strutils]
import ../../contracts/v1
import ../../contracts/ports
import ../../src/kernel/api as kernelApi
import ../../src/emitter/api as emitterApi

# ---------------------------------------------------------------------------
# 1. Compile-time port contract verification
# ---------------------------------------------------------------------------
let checkLower: ports.Lower = emitterApi.lower

proc runGlslangValidator(glsl: string, tag: string): tuple[ok: bool, output: string, path: string] =
  let tmpDir = "/tmp/nim_emitter_glslang"
  createDir(tmpDir)
  let path = tmpDir / (tag & ".comp")
  writeFile(path, glsl & "\n")
  let (output, exitCode) = execCmdEx("glslangValidator -S comp " & quoteShell(path))
  removeFile(path)
  (exitCode == 0, output, path)

proc checkIssueSchemaFields(iss: Issue) =
  doAssert iss.code.len >= 4
  doAssert iss.stage == "kernel"
  doAssert iss.severity == Severity.error
  doAssert iss.message.len > 0 and iss.hint.len > 0
  doAssert int64(iss.tick) == -1'i64
  doAssert iss.source.line >= 0'i32 and iss.source.column >= 0'i32
  doAssert not iss.source.path.startsWith("/")

# ---------------------------------------------------------------------------
# 2. Backend metadata & sphere()/disk() lowering + glslangValidator verification
# ---------------------------------------------------------------------------
proc testLowerSphereAndDisk() =
  doAssert emitterApi.EmitterBackend == "direct-glsl-430"
  doAssert not emitterApi.ShadyAdapterUsed
  doAssert emitterApi.MaxShaderBytes == 1_048_576
  doAssert emitterApi.ImplementedOps.len == 8
  doAssert emitterApi.UnimplementedOps.len > 0

  for k in [kernelApi.sphere(), kernelApi.disk()]:
    let rep = checkLower(k)
    doAssert kernelApi.isOk(rep), "lower failed for " & string(k.id)
    let sh = rep.value
    let glslLines = sh.glsl.split('\n')

    # 1:1 line map invariant
    doAssert glslLines.len == sh.lines.len,
      "line map length mismatch: glsl=" & $glslLines.len & " lines=" & $sh.lines.len
    doAssert '\r' notin sh.glsl, "CRLF found in GLSL"
    doAssert sh.glsl.len <= emitterApi.MaxShaderBytes

    # Exact SPEC §8.2 declarations & out-of-range guard
    doAssert glslLines[0] == "#version 430 core"
    doAssert "layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;" in sh.glsl
    doAssert "layout(std430, binding = 0) readonly buffer Inputs { vec4 samples[]; };" in sh.glsl
    doAssert "layout(std430, binding = 1) writeonly buffer Primal { float values[]; };" in sh.glsl
    doAssert "layout(std430, binding = 2) writeonly buffer Deriv { vec4 grads[]; };" in sh.glsl
    doAssert "if (idx >= uint(samples.length())) { return; }" in sh.glsl
    doAssert "values[idx] = v" & $(k.ops.len - 1) & ";" in sh.glsl
    doAssert "grads[idx] = d" & $(k.ops.len - 1) & ";" in sh.glsl

    # Boilerplate lines have empty Span; lowered instruction lines have non-empty Span
    for idx in 0 .. 8:
      doAssert sh.lines[idx].path == "" and sh.lines[idx].line == 0'i32 and sh.lines[idx].column == 0'i32,
        "header line " & $(idx + 1) & " should have empty boilerplate Span"
    for opIdx in 0 ..< k.ops.len:
      let vLine1 = int32(9 + 2 * opIdx + 1)
      let dLine1 = int32(9 + 2 * opIdx + 2)
      let spV = emitterApi.mapShaderLine(sh, vLine1)
      let spD = emitterApi.mapShaderLine(sh, dLine1)
      doAssert spV == k.ops[opIdx].source, "v-line span mismatch for op " & $opIdx
      doAssert spD == k.ops[opIdx].source, "d-line span mismatch for op " & $opIdx
      doAssert spV.path == "src/kernel/api.nim" and spV.line > 0'i32 and spV.column > 0'i32

    # Validate GLSL 430 with glslangValidator
    let (ok, outLog, _) = runGlslangValidator(sh.glsl, string(k.id) & "_deriv")
    doAssert ok, "glslangValidator failed for " & string(k.id) & ":\n" & outLog

    # Value-only lowering (SPEC §7.2)
    let voRep = emitterApi.lowerValueOnly(k)
    doAssert kernelApi.isOk(voRep)
    let vo = voRep.value
    doAssert vo.glsl.split('\n').len == vo.lines.len
    doAssert "binding = 0" in vo.glsl and "binding = 1" in vo.glsl
    doAssert "binding = 2" notin vo.glsl and "grads[" notin vo.glsl
    doAssert vo.glsl.len < sh.glsl.len
    let (okVo, outVo, _) = runGlslangValidator(vo.glsl, string(k.id) & "_valonly")
    doAssert okVo, "glslangValidator failed for value-only " & string(k.id) & ":\n" & outVo

  echo "[PASS] sphere() and disk() derivative + value-only lowering, 1:1 line maps, and glslangValidator -S comp"

# ---------------------------------------------------------------------------
# 3. Constants needing decimal points & exact float32 round-trip
# ---------------------------------------------------------------------------
proc testFloatConstantsAndRoundTrip() =
  let trickyVals = [
    0.0'f32, -0.0'f32, 1.0'f32, -1.0'f32, 2.0'f32, -2.0'f32,
    0.5'f32, 100.0'f32, 1e-5'f32, -1e-7'f32, 1e20'f32,
    3.1415927'f32, 1.1754944e-38'f32, 3.4028234e+38'f32
  ]
  var b = kernelApi.initKernelBuilder("const_roundtrip")
  var acc = b.inputX()
  for v in trickyVals:
    let formatted = emitterApi.formatGlslFloat32(v)
    doAssert '.' in formatted or 'e' in formatted or 'E' in formatted,
      "GLSL float literal missing decimal/exponent: " & formatted
    let parsedBack = float32(parseFloat(formatted))
    doAssert parsedBack == v, "float32 round-trip mismatch for " & $v & " via " & formatted
    if classify(v) == fcNegZero:
      doAssert formatted == "-0.0"
    let node = b.lit(v)
    acc = b.add(acc, node)
  let built = b.finish()
  doAssert kernelApi.isOk(built)

  let shRep = checkLower(built.value)
  doAssert kernelApi.isOk(shRep)
  let (ok, outLog, _) = runGlslangValidator(shRep.value.glsl, "const_roundtrip")
  doAssert ok, "glslangValidator rejected tricky float32 constants:\n" & outLog

  echo "[PASS] float32 literal formatting (decimal/exponent guaranteed, bit-exact round-trip, glslangValidator OK)"

# ---------------------------------------------------------------------------
# 4. Source expansion budget enforcement (1 MiB default + custom budget)
# ---------------------------------------------------------------------------
proc testExpansionBudget() =
  # A) Custom tight budget against sphere(): must report KERN002 + contributing Span
  let sp = kernelApi.sphere()
  let fullBytes = checkLower(sp).value.glsl.len
  let tightBudget = fullBytes - 40
  let repTight = emitterApi.lowerWithBudget(sp, maxBytes = tightBudget, valueOnly = false)
  doAssert not kernelApi.isOk(repTight), "expected tight budget failure"
  doAssert repTight.issues.len == 1 and repTight.issues[0].code == "KERN002"
  doAssert repTight.issues[0].source.path == "src/kernel/api.nim"
  doAssert repTight.issues[0].source.line > 0'i32
  checkIssueSchemaFields(repTight.issues[0])

  # B) Exact budget succeeds
  let repExact = emitterApi.lowerWithBudget(sp, maxBytes = fullBytes, valueOnly = false)
  doAssert kernelApi.isOk(repExact)

  # C) Zero/negative budget rejected with KERN002
  let repZero = emitterApi.lowerWithBudget(sp, maxBytes = 0, valueOnly = false)
  doAssert not kernelApi.isOk(repZero) and repZero.issues[0].code == "KERN002"
  checkIssueSchemaFields(repZero.issues[0])

  # D) Max-op (4096-node) kernel fits cleanly under default 1 MiB budget and validates
  var ops4096 = newSeq[Instr](4096)
  ops4096[0] = Instr(op: Op.inputX, a: -1'i32, b: -1'i32, k: 0.0'f32,
                     source: Span(path: "tests/emitter/run.nim", line: 100'i32, column: 1'i32))
  for i in 1 ..< 4096:
    ops4096[i] = Instr(op: Op.add, a: int32(i - 1), b: 0'i32, k: 0.0'f32,
                       source: Span(path: "tests/emitter/run.nim", line: int32(100 + (i mod 50)), column: 5'i32))
  let bigK = Kernel(id: Id("big_4096"), ops: ops4096)
  let bigRep = checkLower(bigK)
  doAssert kernelApi.isOk(bigRep)
  doAssert bigRep.value.glsl.len < emitterApi.MaxShaderBytes
  # Tighter budget on bigK fails at the exact contributing span
  let bigFail = emitterApi.lowerWithBudget(bigK, maxBytes = 4096)
  doAssert not kernelApi.isOk(bigFail) and bigFail.issues[0].code == "KERN002"
  doAssert bigFail.issues[0].source.path == "tests/emitter/run.nim"
  doAssert bigFail.issues[0].source.line >= 100'i32
  checkIssueSchemaFields(bigFail.issues[0])

  echo "[PASS] shader expansion budget enforcement (1 MiB cap, exact-byte boundary, KERN002 + contributing Span)"

# ---------------------------------------------------------------------------
# 5. Mapped failure test with deliberately broken generated GLSL + glslangValidator
# ---------------------------------------------------------------------------
proc testMappedCompilerFailure() =
  # Lower disk() and inject a syntax/type error on the exact line of a known instruction
  let dk = kernelApi.disk()
  let good = checkLower(dk).value
  var lines = good.glsl.split('\n')

  # Op 2 is `mul(v0, v1)` (x * x); its primal line is index 9 + 2*2 = 13 (1-based line 14)
  let targetOpIdx = 2
  let targetLine0 = 9 + 2 * targetOpIdx
  let targetLine1 = int32(targetLine0 + 1)
  let expectedSpan = dk.ops[targetOpIdx].source
  doAssert good.lines[targetLine0] == expectedSpan

  # Corrupt that generated line with an undeclared symbol so glslangValidator fails there
  lines[targetLine0] = "  float v2 = (v0 * UNDECLARED_SYMBOL_FAULT);"
  let brokenShader = Shader(glsl: lines.join("\n"), lines: good.lines)

  let (ok, rawLog, _) = runGlslangValidator(brokenShader.glsl, "deliberate_fault")
  doAssert not ok, "deliberately broken GLSL unexpectedly passed glslangValidator!"

  let (glslLine, mappedSpan) = emitterApi.firstMappedSpan(brokenShader, rawLog)
  doAssert glslLine == targetLine1,
    "expected glslangValidator error on line " & $targetLine1 & ", got " & $glslLine & " from:\n" & rawLog
  doAssert mappedSpan == expectedSpan,
    "mapped span mismatch: got " & kernelApi.formatSpan(mappedSpan) &
    " expected " & kernelApi.formatSpan(expectedSpan)

  let annotated = emitterApi.mapGlslLog(brokenShader, rawLog)
  doAssert "[source: " & kernelApi.formatSpan(expectedSpan) & "]" in annotated,
    "annotated log missing mapped source span:\n" & annotated

  # Also verify Mesa & NVIDIA log formats map to the exact same Span
  let mesaLog = "0:" & $targetLine1 & "(18): error: `UNDECLARED_SYMBOL_FAULT' undeclared"
  let nvLog = "0(" & $targetLine1 & ") : error C1503: undefined variable \"UNDECLARED_SYMBOL_FAULT\""
  doAssert emitterApi.firstMappedSpan(brokenShader, mesaLog) == (targetLine1, expectedSpan)
  doAssert emitterApi.firstMappedSpan(brokenShader, nvLog) == (targetLine1, expectedSpan)

  # Out-of-range and boilerplate line queries return empty Span
  doAssert emitterApi.mapShaderLine(good, 0'i32) == Span()
  doAssert emitterApi.mapShaderLine(good, 1'i32) == Span()
  doAssert emitterApi.mapShaderLine(good, 9999'i32) == Span()

  echo "[PASS] mapped GLSL compile failure (glslangValidator, Mesa, NVIDIA logs -> exact author Span ",
       kernelApi.formatSpan(expectedSpan), ")"

# ---------------------------------------------------------------------------
# 6. Invalid kernel inputs rejected cleanly via Ticket K validation
# ---------------------------------------------------------------------------
proc testInvalidKernelRejection() =
  let badKernels = [
    Kernel(id: Id("empty"), ops: @[]),
    Kernel(id: Id(""), ops: @[Instr(op: Op.inputX, a: -1'i32, b: -1'i32, k: 0.0'f32)]),
    Kernel(id: Id("bad_idx"), ops: @[
      Instr(op: Op.inputX, a: -1'i32, b: -1'i32, k: 0.0'f32),
      Instr(op: Op.add, a: 0'i32, b: 5'i32, k: 0.0'f32)
    ]),
    Kernel(id: Id("nan_lit"), ops: @[
      Instr(op: Op.literal, a: -1'i32, b: -1'i32, k: NaN.float32)
    ])
  ]
  for bk in badKernels:
    let rep = checkLower(bk)
    doAssert not kernelApi.isOk(rep), "invalid kernel should fail lowering: " & string(bk.id)
    doAssert rep.value.glsl.len == 0 and rep.value.lines.len == 0
    doAssert rep.issues.len >= 1 and rep.issues[0].code == "KERN002"
    checkIssueSchemaFields(rep.issues[0])

    let repVo = emitterApi.lowerValueOnly(bk)
    doAssert not kernelApi.isOk(repVo) and repVo.issues[0].code == "KERN002"

  echo "[PASS] invalid kernels rejected with KERN002 and empty Shader output"

when isMainModule:
  testLowerSphereAndDisk()
  testFloatConstantsAndRoundTrip()
  testExpansionBudget()
  testMappedCompilerFailure()
  testInvalidKernelRejection()
  removeDir("/tmp/nim_emitter_glslang")

  let dkShader = checkLower(kernelApi.disk()).value
  echo "--- Sample dumpSourceMap(lower(disk())) ---"
  stdout.write(emitterApi.dumpSourceMap(dkShader))
  echo "ALL EMITTER TESTS PASSED"
