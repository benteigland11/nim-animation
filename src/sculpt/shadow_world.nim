## Shadow rays for a film, kept from one frame to the next. `trace.build` makes a fresh
## ray structure of every triangle in the scene, which takes over half a second for four
## million of them. A film only moves some parts and leaves the ground where it was, so
## this keeps a structure for each mesh and places it again. Only a mesh whose own points
## changed is built anew. It answers what blocks a ray, not what the ray sees there.
import std/[tables, sets, math, importutils]
import ./api, ./trace

when defined(macosx):
  from ./maclibs import macLibrary
  template lib:string=macLibrary("libembree4.4.dylib")  # Asked for as the program loads, before any variable is set.
else:
  const lib = "libembree4.so.4"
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
proc rtcSetGeometryMask(g: pointer, mask: cuint)
proc rtcSetGeometryInstancedScene(g: pointer, s: pointer)
proc rtcSetGeometryTransform(g: pointer, timeStep: cuint, format: cuint, xfm: pointer)
{.pop.}

type
  Kept = object
    scene: pointer               ## Ray structure in the mesh's own space.
    points, corners: pointer     ## Embree's copies, compared with the mesh each frame.
    pointCount, cornerCount: int ## Points and triangles, or curve points and segments.
    used: int
  ShadowWorld* = object
    ## Holds native memory. Give it back with `close`.
    device: pointer
    kept: Table[string, Kept]
    frame: int
    built*, reused*: int  ## Meshes built and kept in the last `follow`.

func hidden(p: Piece): bool =
  p.finish.unseen or p.finish.transmission == 1 and p.finish.shader == nil

func same(k: Kept; points: pointer; pointCount, pointSize: int; corners: pointer; cornerCount, cornerSize: int): bool =
  k.scene != nil and k.pointCount == pointCount and k.cornerCount == cornerCount and
    equalMem(k.points, points, pointCount * pointSize) and equalMem(k.corners, corners, cornerCount * cornerSize)

proc close*(w: var ShadowWorld) =
  ## Give back every structure. The world can be used again afterwards.
  for k in w.kept.values:
    if k.scene != nil: rtcReleaseScene(k.scene)
  w.kept.clear()
  if w.device != nil: rtcReleaseDevice(w.device)
  w.device = nil

proc raiseBuilt(w: ShadowWorld; kind: cint; points: pointer; pointCount, pointSize: int; pointFormat: cuint;
                corners: pointer; cornerCount, cornerSize: int; cornerFormat: cuint): Kept =
  let g = rtcNewGeometry(w.device, kind)
  if g == nil: raise newException(IOError, "Shadow geometry creation failed")
  defer: rtcReleaseGeometry(g)
  result = Kept(pointCount: pointCount, cornerCount: cornerCount,
    points: rtcSetNewGeometryBuffer(g, 1, 0, pointFormat, pointSize.csize_t, pointCount.csize_t),
    corners: rtcSetNewGeometryBuffer(g, 0, 0, cornerFormat, cornerSize.csize_t, cornerCount.csize_t))
  if result.points == nil or result.corners == nil: raise newException(IOError, "Shadow buffer allocation failed")
  copyMem(result.points, points, pointCount * pointSize)
  copyMem(result.corners, corners, cornerCount * cornerSize)
  rtcCommitGeometry(g)
  result.scene = rtcNewScene(w.device)
  if result.scene == nil: raise newException(IOError, "Shadow scene creation failed")
  discard rtcAttachGeometry(result.scene, g)
  rtcCommitScene(result.scene)

proc place(device: pointer; world: var WorldMesh; inner: pointer; at: array[4, Vec4]; piece: int; see: uint32) =
  privateAccess(WorldMesh)
  let g = rtcNewGeometry(device, 121)
  if g == nil: raise newException(IOError, "Shadow instance failed")
  defer: rtcReleaseGeometry(g)
  rtcSetGeometryInstancedScene(g, inner)
  var m = at
  rtcSetGeometryTransform(g, 0, 0x9244, addr m[0][0])
  rtcSetGeometryMask(g, see)
  if see == 2: world.hasTransGeom = true
  rtcCommitGeometry(g)
  let id = int(rtcAttachGeometry(world.scene, g))
  while world.instPieceIdx.len <= id: world.instPieceIdx.add -1'i32
  world.instPieceIdx[id] = int32(piece)

proc follow*(w: var ShadowWorld; scene: Sculpture): WorldMesh =
  ## The scene as it stands now, for `blocked`, `occluded` and `traceShadow`. Close the
  ## result before the next `follow`. Keep `w` for the whole film.
  privateAccess(WorldMesh)
  if w.device == nil:
    w.device = rtcNewDevice("threads=4")
    if w.device == nil: raise newException(IOError, "Embree unavailable")
  inc w.frame
  w.built = 0
  w.reused = 0
  result.instanced = true
  result.motionSteps = 1
  result.triGeomId = high(uint32)
  result.transGeomId = high(uint32)
  result.curveGeomId = high(uint32)
  result.scene = rtcNewScene(w.device)
  if result.scene == nil: raise newException(IOError, "Shadow scene creation failed")
  try:
    var shared: Table[pointer, pointer]  # Copies of one mesh use one structure.
    template resolve(key: string; kind: cint; points: pointer; pointCount, pointSize: int; pointFormat: cuint;
                     corners: pointer; cornerCount, cornerSize: int; cornerFormat: cuint; check: untyped): pointer =
      block:
        var k = w.kept.getOrDefault(key)
        if k.used == w.frame: raise newException(ValueError, "Duplicate part " & key)
        if k.same(points, pointCount, pointSize, corners, cornerCount, cornerSize): inc w.reused
        else:
          check
          let fresh = w.raiseBuilt(kind, points, pointCount, pointSize, pointFormat, corners, cornerCount, cornerSize, cornerFormat)
          if k.scene != nil: rtcReleaseScene(k.scene)
          k = fresh
          inc w.built
        k.used = w.frame
        w.kept[key] = k
        k.scene
    for i, p in scene.pieces:
      if p.hidden: continue
      let mesh = p.mesh
      let see = if opaqueShadowPiece(p.finish): 1'u32 else: 2'u32
      if mesh.triangles.len > 0:
        var inner = shared.getOrDefault(cast[pointer](mesh))
        if inner == nil:
          inner = resolve(string(p.id), 0, unsafeAddr mesh.vertices[0], mesh.vertices.len, 12, 0x9003,
                          unsafeAddr mesh.triangles[0], mesh.triangles.len, 12, 0x5003): mesh.validate()
          shared[cast[pointer](mesh)] = inner
        for c in p.toWorld.cols:
          if not isFinite(c): raise newException(ValueError, "Invalid pose on " & string(p.id))
        w.device.place(result, inner, p.toWorld.cols, i, see)
      if mesh.curveSegments.len > 0:
        # A curve's thickness follows the mean scale, so it is kept where it lies in the world.
        var scale = 0'f32
        for k in 0..2:
          let c = p.toWorld.cols[k]
          scale += sqrt(c[0]*c[0] + c[1]*c[1] + c[2]*c[2]) / 3
        var lie = newSeq[Vec4](mesh.curveVertices.len)
        for j, v in mesh.curveVertices:
          let q = apply(p.toWorld, localPoint(v[0], v[1], v[2])).rawVec3
          lie[j] = [q[0], q[1], q[2], v[3] * scale]
          if not isFinite(lie[j]) or lie[j][3] <= 0: raise newException(ValueError, "Invalid world curve vertex on " & string(p.id))
        let inner = resolve(string(p.id) & "\0curves", 16, addr lie[0], lie.len, 16, 0x9004,
                            unsafeAddr mesh.curveSegments[0], mesh.curveSegments.len, 4, 0x5001): mesh.validate()
        w.device.place(result, inner, identity[Local, World]().cols, i, see)
    rtcCommitScene(result.scene)
    if rtcGetDeviceError(w.device) != 0: raise newException(IOError, "Embree shadow build failed")
  except:
    result.close()
    w.close()
    raise
  # Parts that left the scene give their memory back.
  var gone: seq[string]
  for key, k in w.kept:
    if k.used != w.frame:
      rtcReleaseScene(k.scene)
      gone.add key
  for key in gone: w.kept.del key
