## An author supplies only proc(Tick): Exposure. No central shot registry.
import std/[os, strutils, times, monotimes, json, math]
import ./studio, ./motion, ./implicit
import ./temporal
export temporal
from ./dynamics import SimulationReport, LinkKind
import ../clock/api as clock
import ../output/api as writer
import ../../cg/modeling_pixel_resolve_nim/src/pixel_resolve_lib
export studio, motion, implicit

type
  Exposure* = tuple[art: Sculpture, light: Studio]
  TimeMap* = proc(t: Tick): Tick {.closure, noSideEffect.}
    ## Screen to scene time. Apply to each shutter sample before composition.
  Composition* = proc(t: Tick): Exposure {.closure.}
  MotionProbe* = proc(t: Tick): tuple[camera: Camera, marks: seq[Point[World]]] {.closure.}
    ## Same ordered landmarks at each tick. No mesh build or shading needed.
  LinearFinish* = proc(image: var Image, guides: Guides) {.closure.}
    ## Called once after shutter integration, before display mapping.
  LinearOverlay* = proc(image: var Image, frame: int, open, close: Tick) {.closure.}
    ## Draws light onto the finished linear picture, at delivery size, after the
    ## denoiser and history and before bloom. `depthM` holds axial metres for
    ## occlusion, 0 where there is only sky. Open and close bound the shutter.
  LinearTracer* = proc(scene:Exposure,width,height,samples:int,
                       salt:uint32,guides:ptr Guides):Image {.closure.}
    ## Alternative linear capture only. Shutter integration, history and film
    ## stay in expose for both devices.
  DeviceFrame* = object
    frame*:int
    cut*:Tick
    history*:Stabilizer
    doubleSensor*:bool  ## Return a half-size image after integrating the sensor in linear light.
    linearOutput*:bool
    linearPath*:string
    rgb8*:ptr seq[byte]  ## Optional synchronous RGB8 destination for file-only delivery.
    duringTrace*:proc() {.closure.}  ## Synchronous host work between GPU submit and wait.
    upcoming*:proc():ptr Exposure {.closure.}  ## After duringTrace: the scene the next capture will bring, or nil.
    slice*,slices*:int  ## Shutter slice of this capture. Only the last one returns a picture.
    salt*:uint32  ## Sample seed of this slice.
    overlay*:proc(image:var Image) {.closure.}  ## Draw on the finished linear picture before bloom.
  DeviceCapture* = proc(scene:Exposure,width,height,samples:int,request:DeviceFrame):Image {.closure.}
  Take* = object
    width*, height*, samples*, workers*, slices*: int
    fps*: Rate
    shutter*: Degrees
    when defined(sculptDevelopment) and defined(animWithGl):
      captureLinear*:LinearTracer
      traceId:string
      deviceFinish:LinearFinish
      pipeline:DeviceCapture
      overlap:bool
    sensorFinish: LinearFinish
    doubleSensor: bool  ## Filter a 2x capture before linear resolve.
    overlay: LinearOverlay
  RenderedFrame* = object
    image*: Image
    rgb8:seq[byte]  # Only set by a fused, display-only exposure.
    tick*: Tick
    names*: seq[Id]
    sources*: seq[Span]
    faces*: int
    cameraCue*: string
    dynamics*: seq[SimulationReport]

func take*(width = 960, samples = 4, workers = 12, slices = 1, height = 0,
           fps = Rate(num: 24, den: 1), shutter = degrees(144)): Take =
  if width notin 1..16384 or height notin 0..16384 or samples notin 1..1024 or
     workers notin 1..64 or slices notin 1..64 or
     not (shutter.toFloat32 >= 0 and shutter.toFloat32 <= 360) or
     fps.num <= 0 or fps.den <= 0:
    raise newException(ValueError, "Invalid take settings")
  let h = if height == 0: width*9 div 16 else: height
  if h < 1 or width*h > 16777216: raise newException(ValueError, "Invalid image dimensions")
  Take(width: width, height: h, samples: samples, workers: workers, slices: slices,
       fps: fps, shutter: shutter)

func composeShot*(tick: Tick, eye, target: Point[World], fov = degrees(35),
                  up = worldDirection(0, 1, 0), near = metres(0.03), far = metres(100)): Exposure =
  result.art = Sculpture(tick: tick, camera: Camera(eye: eye, target: target, up: up,
    vfovRad: fov.toRadians.toFloat32, nearM: near.toFloat32, farM: far.toFloat32))
  result.light = atelier()

func checkedTake*(settings: Take): Take =
  result = take(settings.width, settings.samples, settings.workers, settings.slices,
                settings.height, settings.fps, settings.shutter)
  result.overlay = settings.overlay
  when defined(sculptDevelopment) and defined(animWithGl):
    result.captureLinear = settings.captureLinear
    result.traceId=settings.traceId
    result.deviceFinish=settings.deviceFinish
    result.pipeline=settings.pipeline
    result.overlap=settings.overlap
  if settings.sensorFinish != nil:
    # Validate the actual working buffers before composing any shutter slice.
    if settings.doubleSensor: discard take(result.width*2, height=result.height*2)
    result.doubleSensor = settings.doubleSensor
    result.sensorFinish = settings.sensorFinish

func traceIdentity*(settings:Take):string =
  when defined(sculptDevelopment) and defined(animWithGl):settings.traceId
  else:""

when not defined(sculptProduction):
  func withTracer*(settings:Take,id:string,tracer:LinearTracer,hip:LinearFinish=nil):Take =
    if (id.len==0)!=(tracer==nil):raise newException(ValueError,"A custom tracer needs an identity")
    if hip!=nil and tracer==nil:raise newException(ValueError,"HIP requires a GPU tracer")
    result=settings
    when defined(sculptDevelopment) and defined(animWithGl):
      result.traceId=id
      result.captureLinear=tracer
      result.deviceFinish=hip
      result.pipeline=nil
      result.overlap=false
    else:
      if tracer!=nil:raise newException(ValueError,"Custom capture requires -d:sculptDevelopment -d:animWithGl")

  func withPipeline*(settings:Take,id:string,capture:DeviceCapture,overlap=false):Take =
    when defined(sculptDevelopment) and defined(animWithGl):
      if id.len==0 or capture==nil:raise newException(ValueError,"Expected a named device pipeline")
      result=settings.withTracer("",nil)
      result.pipeline=capture
      result.overlap=overlap
      result.traceId=id
    else:raise newException(ValueError,"Device pipeline requires a GPU development build")

  func inheritTracer*(settings,source:Take):Take =
    when defined(sculptDevelopment) and defined(animWithGl):
      if source.pipeline!=nil:return settings.withPipeline(source.traceId,source.pipeline,source.overlap)
      result=settings.withTracer(source.traceId,source.captureLinear,source.deviceFinish)
    else:result=settings

  func usesHip*(settings:Take):bool =
    when defined(sculptDevelopment) and defined(animWithGl):settings.deviceFinish!=nil or settings.pipeline!=nil
    else:false

  func overlapsFrames*(settings:Take):bool =
    when defined(sculptDevelopment) and defined(animWithGl):settings.overlap
    else:false

func nativeFiltered*(settings: Take, filter: LinearFinish): Take =
  ## Run the same guided linear filter at delivery size, before any history.
  if filter == nil: raise newException(ValueError, "Expected a sensor filter")
  result = settings
  result.doubleSensor = false
  result.sensorFinish = filter
  result = result.checkedTake

func supersampled*(settings: Take, filter: LinearFinish): Take =
  ## Keep delivery dimensions. Filter at 2x on both axes before linear resolve.
  ## Applying a second preset replaces the filter without stacking scales.
  if filter == nil: raise newException(ValueError, "Expected a sensor filter")
  result = settings
  result.doubleSensor = true
  result.sensorFinish = filter
  result = result.checkedTake

func overlaid*(settings: Take, overlay: LinearOverlay): Take =
  ## Add fine light a path tracer cannot resolve, such as sparks thinner than a
  ## pixel. It blooms like the rest of the picture and is never denoised or smeared.
  result = settings.checkedTake
  result.overlay = overlay

iterator exposureTicks*(frame: int, cfg: Take): tuple[slice: int, nominal, time: Tick] =
  ## Shared shutter midpoints for a checked take. Choose cuts at the nominal tick.
  let nominal = clock.tickAt(frame, cfg.fps)
  if nominal.issues.len > 0: raise newException(ValueError, nominal.issues[0].message)
  let span = 48000.0 * cfg.fps.den.float64 / cfg.fps.num.float64 * cfg.shutter.toFloat64 / 360
  for slice in 0..<cfg.slices:
    let offset = int64(float64(2*slice+1-cfg.slices)*span / float64(2*cfg.slices))
    if offset > 0 and int64(nominal.value) > high(int64)-offset: raise newException(ValueError, "Tick overflow")
    yield (slice, nominal.value, Tick(int64(nominal.value)+offset))

proc adaptShutter*(settings: Take, frame: int, probe: MotionProbe,
                   pixelsPerSlice = 2.0'f32, maxSlices = 12): Take =
  ## Redistribute the ray budget across time as screen motion increases.
  ## Measure both halves so a reversal near the middle is visible. Landmarks
  ## must remain in front of the near plane and belong to a single camera cut.
  result = settings.checkedTake
  if maxSlices notin result.slices..64 or pixelsPerSlice <= 0 or
     not isFinite(pixelsPerSlice) or probe == nil:
    raise newException(ValueError, "Invalid adaptive shutter settings")
  let nominal = clock.tickAt(frame, result.fps)
  if nominal.issues.len > 0: raise newException(ValueError, nominal.issues[0].message)
  let half = int64(24000.0 * result.fps.den.float64 / result.fps.num.float64 *
                   result.shutter.toFloat64 / 360)
  if half == 0 or maxSlices == result.slices: return
  if int64(nominal.value) > high(int64)-half: raise newException(ValueError,"Tick overflow")
  var previous: seq[Vec3]
  var travel: seq[float32]
  var longest = 0'f32
  for offset in [-half, 0'i64, half]:
    let (cam, marks) = probe(Tick(int64(nominal.value)+offset))
    let basis = cameraBasis(cam)
    if basis.issues.len > 0 or marks.len == 0:
      raise newException(ValueError, "Expected a camera and motion landmarks")
    if offset == -half:
      previous.setLen(marks.len)
      travel.setLen(marks.len)
    elif marks.len != previous.len:
      raise newException(ValueError, "Motion landmark count changed during exposure")
    let scale = result.height.float32 / (2*tan(cam.vfovRad*0.5'f32))
    let b = basis.value
    for i,p in marks:
      let d = (p-cam.eye).rawVec3
      let z = dot(d,b.forward.rawVec3)
      if z <= cam.nearM or not isFinite(d):
        raise newException(ValueError, "Invalid or clipped motion landmark")
      let xy = vec3(dot(d,b.right.rawVec3),dot(d,b.correctedUp.rawVec3),0)*(scale/z)
      if offset != -half:
        travel[i] += length(xy-previous[i])
        longest = max(longest,travel[i])
      previous[i] = xy
  let budget = result.slices * result.samples
  let needed = max(result.slices, int(ceil(min(maxSlices.float32, longest/pixelsPerSlice))))
  # Every slice takes whole samples, so 7 slices of a budget of 16 would trace 21, and 13
  # would trace 26. A few more that share it out evenly are smoother and can be cheaper,
  # though starting a slice costs about as much as one and a half samples a pixel.
  func cost(n: int): float32 = n.float32*(((budget+n-1) div n).float32+1.5'f32)
  result.slices = needed
  if needed > settings.slices:
    for n in needed..min(maxSlices, needed+3):
      if cost(n) < cost(result.slices): result.slices = n
  result.samples = (budget+result.slices-1) div result.slices

proc checkOutput(issues: seq[Issue]) =
  if issues.len != 0: raise newException(IOError, issues[0].message)

proc writeLinear*(img: Image, path: string) =
  ## LookDev's LIN1 little-endian float RGB buffer, before film and bloom.
  when cpuEndian != littleEndian: {.error: "LIN1 requires little-endian encoding".}
  if img.width <= 0 or img.height <= 0 or img.rgba.len != img.width.int*img.height.int or
     img.rgba.len > writer.MaxImagePixels:
    raise newException(ValueError,"Invalid linear frame")
  var payload = newSeq[byte](12+img.rgba.len*12)
  copyMem(addr payload[0],cstring("LIN1"),4)
  copyMem(addr payload[4],unsafeAddr img.width,4)
  copyMem(addr payload[8],unsafeAddr img.height,4)
  for j in 0..<img.rgba.len:
    copyMem(addr payload[12+j*12],unsafeAddr img.rgba[j][0],12)
  checkOutput(writer.writeBytesFileAtomic(path,payload,"linear frame"))

proc readLinear*(path: string): Image =
  ## Restore the RGB buffer only. There are no IDs, depth or alpha in LIN1.
  when cpuEndian != littleEndian: {.error: "LIN1 requires little-endian encoding".}
  let f = open(path,fmRead)
  defer: f.close()
  var header: array[12, char]
  if f.readBuffer(addr header[0],12) != 12 or header[0..3] != ['L','I','N','1']:
    raise newException(ValueError,"Expected a LIN1 frame")
  copyMem(addr result.width,addr header[4],4)
  copyMem(addr result.height,addr header[8],4)
  let n = result.width.int64*result.height.int64
  if result.width <= 0 or result.height <= 0 or n > writer.MaxImagePixels or
     f.getFileSize() != 12+12*n:
    raise newException(ValueError,"Invalid LIN1 dimensions or length")
  static: doAssert sizeof(Vec3) == 12
  var packed = newSeq[Vec3](int(n))
  if f.readBuffer(addr packed[0],int(n)*12) != int(n)*12:
    raise newException(IOError,"Truncated LIN1 data")
  result.rgba.setLen(int(n))
  for i,p in packed:
    if not isFinite(p): raise newException(ValueError,"Nonfinite LIN1 pixel")
    result.rgba[i] = vec4(p[0],p[1],p[2],1)

proc expose*(shot: Composition, frame: int, settings: Take, linearOutput = false,
             finish: LinearFinish = nil, linearPath = "", timeMap: TimeMap = nil,
             history: Stabilizer = nil, cutTick = Tick(0),
             duringTrace: proc() {.closure.} = nil, displayOnly=false,
             upcoming: proc(): ptr Exposure {.closure.} = nil): RenderedFrame =
  ## displayOnly allows a GPU pipeline to return packed bytes for writeFrame.
  ## Leave it off for callers that inspect the image or request extra passes.
  ## A retimed frame reports the scene tick of its middle slice.
  ## An explicit finish replaces the preset filter, at capture resolution.
  let cfg = settings.checkedTake
  let scale = if cfg.doubleSensor: 2 else: 1
  var process = if finish == nil: cfg.sensorFinish else: finish
  when defined(sculptDevelopment) and defined(animWithGl):
    if cfg.pipeline!=nil and finish!=nil:
      raise newException(ValueError,"GPU pipeline needs its own HIP finish")
    if finish==nil and cfg.deviceFinish!=nil:process=cfg.deviceFinish
  let needGuides = process != nil or history != nil
  var state: PrevSceneState
  let middle = cfg.slices div 2
  var bloom, halation, grain: float32
  var filmMode = fmAcesLegacy
  var gradeActive = false
  var gradeLift, gradeGamma, gradeGain: Vec3
  var gradeContrast, gradeSaturation, gradeBloomThreshold: float32
  var guides, sampleGuides: Guides
  let nominal = clock.tickAt(frame, cfg.fps).value
  let half = int64(24000.0*cfg.fps.den.float64/cfg.fps.num.float64*cfg.shutter.toFloat64/360)
  var times: seq[Tick]
  for _, _, screenTime in exposureTicks(frame, cfg):
    times.add(if timeMap == nil: screenTime else: timeMap(screenTime))
  when defined(sculptDevelopment) and defined(animWithGl):
    let draw = if cfg.overlay==nil:nil else:(proc(image:var Image) =
      cfg.overlay(image,frame,Tick(int64(nominal)-half),Tick(int64(nominal)+half)))
    var ahead: Exposure  # The next slice, composed while the card traces this one.
    var ready = false
  for slice, time in times:
    when defined(sculptDevelopment) and defined(animWithGl):
      var scene = if ready: move(ahead) else: shot(time)
      ready = false
    else:
      var scene = shot(time)
    if int64(scene.art.tick) != int64(time): raise newException(ValueError, "Shot lost the requested tick")
    let attributes = if not needGuides: nil elif slice == 0: addr guides else: addr sampleGuides
    let salt = uint32(slice)*29507
    template studioCapture(): Image =
      render(scene.art, cfg.width*scale, cfg.height*scale, scene.light, cfg.samples,
             cfg.workers, true, salt, attributes, allowHalfPlate=(scale == 2))
    when defined(sculptDevelopment) and defined(animWithGl):
      let fused=cfg.pipeline!=nil
      # The finish shader packs R first in the least significant byte.
      let last=slice==cfg.slices-1
      let packed=if cpuEndian==littleEndian and fused and last and displayOnly and not linearOutput and linearPath.len==0 and
                    int64(cfg.width)*cfg.height<=writer.MaxImagePixels:addr result.rgb8 else:nil
      let meanwhile = if last:duringTrace elif not cfg.overlap:nil else:(proc() =
        ahead=shot(times[slice+1])
        ready=true)
      let following = if last:upcoming elif not cfg.overlap:nil else:(proc():ptr Exposure =
        if ready:addr ahead else:nil)
      var image = if fused:
                    cfg.pipeline(scene,cfg.width*scale,cfg.height*scale,cfg.samples,
                      DeviceFrame(frame:frame,cut:cutTick,history:history,doubleSensor:cfg.doubleSensor,
                                  linearOutput:linearOutput,linearPath:linearPath,duringTrace:meanwhile,upcoming:following,rgb8:packed,
                                  slice:slice,slices:cfg.slices,salt:salt,overlay:draw))
                  elif cfg.captureLinear == nil: studioCapture()
                  else: cfg.captureLinear(scene,cfg.width*scale,cfg.height*scale,cfg.samples,salt,attributes)
      let returnedScale=if fused:1 else:scale
      if fused and not last:discard # Still adding up on the card.
      elif image.width!=cfg.width*returnedScale or image.height!=cfg.height*returnedScale:
        raise newException(ValueError,"Unexpected capture dimensions from " & cfg.traceId)
      if fused and not last:discard
      elif result.rgb8.len>0:
        if result.rgb8.len!=cfg.width*cfg.height*3:
          raise newException(ValueError,"Incomplete packed capture from " & cfg.traceId)
      elif image.rgba.len!=cfg.width*cfg.height*returnedScale*returnedScale or image.depthM.len!=image.rgba.len or
         image.labels.len!=image.rgba.len or (not fused and attributes!=nil and
         (attributes.albedo.len!=image.rgba.len or attributes.normal.len!=image.rgba.len)):
        raise newException(ValueError,"Incomplete linear capture from " & cfg.traceId)
    else:
      var image = studioCapture()
    if slice == middle:
      if history != nil and not (when defined(sculptDevelopment) and defined(animWithGl):fused else:false):
        state = captureSceneState(scene.art,image.width.int,image.height.int)
      result.tick = time
      result.dynamics = move(scene.art.dynamics)
      bloom = scene.light.bloom
      halation = scene.light.halation
      grain = scene.light.grain
      filmMode = scene.light.film
      gradeActive = scene.light.gradeActive
      gradeLift = scene.light.gradeLift
      gradeGamma = scene.light.gradeGamma
      gradeGain = scene.light.gradeGain
      gradeContrast = scene.light.gradeContrast
      gradeSaturation = scene.light.gradeSaturation
      gradeBloomThreshold = scene.light.gradeBloomThreshold
      for p in scene.art.pieces:
        result.names.add p.id
        result.sources.add p.source
        result.faces += p.mesh.triangles.len
    when defined(sculptDevelopment) and defined(animWithGl):
      if fused:
        if not last:continue
        result.image=move(image)
        return
    if slice == 0:
      result.image = move(image)
    else:
      if slice == middle:
        result.image.labels = move(image.labels)
        result.image.depthM = move(image.depthM)
      for i, c in image.rgba:
        for k in 0..2: result.image.rgba[i][k] += c[k]
        if needGuides:
          guides.albedo[i] = guides.albedo[i]+sampleGuides.albedo[i]
          guides.normal[i] = guides.normal[i]+sampleGuides.normal[i]
  for c in result.image.rgba.mitems:
    for k in 0..2: c[k] /= float32(cfg.slices)
  if needGuides:
    if cfg.slices > 1:
      let inv = 1'f32/cfg.slices.float32
      for i in 0..<guides.albedo.len:
        guides.albedo[i] = guides.albedo[i]*inv
        guides.normal[i] = guides.normal[i]*inv
    if process != nil: process(result.image,guides)
    if history != nil: history.stabilize(frame,state,result.image,guides,cutTick)
  if scale == 2:
    resolve2x(cfg.width*2, cfg.height*2, result.image.rgba, result.image.labels, result.image.depthM)
    result.image.width = cfg.width.int32
    result.image.height = cfg.height.int32
  if cfg.overlay != nil:
    cfg.overlay(result.image, frame, Tick(int64(nominal)-half), Tick(int64(nominal)+half))
  if linearPath.len > 0: result.image.writeLinear(linearPath)
  if not linearOutput:
    result.image.develop(bloom, film = filmMode, halation = halation,
                         grain = grain, grainSeed = uint32(frame) * 7919'u32,
                         gradeActive = gradeActive, gradeLift = gradeLift,
                         gradeGamma = gradeGamma, gradeGain = gradeGain,
                         gradeContrast = gradeContrast, gradeSaturation = gradeSaturation,
                         bloomThreshold = (if gradeBloomThreshold > 0'f32: gradeBloomThreshold else: 0.95'f32))

proc writeFrame*(frame: RenderedFrame, stem: string, passes = false) =
  if frame.rgb8.len>0:
    if passes:raise newException(ValueError,"Display-only capture has no auxiliary passes")
    checkOutput(writer.saveRgb8(frame.image.width,frame.image.height,frame.rgb8,stem & ".ppm"))
    return
  checkOutput(writer.save(frame.image, stem & ".ppm"))
  if passes:
    checkOutput(writer.saveIds(frame.image, stem & ".ids"))
    checkOutput(writer.saveDepth(frame.image, stem & ".depth"))
    var counts = newSeq[int](frame.names.len+1)
    for label in frame.image.labels: inc counts[label]
    var records = newJArray()
    for i, name in frame.names:
      let span = frame.sources[i]
      records.add %*{"label": i+1, "path": string(name), "pixels": counts[i+1],
                     "file": span.path, "line": span.line, "column": span.column}
    let meta = %*{"tick": int64(frame.tick), "width": frame.image.width, "height": frame.image.height,
                  "backgroundPixels": counts[0], "triangles": frame.faces, "pieces": records}
    if frame.cameraCue.len > 0: meta["cameraCue"] = %frame.cameraCue
    if frame.dynamics.len > 0:
      var reports = newJArray()
      for d in frame.dynamics:
        let m = d.metrics
        var strain = newJObject()
        for kind in LinkKind:
          strain[$kind] = %*{"maxExtension": m.stretchByKind[kind],
                              "maxCompression": m.compressionByKind[kind]}
        reports.add %*{"name": d.name, "solver": d.solver, "stepTicks": d.stepTicks,
          "iterations": d.iterations, "particles": m.particles, "links": m.links,
          "triangles": m.triangles, "contacts": m.contacts, "maxSpeedMps": m.maxSpeed,
          "maxPenetrationM": m.maxPenetration, "maxPinErrorM": m.maxPinError,
          "worstLink": m.worstLink, "strain": strain}
      meta["dynamics"] = reports
    checkOutput(writer.writeTextFileAtomic(stem & ".json", $meta & "\n"))

proc runFilm*[T](shot: T, args: seq[string]) =
  ## A uniform CLI for any shot. Frame indices are half-open.
  mixin expose
  let passes = args.len > 7 and "--passes" in args[7..^1]
  let linear = args.len > 7 and "--linear" in args[7..^1]
  if args.len != 7 + ord(passes) + ord(linear):
    quit "usage: shot directory first endExclusive width spp workers slices [--passes] [--linear]", 2
  let first = parseInt(args[1])
  let stop = parseInt(args[2])
  if first < 0 or stop <= first: quit "Expected a nonempty, nonnegative frame range", 2
  let cfg = take(parseInt(args[3]), parseInt(args[4]), parseInt(args[5]), parseInt(args[6]))
  createDir(args[0])
  for frame in first..<stop:
    let start = getMonoTime()
    let stem = args[0] / align($frame, 4, '0')
    let img = shot.expose(frame, cfg, linearPath = (if linear: stem & ".lin" else: ""))
    img.writeFrame(stem, passes)
    echo frame, " ", img.names.len, " parts ", img.faces, " triangles ", (getMonoTime()-start).inMilliseconds, " ms"


proc film*(shot: Composition, args = commandLineParams()) =
  runFilm(shot,args)
