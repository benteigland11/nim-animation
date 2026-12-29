import std/math
import ../src/ornament_layout_lib

proc main() =
  let line = computeLineFrames([-3.0'f32, 0.0'f32, 0.0'f32], [3.0'f32, 0.0'f32, 0.0'f32], pitch = 0.12'f32)
  let ring = computeRingFrames(radius = 0.18'f32, count = 16, yOffset = 2.4'f32)
  var pts, nrms: seq[Vec2f]
  for i in 0..24:
    let a = float32(PI) * (1.0'f32 - float32(i) / 24.0'f32)
    pts.add [cos(a) * 0.9'f32, sin(a) * 0.7'f32]
    nrms.add [cos(a), sin(a)]
  let arch = computePlanarCurveFrames(pts, nrms, count = 15)
  let wall = computeMasonryLayout(
    wallW = 6.0'f32, wallH = 3.6'f32, courseH = 0.34'f32, blockW = 0.65'f32, mortarGap = 0.011'f32,
    openings = [WallOpening(kind: woSemicircularArch, centerX: 0.0'f32, sillY: 0.0'f32, springY: 2.3'f32, width: 1.6'f32, archRise: 0.7'f32)]
  )
  echo "Line frames: ", line.len, " | Ring frames: ", ring.len,
       " | Arch frames: ", arch.len, " | Clipped masonry blocks: ", wall.len

main()
