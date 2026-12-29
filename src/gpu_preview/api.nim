## Persistent EGL/OpenGL 4.3+ GPU Compute Preview Session & 1280x720 Raytracer
## (Ticket G5-GPU, SPEC §§8, 9.1, 9.2, 10, 15).
##
## Owns: src/gpu_preview/
## Key properties:
## - All GL/EGL C bindings guarded under `when defined(animWithGl):` so `--core`
##   builds compile with ZERO GL/EGL link dependencies and return `CAP001` cleanly
##   (no silent CPU fallback).
## - Zero shared mutable globals: all state lives in the caller-owned `GpuSession`.
## - Generation-counted handles (`HandleId{slot, gen, kind}`) reject stale handles
##   after release or simulated context loss (`invalidateContext`), and sessions
##   rebuild cleanly from immutable CPU config (`rebuildGpuSession`).
## - Reuses persistent EGL context, SHA-256-keyed compiled compute programs, UBO,
##   SSBOs, and `GL_TIME_ELAPSED` timer queries across frames.

when defined(animWithGl):
  {.compile: "gl_session.c".}
  {.passL: "-lEGL -lGL".}

import std/tables
import ../../contracts/v1
when defined(animWithGl):
  import std/math
  import ../math/api as mathApi
  import ../indicator/api as indApi
import ./shaders

export shaders

const
  MaxPreviewBoxes* = 4096'i32
  MaxPreviewPixels* = 16_777_216'i64
when defined(animWithGl):
  const ErrBufCap = 4096

type
  GpuDeviceMode* = enum
    gdmUnavailable = "unavailable"
    gdmSoftware    = "software"
    gdmHardware    = "hardware"

  HandleKind* = enum
    hkProgram = "program"
    hkBuffer  = "buffer"

  HandleId* = object
    slot*: uint32
    gen*: uint32
    kind*: HandleKind

  SessionLedger* = object
    displaysCreated*, displaysDestroyed*: int32
    contextsCreated*, contextsDestroyed*: int32
    surfacesCreated*, surfacesDestroyed*: int32
    shadersCreated*, shadersDestroyed*: int32
    programsCreated*, programsDestroyed*: int32
    buffersCreated*, buffersDestroyed*: int32
    queriesCreated*, queriesDestroyed*: int32

  GpuDeviceInfo* = object
    mode*: GpuDeviceMode
    vendor*: string
    renderer*: string
    driver*: string
    glVersion*: string
    glslVersion*: string
    platform*: string
    isDiscrete*: bool
    deviceIndex*: int32
    candidateCount*: int32
    glMajor*, glMinor*: int32
    maxWorkGroupCountX*, maxWorkGroupCountY*: int32
    maxWorkGroupInvocations*: int32
    maxSsboBlockSize*: int64
    available*: bool

  GpuTiming* = object
    uploadMs*: float64
    gpuExecMs*: float64
    readbackMs*: float64
    totalMs*: float64
    shaderCacheHit*: bool

  GpuFrameResult* = object
    image*: Image
    timing*: GpuTiming
    device*: GpuDeviceInfo
    programHandle*: HandleId

  GpuSessionOptions* = object
    preferHardware*: bool

when defined(animWithGl):
  type
    CAnimSessionStatus = cint

    CAnimSessionLedger {.bycopy.} = object
      displays_created, displays_destroyed: int32
      contexts_created, contexts_destroyed: int32
      surfaces_created, surfaces_destroyed: int32
      shaders_created, shaders_destroyed: int32
      programs_created, programs_destroyed: int32
      buffers_created, buffers_destroyed: int32
      queries_created, queries_destroyed: int32

    CAnimSessionDeviceInfo {.bycopy.} = object
      vendor: array[256, char]
      renderer: array[256, char]
      driver: array[256, char]
      gl_version: array[256, char]
      glsl_version: array[256, char]
      platform: array[64, char]
      gl_major, gl_minor: int32
      is_software, is_discrete: int32
      device_index, candidate_count: int32
      max_wg_count_x, max_wg_count_y, max_wg_invocations: int32
      max_ssbo_block_size: int64

    CAnimProgramSlot {.bycopy.} = object
      gl_program: uint32
      generation: uint32
      occupied: int32

    CAnimGpuSession {.bycopy.} = object
      display: pointer
      context: pointer
      surface: pointer
      active: int32
      context_lost: int32
      context_generation: uint32
      prefer_hardware: int32
      programs: array[16, CAnimProgramSlot]
      ubo_camera: uint32
      ssbo_boxes: uint32
      ssbo_boxes_capacity: int32
      ssbo_rgba: uint32
      ssbo_depth: uint32
      ssbo_labels: uint32
      frame_width: int32
      frame_height: int32
      timer_query: uint32
      info: CAnimSessionDeviceInfo

    CAnimGpuFrameTiming {.bycopy.} = object
      upload_ms: float64
      gpu_exec_ms: float64
      readback_ms: float64
      total_ms: float64

  const
    CSessOk = 0.cint
    CSessErrCapacity = 5.cint
    CSessErrLost = 6.cint
    CSessErrStale = 7.cint

  proc anim_gpu_enumerate_devices(
    out_devices: ptr CAnimSessionDeviceInfo,
    max_devices: int32,
    ledger: ptr CAnimSessionLedger
  ): int32 {.importc, cdecl.}

  proc anim_gpu_session_init(
    sess: ptr CAnimGpuSession,
    prefer_hardware: int32,
    ledger: ptr CAnimSessionLedger,
    err_buf: cstring,
    err_buf_cap: int32
  ): CAnimSessionStatus {.importc, cdecl.}

  proc anim_gpu_session_destroy(
    sess: ptr CAnimGpuSession,
    ledger: ptr CAnimSessionLedger
  ) {.importc, cdecl.}

  proc anim_gpu_session_invalidate(
    sess: ptr CAnimGpuSession,
    ledger: ptr CAnimSessionLedger
  ) {.importc, cdecl.}

  proc anim_gpu_session_create_program(
    sess: ptr CAnimGpuSession,
    glsl_src: cstring,
    out_slot: ptr uint32,
    out_gen: ptr uint32,
    ledger: ptr CAnimSessionLedger,
    err_buf: cstring,
    err_buf_cap: int32
  ): CAnimSessionStatus {.importc, cdecl.}

  proc anim_gpu_session_release_program(
    sess: ptr CAnimGpuSession,
    slot: uint32,
    gen: uint32,
    ledger: ptr CAnimSessionLedger
  ): CAnimSessionStatus {.importc, cdecl.}

  proc anim_gpu_session_is_program_valid(
    sess: ptr CAnimGpuSession,
    slot: uint32,
    gen: uint32
  ): int32 {.importc, cdecl.}

  proc anim_gpu_session_render_frame(
    sess: ptr CAnimGpuSession,
    prog_slot: uint32,
    prog_gen: uint32,
    camera_ubo_floats: ptr float32,
    boxes_ssbo_floats: ptr float32,
    box_count: int32,
    width: int32,
    height: int32,
    out_rgba: ptr float32,
    out_depth: ptr float32,
    out_labels: ptr uint32,
    out_timing: ptr CAnimGpuFrameTiming,
    ledger: ptr CAnimSessionLedger,
    err_buf: cstring,
    err_buf_cap: int32
  ): CAnimSessionStatus {.importc, cdecl.}

type
  GpuSession* = object
    options*: GpuSessionOptions
    active*: bool
    contextLost*: bool
    contextGeneration*: uint32
    device*: GpuDeviceInfo
    ledger*: SessionLedger
    programCache*: Table[string, HandleId] # sha256(glsl) -> HandleId
    when defined(animWithGl):
      raw: CAnimGpuSession

func defaultGpuSessionOptions*(preferHardware: bool = true): GpuSessionOptions =
  GpuSessionOptions(preferHardware: preferHardware)

func liveTotal*(l: SessionLedger): int32 =
  (l.displaysCreated - l.displaysDestroyed) +
  (l.contextsCreated - l.contextsDestroyed) +
  (l.surfacesCreated - l.surfacesDestroyed) +
  (l.shadersCreated - l.shadersDestroyed) +
  (l.programsCreated - l.programsDestroyed) +
  (l.buffersCreated - l.buffersDestroyed) +
  (l.queriesCreated - l.queriesDestroyed)

func makePreviewIssue(code, stage, subject, message, hint: string,
                      tick: Tick = Tick(-1)): Issue =
  let safeT = if int64(tick) >= -1'i64: tick else: Tick(-1)
  Issue(
    code: code,
    message: message,
    hint: hint,
    stage: stage,
    severity: Severity.error,
    subject: Id(subject),
    source: Span(path: "", line: 0'i32, column: 0'i32),
    tick: safeT
  )

when defined(animWithGl):
  func cStr[N: static int](a: array[N, char]): string =
    var n = 0
    while n < N and a[n] != '\0':
      inc n
    result = newString(n)
    for i in 0 ..< n:
      result[i] = a[i]

  proc addLedger(dst: var SessionLedger, src: CAnimSessionLedger) =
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
    dst.queriesCreated += src.queries_created
    dst.queriesDestroyed += src.queries_destroyed

  func toDeviceInfo(c: CAnimSessionDeviceInfo, ok: bool): GpuDeviceInfo =
    GpuDeviceInfo(
      mode: if not ok: gdmUnavailable
            elif c.is_software != 0: gdmSoftware
            else: gdmHardware,
      vendor: cStr(c.vendor),
      renderer: cStr(c.renderer),
      driver: cStr(c.driver),
      glVersion: cStr(c.gl_version),
      glslVersion: cStr(c.glsl_version),
      platform: cStr(c.platform),
      isDiscrete: c.is_discrete != 0,
      deviceIndex: c.device_index,
      candidateCount: c.candidate_count,
      glMajor: c.gl_major,
      glMinor: c.gl_minor,
      maxWorkGroupCountX: c.max_wg_count_x,
      maxWorkGroupCountY: c.max_wg_count_y,
      maxWorkGroupInvocations: c.max_wg_invocations,
      maxSsboBlockSize: c.max_ssbo_block_size,
      available: ok
    )

proc enumerateGpuDevices*(): seq[GpuDeviceInfo] =
  ## Enumerate all accessible EGL OpenGL 4.3+ compute devices on the host.
  ## Returns empty seq when built without `-d:animWithGl`.
  result = @[]
  when defined(animWithGl):
    var rawDevs: array[16, CAnimSessionDeviceInfo]
    var cLedger: CAnimSessionLedger
    let count = anim_gpu_enumerate_devices(addr rawDevs[0], 16'i32, addr cLedger)
    var tmpLedger: SessionLedger
    addLedger(tmpLedger, cLedger)
    doAssert tmpLedger.liveTotal() == 0'i32, "Resource leak during enumerateGpuDevices"
    for i in 0 ..< int(count):
      result.add(toDeviceInfo(rawDevs[i], true))

proc initGpuSession*(opts: GpuSessionOptions = defaultGpuSessionOptions()): Report[GpuSession] =
  ## Initialize a persistent EGL/OpenGL 4.3+ compute session.
  ## Returns CAP001 when built without `-d:animWithGl` (never silently falls back to CPU!).
  when not defined(animWithGl):
    discard opts
    return Report[GpuSession](
      issues: @[makePreviewIssue(
        "CAP001", "render", "gpu_preview",
        "Persistent GPU preview session requested, but binary was built without GL support (-d:animWithGl); no silent CPU fallback.",
        "Rebuild with -d:animWithGl (e.g. ./build.sh --full) or select the CPU reference renderer."
      )]
    )
  else:
    var sess = GpuSession(
      options: opts,
      active: false,
      contextLost: false,
      contextGeneration: 0'u32,
      programCache: initTable[string, HandleId]()
    )
    var cLedger: CAnimSessionLedger
    var errBuf = newString(ErrBufCap)
    let st = anim_gpu_session_init(
      addr sess.raw,
      if opts.preferHardware: 1'i32 else: 0'i32,
      addr cLedger,
      cstring(errBuf),
      int32(ErrBufCap)
    )
    addLedger(sess.ledger, cLedger)
    if st != CSessOk:
      doAssert sess.ledger.liveTotal() == 0'i32, "Resource leak on failed session init"
      return Report[GpuSession](
        issues: @[makePreviewIssue(
          "GL001", "render", "gpu_preview",
          "Failed to initialize persistent EGL/GL 4.3+ session: " & $cstring(errBuf),
          "Verify EGL and OpenGL 4.3+ drivers are accessible."
        )]
      )
    sess.active = true
    sess.contextLost = false
    sess.contextGeneration = sess.raw.context_generation
    sess.device = toDeviceInfo(sess.raw.info, true)
    Report[GpuSession](value: sess, issues: @[])

proc destroyGpuSession*(session: var GpuSession) =
  ## Deterministically destroy all persistent GL/EGL resources owned by `session`.
  when defined(animWithGl):
    var cLedger: CAnimSessionLedger
    anim_gpu_session_destroy(addr session.raw, addr cLedger)
    addLedger(session.ledger, cLedger)
  session.programCache.clear()
  session.active = false
  session.contextLost = false

proc invalidateContext*(session: var GpuSession): Issue =
  ## Simulate GPU context loss (SPEC §10): releases all live GL handles, bumps
  ## every handle slot generation so prior HandleIds become permanently stale,
  ## marks session as lost, and reports `GL001`.
  when defined(animWithGl):
    var cLedger: CAnimSessionLedger
    anim_gpu_session_invalidate(addr session.raw, addr cLedger)
    addLedger(session.ledger, cLedger)
  session.programCache.clear()
  session.active = false
  session.contextLost = true
  makePreviewIssue(
    "GL001", "render", "gpu_preview",
    "GPU context lost (contextGeneration=" & $session.contextGeneration &
      "); all dependent handles invalidated.",
    "Call rebuildGpuSession(session) to rebuild the persistent GL context from immutable CPU state."
  )

proc rebuildGpuSession*(session: var GpuSession): seq[Issue] =
  ## Rebuild a persistent GPU session from its immutable `session.options` after
  ## context loss, keeping all pre-loss HandleIds permanently invalidated.
  when not defined(animWithGl):
    return @[makePreviewIssue(
      "CAP001", "render", "gpu_preview",
      "Cannot rebuild GPU session without -d:animWithGl.",
      "Rebuild binary with -d:animWithGl."
    )]
  else:
    var cLedger: CAnimSessionLedger
    var errBuf = newString(ErrBufCap)
    let st = anim_gpu_session_init(
      addr session.raw,
      if session.options.preferHardware: 1'i32 else: 0'i32,
      addr cLedger,
      cstring(errBuf),
      int32(ErrBufCap)
    )
    addLedger(session.ledger, cLedger)
    session.programCache.clear()
    if st != CSessOk:
      session.active = false
      session.contextLost = true
      return @[makePreviewIssue(
        "GL001", "render", "gpu_preview",
        "Failed to rebuild GPU session after context loss: " & $cstring(errBuf),
        "Verify EGL/OpenGL device availability."
      )]
    session.active = true
    session.contextLost = false
    session.contextGeneration = session.raw.context_generation
    session.device = toDeviceInfo(session.raw.info, true)
    @[]

proc isHandleValid*(session: GpuSession, h: HandleId): bool =
  ## Returns true iff `h` refers to a live slot with matching generation on an active session.
  when not defined(animWithGl):
    discard session
    discard h
    false
  else:
    if not session.active or session.contextLost or h.kind != hkProgram:
      return false
    anim_gpu_session_is_program_valid(unsafeAddr session.raw, h.slot, h.gen) != 0'i32

proc releaseHandle*(session: var GpuSession, h: HandleId): seq[Issue] =
  ## Explicitly release a cached program handle, bumping its slot generation.
  when not defined(animWithGl):
    discard session
    discard h
    return @[makePreviewIssue("CAP001", "render", "gpu_preview", "GL disabled", "Enable -d:animWithGl.")]
  else:
    if h.kind != hkProgram:
      return @[makePreviewIssue("GL001", "render", "gpu_preview", "Unsupported handle kind for release.", "Pass a program HandleId.")]
    var cLedger: CAnimSessionLedger
    let st = anim_gpu_session_release_program(addr session.raw, h.slot, h.gen, addr cLedger)
    addLedger(session.ledger, cLedger)
    if st == CSessErrLost:
      return @[makePreviewIssue("GL001", "render", "gpu_preview", "Cannot release handle on lost/inactive context.", "Rebuild session first.")]
    if st == CSessErrStale:
      return @[makePreviewIssue("GL001", "render", "gpu_preview", "Stale handle rejected during release (slot=" & $h.slot & ", gen=" & $h.gen & ").", "Do not reuse released or pre-context-loss handles.")]
    # Evict matching handle from digest cache.
    var toDrop: seq[string] = @[]
    for k, v in session.programCache.pairs:
      if v == h:
        toDrop.add(k)
    for k in toDrop:
      session.programCache.del(k)
    @[]

proc acquireProgram*(session: var GpuSession, style: PreviewStyle): Report[tuple[handle: HandleId, cacheHit: bool]] =
  ## Look up or compile+cache the compute shader for `style` keyed by SHA-256 digest.
  when not defined(animWithGl):
    discard session
    discard style
    return Report[tuple[handle: HandleId, cacheHit: bool]](
      issues: @[makePreviewIssue("CAP001", "render", "gpu_preview", "GL disabled (-d:animWithGl not set).", "Rebuild with -d:animWithGl.")]
    )
  else:
    if session.contextLost or not session.active:
      return Report[tuple[handle: HandleId, cacheHit: bool]](
        issues: @[makePreviewIssue(
          "GL001", "render", "gpu_preview",
          "Cannot acquire GPU shader program: context is lost or inactive.",
          "Call rebuildGpuSession(session) before rendering."
        )]
      )
    let src = emitSceneRaytraceGlsl(style)
    let key = sha256Hex(src)
    if session.programCache.hasKey(key):
      let cached = session.programCache[key]
      if isHandleValid(session, cached):
        return Report[tuple[handle: HandleId, cacheHit: bool]](
          value: (handle: cached, cacheHit: true),
          issues: @[]
        )
      session.programCache.del(key)

    var slot: uint32 = 0
    var gen: uint32 = 0
    var cLedger: CAnimSessionLedger
    var errBuf = newString(ErrBufCap)
    let st = anim_gpu_session_create_program(
      addr session.raw,
      cstring(src),
      addr slot,
      addr gen,
      addr cLedger,
      cstring(errBuf),
      int32(ErrBufCap)
    )
    addLedger(session.ledger, cLedger)
    if st != CSessOk:
      return Report[tuple[handle: HandleId, cacheHit: bool]](
        issues: @[makePreviewIssue(
          "GL001", "render", "gpu_preview",
          "Failed to compile/link GPU preview shader (" & $style & "): " & $cstring(errBuf),
          "Inspect GLSL 430 compute shader source and driver logs."
        )]
      )
    let h = HandleId(slot: slot, gen: gen, kind: hkProgram)
    session.programCache[key] = h
    Report[tuple[handle: HandleId, cacheHit: bool]](
      value: (handle: h, cacheHit: false),
      issues: @[]
    )

when defined(animWithGl):
  func isPureTranslation(m: Affine[Local, World]): bool {.inline.} =
    m.cols[0][0] == 1.0'f32 and m.cols[0][1] == 0.0'f32 and m.cols[0][2] == 0.0'f32 and m.cols[0][3] == 0.0'f32 and
    m.cols[1][0] == 0.0'f32 and m.cols[1][1] == 1.0'f32 and m.cols[1][2] == 0.0'f32 and m.cols[1][3] == 0.0'f32 and
    m.cols[2][0] == 0.0'f32 and m.cols[2][1] == 0.0'f32 and m.cols[2][2] == 1.0'f32 and m.cols[2][3] == 0.0'f32 and
    m.cols[3][3] == 1.0'f32

  proc packSceneBuffers(frame: Snapshot, width, height: int32, plan: Plan,
                        withIndicator: bool,
                        camUbo: var array[48, float32],
                        boxesBuf: var seq[float32]): seq[Issue] =
    let basisRep = mathApi.cameraBasis(frame.camera)
    if mathApi.hasErrors(basisRep):
      return basisRep.issues

    let eyeV = mathApi.rawVec3(frame.camera.eye)
    let tgtV = mathApi.rawVec3(frame.camera.target)
    let upV = mathApi.rawVec3(frame.camera.up)
    let fx = float64(tgtV[0]) - float64(eyeV[0])
    let fy = float64(tgtV[1]) - float64(eyeV[1])
    let fz = float64(tgtV[2]) - float64(eyeV[2])
    let fLen = sqrt(fx * fx + fy * fy + fz * fz)
    let fwd = [fx / fLen, fy / fLen, fz / fLen]
    let uLen = sqrt(float64(upV[0]) * float64(upV[0]) +
                    float64(upV[1]) * float64(upV[1]) +
                    float64(upV[2]) * float64(upV[2]))
    let upU = [float64(upV[0]) / uLen, float64(upV[1]) / uLen, float64(upV[2]) / uLen]
    let rx = fwd[1] * upU[2] - fwd[2] * upU[1]
    let ry = fwd[2] * upU[0] - fwd[0] * upU[2]
    let rz = fwd[0] * upU[1] - fwd[1] * upU[0]
    let rLen = sqrt(rx * rx + ry * ry + rz * rz)
    let right = [rx / rLen, ry / rLen, rz / rLen]
    let cux = right[1] * fwd[2] - right[2] * fwd[1]
    let cuy = right[2] * fwd[0] - right[0] * fwd[2]
    let cuz = right[0] * fwd[1] - right[1] * fwd[0]
    let cuLen = sqrt(cux * cux + cuy * cuy + cuz * cuz)
    let cup = [cux / cuLen, cuy / cuLen, cuz / cuLen]

    let halfH = tan(float64(frame.camera.vfovRad) * 0.5'f64)
    let halfW = halfH * (float64(width) / float64(height))

    # Pack camera UBO (12 x vec4 = 48 float32 = 192 bytes)
    camUbo[0] = eyeV[0]; camUbo[1] = eyeV[1]; camUbo[2] = eyeV[2]; camUbo[3] = frame.camera.nearM
    camUbo[4] = float32(fwd[0]); camUbo[5] = float32(fwd[1]); camUbo[6] = float32(fwd[2]); camUbo[7] = frame.camera.farM
    camUbo[8] = float32(right[0]); camUbo[9] = float32(right[1]); camUbo[10] = float32(right[2]); camUbo[11] = float32(halfW)
    camUbo[12] = float32(cup[0]); camUbo[13] = float32(cup[1]); camUbo[14] = float32(cup[2]); camUbo[15] = float32(halfH)

    var indEnabled = 0'u32
    var headIdx = -1
    if withIndicator:
      for i, inst in frame.instances:
        if string(inst.id) == indApi.DefaultTargetEntity:
          headIdx = i
          break
      if headIdx >= 0:
        indEnabled = 1'u32

    camUbo[16] = cast[float32](uint32(width))
    camUbo[17] = cast[float32](uint32(height))
    camUbo[18] = cast[float32](uint32(frame.instances.len))
    camUbo[19] = cast[float32](indEnabled)

    if indEnabled != 0'u32:
      let st = indApi.computeIndicatorState(plan, frame.tick, indApi.DefaultTargetEntity)
      let headInst = frame.instances[headIdx]
      let cW = mathApi.rawVec3(mathApi.apply(headInst.toWorld, Point[Local](indApi.IndicatorLocalCenter)))
      let uW = mathApi.rawVec3(mathApi.apply(headInst.toWorld, Direction[Local]([1'f32, 0'f32, 0'f32])))
      let vW = mathApi.rawVec3(mathApi.apply(headInst.toWorld, Direction[Local]([0'f32, 1'f32, 0'f32])))
      let nRaw = mathApi.rawVec3(mathApi.apply(headInst.toWorld, Direction[Local]([0'f32, 0'f32, 1'f32])))
      let nLen = sqrt(float64(nRaw[0]) * float64(nRaw[0]) +
                      float64(nRaw[1]) * float64(nRaw[1]) +
                      float64(nRaw[2]) * float64(nRaw[2]))
      let nU = [float32(float64(nRaw[0]) / nLen),
                float32(float64(nRaw[1]) / nLen),
                float32(float64(nRaw[2]) / nLen)]
      let uLenSq = uW[0] * uW[0] + uW[1] * uW[1] + uW[2] * uW[2]
      let vLenSq = vW[0] * vW[0] + vW[1] * vW[1] + vW[2] * vW[2]

      let lightNorm = sqrt(50.0'f64)
      let ndotl = max(0.0'f64,
        float64(nU[0]) * (-3.0'f64 / lightNorm) +
        float64(nU[1]) * (5.0'f64 / lightNorm) +
        float64(nU[2]) * (4.0'f64 / lightNorm))
      let bezFactor = 0.22'f64 + 0.78'f64 * ndotl
      let diskCol = if st.locked: indApi.LockedDiskColor else: indApi.OpenDiskColor

      camUbo[20] = cW[0]; camUbo[21] = cW[1]; camUbo[22] = cW[2]; camUbo[23] = float32(st.radiusM)
      camUbo[24] = uW[0]; camUbo[25] = uW[1]; camUbo[26] = uW[2]; camUbo[27] = float32(indApi.IndicatorMaxRadiusM)
      camUbo[28] = vW[0]; camUbo[29] = vW[1]; camUbo[30] = vW[2]; camUbo[31] = if st.locked: 1.0'f32 else: 0.0'f32
      camUbo[32] = nU[0]; camUbo[33] = nU[1]; camUbo[34] = nU[2]; camUbo[35] = cast[float32](uint32(headIdx + 1))
      camUbo[36] = diskCol[0]; camUbo[37] = diskCol[1]; camUbo[38] = diskCol[2]; camUbo[39] = diskCol[3]
      camUbo[40] = float32(bezFactor * float64(indApi.BezelAlbedo[0]))
      camUbo[41] = float32(bezFactor * float64(indApi.BezelAlbedo[1]))
      camUbo[42] = float32(bezFactor * float64(indApi.BezelAlbedo[2]))
      camUbo[43] = 1.0'f32
      camUbo[44] = uLenSq; camUbo[45] = vLenSq; camUbo[46] = 0.0'f32; camUbo[47] = 0.0'f32

    # Pack boxes SSBO (24 floats = 96 bytes per box)
    boxesBuf.setLen(frame.instances.len * 24)
    for i, inst in frame.instances:
      let baseOff = i * 24
      let pureT = isPureTranslation(inst.toWorld)
      boxesBuf[baseOff + 0] = inst.toWorld.cols[3][0]
      boxesBuf[baseOff + 1] = inst.toWorld.cols[3][1]
      boxesBuf[baseOff + 2] = inst.toWorld.cols[3][2]
      boxesBuf[baseOff + 3] = cast[float32](uint32(i + 1))

      boxesBuf[baseOff + 4] = inst.extent[0] * 0.5'f32
      boxesBuf[baseOff + 5] = inst.extent[1] * 0.5'f32
      boxesBuf[baseOff + 6] = inst.extent[2] * 0.5'f32
      boxesBuf[baseOff + 7] = if pureT: 1.0'f32 else: 0.0'f32

      boxesBuf[baseOff + 8] = inst.albedo[0]
      boxesBuf[baseOff + 9] = inst.albedo[1]
      boxesBuf[baseOff + 10] = inst.albedo[2]
      boxesBuf[baseOff + 11] = 0.0'f32

      if pureT:
        boxesBuf[baseOff + 12] = 1'f32; boxesBuf[baseOff + 13] = 0'f32; boxesBuf[baseOff + 14] = 0'f32; boxesBuf[baseOff + 15] = 0'f32
        boxesBuf[baseOff + 16] = 0'f32; boxesBuf[baseOff + 17] = 1'f32; boxesBuf[baseOff + 18] = 0'f32; boxesBuf[baseOff + 19] = 0'f32
        boxesBuf[baseOff + 20] = 0'f32; boxesBuf[baseOff + 21] = 0'f32; boxesBuf[baseOff + 22] = 1'f32; boxesBuf[baseOff + 23] = 0'f32
      else:
        let invRep = mathApi.inverse(inst.toWorld)
        if mathApi.hasErrors(invRep):
          return invRep.issues
        let invM = invRep.value
        for c in 0 .. 2:
          boxesBuf[baseOff + 12 + c * 4 + 0] = invM.cols[c][0]
          boxesBuf[baseOff + 12 + c * 4 + 1] = invM.cols[c][1]
          boxesBuf[baseOff + 12 + c * 4 + 2] = invM.cols[c][2]
          boxesBuf[baseOff + 12 + c * 4 + 3] = 0'f32
    @[]

proc renderFrameGpuWithHandle*(
  session: var GpuSession,
  progHandle: HandleId,
  frame: Snapshot,
  width, height: int32,
  plan: Plan,
  withIndicator: bool = true,
  cacheHit: bool = true
): Report[GpuFrameResult] =
  ## Render a frame using an explicit generation-counted `progHandle`.
  ## Rejects stale handles or lost contexts cleanly with `GL001`.
  when not defined(animWithGl):
    discard session; discard progHandle; discard frame
    discard width; discard height; discard plan; discard withIndicator; discard cacheHit
    return Report[GpuFrameResult](
      issues: @[makePreviewIssue(
        "CAP001", "render", "gpu_preview",
        "GPU preview render requested without -d:animWithGl; no silent CPU fallback.",
        "Rebuild with -d:animWithGl or use the CPU reference renderer.",
        frame.tick
      )]
    )
  else:
    if session.contextLost or not session.active:
      return Report[GpuFrameResult](
        issues: @[makePreviewIssue(
          "GL001", "render", "gpu_preview",
          "Cannot render frame: GPU context is lost or inactive.",
          "Call rebuildGpuSession(session) to recover from immutable CPU state.",
          frame.tick
        )]
      )
    if not isHandleValid(session, progHandle):
      return Report[GpuFrameResult](
        issues: @[makePreviewIssue(
          "GL001", "render", "gpu_preview",
          "Stale or invalid GPU program handle rejected (slot=" & $progHandle.slot &
            ", gen=" & $progHandle.gen & ").",
          "Acquire a fresh handle from the active session after release or context rebuild.",
          frame.tick
        )]
      )
    if width <= 0'i32 or height <= 0'i32 or int64(width) * int64(height) > MaxPreviewPixels:
      return Report[GpuFrameResult](
        issues: @[makePreviewIssue(
          "CAP001", "render", "gpu_preview",
          "Invalid preview dimensions " & $width & "x" & $height & ".",
          "Provide positive dimensions with width*height <= 16,777,216.",
          frame.tick
        )]
      )
    if frame.instances.len > int(MaxPreviewBoxes):
      return Report[GpuFrameResult](
        issues: @[makePreviewIssue(
          "CAP001", "render", "gpu_preview",
          "Scene instance count " & $frame.instances.len & " exceeds GPU preview limit " & $MaxPreviewBoxes & ".",
          "Stay within MaxPreviewBoxes or split the scene.",
          frame.tick
        )]
      )

    var camUbo: array[48, float32]
    var boxesBuf: seq[float32] = @[]
    let packIssues = packSceneBuffers(frame, width, height, plan, withIndicator, camUbo, boxesBuf)
    if packIssues.len > 0:
      return Report[GpuFrameResult](issues: packIssues)

    let pixCount = int(width) * int(height)
    var img = Image(
      width: width,
      height: height,
      rgba: newSeq[Vec4](pixCount),
      depthM: newSeq[float32](pixCount),
      labels: newSeq[uint32](pixCount)
    )

    var cTiming: CAnimGpuFrameTiming
    var cLedger: CAnimSessionLedger
    var errBuf = newString(ErrBufCap)
    let boxPtr = if boxesBuf.len > 0: addr boxesBuf[0] else: nil

    let st = anim_gpu_session_render_frame(
      addr session.raw,
      progHandle.slot,
      progHandle.gen,
      addr camUbo[0],
      boxPtr,
      int32(frame.instances.len),
      width,
      height,
      cast[ptr float32](addr img.rgba[0]),
      addr img.depthM[0],
      addr img.labels[0],
      addr cTiming,
      addr cLedger,
      cstring(errBuf),
      int32(ErrBufCap)
    )
    addLedger(session.ledger, cLedger)

    if st != CSessOk:
      let code = if st == CSessErrCapacity: "CAP001" else: "GL001"
      return Report[GpuFrameResult](
        issues: @[makePreviewIssue(
          code, "render", "gpu_preview",
          "GPU compute frame render failed (status=" & $st & "): " & $cstring(errBuf),
          "Check device limits, handle validity, and GL driver logs.",
          frame.tick
        )]
      )

    Report[GpuFrameResult](
      value: GpuFrameResult(
        image: img,
        timing: GpuTiming(
          uploadMs: cTiming.upload_ms,
          gpuExecMs: cTiming.gpu_exec_ms,
          readbackMs: cTiming.readback_ms,
          totalMs: cTiming.total_ms,
          shaderCacheHit: cacheHit
        ),
        device: session.device,
        programHandle: progHandle
      ),
      issues: @[]
    )

proc renderFrameGpu*(
  session: var GpuSession,
  frame: Snapshot,
  width, height: int32,
  plan: Plan,
  withIndicator: bool = true,
  style: PreviewStyle = psReference
): Report[GpuFrameResult] =
  ## High-level persistent GPU compute frame renderer.
  ## Automatically caches compiled compute shaders by SHA-256 digest and reuses
  ## persistent GPU UBO/SSBO buffers across frames.
  let progRep = acquireProgram(session, style)
  if progRep.issues.len > 0:
    return Report[GpuFrameResult](issues: progRep.issues)
  renderFrameGpuWithHandle(
    session,
    progRep.value.handle,
    frame,
    width,
    height,
    plan,
    withIndicator,
    cacheHit = progRep.value.cacheHit
  )
