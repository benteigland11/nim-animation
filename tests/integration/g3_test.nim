## G3 Integration & Acceptance Test Suite (Ticket I, requires -d:animWithGl).
## Exercises end-to-end K -> E -> D on sphere & disk across N = 0, 1, 63, 64, 65, 1027,
## L + D coordinated std140 Scene UBO sentinel pass + bad-stride LAYOUT001 pre-dispatch abort,
## mapped GLSL compile error -> originating author Span (GL001),
## and live CLI `anim kernel sphere --dump --backend gl --out <dir>` under both
## software GL (LIBGL_ALWAYS_SOFTWARE=1) and physical hardware GL (LIBGL_ALWAYS_SOFTWARE=0).

when not defined(animWithGl):
  {.error: "g3_test.nim must be compiled with -d:animWithGl".}

import std/[algorithm, json, math, os, strutils]
import ../../contracts/v1
import ../../src/kernel/api as kernelApi
import ../../src/emitter/api as emitterApi
import ../../src/layout/api as layoutApi
import ../../src/device/api as deviceApi
import ../../src/driver/[cli, protocol]

proc oracleEval64(name: string, p: Vec4): array[5, float64] =
  let x = float64(p[0])
  let y = float64(p[1])
  let z = float64(p[2])
  let t = float64(p[3])
  if name == "sphere":
    let q = x - 2.0 * t
    let r = 1.0 + 0.5 * t
    result[0] = q * q + y * y + z * z - r * r
    result[1] = 2.0 * q
    result[2] = 2.0 * y
    result[3] = 2.0 * z
    result[4] = -4.0 * q - r
  else:
    result[0] = x * x + y * y - 1.0
    result[1] = 2.0 * x
    result[2] = 2.0 * y
    result[3] = 0.0
    result[4] = 0.0

proc buildSamples(name: string, n: int): seq[Vec4] =
  result = newSeqOfCap[Vec4](n)
  if n == 0: return
  let curated =
    if name == "sphere":
      @[
        [0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32],
        [1.0'f32, 0.0'f32, 0.0'f32, 0.0'f32],
        [-1.0'f32, 0.0'f32, 0.0'f32, 0.0'f32],
        [0.0'f32, 1.0'f32, 0.0'f32, 0.0'f32],
        [2.0'f32, 0.0'f32, 0.0'f32, 1.0'f32],
        [-3.25'f32, -1.5'f32, -2.75'f32, -0.5'f32]
      ]
    else:
      @[
        [0.0'f32, 0.0'f32, 0.0'f32, 0.0'f32],
        [1.0'f32, 0.0'f32, 0.0'f32, 0.0'f32],
        [0.6'f32, 0.8'f32, 0.0'f32, 0.0'f32],
        [-1.2'f32, 0.5'f32, 0.0'f32, 0.0'f32],
        [0.0'f32, -1.0'f32, 0.0'f32, 0.5'f32],
        [0.25'f32, -0.75'f32, 0.5'f32, 1.0'f32]
      ]
  for i in 0 ..< min(n, curated.len):
    result.add(curated[i])
  while result.len < n:
    let i = result.len
    let x = -2.0'f32 + float32(i mod 17) * 0.25'f32
    let y = -1.5'f32 + float32((i div 17) mod 13) * 0.25'f32
    let z = -1.0'f32 + float32((i div 221) mod 5) * 0.5'f32
    let t = float32(i mod 11) * 0.1'f32
    result.add([x, y, z, t])

proc testEndToEndKernel(name: string, kern: Kernel, preferHw: bool) =
  let shdRep = emitterApi.lower(kern)
  doAssert shdRep.issues.len == 0, "lower failed for " & name

  var ledger: deviceApi.ResourceCounters
  const sizes = [0, 1, 63, 64, 65, 1027]
  var maxOracleErr = 0.0
  var p99OracleErr = 0.0
  var maxCpuGlDelta = 0.0
  var devSummary = ""

  for n in sizes:
    let samples = buildSamples(name, n)
    let cpuRep = kernelApi.evaluateBatch(kern, samples)
    doAssert cpuRep.issues.len == 0
    let glRep = deviceApi.dispatchWithConfig(shdRep.value, samples, deviceApi.DispatchConfig(preferHardware: preferHw), ledger)
    doAssert glRep.issues.len == 0, "GL dispatch failed for " & name & " N=" & $n & ": " & $glRep.issues
    doAssert ledger.liveTotal() == 0'i32
    doAssert glRep.value.jets.len == n

    if n > 0:
      let d = glRep.value.device
      devSummary = $d.mode & " / " & d.vendor & " / " & d.renderer & " / " & d.glVersion
      var errs = newSeqOfCap[float64](n * 5)
      for i in 0 ..< n:
        let ref5 = oracleEval64(name, samples[i])
        let glJ = glRep.value.jets[i]
        let cpuJ = cpuRep.value[i]
        let gl5 = [float64(glJ.value), float64(glJ.d[0]), float64(glJ.d[1]), float64(glJ.d[2]), float64(glJ.d[3])]
        let cpu5 = [float64(cpuJ.value), float64(cpuJ.d[0]), float64(cpuJ.d[1]), float64(cpuJ.d[2]), float64(cpuJ.d[3])]
        for lane in 0 .. 4:
          let tol = 2e-5 + 3e-6 * abs(ref5[lane])
          let err = abs(gl5[lane] - ref5[lane])
          doAssert err <= tol, name & " N=" & $n & " sample=" & $i & " lane=" & $lane & " err=" & $err & " > tol=" & $tol
          errs.add(err)
          if err > maxOracleErr: maxOracleErr = err
          let dCg = abs(gl5[lane] - cpu5[lane])
          if dCg > maxCpuGlDelta: maxCpuGlDelta = dCg
      if n == 1027:
        errs.sort()
        p99OracleErr = errs[min(errs.high, int(floor(0.99 * float64(errs.len))))]

  echo "[PASS] G3 K->E->D (", name, ", N=0..1027, ", devSummary, "): maxOracleErr=",
    formatFloat(maxOracleErr, ffScientific, 2), " p99=", formatFloat(p99OracleErr, ffScientific, 2),
    " maxCpuVsGl=", formatFloat(maxCpuGlDelta, ffScientific, 2), " liveTotal=", ledger.liveTotal()

proc testStd140SentinelAndBadStride(preferHw: bool) =
  var ledger: deviceApi.ResourceCounters
  let expected = layoutApi.expectedSceneLayout()
  let okRep = deviceApi.runSceneSentinelPassWithLedger(
    expected, 2.5'f32, [4.0'f32, 3.3'f32, 7.0'f32],
    [[-3.0'f32, 5.0'f32, 4.0'f32], [1.25'f32, -0.75'f32, 2.0'f32]],
    ledger, preferHardware = preferHw
  )
  doAssert okRep.issues.len == 0 and okRep.value.dispatched
  doAssert ledger.liveTotal() == 0'i32

  let badLayout = layoutApi.mutateFieldStride(expected, "lights", 12'i32)
  let badRep = deviceApi.runSceneSentinelPassWithLedger(
    badLayout, 2.5'f32, [4.0'f32, 3.3'f32, 7.0'f32],
    [[-3.0'f32, 5.0'f32, 4.0'f32], [1.25'f32, -0.75'f32, 2.0'f32]],
    ledger, preferHardware = preferHw
  )
  doAssert badRep.issues.len >= 1 and badRep.issues[0].code == "LAYOUT001"
  doAssert not badRep.value.dispatched
  doAssert ledger.liveTotal() == 0'i32
  echo "[PASS] G3 L+D std140 UBO sentinel pass & bad-stride LAYOUT001 pre-dispatch abort (liveTotal=0)"

proc testMappedGlslCompileFailure(preferHw: bool) =
  let dsk = kernelApi.disk()
  let shdRep = emitterApi.lower(dsk)
  doAssert shdRep.issues.len == 0
  var lines = shdRep.value.glsl.splitLines()
  var targetIdx = -1
  for i, ln in lines:
    if ln.strip().startsWith("float v2 ="):
      targetIdx = i
      break
  doAssert targetIdx >= 0
  let expectedSpan = shdRep.value.lines[targetIdx]
  doAssert expectedSpan.path == "src/kernel/api.nim" and expectedSpan.line > 0
  lines[targetIdx] = "  float v2 = BROKEN_SYNTAX(v0, v1);"
  let brokenShader = Shader(glsl: lines.join("\n"), lines: shdRep.value.lines)
  var ledger: deviceApi.ResourceCounters
  let dispRep = deviceApi.dispatchWithConfig(
    brokenShader, @[[0.5'f32, 0.5'f32, 0.0'f32, 0.0'f32]],
    deviceApi.DispatchConfig(preferHardware: preferHw), ledger
  )
  doAssert dispRep.issues.len >= 1 and dispRep.issues[0].code == "GL001"
  doAssert dispRep.issues[0].source.path == expectedSpan.path
  doAssert dispRep.issues[0].source.line == expectedSpan.line
  doAssert ledger.liveTotal() == 0'i32
  echo "[PASS] G3 E+D mapped GLSL compile error -> ", dispRep.issues[0].source.path, ":", dispRep.issues[0].source.line

proc testCliKernelGl(preferHw: bool) =
  let tag = if preferHw: "hw" else: "sw"
  let outDir = "/tmp/nim_anim_g3_cli_" & tag
  if dirExists(outDir): removeDir(outDir)
  defer:
    if dirExists(outDir): removeDir(outDir)

  var args = @["kernel", "sphere", "--dump", "--backend", "gl", "--out", outDir]
  if preferHw: args.add("--prefer-hw")
  let res = executeCli(args)
  doAssert res.exitCode == ecOk, "CLI kernel gl failed: " & res.stdoutLine
  let js = parseJson(res.stdoutLine)
  doAssert js["status"].getStr() == "ok"
  doAssert js["kernel"]["gl"]["executed"].getBool()
  doAssert js["kernel"]["gl"]["std140SentinelOk"].getBool()
  doAssert js["kernel"]["gl"]["resourceLeaks"].getInt() == 0
  let expectedMode = if preferHw: "gl-hardware" else: "gl-software"
  doAssert js["backend"].getStr() == expectedMode, "expected " & expectedMode & ", got " & js["backend"].getStr()
  doAssert fileExists(outDir / "manifest.json")
  doAssert fileExists(outDir / "issues.jsonl")
  doAssert readFile(outDir / "issues.jsonl") == ""
  doAssert fileExists(outDir / "measurements.json")
  doAssert fileExists(outDir / "kernels" / "graph.txt")
  doAssert fileExists(outDir / "kernels" / "shader.comp")
  doAssert fileExists(outDir / "kernels" / "sourcemap.txt")
  doAssert fileExists(outDir / "kernels" / "reflection.json")
  echo "[PASS] G3 CLI `anim kernel sphere --dump --backend gl` (", expectedMode, ")"

proc main() =
  let preferHw = getEnv("LIBGL_ALWAYS_SOFTWARE", "1") == "0"
  testEndToEndKernel("sphere", kernelApi.sphere(), preferHw)
  testEndToEndKernel("disk", kernelApi.disk(), preferHw)
  testStd140SentinelAndBadStride(preferHw)
  testMappedGlslCompileFailure(preferHw)
  testCliKernelGl(preferHw)
  echo "PASS G3 Integration & Acceptance Suite (preferHardware=", preferHw, ")"

main()
