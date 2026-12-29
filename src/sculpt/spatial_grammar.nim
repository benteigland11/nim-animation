## Spatial Composition Algebra, Split-Grammar DSL & Physics-Rig Cladding (`sculpt/spatial_grammar`).
##
## Import: `import sculpt/spatial_grammar` (or via `import sculpt/compose`).
##
## Macro 1 — `spatialAssembly art, site, rootBox:` (zero-coordinate procedural modeling):
## - `bevel = 0.006`, `emit <finish>`, `tapered <face>, <finish> [, scaleU, scaleV]`
## - `loft <face>, <stations>, <finish> [, sides]`, `pressedShell <face>, <finish> [, heel, nose, ...]`
## - `inset mx, my, mz:`, `splitX|splitY|splitZ [r1, r2], gap = 0.01:`, `repeatX|repeatY|repeatZ n, gap = 0.01:`
## - `attach <face>, [w, h, d], tag = "...":`, `on <face>:` (`frame`, `grid`, `louvres`, `fasteners`, `raw:`)
## - `raw:` (`art`, `site`, `box`, `bevel` in scope)
##
## Macro 2 — `const rig = rigidAssembly(durationTick):` (compile-time `nim-physics` `Recipe`):
## - Optional header: `hz = 240`, `minSpeed = 0.08`, `maxMassRatio = 1.25`
## - `base "name", size = vec3(...), center = vec3(...), mass = 0.0`, `ball`, `hinged`, `mirrored`
## - `drive "name", t0, t1, target = 45.0, torque = 120.0`, `driveMirrored`, `raw:` (`rb`)
## - Guardrails: `auditMassHierarchy(recipe, maxChildToParentRatio = 1.25)`, `hingeDirectionSummary(face, edge)`
##
## Quick example:
##   import sculpt/spatial_grammar
##   const rig = rigidAssembly(Tick(48000)):
##     base "core", size = vec3(0.6, 0.2, 0.6), center = vec3(0, 0.1, 0), mass = 0.0
##     mirrored "core", "wing", facePosX, facePosY, size = vec3(0.4, 0.06, 0.3), mass = 4.0, gap = 0.01
##     driveMirrored "wing", Tick(0), Tick(24000), target = 45.0, torque = 80.0
##   spatialAssembly art, root(), makeBox([0'f32, 0.5, 0], [0.6'f32, 0.4, 0.4]):
##     emit enamel(vec3(0.2, 0.22, 0.25), metal = 0.7, roughness = 0.3)
##     on facePosZ: fasteners enamel(vec3(0.6, 0.62, 0.64), metal = 0.9, roughness = 0.2)
import std/[macros, math, tables, sets]
import ./[api, forms, asset_craft, landinggear, rigid, industrial, socketrail]
from ../../physics/protocol import validateRecipe
import ../../cg/modeling_spatial_grammar_nim/src/spatial_grammar_lib as sg

export tables, sets,
       forms, landinggear, rigid, industrial,
       sg.SplitAxis, sg.FaceDir, sg.SpatialBox,
       sg.FaceFrame, sg.SocketPose, sg.FaceFrameBoxes, sg.OverlapHit,
       sg.RigPartInput, sg.RigJointInput, sg.HingeMount, sg.StrutLink,
       sg.RigEnvelope, sg.RawMeshData, sg.HullStation, sg.OrientedSlab, sg.HoseLink,
       sg.makeBox, sg.originBox, sg.boxMin, sg.boxMax, sg.faceDirVector,
       sg.oppositeFace, sg.faceAxisIndex, sg.dominantFace, sg.faceFrame,
       sg.faceSocket, sg.edgeSegment, sg.attachOn, sg.hingedAttachment,
       sg.insetBox, sg.mirrorBoxX, sg.splitAxis, sg.repeatAxis, sg.gridFace,
       sg.frameFace, sg.edgeFasteners, sg.checkClearance, sg.buildRigEnvelopes,
       sg.buildRigHoses, sg.buildBeveledBox, sg.buildTaperedHull, sg.armorStations,
       sg.buildLoftedHull, sg.buildLouvreBank, sg.buildOrientedSlabMesh
export api except Vec3f
export asset_craft except Vec3f
export socketrail except Vec3f

# ---------------------------------------------------------------------------
# Vec3 <-> sg.Vec3f conversions & rigid frame helpers
# ---------------------------------------------------------------------------
func toSg*(v: Vec3): sg.Vec3f {.inline.} =
  [v[0], v[1], v[2]]

func fromSg*(v: sg.Vec3f): Vec3 {.inline.} =
  vec3(v[0], v[1], v[2])

func alignYFrame*(origin, dir: Vec3): Pose =
  ## Right-handed rigid pose with local `+Y` aligned to `unit(dir)` and no scaling.
  let y = unit(dir)
  let hint = if abs(y[2]) < 0.95'f32: vec3(0, 0, 1) else: vec3(1, 0, 0)
  let x = unit(cross(y, hint))
  let z = cross(x, y)
  result = moveBy(origin[0], origin[1], origin[2])
  for j in 0 .. 2:
    result.cols[0][j] = x[j]
    result.cols[1][j] = y[j]
    result.cols[2][j] = z[j]

func socketPose*(s: SocketPose): Pose =
  ## Place local `+Y` along the socket's outward normal at `s.pos` with local `+X` along `tangentU`.
  let x = unit(s.tangentU.fromSg)
  let y = unit(s.normal.fromSg)
  let z = unit(cross(x, y))
  let p = s.pos.fromSg
  result = moveBy(p[0], p[1], p[2])
  for j in 0 .. 2:
    result.cols[0][j] = x[j]
    result.cols[1][j] = y[j]
    result.cols[2][j] = z[j]

func posePoint*(p: Pose, localPt: Vec3): Vec3 {.inline.} =
  apply(p, Point[Local](localPt)).rawVec3

func poseDir*(p: Pose, localDir: Vec3): Vec3 {.inline.} =
  vec3(
    p.cols[0][0] * localDir[0] + p.cols[1][0] * localDir[1] + p.cols[2][0] * localDir[2],
    p.cols[0][1] * localDir[0] + p.cols[1][1] * localDir[1] + p.cols[2][1] * localDir[2],
    p.cols[0][2] * localDir[0] + p.cols[1][2] * localDir[1] + p.cols[2][2] * localDir[2]
  )

# ---------------------------------------------------------------------------
# Procedural Geometry Emitters (Plain Typed API)
# ---------------------------------------------------------------------------
proc toSculptBoxMesh*(raw: sg.RawMeshData): Mesh =
  ## Convert pure `RawMeshData` from `spatial_grammar_lib` into a validated Sculpt `Mesh`.
  result = Mesh(
    vertices: newSeq[Point[Local]](raw.vertices.len),
    normals: newSeq[Normal[Local]](raw.normals.len),
    uv: raw.uv,
    triangles: raw.triangles)
  for i, v in raw.vertices:
    result.vertices[i] = localPoint(v[0], v[1], v[2])
  for i, n in raw.normals:
    result.normals[i] = localNormal(n[0], n[1], n[2])
  result.validate()

proc beveledBoxMesh*(b: SpatialBox, bevel = 0.006'f32): Mesh =
  ## Build a crisp watertight chamfered prism mesh matching `b`.
  toSculptBoxMesh(sg.buildBeveledBox(b, bevel))

proc emitBox*(art: var Sculpture, site: Mount, b: SpatialBox, finish: Finish,
              bevel = 0.006'f32, name = "") =
  ## Emit a chamfered prism for `b` under `site`.
  let label = if name.len > 0: name elif b.tag.len > 0: b.tag else: "part"
  art.put(site, label, beveledBoxMesh(b, bevel), finish)

proc taperedHullMesh*(b: SpatialBox, face: FaceDir,
                      scaleU = 0.74'f32, scaleV = 0.74'f32,
                      shiftU = 0'f32, shiftV = 0'f32,
                      bevel = 0.006'f32): Mesh =
  ## Watertight tapered armored frustum tapering toward `face`.
  toSculptBoxMesh(sg.buildTaperedHull(b, face, scaleU, scaleV, shiftU, shiftV, bevel))

proc emitTapered*(art: var Sculpture, site: Mount, b: SpatialBox, face: FaceDir,
                  finish: Finish, scaleU = 0.74'f32, scaleV = 0.74'f32,
                  shiftU = 0'f32, shiftV = 0'f32, bevel = 0.006'f32, name = "") =
  let label = if name.len > 0: name elif b.tag.len > 0: b.tag & "_taper" else: "taper"
  art.put(site, label, taperedHullMesh(b, face, scaleU, scaleV, shiftU, shiftV, bevel), finish)

proc loftedHullMesh*(b: SpatialBox, face: FaceDir, stations: openArray[HullStation],
                     sides = 20): Mesh =
  ## Watertight multi-station superellipse loft along `face`'s normal inside `b`.
  toSculptBoxMesh(sg.buildLoftedHull(b, face, stations, sides = sides))

proc emitLofted*(art: var Sculpture, site: Mount, b: SpatialBox, face: FaceDir,
                 stations: openArray[HullStation], finish: Finish,
                 sides = 20, name = "") =
  let label = if name.len > 0: name elif b.tag.len > 0: b.tag & "_loft" else: "loft"
  art.put(site, label, loftedHullMesh(b, face, stations, sides = sides), finish)

func pressedShellPose*(b: SpatialBox, face: FaceDir = facePosY): Pose =
  ## Transform mapping a normalized `[-0.5, 0.5]^3` `pressedShell` die into `b`
  ## with its crowned `+Y` face oriented along `face`'s outward normal.
  ## Preserves unit local coordinates so `coachPaint`/`chippedPaint` edge wear works natively.
  let f = sg.faceFrame(b, face)
  let u = f.tangentU.fromSg
  let n = f.normal.fromSg
  let negV = f.tangentV.fromSg * -1'f32 # (u, n, -v) is right-handed for all 6 faces
  let c = b.center.fromSg
  result = moveBy(c[0], c[1], c[2])
  for j in 0 .. 2:
    result.cols[0][j] = u[j] * f.width
    result.cols[1][j] = n[j] * f.depth
    result.cols[2][j] = negV[j] * f.height

proc pressedShellHullMesh*(b: SpatialBox, face: FaceDir = facePosY,
                           heel = 0.78'f32, nose = 0.90'f32,
                           roundness = 0.45'f32, rim = 0.11'f32,
                           crown = 0.12'f32, sides = 24): Mesh =
  ## Build a Breakwater-style crowned, rolled-shoulder pressed metal die fitted to `b`.
  let die = pressProfile(
    clamp(heel, 0.2'f32, 1.0'f32),
    clamp(nose, 0.2'f32, 1.0'f32),
    clamp(roundness, 0.2'f32, 1.0'f32),
    clamp(rim, 0.02'f32, 0.32'f32),
    clamp(crown, -0.35'f32, 0.35'f32))
  let stock = pressedShell(die, sides = max(8, sides))
  let xf = pressedShellPose(b, face)
  stock.deform(proc(p: Point[Local], u, v: float32): Point[Local] = xf.apply(p))

proc emitPressedShell*(art: var Sculpture, site: Mount, b: SpatialBox,
                       face: FaceDir, finish: Finish,
                       heel = 0.78'f32, nose = 0.90'f32,
                       roundness = 0.45'f32, rim = 0.11'f32,
                       crown = 0.12'f32, sides = 24,
                       name = ""): tuple[mesh: Mesh, pose: Pose] {.discardable.} =
  ## Emit a normalized `pressedShell` die scaled into `b` so `coachPaint`/`chippedPaint`
  ## shaders evaluate in `[-0.5, 0.5]` local space. Returns `(mesh, pose)` for downstream projection.
  let label = if name.len > 0: name elif b.tag.len > 0: b.tag & "_pressed" else: "pressed"
  let die = pressProfile(
    clamp(heel, 0.2'f32, 1.0'f32),
    clamp(nose, 0.2'f32, 1.0'f32),
    clamp(roundness, 0.2'f32, 1.0'f32),
    clamp(rim, 0.02'f32, 0.32'f32),
    clamp(crown, -0.35'f32, 0.35'f32))
  let stock = pressedShell(die, sides = max(8, sides))
  let xf = pressedShellPose(b, face)
  art.put(site, label, stock, finish, xf)
  (stock, xf)

proc emitLouvres*(art: var Sculpture, site: Mount, host: SpatialBox, face: FaceDir,
                  count: int, finish: Finish,
                  slatDepth = 0.018'f32, slatThickness = 0.004'f32,
                  tiltDeg = 32'f32, marginU = 0.025'f32, marginV = 0.025'f32,
                  bevel = 0.001'f32, name = "") =
  ## Emit a bank of tilted 3D ventilation louvres mounted across `host`'s `face`.
  let prefix = if name.len > 0: name elif host.tag.len > 0: host.tag & "_" & $face & "_louvre" else: "louvre"
  let slabs = sg.buildLouvreBank(host, face, count, slatDepth, slatThickness, tiltDeg,
                                 marginU, marginV, prefix)
  for s in slabs:
    art.put(site, s.tag, toSculptBoxMesh(sg.buildOrientedSlabMesh(s, bevel = bevel)), finish)

proc emitServiceHoseLink*(art: var Sculpture, rootMount: Mount, name: string,
                          worldA, worldB, worldBow: Vec3,
                          stockLength, radius: float32,
                          hoseFinish, fittingFinish: Finish,
                          ribs = 20) =
  ## Route a live-bending corrugated hydraulic hose with swiveling machined collar
  ## fittings between moving world sockets `worldA` and `worldB`.
  let span = length(worldB - worldA)
  if span < 1e-3'f32: return
  let axis = unit(worldB - worldA)
  var bow = worldBow - axis * dot(axis, worldBow)
  if length(bow) < 1e-4'f32:
    let fallback = if abs(axis[1]) < 0.9'f32: vec3(0, 1, 0) else: vec3(1, 0, 0)
    bow = cross(axis, fallback)
  let safeStock = max(stockLength, span * 1.12'f32)
  let minBend = max(radius * 2.2'f32, 0.008'f32)
  let route = serviceHose(worldA, worldB, unit(bow), safeStock, radius, minBend = minBend)
  let m = rootMount.child(name, identity[Local, Local]())
  art.put(m, "hose", hoseMesh(route, ribs = ribs), hoseFinish)
  let fitR = radius * 1.48'f32
  let fitH = max(radius * 2.6'f32, 0.012'f32)
  let collar = machinedSleeveMesh(
    AssetCraftSpec(flutes: 8),
    bore = radius * 0.96'f32,
    radius = fitR,
    height = fitH,
    bevel = min(fitH * 0.18'f32, (fitR - radius * 0.96'f32) * 0.45'f32),
    fluteDepth = min(radius * 0.14'f32, (fitR - radius * 0.96'f32) * 0.35'f32))
  for isOut in [false, true]:
    let tag = if isOut: "fitOut" else: "fitIn"
    let fPose = route.fittingFrame(isOut)
    let p = fPose.translationPart
    let dir = vec3(fPose.cols[1][0], fPose.cols[1][1], fPose.cols[1][2])
    art.put(m.child(tag, alignYFrame(p, dir)), "sleeve", collar, fittingFinish)

proc emitFaceSlide*(art: var Sculpture, hostMount: Mount, hostBox: SpatialBox,
                    face: FaceDir, plan: PinnedSlide, t: Seconds,
                    carriageSize: Vec3, railFinish, pinFinish: Finish,
                    name = "slide"): tuple[mount: Mount, box: SpatialBox, sample: SlideSample] =
  ## Mount a guided `pinnedSlide` carriage onto `hostBox`'s `face` (even on a moving
  ## `nim-physics` rigid body!), complete with twin chrome guide rails and retractable
  ## locking pins driven directly by `slideAt(plan, t)`.
  let s = slideAt(plan, t)
  let f = sg.faceFrame(hostBox, face)
  let n = f.normal.fromSg
  let u = f.tangentU.fromSg
  let railR = clamp(min(carriageSize[0], min(carriageSize[1], carriageSize[2])) * 0.085'f32,
                    0.005'f32, 0.018'f32)
  let railSpan = max(s.travel + railR * 3'f32, railR * 4'f32)
  let railOffsetU = min(f.width, abs(dot(carriageSize, u))) * 0.32'f32
  for side in [-1'f32, 1'f32]:
    let tag = name & (if side < 0: "_railL" else: "_railR")
    let basePt = f.center.fromSg + u * (side * railOffsetU)
    let railFrame = alignYFrame(basePt, n)
    art.put(hostMount.child(tag, railFrame).child("rod", moveBy(0, railSpan * 0.5'f32, 0)),
            "cyl", cylinderMesh(railR, railSpan, sides = 14), railFinish)
    # Retractable locking pin perpendicular to guide rail, driven by `s.withdrawal`.
    let pinStart = basePt + n * (railR * 2.0'f32) + u * (side * (railR * 1.4'f32 + s.withdrawal))
    let pinLen = railR * 2.8'f32
    let pinTag = name & (if side < 0: "_pinL" else: "_pinR")
    art.put(hostMount.child(pinTag, alignYFrame(pinStart, u * side)).child("body", moveBy(0, pinLen * 0.5'f32, 0)),
            "pin", cylinderMesh(railR * 0.72'f32, pinLen, sides = 12), pinFinish)
  let cShift = n * s.travel
  let childMount = hostMount.child(name & "_carriage", moveBy(cShift[0], cShift[1], cShift[2]))
  let localBox = sg.attachOn(hostBox, face, carriageSize.toSg, tag = name)
  (childMount, localBox, s)

proc emitFaceFrame*(art: var Sculpture, site: Mount, host: SpatialBox, face: FaceDir,
                    border, depth: float32, frameFinish, coreFinish: Finish,
                    bevel = 0.004'f32, inset = 0'f32, coreInset = 0.006'f32,
                    emitCore = true, name = "") =
  ## Emit 4 mitered bevelled perimeter rails and an optional recessed core slab on `face`.
  let prefix = if name.len > 0: name elif host.tag.len > 0: host.tag & "_" & $face else: $face
  let fb = sg.frameFace(host, face, border, depth, inset, prefix)
  for rail in fb.rails:
    art.emitBox(site, rail, frameFinish, bevel = bevel, name = rail.tag)
  if emitCore:
    # Recessed below the outer frame rails by `coreInset`, yet strictly proud of `host`'s face
    # so the inner panel never z-fights with the underlying shell!
    let railProud = max(depth - inset, 0.004'f32)
    let coreProud = clamp(railProud - coreInset, 0.0015'f32, railProud * 0.65'f32)
    let coreThick = coreProud + 0.002'f32
    let coreBox = sg.attachOn(host, face, [
      if face in {facePosX, faceNegX}: coreThick else: fb.opening.size[0],
      if face in {facePosY, faceNegY}: coreThick else: fb.opening.size[1],
      if face in {facePosZ, faceNegZ}: coreThick else: fb.opening.size[2]
    ], inset = 0.002'f32, tag = prefix & "_core")
    art.emitBox(site, coreBox, coreFinish, bevel = min(bevel * 0.5'f32, coreProud * 0.4'f32), name = coreBox.tag)

type
  ProjectedTri = object
    a, b, c, normal: Vec3

func extractWorldTriangles(mesh: Mesh, meshPose: Pose): seq[ProjectedTri] =
  if mesh == nil or mesh.triangles.len == 0:
    return @[]
  result = newSeqOfCap[ProjectedTri](mesh.triangles.len)
  for tri in mesh.triangles:
    let a = posePoint(meshPose, mesh.vertices[tri[0]].rawVec3)
    let b = posePoint(meshPose, mesh.vertices[tri[1]].rawVec3)
    let c = posePoint(meshPose, mesh.vertices[tri[2]].rawVec3)
    let cr = cross(b - a, c - a)
    let nLen = length(cr)
    if nLen > 1e-10'f32:
      result.add ProjectedTri(a: a, b: b, c: c, normal: cr * (1'f32 / nLen))

func raycastTriangles(tris: openArray[ProjectedTri], origin, dir, faceNormal: Vec3,
                      minNormalDot = 0.22'f32): tuple[hit: bool, pos, normal: Vec3] =
  var bestT = Inf.float32
  var bestNormal = faceNormal
  for tri in tris:
    if dot(tri.normal, faceNormal) < minNormalDot:
      continue
    let e1 = tri.b - tri.a
    let e2 = tri.c - tri.a
    let h = cross(dir, e2)
    let det = dot(e1, h)
    if abs(det) < 1e-9'f32:
      continue
    let invDet = 1'f32 / det
    let s = origin - tri.a
    let u = invDet * dot(s, h)
    if u < -1e-5'f32 or u > 1.00001'f32:
      continue
    let q = cross(s, e1)
    let v = invDet * dot(dir, q)
    if v < -1e-5'f32 or u + v > 1.00001'f32:
      continue
    let t = invDet * dot(e2, q)
    if t >= 0'f32 and t < bestT:
      bestT = t
      bestNormal = tri.normal
  if bestT < Inf.float32:
    (true, origin + dir * bestT, bestNormal)
  else:
    (false, origin, faceNormal)

func projectSocketOntoTriangles(tris: openArray[ProjectedTri],
                                s: SocketPose, faceCenter: Vec3,
                                standoff: float32): tuple[hit: bool, socket: SocketPose] =
  let n = unit(s.normal.fromSg)
  let basePos = s.pos.fromSg
  let tuOrig = unit(s.tangentU.fromSg)
  let tvOrig = unit(s.tangentV.fromSg)
  let delta = basePos - faceCenter
  let uOff = dot(delta, tuOrig)
  let vOff = dot(delta, tvOrig)

  # Try exact position first; if a tapered/rounded corner lies outside the hull footprint,
  # pull inward along tangentU and/or radially toward faceCenter until landing flush on the skin.
  const pullFracs = [1.0'f32, 0.90'f32, 0.80'f32, 0.70'f32, 0.60'f32, 0.50'f32, 0.40'f32, 0.25'f32]
  for k in pullFracs:
    # First try pulling only the primary tangent axis (keeps vertical/horizontal rows aligned),
    # then try radial inward pull toward the face center.
    let candidates =
      if k == 1.0'f32:
        @[basePos]
      else:
        @[
          faceCenter + tuOrig * (uOff * k) + tvOrig * vOff,
          faceCenter + tuOrig * uOff + tvOrig * (vOff * k),
          faceCenter + tuOrig * (uOff * k) + tvOrig * (vOff * k)
        ]
    for cand in candidates:
      let hit = raycastTriangles(tris, cand + n * standoff, n * -1'f32, n)
      if hit.hit:
        let hn = unit(hit.normal)
        var tu = tuOrig - hn * dot(tuOrig, hn)
        if length(tu) < 1e-4'f32:
          let fallback = if abs(hn[0]) < 0.85'f32: vec3(1'f32, 0'f32, 0'f32) else: vec3(0'f32, 1'f32, 0'f32)
          tu = cross(hn, fallback)
        tu = unit(tu)
        let tv = unit(cross(hn, tu))
        return (true, SocketPose(
          pos: hit.pos.toSg,
          normal: hn.toSg,
          tangentU: tu.toSg,
          tangentV: tv.toSg,
          index: s.index,
          tag: s.tag))
  (false, s)

func projectSocketOntoMesh*(mesh: Mesh, meshPose: Pose, s: SocketPose,
                            faceCenter: Vec3, standoff = 0.25'f32): tuple[hit: bool, socket: SocketPose] =
  ## Project a face fastener socket inward along `-s.normal` onto the actual surface of
  ## `mesh` (transformed by `meshPose`), aligning its mounting normal flush to the sloped/curved skin.
  let tris = extractWorldTriangles(mesh, meshPose)
  projectSocketOntoTriangles(tris, s, faceCenter, max(standoff, 0.02'f32))

proc emitFasteners*(art: var Sculpture, site: Mount, host: SpatialBox, face: FaceDir,
                    finish: Finish, insetFromEdge = 0.02'f32, pitch = 0.12'f32,
                    acrossFlats = 0.011'f32, headHeight = 0.006'f32,
                    minPerEdge = 2, name = "") =
  ## Distribute chamfered hex bolts around the perimeter of `host`'s `face`.
  let prefix = if name.len > 0: name elif host.tag.len > 0: host.tag & "_bolt" else: "bolt"
  let sockets = sg.edgeFasteners(host, face, insetFromEdge, pitch, minPerEdge, 0'f32, prefix)
  if sockets.len == 0: return
  let bolt = hexBoltMesh(acrossFlats = acrossFlats, headHeight = headHeight,
                         washerRadius = acrossFlats * 0.72'f32,
                         washerHeight = headHeight * 0.28'f32,
                         shankDepth = headHeight * 0.45'f32)
  for s in sockets:
    art.put(site.child(s.tag, socketPose(s)), "hex", bolt, finish)

proc emitProjectedFasteners*(art: var Sculpture, site: Mount, host: SpatialBox, face: FaceDir,
                             hullMesh: Mesh, hullPose: Pose, finish: Finish,
                             insetFromEdge = 0.02'f32, pitch = 0.12'f32,
                             acrossFlats = 0.011'f32, headHeight = 0.006'f32,
                             minPerEdge = 2, name = "") =
  ## Distribute chamfered hex bolts around `host`'s `face`, projecting every bolt directly
  ## onto the actual tapered, lofted, or pressed `hullMesh` surface so zero bolts float.
  let prefix = if name.len > 0: name elif host.tag.len > 0: host.tag & "_bolt" else: "bolt"
  let sockets = sg.edgeFasteners(host, face, insetFromEdge, pitch, minPerEdge, 0'f32, prefix)
  if sockets.len == 0: return
  let tris = extractWorldTriangles(hullMesh, hullPose)
  if tris.len == 0:
    art.emitFasteners(site, host, face, finish, insetFromEdge, pitch,
                      acrossFlats, headHeight, minPerEdge, name)
    return
  let f = sg.faceFrame(host, face)
  let fc = f.center.fromSg
  let standoff = max(f.depth * 0.6'f32, 0.05'f32)
  let bolt = hexBoltMesh(acrossFlats = acrossFlats, headHeight = headHeight,
                         washerRadius = acrossFlats * 0.72'f32,
                         washerHeight = headHeight * 0.28'f32,
                         shankDepth = headHeight * 0.45'f32)
  let minSep = acrossFlats * 1.15'f32
  var placed: seq[Vec3]
  for s in sockets:
    let proj = projectSocketOntoTriangles(tris, s, fc, standoff)
    if not proj.hit:
      continue
    let pos = proj.socket.pos.fromSg
    var tooClose = false
    for prev in placed:
      if length(pos - prev) < minSep:
        tooClose = true
        break
    if tooClose:
      continue
    placed.add pos
    art.put(site.child(proj.socket.tag, socketPose(proj.socket)), "hex", bolt, finish)

proc emitTelescopingStrut*(art: var Sculpture, rootMount: Mount, name: string,
                           a, b: Vec3, restLength, rodRadius: float32,
                           barrelFinish, rodFinish, collarFinish: Finish) =
  ## Emit a live telescoping hydraulic actuator between moving world/root points `a` and `b`.
  ## Outer barrel holds constant length; inner rod slides smoothly along the exact `a -> b` axis.
  let span = length(b - a)
  if span < 1e-4'f32: return
  let dir = b - a
  let frame = alignYFrame(a, dir)
  let baseMount = rootMount.child(name, frame)
  let barrelR = rodRadius * 1.65'f32
  let barrelLen = min(max(restLength * 0.56'f32, rodRadius * 4'f32), span * 0.92'f32)
  let glandLen = min(barrelLen * 0.22'f32, rodRadius * 3.2'f32)

  # Outer hydraulic cylinder barrel anchored at socket A.
  art.put(baseMount.child("barrel", moveBy(0, barrelLen * 0.5'f32, 0)),
          "cyl", cylinderMesh(barrelR, barrelLen, sides = 18), barrelFinish)
  # Machined gland collar at barrel mouth.
  if glandLen > rodRadius * 0.8'f32:
    let sleeve = machinedSleeveMesh(
      AssetCraftSpec(flutes: 12),
      bore = rodRadius * 1.04'f32,
      radius = barrelR * 1.18'f32,
      height = glandLen,
      bevel = min(glandLen * 0.16'f32, barrelR * 0.14'f32),
      fluteDepth = min(barrelR * 0.06'f32, (barrelR * 1.18'f32 - rodRadius * 1.04'f32) * 0.35'f32))
    art.put(baseMount.child("gland", moveBy(0, barrelLen - glandLen * 0.5'f32, 0)),
            "collar", sleeve, collarFinish)
  # Inner chrome piston rod spanning from inside barrel to socket B.
  let rodStart = max(0'f32, barrelLen * 0.25'f32)
  let rodLen = max(span - rodStart, rodRadius * 2'f32)
  art.put(baseMount.child("rod", moveBy(0, rodStart + rodLen * 0.5'f32, 0)),
          "shaft", cylinderMesh(rodRadius, rodLen, sides = 16), rodFinish)
  # End clevis eyes at both moving sockets.
  let eyeR = barrelR * 1.12'f32
  art.put(baseMount.child("clevisA", moveBy(0, 0, 0)),
          "eye", cylinderMesh(eyeR, rodRadius * 1.6'f32, sides = 14), collarFinish)
  art.put(baseMount.child("clevisB", moveBy(0, span, 0)),
          "eye", cylinderMesh(eyeR, rodRadius * 1.6'f32, sides = 14), collarFinish)

# ---------------------------------------------------------------------------
# Physics-Rig Automatic Cladding (`nim-physics` Recipe / RigidTake -> Sculpture)
# ---------------------------------------------------------------------------
type
  EdgeDir* = FaceDir

  HullProfileKind* = enum
    hkBeveledBox
    hkTaperedCap
    hkLoftedArmor
    hkPressedShell

  MassHierarchyIssue* = object
    parent*: string
    child*: string
    parentMass*: float32
    childMass*: float32
    ratio*: float32
    message*: string

  RigCladStyle* = object
    armorFinish*: Finish
    frameFinish*: Finish
    accentFinish*: Finish
    hardwareFinish*: Finish
    rodFinish*: Finish
    hoseFinish*: Finish
    hullKind*: HullProfileKind
    bevel*: float32
    shellMargin*: float32
    frameBorderFraction*: float32
    frameDepth*: float32
    fastenerPitch*: float32
    fastenerInset*: float32
    collarFlutes*: int
    collarClearance*: float32
    hoseRibs*: int
    addCollars*: bool
    addStruts*: bool
    addHoses*: bool
    addFacePanels*: bool
    addFasteners*: bool
    addLouvres*: bool
    taperScaleU*: float32     ## Optional override for `hkTaperedCap` U taper (<= 0 uses 0.84)
    taperScaleV*: float32     ## Optional override for `hkTaperedCap` V taper (<= 0 uses 0.84)
    pressHeel*: float32       ## Optional override for `hkPressedShell` heel width (<= 0 uses 0.78)
    pressNose*: float32       ## Optional override for `hkPressedShell` nose width (<= 0 uses 0.90)
    pressRoundness*: float32  ## Optional override for `hkPressedShell` shoulder exponent (<= 0 uses 0.45)
    pressRim*: float32        ## Optional override for `hkPressedShell` rolled edge depth (<= 0 uses 0.11)
    pressCrown*: float32      ## Optional override for `hkPressedShell` spine crown (<= 0 uses 0.12)

  PartDressHook* = proc(art: var Sculpture, bodyMount: Mount, env: RigEnvelope, style: RigCladStyle) {.closure.}

  RigDressOverrides* = object
    partStyles*: Table[string, RigCladStyle]
    partHooks*: Table[string, PartDressHook]
    skipParts*: HashSet[string]

func initRigDressOverrides*(): RigDressOverrides =
  RigDressOverrides(
    partStyles: initTable[string, RigCladStyle](),
    partHooks: initTable[string, PartDressHook](),
    skipParts: initHashSet[string]()
  )

func defaultRigCladStyle*(armorFinish, frameFinish, accentFinish,
                          hardwareFinish, rodFinish: Finish,
                          hullKind = hkBeveledBox): RigCladStyle =
  RigCladStyle(
    armorFinish: armorFinish,
    frameFinish: frameFinish,
    accentFinish: accentFinish,
    hardwareFinish: hardwareFinish,
    rodFinish: rodFinish,
    hoseFinish: enamel(vec3(0.05, 0.055, 0.06), metal = 0.08, roughness = 0.52),
    hullKind: hullKind,
    bevel: 0.008'f32,
    shellMargin: 0.002'f32,
    frameBorderFraction: 0.14'f32,
    frameDepth: 0.012'f32,
    fastenerPitch: 0.14'f32,
    fastenerInset: 0.018'f32,
    collarFlutes: 16,
    collarClearance: 0.004'f32,
    hoseRibs: 20,
    addCollars: true,
    addStruts: true,
    addHoses: false,
    addFacePanels: true,
    addFasteners: true,
    addLouvres: false)

func rigHoses*(plan: Recipe, collarClearance = 0.004'f32,
               slackFactor = 1.65'f32): seq[HoseLink] =
  ## Derive flexible hydraulic return hose links directly from a `nim-physics` `Recipe`.
  var parts = newSeq[RigPartInput](plan.parts.len)
  for i, p in plan.parts:
    parts[i] = RigPartInput(name: p.name, center: p.center, size: p.size, mass: p.mass)
  var joints = newSeq[RigJointInput](plan.hinges.len)
  for i, h in plan.hinges:
    joints[i] = RigJointInput(support: h.support, load: h.load, point: h.point, axis: h.axis)
  sg.buildRigHoses(parts, joints, collarClearance = collarClearance, slackFactor = slackFactor)

func rigEnvelopes*(plan: Recipe, collarClearance = 0.004'f32): tuple[envelopes: seq[RigEnvelope], struts: seq[StrutLink]] =
  ## Derive cladding envelopes, hinge collar mounts, and hydraulic strut links
  ## directly from a `nim-physics` `Recipe`.
  var parts = newSeq[RigPartInput](plan.parts.len)
  for i, p in plan.parts:
    parts[i] = RigPartInput(name: p.name, center: p.center, size: p.size, mass: p.mass)
  var joints = newSeq[RigJointInput](plan.hinges.len)
  for i, h in plan.hinges:
    joints[i] = RigJointInput(support: h.support, load: h.load, point: h.point, axis: h.axis)
  sg.buildRigEnvelopes(parts, joints, collarClearance = collarClearance)

func lugOutwardLocalNormal(lug: sg.Vec3f, boxSize: sg.Vec3f): Vec3 =
  ## Identify the exact mounting face outward normal for a lug using size-normalized coordinates.
  let nx = lug[0] / max(boxSize[0] * 0.5'f32, 1e-5'f32)
  let ny = lug[1] / max(boxSize[1] * 0.5'f32, 1e-5'f32)
  let nz = lug[2] / max(boxSize[2] * 0.5'f32, 1e-5'f32)
  sg.faceDirVector(sg.dominantFace([nx, ny, nz])).fromSg

func isUnderSoleMount*(worldPos, worldNormal: Vec3,
                       floorMargin = 0.05'f32,
                       minDownwardDot = -0.5'f32): bool {.inline.} =
  ## True when a mount lies close to the ground plane (`y < floorMargin`) on a face
  ## whose world-space normal points downward (`normal.y < minDownwardDot`).
  worldPos[1] < floorMargin and worldNormal[1] < minDownwardDot

func auditMassHierarchy*(recipe: Recipe,
                         maxChildToParentRatio = 1.25'f32): seq[MassHierarchyIssue] =
  ## Audit every dynamic parent->child hinge in `recipe` and flag joints where the child
  ## limb outweighs its dynamic parent beyond `maxChildToParentRatio` (which causes
  ## solver instability and mirror drift in articulated `nim-physics` chains).
  ## Fixed/static parents (`mass <= 0`) have infinite inertia and are always stable.
  if not isFinite(maxChildToParentRatio) or maxChildToParentRatio <= 0'f32:
    raise newException(ValueError, "auditMassHierarchy requires positive finite maxChildToParentRatio")
  for h in recipe.hinges:
    let ia = recipe.partIndex(h.support)
    let ib = recipe.partIndex(h.load)
    if ia < 0 or ib < 0:
      continue
    let parent = recipe.parts[ia]
    let child = recipe.parts[ib]
    if parent.mass <= 0'f32 or child.mass <= 0'f32:
      continue
    let ratio = child.mass / parent.mass
    if ratio > maxChildToParentRatio:
      result.add MassHierarchyIssue(
        parent: parent.name,
        child: child.name,
        parentMass: parent.mass,
        childMass: child.mass,
        ratio: ratio,
        message: "Joint '" & parent.name & "' -> '" & child.name &
                 "': child mass (" & $child.mass & " kg) / parent mass (" &
                 $parent.mass & " kg) = " & $ratio &
                 " exceeds maxChildToParentRatio (" & $maxChildToParentRatio & ")")

func hingeDirectionSummary*(face: FaceDir,
                            edge: EdgeDir): tuple[axis: Vec3, positiveSwingsOutward: bool] =
  ## Return the right-handed hinge axis produced by `hingedAttachment(host, face, edge, ...)`
  ## and whether a positive `drive`/`driveMirrored` angle (`+deg`) swings the child body
  ## outward along `+faceNormal` (away from the parent) rather than inward into the parent.
  if sg.faceAxisIndex(face) == sg.faceAxisIndex(edge):
    raise newException(ValueError,
      "hingeDirectionSummary requires orthogonal face and edge (got " & $face & " and " & $edge & ")")
  let n = sg.faceDirVector(face).fromSg
  let e = sg.faceDirVector(edge).fromSg
  let ax = unit(cross(n, e))
  # Child center relative to shared-edge pivot lies along (+n - e).
  # Infinitesimal +angle rotation displaces child along `ax x (+n - e)`.
  let disp = cross(ax, n - e)
  (axis: ax, positiveSwingsOutward: dot(disp, n) > 0'f32)

proc cladRigidBody*(art: var Sculpture, bodyMount: Mount, env: RigEnvelope,
                    style: RigCladStyle) =
  ## Dress one rigid body automatically from its physics envelope and hinge mounts.
  let coreBox =
    if style.shellMargin > 0'f32 and
       min(env.localBox.size[0], min(env.localBox.size[1], env.localBox.size[2])) > style.shellMargin * 4'f32:
      sg.insetBox(env.localBox, style.shellMargin, style.shellMargin, style.shellMargin, env.name)
    else:
      env.localBox
  var shellMesh: Mesh = nil
  var shellPose: Pose = identity[Local, Local]()
  case style.hullKind
  of hkBeveledBox:
    shellMesh = beveledBoxMesh(coreBox, bevel = style.bevel)
    art.put(bodyMount, env.name & "_shell", shellMesh, style.armorFinish)
  of hkTaperedCap:
    # Taper outward along an unblocked primary face for sloped armored silhouettes!
    var crownFace = facePosY
    for cand in [facePosY, facePosZ, facePosX, faceNegX, faceNegZ, faceNegY]:
      if cand notin env.blockedFaces:
        crownFace = cand
        break
    let su = if style.taperScaleU > 0.05'f32: style.taperScaleU else: 0.84'f32
    let sv = if style.taperScaleV > 0.05'f32: style.taperScaleV else: 0.84'f32
    shellMesh = taperedHullMesh(coreBox, crownFace, scaleU = su, scaleV = sv, bevel = style.bevel)
    art.put(bodyMount, env.name & "_shell", shellMesh, style.armorFinish)
  of hkLoftedArmor:
    var loftFace = facePosY
    for cand in [facePosY, facePosZ, facePosX, faceNegX, faceNegZ, faceNegY]:
      if cand notin env.blockedFaces:
        loftFace = cand
        break
    shellMesh = loftedHullMesh(coreBox, loftFace, armorStations(0.84'f32, 0.18'f32, 0.24'f32), sides = 16)
    art.put(bodyMount, env.name & "_shell", shellMesh, style.armorFinish)
  of hkPressedShell:
    var pressFace = facePosY
    for cand in [facePosY, facePosZ, facePosX, faceNegX, faceNegZ, faceNegY]:
      if cand notin env.blockedFaces:
        pressFace = cand
        break
    let heel = if style.pressHeel > 0'f32: style.pressHeel else: 0.78'f32
    let nose = if style.pressNose > 0'f32: style.pressNose else: 0.90'f32
    let rnd = if style.pressRoundness > 0'f32: style.pressRoundness else: 0.45'f32
    let rim = if style.pressRim > 0'f32: style.pressRim else: 0.11'f32
    let crown = if style.pressCrown > 0'f32: style.pressCrown else: 0.12'f32
    (shellMesh, shellPose) = art.emitPressedShell(
      bodyMount, coreBox, pressFace, style.armorFinish,
      heel = heel, nose = nose, roundness = rnd, rim = rim, crown = crown,
      sides = 24, name = env.name & "_shell")

  if style.addFacePanels or style.addFasteners or style.addLouvres:
    for face in FaceDir:
      if face in env.blockedFaces: continue
      let f = sg.faceFrame(coreBox, face)
      let minSpan = min(f.width, f.height)
      if minSpan < 0.09'f32: continue
      # Never bolt proud hardware onto a downward-facing floor-contacting sole near y = 0.
      let faceWCenter = bodyMount.worldPoint(localPoint(f.center[0], f.center[1], f.center[2])).rawVec3
      let faceWTip = bodyMount.worldPoint(localPoint(f.center[0] + f.normal[0],
                                                     f.center[1] + f.normal[1],
                                                     f.center[2] + f.normal[2])).rawVec3
      let faceWNormal = unit(faceWTip - faceWCenter)
      if faceWCenter[1] >= -0.02'f32 and isUnderSoleMount(faceWCenter, faceWNormal):
        continue
      let border = clamp(minSpan * style.frameBorderFraction, 0.012'f32, minSpan * 0.24'f32)
      let depth = min(style.frameDepth, f.depth * 0.14'f32)
      # Shrink face-mounted frames along tangent axes only on tapered/lofted/pressed hulls so
      # the trim seats flush on the outer waist without clipping into chamfered corners.
      let hostForFace =
        if style.hullKind == hkBeveledBox: coreBox
        else:
          let axIdx = sg.faceAxisIndex(face)
          let mx = if axIdx == 0: 0'f32 else: coreBox.size[0] * 0.11'f32
          let my = if axIdx == 1: 0'f32 else: coreBox.size[1] * 0.11'f32
          let mz = if axIdx == 2: 0'f32 else: coreBox.size[2] * 0.11'f32
          sg.insetBox(coreBox, mx, my, mz, coreBox.tag)
      if style.addFacePanels and depth > 0.002'f32:
        art.emitFaceFrame(bodyMount, hostForFace, face, border, depth,
                          style.frameFinish, style.accentFinish,
                          bevel = min(style.bevel * 0.5'f32, border * 0.22'f32),
                          inset = depth * 0.35'f32, coreInset = depth * 0.45'f32,
                          emitCore = true, name = env.name & "_" & $face)
      if style.addLouvres and face == faceNegZ and minSpan >= 0.16'f32:
        art.emitLouvres(bodyMount, hostForFace, face, count = 4, finish = style.frameFinish,
                        slatDepth = max(depth * 1.15'f32, 0.012'f32),
                        slatThickness = 0.004'f32, tiltDeg = 32'f32,
                        marginU = border * 1.15'f32, marginV = border * 1.15'f32,
                        name = env.name & "_" & $face & "_louvre")
      if style.addFasteners and minSpan > style.fastenerInset * 4'f32:
        let boltFlat = clamp(minSpan * 0.032'f32, 0.006'f32, 0.016'f32)
        if style.hullKind == hkBeveledBox:
          art.emitFasteners(bodyMount, hostForFace, face, style.hardwareFinish,
                            insetFromEdge = style.fastenerInset,
                            pitch = max(style.fastenerPitch, boltFlat * 4'f32),
                            acrossFlats = boltFlat, headHeight = boltFlat * 0.55'f32,
                            minPerEdge = 2, name = env.name & "_" & $face & "_bolt")
        else:
          # Project every bolt directly onto the actual tapered/lofted/pressed hull surface!
          art.emitProjectedFasteners(bodyMount, hostForFace, face, shellMesh, shellPose,
                                     style.hardwareFinish,
                                     insetFromEdge = style.fastenerInset,
                                     pitch = max(style.fastenerPitch, boltFlat * 4'f32),
                                     acrossFlats = boltFlat, headHeight = boltFlat * 0.55'f32,
                                     minPerEdge = 2, name = env.name & "_" & $face & "_bolt")

  if style.addCollars:
    for idx, hm in env.hinges:
      if not hm.isLoad: continue # Emit one collar per joint (owned by the moving load).
      let r = hm.collarRadius
      let bore = r * 0.42'f32
      let hLen = hm.collarLength
      let bev = min(r * 0.14'f32, hLen * 0.16'f32)
      let fDepth = min(r * 0.07'f32, (r - bore) * 0.32'f32)
      let sleeve = machinedSleeveMesh(
        AssetCraftSpec(flutes: style.collarFlutes),
        bore = bore, radius = r, height = hLen, bevel = bev, fluteDepth = fDepth)
      let ax = hm.localAxis.fromSg
      let startPt = hm.localPoint.fromSg - unit(ax) * (hLen * 0.5'f32)
      let collarMount = bodyMount.child(env.name & "_hinge_" & $idx, alignYFrame(startPt, ax))
      art.put(collarMount, "collar", sleeve, style.hardwareFinish)
      art.put(collarMount.child("pin", moveBy(0, hLen * 0.5'f32, 0)),
              "axle", cylinderMesh(bore * 0.96'f32, hLen * 1.16'f32, sides = 16), style.rodFinish)

proc cladPoseTableImpl(art: var Sculpture, rootMount: Mount, plan: Recipe,
                       poses: openArray[Pose], style: RigCladStyle,
                       overrides: RigDressOverrides,
                       customDress: proc(art: var Sculpture, bodyMount: Mount, env: RigEnvelope)) =
  if poses.len != plan.parts.len:
    raise newException(ValueError,
      "cladPoseTable: expected " & $plan.parts.len & " poses for recipe, got " & $poses.len)
  let (envelopes, struts) = rigEnvelopes(plan, collarClearance = style.collarClearance)
  for i, env in envelopes:
    if env.name in overrides.skipParts:
      continue
    let bm = rootMount.child(env.name, poses[i])
    let partStyle =
      if env.name in overrides.partStyles: overrides.partStyles[env.name]
      else: style
    if env.name in overrides.partHooks and overrides.partHooks[env.name] != nil:
      overrides.partHooks[env.name](art, bm, env, partStyle)
    elif customDress != nil:
      customDress(art, bm, env)
    else:
      art.cladRigidBody(bm, env, partStyle)
  if style.addStruts:
    for idx, st in struts:
      let ia = plan.partIndex(st.support)
      let ib = plan.partIndex(st.load)
      let worldA = posePoint(poses[ia], st.supportLug.fromSg)
      let worldB = posePoint(poses[ib], st.loadLug.fromSg)
      let normA = unit(poseDir(poses[ia], lugOutwardLocalNormal(st.supportLug, plan.parts[ia].size)))
      let normB = unit(poseDir(poses[ib], lugOutwardLocalNormal(st.loadLug, plan.parts[ib].size)))
      # Guard against under-sole struts poking underground on grounded/flipped boots!
      if isUnderSoleMount(worldA, normA) or isUnderSoleMount(worldB, normB):
        continue
      art.emitTelescopingStrut(rootMount, "strut_" & $idx & "_" & st.load,
                               worldA, worldB, st.restLength, st.rodRadius,
                               style.frameFinish, style.rodFinish, style.hardwareFinish)
  if style.addHoses:
    let hoses = rigHoses(plan, collarClearance = style.collarClearance)
    for idx, hl in hoses:
      let ia = plan.partIndex(hl.support)
      let ib = plan.partIndex(hl.load)
      let worldA = posePoint(poses[ia], hl.supportPort.fromSg)
      let worldB = posePoint(poses[ib], hl.loadPort.fromSg)
      let normA = unit(poseDir(poses[ia], lugOutwardLocalNormal(hl.supportPort, plan.parts[ia].size)))
      let normB = unit(poseDir(poses[ib], lugOutwardLocalNormal(hl.loadPort, plan.parts[ib].size)))
      if isUnderSoleMount(worldA, normA) or isUnderSoleMount(worldB, normB):
        continue
      let worldBow = poseDir(poses[ia], hl.bowLocal.fromSg)
      art.emitServiceHoseLink(rootMount, "hose_" & $idx & "_" & hl.load,
                              worldA, worldB, worldBow, hl.stockLength, hl.hoseRadius,
                              style.hoseFinish, style.hardwareFinish, ribs = style.hoseRibs)

proc cladPoseTable*(art: var Sculpture, rootMount: Mount, plan: Recipe,
                    poses: openArray[Pose], style: RigCladStyle,
                    overrides: RigDressOverrides) =
  ## Dress every rigid body, live telescoping actuator, and hydraulic hose of `plan`
  ## using pre-solved `poses` (`poses.len == plan.parts.len`), honoring per-part style
  ## overrides, custom dressing hooks, and skipped parts.
  cladPoseTableImpl(art, rootMount, plan, poses, style, overrides, nil)

proc cladPoseTable*(art: var Sculpture, rootMount: Mount, plan: Recipe,
                    poses: openArray[Pose], style: RigCladStyle,
                    customDress: proc(art: var Sculpture, bodyMount: Mount, env: RigEnvelope) = nil) =
  ## Convenience overload of `cladPoseTable` without `RigDressOverrides`.
  cladPoseTableImpl(art, rootMount, plan, poses, style, default(RigDressOverrides), customDress)

proc cladRigidTake*(art: var Sculpture, rootMount: Mount, plan: Recipe,
                    take: RigidTake, t: Tick, style: RigCladStyle,
                    overrides: RigDressOverrides) =
  ## Dress every rigid body and live telescoping actuator of a baked `nim-physics` take at tick `t`,
  ## honoring per-part style overrides, custom dressing hooks, and skipped parts.
  var poses = newSeq[Pose](plan.parts.len)
  for i in 0 ..< plan.parts.len:
    poses[i] = take.rigidPose(i, t)
  art.cladPoseTable(rootMount, plan, poses, style, overrides)

proc cladRigidTake*(art: var Sculpture, rootMount: Mount, plan: Recipe,
                    take: RigidTake, t: Tick, style: RigCladStyle,
                    customDress: proc(art: var Sculpture, bodyMount: Mount, env: RigEnvelope) = nil) =
  ## Dress every rigid body and live telescoping actuator of a baked `nim-physics` take at tick `t`.
  var poses = newSeq[Pose](plan.parts.len)
  for i in 0 ..< plan.parts.len:
    poses[i] = take.rigidPose(i, t)
  art.cladPoseTable(rootMount, plan, poses, style, customDress)

# ---------------------------------------------------------------------------
# Relative Physics-Rig Builder (Pure Compile-Time `const` Compatible)
# ---------------------------------------------------------------------------
type
  RigBoxEntry* = object
    name*: string
    box*: SpatialBox

  RigBuilder* = object
    recipe*: Recipe
    boxes*: seq[RigBoxEntry]

func initRigBuilder*(duration: Tick, hz = 240, minSpeed = 0.08'f32): RigBuilder =
  RigBuilder(recipe: rigidScene(duration, hz = hz, minSpeed = minSpeed), boxes: @[])

func hasBox*(rb: RigBuilder, name: string): bool =
  for e in rb.boxes:
    if e.name == name: return true
  false

func boxOf*(rb: RigBuilder, name: string): SpatialBox =
  for e in rb.boxes:
    if e.name == name: return e.box
  raise newException(ValueError, "RigBuilder: unknown part `" & name & "`")

func addBase*(rb: var RigBuilder, name: string, size: Vec3,
              center = vec3(0, 0, 0), mass = 0'f32,
              friction = 0.55'f32, rebound = 0'f32) =
  ## Declare a root rigid body (mass = 0 fixes it in world space).
  let b = makeBox(center, size, name)
  rb.boxes.add RigBoxEntry(name: name, box: b)
  rb.recipe.rigidBox(name, center, size, mass = mass, friction = friction, rebound = rebound)

func addBall*(rb: var RigBuilder, name: string, center: Vec3, radius, mass: float32,
              velocity = vec3(0, 0, 0), friction = 0.4'f32, rebound = 0.15'f32) =
  ## Declare a spherical rigid body (also registers its bounding `SpatialBox` in `rb.boxes`).
  let d = radius * 2'f32
  let b = makeBox(center, vec3(d, d, d), name)
  rb.boxes.add RigBoxEntry(name: name, box: b)
  rb.recipe.rigidBall(name, center, radius, mass = mass,
                      velocity = velocity, friction = friction, rebound = rebound)

func attachHinged*(rb: var RigBuilder, parent, name: string,
                   face, edgeDir: FaceDir, size: Vec3, mass: float32,
                   gap = 0.008'f32, align = 0'f32, hingeOffset = 0'f32,
                   friction = 0.55'f32, rebound = 0'f32) =
  ## Attach a hinged child rigid body flush to `parent`'s `face` along `edgeDir`.
  ## Automatically computes child center, shared-edge pivot, and unit rotation axis.
  let host = rb.boxOf(parent)
  let (child, pivot, axis) = sg.hingedAttachment(host, face, edgeDir, size.toSg,
                                                 gap = gap, align = align,
                                                 hingeOffset = hingeOffset, tag = name)
  rb.boxes.add RigBoxEntry(name: name, box: child)
  rb.recipe.rigidBox(name, child.center.fromSg, size, mass = mass,
                     friction = friction, rebound = rebound)
  rb.recipe.hingeAt(parent, name, pivot.fromSg, axis.fromSg)

func attachMirroredHinged*(rb: var RigBuilder, parent, baseName: string,
                           face, edgeDir: FaceDir, size: Vec3, mass: float32,
                           gap = 0.008'f32, align = 0'f32, hingeOffset = 0'f32,
                           friction = 0.55'f32, rebound = 0'f32) =
  ## Attach symmetric `.R` (starboard) and `.L` (port) hinged parts across X.
  ## If `parent.R` and `parent.L` already exist, attaches each child to its matching half;
  ## otherwise attaches both halves to the single central `parent`.
  let parentR = if rb.hasBox(starboard.sided(parent)): starboard.sided(parent) else: parent
  let parentL = if rb.hasBox(port.sided(parent)): port.sided(parent) else: parent
  let nameR = starboard.sided(baseName)
  let nameL = port.sided(baseName)
  let hostR = rb.boxOf(parentR)
  let (childR, pivotR, axisR) = sg.hingedAttachment(hostR, face, edgeDir, size.toSg,
                                                    gap = gap, align = align,
                                                    hingeOffset = hingeOffset, tag = nameR)
  rb.boxes.add RigBoxEntry(name: nameR, box: childR)
  rb.recipe.rigidBox(nameR, childR.center.fromSg, size, mass = mass,
                     friction = friction, rebound = rebound)
  rb.recipe.hingeAt(parentR, nameR, pivotR.fromSg, axisR.fromSg)

  # Mirror across YZ plane: X flips sign; axial rotation vector (ax, ay, az) -> (ax, -ay, -az).
  let childL = sg.mirrorBoxX(childR, nameL)
  let pivotL = vec3(-pivotR[0], pivotR[1], pivotR[2])
  let axisL = vec3(axisR[0], -axisR[1], -axisR[2])
  rb.boxes.add RigBoxEntry(name: nameL, box: childL)
  rb.recipe.rigidBox(nameL, childL.center.fromSg, size, mass = mass,
                     friction = friction, rebound = rebound)
  rb.recipe.hingeAt(parentL, nameL, pivotL, axisL)

func drive*(rb: var RigBuilder, load: string, start, finish: Tick,
            target, torque: float32, frequency = 24'f32) =
  rb.recipe.driveHinge(load, start, finish, target, torque, frequency = frequency)

func driveMirrored*(rb: var RigBuilder, baseName: string, start, finish: Tick,
                    target, torque: float32, stagger = Tick(0),
                    frequency = 24'f32) =
  ## Drive both `.R` and `.L` mirrored hinges symmetrically (since `.L`'s axial vector is
  ## already reflected, equal `target` degrees produces mirror-symmetric motion!).
  rb.recipe.driveHinge(starboard.sided(baseName), start, finish, target, torque,
                       frequency = frequency)
  rb.recipe.driveHinge(port.sided(baseName), Tick(int64(start) + int64(stagger)),
                       Tick(int64(finish) + int64(stagger)), target, torque,
                       frequency = frequency)

func finishRig*(rb: RigBuilder, maxMassRatio = 0'f32): Recipe =
  result = rb.recipe
  result.validateRecipe()
  if maxMassRatio > 0'f32:
    let issues = auditMassHierarchy(result, maxChildToParentRatio = maxMassRatio)
    if issues.len > 0:
      raise newException(ValueError, "Mass hierarchy guardrail failed: " & issues[0].message)

# ---------------------------------------------------------------------------
# Compile-Time Macro 1: `spatialAssembly` (Zero-Coordinate Procedural Grammar)
# ---------------------------------------------------------------------------
proc expandSpatialBody(body, artPtrSym, siteSym, boxSym, bevelSym: NimNode): NimNode {.compileTime.}

proc expandOnFace(body, artPtrSym, siteSym, boxSym, faceExpr, bevelSym: NimNode): NimNode {.compileTime.} =
  result = newStmtList()
  let artExpr = newTree(nnkBracketExpr, artPtrSym)
  for st in body:
    if st.kind == nnkCommentStmt: continue
    if st.kind notin {nnkCall, nnkCommand}:
      error("Inside `on <face>:`, expected `frame(...)`, `grid(...)`, `louvres(...)`, `fasteners(...)`, or `raw:`", st)
    let verb = st[0].strVal
    case verb
    of "frame":
      # frame(border, depth, frameFinish, coreFinish, ...)
      var call = newCall(bindSym"emitFaceFrame", artExpr.copyNimTree, siteSym, boxSym, faceExpr)
      for i in 1 ..< st.len: call.add st[i]
      call.copyLineInfo(st)
      result.add call
    of "fasteners":
      # fasteners(finish, insetFromEdge = ..., pitch = ...)
      var call = newCall(bindSym"emitFasteners", artExpr.copyNimTree, siteSym, boxSym, faceExpr)
      for i in 1 ..< st.len: call.add st[i]
      call.copyLineInfo(st)
      result.add call
    of "grid":
      # grid(cols, rows, depth, finish, gapU = ..., gapV = ..., inset = ..., marginU = ..., marginV = ...)
      if st.len < 5:
        error("grid expects at least (cols, rows, depth, finish)", st)
      let colsN = st[1]; let rowsN = st[2]; let depthN = st[3]; let finN = st[4]
      var gridCall = newCall(bindSym"gridFace", boxSym, faceExpr, colsN, rowsN, depthN)
      for i in 5 ..< st.len: gridCall.add st[i]
      let cellSym = genSym(nskForVar, "gcell")
      let loopStmt = quote do:
        for `cellSym` in `gridCall`:
          emitBox(`artPtrSym`[], `siteSym`, `cellSym`, `finN`, bevel = `bevelSym`)
      loopStmt.copyLineInfo(st)
      result.add loopStmt
    of "louvres":
      # louvres(count, finish, slatDepth = ..., tiltDeg = ..., ...)
      var call = newCall(bindSym"emitLouvres", artExpr.copyNimTree, siteSym, boxSym, faceExpr)
      for i in 1 ..< st.len: call.add st[i]
      call.copyLineInfo(st)
      result.add call
    of "raw":
      if st.len != 2 or st[1].kind != nnkStmtList:
        error("Use `raw:` followed by a block of Nim statements", st)
      let artIdent = ident"art"
      let siteIdent = ident"site"
      let boxIdent = ident"box"
      let bevelIdent = ident"bevel"
      let rawBody = st[1]
      let rawBlock = quote do:
        block:
          template `artIdent`(): var Sculpture {.used.} = `artPtrSym`[]
          let `siteIdent` {.used.} = `siteSym`
          let `boxIdent` {.used.} = `boxSym`
          template `bevelIdent`(): var float32 {.used.} = `bevelSym`
          `rawBody`
      rawBlock.copyLineInfo(st)
      result.add rawBlock
    else:
      error("Unknown `on <face>` directive `" & verb & "` (expected frame, grid, louvres, fasteners, or raw)", st)

proc expandSpatialBody(body, artPtrSym, siteSym, boxSym, bevelSym: NimNode): NimNode {.compileTime.} =
  result = newStmtList()
  let artExpr = newTree(nnkBracketExpr, artPtrSym)
  for st in body:
    if st.kind == nnkCommentStmt: continue
    if st.kind == nnkAsgn and st[0].kind == nnkIdent and st[0].strVal == "bevel":
      let v = st[1]
      result.add quote do: `bevelSym` = float32(`v`)
      continue
    if st.kind notin {nnkCall, nnkCommand}:
      error("Expected spatialAssembly directive (emit, tapered, loft, inset, splitX/Y/Z, repeatX/Y/Z, attach, on, raw)", st)
    if st[0].kind != nnkIdent:
      error("Expected directive name in spatialAssembly", st[0])
    let verb = st[0].strVal
    case verb
    of "emit":
      if st.len < 2:
        error("`emit` expects a Finish expression (and optional bevel/name args)", st)
      var call = newCall(bindSym"emitBox", artExpr.copyNimTree, siteSym, boxSym, st[1])
      var hasBevel = false
      for i in 2 ..< st.len:
        if st[i].kind == nnkExprEqExpr and st[i][0].strVal == "bevel":
          hasBevel = true
        call.add st[i]
      if not hasBevel:
        call.add newTree(nnkExprEqExpr, ident"bevel", bevelSym)
      call.copyLineInfo(st)
      result.add call
    of "tapered":
      # tapered facePosY, finish, scaleU = 0.72, scaleV = 0.72, ...
      if st.len < 3:
        error("`tapered` expects (face, finish, ...)", st)
      var call = newCall(bindSym"emitTapered", artExpr.copyNimTree, siteSym, boxSym, st[1], st[2])
      var hasBevel = false
      for i in 3 ..< st.len:
        if st[i].kind == nnkExprEqExpr and st[i][0].strVal == "bevel":
          hasBevel = true
        call.add st[i]
      if not hasBevel:
        call.add newTree(nnkExprEqExpr, ident"bevel", bevelSym)
      call.copyLineInfo(st)
      result.add call
    of "loft":
      # loft facePosY, stations, finish, sides = 20
      if st.len < 4:
        error("`loft` expects (face, stations, finish, ...)", st)
      var call = newCall(bindSym"emitLofted", artExpr.copyNimTree, siteSym, boxSym, st[1], st[2], st[3])
      for i in 4 ..< st.len: call.add st[i]
      call.copyLineInfo(st)
      result.add call
    of "pressedShell":
      # pressedShell facePosY, finish, heel = 0.78, nose = 0.90, ...
      if st.len < 3:
        error("`pressedShell` expects (face, finish, ...)", st)
      var call = newCall(bindSym"emitPressedShell", artExpr.copyNimTree, siteSym, boxSym, st[1], st[2])
      for i in 3 ..< st.len: call.add st[i]
      call.copyLineInfo(st)
      result.add call
    of "inset":
      if st.len != 5 or st[4].kind != nnkStmtList:
        error("Use `inset mx, my, mz:` followed by a block", st)
      let childBox = genSym(nskLet, "insetBox")
      let mx = st[1]; let my = st[2]; let mz = st[3]
      let inner = expandSpatialBody(st[4], artPtrSym, siteSym, childBox, bevelSym)
      result.add quote do:
        block:
          let `childBox` = insetBox(`boxSym`, float32(`mx`), float32(`my`), float32(`mz`))
          `inner`
    of "splitX", "splitY", "splitZ":
      if st.len < 3 or st[^1].kind != nnkStmtList:
        error("Use `" & verb & " [r1, r2, ...], gap = 0.01:` followed by a block", st)
      let axisSym = case verb
        of "splitX": bindSym"axisX"
        of "splitY": bindSym"axisY"
        else: bindSym"axisZ"
      var splitCall = newCall(bindSym"splitAxis", boxSym, axisSym)
      for i in 1 ..< st.len - 1: splitCall.add st[i]
      let cellBox = genSym(nskForVar, "cellBox")
      let idxIdent = ident"cellIndex"
      let boxIdent = ident"cell"
      let inner = expandSpatialBody(st[^1], artPtrSym, siteSym, cellBox, bevelSym)
      result.add quote do:
        for `idxIdent`, `cellBox` in `splitCall`:
          let `boxIdent` {.used.} = `cellBox`
          `inner`
    of "repeatX", "repeatY", "repeatZ":
      if st.len < 3 or st[^1].kind != nnkStmtList:
        error("Use `" & verb & " count, gap = 0.01:` followed by a block", st)
      let axisSym = case verb
        of "repeatX": bindSym"axisX"
        of "repeatY": bindSym"axisY"
        else: bindSym"axisZ"
      var repCall = newCall(bindSym"repeatAxis", boxSym, axisSym)
      for i in 1 ..< st.len - 1: repCall.add st[i]
      let cellBox = genSym(nskForVar, "repBox")
      let idxIdent = ident"cellIndex"
      let boxIdent = ident"cell"
      let inner = expandSpatialBody(st[^1], artPtrSym, siteSym, cellBox, bevelSym)
      result.add quote do:
        for `idxIdent`, `cellBox` in `repCall`:
          let `boxIdent` {.used.} = `cellBox`
          `inner`
    of "attach":
      if st.len < 4 or st[^1].kind != nnkStmtList:
        error("Use `attach facePosY, vec3(w, h, d), ...:` followed by a block", st)
      var attCall = newCall(bindSym"attachOn", boxSym)
      for i in 1 ..< st.len - 1: attCall.add st[i]
      let childBox = genSym(nskLet, "attachedBox")
      let inner = expandSpatialBody(st[^1], artPtrSym, siteSym, childBox, bevelSym)
      result.add quote do:
        block:
          let `childBox` = `attCall`
          `inner`
    of "on":
      if st.len != 3 or st[2].kind != nnkStmtList:
        error("Use `on facePosZ:` followed by face directives", st)
      result.add expandOnFace(st[2], artPtrSym, siteSym, boxSym, st[1], bevelSym)
    of "raw":
      if st.len != 2 or st[1].kind != nnkStmtList:
        error("Use `raw:` followed by a block of Nim statements", st)
      let artIdent = ident"art"
      let siteIdent = ident"site"
      let boxIdent = ident"box"
      let bevelIdent = ident"bevel"
      let rawBody = st[1]
      let rawBlock = quote do:
        block:
          template `artIdent`(): var Sculpture {.used.} = `artPtrSym`[]
          let `siteIdent` {.used.} = `siteSym`
          let `boxIdent` {.used.} = `boxSym`
          template `bevelIdent`(): var float32 {.used.} = `bevelSym`
          `rawBody`
      rawBlock.copyLineInfo(st)
      result.add rawBlock
    else:
      error("Unknown spatialAssembly directive `" & verb & "`", st)

macro spatialAssembly*(art: var Sculpture, site: Mount, rootBox: SpatialBox,
                       body: untyped): untyped =
  ## Declarative spatial-grammar DSL: compose beveled shells, face frames, grids,
  ## fasteners, proportional splits, flush face attachments, and direct `raw:` Nim escape hatches.
  if body.kind != nnkStmtList or body.len == 0:
    error("spatialAssembly body cannot be empty", body)
  let artPtrSym = genSym(nskLet, "sgArtPtr")
  let siteSym = genSym(nskLet, "sgSite")
  let boxSym = genSym(nskLet, "sgRoot")
  let bevelSym = genSym(nskVar, "sgBevel")
  let expanded = expandSpatialBody(body, artPtrSym, siteSym, boxSym, bevelSym)
  result = quote do:
    block:
      let `artPtrSym` = addr(`art`)
      let `siteSym` = `site`
      let `boxSym` = `rootBox`
      var `bevelSym` = 0.006'f32
      `expanded`

# ---------------------------------------------------------------------------
# Compile-Time Macro 2: `rigidAssembly` (Zero-Coordinate `nim-physics` Recipe DSL)
# ---------------------------------------------------------------------------
macro rigidAssembly*(duration: Tick, body: untyped): untyped =
  ## Compile-time declarative `nim-physics` rig builder.
  ## Bind to `const` so all box attachments, hinge pivots, symmetry, and motor cues
  ## are verified at compile time before baking with `build/rigid/bake`.
  ##
  ## Optional header directives (at top of body):
  ## - `hz = 240`
  ## - `minSpeed = 0.08'f32`
  ##
  ## Directives:
  ## - `base "name", size = vec3(...), center = vec3(...), mass = 0.0`
  ## - `ball "name", center = vec3(...), radius = 0.12, mass = 2.0`
  ## - `hinged "parent", "name", facePosY, facePosZ, size = vec3(...), mass = 10.0`
  ## - `mirrored "parent", "name", facePosX, facePosY, size = vec3(...), mass = 8.0`
  ## - `drive "name", startTick, endTick, target = 45.0, torque = 200.0`
  ## - `driveMirrored "name", startTick, endTick, target = 60.0, torque = 150.0, stagger = Tick(0)`
  ## - `raw:` direct Nim block with `rb` (`var RigBuilder`) in scope
  if body.kind != nnkStmtList or body.len == 0:
    error("rigidAssembly body cannot be empty", body)
  let rbSym = genSym(nskVar, "rigBuilder")
  var hzExpr: NimNode = nil
  var minSpeedExpr: NimNode = nil
  var maxMassRatioExpr: NimNode = nil
  var bodyStmts = newStmtList()
  var startedBody = false

  for st in body:
    if st.kind == nnkCommentStmt: continue
    if st.kind == nnkAsgn and st[0].kind == nnkIdent:
      let k = st[0].strVal
      if k in ["hz", "minSpeed", "maxMassRatio"]:
        if startedBody:
          error("`" & k & "` must appear at the top of rigidAssembly before rig directives", st)
        if k == "hz":
          if hzExpr != nil: error("Duplicate `hz` directive in rigidAssembly", st)
          hzExpr = st[1]
        elif k == "minSpeed":
          if minSpeedExpr != nil: error("Duplicate `minSpeed` directive in rigidAssembly", st)
          minSpeedExpr = st[1]
        else:
          if maxMassRatioExpr != nil: error("Duplicate `maxMassRatio` directive in rigidAssembly", st)
          maxMassRatioExpr = st[1]
        continue
      error("Unknown rigidAssembly header option `" & k & "` (expected `hz`, `minSpeed`, or `maxMassRatio`)", st)

    startedBody = true
    if st.kind notin {nnkCall, nnkCommand} or st[0].kind != nnkIdent:
      error("Expected rigidAssembly directive (`base`, `ball`, `hinged`, `mirrored`, `drive`, `driveMirrored`, `raw`)", st)
    let verb = st[0].strVal
    case verb
    of "base":
      var call = newCall(bindSym"addBase", rbSym)
      for i in 1 ..< st.len: call.add st[i]
      call.copyLineInfo(st)
      bodyStmts.add call
    of "ball":
      var call = newCall(bindSym"addBall", rbSym)
      for i in 1 ..< st.len: call.add st[i]
      call.copyLineInfo(st)
      bodyStmts.add call
    of "hinged":
      var call = newCall(bindSym"attachHinged", rbSym)
      for i in 1 ..< st.len: call.add st[i]
      call.copyLineInfo(st)
      bodyStmts.add call
    of "mirrored":
      var call = newCall(bindSym"attachMirroredHinged", rbSym)
      for i in 1 ..< st.len: call.add st[i]
      call.copyLineInfo(st)
      bodyStmts.add call
    of "drive":
      var call = newCall(bindSym"drive", rbSym)
      for i in 1 ..< st.len: call.add st[i]
      call.copyLineInfo(st)
      bodyStmts.add call
    of "driveMirrored":
      var call = newCall(bindSym"driveMirrored", rbSym)
      for i in 1 ..< st.len: call.add st[i]
      call.copyLineInfo(st)
      bodyStmts.add call
    of "raw":
      if st.len != 2 or st[1].kind != nnkStmtList:
        error("Use `raw:` followed by a block of Nim statements", st)
      let rbIdent = ident"rb"
      let rawBody = st[1]
      let rawBlock = quote do:
        block:
          template `rbIdent`(): var RigBuilder {.used.} = `rbSym`
          `rawBody`
      rawBlock.copyLineInfo(st)
      bodyStmts.add rawBlock
    else:
      error("Unknown rigidAssembly directive `" & verb & "`", st)

  var stmts = newStmtList()
  var initCall = newCall(bindSym"initRigBuilder", duration)
  if hzExpr != nil:
    initCall.add newTree(nnkExprEqExpr, ident"hz", hzExpr)
  if minSpeedExpr != nil:
    initCall.add newTree(nnkExprEqExpr, ident"minSpeed", newCall(ident"float32", minSpeedExpr))
  var finishCall = newCall(bindSym"finishRig", rbSym)
  if maxMassRatioExpr != nil:
    finishCall.add newTree(nnkExprEqExpr, ident"maxMassRatio", newCall(ident"float32", maxMassRatioExpr))
  stmts.add quote do:
    var `rbSym` = `initCall`
  stmts.add bodyStmts
  stmts.add finishCall
  result = newTree(nnkBlockStmt, newEmptyNode(), stmts)
