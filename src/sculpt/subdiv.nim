## General-purpose Pixar-style Catmull-Clark subdivision surface engine with
## semi-sharp DeRose-Kass-Truong creases, bilateral mirroring, and a compile-time
## checked `facs` blendshape / Action Unit macro for high-density character authoring.
import std/[macros, math, tables, sets]
import ./api
export api

type
  EdgeKey* = tuple[a, b: int32]
  ControlCage* = object
    vertices*: seq[Vec3]
    uv*: seq[array[2, float32]]
    varying*: seq[Vec3]
    faces*: seq[seq[int32]]
    creases*: Table[EdgeKey, float32]

  VertexDelta* = object
    index*: int32
    offset*: Vec3
    varyingDelta*: Vec3
  ActionUnit* = object
    name*: string
    deltas*: seq[VertexDelta]

func edgeKey*(a, b: int32): EdgeKey {.inline.} =
  if a < b: (a, b) else: (b, a)

func addVertex*(cage: var ControlCage, pos: Vec3, uv = [0.5'f32, 0.5'f32],
                varying = default(Vec3)): int32 {.inline.} =
  result = int32(cage.vertices.len)
  cage.vertices.add pos
  cage.uv.add uv
  cage.varying.add varying

proc addQuad*(cage: var ControlCage, a, b, c, d: int32) {.inline.} =
  cage.faces.add @[a, b, c, d]

proc addFace*(cage: var ControlCage, verts: openArray[int32]) =
  if verts.len < 3: raise newException(ValueError, "Face requires at least 3 vertices")
  cage.faces.add @verts

proc setCrease*(cage: var ControlCage, a, b: int32, sharpness: float32) {.inline.} =
  if sharpness > 0'f32:
    cage.creases[edgeKey(a, b)] = sharpness

proc addDelta*(au: var ActionUnit, index: int32, offset: Vec3,
               varyingDelta = default(Vec3)) {.inline.} =
  if offset != default(Vec3) or varyingDelta != default(Vec3):
    au.deltas.add VertexDelta(index: index, offset: offset, varyingDelta: varyingDelta)

proc applyActionUnit*(cage: var ControlCage, au: ActionUnit, weight: float32) =
  if abs(weight) < 1e-6'f32: return
  for d in au.deltas:
    if d.index >= 0 and d.index.int < cage.vertices.len:
      cage.vertices[d.index] = cage.vertices[d.index] + d.offset * weight
      if cage.varying.len == cage.vertices.len:
        let v = cage.varying[d.index] + d.varyingDelta * weight
        cage.varying[d.index] = [clamp(v[0], 0'f32, 1'f32),
                                 clamp(v[1], 0'f32, 1'f32),
                                 clamp(v[2], 0'f32, 1'f32)]

func mirrorCageX*(half: ControlCage, weldEps = 1e-4'f32, asymmetry = 0'f32,
                  mirrored:ptr seq[int32]=nil, mirrorVaryingX = true): ControlCage =
  ## Mirror a right-half (`x >= 0`) control cage across X=0, welding midline vertices,
  ## preserving semi-sharp creases, reversing mirrored face winding for outward normals,
  ## and negating `varying.x` on mirrored vertices by default so rest-space stripes and
  ## symmetric textures stay aligned across the midline.
  let n = half.vertices.len
  let hasUv = half.uv.len == n
  let hasVar = half.varying.len == n
  result.vertices = half.vertices
  if hasUv: result.uv = half.uv
  if hasVar: result.varying = half.varying
  var mirrorMap = newSeq[int32](n)
  for i in 0..<n:
    let p = half.vertices[i]
    if abs(p[0]) <= weldEps:
      result.vertices[i][0] = 0'f32
      mirrorMap[i] = int32(i)
    else:
      let idx = int32(result.vertices.len)
      mirrorMap[i] = idx
      let asymY = asymmetry * 0.0005'f32 * sin(p[1] * 24'f32 + p[2] * 17'f32)
      result.vertices.add [-p[0], p[1] + asymY, p[2]]
      if hasUv: result.uv.add [1'f32 - half.uv[i][0], half.uv[i][1]]
      if hasVar:
        let v = half.varying[i]
        result.varying.add (if mirrorVaryingX: [-v[0], v[1], v[2]] else: v)

  for f in half.faces:
    result.faces.add f
    var mf = newSeq[int32](f.len)
    for k in 0..<f.len:
      mf[k] = mirrorMap[f[f.len - 1 - k]]
    result.faces.add mf

  for k, s in half.creases:
    result.creases[k] = s
    let mk = edgeKey(mirrorMap[k.a], mirrorMap[k.b])
    if mk != k:
      result.creases[mk] = s
  if mirrored!=nil:mirrored[]=move(mirrorMap)

# ---------------------------------------------------------------------------
# Exact Catmull-Clark Subdivision with Semi-Sharp Creases
# ---------------------------------------------------------------------------
type
  EdgeInfo = object
    idx: int32
    f0, f1: int32
    count: int32
    sharp: float32
  Refinement = ref object
    faces:seq[seq[int32]]
    edgeList:seq[EdgeKey]
    edgeInfo:seq[EdgeInfo]
    vertFaces,vertEdges:seq[seq[int32]]
  SubdivisionPlan* = ref object
    passes:seq[Refinement]
    source,surface:ControlCage

proc refine(cage:ControlCage,pass:Refinement,replay:static bool):ControlCage =
  # Specialize the existing rules. Replay only evaluates positions and
  # preserves the original summation order, including semi-sharp creases.
  when replay:
    template polygons:untyped=pass.faces
  else:
    template polygons:untyped=cage.faces
  let nv = cage.vertices.len
  let nf = polygons.len
  if nv < 3 or nf == 0:
    raise newException(ValueError, "Empty control cage")
  let hasUv = not replay and cage.uv.len == nv
  let hasVar = not replay and cage.varying.len == nv

  # 1. Face points (centroid of each face)
  var facePts = newSeq[Vec3](nf)
  var faceUv = newSeq[array[2, float32]](if hasUv: nf else: 0)
  var faceVar = newSeq[Vec3](if hasVar: nf else: 0)
  for fi, f in polygons:
    let inv = 1'f32 / float32(f.len)
    var pAcc, vAcc: Vec3
    var uvAcc: array[2, float32]
    for vi in f:
      pAcc = pAcc + cage.vertices[vi]
      if hasUv:
        uvAcc[0] += cage.uv[vi][0]
        uvAcc[1] += cage.uv[vi][1]
      if hasVar:
        vAcc = vAcc + cage.varying[vi]
    facePts[fi] = pAcc * inv
    if hasUv: faceUv[fi] = [uvAcc[0] * inv, uvAcc[1] * inv]
    if hasVar: faceVar[fi] = vAcc * inv

  # 2. Edge adjacency & incident face lists
  when replay:
    template edgeList:untyped=pass.edgeList
    template vertFaces:untyped=pass.vertFaces
    template vertEdges:untyped=pass.vertEdges
    template lookup(ei,ek:untyped):untyped=pass.edgeInfo[ei]
  else:
    var edges = initTable[EdgeKey, EdgeInfo](nf * 3)
    var edgeList: seq[EdgeKey]
    var vertFaces = newSeq[seq[int32]](nv)
    var vertEdges = newSeq[seq[int32]](nv)

    for fi, f in polygons:
      let m = f.len
      for k in 0..<m:
        let a = f[k]
        let b = f[(k + 1) mod m]
        vertFaces[a].add int32(fi)
        let ek = edgeKey(a, b)
        if ek notin edges:
          let eIdx = int32(edgeList.len)
          edgeList.add ek
          let sh = cage.creases.getOrDefault(ek, 0'f32)
          edges[ek] = EdgeInfo(idx: eIdx, f0: int32(fi), f1: -1, count: 1, sharp: sh)
          vertEdges[a].add eIdx
          vertEdges[b].add eIdx
        else:
          var info = edges[ek]
          if info.count == 1: info.f1 = int32(fi)
          inc info.count
          edges[ek] = info

    template lookup(ei,ek:untyped):untyped=edges[ek]

  let ne = edgeList.len
  # Vertex layout in subdivided cage: [0..nv-1] updated verts, [nv..nv+nf-1] face pts, [nv+nf..nv+nf+ne-1] edge pts
  result.vertices = newSeq[Vec3](nv + nf + ne)
  if hasUv: result.uv = newSeq[array[2, float32]](nv + nf + ne)
  if hasVar: result.varying = newSeq[Vec3](nv + nf + ne)

  for fi in 0..<nf:
    result.vertices[nv + fi] = facePts[fi]
    if hasUv: result.uv[nv + fi] = faceUv[fi]
    if hasVar: result.varying[nv + fi] = faceVar[fi]

  # 3. Edge points (smooth interior, boundary, or semi-sharp crease)
  for ei, ek in edgeList:
    let info = lookup(ei,ek)
    let a = ek.a; let b = ek.b
    let sharpP = (cage.vertices[a] + cage.vertices[b]) * 0.5'f32
    let sharpUv = if hasUv: [(cage.uv[a][0] + cage.uv[b][0]) * 0.5'f32,
                             (cage.uv[a][1] + cage.uv[b][1]) * 0.5'f32] else: [0'f32, 0'f32]
    let sharpVar = if hasVar: (cage.varying[a] + cage.varying[b]) * 0.5'f32 else: default(Vec3)

    let outIdx = nv + nf + ei
    if info.count != 2 or info.sharp >= 1'f32:
      result.vertices[outIdx] = sharpP
      if hasUv: result.uv[outIdx] = sharpUv
      if hasVar: result.varying[outIdx] = sharpVar
    else:
      let smoothP = (cage.vertices[a] + cage.vertices[b] + facePts[info.f0] + facePts[info.f1]) * 0.25'f32
      let s = clamp(info.sharp, 0'f32, 1'f32)
      result.vertices[outIdx] = smoothP + (sharpP - smoothP) * s
      if hasUv:
        let sUv = [(cage.uv[a][0] + cage.uv[b][0] + faceUv[info.f0][0] + faceUv[info.f1][0]) * 0.25'f32,
                   (cage.uv[a][1] + cage.uv[b][1] + faceUv[info.f0][1] + faceUv[info.f1][1]) * 0.25'f32]
        result.uv[outIdx] = [sUv[0] + (sharpUv[0] - sUv[0]) * s, sUv[1] + (sharpUv[1] - sUv[1]) * s]
      if hasVar:
        let sVar = (cage.varying[a] + cage.varying[b] + faceVar[info.f0] + faceVar[info.f1]) * 0.25'f32
        result.varying[outIdx] = sVar + (sharpVar - sVar) * s

    # Propagate decremented crease sharpness to the two child half-edges.
    if not replay and info.sharp > 1'f32:
      let childSharp = info.sharp - 1'f32
      result.creases[edgeKey(a, int32(outIdx))] = childSharp
      result.creases[edgeKey(b, int32(outIdx))] = childSharp

  # 4. Updated original vertex points
  for vi in 0..<nv:
    let p = cage.vertices[vi]
    let incidentE = vertEdges[vi]
    let incidentF = vertFaces[vi]
    var boundaryNeighbors: seq[int32]
    var creaseNeighbors: seq[int32]
    var creaseSum = 0'f32
    for ei in incidentE:
      let ek = edgeList[ei]
      let info = lookup(ei,ek)
      let other = if ek.a == int32(vi): ek.b else: ek.a
      if info.count != 2:
        boundaryNeighbors.add other
      elif info.sharp > 0'f32:
        creaseNeighbors.add other
        creaseSum += info.sharp

    # Boundary vertices obey smooth boundary curve rule (or corner pin).
    if boundaryNeighbors.len >= 2:
      if boundaryNeighbors.len == 2:
        let a = boundaryNeighbors[0]; let b = boundaryNeighbors[1]
        result.vertices[vi] = (cage.vertices[a] + p * 6'f32 + cage.vertices[b]) * (1'f32 / 8'f32)
        if hasUv:
          result.uv[vi] = [(cage.uv[a][0] + cage.uv[vi][0] * 6'f32 + cage.uv[b][0]) * 0.125'f32,
                           (cage.uv[a][1] + cage.uv[vi][1] * 6'f32 + cage.uv[b][1]) * 0.125'f32]
        if hasVar:
          result.varying[vi] = (cage.varying[a] + cage.varying[vi] * 6'f32 + cage.varying[b]) * 0.125'f32
      else:
        result.vertices[vi] = p
        if hasUv: result.uv[vi] = cage.uv[vi]
        if hasVar: result.varying[vi] = cage.varying[vi]
      continue

    if incidentF.len == 0 or incidentE.len < 2:
      result.vertices[vi] = p
      if hasUv: result.uv[vi] = cage.uv[vi]
      if hasVar: result.varying[vi] = cage.varying[vi]
      continue

    # Smooth Catmull-Clark interior rule
    let nF = float32(incidentF.len)
    let nE = float32(incidentE.len)
    var avgF, avgR, avgVarF, avgVarR: Vec3
    var avgUvF, avgUvR: array[2, float32]
    for fi in incidentF:
      avgF = avgF + facePts[fi]
      if hasUv:
        avgUvF[0] += faceUv[fi][0]; avgUvF[1] += faceUv[fi][1]
      if hasVar: avgVarF = avgVarF + faceVar[fi]
    avgF = avgF * (1'f32 / nF)
    if hasUv: avgUvF = [avgUvF[0] / nF, avgUvF[1] / nF]
    if hasVar: avgVarF = avgVarF * (1'f32 / nF)

    for ei in incidentE:
      let ek = edgeList[ei]
      let mid = (cage.vertices[ek.a] + cage.vertices[ek.b]) * 0.5'f32
      avgR = avgR + mid
      if hasUv:
        avgUvR[0] += (cage.uv[ek.a][0] + cage.uv[ek.b][0]) * 0.5'f32
        avgUvR[1] += (cage.uv[ek.a][1] + cage.uv[ek.b][1]) * 0.5'f32
      if hasVar:
        avgVarR = avgVarR + (cage.varying[ek.a] + cage.varying[ek.b]) * 0.5'f32
    avgR = avgR * (1'f32 / nE)
    if hasUv: avgUvR = [avgUvR[0] / nE, avgUvR[1] / nE]
    if hasVar: avgVarR = avgVarR * (1'f32 / nE)

    let smoothV = (avgF + avgR * 2'f32 + p * (nE - 3'f32)) * (1'f32 / nE)
    if creaseNeighbors.len == 2:
      let a = creaseNeighbors[0]; let b = creaseNeighbors[1]
      let creaseV = (cage.vertices[a] + p * 6'f32 + cage.vertices[b]) * 0.125'f32
      let w = clamp(creaseSum * 0.5'f32, 0'f32, 1'f32)
      result.vertices[vi] = smoothV + (creaseV - smoothV) * w
    elif creaseNeighbors.len >= 3:
      let w = clamp(creaseSum / float32(creaseNeighbors.len), 0'f32, 1'f32)
      result.vertices[vi] = smoothV + (p - smoothV) * w
    else:
      result.vertices[vi] = smoothV

    if hasUv:
      result.uv[vi] = [(avgUvF[0] + avgUvR[0] * 2'f32 + cage.uv[vi][0] * (nE - 3'f32)) / nE,
                       (avgUvF[1] + avgUvR[1] * 2'f32 + cage.uv[vi][1] * (nE - 3'f32)) / nE]
    if hasVar:
      result.varying[vi] = (avgVarF + avgVarR * 2'f32 + cage.varying[vi] * (nE - 3'f32)) * (1'f32 / nE)

  when not replay:
    # 5. Subdivided quad faces (preserving exact winding)
    result.faces = newSeqOfCap[seq[int32]](nf * 4)
    for fi, f in polygons:
      let m = f.len
      let fPt = int32(nv + fi)
      for k in 0..<m:
        let prevV = f[(k + m - 1) mod m]
        let currV = f[k]
        let nextV = f[(k + 1) mod m]
        let ePrev = int32(nv + nf) + edges[edgeKey(prevV, currV)].idx
        let eNext = int32(nv + nf) + edges[edgeKey(currV, nextV)].idx
        result.faces.add @[currV, eNext, fPt, ePrev]

    if pass!=nil:
      pass.faces=cage.faces
      pass.edgeInfo=newSeqOfCap[EdgeInfo](ne)
      for ek in edgeList:pass.edgeInfo.add edges[ek]
      pass.edgeList=move(edgeList)
      pass.vertFaces=move(vertFaces)
      pass.vertEdges=move(vertEdges)

proc subdivideOnce*(cage:ControlCage):ControlCage =
  refine(cage,nil,false)

proc bindSubdivision*(cage:ControlCage,levels:int):SubdivisionPlan =
  ## Capture fixed topology, rest channels and ordered adjacency once.
  if levels notin 0..4:raise newException(ValueError,"Subdivision levels must be in 0..4")
  result=SubdivisionPlan(source:cage,surface:cage)
  for i in 0..<levels:
    let pass=Refinement()
    result.surface=refine(result.surface,pass,false)
    result.passes.add pass

func matchesSubdivision*(plan:SubdivisionPlan,cage:ControlCage):bool =
  ## Animated rest attributes or sharpness require the ordinary path.
  plan!=nil and plan.source.vertices.len==cage.vertices.len and plan.source.faces==cage.faces and
    plan.source.creases==cage.creases and plan.source.varying==cage.varying and plan.source.uv==cage.uv

proc refinePositions*(plan:SubdivisionPlan,vertices:seq[Vec3]):seq[Vec3] =
  ## Supply positions in the bound vertex order. Each sample owns its result.
  if plan==nil or vertices.len!=plan.source.vertices.len:
    raise newException(ValueError,"Expected the bound control vertices")
  var posed=ControlCage(vertices:vertices)
  for pass in plan.passes:posed=refine(posed,pass,true)
  result=move(posed.vertices)

proc subdivide*(cage: ControlCage, levels: int): ControlCage =
  if levels notin 0..4:
    raise newException(ValueError, "Subdivision levels must be in 0..4")
  result = cage
  for _ in 0..<levels:
    result = subdivideOnce(result)

proc tessellate(sub:ControlCage,positions:seq[Vec3]):Mesh =
  ## Triangulate an already refined cage and accumulate smooth normals.
  let nv = positions.len
  let hasUv = sub.uv.len == nv
  let hasVar = sub.varying.len == nv
  result = Mesh(
    vertices: newSeq[Point[Local]](nv),
    normals: newSeq[Normal[Local]](nv),
    uv: newSeq[array[2, float32]](nv),
  )
  if hasVar: result.varying = sub.varying
  for i in 0..<nv:
    result.vertices[i] = Point[Local](positions[i])
    result.uv[i] = if hasUv: sub.uv[i] else: [0.5'f32, 0.5'f32]

  var normAcc = newSeq[Vec3](nv)
  result.triangles = newSeqOfCap[array[3, int32]](sub.faces.len * 2)
  template addTri(i0, i1, i2: int32) =
    let a = positions[i0]
    let b = positions[i1]
    let c = positions[i2]
    let n = cross(b - a, c - a)
    if dot(n, n) > 1e-18'f32:
      result.triangles.add [i0, i1, i2]
      normAcc[i0] = normAcc[i0] + n
      normAcc[i1] = normAcc[i1] + n
      normAcc[i2] = normAcc[i2] + n

  for f in sub.faces:
    if f.len == 3:
      addTri(f[0], f[1], f[2])
    elif f.len == 4:
      let d02 = dot(positions[f[2]] - positions[f[0]], positions[f[2]] - positions[f[0]])
      let d13 = dot(positions[f[3]] - positions[f[1]], positions[f[3]] - positions[f[1]])
      if d02 <= d13:
        addTri(f[0], f[1], f[2])
        addTri(f[0], f[2], f[3])
      else:
        addTri(f[1], f[2], f[3])
        addTri(f[1], f[3], f[0])
    else:
      for k in 1 ..< f.len - 1:
        addTri(f[0], f[k], f[k + 1])

  for i in 0..<nv:
    let l = length(normAcc[i])
    result.normals[i] = Normal[Local](if l > 1e-12'f32: normAcc[i] * (1'f32 / l) else: vec3(0, 1, 0))
  result.validate()

proc tessellate(sub:ControlCage):Mesh =
  tessellate(sub,sub.vertices)

proc posedMesh*(plan:SubdivisionPlan,positions:seq[Vec3]):Mesh =
  ## Tissue may change refined positions before current diagonals and normals are evaluated.
  if plan==nil or positions.len!=plan.surface.vertices.len:
    raise newException(ValueError,"Expected the refined positions")
  tessellate(plan.surface,positions)

proc toMesh*(cage:ControlCage,levels=2):Mesh =
  ## Apply `levels` Catmull-Clark passes and return a validated mesh with
  ## smooth normals, preserving `uv` and `varying`.
  # An already refined cage can be borrowed, including its nested face lists.
  if levels==0:return tessellate(cage)
  tessellate(cage.subdivide(levels))

type
  SurfaceSculptor* = proc(pos, normal: Vec3, uv: array[2, float32], varying: var Vec3): Vec3 {.closure.}

proc recomputeNormals*(mesh: Mesh) =
  ## Recompute smooth area-weighted vertex normals after multi-resolution displacement.
  let nv = mesh.vertices.len
  var acc = newSeq[Vec3](nv)
  for tri in mesh.triangles:
    let a = mesh.vertices[tri[0]].rawVec3
    let b = mesh.vertices[tri[1]].rawVec3
    let c = mesh.vertices[tri[2]].rawVec3
    let n = cross(b - a, c - a)
    if dot(n, n) > 1e-18'f32:
      acc[tri[0]] = acc[tri[0]] + n
      acc[tri[1]] = acc[tri[1]] + n
      acc[tri[2]] = acc[tri[2]] + n
  for i in 0..<nv:
    let l = length(acc[i])
    mesh.normals[i] = Normal[Local](if l > 1e-12'f32: acc[i] * (1'f32 / l) else: vec3(0, 1, 0))

proc displaceMesh*(mesh: Mesh, sculpt: SurfaceSculptor) =
  ## Multi-resolution anatomical sculpting pass: displace high-res subdivided vertices
  ## and refine per-vertex `varying` attributes, then recompute smooth manifold normals.
  let nv = mesh.vertices.len
  if mesh.varying.len != nv:
    mesh.varying = newSeq[Vec3](nv)
  var newPos = newSeq[Point[Local]](nv)
  for i in 0..<nv:
    let p = mesh.vertices[i].rawVec3
    let n = mesh.normals[i].rawVec3
    var v = mesh.varying[i]
    let delta = sculpt(p, n, mesh.uv[i], v)
    newPos[i] = Point[Local](p + delta)
    mesh.varying[i] = v
  mesh.vertices = move(newPos)
  recomputeNormals(mesh)
  mesh.validate()

# ---------------------------------------------------------------------------
# Compile-time checked `facs` Action Unit Macro
# ---------------------------------------------------------------------------
proc parseFacsHeader(header: NimNode): tuple[name: NimNode, exported: bool] {.compileTime.} =
  if header.kind == nnkIdent: return (header, false)
  if header.kind in {nnkCommand, nnkCall} and header.len == 2 and
     eqIdent(header[0], "pub") and header[1].kind == nnkIdent:
    return (header[1], true)
  error("Expected `facs Name:` or `facs pub Name:`", header)

proc staticFloatVal(n: NimNode): tuple[ok: bool, v: float64] {.compileTime.} =
  case n.kind
  of nnkFloatLit..nnkFloat64Lit: (true, n.floatVal)
  of nnkIntLit..nnkInt64Lit: (true, float64(n.intVal))
  of nnkPrefix:
    if n.len == 2 and eqIdent(n[0], "-"):
      let inner = staticFloatVal(n[1])
      if inner.ok: (true, -inner.v) else: (false, 0.0)
    else: (false, 0.0)
  else: (false, 0.0)

macro facs*(header: untyped, body: untyped): untyped =
  ## Compile a typed FACS facial Action Unit table with compile-time validated ranges.
  ## Example:
  ##   facs pub FaceExpr:
  ##     unit smile = 0.0..1.0
  ##     unit browLift = -1.0..1.0
  ##     unit blink = 0.0..1.0
  ## Generates `<Name>` object, `clamp(<Name>)`, and `validate(<Name>)`.
  let (typeName, isExported) = parseFacsHeader(header)
  var recList = newNimNode(nnkRecList)
  var seen = initHashSet[string]()
  var clampStmts = newStmtList()
  var valStmts = newStmtList()
  let cParam = genSym(nskParam, "expr")
  let vParam = genSym(nskParam, "expr")
  let resSym = ident("result")

  for stmt in body:
    if stmt.kind notin {nnkCall, nnkCommand} or stmt.len != 2 or
       stmt[0].kind != nnkIdent or stmt[0].strVal != "unit" or
       stmt[1].kind != nnkExprEqExpr or stmt[1][0].kind != nnkIdent:
      error("Expected `unit name = min..max` inside `facs`", stmt)
    let uName = stmt[1][0]
    let rng = stmt[1][1]
    if seen.containsOrIncl(uName.strVal):
      error("Duplicate FACS Action Unit `" & uName.strVal & "`", uName)
    if rng.kind != nnkInfix or not eqIdent(rng[0], "..") or rng.len != 3:
      error("Expected `min..max` range for Action Unit `" & uName.strVal & "`", rng)
    let a = staticFloatVal(rng[1]); let b = staticFloatVal(rng[2])
    if a.ok and b.ok and a.v > b.v:
      error("Inverted range for FACS unit `" & uName.strVal & "`", rng)
    let fieldName = if isExported: nnkPostfix.newTree(ident("*"), uName) else: uName
    recList.add newIdentDefs(fieldName, bindSym"float32")
    let lo = rng[1]; let hi = rng[2]
    let uLit = newLit(uName.strVal)
    clampStmts.add quote do:
      `resSym`.`uName` = clamp(`cParam`.`uName`, float32(`lo`), float32(`hi`))
    valStmts.add quote do:
      if not isFinite(`vParam`.`uName`) or `vParam`.`uName` < float32(`lo`) or `vParam`.`uName` > float32(`hi`):
        raise newException(ValueError, "FACS unit `" & `uLit` & "` out of range")

  if seen.len == 0: error("`facs` requires at least one unit", body)
  let expType = if isExported: nnkPostfix.newTree(ident("*"), typeName) else: typeName
  let expClamp = if isExported: nnkPostfix.newTree(ident("*"), ident("clampUnits")) else: ident("clampUnits")
  let expValid = if isExported: nnkPostfix.newTree(ident("*"), ident("validateUnits")) else: ident("validateUnits")
  let typeSec = nnkTypeSection.newTree(
    nnkTypeDef.newTree(expType, newEmptyNode(), nnkObjectTy.newTree(newEmptyNode(), newEmptyNode(), recList))
  )
  result = quote do:
    `typeSec`
    func `expClamp`(`cParam`: `typeName`): `typeName` =
      `clampStmts`
    proc `expValid`(`vParam`: `typeName`) =
      `valStmts`
