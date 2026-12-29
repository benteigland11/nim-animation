import std/unittest
import balanced_relief_lib
suite "Area weighted relief":
  test "unequal sampling and clipped masks":
    let a = [1'f32,3,2,0]
    let u = [2'f32,0,1,8]
    let v = [0'f32,1,1,0]
    let d = balancedRelief(a,u,v,0.2)
    var sum = 0'f32
    for i,w in a:
      sum += w*d[i]
      check abs(d[i]) <= 0.2'f32
    check abs(sum) < 1e-6
    check d[0] > 0 and d[1] < 0 and d[3] == 0
    check balancedRelief(a,v,u,0.2)[0] == -d[0]
  test "empty, unpaired and coincident":
    check balancedRelief([],[],[],1).len == 0
    for n in [0'f32,1]:
      check balancedRelief([1'f32],[1'f32],[n],1) == @[0'f32]
  test "invalid inputs":
    expect ValueError: discard balancedRelief([1'f32],[],[],1)
    for n in [-1'f32,NaN.float32,Inf.float32]:
      expect ValueError: discard balancedRelief([n],[1'f32],[1'f32],1)
      expect ValueError: discard balancedRelief([1'f32],[1'f32],[n],1)
      expect ValueError: discard balancedRelief([],[],[],n)
