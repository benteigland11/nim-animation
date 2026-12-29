import std/[unittest,math]
import centroidal_momentum_lib
let a=[MassPoint(kg:2,at:[1.0,0,0]),MassPoint(kg:2,at:[-1.0,0,0])]
let b=[MassPoint(kg:2,at:[3.0,1,0]),MassPoint(kg:2,at:[3.0,-1,0])]
suite "Moving assembly":
  test "quarter turn plus translation":
    let q=centroidal(a,b,0.5)
    check q.kg==4 and q.centre==[3.0,0,0] and q.velocity==[6.0,0,0]
    check q.angular==[0.0,0,8] and q.relativeEnergy==16
    check q.inertia==[[4.0,0,0],[0.0,0,0],[0.0,0,4]]
  test "boost, product of inertia and scaling":
    var c=a
    c[0].at[1]=1
    c[1].at[1]= -1
    var d=c
    for p in d.mitems:p.at[2]+=10
    let q=centroidal(c,d,1)
    check q.angular==[0.0,0,0] and q.relativeEnergy==0
    check q.inertia[0][1] == -4 and q.inertia[1][0] == -4
    for p in d.mitems:p.kg*=2
    check centroidal(d,d,1).inertia[2][2]==2*q.inertia[2][2]
  test "invalid samples":
    expect ValueError:discard centroidal(a,b,0)
    expect ValueError:discard centroidal(a,b[0..0],1)
    var c=a
    c[0].kg=1
    expect ValueError:discard centroidal(a,c,1)
    c[0].kg= -1
    expect ValueError:discard centroidal(c,c,1)
    c[0]=a[0]
    c[1].at[0]=NaN
    expect ValueError:discard centroidal(c,c,1)
