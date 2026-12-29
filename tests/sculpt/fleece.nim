import sculpt/fleece

static:
  doAssert not compiles(cardWool(metres(0.1),metres(0.15),steps=12))
  doAssert not compiles(cardWool(metres(0.1),degrees(10)))

let wool=cardWool(metres(0.11),metres(0.14),seed=17,locks=16,fibres=12)
let rest=wool.winnow()
let pose=wool.winnow(degrees(52),degrees(-23))
doAssert rest.curveSegments.len==16*12*20
doAssert rest.curveSegments==pose.curveSegments and rest.varying==pose.varying
doAssert rest.curveVertices!=pose.curveVertices
doAssert rest.curveVertices==wool.winnow().curveVertices
doAssert rest.curveVertices!=cardWool(metres(0.11),metres(0.14),18,16,12).winnow().curveVertices

func point(m:Mesh,i:int):Vec3 =
  let p=m.curveVertices[i]
  vec3(p[0],p[1],p[2])

for i in 0..<16*12:
  let root=i*21
  doAssert rest.point(root)==pose.point(root) and length(rest.point(root))<=0.11
  var span=0'f32
  for j in root..<root+20:
    let a=length(rest.point(j+1)-rest.point(j))
    let b=length(pose.point(j+1)-pose.point(j))
    span+=a
    doAssert abs(a-b)<0.0000001
    doAssert rest.curveVertices[j][3]>=rest.curveVertices[j+1][3]
  doAssert span>0.054 and span<0.211
let nested=root().child("frame",moveBy(1,2,0)).child("handle",yaw(radians(0.38)))
let mark=localPoint(0.02,0.19,0.06)
doAssert approxEq(nested.localize(nested.worldPoint(mark)),mark)
for bad in [Inf.float32,NaN.float32,91'f32]:
  try:
    discard wool.winnow(degrees(bad))
    doAssert false
  except ValueError:discard
try:
  discard cardWool(metres(0.1),metres(0.15),locks=4096,fibres=8192)
  doAssert false
except ValueError:discard
echo "PASS stable wool roots and topology, segment lengths, tapered tips and mounted source"
