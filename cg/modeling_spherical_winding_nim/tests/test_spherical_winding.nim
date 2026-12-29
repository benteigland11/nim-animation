import std/[unittest, math]
import spherical_winding_lib
func dot(a,b:Axis):float64 =
  for i in 0..2:result+=a[i]*b[i]
suite "Spherical winding":
  test "constant radius, angular spacing and signed pitch":
    for p in [-2.6,0.0,2.6]:
      let w=winding(40,p,6)
      for j in 0..5:
        let a=w.sample(j.float64/6)
        let b=w.sample((j+1).float64/6)
        check abs(dot(a.center,a.center)-1600)<1e-10
        check abs((arcsin(b.radial[1])-arcsin(a.radial[1]))*40-p)<1e-12
        check abs(a.center[2])<1e-10
      check abs(w.sample(0.5).center[0]-40)<1e-10
  test "derivative and orthonormal frame through every seam":
    let w=winding(60,-3,10,72)
    for j in 1..99:
      let t=j.float64/100
      let f=w.sample(t)
      let a=w.sample(t-1e-6)
      let b=w.sample(t+1e-6)
      var delta:Axis
      for i in 0..2:delta[i]=b.center[i]-a.center[i]
      check abs(dot(f.tangent,delta)/sqrt(dot(delta,delta))-1)<1e-10
      check abs(dot(f.transverse,f.tangent))<1e-12
      check abs(dot(f.transverse,f.radial))<1e-12
      check abs(dot(f.transverse,f.transverse)-1)<1e-12
      let q=w.ply(t,1.25,t*360*52)
      for i in 0..2:delta[i]=q[i]-f.center[i]
      check abs(dot(delta,delta)-1.5625)<1e-12
      check abs(dot(delta,f.tangent))<1e-12
  test "reject invalid shapes and coordinates":
    for x in [NaN,Inf,0.0,-1.0]:
      expect ValueError:discard winding(radius=x)
    expect ValueError:discard winding(1,PI,1)
    expect ValueError:discard winding(turns=0)
    expect ValueError:discard winding(phaseDeg=NaN)
    expect ValueError:discard default(Winding).sample(0)
    expect ValueError:discard winding().sample(1.1)
    expect ValueError:discard winding().ply(0,51)
    expect ValueError:discard winding().ply(0,1,Inf)
