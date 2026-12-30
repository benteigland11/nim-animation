## Build with -d:sculptDevelopment -d:animWithGl for hardware coverage.
import std/strutils
when defined(animWithGl) and defined(sculptDevelopment):
  import std/[math,os,tempfiles]
  import sculpt/surface
  from sculpt/gpu_trace import GpuPathTracer, gpuRayQueries, openDiscreteGpu, renderGpu, destroy, liveResources, detailBudget, GpuPtTiming
import sculpt/[render_device,finalrender,denoise,hit_program]

when not defined(sculptProduction):
  static:
    const gib=1'u64 shl 30
    doAssert hipTileBudgetMB(4608,1920,9*gib)==3072
    doAssert hipTileBudgetMB(4608,1920,9*gib-1)==0
    doAssert hipTileBudgetMB(4608,1920,0)==0
    doAssert hipTileBudgetMB(2304,960,16*gib)==0
    doAssert hipTileBudgetMB(7680,4320,16*gib)==0

when defined(sculptGpuDeform):
  import sculpt/strand_pose
  doAssert not captureStrands
  try:
    withStrandCapture:
      doAssert captureStrands
      raise newException(ValueError,"interrupted capture")
  except ValueError:discard
  doAssert not captureStrands

let cfg=take(80,1,2,slices=3,height=56)
let quad=patch(1,1,proc(u,v:float32):Point[Local]=localPoint(2*u-1,2*v-1,0))
let light=enamel(vec3(0.4,0.2,0.1),0,0.34,glow=vec3(0.4,0.2,0.1))
proc shot(t:Tick):Exposure =
  result=composeShot(t,worldPoint(0,0,2),worldPoint(0,0,0))
  result.light=meshLights(0)
  result.art.put(root(),"card",quad,light)
proc pattern(p:ShadingPoint,s:var SurfaceResponse) {.gcsafe,raises:[].} =
  s.dye=vec3(p.u,p.v,0.3)
  s.emission=s.dye
proc legacy(t:Tick):Exposure =
  result=shot(t)
  result.art.pieces[0].finish=light.coated(shader=pattern)

func tint(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  let pigment=ease(0.2,0.7,p.varying[0])
  s.dye=s.dye*(0.6+pigment)
  s.roughness=0.42+0.05*p.varying[1]
static:
  doAssert "dualEase" in hitBody(tint)
  doAssert "h_p.payload" in hitBody(tint)
  doAssert not compiles(hitBody(shot))
doAssert fibreProgram(tint).host==tint

let cpu=openRenderer(RenderDevice.cpu)
let plain=shot.expose(1,cfg)
let chosen=shot.expose(1,cfg.usingRenderer(cpu))
doAssert plain.image.rgba==chosen.image.rgba and plain.image.labels==chosen.image.labels
doAssert plain.names[0].string==chosen.names[0].string and plain.tick.int64==chosen.tick.int64
doAssert cfg.finalRender.usingRenderer(cpu).settings.traceIdentity==""
var badHip=false
try:discard cfg.usingRenderer(cpu,hip=true)
except ValueError:badHip=true
doAssert badHip
cpu.close()
let clean=shot(Tick(0))
let old=legacy(Tick(0))
doAssert gpuLimitations(clean.art,clean.light)==""
doAssert "callbacks" in gpuLimitations(old.art,old.light)
var art=old.art
let detail=primaryMaterials(art,80,56,old.light,2)
let i=28*80+40
doAssert detail[i].normalPiece[3]==1 and abs(detail[i].dyeRough[0]-0.5)<0.01
doAssert detail[i].emissionMetal[0]==detail[i].dyeRough[0]
echo "PASS shared exposure, CPU reference, legacy material sample and capability report"

when defined(animWithGl) and defined(sculptDevelopment):
  dualSurface uvMark:
    red=u
    blue=v
  material painted:
    stationary
    surface:
      albedo=vec3(0.5+normal[2]*0.3,uv[0],0.2)
  let model=paramStr(1)
  let strict=openRenderer(RenderDevice.gpu,model)
  let takeGpu=cfg.usingRenderer(strict)
  let gpu=shot.expose(1,takeGpu)
  doAssert gpu.names[0].string==plain.names[0].string and gpu.tick.int64==plain.tick.int64
  doAssert gpu.image.labels==plain.image.labels
  doAssert strict.lastTiming.totalMs>0 and strict.lastTiming.primaryMs==0
  doAssert takeGpu.finalRender.settings.traceIdentity==takeGpu.traceIdentity
  block deferredChildren:
    # Multiple leaves overlap along Z. A ray can miss a near triangle,
    # visit a deferred sibling, or find a closer hit and prune that sibling.
    proc layers(t:Tick):Exposure =
      result=composeShot(t,worldPoint(0,0,3),worldPoint(0,0,0))
      result.light=meshLights(0)
      for k in 0..15:
        let x=(k mod 5-2).float32*0.233+float32(int64(t) div 2000)*0.017
        let z=float32((k*7) mod 16)*0.077
        result.art.put(root(),"panel" & $k,quad,light,moveBy(x,0,z)*stretch(0.157,0.49,1))
    let single=take(71,1,2,height=41)
    for n in 0..1:
      let oracle=layers.expose(n,single,true).image
      let actual=layers.expose(n,single.usingRenderer(strict),true).image
      doAssert actual.labels==oracle.labels
      doAssert actual.labels[0]==0 and actual.labels[actual.labels.len div 2]!=0
      for j,label in oracle.labels:
        if label!=0:doAssert abs(actual.depthM[j]-oracle.depthM[j])<0.00001
    echo "PASS closest-hit traversal and deferred siblings match CPU labels and depth"
  block bandEdges:
    # Odd sensor edges and a short final dispatch. The same centre rays
    # must supply depth and IDs even when the colour samples span many bands.
    proc stripes(t:Tick):Exposure =
      result=composeShot(t,worldPoint(0,0,2),worldPoint(0,0,0))
      result.light=meshLights(0)
      for k in -5..5:
        let y=0.15'f32*k.float32
        result.art.put(root(),"line" & $(k+5),quad,light,
          moveBy(0,y,y*0.25)*stretch(3,0.07,1))
    let oracle=stripes.expose(0,take(383,1,2,height=181),true).image
    let many=take(383,64,2,height=181).usingRenderer(strict)
    let actual=stripes.expose(0,many,true).image
    doAssert actual.labels==oracle.labels
    doAssert actual.labels[0]!=actual.labels[^1]
    for j,label in oracle.labels:
      if label!=0:doAssert abs(actual.depthM[j]-oracle.depthM[j])<0.00001
    echo "PASS partial workgroups and multi-band centre rays match CPU"
  var rejected=false
  try:discard legacy.expose(0,takeGpu)
  except ValueError as e:rejected="callbacks" in e.msg
  doAssert rejected
  let dir=createTempDir("device-","-test")
  try:
    discard shot.renderFinal(dir,0,1,takeGpu.finalRender.nativeDelivery())
    var mixed=false
    try:discard shot.renderFinal(dir,0,1,cfg.finalRender.nativeDelivery(),resume=true)
    except ValueError:mixed=true
    doAssert mixed
  finally:removeDir(dir)
  block sunlightAndRefit:
    proc solar(t:Tick):Exposure =
      result=composeShot(t,worldPoint(0,0,2),worldPoint(0,0,0),degrees(1))
      result.light=meshLights(0)
      result.light.sun=sunlight(worldDirection(0,0,1),vec3(1,1,1),degrees(0.5))
      result.art.put(root(),"matte",quad,enamel(vec3(0.64,0.64,0.64),0,1),
                     moveBy(0,0,if int64(t)==0:0'f32 else:0.25'f32))
    const test=take(11,16,2,height=11)
    let sensor=test.usingRenderer(strict)
    let first=solar.expose(0,sensor,true)
    let second=solar.expose(1,sensor,true)
    doAssert strict.lastTiming.refitted
    doAssert abs(first.image.depthM[60]-2)<1e-5 and abs(second.image.depthM[60]-1.75)<1e-5
    let expected=(0.64*0.96+0.01)/3.14159265359
    doAssert abs(first.image.rgba[60][0]-expected)<0.0001
    proc stopped(t:Tick):Exposure =
      result=solar(t)
      result.art.camera.farM=1.8
      result.light.stratifyLens=true
      result.light.samplePupilOnce=true
      result.light.aperture=0.015
    for rays in [1,4]:
      let cfg=take(23,rays,2,height=19)
      for frame in 0..1:
        let a=stopped.expose(frame,cfg,true)
        let b=stopped.expose(frame,cfg.usingRenderer(strict),true)
        doAssert a.image.labels==b.image.labels
        for i,c in a.image.rgba:
          doAssert abs(c[1]-b.image.rgba[i][1])<0.0001
    echo "PASS solar radiance, thin lens, clipping and moving BVH bounds"
  strict.close()
  when gpuRayQueries:
    block shaderCache:
      let temp=createTempDir("sculpt-shaders-","-test")
      defer:removeDir(temp)
      let existed=existsEnv("SCULPT_SHADER_CACHE")
      let previous=getEnv("SCULPT_SHADER_CACHE")
      defer:
        if existed:putEnv("SCULPT_SHADER_CACHE",previous)
        else:delEnv("SCULPT_SHADER_CACHE")
      putEnv("SCULPT_SHADER_CACHE",temp)
      proc probe(extra=""):auto =
        var pt=openDiscreteGpu(model)
        defer:pt.destroy()
        let scene=shot(Tick(0))
        return pt.renderGpu(scene.art,31,23,scene.light,spp=2,resident=true,
          extraMaterialGlsl=extra)
      let cold=probe()
      doAssert cold.timing.shaderCacheHits==0 and cold.timing.shaderCompiles==2
      let warm=probe()
      doAssert warm.timing.shaderCacheHits==2 and warm.timing.shaderCompiles==0
      doAssert warm.image.rgba==cold.image.rgba
      # Damage the SPIR-V payload without changing its size.
      for file in walkFiles(temp/"sculpt-spirv-v1"/"*.bin"):
        var bytes=readFile(file)
        bytes[^1]=char(ord(bytes[^1]) xor 1)
        writeFile(file,bytes)
      let repaired=probe()
      doAssert repaired.timing.shaderCompiles==2 and repaired.image.rgba==cold.image.rgba
      const hook="""void evalProceduralMaterial(uint id,vec3 world,vec3 local,
        inout vec3 dye,inout float r,inout float m,inout float c,inout float cr,inout vec3 n) {}"""
      let changed=probe(hook)
      doAssert changed.timing.shaderCompiles==1 and changed.timing.shaderCacheHits==1
      # A run of 64 spaces leaves the low eight FNV bits unchanged.
      # Alternate these two byte-distinct shaders across fresh contexts.
      let collision=hook & repeat(' ',64)
      let other=probe(collision)
      doAssert other.timing.shaderCompiles==1 and other.image.rgba==changed.image.rgba
      for source in [hook,collision]:
        let hit=probe(source)
        doAssert hit.timing.shaderCacheHits==2 and hit.timing.shaderCompiles==0
        doAssert hit.image.rgba==changed.image.rgba
      putEnv("SCULPT_SHADER_CACHE","off")
      let disabled=probe()
      doAssert disabled.timing.shaderCacheHits==0 and disabled.timing.shaderCompiles==2
      doAssert disabled.image.rgba==cold.image.rgba
      writeFile(temp/"occupied","keep")
      putEnv("SCULPT_SHADER_CACHE",temp/"occupied")
      let unavailable=probe()
      doAssert unavailable.timing.shaderCompiles==2 and unavailable.image.rgba==cold.image.rgba
      doAssert readFile(temp/"occupied")=="keep"
      echo "PASS Vulkan shader cache across contexts, corruption, source changes and opt-out"
  when defined(sculptCompactRays):
    block compactQueue:
      # With zero diffuse bounces, the only continuing paths see the
      # second card. An odd sensor checks the last indirect group.
      var pt=openDiscreteGpu(model)
      defer:pt.destroy()
      const w=73
      const h=47
      proc layers(span:float32,limit:int,adaptive=true,glass=false):auto =
        var scene=composeShot(Tick(0),worldPoint(0,0,2),worldPoint(0,0,0))
        scene.light=meshLights(0)
        scene.light.maxLayers=limit
        scene.light.stratifyLens=true
        scene.light.aperture=0.01
        scene.light.focus=1.5
        var front=enamel(vec3(0,0,0),glow=vec3(0.2,0,0))
        if glass:
          front=enamel(vec3(1,1,1),refract=1,ior=1)
        else:
          front.transmission=0.5
        scene.art.put(root(),"veil",quad,front,moveBy(0,0,0.5)*stretch(span,8,1))
        scene.art.put(root(),"rear",quad,light,stretch(8,8,1))
        pt.renderGpu(scene.art,w,h,scene.light,spp=4,resident=true,adaptive=adaptive)
      let full=layers(8,2)
      let direct=layers(8,2,false)
      doAssert full.timing.continuationRays==w*h*4
      doAssert full.timing.continuationGroups==4*((w*h+31) div 32)
      doAssert full.image.rgba==direct.image.rgba and full.image.labels==direct.image.labels
      let closed=layers(8,1)
      doAssert closed.timing.continuationRays==0 and closed.timing.continuationGroups==0
      doAssert closed.image.rgba==layers(8,1,false).image.rgba
      doAssert closed.image.rgba!=full.image.rgba
      let partial=layers(0.26,2)
      doAssert partial.timing.continuationRays in 1..<partial.timing.colourSamples
      doAssert partial.timing.continuationGroups*32>=partial.timing.continuationRays
      doAssert partial.timing.continuationGroups*32-partial.timing.continuationRays<=4*31
      # An index-matched interface has no uncovered camera layer, yet
      # refraction extends the zero-bounce budget for every lens sample.
      let through=layers(8,1,glass=true)
      doAssert through.timing.continuationRays==through.timing.colourSamples
      doAssert through.image.rgba[w*h div 2][0]>0
      doAssert layers(8,2).image.rgba==full.image.rgba
      echo "PASS empty, full, partial and reused indirect ray queues with layered coverage"
  block adaptiveLens:
    var pt=openDiscreteGpu(model)
    defer:pt.destroy()
    var scene=shot(Tick(0))
    let fibre=Mesh(curveVertices: @[[0'f32,-0.6,0,0.033],[0'f32,0.6,0,0.033]],
                   curveSegments: @[0'i32],uv: @[[0'f32,0],[0'f32,1]])
    scene.art.put(root(),"fibre",fibre,enamel(vec3(0.8,0.7,0.5),glow=vec3(2,1,1)),moveBy(0,0,0.3))
    scene.art.put(root(),"skin",quad,enamel(vec3(0.6,0.3,0.2),sss=0.4),
                  moveBy(0.42,0,0.1)*stretch(0.18,0.32,1))
    const w=271
    const h=139
    template capture(samples:int,adaptiveMode:bool):untyped =
      pt.renderGpu(scene.art,w,h,scene.light,spp=samples,resident=true,adaptive=adaptiveMode)
    let pin=capture(4,true)
    doAssert pin.timing.samplePixels==[0,0,w*h]
    when gpuRayQueries:
      doAssert pin.timing.rayGroups==3 and pin.timing.rebuiltGroups==3
      let still=capture(4,true)
      doAssert still.timing.shaderCacheHits==0 and still.timing.shaderCompiles==0
      doAssert still.timing.shaderSetupMs==0
      doAssert still.timing.rebuiltGroups==0 and still.image.rgba==pin.image.rgba
      let original=fibre.curveVertices[1]
      fibre.curveVertices[1][0]+=0.28
      let moved=capture(4,true)
      doAssert moved.timing.rebuiltGroups==1 and moved.image.labels!=pin.image.labels
      fibre.curveVertices[1]=original
      let restored=capture(4,true)
      doAssert restored.image.labels==pin.image.labels and restored.timing.rebuiltGroups==1
      echo "PASS Vulkan static geometry reuse and live curve bounds"
    scene.light.stratifyLens=true
    scene.light.aperture=0.011
    scene.light.focus=1.7
    for rays in [4,33]:
      let reference=capture(rays,false)
      let fast=capture(rays,true)
      let again=capture(rays,true)
      doAssert fast.image.rgba==again.image.rgba and again.timing.refitted
      doAssert fast.image.labels==reference.image.labels
      doAssert fast.image.depthM==reference.image.depthM
      let counts=fast.timing.samplePixels
      when gpuRayQueries:
        doAssert fast.timing.priorityTiles>0 and fast.timing.standardTiles>0
        doAssert fast.timing.priorityTiles+fast.timing.standardTiles==((w+3) div 4)*((h+7) div 8)
        doAssert reference.timing.priorityTiles==0 and reference.timing.standardTiles==0
        when defined(sculptCompactRays):
          if rays!=4:
            doAssert fast.timing.continuationRays==0 and fast.timing.continuationGroups==0
        doAssert reference.timing.rayClassifyMs==0
        doAssert reference.timing.rayShadeMs==reference.timing.gpuExecMs
        for t in [fast.timing,again.timing]:
          doAssert t.rayClassifyMs>0 and t.rayShadeMs>0
          doAssert abs(t.gpuExecMs-(t.rayClassifyMs+t.rayShadeMs))<1e-6
      doAssert counts[0]+counts[1]+counts[2]==w*h
      var n=0
      for i,k in counts:
        doAssert k>0
        n+=k*detailBudget(rays)[i]
      doAssert fast.timing.colourSamples==n and n<w*h*rays
      var hits=0
      for i,id in reference.image.labels:
        if id==2:
          inc hits
          for k in 0..2:doAssert abs(fast.image.rgba[i][k]-reference.image.rgba[i][k])<0.00001
      doAssert hits>0
    echo "PASS adaptive tiers, fibre radiance, partial tiles, dispatch bands and centre hits"
  when defined(sculptGpuDeform):
    block attachedCurves:
      var pt=openDiscreteGpu(model)
      defer:pt.destroy()
      var scene=shot(Tick(0))
      let surface=patch(1,1,proc(u,v:float32):Point[Local]=localPoint(2*u-1,2*v-1,0))
      scene.art.pieces[0].mesh=surface
      # One large whisker rooted on the diagonal. Flow and lean give a 3:4:5 tip.
      let curve=Mesh(curveVertices: @[[0'f32,0,-0.06,0.06],[0'f32,0.25,0.1875+0.083*0.625,0.04],
        [0'f32,0.5,0.375,0.03]],curveSegments: @[0'i32,1],uv: @[[0'f32,0],[0'f32,0.5],[0'f32,1]])
      scene.art.put(root(),"whisker",curve,enamel(vec3(0.8,0.7,0.5)))
      let binding=StrandPose(neutral:curve,triangles:surface.triangles,
        rows: @[[0'f32,1,3,0.75],[0.5'f32,0,0.5,0.625],[0'f32,1,0,0],[0.06'f32,0.04,0.03,0.06]])
      template trace():untyped=pt.renderGpu(scene.art,181,121,scene.light,spp=1,resident=true)
      let reference=trace()
      scene.art.pieces[1].support=surface
      scene.art.pieces[1].strands=binding
      let bound=trace()
      doAssert bound.timing.residentStrands==1 and bound.image.labels==reference.image.labels
      var hits=0
      for i,id in reference.image.labels:
        if id==2:
          inc hits
          doAssert abs(bound.image.depthM[i]-reference.image.depthM[i])<0.0001
      doAssert hits>0
      let held=trace()
      doAssert held.timing.rebuiltGroups==0 and held.timing.geometryUploadBytes==0
      for v in surface.vertices.mitems:v=localPoint(v.x+0.25,v.y,0)
      let moving=trace()
      doAssert moving.timing.rebuiltGroups==2 and moving.image.labels!=bound.image.labels
      scene.art.pieces[1].strands=nil
      for v in curve.curveVertices.mitems:v[0]+=0.25
      let check=trace()
      doAssert moving.image.labels==check.image.labels and check.timing.residentStrands==0
      scene.art.pieces[1].strands=binding
      binding.rows[0][0]=float32(surface.vertices.len)
      var invalid=false
      try:discard trace()
      except ValueError:invalid=true
      doAssert invalid
      echo "PASS GPU strand attachment, moving support, stationary reuse and host fallback"

  var stale=false
  try:discard shot.expose(0,takeGpu)
  except ValueError:stale=true
  doAssert stale
  block streaming:
    let device=openRenderer(RenderDevice.gpuResident,model)
    defer:device.close()
    let sensor=take(80,1,2,height=56).usingRenderer(device)
    let mesh=patch(4,4,proc(u,v:float32):Point[Local]=localPoint(2*u-1,2*v-1,0))
    proc moving(t:Tick):Exposure =
      result=legacy(t)
      result.art.pieces[0].mesh=mesh
    let a=moving.expose(0,sensor,true)
    doAssert device.lastTiming.primaryMs==0 and device.lastTiming.streamedPrimitives==32
    doAssert device.lastTiming.updatedPrimitives==32
    discard moving.expose(0,sensor,true)
    doAssert device.lastTiming.updatedPrimitives==0 and device.lastTiming.geometryUploadBytes==0
    doAssert device.lastTiming.callbackVertices==25
    doAssert abs(a.image.rgba[i][0]-detail[i].dyeRough[0])<0.001
    for v in mesh.vertices.mitems:v=localPoint(v.x,v.y,0.3)
    let b=moving.expose(1,sensor,true)
    doAssert device.lastTiming.updatedPrimitives==32
    doAssert device.lastTiming.refitted and abs(b.image.depthM[i]-1.7)<0.002
    doAssert abs(a.image.depthM[i]-b.image.depthM[i]-0.3)<0.002
    swap(mesh.triangles[0],mesh.triangles[^1])
    discard moving.expose(2,sensor,true)
    doAssert not device.lastTiming.refitted
    mesh.varying=newSeq[Vec3](mesh.vertices.len)
    for j,v in mesh.vertices:mesh.varying[j]=v.rawVec3
    var anatomy:typeof(Piece().anatomy)
    new anatomy
    proc fitted(t:Tick):Exposure =
      result=moving(t)
      result.art.pieces[0].anatomy=anatomy
      result.art.pieces[0].finish.dermis=tint
    discard fitted.expose(3,sensor,true)
    doAssert device.lastTiming.bakedSamples>0
    discard fitted.expose(4,sensor,true)
    doAssert device.lastTiming.refitted and device.lastTiming.bakedSamples==0
    mesh.varying[1][0]+=0.01
    discard fitted.expose(5,sensor,true)
    doAssert device.lastTiming.bakedSamples>0 and device.lastTiming.keptSkinSamples==0
    anatomy.maturity=0.6
    discard fitted.expose(6,sensor,true)
    doAssert device.lastTiming.bakedSamples>0 and device.lastTiming.keptSkinSamples==0
    discard fitted.expose(7,sensor,true)
    doAssert device.lastTiming.bakedSamples==0
    echo "PASS GPU bounds, live callbacks, index replacement and skin atlas invalidation"
  block comeAndGo:
    # Pieces that appear, leave, hide or change shape between frames. A device that has
    # followed all of it must draw exactly what a new one draws at each step.
    type Seen=tuple[image:Image,timing:GpuPtTiming]
    let still=take(96,2,2,height=64)
    proc sheet(n:int,bend:float32):Mesh =
      patch(n,n,proc(u,v:float32):Point[Local]=localPoint(2*u-1,2*v-1,bend*sin(6*u)*v))
    proc play(each:proc(step:int,crowd:proc(t:Tick):Exposure)) =
      let ground=sheet(150,0.3)
      var chips:seq[Mesh]
      for k in 0..11:chips.add sheet(3+k mod 4,0.2)
      let hide=sheet(6,0.1)
      hide.varying=newSeq[Vec3](hide.vertices.len)
      for j,v in hide.vertices:hide.varying[j]=v.rawVec3
      var anatomy:typeof(Piece().anatomy)
      new anatomy
      var here:seq[int]
      var glass= -1
      proc crowd(t:Tick):Exposure =
        result=composeShot(t,worldPoint(0,0,3),worldPoint(0,0,0))
        result.light=meshLights(0)
        result.art.put(root(),"ground",ground,enamel(vec3(0.5,0.4,0.3),0,0.6),moveBy(0,0,-1)*stretch(2,2,1))
        for k in here:
          var coat=enamel(vec3(0.2+0.06*k.float32,0.5,0.3),0.2,0.4,glow=vec3(0.02,0.03,0.04)*(k mod 3).float32)
          if k mod 4==1:coat=coat.coated(shader=pattern)
          if k mod 4==2:coat=coat.withSurface(uvMark)
          if k mod 4==3:coat=painted()
          if k==glass:
            coat=enamel(vec3(0.5,0.5,0.5))
            coat.transmission=1
          result.art.put(root(),"chip" & $k,chips[k],coat,
            moveBy(0.45*(k mod 4).float32-0.7,0.5*(k div 4).float32-0.5,0.02*k.float32)*stretch(0.2,0.2,1))
        result.art.put(root(),"hide",hide,enamel(vec3(0.7,0.5,0.4),0,0.5),moveBy(1,0.8,0)*stretch(0.2,0.2,1))
        result.art.pieces[^1].anatomy=anatomy
        result.art.pieces[^1].finish.dermis=tint
      for step in 0..12:
        case step
        of 0:here= @[0,1,2,3,8]
        of 1:here= @[0,1,2,3,8,9]
        of 2:here= @[0,1,5,2,3,8,9]
        of 3:here= @[1,5,2,3,8,9]
        of 4:glass=5
        of 5:glass= -1
        of 6:swap(chips[2].triangles[0],chips[2].triangles[^1])
        of 7:chips[3]=sheet(9,0.4)
        of 8:
          for v in ground.vertices.mitems:v=localPoint(v.x,v.y,v.z+0.1)
          here= @[0,1,5,2,3,8,9,10,11]
        of 9:chips[10]=sheet(220,0.2) # Past the spare room.
        of 10:here= @[]
        of 11:here= @[0,1,2,3,4,5,6,7,8,9,10,11]
        else:discard # Nothing new.
        each(step,crowd)
    var kept:seq[Seen]
    block:
      let device=openRenderer(RenderDevice.gpuResident,model)
      defer:device.close()
      play(proc(step:int,crowd:proc(t:Tick):Exposure) =
        let made=crowd.expose(step,still.usingRenderer(device),true)
        kept.add (made.image,device.lastTiming))
    # Closing a device ends the display of every other one, so the new ones come after.
    play(proc(step:int,crowd:proc(t:Tick):Exposure) =
      let device=openRenderer(RenderDevice.gpuResident,model)
      defer:device.close()
      let made=crowd.expose(step,still.usingRenderer(device),true)
      doAssert made.image.rgba==kept[step].image.rgba and made.image.depthM==kept[step].image.depthM and
        made.image.labels==kept[step].image.labels,"step " & $step
      doAssert device.lastTiming.streamedPrimitives==kept[step].timing.streamedPrimitives)
    doAssert kept[12].timing.refitted and kept[12].timing.updatedPrimitives==0
    # Nothing here changes the skin, so whatever comes or goes, it is shaded only once.
    doAssert kept[0].timing.bakedSamples>0 and kept[0].timing.keptSkinSamples==0
    for step in 1..11:
      doAssert kept[step].timing.refitted or kept[step].timing.keptSkinSamples>0,"step " & $step
    when gpuRayQueries:
      doAssert not kept[1].timing.refitted
      doAssert kept[1].timing.geometryUploadBytes*5<kept[1].timing.geometryBytes
    echo "PASS pieces that come and go draw as on a new device"
  let preview=openRenderer(RenderDevice.gpuPreview,model)
  var pass=legacy.expose(0,cfg.usingRenderer(preview),linearOutput=true)
  doAssert preview.lastTiming.primaryMs>0
  doAssert abs(pass.image.rgba[i][0]-detail[i].dyeRough[0])<1e-4
  if paramCount()>1 and paramStr(2)=="--hip":
    var sensor=take(48,2,2,height=48).usingRenderer(preview,hip=true)
    for size in [48,48,60]:
      sensor.width=size
      sensor.height=size
      var filtered=legacy.expose(0,sensor)
      doAssert filtered.image.rgba.len==size*size
      doAssert filtered.image.labels[size*size div 2+size div 2]==1
      for pixel in filtered.image.rgba:doAssert pixel[3]==1
    let preset=sensor.finalRender.nativeDelivery()
    doAssert preset.settings.usesHip
    let withoutHip=preset.usingRenderer(preview)
    doAssert not withoutHip.settings.usesHip
    let path=createTempDir("hip-","-test")
    try:
      discard shot.renderFinal(path,0,1,preset)
      doAssert "OIDN-HIP" in readFile(path/"final.json")
      var mixedFilter=false
      try:discard shot.renderFinal(path,0,1,withoutHip,resume=true)
      except ValueError:mixedFilter=true
      doAssert mixedFilter
    finally:removeDir(path)
    echo "PASS HIP denoise reuse, resolution change, labels, alpha and resume isolation"
  echo "PASS ",preview.deviceName," shutter, strict refusal, resume isolation and hybrid detail"
  preview.close()
  if paramCount()>1 and paramStr(2)=="--hip":
    block uncertainty:
      # The left side changes radiance sharply. The quiet seam on the
      # right changes by just 1% and can donate rays at the same time.
      var pt=openDiscreteGpu(model)
      defer:pt.destroy()
      var history=stabilizer()
      proc capture(frame:int,level:float32,cut=0,width=190,enabled=true,seam=0.404'f32):auto =
        var shot=composeShot(Tick(frame*2000),worldPoint(0,0,2),worldPoint(0,0,0))
        shot.light=meshLights(0)
        shot.light.stratifyLens=true
        shot.light.aperture=0.01
        shot.light.focus=2
        for j in 0..2:
          let v=if j==0:level elif level>1:seam else:0.4'f32
          let surface=enamel(vec3(0,0,0),glow=vec3(v,v,v))
          let drift=if level>1:0.001'f32 else:0'f32
          shot.art.put(root(),"panel" & $j,quad,surface,moveBy(j.float32-0.98+drift,0,0)*stretch(0.5,1,1))
        var request=DeviceFrame(frame:frame,cut:Tick(cut),history:history,doubleSensor:true,linearOutput:true)
        pt.renderGpu(shot.art,width,134,shot.light,spp=4,resident=true,output=addr request,
                     adaptive=true,uncertainty=enabled)
      let start=capture(0,0.3)
      when defined(sculptWavefront):
        # The 190x134 capture includes partially occupied workgroups.
        let timing=start.timing
        let split=timing.rayPrimaryMs+timing.rayLightingMs+timing.rayContinueMs
        doAssert timing.rayPrimaryMs>0 and timing.rayLightingMs>0 and timing.rayContinueMs>0
        doAssert split<=timing.rayShadeMs+1e-6
      let change=capture(1,1.5)
      let reacted=capture(2,1.5)
      doAssert start.timing.addedSamples==0 and change.timing.addedSamples==0
      doAssert reacted.timing.promotedPixels>0 and reacted.timing.reducedPixels>0
      doAssert reacted.timing.colourSamples==change.timing.colourSamples+
        reacted.timing.addedSamples-reacted.timing.savedSamples
      doAssert reacted.image.labels==change.image.labels and reacted.image.depthM==change.image.depthM
      doAssert abs(reacted.image.rgba[33*95+8][0]-1.5)<0.02
      let cooled=capture(3,1.5)
      doAssert cooled.timing.budgetPressure>1
      let restart=capture(4,0.3,8000)
      doAssert restart.image.rgba==start.image.rgba and not restart.timing.historyReused
      doAssert restart.timing.budgetPressure==1 and restart.timing.colourSamples==start.timing.colourSamples
      discard capture(5,1.5,8000)
      let replay=capture(6,1.5,8000)
      doAssert replay.image.rgba==reacted.image.rgba
      doAssert replay.timing.colourSamples==reacted.timing.colourSamples
      doAssert capture(8,0.3,8000).timing.promotedPixels==0
      discard capture(9,1.5,8000)
      doAssert capture(10,1.5,8000,width=204).timing.addedSamples==0
      discard capture(11,0.3,8000,width=204,enabled=false)
      doAssert capture(12,1.5,8000,width=204).timing.addedSamples==0
      history.reset()
      discard capture(0,0.3)
      discard capture(1,0.3)
      let locked=capture(2,0.3)
      doAssert locked.timing.reducedPixels==0 and locked.timing.promotedPixels==0
      when gpuRayQueries:
        doAssert restart.timing.lightProtectedPixels==0 and restart.timing.lightDonorPixels==0
        doAssert locked.timing.lightProtectedPixels==0 and locked.timing.lightDonorPixels==0
        # Change ownership on the same tracer. In particular, an empty
        # scene exercises the dummy storage and the zero-instance tree.
        let empty=composeShot(Tick(0),worldPoint(0,0,2),worldPoint(0,0,0))
        let sky=pt.renderGpu(empty.art,81,41,empty.light,spp=1,resident=true)
        doAssert sky.timing.rayGroups==0
        when defined(sculptWavefront):
          doAssert sky.timing.rayPrimaryMs==0 and sky.timing.rayLightingMs==0 and sky.timing.rayContinueMs==0
          doAssert capture(0,0.3).image.rgba==start.image.rgba
        for id in sky.image.labels:doAssert id==0
        let card=shot(Tick(0))
        let gl=pt.renderGpu(card.art,137,101,card.light,spp=1)
        doAssert gl.image.labels[50*137+68]==1
        let restored=capture(3,0.3)
        doAssert not restored.timing.historyReused
        doAssert restored.image.rgba==start.image.rgba
        # The emissive seam has a small temporal step but no direct-light
        # variance. Compare against the original 2.5% donation boundary.
        discard capture(4,1.5,seam=0.424)
        let quiet=capture(5,1.5,seam=0.424)
        doAssert quiet.timing.lightDonorPixels>0
        doAssert quiet.timing.lightDonorPixels<=quiet.timing.reducedPixels
        doAssert quiet.timing.lightProtectedPixels==0
        echo "PASS shared Vulkan buffers, empty tree, GL preview and HIP reacquisition"
      echo "PASS temporal uncertainty, linear energy, budget feedback, reset, resize and exact replay"
    block lensHistory:
      # A changing pupil footprint invalidates history even with unchanged
      # camera transform, object IDs, normals, albedo and axial depth.
      let r=openRenderer(RenderDevice.gpuPipeline,model)
      defer:r.close()
      var focus=1'f32
      proc chart(t:Tick):Exposure =
        result=composeShot(t,worldPoint(0,0,2),worldPoint(0,0,0))
        result.light=meshLights(0)
        result.light.stratifyLens=true
        result.light.aperture=0.06
        result.light.focus=focus
        for k in -6..6:
          let level=if k mod 2==0:1.25'f32 else:0.15'f32
          let paint=enamel(vec3(0,0,0),glow=vec3(level,level,level))
          result.art.put(root(),"panel" & $(k+6),quad,paint,
                         moveBy(0.18*k.float32,0,0)*stretch(0.09,1,1))
      for scale in [1,2]:
        let base=take(95,4,2,height=71)
        let sensor=(if scale==1:base else:base.cinematic).usingRenderer(r)
        let sequence=stabilizer()
        focus=1
        let soft=chart.expose(0,sensor,true,history=sequence).image
        discard chart.expose(1,sensor,true,history=sequence)
        focus=2
        let sharp=chart.expose(2,sensor,true,history=sequence).image
        doAssert r.lastTiming.historyReused
        let fresh=chart.expose(2,sensor,true,history=stabilizer()).image
        doAssert sharp.rgba==fresh.rgba
        doAssert sharp.depthM==soft.depthM and sharp.labels==soft.labels
        let centre=35*95+47
        doAssert sharp.rgba[centre][0]>1.15
        var difference=0.0
        for i,p in sharp.rgba:
          difference+=abs(p[0]-soft.rgba[i][0])
        doAssert difference>0.04*sharp.rgba.len.float
      echo "PASS native and 2x lens history, sharp rack focus and stable centre guides"
    block pipelineParity:
      # Include a hot highlight for the three bloom bands and partial edge
      # tiles. Use the same resident tracer with host finishing as the oracle.
      proc bright(t:Tick):Exposure =
        result=composeShot(t,worldPoint(0,0,3),worldPoint(0,0,0))
        result.light=meshLights(0)
        result.light.bloom=0.12
        result.light.halation=0.2
        result.light.grain=0.02
        result.light.film=FilmEmulsion((int64(t) div 2000) mod 3)
        result.art.put(root(),"lamp",quad,enamel(vec3(1,1,1),0,0.5,glow=vec3(3,1.2,0.4)),
          moveBy(float32(int64(t) mod 17000)*0.00001,0,0))
      let path=createTempDir("finish-","-test")
      defer:removeDir(path)
      var expected:seq[Image]
      let frames=[0,1,2,3,5,6,7,8]
      for mode in [RenderDevice.gpuResident,RenderDevice.gpuPipeline]:
        let r=openRenderer(mode,model)
        defer:r.close()
        var sensor=take(65,2,2,height=51).usingRenderer(r,hip=mode==RenderDevice.gpuResident)
        let history=stabilizer()
        doAssert sensor.usesHip
        for j,n in frames:
          if n==6:history.reset()
          if n==7:sensor.width=79
          let file=path/($mode & $n & ".lin")
          let img=bright.expose(n,sensor,linearPath=file,history=history,
                                cutTick=Tick(if n<2:0 else:4000)).image
          let linear=readLinear(file)
          if mode==RenderDevice.gpuResident:
            expected.add img
            expected.add linear
          else:
            doAssert r.lastTiming.historyReused==(n in [1,3,8])
            doAssert img.labels==expected[2*j].labels
            doAssert img.depthM==expected[2*j].depthM
            var peak,mean:array[2,float64]
            for k,p in img.rgba:
              doAssert p[3]==1
              for c in 0..2:
                for channel,d in [abs(linear.rgba[k][c]-expected[2*j+1].rgba[k][c]),abs(p[c]-expected[2*j].rgba[k][c])]:
                  doAssert isFinite(d)
                  peak[channel]=max(peak[channel],d)
                  mean[channel]+=d.float64/(3*img.rgba.len).float64
            # HDR variance clipping has small rounding differences near
            # flat highlights. Also bound the mean to catch systematic bias.
            doAssert peak[0]<0.0015 and mean[0]<0.000025
            doAssert peak[1]<0.0002 and mean[1]<0.00001
        if mode==RenderDevice.gpuPipeline:
          let raw=bright.expose(9,sensor,true,history=history).image
          doAssert raw.rgba[raw.rgba.len div 2][0]>1
          let preset=sensor.finalRender.nativeDelivery()
          const traceName=when defined(sculptCompactRays):"gpuPipeline/wavefront-v2"
                          elif defined(sculptWavefront):"gpuPipeline/wavefront-v1"
                          elif defined(sculptGpuDeform):"gpuPipeline/ray-query-v3"
                          elif gpuRayQueries:"gpuPipeline/ray-query-v2"
                          else:"gpuPipeline/transport-v5"
          doAssert traceName in preset.settings.traceIdentity
          doAssert preset.settings.overlapsFrames
          doAssert not preset.withTracer("",nil).settings.overlapsFrames
          discard bright.renderFinal(path/"edit",0,1,preset)
          doAssert traceName in readFile(path/"edit"/"final.json")
      echo "PASS shared HIP images, linear export, film parity, cut, gap, reset, resize and native preset"
      block shutterOnCard:
        # Several slices and an overlay, added up on the card, against the same
        # tracer with the sum, history and film on the host.
        const spans=[1,2,3,5]
        let glow:LinearOverlay=proc(image:var Image,frame:int,open,close:Tick) =
          doAssert int64(close)-int64(open)==2000*144 div 360
          doAssert image.depthM.len==image.rgba.len and image.labels.len==image.rgba.len
          for i in 0..<image.width.int:
            if image.depthM[20*image.width+i]>0:image.rgba[20*image.width+i][1]+=2
        for sides in [1,2]:
          var truth:seq[Image]
          for mode in [RenderDevice.gpuResident,RenderDevice.gpuPipeline]:
            let r=openRenderer(mode,model)
            defer:r.close()
            let history=stabilizer()
            for n in 0..<2*spans.len:
              var base=take(67,2,2,slices=spans[n mod spans.len],height=53)
              if sides==2:base=base.cinematic
              var sensor=base.usingRenderer(r,hip=true)
              if n>=2:sensor=sensor.overlaid(glow)
              let file=path/("slices-" & $mode & $sides & $n & ".lin")
              let img=bright.expose(n+1,sensor,linearPath=file,history=history).image
              let linear=readLinear(file)
              if mode==RenderDevice.gpuResident:
                truth.add img
                truth.add linear
              else:
                doAssert r.lastTiming.historyReused==(n>0)
                doAssert img.labels==truth[2*n].labels and img.depthM==truth[2*n].depthM
                for i,p in img.rgba:
                  for k in 0..2:
                    doAssert abs(p[k]-truth[2*n].rgba[i][k])<0.0004
                    doAssert abs(linear.rgba[i][k]-truth[2*n+1].rgba[i][k])<0.0015*max(1'f32,truth[2*n+1].rgba[i][k])
      block shutterDelivery:
        # Composing the next slice during a trace must not change a byte.
        let r=openRenderer(RenderDevice.gpuPipeline,model)
        defer:r.close()
        var asked:array[2,seq[int64]]
        for k in 0..1:
          let spy:Composition=proc(t:Tick):Exposure =
            asked[k].add int64(t)
            bright(t)
          let probe:MotionProbe=proc(t:Tick):tuple[camera:Camera,marks:seq[Point[World]]] =
            # Faster every other frame, so the slice count keeps changing.
            let n=(int64(t)+1000) div 2000
            (bright(t).art.camera,@[worldPoint(float32(int64(t) mod 2000)*(if n mod 2==0:3e-4'f32 else:1e-6'f32),0,0)])
          let settings=take(40,4,2,slices=2,height=30).usingRenderer(r)
          var preset=settings.finalRender.nativeDelivery(4).followMotion(probe).withOverlay("line",
            proc(image:var Image,frame:int,open,close:Tick) =
              for i in 0..<image.width.int:image.rgba[i][0]+=1)
          if k==1:
            let id=preset.settings.traceIdentity
            preset=preset.withPipeline(id,proc(scene:Exposure,w,h,samples:int,request:DeviceFrame):Image =
              var pt{.global.}:GpuPathTracer
              if not pt.initialized:pt=openDiscreteGpu(model)
              var quiet=request
              var pass=pt.renderGpu(scene.art,w,h,scene.light,spp=samples,resident=true,
                frameSeed=quiet.salt,matchLightSampling=true,output=addr quiet)
              if quiet.slice==quiet.slices-1 and quiet.frame==5:pt.destroy()
              move(pass.image),overlap=false)
          discard spy.renderFinal(path/("run" & $k),0,6,preset)
        for f in 0..5:
          doAssert readFile(path/"run0"/("000" & $f & ".ppm"))==readFile(path/"run1"/("000" & $f & ".ppm"))
        doAssert asked[0]==asked[1] and asked[0].len>18
      echo "PASS shutter slices and overlay on the card, one and two sensor scales, and overlapped delivery"
      # Independent oracle: resident GL tracer + HIP, then CPU history and
      # resolve2x. Odd delivery sizes exercise partial tiles and glow bands.
      expected.setLen(0)
      for mode in [RenderDevice.gpuResident,RenderDevice.gpuPipeline]:
        let r=openRenderer(mode,model)
        defer:r.close()
        let sensor=take(85,4,2,height=59).cinematic.usingRenderer(r,hip=true)
        let history=stabilizer()
        for n in 0..2:
          let file=path/("double-" & $mode & $n & ".lin")
          let img=bright.expose(n,sensor,linearPath=file,history=history).image
          let linear=readLinear(file)
          doAssert img.width==85 and img.height==59 and linear.rgba.len==85*59
          if mode==RenderDevice.gpuResident:
            expected.add img
            expected.add linear
          else:
            doAssert r.lastTiming.historyReused==(n>0)
            doAssert img.labels==expected[2*n].labels
            doAssert img.depthM==expected[2*n].depthM
            for i,px in img.rgba:
              for k in 0..2:
                doAssert abs(px[k]-expected[2*n].rgba[i][k])<0.0002
                doAssert abs(linear.rgba[i][k]-expected[2*n+1].rgba[i][k])<0.0015
        let raw=bright.expose(3,sensor,true,history=history).image
        doAssert raw.rgba.len==85*59 and raw.rgba[raw.rgba.len div 2][0]>1
      block packedDelivery:
        let r=openRenderer(RenderDevice.gpuPipeline,model)
        defer:r.close()
        for scale in 1..2:
          for width in 32..35: # All possible tails of a four-pixel block.
            var settings=take(width,2,2,height=25)
            if scale==2:settings=settings.cinematic
            let sensor=settings.usingRenderer(r)
            let reference=stabilizer()
            for n in 0..2:
              let frame=bright.expose(n,sensor,history=reference)
              doAssert r.lastTiming.imageReadbackBytes==width*25*24
              frame.writeFrame(path/("original" & $n))
            let delivery=stabilizer()
            for n in 0..2:
              let frame=bright.expose(n,sensor,history=delivery,displayOnly=true)
              doAssert r.lastTiming.imageReadbackBytes==width*25*3
              doAssert frame.image.rgba.len==0 and frame.image.labels.len==0 and frame.image.depthM.len==0
              doAssert r.lastTiming.historyReused==(n>0)
              frame.writeFrame(path/"packed")
              doAssert readFile(path/"packed.ppm")==readFile(path/("original" & $n & ".ppm"))
              var refused=false
              try:frame.writeFrame(path/"invalid",passes=true)
              except ValueError:refused=true
              doAssert refused and not fileExists(path/"invalid.ppm")
            let linear=bright.expose(3,sensor,linearOutput=true,history=delivery,displayOnly=true)
            doAssert linear.image.rgba.len==width*25 and linear.image.labels.len==width*25
            let both=bright.expose(4,sensor,history=delivery,linearPath=path/"both.lin",displayOnly=true)
            doAssert both.image.depthM.len==width*25 and readLinear(path/"both.lin").rgba.len==width*25
            doAssert r.lastTiming.imageReadbackBytes==width*25*40
        echo "PASS packed RGB8 equals float export across films, history, native and 2x pixel tails"
      let film=edit(bright)
      let preset=take(27,4,2,height=19).finalRender
      discard film.renderGpuFinal(path/"hero",0,1,model,preset,hero=true)
      let spec=readFile(path/"hero"/"final.json")
      doAssert "gpu-cinematic-2x" in spec and "OIDN-HIP" in spec
      doAssert "\"sensorWidth\":108" in spec and "\"samplesPerOutputPixel\":16" in spec
      discard film.renderGpuFinal(path/"adaptive",0,1,model,preset,adaptive=true)
      let adaptiveSpec=readFile(path/"adaptive"/"final.json")
      doAssert "adaptive-detail-v1" in adaptiveSpec and "maxSamplesPerOutputPixel" in adaptiveSpec
      doAssert "samplesPerOutputPixel" notin adaptiveSpec
      discard film.renderGpuFinal(path/"temporal",0,1,model,preset,uncertainty=true)
      doAssert "temporal-uncertainty-v1" in readFile(path/"temporal"/"final.json")
      when gpuRayQueries:
        let ordinary=path/"default"
        doAssert film.renderGpuFinal(ordinary,0,1,model,preset)==1
        let manifest=readFile(ordinary/"final.json")
        doAssert manifest==readFile(path/"temporal"/"final.json")
        doAssert readFile(ordinary/"0000.ppm")==readFile(path/"temporal"/"0000.ppm")
        when not (defined(sculptWavefront) or defined(sculptGpuDeform)):
          doAssert "gpuPipeline/ray-query-v2/" in manifest
        doAssert film.renderGpuFinal(ordinary,0,1,model,preset,resume=true,uncertainty=true)==0
        discard film.renderGpuFinal(path/"nativeDefault",0,1,model,preset.nativeDelivery(4))
        let native=readFile(path/"nativeDefault"/"final.json")
        doAssert "gpu-native" in native and "gpuPipeline/" in native
        echo "PASS default GPU delivery, temporal parity, explicit resume and native preset"
      var refusedTemporal=false
      try:discard film.renderGpuFinal(path/"temporal",0,1,model,preset,adaptive=true,resume=true)
      except ValueError:refusedTemporal=true
      doAssert refusedTemporal
      var refusedAdaptive=false
      try:discard film.renderGpuFinal(path/"adaptive",0,1,model,preset,hero=true,resume=true)
      except ValueError:refusedAdaptive=true
      doAssert refusedAdaptive
      var refused=false
      try:discard film.renderGpuFinal(path/"hero",0,1,model,preset,resume=true,pipeline=true)
      except ValueError:refused=true
      doAssert refused
      echo "PASS GPU 2x sensor, depth and ID coverage, linear resolve, history and resume isolation"
      block overlap:
        var visits:seq[int]
        var failAt = -1
        proc pose(t:Tick):Exposure =
          let n=int(int64(t) div 2000)
          visits.add n
          if n==failAt:raise newException(ValueError,"pose interrupted")
          result=bright(t)
          # Pieces come and go, so the geometry read ahead is not just the last one moved.
          for k in 0..<n mod 4:
            result.art.put(root(),"extra" & $k,quad,(if k==1:light.coated(shader=pattern) else:light),moveBy(0.3*k.float32-0.4,0.05*n.float32,0.2)*stretch(0.1,0.1,1))
        let movie=edit(pose,Beat(name:"turn",tick:Tick(5100)).cut(pose))
        let serial=path/"serial"
        let piped=path/"overlap"
        proc frame(dir:string,n:int):string=dir/(align($n,4,'0') & ".ppm")
        doAssert movie.renderGpuFinal(serial,0,7,model,preset,pipeline=true,overlap=false)==7
        visits.setLen(0)
        failAt=2
        var interrupted=false
        try:discard movie.renderGpuFinal(piped,0,7,model,preset,pipeline=true)
        except ValueError as err:interrupted=err.msg=="pose interrupted"
        doAssert interrupted and visits == @[0,1,2]
        doAssert fileExists(frame(piped,1)) and not fileExists(frame(piped,2))
        visits.setLen(0)
        failAt = -1
        doAssert movie.renderGpuFinal(piped,0,7,model,preset,pipeline=true,resume=true)==5
        doAssert visits == @[0,1,2,3,4,5,6]
        visits.setLen(0)
        for n in [4,6]:writeFile(frame(piped,n),"partial")
        doAssert movie.renderGpuFinal(piped,0,7,model,preset,pipeline=true,resume=true)==2
        doAssert visits == @[3,4,5,6]
        for n in 0..6:doAssert readFile(frame(piped,n))==readFile(frame(serial,n))
        doAssert movie.renderGpuFinal(piped,0,7,model,preset,pipeline=true,resume=true)==0
        echo "PASS overlap, exact serial pixels, next pose failure, cut and sparse resume"
    block persistentGeometry:
      let r=openRenderer(RenderDevice.gpuPipeline,model)
      defer:r.close()
      let sensor=take(49,2,2,height=43).usingRenderer(r)
      var panel=patch(2,2,proc(u,v:float32):Point[Local]=localPoint(2*u-1,2*v-1,0))
      var shift=0'f32
      var tint=light
      proc setShot(t:Tick):Exposure =
        result=composeShot(t,worldPoint(0,0,2),worldPoint(0,0,0))
        result.light=meshLights(0)
        result.art.put(root(),"wall",quad,light,moveBy(0,0,-1))
        result.art.put(root(),"panel",panel,tint,moveBy(0,0,shift))
      let a=setShot.expose(0,sensor,true).image
      doAssert r.lastTiming.updatedPrimitives==10 and r.lastTiming.geometryUploadBytes==13*24
      # Equal data in a new allocation, then motion of only the second piece.
      panel=patch(2,2,proc(u,v:float32):Point[Local]=localPoint(2*u-1,2*v-1,0))
      discard setShot.expose(1,sensor,true)
      doAssert r.lastTiming.geometryUploadBytes==0 and r.lastTiming.gpuRefitMs==0
      shift=0.2
      let b=setShot.expose(2,sensor,true).image
      doAssert r.lastTiming.updatedPrimitives==8 and r.lastTiming.geometryUploadBytes==0
      # Sample the interior of a panel triangle, away from shared vertices.
      let centre=43*49 div 2+4+49*2
      doAssert a.labels[centre]==2 and b.labels[centre]==2
      doAssert abs(a.depthM[centre]-b.depthM[centre]-shift)<0.00001
      for v in panel.vertices.mitems:v=localPoint(v.x,v.y,0.15)
      let c=setShot.expose(3,sensor,true).image
      doAssert r.lastTiming.updatedPrimitives==8 and r.lastTiming.geometryUploadBytes==9*12
      doAssert abs(b.depthM[centre]-c.depthM[centre]-0.15)<0.00001
      tint=enamel(vec3(0,0,0),glow=vec3(0.01,0.1,0.95))
      let d=setShot.expose(4,sensor,true).image
      doAssert r.lastTiming.updatedPrimitives==0 and d.rgba[centre]!=c.rgba[centre]
      # Growth, same-size UV patch and shrink of the paired attribute buffer.
      tint=light.withSurface(uvMark)
      discard setShot.expose(5,sensor,true)
      doAssert r.lastTiming.updatedPrimitives==8 and r.lastTiming.geometryUploadBytes==9*4
      panel.uv[4][0]+=0.2
      let live=setShot.expose(6,sensor,true).image
      doAssert r.lastTiming.updatedPrimitives==8 and r.lastTiming.geometryUploadBytes==9*4
      let fresh=openRenderer(RenderDevice.gpuPipeline,model)
      defer:fresh.close()
      let oracle=setShot.expose(6,take(49,2,2,height=43).usingRenderer(fresh),true).image
      doAssert live.labels==oracle.labels and live.depthM==oracle.depthM and live.rgba==oracle.rgba
      tint=light
      discard setShot.expose(7,sensor,true)
      doAssert r.lastTiming.updatedPrimitives==8 and r.lastTiming.geometryUploadBytes==0
      echo "PASS retained geometry, rigid transform, in-place deformation and live materials"
    block fixedSurface:
      let r=openRenderer(RenderDevice.gpuPipeline,model)
      defer:r.close()
      let sensor=take(48,2,2,height=48).usingRenderer(r)
      let panel=patch(2,2,proc(u,v:float32):Point[Local]=localPoint(2*u-1,2*v-1,0))
      var side=1'f32
      var shift=0'f32
      var tint=painted()
      proc cabinet(t:Tick):Exposure =
        result=composeShot(t,worldPoint(0,0,2*side),worldPoint(0,0,0))
        result.light=meshLights(0)
        result.light.sun=sunlight(worldDirection(0,0,side),vec3(1,1,1),degrees(0.5))
        result.art.put(root(),"door",panel,tint,moveBy(shift,0,0))
        result.art.put(root(),"wall",quad,painted(),moveBy(4,0,0))
      let front=cabinet.expose(0,sensor,true).image
      doAssert r.lastTiming.bakedSamples==26
      side= -1
      let back=cabinet.expose(1,sensor,true).image
      doAssert r.lastTiming.updatedPrimitives==0 and r.lastTiming.facingPrimitives==10
      doAssert r.lastTiming.geometryUploadBytes==0
      doAssert r.lastTiming.stationaryVertices==13 and r.lastTiming.callbackVertices==0
      doAssert front.rgba[1176][0]>back.rgba[1176][0]+0.05
      panel.uv[4][0]+=0.3
      let changed=cabinet.expose(2,sensor,true).image
      doAssert abs(changed.rgba[1176][1]-back.rgba[1176][1])>0.01
      doAssert r.lastTiming.stationaryVertices==4 and r.lastTiming.callbackVertices==9
      panel.uv[4][0]=0.5
      shift=0.1
      discard cabinet.expose(3,sensor,true)
      doAssert r.lastTiming.stationaryVertices==4
      shift=0
      tint=painted().coated(shader=pattern)
      discard cabinet.expose(4,sensor,true)
      doAssert r.lastTiming.stationaryVertices==4
      tint=painted()
      discard cabinet.expose(5,sensor,true)
      doAssert r.lastTiming.stationaryVertices==13
      echo "PASS stationary two-sided shading, in-place mutation, transform and shader changes"
    block lifetime:
      var pt=openDiscreteGpu(model)
      try:
        let stream=stabilizer()
        for n,size in [64,64,72,64]:
          var request=DeviceFrame(frame:n,history:stream)
          let frame=pt.renderGpu(clean.art,size,size,clean.light,spp=1,
                                 resident=true,output=addr request)
          doAssert frame.timing.historyReused==(n==1)
          doAssert frame.guides.normal.len==0 and frame.guides.albedo.len==0
      finally:pt.destroy()
      doAssert pt.ledger.liveResources==0
      echo "PASS shared buffer, context and program lifetime"
else:
  var unavailable=false
  try:discard openRenderer(RenderDevice.gpu)
  except IOError as e:unavailable="CAP001" in e.msg
  doAssert unavailable
  var missing=false
  try:discard hipDenoise("nonexistent test device")
  except IOError:missing=true
  doAssert missing
  echo "PASS explicit unavailability, no silent CPU substitution"
