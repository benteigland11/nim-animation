import spherical_winding_lib
let w=winding(turns=6)
var vertices:seq[Axis]
var faces:seq[array[3,int]]
for i in 0..480:
  for j in 0..7:
    vertices.add w.ply(i.float64/480,1.4,j.float64*45)
    if i>0:
      let a=(i-1)*8+j
      let b=(i-1)*8+(j+1) mod 8
      faces.add [a,a+8,b]
      faces.add [b,a+8,b+8]
doAssert vertices.len==3848 and faces.len==7680
