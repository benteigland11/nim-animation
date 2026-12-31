## 5-Line Universal Scene CLI (`sculpt/scene_cli`).
##
## Import: `import sculpt/scene_cli` (builds on `compose`, `preflight`, `studio_pipeline`, `aov_comp`).
## Replaces 100+ lines of copy-pasted flag parsing and mode dispatch in every scene with one call.
##
## Grammar & API:
## - Flags: `--inspect`, `--clay`, `--playblast`, `--arcs`, `--scout`, `--light-sweep`, `--aov`, `--render`,
##   `--frames=0,24,48`, `--start=0`, `--end=120` (half-open `[start, end)`), `--width=1280`,
##   `--height=720`, `--spp=8`, `--slices=1`, `--grade=neutral|dusk|cinema|alpine`, `--out=dir`,
##   `--fps=24`, `--linear`/`--no-linear`, `--json`
## - Types: `SceneCliMode` (`scmRender`, `scmInspect`, `scmPlayblast`, `scmScout`, `scmLightSweep`, `scmAov`), `SceneCliArgs`
## - Procs: `parseSceneCliArgs(args = commandLineParams())`, `resolveCompGrade(name, fallback)`,
##   `runSceneCli(sc, defaultFrames = [0], arcs = @[], defaultGrade = defaultCompGrade(), defaultOutDir = "build/scene_out", fps = 24)`
##
## Quick example:
##   import sculpt/[compose, scene_cli]
##   proc buildScene(): ComposedScene =
##     composeScene("salon"):
##       look lookGoldenHourSalon()
##       set: yard size = 12.0
##       hero: vessel "mug", at = (0.0, 0.78, 0.0)
##       cameras: cut "wide", at = secs(0.0), eye = (0.0, 1.2, 2.2), aim = (0.0, 0.8, 0.0), mm = 35
##   when isMainModule:
##     var sc = buildScene()
##     runSceneCli(sc, defaultFrames = [0, 24], defaultOutDir = "build/salon")

import std/[cpuinfo, json, math, monotimes, os, strutils, times]
import ./[compose, preflight, studio_pipeline, aov_comp, clay, clayclothes]
from std/osproc import execCmdEx, quoteShell
import ./denoise as oidn
when defined(sculptDevelopment) and defined(animWithGl):
  import ./gpu_trace
  import ../clock/api as clock

export studio_pipeline.MotionArcPoint,
       aov_comp.CompGrade, aov_comp.defaultCompGrade, aov_comp.gradeNeutral,
       aov_comp.gradeDeepDusk, aov_comp.gradeHighContrastCinema, aov_comp.gradeAlpineCrisp

type
  SceneCliMode* = enum
    scmRender
    scmInspect
    scmPlayblast
    scmClay
    scmScout
    scmLightSweep
    scmAov
    scmCues

  SceneCliArgs* = object
    mode*: SceneCliMode
    hasExplicitMode*: bool
    inspect*, playblast*, clay*, arcs*, scout*, lightSweep*, aov*, render*, cues*: bool
    frames*: seq[int]
    hasFrames*: bool
    startFrame*, endFrame*: int
    hasStart*, hasEnd*: bool
    width*, height*, spp*, slices*, fps*, workers*: int
    hasWidth*, hasHeight*, hasSpp*, hasSlices*, hasFps*, hasWorkers*: bool
    grade*: string
    outDir*: string
    cuesPath*: string
    writeLinear*: bool
    asJson*: bool
    useCpu*: bool  ## "--cpu": render on the CPU instead of the GPU

# ---------------------------------------------------------------------------
# Internal Helpers
# ---------------------------------------------------------------------------

func evenAspectHeight(width: int): int {.inline.} =
  let raw = max(64, (width * 9 + 8) div 16)
  if (raw and 1) != 0: raw + 1 else: raw

proc parseFrameList(raw: string): seq[int] =
  for tok in raw.split(','):
    let s = tok.strip()
    if s.len == 0:
      continue
    let f = parseInt(s)
    if f < 0:
      raise newException(ValueError, "Frame index must be >= 0, got " & $f)
    result.add f
  if result.len == 0:
    raise newException(ValueError, "--frames requires at least one non-negative frame index")

proc imageToAovBundle(img: Image): AovBundle =
  let w = int(img.width)
  let h = int(img.height)
  let n = w * h
  result = AovBundle(
    width: w,
    height: h,
    beauty: newSeq[Vec3](n),
    depth: newSeq[float32](n),
    pieceId: newSeq[int32](n),
    farSkyDepthM: DefaultFarSkyDepthM,
  )
  for i in 0 ..< n:
    let c = img.rgba[i]
    result.beauty[i] = [
      (if isFinite(c[0]) and c[0] > 0.0'f32: c[0] else: 0.0'f32),
      (if isFinite(c[1]) and c[1] > 0.0'f32: c[1] else: 0.0'f32),
      (if isFinite(c[2]) and c[2] > 0.0'f32: c[2] else: 0.0'f32),
    ]
    let lbl = if i < img.labels.len: img.labels[i] else: 0'u32
    let d = if i < img.depthM.len: img.depthM[i] else: 0.0'f32
    if lbl == 0'u32 or d <= 0.0'f32 or not isFinite(d):
      result.depth[i] = DefaultFarSkyDepthM
      result.pieceId[i] = -1'i32
    else:
      result.depth[i] = d
      result.pieceId[i] = int32(lbl) - 1'i32

# ---------------------------------------------------------------------------
# 1. Argument Parser & Grade Resolution
# ---------------------------------------------------------------------------

proc resolveCompGrade*(
    name: string,
    fallback = defaultCompGrade(),
    customGrades: openArray[(string, CompGrade)] = @[]
): CompGrade =
  ## Resolve a named `--grade` preset (`neutral`, `dusk`, `cinema`, `alpine`, `none`/`raw`/`off`,
  ## or any scene-supplied entry in `customGrades`) or return `fallback`.
  let norm = name.toLowerAscii().strip()
  for (gName, gVal) in customGrades:
    if gName.toLowerAscii().strip() == norm and norm.len > 0:
      return gVal
  case norm
  of "", "default": fallback
  of "none", "raw", "off": gradeNeutral()
  of "neutral": gradeNeutral()
  of "dusk": gradeDeepDusk()
  of "cinema": gradeHighContrastCinema()
  of "alpine": gradeAlpineCrisp()
  else:
    raise newException(ValueError, "Unknown --grade preset `" & name & "` (expected neutral|dusk|cinema|alpine|none)")

func isGradeDisabled*(name: string): bool {.inline.} =
  name.toLowerAscii().strip() in ["none", "raw", "off"]

proc parseSceneCliArgs*(
    args: openArray[string] = commandLineParams(),
    customGrades: openArray[(string, CompGrade)] = @[]
): SceneCliArgs =
  ## Parse standard Sculpt scene flags (`--inspect`, `--clay`, `--playblast`, `--arcs`, `--scout`,
  ## `--light-sweep`, `--aov`, `--render`, `--cues[=path]`, `--frames`, `--start`, `--end`,
  ## `--width`, `--height`, `--spp`, `--slices`, `--workers`, `--grade`, `--out`, `--fps`,
  ## `--linear`/`--no-linear`, `--json`).
  result = SceneCliArgs(
    mode: scmRender,
    width: 1280,
    height: 720,
    spp: 8,
    slices: 1,
    fps: 24,
    workers: 0,
    writeLinear: true,
  )

  var i = 0
  while i < args.len:
    let raw = args[i]
    if not raw.startsWith("--"):
      inc i
      continue

    var key, val: string
    var hasEq = false
    let eqPos = raw.find('=')
    if eqPos >= 0:
      key = raw[2 ..< eqPos].toLowerAscii()
      val = raw[eqPos + 1 .. ^1]
      hasEq = true
    else:
      key = raw[2 .. ^1].toLowerAscii()

    template takeVal(flagName: string): string =
      if hasEq:
        val
      elif i + 1 < args.len:
        inc i
        args[i]
      else:
        raise newException(ValueError, "Flag --" & flagName & " requires a value")

    case key
    of "inspect":
      result.inspect = true
      result.hasExplicitMode = true
    of "playblast":
      result.playblast = true
      result.hasExplicitMode = true
    of "clay":
      result.clay = true
      result.hasExplicitMode = true
    of "arcs":
      result.arcs = true
    of "scout":
      result.scout = true
      result.hasExplicitMode = true
    of "light-sweep", "lightsweep":
      result.lightSweep = true
      result.hasExplicitMode = true
    of "aov":
      result.aov = true
      result.hasExplicitMode = true
    of "render":
      result.render = true
      result.hasExplicitMode = true
    of "cues":
      result.cues = true
      result.hasExplicitMode = true
      if hasEq:
        result.cuesPath = val.strip()
    of "linear", "write-lin", "writelin":
      result.writeLinear = true
    of "no-linear":
      result.writeLinear = false
    of "json":
      result.asJson = true
    of "cpu":
      result.useCpu = true
    of "frames":
      result.frames = parseFrameList(takeVal("frames"))
      result.hasFrames = true
    of "start":
      let v = parseInt(takeVal("start").strip())
      if v < 0: raise newException(ValueError, "--start must be >= 0")
      result.startFrame = v
      result.hasStart = true
    of "end":
      let v = parseInt(takeVal("end").strip())
      if v < 0: raise newException(ValueError, "--end must be >= 0")
      result.endFrame = v
      result.hasEnd = true
    of "width", "w":
      let v = parseInt(takeVal("width").strip())
      if v <= 0: raise newException(ValueError, "--width must be > 0")
      result.width = v
      result.hasWidth = true
    of "height", "h":
      let v = parseInt(takeVal("height").strip())
      if v <= 0: raise newException(ValueError, "--height must be > 0")
      result.height = v
      result.hasHeight = true
    of "spp", "samples":
      let v = parseInt(takeVal("spp").strip())
      if v <= 0: raise newException(ValueError, "--spp must be > 0")
      result.spp = v
      result.hasSpp = true
    of "slices":
      let v = parseInt(takeVal("slices").strip())
      if v <= 0: raise newException(ValueError, "--slices must be > 0")
      result.slices = v
      result.hasSlices = true
    of "workers":
      let v = parseInt(takeVal("workers").strip())
      if v <= 0: raise newException(ValueError, "--workers must be > 0")
      result.workers = v
      result.hasWorkers = true
    of "fps":
      let v = parseInt(takeVal("fps").strip())
      if v <= 0: raise newException(ValueError, "--fps must be > 0")
      result.fps = v
      result.hasFps = true
    of "grade":
      let g = takeVal("grade").strip().toLowerAscii()
      discard resolveCompGrade(g, customGrades = customGrades)
      result.grade = g
    of "out", "outdir":
      result.outDir = takeVal("out").strip()
    else:
      discard
    inc i

  if result.inspect:
    result.mode = scmInspect
  elif result.clay:
    result.mode = scmClay
  elif result.playblast:
    result.mode = scmPlayblast
  elif result.lightSweep:
    result.mode = scmLightSweep
  elif result.scout:
    result.mode = scmScout
  elif result.aov:
    result.mode = scmAov
  elif result.cues:
    result.mode = scmCues
  else:
    result.mode = scmRender

proc resolveTargetFrames*(cliArgs: SceneCliArgs, defaultFrames: openArray[int] = [0]): seq[int] =
  ## Resolve target frame indices from `--frames`, half-open `[--start, --end)`, or `defaultFrames`.
  if cliArgs.hasFrames and cliArgs.frames.len > 0:
    return cliArgs.frames
  if cliArgs.hasStart or cliArgs.hasEnd:
    let s = if cliArgs.hasStart: cliArgs.startFrame else: 0
    let e = if cliArgs.hasEnd: cliArgs.endFrame else: s
    if e < s:
      raise newException(ValueError, "--end (" & $e & ") must be >= --start (" & $s & ")")
    if e == s:
      return @[s]
    result = newSeqOfCap[int](e - s)
    for f in s ..< e:
      result.add f
    return result
  if defaultFrames.len > 0:
    return @defaultFrames
  @[0]

# ---------------------------------------------------------------------------
# 2. Universal One-Call Scene Dispatcher (`runSceneCli`)
# ---------------------------------------------------------------------------

when defined(sculptDevelopment) and defined(animWithGl):
  proc renderSceneCliGpu(sc: ComposedScene, frames: seq[int], outDir: string,
                         w, h, spp, slices, workers: int, shutterDeg: float32): seq[string] =
    ## Render the chosen frames with the existing Sculpt GPU delivery
    ## (renderGpuMovie) and
    ## save them as frame_XXXX.png. Raises if the GPU path fell back to the CPU.
    let work = outDir / ".gpu_frames"
    if dirExists(work): removeDir(work)
    createDir(work)
    let contiguous = frames.len > 1 and frames[^1] - frames[0] == frames.len - 1
    var sources: seq[string]
    if contiguous or frames.len == 1:
      let first = frames[0]
      let past = frames[^1] + 1
      discard sc.renderGpuMovie(work, first, past, width = w div 2, height = h div 2, samples = spp,
                                workers = workers, slices = slices, shutterDeg = shutterDeg)
      if lastRenderTier() == rtCpu:
        raise newException(IOError, "the GPU could not be used (see the message above)")
      for f in frames:
        sources.add work / (align($f, 4, '0') & ".ppm")
    else:
      for f in frames:
        discard sc.renderGpuMovie(work, f, f + 1, width = w div 2, height = h div 2, samples = spp,
                                  workers = workers, slices = slices, shutterDeg = shutterDeg)
        if lastRenderTier() == rtCpu:
          raise newException(IOError, "the GPU could not be used (see the message above)")
      if lastRenderTier() == rtCpu:
        raise newException(IOError, "the GPU could not be used (see the message above)")
      for f in frames:
        sources.add work / (align($f, 4, '0') & ".ppm")
    for i, f in frames:
      let ppm = sources[i]
      if not fileExists(ppm):
        raise newException(IOError, "GPU render wrote no " & ppm)
      let png = outDir / ("frame_" & align($f, 4, '0') & ".png")
      let (said, code) = execCmdEx("ffmpeg -y -loglevel error -i " & quoteShell(ppm) & " " & quoteShell(png))
      if code != 0 or not fileExists(png):
        raise newException(IOError, "Could not convert " & ppm & " to PNG: " & said)
      result.add png
    removeDir(work)

proc runSceneCli*(
    sc: var ComposedScene,
    defaultFrames: openArray[int] = @[],
    arcs: openArray[seq[MotionArcPoint]] = @[],
    defaultGrade = defaultCompGrade(),
    defaultOutDir = "build/scene_out",
    fps = 24,
    cliArgs: SceneCliArgs = parseSceneCliArgs(),
    exitOnAuditFail = true,
    customGrades: openArray[(string, CompGrade)] = @[],
    applyDefaultGradeInRender = false,
    defaultWidth = 0,
    defaultHeight = 0,
    defaultSpp = 0,
    defaultSlices = 1,
    defaultShutterDeg = 0.0'f32,
    defaultPlayblastWidth = 480,
    defaultPlayblastHeight = 0,
    defaultPlayblastSpp = 2,
    playblastStripVolumes = true,
    defaultScoutWidth = 608,
    defaultScoutHeight = 0,
    defaultScoutSpp = 2,
    defaultAovWidth = 640,
    defaultAovHeight = 0,
    defaultAovSpp = 4,
    defaultAovFrames: openArray[int] = @[],
    defaultMode = scmRender,
    audioDurationSec = 0.0'f32,
    totalFrames = 0
): JsonNode {.discardable.} =
  ## Dispatch `sc` in one call to `auditScene` (`--inspect`), `renderClay` (`--clay`), `renderPlayblast` (`--playblast`),
  ## `scoutScene` (`--scout`), `scoutLightSweep` (`--light-sweep`), `renderAovs` + `saveAovBundle`
  ## (`--aov`), canonical `exportCueSheet` (`--cues`), or frame-range PNG rendering (`--render`).
  ## When `defaultFrames` is omitted and `sc` has an attached `Story`, uses `sc.reviewFrames(fps)`.
  if sc == nil:
    raise newException(ValueError, "runSceneCli requires a non-nil ComposedScene")
  let effFps = if cliArgs.hasFps: cliArgs.fps else: fps
  if effFps <= 0:
    raise newException(ValueError, "runSceneCli requires fps > 0")
  let effMode = if cliArgs.hasExplicitMode: cliArgs.mode else: defaultMode
  let effOutDir = if cliArgs.outDir.len > 0: cliArgs.outDir else: defaultOutDir
  let baseDefaultFrames =
    if defaultFrames.len > 0: @defaultFrames
    elif sc.hasStory: sc.reviewFrames(effFps)
    else: @[0]
  let modeDefaultFrames =
    if effMode == scmAov and defaultAovFrames.len > 0: @defaultAovFrames
    elif effMode == scmRender and totalFrames > 0 and not cliArgs.hasFrames and not cliArgs.hasStart and not cliArgs.hasEnd:
      var allF = newSeqOfCap[int](totalFrames)
      for f in 0 ..< totalFrames: allF.add f
      allF
    else: baseDefaultFrames
  let targetFrames = resolveTargetFrames(cliArgs, modeDefaultFrames)

  case effMode
  of scmInspect:
    let report = auditScene(sc, sampleFrames = targetFrames, fps = effFps)
    result = report.toJson()
    let effAudioSec = if audioDurationSec > 0'f32: audioDurationSec elif sc.hasStory: sc.durationSec() else: 0'f32
    if effAudioSec > 0'f32:
      let audio = sc.compileAudio(secs(effAudioSec))
      let astats = audio.audioSummary()
      result["audioImpacts"] = %astats.impacts
      result["audioControls"] = %astats.controlTracks
    echo result.pretty()
    if exitOnAuditFail and not report.ok:
      quit(1)

  of scmCues:
    let effDur = if audioDurationSec > 0'f32: secs(audioDurationSec) else: Tick(0)
    let cs = sc.exportCueSheet(fps = effFps, duration = effDur)
    let cuesOut = if cliArgs.cuesPath.len > 0: cliArgs.cuesPath else: effOutDir / "cues.json"
    cs.writeCuesJson(cuesOut)
    result = %*{
      "mode": "cues",
      "path": cuesOut,
      "title": cs.title,
      "fps": cs.fps,
      "frames": cs.frames,
      "shots": cs.shots.len,
      "impacts": cs.impacts.len,
      "curves": cs.curves.len,
    }
    echo result.pretty()

  of scmClay:
    # The whole film unless told otherwise: this is for watching, not for stills.
    let whole = if totalFrames > 0: totalFrames else: int(round(sc.durationSec().float * effFps.float))
    let first = if cliArgs.hasStart: cliArgs.startFrame elif cliArgs.hasFrames: min(cliArgs.frames) else: 0
    let past = if cliArgs.hasEnd: cliArgs.endFrame elif cliArgs.hasFrames: max(cliArgs.frames) + 1 else: whole
    let wide = if cliArgs.hasWidth: cliArgs.width else: 800
    let high = if cliArgs.hasHeight: cliArgs.height else: evenAspectHeight(wide)
    let t0 = getMonoTime()
    let path = effOutDir / "clay.mp4"
    movementOnly = true
    sc.compileEdit().renderClay(path, first, past, wide, high, effFps)
    result = %*{"mode": "clay", "video": path, "start": first, "end": past, "width": wide, "height": high,
      "fps": effFps, "elapsedMs": float64((getMonoTime() - t0).inNanoseconds) / 1_000_000.0}
    echo result.pretty()

  of scmPlayblast:
    let t0 = getMonoTime()
    var style = defaultPlayblastStyle()
    style.width = if cliArgs.hasWidth: cliArgs.width else: defaultPlayblastWidth
    style.height =
      if cliArgs.hasHeight: cliArgs.height
      elif defaultPlayblastHeight > 0: defaultPlayblastHeight
      else: evenAspectHeight(style.width)
    style.samples = if cliArgs.hasSpp: cliArgs.spp else: defaultPlayblastSpp
    style.stripVolumes = playblastStripVolumes
    let activeArcs = if cliArgs.arcs or arcs.len > 0 and not playblastStripVolumes: @arcs else: @[]
    let pngs = renderPlayblast(
      sc, targetFrames, effOutDir,
      style = style,
      arcs = activeArcs,
      fps = effFps,
      encodeMp4 = false,
    )
    let elapsedMs = float64((getMonoTime() - t0).inNanoseconds) / 1_000_000.0
    result = %*{
      "mode": "playblast",
      "outDir": effOutDir,
      "width": style.width,
      "height": style.height,
      "spp": style.samples,
      "fps": effFps,
      "arcs": activeArcs.len > 0,
      "arcTracks": activeArcs.len,
      "frames": pngs,
      "elapsedMs": elapsedMs,
    }
    echo result.pretty()

  of scmScout:
    let w = if cliArgs.hasWidth: cliArgs.width else: defaultScoutWidth
    let h =
      if cliArgs.hasHeight: cliArgs.height
      elif defaultScoutHeight > 0: defaultScoutHeight
      else: evenAspectHeight(w)
    let spp = if cliArgs.hasSpp: cliArgs.spp else: defaultScoutSpp
    let sr = scoutScene(
      sc, targetFrames, effOutDir,
      width = w, height = h, samples = spp,
      fps = effFps, writeLinear = cliArgs.writeLinear,
    )
    result = %*{
      "mode": "scout",
      "outDir": effOutDir,
      "width": w,
      "height": h,
      "spp": spp,
      "fps": effFps,
      "frames": sr.frames,
      "linearFiles": sr.linearFiles,
      "auditJsonPath": sr.auditJsonPath,
      "elapsedMs": sr.elapsedMs,
      "msPerFrame": sr.msPerFrame,
    }
    echo result.pretty()

  of scmLightSweep:
    let w = if cliArgs.hasWidth: cliArgs.width else: defaultScoutWidth
    let h =
      if cliArgs.hasHeight: cliArgs.height
      elif defaultScoutHeight > 0: defaultScoutHeight
      else: evenAspectHeight(w)
    let spp = if cliArgs.hasSpp: cliArgs.spp else: defaultScoutSpp
    let sr = scoutLightSweep(
      sc, targetFrames[0], effOutDir,
      width = w, height = h, samples = spp,
      fps = effFps, writeLinear = cliArgs.writeLinear,
    )
    result = %*{
      "mode": "light-sweep",
      "outDir": effOutDir,
      "width": w,
      "height": h,
      "spp": spp,
      "fps": effFps,
      "frames": sr.frames,
      "linearFiles": sr.linearFiles,
      "auditJsonPath": sr.auditJsonPath,
      "elapsedMs": sr.elapsedMs,
      "msPerFrame": sr.msPerFrame,
    }
    echo result.pretty()

  of scmAov:
    let t0 = getMonoTime()
    let w = if cliArgs.hasWidth: cliArgs.width else: defaultAovWidth
    let h =
      if cliArgs.hasHeight: cliArgs.height
      elif defaultAovHeight > 0: defaultAovHeight
      else: evenAspectHeight(w)
    let spp = if cliArgs.hasSpp: cliArgs.spp else: defaultAovSpp
    let grade = resolveCompGrade(cliArgs.grade, defaultGrade, customGrades)
    createDir(effOutDir)
    let ed = sc.compileEdit()
    let ticksPerFrame = 48000'i64 div int64(effFps)
    var bundles, gradedFrames: seq[string]
    for f in targetFrames:
      let tk = Tick(max(0'i64, int64(f) * ticksPerFrame))
      let ex = ed.compositionAt(tk)(tk)
      let bundle = renderAovs(ex, width = w, height = h, samples = spp, denoiseBeauty = true)
      let subDir =
        if targetFrames.len == 1: effOutDir
        else: effOutDir / ("frame_" & align($f, 4, '0'))
      saveAovBundle(bundle, subDir)
      let gradedPng = subDir / "graded.png"
      let gradedLin = if cliArgs.writeLinear: subDir / "graded.lin" else: ""
      saveGradedOutput(bundle, grade, gradedPng, outLinearPath = gradedLin)
      bundles.add subDir
      gradedFrames.add gradedPng
    let elapsedMs = float64((getMonoTime() - t0).inNanoseconds) / 1_000_000.0
    result = %*{
      "mode": "aov",
      "outDir": effOutDir,
      "width": w,
      "height": h,
      "spp": spp,
      "fps": effFps,
      "grade": (if cliArgs.grade.len > 0: cliArgs.grade else: "default"),
      "bundles": bundles,
      "frames": gradedFrames,
      "elapsedMs": elapsedMs,
    }
    echo result.pretty()


  of scmRender:
    # --render uses the Sculpt GPU path tracer when this is a GPU build.
    # The CPU stays available with --cpu, and is used with a clear message
    # when the build has no GPU support or the GPU render fails.
    var renderOnCpu = cliArgs.useCpu
    var cpuReason = ""
    if cliArgs.useCpu:
      stderr.writeLine "Sculpt: --render on the CPU (--cpu)."
    else:
      when not (defined(sculptDevelopment) and defined(animWithGl)):
        renderOnCpu = true
        cpuReason = "this build has no GPU support"
        stderr.writeLine "Sculpt: --render is using the CPU because this build has no GPU support. " &
          "For the GPU, rebuild with -d:sculptDevelopment -d:animWithGl as printed by ./sculpt new."
      else:
        let gradeOff0 = isGradeDisabled(cliArgs.grade)
        let wantsGrade = (not gradeOff0) and (cliArgs.grade.len > 0 or applyDefaultGradeInRender)
        if wantsGrade:
          renderOnCpu = true
          cpuReason = "a --grade look was requested, which the GPU --render path does not apply"
          stderr.writeLine "Sculpt: --render is using the CPU because a color grade is active; the GPU --render path does not apply it. Use --grade none to render ungraded on the GPU."
    if not renderOnCpu:
      when defined(sculptDevelopment) and defined(animWithGl):
        let t0 = getMonoTime()
        let w = if cliArgs.hasWidth: cliArgs.width elif defaultWidth > 0: defaultWidth else: 1280
        let h =
          if cliArgs.hasHeight: cliArgs.height
          elif defaultHeight > 0: defaultHeight
          else: evenAspectHeight(w)
        let spp = if cliArgs.hasSpp: cliArgs.spp elif defaultSpp > 0: defaultSpp else: 8
        let slices = max(1, if cliArgs.hasSlices: cliArgs.slices else: defaultSlices)
        let workers =
          if cliArgs.hasWorkers: clamp(cliArgs.workers, 1, 64)
          else: clamp(countProcessors(), 4, 24)
        createDir(effOutDir)
        var missing = ""
        block:
          let movie = sc.compileEdit()
          for f in targetFrames:
            let tk = clock.tickAt(int64(f), Rate(num: int32(effFps), den: 1)).value
            let m = movie.compositionAt(tk)(tk).light.missingOnGpu()
            if m.len > missing.len: missing = m
        if missing.len > 0:
          renderOnCpu = true
          cpuReason = "the GPU leaves out " & missing & " in this scene"
          stderr.writeLine "Sculpt: --render is using the CPU because the GPU leaves out " & missing & " in this scene."
        elif (w mod 2) != 0 or (h mod 2) != 0:
          renderOnCpu = true
          cpuReason = "odd width or height"
          stderr.writeLine "Sculpt: --render is using the CPU because the GPU path needs an even width and height."
        else:
          try:
            let pngs = renderSceneCliGpu(sc, targetFrames, effOutDir, w, h, spp, slices, workers,
                                         if defaultShutterDeg > 0'f32: defaultShutterDeg else: 144'f32)
            if cliArgs.writeLinear:
              stderr.writeLine "Sculpt: GPU --render writes frame_XXXX.png only; the linear .lin files come from --cpu."
            let elapsedMs = float64((getMonoTime() - t0).inNanoseconds) / 1_000_000.0
            result = %*{
              "mode": "render",
              "renderer": "gpu",
              "outDir": effOutDir,
              "width": w,
              "height": h,
              "spp": spp,
              "slices": slices,
              "fps": effFps,
              "grade": "none",
              "frameCount": pngs.len,
              "frames": pngs,
              "linearFiles": newSeq[string](),
              "elapsedMs": elapsedMs,
            }
            echo result.pretty()
          except CatchableError as err:
            renderOnCpu = true
            cpuReason = "the GPU render failed: " & err.msg
            stderr.writeLine "Sculpt: the GPU render failed (" & err.msg & "). Falling back to the CPU."
            let work = effOutDir / ".gpu_frames"
            if dirExists(work): removeDir(work)
    if renderOnCpu:
      let t0 = getMonoTime()
      let w = if cliArgs.hasWidth: cliArgs.width elif defaultWidth > 0: defaultWidth else: 1280
      let h =
        if cliArgs.hasHeight: cliArgs.height
        elif defaultHeight > 0: defaultHeight
        else: evenAspectHeight(w)
      let spp = if cliArgs.hasSpp: cliArgs.spp elif defaultSpp > 0: defaultSpp else: 8
      let slices = max(1, if cliArgs.hasSlices: cliArgs.slices else: defaultSlices)
      let gradeOff = isGradeDisabled(cliArgs.grade)
      let useGrade = (not gradeOff) and (cliArgs.grade.len > 0 or applyDefaultGradeInRender)
      let grade = resolveCompGrade(cliArgs.grade, defaultGrade, customGrades)
      createDir(effOutDir)
      let ed = sc.compileEdit()
      let workers =
        if cliArgs.hasWorkers: clamp(cliArgs.workers, 1, 64)
        else: clamp(countProcessors(), 4, 24)
      let baseTake =
        if defaultShutterDeg > 0'f32:
          take(
            width = w,
            height = h,
            samples = spp,
            workers = workers,
            slices = slices,
            fps = Rate(num: int32(effFps), den: 1),
            shutter = degrees(defaultShutterDeg),
          )
        else:
          take(
            width = w,
            height = h,
            samples = spp,
            workers = workers,
            slices = slices,
            fps = Rate(num: int32(effFps), den: 1),
          )
      let oidnTake = baseTake.nativeFiltered(oidn.denoise)
      let ticksPerFrame = 48000'i64 div int64(effFps)

      var pngs, lins: seq[string]
      for f in targetFrames:
        let activeTake =
          if sc.stage.hasClimate:
            oidnTake
          else:
            let tk = Tick(max(0'i64, int64(f) * ticksPerFrame))
            let probeEx = ed.compositionAt(tk)(tk)
            if probeEx.light.useMeshLights: oidnTake else: baseTake
        let stem = effOutDir / ("frame_" & align($f, 4, '0'))
        let pngPath = stem & ".png"
        let linPath = if cliArgs.writeLinear: stem & ".lin" else: ""
        if useGrade:
          let rf = expose(ed, f, activeTake, linearOutput = true)
          let bundle = imageToAovBundle(rf.image)
          saveGradedOutput(bundle, grade, pngPath, outLinearPath = linPath)
        else:
          var rf = expose(ed, f, activeTake, linearPath = linPath)
          if sc.stage.usePrintGrade:
            applyPrintStock(rf.image, sc.stage.printGrade)
          savePng(rf, pngPath)
        pngs.add pngPath
        if cliArgs.writeLinear:
          lins.add linPath

      let elapsedMs = float64((getMonoTime() - t0).inNanoseconds) / 1_000_000.0
      result = %*{
        "mode": "render",
      "renderer": "cpu",
      "cpuReason": cpuReason,
        "outDir": effOutDir,
        "width": w,
        "height": h,
        "spp": spp,
        "slices": slices,
        "fps": effFps,
        "grade": (if useGrade: (if cliArgs.grade.len > 0: cliArgs.grade else: "default") else: "none"),
        "frameCount": pngs.len,
        "frames": pngs,
        "linearFiles": lins,
        "elapsedMs": elapsedMs,
      }
      echo result.pretty()
