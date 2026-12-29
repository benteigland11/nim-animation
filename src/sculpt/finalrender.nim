## Final delivery from an edit or a single composition. Opt in explicitly
## so preview builds do not acquire an Open Image Denoise dependency.
import std/[os,strutils,times,monotimes,json]
import ./effects, ./denoise, ./casting
when defined(sculptGpuDeform):import ./strand_pose
import ../clock/api as clock
export effects

when defined(sculptProduction) and defined(sculptDevelopment):
  {.error: "Choose either a production or a development build".}

type RenderChannel* {.pure.} = enum production, development

type FinalRender* = object
  capture:Take
  levels:int
  nativeSensor:bool
  when defined(sculptDevelopment) and defined(animWithGl):
    device:string
    adaptive,uncertainty:bool

func finalRender*(preview:Take):FinalRender =
  ## Double the delivery width and height, then sample a 2x linear sensor.
  ## Keep the shot's aspect, shutter, clock and any higher sample budget.
  let base=preview.checkedTake
  result.capture=take(base.width*2,max(4,base.samples),base.workers,base.slices,
                      base.height*2,base.fps,base.shutter).cinematic
  when not defined(sculptProduction):
    result.capture=result.capture.inheritTracer(base)
  result.levels=2

func finalRender*(workers=12,samples=4):FinalRender =
  ## The studio's 2.4:1 delivery, 2304 x 960 at 24 fps.
  take(1152,samples,workers,height=480).finalRender

func settings*(preset:FinalRender):Take =
  if preset.levels!=2:raise newException(ValueError,"Expected finalRender()")
  preset.capture

func renderChannel*(preset:FinalRender):RenderChannel =
  ## Development builds remain identifiable even at full sample counts.
  discard preset.settings
  if defined(sculptDevelopment) or preset.nativeSensor or preset.capture.traceIdentity.len>0:RenderChannel.development
  else:RenderChannel.production

when not defined(sculptProduction):
  func withTracer*(preset:FinalRender,id:string,tracer:LinearTracer,hip:LinearFinish=nil):FinalRender =
    result=preset
    result.capture=preset.settings.withTracer(id,tracer,hip)

  func withPipeline*(preset:FinalRender,id:string,capture:DeviceCapture,overlap=false):FinalRender =
    ## Opt in only for a synchronous capture that calls request.duringTrace
    ## after it has consumed the scene. Never retain or run it on another thread.
    result=preset
    result.capture=preset.settings.withPipeline(id,capture,overlap)

func nativeDelivery*(preset:FinalRender,samples=1):FinalRender =
  ## Keep the delivery dimensions, cast and history. Trace directly at the
  ## output size and denoise there. A single ray needs samplePupilOnce for DOF.
  var cfg=preset.settings
  cfg.samples=samples
  result=preset
  result.nativeSensor=true
  result.capture=cfg.nativeFiltered(denoise.denoise)

func gpuDeliveryPreset*(preview=false):FinalRender =
  ## Select once, before binding the cast. Frame range and camera selection
  ## never change the quality. Leave sampling policy to renderGpuFinal.
  if preview:take(480,4,12,height=200).finalRender.nativeDelivery(4)
  else:finalRender()

proc prepareCast*[I](preset:FinalRender,actors:array[I,CastFace]):array[I,CastFace] =
  ## Once per production, before a shot closes over its cast.
  discard preset.settings
  for i,actor in actors:result[i]=actor.withFaceDetail(preset.levels)

proc frameTick(frame:int,cfg:Take):Tick =
  let report=clock.tickAt(frame,cfg.fps)
  if report.issues.len>0:raise newException(ValueError,report.issues[0].message)
  report.value

proc complete(path:string,cfg:Take):bool =
  if not fileExists(path):return false
  let header="P6\n" & $cfg.width & " " & $cfg.height & "\n255\n"
  if getFileSize(path)!=header.len+cfg.width*cfg.height*3:return false
  let f=open(path,fmRead)
  defer:f.close()
  var actual=newString(header.len)
  f.readBuffer(addr actual[0],actual.len)==actual.len and actual==header

when defined(sculptDevelopment) and defined(animWithGl):
  proc renderOverlapped(movie:Edit,cfg:Take,history:Stabilizer,lo:int,
                        missing:openArray[int],dir:string) =
    # The caller already partitioned by cut. One pending image, one prepared
    # pose. All Nim references, shot callbacks and the GL context stay local.
    if cfg.slices!=1:raise newException(ValueError,"Overlap needs one shutter sample")
    let cue=movie.cameraAt(frameTick(lo,cfg))
    let compose=movie.compositionAt(frameTick(lo,cfg))
    let finalFrame=missing[^1]
    var nextFrame=lo
    var ready=false
    var staged:Exposure
    var failed:ref CatchableError
    var previous:RenderedFrame
    var unpublished = -1
    proc publish() =
      if unpublished<0:return
      let index=unpublished
      unpublished = -1
      previous.writeFrame(dir/align($index,4,'0'))
      previous=default(RenderedFrame)
    proc acquire(t:Tick):Exposure =
      if not ready:return compose(t)
      ready=false
      result=move(staged)
    proc advance() =
      publish()
      if nextFrame<=finalFrame:
        try:
          # The sole shutter midpoint is the nominal tick, even at fractional fps.
          staged=compose(frameTick(nextFrame,cfg))
          ready=true
        except CatchableError as err:
          # Commit the valid current frame before reporting a future failure.
          failed=err
    var cursor=0
    try:
      for f in lo..finalFrame:
        let start=getMonoTime()
        nextFrame=f+1
        var picture=acquire.expose(f,cfg,history=history,cutTick=cue.tick,duringTrace=advance,displayOnly=true)
        publish() # Also supports a capture that falls back to synchronous execution.
        if f==missing[cursor]:
          previous=move(picture)
          unpublished=f
          inc cursor
          if f==finalFrame:publish()
          echo f," ",cue.name," ",(getMonoTime()-start).inMilliseconds," ms"
        if failed!=nil:raise failed
    finally:publish()

proc renderFinal*(movie:Edit,dir:string,first,past:int,preset=finalRender(),
                  resume=false):int {.discardable.} =
  ## Emit [first,past) in display order. Only resume an unchanged frozen
  ## production. Regenerate history from the cut, never from display pixels.
  let cfg=preset.settings
  if first<0 or first>=past:raise newException(ValueError,"Expected a nonempty frame range")
  discard frameTick(past-1,cfg)
  createDir(dir)
  # Worker count has no effect on sample positions. It can change on resume.
  let channel=preset.renderChannel
  when defined(sculptProduction):
    if channel!=RenderChannel.production:
      raise newException(ValueError,"Development preset in a production render")
  let spec = %*{"version":2,"channel": $channel,
    "sensor": (if preset.nativeSensor:"native" else:"cinematic-2x"),
    "denoise":"OIDN","history":"cut-aware","width":cfg.width,"height":cfg.height,
    "samples":cfg.samples,"slices":cfg.slices,"shutter":cfg.shutter.toFloat32,
    "fps":[cfg.fps.num,cfg.fps.den],"levels":preset.levels}
  if cfg.traceIdentity.len>0:spec["tracer"] = %cfg.traceIdentity
  if preset.nativeSensor:spec["nativeSensor"] = %true
  when defined(sculptDevelopment) and defined(animWithGl):
    if cfg.usesHip:spec["denoise"] = %"OIDN-HIP"
    if preset.device.len>0:
      if cfg.traceIdentity.len==0:raise newException(ValueError,"Missing GPU capture")
      spec["renderer"] = %preset.device
      spec["sensor"] = %(if preset.nativeSensor:"gpu-native" else:"gpu-cinematic-2x")
      if not preset.nativeSensor:
        spec["sensorWidth"] = %(cfg.width*2)
        spec["sensorHeight"] = %(cfg.height*2)
        if preset.adaptive:
          spec["sampling"] = %(if preset.uncertainty:"temporal-uncertainty-v1" else:"adaptive-detail-v1")
          spec["maxSamplesPerOutputPixel"] = %(cfg.samples*4)
        else:
          spec["samplesPerOutputPixel"] = %(cfg.samples*4)
  let manifest=dir/"final.json"
  if fileExists(manifest):
    if parseFile(manifest)!=spec:
      raise newException(ValueError,"Render channel, version or settings changed. Choose a fresh output directory")
  else:
    for path in walkFiles(dir/"*.ppm"):
      raise newException(ValueError,"Unmarked frames in final output directory: " & path)
    writeFile(manifest & ".tmp",$spec)
    moveFile(manifest & ".tmp",manifest)
  echo "Sculpt ",channel," · ",spec["sensor"].getStr," · ",cfg.width,"x",cfg.height,
    " · ",cfg.samples," spp · ",manifest
  proc stem(f:int):string=dir/align($f,4,'0')
  var pending:seq[int]
  for f in first..<past:
    let path=stem(f) & ".ppm"
    if not resume and fileExists(path):
      raise newException(ValueError,"Frame exists. Use a new directory or resume the same take")
    if not complete(path,cfg):pending.add f
  let history=stabilizer()
  var next=0
  while next<pending.len:
    let firstMissing=pending[next]
    let cut=movie.cameraAt(frameTick(firstMissing,cfg)).tick
    var last=next
    while last+1<pending.len and int64(movie.cameraAt(frameTick(pending[last+1],cfg)).tick)==int64(cut):
      inc last
    # The cue may fall between frames, including at fractional rates.
    var lo=0
    var hi=firstMissing
    while lo<hi:
      let mid=lo+(hi-lo) div 2
      if int64(frameTick(mid,cfg))<int64(cut):lo=mid+1
      else:hi=mid
    history.reset()
    if lo<firstMissing:echo "Replaying frames ",lo," to ",firstMissing-1," for history"
    when defined(sculptDevelopment) and defined(animWithGl):
      if cfg.overlapsFrames and lo<pending[last]:
        movie.renderOverlapped(cfg,history,lo,pending.toOpenArray(next,last),dir)
        next=last+1
        continue
    for f in lo..pending[last]:
      let start=getMonoTime()
      let picture=movie.expose(f,cfg,history=history,displayOnly=true)
      if f==pending[next]:
        picture.writeFrame(stem(f))
        echo f," ",picture.cameraCue," ",(getMonoTime()-start).inMilliseconds," ms"
        inc next
  result=pending.len

proc renderFinal*(shot:Composition,dir:string,first,past:int,preset=finalRender(),
                  resume=false):int {.discardable.} =
  edit(shot).renderFinal(dir,first,past,preset,resume)


when defined(sculptDevelopment) and defined(animWithGl):
  import ./gpu_trace
  const defaultGpuPipeline = gpuRayQueries
else:
  const defaultGpuPipeline = false

type GpuJob = tuple[movie:Edit,dir:string,first,past:int]

proc renderGpuJobs(jobs:openArray[GpuJob],device:string,preset:FinalRender,
                   resume:bool,extraMaterialGlsl:string,shaderBindings:seq[typeof(Finish().shader)],
                   hip,resident,pipeline,hero,overlap:bool,adaptive=false,uncertainty=false):int =
  when not (defined(sculptDevelopment) and defined(animWithGl)):
    raise newException(IOError,"CAP001: GPU delivery requires -d:sculptDevelopment -d:animWithGl")
  else:
    if hero and preset.nativeSensor:raise newException(ValueError,"Hero needs a cinematic finalRender preset")
    var pt = openDiscreteGpu(device)
    defer: pt.destroy()
    var gpu = if hero:preset else:preset.nativeDelivery(preset.settings.samples)
    gpu.device = pt.device.renderer
    gpu.adaptive=adaptive
    gpu.uncertainty=uncertainty
    echo "GPU renderer ",gpu.device
    if pipeline or hero:
      let process:DeviceCapture=proc(scene:Exposure,w,h,samples:int,request:DeviceFrame):Image =
        var pass=pt.renderGpu(scene.art,w,h,scene.light,spp=samples,resident=true,
          matchLightSampling=true,extraMaterialGlsl=extraMaterialGlsl,shaderBindings=shaderBindings,
          output=unsafeAddr request,adaptive=adaptive,uncertainty=uncertainty)
        echo "GPU timing ",pass.timing
        result=move(pass.image)
      gpu=gpu.withPipeline(gpuTransportId("gpuPipeline",gpu.device),process,overlap=overlap)
      template renderJobs() =
        for job in jobs:
          result+=job.movie.renderFinal(job.dir,job.first,job.past,gpu,resume)
      when defined(sculptGpuDeform):
        withStrandCapture:renderJobs()
      else:renderJobs()
      return
    let workers=gpu.settings.workers
    let trace:LinearTracer = proc(scene:Exposure,w,h,samples:int,salt:uint32,
                                     guides:ptr Guides):Image =
      var pass = pt.renderGpu(scene.art,w,h,scene.light,spp=samples,frameSeed=salt,
        bakeMaterials=true,matchLightSampling=true,resident=resident,
        primaryWorkers=(if resident:0 else:workers),extraMaterialGlsl=extraMaterialGlsl,
        shaderBindings=shaderBindings)
      if guides != nil: guides[] = move(pass.guides)
      echo "GPU timing ",pass.timing
      result = move(pass.image)
    let filter = if hip: hipDenoise(gpu.device.split(" (",1)[0]) else: nil
    let mode=if resident:"gpuResident" else:"gpuPreview"
    gpu = gpu.withTracer(gpuTransportId(mode,gpu.device),trace,filter)
    for job in jobs:
      result+=job.movie.renderFinal(job.dir,job.first,job.past,gpu,resume)

proc renderGpuFinal*(movie:Edit,dir:string,first,past:int,device:string,
                     preset=finalRender(),resume=false,extraMaterialGlsl="",
                     shaderBindings:seq[typeof(Finish().shader)] = @[],hip=false,resident=false,
                     pipeline=defaultGpuPipeline and preset.nativeSensor and not (hip or resident),
                     hero=false,overlap=true,adaptive=false,
                     uncertainty=defaultGpuPipeline and not preset.nativeSensor and
                       not (hip or resident or pipeline or hero or adaptive)):int {.discardable.} =
  ## Keep the GL context on the calling thread for the complete edit. Use the
  ## same shutter, cut-aware OIDN workflow, film and resume checks as renderFinal.
  ## Default Vulkan delivery keeps the 2x sensor, HIP and temporal sampling.
  ## An explicit native preset stays native. Existing explicit modes win.
  ## Hero keeps the cinematic 2x sensor and includes the shared HIP pipeline.
  ## Adaptive selects the same sensor with per-tile lens sampling.
  ## Uncertainty adds feedback from motion-compensated linear history.
  renderGpuJobs([(movie,dir,first,past)],device,preset,resume,extraMaterialGlsl,
                shaderBindings,hip,resident,pipeline,hero or adaptive or uncertainty,
                overlap,adaptive or uncertainty,uncertainty)

proc renderGpuSurvey*(views:openArray[Composition],dir:string,frame:int,device:string,
                      preset:FinalRender,extraMaterialGlsl="",
                      shaderBindings:seq[typeof(Finish().shader)] = @[],
                      overwrite = true):int {.discardable.} =
  ## One GPU session, separate temporal histories. Evaluate each candidate
  ## at the same original shutter time, with no preroll or synthetic ticks.
  ## When `overwrite` is true (default), an existing `dir` is reused cleanly by
  ## resetting its per-view subdirectories (`01`, `02`, ...) before rendering.
  if views.len==0 or frame<0 or frame==high(int) or dir.len==0 or fileExists(dir) or
     (not overwrite and dirExists(dir)):
    raise newException(ValueError,"Choose views, a valid frame and a valid survey directory")
  let cue=Beat(tick:frameTick(frame,preset.settings),name:"scout")
  var jobs:seq[GpuJob]
  for i,shot in views:
    let subDir = dir / align($(i+1),2,'0')
    if overwrite and dirExists(subDir):
      removeDir(subDir)
    let movie=if frame==0:edit(shot) else:edit(shot,cue.cut(shot))
    jobs.add (movie,subDir,frame,frame+1)
  renderGpuJobs(jobs,device,preset,false,extraMaterialGlsl,shaderBindings,true,true,true,false,false)
