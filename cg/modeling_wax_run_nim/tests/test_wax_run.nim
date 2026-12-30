import std/[unittest, math]
import wax_run_lib

suite "wax run":
  test "a spill runs down, slows, sets and keeps its volume":
    var run = newWaxRun(waxSpec())
    run.spill(0.4, 9e-9)
    var last = 0.0
    var steps: seq[float64]
    for k in 0..<10:
      run.advance(0.2)
      steps.add run.lowest-last
      last = run.lowest
      check abs(run.volume/9e-9-1) < 1e-6
    check steps[0] > steps[5]
    run.advance(8.0)
    check run.beads.len == 0
    let still = run.lowest
    run.advance(1.0)
    check run.lowest == still
    check still > 0.004
    check still < 0.04
    check abs(run.volume/9e-9-1) < 1e-6

  test "a bigger spill goes further, and so does one over old wax":
    proc reach(volumes: varargs[float64]): float64 =
      var run = newWaxRun(waxSpec(wander = 0))
      for v in volumes:
        run.spill(0, v)
        run.advance(10)
      run.lowest
    check reach(15e-9) > 1.2*reach(7.5e-9)
    check reach(7.5e-9, 7.5e-9) > 1.03*reach(7.5e-9)

  test "wax stays on its own side and the end is thicker than the ridge":
    var run = newWaxRun(waxSpec(wander = 0))
    run.spill(PI, 11.25e-9)
    run.advance(10)
    let n = run.spec.around
    let end0 = int(run.lowest/run.spec.length*float64(run.spec.along))
    var bulb, ridge = 0.0
    for j in 0..<run.spec.along:
      check run.solid[j*n] == 0
      let h = run.solid[j*n+n div 2]
      if j == end0 div 2: ridge = h
      bulb = max(bulb, h)
    check bulb > 1.3*ridge
    check ridge > 0.0001

  test "the mesh faces outward and dips at a spill":
    var run = newWaxRun(waxSpec())
    run.spill(0, 11.25e-9, bite = 0.0006)
    run.advance(1)
    let mesh = run.waxMesh
    check mesh.vertices.len == mesh.normals.len
    check mesh.vertices.len == mesh.wet.len
    for i in 0..<run.spec.around*run.spec.along:
      let p = mesh.vertices[i]
      let n = mesh.normals[i]
      check p[0]*n[0]+p[2]*n[2] > 0
    check mesh.normals[^1][1] > 0.9
    check run.notch[0] > 0.0005
    check run.notch[run.spec.around div 2] < 1e-6
    var wettest = 0.0
    for i in 0..<run.spec.around*run.spec.along: wettest = max(wettest, mesh.wet[i])
    check wettest > 0.3

  test "the same seed replays exactly":
    proc go(seed: uint64): seq[float64] =
      var run = newWaxRun(waxSpec(), seed)
      run.spill(1, 11.25e-9)
      run.advance(3)
      run.solid
    check go(2) == go(2)
    check go(2) != go(5)

  test "invalid input is rejected":
    expect ValueError: discard waxSpec(radius = 0)
    expect ValueError: discard waxSpec(around = 4)
    var run = newWaxRun(waxSpec())
    expect ValueError: run.spill(0, 0)
    expect ValueError: run.advance(0)
    expect ValueError: discard run.waxMesh(lip = 0.01)
