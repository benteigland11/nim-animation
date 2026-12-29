import std/math
import ../src/moulding_profile_lib

proc main() =
  var cornice = initMouldingSpec()
  cornice.addSegment(filletSeg(12.0'f32))
  cornice.addSegment(cavettoSeg(28.0'f32, 32.0'f32, steps = 6))
  cornice.addSegment(filletSeg(10.0'f32))
  cornice.addSegment(cymaRectaSeg(45.0'f32, 50.0'f32, steps = 8))
  cornice.addSegment(filletSeg(14.0'f32))

  let samples = sampleProfile(cornice)
  let path = [
    [-500.0'f32, 0.0'f32, 0.0'f32],
    [ 500.0'f32, 0.0'f32, 0.0'f32],
    [ 500.0'f32, 0.0'f32, -500.0'f32],
  ]
  let swept = sweepMoulding(samples, path, closed = false)
  let fluted = revolveFluted(samples, sides = 36, flutes = 12, fluteDepth = 4.0'f32,
                             fluteStartY = 10.0'f32, fluteEndY = 95.0'f32)

  var spandrel: seq[Vec2f] = @[[-200.0'f32, 0.0'f32]]
  for i in 0..8:
    let a = float32(PI) * (1.0'f32 - float32(i) / 8.0'f32)
    spandrel.add [cos(a) * 120.0'f32, sin(a) * 120.0'f32]
  spandrel.add [200.0'f32, 0.0'f32]
  spandrel.add [200.0'f32, 240.0'f32]
  spandrel.add [-200.0'f32, 240.0'f32]
  let extruded = extrudePolygon(spandrel, depth = 80.0'f32)

  echo "Swept cornice triangles: ", swept.triangles.len
  echo "Fluted revolve triangles: ", fluted.triangles.len
  echo "Concave spandrel triangles: ", extruded.triangles.len

main()
