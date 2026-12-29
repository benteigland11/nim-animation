import sculpt/director

template rejected(body:untyped) =
  block:
    var caught=false
    try:body
    except ValueError:caught=true
    doAssert caught

let a=vec3(0.08,0.7,0.1)
let b=vec3(0.4,0,2)
var s=composeShot(Tick(0),worldPoint(0,0,2),worldPoint(0,0,0))
s.light.vignette=0
s.light.aperture=0
s.light.backplate=cameraPlate(2,2,@[a,b,b,a])
let single=render(s.art,2,2,s.light,1,1,true)
let team=render(s.art,2,2,s.light,4,2,true)
doAssert single.rgba==team.rgba
for i,c in [a,b,b,a]:
  for k in 0..2:doAssert single.rgba[i][k]==c[k]
  doAssert single.labels[i]==0
rejected:discard render(s.art,1,4,s.light,1,1,true)
rejected:discard cameraPlate(2,2,@[a])
rejected:discard cameraPlate(1,1,@[vec3(1,-0.1,1)])
rejected:discard cameraPlate(1,1,@[vec3(1,NaN,1)])

let card=patch(1,1,proc(u,v:float32):Point[Local]=localPoint((u-0.5)*3,(v-0.5)*3,0))
s.art.put(root(),"scrim",card,enamel(vec3(0,0,0),0,1).coated(0.5))
let through=render(s.art,2,2,s.light,1,1,true)
s.light.backplate=cameraPlate(2,2,newSeq[Vec3](4))
let unlit=render(s.art,2,2,s.light,1,1,true)
for i,c in [a,b,b,a]:
  doAssert through.labels[i]!=0
  for k in 0..2:
    doAssert abs(through.rgba[i][k]-unlit.rgba[i][k]-c[k]*0.5)<1e-5
echo "PASS linear plates, partial occlusion, workers and invalid inputs"
