import std/unittest
import contractile_path_lib

const path=[[0'f32,0,0],[0'f32,0.15,0],[0'f32,0.15,0.2]]
suite "Routed contractile element":
  test "equilibrium and volume":
    check abs(pathLength(path)-0.35)<1e-6
    let a=contract(path,0.35,0.02,0)
    let b=contract(path,0.35,0.02,1)
    check a.tension<0.001 and b.tension>0 and b.length<a.length
    check abs(b.length*b.radius*b.radius/(a.length*a.radius*a.radius)-1)<1e-5
    check abs(b.length+0.35*0.18+b.tension/3600-0.35)<1e-6
    check b.pullStart[1]==b.tension and b.pullEnd[2]== -b.tension
  test "slack and straight":
    let line=[path[0],path[1]]
    check contract(line,0.4,0.02,1).tension==0
    let a=contract(line,0.15,0.02,1)
    check a.pullStart[1]== -a.pullEnd[1]
  test "invalid inputs":
    expect ValueError:discard pathLength([path[0]])
    expect ValueError:discard pathLength([path[0],path[0]])
    expect ValueError:discard contract(path,0,0.1,1)
    expect ValueError:discard contract(path,1,0.1,1.1)
    expect ValueError:discard contract(path,1,0.1,0.1,shortening=1)
    expect ValueError:discard contract(path,1,0.1,0.1,tendonShare=0)
