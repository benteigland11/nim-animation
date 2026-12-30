import sculpt/[coachline,forms,surface]

const
  a = station(-2, 0.84, 0.8, 0.81)
  b = station(0, 0.97, 0.77, 0.93)
  c = station(2, 0.74, 0.52, 0.57)
  body = coachLine([a,b,c], 0.2, 0.1)

static:
  doAssert not compiles(block:
    const invalid = coachLine([b,a,c], 0.2, 0.1)
    discard invalid)
  doAssert not compiles(block:
    const invalid = coachLine([a,b,c], 1, 0.1)
    discard invalid)

doAssert body.section(0) == vec3(b.half,b.crown,b.haunch)
doAssert body.deckPoint(0,2)[2] == 2.2'f32
doAssert body.deckPoint(0,-2)[2] == -2.1'f32
for i in -200..200:
  let z=i.float32/100
  let p=body.section(z)
  doAssert p[0] in 0.74'f32..0.97'f32 and p[1] in 0.52'f32..0.8'f32
  let l=body.deckPoint(-0.6,z)
  let r=body.deckPoint(0.6,z)
  doAssert l == vec3(-r[0],r[1],r[2])
for side in [-1'f32,1]:
  let panel=body.deckSkin(side,0.0,0.6,-1,1)
  panel.validate()
  doAssert panel.triangles.len>0
  let fender=body.deckSkin(side,0.6,1,-1,1)
  var common=0
  for pt in panel.varying:
    if pt in fender.varying:inc common
  doAssert common==33
let pivot=vec3(0,1,2)
let target=vec3(3,3,-1)
for i in 0..2:
  let u=i.float32/2
  let pose=panelTravel(pivot,target,vec3(90,-15,20),u,u,vec3(0,1,0))
  let point=pose.apply(localPoint(0,1,2)).rawVec3
  let lift=if i==1:1 else:0
  doAssert length(point-lerp(pivot,target,u)-vec3(0,lift.float32,0))<0.00001
