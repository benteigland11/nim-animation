## CLI parser and command dispatcher for SPEC §12.
## All 8 CLI commands (`doctor`, `check`, `plan`, `sample`, `render`, `inspect`, `compare`, `kernel`)
## are live. Core profile compiles with ZERO GL/EGL headers or libraries.
## Full profile (-d:animWithGl) additionally enables GL compute dispatch & std140 UBO reflection via Ticket D.

import std/[algorithm, json, math, monotimes, os, osproc, strutils, tables, times]
import ../../contracts/v1
import ../math/api as mathApi
import ../clock/api as clockApi
import ../sampler/api as samplerApi
import ../reference/api as refApi
import ../indicator/api as indicatorApi
import ../output/api as outputApi
import ../inspection/api as inspectionApi
import ../kernel/api as kernelApi
import ../emitter/api as emitterApi
import ../layout/api as layoutApi
import ../media/api as mediaApi
import ../cache/api as cacheApi
import ../eval/api as evalApi
import ../dsl/api as dslApi
import ../fields/api as fieldsApi
import ../mesh/api as meshApi
import ../gpu_preview/api as gpuPreviewApi
when defined(animWithGl):
  import ../device/api as deviceApi
import ./[digest, protocol, rundir, scene_io]

type
  FrameRange* = object
    hasValue*: bool
    startFrame*: int64
    endFrame*: int64

  ImageSize* = object
    hasValue*: bool
    width*: int32
    height*: int32

  CliInvocation* = object
    command*: string
    positionals*: seq[string]
    outDir*: string
    profile*: string
    backend*: string
    editMode*: string
    imageFormat*: string
    style*: string
    hasFrame*: bool
    frame*: int64
    hasTick*: bool
    tick*: int64
    frameRange*: FrameRange
    size*: ImageSize
    dumpFlag*: bool
    jsonFlag*: bool
    replaceFlag*: bool
    preferHwFlag*: bool
    indicatorFlag*: bool
    compactFlag*: bool
    contactSheetFlag*: bool
    sweepFlag*: bool
    benchmarkFlag*: bool
    helpFlag*: bool

  CommandResult* = object
    exitCode*: ExitCode
    stdoutLine*: string

const
  ValidCommands* = [
    "doctor", "check", "plan", "sample", "render", "inspect", "compare", "kernel",
    "cache", "eval", "api-index", "preview", "fields", "mesh"
  ]
  MaxPixels* = 16_777_216'i64

proc usageText*(): string =
  """anim - Nim animation compiler CLI (SPEC §12 + G5)

Usage:
  anim doctor [--json] [--prefer-hw] [--out <dir>] [--replace]
  anim check <scene.json> [--profile <name>] [--out <dir>] [--replace]
  anim plan <scene.json> [--profile <name>] [--out <dir>] [--replace]
  anim sample <scene.json> (--frame <n> | --tick <t>) [--profile <name>] [--out <dir>] [--replace]
  anim render <scene.json> [--frames <start:end>] [--size <WxH>] [--backend <cpu|gl|software-gl|hardware-gl>] [--indicator] [--prefer-hw] [--format <ppm|png>] [--compact] [--contact-sheet] [--profile <name>] [--out <dir>] [--replace]
  anim inspect <run_dir> [--profile <name>] [--out <dir>] [--replace]
  anim compare <base_dir> <rev_dir> --edit <contact-plus-six|albedo-only|identical> [--out <dir>] [--replace]
  anim kernel <sphere|disk> [--dump] [--backend <cpu|gl|software-gl|hardware-gl>] [--prefer-hw] [--out <dir>] [--replace]
  anim cache [--sweep] [--out <dir>] [--replace]
  anim eval [--size <WxH>] [--out <dir>] [--replace]
  anim api-index [--format <md|json|all>] [--out <dir>] [--replace]
  anim preview <scene.json> [--frames <start:end>] [--size <WxH>] [--backend <hardware-gl|software-gl|gl>] [--style <reference|studio-pbr>] [--indicator] [--format <png|ppm>] [--compact] [--contact-sheet] [--profile <name>] [--out <dir>] [--replace]
  anim fields <pulsing_disk_gpu|morphing_sculpture|deep_blend_benchmark> [--benchmark] [--backend <cpu|gl|hardware-gl|software-gl>] [--dump] [--prefer-hw] [--out <dir>] [--replace]
  anim mesh [--size <WxH>] [--out <dir>] [--replace]

Exit codes:
  0 success, 1 internal fault, 2 bad invocation/input, 3 semantic failure,
  4 unavailable capability, 5 render/numerical failure, 6 failed inspection
"""

proc parseInt64Strict(s: string, val: var int64): bool =
  if s.len == 0: return false
  try:
    val = parseBiggestInt(s)
    true
  except ValueError:
    false

proc parseFrameRange(s: string, r: var FrameRange): bool =
  let parts = s.split(':')
  if parts.len != 2: return false
  var a, b: int64
  if not parseInt64Strict(parts[0], a) or not parseInt64Strict(parts[1], b):
    return false
  if a < 0 or b <= a:
    return false
  r = FrameRange(hasValue: true, startFrame: a, endFrame: b)
  true

proc parseSize(s: string, sz: var ImageSize): bool =
  let parts = s.toLowerAscii().split('x')
  if parts.len != 2: return false
  var w, h: int64
  if not parseInt64Strict(parts[0], w) or not parseInt64Strict(parts[1], h):
    return false
  if w <= 0 or h <= 0 or w > 16384 or h > 16384 or (w * h) > MaxPixels:
    return false
  sz = ImageSize(hasValue: true, width: int32(w), height: int32(h))
  true

proc parseArgs*(args: seq[string]): tuple[ok: bool, inv: CliInvocation, err: string] =
  var inv = CliInvocation()
  if args.len == 0:
    inv.helpFlag = true
    return (true, inv, "")
  if args[0] in ["-h", "--help", "help"]:
    inv.helpFlag = true
    return (true, inv, "")

  inv.command = args[0]
  if inv.command notin ValidCommands:
    return (false, inv, "unknown command: " & inv.command)

  var i = 1
  while i < args.len:
    let a = args[i]
    if a in ["-h", "--help"]:
      inv.helpFlag = true
      inc i
    elif a == "--json":
      inv.jsonFlag = true
      inc i
    elif a == "--dump":
      inv.dumpFlag = true
      inc i
    elif a == "--prefer-hw":
      inv.preferHwFlag = true
      inc i
    elif a == "--indicator":
      inv.indicatorFlag = true
      inc i
    elif a == "--compact":
      inv.compactFlag = true
      inc i
    elif a == "--contact-sheet":
      inv.contactSheetFlag = true
      inc i
    elif a == "--sweep":
      inv.sweepFlag = true
      inc i
    elif a in ["--benchmark", "--bench"]:
      inv.benchmarkFlag = true
      inc i
    elif a == "--style":
      if i + 1 >= args.len: return (false, inv, "--style requires a value (reference|studio-pbr)")
      inv.style = args[i + 1].toLowerAscii()
      if inv.style notin ["reference", "studio-pbr", "pbr"]:
        return (false, inv, "unsupported --style value (expected reference or studio-pbr): " & args[i + 1])
      i += 2
    elif a == "--format":
      if i + 1 >= args.len: return (false, inv, "--format requires a value")
      inv.imageFormat = args[i + 1].toLowerAscii()
      if inv.imageFormat notin ["ppm", "png", "md", "json", "all"]:
        return (false, inv, "unsupported --format value: " & args[i + 1])
      i += 2
    elif a in ["--replace", "--overwrite"]:
      inv.replaceFlag = true
      inc i
    elif a == "--out":
      if i + 1 >= args.len: return (false, inv, "--out requires a directory argument")
      inv.outDir = args[i + 1]
      i += 2
    elif a == "--profile":
      if i + 1 >= args.len: return (false, inv, "--profile requires a value")
      inv.profile = args[i + 1]
      i += 2
    elif a == "--backend":
      if i + 1 >= args.len: return (false, inv, "--backend requires a value (cpu|gl|software-gl|hardware-gl)")
      inv.backend = args[i + 1]
      if inv.backend notin ["cpu", "gl", "software-gl", "hardware-gl"]:
        return (false, inv, "unsupported backend value: " & inv.backend)
      i += 2
    elif a == "--edit":
      if i + 1 >= args.len: return (false, inv, "--edit requires a value")
      inv.editMode = args[i + 1]
      i += 2
    elif a == "--frame":
      if i + 1 >= args.len: return (false, inv, "--frame requires an integer")
      var v: int64
      if not parseInt64Strict(args[i + 1], v) or v < 0:
        return (false, inv, "invalid --frame value: " & args[i + 1])
      inv.hasFrame = true
      inv.frame = v
      i += 2
    elif a == "--tick":
      if i + 1 >= args.len: return (false, inv, "--tick requires an integer")
      var v: int64
      if not parseInt64Strict(args[i + 1], v) or v < 0:
        return (false, inv, "invalid --tick value: " & args[i + 1])
      inv.hasTick = true
      inv.tick = v
      i += 2
    elif a == "--frames":
      if i + 1 >= args.len: return (false, inv, "--frames requires start:end")
      if not parseFrameRange(args[i + 1], inv.frameRange):
        return (false, inv, "invalid --frames range (expected start:end with 0 <= start < end): " & args[i + 1])
      i += 2
    elif a == "--size":
      if i + 1 >= args.len: return (false, inv, "--size requires WxH")
      if not parseSize(args[i + 1], inv.size):
        return (false, inv, "invalid --size (expected WxH within pixel budget): " & args[i + 1])
      i += 2
    elif a.startsWith("-"):
      return (false, inv, "unknown option: " & a)
    else:
      inv.positionals.add(a)
      inc i

  (true, inv, "")

# ---------------------------------------------------------------------------
# Tool & Device Probing (doctor)
# ---------------------------------------------------------------------------

proc probeToolVersion(exe: string, args: seq[string]): JsonNode =
  let found = findExe(exe)
  if found.len == 0:
    return %*{"available": false, "path": "", "version": ""}
  try:
    let (outStr, code) = execCmdEx(quoteShellCommand(@[found] & args))
    let firstLine = outStr.strip().splitLines()[0]
    %*{"available": code == 0, "path": found, "version": firstLine}
  except OSError:
    %*{"available": false, "path": found, "version": ""}

proc probeDriNodes(): JsonNode =
  result = newJArray()
  if dirExists("/dev/dri"):
    for _, path in walkDir("/dev/dri"):
      let name = extractFilename(path)
      if name.startsWith("renderD") or name.startsWith("card"):
        result.add(%name)

when defined(animWithGl):
  proc deviceInfoToJson(info: deviceApi.DeviceInfo): JsonNode =
    %*{
      "mode": $info.mode,
      "available": info.available,
      "platform": info.platform,
      "vendor": info.vendor,
      "renderer": info.renderer,
      "driver": info.driver,
      "glVersion": info.glVersion,
      "glslVersion": info.glslVersion,
      "eglVersion": info.eglVersion,
      "eglVendor": info.eglVendor,
      "limits": {
        "maxWorkGroupCountX": info.limits.maxWorkGroupCountX,
        "maxWorkGroupSizeX": info.limits.maxWorkGroupSizeX,
        "maxWorkGroupInvocations": info.limits.maxWorkGroupInvocations,
        "maxShaderStorageBlockSize": info.limits.maxShaderStorageBlockSize,
        "maxUniformBlockSize": info.limits.maxUniformBlockSize,
        "uniformBufferOffsetAlignment": info.limits.uniformBufferOffsetAlignment,
        "shaderStorageBufferOffsetAlignment": info.limits.shaderStorageBufferOffsetAlignment
      },
      "errorDetail": info.errorDetail
    }

proc capabilitiesJson*(preferHw: bool = false): JsonNode =
  const buildModeStr = when defined(release): "release" else: "debug"
  const buildProfileStr = when defined(animWithGl): "full" else: "core"
  const glCompiled = defined(animWithGl)
  let glslang = probeToolVersion("glslangValidator", @["--version"])
  let py = probeToolVersion("python3", @["--version"])
  let dri = probeDriNodes()

  var glStatus = "disabled-in-core-profile"
  var glDeviceNode = newJNull()
  when defined(animWithGl):
    let devInfo = deviceApi.probeDevice(preferHardware = preferHw)
    glStatus = $devInfo.mode
    glDeviceNode = deviceInfoToJson(devInfo)

  %*{
    "compiler": {
      "nim": NimVersion,
      "mm": "orc",
      "buildMode": buildModeStr,
      "buildProfile": buildProfileStr,
      "os": hostOS,
      "cpu": hostCPU
    },
    "backends": {
      "cpu": "g1-g2-g3-g4-integrated",
      "gl": glStatus
    },
    "modules": {
      "driver": "integrated",
      "math": "integrated",
      "clock": "integrated",
      "reader": "integrated",
      "author": "integrated",
      "planner": "integrated",
      "sampler": "integrated",
      "output": "integrated",
      "inspection": "integrated",
      "reference": "integrated",
      "kernel": "integrated",
      "emitter": "integrated",
      "layout": "integrated",
      "device": if glCompiled: "integrated" else: "disabled-in-core-profile",
      "indicator": "integrated",
      "media": "integrated",
      "cache": "integrated",
      "eval": "integrated",
      "dsl": "integrated",
      "fields": "integrated",
      "mesh": "integrated",
      "gpu_preview": if glCompiled: "integrated" else: "disabled-in-core-profile"
    },
    "glDevice": glDeviceNode,
    "tools": {
      "glslangValidator": glslang,
      "python3": py
    },
    "driNodes": dri
  }

# ---------------------------------------------------------------------------
# Command Handlers: doctor, check, plan, sample
# ---------------------------------------------------------------------------

proc handleDoctor(inv: CliInvocation): CommandResult =
  var timer = StageTimer()
  let t0 = startClock()
  let preferHw = inv.preferHwFlag or (getEnv("LIBGL_ALWAYS_SOFTWARE", "") == "0")
  let caps = capabilitiesJson(preferHw)
  timer.recordStage("probe", t0)

  var issues: seq[Issue] = @[]
  var manifestPath = ""
  if inv.outDir.len > 0:
    let tPrep = startClock()
    let prep = prepareRunDir(inv.outDir, inv.replaceFlag)
    timer.recordStage("prepare_rundir", tPrep)
    if not prep.ok:
      issues.add(makeIssue("IO001", "export", prep.err, "Choose a new --out path or pass --replace."))
      logStderr("error: " & prep.err)
      return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("doctor", ecBadInput, issues, "none", ""))

    let tWrite = startClock()
    var m = defaultManifest("doctor", "ok", "none", "none", partial = false)
    m.device = caps
    m.artifacts = @["manifest.json", "issues.jsonl", "measurements.json"]
    issues.add(writeIssuesJsonl(inv.outDir, issues))
    issues.add(writeMeasurementsJson(inv.outDir, timer, countIssues(issues)))
    issues.add(writeManifestJson(inv.outDir, m))
    timer.recordStage("write_artifacts", tWrite)
    manifestPath = inv.outDir / "manifest.json"

  let code = exitCodeForIssues(issues)
  logStderr("doctor complete: nim " & NimVersion & ", profile " & caps["compiler"]["buildProfile"].getStr())
  let extra = %*{"capabilities": caps}
  CommandResult(exitCode: code, stdoutLine: $buildSummaryJson("doctor", code, issues, "none", manifestPath, extra))

proc handleCheckOrPlan(inv: CliInvocation, emitPlanFile: bool): CommandResult =
  var timer = StageTimer()
  let tArgs = startClock()
  if inv.positionals.len != 1:
    let msg = inv.command & " requires exactly 1 scene path argument"
    logStderr("bad invocation: " & msg)
    let iss = @[makeIssue("READ001", "read", msg, "Run 'anim --help' to see valid command syntax.")]
    return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson(inv.command, ecBadInput, iss, "none", ""))
  let scenePath = inv.positionals[0]
  timer.recordStage("validate_args", tArgs)

  var manifestPath = ""
  if inv.outDir.len > 0:
    let tPrep = startClock()
    let prep = prepareRunDir(inv.outDir, inv.replaceFlag)
    timer.recordStage("prepare_rundir", tPrep)
    if not prep.ok:
      logStderr("output conflict: " & prep.err)
      let iss = @[makeIssue("IO001", "export", prep.err, "Use a fresh --out directory or pass --replace.")]
      return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson(inv.command, ecBadInput, iss, "none", ""))

  let res = readAndResolveScene(scenePath, inv.profile, timer)
  var issues = res.issues
  var code = exitCodeForIssues(issues)
  var extra = newJObject()
  if res.ok:
    extra["shot"] = %*{
      "id": string(res.plan.shot.id),
      "rate": [res.plan.shot.rate.num, res.plan.shot.rate.den],
      "frames": res.plan.shot.frames,
      "boxes": res.plan.shot.boxes.len,
      "cues": res.plan.cues.len,
      "tracks": res.plan.shot.tracks.len,
      "bindings": res.plan.shot.bindings.len
    }

  if inv.outDir.len > 0:
    let tWrite = startClock()
    var artifacts = @["manifest.json", "issues.jsonl", "measurements.json"]
    var planDigest = ""
    if emitPlanFile and res.ok:
      let planStr = pretty(planToJson(res.plan)) & "\n"
      planDigest = digest.sha256Hex(planStr)
      issues.add(writeTextLf(inv.outDir / "plan.json", planStr, "plan.json"))
      artifacts.add("plan.json")
    code = exitCodeForIssues(issues)
    let statusStr = if code == ecOk: "ok" else: "failed"
    var m = defaultManifest(inv.command, statusStr, "cpu", "cpu", partial = false)
    m.profile = inv.profile
    m.inputs["scene"] = %scenePath
    if res.inputDigest.len > 0:
      m.digests[scenePath] = %res.inputDigest
    if planDigest.len > 0:
      m.digests["plan.json"] = %planDigest
    m.artifacts = artifacts
    issues.add(writeIssuesJsonl(inv.outDir, issues))
    issues.add(writeMeasurementsJson(inv.outDir, timer, countIssues(issues), extra))
    issues.add(writeManifestJson(inv.outDir, m))
    timer.recordStage("write_artifacts", tWrite)
    code = exitCodeForIssues(issues)
    manifestPath = inv.outDir / "manifest.json"

  logStderr(inv.command & " '" & scenePath & "': status=" & (if code == ecOk: "ok" else: "failed") &
    ", errors=" & $countIssues(issues).error)
  CommandResult(exitCode: code, stdoutLine: $buildSummaryJson(inv.command, code, issues, "cpu", manifestPath, extra))

proc handleSample(inv: CliInvocation): CommandResult =
  var timer = StageTimer()
  let tArgs = startClock()
  if inv.positionals.len != 1:
    let iss = @[makeIssue("READ001", "read", "sample requires exactly 1 scene path argument.", "Run 'anim sample <scene.json> --frame N --out <dir>'.")]
    return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("sample", ecBadInput, iss, "none", ""))
  if inv.hasFrame and inv.hasTick:
    let iss = @[makeIssue("READ001", "read", "sample accepts either --frame or --tick, not both.", "Pass only one of --frame or --tick.")]
    return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("sample", ecBadInput, iss, "none", ""))
  if not inv.hasFrame and not inv.hasTick:
    let iss = @[makeIssue("READ001", "read", "sample requires --frame <n> or --tick <t>.", "Pass --frame <n> or --tick <t>.")]
    return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("sample", ecBadInput, iss, "none", ""))
  let scenePath = inv.positionals[0]
  timer.recordStage("validate_args", tArgs)

  var manifestPath = ""
  if inv.outDir.len > 0:
    let tPrep = startClock()
    let prep = prepareRunDir(inv.outDir, inv.replaceFlag)
    timer.recordStage("prepare_rundir", tPrep)
    if not prep.ok:
      let iss = @[makeIssue("IO001", "export", prep.err, "Use a fresh --out directory or pass --replace.")]
      return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("sample", ecBadInput, iss, "none", ""))

  let res = readAndResolveScene(scenePath, inv.profile, timer)
  var issues = res.issues
  var snap: Snapshot
  var sampledTick = -1'i64
  var sampledFrame = -1'i64
  var sampleOk = false

  if res.ok:
    let tSamp = startClock()
    if inv.hasFrame:
      sampledFrame = inv.frame
      let tRep = clockApi.tickAt(inv.frame, res.plan.shot.rate)
      issues.add(tRep.issues)
      if not protocol.hasErrors(issues):
        sampledTick = int64(tRep.value)
    else:
      sampledTick = inv.tick
      sampledFrame = inspectionApi.tickToFrame(Tick(inv.tick), res.plan.shot.rate)

    if not protocol.hasErrors(issues):
      let sRep = samplerApi.sample(res.plan, Tick(sampledTick))
      issues.add(sRep.issues)
      if not protocol.hasErrors(issues):
        snap = sRep.value
        sampleOk = true
    timer.recordStage("sample", tSamp)

  var code = exitCodeForIssues(issues)
  var extra = newJObject()
  if sampleOk:
    extra["sample"] = %*{
      "tick": sampledTick,
      "frame": sampledFrame,
      "instances": snap.instances.len
    }

  if inv.outDir.len > 0:
    let tWrite = startClock()
    var artifacts = @["manifest.json", "issues.jsonl", "measurements.json"]
    var frameDigest = ""
    var frameRel = ""
    if sampleOk:
      let stem = if inv.hasFrame: frameFileStem(sampledFrame) else: "tick_" & $sampledTick
      frameRel = "frames/" & stem & ".json"
      let frameJsonStr = pretty(snapshotToJson(snap, sampledFrame)) & "\n"
      frameDigest = digest.sha256Hex(frameJsonStr)
      issues.add(writeTextLf(inv.outDir / frameRel, frameJsonStr, "frame json"))
      artifacts.add(frameRel)
    code = exitCodeForIssues(issues)
    let statusStr = if code == ecOk: "ok" else: "failed"
    var m = defaultManifest("sample", statusStr, "cpu", "cpu", partial = false)
    m.profile = inv.profile
    m.inputs["scene"] = %scenePath
    if inv.hasFrame: m.options["frame"] = %inv.frame
    else: m.options["tick"] = %inv.tick
    if res.inputDigest.len > 0: m.digests[scenePath] = %res.inputDigest
    if frameDigest.len > 0: m.digests[frameRel] = %frameDigest
    m.artifacts = artifacts
    issues.add(writeIssuesJsonl(inv.outDir, issues))
    issues.add(writeMeasurementsJson(inv.outDir, timer, countIssues(issues), extra))
    issues.add(writeManifestJson(inv.outDir, m))
    timer.recordStage("write_artifacts", tWrite)
    code = exitCodeForIssues(issues)
    manifestPath = inv.outDir / "manifest.json"

  logStderr("sample '" & scenePath & "' tick=" & $sampledTick & ": status=" & (if code == ecOk: "ok" else: "failed"))
  CommandResult(exitCode: code, stdoutLine: $buildSummaryJson("sample", code, issues, "cpu", manifestPath, extra))

# ---------------------------------------------------------------------------
# G2 Command Handlers: render, inspect, compare (SPEC §§9.1, 12, 12.1)
# ---------------------------------------------------------------------------

proc handleRender(inv: CliInvocation): CommandResult =
  var timer = StageTimer()
  let tArgs = startClock()
  if inv.positionals.len != 1:
    let iss = @[makeIssue("READ001", "read", "render requires exactly 1 scene path argument.", "Run 'anim render <scene.json> --frames 0:240 --size 640x360 --backend cpu --out <dir>'.")]
    return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("render", ecBadInput, iss, "none", ""))

  let scenePath = inv.positionals[0]
  let reqBackend = if inv.backend.len > 0: inv.backend else: "cpu"
  let imgFormat = if inv.imageFormat.len > 0: inv.imageFormat else: "ppm"
  if imgFormat notin ["ppm", "png"]:
    let iss = @[makeIssue("READ001", "read", "render supports --format ppm or png, got '" & imgFormat & "'.", "Pass --format ppm or --format png.")]
    return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("render", ecBadInput, iss, "none", ""))
  let width = if inv.size.hasValue: inv.size.width else: 640'i32
  let height = if inv.size.hasValue: inv.size.height else: 360'i32
  let useGlIndicator = inv.indicatorFlag and (reqBackend != "cpu")
  let preferHw =
    if reqBackend == "hardware-gl": true
    elif reqBackend == "software-gl": false
    else: inv.preferHwFlag or (getEnv("LIBGL_ALWAYS_SOFTWARE", "") == "0")
  timer.recordStage("validate_args", tArgs)

  var manifestPath = ""
  if inv.outDir.len > 0:
    let tPrep = startClock()
    let prep = prepareRunDir(inv.outDir, inv.replaceFlag)
    timer.recordStage("prepare_rundir", tPrep)
    if not prep.ok:
      let iss = @[makeIssue("IO001", "export", prep.err, "Use a fresh --out directory or pass --replace.")]
      return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("render", ecBadInput, iss, "none", ""))

  if not inv.indicatorFlag and reqBackend != "cpu":
    var issues = @[makeIssue(
      "CAP001", "render",
      "Full-scene render backend '" & reqBackend & "' is not supported in G2 (CPU reference backend only); no silent fallback.",
      "Pass --backend cpu for the G2 reference renderer, or pass --indicator to dispatch the G4 indicator kernel on GL."
    )]
    if inv.outDir.len > 0:
      var m = defaultManifest("render", "failed", reqBackend, "none", partial = false)
      m.inputs["scene"] = %scenePath
      m.artifacts = @["manifest.json", "issues.jsonl", "measurements.json"]
      issues.add(writeIssuesJsonl(inv.outDir, issues))
      issues.add(writeMeasurementsJson(inv.outDir, timer, countIssues(issues)))
      issues.add(writeManifestJson(inv.outDir, m))
      manifestPath = inv.outDir / "manifest.json"
    logStderr("CAP001: render backend '" & reqBackend & "' unsupported (no silent CPU fallback)")
    return CommandResult(exitCode: ecCapability, stdoutLine: $buildSummaryJson("render", ecCapability, issues, "none", manifestPath))

  when not defined(animWithGl):
    if useGlIndicator:
      var issues = @[makeIssue(
        "CAP001", "render",
        "Indicator GL backend '" & reqBackend & "' is disabled in --core build (compiled without -d:animWithGl); no silent CPU fallback.",
        "Rebuild with './build.sh --full' for GL indicator dispatch, or pass --backend cpu."
      )]
      if inv.outDir.len > 0:
        var m = defaultManifest("render", "failed", reqBackend, "none", partial = false)
        m.inputs["scene"] = %scenePath
        m.options["indicator"] = %true
        m.artifacts = @["manifest.json", "issues.jsonl", "measurements.json"]
        issues.add(writeIssuesJsonl(inv.outDir, issues))
        issues.add(writeMeasurementsJson(inv.outDir, timer, countIssues(issues)))
        issues.add(writeManifestJson(inv.outDir, m))
        manifestPath = inv.outDir / "manifest.json"
      logStderr("CAP001: indicator backend '" & reqBackend & "' unavailable in core build (no silent CPU fallback)")
      return CommandResult(exitCode: ecCapability, stdoutLine: $buildSummaryJson("render", ecCapability, issues, "none", manifestPath))

  # Read, resolve, and run Q's transferAssertions BEFORE rendering ANY frames!
  let res = readAndResolveScene(scenePath, inv.profile, timer)
  var issues = res.issues
  var framesRendered = 0
  var startF = 0'i64
  var endF = 0'i64
  var renderSamplesMs: seq[float64] = @[]
  var indicatorSamplesMs: seq[float64] = @[]
  var ioSamplesMs: seq[float64] = @[]
  var partialRun = false
  var actualBackend = "cpu"
  var indBackendUsed = "none"
  var totalDispatchedPx = 0'i64
  var totalDiskPx = 0'i64
  var maxLiveGl = 0'i32
  var deviceNode = newJObject()
  var diskShaderDigest = ""
  if inv.indicatorFlag:
    let dskShd = emitterApi.lower(kernelApi.disk())
    if dskShd.issues.len == 0:
      diskShaderDigest = digest.sha256Hex(dskShd.value.glsl)

  if res.ok:
    startF = if inv.frameRange.hasValue: inv.frameRange.startFrame else: 0'i64
    endF = if inv.frameRange.hasValue: inv.frameRange.endFrame else: int64(res.plan.shot.frames)
    if startF < 0 or endF > int64(res.plan.shot.frames) or startF >= endF:
      issues.add(makeIssue(
        "TIME002", "sample",
        "Requested frame range " & $startF & ":" & $endF & " is outside shot domain [0, " & $res.plan.shot.frames & ").",
        "Pass --frames start:end with 0 <= start < end <= " & $res.plan.shot.frames & "."
      ))

  if res.ok and not protocol.hasErrors(issues):
    let cpRep = samplerApi.preparePlan(res.plan)
    issues.add(cpRep.issues)
    if not protocol.hasErrors(issues):
      let totalFrames = int(endF - startF)
      renderSamplesMs = newSeqOfCap[float64](totalFrames)
      if inv.indicatorFlag:
        indicatorSamplesMs = newSeqOfCap[float64](totalFrames)
      ioSamplesMs = newSeqOfCap[float64](totalFrames)
      var img: Image
      var scratch: refApi.RenderScratch
      let indOpts = indicatorApi.defaultIndicatorOptions(useGl = useGlIndicator, preferHardware = preferHw)
      var sheetTiles: seq[tuple[label: string, image: Image]] = @[]
      let sheetTargetCount = min(16, totalFrames)
      let sheetStride = if sheetTargetCount > 1: max(1, (totalFrames - 1) div (sheetTargetCount - 1)) else: 1

      if inv.outDir.len > 0:
        try:
          createDir(inv.outDir / "frames")
        except OSError as e:
          issues.add(makeIssue("IO001", "export", "Failed to create frames directory: " & e.msg, "Verify output permissions."))

      let tLoop = startClock()
      if not protocol.hasErrors(issues):
        for f in startF ..< endF:
          let tkRep = clockApi.tickAt(f, res.plan.shot.rate)
          if protocol.hasErrors(tkRep.issues):
            issues.add(tkRep.issues)
            partialRun = framesRendered > 0
            break
          let snapRep = samplerApi.samplePrepared(cpRep.value, tkRep.value)
          if protocol.hasErrors(snapRep.issues):
            issues.add(snapRep.issues)
            partialRun = framesRendered > 0
            break

          let tRen0 = startClock()
          let drawIssues = refApi.drawInto(snapRep.value, width, height, img, scratch)
          let renMs = float64(inNanoseconds(startClock() - tRen0)) / 1_000_000.0
          if protocol.hasErrors(drawIssues):
            issues.add(drawIssues)
            partialRun = framesRendered > 0
            break
          renderSamplesMs.add(renMs)

          var finalImg = img
          if inv.indicatorFlag:
            let tInd0 = startClock()
            let compRep = indicatorApi.compositeDetailed(snapRep.value, img, res.plan, indOpts)
            let indMs = float64(inNanoseconds(startClock() - tInd0)) / 1_000_000.0
            if protocol.hasErrors(compRep.issues):
              issues.add(compRep.issues)
              partialRun = framesRendered > 0
              break
            indicatorSamplesMs.add(indMs)
            finalImg = compRep.value.image
            let met = compRep.value.metrics
            totalDispatchedPx += int64(met.dispatchedPixels)
            totalDiskPx += int64(met.diskPixels)
            if met.liveGlResources > maxLiveGl:
              maxLiveGl = met.liveGlResources
            if met.liveGlResources != 0'i32:
              issues.add(makeIssue("GL001", "render", "Indicator composite leaked " & $met.liveGlResources & " GL resources.", "Inspect src/device cleanup."))
              partialRun = framesRendered > 0
              break
            if met.backendUsed.len > 0 and met.backendUsed != "none":
              indBackendUsed = met.backendUsed
              actualBackend = met.backendUsed
            if met.deviceRenderer.len > 0:
              deviceNode = %*{
                "mode": met.backendUsed,
                "vendor": met.deviceVendor,
                "renderer": met.deviceRenderer,
                "driver": met.deviceDriver,
                "glVersion": met.deviceGlVersion
              }

          if inv.contactSheetFlag and inv.outDir.len > 0 and sheetTiles.len < 16:
            let relIdx = int(f - startF)
            if relIdx == 0 or relIdx == totalFrames - 1 or (relIdx mod sheetStride == 0 and sheetTiles.len < 15):
              var tileCopy = finalImg
              sheetTiles.add((label: "f" & align($f, 3, '0'), image: tileCopy))

          if inv.outDir.len > 0:
            let stemPath = inv.outDir / "frames" / outputApi.frameStem(int(f))
            let tIo0 = startClock()
            var saveIssues: seq[Issue] = @[]
            if imgFormat == "ppm" and not inv.compactFlag:
              saveIssues = outputApi.saveFrameBundle(snapRep.value, finalImg, stemPath)
            else:
              if imgFormat == "png":
                saveIssues.add(mediaApi.savePng(finalImg, stemPath & ".png"))
              else:
                saveIssues.add(outputApi.save(finalImg, stemPath & ".ppm"))
              if inv.compactFlag:
                saveIssues.add(mediaApi.saveIdsRle(finalImg, stemPath & ".ids.rle"))
                saveIssues.add(mediaApi.saveDepthZlib(finalImg, stemPath & ".depth.z"))
              else:
                saveIssues.add(outputApi.saveIds(finalImg, stemPath & ".ids"))
                saveIssues.add(outputApi.saveDepth(finalImg, stemPath & ".depth"))
              saveIssues.add(outputApi.saveFrameSidecar(snapRep.value, finalImg.width, finalImg.height, stemPath & ".json"))
            let ioMs = float64(inNanoseconds(startClock() - tIo0)) / 1_000_000.0
            if protocol.hasErrors(saveIssues):
              issues.add(saveIssues)
              partialRun = framesRendered > 0
              break
            ioSamplesMs.add(ioMs)

          inc framesRendered
      timer.recordStage("render_and_export", tLoop)

      if inv.contactSheetFlag and inv.outDir.len > 0 and not protocol.hasErrors(issues) and sheetTiles.len > 0:
        let tSheet = startClock()
        let cols = int32(min(4, sheetTiles.len))
        let tileW = min(320'i32, width)
        let tileH = max(1'i32, int32((int64(tileW) * int64(height)) div int64(width)))
        let sheetRep = mediaApi.buildContactSheet(sheetTiles, cols, tileW, tileH)
        issues.add(sheetRep.issues)
        if not protocol.hasErrors(issues):
          try:
            createDir(inv.outDir / "review")
          except OSError as e:
            issues.add(makeIssue("IO001", "export", "Failed to create review dir: " & e.msg, "Check permissions."))
          if not protocol.hasErrors(issues):
            issues.add(mediaApi.savePng(sheetRep.value, inv.outDir / "review" / "contact_sheet.png"))
        timer.recordStage("contact_sheet", tSheet)

  var code = exitCodeForIssues(issues)
  let renderStats = latencyStatsJson(renderSamplesMs)
  let indicatorStats = latencyStatsJson(indicatorSamplesMs)
  let ioStats = latencyStatsJson(ioSamplesMs)
  let extra = %*{
    "render": {
      "width": width,
      "height": height,
      "startFrame": startF,
      "endFrame": endF,
      "framesRendered": framesRendered,
      "renderLatencyMs": renderStats,
      "ioLatencyMs": ioStats,
      "indicator": {
        "enabled": inv.indicatorFlag,
        "backend": indBackendUsed,
        "diskShaderDigest": diskShaderDigest,
        "totalDispatchedPixels": totalDispatchedPx,
        "totalDiskPixels": totalDiskPx,
        "maxLiveGlResources": maxLiveGl,
        "latencyMs": indicatorStats
      }
    }
  }

  if inv.outDir.len > 0:
    let tWrite = startClock()
    var artifacts = @["manifest.json", "issues.jsonl", "measurements.json"]
    var planDigest = ""
    if res.ok and not protocol.hasErrors(issues):
      let planStr = pretty(planToJson(res.plan)) & "\n"
      planDigest = digest.sha256Hex(planStr)
      issues.add(writeTextLf(inv.outDir / "plan.json", planStr, "plan.json"))
      artifacts.add("plan.json")
      if framesRendered > 0:
        artifacts.add("frames/")
      if inv.contactSheetFlag and fileExists(inv.outDir / "review" / "contact_sheet.png"):
        artifacts.add("review/contact_sheet.png")
    code = exitCodeForIssues(issues)
    let statusStr = if code == ecOk: "ok" else: "failed"
    var m = defaultManifest("render", statusStr, reqBackend, actualBackend, partial = partialRun)
    m.profile = inv.profile
    m.inputs["scene"] = %scenePath
    m.options["size"] = %($width & "x" & $height)
    m.options["frames"] = %($startF & ":" & $endF)
    m.options["framesRendered"] = %framesRendered
    m.options["format"] = %imgFormat
    m.options["compact"] = %inv.compactFlag
    m.options["contactSheet"] = %inv.contactSheetFlag
    m.options["indicator"] = %inv.indicatorFlag
    m.options["baseRendererBackend"] = %"cpu"
    if inv.indicatorFlag:
      m.options["indicatorBackend"] = %indBackendUsed
    m.device = deviceNode
    if res.inputDigest.len > 0: m.digests[scenePath] = %res.inputDigest
    if planDigest.len > 0: m.digests["plan.json"] = %planDigest
    if diskShaderDigest.len > 0: m.digests["disk.comp"] = %diskShaderDigest
    m.artifacts = artifacts
    issues.add(writeIssuesJsonl(inv.outDir, issues))
    issues.add(writeMeasurementsJson(inv.outDir, timer, countIssues(issues), extra))
    issues.add(writeManifestJson(inv.outDir, m))
    timer.recordStage("write_artifacts", tWrite)
    code = exitCodeForIssues(issues)
    manifestPath = inv.outDir / "manifest.json"

  logStderr("render '" & scenePath & "' (" & $framesRendered & " frames @ " & $width & "x" & $height &
    (if inv.indicatorFlag: ", indicator=" & indBackendUsed else: "") &
    "): status=" & (if code == ecOk: "ok" else: "failed"))
  CommandResult(exitCode: code, stdoutLine: $buildSummaryJson("render", code, issues, actualBackend, manifestPath, extra))

proc isBaselineTransferPlan(plan: Plan): bool =
  if string(plan.shot.id) != "transfer" or plan.shot.frames != 240:
    return false
  for c in plan.cues:
    if string(c.id) == "contact":
      return int64(c.tick) == 57600'i64
  false

proc handleInspect(inv: CliInvocation): CommandResult =
  var timer = StageTimer()
  let tArgs = startClock()
  if inv.positionals.len != 1:
    let iss = @[makeIssue("READ001", "read", "inspect requires exactly 1 run directory argument.", "Run 'anim inspect <run_dir> [--profile transfer] --out <dir>'.")]
    return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("inspect", ecBadInput, iss, "none", ""))
  let runDir = inv.positionals[0]
  timer.recordStage("validate_args", tArgs)

  var manifestPath = ""
  if inv.outDir.len > 0:
    let tPrep = startClock()
    let prep = prepareRunDir(inv.outDir, inv.replaceFlag)
    timer.recordStage("prepare_rundir", tPrep)
    if not prep.ok:
      let iss = @[makeIssue("IO001", "export", prep.err, "Use a fresh --out directory or pass --replace.")]
      return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("inspect", ecBadInput, iss, "none", ""))

  if not dirExists(runDir):
    let iss = @[makeIssue("READ001", "read", "Run directory does not exist: '" & runDir & "'.", "Pass a directory generated by 'anim render'.")]
    return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("inspect", ecBadInput, iss, "none", ""))

  let tLoad = startClock()
  let planRep = loadRunPlan(runDir)
  let framesRep = loadRunFrames(runDir, requireImages = true)
  timer.recordStage("load_run", tLoad)

  var issues: seq[Issue] = planRep.issues & framesRep.issues
  var framesChecked = 0
  var failedFrameCount = 0
  var firstFailedFrame = -1'i64
  var subjectSummary = initTable[string, tuple[minCov, maxCov: float64, minMargin: int32, minDepth, maxDepth: float32]]()

  if not protocol.hasErrors(issues):
    let plan = planRep.value
    let loaded = framesRep.value
    framesChecked = loaded.len

    if inv.profile == "transfer":
      let tProf = startClock()
      issues.add(inspectionApi.transferAssertions(plan))
      timer.recordStage("profile_assertions", tProf)
    elif inv.profile.len > 0:
      issues.add(makeIssue("CAP001", "inspect", "Unsupported profile '" & inv.profile & "'.", "Supported profiles: transfer."))

    let tImg = startClock()
    var snaps = newSeqOfCap[Snapshot](loaded.len)
    var imgIssues: seq[Issue] = @[]
    for lf in loaded:
      snaps.add(lf.snapshot)
      let fi = inspectionApi.inspect(lf.snapshot, lf.image)
      if protocol.hasErrors(fi):
        inc failedFrameCount
        if firstFailedFrame < 0:
          firstFailedFrame = lf.frameIndex
        # Preserve first failing frame's full witness records, collapse repeats in measurements
        if imgIssues.len < 8:
          imgIssues.add(fi)
      let stats = inspectionApi.computeImageStats(lf.snapshot, lf.image)
      for st in stats.instances:
        let key = string(st.id)
        if key notin subjectSummary:
          subjectSummary[key] = (st.coverage, st.coverage, st.minMarginPx, st.minDepthM, st.maxDepthM)
        else:
          var cur = subjectSummary[key]
          if st.coverage < cur.minCov: cur.minCov = st.coverage
          if st.coverage > cur.maxCov: cur.maxCov = st.coverage
          if st.minMarginPx < cur.minMargin: cur.minMargin = st.minMarginPx
          if st.minDepthM > 0'f32 and (cur.minDepth == 0'f32 or st.minDepthM < cur.minDepth): cur.minDepth = st.minDepthM
          if st.maxDepthM > cur.maxDepth: cur.maxDepth = st.maxDepthM
          subjectSummary[key] = cur
    issues.add(imgIssues)
    timer.recordStage("inspect_images", tImg)

    let tMot = startClock()
    issues.add(inspectionApi.inspectMotion(plan, snaps))
    if inv.profile == "transfer" and isBaselineTransferPlan(plan) and snaps.len == int(plan.shot.frames):
      issues.add(inspectionApi.checkBaselineAnchors(plan, snaps))
    timer.recordStage("inspect_motion", tMot)

  var subjNode = newJObject()
  var keys: seq[string] = @[]
  for k in subjectSummary.keys: keys.add(k)
  keys.sort()
  for k in keys:
    let s = subjectSummary[k]
    subjNode[k] = %*{
      "minCoverage": s.minCov,
      "maxCoverage": s.maxCov,
      "minMarginPx": s.minMargin,
      "minDepthM": float64(s.minDepth),
      "maxDepthM": float64(s.maxDepth)
    }

  # Inspection failures map to exit 6 (ecInspect), except CAP001 (4) or bad input (2).
  var code = ecOk
  if protocol.hasErrors(issues):
    let mapped = exitCodeForIssues(issues)
    code = if mapped == ecCapability: ecCapability else: ecInspect

  let extra = %*{
    "inspection": {
      "runDir": runDir,
      "profile": inv.profile,
      "framesChecked": framesChecked,
      "failedFrameCount": failedFrameCount,
      "firstFailedFrame": firstFailedFrame,
      "subjects": subjNode
    }
  }

  if inv.outDir.len > 0:
    let tWrite = startClock()
    var artifacts = @["manifest.json", "issues.jsonl", "measurements.json"]
    let statusStr = if code == ecOk: "ok" else: "failed"
    var m = defaultManifest("inspect", statusStr, "cpu", "cpu", partial = false)
    m.profile = inv.profile
    m.inputs["runDir"] = %runDir
    m.artifacts = artifacts
    let w1 = writeIssuesJsonl(inv.outDir, issues)
    let w2 = writeMeasurementsJson(inv.outDir, timer, countIssues(issues), extra)
    let w3 = writeManifestJson(inv.outDir, m)
    if protocol.hasErrors(w1 & w2 & w3):
      issues.add(w1 & w2 & w3)
      code = ecRender
    timer.recordStage("write_artifacts", tWrite)
    manifestPath = inv.outDir / "manifest.json"

  logStderr("inspect '" & runDir & "' (" & $framesChecked & " frames): status=" &
    (if code == ecOk: "ok" else: "failed") & ", errors=" & $countIssues(issues).error)
  CommandResult(exitCode: code, stdoutLine: $buildSummaryJson("inspect", code, issues, "cpu", manifestPath, extra))

proc handleCompare(inv: CliInvocation): CommandResult =
  var timer = StageTimer()
  let tArgs = startClock()
  if inv.positionals.len != 2:
    let iss = @[makeIssue("READ001", "read", "compare requires 2 run directory arguments (<base_dir> <rev_dir>).", "Run 'anim compare <base_dir> <rev_dir> --edit <mode> --out <dir>'.")]
    return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("compare", ecBadInput, iss, "none", ""))
  if inv.editMode.len == 0:
    let iss = @[makeIssue("READ001", "read", "compare requires --edit <contact-plus-six|albedo-only|identical>.", "Specify the expected edit mode via --edit.")]
    return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("compare", ecBadInput, iss, "none", ""))
  let baseDir = inv.positionals[0]
  let revDir = inv.positionals[1]
  timer.recordStage("validate_args", tArgs)

  var manifestPath = ""
  if inv.outDir.len > 0:
    let tPrep = startClock()
    let prep = prepareRunDir(inv.outDir, inv.replaceFlag)
    timer.recordStage("prepare_rundir", tPrep)
    if not prep.ok:
      let iss = @[makeIssue("IO001", "export", prep.err, "Use a fresh --out directory or pass --replace.")]
      return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("compare", ecBadInput, iss, "none", ""))

  if not dirExists(baseDir) or not dirExists(revDir):
    let iss = @[makeIssue("READ001", "read", "Comparison run directory missing (base='" & baseDir & "', rev='" & revDir & "').", "Pass two existing run directories from 'anim render'.")]
    return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("compare", ecBadInput, iss, "none", ""))

  let tLoad = startClock()
  let basePlanRep = loadRunPlan(baseDir)
  let revPlanRep = loadRunPlan(revDir)
  let baseFramesRep = loadRunFrames(baseDir, requireImages = true)
  let revFramesRep = loadRunFrames(revDir, requireImages = true)
  timer.recordStage("load_runs", tLoad)

  var issues = basePlanRep.issues & revPlanRep.issues & baseFramesRep.issues & revFramesRep.issues
  var framesCompared = 0
  var imageFramesCompared = 0

  if not protocol.hasErrors(issues):
    let tCmp = startClock()
    let baseLoaded = baseFramesRep.value
    let revLoaded = revFramesRep.value
    var baseSnaps = newSeqOfCap[Snapshot](baseLoaded.len)
    var revSnaps = newSeqOfCap[Snapshot](revLoaded.len)
    for lf in baseLoaded: baseSnaps.add(lf.snapshot)
    for lf in revLoaded: revSnaps.add(lf.snapshot)
    framesCompared = min(baseSnaps.len, revSnaps.len)

    issues.add(inspectionApi.compareShots(basePlanRep.value, revPlanRep.value, baseSnaps, revSnaps, inv.editMode))

    let modeLower = inv.editMode.toLowerAscii().strip()
    if not protocol.hasErrors(issues) and modeLower in ["albedo-only", "cargo-albedo", "edit-c", "identical"]:
      var revByIdx = initTable[int64, int]()
      for i, lf in revLoaded:
        revByIdx[lf.frameIndex] = i
      for blf in baseLoaded:
        if blf.frameIndex in revByIdx:
          let rlf = revLoaded[revByIdx[blf.frameIndex]]
          let imgCmp = inspectionApi.compareImages(blf.image, rlf.image, blf.snapshot, rlf.snapshot, inv.editMode)
          inc imageFramesCompared
          if protocol.hasErrors(imgCmp):
            issues.add(imgCmp)
            break
    timer.recordStage("compare", tCmp)

  var code = ecOk
  if protocol.hasErrors(issues):
    let mapped = exitCodeForIssues(issues)
    code = if mapped == ecCapability: ecCapability else: ecInspect

  let cmpNode = %*{
    "version": ProtocolVersion,
    "baseDir": baseDir,
    "revDir": revDir,
    "editMode": inv.editMode,
    "status": if code == ecOk: "ok" else: "failed",
    "framesCompared": framesCompared,
    "imageFramesCompared": imageFramesCompared,
    "errorCount": countIssues(issues).error
  }
  let extra = %*{"comparison": cmpNode}

  if inv.outDir.len > 0:
    let tWrite = startClock()
    var artifacts = @["manifest.json", "issues.jsonl", "measurements.json", "review/comparison.json"]
    let w0 = writeTextLf(inv.outDir / "review" / "comparison.json", pretty(cmpNode) & "\n", "comparison.json")
    var m = defaultManifest("compare", if code == ecOk: "ok" else: "failed", "cpu", "cpu", partial = false)
    m.inputs["baseDir"] = %baseDir
    m.inputs["revDir"] = %revDir
    m.options["edit"] = %inv.editMode
    m.artifacts = artifacts
    let w1 = writeIssuesJsonl(inv.outDir, issues)
    let w2 = writeMeasurementsJson(inv.outDir, timer, countIssues(issues), extra)
    let w3 = writeManifestJson(inv.outDir, m)
    if protocol.hasErrors(w0 & w1 & w2 & w3):
      issues.add(w0 & w1 & w2 & w3)
      code = ecRender
    timer.recordStage("write_artifacts", tWrite)
    manifestPath = inv.outDir / "manifest.json"

  logStderr("compare '" & baseDir & "' vs '" & revDir & "' (" & inv.editMode & "): status=" &
    (if code == ecOk: "ok" else: "failed"))
  CommandResult(exitCode: code, stdoutLine: $buildSummaryJson("compare", code, issues, "cpu", manifestPath, extra))

# ---------------------------------------------------------------------------
# G3 Kernel Pipeline (K -> E -> L -> D)
# ---------------------------------------------------------------------------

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

proc buildKernelSamplesN(name: string, n: int): seq[Vec4] =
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

proc blockLayoutToJson(bl: layoutApi.BlockLayout): JsonNode =
  var fields = newJArray()
  for f in bl.fields:
    fields.add(%*{
      "name": f.name,
      "kind": $f.kind,
      "offset": f.offset,
      "size": f.size,
      "components": f.components,
      "arrayCount": f.arrayCount,
      "arrayStride": f.arrayStride,
      "scalarWidth": f.scalarWidth
    })
  %*{
    "name": bl.name,
    "rule": $bl.rule,
    "binding": bl.binding,
    "totalSize": bl.totalSize,
    "fields": fields
  }

proc std430BufferToJson(b: layoutApi.Std430BufferLayout): JsonNode =
  %*{
    "binding": b.binding,
    "name": b.name,
    "elementName": b.elementName,
    "elementKind": $b.elementKind,
    "access": $b.access,
    "rule": $b.rule,
    "elementAlign": b.elementAlign,
    "elementStride": b.elementStride,
    "scalarWidth": b.scalarWidth,
    "components": b.components
  }

proc compareJetsToOracle(
    name: string,
    inputs: openArray[Vec4],
    jets: openArray[Jet],
    backendLabel: string
): tuple[ok: bool, maxErr: float64, p99Err: float64, issues: seq[Issue]] =
  if jets.len != inputs.len:
    return (false, Inf, Inf, @[makeIssue(
      "NUM001", "kernel",
      backendLabel & " returned " & $jets.len & " jets for " & $inputs.len & " inputs.",
      "Ensure output buffer capacity matches input sample count.",
      subject = name
    )])
  if inputs.len == 0:
    return (true, 0.0, 0.0, @[])

  var errs = newSeqOfCap[float64](inputs.len * 5)
  var maxErr = 0.0
  const laneNames = ["value", "dx", "dy", "dz", "dt"]
  for i in 0 ..< inputs.len:
    let ref5 = oracleEval64(name, inputs[i])
    let act5 = [
      float64(jets[i].value),
      float64(jets[i].d[0]),
      float64(jets[i].d[1]),
      float64(jets[i].d[2]),
      float64(jets[i].d[3])
    ]
    for lane in 0 .. 4:
      let a = act5[lane]
      let r = ref5[lane]
      if classify(a) in {fcNan, fcInf, fcNegInf}:
        return (false, Inf, Inf, @[makeIssue(
          "NUM001", "kernel",
          backendLabel & " nonfinite output at sample " & $i & " lane " & laneNames[lane] & " coord=" & $inputs[i],
          "Inspect kernel expression and backend buffer writes.",
          subject = name
        )])
      let err = abs(a - r)
      let tol = 2e-5 + 3e-6 * abs(r)
      errs.add(err)
      if err > maxErr:
        maxErr = err
      if err > tol:
        return (false, maxErr, maxErr, @[makeIssue(
          "NUM001", "kernel",
          backendLabel & " tolerance exceeded at sample " & $i & " coord=" & $inputs[i] &
            " lane=" & laneNames[lane] & " ref=" & $r & " actual=" & $a & " err=" & $err & " tol=" & $tol,
          "Inspect float32 precision and derivative lowering.",
          subject = name
        )])
  errs.sort()
  let p99Idx = min(errs.high, int(floor(0.99 * float64(errs.len))))
  (true, maxErr, errs[p99Idx], @[])

proc handleKernel(inv: CliInvocation): CommandResult =
  var timer = StageTimer()
  let tArgs = startClock()
  if inv.positionals.len != 1:
    logStderr("bad invocation: kernel requires exactly 1 kernel name argument (sphere|disk)")
    let iss = @[makeIssue("READ001", "read", "kernel requires exactly 1 kernel name argument (e.g. sphere, disk).", "Run 'anim kernel sphere --dump --backend cpu --out <dir>'.")]
    return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("kernel", ecBadInput, iss, "none", ""))

  let kernName = inv.positionals[0]
  if kernName notin ["sphere", "disk"]:
    logStderr("bad invocation: unknown kernel '" & kernName & "'")
    let iss = @[makeIssue("READ001", "read", "Unknown built-in kernel '" & kernName & "'.", "Use 'sphere' or 'disk'.")]
    return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("kernel", ecBadInput, iss, "none", ""))

  let reqBackend = if inv.backend.len > 0: inv.backend else: "cpu"
  timer.recordStage("validate_args", tArgs)

  var issues: seq[Issue] = @[]
  var manifestPath = ""
  if inv.outDir.len > 0:
    let tPrep = startClock()
    let prep = prepareRunDir(inv.outDir, inv.replaceFlag)
    timer.recordStage("prepare_rundir", tPrep)
    if not prep.ok:
      logStderr("output conflict: " & prep.err)
      issues.add(makeIssue("IO001", "export", prep.err, "Use a fresh --out directory or pass --replace."))
      return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("kernel", ecBadInput, issues, "none", ""))

  when not defined(animWithGl):
    if reqBackend != "cpu":
      issues.add(makeIssue(
        code = "CAP001",
        stage = "kernel",
        message = "Kernel backend '" & reqBackend & "' is disabled in --core build (compiled without -d:animWithGl); no silent CPU fallback.",
        hint = "Rebuild with './build.sh --full' for GL compute dispatch, or explicitly request --backend cpu.",
        subject = kernName
      ))
      if inv.outDir.len > 0:
        var m = defaultManifest("kernel", "failed", reqBackend, "none", partial = false)
        m.inputs["kernel"] = %kernName
        m.options["dump"] = %inv.dumpFlag
        m.artifacts = @["manifest.json", "issues.jsonl", "measurements.json"]
        issues.add(writeIssuesJsonl(inv.outDir, issues))
        issues.add(writeMeasurementsJson(inv.outDir, timer, countIssues(issues)))
        issues.add(writeManifestJson(inv.outDir, m))
        manifestPath = inv.outDir / "manifest.json"
      logStderr("CAP001: backend '" & reqBackend & "' unavailable in core build (no silent CPU fallback)")
      return CommandResult(exitCode: ecCapability, stdoutLine: $buildSummaryJson("kernel", ecCapability, issues, "none", manifestPath))

  let tBuild = startClock()
  let kern = if kernName == "sphere": kernelApi.sphere() else: kernelApi.disk()
  issues.add(kernelApi.validate(kern))
  timer.recordStage("validate_kernel", tBuild)

  let tLower = startClock()
  let lowerRep = emitterApi.lower(kern)
  timer.recordStage("lower_glsl", tLower)
  issues.add(lowerRep.issues)

  let graphText = kernelApi.dumpGraph(kern) & "\n"
  let shaderGlsl = if lowerRep.value.glsl.len > 0: lowerRep.value.glsl else: ""
  let shaderDigest = digest.sha256Hex(shaderGlsl)
  let sourceMapText = if lowerRep.value.glsl.len > 0: emitterApi.dumpSourceMap(lowerRep.value) else: ""
  let sceneExpected = layoutApi.expectedSceneLayout()
  let std430Buffers = layoutApi.expectedKernelBuffersStd430()

  var reflJson = %*{
    "version": ProtocolVersion,
    "emitterBackend": emitterApi.EmitterBackend,
    "shadyAdapterUsed": emitterApi.ShadyAdapterUsed,
    "std140SceneExpected": blockLayoutToJson(sceneExpected),
    "std430KernelBuffers": [
      std430BufferToJson(std430Buffers[0]),
      std430BufferToJson(std430Buffers[1]),
      std430BufferToJson(std430Buffers[2])
    ]
  }

  const batchSizes = [0, 1, 63, 64, 65, 1027]
  var cpuMaxErr = 0.0
  var cpuP99Err = 0.0
  var valueOnlyMs = 0.0
  var jetEvalMs = 0.0
  var sampleCount = 1027
  var cpuLastJets: seq[Jet] = @[]

  if not protocol.hasErrors(issues):
    let inputs1027 = buildKernelSamplesN(kernName, 1027)
    let tVal = startClock()
    let valRep = kernelApi.evaluateValueBatch(kern, inputs1027)
    valueOnlyMs = float64(inNanoseconds(startClock() - tVal)) / 1_000_000.0
    timer.recordStage("evaluate_value_cpu", tVal)
    issues.add(valRep.issues)

    let tJet = startClock()
    let jetRep = kernelApi.evaluateBatch(kern, inputs1027)
    jetEvalMs = float64(inNanoseconds(startClock() - tJet)) / 1_000_000.0
    timer.recordStage("evaluate_jet_cpu", tJet)
    issues.add(jetRep.issues)

    if not protocol.hasErrors(issues):
      cpuLastJets = jetRep.value
      let cmpCpu = compareJetsToOracle(kernName, inputs1027, cpuLastJets, "CPU")
      cpuMaxErr = cmpCpu.maxErr
      cpuP99Err = cmpCpu.p99Err
      issues.add(cmpCpu.issues)

  var actualBackend = "cpu"
  var deviceNode = newJObject()
  var glMaxErr = 0.0
  var glP99Err = 0.0
  var cpuVsGlMaxDelta = 0.0
  var glSentinelOk = false
  var glResourceLeaks = 0'i32

  when defined(animWithGl):
    if reqBackend != "cpu" and not protocol.hasErrors(issues):
      let preferHw =
        if reqBackend == "hardware-gl": true
        elif reqBackend == "software-gl": false
        else: inv.preferHwFlag or (getEnv("LIBGL_ALWAYS_SOFTWARE", "") == "0")

      var ledger: deviceApi.ResourceCounters

      let tSent = startClock()
      let sentRep = deviceApi.runSceneSentinelPassWithLedger(
        sceneExpected,
        1.25'f32,
        [4.0'f32, 3.3'f32, 7.0'f32],
        [[-3.0'f32, 5.0'f32, 4.0'f32], [2.5'f32, -1.5'f32, 0.75'f32]],
        ledger,
        preferHardware = preferHw
      )
      timer.recordStage("gl_std140_sentinel", tSent)
      issues.add(sentRep.issues)
      if not protocol.hasErrors(issues):
        glSentinelOk = sentRep.value.dispatched
        deviceNode = deviceInfoToJson(sentRep.value.device)
        actualBackend = "gl-" & $sentRep.value.device.mode
        var rfArr = newJArray()
        for f in sentRep.value.reflected.fields:
          rfArr.add(%*{
            "name": f.name,
            "offset": f.offset,
            "arrayCount": f.arrayCount,
            "arrayStride": f.arrayStride,
            "scalarWidth": f.scalarWidth
          })
        reflJson["glReflectedScene"] = %*{
          "name": sentRep.value.reflected.name,
          "binding": sentRep.value.reflected.binding,
          "size": sentRep.value.reflected.size,
          "fields": rfArr,
          "sentinelDispatched": sentRep.value.dispatched
        }

      if not protocol.hasErrors(issues):
        let tDisp = startClock()
        for n in batchSizes:
          let batchIn = buildKernelSamplesN(kernName, n)
          let cfg = deviceApi.DispatchConfig(preferHardware: preferHw)
          let dRep = deviceApi.dispatchWithConfig(lowerRep.value, batchIn, cfg, ledger)
          issues.add(dRep.issues)
          if protocol.hasErrors(issues):
            break
          if n > 0:
            deviceNode = deviceInfoToJson(dRep.value.device)
            actualBackend = "gl-" & $dRep.value.device.mode
          let cmpGl = compareJetsToOracle(kernName, batchIn, dRep.value.jets, "GL(" & actualBackend & ")")
          issues.add(cmpGl.issues)
          if protocol.hasErrors(issues):
            break
          if n == 1027:
            glMaxErr = cmpGl.maxErr
            glP99Err = cmpGl.p99Err
            for i in 0 ..< n:
              let dv = abs(float64(dRep.value.jets[i].value) - float64(cpuLastJets[i].value))
              if dv > cpuVsGlMaxDelta: cpuVsGlMaxDelta = dv
              for lane in 0 .. 3:
                let dd = abs(float64(dRep.value.jets[i].d[lane]) - float64(cpuLastJets[i].d[lane]))
                if dd > cpuVsGlMaxDelta: cpuVsGlMaxDelta = dd
        timer.recordStage("gl_dispatch_matrix", tDisp)

      glResourceLeaks = ledger.liveTotal()
      if glResourceLeaks != 0'i32:
        issues.add(makeIssue("GL001", "render", "Detected " & $glResourceLeaks & " unreleased GL/EGL resources.", "Inspect cleanup paths in src/device.", subject = kernName))

  var exitCode = exitCodeForIssues(issues)
  let kernelExtra = %*{
    "kernel": {
      "id": string(kern.id),
      "ops": kern.ops.len,
      "samples": sampleCount,
      "batchSizes": [0, 1, 63, 64, 65, 1027],
      "shaderBytes": shaderGlsl.len,
      "shaderDigest": shaderDigest,
      "emitterBackend": emitterApi.EmitterBackend,
      "cpu": {
        "valueOnlyMs": valueOnlyMs,
        "jetEvalMs": jetEvalMs,
        "maxOracleErr": cpuMaxErr,
        "p99OracleErr": cpuP99Err
      },
      "gl": {
        "executed": actualBackend != "cpu",
        "std140SentinelOk": glSentinelOk,
        "maxOracleErr": glMaxErr,
        "p99OracleErr": glP99Err,
        "maxCpuVsGlDelta": cpuVsGlMaxDelta,
        "resourceLeaks": glResourceLeaks
      }
    }
  }

  if inv.outDir.len > 0:
    let tWrite = startClock()
    var artifacts = @["manifest.json", "issues.jsonl", "measurements.json"]
    if inv.dumpFlag:
      issues.add(writeTextLf(inv.outDir / "kernels" / "graph.txt", graphText, "kernel graph dump"))
      artifacts.add("kernels/graph.txt")
      if shaderGlsl.len > 0:
        issues.add(writeTextLf(inv.outDir / "kernels" / "shader.comp", shaderGlsl, "GLSL compute shader"))
        issues.add(writeTextLf(inv.outDir / "kernels" / "sourcemap.txt", sourceMapText, "shader source map"))
        artifacts.add("kernels/shader.comp")
        artifacts.add("kernels/sourcemap.txt")
      let reflStr = pretty(reflJson) & "\n"
      issues.add(writeTextLf(inv.outDir / "kernels" / "reflection.json", reflStr, "layout reflection"))
      artifacts.add("kernels/reflection.json")

    exitCode = exitCodeForIssues(issues)
    let statusStr = if exitCode == ecOk: "ok" else: "failed"
    var m = defaultManifest("kernel", statusStr, reqBackend, actualBackend, partial = false)
    m.inputs["kernel"] = %kernName
    m.options["dump"] = %inv.dumpFlag
    m.options["preferHw"] = %inv.preferHwFlag
    m.device = deviceNode
    m.digests["graph.txt"] = %digest.sha256Hex(graphText)
    m.digests["shader.comp"] = %shaderDigest
    m.artifacts = artifacts
    issues.add(writeIssuesJsonl(inv.outDir, issues))
    issues.add(writeMeasurementsJson(inv.outDir, timer, countIssues(issues), kernelExtra))
    issues.add(writeManifestJson(inv.outDir, m))
    timer.recordStage("write_artifacts", tWrite)
    exitCode = exitCodeForIssues(issues)
    manifestPath = inv.outDir / "manifest.json"

  logStderr("kernel '" & kernName & "' (" & actualBackend & "): ops=" & $kern.ops.len &
    ", samples=" & $sampleCount & ", status=" & (if exitCode == ecOk: "ok" else: "failed"))
  CommandResult(exitCode: exitCode, stdoutLine: $buildSummaryJson("kernel", exitCode, issues, actualBackend, manifestPath, kernelExtra))

# ---------------------------------------------------------------------------
# G5 Command Handlers: cache (SPEC §11), eval (SPEC §16)
# ---------------------------------------------------------------------------

proc handleCache(inv: CliInvocation): CommandResult =
  var timer = StageTimer()
  let tArgs = startClock()
  if inv.positionals.len > 0:
    let iss = @[makeIssue("READ001", "read", "cache accepts no positional arguments.", "Run 'anim cache [--sweep] --out <dir>'.")]
    return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("cache", ecBadInput, iss, "none", ""))
  timer.recordStage("validate_args", tArgs)

  var issues: seq[Issue] = @[]
  var manifestPath = ""
  if inv.outDir.len > 0:
    let tPrep = startClock()
    let prep = prepareRunDir(inv.outDir, inv.replaceFlag)
    timer.recordStage("prepare_rundir", tPrep)
    if not prep.ok:
      let iss = @[makeIssue("IO001", "export", prep.err, "Use a fresh --out directory or pass --replace.")]
      return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("cache", ecBadInput, iss, "none", ""))

  let tFix = startClock()
  let fixRep = cacheApi.verifyBakedFixture64()
  timer.recordStage("verify_baked_fixture", tFix)
  issues.add(fixRep.issues)

  let cacheTmpDir = "/tmp/nim_anim_cache_cli_" & $getCurrentProcessId()
  if dirExists(cacheTmpDir): removeDir(cacheTmpDir)
  defer:
    if dirExists(cacheTmpDir): removeDir(cacheTmpDir)

  let tMat = startClock()
  let matRep = cacheApi.runInvalidationMatrix(cacheTmpDir / "store")
  timer.recordStage("invalidation_matrix", tMat)
  issues.add(matRep.issues)

  var allRowsPassed = true
  var rowsArr = newJArray()
  for row in matRep.value.rows:
    if not row.passed:
      allRowsPassed = false
    rowsArr.add(%*{
      "changeName": row.changeName,
      "recomputed": row.recomputed,
      "reused": row.reused,
      "bitwiseMatchesCold": row.bitwiseMatchesCold,
      "passed": row.passed
    })
  if not allRowsPassed or not matRep.value.corruptionDetected or not matRep.value.corruptionRecoveredBitwise:
    issues.add(makeIssue("IO001", "bake", "Cache invalidation matrix or corruption recovery check failed.", "Inspect cache_report.json."))

  var sweepNode = newJNull()
  if inv.sweepFlag and not protocol.hasErrors(issues):
    let tSweep = startClock()
    let sweepRep = cacheApi.runBakePolicyExperiment(cacheTmpDir / "sweep")
    timer.recordStage("bake_policy_sweep", tSweep)
    issues.add(sweepRep.issues)
    if not protocol.hasErrors(issues):
      var pts = newJArray()
      for p in sweepRep.value.points:
        pts.add(%*{
          "sizeLabel": p.sizeLabel,
          "payloadBytes": p.payloadBytes,
          "entryCount": p.entryCount,
          "medianCompileMs": p.medianCompileMs,
          "compileDeltaMs": p.compileDeltaMs,
          "binarySizeDeltaBytes": p.binarySizeDeltaBytes,
          "peakRssKiB": p.peakRssKiB,
          "recommendedMode": $p.recommendedMode
        })
      sweepNode = %*{
        "nimVersion": sweepRep.value.nimVersion,
        "repeats": sweepRep.value.repeats,
        "points": pts
      }

  let reportJson = %*{
    "version": ProtocolVersion,
    "fixture64": {
      "intExactMatches": fixRep.value.intExactMatches,
      "floatSamples": fixRep.value.floatSamples,
      "floatMaxErr": fixRep.value.floatMaxErr,
      "floatTolerance": fixRep.value.floatTolerance
    },
    "invalidationMatrix": {
      "allRowsPassed": allRowsPassed,
      "corruptionDetected": matRep.value.corruptionDetected,
      "corruptionRecoveredBitwise": matRep.value.corruptionRecoveredBitwise,
      "rows": rowsArr
    },
    "bakeSweep": sweepNode
  }

  var code = exitCodeForIssues(issues)
  let extra = %*{"cache": reportJson}

  if inv.outDir.len > 0:
    let tWrite = startClock()
    let repStr = pretty(reportJson) & "\n"
    issues.add(writeTextLf(inv.outDir / "cache_report.json", repStr, "cache_report.json"))
    code = exitCodeForIssues(issues)
    var m = defaultManifest("cache", if code == ecOk: "ok" else: "failed", "cpu", "cpu", partial = false)
    m.options["sweep"] = %inv.sweepFlag
    m.digests["cache_report.json"] = %digest.sha256Hex(repStr)
    m.artifacts = @["manifest.json", "issues.jsonl", "measurements.json", "cache_report.json"]
    issues.add(writeIssuesJsonl(inv.outDir, issues))
    issues.add(writeMeasurementsJson(inv.outDir, timer, countIssues(issues), extra))
    issues.add(writeManifestJson(inv.outDir, m))
    timer.recordStage("write_artifacts", tWrite)
    code = exitCodeForIssues(issues)
    manifestPath = inv.outDir / "manifest.json"

  logStderr("cache: fixture64=" & $fixRep.value.intExactMatches & "/64, matrixAllPassed=" & $allRowsPassed &
    ", corruptionRecovered=" & $matRep.value.corruptionRecoveredBitwise)
  CommandResult(exitCode: code, stdoutLine: $buildSummaryJson("cache", code, issues, "cpu", manifestPath, extra))

proc handleEval(inv: CliInvocation): CommandResult =
  var timer = StageTimer()
  let tArgs = startClock()
  if inv.positionals.len > 0:
    let iss = @[makeIssue("READ001", "read", "eval accepts no positional arguments.", "Run 'anim eval [--size WxH] --out <dir>'.")]
    return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("eval", ecBadInput, iss, "none", ""))
  let w = if inv.size.hasValue: inv.size.width else: evalApi.DefaultEvalWidth
  let h = if inv.size.hasValue: inv.size.height else: evalApi.DefaultEvalHeight
  timer.recordStage("validate_args", tArgs)

  var issues: seq[Issue] = @[]
  var manifestPath = ""
  if inv.outDir.len > 0:
    let tPrep = startClock()
    let prep = prepareRunDir(inv.outDir, inv.replaceFlag)
    timer.recordStage("prepare_rundir", tPrep)
    if not prep.ok:
      let iss = @[makeIssue("IO001", "export", prep.err, "Use a fresh --out directory or pass --replace.")]
      return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("eval", ecBadInput, iss, "none", ""))

  let tEval = startClock()
  let report = evalApi.runEvalSuite(width = w, height = h)
  timer.recordStage("eval_suite", tEval)

  if not report.allBriefsPassed:
    issues.add(makeIssue("VIEW001", "inspect", "One or more SPEC §16 held-out briefs failed.", "Inspect eval_report.md and eval_report.json."))
  if not report.allAntiCheatPassed:
    issues.add(makeIssue("VIEW001", "inspect", "One or more anti-cheat object-deletion traps were not caught.", "Inspect eval_report.md."))

  let jsonStr = evalApi.encodeEvalReportJson(report)
  let mdStr = evalApi.encodeEvalReportMd(report)
  var code = if protocol.hasErrors(issues): ecInspect else: ecOk
  let extra = %*{
    "eval": {
      "briefs": report.briefs.len,
      "allBriefsPassed": report.allBriefsPassed,
      "allAntiCheatPassed": report.allAntiCheatPassed,
      "totalFramesRendered": report.totalFramesRendered,
      "totalElapsedMs": report.totalElapsedMs,
      "ablationConditions": report.ablations.len
    }
  }

  if inv.outDir.len > 0:
    let tWrite = startClock()
    issues.add(writeTextLf(inv.outDir / "eval_report.json", jsonStr, "eval_report.json"))
    issues.add(writeTextLf(inv.outDir / "eval_report.md", mdStr, "eval_report.md"))
    if protocol.hasErrors(issues) and code == ecOk:
      code = ecRender
    var m = defaultManifest("eval", if code == ecOk: "ok" else: "failed", "cpu", "cpu", partial = false)
    m.options["size"] = %($w & "x" & $h)
    m.digests["eval_report.json"] = %digest.sha256Hex(jsonStr)
    m.digests["eval_report.md"] = %digest.sha256Hex(mdStr)
    m.artifacts = @["manifest.json", "issues.jsonl", "measurements.json", "eval_report.json", "eval_report.md"]
    issues.add(writeIssuesJsonl(inv.outDir, issues))
    issues.add(writeMeasurementsJson(inv.outDir, timer, countIssues(issues), extra))
    issues.add(writeManifestJson(inv.outDir, m))
    timer.recordStage("write_artifacts", tWrite)
    manifestPath = inv.outDir / "manifest.json"

  logStderr("eval: briefs=" & $report.briefs.len & ", allPassed=" & $report.allBriefsPassed &
    ", frames=" & $report.totalFramesRendered)
  CommandResult(exitCode: code, stdoutLine: $buildSummaryJson("eval", code, issues, "cpu", manifestPath, extra))

# ---------------------------------------------------------------------------
# G5 Command Handlers: api-index (DSL), preview (GPU), fields (KERN), mesh (MESH)
# ---------------------------------------------------------------------------

proc handleApiIndex(inv: CliInvocation): CommandResult =
  var timer = StageTimer()
  let tArgs = startClock()
  if inv.positionals.len > 0:
    let iss = @[makeIssue("READ001", "read", "api-index accepts no positional arguments.", "Run 'anim api-index [--format md|json|all] --out <dir>'.")]
    return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("api-index", ecBadInput, iss, "none", ""))
  let fmt = if inv.imageFormat.len > 0: inv.imageFormat else: "all"
  if fmt notin ["md", "json", "all"]:
    let iss = @[makeIssue("READ001", "read", "api-index supports --format md, json, or all; got '" & fmt & "'.", "Pass --format md, --format json, or omit --format for both.")]
    return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("api-index", ecBadInput, iss, "none", ""))
  timer.recordStage("validate_args", tArgs)

  var issues: seq[Issue] = @[]
  var manifestPath = ""
  if inv.outDir.len > 0:
    let tPrep = startClock()
    let prep = prepareRunDir(inv.outDir, inv.replaceFlag)
    timer.recordStage("prepare_rundir", tPrep)
    if not prep.ok:
      let iss = @[makeIssue("IO001", "export", prep.err, "Use a fresh --out directory or pass --replace.")]
      return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("api-index", ecBadInput, iss, "none", ""))

  let tGen = startClock()
  let mdStr = if fmt in ["md", "all"]: dslApi.generateLlmApiIndex() else: ""
  let jsonStr = if fmt in ["json", "all"]: dslApi.generateLlmApiIndexJson() & "\n" else: ""
  timer.recordStage("generate_index", tGen)

  let extra = %*{
    "apiIndex": {
      "format": fmt,
      "contractTypes": dslApi.ContractTypeIndex.len,
      "primitives": dslApi.ApiPrimitives.len,
      "diagnostics": dslApi.DiagnosticCatalog.len,
      "mdBytes": mdStr.len,
      "jsonBytes": jsonStr.len
    }
  }

  var code = ecOk
  if inv.outDir.len > 0:
    let tWrite = startClock()
    var artifacts = @["manifest.json", "issues.jsonl", "measurements.json"]
    var m = defaultManifest("api-index", "ok", "cpu", "cpu", partial = false)
    m.options["format"] = %fmt
    if mdStr.len > 0:
      issues.add(writeTextLf(inv.outDir / "LLM_API_INDEX.md", mdStr, "LLM_API_INDEX.md"))
      m.digests["LLM_API_INDEX.md"] = %digest.sha256Hex(mdStr)
      artifacts.add("LLM_API_INDEX.md")
    if jsonStr.len > 0:
      issues.add(writeTextLf(inv.outDir / "llm_api_index.json", jsonStr, "llm_api_index.json"))
      m.digests["llm_api_index.json"] = %digest.sha256Hex(jsonStr)
      artifacts.add("llm_api_index.json")
    code = exitCodeForIssues(issues)
    m.status = if code == ecOk: "ok" else: "failed"
    m.artifacts = artifacts
    issues.add(writeIssuesJsonl(inv.outDir, issues))
    issues.add(writeMeasurementsJson(inv.outDir, timer, countIssues(issues), extra))
    issues.add(writeManifestJson(inv.outDir, m))
    timer.recordStage("write_artifacts", tWrite)
    code = exitCodeForIssues(issues)
    manifestPath = inv.outDir / "manifest.json"

  logStderr("api-index (" & fmt & "): types=" & $dslApi.ContractTypeIndex.len &
    ", primitives=" & $dslApi.ApiPrimitives.len & ", diagnostics=" & $dslApi.DiagnosticCatalog.len)
  CommandResult(exitCode: code, stdoutLine: $buildSummaryJson("api-index", code, issues, "cpu", manifestPath, extra))

proc gpuDeviceInfoToJson(info: gpuPreviewApi.GpuDeviceInfo): JsonNode =
  %*{
    "mode": $info.mode,
    "available": info.available,
    "vendor": info.vendor,
    "renderer": info.renderer,
    "driver": info.driver,
    "glVersion": info.glVersion,
    "glslVersion": info.glslVersion,
    "platform": info.platform,
    "isDiscrete": info.isDiscrete,
    "deviceIndex": info.deviceIndex,
    "candidateCount": info.candidateCount,
    "maxWorkGroupCountX": info.maxWorkGroupCountX,
    "maxWorkGroupCountY": info.maxWorkGroupCountY,
    "maxWorkGroupInvocations": info.maxWorkGroupInvocations,
    "maxSsboBlockSize": info.maxSsboBlockSize
  }

proc handlePreview(inv: CliInvocation): CommandResult =
  var timer = StageTimer()
  let tArgs = startClock()
  if inv.positionals.len != 1:
    let iss = @[makeIssue("READ001", "read", "preview requires exactly 1 scene path argument.", "Run 'anim preview <scene.json> [--frames START:END] [--size 1280x720] [--backend hardware-gl|software-gl] [--style reference|studio-pbr] [--indicator] [--format png|ppm] [--compact] [--contact-sheet] --out <dir>'.")]
    return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("preview", ecBadInput, iss, "none", ""))

  let scenePath = inv.positionals[0]
  let imgFormat = if inv.imageFormat.len > 0: inv.imageFormat else: "png"
  if imgFormat notin ["png", "ppm"]:
    let iss = @[makeIssue("READ001", "read", "preview supports --format png or ppm, got '" & imgFormat & "'.", "Pass --format png or --format ppm.")]
    return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("preview", ecBadInput, iss, "none", ""))

  let styleStr = if inv.style.len > 0: inv.style else: "reference"
  let previewStyle =
    if styleStr in ["studio-pbr", "pbr"]: gpuPreviewApi.psStudioPbr
    else: gpuPreviewApi.psReference

  let reqBackend =
    if inv.backend.len > 0: inv.backend
    elif getEnv("LIBGL_ALWAYS_SOFTWARE", "") == "1": "software-gl"
    else: "hardware-gl"
  let preferHw =
    if reqBackend == "software-gl": false
    elif reqBackend == "hardware-gl": true
    else: inv.preferHwFlag or (getEnv("LIBGL_ALWAYS_SOFTWARE", "") != "1")

  let width = if inv.size.hasValue: inv.size.width else: 1280'i32
  let height = if inv.size.hasValue: inv.size.height else: 720'i32
  timer.recordStage("validate_args", tArgs)

  var manifestPath = ""
  if inv.outDir.len > 0:
    let tPrep = startClock()
    let prep = prepareRunDir(inv.outDir, inv.replaceFlag)
    timer.recordStage("prepare_rundir", tPrep)
    if not prep.ok:
      let iss = @[makeIssue("IO001", "export", prep.err, "Use a fresh --out directory or pass --replace.")]
      return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("preview", ecBadInput, iss, "none", ""))

  if reqBackend == "cpu":
    var issues = @[makeIssue(
      "CAP001", "render",
      "anim preview requires a GPU OpenGL 4.3+ backend (--backend hardware-gl|software-gl); no silent CPU fallback.",
      "Use 'anim render --backend cpu' for the CPU reference renderer, or pass --backend hardware-gl / software-gl."
    )]
    if inv.outDir.len > 0:
      var m = defaultManifest("preview", "failed", reqBackend, "none", partial = false)
      m.inputs["scene"] = %scenePath
      m.artifacts = @["manifest.json", "issues.jsonl", "measurements.json"]
      issues.add(writeIssuesJsonl(inv.outDir, issues))
      issues.add(writeMeasurementsJson(inv.outDir, timer, countIssues(issues)))
      issues.add(writeManifestJson(inv.outDir, m))
      manifestPath = inv.outDir / "manifest.json"
    return CommandResult(exitCode: ecCapability, stdoutLine: $buildSummaryJson("preview", ecCapability, issues, "none", manifestPath))

  let tInit = startClock()
  let sessRep = gpuPreviewApi.initGpuSession(gpuPreviewApi.defaultGpuSessionOptions(preferHardware = preferHw))
  timer.recordStage("gpu_session_init", tInit)
  if protocol.hasErrors(sessRep.issues):
    var issues = sessRep.issues
    let code = exitCodeForIssues(issues)
    if inv.outDir.len > 0:
      var m = defaultManifest("preview", "failed", reqBackend, "none", partial = false)
      m.inputs["scene"] = %scenePath
      m.options["size"] = %($width & "x" & $height)
      m.options["style"] = %($previewStyle)
      m.artifacts = @["manifest.json", "issues.jsonl", "measurements.json"]
      issues.add(writeIssuesJsonl(inv.outDir, issues))
      issues.add(writeMeasurementsJson(inv.outDir, timer, countIssues(issues)))
      issues.add(writeManifestJson(inv.outDir, m))
      manifestPath = inv.outDir / "manifest.json"
    logStderr("preview failed to initialize GPU session: " & issues[0].code & " " & issues[0].message)
    return CommandResult(exitCode: code, stdoutLine: $buildSummaryJson("preview", code, issues, "none", manifestPath))

  var session = sessRep.value
  let deviceInfo = session.device
  let actualBackend = "gl-" & $deviceInfo.mode
  let deviceNode = gpuDeviceInfoToJson(deviceInfo)

  let res = readAndResolveScene(scenePath, inv.profile, timer)
  var issues = res.issues
  var framesRendered = 0
  var partialRun = false
  var startF = 0'i64
  var endF = 0'i64
  var uploadSamplesMs: seq[float64] = @[]
  var gpuExecSamplesMs: seq[float64] = @[]
  var readbackSamplesMs: seq[float64] = @[]
  var totalSamplesMs: seq[float64] = @[]
  var ioSamplesMs: seq[float64] = @[]
  var shaderCacheHits = 0
  let shaderSrc = gpuPreviewApi.emitSceneRaytraceGlsl(previewStyle)
  let shaderDigest = digest.sha256Hex(shaderSrc)

  if res.ok:
    startF = if inv.frameRange.hasValue: inv.frameRange.startFrame else: 0'i64
    endF = if inv.frameRange.hasValue: inv.frameRange.endFrame else: int64(res.plan.shot.frames)
    if startF < 0 or endF > int64(res.plan.shot.frames) or startF >= endF:
      issues.add(makeIssue(
        "TIME002", "sample",
        "Requested frame range " & $startF & ":" & $endF & " is outside shot domain [0, " & $res.plan.shot.frames & ").",
        "Pass --frames start:end with 0 <= start < end <= " & $res.plan.shot.frames & "."
      ))

  if res.ok and not protocol.hasErrors(issues):
    let cpRep = samplerApi.preparePlan(res.plan)
    issues.add(cpRep.issues)
    if not protocol.hasErrors(issues):
      let totalFrames = int(endF - startF)
      uploadSamplesMs = newSeqOfCap[float64](totalFrames)
      gpuExecSamplesMs = newSeqOfCap[float64](totalFrames)
      readbackSamplesMs = newSeqOfCap[float64](totalFrames)
      totalSamplesMs = newSeqOfCap[float64](totalFrames)
      ioSamplesMs = newSeqOfCap[float64](totalFrames)
      var sheetTiles: seq[tuple[label: string, image: Image]] = @[]
      let sheetTargetCount = min(16, totalFrames)
      let sheetStride = if sheetTargetCount > 1: max(1, (totalFrames - 1) div (sheetTargetCount - 1)) else: 1

      if inv.outDir.len > 0:
        try:
          createDir(inv.outDir / "frames")
        except OSError as e:
          issues.add(makeIssue("IO001", "export", "Failed to create frames directory: " & e.msg, "Verify output permissions."))

      let tLoop = startClock()
      if not protocol.hasErrors(issues):
        for f in startF ..< endF:
          let tkRep = clockApi.tickAt(f, res.plan.shot.rate)
          if protocol.hasErrors(tkRep.issues):
            issues.add(tkRep.issues)
            partialRun = framesRendered > 0
            break
          let snapRep = samplerApi.samplePrepared(cpRep.value, tkRep.value)
          if protocol.hasErrors(snapRep.issues):
            issues.add(snapRep.issues)
            partialRun = framesRendered > 0
            break

          let frameRep = gpuPreviewApi.renderFrameGpu(
            session,
            snapRep.value,
            width,
            height,
            res.plan,
            withIndicator = inv.indicatorFlag,
            style = previewStyle
          )
          if protocol.hasErrors(frameRep.issues):
            issues.add(frameRep.issues)
            partialRun = framesRendered > 0
            break

          let fr = frameRep.value
          uploadSamplesMs.add(fr.timing.uploadMs)
          gpuExecSamplesMs.add(fr.timing.gpuExecMs)
          readbackSamplesMs.add(fr.timing.readbackMs)
          totalSamplesMs.add(fr.timing.totalMs)
          if fr.timing.shaderCacheHit:
            inc shaderCacheHits

          if inv.contactSheetFlag and inv.outDir.len > 0 and sheetTiles.len < 16:
            let relIdx = int(f - startF)
            if relIdx == 0 or relIdx == totalFrames - 1 or (relIdx mod sheetStride == 0 and sheetTiles.len < 15):
              sheetTiles.add((label: "f" & align($f, 3, '0'), image: fr.image))

          if inv.outDir.len > 0:
            let stemPath = inv.outDir / "frames" / outputApi.frameStem(int(f))
            let tIo0 = startClock()
            var saveIssues: seq[Issue] = @[]
            if imgFormat == "png":
              saveIssues.add(mediaApi.savePng(fr.image, stemPath & ".png"))
            else:
              saveIssues.add(outputApi.save(fr.image, stemPath & ".ppm"))
            if inv.compactFlag:
              saveIssues.add(mediaApi.saveIdsRle(fr.image, stemPath & ".ids.rle"))
              saveIssues.add(mediaApi.saveDepthZlib(fr.image, stemPath & ".depth.z"))
            else:
              saveIssues.add(outputApi.saveIds(fr.image, stemPath & ".ids"))
              saveIssues.add(outputApi.saveDepth(fr.image, stemPath & ".depth"))
            saveIssues.add(outputApi.saveFrameSidecar(snapRep.value, fr.image.width, fr.image.height, stemPath & ".json"))
            let ioMs = float64(inNanoseconds(startClock() - tIo0)) / 1_000_000.0
            if protocol.hasErrors(saveIssues):
              issues.add(saveIssues)
              partialRun = framesRendered > 0
              break
            ioSamplesMs.add(ioMs)

          inc framesRendered
      timer.recordStage("gpu_preview_render", tLoop)

      if inv.contactSheetFlag and inv.outDir.len > 0 and not protocol.hasErrors(issues) and sheetTiles.len > 0:
        let tSheet = startClock()
        let cols = int32(min(4, sheetTiles.len))
        let tileW = min(320'i32, width)
        let tileH = max(1'i32, int32((int64(tileW) * int64(height)) div int64(width)))
        let sheetRep = mediaApi.buildContactSheet(sheetTiles, cols, tileW, tileH)
        issues.add(sheetRep.issues)
        if not protocol.hasErrors(issues):
          try:
            createDir(inv.outDir / "review")
          except OSError as e:
            issues.add(makeIssue("IO001", "export", "Failed to create review dir: " & e.msg, "Check permissions."))
          if not protocol.hasErrors(issues):
            issues.add(mediaApi.savePng(sheetRep.value, inv.outDir / "review" / "contact_sheet.png"))
        timer.recordStage("contact_sheet", tSheet)

  gpuPreviewApi.destroyGpuSession(session)
  let liveTotal = session.ledger.liveTotal()
  if liveTotal != 0'i32:
    issues.add(makeIssue("GL001", "render", "Persistent GPU preview session leaked " & $liveTotal & " GL/EGL resource(s).", "Inspect src/gpu_preview/gl_session.c cleanup."))

  var code = exitCodeForIssues(issues)
  let extra = %*{
    "preview": {
      "width": width,
      "height": height,
      "style": $previewStyle,
      "indicator": inv.indicatorFlag,
      "startFrame": startF,
      "endFrame": endF,
      "framesRendered": framesRendered,
      "shaderDigest": shaderDigest,
      "shaderCacheHits": shaderCacheHits,
      "liveTotal": liveTotal,
      "device": deviceNode,
      "uploadMs": latencyStatsJson(uploadSamplesMs),
      "gpuExecMs": latencyStatsJson(gpuExecSamplesMs),
      "readbackMs": latencyStatsJson(readbackSamplesMs),
      "totalMs": latencyStatsJson(totalSamplesMs),
      "ioMs": latencyStatsJson(ioSamplesMs)
    }
  }

  if inv.outDir.len > 0:
    let tWrite = startClock()
    var artifacts = @["manifest.json", "issues.jsonl", "measurements.json"]
    var planDigest = ""
    if res.ok and not protocol.hasErrors(issues):
      let planStr = pretty(planToJson(res.plan)) & "\n"
      planDigest = digest.sha256Hex(planStr)
      issues.add(writeTextLf(inv.outDir / "plan.json", planStr, "plan.json"))
      artifacts.add("plan.json")
      if framesRendered > 0:
        artifacts.add("frames/")
      if inv.contactSheetFlag and fileExists(inv.outDir / "review" / "contact_sheet.png"):
        artifacts.add("review/contact_sheet.png")
    code = exitCodeForIssues(issues)
    var m = defaultManifest("preview", if code == ecOk: "ok" else: "failed", reqBackend, actualBackend, partial = partialRun)
    m.profile = inv.profile
    m.inputs["scene"] = %scenePath
    m.options["size"] = %($width & "x" & $height)
    m.options["frames"] = %($startF & ":" & $endF)
    m.options["framesRendered"] = %framesRendered
    m.options["style"] = %($previewStyle)
    m.options["indicator"] = %inv.indicatorFlag
    m.options["format"] = %imgFormat
    m.options["compact"] = %inv.compactFlag
    m.options["contactSheet"] = %inv.contactSheetFlag
    m.device = deviceNode
    if res.inputDigest.len > 0: m.digests[scenePath] = %res.inputDigest
    if planDigest.len > 0: m.digests["plan.json"] = %planDigest
    m.digests["preview.comp"] = %shaderDigest
    m.artifacts = artifacts
    issues.add(writeIssuesJsonl(inv.outDir, issues))
    issues.add(writeMeasurementsJson(inv.outDir, timer, countIssues(issues), extra))
    issues.add(writeManifestJson(inv.outDir, m))
    timer.recordStage("write_artifacts", tWrite)
    code = exitCodeForIssues(issues)
    manifestPath = inv.outDir / "manifest.json"

  logStderr("preview '" & scenePath & "' (" & $framesRendered & "f @ " & $width & "x" & $height &
    ", " & $previewStyle & ", " & deviceInfo.renderer & ", liveTotal=" & $liveTotal & "): status=" &
    (if code == ecOk: "ok" else: "failed"))
  CommandResult(exitCode: code, stdoutLine: $buildSummaryJson("preview", code, issues, actualBackend, manifestPath, extra))

proc buildFieldsSamples1027(): seq[Vec4] =
  result = newSeqOfCap[Vec4](1027)
  for i in 0 ..< 1027:
    let x = -1.6'f32 + float32(i mod 19) * 0.173'f32
    let y = -1.2'f32 + float32((i div 19) mod 13) * 0.191'f32
    let z = -0.8'f32 + float32((i div 247) mod 5) * 0.37'f32
    let t = float32(i mod 17) * 0.13'f32 + 0.05'f32
    result.add([x, y, z, t])

proc handleFields(inv: CliInvocation): CommandResult =
  var timer = StageTimer()
  let tArgs = startClock()
  if inv.positionals.len != 1:
    let iss = @[makeIssue("READ001", "read", "fields requires exactly 1 built-in field name.", "Run 'anim fields <pulsing_disk_gpu|morphing_sculpture|deep_blend_benchmark> [--benchmark] [--backend cpu|gl|hardware-gl|software-gl] [--dump] --out <dir>'.")]
    return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("fields", ecBadInput, iss, "none", ""))

  let rawName = inv.positionals[0]
  let fieldName =
    case rawName
    of "pulsing_disk_gpu", "pulsing-disk": "pulsing_disk_gpu"
    of "morphing_sculpture", "sculpture": "morphing_sculpture"
    of "deep_blend_benchmark", "deep-blend": "deep_blend_benchmark"
    else: ""
  if fieldName.len == 0:
    let iss = @[makeIssue("READ001", "read", "Unknown built-in field '" & rawName & "'.", "Supported: pulsing_disk_gpu, morphing_sculpture, deep_blend_benchmark.")]
    return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("fields", ecBadInput, iss, "none", ""))

  let reqBackend = if inv.backend.len > 0: inv.backend else: "cpu"
  timer.recordStage("validate_args", tArgs)

  var issues: seq[Issue] = @[]
  var manifestPath = ""
  if inv.outDir.len > 0:
    let tPrep = startClock()
    let prep = prepareRunDir(inv.outDir, inv.replaceFlag)
    timer.recordStage("prepare_rundir", tPrep)
    if not prep.ok:
      let iss = @[makeIssue("IO001", "export", prep.err, "Use a fresh --out directory or pass --replace.")]
      return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("fields", ecBadInput, iss, "none", ""))

  when not defined(animWithGl):
    if reqBackend != "cpu":
      issues.add(makeIssue(
        "CAP001", "kernel",
        "Fields backend '" & reqBackend & "' is disabled in --core build (compiled without -d:animWithGl); no silent CPU fallback.",
        "Rebuild with './build.sh --full' for GL compute dispatch, or pass --backend cpu.",
        subject = fieldName
      ))
      if inv.outDir.len > 0:
        var m = defaultManifest("fields", "failed", reqBackend, "none", partial = false)
        m.inputs["field"] = %fieldName
        m.artifacts = @["manifest.json", "issues.jsonl", "measurements.json"]
        issues.add(writeIssuesJsonl(inv.outDir, issues))
        issues.add(writeMeasurementsJson(inv.outDir, timer, countIssues(issues)))
        issues.add(writeManifestJson(inv.outDir, m))
        manifestPath = inv.outDir / "manifest.json"
      return CommandResult(exitCode: ecCapability, stdoutLine: $buildSummaryJson("fields", ecCapability, issues, "none", manifestPath))

  let tBuild = startClock()
  let rawGraph =
    case fieldName
    of "pulsing_disk_gpu": fieldsApi.pulsingDiskGpu()
    of "morphing_sculpture": fieldsApi.morphingSculptureRaw()
    else: fieldsApi.deepBlendBenchmarkRaw()
  let optRep = fieldsApi.optimizeFieldWithStats(rawGraph)
  issues.add(optRep.issues)
  let fieldGraph = if not protocol.hasErrors(issues): optRep.value.graph else: rawGraph
  let optStats = optRep.value.stats
  timer.recordStage("build_and_optimize", tBuild)

  let tLower = startClock()
  let shaderRep = fieldsApi.lowerField(fieldGraph)
  issues.add(shaderRep.issues)
  timer.recordStage("lower_glsl", tLower)

  let graphText = fieldsApi.dumpFieldGraph(fieldGraph)
  let shaderGlsl = if shaderRep.value.glsl.len > 0: shaderRep.value.glsl else: ""
  let shaderDigest = digest.sha256Hex(shaderGlsl)

  let samples = buildFieldsSamples1027()
  var cpuJets: seq[fieldsApi.FieldJet] = @[]
  if not protocol.hasErrors(issues):
    let tCpu = startClock()
    let cpuRep = fieldsApi.evalForwardBatch(fieldGraph, samples)
    timer.recordStage("eval_cpu", tCpu)
    issues.add(cpuRep.issues)
    if not protocol.hasErrors(issues):
      cpuJets = cpuRep.value

  var actualBackend = "cpu"
  var deviceNode = newJObject()
  var glMaxErr = 0.0
  var glResourceLeaks = 0'i32
  let preferHw =
    if reqBackend == "hardware-gl": true
    elif reqBackend == "software-gl": false
    else: inv.preferHwFlag or (getEnv("LIBGL_ALWAYS_SOFTWARE", "") == "0")

  when defined(animWithGl):
    if reqBackend != "cpu" and not protocol.hasErrors(issues):
      let tDisp = startClock()
      var ledger: deviceApi.ResourceCounters
      let dRep = fieldsApi.dispatchField(fieldGraph, samples, preferHardware = preferHw, ledger = ledger)
      timer.recordStage("gl_dispatch", tDisp)
      issues.add(dRep.issues)
      if not protocol.hasErrors(issues):
        deviceNode = deviceInfoToJson(dRep.value.device)
        actualBackend = "gl-" & $dRep.value.device.mode
        let glJets = dRep.value.jets
        for i in 0 ..< min(glJets.len, cpuJets.len):
          let dv = abs(float64(glJets[i].value) - float64(cpuJets[i].value))
          if dv > glMaxErr: glMaxErr = dv
          if not cpuJets[i].derivUndefined:
            for lane in 0 .. 3:
              let dd = abs(float64(glJets[i].d[lane]) - float64(cpuJets[i].d[lane]))
              if dd > glMaxErr: glMaxErr = dd
              let tol = 2e-5 + 3e-6 * abs(float64(cpuJets[i].d[lane]))
              if dd > tol:
                issues.add(makeIssue("NUM001", "kernel",
                  "GL vs CPU field gradient mismatch at sample " & $i & " lane " & $lane & ": err=" & $dd & " > tol=" & $tol,
                  "Inspect GLSL lowering in src/fields/glsl.nim.", subject = fieldName))
                break
            if protocol.hasErrors(issues): break
      glResourceLeaks = ledger.liveTotal()
      if glResourceLeaks != 0'i32:
        issues.add(makeIssue("GL001", "render", "Fields GL dispatch leaked " & $glResourceLeaks & " resources.", "Inspect device cleanup.", subject = fieldName))

  var expMd = ""
  var expRowsArr = newJArray()
  if inv.benchmarkFlag and not protocol.hasErrors(issues):
    let tBench = startClock()
    let benchRep = fieldsApi.runDiffExperiment(fieldGraph, samples, preferHardware = preferHw)
    timer.recordStage("diff_experiment", tBench)
    issues.add(benchRep.issues)
    if not protocol.hasErrors(issues):
      expMd = fieldsApi.formatExperimentTable(benchRep.value)
      for r in benchRep.value.rows:
        expRowsArr.add(%*{
          "method": $r.methodKind,
          "buildMs": r.buildMs,
          "instrCount": r.instrCount,
          "tempPressure": r.tempPressure,
          "cpuEvalMs": r.cpuEvalMs,
          "gpuDispatchMs": r.gpuDispatchMs,
          "gpuExecuted": r.gpuExecuted,
          "gpuRenderer": r.gpuRenderer,
          "maxValErr": r.maxValErr,
          "maxNormalErr": r.maxNormalErr,
          "samples": r.samples
        })

  var code = exitCodeForIssues(issues)
  let extra = %*{
    "fields": {
      "id": fieldName,
      "class": $fieldGraph.class,
      "originalOps": optStats.originalOps,
      "optimizedOps": optStats.optimizedOps,
      "cseMerges": optStats.cseMerges,
      "constFolds": optStats.constFolds,
      "deadPruned": optStats.deadPruned,
      "samples": samples.len,
      "shaderBytes": shaderGlsl.len,
      "shaderDigest": shaderDigest,
      "glExecuted": actualBackend != "cpu",
      "glMaxErr": glMaxErr,
      "glResourceLeaks": glResourceLeaks,
      "experimentRows": expRowsArr
    }
  }

  if inv.outDir.len > 0:
    let tWrite = startClock()
    var artifacts = @["manifest.json", "issues.jsonl", "measurements.json"]
    if inv.dumpFlag or true:
      issues.add(writeTextLf(inv.outDir / "fields" / "graph.txt", graphText, "fields/graph.txt"))
      artifacts.add("fields/graph.txt")
      if shaderGlsl.len > 0:
        issues.add(writeTextLf(inv.outDir / "fields" / "shader.comp", shaderGlsl, "fields/shader.comp"))
        artifacts.add("fields/shader.comp")
    if expMd.len > 0:
      issues.add(writeTextLf(inv.outDir / "fields" / "experiment.md", expMd, "fields/experiment.md"))
      artifacts.add("fields/experiment.md")
    code = exitCodeForIssues(issues)
    var m = defaultManifest("fields", if code == ecOk: "ok" else: "failed", reqBackend, actualBackend, partial = false)
    m.inputs["field"] = %fieldName
    m.options["benchmark"] = %inv.benchmarkFlag
    m.options["dump"] = %inv.dumpFlag
    m.device = deviceNode
    m.digests["fields/graph.txt"] = %digest.sha256Hex(graphText)
    m.digests["fields/shader.comp"] = %shaderDigest
    if expMd.len > 0: m.digests["fields/experiment.md"] = %digest.sha256Hex(expMd)
    m.artifacts = artifacts
    issues.add(writeIssuesJsonl(inv.outDir, issues))
    issues.add(writeMeasurementsJson(inv.outDir, timer, countIssues(issues), extra))
    issues.add(writeManifestJson(inv.outDir, m))
    timer.recordStage("write_artifacts", tWrite)
    code = exitCodeForIssues(issues)
    manifestPath = inv.outDir / "manifest.json"

  logStderr("fields '" & fieldName & "' (" & actualBackend & "): ops=" & $optStats.originalOps & "->" & $optStats.optimizedOps &
    ", cse=" & $optStats.cseMerges & ", status=" & (if code == ecOk: "ok" else: "failed"))
  CommandResult(exitCode: code, stdoutLine: $buildSummaryJson("fields", code, issues, actualBackend, manifestPath, extra))

proc handleMesh(inv: CliInvocation): CommandResult =
  var timer = StageTimer()
  let tArgs = startClock()
  if inv.positionals.len > 0:
    let iss = @[makeIssue("READ001", "read", "mesh accepts no positional arguments.", "Run 'anim mesh [--size WxH] --out <dir>'.")]
    return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("mesh", ecBadInput, iss, "none", ""))
  let width = if inv.size.hasValue: inv.size.width else: 640'i32
  let height = if inv.size.hasValue: inv.size.height else: 360'i32
  timer.recordStage("validate_args", tArgs)

  var issues: seq[Issue] = @[]
  var manifestPath = ""
  if inv.outDir.len > 0:
    let tPrep = startClock()
    let prep = prepareRunDir(inv.outDir, inv.replaceFlag)
    timer.recordStage("prepare_rundir", tPrep)
    if not prep.ok:
      let iss = @[makeIssue("IO001", "export", prep.err, "Use a fresh --out directory or pass --replace.")]
      return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson("mesh", ecBadInput, iss, "none", ""))

  let tGeom = startClock()
  let floorMesh = meshApi.makeBoxMesh("studio_floor", [8.0'f32, 0.1'f32, 8.0'f32])
  let gantryMesh = meshApi.makeGantryHeadMesh("gantry_head", [0.85'f32, 0.34'f32, 0.72'f32], 0.04'f32)
  let sphereMesh = meshApi.makeUvSphereMesh("copper_sphere", 0.42'f32, 36, 24)
  let torusMesh = meshApi.makeTorusMesh("orange_torus", 0.48'f32, 0.15'f32, 40, 20)
  let cylMesh = meshApi.makeCylinderMesh("steel_pedestal", 0.34'f32, 0.52'f32, 32)
  let allMeshes = [floorMesh, gantryMesh, sphereMesh, torusMesh, cylMesh]
  for m in allMeshes:
    issues.add(meshApi.validateMesh(m))

  let floorBvh = meshApi.buildBvh(floorMesh)
  let gantryBvh = meshApi.buildBvh(gantryMesh)
  let sphereBvh = meshApi.buildBvh(sphereMesh)
  let torusBvh = meshApi.buildBvh(torusMesh)
  let cylBvh = meshApi.buildBvh(cylMesh)
  timer.recordStage("build_meshes_and_bvh", tGeom)

  # BVH vs Brute-Force exact parity & speedup benchmark on torusMesh (1,600 triangles)
  let tBvhBench = startClock()
  var benchRays: seq[tuple[o, d: Vec3]] = @[]
  for iy in 0 ..< 16:
    for ix in 0 ..< 32:
      let u = -0.75'f32 + 1.5'f32 * (float32(ix) / 31.0'f32)
      let v = -0.35'f32 + 0.7'f32 * (float32(iy) / 15.0'f32)
      benchRays.add((o: [u, v, 2.5'f32], d: [0.0'f32, 0.0'f32, -1.0'f32]))
  var bvhHits = newSeq[meshApi.MeshHit](benchRays.len)
  var bfHits = newSeq[meshApi.MeshHit](benchRays.len)
  let tb0 = startClock()
  for i, r in benchRays:
    bvhHits[i] = meshApi.intersectBvh(torusBvh, torusMesh, r.o, r.d)
  let bvhMs = float64(inNanoseconds(startClock() - tb0)) / 1_000_000.0
  let tbf0 = startClock()
  for i, r in benchRays:
    bfHits[i] = meshApi.intersectBruteForce(torusMesh, r.o, r.d)
  let bfMs = float64(inNanoseconds(startClock() - tbf0)) / 1_000_000.0
  var bvhParityMismatches = 0
  var bvhHitCount = 0
  for i in 0 ..< benchRays.len:
    if bvhHits[i].hit: inc bvhHitCount
    if bvhHits[i].hit != bfHits[i].hit or bvhHits[i].triIndex != bfHits[i].triIndex or
       (bvhHits[i].hit and abs(bvhHits[i].t - bfHits[i].t) > 1e-9):
      inc bvhParityMismatches
  let bvhSpeedup = if bvhMs > 1e-6: bfMs / bvhMs else: 0.0
  if bvhParityMismatches > 0:
    issues.add(makeIssue("NUM001", "inspect", "BVH vs brute-force parity mismatches: " & $bvhParityMismatches, "Inspect src/mesh/bvh.nim."))
  timer.recordStage("bvh_benchmark", tBvhBench)

  # glTF 2.0 round-trip export & import
  let tGltf = startClock()
  let torusRotRep = meshApi.quatFromAxisAngle([1.0'f32, 0.25'f32, 0.0'f32], 0.85'f64)
  issues.add(torusRotRep.issues)
  let torusQuat = if torusRotRep.issues.len == 0: torusRotRep.value else: meshApi.quatIdentity()
  let gantryRotRep = meshApi.quatFromAxisAngle([0.0'f32, 1.0'f32, 0.0'f32], -0.35'f64)
  issues.add(gantryRotRep.issues)
  let gantryQuat = if gantryRotRep.issues.len == 0: gantryRotRep.value else: meshApi.quatIdentity()

  let gltfAsset = meshApi.GltfAsset(
    generator: "nim_animation.g5_mesh",
    license: "CC0-1.0",
    meshes: @[floorMesh, gantryMesh, sphereMesh, torusMesh, cylMesh],
    materials: @[
      meshApi.GltfMaterial(name: "studio_floor", baseColorFactor: [0.14'f32, 0.16'f32, 0.20'f32, 1.0'f32], metallicFactor: 0.0'f32, roughnessFactor: 0.65'f32),
      meshApi.GltfMaterial(name: "anodized_teal", baseColorFactor: [0.10'f32, 0.62'f32, 0.66'f32, 1.0'f32], metallicFactor: 0.85'f32, roughnessFactor: 0.26'f32),
      meshApi.GltfMaterial(name: "brushed_copper", baseColorFactor: [0.92'f32, 0.56'f32, 0.36'f32, 1.0'f32], metallicFactor: 0.92'f32, roughnessFactor: 0.22'f32),
      meshApi.GltfMaterial(name: "ceramic_orange", baseColorFactor: [0.92'f32, 0.30'f32, 0.05'f32, 1.0'f32], metallicFactor: 0.05'f32, roughnessFactor: 0.18'f32),
      meshApi.GltfMaterial(name: "matte_steel", baseColorFactor: [0.58'f32, 0.62'f32, 0.68'f32, 1.0'f32], metallicFactor: 0.72'f32, roughnessFactor: 0.42'f32)
    ],
    nodes: @[
      meshApi.GltfNode(name: "floor_node", meshIndex: 0, parentIndex: -1, translation: [0.0'f32, -0.05'f32, 0.0'f32], rotation: meshApi.quatIdentity(), scale: [1.0'f32, 1.0'f32, 1.0'f32]),
      meshApi.GltfNode(name: "gantry_node", meshIndex: 1, parentIndex: -1, translation: [0.0'f32, 1.28'f32, 0.0'f32], rotation: gantryQuat, scale: [1.0'f32, 1.0'f32, 1.0'f32]),
      meshApi.GltfNode(name: "sphere_node", meshIndex: 2, parentIndex: -1, translation: [-0.95'f32, 0.42'f32, 0.25'f32], rotation: meshApi.quatIdentity(), scale: [1.0'f32, 1.0'f32, 1.0'f32]),
      meshApi.GltfNode(name: "torus_node", meshIndex: 3, parentIndex: -1, translation: [0.95'f32, 0.56'f32, 0.15'f32], rotation: torusQuat, scale: [1.0'f32, 1.0'f32, 1.0'f32]),
      meshApi.GltfNode(name: "pedestal_node", meshIndex: 4, parentIndex: -1, translation: [0.0'f32, 0.26'f32, 0.0'f32], rotation: meshApi.quatIdentity(), scale: [1.0'f32, 1.0'f32, 1.0'f32])
    ],
    rootNodes: @[0'i32, 1'i32, 2'i32, 3'i32, 4'i32]
  )
  let expRep = meshApi.exportGltfJson(gltfAsset)
  issues.add(expRep.issues)
  var gltfJsonStr = ""
  var gltfRoundTripOk = false
  if not protocol.hasErrors(issues):
    gltfJsonStr = expRep.value & "\n"
    let impRep = meshApi.importGltfJson(expRep.value, "mesh/scene.gltf")
    issues.add(impRep.issues)
    if not protocol.hasErrors(issues):
      gltfRoundTripOk = impRep.value.meshes.len == gltfAsset.meshes.len and
        impRep.value.nodes.len == gltfAsset.nodes.len
      if not gltfRoundTripOk:
        issues.add(makeIssue("READ001", "read", "glTF round-trip mesh/node count mismatch.", "Inspect src/mesh/gltf.nim."))
  timer.recordStage("gltf_roundtrip", tGltf)

  # Analytic two-link IK verification
  let tIk = startClock()
  let ikReachRep = meshApi.solveTwoLinkIk([0.0'f32, 0.0'f32, 0.0'f32], [0.95'f32, 0.55'f32, 0.15'f32], [0.0'f32, 1.0'f32, 0.0'f32], 0.8'f64, 0.7'f64)
  let ikClampRep = meshApi.solveTwoLinkIk([0.0'f32, 0.0'f32, 0.0'f32], [2.5'f32, 0.0'f32, 0.0'f32], [0.0'f32, 1.0'f32, 0.0'f32], 0.8'f64, 0.7'f64)
  issues.add(ikReachRep.issues)
  issues.add(ikClampRep.issues)
  let ikResidualM = if ikReachRep.issues.len == 0: ikReachRep.value.residualDistM else: -1.0
  let ikClampResidualM = if ikClampRep.issues.len == 0: ikClampRep.value.residualDistM else: -1.0
  if ikReachRep.issues.len == 0 and (ikReachRep.value.status != meshApi.ikReached or ikResidualM > 1e-6):
    issues.add(makeIssue("NUM001", "sample", "Two-link IK reachable target failed with residual " & $ikResidualM, "Inspect src/mesh/rig.nim."))
  timer.recordStage("two_link_ik", tIk)

  # GGX PBR showcase render (640x360 default)
  let tPbr = startClock()
  var pbrImg: Image
  var pbrRenderMs = 0.0
  if not protocol.hasErrors(issues):
    let camRep = mathApi.makeCamera(
      mathApi.worldPoint(0.0'f32, 1.85'f32, 3.65'f32),
      mathApi.worldPoint(0.0'f32, 0.62'f32, 0.0'f32),
      mathApi.worldDirection(0.0'f32, 1.0'f32, 0.0'f32),
      mathApi.radians(0.60'f32),
      mathApi.metres(0.1'f32),
      mathApi.metres(30.0'f32)
    )
    issues.add(camRep.issues)
    if not protocol.hasErrors(issues):
      let pbrInstances = @[
        meshApi.PbrMeshInstance(
          id: Id("studio_floor"), mesh: floorMesh, bvh: floorBvh,
          toWorld: meshApi.composeTrs[Local, World]([0.0'f32, -0.05'f32, 0.0'f32], meshApi.quatIdentity()),
          material: meshApi.defaultPbrMaterial([0.14'f32, 0.16'f32, 0.20'f32], metallic = 0.0'f32, roughness = 0.65'f32)
        ),
        meshApi.PbrMeshInstance(
          id: Id("gantry_head"), mesh: gantryMesh, bvh: gantryBvh,
          toWorld: meshApi.composeTrs[Local, World]([0.0'f32, 1.28'f32, 0.0'f32], gantryQuat),
          material: meshApi.defaultPbrMaterial([0.10'f32, 0.62'f32, 0.66'f32], metallic = 0.85'f32, roughness = 0.26'f32)
        ),
        meshApi.PbrMeshInstance(
          id: Id("copper_sphere"), mesh: sphereMesh, bvh: sphereBvh,
          toWorld: meshApi.composeTrs[Local, World]([-0.95'f32, 0.42'f32, 0.25'f32], meshApi.quatIdentity()),
          material: meshApi.defaultPbrMaterial([0.92'f32, 0.56'f32, 0.36'f32], metallic = 0.92'f32, roughness = 0.22'f32)
        ),
        meshApi.PbrMeshInstance(
          id: Id("orange_torus"), mesh: torusMesh, bvh: torusBvh,
          toWorld: meshApi.composeTrs[Local, World]([0.95'f32, 0.56'f32, 0.15'f32], torusQuat),
          material: meshApi.defaultPbrMaterial([0.92'f32, 0.30'f32, 0.05'f32], metallic = 0.05'f32, roughness = 0.18'f32)
        ),
        meshApi.PbrMeshInstance(
          id: Id("steel_pedestal"), mesh: cylMesh, bvh: cylBvh,
          toWorld: meshApi.composeTrs[Local, World]([0.0'f32, 0.26'f32, 0.0'f32], meshApi.quatIdentity()),
          material: meshApi.defaultPbrMaterial([0.58'f32, 0.62'f32, 0.68'f32], metallic = 0.72'f32, roughness = 0.42'f32)
        )
      ]
      let lights = @[
        meshApi.DirectionalLight(direction: [-3.0'f32, 5.0'f32, 4.0'f32], radiance: [3.8'f32, 3.6'f32, 3.3'f32]),
        meshApi.DirectionalLight(direction: [4.0'f32, 2.2'f32, 2.5'f32], radiance: [1.4'f32, 1.7'f32, 2.2'f32]),
        meshApi.DirectionalLight(direction: [0.0'f32, 3.0'f32, -4.0'f32], radiance: [1.6'f32, 1.8'f32, 2.1'f32])
      ]
      let tp0 = startClock()
      let pbrRep = meshApi.renderPbrScene(
        camRep.value, pbrInstances, lights, width, height,
        ambientRadiance = [0.16'f32, 0.20'f32, 0.26'f32],
        bgColor = [0.035'f32, 0.048'f32, 0.075'f32],
        exposure = 1.15'f32
      )
      pbrRenderMs = float64(inNanoseconds(startClock() - tp0)) / 1_000_000.0
      issues.add(pbrRep.issues)
      if not protocol.hasErrors(issues):
        pbrImg = pbrRep.value.displayImage
  timer.recordStage("pbr_render", tPbr)

  var totalTris = 0
  for m in allMeshes: totalTris += m.indices.len div 3
  let meshReportJson = %*{
    "version": ProtocolVersion,
    "meshes": allMeshes.len,
    "totalTriangles": totalTris,
    "bvhBenchmark": {
      "triangles": torusMesh.indices.len div 3,
      "rays": benchRays.len,
      "hits": bvhHitCount,
      "parityMismatches": bvhParityMismatches,
      "bvhMs": bvhMs,
      "bruteForceMs": bfMs,
      "speedup": bvhSpeedup
    },
    "gltf": {
      "roundTripOk": gltfRoundTripOk,
      "jsonBytes": gltfJsonStr.len
    },
    "ik": {
      "reachableStatus": $ikReachRep.value.status,
      "reachableResidualM": ikResidualM,
      "clampedStatus": $ikClampRep.value.status,
      "clampedResidualM": ikClampResidualM
    },
    "pbrRender": {
      "width": width,
      "height": height,
      "renderMs": pbrRenderMs
    }
  }
  var code = exitCodeForIssues(issues)
  let extra = %*{"mesh": meshReportJson}

  if inv.outDir.len > 0:
    let tWrite = startClock()
    var artifacts = @["manifest.json", "issues.jsonl", "measurements.json", "mesh/mesh_report.json"]
    let repStr = pretty(meshReportJson) & "\n"
    issues.add(writeTextLf(inv.outDir / "mesh" / "mesh_report.json", repStr, "mesh/mesh_report.json"))
    if gltfJsonStr.len > 0:
      issues.add(writeTextLf(inv.outDir / "mesh" / "scene.gltf", gltfJsonStr, "mesh/scene.gltf"))
      artifacts.add("mesh/scene.gltf")
    if pbrImg.width > 0 and pbrImg.height > 0:
      issues.add(mediaApi.savePng(pbrImg, inv.outDir / "mesh" / "pbr_showcase.png"))
      artifacts.add("mesh/pbr_showcase.png")
    code = exitCodeForIssues(issues)
    var m = defaultManifest("mesh", if code == ecOk: "ok" else: "failed", "cpu", "cpu", partial = false)
    m.options["size"] = %($width & "x" & $height)
    m.digests["mesh/mesh_report.json"] = %digest.sha256Hex(repStr)
    if gltfJsonStr.len > 0: m.digests["mesh/scene.gltf"] = %digest.sha256Hex(gltfJsonStr)
    m.artifacts = artifacts
    issues.add(writeIssuesJsonl(inv.outDir, issues))
    issues.add(writeMeasurementsJson(inv.outDir, timer, countIssues(issues), extra))
    issues.add(writeManifestJson(inv.outDir, m))
    timer.recordStage("write_artifacts", tWrite)
    code = exitCodeForIssues(issues)
    manifestPath = inv.outDir / "manifest.json"

  logStderr("mesh: tris=" & $totalTris & ", bvhSpeedup=" & formatFloat(bvhSpeedup, ffDecimal, 1) &
    "x, gltfOk=" & $gltfRoundTripOk & ", pbrMs=" & formatFloat(pbrRenderMs, ffDecimal, 1))
  CommandResult(exitCode: code, stdoutLine: $buildSummaryJson("mesh", code, issues, "cpu", manifestPath, extra))

# ---------------------------------------------------------------------------
# Entrypoint Dispatch
# ---------------------------------------------------------------------------

proc executeCli*(args: seq[string]): CommandResult =
  let parsed = parseArgs(args)
  if not parsed.ok:
    logStderr("bad invocation: " & parsed.err)
    let iss = @[makeIssue("READ001", "read", parsed.err, "Run 'anim --help' for usage.")]
    let cmd = if parsed.inv.command.len > 0: parsed.inv.command else: "unknown"
    return CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson(cmd, ecBadInput, iss, "none", ""))

  if parsed.inv.helpFlag:
    stderr.write(usageText())
    return CommandResult(exitCode: ecOk, stdoutLine: $buildSummaryJson("help", ecOk, @[], "none", ""))

  case parsed.inv.command
  of "doctor":
    handleDoctor(parsed.inv)
  of "check":
    handleCheckOrPlan(parsed.inv, emitPlanFile = false)
  of "plan":
    handleCheckOrPlan(parsed.inv, emitPlanFile = true)
  of "sample":
    handleSample(parsed.inv)
  of "render":
    handleRender(parsed.inv)
  of "inspect":
    handleInspect(parsed.inv)
  of "compare":
    handleCompare(parsed.inv)
  of "kernel":
    handleKernel(parsed.inv)
  of "cache":
    handleCache(parsed.inv)
  of "eval":
    handleEval(parsed.inv)
  of "api-index":
    handleApiIndex(parsed.inv)
  of "preview":
    handlePreview(parsed.inv)
  of "fields":
    handleFields(parsed.inv)
  of "mesh":
    handleMesh(parsed.inv)
  else:
    let iss = @[makeIssue("READ001", "read", "Unknown command: " & parsed.inv.command, "Run 'anim --help'.")]
    CommandResult(exitCode: ecBadInput, stdoutLine: $buildSummaryJson(parsed.inv.command, ecBadInput, iss, "none", ""))
