## A four-vertex patch isolates camera-resolved skin detail from the cached
## complexion. The projected pores must survive motion without a rebake.
import sculpt/[cinema,dermis]
when defined(animWithGl):
  import std/os
  import sculpt/gpu_trace

const pigment=vec3(0.44,0.23,0.17)
func relief(q:Vec3,span,mask:float32):tuple[dye,slope:Vec3,rough:float32] =
  result.dye=pigment
  result.rough=0.54
  epidermalRelief(q,span,mask,result.dye,result.rough,result.slope)

block filtering:
  var peak,variation,grooves:float32
  for j in -80..80:
    let q=vec3(j.float32*0.00019,0.0121,-0.0062)
    let near=relief(q,0.00019,1)
    let half=relief(q,0.00019,0.5)
    let far=relief(q,0.002,1)
    doAssert isFinite(near.dye) and isFinite(near.slope)
    doAssert far.slope==default(Vec3) and far.dye==pigment
    doAssert far==relief(q,0.00019,0)
    doAssert length(near.slope-half.slope*2)<1e-6
    peak=max(peak,length(near.slope))
    variation=max(variation,length(near.dye-pigment))
    let lip=relief(q,0.00019,-1)
    grooves+=abs(lip.slope[0])-abs(lip.slope[1])
  doAssert peak>0.01 and peak<0.6 and variation>0.01 and grooves>0
  echo "PASS footprint filtering, relief control, cavity contrast and lip direction"

func resolve(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  s.skinGrain=1
  if not p.deferGrain:
    var slope:Vec3
    epidermalRelief(p.varying+p.anatomy[].grainOrigin,p.pixelSpan,1,s.dye,s.roughness,slope)
    s.normal=Normal[World](p.normal.rawVec3+vec3(slope[0],slope[1],0))

const size=96
let sheet=patch(1,1,proc(u,v:float32):Point[Local]=localPoint(0.04*u-0.02,0.04*v-0.02,0))
for p in sheet.vertices:sheet.varying.add p.rawVec3
var material=enamel(pigment,0,0.54)
material.dermis=resolve
var shot=composeShot(Tick(0),worldPoint(0,0,1),worldPoint(0,0,0),degrees(1.35))
shot.light=meshLights(0)
shot.art.put(root(),"skin",sheet,material)
new shot.art.pieces[0].anatomy
shot.art.pieces[0].anatomy.nose=vec3(0.003,0.012,0.01)
proc sample():Guides =
  discard render(shot.art,size,size,shot.light,1,2,true,guides=addr result)
let a=sample()
doAssert a.albedo[5]!=a.albedo[6] and a.normal[5]!=a.normal[6]
when defined(animWithGl):
  var gpu=openDiscreteGpu(paramStr(1))
  echo gpu.device.renderer
  proc compare(cpu:Guides,warm:bool) =
    let frame=gpu.renderGpu(shot.art,size,size,shot.light,spp=1,resident=true)
    doAssert frame.timing.refitted==warm and (frame.timing.bakedSamples==0)==warm
    var colour,normals:float32
    for i in 0..<size*size:
      colour=max(colour,length(frame.guides.albedo[i]-cpu.albedo[i]))
      normals=max(normals,length(frame.guides.normal[i]-cpu.normal[i]))
    echo "Peak GPU error in pigment ",colour," and normal ",normals
    doAssert colour<0.0002 and normals<0.0004
  compare(a,false)

# Move the actor and camera together. Keep the same coordinates in the face.
for v in sheet.vertices.mitems:v=localPoint(v.x+0.004,v.y,v.z)
shot.art.camera.eye=worldPoint(0.004,0,1)
shot.art.camera.target=worldPoint(0.004,0,0)
let moved=sample()
for i in 0..<size*size:doAssert length(a.albedo[i]-moved.albedo[i])<0.0001
when defined(animWithGl):compare(moved,true)
# Reduce the projected size to test the same cache at a different footprint.
shot.art.camera.eye=worldPoint(0.004,0,6)
let far=sample()
doAssert length(far.albedo[size*size div 2+size div 2]-pigment)<0.0001
when defined(animWithGl):
  compare(far,true)
  gpu.destroy()
echo "PASS stable bind coordinates across motion and a sixfold camera distance change"
