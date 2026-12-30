## Raceway structures: sound meshes at the sizes asked for, cheap enough to repeat.
import std/[math, unittest]
import sculpt/[compose, raceway]

func bounds(m: Mesh): tuple[low, high: Vec3] =
  result = (vec3(1e9, 1e9, 1e9), vec3(-1e9, -1e9, -1e9))
  for v in m.vertices:
    for k in 0..2:
      result.low[k] = min(result.low[k], v.rawVec3[k])
      result.high[k] = max(result.high[k], v.rawVec3[k])

func outward(m: Mesh): bool =
  ## Normals agree with the winding, bar a few at folded rims.
  var against = 0
  for t in m.triangles:
    let a = m.vertices[t[0]].rawVec3
    let n = cross(m.vertices[t[1]].rawVec3 - a, m.vertices[t[2]].rawVec3 - a)
    if dot(n, m.normals[t[0]].rawVec3 + m.normals[t[1]].rawVec3 + m.normals[t[2]].rawVec3) < 0: inc against
  against * 100 <= m.triangles.len

suite "raceway":
  test "every structure is sound":
    for (name, s) in {"tower": floodTower(), "stand": grandstand(24, 8), "open stand": grandstand(12, 5, roof = false),
        "board": scoreboard(), "gate": raceGate(), "bridge": brokenBridge()}:
      checkpoint name
      s.body.validate()
      check s.body.varying.len == s.body.vertices.len
      check s.body.outward
      if s.lamps.triangles.len > 0: s.lamps.validate()

  test "sizes are the ones asked for":
    let t = floodTower(height = 30).body.bounds
    check t.high[1] in 28'f32..33'f32
    let s = grandstand(40, 12).body.bounds
    check abs(s.high[0] - s.low[0] - 40) < 1.5
    let g = raceGate(wide = 11, tall = 8).body.bounds
    check g.high[1] in 8'f32..9.5'f32

  test "old racers are car sized, stand on the ground and differ":
    var seen: seq[float32]
    for kind in OldRacer:
      checkpoint $kind
      let car = racerBody(kind, vec3(0.5, 0.1, 0.1))
      car.body.validate()
      car.lamps.validate()
      check car.body.outward
      let b = car.body.bounds
      check abs(b.low[1]) < 0.03
      check b.high[2] - b.low[2] in 4'f32..5.6'f32
      check b.high[0] - b.low[0] in 1.7'f32..2.4'f32
      let size = (b.high[2] - b.low[2]) * 100 + b.high[1]
      check size notin seen
      seen.add size
      check car.body.triangles.len < 16000

  test "a grid has a slot for everyone and marks lead away":
    let grid = startGrid()
    check grid.slots.len == 100
    grid.paint.validate()
    for s in grid.slots: check s.z < 0
    let marks = dragMarks(grid.slots, (x: 80'f32, z: -900'f32), far = 300)
    marks.validate()
    check marks.bounds.low[2] < -250

  test "a number lies on the roof and one lamp can be picked":
    let car = racerBody(coupe, vec3(0.6, 0.2, 0.02))
    let twelve = car.roofNumber("12")
    twelve.validate()
    let b = twelve.bounds
    check b.low[1] > 1.1 and b.high[1] < 1.35
    check car.oneLamp(1).bounds.low[0] > 0
    check car.oneLamp(1).triangles.len * 2 == car.lamps.triangles.len
    expect ValueError: discard car.roofNumber("12", z = 9)
    expect ValueError: discard car.roofNumber("1a")

  test "a stand folds where it is hit and stays whole elsewhere":
    let whole = grandstand(50, 10)
    let broken = whole.folded(-8, 0.9)
    broken.body.validate()
    var here, away = 0'f32
    for i, v in whole.body.vertices:
      let moved = length(broken.body.vertices[i].rawVec3 - v.rawVec3)
      if abs(v.rawVec3[0] + 8) < 1 and v.rawVec3[1] > 6: here = max(here, moved)
      if v.rawVec3[0] > 20: away = max(away, moved)
    check here > 3
    check away < 0.05
    check whole.folded(0, 0).body == whole.body

  test "an arm's chain hangs from its tip":
    let arm = towArm(height = 13, reach = 9)
    for m in [arm.mast, arm.boom, arm.lamps, arm.chain]: m.validate()
    let tip = arm.boomTip(0)
    check abs(tip[2] - 9) < 1e-4 and tip[1] > 13
    check arm.chain.bounds.high[1] < 0.1

  test "wind piles sand low in front and long behind":
    let ahead = driftBy(0, 4, 0, 0, 1, 2.3, 0, 0, 0.6)
    let before = driftBy(0, -4, 0, 0, 1, 2.3, 0, 0, 0.6)
    check ahead > before * 2
    check driftBy(0, 0, 0, 0, 1, 2.3, 0, 0, 0.6) > 0.55
    check driftBy(30, 0, 0, 0, 1, 2.3, 0, 0, 0.6) < 1e-4

  test "ground follows the height it was given":
    let m = groundMesh(proc(x, z: float32): float32 = 0.3'f32 * sin(x * 0.2'f32), 3, 5, around = 90, reach = 200)
    m.validate()
    for v in m.vertices: check abs(v.rawVec3[1] - 0.3'f32 * sin(v.rawVec3[0] * 0.2'f32)) < 1e-4
    expect ValueError: discard floodTower(height = 2)
    expect ValueError: discard relic(sand = 3)

  test "tyre tracks follow the car, and each wheel when it spins":
    var line: seq[Vec3]
    for i in 0..30: line.add vec3(0, 0, i.float32)
    let two = tyreTracks(line, 1.6, 0.3)
    two.validate()
    check abs(two.bounds.high[0] - 0.95) < 1e-4 and abs(two.bounds.low[0] + 0.95) < 1e-4
    var loops: array[2, seq[Vec3]]
    for i in 0..60:
      for k, s in [-0.8'f32, 0.8]: loops[k].add vec3(s * cos(i.float32 * 0.05'f32), 0, i.float32 * 0.2'f32 - s * sin(i.float32 * 0.05'f32))
    let spun = tyreTracks(loops, 0.3)
    spun.validate()
    check spun.triangles.len == 240
    expect ValueError: discard tyreTracks([line[0]])
    # With room to grow, the mesh keeps its size and its ruts stay where they were.
    let early = tyreTracks([line[0..9]], 0.3, room = 40)
    let late = tyreTracks([line], 0.3, room = 40)
    early.validate()
    check early.triangles == late.triangles and early.vertices.len == late.vertices.len
    check early.vertices[0..15] == late.vertices[0..15]
    check abs(early.bounds.high[2] - 9) < 1e-4 and abs(late.bounds.high[2] - 30) < 1e-4
    expect ValueError: discard tyreTracks([line], 0.3, room = 20)

  test "a track wall has a post to flick past every few metres":
    let wall = trackWall(80, 4, seed = 5)
    wall.body.validate()
    let b = wall.body.bounds
    check b.high[1] in 2.5'f32..5'f32 and b.high[2] - b.low[2] in 74'f32..84'f32
    var tops: seq[int]
    for v in wall.body.vertices:
      let p = v.rawVec3
      if p[1] > 2.2:
        let k = int(p[2] / 4)
        if k notin tops: tops.add k
    check tops.len > 13
    expect ValueError: discard trackWall(2)
