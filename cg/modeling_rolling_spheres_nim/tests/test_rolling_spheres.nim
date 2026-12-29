import std/[unittest,math]
import rolling_spheres_lib
suite "Spinning sphere contacts":
  test "Unequal masses conserve momentum and restore normal velocity":
    var balls = [sphereBody([-0.05,0.05,0.0],0.05,2,[1.0,0,0]),
                 sphereBody([0.05,0.05,0.0],0.05,1)]
    let hits = advance(balls,1/48000,Response(pairRebound:0.5))
    check hits.len==1
    check abs(hits[0].impulse-1)<1e-9
    check abs(balls[0].velocity[0]-0.5)<1e-9
    check abs(balls[1].velocity[0]-1.0)<1e-9
    check abs(balls[1].centre[0]-balls[0].centre[0]-0.1)<1e-9
  test "Slide transitions to no-slip rolling with the expected spin":
    var balls = [sphereBody([0.0,0.1,0.0],0.1,1,[1.0,0,0])]
    for i in 1..4800:
      let hits = advance(balls,1/4800,Response(gravity:9.81,friction:0.42,sleepSpeed:0.02))
      check hits.len==0
    check abs(balls[0].velocity[0]-5/7)<1e-8
    check abs(balls[0].omega[2]+50/7)<1e-8
    check balls[0].surfaceSpeed([0.0,-0.1,0.0]).magnitude<1e-8
    for a in balls[0].axes:check abs(a.magnitude-1)<1e-9
  test "Free fall, impulse, no support chatter":
    var bodies = [sphereBody([0.0,0.55,0.0],0.05,0.2)]
    var total=0
    for k in 1..48000:
      for hit in advance(bodies,1/48000,Response(gravity:9.81,sleepSpeed:0.02)):
        inc total
        check abs(k.float64/48000-sqrt(1/9.81))<=1/48000
        check abs(hit.impulse-0.2*sqrt(9.81))<0.0001
        check hit.second == -1 and hit.point[1]==0
    check total==1
  test "Invalid inputs":
    expect ValueError: discard sphereBody([0.0,0,0],-1,1)
    var b = [sphereBody([0.0,0,0],1,1)]
    expect ValueError: discard advance(b,0,Response())
    expect ValueError: discard advance(b,0.1,Response(friction:NaN))
    expect ValueError: discard advance(b,0.1,Response(pairRebound:2))
  test "Spin cannot reverse during braking":
    var balls = [sphereBody([0.0,0.1,0.0],0.1,1,omega=[0.0,-1.0,0.0])]
    for k in 1..100: discard advance(balls,0.001,Response(gravity:9.8,sleepSpeed:0.02,spinDrag:12))
    check balls[0].omega[1]==0
  test "Hexagonal layers touch at three points without penetration":
    let layers=closePack(0.03,2)
    check layers.len==5
    check layers[0].len==19
    for i,layer in layers:
      for j,p in layer:
        var contacts=0
        for k in max(0,i-1)..i:
          for m,q in layers[k]:
            if k==i and j==m:continue
            let d = magnitude([p[0]-q[0],p[1]-q[1],p[2]-q[2]])
            check d>=0.06-1e-8
            if k<i and abs(d-0.06)<1e-8:inc contacts
        if i>0:check contacts==3
    expect ValueError: discard closePack(0,1)
