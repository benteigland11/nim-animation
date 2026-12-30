## Bake rigid set dressing into one local triangle mesh per palette key.
## Use separate pieces for moving parts and shaders that need object-local
## positions. UVs survive batching, but local positions become set-relative.
import ./api

type FinishBatch*[K:enum] = object
  meshes:array[K,Mesh]
  cube:Mesh

proc finishBatch*[K:enum](key:typedesc[K]):FinishBatch[K] =
  result.cube=blockMesh()
  for m in result.meshes.mitems:m=Mesh()

proc stampMesh*[K](batch:var FinishBatch[K],key:K,shape:Mesh,axis:Pose,
                  w,h,d:float32) =
  ## The pose carries rigid orientation only. Explicit positive scales
  ## let the normal use inverse scale without a matrix inverse per vertex.
  if batch.cube==nil:raise newException(ValueError,"Initialize a finish batch before use")
  if not (w>0 and h>0 and d>0 and isFinite(vec3(w,h,d)) and isFinite(axis)):
    raise newException(ValueError,"Expected a finite pose and positive scale")
  if shape==nil or shape.triangles.len==0 or shape.curveSegments.len!=0 or
      shape.varying.len!=0 or shape.strain.len!=0 or shape.metrics.len!=0:
    raise newException(ValueError,"Use a plain triangle mesh without curves, varying data or strain")
  shape.validate()
  let x=axis.apply(Direction[Local](vec3(1,0,0))).rawVec3
  let y=axis.apply(Direction[Local](vec3(0,1,0))).rawVec3
  let z=axis.apply(Direction[Local](vec3(0,0,1))).rawVec3
  if abs(length(x)-1)>1e-5 or abs(length(y)-1)>1e-5 or
      abs(dot(x,y))>1e-5 or length(cross(x,y)-z)>1e-5:
    raise newException(ValueError,"Expected a rigid pose. Pass the scale separately")
  let m=batch.meshes[key]
  let base=m.vertices.len.int32
  for i,v in shape.vertices:
    let p=v.rawVec3
    let n=shape.normals[i].rawVec3
    m.vertices.add axis.apply(localPoint(p[0]*w,p[1]*h,p[2]*d))
    let dir=Direction[Local](unit(vec3(n[0]/w,n[1]/h,n[2]/d)))
    m.normals.add Normal[Local](axis.apply(dir).rawVec3)
  m.uv.add shape.uv
  for t in shape.triangles:m.triangles.add [base+t[0],base+t[1],base+t[2]]

proc stampBox*[K](batch:var FinishBatch[K],key:K,x,y,z,w,h,d:float32) =
  ## Common case for mullions, road markings and trim. Reuse the unit
  ## box's face normals unchanged under positive axis-aligned scaling.
  if batch.cube==nil or not (w>0 and h>0 and d>0 and isFinite(vec3(w,h,d)) and
                             isFinite(vec3(x,y,z))):
    raise newException(ValueError,"Expected a finish batch, finite center and positive dimensions")
  let m=batch.meshes[key]
  let offset=m.vertices.len.int32
  for v in batch.cube.vertices:
    let t=v.rawVec3
    m.vertices.add localPoint(x+t[0]*w,y+t[1]*h,z+t[2]*d)
  m.normals.add batch.cube.normals
  m.uv.add batch.cube.uv
  for t in batch.cube.triangles:m.triangles.add [offset+t[0],offset+t[1],offset+t[2]]

proc finishSet*[K](batch:var FinishBatch[K],prefix:string,palette:array[K,Finish]):Sculpture =
  ## Bake in enum order, omitting unused finishes. The caller can wrap
  ## this in staticSet to reuse the meshes across exposures. Consume the
  ## builder so later stamps cannot change already checked geometry.
  if batch.cube==nil:raise newException(ValueError,"Expected a live finish batch")
  for k,m in batch.meshes:
    if m!=nil and m.triangles.len>0:result.put(root(),prefix & $k,m,palette[k])
  batch=default(FinishBatch[K])

template batchSet*(palette:typed,prefix:string,box,stamp,body:untyped):Sculpture =
  ## Bind two local builders with the palette's enum as their key type.
  block:
    type StockKey=typeof(low(palette))
    var batch=finishBatch(StockKey)
    proc box(key:StockKey,x,y,z,w,h,d:float32) =
      batch.stampBox(key,x,y,z,w,h,d)
    proc stamp(key:StockKey,shape:Mesh,axis:Pose,w,h,d:float32) =
      batch.stampMesh(key,shape,axis,w,h,d)
    body
    batch.finishSet(prefix,palette)
