## Indexed Triangle Meshes, Validation, Winding-Aware Transforms & Generators (SPEC §13).
##
## Owns: src/mesh/geometry.nim
## Dependencies: Nim stdlib, contracts/v1, src/math/api (zero GL/EGL, zero mutable globals).

import std/[math, sets]
import ../../contracts/v1
import ../math/api as mathApi

type
  Vec2* = array[2, float32]

  Aabb* = object
    minB*: Vec3
    maxB*: Vec3

  Submesh* = object
    id*: Id
    indexOffset*: int32   ## start offset into `indices` (multiple of 3)
    indexCount*: int32    ## index count (positive multiple of 3)
    materialIndex*: int32 ## -1 when unbound

  MeshProvenance* = object
    sourceDigest*: string ## SHA-256 hex digest of source bytes or generator parameters
    license*: string      ## license identifier (e.g. "CC0-1.0")
    generator*: string    ## generator or importer label

  TriangleMesh* = object
    id*: Id
    positions*: seq[Vec3]
    normals*: seq[Vec3]
    tangents*: seq[Vec4]  ## xyz = unit tangent, w in {-1.0, +1.0} handedness
    uvs*: seq[Vec2]
    indices*: seq[uint32]
    submeshes*: seq[Submesh]
    bounds*: Aabb
    provenance*: MeshProvenance

const
  DefaultWeldTolM* = 1e-6'f32
  DefaultMinTriArea* = 1e-10'f32

# ---------------------------------------------------------------------------
# Self-contained pure-Nim FIPS 180-4 SHA-256 (for provenance digests)
# ---------------------------------------------------------------------------

const
  Sha256K: array[64, uint32] = [
    0x428a2f98'u32, 0x71374491'u32, 0xb5c0fbcf'u32, 0xe9b5dba5'u32,
    0x3956c25b'u32, 0x59f111f1'u32, 0x923f82a4'u32, 0xab1c5ed5'u32,
    0xd807aa98'u32, 0x12835b01'u32, 0x243185be'u32, 0x550c7dc3'u32,
    0x72be5d74'u32, 0x80deb1fe'u32, 0x9bdc06a7'u32, 0xc19bf174'u32,
    0xe49b69c1'u32, 0xefbe4786'u32, 0x0fc19dc6'u32, 0x240ca1cc'u32,
    0x2de92c6f'u32, 0x4a7484aa'u32, 0x5cb0a9dc'u32, 0x76f988da'u32,
    0x983e5152'u32, 0xa831c66d'u32, 0xb00327c8'u32, 0xbf597fc7'u32,
    0xc6e00bf3'u32, 0xd5a79147'u32, 0x06ca6351'u32, 0x14292967'u32,
    0x27b70a85'u32, 0x2e1b2138'u32, 0x4d2c6dfc'u32, 0x53380d13'u32,
    0x650a7354'u32, 0x766a0abb'u32, 0x81c2c92e'u32, 0x92722c85'u32,
    0xa2bfe8a1'u32, 0xa81a664b'u32, 0xc24b8b70'u32, 0xc76c51a3'u32,
    0xd192e819'u32, 0xd6990624'u32, 0xf40e3585'u32, 0x106aa070'u32,
    0x19a4c116'u32, 0x1e376c08'u32, 0x2748774c'u32, 0x34b0bcb5'u32,
    0x391c0cb3'u32, 0x4ed8aa4a'u32, 0x5b9cca4f'u32, 0x682e6ff3'u32,
    0x748f82ee'u32, 0x78a5636f'u32, 0x84c87814'u32, 0x8cc70208'u32,
    0x90befffa'u32, 0xa4506ceb'u32, 0xbef9a3f7'u32, 0xc67178f2'u32,
  ]

func rotr32(x: uint32, n: uint32): uint32 {.inline.} =
  (x shr n) or (x shl (32'u32 - n))

func sha256Hex*(data: openArray[byte]): string =
  var h: array[8, uint32] = [
    0x6a09e667'u32, 0xbb67ae85'u32, 0x3c6ef372'u32, 0xa54ff53a'u32,
    0x510e527f'u32, 0x9b05688c'u32, 0x1f83d9ab'u32, 0x5be0cd19'u32,
  ]

  let bitLen = uint64(data.len) * 8'u64
  let rem = (data.len + 9) mod 64
  let padZeros = if rem == 0: 0 else: 64 - rem
  let totalLen = data.len + 1 + padZeros + 8
  var buf = newSeq[byte](totalLen)
  for i in 0 ..< data.len:
    buf[i] = data[i]
  buf[data.len] = 0x80'u8
  for b in 0..7:
    buf[totalLen - 1 - b] = byte((bitLen shr uint64(b * 8)) and 0xFF'u64)

  var w: array[64, uint32]
  var off = 0
  while off < totalLen:
    for i in 0..15:
      let p = off + i * 4
      w[i] = (uint32(buf[p]) shl 24) or (uint32(buf[p + 1]) shl 16) or
             (uint32(buf[p + 2]) shl 8) or uint32(buf[p + 3])
    for i in 16..63:
      let s0 = rotr32(w[i - 15], 7) xor rotr32(w[i - 15], 18) xor (w[i - 15] shr 3)
      let s1 = rotr32(w[i - 2], 17) xor rotr32(w[i - 2], 19) xor (w[i - 2] shr 10)
      w[i] = w[i - 16] + s0 + w[i - 7] + s1

    var a = h[0]; var b = h[1]; var c = h[2]; var d = h[3]
    var e = h[4]; var f = h[5]; var g = h[6]; var hh = h[7]

    for i in 0..63:
      let s1 = rotr32(e, 6) xor rotr32(e, 11) xor rotr32(e, 25)
      let ch = (e and f) xor ((not e) and g)
      let temp1 = hh + s1 + ch + Sha256K[i] + w[i]
      let s0 = rotr32(a, 2) xor rotr32(a, 13) xor rotr32(a, 22)
      let maj = (a and b) xor (a and c) xor (b and c)
      let temp2 = s0 + maj
      hh = g; g = f; f = e; e = d + temp1
      d = c; c = b; b = a; a = temp1 + temp2

    h[0] += a; h[1] += b; h[2] += c; h[3] += d
    h[4] += e; h[5] += f; h[6] += g; h[7] += hh
    off += 64

  const hexDigits = "0123456789abcdef"
  result = newString(64)
  for i in 0..7:
    let v = h[i]
    for nib in 0..7:
      result[i * 8 + nib] = hexDigits[int((v shr uint32((7 - nib) * 4)) and 0xF'u32)]

func sha256Hex*(text: string): string =
  var bytes = newSeq[byte](text.len)
  for i in 0 ..< text.len:
    bytes[i] = byte(text[i])
  sha256Hex(bytes)

# ---------------------------------------------------------------------------
# Diagnostics & Bounds helpers
# ---------------------------------------------------------------------------

func meshIssue*(
    code, message, hint: string,
    stage: string = "plan",
    subject: Id = Id(""),
    severity: Severity = Severity.error
): Issue {.inline.} =
  Issue(
    code: code,
    message: message,
    hint: hint,
    stage: stage,
    severity: severity,
    subject: subject,
    source: Span(path: "", line: 0, column: 0),
    tick: Tick(-1),
  )

func isFiniteVec2*(v: Vec2): bool {.inline.} =
  mathApi.isFinite(v[0]) and mathApi.isFinite(v[1])

func computeBounds*(positions: openArray[Vec3]): Aabb =
  if positions.len == 0:
    return Aabb(minB: [0'f32, 0'f32, 0'f32], maxB: [0'f32, 0'f32, 0'f32])
  var mn = positions[0]
  var mx = positions[0]
  for i in 1 ..< positions.len:
    let p = positions[i]
    for a in 0..2:
      if p[a] < mn[a]: mn[a] = p[a]
      if p[a] > mx[a]: mx[a] = p[a]
  Aabb(minB: mn, maxB: mx)

func triangleArea64*(p0, p1, p2: Vec3): float64 {.inline.} =
  let e1x = float64(p1[0]) - float64(p0[0])
  let e1y = float64(p1[1]) - float64(p0[1])
  let e1z = float64(p1[2]) - float64(p0[2])
  let e2x = float64(p2[0]) - float64(p0[0])
  let e2y = float64(p2[1]) - float64(p0[1])
  let e2z = float64(p2[2]) - float64(p0[2])
  let cx = e1y * e2z - e1z * e2y
  let cy = e1z * e2x - e1x * e2z
  let cz = e1x * e2y - e1y * e2x
  0.5'f64 * sqrt(cx * cx + cy * cy + cz * cz)

func dist64(a, b: Vec3): float64 {.inline.} =
  let dx = float64(a[0]) - float64(b[0])
  let dy = float64(a[1]) - float64(b[1])
  let dz = float64(a[2]) - float64(b[2])
  sqrt(dx * dx + dy * dy + dz * dz)

# ---------------------------------------------------------------------------
# Strict Mesh Validation (SPEC §13)
# ---------------------------------------------------------------------------

proc validateMesh*(
    m: TriangleMesh,
    weldTolM: float32 = DefaultWeldTolM,
    minTriArea: float32 = DefaultMinTriArea
): seq[Issue] =
  ## Validate indexed triangle mesh invariants per SPEC §13:
  ## - finite positions, normals, tangents, UVs
  ## - consistent attribute counts
  ## - unit/nonzero normals and tangents with handedness w in {-1, +1}
  ## - valid triangle indices (in-bounds, multiple of 3)
  ## - non-degenerate triangles above `minTriArea` and edge length above `weldTolM`
  ## - valid unique submesh IDs and index ranges
  ## - finite valid bounds
  let subj = m.id
  if not mathApi.isFinite(weldTolM) or weldTolM < 0.0'f32:
    result.add meshIssue("MATH001", "Invalid weldTolM=" & $weldTolM, "Pass finite weldTolM >= 0.", subject = subj)
    return
  if not mathApi.isFinite(minTriArea) or minTriArea < 0.0'f32:
    result.add meshIssue("MATH001", "Invalid minTriArea=" & $minTriArea, "Pass finite minTriArea >= 0.", subject = subj)
    return

  if m.positions.len == 0:
    result.add meshIssue("MATH001", "Mesh has zero vertices.", "Provide at least 3 vertices.", subject = subj)
    return
  if m.indices.len == 0 or (m.indices.len mod 3) != 0:
    result.add meshIssue(
      "MATH001",
      "Mesh index count (" & $m.indices.len & ") must be a positive multiple of 3.",
      "Provide complete triangle triplets in indices.",
      subject = subj,
    )
    return

  if m.normals.len != m.positions.len:
    result.add meshIssue(
      "MATH001",
      "Inconsistent normal count (" & $m.normals.len & ") vs position count (" & $m.positions.len & ").",
      "Keep render vertex attribute arrays equal in length.",
      subject = subj,
    )
  if m.tangents.len != m.positions.len:
    result.add meshIssue(
      "MATH001",
      "Inconsistent tangent count (" & $m.tangents.len & ") vs position count (" & $m.positions.len & ").",
      "Keep render vertex attribute arrays equal in length.",
      subject = subj,
    )
  if m.uvs.len != m.positions.len:
    result.add meshIssue(
      "MATH001",
      "Inconsistent UV count (" & $m.uvs.len & ") vs position count (" & $m.positions.len & ").",
      "Keep render vertex attribute arrays equal in length.",
      subject = subj,
    )
  if result.len > 0:
    return

  for v in 0 ..< m.positions.len:
    if not mathApi.isFinite(m.positions[v]):
      result.add meshIssue("MATH001", "Nonfinite position at vertex " & $v & ".", "Ensure all vertex positions are finite.", subject = subj)
      return
    let n = m.normals[v]
    if not mathApi.isFinite(n):
      result.add meshIssue("MATH001", "Nonfinite normal at vertex " & $v & ".", "Ensure all vertex normals are finite.", subject = subj)
      return
    let nLen = mathApi.length64(n)
    if not mathApi.isFinite(nLen) or nLen <= 1e-7'f64:
      result.add meshIssue("MATH001", "Degenerate normal (len=" & $nLen & ") at vertex " & $v & ".", "Supply nonzero unit normals.", subject = subj)
      return
    let t = m.tangents[v]
    if not mathApi.isFinite(t):
      result.add meshIssue("MATH001", "Nonfinite tangent at vertex " & $v & ".", "Ensure all vertex tangents are finite.", subject = subj)
      return
    let tLen = mathApi.length64([t[0], t[1], t[2]])
    if not mathApi.isFinite(tLen) or tLen <= 1e-7'f64:
      result.add meshIssue("MATH001", "Degenerate tangent xyz (len=" & $tLen & ") at vertex " & $v & ".", "Supply nonzero tangent directions.", subject = subj)
      return
    let handed = float64(t[3])
    if abs(handed - 1.0'f64) > 1e-5'f64 and abs(handed + 1.0'f64) > 1e-5'f64:
      result.add meshIssue(
        "MATH001",
        "Invalid tangent handedness w=" & $t[3] & " at vertex " & $v & " (must be -1 or +1).",
        "Set tangent w to +1.0 or -1.0.",
        subject = subj,
      )
      return
    if not isFiniteVec2(m.uvs[v]):
      result.add meshIssue("MATH001", "Nonfinite UV at vertex " & $v & ".", "Ensure all UVs are finite.", subject = subj)
      return

  let vertCount = uint32(m.positions.len)
  let triCount = m.indices.len div 3
  let weld64 = float64(weldTolM)
  let areaMin64 = float64(minTriArea)

  for ti in 0 ..< triCount:
    let base = ti * 3
    let i0 = m.indices[base]
    let i1 = m.indices[base + 1]
    let i2 = m.indices[base + 2]
    if i0 >= vertCount or i1 >= vertCount or i2 >= vertCount:
      result.add meshIssue(
        "MATH001",
        "Out-of-bounds triangle index at tri " & $ti & " (" & $i0 & "," & $i1 & "," & $i2 & " >= " & $vertCount & ").",
        "Ensure all triangle indices are < positions.len.",
        subject = subj,
      )
      return
    if i0 == i1 or i1 == i2 or i0 == i2:
      result.add meshIssue(
        "MATH001",
        "Degenerate triangle " & $ti & " has repeated vertex indices.",
        "Remove zero-area triangles with duplicate indices.",
        subject = subj,
      )
      return
    let p0 = m.positions[i0]
    let p1 = m.positions[i1]
    let p2 = m.positions[i2]
    let area = triangleArea64(p0, p1, p2)
    if not mathApi.isFinite(area) or area < areaMin64:
      result.add meshIssue(
        "MATH001",
        "Degenerate triangle " & $ti & " has area " & $area & " < minTriArea " & $areaMin64 & ".",
        "Remove or repair degenerate triangles.",
        subject = subj,
      )
      return
    if weld64 > 0.0'f64:
      if dist64(p0, p1) <= weld64 or dist64(p1, p2) <= weld64 or dist64(p2, p0) <= weld64:
        result.add meshIssue(
          "MATH001",
          "Triangle " & $ti & " has collapsed edge <= weldTolM (" & $weld64 & " m).",
          "Weld coincident vertices and discard collapsed triangles.",
          subject = subj,
        )
        return

  var seenSub = initHashSet[string]()
  for si, sm in m.submeshes:
    let sid = string(sm.id)
    if sid.len == 0:
      result.add meshIssue("REF001", "Submesh " & $si & " has empty ID.", "Assign a stable non-empty submesh ID.", subject = subj)
      return
    if sid in seenSub:
      result.add meshIssue("REF001", "Duplicate submesh ID '" & sid & "'.", "Submesh IDs must be unique within a mesh.", subject = sm.id)
      return
    seenSub.incl sid
    if sm.indexOffset < 0 or sm.indexCount <= 0 or (sm.indexOffset mod 3) != 0 or (sm.indexCount mod 3) != 0 or
       int64(sm.indexOffset) + int64(sm.indexCount) > int64(m.indices.len):
      result.add meshIssue(
        "MATH001",
        "Submesh '" & sid & "' has invalid index range [" & $sm.indexOffset & " + " & $sm.indexCount & "] for " & $m.indices.len & " indices.",
        "Ensure submesh ranges are positive multiples of 3 within indices.",
        subject = sm.id,
      )
      return

  if not mathApi.isFinite(m.bounds.minB) or not mathApi.isFinite(m.bounds.maxB):
    result.add meshIssue("MATH001", "Mesh bounds contain nonfinite values.", "Recompute bounds from finite positions.", subject = subj)
    return
  for a in 0..2:
    if m.bounds.minB[a] > m.bounds.maxB[a]:
      result.add meshIssue("MATH001", "Mesh bounds are inverted on axis " & $a & ".", "Ensure bounds.minB <= bounds.maxB.", subject = subj)
      return

# ---------------------------------------------------------------------------
# Winding-Aware Reflection & Normal-Safe Affine Mesh Transform (SPEC §13)
# ---------------------------------------------------------------------------

func linearDet64*[A, B](m: Affine[A, B]): float64 {.inline.} =
  let a00 = float64(m.cols[0][0]); let a01 = float64(m.cols[1][0]); let a02 = float64(m.cols[2][0])
  let a10 = float64(m.cols[0][1]); let a11 = float64(m.cols[1][1]); let a12 = float64(m.cols[2][1])
  let a20 = float64(m.cols[0][2]); let a21 = float64(m.cols[1][2]); let a22 = float64(m.cols[2][2])
  a00 * (a11 * a22 - a12 * a21) -
  a01 * (a10 * a22 - a12 * a20) +
  a02 * (a10 * a21 - a11 * a20)

proc transformMesh*(
    m: TriangleMesh,
    xf: Affine[Local, World]
): Report[TriangleMesh] =
  ## Transform a validated TriangleMesh by an invertible Affine transform:
  ## - Positions transformed with w=1 (`mathApi.apply`)
  ## - Normals transformed by inverse-transpose + normalized (`mathApi.transformNormal`)
  ## - Tangents transformed as directions (w=0), re-orthogonalized against transformed
  ##   normals, with handedness `w` negated on reflection (`det < 0`)
  ## - Triangle winding automatically flipped `(i0, i1, i2) -> (i0, i2, i1)` when `det < 0`!
  let valIssues = validateMesh(m)
  if valIssues.len > 0:
    return Report[TriangleMesh](issues: valIssues)

  let invCheck = mathApi.inverse(xf)
  if mathApi.hasErrors(invCheck):
    return Report[TriangleMesh](issues: invCheck.issues)

  let det = linearDet64(xf)
  let reflected = det < 0.0'f64

  var outMesh = TriangleMesh(
    id: m.id,
    positions: newSeq[Vec3](m.positions.len),
    normals: newSeq[Vec3](m.normals.len),
    tangents: newSeq[Vec4](m.tangents.len),
    uvs: m.uvs,
    indices: m.indices,
    submeshes: m.submeshes,
    provenance: m.provenance,
  )

  for v in 0 ..< m.positions.len:
    let wp = mathApi.apply(xf, Point[Local](m.positions[v]))
    outMesh.positions[v] = mathApi.rawVec3(wp)

    let wnRep = mathApi.transformNormal(xf, Normal[Local](m.normals[v]))
    if mathApi.hasErrors(wnRep):
      return Report[TriangleMesh](issues: wnRep.issues)
    let wn = mathApi.rawVec3(wnRep.value)
    outMesh.normals[v] = wn

    let t = m.tangents[v]
    let wtDir = mathApi.rawVec3(mathApi.apply(xf, Direction[Local]([t[0], t[1], t[2]])))
    # Gram-Schmidt orthogonalize tangent against transformed unit normal in float64
    let ndt = float64(wn[0]) * float64(wtDir[0]) +
              float64(wn[1]) * float64(wtDir[1]) +
              float64(wn[2]) * float64(wtDir[2])
    var tx = float64(wtDir[0]) - ndt * float64(wn[0])
    var ty = float64(wtDir[1]) - ndt * float64(wn[1])
    var tz = float64(wtDir[2]) - ndt * float64(wn[2])
    var tLen = sqrt(tx * tx + ty * ty + tz * tz)
    if tLen <= 1e-12'f64:
      # Fallback deterministic orthogonal axis
      let refAxis: array[3, float64] =
        if abs(float64(wn[1])) < 0.9'f64: [0.0'f64, 1.0'f64, 0.0'f64]
        else: [1.0'f64, 0.0'f64, 0.0'f64]
      tx = float64(wn[1]) * refAxis[2] - float64(wn[2]) * refAxis[1]
      ty = float64(wn[2]) * refAxis[0] - float64(wn[0]) * refAxis[2]
      tz = float64(wn[0]) * refAxis[1] - float64(wn[1]) * refAxis[0]
      tLen = sqrt(tx * tx + ty * ty + tz * tz)
    let invT = 1.0'f64 / tLen
    let handed = if reflected: -t[3] else: t[3]
    outMesh.tangents[v] = [float32(tx * invT), float32(ty * invT), float32(tz * invT), handed]

  if reflected:
    var i = 0
    while i < outMesh.indices.len:
      swap(outMesh.indices[i + 1], outMesh.indices[i + 2])
      i += 3

  outMesh.bounds = computeBounds(outMesh.positions)
  mathApi.okReport(outMesh)

# ---------------------------------------------------------------------------
# Procedural Mesh Generators (with hard-normal / UV seams, bounds, provenance)
# ---------------------------------------------------------------------------

proc addVertex(m: var TriangleMesh, p, n: Vec3, t: Vec4, uv: Vec2): uint32 {.inline.} =
  result = uint32(m.positions.len)
  m.positions.add p
  m.normals.add n
  m.tangents.add t
  m.uvs.add uv

proc addQuad(m: var TriangleMesh, i0, i1, i2, i3: uint32) {.inline.} =
  m.indices.add i0
  m.indices.add i1
  m.indices.add i2
  m.indices.add i0
  m.indices.add i2
  m.indices.add i3

proc addFlatQuad(
    m: var TriangleMesh,
    p0, p1, p2, p3: Vec3,
    u0 = 0.0'f32, v0 = 0.0'f32, u1 = 1.0'f32, v1 = 1.0'f32
) =
  ## Append a CCW flat quad with separate hard-normal vertices and right-handed tangent.
  let e1 = [float64(p1[0]) - float64(p0[0]), float64(p1[1]) - float64(p0[1]), float64(p1[2]) - float64(p0[2])]
  let e2 = [float64(p2[0]) - float64(p0[0]), float64(p2[1]) - float64(p0[1]), float64(p2[2]) - float64(p0[2])]
  let nx = e1[1] * e2[2] - e1[2] * e2[1]
  let ny = e1[2] * e2[0] - e1[0] * e2[2]
  let nz = e1[0] * e2[1] - e1[1] * e2[0]
  let nLen = sqrt(nx * nx + ny * ny + nz * nz)
  let n: Vec3 = [float32(nx / nLen), float32(ny / nLen), float32(nz / nLen)]
  let tLen = sqrt(e1[0] * e1[0] + e1[1] * e1[1] + e1[2] * e1[2])
  let t: Vec4 = [float32(e1[0] / tLen), float32(e1[1] / tLen), float32(e1[2] / tLen), 1.0'f32]
  let i0 = m.addVertex(p0, n, t, [u0, v0])
  let i1 = m.addVertex(p1, n, t, [u1, v0])
  let i2 = m.addVertex(p2, n, t, [u1, v1])
  let i3 = m.addVertex(p3, n, t, [u0, v1])
  m.addQuad(i0, i1, i2, i3)

proc makeBoxMesh*(
    id: string,
    extent: Vec3 = [1.0'f32, 1.0'f32, 1.0'f32],
    license: string = "CC0-1.0"
): TriangleMesh =
  ## Centered axis-aligned box with 24 vertices (separate hard-normal/UV seams) and 12 CCW triangles.
  let hx = extent[0] * 0.5'f32
  let hy = extent[1] * 0.5'f32
  let hz = extent[2] * 0.5'f32
  result = TriangleMesh(id: Id(id))
  # +Z face
  result.addFlatQuad([-hx, -hy,  hz], [ hx, -hy,  hz], [ hx,  hy,  hz], [-hx,  hy,  hz])
  # -Z face
  result.addFlatQuad([ hx, -hy, -hz], [-hx, -hy, -hz], [-hx,  hy, -hz], [ hx,  hy, -hz])
  # +X face
  result.addFlatQuad([ hx, -hy,  hz], [ hx, -hy, -hz], [ hx,  hy, -hz], [ hx,  hy,  hz])
  # -X face
  result.addFlatQuad([-hx, -hy, -hz], [-hx, -hy,  hz], [-hx,  hy,  hz], [-hx,  hy, -hz])
  # +Y face
  result.addFlatQuad([-hx,  hy,  hz], [ hx,  hy,  hz], [ hx,  hy, -hz], [-hx,  hy, -hz])
  # -Y face
  result.addFlatQuad([-hx, -hy, -hz], [ hx, -hy, -hz], [ hx, -hy,  hz], [-hx, -hy,  hz])

  result.submeshes = @[Submesh(id: Id(id & "_body"), indexOffset: 0, indexCount: int32(result.indices.len), materialIndex: 0)]
  result.bounds = computeBounds(result.positions)
  result.provenance = MeshProvenance(
    sourceDigest: sha256Hex("makeBoxMesh:" & id & ":" & $extent[0] & "," & $extent[1] & "," & $extent[2]),
    license: license,
    generator: "nim_animation.mesh.makeBoxMesh",
  )

proc makeUvSphereMesh*(
    id: string,
    radius: float32 = 1.0'f32,
    slices: int32 = 32,
    stacks: int32 = 24,
    license: string = "CC0-1.0"
): TriangleMesh =
  ## Non-degenerate UV sphere with separate UV seam vertices and pole fans (no zero-area cap tris).
  let sl = max(6'i32, slices)
  let st = max(4'i32, stacks)
  let r64 = float64(radius)
  result = TriangleMesh(id: Id(id))

  # Interior rings j = 1 .. st-1, each with (sl + 1) vertices for UV seam
  for j in 1 ..< st:
    let v = float64(j) / float64(st)
    let phi = v * PI # 0 at +Y north pole, PI at -Y south pole
    let sinP = sin(phi)
    let cosP = cos(phi)
    for i in 0 .. sl:
      let u = float64(i) / float64(sl)
      let theta = u * 2.0'f64 * PI
      let sinT = sin(theta)
      let cosT = cos(theta)
      let nx = sinP * cosT
      let ny = cosP
      let nz = sinP * sinT
      # dP/dtheta normalized -> (-sinT, 0, cosT)
      let tx = -sinT
      let tz = cosT
      discard result.addVertex(
        [float32(r64 * nx), float32(r64 * ny), float32(r64 * nz)],
        [float32(nx), float32(ny), float32(nz)],
        [float32(tx), 0.0'f32, float32(tz), 1.0'f32],
        [float32(u), float32(1.0'f64 - v)],
      )

  let ringStride = uint32(sl + 1)
  # Interior quads (CCW outward)
  for j in 0 ..< (st - 2):
    let r0 = uint32(j) * ringStride
    let r1 = uint32(j + 1) * ringStride
    for i in 0'u32 ..< uint32(sl):
      let a = r0 + i
      let b = r0 + i + 1
      let c = r1 + i + 1
      let d = r1 + i
      # Outward CCW looking from outside (theta increases from +X toward +Z, which is clockwise from +Y)
      result.indices.add a; result.indices.add b; result.indices.add d
      result.indices.add b; result.indices.add c; result.indices.add d

  # North pole fan (+Y) — distinct pole vertex per slice with midpoint U
  for i in 0 ..< sl:
    let uMid = (float64(i) + 0.5'f64) / float64(sl)
    let theta = uMid * 2.0'f64 * PI
    let pIdx = result.addVertex(
      [0.0'f32, radius, 0.0'f32],
      [0.0'f32, 1.0'f32, 0.0'f32],
      [float32(-sin(theta)), 0.0'f32, float32(cos(theta)), 1.0'f32],
      [float32(uMid), 1.0'f32],
    )
    let v0 = uint32(i)
    let v1 = uint32(i + 1)
    result.indices.add pIdx; result.indices.add v1; result.indices.add v0

  # South pole fan (-Y)
  let lastRing = uint32(st - 2) * ringStride
  for i in 0 ..< sl:
    let uMid = (float64(i) + 0.5'f64) / float64(sl)
    let theta = uMid * 2.0'f64 * PI
    let pIdx = result.addVertex(
      [0.0'f32, -radius, 0.0'f32],
      [0.0'f32, -1.0'f32, 0.0'f32],
      [float32(-sin(theta)), 0.0'f32, float32(cos(theta)), 1.0'f32],
      [float32(uMid), 0.0'f32],
    )
    let v0 = lastRing + uint32(i)
    let v1 = lastRing + uint32(i + 1)
    result.indices.add pIdx; result.indices.add v0; result.indices.add v1

  result.submeshes = @[Submesh(id: Id(id & "_surface"), indexOffset: 0, indexCount: int32(result.indices.len), materialIndex: 0)]
  result.bounds = computeBounds(result.positions)
  result.provenance = MeshProvenance(
    sourceDigest: sha256Hex("makeUvSphereMesh:" & id & ":" & $radius & ":" & $sl & "x" & $st),
    license: license,
    generator: "nim_animation.mesh.makeUvSphereMesh",
  )

proc makeCylinderMesh*(
    id: string,
    radius: float32 = 0.5'f32,
    height: float32 = 1.0'f32,
    slices: int32 = 24,
    license: string = "CC0-1.0"
): TriangleMesh =
  ## Centered Y-axis cylinder with smooth side wall and hard-normal top/bottom caps (2 submeshes).
  let sl = max(6'i32, slices)
  let r64 = float64(radius)
  let hy = height * 0.5'f32
  result = TriangleMesh(id: Id(id))

  # Side wall (2 rings of sl + 1 vertices)
  let sideStart = uint32(result.positions.len)
  for ring in 0..1:
    let y = if ring == 0: -hy else: hy
    let vCoord = float32(ring)
    for i in 0 .. sl:
      let u = float64(i) / float64(sl)
      let theta = u * 2.0'f64 * PI
      let ct = cos(theta)
      let st = sin(theta)
      discard result.addVertex(
        [float32(r64 * ct), y, float32(r64 * st)],
        [float32(ct), 0.0'f32, float32(st)],
        [float32(-st), 0.0'f32, float32(ct), 1.0'f32],
        [float32(u), vCoord],
      )
  let stride = uint32(sl + 1)
  for i in 0'u32 ..< uint32(sl):
    let b0 = sideStart + i
    let b1 = sideStart + i + 1
    let t0 = sideStart + stride + i
    let t1 = sideStart + stride + i + 1
    # Outward CCW
    result.indices.add b0; result.indices.add t0; result.indices.add b1
    result.indices.add b1; result.indices.add t0; result.indices.add t1

  let bodyCount = int32(result.indices.len)
  let capsOffset = bodyCount

  # Top cap (+Y)
  let topCenter = result.addVertex([0.0'f32, hy, 0.0'f32], [0.0'f32, 1.0'f32, 0.0'f32], [1.0'f32, 0.0'f32, 0.0'f32, 1.0'f32], [0.5'f32, 0.5'f32])
  let topRingStart = uint32(result.positions.len)
  for i in 0 ..< sl:
    let theta = (float64(i) / float64(sl)) * 2.0'f64 * PI
    let ct = cos(theta); let st = sin(theta)
    discard result.addVertex(
      [float32(r64 * ct), hy, float32(r64 * st)],
      [0.0'f32, 1.0'f32, 0.0'f32],
      [1.0'f32, 0.0'f32, 0.0'f32, 1.0'f32],
      [float32(0.5 + 0.5 * ct), float32(0.5 + 0.5 * st)],
    )
  for i in 0'u32 ..< uint32(sl):
    let cur = topRingStart + i
    let nxt = topRingStart + ((i + 1) mod uint32(sl))
    result.indices.add topCenter; result.indices.add nxt; result.indices.add cur

  # Bottom cap (-Y)
  let botCenter = result.addVertex([0.0'f32, -hy, 0.0'f32], [0.0'f32, -1.0'f32, 0.0'f32], [1.0'f32, 0.0'f32, 0.0'f32, 1.0'f32], [0.5'f32, 0.5'f32])
  let botRingStart = uint32(result.positions.len)
  for i in 0 ..< sl:
    let theta = (float64(i) / float64(sl)) * 2.0'f64 * PI
    let ct = cos(theta); let st = sin(theta)
    discard result.addVertex(
      [float32(r64 * ct), -hy, float32(r64 * st)],
      [0.0'f32, -1.0'f32, 0.0'f32],
      [1.0'f32, 0.0'f32, 0.0'f32, 1.0'f32],
      [float32(0.5 + 0.5 * ct), float32(0.5 - 0.5 * st)],
    )
  for i in 0'u32 ..< uint32(sl):
    let cur = botRingStart + i
    let nxt = botRingStart + ((i + 1) mod uint32(sl))
    result.indices.add botCenter; result.indices.add cur; result.indices.add nxt

  result.submeshes = @[
    Submesh(id: Id(id & "_body"), indexOffset: 0, indexCount: bodyCount, materialIndex: 0),
    Submesh(id: Id(id & "_caps"), indexOffset: capsOffset, indexCount: int32(result.indices.len) - capsOffset, materialIndex: 0),
  ]
  result.bounds = computeBounds(result.positions)
  result.provenance = MeshProvenance(
    sourceDigest: sha256Hex("makeCylinderMesh:" & id & ":" & $radius & ":" & $height & ":" & $sl),
    license: license,
    generator: "nim_animation.mesh.makeCylinderMesh",
  )

proc makeTorusMesh*(
    id: string,
    majorRadius: float32 = 1.0'f32,
    minorRadius: float32 = 0.3'f32,
    majorSegs: int32 = 48,
    minorSegs: int32 = 24,
    license: string = "CC0-1.0"
): TriangleMesh =
  ## Y-axis torus with duplicated UV seams, smooth analytic normals & tangents, zero degenerate tris.
  let maj = max(8'i32, majorSegs)
  let mnr = max(6'i32, minorSegs)
  let R = float64(majorRadius)
  let r = float64(minorRadius)
  result = TriangleMesh(id: Id(id))

  for i in 0 .. maj:
    let u = float64(i) / float64(maj)
    let theta = u * 2.0'f64 * PI
    let ct = cos(theta); let st = sin(theta)
    for j in 0 .. mnr:
      let v = float64(j) / float64(mnr)
      let phi = v * 2.0'f64 * PI
      let cp = cos(phi); let sp = sin(phi)
      let rr = R + r * cp
      let px = rr * ct
      let py = r * sp
      let pz = rr * st
      let nx = cp * ct
      let ny = sp
      let nz = cp * st
      let tx = -st
      let tz = ct
      discard result.addVertex(
        [float32(px), float32(py), float32(pz)],
        [float32(nx), float32(ny), float32(nz)],
        [float32(tx), 0.0'f32, float32(tz), 1.0'f32],
        [float32(u), float32(v)],
      )

  let stride = uint32(mnr + 1)
  for i in 0'u32 ..< uint32(maj):
    let r0 = i * stride
    let r1 = (i + 1) * stride
    for j in 0'u32 ..< uint32(mnr):
      let a = r0 + j
      let b = r1 + j
      let c = r1 + j + 1
      let d = r0 + j + 1
      result.indices.add a; result.indices.add d; result.indices.add b
      result.indices.add b; result.indices.add d; result.indices.add c

  result.submeshes = @[Submesh(id: Id(id & "_torus"), indexOffset: 0, indexCount: int32(result.indices.len), materialIndex: 0)]
  result.bounds = computeBounds(result.positions)
  result.provenance = MeshProvenance(
    sourceDigest: sha256Hex("makeTorusMesh:" & id & ":" & $majorRadius & ":" & $minorRadius & ":" & $maj & "x" & $mnr),
    license: license,
    generator: "nim_animation.mesh.makeTorusMesh",
  )

proc makeGantryHeadMesh*(
    id: string = "gantry_head",
    extent: Vec3 = [0.52'f32, 0.20'f32, 0.46'f32],
    bevel: float32 = 0.025'f32,
    license: string = "CC0-1.0"
): TriangleMesh =
  ## Beveled gantry magnet housing matching the canonical transfer head footprint
  ## with chamfered vertical corners, top/bottom chamfers, recessed magnetic plate,
  ## and top mounting collar, partitioned into stable submeshes.
  let hx = extent[0] * 0.5'f32
  let hy = extent[1] * 0.5'f32
  let hz = extent[2] * 0.5'f32
  let bv = min(bevel, min(hx * 0.35'f32, min(hy * 0.35'f32, hz * 0.35'f32)))
  result = TriangleMesh(id: Id(id))

  # Helper: 8-point chamfered rectangle loop in XZ at height y with inset `ins`
  # Ordered CCW when viewed from +Y -> actually in right-handed +Y up, (+X, +Z) -> (+X, -Z) is CCW from +Y!
  proc octLoop(ax, az, y, corner: float32): array[8, Vec3] =
    [
      [ ax - corner, y,  az],
      [ ax,          y,  az - corner],
      [ ax,          y, -az + corner],
      [ ax - corner, y, -az],
      [-ax + corner, y, -az],
      [-ax,          y, -az + corner],
      [-ax,          y,  az - corner],
      [-ax + corner, y,  az],
    ]

  let loopBotInner = octLoop(hx - bv, hz - bv, -hy, bv * 0.6'f32)
  let loopBotMid   = octLoop(hx,      hz,      -hy + bv, bv)
  let loopTopMid   = octLoop(hx,      hz,       hy - bv, bv)
  let loopTopInner = octLoop(hx - bv, hz - bv,  hy, bv * 0.6'f32)

  # Submesh 1: main vertical housing walls (loopBotMid -> loopTopMid)
  let housingStart = int32(result.indices.len)
  for k in 0..7:
    let kn = (k + 1) mod 8
    result.addFlatQuad(loopBotMid[k], loopBotMid[kn], loopTopMid[kn], loopTopMid[k])
  let housingCount = int32(result.indices.len) - housingStart

  # Submesh 2: top & bottom chamfers + flat top deck
  let bevelStart = int32(result.indices.len)
  for k in 0..7:
    let kn = (k + 1) mod 8
    # Bottom bevel (loopBotInner -> loopBotMid)
    result.addFlatQuad(loopBotInner[k], loopBotInner[kn], loopBotMid[kn], loopBotMid[k])
    # Top bevel (loopTopMid -> loopTopInner)
    result.addFlatQuad(loopTopMid[k], loopTopMid[kn], loopTopInner[kn], loopTopInner[k])
  # Top cap fan (+Y normal)
  let topCenter = result.addVertex([0.0'f32, hy, 0.0'f32], [0.0'f32, 1.0'f32, 0.0'f32], [1.0'f32, 0.0'f32, 0.0'f32, 1.0'f32], [0.5'f32, 0.5'f32])
  var topVerts: array[8, uint32]
  for k in 0..7:
    let p = loopTopInner[k]
    topVerts[k] = result.addVertex(p, [0.0'f32, 1.0'f32, 0.0'f32], [1.0'f32, 0.0'f32, 0.0'f32, 1.0'f32],
      [0.5'f32 + p[0] / extent[0], 0.5'f32 + p[2] / extent[2]])
  for k in 0..7:
    let kn = (k + 1) mod 8
    result.indices.add topCenter; result.indices.add topVerts[k]; result.indices.add topVerts[kn]
  let bevelCount = int32(result.indices.len) - bevelStart

  # Submesh 3: bottom magnetic emitter plate (-Y normal)
  let emitterStart = int32(result.indices.len)
  let botCenter = result.addVertex([0.0'f32, -hy, 0.0'f32], [0.0'f32, -1.0'f32, 0.0'f32], [1.0'f32, 0.0'f32, 0.0'f32, 1.0'f32], [0.5'f32, 0.5'f32])
  var botVerts: array[8, uint32]
  for k in 0..7:
    let p = loopBotInner[k]
    botVerts[k] = result.addVertex(p, [0.0'f32, -1.0'f32, 0.0'f32], [1.0'f32, 0.0'f32, 0.0'f32, 1.0'f32],
      [0.5'f32 + p[0] / extent[0], 0.5'f32 - p[2] / extent[2]])
  for k in 0..7:
    let kn = (k + 1) mod 8
    result.indices.add botCenter; result.indices.add botVerts[kn]; result.indices.add botVerts[k]
  let emitterCount = int32(result.indices.len) - emitterStart

  # Submesh 4: top actuator mounting collar
  let collarStart = int32(result.indices.len)
  let cx = hx * 0.42'f32
  let cz = hz * 0.42'f32
  let ch = hy * 0.25'f32
  let y0 = hy
  let y1 = hy + ch
  result.addFlatQuad([-cx, y0,  cz], [ cx, y0,  cz], [ cx, y1,  cz], [-cx, y1,  cz])
  result.addFlatQuad([ cx, y0, -cz], [-cx, y0, -cz], [-cx, y1, -cz], [ cx, y1, -cz])
  result.addFlatQuad([ cx, y0,  cz], [ cx, y0, -cz], [ cx, y1, -cz], [ cx, y1,  cz])
  result.addFlatQuad([-cx, y0, -cz], [-cx, y0,  cz], [-cx, y1,  cz], [-cx, y1, -cz])
  result.addFlatQuad([-cx, y1,  cz], [ cx, y1,  cz], [ cx, y1, -cz], [-cx, y1, -cz])
  let collarCount = int32(result.indices.len) - collarStart

  result.submeshes = @[
    Submesh(id: Id(id & "_housing"), indexOffset: housingStart, indexCount: housingCount, materialIndex: 0),
    Submesh(id: Id(id & "_bevel"),   indexOffset: bevelStart,   indexCount: bevelCount,   materialIndex: 0),
    Submesh(id: Id(id & "_emitter"), indexOffset: emitterStart, indexCount: emitterCount, materialIndex: 1),
    Submesh(id: Id(id & "_collar"),  indexOffset: collarStart,  indexCount: collarCount,  materialIndex: 2),
  ]
  result.bounds = computeBounds(result.positions)
  result.provenance = MeshProvenance(
    sourceDigest: sha256Hex("makeGantryHeadMesh:" & id & ":" & $extent[0] & "," & $extent[1] & "," & $extent[2] & ":" & $bv),
    license: license,
    generator: "nim_animation.mesh.makeGantryHeadMesh",
  )
