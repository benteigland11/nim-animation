import std/unittest
import inertial_response_lib

suite "Moving base":
  let spring=inertialSpring(2,200,12)
  test "a constant velocity cannot excite a resting mass":
    check spring.relativeSpeed(0,0,-1,0,1,0.5,0.01)==0
  test "steady acceleration balances the elastic force":
    check abs(spring.relativeSpeed(-0.02,0,0,0.25,1,0.5,0.02))<1e-7
  test "a stopped base lets a disturbed mass settle":
    var x=0.1'f32
    var v=0'f32
    for i in 0..<500:
      v=spring.relativeSpeed(x,v,0,0,0,0.02,0.01)
      x+=v*0.01
    check abs(x)<1e-6 and abs(v)<1e-5
  test "invalid mass, sampling and state":
    expect ValueError:discard inertialSpring(0,1,0)
    expect ValueError:discard inertialSpring(1,NaN,0)
    expect ValueError:discard spring.relativeSpeed(0,0,0,0,0,0,0.01)
    expect ValueError:discard spring.relativeSpeed(Inf,0,0,0,0,1,1)
