## Rehearse at 48 Hz. Named exterior groups only. Body seams share edges
## in the closed coupe. Compare against the assembled car before liftoff.
import std/[os,strutils,sets]
import sculpt/clearance
import ./rig

proc group(id:string):string =
  if "/helmet/" in id:return "helmet"
  let v=id.split('/')
  if v.len>4 and v[3] in ["left","right"] and v[4] in
      ["hood","door","glass","frontWheel","rearWheel","arch","light","tailDeck",
       "calf","jaw","palm","foil","heel","tailLamp","floor"]:
    return v[3][0] & v[4]
type Pair=tuple[first,second:string]
var neighbors:HashSet[Pair]
var violations=0
var lastContact= -1
proc check(i:int) =
  let t=i.float32/48
  var model:Sculpture
  model.switchback(root().child("car",rx(0)),t,drive(t).distance)
  var low=99'f32
  var where=""
  var finger=99'f32
  var wheels=0
  for p in model.pieces:
    let id=p.id.string
    let pad="/right/palm/finger" in id
    let wheel="/rearWheel/" in id and id.endsWith("/spin/tire")
    var h=99'f32
    for v in p.mesh.vertices:h=min(h,p.toWorld.apply(v).rawVec3[1])
    if h<low:
      low=h
      where=id
    if wheel:
      inc wheels
      doAssert abs(h)<0.001
    if pad:finger=min(finger,h)
  doAssert wheels==2
  doAssert low>= -0.001, "Below road " & where
  if t>=contact and t<=releaseHand:
    doAssert abs(finger)<0.001, "Lost hand contact at " & $t
  if i==0:
    var tris=0
    for p in model.pieces:tris+=p.mesh.triangles.len
    echo "Vehicle pieces ",model.pieces.len," triangles ",tris
  var names: HashSet[string]
  for p in model.pieces:names.incl group(string(p.id))
  names.excl ""
  doAssert names.len==31
  echo i," min ",low," ",where," finger ",finger
  for hit in model.assemblyCrossings(group):
    let key=(min(hit.first,hit.second),max(hit.first,hit.second))
    if i==0 and "Wheel" notin hit.first and "Wheel" notin hit.second:
      neighbors.incl(key)
    lastContact=i
    if key notin neighbors or t>=release+0.5:
      inc violations
      echo i," hit ",hit.first," ",hit.second," ",hit.pieceA," ",hit.pieceB

let step=if paramCount()>0:paramStr(1).parseInt else:1
doAssert step>0
# The same seams can register with the body pitched under braking.
# Both reference poses precede panel release.
var loaded:Sculpture
loaded.switchback(root().child("car",rx(0)),2.3,drive(2.3).distance)
for hit in loaded.assemblyCrossings(group):
  if "Wheel" notin hit.first and "Wheel" notin hit.second:
    neighbors.incl((min(hit.first,hit.second),max(hit.first,hit.second)))
check(0)
let first=if paramCount()>1:paramStr(2).parseInt else:step
for i in countup(first,plan.frameCount*2-1,step):check(i)
echo "Last shared surface ",lastContact,"/48 s, unexpected crossings ",violations
doAssert violations==0
