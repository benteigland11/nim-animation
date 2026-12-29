import sculpt/bouquet

const yellow=vec3(0.78,0.42,0.02)
static:
  doAssert not compiles(bunch(metres(0.3),yellow,rays=2))
  doAssert not compiles(bunch(metres(0.3),yellow,florets=81))

let bundle=bunch(metres(0.304),yellow,14,9)
let rest=bundle.tips(radians(0),radians(0))
let x=radians(0.283)
let z=radians(-0.185)
let bent=bundle.tips(x,z)
doAssert rest.len==9 and bent!=rest
doAssert bent==bunch(metres(0.304),yellow,14,9).tips(x,z)
doAssert bent!=bunch(metres(0.304),yellow,15,9).tips(x,z)
let mount=root().child("pot",moveBy(0.42,1.2,-0.33)*yaw(radians(0.318)))
var art:Sculpture
art.arrange(mount,bundle,x,z)
doAssert art.pieces.len==4*9
for i,p in rest:
  # The first curve is the main stalk, followed by two secondary stems.
  let item=art.pieces[4*i]
  let g=item.mesh
  doAssert g.curveSegments.len==14
  let endIndex=g.curveSegments[9]+1
  let tip=g.curveVertices[endIndex]
  let q=localPoint(tip[0],tip[1],tip[2])
  doAssert approxEq(p,q)
  doAssert approxEq(mount.worldPoint(bent[i]),apply(item.toWorld,q))
  doAssert approxEq(mount.worldPoint(localPoint(0,0,0)),apply(item.toWorld,localPoint(0,0,0)))
  doAssert abs(length(p.rawVec3)-length(bent[i].rawVec3))<1e-6
  for j in 1..3:
    let component=art.pieces[4*i+j]
    doAssert component.mesh.varying.len==component.mesh.vertices.len
    doAssert approxEq(apply(item.toWorld,q),apply(component.toWorld,q))
    doAssert component.finish.sunScatter>0
for bad in [Inf.float32, NaN.float32, -1.3'f32]:
  try:
    discard bundle.tips(radians(bad),z)
    doAssert false
  except ValueError:discard
  try:
    discard bunch(metres(bad),yellow)
    doAssert false
  except ValueError:discard
echo "PASS fixed tie, three heads per stem, detached-time replay, world-space tip positions"
