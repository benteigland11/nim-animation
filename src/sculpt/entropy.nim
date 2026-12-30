## Procedural Entropy, Multi-Ring Mesh Curvature & Raytraced Multi-Scale Cavity/Contact AO (Gate P5 / Wave B2).
## Automatically analyzes any `Mesh` or `Sculpture`'s world geometry to bake per-vertex:
##   varying[0] = edgeConvexity (0..1) -> multi-ring smoothed convex edge/ridge mask (drives chipped paint, polished edges)
##   varying[1] = cavityAo      (0..1) -> short-range raytraced cavity AO + local concave crease mask (panel grooves, corners)
##   varying[2] = contactAo     (0..1) -> medium-range raytraced contact AO + flush-contact proximity (floor/table contact)
## Zero hand-painted masks, never saturates inside enclosed interiors/rooms/elevators.
import std/[math, tables]
when compileOption("threads"):
  import std/cpuinfo
import ./api, ./trace

type
  EntropyPieceBounds = object
    bMin, bMax: Vec3

  ContactTri = object
    a, b, c: Vec3
    nrm: Vec3
    bMin, bMax: Vec3
    pieceIdx: int32

  ContactNode = object
    bMin, bMax: Vec3
    left, right: int32
    isLeaf: bool

  ContactBvh = object
    tris: seq[ContactTri]
    nodes: seq[ContactNode]

  CurvatureResult = object
    convexity: seq[float32]
    concavity: seq[float32]
    tanInward: seq[Vec3]
    minEdgeLen: seq[float32]

const
  GoldenAngle = 2.399963229728653'f32 # PI * (3 - sqrt(5))

func hashVertAngle(pieceIdx, vertIdx: int): float32 {.inline.} =
  var h = uint32(pieceIdx) * 0x27d4eb2d'u32 xor uint32(vertIdx) * 0x165667b1'u32 xor 0x9e3779b9'u32
  h = (h xor (h shr 16)) * 0x7feb352d'u32
  h = (h xor (h shr 15)) * 0x846ca68b'u32
  h = h xor (h shr 16)
  (float32(h and 0x00FFFFFF'u32) * (1.0'f32 / 16777216.0'f32)) * Turn

func triBounds(a, b, c: Vec3): tuple[bMin, bMax: Vec3] {.inline.} =
  result.bMin = [min(a[0], min(b[0], c[0])),
                 min(a[1], min(b[1], c[1])),
                 min(a[2], min(b[2], c[2]))]
  result.bMax = [max(a[0], max(b[0], c[0])),
                 max(a[1], max(b[1], c[1])),
                 max(a[2], max(b[2], c[2]))]

func closestPointOnTriangle(p, a, b, c: Vec3): Vec3 {.inline.} =
  ## Exact closest point on triangle (a, b, c) to query point p (Ericson RTCD 5.1.5).
  let ab = b - a
  let ac = c - a
  let ap = p - a
  let d1 = dot(ab, ap)
  let d2 = dot(ac, ap)
  if d1 <= 0'f32 and d2 <= 0'f32: return a

  let bp = p - b
  let d3 = dot(ab, bp)
  let d4 = dot(ac, bp)
  if d3 >= 0'f32 and d4 <= d3: return b

  let vc = d1 * d4 - d3 * d2
  if vc <= 0'f32 and d1 >= 0'f32 and d3 <= 0'f32:
    let v = d1 / max(d1 - d3, 1e-12'f32)
    return a + ab * v

  let cp = p - c
  let d5 = dot(ab, cp)
  let d6 = dot(ac, cp)
  if d6 >= 0'f32 and d5 <= d6: return c

  let vb = d5 * d2 - d1 * d6
  if vb <= 0'f32 and d2 >= 0'f32 and d6 <= 0'f32:
    let w = d2 / max(d2 - d6, 1e-12'f32)
    return a + ac * w

  let va = d3 * d6 - d5 * d4
  if va <= 0'f32 and (d4 - d3) >= 0'f32 and (d5 - d6) >= 0'f32:
    let w = (d4 - d3) / max((d4 - d3) + (d5 - d6), 1e-12'f32)
    return b + (c - b) * w

  let denom = 1.0'f32 / max(va + vb + vc, 1e-12'f32)
  let v = vb * denom
  let w = vc * denom
  a + ab * v + ac * w

proc buildContactNode(bvh: var ContactBvh, lo, hi, depth: int): int32 =
  let nodeIdx = int32(bvh.nodes.len)
  var bMin = [1e30'f32, 1e30'f32, 1e30'f32]
  var bMax = [-1e30'f32, -1e30'f32, -1e30'f32]
  for i in lo..<hi:
    let t = bvh.tris[i]
    for k in 0..2:
      if t.bMin[k] < bMin[k]: bMin[k] = t.bMin[k]
      if t.bMax[k] > bMax[k]: bMax[k] = t.bMax[k]

  let count = hi - lo
  if count <= 8 or depth >= 28:
    bvh.nodes.add ContactNode(bMin: bMin, bMax: bMax, left: int32(lo), right: int32(count), isLeaf: true)
    return nodeIdx

  var axis = 0
  let ex = bMax[0] - bMin[0]
  let ey = bMax[1] - bMin[1]
  let ez = bMax[2] - bMin[2]
  if ey > ex and ey >= ez: axis = 1
  elif ez > ex and ez > ey: axis = 2
  let splitVal = 0.5'f32 * (bMin[axis] + bMax[axis])

  var mid = lo
  for i in lo..<hi:
    let c = 0.5'f32 * (bvh.tris[i].bMin[axis] + bvh.tris[i].bMax[axis])
    if c < splitVal:
      if i != mid: swap(bvh.tris[i], bvh.tris[mid])
      inc mid
  if mid == lo or mid == hi:
    mid = lo + (count shr 1)

  bvh.nodes.add ContactNode(bMin: bMin, bMax: bMax, left: -1, right: -1, isLeaf: false)
  let leftIdx = buildContactNode(bvh, lo, mid, depth + 1)
  let rightIdx = buildContactNode(bvh, mid, hi, depth + 1)
  bvh.nodes[nodeIdx].left = leftIdx
  bvh.nodes[nodeIdx].right = rightIdx
  nodeIdx

proc buildContactBvh(tris: sink seq[ContactTri]): ContactBvh =
  result.tris = tris
  if result.tris.len == 0: return
  result.nodes = newSeqOfCap[ContactNode](result.tris.len * 2)
  discard buildContactNode(result, 0, result.tris.len, 0)

func flushContactOcclusion(bvh: ptr ContactBvh, p, n: Vec3,
                           pieceIdx: int32, eps = 3e-3'f32): float32 {.inline.} =
  ## Exact flush-contact occlusion for vertices resting directly on or within `eps`
  ## of another piece's surface (handles zero-thickness floor planes and exact coplanar contact
  ## without ever falsely triggering inside enclosed rooms).
  if bvh == nil or bvh.nodes.len == 0: return 0'f32
  let eps2 = eps * eps
  var best = 0'f32
  var stack: array[64, int32]
  var sp = 0
  stack[0] = 0'i32
  sp = 1
  while sp > 0:
    dec sp
    let node = bvh.nodes[stack[sp]]
    if p[0] < node.bMin[0] - eps or p[0] > node.bMax[0] + eps or
       p[1] < node.bMin[1] - eps or p[1] > node.bMax[1] + eps or
       p[2] < node.bMin[2] - eps or p[2] > node.bMax[2] + eps:
      continue
    if node.isLeaf:
      let lo = int(node.left)
      let hi = lo + int(node.right)
      for i in lo..<hi:
        let tri = bvh.tris[i]
        if tri.pieceIdx == pieceIdx: continue
        if p[0] < tri.bMin[0] - eps or p[0] > tri.bMax[0] + eps or
           p[1] < tri.bMin[1] - eps or p[1] > tri.bMax[1] + eps or
           p[2] < tri.bMin[2] - eps or p[2] > tri.bMax[2] + eps:
          continue
        let q = closestPointOnTriangle(p, tri.a, tri.b, tri.c)
        let dVec = q - p
        let d2 = dot(dVec, dVec)
        if d2 < eps2:
          # Only count contacts in front of or coplanar with this vertex's tangent plane
          if dot(dVec, n) >= -eps * 0.5'f32:
            let prox = 1.0'f32 - sqrt(d2) / eps
            let align = abs(dot(n, tri.nrm))
            let occl = prox * (0.5'f32 + 0.5'f32 * align)
            if occl > best:
              best = occl
              if best >= 0.999'f32: return 1.0'f32
    else:
      if sp + 2 <= 64:
        stack[sp] = node.left
        stack[sp + 1] = node.right
        sp += 2
  best

func computeMeshCurvature(positions, normals: openArray[Vec3],
                          triangles: openArray[array[3, int32]],
                          smoothPasses = 2): CurvatureResult =
  let nv = positions.len
  result.convexity = newSeq[float32](nv)
  result.concavity = newSeq[float32](nv)
  result.tanInward = newSeq[Vec3](nv)
  result.minEdgeLen = newSeq[float32](nv)
  if nv == 0 or triangles.len == 0: return

  for i in 0..<nv:
    result.minEdgeLen[i] = 1e6'f32

  # Build flat CSR 1-ring adjacency and accumulate per-vertex signed curvature + inward direction.
  var deg = newSeq[int32](nv)
  for tri in triangles:
    inc deg[tri[0]], 2
    inc deg[tri[1]], 2
    inc deg[tri[2]], 2

  var offsets = newSeq[int32](nv + 1)
  for i in 0..<nv:
    offsets[i + 1] = offsets[i] + deg[i]
  var adj = newSeq[int32](offsets[nv])
  var cursor = offsets

  var convSum = newSeq[float32](nv)
  var convMax = newSeq[float32](nv)
  var concSum = newSeq[float32](nv)
  var concMax = newSeq[float32](nv)
  var inwardSum = newSeq[Vec3](nv)
  var edgeCnt = newSeq[int32](nv)

  template accumEdge(ia, ib: int32) =
    adj[cursor[ia]] = ib
    inc cursor[ia]
    let dPos = positions[ib] - positions[ia]
    let dLen = length(dPos)
    if dLen > 1e-6'f32:
      if dLen < result.minEdgeLen[ia]: result.minEdgeLen[ia] = dLen
      let dir = dPos * (1.0'f32 / dLen)
      inwardSum[ia] = inwardSum[ia] + dir
      inc edgeCnt[ia]
      let signedDrop = -dot(dir, normals[ia])
      let normalBend = dot(normals[ib] - normals[ia], dir)
      # On a circle of angular step t: signedDrop = sin(t/2), normalBend = 2*sin(t/2).
      # Positive = convex ridge/rim; negative = concave groove/crease.
      let signedCurv = 0.5'f32 * (signedDrop * 1.6'f32 + normalBend * 0.95'f32)
      if signedCurv > 0.005'f32:
        convSum[ia] += signedCurv
        if signedCurv > convMax[ia]: convMax[ia] = signedCurv
      elif signedCurv < -0.005'f32:
        let c = -signedCurv
        concSum[ia] += c
        if c > concMax[ia]: concMax[ia] = c

  for tri in triangles:
    accumEdge(tri[0], tri[1]); accumEdge(tri[1], tri[0])
    accumEdge(tri[1], tri[2]); accumEdge(tri[2], tri[1])
    accumEdge(tri[2], tri[0]); accumEdge(tri[0], tri[2])

  # Compute normalized inward face direction (and tangent-plane inward bias for ray origins)
  var inwardDir = newSeq[Vec3](nv)
  for i in 0..<nv:
    if result.minEdgeLen[i] > 1e5'f32: result.minEdgeLen[i] = 0.01'f32
    let invL = length(inwardSum[i])
    if invL > 1e-6'f32:
      inwardDir[i] = inwardSum[i] * (1.0'f32 / invL)
      let tanVec = inwardSum[i] - normals[i] * dot(inwardSum[i], normals[i])
      let tanL = length(tanVec)
      if tanL > 1e-5'f32:
        result.tanInward[i] = tanVec * (1.0'f32 / tanL)

  # Combine smooth 1-ring mean & peak curvature so ridges stay crisp while flat faces stay 0.
  for i in 0..<nv:
    let invDeg = if edgeCnt[i] > 0: 1.0'f32 / float32(edgeCnt[i]) else: 0.0'f32
    let meanConv = convSum[i] * invDeg
    let meanConc = concSum[i] * invDeg
    result.convexity[i] = clamp(0.55'f32 * meanConv * 1.85'f32 + 0.45'f32 * convMax[i] * 1.15'f32, 0.0'f32, 1.0'f32)
    result.concavity[i] = clamp(0.55'f32 * meanConc * 1.85'f32 + 0.45'f32 * concMax[i] * 1.15'f32, 0.0'f32, 1.0'f32)

  # Detect hard/creased edges across co-located split vertices (e.g. blockMesh, extrude, L-brackets).
  # Uses inward face direction to accurately distinguish CONVEX corners from CONCAVE inner creases!
  var posGroups = initTable[array[3, int32], seq[int32]]()
  for i in 0..<nv:
    let key = [int32(round(positions[i][0] * 2000.0'f32)),
               int32(round(positions[i][1] * 2000.0'f32)),
               int32(round(positions[i][2] * 2000.0'f32))]
    posGroups.mgetOrPut(key, @[]).add int32(i)

  for _, grp in posGroups:
    if grp.len < 2: continue
    for aIdx in grp:
      var maxConvDiv = 0.0'f32
      var maxConcDiv = 0.0'f32
      let nA = normals[aIdx]
      let inA = inwardDir[aIdx]
      for bIdx in grp:
        if aIdx == bIdx: continue
        let nB = normals[bIdx]
        let divN = 1.0'f32 - clamp(dot(nA, nB), -1.0'f32, 1.0'f32)
        if divN <= 0.05'f32: continue
        let inB = inwardDir[bIdx]
        # Convex fold: both adjacent faces recede behind each other's normal -> foldSign > 0.
        # Concave fold: both adjacent faces rise in front of each other's normal -> foldSign < 0.
        let foldSign = -0.5'f32 * (dot(inB, nA) + dot(inA, nB))
        if foldSign >= -0.02'f32:
          if divN > maxConvDiv: maxConvDiv = divN
        else:
          if divN > maxConcDiv: maxConcDiv = divN
      if maxConvDiv > 0.05'f32:
        let sharpConv = clamp(maxConvDiv * 0.92'f32, 0.0'f32, 1.0'f32)
        if sharpConv > result.convexity[aIdx]: result.convexity[aIdx] = sharpConv
      if maxConcDiv > 0.05'f32:
        let sharpConc = clamp(maxConcDiv * 0.92'f32, 0.0'f32, 1.0'f32)
        if sharpConc > result.concavity[aIdx]: result.concavity[aIdx] = sharpConc

  # Multi-ring smoothing passes (peak-preserving blend keeps ridges crisp and flat faces at 0).
  let passes = max(0, smoothPasses)
  if passes > 0:
    var nextConv = newSeq[float32](nv)
    var nextConc = newSeq[float32](nv)
    for _ in 0..<passes:
      for i in 0..<nv:
        let lo = offsets[i]
        let hi = offsets[i + 1]
        if hi <= lo:
          nextConv[i] = result.convexity[i]
          nextConc[i] = result.concavity[i]
          continue
        var sConv = 0.0'f32
        var sConc = 0.0'f32
        for k in lo..<hi:
          let nb = adj[k]
          sConv += result.convexity[nb]
          sConc += result.concavity[nb]
        let invCnt = 1.0'f32 / float32(hi - lo)
        nextConv[i] = clamp(0.65'f32 * result.convexity[i] + 0.35'f32 * (sConv * invCnt), 0.0'f32, 1.0'f32)
        nextConc[i] = clamp(0.65'f32 * result.concavity[i] + 0.35'f32 * (sConc * invCnt), 0.0'f32, 1.0'f32)
      swap(result.convexity, nextConv)
      swap(result.concavity, nextConc)

proc bakeMeshCurvature*(m: var Mesh, smoothPasses = 2) =
  ## Compute clean multi-ring smoothed vertex convexity (`[0..1]` in `varying[i][0]`,
  ## where sharp convex edges/ridges approach `1.0` and flat faces sit near `0.0`)
  ## AND local concave crease/cavity mask (`varying[i][1]`) on any triangle mesh
  ## (curved, revolved, subdivided, or box). Preserves `varying[i][2]` if already sized.
  if m == nil or m.vertices.len == 0 or m.triangles.len == 0: return
  let nv = m.vertices.len
  var pos = newSeq[Vec3](nv)
  var nrm = newSeq[Vec3](nv)
  for i in 0..<nv:
    pos[i] = m.vertices[i].rawVec3
    nrm[i] = m.normals[i].rawVec3
  let curv = computeMeshCurvature(pos, nrm, m.triangles, smoothPasses)
  if m.varying.len != nv:
    m.varying = newSeq[Vec3](nv)
  for i in 0..<nv:
    m.varying[i][0] = curv.convexity[i]
    m.varying[i][1] = curv.concavity[i]

func computePieceEntropy*(scene: Sculpture, pieceIdx: int,
                          contactRadiusM = 0.05'f32): seq[Vec3] =
  ## Fast non-raytraced per-piece curvature + neighbor-AABB proximity fallback.
  let piece = scene.pieces[pieceIdx]
  let mesh = piece.mesh
  let nv = mesh.vertices.len
  result = newSeq[Vec3](nv)
  if nv == 0 or mesh.triangles.len == 0: return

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

  let curv = computeMeshCurvature(wPos, wNrm, mesh.triangles, smoothPasses = 2)

  var neighborBoxes: seq[EntropyPieceBounds]
  for j, other in scene.pieces:
    if j == pieceIdx or other.mesh.vertices.len == 0: continue
    if other.finish.glow != default(Vec3) or other.finish.unseen: continue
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
    let edgeConvexity = curv.convexity[i]
    let concavity = curv.concavity[i]
    let upFacing = clamp(wNrm[i][1], 0.0'f32, 1.0'f32)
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
    let creviceDust = clamp(max(concavity, upFacing * (0.35'f32 + 0.65'f32 * max(concavity, contactGrime))), 0.0'f32, 1.0'f32)
    result[i] = [edgeConvexity, creviceDust, contactGrime]

type
  AoVertex = object
    pos: Vec3
    nrm: Vec3
    tanInward: Vec3
    minEdgeLen: float32
    convexity: float32
    concavity: float32
    pieceIdx: int32
    localVertIdx: int32

  AoJob = object
    world: ptr WorldMesh
    contactBvh: ptr ContactBvh
    verts: ptr UncheckedArray[AoVertex]
    outVarying: ptr UncheckedArray[Vec3]
    startIdx, endIdx: int
    aoSamples: int
    cavityRadiusM: float32
    contactRadiusM: float32

proc traceAoRange(job: ptr AoJob) {.thread, gcsafe.} =
  let samples = max(1, job.aoSamples)
  let halfPairs = samples shr 1
  let hasOdd = (samples and 1) != 0
  let invSamples = 1.0'f32 / float32(samples)
  let cavR = max(job.cavityRadiusM, 1e-4'f32)
  let conR = max(job.contactRadiusM, 1e-4'f32)
  let invCavR = 1.0'f32 / cavR
  let invConR = 1.0'f32 / conR
  let maxR = max(cavR, conR)
  const rayBias = 1e-3'f32
  const rayNear = 1e-4'f32
  const flushEps = 3e-3'f32

  for idx in job.startIdx ..< job.endIdx:
    let v = job.verts[idx]
    let n = v.nrm
    let up = if abs(n[1]) < 0.9'f32: vec3(0, 1, 0) else: vec3(1, 0, 0)
    let tAxis = safeUnit(cross(up, n), vec3(1, 0, 0))
    let bAxis = cross(n, tAxis)

    let tanBias = min(1e-3'f32, v.minEdgeLen * 0.15'f32)
    let origin = v.pos + n * rayBias + v.tanInward * tanBias
    let baseAngle = hashVertAngle(int(v.pieceIdx), int(v.localVertIdx))

    var cavityAcc = 0.0'f32
    var contactAcc = 0.0'f32

    template castSample(ux, vy: float32) =
      let z = sqrt(max(0.0'f32, 1.0'f32 - ux * ux - vy * vy))
      let dir = tAxis * ux + bAxis * vy + n * z
      let hit = trace(job.world, origin, dir, rayNear, maxR)
      if hit.piece >= 0:
        if hit.dist <= cavR:
          let u = hit.dist * invCavR
          cavityAcc += 1.0'f32 - u * u
        if hit.dist <= conR:
          let u = hit.dist * invConR
          contactAcc += 1.0'f32 - u * u

    # Antithetic paired Fibonacci cosine-hemisphere sampling eliminates azimuthal bias
    # (every 90-degree inner corner receives an exact 50% hemisphere split at any orientation).
    for k in 0..<halfPairs:
      let r = sqrt((float32(k) + 0.5'f32) / float32(max(1, halfPairs)))
      let phi = float32(k) * GoldenAngle + baseAngle
      let ux = r * cos(phi)
      let vy = r * sin(phi)
      castSample(ux, vy)
      castSample(-ux, -vy)

    if hasOdd:
      let r = sqrt(0.5'f32)
      let phi = float32(halfPairs) * GoldenAngle + baseAngle
      castSample(r * cos(phi), r * sin(phi))

    let rayCavity = clamp(cavityAcc * invSamples, 0.0'f32, 1.0'f32)
    let rayContact = clamp(contactAcc * invSamples, 0.0'f32, 1.0'f32)
    let flushOccl = flushContactOcclusion(job.contactBvh, v.pos, n, v.pieceIdx, flushEps)

    let cavityAo = clamp(max(max(rayCavity, flushOccl),
                             rayCavity + v.concavity * 0.35'f32 * (1.0'f32 - rayCavity)),
                         0.0'f32, 1.0'f32)
    let contactAo = clamp(max(rayContact, flushOccl), 0.0'f32, 1.0'f32)
    job.outVarying[idx] = [v.convexity, cavityAo, contactAo]

func cloneMeshWithVarying(src: Mesh, ent: sink seq[Vec3]): Mesh =
  result = new(Mesh)
  result.vertices = src.vertices
  result.normals = src.normals
  result.uv = src.uv
  result.triangles = src.triangles
  result.strain = src.strain
  result.metrics = src.metrics
  result.curveVertices = src.curveVertices
  result.curveSegments = src.curveSegments
  result.curveMotion = src.curveMotion
  result.wrapU = src.wrapU
  result.wrapV = src.wrapV
  result.varying = ent

func occludesAo(p: Piece): bool {.inline.} =
  p.mesh != nil and p.mesh.vertices.len > 0 and p.mesh.triangles.len > 0 and
    p.finish.glow == default(Vec3) and not p.finish.unseen and
    not (p.finish.transmission == 1.0'f32 and p.finish.shader == nil)

proc bakeSceneEntropy*(scene: var Sculpture,
                       contactRadiusM = 0.65'f32,
                       preserveExisting = true,
                       aoSamples = 20,
                       cavityRadiusM = 0.25'f32,
                       useRaytracedAo = true) =
  ## Non-destructively attach per-vertex `[edgeConvexity, cavityAo, contactAo]` into
  ## `varying` on every non-emissive triangle piece of `scene`. Preserves pieces that
  ## already carry authored per-vertex `varying` attributes (such as `handrig` knuckle
  ## tension & flush) when `preserveExisting = true`. Clones shared meshes before writing.
  ##
  ## When `useRaytracedAo = true` (default), builds an Embree BVH over visible non-emissive
  ## scene geometry and traces `aoSamples` stratified cosine-hemisphere occlusion rays per
  ## vertex at two scales (`cavityRadiusM` and `contactRadiusM`) plus exact flush-contact
  ## detection, cleanly distinguishing open faces inside enclosed rooms from true contacts.
  if not useRaytracedAo:
    for i in 0..<scene.pieces.len:
      if not occludesAo(scene.pieces[i]): continue
      if preserveExisting and scene.pieces[i].mesh.varying.len > 0: continue
      let ent = computePieceEntropy(scene, i, contactRadiusM)
      scene.pieces[i].mesh = cloneMeshWithVarying(scene.pieces[i].mesh, ent)
    return

  # 1. Build AO-only scene (excludes floating area lights, unseen helpers, curves) & contact BVH.
  var aoScene: Sculpture
  var targetPieces: seq[int]
  var totalVerts = 0
  var totalTris = 0
  for i, p in scene.pieces:
    if not occludesAo(p): continue
    aoScene.pieces.add p
    totalTris += p.mesh.triangles.len
    if not (preserveExisting and p.mesh.varying.len > 0):
      targetPieces.add i
      totalVerts += p.mesh.vertices.len

  if targetPieces.len == 0 or totalTris == 0: return

  # Transform all occluder geometry once into world space for ContactBvh + target vertex list.
  var contactTris = newSeqOfCap[ContactTri](totalTris)
  var aoVerts = newSeqOfCap[AoVertex](totalVerts)
  var pieceVertOffsets = newSeq[int](targetPieces.len)
  var targetLookup = initTable[int, int]()
  for slot, pIdx in targetPieces:
    targetLookup[pIdx] = slot

  for i, p in scene.pieces:
    if not occludesAo(p): continue
    let mesh = p.mesh
    let nv = mesh.vertices.len
    var wPos = newSeq[Vec3](nv)
    var wNrm = newSeq[Vec3](nv)
    let invRes = inverse(p.toWorld)
    let cols = if invRes.issues.len == 0: invRes.value.cols else: identity[World, Local]().cols
    for vIdx in 0..<nv:
      wPos[vIdx] = apply(p.toWorld, mesh.vertices[vIdx]).rawVec3
      let nl = mesh.normals[vIdx].rawVec3
      var nw: Vec3
      for k in 0..2: nw[k] = nl[0] * cols[k][0] + nl[1] * cols[k][1] + nl[2] * cols[k][2]
      let l = length(nw)
      wNrm[vIdx] = if l > 1e-8'f32: nw * (1.0'f32 / l) else: vec3(0, 1, 0)

    for tri in mesh.triangles:
      let a = wPos[tri[0]]
      let b = wPos[tri[1]]
      let c = wPos[tri[2]]
      let gn = safeUnit(cross(b - a, c - a), vec3(0, 1, 0))
      let (bMin, bMax) = triBounds(a, b, c)
      contactTris.add ContactTri(a: a, b: b, c: c, nrm: gn, bMin: bMin, bMax: bMax, pieceIdx: int32(i))

    if i in targetLookup:
      let slot = targetLookup[i]
      pieceVertOffsets[slot] = aoVerts.len
      let curv = computeMeshCurvature(wPos, wNrm, mesh.triangles, smoothPasses = 2)
      for vIdx in 0..<nv:
        aoVerts.add AoVertex(
          pos: wPos[vIdx],
          nrm: wNrm[vIdx],
          tanInward: curv.tanInward[vIdx],
          minEdgeLen: curv.minEdgeLen[vIdx],
          convexity: curv.convexity[vIdx],
          concavity: curv.concavity[vIdx],
          pieceIdx: int32(i),
          localVertIdx: int32(vIdx),
        )

  var contactBvh = buildContactBvh(contactTris)
  var world = trace.build(aoScene)
  defer: world.close()

  var outVarying = newSeq[Vec3](aoVerts.len)
  if aoVerts.len > 0:
    let samples = max(1, aoSamples)
    when compileOption("threads"):
      let workerCount =
        if aoVerts.len < 512: 1
        else: min(max(1, countProcessors()), min(12, aoVerts.len div 256))
      if workerCount <= 1:
        var job = AoJob(
          world: addr world,
          contactBvh: addr contactBvh,
          verts: cast[ptr UncheckedArray[AoVertex]](addr aoVerts[0]),
          outVarying: cast[ptr UncheckedArray[Vec3]](addr outVarying[0]),
          startIdx: 0,
          endIdx: aoVerts.len,
          aoSamples: samples,
          cavityRadiusM: cavityRadiusM,
          contactRadiusM: contactRadiusM,
        )
        traceAoRange(addr job)
      else:
        var jobs = newSeq[AoJob](workerCount)
        var pool = newSeq[Thread[ptr AoJob]](workerCount)
        let chunk = (aoVerts.len + workerCount - 1) div workerCount
        var active = 0
        try:
          for w in 0..<workerCount:
            let sIdx = w * chunk
            if sIdx >= aoVerts.len: break
            let eIdx = min(aoVerts.len, sIdx + chunk)
            jobs[w] = AoJob(
              world: addr world,
              contactBvh: addr contactBvh,
              verts: cast[ptr UncheckedArray[AoVertex]](addr aoVerts[0]),
              outVarying: cast[ptr UncheckedArray[Vec3]](addr outVarying[0]),
              startIdx: sIdx,
              endIdx: eIdx,
              aoSamples: samples,
              cavityRadiusM: cavityRadiusM,
              contactRadiusM: contactRadiusM,
            )
            createThread(pool[w], traceAoRange, addr jobs[w])
            inc active
        finally:
          for w in 0..<active: joinThread(pool[w])
    else:
      var job = AoJob(
        world: addr world,
        contactBvh: addr contactBvh,
        verts: cast[ptr UncheckedArray[AoVertex]](addr aoVerts[0]),
        outVarying: cast[ptr UncheckedArray[Vec3]](addr outVarying[0]),
        startIdx: 0,
        endIdx: aoVerts.len,
        aoSamples: samples,
        cavityRadiusM: cavityRadiusM,
        contactRadiusM: contactRadiusM,
      )
      traceAoRange(addr job)

  # Write baked varying channels back to cloned per-piece meshes.
  for slot, pIdx in targetPieces:
    let src = scene.pieces[pIdx].mesh
    let nv = src.vertices.len
    let baseOff = pieceVertOffsets[slot]
    var ent = newSeq[Vec3](nv)
    for k in 0..<nv:
      ent[k] = outVarying[baseOff + k]
    scene.pieces[pIdx].mesh = cloneMeshWithVarying(src, ent)
