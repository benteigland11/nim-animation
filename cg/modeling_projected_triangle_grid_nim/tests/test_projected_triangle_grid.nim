import std/unittest
import projected_triangle_grid_lib
suite "Projected triangle grid":
  test "Stable ties, closed edges, padding and conservative overflow cells":
    var g=projectedGrid[int,8,6]([-2'f32,-1],1)
    let a=[-1'f32,0,0]
    let b=[1'f32,2,3]
    let c=[1'f32,0,-4]
    check g.candidates(0,0).len==0
    for i in [7,5]:g.insert(a,b,c,i)
    check g.candidates(1,2) == @[7,5]
    check g.candidates(-1,0) == @[7,5]
    check g.candidates(-1.001,0).len==0
    g.insert(a,b,c,9,0.01)
    check g.candidates(-1.001,0) == @[9]
    g.insert([100'f32,50,0],b,c,11)
    check g.candidates(99,49) == @[11]
    check g.candidates(1,2) == @[7,5,9,11]
  test "All sampled triangle points survive broad phase":
    var g=projectedGrid[int,17,9]([-2'f32,-2],0.25)
    let a=[-5'f32,1,0]
    let b=[0'f32,-3,0]
    let c=[4'f32,0,0]
    g.insert(a,b,c,3,0.0001)
    for i in 0..40:
      for j in 0..40-i:
        let x=(a[0]*float32(i)+c[0]*float32(40-i-j))/40
        let y=(a[1]*float32(i)+b[1]*float32(j))/40
        check g.candidates(x,y) == @[3]
  test "Invalid sizes and expansion":
    expect ValueError:discard projectedGrid[int,1,1]([0'f32,0],0)
    var g=projectedGrid[int,1,1]([0'f32,0],1)
    let p=[0'f32,0,0]
    expect ValueError:g.insert(p,p,p,0,-1)
