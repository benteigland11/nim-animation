import std/[unittest,math]
import phyllotactic_cap_lib
suite "Spiral surface sites":
  test "disk, shallow cap and hemisphere":
    for h in [0.0,1e-10,6.0,10.0]:
      var area=0.0
      for i in 0..<79:
        let p=capSite(i,79,10,h)
        let r=hypot(p.point[0],p.point[2])
        let n=p.normal
        check r>0 and r<=10 and p.point[1] in 0.0..h
        check abs(n[0]*n[0]+n[1]*n[1]+n[2]*n[2]-1)<1e-10
        if h==0:
          check abs(r*r-100*(i.float64+0.5)/79)<1e-10
          check p.tilt==0
        else:
          let radius=(100+h*h)/(2*h)
          check abs(hypot(r,p.point[1]-h+radius)/radius-1)<1e-10
          check abs(n[0]-p.point[0]/radius)<1e-10
        area+=p.area
      check abs(area-PI*(100+h*h))<1e-9
  test "right handed rotation, random access":
    let a=capSite(11,42)
    let b=capSite(11,42,phase= -270)
    check abs(a.point[0]+b.point[2])<1e-10
    check abs(a.point[2]-b.point[0])<1e-10
    check a==capSite(11,42)
  test "invalid inputs":
    expect ValueError:discard capSite(-1,1)
    expect ValueError:discard capSite(0,0)
    expect ValueError:discard capSite(3,3)
    expect ValueError:discard capSite(0,1,0,0)
    expect ValueError:discard capSite(0,1,5,6)
    expect ValueError:discard capSite(0,1,rise=NaN)
    expect ValueError:discard capSite(0,1,phase=Inf)
