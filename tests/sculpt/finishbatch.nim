import std/strutils
import sculpt/[api, finishbatch]

type Material = enum dark,unused,light
let palette:array[Material,Finish]=[enamel(vec3(0.1,0.2,0.3)),enamel(vec3(0,0,0)),enamel(vec3(0.7,0.7,0.7))]
let shape=ball(1,8,6)
let axis=moveBy(3,4,5)*yaw(radians(0.85))
let original=shape.vertices[9]
let props=batchSet(palette,"street",slab,insertShape):
  insertShape(light,shape,axis,0.5,2,1.25)
  for i in 1..3:
    slab(dark,i.float32,0,0,1,1,1)
  insertShape(light,shape,moveBy(-3,0,0),1,1,1)
doAssert props.pieces.len==2
doAssert props.pieces[0].id.string.endsWith("streetdark")
doAssert props.pieces[1].id.string.endsWith("streetlight")
let m=props.pieces[1].mesh
doAssert m.vertices.len==shape.vertices.len*2 and m.triangles.len==shape.triangles.len*2
doAssert props.pieces[0].mesh.triangles.len==blockMesh().triangles.len*3
for i,v in shape.vertices:
  let t=v.rawVec3
  let expected=axis.apply(localPoint(t[0]*0.5,t[1]*2,t[2]*1.25))
  doAssert length(m.vertices[i]-expected)<1e-5
  let n=shape.normals[i].rawVec3
  let tangent=axis.apply(Direction[Local](vec3(-n[1]*0.5,n[0]*2,0)))
  doAssert abs(dot(tangent.rawVec3,m.normals[i].rawVec3))<1e-5
  doAssert m.uv[i]==shape.uv[i] and m.uv[i+shape.vertices.len]==shape.uv[i]
doAssert length(shape.vertices[9]-original)==0
for j in shape.triangles.len..<m.triangles.len:
  for v in m.triangles[j]:doAssert v>=shape.vertices.len
var batch=finishBatch(Material)
template rejects(op:untyped) =
  block:
    var caught=false
    try:op
    except ValueError:caught=true
    doAssert caught
rejects batch.stampBox(dark,0,0,0,1,-1,1)
rejects batch.stampMesh(light,shape,stretch(2,1,1),1,1,1)
rejects batch.stampMesh(light,shape,axis,0,1,1)
let custom=blockMesh()
custom.varying.setLen(custom.vertices.len)
rejects batch.stampMesh(light,custom,axis,1,1,1)
batch.stampBox(light,0,0,0,1,1,1)
let baked=batch.finishSet("block",palette)
rejects batch.stampBox(light,0,0,0,1,1,1)
doAssert baked.pieces.len==1 and baked.pieces[0].mesh.triangles.len==12
echo "PASS typed finish bins, ordering, transformed normals, UVs, indices and invalid inputs"
