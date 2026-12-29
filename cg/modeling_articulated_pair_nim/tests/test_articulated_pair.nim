import std/[math,unittest]
import articulated_pair_lib
const
  p=rods([0.4,0.3],[2.0,1.0],10)
  zero:PairVector=[0.0,0.0]
suite "Two rods":
  test "static moments and inverse":
    let s=p.equations([PI/2,0.0],zero)
    check abs(s.bias[0]-9.5)<1e-12 and abs(s.bias[1]-1.5)<1e-12
    check s.acceleration(s.bias)==zero
    let torque=s.efforts([2.0,-1.0])
    check abs(s.acceleration(torque)[1]+1)<1e-12
    check s.acceleration([9.5,2.5])[0]<0
  test "virtual work":
    let q=[0.3,0.7]
    let f=[-4.0,2.0]
    for i in 0..1:
      var a=q
      var b=q
      a[i]+=1e-6
      b[i]-=1e-6
      var work=0.0
      for j in 0..1:work+=f[j]*(p.tip(a)[j]-p.tip(b)[j])
      check abs(work/2e-6-p.tipMoment(q,f)[i])<1e-8
  test "free swing energy over two seconds":
    var q=[0.4,0.2]
    var v=zero
    let start=p.energy(q,v)
    var worst=0.0
    for k in 0..<40000:
      let a=p.equations(q,v).acceleration(zero)
      for i in 0..1:
        v[i]+=a[i]*0.00005
        q[i]+=v[i]*0.00005
      worst=max(worst,abs(p.energy(q,v)/start-1))
    check worst<0.002
  test "invalid":
    expect ValueError:discard rods([0.0,1.0],[1.0,2.0])
    expect ValueError:discard rods([1.0,1.0],[NaN,2.0])
    expect ValueError:discard PairSystem().acceleration(zero)
