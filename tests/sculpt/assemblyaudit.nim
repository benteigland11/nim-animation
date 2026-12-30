## Test motion discovery and the sweep against the independent exhaustive scan.
import std/[sets,strutils]
import sculpt/[api,assemblyaudit,clearance]
let stock=blockMesh()
let paint=enamel(vec3(0.35,0.1,0.06))
proc rig(t:float32):Sculpture =
  let base=root().child("base",moveBy(1+t,0,0)*yaw(radians(0.5*t)))
  result.put(base,"case",stock,paint)
  result.put(base.child("bolted",moveBy(0,0.31,0)),"cap",stock,paint,stretch(0.8,0.5,0.8))
  result.put(base,"pin",stock,paint,moveBy(1.8-1.3*t,0,0))
  result.put(base,"sleeve",stock,paint,moveBy(-2,0,0)*stretch(1+t,1,1))
  result.put(base,"tip",stock,paint,moveBy(3.1-3*t,0,0))
var registry:MotionRegistry
for t in [0'f32,0.5,1,0]:registry.registerPose(rig(t))
doAssert registry.members==5 and registry.assemblies==4
doAssert registry.assemblyOf(0)==registry.assemblyOf(1)
doAssert registry.assemblyOf(2)!=registry.assemblyOf(0)
for t in [0'f32,0.5,1,0]:
  let art=rig(t)
  let scan=registry.scanAssemblies(art)
  var expected,actual:HashSet[ContactPair]
  let brute=art.assemblyCrossings(proc(id:string):string =
    for i,piece in art.pieces:
      if piece.id.string==id:return $registry.assemblyOf(i))
  for h in brute:expected.incl (parseInt(h.first),parseInt(h.second))
  for h in scan.contacts:actual.incl h.groups
  doAssert expected==actual and actual.len==scan.contacts.len
  if t==0:doAssert actual.len==0
  if t==1:doAssert actual.len==3
var swapped=rig(1)
swap(swapped.pieces[2],swapped.pieces[3])
try:
  discard registry.scanAssemblies(swapped)
  doAssert false
except ValueError:discard
var changed=rig(0)
changed.pieces.setLen(4)
try:
  registry.registerPose(changed)
  doAssert false
except ValueError:discard
echo "PASS stable roster, rigid trim, independently moving siblings, telescoping sleeve and return"

# Stable IDs and even a constant determinant can hide invented geometry.
block:
  let a=rig(0)
  let b=rig(1)
  requireRigidStock(a.pieces[1],b.pieces[1])
  proc rejected(p:Piece):bool =
    try:requireRigidStock(a.pieces[3],p)
    except ValueError:return true
  doAssert rejected(b.pieces[3])
  var p=a.pieces[3]
  p.toWorld=compose(p.toWorld,stretch(2,0.5,1))
  doAssert rejected(p)
  p=a.pieces[3]
  p.toWorld=compose(p.toWorld,stretch(-1,1,1))
  doAssert rejected(p)
  p=a.pieces[3]
  p.toWorld.cols[0][1]+=0.1
  doAssert rejected(p)
  p=a.pieces[3]
  p.finish.unseen=true
  doAssert rejected(p)
  p=a.pieces[3]
  p.finish.transmission=0.5
  doAssert rejected(p)
  p=a.pieces[3]
  p.mesh=ball(0.2)
  doAssert rejected(p)
echo "PASS constant-size rigid stock under pose, scale, mirror, shear, visibility and mesh changes"
