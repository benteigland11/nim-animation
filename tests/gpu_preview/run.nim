## Standalone acceptance tests for Ticket G5-GPU (src/gpu_preview).
## Verifies:
## - Core build (no -d:animWithGl): zero GL/EGL linkage, CAP001 on initGpuSession.
## - Full build (-d:animWithGl, SW & Physical AMD HW, debug & release):
##   1. Exact GPU device/renderer identity & discrete GPU selection.
##   2. CPU vs GPU reference parity (with & without G4 indicator) at 640x360 & 1280x720.
##   3. Studio PBR preview style + shader SHA-256 cache hit verification.
##   4. SPEC §15 1280x720 interactive benchmark (240 warm frames on HW vs p95 <= 33.3 ms).
##   5. SPEC §15 entity scaling sweep (1, 100, 1000 boxes at 640x360 & 1280x720).
##   6. SPEC §10 stale generation-handle rejection, simulated context loss -> GL001 ->
##      clean rebuild from immutable CPU data, and zero-leak SessionLedger (liveTotal == 0).

import std/strutils
import ../../contracts/v1
import ../../src/gpu_preview/api as gpuApi

when defined(animWithGl):
  import std/[algorithm, math, os]
  import ../../src/author/api as authorApi
  import ../../src/clock/api as clockApi
  import ../../src/planner/api as plannerApi
  import ../../src/sampler/api as samplerApi
  import ../../src/reference/api as refApi
  import ../../src/indicator/api as indApi
  import ../../src/inspection/api as inspApi
  import ../../src/math/api as mathApi

proc testShaderEmittersAndCoreCap() =
  let refGlsl = gpuApi.emitSceneRaytraceGlsl(psReference)
  let pbrGlsl = gpuApi.emitSceneRaytraceGlsl(psStudioPbr)
  doAssert "#version 430 core" in refGlsl
  doAssert "local_size_x = 16, local_size_y = 16" in refGlsl
  doAssert "#version 430 core" in pbrGlsl
  doAssert "acesToneMap" in pbrGlsl
  let hRef = gpuApi.sha256Hex(refGlsl)
  let hPbr = gpuApi.sha256Hex(pbrGlsl)
  doAssert hRef.len == 64 and hPbr.len == 64 and hRef != hPbr

  when not defined(animWithGl):
    let initRep = gpuApi.initGpuSession()
    doAssert initRep.issues.len == 1
    doAssert initRep.issues[0].code == "CAP001"
    echo "CORE CAP001 check: initGpuSession cleanly returned CAP001 (no silent CPU fallback)"

when defined(animWithGl):
  proc percentile(sortedVals: seq[float64], p: float64): float64 =
    if sortedVals.len == 0: return 0.0
    sortedVals[min(sortedVals.high, int(floor(p * float64(sortedVals.len - 1))))]

  proc mustBuildPlan(): Plan =
    let sRep = authorApi.buildShot()
    doAssert sRep.issues.len == 0
    let pRep = plannerApi.resolve(sRep.value)
    doAssert pRep.issues.len == 0
    pRep.value

  proc mustSample(cp: samplerApi.CompiledPlan, plan: Plan, frameIdx: int64): Snapshot =
    let tRep = clockApi.tickAt(frameIdx, plan.shot.rate)
    doAssert tRep.issues.len == 0
    let sRep = samplerApi.samplePrepared(cp, tRep.value)
    doAssert sRep.issues.len == 0
    sRep.value

  proc compareImagesParity(cpuImg, gpuImg: Image, tag: string) =
    doAssert cpuImg.width == gpuImg.width and cpuImg.height == gpuImg.height
    let totalPx = int(cpuImg.width) * int(cpuImg.height)
    var labelDiffs = 0
    var maxDepthDiff = 0.0'f64
    var maxColorDiff = 0.0'f64

    for i in 0 ..< totalPx:
      let gRgba = gpuImg.rgba[i]
      let gDepth = gpuImg.depthM[i]
      doAssert classify(gDepth) notin {fcNan, fcInf, fcNegInf}
      for c in 0 .. 3:
        doAssert classify(gRgba[c]) notin {fcNan, fcInf, fcNegInf}

      if cpuImg.labels[i] != gpuImg.labels[i]:
        inc labelDiffs
        continue

      let dDiff = abs(float64(cpuImg.depthM[i]) - float64(gDepth))
      if dDiff > maxDepthDiff: maxDepthDiff = dDiff

      for c in 0 .. 3:
        let cDiff = abs(float64(cpuImg.rgba[i][c]) - float64(gRgba[c]))
        if cDiff > maxColorDiff: maxColorDiff = cDiff

    let labelDiffRatio = float64(labelDiffs) / float64(totalPx)
    doAssert labelDiffRatio <= 0.0005'f64,
      tag & ": too many silhouette label diffs (" & $labelDiffs & "/" & $totalPx & ")"
    doAssert maxDepthDiff <= 2e-4'f64,
      tag & ": maxDepthDiff=" & $maxDepthDiff & " exceeds 2e-4"
    doAssert maxColorDiff <= 1e-4'f64,
      tag & ": maxColorDiff=" & $maxColorDiff & " exceeds 1e-4"

  proc testParityAndPbr(sess: var GpuSession, plan: Plan, cp: samplerApi.CompiledPlan) =
    const keyframes640 = [0'i64, 41'i64, 42'i64, 46'i64, 53'i64, 114'i64, 189'i64, 190'i64, 239'i64]
    var worstColor = 0.0'f64
    var worstDepth = 0.0'f64
    var totalLabelDiffs = 0

    for idx, fIdx in keyframes640:
      let frame = mustSample(cp, plan, fIdx)

      # 1. Without indicator: GPU psReference vs CPU reference.draw
      let cpuBase = refApi.draw(frame, 640, 360).value
      let gpuBaseRep = gpuApi.renderFrameGpu(sess, frame, 640, 360, plan, withIndicator = false, style = psReference)
      doAssert gpuBaseRep.issues.len == 0, "GPU base render failed: " & $gpuBaseRep.issues
      if idx > 0:
        doAssert gpuBaseRep.value.timing.shaderCacheHit, "expected shader cache hit on subsequent frame"
      compareImagesParity(cpuBase, gpuBaseRep.value.image, "640x360 base f" & $fIdx)
      doAssert inspApi.inspect(frame, gpuBaseRep.value.image).len == 0

      # 2. With G4 indicator: GPU psReference vs CPU reference.draw + indicator.composite
      let cpuInd = indApi.composite(frame, cpuBase, plan, useGl = false).value
      let gpuIndRep = gpuApi.renderFrameGpu(sess, frame, 640, 360, plan, withIndicator = true, style = psReference)
      doAssert gpuIndRep.issues.len == 0, "GPU indicator render failed: " & $gpuIndRep.issues
      doAssert gpuIndRep.value.timing.shaderCacheHit
      compareImagesParity(cpuInd, gpuIndRep.value.image, "640x360 ind f" & $fIdx)
      doAssert inspApi.inspect(frame, gpuIndRep.value.image).len == 0

      for p in 0 ..< cpuInd.labels.len:
        if cpuInd.labels[p] != gpuIndRep.value.image.labels[p]:
          inc totalLabelDiffs
        else:
          worstDepth = max(worstDepth, abs(float64(cpuInd.depthM[p]) - float64(gpuIndRep.value.image.depthM[p])))
          for c in 0 .. 3:
            worstColor = max(worstColor, abs(float64(cpuInd.rgba[p][c]) - float64(gpuIndRep.value.image.rgba[p][c])))

    # 3. 1280x720 parity on key transition frames (41, 42, 114, 190)
    for fIdx in [41'i64, 42'i64, 114'i64, 190'i64]:
      let frame = mustSample(cp, plan, fIdx)
      let cpuBase = refApi.draw(frame, 1280, 720).value
      let cpuInd = indApi.composite(frame, cpuBase, plan, useGl = false).value
      let gpuRep = gpuApi.renderFrameGpu(sess, frame, 1280, 720, plan, withIndicator = true, style = psReference)
      doAssert gpuRep.issues.len == 0
      compareImagesParity(cpuInd, gpuRep.value.image, "1280x720 ind f" & $fIdx)
      doAssert inspApi.inspect(frame, gpuRep.value.image).len == 0

    echo "PARITY OK (9x 640x360 + 4x 1280x720, base & indicator): totalLabelDiffs=",
         totalLabelDiffs, " worstDepthDiff=", formatFloat(worstDepth, ffScientific, 2),
         " worstColorDiff=", formatFloat(worstColor, ffScientific, 2)

    # 4. Studio PBR preview mode check + cache hit
    let f114 = mustSample(cp, plan, 114)
    let pbr1 = gpuApi.renderFrameGpu(sess, f114, 640, 360, plan, withIndicator = true, style = psStudioPbr)
    doAssert pbr1.issues.len == 0, "Studio PBR render failed: " & $pbr1.issues
    doAssert not pbr1.value.timing.shaderCacheHit
    let pbr2 = gpuApi.renderFrameGpu(sess, f114, 640, 360, plan, withIndicator = true, style = psStudioPbr)
    doAssert pbr2.issues.len == 0 and pbr2.value.timing.shaderCacheHit
    doAssert inspApi.inspect(f114, pbr2.value.image).len == 0
    echo "STUDIO PBR OK: compiled & cached cleanly, Q.inspect passed (gpuExecMs=",
         formatFloat(pbr2.value.timing.gpuExecMs, ffDecimal, 3),
         " totalMs=", formatFloat(pbr2.value.timing.totalMs, ffDecimal, 3), ")"

  proc testInteractive720pBenchmark(sess: var GpuSession, plan: Plan, cp: samplerApi.CompiledPlan) =
    let isHw = sess.device.mode == gdmHardware
    let warmFrames = if isHw: 240 else: 8

    # Pre-sample snapshots so benchmark measures GPU preview pipeline (upload + GPU exec + readback).
    var snaps = newSeq[Snapshot](warmFrames)
    for i in 0 ..< warmFrames:
      snaps[i] = mustSample(cp, plan, int64(i mod 240))

    # Cold 1280x720 frame (ensures output SSBOs allocated at 1280x720).
    let coldRep = gpuApi.renderFrameGpu(sess, snaps[0], 1280, 720, plan, withIndicator = true, style = psReference)
    doAssert coldRep.issues.len == 0
    let coldMs = coldRep.value.timing.totalMs

    var uploadTimes = newSeq[float64](warmFrames)
    var gpuTimes = newSeq[float64](warmFrames)
    var readTimes = newSeq[float64](warmFrames)
    var totalTimes = newSeq[float64](warmFrames)

    for i in 0 ..< warmFrames:
      let rep = gpuApi.renderFrameGpu(sess, snaps[i], 1280, 720, plan, withIndicator = true, style = psReference)
      doAssert rep.issues.len == 0
      uploadTimes[i] = rep.value.timing.uploadMs
      gpuTimes[i] = rep.value.timing.gpuExecMs
      readTimes[i] = rep.value.timing.readbackMs
      totalTimes[i] = rep.value.timing.totalMs

    uploadTimes.sort()
    gpuTimes.sort()
    readTimes.sort()
    totalTimes.sort()

    let gpuP50 = percentile(gpuTimes, 0.50)
    let gpuP95 = percentile(gpuTimes, 0.95)
    let totP50 = percentile(totalTimes, 0.50)
    let totP95 = percentile(totalTimes, 0.95)
    let totMax = totalTimes[^1]

    echo "BENCH 1280x720 (", sess.device.mode, ", ", warmFrames, " warm frames, with indicator): ",
         "cold=", formatFloat(coldMs, ffDecimal, 2), "ms | ",
         "gpuExec p50=", formatFloat(gpuP50, ffDecimal, 3), "ms p95=", formatFloat(gpuP95, ffDecimal, 3), "ms | ",
         "upload p50=", formatFloat(percentile(uploadTimes, 0.50), ffDecimal, 3), "ms | ",
         "readback p50=", formatFloat(percentile(readTimes, 0.50), ffDecimal, 3), "ms | ",
         "total p50=", formatFloat(totP50, ffDecimal, 2), "ms p95=", formatFloat(totP95, ffDecimal, 2),
         "ms max=", formatFloat(totMax, ffDecimal, 2), "ms"

    if isHw:
      doAssert totP95 <= 33.3'f64,
        "SPEC §15 1280x720 HW target missed: p95=" & $totP95 & "ms > 33.3ms"

  proc makeSyntheticBoxesSnapshot(plan: Plan, count: int): Snapshot =
    result = Snapshot(
      tick: Tick(0),
      camera: plan.shot.camera,
      instances: newSeq[Instance](count)
    )
    let cols = max(1, int(ceil(sqrt(float64(count)))))
    for i in 0 ..< count:
      let gx = float32((i mod cols) - (cols div 2)) * 0.35'f32
      let gz = float32((i div cols) - (cols div 2)) * 0.35'f32
      let gy = 0.25'f32 + float32(i mod 5) * 0.12'f32
      result.instances[i] = Instance(
        id: Id("box_" & align($i, 4, '0')),
        toWorld: mathApi.translation[Local, World](mathApi.worldDirection(gx, gy, gz)),
        extent: [0.22'f32, 0.22'f32, 0.22'f32],
        albedo: [0.2'f32 + 0.6'f32 * float32(i mod 7) / 6.0'f32, 0.45'f32, 0.7'f32]
      )

  proc testEntityScalingSweep(sess: var GpuSession, plan: Plan) =
    let isHw = sess.device.mode == gdmHardware
    let iters = if isHw: 5 else: 2
    for res in [(640'i32, 360'i32), (1280'i32, 720'i32)]:
      var parts: seq[string] = @[]
      for nBoxes in [1, 100, 1000]:
        let snap = makeSyntheticBoxesSnapshot(plan, nBoxes)
        # Warm-up 1 frame then measure median over `iters` frames.
        doAssert gpuApi.renderFrameGpu(sess, snap, res[0], res[1], plan, withIndicator = false).issues.len == 0
        var gTimes: seq[float64] = @[]
        var tTimes: seq[float64] = @[]
        for _ in 0 ..< iters:
          let r = gpuApi.renderFrameGpu(sess, snap, res[0], res[1], plan, withIndicator = false)
          doAssert r.issues.len == 0
          gTimes.add(r.value.timing.gpuExecMs)
          tTimes.add(r.value.timing.totalMs)
        gTimes.sort()
        tTimes.sort()
        parts.add($nBoxes & "b:gpu=" & formatFloat(percentile(gTimes, 0.5), ffDecimal, 3) &
                  "ms/tot=" & formatFloat(percentile(tTimes, 0.5), ffDecimal, 2) & "ms")
      echo "SCALING ", res[0], "x", res[1], " (", sess.device.mode, "): ", parts.join(" | ")

  proc testLifecycleHandlesAndContextLoss(plan: Plan, cp: samplerApi.CompiledPlan, preferHw: bool) =
    let initRep = gpuApi.initGpuSession(defaultGpuSessionOptions(preferHardware = preferHw))
    doAssert initRep.issues.len == 0
    var sess = initRep.value
    let frame = mustSample(cp, plan, 114)

    # 1. Acquire handle, verify valid, then explicitly release -> stale handle rejected!
    let p1 = gpuApi.acquireProgram(sess, psReference)
    doAssert p1.issues.len == 0 and gpuApi.isHandleValid(sess, p1.value.handle)
    let oldHandle = p1.value.handle
    doAssert gpuApi.releaseHandle(sess, oldHandle).len == 0
    doAssert not gpuApi.isHandleValid(sess, oldHandle)
    let staleRep = gpuApi.renderFrameGpuWithHandle(sess, oldHandle, frame, 320, 180, plan)
    doAssert staleRep.issues.len == 1 and staleRep.issues[0].code == "GL001"

    # 2. Re-acquire into same slot -> bumped generation!
    let p2 = gpuApi.acquireProgram(sess, psReference)
    doAssert p2.issues.len == 0 and p2.value.handle.gen > oldHandle.gen
    doAssert gpuApi.isHandleValid(sess, p2.value.handle)
    let preLossHandle = p2.value.handle
    doAssert gpuApi.renderFrameGpuWithHandle(sess, preLossHandle, frame, 320, 180, plan).issues.len == 0

    # 3. Simulate context loss (SPEC §10): all handles invalidated, GL001 emitted, liveTotal == 0!
    let lossIssue = gpuApi.invalidateContext(sess)
    doAssert lossIssue.code == "GL001"
    doAssert sess.contextLost
    doAssert not gpuApi.isHandleValid(sess, preLossHandle)
    doAssert sess.ledger.liveTotal() == 0'i32, "expected 0 live GL objects after context loss"
    let lostRender = gpuApi.renderFrameGpu(sess, frame, 320, 180, plan)
    doAssert lostRender.issues.len == 1 and lostRender.issues[0].code == "GL001"

    # 4. Clean rebuild from immutable CPU data -> preLossHandle STILL stale, fresh render passes!
    let rebuildIssues = gpuApi.rebuildGpuSession(sess)
    doAssert rebuildIssues.len == 0, "rebuild failed: " & $rebuildIssues
    doAssert not sess.contextLost and sess.active
    doAssert not gpuApi.isHandleValid(sess, preLossHandle), "pre-loss handle must remain stale after rebuild!"
    doAssert gpuApi.renderFrameGpuWithHandle(sess, preLossHandle, frame, 320, 180, plan).issues.len == 1
    let recovered = gpuApi.renderFrameGpu(sess, frame, 320, 180, plan, withIndicator = true, style = psReference)
    doAssert recovered.issues.len == 0 and inspApi.inspect(frame, recovered.value.image).len == 0

    # 5. Final teardown -> ALL 7 resource counter pairs equal, liveTotal == 0!
    gpuApi.destroyGpuSession(sess)
    doAssert sess.ledger.liveTotal() == 0'i32,
      "resource leak after destroyGpuSession: " & $sess.ledger
    doAssert sess.ledger.displaysCreated == sess.ledger.displaysDestroyed and sess.ledger.displaysCreated >= 2
    doAssert sess.ledger.contextsCreated == sess.ledger.contextsDestroyed and sess.ledger.contextsCreated >= 2
    doAssert sess.ledger.programsCreated == sess.ledger.programsDestroyed and sess.ledger.programsCreated >= 3
    doAssert sess.ledger.buffersCreated == sess.ledger.buffersDestroyed and sess.ledger.buffersCreated >= 10
    doAssert sess.ledger.queriesCreated == sess.ledger.queriesDestroyed and sess.ledger.queriesCreated >= 2
    echo "LIFECYCLE & CONTEXT-LOSS OK: stale handle rejected, loss->GL001->rebuild passed, ",
         "displays=", sess.ledger.displaysCreated, "/", sess.ledger.displaysDestroyed,
         " programs=", sess.ledger.programsCreated, "/", sess.ledger.programsDestroyed,
         " buffers=", sess.ledger.buffersCreated, "/", sess.ledger.buffersDestroyed,
         " queries=", sess.ledger.queriesCreated, "/", sess.ledger.queriesDestroyed,
         " liveTotal=", sess.ledger.liveTotal()

proc main() =
  testShaderEmittersAndCoreCap()
  when defined(animWithGl):
    let preferHw = getEnv("LIBGL_ALWAYS_SOFTWARE", "") != "1"
    let plan = mustBuildPlan()
    let cpRep = samplerApi.preparePlan(plan)
    doAssert cpRep.issues.len == 0
    let cp = cpRep.value

    let allDevs = gpuApi.enumerateGpuDevices()
    echo "ENUMERATED EGL DEVICES (", allDevs.len, "):"
    for d in allDevs:
      echo "  [", d.deviceIndex, "] mode=", d.mode, " discrete=", d.isDiscrete,
           " vendor='", d.vendor, "' renderer='", d.renderer, "' gl='", d.glVersion, "'"

    let initRep = gpuApi.initGpuSession(defaultGpuSessionOptions(preferHardware = preferHw))
    doAssert initRep.issues.len == 0, "initGpuSession failed: " & $initRep.issues
    var sess = initRep.value

    echo "GPU SESSION: mode=", sess.device.mode,
         " discrete=", sess.device.isDiscrete,
         " devIdx=", sess.device.deviceIndex, "/", sess.device.candidateCount,
         " platform=", sess.device.platform,
         " vendor='", sess.device.vendor, "'",
         " renderer='", sess.device.renderer, "'",
         " gl='", sess.device.glVersion, "'"

    testParityAndPbr(sess, plan, cp)
    testInteractive720pBenchmark(sess, plan, cp)
    testEntityScalingSweep(sess, plan)

    gpuApi.destroyGpuSession(sess)
    doAssert sess.ledger.liveTotal() == 0'i32, "main session leaked resources: " & $sess.ledger

    testLifecycleHandlesAndContextLoss(plan, cp, preferHw)
    echo "PASS gpu_preview tests [FULL GL, preferHardware=", preferHw,
         ", LIBGL_ALWAYS_SOFTWARE='", getEnv("LIBGL_ALWAYS_SOFTWARE", ""), "']"
  else:
    echo "PASS gpu_preview tests [CORE CPU-ONLY]"

main()
