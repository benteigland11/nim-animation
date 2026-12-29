## Optional Open Image Denoise 2 filter. Import only on a finishing machine.
## Uses the C ABI at https://www.openimagedenoise.org/documentation.html
import ./director

{.push dynlib:"libOpenImageDenoise.so.2",cdecl,importc.}
proc oidnNewDevice(kind:cint):pointer
proc oidnCommitDevice(device:pointer)
proc oidnGetDeviceError(device:pointer,message:ptr cstring):cint
proc oidnReleaseDevice(device:pointer)
proc oidnNewFilter(device:pointer,kind:cstring):pointer
proc oidnSetSharedFilterImage(filter:pointer,name:cstring,data:pointer,format:cint,
  width,height,offset,pixelStride,rowStride:csize_t)
proc oidnSetFilterBool(filter:pointer,name:cstring,value:bool)
proc oidnCommitFilter(filter:pointer)
proc oidnExecuteFilter(filter:pointer)
proc oidnReleaseFilter(filter:pointer)
{.pop.}

proc check(device:pointer) =
  var message:cstring
  if oidnGetDeviceError(device,addr message)!=0:
    raise newException(IOError,"OIDN: " & $message)

proc denoise*(image:var Image,guides:Guides) =
  ## Process linear HDR before bloom and display mapping. Leave alpha and IDs intact.
  let w = image.width.int
  let h = image.height.int
  if w<=0 or h<=0 or image.rgba.len!=w*h or guides.albedo.len!=w*h or guides.normal.len!=w*h:
    raise newException(ValueError,"Expected a matching image and guides")
  const cpu = 1
  const float3 = 3
  let device = oidnNewDevice(cpu)
  if device==nil: check(nil); raise newException(IOError,"OIDN device unavailable")
  defer: oidnReleaseDevice(device)
  oidnCommitDevice(device)
  check(device)
  let filter = oidnNewFilter(device,"RT")
  if filter==nil: check(device); raise newException(IOError,"OIDN filter unavailable")
  defer: oidnReleaseFilter(filter)
  template bindImage(name:cstring,buf:untyped) =
    oidnSetSharedFilterImage(filter,name,unsafeAddr buf[0],float3,w.csize_t,h.csize_t,0,
      sizeof(buf[0]).csize_t,0)
  bindImage("color",image.rgba)
  bindImage("albedo",guides.albedo)
  bindImage("normal",guides.normal)
  var output = newSeq[Vec3](w*h)
  bindImage("output",output)
  oidnSetFilterBool(filter,"hdr",true)
  oidnCommitFilter(filter)
  check(device)
  oidnExecuteFilter(filter)
  check(device)
  for i,c in output:
    if not isFinite(c): raise newException(ValueError,"Nonfinite OIDN output")
    for j in 0..2: image.rgba[i][j]=max(c[j],0'f32)

func cinematic*(settings: Take): Take =
  ## Denoise the integrated 2x capture, then resolve in linear light before film.
  ## Requires mesh lighting and OIDN. Samples are per high-resolution pixel.
  settings.supersampled(denoise)

when not defined(sculptProduction):
  # Development only. HIP devices require actual device buffers. A pointer to
  # a Nim sequence is host memory, even on a machine with unified addressing.
  {.push dynlib:"libOpenImageDenoise.so.2",cdecl,importc.}
  proc oidnGetNumPhysicalDevices():cint
  proc oidnGetPhysicalDeviceInt(id:cint,key:cstring):cint
  proc oidnSetFilterInt(filter:pointer,key:cstring,value:cint)
  proc oidnGetPhysicalDeviceString(id:cint,key:cstring):cstring
  proc oidnNewDeviceByID(id:cint):pointer
  proc oidnNewBufferWithStorage(device:pointer,bytes:csize_t,storage:cint):pointer
  proc oidnWriteBuffer(buffer:pointer,offset,bytes:csize_t,data:pointer)
  proc oidnReadBuffer(buffer:pointer,offset,bytes:csize_t,data:pointer)
  proc oidnGetBufferData(buffer:pointer):pointer
  proc oidnReleaseBuffer(buffer:pointer)
  proc oidnSetFilterImage(filter:pointer,key:cstring,buffer:pointer,format:cint,
                          w,h,offset,pixelStride,rowStride:csize_t)
  {.pop.}

  type HipState = object
    device,filter:pointer
    buffers:array[4,pointer]
    width,height,budgetMB:int

  proc clearFilter(state:var HipState) =
    if state.filter!=nil:
      oidnReleaseFilter(state.filter)
      state.filter=nil
    for b in state.buffers.mitems:
      if b!=nil:
        oidnReleaseBuffer(b)
        b=nil
    state.width=0

  proc `=destroy`(state:var HipState) =
    state.clearFilter()
    if state.device!=nil:oidnReleaseDevice(state.device)

  func sharedImageBytes*(w,h:int):int =
    # Keep even small tiles out of the HIP suballocation pool. GL imports
    # whole objects and cannot infer a pooled image's offset from its FD.
    max(2*1024*1024,((w*h*sizeof(Vec4)+65535) div 65536)*65536)

  func hipTileBudgetMB*(w,h:int,available:uint64):int =
    ## OIDN RT with HDR and two guides measured about 288 bytes per pixel.
    ## Allow alignment overhead. Leave two thirds of the reported free
    ## budget for the scene, history and acceleration structures.
    const gib=1'u64 shl 30
    let estimate=uint64(w)*uint64(h)*304
    if available>=9*gib and estimate>2*gib and estimate<=3*gib:3072 else:0

  proc configure(state:var HipState,w,h:int,shared=false,budgetMB=0) =
    if state.width==w and state.height==h:return
    state.clearFilter()
    const float3=3
    const deviceStorage=2
    state.filter=oidnNewFilter(state.device,"RT")
    if state.filter==nil:
      check(state.device)
      raise newException(IOError,"HIP RT filter unavailable")
    for i,key in ["color","albedo","normal","output"]:
      let stride=if shared or i==0:sizeof(Vec4) else:sizeof(Vec3)
      let bytes=if shared:sharedImageBytes(w,h) else:w*h*stride
      let b=oidnNewBufferWithStorage(state.device,csize_t(bytes),deviceStorage)
      if b==nil:
        check(state.device)
        raise newException(IOError,"Cannot allocate HIP image")
      state.buffers[i]=b
      oidnSetFilterImage(state.filter,key.cstring,b,float3,w.csize_t,h.csize_t,0,stride.csize_t,0)
    oidnSetFilterBool(state.filter,"hdr",true)
    if budgetMB>0:oidnSetFilterInt(state.filter,"maxMemoryMB",budgetMB.cint)
    oidnCommitFilter(state.filter)
    var message:cstring
    let status=oidnGetDeviceError(state.device,addr message)
    if status==4 and budgetMB>0: # OIDN_ERROR_OUT_OF_MEMORY
      # Another job may have started after the device budget query.
      state.configure(w,h,shared,0)
      return
    if status!=0:raise newException(IOError,"OIDN: " & $message)
    state.budgetMB=budgetMB
    state.width=w
    state.height=h

  proc openHip(model:string):ref HipState =
    ## Match the physical card by model. OIDN and EGL indices differ. Keep
    ## this closure for the take to reuse the network and device allocations.
    const hip=4
    var state:ref HipState
    new state
    for id in 0.cint..<oidnGetNumPhysicalDevices():
      if oidnGetPhysicalDeviceInt(id,"type")==hip and $oidnGetPhysicalDeviceString(id,"name")==model:
        state.device=oidnNewDeviceByID(id)
        break
    if state.device==nil:
      check(nil)
      raise newException(IOError,"No OIDN HIP device named " & model & ". Check the OIDN HIP plugin and GPU access.")
    oidnCommitDevice(state.device)
    check(state.device)
    result=state

  when defined(animWithGl):
    type SharedHip* = ref HipState

    proc sharedImages*(state:var SharedHip,model:string,w,h:int,available=0'u64):array[4,pointer] =
      if state==nil:state=openHip(model)
      state[].configure(w,h,true,hipTileBudgetMB(w,h,available))
      for i,b in state.buffers:
        result[i]=oidnGetBufferData(b)
        if result[i]==nil:raise newException(IOError,"Inaccessible HIP buffer")

    func filterBudgetMB*(state:SharedHip):int = state.budgetMB

    proc checkShared*(state:SharedHip) =
      # The importer writes distinct markers before the first render. Verify
      # that all four GL allocations really alias the intended OIDN buffers.
      for i,b in state.buffers:
        var marker:uint32
        oidnReadBuffer(b,0,4,addr marker)
        check(state.device)
        if marker!=0x53500000'u32+i.uint32:
          raise newException(IOError,"GPU buffer sharing failed validation for image " & $i & " at " & $state.width & "x" & $state.height)

    proc filterShared*(state:SharedHip) =
      oidnExecuteFilter(state.filter)
      check(state.device)

  proc newHipFilter(model:string):LinearFinish =
    let state=openHip(model)
    result=proc(image:var Image,guides:Guides) =
      let w=image.width.int
      let h=image.height.int
      let count=w*h
      if w<=0 or h<=0 or image.rgba.len!=count or guides.albedo.len!=count or guides.normal.len!=count:
        raise newException(ValueError,"Expected a matching image and guides")
      state[].configure(w,h)
      template upload(slot:int,data:untyped) =
        oidnWriteBuffer(state.buffers[slot],0,csize_t(count*sizeof(data[0])),unsafeAddr data[0])
      upload(0,image.rgba)
      upload(1,guides.albedo)
      upload(2,guides.normal)
      oidnExecuteFilter(state.filter)
      check(state.device)
      var output=newSeq[Vec3](count)
      oidnReadBuffer(state.buffers[3],0,csize_t(count*sizeof(Vec3)),addr output[0])
      check(state.device)
      for i,c in output:
        if not isFinite(c):raise newException(ValueError,"Nonfinite HIP output")
        for k in 0..2:image.rgba[i][k]=max(c[k],0'f32)


proc hipDenoise*(model:string):LinearFinish =
  ## A persistent OIDN RT filter on a specific HIP device, selected by name.
  when defined(sculptProduction):
    raise newException(IOError,"Use the development channel for HIP denoising")
  else:newHipFilter(model)
