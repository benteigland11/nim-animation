import std/unittest
import sliding_loads_lib

suite "moving deck":
  test "static grip, breakaway and rest":
    var lane = slideLane([Slider(radius:0.05,mass:2,hold:0.4,drag:0.2)],1,gravity=10)
    discard lane.advanceSlide(0.1,0.35)
    check lane.loadAt(0).x == 0
    discard lane.advanceSlide(0.1,-0.6)
    check abs(lane.loadAt(0).speed-0.4)<1e-12
    for i in 1..3: discard lane.advanceSlide(0.1,0)
    check lane.loadAt(0).speed == 0
    check abs(lane.loadAt(0).x-0.06)<1e-12
  test "elastic transfer with unequal masses":
    var lane = slideLane([Slider(x: -0.2,radius:0.05,mass:3,speed:1),
                          Slider(radius:0.05,mass:1)],1,rebound=1)
    let hits = lane.advanceSlide(0.101,0)
    check hits.len == 1
    check hits[0].impulse == 1.5
    check lane.loadAt(0).speed == 0.5
    check lane.loadAt(1).speed == 1.5
  test "both rails, resting pressure makes no further strikes":
    for sign in [-1.0,1.0]:
      var lane = slideLane([Slider(radius:0.05,mass:2,speed:sign)],0.1,rebound=0)
      let h=lane.advanceSlide(0.051,0)
      check h.len==1 and h[0].impulse==2
      check abs(h[0].x-sign*0.1)<1e-12
      for i in 1..100:
        check lane.advanceSlide(0.001,-0.003*sign).len==0
      check lane.loadAt(0).speed == 0
  test "reject invalid geometry or time":
    let b=Slider(mass:1,radius:0.1)
    expect ValueError: discard slideLane([b,b],1)
    expect ValueError: discard slideLane([b],0.05)
    expect ValueError: discard slideLane([b],1,rebound=NaN)
    var lane=slideLane([b],1)
    expect ValueError: discard lane.advanceSlide(0,0)
