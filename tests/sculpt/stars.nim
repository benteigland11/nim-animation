## Star counts and brightness follow the real sky.
import std/[math, unittest]
import sculpt/[compose, stars]

suite "stars":
  let sky = starDome(3000, seed = 4)
  test "all of them are there, above the horizon and facing in":
    var n = 0
    for c in sky.classes:
      c.mesh.validate()
      n += c.mesh.triangles.len
      for t in c.mesh.triangles:
        let a = c.mesh.vertices[t[0]].rawVec3
        check a[1] > -0.06'f32 * sky.radius
        check dot(cross(c.mesh.vertices[t[1]].rawVec3 - a, c.mesh.vertices[t[2]].rawVec3 - a), a) < 0
    check n == 3000
  test "faint ones outnumber bright ones":
    var bright, faint = 0
    for c in sky.classes:
      if c.light[1] > 20: bright += c.mesh.triangles.len
      if c.light[1] < 1: faint += c.mesh.triangles.len
    check bright > 0
    check faint > bright * 20
  test "they crowd along the Milky Way":
    let pole = unit(vec3(0.55, 0.45, -0.70))
    var near = 0
    for c in sky.classes:
      for t in c.mesh.triangles:
        if abs(dot(unit(c.mesh.vertices[t[0]].rawVec3), pole)) < 0.12: inc near
    check near.float > 3000 * 0.12 * 1.4
  test "dawn puts them out":
    var art = Sculpture()
    art.putStars(sky, worldPoint(0, 2, 0), 0)
    check art.pieces.len == 0
    art.putStars(sky, worldPoint(0, 2, 0))
    check art.pieces.len == sky.classes.len
    expect ValueError: discard starDome(size = 5)
    check lookFirstLight(sunElevDeg = 8).climate.sunColor[0] > lookFirstLight(sunElevDeg = 1).climate.sunColor[0] * 3'f32
