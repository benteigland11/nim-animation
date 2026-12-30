## Giant dunes: slopes sand can hold, cars that stand on them, and sand that moves.
import std/[math, unittest]
import sculpt/compose

let field = duneField(seed = 6)
var ridge: CrestLine
for line in field.lines:
  if line.packed: ridge = line

suite "dunes":
  test "sand stands no steeper than it can":
    let m = field.duneMesh(0, 0, around = 300)
    m.validate()
    var steep, sand = 0
    for t in m.triangles:
      let a = m.vertices[t[0]].rawVec3; let b = m.vertices[t[1]].rawVec3; let c = m.vertices[t[2]].rawVec3
      let n = cross(b - a, c - a)
      check n[1] > 0
      if min(a[1], min(b[1], c[1])) < 0: continue
      inc sand
      if n[1] / length(n) < cos(degToRad(36'f32)): inc steep
    check sand > 10000 and steep * 100 < sand
    expect ValueError: discard field.duneMesh(0, 0, around = 3)

  test "the mesh lies on the field, close up and far away":
    let m = field.duneMesh(20, 90, around = 300)
    for i in countup(0, m.vertices.high, 97):
      let v = m.vertices[i].rawVec3
      let high = field.heightAt(v[0], v[2])
      if high > 0: check abs(v[1] - high) < 0.02
      else: check v[1] <= 0  # Past the sand the mesh dips under the floor.

  test "a car stands on the packed ridge with its wheels down":
    for along in [60'f32, 160, 330]:
      let p = ridge.alongCrest(along)
      check field.spotAt(p.x, p.z).packed > 0.5
      let pose = field.standOn(p.x, p.z, p.heading)
      check abs(pose.apply(localPoint(0, 0, 0)).rawVec3[1] - field.heightAt(p.x, p.z)) < 0.4
      for corner in [(-0.9'f32, -1.4'f32), (0.9'f32, -1.4'f32), (-0.9'f32, 1.4'f32), (0.9'f32, 1.4'f32)]:
        let w = pose.apply(localPoint(corner[0], 0, corner[1])).rawVec3
        check abs(w[1] - field.heightAt(w[0], w[2])) < 0.45

  test "something under the sand lifts it where it is and nowhere else":
    check burrow(0, 0, 0, 0, 0, 2, 1.5).lift > 1.2
    check burrow(0, 40, 0, 0, 0, 2, 1.5) == default(Stir)
    let m = field.duneMesh(0, 300, around = 200)
    let same = m.stirred(proc(x, z: float32): Stir = burrow(x, z, 0, 300, 0, 2, 1.5))
    var moved = 0
    for i in 0..m.vertices.high:
      if m.vertices[i].rawVec3 != same.vertices[i].rawVec3: inc moved
    check moved > 50 and moved < m.vertices.len div 2
    same.validate()

  test "a slide starts at its crack, runs downhill, and carries dust":
    let slide = field.slideOf(fromX = 0)
    check slide.slideAt(0, slide.slideFront(0, 1).crestZ + 30, 0) == default(Stir)
    var last = 0'f32
    for s in [1'f32, 3, 6, 9]:
      let f = slide.slideFront(0, s)
      check f.front > last
      last = f.front
      let at = f.crestZ + slide.toward * f.front
      let dust = field.slideDust(slide, s)
      if s > 2:
        check slide.slideAt(0, at, s).lift > 1
        check slide.slideAt(0, at - slide.toward * f.front * 0.5'f32, s).churn > 0.5
      check slide.slideAt(0, at + slide.toward * 40, s) == default(Stir)
      check dust(worldPoint(0, field.heightAt(0, at) + 400, at)) == 0
    # It spreads along the crest, so far columns let go later.
    check slide.slideFront(0, 1).front > 0 and slide.slideFront(300, 1).front == 0
    var air = mist(worldPoint(-10, 0, -10), worldPoint(10, 10, 10), 0.1, vec3(1, 1, 1), [9, 9, 9])
    let bare = air.bake(nil, Tick(0)).integrate(vec3(0, 5, -10), vec3(0, 0, 1), 0, 20).transmission
    air.shape = proc(p: Point[World]): float32 = 0
    check bare < 0.2
    check air.bake(nil, Tick(0)).integrate(vec3(0, 5, -10), vec3(0, 0, 1), 0, 20).transmission > 0.99
