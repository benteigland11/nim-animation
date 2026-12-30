## The four everyday cars, parked where they live. city_cars DIR [view ...]
import std/[os,strutils]
import sculpt/[compose,forms,finalrender,citycar]
import ../crossing/avenue
from sculpt/brawl import spin

const width=960
let models=[cityCar(sedan),cityCar(taxi),cityCar(suv),cityCar(van)]
var tris=0
for m in models:
  var n=0
  for p in m.parts:n+=p.mesh.triangles.len
  echo m.body," ",m.parts.len," parts, ",n," triangles"
func coat(r,g,b,metal:float32):Finish=enamel(vec3(r,g,b),metal,0.38,coat=1,coatRoughness=0.03)
let paints=[coat(0.16,0.18,0.21,0.55),coat(0.86,0.42,0.02,0),coat(0.17,0.012,0.012,0.35),coat(0.74,0.74,0.72,0)]
type Spot=tuple[eye,aim:Vec3,mm:float32]
const views:array[8,Spot]=[
  (vec3(-3.4,1.35,5.6),vec3(0.1,0.72,0.3),40'f32), # Front three-quarter.
  (vec3(3.6,1.55,-5.9),vec3(-0.1,0.75,-0.2),40),   # Rear three-quarter.
  (vec3(8.6,1.1,0),vec3(0,0.85,0),44),             # Side.
  (vec3(-0.9,0.75,4.2),vec3(-0.35,0.62,1.6),50),   # The lamps.
  (vec3(2.2,1.45,1.35),vec3(0.2,0.95,0.2),32),     # In at the driver.
  (vec3(-6.5,5.2,6.5),vec3(0,0.6,0),44),           # From above.
  (vec3(4.2,1.4,5.2),vec3(0.2,0.8,0.2),40),        # Doors open.
  (vec3(1.0,0.8,-4.3),vec3(0.35,0.75,-1.8),50)]    # Tail lamps.
let street=staticSet(a):a=city(parked=false)

proc shot(which,view:int):Edit =
  let v=views[view]
  let grow=if which==3:1.28'f32 else:1'f32
  let movie=composeScene("city cars"):
    look avenueDay()
    layer:
      ex.photograph(lens(v.mm,24,8),metres(length(v.eye-v.aim)*grow))
      ex.art.camera.farM=600
      ex.art.placeSet(street)
      var s=CarState(driver:view!=6,lit:view in [3,0],braking:view in [1,7])
      if view==0:s.steer=18
      if view==6:s.open= @[("door.0",1'f32),("bonnet",0.8'f32)]
      ex.art.put(root().child("car",moveBy(-5.5,0,58)*spin(0,(if view in [1,2,4,7]:0'f32 else:0),0)),models[which],paints[which],s)
  let (e,a)=(v.eye*grow+vec3(-5.5,0,58),v.aim*grow+vec3(-5.5,0,58))
  movie.stage.addShot("car",Tick(0),(proc(t:Tick):Point[World]=worldPoint(e[0],e[1],e[2])),(proc(t:Tick):Point[World]=worldPoint(a[0],a[1],a[2])),mm=v.mm,gateMm=24,stop=8)
  movie.compileEdit()
let dir=paramStr(1)
for i in 2..paramCount():
  let q=paramStr(i).split('.') # car.view
  @[shot(q[0].parseInt,q[1].parseInt).compositionAt(Tick(0))].renderGpuSurvey(dir/paramStr(i),0,getEnv("SCULPT_CARD","7900 XTX"),
    take(width,16,12,slices=1,height=540).finalRender,extraMaterialGlsl=urbanGlsl,shaderBindings= @[pavement,pane,crownDye])
