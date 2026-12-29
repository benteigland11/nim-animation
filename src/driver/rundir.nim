## Run-directory lifecycle, conflict policy, stage timings, and manifest/evidence writing.
## Conforms to SPEC §12.1.

import std/[json, monotimes, os, times]
import ../../contracts/v1
import ../output/api as outputApi
import ./protocol

type
  StageTiming* = object
    name*: string
    elapsedMs*: float64

  StageTimer* = object
    timings*: seq[StageTiming]

  RunManifest* = object
    command*: string
    status*: string
    partial*: bool
    requestedBackend*: string
    actualBackend*: string
    profile*: string
    coordinateConvention*: string
    buildMode*: string
    buildProfile*: string
    nimVersion*: string
    hostOs*: string
    hostCpu*: string
    inputs*: JsonNode
    options*: JsonNode
    device*: JsonNode
    digests*: JsonNode
    artifacts*: seq[string]

proc startClock*(): MonoTime =
  getMonoTime()

proc recordStage*(timer: var StageTimer, name: string, startedAt: MonoTime) =
  let elapsedNs = inNanoseconds(getMonoTime() - startedAt)
  let elapsedMs = float64(elapsedNs) / 1_000_000.0
  timer.timings.add(StageTiming(name: name, elapsedMs: elapsedMs))

proc dirHasEntries(dir: string): bool =
  for _ in walkDir(dir):
    return true
  false

proc prepareRunDir*(outDir: string, replace: bool): tuple[ok: bool, err: string] =
  ## Creates or validates the output run directory.
  ## Rejects a conflicting existing path unless replace=true (SPEC §12).
  if outDir.len == 0:
    return (false, "output directory path is empty")
  if fileExists(outDir):
    if not replace:
      return (false, "output path exists as a file (pass --replace to overwrite): " & outDir)
    try:
      removeFile(outDir)
    except OSError as e:
      return (false, "failed to remove conflicting file: " & e.msg)
  elif dirExists(outDir):
    if dirHasEntries(outDir):
      if not replace:
        return (false, "output directory already exists and is non-empty (pass --replace to overwrite): " & outDir)
      try:
        removeDir(outDir)
      except OSError as e:
        return (false, "failed to clear output directory: " & e.msg)
  try:
    createDir(outDir)
  except OSError as e:
    return (false, "failed to create output directory: " & e.msg)
  (true, "")

proc writeTextLf*(path, content: string, kind: string = "text"): seq[Issue] =
  let parent = parentDir(path)
  if parent.len > 0 and not dirExists(parent):
    try:
      createDir(parent)
    except OSError as e:
      return @[makeIssue(
        code = "IO001",
        stage = "export",
        message = "OS error creating parent directory for '" & path & "': " & e.msg,
        hint = "Verify output path validity and permissions."
      )]
  outputApi.writeTextFileAtomic(path, content, kind)

proc writeIssuesJsonl*(outDir: string, issues: openArray[Issue]): seq[Issue] =
  ## Always writes issues.jsonl (even when empty) with sorted records and LF line endings
  ## via Ticket O (`src/output/api.nim`).
  let sorted = outputApi.sortIssues(issues)
  outputApi.writeIssuesJsonl(sorted, outDir / "issues.jsonl")

proc writeMeasurementsJson*(
    outDir: string,
    timer: StageTimer,
    counts: IssueCounts,
    extra: JsonNode = nil
): seq[Issue] =
  var stagesNode = newJObject()
  var totalMs = 0.0
  for st in timer.timings:
    stagesNode[st.name] = %st.elapsedMs
    totalMs += st.elapsedMs
  var root = %*{
    "version": ProtocolVersion,
    "timingsMs": stagesNode,
    "totalMs": totalMs,
    "issueCounts": {
      "info": counts.info,
      "warning": counts.warning,
      "error": counts.error
    }
  }
  if extra != nil and extra.kind == JObject:
    for k, v in extra:
      root[k] = v
  writeTextLf(outDir / "measurements.json", pretty(root) & "\n")

proc writeManifestJson*(outDir: string, m: RunManifest): seq[Issue] =
  var artArr = newJArray()
  for a in m.artifacts:
    artArr.add(%a)
  let root = %*{
    "version": ProtocolVersion,
    "command": m.command,
    "status": m.status,
    "partial": m.partial,
    "requestedBackend": m.requestedBackend,
    "actualBackend": m.actualBackend,
    "profile": m.profile,
    "coordinateConvention": m.coordinateConvention,
    "versions": {
      "nim": m.nimVersion,
      "buildMode": m.buildMode,
      "buildProfile": m.buildProfile,
      "mm": "orc",
      "os": m.hostOs,
      "cpu": m.hostCpu
    },
    "inputs": if m.inputs != nil: m.inputs else: newJObject(),
    "options": if m.options != nil: m.options else: newJObject(),
    "device": if m.device != nil: m.device else: newJObject(),
    "digests": if m.digests != nil: m.digests else: newJObject(),
    "artifacts": artArr
  }
  writeTextLf(outDir / "manifest.json", pretty(root) & "\n")

proc defaultManifest*(command, status, requestedBackend, actualBackend: string, partial: bool = false): RunManifest =
  const buildModeStr = when defined(release): "release" else: "debug"
  const buildProfileStr = when defined(animWithGl): "full" else: "core"
  RunManifest(
    command: command,
    status: status,
    partial: partial,
    requestedBackend: requestedBackend,
    actualBackend: actualBackend,
    profile: "",
    coordinateConvention: "right-handed,+Y-up,camera-negZ,cols[col][row],top-left-image",
    buildMode: buildModeStr,
    buildProfile: buildProfileStr,
    nimVersion: NimVersion,
    hostOs: hostOS,
    hostCpu: hostCPU,
    inputs: newJObject(),
    options: newJObject(),
    device: newJObject(),
    digests: newJObject(),
    artifacts: @[]
  )
