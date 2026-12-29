## Public entry point for Ticket D (Device and Readback).
## Isolated EGL/OpenGL 4.3+ compute backend implementing ports.Dispatch,
## capability probing, GLSL compiler error line-to-Span mapping, NaN sentinel
## detection, resource lifecycle accounting, and coordinated std140 Scene UBO
## reflection + sentinel dispatch with src/layout/.

{.compile: "gl_backend.c".}
{.passL: "-lEGL -lGL".}

import std/[math, os, strutils]
import ../../contracts/v1
import ../layout/api as layout

const
  NanSentinelBits* = 0x7FC0_DEAD'u32 ## Distinct quiet-NaN sentinel bit pattern
  ErrBufCap = 8192

type
  DeviceMode* = enum
    dmUnavailable    = "unavailable"
    dmValidationOnly = "validation-only"
    dmSoftware       = "software"
    dmHardware       = "hardware"

  ResourceCounters* = object
    displaysCreated*, displaysDestroyed*: int32
    contextsCreated*, contextsDestroyed*: int32
    surfacesCreated*, surfacesDestroyed*: int32
    shadersCreated*, shadersDestroyed*: int32
    programsCreated*, programsDestroyed*: int32
    buffersCreated*, buffersDestroyed*: int32

  DeviceLimits* = object
    maxWorkGroupCountX*, maxWorkGroupCountY*, maxWorkGroupCountZ*: int32
    maxWorkGroupSizeX*, maxWorkGroupSizeY*, maxWorkGroupSizeZ*: int32
    maxWorkGroupInvocations*: int32
    maxShaderStorageBufferBindings*: int32
    maxShaderStorageBlockSize*: int64
    maxUniformBlockSize*: int32
    uniformBufferOffsetAlignment*: int32
    shaderStorageBufferOffsetAlignment*: int32

  DeviceInfo* = object
    mode*: DeviceMode
    vendor*: string
    renderer*: string
    driver*: string
    glVersion*: string
    glslVersion*: string
    eglVersion*: string
    eglVendor*: string
    platform*: string
    glMajor*, glMinor*: int32
    limits*: DeviceLimits
    available*: bool
    errorDetail*: string

  DispatchConfig* = object
    preferHardware*: bool
    maxWorkGroupCountOverride*: int32
    maxSsboBytesOverride*: int64
    forceUnavailable*: bool

  DispatchResult* = object
    jets*: seq[Jet]
    device*: DeviceInfo

  SceneSentinelResult* = object
    dispatched*: bool
    reflected*: ReflectedBlock
    readback*: array[10, float32]
    packedBytes*: array[64, byte]
    device*: DeviceInfo

# --- Isolated C FFI declarations matching gl_backend.h ---
type
  CAnimGlStatus = cint
  CAnimGlLedger {.bycopy.} = object
    displays_created: int32
    displays_destroyed: int32
    contexts_created: int32
    contexts_destroyed: int32
    surfaces_created: int32
    surfaces_destroyed: int32
    shaders_created: int32
    shaders_destroyed: int32
    programs_created: int32
    programs_destroyed: int32
    buffers_created: int32
    buffers_destroyed: int32

  CAnimGlDeviceInfo {.bycopy.} = object
    vendor: array[256, char]
    renderer: array[256, char]
    driver: array[256, char]
    gl_version: array[256, char]
    glsl_version: array[256, char]
    egl_version: array[128, char]
    egl_vendor: array[128, char]
    platform: array[64, char]
    gl_major: int32
    gl_minor: int32
    is_software: int32
    max_wg_count: array[3, int32]
    max_wg_size: array[3, int32]
    max_wg_invocations: int32
    max_ssbo_bindings: int32
    max_ssbo_block_size: int64
    max_ubo_block_size: int32
    ubo_offset_alignment: int32
    ssbo_offset_alignment: int32

  CAnimGlReflectedField {.bycopy.} = object
    name: array[128, char]
    offset: int32
    gl_type: uint32
    array_size: int32
    array_stride: int32

  CAnimGlReflectedBlock {.bycopy.} = object
    name: array[128, char]
    binding: int32
    size: int32
    num_fields: int32
    fields: array[32, CAnimGlReflectedField]

  CAnimGlSceneSession {.bycopy.} = object
    display: pointer
    context: pointer
    surface: pointer
    shader: uint32
    program: uint32
    active: int32

const
  CStatusOk = 0.cint
  CStatusErrContext = 1.cint
  CStatusErrCapacity = 2.cint
  CStatusErrCompile = 3.cint
  CStatusErrLink = 4.cint
  CStatusErrGl = 5.cint
  CStatusErrReflect = 6.cint
  CStatusErrInvalid = 7.cint

proc anim_gl_probe(
  prefer_hardware: int32,
  out_info: ptr CAnimGlDeviceInfo,
  ledger: ptr CAnimGlLedger,
  err_buf: cstring,
  err_buf_cap: int32
): CAnimGlStatus {.importc, cdecl.}

proc anim_gl_dispatch_kernel(
  glsl_src: cstring,
  in_samples_vec4: ptr float32,
  out_values: ptr float32,
  out_derivs_vec4: ptr float32,
  n: int32,
  prefer_hardware: int32,
  max_wg_count_override: int32,
  max_ssbo_bytes_override: int64,
  out_info: ptr CAnimGlDeviceInfo,
  ledger: ptr CAnimGlLedger,
  err_buf: cstring,
  err_buf_cap: int32
): CAnimGlStatus {.importc, cdecl.}

proc anim_gl_scene_prepare(
  glsl_src: cstring,
  block_name: cstring,
  prefer_hardware: int32,
  session: ptr CAnimGlSceneSession,
  out_block: ptr CAnimGlReflectedBlock,
  out_info: ptr CAnimGlDeviceInfo,
  ledger: ptr CAnimGlLedger,
  err_buf: cstring,
  err_buf_cap: int32
): CAnimGlStatus {.importc, cdecl.}

proc anim_gl_scene_execute(
  session: ptr CAnimGlSceneSession,
  ubo_bytes: ptr uint8,
  ubo_size: int32,
  out_vals: ptr float32,
  out_float_count: int32,
  ledger: ptr CAnimGlLedger,
  err_buf: cstring,
  err_buf_cap: int32
): CAnimGlStatus {.importc, cdecl.}

proc anim_gl_scene_destroy(
  session: ptr CAnimGlSceneSession,
  ledger: ptr CAnimGlLedger
) {.importc, cdecl.}

# --- Conversion and helper procedures ---

func liveTotal*(c: ResourceCounters): int32 =
  (c.displaysCreated - c.displaysDestroyed) +
  (c.contextsCreated - c.contextsDestroyed) +
  (c.surfacesCreated - c.surfacesDestroyed) +
  (c.shadersCreated - c.shadersDestroyed) +
  (c.programsCreated - c.programsDestroyed) +
  (c.buffersCreated - c.buffersDestroyed)

func totalCreated*(c: ResourceCounters): int32 =
  c.displaysCreated + c.contextsCreated + c.surfacesCreated +
  c.shadersCreated + c.programsCreated + c.buffersCreated

proc accumulateLedger(dst: var ResourceCounters, src: CAnimGlLedger) =
  dst.displaysCreated += src.displays_created
  dst.displaysDestroyed += src.displays_destroyed
  dst.contextsCreated += src.contexts_created
  dst.contextsDestroyed += src.contexts_destroyed
  dst.surfacesCreated += src.surfaces_created
  dst.surfacesDestroyed += src.surfaces_destroyed
  dst.shadersCreated += src.shaders_created
  dst.shadersDestroyed += src.shaders_destroyed
  dst.programsCreated += src.programs_created
  dst.programsDestroyed += src.programs_destroyed
  dst.buffersCreated += src.buffers_created
  dst.buffersDestroyed += src.buffers_destroyed

func cArrayToString[N: static int](a: array[N, char]): string =
  var n = 0
  while n < N and a[n] != '\0':
    inc n
  result = newString(n)
  for i in 0 ..< n:
    result[i] = a[i]

func toDeviceInfo(c: CAnimGlDeviceInfo, ok: bool, errDetail: string): DeviceInfo =
  result = DeviceInfo(
    vendor: cArrayToString(c.vendor),
    renderer: cArrayToString(c.renderer),
    driver: cArrayToString(c.driver),
    glVersion: cArrayToString(c.gl_version),
    glslVersion: cArrayToString(c.glsl_version),
    eglVersion: cArrayToString(c.egl_version),
    eglVendor: cArrayToString(c.egl_vendor),
    platform: cArrayToString(c.platform),
    glMajor: c.gl_major,
    glMinor: c.gl_minor,
    limits: DeviceLimits(
      maxWorkGroupCountX: c.max_wg_count[0],
      maxWorkGroupCountY: c.max_wg_count[1],
      maxWorkGroupCountZ: c.max_wg_count[2],
      maxWorkGroupSizeX: c.max_wg_size[0],
      maxWorkGroupSizeY: c.max_wg_size[1],
      maxWorkGroupSizeZ: c.max_wg_size[2],
      maxWorkGroupInvocations: c.max_wg_invocations,
      maxShaderStorageBufferBindings: c.max_ssbo_bindings,
      maxShaderStorageBlockSize: c.max_ssbo_block_size,
      maxUniformBlockSize: c.max_ubo_block_size,
      uniformBufferOffsetAlignment: c.ubo_offset_alignment,
      shaderStorageBufferOffsetAlignment: c.ssbo_offset_alignment
    ),
    available: ok,
    errorDetail: errDetail
  )
  if ok:
    result.mode = if c.is_software != 0: dmSoftware else: dmHardware
  else:
    result.mode = dmUnavailable

func driverSummary(info: DeviceInfo): string =
  if info.renderer.len == 0 and info.vendor.len == 0:
    return "driver=unavailable"
  result = "vendor='" & info.vendor & "', renderer='" & info.renderer &
           "', gl='" & info.glVersion & "', mode=" & $info.mode

func makeIssue(code, stage, subject, message, hint: string,
               src: Span = Span(path: "", line: 0'i32, column: 0'i32)): Issue =
  Issue(
    code: code,
    message: message,
    hint: hint,
    stage: stage,
    severity: Severity.error,
    subject: Id(subject),
    source: src,
    tick: Tick(-1)
  )

func isNanSentinel*(v: float32): bool {.inline.} =
  cast[uint32](v) == NanSentinelBits

func nanSentinelFloat*(): float32 {.inline.} =
  cast[float32](NanSentinelBits)

func parseGlslLogLineNumber*(line: string): int32 =
  ## Extract a 1-based generated GLSL line number from common compiler log formats:
  ## - Mesa / Intel / AMD / llvmpipe: "0:12(5): error: ..." or "0:12: error: ..."
  ## - NVIDIA / glslang:              "0(12) : error C0000: ..."
  ## - Khronos / glslangValidator:    "ERROR: 0:12: ..."
  ## - Fallback:                      "line 12"
  let s = line.strip()
  if s.len == 0:
    return 0'i32

  # Format A: "<src>:<line>(" or "<src>:<line>:" (including "ERROR: 0:12: ...")
  var i = 0
  while i < s.len:
    if s[i] in {'0'..'9'}:
      var j = i
      while j < s.len and s[j] in {'0'..'9'}:
        inc j
      if j < s.len and s[j] == ':':
        var k = j + 1
        let lineStart = k
        while k < s.len and s[k] in {'0'..'9'}:
          inc k
        if k > lineStart and (k == s.len or s[k] in {'(', ':', ' '}):
          try:
            let num = parseInt(s[lineStart ..< k])
            if num > 0:
              return int32(num)
          except ValueError:
            discard
      elif j < s.len and s[j] == '(':
        # Format B: "<src>(<line>)"
        var k = j + 1
        let lineStart = k
        while k < s.len and s[k] in {'0'..'9'}:
          inc k
        if k > lineStart and k < s.len and s[k] == ')':
          try:
            let num = parseInt(s[lineStart ..< k])
            if num > 0:
              return int32(num)
          except ValueError:
            discard
      i = j
    else:
      inc i

  # Format C: "... line <N> ..."
  let lower = s.toLowerAscii()
  let idx = lower.find("line ")
  if idx >= 0:
    var k = idx + 5
    while k < s.len and s[k] == ' ':
      inc k
    let start = k
    while k < s.len and s[k] in {'0'..'9'}:
      inc k
    if k > start:
      try:
        let num = parseInt(s[start ..< k])
        if num > 0:
          return int32(num)
      except ValueError:
        discard
  return 0'i32

func mapCompileLogToSpan*(logText: string, lines: seq[Span]): tuple[span: Span, annotatedLog: string] =
  ## Map generated GLSL line numbers in the compiler log through shader.lines
  ## back to the originating source Span.
  var firstSpan = Span(path: "", line: 0'i32, column: 0'i32)
  var hasSpan = false
  var mappedLines: seq[string] = @[]

  for rawLine in logText.splitLines():
    let trimmed = rawLine.strip()
    if trimmed.len == 0:
      continue
    let genLine = parseGlslLogLineNumber(trimmed)
    if genLine >= 1'i32 and int(genLine) <= lines.len:
      let sp = lines[int(genLine) - 1]
      if sp.path.len > 0 or sp.line > 0'i32:
        if not hasSpan:
          firstSpan = sp
          hasSpan = true
        mappedLines.add(trimmed & " [source " & sp.path & ":" & $sp.line & ":" & $sp.column & "]")
      else:
        mappedLines.add(trimmed & " [generated line " & $genLine & "]")
    else:
      mappedLines.add(trimmed)

  result = (span: firstSpan, annotatedLog: mappedLines.join(" | "))

proc probeDeviceWithLedger*(ledger: var ResourceCounters,
                            preferHardware: bool = false): DeviceInfo =
  ## Probe EGL/OpenGL 4.3+ capabilities, updating resource lifecycle counters.
  var cInfo: CAnimGlDeviceInfo
  var cLedger: CAnimGlLedger
  var errBuf = newString(ErrBufCap)

  let st = anim_gl_probe(
    if preferHardware: 1'i32 else: 0'i32,
    addr cInfo,
    addr cLedger,
    cstring(errBuf),
    int32(ErrBufCap)
  )
  accumulateLedger(ledger, cLedger)
  doAssert ledger.liveTotal() == 0'i32, "EGL/GL resource leak detected in probeDevice"

  let errMsg = ($cstring(errBuf)).strip()
  result = toDeviceInfo(cInfo, st == CStatusOk, errMsg)
  if not result.available:
    if findExe("glslangValidator").len > 0:
      result.mode = dmValidationOnly
    else:
      result.mode = dmUnavailable

proc probeDevice*(preferHardware: bool = false): DeviceInfo =
  ## Probe available compute device capabilities honestly.
  ## Distinguishes hardware, software, validation-only, and unavailable modes.
  var ledger: ResourceCounters
  result = probeDeviceWithLedger(ledger, preferHardware)

proc dispatchWithConfig*(shader: Shader, inputs: seq[Vec4],
                         config: DispatchConfig,
                         ledger: var ResourceCounters): Report[DispatchResult] =
  ## Full compute dispatch with explicit config and resource counter tracking.
  if shader.glsl.len == 0:
    return Report[DispatchResult](
      issues: @[makeIssue(
        "GL001", "render", "shader",
        "Cannot dispatch empty GLSL compute shader.",
        "Emit a valid GLSL 430 compute shader before invoking device dispatch."
      )]
    )

  # SPEC §8.2: Empty input returns an empty result without dispatch.
  if inputs.len == 0:
    return Report[DispatchResult](
      value: DispatchResult(jets: @[], device: DeviceInfo(mode: dmUnavailable)),
      issues: @[]
    )

  if config.forceUnavailable:
    return Report[DispatchResult](
      issues: @[makeIssue(
        "GL001", "render", "device",
        "EGL/OpenGL 4.3+ compute device unavailable (forced unavailable test mode); no silent CPU fallback.",
        "Run on a host with EGL and OpenGL 4.3+ support or explicitly select the CPU reference backend."
      )]
    )

  let n = inputs.len
  if n > int(high(int32)):
    return Report[DispatchResult](
      issues: @[makeIssue(
        "CAP001", "render", "dispatch",
        "Input sample count " & $n & " exceeds int32 dispatch limit.",
        "Split the workload into deterministic batches."
      )]
    )

  # Prepare flat input buffer (binding 0, stride 16) and NaN-sentinel outputs
  # (binding 1 stride 4, binding 2 stride 16).
  var inFlat = newSeq[float32](n * 4)
  for i in 0 ..< n:
    let p = inputs[i]
    for lane in 0 .. 3:
      if classify(p[lane]) in {fcNan, fcInf, fcNegInf}:
        const laneNames = ["x", "y", "z", "t"]
        return Report[DispatchResult](
          issues: @[makeIssue(
            "NUM001", "render", "dispatch",
            "Nonfinite input sample at index " & $i & " lane " & laneNames[lane] &
              ": actual=" & $p[lane] & ", expected=finite float32.",
            "Ensure all input coordinates passed to compute dispatch are finite."
          )]
        )
      inFlat[i * 4 + lane] = p[lane]

  let sentinel = nanSentinelFloat()
  var outValues = newSeq[float32](n)
  var outDerivs = newSeq[float32](n * 4)
  for i in 0 ..< n:
    outValues[i] = sentinel
  for i in 0 ..< n * 4:
    outDerivs[i] = sentinel

  var cInfo: CAnimGlDeviceInfo
  var cLedger: CAnimGlLedger
  var errBuf = newString(ErrBufCap)

  let st = anim_gl_dispatch_kernel(
    cstring(shader.glsl),
    addr inFlat[0],
    addr outValues[0],
    addr outDerivs[0],
    int32(n),
    if config.preferHardware: 1'i32 else: 0'i32,
    config.maxWorkGroupCountOverride,
    config.maxSsboBytesOverride,
    addr cInfo,
    addr cLedger,
    cstring(errBuf),
    int32(ErrBufCap)
  )
  accumulateLedger(ledger, cLedger)
  doAssert ledger.liveTotal() == 0'i32, "EGL/GL resource leak detected in dispatch"

  let errMsg = ($cstring(errBuf)).strip()
  let devInfo = toDeviceInfo(cInfo, st != CStatusErrContext, errMsg)

  case st
  of CStatusOk:
    discard
  of CStatusErrContext:
    return Report[DispatchResult](
      issues: @[makeIssue(
        "GL001", "render", "device",
        "EGL/GL 4.3+ context initialization failed (" & driverSummary(devInfo) &
          "): " & errMsg,
        "Verify EGL/OpenGL 4.3+ drivers are available (e.g. EGL_PLATFORM=surfaceless LIBGL_ALWAYS_SOFTWARE=1); never silently fall back to CPU."
      )]
    )
  of CStatusErrCapacity:
    return Report[DispatchResult](
      issues: @[makeIssue(
        "CAP001", "render", "dispatch",
        "Compute dispatch exceeds device limits (" & driverSummary(devInfo) &
          "): " & errMsg,
        "Reduce batch size N or split the dispatch deterministically within device workgroup/SSBO limits."
      )]
    )
  of CStatusErrCompile:
    let mapped = mapCompileLogToSpan(errMsg, shader.lines)
    return Report[DispatchResult](
      issues: @[makeIssue(
        "GL001", "render", "shader",
        "GLSL compute shader compilation failed (" & driverSummary(devInfo) &
          "): " & mapped.annotatedLog,
        "Inspect the mapped source location and fix the generated GLSL expression.",
        mapped.span
      )]
    )
  of CStatusErrLink:
    return Report[DispatchResult](
      issues: @[makeIssue(
        "GL001", "render", "shader",
        "GLSL compute program linking failed (" & driverSummary(devInfo) &
          "): " & errMsg,
        "Check interface block and buffer binding declarations."
      )]
    )
  of CStatusErrGl, CStatusErrInvalid, CStatusErrReflect:
    return Report[DispatchResult](
      issues: @[makeIssue(
        "GL001", "render", "dispatch",
        "GL compute execution/readback error (" & driverSummary(devInfo) &
          "): " & errMsg,
        "Verify buffer bindings, memory barriers, and shader memory accesses."
      )]
    )
  else:
    return Report[DispatchResult](
      issues: @[makeIssue(
        "GL001", "render", "dispatch",
        "Unexpected GL backend status " & $st & " (" & driverSummary(devInfo) &
          "): " & errMsg,
        "Inspect driver logs and backend configuration."
      )]
    )

  # Inspect all 5 readback floats per sample for unwritten NaN sentinels or nonfinite values.
  var jets = newSeq[Jet](n)
  const derivLanes = ["dx", "dy", "dz", "dt"]
  for i in 0 ..< n:
    let v = outValues[i]
    if isNanSentinel(v):
      return Report[DispatchResult](
        issues: @[makeIssue(
          "NUM001", "render", "dispatch",
          "Unwritten NaN sentinel detected at sample " & $i &
            " lane value (expected finite float32, actual=NaN sentinel 0x7FC0DEAD; " &
            driverSummary(devInfo) & ").",
          "Check compute shader bounds guard and workgroup dispatch count ceil(N/64)."
        )]
      )
    if classify(v) in {fcNan, fcInf, fcNegInf}:
      return Report[DispatchResult](
        issues: @[makeIssue(
          "NUM001", "render", "dispatch",
          "Nonfinite primal value at sample " & $i &
            " lane value (expected finite float32, actual=" & $v & "; " &
            driverSummary(devInfo) & ").",
          "Check kernel domain and arithmetic for overflow or invalid operations."
        )]
      )

    var d: Vec4
    for lane in 0 .. 3:
      let dv = outDerivs[i * 4 + lane]
      if isNanSentinel(dv):
        return Report[DispatchResult](
          issues: @[makeIssue(
            "NUM001", "render", "dispatch",
            "Unwritten NaN sentinel detected at sample " & $i &
              " lane " & derivLanes[lane] &
              " (expected finite float32, actual=NaN sentinel 0x7FC0DEAD; " &
              driverSummary(devInfo) & ").",
            "Ensure the compute shader writes all four derivative components to binding 2."
          )]
        )
      if classify(dv) in {fcNan, fcInf, fcNegInf}:
        return Report[DispatchResult](
          issues: @[makeIssue(
            "NUM001", "render", "dispatch",
            "Nonfinite derivative at sample " & $i &
              " lane " & derivLanes[lane] &
              " (expected finite float32, actual=" & $dv & "; " &
              driverSummary(devInfo) & ").",
            "Check derivative rules and kernel input domain."
          )]
        )
      d[lane] = dv

    jets[i] = Jet(value: v, d: d)

  Report[DispatchResult](
    value: DispatchResult(jets: jets, device: devInfo),
    issues: @[]
  )

proc dispatch*(shader: Shader, inputs: seq[Vec4]): Report[seq[Jet]] {.nimcall.} =
  ## Public port implementation matching contracts/ports.Dispatch.
  var ledger: ResourceCounters
  let rep = dispatchWithConfig(shader, inputs, DispatchConfig(), ledger)
  if rep.issues.len > 0:
    return Report[seq[Jet]](value: @[], issues: rep.issues)
  Report[seq[Jet]](value: rep.value.jets, issues: @[])

proc toReflectedBlock(c: CAnimGlReflectedBlock): ReflectedBlock =
  result = ReflectedBlock(
    name: cArrayToString(c.name),
    binding: c.binding,
    size: c.size,
    fields: @[]
  )
  for i in 0 ..< int(c.num_fields):
    let cf = c.fields[i]
    result.fields.add(ReflectedField(
      name: cArrayToString(cf.name),
      offset: cf.offset,
      glType: cf.gl_type,
      scalarWidth: scalarWidthForGlType(cf.gl_type),
      components: componentsForGlType(cf.gl_type),
      arrayCount: cf.array_size,
      arrayStride: cf.array_stride
    ))

proc runSceneSentinelPassWithLedger*(
  expectedLayout: BlockLayout,
  time: float32,
  eye: Vec3,
  lights: array[2, Vec3],
  ledger: var ResourceCounters,
  preferHardware: bool = false
): Report[SceneSentinelResult] =
  ## Coordinated GL std140 Scene sentinel pass with src/layout/:
  ## 1. Compile & link the sentinel compute shader reading time, eye, lights[0], lights[1].
  ## 2. Reflect the Scene UBO via OpenGL 4.3 glGetProgramResourceiv BEFORE dispatch.
  ## 3. Validate reflected layout against expectedLayout -> return LAYOUT001 BEFORE
  ##    uploading or dispatching if anything disagrees.
  ## 4. Upload packScene bytes to UBO binding 0, dispatch, barrier, read back all 10
  ##    floats, verify no NaN sentinels and exact value match.
  let glslSrc = emitSceneSentinelComputeGlsl()
  var session: CAnimGlSceneSession
  var cBlock: CAnimGlReflectedBlock
  var cInfo: CAnimGlDeviceInfo
  var cLedger: CAnimGlLedger
  var errBuf = newString(ErrBufCap)

  let prepStatus = anim_gl_scene_prepare(
    cstring(glslSrc),
    cstring("Scene"),
    if preferHardware: 1'i32 else: 0'i32,
    addr session,
    addr cBlock,
    addr cInfo,
    addr cLedger,
    cstring(errBuf),
    int32(ErrBufCap)
  )
  accumulateLedger(ledger, cLedger)

  let errMsg = ($cstring(errBuf)).strip()
  let devInfo = toDeviceInfo(cInfo, prepStatus != CStatusErrContext, errMsg)

  if prepStatus != CStatusOk:
    doAssert ledger.liveTotal() == 0'i32, "EGL/GL resource leak on scene prepare failure"
    let code = if prepStatus == CStatusErrReflect: "LAYOUT001" else: "GL001"
    let stage = if prepStatus == CStatusErrReflect: "layout" else: "render"
    return Report[SceneSentinelResult](
      issues: @[makeIssue(
        code, stage, "Scene",
        "Scene sentinel prepare failed (" & driverSummary(devInfo) & "): " & errMsg,
        "Verify EGL/OpenGL 4.3+ availability and Scene uniform block declaration."
      )]
    )

  # Ensure session is ALWAYS destroyed whether reflection fails, execute fails, or succeeds.
  var destroyed = false
  template destroyNow() =
    if not destroyed:
      var dLedger: CAnimGlLedger
      anim_gl_scene_destroy(addr session, addr dLedger)
      accumulateLedger(ledger, dLedger)
      destroyed = true
      doAssert ledger.liveTotal() == 0'i32, "EGL/GL resource leak on scene destroy"

  try:
    let reflected = toReflectedBlock(cBlock)

    # Validate reflected GL UBO layout BEFORE uploading UBO or calling glDispatchCompute!
    let layoutIssues = validateReflectedLayout(expectedLayout, reflected)
    if layoutIssues.len > 0:
      destroyNow()
      return Report[SceneSentinelResult](
        value: SceneSentinelResult(dispatched: false, reflected: reflected, device: devInfo),
        issues: layoutIssues
      )

    let packed = packScene(time, eye, lights)
    var outVals: array[10, float32]
    let sentinel = nanSentinelFloat()
    for i in 0 .. 9:
      outVals[i] = sentinel

    var eLedger: CAnimGlLedger
    var execErr = newString(ErrBufCap)
    let execStatus = anim_gl_scene_execute(
      addr session,
      cast[ptr uint8](unsafeAddr packed[0]),
      int32(packed.len),
      addr outVals[0],
      10'i32,
      addr eLedger,
      cstring(execErr),
      int32(ErrBufCap)
    )
    accumulateLedger(ledger, eLedger)
    destroyNow()

    if execStatus != CStatusOk:
      let em = ($cstring(execErr)).strip()
      return Report[SceneSentinelResult](
        issues: @[makeIssue(
          "GL001", "render", "Scene",
          "Scene sentinel dispatch failed (" & driverSummary(devInfo) & "): " & em,
          "Inspect UBO binding 0 and SSBO binding 1 state."
        )]
      )

    let expectedVals: array[10, float32] = [
      time,
      eye[0], eye[1], eye[2],
      lights[0][0], lights[0][1], lights[0][2],
      lights[1][0], lights[1][1], lights[1][2]
    ]
    const slotNames = [
      "time", "eye.x", "eye.y", "eye.z",
      "lights[0].x", "lights[0].y", "lights[0].z",
      "lights[1].x", "lights[1].y", "lights[1].z"
    ]

    for i in 0 .. 9:
      if isNanSentinel(outVals[i]):
        return Report[SceneSentinelResult](
          issues: @[makeIssue(
            "NUM001", "render", "Scene." & slotNames[i],
            "Unwritten NaN sentinel read back for Scene." & slotNames[i] &
              " (" & driverSummary(devInfo) & ").",
            "Verify the sentinel compute shader executes and writes all 10 slots."
          )]
        )
      if cast[uint32](outVals[i]) != cast[uint32](expectedVals[i]):
        return Report[SceneSentinelResult](
          issues: @[makeIssue(
            "LAYOUT001", "layout", "Scene." & slotNames[i],
            "Scene UBO readback mismatch at " & slotNames[i] &
              ": expected " & $expectedVals[i] & ", actual " & $outVals[i] &
              " (" & driverSummary(devInfo) & ").",
            "Check std140 byte offsets and endianness in packScene."
          )]
        )

    return Report[SceneSentinelResult](
      value: SceneSentinelResult(
        dispatched: true,
        reflected: reflected,
        readback: outVals,
        packedBytes: packed,
        device: devInfo
      ),
      issues: @[]
    )
  finally:
    destroyNow()

proc runSceneSentinelPass*(
  expectedLayout: BlockLayout,
  time: float32,
  eye: Vec3,
  lights: array[2, Vec3],
  preferHardware: bool = false
): Report[SceneSentinelResult] =
  var ledger: ResourceCounters
  result = runSceneSentinelPassWithLedger(expectedLayout, time, eye, lights, ledger, preferHardware)
