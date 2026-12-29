import std/[math,unittest]
import gear_crank_lib

suite "geared slider":
  const p=gearCrank(36,18,4,16,78)
  test "rod closure, tooth phase and reverse":
    for i in -720..720:
      let a=degToRad(i.float64)
      let q=p.crankAt(a,0,0)
      check abs(q.centre[0]-108)<1e-9
      check abs(q.rotation+2*a-PI-PI/18)<1e-9
      check abs(hypot(q.slider[0]-q.pin[0],q.slider[1]-q.pin[1])-78)<1e-9
      check q.slider[0]==q.centre[0]
  test "valid profiles and winding":
    for n in [18,36,48]:
      let points=spurOutline(n,4,backlash=0.1)
      for i,x in points:
        let y=points[(i+1) mod points.len]
        check x[0]*y[1]-x[1]*y[0]>= -1e-8
        check hypot(x[0]-y[0],x[1]-y[1])>1e-8
  test "invalid dimensions":
    expect ValueError: discard gearCrank(18,18,1,1,1)
    expect ValueError: discard gearCrank(18,18,1,9,15)
    expect ValueError: discard spurOutline(10,1)
    expect ValueError: discard spurOutline(36,2,backlash=2)
    expect ValueError: discard p.crankAt(NaN,0,0)
