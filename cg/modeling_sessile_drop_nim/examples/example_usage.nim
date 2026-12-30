## Pull one drop in two, let a shallow dish bring the halves together, and mesh them.
## Keep a drop at least ten films tall and thirty cells wide.
import std/math
import sessile_drop_lib

const cells = 72
var field = dropField(liquidSpec(drag = 25), size = 0.028, cells = cells)
field.addDrop(0, 0, radius = 0.004, height = 0.0022)
let poured = field.volume

var forcing = field.calmForcing
for i in 0..<field.height.len:
  let p = field.position(i mod cells, i div cells)
  forcing.pushX[i] = 16*sin(PI*clamp(p[0]/0.0055, -1.0, 1.0)) # Outward along X.
  forcing.restX[i] = -90*p[0]                                 # The dish.
  forcing.restZ[i] = -90*p[1]

proc report(moment: string) =
  echo moment, ": ", field.drops.len, " drop(s)"
  for d in field.drops: echo "  x = ", round(d[0]*1000, 1), " mm, ", round(d[2]*1e9, 1), " microlitres"

report "poured"
field.advance(0.07, forcing, proc(t: float64): Drive = (lift: 0.0, push: 1.0))
report "pulled apart"
let mesh = dropMesh(field.height, cells, field.size, 2*field.film)
echo "  surface of ", mesh.triangles.len, " triangles"
field.advance(0.5, forcing)
report "at rest again"
echo "volume kept: ", round(100*field.volume/poured, 3), " %"
