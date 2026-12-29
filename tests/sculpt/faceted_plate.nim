import sculpt/forms
const cut=[[-0.44'f32,-0.35],[0.10,-0.50],[0.5,-0.14],[0.37,0.50],[-0.47,0.25]]
for crown in [0'f32,0.27]:
  let m=facetedPlate(cut,metres(0.16),crown=crown)
  var lo=1'f32
  var hi= -1'f32
  var volume=0'f32
  for p in m.vertices:
    lo=min(lo,p.rawVec3[2])
    hi=max(hi,p.rawVec3[2])
  for tri in m.triangles:
    let a=m.vertices[tri[0]].rawVec3
    let b=m.vertices[tri[1]].rawVec3
    let c=m.vertices[tri[2]].rawVec3
    let axis=cross(b-a,c-a)
    volume+=dot(a,cross(b,c))/6
    for i in tri:doAssert dot(unit(axis),Vec3(m.normals[i]))>0.9999
  doAssert abs(lo+0.08)<1e-6 and abs(hi-0.08)<1e-6 and volume>0
for bad in [-0.1'f32,0.96]:
  try:
    discard facetedPlate(cut,metres(1),crown=bad)
    doAssert false
  except ValueError:discard
echo "PASS split face normals, plate envelope, signed volume and invalid folds"
