import std/[unittest,math]
import service_loop_lib
suite "service loop":
  test "length, sockets, tangents and symmetric crown":
    for reach in [1.0,0.99999999,0.8,0.5,0.1]:
      let arc=serviceArc(reach,1)
      check arc.pointAt(0)==[0.0,0.0]
      check arc.pointAt(1)==[reach,0.0]
      check abs(arc.pointAt(0.5)[0]-reach/2)<1e-9
      check arc.directionAt(0.5)==[1.0,0.0]
      var total=0.0
      var last=arc.pointAt(0)
      for i in 1..2048:
        let p=arc.pointAt(i.float64/2048)
        let dir=arc.directionAt((i.float64-0.5)/2048)
        check abs((p[0]-last[0])*dir[1]-(p[1]-last[1])*dir[0])<1e-10
        total+=hypot(p[0]-last[0],p[1]-last[1])
        last=p
      check abs(total-1)<1e-6
  test "impossible reach, bend and invalid arguments":
    expect ValueError:discard serviceArc(2,1)
    expect ValueError:discard serviceArc(1,2,3)
    expect ValueError:discard serviceArc(NaN,2)
    expect ValueError:discard serviceArc(1,2).pointAt(-1)
