import std/[unittest, math]
import plate_modes_lib

suite "plate modes":
  test "free square plate matches published frequency parameters":
    # Y. Narita, EPI International Journal of Engineering 5(1), 2022, converged
    # 12 x 12 Ritz solution for a completely free square plate, ratio 0.3.
    let spec = plateSpec(poisson = 0.3)
    let modes = plateModes(spec, count = 12)
    let scale = spec.width^2*sqrt(spec.density*spec.thickness/spec.rigidity)*2.0*PI
    for i in 0..2: check modes.hertz[i]*scale < 0.05
    for i, want in [13.468, 19.596, 24.270, 34.801, 34.801]:
      check abs(modes.hertz[i+3]*scale-want)/want < 0.0005

  test "more terms never raise a frequency":
    let coarse = plateModes(plateSpec(), terms = 8, count = 20)
    let fine = plateModes(plateSpec(), terms = 12, count = 20)
    for i in 3..<20: check fine.hertz[i] <= coarse.hertz[i]*(1+1e-6)

  test "first bending mode is a twist with a still cross":
    let modes = plateModes(plateSpec(), count = 6)
    let corner = modes.shapeAt(3, 0.12, 0.12)
    check abs(modes.shapeAt(3, 0.0, 0.07)) < 1e-6*abs(corner)
    check abs(modes.shapeAt(3, -0.12, 0.12)+corner) < 1e-6*abs(corner)

  test "driving at resonance moves the plate most and is reciprocal":
    let modes = plateModes(plateSpec())
    let f = modes.hertz[8]
    let on = modes.amplitudeMap(modes.drive(0.12, 0.03, 1.0, f))
    let off = modes.amplitudeMap(modes.drive(0.12, 0.03, 1.0, f*1.06))
    check on.peak > 3*off.peak
    # Grid points: 0.12 is column 128, 0.03 is row 80, -0.06 is 32, 0.045 is 88.
    let there = modes.amplitudeMap(modes.drive(0.12, 0.03, 1.0, 400.0))
    let back = modes.amplitudeMap(modes.drive(-0.06, 0.045, 1.0, 400.0))
    check abs(there.amplitudeAt(-0.06, 0.045)/back.amplitudeAt(0.12, 0.03)-1) < 2e-2

  test "a stiff point support holds its point still":
    let held = plateModes(plateSpec(), [PointSupport(x: 0, z: 0, stiffness: 5e6)])
    for i in 3..<12:
      check abs(held.shapeAt(i, 0, 0)) < 0.05*abs(held.shapeAt(i, 0.12, 0.12))+0.05

  test "invalid input is rejected":
    expect ValueError: discard plateSpec(thickness = 0.1)
    expect ValueError: discard plateSpec(poisson = 0.6)
    expect ValueError: discard plateModes(plateSpec(), terms = 2)
    expect ValueError: discard plateModes(plateSpec(), [PointSupport(x: 1.0)])
    expect ValueError: discard plateModes(plateSpec(), count = 5).drive(0, 0, 1, 0)
