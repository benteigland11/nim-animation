## A four-vertex card with sub-triangle detail rules out a vertex bake.
import std/strutils
import sculpt/[surface, director, gpu_trace]
when defined(animWithGl):import std/[os,math]

dualSurface ripples:
  let texture=noise(5*x,5*y,z)*0.1+0.02*floor(3*x)
  red=clamp(0.5+0.25*sin(55*u)+texture,0,1)
  green=ease(0.95,0.05,v)
  blue=abs(x)*0.15+0.1*facing+pixelSpan+0.12*abs(worldX-x)+0.03*abs(worldY+worldZ)
  roughness=max(0.05,roughness*0.6)

material stripes:
  base:
    metal=0
  paired:
    red=u
    green=0.4+0.2*cos(42*y)
    blue=v

static:
  doAssert not compiles(block:
    material mixed:
      paired:
        red=v
      surface:
        roughness=0.7)
  doAssert not compiles(block:
    dualSurface badField:
      unsupportedChannel=1)
  doAssert not compiles(block:
    dualSurface badCall:
      red=unknown(u))
  doAssert not compiles(block:
    dualSurface mutation:
      u=1)
  doAssert not compiles(block:
    dualSurface syntax:
      if u>0:red=1)

dualSurface worldOnly:
  red=noise(x,worldY,z)
dualSurface readT:
  let sample=cos(v)
  green=sample
static:
  doAssert worldOnly.independentOfUV
  doAssert not readT.independentOfUV and not ripples.independentOfUV

let base=enamel(vec3(0.5,0.4,0.3),0,0.45)
var check=SurfaceResponse(roughness:0.5)
ripples.host(ShadingPoint(u:0,v:0,facing:1),check)
doAssert check.dye[1]==1 and abs(check.roughness-0.3)<1e-6
doAssert "valueNoise3" in ripples.glsl()
doAssert "floor(" in ripples.glsl()
var negative:SurfaceResponse
ripples.host(ShadingPoint(local:localPoint(-0.1,0,0)),negative)
doAssert abs(negative.dye[0]-(0.48+0.1*valueNoise3(vec3(-0.5,0,0))))<0.00001
var translated:SurfaceResponse
ripples.host(ShadingPoint(position:worldPoint(2,1,3),local:localPoint(0,0,0)),translated)
doAssert abs(translated.dye[2]-0.36)<1e-6
doAssert "worldP.x" in ripples.glsl() and "worldP.z" in ripples.glsl()
var scene=composeShot(Tick(0),worldPoint(0,0,2),worldPoint(0,0,0),degrees(48))
let card=patch(1,1,proc(u,v:float32):Point[Local]=localPoint(u-0.5,2*v-1,0))
for i in 0..2:
  scene.art.put(root(),"card" & $i,card,(if i==1:stripes() else:base.withSurface(ripples)),
                moveBy(i.float32-1,0,0))
scene.light=meshLights(0)
block rawCoordinates:
  let physical=blockMesh()
  physical.uv[0]=[-2'f32,4'f32]
  var raw:Sculpture
  raw.put(root(),"raw",physical,base.withSurface(worldOnly))
  discard buildSahBvh(raw,96)
  raw.pieces[0].finish=base.withSurface(readT)
  try:
    discard buildSahBvh(raw,96)
    doAssert false
  except ValueError:discard
let packed=buildSahBvh(scene.art,96)
doAssert packed.mats[0].refractIorAbbe[3] == -2 and packed.mats[1].refractIorAbbe[3] == -3
doAssert packed.mats[2].refractIorAbbe[3] == -2
const w=158
const h=96
var guides:Guides
let cpu=render(scene.art,w,h,scene.light,1,2,true,guides=addr guides)
doAssert guides.albedo.len==w*h
echo "PASS paired surface lowering, CPU shading, deduplication and rejected syntax"
when defined(animWithGl):
  var pt=openDiscreteGpu(paramStr(1))
  doAssert pt.device.isDiscrete and not pt.device.isSoftware
  echo pt.device.renderer
  let gpu=pt.renderGpu(scene.art,w,h,scene.light,spp=1,bakeMaterials=true)
  var peak=0'f32
  var total=0.0
  var count=0
  for i,a in guides.albedo:
    doAssert cpu.labels[i]==gpu.image.labels[i]
    if cpu.labels[i]==0:continue
    let b=gpu.guides.albedo[i]
    doAssert isFinite(b)
    for k in 0..2:
      let delta=abs(b[k]-a[k])
      peak=max(peak,delta)
      total+=delta.float*delta.float
      inc count
  echo count," channels, peak ",peak," RMS ",sqrt(total/float(count))
  pt.destroy()
  doAssert count>30000 and peak<0.0001 and pt.ledger.liveResources==0

# The same slab and transport distances as the CPU skin-scatter fixture.
dualSurface tissue:
  shareRed=red
  shareGreen=red
  shareBlue=red
  deepRed=0.003
  deepGreen=deepRed
  deepBlue=deepRed
  shallowRed=0.00025
  shallowGreen=shallowRed
  shallowBlue=shallowRed
  red=0.35
  green=red
  blue=red
  sss=1

dualSurface veil:
  opacity=0.25
  sunScatter=0.4

var profile=SurfaceResponse(dye:vec3(0.5,0,0))
tissue.host(ShadingPoint(),profile)
doAssert profile.shallowShare==vec3(0.5,0.5,0.5)
doAssert profile.scatterProfile(0.2).radius==vec3(0.00025,0.00025,0.00025)
doAssert profile.scatterProfile(0.8).radius==vec3(0.003,0.003,0.003)
veil.host(ShadingPoint(),profile)
doAssert profile.opacity==0.25 and profile.sunScatter==0.4'f32
echo "PASS paired tissue distances, scattering fractions and coverage"

when defined(animWithGl):
  var tracer=openDiscreteGpu(paramStr(1))
  proc transmission(share:float32):float32 =
    var sc=composeShot(Tick(0),worldPoint(0,0,1),worldPoint(0,0,0),degrees(0.15))
    sc.light=meshLights(0)
    sc.light.sun=sunlight(worldDirection(0,0,-1),vec3(1,1,1),degrees(1))
    let slab=enamel(vec3(share,0,0)).withSurface(tissue)
    sc.art.put(root(),"slab",blockMesh(vec3(0.1,0.1,0.0015)),slab)
    let reference=render(sc.art,8,8,sc.light,512,4,true)
    let gpu=tracer.renderGpu(sc.art,8,8,sc.light,spp=512)
    var cpu:float32
    for i,c in reference.rgba:
      cpu+=c[1]/64
      result+=gpu.image.rgba[i][1]/64
    echo "Backlit tissue ",share," CPU ",cpu," GPU ",result
    doAssert abs(cpu-result)<0.003
  let deep=transmission(0)
  let mixed=transmission(0.5)
  let shallow=transmission(1)
  doAssert shallow>0 and deep>shallow*2 and abs(mixed-0.5*(deep+shallow))<0.04*deep
  var sc=composeShot(Tick(0),worldPoint(0,0,2),worldPoint(0,0,0),degrees(1))
  sc.light=meshLights(0)
  sc.light.horizon=vec3(0,0,1)
  sc.light.zenith=sc.light.horizon
  let front=enamel(vec3(0.64,0.64,0.64),0,1,glow=vec3(1,0,0)).withSurface(veil)
  sc.art.put(root(),"veil",card,front)
  let veilCpu=render(sc.art,8,8,sc.light,1,1,true)
  let pass=tracer.renderGpu(sc.art,8,8,sc.light,spp=1)
  doAssert veilCpu.labels==pass.image.labels
  for i,c in pass.image.rgba:
    doAssert abs(c[0]-0.25)<1e-5 and abs(c[2]-0.75)<1e-5
    doAssert abs(pass.guides.albedo[i][0]-0.16)<1e-5
  tracer.destroy()
  echo "PASS two-depth RGB scattering and primary opacity with weighted guides"
