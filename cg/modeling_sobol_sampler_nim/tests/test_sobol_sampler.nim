import std/[unittest, math]
import sobol_sampler_lib

suite "Owen-Scrambled Sobol QMC, ReSTIR & Light BVH":
  test "Owen-scrambled 2D Sobol achieves low discrepancy on unit square":
    const n = 256
    var bins: array[16, array[16, int]]
    let sx = pixelScrambleSeed(17'u32, 42'u32, 0'u32, 1'u32)
    let sy = pixelScrambleSeed(17'u32, 42'u32, 1'u32, 1'u32)
    for i in 0'u32 ..< uint32(n):
      let pt = sobolSample2D(i, 0, sx, sy)
      check pt[0] >= 0.0'f32 and pt[0] < 1.0'f32
      check pt[1] >= 0.0'f32 and pt[1] < 1.0'f32
      let bx = min(15, int(pt[0] * 16.0'f32))
      let by = min(15, int(pt[1] * 16.0'f32))
      inc bins[bx][by]
    # Exact (0,2)-net property of 256 Owen-scrambled Sobol samples: EVERY 16x16 cell gets exactly 1 sample!
    var occupied = 0
    for x in 0..<16:
      for y in 0..<16:
        if bins[x][y] == 1: inc occupied
    check occupied == 256

  test "ReSTIR reservoir unbiasedly estimates weighted integral":
    # Discrete target function f = [1, 4, 15, 20] -> exact sum = 40
    const f = [1.0'f32, 4.0'f32, 15.0'f32, 20.0'f32]
    const trials = 4096
    var estSum = 0.0'f64
    for t in 0..<trials:
      var res: Reservoir
      for k in 0..3:
        let u = sobolSample(uint32(t * 4 + k), k, pixelScrambleSeed(uint32(t), uint32(k), 2'u32, 99'u32))
        discard updateReservoir(res, int32(k), f[k], f[k], u)
      finalizeReservoir(res)
      estSum += float64(f[res.sampleIdx] * res.sampleWeight) * 4.0
    let meanEst = estSum / float64(trials)
    check abs(meanEst - 40.0) < 1.0

  test "Light BVH favors nearby bright emitters and sums PDFs to unity":
    var lights: seq[LightEntry]
    for i in 0..<64:
      let x = float32(i mod 8) * 2.0'f32
      let z = float32(i div 8) * 2.0'f32
      let pwr = if i == 0: 25.0'f32 else: 1.0'f32
      lights.add LightEntry(center: [x, 2.0'f32, z], power: pwr, emitterIdx: int32(i))
    let bvh = buildLightBvh(lights)
    check bvh.nodes.len > 1
    let probe = [0.2'f32, 0.0'f32, 0.2'f32]
    var hitsNear = 0
    var invPdfAvg = 0.0'f64
    const samples = 2048
    for s in 0..<samples:
      let u = (float32(s) + 0.5'f32) / float32(samples)
      let pick = sampleLightBvh(bvh, probe, u)
      check pick.emitterIdx in 0'i32..63'i32
      check pick.pdf > 0.0'f32 and pick.pdf <= 1.0001'f32
      if pick.emitterIdx == 0'i32: inc hitsNear
      invPdfAvg += 1.0 / (float64(pick.pdf) * float64(samples))
    # Nearby bright light (idx 0) should capture > 40% of samples!
    check hitsNear > samples * 4 div 10
    # Unbiasedness check: E[1 / p(i)] == N_emitters (64)
    check abs(invPdfAvg - 64.0) < 2.0
