import std/[math, unittest]
import folding_clearance_lib

suite "Folding clearance":
  test "a quarter turn trades depth for span":
    let e = foldEnvelope(18, 10, 2, 90)
    check abs(e.halfY-1) < 1e-10
    check abs(e.halfZ-5) < 1e-10
    check e == foldEnvelope(18, 10, 2, -90)
    check railCentre(e, 0, 7, 1) == 8
    check railCentre(e, 20, 7, 1) == 20
  test "all projected corners stay in their sector with the requested margin":
    for count in [3, 8, 23]:
      for angle in -90..90:
        let e = foldEnvelope(18, 10, 2, angle.float64)
        let a = PI/count.float64
        let r = ringCentre(e, count, 0, 2)
        check abs((r-e.halfY)*sin(a)-9*cos(a)-1) < 1e-10
        check ringCentre(e, count, 500, 2) == 500
  test "invalid dimensions and layouts":
    let e = foldEnvelope(10, 30, 2, 0)
    expect ValueError: discard foldEnvelope(0, 1, 1, 3)
    expect ValueError: discard foldEnvelope(1, 1, 1, NaN)
    expect ValueError: discard ringCentre(e, 2, 1, 0)
    expect ValueError: discard railCentre(e, 0, 2, -1)
