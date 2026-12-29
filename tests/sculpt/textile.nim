## Camera footprint, projected open area and alternating faces.
import std/math
import sculpt/[cinema,textile]

const swatch=textile(metres(1),metres(1),metres(0.01),metres(0.01),0.6,0.5)
const red=vec3(1,0,0)
const blue=vec3(0,0,1)
func sample(p:ShadingPoint):SurfaceResponse =
  result=SurfaceResponse(opacity:1,sunScatter:0.6)
  swatch.weave(p,result,red,blue)
let front=ShadingPoint(facing:1,u:0.5,v:0.5)
var back=front
back.backFace=true
doAssert sample(front).dye==red and sample(back).dye==blue
var blurred=front
blurred.pixelSpan=0.1
let s=sample(blurred)
doAssert abs(s.opacity-0.8)<1e-6
doAssert abs(s.dye[0]*s.opacity-0.45)<1e-6
doAssert abs(s.dye[2]*s.opacity-0.35)<1e-6
doAssert abs(s.sunScatter-0.6*(1-0.5*0.3/0.8))<1e-6
var failed=false
try:discard textile(metres(1),metres(1),metres(0),metres(0.03))
except ValueError:failed=true
doAssert failed

# With unlit black threads and unit background the radiance equals open area.
func whiteSky(o:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].}=vec3(1,1,1)
func blackThread(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  swatch.weave(p,s,vec3(0,0,0),vec3(0,0,0))
  s.emission=vec3(p.pixelSpan,0,0)

let m=patch(1,1,proc(u,v:float32):Point[Local]=localPoint(u-0.5,v-0.5,0))
for n in [5,25]:
  var shot=composeShot(Tick(0),worldPoint(0,0,1),worldPoint(0,0,0),degrees(2*arctan(0.5)*180/PI))
  shot.light=meshLights(0)
  shot.light.environment=whiteSky
  shot.art.put(root(),"cloth",m,enamel(vec3(0,0,0),0,1).coated(shader=blackThread))
  let c=render(shot.art,n,n,shot.light,1,1,true).rgba[(n*n) div 2]
  doAssert abs(c[1]-0.2)<1e-4 and abs(c[0]-c[1]-0.8/n.float32)<1e-4
echo "PASS yarn ordering, mean pore area, overlap, footprint and linear radiance"

# A worn finish follows the moving cloth's local width, including the two
# boundary rows, without changing the triangle surface used for collisions.
import sculpt/dynamics
import ../../examples/ridge/brocade
block:
  var model:dynamics.System
  let sheet=model.cloth(4,3,proc(u,v:float32):Point[Local]=
    localPoint(u*longSide,0,v*shortSide))
  let frame=model.simulate().sample(Tick(0))
  let mesh=sheet.meshAt(frame)
  let reference=sheet.meshAt(frame)
  mesh.dressWeft(sheet,frame)
  doAssert mesh.triangles==reference.triangles and mesh.uv==reference.uv
  doAssert mesh.varying.len==mesh.vertices.len
  for i,v in mesh.varying:
    doAssert length(v-vec3(0,0,1))<0.00001
    doAssert mesh.vertices[i].rawVec3==reference.vertices[i].rawVec3
  let finish=wornFinish()
  for reverse in [true,false]:
    for width in [0.0003'f32,0.012'f32]:
      var changed=false
      for i in 0..29:
        let p=ShadingPoint(u:0.11,v:i.float32/29,facing:0.85,backFace:reverse,
          pixelSpan:width,varying:vec3(0,0,1),normal:Normal[World](vec3(0,1,0)))
        var response=SurfaceResponse(opacity:1,normal:p.normal)
        finish.shader(p,response)
        doAssert isFinite(response.dye) and isFinite(response.normal.rawVec3)
        doAssert response.sunScatter in 0'f32..1'f32 and response.opacity in 0'f32..1'f32
        if abs(response.normal.rawVec3[2])>0.01:changed=true
      doAssert changed==(width<0.001)
echo "PASS cloth creases follow UVs, preserve collision geometry and fade below pixel scale"
