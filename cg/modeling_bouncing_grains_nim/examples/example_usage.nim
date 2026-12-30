## Shake a table with two still lines and count where the grains end up.
import std/math
import bouncing_grains_lib

proc shake(x, z: float32): Shake =
  let w = abs(cos(float32(PI)*x/0.1'f32))
  Shake(speed: 0.4'f32*w, acceleration: 700'f32*w)

var bed = scatterGrains(bedSpec(), 3000, 1)
for step in 0..<1200: bed.advance(1/600, shake)
var columns: array[24, int]
for g in bed.grains:
  if g.phase != lost: inc columns[clamp(int((g.x+0.12)/0.01), 0, 23)]
echo "grains per centimetre: ", columns
echo "phases: ", bed.counts
