## Bind a coat to an indexed surface once. Comb it in the deformed surface
## frame without changing root identities or stretching individual fibres.
import std/math
import ./groom, ./motion
import ../../cg/modeling_surface_roots_nim/src/surface_roots_lib
export groom, motion

type
  Lock* = object
    flow*:Vec3                   ## Local comb direction, projected onto the tangent plane.
    size*,radius*:Metres         ## Set size to zero for bare skin.
    lift*,crimp*:float32         ## Outward slope at root and sideways wave amplitude.
    shade*:float32               ## User dye coordinate passed to the fibre shader.
  CoatField* = proc(point,normal:Vec3,sample:Variation):Lock {.closure.}
  Binding = object
    site:SurfaceRoot
    along,across,phase:float32
    lock:Lock
  BoundPelt* = object
    topology:seq[array[3,int32]]
    vertices:int
    bindings:seq[Binding]
  Basis = tuple[point,n,x,y:Vec3]

func count*(pelt:BoundPelt):int = pelt.bindings.len

func basis(mesh:Mesh,r:SurfaceRoot):Basis =
  let f=mesh.triangles[r.triangle]
  for k in 0..2:
    result.point=result.point+mesh.vertices[f[k]].rawVec3*r.weight[k]
    result.n=result.n+mesh.normals[f[k]].rawVec3*r.weight[k]
  result.n=unit(result.n)
  let edge=(mesh.vertices[f[1]]-mesh.vertices[f[0]]).rawVec3
  result.y=unit(cross(result.n,edge))
  result.x=cross(result.y,result.n)

proc bindPelt*(rest:Mesh,candidates:int,seed:uint32,field:CoatField):BoundPelt =
  rest.validate()
  if candidates notin 1..1_000_000 or field==nil or rest.triangles.len==0:
    raise newException(ValueError,"Expected a coat field, triangles and 1..1000000 candidates")
  result.vertices=rest.vertices.len
  result.topology=rest.triangles
  var area=newSeq[float32](rest.triangles.len)
  for i,f in rest.triangles:
    let a=rest.vertices[f[0]]
    area[i]=0.5*length(cross(rest.vertices[f[1]]-a,rest.vertices[f[2]]-a).rawVec3)
  for i,r in surfaceRoots(area,candidates,seed):
    let b=rest.basis(r)
    let sample=variation(seed xor 0x6cd05fe7'u32,i)
    let hair=field(b.point,b.n,sample)
    let h=hair.size.toFloat32
    if h==0:continue
    let radius=hair.radius.toFloat32
    if not (h>0 and isFinite(h) and radius>0 and radius<h and
        hair.lift>=0 and isFinite(hair.lift) and hair.crimp>=0 and isFinite(hair.crimp) and
        isFinite(hair.shade) and isFinite(hair.flow)):
      raise newException(ValueError,"Invalid fibre at sample " & $i)
    let d=hair.flow-b.n*dot(b.n,hair.flow)
    let comb=if length(d)>1e-6:unit(d) else:b.x
    result.bindings.add Binding(site:r,along:dot(comb,b.x),across:dot(comb,b.y),
      phase:sample.draw(11,0,Turn),lock:hair)
  if result.count==0:raise newException(ValueError,"Coat field masked every sample")

proc combPelt*(pelt:BoundPelt,skin:Mesh,bend=vec3(0,0,0),steps=4,drape=vec3(0,0,0)):Mesh =
  ## Bend is a dimensionless local load. It acts most strongly on long
  ## hairs and at the tips. All segments keep their prescribed arc length.
  ## Varying channels contain dye coordinate, root-to-tip fraction and phase.
  skin.validate()
  if pelt.count==0 or skin.vertices.len!=pelt.vertices or skin.triangles!=pelt.topology or
     steps notin 1..24 or not isFinite(bend) or not isFinite(drape):
    raise newException(ValueError,"Expected the bound topology and a finite load")
  let n=pelt.count*(steps+1)
  result=Mesh(curveVertices:newSeq[Vec4](n),curveSegments:newSeq[int32](pelt.count*steps),
    varying:newSeq[Vec3](n),uv:newSeq[array[2,float32]](n))
  for i,r in pelt.bindings:
    let b=skin.basis(r.site)
    let dir=b.x*r.along+b.y*r.across
    let side=cross(b.n,dir)
    let h=r.lock.size.toFloat32
    let step=h/steps.float32
    var p=b.point
    let wind=(bend-b.n*min(0'f32,dot(bend,b.n)))*min(1'f32,h*12)
    for j in 0..steps:
      let k=i*(steps+1)+j
      let u=j.float32/steps.float32
      let width=r.lock.radius.toFloat32*(1-0.77*u*u)
      result.curveVertices[k]=[p[0],p[1],p[2],width]
      result.uv[k]=[0.5'f32,u]
      result.varying[k]=vec3(r.lock.shade,u,r.phase/Turn)
      if j<steps:
        result.curveSegments[i*steps+j]=k.int32
        let t=(j.float32+0.5)/steps.float32
        let wave=r.lock.crimp*sin(t*8.9+r.phase)
        let slope=r.lock.lift*(1-t)*(1-t)+0.048
        p=p+unit(dir+b.n*slope+side*wave+wind*(t*t)+drape*t)*step

from ../mesh/geometry import TriangleMesh
from ../mesh/bvh import buildBvh,intersectBvh

proc deflectPelt*(hair,cloth:Mesh,clothToHair=identity[Local,Local]()):int =
  ## Bend centre lines against a two-sided sheet in this pose. Modifies the
  ## fresh comb output in place. Preserves strand roots and segment lengths.
  ## Returns the number of affected segments. No reaction force on the sheet.
  hair.validate()
  cloth.validate()
  if hair.curveSegments.len==0 or cloth.triangles.len==0 or not isFinite(clothToHair):
    raise newException(ValueError,"Expected groom curves and a finite triangle barrier")
  var barrier:TriangleMesh
  for p in cloth.vertices:barrier.positions.add apply(clothToHair,p).rawVec3
  for f in cloth.triangles:
    for i in f:barrier.indices.add i.uint32
  let tree=buildBvh(barrier)
  var next= -1
  var rest:Vec3
  for index in hair.curveSegments:
    let j=int(index)
    let a=hair.curveVertices[j]
    let b=hair.curveVertices[j+1]
    let root=vec3(a[0],a[1],a[2])
    if j!=next:rest=root
    let endpoint=vec3(b[0],b[1],b[2])
    var delta=endpoint-rest
    let span=length(delta)
    let inherited=root!=rest
    rest=endpoint
    next=j+1
    if span<1e-9:continue
    var bent=false
    for attempt in 0..4:
      let hit=tree.intersectBvh(barrier,root,delta,1e-6,1.0)
      if not hit.hit:break
      let n=if dot(delta,hit.geomNormal)<0:hit.geomNormal else:hit.geomNormal*(-1)
      let normal=dot(delta,n)
      var sliding=delta-n*normal
      if length(sliding)<1e-8:
        let axis=if abs(n[0])<0.8:vec3(1,0,0) else:vec3(0,1,0)
        sliding=unit(cross(axis,n))
      let depth=clamp(normal*hit.t.float32+max(a[3],b[3]),-span,span)
      delta=unit(sliding)*sqrt(max(0'f32,span*span-depth*depth))+n*depth
      bent=true
    if bent:inc result
    if bent or inherited:
      let tip=root+delta
      hair.curveVertices[j+1]=[tip[0],tip[1],tip[2],b[3]]
