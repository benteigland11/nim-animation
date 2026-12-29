import std/[unittest,math]
import basket_weave_lib
suite "Interlaced courses":
  test "Closed and alternating at every crossing":
    let l = loom(irregularity=0)
    for j in 0..<l.count(course):
      for i in 0..<l.count(stake):
        let p = l.centre(course,j,i.float64/l.count(stake).float64)
        let q = l.centre(stake,i,(j.float64+0.5)/l.count(course).float64)
        let sign = if (i+j) mod 2==0:1.0 else: -1.0
        check abs(hypot(p[0],p[2])-hypot(q[0],q[2])-sign*3.25)<1e-8
        check abs(p[1]-q[1])<1e-8
  test "No seam with irregular strands":
    let l = loom()
    for b in [binding,course]:
      for i in 0..<l.count(b):
        for k in 0..2: check abs(l.centre(b,i,0)[k]-l.centre(b,i,1)[k])<1e-8
  test "Reject invalid requests":
    expect ValueError: discard loom(stakes=13)
    expect ValueError: discard loom(rows=0)
    expect ValueError: discard loom(thickness=NaN)
    expect ValueError: discard loom().centre(course,-1,0.5)
    expect ValueError: discard loom().centre(stake,0,1.1)
