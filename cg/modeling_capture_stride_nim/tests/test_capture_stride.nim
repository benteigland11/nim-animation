import std/unittest
import capture_stride_lib
suite "alternating orbit":
  test "periodic exchange for both sides and reversed travel":
    for left in [true,false]:
      for speed in [-0.7,0.0,1.1]:
        let orbit=supportOrbit(1,0.5,0.18,speed,left)
        let foot=orbit.nextSupport(orbit.divergence(0.2),[0.0,0.0],0.3)
        check abs(foot[0]-(if left: -0.18 else:0.18))<1e-10
        check abs(foot[1]-speed*0.5)<1e-10
  test "current perturbation projects further ahead":
    let orbit=supportOrbit(1,0.5,0.2,1,true)
    check orbit.nextSupport([0.1,0.0],[0.0,0.0],0.25)[0]>0.1
    expect ValueError:discard orbit.divergence(-1)
    expect ValueError:discard supportOrbit(0,0.5,0.2,1,true)
    expect ValueError:discard orbit.nextSupport([Inf,0.0],[0.0,0.0],0.1)
