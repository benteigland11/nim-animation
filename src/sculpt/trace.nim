## Native CPU ray queries, using the Embree 4 scalar ABI. No scene or shading code here.
import std/[sets, math]
import ./api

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
    # Embree 4.5 scalar hit layout. We use no hardware instances.
    # Space for instance and instance-primitive stacks. Only flat meshes attached.
    stack: array[32, uint32]
  Face = array[3, int32]
  WorldMesh* = object
    scene, device: pointer
    triGeomId, curveGeomId: uint32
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

{.push dynlib: lib, importc, cdecl, gcsafe.}
proc rtcNewDevice(config: cstring): pointer
proc rtcNewScene(device: pointer): pointer
proc rtcNewGeometry(device: pointer, kind: cint): pointer
proc rtcSetNewGeometryBuffer(g: pointer, kind, slot, fmt: cuint, stride, count: csize_t): pointer
proc rtcCommitGeometry(g: pointer)
proc rtcAttachGeometry(scene, g: pointer): cuint
proc rtcCommitScene(scene: pointer)
proc rtcReleaseGeometry(g: pointer)
proc rtcReleaseScene(s: pointer)
proc rtcReleaseDevice(d: pointer)
proc rtcGetDeviceError(d: pointer): cint
proc rtcSetGeometryInstancedScene(g: pointer, s: pointer)
proc rtcSetGeometryTimeStepCount(g: pointer, steps: cuint)
proc rtcSetGeometryTransform(g: pointer, timeStep: cuint, format: cuint, xfm: pointer)
proc rtcIntersect1(s: pointer, r: ptr RayHit, args: pointer)
proc rtcOccluded1(s: pointer, r: ptr Ray, args: pointer)
{.pop.}

proc close*(w: var WorldMesh) =
  for bs in w.blasScenes:
    if bs != nil: rtcReleaseScene(bs)
  w.blasScenes.setLen(0)
  if w.scene != nil: rtcReleaseScene(w.scene)
  if w.device != nil: rtcReleaseDevice(w.device)
  w.scene = nil
  w.device = nil

func invisible(part: Piece): bool =
  part.finish.transmission == 1 and part.finish.shader == nil

proc build*(s: Sculpture): WorldMesh =
  var nv, nt, ncv, ncs: int
  var hasStrain, hasVarying, hasCurveVarying = false
  # Mesh storage is public for generated geometry. Recheck once per distinct
  # mesh before handing any indices or absolute positions to the native BVH.
  var seen = initHashSet[pointer]()
  for part in s.pieces:
    if not seen.containsOrIncl(cast[pointer](part.mesh)):
      part.mesh.validate()
    if part.invisible: continue
    if part.mesh.triangles.len > 0:
      nv += part.mesh.vertices.len
      nt += part.mesh.triangles.len
      if part.mesh.strain.len > 0: hasStrain = true
      if part.mesh.varying.len > 0: hasVarying = true
    if part.mesh.curveSegments.len > 0:
      ncv += part.mesh.curveVertices.len
      ncs += part.mesh.curveSegments.len
      if part.mesh.varying.len > 0: hasCurveVarying = true
  if nt == 0 and ncs == 0 and s.pieces.len > 0: return
  if (nt == 0 and ncs == 0) or nt > 12_000_000 or nv > 12_000_000 or ncv > 12_000_000 or ncs > 12_000_000:
    raise newException(ValueError, "Empty mesh or frame budget exceeded")
  result.triGeomId = high(uint32)
  result.curveGeomId = high(uint32)
  result.device = rtcNewDevice("threads=4")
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
      let geom = rtcNewGeometry(result.device, 0) # RTC_GEOMETRY_TYPE_TRIANGLE
      if geom == nil: raise newException(IOError, "Scene creation failed")
      defer: rtcReleaseGeometry(geom)
      let coords = cast[ptr UncheckedArray[Vec3]](rtcSetNewGeometryBuffer(geom, 1, 0, 0x9003, 12, nv.csize_t))
      let indices = cast[ptr UncheckedArray[Face]](rtcSetNewGeometryBuffer(geom, 0, 0, 0x5003, 12, nt.csize_t))
      if coords == nil or indices == nil: raise newException(IOError, "Mesh allocation failed")
      result.normals.setLen(nv)
      result.uv.setLen(nv)
      if hasStrain: result.strain.setLen(nv)
      if hasVarying: result.varying.setLen(nv)
      result.faces.setLen(nt)
      result.owner.setLen(nt)
      result.firstTriangle.setLen(s.pieces.len)
      var v, f: int
      for idx, part in s.pieces:
        if part.invisible or part.mesh.triangles.len == 0: continue
        result.firstTriangle[idx]=int32(f)
        let cols = result.invPose[idx].cols
        for j, pt in part.mesh.vertices:
          if part.mesh.strain.len > 0: result.strain[v+j] = part.mesh.strain[j]
          result.uv[v+j] = part.mesh.uv[j]
          if part.mesh.varying.len > 0: result.varying[v+j] = part.mesh.varying[j]
          let xyz = apply(part.toWorld, pt).rawVec3
          if not isFinite(xyz): raise newException(ValueError, "Invalid world vertex on " & string(part.id))
          coords[v+j] = xyz
          let n = part.mesh.normals[j].rawVec3
          var normal: Vec3
          for i in 0..2:
            normal[i] = n[0]*cols[i][0]+n[1]*cols[i][1]+n[2]*cols[i][2]
          result.normals[v+j] = unit(normal)
        for tri in part.mesh.triangles:
          let face = [tri[0]+int32(v), tri[1]+int32(v), tri[2]+int32(v)]
          indices[f] = face
          result.faces[f] = face
          result.owner[f] = int32(idx)
          inc f
        v += part.mesh.vertices.len
      rtcCommitGeometry(geom)
      result.triGeomId = rtcAttachGeometry(result.scene, geom)

    if ncs > 0:
      let cgeom = rtcNewGeometry(result.device, 16) # RTC_GEOMETRY_TYPE_ROUND_LINEAR_CURVE
      if cgeom == nil: raise newException(IOError, "Curve geometry creation failed")
      defer: rtcReleaseGeometry(cgeom)
      let cVerts = cast[ptr UncheckedArray[Vec4]](rtcSetNewGeometryBuffer(cgeom, 1, 0, 0x9004, 16, ncv.csize_t))
      let cIdx = cast[ptr UncheckedArray[uint32]](rtcSetNewGeometryBuffer(cgeom, 0, 0, 0x5001, 4, ncs.csize_t))
      if cVerts == nil or cIdx == nil: raise newException(IOError, "Curve buffer allocation failed")
      result.curveUv.setLen(ncv)
      if hasCurveVarying: result.curveVarying.setLen(ncv)
      result.curveSegs.setLen(ncs)
      result.curveTangents.setLen(ncs)
      result.curveOwner.setLen(ncs)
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
          result.curveUv[cv + j] = part.mesh.uv[j]
          if part.mesh.varying.len > 0: result.curveVarying[cv + j] = part.mesh.varying[j]
        for seg in part.mesh.curveSegments:
          let gSeg = seg + int32(cv)
          cIdx[cs] = uint32(gSeg)
          result.curveSegs[cs] = gSeg
          let p0 = cVerts[gSeg]
          let p1 = cVerts[gSeg + 1]
          let dv = [p1[0] - p0[0], p1[1] - p0[1], p1[2] - p0[2]]
          result.curveTangents[cs] = if dot(dv, dv) > 1e-18'f32: unit(dv) else: vec3(0, -1, 0)
          result.curveOwner[cs] = int32(idx)
          inc cs
        cv += part.mesh.curveVertices.len
      rtcCommitGeometry(cgeom)
      result.curveGeomId = rtcAttachGeometry(result.scene, cgeom)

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

proc trace*(world: ptr WorldMesh, o, d: Vec3, near, far: float32, time = 0'f32): Hit =
  if world.scene == nil: return Hit(piece: -1)
  var rh {.align: 16.}: RayHit
  rh.ray = Ray(origin: o, dir: d, near: near, far: far, time: time, mask: high(uint32))
  rh.geom = high(uint32)
  rtcIntersect1(world.scene, addr rh, nil)
  if rh.geom == high(uint32): return Hit(piece: -1)
  if world.instanced:
    let instId = int(rh.stack[0])
    if instId < 0 or instId >= world.instBlasIdx.len: return Hit(piece: -1)
    let blasIdx = int(world.instBlasIdx[instId])
    let pieceIdx = int(world.instPieceIdx[instId])
    let f = world.blasFaces[blasIdx][rh.prim]
    let ng = hitNormal(rh.ng)
    let nLoc = world.blasNormals[blasIdx][f[0]] * (1 - rh.u - rh.v) +
               world.blasNormals[blasIdx][f[1]] * rh.u +
               world.blasNormals[blasIdx][f[2]] * rh.v
    let cols = world.invPose[pieceIdx].cols
    var nW: Vec3
    for i in 0..2:
      nW[i] = nLoc[0] * cols[i][0] + nLoc[1] * cols[i][1] + nLoc[2] * cols[i][2]
    let n = if dot(nW, nW) < 1e-12: ng else: unit(nW)
    let front = dot(n, d) <= 0
    let sn = if front: n else: n * -1'f32
    let gn = if dot(ng, sn) < 0: ng * -1'f32 else: ng
    let uv0 = world.blasUv[blasIdx][f[0]]
    let uv1 = world.blasUv[blasIdx][f[1]]
    let uv2 = world.blasUv[blasIdx][f[2]]
    let u = uv0[0] + (uv1[0] - uv0[0]) * rh.u + (uv2[0] - uv0[0]) * rh.v
    let v = uv0[1] + (uv1[1] - uv0[1]) * rh.u + (uv2[1] - uv0[1]) * rh.v
    var data: Vec3
    if world.blasVarying[blasIdx].len > 0:
      data = world.blasVarying[blasIdx][f[0]] * (1 - rh.u - rh.v) +
             world.blasVarying[blasIdx][f[1]] * rh.u +
             world.blasVarying[blasIdx][f[2]] * rh.v
    var strain:Vec3
    if world.blasStrain[blasIdx].len > 0:
      let samples = addr world.blasStrain[blasIdx]
      strain = samples[][f[0]]*(1-rh.u-rh.v)+samples[][f[1]]*rh.u+samples[][f[2]]*rh.v
    return Hit(triangle:int32(rh.prim),baryU:rh.u,baryV:rh.v,
               varying: data, strain:strain, u: u, v: v, piece: pieceIdx, dist: rh.ray.far,
               pos: o + d * rh.ray.far, normal: sn, geomNormal: gn, frontFace: front)
  if rh.geom == world.curveGeomId:
    let seg = world.curveSegs[rh.prim]
    let t = clamp(rh.u, 0'f32, 1'f32)
    let ng = hitNormal(rh.ng)
    let front = dot(ng, d) <= 0
    let sn = if front: ng else: ng * -1'f32
    let uv0 = world.curveUv[seg]
    let uv1 = world.curveUv[seg + 1]
    var data: Vec3
    if world.curveVarying.len > 0:
      data = world.curveVarying[seg] * (1'f32 - t) + world.curveVarying[seg + 1] * t
    return Hit(varying: data,triangle: -1,
               tangent: world.curveTangents[rh.prim],
               u: uv0[0] + (uv1[0] - uv0[0]) * t,
               v: uv0[1] + (uv1[1] - uv0[1]) * t,
               piece: world.curveOwner[rh.prim].int,
               dist: rh.ray.far, pos: o + d * rh.ray.far,
               normal: sn, geomNormal: sn, frontFace: true)
  let f = world.faces[rh.prim]
  let ng = hitNormal(rh.ng)
  let p = world.normals[f[0]]*(1-rh.u-rh.v)+world.normals[f[1]]*rh.u+world.normals[f[2]]*rh.v
  let n = if dot(p, p) < 1e-12: ng else: unit(p)
  let front = dot(n, d) <= 0
  let sn = if front: n else: n * -1'f32
  let gn = if dot(ng, sn) < 0: ng * -1'f32 else: ng
  template coord(lane: int): float32 =
    block:
      var a = world.uv[f[0]][lane]
      var b = world.uv[f[1]][lane]
      var c = world.uv[f[2]][lane]
      let wrap = world.periodic[world.owner[rh.prim]][lane]
      if wrap and max(a, max(b, c))-min(a, min(b, c)) > 0.5:
        if a < 0.5: a += 1
        if b < 0.5: b += 1
        if c < 0.5: c += 1
      let uv = a+(b-a)*rh.u+(c-a)*rh.v
      if wrap and uv >= 1: uv-1 else: uv
  var data: Vec3
  if world.varying.len > 0:
    data = world.varying[f[0]]*(1-rh.u-rh.v)+world.varying[f[1]]*rh.u+world.varying[f[2]]*rh.v
  var strain:Vec3
  if world.strain.len > 0:
    strain = world.strain[f[0]]*(1-rh.u-rh.v)+world.strain[f[1]]*rh.u+world.strain[f[2]]*rh.v
  Hit(triangle:int32(rh.prim)-world.firstTriangle[world.owner[rh.prim]],baryU:rh.u,baryV:rh.v,
      varying: data, strain:strain, u: coord(0), v: coord(1), piece: world.owner[rh.prim].int, dist: rh.ray.far, pos: o+d*rh.ray.far,
      normal: sn, geomNormal: gn, frontFace: front)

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

proc buildInstanced*(s: Sculpture, sEnd: ptr Sculpture = nil): WorldMesh =
  ## Two-level Embree 4 TLAS/BLAS instancing with optional continuous shutter motion blur.
  ## Supports 25M+ instanced triangles in minimal memory by building one BLAS per unique Mesh.
  const
    RtcGeomTriangle = 0.cint
    RtcGeomInstance = 121.cint
    RtcFormatFloat4x4ColMajor = 0x9244'u32
  result.instanced = true
  result.motionSteps = if sEnd != nil: 2 else: 1
  result.triGeomId = high(uint32)
  result.curveGeomId = high(uint32)
  result.device = rtcNewDevice("threads=4")
  if result.device == nil: raise newException(IOError, "Embree unavailable")
  try:
    result.scene = rtcNewScene(result.device)
    if result.scene == nil: raise newException(IOError, "Scene creation failed")
    var meshToBlas: seq[tuple[p: pointer, blasIdx: int32]]
    for idx, part in s.pieces:
      result.periodic.add [part.mesh.wrapU, part.mesh.wrapV]
      let inv = inverse(part.toWorld)
      if inv.issues.len != 0: raise newException(ValueError, "Invalid pose")
      result.invPose.add inv.value
      if part.invisible or part.mesh.triangles.len == 0: continue
      let mPtr = cast[pointer](part.mesh)
      var blasIdx = -1'i32
      for entry in meshToBlas:
        if entry.p == mPtr:
          blasIdx = entry.blasIdx
          break
      if blasIdx < 0:
        part.mesh.validate()
        let bScene = rtcNewScene(result.device)
        if bScene == nil: raise newException(IOError, "BLAS scene creation failed")
        let geom = rtcNewGeometry(result.device, RtcGeomTriangle)
        if geom == nil:
          rtcReleaseScene(bScene)
          raise newException(IOError, "BLAS geometry failed")
        defer: rtcReleaseGeometry(geom)
        let nv = part.mesh.vertices.len
        let nt = part.mesh.triangles.len
        let coords = cast[ptr UncheckedArray[Vec3]](rtcSetNewGeometryBuffer(geom, 1, 0, 0x9003, 12, nv.csize_t))
        let indices = cast[ptr UncheckedArray[Face]](rtcSetNewGeometryBuffer(geom, 0, 0, 0x5003, 12, nt.csize_t))
        var bNorms = newSeq[Vec3](nv)
        var bUv = newSeq[array[2, float32]](nv)
        var bVar = if part.mesh.varying.len > 0: newSeq[Vec3](nv) else: @[]
        var bFaces = newSeq[Face](nt)
        for j, pt in part.mesh.vertices:
          coords[j] = pt.rawVec3
          bNorms[j] = part.mesh.normals[j].rawVec3
          bUv[j] = part.mesh.uv[j]
          if part.mesh.varying.len > 0: bVar[j] = part.mesh.varying[j]
        for j, tri in part.mesh.triangles:
          indices[j] = tri
          bFaces[j] = tri
        rtcCommitGeometry(geom)
        discard rtcAttachGeometry(bScene, geom)
        rtcCommitScene(bScene)
        blasIdx = int32(result.blasScenes.len)
        result.blasScenes.add bScene
        result.blasNormals.add bNorms
        result.blasFaces.add bFaces
        result.blasUv.add bUv
        result.blasVarying.add bVar
        result.blasStrain.add part.mesh.strain
        meshToBlas.add (mPtr, blasIdx)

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
      rtcCommitGeometry(inst)
      let geomId = rtcAttachGeometry(result.scene, inst)
      while result.instBlasIdx.len <= int(geomId):
        result.instBlasIdx.add -1'i32
        result.instPieceIdx.add -1'i32
      result.instBlasIdx[geomId] = blasIdx
      result.instPieceIdx[geomId] = int32(idx)
    rtcCommitScene(result.scene)
    if rtcGetDeviceError(result.device) != 0: raise newException(IOError, "Embree instanced build failed")
  except:
    result.close()
    raise
