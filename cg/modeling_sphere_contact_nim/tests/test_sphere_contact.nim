import std/unittest
import sphere_contact_lib

suite "sphere contact":
  const c=[1'f32,2,3]
  test "signed gap and radial projection":
    let hit=sphereContact([4'f32,6,3],c,9,1)
    check hit.gap == -5 and hit.compression == 5
    check hit.point == [7'f32,10,3]
    check sphereContact(hit.point,c,9,1).compression == 0
  test "outside and limited":
    let p=[1'f32,2,-1]
    check sphereContact(p,c,3).point == p
    check sphereContact(p,c,6,0,1).point == [1'f32,2,-2]
  test "degenerate":
    expect ValueError:discard sphereContact(c,c,1)
    for invalid in [-1'f32,Inf.float32,NaN.float32]:
      expect ValueError:discard sphereContact([0'f32,1,2],c,invalid)
      expect ValueError:discard sphereContact([0'f32,invalid,2],c,0)
      expect ValueError:discard sphereContact([0'f32,1,2],c,1,invalid)
      expect ValueError:discard sphereContact([0'f32,1,2],c,1,0,invalid)
    expect ValueError:discard sphereContact([0'f32,NaN.float32,2],c,1)
