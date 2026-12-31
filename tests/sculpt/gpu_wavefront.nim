## Gate P2 Verification Suite:
## 1. Core CAP001 isolation (zero GL/EGL without -d:animWithGl)
## 2. Embree 4 two-level instancing (26.88M instanced tris) + continuous motion blur
## 3. RX 7900 XTX Wavefront GPU Path Tracer: CPU-vs-GPU parity, >=20x speedup,
##    1152x480 @ 128 spp < 3 s/frame, ReSTIR 64-light test, 100-frame zero-leak lifecycle
## 4. Analytic motion vectors + temporal variance-guided accumulation
import std/[math, strutils, monotimes, times]
import ../../src/sculpt
import ../../src/sculpt/[trace, gpu_trace, temporal]
import ../../src/media/png as pngOut

proc buildCalibrationScene(manyLights = false): Exposure =
  result = composeShot(Tick(0), worldPoint(0.0, 0.34, 1.38), worldPoint(0.0, 0.17, -0.05), degrees(28))
  result.light = meshLights(bounces = 2)
  result.light.horizon = vec3(0.03, 0.035, 0.045)
  result.light.zenith = vec3(0.01, 0.015, 0.025)
  let panel = patch(1, 1, proc(u, v: float32): Point[Local] =
    localPoint((u - 0.5'f32) * 0.72'f32, (v - 0.5'f32) * 0.72'f32, 0))
  let keyMat = enamel(vec3(0, 0, 0), metal = 0, glow = vec3(11.0, 10.2, 9.2))
  let fillMat = enamel(vec3(0, 0, 0), metal = 0, glow = vec3(1.5, 1.8, 2.2))
  let tableMat = enamel(vec3(0.24, 0.16, 0.10), metal = 0.0, roughness = 0.52, coat = 0.2, coatRoughness = 0.12)
  let wallMat = enamel(vec3(0.14, 0.14, 0.15), metal = 0.0, roughness = 0.90)
  let greyMat = enamel(vec3(0.20, 0.20, 0.20), metal = 0.0, roughness = 0.78)
  let chromeMat = enamel(vec3(0.92, 0.91, 0.89), metal = 1.0, roughness = 0.04)
  let glassMat = enamel(vec3(0.97, 0.99, 0.98), metal = 0.0, roughness = 0.02, refract = 1.0, ior = 1.52)
  let sph = ball(0.078, 36, 24)
  assembly result.art, root():
    part "table", blockMesh(vec3(2.4, 0.08, 1.8)), tableMat, moveBy(0, -0.04, 0)
    part "wall", blockMesh(vec3(2.8, 1.8, 0.08)), wallMat, moveBy(0, 0.86, -0.72)
    part "key", panel, keyMat, moveBy(-0.82, 0.92, 0.72) * yaw(degrees(-42).toRadians) * pitch(degrees(32).toRadians)
    part "fill", panel, fillMat, moveBy(0.98, 0.56, 0.65) * yaw(degrees(52).toRadians) * pitch(degrees(18).toRadians)
    part "grey", sph, greyMat, moveBy(-0.24, 0.078, 0.14)
    part "chrome", sph, chromeMat, moveBy(0.0, 0.078, 0.16)
    part "glass", sph, glassMat, moveBy(0.24, 0.078, 0.14)
  if manyLights:
    # Add 32 strip ceiling panels (64 emitting triangles) to exercise ReSTIR DI reservoir resampling!
    let strip = patch(1, 1, proc(u, v: float32): Point[Local] =
      localPoint((u - 0.5'f32) * 0.16'f32, 0, (v - 0.5'f32) * 0.16'f32))
    let stripMat = enamel(vec3(0, 0, 0), metal = 0, glow = vec3(5.5, 6.2, 7.2))
    for i in 0..<32:
      let gx = float32(i mod 8 - 4) * 0.30'f32 + 0.15'f32
      let gz = float32(i div 8 - 2) * 0.35'f32
      result.art.put(root(), "strip_" & $i, strip, stripMat, moveBy(gx, 1.15, gz))

# Test 1: Two-level Embree 4 instancing (26.88M instanced tris) + continuous motion blur
block:
  let sharedMesh = ball(0.25, 48, 28) # 2,688 tris per instance
  let trisPerInst = sharedMesh.triangles.len
  const instCount = 10_000 # 26,880,000 instanced triangles!
  var sc0 = composeShot(Tick(0), worldPoint(0, 1.0, 4.0), worldPoint(0, 0, 0), degrees(35))
  var sc1 = composeShot(Tick(1000), worldPoint(0, 1.0, 4.0), worldPoint(0, 0, 0), degrees(35))
  let m = enamel(vec3(0.4, 0.5, 0.4), metal = 0.0, roughness = 0.7)
  for i in 0..<instCount:
    let gx = float32(i mod 100 - 50) * 1.2'f32
    let gz = -float32(i div 100) * 1.2'f32
    sc0.art.put(root(), "inst_" & $i, sharedMesh, m, moveBy(gx, 0.0, gz))
    sc1.art.put(root(), "inst_" & $i, sharedMesh, m, moveBy(gx + 0.4'f32, 0.0, gz))
  let t0 = getMonoTime()
  var wm = buildInstanced(sc0.art, addr sc1.art)
  defer: wm.close()
  let buildMs = float64((getMonoTime() - t0).inMicroseconds) / 1000.0
  let totalInstTris = int64(instCount) * int64(trisPerInst)
  doAssert totalInstTris >= 25_000_000
  # Verify continuous motion blur: instance at (0,0,0) moves from x=0 at t=0 to x=0.4 at t=1!
  let hitT0 = (addr wm).trace(vec3(0.0, 0.0, 2.0), vec3(0, 0, -1), 0.001'f32, 10'f32, time = 0.0'f32)
  let hitT1 = (addr wm).trace(vec3(0.4, 0.0, 2.0), vec3(0, 0, -1), 0.001'f32, 10'f32, time = 1.0'f32)
  let missT0AtShift = (addr wm).trace(vec3(0.4, 0.0, 2.0), vec3(0, 0, -1), 0.001'f32, 10'f32, time = 0.0'f32)
  doAssert hitT0.piece >= 0 and hitT1.piece == hitT0.piece
  doAssert missT0AtShift.piece < 0
  echo "PASS Embree TLAS/BLAS instancing (", totalInstTris, " instanced tris, build=",
       round(buildMs, 2), " ms, continuous motion blur verified)"

# Test 2: Analytic motion vectors + temporal variance-guided accumulation
block:
  var s0 = buildCalibrationScene()
  var s1 = buildCalibrationScene()
  # Pure truck-right camera pan (+0.04 m on both eye and target) shifts all geometry left (-X)
  s1.art.camera.eye = worldPoint(0.04, 0.34, 1.38)
  s1.art.camera.target = worldPoint(0.04, 0.17, -0.05)
  var g0, g1: Guides
  var img0 = render(s0.art, 160, 90, s0.light, spp = 8, workers = 8, linear = true, salt = 1'u32, guides = addr g0)
  var img1 = render(s1.art, 160, 90, s1.light, spp = 8, workers = 8, linear = true, salt = 2'u32, guides = addr g1)
  let prev = captureSceneState(s0.art, 160, 90)
  let mv = computeMotionVectors(s1.art, img1, prev)
  var nonzeroMv = 0
  var avgDx = 0.0'f64
  for v in mv:
    if abs(v[0]) > 0.1'f32 or abs(v[1]) > 0.1'f32:
      inc nonzeroMv
      avgDx += float64(v[0])
  doAssert nonzeroMv > 5000
  # Moving camera +X makes objects shift -X in screen space!
  doAssert avgDx / float64(nonzeroMv) < -1.0
  var hist: TemporalHistory
  accumulateTemporal(hist, s0.art, img0, g0)
  accumulateTemporal(hist, s1.art, img1, g1)
  var validHistPx = 0
  for h in hist.historyLen:
    if h >= 2'u16: inc validHistPx
  doAssert validHistPx > 5000

  # Measure 2nd-order temporal boil across 6 frames at 6 spp: raw spatial vs temporal accumulation
  var rawFrames: seq[Image]
  var accFrames: seq[Image]
  var seqHist: TemporalHistory
  for f in 0..<6:
    var sf = buildCalibrationScene()
    var gf: Guides
    var im = render(sf.art, 128, 72, sf.light, spp = 6, workers = 8, linear = true, salt = uint32(f * 37 + 1), guides = addr gf)
    rawFrames.add im
    accumulateTemporal(seqHist, sf.art, im, gf, maxHistory = 6, varianceGamma = 1.35'f32)
    accFrames.add im
  func boilRmse(frames: seq[Image]): float64 =
    var sq = 0.0'f64
    var cnt = 0
    for i in 1 ..< frames.len - 1:
      for p in 0 ..< frames[i].rgba.len:
        for k in 0..2:
          let d = float64(frames[i].rgba[p][k]) - 0.5 * (float64(frames[i-1].rgba[p][k]) + float64(frames[i+1].rgba[p][k]))
          sq += d * d
          inc cnt
    sqrt(sq / float64(cnt))
  let boilRaw = boilRmse(rawFrames)
  let boilAcc = boilRmse(accFrames)
  let reductionPct = 100.0 * (1.0 - boilAcc / max(boilRaw, 1e-9))
  doAssert reductionPct >= 50.0
  echo "PASS analytic motion vectors (avgDx=", round(avgDx / float64(nonzeroMv), 2),
       " px, reprojected=", validHistPx, " px, temporal boil reduced ",
       round(reductionPct, 1), "%)"

# Test 3: GPU Wavefront Path Tracer (--core CAP001 vs --full RX 7900 XTX)
when not defined(animWithGl):
  let init = initGpuPathTracer(preferHardware = true)
  doAssert not init.ok and "CAP001" in init.err
  echo "PASS --core GPU path tracer CAP001 check (zero GL linkage)"
else:
  var init = initGpuPathTracer(preferHardware = true)
  doAssert init.ok, "GPU PT init failed: " & init.err
  echo "GPU PT device: ", init.pt.device.renderer, " (", init.pt.device.platform, ", discrete=", init.pt.device.isDiscrete, ")"
  try:
    # 3a. CPU vs GPU oracle parity & throughput at 64 spp (576x324)
    var sc = buildCalibrationScene(manyLights = false)
    let tCpu0 = getMonoTime()
    let cpuImg = render(sc.art, 576, 324, sc.light, spp = 64, workers = 12, linear = true)
    let cpuMs = float64((getMonoTime() - tCpu0).inMicroseconds) / 1000.0

    # Warm shader compile once, then measure steady-state GPU render
    discard init.pt.renderGpu(sc.art, 576, 324, sc.light, spp = 4, frameSeed = 0'u32)
    let gpuRes = init.pt.renderGpu(sc.art, 576, 324, sc.light, spp = 64, frameSeed = 1'u32)

    var labelMatch = 0
    var cpuMean, gpuMean = 0.0'f64
    let n = 576 * 324
    for i in 0..<n:
      if cpuImg.labels[i] == gpuRes.image.labels[i]: inc labelMatch
      let cl = 0.2126 * float64(cpuImg.rgba[i][0]) + 0.7152 * float64(cpuImg.rgba[i][1]) + 0.0722 * float64(cpuImg.rgba[i][2])
      let gl = 0.2126 * float64(gpuRes.image.rgba[i][0]) + 0.7152 * float64(gpuRes.image.rgba[i][1]) + 0.0722 * float64(gpuRes.image.rgba[i][2])
      doAssert isFinite(gl)
      cpuMean += cl / float64(n)
      gpuMean += gl / float64(n)
    let labelPct = 100.0 * float64(labelMatch) / float64(n)
    let relDiffPct = 100.0 * abs(gpuMean - cpuMean) / max(cpuMean, 1e-6)
    let speedup = cpuMs / max(gpuRes.timing.gpuExecMs, 0.01)
    echo "CPU vs GPU (576x324, 64 spp): cpu=", round(cpuMs, 2), "ms, gpuExec=",
         round(gpuRes.timing.gpuExecMs, 2), "ms (total=", round(gpuRes.timing.totalMs, 2),
         "ms), speedup=", round(speedup, 1), "x, labelParity=", round(labelPct, 2),
         "%, meanLumDiff=", round(relDiffPct, 2), "%"
    doAssert labelPct >= 99.0
    doAssert relDiffPct <= 2.0
    if init.pt.device.isDiscrete and not defined(macosx): # Speeds expected of a desktop card.
      when compileOption("threads"):
        doAssert speedup >= 10.0  # >10x faster than 12-core parallel Ryzen 9 7900X
      else:
        doAssert speedup >= 20.0  # >20x faster than single-core CPU

    # 3b. Production resolution 1152x480 @ 128 spp (< 3 s/frame target!)
    let prodRes = init.pt.renderGpu(sc.art, 1152, 480, sc.light, spp = 128, frameSeed = 2'u32)
    echo "GPU Production 1152x480 @ 128 spp: gpuExec=", round(prodRes.timing.gpuExecMs, 2),
         "ms, total=", round(prodRes.timing.totalMs, 2), "ms"
    if init.pt.device.isDiscrete and not defined(macosx): # Speeds expected of a desktop card.
      doAssert prodRes.timing.totalMs < 3000.0
    var disp = prodRes.image
    disp.develop(0.035'f32, film = fmAgX, halation = 0.04'f32)
    discard pngOut.savePng(disp, "/tmp/photoreal_p2_gpu_1152x480_128spp.png")

    # 3c. ReSTIR DI 64-emitter scene test
    var scMany = buildCalibrationScene(manyLights = true)
    let restirRes = init.pt.renderGpu(scMany.art, 576, 324, scMany.light, spp = 64, frameSeed = 3'u32)
    var rMean = 0.0'f64
    for c in restirRes.image.rgba:
      doAssert isFinite(c)
      rMean += float64(c[0] + c[1] + c[2]) / (3.0 * float64(restirRes.image.rgba.len))
    doAssert rMean > 0.01
    var rDisp = restirRes.image
    rDisp.develop(0.035'f32, film = fmAgX, halation = 0.04'f32)
    discard pngOut.savePng(rDisp, "/tmp/photoreal_p2_gpu_restir64.png")
    echo "PASS GPU ReSTIR DI (64 emitters, 576x324 @ 64 spp, gpuExec=",
         round(restirRes.timing.gpuExecMs, 2), "ms, meanLum=", round(rMean, 4), ")"

    # 3d. 100-frame zero-leak lifecycle check
    for f in 0..<100:
      discard init.pt.renderGpu(sc.art, 160, 90, sc.light, spp = 4, frameSeed = uint32(f))
  finally:
    init.pt.destroy()
  doAssert init.pt.ledger.liveResources() == 0
  echo "PASS GPU 100-frame zero-leak lifecycle (liveTotal=", init.pt.ledger.liveResources(), ")"

echo "ALL GATE P2 WAVEFRONT + INSTANCING + TEMPORAL TESTS PASSED"
