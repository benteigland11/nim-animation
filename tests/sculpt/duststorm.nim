## A dust storm: streaks ride the wind, the box hides its edges, lightning is made of strokes.
import std/[math, unittest]
import sculpt/[compose, duststorm, studio, atmosphere, openair, forms, dunes]

let storm = dustStorm(visibility = 120, toward = 1.2, speed = 16)

suite "dust storm":
  test "streaks ride the wind":
    # Move with the wind and nothing changes. Stand still and it does.
    var still, along = 0'f32
    for i in 0..200:
      let p = vec3(i.float32 * 0.7'f32, 3, i.float32 * 0.31'f32)
      let a = storm.thickness(p, 2)
      let moved = p + vec3(sin(1.2'f32), 0, cos(1.2'f32)) * 16
      along = max(along, abs(a - storm.thickness(moved, 3)))
      still = max(still, abs(a - storm.thickness(p, 3)))
    check along < 0.02
    check still > 0.15

  test "the mean is the storm asked for, with snakes low down":
    var high, low = 0'f64
    var n = 0
    for x in 0..90:
      for z in 0..90:
        high += storm.thickness(vec3(x.float32 * 2.3'f32, 6, z.float32 * 2.3'f32), 0)
        low += storm.thickness(vec3(x.float32 * 2.3'f32, 0.1, z.float32 * 2.3'f32), 0)
        inc n
    check high / n.float64 in 0.6..1.1
    check low > high * 1.2

  test "the box ends in clear air":
    let air = storm.stormAir(vec3(0, 2, 0), vec3(0, 2, 30))
    check air.bounded
    var within = 0'f32
    for x in -10..10:
      for z in 0..9: within += air.shape(worldPoint(x.float32, 3, 10 + z.float32 * 3.5'f32)) / 210
    check within > 0.3
    for p in [worldPoint(0, 3, -1.5), worldPoint(0, 15, 25), worldPoint(0, 3, 56.5)]: check air.shape(p) < 0.02

  test "a flash is several strokes, dark before and after":
    let f = LightningFlash(at: 1, from0: vec3(0, 1, 0), power: 1)
    check f.flicker(0.9) == 0
    var peaks = 0
    var last, before = 0'f32
    for i in 0..600:
      let b = f.flicker(0.95'f32 + i.float32 * 0.001'f32, shutter = 0.001)
      if last > before and last >= b and last > 0.2: inc peaks
      before = last; last = b
    check peaks in 3..5
    check f.flicker(2.2) < 1e-3

  test "lightning whitens the dust and only while it lasts":
    var light = Studio()
    light.openAir.horizon = vec3(0.3, 0.17, 0.08)
    var same = light
    check same.lightning([LightningFlash(at: 5, from0: vec3(0, 1, 1), power: 6)], 1) == 0
    check same.openAir == light.openAir
    check light.lightning([LightningFlash(at: 5, from0: vec3(0, 1, 1), power: 6)], 5) > 1
    check light.openAir.horizon[2] / light.openAir.horizon[0] > 0.6
    check dot(light.sun.axis, unit(vec3(0, 1, 1))) > 0.999

  test "bad storms are refused":
    expect ValueError: discard dustStorm(visibility = 2)
    expect ValueError: discard lookDustStorm(gloom = 2)
    check lookDustStorm(90).climate.extinction[1] > lookDustStorm(200).climate.extinction[1]

  test "wheels raise more dust the faster they went, behind them and never ahead":
    proc go(speed: float32): proc(t: float32): Vec3 = (proc(t: float32): Vec3 = vec3(0, 0, speed * t))
    proc raised(speed: float32): tuple[thick, ahead, behind: float32] =
      var air = storm.stormAir(vec3(0, 1, speed - 48), vec3(0, 1, speed + 10))
      let bare = air.bake(nil, Tick(0))
      air.wheelDust(storm, go(speed), 1, seed = 3)
      let grid = air.bake(nil, Tick(0))
      for i in 0..100:
        let z = speed - 45 + i.float32 * 0.5'f32  # The whole trail. A fast car spreads it out.
        for (g, sign) in [(grid, 1'f32), (bare, -1'f32)]:
          result.thick -= sign * ln(max(1e-6'f32, g.integrate(vec3(-4, 0.8, z), vec3(1, 0, 0), 0, 8).transmission))
      for i in 0..40:
        let d = i.float32 * 0.1'f32
        result.ahead += 1 - grid.integrate(vec3(-3, 0.6, speed + 1.5'f32 + d), vec3(1, 0, 0), 0, 6).transmission
        result.behind += 1 - grid.integrate(vec3(-3, 0.6, speed - 1.5'f32 - d), vec3(1, 0, 0), 0, 6).transmission
    let quick = raised(50); let slow = raised(12)
    check quick.thick > slow.thick * 1.5
    check quick.behind > quick.ahead * 2
    check abs(raised(0.5).thick) < 1e-4

  test "a lamp is found wherever the machine has carried it":
    var art = Sculpture()
    let car = root().child("car", moveBy(4, 0, 9))
    art.put(car, "body", blockMesh(vec3(2, 1, 4)), enamel(vec3(0.1, 0.1, 0.1), 0, 0.5))
    art.put(car, "lampLeft", ball(0.1, 12, 8), enamel(vec3(0, 0, 0), 0, 0.5, glow = vec3(9, 9, 9)), moveBy(-0.6, 0.5, 2))
    art.put(car, "lampRight", ball(0.1, 12, 8), enamel(vec3(0, 0, 0), 0, 0.5, glow = vec3(9, 9, 9)), moveBy(0.6, 0.5, 2))
    check length(art.lampOf("/car/lamp") - vec3(4, 0.5, 11)) < 0.02
    expect ValueError: discard art.lampOf("/car/body")
