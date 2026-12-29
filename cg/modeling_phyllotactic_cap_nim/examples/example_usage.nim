import phyllotactic_cap_lib
# A triangular marker at each site, in mm.
var mesh:seq[array[3,array[3,float64]]]
for i in 0..<48:
  let p=capSite(i,48).point
  mesh.add [p,[p[0]+0.4,p[1],p[2]],[p[0],p[1],p[2]-0.4]]
echo mesh.len," triangles"
