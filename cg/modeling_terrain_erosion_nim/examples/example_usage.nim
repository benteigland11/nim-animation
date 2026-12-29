import std/[math, strutils]
import ../src/terrain_erosion_lib

const
  cols = 32
  rows = 32

var heights = newSeq[float32](cols * rows)
for z in 0..<rows:
  for x in 0..<cols:
    let fx = float32(x) / float32(cols - 1) - 0.5'f32
    let fz = float32(z) / float32(rows - 1) - 0.5'f32
    heights[z * cols + x] = 0.45'f32 * (fx * fx + fz * fz) - 0.08'f32 * exp(-(fx * fx + fz * fz) / 0.03'f32)

var cfg = defaultErosionConfig()
cfg.droplets = 1500
let field = erodeTerrain(heights, cols, cellSize = 0.1'f32, cfg = cfg)
var maxWater = 0.0'f32
var maxFlow = 0.0'f32
for i in 0..<field.elevation.len:
  if field.waterDepth[i] > maxWater: maxWater = field.waterDepth[i]
  if field.flow[i] > maxFlow: maxFlow = field.flow[i]
echo "Eroded ", cols, "x", rows, " terrain: maxFlow=", formatFloat(maxFlow, ffDecimal, 3),
     " maxPuddleDepth=", formatFloat(maxWater, ffDecimal, 4), " m"
