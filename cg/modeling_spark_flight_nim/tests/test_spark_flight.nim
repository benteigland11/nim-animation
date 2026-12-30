import std/[unittest, math]
import spark_flight_lib

func size(v: Triple): float32 = sqrt(v[0]*v[0]+v[1]*v[1]+v[2]*v[2])

suite "Spark Flight":
  let spec = sparkSpec()
  test "a heavy grain follows gravity and a fine one is stopped by the air":
    let big = spec.launch(0, [0'f32, 0, 0], [10'f32, 5, 0], 0.004)
    check abs(big.position(0.2)[0]-2) < 0.06
    check abs(big.position(0.2)[1]-(1-0.5*9.81*0.04).float32) < 0.06
    let fine = spec.launch(0, [0'f32, 0, 0], [30'f32, 0, 0], 0.00006)
    check fine.position(1)[0] < 2.5
    check fine.velocity(0.05)[0] < 13
  test "position is continuous and never under the floor":
    let f = spec.launch(2, [0'f32, 1.5, 0], [6'f32, 1, -3], 0.0009, floor = 0, seed = 9)
    check f.turns.len >= 2
    var last = f.position(2)
    for i in 1..2000:
      let t = 2+f.life*i.float32/2000
      let p = f.position(t)
      check p[1] >= -1e-3
      check size([p[0]-last[0], p[1]-last[1], p[2]-last[2]]) < 12*f.life/2000+1e-4
      last = p
  test "a bounce turns it up again with less energy":
    let f = spec.launch(0, [0'f32, 2, 0], [4'f32, 0, 0], 0.001, floor = 0)
    let t = f.turns[0]
    let (a, b) = (f.velocity(t-1e-3), f.velocity(t+1e-3))
    check a[1] < 0
    check b[1] > 0
    check size(b) < size(a)
  test "it burns hotter, then cools until it is dark, and big grains last longer":
    let f = spec.launch(0, [0'f32, 0, 0], [1'f32, 0, 0], 0.0005)
    check f.temperature(0) == spec.start
    check abs(f.temperature(f.rise)-spec.peak) < 1
    check abs(f.temperature(f.life)-spec.dark) < 2
    check f.alive(f.life*0.9) and not f.alive(f.life*1.01) and not f.alive(-0.1)
    check spec.launch(0, [0'f32, 0, 0], [1'f32, 0, 0], 0.0002).life < f.life*0.6
  test "colour goes from yellow to red as brightness collapses":
    let (hot, cool) = (incandescence(2100), incandescence(1400))
    check abs(hot[0]-1) < 1e-4
    check hot[1]/hot[0] > 1.6*cool[1]/cool[0]
    check hot[2] < hot[1] and hot[1] < hot[0]
    check hot[1]/hot[0] > 0.2 and hot[1]/hot[0] < 0.36 # Orange, not yellow.
    check cool[0] < hot[0]/100
  test "a burst shares the metal and carries on":
    let f = spec.launch(0, [0'f32, 5, 0], [20'f32, 0, 0], 0.0008)
    let pieces = spec.burst(f, 0.1, 5, 4)
    check pieces.len == 5
    var metal, drift = 0'f32
    for p in pieces:
      metal += p.radius*p.radius*p.radius
      drift += p.velocity(0.1)[0]/5
      check p.born == 0.1'f32
    check metal < f.radius*f.radius*f.radius*1.35
    check abs(drift-f.velocity(0.1)[0]) < 3
  test "the same seed gives the same flight":
    let a = spec.launch(0, [0'f32, 1, 0], [3'f32, 2, 1], 0.0006, floor = 0, seed = 5)
    let b = spec.launch(0, [0'f32, 1, 0], [3'f32, 2, 1], 0.0006, floor = 0, seed = 5)
    check a == b
  test "bad input is refused":
    expect ValueError: discard sparkSpec(gravity = 0)
    expect ValueError: discard sparkSpec(restitution = 2)
    expect ValueError: discard sparkSpec(peak = 1000)
    expect ValueError: discard spec.launch(0, [0'f32, 0, 0], [1'f32, 0, 0], 0)
    expect ValueError: discard spec.launch(0, [NaN.float32, 0, 0], [1'f32, 0, 0], 0.001)
    expect ValueError: discard incandescence(0)
