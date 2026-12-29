## Flat-Array ORC-Friendly Binned-SAH BVH & Ray-Triangle Intersection (SPEC §13).
##
## Owns: src/mesh/bvh.nim
## Features:
## - Flat `seq[BvhNode]` and `seq[int32]` triangle index array (ZERO `ref` cycles).
## - Binned Surface Area Heuristic (SAH) construction with median fallback.
## - Exact Möller–Trumbore ray-triangle intersection in float64 with deterministic
##   tie-breaking (`triIndex` ascending on equal `t`), guaranteeing 100% agreement
##   with brute-force traversal.
## - Zero heap allocations during ray traversal (fixed stack).

import std/math
import ../../contracts/v1
import ./geometry

type
  BvhNode* = object
    minB*: Vec3
    maxB*: Vec3
    leftOrFirst*: int32 ## interior: left child node idx; leaf: start offset in triIndices
    rightChild*: int32  ## interior: right child node idx; leaf: -1
    triCount*: int32    ## 0 for interior, > 0 for leaf

  MeshBvh* = object
    nodes*: seq[BvhNode]
    triIndices*: seq[int32]
    leafMaxTris*: int32
    maxDepth*: int32

  MeshHit* = object
    hit*: bool
    triIndex*: int32
    t*: float64
    baryU*, baryV*: float64
    position*: Vec3
    geomNormal*: Vec3
    shadeNormal*: Vec3
    uv*: Vec2

const
  SahBins = 12
  BvhParallelEps = 1e-200'f64
  MtDetEps = 1e-12'f64
  HitTieEps = 1e-12'f64

type
  TriPrep = object
    minB: Vec3
    maxB: Vec3
    centroid: Vec3

  SahBin = object
    minB: Vec3
    maxB: Vec3
    count: int32

func emptyBounds(): tuple[minB, maxB: Vec3] {.inline.} =
  ([Inf.float32, Inf.float32, Inf.float32], [-Inf.float32, -Inf.float32, -Inf.float32])

func growBounds(mn, mx: var Vec3, p: Vec3) {.inline.} =
  for a in 0..2:
    if p[a] < mn[a]: mn[a] = p[a]
    if p[a] > mx[a]: mx[a] = p[a]

func growAabb(mn, mx: var Vec3, bMin, bMax: Vec3) {.inline.} =
  for a in 0..2:
    if bMin[a] < mn[a]: mn[a] = bMin[a]
    if bMax[a] > mx[a]: mx[a] = bMax[a]

func halfSurfaceArea(mn, mx: Vec3): float64 {.inline.} =
  let dx = max(0.0'f64, float64(mx[0]) - float64(mn[0]))
  let dy = max(0.0'f64, float64(mx[1]) - float64(mn[1]))
  let dz = max(0.0'f64, float64(mx[2]) - float64(mn[2]))
  dx * dy + dy * dz + dz * dx

proc buildBvh*(m: TriangleMesh, leafMaxTris: int32 = 4): MeshBvh =
  ## Build a flat-array binned-SAH BVH over `m`'s triangles.
  let triCount = m.indices.len div 3
  let maxLeaf = max(1'i32, leafMaxTris)
  result = MeshBvh(leafMaxTris: maxLeaf, maxDepth: 0)
  if triCount == 0:
    return

  var preps = newSeq[TriPrep](triCount)
  result.triIndices = newSeq[int32](triCount)
  for t in 0 ..< triCount:
    result.triIndices[t] = int32(t)
    let p0 = m.positions[m.indices[t * 3]]
    let p1 = m.positions[m.indices[t * 3 + 1]]
    let p2 = m.positions[m.indices[t * 3 + 2]]
    var mn = p0
    var mx = p0
    growBounds(mn, mx, p1)
    growBounds(mn, mx, p2)
    preps[t] = TriPrep(
      minB: mn,
      maxB: mx,
      centroid: [
        float32((float64(p0[0]) + float64(p1[0]) + float64(p2[0])) / 3.0'f64),
        float32((float64(p0[1]) + float64(p1[1]) + float64(p2[1])) / 3.0'f64),
        float32((float64(p0[2]) + float64(p1[2]) + float64(p2[2])) / 3.0'f64),
      ],
    )

  result.nodes = newSeqOfCap[BvhNode](triCount * 2)

  proc buildNode(
      bvh: var MeshBvh,
      preps: seq[TriPrep],
      first, count, depth: int32
  ): int32 =
    if depth > bvh.maxDepth:
      bvh.maxDepth = depth
    let nodeIdx = int32(bvh.nodes.len)
    bvh.nodes.add BvhNode()

    var (nMin, nMax) = emptyBounds()
    var (cMin, cMax) = emptyBounds()
    for i in first ..< (first + count):
      let tp = preps[bvh.triIndices[i]]
      growAabb(nMin, nMax, tp.minB, tp.maxB)
      growBounds(cMin, cMax, tp.centroid)

    if count <= bvh.leafMaxTris or depth >= 60'i32:
      bvh.nodes[nodeIdx] = BvhNode(
        minB: nMin, maxB: nMax,
        leftOrFirst: first, rightChild: -1, triCount: count,
      )
      return nodeIdx

    # Evaluate binned SAH across all 3 axes
    var bestAxis = -1
    var bestSplitBin = -1
    var bestCost = Inf
    let parentArea = halfSurfaceArea(nMin, nMax)
    let leafCost = float64(count)

    for axis in 0..2:
      let cExtent = float64(cMax[axis]) - float64(cMin[axis])
      if cExtent <= 1e-12'f64:
        continue
      var bins: array[SahBins, SahBin]
      for b in 0 ..< SahBins:
        let (bMn, bMx) = emptyBounds()
        bins[b] = SahBin(minB: bMn, maxB: bMx, count: 0)
      let scale = float64(SahBins) / cExtent
      for i in first ..< (first + count):
        let tp = preps[bvh.triIndices[i]]
        var bIdx = int((float64(tp.centroid[axis]) - float64(cMin[axis])) * scale)
        if bIdx < 0: bIdx = 0
        elif bIdx >= SahBins: bIdx = SahBins - 1
        inc bins[bIdx].count
        growAabb(bins[bIdx].minB, bins[bIdx].maxB, tp.minB, tp.maxB)

      var leftArea: array[SahBins - 1, float64]
      var leftCnt: array[SahBins - 1, int32]
      var (lMn, lMx) = emptyBounds()
      var lSum = 0'i32
      for b in 0 ..< (SahBins - 1):
        if bins[b].count > 0:
          growAabb(lMn, lMx, bins[b].minB, bins[b].maxB)
          lSum += bins[b].count
        leftCnt[b] = lSum
        leftArea[b] = if lSum > 0: halfSurfaceArea(lMn, lMx) else: 0.0'f64

      var (rMn, rMx) = emptyBounds()
      var rSum = 0'i32
      for b in countdown(SahBins - 1, 1):
        if bins[b].count > 0:
          growAabb(rMn, rMx, bins[b].minB, bins[b].maxB)
          rSum += bins[b].count
        let lC = leftCnt[b - 1]
        if lC > 0 and rSum > 0:
          let rArea = halfSurfaceArea(rMn, rMx)
          let cost = 0.5'f64 + (leftArea[b - 1] * float64(lC) + rArea * float64(rSum)) / max(parentArea, 1e-30'f64)
          if cost < bestCost:
            bestCost = cost
            bestAxis = axis
            bestSplitBin = b

    var mid = first + (count div 2)
    if bestAxis >= 0 and bestCost < leafCost:
      let cExtent = float64(cMax[bestAxis]) - float64(cMin[bestAxis])
      let scale = float64(SahBins) / cExtent
      var i = first
      var j = first + count - 1
      while i <= j:
        let tp = preps[bvh.triIndices[i]]
        var bIdx = int((float64(tp.centroid[bestAxis]) - float64(cMin[bestAxis])) * scale)
        if bIdx < 0: bIdx = 0
        elif bIdx >= SahBins: bIdx = SahBins - 1
        if bIdx < bestSplitBin:
          inc i
        else:
          swap(bvh.triIndices[i], bvh.triIndices[j])
          dec j
      mid = i
      if mid <= first or mid >= first + count:
        mid = first + (count div 2)
    else:
      # Midpoint fallback along longest centroid axis
      var axis = 0
      var maxExt = float64(cMax[0]) - float64(cMin[0])
      for a in 1..2:
        let e = float64(cMax[a]) - float64(cMin[a])
        if e > maxExt:
          maxExt = e
          axis = a
      if maxExt <= 1e-12'f64:
        # All centroids coincide -> split evenly
        mid = first + (count div 2)
      else:
        let splitVal = 0.5'f64 * (float64(cMin[axis]) + float64(cMax[axis]))
        var i = first
        var j = first + count - 1
        while i <= j:
          if float64(preps[bvh.triIndices[i]].centroid[axis]) < splitVal:
            inc i
          else:
            swap(bvh.triIndices[i], bvh.triIndices[j])
            dec j
        mid = i
        if mid <= first or mid >= first + count:
          mid = first + (count div 2)

    let leftIdx = buildNode(bvh, preps, first, mid - first, depth + 1)
    let rightIdx = buildNode(bvh, preps, mid, (first + count) - mid, depth + 1)
    bvh.nodes[nodeIdx] = BvhNode(
      minB: nMin, maxB: nMax,
      leftOrFirst: leftIdx, rightChild: rightIdx, triCount: 0,
    )
    nodeIdx

  discard buildNode(result, preps, 0'i32, int32(triCount), 0'i32)

# ---------------------------------------------------------------------------
# Möller–Trumbore Ray-Triangle & Slab AABB Intersectors (zero heap allocs)
# ---------------------------------------------------------------------------

func intersectAabbSlab(
    mn, mx: Vec3,
    ox, oy, oz: float64,
    invDx, invDy, invDz: float64,
    parX, parY, parZ: bool,
    tMin, tMax: float64
): tuple[hit: bool, tNear: float64] {.inline.} =
  var tEnter = tMin
  var tExit = tMax

  if parX:
    if ox < float64(mn[0]) or ox > float64(mx[0]): return (false, Inf)
  else:
    let t0 = (float64(mn[0]) - ox) * invDx
    let t1 = (float64(mx[0]) - ox) * invDx
    let tn = if t0 < t1: t0 else: t1
    let tf = if t0 < t1: t1 else: t0
    if tn > tEnter: tEnter = tn
    if tf < tExit: tExit = tf
    if tEnter > tExit: return (false, Inf)

  if parY:
    if oy < float64(mn[1]) or oy > float64(mx[1]): return (false, Inf)
  else:
    let t0 = (float64(mn[1]) - oy) * invDy
    let t1 = (float64(mx[1]) - oy) * invDy
    let tn = if t0 < t1: t0 else: t1
    let tf = if t0 < t1: t1 else: t0
    if tn > tEnter: tEnter = tn
    if tf < tExit: tExit = tf
    if tEnter > tExit: return (false, Inf)

  if parZ:
    if oz < float64(mn[2]) or oz > float64(mx[2]): return (false, Inf)
  else:
    let t0 = (float64(mn[2]) - oz) * invDz
    let t1 = (float64(mx[2]) - oz) * invDz
    let tn = if t0 < t1: t0 else: t1
    let tf = if t0 < t1: t1 else: t0
    if tn > tEnter: tEnter = tn
    if tf < tExit: tExit = tf
    if tEnter > tExit: return (false, Inf)

  (true, tEnter)

func intersectTriangleMT(
    m: TriangleMesh,
    triIdx: int32,
    ox, oy, oz, dx, dy, dz: float64,
    tMin, bestT: float64,
    bestTriIdx: int32,
    outT, outU, outV: var float64
): bool {.inline.} =
  let base = int(triIdx) * 3
  let p0 = m.positions[m.indices[base]]
  let p1 = m.positions[m.indices[base + 1]]
  let p2 = m.positions[m.indices[base + 2]]

  let e1x = float64(p1[0]) - float64(p0[0])
  let e1y = float64(p1[1]) - float64(p0[1])
  let e1z = float64(p1[2]) - float64(p0[2])
  let e2x = float64(p2[0]) - float64(p0[0])
  let e2y = float64(p2[1]) - float64(p0[1])
  let e2z = float64(p2[2]) - float64(p0[2])

  # pvec = cross(dir, e2)
  let px = dy * e2z - dz * e2y
  let py = dz * e2x - dx * e2z
  let pz = dx * e2y - dy * e2x
  let det = e1x * px + e1y * py + e1z * pz
  if abs(det) <= MtDetEps:
    return false

  let invDet = 1.0'f64 / det
  let tx = ox - float64(p0[0])
  let ty = oy - float64(p0[1])
  let tz = oz - float64(p0[2])

  let u = (tx * px + ty * py + tz * pz) * invDet
  if u < 0.0'f64 or u > 1.0'f64:
    return false

  # qvec = cross(tvec, e1)
  let qx = ty * e1z - tz * e1y
  let qy = tz * e1x - tx * e1z
  let qz = tx * e1y - ty * e1x
  let v = (dx * qx + dy * qy + dz * qz) * invDet
  if v < 0.0'f64 or (u + v) > 1.0'f64:
    return false

  let t = (e2x * qx + e2y * qy + e2z * qz) * invDet
  if t < tMin:
    return false
  if t > bestT + HitTieEps:
    return false
  if abs(t - bestT) <= HitTieEps and bestTriIdx >= 0 and triIdx >= bestTriIdx:
    return false

  outT = t
  outU = u
  outV = v
  true

func finalizeHit(
    m: TriangleMesh,
    triIdx: int32,
    t, u, v: float64,
    ox, oy, oz, dx, dy, dz: float64
): MeshHit =
  let base = int(triIdx) * 3
  let i0 = m.indices[base]
  let i1 = m.indices[base + 1]
  let i2 = m.indices[base + 2]
  let w = 1.0'f64 - u - v

  let p0 = m.positions[i0]; let p1 = m.positions[i1]; let p2 = m.positions[i2]
  let e1x = float64(p1[0]) - float64(p0[0]); let e1y = float64(p1[1]) - float64(p0[1]); let e1z = float64(p1[2]) - float64(p0[2])
  let e2x = float64(p2[0]) - float64(p0[0]); let e2y = float64(p2[1]) - float64(p0[1]); let e2z = float64(p2[2]) - float64(p0[2])
  let gx = e1y * e2z - e1z * e2y
  let gy = e1z * e2x - e1x * e2z
  let gz = e1x * e2y - e1y * e2x
  let gLen = sqrt(gx * gx + gy * gy + gz * gz)
  let geomN: Vec3 =
    if gLen > 1e-15'f64: [float32(gx / gLen), float32(gy / gLen), float32(gz / gLen)]
    else: [0'f32, 1'f32, 0'f32]

  var shadeN = geomN
  if m.normals.len == m.positions.len:
    let n0 = m.normals[i0]; let n1 = m.normals[i1]; let n2 = m.normals[i2]
    let sx = w * float64(n0[0]) + u * float64(n1[0]) + v * float64(n2[0])
    let sy = w * float64(n0[1]) + u * float64(n1[1]) + v * float64(n2[1])
    let sz = w * float64(n0[2]) + u * float64(n1[2]) + v * float64(n2[2])
    let sLen = sqrt(sx * sx + sy * sy + sz * sz)
    if sLen > 1e-15'f64:
      shadeN = [float32(sx / sLen), float32(sy / sLen), float32(sz / sLen)]

  var uv: Vec2 = [0.0'f32, 0.0'f32]
  if m.uvs.len == m.positions.len:
    let uv0 = m.uvs[i0]; let uv1 = m.uvs[i1]; let uv2 = m.uvs[i2]
    uv = [
      float32(w * float64(uv0[0]) + u * float64(uv1[0]) + v * float64(uv2[0])),
      float32(w * float64(uv0[1]) + u * float64(uv1[1]) + v * float64(uv2[1])),
    ]

  MeshHit(
    hit: true,
    triIndex: triIdx,
    t: t,
    baryU: u,
    baryV: v,
    position: [float32(ox + t * dx), float32(oy + t * dy), float32(oz + t * dz)],
    geomNormal: geomN,
    shadeNormal: shadeN,
    uv: uv,
  )

proc intersectBvh*(
    bvh: MeshBvh,
    m: TriangleMesh,
    orig, dir: Vec3,
    tMin: float64 = 1e-6'f64,
    tMax: float64 = 1e30'f64
): MeshHit =
  ## Trace a ray against `bvh` + `m` with zero heap allocations.
  if bvh.nodes.len == 0 or tMax < tMin:
    return MeshHit(hit: false, triIndex: -1)

  let ox = float64(orig[0]); let oy = float64(orig[1]); let oz = float64(orig[2])
  let dx = float64(dir[0]);  let dy = float64(dir[1]);  let dz = float64(dir[2])
  let parX = abs(dx) <= BvhParallelEps
  let parY = abs(dy) <= BvhParallelEps
  let parZ = abs(dz) <= BvhParallelEps
  let invDx = if parX: 0.0'f64 else: 1.0'f64 / dx
  let invDy = if parY: 0.0'f64 else: 1.0'f64 / dy
  let invDz = if parZ: 0.0'f64 else: 1.0'f64 / dz

  let rootTest = intersectAabbSlab(
    bvh.nodes[0].minB, bvh.nodes[0].maxB,
    ox, oy, oz, invDx, invDy, invDz, parX, parY, parZ,
    tMin, tMax,
  )
  if not rootTest.hit:
    return MeshHit(hit: false, triIndex: -1)

  var stack: array[64, int32]
  var sp = 0
  stack[0] = 0'i32
  inc sp

  var bestT = tMax
  var bestU = 0.0'f64
  var bestV = 0.0'f64
  var bestTri = -1'i32

  while sp > 0:
    dec sp
    let nodeIdx = stack[sp]
    let node = bvh.nodes[nodeIdx]
    if node.triCount > 0:
      let first = node.leftOrFirst
      for i in first ..< (first + node.triCount):
        let triIdx = bvh.triIndices[i]
        var t, u, v: float64
        if intersectTriangleMT(m, triIdx, ox, oy, oz, dx, dy, dz, tMin, bestT, bestTri, t, u, v):
          bestT = t
          bestU = u
          bestV = v
          bestTri = triIdx
    else:
      let leftIdx = node.leftOrFirst
      let rightIdx = node.rightChild
      let tPrune = bestT + HitTieEps
      let hL = intersectAabbSlab(
        bvh.nodes[leftIdx].minB, bvh.nodes[leftIdx].maxB,
        ox, oy, oz, invDx, invDy, invDz, parX, parY, parZ,
        tMin, tPrune,
      )
      let hR = intersectAabbSlab(
        bvh.nodes[rightIdx].minB, bvh.nodes[rightIdx].maxB,
        ox, oy, oz, invDx, invDy, invDz, parX, parY, parZ,
        tMin, tPrune,
      )
      if hL.hit and hR.hit:
        # Push farther child first so nearer child pops first
        if hL.tNear <= hR.tNear:
          stack[sp] = rightIdx; inc sp
          stack[sp] = leftIdx; inc sp
        else:
          stack[sp] = leftIdx; inc sp
          stack[sp] = rightIdx; inc sp
      elif hL.hit:
        stack[sp] = leftIdx; inc sp
      elif hR.hit:
        stack[sp] = rightIdx; inc sp

  if bestTri < 0:
    return MeshHit(hit: false, triIndex: -1)
  finalizeHit(m, bestTri, bestT, bestU, bestV, ox, oy, oz, dx, dy, dz)

proc intersectBruteForce*(
    m: TriangleMesh,
    orig, dir: Vec3,
    tMin: float64 = 1e-6'f64,
    tMax: float64 = 1e30'f64
): MeshHit =
  ## Linear brute-force oracle ray-triangle intersection (identical tie-breaking to BVH).
  let triCount = m.indices.len div 3
  if triCount == 0 or tMax < tMin:
    return MeshHit(hit: false, triIndex: -1)

  let ox = float64(orig[0]); let oy = float64(orig[1]); let oz = float64(orig[2])
  let dx = float64(dir[0]);  let dy = float64(dir[1]);  let dz = float64(dir[2])

  var bestT = tMax
  var bestU = 0.0'f64
  var bestV = 0.0'f64
  var bestTri = -1'i32

  for ti in 0'i32 ..< int32(triCount):
    var t, u, v: float64
    if intersectTriangleMT(m, ti, ox, oy, oz, dx, dy, dz, tMin, bestT, bestTri, t, u, v):
      bestT = t
      bestU = u
      bestV = v
      bestTri = ti

  if bestTri < 0:
    return MeshHit(hit: false, triIndex: -1)
  finalizeHit(m, bestTri, bestT, bestU, bestV, ox, oy, oz, dx, dy, dz)
