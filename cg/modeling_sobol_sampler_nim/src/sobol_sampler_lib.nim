## Owen-scrambled 8D Sobol quasi-Monte Carlo sampling, ReSTIR weighted reservoir
## resampling, and compact Light BVH for importance-weighted many-light transport.
##
## Coordinate frame (unit hypercube & 3D world bounds):
##   Origin: (0, 0, 0) in 3D Cartesian space (metres, right-handed, +Y up, +X right, -Z forward).
##   QMC samples occupy the half-open unit hypercube [0, 1)^D.
import std/[math, algorithm]

type
  Reservoir* = object
    sampleIdx*: int32
    weightSum*: float32
    sampleWeight*: float32
    targetPdf*: float32
    count*: uint32

  LightEntry* = object
    center*: array[3, float32]
    power*: float32
    emitterIdx*: int32

  LightBvhNode* = object
    boxMin*, boxMax*: array[3, float32]
    totalPower*: float32
    leftOrFirst*: int32
    rightOrCount*: int32
    isLeaf*: bool

  LightBvh* = object
    nodes*: seq[LightBvhNode]
    entries*: seq[LightEntry]

func reverseBits32*(x: uint32): uint32 {.inline, raises: [].} =
  var v = x
  v = ((v and 0x55555555'u32) shl 1) or ((v and 0xAAAAAAAA'u32) shr 1)
  v = ((v and 0x33333333'u32) shl 2) or ((v and 0xCCCCCCCC'u32) shr 2)
  v = ((v and 0x0F0F0F0F'u32) shl 4) or ((v and 0xF0F0F0F0'u32) shr 4)
  v = ((v and 0x00FF00FF'u32) shl 8) or ((v and 0xFF00FF00'u32) shr 8)
  (v shl 16) or (v shr 16)

func laineKarrasHash*(x, seed: uint32): uint32 {.inline, raises: [].} =
  ## Laine & Karras (2011) hash permutation for fast nested-uniform Owen scrambling.
  var v = x + seed
  v = v xor (v * 0x6c50b47c'u32)
  v = v xor (v * 0xb82f1e52'u32)
  v = v xor (v * 0xc7afe638'u32)
  v = v xor (v * 0x8d22f6e6'u32)
  v

func owenScramble32*(v, seed: uint32): uint32 {.inline, raises: [].} =
  reverseBits32(laineKarrasHash(reverseBits32(v), seed))

func pixelScrambleSeed*(px, py, dim, frameSeed: uint32): uint32 {.inline, raises: [].} =
  ## Blue-noise-friendly spatial-dimension hash seed for Owen scrambling.
  var h = px * 0x27d4eb2d'u32 xor py * 0x165667b1'u32 xor dim * 0x9e3779b9'u32 xor frameSeed
  h = (h xor (h shr 16)) * 0x7feb352d'u32
  h = (h xor (h shr 15)) * 0x846ca68b'u32
  h xor (h shr 16)

# Primitive polynomials & initial direction numbers for 8-dimensional Joe-Kuo Sobol sequence.
func buildSobolTable(): array[8, array[32, uint32]] =
  # Dim 0: Van der Corput base 2
  for b in 0..<32:
    result[0][b] = 1'u32 shl (31 - b)
  # Polynomials (deg, a-bits) and initial odd m_i values (Joe & Kuo 2008)
  const specs: array[7, tuple[deg: int, poly: uint32, init: array[5, uint32]]] = [
    (1, 0'u32, [1'u32, 0, 0, 0, 0]),
    (2, 1'u32, [1'u32, 3, 0, 0, 0]),
    (3, 1'u32, [1'u32, 3, 1, 0, 0]),
    (3, 2'u32, [1'u32, 1, 1, 0, 0]),
    (4, 1'u32, [1'u32, 1, 3, 3, 0]),
    (4, 4'u32, [1'u32, 3, 5, 13, 0]),
    (5, 2'u32, [1'u32, 1, 5, 5, 17]),
  ]
  for d in 0..<7:
    let deg = specs[d].deg
    let poly = specs[d].poly
    var m: array[32, uint32]
    for i in 0..<deg:
      m[i] = specs[d].init[i]
    for i in deg..<32:
      var val = m[i - deg] xor (m[i - deg] shl uint32(deg))
      for k in 1..<deg:
        if ((poly shr uint32(deg - 1 - k)) and 1'u32) != 0'u32:
          val = val xor (m[i - k] shl uint32(k))
      m[i] = val
    for b in 0..<32:
      result[d + 1][b] = m[b] shl uint32(31 - b)

const SobolDirTable* = buildSobolTable()

func sobolRaw*(index: uint32, dim: int): uint32 {.inline, raises: [].} =
  ## Unscrambled 32-bit Sobol integer for sample `index` and dimension `dim` (0..7).
  let d = dim and 7
  var i = index
  var res = 0'u32
  var bit = 0
  while i != 0'u32 and bit < 32:
    if (i and 1'u32) != 0'u32:
      res = res xor SobolDirTable[d][bit]
    i = i shr 1
    inc bit
  res

func sobolSample*(index: uint32, dim: int, scrambleSeed: uint32): float32 {.inline, raises: [].} =
  ## Owen-scrambled Sobol sample in [0, 1).
  let scrambledIdx = owenScramble32(index, scrambleSeed xor 0x517cc1b7'u32)
  let raw = sobolRaw(scrambledIdx, dim)
  let outBits = owenScramble32(raw, scrambleSeed)
  min(0.99999994'f32, float32(outBits shr 8) * (1.0'f32 / 16777216.0'f32))

func sobolSample2D*(index: uint32, dimPair: int, seedX, seedY: uint32): array[2, float32] {.inline, raises: [].} =
  let d0 = (dimPair * 2) and 7
  let d1 = (dimPair * 2 + 1) and 7
  [sobolSample(index, d0, seedX), sobolSample(index, d1, seedY)]

func updateReservoir*(r: var Reservoir, candidateIdx: int32, weight: float32,
                      targetPdf: float32, u: float32): bool {.inline, raises: [].} =
  ## Weighted reservoir sampling (Chao / Bitterli et al. ReSTIR 2020).
  if weight < 0.0'f32 or not (weight == weight): return false
  r.weightSum += weight
  inc r.count
  if r.weightSum > 0.0'f32 and u * r.weightSum < weight:
    r.sampleIdx = candidateIdx
    r.targetPdf = targetPdf
    return true
  false

func finalizeReservoir*(r: var Reservoir) {.inline, raises: [].} =
  if r.count > 0'u32 and r.targetPdf > 1e-12'f32:
    r.sampleWeight = r.weightSum / (float32(r.count) * r.targetPdf)
  else:
    r.sampleWeight = 0.0'f32

func mergeReservoir*(dst: var Reservoir, src: Reservoir, targetPdfAtDst: float32,
                     u: float32, maxConfidence = 20'u32): bool {.inline, raises: [].} =
  ## Temporal / spatial ReSTIR reservoir merge with confidence capping.
  if src.count == 0'u32 or src.sampleWeight <= 0.0'f32: return false
  let m = min(src.count, maxConfidence)
  let w = max(0.0'f32, targetPdfAtDst) * src.sampleWeight * float32(m)
  let prevM = dst.count
  let picked = updateReservoir(dst, src.sampleIdx, w, targetPdfAtDst, u)
  dst.count = prevM + m
  picked

func buildLightBvh*(entries: openArray[LightEntry], maxLeafSize = 4): LightBvh {.raises: [].} =
  ## Build a compact power-weighted spatial Light BVH for O(log N) many-light importance sampling.
  let leafCap = max(1, maxLeafSize)
  result.entries = @entries
  if result.entries.len == 0: return

  proc buildRange(bvh: var LightBvh, first, count: int): int32 {.raises: [].} =
    var bMin = [1e30'f32, 1e30'f32, 1e30'f32]
    var bMax = [-1e30'f32, -1e30'f32, -1e30'f32]
    var totP = 0.0'f32
    for i in first ..< first + count:
      let e = bvh.entries[i]
      totP += max(0.0'f32, e.power)
      for k in 0..2:
        if e.center[k] < bMin[k]: bMin[k] = e.center[k]
        if e.center[k] > bMax[k]: bMax[k] = e.center[k]

    let nodeIdx = int32(bvh.nodes.len)
    bvh.nodes.add LightBvhNode(boxMin: bMin, boxMax: bMax, totalPower: totP)
    if count <= leafCap:
      bvh.nodes[nodeIdx].leftOrFirst = int32(first)
      bvh.nodes[nodeIdx].rightOrCount = int32(count)
      bvh.nodes[nodeIdx].isLeaf = true
      return nodeIdx

    # Split along longest centroid extent axis
    var axis = 0
    var bestExt = bMax[0] - bMin[0]
    for k in 1..2:
      let ext = bMax[k] - bMin[k]
      if ext > bestExt:
        bestExt = ext
        axis = k
    if bestExt <= 1e-6'f32:
      bvh.nodes[nodeIdx].leftOrFirst = int32(first)
      bvh.nodes[nodeIdx].rightOrCount = int32(count)
      bvh.nodes[nodeIdx].isLeaf = true
      return nodeIdx

    # Partition in-place around midpoint along `axis`
    let midCoord = 0.5'f32 * (bMin[axis] + bMax[axis])
    var lo = first
    var hi = first + count - 1
    while lo <= hi:
      if bvh.entries[lo].center[axis] < midCoord:
        inc lo
      else:
        swap(bvh.entries[lo], bvh.entries[hi])
        dec hi
    var leftCount = lo - first
    if leftCount <= 0 or leftCount >= count:
      leftCount = count div 2

    let leftId = buildRange(bvh, first, leftCount)
    let rightId = buildRange(bvh, first + leftCount, count - leftCount)
    bvh.nodes[nodeIdx].leftOrFirst = leftId
    bvh.nodes[nodeIdx].rightOrCount = rightId
    bvh.nodes[nodeIdx].isLeaf = false
    nodeIdx

  discard buildRange(result, 0, result.entries.len)

func nodeImportance(node: LightBvhNode, p: array[3, float32]): float32 {.inline, raises: [].} =
  if node.totalPower <= 0.0'f32: return 0.0'f32
  var d2 = 0.0'f32
  for k in 0..2:
    let c = clamp(p[k], node.boxMin[k], node.boxMax[k])
    let df = p[k] - c
    d2 += df * df
  let cx = 0.5'f32 * (node.boxMin[0] + node.boxMax[0]) - p[0]
  let cy = 0.5'f32 * (node.boxMin[1] + node.boxMax[1]) - p[1]
  let cz = 0.5'f32 * (node.boxMin[2] + node.boxMax[2]) - p[2]
  let centerD2 = cx * cx + cy * cy + cz * cz
  let effD2 = max(0.05'f32, 0.5'f32 * d2 + 0.5'f32 * centerD2)
  node.totalPower / effD2

func sampleLightBvh*(bvh: LightBvh, shadingPos: array[3, float32],
                     u: float32): tuple[emitterIdx: int32, pdf: float32] {.raises: [].} =
  ## Importance-sample a light emitter proportional to power / distance^2 in O(log N) steps.
  if bvh.nodes.len == 0:
    return (-1'i32, 0.0'f32)
  var idx = 0'i32
  var pmf = 1.0'f32
  var uu = clamp(u, 0.0'f32, 0.9999999'f32)
  while true:
    let node = bvh.nodes[idx]
    if node.isLeaf:
      let first = int(node.leftOrFirst)
      let count = int(node.rightOrCount)
      var totalW = 0.0'f32
      for i in first ..< first + count:
        let e = bvh.entries[i]
        let dx = e.center[0] - shadingPos[0]
        let dy = e.center[1] - shadingPos[1]
        let dz = e.center[2] - shadingPos[2]
        totalW += max(0.0'f32, e.power) / max(0.05'f32, dx * dx + dy * dy + dz * dz)
      if totalW <= 1e-12'f32:
        return (bvh.entries[first].emitterIdx, pmf / float32(count))
      var acc = 0.0'f32
      let target = uu * totalW
      for i in first ..< first + count:
        let e = bvh.entries[i]
        let dx = e.center[0] - shadingPos[0]
        let dy = e.center[1] - shadingPos[1]
        let dz = e.center[2] - shadingPos[2]
        let w = max(0.0'f32, e.power) / max(0.05'f32, dx * dx + dy * dy + dz * dz)
        acc += w
        if target <= acc or i == first + count - 1:
          return (e.emitterIdx, pmf * (w / totalW))
    let lIdx = node.leftOrFirst
    let rIdx = node.rightOrCount
    let wl = nodeImportance(bvh.nodes[lIdx], shadingPos)
    let wr = nodeImportance(bvh.nodes[rIdx], shadingPos)
    let wSum = wl + wr
    if wSum <= 1e-12'f32:
      return (-1'i32, 0.0'f32)
    let pLeft = wl / wSum
    if uu < pLeft:
      pmf *= pLeft
      uu = uu / max(pLeft, 1e-7'f32)
      idx = lIdx
    else:
      let pRight = 1.0'f32 - pLeft
      pmf *= pRight
      uu = (uu - pLeft) / max(pRight, 1e-7'f32)
      idx = rIdx
