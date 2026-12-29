import std/[unittest,math]
import mesh_section_lib
const points=[[0'f32,-1,0],[-2'f32,1,-2],[2'f32,1,-2],[0'f32,1,2]]
const faces=[[0'i32,1,2],[0'i32,2,3],[0'i32,3,1],[1'i32,3,2]]
suite "Mesh Section":
  test "triangular sections scale with height":
    let c=enclosingSection(points,faces)
    check c.area==2 and c.maxX==1 and c.minZ == -1
    check abs(c.perimeter-2-2*sqrt(5.0))<1e-8
    check enclosingSection(points,faces,0.5).area==4.5
    check enclosingSection(points,faces,1).area==8
  test "outside, open or off axis":
    check enclosingSection(points,faces,2).area==0
    check enclosingSection(points,faces[0..1]).area==0
    var moved=points
    for p in moved.mitems:p[0]+=4
    check enclosingSection(moved,faces).area==0
  test "nested shells use the inner loop":
    var v= @points
    var f= @faces
    for p in points:v.add [p[0]/2,p[1],p[2]/2]
    for t in faces:f.add [t[0]+4,t[1]+4,t[2]+4]
    check enclosingSection(v,f).area==0.5
  test "invalid cuts":
    expect ValueError:discard enclosingSection(points,faces,NaN)
    expect ValueError:discard enclosingSection(points[0..1],faces)
