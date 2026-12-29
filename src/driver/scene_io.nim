## Shared scene read/resolve, plan.json, and frame-bundle serialization/loading helpers (Ticket I).
## Pure core Nim (zero GL/EGL dependencies).

import std/[algorithm, json, math, os, strutils]
import ../../contracts/v1
import ../reader/api as readerApi
import ../planner/api as plannerApi
import ../output/api as outputApi
import ../media/api as mediaApi
import ../inspection/api as inspectionApi
import ./[digest, protocol, rundir]

type
  LoadedFrame* = object
    frameIndex*: int64
    snapshot*: Snapshot
    image*: Image
    hasImage*: bool

proc vec3ToJson*(v: Vec3): JsonNode =
  %[%float64(v[0]), %float64(v[1]), %float64(v[2])]

proc vec4ToJson*(v: Vec4): JsonNode =
  %[%float64(v[0]), %float64(v[1]), %float64(v[2]), %float64(v[3])]

proc cameraToJson*(cam: Camera): JsonNode =
  %*{
    "eye": vec3ToJson(Vec3(cam.eye)),
    "target": vec3ToJson(Vec3(cam.target)),
    "up": vec3ToJson(Vec3(cam.up)),
    "vfovRad": float64(cam.vfovRad),
    "nearM": float64(cam.nearM),
    "farM": float64(cam.farM)
  }

proc planToJson*(plan: Plan): JsonNode =
  var cuesArr = newJArray()
  for c in plan.cues:
    cuesArr.add(%*{"id": string(c.id), "tick": int64(c.tick)})
  var boxesArr = newJArray()
  for idx, b in plan.shot.boxes:
    boxesArr.add(%*{
      "label": idx + 1,
      "id": string(b.id),
      "home": vec3ToJson(Vec3(b.home)),
      "extent": vec3ToJson(b.extent),
      "albedo": vec3ToJson(b.albedo)
    })
  var tracksArr = newJArray()
  for t in plan.shot.tracks:
    tracksArr.add(%*{
      "target": string(t.target),
      "first": string(t.first),
      "last": string(t.last),
      "a": vec3ToJson(Vec3(t.a)),
      "b": vec3ToJson(Vec3(t.b))
    })
  var bindingsArr = newJArray()
  for bd in plan.shot.bindings:
    bindingsArr.add(%*{
      "parent": string(bd.parent),
      "child": string(bd.child),
      "first": string(bd.first),
      "last": string(bd.last),
      "offset": vec3ToJson(Vec3(bd.offset))
    })
  %*{
    "version": ProtocolVersion,
    "id": string(plan.shot.id),
    "rate": [plan.shot.rate.num, plan.shot.rate.den],
    "frames": plan.shot.frames,
    "camera": cameraToJson(plan.shot.camera),
    "boxes": boxesArr,
    "cues": cuesArr,
    "tracks": tracksArr,
    "bindings": bindingsArr
  }

proc snapshotToJson*(snap: Snapshot, frameNum: int64): JsonNode =
  var labelsArr = newJArray()
  labelsArr.add(%*{"label": 0, "id": ""})
  var posesArr = newJArray()
  for idx, inst in snap.instances:
    labelsArr.add(%*{"label": idx + 1, "id": string(inst.id)})
    let center: Vec3 = [inst.toWorld.cols[3][0], inst.toWorld.cols[3][1], inst.toWorld.cols[3][2]]
    var colsArr = newJArray()
    for c in 0 .. 3:
      colsArr.add(vec4ToJson(inst.toWorld.cols[c]))
    posesArr.add(%*{
      "label": idx + 1,
      "id": string(inst.id),
      "center": vec3ToJson(center),
      "extent": vec3ToJson(inst.extent),
      "albedo": vec3ToJson(inst.albedo),
      "toWorldCols": colsArr
    })
  %*{
    "version": ProtocolVersion,
    "tick": int64(snap.tick),
    "frame": frameNum,
    "camera": cameraToJson(snap.camera),
    "labels": labelsArr,
    "poses": posesArr
  }

proc frameFileStem*(n: int64): string =
  align($max(0'i64, n), 6, '0')

proc toPlanSpans*(s: readerApi.ShotSpans): plannerApi.PlanSpans =
  plannerApi.PlanSpans(
    shot: s.root,
    rate: s.rate,
    camera: s.camera,
    boxes: s.boxes,
    tracks: s.tracks,
    bindings: s.bindings
  )

proc readAndResolveScene*(
    scenePath, profile: string,
    timer: var StageTimer
): tuple[ok: bool, plan: Plan, issues: seq[Issue], inputDigest: string] =
  let tRead = startClock()
  if not fileExists(scenePath):
    timer.recordStage("read", tRead)
    return (false, Plan(), @[makeIssue(
      code = "READ001",
      stage = "read",
      message = "Scene input file does not exist: '" & scenePath & "'.",
      hint = "Provide a valid path to a version-1 JSON scene file."
    )], "")

  var text: string
  try:
    text = readFile(scenePath)
  except IOError as e:
    timer.recordStage("read", tRead)
    return (false, Plan(), @[makeIssue(
      code = "IO001",
      stage = "read",
      message = "Failed to read scene file '" & scenePath & "': " & e.msg,
      hint = "Verify file permissions and path."
    )], "")

  let inputDigest = sha256Hex(text)
  let readRep = readerApi.readShotWithSpans(text, scenePath)
  timer.recordStage("read", tRead)
  if protocol.hasErrors(readRep.issues):
    return (false, Plan(), readRep.issues, inputDigest)

  let tPlan = startClock()
  let planRep = plannerApi.resolveWithSpans(readRep.value.shot, toPlanSpans(readRep.value.spans))
  timer.recordStage("plan", tPlan)
  var issues = readRep.issues & planRep.issues

  # SPEC §2.2 & SWARM.md Q: on `--profile transfer`, prioritize TIME003 ordering
  # violations ahead of secondary BIND001 continuity symptoms caused by premature motion (Edit B).
  if protocol.hasErrors(issues):
    if profile == "transfer":
      var onlySecondaryBindOrTrack = true
      for iss in planRep.issues:
        if iss.severity == Severity.error and iss.code notin ["BIND001", "TRACK001"]:
          onlySecondaryBindOrTrack = false
          break
      if onlySecondaryBindOrTrack and planRep.issues.len > 0:
        var cueShot = readRep.value.shot
        cueShot.bindings = @[]
        cueShot.tracks = @[]
        let cuePlanRep = plannerApi.resolve(cueShot)
        if not protocol.hasErrors(cuePlanRep.issues):
          let tProf = startClock()
          let orderIssues = inspectionApi.checkOrderings(cuePlanRep.value, inspectionApi.transferOrderRules())
          timer.recordStage("profile_assertions", tProf)
          if protocol.hasErrors(orderIssues):
            return (false, Plan(), readRep.issues & orderIssues, inputDigest)
    return (false, Plan(), issues, inputDigest)

  if profile.len > 0:
    let tProf = startClock()
    if profile == "transfer":
      let profIssues = inspectionApi.transferAssertions(planRep.value)
      timer.recordStage("profile_assertions", tProf)
      issues.add(profIssues)
      if protocol.hasErrors(issues):
        return (false, planRep.value, issues, inputDigest)
    else:
      timer.recordStage("profile_assertions", tProf)
      issues.add(makeIssue(
        code = "CAP001",
        stage = "plan",
        message = "Unsupported profile '" & profile & "'.",
        hint = "Supported profiles: transfer."
      ))
      return (false, planRep.value, issues, inputDigest)

  (true, planRep.value, issues, inputDigest)

# ---------------------------------------------------------------------------
# Loading plan.json and frame bundles back from a run directory
# ---------------------------------------------------------------------------

proc jsonToVec3(n: JsonNode): Vec3 =
  [float32(n[0].getFloat()), float32(n[1].getFloat()), float32(n[2].getFloat())]

proc jsonToVec4(n: JsonNode): Vec4 =
  [float32(n[0].getFloat()), float32(n[1].getFloat()), float32(n[2].getFloat()), float32(n[3].getFloat())]

proc jsonToCamera(n: JsonNode): Camera =
  Camera(
    eye: Point[World](jsonToVec3(n["eye"])),
    target: Point[World](jsonToVec3(n["target"])),
    up: Direction[World](jsonToVec3(n["up"])),
    vfovRad: float32(n["vfovRad"].getFloat()),
    nearM: float32(n["nearM"].getFloat()),
    farM: float32(n["farM"].getFloat())
  )

proc srgbByteToLinear*(b: uint8): float32 {.inline.} =
  ## Deterministic inverse sRGB transfer for reconstructing linear RGB from P6 PPM bytes.
  let c = float64(b) / 255.0
  let lin =
    if c <= 0.04045: c / 12.92
    else: pow((c + 0.055) / 1.055, 2.4)
  float32(lin)

proc loadRunPlan*(runDir: string): Report[Plan] =
  let planPath = runDir / "plan.json"
  if not fileExists(planPath):
    return Report[Plan](issues: @[makeIssue(
      "IO001", "inspect",
      "Missing plan.json in run directory '" & runDir & "'.",
      "Pass a run directory created by 'anim render' or 'anim plan'."
    )])
  try:
    let root = parseJson(readFile(planPath))
    let rateNode = root["rate"]
    let rate = Rate(num: int32(rateNode[0].getInt()), den: int32(rateNode[1].getInt()))
    let frames = int32(root["frames"].getInt())
    let cam = jsonToCamera(root["camera"])

    var boxes: seq[Box] = @[]
    for b in root["boxes"]:
      boxes.add(Box(
        id: Id(b["id"].getStr()),
        home: Point[World](jsonToVec3(b["home"])),
        extent: jsonToVec3(b["extent"]),
        albedo: jsonToVec3(b["albedo"])
      ))

    var cues: seq[Cue] = @[]
    var events: seq[Event] = @[]
    for c in root["cues"]:
      let cid = Id(c["id"].getStr())
      let ctick = Tick(c["tick"].getBiggestInt())
      cues.add(Cue(id: cid, tick: ctick))
      events.add(Event(id: cid, after: Id(""), delta: ctick, source: Span(path: planPath, line: 0, column: 0)))

    var tracks: seq[Segment] = @[]
    for t in root["tracks"]:
      tracks.add(Segment(
        target: Id(t["target"].getStr()),
        first: Id(t["first"].getStr()),
        last: Id(t["last"].getStr()),
        a: Point[World](jsonToVec3(t["a"])),
        b: Point[World](jsonToVec3(t["b"]))
      ))

    var bindings: seq[Attachment] = @[]
    for bd in root["bindings"]:
      bindings.add(Attachment(
        parent: Id(bd["parent"].getStr()),
        child: Id(bd["child"].getStr()),
        first: Id(bd["first"].getStr()),
        last: Id(bd["last"].getStr()),
        offset: Direction[Local](jsonToVec3(bd["offset"]))
      ))

    let shot = Shot(
      id: Id(root["id"].getStr()),
      rate: rate,
      frames: frames,
      camera: cam,
      boxes: boxes,
      events: events,
      tracks: tracks,
      bindings: bindings
    )
    Report[Plan](value: Plan(shot: shot, cues: cues), issues: @[])
  except CatchableError as e:
    Report[Plan](issues: @[makeIssue(
      "READ001", "inspect",
      "Failed parsing plan.json in '" & runDir & "': " & e.msg,
      "Ensure plan.json was emitted cleanly and not corrupted."
    )])

proc loadRunFrames*(runDir: string, requireImages: bool = true): Report[seq[LoadedFrame]] =
  let framesDir = runDir / "frames"
  if not dirExists(framesDir):
    return Report[seq[LoadedFrame]](issues: @[makeIssue(
      "IO001", "inspect",
      "Missing frames/ directory in run directory '" & runDir & "'.",
      "Run 'anim render' before inspecting or comparing rendered runs."
    )])

  var jsonFiles: seq[string] = @[]
  for kind, path in walkDir(framesDir):
    if kind == pcFile and path.endsWith(".json"):
      jsonFiles.add(path)
  jsonFiles.sort()

  if jsonFiles.len == 0:
    return Report[seq[LoadedFrame]](issues: @[makeIssue(
      "IO001", "inspect",
      "No frame sidecar JSON files found in '" & framesDir & "'.",
      "Render at least one frame before running inspect or compare."
    )])

  var loaded = newSeqOfCap[LoadedFrame](jsonFiles.len)
  var issues: seq[Issue] = @[]

  for jf in jsonFiles:
    let stem = jf[0 ..< jf.len - 5]
    let baseName = extractFilename(stem)
    var frameIdx = -1'i64
    try:
      frameIdx = parseBiggestInt(baseName)
    except ValueError:
      frameIdx = int64(loaded.len)

    try:
      let root = parseJson(readFile(jf))
      let tick = Tick(root["tick"].getBiggestInt())
      let cam = jsonToCamera(root["camera"])
      var instances: seq[Instance] = @[]
      for p in root["poses"]:
        let colsNode = p["toWorldCols"]
        var cols: array[4, Vec4]
        for c in 0 .. 3:
          cols[c] = jsonToVec4(colsNode[c])
        instances.add(Instance(
          id: Id(p["id"].getStr()),
          toWorld: Affine[Local, World](cols: cols),
          extent: jsonToVec3(p["extent"]),
          albedo: jsonToVec3(p["albedo"])
        ))
      let snap = Snapshot(tick: tick, camera: cam, instances: instances)

      var lf = LoadedFrame(frameIndex: frameIdx, snapshot: snap, hasImage: false)
      let ppmPath = stem & ".ppm"
      let pngPath = stem & ".png"
      let idsPath = stem & ".ids"
      let idsRlePath = stem & ".ids.rle"
      let depthPath = stem & ".depth"
      let depthZPath = stem & ".depth.z"

      let hasColor = fileExists(ppmPath) or fileExists(pngPath)
      let hasIds = fileExists(idsPath) or fileExists(idsRlePath)
      let hasDepth = fileExists(depthPath) or fileExists(depthZPath)

      if requireImages or (hasColor and hasIds and hasDepth):
        if not root.hasKey("size"):
          issues.add(makeIssue("IO001", "inspect", "Frame sidecar '" & jf & "' lacks size metadata.", "Re-render frame bundle with 'anim render'.", tick = int64(tick)))
          continue
        let w = int32(root["size"]["width"].getInt())
        let h = int32(root["size"]["height"].getInt())

        var imgW, imgH: int32
        var imgCh = 3'i32
        var colorBytes: seq[uint8] = @[]
        if fileExists(ppmPath):
          let ppmRep = outputApi.readPpmP6(ppmPath)
          if ppmRep.issues.len > 0:
            issues.add(ppmRep.issues)
            continue
          imgW = ppmRep.value.width
          imgH = ppmRep.value.height
          colorBytes = ppmRep.value.rgb
        elif fileExists(pngPath):
          let rawStr = readFile(pngPath)
          var rawBytes = newSeq[byte](rawStr.len)
          for bi in 0 ..< rawStr.len:
            rawBytes[bi] = byte(rawStr[bi])
          let pngRep = mediaApi.decodePngBytes(rawBytes)
          if pngRep.issues.len > 0:
            issues.add(pngRep.issues)
            continue
          imgW = pngRep.value.width
          imgH = pngRep.value.height
          imgCh = pngRep.value.channels
          colorBytes = pngRep.value.pixels
        else:
          issues.add(makeIssue("IO001", "inspect", "Missing color image (.ppm or .png) for frame '" & stem & "'.", "Re-render frame bundle cleanly.", tick = int64(tick)))
          continue

        var labelsPlane: seq[uint32] = @[]
        if fileExists(idsPath):
          let idsRep = outputApi.readIds(idsPath, w, h)
          if idsRep.issues.len > 0:
            issues.add(idsRep.issues)
            continue
          labelsPlane = idsRep.value
        elif fileExists(idsRlePath):
          let idsRep = mediaApi.loadIdsRle(idsRlePath)
          if idsRep.issues.len > 0:
            issues.add(idsRep.issues)
            continue
          if idsRep.value.width != w or idsRep.value.height != h:
            issues.add(makeIssue("VIEW001", "inspect", "RLE label dimensions disagree with sidecar size in '" & idsRlePath & "'.", "Re-render frame bundle.", tick = int64(tick)))
            continue
          labelsPlane = idsRep.value.labels
        else:
          issues.add(makeIssue("IO001", "inspect", "Missing label plane (.ids or .ids.rle) for frame '" & stem & "'.", "Re-render frame bundle.", tick = int64(tick)))
          continue

        var depthPlane: seq[float32] = @[]
        if fileExists(depthPath):
          let depthRep = outputApi.readDepth(depthPath, w, h)
          if depthRep.issues.len > 0:
            issues.add(depthRep.issues)
            continue
          depthPlane = depthRep.value
        elif fileExists(depthZPath):
          let depthRep = mediaApi.loadDepthZlib(depthZPath)
          if depthRep.issues.len > 0:
            issues.add(depthRep.issues)
            continue
          if depthRep.value.width != w or depthRep.value.height != h:
            issues.add(makeIssue("VIEW001", "inspect", "Compressed depth dimensions disagree with sidecar size in '" & depthZPath & "'.", "Re-render frame bundle.", tick = int64(tick)))
            continue
          depthPlane = depthRep.value.depthM
        else:
          issues.add(makeIssue("IO001", "inspect", "Missing depth plane (.depth or .depth.z) for frame '" & stem & "'.", "Re-render frame bundle.", tick = int64(tick)))
          continue

        if imgW != w or imgH != h:
          issues.add(makeIssue(
            "VIEW001", "inspect",
            "Image dimensions " & $imgW & "x" & $imgH &
              " disagree with sidecar size " & $w & "x" & $h & " for '" & stem & "'.",
            "Re-render frame bundle cleanly.",
            tick = int64(tick)
          ))
          continue

        let nPix = int(int64(w) * int64(h))
        var rgba = newSeq[Vec4](nPix)
        let stride = int(imgCh)
        for i in 0 ..< nPix:
          let off = i * stride
          rgba[i] = [
            srgbByteToLinear(colorBytes[off]),
            srgbByteToLinear(colorBytes[off + 1]),
            srgbByteToLinear(colorBytes[off + 2]),
            1.0'f32
          ]
        lf.image = Image(width: w, height: h, rgba: rgba, depthM: depthPlane, labels: labelsPlane)
        lf.hasImage = true

      loaded.add(lf)
    except CatchableError as e:
      issues.add(makeIssue(
        "READ001", "inspect",
        "Failed loading frame sidecar '" & jf & "': " & e.msg,
        "Verify frame sidecar JSON integrity."
      ))

  if protocol.hasErrors(issues):
    return Report[seq[LoadedFrame]](value: @[], issues: issues)
  Report[seq[LoadedFrame]](value: loaded, issues: issues)

proc latencyStatsJson*(samplesMs: seq[float64]): JsonNode =
  if samplesMs.len == 0:
    return %*{"count": 0, "firstMs": 0.0, "p50Ms": 0.0, "p95Ms": 0.0, "maxMs": 0.0, "totalMs": 0.0}
  let firstMs = samplesMs[0]
  var total = 0.0
  for v in samplesMs: total += v
  var s = samplesMs
  s.sort()
  let p50 = s[min(s.high, int(floor(0.50 * float64(s.len))))]
  let p95 = s[min(s.high, int(floor(0.95 * float64(s.len))))]
  %*{
    "count": samplesMs.len,
    "firstMs": firstMs,
    "p50Ms": p50,
    "p95Ms": p95,
    "maxMs": s[^1],
    "totalMs": total
  }
