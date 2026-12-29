import std/unittest
import tetra_elasticity_lib
const
  rest:array[4,Position]=[[0'f32,0,0],[0.01'f32,0,0],[0'f32,0.01,0],[0'f32,0,0.01]]
  cells=[[0,1,2,3]]
  fixed=[true,true,true,false]
func model(k:float32):Solid=elasticSolid(rest,cells,fixed,1000,1200,k)
suite "Elastic volume":
  test "rigid transform":
    var p=rest
    for v in p.mitems:v=[-v[1]+0.5,v[0],v[2]-0.1]
    let before=p
    let r=model(1e5).project(p,1'f32/120,8)
    check abs(r.totalRatio-1)<1e-5
    for i in 0..3:
      for j in 0..2:check abs(p[i][j]-before[i][j])<1e-6
  test "prescribed base and signed analytic expansion":
    var p=rest
    p[3][2]*=1.25
    let m=model(1e6)
    check abs(m.measure(p).minRatio-1.25)<1e-5
    var q=p
    let soft=model(1e3).project(q,0.004,8)
    let stiff=m.project(p,0.004,8)
    check abs(stiff.totalRatio-1)<abs(soft.totalRatio-1)
    check abs(stiff.totalRatio-1)<0.005
    for i in 0..2:check p[i]==rest[i]
    p[3][2]= -0.01
    check m.measure(p).minRatio<0
  test "both windings and deterministic replay":
    let other=elasticSolid(rest,[[0,2,1,3]],fixed,1000,1200,20000)
    var p=rest
    p[3][0]=0.003
    var q=p
    discard other.project(p,0.004,12)
    discard other.project(q,0.004,12)
    check p==q and p[3][0]<0.003
  test "invalid inputs":
    expect ValueError:discard model(0)
    expect ValueError:discard elasticSolid(rest,[[0,1,2,2]],fixed,1,1,1)
    expect ValueError:discard elasticSolid(rest,[[0,1,2,4]],fixed,1,1,1)
    var p=rest
    expect ValueError:discard model(1).project(p,0,2)
    p[0][0]=NaN
    expect ValueError:discard model(1).project(p,0.1,2)

suite "Two-way vector stitches":
  test "affine sampling and equal opposite impulses with unequal masses":
    var s=model(1e5)
    let tip=s.addParticle(2)
    let a=s.addParticle(3)
    let b=s.addParticle(5)
    s.stitch(tip,a,b,0.25,400,[0.1'f32,0,0])
    var p= @rest
    p.add [0.4'f32,0.2,-0.1]
    p.add [0'f32,0,0]
    p.add [0.4'f32,0,0]
    let initial=p
    let report=s.project(p,0.05,6)
    check report.totalRatio==1
    let denom=0.5+0.75*0.75/3+0.25*0.25/5+1
    for axis in 0..2:
      let dt=p[tip][axis]-initial[tip][axis]
      let da=p[a][axis]-initial[a][axis]
      let db=p[b][axis]-initial[b][axis]
      check abs(2*dt+3*da+5*db)<2e-7
      check abs(3*da-3*5*db)<2e-7
    check abs((p[tip][0]-0.4)+0.1/denom)<1e-7
  test "surface reacts and fixed supports stay put":
    var s=model(1e5)
    let k=s.addParticle(0.0002)
    s.stitch(k,3,3,0,50)
    var p= @rest
    p.add [0.001'f32,0,0.01]
    let r=s.project(p,0.004,12)
    check p[3][0]>0 and p[k][0]<0.001 and r.minRatio>0
    for j in 0..2:check p[j]==rest[j]
  test "invalid mass, stencil and missing prediction":
    var s=model(1e5)
    expect ValueError:discard s.addParticle(NaN)
    expect ValueError:discard s.addParticle(0)
    let k=s.addParticle(1)
    expect ValueError:s.stitch(k,k,1,0.2,1)
    expect ValueError:s.stitch(k,1,1,0.2,1)
    expect ValueError:s.stitch(k,0,5,0.5,1)
    expect ValueError:s.stitch(k,1,2,1.5,1)
    expect ValueError:s.stitch(k,1,2,0.2,0)
    var p=rest
    expect ValueError:discard s.project(p,0.01,2)
