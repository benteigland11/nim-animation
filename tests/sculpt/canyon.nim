## A slot canyon: room for a car, walls to drive on, arches to go under, and blades
## of sun that reach the floor where they were asked for and nowhere else.
import std/[math, unittest]
import sculpt/[compose, canyon, trace]

let sun = sunFromAngles(176, 66)
let slot = canyon(length = 160, sun = sun, seed = 3, rooms = [(at: 100'f32, wide: 7'f32)],
  arches = [CanyonArch(at: 70, ceiling: 5.6, thick: 6, long: 7)], blades = [30'f32, 52, 120])

suite "canyon":
  test "a car fits along the whole floor":
    for i in 0..320:
      let z = i.float32 * 0.5'f32
      for h in [0.2'f32, 0.8, 1.5, 2.2]:
        let wide = slot.wallAt(1, z, h) - slot.wallAt(-1, z, h)
        check wide > 2.4
        check slot.wallAt(1, z, h) - slot.middleAt(z) > 1.2 and slot.middleAt(z) - slot.wallAt(-1, z, h) > 1.2
    check slot.wallAt(1, 100, 1) - slot.wallAt(-1, 100, 1) > slot.wallAt(1, 45, 1) - slot.wallAt(-1, 45, 1) + 2

  test "an arch closes above its ceiling and nowhere else":
    check slot.wallAt(1, 70, 8.5) < slot.wallAt(-1, 70, 8.5)
    check slot.wallAt(1, 70, 4) - slot.wallAt(-1, 70, 4) > 2.4
    check slot.wallAt(1, 80, 8.5) - slot.wallAt(-1, 80, 8.5) > 1

  test "poses keep their wheels on the rock":
    let f = slot.onFloor(45).apply(localPoint(0, 0, 0)).rawVec3
    check abs(f[1] - slot.floorAt(f[0], f[2])) < 1e-4
    for side in [-1'f32, 1]:
      let pose = slot.onWall(side, 45, 3.2)
      let p = pose.apply(localPoint(0, 0, 0)).rawVec3
      let roof = pose.apply(localPoint(0, 1, 0)).rawVec3
      check abs(p[0] - slot.wallAt(side, 45, 3.2)) < 0.6
      check (roof[0] - p[0]) * side < -0.5  # The roof points at the other wall.
      let nose = pose.apply(localPoint(0, 0, 1)).rawVec3
      check nose[2] > p[2] + 0.5

  test "the mesh is sound and rock faces the air":
    let made = slot.canyonMesh(40, detail = 0.5, reach = 200)
    made.rock.validate()
    made.floor.validate()
    var art = Sculpture()
    art.putCanyon(root(), made)
    var world = build(art)
    # From the middle of the slot both walls are where they were promised.
    for z in [20'f32, 45, 110]:
      for side in [-1'f32, 1]:
        let eye = vec3(slot.middleAt(z), 1.5, z)
        let far = abs(slot.wallAt(side, z, 1.5) - eye[0])
        check not (addr world).blocked(eye, vec3(side, 0, 0), far - 0.12'f32)
        check (addr world).blocked(eye, vec3(side, 0, 0), far + 0.12'f32)
    # Sun reaches the floor in every blade, and hardly anywhere else.
    for b in slot.blades:
      check not (addr world).blocked(vec3(slot.middleAt(b), 0.4, b), slot.sun, 400)
    var lit, asked = 0
    for z in 12..148:
      var close = 1000'f32
      for b in slot.blades: close = min(close, abs(z.float32 - b))
      if close < 3: continue
      inc asked
      if not (addr world).blocked(vec3(slot.middleAt(z.float32), 0.4, z.float32), slot.sun, 400): inc lit
    checkpoint $lit & " of " & $asked
    check lit * 5 < asked
    world.close()

  test "rubble leaves a way through":
    let fallen = slot.rubble(120, lane = 2.4)
    fallen.validate()
    for v in fallen.vertices:
      let p = v.rawVec3
      # Only small stones lie in the lane.
      if abs(p[0] - slot.middleAt(p[2])) < 0.9: check p[1] < 0.75

  test "a cliff faces out over the drop, whichever way it looks":
    func edge(x: float32): float32 = 3 * sin(x * 0.05'f32)
    proc flat(x, z: float32): float32 = 2
    for toward in [1'f32, -1]:
      let wall = cliff(edge, flat, 40, toward, 0, 60, detail = 0.4)
      wall.validate()
      var low = 1e9'f32
      var facing, all = 0
      for i, v in wall.vertices:
        let p = v.rawVec3
        low = min(low, p[1])
        # The face never hollows back past where the sand ends.
        if p[1] < 0: check (p[2] - edge(p[0])) * toward > -4
        if p[1] in -25'f32..0'f32:
          inc all
          if wall.normals[i].rawVec3[2] * toward > 0: inc facing
      check abs(low + 38) < 0.5
      check facing * 10 > all * 9
    expect ValueError: discard cliff(edge, flat, 40, 0.5)

  test "bad requests are refused":
    expect ValueError: discard canyon(length = 5)
    expect ValueError: discard canyon(sun = vec3(1, 0.1, 0), blades = [50'f32])
    expect ValueError: discard canyon(arches = [CanyonArch(at: 50, ceiling: 30, thick: 20, long: 5)])
    expect ValueError: discard slot.canyonMesh(0, detail = 0)

  test "dust takes its light from the real sun":
    var sky = atelier()
    check sky.airSun.energy == sky.key  # A painted studio has no other.
    sky.useMeshLights = true
    sky.sun = sunlight(Direction[World](sun), vec3(9, 8, 6), degrees(0.5))
    when defined(sculptPristine): check sky.airSun.energy == sky.key
    else:
      check length(sky.airSun.toward - sun) < 1e-5
      check sky.airSun.energy == sky.sun.energy
