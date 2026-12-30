## Directional clearance of mounted geometry. Positive separation on any
## axis proves the whole meshes disjoint, even for nonconvex shapes.
import std/[strutils,tables]
import ./api
from ../../cg/modeling_mesh_clearance_nim/src/mesh_clearance_lib import ContactSurface, contactSurface, firstContact, Clearance, meshClearance

type ClearanceHull* = object
  points:seq[Vec3]
  axes:array[3,Vec3]
  center:Vec3

proc enclose*(h:var ClearanceHull,piece:Piece) =
  for v in piece.mesh.vertices:h.points.add piece.toWorld.apply(v).rawVec3

proc clearanceHull*(piece:Piece):ClearanceHull =
  let pose=piece.toWorld
  result.center=pose.apply(localPoint(0,0,0)).rawVec3
  for i in 0..2:
    var axis=vec3(0,0,0)
    axis[i]=1
    result.axes[i]=unit(pose.apply(localPoint(axis[0],axis[1],axis[2])).rawVec3-result.center)
  result.enclose(piece)
  if result.points.len==0:raise newException(ValueError,"Empty clearance hull")

func axisGap(a,b:ClearanceHull,n:Vec3):float32 =
  var al,bl=Inf.float32
  var ah,bh= -Inf.float32
  for p in a.points:
    let x=dot(n,p)
    al=min(al,x)
    ah=max(ah,x)
  for p in b.points:
    let x=dot(n,p)
    bl=min(bl,x)
    bh=max(bh,x)
  max(bl-ah,al-bh)

func clearanceBound*(a,b:ClearanceHull):float32 =
  ## Conservative lower bound in metres. A nonpositive result is a
  ## possible collision, not a penetration depth.
  if a.points.len==0 or b.points.len==0:raise newException(ValueError,"Missing geometry")
  result= -Inf.float32
  template test(axis:Vec3) =
    block:
      let n=axis
      if dot(n,n)>1e-9:result=max(result,axisGap(a,b,unit(n)))
  test(a.center-b.center)
  if result>0.05:return
  for i in 0..2:
    test(a.axes[i])
    test(b.axes[i])
    if result>0.05:return
    for j in 0..2:test(cross(a.axes[i],b.axes[j]))

type
  ClearanceProfile* = object
    subject,joint:string
    margin:float32
  ClearancePair* = object
    subject*,obstacle*:string
    bound*:float32
  ClearanceScan* = object
    subjects*,obstacles*,joined*,projections*:int
    closest*:ClearancePair
    issues*:seq[ClearancePair]
  Box = object
    lo,hi:Vec3

func clearanceProfile*(subject:string,margin:float32,joint=""):ClearanceProfile =
  ## One entire mount versus the rest of the sculpture. An optional
  ## mating joint is excluded. Use absolute paths without trailing '/'.
  func path(s:string):bool =
    s.len>1 and s[0]=='/' and s[^1]!='/' and "//" notin s
  if not path(subject) or not (margin>=0 and margin<Inf) or
      (joint.len>0 and (not path(joint) or (joint & "/").startsWith(subject & "/") or
       (subject & "/").startsWith(joint & "/"))):
    raise newException(ValueError,"Expected disjoint mount paths and a finite nonnegative margin")
  ClearanceProfile(subject:subject & "/",margin:margin,
                   joint:if joint.len>0:joint & "/" else:"")

func empty():Box =
  Box(lo:vec3(Inf,Inf,Inf),hi:vec3(-Inf,-Inf,-Inf))

func expand(b:var Box,p:Vec3) =
  for i in 0..2:
    b.lo[i]=min(b.lo[i],p[i])
    b.hi[i]=max(b.hi[i],p[i])

func gap(a,b:Box):float32 =
  result= -Inf.float32
  for i in 0..2:
    result=max(result,max(a.lo[i]-b.hi[i],b.lo[i]-a.hi[i]))

proc scanClearance*(art:Sculpture,profile:ClearanceProfile,refine=false):ClearanceScan =
  ## Full mounted vertices at this instant. First reject against the whole
  ## assembly, then each leaf. Only project nearby pairs on oriented axes.
  ## Issues include unresolved pairs, even if one solid contains another.
  ## For a close pass, refine tries the nearest surface points' axis.
  ## Only a separating projection of both complete leaves proves a gap.
  if profile.subject.len==0:raise newException(ValueError,"Missing clearance profile")
  var leaves:seq[tuple[id:string,box:Box,hull:ClearanceHull,index:int]]
  var envelope=empty()
  for i,piece in art.pieces:
    let id=string(piece.id)
    if not id.startsWith(profile.subject):continue
    let hull=piece.clearanceHull
    var box=empty()
    for p in hull.points:box.expand(p)
    envelope.expand(box.lo)
    envelope.expand(box.hi)
    leaves.add (id,box,hull,i)
  result.subjects=leaves.len
  if leaves.len==0:raise newException(ValueError,"No pieces under " & profile.subject)
  result.closest.bound=Inf.float32
  for piece in art.pieces:
    let id=string(piece.id)
    if id.startsWith(profile.subject):continue
    if profile.joint.len>0 and id.startsWith(profile.joint):
      inc result.joined
      continue
    inc result.obstacles
    if piece.mesh.vertices.len==0:raise newException(ValueError,"Empty obstacle " & id)
    var box=empty()
    for v in piece.mesh.vertices:box.expand(piece.toWorld.apply(v).rawVec3)
    template cutoff:float32=max(result.closest.bound,profile.margin)
    if gap(envelope,box)>cutoff:continue
    var other:ClearanceHull
    for leaf in leaves:
      let broad=gap(leaf.box,box)
      if broad>cutoff:continue
      if other.points.len==0:other=piece.clearanceHull
      inc result.projections
      var bound=max(broad,leaf.hull.clearanceBound(other))
      if refine and bound<=profile.margin and piece.mesh.triangles.len>0 and
          art.pieces[leaf.index].mesh.triangles.len>0:
        let near=meshClearance(leaf.hull.points,art.pieces[leaf.index].mesh.triangles,
                               other.points,piece.mesh.triangles)
        if near.distance>1e-7:
          var axis:Vec3
          for i in 0..2:axis[i]=(near.pointA[i]-near.pointB[i]).float32
          bound=max(bound,axisGap(leaf.hull,other,unit(axis)))
      let pair=ClearancePair(subject:leaf.id,obstacle:id,bound:bound)
      if bound<result.closest.bound:result.closest=pair
      if bound<=profile.margin:result.issues.add pair
  if result.obstacles==0:raise newException(ValueError,"No clearance obstacles")
  if profile.joint.len>0 and result.joined==0:
    raise newException(ValueError,"Missing joint " & profile.joint)

type PackingPlan* = object
  profiles:seq[ClearanceProfile]

func packingPlan*(mounts:openArray[string],margin:float32):PackingPlan =
  ## Declare independent storage units. A const plan rejects duplicate or
  ## nested paths at compile time. No mating-joint exceptions in a bay.
  if mounts.len==0:raise newException(ValueError,"Empty packing plan")
  for path in mounts:
    let entry=clearanceProfile(path,margin)
    for old in result.profiles:
      if entry.subject.startsWith(old.subject) or old.subject.startsWith(entry.subject):
        raise newException(ValueError,"Overlapping packing units " & path & " and " & old.subject)
    result.profiles.add entry

proc requirePacking*(art:Sculpture,plan:PackingPlan):ClearancePair =
  ## Each unit against the entire rest of the model, including unlisted
  ## parts and fully enclosed solids. Internal fit needs finer units.
  if plan.profiles.len==0:raise newException(ValueError,"Missing packing plan")
  result.bound=Inf.float32
  for entry in plan.profiles:
    let scan=art.scanClearance(entry)
    if scan.closest.bound<result.bound:result=scan.closest
  if result.bound<=plan.profiles[0].margin:
    raise newException(ValueError,"Cannot certify parked clearance for " &
      result.subject & " against " & result.obstacle & " (bound " &
      $result.bound & " m, required > " & $plan.profiles[0].margin & " m)")

func slidePast*(carrier:Pose,axis:Vec3,inset,margin:float32,
                stops:openArray[tuple[pose:Pose,halfSize:Vec3]]):Pose =
  ## One-sided prismatic slide. Each stop is a mounted rectangular envelope.
  ## Inset includes everything behind the bearing along the travel direction.
  if not (dot(axis,axis)>1e-9 and inset>=0 and margin>=0):
    raise newException(ValueError,"Invalid slide direction or setback")
  let n=unit(axis)
  var travel=0'f32
  for stop in stops:
    var reach=dot(stop.pose.translationPart-carrier.translationPart,n)
    for i,h in stop.halfSize:
      if not (h>=0):raise newException(ValueError,"Invalid stop extent")
      let c=stop.pose.cols[i]
      reach+=h*abs(dot(vec3(c[0],c[1],c[2]),n))
    travel=max(travel,reach+inset+margin)
  let d=n*travel
  moveBy(d[0],d[1],d[2])*carrier

type
  AssemblyCrossing* = object
    first*,second*:string
    pieceA*,pieceB*:string
  Skin = object
    index:int
    box:Box
    points:seq[Vec3]
  Bank = object
    box:Box
    skins:seq[Skin]

func apart(a,b:Box):bool =
  for k in 0..2:
    if a.hi[k]<b.lo[k] or b.hi[k]<a.lo[k]:return true

proc assemblyCrossings*(model:Sculpture,group:proc(id:string):string,
                        testPair:proc(a,b:string):bool=nil):seq[AssemblyCrossing] =
  ## First touching triangle mesh pair per assembly pair. Empty names opt out.
  ## Optional testPair receives candidate names in lexical order before narrow phase.
  ## No inference of solid containment. A common rigid transform can be omitted.

  var banks:OrderedTable[string,Bank]
  for i,p in model.pieces:
    let name=group(p.id.string)
    if name=="" or p.mesh.triangles.len==0: continue
    var skin=Skin(index:i,box:empty(),points:newSeq[Vec3](p.mesh.vertices.len))
    for j,v in p.mesh.vertices:
      skin.points[j]=apply(p.toWorld,v).rawVec3
      skin.box.expand(skin.points[j])
    if not banks.hasKey(name):banks[name]=Bank(box:empty())
    banks[name].box.expand(skin.box.lo)
    banks[name].box.expand(skin.box.hi)
    banks[name].skins.add move(skin)
  # An assembly can be a long track boundary with many overlapping leaf
  # boxes. Build each triangle tree once per pose, only for candidate pairs.
  var trees=newSeq[ContactSurface](model.pieces.len)
  for a,left in banks:
    for b,right in banks:
      if a>=b or apart(left.box,right.box):continue
      if testPair!=nil and not testPair(a,b):continue
      block pair:
        for x in left.skins:
          if apart(x.box,right.box):continue
          for y in right.skins:
            if apart(x.box,y.box):continue
            let p=model.pieces[x.index]
            let q=model.pieces[y.index]
            if trees[x.index]==nil:
              trees[x.index]=contactSurface(x.points,p.mesh.triangles)
            if trees[y.index]==nil:
              trees[y.index]=contactSurface(y.points,q.mesh.triangles)
            var hit:Clearance
            # Largest float64 below 1e-7 preserves the strict gap threshold.
            const margin=cast[float64](cast[uint64](1e-7)-1)
            if firstContact(trees[x.index],trees[y.index],margin,hit):
              result.add AssemblyCrossing(first:a,second:b,pieceA:p.id.string,pieceB:q.id.string)
              break pair
