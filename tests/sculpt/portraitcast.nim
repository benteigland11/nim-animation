import std/strutils
import sculpt/[cinema,portraitcast]
import ../../examples/outskirts/[tovin,duet]

template rejected(op:untyped) =
  block:
    var caught = false
    try:discard op
    except ValueError:caught = true
    doAssert caught

rejected castPortrait(adultBasis,FaceShape(),levels=0)
rejected castPortrait(adultBasis,FaceShape(),lidLift=[0'f32,0.55'f32])
let plain = castPortrait(adultBasis,FaceShape(),levels=2,hairs=500)
let shaped = castPortrait(adultBasis,FaceShape(jaw:0.72),levels=2,hairs=500,
  stubbleMm=1,filmSkin=true)
let a = plain.perform(expression())
let b = shaped.perform(expression())
var peak:float32
doAssert a.triangles==b.triangles
for i,p in a.vertices:
  peak = max(peak,length(p.rawVec3-b.vertices[i].rawVec3))
doAssert peak>0.0001 and peak<0.01
echo "PASS transferred jaw displacement in mm ",peak*1000
for unit in Muscle:
  var e = expression()
  e[unit] = 1
  let pose = shaped.perform(e)
  doAssert pose.triangles==b.triangles and pose.uv==b.uv and pose.varying==b.varying
  var travel:float32
  for i,p in pose.vertices:
    doAssert isFinite(p.rawVec3)
    let shift = length(p.rawVec3-b.vertices[i].rawVec3)
    travel = max(travel,shift)
    if unit==closeL and p.x < -0.004:doAssert shift<1e-6
    if unit==closeR and p.x>0.004:doAssert shift<1e-6
  doAssert travel>1e-6,$unit
doAssert shaped.perform(expression()).vertices==b.vertices
rejected shaped.perform(expression(purse=1.1))
echo "PASS independent lids, all muscles, stable surface coordinates and neutral replay"

proc checkParts(art:Sculpture,mode:EyeOptics,beard:bool) =
  var pupils,globes,fuzz,baby,stubble:int
  for part in art.pieces:
    let name = string(part.id)
    if name.endsWith("/pupil"):inc pupils
    if name.endsWith("/eye0") or name.endsWith("/eye1"):
      inc globes
      doAssert part.mesh.varying.len==part.mesh.vertices.len
    if name.endsWith("/vellus"):fuzz+=part.mesh.curveSegments.len
    if name.endsWith("/babyHairs"):baby+=part.mesh.curveSegments.len
    if name.endsWith("/stubble"):stubble+=part.mesh.curveSegments.len
  doAssert (pupils,globes)==(if mode==projectedIris:(0,2) else:(2,0))
  doAssert fuzz>0 and baby>0 and (stubble>0)==beard
for frame in [0,6,23,24,30,47]:
  duet(Tick(frame*2000)).art.checkParts(projectedIris,frame<24)
let aim = worldPoint(0,0,1)
var human,portrait:Sculpture
human.addCastHead(root(),tovinRell,expression(),aim,optics=layeredCornea)
portrait.addCastHead(root(),shaped,expression(),aim,optics=layeredCornea)
human.checkParts(layeredCornea,true)
portrait.checkParts(layeredCornea,true)
echo "PASS exclusive optics, fine hair and stubble on both rigs"

block tissueTransfer:
  let control=castPortrait(adultBasis,FaceShape(),levels=2,hairs=500,
    tissue=default(TissueProfile)).perform(expression())
  var displacement=0'f32
  for i,v in control.vertices:
    let d=length(v.rawVec3-a.vertices[i].rawVec3)
    displacement=max(displacement,d)
    let side=plain.anatomy.side[ord(v.x>plain.anatomy.mouth[0])]
    if v.y>=side.lidSection(v.x).lower:doAssert d==0
  doAssert displacement>0.0001 and displacement<0.003
  doAssert control.varying==a.varying and control.triangles==a.triangles
  echo "PASS native portrait mesh relief mm ",displacement*1000
