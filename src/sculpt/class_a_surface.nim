## Class-A Automotive Surfacing & High-Contrast Reflection Lookdev (`sculpt/class_a_surface`).
##
## Built on top of Pixar-style Catmull-Clark subdivision (`sculpt/subdiv`) and Breakwater
## industrial surfacing (`sculpt/industrial`), this module provides:
## 1. Topological `ControlCage` builders & modifiers for automotive Class-A sheet metal:
##    - `buildPatchGrid` / `addQuadGrid`: C2 quad-grid patch builders with automatic rest-space
##      `varying` so liveries and stripes subdivide smoothly and stay glued to moving panels.
##    - `creaseLoop`: DeRose-Kass-Truong semi-sharp creases along feature lines & wheel-arch lips.
##    - `insetPocket` / `insetQuadRegion`: true topological recessed pocket cuts (bevel walls +
##      recessed floor) for headlights, radiator mouths, hood vents, and C-scoop side intakes.
##    - `extrudeShell`: physical panel thickness + perimeter return flanges for metallic shutlines.
##    - `stitchLoops`, `weldCoincident`, `flipWinding`, `mirrorCageSide`, `subdivToSculptMesh`.
## 2. High-contrast outdoor automotive daylight lookdev eliminating the flat "clay" look:
##    - `automotiveDaylightSky`: cobalt zenith, bright horizon glow, high-contrast sky/cloud
##      reflection ribbons, and dark asphalt lower hemisphere with crisp horizon reflection line.
##    - `addAutomotiveReflectionRig`: overhead reflection `stripSoftbox` banks above roofline.
##    - `markIVClearcoat`: mirror-sharp (`coat = 1.0`, `coatRoughness = 0.018`) Mark IV crimson
##      clearcoat with twin pearl-white Le Mans stripes and bordered lower rocker flank stripe.
##    - `weatheredAsphaltFinish`: sunlit paddock tarmac ground shader with fine mineral aggregate.
import std/[math, sets, tables]
import ./[api, forms, surface, subdiv, industrial]

export subdiv

# ---------------------------------------------------------------------------
# 1. Topological ControlCage Builders & Modifiers
# ---------------------------------------------------------------------------

proc validateGrid(rows: seq[seq[Vec3]]): tuple[nRows, nCols: int] =
  if rows.len < 2:
    raise newException(ValueError, "Patch grid requires at least 2 rows")
  let nCols = rows[0].len
  if nCols < 2:
    raise newException(ValueError, "Patch grid requires at least 2 columns")
  for r in 0 ..< rows.len:
    if rows[r].len != nCols:
      raise newException(ValueError, "Patch grid rows must all have equal column count")
    for c in 0 ..< nCols:
      if not isFinite(rows[r][c]):
        raise newException(ValueError, "Patch grid contains non-finite vertex")
  (rows.len, nCols)

proc creaseLoop*(cage: var ControlCage, verts: openArray[int32],
                 sharpness: float32, closed = false) =
  ## Apply Pixar semi-sharp DeRose-Kass-Truong creases along an ordered vertex loop.
  if not isFinite(sharpness) or sharpness <= 0'f32 or verts.len < 2:
    return
  for i in 0 ..< verts.len - 1:
    if verts[i] != verts[i + 1]:
      cage.setCrease(verts[i], verts[i + 1], sharpness)
  if closed and verts.len >= 3 and verts[^1] != verts[0]:
    cage.setCrease(verts[^1], verts[0], sharpness)

proc addQuadGrid*(cage: var ControlCage, rows: seq[seq[Vec3]],
                  creaseU0 = 0'f32, creaseU1 = 0'f32,
                  creaseV0 = 0'f32, creaseV1 = 0'f32,
                  fillRestVarying = true): seq[seq[int32]] =
  ## Append a clean 2D quad surface grid into `cage` and return its row-major vertex index grid.
  ## Face winding follows `(col tangent) x (row tangent)` pointing outward:
  ## each quad is `[grid[r][c], grid[r][c+1], grid[r+1][c+1], grid[r+1][c]]`.
  let (nRows, nCols) = validateGrid(rows)
  result = newSeq[seq[int32]](nRows)
  let invR = 1'f32 / float32(nRows - 1)
  let invC = 1'f32 / float32(nCols - 1)
  for r in 0 ..< nRows:
    result[r] = newSeq[int32](nCols)
    let v = float32(r) * invR
    for c in 0 ..< nCols:
      let u = float32(c) * invC
      let p = rows[r][c]
      let vr = if fillRestVarying: p else: default(Vec3)
      result[r][c] = cage.addVertex(p, uv = [u, v], varying = vr)

  for r in 0 ..< nRows - 1:
    for c in 0 ..< nCols - 1:
      cage.addQuad(result[r][c], result[r][c + 1], result[r + 1][c + 1], result[r + 1][c])

  if creaseV0 > 0'f32:
    cage.creaseLoop(result[0], creaseV0)
  if creaseV1 > 0'f32:
    cage.creaseLoop(result[nRows - 1], creaseV1)
  if creaseU0 > 0'f32:
    var col0 = newSeq[int32](nRows)
    for r in 0 ..< nRows: col0[r] = result[r][0]
    cage.creaseLoop(col0, creaseU0)
  if creaseU1 > 0'f32:
    var col1 = newSeq[int32](nRows)
    for r in 0 ..< nRows: col1[r] = result[r][nCols - 1]
    cage.creaseLoop(col1, creaseU1)

proc buildPatchGrid*(rows: seq[seq[Vec3]],
                     creaseBorder = false,
                     borderSharpness = 3.0'f32,
                     fillRestVarying = true): ControlCage =
  ## Build a clean quad surface `ControlCage` from a 2D array of 3D control points,
  ## populating rest-space `varying = pos` by default so liveries subdivide with C2 smoothness.
  let sh = if creaseBorder: borderSharpness else: 0'f32
  discard result.addQuadGrid(rows, creaseU0 = sh, creaseU1 = sh,
                             creaseV0 = sh, creaseV1 = sh,
                             fillRestVarying = fillRestVarying)

proc flipWinding*(cage: var ControlCage) =
  ## Reverse face winding across every polygon in `cage` (flips surface normal orientation).
  for fi in 0 ..< cage.faces.len:
    let m = cage.faces[fi].len
    for k in 0 ..< m div 2:
      swap(cage.faces[fi][k], cage.faces[fi][m - 1 - k])

proc mirrorCageSide*(cage: ControlCage, sideSign: float32): ControlCage =
  ## Return `cage` for `sideSign >= 0`, or its exact X-mirrored twin (`-x`) with flipped
  ## winding and mirrored rest-space `varying` for `sideSign < 0`.
  result = cage
  if sideSign >= 0'f32:
    return
  for i in 0 ..< result.vertices.len:
    result.vertices[i][0] = -result.vertices[i][0]
  for i in 0 ..< result.varying.len:
    result.varying[i][0] = -result.varying[i][0]
  result.flipWinding()

proc mirrorCageXRest*(half: ControlCage, weldEps = 1e-4'f32): ControlCage =
  ## Mirror a right-half (`x >= 0`) control cage across X=0 via `mirrorCageX`, AND
  ## update rest-space `varying = vertices` so signed X coordinates stay symmetric across
  ## the midline (`x = 0`) during Catmull-Clark subdivision (keeping center pinstripes razor-sharp!).
  result = mirrorCageX(half, weldEps = weldEps)
  result.varying = result.vertices

proc stitchLoops*(cage: var ControlCage, loopA, loopB: openArray[int32],
                  creaseA = 0'f32, creaseB = 0'f32, closed = false) =
  ## Connect two equal-length vertex loops with quad strips `[A[i], A[i+1], B[i+1], B[i]]`.
  if loopA.len != loopB.len or loopA.len < 2:
    raise newException(ValueError, "stitchLoops requires two equal-length loops of length >= 2")
  let n = loopA.len
  let limit = if closed: n else: n - 1
  for i in 0 ..< limit:
    let j = (i + 1) mod n
    cage.addQuad(loopA[i], loopA[j], loopB[j], loopB[i])
  if creaseA > 0'f32:
    cage.creaseLoop(loopA, creaseA, closed = closed)
  if creaseB > 0'f32:
    cage.creaseLoop(loopB, creaseB, closed = closed)

proc weldCoincident*(cage: ControlCage, eps = 1e-4'f32): ControlCage =
  ## Weld coincident vertices within `eps` metres so stitched patches share topological edges
  ## across Catmull-Clark subdivision, preserving creases and rest-space varying channels.
  if eps <= 0'f32 or not isFinite(eps):
    raise newException(ValueError, "weldCoincident requires positive finite eps")
  let nv = cage.vertices.len
  let hasUv = cage.uv.len == nv
  let hasVar = cage.varying.len == nv
  let invCell = 1'f32 / eps
  var grid = initTable[(int32, int32, int32), seq[int32]]()
  var remap = newSeq[int32](nv)
  let eps2 = eps * eps

  for i in 0 ..< nv:
    let p = cage.vertices[i]
    let cx = int32(floor(p[0] * invCell))
    let cy = int32(floor(p[1] * invCell))
    let cz = int32(floor(p[2] * invCell))
    var found = -1'i32
    for dx in -1'i32 .. 1'i32:
      if found >= 0: break
      for dy in -1'i32 .. 1'i32:
        if found >= 0: break
        for dz in -1'i32 .. 1'i32:
          let key = (cx + dx, cy + dy, cz + dz)
          if key in grid:
            for cand in grid[key]:
              let d = result.vertices[cand] - p
              if dot(d, d) <= eps2:
                found = cand
                break
            if found >= 0: break
    if found >= 0:
      remap[i] = found
    else:
      let ni = int32(result.vertices.len)
      remap[i] = ni
      result.vertices.add p
      if hasUv: result.uv.add cage.uv[i]
      if hasVar: result.varying.add cage.varying[i]
      let key = (cx, cy, cz)
      grid.mgetOrPut(key, @[]).add ni

  for f in cage.faces:
    var nf = newSeqOfCap[int32](f.len)
    for vi in f:
      let r = remap[vi]
      if nf.len == 0 or nf[^1] != r:
        nf.add r
    while nf.len > 1 and nf[^1] == nf[0]:
      discard nf.pop()
    if nf.len >= 3:
      result.faces.add nf

  for ek, sh in cage.creases:
    let a = remap[ek.a]
    let b = remap[ek.b]
    if a != b:
      let nk = edgeKey(a, b)
      let prev = result.creases.getOrDefault(nk, 0'f32)
      if sh > prev:
        result.creases[nk] = sh

proc insetPocket*(cage: var ControlCage, faceIdx: int,
                  insetRatio = 0.16'f32,
                  recessVec = vec3(0, 0, 0),
                  rimSharpness = 2.8'f32,
                  floorSharpness = 2.0'f32): int32 =
  ## Cut a true topological recessed pocket into face `faceIdx`, replacing it with the
  ## recessed floor face and appending `m` bevel/wall quads connecting rim to floor.
  ## Returns the floor face index (`int32(faceIdx)`) for chained extrusions or detailing.
  if faceIdx < 0 or faceIdx >= cage.faces.len:
    raise newException(ValueError, "insetPocket faceIdx out of range")
  if not (isFinite(insetRatio) and insetRatio > 0.005'f32 and insetRatio < 0.95'f32):
    raise newException(ValueError, "insetPocket requires insetRatio in (0.005, 0.95)")
  if not isFinite(recessVec):
    raise newException(ValueError, "insetPocket requires finite recessVec")

  let origFace = cage.faces[faceIdx]
  let m = origFace.len
  if m < 3:
    raise newException(ValueError, "insetPocket requires a polygon with at least 3 vertices")

  let hasUv = cage.uv.len == cage.vertices.len
  let hasVar = cage.varying.len == cage.vertices.len
  let invM = 1'f32 / float32(m)

  var cPos, cVar: Vec3
  var cUv: array[2, float32]
  for vi in origFace:
    cPos = cPos + cage.vertices[vi]
    if hasUv:
      cUv[0] += cage.uv[vi][0]
      cUv[1] += cage.uv[vi][1]
    if hasVar:
      cVar = cVar + cage.varying[vi]
  cPos = cPos * invM
  cUv = [cUv[0] * invM, cUv[1] * invM]
  cVar = cVar * invM

  var innerVerts = newSeq[int32](m)
  for k in 0 ..< m:
    let vi = origFace[k]
    let p = cage.vertices[vi]
    let np = p + (cPos - p) * insetRatio + recessVec
    let nuv =
      if hasUv:
        [cage.uv[vi][0] + (cUv[0] - cage.uv[vi][0]) * insetRatio,
         cage.uv[vi][1] + (cUv[1] - cage.uv[vi][1]) * insetRatio]
      else:
        [0.5'f32, 0.5'f32]
    let nvar =
      if hasVar:
        cage.varying[vi] + (cVar - cage.varying[vi]) * insetRatio + recessVec
      else:
        default(Vec3)
    innerVerts[k] = cage.addVertex(np, uv = nuv, varying = nvar)

  # Replace faceIdx with recessed floor face so caller can chain pockets cleanly
  cage.faces[faceIdx] = innerVerts

  # Append m bevel/wall quads preserving outward manifold winding
  for k in 0 ..< m:
    let kn = (k + 1) mod m
    let a = origFace[k]
    let b = origFace[kn]
    let wa = innerVerts[k]
    let wb = innerVerts[kn]
    cage.addQuad(a, b, wb, wa)
    if rimSharpness > 0'f32:
      cage.setCrease(a, b, rimSharpness)
    if floorSharpness > 0'f32:
      cage.setCrease(wa, wb, floorSharpness)

  int32(faceIdx)

proc insetQuadRegion*(cage: var ControlCage, faceIndices: openArray[int],
                      insetRatio = 0.16'f32,
                      recessVec = vec3(0, 0, 0),
                      rimSharpness = 2.8'f32,
                      floorSharpness = 2.0'f32): seq[int32] =
  ## Cut a single unified topological recessed pocket across a connected patch of faces
  ## (no internal divider walls!). Replaces each face in `faceIndices` with its recessed
  ## floor face, appends perimeter bevel walls, and returns the recessed floor face indices.
  if faceIndices.len == 0:
    return @[]
  if faceIndices.len == 1:
    return @[cage.insetPocket(faceIndices[0], insetRatio, recessVec, rimSharpness, floorSharpness)]
  if not (isFinite(insetRatio) and insetRatio > 0.005'f32 and insetRatio < 0.95'f32):
    raise newException(ValueError, "insetQuadRegion requires insetRatio in (0.005, 0.95)")
  if not isFinite(recessVec):
    raise newException(ValueError, "insetQuadRegion requires finite recessVec")

  let hasUv = cage.uv.len == cage.vertices.len
  let hasVar = cage.varying.len == cage.vertices.len

  var dirEdges = initHashSet[(int32, int32)]()
  var vertTargetSum = initTable[int32, Vec3]()
  var vertUvSum = initTable[int32, array[2, float32]]()
  var vertVarSum = initTable[int32, Vec3]()
  var vertCount = initTable[int32, int]()
  var regionVerts = initHashSet[int32]()

  for fi in faceIndices:
    if fi < 0 or fi >= cage.faces.len:
      raise newException(ValueError, "insetQuadRegion face index out of range")
    let f = cage.faces[fi]
    let invM = 1'f32 / float32(f.len)
    var cPos, cVar: Vec3
    var cUv: array[2, float32]
    for vi in f:
      cPos = cPos + cage.vertices[vi]
      if hasUv:
        cUv[0] += cage.uv[vi][0]
        cUv[1] += cage.uv[vi][1]
      if hasVar:
        cVar = cVar + cage.varying[vi]
    cPos = cPos * invM
    cUv = [cUv[0] * invM, cUv[1] * invM]
    cVar = cVar * invM
    for k in 0 ..< f.len:
      let a = f[k]
      let b = f[(k + 1) mod f.len]
      dirEdges.incl((a, b))
      regionVerts.incl(a)
      vertTargetSum[a] = vertTargetSum.getOrDefault(a) + cPos
      let prevUv = vertUvSum.getOrDefault(a)
      vertUvSum[a] = [prevUv[0] + cUv[0], prevUv[1] + cUv[1]]
      vertVarSum[a] = vertVarSum.getOrDefault(a) + cVar
      vertCount[a] = vertCount.getOrDefault(a) + 1

  var boundaryEdges: seq[(int32, int32)]
  var boundaryVerts = initHashSet[int32]()
  for e in dirEdges:
    if (e[1], e[0]) notin dirEdges:
      boundaryEdges.add e
      boundaryVerts.incl e[0]
      boundaryVerts.incl e[1]

  var vMap = initTable[int32, int32]()
  for vi in regionVerts:
    let p = cage.vertices[vi]
    let uv0 = if hasUv: cage.uv[vi] else: [0.5'f32, 0.5'f32]
    let vr0 = if hasVar: cage.varying[vi] else: default(Vec3)
    if vi in boundaryVerts:
      let invC = 1'f32 / float32(vertCount[vi])
      let tgt = vertTargetSum[vi] * invC
      let uvT = [vertUvSum[vi][0] * invC, vertUvSum[vi][1] * invC]
      let vrT = vertVarSum[vi] * invC
      let np = p + (tgt - p) * insetRatio + recessVec
      let nuv = [uv0[0] + (uvT[0] - uv0[0]) * insetRatio,
                 uv0[1] + (uvT[1] - uv0[1]) * insetRatio]
      let nvar = if hasVar: vr0 + (vrT - vr0) * insetRatio + recessVec else: default(Vec3)
      vMap[vi] = cage.addVertex(np, uv = nuv, varying = nvar)
    else:
      let np = p + recessVec
      let nvar = if hasVar: vr0 + recessVec else: default(Vec3)
      vMap[vi] = cage.addVertex(np, uv = uv0, varying = nvar)

  result = newSeqOfCap[int32](faceIndices.len)
  for fi in faceIndices:
    let oldF = cage.faces[fi]
    var newF = newSeq[int32](oldF.len)
    for k in 0 ..< oldF.len:
      newF[k] = vMap[oldF[k]]
    cage.faces[fi] = newF
    result.add int32(fi)

  for e in boundaryEdges:
    let a = e[0]
    let b = e[1]
    let wa = vMap[a]
    let wb = vMap[b]
    cage.addQuad(a, b, wb, wa)
    if rimSharpness > 0'f32:
      cage.setCrease(a, b, rimSharpness)
    if floorSharpness > 0'f32:
      cage.setCrease(wa, wb, floorSharpness)

proc extrudeShell*(cage: ControlCage,
                   thickness = 0.016'f32,
                   rimSharpness = 3.2'f32): ControlCage =
  ## Solidify an open sheet-metal `ControlCage` with true physical panel thickness
  ## (offset backface + manifold perimeter return flanges) so shutlines catch crisp
  ## metallic edge highlights rather than paper-thin silhouettes.
  if not (isFinite(thickness) and thickness > 0'f32):
    raise newException(ValueError, "extrudeShell requires positive finite thickness")
  let nv = cage.vertices.len
  if nv < 3 or cage.faces.len == 0:
    raise newException(ValueError, "extrudeShell requires non-empty cage")

  let hasUv = cage.uv.len == nv
  let hasVar = cage.varying.len == nv

  # Compute area-weighted vertex normals on the input control cage
  var normAcc = newSeq[Vec3](nv)
  var edgeCounts = initTable[EdgeKey, int]()
  var directedEdges: seq[(int32, int32)]
  for f in cage.faces:
    let m = f.len
    if m < 3: continue
    let p0 = cage.vertices[f[0]]
    for k in 1 ..< m - 1:
      let n = cross(cage.vertices[f[k]] - p0, cage.vertices[f[k + 1]] - p0)
      normAcc[f[0]] = normAcc[f[0]] + n
      normAcc[f[k]] = normAcc[f[k]] + n
      normAcc[f[k + 1]] = normAcc[f[k + 1]] + n
    for k in 0 ..< m:
      let a = f[k]
      let b = f[(k + 1) mod m]
      let ek = edgeKey(a, b)
      edgeCounts[ek] = edgeCounts.getOrDefault(ek) + 1
      directedEdges.add (a, b)

  result.vertices = newSeq[Vec3](nv * 2)
  if hasUv: result.uv = newSeq[array[2, float32]](nv * 2)
  if hasVar: result.varying = newSeq[Vec3](nv * 2)

  for i in 0 ..< nv:
    let p = cage.vertices[i]
    let l = length(normAcc[i])
    let n = if l > 1e-12'f32: normAcc[i] * (1'f32 / l) else: vec3(0, 1, 0)
    result.vertices[i] = p
    result.vertices[nv + i] = p - n * thickness
    if hasUv:
      result.uv[i] = cage.uv[i]
      result.uv[nv + i] = cage.uv[i]
    if hasVar:
      result.varying[i] = cage.varying[i]
      result.varying[nv + i] = cage.varying[i]

  # Front faces & reversed back faces
  let off = int32(nv)
  for f in cage.faces:
    result.faces.add f
    var bf = newSeq[int32](f.len)
    for k in 0 ..< f.len:
      bf[k] = off + f[f.len - 1 - k]
    result.faces.add bf

  # Copy interior/feature creases to both front and back skins
  for ek, sh in cage.creases:
    result.creases[ek] = sh
    result.creases[edgeKey(ek.a + off, ek.b + off)] = sh

  # Add manifold perimeter return-flange quads along all open boundary edges
  for de in directedEdges:
    let a = de[0]
    let b = de[1]
    if edgeCounts.getOrDefault(edgeKey(a, b)) == 1:
      result.addQuad(b, a, a + off, b + off)
      if rimSharpness > 0'f32:
        result.setCrease(a, b, rimSharpness)
        result.setCrease(a + off, b + off, rimSharpness)

proc subdivToSculptMesh*(cage: ControlCage,
                         levels = 2,
                         preserveRestVarying = true): Mesh =
  ## Subdivide `cage` using Pixar Catmull-Clark (`levels` passes), ensuring rest-space
  ## `varying` is populated and smooth outward normals pass `Mesh.validate()`.
  var c = cage
  if preserveRestVarying and c.varying.len != c.vertices.len:
    c.varying = c.vertices
  result = toMesh(c, levels = levels)
  result.validate()

# ---------------------------------------------------------------------------
# 2. High-Contrast Automotive Reflection Lookdev & Clearcoat Shaders
# ---------------------------------------------------------------------------

proc automotiveDaylightSky*(eye: Point[World], ray: Direction[World],
                            tick: Tick): Vec3 {.nimcall, gcsafe, raises: [].} =
  ## High-contrast outdoor daylight sky dome tuned specifically for automotive clearcoat:
  ## - Deep cobalt zenith (`y -> 1`) transitioning to a crisp luminous sunlit horizon
  ## - Broad sunlit circumsolar glow + high-contrast bright cloud/sky reflection ribbons
  ##   in the mid-upper hemisphere so curved fenders catch unmistakable liquid-mirror highlights
  ## - Crisp horizon contrast step into a dark asphalt lower hemisphere (`y < 0`) so lower
  ##   body concavities show rich dark tonal separation instead of washed-out clay!
  discard eye
  discard tick
  let d = ray.rawVec3
  let dy = d[1]

  # Lower hemisphere: crisp horizon haze transitioning into dark tarmac ground bounce
  if dy < 0'f32:
    let g = clamp(-dy * 6.5'f32, 0'f32, 1'f32)
    let nearHoriz = vec3(0.46'f32, 0.50'f32, 0.56'f32)
    let deepAsphalt = vec3(0.032'f32, 0.036'f32, 0.042'f32)
    return lerp(nearHoriz, deepAsphalt, pow(g, 0.45'f32))

  # Upper hemisphere: luminous horizon -> crisp cerulean mid-sky -> deep cobalt zenith
  let tZenith = pow(clamp(dy, 0'f32, 1'f32), 0.48'f32)
  let horizonCol = vec3(1.52'f32, 1.58'f32, 1.70'f32)
  let midSkyCol = vec3(0.32'f32, 0.58'f32, 1.08'f32)
  let zenithCol = vec3(0.06'f32, 0.18'f32, 0.54'f32)
  var col =
    if tZenith < 0.45'f32:
      lerp(horizonCol, midSkyCol, tZenith / 0.45'f32)
    else:
      lerp(midSkyCol, zenithCol, (tZenith - 0.45'f32) / 0.55'f32)

  # Crisp narrow horizon gleam band right above y = 0 (creates iconic side-flank reflection line)
  let horizGleam = exp(-dy * 18.0'f32) * 0.65'f32
  col = col + vec3(1.05'f32, 1.02'f32, 0.96'f32) * horizGleam

  # High-contrast sunlit cloud reflection ribbons in mid-upper sky (no raw sun disc!)
  let az = arctan2(d[2], d[0])
  let cloudWave1 = 0.5'f32 + 0.5'f32 * sin(az * 2.0'f32 + 0.6'f32) * cos(dy * 9.5'f32 - 2.2'f32)
  let cloudBand1 = smoothstep(0.18'f32, 0.34'f32, dy) * (1'f32 - smoothstep(0.46'f32, 0.64'f32, dy))
  let cloud1 = smoothstep(0.56'f32, 0.88'f32, cloudWave1) * cloudBand1
  col = col + vec3(1.45'f32, 1.48'f32, 1.54'f32) * cloud1

  # Broad atmospheric warm glow in sunward sky quadrant (sun sits ~az=38 deg, elev=30 deg)
  const sunRef = vec3(0.6202'f32, 0.4802'f32, 0.6202'f32)
  let sunCos = max(dot(d, sunRef), 0'f32)
  let mieGlow = pow(sunCos, 6.0'f32) * 0.65'f32 + pow(sunCos, 24.0'f32) * 0.85'f32
  col = col + vec3(1.25'f32, 1.08'f32, 0.86'f32) * mieGlow
  col

proc addAutomotiveReflectionRig*(art: var Sculpture, site: Mount,
                                 center = vec3(0, 0, 0)) =
  ## Add high overhead studio reflection `stripSoftbox` banks positioned cleanly above
  ## the car roofline (`y = 4.6 m+`) so curved fenders, hood, roof, and rear haunches
  ## catch sweeping liquid-mirror specular ribbons without obstructing low camera angles.
  let rig = site.child("auto_reflection_rig", moveBy(center[0], center[1], center[2]))
  # Primary long overhead reflection bank running fore-to-aft above the car centerline
  art.stripSoftbox(
    rig, "overhead_spine_bank",
    moveBy(0.35'f32, 4.85'f32, 0.0'f32) * pitch(radians(float32(PI) * 0.5'f32)),
    width = 1.65'f32, height = 6.4'f32,
    radiance = vec3(6.8'f32, 6.9'f32, 7.2'f32),
    blades = 2, gap = 0.22'f32)
  # High starboard shoulder reflection strip tilted at 40 deg to carve crisp fender/haunch highlights
  art.stripSoftbox(
    rig, "shoulder_ribbon_r",
    moveBy(4.2'f32, 4.15'f32, 0.15'f32) *
      yaw(radians(-float32(PI) * 0.5'f32)) *
      pitch(radians(0.68'f32)),
    width = 6.2'f32, height = 0.85'f32,
    radiance = vec3(4.2'f32, 4.35'f32, 4.6'f32),
    blades = 2, gap = 0.18'f32)
  # Subtle cool rim strip on opposite high flank so rear 3/4 and side profiles sparkle cleanly
  art.stripSoftbox(
    rig, "shoulder_ribbon_l",
    moveBy(-4.4'f32, 4.35'f32, -0.20'f32) *
      yaw(radians(float32(PI) * 0.5'f32)) *
      pitch(radians(0.72'f32)),
    width = 5.8'f32, height = 0.72'f32,
    radiance = vec3(2.8'f32, 3.1'f32, 3.6'f32),
    blades = 1, gap = 0.0'f32)

dualSurface markIVClearcoatDual:
  let stripeW = deepRed
  let gapW = deepGreen
  let rockerMax = deepBlue
  let flake = noise(310 * x, 310 * y, 310 * z)
  let peel = noise(22 * x, 24 * y, 21 * z)
  let ax = abs(x)
  let halfGap = gapW * 0.5
  let innerE = ease(halfGap - 0.0014, halfGap + 0.0014, ax)
  let outerE = 1.0 - ease(halfGap + stripeW - 0.0014, halfGap + stripeW + 0.0014, ax)
  # Center twin Le Mans stripes run down the front chin (`y > 0.125`), across hood/roof/clamshell,
  # and stop cleanly above the solid-red rear bumper (`z < -2.08` & `y < 0.58`)
  let aboveChin = ease(0.122, 0.136, y)
  let rearBumperMask = (1.0 - ease(-2.14, -1.96, z)) * (1.0 - ease(0.56, 0.64, y))
  let centerStripe = innerE * outerE * aboveChin * (1.0 - rearBumperMask)
  # Authentic Ford GT lower rocker flank stripe: main white band + upper & lower thin pinstripes
  let onFlank = ease(0.76, 0.83, ax)
  let betweenAxles = 1.0 - ease(0.77, 0.81, abs(z))
  let rockerOn = ease(0.17, 0.18, rockerMax)
  let mainBand = ease(0.172, 0.177, y) * (1.0 - ease(rockerMax - 0.0025, rockerMax + 0.0025, y))
  let lowerPin = ease(0.152, 0.155, y) * (1.0 - ease(0.161, 0.164, y))
  let upperPin = ease(rockerMax + 0.009, rockerMax + 0.012, y) * (1.0 - ease(rockerMax + 0.019, rockerMax + 0.022, y))
  let sideStripe = onFlank * betweenAxles * clamp(mainBand + lowerPin + upperPin, 0.0, 1.0) * rockerOn
  let whiteMask = clamp(centerStripe + sideStripe, 0.0, 1.0)
  let paintGain = 0.96 + 0.055 * flake + 0.014 * peel
  red = (red * paintGain) * (1.0 - whiteMask) + 0.88 * whiteMask
  green = (green * paintGain) * (1.0 - whiteMask) + 0.88 * whiteMask
  blue = (blue * paintGain) * (1.0 - whiteMask) + 0.86 * whiteMask
  metal = metal * (1.0 - whiteMask * 0.82)
  roughness = clamp(roughness + 0.012 * flake - 0.018 * whiteMask, 0.08, 0.22)
  coat = 1.0
  coatRoughness = clamp(0.018 + 0.004 * peel, 0.012, 0.032)
  # Optional road film, rubber flecks and longitudinal scuffs in rest space.
  let dust = (1.0-ease(0.12,0.67,y))*(0.72+0.29*noise(13*x,67*y,9*z))
  let spray = noise(113*x,212*y,85*z)+0.36*noise(32*x,33*y,19*z)
  let grit = ease(0.51,0.74,spray)
  let score = ease(0.58,0.82,noise(56*x,490*y,13*z)+0.18*flake)
  let wear = clamp(param0*(dust*(0.12+0.74*grit+0.42*score)+0.23*score),0,0.86)
  red = red*(1-wear)+0.071*wear
  green = green*(1-wear)+0.055*wear
  blue = blue*(1-wear)+0.037*wear
  coat = coat*(1-wear)
  coatRoughness = coatRoughness+wear*0.42
  roughness = roughness+wear*0.34
  # What a fight leaves, by param1. Marks do not fade in: they start small where it is hit
  # first, at the corners, and spread. Scrapes go through to primer and then steel.
  let corner = max(max(ease(0.78, 0.99, ax), ease(0.98, 1.10, y)), ease(1.95, 2.35, abs(z)))
  let bend = 0.5*noise(5*x, 6*y, 4*z+2.7)
  let where = 0.55*noise(1.7*x+3.1, 2.3*y, 1.3*z)+0.34*noise(6.1*x, 7.3*y, 4.7*z+1.9)+0.44*corner-0.20-0.62*(1.0-param1)
  let struck = ease(0.02, 0.46, where)*ease(0.0, 0.04, param1)
  let line = noise(31*x, 290*y+70*x+9*bend, 2.6*z+bend)+0.5*noise(83*x, 760*y+40*z, 7*z)
  let flakes = noise(41*x+bend, 47*y, 38*z)+0.5*noise(137*x, 151*y, 129*z)
  let raw = clamp(max(ease(0.56, 0.80, line+0.16*struck), ease(0.70, 0.84, flakes+0.16*struck))*struck, 0.0, 1.0)
  let bared = ease(0.45, 0.80, raw)
  let undercoat = raw*(1.0-bared)
  let settled = 0.5+0.5*noise(2.9*x, 3.7*y+1.3, 2.3*z)+0.22*noise(17*x, 19*y, 13*z)+0.25*noise(3*x, 9*y, 140*z)*struck
  let film = clamp(param1*(0.10+0.42*settled+0.12*(1.0-ease(0.2, 0.8, y))), 0.0, 0.55)
  # And paint off whatever it went through, dragged back from the nose.
  let rubbed = param2*ease(1.55, 2.15, z)*ease(0.10, 0.44, noise(9*x, 74*y+6*x, 1.9*z)+0.4*noise(2.6*x, 3.4*y, 2.2*z))*(1.0-bared)
  red = mix(mix(mix(red, 0.23, undercoat), 0.40, bared), 0.24, 0.72*rubbed)
  green = mix(mix(mix(green, 0.23, undercoat), 0.39, bared), 0.018, 0.72*rubbed)
  blue = mix(mix(mix(blue, 0.22, undercoat), 0.37, bared), 0.012, 0.72*rubbed)
  red = mix(red, 0.150, film)
  green = mix(green, 0.134, film)
  blue = mix(blue, 0.112, film)
  metal = mix(metal, 0.88, bared)*(1.0-0.8*undercoat)*(1.0-film)
  roughness = mix(mix(roughness, 0.62, undercoat), 0.34, bared)+0.42*film
  coat = coat*(1.0-raw)*(1.0-0.78*rubbed)*(1.0-film)
  coatRoughness = coatRoughness+0.30*film+0.05*param1
  deepRed = 0.0
  deepGreen = 0.0
  deepBlue = 0.0

proc markIVClearcoatHost(p: ShadingPoint, r: var SurfaceResponse) {.nimcall, gcsafe, raises: [].} =
  var pt = p
  if dot(p.varying, p.varying) > 1e-12'f32:
    pt.local = Point[Local](p.varying)
  markIVClearcoatDual.host(pt, r)

const markIVClearcoatProgram* = SurfaceProgram(
  host: markIVClearcoatHost,
  glsl: markIVClearcoatDual.glsl,
  independentOfUV: true,
)

func markIVClearcoat*(stripeHalfWidth = 0.145'f32,
                      stripeGap = 0.045'f32,
                      rockerYMax = 0.24'f32,
                      roadWear = 0'f32, battle = 0'f32, rubbed = 0'f32): Finish =
  ## True automotive Mark IV clearcoat crimson (`vec3(0.26, 0.014, 0.008)`,
  ## mirror-sharp `coat = 1.0`, `coatRoughness = 0.018`) with razor-sharp twin
  ## pearl-white Le Mans center stripes and authentic pin-bordered white rocker stripe.
  ## Increase roadWear from 0 to 1 for rest-space grime, rubber and scratches. `battle`, 0 to
  ## 1, is what a fight leaves: scrapes to bare metal, dull lacquer and dust, all fixed to the
  ## panels. Raise it at each blow, see `scarred`. `rubbed` is red paint from what the nose
  ## went through.
  if not (roadWear in 0'f32..1'f32):
    raise newException(ValueError, "roadWear must be between zero and one")
  if stripeHalfWidth < 0'f32 or stripeGap < 0'f32 or rockerYMax < 0'f32:
    raise newException(ValueError, "markIVClearcoat requires nonnegative stripe parameters")
  result = enamel(
    vec3(0.26'f32, 0.014'f32, 0.008'f32),
    metal = 0.24'f32,
    roughness = 0.14'f32,
    coat = 1.0'f32,
    coatRoughness = 0.018'f32,
    sss = 0'f32,
    sssRadius = vec3(stripeHalfWidth, stripeGap, rockerYMax),
  ).withSurface(markIVClearcoatProgram)
  result.params[0] = roadWear
  result.params[1] = clamp(battle, 0'f32, 1'f32)
  result.params[2] = clamp(rubbed, 0'f32, 1'f32)

func scarred*(paint: Finish, battle: float32, rubbed = 0'f32): Finish =
  ## The same Mark IV paint this far into a fight. Other finishes come back as they were.
  result = paint
  if paint.program.glsl == markIVClearcoatProgram.glsl:
    result.params[1] = clamp(battle, 0'f32, 1'f32)
    result.params[2] = clamp(rubbed, 0'f32, 1'f32)

dualSurface weatheredAsphaltDual:
  let broad = noise(0.32 * x, 0.32 * y, 0.32 * z) + 0.45 * noise(1.1 * x, 1.1 * y, 1.1 * z)
  let grit = noise(28 * x, 28 * y, 28 * z) + 0.5 * noise(84 * x, 84 * y, 84 * z)
  let sparkle = ease(0.72, 0.96, noise(190 * x, 190 * y, 190 * z))
  let wear = ease(-0.2, 0.75, broad)
  let shade = 0.72 + 0.28 * wear + 0.14 * grit
  red = clamp(red * shade + 0.045 * sparkle, 0.02, 0.45)
  green = clamp(green * shade + 0.045 * sparkle, 0.02, 0.45)
  blue = clamp(blue * shade + 0.048 * sparkle, 0.02, 0.48)
  roughness = clamp(0.72 - 0.18 * wear + 0.12 * grit - 0.20 * sparkle, 0.36, 0.92)
  coat = 0.14 * sparkle
  coatRoughness = 0.28

func weatheredAsphaltFinish*(): Finish =
  ## Sunlit weathered paddock asphalt tarmac with subtle aggregate sparkle and tonal wear.
  enamel(
    vec3(0.082'f32, 0.086'f32, 0.092'f32),
    metal = 0.02'f32,
    roughness = 0.76'f32,
  ).withSurface(weatheredAsphaltDual)
