## Ordinary buildings: real openings, rooms behind the glass, dirt, lamps.
import std/[math, strutils, unittest]
import sculpt/[compose, livedin]

func hit(m: Mesh; o, d: Vec3): float32 =
  ## Nearest distance along the ray, or infinity.
  result = Inf
  for t in m.triangles:
    let a = m.vertices[t[0]].rawVec3
    let e = m.vertices[t[1]].rawVec3 - a
    let f = m.vertices[t[2]].rawVec3 - a
    let p = cross(d, f)
    let det = dot(e, p)
    if abs(det) < 1e-9'f32: continue
    let s = o - a
    let u = dot(s, p) / det
    let q = cross(s, e)
    let v = dot(d, q) / det
    if u < 0 or v < 0 or u + v > 1: continue
    let far = dot(f, q) / det
    if far > 1e-4'f32 and far < result: result = far

suite "buildings":
  test "every kind stays inside its outline":
    for kind in BuildingKind:
      for seed in 1'u32..6:
        for tall in [1.5'f32, 3.4'f32, 9.5'f32]:
          let b = raiseBuilding(planBuilding(kind, 11, 8, tall, seed))
          for m in [b.walls, b.roof, b.parts, b.glass]:
            for v in m.vertices:
              let p = v.rawVec3
              check abs(p[0]) < 6.25'f32 and abs(p[2]) < 4.75'f32
              check p[1] > -0.01'f32 and p[1] <= tall + b.plan.roofRise + 0.01'f32
          check (b.glass.triangles.len > 0) == (tall >= 3) or tall == 3.4'f32
  test "windows are holes with a room behind them":
    for kind in BuildingKind:
      let b = raiseBuilding(planBuilding(kind, 14, 9, 9, 3))
      var seen = 0
      for t in 0..<b.glass.triangles.len div 2:
        var mid = vec3(0, 0, 0)
        for k in b.glass.triangles[2 * t]: mid = mid + b.glass.vertices[k].rawVec3 * (1'f32 / 3)
        if mid[2] < 4: continue  # The front only.
        let eye = vec3(mid[0], mid[1], 12'f32)
        let look = vec3(0, 0, -1)
        let pane = b.glass.hit(eye, look)
        check b.walls.hit(eye, look) > pane + 1     # No wall in the hole.
        check pane > 7.6'f32                 # Set back into the wall.
        check b.parts.hit(eye, look) < pane + 3.2'f32   # Something behind it.
        inc seen
      check seen >= 4
  test "dirt starts under sills and copings":
    let b = raiseBuilding(planBuilding(renderedFlats, 14, 9, 9, 3))
    var under, top = 0
    for i, v in b.walls.varying:
      if abs(v[1]) < 1e-4'f32: inc under
      if abs(v[2]) < 1e-4'f32: inc top
      check v[1] >= -1e-3'f32 and v[2] >= -1e-3'f32
    check under > 8 and top > 8
  test "lamps":
    proc lamps(lit: float32): int =
      for v in raiseBuilding(planBuilding(renderedFlats, 14, 9, 12, 3, lit)).parts.varying:
        if v[0] > 1: inc result
    check lamps(0) == 0 and lamps(0.5) > 20 and lamps(1) > lamps(0.5)
    let noon = lampsLit(vec3(0, 1, 0), vec3(0.18, 0.28, 0.46))
    let dusk = lampsLit(vec3(0.9, 0.19, 0), vec3(0.09, 0.12, 0.26))
    let night = lampsLit(vec3(0, 0.4, 0), vec3(0.015, 0.030, 0.072))
    check noon == 0 and dusk > 0 and dusk < night and night > 0.4
  test "kept, varied and checked":
    let plan = planBuilding(terrace, 9, 8, 6, 7)
    check building(plan) == building(plan)
    check raiseBuilding(plan).parts.vertices.len == building(plan).parts.vertices.len
    check raiseBuilding(planBuilding(terrace, 9, 8, 6, 8)).parts.vertices.len != building(plan).parts.vertices.len
    expect ValueError: discard planBuilding(terrace, 0, 8, 6)
    expect ValueError: discard planBuilding(terrace, 9, NaN, 6)
    expect ValueError: discard planBuilding(terrace, 9, 8, 6, lit = 2)
  test "one call, and a yard gets them by default":
    var art = Sculpture()
    art.addBuilding(root(), "mill", moveBy(0, 0, -14), brickWorks, wide = 16, tall = 9)
    check art.pieces.len == 4 and string(art.pieces[0].id).endsWith("mill/walls")
    var ring = Sculpture()
    ring.neighbours(root(), 12, vec3(0.5, 0.4, 0.5), lit = 0.45)
    var glass, lamps, lines = 0
    for p in ring.pieces:
      let id = string(p.id)
      if id.endsWith("/glass"): inc glass
      if "pole_line" in id: inc lines
      if id.endsWith("/parts"):
        for v in p.mesh.varying:
          if v[0] > 1: inc lamps
    check glass >= 8 and lamps > 0 and lines > 0

architecturalRoom salon:
  size = (7.0, 8.0, 3.6)
  wall left:
    frenchArchWindows(count = 2)

suite "outside a room's windows":
  proc outside(lk: SceneLook; pristine = false): tuple[houses, slabs, lamps: int; top: float32] =
    let sc = composeScene("salon"):
      set:
        room salonSpec()
      cameras:
        cut "a", at = secs(0.0), eye = (2.0, 1.6, 3.0), aim = (-3.0, 1.6, 0.0), mm = 24, fstop = 8.0
    # Set after the room on purpose: the street follows the look all the same.
    sc.stage.withClimate(lk.climate)
    if pristine: sc.stage.withPristine()
    for p in sc.compileEdit().compositionAt(Tick(0))(Tick(0)).art.pieces:
      let id = string(p.id)
      if "house_" in id:
        inc result.houses
        for i, v in p.mesh.vertices:
          result.top = max(result.top, apply(p.toWorld, v).rawVec3[1])
          if id.endsWith("/parts") and p.mesh.varying[i][0] > 1: inc result.lamps
      if "sky_haze" in id: inc result.slabs
  test "a real street, dark at night, and the old panels when pristine":
    let day = outside(lookGoldenHourSalon(wsLeft))
    check day.houses == 12 and day.slabs == 0 and day.lamps == 0
    check day.top < 4.4'f32  # Low enough for the sun to reach the sill.
    check outside(lookNightPort()).lamps > 0
    let old = outside(lookGoldenHourSalon(wsLeft), pristine = true)
    check old.houses == 0 and old.slabs == 1
