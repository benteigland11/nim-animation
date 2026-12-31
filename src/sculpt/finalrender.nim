## Final delivery from an edit or a single composition. Opt in explicitly
## so preview builds do not acquire an Open Image Denoise dependency.
import std/[os,strutils,times,monotimes,json]
import ./effects, ./denoise, ./casting
when defined(sculptGpuDeform):import ./strand_pose
when defined(sculptDevelopment) and defined(animWithGl):import ./sameshot
import ../clock/api as clock
export effects

when defined(linux) and not defined(musl):
  proc cMallocTrim(pad: csize_t): cint {.importc: "malloc_trim", header: "<malloc.h>".}
  proc trimProcessHeap() {.inline.} =
    ## Return fragmented glibc arena pages to the OS during long frame loops.
    discard cMallocTrim(0)
else:
  proc trimProcessHeap() {.inline.} = discard

when defined(sculptProduction) and defined(sculptDevelopment):
  {.error: "Choose either a production or a development build".}

type
  RenderChannel* {.pure.} = enum production, development
  PostLinear* = proc(img: var Image) {.closure.}
    ## Linear-light post-processing hook called on each finished delivery frame
    ## after denoising, history and any `withOverlay`, and before bloom/tone-mapping.

type FinalRender* = object
  capture:Take
  levels:int
  nativeSensor:bool
  probe:MotionProbe
  perSlice:float32
  maxSlices:int
  when defined(sculptDevelopment) and defined(animWithGl):
    device:string
    adaptive,uncertainty:bool
    printer:proc():Printer {.closure.}  # Not the printer itself, so that settings can be a `const`.
  earlier:seq[string]
  overlayName:string
  overlayFn:LinearOverlay
  postLinear*:PostLinear
  postLinearName:string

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

func followMotion*(preset:FinalRender,probe:MotionProbe,pixelsPerSlice=2.4'f32,maxSlices=12):FinalRender =
  ## Give each frame as many shutter slices as its motion needs, never fewer than the
  ## preset's own. Calm frames stay cheap and fast ones blur instead of ghosting. The
  ## probe returns the camera and landmarks at any moment, see `adaptShutter`. A GPU
  ## pipeline adds the slices up on the card and finishes the frame once.
  if probe==nil:raise newException(ValueError,"Expected a motion probe")
  result=preset
  result.probe=probe
  result.perSlice=pixelsPerSlice
  result.maxSlices=maxSlices

func withOverlay*(preset:FinalRender,name:string,overlay:LinearOverlay):FinalRender =
  ## Draw onto every finished linear frame before bloom, see `LinearOverlay`. The name
  ## goes into the manifest, so a resumed render cannot mix two looks.
  if overlay==nil or name.len==0:raise newException(ValueError,"Expected a named overlay")
  result=preset
  result.capture=preset.settings.overlaid(overlay)
  result.overlayName=name
  result.overlayFn=overlay

func reusing*(preset:FinalRender,films:openArray[string]):FinalRender =
  ## Folders of frames from earlier versions of this film, newest first. Before a shot is
  ## rendered its scenes are posed and compared with theirs, see `sameshot`. When nothing
  ## in it has changed, its finished frames are linked here and it is not rendered again.
  ## GPU pipeline only. A shot that cannot be compared is always rendered.
  result=preset
  for f in films:
    if f.len>0:result.earlier.add f

func withPostLinear*(preset:FinalRender,fn:PostLinear,name=""):FinalRender =
  ## Run linear-light post-processing (e.g. `CompGrade` or colour balance) on every
  ## finished delivery frame after denoising, history and any `withOverlay`, and
  ## before bloom, tone-mapping and export.
  discard preset.settings
  if fn==nil:raise newException(ValueError,"Expected a postLinear hook")
  result=preset
  result.postLinear=fn
  result.postLinearName=name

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

proc shutterPlan(preset:FinalRender,cfg:Take,frame:int):Take =
  if preset.probe==nil:cfg else:cfg.adaptShutter(frame,preset.probe,preset.perSlice,preset.maxSlices)

proc openingFrame(movie:Edit,frame:int,cfg:Take):int =
  ## The first frame of the shot this one is in. The cue may fall between frames,
  ## including at fractional rates.
  let cut=movie.cameraAt(frameTick(frame,cfg)).tick
  var hi=frame
  while result<hi:
    let mid=result+(hi-result) div 2
    if int64(frameTick(mid,cfg))<int64(cut):result=mid+1
    else:hi=mid

when defined(sculptDevelopment) and defined(animWithGl):
  proc laidOver(preset:FinalRender):seq[LinearOverlay] =
    ## Everything drawn on a finished picture, as it will be drawn.
    if preset.overlayFn!=nil:result.add preset.overlayFn
    if preset.postLinear!=nil:
      let post=preset.postLinear
      result.add(proc(img:var Image,frame:int,open,close:Tick)=post(img))

  proc reuse(movie:Edit,cfg:Take,preset:FinalRender,base:uint64,dir:string,pending:seq[int]):seq[int] =
    ## Link every shot that would come out as it did in an earlier film. Returns the rest.
    var albums:seq[Album]
    for folder in preset.earlier:
      if folder!=dir:albums.add album(folder,base)
    var next=0
    while next<pending.len:
      let lo=movie.openingFrame(pending[next],cfg)
      var last=next
      while last+1<pending.len and movie.openingFrame(pending[last+1],cfg)==lo:inc last
      let run=pending[next..last]
      next=last+1
      let start=getMonoTime()
      var left:seq[Album]
      for a in albums:
        var whole=a.holds(lo,run[^1]+1)
        for f in run:whole=whole and complete(a.folder/align($f,4,'0') & ".ppm",cfg)
        if whole:left.add a
      if left.len==0:
        result.add run
        continue
      let compose=movie.compositionAt(frameTick(lo,cfg))
      var prints:seq[(int,Print)]
      for f in likeliest(lo,run[^1]+1):
        let plan=preset.shutterPlan(cfg,f)
        for _,_,t in exposureTicks(f,plan):
          prints.add (f,preset.printer().print(compose(t),f,plan,preset.laidOver))
          break
        for i in countdown(left.high,0):
          let changed=left[i].changes(f,prints[^1][1])
          if changed!={}:
            echo "Frame ",f," is not as in ",left[i].folder,": ",changed
            left.delete i
        if left.len==0:break
      let spent=(getMonoTime()-start).inMilliseconds
      if left.len==0:
        result.add run
        continue
      for f in run:
        let name=align($f,4,'0') & ".ppm"
        try:createHardlink(left[0].folder/name,dir/name)
        except OSError:copyFile(left[0].folder/name,dir/name)
      dir.start(lo,base)
      for (f,p) in prints:dir.write(lo,f,p)
      echo "Frames ",run[0]," to ",run[^1]," are unchanged. Taken from ",left[0].folder,", compared in ",spent," ms"

  proc renderOverlapped(movie:Edit,cfg:Take,preset:FinalRender,history:Stabilizer,lo:int,
                        missing:openArray[int],dir:string,base:uint64) =
    # The caller already partitioned by cut. One pending image, one prepared
    # pose. All Nim references, shot callbacks and the GL context stay local.
    # expose composes the later slices of a frame while it traces the earlier ones.
    let cue=movie.cameraAt(frameTick(lo,cfg))
    let compose=movie.compositionAt(frameTick(lo,cfg))
    let finalFrame=missing[^1]
    var nextFrame=lo
    var ready=false
    var staged:Exposure
    var plan=cfg
    var nextPlan:Take
    var planned = -1
    var failed:ref CatchableError
    var previous:RenderedFrame
    var unpublished = -1
    var noted=lo-1
    let drawn=preset.laidOver
    if preset.printer!=nil:dir.start(lo,base)
    proc note(f:int,plan:Take,scene:Exposure) =
      # While the card is busy. What a later version compares itself with.
      if noted>=f:return
      noted=f
      if preset.printer!=nil:dir.write(lo,f,preset.printer().print(scene,f,plan,drawn))
    var current=lo
    proc publish() =
      if unpublished<0:return
      let index=unpublished
      unpublished = -1
      previous.writeFrame(dir/align($index,4,'0'))
      previous=default(RenderedFrame)
    proc acquire(t:Tick):Exposure =
      if not ready:
        result=compose(t)
        note(current,plan,result)
        return
      ready=false
      result=move(staged)
    proc advance() =
      publish()
      if nextFrame<=finalFrame:
        try:
          nextPlan=preset.shutterPlan(cfg,nextFrame)
          planned=nextFrame
          for _,_,t in exposureTicks(nextFrame,nextPlan):
            staged=compose(t)
            note(nextFrame,nextPlan,staged)
            break
          ready=true
        except CatchableError as err:
          # Commit the valid current frame before reporting a future failure.
          failed=err
    proc coming():ptr Exposure =
      if ready:addr staged else:nil
    var cursor=0
    try:
      for f in lo..finalFrame:
        let start=getMonoTime()
        nextFrame=f+1
        current=f
        plan=if planned==f:nextPlan else:preset.shutterPlan(cfg,f)
        var picture=acquire.expose(f,plan,history=history,cutTick=cue.tick,duringTrace=advance,displayOnly=true,upcoming=coming)
        publish() # Also supports a capture that falls back to synchronous execution.
        if f==missing[cursor]:
          previous=move(picture)
          unpublished=f
          inc cursor
          if f==finalFrame:publish()
          echo f," ",cue.name," ",(getMonoTime()-start).inMilliseconds," ms",
            (if preset.probe==nil:"" else:" " & $plan.slices & " slices")
          if ((f - lo) and 15) == 15: trimProcessHeap()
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
  if preset.probe!=nil:spec["adaptiveShutter"] = %*{"pixelsPerSlice":preset.perSlice,"maxSlices":preset.maxSlices}
  if preset.overlayName.len>0:spec["overlay"] = %preset.overlayName
  if preset.postLinear!=nil:
    spec["postLinear"] = if preset.postLinearName.len>0: %preset.postLinearName else: %true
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
  var base=0'u64
  when defined(sculptDevelopment) and defined(animWithGl):
    if preset.printer!=nil:
      # Which card traced a frame does not count. The shots of one film already share cards.
      let fixed=copy(spec)
      for name in ["renderer","tracer"]:
        if name in fixed:fixed.delete name
      base=fingerprint((preset.printer().base,$fixed))
      if preset.earlier.len>0:pending=movie.reuse(cfg,preset,base,dir,pending)
  let history=stabilizer()
  var next=0
  while next<pending.len:
    let firstMissing=pending[next]
    let cut=movie.cameraAt(frameTick(firstMissing,cfg)).tick
    var last=next
    while last+1<pending.len and int64(movie.cameraAt(frameTick(pending[last+1],cfg)).tick)==int64(cut):
      inc last
    let lo=movie.openingFrame(firstMissing,cfg)
    history.reset()
    trimProcessHeap()
    if lo<firstMissing:echo "Replaying frames ",lo," to ",firstMissing-1," for history"
    var runCfg=cfg
    if preset.postLinear!=nil:
      let prevOverlay=preset.overlayFn
      let postFn=preset.postLinear
      runCfg=runCfg.overlaid(proc(img:var Image,frame:int,open,close:Tick) =
        if prevOverlay!=nil:prevOverlay(img,frame,open,close)
        postFn(img))
    when defined(sculptDevelopment) and defined(animWithGl):
      if cfg.overlapsFrames and lo<pending[last]:
        movie.renderOverlapped(runCfg,preset,history,lo,pending.toOpenArray(next,last),dir,base)
        next=last+1
        continue
    for f in lo..pending[last]:
      let start=getMonoTime()
      let plan=preset.shutterPlan(runCfg,f)
      let picture=movie.expose(f,plan,history=history,displayOnly=true)
      if f==pending[next]:
        picture.writeFrame(stem(f))
        echo f," ",picture.cameraCue," ",(getMonoTime()-start).inMilliseconds," ms",
          (if preset.probe==nil:"" else:" " & $plan.slices & " slices")
        inc next
        if ((f - lo) and 15) == 15: trimProcessHeap()
  result=pending.len

proc renderFinal*(shot:Composition,dir:string,first,past:int,preset=finalRender(),
                  resume=false):int {.discardable.} =
  edit(shot).renderFinal(dir,first,past,preset,resume)


when defined(sculptDevelopment) and defined(animWithGl):
  import ./gpu_trace
  const defaultGpuPipeline = gpuRayQueries or defined(macosx)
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
    # Several shutter slices already spread their samples over time. Per-tile
    # sampling and its feedback expect one exposure per frame.
    let single=preset.settings.slices==1 and preset.probe==nil
    let adaptive=adaptive and single
    let uncertainty=uncertainty and single
    let usePipeline = pipeline or hero
    let useResident = resident or pipeline or hero
    var pt = openDiscreteGpu(device)
    defer: pt.destroy()
    var gpu = if hero:preset else:preset.nativeDelivery(preset.settings.samples)
    gpu.device = pt.device.renderer
    gpu.adaptive=adaptive and usePipeline
    gpu.uncertainty=uncertainty and usePipeline
    echo "GPU renderer ",gpu.device
    template renderJobs() =
      for job in jobs:
        result+=job.movie.renderFinal(job.dir,job.first,job.past,gpu,resume)
    if usePipeline:
      let process:DeviceCapture=proc(scene:Exposure,w,h,samples:int,request:DeviceFrame):Image =
        var pass=pt.renderGpu(scene.art,w,h,scene.light,spp=samples,resident=true,frameSeed=request.salt,
          matchLightSampling=true,extraMaterialGlsl=extraMaterialGlsl,shaderBindings=shaderBindings,
          output=unsafeAddr request,adaptive=adaptive,uncertainty=uncertainty)
        echo "GPU timing ",pass.timing
        result=move(pass.image)
      gpu=gpu.withPipeline(gpuTransportId("gpuPipeline",gpu.device),process,overlap=overlap)
      if overlap:
        let taker=printer(fingerprint((adaptive,uncertainty)),extraMaterialGlsl,shaderBindings)
        gpu.printer=proc():Printer=taker
      when defined(sculptGpuDeform):
        withStrandCapture:renderJobs()
      else:renderJobs()
      return
    let workers=gpu.settings.workers
    let trace:LinearTracer = proc(scene:Exposure,w,h,samples:int,salt:uint32,
                                     guides:ptr Guides):Image =
      var pass = pt.renderGpu(scene.art,w,h,scene.light,spp=samples,frameSeed=salt,
        bakeMaterials=true,matchLightSampling=true,resident=useResident,
        primaryWorkers=(if useResident:0 else:workers),extraMaterialGlsl=extraMaterialGlsl,
        shaderBindings=shaderBindings)
      if guides != nil: guides[] = move(pass.guides)
      echo "GPU timing ",pass.timing
      result = move(pass.image)
    let filter = if hip: hipDenoise(gpu.device.split(" (",1)[0]) else: nil
    let mode=if useResident:"gpuResident" else:"gpuPreview"
    gpu = gpu.withTracer(gpuTransportId(mode,gpu.device),trace,filter)
    when defined(sculptGpuDeform):
      if useResident:
        withStrandCapture:renderJobs()
      else:renderJobs()
    else:renderJobs()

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
  when defined(sculptDevelopment) and defined(animWithGl):
    if not (hero or adaptive or uncertainty) and (preset.nativeSensor or pipeline):
      echo "Note: 1x native delivery active (2x adaptive + temporal-uncertainty disabled; omit .nativeDelivery and pipeline=true on finalRender for defaultGpuPipeline)"
  renderGpuJobs([(movie,dir,first,past)],device,preset,resume,extraMaterialGlsl,
                shaderBindings,hip,resident,pipeline,hero or adaptive or uncertainty,
                overlap,adaptive or uncertainty,uncertainty)

when defined(sculptDevelopment) and defined(animWithGl):
  proc printFrames*(movie:Edit,frames:openArray[int],preset:FinalRender,extraMaterialGlsl="",
                    shaderBindings:seq[typeof(Finish().shader)] = @[],pieces=false) =
    ## The print of each frame and nothing else. No card. Compare the output of two versions
    ## of a film to see which frames differ, and in what. `pieces` lists each piece as well.
    let gpu=preset.nativeDelivery(preset.settings.samples)
    let taker=printer(0,extraMaterialGlsl,shaderBindings)
    echo "renderer and film shader ",toHex(taker.base)
    for f in frames:
      let plan=gpu.shutterPlan(gpu.settings,f)
      for _,nominal,t in exposureTicks(f,plan):
        let scene=movie.compositionAt(nominal)(t)
        let start=getMonoTime()
        let p=taker.print(scene,f,plan,gpu.laidOver)
        var row=align($f,4,'0')
        for a in Aspect:row.add " " & $a & " " & toHex(p[a])
        echo row,"   ",(getMonoTime()-start).inMicroseconds.float/1000," ms"
        if pieces:
          for q in taker.pieces(scene):echo "  ",align($f,4,'0')," ",toHex(q.print)," ",q.id
        break

proc renderGpuFrames*(movie:Edit,dirs:openArray[string],frames:openArray[int],device:string,
                      preset:FinalRender,extraMaterialGlsl="",
                      shaderBindings:seq[typeof(Finish().shader)] = @[]):int {.discardable.} =
  ## Separate stills from one film in one GPU session, each into its own fresh
  ## directory, with no preroll. Opening the card, its shaders and the denoiser
  ## once is most of the saving over a survey for every frame.
  if frames.len==0 or dirs.len!=frames.len:
    raise newException(ValueError,"Expected a directory for every frame")
  var jobs:seq[GpuJob]
  for i,f in frames:
    let tick=frameTick(f,preset.settings)
    let shot=movie.compositionAt(tick)
    jobs.add ((if f==0:edit(shot) else:edit(shot,Beat(tick:tick,name:"scout").cut(shot))),dirs[i],f,f+1)
  renderGpuJobs(jobs,device,preset,false,extraMaterialGlsl,shaderBindings,true,true,
                true,false,false)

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
  renderGpuJobs(jobs,device,preset,false,extraMaterialGlsl,shaderBindings,true,true,
                true,false,false)
