import std/unittest
import acoustic_tube_lib
suite "bidirectional tube":
  test "lossless junction":
    for a in [0.01,0.5,1.0,10.0]:
      let (x,y)=scatter(3,4,a,1)
      check abs(x*x+y*y-25)<1e-12
    check scatter(3,4,1,1)==(4.0,3.0)
    expect ValueError: discard scatter(1,0,0,1)
  test "time of flight, passive motion, and decay":
    var t:Tube[3]
    let walls=Boundaries(inlet:1,outlet: -1,carry:1)
    for i in 0..3:
      let outflow=t.advance([1.0,1.0,1.0],float64(ord(i==0)),walls)
      check outflow==(if i==3:2.0 else:0.0)
    for i in 0..3000:
      discard t.advance([1.0,0.02+float64(i mod 5),3.0],0,walls)
    check abs(t.energy-1)<1e-11
    for i in 0..200:
      discard t.advance([1.0,1.0,1.0],0,Boundaries(inlet:1,outlet: -1,carry:0.9))
    check t.energy<1e-14
    check abs(lengthMetres(24,48000)-0.175)<1e-8
    expect ValueError: discard t.advance([1.0,1.0,1.0],0,Boundaries(carry:1.1))
  test "branch isolation, lossless three-port scattering and decay":
    var a,b,c:Tube[3]
    var w=Boundaries(inlet:1,outlet: -1,carry:1)
    let shape=[1.0,2.0,1.0]
    for i in 0..24:
      let impulse=float64(ord(i==0))
      let y=a.branched(b,shape,shape,1,0,impulse,w)
      check y.mouth==c.advance(shape,impulse,w) and y.nose==0
    for i in 0..1000:
      discard a.branched(b,shape,shape,1,(i mod 7).float64/6,0,w)
      check abs(a.energy+b.energy-1)<1e-11
    check b.energy>0
    w.carry=0.97
    for i in 0..800: discard a.branched(b,shape,shape,1,0.4,0,w)
    check a.energy+b.energy<1e-16
    expect ValueError: discard a.branched(b,shape,shape,3,1,0,w)
