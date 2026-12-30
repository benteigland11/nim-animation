## A chain never stretches, meets itself, and turns its sprockets at its own speed.
import std/math
import sculpt/[chaindrive, forms, surface]

let c = chainLoop(26, 0.04, 0.07)
doAssert abs(2 * c.reach + Turn * c.radius - 26 * 0.04) < 1e-5
for k in 0 .. 200:
  let travel = k.float32 * 0.0071'f32 - 0.6'f32
  for i in 0 ..< c.links:
    let here = c.linkAt(i, travel).apply(localPoint(0, 0.02, 0)).rawVec3
    let next = c.linkAt((i + 1) mod c.links, travel).apply(localPoint(0, -0.02, 0)).rawVec3
    doAssert length(here - next) < 0.0016, "the chain came apart at link " & $i
# On the sprocket, a tooth and the pin beside it move together.
let was = c.linkAt(0, c.reach + 0.03).apply(localPoint(0, 0, 0)).rawVec3 - vec3(0, 0.5'f32 * c.reach, 0)
let now = c.linkAt(0, c.reach + 0.05).apply(localPoint(0, 0, 0)).rawVec3 - vec3(0, 0.5'f32 * c.reach, 0)
let turned = sprocketTurn(c, 0.02).apply(localPoint(was[0], was[1], 0)).rawVec3
doAssert length(turned - now) < 0.0015
for inner in [true, false]: doAssert linkStock(0.04, 0.05, inner).triangles.len > 40
doAssertRaises(ValueError): discard chainLoop(7, 0.04, 0.07)
doAssertRaises(ValueError): discard chainLoop(8, 0.04, 0.07)
echo "chain ok"
