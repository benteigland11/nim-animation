## Plates cut from a skin are shut when shut, stay rigid, and never pass through
## each other, whichever way the change is going.
import std/[math, strutils]
import sculpt/[api, assemblyaudit, bustle, clearance, forms, plating, shapes, surface]

func panel(u, v: float32): Vec3 = vec3(0.05'f32 * sin(PI.float32 * v), 0.25'f32 + 0.45'f32 * v, 1.9'f32 * (1 - u))
const cols = 7
const rows = 3
const crew = hands(cols, 0.10, 0.70, late = 0.6)
let skin = platesOf(panel, cols, rows)
let steel = enamel(vec3(0.5, 0.5, 0.5), 1, 0.3)
doAssert skin.plates.len == cols * rows

proc machine(trail: Trail): Sculpture =
  for c in 0 ..< cols:
    var row: array[rows, Work]
    for r in 0 ..< rows: row[r] = crew[c].work(trail, after = 0.05'f32 * r.float32)
    for r, pose in skin.columnAt(c, row, closeUp = 0.05, tilt = 14):
      let m = root().child("plate" & $c & "_" & $r, pose)
      result.put(m, "face", skin.plates[skin.at(c, r)].face, steel)
      result.put(m, "shell", skin.plates[skin.at(c, r)].shell, steel)

proc group(id: string): string = id.split('/')[1]
let shut = machine(trail(0'f32))
for p in shut.pieces:
  doAssert abs(p.toWorld.cols[3][0]) + abs(p.toWorld.cols[3][1]) + abs(p.toWorld.cols[3][2]) < 1e-4, "a shut plate has moved"

# Start, think better of it, go back, then go through with it.
let track = shapeTrack([ask(0, 0), ask(0.2, 1), ask(0.75, 0), ask(1.7, 1)], perSecond = 0.9)
var busiest = 0
var afterLanding = 0
for i in 0 .. 170:
  let t = i.float32 / 48
  let art = machine(track.trail(t))
  for j, p in art.pieces: requireRigidStock(shut.pieces[j], p)
  let hits = art.assemblyCrossings(group)
  doAssert hits.len == 0, "at " & $t & " s " & hits[0].pieceA & " passes through " & hits[0].pieceB
  let b = bustle(art, machine(track.trail(t + 1 / 24'f32)))
  busiest = max(busiest, b.motions)
  if t > track.settledAt: afterLanding = max(afterLanding, b.motions)
doAssert busiest >= 18, "the plates move in step: " & $busiest
doAssert afterLanding >= 5, "everything stopped with the body: " & $afterLanding
doAssert bustle(machine(track.trail(9)), machine(track.trail(9.04))).motions == 1
doAssert not compiles(hands(1, 0, 1))
echo "plating ok: up to ", busiest, " of ", cols * rows, " plates moving on their own, ", afterLanding, " after the body lands"
