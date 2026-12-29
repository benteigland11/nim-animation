import std/[unittest, math]
import drainage_incision_lib

suite "drainage incision":
  test "one-dimensional implicit solution":
    let r = incise([4'f32,2,0],3,1)
    check r.receiver == @[1,2,2]
    check r.cells == @[1,2,3]
    let b = 2/(1+sqrt(2.0))
    check abs(r.elevation[1]-b) < 1e-6
    check abs(r.elevation[0]-(4+b)/2) < 1e-6
    check r.elevation[2] == 0
    check incise([4'f32,2,0],1,1).elevation == r.elevation
  test "diagonal distance and converging tributaries":
    let r = incise([1'f32,1,1,1,0,1,1,1,1],3,1)
    check r.cells[4] == 9
    check r.elevation[1] == 0.5
    check abs(r.elevation[0] - sqrt(2.0)/(1+sqrt(2.0))) < 1e-6
    check incise([4'f32,1,1,0],2,1).receiver[0] == 1
  test "no wrap across rows, flats or uphill flow":
    let h = @[0'f32,3,4,1,4,3]
    let r = incise(h,3,0)
    check r.elevation == h
    check r.receiver[2] == 1
    check incise([1'f32,1,1],3,1).cells == @[1,1,1]
    let deep = incise(h,3,1000000)
    for i,j in deep.receiver:
      check deep.elevation[i] >= deep.elevation[j]
      check deep.elevation[i] <= h[i]
  test "invalid data":
    expect ValueError: discard incise([],1,0)
    expect ValueError: discard incise([1'f32],0,1)
    expect ValueError: discard incise([1'f32,1,1],2,1)
    expect ValueError: discard incise([1'f32],1,-1)
    expect ValueError: discard incise([NaN.float32],1,1)
