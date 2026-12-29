import std/[unittest,math]
import capture_balance_lib
suite "Planar balance":
  let m=pendulum(1,9)
  test "equilibrium and constant acceleration":
    let initial=PendulumState(position:[0.01,0.0])
    check m.evolve(initial,initial.position,1)==initial
    let f=m.evolve(initial,initial.position,0.2,[2.0,0.0])
    check abs(f.velocity[0]-2*sinh(0.6)/3)<1e-12
    check abs(f.position[0]-0.01-2*(cosh(0.6)-1)/9)<1e-12
  test "impulse and capture":
    let s=PendulumState(velocity:[0.6,-0.3])
    let pivot=m.capture(s)
    let f=m.evolve(s,pivot,1)
    check abs(pivot[0]-0.2)<1e-12
    check abs(f.velocity[1]+0.3*exp(-3.0))<1e-12
    check abs(m.capture(f)[0]-pivot[0])<1e-12
  test "diagonal hull, unloaded foot, coincident centres":
    let a=[0.0,0.0]
    let b=[1.0,1.0]
    let size=[0.1,0.1]
    let q=pressure([1.0,0.0],a,b,size)
    check q.point==[0.6,0.4] and q.fraction==0.5
    check pressure(b,a,b,size,0,0).point==size
    check pressure(b,a,a,size).point==size
    expect ValueError:discard pressure(b,a,b,size,1,0)
    expect ValueError:discard pendulum(0)
