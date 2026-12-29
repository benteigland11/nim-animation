## Discover separately moving assemblies by refining a partition across a
## rehearsal. A pause or a return to the starting mark never reunites groups.
import std/[sets,algorithm]
import ./api
from ../../cg/modeling_mesh_clearance_nim/src/mesh_clearance_lib import ContactSurface,contactSurface,firstContact,Clearance

type
  MotionRegistry* = object
    ids:seq[string]
    rest:seq[Affine[World,Local]]
    meshes:seq[Mesh]
    groups:seq[int]
    count:int
    samples:int
  ContactPair* = tuple[a,b:int]
  SurfaceContact* = object
    groups*:ContactPair
    first*,second*:string
    point*:Vec3
  AssemblyScan* = object
    candidates*,queries*:int
    contacts*:seq[SurfaceContact]

func assemblies*(r:MotionRegistry):int=r.count
func members*(r:MotionRegistry):int=r.ids.len
func assemblyOf*(r:MotionRegistry,i:int):int=r.groups[i]

proc validate(r:MotionRegistry,art:Sculpture) =
  if art.pieces.len!=r.ids.len:raise newException(ValueError,"Mechanical roster changed")
  for i,p in art.pieces:
    if string(p.id)!=r.ids[i] or p.mesh.triangles.len==0:
      raise newException(ValueError,"Expected mounted triangles for " & r.ids[i])

type Travel=Affine[World,World]
func follows(a,b:Travel):bool =
  for i in 0..3:
    for j in 0..2:
      if abs(a.cols[i][j]-b.cols[i][j])>0.00002'f32:return false
  true

func rigid(t:Travel):bool =
  for i in 0..2:
    for j in i..2:
      var x=0'f32
      for k in 0..2:x+=t.cols[i][k]*t.cols[j][k]
      if abs(x-float32(ord(i==j)))>0.00002'f32:return false
  true

proc registerPose*(r:var MotionRegistry,art:Sculpture) =
  ## Pass the same ordered mesh roster at every sample. Meshes are immutable.
  ## Changing stock and telescoping pieces get their own groups. Compare
  ## rotation and translation in a common frame, removing the rest transform.
  if r.samples==0:
    if art.pieces.len==0:raise newException(ValueError,"Empty mechanical roster")
    var seen:HashSet[string]
    for p in art.pieces:
      let inv=inverse(p.toWorld)
      if inv.issues.len>0 or p.mesh.triangles.len==0 or seen.containsOrIncl(string(p.id)):
        raise newException(ValueError,"Invalid mechanical part " & string(p.id))
      r.ids.add string(p.id)
      r.rest.add inv.value
      r.meshes.add p.mesh
      r.groups.add 0
    r.count=1
  else:
    r.validate(art)
    var children=newSeq[seq[tuple[travel:Travel,group:int]]](r.count)
    var count=0
    for i,p in art.pieces:
      let t=compose(p.toWorld,r.rest[i])
      let parent=r.groups[i]
      var group= -1
      if p.mesh==r.meshes[i] and rigid(t):
        for child in children[parent]:
          if follows(child.travel,t):
            group=child.group
            break
        if group<0:children[parent].add (t,count)
      if group<0:
        group=count
        inc count
      r.groups[i]=group
    r.count=count
  inc r.samples

type Skin=object
  low,high:Vec3
  points:seq[Vec3]
  group:int
  surface:ContactSurface

proc scanAssemblies*(r:MotionRegistry,art:Sculpture):AssemblyScan =
  ## Replay registered poses. Sweep world bounds along a
  ## coordinate axis and confirm the first surface hit per assembly pair.
  if r.samples<2:raise newException(ValueError,"Register motion before scanning")
  r.validate(art)
  var skins=newSeq[Skin](r.members)
  var order=newSeq[int](r.members)
  for i,p in art.pieces:
    var s=Skin(group:r.groups[i],low:vec3(Inf,Inf,Inf),high:vec3(-Inf,-Inf,-Inf))
    s.points=newSeq[Vec3](p.mesh.vertices.len)
    for j,v in p.mesh.vertices:
      let q=p.toWorld.apply(v).rawVec3
      s.points[j]=q
      for k in 0..2:
        s.low[k]=min(s.low[k],q[k])
        s.high[k]=max(s.high[k],q[k])
    skins[i]=move(s)
    order[i]=i
  order.sort(proc(a,b:int):int=cmp(skins[a].low[0],skins[b].low[0]))
  var found:HashSet[ContactPair]
  for n,i in order:
    template a:untyped=skins[i]
    for m in n+1..<order.len:
      let j=order[m]
      template b:untyped=skins[j]
      if b.low[0]>a.high[0]:break
      if a.group==b.group or a.high[1]<b.low[1] or b.high[1]<a.low[1] or
          a.high[2]<b.low[2] or b.high[2]<a.low[2]:continue
      let key=(min(a.group,b.group),max(a.group,b.group))
      inc result.candidates
      if key in found:continue
      inc result.queries
      if a.surface==nil:a.surface=contactSurface(a.points,art.pieces[i].mesh.triangles)
      if b.surface==nil:b.surface=contactSurface(b.points,art.pieces[j].mesh.triangles)
      var gap:Clearance
      if firstContact(a.surface,b.surface,1e-7,gap):
        found.incl key
        let x=if a.group<b.group:i else:j
        let y=if a.group<b.group:j else:i
        result.contacts.add SurfaceContact(groups:key,first:r.ids[x],second:r.ids[y],
          point:vec3(gap.pointA[0].float32,gap.pointA[1].float32,gap.pointA[2].float32))
