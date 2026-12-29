## A stretching, rotating coat must preserve hair identities and arc lengths.
import sculpt/pelt

template rejects(body:untyped) =
  block:
    var raised=false
    try:discard body
    except ValueError:raised=true
    doAssert raised

let skin=patch(14,9,proc(u,v:float32):Point[Local]=localPoint(u,v,0))
func guard(p,n:Vec3,v:Variation):Lock =
  if p[0]<0.42:return
  Lock(flow:vec3(0.75,-1,0),size:metres(0.062),radius:metres(0.00018),
       lift:0.36,crimp:0.17,shade:v.draw(2))
let hair=bindPelt(skin,1630,53,guard)
let before=hair.combPelt(skin)
let stretchSkin=skin.deform(proc(p:Point[Local],u,v:float32):Point[Local]=
  localPoint(2*u,v*0.5,0.062*u-0.18*v))
let gust=hair.combPelt(stretchSkin,vec3(1,0,0))
let calm=hair.combPelt(stretchSkin)
let rot=roll(radians(0.81))*pitch(radians(-0.33))
let rotated=hair.combPelt(skin.deform(proc(p:Point[Local],u,v:float32):Point[Local]=apply(rot,p)))
func pt(m:Mesh,i:int):Vec3 =
  let q=m.curveVertices[i]
  vec3(q[0],q[1],q[2])
doAssert hair.count in 875..1030
doAssert gust.varying==before.varying and before.curveSegments==calm.curveSegments
var maxDrift,maxArc,maxRotation:float32
for i in 0..<hair.count:
  let j=i*5
  let q=before.pt(j)
  doAssert q[0]>=0.42 and q[2]==0
  let target=vec3(q[0]*2,q[1]*0.5,q[0]*0.062-q[1]*0.18)
  maxDrift=max(maxDrift,length(gust.pt(j)-target))
  doAssert gust.pt(j)==calm.pt(j)
  doAssert length(gust.pt(j+4)-calm.pt(j+4))>0.001
  var arc=0'f32
  for k in j..j+4:
    let turned=apply(rot,Point[Local](before.pt(k))).rawVec3
    maxRotation=max(maxRotation,length(turned-rotated.pt(k)))
    if k>j:arc+=length(gust.pt(k)-gust.pt(k-1))
  maxArc=max(maxArc,abs(arc-0.062))
doAssert maxDrift<5e-7 and maxArc<5e-7 and maxRotation<5e-7
doAssert hair.combPelt(skin).curveVertices==before.curveVertices
doAssert hair.combPelt(skin,drape=vec3(0,-2,0)).curveVertices!=before.curveVertices
echo "PASS ",hair.count," roots. Max drift ",maxDrift," m, length error ",maxArc," m, rotation error ",maxRotation," m"
let swapped=skin.deform(proc(p:Point[Local],u,v:float32):Point[Local]=p)
swap(swapped.triangles[0],swapped.triangles[1])
rejects hair.combPelt(swapped)
rejects hair.combPelt(skin,steps=0)
rejects hair.combPelt(skin,bend=vec3(Inf,0,0))
rejects bindPelt(skin,-1,0,guard)
rejects bindPelt(skin,5,0,nil)
rejects bindPelt(skin,5,0,proc(p,n:Vec3,v:Variation):Lock=Lock())
rejects bindPelt(skin,5,0,proc(p,n:Vec3,v:Variation):Lock=Lock(size:metres(0.01),radius:metres(1)))
echo "PASS mask, replay, changed topology, invalid inputs"

let curtain=patch(3,3,proc(u,v:float32):Point[Local]=localPoint(2*u-0.5,2*v-0.5,0.002))
let bent=hair.combPelt(skin)
let pressed=bent.deflectPelt(curtain)
doAssert pressed>=hair.count
for i in 0..<hair.count:
  let start=i*5
  doAssert bent.pt(start)==before.pt(start)
  for j in start+1..start+4:
    doAssert bent.pt(j)[2]<0.002
    doAssert abs(length(bent.pt(j)-bent.pt(j-1))-0.062/4)<1e-6
doAssert bent.deflectPelt(curtain)==0
let apart=hair.combPelt(skin)
doAssert apart.deflectPelt(curtain,moveBy(0,0,1))==0
doAssert apart.curveVertices==before.curveVertices
rejects apart.deflectPelt(before)
echo "PASS ",pressed," fibre deflections, clear at second pass, fixed roots and arc lengths"
