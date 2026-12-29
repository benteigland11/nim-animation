import std/unittest
import surface_roots_lib

suite "surface roots":
  test "area, masks, barycentric moments and replay":
    let areas=[0'f32,1,0,3,0]
    let roots=surfaceRoots(areas,4000,52)
    check roots==surfaceRoots(areas,4000,52)
    check roots!=surfaceRoots(areas,4000,53)
    var counts:array[5,int]
    var mean:array[3,float64]
    for r in roots:
      inc counts[r.triangle]
      check abs(r.weight[0]+r.weight[1]+r.weight[2]-1)<2e-7
      for k,w in r.weight:
        check w>=0 and w<=1
        mean[k]+=w.float64/roots.len.float64
    check counts==[0,1000,0,3000,0]
    for m in mean:check abs(m-1.0/3)<0.02
  test "empty and invalid":
    check surfaceRoots([],0).len==0
    expect ValueError:discard surfaceRoots([],1)
    expect ValueError:discard surfaceRoots([1'f32],-1)
    for bad in [0'f32,-1,NaN.float32,Inf.float32]:
      expect ValueError:discard surfaceRoots([bad],1)
