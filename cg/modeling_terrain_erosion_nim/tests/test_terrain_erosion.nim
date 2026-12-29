import std/[math, unittest]
import ../src/terrain_erosion_lib

suite "terrain erosion and hydrology":
  test "carves drainage channels, deposits sediment, pools puddles, and computes capillary wetness":
    const cols = 48
    const rows = 48
    var h = newSeq[float32](cols * rows)
    for z in 0..<rows:
      for x in 0..<cols:
        let fx = float32(x) / float32(cols - 1) - 0.5'f32
        let fz = float32(z) / float32(rows - 1) - 0.5'f32
        # Gentle valley with a closed basin depression near the center
        let hill = 0.65'f32 * (fx * fx * 2.2'f32 + fz * fz * 1.2'f32) + 0.12'f32 * sin(fx * 11.0'f32) * cos(fz * 9.0'f32)
        let basin = -0.14'f32 * exp(-(fx * fx + fz * fz) / 0.025'f32)
        h[z * cols + x] = hill + basin

    var cfg = defaultErosionConfig()
    cfg.droplets = 2500
    cfg.thermalIters = 8
    let res = erodeTerrain(h, cols, cellSize = 0.08'f32, cfg = cfg)
    check res.cols == cols
    check res.rows == rows
    check res.elevation.len == h.len

    var maxSed = 0.0'f32
    var maxWater = 0.0'f32
    var wetCount = 0
    var diffSum = 0.0'f32
    for i in 0..<h.len:
      check res.elevation[i] == res.elevation[i] # finite
      check res.flow[i] >= 0.0'f32 and res.flow[i] <= 1.0'f32
      check res.wetness[i] >= 0.0'f32 and res.wetness[i] <= 1.0'f32
      if res.sediment[i] > maxSed: maxSed = res.sediment[i]
      if res.waterDepth[i] > maxWater: maxWater = res.waterDepth[i]
      if res.wetness[i] > 0.6'f32: inc wetCount
      diffSum += abs(res.elevation[i] - h[i])

    check diffSum > 0.05'f32
    check maxSed > 0.0005'f32
    check maxWater > 0.02'f32
    check wetCount > 20

  test "thermal weathering slumps steep cliff into talus":
    const cols = 24
    const rows = 24
    var h = newSeq[float32](cols * rows)
    for z in 0..<rows:
      for x in 0..<cols:
        h[z * cols + x] = if x < 12: 1.2'f32 else: 0.0'f32
    var cfg = defaultErosionConfig()
    cfg.droplets = 0
    cfg.thermalIters = 20
    let res = erodeTerrain(h, cols, cellSize = 0.1'f32, cfg = cfg)
    var talusSum = 0.0'f32
    for v in res.talus: talusSum += v
    check talusSum > 0.1'f32

  test "hardness map protects bedrock from hydraulic erosion":
    const cols = 32
    const rows = 32
    var h = newSeq[float32](cols * rows)
    var hard = newSeq[float32](cols * rows)
    for z in 0..<rows:
      for x in 0..<cols:
        h[z * cols + x] = float32(rows - z) * 0.04'f32
        hard[z * cols + x] = if x < 16: 0.98'f32 else: 0.0'f32
    var cfg = defaultErosionConfig()
    cfg.droplets = 3000
    cfg.thermalIters = 0
    let res = erodeTerrain(h, cols, cellSize = 0.08'f32, cfg = cfg, hardness = hard)
    var hardDelta = 0.0'f32
    var softDelta = 0.0'f32
    for z in 2 ..< rows - 2:
      for x in 2 ..< cols - 2:
        let d = abs(res.elevation[z * cols + x] - h[z * cols + x])
        if x < 14: hardDelta += d
        elif x > 18: softDelta += d
    check softDelta > hardDelta * 3.0'f32

  test "bilinear sampleField interpolates cleanly and rejects invalid inputs":
    let grid = @[0.0'f32, 1.0'f32, 2.0'f32, 3.0'f32]
    check abs(sampleField(grid, 2, 2, 0.5'f32, 0.5'f32) - 1.5'f32) < 1e-5'f32
    expect(ValueError):
      discard erodeTerrain(@[0.0'f32, 1.0'f32], 2)
