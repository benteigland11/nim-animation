## Standalone acceptance tests for Ticket D (src/device).
## Tests ports.Dispatch, capability probing, N = 0, 1, 63, 64, 65, 1027 against
## an independent float64 analytic oracle, dropped-invocation NaN sentinel
## detection, GLSL compile-log source mapping (GL001), capacity rejection
## (CAP001), coordinated std140 UBO reflection + readback + bad-stride LAYOUT001
## pre-dispatch abort, and repeated create/destroy zero-leak resource counters.

import std/[algorithm, math, os, strutils]
import ../../contracts/v1
import ../../contracts/ports
import ../../src/layout/api as layout
import ../../src/device/api as device

const SphereKernelGlsl = """#version 430
layout(local_size_x = 64) in;
layout(std430, binding = 0) readonly buffer InSamples { vec4 p[]; };
layout(std430, binding = 1) writeonly buffer OutValues { float val[]; };
layout(std430, binding = 2) writeonly buffer OutDerivs { vec4 deriv[]; };
void main() {
  uint i = gl_GlobalInvocationID.x;
  if (i >= p.length()) return;
  float x = p[i].x;
  float y = p[i].y;
  float z = p[i].z;
  float t = p[i].w;
  float q = x - 2.0 * t;
  float r = 1.0 + 0.5 * t;
  val[i] = q * q + y * y + z * z - r * r;
  deriv[i] = vec4(2.0 * q, 2.0 * y, 2.0 * z, -4.0 * q - r);
}
"""

const DroppedLastValGlsl = """#version 430
layout(local_size_x = 64) in;
layout(std430, binding = 0) readonly buffer InSamples { vec4 p[]; };
layout(std430, binding = 1) writeonly buffer OutValues { float val[]; };
layout(std430, binding = 2) writeonly buffer OutDerivs { vec4 deriv[]; };
void main() {
  uint i = gl_GlobalInvocationID.x;
  if (i + 1u >= p.length()) return;
  val[i] = p[i].x;
  deriv[i] = vec4(1.0, 0.0, 0.0, 0.0);
}
"""

const DroppedLastDerivGlsl = """#version 430
layout(local_size_x = 64) in;
layout(std430, binding = 0) readonly buffer InSamples { vec4 p[]; };
layout(std430, binding = 1) writeonly buffer OutValues { float val[]; };
layout(std430, binding = 2) writeonly buffer OutDerivs { vec4 deriv[]; };
void main() {
  uint i = gl_GlobalInvocationID.x;
  if (i >= p.length()) return;
  val[i] = p[i].x;
  if (i + 1u < p.length()) {
    deriv[i] = vec4(1.0, 0.0, 0.0, 0.0);
  }
}
"""

func makeTestSamples(n: int): seq[Vec4] =
  result = newSeq[Vec4](n)
  for i in 0 ..< n:
    let x = float32(((i * 17) mod 113) - 56) / 19'f32
    let y = float32(((i * 31) mod 113) - 56) / 19'f32
    let z = float32(((i * 61) mod 113) - 56) / 19'f32
    let t = float32(((i * 43) mod 113) - 56) / 19'f32
    result[i] = [x, y, z, t]

func sphereOracleFloat64(p: Vec4): array[5, float64] =
  let x = float64(p[0])
  let y = float64(p[1])
  let z = float64(p[2])
  let t = float64(p[3])
  let q = x - 2.0 * t
  let r = 1.0 + 0.5 * t
  result[0] = q * q + y * y + z * z - r * r
  result[1] = 2.0 * q
  result[2] = 2.0 * y
  result[3] = 2.0 * z
  result[4] = -4.0 * q - r

proc assertValidIssue(iss: Issue, expectedCode, expectedStage: string) =
  doAssert iss.code == expectedCode, "expected " & expectedCode & ", got " & iss.code & " (" & iss.message & ")"
  doAssert iss.severity == Severity.error
  doAssert iss.stage == expectedStage, "expected stage " & expectedStage & ", got " & iss.stage
  doAssert iss.message.len > 0
  doAssert iss.hint.len > 0
  doAssert int64(iss.tick) >= -1'i64
  doAssert iss.source.line >= 0'i32
  doAssert iss.source.column >= 0'i32

proc testPortAndProbe(preferHw: bool) =
  # Exact contracts/ports.Dispatch assignment compile check (empty and non-empty).
  let checkDispatch: ports.Dispatch = device.dispatch
  let emptyRes = checkDispatch(Shader(glsl: SphereKernelGlsl, lines: @[]), @[])
  doAssert emptyRes.issues.len == 0
  doAssert emptyRes.value.len == 0

  let portSamples = makeTestSamples(65)
  let portRes = checkDispatch(Shader(glsl: SphereKernelGlsl, lines: @[]), portSamples)
  doAssert portRes.issues.len == 0, "ports.Dispatch failed: " & $portRes.issues
  doAssert portRes.value.len == 65
  for i in 0 ..< 65:
    let oracle = sphereOracleFloat64(portSamples[i])
    let got = portRes.value[i]
    doAssert abs(float64(got.value) - oracle[0]) <= 2e-5 + 3e-6 * abs(oracle[0])
    for lane in 0 .. 3:
      doAssert abs(float64(got.d[lane]) - oracle[lane + 1]) <= 2e-5 + 3e-6 * abs(oracle[lane + 1])

  var ledger: ResourceCounters
  let info = probeDeviceWithLedger(ledger, preferHardware = preferHw)
  doAssert ledger.liveTotal() == 0'i32
  doAssert info.available, "Expected GL 4.3+ compute device to be available: " & info.errorDetail
  doAssert info.glMajor > 4'i32 or (info.glMajor == 4'i32 and info.glMinor >= 3'i32)
  doAssert info.vendor.len > 0
  doAssert info.renderer.len > 0
  doAssert info.glVersion.len > 0
  doAssert info.limits.maxWorkGroupInvocations >= 64'i32
  doAssert info.limits.maxWorkGroupSizeX >= 64'i32
  doAssert info.limits.maxShaderStorageBufferBindings >= 3'i32
  doAssert info.limits.maxShaderStorageBlockSize >= 1024'i64
  doAssert info.limits.uniformBufferOffsetAlignment > 0'i32
  doAssert info.limits.shaderStorageBufferOffsetAlignment > 0'i32

  echo "DEVICE probe(preferHardware=", preferHw, "): mode=", info.mode,
       " platform=", info.platform,
       " vendor='", info.vendor, "'",
       " renderer='", info.renderer, "'",
       " driver='", info.driver, "'",
       " gl='", info.glVersion, "'",
       " maxWGX=", info.limits.maxWorkGroupCountX,
       " maxSSBO=", info.limits.maxShaderStorageBlockSize,
       " uboAlign=", info.limits.uniformBufferOffsetAlignment,
       " ssboAlign=", info.limits.shaderStorageBufferOffsetAlignment

  # Verify no silent CPU fallback when device is unavailable.
  var unavailLedger: ResourceCounters
  let unavailRep = dispatchWithConfig(
    Shader(glsl: SphereKernelGlsl, lines: @[]),
    makeTestSamples(4),
    DispatchConfig(forceUnavailable: true),
    unavailLedger
  )
  doAssert unavailRep.issues.len == 1
  assertValidIssue(unavailRep.issues[0], "GL001", "render")
  doAssert unavailLedger.liveTotal() == 0'i32

proc testDispatchMatrix(preferHw: bool) =
  let shader = Shader(glsl: SphereKernelGlsl, lines: @[])
  const sizes = [0, 1, 63, 64, 65, 1027]

  for n in sizes:
    var ledger: ResourceCounters
    let samples = makeTestSamples(n)
    let rep = dispatchWithConfig(
      shader, samples,
      DispatchConfig(preferHardware: preferHw),
      ledger
    )
    doAssert rep.issues.len == 0, "dispatch failed for N=" & $n & ": " & $rep.issues
    doAssert rep.value.jets.len == n
    doAssert ledger.liveTotal() == 0'i32

    if n == 0:
      # Must NOT open GL or allocate buffers for empty input.
      doAssert ledger.totalCreated() == 0'i32, "N=0 must not dispatch or allocate GL resources"
      continue

    var errors = newSeqOfCap[float64](n * 5)
    var maxErr = 0.0
    for i in 0 ..< n:
      let oracle = sphereOracleFloat64(samples[i])
      let got = rep.value.jets[i]
      let actual: array[5, float64] = [
        float64(got.value),
        float64(got.d[0]),
        float64(got.d[1]),
        float64(got.d[2]),
        float64(got.d[3])
      ]
      for lane in 0 .. 4:
        let err = abs(actual[lane] - oracle[lane])
        let tol = 2e-5 + 3e-6 * abs(oracle[lane])
        doAssert err <= tol,
          "N=" & $n & " sample " & $i & " lane " & $lane &
          ": actual=" & $actual[lane] & " ref=" & $oracle[lane] &
          " err=" & $err & " tol=" & $tol
        errors.add(err)
        if err > maxErr:
          maxErr = err

    errors.sort()
    let p99Idx = min(errors.len - 1, int(floor(0.99 * float64(errors.len - 1))))
    let p99Err = errors[p99Idx]
    if n == 1027:
      echo "DISPATCH N=", n, " (", rep.value.device.mode, " / ", rep.value.device.renderer,
           "): all 5 lanes verified; maxErr=", maxErr, " p99Err=", p99Err

proc testDroppedInvocationSentinels(preferHw: bool) =
  let samples = makeTestSamples(65)

  # Case 1: Dropped last invocation leaves both value[64] and deriv[64] unwritten.
  var l1: ResourceCounters
  let r1 = dispatchWithConfig(
    Shader(glsl: DroppedLastValGlsl, lines: @[]),
    samples,
    DispatchConfig(preferHardware: preferHw),
    l1
  )
  doAssert r1.issues.len == 1
  assertValidIssue(r1.issues[0], "NUM001", "render")
  doAssert "64" in r1.issues[0].message and "sentinel" in r1.issues[0].message.toLowerAscii()
  doAssert l1.liveTotal() == 0'i32

  # Case 2: Primal written for all, but deriv[64] unwritten.
  var l2: ResourceCounters
  let r2 = dispatchWithConfig(
    Shader(glsl: DroppedLastDerivGlsl, lines: @[]),
    samples,
    DispatchConfig(preferHardware: preferHw),
    l2
  )
  doAssert r2.issues.len == 1
  assertValidIssue(r2.issues[0], "NUM001", "render")
  doAssert "64" in r2.issues[0].message and "dx" in r2.issues[0].message and "sentinel" in r2.issues[0].message.toLowerAscii()
  doAssert l2.liveTotal() == 0'i32

proc testCompileErrorLineMapping(preferHw: bool) =
  let badLines = @[
    "#version 430",
    "layout(local_size_x = 64) in;",
    "layout(std430, binding = 0) readonly buffer InSamples { vec4 p[]; };",
    "layout(std430, binding = 1) writeonly buffer OutValues { float val[]; };",
    "layout(std430, binding = 2) writeonly buffer OutDerivs { vec4 deriv[]; };",
    "void main() {",
    "  uint i = gl_GlobalInvocationID.x;",
    "  if (i >= p.length()) return;",
    "  float broken = undeclared_symbol_xyz + p[i].x;", # generated line 9
    "  val[i] = broken;",
    "  deriv[i] = vec4(1.0, 0.0, 0.0, 0.0);",
    "}"
  ]
  var spans = newSeq[Span](badLines.len)
  let expectedSpan = Span(path: "examples/sphere_field.nim", line: 42'i32, column: 13'i32)
  spans[8] = expectedSpan # index = generated line 9 - 1

  var ledger: ResourceCounters
  let rep = dispatchWithConfig(
    Shader(glsl: badLines.join("\n") & "\n", lines: spans),
    makeTestSamples(4),
    DispatchConfig(preferHardware: preferHw),
    ledger
  )
  doAssert rep.issues.len == 1
  assertValidIssue(rep.issues[0], "GL001", "render")
  doAssert rep.issues[0].source == expectedSpan,
    "expected mapped span " & $expectedSpan & ", got " & $rep.issues[0].source &
    " (msg: " & rep.issues[0].message & ")"
  doAssert "examples/sphere_field.nim:42:13" in rep.issues[0].message
  doAssert ledger.buffersCreated == 0'i32, "must not allocate SSBOs when shader compile fails"
  doAssert ledger.liveTotal() == 0'i32

proc testCapacityLimitsBeforeAllocation(preferHw: bool) =
  let shader = Shader(glsl: SphereKernelGlsl, lines: @[])
  let samples = makeTestSamples(128) # requires 2 workgroups, 2048 bytes in binding 0

  var lWg: ResourceCounters
  let rWg = dispatchWithConfig(
    shader, samples,
    DispatchConfig(preferHardware: preferHw, maxWorkGroupCountOverride: 1'i32),
    lWg
  )
  doAssert rWg.issues.len == 1
  assertValidIssue(rWg.issues[0], "CAP001", "render")
  doAssert lWg.buffersCreated == 0'i32, "must reject before buffer allocation"
  doAssert lWg.liveTotal() == 0'i32

  var lSsbo: ResourceCounters
  let rSsbo = dispatchWithConfig(
    shader, samples,
    DispatchConfig(preferHardware: preferHw, maxSsboBytesOverride: 512'i64),
    lSsbo
  )
  doAssert rSsbo.issues.len == 1
  assertValidIssue(rSsbo.issues[0], "CAP001", "render")
  doAssert lSsbo.buffersCreated == 0'i32, "must reject before buffer allocation"
  doAssert lSsbo.liveTotal() == 0'i32

proc testStd140SceneSentinelPass(preferHw: bool) =
  let timeVal = -3.625'f32
  let eyeVal: Vec3 = [1.25'f32, -7.5'f32, 4.125'f32]
  let lightsVal: array[2, Vec3] = [
    [-10.5'f32, 22.75'f32, -0.375'f32],
    [108.25'f32, -0.0625'f32, 55.5'f32]
  ]

  # 1. Valid canonical std140 layout -> reflects via OpenGL 4.3, uploads packScene,
  #    dispatches sentinel shader, and reads back all 10 floats bit-for-bit.
  var goodLedger: ResourceCounters
  let goodRep = runSceneSentinelPassWithLedger(
    expectedSceneLayout(), timeVal, eyeVal, lightsVal,
    goodLedger, preferHardware = preferHw
  )
  doAssert goodRep.issues.len == 0, "scene sentinel pass failed: " & $goodRep.issues
  doAssert goodRep.value.dispatched == true
  doAssert goodRep.value.reflected.name == "Scene"
  doAssert goodRep.value.reflected.size == 64'i32
  doAssert goodRep.value.reflected.fields.len == 3
  doAssert goodLedger.liveTotal() == 0'i32
  doAssert goodLedger.buffersCreated == 2'i32 and goodLedger.buffersDestroyed == 2'i32

  let expected10: array[10, float32] = [
    timeVal,
    eyeVal[0], eyeVal[1], eyeVal[2],
    lightsVal[0][0], lightsVal[0][1], lightsVal[0][2],
    lightsVal[1][0], lightsVal[1][1], lightsVal[1][2]
  ]
  for i in 0 .. 9:
    doAssert cast[uint32](goodRep.value.readback[i]) == cast[uint32](expected10[i]),
      "UBO readback mismatch at slot " & $i

  # 2. Bad stride mutation -> LAYOUT001 BEFORE dispatch, zero buffers allocated, zero leaks!
  var badStrideLedger: ResourceCounters
  let badStrideLayout = mutateFieldStride(expectedSceneLayout(), "lights", 12'i32)
  let badStrideRep = runSceneSentinelPassWithLedger(
    badStrideLayout, timeVal, eyeVal, lightsVal,
    badStrideLedger, preferHardware = preferHw
  )
  doAssert badStrideRep.issues.len == 1
  assertValidIssue(badStrideRep.issues[0], "LAYOUT001", "layout")
  doAssert badStrideRep.value.dispatched == false, "must abort BEFORE dispatch on LAYOUT001"
  doAssert badStrideLedger.buffersCreated == 0'i32, "must not upload UBO or allocate SSBO after LAYOUT001"
  doAssert badStrideLedger.liveTotal() == 0'i32

  # 3. Bad offset mutation -> LAYOUT001 BEFORE dispatch, zero buffers allocated, zero leaks!
  var badOffLedger: ResourceCounters
  let badOffLayout = mutateFieldOffset(expectedSceneLayout(), "eye", 12'i32)
  let badOffRep = runSceneSentinelPassWithLedger(
    badOffLayout, timeVal, eyeVal, lightsVal,
    badOffLedger, preferHardware = preferHw
  )
  doAssert badOffRep.issues.len == 1
  assertValidIssue(badOffRep.issues[0], "LAYOUT001", "layout")
  doAssert badOffRep.value.dispatched == false
  doAssert badOffLedger.buffersCreated == 0'i32
  doAssert badOffLedger.liveTotal() == 0'i32

proc testRepeatedLifecycleLeakCheck(preferHw: bool) =
  var ledger: ResourceCounters
  let goodShader = Shader(glsl: SphereKernelGlsl, lines: @[])
  let badShader = Shader(glsl: "#version 430\nvoid main() { bad_ident(); }\n", lines: @[])
  let samples = makeTestSamples(64)
  let eye: Vec3 = [1'f32, 2'f32, 3'f32]
  let lights: array[2, Vec3] = [[4'f32, 5'f32, 6'f32], [7'f32, 8'f32, 9'f32]]

  for iter in 0 ..< 25:
    case iter mod 5
    of 0:
      let r = dispatchWithConfig(goodShader, samples, DispatchConfig(preferHardware: preferHw), ledger)
      doAssert r.issues.len == 0
    of 1:
      let r = dispatchWithConfig(badShader, samples, DispatchConfig(preferHardware: preferHw), ledger)
      doAssert r.issues.len == 1 and r.issues[0].code == "GL001"
    of 2:
      let r = dispatchWithConfig(goodShader, samples, DispatchConfig(preferHardware: preferHw, maxWorkGroupCountOverride: 0, maxSsboBytesOverride: 16), ledger)
      doAssert r.issues.len == 1 and r.issues[0].code == "CAP001"
    of 3:
      let r = runSceneSentinelPassWithLedger(expectedSceneLayout(), float32(iter), eye, lights, ledger, preferHardware = preferHw)
      doAssert r.issues.len == 0 and r.value.dispatched
    else:
      let r = runSceneSentinelPassWithLedger(mutateFieldStride(expectedSceneLayout(), "lights", 8'i32), float32(iter), eye, lights, ledger, preferHardware = preferHw)
      doAssert r.issues.len == 1 and r.issues[0].code == "LAYOUT001" and not r.value.dispatched
    doAssert ledger.liveTotal() == 0'i32, "leak at iteration " & $iter

  doAssert ledger.displaysCreated == ledger.displaysDestroyed and ledger.displaysCreated >= 25'i32
  doAssert ledger.contextsCreated == ledger.contextsDestroyed and ledger.contextsCreated >= 25'i32
  doAssert ledger.surfacesCreated == ledger.surfacesDestroyed
  doAssert ledger.shadersCreated == ledger.shadersDestroyed and ledger.shadersCreated >= 20'i32
  doAssert ledger.programsCreated == ledger.programsDestroyed and ledger.programsCreated >= 15'i32
  doAssert ledger.buffersCreated == ledger.buffersDestroyed and ledger.buffersCreated >= 25'i32
  doAssert ledger.liveTotal() == 0'i32

  echo "LIFECYCLE 25 mixed cycles: displays=", ledger.displaysCreated, "/", ledger.displaysDestroyed,
       " contexts=", ledger.contextsCreated, "/", ledger.contextsDestroyed,
       " surfaces=", ledger.surfacesCreated, "/", ledger.surfacesDestroyed,
       " shaders=", ledger.shadersCreated, "/", ledger.shadersDestroyed,
       " programs=", ledger.programsCreated, "/", ledger.programsDestroyed,
       " buffers=", ledger.buffersCreated, "/", ledger.buffersDestroyed,
       " liveTotal=", ledger.liveTotal()

proc main() =
  let preferHw = getEnv("LIBGL_ALWAYS_SOFTWARE", "") != "1"
  testPortAndProbe(preferHw)
  testDispatchMatrix(preferHw)
  testDroppedInvocationSentinels(preferHw)
  testCompileErrorLineMapping(preferHw)
  testCapacityLimitsBeforeAllocation(preferHw)
  testStd140SceneSentinelPass(preferHw)
  testRepeatedLifecycleLeakCheck(preferHw)
  echo "PASS device tests (preferHardware=", preferHw, ", LIBGL_ALWAYS_SOFTWARE='", getEnv("LIBGL_ALWAYS_SOFTWARE", ""), "')"

main()
