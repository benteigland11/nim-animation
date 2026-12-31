## Wavefront OpenGL 4.3+ Compute Path Tracer on AMD RX 7900 XTX / XT (Gate P2).
##
## Core/Full isolation invariant:
## - All GL/EGL C bindings live strictly inside `when defined(animWithGl):`.
## - Under `--core` (no `-d:animWithGl`), this module has ZERO GL/EGL dependencies
##   and explicitly returns `CAP001` (never silently falling back to CPU).
## - Reuses persistent EGL context, SAH BVH2 SSBOs, Owen-scrambled Sobol QMC,
##   multi-lobe GGX VNDF + clearcoat + refraction + MIS + ReSTIR DI reservoir resampling,
##   and single-source lowered `material` GLSL procedures.

when defined(sculptProduction):
  {.error: "The GPU tracer is outside the production shot API. Use a development build".}

when defined(animWithGl):
  from std/hashes import hash
  # Nim compiles the C again when the C file or its flags change, but does not look at what
  # that file includes. So the flags carry a mark of those.
  const included = "-DSCULPT_INCLUDED=" & $(hash(staticRead("gpu_pt.h") & staticRead("gpu_finish.inc")) and 0xffffffff)
  when defined(macosx):
    # The same functions and the same shaders, over Metal.
    {.compile("gpu_metal.m", "-fobjc-arc " & included).}
    {.passL: "-framework Metal -framework Foundation".}
  else:
    {.compile("gpu_pt.c", included).}
    {.passL: "-lEGL -lGL".}

when defined(sculptRayQuery) and not (defined(animWithGl) and defined(sculptDevelopment)):
  {.error:"Ray queries require the development GL and HIP build".}
when defined(sculptCompactRays) and not defined(sculptWavefront):
  {.error:"Use sculptCompactRays with sculptWavefront and sculptRayQuery".}
when defined(sculptGlOnly) and defined(sculptRayQuery):
  {.error:"Choose either sculptGlOnly or sculptRayQuery".}

const gpuRayQueries* = not defined(macosx) and (defined(sculptRayQuery) or
  (defined(linux) and defined(animWithGl) and defined(sculptDevelopment) and
   not defined(sculptGlOnly)))
  ## Linux GPU delivery defaults to Vulkan for resident work. Nonresident
  ## previews still use GL. CPU and core builds acquire no GPU dependencies.

when defined(sculptWavefront) and (not gpuRayQueries or defined(sculptGpuDeform)):
  {.error:"Use sculptWavefront with sculptRayQuery and CPU-expanded strands".}
import std/[math, strutils, importutils, locks]
when defined(animWithGl):
  import ./gpu_slots
when defined(animWithGl):
  import std/[monotimes, times]
import ./api, ./studio, ./rows
from ./trace import WorldMesh, build, close
import ./shadow_world
from ./dermis import epidermalBody, grainOrigin, grainCutoff
from ./director import DeviceFrame
when defined(animWithGl) and defined(sculptDevelopment):
  from ./director import writeLinear
  import ./temporal
  from ./denoise import SharedHip, sharedImageBytes, sharedImages, checkShared, filterShared, filterBudgetMB
when defined(animWithGl):
  from ./ocular import irisHelpers,pupilResponse
else:
  const irisHelpers=""

type
  GpuShaderBinding* = typeof(Finish().shader)
  GpuPtLedger* = object
    displaysCreated*, displaysDestroyed*: int32
    contextsCreated*, contextsDestroyed*: int32
    surfacesCreated*, surfacesDestroyed*: int32
    programsCreated*, programsDestroyed*: int32
    buffersCreated*, buffersDestroyed*: int32
    queriesCreated*, queriesDestroyed*: int32

  GpuPtDeviceInfo* = object
    vendor*, renderer*, platform*: string
    isDiscrete*, isSoftware*: bool
    deviceIndex*, candidateCount*: int32
    maxSsboBytes*: int64
    available*: bool

  GpuPtTiming* = object
    refitted*,historyReused*: bool
    hostWorkMs*:float64 ## CPU work issued inside the dispatch interval, not additive.
    hipMs*,finishMs*:float64
    gatherMs*:float64 ## Adding one shutter slice to the exposure on the card.
    overlayMs*:float64 ## Host drawing on the linear picture, with both copies.
    hipBudgetMB*:int ## Requested OIDN working memory, zero for the library default.
    imageReadbackBytes*:int ## Pixel planes copied to the host, excluding status and sample counters.
    gpuRefitMs*:float64
    rayBuildMs*:float64
    rayClassifyMs*:float64 ## Centre rays and tile queue, included in gpuExecMs.
    when defined(sculptWavefront):
      rayPrimaryMs*,rayLightingMs*,rayContinueMs*:float64 ## Intervals inside rayShadeMs.
    when defined(sculptCompactRays):
      continuationRays*,continuationGroups*:int ## Live samples and dispatched workgroups.
    rayShadeMs*:float64 ## Remaining Vulkan trace time, including image handoff.
    shaderSetupMs*:float64 ## Host time loading or compiling Vulkan pipelines.
    shaderCacheHits*,shaderCompiles*:uint32 ## Disk reuse and shaderc calls this frame.
    rayGroups*,rebuiltGroups*,priorityTiles*,standardTiles*:int
    streamedPrimitives*,materialVertices*,atlasSamples*,bakedSamples*,stationaryVertices*:int
    keptSkinSamples*:int ## Part of `bakedSamples` copied from the last bake, not shaded again.
    shadowMeshesBuilt*,shadowMeshesKept*:int ## Ray structures for light in dusty air.
    updatedPrimitives*,facingPrimitives*,geometryBytes*,geometryUploadBytes*:int
    hitPrograms*,callbackVertices*,residentStrands*:int
    samplePixels*:array[3,int] ## Sensor pixels at low, intermediate and full cost.
    lightProtectedPixels*,lightDonorPixels*:int
    colourSamples*:int64
    promotedPixels*,reducedPixels*:int ## Changes relative to the current spatial classification.
    addedSamples*,savedSamples*:int64
    budgetPressure*:float32
    primaryMs*, bvhBuildMs*, uploadMs*, gpuExecMs*, readbackMs*, totalMs*: float64

  GpuBvhNode* {.bycopy.} = object
    bMin*: array[3, float32]
    leftOrFirst*: int32   ## >= 0 internal (left child; right is left+1), < 0 leaf (-first - 1)
    bMax*: array[3, float32]
    count*: int32         ## 0 for internal, > 0 for leaf tri count

  # Shared primitive layout. Bit 31 in the piece word denotes a swept sphere.
  # For strands e1.xyz is the axis and the two edge w lanes are endpoint radii.
  GpuTri* {.bycopy.} = object
    v0Piece*: array[4, float32]  ## xyz = v0, w = uintBitsToFloat(pieceIdx)
    e1U0*: array[4, float32]     ## xyz = v1 - v0, w = u0
    e2V0*: array[4, float32]     ## xyz = v2 - v0, w = v0
    n0U1*: array[4, float32]     ## xyz = n0, w = u1
    n1V1*: array[4, float32]     ## xyz = n1, w = v1
    n2U2*: array[4, float32]     ## xyz = n2, w = u2

  GpuMaterial* {.bycopy.} = object
    baseRough*: array[4, float32]        ## albedo.rgb, roughness
    glowMetal*: array[4, float32]        ## glow.rgb, metal
    coatSheenSss*: array[4, float32]     ## coat, coatRough, sheen, sss
    refractIorAbbe*: array[4, float32]   ## refract, ior, abbe, shaderId (as float bits)
    deepF0*,shallowSun*,shareOpacity*,grazing*,probe*:Vec4
    params*: Vec4                        ## Finish.params[0..3]
    invCol0*: array[4, float32]          ## worldToLocal col 0 + tx
    invCol1*: array[4, float32]          ## worldToLocal col 1 + ty
    invCol2*: array[4, float32]          ## worldToLocal col 2 + tz

  GpuEmitter* {.bycopy.} = object
    p0InvArea*: array[4, float32]
    eUCdf*: array[4, float32]
    eVDensity*: array[4, float32]
    nPiece*: array[4, float32]

  GpuParams* {.bycopy.} = object
    sampleCounts:array[4,uint32]
    sampleChanges:array[4,uint32]
    lightingChanges:array[4,uint32]
    sampleBudget:array[4,uint32]
    thresholds:Vec4
    eyeScale*: array[4, float32]
    fwdRatio*: array[4, float32]
    rightFocal*: array[4, float32]
    upAperture*: array[4, float32]
    dimsSppBounces*: array[4, uint32]    ## w, h, spp, bounces
    countsFlags*: array[4, uint32]       ## numEmitters, frameSeed, transport flags, maxLayers
    sunDirOneMinusCos*: array[4, float32]
    sunEnergyTotalW*: array[4, float32]
    horizonPad*: array[4, float32]
    clipPlanes*: Vec4
    eyeLamp*,eyeIntensity*:Vec4
    zenithExposure*: array[4, float32]   ## zenith.rgb, exposure
    lampRange*: array[4, uint32]         ## first lamp in the emitter buffer, lamp count
    hazeLow*,hazeHigh*: Vec4             ## mist box and extinction on the way from a lamp
    cloudSun*,cloudLight*,cloudDrift*: Vec4 ## from OpenAir.cloudLanes
    distanceHaze*,hazeShape*: Vec4       ## extinction and start, then scale height and horizon colours
    airExtinctionHaze*: Vec4             ## sky.extinction.rgb, sky.hazeStart
    airGridLowStep*: Vec4                ## LightGrid.low.xyz, raymarch step
    airGridHighAlbedo*: Vec4             ## LightGrid.high.xyz, sky.air.albedo
    airGridScaleG*: Vec4                 ## LightGrid.scale.xyz, phase asymmetry g
    airGridDimsBase*: array[4, uint32]   ## nx, ny, nz, base GpuEmitter index in emitters[]
    airGridMeta*: Vec4                   ## sunScatter, bounded (1/0), hasExtinction (1/0), 0

  GpuAirHeader* {.bycopy.} = object
    extinctionHaze*: Vec4                ## sky.extinction.rgb, sky.hazeStart
    lowStep*: Vec4                       ## LightGrid.low.xyz, raymarch step
    highAlbedo*: Vec4                    ## LightGrid.high.xyz, sky.air.albedo
    scaleG*: Vec4                        ## LightGrid.scale.xyz, phase asymmetry g
    dimsBase*: array[4, uint32]          ## nx, ny, nz, base GpuEmitter index in emitters[]
    meta*: Vec4                          ## sunScatter, bounded (1/0), hasExtinction (1/0), 0

  GpuAirGrid* = object
    bounded*, hasExtinction*: bool
    extinction*: Vec3
    hazeStart*: float32
    lo*, hi*, scale*: Vec3
    nx*, ny*, nz*: int32
    step*, albedo*, g*, sunScatter*: float32
    header*: GpuAirHeader
    voxels*: seq[Vec4]                   ## Flat (z*ny+y)*nx+x: rgb = source/m, a = sigma_t/m

func gpuTransportId*(mode,renderer:string):string =
  ## The pipeline also moves bound strand placement onto the GPU.
  ## Separate its history from takes using CPU-expanded curves.
  when gpuRayQueries:
    when defined(sculptCompactRays):
      if mode in ["gpuResident","gpuPipeline"]:return mode & "/wavefront-v2/" & renderer
    elif defined(sculptWavefront):
      if mode in ["gpuResident","gpuPipeline"]:return mode & "/wavefront-v1/" & renderer
    when defined(sculptGpuDeform):
      if mode=="gpuPipeline":return mode & "/ray-query-v3/" & renderer
    if mode in ["gpuResident","gpuPipeline"]:return mode & "/ray-query-v2/" & renderer
  mode & "/transport-v5/" & renderer

func detailBudget*(samples:int):array[3,int] =
  ## Sensor rays per site for smooth surfaces, skin and boundary tiles.
  ## The unjittered depth/ID probe is separate. Preserve odd sample caps.
  if samples notin 4..1024:
    raise newException(ValueError,"Adaptive detail needs 4..1024 samples")
  [(samples+3) div 4,(samples+1) div 2,samples]

func lightReserve*(timing:GpuPtTiming,budget:array[3,int]):int64 =
  ## Keep extra direct-light work from suppressing temporal highlights
  ## elsewhere. Charge any excess over 1% to the global controller.
  let protected=timing.lightProtectedPixels-timing.lightDonorPixels
  let lighting=protected.int64*(budget[2]-budget[1])
  min(max(lighting,0'i64),timing.colourSamples div 100)

func feedbackPressure*(pressure:float32,added,saved,total:int64):float32 =
  ## Higher pressure raises promotion thresholds. Use deterministic ray
  ## counts instead of wall time so replay is independent of machine load.
  if not (pressure>=1 and pressure<=12) or total<=0 or
     added<0 or saved<0 or added>total:
    raise newException(ValueError,"Invalid temporal sampling feedback")
  let excess=(added-saved).float32/total.float32
  let step=if added==0: -0.08'f32 else:clamp(excess*3,-0.08'f32,1'f32)
  clamp(pressure*(1+step),1'f32,12'f32)

when defined(animWithGl):
  type
    CSculptGpuLedger {.bycopy.} = object
      displays_created, displays_destroyed: int32
      contexts_created, contexts_destroyed: int32
      surfaces_created, surfaces_destroyed: int32
      programs_created, programs_destroyed: int32
      buffers_created, buffers_destroyed: int32
      queries_created, queries_destroyed: int32

    CSculptGpuDevice {.bycopy.} = object
      vendor: array[256, char]
      renderer: array[256, char]
      platform: array[64, char]
      is_discrete, is_software: int32
      device_index, candidate_count: int32
      max_ssbo_bytes: int64

    CSculptGpuPt {.bycopy.} = object
      display, context, surface: pointer
      active: int32
      program,refitProgram: uint32
      ssbos: array[14, uint32]
      ssbo_caps: array[14, int64]
      timer_query: uint32
      info: CSculptGpuDevice
      finish:pointer
      staging:uint32
      staging_cap:int64
      staging_map:pointer

  {.push importc, cdecl.}
  proc sculpt_gpu_init(pt: ptr CSculptGpuPt, prefer_hardware, force_device_idx: int32,
                       ledger: ptr CSculptGpuLedger, err_buf: cstring, err_cap: int32): int32
  proc sculpt_gpu_destroy(pt: ptr CSculptGpuPt, ledger: ptr CSculptGpuLedger)
  proc sculpt_gpu_compile(pt: ptr CSculptGpuPt, glsl_src: cstring,
                          ledger: ptr CSculptGpuLedger, err_buf: cstring, err_cap: int32): int32
  proc sculpt_gpu_upload_ssbo(pt: ptr CSculptGpuPt, slot: int32, data: pointer, bytes: int64,
                              ledger: ptr CSculptGpuLedger, err_buf: cstring, err_cap: int32): int32
  proc sculpt_gpu_patch_floats(pt:ptr CSculptGpuPt,slot:int32,data:ptr float32,size:int64,
                               ranges:ptr uint32,count:int32,err:cstring,cap:int32):int32
  proc sculpt_gpu_alloc_ssbo(pt: ptr CSculptGpuPt, slot: int32, bytes: int64,
                             ledger: ptr CSculptGpuLedger, err_buf: cstring, err_cap: int32): int32
  proc sculpt_gpu_refit(pt:ptr CSculptGpuPt,source:cstring,counts:ptr uint32,batches:uint32,
                        ms:ptr cdouble,ledger:ptr CSculptGpuLedger,err:cstring,cap:int32):int32
  proc sculpt_gpu_submit(pt: ptr CSculptGpuPt, gx, gy, rows: uint32, shared,overlapBands:cint,
                         err_buf: cstring, err_cap: int32): int32
  proc sculpt_gpu_wait(pt: ptr CSculptGpuPt, shared:cint,out_gpu_ms: ptr cdouble,
                       err_buf: cstring, err_cap: int32): int32
  proc sculpt_gpu_readback_ssbo(pt: ptr CSculptGpuPt, slot: int32, dst: pointer, bytes: int64,
                                err_buf: cstring, err_cap: int32): int32
  {.pop.}

type
  BvhLayout = object
    order: seq[int32]
    count: int ## Primitives in scene order, when hardware rays bring their own tree.
    nodes: seq[GpuBvhNode]
    cost: float64
    reused: bool
  RefitPart = object
    active:bool
    points,fibres,steps,first:int
    finish:Finish
    fit:typeof(Piece().anatomy)
    rest:seq[Vec3]
    uv:seq[array[2,float32]]
    tris:seq[array[3,int32]]
    segments:seq[int32]
    transform:Affine[Local,World]
    attached:bool
    mapping:array[4,uint32]
    options:Vec4
  FixedSurface = object
    positions:seq[Point[Local]]
    normals:seq[Normal[Local]]
    uv:seq[array[2,float32]]
    varying:seq[Vec3]
    finish:Finish
    mount:Affine[Local,World]
    atlasRows:int
  SkinBake = object
    ## One finished skin lattice and everything it was made from.
    steps:int
    span:float32
    finish:Finish
    fit:typeof(Piece().anatomy)
    tris:seq[array[3,int32]]
    rest:seq[Vec3]
    uv:seq[array[2,float32]]
    samples:seq[PrimaryMaterial]
    used:bool
  RefitPlan = object
    fixed:seq[FixedSurface]
    bakes:seq[SkinBake] ## Skin of the last whole read, which outlives a change of topology.
    height:int
    parts:seq[RefitPart]
    batches:seq[uint32]
    positions,attributes:seq[float32]
    liveSamples:seq[PrimaryMaterial]
    eye:Vec3
  FilmLook = object
    ## What finishing needs from the light of one instant.
    film:uint32
    bloom,halation,grain,focus,aperture:float32
    stratified:bool
    gradeActive:bool
    gradeLift,gradeInvGamma,gradeGain:Vec3
    gradeContrast,gradeSaturation,bloomThreshold:float32
  GpuPathTracer* = object
    missing:string  ## Last reported gap, so each is said once.
    initialized*: bool
    device*: GpuPtDeviceInfo
    ledger*: GpuPtLedger
    when defined(animWithGl):
      raw: CSculptGpuPt
      rawLedger: CSculptGpuLedger
      compiledHash: string
      layout: BvhLayout
      plan:RefitPlan
      ahead:RootRef ## SceneGeometry of the next slice, read while this one was traced.
      shadows:ShadowWorld ## What blocks light in dusty air, kept between frames.
      envCache:seq[Vec4]
      envValid,envUploaded,envHardware,envClouds:bool
      envFunc:Environment
      envAir:OpenAir
      envTick:Tick
      envEye:Vec3
      when gpuRayQueries:
        rayState:pointer
      when defined(sculptDevelopment):
        hip:SharedHip
        finishWidth,finishHeight:int
        owner:HistoryOwner
        previous:PrevSceneState
        previousLens:array[2,float32]
        middle:PrevSceneState  ## Halfway through an exposure of several slices.
        middleLook:FilmLook
        matches:seq[PieceMatch] ## Its pieces, found in the previous frame.
        canvas:Image  ## Host copy of the linear picture for overlays, reused.
        feedbackReady:bool
        pressure:float32

func liveResources*(l: GpuPtLedger): int32 =
  (l.displaysCreated - l.displaysDestroyed) +
  (l.contextsCreated - l.contextsDestroyed) +
  (l.surfacesCreated - l.surfacesDestroyed) +
  (l.programsCreated - l.programsDestroyed) +
  (l.buffersCreated - l.buffersDestroyed) +
  (l.queriesCreated - l.queriesDestroyed)

func surfaceSlot(programs:var seq[SurfaceProgram],piece:Piece):int =
  # Zero is the ordinary path. Both the shader linker and the BVH walk
  # pieces in scene order, so repeated instances share one shader body.
  let m=piece.finish
  if m.program.glsl==nil:return 0
  if m.program.host!=m.shader or m.dermis!=nil or m.pigment!=nil or
     m.transmission!=0 or piece.mesh.curveSegments.len!=0:
    raise newException(ValueError,"Unsupported dual surface composition on " & string(piece.id))
  for i,program in programs:
    if program.glsl==m.program.glsl:return i+1
  programs.add m.program
  programs.len

func surfaceCases(scene:Sculpture):string =
  var programs:seq[SurfaceProgram]
  for piece in scene.pieces:discard programs.surfaceSlot(piece)
  for i,program in programs:
    result.add "case " & $(i+1) & ": {\n" & program.glsl() & "break; }\n"

func surfaceOpacityMask(scene:Sculpture):string =
  ## Compile-time mask so GPU `coverage()` skips `evalDual()` for opaque dual surfaces.
  var programs:seq[SurfaceProgram]
  for piece in scene.pieces:discard programs.surfaceSlot(piece)
  var cases = ""
  for i,program in programs:
    if program.writesOpacity:
      cases.add "    case " & $(i+1) & ": return true;\n"
  if cases.len == 0:
    return "  return false;\n"
  "  switch(slot) {\n" & cases & "    default: return false;\n  }\n"

func packedUV(uv:array[2,float32]):float32 =
  # IEEE bits are copied straight to std430. Preserve the geometry stride.
  var bits:uint32
  for i,x in uv:
    if not (x>=0 and x<=1):raise newException(ValueError,"Dual surface UV outside [0,1]")
    bits=bits or (uint32(x*65535+0.5) shl (16*i))
  cast[float32](bits)

func transportFields[T](row:T):string {.compileTime.} =
  # Keep the host layout authoritative for std430 transport buffers.
  var stride=0
  for name,value in fieldPairs(row):
    when value is array[4,uint32]:result.add "  uvec4 "
    elif value is array[4,float32]:result.add "  vec4 "
    else:{.error:"Expected a 16-byte transport lane".}
    result.add name & ";\n"
    stride+=16
  doAssert sizeof(T)==stride

func blendFields():string {.compileTime.} =
  for name,value in fieldPairs(PrimaryMaterial()):
    when value is Vec4:
      result.add "  r." & name & "=a." & name & "*w.x+b." & name & "*w.y+c." & name & "*w.z;\n"
    else:{.error:"Unrecognized surface sample lane".}

type TransportFeatures = object
  hasTissue,hasCoverage,hasSun,hasFibers,hasDetail,hasPupil,layeredShadows,hasLamps,hasHaze,hasClouds:bool

const
  gpuAir* = not defined(sculptPristine)
    ## Point lights, spotlights, bounded mist LightGrids and distance haze act on the GPU as on the CPU.
    ## Finished films built with `sculptPristine` keep the look they had.
  gpuVolumetrics* = gpuAir
  horizonSteps = 256  ## Horizon colours around the eye, four to an emitter row.

func active*(g: GpuAirGrid): bool {.inline.} =
  g.bounded or g.hasExtinction

func packGpuAirGrid*(sky: Studio, grid: LightGrid, g = 0.0'f32): GpuAirGrid =
  ## Pack a baked `LightGrid` and aerial `sky.extinction` / `sky.hazeStart` into a flat
  ## GPU volumetric payload (`voxels`) plus std430 uniform header (`header`).
  privateAccess(LightGrid)
  for k in 0..2:
    if not isFinite(sky.extinction[k]) or sky.extinction[k] < 0'f32:
      raise newException(ValueError, "Invalid GPU air extinction")
  if not isFinite(sky.hazeStart) or sky.hazeStart < 0'f32:
    raise newException(ValueError, "Invalid GPU air hazeStart")
  if not isFinite(g) or g <= -1'f32 or g >= 1'f32:
    raise newException(ValueError, "Expected phase asymmetry g in (-1, 1)")
  let hasExt = sky.extinction[0] > 0'f32 or sky.extinction[1] > 0'f32 or sky.extinction[2] > 0'f32
  result.extinction = sky.extinction
  result.hazeStart = sky.hazeStart
  result.hasExtinction = hasExt
  result.albedo = sky.air.albedo
  result.g = clamp(g, -0.95'f32, 0.95'f32)
  result.sunScatter = sky.air.sunScatter
  if grid.occupied:
    let nx = grid.size[0]
    let ny = grid.size[1]
    let nz = grid.size[2]
    if nx < 2 or ny < 2 or nz < 2 or grid.data.len != nx * ny * nz or
       not isFinite(grid.low) or not isFinite(grid.high) or
       not isFinite(grid.scale) or not isFinite(grid.step) or grid.step <= 0'f32:
      raise newException(ValueError, "Invalid baked LightGrid for GPU packing")
    result.bounded = true
    result.lo = grid.low
    result.hi = grid.high
    result.scale = grid.scale
    result.nx = int32(nx)
    result.ny = int32(ny)
    result.nz = int32(nz)
    result.step = grid.step
    result.voxels = grid.data
  result.header = GpuAirHeader(
    extinctionHaze: [result.extinction[0], result.extinction[1], result.extinction[2], result.hazeStart],
    lowStep: [result.lo[0], result.lo[1], result.lo[2], result.step],
    highAlbedo: [result.hi[0], result.hi[1], result.hi[2], result.albedo],
    scaleG: [result.scale[0], result.scale[1], result.scale[2], result.g],
    dimsBase: [uint32(result.nx), uint32(result.ny), uint32(result.nz), 0'u32],
    meta: [result.sunScatter, (if result.bounded: 1'f32 else: 0'f32),
           (if result.hasExtinction: 1'f32 else: 0'f32), 0'f32],
  )

proc packGpuAirGrid*(sky: Studio, tick = Tick(0), world: ptr WorldMesh = nil, g = 0.0'f32): GpuAirGrid =
  ## Bake `sky.air` (mist, puffs, lamps, and optional directional `sunScatter`) and pack it
  ## together with `sky.extinction` / `sky.hazeStart` for GPU volumetric raymarching.
  var grid: LightGrid
  if sky.air.bounded:
    grid = sky.air.bake(world, tick)
    if grid.occupied and sky.air.sunScatter > 0'f32:
      let sunScale = sky.air.sunScatter * sky.air.albedo * (0.25'f32 / float32(PI))
      let light = sky.airSun
      if light.energy != default(Vec3):
        grid.lightFromSun(Direction[World](light.toward), light.energy * sunScale, world)
  packGpuAirGrid(sky, grid, g)

proc appendGpuAirGrid*(grid: GpuAirGrid, emitters: var seq[GpuEmitter], params: var GpuParams) =
  ## Append packed `LightGrid` voxels to `emitters` (4 Vec4 voxels per GpuEmitter) and
  ## populate the matching volumetric uniform header lanes in `GpuParams`.
  let baseIdx = uint32(emitters.len)
  var hdr = grid.header
  if grid.bounded and grid.voxels.len > 0:
    hdr.dimsBase[3] = baseIdx
    for i in countup(0, grid.voxels.high, 4):
      var lanes: array[4, Vec4]
      for k in i..min(i + 3, grid.voxels.high):
        lanes[k - i] = grid.voxels[k]
      emitters.add GpuEmitter(p0InvArea: lanes[0], eUCdf: lanes[1], eVDensity: lanes[2], nPiece: lanes[3])
  params.airExtinctionHaze = hdr.extinctionHaze
  params.airGridLowStep = hdr.lowStep
  params.airGridHighAlbedo = hdr.highAlbedo
  params.airGridScaleG = hdr.scaleG
  params.airGridDimsBase = hdr.dimsBase
  params.airGridMeta = hdr.meta

const sculptAirGlsl* = """
#define SCULPT_CAMERA_AIR
#define SCULPT_AIR_GLOWS

vec4 sculptAirVoxel(uint idx) {
  GpuEmitter e = emitters[airGridDimsBase.w + (idx >> 2u)];
  uint k = idx & 3u;
  return k == 0u ? e.p0InvArea : k == 1u ? e.eUCdf : k == 2u ? e.eVDensity : e.nPiece;
}

vec4 sculptAirLookup(vec3 p) {
  ivec3 sz = ivec3(airGridDimsBase.xyz);
  ivec3 ix = clamp(ivec3(floor(p)), ivec3(0), sz - ivec3(2));
  vec3 f = clamp(p - vec3(ix), vec3(0.0), vec3(1.0));
  uint nx = airGridDimsBase.x;
  uint ny = airGridDimsBase.y;
  uint plane = nx * ny;
  uint i = (uint(ix.z) * ny + uint(ix.y)) * nx + uint(ix.x);
  vec4 c000 = sculptAirVoxel(i);
  vec4 c100 = sculptAirVoxel(i + 1u);
  vec4 c010 = sculptAirVoxel(i + nx);
  vec4 c110 = sculptAirVoxel(i + nx + 1u);
  vec4 c001 = sculptAirVoxel(i + plane);
  vec4 c101 = sculptAirVoxel(i + plane + 1u);
  vec4 c011 = sculptAirVoxel(i + plane + nx);
  vec4 c111 = sculptAirVoxel(i + plane + nx + 1u);
  vec4 x00 = mix(c000, c100, f.x);
  vec4 x10 = mix(c010, c110, f.x);
  vec4 x01 = mix(c001, c101, f.x);
  vec4 x11 = mix(c011, c111, f.x);
  return mix(mix(x00, x10, f.y), mix(x01, x11, f.y), f.z);
}

vec3 cameraHaze(vec3 ray, float reach, vec3 color) {
  if (!hasHaze) {
    vec3 ext = airExtinctionHaze.rgb;
    if (max(ext.r, max(ext.g, ext.b)) > 0.0) {
      float z = max(dot(ray, fwdRatio.xyz), 1e-5);
      float farRay = clipPlanes.y / z;
      if (reach < farRay * 0.999) {
        float path = max(0.0, reach - airExtinctionHaze.w);
        vec3 bg = environmentAt(ray);
        color = bg + (color - bg) * exp(-ext * path);
      }
    }
  }
  return color;
}

vec4 cameraAir(vec3 eye, vec3 ray, float reach, float sec, out float depth) {
  depth = reach;
  if (airGridMeta.y <= 0.5 || airGridLowStep.w <= 0.0 ||
      airGridDimsBase.x < 2u || airGridDimsBase.y < 2u || airGridDimsBase.z < 2u) {
    return vec4(0.0);
  }
  float z = max(dot(ray, fwdRatio.xyz), 1e-5);
  float first = clipPlanes.x / z;
  float last = reach;
  vec3 lo = airGridLowStep.xyz;
  vec3 hi = airGridHighAlbedo.xyz;
  for (int k = 0; k < 3; k++) {
    float dk = ray[k];
    if (abs(dk) < 1e-12) {
      if (eye[k] < lo[k] || eye[k] > hi[k]) return vec4(0.0);
    } else {
      float inv = 1.0 / dk;
      float a = (lo[k] - eye[k]) * inv;
      float b = (hi[k] - eye[k]) * inv;
      first = max(first, min(a, b));
      last = min(last, max(a, b));
      if (last <= first) return vec4(0.0);
    }
  }
  int count = clamp(int(ceil((last - first) / airGridLowStep.w)), 1, 8192);
  float dt = (last - first) / float(count);
  vec3 scale = airGridScaleG.xyz;
  vec3 p = (eye - lo + (first + 0.5 * dt) * ray) * scale;
  vec3 delta = ray * (dt * scale);
  float g = airGridScaleG.w;
  float phase = 1.0;
  if (abs(g) > 1e-4 && sunDirOneMinusCos.w > 0.0) {
    float cosTheta = dot(ray, sunDirOneMinusCos.xyz);
    float g2 = g * g;
    float denom = max(1.0 + g2 - 2.0 * g * cosTheta, 1e-4);
    phase = (1.0 - g2) / (denom * sqrt(denom));
  }
  vec3 radiance = vec3(0.0);
  float trans = 1.0;
  float moment = 0.0;
  float wSum = 0.0;
  for (int i = 0; i < count; i++) {
    vec4 smp = sculptAirLookup(p);
    p += delta;
    float sigma = smp.a;
    float tau = dt * sigma;
    if (tau <= 0.0) continue;
    float absorb = tau < 0.001 ? tau * (1.0 - 0.5 * tau) : (1.0 - exp(-tau));
    float w = trans * absorb / sigma;
    radiance += smp.rgb * (w * phase);
    float tCur = first + (float(i) + 0.5) * dt;
    float opStep = trans * absorb;
    moment += tCur * opStep;
    wSum += opStep;
    trans *= (1.0 - absorb);
    if (trans < 1e-6) break;
  }
  if (wSum > 1e-6) depth = moment / wSum;
  return vec4(radiance, 1.0 - trans);
}
"""

func gpuClouds(sky:Studio):bool =
  ## Clouds are worked out for each ray. The sky map alone would blur them.
  gpuAir and sky.environment!=nil and sky.openAir.cover>0

func features(scene:Sculpture,sky:Studio,ownAir=false):TransportFeatures =
  # Callbacks can override the base at any hit. Keep the full path for them.
  result.hasSun=sky.sun.solidAngle>0
  result.hasPupil=sky.aperture>0
  result.hasLamps=gpuAir and sky.air.lit
  result.hasClouds=sky.gpuClouds
  # A film's own `cameraAir` shader brings its own `cameraHaze`.
  result.hasHaze=gpuAir and not ownAir and (sky.openAir.hazy or sky.extinction!=default(Vec3))
  for piece in scene.pieces:
    let m=piece.finish
    let isDual=m.program.glsl!=nil
    let callback=(not isDual and m.shader!=nil) or m.dermis!=nil or m.pigment!=nil
    result.hasDetail=result.hasDetail or callback
    result.hasCoverage=result.hasCoverage or callback or (isDual and m.program.writesOpacity) or m.transmission>0 or m.unseen
    # Only dual surfaces that write opacity can change coverage inside visibility(). Glass
    # needs ordered transmission even when its base opacity is one.
    result.layeredShadows=result.layeredShadows or (isDual and m.program.writesOpacity) or m.refract>0 or m.transmission>0 or m.unseen
    result.hasTissue=result.hasTissue or callback or (isDual and m.program.writesTissue) or m.sss>0
    result.hasFibers=result.hasFibers or piece.mesh.curveSegments.len!=0

func declarations(features:TransportFeatures):string =
  for name,enabled in fieldPairs(features):
    result.add "const bool " & name & "=" & $enabled & ";\n"

func missingOnGpu*(sky:Studio,ownAir=false):string =
  ## What a GPU frame leaves out that the CPU draws, or "" when nothing.
  ## `ownAir` is for a film that draws its own mist in a `cameraAir` shader.
  template note(part:string)=
    if result.len>0:result.add ", "
    result.add part
  if sky.air.bounded and not ownAir and not gpuAir:note "mist and smoke"
  if sky.volumes.len>0:note "volumes"
  if sky.causticCasters.len>0:note "caustics"
  if sky.backplate!=nil:note "the camera plate"
  if not gpuAir and sky.air.lit:note "point lights"
  if not gpuAir and (sky.openAir.hazy or sky.extinction!=default(Vec3)):note "distance haze"

func hitSlot(programs:var seq[SurfaceProgram],m:Finish):int =
  if m.hitProgram.glsl==nil or m.hitProgram.host!=m.shader or
     m.pigment!=nil or m.dermis!=nil or m.program.glsl!=nil:return 0
  for i,program in programs:
    if program.glsl==m.hitProgram.glsl:return i+1
  programs.add m.hitProgram
  programs.len

func hitCases(scene:Sculpture):string =
  var programs:seq[SurfaceProgram]
  for p in scene.pieces:discard programs.hitSlot(p.finish)
  for i,program in programs:
    result.add "case " & $(i+1) & ": {\n" & program.glsl() & "break; }\n"

# One invocation per sensor pixel. Keep ray groups small so long scattering
# paths hold up fewer neighbouring pixels. The film pass has its own layout.
const TraceGroup = (x: 4, y: 8)
static: doAssert TraceGroup==(4,8) # finish.glsl reduces two tiles per group
const TraceLayout = "layout(local_size_x = " & $TraceGroup.x &
  ", local_size_y = " & $TraceGroup.y & ", local_size_z = 1) in;"

const
  # Measured with benchmarks/many_lights.nim. More candidates on bounces cost
  # more than the noise they take away.
  lightsInFull = 4     ## Glowing triangles the camera's own hits test one by one.
  cameraCandidates = 8 ## Light points weighed for what the camera sees directly.
  bounceCandidates = 2 ## And for each bounce after that.

const querySource=staticRead("ray_query.glsl")

func pathSource(extraMaterialGlsl,dualCases:string,features:TransportFeatures,hitCases="",adaptive=false,hardware=false,dualOpacityMask="  return true;\n"):string =
  ## Single-source GLSL 430 wavefront compute path tracer:
  ## - Owen-scrambled Sobol QMC sampling (matching modeling-sobol-sampler-nim)
  ## - SAH BVH2 near-child-first stack traversal
  ## - Multi-lobe GGX VNDF + clearcoat + Charlie sheen + Lambert + dielectric refraction + MIS
  ## - One light sampler for any number of lamps and glowing meshes: weighted
  ##   candidates, one shadow ray, and a density shared with bounces that hit a lamp
  ## - Optional single-source procedural material hooks
  # An air shader alone keeps the default material.
  let matHook = if "evalProceduralMaterial" in extraMaterialGlsl: extraMaterialGlsl else: extraMaterialGlsl & """

void evalProceduralMaterial(uint shaderId, vec3 worldP, vec3 localP, inout vec3 albedo,
                            inout float roughness, inout float metal, inout float coat,
                            inout float coatRough, inout vec3 N) {
  // Default: analytic Finish parameters from SSBO
}
"""
  let preamble=if hardware:"#version 460\n#extension GL_EXT_ray_query : require\n#define HARDWARE_QUERY\n"
               else:"#version 430 core\n"
  preamble & (if adaptive:"#define ADAPTIVE_DETAIL\n" else:"") & """
""" & features.declarations & """
""" & TraceLayout & """

struct GpuBvhNode {
  vec4 bMinLeft;
  vec4 bMaxCount;
};

struct GpuTri {
""" & static(transportFields(GpuTri())) & """
};

struct GpuMaterial {
""" & static(transportFields(GpuMaterial())) & """
};

struct GpuEmitter {
""" & static(transportFields(GpuEmitter())) & """
};

#ifndef ADAPTIVE_DETAIL
readonly
#endif
layout(std430, binding = 0) buffer ParamsBuf {
""" & static(transportFields(GpuParams())) & """
};

#if defined(SHADE_ONLY) || defined(CLASSIFY_ONLY)
// AS construction is complete. Reuse its temporary vertex buffer.
layout(std430,binding=1) buffer Work { uint jobs[]; };
#else
layout(std430, binding = 1) readonly buffer NodesBuf { GpuBvhNode nodes[]; };
#endif
layout(std430, binding = 2) readonly buffer TrisBuf { GpuTri tris[]; };
layout(std430, binding = 3) readonly buffer MatsBuf { GpuMaterial mats[]; };
layout(std430, binding = 4) readonly buffer EmittersBuf { GpuEmitter emitters[]; };
layout(std430, binding = 5) writeonly buffer OutRgba { vec4 outRgba[]; };
layout(std430, binding = 6) writeonly buffer OutAlbedo { vec4 outAlbedo[]; };
layout(std430, binding = 7) writeonly buffer OutNormal { vec4 outNormal[]; };
layout(std430, binding = 8) writeonly buffer OutDepth { float outDepth[]; };
layout(std430, binding = 9) writeonly buffer OutLabels { uint outLabels[]; };
struct PrimaryMaterial {
""" & static(transportFields(PrimaryMaterial())) & """
};
layout(std430, binding = 10) readonly buffer MaterialSamples { PrimaryMaterial detail[]; };
layout(std430, binding = 11) readonly buffer SkySamples { vec4 skyMap[]; };

layout(std430,binding=13) readonly buffer SkinAtlas { PrimaryMaterial skin[]; };
int gridIndex(ivec2 p,int n) { return p.y*(n+1)-p.y*(p.y-1)/2+p.x; }
PrimaryMaterial blendResponse(GpuTri t,vec2 uv,float kind) {
  vec3 w=vec3(1.0-uv.x-uv.y,uv);
  PrimaryMaterial a,b,c,r;
  if (kind==2.0) {
    int n=int(t.n1V1.w), base=int(t.n0U1.w);
    vec2 q=clamp(uv,0.0,1.0)*float(n);
    ivec2 p=ivec2(floor(q));
    if (p.x+p.y>=n) {
      p.y=n-p.x;
      return skin[base+gridIndex(p,n)];
    }
    vec2 f=q-vec2(p);
    bool upper=f.x+f.y>1.0 && p.x+p.y<n-1;
    if (upper) f=1.0-f.yx;
    w=vec3(1.0-f.x-f.y,f);
    a=skin[base+gridIndex(upper?p+ivec2(1):p,n)];
    b=skin[base+gridIndex(p+ivec2(1,0),n)];
    c=skin[base+gridIndex(p+ivec2(0,1),n)];
  } else if (kind==3.0) {
    a=skin[int(t.n0U1.w)]; b=skin[int(t.n1V1.w)]; c=skin[int(t.n2U2.w)];
  } else {
    a=detail[int(t.n0U1.w)]; b=detail[int(t.n1V1.w)]; c=detail[int(t.n2U2.w)];
  }
""" & static(blendFields()) & """
  return r;
}

vec3 skyTexel(ivec2 xy) {
  return skyMap[clamp(xy.y,0,127)*256 + (xy.x & 255)].rgb;
}
float fbm3(vec3 p, int octaves, uint seed);
// Keep in step with `cloudy` in openair.nim.
vec3 cloudsOver(vec3 sky,vec3 d) {
  float h=d.y, cover=cloudSun.w;
  if (h<=0.012) return sky;
  vec2 flatten=d.xz/(h+0.13)+cloudDrift.xy;
  vec3 p=vec3(flatten.x*1.15,0.31,flatten.y*1.55);
  float body=fbm3(p,5,38u);
  float edge=0.62-1.05*cover;
  float bank=smoothstep(edge-0.16,edge+0.20,body+0.16)*smoothstep(0.012,0.13,h);
  if (bank<=0.0) return sky;
  vec3 toward=vec3(cloudSun.x,0.0,cloudSun.z)*(0.16/max(1e-3,length(cloudSun.xz)));
  float ahead=fbm3(p+toward,3,38u);
  float deep=smoothstep(edge,edge+0.55,body+0.16);
  float lit=clamp(0.62-1.5*(ahead-body)-0.55*deep,0.06,1.15);
  float near=max(0.0,dot(d,cloudSun.xyz));
  float rim=(1.0-bank)*(0.6*pow(near,5.0)+2.2*pow(near,40.0));
  vec3 grey=(sky+vec3(dot(sky,vec3(0.2126,0.7152,0.0722))))*0.5;
  vec3 cloud=grey*(0.70-0.26*deep)+cloudLight.rgb*(lit+rim);
  return mix(sky,cloud,bank*(0.80+0.18*deep));
}
vec3 environmentAt(vec3 d) {
  if ((countsFlags.z & 16u)==0u)
    return mix(horizonPad.xyz,zenithExposure.xyz,clamp(0.5+0.5*d.y,0.0,1.0));
  vec2 p=vec2(atan(d.z,d.x),asin(clamp(d.y,-1.0,1.0)))*40.74366543+vec2(127.5,63.5);
  ivec2 i=ivec2(floor(p));
  vec2 f=fract(p);
  vec3 sky=mix(mix(skyTexel(i),skyTexel(i+ivec2(1,0)),f.x),
               mix(skyTexel(i+ivec2(0,1)),skyTexel(i+ivec2(1,1)),f.x),f.y);
  return hasClouds ? cloudsOver(sky,d) : sky;
}

const float PI = 3.14159265359;
const float TURN = 6.28318530718;
const float RAY_EPS = 0.00002;
// A hit on a big triangle lands a hair to either side of it. A ray that leaves
// at a low angle would meet the same triangle again and lose its light.
float liftBy(vec3 pos) {
  return """ & (when defined(sculptPristine): "0.0" else: "0.00003+0.000002*max(abs(pos.x),max(abs(pos.y),abs(pos.z)))") & """;
}
vec3 liftOff(vec3 pos,vec3 n) { return pos+n*liftBy(pos); }

// Laine-Karras Owen scrambling + 2D Sobol (exact parity with modeling-sobol-sampler-nim)
uint lkHash(uint x, uint seed) {
  x += seed;
  x ^= x * 0x6c50b47cu;
  x ^= x * 0xb82f1e52u;
  x ^= x * 0xc7afe638u;
  x ^= x * 0x8d22f6e6u;
  return x;
}
uint owenScramble(uint v, uint seed) {
  return bitfieldReverse(lkHash(bitfieldReverse(v), seed));
}
uint pxSeed(uint px, uint py, uint dim, uint fSeed) {
  uint h = px * 0x27d4eb2du ^ py * 0x165667b1u ^ dim * 0x9e3779b9u ^ fSeed;
  h = (h ^ (h >> 16u)) * 0x7feb352du;
  h = (h ^ (h >> 15u)) * 0x846ca68bu;
  return h ^ (h >> 16u);
}
float sobolDim0(uint idx, uint seed) {
  uint sIdx = owenScramble(idx, seed ^ 0x517cc1b7u);
  uint raw = bitfieldReverse(sIdx);
  return min(0.99999994, float(owenScramble(raw, seed) >> 8u) * (1.0 / 16777216.0));
}
float sobolDim1(uint idx, uint seed) {
  uint sIdx = owenScramble(idx, seed ^ 0x517cc1b7u);
  uint res = 0u;
  uint dir = 0x80000000u;
  for (int b = 0; b < 32 && sIdx != 0u; b++) {
    if ((sIdx & 1u) != 0u) res ^= dir;
    dir ^= (dir >> 1u);
    sIdx >>= 1u;
  }
  return min(0.99999994, float(owenScramble(res, seed) >> 8u) * (1.0 / 16777216.0));
}
float randNext(inout uint s) {
  s ^= s << 13u;
  s ^= s >> 17u;
  s ^= s << 5u;
  return float(s >> 8u) * (1.0 / 16777216.0);
}

// Procedural noise library for single-source lowered `material` shaders
float hash3f(ivec3 p, uint seed) {
  uint h = uint(p.x) * 0x27d4eb2du ^ uint(p.y) * 0x165667b1u ^ uint(p.z) * 0xd3a2646cu ^ (seed * 0x9e3779b9u);
  h = (h ^ (h >> 16u)) * 0x7feb352du;
  h = (h ^ (h >> 15u)) * 0x846ca68bu;
  return float((h ^ (h >> 16u)) >> 8u) * (1.0 / 16777216.0);
}
float quintic(float t) { return t * t * t * (t * (t * 6.0 - 15.0) + 10.0); }
float valueNoise3(vec3 p, uint seed) {
  vec3 fp = floor(p);
  ivec3 ip = ivec3(fp);
  vec3 u = vec3(quintic(p.x - fp.x), quintic(p.y - fp.y), quintic(p.z - fp.z));
  float x00 = mix(hash3f(ip + ivec3(0,0,0), seed), hash3f(ip + ivec3(1,0,0), seed), u.x);
  float x10 = mix(hash3f(ip + ivec3(0,1,0), seed), hash3f(ip + ivec3(1,1,0), seed), u.x);
  float x01 = mix(hash3f(ip + ivec3(0,0,1), seed), hash3f(ip + ivec3(1,0,1), seed), u.x);
  float x11 = mix(hash3f(ip + ivec3(0,1,1), seed), hash3f(ip + ivec3(1,1,1), seed), u.x);
  return mix(mix(x00, x10, u.y), mix(x01, x11, u.y), u.z) * 2.0 - 1.0;
}
float fbm3(vec3 p, int octaves, uint seed) {
  float amp = 1.0, norm = 0.0, sum = 0.0;
  for (int i = 0; i < octaves; i++) {
    sum += valueNoise3(p, seed + uint(i) * 101u) * amp;
    norm += amp;
    p = p * 2.03 + vec3(13.7, -9.2, 5.3);
    amp *= 0.5;
  }
  return sum / max(norm, 1e-6);
}
// Values from Studio.airSamples, stored after the lights.
vec4 airSample(int i) {
  GpuEmitter e=emitters[countsFlags.x+uint(i>>2)];
  int k=i&3;
  return k==0 ? e.p0InvArea : k==1 ? e.eUCdf : k==2 ? e.eVDensity : e.nPiece;
}
""" & matHook & """

float dualEase(float a,float b,float t) {
  if (a==b) return t>=a ? 1.0 : 0.0;
  float u=clamp((t-a)/(b-a),0.0,1.0);
  return u*u*(3.0-2.0*u);
}
float dualFbm3(vec3 p) {
  return fbm3(p, 4, 0u);
}
float dualFbm2(vec3 p) {
  return fbm3(p, 2, 0u);
}
float dualRidged3(vec3 p) {
  float amp = 1.0, norm = 0.0, sum = 0.0;
  for (int i = 0; i < 4; i++) {
    float r = 1.0 - abs(valueNoise3(p, uint(i) * 137u));
    sum += r * r * amp;
    norm += amp;
    p = p * 2.1 + vec3(-7.4, 11.9, -3.1);
    amp *= 0.5;
  }
  return sum / max(norm, 1e-6);
}
float dualRidged2(vec3 p) {
  float amp = 1.0, norm = 0.0, sum = 0.0;
  for (int i = 0; i < 2; i++) {
    float r = 1.0 - abs(valueNoise3(p, uint(i) * 137u));
    sum += r * r * amp;
    norm += amp;
    p = p * 2.1 + vec3(-7.4, 11.9, -3.1);
    amp *= 0.5;
  }
  return sum / max(norm, 1e-6);
}
float dualVoronoi2(vec3 p) {
  vec3 fp = floor(p);
  ivec3 ip = ivec3(fp);
  vec2 f = p.xy - fp.xy;
  float minD2 = 1e9;
  for (int oy = -1; oy <= 1; oy++) {
    for (int ox = -1; ox <= 1; ox++) {
      ivec3 c = ip + ivec3(ox, oy, 0);
      vec2 r = vec2(
        0.5 + (hash3f(c, 0x11u) - 0.5) * 0.75,
        0.5 + (hash3f(c, 0x29u) - 0.5) * 0.75
      );
      vec2 d = vec2(float(ox), float(oy)) + r - f;
      minD2 = min(minD2, dot(d, d));
    }
  }
  return clamp(sqrt(max(minD2, 0.0)), 0.0, 1.0);
}
float dualVoronoi2Cell(vec3 p) {
  vec3 fp = floor(p);
  ivec3 ip = ivec3(fp);
  vec2 f = p.xy - fp.xy;
  float minD2 = 1e9;
  ivec3 bestC = ip;
  for (int oy = -1; oy <= 1; oy++) {
    for (int ox = -1; ox <= 1; ox++) {
      ivec3 c = ip + ivec3(ox, oy, 0);
      vec2 r = vec2(
        0.5 + (hash3f(c, 0x11u) - 0.5) * 0.75,
        0.5 + (hash3f(c, 0x29u) - 0.5) * 0.75
      );
      vec2 d = vec2(float(ox), float(oy)) + r - f;
      float d2 = dot(d, d);
      if (d2 < minD2) { minD2 = d2; bestC = c; }
    }
  }
  return hash3f(bestC, 0x71u);
}
float dualVoronoi3(vec3 p) {
  vec3 fp = floor(p);
  ivec3 ip = ivec3(fp);
  vec3 f = p - fp;
  float minD2 = 1e9;
  for (int oz = -1; oz <= 1; oz++) {
    for (int oy = -1; oy <= 1; oy++) {
      for (int ox = -1; ox <= 1; ox++) {
        ivec3 c = ip + ivec3(ox, oy, oz);
        vec3 r = vec3(
          0.5 + (hash3f(c, 0x11u) - 0.5) * 0.75,
          0.5 + (hash3f(c, 0x29u) - 0.5) * 0.75,
          0.5 + (hash3f(c, 0x53u) - 0.5) * 0.75
        );
        vec3 d = vec3(float(ox), float(oy), float(oz)) + r - f;
        minD2 = min(minD2, dot(d, d));
      }
    }
  }
  return clamp(sqrt(max(minD2, 0.0)), 0.0, 1.0);
}
float dualVoronoiCell(vec3 p) {
  vec3 fp = floor(p);
  ivec3 ip = ivec3(fp);
  vec3 f = p - fp;
  float minD2 = 1e9;
  ivec3 bestC = ip;
  for (int oz = -1; oz <= 1; oz++) {
    for (int oy = -1; oy <= 1; oy++) {
      for (int ox = -1; ox <= 1; ox++) {
        ivec3 c = ip + ivec3(ox, oy, oz);
        vec3 r = vec3(
          0.5 + (hash3f(c, 0x11u) - 0.5) * 0.75,
          0.5 + (hash3f(c, 0x29u) - 0.5) * 0.75,
          0.5 + (hash3f(c, 0x53u) - 0.5) * 0.75
        );
        vec3 d = vec3(float(ox), float(oy), float(oz)) + r - f;
        float d2 = dot(d, d);
        if (d2 < minD2) { minD2 = d2; bestC = c; }
      }
    }
  }
  return hash3f(bestC, 0x71u);
}
float dualPow(float a, float b) {
  return a <= 0.0 ? (b == 0.0 ? 1.0 : 0.0) : pow(a, b);
}
float dualAtan2(float y, float x) {
  return (y == 0.0 && x == 0.0) ? 0.0 : atan(y, x);
}
vec2 plateMiddle(ivec3 cell, vec2 rest) {
  return 0.5 + (vec2(hash3f(cell, 0x35u), hash3f(cell, 0x4du)) - 0.5) * 0.86 + rest;
}
float dualPlates(vec3 p) {
  ivec3 ip = ivec3(floor(p));
  vec2 f = p.xy - floor(p.xy);
  float best = 1e9;
  vec2 home = vec2(0.0);
  ivec2 h = ivec2(0);
  for (int oy = -1; oy <= 1; oy++) {
    for (int ox = -1; ox <= 1; ox++) {
      vec2 r = plateMiddle(ip + ivec3(ox, oy, 0), vec2(float(ox), float(oy)) - f);
      if (dot(r, r) < best) { best = dot(r, r); home = r; h = ivec2(ox, oy); }
    }
  }
  float edge = 1e9;
  for (int oy = h.y - 2; oy <= h.y + 2; oy++) {
    for (int ox = h.x - 2; ox <= h.x + 2; ox++) {
      if (ox == h.x && oy == h.y) continue;
      vec2 r = plateMiddle(ip + ivec3(ox, oy, 0), vec2(float(ox), float(oy)) - f);
      vec2 a = r - home;
      edge = min(edge, 0.5 * dot(home + r, a) / max(1e-6, length(a)));
    }
  }
  return clamp(edge, 0.0, 1.0);
}
vec3 dualPerturbNormal(vec3 n, vec3 geoN, vec3 t, vec3 b, float dhDu, float dhDv) {
  vec3 raw = n - t * dhDu - b * dhDv;
  float r2 = dot(raw, raw);
  vec3 outN = r2 > 1e-12 ? raw * inversesqrt(r2) : n;
  float ng = dot(outN, geoN);
  if (ng < 0.08) {
    vec3 perp = outN - geoN * ng;
    float p2 = dot(perp, perp);
    if (p2 < 1e-12) {
      outN = geoN;
    } else {
      outN = geoN * 0.085 + perp * (0.99638095 * inversesqrt(p2));
    }
  }
  return outN;
}
// Mirror effects.noise3, which uses cubic easing and an unsigned lattice.
float hitLattice(ivec3 cell) {
  uvec3 v=uvec3(cell)*uvec3(73856093u,19349663u,83492791u);
  uint h=v.x^v.y^v.z;
  h=(h^(h>>16))*0x7feb352du;
  h=(h^(h>>15))*0x846ca68bu;
  return float((h^(h>>16))>>8)/16777216.0;
}
float hitNoise(vec3 p) {
  ivec3 i=ivec3(floor(p));
  vec3 f=fract(p);
  f=f*f*(3.0-2.0*f);
  vec2 rows;
  for(int k=0;k<2;k++){
    ivec3 a=i+ivec3(0,0,k),b=a+ivec3(0,1,0);
    rows[k]=mix(mix(hitLattice(a),hitLattice(a+ivec3(1,0,0)),f.x),
                mix(hitLattice(b),hitLattice(b+ivec3(1,0,0)),f.x),f.y);
  }
  return mix(rows.x,rows.y,f.z);
}
""" & irisHelpers & """
void epidermalRelief(vec3 h_rest,float h_span,float h_mask,inout vec3 h_dye,
                     inout float h_rough,inout vec3 h_slope) {
""" & epidermalBody & """
}
float cornealWeight(vec3 h_n,vec3 h_view,vec3 h_ray,float h_r2,float h_radius,float h_rough,float h_f0) {
""" & cornealBody & """
}
struct Probe { bool valid; vec3 moment; };
struct HitPoint { vec3 local,payload,normal,view; mat3 worldToLocal; Probe light; float u,pixelSpan; };
struct Response { vec3 dye; float roughness,coat,coatRoughness,sheen,ior; bool specularFromIor; float cornealF0; };
void applyHit(int slot,HitPoint h_p,float h_pupilScale,inout Response h_s) {
  switch(slot) {
""" & hitCases & """
    default:break;
  }
}
float surfaceCoord(vec3 abc,vec2 bary,bool wrap) {
  if (wrap && max(abc.x,max(abc.y,abc.z))-min(abc.x,min(abc.y,abc.z))>0.5)
    abc+=vec3(1.0)-step(vec3(0.5),abc);
  float t=abc.x+dot(abc.yz-abc.xx,bary);
  return wrap && t>=1.0 ? t-1.0 : t;
}
vec4 readCompactVarying(bool fromAtlas, uint idx) {
  uint rec = idx / 7u;
  uint lane = idx - rec * 7u;
  PrimaryMaterial pm = fromAtlas ? skin[rec] : detail[rec];
  if (lane == 0u) return pm.dyeRough;
  if (lane == 1u) return pm.normalPiece;
  if (lane == 2u) return pm.emissionMetal;
  if (lane == 3u) return pm.coatSheenSss;
  if (lane == 4u) return pm.deepF0;
  if (lane == 5u) return pm.shallowSun;
  return pm.shareOpacity;
}
void evalDual(inout GpuMaterial medium,int slot,GpuTri tri,vec2 bary,vec3 localP,vec3 worldP,float facing,float pixelSpan,
              inout vec3 albedo,inout vec3 glow,inout float roughness,inout float metal,
              inout float coat,inout float coatRoughness,inout float sheen,inout vec3 n,vec3 geoN,bool doRelief) {
  vec3 varyingP = vec3(0.0);
  float u, v;
  if (medium.grazing.w > 5.5) {
    PrimaryMaterial va = detail[int(tri.n0U1.w)];
    PrimaryMaterial vb = detail[int(tri.n1V1.w)];
    PrimaryMaterial vc = detail[int(tri.n2U2.w)];
    vec3 bw = vec3(1.0 - bary.x - bary.y, bary.x, bary.y);
    varyingP = va.dyeRough.xyz * bw.x + vb.dyeRough.xyz * bw.y + vc.dyeRough.xyz * bw.z;
    u = surfaceCoord(vec3(va.normalPiece.x, vb.normalPiece.x, vc.normalPiece.x), bary, tri.e1U0.w > 0.5);
    v = surfaceCoord(vec3(va.normalPiece.y, vb.normalPiece.y, vc.normalPiece.y), bary, tri.e2V0.w > 0.5);
  } else if (medium.grazing.w > 3.5) {
    bool fromAtlas = medium.grazing.w > 4.5;
    vec4 va = readCompactVarying(fromAtlas, floatBitsToUint(tri.n0U1.w));
    vec4 vb = readCompactVarying(fromAtlas, floatBitsToUint(tri.n1V1.w));
    vec4 vc = readCompactVarying(fromAtlas, floatBitsToUint(tri.n2U2.w));
    vec3 bw = vec3(1.0 - bary.x - bary.y, bary.x, bary.y);
    varyingP = va.xyz * bw.x + vb.xyz * bw.y + vc.xyz * bw.z;
    vec2 ua = unpackUnorm2x16(floatBitsToUint(va.w));
    vec2 ub = unpackUnorm2x16(floatBitsToUint(vb.w));
    vec2 uc = unpackUnorm2x16(floatBitsToUint(vc.w));
    u = surfaceCoord(vec3(ua.x, ub.x, uc.x), bary, tri.e1U0.w > 0.5);
    v = surfaceCoord(vec3(ua.y, ub.y, uc.y), bary, tri.e2V0.w > 0.5);
  } else {
    vec2 a=unpackUnorm2x16(floatBitsToUint(tri.n0U1.w));
    vec2 b=unpackUnorm2x16(floatBitsToUint(tri.n1V1.w));
    vec2 c=unpackUnorm2x16(floatBitsToUint(tri.n2U2.w));
    u=surfaceCoord(vec3(a.x,b.x,c.x),bary,tri.e1U0.w>0.5);
    v=surfaceCoord(vec3(a.y,b.y,c.y),bary,tri.e2V0.w>0.5);
  }
  switch(slot) {
""" & dualCases & """
    default: break;
  }
}

struct HitInfo {
  int piece;
  int primitive;
  vec2 bary;
  float dist;
  vec3 pos;
  vec3 normal;
  vec3 geomNormal;
  bool frontFace;
};

float hitBox(vec3 bMin, vec3 bMax, vec3 o, vec3 invD, float tMin, float tMax) {
  vec3 t0 = (bMin - o) * invD;
  vec3 t1 = (bMax - o) * invD;
  vec3 tSmall = min(t0, t1);
  vec3 tBig = max(t0, t1);
  float enter = max(tMin, max(tSmall.x, max(tSmall.y, tSmall.z)));
  float exitT = min(tMax, min(tBig.x, min(tBig.y, tBig.z)));
  return (exitT >= enter) ? enter : 1e30;
}

// Minimize the entry distance across all spheres in a round linear segment.
// Project before squaring to retain precision for sub-millimetre hair.
float strandHit(GpuTri tr, vec3 o, vec3 d, out vec3 normal, out float u) {
  vec3 v = tr.v0Piece.xyz - o, e = tr.e1U0.xyz;
  float vz = dot(v,d), ez = dot(e,d);
  vec3 r = v - d*vz, s = e - d*ez;
  float radius = tr.e1U0.w, dr = tr.e2V0.w - radius;
  float a = dot(s,s) - dr*dr;
  if (a > 1e-19) {
    float center = (radius*dr - dot(r,s))/a;
    vec3 q = r + center*s;
    float rad = radius + dr*center;
    float gap = rad*rad - dot(q,q);
    if (gap < 0.0) return 1e30;
    u = clamp(center - ez*sqrt(gap / (a*(a+ez*ez))), 0.0, 1.0);
  } else {
    // Parallel to the axis, or one endpoint contains the whole segment.
    float g0 = radius*radius - dot(r,r);
    float g1 = tr.e2V0.w*tr.e2V0.w - dot(r+s,r+s);
    u = (g0 < 0.0 || (g1 >= 0.0 && ez-sqrt(g1) < -sqrt(g0))) ? 1.0 : 0.0;
  }
  vec3 q = r + u*s;
  float rad = radius + u*dr;
  float gap = rad*rad - dot(q,q);
  if (gap < 0.0) return 1e30;
  float h = sqrt(gap);
  normal = normalize(-q - h*d);
  return vz + u*ez - h;
}

vec3 bakedColor(float code) {
  vec3 c = unpackUnorm4x8(uint(code)).rgb;
  return c*c;
}

#ifdef HARDWARE_QUERY
""" & (if hardware:querySource else:"") & """
#else
HitInfo traceBvh(vec3 o, vec3 d, float tMin, float tMax) {
  HitInfo hit;
  hit.piece = -1;
  hit.dist = tMax;
  hit.frontFace = true;
  vec3 invD = 1.0 / vec3(abs(d.x) > 1e-8 ? d.x : 1e-8,
                         abs(d.y) > 1e-8 ? d.y : 1e-8,
                         abs(d.z) > 1e-8 ? d.z : 1e-8);
  // Keep the decoded child/leaf range and full-precision box entry. The
  // parent already fetched both children and tested both boxes. A closer
  // primitive can only reduce hit.dist, so a deferred child needs just a
  // distance comparison. Only the farther sibling consumes a stack slot.
  ivec3 stack[64];
  int sp = 0;
  GpuBvhNode root = nodes[0];
  ivec2 info = floatBitsToInt(vec2(root.bMinLeft.w, root.bMaxCount.w));
  float tBox = hitBox(root.bMinLeft.xyz, root.bMaxCount.xyz, o, invD, tMin, hit.dist);
  while (true) {
    // Descend through internal nodes together before entering the primitive loop.
    // A miss or a closer hit also invalidates a previously saved entry.
    while (tBox < hit.dist && info.y == 0 && info.x >= 0) {
      GpuBvhNode a = nodes[info.x], b = nodes[info.x+1];
      float tL = hitBox(a.bMinLeft.xyz, a.bMaxCount.xyz, o, invD, tMin, hit.dist);
      float tR = hitBox(b.bMinLeft.xyz, b.bMaxCount.xyz, o, invD, tMin, hit.dist);
      ivec2 l = floatBitsToInt(vec2(a.bMinLeft.w, a.bMaxCount.w));
      ivec2 r = floatBitsToInt(vec2(b.bMinLeft.w, b.bMaxCount.w));
      // Keep the original right-first tie break along shared edges.
      if (max(tL,tR) < hit.dist)
        stack[sp++] = ivec3(tL<tR ? r : l, floatBitsToInt(max(tL,tR)));
      tBox=min(tL,tR);
      info=tL<tR ? l : r;
    }
    if (tBox < hit.dist && info.y > 0) {
      int count = info.y;
      int first = -info.x - 1;
      for (int i = 0; i < count; i++) {
        GpuTri tr = tris[first + i];
        uint owner = floatBitsToUint(tr.v0Piece.w);
        if (hasFibers && (owner & 0x80000000u) != 0u) {
          vec3 normal;
          float along;
          float t = strandHit(tr,o,d,normal,along);
          if (t > tMin && t < hit.dist) {
            hit.dist = t;
            hit.piece = int(owner & 0x7fffffffu);
            hit.primitive = first+i;
            hit.bary = vec2(along,0);
            hit.pos = o+d*t;
            hit.frontFace = true;
            hit.normal = normal;
            hit.geomNormal = normal;
          }
          continue;
        }
        vec3 pvec = cross(d, tr.e2V0.xyz);
        float det = dot(tr.e1U0.xyz, pvec);
        if (abs(det) < 1e-9) continue;
        float invDet = 1.0 / det;
        vec3 tvec = o - tr.v0Piece.xyz;
        float u = dot(tvec, pvec) * invDet;
        if (u < 0.0 || u > 1.0) continue;
        vec3 qvec = cross(tvec, tr.e1U0.xyz);
        float v = dot(d, qvec) * invDet;
        if (v < 0.0 || u + v > 1.0) continue;
        float t = dot(tr.e2V0.xyz, qvec) * invDet;
        if (t > tMin && t < hit.dist) {
          hit.dist = t;
          hit.piece = int(owner);
          hit.primitive = first+i;
          hit.bary = vec2(u,v);
          vec3 gn = normalize(cross(tr.e1U0.xyz, tr.e2V0.xyz));
          vec3 sn = normalize(tr.n0U1.xyz * (1.0 - u - v) + tr.n1V1.xyz * u + tr.n2U2.xyz * v);
          hit.frontFace = dot(sn, d) <= 0.0;
          hit.normal = hit.frontFace ? sn : -sn;
          hit.geomNormal = dot(gn, hit.normal) >= 0.0 ? gn : -gn;
          hit.pos = o + d * t;
        }
      }
    }
    if (sp == 0) break;
    ivec3 item = stack[--sp];
    info = item.xy;
    tBox = intBitsToFloat(item.z);
  }
  return hit;
}

#endif
// Estimate unresolved slope variance from the Jacobian of interpolated
// normals in the triangle plane. A pupil disk has variance R²/4 per axis.
// Use the per-sample area and average the two slope axes for isotropic GGX.
float pupilVariance(HitInfo h,float z,uint samples) {
  float radius=upAperture.w*abs(1.0-z/max(rightFocal.w,1e-4));
  float pitch=2.0*eyeScale.w*z/float(dimsSppBounces.y);
  if (radius<=pitch) return 0.0;
  GpuTri t=tris[h.primitive];
  if ((floatBitsToUint(t.v0Piece.w)&0x80000000u)!=0u) return 0.0;
  vec3 a=t.e1U0.xyz,b=t.e2V0.xyz,area=cross(a,b);
  vec3 u=t.n1V1.xyz-t.n0U1.xyz,v=t.n2U2.xyz-t.n0U1.xyz;
  float slope2=dot(u,u)*dot(b,b)+dot(v,v)*dot(a,a)-2.0*dot(u,v)*dot(a,b);
  float variance=max(0.0,slope2)/max(1e-24,dot(area,area))*
      (radius*radius-pitch*pitch)/(8.0*float(samples));
  return min(variance,0.01);
}
float filteredRoughness(float r,float variance) {
  float alpha=r*r;
  return sqrt(sqrt(alpha*alpha+variance*(1.0-smoothstep(0.30,0.45,r))));
}
float ggxD(float ndh, float alpha) {
  float a2 = alpha * alpha;
  float den = ndh * ndh * (a2 - 1.0) + 1.0;
  return a2 / max(PI * den * den, 1e-18);
}
float ggxVis(float ndv, float ndl, float alpha) {
  float a2 = alpha * alpha;
  float lv = ndl * sqrt(ndv * ndv * (1.0 - a2) + a2);
  float ll = ndv * sqrt(ndl * ndl * (1.0 - a2) + a2);
  return 0.5 / max(lv + ll, 1e-8);
}
float pdfVndf(float ndv, float ndh, float alpha) {
  if (ndv <= 1e-6 || ndh <= 1e-6) return 0.0;
  float a2 = alpha * alpha;
  float g1 = 2.0 * ndv / (ndv + sqrt(a2 + (1.0 - a2) * ndv * ndv));
  return g1 * ggxD(ndh, alpha) / (4.0 * ndv);
}
float fresnelS(float f0, float c) {
  float om = clamp(1.0 - c, 0.0, 1.0);
  float om2 = om * om;
  return f0 + (1.0 - f0) * om2 * om2 * om;
}
float fresnelDiel(float cosI, float etaI, float etaT) {
  float c = clamp(cosI, 0.0, 1.0);
  float r = etaI / etaT;
  float sinT2 = r * r * max(0.0, 1.0 - c * c);
  if (sinT2 >= 1.0) return 1.0;
  float cosT = sqrt(max(0.0, 1.0 - sinT2));
  float rs = (etaI * c - etaT * cosT) / max(etaI * c + etaT * cosT, 1e-8);
  float rp = (etaT * c - etaI * cosT) / max(etaT * c + etaI * cosT, 1e-8);
  return 0.5 * (rs * rs + rp * rp);
}
float misPower(float a, float b) {
  float a2 = a * a, b2 = b * b;
  return (a2 + b2 <= 1e-24) ? 0.0 : a2 / (a2 + b2);
}

struct Optics { float f0; float scatter; float solarShare; bool exitDiffuse; };

vec3 evalBsdf(Optics optics, vec3 n, vec3 v, vec3 l, vec3 albedo, float rough, float metal, float coat, float coatRough, float sheen) {
  float ndl = dot(n, l);
  if (ndl <= 0.0) return vec3(0.0);
  if (optics.exitDiffuse) return vec3(1.0/PI);
  float ndv = max(dot(n, v), 1e-5);
  vec3 hSum = v + l;
  float hLen = length(hSum);
  if (hLen <= 1e-6) return vec3(0.0);
  vec3 h = hSum / hLen;
  float ndh = max(dot(n, h), 0.0);
  float vdh = clamp(dot(v, h), 0.0, 1.0);
  float omv = 1.0 - vdh;
  float fPow = omv * omv * omv * omv * omv;
  float a = rough * rough;
  float dBase = ggxD(ndh, a);
  float vBase = ggxVis(ndv, ndl, a);
  float coatSpec = 0.0, coatTrans = 1.0;
  if (coat > 0.0) {
    float ac = coatRough * coatRough;
    float fc = 0.04 + 0.96 * fPow;
    coatSpec = coat * ggxD(ndh, ac) * ggxVis(ndv, ndl, ac) * fc;
    coatTrans = """ & (when defined(sculptPristine): "1.0 - coat * fc" else: "(1.0 - coat * fresnelS(0.04, ndv)) * (1.0 - coat * fresnelS(0.04, ndl))") & """;
  }
  vec3 f0 = mix(vec3(optics.f0), albedo, metal);
  vec3 f = f0 + (vec3(1.0) - f0) * fPow;
  vec3 kD = (vec3(1.0) - f) * (1.0 - metal);
  float edge=clamp(1.0-ndv,0.0,1.0);
  float velvet=0.30*sheen*2.0*max(1.0-ndh*ndh,0.001)/PI /
               max(4.0*(ndl+ndv-ndl*ndv),0.15);
  kD *= (1.0-optics.scatter)*(1.0-0.25*sheen*edge*edge*edge);
  vec3 baseVal = kD * albedo / PI + dBase * vBase * f +
                 velvet*(0.72+0.28*albedo)*(1.0-metal);
  return baseVal * coatTrans + vec3(coatSpec);
}

void lobeProbs(Optics optics, vec3 n, vec3 v, vec3 albedo, float metal, float coat, out float pDiff, out float pSpec, out float pCoat) {
  float ndv = max(dot(n, v), 1e-5);
  float wC = coat * fresnelS(0.04, ndv);
  float tr = 1.0 - wC;
  float aAvg = (albedo.r + albedo.g + albedo.b) / 3.0;
  float fB = fresnelS(optics.f0 * (1.0 - metal) + aAvg * metal, ndv);
  float wS = tr * max(fB, metal * 0.9);
  float wD = tr * (1.0 - metal) * (1.0 - fB) * max(0.05, aAvg);
  float tot = wC + wS + wD;
  if (tot <= 1e-7) { pDiff = 1.0; pSpec = 0.0; pCoat = 0.0; return; }
  pDiff = wD / tot; pSpec = wS / tot; pCoat = wC / tot;
}

float pdfBsdf(Optics optics, vec3 n, vec3 v, vec3 l, vec3 albedo, float rough, float metal, float coat, float coatRough) {
  float ndl = dot(n, l);
  if (ndl <= 0.0) return 0.0;
  float ndv = max(dot(n, v), 1e-5);
  vec3 hSum = v + l;
  float hLen = length(hSum);
  if (hLen <= 1e-6) return 0.0;
  vec3 h = hSum / hLen;
  float ndh = max(dot(n, h), 0.0);
  float pD, pS, pC;
  lobeProbs(optics,n, v, albedo, metal, coat, pD, pS, pC);
  if (optics.exitDiffuse) return ndl/PI;
  float p = pD * (1.0-optics.scatter) * (ndl / PI);
  if (pS > 0.0) p += pS * pdfVndf(ndv, ndh, rough * rough);
  if (pC > 0.0) p += pC * pdfVndf(ndv, ndh, coatRough * coatRough);
  return p;
}

vec3 sampleVndf(vec3 n, vec3 t, vec3 b, vec3 v, float alpha, float u1, float u2) {
  vec3 vh = normalize(vec3(alpha * dot(v, t), alpha * dot(v, b), max(dot(v, n), 1e-5)));
  float lsq = vh.x * vh.x + vh.y * vh.y;
  vec3 t1 = lsq > 1e-10 ? vec3(-vh.y, vh.x, 0.0) * inversesqrt(lsq) : vec3(1.0, 0.0, 0.0);
  vec3 t2 = cross(vh, t1);
  float r = sqrt(u1);
  float phi = TURN * u2;
  float p1 = r * cos(phi);
  float s = 0.5 * (1.0 + vh.z);
  float p2 = (1.0 - s) * sqrt(max(0.0, 1.0 - p1 * p1)) + s * (r * sin(phi));
  float pz = sqrt(max(0.0, 1.0 - p1 * p1 - p2 * p2));
  vec3 nh = t1 * p1 + t2 * p2 + vh * pz;
  vec3 hl = normalize(vec3(alpha * nh.x, alpha * nh.y, max(1e-6, nh.z)));
  vec3 hw = normalize(t * hl.x + b * hl.y + n * hl.z);
  return normalize(hw * (2.0 * dot(v, hw)) - v);
}

bool dualWritesOpacity(int slot) {
""" & dualOpacityMask & """}
float coverage(HitInfo h,vec3 rd) {
  if (!hasCoverage) return 1.0;
  GpuMaterial m=mats[h.piece];
  if (m.refractIorAbbe.w<=-2.0) {
    int slot=int(-m.refractIorAbbe.w)-1;
    if (!dualWritesOpacity(slot)) return clamp(m.shareOpacity.w,0.0,1.0);
    vec3 lp=vec3(dot(m.invCol0,vec4(h.pos,1)),dot(m.invCol1,vec4(h.pos,1)),dot(m.invCol2,vec4(h.pos,1)));
    float span=2.0*eyeScale.w*abs(dot(h.pos-eyeScale.xyz,fwdRatio.xyz))/float(dimsSppBounces.y);
    vec3 color=m.baseRough.rgb,glow=m.glowMetal.rgb;
    float rough=m.baseRough.w,metal=m.glowMetal.w,coat=m.coatSheenSss.x,cr=m.coatSheenSss.y,sh=m.coatSheenSss.z;
    vec3 tmpN=h.normal;
    evalDual(m,slot,tris[h.primitive],h.bary,lp,h.pos,
             clamp(dot(h.normal,-rd),0.0,1.0),span,color,glow,rough,metal,coat,cr,sh,tmpN,h.geomNormal,false);
  }
  return clamp(m.shareOpacity.w,0.0,1.0);
}

// Opaque triangles need no normal interpolation or nearest-hit search.
// For constant glass the product of interface transmissions is order independent.
#ifndef HARDWARE_QUERY
float solidVisibility(vec3 o, vec3 d, float tMin, float tMax) {
  float weight=1.0;
  uint layers=0u;
  vec3 invD = 1.0 / vec3(abs(d.x) > 1e-8 ? d.x : 1e-8,
                         abs(d.y) > 1e-8 ? d.y : 1e-8,
                         abs(d.z) > 1e-8 ? d.z : 1e-8);
  int stack[64];
  int sp = 0;
  stack[sp++] = 0;
  while (sp > 0) {
    int idx = stack[--sp];
    GpuBvhNode node = nodes[idx];
    if (hitBox(node.bMinLeft.xyz, node.bMaxCount.xyz, o, invD, tMin, tMax) >= tMax) continue;
    int count = floatBitsToInt(node.bMaxCount.w);
    int leftOrFirst = floatBitsToInt(node.bMinLeft.w);
    if (count == 0 && leftOrFirst < 0) continue;
    if (count > 0) {
      int first = -leftOrFirst - 1;
      for (int i = 0; i < count; i++) {
        GpuTri tr = tris[first + i];
        vec3 pvec = cross(d, tr.e2V0.xyz);
        float det = dot(tr.e1U0.xyz, pvec);
        if (abs(det) < 1e-9) continue;
        float invDet = 1.0 / det;
        vec3 tvec = o - tr.v0Piece.xyz;
        float u = dot(tvec, pvec) * invDet;
        if (u < 0.0 || u > 1.0) continue;
        vec3 qvec = cross(tvec, tr.e1U0.xyz);
        float v = dot(d, qvec) * invDet;
        if (v < 0.0 || u + v > 1.0) continue;
        float t = dot(tr.e2V0.xyz, qvec) * invDet;
        if (t > tMin && t < tMax) {
          vec2 glass=mats[floatBitsToUint(tr.v0Piece.w)].refractIorAbbe.xy;
          if (glass.x<=0.0 || ++layers>=countsFlags.w) return 0.0;
          float ratio=(glass.y-1.0)/(glass.y+1.0);
          weight*=glass.x*(1.0-ratio*ratio);
          if (weight<=1e-5) return 0.0;
        }
      }
    } else {
      stack[sp++] = leftOrFirst;
      stack[sp++] = leftOrFirst + 1;
    }
  }
  return weight;
}

#endif
float visibility(vec3 origin, vec3 ray, float limit) {
  float near=max(RAY_EPS,max(abs(origin.x),max(abs(origin.y),abs(origin.z)))*1e-6);
#ifndef HARDWARE_QUERY
  if (!hasCoverage && !hasFibers) return solidVisibility(origin,ray,near,limit);
  float weight=1.0;
  for (uint layer=0u;layer<countsFlags.w;layer++) {
    HitInfo blockHit=traceBvh(origin,ray,near,limit);
    if (blockHit.piece<0) return weight;
    GpuMaterial m=mats[blockHit.piece];
    float pass=1.0-coverage(blockHit,ray);
    if (pass==0.0 && m.refractIorAbbe.x>0.0) {
      float ior=m.refractIorAbbe.y;
      float ratio=(ior-1.0)/(ior+1.0);
      pass=m.refractIorAbbe.x*(1.0-ratio*ratio);
    }
    weight*=pass;
    if (weight<=1e-5) break;
    near=blockHit.dist+max(RAY_EPS,blockHit.dist*1e-6);
  }
  return 0.0;
#else
  if (near>=limit) return 1.0;
  if (!layeredShadows) return blocked(origin,ray,near,limit) ? 0.0 : 1.0;
  // Single-traversal Vulkan hardware shadow query:
  // - Opaque instances (FORCE_OPAQUE) terminate immediately on first hit inside the RT core!
  // - Non-opaque instances (FORCE_NO_OPAQUE + NO_DUPLICATE_ANY_HIT) invoke the candidate
  //   branch below once per glass/translucent/unseen triangle, accumulating transmission in-flight.
  rayQueryEXT q;
  rayQueryInitializeEXT(q,sceneTree,gl_RayFlagsTerminateOnFirstHitEXT,255u,origin,near,ray,limit);
  float weight=1.0;
  uint layers=0u;
  while (rayQueryProceedEXT(q)) {
    uint cand=rayQueryGetIntersectionTypeEXT(q,false);
    if (hasFibers && cand==gl_RayQueryCandidateIntersectionAABBEXT) {
      int id=rayQueryGetIntersectionInstanceCustomIndexEXT(q,false)+
             rayQueryGetIntersectionPrimitiveIndexEXT(q,false);
      vec3 normal;
      float along;
      float t=strandHit(tris[id],origin,ray,normal,along);
      if (t>near && t<limit) {
        int pIdx=int(floatBitsToUint(tris[id].v0Piece.w)&0x7fffffffu);
        float pass=hasCoverage ? (1.0-clamp(mats[pIdx].shareOpacity.w,0.0,1.0)) : 0.0;
        if (pass<=0.0) return 0.0;
        weight*=pass;
        if (weight<=1e-5 || ++layers>=countsFlags.w) return 0.0;
      }
    } else if (cand==gl_RayQueryCandidateIntersectionTriangleEXT) {
      int id=rayQueryGetIntersectionInstanceCustomIndexEXT(q,false)+
             rayQueryGetIntersectionPrimitiveIndexEXT(q,false);
      GpuTri tr=tris[id];
      int pIdx=int(floatBitsToUint(tr.v0Piece.w)&0x7fffffffu);
      GpuMaterial m=mats[pIdx];
      if (m.shareOpacity.w<0.0) {
        if (++layers>=countsFlags.w) return 0.0;
        continue;
      }
      float pass;
      if (hasCoverage && m.refractIorAbbe.w<=-2.0 && dualWritesOpacity(int(-m.refractIorAbbe.w)-1)) {
        HitInfo bh;
        bh.piece=pIdx;
        bh.primitive=id;
        bh.dist=rayQueryGetIntersectionTEXT(q,false);
        bh.pos=origin+ray*bh.dist;
        bh.bary=rayQueryGetIntersectionBarycentricsEXT(q,false);
        float u=bh.bary.x,v=bh.bary.y;
        vec3 gn=normalize(cross(tr.e1U0.xyz,tr.e2V0.xyz));
        vec3 sn=normalize(tr.n0U1.xyz*(1.0-u-v)+tr.n1V1.xyz*u+tr.n2U2.xyz*v);
        bh.frontFace=dot(sn,ray)<=0.0;
        bh.normal=bh.frontFace ? sn : -sn;
        bh.geomNormal=dot(gn,bh.normal)>=0.0 ? gn : -gn;
        pass=1.0-coverage(bh,ray);
      } else {
        pass=hasCoverage ? (1.0-clamp(m.shareOpacity.w,0.0,1.0)) : 0.0;
      }
      if (pass==0.0 && m.refractIorAbbe.x>0.0) {
        float ior=m.refractIorAbbe.y;
        float ratio=(ior-1.0)/(ior+1.0);
        pass=m.refractIorAbbe.x*(1.0-ratio*ratio);
      }
      weight*=pass;
      if (weight<=1e-5 || ++layers>=countsFlags.w) return 0.0;
    }
  }
  return rayQueryGetIntersectionTypeEXT(q,true)!=gl_RayQueryCommittedIntersectionNoneEXT ? 0.0 : weight;
#endif
}

vec3 directSun(Optics optics, HitInfo h, vec3 n, vec3 v, vec3 albedo, float rough,
               float metal, float coat, float coatRough, float sheen, inout uint rng) {
  if (!hasSun || sunDirOneMinusCos.w<=0.0) return vec3(0);
  vec3 axis=sunDirOneMinusCos.xyz;
  vec3 t=normalize(cross(axis,abs(axis.x)<0.9 ? vec3(1,0,0) : vec3(0,1,0)));
  float x=randNext(rng)*sunDirOneMinusCos.w;
  float phi=TURN*randNext(rng);
  vec3 ray=axis*(1.0-x)+(t*cos(phi)+cross(axis,t)*sin(phi))*sqrt(x*(2.0-x));
  float a=dot(n,ray);
  if (a*dot(h.geomNormal,ray)<=0.0) return vec3(0);
  float factor=a>0.0 ? (1.0-optics.solarShare)*a : -a*optics.solarShare;
  if (factor<=0.0) return vec3(0);
  vec3 f=a<0.0 ? albedo/PI : evalBsdf(optics,n,v,ray,albedo,rough,metal,coat,coatRough,sheen);
  return f*sunEnergyTotalW.rgb*(factor*visibility(liftOff(h.pos,a>0.0 ? h.geomNormal : -h.geomNormal),ray,1e30));
}

vec3 horizonColour(int i) {
  i&=""" & $(horizonSteps-1) & """;
  GpuEmitter e=emitters[uint(hazeShape.y)+uint(i>>2)];
  int k=i&3;
  return k==0 ? e.p0InvArea.rgb : k==1 ? e.eUCdf.rgb : k==2 ? e.eVDensity.rgb : e.nPiece.rgb;
}
// Share of a surface that survives the air in front of it, and the colour
// that replaces the rest. Keep in step with `hazed` in openair.nim.
vec3 throughHaze(vec3 d,float reach,float start,vec3 backdrop,out vec3 air) {
  float path=max(0.0,reach-start);
  air=backdrop;
  if (path<=0.0) return vec3(1);
  if (hazeShape.x>0.0) {
    if (length(d.xz)<1e-4) return vec3(1);
    float span=max(0.0,d.y*reach)/hazeShape.x;
    path*=span<1e-3 ? 1.0-span*(0.5-span/6.0) : (1.0-exp(-span))/span;
    float turn=atan(d.z,d.x)*""" & $(horizonSteps.float/6.283185307179586) & """;
    air=mix(horizonColour(int(floor(turn))),horizonColour(int(floor(turn))+1),fract(turn));
  }
  return exp(-distanceHaze.rgb*path);
}

// Point lights and spotlights: sconces, chandeliers, hearths, flares.
// Keep in step with `incident` in atmosphere.nim.
// On primary hits (sampleOne=false) or <=2 lamps, evaluate every lamp deterministically.
// On indirect bounces / tissue exits with >2 lamps, evaluate 1 uniform random lamp
// scaled by lampCount (unbiased, zero register bloat, cuts indirect shadow rays by lampCount x).
// Strength of one lamp here before anything blocks it.
float lampStrength(GpuEmitter lamp, vec3 pos, vec3 n, vec3 gn, out vec3 ray, out float dist) {
  float radius=lamp.p0InvArea.w;
  vec3 delta=lamp.p0InvArea.xyz-pos;
  float d2=dot(delta,delta);
  ray=vec3(0);dist=0.0;
  if (d2<1e-12 || dot(gn,delta)<=0.0) return 0.0;
  dist=sqrt(d2);
  ray=delta/dist;
  float ndl=dot(n,ray);
  if (ndl<=0.0) return 0.0;
  float strength=ndl/(d2+radius*radius);
  if (lamp.nPiece.x>0.0) {
    float c=-dot(ray,lamp.eUCdf.xyz);
    if (c<=lamp.eUCdf.w) return 0.0;
    strength*=smoothstep(lamp.eUCdf.w,lamp.eVDensity.w,c);
  }
  return strength;
}

// What gets through the mist and past everything in the way. One shadow ray.
float lampReach(GpuEmitter lamp, HitInfo h, vec3 ray, float dist) {
  float reach=1.0;
  if (hazeLow.w>0.0) {
    vec3 inv=1.0/mix(ray,vec3(1e-12),equal(ray,vec3(0)));
    vec3 a=(hazeLow.xyz-h.pos)*inv, b=(hazeHigh.xyz-h.pos)*inv;
    vec3 lo=min(a,b), hi=max(a,b);
    float near=max(0.0,max(lo.x,max(lo.y,lo.z)));
    float far=min(dist,min(hi.x,min(hi.y,hi.z)));
    reach=exp(-hazeLow.w*max(0.0,far-near));
  }
  float radius=lamp.p0InvArea.w;
  if (dist>radius+0.00025) reach*=visibility(liftOff(h.pos,h.geomNormal),ray,dist-radius);
  return reach;
}

vec3 directLamps(Optics optics, HitInfo h, vec3 n, vec3 v, vec3 albedo, float rough,
                 float metal, float coat, float coatRough, float sheen,
                 bool bounced, inout uint rng) {
  vec3 sum=vec3(0);
  if (!hasLamps || lampRange.y==0u) return sum;
  bool one=bounced && lampRange.y>1u;
  float total=0.0,keptWeight=0.0,keptStrength=0.0,keptDist=0.0;
  uint kept=0u;
  vec3 keptRay=vec3(0);
  for (uint i=0u;i<lampRange.y;i++) {
    GpuEmitter lamp=emitters[lampRange.x+i];
    vec3 ray;
    float dist;
    float strength=lampStrength(lamp,h.pos,n,h.geomNormal,ray,dist);
    if (strength<=0.0) continue;
    if (!one) {
      sum+=lamp.eVDensity.rgb*evalBsdf(optics,n,v,ray,albedo,rough,metal,coat,coatRough,sheen)*
        (strength*lampReach(lamp,h,ray,dist));
      continue;
    }
    // Keep one lamp by how much light it would send here, and trace only that.
    float w=strength*max(lamp.eVDensity.r,max(lamp.eVDensity.g,lamp.eVDensity.b));
    total+=w;
    if (randNext(rng)*total<w) { kept=i; keptWeight=w; keptStrength=strength; keptRay=ray; keptDist=dist; }
  }
  if (!one || keptWeight<=0.0) return sum;
  GpuEmitter lamp=emitters[lampRange.x+kept];
  return lamp.eVDensity.rgb*evalBsdf(optics,n,v,keptRay,albedo,rough,metal,coat,coatRough,sheen)*
    (keptStrength*(total/keptWeight)*lampReach(lamp,h,keptRay,keptDist));
}

// A hidden light lets every other light through, but its near side still
// covers its own far side. Without this a closed lamp counts twice.
bool hidesItself(uint piece,vec3 pos,vec3 dir,float far) {
  if (!hasCoverage || mats[piece].shareOpacity.w>=0.0) return false;
  float from=RAY_EPS;
  for (uint k=0u;k<8u;k++) {
#ifdef HARDWARE_QUERY
    HitInfo own=traceBvhMask(pos,dir,from,far,2u);
#else
    HitInfo own=traceBvh(pos,dir,from,far);
#endif
    if (own.piece<0) return false;
    if (uint(own.piece)==piece) return true;
    from=own.dist+max(RAY_EPS,own.dist*1e-6);
  }
  return false;
}

// Light linking. An unseen light may be for one run of pieces only.
float linkShare(uint light,int receiver) {
  if (!hasCoverage || mats[light].shareOpacity.w>=0.0) return 1.0;
  vec3 link=mats[light].shareOpacity.xyz;
  float r=float(receiver);
  return link.y<=link.x || (r>=link.x && r<link.y) ? 1.0 : link.z;
}

// Chance per square metre that a power-weighted draw lands on a glowing
// surface. Light rays and bounces that hit a lamp share this one density, so
// their weights always add up to one, whichever branch below took the sample.
float emitterDensity(float glowLum) { return glowLum/max(sunEnergyTotalW.w,1e-6); }

// A point on one glowing triangle: direction, distance and the two cosines.
// False when it cannot light this surface.
bool aimAt(GpuEmitter lt, vec3 pos, vec3 n, vec3 gn, inout uint rng,
           out vec3 dir, out float d2, out float ndl, out float cosL) {
  float r=sqrt(randNext(rng));
  float s=randNext(rng);
  vec3 delta=(lt.p0InvArea.xyz-pos)+lt.eUCdf.xyz*(r*(1.0-s))+lt.eVDensity.xyz*(r*s);
  d2=dot(delta,delta);
  dir=vec3(0);ndl=0.0;cosL=0.0;
  if (d2<=RAY_EPS*RAY_EPS) return false;
  dir=delta*inversesqrt(d2);
  ndl=dot(n,dir);
  if (ndl<=0.0 || dot(gn,dir)<=0.0) return false;
  cosL=abs(dot(lt.nPiece.xyz,dir));
  return cosL>1e-6;
}

// Light arriving from one sampled point, times `scale`. One shadow ray.
vec3 fromEmitter(Optics optics, GpuEmitter lt, vec3 dir, float d2, float cosL, float scale,
                 HitInfo h, vec3 n, vec3 view, vec3 albedo, float rough, float metal,
                 float coat, float coatRough, float sheen, bool useMis) {
  float dist=sqrt(d2);
  vec3 bsdf=evalBsdf(optics,n,view,dir,albedo,rough,metal,coat,coatRough,sheen);
  // Evaluate the unoccluded sample before launching a visibility ray.
  if (all(equal(bsdf,vec3(0)))) return vec3(0);
  float tol=max(RAY_EPS,dist*0.00001)+liftBy(h.pos)/max(cosL,0.001);
  float atten=visibility(liftOff(h.pos,h.geomNormal),dir,dist-tol);
  if (atten==0.0) return vec3(0);
  uint ePiece=floatBitsToUint(lt.nPiece.w);
  if (hidesItself(ePiece,h.pos,dir,dist-tol)) return vec3(0);
  float misW=useMis ? misPower(emitterDensity(lt.eVDensity.w)*d2/cosL,
                               pdfBsdf(optics,n,view,dir,albedo,rough,metal,coat,coatRough)) : 1.0;
  return bsdf*mats[ePiece].glowMetal.xyz*(atten*linkShare(ePiece,h.piece)*misW*scale);
}

// Every glowing mesh, however many. What the camera sees directly with a few
// lights gets a ray to each. Everything else draws candidates by power, keeps
// one by how much light its geometry really sends here, and traces one ray.
vec3 directLights(Optics optics, HitInfo h, vec3 n, vec3 view, vec3 albedo, float rough, float metal,
                  float coat, float coatRough, float sheen, bool useMis, bool bounced, inout uint rng) {
  uint nEm=countsFlags.x;
  if (nEm==0u) return vec3(0);
  vec3 dir;
  float d2,ndl,cosL;
  if (!bounced && nEm<=""" & $lightsInFull & """u) {
    vec3 acc=vec3(0);
    for (uint i=0u;i<nEm;i++) {
      GpuEmitter lt=emitters[i];
      if (aimAt(lt,h.pos,n,h.geomNormal,rng,dir,d2,ndl,cosL))
        acc+=fromEmitter(optics,lt,dir,d2,cosL,ndl*cosL/(d2*lt.p0InvArea.w),h,n,view,
                         albedo,rough,metal,coat,coatRough,sheen,useMis);
    }
    return acc;
  }
  uint tries=bounced ? """ & $bounceCandidates & """u : """ & $cameraCandidates & """u;
  float total=0.0,keptD2=0.0,keptCos=0.0;
  uint kept=0u;
  vec3 keptDir=vec3(0);
  for (uint m=0u;m<tries;m++) {
    float key=randNext(rng)*sunEnergyTotalW.w;
    uint lo=0u,hi=nEm-1u;
    while (lo<hi) {
      uint mid=(lo+hi)>>1u;
      if (key<emitters[mid].eUCdf.w) hi=mid;
      else lo=mid+1u;
    }
    if (!aimAt(emitters[lo],h.pos,n,h.geomNormal,rng,dir,d2,ndl,cosL)) continue;
    // Power cancels between the draw and the target. Geometry is what is left.
    float w=ndl*cosL/d2;
    total+=w;
    if (randNext(rng)*total<w) { kept=lo; keptDir=dir; keptD2=d2; keptCos=cosL; }
  }
  if (total<=0.0) return vec3(0);
  GpuEmitter lt=emitters[kept];
  return fromEmitter(optics,lt,keptDir,keptD2,keptCos,
                     total/(float(tries)*max(emitterDensity(lt.eVDensity.w),1e-12)),
                     h,n,view,albedo,rough,metal,coat,coatRough,sheen,useMis);
}

vec3 hemisphere(vec3 n,float c,float phi) {
  vec3 t=normalize(cross(n,abs(n.x)<0.9 ? vec3(1,0,0) : vec3(0,1,0)));
  return n*c+(t*cos(phi)+cross(n,t)*sin(phi))*sqrt(max(0.0,1.0-c*c));
}

float peak(vec3 v) { return max(v.x,max(v.y,v.z)); }

// Same RGB profile mixture and hero-channel free flight as scatterProfile
// and randomWalkSss in transport.nim. Radii are in world metres.
bool walkTissue(HitInfo entry,GpuMaterial m,vec3 albedo,float profile,inout uint rng,
                out HitInfo boundary,out vec3 weight) {
  vec3 share=m.shareOpacity.rgb;
  float p=dot(share,vec3(1.0/3.0));
  bool shallow=profile<p;
  vec3 radius=shallow ? m.shallowSun.rgb : m.deepF0.rgb;
  vec3 gain=shallow ? share/p : (1.0-share)/(1.0-p);
  vec3 a=clamp(albedo,0.001,0.999);
  vec3 alpha=clamp(1.0-exp(a*(-5.09406+a*(2.61188-a*4.31805))),0.0,0.999);
  vec3 sigma=1.0/max(radius,vec3(1e-5));
  vec3 inward=-entry.geomNormal;
  float phi=TURN*randNext(rng);
  vec3 dir=hemisphere(inward,sqrt(1.0-randNext(rng)),phi);
  vec3 pos=entry.pos+inward*(4.0*RAY_EPS);
  weight=vec3(1);
  for (int stepIdx=0;stepIdx<64;stepIdx++) {
    float total=dot(weight,vec3(1));
    if (total<=1e-12) return false;
    vec3 prob=weight/total;
    float u=randNext(rng);
    int k=u<prob.r ? 0 : u<prob.r+prob.g ? 1 : 2;
    float dist=-log(max(1e-7,randNext(rng)))/sigma[k];
    boundary=traceBvh(pos,dir,RAY_EPS,dist);
    vec3 trans=exp(-sigma*boundary.dist);
    if (boundary.piece>=0) {
      if (boundary.piece!=entry.piece) return false;
      float pdf=dot(prob,trans);
      if (pdf<=1e-12) return false;
      weight*=trans*gain/pdf;
      boundary.normal=-boundary.normal;
      boundary.geomNormal=-boundary.geomNormal;
      boundary.frontFace=true;
      return true;
    }
    pos+=dir*dist;
    float pdf=dot(prob,sigma*trans);
    if (pdf<=1e-12) return false;
    weight*=sigma*alpha*trans/pdf;
    float c=1.0-2.0*randNext(rng);
    dir=normalize(hemisphere(dir,c,TURN*randNext(rng)));
    if (stepIdx>=6) {
      float stay=min(0.95,peak(weight));
      if (stay<1e-4 || randNext(rng)>stay) return false;
      weight/=stay;
    }
  }
  return false;
}

#ifdef HARDWARE_QUERY
#ifdef WAVE_SPLIT
layout(push_constant) uniform Dispatch { uint firstGroupRow, sampleIndex; };
// One record per active band lane. The primary intersection and continuation
// never coexist. Store integer metadata bit-for-bit, including the RNG.
struct RayLane {
  vec4 a,b,c,d,extra;
  vec4 rgbSeed,albedoMoment,normalMoment;
};
layout(std430,binding=15) buffer PathBuffer {
#ifdef WAVE_COMPACT
  // xyz is a VkDispatchIndirectCommand. w bounds the partial last group.
  uvec4 dispatch;
#endif
  RayLane paths[];
};
#else
layout(push_constant) uniform Dispatch { uint firstGroupRow; };
#endif
#else
layout(location=0) uniform uint firstGroupRow;
#endif
#if defined(ADAPTIVE_DETAIL) && !defined(SHADE_ONLY)
shared uint tileLevel, tileLabel, nestedLens;
shared vec4 tileSurface;
layout(std430,binding=12) readonly buffer Uncertainty { vec4 estimates[]; };
#endif
void main() {
#ifdef SHADE_ONLY
#if defined(WAVE_COMPACT) && defined(WAVE_PRIMARY)
  // Reset even if every tile in this band skips this sample.
  if (gl_GlobalInvocationID.xy==uvec2(0u)) dispatch=uvec4(0,1,1,0);
#endif
#ifdef WAVE_COMPACT
  uint across=(dimsSppBounces.x+3u)/4u;
  uint queueBase=across*((dimsSppBounces.y+7u)/8u);
#endif
#if defined(WAVE_COMPACT) && defined(WAVE_CONTINUE)
  uint index=gl_WorkGroupID.x*32u+gl_LocalInvocationIndex;
  if (index>=dispatch.w) return;
  if (index==0u) {
    atomicAdd(lightingChanges.z,dispatch.w);
    atomicAdd(lightingChanges.w,dispatch.x);
  }
  // A queue entry identifies the original lane, including its RNG, lens,
  // history, accumulation and output. The indirect launch is one-dimensional.
  uint lane=jobs[queueBase+index];
  uint item=jobs[firstGroupRow*across+(lane>>5u)];
  uint px=(item&4095u)*4u+(lane&3u);
  uint py=((item>>12u)&2047u)*8u+((lane>>2u)&7u);
#else
  uint item=jobs[(firstGroupRow+gl_WorkGroupID.y)*gl_NumWorkGroups.x+gl_WorkGroupID.x];
  uint px=(item&4095u)*4u+gl_LocalInvocationID.x;
  uint py=((item>>12u)&2047u)*8u+gl_LocalInvocationID.y;
#endif
  uint tileLevel=(item>>23u)&3u,nestedLens=(item>>25u)&1u;
#elif defined(HARDWARE_QUERY)
  // Visit a short strip of neighbouring paths together. This permutes
  // whole workgroups only. Pixel RNG, guides and the two history tiles
  // still use the original sensor coordinates, including the last strip.
  uint order=gl_WorkGroupID.x+gl_WorkGroupID.y*gl_NumWorkGroups.x;
  uint strip=16u*gl_NumWorkGroups.y;
  uint left=16u*(order/strip);
  uint span=min(16u,gl_NumWorkGroups.x-left);
  uint local=order%strip;
  uint px=(left+local%span)*gl_WorkGroupSize.x+gl_LocalInvocationID.x;
  uint py=(firstGroupRow+local/span)*gl_WorkGroupSize.y+gl_LocalInvocationID.y;
#else
  uint px = gl_GlobalInvocationID.x;
  uint py = firstGroupRow * gl_WorkGroupSize.y + gl_GlobalInvocationID.y;
#endif
  uint W = dimsSppBounces.x;
  uint H = dimsSppBounces.y;
  bool inside=px<W && py<H;
#ifndef ADAPTIVE_DETAIL
  if (!inside) return;
#endif
  uint pixIdx = py * W + px;
  uint spp = dimsSppBounces.z;
  uint maxBounces = dimsSppBounces.w;
  uint fSeed = countsFlags.y;
  uint sx = pxSeed(px, py, 0u, fSeed);
  uint sy = pxSeed(px, py, 1u, fSeed);
  uint rng = (pixIdx+1u+fSeed)*2654435761u;
  bool disk=hasPupil && (countsFlags.z & 32u)!=0u && spp>1u && upAperture.w>0.0;
  bool singlePupil=hasPupil && (countsFlags.z & 64u)!=0u && spp==1u;
  float spin=disk ? randNext(rng) : 0.0;
  float offset=disk ? randNext(rng) : 0.0;

  float uBase = (2.0 * float(px) + 1.0) / float(W) - 1.0;
  float vBase = 1.0 - (2.0 * float(py) + 1.0) / float(H);
  vec3 sumRgb = vec3(0.0);
  vec3 sumAlb = vec3(0.0);
  vec3 sumNrm = vec3(0.0);
  float primDepth = 0.0;
  uint primLabel = 0u;

#ifndef SHADE_ONLY
  // The unjittered lens ray picks surfaces independently of colour sampling.
#ifdef ADAPTIVE_DETAIL
  uint level=0u;
  vec3 pickNormal=vec3(0);
#endif
  if (disk && inside) {
    vec3 rd=normalize(fwdRatio.xyz+(rightFocal.xyz*(uBase*fwdRatio.w)+upAperture.xyz*vBase)*eyeScale.w);
    float forwardZ=dot(rd,fwdRatio.xyz);
    float pickNear=clipPlanes.x/forwardZ;
    for (uint layer=0u;layer<countsFlags.w;layer++) {
      HitInfo centre=traceBvh(eyeScale.xyz,rd,pickNear,clipPlanes.y/forwardZ);
      if (centre.piece<0) break;
      float alpha=coverage(centre,rd);
      if (alpha>0.0) {
        primLabel=uint(centre.piece+1);
        primDepth=centre.dist*forwardZ;
#ifdef ADAPTIVE_DETAIL
        pickNormal=centre.normal;
        GpuMaterial mat=mats[centre.piece];
        bool fibre=(floatBitsToUint(tris[centre.primitive].v0Piece.w)&0x80000000u)!=0u;
        if (fibre || alpha<1.0 || mat.grazing.w<0.0) level=3u;
        else if (mat.grazing.w==2.0 || mat.coatSheenSss.w>0.0) level=1u;
#endif
        break;
      }
      pickNear=centre.dist+max(0.000002,centre.dist*1e-6);
    }
  }
#ifdef ADAPTIVE_DETAIL
  // One coherent budget per workgroup. Partial border groups must participate
  // in both barriers, but padding lanes neither vote nor write pixels.
  if (gl_LocalInvocationIndex==0u) {
    tileLevel=0u;
    tileLabel=primLabel;
    tileSurface=vec4(pickNormal,primDepth);
  }
  barrier();
  if (inside) {
    if (primLabel!=tileLabel || abs(primDepth-tileSurface.w)>0.012*primDepth ||
        (primLabel!=0u && dot(pickNormal,tileSurface.xyz)<0.90)) level=max(level,2u);
    if (level>0u) atomicMax(tileLevel,level);
  }
  barrier();
  if (gl_LocalInvocationIndex==0u) {
    uvec2 valid=min(gl_WorkGroupSize.xy,uvec2(W-px,H-py));
    uint area=valid.x*valid.y;
    uint base=min(tileLevel,2u),selected=base;
    nestedLens=uint(sampleBudget.w!=0u && (tileLevel==0u || tileLevel==2u));
    if (sampleBudget.w==2u && nestedLens!=0u && primLabel!=0u) {
      uint tile=(py/8u)*gl_NumWorkGroups.x+px/4u;
      vec4 prior=estimates[tile];
      if (prior.w==float(primLabel) && abs(prior.z-primDepth)<0.025*primDepth) {
        float donate=thresholds.x;
#ifdef CLASSIFY_ONLY
        // Estimate the direct-light spread separately from temporal change.
        // Unknown (one sample) keeps the normal policy. Only valid moving
        // edges can donate and no tier falls below its existing minimum.
        float spread=estimates[tile+gl_NumWorkGroups.x*gl_NumWorkGroups.y].x;
        if (base>0u && prior.y>=0.7 && prior.x>thresholds.w && spread>=0.0) {
          donate*=mix(1.20,0.72,smoothstep(0.05,0.24,spread));
          if (prior.x<thresholds.x && prior.x>=donate) atomicAdd(lightingChanges.x,area);
          if (prior.x>=thresholds.x && prior.x<donate) atomicAdd(lightingChanges.y,area);
        }
#endif
        if (prior.y>=0.25 && prior.x>thresholds.z) selected=2u;
        else if (prior.y>=0.25 && prior.x>thresholds.y) selected=max(base,1u);
        // A converged surface with no measurable change is already
        // stable. Switching its sample pattern can manufacture flicker.
        else if (prior.y>=0.7 && prior.x>thresholds.w && prior.x<donate && base>0u) selected=base-1u;
      }
    }
    // Only smooth tiles promote. Only geometric edges can give up rays.
    if (selected>base) atomicAdd(sampleChanges[selected-1u],area);
    if (selected<base) atomicAdd(sampleChanges.z,area);
    tileLevel=selected;
    atomicAdd(sampleCounts[selected],area);
#ifdef CLASSIFY_ONLY
    // A two-ended queue starts expensive work first. Each valid group
    // claims one unique slot. Its pixel coordinates own all RNG state.
    uint total=((W+3u)/4u)*((H+7u)/8u);
    uint slot;
    if (selected!=0u) slot=atomicAdd(sampleCounts.w,1u);
    else slot=total-1u-atomicAdd(sampleChanges.w,1u);
    jobs[slot]=(px/4u)|((py/8u)<<12u)|(selected<<23u)|(nestedLens<<25u);
#endif
  }
#ifndef CLASSIFY_ONLY
  barrier();
#endif
#endif
#endif
#ifdef CLASSIFY_ONLY
  if (inside) {outDepth[pixIdx]=primDepth;outLabels[pixIdx]=primLabel;}
#else
#ifdef ADAPTIVE_DETAIL
  if (!inside) return;
  spp=sampleBudget[tileLevel];
  if (spp==1u || nestedLens!=0u) {
    // Each delivery pixel sees all four quadrants of the pupil. Rotate
    // together and stratify squared radius independently. Opposite subpixels
    // get opposite angles. Keep the lighting stream untouched.
    uint seed=pxSeed(px>>1,py>>1,2u,fSeed);
    uint quadrant=((px^py)&1u)+2u*(py&1u);
    spin=randNext(seed)+0.25*float(quadrant);
    offset=fract(randNext(seed)+0.25*float((px&1u)+2u*(py&1u)));
  }
#endif

#ifdef SHADE_ONLY
  vec2 moments=vec2(0);
#endif
#ifdef WAVE_SPLIT
  if (sampleIndex>=spp) return;
#if !defined(WAVE_COMPACT) || !defined(WAVE_CONTINUE)
  uint lane=(gl_WorkGroupID.y*gl_NumWorkGroups.x+gl_WorkGroupID.x)*32u+gl_LocalInvocationIndex;
#endif
  // Stratified pupil positions depend only on pixel, seed and sample.
  // The separate scattering stream continues from the preceding sample.
#ifndef WAVE_PRIMARY
  if (sampleIndex>0u) {
    sumRgb=paths[lane].rgbSeed.xyz;
    rng=floatBitsToUint(paths[lane].rgbSeed.w);
  }
  #ifdef WAVE_LIGHT
  if (sampleIndex>0u)
  #endif
  {
    sumAlb=paths[lane].albedoMoment.xyz;
    sumNrm=paths[lane].normalMoment.xyz;
    moments=vec2(paths[lane].albedoMoment.w,paths[lane].normalMoment.w);
  }
#endif
  uint s=sampleIndex+uint(disk);
  {
#else
  for (uint s = uint(disk); s < spp+uint(disk); s++) {
#endif
#ifdef SHADE_ONLY
    float illumination=0.0;
#endif
    float jx = (s == 0u) ? 0.0 : (sobolDim0(s, sx) - 0.5);
    float jy = (s == 0u) ? 0.0 : (sobolDim1(s, sy) - 0.5);
    float dx = uBase * fwdRatio.w + jx * 2.0 / float(H);
    float dy = vBase + jy * 2.0 / float(H);
    vec3 lensOff = vec3(0.0);
    float lr = singlePupil ? sqrt(randNext(rng)) : s==0u ? 0.0 :
               disk ? sqrt((float(s)-1.0+offset)/float(spp)) : sqrt(randNext(rng));
#ifdef ADAPTIVE_DETAIL
    // Van der Corput in squared radius keeps the same ray prefix as a
    // tile changes tiers. Powers of two cover equal-area pupil strata.
    if (nestedLens!=0u)
      lr=sqrt(fract(offset+float(bitfieldReverse(s-1u)>>8u)/16777216.0));
#endif
    float la = TURN*(disk ? spin+0.381966011*float(s) : randNext(rng));
    if (hasPupil) lensOff = (rightFocal.xyz*cos(la)+upAperture.xyz*sin(la))*(lr*upAperture.w);
    vec3 ro = eyeScale.xyz + lensOff;
    vec3 rd = normalize(fwdRatio.xyz + (rightFocal.xyz * dx + upAperture.xyz * dy) * eyeScale.w - lensOff / max(rightFocal.w, 1e-4));

    float forwardZ=dot(rd,fwdRatio.xyz);
    // Each camera layer gets its own scattering path. Its coverage also
    // weights the guides, while picking uses the first non-zero surface.
    vec3 cameraO=ro,cameraD=rd;
    float cameraNear=clipPlanes.x/forwardZ, remaining=1.0;
#ifdef WAVE_PRIMARY
    HitInfo first=traceBvh(ro,rd,cameraNear,clipPlanes.y/forwardZ);
    paths[lane].a=vec4(first.dist,intBitsToFloat(first.piece),0,0);
    if (first.piece>=0) {
      paths[lane].a.zw=first.bary;
      paths[lane].b=vec4(first.pos,intBitsToFloat(first.primitive));
      paths[lane].c=vec4(first.normal,float(first.frontFace));
      paths[lane].d.xyz=first.geomNormal;
    }
    return;
#endif
#ifdef WAVE_LIGHT
    {
#else
    for (uint layer=0u;layer<(hasCoverage ? countsFlags.w : 1u) && remaining>=0.0001;layer++) {
#endif
      ro=cameraO;
      rd=cameraD;
      float layerWeight=remaining;
      vec3 throughput = vec3(1.0);
      vec3 rad = vec3(0.0);
      float prevPdf = 0.0;
      int lastPiece = -1; // The piece the ray left, which a linked light has to know.
      float pathRough = 0.0;
      int bonus = 4;
      int maxD = int(maxBounces);

#ifdef WAVE_LIGHT
      for (int depth=0; depth<1; depth++) {
        HitInfo h;
        h.dist=paths[lane].a.x;
        h.piece=floatBitsToInt(paths[lane].a.y);
        if (h.piece>=0) {
          h.bary=paths[lane].a.zw;
          h.pos=paths[lane].b.xyz;
          h.primitive=floatBitsToInt(paths[lane].b.w);
          h.normal=paths[lane].c.xyz;
          h.frontFace=paths[lane].c.w!=0.0;
          h.geomNormal=paths[lane].d.xyz;
        }
#else
      int firstDepth=0;
#ifdef WAVE_CONTINUE
      // Only the front layer has already seen light. Later coverage layers
      // start from the original camera ray, with their own full bounce budget.
      if (layer==0u) {
        firstDepth=1;
        ro=paths[lane].a.xyz; prevPdf=paths[lane].a.w;
        rd=paths[lane].b.xyz; pathRough=paths[lane].b.w;
        throughput=paths[lane].c.xyz; layerWeight=paths[lane].c.w;
        rad=paths[lane].d.xyz; bonus=int(paths[lane].d.w)&7; lastPiece=(int(paths[lane].d.w)>>3)-1;
        maxD=prevPdf>0.0 ? maxD+4-bonus : 0;
        cameraNear=paths[lane].extra.x; remaining=paths[lane].extra.y;
        illumination=paths[lane].extra.z; rng=floatBitsToUint(paths[lane].extra.w);
      }
#endif
      for (int depth = firstDepth; depth <= maxD; depth++) {
        HitInfo h = traceBvh(ro,rd,depth==0 ? cameraNear : RAY_EPS,depth==0 ? clipPlanes.y/forwardZ : 1e30);
#endif
        if (hasCoverage && depth>0) {
          uint skipped=0u;
          while (h.piece>=0) {
            // A negative opacity marks a light that only the camera misses.
            // One linked to other pieces is there only for its spill, so the rest
            // of the rays go on to the sky behind it.
            float alpha=mats[h.piece].shareOpacity.w<0.0 ? linkShare(uint(h.piece),lastPiece) : coverage(h,rd);
            if (alpha>=1.0 || randNext(rng)<alpha) break;
            if (++skipped>=countsFlags.w) break;
            h=traceBvh(ro,rd,h.dist+max(RAY_EPS,h.dist*1e-6),1e30);
          }
          if (skipped>=countsFlags.w) break;
        }
        if (h.piece < 0) {
          if (depth==0) remaining=0.0;
          vec3 delta=sunDirOneMinusCos.xyz-rd;
          if ((depth==0 || prevPdf==1e6) && sunDirOneMinusCos.w>0.0 &&
              dot(delta,delta)<=2.0*sunDirOneMinusCos.w)
            rad+=throughput*sunEnergyTotalW.rgb/(TURN*sunDirOneMinusCos.w)""" & (when defined(sculptPristine): "" else: "*clamp((0.014-distanceHaze.g)/0.008,0.0,1.0)") & """;
          if (depth == 0 || ((countsFlags.z & 4u) != 0u)) {
            vec3 bg = depth==0 && (countsFlags.z & 16u)==0u ?
              mix(zenithExposure.xyz,horizonPad.xyz,clamp(0.61-0.53*vBase+0.15*uBase,0.0,1.0)) :
              environmentAt(rd);
            rad += throughput * bg;
          }
          break;
        }
        if (hasHaze && (depth==0 || (hazeShape.x>0.0 && pathRough<=0.25))) {
          vec3 air;
          vec3 clear=throughHaze(rd,h.dist,depth==0 ? distanceHaze.w : 0.0,(countsFlags.z & 16u)==0u ?
            mix(zenithExposure.xyz,horizonPad.xyz,clamp(0.61-0.53*vBase+0.15*uBase,0.0,1.0)) :
            environmentAt(rd),air);
          rad+=throughput*air*(1.0-clear);
          throughput*=clear;
        }
        GpuMaterial m = mats[h.piece];
        vec3 albedo = m.baseRough.xyz;
        float rough = max(0.02, m.baseRough.w);
        vec3 glow = m.glowMetal.xyz;
        float metal = m.glowMetal.w;
        float coat = m.coatSheenSss.x;
        float coatRough = max(0.025, m.coatSheenSss.y);
        float sheen = m.coatSheenSss.z;
        float refractW = m.refractIorAbbe.x;
        float ior = max(1.0, m.refractIorAbbe.y);
        uint shaderId = floatBitsToUint(m.refractIorAbbe.w);
        vec3 n = h.normal;
        float facing=clamp(dot(n,-rd),0.0,1.0);
        // Baked callbacks have no live probe. Its first lane then holds
        // the uniform film reflectance instead of a light direction.
        float cornealF0=m.grazing.w<0.0 ? 0.0 : m.probe.x;
        if (m.refractIorAbbe.w==0.0 || m.refractIorAbbe.w<=-2.0) albedo=mix(albedo,m.grazing.rgb,sheen*(1.0-facing*facing));

        if (m.refractIorAbbe.w == -1.0) {
          GpuTri tr = tris[h.primitive];
          if (m.grazing.w<0.0) {
            HitPoint pt;
            if ((floatBitsToUint(tr.v0Piece.w)&0x80000000u)!=0u) {
              pt.payload=mix(tr.n0U1.xyz,tr.n1V1.xyz,h.bary.x);
              pt.u=0.0;
            } else {
              vec4 payload=detail[int(tr.n0U1.w)].dyeRough*(1.0-h.bary.x-h.bary.y)
                         +detail[int(tr.n1V1.w)].dyeRough*h.bary.x
                         +detail[int(tr.n2U2.w)].dyeRough*h.bary.y;
              pt.payload=payload.xyz;
              pt.u=payload.w;
            }
            pt.normal=n;
            pt.view=-rd;
            pt.worldToLocal=transpose(mat3(m.invCol0.xyz,m.invCol1.xyz,m.invCol2.xyz));
            pt.local=pt.worldToLocal*h.pos+vec3(m.invCol0.w,m.invCol1.w,m.invCol2.w);
            pt.pixelSpan=2.0*eyeScale.w*abs(dot(h.pos-eyeScale.xyz,fwdRatio.xyz))/float(H);
            pt.light=Probe(m.probe.w>0.0,m.probe.xyz);
            Response surf=Response(mix(albedo,m.grazing.rgb,sheen*(1.0-facing*facing)),
                                   rough,coat,coatRough,sheen,ior,false,0.0);
            applyHit(int(-m.grazing.w),pt,m.probe.w,surf);
            cornealF0=surf.cornealF0;
            albedo=surf.dye; rough=surf.roughness; coat=surf.coat;
            coatRough=surf.coatRoughness; sheen=surf.sheen;
            if (surf.specularFromIor) {
              float r=(surf.ior-1.0)/(surf.ior+1.0);
              m.deepF0.w=r*r;
            }
          } else if (m.grazing.w>0.0) {
            // Full response is interpolated below on the actual pupil hit.
          } else if ((floatBitsToUint(tr.v0Piece.w) & 0x80000000u) == 0u) {
            vec3 w = vec3(1.0-h.bary.x-h.bary.y,h.bary);
            albedo = bakedColor(tr.n0U1.w)*w.x + bakedColor(tr.n1V1.w)*w.y + bakedColor(tr.n2U2.w)*w.z;
            rough = max(0.02,dot(w,unpackUnorm4x8(uint(tr.e1U0.w)).rgb));
          } else {
            albedo = mix(bakedColor(tr.n0U1.w),bakedColor(tr.n1V1.w),h.bary.x);
            rough = max(0.02,mix(tr.n0U1.x,tr.n1V1.x,h.bary.x));
          }
        } else if (shaderId > 0u) {
          vec3 lp = vec3(dot(m.invCol0.xyz, h.pos) + m.invCol0.w,
                         dot(m.invCol1.xyz, h.pos) + m.invCol1.w,
                         dot(m.invCol2.xyz, h.pos) + m.invCol2.w);
          if (m.refractIorAbbe.w <= -2.0) {
            float span=2.0*eyeScale.w*abs(dot(h.pos-eyeScale.xyz,fwdRatio.xyz))/float(H);
            bool needRelief = (depth == 0) || (pathRough <= 0.25);
            evalDual(m,int(-m.refractIorAbbe.w)-1,tris[h.primitive],h.bary,lp,h.pos,
                     clamp(dot(n,-rd),0.0,1.0),span,albedo,glow,rough,metal,coat,coatRough,sheen,n,h.geomNormal,needRelief);
          } else {
            evalProceduralMaterial(shaderId, h.pos, lp, albedo, rough, metal, coat, coatRough, n);
          }
          n = normalize(n);
        }

        // Material results belong to the centre hit. Never bleed attributes
        // from a different object across a hair, eye or mouth silhouette.
        bool vertexResponse=m.grazing.w>0.0;
        if (hasDetail && m.refractIorAbbe.w == -1.0 &&
            (vertexResponse || (depth==0 && (countsFlags.z & 8u)!=0u))) {
          PrimaryMaterial sampleData;
          if (vertexResponse) {
            sampleData=blendResponse(tris[h.primitive],h.bary,m.grazing.w);
            if (m.grazing.w==2.0) {
              if (depth==0 && sampleData.normalPiece.w!=0.0) {
                float span=2.0*eyeScale.w*abs(dot(h.pos-eyeScale.xyz,fwdRatio.xyz))/
                           (float(H)*sqrt(max(0.06,facing)));
                if (span<""" & $grainCutoff & """) {
                  PrimaryMaterial bind=skin[int(tris[h.primitive].n0U1.w)-1];
                  vec3 rest=bind.dyeRough.xyz*(1.0-h.bary.x-h.bary.y)
                           + bind.normalPiece.xyz*h.bary.x+bind.emissionMetal.xyz*h.bary.y;
                  epidermalRelief(rest,span,sampleData.normalPiece.w,sampleData.dyeRough.xyz,
                                  sampleData.dyeRough.w,sampleData.normalPiece.xyz);
                }
              }
              vec3 d=mat3(m.invCol0.xyz,m.invCol1.xyz,m.invCol2.xyz)*sampleData.normalPiece.xyz;
              sampleData.normalPiece.xyz=d-n*dot(d,n);
            }
            sampleData.normalPiece.xyz=normalize(n+sampleData.normalPiece.xyz);
          } else sampleData=detail[pixIdx];
          if (vertexResponse || (sampleData.normalPiece.w==float(h.piece+1) && dot(sampleData.normalPiece.xyz,n)>0.7)) {
            albedo=sampleData.dyeRough.xyz;
            rough=max(0.02,sampleData.dyeRough.w);
            n=sampleData.normalPiece.xyz;
            glow=sampleData.emissionMetal.xyz;
            metal=sampleData.emissionMetal.w;
            coat=sampleData.coatSheenSss.x;
            coatRough=max(0.025,sampleData.coatSheenSss.y);
            sheen=sampleData.coatSheenSss.z;
            m.coatSheenSss=sampleData.coatSheenSss;
            m.deepF0=sampleData.deepF0;
            m.shallowSun=sampleData.shallowSun;
            m.shareOpacity=sampleData.shareOpacity;
          }
        }
        rough=max(0.045,rough);
        albedo=clamp(albedo,0.0,1.0);
""" & (when defined(sculptPristine): "" else: """
        if (refractW<=0.0 && !(cornealF0>0.0)) {
          // A smoothed normal can lean past the edge of a crest and face away from
          // the lens. Its mirror ray then goes into the ground and leaves a black line.
          float gv=dot(h.geomNormal,-rd), nv=dot(n,-rd);
          if (gv>1e-4 && nv<0.5*gv) n=normalize(n+h.geomNormal*(0.5-nv/gv));
        }
""") & """
        if (depth == 0) {
          cameraNear=h.dist+max(0.000002,h.dist*1e-6);
          layerWeight=hasCoverage ? remaining*clamp(m.shareOpacity.w,0.0,1.0) : 1.0;
          remaining-=layerWeight;
          if (layerWeight<=0.0) break;
          if (s == 0u && primLabel==0u) {
            primLabel = uint(h.piece + 1);
            primDepth = h.dist * dot(rd, fwdRatio.xyz);
          }
          vec3 reflection=vec3(0);
          if (cornealF0>0.0 && eyeLamp.w>0.0) {
            vec3 delta=eyeLamp.xyz-h.pos;
            float d2=dot(delta,delta);
            if (d2>eyeLamp.w*eyeLamp.w) {
              float distance=sqrt(d2);
              vec3 ray=delta/distance;
              if (dot(h.geomNormal,ray)>0.0 && dot(n,ray)>0.0) {
                float weight=cornealWeight(n,-rd,ray,d2,eyeLamp.w,rough,cornealF0);
                reflection=eyeIntensity.rgb*(weight*visibility(h.pos,ray,distance));
              }
            }
            rad+=throughput*reflection;
          }
          sumAlb += (albedo+reflection)/(1.0+reflection)*layerWeight;
          sumNrm += n*layerWeight;
          rad += throughput*glow;
        } else if (dot(glow, glow) > 0.0) {
          float wBsdf = 1.0;
          if (countsFlags.x > 0u) {
            float cosL = abs(dot(h.geomNormal, rd));
            if (cosL > 1e-6) {
              float pArea = emitterDensity(dot(glow, vec3(0.2126, 0.7152, 0.0722)));
              float pLight = pArea * h.dist * h.dist / cosL;
              wBsdf = misPower(prevPdf, pLight);
            }
          }
          vec3 contrib = throughput * glow * wBsdf;
          if (depth >= 2) {
            float pk = max(contrib.r, max(contrib.g, contrib.b));
            if (pk > 12.0) contrib *= (12.0 / pk);
          }
          rad += contrib;
        }
        lastPiece = h.piece;

        vec3 view = -rd;
        if (refractW > 0.0 && randNext(rng) < refractW) {
          float etaI = h.frontFace ? 1.0 : ior;
          float etaT = h.frontFace ? ior : 1.0;
          float cosI = clamp(dot(view, n), 0.0, 1.0);
          float fD = fresnelDiel(cosI, etaI, etaT);
          vec3 nextD;
          float offSign = 1.0;
          if (randNext(rng) < fD) {
            nextD = normalize(n * (2.0 * cosI) - view);
          } else {
            float eta = etaI / etaT;
            float k = 1.0 - eta * eta * (1.0 - cosI * cosI);
            if (k <= 0.0) {
              nextD = normalize(n * (2.0 * cosI) - view);
            } else {
              nextD = normalize(rd * eta + n * (eta * cosI - sqrt(k)));
              offSign = -1.0;
              if (!h.frontFace) throughput *= albedo;
            }
          }
          if (bonus > 0) { maxD++; bonus--; }
          prevPdf = 1e6;
          ro = h.pos + h.geomNormal * (RAY_EPS * 2.0 * offSign);
          rd = nextD;
          continue;
        }

        if (depth==0 && disk && (countsFlags.z & 256u)!=0u &&
            (rough<0.45 || (coat>0.0 && coatRough<0.45))) {
          // The material must not change when a moving tile switches tiers.
          float variance=pupilVariance(h,h.dist*forwardZ,dimsSppBounces.z);
          if (variance>0.0) {
            rough=filteredRoughness(rough,variance);
            coatRough=filteredRoughness(coatRough,variance);
          }
        }
        if (depth > 0 && pathRough > 0.25) {
          rough = max(rough, pathRough * 0.65);
          coatRough = max(coatRough, pathRough * 0.45);
        }

        bool moreB = depth < maxD;
        float scatter=hasTissue && peak(m.deepF0.rgb)>1e-5 ? m.coatSheenSss.w : 0.0;
        Optics optics=Optics(m.deepF0.w,scatter,m.shallowSun.w,false);
        vec3 solar=throughput*directSun(optics,h,n,view,albedo,rough,metal,coat,coatRough,sheen,rng);
        if (hasLamps) solar+=throughput*directLamps(optics,h,n,view,albedo,rough,metal,coat,coatRough,sheen,depth>0,rng);
        rad+=solar;
        vec3 direct=throughput*directLights(optics,h,n,view,albedo,rough,metal,coat,coatRough,sheen,moreB,depth>0,rng);
        if (depth>0) direct*=12.0/max(12.0,max(direct.r,max(direct.g,direct.b)));
        rad+=direct;
#ifdef SHADE_ONLY
        if (depth==0) illumination+=layerWeight*dot(solar+direct,vec3(0.2126,0.7152,0.0722));
#endif
        if (!moreB && scatter<=0.0) break;

        vec3 axis = abs(n.x) < 0.9 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0);
        vec3 tang = normalize(cross(n, axis));
        vec3 bitang = cross(n, tang);
        float pD, pS, pC;
        lobeProbs(optics,n, view, albedo, metal, coat, pD, pS, pC);
        float ch = randNext(rng);
        float pWalk=pD*scatter;
        if (hasTissue && ch<pWalk) {
          HitInfo exitHit;
          vec3 weight;
          if (!walkTissue(h,m,albedo,ch/pWalk,rng,exitHit,weight)) break;
          float nv=max(dot(n,view),1e-5);
          float transmission=(1.0-coat*fresnelS(0.04,nv))*(1.0-fresnelS(optics.f0,nv));
          throughput*=weight*(scatter*(1.0-metal)*transmission/pWalk);
          if (peak(throughput)<1e-6) break;
          throughput*=8.0/max(8.0,peak(throughput));
          vec3 en=exitHit.normal;
          Optics diffuse=Optics(0.0,0.0,0.0,true);
          rad+=throughput*directSun(diffuse,exitHit,en,en,albedo,rough,metal,coat,coatRough,sheen,rng);
          if (hasLamps) rad+=throughput*directLamps(diffuse,exitHit,en,en,albedo,rough,metal,coat,coatRough,sheen,true,rng);
          vec3 indirect=throughput*directLights(diffuse,exitHit,en,en,albedo,rough,metal,coat,coatRough,sheen,moreB,true,rng);
          rad+=indirect*(12.0/max(12.0,peak(indirect)));
          if (!moreB) break;
          float phi=TURN*randNext(rng);
          rd=hemisphere(en,sqrt(1.0-randNext(rng)),phi);
          if (dot(en,rd)<=1e-6 || dot(exitHit.geomNormal,rd)<=1e-6) break;
          prevPdf=dot(en,rd)/PI;
          pathRough=1.0;
          ro=exitHit.pos+exitHit.geomNormal*RAY_EPS;
          continue;
        }
        if (!moreB) break;
        ch-=pWalk;
        float u1 = randNext(rng), u2 = randNext(rng);
        vec3 nextD;
        if (ch < pC) {
          nextD = sampleVndf(n, tang, bitang, view, coatRough * coatRough, u1, u2);
          pathRough = max(pathRough, coatRough);
        } else if (ch < pC + pS) {
          nextD = sampleVndf(n, tang, bitang, view, rough * rough, u1, u2);
          pathRough = max(pathRough, rough);
        } else {
          float ang = TURN * u1;
          nextD = normalize(n * sqrt(1.0 - u2) + (tang * cos(ang) + bitang * sin(ang)) * sqrt(u2));
          pathRough = 1.0;
        }
        float ndl = dot(n, nextD);
        if (ndl <= 1e-5 || dot(h.geomNormal, nextD) <= 1e-5) break;
        float pdf = pdfBsdf(optics,n, view, nextD, albedo, rough, metal, coat, coatRough);
        if (pdf <= 1e-7) break;
        vec3 bsdf = evalBsdf(optics,n, view, nextD, albedo, rough, metal, coat, coatRough, sheen);
        throughput *= bsdf * (ndl / pdf);
        float pk = max(throughput.r, max(throughput.g, throughput.b));
        if (pk < 1e-5) break;
        prevPdf = pdf;
        ro = liftOff(h.pos,h.geomNormal);
        rd = nextD;
      }
#ifdef WAVE_LIGHT
      // A positive PDF (including the delta sentinel) is assigned only
      // after a valid scatter. A terminated ray still contributes radiance.
#ifdef WAVE_COMPACT
      // A completed bounce may still leave another camera layer. Otherwise
      // resolve it here and skip both the state spill and the next pass.
      if ((prevPdf>0.0 && maxD>0) ||
          (hasCoverage && remaining>=0.0001 && countsFlags.w>1u)) {
        uint ticket=atomicAdd(dispatch.w,1u);
        jobs[queueBase+ticket]=lane;
        if ((ticket&31u)==0u) atomicAdd(dispatch.x,1u);
#else
      {
#endif
        paths[lane].a=vec4(ro,prevPdf);
        paths[lane].b=vec4(rd,pathRough);
        paths[lane].c=vec4(throughput,layerWeight);
        paths[lane].d=vec4(rad,float(bonus+8*(lastPiece+1)));
        paths[lane].extra=vec4(cameraNear,remaining,illumination,uintBitsToFloat(rng));
        paths[lane].albedoMoment=vec4(sumAlb,moments.x);
        paths[lane].normalMoment=vec4(sumNrm,moments.y);
        return;
      }
#endif
      sumRgb += rad*layerWeight;
    }
    if (hasCoverage && remaining>0.0) {
      vec3 bg=(countsFlags.z & 16u)==0u ?
        mix(zenithExposure.xyz,horizonPad.xyz,clamp(0.61-0.53*vBase+0.15*uBase,0.0,1.0)) :
        environmentAt(cameraD);
      vec3 delta=sunDirOneMinusCos.xyz-cameraD;
      if (sunDirOneMinusCos.w>0.0 && dot(delta,delta)<=2.0*sunDirOneMinusCos.w)
        bg+=sunEnergyTotalW.rgb/(TURN*sunDirOneMinusCos.w)""" & (when defined(sculptPristine): "" else: "*clamp((0.014-distanceHaze.g)/0.008,0.0,1.0)") & """;
      sumRgb+=remaining*bg;
    }
#ifdef SHADE_ONLY
    // Bound specular outliers before measuring within-pixel variance.
    float y=illumination/(0.18+illumination);
    moments+=vec2(y,y*y);
#if defined(WAVE_CONTINUE) || (defined(WAVE_COMPACT) && defined(WAVE_LIGHT))
    if (sampleIndex+1u<spp) {
      paths[lane].rgbSeed=vec4(sumRgb,uintBitsToFloat(rng));
      paths[lane].albedoMoment=vec4(sumAlb,moments.x);
      paths[lane].normalMoment=vec4(sumNrm,moments.y);
      return;
    }
#endif
#endif
  }

  float invSpp = 1.0 / float(spp);
#ifdef SCULPT_CAMERA_AIR
  // Integrate a participating medium on the central camera ray once,
  // in linear light before exposure. Depth is axial, distance is radial.
  vec3 airRay=normalize(fwdRatio.xyz+(rightFocal.xyz*(uBase*fwdRatio.w)+upAperture.xyz*vBase)*eyeScale.w);
  float airZ=dot(airRay,fwdRatio.xyz);
#ifdef SHADE_ONLY
  // The classification pass owns the depth guide in split dispatch.
  HitInfo airHit=traceBvh(eyeScale.xyz,airRay,clipPlanes.x/airZ,clipPlanes.y/airZ);
  for (uint k=0u;hasCoverage && k<4u && airHit.piece>=0 && mats[airHit.piece].shareOpacity.w<0.0;k++)
    airHit=traceBvh(eyeScale.xyz,airRay,airHit.dist+max(0.000002,airHit.dist*1e-6),clipPlanes.y/airZ);
  float airEnd=airHit.piece<0 ? clipPlanes.y/airZ : airHit.dist;
#else
  float airEnd=(primDepth>0.0 ? primDepth : clipPlanes.y)/airZ;
#endif
  float airMoment;
  vec4 air=cameraAir(eyeScale.xyz,airRay,airEnd,clipPlanes.z,airMoment);
#ifdef SCULPT_AIR_GLOWS
  // The medium shades itself. Its colour is already weighted by its opacity.
  sumRgb=(cameraHaze(airRay,airEnd,sumRgb*invSpp)*(1.0-air.a)+air.rgb)*float(spp);
#else
  vec3 scatter=air.rgb;
  if (air.a>0.006) {
    float sunShare=0.;
    float span=min(.79,min(airMoment,airEnd-airMoment)*.88);
    for(int j=-1;j<=1;j++){
      vec3 samplePos=eyeScale.xyz+airRay*(airMoment+float(j)*span);
#ifdef HARDWARE_QUERY
      if (!blocked(samplePos,sunDirOneMinusCos.xyz,.025,clipPlanes.y)) sunShare+=1./3.;
#else
      HitInfo shade=traceBvh(samplePos,sunDirOneMinusCos.xyz,.025,clipPlanes.y);
      if (shade.piece<0) sunShare+=1./3.;
#endif
    }
    scatter*=mix(vec3(.48,.52,.59),vec3(1.),sunShare);
  }
  sumRgb=mix(cameraHaze(airRay,airEnd,sumRgb*invSpp),scatter,air.a)*float(spp);
#endif
#endif
  float falloff = 1.0 - horizonPad.w * clamp(0.58*(uBase*uBase + vBase*vBase),0.0,1.0);
  outRgba[pixIdx] = vec4(sumRgb * invSpp * zenithExposure.w * falloff, 1.0);
  float guideW=1.0;
#ifdef SHADE_ONLY
  // The denoiser consumes RGB only. Carry one statistic in its padding.
  guideW=spp>1u ? max(0.0,(moments.y-moments.x*moments.x*invSpp)/float(spp-1u)) : -1.0;
#endif
  outAlbedo[pixIdx] = vec4(sumAlb * invSpp,guideW);
  outNormal[pixIdx] = vec4(sumNrm * invSpp, 1.0);
#ifndef SHADE_ONLY
  outDepth[pixIdx] = primDepth;
  outLabels[pixIdx] = primLabel;
#endif
#endif
}
"""

func buildPathTracerGlsl*(extraMaterialGlsl="",dualCases="",adaptive=false,builtinAir=false):string =
  ## Full source for offline validation. Live dispatch specializes the same
  ## code to the active scene and recompiles when its requirements change.
  var all:TransportFeatures
  for _,v in fieldPairs(all):v=true
  let hasCustomAir = "SCULPT_CAMERA_AIR" in extraMaterialGlsl or "cameraAir" in extraMaterialGlsl
  let matGlsl = if builtinAir and not hasCustomAir:
                  (if extraMaterialGlsl.len == 0: sculptAirGlsl else: extraMaterialGlsl & "\n" & sculptAirGlsl)
                else: extraMaterialGlsl
  pathSource(matGlsl,dualCases,all,adaptive=adaptive)

type
  BvhPrim = object
    source: int32
    bMin, bMax, centroid: Vec3

type BakedVertex = object
  color: float32
  roughness: uint32

func byteValue(x: float32): uint32 =
  uint32(clamp(x, 0'f32, 1'f32)*255'f32 + 0.5'f32)

proc bakeVertices(scene: Sculpture, piece: Piece, inv: Affine[World, Local],
                  height: int, mat: var GpuMaterial,
                  samples:ptr seq[PrimaryMaterial]=nil,reading=LightReading(),side=0): seq[BakedVertex] =
  # Evaluate Nim callbacks once per vertex. Reserve three 24-bit integers in
  # the unused UV lanes for sqrt-encoded RGB, and one for three roughnesses.
  let mesh = piece.mesh
  let m = piece.finish
  if height <= 0 or
     (m.shader == nil and m.dermis == nil and m.pigment == nil): return
  let curves = mesh.curveSegments.len > 0
  if curves and mesh.triangles.len > 0:
    raise newException(ValueError, "Use separate curve and surface pieces for GPU baking")
  let count=if curves:mesh.curveVertices.len else:mesh.vertices.len
  if count==0:return
  var sampleBase = 0
  if samples == nil:
    result.setLen(count)
  else:
    sampleBase = samples[].len
    samples[].setLen(sampleBase + count)
  let span = 2'f32*tan(scene.camera.vfovRad*0.5'f32)/float32(height)
  let eyePos = scene.camera.eye.rawVec3
  let tickVal = scene.tick
  let toWorld = piece.toWorld
  let anatPtr = if piece.anatomy == nil: nil else: addr piece.anatomy[]
  let hasVarying = mesh.varying.len > 0
  let hasStrain = mesh.strain.len > 0
  let hasMetrics = mesh.metrics.len > 0
  let curveVertsPtr = if curves: cast[ptr UncheckedArray[Vec4]](unsafeAddr mesh.curveVertices[0]) else: nil
  let vertsPtr = if not curves: cast[ptr UncheckedArray[Point[Local]]](unsafeAddr mesh.vertices[0]) else: nil
  let normsPtr = if not curves: cast[ptr UncheckedArray[Normal[Local]]](unsafeAddr mesh.normals[0]) else: nil
  let uvPtr = cast[ptr UncheckedArray[array[2, float32]]](unsafeAddr mesh.uv[0])
  let varPtr = if hasVarying: cast[ptr UncheckedArray[Vec3]](unsafeAddr mesh.varying[0]) else: nil
  let strPtr = if hasStrain: cast[ptr UncheckedArray[Vec3]](unsafeAddr mesh.strain[0]) else: nil
  let metPtr = if hasMetrics: cast[ptr UncheckedArray[StrainMetric]](unsafeAddr mesh.metrics[0]) else: nil
  let samplesPtr = if samples != nil: cast[ptr UncheckedArray[PrimaryMaterial]](addr samples[][sampleBase]) else: nil
  let bakedPtr = if samples == nil: cast[ptr UncheckedArray[BakedVertex]](addr result[0]) else: nil
  var glow: Vec3
  var corneal0 = 0'f32
  let glowPtr = addr glow
  let cornealPtr = addr corneal0
  var glowLock: Lock
  initLock(glowLock)
  let lockPtr = addr glowLock
  defer: deinitLock(glowLock)

  proc bakeRange(first, past: int) {.gcsafe, raises: [].} =
    var localGlow: Vec3
    for k in first..<past:
      let local = if curves:
          let q = curveVertsPtr[k]
          localPoint(q[0], q[1], q[2])
        else: vertsPtr[k]
      let pos = apply(toWorld, local)
      let delta = eyePos - pos.rawVec3
      let dist = max(length(delta), 1e-8'f32)
      let view = delta * (1'f32 / dist)
      # A fibre has no single surface normal before intersection. For the
      # material callback use its camera-facing side. GLSL shades the round hit.
      var n = view
      if not curves:
        let nl = normsPtr[k].rawVec3
        for j in 0..2:
          n[j] = nl[0]*inv.cols[j][0] + nl[1]*inv.cols[j][1] + nl[2]*inv.cols[j][2]
        let n2 = dot(n, n)
        n = if n2 < 1e-12'f32: vec3(0, 1, 0) else: n * (1'f32 / sqrt(n2))
      let facing = if side == 0: dot(n, view) else: side.float32
      if facing < 0'f32: n = n * -1'f32
      let uv = uvPtr[k]
      var surf = m.baseResponse(n, abs(facing), uv[0], uv[1], tickVal)
      var point = ShadingPoint(neckDye: m.neckDye, light: reading, position: pos, local: local, normal: surf.normal,
        anatomy: anatPtr,
        view: Direction[World](view), worldToLocal: inv, pixelSpan: span*dist,
        backFace: facing < 0'f32, params: m.params, u: uv[0], v: uv[1], facing: abs(facing), tick: tickVal)
      if hasVarying: point.varying = varPtr[k]
      if hasStrain: point.strain = strPtr[k]
      if hasMetrics: point.metric = metPtr[k]
      if m.shader != nil: m.shader(point, surf)
      if m.dermis != nil: m.dermis(point, surf)
      if k == 0: cornealPtr[] = surf.cornealF0
      localGlow = localGlow + surf.emission
      if samplesPtr != nil:
        var row = surf.packMaterial(0)
        let dn = surf.normal.rawVec3 - n
        row.normalPiece = [dn[0], dn[1], dn[2], 0'f32]
        samplesPtr[k] = row
        continue
      var rgb: uint32
      for j in 0..2:
        rgb = rgb or (byteValue(sqrt(max(0'f32, surf.dye[j]))) shl (8*j))
      bakedPtr[k] = BakedVertex(color: float32(rgb), roughness: byteValue(surf.roughness))
    acquire(lockPtr[])
    glowPtr[] = glowPtr[] + localGlow
    release(lockPtr[])

  if count >= 1024:
    acrossRows(count, bakeRange, least = 512)
  else:
    bakeRange(0, count)
  mat.probe[0] = corneal0
  mat.refractIorAbbe[3] = -1'f32
  for j in 0..2: mat.glowMetal[j] = glow[j] / float32(count)

include ./gpu_refit
when gpuRayQueries:
  include ./gpu_ray

type GpuScene = tuple[nodes:seq[GpuBvhNode],tris:seq[GpuTri],mats:seq[GpuMaterial],
                      emitters:seq[GpuEmitter],totalLightW:float32]

func traversalCost(nodes:openArray[GpuBvhNode]):float64 =
  # Normalize by root area so camera-independent uniform scale is harmless.
  for i,node in nodes:
    let d=node.bMax-node.bMin
    let area=float64(d[0]*d[1]+d[1]*d[2]+d[2]*d[0])
    result+=area*float64(max(1'i32,node.count))
    if i==0 and area<=0:return 0
  let d=nodes[0].bMax-nodes[0].bMin
  result/=float64(d[0]*d[1]+d[1]*d[2]+d[2]*d[0])

proc refit(layout:var BvhLayout,prims:openArray[BvhPrim],payload:openArray[GpuTri],scene:var GpuScene):bool =
  # Reuse only a permutation and tree shape. All attributes, lights and
  # bounds come from this exposure even for a same-count change of topology.
  if layout.order.len!=prims.len or layout.nodes.len==0:return false
  scene.tris.setLen(prims.len)
  for i in countdown(layout.nodes.high,0):
    template node:untyped=layout.nodes[i]
    var lo=[1e30'f32,1e30'f32,1e30'f32]
    var hi=[-1e30'f32,-1e30'f32,-1e30'f32]
    template extend(item:untyped) =
      for k in 0..2:
        lo[k]=min(lo[k],item.bMin[k])
        hi[k]=max(hi[k],item.bMax[k])
    if node.count>0:
      let first= -node.leftOrFirst-1
      for j in first..<first+node.count:
        let source=layout.order[j]
        scene.tris[j]=payload[source]
        extend(prims[source])
    else:
      let left=node.leftOrFirst
      extend(layout.nodes[left])
      extend(layout.nodes[left+1])
    node.bMin=lo
    node.bMax=hi
  if traversalCost(layout.nodes)>1.4*layout.cost:return false
  scene.nodes=layout.nodes
  true

const
  SplitBins = 8
  LeafSize = 4
  EmptyMin = [1e30'f32,1e30'f32,1e30'f32]
  EmptyMax = [-1e30'f32,-1e30'f32,-1e30'f32]

type SplitBin = object
  lo,hi:Vec3
  count:int

template growBounds(lo,hi,a,b:untyped) =
  for k in 0..2:
    lo[k]=if a[k]<lo[k]:a[k] else:lo[k]
    hi[k]=if b[k]>hi[k]:b[k] else:hi[k]

func mergeBin(dst:var SplitBin,src:SplitBin) {.inline.} =
  growBounds(dst.lo,dst.hi,src.lo,src.hi)
  dst.count+=src.count

func cost(bin:SplitBin):float32 {.inline.} =
  let e=bin.hi-bin.lo
  (e[0]*e[1]+e[1]*e[2]+e[2]*e[0])*bin.count.float32

proc chooseSplit(prims:openArray[BvhPrim],first,past:int,cMin,cMax:Vec3):tuple[axis:int,plane:float32] =
  # Sweep all three axes in a single pass over the primitive records.
  # Each candidate costs the surface area of its children times their
  # primitive counts. Fixed axis and bin order also settle ties on replay.
  const empty=SplitBin(lo:EmptyMin,hi:EmptyMax)
  var bins {.noinit.}:array[3,array[SplitBins,SplitBin]]
  var scales:Vec3
  for axis in 0..2:
    let extent=cMax[axis]-cMin[axis]
    if extent>1e-6'f32:scales[axis]=SplitBins.float32/extent
    for b in 0..<SplitBins:bins[axis][b]=empty
  for i in first..<past:
    template addToBin(axis:static[int]) =
      block:
        let index=clamp(int((prims[i].centroid[axis]-cMin[axis])*scales[axis]),0,SplitBins-1)
        template bin:untyped=bins[axis][index]
        growBounds(bin.lo,bin.hi,prims[i].bMin,prims[i].bMax)
        inc bin.count
    addToBin(0)
    addToBin(1)
    addToBin(2)
  result.axis= -1
  var best=Inf.float32
  for axis in 0..2:
    if scales[axis]==0:continue
    var right=empty
    var suffix:array[SplitBins,float32]
    for b in countdown(SplitBins-1,1):
      right.mergeBin(bins[axis][b])
      if right.count>0:suffix[b]=right.cost
    var left=empty
    for b in 0..<SplitBins-1:
      if bins[axis][b].count==0:continue
      left.mergeBin(bins[axis][b])
      if left.count==past-first:break
      let score=left.cost+suffix[b+1]
      if score<best:
        best=score
        result=(axis,cMin[axis]+float32(b+1)*((cMax[axis]-cMin[axis])/SplitBins.float32))

proc fillSubtree(prims:var seq[BvhPrim],nodes:var seq[GpuBvhNode],slot,first,count,depth:int) =
  var lo=EmptyMin
  var hi=EmptyMax
  var cMin=EmptyMin
  var cMax=EmptyMax
  for i in first..<first+count:
    growBounds(lo,hi,prims[i].bMin,prims[i].bMax)
    growBounds(cMin,cMax,prims[i].centroid,prims[i].centroid)
  nodes[slot]=GpuBvhNode(bMin:lo,bMax:hi)
  template leaf() =
    nodes[slot].leftOrFirst= -int32(first)-1
    nodes[slot].count=int32(count)
    return
  if count<=LeafSize or depth>=63:leaf() # Both GLSL stacks hold 64 entries.
  let (axis,plane)=chooseSplit(prims,first,first+count,cMin,cMax)
  if axis<0:leaf() # coincident centroids
  var mid=first
  var last=first+count-1
  while mid<=last:
    if prims[mid].centroid[axis]<plane:inc mid
    else:
      swap(prims[mid],prims[last])
      dec last
  # Rounding at large world coordinates can collapse the split plane.
  if mid==first or mid==first+count:mid=first+count div 2
  let child=nodes.len
  nodes[slot].leftOrFirst=int32(child)
  # Siblings must be adjacent and parents precede children for GPU refit.
  nodes.add GpuBvhNode()
  nodes.add GpuBvhNode()
  fillSubtree(prims,nodes,child,first,mid-first,depth+1)
  fillSubtree(prims,nodes,child+1,mid,first+count-mid,depth+1)

proc prepareBvh(scene:Sculpture,bakeHeight:int,shaderBindings:openArray[GpuShaderBinding],
                cache:ptr BvhLayout,stream:ptr StreamFrame=nil,warm=false,
                dualSamples:ptr seq[PrimaryMaterial]=nil):GpuScene =
  var capacity = 0
  for piece in scene.pieces:
    capacity += piece.mesh.triangles.len + piece.mesh.curveSegments.len
  let hardware=gpuRayQueries and stream!=nil
  var prims = newSeqOfCap[BvhPrim](if warm or hardware:0 else:capacity)
  # Partition only bounds and source indices. Resident triangles are
  # constructed directly on the device from local geometry and poses.
  var payload = newSeqOfCap[GpuTri](if stream==nil:capacity else:0)
  var totalW = 0.0'f64
  var programs:seq[SurfaceProgram]
  result.mats.setLen(scene.pieces.len)
  for idx, piece in scene.pieces:
    let m = piece.finish
    let invRes = inverse(piece.toWorld)
    if invRes.issues.len > 0: raise newException(ValueError, "Singular transform on GPU upload")
    let inv = invRes.value
    result.mats[idx] = GpuMaterial(
      baseRough: [m.base[0], m.base[1], m.base[2], m.roughness],
      glowMetal: [m.glow[0], m.glow[1], m.glow[2], m.metal],
      coatSheenSss: [m.coat, m.coatRoughness, m.sheen, m.sss],
      refractIorAbbe: [m.refract, (if m.ior >= 1'f32: m.ior else: 1.5'f32), m.abbe, 0'f32],
      grazing: [m.grazing[0],m.grazing[1],m.grazing[2],0'f32],
      deepF0: [m.sssRadius[0],m.sssRadius[1],m.sssRadius[2],0.04'f32],
      shallowSun: [0'f32,0,0,m.sunScatter], shareOpacity: (if m.unseen: [m.lightsFrom.float32,m.lightsTo.float32,m.spill,-1'f32] else: [0'f32,0,0,1-m.transmission]),
      params: m.params,
      invCol0: [inv.cols[0][0], inv.cols[1][0], inv.cols[2][0], inv.cols[3][0]],
      invCol1: [inv.cols[0][1], inv.cols[1][1], inv.cols[2][1], inv.cols[3][1]],
      invCol2: [inv.cols[0][2], inv.cols[1][2], inv.cols[2][2], inv.cols[3][2]],
    )
    let slot=programs.surfaceSlot(piece)
    if not activePiece(piece):
      if stream!=nil:stream.poses.add PoseStream()
      continue
    # IDs are one-based. Unbound callbacks may fall back to vertex colors.
    var baked: seq[BakedVertex]
    let useDualVarying = slot!=0 and m.program.readsVarying and piece.mesh.varying.len == piece.mesh.vertices.len and dualSamples != nil
    var dualBase = 0
    let binding = if m.shader == nil: -1 else: shaderBindings.find(m.shader)
    if slot!=0:
      result.mats[idx].refractIorAbbe[3] = -float32(slot+1)
      if stream==nil and useDualVarying:
        if dualSamples != nil:
          let canPack = m.program.independentOfUV or meshUvInUnit(piece.mesh)
          if canPack and int64(dualSamples[].len)*7+piece.mesh.vertices.len<int64(high(uint32)):
            result.mats[idx].grazing[3] = 4'f32
            dualBase = int(packCompactVarying(dualSamples[], piece.mesh, m.program.independentOfUV))
          else:
            result.mats[idx].grazing[3] = 6'f32
            dualBase = dualSamples[].len
            for vi in 0..<piece.mesh.vertices.len:
              let q = piece.mesh.varying[vi]
              let uvv = piece.mesh.uv[vi]
              dualSamples[].add PrimaryMaterial(
                dyeRough: [q[0], q[1], q[2], 0'f32],
                normalPiece: [uvv[0], uvv[1], 0'f32, 0'f32],
              )
    elif binding >= 0:
      result.mats[idx].refractIorAbbe[3] = cast[float32](uint32(binding+1))
    elif stream==nil:
      baked = bakeVertices(scene, piece, inv, bakeHeight, result.mats[idx])
    if stream!=nil:
      stream[].streamPiece(scene,piece,inv,bakeHeight,result.mats[idx])
    let glow = m.glow
    let glowLum = 0.2126'f64 * float64(glow[0]) + 0.7152'f64 * float64(glow[1]) + 0.0722'f64 * float64(glow[2])
    if hardware and not warm:
      cache.count+=piece.mesh.triangles.len+piece.mesh.curveSegments.len
    if (warm or hardware) and glowLum<=0:continue
    let cols = inv.cols
    if not warm and not hardware and piece.mesh.curveSegments.len > 0:
      var scale = 0'f32
      for k in 0..2:
        let c = piece.toWorld.cols[k]
        scale += sqrt(c[0]*c[0] + c[1]*c[1] + c[2]*c[2]) / 3'f32
      for seg in piece.mesh.curveSegments:
        let a = piece.mesh.curveVertices[seg]
        let b = piece.mesh.curveVertices[seg+1]
        let p = apply(piece.toWorld, localPoint(a[0], a[1], a[2])).rawVec3
        let q = apply(piece.toWorld, localPoint(b[0], b[1], b[2])).rawVec3
        let e = q - p
        let r0 = scale*a[3]
        let r1 = scale*b[3]
        if not (r0 > 0 and r1 > 0 and isFinite(r0) and isFinite(r1) and isFinite(p) and isFinite(q)):
          raise newException(ValueError, "Invalid GPU curve vertex on " & string(piece.id))
        var prim = BvhPrim(centroid: (p+q)*0.5'f32,source:prims.len.int32)
        if stream==nil:
          var gt = GpuTri(
            v0Piece: [p[0], p[1], p[2], cast[float32](uint32(idx) or 0x80000000'u32)],
            e1U0: [e[0], e[1], e[2], r0], e2V0: [0'f32, 0, 0, r1])
          if baked.len > 0:
            gt.n0U1[3] = baked[seg].color
            gt.n1V1[3] = baked[seg+1].color
            gt.n0U1[0] = float32(baked[seg].roughness)/255
            gt.n1V1[0] = float32(baked[seg+1].roughness)/255
          payload.add gt
        for k in 0..2:
          prim.bMin[k] = min(p[k]-r0, q[k]-r1)
          prim.bMax[k] = max(p[k]+r0, q[k]+r1)
        prims.add prim
    for tri in piece.mesh.triangles:
      let p0 = apply(piece.toWorld, piece.mesh.vertices[tri[0]]).rawVec3
      let p1 = apply(piece.toWorld, piece.mesh.vertices[tri[1]]).rawVec3
      let p2 = apply(piece.toWorld, piece.mesh.vertices[tri[2]]).rawVec3
      let e1 = p1 - p0
      let e2 = p2 - p0
      if glowLum>0:
        let cr=cross(e1,e2)
        let a2=length(cr)
        if a2>1e-9'f32:
          totalW+=0.5*float64(a2)*glowLum
          let en=cr*(1'f32/a2)
          result.emitters.add GpuEmitter(
            p0InvArea:[p0[0],p0[1],p0[2],2'f32/a2],
            eUCdf:[e1[0],e1[1],e1[2],float32(totalW)],
            eVDensity:[e2[0],e2[1],e2[2],float32(glowLum)],
            nPiece:[en[0],en[1],en[2],cast[float32](uint32(idx))])
      if warm or hardware:continue
      if stream==nil:
        func xfNorm(nl: Vec3): Vec3 =
          var nw: Vec3
          for k in 0..2: nw[k] = nl[0] * cols[k][0] + nl[1] * cols[k][1] + nl[2] * cols[k][2]
          if dot(nw, nw) < 1e-12'f32: vec3(0, 1, 0) else: unit(nw)
        let n0 = xfNorm(piece.mesh.normals[tri[0]].rawVec3)
        let n1 = xfNorm(piece.mesh.normals[tri[1]].rawVec3)
        let n2 = xfNorm(piece.mesh.normals[tri[2]].rawVec3)
        let uv0 = piece.mesh.uv[tri[0]]
        let uv1 = piece.mesh.uv[tri[1]]
        let uv2 = piece.mesh.uv[tri[2]]
        var gt = GpuTri(
          v0Piece: [p0[0], p0[1], p0[2], cast[float32](uint32(idx))],
          e1U0: [e1[0], e1[1], e1[2], uv0[0]],
          e2V0: [e2[0], e2[1], e2[2], uv0[1]],
          n0U1: [n0[0], n0[1], n0[2], uv1[0]],
          n1V1: [n1[0], n1[1], n1[2], uv1[1]],
          n2U2: [n2[0], n2[1], n2[2], uv2[0]],
        )
        if slot!=0:
          gt.e1U0[3]=float32(piece.mesh.wrapU)
          gt.e2V0[3]=float32(piece.mesh.wrapV)
          if useDualVarying:
            if result.mats[idx].grazing[3] > 5.5'f32:
              gt.n0U1[3]=float32(dualBase+tri[0])
              gt.n1V1[3]=float32(dualBase+tri[1])
              gt.n2U2[3]=float32(dualBase+tri[2])
            else:
              gt.n0U1[3]=cast[float32](uint32(dualBase+tri[0]))
              gt.n1V1[3]=cast[float32](uint32(dualBase+tri[1]))
              gt.n2U2[3]=cast[float32](uint32(dualBase+tri[2]))
          elif m.program.independentOfUV:
            gt.n0U1[3]=0
            gt.n1V1[3]=0
            gt.n2U2[3]=0
          else:
            gt.n0U1[3]=packedUV(uv0)
            gt.n1V1[3]=packedUV(uv1)
            gt.n2U2[3]=packedUV(uv2)
        elif baked.len != 0:
          let a = baked[tri[0]]
          let b = baked[tri[1]]
          let c = baked[tri[2]]
          gt.n0U1[3] = a.color
          gt.n1V1[3] = b.color
          gt.n2U2[3] = c.color
          gt.e1U0[3] = float32(a.roughness or (b.roughness shl 8) or (c.roughness shl 16))
        payload.add gt
      var bMin, bMax: Vec3
      for k in 0..2:
        bMin[k] = min(p0[k], min(p1[k], p2[k]))
        bMax[k] = max(p0[k], max(p1[k], p2[k]))
      prims.add BvhPrim(source: prims.len.int32, bMin: bMin, bMax: bMax,
                        centroid: (p0 + p1 + p2) * (1.0'f32 / 3.0'f32))
  result.totalLightW = float32(totalW)
  if warm or hardware:return
  if cache!=nil:cache.reused=false
  if prims.len == 0:
    result.nodes.add GpuBvhNode(bMin: [0'f32, 0, 0], leftOrFirst: -1, bMax: [0'f32, 0, 0], count: 0)
    return

  if cache!=nil:
    cache.reused=stream==nil and cache[].refit(prims,payload,result)
    if cache.reused:return

  var nodes = newSeqOfCap[GpuBvhNode](prims.len * 2)
  nodes.add GpuBvhNode()
  fillSubtree(prims,nodes,0,0,prims.len,0)
  result.nodes = move(nodes)
  if stream==nil:
    result.tris.setLen(prims.len)
    for i,p in prims:result.tris[i]=payload[p.source]
  if cache!=nil:
    if stream==nil:
      cache.nodes=result.nodes
      cache.cost=traversalCost(cache.nodes)
    cache.order.setLen(prims.len)
    for i,p in prims:cache.order[i]=p.source

proc buildSahBvh*(scene:Sculpture,bakeHeight=0,shaderBindings:openArray[GpuShaderBinding]=[]):GpuScene =
  ## Build the same full-depth, eight-bin surface-area hierarchy used
  ## by the GPU tracer. A leaf owns a contiguous range of primitives.
  ## Surface attributes are packed as they are for a real frame, then let go.
  var samples:seq[PrimaryMaterial]
  prepareBvh(scene,bakeHeight,shaderBindings,nil,dualSamples=addr samples)

proc initGpuPathTracer*(preferHardware = true, forceDeviceIdx = -1'i32): tuple[ok: bool, err: string, pt: GpuPathTracer] =
  when not defined(animWithGl):
    return (false, "CAP001: GPU path tracer unavailable in --core build (compile with -d:animWithGl)", GpuPathTracer())
  else:
    var errBuf = newString(1024)
    acquireGpuSlot()  # at most SCULPT_GPU_SLOTS (default 4) GPU processes at once
    let rc = sculpt_gpu_init(addr result.pt.raw, if preferHardware: 1'i32 else: 0'i32,
                             forceDeviceIdx, addr result.pt.rawLedger, cstring(errBuf), 1024'i32)
    noteGpuInitResult(rc == 0)
    result.pt.ledger = cast[GpuPtLedger](result.pt.rawLedger)
    if rc != 0:
      return (false, $cstring(errBuf), result.pt)
    result.pt.initialized = true
    result.pt.device = GpuPtDeviceInfo(
      vendor: $cast[cstring](addr result.pt.raw.info.vendor[0]),
      renderer: $cast[cstring](addr result.pt.raw.info.renderer[0]),
      platform: $cast[cstring](addr result.pt.raw.info.platform[0]),
      isDiscrete: result.pt.raw.info.is_discrete != 0,
      isSoftware: result.pt.raw.info.is_software != 0,
      deviceIndex: result.pt.raw.info.device_index,
      candidateCount: result.pt.raw.info.candidate_count,
      maxSsboBytes: result.pt.raw.info.max_ssbo_bytes,
      available: true,
    )
    result.ok = true

proc destroy*(pt: var GpuPathTracer) =
  when defined(animWithGl):
    if pt.initialized:
      when gpuRayQueries:
        if pt.rayState!=nil:
          sculpt_ray_close(pt.rayState,addr pt.raw)
          pt.rayState=nil
      sculpt_gpu_destroy(addr pt.raw, addr pt.rawLedger)
      pt.ledger = cast[GpuPtLedger](pt.rawLedger)
      pt.initialized = false
      pt.layout = BvhLayout()
      pt.plan = RefitPlan()
      pt.envValid = false
      pt.envUploaded = false
      pt.envCache.setLen(0)
      pt.shadows.close()
      when defined(sculptDevelopment):
        pt.hip=nil
        pt.owner=nil
        pt.previous=PrevSceneState()

proc openDiscreteGpu*(renderer: string): GpuPathTracer =
  ## EGL enumeration may change between boots. Fail before any dispatch if
  ## the requested model is missing, including on software-only machines.
  when not defined(animWithGl):
    raise newException(IOError, "CAP001: GPU capture requires -d:animWithGl")
  else:
    var wanted = renderer.strip.toLowerAscii
    if wanted.len == 0: raise newException(ValueError, "Specify a discrete GPU model")
    when defined(macosx):
      # A Mac has one GPU for films, and no film was written for it by name.
      var only = initGpuPathTracer()
      if only.ok: wanted = only.pt.device.renderer.toLowerAscii.split(" (",1)[0]
      only.pt.destroy()
    for idx in 0'i32..<16'i32:
      var candidate = initGpuPathTracer(forceDeviceIdx=idx)
      if not candidate.ok: continue
      let info = candidate.pt.device
      let model = info.renderer.toLowerAscii.split(" (",1)[0]
      if info.isDiscrete and not info.isSoftware and (model == wanted or model.endsWith(" " & wanted)):
        return move(candidate.pt)
      candidate.pt.destroy()
      if idx+1 >= info.candidateCount: break
    raise newException(IOError, "Discrete GPU unavailable: " & renderer)

when defined(animWithGl) and defined(sculptDevelopment):
  include ./gpu_finish

when defined(animWithGl):
  type SceneGeometry = object of RootObj
    ## One scene compared with the last, staged for the card. No graphics call is needed to
    ## make it, so it can be made for the next slice while the card is still tracing this one.
    pieces:pointer
    count,height,primitiveCount:int
    tick:Tick
    bindings:seq[GpuShaderBinding]
    warm,grown,streaming,newTopology:bool
    plan:RefitPlan
    frame:StreamFrame
    bvh:GpuScene
    topologySpans:seq[array[2,uint32]]
    timing:GpuPtTiming
    when gpuRayQueries:
      groups:seq[RayBatch]

  proc describes(g:SceneGeometry,scene:Sculpture,height:int,bindings:openArray[GpuShaderBinding]):bool =
    # The same pieces in the same memory, not merely an equal scene.
    g.count>0 and g.count==scene.pieces.len and g.pieces==unsafeAddr(scene.pieces[0]) and
      g.tick==scene.tick and g.height==height and g.bindings== @bindings

  proc readGeometry(pt:var GpuPathTracer,g:var SceneGeometry,scene:Sculpture,sky:Studio,height:int,
                    bindings:openArray[GpuShaderBinding],resident,hardware,bakeMaterials:bool,
                    primary:var seq[PrimaryMaterial]) =
    ## Takes the plan out of `pt`. It returns there only after a successful upload.
    g=SceneGeometry(count:scene.pieces.len,height:height,tick:scene.tick,bindings: @bindings)
    if g.count>0:g.pieces=unsafeAddr scene.pieces[0]
    var same:seq[bool]
    var foreseen:seq[Foreseen]
    g.warm=resident and pt.plan.foresee(scene,height,same,foreseen) and pt.plan.fixed.len==scene.pieces.len
    let warm=g.warm
    # A failed pose, upload or refit must never publish a half-updated cache.
    template newPlan:untyped=g.plan
    template frame:untyped=g.frame
    template timing:untyped=g.timing
    newPlan=move(pt.plan)
    var totalPrims=0
    for p in scene.pieces:
      if activePiece(p): totalPrims+=p.mesh.triangles.len+p.mesh.curveSegments.len
    let grewTriBuf=hardware and int64(totalPrims)*sizeof(GpuTri)>pt.raw.ssbo_caps[2]
    # Pieces came or went. With hardware rays the order is the scene's own, so everything
    # that did not change or shift is still good, here and on the card.
    g.grown=hardware and not warm and not grewTriBuf and newPlan.height==height and newPlan.batches.len>0
    let grown=g.grown
    if not warm:
      if grown:newPlan.fixed.setLen(0)
      else:
        newPlan=RefitPlan(height:height,bakes:move(newPlan.bakes))
        foreseen.setLen(0)
      if resident:
        pt.layout=BvhLayout()
        newPlan.parts.setLen(scene.pieces.len)
    frame=StreamFrame(cold:not warm,grown:grown,same:same,limit:pt.device.maxSsboBytes,sky:unsafeAddr sky,plan:addr newPlan)
    frame.data.beginStream(newPlan.positions)
    frame.data.foreseen=move(foreseen)
    frame.attributes.beginStream(newPlan.attributes)
    frame.samples=move(newPlan.liveSamples)
    frame.samples.setLen(0)
    if resident:
      frame.fixed=addr newPlan.fixed
      if not warm:
        newPlan.fixed.setLen(scene.pieces.len)
        for b in newPlan.bakes.mitems:b.used=false
        # Reserve the rest-space skin lattices before optional set samples.
        frame.budget=min(16777216,pt.device.maxSsboBytes.int div sizeof(PrimaryMaterial))
        for p in scene.pieces:
          let steps=skinSteps(p)
          if steps>0:frame.budget-=latticeSize(steps)*p.mesh.triangles.len
    g.bvh=prepareBvh(scene,(if resident or bakeMaterials or primary.len>0:height else:0),
                       bindings,addr pt.layout,(if resident:addr frame else:nil),warm,
                       dualSamples=(if resident:nil else:addr primary))
    if resident and not warm:
      for i in countdown(newPlan.bakes.high,0):
        if not newPlan.bakes[i].used:newPlan.bakes.del(i)
    g.streaming=resident and (warm or pt.layout.order.len+pt.layout.count>0)
    let streaming=g.streaming
    g.newTopology=not grown or 20*int64(pt.layout.count)>pt.raw.ssbo_caps[12]
    when gpuRayQueries:
      if hardware:
        g.groups=rayBatches(scene,frame.poses)
        timing.rayGroups=g.groups.len
        for group in g.groups:timing.rebuiltGroups+=group.dirty.int
    if streaming:
      if not warm:
        frame.topology=if hardware:newPlan.layout(scene,same,pt.layout.count,g.newTopology,g.topologySpans)
                       else:newPlan.schedule(pt.layout.order,g.bvh.nodes,scene)
        pt.layout=BvhLayout()
      timing.streamedPrimitives=int(newPlan.batches[0])
      timing.updatedPrimitives=frame.updated
      timing.facingPrimitives=frame.facing
      timing.geometryBytes=4*(frame.data.cursor+frame.attributes.cursor)
      timing.hitPrograms=frame.programs.len
      timing.callbackVertices=frame.callbackVertices
      timing.residentStrands=frame.residentStrands
      timing.materialVertices=frame.samples.len
      timing.stationaryVertices=frame.fixedCount
      timing.atlasSamples=frame.atlasCount
      timing.bakedSamples=frame.atlas.len
      timing.keptSkinSamples=frame.keptSkin
    timing.refitted=warm or pt.layout.reused
    g.primitiveCount=if streaming:timing.streamedPrimitives else:g.bvh.tris.len
    if int64(g.primitiveCount)*sizeof(GpuTri) > pt.device.maxSsboBytes:
      raise newException(ValueError, "GPU geometry exceeds device storage block limit")
    # Nothing points into the plan or the light any more, so the result can wait and move.
    frame.plan=nil
    frame.fixed=nil
    frame.sky=nil

proc renderGpu*(pt: var GpuPathTracer, scene: Sculpture, width, height: int, sky: Studio,
                spp = 64, frameSeed = 0'u32, extraMaterialGlsl = "", bakeMaterials = false,
                shaderBindings: openArray[GpuShaderBinding] = [],
                primaryWorkers=0,matchLightSampling=false,resident=false,output:ptr DeviceFrame=nil,
                adaptive=false,uncertainty=false):
                tuple[image: Image, guides: Guides, timing: GpuPtTiming] =
  ## `matchLightSampling` no longer changes anything. There is one light sampler for
  ## every scene. The argument stays only so that existing scenes still compile.
  when not defined(animWithGl):
    raise newException(IOError, "CAP001: renderGpu requires -d:animWithGl")
  else:
    if not pt.initialized: raise newException(ValueError, "GpuPathTracer not initialized")
    if width notin 1..16384 or height notin 1..16384 or width*height>16777216 or spp notin 1..1024 or
       sky.maxLayers notin 0..64 or primaryWorkers notin 0..64 or sky.diffuseBounces notin 0..8:
      raise newException(ValueError,"Invalid GPU sensor dimensions, samples, bounces or primary workers")

    let slices=if output==nil:1 else:max(1,output.slices)
    if output!=nil:
      if slices>1 and (output.slice notin 0..<slices or adaptive or uncertainty):
        raise newException(ValueError,"Expected a shutter slice with even sampling")
      if output.doubleSensor and (width mod 2!=0 or height mod 2!=0):
        raise newException(ValueError,"2x sensor requires even capture dimensions")
      if not resident or output.frame<0 or not (sky.bloom>=0 and sky.halation>=0 and sky.grain>=0 and
        sky.gradeBloomThreshold>=0 and isFinite(sky.gradeBloomThreshold) and
        isFinite(sky.bloom) and isFinite(sky.grain) and isFinite(sky.halation)):
        raise newException(ValueError,"Expected a native resident frame with valid film settings")
      if sky.gradeActive and (not isFinite(sky.gradeLift) or not isFinite(sky.gradeGamma) or
          not isFinite(sky.gradeGain) or not isFinite(sky.gradeContrast) or not isFinite(sky.gradeSaturation) or
          min(sky.gradeGain[0],min(sky.gradeGain[1],sky.gradeGain[2]))<0'f32):
        raise newException(ValueError,"Invalid GPU color grade settings")
    if resident and primaryWorkers!=0:
      raise newException(ValueError,"Resident GPU rendering excludes CPU primary rays")
    let tTotal0 = getMonoTime()
    let ownAir="SCULPT_CAMERA_AIR" in extraMaterialGlsl or "cameraAir" in extraMaterialGlsl
    let useBuiltinAir=gpuAir and not ownAir and (sky.air.bounded or sky.extinction!=default(Vec3))
    let missing=missingOnGpu(sky,ownAir)
    if missing!=pt.missing:
      if missing.len>0:stderr.writeLine("[gpu] This scene uses " & missing & ", which the GPU leaves out. Render it on the CPU to keep it.")
      pt.missing=missing
    let basis = cameraBasis(scene.camera)
    if basis.issues.len > 0: raise newException(ValueError, basis.issues[0].message)

    let budget=if adaptive or uncertainty:detailBudget(spp) else:[spp,spp,spp]
    let selective=(adaptive or uncertainty) and sky.stratifyLens and sky.aperture>0
    var feedback=0'u32
    var pressure=1'f32
    when defined(sculptDevelopment):
      if uncertainty and selective and output!=nil and output.history!=nil:
        let info=output.history.deviceHistory(pt.owner,output.frame,output.cut)
        if info.limit>1:
          feedback=1
          if info.reuse and pt.feedbackReady and pt.finishWidth==width and pt.finishHeight==height:
            feedback=2
            pressure=pt.pressure
    let hardware=gpuRayQueries and resident
    when gpuRayQueries:
      if not hardware and pt.rayState!=nil:
        sculpt_ray_close(pt.rayState,addr pt.raw)
        pt.rayState=nil
        pt.finishWidth=0
        pt.owner=nil
        pt.plan=RefitPlan()
    let effectiveMaterialGlsl =
      if useBuiltinAir:
        if extraMaterialGlsl.len == 0: sculptAirGlsl
        else: extraMaterialGlsl & "\n" & sculptAirGlsl
      else:
        extraMaterialGlsl
    let glsl=pathSource(effectiveMaterialGlsl,scene.surfaceCases,scene.features(sky,ownAir),
      (if resident:scene.hitCases else:""),selective,hardware,scene.surfaceOpacityMask)
    var errBuf=newString(2048)
    if not hardware and pt.compiledHash != glsl:
      let crc = sculpt_gpu_compile(addr pt.raw, cstring(glsl), addr pt.rawLedger, cstring(errBuf), 2048'i32)
      pt.ledger = cast[GpuPtLedger](pt.rawLedger)
      if crc != 0: raise newException(IOError, "GPU PT shader compile failed: " & $cstring(errBuf))
      pt.compiledHash = glsl

    var primary:seq[PrimaryMaterial]
    if primaryWorkers>0:
      for piece in scene.pieces:
        let m=piece.finish
        if m.program.glsl==nil and (m.pigment!=nil or m.dermis!=nil or
           (m.shader!=nil and m.shader notin shaderBindings)):
          let start=getMonoTime()
          if int64(width)*height*sizeof(PrimaryMaterial)>pt.device.maxSsboBytes:
            raise newException(ValueError,"GPU primary material buffer exceeds device storage block limit")
          var art=scene
          primary=primaryMaterials(art,width,height,sky,primaryWorkers)
          result.timing.primaryMs=float64((getMonoTime()-start).inMicroseconds)/1000
          break
    let tBvh0 = getMonoTime()
    let hasPrimaryRays = primary.len > 0
    var geometry:SceneGeometry
    let ahead=(ref SceneGeometry)(pt.ahead)
    if resident and ahead!=nil and ahead[].describes(scene,height,shaderBindings):
      geometry=move(ahead[])
    else:
      # A scene that was read ahead and never came took the plan with it. Start over.
      pt.readGeometry(geometry,scene,sky,height,shaderBindings,resident,hardware,bakeMaterials,primary)
    pt.ahead=nil
    if resident:primary=move(geometry.frame.samples)
    template frame:untyped=geometry.frame
    template newPlan:untyped=geometry.plan
    template bvh:untyped=geometry.bvh
    template topologySpans:untyped=geometry.topologySpans
    when gpuRayQueries:
      template groups:untyped=geometry.groups
    let (warm,grown,streaming,newTopology)=(geometry.warm,geometry.grown,geometry.streaming,geometry.newTopology)
    let primitiveCount=geometry.primitiveCount
    template adopt(field:untyped)=result.timing.field=geometry.timing.field
    adopt refitted
    adopt rayGroups
    adopt rebuiltGroups
    adopt streamedPrimitives
    adopt updatedPrimitives
    adopt facingPrimitives
    adopt geometryBytes
    adopt hitPrograms
    adopt callbackVertices
    adopt residentStrands
    adopt materialVertices
    adopt stationaryVertices
    adopt atlasSamples
    adopt bakedSamples
    adopt keptSkinSamples
    result.timing.bvhBuildMs = float64((getMonoTime() - tBvh0).inMicroseconds) / 1000.0

    let tUp0 = getMonoTime()
    var envLen = 0
    var envDirty = false
    if sky.environment!=nil:
      envLen = 256*128
      let clouds = sky.gpuClouds
      let cacheHit = pt.envValid and pt.envCache.len == envLen and
                     pt.envFunc == sky.environment and
                     pt.envAir == sky.openAir and pt.envClouds == clouds and
                     pt.envTick == scene.tick and pt.envEye == scene.camera.eye.rawVec3
      if not cacheHit:
        pt.envCache.setLen(envLen)
        var bare=sky.openAir
        if clouds:bare.cover=0
        let skyPtr = unsafeAddr sky
        let bareCopy = bare
        let eyePt = scene.camera.eye
        let tickVal = scene.tick
        let outPtr = cast[ptr UncheckedArray[Vec4]](addr pt.envCache[0])
        var badRow = false
        let badPtr = addr badRow
        acrossRows(128, proc(first, past: int) {.gcsafe, raises: [].} =
          for y in first..<past:
            let lat=(float32(y)-63.5'f32)*Turn/256'f32
            let cosLat = cos(lat)
            let sinLat = sin(lat)
            for x in 0..<256:
              let lon=(float32(x)-127.5'f32)*Turn/256'f32
              let d=worldDirection(cosLat*cos(lon),sinLat,cosLat*sin(lon))
              let c=if clouds:bareCopy.skyThrough(skyPtr[].environment,eyePt,d,tickVal)
                    else:skyPtr[].skyAt(eyePt,d,tickVal)
              if not isFinite(c): badPtr[] = true
              else: outPtr[y*256+x]=[c[0],c[1],c[2],1'f32]
        , least=8)
        if badRow:
          pt.envValid = false
          raise newException(ValueError,"Nonfinite GPU sky sample")
        pt.envValid = true
        pt.envFunc = sky.environment
        pt.envAir = sky.openAir
        pt.envClouds = clouds
        pt.envTick = scene.tick
        pt.envEye = scene.camera.eye.rawVec3
        envDirty = true
    else:
      pt.envUploaded = false
    let focal = if sky.focus > 0'f32: sky.focus else: length(scene.camera.eye - scene.camera.target)
    var params = GpuParams(
      sampleBudget:[uint32(budget[0]),uint32(budget[1]),uint32(budget[2]),feedback],
      thresholds:[0.025'f32,0.035'f32*pressure,0.065'f32*pressure,0.0005'f32],
      eyeScale: [scene.camera.eye.x, scene.camera.eye.y, scene.camera.eye.z, tan(scene.camera.vfovRad * 0.5'f32)],
      fwdRatio: [basis.value.forward.x, basis.value.forward.y, basis.value.forward.z, float32(width) / float32(height)],
      rightFocal: [basis.value.right.x, basis.value.right.y, basis.value.right.z, focal],
      upAperture: [basis.value.correctedUp.x, basis.value.correctedUp.y, basis.value.correctedUp.z, sky.aperture],
      dimsSppBounces: [uint32(width), uint32(height), uint32(spp), uint32(sky.diffuseBounces)],
      countsFlags: [uint32(bvh.emitters.len), frameSeed,
                    (if sky.spectral: 1'u32 else: 0'u32) or (if sky.bounceSky: 4'u32 else: 0'u32) or
                    (if hasPrimaryRays:8'u32 else:0'u32) or (if envLen>0:16'u32 else:0'u32) or
                    (if sky.stratifyLens:32'u32 else:0'u32) or (if sky.samplePupilOnce:64'u32 else:0'u32) or
                    (if output!=nil and slices==1:256'u32 else:0'u32),
                    uint32(if sky.maxLayers>0:sky.maxLayers else:12)],
      sunDirOneMinusCos: [sky.sun.axis[0], sky.sun.axis[1], sky.sun.axis[2], sky.sun.oneMinusCos],
      sunEnergyTotalW: [sky.sun.energy[0], sky.sun.energy[1], sky.sun.energy[2], bvh.totalLightW],
      horizonPad: [sky.horizon[0], sky.horizon[1], sky.horizon[2], sky.vignette],
      clipPlanes: [scene.camera.nearM,scene.camera.farM,float32(int64(scene.tick))/48000,0],
      eyeLamp: [sky.catchlight.position[0],sky.catchlight.position[1],sky.catchlight.position[2],sky.catchlight.radius],
      eyeIntensity: [sky.catchlight.intensity[0],sky.catchlight.intensity[1],sky.catchlight.intensity[2],0'f32],
      zenithExposure: [sky.zenith[0], sky.zenith[1], sky.zenith[2], sky.exposure],
    )
    if not streaming and bvh.tris.len == 0: bvh.tris.add GpuTri()
    if bvh.mats.len == 0: bvh.mats.add GpuMaterial()
    for i in countup(0,sky.airSamples.high,4):
      var lanes:array[4,Vec4]
      for k in i..min(i+3,sky.airSamples.high):lanes[k-i]=sky.airSamples[k]
      bvh.emitters.add GpuEmitter(p0InvArea:lanes[0],eUCdf:lanes[1],eVDensity:lanes[2],nPiece:lanes[3])
    if bvh.emitters.len == 0: bvh.emitters.add GpuEmitter()
    if sky.gpuClouds:
      let lanes=sky.openAir.cloudLanes(scene.camera.eye,scene.tick)
      params.cloudSun=lanes[0]
      params.cloudLight=lanes[1]
      params.cloudDrift=lanes[2]
    if gpuAir and (sky.openAir.hazy or sky.extinction!=default(Vec3)):
      let layered=sky.openAir.hazy
      let haze=if layered:sky.openAir.haze else:sky.extinction
      params.distanceHaze=[haze[0],haze[1],haze[2],sky.hazeStart]
      if layered:
        params.hazeShape=[sky.openAir.hazeHeight,bvh.emitters.len.float32,0,0]
        for i in countup(0,horizonSteps-1,4):
          var lanes:array[4,Vec4]
          for k in 0..3:
            let turn=float32(i+k)*Turn/horizonSteps
            let c=sky.openAir.horizonAir(sky.environment,scene.camera.eye,vec3(cos(turn),0,sin(turn)),scene.tick)
            if not isFinite(c):raise newException(ValueError,"Nonfinite GPU horizon colour")
            lanes[k]=[c[0],c[1],c[2],0'f32]
          bvh.emitters.add GpuEmitter(p0InvArea:lanes[0],eUCdf:lanes[1],eVDensity:lanes[2],nPiece:lanes[3])
    if gpuAir and sky.air.lit:
      let lamps=sky.air.lampLanes
      let haze=sky.air.hazeBounds
      params.lampRange=[uint32(bvh.emitters.len),uint32(lamps.len),0,0]
      params.hazeLow=haze[0]
      params.hazeHigh=haze[1]
      for l in lamps:
        bvh.emitters.add GpuEmitter(p0InvArea:l[0],eUCdf:l[1],eVDensity:l[2],nPiece:l[3])
    if useBuiltinAir:
      var airWorld: WorldMesh
      var airWorldPtr: ptr WorldMesh = nil
      if sky.air.bounded and scene.pieces.len > 0 and (sky.air.lit or sky.air.sunScatter > 0'f32):
        when defined(sculptPristine): airWorld = build(scene)
        else:
          airWorld = pt.shadows.follow(scene)
          result.timing.shadowMeshesBuilt = pt.shadows.built
          result.timing.shadowMeshesKept = pt.shadows.reused
        airWorldPtr = addr airWorld
      try:
        let airGrid = packGpuAirGrid(sky, scene.tick, airWorldPtr)
        airGrid.appendGpuAirGrid(bvh.emitters, params)
      finally:
        if airWorldPtr != nil: airWorld.close()

    template checkRc(rc: int32) =
      pt.ledger = cast[GpuPtLedger](pt.rawLedger)
      if rc != 0: raise newException(IOError, "GPU PT error: " & $cstring(errBuf))

    let nPix=width*height
    when gpuRayQueries:
      if hardware:
        # Match the physical buffer lengths before GL writes directly into
        # Vulkan storage. Slots 1, 5..7 and 12 alias refit-only bindings.
        var sizes:array[14,uint64]
        sizes[0]=sizeof(GpuParams).uint64
        # Empty geometry still uploads the neutral primitive for GL.
        # Spare room, so that a few more pieces do not mean a new buffer each time.
        let room=(max(1,primitiveCount)+65535) div 65536*65536
        sizes[2]=uint64((if int64(room)*sizeof(GpuTri)<=pt.device.maxSsboBytes:room else:primitiveCount)*sizeof(GpuTri))
        sizes[3]=uint64(bvh.mats.len*sizeof(GpuMaterial))
        sizes[4]=uint64(bvh.emitters.len*sizeof(GpuEmitter))
        sizes[8]=uint64(nPix*4)
        sizes[9]=sizes[8]
        sizes[10]=uint64(max(1,primary.len)*sizeof(PrimaryMaterial))
        sizes[11]=uint64(envLen*sizeof(Vec4))
        if feedback!=0:
          sizes[12]=uint64(((width+3) div 4)*((height+7) div 8)*32)
        sizes[13]=uint64(frame.atlas.len*sizeof(PrimaryMaterial))
        for bytes in sizes:
          if bytes>pt.device.maxSsboBytes.uint64:
            raise newException(ValueError,"Shared Vulkan buffer exceeds device limit")
        if sculpt_ray_begin(addr pt.rayState,addr pt.raw,addr sizes[0],
            cint(defined(sculptWavefront)),cint(defined(sculptCompactRays)),errBuf.cstring,2048)!=0:
          if pt.rayState!=nil:sculpt_ray_close(pt.rayState,addr pt.raw)
          pt.rayState=nil
          pt.finishWidth=0
          pt.owner=nil
          raise newException(IOError,"Vulkan buffer setup failed: " & $errBuf.cstring)
    checkRc sculpt_gpu_upload_ssbo(addr pt.raw, 0, addr params, int64(sizeof(GpuParams)), addr pt.rawLedger, cstring(errBuf), 2048'i32)
    template upload(slot:int,items:untyped) =
      block:
        let bytes=int64(items.len)*sizeof(items[0])
        if bytes>pt.device.maxSsboBytes:
          raise newException(ValueError,"GPU stream exceeds device storage block limit")
        if bytes>0:
          checkRc sculpt_gpu_upload_ssbo(addr pt.raw,slot,addr items[0],bytes,addr pt.rawLedger,cstring(errBuf),2048)
        else:
          checkRc sculpt_gpu_alloc_ssbo(addr pt.raw,slot,16,addr pt.rawLedger,cstring(errBuf),2048)
    if not warm:
      upload(1,bvh.nodes)
      if streaming:
        checkRc sculpt_gpu_alloc_ssbo(addr pt.raw,2,int64(primitiveCount)*sizeof(GpuTri),addr pt.rawLedger,cstring(errBuf),2048)
        if newTopology:upload(12,frame.topology)
        elif topologySpans.len>0:
          checkRc sculpt_gpu_patch_floats(addr pt.raw,12,cast[ptr float32](addr frame.topology[0]),
            int64(frame.topology.len),addr topologySpans[0][0],topologySpans.len.int32,cstring(errBuf),2048)
        upload(13,frame.atlas)
      else:upload(2,bvh.tris)
    upload(3,bvh.mats)
    upload(4,bvh.emitters)
    if streaming:
      template syncGeometry(slot:static[int],stream:untyped) =
        block:
          stream.values.setLen(stream.cursor)
          # GL-only previews overwrite these slots with camera guides.
          # Vulkan restores the original scratch storage between frames.
          let fits=if hardware:4*int64(stream.cursor)<=pt.raw.ssbo_caps[slot] else:stream.cursor<=stream.previousLen
          if not (warm or grown) or (output==nil and not hardware) or not fits:
            upload(slot,stream.values)
            result.timing.geometryUploadBytes+=4*stream.cursor
          else:
            let data=if stream.cursor==0:nil else:addr stream.values[0]
            let ranges=if stream.ranges.len==0:nil else:addr stream.ranges[0][0]
            for span in stream.ranges:
              result.timing.geometryUploadBytes+=4*int(span[1]-span[0])
            checkRc sculpt_gpu_patch_floats(addr pt.raw,slot,data,int64(stream.cursor),
              ranges,stream.ranges.len.int32,cstring(errBuf),2048)
      if frame.updated+frame.facing>0:
        upload(5,frame.poses)
        syncGeometry(6,frame.data)
        syncGeometry(7,frame.attributes)
        let batches=if frame.moved:newPlan.batches.len.uint32 else:1'u32
        checkRc sculpt_gpu_refit(addr pt.raw,refitSource.cstring,addr newPlan.batches[0],batches,
          addr result.timing.gpuRefitMs,addr pt.rawLedger,cstring(errBuf),2048)
      newPlan.positions=move(frame.data.values)
      newPlan.attributes=move(frame.attributes.values)
      newPlan.eye=scene.camera.eye.rawVec3
      pt.plan=move(newPlan)
    if output!=nil:
      when defined(sculptDevelopment):pt.prepareFinish(width,height)
      else:raise newException(ValueError,"GPU finishing requires -d:sculptDevelopment")
    elif not hardware:
      checkRc sculpt_gpu_alloc_ssbo(addr pt.raw, 5, int64(nPix * sizeof(Vec4)), addr pt.rawLedger, cstring(errBuf), 2048'i32)
      checkRc sculpt_gpu_alloc_ssbo(addr pt.raw, 6, int64(nPix * sizeof(Vec4)), addr pt.rawLedger, cstring(errBuf), 2048'i32)
      checkRc sculpt_gpu_alloc_ssbo(addr pt.raw, 7, int64(nPix * sizeof(Vec4)), addr pt.rawLedger, cstring(errBuf), 2048'i32)
    checkRc sculpt_gpu_alloc_ssbo(addr pt.raw, 8, int64(nPix * sizeof(float32)), addr pt.rawLedger, cstring(errBuf), 2048'i32)
    checkRc sculpt_gpu_alloc_ssbo(addr pt.raw, 9, int64(nPix * sizeof(uint32)), addr pt.rawLedger, cstring(errBuf), 2048'i32)
    if primary.len>0:
      upload(10,primary)
    else:
      checkRc sculpt_gpu_alloc_ssbo(addr pt.raw,10,sizeof(PrimaryMaterial),addr pt.rawLedger,cstring(errBuf),2048'i32)
    if streaming:pt.plan.liveSamples=move(primary)
    if envLen>0:
      let envBytes = int64(envLen*sizeof(Vec4))
      if envDirty or not pt.envUploaded or pt.envHardware!=hardware or pt.raw.ssbo_caps[11]<envBytes:
        checkRc sculpt_gpu_upload_ssbo(addr pt.raw,11,addr pt.envCache[0],envBytes,addr pt.rawLedger,cstring(errBuf),2048'i32)
        pt.envUploaded = true
        pt.envHardware = hardware
    else:
      checkRc sculpt_gpu_alloc_ssbo(addr pt.raw,11,16,addr pt.rawLedger,cstring(errBuf),2048'i32)
    result.timing.uploadMs = max(0.0,float64((getMonoTime() - tUp0).inMicroseconds)/1000-result.timing.gpuRefitMs)

    var gpuMs: cdouble = 0.0
    let gx = uint32((width + TraceGroup.x - 1) div TraceGroup.x)
    let gy = uint32((height + TraceGroup.y - 1) div TraceGroup.y)
    # Bound the work in one submission without changing sample positions,
    # OIDN boundaries, history resolution or scene lifetime.
    const pixelsPerGroup = uint32(TraceGroup.x * TraceGroup.y)
    let rows=max(1'u32,1048576'u32 div (gx*pixelsPerGroup*spp.uint32))
    let overlap=output!=nil and output.duringTrace!=nil
    # Adaptive frames often end with cheap bands below the subject. Leave
    # more of those in flight to hide the preparation of the next pose.
    let overlapBands=if not overlap:0 elif selective:24 else:8
    if hardware:
      when gpuRayQueries:
        let groupData=if groups.len==0:nil else:addr groups[0]
        let splitSamples=if defined(sculptWavefront) and selective and spp==4:4'u32 else:0'u32
        checkRc sculpt_ray_submit(pt.rayState,addr pt.raw,glsl.cstring,packSource.cstring,
          groupData,groups.len.uint32,gx,gy,rows,cint(output!=nil),cint(not (warm or grown)),cint(selective),splitSamples,uint64(nPix*sizeof(Vec4)),cstring(errBuf),2048)
    else:
      checkRc sculpt_gpu_submit(addr pt.raw,gx,gy,rows,cint(output!=nil),overlapBands.cint,cstring(errBuf),2048'i32)
    try:
      when defined(sculptDevelopment):
        if output!=nil:pt.recogniseScene(scene,output[],slices)
      if overlap:
        let start=getMonoTime()
        output.duringTrace()
        let next=if output.upcoming==nil or not hardware or primaryWorkers!=0:nil else:output.upcoming()
        if next!=nil:
          try:
            var none:seq[PrimaryMaterial]
            let ahead=new SceneGeometry
            pt.readGeometry(ahead[],next.art,next.light,height,shaderBindings,resident,hardware,bakeMaterials,none)
            pt.ahead=ahead
          except CatchableError:
            discard # Its own frame reports what is wrong with it. This one is still good.
        result.timing.hostWorkMs=float64((getMonoTime()-start).inMicroseconds)/1000
    finally:
      # Drain the dispatch even on a failed composition or write, before
      # freeing/reusing shared GL and HIP storage.
      if hardware:
        when gpuRayQueries:
          var stages:array[3,cdouble]
          checkRc sculpt_ray_profile(pt.rayState,addr gpuMs,addr result.timing.rayBuildMs,
            addr result.timing.rayClassifyMs,addr result.timing.shaderSetupMs,addr stages[0],
            addr result.timing.shaderCacheHits,addr result.timing.shaderCompiles,cstring(errBuf),2048)
          result.timing.rayShadeMs=gpuMs-result.timing.rayClassifyMs
          when defined(sculptWavefront):
            result.timing.rayPrimaryMs=stages[0]
            result.timing.rayLightingMs=stages[1]
            result.timing.rayContinueMs=stages[2]
      else:
        checkRc sculpt_gpu_wait(addr pt.raw,cint(output!=nil),addr gpuMs,cstring(errBuf),2048'i32)
    result.timing.gpuExecMs = float64(gpuMs)

    when defined(sculptDevelopment):
      if slices>1:
        # Add this instant to the exposure on the card. Everything after the
        # trace happens once, when the shutter has closed.
        let start=getMonoTime()
        pt.gatherSlice(scene,sky,output[],nPix)
        result.timing.gatherMs=float64((getMonoTime()-start).inMicroseconds)/1000
        if output.slice<slices-1:
          result.timing.samplePixels[2]=nPix
          result.timing.colourSamples=nPix.int64*spp
          result.timing.totalMs=float64((getMonoTime()-tTotal0).inMicroseconds)/1000
          return
    let tRb0 = getMonoTime()
    if selective:
      checkRc sculpt_gpu_readback_ssbo(addr pt.raw,0,addr params,48,cstring(errBuf),2048)
      let delta=params.sampleChanges
      if hardware:
        result.timing.lightProtectedPixels=params.lightingChanges[0].int
        result.timing.lightDonorPixels=params.lightingChanges[1].int
        when defined(sculptCompactRays):
          result.timing.continuationRays=int(params.lightingChanges[2])
          result.timing.continuationGroups=int(params.lightingChanges[3])
        result.timing.priorityTiles=params.sampleCounts[3].int
        result.timing.standardTiles=delta[3].int
        if result.timing.priorityTiles+result.timing.standardTiles!=int(gx*gy):
          raise newException(IOError,"Incomplete ray queue")
      result.timing.promotedPixels=int(delta[0]+delta[1])
      result.timing.reducedPixels=delta[2].int
      result.timing.addedSamples=delta[0].int64*(budget[1]-budget[0])+delta[1].int64*(budget[2]-budget[0])
      result.timing.savedSamples=delta[2].int64*(budget[2]-budget[1])
      result.timing.budgetPressure=pressure
      for i in 0..2:result.timing.samplePixels[i]=params.sampleCounts[i].int
    else:result.timing.samplePixels[2]=nPix
    let counts=result.timing.samplePixels
    if counts[0]+counts[1]+counts[2]!=nPix:raise newException(IOError,"Incomplete sensor coverage")
    for i,n in counts:result.timing.colourSamples+=n.int64*budget[i]
    when defined(sculptCompactRays):
      if hardware and selective and spp==4:
        # Each sample can enqueue once, with at most one partial workgroup
        # per band and sample round. Reuse the existing sample readback.
        let live=result.timing.continuationRays.int64
        let padding=result.timing.continuationGroups.int64*pixelsPerGroup.int64-live
        let bands=(gy+rows-1) div rows
        if live>result.timing.colourSamples or padding<0 or
            padding>bands.int64*spp*(pixelsPerGroup.int64-1):
          raise newException(IOError,"Invalid secondary ray queue counts")
    let scale=if output!=nil and output.doubleSensor:2 else:1
    let delivered=nPix div (scale*scale)
    let packed=output!=nil and output.rgb8!=nil and not output.linearOutput and output.linearPath.len==0
    result.image = Image(width: int32(width div scale), height: int32(height div scale))
    if packed:
      output.rgb8[]=newSeqUninit[byte](delivered*3)
      result.timing.imageReadbackBytes=3*delivered
    else:
      result.image.rgba=newSeq[Vec4](delivered)
      result.image.depthM=newSeq[float32](delivered)
      result.image.labels=newSeq[uint32](delivered)
      result.timing.imageReadbackBytes=delivered*(if output==nil:56 else:24)
      if output!=nil and not output.linearOutput and output.linearPath.len!=0:
        result.timing.imageReadbackBytes+=delivered*sizeof(Vec4)
    if output!=nil:
      when defined(sculptDevelopment):
        if slices>1:
          # The middle of the exposure says where things are and how it is graded.
          pt.finishExposure(pt.middle,pt.middleLook,output[],result.image,result.timing,feedback)
        else:
          pt.finishExposure(pt.middle,sky.filmLook,output[],result.image,result.timing,feedback)
        let allowance=result.timing.lightReserve(budget)
        pt.pressure=feedbackPressure(pressure,result.timing.addedSamples,
          result.timing.savedSamples+allowance,result.timing.colourSamples-allowance)
    else:
      var alb4 = newSeq[Vec4](nPix)
      var nrm4 = newSeq[Vec4](nPix)
      checkRc sculpt_gpu_readback_ssbo(addr pt.raw, 5, addr result.image.rgba[0], int64(nPix * sizeof(Vec4)), cstring(errBuf), 2048'i32)
      checkRc sculpt_gpu_readback_ssbo(addr pt.raw, 6, addr alb4[0], int64(nPix * sizeof(Vec4)), cstring(errBuf), 2048'i32)
      checkRc sculpt_gpu_readback_ssbo(addr pt.raw, 7, addr nrm4[0], int64(nPix * sizeof(Vec4)), cstring(errBuf), 2048'i32)
      result.guides.albedo.setLen(nPix)
      result.guides.normal.setLen(nPix)
      for i in 0..<nPix:
        result.guides.albedo[i] = [alb4[i][0], alb4[i][1], alb4[i][2]]
        result.guides.normal[i] = [nrm4[i][0], nrm4[i][1], nrm4[i][2]]
    if not packed and (output==nil or output.overlay==nil):
      checkRc sculpt_gpu_readback_ssbo(addr pt.raw, 8, addr result.image.depthM[0], int64(delivered * sizeof(float32)), cstring(errBuf), 2048'i32)
      checkRc sculpt_gpu_readback_ssbo(addr pt.raw, 9, addr result.image.labels[0], int64(delivered * sizeof(uint32)), cstring(errBuf), 2048'i32)
    result.timing.readbackMs = max(0.0,float64((getMonoTime() - tRb0).inMicroseconds)/1000 - result.timing.hipMs - result.timing.finishMs - result.timing.overlayMs)
    result.timing.totalMs = float64((getMonoTime() - tTotal0).inMicroseconds) / 1000.0
