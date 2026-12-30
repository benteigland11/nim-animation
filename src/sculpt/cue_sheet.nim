## Canonical Single-Source Event Bus (`sculpt/cue_sheet`).
##
## Import: `import sculpt/cue_sheet` (zero circular imports; portable JSON schema `sculpt.cues.v1`).
## Unifies timed shots, physics/VFX impacts, and frame-sampled control curves across sparks,
## camera jolt, destruction, 48 kHz audio mixers, and `./sculpt deliver` from one `cues.json`.
##
## Grammar & API:
## - Types: `CueShot(name, firstFrame, pastFrame, lensMm)`, `CueImpact(kind, source, target, tSec, frame, pos, normal, strength)`,
##   `CueSheet(title, fps, frames, shots, impacts, curves)`
## - Builders: `newCueSheet(title, fps = 24, frames = 120)`, `addShot(cs, name, firstFrame, pastFrame, lensMm = 35.0)`,
##   `addImpact(cs, kind, source, target, tSec, pos, normal = vec3(0,1,0), strength = 1.0, frame = -1)`, `setCurve(cs, name, samples)`
## - Queries: `impactsInWindow(cs, t0, t1, kind = "")` -> `seq[CueImpact]`, `curveAt(cs, name, tSec, defaultVal = 0.0)` -> `float32`
## - JSON I/O: `toJson(cs)`, `fromJson(j)`, `writeCuesJson(cs, path)`, `readCuesJson(path)`
##
## Quick example:
##   import sculpt/cue_sheet
##   var cs = newCueSheet("freight_drop", fps = 24, frames = 120)
##   cs.addShot("establishing", 0, 48, lensMm = 28.0'f32)
##   cs.addImpact("slam", "cab", "dogs", 2.0'f32, vec3(0, 0.24, 0), vec3(0, 1, 0), strength = 0.92'f32)
##   cs.setCurve("cab_speed", @[0.0'f32, 1.5'f32, 3.0'f32])
##   let hits = cs.impactsInWindow(1.5'f32, 2.5'f32)
##   let v = cs.curveAt("cab_speed", 1.0'f32 / 24.0'f32)
##   cs.writeCuesJson("build/freight_drop/cues.json")
##   let loaded = readCuesJson("build/freight_drop/cues.json")
##   doAssert loaded.impacts.len == hits.len and v > 0.0'f32

import std/[algorithm, json, math, os, tables]
import ../../contracts/v1
import ../math/api as spatial
import ../output/api as writer

export v1.Vec3, spatial.vec3

const
  CueSheetSchema* = "sculpt.cues.v1"

type
  CueShot* = object
    name*: string
    firstFrame*, pastFrame*: int
    lensMm*: float32

  CueImpact* = object
    kind*, source*, target*: string
    tSec*: float32
    frame*: int
    pos*, normal*: Vec3
    strength*: float32

  CueSheet* = object
    title*: string
    fps*, frames*: int
    shots*: seq[CueShot]
    impacts*: seq[CueImpact]
    curves*: Table[string, seq[float32]]

# ---------------------------------------------------------------------------
# Internal Validation Helpers
# ---------------------------------------------------------------------------

func isFiniteF32(v: float32): bool {.inline.} =
  classify(v) notin {fcNan, fcInf, fcNegInf}

func isFiniteV3(v: Vec3): bool {.inline.} =
  isFiniteF32(v[0]) and isFiniteF32(v[1]) and isFiniteF32(v[2])

func vec3ToJson(v: Vec3): JsonNode {.inline.} =
  %[%float64(v[0]), %float64(v[1]), %float64(v[2])]

proc jsonToVec3(node: JsonNode, fieldName: string): Vec3 =
  if node == nil or node.kind != JArray or node.len != 3:
    raise newException(ValueError, "CueSheet field `" & fieldName & "` must be a 3-element numeric array")
  for i in 0 .. 2:
    let el = node[i]
    if el.kind notin {JInt, JFloat}:
      raise newException(ValueError, "CueSheet field `" & fieldName & "` element " & $i & " must be numeric")
    let val = float32(el.getFloat())
    if not isFiniteF32(val):
      raise newException(ValueError, "CueSheet field `" & fieldName & "` contains nonfinite value")
    result[i] = val

# ---------------------------------------------------------------------------
# 1. Constructors & Mutators
# ---------------------------------------------------------------------------

proc newCueSheet*(title: string, fps = 24, frames = 120): CueSheet =
  ## Create an empty `CueSheet` event bus for `title` at `fps` over `frames` total frames.
  if fps <= 0:
    raise newException(ValueError, "newCueSheet requires fps > 0")
  if frames < 0:
    raise newException(ValueError, "newCueSheet requires frames >= 0")
  CueSheet(
    title: title,
    fps: fps,
    frames: frames,
    shots: @[],
    impacts: @[],
    curves: initTable[string, seq[float32]](),
  )

proc addShot*(cs: var CueSheet, shot: CueShot) =
  ## Append a validated half-open shot interval `[firstFrame, pastFrame)` to `cs`.
  if shot.name.len == 0:
    raise newException(ValueError, "CueShot requires a non-empty name")
  if shot.firstFrame < 0 or shot.pastFrame <= shot.firstFrame:
    raise newException(ValueError, "CueShot `" & shot.name & "` requires 0 <= firstFrame < pastFrame")
  if not isFiniteF32(shot.lensMm) or shot.lensMm <= 0.0'f32:
    raise newException(ValueError, "CueShot `" & shot.name & "` requires positive finite lensMm")
  cs.shots.add shot

proc addShot*(cs: var CueSheet, name: string, firstFrame, pastFrame: int, lensMm = 35.0'f32) =
  ## Append a half-open shot `[firstFrame, pastFrame)` with focal length `lensMm`.
  cs.addShot(CueShot(
    name: name,
    firstFrame: firstFrame,
    pastFrame: pastFrame,
    lensMm: lensMm,
  ))

proc addImpact*(cs: var CueSheet, impact: CueImpact) =
  ## Append a validated timed impact cue. If `impact.frame < 0`, derives it from `tSec * cs.fps`.
  if impact.kind.len == 0:
    raise newException(ValueError, "CueImpact requires a non-empty kind")
  if not isFiniteF32(impact.tSec) or impact.tSec < 0.0'f32:
    raise newException(ValueError, "CueImpact `" & impact.kind & "` requires finite tSec >= 0")
  if not isFiniteV3(impact.pos):
    raise newException(ValueError, "CueImpact `" & impact.kind & "` requires finite pos")
  if not isFiniteV3(impact.normal):
    raise newException(ValueError, "CueImpact `" & impact.kind & "` requires finite normal")
  if not isFiniteF32(impact.strength) or impact.strength < 0.0'f32:
    raise newException(ValueError, "CueImpact `" & impact.kind & "` requires finite strength >= 0")
  var normalized = impact
  if normalized.frame < 0:
    normalized.frame = max(0, int(round(float64(normalized.tSec) * float64(max(1, cs.fps)))))
  cs.impacts.add normalized

proc addImpact*(
    cs: var CueSheet,
    kind, source, target: string,
    tSec: float32,
    pos: Vec3,
    normal = vec3(0'f32, 1'f32, 0'f32),
    strength = 1.0'f32,
    frame = -1
) =
  ## Append a timed impact cue at `tSec` (auto-computing `frame` when `frame < 0`).
  cs.addImpact(CueImpact(
    kind: kind,
    source: source,
    target: target,
    tSec: tSec,
    frame: frame,
    pos: pos,
    normal: normal,
    strength: strength,
  ))

proc setCurve*(cs: var CueSheet, name: string, samples: openArray[float32]) =
  ## Store a named frame-rate-sampled scalar control curve (`samples[f]` at `t = f / fps`).
  if name.len == 0:
    raise newException(ValueError, "setCurve requires a non-empty curve name")
  var buf = newSeqOfCap[float32](samples.len)
  for i, v in samples:
    if not isFiniteF32(v):
      raise newException(ValueError, "setCurve `" & name & "` contains nonfinite sample at index " & $i)
    buf.add v
  cs.curves[name] = buf

# ---------------------------------------------------------------------------
# 2. Temporal Queries
# ---------------------------------------------------------------------------

proc impactsInWindow*(cs: CueSheet, t0, t1: float32, kind = ""): seq[CueImpact] =
  ## Return all impacts with `t0 <= imp.tSec <= t1` (optionally filtered by `kind`),
  ## ordered by ascending `(tSec, frame)`.
  if not isFiniteF32(t0) or not isFiniteF32(t1):
    raise newException(ValueError, "impactsInWindow requires finite t0 and t1")
  if t1 < t0:
    return @[]
  for imp in cs.impacts:
    if imp.tSec >= t0 and imp.tSec <= t1:
      if kind.len == 0 or imp.kind == kind:
        result.add imp
  result.sort(proc(a, b: CueImpact): int =
    result = cmp(a.tSec, b.tSec)
    if result == 0:
      result = cmp(a.frame, b.frame)
  )

proc curveAt*(cs: CueSheet, name: string, tSec: float32, defaultVal = 0.0'f32): float32 =
  ## Linearly sample named curve `name` at `tSec` (clamped at ends; returns `defaultVal`
  ## if the curve is absent or empty). Sample `k` lies at `t = k / cs.fps`.
  if not isFiniteF32(tSec):
    raise newException(ValueError, "curveAt requires finite tSec")
  if name notin cs.curves:
    return defaultVal
  let samples = cs.curves[name]
  if samples.len == 0:
    return defaultVal
  if samples.len == 1:
    return samples[0]
  let fps = float32(max(1, cs.fps))
  let f = clamp(tSec * fps, 0.0'f32, float32(samples.len - 1))
  let i0 = int(floor(f))
  let i1 = min(samples.len - 1, i0 + 1)
  let frac = f - float32(i0)
  samples[i0] * (1.0'f32 - frac) + samples[i1] * frac

# ---------------------------------------------------------------------------
# 3. Canonical JSON Serialization & Atomic Disk I/O
# ---------------------------------------------------------------------------

proc toJson*(cs: CueSheet): JsonNode =
  ## Serialize `cs` into deterministic `sculpt.cues.v1` JSON.
  let effFps = max(1, cs.fps)
  var shotsArr = newJArray()
  for s in cs.shots:
    shotsArr.add %*{
      "name": s.name,
      "firstFrame": s.firstFrame,
      "pastFrame": s.pastFrame,
      "lensMm": float64(s.lensMm),
    }

  var impactsArr = newJArray()
  for imp in cs.impacts:
    impactsArr.add %*{
      "kind": imp.kind,
      "source": imp.source,
      "target": imp.target,
      "tSec": float64(imp.tSec),
      "frame": imp.frame,
      "pos": vec3ToJson(imp.pos),
      "normal": vec3ToJson(imp.normal),
      "strength": float64(imp.strength),
    }

  var curveKeys = newSeqOfCap[string](cs.curves.len)
  for k in cs.curves.keys:
    curveKeys.add k
  curveKeys.sort()

  var curvesObj = newJObject()
  for k in curveKeys:
    var arr = newJArray()
    for v in cs.curves[k]:
      arr.add %float64(v)
    curvesObj[k] = arr

  %*{
    "schema": CueSheetSchema,
    "title": cs.title,
    "fps": cs.fps,
    "frames": cs.frames,
    "durationSec": float64(cs.frames) / float64(effFps),
    "shots": shotsArr,
    "impacts": impactsArr,
    "curves": curvesObj,
  }

proc fromJson*(j: JsonNode): CueSheet =
  ## Parse and validate a `CueSheet` from a `JsonNode`.
  if j == nil or j.kind != JObject:
    raise newException(ValueError, "CueSheet JSON root must be an object")
  let title = if j.hasKey("title"): j["title"].getStr() else: ""
  let fps = if j.hasKey("fps"): j["fps"].getInt() else: 24
  let frames = if j.hasKey("frames"): j["frames"].getInt() else: 0
  result = newCueSheet(title, fps = fps, frames = frames)

  if j.hasKey("shots"):
    let shotsNode = j["shots"]
    if shotsNode.kind != JArray:
      raise newException(ValueError, "CueSheet `shots` must be an array")
    for sn in shotsNode:
      if sn.kind != JObject:
        raise newException(ValueError, "CueSheet shot entry must be an object")
      result.addShot(CueShot(
        name: sn["name"].getStr(),
        firstFrame: sn["firstFrame"].getInt(),
        pastFrame: sn["pastFrame"].getInt(),
        lensMm: float32(if sn.hasKey("lensMm"): sn["lensMm"].getFloat() else: 35.0),
      ))

  if j.hasKey("impacts"):
    let impNode = j["impacts"]
    if impNode.kind != JArray:
      raise newException(ValueError, "CueSheet `impacts` must be an array")
    for item in impNode:
      if item.kind != JObject:
        raise newException(ValueError, "CueSheet impact entry must be an object")
      let frameVal = if item.hasKey("frame"): item["frame"].getInt() else: -1
      let normalVec =
        if item.hasKey("normal"): jsonToVec3(item["normal"], "normal")
        else: vec3(0'f32, 1'f32, 0'f32)
      let strengthVal =
        if item.hasKey("strength"): float32(item["strength"].getFloat())
        else: 1.0'f32
      result.addImpact(CueImpact(
        kind: item["kind"].getStr(),
        source: if item.hasKey("source"): item["source"].getStr() else: "",
        target: if item.hasKey("target"): item["target"].getStr() else: "",
        tSec: float32(item["tSec"].getFloat()),
        frame: frameVal,
        pos: jsonToVec3(item["pos"], "pos"),
        normal: normalVec,
        strength: strengthVal,
      ))

  if j.hasKey("curves"):
    let curvesNode = j["curves"]
    if curvesNode.kind != JObject:
      raise newException(ValueError, "CueSheet `curves` must be an object")
    for name, arr in curvesNode.pairs:
      if arr.kind != JArray:
        raise newException(ValueError, "CueSheet curve `" & name & "` must be an array")
      var samples = newSeqOfCap[float32](arr.len)
      for el in arr:
        if el.kind notin {JInt, JFloat}:
          raise newException(ValueError, "CueSheet curve `" & name & "` must contain numeric values")
        samples.add float32(el.getFloat())
      result.setCurve(name, samples)

proc writeCuesJson*(cs: CueSheet, path: string) =
  ## Atomically write `cs` as pretty-printed JSON (`cues.json`) to `path`.
  if path.len == 0:
    raise newException(ValueError, "writeCuesJson requires a non-empty path")
  let parent = parentDir(path)
  if parent.len > 0:
    createDir(parent)
  let issues = writer.writeTextFileAtomic(path, cs.toJson().pretty() & "\n", "cues.json")
  if issues.len > 0:
    raise newException(IOError, issues[0].message)

proc readCuesJson*(path: string): CueSheet =
  ## Read and parse a `CueSheet` from a JSON file on disk.
  if not fileExists(path):
    raise newException(IOError, "CueSheet file not found: " & path)
  fromJson(parseJson(readFile(path)))
