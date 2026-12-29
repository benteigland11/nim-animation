import mesh_section_lib
const points=[[0'f32,-1,0],[-2'f32,1,-2],[2'f32,1,-2],[0'f32,1,2]]
const faces=[[0'i32,1,2],[0'i32,2,3],[0'i32,3,1],[1'i32,3,2]]
let cut=enclosingSection(points,faces)
doAssert cut.area==2
echo cut.area
