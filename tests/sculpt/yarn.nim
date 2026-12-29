import sculpt/yarn

proc skein(seed:uint32,fuzz=37):Sculpture =
  result.yarnBall(root(),metres(0.065),vec3(0.2,0.14,0.1),seed,layers=8,turns=6,fuzz=fuzz)

let first=skein(14)
let second=skein(14)
let different=skein(15)
doAssert first.pieces.len==2
let wire=first.pieces[1].mesh
wire.validate()
doAssert wire.curveVertices==second.pieces[1].mesh.curveVertices
doAssert wire.curveVertices!=different.pieces[1].mesh.curveVertices
doAssert wire.curveSegments.len==8*2*6*104+37*4+35*96
doAssert wire.curveVertices.len==wire.curveSegments.len+8*2+37+1
doAssert wire.curveVertices.len==wire.varying.len
let clean=skein(14,0).pieces[1].mesh
for i,p in clean.curveVertices:
  let radius=length(vec3(p[0],p[1],p[2]))+p[3]
  doAssert radius>0.055 and radius<0.0651
  doAssert p[3]>0
  doAssert clean.varying[i][2] in 0'f32..1'f32
for p in wire.curveVertices:
  doAssert length(vec3(p[0],p[1],p[2]))+p[3]<0.071
echo "PASS packed plies, fuzz counts, radial envelope and deterministic dye variation"
template invalid(op:untyped) =
  block:
    var caught=false
    try:op
    except ValueError:caught=true
    doAssert caught
var art:Sculpture
invalid art.yarnBall(root(),metres(0),vec3(1,1,1))
invalid art.yarnBall(root(),metres(0.06),vec3(1,-1,1))
invalid art.yarnBall(root(),metres(0.06),vec3(1,1,1),layers=1)
invalid art.yarnBall(root(),metres(0.06),vec3(1,1,1),turns=0)
invalid art.yarnBall(root(),metres(0.06),vec3(1,1,1),fuzz= -1)
doAssert art.pieces.len==0
echo "PASS invalid parameters rejected before any geometry is added"
