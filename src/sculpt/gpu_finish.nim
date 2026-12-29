## Included by gpu_trace. The host describes one completed exposure.
## Device history is private to this context, with continuity owned by the
## same Stabilizer as the CPU renderer.
type
  FinishParams = object
    dims,film:array[4,uint32]
    grade,eye,fwd,rightAxis,up,oldEye,oldFwd,oldRight,oldUp,lens:Vec4
  MotionRow = object
    x,y,z:Vec4
    previous:array[4,uint32]

static:
  doAssert sizeof(MotionRow)==64
  doAssert ord(fmAcesLegacy)==0 and ord(fmAgXPunchy)==2

func blurWeights():string {.compileTime.} =
  result="const int radii[3]=int[3](1,3,8);\nconst float taps[51]=float[51]("
  var coefficients:seq[string]
  for radius in [1,3,8]:
    var norm=0'f32
    var row:array[17,float32]
    for k in 0..2*radius:
      let d=k.float32/radius.float32
      row[k]=exp(-0.5'f32*d*d)
      norm+=row[k]*(if k==0:1'f32 else:2'f32)
    for value in row:coefficients.add formatFloat(value/norm,ffScientific,9)
  result.add coefficients.join(",") & ");\n"

from ../output/api import srgbByteStarts

func srgbThresholds():string {.compileTime.} =
  result="const uint srgbStart[256]=uint[256](0u"
  for code in 1..255:result.add "," & $srgbByteStarts[code] & "u"
  result.add ");\n"

const lightDefine=when gpuRayQueries:"#define LIGHT_VARIANCE\n" else:""
const finishSource="#version 430 core\n" & lightDefine & "layout(std430,binding=0) buffer Settings {\n" &
  transportFields(FinishParams()) & "};\n" & blurWeights() & srgbThresholds() & staticRead("finish.glsl")

proc sculpt_finish_close(pt:ptr CSculptGpuPt,ledger:ptr CSculptGpuLedger) {.importc,cdecl.}
proc sculpt_finish_open(pt:ptr CSculptGpuPt,src:cstring,ptrs:ptr pointer,bytes:int64,
    ledger:ptr CSculptGpuLedger,err:cstring,cap:cint):cint {.importc,cdecl.}
proc sculpt_finish_read(pt:ptr CSculptGpuPt,w,h:cint,settings:pointer,size:cint,
    poses:pointer,length:cint,scale,feedback,glow,film:cint,linear,output:pointer,bytes:uint64,ms:ptr cdouble,
    err:cstring,cap:cint):cint {.importc,cdecl.}

when gpuRayQueries:
  from std/os import getEnv

proc prepareFinish(pt:var GpuPathTracer,w,h:int) =
  if pt.finishWidth==w and pt.finishHeight==h:return
  # Detach GL from the old allocations before HIP reconfigures the filter.
  var err=newString(2048)
  when gpuRayQueries:
    if sculpt_ray_images(pt.rayState,nil,0,err.cstring,2048)!=0:
      raise newException(IOError,$err.cstring)
  sculpt_finish_close(addr pt.raw,addr pt.rawLedger)
  pt.finishWidth=0
  pt.owner=nil
  let bytes=int64(w)*h*16
  if 3*bytes>pt.device.maxSsboBytes:
    raise newException(ValueError,"Temporal history exceeds GPU storage block limit")
  let model=pt.device.renderer.split(" (",1)[0]
  var available=0'u64
  when gpuRayQueries:
    if getEnv("SCULPT_HIP_MEMORY")!="default":
      available=sculpt_ray_headroom(pt.rayState)
  var ptrs=pt.hip.sharedImages(model,w,h,available)
  let rc=sculpt_finish_open(addr pt.raw,finishSource.cstring,addr ptrs[0],
            sharedImageBytes(w,h),addr pt.rawLedger,err.cstring,2048)
  pt.ledger=cast[GpuPtLedger](pt.rawLedger)
  if rc!=0:raise newException(IOError,"GPU finishing setup failed: " & $err.cstring)
  pt.hip.checkShared()
  when gpuRayQueries:
    if sculpt_ray_images(pt.rayState,addr ptrs[0],sharedImageBytes(w,h).uint64,err.cstring,2048)!=0:
      raise newException(IOError,"Vulkan film import failed: " & $err.cstring)
  pt.finishWidth=w
  pt.finishHeight=h

proc finishExposure(pt:var GpuPathTracer,scene:Sculpture,sky:Studio,request:DeviceFrame,
                    image:var Image,timing:var GpuPtTiming,feedback:uint32) =
  let w=image.width.int
  let h=image.height.int
  timing.hipBudgetMB=pt.hip.filterBudgetMB
  let start=getMonoTime()
  pt.hip.filterShared()
  timing.hipMs=float64((getMonoTime()-start).inMicroseconds)/1000
  let scale=if request.doubleSensor:2 else:1
  let current=captureSceneState(scene,w*scale,h*scale)
  let history=request.history
  let info=history.deviceHistory(pt.owner,request.frame,request.cut)
  let reuse=info.reuse and info.limit>1 and pt.previous.valid and current.valid
  let matches=if reuse:matchPieces(current,pt.previous) else: @[]
  var rows=newSeq[MotionRow](max(1,matches.len))
  for i,m in matches:
    let c=m.transform.cols
    template row(k:int):Vec4=[c[0][k],c[1][k],c[2][k],c[3][k]]
    rows[i]=MotionRow(x:row(0),y:row(1),z:row(2),previous:[m.previousLabel,0,0,0])
  template lane(v:untyped,s:float32):Vec4=[v.x,v.y,v.z,s]
  let past=pt.previous
  # Signed circle of confusion radius in delivery pixels = A/z - B.
  # Use the same focus fallback as the tracer. Save the previous optics
  # separately so a rack focus can invalidate history even with a locked camera.
  let focal=if sky.focus>0:sky.focus else:length(scene.camera.eye-scene.camera.target)
  let pupil=if sky.stratifyLens and current.valid:sky.aperture*h.float32/(2*current.scale) else:0'f32
  let optics=[pupil,pupil/max(focal,1e-4'f32)]
  var params=FinishParams(
    lens:[optics[0],optics[1],pt.previousLens[0],pt.previousLens[1]],
    dims:[(w*scale).uint32,(h*scale).uint32,(if reuse:info.limit.uint32 else:1'u32),matches.len.uint32],
    film:[sky.film.uint32,request.frame.uint32*7919'u32,0,scale.uint32],
    grade:[sky.bloom,sky.halation,sky.grain,feedback.float32],
    eye:lane(current.camera.eye,current.scale),fwd:lane(current.basis.forward,current.ratio),
    rightAxis:lane(current.basis.right,0),up:lane(current.basis.correctedUp,info.gamma),
    oldEye:lane(past.camera.eye,past.scale),oldFwd:lane(past.basis.forward,past.camera.nearM),
    oldRight:lane(past.basis.right,past.camera.farM),oldUp:lane(past.basis.correctedUp,0))
  var linear=Image(width:w.int32,height:h.int32)
  var dst:pointer
  if request.linearPath.len>0 and not request.linearOutput:
    linear.rgba.setLen(w*h)
    dst=addr linear.rgba[0]
  var err=newString(2048)
  # A failure after dispatch must never authorize reuse of a partially
  # written buffer. A fresh owner also isolates interleaved stabilizers.
  pt.owner=nil
  let packed=request.rgb8!=nil and not request.linearOutput and request.linearPath.len==0
  let pixels=if packed:cast[pointer](addr request.rgb8[][0]) else:cast[pointer](addr image.rgba[0])
  let film=if packed:2.cint else:cint(not request.linearOutput)
  if sculpt_finish_read(addr pt.raw,w.cint,h.cint,addr params,sizeof(params).cint,
      addr rows[0],cint(rows.len*sizeof(MotionRow)),scale.cint,feedback.cint,
      cint(not request.linearOutput and (sky.bloom>0 or sky.halation>0)),
      film,dst,pixels,uint64(if packed:request.rgb8[].len else:image.rgba.len*sizeof(Vec4)),
      addr timing.finishMs,err.cstring,2048)!=0:
    raise newException(IOError,$err.cstring)
  if request.linearPath.len>0:
    if request.linearOutput:image.writeLinear(request.linearPath)
    else:linear.writeLinear(request.linearPath)
  if history!=nil:
    new pt.owner
    history.commitHistory(pt.owner,request.frame,request.cut)
    pt.previous=current
    pt.previousLens=optics
  timing.historyReused=reuse
  pt.feedbackReady=feedback!=0
