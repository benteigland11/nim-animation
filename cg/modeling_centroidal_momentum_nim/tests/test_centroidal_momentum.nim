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

suite "Moving ground load":
  const sole=[[1.0,1.0],[-1.0,1.0],[0.0,0.0],[1.0,-1.0],[-1.0,-1.0],[1.0,1.0]]
  func weight(x:float64,y=1.0):array[1,MassPoint]=[MassPoint(kg:10,at:[x,y,0])]
  let m=weight(0)
  test "gravity, constant velocity and frame translation":
    let q=groundLoad(weight(-0.5),m,weight(0.5),sole,0.5,0.0)
    check q.state==supported and q.margin==1
    check abs(q.force[1]-98.1)<1e-9 and q.motion.velocity[0]==1
    check groundLoad(m,m,m,sole,1,0,reserve=1.1).state==tipping
  test "acceleration can tip or slide a centered mass":
    let load=groundLoad(m,m,weight(2),sole,1,0.1,10)
    check load.state==sliding and abs(load.friction-0.2)<1e-9
    check abs(load.pressure[0]+0.2)<1e-9
    check groundLoad(m,m,weight(12),sole,1,2,10).state==tipping
    check groundLoad(m,m,weight(12),sole,2,2,10).state==supported
  test "loss of support and invalid input":
    check groundLoad(m,m,m,[],1,0).state==noSupport
    check groundLoad(m,m,m,[[1.0,0],[-1.0,0],[0.0,0]],1,0).state==noSupport
    check groundLoad(m,m,weight(0,0.89),sole,0.1,1,10).state==unloaded
    expect ValueError:discard groundLoad(m,m,m,sole,1,-1)
    expect ValueError:discard groundLoad(m,m,m,[[NaN,0.0]],1,1)
  test "unequal steps preserve constant velocity":
    let q=groundLoad(weight(-0.5),m,weight(1),sole,0.5,0,nextDt=1)
    check q.state==supported and q.friction==0 and q.margin==1
    expect ValueError:discard groundLoad(m,m,m,sole,1,0,nextDt= -1)
