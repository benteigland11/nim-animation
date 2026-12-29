## Micro-Scale Photorealistic Object & Horological Craft Engine (`sculpt/precision_craft`).
##
## Bridges the final gap between "good CG prop" and "indistinguishable studio macro
## photograph" by providing true 3D micro-machining, optical glass thickness,
## articulated hardware, and stitched tactile craft primitives:
##
## - `diamondKnurlMesh`: true 3D cross-hatch diamond-pyramid knurling catching
##   hundreds of individual micro-specular glints on knobs, barrels, and bezels
## - `threadedShaftMesh`: true 3D 60-degree helical V-profile screw threads
## - `slottedScrewMesh` / `addScrewRing`: precision domed/cheese-head watchmaker
##   screws with true recessed 3D screwdriver slots rotated naturally per screw
## - `domedCrystalMesh` / `biConvexLensMesh`: solid double-sided optical glass
##   crystals & magnifying lenses with real wall thickness for accurate Snell
##   refraction and hero-wavelength dispersion
## - `addKnuckleHinge`: interlocking multi-knuckle machined hinge with recessed
##   steel pin, domed end caps, and articulated opening angle
## - `watchHandMesh`: faceted Breguet / lance horological hands with beveled
##   central spine ridge and counterweight tail
## - `addJewelBearing`: gold chaton cup + translucent crimson ruby bearing + pivot
## - `brazedCollarMesh`: concave cavetto weld/braze fillet bridging part joints
## - `addStitchedLeatherStrap`: curved saddle-leather strap with beveled edges
##   and individual 3D waxed-linen stitch loops along both margins
## - `dialDiscWithWindowMesh`: flat planar dial with optional true geometric
##   open-heart cutaway aperture and exact `[0..1]` UV mapping for `letterpress`
import std/math
import ./[api, forms, architecture, asset_craft, gearwork, letterpress]
import ../../cg/modeling_moulding_profile_nim/src/moulding_profile_lib as mp
export api, forms, architecture, asset_craft, gearwork, letterpress

# ---------------------------------------------------------------------------
# Internal Deterministic Helpers
# ---------------------------------------------------------------------------
func pcHashU32(a, b, seed: uint32): uint32 {.inline.} =
  var h = a * 0x27d4eb2d'u32 xor b * 0x165667b1'u32 xor (seed * 0x9e3779b9'u32)
  h = (h xor (h shr 16)) * 0x7feb352d'u32
  h = (h xor (h shr 15)) * 0x846ca68b'u32
  h xor (h shr 16)

func pcHashF(i, salt: int, seed: uint32): float32 {.inline.} =
  float32(pcHashU32(uint32(i + 13), uint32(salt + 29), seed) shr 8) * (1'f32 / 16777216'f32)

func pcSmoothstep(e0, e1, x: float32): float32 {.inline.} =
  let t = clamp((x - e0) / max(e1 - e0, 1e-6'f32), 0'f32, 1'f32)
  t * t * (3'f32 - 2'f32 * t)

func triWave(x: float32): float32 {.inline.} =
  ## Crisp 0..1 triangle wave with period 1.0 (0 at integers, 1 at half-integers).
  let f = x - floor(x)
  1.0'f32 - abs(2.0'f32 * f - 1.0'f32)

proc recomputeSmoothNormals(m: Mesh) =
  ## Area-weighted smooth vertex normal recomputation for deformed parametric grids.
  var acc = newSeq[Vec3](m.vertices.len)
  for tri in m.triangles:
    let a = m.vertices[tri[0]].rawVec3
    let b = m.vertices[tri[1]].rawVec3
    let c = m.vertices[tri[2]].rawVec3
    let fn = cross(b - a, c - a)
    acc[tri[0]] = acc[tri[0]] + fn
    acc[tri[1]] = acc[tri[1]] + fn
    acc[tri[2]] = acc[tri[2]] + fn
  m.normals.setLen(m.vertices.len)
  for i, n in acc:
    let l = length(n)
    m.normals[i] = if l > 1e-8'f32: Normal[Local](n * (1.0'f32 / l)) else: Normal[Local](vec3(0, 1, 0))

proc addTriFlat(m: Mesh, a, b, c: Vec3) =
  let n = cross(b - a, c - a)
  let l = length(n)
  if l < 1e-12'f32 or not isFinite(l): return
  let nrm = Normal[Local](n * (1.0'f32 / l))
  let base = int32(m.vertices.len)
  for p in [a, b, c]:
    m.vertices.add localPoint(p[0], p[1], p[2])
    m.normals.add nrm
    m.uv.add [p[0], p[2]]
  m.triangles.add [base, base + 1, base + 2]

proc addQuadFlat(m: Mesh, a, b, c, d: Vec3) =
  m.addTriFlat(a, b, c)
  m.addTriFlat(a, c, d)

# ---------------------------------------------------------------------------
# 1. True 3D Diamond Cross-Hatch Knurling (`diamondKnurlMesh`)
# ---------------------------------------------------------------------------
proc diamondKnurlMesh*(radius, height: float32, knurlDepth = 0.0012'f32,
                       pitchCount = 32, rows = 8,
                       bevel = 0.0015'f32, bore = 0.0'f32): Mesh =
  ## Solid or hollow machined cylinder (`y = 0 .. height`) featuring true 3D raised
  ## cross-hatch diamond-pyramid knurling flanked by crisp chamfered shoulders!
  let nCols = max(48, pitchCount * 4)
  let nRows = max(16, rows * 4)
  let innerR = clamp(bore, 0.0'f32, radius - knurlDepth - 0.0008'f32)
  let bev = min(bevel, height * 0.20'f32)
  let pitchF = float32(max(8, pitchCount))
  let rowF = float32(max(2, rows))
  let twoPi = float32(2.0 * PI)

  # Build the knurled cylindrical jacket with explicit faceted diamond vertices
  # so every micro-pyramid catches crisp specular glints without mushy smoothing!
  result = Mesh()
  var grid = newSeq[seq[Vec3]](nRows + 1)
  for r in 0..nRows:
    let v = float32(r) / float32(nRows)
    let y = v * height
    # Smooth chamfer taper at top and bottom margins
    let marginLo = pcSmoothstep(0.0'f32, bev / max(height, 1e-5'f32), v)
    let marginHi = pcSmoothstep(0.0'f32, bev / max(height, 1e-5'f32), 1.0'f32 - v)
    let knurlEnv = pcSmoothstep(bev / max(height, 1e-5'f32), (bev * 1.8'f32) / max(height, 1e-5'f32), v) *
                   pcSmoothstep(bev / max(height, 1e-5'f32), (bev * 1.8'f32) / max(height, 1e-5'f32), 1.0'f32 - v)
    let shoulderR = radius - (1.0'f32 - min(marginLo, marginHi)) * min(bev * 0.85'f32, radius * 0.15'f32)

    grid[r] = newSeq[Vec3](nCols + 1)
    for c in 0..nCols:
      let u = float32(c) / float32(nCols)
      let th = u * twoPi
      # Cross-helical 45-degree diamond lattice: crisp raised pyramid peaks with recessed V-valleys!
      let wA = triWave(u * pitchF + v * rowF)
      let wB = triWave(u * pitchF - v * rowF)
      let pyramid = min(wA, wB)
      let rad = shoulderR - knurlDepth * (1.0'f32 - pyramid) * knurlEnv
      grid[r][c] = vec3(cos(th) * rad, y, -sin(th) * rad)

  # Emit crisp faceted quads for the diamond knurl jacket
  for r in 0..<nRows:
    for c in 0..<nCols:
      let p00 = grid[r][c]
      let p10 = grid[r][c + 1]
      let p11 = grid[r + 1][c + 1]
      let p01 = grid[r + 1][c]
      result.addTriFlat(p00, p10, p11)
      result.addTriFlat(p00, p11, p01)

  # Flat top and bottom caps (annular if bore > 0, solid disc if bore == 0)
  let topR = length(vec3(grid[nRows][0][0], 0'f32, grid[nRows][0][2]))
  let botR = length(vec3(grid[0][0][0], 0'f32, grid[0][0][2]))
  for c in 0..<nCols:
    let th0 = float32(c) / float32(nCols) * twoPi
    let th1 = float32(c + 1) / float32(nCols) * twoPi
    let ct0 = cos(th0); let st0 = -sin(th0)
    let ct1 = cos(th1); let st1 = -sin(th1)
    if innerR > 1e-5'f32:
      # Top annular face
      result.addQuadFlat(
        vec3(ct0 * innerR, height, st0 * innerR),
        vec3(ct0 * topR, height, st0 * topR),
        vec3(ct1 * topR, height, st1 * topR),
        vec3(ct1 * innerR, height, st1 * innerR))
      # Bottom annular face
      result.addQuadFlat(
        vec3(ct0 * botR, 0'f32, st0 * botR),
        vec3(ct0 * innerR, 0'f32, st0 * innerR),
        vec3(ct1 * innerR, 0'f32, st1 * innerR),
        vec3(ct1 * botR, 0'f32, st1 * botR))
      # Inner smooth bore wall
      result.addQuadFlat(
        vec3(ct0 * innerR, 0'f32, st0 * innerR),
        vec3(ct0 * innerR, height, st0 * innerR),
        vec3(ct1 * innerR, height, st1 * innerR),
        vec3(ct1 * innerR, 0'f32, st1 * innerR))
    else:
      result.addTriFlat(vec3(0'f32, height, 0'f32), vec3(ct0 * topR, height, st0 * topR), vec3(ct1 * topR, height, st1 * topR))
      result.addTriFlat(vec3(0'f32, 0'f32, 0'f32), vec3(ct1 * botR, 0'f32, st1 * botR), vec3(ct0 * botR, 0'f32, st0 * botR))
  result.validate()

# ---------------------------------------------------------------------------
# 2. True 3D Helical V-Profile Screw Threads (`threadedShaftMesh`)
# ---------------------------------------------------------------------------
proc threadedShaftMesh*(majorRadius, minorRadius, length: float32,
                        turns = 7.0'f32, sides = 36,
                        leadBevel = 0.0014'f32): Mesh =
  ## Solid cylindrical shaft (`y = 0 .. length`) with real 3D 60-degree helical V-threads
  ## tapering cleanly into chamfered lead-in / lead-out ends.
  let cols = max(20, sides)
  let rows = max(24, int(round(turns * 8.0'f32)))
  let twoPi = float32(2.0 * PI)
  let rMin = min(minorRadius, majorRadius - 0.0003'f32)
  let depth = majorRadius - rMin
  let bevFrac = clamp(leadBevel / max(length, 1e-5'f32), 0.02'f32, 0.22'f32)

  result = Mesh()
  var ring = newSeq[seq[Vec3]](rows + 1)
  for r in 0..rows:
    let v = float32(r) / float32(rows)
    let y = v * length
    let env = pcSmoothstep(0.0'f32, bevFrac, v) * pcSmoothstep(0.0'f32, bevFrac, 1.0'f32 - v)
    ring[r] = newSeq[Vec3](cols + 1)
    for c in 0..cols:
      let u = float32(c) / float32(cols)
      let th = u * twoPi
      # Crisp truncated ISO V-thread profile marching helically around the shaft!
      let phase = turns * v - u
      let vProf = clamp((triWave(phase) - 0.08'f32) / 0.84'f32, 0.0'f32, 1.0'f32)
      let rad = rMin + depth * vProf * env
      ring[r][c] = vec3(cos(th) * rad, y, -sin(th) * rad)

  for r in 0..<rows:
    for c in 0..<cols:
      result.addTriFlat(ring[r][c], ring[r][c + 1], ring[r + 1][c + 1])
      result.addTriFlat(ring[r][c], ring[r + 1][c + 1], ring[r + 1][c])

  for c in 0..<cols:
    result.addTriFlat(vec3(0'f32, length, 0'f32), ring[rows][c], ring[rows][c + 1])
    result.addTriFlat(vec3(0'f32, 0'f32, 0'f32), ring[0][c + 1], ring[0][c])
  result.validate()

# ---------------------------------------------------------------------------
# 3. Precision Slotted Watchmaker / Instrument Machine Screws
# ---------------------------------------------------------------------------
proc slottedScrewMesh*(headRadius = 0.0032'f32, headHeight = 0.0018'f32,
                       slotWidth = 0.0009'f32, slotDepth = 0.0009'f32,
                       dome = 0.35'f32, shankLen = 0.0025'f32,
                       sides = 24): Mesh =
  ## Precision machined domed/cheese-head screw with a TRUE recessed 3D screwdriver slot
  ## carved straight across the head crown! Origin at underside of head (`y = 0`), `+Y` up.
  let r = max(0.0006'f32, headRadius)
  let h = max(0.0004'f32, headHeight)
  let hw = clamp(slotWidth * 0.5'f32, r * 0.08'f32, r * 0.36'f32)
  let sd = clamp(slotDepth, h * 0.18'f32, h * 0.72'f32)
  let floorY = h - sd
  let domeH = h * clamp(dome, 0.0'f32, 0.85'f32)
  let cylH = h - domeH * 0.45'f32

  func crownY(x, z: float32): float32 =
    let rr = clamp((x * x + z * z) / (r * r), 0.0'f32, 1.0'f32)
    cylH + domeH * 0.45'f32 * sqrt(max(0.0'f32, 1.0'f32 - rr * 0.88'f32))

  result = Mesh()
  let nSeg = max(10, sides div 2)
  let aMin = arcsin(clamp(hw / r, 0.05'f32, 0.75'f32))
  let aMax = float32(PI) - aMin

  # Build both symmetric split half-crowns (+Z side and -Z side of the X-aligned slot!)
  for sideSign in [-1.0'f32, 1.0'f32]:
    for i in 0..<nSeg:
      let t0 = float32(i) / float32(nSeg)
      let t1 = float32(i + 1) / float32(nSeg)
      let a0 = aMin + t0 * (aMax - aMin)
      let a1 = aMin + t1 * (aMax - aMin)
      let x0 = cos(a0) * r; let z0 = sideSign * sin(a0) * r
      let x1 = cos(a1) * r; let z1 = sideSign * sin(a1) * r
      let yOut0 = crownY(x0, z0); let yOut1 = crownY(x1, z1)
      let yIn0 = crownY(x0, sideSign * hw); let yIn1 = crownY(x1, sideSign * hw)

      let pOutBot0 = vec3(x0, 0'f32, z0); let pOutBot1 = vec3(x1, 0'f32, z1)
      let pOutTop0 = vec3(x0, yOut0, z0); let pOutTop1 = vec3(x1, yOut1, z1)
      let pInTop0 = vec3(x0, yIn0, sideSign * hw); let pInTop1 = vec3(x1, yIn1, sideSign * hw)
      let pInBot0 = vec3(x0, floorY, sideSign * hw); let pInBot1 = vec3(x1, floorY, sideSign * hw)

      if sideSign > 0'f32:
        # Outer cylindrical wall
        result.addQuadFlat(pOutBot1, pOutBot0, pOutTop0, pOutTop1)
        # Domed crown top half
        result.addQuadFlat(pOutTop1, pOutTop0, pInTop0, pInTop1)
        # Vertical interior slot wall
        result.addQuadFlat(pInTop1, pInTop0, pInBot0, pInBot1)
        # Bottom flange face
        result.addQuadFlat(vec3(x0, 0'f32, sideSign * hw), vec3(x1, 0'f32, sideSign * hw), pOutBot1, pOutBot0)
      else:
        result.addQuadFlat(pOutBot0, pOutBot1, pOutTop1, pOutTop0)
        result.addQuadFlat(pOutTop0, pOutTop1, pInTop1, pInTop0)
        result.addQuadFlat(pInTop0, pInTop1, pInBot1, pInBot0)
        result.addQuadFlat(pOutBot0, pOutBot1, vec3(x1, 0'f32, sideSign * hw), vec3(x0, 0'f32, sideSign * hw))

  # Recessed slot floor & outer slot end cheeks (at x = +/- sqrt(r^2 - hw^2))
  let xEnd = sqrt(max(1e-8'f32, r * r - hw * hw))
  result.addQuadFlat(
    vec3(-xEnd, floorY,  hw), vec3( xEnd, floorY,  hw),
    vec3( xEnd, floorY, -hw), vec3(-xEnd, floorY, -hw))
  # Outer wall below slot ends
  result.addQuadFlat(
    vec3(xEnd, 0'f32,  hw), vec3(xEnd, 0'f32, -hw),
    vec3(xEnd, floorY, -hw), vec3(xEnd, floorY,  hw))
  result.addQuadFlat(
    vec3(-xEnd, 0'f32, -hw), vec3(-xEnd, 0'f32,  hw),
    vec3(-xEnd, floorY,  hw), vec3(-xEnd, floorY, -hw))

  # Optional short recessed shank cylinder under the head so screw never looks floating
  if shankLen > 1e-5'f32:
    let sr = r * 0.52'f32
    let shSeg = 12
    for i in 0..<shSeg:
      let a0 = float32(i) / float32(shSeg) * float32(2.0 * PI)
      let a1 = float32(i + 1) / float32(shSeg) * float32(2.0 * PI)
      let p0 = vec3(cos(a0) * sr, -shankLen, -sin(a0) * sr)
      let p1 = vec3(cos(a1) * sr, -shankLen, -sin(a1) * sr)
      let q0 = vec3(cos(a0) * sr, 0'f32, -sin(a0) * sr)
      let q1 = vec3(cos(a1) * sr, 0'f32, -sin(a1) * sr)
      result.addQuadFlat(p0, p1, q1, q0)
  result.validate()

proc addScrewRing*(art: var Sculpture, site: Mount,
                   ringRadius, yPos: float32, count = 6,
                   headRadius = 0.0028'f32, headHeight = 0.0016'f32,
                   finish: Finish, seed: uint32 = 41'u32) =
  ## Places a circular ring of precision slotted screws rotated at natural hand-tightened angles.
  let screw = slottedScrewMesh(headRadius, headHeight, headRadius * 0.28'f32, headHeight * 0.52'f32)
  let n = max(2, count)
  for i in 0..<n:
    let a = float32(i) * float32(2.0 * PI) / float32(n)
    let spin = pcHashF(i, 7, seed) * float32(PI)
    art.put(site, "screw_" & $i, screw, finish,
            moveBy(cos(a) * ringRadius, yPos, sin(a) * ringRadius) * yaw(radians(spin)))

# ---------------------------------------------------------------------------
# 4. Double-Sided Solid Optical Glass Crystals & Magnifying Lenses
# ---------------------------------------------------------------------------
proc domedCrystalMesh*(radius, edgeHeight, domeRise, thickness: float32,
                       sides = 56, rings = 14): Mesh =
  ## True double-sided solid domed optical watch/instrument glass crystal:
  ## smooth convex top meniscus + beveled edge rim + concave inner underside
  ## offset by `thickness` so Snell refraction & caustics behave physically!
  let nS = max(24, sides)
  let nR = max(6, rings)
  let thick = clamp(thickness, 0.0005'f32, max(0.0006'f32, radius * 0.25'f32))
  let twoPi = float32(2.0 * PI)
  result = Mesh()

  # Helper: convex spherical-cap elevation profile (`rFrac in 0..1`)
  func capY(rFrac, rise: float32): float32 =
    let t = clamp(rFrac, 0.0'f32, 1.0'f32)
    rise * (1.0'f32 - t * t) * (1.0'f32 - 0.14'f32 * t * t)

  # Build top convex surface (normals pointing +Y/outward)
  var topBase = int32(result.vertices.len)
  result.vertices.add localPoint(0'f32, edgeHeight + domeRise, 0'f32)
  result.normals.add Normal[Local](vec3(0, 1, 0))
  result.uv.add [0.5'f32, 0.5'f32]
  for r in 1..nR:
    let rf = float32(r) / float32(nR)
    let rad = radius * rf
    let y = edgeHeight + capY(rf, domeRise)
    # Analytical slope for crisp specular highlight continuity
    let dydr = -(2.0'f32 * rf + 0.56'f32 * rf * rf * rf) * domeRise / max(radius, 1e-5'f32)
    for c in 0..<nS:
      let th = float32(c) / float32(nS) * twoPi
      let ct = cos(th); let st = -sin(th)
      result.vertices.add localPoint(ct * rad, y, st * rad)
      let n = unit(vec3(-dydr * ct, 1.0'f32, -dydr * st))
      result.normals.add Normal[Local](n)
      result.uv.add [0.5'f32 + ct * rf * 0.5'f32, 0.5'f32 + st * rf * 0.5'f32]

  # Top cap center fan & rings
  for c in 0..<nS:
    let cn = (c + 1) mod nS
    result.triangles.add [topBase, topBase + 1 + int32(c), topBase + 1 + int32(cn)]
  for r in 1..<nR:
    let row0 = topBase + 1 + int32((r - 1) * nS)
    let row1 = topBase + 1 + int32(r * nS)
    for c in 0..<nS:
      let cn = (c + 1) mod nS
      result.triangles.add [row0 + int32(c), row1 + int32(c), row1 + int32(cn)]
      result.triangles.add [row0 + int32(c), row1 + int32(cn), row0 + int32(cn)]

  # Inner concave underside (normals pointing -Y/downward into dial interior)
  let inRise = domeRise * 0.92'f32
  let inBaseY = max(0.0'f32, edgeHeight - thick * 0.45'f32)
  let inR = radius * 0.96'f32
  var botBase = int32(result.vertices.len)
  result.vertices.add localPoint(0'f32, inBaseY + inRise - thick * 0.55'f32, 0'f32)
  result.normals.add Normal[Local](vec3(0, -1, 0))
  result.uv.add [0.5'f32, 0.5'f32]
  for r in 1..nR:
    let rf = float32(r) / float32(nR)
    let rad = inR * rf
    let y = inBaseY + capY(rf, inRise) - thick * 0.55'f32
    let dydr = -(2.0'f32 * rf + 0.56'f32 * rf * rf * rf) * inRise / max(inR, 1e-5'f32)
    for c in 0..<nS:
      let th = float32(c) / float32(nS) * twoPi
      let ct = cos(th); let st = -sin(th)
      result.vertices.add localPoint(ct * rad, y, st * rad)
      let n = unit(vec3(dydr * ct, -1.0'f32, dydr * st))
      result.normals.add Normal[Local](n)
      result.uv.add [0.5'f32 + ct * rf * 0.5'f32, 0.5'f32 + st * rf * 0.5'f32]

  for c in 0..<nS:
    let cn = (c + 1) mod nS
    result.triangles.add [botBase, botBase + 1 + int32(cn), botBase + 1 + int32(c)]
  for r in 1..<nR:
    let row0 = botBase + 1 + int32((r - 1) * nS)
    let row1 = botBase + 1 + int32(r * nS)
    for c in 0..<nS:
      let cn = (c + 1) mod nS
      result.triangles.add [row0 + int32(c), row1 + int32(cn), row1 + int32(c)]
      result.triangles.add [row0 + int32(c), row0 + int32(cn), row1 + int32(cn)]

  # Cylindrical/beveled outer glass rim connecting top edge to inner underside edge
  let yBotRim = inBaseY - thick * 0.55'f32
  for c in 0..<nS:
    let th0 = float32(c) / float32(nS) * twoPi
    let th1 = float32((c + 1) mod nS) / float32(nS) * twoPi
    let pT0 = vec3(cos(th0) * radius, edgeHeight, -sin(th0) * radius)
    let pT1 = vec3(cos(th1) * radius, edgeHeight, -sin(th1) * radius)
    let pB0 = vec3(cos(th0) * inR, yBotRim, -sin(th0) * inR)
    let pB1 = vec3(cos(th1) * inR, yBotRim, -sin(th1) * inR)
    result.addQuadFlat(pB0, pB1, pT1, pT0)
  result.validate()

proc biConvexLensMesh*(radius, centerThickness, edgeThickness: float32,
                       sides = 56, rings = 14): Mesh =
  ## Solid double-sided bi-convex optical magnifying lens centered at `y = 0`!
  ## Produces authentic optical magnification & subtle edge chromatic dispersion.
  let nS = max(24, sides)
  let nR = max(6, rings)
  let halfE = max(0.0004'f32, edgeThickness * 0.5'f32)
  let bulge = max(0.0005'f32, (centerThickness - edgeThickness) * 0.5'f32)
  let twoPi = float32(2.0 * PI)
  result = Mesh()

  for signY in [1.0'f32, -1.0'f32]:
    let baseIdx = int32(result.vertices.len)
    result.vertices.add localPoint(0'f32, signY * (halfE + bulge), 0'f32)
    result.normals.add Normal[Local](vec3(0, signY, 0))
    result.uv.add [0.5'f32, 0.5'f32]
    for r in 1..nR:
      let rf = float32(r) / float32(nR)
      let rad = radius * rf
      let y = signY * (halfE + bulge * (1.0'f32 - rf * rf))
      let dydr = -2.0'f32 * rf * bulge / max(radius, 1e-5'f32)
      for c in 0..<nS:
        let th = float32(c) / float32(nS) * twoPi
        let ct = cos(th); let st = -sin(th)
        result.vertices.add localPoint(ct * rad, y, st * rad)
        let n = unit(vec3(-dydr * ct, signY, -dydr * st))
        result.normals.add Normal[Local](n)
        result.uv.add [0.5'f32 + ct * rf * 0.5'f32, 0.5'f32 + st * rf * 0.5'f32]

    for c in 0..<nS:
      let cn = (c + 1) mod nS
      if signY > 0'f32:
        result.triangles.add [baseIdx, baseIdx + 1 + int32(c), baseIdx + 1 + int32(cn)]
      else:
        result.triangles.add [baseIdx, baseIdx + 1 + int32(cn), baseIdx + 1 + int32(c)]
    for r in 1..<nR:
      let row0 = baseIdx + 1 + int32((r - 1) * nS)
      let row1 = baseIdx + 1 + int32(r * nS)
      for c in 0..<nS:
        let cn = (c + 1) mod nS
        if signY > 0'f32:
          result.triangles.add [row0 + int32(c), row1 + int32(c), row1 + int32(cn)]
          result.triangles.add [row0 + int32(c), row1 + int32(cn), row0 + int32(cn)]
        else:
          result.triangles.add [row0 + int32(c), row1 + int32(cn), row1 + int32(c)]
          result.triangles.add [row0 + int32(c), row0 + int32(cn), row1 + int32(cn)]

  # Ground cylindrical lens rim
  for c in 0..<nS:
    let th0 = float32(c) / float32(nS) * twoPi
    let th1 = float32((c + 1) mod nS) / float32(nS) * twoPi
    result.addQuadFlat(
      vec3(cos(th0) * radius, -halfE, -sin(th0) * radius),
      vec3(cos(th1) * radius, -halfE, -sin(th1) * radius),
      vec3(cos(th1) * radius,  halfE, -sin(th1) * radius),
      vec3(cos(th0) * radius,  halfE, -sin(th0) * radius))
  result.validate()

# ---------------------------------------------------------------------------
# 5. Articulated Multi-Knuckle Brass Hinge, Brazed Collar & Horological Hands
# ---------------------------------------------------------------------------
proc brazedCollarMesh*(radius, height, flare: float32, sides = 36): Mesh =
  ## Concave cavetto brazed/soldered transition fillet bridging cylindrical bosses into walls.
  var spec = mp.initMouldingSpec(radius, 0.0'f32)
  mp.addSegment(spec, mp.stepSeg(flare))
  mp.addSegment(spec, mp.cavettoSeg(-flare, height, 8))
  mp.addSegment(spec, mp.stepSeg(-0.0005'f32))
  mp.addSegment(spec, mp.chamferSeg(0.0'f32, -height))
  toSculptMesh(mp.revolveFluted(mp.sampleProfile(spec), sides = max(16, sides)))

proc addKnuckleHinge*(art: var Sculpture, site: Mount,
                      length = 0.022'f32, knuckleRadius = 0.0026'f32,
                      knuckles = 5, pinRadius = 0.0012'f32,
                      brassMat, steelMat: Finish) =
  ## Precision 5-knuckle machined instrument hinge oriented along local `X` axis!
  ## Features alternating machined brass barrel knuckles separated by crisp 0.3mm shadow gaps,
  ## a recessed steel hinge pin, and twin domed brass end-finials.
  let n = max(3, knuckles)
  let segLen = length / float32(n)
  let gap = min(0.00035'f32, segLen * 0.10'f32)
  let barrelM = cylinderMesh(knuckleRadius, segLen - gap, sides = 24)
  for i in 0..<n:
    let x = -length * 0.5'f32 + (float32(i) + 0.5'f32) * segLen
    art.put(site, "knuckle_" & $i, barrelM, brassMat,
            moveBy(x, 0'f32, 0'f32) * roll(radians(float32(PI) * 0.5'f32)))

  # Continuous recessed blued-steel hinge pin + twin domed brass end caps
  let pinM = cylinderMesh(pinRadius, length + 0.0016'f32, sides = 16)
  art.put(site, "hinge_pin", pinM, steelMat, roll(radians(float32(PI) * 0.5'f32)))
  let capM = ball(knuckleRadius * 0.72'f32, 14, 10)
  for sIdx, sgn in [-1.0'f32, 1.0'f32]:
    art.put(site, "pin_cap_" & $sIdx, capM, brassMat,
            moveBy(sgn * (length * 0.5'f32 + 0.0006'f32), 0'f32, 0'f32) * stretch(0.65'f32, 1'f32, 1'f32))

proc watchHandMesh*(length = 0.024'f32, tailLength = 0.0065'f32,
                    width = 0.0024'f32, thickness = 0.00055'f32,
                    breguetMoon = true): Mesh =
  ## Sculpted faceted lance / Breguet horological hand pointing along local `-Z` (12 o'clock)
  ## with a crisp beveled center ridge (splitting highlights across two planes!) and central boss.
  result = Mesh()
  let hw = width * 0.5'f32
  let hMid = thickness
  let hEdge = thickness * 0.28'f32
  let neckZ = -length * 0.14'f32
  let bellyZ = -length * 0.34'f32
  let tipZ = -length
  let tailZ = tailLength

  # Beveled double-faceted blade (left & right inclined planes meeting at crisp center spine!)
  proc addBevelSection(m: Mesh, z0, w0, z1, w1: float32) =
    let l0 = vec3(-w0, hEdge, z0); let c0 = vec3(0'f32, hMid, z0); let r0 = vec3(w0, hEdge, z0)
    let l1 = vec3(-w1, hEdge, z1); let c1 = vec3(0'f32, hMid, z1); let r1 = vec3(w1, hEdge, z1)
    let lb0 = vec3(-w0, 0'f32, z0); let rb0 = vec3(w0, 0'f32, z0)
    let lb1 = vec3(-w1, 0'f32, z1); let rb1 = vec3(w1, 0'f32, z1)
    m.addQuadFlat(l0, c0, c1, l1)
    m.addQuadFlat(c0, r0, r1, c1)
    m.addQuadFlat(lb0, l0, l1, lb1)
    m.addQuadFlat(r0, rb0, rb1, r1)
    m.addQuadFlat(rb0, lb0, lb1, rb1)

  result.addBevelSection(tailZ, hw * 0.72'f32, 0'f32, hw * 1.15'f32)
  result.addBevelSection(0'f32, hw * 1.15'f32, neckZ, hw * 0.62'f32)
  result.addBevelSection(neckZ, hw * 0.62'f32, bellyZ, hw * 1.05'f32)
  result.addBevelSection(bellyZ, hw * 1.05'f32, tipZ, hw * 0.08'f32)
  # Close tip and tail caps
  result.addQuadFlat(vec3(-hw * 0.72'f32, 0'f32, tailZ), vec3(hw * 0.72'f32, 0'f32, tailZ),
                     vec3(hw * 0.72'f32, hEdge, tailZ), vec3(-hw * 0.72'f32, hEdge, tailZ))
  if breguetMoon:
    # Sculpted Breguet moon-eye collar raised near 68% length along the pointer
    let mz = -length * 0.66'f32
    let mr = hw * 1.45'f32
    let segs = 16
    for i in 0..<segs:
      let a0 = float32(i) / float32(segs) * float32(2.0 * PI)
      let a1 = float32(i + 1) / float32(segs) * float32(2.0 * PI)
      let rOut = mr; let rIn = mr * 0.56'f32
      let pO0 = vec3(cos(a0) * rOut, hMid, mz + sin(a0) * rOut)
      let pO1 = vec3(cos(a1) * rOut, hMid, mz + sin(a1) * rOut)
      let pI0 = vec3(cos(a0) * rIn, hMid, mz + sin(a0) * rIn)
      let pI1 = vec3(cos(a1) * rIn, hMid, mz + sin(a1) * rIn)
      result.addQuadFlat(pI0, pO0, pO1, pI1)
      result.addQuadFlat(vec3(pO0[0], 0'f32, pO0[2]), vec3(pO1[0], 0'f32, pO1[2]), pO1, pO0)
  result.validate()

proc addJewelBearing*(art: var Sculpture, site: Mount,
                      radius = 0.0024'f32,
                      goldMat, rubyMat, steelMat: Finish) =
  ## Horological chaton jewel bearing: chamfered gold bezel cup + translucent crimson ruby
  ## ring + gleaming central steel balance pivot!
  var cupSpec = mp.initMouldingSpec(radius * 0.68'f32, 0.0'f32)
  mp.addSegment(cupSpec, mp.stepSeg(radius * 0.52'f32))
  mp.addSegment(cupSpec, mp.filletSeg(radius * 0.42'f32))
  mp.addSegment(cupSpec, mp.chamferSeg(-radius * 0.18'f32, radius * 0.16'f32))
  mp.addSegment(cupSpec, mp.stepSeg(-radius * 0.34'f32))
  mp.addSegment(cupSpec, mp.chamferSeg(0.0'f32, -radius * 0.58'f32))
  art.put(site, "gold_chaton", toSculptMesh(mp.revolveFluted(mp.sampleProfile(cupSpec), sides = 24)), goldMat)
  art.put(site, "ruby_ring", torus(radius * 0.52'f32, radius * 0.24'f32, sides = 24, slices = 10), rubyMat,
          moveBy(0'f32, radius * 0.48'f32, 0'f32) * stretch(1'f32, 0.65'f32, 1'f32))
  art.put(site, "steel_pivot", ball(radius * 0.24'f32, 12, 10), steelMat,
          moveBy(0'f32, radius * 0.54'f32, 0'f32))

# ---------------------------------------------------------------------------
# 6. Stitched Saddle-Leather Strap with Real 3D Waxed-Linen Stitches!
# ---------------------------------------------------------------------------
proc addStitchedLeatherStrap*(art: var Sculpture, site: Mount,
                              centerline: Curve, width = 0.024'f32,
                              thickness = 0.0036'f32, steps = 44,
                              stitchCount = 26,
                              leatherMat, threadMat: Finish) =
  ## Sweeps a beveled, edge-creased saddle-leather strap along any 3D `Curve` and stamps
  ## true 3D raised waxed-linen stitch loops marching along both left & right margins!
  let hw = width * 0.5'f32
  let ht = thickness * 0.5'f32
  let strapSec: Section = proc(across, along: float32): array[2, float32] =
    let a = across * float32(2.0 * PI)
    let ca = cos(a); let sa = sin(a)
    # Super-elliptical skived leather profile with subtle crown bulge
    let sx = (if ca >= 0'f32: 1.0'f32 else: -1.0'f32) * pow(abs(ca), 0.52'f32) * hw
    let sy = (if sa >= 0'f32: 1.0'f32 else: -1.0'f32) * pow(abs(sa), 0.72'f32) * ht * (1.0'f32 + 0.14'f32 * (1.0'f32 - ca * ca))
    [sx, sy]
  let strapM = skin(centerline, strapSec, steps = max(16, steps), sides = 16, closed = true,
                    reference = vec3(0, 1, 0))
  art.put(site, "leather_body", strapM, leatherMat)

  # Stamp real 3D waxed-linen stitch loops slightly proud of the top leather face!
  let stitchM = blockMesh(vec3(0.0009'f32, 0.0009'f32, max(0.0018'f32, (1.0'f32 / float32(max(8, stitchCount))) * 0.10'f32)),
                          metres(0.00035'f32), 1)
  let nSt = max(8, stitchCount)
  let marginX = hw * 0.76'f32
  for i in 1..<(nSt - 1):
    let t = float32(i) / float32(nSt)
    let p0 = centerline(max(0'f32, t - 0.008'f32)).rawVec3
    let p1 = centerline(min(1'f32, t + 0.008'f32)).rawVec3
    let pos = centerline(t).rawVec3
    let fwd = unit(p1 - p0)
    let right = unit(cross(fwd, vec3(0, 1, 0)))
    let up = unit(cross(right, fwd))
    let yawA = arctan2(fwd[0], fwd[2])
    let pitchA = -arcsin(clamp(fwd[1], -0.99'f32, 0.99'f32))
    for sIdx, sgn in [-1.0'f32, 1.0'f32]:
      let sp = pos + right * (sgn * marginX) + up * (ht * 1.04'f32)
      art.put(site, "stitch_" & $i & "_" & $sIdx, stitchM, threadMat,
              moveBy(sp[0], sp[1], sp[2]) * yaw(radians(yawA)) * pitch(radians(pitchA)))

# ---------------------------------------------------------------------------
# 7. Planar Dial Disc with Optional True Open-Heart Cutaway & Letterpress UVs
# ---------------------------------------------------------------------------
proc dialDiscWithWindowMesh*(radius = 0.036'f32, thickness = 0.0014'f32,
                             cutX = 0.0'f32, cutZ = 0.011'f32,
                             cutRadius = 0.0115'f32,
                             sides = 56): Mesh =
  ## Circular planar instrument/watch dial (`y = 0 .. thickness`, normal `+Y`) with exact
  ## `[0..1]` UV coordinates (`u = 0.5 + x/(2R)`, `v = 0.5 + z/(2R)`) for `sculpt/letterpress`!
  ## When `cutRadius > 0`, cleanly carves an open-heart circular window through the dial
  ## so intermeshing involute gears & ruby jewel bearings are visible right behind the enamel!
  let n = max(24, sides)
  let twoPi = float32(2.0 * PI)
  result = Mesh()

  proc addDialTri(m: Mesh, a, b, c: Vec3, nrm: Normal[Local]) =
    let base = int32(m.vertices.len)
    for p in [a, b, c]:
      m.vertices.add localPoint(p[0], p[1], p[2])
      m.normals.add nrm
      m.uv.add [0.5'f32 + p[0] / (2.0'f32 * radius), 0.5'f32 + p[2] / (2.0'f32 * radius)]
    m.triangles.add [base, base + 1, base + 2]

  if cutRadius <= 1e-5'f32:
    # Simple solid disc with exact letterpress UVs
    let nTop = Normal[Local](vec3(0, 1, 0))
    let nBot = Normal[Local](vec3(0, -1, 0))
    for i in 0..<n:
      let a0 = float32(i) / float32(n) * twoPi
      let a1 = float32(i + 1) / float32(n) * twoPi
      let p0 = vec3(cos(a0) * radius, thickness, sin(a0) * radius)
      let p1 = vec3(cos(a1) * radius, thickness, sin(a1) * radius)
      result.addDialTri(vec3(0'f32, thickness, 0'f32), p1, p0, nTop)
      result.addDialTri(vec3(0'f32, 0'f32, 0'f32), vec3(p0[0], 0'f32, p0[2]), vec3(p1[0], 0'f32, p1[2]), nBot)
    result.validate()
    return

  # Polar radial bridge directly from the open-heart rim `(cutX, cutZ) + cutRadius`
  # to the outer circle `radius` — guaranteed zero self-intersection whenever the window
  # lies strictly inside the outer radius (`hypot(cutX, cutZ) + cutRadius < radius`)!
  let nTop = Normal[Local](vec3(0, 1, 0))
  let nBot = Normal[Local](vec3(0, -1, 0))
  func outerRayPt(ang: float32): array[2, float32] =
    ## Intersect ray from `(cutX, cutZ)` at angle `ang` with outer circle `x^2 + z^2 = radius^2`.
    let dx = cos(ang); let dz = sin(ang)
    let b = 2.0'f32 * (cutX * dx + cutZ * dz)
    let c = cutX * cutX + cutZ * cutZ - radius * radius
    let disc = max(0.0'f32, b * b - 4.0'f32 * c)
    let t = (-b + sqrt(disc)) * 0.5'f32
    [cutX + dx * t, cutZ + dz * t]

  for i in 0..<n:
    let a0 = float32(i) / float32(n) * twoPi
    let a1 = float32(i + 1) / float32(n) * twoPi
    let i0 = [cutX + cos(a0) * cutRadius, cutZ + sin(a0) * cutRadius]
    let i1 = [cutX + cos(a1) * cutRadius, cutZ + sin(a1) * cutRadius]
    let o0 = outerRayPt(a0)
    let o1 = outerRayPt(a1)

    let ti0 = vec3(i0[0], thickness, i0[1]); let ti1 = vec3(i1[0], thickness, i1[1])
    let to0 = vec3(o0[0], thickness, o0[1]); let to1 = vec3(o1[0], thickness, o1[1])
    let bi0 = vec3(i0[0], 0'f32, i0[1]); let bi1 = vec3(i1[0], 0'f32, i1[1])
    let bo0 = vec3(o0[0], 0'f32, o0[1]); let bo1 = vec3(o1[0], 0'f32, o1[1])

    # Top dial surface (+Y)
    result.addDialTri(ti0, to1, to0, nTop)
    result.addDialTri(ti0, ti1, to1, nTop)
    # Underside (-Y)
    result.addDialTri(bi0, bo0, bo1, nBot)
    result.addDialTri(bi0, bo1, bi1, nBot)
    # Crisp vertical inner cutaway wall facing inward toward `(cutX, cutZ)`
    result.addQuadFlat(bi0, bi1, ti1, ti0)
  result.validate()
