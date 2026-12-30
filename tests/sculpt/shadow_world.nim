## A kept shadow world answers as a fresh one does, and builds only what changed.
import std/[random, math]
import sculpt/[api, trace, shadow_world]

const squash = Pose(cols: [[1'f32, 0, 0, 0], [0'f32, 1.7, 0, 0], [0'f32, 0, 0.6, 0], [0'f32, 0, 0, 1]])  # A stretched part.

proc stage(turn: float32; bump: Mesh; gone = false): Sculpture =
  result.put(root(), "ground", ball(6), enamel(vec3(0.4, 0.4, 0.4)), moveBy(0, -6, 0))
  for i in 0..5:
    let a = i.float32 * 1.05'f32 + turn
    result.put(root(), "ball" & $i, ball(0.35), enamel(vec3(0.5, 0.1, 0.1)), moveBy(2 * cos(a), 0.6, 2 * sin(a)) * yaw(Radians(a)) * squash)
  if not gone: result.put(root(), "bump", bump, enamel(vec3(0.2, 0.5, 0.1)), moveBy(0, 1.2, 0))

proc agree(kept, fresh: var WorldMesh): int =
  var r = initRand(7)
  template pick(a, b: float32): float32 = a + (b - a) * r.rand(1.0).float32
  for i in 0..<20000:
    let o = vec3(pick(-4, 4), pick(0.05, 4), pick(-4, 4))
    let d = unit(vec3(pick(-1, 1), pick(-1, 1), pick(-1, 1)))
    if blocked(addr kept, o, d, 8) != blocked(addr fresh, o, d, 8): inc result

var world: ShadowWorld
var bump = ball(0.5)
for frame in 0..4:
  # The mesh is edited where it stands, as a deforming body is.
  if frame == 3:
    for v in bump.vertices.mitems: v = localPoint(v.rawVec3[0] * 1.6'f32, v.rawVec3[1], v.rawVec3[2])
  let art = stage(frame.float32 * 0.3'f32, bump, gone = frame == 4)
  var kept = world.follow(art)
  var fresh = build(art)
  let differ = agree(kept, fresh)
  echo "frame ", frame, " built ", world.built, " kept ", world.reused, " rays that differ ", differ, " of 20000"
  doAssert differ <= 4, "a kept world must answer as a fresh one"  # Rays that graze an edge may round either way.
  case frame
  of 0: doAssert world.built == 8
  of 3: doAssert world.built == 1 and world.reused == 7, "only the changed mesh is built again"
  of 4: doAssert world.built == 0 and world.reused == 7
  else: doAssert world.built == 0 and world.reused == 8, "moving parts keep their structure"
  kept.close()
  fresh.close()
world.close()
var again = world.follow(stage(0, bump))
doAssert world.built == 8, "a closed world starts afresh"
again.close()
world.close()
echo "shadow_world ok"
