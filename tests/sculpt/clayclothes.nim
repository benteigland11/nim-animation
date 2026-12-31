## Clay hangs clothes on the posed body. Renders go on simulating them.
import sculpt/[dynamics, clayclothes]

const (cols, rows) = (6, 5)
let cut = patch(cols, rows, proc(u, v: float32): Point[Local] = localPoint(u, 0, -v))
func body(t: Tick): seq[Point[Local]] =
  ## A table that climbs 0.2 m each second.
  let high = 0.2'f32 * int64(t).float32 / 48000'f32
  for row in 0..rows:
    for col in 0..cols:
      result.add localPoint(col.float32 / cols.float32, high, -row.float32 / rows.float32)

proc covered(): (Simulation, Fabric) =
  var world: System
  let cloth = world.fabric(cut, mass = 0.2)
  world.pin(cloth.node(0), func(t: Tick): Point[Local] = body(t)[0])
  world.drapeOver(cloth, body, cut.vertices, clearance = metres(0.01))
  (world.simulate(settings(stepTicks = 200)), cloth)

proc flag(): Simulation =
  var world: System
  let cloth = world.fabric(cut, mass = 0.2)
  world.pin(cloth.node(0), func(t: Tick): Point[Local] = localPoint(0, 0, 0))
  world.simulate(settings(stepTicks = 200))

movementOnly = true
let (hung, cloth) = covered()
let late = hung.sample(Tick(48000))
doAssert hung.stats.steps == 0, "Clay simulates nothing"
for i in 1..<cut.vertices.len:
  let gap = late.position(cloth.node(i)).y - 0.2'f32
  doAssert abs(gap - 0.01) < 1e-5, "Cloth hangs at its clearance from the moved body"
doAssert abs(late.position(cloth.node(0)).y - 0.2) < 1e-5, "A sewn point stays sewn"
discard hung.sample(Tick(0))
doAssert hung.sample(Tick(48000)).positions == late.positions, "Any frame, in any order"

let waving = flag()
discard waving.sample(Tick(2000))
doAssert waving.stats.steps > 0, "Cloth with no body under it is still simulated"

movementOnly = false
let (worn, _) = covered()
discard worn.sample(Tick(2000))
doAssert worn.stats.steps > 0, "Renders simulate"
discard hung.sample(Tick(9600))
doAssert hung.stats.steps == 0, "What was dressed for clay stays so"
echo "PASS clay clothes"
