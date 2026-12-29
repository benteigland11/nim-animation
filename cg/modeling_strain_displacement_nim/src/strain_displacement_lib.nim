## Per-vertex Cauchy mesh strain tensor, biomechanical optical coupling, and
## view-adaptive sub-pixel micro-displacement tessellation.
##
## Coordinate frame (3D mesh local/world space):
##   Origin: mesh local datum (0, 0, 0) in metres (or user-consistent length units).
##   +X: right, +Y: up, +Z: forward/outward (right-handed Cartesian).
##   Displacement heights are measured outward along unit vertex normals.
import std/[math, tables]

type
  Vec3f* = array[3, float32]
  Tri3* = array[3, int32]
  Uv2* = array[2, float32]

  VertexStrain* = object
    compression*: float32     ## Normalized local surface compression in [0, 1] (wrinkle driver).
    stretch*: float32         ## Normalized local surface tension/stretch in [0, 1] (blanching driver).
    meanRatio*: float32       ## Mean deformed/rest edge length ratio (1.0 = unstrained).
    principalDir*: Vec3f      ## Unit direction of peak deformation axis.

  HeightCallback* = proc(pos, normal: Vec3f, uv: Uv2): float32 {.closure, raises: [].}

  DisplacedMesh* = object
    vertices*: seq[Vec3f]
    normals*: seq[Vec3f]
    uvs*: seq[Uv2]
    triangles*: seq[Tri3]

func vSub(a, b: Vec3f): Vec3f {.inline, raises: [].} =
  [a[0] - b[0], a[1] - b[1], a[2] - b[2]]

func vAdd(a, b: Vec3f): Vec3f {.inline, raises: [].} =
  [a[0] + b[0], a[1] + b[1], a[2] + b[2]]

func vScale(a: Vec3f, s: float32): Vec3f {.inline, raises: [].} =
  [a[0] * s, a[1] * s, a[2] * s]

func vDot(a, b: Vec3f): float32 {.inline, raises: [].} =
  a[0] * b[0] + a[1] * b[1] + a[2] * b[2]

func vCross(a, b: Vec3f): Vec3f {.inline, raises: [].} =
  [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]

func vLen(a: Vec3f): float32 {.inline, raises: [].} =
  sqrt(max(0.0'f32, vDot(a, a)))

func vNorm(a: Vec3f): Vec3f {.inline, raises: [].} =
  let l = vLen(a)
  if l < 1e-10'f32: [0.0'f32, 1.0'f32, 0.0'f32] else: vScale(a, 1.0'f32 / l)

func computeMeshStrain*(restVerts, curVerts: openArray[Vec3f],
                        triangles: openArray[Tri3],
                        strainGain = 5.0'f32): seq[VertexStrain] {.raises: [].} =
  ## Compute per-vertex Cauchy linear strain from rest vs deformed vertex coordinates.
  ## `strainGain` scales fractional length change (e.g. 5.0 maps 20% strain -> 1.0).
  let n = min(restVerts.len, curVerts.len)
  result = newSeq[VertexStrain](n)
  if n == 0 or triangles.len == 0: return
  var ratioSum = newSeq[float32](n)
  var count = newSeq[int32](n)
  var maxDev = newSeq[float32](n)
  var bestDir = newSeq[Vec3f](n)
  var maxComp = newSeq[float32](n)
  var maxStretch = newSeq[float32](n)

  template accumEdge(ia, ib: int32) =
    if ia >= 0 and ib >= 0 and int(ia) < n and int(ib) < n:
      let d0 = vSub(restVerts[ib], restVerts[ia])
      let d1 = vSub(curVerts[ib], curVerts[ia])
      let l0 = vLen(d0)
      if l0 > 1e-7'f32:
        let l1 = vLen(d1)
        let ratio = l1 / l0
        let eps = ratio - 1.0'f32
        let edgeDir = vNorm(d1)
        for v in [int(ia), int(ib)]:
          ratioSum[v] += ratio
          inc count[v]
          if eps < 0.0'f32 and -eps > maxComp[v]: maxComp[v] = -eps
          if eps > 0.0'f32 and eps > maxStretch[v]: maxStretch[v] = eps
          if abs(eps) > maxDev[v]:
            maxDev[v] = abs(eps)
            bestDir[v] = edgeDir

  for tri in triangles:
    accumEdge(tri[0], tri[1])
    accumEdge(tri[1], tri[2])
    accumEdge(tri[2], tri[0])

  for i in 0..<n:
    let meanR = if count[i] > 0: ratioSum[i] / float32(count[i]) else: 1.0'f32
    result[i] = VertexStrain(
      compression: clamp(maxComp[i] * strainGain, 0.0'f32, 1.0'f32),
      stretch: clamp(maxStretch[i] * strainGain, 0.0'f32, 1.0'f32),
      meanRatio: meanR,
      principalDir: if maxDev[i] > 1e-6'f32: bestDir[i] else: [1.0'f32, 0.0'f32, 0.0'f32],
    )

func livingSkinResponse*(baseHemoglobin, baseRoughness: float32,
                         strain: VertexStrain,
                         blanchStrength = 0.55'f32,
                         wrinkleAmpM = 0.00055'f32):
                         tuple[hemoglobin, roughness, wrinkleHeightM, creaseDarken: float32] {.inline, raises: [].} =
  ## Biomechanical skin optical coupling:
  ## - Stretch reduces local dermal blood perfusion (knuckle/tendon blanching) and tightens specular roughness.
  ## - Compression deepens micro-wrinkles and crease micro-shadowing.
  let hb = clamp(baseHemoglobin * (1.0'f32 - blanchStrength * strain.stretch), 0.002'f32, 1.0'f32)
  let rough = clamp(baseRoughness - 0.14'f32 * strain.stretch + 0.06'f32 * strain.compression, 0.08'f32, 0.98'f32)
  let wrinkle = -wrinkleAmpM * strain.compression
  let darken = 1.0'f32 - 0.18'f32 * strain.compression
  (hb, rough, wrinkle, darken)

proc recomputeSmoothNormals*(verts: openArray[Vec3f], triangles: openArray[Tri3]): seq[Vec3f] {.raises: [].} =
  result = newSeq[Vec3f](verts.len)
  for tri in triangles:
    let a = verts[tri[0]]
    let b = verts[tri[1]]
    let c = verts[tri[2]]
    let fn = vCross(vSub(b, a), vSub(c, a))
    for k in 0..2:
      result[tri[k]] = vAdd(result[tri[k]], fn)
  for i in 0..<result.len:
    result[i] = vNorm(result[i])

proc displaceAdaptive*(verts, normals: openArray[Vec3f], uvs: openArray[Uv2],
                       triangles: openArray[Tri3], heightFn: HeightCallback,
                       eyePos: Vec3f, maxEdgeAt1m = 0.005'f32,
                       maxLevels = 2, maxTriangles = 150_000): DisplacedMesh {.raises: [].} =
  ## View-adaptive sub-pixel micro-displacement tessellation.
  ## Refines triangles whose screen-projected edge length exceeds `maxEdgeAt1m` (especially
  ## close-up and grazing silhouette faces), displaces every vertex along its smooth normal,
  ## and recomputes smooth normals so silhouettes exhibit real geometric relief.
  var curV = @verts
  var curN = @normals
  var curUv = @uvs
  var curT = @triangles

  for level in 0..<max(0, maxLevels):
    if curT.len >= maxTriangles: break
    var edgeMid = initTable[uint64, int32]()
    var nextT = newSeqOfCap[Tri3](curT.len * 2)
    var splitAny = false

    proc getMid(a, b: int32): int32 =
      let lo = min(a, b).uint64
      let hi = max(a, b).uint64
      let key = (lo shl 32) or hi
      let existing = edgeMid.getOrDefault(key, -1'i32)
      if existing >= 0'i32: return existing
      let idx = int32(curV.len)
      curV.add vScale(vAdd(curV[a], curV[b]), 0.5'f32)
      curN.add vNorm(vAdd(curN[a], curN[b]))
      curUv.add [0.5'f32 * (curUv[a][0] + curUv[b][0]), 0.5'f32 * (curUv[a][1] + curUv[b][1])]
      edgeMid[key] = idx
      idx

    for tri in curT:
      let a = curV[tri[0]]; let b = curV[tri[1]]; let c = curV[tri[2]]
      let maxEdge = max(vLen(vSub(b, a)), max(vLen(vSub(c, b)), vLen(vSub(a, c))))
      let center = vScale(vAdd(vAdd(a, b), c), 1.0'f32 / 3.0'f32)
      let dist = max(0.08'f32, vLen(vSub(center, eyePos)))
      let viewDir = vNorm(vSub(eyePos, center))
      let avgN = vNorm(vAdd(vAdd(curN[tri[0]], curN[tri[1]]), curN[tri[2]]))
      # Prioritize grazing silhouette triangles (tighter edge threshold near silhouette!)
      let silhouetteBoost = 1.0'f32 + 1.5'f32 * (1.0'f32 - abs(vDot(avgN, viewDir)))
      let allowedEdge = maxEdgeAt1m * dist / silhouetteBoost
      if maxEdge > allowedEdge and nextT.len + 4 <= maxTriangles:
        let m01 = getMid(tri[0], tri[1])
        let m12 = getMid(tri[1], tri[2])
        let m20 = getMid(tri[2], tri[0])
        nextT.add [tri[0], m01, m20]
        nextT.add [m01, tri[1], m12]
        nextT.add [m20, m12, tri[2]]
        nextT.add [m01, m12, m20]
        splitAny = true
      else:
        nextT.add tri
    curT = move(nextT)
    if not splitAny: break

  # Apply real geometric displacement along smooth vertex normals
  if heightFn != nil:
    for i in 0..<curV.len:
      let h = heightFn(curV[i], curN[i], curUv[i])
      if h == h:
        curV[i] = vAdd(curV[i], vScale(curN[i], h))

  result.vertices = move(curV)
  result.uvs = move(curUv)
  result.triangles = move(curT)
  result.normals = recomputeSmoothNormals(result.vertices, result.triangles)

type
  StrainMetric* = object
    ## Change of squared length in the reference tangent plane. A symmetric
    ## tensor has no arbitrary axis sign and can be interpolated at a hit.
    diagonal*:Vec3f
    mixed*:Vec3f  ## xy, yz, zx (symmetric entries, no factor of two).

func scaled(m:StrainMetric,w:float32):StrainMetric {.inline.} =
  StrainMetric(diagonal:vScale(m.diagonal,w),mixed:vScale(m.mixed,w))

func plus(a,b:StrainMetric):StrainMetric {.inline.} =
  StrainMetric(diagonal:vAdd(a.diagonal,b.diagonal),mixed:vAdd(a.mixed,b.mixed))

func interpolateMetric*(a,b,c:StrainMetric,u,v:float32):StrainMetric {.inline.} =
  a.scaled(1-u-v).plus(b.scaled(u)).plus(c.scaled(v))

func directionalStrain*(m:StrainMetric,axis:Vec3f):float32 {.inline.} =
  ## Signed fractional change of length. The extension normal to the
  ## reference plane is identity. A zero direction has no response.
  let norm2=vDot(axis,axis)
  if norm2<=1e-20'f32:return 0
  var change=0'f32
  for i in 0..2:
    change+=axis[i]*(axis[i]*m.diagonal[i]+2*m.mixed[i]*axis[(i+1) mod 3])
  sqrt(max(0'f32,1+change/norm2))-1

func surfaceMetrics*(rest,posed:openArray[Vec3f],faces:openArray[Tri3]):seq[StrainMetric] =
  ## Area-weight each incident triangle in its neutral configuration.
  ## Pull its deformed edge Gram matrix back through the rest dual basis.
  ## This cancels translation and rigid rotation, including out-of-plane
  ## bends. Skip triangles whose reference basis is singular.
  if rest.len!=posed.len:raise newException(ValueError,"Unmatched vertex counts")
  result=newSeq[StrainMetric](rest.len)
  var areas=newSeq[float32](rest.len)
  for i in 0..<rest.len:
    for k in 0..2:
      if not (abs(rest[i][k])<Inf and abs(posed[i][k])<Inf):
        raise newException(ValueError,"Nonfinite surface position")
  for f in faces:
    for i in f:
      if i<0 or i.int>=rest.len:raise newException(ValueError,"Invalid surface index")
    let a=vSub(rest[f[1]],rest[f[0]])
    let b=vSub(rest[f[2]],rest[f[0]])
    let n=vCross(a,b)
    let weight=vLen(n)
    if weight<=1e-6'f32*vLen(a)*vLen(b) or weight<1e-16'f32:continue
    let u=vScale(vCross(b,n),1/(weight*weight))
    let v=vScale(vCross(n,a),1/(weight*weight))
    let c=vSub(posed[f[1]],posed[f[0]])
    let d=vSub(posed[f[2]],posed[f[0]])
    let aa=vDot(c,c)-vDot(a,a)
    let ab=vDot(c,d)-vDot(a,b)
    let bb=vDot(d,d)-vDot(b,b)
    template entry(i,j:int):float32 =
      weight*(aa*u[i]*u[j]+ab*(u[i]*v[j]+v[i]*u[j])+bb*v[i]*v[j])
    var term:StrainMetric
    for k in 0..2:
      term.diagonal[k]=entry(k,k)
      term.mixed[k]=entry(k,(k+1) mod 3)
    for i in f:
      areas[i]+=weight
      result[i]=result[i].plus(term)
  for i in 0..<result.len:
    if areas[i]>0:result[i]=result[i].scaled(1/areas[i])
