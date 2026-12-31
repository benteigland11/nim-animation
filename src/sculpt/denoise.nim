## Optional Open Image Denoise 2 filter. Import only on a finishing machine.
## Uses the C ABI at https://www.openimagedenoise.org/documentation.html
import std/[algorithm, dynlib, locks, os, strutils]
import ./director
when defined(macosx):
  import ./maclibs

const
  OidnLibNames = when defined(macosx): ["libOpenImageDenoise.2.dylib", "libOpenImageDenoise.dylib"]
                 else: ["libOpenImageDenoise.so.2", "libOpenImageDenoise.so"]
  ## OIDN's own numbers for the kind of card, and for memory it can share with the renderer.
  ## A Mac has one memory, which both processors see.
  cardKind = when defined(macosx): 5 else: 4       # Metal, HIP
  cardStorage = when defined(macosx): 1 else: 2    # host, device
  cardModule = when defined(macosx): "libOpenImageDenoise_device_metal" else: "libOpenImageDenoise_device_hip.so"
  RepoBuildDir = currentSourcePath().parentDir().parentDir().parentDir() / "build"

type
  OidnNewDeviceFn = proc(kind: cint): pointer {.cdecl, gcsafe, raises: [].}
  OidnCommitDeviceFn = proc(device: pointer) {.cdecl, gcsafe, raises: [].}
  OidnGetDeviceErrorFn = proc(device: pointer, message: ptr cstring): cint {.cdecl, gcsafe, raises: [].}
  OidnReleaseDeviceFn = proc(device: pointer) {.cdecl, gcsafe, raises: [].}
  OidnNewFilterFn = proc(device: pointer, kind: cstring): pointer {.cdecl, gcsafe, raises: [].}
  OidnSetSharedFilterImageFn = proc(filter: pointer, name: cstring, data: pointer, format: cint,
    width, height, offset, pixelStride, rowStride: csize_t) {.cdecl, gcsafe, raises: [].}
  OidnSetFilterBoolFn = proc(filter: pointer, name: cstring, value: bool) {.cdecl, gcsafe, raises: [].}
  OidnCommitFilterFn = proc(filter: pointer) {.cdecl, gcsafe, raises: [].}
  OidnExecuteFilterFn = proc(filter: pointer) {.cdecl, gcsafe, raises: [].}
  OidnReleaseFilterFn = proc(filter: pointer) {.cdecl, gcsafe, raises: [].}

  OidnGetNumPhysicalDevicesFn = proc(): cint {.cdecl, gcsafe, raises: [].}
  OidnGetPhysicalDeviceIntFn = proc(id: cint, key: cstring): cint {.cdecl, gcsafe, raises: [].}
  OidnSetFilterIntFn = proc(filter: pointer, key: cstring, value: cint) {.cdecl, gcsafe, raises: [].}
  OidnGetPhysicalDeviceStringFn = proc(id: cint, key: cstring): cstring {.cdecl, gcsafe, raises: [].}
  OidnNewDeviceByIDFn = proc(id: cint): pointer {.cdecl, gcsafe, raises: [].}
  OidnNewBufferWithStorageFn = proc(device: pointer, bytes: csize_t, storage: cint): pointer {.cdecl, gcsafe, raises: [].}
  OidnWriteBufferFn = proc(buffer: pointer, offset, bytes: csize_t, data: pointer) {.cdecl, gcsafe, raises: [].}
  OidnReadBufferFn = proc(buffer: pointer, offset, bytes: csize_t, data: pointer) {.cdecl, gcsafe, raises: [].}
  OidnGetBufferDataFn = proc(buffer: pointer): pointer {.cdecl, gcsafe, raises: [].}
  OidnReleaseBufferFn = proc(buffer: pointer) {.cdecl, gcsafe, raises: [].}
  OidnSetFilterImageFn = proc(filter: pointer, key: cstring, buffer: pointer, format: cint,
    w, h, offset, pixelStride, rowStride: csize_t) {.cdecl, gcsafe, raises: [].}

  OidnApi = object
    handle: LibHandle
    path: string
    newDevice: OidnNewDeviceFn
    commitDevice: OidnCommitDeviceFn
    getDeviceError: OidnGetDeviceErrorFn
    releaseDevice: OidnReleaseDeviceFn
    newFilter: OidnNewFilterFn
    setSharedFilterImage: OidnSetSharedFilterImageFn
    setFilterBool: OidnSetFilterBoolFn
    commitFilter: OidnCommitFilterFn
    executeFilter: OidnExecuteFilterFn
    releaseFilter: OidnReleaseFilterFn
    getNumPhysicalDevices: OidnGetNumPhysicalDevicesFn
    getPhysicalDeviceInt: OidnGetPhysicalDeviceIntFn
    setFilterInt: OidnSetFilterIntFn
    getPhysicalDeviceString: OidnGetPhysicalDeviceStringFn
    newDeviceByID: OidnNewDeviceByIDFn
    newBufferWithStorage: OidnNewBufferWithStorageFn
    writeBuffer: OidnWriteBufferFn
    readBuffer: OidnReadBufferFn
    getBufferData: OidnGetBufferDataFn
    releaseBuffer: OidnReleaseBufferFn
    setFilterImage: OidnSetFilterImageFn

var
  gOidnLock: Lock
  gOidnLoaded = false
  gOidn: OidnApi

initLock(gOidnLock)

proc dirHasHipModule(dir: string): bool =
  if dir.len == 0 or not dirExists(dir):
    return false
  for kind, entry in walkDir(dir):
    if kind in {pcFile, pcLinkToFile}:
      if extractFilename(entry).startsWith(cardModule):
        return true
  false

proc collectLocalOidnDirs(roots: openArray[string]): seq[string] =
  var seen: seq[string]
  var scored: seq[tuple[hasHip: bool, tag: string, dir: string]]
  proc addLibDir(d: string) =
    if not dirExists(d): return
    let norm =
      try: expandFilename(d)
      except OSError: normalizedPath(d)
    if norm in seen: return
    seen.add norm
    let parentTag = extractFilename(parentDir(norm))
    scored.add (dirHasHipModule(norm), parentTag, norm)

  for root in roots:
    if root.len == 0: continue
    let buildDir =
      if extractFilename(root) == "build": root
      else: root / "build"
    if not dirExists(buildDir): continue
    for kind, entry in walkDir(buildDir):
      if kind in {pcDir, pcLinkToDir}:
        let base = extractFilename(entry)
        if base.startsWith("oidn-"):
          addLibDir(entry / "lib")

  scored.sort(proc(a, b: tuple[hasHip: bool, tag: string, dir: string]): int =
    if a.hasHip != b.hasHip:
      return if a.hasHip: -1 else: 1
    cmp(b.tag, a.tag)
  )
  for item in scored:
    result.add item.dir

proc oidnLibraryCandidates*(
    searchRoots: openArray[string] = @[],
    ldLibraryPath = getEnv("LD_LIBRARY_PATH")
): seq[string] =
  ## Return ordered candidate paths/sonames for `libOpenImageDenoise.so.2`:
  ## 1. Explicit `LD_LIBRARY_PATH` overrides that actually contain `libOpenImageDenoise.so*`
  ## 2. Repo-local `build/oidn-*/lib` directories (preferring builds with HIP module & newer versions)
  ## 3. Standard system dynamic-loader sonames (`libOpenImageDenoise.so.2`, `libOpenImageDenoise.so`)
  template pushUnique(p: string) =
    if p.len > 0 and p notin result:
      result.add p

  # 1. Respect explicit LD_LIBRARY_PATH overrides first for 100% backward compatibility.
  if ldLibraryPath.len > 0:
    for rawDir in ldLibraryPath.split(PathSep):
      let d = rawDir.strip()
      if d.len == 0 or not dirExists(d): continue
      for name in OidnLibNames:
        let p = d / name
        if fileExists(p):
          let norm = try: expandFilename(p) except OSError: normalizedPath(p)
          pushUnique(norm)

  # 2. Auto-probe repo-local build/oidn-*/lib directories.
  var roots: seq[string]
  if searchRoots.len > 0:
    for r in searchRoots:
      if r.len > 0 and r notin roots:
        roots.add r
  else:
    proc addAncestors(startDir: string) =
      var cur = startDir
      for _ in 0 .. 4:
        if cur.len == 0: break
        if cur notin roots:
          roots.add cur
        let p = parentDir(cur)
        if p == cur: break
        cur = p
    try: addAncestors(getCurrentDir()) except OSError: discard
    try: addAncestors(getAppDir()) except OSError: discard
    if RepoBuildDir notin roots:
      roots.add RepoBuildDir

  for libDir in collectLocalOidnDirs(roots):
    for name in OidnLibNames:
      let p = libDir / name
      if fileExists(p):
        pushUnique(p)

  when defined(macosx):
    for folder in macLibraryFolders():
      for name in OidnLibNames:
        if fileExists(folder / name): pushUnique(folder / name)

  # 3. Standard system paths via dlopen search.
  for name in OidnLibNames:
    pushUnique(name)

proc findOidnLibrary*(
    searchRoots: openArray[string] = @[],
    ldLibraryPath = getEnv("LD_LIBRARY_PATH")
): string =
  ## Return the highest-priority OIDN shared library path or system soname.
  let cands = oidnLibraryCandidates(searchRoots, ldLibraryPath)
  if cands.len > 0: cands[0] else: OidnLibNames[0]

proc oidnHasHipModule*(libPath = ""): bool =
  ## Return true when a sibling `libOpenImageDenoise_device_hip.so*` exists alongside `libPath`
  ## (or alongside the loaded/resolved OIDN library when `libPath` is empty).
  let p =
    if libPath.len > 0: libPath
    elif gOidnLoaded and gOidn.path.len > 0: gOidn.path
    else: findOidnLibrary()
  let d = parentDir(p)
  d.len > 0 and dirHasHipModule(d)

proc loadOidnFrom(cand: string, api: var OidnApi): bool =
  let lib = loadLib(cand)
  if lib == nil:
    return false
  template bindSymReq(field, symName, fnType: untyped) =
    let s = lib.symAddr(symName)
    if s == nil:
      unloadLib(lib)
      return false
    api.field = cast[fnType](s)

  template bindSymOpt(field, symName, fnType: untyped) =
    let s = lib.symAddr(symName)
    if s != nil:
      api.field = cast[fnType](s)

  api = OidnApi(handle: lib, path: cand)
  bindSymReq(newDevice, "oidnNewDevice", OidnNewDeviceFn)
  bindSymReq(commitDevice, "oidnCommitDevice", OidnCommitDeviceFn)
  bindSymReq(getDeviceError, "oidnGetDeviceError", OidnGetDeviceErrorFn)
  bindSymReq(releaseDevice, "oidnReleaseDevice", OidnReleaseDeviceFn)
  bindSymReq(newFilter, "oidnNewFilter", OidnNewFilterFn)
  bindSymReq(setSharedFilterImage, "oidnSetSharedFilterImage", OidnSetSharedFilterImageFn)
  bindSymReq(setFilterBool, "oidnSetFilterBool", OidnSetFilterBoolFn)
  bindSymReq(commitFilter, "oidnCommitFilter", OidnCommitFilterFn)
  bindSymReq(executeFilter, "oidnExecuteFilter", OidnExecuteFilterFn)
  bindSymReq(releaseFilter, "oidnReleaseFilter", OidnReleaseFilterFn)

  bindSymOpt(getNumPhysicalDevices, "oidnGetNumPhysicalDevices", OidnGetNumPhysicalDevicesFn)
  bindSymOpt(getPhysicalDeviceInt, "oidnGetPhysicalDeviceInt", OidnGetPhysicalDeviceIntFn)
  bindSymOpt(setFilterInt, "oidnSetFilterInt", OidnSetFilterIntFn)
  bindSymOpt(getPhysicalDeviceString, "oidnGetPhysicalDeviceString", OidnGetPhysicalDeviceStringFn)
  bindSymOpt(newDeviceByID, "oidnNewDeviceByID", OidnNewDeviceByIDFn)
  bindSymOpt(newBufferWithStorage, "oidnNewBufferWithStorage", OidnNewBufferWithStorageFn)
  bindSymOpt(writeBuffer, "oidnWriteBuffer", OidnWriteBufferFn)
  bindSymOpt(readBuffer, "oidnReadBuffer", OidnReadBufferFn)
  bindSymOpt(getBufferData, "oidnGetBufferData", OidnGetBufferDataFn)
  bindSymOpt(releaseBuffer, "oidnReleaseBuffer", OidnReleaseBufferFn)
  bindSymOpt(setFilterImage, "oidnSetFilterImage", OidnSetFilterImageFn)
  true

proc ensureOidnLoaded() =
  if gOidnLoaded:
    return
  withLock gOidnLock:
    if gOidnLoaded:
      return
    let cands = oidnLibraryCandidates()
    var api: OidnApi
    for cand in cands:
      if loadOidnFrom(cand, api):
        gOidn = api
        gOidnLoaded = true
        return
    raise newException(IOError,
      "OIDN shared library unavailable (probed: " & cands.join(", ") & ")")

proc loadedOidnLibraryPath*(): string =
  ## Ensure OIDN is dynamically loaded and return the resolved library path/soname.
  ensureOidnLoaded()
  gOidn.path

proc oidnNewDevice(kind: cint): pointer =
  ensureOidnLoaded()
  gOidn.newDevice(kind)

proc oidnCommitDevice(device: pointer) =
  gOidn.commitDevice(device)

proc oidnGetDeviceError(device: pointer, message: ptr cstring): cint =
  ensureOidnLoaded()
  gOidn.getDeviceError(device, message)

proc oidnReleaseDevice(device: pointer) =
  if gOidn.releaseDevice != nil:
    gOidn.releaseDevice(device)

proc oidnNewFilter(device: pointer, kind: cstring): pointer =
  gOidn.newFilter(device, kind)

proc oidnSetSharedFilterImage(filter: pointer, name: cstring, data: pointer, format: cint,
  width, height, offset, pixelStride, rowStride: csize_t) =
  gOidn.setSharedFilterImage(filter, name, data, format, width, height, offset, pixelStride, rowStride)

proc oidnSetFilterBool(filter: pointer, name: cstring, value: bool) =
  gOidn.setFilterBool(filter, name, value)

proc oidnCommitFilter(filter: pointer) =
  gOidn.commitFilter(filter)

proc oidnExecuteFilter(filter: pointer) =
  gOidn.executeFilter(filter)

proc oidnReleaseFilter(filter: pointer) =
  if gOidn.releaseFilter != nil:
    gOidn.releaseFilter(filter)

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
  proc requireOidnDevSym(sym: pointer, name: string) =
    if sym == nil:
      raise newException(IOError, "OIDN library (" & gOidn.path & ") is missing required symbol " & name)

  proc oidnGetNumPhysicalDevices(): cint =
    ensureOidnLoaded()
    requireOidnDevSym(cast[pointer](gOidn.getNumPhysicalDevices), "oidnGetNumPhysicalDevices")
    gOidn.getNumPhysicalDevices()

  proc oidnGetPhysicalDeviceInt(id: cint, key: cstring): cint =
    ensureOidnLoaded()
    requireOidnDevSym(cast[pointer](gOidn.getPhysicalDeviceInt), "oidnGetPhysicalDeviceInt")
    gOidn.getPhysicalDeviceInt(id, key)

  proc oidnSetFilterInt(filter: pointer, key: cstring, value: cint) =
    ensureOidnLoaded()
    requireOidnDevSym(cast[pointer](gOidn.setFilterInt), "oidnSetFilterInt")
    gOidn.setFilterInt(filter, key, value)

  proc oidnGetPhysicalDeviceString(id: cint, key: cstring): cstring =
    ensureOidnLoaded()
    requireOidnDevSym(cast[pointer](gOidn.getPhysicalDeviceString), "oidnGetPhysicalDeviceString")
    gOidn.getPhysicalDeviceString(id, key)

  proc oidnNewDeviceByID(id: cint): pointer =
    ensureOidnLoaded()
    requireOidnDevSym(cast[pointer](gOidn.newDeviceByID), "oidnNewDeviceByID")
    gOidn.newDeviceByID(id)

  proc oidnNewBufferWithStorage(device: pointer, bytes: csize_t, storage: cint): pointer =
    ensureOidnLoaded()
    requireOidnDevSym(cast[pointer](gOidn.newBufferWithStorage), "oidnNewBufferWithStorage")
    gOidn.newBufferWithStorage(device, bytes, storage)

  proc oidnWriteBuffer(buffer: pointer, offset, bytes: csize_t, data: pointer) =
    ensureOidnLoaded()
    requireOidnDevSym(cast[pointer](gOidn.writeBuffer), "oidnWriteBuffer")
    gOidn.writeBuffer(buffer, offset, bytes, data)

  proc oidnReadBuffer(buffer: pointer, offset, bytes: csize_t, data: pointer) =
    ensureOidnLoaded()
    requireOidnDevSym(cast[pointer](gOidn.readBuffer), "oidnReadBuffer")
    gOidn.readBuffer(buffer, offset, bytes, data)

  proc oidnGetBufferData(buffer: pointer): pointer =
    ensureOidnLoaded()
    requireOidnDevSym(cast[pointer](gOidn.getBufferData), "oidnGetBufferData")
    gOidn.getBufferData(buffer)

  proc oidnReleaseBuffer(buffer: pointer) =
    if gOidn.releaseBuffer != nil:
      gOidn.releaseBuffer(buffer)

  proc oidnSetFilterImage(filter: pointer, key: cstring, buffer: pointer, format: cint,
                          w, h, offset, pixelStride, rowStride: csize_t) =
    ensureOidnLoaded()
    requireOidnDevSym(cast[pointer](gOidn.setFilterImage), "oidnSetFilterImage")
    gOidn.setFilterImage(filter, key, buffer, format, w, h, offset, pixelStride, rowStride)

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
    state.filter=oidnNewFilter(state.device,"RT")
    if state.filter==nil:
      check(state.device)
      raise newException(IOError,"HIP RT filter unavailable")
    for i,key in ["color","albedo","normal","output"]:
      let stride=if shared or i==0:sizeof(Vec4) else:sizeof(Vec3)
      let bytes=if shared:sharedImageBytes(w,h) else:w*h*stride
      let b=oidnNewBufferWithStorage(state.device,csize_t(bytes),cardStorage)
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
    var state:ref HipState
    new state
    for id in 0.cint..<oidnGetNumPhysicalDevices():
      if oidnGetPhysicalDeviceInt(id,"type")==cardKind and $oidnGetPhysicalDeviceString(id,"name")==model:
        state.device=oidnNewDeviceByID(id)
        break
    if state.device==nil:
      check(nil)
      raise newException(IOError,"No OIDN HIP device named " & model &
        ". Distribution packages often omit the HIP module. Put an OIDN release that has it first, for example " &
        "LD_LIBRARY_PATH=$PWD/build/oidn-2.5.1.x86_64.linux/lib. HIP_VISIBLE_DEVICES=0 also hides a second card. " &
        "Reach that one with ROCR_VISIBLE_DEVICES=1.")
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
