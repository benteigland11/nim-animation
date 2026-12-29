## End-to-End G5 Integration Suite (Ticket I).
## Verifies all 7 G5 modules wired together through the CLI and library APIs:
##   - G5-DSL (`src/dsl`): declarative `shotSpec`, `verifyShotSpec`, LLM API index
##   - G5-OUT (`src/media`): lossless PNG, `.ids.rle`, `.depth.z`, native Nim contact sheet,
##     plus `scene_io.loadRunFrames` + `inspectionApi.inspect` reload round-trip
##   - G5-CACHE (`src/cache`): 64-entry baked fixture + 7-row invalidation & corruption recovery
##   - G5-EVAL (`src/eval`): 5 held-out briefs + anti-cheat traps + ablation matrix
##   - G5-MESH (`src/mesh`): procedural meshes, BVH parity, glTF 2.0 round-trip, 2-link IK, GGX PBR
##   - G5-KERN (`src/fields`): 18-op SDF CSE optimizer, SPEC §7.2 experiment, + GL dispatch in `--full`
##   - G5-GPU (`src/gpu_preview`): `--core` CAP001 enforcement (no silent fallback) + `--full`
##     persistent EGL/GL 4.3+ session (psReference CPU parity, psStudioPbr, cache hits,
##     context-loss invalidation + stale handle rejection + rebuild, `liveTotal == 0`).

import std/[json, math, os, strutils]
import ../../contracts/v1
import ../../src/dsl/api as dslApi
import ../../src/clock/api as clockApi
import ../../src/sampler/api as samplerApi
import ../../src/reference/api as refApi
import ../../src/output/api as outputApi
import ../../src/inspection/api as inspectionApi
import ../../src/media/api as mediaApi
import ../../src/cache/api as cacheApi
import ../../src/eval/api as evalApi
import ../../src/mesh/api as meshApi
import ../../src/fields/api as fieldsApi
import ../../src/gpu_preview/api as gpuPreviewApi
import ../../src/driver/[cli, protocol, scene_io]
when defined(animWithGl):
  import ../../src/device/api as deviceApi

proc testDslAndMediaRoundTrip(tmpRoot: string) =
  # 1. Declarative DSL -> verifyShotSpec -> sample -> render -> PNG + compact sidecars -> reload -> inspect
  let spec = dslApi.buildTransferSpecDsl()
  let planRep = dslApi.verifyShotSpec(spec)
  doAssert planRep.issues.len == 0, "DSL verifyShotSpec failed"
  let plan = planRep.value

  let runDir = tmpRoot / "dsl_compact_run"
  createDir(runDir / "frames")
  createDir(runDir / "review")
  writeFile(runDir / "plan.json", pretty(planToJson(plan)) & "\n")

  var tiles: seq[tuple[label: string, image: Image]] = @[]
  for f in [0'i64, 42'i64, 114'i64, 210'i64]:
    let tk = clockApi.tickAt(f, plan.shot.rate).value
    let snap = samplerApi.sample(plan, tk).value
    let img = refApi.draw(snap, 320, 180).value
    let stem = runDir / "frames" / outputApi.frameStem(int(f))
    doAssert mediaApi.savePng(img, stem & ".png").len == 0
    doAssert mediaApi.saveIdsRle(img, stem & ".ids.rle").len == 0
    doAssert mediaApi.saveDepthZlib(img, stem & ".depth.z").len == 0
    doAssert outputApi.saveFrameSidecar(snap, img.width, img.height, stem & ".json").len == 0
    tiles.add((label: "f" & align($f, 3, '0'), image: img))

  let sheetRep = mediaApi.buildContactSheet(tiles, cols = 2, tileWidth = 160, tileHeight = 90)
  doAssert sheetRep.issues.len == 0
  doAssert mediaApi.savePng(sheetRep.value, runDir / "review" / "contact_sheet.png").len == 0
  doAssert fileExists(runDir / "review" / "contact_sheet.png")

  # Reload compact PNG + .ids.rle + .depth.z run via scene_io and run inspection
  let loadedRep = loadRunFrames(runDir, requireImages = true)
  doAssert loadedRep.issues.len == 0, "Failed reloading compact PNG run: " & $loadedRep.issues
  doAssert loadedRep.value.len == 4
  for lf in loadedRep.value:
    let inspIssues = inspectionApi.inspect(lf.snapshot, lf.image)
    doAssert not protocol.hasErrors(inspIssues), "Inspection failed on reloaded compact frame: " & $inspIssues

  # Verify LLM API index completeness (all 17 diagnostic codes)
  let mdIdx = dslApi.generateLlmApiIndex()
  let jsIdx = dslApi.generateLlmApiIndexJson()
  let parsed = parseJson(jsIdx)
  doAssert parsed["diagnostics"].len == 17
  doAssert mdIdx.contains("TIME003") and mdIdx.contains("CAP001") and mdIdx.contains("LAYOUT001")

proc testFieldsAndCacheAndEvalAndMesh(tmpRoot: string) =
  # G5-KERN: optimize + SPEC §7.2 experiment
  let rawSculpt = fieldsApi.morphingSculptureRaw()
  let optRep = fieldsApi.optimizeFieldWithStats(rawSculpt)
  doAssert optRep.issues.len == 0
  doAssert optRep.value.stats.cseMerges > 0
  doAssert optRep.value.stats.optimizedOps < optRep.value.stats.originalOps

  var samples = newSeq[Vec4](128)
  for i in 0 ..< samples.len:
    samples[i] = [
      -1.2'f32 + float32(i mod 16) * 0.16'f32,
      -0.8'f32 + float32((i div 16) mod 8) * 0.22'f32,
      0.15'f32,
      0.35'f32
    ]

  let expRep = fieldsApi.runDiffExperiment(optRep.value.graph, samples, preferHardware = false, cpuIters = 1)
  doAssert expRep.issues.len == 0
  doAssert expRep.value.rows.len == 3
  doAssert expRep.value.rows[1].maxNormalErr < 1e-5

  # G5-CACHE: fixture + invalidation matrix
  let fixRep = cacheApi.verifyBakedFixture64()
  doAssert fixRep.issues.len == 0
  doAssert fixRep.value.intExactMatches == 64
  let matRep = cacheApi.runInvalidationMatrix(tmpRoot / "cache_store")
  doAssert matRep.issues.len == 0
  doAssert matRep.value.corruptionDetected and matRep.value.corruptionRecoveredBitwise
  for r in matRep.value.rows:
    doAssert r.passed, "Cache invalidation row failed: " & r.changeName

  # G5-EVAL: fast resolution end-to-end check
  let evRep = evalApi.runEvalSuite(width = 160, height = 90)
  doAssert evRep.allBriefsPassed, "G5 eval briefs failed"
  doAssert evRep.allAntiCheatPassed, "G5 eval anti-cheat failed"
  doAssert evRep.briefs.len >= 5

  # G5-MESH: direct API + CLI `anim mesh` end-to-end (BVH + glTF + IK + PBR PNG)
  let gantry = meshApi.makeGantryHeadMesh()
  doAssert meshApi.validateMesh(gantry).len == 0
  let meshDir = tmpRoot / "cli_mesh"
  let meshRes = executeCli(@["mesh", "--size", "160x90", "--out", meshDir])
  doAssert meshRes.exitCode == ecOk, "anim mesh failed: " & meshRes.stdoutLine
  doAssert fileExists(meshDir / "mesh" / "scene.gltf")
  doAssert fileExists(meshDir / "mesh" / "pbr_showcase.png")
  let pngRaw = readFile(meshDir / "mesh" / "pbr_showcase.png")
  var pngBytes = newSeq[byte](pngRaw.len)
  for i in 0 ..< pngRaw.len: pngBytes[i] = byte(pngRaw[i])
  let decRep = mediaApi.decodePngBytes(pngBytes)
  doAssert decRep.issues.len == 0 and decRep.value.width == 160 and decRep.value.height == 90

proc testGpuAndCoreCapabilities(tmpRoot: string) =
  when not defined(animWithGl):
    # Core profile MUST fail with CAP001 / exit 4 and NEVER silently fall back to CPU!
    let sessRep = gpuPreviewApi.initGpuSession()
    doAssert sessRep.issues.len == 1 and sessRep.issues[0].code == "CAP001"

    let prevRes = executeCli(@["preview", "contracts/transfer.json", "--frames", "0:2", "--out", tmpRoot / "core_preview_cap"])
    doAssert prevRes.exitCode == ecCapability, "Expected exit 4 for preview in --core, got " & $prevRes.exitCode

    let fldRes = executeCli(@["fields", "pulsing_disk_gpu", "--backend", "gl", "--out", tmpRoot / "core_fields_cap"])
    doAssert fldRes.exitCode == ecCapability, "Expected exit 4 for fields --backend gl in --core, got " & $fldRes.exitCode
  else:
    let preferHw = getEnv("LIBGL_ALWAYS_SOFTWARE", "") != "1"
    # 1. Persistent GPU preview session: psReference CPU parity + shader cache hits + psStudioPbr + context-loss recovery
    let sessRep = gpuPreviewApi.initGpuSession(gpuPreviewApi.defaultGpuSessionOptions(preferHardware = preferHw))
    doAssert sessRep.issues.len == 0, "initGpuSession failed: " & $sessRep.issues
    var session = sessRep.value

    let spec = dslApi.buildTransferSpecDsl()
    let plan = dslApi.verifyShotSpec(spec).value
    let cp = samplerApi.preparePlan(plan).value

    var firstHandle: gpuPreviewApi.HandleId
    for idx, f in [0'i64, 48'i64, 114'i64]:
      let tk = clockApi.tickAt(f, plan.shot.rate).value
      let snap = samplerApi.samplePrepared(cp, tk).value
      let gpuRep = gpuPreviewApi.renderFrameGpu(session, snap, 320, 180, plan, withIndicator = false, style = gpuPreviewApi.psReference)
      doAssert gpuRep.issues.len == 0, "GPU preview render failed: " & $gpuRep.issues
      if idx == 0:
        firstHandle = gpuRep.value.programHandle
      else:
        doAssert gpuRep.value.timing.shaderCacheHit, "Expected shader cache hit on frame " & $f
      # Verify pixel parity against G2 CPU reference
      let cpuImg = refApi.draw(snap, 320, 180).value
      var maxChDelta = 0.0'f32
      for pi in 0 ..< cpuImg.rgba.len:
        for ch in 0 .. 2:
          let d = abs(gpuRep.value.image.rgba[pi][ch] - cpuImg.rgba[pi][ch])
          if d > maxChDelta: maxChDelta = d
      doAssert maxChDelta < 2e-3'f32, "GPU vs CPU psReference mismatch: " & $maxChDelta

    # Render studio-pbr + indicator
    let tk114 = clockApi.tickAt(114'i64, plan.shot.rate).value
    let snap114 = samplerApi.samplePrepared(cp, tk114).value
    let pbrRep = gpuPreviewApi.renderFrameGpu(session, snap114, 320, 180, plan, withIndicator = true, style = gpuPreviewApi.psStudioPbr)
    doAssert pbrRep.issues.len == 0, "GPU psStudioPbr render failed: " & $pbrRep.issues

    # Context loss invalidation + stale handle rejection + rebuild recovery
    let lostIssue = gpuPreviewApi.invalidateContext(session)
    doAssert lostIssue.code == "GL001"
    doAssert not gpuPreviewApi.isHandleValid(session, firstHandle)
    let rebuildIssues = gpuPreviewApi.rebuildGpuSession(session)
    doAssert rebuildIssues.len == 0, "rebuildGpuSession failed: " & $rebuildIssues
    let staleRep = gpuPreviewApi.renderFrameGpuWithHandle(session, firstHandle, snap114, 320, 180, plan, withIndicator = false)
    doAssert staleRep.issues.len == 1 and staleRep.issues[0].code == "GL001", "Expected GL001 for stale handle"

    let recoveredRep = gpuPreviewApi.renderFrameGpu(session, snap114, 320, 180, plan, withIndicator = true, style = gpuPreviewApi.psReference)
    doAssert recoveredRep.issues.len == 0, "Post-rebuild GPU render failed"

    gpuPreviewApi.destroyGpuSession(session)
    doAssert session.ledger.liveTotal() == 0'i32, "GPU session leaked resources: " & $session.ledger.liveTotal()

    # 2. G5-KERN GL compute dispatch parity + zero leaks
    let diskField = fieldsApi.pulsingDiskGpu()
    var fldSamples = newSeq[Vec4](129)
    for i in 0 ..< fldSamples.len:
      fldSamples[i] = [-0.06'f32 + float32(i mod 13) * 0.01'f32, -0.05'f32 + float32((i div 13) mod 10) * 0.011'f32, 0.0'f32, float32(i mod 7) * 0.09'f32]
    let cpuJets = fieldsApi.evalForwardBatch(diskField, fldSamples).value
    var devLedger: deviceApi.ResourceCounters
    let glRep = fieldsApi.dispatchField(diskField, fldSamples, preferHardware = preferHw, ledger = devLedger)
    doAssert glRep.issues.len == 0, "fieldsApi.dispatchField failed: " & $glRep.issues
    doAssert devLedger.liveTotal() == 0'i32, "fieldsApi.dispatchField leaked GL resources"
    for i in 0 ..< fldSamples.len:
      doAssert abs(glRep.value.jets[i].value - cpuJets[i].value) < 2e-5'f32
      if not cpuJets[i].derivUndefined:
        for k in 0 .. 3:
          doAssert abs(glRep.value.jets[i].d[k] - cpuJets[i].d[k]) < 2e-5'f32

proc main() =
  let tmpRoot = "/tmp/nim_anim_g5_int_" & $getCurrentProcessId()
  if dirExists(tmpRoot): removeDir(tmpRoot)
  createDir(tmpRoot)
  defer:
    if dirExists(tmpRoot): removeDir(tmpRoot)

  testDslAndMediaRoundTrip(tmpRoot)
  testFieldsAndCacheAndEvalAndMesh(tmpRoot)
  testGpuAndCoreCapabilities(tmpRoot)

  when defined(animWithGl):
    echo "PASS tests/integration/g5_test (full/GL, preferHw=" & $(getEnv("LIBGL_ALWAYS_SOFTWARE", "") != "1") & ")"
  else:
    echo "PASS tests/integration/g5_test (core/zero-GL)"

when isMainModule:
  main()
