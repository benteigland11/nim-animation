## Matched and individually styled casts must share each rest shape.
import std/sets
import sculpt/[casting,cinema]
import ../../examples/outskirts/[auditions,principals]

var keys:HashSet[uint32]
var youngest=1'f32
var oldest=0'f32
for who in Candidate:
  let actor=who.auditionFace()
  let role=actor.role
  doAssert not keys.containsOrIncl(role.identityKey),labels[who]
  doAssert role.lipClearance in 0'f32..0.00206'f32,labels[who]
  let styled=who.auditionFace(matched=false)
  doAssert role.eyes==styled.role.eyes and role.restCount==styled.role.restCount
  for k in 0..<role.restCount:doAssert role.restPoint(k)==styled.role.restPoint(k)
  if who==Candidate.corin:doAssert role==castList[corinDace].role
  if who==Candidate.aven:doAssert role==castList[avenSolt].role
  youngest=min(youngest,role.anatomy.maturity)
  oldest=max(oldest,role.anatomy.maturity)
  var art:Sculpture
  art.stillFaces=true
  art.addCastHead(root(),actor,expression(blink=1),worldPoint(0,0,1))
  var eyes=0
  for part in art.pieces:
    if part.id.string in ["/eye0","/eye1"]:
      inc eyes
      doAssert part.mesh.varying.len>0
      for v in part.mesh.varying:doAssert min(v[0],v[1])<0.0005,labels[who]
  doAssert eyes==2
doAssert keys.len==20 and youngest<0.2 and oldest>0.9
echo "PASS 20 unique rest shapes, styling invariance, neutral lip spacing and 40 closed lids"
