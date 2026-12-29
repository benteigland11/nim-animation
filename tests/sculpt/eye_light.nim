## A black pupil in a dark room isolates the light from all stochastic paths.
import sculpt/[cinema,ocular]
when defined(animWithGl):
  import std/os
  import sculpt/[gpu_trace,hit_program]

func film(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  shadeEye(p,s,1,softFilm)

proc probe(power=1'f32, flag=false, glass=false, linked=true, offset=0.07'f32):Exposure =
  result=composeShot(Tick(0),worldPoint(0,0,1),worldPoint(0,0,0),degrees(0.04))
  result.light=meshLights(0)
  var finish=enamel(vec3(0,0,0),0,0.15)
  if linked:
    finish=finish.coated(shader=film)
    when defined(animWithGl):
      finish=finish.withHitProgram(film,"const int h_finish=1; h_pupilScale=1.0;\n" & projectedEyeBody)
  let patchMesh=patch(1,1,proc(u,v:float32):Point[Local]=localPoint((u-0.5)*0.002,(v-0.5)*0.002,0))
  result.art.put(root(),"sample",patchMesh,finish)
  if flag or glass:
    let blocker=enamel(vec3(0,0,0),0,0.2,refract=glass.float32,ior=1.5)
    result.art.put(root(),"flag",patchMesh,blocker,
      moveBy(offset/2,0,0.5)*stretch(5,5,1))
  result.eyeLight(vec3(1,0.5,0.25)*power,metres(offset),metres(0))

proc read(scene:var Exposure):tuple[light,guide:Vec3] =
  var guides:Guides
  let image=render(scene.art,5,5,scene.light,1,1,true,guides=addr guides)
  result.guide=guides.albedo[12]
  for i in 0..2:result.light[i]=image.rgba[12][i]

var open=probe()
var twice=probe(2)
var blocked=probe(flag=true)
var glazed=probe(glass=true)
var black=probe(0)
var matte=probe(linked=false)
var offAxis=probe(offset=0.3)
let a=open.read()
doAssert a.light[0]>0.03 and abs(a.light[1]*2-a.light[0])<1e-6
doAssert abs(a.guide[0]-a.light[0]/(1+a.light[0]))<1e-6
doAssert length(twice.read().light-a.light*2)<1e-5
doAssert length(glazed.read().light-a.light*0.96)<1e-5
doAssert offAxis.read().light[0]<a.light[0]*0.1
doAssert blocked.read()==black.read() and black.read()==matte.read()
doAssert black.read().light==default(Vec3) and black.read().guide==default(Vec3)
echo "PASS isolated corneal lighting, guide, falloff, flag and glass transmission"

var rolled=composeShot(Tick(0),worldPoint(0,0,2),worldPoint(0,0,0),up=worldDirection(1,0,0))
rolled.eyeLight(across=metres(0),rise=metres(0.2))
doAssert length(rolled.light.catchlight.position-vec3(0.2,0,2))<1e-6
for r in [0'f32,-1,Inf.float32,NaN.float32]:
  var rejected=false
  try:rolled.eyeLight(radius=metres(r))
  except ValueError:rejected=true
  doAssert rejected
echo "PASS camera roll and invalid light radii"

block anatomy:
  # Move a fixed probe from inside the pupil through the border, then
  # dilate over it. Only the pigment should move beneath the reflection.
  func sample(x,scale,span:float32):SurfaceResponse =
    let p=ShadingPoint(worldToLocal:identity[World,Local](),
      local:localPoint(x,0.000075,0.014),normal:Normal[World](vec3(0,0,1)),
      view:worldDirection(0,0,1),pixelSpan:span)
    result.dye=vec3(0.13,0.09,0.027)
    shadeEye(p,result,scale,softFilm)
  let iris=sample(0.00265,1,0.00008)
  let pupil=sample(0.00265,1.3,0.00008)
  doAssert length(iris.dye)>0 and pupil.dye==default(Vec3)
  doAssert iris.cornealF0==pupil.cornealF0 and iris.roughness==pupil.roughness
  doAssert iris.dye!=sample(0.00265,1,0.00077).dye
  doAssert sample(0.008,1,0.00008).roughness>iris.roughness
  echo "PASS pupil dilation, footprint filtering and softer sclera"

when defined(animWithGl):
  var pt=openDiscreteGpu(paramStr(1))
  echo pt.device.renderer
  for resident in [false,true]:
    for scene in [open,blocked,glazed,black,matte]:
      var copy=scene
      let reference=copy.read()
      let gpu=pt.renderGpu(scene.art,5,5,scene.light,spp=1,bakeMaterials=true,resident=resident)
      let tolerance=if resident:0.001'f32 else:0.015'f32
      for k in 0..2:
        doAssert abs(gpu.image.rgba[12][k]-reference.light[k])<tolerance
        doAssert abs(gpu.guides.albedo[12][k]-reference.guide[k])<tolerance
    echo "PASS GPU radiance and reflection guide, resident=",resident
  pt.destroy()
