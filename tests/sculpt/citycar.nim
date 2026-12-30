import std/[math,sequtils,sets,strutils,tables]
import sculpt/[compose,wreckage,motorist,citycar]

let paint=enamel(vec3(0.5,0.1,0.1),0.2,0.3)
proc span(a:Sculpture):tuple[lo,hi:Vec3] =
  result=(vec3(9,9,9),vec3(-9,-9,-9))
  for p in a.pieces:
    p.mesh.validate()
    for v in p.mesh.vertices:
      let q=p.toWorld.apply(v).rawVec3
      for k in 0..2:
        result.lo[k]=min(result.lo[k],q[k])
        result.hi[k]=max(result.hi[k],q[k])
for body in Body:
  let (fine,far)=(cityCar(body),cityCar(body,coarse=true))
  proc count(c:CityCar):int=(for p in c.parts:result+=p.mesh.triangles.len)
  doAssert far.count*5<fine.count*4,$body & " " & $far.count & " " & $fine.count
  var a:Sculpture
  a.put(root(),fine,paint)
  let (lo,hi)=a.span
  # It stands on the road and fills the outline the traffic is planned with. Mirrors stick out.
  doAssert abs(lo[1])<0.03 and abs(hi[2]-lo[2]-body.outside[2])<0.35
  doAssert hi[0]-lo[0]<body.outside[0]+0.6
  doAssert a.pieces.mapIt(it.id.string).toHashSet.len==a.pieces.len
  # Glass that is gone is not drawn, and an open door reaches out past the side.
  let panes=fine.paneNames
  doAssert panes.len>=5
  var b:Sculpture
  b.put(root(),fine,paint,CarState(gone:panes))
  doAssert b.pieces.len<=a.pieces.len-panes.len
  var c:Sculpture
  c.put(root(),fine,paint,CarState(open: @[("door.0",1'f32)]))
  doAssert c.span.hi[0]>hi[0]+0.3
  # A dent moves the metal it is in, and only once it has happened.
  let dent=Dent(first:1,last:1.1,at:vec3(0,0.7,body.outside[2]/2),push:vec3(0,0,-0.5),radius:0.8)
  var d,e:Sculpture
  d.put(root(),fine,paint,CarState(dents: @[dent]),t=5)
  e.put(root(),fine,paint,CarState(dents: @[dent]),t=0.5)
  doAssert d.span.hi[2]<hi[2]-0.1 and abs(e.span.hi[2]-hi[2])<0.001
  # Neighbouring panels that met still meet: whatever was in one place goes to one place.
  var stood:Sculpture
  stood.put(root(),fine,paint,CarState(),t=5)
  var went:Table[(int,int,int),Vec3]
  for i,p in stood.pieces:
    if "wheel" in p.id.string:continue
    for k,v in p.mesh.vertices:
      let q=v.rawVec3
      let key=(int(round(q[0]*2e4)),int(round(q[1]*2e4)),int(round(q[2]*2e4)))
      let now=d.pieces[i].mesh.vertices[k].rawVec3 # Splitting only adds points after these.
      if key in went:doAssert length(went[key]-now)<0.002
      else:went[key]=now
  # With somewhere to keep them, finished dents are made once and look no different.
  let shop=Bodywork()
  for t in [1.05'f32,5,6,1.05,7]:
    var g,h,again:Sculpture
    let s=CarState(dents: @[dent],bodywork:shop)
    g.put(root(),fine,paint,CarState(dents: @[dent]),t=t)
    h.put(root(),fine,paint,s,t=t)
    again.put(root(),fine,paint,s,t=t)
    doAssert g.pieces.len==h.pieces.len
    for i,p in g.pieces:
      doAssert p.id.string==h.pieces[i].id.string and p.mesh.vertices==h.pieces[i].mesh.vertices and p.mesh.normals==h.pieces[i].mesh.normals
      doAssert (h.pieces[i].mesh==again.pieces[i].mesh)==(t>2 or p.mesh.kept)
block: # A kept mesh is vouched for, a copy that somebody may change is not.
  let m=blockMesh(vec3(1,1,1)).keep
  let copy=Mesh()
  copy[]=m[]
  doAssert m.kept and not copy.kept
  copy.vertices[0]=Point[Local](vec3(NaN,0,0))
  var a:Sculpture
  doAssertRaises(ValueError):a.put(root(),"bad",copy,paint)
  doAssertRaises(ValueError):discard Mesh().keep
echo "city cars ok"
