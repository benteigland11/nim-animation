## Procedural Entropy & Contact-History Pass (Gate P5).
## Automatically analyzes any `Sculpture`'s world geometry to bake per-vertex:
##   varying[0] = edgeConvexity (0..1)  -> drives edge wear, chipped paint, polished corners
##   varying[1] = creviceDust   (0..1)  -> drives upward-facing dust & concavity settlement
##   varying[2] = contactGrime  (0..1)  -> drives contact proximity darkening/wear where props meet
## Zero hand-painted masks: moving a prop or beveling an edge updates wear/grime automatically.
import std/[math, tables]
import ./api

type
  EntropyPieceBounds = object
    bMin, bMax: Vec3

func computePieceEntropy*(scene: Sculpture, pieceIdx: int,
                          contactRadiusM = 0.05'f32): seq[Vec3] =
  let piece = scene.pieces[pieceIdx]
  let mesh = piece.mesh
  let nv = mesh.vertices.len
  result = newSeq[Vec3](nv)
  if nv == 0 or mesh.triangles.len == 0: return

  # Transform vertices and normals into world space once
  var wPos = newSeq[Vec3](nv)
  var wNrm = newSeq[Vec3](nv)
  let invRes = inverse(piece.toWorld)
  let cols = if invRes.issues.len == 0: invRes.value.cols else: identity[World, Local]().cols
  for i in 0..<nv:
    wPos[i] = apply(piece.toWorld, mesh.vertices[i]).rawVec3
    let nl = mesh.normals[i].rawVec3
    var nw: Vec3
    for k in 0..2: nw[k] = nl[0] * cols[k][0] + nl[1] * cols[k][1] + nl[2] * cols[k][2]
    let l = length(nw)
    wNrm[i] = if l > 1e-8'f32: nw * (1.0'f32 / l) else: vec3(0, 1, 0)

  # 1. Edge convexity & concavity from vertex-neighbor normal divergence
  var convAcc = newSeq[float32](nv)
  var concAcc = newSeq[float32](nv)
  var deg = newSeq[int32](nv)

  template accumPair(ia, ib: int32) =
    let dPos = wPos[ib] - wPos[ia]
    let dLen = length(dPos)
    if dLen > 1e-6'f32:
      let dir = dPos * (1.0'f32 / dLen)
      # If neighbor b lies behind a's tangent plane -> convex edge!
      let signedDrop = -dot(dir, wNrm[ia])
      let normalDiff = 1.0'f32 - clamp(dot(wNrm[ia], wNrm[ib]), -1.0'f32, 1.0'f32)
      let curv = max(abs(signedDrop), normalDiff * 0.7'f32)
      if signedDrop >= -0.02'f32:
        convAcc[ia] += curv
      else:
        concAcc[ia] += curv
      inc deg[ia]

  for tri in mesh.triangles:
    accumPair(tri[0], tri[1]); accumPair(tri[1], tri[0])
    accumPair(tri[1], tri[2]); accumPair(tri[2], tri[1])
    accumPair(tri[2], tri[0]); accumPair(tri[0], tri[2])

  # 1b. Detect hard/creased edges across co-located split vertices (e.g. blockMesh, drawers, bricks!)
  var posGroups = initTable[array[3, int32], seq[int32]]()
  for i in 0..<nv:
    let key = [int32(round(wPos[i][0] * 2000.0'f32)),
               int32(round(wPos[i][1] * 2000.0'f32)),
               int32(round(wPos[i][2] * 2000.0'f32))]
    posGroups.mgetOrPut(key, @[]).add int32(i)
  for _, grp in posGroups:
    if grp.len < 2: continue
    for aIdx in grp:
      var maxNormalDiv = 0.0'f32
      for bIdx in grp:
        if aIdx == bIdx: continue
        let divN = 1.0'f32 - clamp(dot(wNrm[aIdx], wNrm[bIdx]), -1.0'f32, 1.0'f32)
        if divN > maxNormalDiv: maxNormalDiv = divN
      if maxNormalDiv > 0.05'f32:
        convAcc[aIdx] += maxNormalDiv * float32(max(1'i32, deg[aIdx])) * 0.65'f32

  # 2. Neighboring piece world AABBs + sampled proxy points for contact grime/proximity
  var neighborBoxes: seq[EntropyPieceBounds]
  for j, other in scene.pieces:
    if j == pieceIdx or other.mesh.vertices.len == 0: continue
    if other.finish.glow != default(Vec3): continue # Ignore invisible/floating area lights
    var bMin = [1e30'f32, 1e30'f32, 1e30'f32]
    var bMax = [-1e30'f32, -1e30'f32, -1e30'f32]
    for v in other.mesh.vertices:
      let wp = apply(other.toWorld, v).rawVec3
      for k in 0..2:
        if wp[k] < bMin[k]: bMin[k] = wp[k]
        if wp[k] > bMax[k]: bMax[k] = wp[k]
    neighborBoxes.add EntropyPieceBounds(bMin: bMin, bMax: bMax)

  let invRad = 1.0'f32 / max(contactRadiusM, 1e-4'f32)
  for i in 0..<nv:
    let invDeg = if deg[i] > 0: 1.0'f32 / float32(deg[i]) else: 0.0'f32
    let edgeConvexity = clamp(convAcc[i] * invDeg * 2.2'f32, 0.0'f32, 1.0'f32)
    let concavity = clamp(concAcc[i] * invDeg * 2.5'f32, 0.0'f32, 1.0'f32)
    let upFacing = clamp(wNrm[i][1], 0.0'f32, 1.0'f32)

    # Contact proximity to nearest neighboring scene piece AABB
    var minDist = contactRadiusM
    let p = wPos[i]
    for nb in neighborBoxes:
      var d2 = 0.0'f32
      for k in 0..2:
        let cl = clamp(p[k], nb.bMin[k], nb.bMax[k])
        let df = p[k] - cl
        d2 += df * df
      let d = sqrt(d2)
      if d < minDist: minDist = d
    let contactGrime = clamp(1.0'f32 - minDist * invRad, 0.0'f32, 1.0'f32)
    # Dust settles on upward faces, amplified in concave crevices and near prop contacts
    let creviceDust = clamp(upFacing * (0.35'f32 + 0.65'f32 * max(concavity, contactGrime)), 0.0'f32, 1.0'f32)
    result[i] = [edgeConvexity, creviceDust, contactGrime]

proc bakeSceneEntropy*(scene: var Sculpture, contactRadiusM = 0.05'f32,
                       preserveExisting = true) =
  ## Non-destructively attach per-vertex `[edgeConvexity, creviceDust, contactGrime]` into
  ## `varying` on every non-emissive piece of `scene`. Preserves pieces that already carry
  ## authored per-vertex `varying` attributes (such as `handrig` knuckle tension & flush)
  ## when `preserveExisting = true`. Clones shared meshes before writing.
  for i in 0..<scene.pieces.len:
    if scene.pieces[i].finish.glow != default(Vec3): continue
    if scene.pieces[i].mesh.vertices.len == 0: continue
    if preserveExisting and scene.pieces[i].mesh.varying.len > 0: continue
    let ent = computePieceEntropy(scene, i, contactRadiusM)
    let src = scene.pieces[i].mesh
    var copyM = new(Mesh)
    copyM.vertices = src.vertices
    copyM.normals = src.normals
    copyM.uv = src.uv
    copyM.triangles = src.triangles
    copyM.curveVertices = src.curveVertices
    copyM.curveSegments = src.curveSegments
    copyM.curveMotion = src.curveMotion
    copyM.wrapU = src.wrapU
    copyM.wrapV = src.wrapV
    copyM.varying = ent
    scene.pieces[i].mesh = copyM
