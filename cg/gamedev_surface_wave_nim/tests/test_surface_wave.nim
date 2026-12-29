import std/[unittest,math]
import ../src/surface_wave_lib

suite "Surface waves":
  test "pressure travels outward after release and conserves volume":
    var g = waveGrid(81,81,-4,-4,0.1,1,0.01)
    g.step()
    check g.sample(0,0) == WaterSample()
    g.press(0,0,0.52,0.52,0,1,100)
    g.step()
    check g.sample(0,0).height < 0
    check g.sample(0,0).foam > 0
    check g.sample(1,0).height == 0
    for i in 1..32: g.step()
    check abs(g.sample(1,0).height) > 0.0001
    check abs(g.sample(1,0).height-g.sample(-1,0).height) < 0.00001
    check abs(g.volumeDelta) < 0.000001
    check g.sample(100,0) == WaterSample()
  test "rotated deposition decays and snapshots are independent":
    var g = waveGrid(41,41,-2,-2,0.1,1,0.01,foamLife=0.5)
    g.press(0,0,1,0.2,PI/2,0,100)
    let before = g
    for i in 1..50: g.step()
    check abs(g.sample(0,0).foam-exp(-1.0)) < 0.00001
    check g.sample(0,0.5).foam > g.sample(0.5,0).foam
    check before.sample(0,0).foam == 1
  test "invalid parameters and unstable steps":
    expect ValueError: discard waveGrid(4,4,0,0,0.01,2,0.4)
    expect ValueError: discard waveGrid(4,4,0,0,NaN,2,0.4)
    var g = waveGrid(4,4,0,0,1,1,0.01)
    expect ValueError: g.press(0,0,0,1,0,1)
    expect ValueError: discard g.sample(0,Inf)
