## Select the linear ray tracer once per take. Reuse the EGL session for
## consecutive frames. A requested GPU must never quietly run on llvmpipe.
when defined(sculptProduction):
  {.error:"Hardware preview requires a development build".}
import std/strutils
import ./[finalrender,gpu_trace]
when defined(sculptDevelopment) and defined(animWithGl):
  from ./denoise import hipDenoise

type
  RenderDevice* {.pure.} = enum cpu, gpu, gpuPreview, gpuResident, gpuPipeline
  Renderer* = ref object
    mode:RenderDevice
    pt:GpuPathTracer
    closed:bool
    limitations:string
    timing:GpuPtTiming

func deviceName*(r:Renderer):string =
  if r.mode==RenderDevice.cpu:"CPU / Embree" else:r.pt.device.renderer
func lastTiming*(r:Renderer):GpuPtTiming = r.timing
func approximations*(r:Renderer):string = r.limitations

proc openRenderer*(device:RenderDevice,index= -1):Renderer =
  if index notin -1..15 or (device==RenderDevice.cpu and index != -1):
    raise newException(ValueError,"Expected an EGL device index for GPU only")
  when not (defined(sculptDevelopment) and defined(animWithGl)):
    if device!=RenderDevice.cpu:
      raise newException(IOError,"CAP001: GPU capture needs -d:sculptDevelopment -d:animWithGl")
  result=Renderer(mode:device)
  if device==RenderDevice.cpu:return
  var init=initGpuPathTracer(forceDeviceIdx=index.int32)
  if not init.ok:raise newException(IOError,init.err)
  let d=init.pt.device
  if d.isSoftware or not d.isDiscrete or (index>=0 and (d.deviceIndex!=index or d.platform!="egl-device-hw")):
    init.pt.destroy()
    raise newException(IOError,"Requested discrete GPU unavailable, got " & d.renderer)
  result.pt=move(init.pt)

proc openRenderer*(device:RenderDevice,model:string):Renderer =
  ## Prefer a model name for saved takes. EGL indices may change across boots.
  when defined(sculptDevelopment) and defined(animWithGl):
    if device==RenderDevice.cpu:raise newException(ValueError,"CPU takes do not select a GPU")
    result=Renderer(mode:device,pt:openDiscreteGpu(model))
  else:
    raise newException(IOError,"CAP001: GPU capture needs -d:sculptDevelopment -d:animWithGl")

proc close*(r:Renderer) =
  if r!=nil and not r.closed:
    r.pt.destroy()
    r.closed=true

func gpuLimitations*(art:Sculpture,light:Studio):string =
  ## Report known differences before spending time on a BVH or a frame.
  var reasons:seq[string]
  var baked,curves,film:bool
  for p in art.pieces:
    let m=p.finish
    baked=baked or (m.shader!=nil and m.program.glsl==nil) or m.pigment!=nil or m.dermis!=nil
    curves=curves or p.mesh.curveSegments.len!=0
    film=film or m.filmThicknessNm>0 or m.emitterKelvin>0
  if baked:reasons.add "centre-sampled callbacks with secondary vertex baking"
  if curves:reasons.add "fiber shading"
  if film or light.spectral:reasons.add "spectral effects"
  if not light.useMeshLights:reasons.add "studio lighting"
  if light.environment!=nil:reasons.add "sampled environment"
  if light.backplate!=nil:reasons.add "camera plate"
  if light.volumes.len>0 or
     (not gpuAir and (light.air.bounded or light.air.lit or light.extinction!=default(Vec3) or light.openAir.hazy)):
    reasons.add "atmosphere"
  if light.filterRay!=nil or light.opticalLens.surfaces.len>0:
    reasons.add "lens sampling"
  if light.detailDiscs.len>0:reasons.add "subject sampling"
  if light.causticCasters.len>0:reasons.add "caustics"
  reasons.join(", ")

proc report(r:Renderer,scene:Exposure) =
  let resident=r.mode in {RenderDevice.gpuResident,RenderDevice.gpuPipeline}
  var issues=scene.art.gpuLimitations(scene.light)
  if resident:
    issues=issues.replace("centre-sampled callbacks with secondary vertex baking",
                          "rest skin, vertex callbacks and unshadowed incident light probes")
  if issues.len>0:
    if r.mode==RenderDevice.gpu:
      raise newException(ValueError,"Use CPU for fidelity or explicit gpuPreview for " & issues)
    if issues!=r.limitations:stderr.writeLine("GPU preview approximations: " & issues)
  r.limitations=issues

proc capture(r:Renderer,workers:int):LinearTracer =
  if r==nil or r.closed:raise newException(ValueError,"Renderer is closed")
  if r.mode==RenderDevice.cpu:return nil
  result=proc(scene:Exposure,width,height,samples:int,
              salt:uint32,guides:ptr Guides):Image =
    if r.closed:raise newException(ValueError,"Renderer is closed")
    r.report(scene)
    let resident=r.mode==RenderDevice.gpuResident
    let preview=r.mode==RenderDevice.gpuPreview
    var pass=r.pt.renderGpu(scene.art,width,height,scene.light,spp=samples,frameSeed=salt,
                            resident=resident,bakeMaterials=preview,matchLightSampling=true,primaryWorkers=(if preview:workers else:0))
    r.timing=pass.timing
    if guides!=nil:guides[]=move(pass.guides)
    result=move(pass.image)

proc usingRenderer*[T:Take|FinalRender](settings:T,r:Renderer,hip=false):T =
  ## Bind once outside the frame loop. HIP follows this tracer through
  ## cinematic and native presets. Switching back restores the sensor filter.
  let workers=when T is Take:settings.workers else:settings.settings.workers
  when defined(sculptDevelopment) and defined(animWithGl):
    if r!=nil and r.mode==RenderDevice.gpuPipeline:
      if r.closed:raise newException(ValueError,"Renderer is closed")
      let process:DeviceCapture=proc(scene:Exposure,w,h,samples:int,request:DeviceFrame):Image =
        if r.closed:raise newException(ValueError,"Renderer is closed")
        r.report(scene)
        var pass=r.pt.renderGpu(scene.art,w,h,scene.light,spp=samples,resident=true,
          frameSeed=request.salt,matchLightSampling=true,output=unsafeAddr request)
        r.timing=pass.timing
        result=move(pass.image)
      return settings.withPipeline(gpuTransportId("gpuPipeline",r.deviceName),process,overlap=true)
  let trace=r.capture(workers)
  let id=if trace==nil:"" else:gpuTransportId($r.mode,r.deviceName)
  var filter:LinearFinish
  if hip:
    if trace==nil:raise newException(ValueError,"HIP requires a GPU renderer")
    when defined(sculptDevelopment) and defined(animWithGl):
      filter=hipDenoise(r.deviceName.split(" (",1)[0])
  settings.withTracer(id,trace,filter)
