## Combined Procedural Indicator Light & Composite Pass (Ticket J, SPEC §9.2).
##
## Owns: src/indicator/
## Public entry point:
##   composite*(frame: Snapshot, base: Image, plan: Plan, useGl: bool): Report[Image]
##
## Key invariants:
## - Never mutates `base`; always returns a distinct Image copy.
## - Never silently falls back to CPU when `useGl == true`: emits `CAP001` if built
##   without `-d:animWithGl`, and propagates `GL001`/`CAP001`/`NUM001` on device errors.
## - Derives lock state strictly from resolved `plan.cues` and active binding on
##   `"head"` (half-open `[firstTick, lastTick)`).
## - Computes host pulse radius in float64 (`sin` stays on host; shader subset stays
##   strictly `x^2 + y^2 - 1` via `kernelApi.disk()`).
## - Bounds dispatch to projected indicator screen rectangle, rejects back-facing /
##   edge-on and offscreen views (0 dispatched pixels), checks foreground occlusion
##   against `base.depthM`, and preserves semantic label `"head"`.
## - Pure stdlib + relative neighbor imports; zero GL linkage unless `-d:animWithGl`.
## - Zero shared mutable globals.

import std/[math, monotimes, times]
import ../../contracts/v1
import ../math/api as mathApi
import ../kernel/api as kernelApi
when defined(animWithGl):
  import ../emitter/api as emitterApi
  import ../device/api as deviceApi

const
  TicksPerSecond* = 48_000.0'f64
  DefaultTargetEntity* = "head"
  IndicatorLocalCenter*: Vec3 = [0.0'f32, 0.0'f32, 0.232'f32]
  IndicatorMaxRadiusM* = 0.055'f64
  IndicatorOpenRadiusM* = 0.037'f64
  IndicatorPulseBaseM* = 0.046'f64
  IndicatorPulseAmpM* = 0.009'f64
  IndicatorPulseFreqHz* = 2.0'f64

  # Linear RGB colors for the indicator assembly:
  # - Open/off disk: warm dim amber surface
  # - Locked disk: bright green emission
  # - Housing bezel ring: dark metallic charcoal (Lambert-shaded by +Z normal)
  OpenDiskColor*: Vec4 = [0.42'f32, 0.16'f32, 0.03'f32, 1.0'f32]
  LockedDiskColor*: Vec4 = [0.08'f32, 0.96'f32, 0.18'f32, 1.0'f32]
  BezelAlbedo*: Vec3 = [0.04'f32, 0.05'f32, 0.06'f32]

  OcclusionEpsM = 1e-4'f64
  FacingDotEps = 1e-6'f64

  LightNorm64 = sqrt(50.0'f64)
  LightDir64: array[3, float64] = [
    -3.0'f64 / LightNorm64,
     5.0'f64 / LightNorm64,
     4.0'f64 / LightNorm64,
  ]

type
  Vec3d = array[3, float64]

  IndicatorState* = object
    locked*: bool
    hasLockWindow*: bool
    lockFirstTick*: int64
    lockLastTick*: int64
    secondsSinceLock*: float64
    radiusM*: float64

  IndicatorOptions* = object
    useGl*: bool
    preferHardware*: bool
    targetEntity*: string

  IndicatorMetrics* = object
    state*: IndicatorState
    backendUsed*: string        ## "cpu", "gl-software", "gl-hardware", or "none"
    deviceVendor*: string
    deviceRenderer*: string
    deviceDriver*: string
    deviceGlVersion*: string
    bboxMinX*, bboxMaxX*: int32
    bboxMinY*, bboxMaxY*: int32
    bboxPixels*: int32
    dispatchedPixels*: int32
    diskPixels*: int32
    bezelPixels*: int32
    occludedPixels*: int32
    visible*: bool
    elapsedMs*: float64
    liveGlResources*: int32

  MaskComparison* = object
    state*: IndicatorState
    candidateCount*: int32
    diskPixelsCpu*: int32
    diskPixelsGl*: int32
    ambiguousEdgeSamples*: int32
    mismatches*: int32
    maxAbsDelta*: float64
    firstFailX*, firstFailY*: int32
    firstFailLocal*: array[2, float32]
    firstFailCpuVal*, firstFailGlVal*: float32
    cpuMs*: float64
    glColdMs*: float64
    glWarmMs*: float64
    deviceMode*: string
    deviceVendor*: string
    deviceRenderer*: string
    deviceDriver*: string
    deviceGlVersion*: string
    liveGlResources*: int32

  CameraFrame64 = object
    eye: Vec3d
    forward: Vec3d
    right: Vec3d
    correctedUp: Vec3d
    nearM: float64
    farM: float64
    halfH: float64
    halfW: float64

  CandidatePixel = object
    px*, py*: int32
    idx*: int
    lx*, ly*: float64
    indDepth*: float64

func defaultIndicatorOptions*(useGl: bool = false,
                              preferHardware: bool = false): IndicatorOptions =
  IndicatorOptions(
    useGl: useGl,
    preferHardware: preferHardware,
    targetEntity: DefaultTargetEntity
  )

func safeTick(t: Tick): Tick {.inline.} =
  if int64(t) >= -1'i64: t else: Tick(-1)

func makeIndicatorIssue(code, stage, subject, message, hint: string,
                        tick: Tick = Tick(-1)): Issue =
  Issue(
    code: code,
    message: message,
    hint: hint,
    stage: stage,
    severity: Severity.error,
    subject: Id(subject),
    source: Span(path: "", line: 0'i32, column: 0'i32),
    tick: safeTick(tick)
  )

func dot3(a, b: Vec3d): float64 {.inline.} =
  a[0] * b[0] + a[1] * b[1] + a[2] * b[2]

func sub3(a, b: Vec3d): Vec3d {.inline.} =
  [a[0] - b[0], a[1] - b[1], a[2] - b[2]]

func add3(a, b: Vec3d): Vec3d {.inline.} =
  [a[0] + b[0], a[1] + b[1], a[2] + b[2]]

func scale3(a: Vec3d, s: float64): Vec3d {.inline.} =
  [a[0] * s, a[1] * s, a[2] * s]

func norm3(a: Vec3d): float64 {.inline.} =
  sqrt(dot3(a, a))

func shadeBezelColor(normalW: Vec3d): Vec4 {.inline.} =
  let ndotl = dot3(normalW, LightDir64)
  let lambert = if ndotl > 0.0'f64: ndotl else: 0.0'f64
  let factor = 0.22'f64 + 0.78'f64 * lambert
  [
    float32(factor * float64(BezelAlbedo[0])),
    float32(factor * float64(BezelAlbedo[1])),
    float32(factor * float64(BezelAlbedo[2])),
    1.0'f32
  ]

func findCueTick(cues: seq[Cue], id: Id): tuple[found: bool, tick: int64] =
  let target = string(id)
  for c in cues:
    if string(c.id) == target:
      return (true, int64(c.tick))
  (false, 0'i64)

func computeIndicatorState*(plan: Plan, at: Tick,
                            targetEntity: string = DefaultTargetEntity): IndicatorState =
  ## Derive lock state and host-computed pulse radius strictly from resolved
  ## `plan.cues` and bindings whose parent is `targetEntity` (SPEC §9.2).
  let nowTick = int64(at)
  result = IndicatorState(
    locked: false,
    hasLockWindow: false,
    lockFirstTick: 0'i64,
    lockLastTick: 0'i64,
    secondsSinceLock: 0.0'f64,
    radiusM: IndicatorOpenRadiusM
  )

  for b in plan.shot.bindings:
    if string(b.parent) != targetEntity:
      continue
    let fCue = findCueTick(plan.cues, b.first)
    let lCue = findCueTick(plan.cues, b.last)
    if not (fCue.found and lCue.found):
      continue
    if not result.hasLockWindow:
      result.hasLockWindow = true
      result.lockFirstTick = fCue.tick
      result.lockLastTick = lCue.tick
    # Half-open interval [firstTick, lastTick): release tick switches immediately to open!
    if nowTick >= fCue.tick and nowTick < lCue.tick:
      let sec = float64(nowTick - fCue.tick) / TicksPerSecond
      let r = IndicatorPulseBaseM +
              IndicatorPulseAmpM * sin(2.0'f64 * PI * IndicatorPulseFreqHz * sec)
      result.locked = true
      result.hasLockWindow = true
      result.lockFirstTick = fCue.tick
      result.lockLastTick = lCue.tick
      result.secondsSinceLock = sec
      result.radiusM = r
      return result

func buildCameraFrame64(cam: Camera, width, height: int32,
                        tick: Tick): tuple[ok: bool, frame: CameraFrame64, issues: seq[Issue]] =
  let basisRep = mathApi.cameraBasis(cam)
  if mathApi.hasErrors(basisRep):
    var remapped: seq[Issue] = @[]
    for iss in basisRep.issues:
      var cp = iss
      cp.stage = "render"
      cp.tick = safeTick(tick)
      remapped.add(cp)
    return (false, CameraFrame64(), remapped)

  let eyeV = mathApi.rawVec3(cam.eye)
  let tgtV = mathApi.rawVec3(cam.target)
  let upV = mathApi.rawVec3(cam.up)

  let eye64: Vec3d = [float64(eyeV[0]), float64(eyeV[1]), float64(eyeV[2])]
  let fRaw = sub3([float64(tgtV[0]), float64(tgtV[1]), float64(tgtV[2])], eye64)
  let fwd64 = scale3(fRaw, 1.0'f64 / norm3(fRaw))

  let uRaw: Vec3d = [float64(upV[0]), float64(upV[1]), float64(upV[2])]
  let uUnit = scale3(uRaw, 1.0'f64 / norm3(uRaw))

  let rRaw: Vec3d = [
    fwd64[1] * uUnit[2] - fwd64[2] * uUnit[1],
    fwd64[2] * uUnit[0] - fwd64[0] * uUnit[2],
    fwd64[0] * uUnit[1] - fwd64[1] * uUnit[0]
  ]
  let right64 = scale3(rRaw, 1.0'f64 / norm3(rRaw))

  let cuRaw: Vec3d = [
    right64[1] * fwd64[2] - right64[2] * fwd64[1],
    right64[2] * fwd64[0] - right64[0] * fwd64[2],
    right64[0] * fwd64[1] - right64[1] * fwd64[0]
  ]
  let cup64 = scale3(cuRaw, 1.0'f64 / norm3(cuRaw))

  let halfH = tan(float64(cam.vfovRad) * 0.5'f64)
  let aspect = float64(width) / float64(height)
  let halfW = halfH * aspect

  (true, CameraFrame64(
    eye: eye64,
    forward: fwd64,
    right: right64,
    correctedUp: cup64,
    nearM: float64(cam.nearM),
    farM: float64(cam.farM),
    halfH: halfH,
    halfW: halfW
  ), @[])

func validateBaseImage(base: Image, tick: Tick): seq[Issue] =
  if base.width <= 0'i32 or base.height <= 0'i32:
    return @[makeIndicatorIssue(
      "VIEW001", "render", "indicator",
      "Invalid base image dimensions " & $base.width & "x" & $base.height & ".",
      "Render a positive-dimension base image before indicator compositing.",
      tick
    )]
  let expectedLen = int64(base.width) * int64(base.height)
  if int64(base.rgba.len) != expectedLen or
     int64(base.depthM.len) != expectedLen or
     int64(base.labels.len) != expectedLen:
    return @[makeIndicatorIssue(
      "VIEW001", "render", "indicator",
      "Base image plane length mismatch for " & $base.width & "x" & $base.height &
        " (rgba=" & $base.rgba.len & ", depthM=" & $base.depthM.len &
        ", labels=" & $base.labels.len & ").",
      "Provide a complete Image with width*height elements in rgba, depthM, and labels.",
      tick
    )]
  @[]

type
  GatheredCandidates = object
    headLabel: uint32
    bezelColor: Vec4
    bboxMinX, bboxMaxX: int32
    bboxMinY, bboxMaxY: int32
    bboxPixels: int32
    occludedPixels: int32
    visible: bool
    candidates: seq[CandidatePixel]
    inputs: seq[Vec4]

proc gatherCandidates(frame: Snapshot, base: Image, state: IndicatorState,
                      targetEntity: string): Report[GatheredCandidates] =
  let imgIssues = validateBaseImage(base, frame.tick)
  if imgIssues.len > 0:
    return Report[GatheredCandidates](issues: imgIssues)

  let camRes = buildCameraFrame64(frame.camera, base.width, base.height, frame.tick)
  if not camRes.ok:
    return Report[GatheredCandidates](issues: camRes.issues)
  let cam = camRes.frame

  # Locate target head instance and its 1-based semantic label.
  var headIdx = -1
  for i, inst in frame.instances:
    if string(inst.id) == targetEntity:
      headIdx = i
      break
  if headIdx < 0:
    return Report[GatheredCandidates](
      issues: @[makeIndicatorIssue(
        "REF001", "render", targetEntity,
        "Indicator mount entity '" & targetEntity & "' not found in snapshot.",
        "Ensure the '" & targetEntity & "' box is present in the sampled snapshot.",
        frame.tick
      )]
    )

  let inst = frame.instances[headIdx]
  let headLabel = uint32(headIdx + 1)

  # Transform local center and basis vectors into world space.
  let cWorldF = mathApi.rawVec3(mathApi.apply(inst.toWorld, Point[Local](IndicatorLocalCenter)))
  let uAxisF = mathApi.rawVec3(mathApi.apply(inst.toWorld, Direction[Local]([1.0'f32, 0.0'f32, 0.0'f32])))
  let vAxisF = mathApi.rawVec3(mathApi.apply(inst.toWorld, Direction[Local]([0.0'f32, 1.0'f32, 0.0'f32])))
  let nAxisF = mathApi.rawVec3(mathApi.apply(inst.toWorld, Direction[Local]([0.0'f32, 0.0'f32, 1.0'f32])))

  let centerW: Vec3d = [float64(cWorldF[0]), float64(cWorldF[1]), float64(cWorldF[2])]
  let uAxisW: Vec3d = [float64(uAxisF[0]), float64(uAxisF[1]), float64(uAxisF[2])]
  let vAxisW: Vec3d = [float64(vAxisF[0]), float64(vAxisF[1]), float64(vAxisF[2])]
  let nRaw: Vec3d = [float64(nAxisF[0]), float64(nAxisF[1]), float64(nAxisF[2])]

  let uLenSq = dot3(uAxisW, uAxisW)
  let vLenSq = dot3(vAxisW, vAxisW)
  let nLen = norm3(nRaw)
  if uLenSq <= 1e-12 or vLenSq <= 1e-12 or nLen <= 1e-12:
    return Report[GatheredCandidates](
      issues: @[makeIndicatorIssue(
        "MATH001", "render", targetEntity,
        "Degenerate transform on indicator mount entity '" & targetEntity & "'.",
        "Provide a non-singular head transform.",
        frame.tick
      )]
    )
  let nUnit = scale3(nRaw, 1.0'f64 / nLen)
  let bezelColor = shadeBezelColor(nUnit)

  var res = GatheredCandidates(
    headLabel: headLabel,
    bezelColor: bezelColor,
    bboxMinX: 0'i32, bboxMaxX: -1'i32,
    bboxMinY: 0'i32, bboxMaxY: -1'i32,
    bboxPixels: 0'i32,
    occludedPixels: 0'i32,
    visible: false,
    candidates: @[],
    inputs: @[]
  )

  # Edge-on / back-facing check: camera must be strictly on the +Z side of the indicator plane.
  let toCam = sub3(cam.eye, centerW)
  if dot3(toCam, nUnit) <= FacingDotEps:
    return Report[GatheredCandidates](value: res, issues: @[])

  # Project 9 boundary/center points of the 0.055m indicator disk to screen space.
  const R = IndicatorMaxRadiusM
  let samplePts: array[9, Vec3d] = [
    centerW,
    add3(centerW, scale3(uAxisW,  R)),
    add3(centerW, scale3(uAxisW, -R)),
    add3(centerW, scale3(vAxisW,  R)),
    add3(centerW, scale3(vAxisW, -R)),
    add3(add3(centerW, scale3(uAxisW,  R)), scale3(vAxisW,  R)),
    add3(add3(centerW, scale3(uAxisW, -R)), scale3(vAxisW,  R)),
    add3(add3(centerW, scale3(uAxisW,  R)), scale3(vAxisW, -R)),
    add3(add3(centerW, scale3(uAxisW, -R)), scale3(vAxisW, -R))
  ]

  var anyInDepth = false
  var anyFront = false
  var minPx = Inf
  var maxPx = -Inf
  var minPy = Inf
  var maxPy = -Inf
  let wF = float64(base.width)
  let hF = float64(base.height)

  for pt in samplePts:
    let d = sub3(pt, cam.eye)
    let depth = dot3(d, cam.forward)
    if depth >= cam.nearM and depth <= cam.farM:
      anyInDepth = true
    if depth > 1e-6:
      anyFront = true
      let u = dot3(d, cam.right) / (depth * cam.halfW)
      let v = dot3(d, cam.correctedUp) / (depth * cam.halfH)
      let sx = (u + 1.0'f64) * 0.5'f64 * wF
      let sy = (1.0'f64 - v) * 0.5'f64 * hF
      if sx < minPx: minPx = sx
      if sx > maxPx: maxPx = sx
      if sy < minPy: minPy = sy
      if sy > maxPy: maxPy = sy

  if not anyFront or not anyInDepth:
    return Report[GatheredCandidates](value: res, issues: @[])

  # Expand by 1px margin and clamp to image bounds.
  let x0 = max(0'i32, int32(floor(minPx)) - 1'i32)
  let x1 = min(base.width - 1'i32, int32(ceil(maxPx)) + 1'i32)
  let y0 = max(0'i32, int32(floor(minPy)) - 1'i32)
  let y1 = min(base.height - 1'i32, int32(ceil(maxPy)) + 1'i32)

  if x0 > x1 or y0 > y1:
    return Report[GatheredCandidates](value: res, issues: @[])

  res.bboxMinX = x0
  res.bboxMaxX = x1
  res.bboxMinY = y0
  res.bboxMaxY = y1
  res.bboxPixels = (x1 - x0 + 1'i32) * (y1 - y0 + 1'i32)

  let maxRSq = IndicatorMaxRadiusM * IndicatorMaxRadiusM
  let invPulseR = 1.0'f64 / state.radiusM
  let planeNumer = dot3(sub3(centerW, cam.eye), nUnit)

  for py in y0 .. y1:
    let v = 1.0'f64 - 2.0'f64 * (float64(py) + 0.5'f64) / hF
    let rowOffset = int(py) * int(base.width)
    for px in x0 .. x1:
      let u = 2.0'f64 * (float64(px) + 0.5'f64) / wF - 1.0'f64
      let rayUnnorm = add3(
        cam.forward,
        add3(scale3(cam.right, u * cam.halfW), scale3(cam.correctedUp, v * cam.halfH))
      )
      let rLen = norm3(rayUnnorm)
      if rLen <= 1e-12:
        continue
      let rayDir = scale3(rayUnnorm, 1.0'f64 / rLen)

      # Ray must hit the +Z front side of the indicator plane.
      let denom = dot3(rayDir, nUnit)
      if denom >= -FacingDotEps:
        continue
      let tRay = planeNumer / denom
      if tRay <= 0.0'f64:
        continue

      let hitPos = add3(cam.eye, scale3(rayDir, tRay))
      let indDepth = dot3(sub3(hitPos, cam.eye), cam.forward)
      if indDepth < cam.nearM or indDepth > cam.farM:
        continue

      let rel = sub3(hitPos, centerW)
      let lx = dot3(rel, uAxisW) / uLenSq
      let ly = dot3(rel, vAxisW) / vLenSq
      if lx * lx + ly * ly > maxRSq:
        continue

      let idx = rowOffset + int(px)
      let baseLabel = base.labels[idx]
      let baseDepth = float64(base.depthM[idx])
      # Occluded if a distinct foreground object lies strictly in front of the indicator.
      if baseLabel != 0'u32 and baseLabel != headLabel and
         baseDepth > 0.0'f64 and baseDepth < indDepth - OcclusionEpsM:
        inc res.occludedPixels
        continue

      res.candidates.add(CandidatePixel(
        px: px, py: py, idx: idx,
        lx: lx, ly: ly,
        indDepth: indDepth
      ))
      # Normalize in-plane local coordinates by host pulse radius r for disk(x,y) = x^2+y^2-1.
      res.inputs.add([
        float32(lx * invPulseR),
        float32(ly * invPulseR),
        0.0'f32,
        0.0'f32
      ])

  res.visible = res.candidates.len > 0
  Report[GatheredCandidates](value: res, issues: @[])

proc cloneImage(base: Image): Image =
  result = Image(
    width: base.width,
    height: base.height,
    rgba: newSeq[Vec4](base.rgba.len),
    depthM: newSeq[float32](base.depthM.len),
    labels: newSeq[uint32](base.labels.len)
  )
  for i in 0 ..< base.rgba.len:
    result.rgba[i] = base.rgba[i]
  for i in 0 ..< base.depthM.len:
    result.depthM[i] = base.depthM[i]
  for i in 0 ..< base.labels.len:
    result.labels[i] = base.labels[i]

proc compositeDetailed*(frame: Snapshot, base: Image, plan: Plan,
                        opts: IndicatorOptions): Report[tuple[image: Image, metrics: IndicatorMetrics]] =
  ## Composite the procedural head-mounted indicator onto a fresh copy of `base`
  ## using either CPU (`kernelApi.disk`) or GL (`emitterApi.lower` -> `deviceApi.dispatch`).
  ## Returns metrics including bounded dispatch counts, backend identity, and elapsed ms.
  let targetEnt = if opts.targetEntity.len > 0: opts.targetEntity else: DefaultTargetEntity

  # Enforce explicit capability failure before any early exit: never silently fall back to CPU!
  when not defined(animWithGl):
    if opts.useGl:
      return Report[tuple[image: Image, metrics: IndicatorMetrics]](
        issues: @[makeIndicatorIssue(
          "CAP001", "render", "indicator",
          "GL indicator compositing requested (useGl=true), but this build excludes OpenGL (-d:animWithGl not enabled); no silent CPU fallback.",
          "Rebuild with -d:animWithGl (e.g. ./build.sh --full) or pass useGl=false to use the CPU baseline.",
          frame.tick
        )]
      )

  let tStart = getMonoTime()
  let state = computeIndicatorState(plan, frame.tick, targetEnt)
  let gatheredRep = gatherCandidates(frame, base, state, targetEnt)
  if gatheredRep.issues.len > 0:
    return Report[tuple[image: Image, metrics: IndicatorMetrics]](issues: gatheredRep.issues)

  let g = gatheredRep.value
  var outImg = cloneImage(base)
  var metrics = IndicatorMetrics(
    state: state,
    backendUsed: if opts.useGl: "gl" else: "cpu",
    bboxMinX: g.bboxMinX,
    bboxMaxX: g.bboxMaxX,
    bboxMinY: g.bboxMinY,
    bboxMaxY: g.bboxMaxY,
    bboxPixels: g.bboxPixels,
    dispatchedPixels: int32(g.candidates.len),
    diskPixels: 0'i32,
    bezelPixels: 0'i32,
    occludedPixels: g.occludedPixels,
    visible: g.visible,
    elapsedMs: 0.0'f64,
    liveGlResources: 0'i32
  )

  if g.candidates.len == 0:
    metrics.backendUsed = if opts.useGl: "gl-skipped-empty" else: "cpu-skipped-empty"
    metrics.elapsedMs = float64(inNanoseconds(getMonoTime() - tStart)) / 1_000_000.0'f64
    return Report[tuple[image: Image, metrics: IndicatorMetrics]](
      value: (image: outImg, metrics: metrics),
      issues: @[]
    )

  let diskKernel = kernelApi.disk()
  var jets: seq[Jet]

  if not opts.useGl:
    let cpuRep = kernelApi.evaluateBatch(diskKernel, g.inputs)
    if cpuRep.issues.len > 0:
      return Report[tuple[image: Image, metrics: IndicatorMetrics]](issues: cpuRep.issues)
    jets = cpuRep.value
    metrics.backendUsed = "cpu"
  else:
    when defined(animWithGl):
      let lowerRep = emitterApi.lower(diskKernel)
      if lowerRep.issues.len > 0:
        return Report[tuple[image: Image, metrics: IndicatorMetrics]](issues: lowerRep.issues)
      var ledger: deviceApi.ResourceCounters
      let dispRep = deviceApi.dispatchWithConfig(
        lowerRep.value,
        g.inputs,
        deviceApi.DispatchConfig(preferHardware: opts.preferHardware),
        ledger
      )
      metrics.liveGlResources = ledger.liveTotal()
      doAssert metrics.liveGlResources == 0'i32, "GL resource leak in indicator composite"
      if dispRep.issues.len > 0:
        return Report[tuple[image: Image, metrics: IndicatorMetrics]](issues: dispRep.issues)
      jets = dispRep.value.jets
      let dev = dispRep.value.device
      metrics.backendUsed =
        case dev.mode
        of deviceApi.dmHardware: "gl-hardware"
        of deviceApi.dmSoftware: "gl-software"
        else: "gl-" & $dev.mode
      metrics.deviceVendor = dev.vendor
      metrics.deviceRenderer = dev.renderer
      metrics.deviceDriver = dev.driver
      metrics.deviceGlVersion = dev.glVersion

  let diskColor = if state.locked: LockedDiskColor else: OpenDiskColor
  for k, c in g.candidates:
    let val = jets[k].value
    if val <= 0.0'f32:
      outImg.rgba[c.idx] = diskColor
      inc metrics.diskPixels
    else:
      outImg.rgba[c.idx] = g.bezelColor
      inc metrics.bezelPixels
    # Keep semantic label "head" and record indicator view depth.
    outImg.labels[c.idx] = g.headLabel
    outImg.depthM[c.idx] = float32(c.indDepth)

  metrics.elapsedMs = float64(inNanoseconds(getMonoTime() - tStart)) / 1_000_000.0'f64
  Report[tuple[image: Image, metrics: IndicatorMetrics]](
    value: (image: outImg, metrics: metrics),
    issues: @[]
  )

proc composite*(frame: Snapshot, base: Image, plan: Plan, useGl: bool): Report[Image] {.nimcall.} =
  ## Exact SWARM.md J public helper signature:
  ##   composite(frame: Snapshot, base: Image, plan: Plan, useGl: bool): Report[Image]
  let rep = compositeDetailed(frame, base, plan, defaultIndicatorOptions(useGl = useGl))
  if rep.issues.len > 0:
    return Report[Image](issues: rep.issues)
  Report[Image](value: rep.value.image, issues: @[])

proc compareCpuVsGlMask*(frame: Snapshot, base: Image, plan: Plan,
                         preferHardware: bool = false,
                         edgeTol: float32 = 1e-4'f32): Report[MaskComparison] =
  ## Evaluate the bounded indicator region on BOTH CPU (`kernelApi.disk`) and GL
  ## (`emitterApi.lower` -> `deviceApi.dispatch`), capturing cold and warm GL
  ## latency including transfers, reporting ambiguous edge samples (`|val| <= edgeTol`)
  ## separately, and rejecting mismatches outside that band with `NUM001` naming
  ## the first failing pixel and head-local coordinates (SPEC §9.2).
  when not defined(animWithGl):
    discard preferHardware
    discard edgeTol
    return Report[MaskComparison](
      issues: @[makeIndicatorIssue(
        "CAP001", "render", "indicator",
        "CPU vs GL mask comparison requires GL support (-d:animWithGl).",
        "Rebuild with -d:animWithGl to run GPU mask comparison.",
        frame.tick
      )]
    )
  else:
    let state = computeIndicatorState(plan, frame.tick, DefaultTargetEntity)
    let gatheredRep = gatherCandidates(frame, base, state, DefaultTargetEntity)
    if gatheredRep.issues.len > 0:
      return Report[MaskComparison](issues: gatheredRep.issues)

    let g = gatheredRep.value
    var cmp = MaskComparison(
      state: state,
      candidateCount: int32(g.candidates.len),
      firstFailX: -1'i32,
      firstFailY: -1'i32
    )
    if g.candidates.len == 0:
      return Report[MaskComparison](value: cmp, issues: @[])

    let diskKernel = kernelApi.disk()

    # CPU reference evaluation
    let tCpu0 = getMonoTime()
    let cpuRep = kernelApi.evaluateBatch(diskKernel, g.inputs)
    cmp.cpuMs = float64(inNanoseconds(getMonoTime() - tCpu0)) / 1_000_000.0'f64
    if cpuRep.issues.len > 0:
      return Report[MaskComparison](issues: cpuRep.issues)

    let lowerRep = emitterApi.lower(diskKernel)
    if lowerRep.issues.len > 0:
      return Report[MaskComparison](issues: lowerRep.issues)
    let shader = lowerRep.value
    let cfg = deviceApi.DispatchConfig(preferHardware: preferHardware)

    # Cold GL dispatch (includes shader compile + buffer transfers + readback)
    var ledger: deviceApi.ResourceCounters
    let tCold0 = getMonoTime()
    let coldRep = deviceApi.dispatchWithConfig(shader, g.inputs, cfg, ledger)
    cmp.glColdMs = float64(inNanoseconds(getMonoTime() - tCold0)) / 1_000_000.0'f64
    cmp.liveGlResources = ledger.liveTotal()
    doAssert cmp.liveGlResources == 0'i32, "GL resource leak after cold indicator dispatch"
    if coldRep.issues.len > 0:
      return Report[MaskComparison](issues: coldRep.issues)

    # Warm GL dispatch (second back-to-back invocation including transfers)
    let tWarm0 = getMonoTime()
    let warmRep = deviceApi.dispatchWithConfig(shader, g.inputs, cfg, ledger)
    cmp.glWarmMs = float64(inNanoseconds(getMonoTime() - tWarm0)) / 1_000_000.0'f64
    cmp.liveGlResources = ledger.liveTotal()
    doAssert cmp.liveGlResources == 0'i32, "GL resource leak after warm indicator dispatch"
    if warmRep.issues.len > 0:
      return Report[MaskComparison](issues: warmRep.issues)

    let dev = warmRep.value.device
    cmp.deviceMode = $dev.mode
    cmp.deviceVendor = dev.vendor
    cmp.deviceRenderer = dev.renderer
    cmp.deviceDriver = dev.driver
    cmp.deviceGlVersion = dev.glVersion

    let cpuJets = cpuRep.value
    let glJets = warmRep.value.jets
    var issues: seq[Issue] = @[]

    for k, c in g.candidates:
      let cv = cpuJets[k].value
      let gv = glJets[k].value
      let cInside = cv <= 0.0'f32
      let gInside = gv <= 0.0'f32
      if cInside: inc cmp.diskPixelsCpu
      if gInside: inc cmp.diskPixelsGl

      let delta = abs(float64(cv) - float64(gv))
      if delta > cmp.maxAbsDelta:
        cmp.maxAbsDelta = delta

      let minAbs = min(abs(cv), abs(gv))
      let numTol = 2e-5'f64 + 3e-6'f64 * abs(float64(cv))
      if minAbs <= edgeTol:
        inc cmp.ambiguousEdgeSamples
        if delta > numTol:
          inc cmp.mismatches
          if cmp.firstFailX < 0'i32:
            cmp.firstFailX = c.px
            cmp.firstFailY = c.py
            cmp.firstFailLocal = [float32(c.lx), float32(c.ly)]
            cmp.firstFailCpuVal = cv
            cmp.firstFailGlVal = gv
      else:
        if cInside != gInside or delta > numTol:
          inc cmp.mismatches
          if cmp.firstFailX < 0'i32:
            cmp.firstFailX = c.px
            cmp.firstFailY = c.py
            cmp.firstFailLocal = [float32(c.lx), float32(c.ly)]
            cmp.firstFailCpuVal = cv
            cmp.firstFailGlVal = gv

    if cmp.mismatches > 0'i32:
      issues.add(makeIndicatorIssue(
        "NUM001", "render", "indicator",
        "CPU vs GL indicator mask mismatch (" & $cmp.mismatches & " pixels outside edgeTol=" &
          $edgeTol & "): first failing pixel=(" & $cmp.firstFailX & "," & $cmp.firstFailY &
          ") local=(" & $cmp.firstFailLocal[0] & "," & $cmp.firstFailLocal[1] &
          ") cpu=" & $cmp.firstFailCpuVal & " gl=" & $cmp.firstFailGlVal &
          " (device=" & cmp.deviceMode & " / " & cmp.deviceRenderer & ").",
        "Inspect normalized local coordinates and disk kernel lowering.",
        frame.tick
      ))

    Report[MaskComparison](value: cmp, issues: issues)
