## Native CPU ray queries, using the Embree 4 scalar and SIMD packet ABIs. No scene or shading code here.
import std/[sets, tables, math, locks]
import ./api

when defined(macosx):
  from ./maclibs import macLibrary
  template lib:string=macLibrary("libembree4.4.dylib")  # Asked for as the program loads, before any variable is set.
else:
  const lib = "libembree4.so.4"
type
  Ray {.byref.} = object
    origin: Vec3
    near: float32
    dir: Vec3
    time: float32
    far: float32
    mask, id, flags: uint32
  RayHit {.byref.} = object
    ray: Ray
    ng: Vec3
    u, v: float32
    prim, geom: uint32
    # Embree 4.5 scalar hit layout: instID[RTC_MAX_INSTANCE_LEVEL_COUNT] + optional instPrimID.
    stack: array[32, uint32]
  Ray4 {.byref.} = object
    orgX, orgY, orgZ, near: array[4, float32]
    dirX, dirY, dirZ, time: array[4, float32]
    far: array[4, float32]
    mask, id, flags: array[4, uint32]
  RayHit4 {.byref.} = object
    ray: Ray4
    ngX, ngY, ngZ, u, v: array[4, float32]
    prim, geom: array[4, uint32]
    stack: array[32, array[4, uint32]]
  Ray8 {.byref.} = object
    orgX, orgY, orgZ, near: array[8, float32]
    dirX, dirY, dirZ, time: array[8, float32]
    far: array[8, float32]
    mask, id, flags: array[8, uint32]
  RayHit8 {.byref.} = object
    ray: Ray8
    ngX, ngY, ngZ, u, v: array[8, float32]
    prim, geom: array[8, uint32]
    stack: array[32, array[8, uint32]]
  Face = array[3, int32]
  WorldMesh* = object
    scene, device: pointer
    triGeomId, transGeomId, curveGeomId: uint32
    transTriOffset: int32
    hasTransGeom*: bool
    instanced*: bool
    motionSteps*: int
    blasScenes: seq[pointer]
    blasNormals: seq[seq[Vec3]]
    blasFaces: seq[seq[Face]]
    blasUv: seq[seq[array[2, float32]]]
    blasStrain: seq[seq[Vec3]]
    blasVarying: seq[seq[Vec3]]
    instBlasIdx: seq[int32]
    instPieceIdx: seq[int32]
    instToWorld: seq[Affine[Local, World]]
    normals, varying, strain: seq[Vec3]
    faces: seq[Face]
    uv: seq[array[2, float32]]
    owner: seq[int32]
    firstTriangle: seq[int32]
    periodic: seq[array[2, bool]]
    invPose*: seq[Affine[World, Local]]
    curveSegs: seq[int32]
    curveTangents: seq[Vec3]
    curveUv: seq[array[2, float32]]
    curveVarying: seq[Vec3]
    curveOwner: seq[int32]
  Hit* = object
    u*, v*: float32
    piece*: int
    dist*: float32
    strain*: Vec3
    triangle*:int32  ## Piece-local triangle for optional material attributes.
    baryU*,baryV*:float32
    pos*, normal*, geomNormal*, varying*, tangent*: Vec3
    frontFace*: bool

static:
  doAssert offsetOf(Ray, far) == 32 and sizeof(Ray) == 48 and offsetOf(RayHit, geom) == 72
  doAssert offsetOf(Ray4, far) == 128 and sizeof(Ray4) == 192 and offsetOf(RayHit4, geom) == 288 and offsetOf(RayHit4, stack) == 304
  doAssert offsetOf(Ray8, far) == 256 and sizeof(Ray8) == 384 and offsetOf(RayHit8, geom) == 576 and offsetOf(RayHit8, stack) == 608
  doAssert sizeof(Point[Local]) == 12 and sizeof(Normal[Local]) == 12 and sizeof(Face) == 12

{.push dynlib: lib, importc, cdecl, gcsafe.}
proc rtcNewDevice(config: cstring): pointer
proc rtcNewScene(device: pointer): pointer
proc rtcNewGeometry(device: pointer, kind: cint): pointer
proc rtcSetNewGeometryBuffer(g: pointer, kind, slot, fmt: cuint, stride, count: csize_t): pointer
proc rtcCommitGeometry(g: pointer)
proc rtcAttachGeometry(scene, g: pointer): cuint
proc rtcCommitScene(scene: pointer)
proc rtcRetainScene(s: pointer)
proc rtcReleaseGeometry(g: pointer)
proc rtcReleaseScene(s: pointer)
proc rtcReleaseDevice(d: pointer)
proc rtcGetDeviceError(d: pointer): cint
proc rtcSetGeometryMask(g: pointer, mask: cuint)
proc rtcSetGeometryInstancedScene(g: pointer, s: pointer)
proc rtcSetGeometryTimeStepCount(g: pointer, steps: cuint)
proc rtcSetGeometryTransform(g: pointer, timeStep: cuint, format: cuint, xfm: pointer)
proc rtcIntersect1(s: pointer, r: ptr RayHit, args: pointer)
proc rtcOccluded1(s: pointer, r: ptr Ray, args: pointer)
proc rtcIntersect4(valid: ptr cint, s: pointer, r: ptr RayHit4, args: pointer)
proc rtcOccluded4(valid: ptr cint, s: pointer, r: ptr Ray4, args: pointer)
proc rtcIntersect8(valid: ptr cint, s: pointer, r: ptr RayHit8, args: pointer)
proc rtcOccluded8(valid: ptr cint, s: pointer, r: ptr Ray8, args: pointer)
{.pop.}

var embreeDevLock: Lock
initLock(embreeDevLock)
var sharedEmbreeDevice {.guard: embreeDevLock.}: pointer = nil

proc acquireEmbreeDevice(): pointer =
  withLock(embreeDevLock):
    if sharedEmbreeDevice == nil:
      sharedEmbreeDevice = rtcNewDevice("threads=4")
    result = sharedEmbreeDevice

type
  CachedBlas = object
    scene: pointer
    coords, indices: pointer  ## Embree-owned geometry buffers for exact equalMem validation.
    nv, nt: int
    stamp: uint64

const
  MaxBlasCacheTris = 8_000_000
  MaxBlasCacheEntries = 4096

var blasCacheLock: Lock
initLock(blasCacheLock)
var blasCache {.guard: blasCacheLock.}: Table[uint64, CachedBlas]
var blasCacheTris {.guard: blasCacheLock.}: int = 0
var blasCacheClock {.guard: blasCacheLock.}: uint64 = 0
var blasCacheHits* {.guard: blasCacheLock.}: int = 0
var blasCacheMisses* {.guard: blasCacheLock.}: int = 0

func mix64(h, x: uint64): uint64 {.inline.} =
  var v = h xor x
  v *= 0xbf58476d1ce4e5b9'u64
  v xor (v shr 31)

func meshBlasKey(mesh: Mesh): uint64 {.inline.} =
  let nv = mesh.vertices.len
  let nt = mesh.triangles.len
  var h = mix64(uint64(nv), uint64(nt) * 0x9e3779b97f4a7c15'u64)
  for idx in [0, nv shr 1, nv - 1]:
    let v = mesh.vertices[idx].rawVec3
    h = mix64(h, uint64(cast[uint32](v[0])) or (uint64(cast[uint32](v[1])) shl 32))
    h = mix64(h, uint64(cast[uint32](v[2])) xor uint64(idx))
  for idx in [0, nt shr 1, nt - 1]:
    let t = mesh.triangles[idx]
    h = mix64(h, uint64(cast[uint32](t[0])) or (uint64(cast[uint32](t[1])) shl 32))
    h = mix64(h, uint64(cast[uint32](t[2])) xor (uint64(idx) shl 16))
  h

proc clearBlasCache*() =
  ## Release all cached Embree triangle BLAS scenes. Safe while existing WorldMeshes are alive
  ## because each live WorldMesh retains its own Embree reference count.
  withLock(blasCacheLock):
    for entry in blasCache.values:
      if entry.scene != nil: rtcReleaseScene(entry.scene)
    blasCache.clear()
    blasCacheTris = 0

proc acquireCachedBlas(device: pointer, mesh: Mesh): pointer =
  ## Return a retained Embree BLAS scene for `mesh`. Verifies exact vertex & index bytes
  ## against Embree's buffers so in-place mesh mutations are always detected and rebuilt.
  let nv = mesh.vertices.len
  let nt = mesh.triangles.len
  let key = meshBlasKey(mesh)
  let vBytes = nv * sizeof(Vec3)
  let tBytes = nt * sizeof(Face)
  let vSrc = unsafeAddr mesh.vertices[0]
  let tSrc = unsafeAddr mesh.triangles[0]

  withLock(blasCacheLock):
    if blasCache.hasKey(key):
      let entry = addr blasCache[key]
      if entry.scene != nil and entry.nv == nv and entry.nt == nt and
         equalMem(entry.coords, vSrc, vBytes) and equalMem(entry.indices, tSrc, tBytes):
        inc blasCacheClock
        entry.stamp = blasCacheClock
        inc blasCacheHits
        rtcRetainScene(entry.scene)
        return entry.scene
    inc blasCacheMisses

  # Build outside the lock so concurrent callers do not serialize on BVH construction.
  mesh.validate()
  let bScene = rtcNewScene(device)
  if bScene == nil: raise newException(IOError, "BLAS scene creation failed")
  let geom = rtcNewGeometry(device, 0.cint) # RTC_GEOMETRY_TYPE_TRIANGLE
  if geom == nil:
    rtcReleaseScene(bScene)
    raise newException(IOError, "BLAS geometry failed")
  let coords = rtcSetNewGeometryBuffer(geom, 1, 0, 0x9003, 12, nv.csize_t)
  let indices = rtcSetNewGeometryBuffer(geom, 0, 0, 0x5003, 12, nt.csize_t)
  if coords == nil or indices == nil:
    rtcReleaseGeometry(geom)
    rtcReleaseScene(bScene)
    raise newException(IOError, "BLAS buffer allocation failed")
  copyMem(coords, vSrc, vBytes)
  copyMem(indices, tSrc, tBytes)
  rtcCommitGeometry(geom)
  discard rtcAttachGeometry(bScene, geom)
  rtcReleaseGeometry(geom)
  rtcCommitScene(bScene)
  if rtcGetDeviceError(device) != 0:
    rtcReleaseScene(bScene)
    raise newException(IOError, "BLAS commit failed")

  # Cache retains one reference; caller owns the initial reference returned below.
  if nt <= MaxBlasCacheTris div 2:
    withLock(blasCacheLock):
      if blasCache.hasKey(key):
        let prev = blasCache[key]
        if prev.scene != nil:
          blasCacheTris -= prev.nt
          rtcReleaseScene(prev.scene)
      while blasCache.len >= MaxBlasCacheEntries or blasCacheTris + nt > MaxBlasCacheTris:
        var oldestKey = 0'u64
        var oldestStamp = high(uint64)
        var found = false
        for k, e in blasCache:
          if e.stamp < oldestStamp:
            oldestStamp = e.stamp
            oldestKey = k
            found = true
        if not found: break
        let evict = blasCache[oldestKey]
        blasCache.del(oldestKey)
        blasCacheTris -= evict.nt
        if evict.scene != nil: rtcReleaseScene(evict.scene)
      inc blasCacheClock
      rtcRetainScene(bScene)
      blasCache[key] = CachedBlas(scene: bScene, coords: coords, indices: indices,
                                  nv: nv, nt: nt, stamp: blasCacheClock)
      blasCacheTris += nt
  bScene

proc close*(w: var WorldMesh) =
  for bs in w.blasScenes:
    if bs != nil: rtcReleaseScene(bs)
  w.blasScenes.setLen(0)
  if w.scene != nil: rtcReleaseScene(w.scene)
  w.scene = nil
  w.device = nil

func invisible(part: Piece): bool =
  part.finish.unseen or part.finish.transmission == 1 and part.finish.shader == nil

func opaqueShadowPiece*(m: Finish): bool {.inline.} =
  ## True when a piece always blocks shadow rays with opacity 1 and no refraction.
  not m.unseen and m.transmission == 0'f32 and m.refract == 0'f32 and
  m.dermis == nil and (m.shader == nil or (m.program.glsl != nil and not m.program.writesOpacity))

proc attachCurves(world: var WorldMesh, s: Sculpture, ncv, ncs: int,
                  hasCurveVarying, allCurvesOpaque: bool) =
  let cgeom = rtcNewGeometry(world.device, 16) # RTC_GEOMETRY_TYPE_ROUND_LINEAR_CURVE
  if cgeom == nil: raise newException(IOError, "Curve geometry creation failed")
  defer: rtcReleaseGeometry(cgeom)
  let cVerts = cast[ptr UncheckedArray[Vec4]](rtcSetNewGeometryBuffer(cgeom, 1, 0, 0x9004, 16, ncv.csize_t))
  let cIdx = cast[ptr UncheckedArray[uint32]](rtcSetNewGeometryBuffer(cgeom, 0, 0, 0x5001, 4, ncs.csize_t))
  if cVerts == nil or cIdx == nil: raise newException(IOError, "Curve buffer allocation failed")
  world.curveUv.setLen(ncv)
  if hasCurveVarying: world.curveVarying.setLen(ncv)
  world.curveSegs.setLen(ncs)
  world.curveTangents.setLen(ncs)
  world.curveOwner.setLen(ncs)
  var cv, cs: int
  for idx, part in s.pieces:
    if part.invisible or part.mesh.curveSegments.len == 0: continue
    let c0 = part.toWorld.cols[0]
    let c1 = part.toWorld.cols[1]
    let c2 = part.toWorld.cols[2]
    let scale = (sqrt(c0[0]*c0[0]+c0[1]*c0[1]+c0[2]*c0[2]) +
                 sqrt(c1[0]*c1[0]+c1[1]*c1[1]+c1[2]*c1[2]) +
                 sqrt(c2[0]*c2[0]+c2[1]*c2[1]+c2[2]*c2[2])) * (1'f32 / 3'f32)
    for j, pt4 in part.mesh.curveVertices:
      let w = apply(part.toWorld, localPoint(pt4[0], pt4[1], pt4[2])).rawVec3
      let wr = pt4[3] * scale
      if not isFinite(w) or not isFinite(wr) or wr <= 0'f32:
        raise newException(ValueError, "Invalid world curve vertex on " & string(part.id))
      cVerts[cv + j] = [w[0], w[1], w[2], wr]
      world.curveUv[cv + j] = part.mesh.uv[j]
      if part.mesh.varying.len > 0: world.curveVarying[cv + j] = part.mesh.varying[j]
    for seg in part.mesh.curveSegments:
      let gSeg = seg + int32(cv)
      cIdx[cs] = uint32(gSeg)
      world.curveSegs[cs] = gSeg
      let p0 = cVerts[gSeg]
      let p1 = cVerts[gSeg + 1]
      let dv = [p1[0] - p0[0], p1[1] - p0[1], p1[2] - p0[2]]
      world.curveTangents[cs] = if dot(dv, dv) > 1e-18'f32: unit(dv) else: vec3(0, -1, 0)
      world.curveOwner[cs] = int32(idx)
      inc cs
    cv += part.mesh.curveVertices.len
  rtcSetGeometryMask(cgeom, if allCurvesOpaque: 1'u32 else: 2'u32)
  if not allCurvesOpaque: world.hasTransGeom = true
  rtcCommitGeometry(cgeom)
  world.curveGeomId = rtcAttachGeometry(world.scene, cgeom)

proc build*(s: Sculpture): WorldMesh =
  var nvOpaque, ntOpaque, nvTrans, ntTrans, ncv, ncs: int
  var hasStrain, hasVarying, hasCurveVarying = false
  var allCurvesOpaque = true
  # Mesh storage is public for generated geometry. Recheck once per distinct
  # mesh before handing any indices or absolute positions to the native BVH.
  var seen = initHashSet[pointer]()
  for part in s.pieces:
    if not seen.containsOrIncl(cast[pointer](part.mesh)):
      part.mesh.validate()
    if part.invisible: continue
    if part.mesh.triangles.len > 0:
      if opaqueShadowPiece(part.finish):
        nvOpaque += part.mesh.vertices.len
        ntOpaque += part.mesh.triangles.len
      else:
        nvTrans += part.mesh.vertices.len
        ntTrans += part.mesh.triangles.len
      if part.mesh.strain.len > 0: hasStrain = true
      if part.mesh.varying.len > 0: hasVarying = true
    if part.mesh.curveSegments.len > 0:
      ncv += part.mesh.curveVertices.len
      ncs += part.mesh.curveSegments.len
      if not opaqueShadowPiece(part.finish): allCurvesOpaque = false
      if part.mesh.varying.len > 0: hasCurveVarying = true
  let nv = nvOpaque + nvTrans
  let nt = ntOpaque + ntTrans
  if nt == 0 and ncs == 0 and s.pieces.len > 0: return
  if (nt == 0 and ncs == 0) or nt > 12_000_000 or nv > 12_000_000 or ncv > 12_000_000 or ncs > 12_000_000:
    raise newException(ValueError, "Empty mesh or frame budget exceeded")
  result.triGeomId = high(uint32)
  result.transGeomId = high(uint32)
  result.curveGeomId = high(uint32)
  result.device = acquireEmbreeDevice()
  if result.device == nil: raise newException(IOError, "Embree unavailable")
  try:
    result.scene = rtcNewScene(result.device)
    if result.scene == nil: raise newException(IOError, "Scene creation failed")

    for part in s.pieces:
      result.periodic.add [part.mesh.wrapU, part.mesh.wrapV]
      let inv = inverse(part.toWorld)
      if inv.issues.len != 0: raise newException(ValueError, "Invalid pose")
      result.invPose.add inv.value

    if nt > 0:
      result.normals.setLen(nv)
      result.uv.setLen(nv)
      if hasStrain: result.strain.setLen(nv)
      if hasVarying: result.varying.setLen(nv)
      result.faces.setLen(nt)
      result.owner.setLen(nt)
      result.firstTriangle.setLen(s.pieces.len)
      result.transTriOffset = int32(ntOpaque)

      var opGeom, trGeom: pointer
      var opCoords, trCoords: ptr UncheckedArray[Vec3]
      var opIndices, trIndices: ptr UncheckedArray[Face]
      if ntOpaque > 0:
        opGeom = rtcNewGeometry(result.device, 0) # RTC_GEOMETRY_TYPE_TRIANGLE
        if opGeom == nil: raise newException(IOError, "Scene creation failed")
        opCoords = cast[ptr UncheckedArray[Vec3]](rtcSetNewGeometryBuffer(opGeom, 1, 0, 0x9003, 12, nvOpaque.csize_t))
        opIndices = cast[ptr UncheckedArray[Face]](rtcSetNewGeometryBuffer(opGeom, 0, 0, 0x5003, 12, ntOpaque.csize_t))
        if opCoords == nil or opIndices == nil:
          rtcReleaseGeometry(opGeom)
          raise newException(IOError, "Mesh allocation failed")
      if ntTrans > 0:
        trGeom = rtcNewGeometry(result.device, 0)
        if trGeom == nil:
          if opGeom != nil: rtcReleaseGeometry(opGeom)
          raise newException(IOError, "Scene creation failed")
        trCoords = cast[ptr UncheckedArray[Vec3]](rtcSetNewGeometryBuffer(trGeom, 1, 0, 0x9003, 12, nvTrans.csize_t))
        trIndices = cast[ptr UncheckedArray[Face]](rtcSetNewGeometryBuffer(trGeom, 0, 0, 0x5003, 12, ntTrans.csize_t))
        if trCoords == nil or trIndices == nil:
          if opGeom != nil: rtcReleaseGeometry(opGeom)
          rtcReleaseGeometry(trGeom)
          raise newException(IOError, "Mesh allocation failed")
      defer:
        if opGeom != nil: rtcReleaseGeometry(opGeom)
        if trGeom != nil: rtcReleaseGeometry(trGeom)

      var vOp, fOp, vTr, fTr: int
      for idx, part in s.pieces:
        if part.invisible or part.mesh.triangles.len == 0: continue
        let isOp = opaqueShadowPiece(part.finish)
        let vBase = if isOp: vOp else: nvOpaque + vTr
        let fBase = if isOp: fOp else: ntOpaque + fTr
        let localV = if isOp: vOp else: vTr
        result.firstTriangle[idx] = int32(fBase)
        let cols = result.invPose[idx].cols
        for j, pt in part.mesh.vertices:
          if part.mesh.strain.len > 0: result.strain[vBase + j] = part.mesh.strain[j]
          result.uv[vBase + j] = part.mesh.uv[j]
          if part.mesh.varying.len > 0: result.varying[vBase + j] = part.mesh.varying[j]
          let xyz = apply(part.toWorld, pt).rawVec3
          if not isFinite(xyz): raise newException(ValueError, "Invalid world vertex on " & string(part.id))
          if isOp: opCoords[localV + j] = xyz
          else: trCoords[localV + j] = xyz
          let n = part.mesh.normals[j].rawVec3
          var normal: Vec3
          for i in 0..2:
            normal[i] = n[0]*cols[i][0]+n[1]*cols[i][1]+n[2]*cols[i][2]
          result.normals[vBase + j] = unit(normal)
        for tri in part.mesh.triangles:
          let localFace = [tri[0]+int32(localV), tri[1]+int32(localV), tri[2]+int32(localV)]
          let globalFace = [tri[0]+int32(vBase), tri[1]+int32(vBase), tri[2]+int32(vBase)]
          if isOp:
            opIndices[fOp] = localFace
            result.faces[fOp] = globalFace
            result.owner[fOp] = int32(idx)
            inc fOp
          else:
            trIndices[fTr] = localFace
            result.faces[ntOpaque + fTr] = globalFace
            result.owner[ntOpaque + fTr] = int32(idx)
            inc fTr
        if isOp: vOp += part.mesh.vertices.len
        else: vTr += part.mesh.vertices.len

      if opGeom != nil:
        rtcSetGeometryMask(opGeom, 1'u32)
        rtcCommitGeometry(opGeom)
        result.triGeomId = rtcAttachGeometry(result.scene, opGeom)
      if trGeom != nil:
        rtcSetGeometryMask(trGeom, 2'u32)
        rtcCommitGeometry(trGeom)
        result.transGeomId = rtcAttachGeometry(result.scene, trGeom)
        result.hasTransGeom = true

    if ncs > 0:
      attachCurves(result, s, ncv, ncs, hasCurveVarying, allCurvesOpaque)

    rtcCommitScene(result.scene)
    if rtcGetDeviceError(result.device) != 0: raise newException(IOError, "Embree build failed")
  except:
    result.close()
    raise

func hitNormal(raw:Vec3):Vec3 {.inline.} =
  # Embree reports unnormalized geometry normals. A fibre near its tip
  # can round to exactly the minimum length rejected by forms.unit.
  # Compare the same rounded magnitude once, including equality.
  let magnitude = length(raw)
  if magnitude<=1e-12'f32:return vec3(0,1,0)
  if not isFinite(magnitude):raise newException(ValueError,"Nonfinite hit normal")
  result = raw * (1'f32 / magnitude)

func wrapCoord(a0, b0, c0, bu, bv: float32, wrap: bool): float32 {.inline.} =
  var a = a0
  var b = b0
  var c = c0
  if wrap and max(a, max(b, c)) - min(a, min(b, c)) > 0.5'f32:
    if a < 0.5'f32: a += 1'f32
    if b < 0.5'f32: b += 1'f32
    if c < 0.5'f32: c += 1'f32
  let uv = a + (b - a) * bu + (c - a) * bv
  if wrap and uv >= 1'f32: uv - 1'f32 else: uv

func unpackHit(world: ptr WorldMesh, o, d: Vec3, dist: float32, rawNg: Vec3,
               bu, bv: float32, prim, geom, rawInstId: uint32): Hit {.inline.} =
  if geom == high(uint32): return Hit(piece: -1)
  if world.instanced and rawInstId != high(uint32):
    let instId = int(rawInstId)
    if instId < 0 or instId >= world.instBlasIdx.len: return Hit(piece: -1)
    let blasIdx = int(world.instBlasIdx[instId])
    let pieceIdx = int(world.instPieceIdx[instId])
    let f = world.blasFaces[blasIdx][prim]
    let ng = hitNormal(rawNg)
    let bw = 1'f32 - bu - bv
    let nLoc = world.blasNormals[blasIdx][f[0]] * bw +
               world.blasNormals[blasIdx][f[1]] * bu +
               world.blasNormals[blasIdx][f[2]] * bv
    let cols = world.invPose[pieceIdx].cols
    var nW: Vec3
    for i in 0..2:
      nW[i] = nLoc[0] * cols[i][0] + nLoc[1] * cols[i][1] + nLoc[2] * cols[i][2]
    let n = if dot(nW, nW) < 1e-12'f32: ng else: unit(nW)
    let front = dot(n, d) <= 0'f32
    let sn = if front: n else: n * -1'f32
    let gn = if dot(ng, sn) < 0'f32: ng * -1'f32 else: ng
    let uv0 = world.blasUv[blasIdx][f[0]]
    let uv1 = world.blasUv[blasIdx][f[1]]
    let uv2 = world.blasUv[blasIdx][f[2]]
    let per = world.periodic[pieceIdx]
    let u = wrapCoord(uv0[0], uv1[0], uv2[0], bu, bv, per[0])
    let v = wrapCoord(uv0[1], uv1[1], uv2[1], bu, bv, per[1])
    var data: Vec3
    if world.blasVarying[blasIdx].len > 0:
      data = world.blasVarying[blasIdx][f[0]] * bw +
             world.blasVarying[blasIdx][f[1]] * bu +
             world.blasVarying[blasIdx][f[2]] * bv
    var strain: Vec3
    if world.blasStrain[blasIdx].len > 0:
      let samples = addr world.blasStrain[blasIdx]
      strain = samples[][f[0]] * bw + samples[][f[1]] * bu + samples[][f[2]] * bv
    return Hit(triangle: int32(prim), baryU: bu, baryV: bv,
               varying: data, strain: strain, u: u, v: v, piece: pieceIdx, dist: dist,
               pos: o + d * dist, normal: sn, geomNormal: gn, frontFace: front)
  if geom == world.curveGeomId:
    let seg = world.curveSegs[prim]
    let t = clamp(bu, 0'f32, 1'f32)
    let ng = hitNormal(rawNg)
    let front = dot(ng, d) <= 0'f32
    let sn = if front: ng else: ng * -1'f32
    let uv0 = world.curveUv[seg]
    let uv1 = world.curveUv[seg + 1]
    var data: Vec3
    if world.curveVarying.len > 0:
      data = world.curveVarying[seg] * (1'f32 - t) + world.curveVarying[seg + 1] * t
    return Hit(varying: data, triangle: -1,
               tangent: world.curveTangents[prim],
               u: uv0[0] + (uv1[0] - uv0[0]) * t,
               v: uv0[1] + (uv1[1] - uv0[1]) * t,
               piece: world.curveOwner[prim].int,
               dist: dist, pos: o + d * dist,
               normal: sn, geomNormal: sn, frontFace: true)
  let triIdx = if geom == world.transGeomId: int(prim) + int(world.transTriOffset) else: int(prim)
  let f = world.faces[triIdx]
  let ng = hitNormal(rawNg)
  let bw = 1'f32 - bu - bv
  let p = world.normals[f[0]] * bw + world.normals[f[1]] * bu + world.normals[f[2]] * bv
  let n = if dot(p, p) < 1e-12'f32: ng else: unit(p)
  let front = dot(n, d) <= 0'f32
  let sn = if front: n else: n * -1'f32
  let gn = if dot(ng, sn) < 0'f32: ng * -1'f32 else: ng
  let pieceIdx = world.owner[triIdx]
  let per = world.periodic[pieceIdx]
  let u = wrapCoord(world.uv[f[0]][0], world.uv[f[1]][0], world.uv[f[2]][0], bu, bv, per[0])
  let v = wrapCoord(world.uv[f[0]][1], world.uv[f[1]][1], world.uv[f[2]][1], bu, bv, per[1])
  var data: Vec3
  if world.varying.len > 0:
    data = world.varying[f[0]] * bw + world.varying[f[1]] * bu + world.varying[f[2]] * bv
  var strain: Vec3
  if world.strain.len > 0:
    strain = world.strain[f[0]] * bw + world.strain[f[1]] * bu + world.strain[f[2]] * bv
  Hit(triangle: int32(triIdx) - world.firstTriangle[pieceIdx], baryU: bu, baryV: bv,
      varying: data, strain: strain, u: u, v: v, piece: pieceIdx.int, dist: dist, pos: o + d * dist,
      normal: sn, geomNormal: gn, frontFace: front)

proc trace*(world: ptr WorldMesh, o, d: Vec3, near, far: float32, time = 0'f32, mask = 3'u32): Hit =
  if world.scene == nil: return Hit(piece: -1)
  var rh {.align: 16.}: RayHit
  rh.ray = Ray(origin: o, dir: d, near: near, far: far, time: time, mask: mask)
  rh.geom = high(uint32)
  rh.stack[0] = high(uint32)
  rtcIntersect1(world.scene, addr rh, nil)
  unpackHit(world, o, d, rh.ray.far, rh.ng, rh.u, rh.v, rh.prim, rh.geom, rh.stack[0])

proc trace4*(world: ptr WorldMesh, origins, dirs: array[4, Vec3],
             nears, fars: array[4, float32], valid: array[4, cint],
             time = 0'f32, mask = 3'u32): array[4, Hit] =
  ## 4-wide SIMD Embree ray packet traversal (`rtcIntersect4`) for coherent primary bundles.
  for k in 0..3: result[k].piece = -1
  if world.scene == nil: return
  var rh {.align: 16.}: RayHit4
  var v4 {.align: 16.} = valid
  for k in 0..3:
    rh.ray.orgX[k] = origins[k][0]
    rh.ray.orgY[k] = origins[k][1]
    rh.ray.orgZ[k] = origins[k][2]
    rh.ray.near[k] = nears[k]
    rh.ray.dirX[k] = dirs[k][0]
    rh.ray.dirY[k] = dirs[k][1]
    rh.ray.dirZ[k] = dirs[k][2]
    rh.ray.time[k] = time
    rh.ray.far[k] = fars[k]
    rh.ray.mask[k] = mask
    rh.geom[k] = high(uint32)
    rh.stack[0][k] = high(uint32)
  rtcIntersect4(addr v4[0], world.scene, addr rh, nil)
  for k in 0..3:
    if v4[k] != 0 and rh.geom[k] != high(uint32):
      result[k] = unpackHit(world, origins[k], dirs[k], rh.ray.far[k],
                            [rh.ngX[k], rh.ngY[k], rh.ngZ[k]],
                            rh.u[k], rh.v[k], rh.prim[k], rh.geom[k], rh.stack[0][k])

proc trace8*(world: ptr WorldMesh, origins, dirs: array[8, Vec3],
             nears, fars: array[8, float32], valid: array[8, cint],
             time = 0'f32, mask = 3'u32): array[8, Hit] =
  ## 8-wide SIMD Embree ray packet traversal (`rtcIntersect8`) for coherent primary bundles.
  for k in 0..7: result[k].piece = -1
  if world.scene == nil: return
  var rh {.align: 32.}: RayHit8
  var v8 {.align: 32.} = valid
  for k in 0..7:
    rh.ray.orgX[k] = origins[k][0]
    rh.ray.orgY[k] = origins[k][1]
    rh.ray.orgZ[k] = origins[k][2]
    rh.ray.near[k] = nears[k]
    rh.ray.dirX[k] = dirs[k][0]
    rh.ray.dirY[k] = dirs[k][1]
    rh.ray.dirZ[k] = dirs[k][2]
    rh.ray.time[k] = time
    rh.ray.far[k] = fars[k]
    rh.ray.mask[k] = mask
    rh.geom[k] = high(uint32)
    rh.stack[0][k] = high(uint32)
  rtcIntersect8(addr v8[0], world.scene, addr rh, nil)
  for k in 0..7:
    if v8[k] != 0 and rh.geom[k] != high(uint32):
      result[k] = unpackHit(world, origins[k], dirs[k], rh.ray.far[k],
                            [rh.ngX[k], rh.ngY[k], rh.ngZ[k]],
                            rh.u[k], rh.v[k], rh.prim[k], rh.geom[k], rh.stack[0][k])

proc occluded4*(world: ptr WorldMesh, origins, dirs: array[4, Vec3],
                nears, fars: array[4, float32], valid: array[4, cint],
                time = 0'f32, mask = 3'u32): array[4, bool] {.inline.} =
  ## 4-wide SIMD Embree any-hit occlusion packet (`rtcOccluded4`).
  if world.scene == nil: return
  var ray {.align: 16.}: Ray4
  var v4 {.align: 16.} = valid
  for k in 0..3:
    ray.orgX[k] = origins[k][0]
    ray.orgY[k] = origins[k][1]
    ray.orgZ[k] = origins[k][2]
    ray.near[k] = nears[k]
    ray.dirX[k] = dirs[k][0]
    ray.dirY[k] = dirs[k][1]
    ray.dirZ[k] = dirs[k][2]
    ray.time[k] = time
    ray.far[k] = fars[k]
    ray.mask[k] = mask
  rtcOccluded4(addr v4[0], world.scene, addr ray, nil)
  for k in 0..3:
    result[k] = v4[k] != 0 and ray.far[k] < 0'f32

func metricAt*(h:Hit,mesh:Mesh):StrainMetric {.inline.} =
  ## Sample only at shader evaluation. Other geometry and occlusion rays
  ## never need a scene-sized copy of these optional six floats.
  if mesh.metrics.len==0 or h.triangle<0:return
  let tri=mesh.triangles[h.triangle]
  interpolateMetric(mesh.metrics[tri[0]],mesh.metrics[tri[1]],mesh.metrics[tri[2]],h.baryU,h.baryV)

proc blocked*(world: ptr WorldMesh, o, d: Vec3, far: float32, time = 0'f32): bool {.inline.} =
  if world.scene == nil: return false
  var ray {.align: 16.} = Ray(origin: o, dir: d, near: 0.00025, far: far, time: time, mask: high(uint32))
  rtcOccluded1(world.scene, addr ray, nil)
  ray.far < 0

proc occluded*(world: ptr WorldMesh, o, d: Vec3, near, far: float32, time = 0'f32, mask = 3'u32): bool {.inline.} =
  ## Fast Embree any-hit occlusion query with caller-controlled `[near, far]` interval and geometry mask.
  if world.scene == nil or near >= far: return false
  var ray {.align: 16.} = Ray(origin: o, dir: d, near: near, far: far, time: time, mask: mask)
  rtcOccluded1(world.scene, addr ray, nil)
  ray.far < 0

proc traceShadow*(world: ptr WorldMesh, o, d: Vec3, near, far: float32, time = 0'f32, mask = 3'u32): tuple[piece: int, dist: float32] {.inline.} =
  ## Lightweight closest-hit query returning only `(piece, dist)` without interpolating
  ## shading normals, UVs, varying attributes, or strain — ideal for mixed-opacity shadow rays.
  if world.scene == nil or near >= far: return (-1, 0'f32)
  var rh {.align: 16.}: RayHit
  rh.ray = Ray(origin: o, dir: d, near: near, far: far, time: time, mask: mask)
  rh.geom = high(uint32)
  rh.stack[0] = high(uint32)
  rtcIntersect1(world.scene, addr rh, nil)
  if rh.geom == high(uint32): return (-1, 0'f32)
  if world.instanced and rh.stack[0] != high(uint32):
    let instId = int(rh.stack[0])
    if instId < 0 or instId >= world.instPieceIdx.len: return (-1, 0'f32)
    return (int(world.instPieceIdx[instId]), rh.ray.far)
  if rh.geom == world.curveGeomId:
    return (world.curveOwner[rh.prim].int, rh.ray.far)
  let triIdx = if rh.geom == world.transGeomId: int(rh.prim) + int(world.transTriOffset) else: int(rh.prim)
  (world.owner[triIdx].int, rh.ray.far)

proc buildInstanced*(s: Sculpture, sEnd: ptr Sculpture = nil): WorldMesh =
  ## Two-level Embree 4 TLAS/BLAS instancing with persistent thread-safe BLAS caching,
  ## opaque/non-opaque shadow masks, periodic UVs, curves, and optional shutter motion blur.
  const
    RtcGeomInstance = 121.cint
    RtcFormatFloat4x4ColMajor = 0x9244'u32
  var ncv, ncs, nt = 0
  var hasCurveVarying = false
  var allCurvesOpaque = true
  var validatedCurves = initHashSet[pointer]()
  for part in s.pieces:
    if part.invisible: continue
    if part.mesh.triangles.len > 0:
      nt += part.mesh.triangles.len
    if part.mesh.curveSegments.len > 0:
      if not validatedCurves.containsOrIncl(cast[pointer](part.mesh)):
        part.mesh.validate()
      ncv += part.mesh.curveVertices.len
      ncs += part.mesh.curveSegments.len
      if not opaqueShadowPiece(part.finish): allCurvesOpaque = false
      if part.mesh.varying.len > 0: hasCurveVarying = true
  if nt == 0 and ncs == 0 and s.pieces.len > 0: return
  if (nt == 0 and ncs == 0) or ncv > 12_000_000 or ncs > 12_000_000:
    raise newException(ValueError, "Empty mesh or frame budget exceeded")

  result.instanced = true
  result.motionSteps = if sEnd != nil: 2 else: 1
  result.triGeomId = high(uint32)
  result.transGeomId = high(uint32)
  result.curveGeomId = high(uint32)
  result.device = acquireEmbreeDevice()
  if result.device == nil: raise newException(IOError, "Embree unavailable")
  try:
    result.scene = rtcNewScene(result.device)
    if result.scene == nil: raise newException(IOError, "Scene creation failed")
    var meshToBlas = initTable[pointer, int32]()
    for idx, part in s.pieces:
      result.periodic.add [part.mesh.wrapU, part.mesh.wrapV]
      for col in part.toWorld.cols:
        if not isFinite(col): raise newException(ValueError, "Invalid pose on " & string(part.id))
      let inv = inverse(part.toWorld)
      if inv.issues.len != 0: raise newException(ValueError, "Invalid pose")
      result.invPose.add inv.value
      if part.invisible or part.mesh.triangles.len == 0: continue
      let mPtr = cast[pointer](part.mesh)
      var blasIdx = meshToBlas.getOrDefault(mPtr, -1'i32)
      if blasIdx < 0:
        let nv = part.mesh.vertices.len
        if part.mesh.normals.len != nv or part.mesh.uv.len != nv or
           (part.mesh.varying.len != 0 and part.mesh.varying.len != nv) or
           (part.mesh.strain.len != 0 and part.mesh.strain.len != nv):
          part.mesh.validate()
        let bScene = acquireCachedBlas(result.device, part.mesh)
        blasIdx = int32(result.blasScenes.len)
        result.blasScenes.add bScene
        var bNorms = newSeq[Vec3](nv)
        if nv > 0:
          copyMem(addr bNorms[0], unsafeAddr part.mesh.normals[0], nv * sizeof(Vec3))
        result.blasNormals.add move(bNorms)
        result.blasFaces.add part.mesh.triangles
        result.blasUv.add part.mesh.uv
        result.blasVarying.add part.mesh.varying
        result.blasStrain.add part.mesh.strain
        meshToBlas[mPtr] = blasIdx

      let inst = rtcNewGeometry(result.device, RtcGeomInstance)
      if inst == nil: raise newException(IOError, "Instance geometry failed")
      defer: rtcReleaseGeometry(inst)
      rtcSetGeometryInstancedScene(inst, result.blasScenes[blasIdx])
      if sEnd != nil and idx < sEnd[].pieces.len:
        rtcSetGeometryTimeStepCount(inst, 2'u32)
        var m0 = part.toWorld.cols
        var m1 = sEnd[].pieces[idx].toWorld.cols
        rtcSetGeometryTransform(inst, 0'u32, RtcFormatFloat4x4ColMajor, addr m0[0][0])
        rtcSetGeometryTransform(inst, 1'u32, RtcFormatFloat4x4ColMajor, addr m1[0][0])
      else:
        rtcSetGeometryTimeStepCount(inst, 1'u32)
        var m0 = part.toWorld.cols
        rtcSetGeometryTransform(inst, 0'u32, RtcFormatFloat4x4ColMajor, addr m0[0][0])
      let isOp = opaqueShadowPiece(part.finish)
      rtcSetGeometryMask(inst, if isOp: 1'u32 else: 2'u32)
      if not isOp: result.hasTransGeom = true
      rtcCommitGeometry(inst)
      let geomId = rtcAttachGeometry(result.scene, inst)
      while result.instBlasIdx.len <= int(geomId):
        result.instBlasIdx.add -1'i32
        result.instPieceIdx.add -1'i32
      result.instBlasIdx[geomId] = blasIdx
      result.instPieceIdx[geomId] = int32(idx)

    if ncs > 0:
      attachCurves(result, s, ncv, ncs, hasCurveVarying, allCurvesOpaque)

    rtcCommitScene(result.scene)
    if rtcGetDeviceError(result.device) != 0: raise newException(IOError, "Embree instanced build failed")
  except:
    result.close()
    raise

proc buildAuto*(s: Sculpture): WorldMesh =
  ## Choose cached two-level TLAS/BLAS instancing for multi-piece or repeated-mesh scenes
  ## (saving 95%+ of BVH build time on warm frames and heavy sets), and flat BVH for small scenes.
  var nt, uniqueTris, triPieces = 0
  var seen = initHashSet[pointer]()
  for part in s.pieces:
    if part.invisible or part.mesh.triangles.len == 0: continue
    inc triPieces
    let pt = part.mesh.triangles.len
    nt += pt
    if not seen.containsOrIncl(cast[pointer](part.mesh)):
      uniqueTris += pt
  if triPieces >= 2 and (nt >= 16_384 or (nt >= 2048 and nt >= uniqueTris * 2)):
    return buildInstanced(s)
  build(s)
