import std/[unittest, math]
import candle_flame_lib

func reach(f: Flame): float64 =
  for s in f.sections(24): result = max(result, s.p[1]-f.wick[1])

suite "candle flame":
  test "a still flame stands upright at its stated height":
    var f = newFlame(flameSpec(), [0.1, 0.2, 0.3])
    f.advance(0.3)
    check abs(f.reach/f.spec.height-1) < 0.08
    for s in f.sections(16):
      check abs(s.p[0]-0.1) < 1e-9
      check abs(s.p[2]-0.3) < 1e-9
      check s.radius <= f.spec.radius*1.0001
    check abs(f.power-1) < 0.1

  test "a draught leans it without putting it out":
    var f = newFlame(flameSpec(), [0.0, 0.0, 0.0])
    f.advance(1.0, proc(p: Vec, t: float64): Vec = [0.3, 0.0, 0.0])
    check f.lit
    check f.sections(16)[^1].p[0] > 0.004
    check f.sections(16)[0].p[0] < 0.001

  test "a hard breath blows it out and the flame leaves the wick":
    var f = newFlame(flameSpec(), [0.0, 0.0, 0.0])
    f.advance(0.2)
    var outAt = -1.0
    for k in 0..<240:
      f.advance(1/240, proc(p: Vec, t: float64): Vec = [1.6, 0.0, 0.0])
      if outAt < 0 and not f.lit: outAt = float(k)/240
    check outAt > 0.01
    check outAt < 0.2
    check f.power == 0
    check f.centre == f.wick

  test "a dead wick smokes, cools and stops":
    var f = newFlame(flameSpec(), [0.0, 0.0, 0.0])
    f.advance(0.2)
    f.snuff()
    f.advance(1.0)
    var top, wide = 0.0
    for k in f.smoke(64):
      if k.amount > 0:
        top = max(top, k.p[1])
        wide = max(wide, hypot(k.p[0], k.p[2]))
    check top > 0.12
    check wide > 0.002
    check f.heat < 0.7
    f.advance(8.0)
    var left = 0.0
    for k in f.smoke(64): left += k.amount
    check left == 0

  test "a gust tears smoke apart":
    proc widest(speed: float64): float64 =
      var f = newFlame(flameSpec(), [0.0, 0.0, 0.0], lit = false)
      f.heat = 1
      f.advance(0.3, proc(p: Vec, t: float64): Vec = [speed, 0.0, 0.0])
      for k in f.smoke(64):
        if k.amount > 0: result = max(result, k.radius)
    check widest(1.0) > 4*widest(0)

  test "it can be lit again and grows back":
    var f = newFlame(flameSpec(), [0.0, 0.0, 0.0], lit = false)
    f.advance(0.1)
    check f.power == 0
    f.ignite()
    f.advance(0.05)
    let small = f.reach
    f.advance(0.4)
    check small < 0.8*f.reach
    check abs(f.power-1) < 0.1

  test "the same seed replays exactly":
    proc run(seed: uint64): Vec =
      var f = newFlame(flameSpec(), [0.0, 0.0, 0.0], seed)
      f.snuff()
      f.advance(1.2)
      f.smoke(32)[10].p
    check run(3) == run(3)
    check run(3) != run(4)

  test "invalid input is rejected":
    expect ValueError: discard flameSpec(radius = 0)
    expect ValueError: discard flameSpec(curl = -1)
    var f = newFlame(flameSpec(), [0.0, 0.0, 0.0])
    expect ValueError: f.advance(0)
    expect ValueError: discard f.sections(1)
