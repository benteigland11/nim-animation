## Included by gpu_trace. The host describes one completed exposure.
## Device history is private to this context, with continuity owned by the
## same Stabilizer as the CPU renderer.
type
  FinishParams = object
    dims,film:array[4,uint32]
    grade,eye,fwd,rightAxis,up,oldEye,oldFwd,oldRight,oldUp,lens:Vec4
    gradeLiftActive,gradeInvGammaContrast,gradeGainSat,gradeExtra:Vec4
  MotionRow = object
    x,y,z:Vec4
    previous:array[4,uint32]

static:
  doAssert sizeof(MotionRow)==64
  doAssert ord(fmAcesLegacy)==0 and ord(fmAgXPunchy)==2

func blurWeights():string {.compileTime.} =
  ## The same glow filter as `develop`, baked into the shader.
  const wide=8*glowReach+1
  var coefficients:seq[string]
  for radius in [1,3,8]:
    for value in glowTaps(radius):coefficients.add formatFloat(value,ffScientific,9)
  let limit=if glowLimit==Inf.float32:"1e38" else:formatFloat(glowLimit,ffScientific,9)
  result="const int radii[3]=int[3](1,3,8);\nconst int glowReach=" & $glowReach & ",glowWide=" & $wide &
    ";\nconst float glowLimit=" & limit & ";\nconst float taps[" & $(3*wide) & "]=float[" & $(3*wide) & "](" &
    coefficients.join(",") & ");\n"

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

proc sculpt_finish_gather(pt:ptr CSculptGpuPt,src:cstring,pixels:int64,slice,slices,middle:cint,
    ledger:ptr CSculptGpuLedger,err:cstring,cap:cint):cint {.importc,cdecl.}
proc sculpt_finish_paint(pt:ptr CSculptGpuPt,w,h,glow,film:cint,linear:pointer,first,rows:cint,
    output:pointer,bytes:uint64,ms:ptr cdouble,err:cstring,cap:cint):cint {.importc,cdecl.}

when gpuRayQueries:
  from std/os import getEnv

const gatherSource="""#version 430 core
// The light of an exposure is the mean of its shutter slices. The first slice
// is stored, the rest are added, and the last leaves the mean in the images.
layout(local_size_x=128) in;
layout(location=0) uniform ivec4 step; // pixels, first pixel, slice, slices
layout(std430,binding=0) buffer Sum { vec4 sum[]; };
layout(std430,binding=5) buffer Colour { vec4 colour[]; };
layout(std430,binding=6) buffer Dye { vec4 dye[]; };
layout(std430,binding=7) buffer Normals { vec4 normals[]; };
void main() {
  int i=step.y+int(gl_GlobalInvocationID.x);
  if (i>=step.x) return;
  vec4 a=colour[i],b=dye[i],c=normals[i];
  if (step.z>0) {a+=sum[3*i];b+=sum[3*i+1];c+=sum[3*i+2];}
  if (step.z<step.w-1) {sum[3*i]=a;sum[3*i+1]=b;sum[3*i+2]=c;return;}
  float n=float(step.w);
  colour[i]=a/n;dye[i]=b/n;normals[i]=c/n;
}
"""

func filmLook(sky:Studio):FilmLook =
  let invG = if sky.gradeActive:
      [1'f32 / max((if sky.gradeGamma[0] > 0'f32: sky.gradeGamma[0] else: 1'f32), 0.05'f32),
       1'f32 / max((if sky.gradeGamma[1] > 0'f32: sky.gradeGamma[1] else: 1'f32), 0.05'f32),
       1'f32 / max((if sky.gradeGamma[2] > 0'f32: sky.gradeGamma[2] else: 1'f32), 0.05'f32)]
    else: [1'f32, 1'f32, 1'f32]
  let gGain = if sky.gradeActive: sky.gradeGain else: [1'f32, 1'f32, 1'f32]
  let gContrast = if sky.gradeActive and sky.gradeContrast > 0'f32: sky.gradeContrast else: 1'f32
  let gSat = if sky.gradeActive and sky.gradeSaturation >= 0'f32: sky.gradeSaturation else: 1'f32
  let bThresh = if sky.gradeBloomThreshold > 0'f32: sky.gradeBloomThreshold else: 0.95'f32
  FilmLook(film:sky.film.uint32,bloom:sky.bloom,halation:sky.halation,grain:sky.grain,
           focus:sky.focus,aperture:sky.aperture,stratified:sky.stratifyLens,
           gradeActive:sky.gradeActive,gradeLift:sky.gradeLift,gradeInvGamma:invG,
           gradeGain:gGain,gradeContrast:gContrast,gradeSaturation:gSat,bloomThreshold:bThresh)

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

proc gatherSlice(pt:var GpuPathTracer,scene:Sculpture,sky:Studio,request:DeviceFrame,pixels:int) =
  ## Labels, depth, lens and grade come from the middle slice, as in `expose`.
  let middle=request.slices div 2
  if request.slice==middle:
    pt.middleLook=sky.filmLook
  var err=newString(2048)
  let rc=sculpt_finish_gather(addr pt.raw,gatherSource.cstring,pixels,request.slice.cint,request.slices.cint,
    middle.cint,addr pt.rawLedger,err.cstring,2048)
  pt.ledger=cast[GpuPtLedger](pt.rawLedger)
  if rc!=0:raise newException(IOError,"Shutter exposure failed: " & $err.cstring)

proc recogniseScene(pt:var GpuPathTracer,scene:Sculpture,request:DeviceFrame,slices:int) =
  ## What finishing needs to know about the pieces, found while the card is still tracing:
  ## where the middle of the exposure has them, and where each was in the last frame.
  let slice=if slices>1:request.slice else:0
  if slice==slices div 2:pt.middle=captureSceneState(scene,pt.finishWidth,pt.finishHeight)
  if slice==slices-1:
    pt.matches=if request.history!=nil and pt.previous.valid and pt.middle.valid:matchPieces(pt.middle,pt.previous)
               else: @[]

proc finishExposure(pt:var GpuPathTracer,current:PrevSceneState,sky:FilmLook,request:DeviceFrame,
                    image:var Image,timing:var GpuPtTiming,feedback:uint32) =
  let w=image.width.int
  let h=image.height.int
  timing.hipBudgetMB=pt.hip.filterBudgetMB
  let start=getMonoTime()
  pt.hip.filterShared()
  timing.hipMs=float64((getMonoTime()-start).inMicroseconds)/1000
  let scale=if request.doubleSensor:2 else:1
  let history=request.history
  let info=history.deviceHistory(pt.owner,request.frame,request.cut)
  let reuse=info.reuse and info.limit>1 and pt.previous.valid and current.valid
  let matches=if reuse:move(pt.matches) else: @[]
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
  let focal=if sky.focus>0:sky.focus else:length(current.camera.eye-current.camera.target)
  let pupil=if sky.stratified and current.valid:sky.aperture*h.float32/(2*current.scale) else:0'f32
  let optics=[pupil,pupil/max(focal,1e-4'f32)]
  var params=FinishParams(
    lens:[optics[0],optics[1],pt.previousLens[0],pt.previousLens[1]],
    dims:[(w*scale).uint32,(h*scale).uint32,(if reuse:info.limit.uint32 else:1'u32),matches.len.uint32],
    film:[sky.film,request.frame.uint32*7919'u32,0,scale.uint32],
    grade:[sky.bloom,sky.halation,sky.grain,feedback.float32],
    eye:lane(current.camera.eye,current.scale),fwd:lane(current.basis.forward,current.ratio),
    rightAxis:lane(current.basis.right,0),up:lane(current.basis.correctedUp,info.gamma),
    oldEye:lane(past.camera.eye,past.scale),oldFwd:lane(past.basis.forward,past.camera.nearM),
    oldRight:lane(past.basis.right,past.camera.farM),oldUp:lane(past.basis.correctedUp,0),
    gradeLiftActive:[sky.gradeLift[0],sky.gradeLift[1],sky.gradeLift[2],(if sky.gradeActive:1'f32 else:0'f32)],
    gradeInvGammaContrast:[sky.gradeInvGamma[0],sky.gradeInvGamma[1],sky.gradeInvGamma[2],sky.gradeContrast],
    gradeGainSat:[sky.gradeGain[0],sky.gradeGain[1],sky.gradeGain[2],sky.gradeSaturation],
    gradeExtra:[(if sky.bloomThreshold>0'f32:sky.bloomThreshold else:0.95'f32),0'f32,0'f32,0'f32])
  var linear=Image(width:w.int32,height:h.int32)
  var dst:pointer
  let glow=sky.bloom>0 or sky.halation>0
  let paint=request.overlay!=nil
  if request.linearPath.len>0 and not request.linearOutput and not paint:
    linear.rgba.setLen(w*h)
    dst=addr linear.rgba[0]
  var err=newString(2048)
  # A failure after dispatch must never authorize reuse of a partially
  # written buffer. A fresh owner also isolates interleaved stabilizers.
  pt.owner=nil
  let packed=request.rgb8!=nil and not request.linearOutput and request.linearPath.len==0
  let pixels=if packed:cast[pointer](addr request.rgb8[][0]) else:cast[pointer](addr image.rgba[0])
  let bytes=uint64(if packed:request.rgb8[].len else:image.rgba.len*sizeof(Vec4))
  let film=if packed:2.cint else:cint(not request.linearOutput)
  if paint and pt.canvas.rgba.len!=w*h:
    pt.canvas=Image(width:w.int32,height:h.int32,rgba:newSeq[Vec4](w*h),depthM:newSeq[float32](w*h),labels:newSeq[uint32](w*h))
  if sculpt_finish_read(addr pt.raw,w.cint,h.cint,addr params,sizeof(params).cint,
      addr rows[0],cint(rows.len*sizeof(MotionRow)),scale.cint,feedback.cint,
      cint(not request.linearOutput and not paint and glow),
      (if paint:0.cint else:film),dst,(if paint:cast[pointer](addr pt.canvas.rgba[0]) else:pixels),
      (if paint:uint64(w*h*sizeof(Vec4)) else:bytes),
      addr timing.finishMs,err.cstring,2048)!=0:
    raise newException(IOError,$err.cstring)
  if paint:
    # Light too fine to trace goes on the clean picture, so it blooms with the rest.
    let start=getMonoTime()
    template read(slot:int,data:untyped) =
      if sculpt_gpu_readback_ssbo(addr pt.raw,slot.int32,addr data[0],int64(w*h*4),err.cstring,2048)!=0:
        raise newException(IOError,"Overlay readback failed: " & $err.cstring)
    read(8,pt.canvas.depthM)
    read(9,pt.canvas.labels)
    request.overlay(pt.canvas)
    if pt.canvas.width!=w.int32 or pt.canvas.height!=h.int32 or pt.canvas.rgba.len!=w*h:
      raise newException(ValueError,"An overlay may not resize the picture")
    timing.imageReadbackBytes+=w*h*24
    if request.linearPath.len>0:pt.canvas.writeLinear(request.linearPath)
    if not packed:
      image.depthM=pt.canvas.depthM
      image.labels=pt.canvas.labels
    if request.linearOutput:image.rgba=pt.canvas.rgba
    else:
      var ms:cdouble
      if sculpt_finish_paint(addr pt.raw,w.cint,h.cint,glow.cint,film,addr pt.canvas.rgba[0],0,h.cint,
          pixels,bytes,addr ms,err.cstring,2048)!=0:
        raise newException(IOError,$err.cstring)
      timing.finishMs+=ms
    timing.overlayMs=float64((getMonoTime()-start).inMicroseconds)/1000
  elif request.linearPath.len>0:
    if request.linearOutput:image.writeLinear(request.linearPath)
    else:linear.writeLinear(request.linearPath)
  if history!=nil:
    new pt.owner
    history.commitHistory(pt.owner,request.frame,request.cut)
    pt.previous=current
    pt.previousLens=optics
  timing.historyReused=reuse
  pt.feedbackReady=feedback!=0
