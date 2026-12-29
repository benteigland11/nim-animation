import std/[math, unittest]
import stopped_pendulum_lib

func free(t:float64,s:Swing):float64 = 0
func push(t:float64,s:Swing):float64 = 1
let p = Pendulum(arm:0.5,mass:0.2,limit:0.5,restitution:0.6)
suite "mechanical stops":
  test "impulse, side and sample":
    let a = p.integrateStops(1001,1024,free,Swing(omega:1))
    check a.strikes.len == 1
    check a.strikes[0].sample == 512
    check a.strikes[0].side == 1
    check abs(a.strikes[0].impulse-0.16)<1e-10
    check abs(a.poses[512].omega+0.6)<1e-10
    check p.integrateStops(1001,1024,free,Swing(omega: -1)).strikes[0].side == -1
  test "resting constraint":
    var sticky = p
    sticky.restitution = 0
    let a = sticky.integrateStops(5000,1000,push)
    check a.strikes.len == 1
    check a.poses[^1].angle == sticky.limit
    check a.poses[^1].omega == 0
  test "gravity matches small angle quarter period":
    var bob = p
    bob.gravity = 9.81
    let seconds = PI/2*sqrt(bob.arm/bob.gravity)
    let a = bob.integrateStops(1+int(round(seconds*48000)),48000,free,Swing(angle:0.005))
    check abs(a.poses[^1].angle) < 1e-6
  test "invalid rates and forces":
    expect ValueError: discard p.integrateStops(5,0,push)
    expect ValueError: discard p.integrateStops(2,1,push)
    expect ValueError: discard p.integrateStops(2,60,func(t:float64,s:Swing):float64 = NaN)
