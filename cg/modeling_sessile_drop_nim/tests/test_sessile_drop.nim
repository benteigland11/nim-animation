import std/[unittest, math]
import sessile_drop_lib

proc settle(field: var DropField, seconds: float64) =
  field.advance(seconds, field.calmForcing)

suite "sessile drop":
  test "a weightless drop approaches its contact angle as cells shrink":
    proc restingAngle(cells: int): float64 =
      # Thick liquid so ringing dies quickly.
      var field = dropField(liquidSpec(viscosity = 4e-5, contactDeg = 60, gravity = 0.01), size = 0.008, cells = cells)
      field.addDrop(0, 0, 0.0022, 0.0010)
      let before = field.volume
      field.settle(0.10)
      check abs(field.volume/before-1) < 1e-9
      check field.drops.len == 1
      # Recover the angle of a spherical cap from its volume and height.
      var top = 0.0
      for h in field.height: top = max(top, h)
      top -= field.film
      let base = sqrt((6*field.volume/(PI*top)-top*top)/3)
      radToDeg(2*arctan(top/base))
    let coarse = restingAngle(40)
    let fine = restingAngle(64)
    checkpoint "angles " & $coarse & " " & $fine
    check abs(fine-60) < 7
    check abs(fine-60) < abs(coarse-60)

  test "opposed pulls split one drop and a calm dish rejoins the halves":
    const n = 72
    var field = dropField(liquidSpec(drag = 25), size = 0.028, cells = n)
    field.addDrop(0, 0, 0.004, 0.0022)
    let before = field.volume
    var forcing = field.calmForcing
    for i in 0..<field.height.len:
      let p = field.position(i mod n, i div n)
      forcing.pushX[i] = 16*sin(PI*clamp(p[0]/0.0055, -1.0, 1.0))
      forcing.restX[i] = -90*p[0]
      forcing.restZ[i] = -90*p[1]
    field.advance(0.07, forcing, proc(t: float64): Drive = (lift: 0.0, push: 1.0))
    let halves = field.drops
    check halves.len == 2
    if halves.len == 2:
      check halves[0][2] < 1.05*halves[1][2]
      check abs(halves[0][0]+halves[1][0]) < 1e-4
    let split = dropMesh(field.height, n, field.size, 2*field.film)
    check split.triangles.len > 100
    field.advance(0.5, forcing)
    let whole = field.drops
    check whole.len == 1
    check abs(whole[0][0]) < 5e-4
    check whole[0][2] > 0.7*before  # The rest still coats the plate.
    check abs(field.volume/before-1) < 1e-9

  test "drag calms a ringing drop":
    proc ringing(drag: float64): float64 =
      var field = dropField(liquidSpec(drag = drag), size = 0.014, cells = 40)
      field.addDrop(0, 0, 0.004, 0.0022, stretch = 0.25)
      field.settle(0.10)
      let last = field.height
      field.settle(0.004)
      for i, h in field.height: result += abs(h-last[i])
    check ringing(60) < 0.5*ringing(2)

  test "a mesh is closed with outward normals":
    var field = dropField(liquidSpec(), size = 0.012, cells = 48)
    field.addDrop(0.0003, 0.0002, 0.003, 0.0018)
    let mesh = dropMesh(field.height, field.cells, field.size, 4*field.film)
    var volume = 0.0
    for t in mesh.triangles:
      let a = mesh.vertices[t[0]]
      let b = mesh.vertices[t[1]]
      let c = mesh.vertices[t[2]]
      volume += (a[0]*(b[1]*c[2]-b[2]*c[1])-a[1]*(b[0]*c[2]-b[2]*c[0])+a[2]*(b[0]*c[1]-b[1]*c[0]))/6
    check volume > 0.5*field.volume and volume < field.volume
    for n in mesh.normals: check abs(n[0]*n[0]+n[1]*n[1]+n[2]*n[2]-1) < 1e-4

  test "invalid input is rejected":
    expect ValueError: discard liquidSpec(contactDeg = 120)
    expect ValueError: discard liquidSpec(drag = -1)
    expect ValueError: discard dropField(liquidSpec(), cells = 4)
    var field = dropField(liquidSpec())
    expect ValueError: field.addDrop(0, 0, 0, 1)
    expect ValueError: field.advance(0.1, Forcing())
    expect ValueError: field.advance(0, field.calmForcing)
