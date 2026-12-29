## Standalone acceptance & unit test suite for Ticket Q (src/inspection/).
## Run:
##   nim c -r --mm:orc --path:. --nimcache:/tmp/nimcache_inspection -o:/tmp/nimbin_inspection_run tests/inspection/run.nim
##   nim c -r -d:release --mm:orc --path:. --nimcache:/tmp/nimcache_inspection_rel -o:/tmp/nimbin_inspection_run_rel tests/inspection/run.nim

import std/[json, math, os, osproc, strformat, strutils, tables]
import ../../contracts/v1
import ../../contracts/ports
import ../../src/inspection/api

# ---------------------------------------------------------------------------
# Compile-time port contract verification (SWARM.md)
# ---------------------------------------------------------------------------
let portCheckInspect: ports.Inspect = api.inspect
doAssert not portCheckInspect.isNil

# ---------------------------------------------------------------------------
# Private synthetic scene / sampler / ray-box renderer fixtures for testing
# ---------------------------------------------------------------------------

func mkTick(frame: int64, rate: Rate = Rate(num: 30, den: 1)): Tick =
  Tick((frame * 48000'i64 * int64(rate.den) + int64(rate.num) div 2) div int64(rate.num))

func mkTranslation(x, y, z: float32): Affine[Local, World] =
  # Column-indexed: cols[column][row]
  Affine[Local, World](cols: [
    [1.0'f32, 0.0'f32, 0.0'f32, 0.0'f32],
    [0.0'f32, 1.0'f32, 0.0'f32, 0.0'f32],
    [0.0'f32, 0.0'f32, 1.0'f32, 0.0'f32],
    [x,       y,       z,       1.0'f32]
  ])

func defaultCamera(): Camera =
  Camera(
    eye: Point[World]([4.0'f32, 3.3'f32, 7.0'f32]),
    target: Point[World]([0.0'f32, 1.0'f32, 0.0'f32]),
    up: Direction[World]([0.0'f32, 1.0'f32, 0.0'f32]),
    vfovRad: 0.62'f32,
    nearM: 0.1'f32,
    farM: 40.0'f32
  )

proc buildTransferPlan(contactFrame: int64 = 36,
                       pinLiftToStartFrame: int64 = -1,
                       cargoAlbedo: Vec3 = [0.9'f32, 0.3'f32, 0.04'f32],
                       bindOffset: Vec3 = [0.0'f32, -0.4'f32, 0.0'f32],
                       cargoHomeY: float32 = 0.3'f32): Plan =
  let rate = Rate(num: 30, den: 1)
  let boxes = @[
    Box(id: Id("cargo"), home: Point[World]([-1.0'f32, cargoHomeY, 0.0'f32]),
        extent: [0.8'f32, 0.6'f32, 0.6'f32], albedo: cargoAlbedo),
    Box(id: Id("floor"), home: Point[World]([0.0'f32, -0.05'f32, 0.0'f32]),
        extent: [12.0'f32, 0.1'f32, 12.0'f32], albedo: [0.12'f32, 0.15'f32, 0.2'f32]),
    Box(id: Id("head"), home: Point[World]([-1.0'f32, 1.7'f32, 0.0'f32]),
        extent: [0.52'f32, 0.2'f32, 0.46'f32], albedo: [0.08'f32, 0.55'f32, 0.55'f32])
  ]

  let fStart = 0'i64
  let fContact = contactFrame
  let fLocked = fContact + 6
  let fLift = if pinLiftToStartFrame >= 0: pinLiftToStartFrame else: fLocked + 2
  let fHigh = fLift + 30
  let fCross = fHigh + 10
  let fArrive = fCross + 60
  let fLower = fArrive + 10
  let fLand = fLower + 30
  let fRelease = fLand + 6
  let fClear = fRelease + 6
  let fPark = fClear + 30

  let liftAfter = if pinLiftToStartFrame >= 0: Id("start") else: Id("locked")
  let liftDelta = if pinLiftToStartFrame >= 0: mkTick(fLift, rate)
                  else: Tick(int64(mkTick(fLift, rate)) - int64(mkTick(fLocked, rate)))

  let liftSpan = Span(path: "transfer.json", line: 11'i32, column: 6'i32)

  let events = @[
    Event(id: Id("start"),   after: Id(""),        delta: Tick(0), source: Span(path: "transfer.json", line: 10, column: 6)),
    Event(id: Id("contact"), after: Id("start"),   delta: mkTick(fContact, rate), source: Span(path: "transfer.json", line: 10, column: 22)),
    Event(id: Id("locked"),  after: Id("contact"), delta: Tick(int64(mkTick(fLocked, rate)) - int64(mkTick(fContact, rate))), source: Span(path: "transfer.json", line: 10, column: 44)),
    Event(id: Id("lift"),    after: liftAfter,     delta: liftDelta, source: liftSpan),
    Event(id: Id("high"),    after: Id("lift"),    delta: Tick(int64(mkTick(fHigh, rate)) - int64(mkTick(fLift, rate))), source: Span(path: "transfer.json", line: 11, column: 28)),
    Event(id: Id("cross"),   after: Id("high"),    delta: Tick(int64(mkTick(fCross, rate)) - int64(mkTick(fHigh, rate))), source: Span(path: "transfer.json", line: 11, column: 48)),
    Event(id: Id("arrive"),  after: Id("cross"),   delta: Tick(int64(mkTick(fArrive, rate)) - int64(mkTick(fCross, rate))), source: Span(path: "transfer.json", line: 12, column: 6)),
    Event(id: Id("lower"),   after: Id("arrive"),  delta: Tick(int64(mkTick(fLower, rate)) - int64(mkTick(fArrive, rate))), source: Span(path: "transfer.json", line: 12, column: 28)),
    Event(id: Id("land"),    after: Id("lower"),   delta: Tick(int64(mkTick(fLand, rate)) - int64(mkTick(fLower, rate))), source: Span(path: "transfer.json", line: 12, column: 49)),
    Event(id: Id("release"), after: Id("land"),    delta: Tick(int64(mkTick(fRelease, rate)) - int64(mkTick(fLand, rate))), source: Span(path: "transfer.json", line: 13, column: 6)),
    Event(id: Id("clear"),   after: Id("release"), delta: Tick(int64(mkTick(fClear, rate)) - int64(mkTick(fRelease, rate))), source: Span(path: "transfer.json", line: 13, column: 28)),
    Event(id: Id("park"),    after: Id("clear"),   delta: Tick(int64(mkTick(fPark, rate)) - int64(mkTick(fClear, rate))), source: Span(path: "transfer.json", line: 13, column: 50))
  ]

  let tracks = @[
    Segment(target: Id("head"), first: Id("start"), last: Id("contact"),
            a: Point[World]([-1.0'f32, 1.7'f32, 0.0'f32]), b: Point[World]([-1.0'f32, 0.7'f32, 0.0'f32])),
    Segment(target: Id("head"), first: Id("lift"), last: Id("high"),
            a: Point[World]([-1.0'f32, 0.7'f32, 0.0'f32]), b: Point[World]([-1.0'f32, 1.7'f32, 0.0'f32])),
    Segment(target: Id("head"), first: Id("cross"), last: Id("arrive"),
            a: Point[World]([-1.0'f32, 1.7'f32, 0.0'f32]), b: Point[World]([1.0'f32, 1.7'f32, 0.0'f32])),
    Segment(target: Id("head"), first: Id("lower"), last: Id("land"),
            a: Point[World]([1.0'f32, 1.7'f32, 0.0'f32]), b: Point[World]([1.0'f32, 0.7'f32, 0.0'f32])),
    Segment(target: Id("head"), first: Id("clear"), last: Id("park"),
            a: Point[World]([1.0'f32, 0.7'f32, 0.0'f32]), b: Point[World]([1.0'f32, 1.7'f32, 0.0'f32]))
  ]

  let bindings = @[
    Attachment(parent: Id("head"), child: Id("cargo"),
               first: Id("locked"), last: Id("release"),
               offset: Direction[Local](bindOffset))
  ]

  let cues = @[
    Cue(id: Id("start"),   tick: mkTick(fStart, rate)),
    Cue(id: Id("contact"), tick: mkTick(fContact, rate)),
    Cue(id: Id("locked"),  tick: mkTick(fLocked, rate)),
    Cue(id: Id("lift"),    tick: mkTick(fLift, rate)),
    Cue(id: Id("high"),    tick: mkTick(fHigh, rate)),
    Cue(id: Id("cross"),   tick: mkTick(fCross, rate)),
    Cue(id: Id("arrive"),  tick: mkTick(fArrive, rate)),
    Cue(id: Id("lower"),   tick: mkTick(fLower, rate)),
    Cue(id: Id("land"),    tick: mkTick(fLand, rate)),
    Cue(id: Id("release"), tick: mkTick(fRelease, rate)),
    Cue(id: Id("clear"),   tick: mkTick(fClear, rate)),
    Cue(id: Id("park"),    tick: mkTick(fPark, rate))
  ]

  let shot = Shot(
    id: Id("transfer"),
    rate: rate,
    frames: 240'i32,
    camera: defaultCamera(),
    boxes: boxes,
    events: events,
    tracks: tracks,
    bindings: bindings
  )
  Plan(shot: shot, cues: cues)

proc synthSample(plan: Plan, at: Tick): Snapshot =
  var cueTicks = initTable[string, int64]()
  for c in plan.cues:
    cueTicks[string(c.id)] = int64(c.tick)

  proc evalHead(t: int64): Vec3 =
    result = Vec3(plan.shot.boxes[2].home)
    for seg in plan.shot.tracks:
      let t0 = cueTicks[string(seg.first)]
      let t1 = cueTicks[string(seg.last)]
      if t < t0: break
      let u = clamp(float64(t - t0) / float64(t1 - t0), 0.0, 1.0)
      let s = u * u * (3.0 - 2.0 * u)
      let a = Vec3(seg.a)
      let b = Vec3(seg.b)
      for k in 0..2:
        result[k] = float32((1.0 - s) * float64(a[k]) + s * float64(b[k]))

  let t = int64(at)
  let headPos = evalHead(t)
  let att = plan.shot.bindings[0]
  let lockT = cueTicks[string(att.first)]
  let relT = cueTicks[string(att.last)]
  var cargoPos = Vec3(plan.shot.boxes[0].home)
  if t >= lockT:
    let refHead = evalHead(min(t, relT))
    let off = Vec3(att.offset)
    for k in 0..2:
      cargoPos[k] = refHead[k] + off[k]

  let floorHome = Vec3(plan.shot.boxes[1].home)
  Snapshot(
    tick: at,
    camera: plan.shot.camera,
    instances: @[
      Instance(id: Id("cargo"), toWorld: mkTranslation(cargoPos[0], cargoPos[1], cargoPos[2]),
               extent: plan.shot.boxes[0].extent, albedo: plan.shot.boxes[0].albedo),
      Instance(id: Id("floor"), toWorld: mkTranslation(floorHome[0], floorHome[1], floorHome[2]),
               extent: plan.shot.boxes[1].extent, albedo: plan.shot.boxes[1].albedo),
      Instance(id: Id("head"), toWorld: mkTranslation(headPos[0], headPos[1], headPos[2]),
               extent: plan.shot.boxes[2].extent, albedo: plan.shot.boxes[2].albedo)
    ]
  )

proc synthRender(frame: Snapshot, width, height: int32): Image =
  ## Small independent synthetic ray/box renderer strictly for tests/inspection/.
  let n = int(width) * int(height)
  result = Image(
    width: width,
    height: height,
    rgba: newSeq[Vec4](n),
    depthM: newSeq[float32](n),
    labels: newSeq[uint32](n)
  )

  type V3 = array[3, float64]
  func sub3(a, b: V3): V3 = [a[0]-b[0], a[1]-b[1], a[2]-b[2]]
  func dot3(a, b: V3): float64 = a[0]*b[0] + a[1]*b[1] + a[2]*b[2]
  func cross3(a, b: V3): V3 = [a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0]]
  func norm3(a: V3): V3 =
    let l = sqrt(dot3(a, a))
    [a[0]/l, a[1]/l, a[2]/l]

  let eyeV = Vec3(frame.camera.eye)
  let tgtV = Vec3(frame.camera.target)
  let upV = Vec3(frame.camera.up)
  let eye: V3 = [float64(eyeV[0]), float64(eyeV[1]), float64(eyeV[2])]
  let tgt: V3 = [float64(tgtV[0]), float64(tgtV[1]), float64(tgtV[2])]
  let upHint: V3 = [float64(upV[0]), float64(upV[1]), float64(upV[2])]

  let fwd = norm3(sub3(tgt, eye))
  let right = norm3(cross3(fwd, upHint))
  let up = cross3(right, fwd)
  let aspect = float64(width) / float64(height)
  let tanHalf = tan(float64(frame.camera.vfovRad) * 0.5)
  let lightDir = norm3([-3.0, 5.0, 4.0])
  let nearM = float64(frame.camera.nearM)
  let farM = float64(frame.camera.farM)

  var p = 0
  for j in 0 ..< int(height):
    let v = 1.0 - 2.0 * (float64(j) + 0.5) / float64(height)
    for i in 0 ..< int(width):
      let u = 2.0 * (float64(i) + 0.5) / float64(width) - 1.0
      let dir = norm3([
        fwd[0] + right[0] * u * aspect * tanHalf + up[0] * v * tanHalf,
        fwd[1] + right[1] * u * aspect * tanHalf + up[1] * v * tanHalf,
        fwd[2] + right[2] * u * aspect * tanHalf + up[2] * v * tanHalf
      ])
      let dirDotFwd = dot3(dir, fwd)

      var bestDepth = Inf
      var bestLabel = 0'u32
      var bestNormal: V3 = [0.0, 1.0, 0.0]
      var bestAlbedo: Vec3 = [0.0'f32, 0.0'f32, 0.0'f32]

      for idx, inst in frame.instances:
        let c: V3 = [float64(inst.toWorld.cols[3][0]),
                     float64(inst.toWorld.cols[3][1]),
                     float64(inst.toWorld.cols[3][2])]
        let h: V3 = [0.5 * float64(inst.extent[0]),
                     0.5 * float64(inst.extent[1]),
                     0.5 * float64(inst.extent[2])]
        var tMin = -Inf
        var tMax = Inf
        var hitAxis = 0
        var hitSign = 1.0
        var missed = false
        for k in 0..2:
          let bMin = c[k] - h[k]
          let bMax = c[k] + h[k]
          if abs(dir[k]) < 1e-12:
            if eye[k] < bMin or eye[k] > bMax:
              missed = true
              break
          else:
            var t0 = (bMin - eye[k]) / dir[k]
            var t1 = (bMax - eye[k]) / dir[k]
            var sgn = -1.0
            if t0 > t1:
              swap(t0, t1)
              sgn = 1.0
            if t0 > tMin:
              tMin = t0
              hitAxis = k
              hitSign = sgn
            if t1 < tMax:
              tMax = t1
            if tMin > tMax:
              missed = true
              break
        if missed or tMin <= 0.0:
          continue
        let viewDepth = tMin * dirDotFwd
        if viewDepth < nearM or viewDepth > farM:
          continue
        if viewDepth < bestDepth:
          bestDepth = viewDepth
          bestLabel = uint32(idx + 1)
          bestNormal = [0.0, 0.0, 0.0]
          bestNormal[hitAxis] = hitSign
          bestAlbedo = inst.albedo

      if bestLabel == 0'u32:
        result.rgba[p] = [0.025'f32, 0.035'f32, 0.055'f32, 1.0'f32]
        result.depthM[p] = 0.0'f32
        result.labels[p] = 0'u32
      else:
        let ndl = max(0.0, dot3(bestNormal, lightDir))
        let diff = float32(0.22 + 0.78 * ndl)
        result.rgba[p] = [bestAlbedo[0] * diff, bestAlbedo[1] * diff, bestAlbedo[2] * diff, 1.0'f32]
        result.depthM[p] = float32(bestDepth)
        result.labels[p] = bestLabel
      inc p

proc encodeIssueForSchemaTest(iss: Issue): string =
  ## Local JSON serializer matching contracts/diagnostic.schema.json for schema verification.
  let sevStr = case iss.severity
               of Severity.info: "info"
               of Severity.warning: "warning"
               of Severity.error: "error"
  let j = %*{
    "version": 1,
    "severity": sevStr,
    "stage": iss.stage,
    "code": iss.code,
    "subject": string(iss.subject),
    "tick": int64(iss.tick),
    "source": {
      "path": iss.source.path,
      "line": iss.source.line,
      "column": iss.source.column
    },
    "message": iss.message,
    "hint": iss.hint
  }
  $j

# Collect all emitted diagnostics across tests for independent jsonschema validation
var allEmittedIssues: seq[Issue] = @[]

proc recordIssues(list: seq[Issue]) =
  for iss in list:
    allEmittedIssues.add iss

# ---------------------------------------------------------------------------
# TEST 1: Clean synthetic render & FrameStats verification
# ---------------------------------------------------------------------------
block testCleanImage:
  let plan = buildTransferPlan()
  let snap0 = synthSample(plan, mkTick(0))
  let snap114 = synthSample(plan, mkTick(114))
  let img0 = synthRender(snap0, 640, 360)
  let img114 = synthRender(snap114, 640, 360)

  let issues0 = api.inspect(snap0, img0)
  doAssert issues0.len == 0, "Expected clean frame 0, got: " & $issues0
  let issues114 = api.inspect(snap114, img114)
  doAssert issues114.len == 0, "Expected clean frame 114, got: " & $issues114

  let st0 = api.computeImageStats(snap0, img0)
  doAssert st0.width == 640 and st0.height == 360
  doAssert st0.totalPixels == 640 * 360
  doAssert st0.invalidLabelPixels == 0
  doAssert st0.nonFiniteRgbaPixels == 0
  doAssert st0.nonFiniteDepthPixels == 0
  doAssert st0.depthLabelMismatchPixels == 0
  doAssert st0.instances.len == 3
  # cargo (idx 0) and head (idx 2) must be visible with >= 0.05% coverage and >= 2px margin
  doAssert st0.instances[0].visible and st0.instances[0].coverage >= 0.0005 and st0.instances[0].minMarginPx >= 2
  doAssert st0.instances[2].visible and st0.instances[2].coverage >= 0.0005 and st0.instances[2].minMarginPx >= 2
  # head is above cargo in world +Y -> smaller pixel Y (top-down row 0)
  doAssert st0.instances[2].centroidY < st0.instances[0].centroidY
  echo fmt"[PASS] Test 1: Clean 640x360 render & FrameStats (cargo cov={st0.instances[0].coverage*100:.2f}% margin={st0.instances[0].minMarginPx}px, head cov={st0.instances[2].coverage*100:.2f}% margin={st0.instances[2].minMarginPx}px)"

# ---------------------------------------------------------------------------
# TEST 2: Deliberate image corruptions (vertical flip, clipped/off-camera cargo,
#         NaN depth, Inf color, out-of-range label, swapped labels, depth/label mismatch)
# ---------------------------------------------------------------------------
block testImageCorruptions:
  let plan = buildTransferPlan()
  let snap = synthSample(plan, mkTick(0))
  let cleanImg = synthRender(snap, 640, 360)

  # 2a. Vertical flip corruption
  var flippedImg = cleanImg
  let w = int(cleanImg.width)
  let h = int(cleanImg.height)
  for y in 0 ..< h:
    let srcY = h - 1 - y
    for x in 0 ..< w:
      flippedImg.rgba[y * w + x] = cleanImg.rgba[srcY * w + x]
      flippedImg.depthM[y * w + x] = cleanImg.depthM[srcY * w + x]
      flippedImg.labels[y * w + x] = cleanImg.labels[srcY * w + x]
  let flipIssues = api.inspect(snap, flippedImg)
  recordIssues(flipIssues)
  doAssert flipIssues.len >= 1, "Expected VIEW001 on vertical flip"
  var foundFlip = false
  for iss in flipIssues:
    if iss.code == "VIEW001" and "flip" in iss.message.toLowerAscii():
      foundFlip = true
  doAssert foundFlip, "Expected VIEW001 vertical flip witness, got: " & $flipIssues
  echo "[PASS] Test 2a: Vertical flip detected -> VIEW001"

  # 2b. Clipped cargo violating 2-pixel border margin
  var clippedSnap = snap
  # Move cargo near left edge so it clips within < 2px of border
  clippedSnap.instances[0].toWorld = mkTranslation(-3.75'f32, 0.3'f32, 2.2'f32)
  let clippedImg = synthRender(clippedSnap, 640, 360)
  let clipStats = api.computeImageStats(clippedSnap, clippedImg)
  doAssert clipStats.instances[0].visible and clipStats.instances[0].minMarginPx < 2,
    fmt"Fixture must clip cargo within 2px, got margin={clipStats.instances[0].minMarginPx}"
  let clipIssues = api.inspect(clippedSnap, clippedImg)
  recordIssues(clipIssues)
  var foundClip = false
  for iss in clipIssues:
    if iss.code == "VIEW001" and string(iss.subject) == "cargo" and "margin" in iss.message.toLowerAscii():
      foundClip = true
  doAssert foundClip, "Expected VIEW001 border margin violation for cargo, got: " & $clipIssues
  echo fmt"[PASS] Test 2b: Clipped cargo (margin={clipStats.instances[0].minMarginPx}px < 2px) detected -> VIEW001"

  # 2c. Off-camera / missing cargo (0% coverage)
  var offcamSnap = snap
  offcamSnap.instances[0].toWorld = mkTranslation(-50.0'f32, 0.3'f32, 0.0'f32)
  let offcamImg = synthRender(offcamSnap, 640, 360)
  let offcamIssues = api.inspect(offcamSnap, offcamImg)
  recordIssues(offcamIssues)
  var foundOffcam = false
  for iss in offcamIssues:
    if iss.code == "VIEW001" and string(iss.subject) == "cargo" and "not visible" in iss.message.toLowerAscii():
      foundOffcam = true
  doAssert foundOffcam, "Expected VIEW001 off-camera cargo, got: " & $offcamIssues
  echo "[PASS] Test 2c: Off-camera cargo detected -> VIEW001"

  # 2d. Under-coverage cargo (< 0.05% of image)
  var tinyImg = cleanImg
  var kept = 0
  for p in 0 ..< tinyImg.labels.len:
    if tinyImg.labels[p] == 1'u32:
      if kept < 40: # 40 / 230400 = 0.017% < 0.05%
        inc kept
      else:
        tinyImg.labels[p] = 0'u32
        tinyImg.depthM[p] = 0.0'f32
        tinyImg.rgba[p] = [0.025'f32, 0.035'f32, 0.055'f32, 1.0'f32]
  let tinyIssues = api.inspect(snap, tinyImg)
  recordIssues(tinyIssues)
  var foundTiny = false
  for iss in tinyIssues:
    if iss.code == "VIEW001" and string(iss.subject) == "cargo" and "coverage" in iss.message.toLowerAscii():
      foundTiny = true
  doAssert foundTiny, "Expected VIEW001 low coverage for cargo, got: " & $tinyIssues
  echo "[PASS] Test 2d: Under-coverage cargo (<0.05%) detected -> VIEW001"

  # 2e. NaN depth corruption (+ Inf RGBA corruption)
  var nanDepthImg = cleanImg
  nanDepthImg.depthM[100 * 640 + 200] = NaN.float32
  let nanIssues = api.inspect(snap, nanDepthImg)
  recordIssues(nanIssues)
  var foundNan = false
  for iss in nanIssues:
    if iss.code == "NUM001" and "(200,100)" in iss.message and "depth" in iss.message.toLowerAscii():
      foundNan = true
  doAssert foundNan, "Expected NUM001 with pixel (200,100) witness for NaN depth, got: " & $nanIssues

  var infColorImg = cleanImg
  infColorImg.rgba[50 * 640 + 75][1] = Inf.float32
  let infIssues = api.inspect(snap, infColorImg)
  recordIssues(infIssues)
  var foundInf = false
  for iss in infIssues:
    if iss.code == "NUM001" and "(75,50)" in iss.message and "RGBA" in iss.message:
      foundInf = true
  doAssert foundInf, "Expected NUM001 with pixel (75,50) witness for Inf RGBA, got: " & $infIssues
  echo "[PASS] Test 2e: NaN depth & Inf RGBA detected -> NUM001 with pixel witness"

  # 2f. Out-of-range label ID corruption
  var badLabelImg = cleanImg
  badLabelImg.labels[120 * 640 + 310] = 99'u32
  let badLabelIssues = api.inspect(snap, badLabelImg)
  recordIssues(badLabelIssues)
  var foundBadLabel = false
  for iss in badLabelIssues:
    if iss.code == "VIEW001" and "99" in iss.message and "(310,120)" in iss.message:
      foundBadLabel = true
  doAssert foundBadLabel, "Expected VIEW001 with out-of-range label 99 witness, got: " & $badLabelIssues
  echo "[PASS] Test 2f: Out-of-range label ID (99) detected -> VIEW001"

  # 2g. Background with nonzero depth & foreground with zero depth & buffer mismatch
  var bgDepthImg = cleanImg
  bgDepthImg.labels[0] = 0'u32
  bgDepthImg.depthM[0] = 3.5'f32
  let bgDepthIssues = api.inspect(snap, bgDepthImg)
  recordIssues(bgDepthIssues)
  doAssert bgDepthIssues.len >= 1 and bgDepthIssues[0].code == "VIEW001"

  var fgDepthImg = cleanImg
  for p in 0 ..< fgDepthImg.labels.len:
    if fgDepthImg.labels[p] == 1'u32:
      fgDepthImg.depthM[p] = 0.0'f32
      break
  let fgDepthIssues = api.inspect(snap, fgDepthImg)
  recordIssues(fgDepthIssues)
  doAssert fgDepthIssues.len >= 1 and fgDepthIssues[0].code == "VIEW001"

  var badBufImg = cleanImg
  badBufImg.depthM.setLen(10)
  let badBufIssues = api.inspect(snap, badBufImg)
  recordIssues(badBufIssues)
  doAssert badBufIssues.len == 1 and badBufIssues[0].code == "VIEW001"

  # 2h. Swapped label IDs (swap cargo=1 and head=3)
  var swappedImg = cleanImg
  for p in 0 ..< swappedImg.labels.len:
    if swappedImg.labels[p] == 1'u32: swappedImg.labels[p] = 3'u32
    elif swappedImg.labels[p] == 3'u32: swappedImg.labels[p] = 1'u32
  let swappedIssues = api.inspect(snap, swappedImg)
  recordIssues(swappedIssues)
  doAssert swappedIssues.len >= 1 and swappedIssues[0].code == "VIEW001"
  echo "[PASS] Test 2g/h: Depth/label consistency, buffer mismatch & swapped labels -> VIEW001"

# ---------------------------------------------------------------------------
# TEST 3: Edit B (TIME003 exact match against contracts/issue.json & priority)
#         + General OrderRule assertions + secondary transferAssertions
# ---------------------------------------------------------------------------
block testEditBAndOrderings:
  # Edit B: contact=42, locked=48, lift pinned to start+44.
  # Deliberately also break bindOffset to verify TIME003 takes strict priority
  # and suppresses secondary BIND001 symptoms!
  let planEditB = buildTransferPlan(
    contactFrame = 42,
    pinLiftToStartFrame = 44,
    bindOffset = [0.0'f32, -0.99'f32, 0.0'f32] # deliberate secondary fault
  )
  let editBIssues = api.transferAssertions(planEditB)
  recordIssues(editBIssues)
  doAssert editBIssues.len == 1, fmt"Expected exactly 1 prioritized TIME003 issue, got {editBIssues.len}: {editBIssues}"

  let iss = editBIssues[0]
  doAssert iss.severity == Severity.error
  doAssert iss.stage == "plan"
  doAssert iss.code == "TIME003"
  doAssert string(iss.subject) == "lift"
  doAssert int64(iss.tick) == 70400'i64
  doAssert iss.source.path == "transfer.json"
  doAssert iss.source.line == 11'i32
  doAssert iss.source.column == 6'i32
  doAssert iss.message == "Lift starts at frame 44, four frames before lock at 48."
  doAssert iss.hint == "Set lift.after to locked and lift.delta to 2 frames."

  # Direct JSON equality check against contracts/issue.json!
  let expectedJson = parseJson(readFile("contracts/issue.json"))
  let actualJson = parseJson(encodeIssueForSchemaTest(iss))
  doAssert actualJson == expectedJson,
    fmt"Edit B issue mismatch vs contracts/issue.json!\nExpected: {expectedJson}\nActual:   {actualJson}"
  echo "[PASS] Test 3a: Edit B TIME003 matches contracts/issue.json verbatim & suppresses secondary BIND001"

  # Repair Edit B -> lift = locked + 2 (frame 50) with valid offset
  let planRepaired = buildTransferPlan(contactFrame = 42)
  let repairIssues = api.transferAssertions(planRepaired)
  doAssert repairIssues.len == 0, "Expected 0 issues after Edit B repair, got: " & $repairIssues
  echo "[PASS] Test 3b: Repaired Edit B passes transferAssertions cleanly"

  # Secondary plan checks trigger when ordering is valid
  let badOffsetPlan = buildTransferPlan(contactFrame = 36, bindOffset = [0.0'f32, -0.5'f32, 0.0'f32])
  let badOffsetIssues = api.transferAssertions(badOffsetPlan)
  recordIssues(badOffsetIssues)
  doAssert badOffsetIssues.len == 1 and badOffsetIssues[0].code == "BIND001"

  let badFloorPlan = buildTransferPlan(contactFrame = 36, cargoHomeY = 0.25'f32)
  let badFloorIssues = api.transferAssertions(badFloorPlan)
  recordIssues(badFloorIssues)
  doAssert badFloorIssues.len == 1 and badFloorIssues[0].code == "CONTACT001"

  # Custom general OrderRule check
  let customRules = @[
    OrderRule(earlier: Id("lift"), later: Id("locked"), minGapFrames: 0, strict: false,
              recommendedDeltaFrames: 1, earlierLabel: "lift", laterLabel: "Lock")
  ]
  let customIssues = api.checkOrderings(buildTransferPlan(), customRules)
  recordIssues(customIssues)
  doAssert customIssues.len == 1 and customIssues[0].code == "TIME003"
  echo "[PASS] Test 3c: General checkOrderings & secondary BIND001/CONTACT001 verified"

# ---------------------------------------------------------------------------
# TEST 4: Motion & Contact Inspection (baseline 240 frames + quarter frames,
#         anchors, floor penetration, lock separation, box penetration)
# ---------------------------------------------------------------------------
block testMotionAndContacts:
  let basePlan = buildTransferPlan()
  doAssert api.transferAssertions(basePlan).len == 0

  # Sample all 240 frames + quarter-frame samples (960 samples)
  var baseFrames = newSeq[Snapshot](240)
  var quarterSamples: seq[Snapshot] = @[]
  for f in 0 ..< 240:
    let t = mkTick(f)
    baseFrames[f] = synthSample(basePlan, t)
    for q in 0..3:
      quarterSamples.add synthSample(basePlan, Tick(int64(t) + int64(q * 400)))

  let motionReport = api.inspectMotionDetailed(basePlan, quarterSamples)
  doAssert motionReport.issues.len == 0, "Expected clean baseline motion, got: " & $motionReport.issues
  doAssert motionReport.stats.sampleCount == 960
  doAssert motionReport.stats.minFloorClearanceM >= -1e-6
  doAssert motionReport.stats.maxLockGapM <= 1e-6

  let anchorIssues = api.checkBaselineAnchors(basePlan, baseFrames)
  doAssert anchorIssues.len == 0, "Expected all SPEC §6 anchors to pass, got: " & $anchorIssues
  echo "[PASS] Test 4a: Baseline 960 quarter-frame samples & all SPEC §6 anchors pass"

  # Inject floor penetration (cargo sinks 5 mm into floor at frame 10)
  var penFrames = baseFrames
  penFrames[10].instances[0].toWorld = mkTranslation(-1.0'f32, 0.295'f32, 0.0'f32)
  let penIssues = api.inspectMotion(basePlan, penFrames)
  recordIssues(penIssues)
  var foundFloorPen = false
  for iss in penIssues:
    if iss.code == "CONTACT001" and "floor" in iss.message.toLowerAscii() and "-0.005" in iss.message:
      foundFloorPen = true
  doAssert foundFloorPen, "Expected CONTACT001 floor penetration with -0.005m gap, got: " & $penIssues

  # Inject lock separation (cargo lags 8 mm below head during lock at frame 100)
  var sepFrames = baseFrames
  let origY = sepFrames[100].instances[0].toWorld.cols[3][1]
  sepFrames[100].instances[0].toWorld.cols[3][1] = origY - 0.008'f32
  let sepIssues = api.inspectMotion(basePlan, sepFrames)
  recordIssues(sepIssues)
  var foundBindErr = false
  var foundSepErr = false
  for iss in sepIssues:
    if iss.code == "BIND001" and "0.008" in iss.message: foundBindErr = true
    if iss.code == "CONTACT001" and "separation" in iss.message: foundSepErr = true
  doAssert foundBindErr and foundSepErr, "Expected BIND001 + CONTACT001 separation, got: " & $sepIssues
  echo "[PASS] Test 4b: Floor penetration & lock separation caught -> CONTACT001 / BIND001"

# ---------------------------------------------------------------------------
# TEST 5: Edit A (contact-plus-six) & Edit C (albedo-only) comparisons
# ---------------------------------------------------------------------------
block testEditsAAndC:
  let basePlan = buildTransferPlan(contactFrame = 36)
  let editAPlan = buildTransferPlan(contactFrame = 42)
  let editCPlan = buildTransferPlan(contactFrame = 36, cargoAlbedo = [0.12'f32, 0.45'f32, 0.88'f32])

  var baseFrames = newSeq[Snapshot](240)
  var editAFrames = newSeq[Snapshot](240)
  var editCFrames = newSeq[Snapshot](240)
  for f in 0 ..< 240:
    let t = mkTick(f)
    baseFrames[f] = synthSample(basePlan, t)
    editAFrames[f] = synthSample(editAPlan, t)
    editCFrames[f] = synthSample(editCPlan, t)

  # Valid Edit A passes
  let aIssues = api.compareShots(basePlan, editAPlan, baseFrames, editAFrames, "contact-plus-six")
  doAssert aIssues.len == 0, "Expected clean Edit A compare, got: " & $aIssues
  doAssert api.inspectMotion(editAPlan, editAFrames).len == 0

  # Broken Edit A: corrupt cargo position at frame 120 in revised shot
  var brokenAFrames = editAFrames
  brokenAFrames[120].instances[0].toWorld.cols[3][0] += 0.05'f32
  let brokenAIssues = api.compareShots(basePlan, editAPlan, baseFrames, brokenAFrames, "contact-plus-six")
  recordIssues(brokenAIssues)
  doAssert brokenAIssues.len >= 1 and brokenAIssues[0].code == "CONTACT001"
  echo "[PASS] Test 5a: Edit A ('contact-plus-six') pass & broken-shift rejection verified"

  # Valid Edit C passes both shot-level and pixel-level comparison
  let cIssues = api.compareShots(basePlan, editCPlan, baseFrames, editCFrames, "albedo-only")
  doAssert cIssues.len == 0, "Expected clean Edit C shot compare, got: " & $cIssues

  let baseImg = synthRender(baseFrames[114], 640, 360)
  let editCImg = synthRender(editCFrames[114], 640, 360)
  let cImgIssues = api.compareImages(baseImg, editCImg, baseFrames[114], editCFrames[114], "albedo-only")
  doAssert cImgIssues.len == 0, "Expected clean Edit C image compare, got: " & $cImgIssues

  # Broken Edit C: change a non-cargo pixel color -> caught with VIEW001
  var brokenCImg = editCImg
  brokenCImg.rgba[0][0] += 0.1'f32
  let brokenCImgIssues = api.compareImages(baseImg, brokenCImg, baseFrames[114], editCFrames[114], "albedo-only")
  recordIssues(brokenCImgIssues)
  doAssert brokenCImgIssues.len >= 1 and brokenCImgIssues[0].code == "VIEW001"

  # Identical comparison (e.g. Repaired Edit B == Edit A)
  let idIssues = api.compareShots(editAPlan, editAPlan, editAFrames, editAFrames, "identical")
  doAssert idIssues.len == 0

  # Unsupported mode -> CAP001
  let badModeIssues = api.compareShots(basePlan, editAPlan, baseFrames, editAFrames, "unknown-mode")
  recordIssues(badModeIssues)
  doAssert badModeIssues.len == 1 and badModeIssues[0].code == "CAP001"
  echo "[PASS] Test 5b: Edit C ('albedo-only') shot & image compare, identical & CAP001 verified"

# ---------------------------------------------------------------------------
# TEST 6: Validate EVERY emitted diagnostic against contracts/diagnostic.schema.json
# ---------------------------------------------------------------------------
block testSchemaValidation:
  doAssert allEmittedIssues.len >= 10, fmt"Expected >= 10 emitted negative issues, got {allEmittedIssues.len}"
  let jsonlPath = "/tmp/inspection_test_issues.jsonl"
  var lines: seq[string] = @[]
  for iss in allEmittedIssues:
    lines.add encodeIssueForSchemaTest(iss)
  writeFile(jsonlPath, lines.join("\n") & "\n")

  let pyScript = """
import json, sys, jsonschema
schema = json.load(open("contracts/diagnostic.schema.json", "r", encoding="utf-8"))
validator = jsonschema.Draft202012Validator(schema)
count = 0
with open("/tmp/inspection_test_issues.jsonl", "r", encoding="utf-8") as f:
    for lineno, line in enumerate(f, 1):
        line = line.strip()
        if not line: continue
        obj = json.loads(line)
        errs = list(validator.iter_errors(obj))
        if errs:
            print(f"Schema failure on line {lineno}: {errs[0].message}", file=sys.stderr)
            sys.exit(1)
        count += 1
print(f"Validated {count} diagnostics against contracts/diagnostic.schema.json")
"""
  let (output, exitCode) = execCmdEx("python3 -c " & quoteShell(pyScript))
  doAssert exitCode == 0, "jsonschema validation failed: " & output
  echo "[PASS] Test 6: " & output.strip()

echo "ALL INSPECTION TESTS PASSED (" & $allEmittedIssues.len & " negative diagnostics schema-validated)."
