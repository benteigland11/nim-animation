## Let three spills run down a small candle and set, then mesh the result.
import std/math
import wax_run_lib

var run = newWaxRun(waxSpec(radius = 0.003, length = 0.05), seed = 7)
for (angle, volume) in [(0.3, 9e-9), (0.35, 11.25e-9), (2.6, 6.75e-9)]:
  run.spill(angle, volume)
  run.advance(1.5)
  echo "after ", round(run.seconds, 1), " s: ", run.beads.len, " still moving, lowest wax ",
    round(run.lowest*1000, 1), " mm down"
run.advance(10)
echo "all set: ", run.beads.len == 0, ", ", round(run.volume*1e9, 2), " cubic mm"
let mesh = run.waxMesh
echo "surface of ", mesh.triangles.len, " triangles"
