import std/[unittest,math]
import height_haze_lib

suite "Stratified optical depth":
  test "constant layer and horizontal rays":
    check columnLength(120,-80,-2,17)==120
    check abs(columnLength(120,17,17,17)-120/exp(1.0))<1e-5
    check columnLength(0,0,0,23)==0
  test "agrees with quadrature in both directions":
    for (a,b) in [(-31.0,210.0),(0.0,70.0),(18.0,22.0),(1.0,1.000001),(-110.0,-20.0)]:
      var total=0.0
      for i in 0..<10000:
        let y=a+(b-a)*(i.float64+0.5)/10000
        total+=exp(-max(0.0,y)/34)
      let x=columnLength(420,a.float32,b.float32,34)
      check abs(x-420*total/10000)<0.0001
      check x==columnLength(420,b.float32,a.float32,34)
  test "subdividing a slant ray preserves attenuation":
    let all=columnLength(400,-70,170,65)
    let parts=columnLength(100,-70,-10,65)+columnLength(300,-10,170,65)
    check abs(all-parts)<0.00003
  test "reject invalid coefficients":
    for x in [0'f32,-1,NaN,Inf]:
      expect ValueError:discard columnLength(11,2,9,x)
    expect ValueError:discard columnLength(-1,0,0,11)
    expect ValueError:discard columnLength(10,0,Inf,11)
