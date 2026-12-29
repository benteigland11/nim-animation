import std/[math,strutils]
import sculpt/[sandwake,industrial,cinema,surface]
template rejects(code:untyped) =
  try:
    code
    doAssert false
  except ValueError:discard

const
  origin=vec3(1,0.04,0)
  still=vec3(0,0,0)
  puff=dustCue(origin,vec3(0,0,1),1,2,1,1.2,1.5)
var a=dustWake(still)
var b=dustWake(vec3(2,0,0))
a.release(puff)
b.release(puff)
rejects:discard dustWake(vec3(0,NaN.float32,0))
rejects:discard dustCue(origin,still,1,0,1,1,1)
rejects:discard dustWake(still).dustGlsl()
rejects:b.scatter(origin,1,1,1,1,45,0)
doAssert a.grains(0.999).vertices.len==0 and a.grains(3).vertices.len==0
let calm=a.grains(1.28)
let drift=b.grains(1.28)
calm.validate()
drift.validate()
doAssert calm.vertices.len==drift.vertices.len and drift.vertices.len>0
for i,p in drift.vertices:
  doAssert p.rawVec3[0]>calm.vertices[i].rawVec3[0] and p.rawVec3[1]>=0
b.scatter(origin,2,1.2,2,1.3,188)
let first=b.grains(2.2)
discard b.grains(2.6)
doAssert first.vertices==b.grains(2.2).vertices
doAssert "SCULPT_CAMERA_AIR" in b.dustGlsl()
for m in [enamel(vec3(0.12,0.01,0.01),0.2,0.24,coat=0.92).coachPaint,
          enamel(vec3(0.47,0.49,0.52),0.97,0.19).brushedStock]:
  let dusty=m.sandPacked
  doAssert dusty.program.independentOfUV and dusty.program.host==dusty.shader
  doAssert m.program.glsl() in dusty.program.glsl()
  var point=ShadingPoint(local:localPoint(0.2,0.45,0.5))
  var clean=SurfaceResponse(dye:m.base,roughness:m.roughness,metal:m.metal,coat:m.coat)
  var coat=clean
  var moved=clean
  m.shader(point,clean)
  dusty.shader(point,coat)
  point.position=worldPoint(7,-12,18)
  dusty.shader(point,moved)
  doAssert moved.dye==coat.dye and coat.dye!=clean.dye and coat.metal<clean.metal
  doAssert coat.roughness>clean.roughness and coat.coat<=clean.coat
echo "PASS contact clock, crosswind, recovery, stable grain paths and sand over moving finishes"

var spray=dustWake(vec3(1,0,0))
rejects:spray.sandFan(origin,still,0,3,0.35)
spray.sandFan(origin,vec3(1,0,0),1,3,0.35,grains=240)
let cloud=spray.grains(1.19)
cloud.validate()
doAssert cloud.vertices.len>200 and cloud.vertices.len<=960
doAssert spray.grains(0.99).vertices.len==0
doAssert spray.grains(2.7).vertices.len==0
doAssert spray.grains(1.19).vertices==cloud.vertices
echo "PASS directed sand and repeatable packets"

var hollow=spray
hollow.landOn(proc(x,z,t:float32):float32= -0.17)
var below=0
for k in 100..245:
  let sec=float32(k)/100
  for j in 0..<240:
    let g=hollow.grainAt(0,j,sec)
    if g.alive:
      doAssert g.p[1] >= -0.171
      if g.p[1]<0:inc below
doAssert below>0
doAssert hollow.grains(2.69).vertices.len==0
echo "PASS airborne grains reach into a hollow and settle"

block movingLip:
  var cut=dustWake(still)
  let a=vec3(0,0.05,0)
  let b=vec3(0,0.05,0.3)
  rejects:cut.sandSweep(a,b,1,0,1)
  cut.sandSweep(a,a,1,0.1,1)
  cut.sandSweep(a,b,1,0.1,0)
  doAssert cut.grains(1.1).vertices.len==0
  cut.sandSweep(a,b,1,0.1,1)
  cut.landOn(proc(x,z,sec:float32):float32=0)
  let plume=cut.grains(1.22)
  plume.validate()
  doAssert plume.vertices.len>1000 and cut.grains(0.999).vertices.len==0
  var mean=vec3(0,0,0)
  for p in plume.vertices:mean=mean+p.rawVec3
  mean=mean*(1'f32/plume.vertices.len.float32)
  doAssert mean[2]>b[2] and mean[1]>0.1
  doAssert cut.grains(3).vertices.len==0 and cut.grains(1.22).vertices==plume.vertices
  echo "PASS moving lip, forward ejection and settling"
