## Independent acceptance, image inspection, ordering assertions,
## motion contact checks, and shot comparison (Ticket Q).
##
## Owns: src/inspection/
## Contract port: ports.Inspect (proc(frame: Snapshot, image: Image): seq[Issue])
## Pure procedures only; no shared mutable singletons; no probes/ imports.

import std/[algorithm, math, strformat, strutils, tables]
import ../../contracts/v1

const
  TicksPerSecond* = 48000'i64
  MaxImagePixels* = 16_777_216'i64
  DefaultMinCoverage* = 0.0005'f64 # 0.05% of image pixels (SPEC §9.1)
  DefaultMinMarginPx* = 2'i32      # 2-pixel border margin (SPEC §9.1)
  ContactToleranceM* = 1e-5'f64    # 1e-5 m contact/anchor tolerance (SPEC §6)
  TransformToleranceM* = 1e-6'f64  # 1e-6 m exact transform/camera comparison

type
  InstanceImageStats* = object
    id*: Id
    label*: uint32
    pixelCount*: int64
    coverage*: float64
    visible*: bool
    minX*, maxX*: int32
    minY*, maxY*: int32
    marginLeft*, marginRight*, marginTop*, marginBottom*: int32
    minMarginPx*: int32
    minDepthM*, maxDepthM*: float32
    centroidX*, centroidY*: float64

  FrameStats* = object
    tick*: Tick
    width*, height*: int32
    totalPixels*: int64
    backgroundPixels*: int64
    foregroundPixels*: int64
    invalidLabelPixels*: int64
    nonFiniteRgbaPixels*: int64
    nonFiniteDepthPixels*: int64
    depthLabelMismatchPixels*: int64
    minDepthM*, maxDepthM*: float32
    instances*: seq[InstanceImageStats]

  InspectOptions* = object
    minCoverage*: float64
    minMarginPx*: int32
    checkOrientation*: bool
    checkFraming*: bool
    exemptMarginIds*: seq[string]
    requiredSubjects*: seq[string]

  OrderRule* = object
    earlier*: Id
    later*: Id
    minGapFrames*: int64
    strict*: bool
    recommendedDeltaFrames*: int64 # < 0 means no specific delta recommendation
    earlierLabel*: string
    laterLabel*: string

  TickInterval* = object
    firstTick*, lastTick*: Tick
    count*: int64
    worstTick*: Tick
    worstValue*: float64

  MotionStats* = object
    sampleCount*: int64
    minFloorClearanceM*: float64
    maxLockGapM*: float64
    maxPenetrationM*: float64
    floorPenetration*: TickInterval
    lockSeparation*: TickInterval
    boxPenetration*: TickInterval

  MotionReport* = object
    stats*: MotionStats
    issues*: seq[Issue]

# ---------------------------------------------------------------------------
# Internal pure math & utility helpers (unexported to avoid operator clashes)
# ---------------------------------------------------------------------------

type
  Vec3d = array[3, float64]

func isFinite32(x: float32): bool {.inline.} =
  classify(x) notin {fcNan, fcInf, fcNegInf}

func isFinite64(x: float64): bool {.inline.} =
  classify(x) notin {fcNan, fcInf, fcNegInf}

func isFiniteVec3(v: Vec3): bool {.inline.} =
  isFinite32(v[0]) and isFinite32(v[1]) and isFinite32(v[2])

func isFiniteVec4(v: Vec4): bool {.inline.} =
  isFinite32(v[0]) and isFinite32(v[1]) and isFinite32(v[2]) and isFinite32(v[3])

func isFiniteAffine(m: Affine[Local, World]): bool =
  for c in 0..3:
    if not isFiniteVec4(m.cols[c]):
      return false
  true

func toVec3d(v: Vec3): Vec3d {.inline.} =
  [float64(v[0]), float64(v[1]), float64(v[2])]

func vsub(a, b: Vec3d): Vec3d {.inline.} =
  [a[0] - b[0], a[1] - b[1], a[2] - b[2]]

func vadd(a, b: Vec3d): Vec3d {.inline.} =
  [a[0] + b[0], a[1] + b[1], a[2] + b[2]]

func vdot(a, b: Vec3d): float64 {.inline.} =
  a[0] * b[0] + a[1] * b[1] + a[2] * b[2]

func vcross(a, b: Vec3d): Vec3d {.inline.} =
  [
    a[1] * b[2] - a[2] * b[1],
    a[2] * b[0] - a[0] * b[2],
    a[0] * b[1] - a[1] * b[0]
  ]

func vlen(a: Vec3d): float64 {.inline.} =
  sqrt(vdot(a, a))

func vnorm(a: Vec3d, ok: var bool): Vec3d =
  let l = vlen(a)
  if not isFinite64(l) or l <= 1e-12:
    ok = false
    return [0.0, 0.0, 0.0]
  ok = true
  [a[0] / l, a[1] / l, a[2] / l]

func instanceWorldCenter(inst: Instance): Vec3d {.inline.} =
  # Column-indexed: cols[3] is translation column (SPEC §3.1)
  [float64(inst.toWorld.cols[3][0]),
   float64(inst.toWorld.cols[3][1]),
   float64(inst.toWorld.cols[3][2])]

func applyAffinePoint(m: Affine[Local, World], p: Vec3d): Vec3d {.inline.} =
  # cols[column][row] * [px, py, pz, 1]^T
  [
    float64(m.cols[0][0]) * p[0] + float64(m.cols[1][0]) * p[1] + float64(m.cols[2][0]) * p[2] + float64(m.cols[3][0]),
    float64(m.cols[0][1]) * p[0] + float64(m.cols[1][1]) * p[1] + float64(m.cols[2][1]) * p[2] + float64(m.cols[3][1]),
    float64(m.cols[0][2]) * p[0] + float64(m.cols[1][2]) * p[1] + float64(m.cols[2][2]) * p[2] + float64(m.cols[3][2])
  ]

func applyAffineDir(m: Affine[Local, World], d: Vec3d): Vec3d {.inline.} =
  # cols[column][row] * [dx, dy, dz, 0]^T
  [
    float64(m.cols[0][0]) * d[0] + float64(m.cols[1][0]) * d[1] + float64(m.cols[2][0]) * d[2],
    float64(m.cols[0][1]) * d[0] + float64(m.cols[1][1]) * d[1] + float64(m.cols[2][1]) * d[2],
    float64(m.cols[0][2]) * d[0] + float64(m.cols[1][2]) * d[1] + float64(m.cols[2][2]) * d[2]
  ]

func stageRank(stage: string): int =
  case stage
  of "read": 0
  of "plan": 1
  of "sample": 2
  of "kernel": 3
  of "layout": 4
  of "render": 5
  of "inspect": 6
  of "export": 7
  of "bake": 8
  else: 99

func emptySpan(): Span {.inline.} =
  Span(path: "", line: 0'i32, column: 0'i32)

func makeIssue(code, stage: string, severity: Severity, subject: Id,
               tick: Tick, source: Span, message, hint: string): Issue =
  Issue(
    code: code,
    message: message,
    hint: hint,
    stage: stage,
    severity: severity,
    subject: subject,
    source: source,
    tick: tick
  )

func cmpIssues(a, b: Issue): int =
  result = cmp(stageRank(a.stage), stageRank(b.stage))
  if result != 0: return
  result = cmp(int64(a.tick), int64(b.tick))
  if result != 0: return
  result = cmp(string(a.subject), string(b.subject))
  if result != 0: return
  result = cmp(a.code, b.code)
  if result != 0: return
  result = cmp(a.source.path, b.source.path)
  if result != 0: return
  result = cmp(a.source.line, b.source.line)
  if result != 0: return
  result = cmp(a.source.column, b.source.column)

proc sortIssues*(issues: seq[Issue]): seq[Issue] =
  ## Canonical SPEC §12 diagnostic ordering:
  ## stage order, tick, subject, code, source span.
  result = issues
  result.sort(cmpIssues)

func defaultInspectOptions*(): InspectOptions =
  InspectOptions(
    minCoverage: DefaultMinCoverage,
    minMarginPx: DefaultMinMarginPx,
    checkOrientation: true,
    checkFraming: true,
    exemptMarginIds: @["floor"],
    requiredSubjects: @[]
  )

func tickToFrame*(t: Tick, rate: Rate): int64 =
  ## Invert tick(f) = floor((f * 48000 * den + floor(num / 2)) / num).
  ## Returns nearest frame index for valid positive rates, or -1 if invalid.
  if rate.num <= 0 or rate.den <= 0:
    return -1'i64
  let denom = TicksPerSecond * int64(rate.den)
  let t64 = int64(t)
  if t64 < 0:
    return -1'i64
  # Use float64 check to avoid int64 overflow on extreme ticks, exact int64 when safe
  let maxSafeTick = (high(int64) - denom div 2) div int64(rate.num)
  if t64 <= maxSafeTick:
    result = (t64 * int64(rate.num) + denom div 2) div denom
  else:
    result = int64(round(float64(t64) * float64(rate.num) / float64(denom)))

func countWord(n: int64): string =
  case n
  of 0: "zero"
  of 1: "one"
  of 2: "two"
  of 3: "three"
  of 4: "four"
  of 5: "five"
  of 6: "six"
  of 7: "seven"
  of 8: "eight"
  of 9: "nine"
  of 10: "ten"
  of 11: "eleven"
  of 12: "twelve"
  else: $n

func frameUnit(n: int64): string =
  if n == 1: "frame" else: "frames"

func capitalizeFirst(s: string): string =
  if s.len == 0: return s
  result = s
  result[0] = toUpperAscii(result[0])

# ---------------------------------------------------------------------------
# Camera projection helper (SPEC §3.1, §9.1)
# ---------------------------------------------------------------------------

type
  CamBasis = object
    valid: bool
    eye: Vec3d
    forward: Vec3d
    right: Vec3d
    up: Vec3d
    tanHalfV: float64
    aspect: float64
    nearM: float64
    farM: float64

func buildCamBasis(cam: Camera, width, height: int32): CamBasis =
  if width <= 0 or height <= 0:
    return CamBasis(valid: false)
  let eyeV = Vec3(cam.eye)
  let tgtV = Vec3(cam.target)
  let upV = Vec3(cam.up)
  if not (isFiniteVec3(eyeV) and isFiniteVec3(tgtV) and isFiniteVec3(upV)):
    return CamBasis(valid: false)
  if not (isFinite32(cam.vfovRad) and isFinite32(cam.nearM) and isFinite32(cam.farM)):
    return CamBasis(valid: false)
  let vfov = float64(cam.vfovRad)
  let nearM = float64(cam.nearM)
  let farM = float64(cam.farM)
  if vfov <= 0.0 or vfov >= PI or nearM <= 0.0 or nearM >= farM:
    return CamBasis(valid: false)

  let eye = toVec3d(eyeV)
  let tgt = toVec3d(tgtV)
  let upHint = toVec3d(upV)

  var okF, okR = false
  let fwd = vnorm(vsub(tgt, eye), okF)
  if not okF:
    return CamBasis(valid: false)
  let right = vnorm(vcross(fwd, upHint), okR)
  if not okR:
    return CamBasis(valid: false)
  let corrUp = vcross(right, fwd)

  CamBasis(
    valid: true,
    eye: eye,
    forward: fwd,
    right: right,
    up: corrUp,
    tanHalfV: tan(vfov * 0.5),
    aspect: float64(width) / float64(height),
    nearM: nearM,
    farM: farM
  )

func projectPoint(cb: CamBasis, p: Vec3d, width, height: int32,
                  px, py, depth: var float64): bool =
  if not cb.valid:
    return false
  let delta = vsub(p, cb.eye)
  depth = vdot(delta, cb.forward)
  if not isFinite64(depth) or depth <= 1e-6:
    return false
  let u = vdot(delta, cb.right) / (depth * cb.aspect * cb.tanHalfV)
  let v = vdot(delta, cb.up) / (depth * cb.tanHalfV)
  if not (isFinite64(u) and isFinite64(v)):
    return false
  # SPEC §9.1: u = 2(i+0.5)/width - 1, v = 1 - 2(j+0.5)/height
  px = (u + 1.0) * 0.5 * float64(width)
  py = (1.0 - v) * 0.5 * float64(height)
  true

# ---------------------------------------------------------------------------
# Image statistics computation (SPEC §9.1, §12.1)
# ---------------------------------------------------------------------------

proc computeImageStats*(frame: Snapshot, image: Image): FrameStats =
  ## Computes per-instance coverage, bounding boxes, border margins, centroids,
  ## and depth ranges from a Snapshot and rendered Image. Safe on malformed images.
  result.tick = frame.tick
  result.width = image.width
  result.height = image.height
  result.minDepthM = Inf.float32
  result.maxDepthM = 0.0'f32

  let instCount = frame.instances.len
  result.instances = newSeq[InstanceImageStats](instCount)
  var sumX = newSeq[float64](instCount)
  var sumY = newSeq[float64](instCount)

  for i in 0 ..< instCount:
    result.instances[i] = InstanceImageStats(
      id: frame.instances[i].id,
      label: uint32(i + 1),
      pixelCount: 0,
      coverage: 0.0,
      visible: false,
      minX: -1'i32, maxX: -1'i32,
      minY: -1'i32, maxY: -1'i32,
      marginLeft: -1'i32, marginRight: -1'i32,
      marginTop: -1'i32, marginBottom: -1'i32,
      minMarginPx: -1'i32,
      minDepthM: Inf.float32,
      maxDepthM: 0.0'f32,
      centroidX: 0.0,
      centroidY: 0.0
    )

  if image.width <= 0 or image.height <= 0:
    return
  let totalPixels = int64(image.width) * int64(image.height)
  if totalPixels > MaxImagePixels:
    return
  if int64(image.rgba.len) != totalPixels or
     int64(image.depthM.len) != totalPixels or
     int64(image.labels.len) != totalPixels:
    return

  result.totalPixels = totalPixels
  var anyValidFgDepth = false

  let w = int(image.width)
  let h = int(image.height)
  var p = 0
  for y in 0 ..< h:
    for x in 0 ..< w:
      let rgba = image.rgba[p]
      let depth = image.depthM[p]
      let label = image.labels[p]

      if not isFiniteVec4(rgba):
        inc result.nonFiniteRgbaPixels
      let depthFinite = isFinite32(depth)
      if not depthFinite:
        inc result.nonFiniteDepthPixels

      if label == 0'u32:
        inc result.backgroundPixels
        if depthFinite and depth != 0.0'f32:
          inc result.depthLabelMismatchPixels
      elif label <= uint32(instCount):
        inc result.foregroundPixels
        let idx = int(label) - 1
        var st = addr result.instances[idx]
        if not st.visible:
          st.visible = true
          st.minX = int32(x)
          st.maxX = int32(x)
          st.minY = int32(y)
          st.maxY = int32(y)
        else:
          if int32(x) < st.minX: st.minX = int32(x)
          if int32(x) > st.maxX: st.maxX = int32(x)
          if int32(y) < st.minY: st.minY = int32(y)
          if int32(y) > st.maxY: st.maxY = int32(y)
        inc st.pixelCount
        sumX[idx] += float64(x) + 0.5
        sumY[idx] += float64(y) + 0.5

        if depthFinite:
          if depth <= 0.0'f32:
            inc result.depthLabelMismatchPixels
          else:
            if depth < st.minDepthM: st.minDepthM = depth
            if depth > st.maxDepthM: st.maxDepthM = depth
            if depth < result.minDepthM: result.minDepthM = depth
            if depth > result.maxDepthM: result.maxDepthM = depth
            anyValidFgDepth = true
      else:
        inc result.invalidLabelPixels

      inc p

  if not anyValidFgDepth:
    result.minDepthM = 0.0'f32
    result.maxDepthM = 0.0'f32

  for i in 0 ..< instCount:
    var st = addr result.instances[i]
    if st.visible and st.pixelCount > 0:
      st.coverage = float64(st.pixelCount) / float64(totalPixels)
      st.centroidX = sumX[i] / float64(st.pixelCount)
      st.centroidY = sumY[i] / float64(st.pixelCount)
      st.marginLeft = st.minX
      st.marginRight = (image.width - 1'i32) - st.maxX
      st.marginTop = st.minY
      st.marginBottom = (image.height - 1'i32) - st.maxY
      st.minMarginPx = min(min(st.marginLeft, st.marginRight),
                           min(st.marginTop, st.marginBottom))
      if not isFinite32(st.minDepthM):
        st.minDepthM = 0.0'f32
    else:
      st.minDepthM = 0.0'f32
      st.maxDepthM = 0.0'f32

# ---------------------------------------------------------------------------
# Image & frame inspection (SPEC §§9.1, 12, 14) -> ports.Inspect
# ---------------------------------------------------------------------------

proc inspectWithOptions*(frame: Snapshot, image: Image,
                         opts: InspectOptions): seq[Issue] =
  ## Full image plane, numeric integrity, label/depth consistency,
  ## framing/margin/coverage, and orientation/vertical-flip inspection.
  var issues: seq[Issue] = @[]
  let tick = frame.tick
  let noSpan = emptySpan()

  # 1. Dimension & buffer length validation
  if image.width <= 0 or image.height <= 0:
    issues.add makeIssue(
      "VIEW001", "inspect", Severity.error, Id(""), tick, noSpan,
      fmt"Invalid image dimensions {image.width}x{image.height} at tick {int64(tick)}; width and height must be positive.",
      "Render with positive width and height (e.g. 640x360 or 1280x720)."
    )
    return sortIssues(issues)

  let totalPixels = int64(image.width) * int64(image.height)
  if totalPixels > MaxImagePixels:
    issues.add makeIssue(
      "CAP001", "inspect", Severity.error, Id(""), tick, noSpan,
      fmt"Image dimensions {image.width}x{image.height} ({totalPixels} pixels) exceed maximum supported {MaxImagePixels} pixels.",
      "Reduce render resolution to at most 16,777,216 pixels."
    )
    return sortIssues(issues)

  if int64(image.rgba.len) != totalPixels or
     int64(image.depthM.len) != totalPixels or
     int64(image.labels.len) != totalPixels:
    issues.add makeIssue(
      "VIEW001", "inspect", Severity.error, Id(""), tick, noSpan,
      fmt"Image buffer length mismatch for {image.width}x{image.height} (expected {totalPixels}): rgba={image.rgba.len}, depthM={image.depthM.len}, labels={image.labels.len}.",
      "Ensure rgba, depthM, and labels each contain exactly width * height elements."
    )
    return sortIssues(issues)

  # 2. Single-pass per-pixel integrity check (collecting first witnesses)
  let instCount = frame.instances.len
  let camBasis = buildCamBasis(frame.camera, image.width, image.height)

  var nonFiniteRgbaCount = 0'i64
  var firstRgbaX, firstRgbaY, firstRgbaChan = -1
  var firstRgbaVal = 0.0'f32
  var firstRgbaSubj = Id("")

  var nonFiniteDepthCount = 0'i64
  var firstDepthX, firstDepthY = -1
  var firstDepthVal = 0.0'f32
  var firstDepthSubj = Id("")

  var invalidLabelCount = 0'i64
  var firstInvalidLabelX, firstInvalidLabelY = -1
  var firstInvalidLabel = 0'u32
  var maxInvalidLabel = 0'u32

  var bgDepthErrCount = 0'i64
  var firstBgDepthX, firstBgDepthY = -1
  var firstBgDepthVal = 0.0'f32

  var fgDepthErrCount = 0'i64
  var firstFgDepthX, firstFgDepthY = -1
  var firstFgDepthVal = 0.0'f32
  var firstFgDepthSubj = Id("")

  var clipRangeErrCount = 0'i64
  var firstClipX, firstClipY = -1
  var firstClipDepthVal = 0.0'f32
  var firstClipSubj = Id("")

  let w = int(image.width)
  let h = int(image.height)
  var p = 0
  for y in 0 ..< h:
    for x in 0 ..< w:
      let rgba = image.rgba[p]
      let depth = image.depthM[p]
      let label = image.labels[p]
      let subj = if label >= 1'u32 and label <= uint32(instCount):
                   frame.instances[int(label) - 1].id
                 else:
                   Id("")

      if not isFiniteVec4(rgba):
        if nonFiniteRgbaCount == 0:
          firstRgbaX = x
          firstRgbaY = y
          firstRgbaSubj = subj
          for c in 0..3:
            if not isFinite32(rgba[c]):
              firstRgbaChan = c
              firstRgbaVal = rgba[c]
              break
        inc nonFiniteRgbaCount

      let depthFinite = isFinite32(depth)
      if not depthFinite:
        if nonFiniteDepthCount == 0:
          firstDepthX = x
          firstDepthY = y
          firstDepthVal = depth
          firstDepthSubj = subj
        inc nonFiniteDepthCount

      if label == 0'u32:
        if depthFinite and depth != 0.0'f32:
          if bgDepthErrCount == 0:
            firstBgDepthX = x
            firstBgDepthY = y
            firstBgDepthVal = depth
          inc bgDepthErrCount
      elif label <= uint32(instCount):
        if depthFinite:
          if depth <= 0.0'f32:
            if fgDepthErrCount == 0:
              firstFgDepthX = x
              firstFgDepthY = y
              firstFgDepthVal = depth
              firstFgDepthSubj = subj
            inc fgDepthErrCount
          elif camBasis.valid and
               (float64(depth) < camBasis.nearM - 1e-4 or float64(depth) > camBasis.farM + 1e-4):
            if clipRangeErrCount == 0:
              firstClipX = x
              firstClipY = y
              firstClipDepthVal = depth
              firstClipSubj = subj
            inc clipRangeErrCount
      else:
        if invalidLabelCount == 0:
          firstInvalidLabelX = x
          firstInvalidLabelY = y
          firstInvalidLabel = label
        if label > maxInvalidLabel:
          maxInvalidLabel = label
        inc invalidLabelCount

      inc p

  if nonFiniteRgbaCount > 0:
    let chanName = case firstRgbaChan
                   of 0: "R"
                   of 1: "G"
                   of 2: "B"
                   of 3: "A"
                   else: "?"
    issues.add makeIssue(
      "NUM001", "inspect", Severity.error, firstRgbaSubj, tick, noSpan,
      fmt"Nonfinite RGBA value {firstRgbaVal} in channel {chanName} at pixel ({firstRgbaX},{firstRgbaY}) (tick {int64(tick)}, {nonFiniteRgbaCount} pixel(s) affected, expected finite value).",
      "Check shading and lighting calculations for division by zero or invalid normals."
    )

  if nonFiniteDepthCount > 0:
    issues.add makeIssue(
      "NUM001", "inspect", Severity.error, firstDepthSubj, tick, noSpan,
      fmt"Nonfinite depth value {firstDepthVal} at pixel ({firstDepthX},{firstDepthY}) (tick {int64(tick)}, {nonFiniteDepthCount} pixel(s) affected, expected finite view depth >= 0).",
      "Check ray/box slab intersection and zero-direction handling in the renderer."
    )

  if invalidLabelCount > 0:
    issues.add makeIssue(
      "VIEW001", "inspect", Severity.error, Id(""), tick, noSpan,
      fmt"Out-of-range label ID {firstInvalidLabel} (max observed {maxInvalidLabel}) at pixel ({firstInvalidLabelX},{firstInvalidLabelY}) at tick {int64(tick)}; valid range is 0..{instCount} ({invalidLabelCount} pixel(s) affected).",
      "Assign label 0 for background and sorted instance index + 1 for hits."
    )

  if bgDepthErrCount > 0:
    issues.add makeIssue(
      "VIEW001", "inspect", Severity.error, Id(""), tick, noSpan,
      fmt"Background pixel ({firstBgDepthX},{firstBgDepthY}) has label 0 with nonzero depth {firstBgDepthVal} m at tick {int64(tick)} ({bgDepthErrCount} pixel(s) affected; expected depth 0).",
      "Write depth 0.0 whenever label is 0."
    )

  if fgDepthErrCount > 0:
    issues.add makeIssue(
      "VIEW001", "inspect", Severity.error, firstFgDepthSubj, tick, noSpan,
      fmt"Foreground pixel ({firstFgDepthX},{firstFgDepthY}) for subject '{string(firstFgDepthSubj)}' has nonpositive depth {firstFgDepthVal} m at tick {int64(tick)} ({fgDepthErrCount} pixel(s) affected; expected finite depth > 0).",
      "Record positive linear view depth for every foreground hit."
    )

  if clipRangeErrCount > 0:
    issues.add makeIssue(
      "VIEW001", "inspect", Severity.error, firstClipSubj, tick, noSpan,
      fmt"Foreground pixel ({firstClipX},{firstClipY}) for subject '{string(firstClipSubj)}' has view depth {firstClipDepthVal} m outside camera clip interval [{camBasis.nearM}, {camBasis.farM}] m at tick {int64(tick)} ({clipRangeErrCount} pixel(s) affected).",
      "Clip intersections to the camera [nearM, farM] view-depth interval."
    )

  # 3. Per-instance framing, coverage, and 2-pixel border margin checks (SPEC §9.1)
  let stats = computeImageStats(frame, image)

  if opts.checkFraming and instCount > 0:
    for i in 0 ..< instCount:
      let st = stats.instances[i]
      let name = string(st.id)

      let checkThis =
        if opts.requiredSubjects.len > 0:
          name in opts.requiredSubjects
        else:
          name notin opts.exemptMarginIds

      if not checkThis:
        continue

      let covPct = st.coverage * 100.0
      let minCovPct = opts.minCoverage * 100.0

      if not st.visible or st.pixelCount == 0:
        issues.add makeIssue(
          "VIEW001", "inspect", Severity.error, st.id, tick, noSpan,
          fmt"Subject '{name}' is not visible at tick {int64(tick)} (bounds=none, coverage=0.0000%, minimum required {minCovPct:.4f}%).",
          fmt"Adjust camera framing or motion so '{name}' remains visible inside the viewport."
        )
        continue

      if st.coverage < opts.minCoverage:
        issues.add makeIssue(
          "VIEW001", "inspect", Severity.error, st.id, tick, noSpan,
          fmt"Subject '{name}' coverage {covPct:.4f}% ({st.pixelCount}/{totalPixels} px) at tick {int64(tick)} is below minimum {minCovPct:.4f}% (bounds=[{st.minX}..{st.maxX}, {st.minY}..{st.maxY}]).",
          fmt"Move camera closer or verify '{name}' is not obscured or clipped."
        )

      if st.minMarginPx < opts.minMarginPx:
        issues.add makeIssue(
          "VIEW001", "inspect", Severity.error, st.id, tick, noSpan,
          fmt"Subject '{name}' violates {opts.minMarginPx}-pixel border margin at tick {int64(tick)}: minMargin={st.minMarginPx} px (L={st.marginLeft}, R={st.marginRight}, T={st.marginTop}, B={st.marginBottom}), bounds=[{st.minX}..{st.maxX}, {st.minY}..{st.maxY}], coverage={covPct:.4f}%.",
          fmt"Widen camera framing or pull back so '{name}' keeps at least a {opts.minMarginPx}-pixel margin from all borders."
        )

  # 4. Orientation / vertical flip & projected location consistency check (SPEC §3.1, §14)
  if opts.checkOrientation and camBasis.valid and instCount > 0:
    type ProjSample = object
      idx: int
      id: Id
      expectedX, expectedY: float64
      renderedX, renderedY: float64
      projMinX, projMaxX, projMinY, projMaxY: float64
      hasFullBoxProj: bool

    var samples: seq[ProjSample] = @[]
    let halfH = 0.5 * float64(image.height)

    for i in 0 ..< instCount:
      let st = stats.instances[i]
      if not st.visible or st.pixelCount == 0:
        continue
      let name = string(st.id)
      if opts.requiredSubjects.len > 0:
        if name notin opts.requiredSubjects: continue
      elif name in opts.exemptMarginIds:
        continue

      let inst = frame.instances[i]
      if not (isFiniteAffine(inst.toWorld) and isFiniteVec3(inst.extent)):
        continue
      let center = instanceWorldCenter(inst)
      var expX, expY, depth: float64
      if not projectPoint(camBasis, center, image.width, image.height, expX, expY, depth):
        continue

      # Also project the 8 box corners to get exact conservative 2D screen bounds
      let hx = 0.5 * float64(inst.extent[0])
      let hy = 0.5 * float64(inst.extent[1])
      let hz = 0.5 * float64(inst.extent[2])
      var pMinX = Inf
      var pMaxX = -Inf
      var pMinY = Inf
      var pMaxY = -Inf
      var allCornersFront = true
      for sx in [-1.0, 1.0]:
        for sy in [-1.0, 1.0]:
          for sz in [-1.0, 1.0]:
            let cornerW = applyAffinePoint(inst.toWorld, [sx * hx, sy * hy, sz * hz])
            var cx, cy, cd: float64
            if projectPoint(camBasis, cornerW, image.width, image.height, cx, cy, cd) and cd > camBasis.nearM * 0.5:
              if cx < pMinX: pMinX = cx
              if cx > pMaxX: pMaxX = cx
              if cy < pMinY: pMinY = cy
              if cy > pMaxY: pMaxY = cy
            else:
              allCornersFront = false

      samples.add ProjSample(
        idx: i,
        id: st.id,
        expectedX: expX,
        expectedY: expY,
        renderedX: st.centroidX,
        renderedY: st.centroidY,
        projMinX: pMinX, projMaxX: pMaxX,
        projMinY: pMinY, projMaxY: pMaxY,
        hasFullBoxProj: allCornersFront
      )

    var flipDetected = false
    var flipWitnessMsg = ""
    var flipSubject = Id("")

    # 4a. Pairwise vertical order inversion check
    let minPairSepY = max(6.0, 0.02 * float64(image.height))
    for a in 0 ..< samples.len:
      for b in (a + 1) ..< samples.len:
        let sa = samples[a]
        let sb = samples[b]
        let expDy = sa.expectedY - sb.expectedY
        let renDy = sa.renderedY - sb.renderedY
        if abs(expDy) >= minPairSepY and (expDy * renDy < 0.0):
          let flipA = float64(image.height) - sa.renderedY
          let flipB = float64(image.height) - sb.renderedY
          let errNorm = abs(sa.renderedY - sa.expectedY) + abs(sb.renderedY - sb.expectedY)
          let errFlip = abs(flipA - sa.expectedY) + abs(flipB - sb.expectedY)
          if errFlip < errNorm * 0.5:
            flipDetected = true
            flipSubject = sa.id
            flipWitnessMsg = fmt"Vertical flip detected at tick {int64(tick)}: '{string(sa.id)}' expected Y={sa.expectedY:.1f} vs rendered Y={sa.renderedY:.1f}, '{string(sb.id)}' expected Y={sb.expectedY:.1f} vs rendered Y={sb.renderedY:.1f} (vertical order inverted; unflipped error={errFlip:.1f} px vs observed={errNorm:.1f} px)."
            break
      if flipDetected:
        break

    # 4b. Midline-offset vertical flip check (works even for a single foreground subject)
    if not flipDetected:
      let minMidOffset = max(8.0, 0.03 * float64(image.height))
      var offMidCount = 0
      var sumNormalErr = 0.0
      var sumFlippedErr = 0.0
      var worstIdx = -1
      var worstNormErr = -1.0
      for k in 0 ..< samples.len:
        let s = samples[k]
        if abs(s.expectedY - halfH) >= minMidOffset:
          let en = abs(s.renderedY - s.expectedY)
          let ef = abs((float64(image.height) - s.renderedY) - s.expectedY)
          sumNormalErr += en
          sumFlippedErr += ef
          inc offMidCount
          if en > worstNormErr:
            worstNormErr = en
            worstIdx = k

      let minErrDiff = max(12.0, 0.04 * float64(image.height))
      if offMidCount > 0 and sumFlippedErr < 0.35 * sumNormalErr and
         (sumNormalErr - sumFlippedErr) > minErrDiff:
        let wSample = samples[worstIdx]
        let st = stats.instances[wSample.idx]
        flipDetected = true
        flipSubject = wSample.id
        flipWitnessMsg = fmt"Vertical flip detected at tick {int64(tick)}: '{string(wSample.id)}' projected Y={wSample.expectedY:.1f} px but rendered centroid Y={wSample.renderedY:.1f} px (flipped match={float64(image.height) - wSample.renderedY:.1f} px, bounds=[{st.minX}..{st.maxX}, {st.minY}..{st.maxY}], coverage={st.coverage * 100.0:.4f}%)."

    if flipDetected:
      issues.add makeIssue(
        "VIEW001", "inspect", Severity.error, flipSubject, tick, noSpan,
        flipWitnessMsg,
        "Ensure image row 0 is the top scanline (v = 1 - 2*(j+0.5)/height) and perform at most one origin conversion."
      )
    else:
      # 4c. Individual label/projection mismatch check (catches swapped label IDs)
      for s in samples:
        if s.hasFullBoxProj:
          let st = stats.instances[s.idx]
          let tolX = max(6.0, 0.15 * max(1.0, s.projMaxX - s.projMinX))
          let tolY = max(6.0, 0.15 * max(1.0, s.projMaxY - s.projMinY))
          let outX = s.renderedX < s.projMinX - tolX or s.renderedX > s.projMaxX + tolX
          let outY = s.renderedY < s.projMinY - tolY or s.renderedY > s.projMaxY + tolY
          if outX or outY:
            issues.add makeIssue(
              "VIEW001", "inspect", Severity.error, s.id, tick, noSpan,
              fmt"Subject '{string(s.id)}' rendered centroid ({s.renderedX:.1f},{s.renderedY:.1f}) disagrees with projected box [{s.projMinX:.1f}..{s.projMaxX:.1f}, {s.projMinY:.1f}..{s.projMaxY:.1f}] at tick {int64(tick)} (bounds=[{st.minX}..{st.maxX}, {st.minY}..{st.maxY}], coverage={st.coverage * 100.0:.4f}%).",
              "Verify label-to-instance ID mapping (sorted instance index + 1) and camera basis orientation."
            )

  sortIssues(issues)

proc inspect*(frame: Snapshot, image: Image): seq[Issue] =
  ## Public port implementation matching contracts/ports.nim: ports.Inspect.
  inspectWithOptions(frame, image, defaultInspectOptions())

# ---------------------------------------------------------------------------
# General named-ordering assertions & transfer profile assertions (SPEC §§4.1, 6, 12)
# ---------------------------------------------------------------------------

proc findCueMap(plan: Plan): Table[string, Cue] =
  result = initTable[string, Cue]()
  for c in plan.cues:
    result[string(c.id)] = c

proc findEventMap(plan: Plan): Table[string, Event] =
  result = initTable[string, Event]()
  for e in plan.shot.events:
    result[string(e.id)] = e

proc findBoxMap(plan: Plan): Table[string, Box] =
  result = initTable[string, Box]()
  for b in plan.shot.boxes:
    result[string(b.id)] = b

proc checkOrderings*(plan: Plan, rules: seq[OrderRule]): seq[Issue] =
  ## General named-ordering assertion checker.
  ## Validates each OrderRule against resolved cues in `plan` and emits TIME003
  ## with exact event tick, source span, frame discrepancy, and repair hint.
  var issues: seq[Issue] = @[]
  let cueMap = findCueMap(plan)
  let eventMap = findEventMap(plan)
  let rate = plan.shot.rate

  for rule in rules:
    let earlierKey = string(rule.earlier)
    let laterKey = string(rule.later)
    let earlierLbl = if rule.earlierLabel.len > 0: rule.earlierLabel else: earlierKey
    let laterLbl = if rule.laterLabel.len > 0: rule.laterLabel else: capitalizeFirst(laterKey)

    if earlierKey notin cueMap:
      issues.add makeIssue(
        "TIME003", "plan", Severity.error, rule.earlier, Tick(-1), emptySpan(),
        fmt"Required ordering event '{earlierKey}' is missing from resolved plan cues (needed before '{laterKey}').",
        fmt"Define event '{earlierKey}' in the shot event graph."
      )
      continue

    if laterKey notin cueMap:
      issues.add makeIssue(
        "TIME003", "plan", Severity.error, rule.later, Tick(-1), emptySpan(),
        fmt"Required ordering event '{laterKey}' is missing from resolved plan cues (needed after '{earlierKey}').",
        fmt"Define event '{laterKey}' in the shot event graph."
      )
      continue

    let earlierCue = cueMap[earlierKey]
    let laterCue = cueMap[laterKey]
    let earlierFrame = tickToFrame(earlierCue.tick, rate)
    let laterFrame = tickToFrame(laterCue.tick, rate)
    let laterSpan = if laterKey in eventMap: eventMap[laterKey].source else: emptySpan()

    let requiredGap = if rule.strict and rule.minGapFrames <= 0: 1'i64 else: rule.minGapFrames
    let actualGap = laterFrame - earlierFrame

    let violated =
      if rate.num > 0 and rate.den > 0 and earlierFrame >= 0 and laterFrame >= 0:
        actualGap < requiredGap
      else:
        if rule.strict: int64(laterCue.tick) <= int64(earlierCue.tick)
        else: int64(laterCue.tick) < int64(earlierCue.tick)

    if violated:
      let msg =
        if laterFrame < earlierFrame:
          let diff = earlierFrame - laterFrame
          fmt"{laterLbl} starts at frame {laterFrame}, {countWord(diff)} {frameUnit(diff)} before {earlierLbl} at {earlierFrame}."
        elif laterFrame == earlierFrame:
          fmt"{laterLbl} starts at frame {laterFrame}, at the same frame as {earlierLbl} (requires at least {requiredGap} {frameUnit(requiredGap)} after {earlierLbl})."
        else:
          fmt"{laterLbl} starts at frame {laterFrame}, only {countWord(actualGap)} {frameUnit(actualGap)} after {earlierLbl} at {earlierFrame} (requires at least {requiredGap} {frameUnit(requiredGap)})."

      let hint =
        if rule.recommendedDeltaFrames >= 0:
          fmt"Set {laterKey}.after to {earlierKey} and {laterKey}.delta to {rule.recommendedDeltaFrames} {frameUnit(rule.recommendedDeltaFrames)}."
        else:
          fmt"Set {laterKey}.after to {earlierKey} with a delta of at least {max(0'i64, requiredGap)} {frameUnit(max(0'i64, requiredGap))}."

      issues.add makeIssue(
        "TIME003", "plan", Severity.error, rule.later, laterCue.tick, laterSpan,
        msg, hint
      )

  sortIssues(issues)

proc transferOrderRules*(): seq[OrderRule] =
  ## Canonical named-ordering assertions for the transfer profile (SPEC §6).
  ## Prioritizes locked <= lift (Edit B) and all physical sequence invariants.
  @[
    OrderRule(earlier: Id("start"),   later: Id("contact"), minGapFrames: 1, strict: true,  recommendedDeltaFrames: 36, earlierLabel: "start",   laterLabel: "Contact"),
    OrderRule(earlier: Id("contact"), later: Id("locked"),  minGapFrames: 0, strict: false, recommendedDeltaFrames: 6,  earlierLabel: "contact", laterLabel: "Lock"),
    OrderRule(earlier: Id("locked"),  later: Id("lift"),    minGapFrames: 0, strict: false, recommendedDeltaFrames: 2,  earlierLabel: "lock",    laterLabel: "Lift"),
    OrderRule(earlier: Id("lift"),    later: Id("high"),    minGapFrames: 1, strict: true,  recommendedDeltaFrames: 30, earlierLabel: "lift",    laterLabel: "High"),
    OrderRule(earlier: Id("high"),    later: Id("cross"),   minGapFrames: 0, strict: false, recommendedDeltaFrames: 10, earlierLabel: "high",    laterLabel: "Cross"),
    OrderRule(earlier: Id("cross"),   later: Id("arrive"),  minGapFrames: 1, strict: true,  recommendedDeltaFrames: 60, earlierLabel: "cross",   laterLabel: "Arrive"),
    OrderRule(earlier: Id("arrive"),  later: Id("lower"),   minGapFrames: 0, strict: false, recommendedDeltaFrames: 10, earlierLabel: "arrive",  laterLabel: "Lower"),
    OrderRule(earlier: Id("lower"),   later: Id("land"),    minGapFrames: 1, strict: true,  recommendedDeltaFrames: 30, earlierLabel: "lower",   laterLabel: "Land"),
    OrderRule(earlier: Id("land"),    later: Id("release"), minGapFrames: 0, strict: false, recommendedDeltaFrames: 6,  earlierLabel: "land",    laterLabel: "Release"),
    OrderRule(earlier: Id("release"), later: Id("clear"),   minGapFrames: 0, strict: false, recommendedDeltaFrames: 6,  earlierLabel: "release", laterLabel: "Clear"),
    OrderRule(earlier: Id("clear"),   later: Id("park"),    minGapFrames: 1, strict: true,  recommendedDeltaFrames: 30, earlierLabel: "clear",   laterLabel: "Park")
  ]

proc transferAssertions*(plan: Plan): seq[Issue] =
  ## Profile-specific semantic assertions for `--profile transfer` (SPEC §§4.1, 6, 12).
  ## Called by the driver BEFORE rendering.
  ## Prioritizes TIME003 ordering violations ahead of secondary binding/contact errors
  ## (SPEC §2.2 & SWARM.md Q: suppress duplicate downstream symptoms on Edit B).
  let orderIssues = checkOrderings(plan, transferOrderRules())
  for iss in orderIssues:
    if iss.severity == Severity.error:
      return sortIssues(orderIssues)

  var issues: seq[Issue] = orderIssues
  let boxMap = findBoxMap(plan)
  let cueMap = findCueMap(plan)
  let noSpan = emptySpan()

  # Required transfer entities
  for reqId in ["head", "cargo", "floor"]:
    if reqId notin boxMap:
      issues.add makeIssue(
        "REF001", "plan", Severity.error, Id(reqId), Tick(-1), noSpan,
        fmt"Transfer profile requires box '{reqId}', which is missing from the plan.",
        fmt"Add box '{reqId}' to the shot."
      )
  if issues.len > 0:
    return sortIssues(issues)

  let headBox = boxMap["head"]
  let cargoBox = boxMap["cargo"]
  let floorBox = boxMap["floor"]

  # 1. Floor resting contact check for cargo home
  let floorTopY = float64(Vec3(floorBox.home)[1]) + 0.5 * float64(floorBox.extent[1])
  let cargoHomeBottomY = float64(Vec3(cargoBox.home)[1]) - 0.5 * float64(cargoBox.extent[1])
  let floorGap = cargoHomeBottomY - floorTopY
  if abs(floorGap) > ContactToleranceM:
    issues.add makeIssue(
      "CONTACT001", "plan", Severity.error, Id("cargo"), Tick(0), noSpan,
      fmt"Pair (cargo, floor) violates resting floor contact at tick 0: gap={floorGap:.6f} m (tolerance {ContactToleranceM:.1e} m; cargo bottom={cargoHomeBottomY:.6f} m, floor top={floorTopY:.6f} m).",
      fmt"Set cargo home.y to {floorTopY + 0.5 * float64(cargoBox.extent[1]):.4f} m so crate bottom rests flush on floor."
    )

  # 2. Binding offset check between head and cargo
  var foundHeadCargoBinding = false
  for b in plan.shot.bindings:
    if string(b.parent) == "head" and string(b.child) == "cargo":
      foundHeadCargoBinding = true
      let bindTick = if string(b.first) in cueMap: cueMap[string(b.first)].tick else: Tick(-1)
      let off = Vec3(b.offset)
      let expectedOffY = -(0.5 * float64(headBox.extent[1]) + 0.5 * float64(cargoBox.extent[1]))
      let gapX = float64(off[0])
      let gapY = float64(off[1]) - expectedOffY
      let gapZ = float64(off[2])
      let totalErr = sqrt(gapX * gapX + gapY * gapY + gapZ * gapZ)
      if totalErr > ContactToleranceM:
        issues.add makeIssue(
          "BIND001", "plan", Severity.error, Id("cargo"), bindTick, noSpan,
          fmt"Binding pair (head, cargo) offset ({off[0]:.6f}, {off[1]:.6f}, {off[2]:.6f}) m disagrees with flush contact offset (0, {expectedOffY:.6f}, 0) m at tick {int64(bindTick)} (gap={totalErr:.6f} m, tolerance {ContactToleranceM:.1e} m).",
          fmt"Set head->cargo binding offset to [0, {expectedOffY:.4f}, 0] metres."
        )
      break

  if not foundHeadCargoBinding:
    issues.add makeIssue(
      "BIND001", "plan", Severity.error, Id("cargo"), Tick(-1), noSpan,
      "Transfer profile requires an active attachment binding from 'head' to 'cargo'.",
      "Add binding [\"head\", \"cargo\", \"locked\", \"release\", [0, -0.4, 0]]."
    )

  # 3. Validate head contact/land track endpoints against flush cargo contact height
  let expectedHeadContactY = floorTopY + float64(cargoBox.extent[1]) + 0.5 * float64(headBox.extent[1])
  for seg in plan.shot.tracks:
    if string(seg.target) != "head":
      continue
    if string(seg.last) == "contact":
      let endY = float64(Vec3(seg.b)[1])
      let gap = endY - expectedHeadContactY
      if abs(gap) > ContactToleranceM:
        let cTick = if "contact" in cueMap: cueMap["contact"].tick else: Tick(-1)
        issues.add makeIssue(
          "CONTACT001", "plan", Severity.error, Id("head"), cTick, noSpan,
          fmt"Pair (head, cargo) violates contact height at 'contact' (tick {int64(cTick)}): gap={gap:.6f} m (tolerance {ContactToleranceM:.1e} m; head center y={endY:.6f} m, expected {expectedHeadContactY:.6f} m).",
          fmt"Set head contact track endpoint y to {expectedHeadContactY:.4f} m."
        )
    if string(seg.last) == "land":
      let endY = float64(Vec3(seg.b)[1])
      let gap = endY - expectedHeadContactY
      if abs(gap) > ContactToleranceM:
        let lTick = if "land" in cueMap: cueMap["land"].tick else: Tick(-1)
        issues.add makeIssue(
          "CONTACT001", "plan", Severity.error, Id("head"), lTick, noSpan,
          fmt"Pair (head, cargo) violates landing height at 'land' (tick {int64(lTick)}): gap={gap:.6f} m (tolerance {ContactToleranceM:.1e} m; head center y={endY:.6f} m, expected {expectedHeadContactY:.6f} m).",
          fmt"Set head land track endpoint y to {expectedHeadContactY:.4f} m."
        )

  sortIssues(issues)

# ---------------------------------------------------------------------------
# Motion & contact inspection across sampled Snapshots (SPEC §§6, 12)
# ---------------------------------------------------------------------------

proc recordInterval(iv: var TickInterval, tick: Tick, magnitude: float64) =
  if iv.count == 0:
    iv.firstTick = tick
    iv.lastTick = tick
    iv.worstTick = tick
    iv.worstValue = magnitude
  else:
    if int64(tick) < int64(iv.firstTick): iv.firstTick = tick
    if int64(tick) > int64(iv.lastTick): iv.lastTick = tick
    if magnitude > iv.worstValue:
      iv.worstValue = magnitude
      iv.worstTick = tick
  inc iv.count

func camerasMatch(a, b: Camera, tol: float64): bool =
  let ea = Vec3(a.eye); let eb = Vec3(b.eye)
  let ta = Vec3(a.target); let tb = Vec3(b.target)
  let ua = Vec3(a.up); let ub = Vec3(b.up)
  for k in 0..2:
    if abs(float64(ea[k]) - float64(eb[k])) > tol: return false
    if abs(float64(ta[k]) - float64(tb[k])) > tol: return false
    if abs(float64(ua[k]) - float64(ub[k])) > tol: return false
  if abs(float64(a.vfovRad) - float64(b.vfovRad)) > tol: return false
  if abs(float64(a.nearM) - float64(b.nearM)) > tol: return false
  if abs(float64(a.farM) - float64(b.farM)) > tol: return false
  true

proc inspectMotionDetailed*(plan: Plan, samples: seq[Snapshot]): MotionReport =
  ## Inspects a sequence of sampled Snapshots against plan constraints:
  ## - finite transforms & extents
  ## - fixed camera stability
  ## - floor penetration (< -1e-5 m)
  ## - lock offset continuity & surface separation/penetration while bound (<= 1e-5 m)
  ## - non-bound AABB penetration between bound pairs (> 1e-5 m)
  ## - contact/land/release resting contact
  ## Collapses repeated sample failures per category while preserving first and worst witnesses.
  var issues: seq[Issue] = @[]
  var stats = MotionStats(
    sampleCount: int64(samples.len),
    minFloorClearanceM: Inf,
    maxLockGapM: 0.0,
    maxPenetrationM: 0.0
  )

  let cueMap = findCueMap(plan)
  let noSpan = emptySpan()

  var hasNonFinite = false
  var nonFiniteTick = Tick(-1)
  var nonFiniteSubj = Id("")

  var hasCamDrift = false
  var camDriftTick = Tick(-1)

  # Track first/worst witnesses for collapsed reporting (SPEC §12)
  var floorWitnessSubj = Id("")
  var floorWorstGap = 0.0

  var lockOffsetSubj = Id("")
  var lockOffsetParent = Id("")
  var lockOffsetIv = TickInterval()

  var lockSurfaceSubj = Id("")
  var lockSurfaceParent = Id("")
  var lockSurfaceWorstSigned = 0.0

  var penPairParent = Id("")
  var penPairChild = Id("")

  var contactCueIssues: seq[Issue] = @[]

  for snap in samples:
    # Build per-snapshot instance lookup
    var instMap = initTable[string, Instance]()
    for inst in snap.instances:
      if not (isFiniteAffine(inst.toWorld) and isFiniteVec3(inst.extent) and isFiniteVec3(inst.albedo)):
        if not hasNonFinite:
          hasNonFinite = true
          nonFiniteTick = snap.tick
          nonFiniteSubj = inst.id
      instMap[string(inst.id)] = inst

    # Camera stability check
    if not camerasMatch(snap.camera, plan.shot.camera, TransformToleranceM):
      if not hasCamDrift:
        hasCamDrift = true
        camDriftTick = snap.tick

    # Floor penetration check
    if "floor" in instMap:
      let fl = instMap["floor"]
      let flCenter = instanceWorldCenter(fl)
      let floorTopY = flCenter[1] + 0.5 * float64(fl.extent[1])
      for inst in snap.instances:
        if string(inst.id) == "floor":
          continue
        let c = instanceWorldCenter(inst)
        let bottomY = c[1] - 0.5 * float64(inst.extent[1])
        let clearance = bottomY - floorTopY
        if clearance < stats.minFloorClearanceM:
          stats.minFloorClearanceM = clearance
        if clearance < -ContactToleranceM:
          let pen = -clearance
          if pen > stats.maxPenetrationM:
            stats.maxPenetrationM = pen
          if pen > stats.floorPenetration.worstValue or stats.floorPenetration.count == 0:
            floorWitnessSubj = inst.id
            floorWorstGap = clearance
          recordInterval(stats.floorPenetration, snap.tick, pen)

    # Binding offset, lock surface contact, and inter-body penetration checks
    for b in plan.shot.bindings:
      let pKey = string(b.parent)
      let cKey = string(b.child)
      if pKey notin instMap or cKey notin instMap:
        continue
      let parentInst = instMap[pKey]
      let childInst = instMap[cKey]
      let pCenter = instanceWorldCenter(parentInst)
      let cCenter = instanceWorldCenter(childInst)

      let hasWindow = (string(b.first) in cueMap) and (string(b.last) in cueMap)
      let isLocked =
        if hasWindow:
          let fTick = int64(cueMap[string(b.first)].tick)
          let lTick = int64(cueMap[string(b.last)].tick)
          int64(snap.tick) >= fTick and int64(snap.tick) < lTick
        else:
          false

      if isLocked:
        let expectedChild = vadd(pCenter, applyAffineDir(parentInst.toWorld, toVec3d(Vec3(b.offset))))
        let gapM = vlen(vsub(cCenter, expectedChild))
        if gapM > stats.maxLockGapM:
          stats.maxLockGapM = gapM
        if gapM > ContactToleranceM:
          if gapM > lockOffsetIv.worstValue or lockOffsetIv.count == 0:
            lockOffsetParent = b.parent
            lockOffsetSubj = b.child
          recordInterval(lockOffsetIv, snap.tick, gapM)

        # Surface contact check along Y when parent sits above child (offset.y < 0)
        if Vec3(b.offset)[1] < 0.0'f32:
          let parentBottomY = pCenter[1] - 0.5 * float64(parentInst.extent[1])
          let childTopY = cCenter[1] + 0.5 * float64(childInst.extent[1])
          let surfaceGap = parentBottomY - childTopY
          let absGap = abs(surfaceGap)
          if absGap > ContactToleranceM:
            if absGap > stats.lockSeparation.worstValue or stats.lockSeparation.count == 0:
              lockSurfaceParent = b.parent
              lockSurfaceSubj = b.child
              lockSurfaceWorstSigned = surfaceGap
            recordInterval(stats.lockSeparation, snap.tick, absGap)

      # General AABB penetration check between parent and child (all ticks)
      var minOverlap = Inf
      var overlappingAllAxes = true
      for k in 0..2:
        let halfSum = 0.5 * (float64(parentInst.extent[k]) + float64(childInst.extent[k]))
        let dist = abs(pCenter[k] - cCenter[k])
        let ov = halfSum - dist
        if ov <= ContactToleranceM:
          overlappingAllAxes = false
          break
        if ov < minOverlap:
          minOverlap = ov

      if overlappingAllAxes and minOverlap > ContactToleranceM:
        if minOverlap > stats.maxPenetrationM:
          stats.maxPenetrationM = minOverlap
        if minOverlap > stats.boxPenetration.worstValue or stats.boxPenetration.count == 0:
          penPairParent = b.parent
          penPairChild = b.child
        recordInterval(stats.boxPenetration, snap.tick, minOverlap)

    # Exact contact cue spot checks (contact, land, release)
    if "head" in instMap and "cargo" in instMap and "floor" in instMap:
      let headC = instanceWorldCenter(instMap["head"])
      let cargoC = instanceWorldCenter(instMap["cargo"])
      let floorC = instanceWorldCenter(instMap["floor"])
      let floorTopY = floorC[1] + 0.5 * float64(instMap["floor"].extent[1])
      let cargoBottomY = cargoC[1] - 0.5 * float64(instMap["cargo"].extent[1])
      let cargoTopY = cargoC[1] + 0.5 * float64(instMap["cargo"].extent[1])
      let headBottomY = headC[1] - 0.5 * float64(instMap["head"].extent[1])

      for cueName in ["contact", "land", "release"]:
        if cueName in cueMap and int64(snap.tick) == int64(cueMap[cueName].tick):
          let hcGap = headBottomY - cargoTopY
          if abs(hcGap) > ContactToleranceM:
            contactCueIssues.add makeIssue(
              "CONTACT001", "inspect", Severity.error, Id("head"), snap.tick, noSpan,
              fmt"Pair (head, cargo) violates contact at cue '{cueName}' (tick {int64(snap.tick)}): gap={hcGap:.6f} m (tolerance {ContactToleranceM:.1e} m).",
              fmt"Align head bottom and cargo top at '{cueName}'."
            )
          let cfGap = cargoBottomY - floorTopY
          if abs(cfGap) > ContactToleranceM:
            contactCueIssues.add makeIssue(
              "CONTACT001", "inspect", Severity.error, Id("cargo"), snap.tick, noSpan,
              fmt"Pair (cargo, floor) violates resting contact at cue '{cueName}' (tick {int64(snap.tick)}): gap={cfGap:.6f} m (tolerance {ContactToleranceM:.1e} m).",
              fmt"Align cargo bottom to floor top at '{cueName}'."
            )

  if not isFinite64(stats.minFloorClearanceM):
    stats.minFloorClearanceM = 0.0

  if hasNonFinite:
    issues.add makeIssue(
      "NUM001", "inspect", Severity.error, nonFiniteSubj, nonFiniteTick, noSpan,
      fmt"Nonfinite transform, extent, or albedo detected on '{string(nonFiniteSubj)}' at tick {int64(nonFiniteTick)}.",
      "Verify sampler interpolation and plan geometry inputs are finite."
    )

  if hasCamDrift:
    issues.add makeIssue(
      "VIEW001", "inspect", Severity.error, Id(""), camDriftTick, noSpan,
      fmt"Camera parameters drifted from fixed shot camera at tick {int64(camDriftTick)}.",
      "Keep snapshot camera identical to plan.shot.camera for fixed-camera shots."
    )

  if stats.floorPenetration.count > 0:
    issues.add makeIssue(
      "CONTACT001", "inspect", Severity.error, floorWitnessSubj, stats.floorPenetration.firstTick, noSpan,
      fmt"Pair ({string(floorWitnessSubj)}, floor) penetrates floor across {stats.floorPenetration.count} sample(s) (ticks {int64(stats.floorPenetration.firstTick)}..{int64(stats.floorPenetration.lastTick)}): worst gap={floorWorstGap:.6f} m at tick {int64(stats.floorPenetration.worstTick)} (tolerance {ContactToleranceM:.1e} m).",
      fmt"Raise '{string(floorWitnessSubj)}' track or home height so bottom stays >= floor top."
    )

  if lockOffsetIv.count > 0:
    issues.add makeIssue(
      "BIND001", "inspect", Severity.error, lockOffsetSubj, lockOffsetIv.firstTick, noSpan,
      fmt"Binding pair ({string(lockOffsetParent)}, {string(lockOffsetSubj)}) violates lock offset across {lockOffsetIv.count} sample(s) (ticks {int64(lockOffsetIv.firstTick)}..{int64(lockOffsetIv.lastTick)}): worst gap={lockOffsetIv.worstValue:.6f} m at tick {int64(lockOffsetIv.worstTick)} (tolerance {ContactToleranceM:.1e} m).",
      fmt"Verify sampler places '{string(lockOffsetSubj)}' at parent pose + offset while bound."
    )

  if stats.lockSeparation.count > 0:
    let kind = if lockSurfaceWorstSigned > 0.0: "separation" else: "penetration"
    issues.add makeIssue(
      "CONTACT001", "inspect", Severity.error, lockSurfaceSubj, stats.lockSeparation.firstTick, noSpan,
      fmt"Pair ({string(lockSurfaceParent)}, {string(lockSurfaceSubj)}) exhibits {kind} while locked across {stats.lockSeparation.count} sample(s) (ticks {int64(stats.lockSeparation.firstTick)}..{int64(stats.lockSeparation.lastTick)}): worst gap={lockSurfaceWorstSigned:.6f} m at tick {int64(stats.lockSeparation.worstTick)} (tolerance {ContactToleranceM:.1e} m).",
      "Ensure binding offset equals -(parentHalfY + childHalfY) and child tracks parent without slip."
    )

  if stats.boxPenetration.count > 0:
    issues.add makeIssue(
      "CONTACT001", "inspect", Severity.error, penPairParent, stats.boxPenetration.firstTick, noSpan,
      fmt"Pair ({string(penPairParent)}, {string(penPairChild)}) penetrates across {stats.boxPenetration.count} sample(s) (ticks {int64(stats.boxPenetration.firstTick)}..{int64(stats.boxPenetration.lastTick)}): worst gap=-{stats.boxPenetration.worstValue:.6f} m at tick {int64(stats.boxPenetration.worstTick)} (tolerance {ContactToleranceM:.1e} m).",
      fmt"Adjust motion or binding offset so '{string(penPairParent)}' and '{string(penPairChild)}' do not interpenetrate."
    )

  for iss in contactCueIssues:
    issues.add iss

  MotionReport(stats: stats, issues: sortIssues(issues))

proc inspectMotion*(plan: Plan, samples: seq[Snapshot]): seq[Issue] =
  ## Convenience wrapper returning sorted issues from inspectMotionDetailed.
  inspectMotionDetailed(plan, samples).issues

proc checkBaselineAnchors*(plan: Plan, samples: seq[Snapshot]): seq[Issue] =
  ## Verifies sampled positions against the SPEC §6 canonical baseline anchor table
  ## within 1e-5 m for every anchor frame present in `samples`.
  type Anchor = tuple[frame: int64, hx, hy, cx, cy: float64]
  const Anchors: seq[Anchor] = @[
    (0'i64,   -1.0, 1.7, -1.0, 0.3),
    (36'i64,  -1.0, 0.7, -1.0, 0.3),
    (42'i64,  -1.0, 0.7, -1.0, 0.3),
    (44'i64,  -1.0, 0.7, -1.0, 0.3),
    (59'i64,  -1.0, 1.2, -1.0, 0.8),
    (74'i64,  -1.0, 1.7, -1.0, 1.3),
    (84'i64,  -1.0, 1.7, -1.0, 1.3),
    (114'i64,  0.0, 1.7,  0.0, 1.3),
    (144'i64,  1.0, 1.7,  1.0, 1.3),
    (154'i64,  1.0, 1.7,  1.0, 1.3),
    (169'i64,  1.0, 1.2,  1.0, 0.8),
    (184'i64,  1.0, 0.7,  1.0, 0.3),
    (190'i64,  1.0, 0.7,  1.0, 0.3),
    (196'i64,  1.0, 0.7,  1.0, 0.3),
    (226'i64,  1.0, 1.7,  1.0, 0.3),
    (239'i64,  1.0, 1.7,  1.0, 0.3)
  ]

  var issues: seq[Issue] = @[]
  var byFrame = initTable[int64, Snapshot]()
  for s in samples:
    let f = tickToFrame(s.tick, plan.shot.rate)
    if f >= 0:
      byFrame[f] = s

  let noSpan = emptySpan()
  for a in Anchors:
    if a.frame notin byFrame:
      continue
    let snap = byFrame[a.frame]
    for inst in snap.instances:
      let name = string(inst.id)
      if name == "head":
        let c = instanceWorldCenter(inst)
        let err = vlen(vsub(c, [a.hx, a.hy, 0.0]))
        if err > ContactToleranceM:
          issues.add makeIssue(
            "CONTACT001", "inspect", Severity.error, Id("head"), snap.tick, noSpan,
            fmt"Anchor mismatch for 'head' at frame {a.frame} (tick {int64(snap.tick)}): observed ({c[0]:.6f},{c[1]:.6f},{c[2]:.6f}) vs expected ({a.hx:.3f},{a.hy:.3f},0.000), gap={err:.6f} m (tolerance {ContactToleranceM:.1e} m).",
            "Check head track endpoints, cue resolution, and cubic interpolation."
          )
      elif name == "cargo":
        let c = instanceWorldCenter(inst)
        let err = vlen(vsub(c, [a.cx, a.cy, 0.0]))
        if err > ContactToleranceM:
          issues.add makeIssue(
            "CONTACT001", "inspect", Severity.error, Id("cargo"), snap.tick, noSpan,
            fmt"Anchor mismatch for 'cargo' at frame {a.frame} (tick {int64(snap.tick)}): observed ({c[0]:.6f},{c[1]:.6f},{c[2]:.6f}) vs expected ({a.cx:.3f},{a.cy:.3f},0.000), gap={err:.6f} m (tolerance {ContactToleranceM:.1e} m).",
            "Check cargo home pose, attachment binding window, and cold-seek release pose."
          )

  sortIssues(issues)

# ---------------------------------------------------------------------------
# Shot & Image Comparison (SPEC §§6, 12: Edit A, Edit C, Identical)
# ---------------------------------------------------------------------------

func vec3Equal(a, b: Vec3, tol: float64): bool =
  abs(float64(a[0]) - float64(b[0])) <= tol and
  abs(float64(a[1]) - float64(b[1])) <= tol and
  abs(float64(a[2]) - float64(b[2])) <= tol

func affineEqual(a, b: Affine[Local, World], tol: float64): bool =
  for c in 0..3:
    for r in 0..3:
      if abs(float64(a.cols[c][r]) - float64(b.cols[c][r])) > tol:
        return false
  true

proc compareShots*(basePlan, revPlan: Plan,
                   baseFrames, revFrames: seq[Snapshot],
                   editMode: string): seq[Issue] =
  ## Compares baseline vs revised plans and sampled snapshots under an edit contract:
  ## - "contact-plus-six" (Edit A): contact/locked/lift/park shifted +6 frames;
  ##   for f=0..N-7 revised cargo(f+6)==baseline cargo(f), head matches from base contact onward;
  ##   camera, floor, albedos, extents, object IDs, frame count & rate unchanged.
  ## - "albedo-only" (Edit C): cargo albedo changes only; cues, transforms, camera,
  ##   extents, object IDs, and non-cargo albedos identical.
  ## - "identical": full bitwise/tolerance identity across cues, boxes, camera, and snapshots.
  var issues: seq[Issue] = @[]
  let noSpan = emptySpan()
  let mode = editMode.toLowerAscii().strip()

  if mode notin ["contact-plus-six", "albedo-only", "cargo-albedo", "edit-c", "identical"]:
    issues.add makeIssue(
      "CAP001", "inspect", Severity.error, Id(""), Tick(-1), noSpan,
      fmt"Unsupported compare edit mode '{editMode}'; supported modes are 'contact-plus-six', 'albedo-only', and 'identical'.",
      "Pass --edit contact-plus-six, --edit albedo-only, or --edit identical."
    )
    return sortIssues(issues)

  # Common invariants across all three edit modes: rate, frame count, camera, sorted object IDs, extents
  if basePlan.shot.rate.num != revPlan.shot.rate.num or
     basePlan.shot.rate.den != revPlan.shot.rate.den:
    issues.add makeIssue(
      "TIME002", "inspect", Severity.error, Id(""), Tick(-1), noSpan,
      fmt"Frame rate changed under '{editMode}': base {basePlan.shot.rate.num}/{basePlan.shot.rate.den} vs rev {revPlan.shot.rate.num}/{revPlan.shot.rate.den}.",
      "Preserve frame rate during timing and material edits."
    )

  if basePlan.shot.frames != revPlan.shot.frames:
    issues.add makeIssue(
      "TIME002", "inspect", Severity.error, Id(""), Tick(-1), noSpan,
      fmt"Frame count changed under '{editMode}': base {basePlan.shot.frames} vs rev {revPlan.shot.frames}.",
      "Preserve total frame count under this edit."
    )

  if not camerasMatch(basePlan.shot.camera, revPlan.shot.camera, TransformToleranceM):
    issues.add makeIssue(
      "VIEW001", "inspect", Severity.error, Id(""), Tick(-1), noSpan,
      fmt"Camera changed unexpectedly under '{editMode}'.",
      "Leave camera unchanged for this edit."
    )

  let baseBoxes = findBoxMap(basePlan)
  let revBoxes = findBoxMap(revPlan)
  var baseIds: seq[string] = @[]
  var revIds: seq[string] = @[]
  for k in baseBoxes.keys: baseIds.add k
  for k in revBoxes.keys: revIds.add k
  baseIds.sort()
  revIds.sort()

  if baseIds != revIds:
    issues.add makeIssue(
      "REF001", "inspect", Severity.error, Id(""), Tick(-1), noSpan,
      fmt"Object ID set changed under '{editMode}': base={baseIds} vs rev={revIds}.",
      "Preserve all object identities across edits."
    )
    return sortIssues(issues)

  let isAlbedoEdit = mode in ["albedo-only", "cargo-albedo", "edit-c"]
  var cargoAlbedoChanged = false

  for idStr in baseIds:
    let bb = baseBoxes[idStr]
    let rb = revBoxes[idStr]
    if not vec3Equal(bb.extent, rb.extent, TransformToleranceM):
      issues.add makeIssue(
        "CONTACT001", "inspect", Severity.error, Id(idStr), Tick(-1), noSpan,
        fmt"Box '{idStr}' extent changed under '{editMode}'.",
        "Preserve box geometry extents under this edit."
      )
    if isAlbedoEdit:
      if idStr == "cargo":
        if not vec3Equal(bb.albedo, rb.albedo, TransformToleranceM):
          cargoAlbedoChanged = true
      else:
        if not vec3Equal(bb.albedo, rb.albedo, TransformToleranceM):
          issues.add makeIssue(
            "VIEW001", "inspect", Severity.error, Id(idStr), Tick(-1), noSpan,
            fmt"Non-cargo box '{idStr}' albedo changed under '{editMode}'.",
            "Modify only cargo albedo for Edit C."
          )
    else:
      if not vec3Equal(bb.albedo, rb.albedo, TransformToleranceM):
        issues.add makeIssue(
          "VIEW001", "inspect", Severity.error, Id(idStr), Tick(-1), noSpan,
          fmt"Box '{idStr}' albedo changed unexpectedly under '{editMode}'.",
          "Preserve box albedos under timing/identity comparisons."
        )

  if isAlbedoEdit and not cargoAlbedoChanged:
    issues.add makeIssue(
      "VIEW001", "inspect", Severity.error, Id("cargo"), Tick(-1), noSpan,
      "Cargo albedo did not change under Edit C ('albedo-only').",
      "Update cargo albedo to a distinct linear RGB value."
    )

  # Index snapshots by frame number
  var baseByFrame = initTable[int64, Snapshot]()
  var revByFrame = initTable[int64, Snapshot]()
  for s in baseFrames:
    let f = tickToFrame(s.tick, basePlan.shot.rate)
    if f >= 0: baseByFrame[f] = s
  for s in revFrames:
    let f = tickToFrame(s.tick, revPlan.shot.rate)
    if f >= 0: revByFrame[f] = s

  let baseCues = findCueMap(basePlan)
  let revCues = findCueMap(revPlan)

  if mode == "contact-plus-six":
    # Verify cue shifts: start stays 0; contact, locked, lift, park (and all downstream cues) shift +6
    for c in basePlan.cues:
      let name = string(c.id)
      if name notin revCues:
        issues.add makeIssue(
          "TIME003", "inspect", Severity.error, c.id, c.tick, noSpan,
          fmt"Cue '{name}' missing from revised plan under 'contact-plus-six'.",
          "Preserve all named cues when shifting contact by +6 frames."
        )
        continue
      let bf = tickToFrame(c.tick, basePlan.shot.rate)
      let rf = tickToFrame(revCues[name].tick, revPlan.shot.rate)
      let expectedShift = if name == "start": 0'i64 else: 6'i64
      if rf != bf + expectedShift:
        issues.add makeIssue(
          "TIME003", "inspect", Severity.error, c.id, revCues[name].tick, noSpan,
          fmt"Cue '{name}' shifted from frame {bf} to {rf} (expected {bf + expectedShift}) under 'contact-plus-six'.",
          "Ensure contact shifts by +6 frames and downstream cues depend on contact."
        )

    let baseContactFrame =
      if "contact" in baseCues: tickToFrame(baseCues["contact"].tick, basePlan.shot.rate)
      else: 36'i64
    let maxShiftedBase = int64(basePlan.shot.frames) - 7'i64

    var cargoMismatchCount = 0'i64
    var firstCargoMismatchFrame = -1'i64
    var firstCargoMismatchTick = Tick(-1)
    var worstCargoGap = 0.0

    var headMismatchCount = 0'i64
    var firstHeadMismatchFrame = -1'i64
    var firstHeadMismatchTick = Tick(-1)
    var worstHeadGap = 0.0

    var floorMismatchCount = 0'i64
    var firstFloorMismatchTick = Tick(-1)

    for f in 0'i64 .. maxShiftedBase:
      if (f notin baseByFrame) or ((f + 6'i64) notin revByFrame):
        continue
      let bs = baseByFrame[f]
      let rs = revByFrame[f + 6'i64]

      var bMap = initTable[string, Instance]()
      var rMap = initTable[string, Instance]()
      for inst in bs.instances: bMap[string(inst.id)] = inst
      for inst in rs.instances: rMap[string(inst.id)] = inst

      if "cargo" in bMap and "cargo" in rMap:
        let gap = vlen(vsub(instanceWorldCenter(rMap["cargo"]), instanceWorldCenter(bMap["cargo"])))
        if gap > ContactToleranceM:
          if cargoMismatchCount == 0:
            firstCargoMismatchFrame = f
            firstCargoMismatchTick = rs.tick
          if gap > worstCargoGap: worstCargoGap = gap
          inc cargoMismatchCount

      if f >= baseContactFrame and "head" in bMap and "head" in rMap:
        let gap = vlen(vsub(instanceWorldCenter(rMap["head"]), instanceWorldCenter(bMap["head"])))
        if gap > ContactToleranceM:
          if headMismatchCount == 0:
            firstHeadMismatchFrame = f
            firstHeadMismatchTick = rs.tick
          if gap > worstHeadGap: worstHeadGap = gap
          inc headMismatchCount

      if "floor" in bMap and "floor" in rMap:
        if not affineEqual(bMap["floor"].toWorld, rMap["floor"].toWorld, TransformToleranceM):
          if floorMismatchCount == 0:
            firstFloorMismatchTick = rs.tick
          inc floorMismatchCount

    if cargoMismatchCount > 0:
      issues.add makeIssue(
        "CONTACT001", "inspect", Severity.error, Id("cargo"), firstCargoMismatchTick, noSpan,
        fmt"Revised cargo(f+6) differs from baseline cargo(f) across {cargoMismatchCount} frame(s), first at base frame {firstCargoMismatchFrame} (worst gap={worstCargoGap:.6f} m, tolerance {ContactToleranceM:.1e} m).",
        "Ensure all events after contact shift together by +6 frames."
      )

    if headMismatchCount > 0:
      issues.add makeIssue(
        "CONTACT001", "inspect", Severity.error, Id("head"), firstHeadMismatchTick, noSpan,
        fmt"Revised head(f+6) differs from baseline head(f) from contact onward across {headMismatchCount} frame(s), first at base frame {firstHeadMismatchFrame} (worst gap={worstHeadGap:.6f} m, tolerance {ContactToleranceM:.1e} m).",
        "Ensure head tracks after contact shift uniformly by +6 frames."
      )

    if floorMismatchCount > 0:
      issues.add makeIssue(
        "CONTACT001", "inspect", Severity.error, Id("floor"), firstFloorMismatchTick, noSpan,
        fmt"Floor transform changed unexpectedly under 'contact-plus-six' ({floorMismatchCount} frame(s)).",
        "Keep floor static and unchanged during Edit A."
      )

  else:
    # "albedo-only" or "identical": all cues and all transforms must match frame-for-frame
    if basePlan.cues.len != revPlan.cues.len:
      issues.add makeIssue(
        "TIME003", "inspect", Severity.error, Id(""), Tick(-1), noSpan,
        fmt"Cue count changed under '{editMode}': base={basePlan.cues.len} vs rev={revPlan.cues.len}.",
        "Keep all cues unchanged under this edit."
      )
    else:
      for c in basePlan.cues:
        let name = string(c.id)
        if name notin revCues or int64(revCues[name].tick) != int64(c.tick):
          issues.add makeIssue(
            "TIME003", "inspect", Severity.error, c.id, c.tick, noSpan,
            fmt"Cue '{name}' tick changed unexpectedly under '{editMode}'.",
            "Keep timing cues unchanged under this edit."
          )

    var xformMismatchCount = 0'i64
    var firstXformFrame = -1'i64
    var firstXformTick = Tick(-1)
    var firstXformSubj = Id("")
    var worstXformGap = 0.0

    for f, bs in baseByFrame:
      if f notin revByFrame:
        continue
      let rs = revByFrame[f]
      if not camerasMatch(bs.camera, rs.camera, TransformToleranceM):
        issues.add makeIssue(
          "VIEW001", "inspect", Severity.error, Id(""), rs.tick, noSpan,
          fmt"Snapshot camera changed at frame {f} under '{editMode}'.",
          "Leave camera unchanged."
        )
      if bs.instances.len != rs.instances.len:
        issues.add makeIssue(
          "REF001", "inspect", Severity.error, Id(""), rs.tick, noSpan,
          fmt"Instance count changed at frame {f} under '{editMode}': base={bs.instances.len} vs rev={rs.instances.len}.",
          "Preserve instance list across frames."
        )
        continue
      for i in 0 ..< bs.instances.len:
        let bi = bs.instances[i]
        let ri = rs.instances[i]
        if string(bi.id) != string(ri.id):
          issues.add makeIssue(
            "REF001", "inspect", Severity.error, ri.id, rs.tick, noSpan,
            fmt"Instance label order changed at frame {f}, slot {i}: '{string(bi.id)}' vs '{string(ri.id)}'.",
            "Keep instances sorted by ascending ASCII ID."
          )
          continue
        if not affineEqual(bi.toWorld, ri.toWorld, TransformToleranceM):
          let gap = vlen(vsub(instanceWorldCenter(ri), instanceWorldCenter(bi)))
          if xformMismatchCount == 0:
            firstXformFrame = f
            firstXformTick = rs.tick
            firstXformSubj = ri.id
          if gap > worstXformGap: worstXformGap = gap
          inc xformMismatchCount

    if xformMismatchCount > 0:
      issues.add makeIssue(
        "CONTACT001", "inspect", Severity.error, firstXformSubj, firstXformTick, noSpan,
        fmt"Instance transforms changed unexpectedly under '{editMode}' across {xformMismatchCount} instance-frame(s), first on '{string(firstXformSubj)}' at frame {firstXformFrame} (worst center gap={worstXformGap:.6f} m).",
        "Ensure transforms remain identical when only material albedo changes."
      )

  sortIssues(issues)

proc compareImages*(baseImg, revImg: Image,
                    baseFrame, revFrame: Snapshot,
                    editMode: string): seq[Issue] =
  ## Pixel-level comparison for rendered images under "albedo-only" (Edit C) or "identical".
  var issues: seq[Issue] = @[]
  let tick = revFrame.tick
  let noSpan = emptySpan()
  let mode = editMode.toLowerAscii().strip()

  if baseImg.width != revImg.width or baseImg.height != revImg.height:
    issues.add makeIssue(
      "VIEW001", "inspect", Severity.error, Id(""), tick, noSpan,
      fmt"Image dimensions differ under '{editMode}': {baseImg.width}x{baseImg.height} vs {revImg.width}x{revImg.height}.",
      "Render both baseline and revised images at the same resolution."
    )
    return sortIssues(issues)

  let n = baseImg.rgba.len
  if revImg.rgba.len != n or baseImg.depthM.len != n or revImg.depthM.len != n or
     baseImg.labels.len != n or revImg.labels.len != n:
    issues.add makeIssue(
      "VIEW001", "inspect", Severity.error, Id(""), tick, noSpan,
      "Image plane buffer lengths are inconsistent during image comparison.",
      "Ensure both images have complete width * height RGBA, depth, and label planes."
    )
    return sortIssues(issues)

  var cargoLabel = 0'u32
  for i, inst in revFrame.instances:
    if string(inst.id) == "cargo":
      cargoLabel = uint32(i + 1)
      break

  var labelDiffs = 0'i64
  var depthDiffs = 0'i64
  var nonTargetColorDiffs = 0'i64
  var targetColorDiffs = 0'i64
  var targetVisiblePixels = 0'i64
  var firstNonTargetIdx = -1

  let isAlbedoEdit = mode in ["albedo-only", "cargo-albedo", "edit-c"]

  for p in 0 ..< n:
    if baseImg.labels[p] != revImg.labels[p]:
      inc labelDiffs
    if abs(float64(baseImg.depthM[p]) - float64(revImg.depthM[p])) > 1e-6:
      inc depthDiffs

    let ba = baseImg.rgba[p]
    let ra = revImg.rgba[p]
    let colorDiff = abs(float64(ba[0]) - float64(ra[0])) > 1e-6 or
                    abs(float64(ba[1]) - float64(ra[1])) > 1e-6 or
                    abs(float64(ba[2]) - float64(ra[2])) > 1e-6 or
                    abs(float64(ba[3]) - float64(ra[3])) > 1e-6

    if isAlbedoEdit and revImg.labels[p] == cargoLabel and cargoLabel > 0'u32:
      inc targetVisiblePixels
      if colorDiff:
        inc targetColorDiffs
    elif colorDiff:
      if firstNonTargetIdx < 0:
        firstNonTargetIdx = p
      inc nonTargetColorDiffs

  if labelDiffs > 0:
    issues.add makeIssue(
      "VIEW001", "inspect", Severity.error, Id(""), tick, noSpan,
      fmt"Label plane changed at {labelDiffs} pixel(s) under '{editMode}' at tick {int64(tick)}.",
      "Label masks must remain identical when geometry and camera do not change."
    )

  if depthDiffs > 0:
    issues.add makeIssue(
      "VIEW001", "inspect", Severity.error, Id(""), tick, noSpan,
      fmt"Depth plane changed at {depthDiffs} pixel(s) under '{editMode}' at tick {int64(tick)}.",
      "Depth plane must remain identical when geometry and camera do not change."
    )

  if nonTargetColorDiffs > 0:
    let x = firstNonTargetIdx mod int(revImg.width)
    let y = firstNonTargetIdx div int(revImg.width)
    issues.add makeIssue(
      "VIEW001", "inspect", Severity.error, Id(""), tick, noSpan,
      fmt"Unexpected color change outside target subject at {nonTargetColorDiffs} pixel(s), first at ({x},{y}) under '{editMode}' at tick {int64(tick)}.",
      "In the direct-light reference profile, only visible cargo pixels may change color under Edit C."
    )

  if isAlbedoEdit and targetVisiblePixels > 0 and targetColorDiffs == 0:
    issues.add makeIssue(
      "VIEW001", "inspect", Severity.error, Id("cargo"), tick, noSpan,
      fmt"Visible cargo ({targetVisiblePixels} px) showed no color change under '{editMode}' at tick {int64(tick)}.",
      "Ensure the revised cargo albedo is applied during rendering."
    )

  sortIssues(issues)
