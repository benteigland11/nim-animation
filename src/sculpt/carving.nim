## High-Relief Organic Sculptural Carving & Chiseled Masonry Engine (`sculpt/carving`).
##
## Moves beyond smooth CAD sweeps and flat boxes into museum-grade carved ornament:
## - True solid 3D botanical `acanthusLeafMesh` (ribbed, serrated, curling tip)
## - Classical logarithmic-spiral `ionicVoluteMesh` (channeled scroll with raised fillets & eye)
## - Full `addCorinthianCapital` (double-tier curling acanthus + 8 corner volutes + egg-and-dart + bead-and-reel)
## - 3D carved `addEggAndDartRow` / `addEggAndDartArch` and `addBeadAndReelRow` / `addBeadAndReelArch`
## - Catenary carved `addLaurelSwag` festoons with overlapping 3D leaves, berries & fluttering stone ribbons
## - High-relief Baroque `addSculptedConsoleKeystone` (side volutes + belly acanthus + 44-cell SDF shell cartouche)
## - Real 3D `chiseledStoneBlock` & `addChiseledVoussoirs` with beveled drafted margins and hand-cut imperfection
## - Forged `addWroughtIronArchGrille` logarithmic-spiral arabesque transom grillework
## - Compile-time `ornament` macro for declarative sculptural enrichment
import std/math
import ./[api, forms, implicit, architecture]
import ../../cg/modeling_moulding_profile_nim/src/moulding_profile_lib as mp
export api, forms, architecture

# ---------------------------------------------------------------------------
# Deterministic Hash & 3D Value Noise for Chiseled Stone Imperfection
# ---------------------------------------------------------------------------
# Forward declaration so carved ensembles can emit chiseled stone caps & abacuses
proc chiseledStoneBlock*(size: Vec3, bevel = 0.012'f32, chipAmp = 0.0045'f32,
                         subdivSteps = 3, seed: uint32 = 1'u32): Mesh

func smoothstepF(e0, e1, x: float32): float32 {.inline.} =
  let t = clamp((x - e0) / max(e1 - e0, 1e-6'f32), 0'f32, 1'f32)
  t * t * (3'f32 - 2'f32 * t)

func hashU32(x, y, z, seed: uint32): uint32 {.inline.} =
  var h = x * 0x27d4eb2d'u32 xor y * 0x165667b1'u32 xor z * 0xd3a2646c'u32 xor (seed * 0x9e3779b9'u32)
  h = (h xor (h shr 16)) * 0x7feb352d'u32
  h = (h xor (h shr 15)) * 0x846ca68b'u32
  h xor (h shr 16)

func hashF(ix, iy, iz: int32, seed: uint32): float32 {.inline.} =
  float32(hashU32(cast[uint32](ix), cast[uint32](iy), cast[uint32](iz), seed) shr 8) * (1'f32 / 16777216'f32)

func smoothNoise3(p: Vec3, seed: uint32): float32 {.inline.} =
  let fx = floor(p[0]); let fy = floor(p[1]); let fz = floor(p[2])
  let ix = int32(fx); let iy = int32(fy); let iz = int32(fz)
  let tx = p[0] - fx; let ty = p[1] - fy; let tz = p[2] - fz
  let ux = tx * tx * (3'f32 - 2'f32 * tx)
  let uy = ty * ty * (3'f32 - 2'f32 * ty)
  let uz = tz * tz * (3'f32 - 2'f32 * tz)
  let n000 = hashF(ix, iy, iz, seed);       let n100 = hashF(ix + 1, iy, iz, seed)
  let n010 = hashF(ix, iy + 1, iz, seed);   let n110 = hashF(ix + 1, iy + 1, iz, seed)
  let n001 = hashF(ix, iy, iz + 1, seed);   let n101 = hashF(ix + 1, iy, iz + 1, seed)
  let n011 = hashF(ix, iy + 1, iz + 1, seed); let n111 = hashF(ix + 1, iy + 1, iz + 1, seed)
  let x00 = n000 + (n100 - n000) * ux
  let x10 = n010 + (n110 - n010) * ux
  let x01 = n001 + (n101 - n001) * ux
  let x11 = n011 + (n111 - n011) * ux
  let y0 = x00 + (x10 - x00) * uy
  let y1 = x01 + (x11 - x01) * uy
  (y0 + (y1 - y0) * uz) * 2'f32 - 1'f32

# ---------------------------------------------------------------------------
# 1. True Solid 3D Botanical Acanthus Leaf (Ribbed, Serrated, Curling Tip)
# ---------------------------------------------------------------------------
proc acanthusLeafMesh*(length = 0.22'f32, width = 0.13'f32,
                       curlForward = 0.085'f32, droopTip = 0.042'f32,
                       thickness = 0.014'f32, lobes = 4,
                       nu = 16, nv = 22): Mesh =
  ## Sculpted solid 3D Corinthian/Baroque acanthus leaf with central spine midrib,
  ## fanning vein flutes, serrated side lobes, and an overhanging forward-curling tip.
  ## Origin: leaf stem base at (0,0,0), rising along +Y and curling forward along +Z.
  let cols = max(8, nu)
  let rows = max(10, nv)
  let piF = float32(PI)

  # Smooth 360-degree oval cross-section around the leaf blade (theta in [0, 2*PI])
  # so carved stone leaf rims roll smoothly into raking light with zero black knife-edge terminator!
  let ringN = cols * 2
  result = patch(ringN, rows, proc(u, v: float32): Point[Local] =
    let theta = u * float32(2.0 * PI)
    let s = -cos(theta)          # -1 -> +1 across front (sin >= 0), +1 -> -1 across back (sin <= 0)
    let sideSin = sin(theta)     # +1 at center front, 0 at left/right rim, -1 at center back
    let absS = abs(s)
    let env = sin(pow(clamp(v, 0.001'f32, 0.999'f32), 0.72'f32) * piF)
    let lobePhase = v * float32(lobes) * piF
    let lobeScallop = 0.72'f32 + 0.28'f32 * abs(sin(lobePhase))
    let serration = 1.0'f32 + 0.11'f32 * sin(v * float32(lobes * 3) * piF) * smoothstepF(0.15'f32, 0.85'f32, v)
    let halfW = max(0.0025'f32, width * 0.5'f32 * (0.28'f32 + 0.72'f32 * env) * lobeScallop * serration * (1.0'f32 - 0.88'f32 * pow(v, 4.5'f32)))

    let x = s * halfW
    let tipBend = pow(v, 2.35'f32)
    let y = length * (v - 0.18'f32 * pow(v, 3.6'f32)) - droopTip * pow(max(0'f32, v - 0.55'f32) / 0.45'f32, 2.0'f32)
    let spineZ = curlForward * (0.35'f32 * sin(v * piF * 0.85'f32) + 0.85'f32 * tipBend)

    let midRib = exp(-absS * absS * 16.0'f32) * (1.0'f32 - 0.65'f32 * v)
    let sideCup = -0.32'f32 * sin(absS * piF) * (1.0'f32 - 0.5'f32 * v)
    let veinWave = sin((absS * 2.4'f32 - v * float32(lobes) * 0.95'f32) * piF * 2.0'f32)
    let veins = 0.24'f32 * veinWave * smoothstepF(0.12'f32, 0.82'f32, absS) * (1.0'f32 - 0.7'f32 * v)
    let lobeCurlZ = 0.012'f32 * absS * absS * sin(lobePhase)

    let tipTaper = max(0.16'f32, 1.0'f32 - 0.72'f32 * pow(v, 2.2'f32))
    let halfT = thickness * 0.56'f32 * tipTaper * (1.0'f32 + 0.65'f32 * midRib)
    let frontRelief = max(0'f32, sideSin) * thickness * (0.45'f32 * midRib + 0.28'f32 * veins + 0.22'f32 * sideCup)
    let zOff = sideSin * halfT + frontRelief
    localPoint(x, y, spineZ + lobeCurlZ + zOff),
    wrapU = true, wrapV = false)

# ---------------------------------------------------------------------------
# 2. Classical Logarithmic-Spiral Ionic / Baroque Volute Scroll
# ---------------------------------------------------------------------------
proc ionicVoluteMesh*(outerRadius = 0.072'f32, thickness = 0.036'f32,
                      turns = 2.15'f32, steps = 56): Mesh =
  ## Classical carved logarithmic-spiral volute with raised outer/inner fillet rims
  ## and a deeply concave carved spiral channel catching crisp raking highlights.
  ## Lies in XY plane with carved relief projecting along +Z (symmetric front/back).
  let maxTh = turns * float32(2.0 * PI)
  let decay = 0.265'f32
  let path: Curve = proc(t: float32): Point[Local] =
    let th = t * maxTh
    let r = outerRadius * exp(-decay * th)
    # Slight outward lift toward the central eye (authentic classical spiral boss!)
    let zLift = thickness * 0.22'f32 * pow(t, 1.3'f32)
    localPoint(r * cos(th), r * sin(th), zLift)

  # Concave-channeled moulded cross-section tapering gracefully as the spiral tightens!
  let section: Section = proc(across, along: float32): array[2, float32] =
    let a = across * float32(2.0 * PI)
    let taper = 0.30'f32 + 0.70'f32 * exp(-decay * along * maxTh * 0.78'f32)
    let rx = outerRadius * 0.165'f32 * taper
    let rz = thickness * 0.52'f32 * (0.48'f32 + 0.52'f32 * taper)
    let ca = cos(a)
    let sa = sin(a)
    # Carve concave flute into the front/back faces of the spiral rib (where |sa| is large)
    let channelCarve = 1.0'f32 - 0.34'f32 * pow(abs(ca), 1.6'f32) * (1.0'f32 - 0.4'f32 * abs(sa))
    [ca * rx, sa * rz * channelCarve]

  skin(path, section, steps = max(24, steps), sides = 12, closed = true, reference = vec3(0, 0, 1))

# ---------------------------------------------------------------------------
# 3. Carved 3D Egg-and-Dart & Bead-and-Reel Enrichments
# ---------------------------------------------------------------------------
proc eggOvoidMesh*(rx, ry, rz: float32): Mesh =
  ## Sculpted classical ovoid egg (slightly fuller at top, tapered at bottom tip).
  patch(16, 12, proc(u, v: float32): Point[Local] =
    let phi = u * float32(2.0 * PI)
    let th = (v - 0.5'f32) * float32(PI)
    let yNorm = sin(th)
    let ring = cos(th)
    # Classic ovoid asymmetry: broader upper crown, graceful narrower base
    let eggScale = 0.86'f32 + 0.22'f32 * (0.5'f32 + 0.5'f32 * yNorm)
    localPoint(ring * cos(phi) * rx * eggScale,
               yNorm * ry,
               ring * sin(phi) * rz * eggScale),
    wrapU = true, wrapV = false)

proc eggShellMesh*(rx, ry, rz: float32): Mesh =
  ## Carved U-shaped shell casing framing each ovoid egg with deep recessed gap.
  let c: Curve = proc(t: float32): Point[Local] =
    let a = -float32(PI) * 0.15'f32 + t * float32(PI) * 1.30'f32
    localPoint(-cos(a) * rx * 1.34'f32, -sin(a) * ry * 1.18'f32 + ry * 0.15'f32, rz * 0.25'f32)
  sweep(c, proc(t: float32): float32 = rx * 0.28'f32, steps = 14, sides = 8)

proc dartSpearMesh*(width, height, depth: float32): Mesh =
  ## Sharp carved arrowhead dart alternating between egg-and-shell motifs.
  let poly = [
    [0.0'f32, -height * 0.52'f32],
    [width * 0.52'f32, -height * 0.12'f32],
    [width * 0.20'f32, -height * 0.08'f32],
    [width * 0.22'f32,  height * 0.48'f32],
    [-width * 0.22'f32, height * 0.48'f32],
    [-width * 0.20'f32, -height * 0.08'f32],
    [-width * 0.52'f32, -height * 0.12'f32],
  ]
  extrudeConcaveMesh(poly, depth, 0.0'f32)

proc addEggAndDartRow*(art: var Sculpture, site: Mount,
                       span, pitch, height, depth: float32,
                       finish: Finish) =
  ## Stamps real 3D carved egg-and-dart ornament along a horizontal cornice/abacus band.
  let count = max(3, int(round(span / pitch)))
  let actualPitch = span / float32(count)
  let egg = eggOvoidMesh(actualPitch * 0.26'f32, height * 0.44'f32, depth * 0.62'f32)
  let shell = eggShellMesh(actualPitch * 0.27'f32, height * 0.44'f32, depth * 0.55'f32)
  let dart = dartSpearMesh(actualPitch * 0.24'f32, height * 0.88'f32, depth * 0.52'f32)
  for i in 0..<count:
    let x = -span * 0.5'f32 + (float32(i) + 0.5'f32) * actualPitch
    art.put(site, "egg_" & $i, egg, finish, moveBy(x, 0'f32, depth * 0.35'f32) * pitch(radians(-0.18'f32)))
    art.put(site, "shell_" & $i, shell, finish, moveBy(x, 0'f32, depth * 0.22'f32))
    if i < count - 1:
      art.put(site, "dart_" & $i, dart, finish, moveBy(x + actualPitch * 0.5'f32, 0'f32, depth * 0.08'f32))

proc addEggAndDartArch*(art: var Sculpture, site: Mount,
                        archSpan, archRise, pitch, height, depth: float32,
                        archKind: ArchKind, finish: Finish) =
  ## Stamps real 3D carved egg-and-dart ornament radially along a curved archivolt!
  let approxLen = float32(PI) * (archSpan * 0.5'f32 + archRise) * 0.52'f32
  let count = max(7, int(round(approxLen / pitch)))
  let curve = sampleArchCurve(archSpan, archRise, archKind, count * 2)
  let egg = eggOvoidMesh(pitch * 0.25'f32, height * 0.44'f32, depth * 0.62'f32)
  let shell = eggShellMesh(pitch * 0.26'f32, height * 0.44'f32, depth * 0.55'f32)
  let dart = dartSpearMesh(pitch * 0.22'f32, height * 0.86'f32, depth * 0.50'f32)
  for i in 0..<count:
    let idx = i * 2 + 1
    let p = curve.pts[idx]
    let n = curve.nrms[idx]
    let ang = arctan2(n[1], n[0]) - float32(PI) * 0.5'f32
    let pose = moveBy(p[0], p[1], depth * 0.28'f32) * roll(radians(ang))
    art.put(site, "arch_egg_" & $i, egg, finish, pose)
    art.put(site, "arch_shell_" & $i, shell, finish, moveBy(p[0], p[1], depth * 0.16'f32) * roll(radians(ang)))
    if i < count - 1:
      let dIdx = (i + 1) * 2
      let dp = curve.pts[dIdx]
      let dn = curve.nrms[dIdx]
      let dAng = arctan2(dn[1], dn[0]) - float32(PI) * 0.5'f32
      art.put(site, "arch_dart_" & $i, dart, finish,
              moveBy(dp[0], dp[1], depth * 0.06'f32) * roll(radians(dAng)))

proc addBeadAndReelRing*(art: var Sculpture, site: Mount,
                         radius: float32, beadR = 0.011'f32, count = 18,
                         finish: Finish) =
  ## Classical carved bead-and-reel astragal collar around a column neck!
  let bead = ball(1.0'f32, 12, 8)
  for i in 0..<count:
    let a = float32(i) / float32(count) * float32(2.0 * PI)
    let x = cos(a) * radius
    let z = -sin(a) * radius
    # Elongated olive bead tangent to circle
    art.put(site, "bead_" & $i, bead, finish,
            moveBy(x, 0'f32, z) * yaw(radians(a)) * stretch(beadR * 0.85'f32, beadR * 0.92'f32, beadR * 1.55'f32))
    # Paired crisp vertical disc reels between beads
    let aMid = a + float32(PI) / float32(count)
    for dr in [-0.012'f32, 0.012'f32]:
      let ar = aMid + dr * (0.14'f32 / max(radius, 0.05'f32))
      art.put(site, "reel_" & $i & "_" & (if dr < 0: "a" else: "b"), bead, finish,
              moveBy(cos(ar) * radius, 0'f32, -sin(ar) * radius) * yaw(radians(ar)) *
              stretch(beadR * 1.02'f32, beadR * 1.08'f32, beadR * 0.34'f32))

# ---------------------------------------------------------------------------
# 4. Full Carved Corinthian / Composite Capital (Replaces Smooth Lathe!)
# ---------------------------------------------------------------------------
proc addCorinthianCapital*(art: var Sculpture, site: Mount,
                           shaftRadius = 0.115'f32, height = 0.36'f32,
                           finish: Finish) =
  ## True carved Corinthian / Composite architectural capital:
  ## - Carved bead-and-reel astragal necking collar
  ## - Flaring kalathos bell core
  ## - Double staggered tier of 16 curving, serrated 3D acanthus leaves with nodding tips
  ## - 8 diagonal pairs of logarithmic-spiral Ionic volutes supporting the corners
  ## - Concave-sided moulded Corinthian abacus with central carved fleuron rosette!
  let r = shaftRadius
  # 1. Bead-and-reel necking astragal
  art.addBeadAndReelRing(site.child("astragal", moveBy(0'f32, 0.014'f32, 0'f32)), r * 1.04'f32, r * 0.105'f32, 16, finish)

  # 2. Flaring kalathos bell core
  let bell = revolve(@[
    (r * 0.96'f32, 0.01'f32),
    (r * 1.00'f32, height * 0.25'f32),
    (r * 1.12'f32, height * 0.58'f32),
    (r * 1.32'f32, height * 0.80'f32),
    (r * 1.38'f32, height * 0.86'f32)
  ], 28)
  art.put(site, "kalathos_bell", bell, finish)

  # 3. Lower tier of 8 curving 3D acanthus leaves
  let leafLow = acanthusLeafMesh(length = height * 0.52'f32, width = r * 0.86'f32,
                                 curlForward = r * 0.44'f32, droopTip = r * 0.18'f32,
                                 thickness = 0.014'f32, lobes = 4, nu = 12, nv = 16)
  for i in 0..<8:
    let a = float32(i) * float32(PI) * 0.25'f32
    art.put(site, "acanthus_low_" & $i, leafLow, finish,
            yaw(radians(a)) * moveBy(0'f32, 0.018'f32, r * 0.96'f32))

  # 4. Upper taller staggered tier of 8 deeply overhanging 3D acanthus leaves
  let leafHigh = acanthusLeafMesh(length = height * 0.78'f32, width = r * 0.92'f32,
                                  curlForward = r * 0.62'f32, droopTip = r * 0.26'f32,
                                  thickness = 0.015'f32, lobes = 5, nu = 12, nv = 18)
  for i in 0..<8:
    let a = (float32(i) + 0.5'f32) * float32(PI) * 0.25'f32
    art.put(site, "acanthus_high_" & $i, leafHigh, finish,
            yaw(radians(a)) * moveBy(0'f32, 0.045'f32, r * 0.98'f32))

  # 5. Four corner pairs of spiraling logarithmic Ionic volutes curling under the abacus!
  let volute = ionicVoluteMesh(outerRadius = r * 0.52'f32, thickness = r * 0.30'f32, turns = 2.0'f32, steps = 40)
  let volEye = ball(r * 0.13'f32, 10, 8)
  for c in 0..<4:
    let a = float32(c) * float32(PI) * 0.5'f32 + float32(PI) * 0.25'f32
    let vSite = site.child("volute_" & $c, yaw(radians(a)) * moveBy(0'f32, height * 0.78'f32, r * 1.48'f32))
    art.put(vSite, "scroll_L", volute, finish, moveBy(-r * 0.24'f32, 0'f32, 0'f32) * yaw(radians(0.28'f32)))
    art.put(vSite, "scroll_R", volute, finish, moveBy( r * 0.24'f32, 0'f32, 0'f32) * yaw(radians(-0.28'f32)) * stretch(-1'f32, 1'f32, 1'f32))
    art.put(vSite, "eye_L", volEye, finish, moveBy(-r * 0.24'f32, 0'f32, r * 0.10'f32))
    art.put(vSite, "eye_R", volEye, finish, moveBy( r * 0.24'f32, 0'f32, r * 0.10'f32))

  # 6. Moulded concave-sided Corinthian abacus slab (classic inward-sweeping faces!)
  let abHalf = r * 1.62'f32
  let abCurve = r * 0.22'f32
  var abPoly: seq[array[2, float32]]
  let edgeSteps = 6
  # Build 4 inward-curving concave edges in XY (then rotate horizontal)
  for side in 0..<4:
    let a0 = float32(side) * float32(PI) * 0.5'f32 - float32(PI) * 0.25'f32
    let a1 = a0 + float32(PI) * 0.5'f32
    let p0 = [cos(a0) * abHalf * 1.35'f32, sin(a0) * abHalf * 1.35'f32]
    let p1 = [cos(a1) * abHalf * 1.35'f32, sin(a1) * abHalf * 1.35'f32]
    let midN = [cos((a0 + a1) * 0.5'f32), sin((a0 + a1) * 0.5'f32)]
    for k in 0..<edgeSteps:
      let t = float32(k) / float32(edgeSteps)
      let bow = sin(t * float32(PI)) * abCurve
      abPoly.add [p0[0] + (p1[0] - p0[0]) * t - midN[0] * bow,
                  p0[1] + (p1[1] - p0[1]) * t - midN[1] * bow]
  let abMesh = toSculptMesh(mp.chiselDisplace(mp.extrudePolygon(abPoly, height * 0.14'f32, 0.0'f32),
                            chipAmp = 0.0028'f32, freq = 22.0'f32, seed = 41'u32))
  art.put(site, "abacus_slab", abMesh, finish,
          moveBy(0'f32, height * 0.86'f32, 0'f32) * pitch(radians(-float32(PI) * 0.5'f32)))

  # 7. Central carved fleuron rosette nestled in the concave front face of the abacus!
  let fleuron = carvedRosetteMesh(r * 0.34'f32, r * 0.18'f32, 20)
  art.put(site, "abacus_fleuron", fleuron, finish,
          moveBy(0'f32, height * 0.92'f32, abHalf * 0.96'f32))

# ---------------------------------------------------------------------------
# 5. Razor-Crisp Parametric Baroque Scallop Shell + Console Keystone
# ---------------------------------------------------------------------------
proc chiselSculptMesh*(mesh: Mesh, chipAmp = 0.0028'f32, freq = 18.0'f32,
                       seed: uint32 = 1'u32): Mesh =
  ## Universal seam-safe hand-chisel displacement for any Sculpt `Mesh` (cornices,
  ## abacuses, plinths, carved stonework). Keeps hard creases 100% watertight.
  if mesh == nil or mesh.triangles.len == 0 or chipAmp <= 1e-6'f32:
    return mesh
  var raw = mp.RawMesh(
    vertices: newSeq[mp.Vec3f](mesh.vertices.len),
    normals: newSeq[mp.Vec3f](mesh.normals.len),
    uv: mesh.uv,
    triangles: mesh.triangles
  )
  for i, v in mesh.vertices: raw.vertices[i] = [v.x, v.y, v.z]
  for i, n in mesh.normals: raw.normals[i] = [n.x, n.y, n.z]
  toSculptMesh(mp.chiselDisplace(raw, chipAmp = chipAmp, freq = freq, seed = seed))

proc scallopShellMesh*(radius = 0.135'f32, depth = 0.052'f32, ribs = 9,
                       nu = 44, nv = 14): Mesh =
  ## Razor-crisp carved Baroque fluted scallop shell (`coquille`) built as a solid
  ## double-sided parametric relief fan: deep alternating semicircular flutes,
  ## scalloped undulating outer rim, and curved concave cup cupping forward in +Z.
  let cols = max(24, nu)
  let rows = max(8, nv)
  let piF = float32(PI)
  let ringN = cols * 2

  result = patch(ringN, rows, proc(u, v: float32): Point[Local] =
    # Wrap smoothly 360 deg around shell cross-section (theta in [0, 2*PI])
    let theta = u * float32(2.0 * PI)
    let s = 0.5'f32 - 0.5'f32 * cos(theta)  # 0..1 across fan width (-82 deg .. +82 deg)
    let sideSin = sin(theta)                # +1 front carved face, 0 rim, -1 back face
    let fanAng = (s - 0.5'f32) * piF * 0.94'f32
    # Deeply fluted radiating shell ribs (sin^2 gives crisp narrow troughs & bold rounded crests!)
    let ribWave = pow(abs(sin(s * float32(ribs) * piF)), 0.85'f32)
    let rRad = radius * (0.14'f32 + 0.86'f32 * v) * (0.86'f32 + 0.14'f32 * ribWave * smoothstepF(0.18'f32, 0.92'f32, v))
    let x = sin(fanAng) * rRad
    let y = cos(fanAng) * rRad
    # Classical Baroque concave-to-convex shell arch cupping forward cleanly along +Z
    let archBow = depth * 0.48'f32 * sin(v * piF * 0.82'f32) * (0.55'f32 + 0.45'f32 * cos(fanAng))
    let fluteZ = depth * 0.52'f32 * ribWave * smoothstepF(0.08'f32, 0.72'f32, v)
    let thick = depth * (0.16'f32 + 0.20'f32 * (1.0'f32 - 0.55'f32 * v))
    let z = archBow + sideSin * thick + max(0'f32, sideSin) * fluteZ
    localPoint(x, y, z),
    wrapU = true, wrapV = false)
proc sculptedBaroqueCartoucheMesh*(width = 0.20'f32, height = 0.28'f32,
                                   depth = 0.075'f32, cells = 52): Mesh =
  ## High-resolution implicit SDF Baroque scallop-shell & classical oval cartouche medallion.
  ## Crisp 11-flute radiating scallop shell + sharply beveled oval shield + beaded torus border.
  let hw = width * 0.5'f32
  let hh = height * 0.5'f32
  let d = depth
  func evalCartouche(x, y, z, hw, hh, d: float32): float32 {.inline.} =
    let minR = min(hw, hh)
    # 1. Crisp beveled oval cartouche shield
    let nx = x / max(hw * 0.66'f32, 1e-4'f32)
    let ny = (y + hh * 0.14'f32) / max(hh * 0.58'f32, 1e-4'f32)
    let rOval = hypot(nx, ny)
    let shieldFace = max((rOval - 1.0'f32) * minR * 0.52'f32, abs(z - d * 0.34'f32) - d * 0.28'f32)
    # Slight domed convex polish on shield center
    let shieldDome = shieldFace - d * 0.16'f32 * max(0'f32, 1.0'f32 - rOval * rOval)

    # 2. Crisp moulded double-rolled oval border frame around shield
    let frameRad = abs(rOval - 1.06'f32) * minR * 0.58'f32
    let frameRing = hypot(frameRad, z - d * 0.42'f32) - minR * 0.115'f32

    # 3. Sharp 11-flute radiating Baroque scallop shell crowning the top!
    let sy = y - hh * 0.36'f32
    let sRho = hypot(x, sy)
    let sAng = arctan2(sy, x)
    # Deep sharp-crested scallop flutes fanning across upper semicircle (C-infinity periodic!)
    let fluteWave = pow(0.5'f32 + 0.5'f32 * cos(sAng * 12.0'f32), 1.35'f32)
    let shellR = hw * (0.80'f32 + 0.16'f32 * fluteWave)
    let shellThick = d * (0.34'f32 + 0.48'f32 * fluteWave) *
                     clamp(1.0'f32 - (sRho / max(hw, 1e-4'f32)) * 0.25'f32, 0.35'f32, 1.0'f32)
    let shellMask = max(sRho - shellR, max(-sy - hh * 0.10'f32, abs(z - shellThick * 0.48'f32) - shellThick * 0.52'f32))
    # Crisp hinge knuckle at shell base
    let hinge = hypot(hypot(x * 1.15'f32, sy + hh * 0.04'f32) - hw * 0.14'f32, z - d * 0.52'f32) - minR * 0.12'f32

    # Crisp smooth-min so carved ridges stay sharp without pinching surface-net quads
    let k = minR * 0.082'f32
    let h1 = clamp(0.5'f32 + 0.5'f32 * (frameRing - shieldDome) / k, 0'f32, 1'f32)
    let u1 = frameRing + (shieldDome - frameRing) * h1 - k * h1 * (1'f32 - h1)
    let h2 = clamp(0.5'f32 + 0.5'f32 * (shellMask - u1) / k, 0'f32, 1'f32)
    let u2 = shellMask + (u1 - shellMask) * h2 - k * h2 * (1'f32 - h2)
    let h3 = clamp(0.5'f32 + 0.5'f32 * (hinge - u2) / k, 0'f32, 1'f32)
    let u3 = hinge + (u2 - hinge) * h3 - k * h3 * (1'f32 - h3)
    max(u3, -z - d * 0.12'f32)

  let vol: Volume = proc(inputs: seq[Vec4]): seq[Jet] =
    result = newSeq[Jet](inputs.len)
    let eps = min(hw, hh) * 0.012'f32
    for i, p in inputs:
      let v0 = evalCartouche(p[0], p[1], p[2], hw, hh, d)
      let gx = (evalCartouche(p[0] + eps, p[1], p[2], hw, hh, d) - evalCartouche(p[0] - eps, p[1], p[2], hw, hh, d)) / (2'f32 * eps)
      let gy = (evalCartouche(p[0], p[1] + eps, p[2], hw, hh, d) - evalCartouche(p[0], p[1] - eps, p[2], hw, hh, d)) / (2'f32 * eps)
      let gz = (evalCartouche(p[0], p[1], p[2] + eps, hw, hh, d) - evalCartouche(p[0], p[1], p[2] - eps, hw, hh, d)) / (2'f32 * eps)
      result[i] = Jet(value: v0, d: [gx, gy, gz, 0'f32])

  contour(vol, localPoint(-hw * 1.48'f32, -hh * 1.48'f32, -d * 0.85'f32),
          localPoint(hw * 1.48'f32, hh * 1.78'f32, d * 1.75'f32), cells, seconds(0))

proc addSculptedConsoleKeystone*(art: var Sculpture, site: Mount,
                                 width = 0.30'f32, height = 0.52'f32, depth = 0.22'f32,
                                 finish: Finish, cartoucheMesh: Mesh = nil) =
  ## Grand museum-grade Baroque console keystone:
  ## S-scroll stone console body + paired cheek volutes + sculpted curving acanthus leaf
  ## hugging the lower belly + razor-crisp parametric fluted Baroque scallop shell +
  ## framed cabochon cartouche medallion + chiseled egg-and-dart crown cap!
  let consoleBody = scrollCorbelMesh(height = height * 0.92'f32, depth = depth, width = width * 0.86'f32)
  art.put(site, "console_core", consoleBody, finish, moveBy(0'f32, height * 0.46'f32, 0'f32))

  # Paired carved logarithmic volute scrolls mounted flush on BOTH left and right console cheeks!
  let cheekVolHi = ionicVoluteMesh(outerRadius = depth * 0.44'f32, thickness = 0.048'f32, turns = 2.15'f32, steps = 44)
  let cheekVolLo = ionicVoluteMesh(outerRadius = depth * 0.28'f32, thickness = 0.040'f32, turns = 1.95'f32, steps = 34)
  for sIdx, sgn in [-1'f32, 1'f32]:
    let cx = sgn * (width * 0.44'f32)
    art.put(site, "cheek_vol_hi_" & $sIdx, cheekVolHi, finish,
            moveBy(cx, height * 0.26'f32, depth * 0.58'f32) * yaw(radians(sgn * float32(PI) * 0.5'f32)))
    art.put(site, "cheek_vol_lo_" & $sIdx, cheekVolLo, finish,
            moveBy(cx, -height * 0.28'f32, depth * 0.30'f32) * yaw(radians(sgn * float32(PI) * 0.5'f32)))

  # Grand sculpted 3D acanthus leaf springing upward from the console foot with its ribbed face outward (+Z)!
  let bellyLeaf = acanthusLeafMesh(length = height * 0.48'f32, width = width * 0.84'f32,
                                   curlForward = depth * 0.30'f32, droopTip = 0.032'f32,
                                   thickness = 0.020'f32, lobes = 5, nu = 16, nv = 22)
  art.put(site, "belly_acanthus", bellyLeaf, finish,
          moveBy(0'f32, -height * 0.44'f32, depth * 0.56'f32) * pitch(radians(0.14'f32)))

  # Razor-crisp carved Baroque fluted scallop shell (`coquille`) crowning the upper keystone!
  let shell = scallopShellMesh(radius = width * 0.52'f32, depth = 0.056'f32, ribs = 9)
  art.put(site, "baroque_shell", shell, finish,
          moveBy(0'f32, height * 0.22'f32, depth * 0.90'f32) * pitch(radians(-0.14'f32)))
  # Framed oval cabochon shield + carved moulded torus surround + flanking volute ears!
  let ovalRing = torus(width * 0.28'f32, 0.019'f32, 28, 12)
  art.put(site, "cartouche_frame", ovalRing, finish,
          moveBy(0'f32, height * 0.04'f32, depth * 0.95'f32) *
          pitch(radians(float32(PI) * 0.5'f32)) * stretch(0.95'f32, 1.0'f32, 1.25'f32))
  art.put(site, "cartouche_cabochon", ball(width * 0.25'f32, 24, 16), finish,
          moveBy(0'f32, height * 0.04'f32, depth * 0.94'f32) * stretch(0.92'f32, 1.22'f32, 0.42'f32))
  let earVol = ionicVoluteMesh(outerRadius = width * 0.16'f32, thickness = 0.024'f32, turns = 1.85'f32, steps = 28)
  for sIdx, sgn in [-1'f32, 1'f32]:
    art.put(site, "cartouche_ear_" & $sIdx, earVol, finish,
            moveBy(sgn * width * 0.30'f32, height * 0.08'f32, depth * 0.92'f32) *
            stretch(sgn, 1'f32, 1'f32))
  # Central hinge boss tying shell to cartouche frame
  art.put(site, "shell_hinge", ball(0.026'f32, 14, 10), finish,
          moveBy(0'f32, height * 0.21'f32, depth * 0.98'f32))
  discard cartoucheMesh

  # Chiseled overhanging classical cap with carved egg-and-dart bed moulding!
  let capW = width * 1.48'f32
  let capD = depth + 0.095'f32
  art.put(site, "key_abacus_top",
          chiseledStoneBlock(vec3(capW, 0.064'f32, capD), bevel = 0.011'f32, chipAmp = 0.0032'f32, subdivSteps = 3, seed = 73'u32),
          finish, moveBy(0'f32, height * 0.52'f32, capD * 0.45'f32))
  art.addEggAndDartRow(site.child("key_egg_dart", moveBy(0'f32, height * 0.455'f32, depth * 0.88'f32)),
                       capW * 0.88'f32, 0.068'f32, 0.056'f32, 0.048'f32, finish)

# ---------------------------------------------------------------------------
# 6. Catenary Carved Stone Laurel Swag / Festoon (Lush Overlapping Botanical Leaves!)
# ---------------------------------------------------------------------------
proc addLaurelSwag*(art: var Sculpture, site: Mount,
                    span = 0.95'f32, sag = 0.28'f32, reliefZ = 0.065'f32,
                    finish: Finish) =
  ## Lush carved stone laurel festoon / botanical garland with dense overlapping 3D veined
  ## laurel leaves, clustered berries, tie rosettes, and fluttering carved stone ribbons!
  let nPairs = max(12, int(round(span / 0.048'f32)))
  let leaf = acanthusLeafMesh(length = 0.165'f32, width = 0.078'f32,
                              curlForward = 0.032'f32, droopTip = 0.016'f32,
                              thickness = 0.014'f32, lobes = 3, nu = 10, nv = 12)
  let berry = ball(0.017'f32, 10, 8)
  # Slender recessed garland core stem hidden inside the dense overlapping leaf clusters!
  let coreCurve: Curve = proc(t: float32): Point[Local] =
    let u = (t - 0.5'f32) * 2.0'f32
    let x = u * span * 0.5'f32
    let y = -sag * (1.0'f32 - u * u)
    let z = reliefZ * (0.35'f32 + 0.45'f32 * (1.0'f32 - u * u))
    localPoint(x, y, z)
  let coreMesh = sweep(coreCurve, proc(t: float32): float32 =
    let u = (t - 0.5'f32) * 2.0'f32
    0.012'f32 + 0.014'f32 * (1.0'f32 - u * u), 24, 8)
  art.put(site, "swag_core", coreMesh, finish)

  # Dense shingled bouquets of 4 overlapping 3D laurel leaves per station fanning outward!
  for i in 0..<nPairs:
    let t = (float32(i) + 0.5'f32) / float32(nPairs)
    let u = (t - 0.5'f32) * 2.0'f32
    let fullness = 0.56'f32 + 0.62'f32 * (1.0'f32 - u * u)
    let x = u * span * 0.5'f32
    let y = -sag * (1.0'f32 - u * u)
    let z = reliefZ * (0.42'f32 + 0.58'f32 * (1.0'f32 - u * u))
    let slope = arctan2(2.0'f32 * sag * u, span * 0.5'f32)
    let dirSign = if u >= 0'f32: 1.0'f32 else: -1.0'f32
    for k, angOff in [-0.72'f32, -0.24'f32, 0.24'f32, 0.72'f32]:
      let yawA = angOff * 0.52'f32
      let rollA = slope - dirSign * float32(PI) * 0.5'f32 + angOff * 0.58'f32
      let pitchA = 0.22'f32 - 0.14'f32 * abs(angOff)
      art.put(site, "swag_leaf_" & $i & "_" & $k, leaf, finish,
              moveBy(x, y, z + 0.008'f32) * roll(radians(rollA)) * yaw(radians(yawA)) * pitch(radians(pitchA)) *
              stretch(fullness, fullness, fullness))
    if i mod 2 == 1:
      for bIdx, bOff in [-0.016'f32, 0.016'f32]:
        art.put(site, "swag_berry_" & $i & "_" & $bIdx, berry, finish,
                moveBy(x + bOff, y - 0.012'f32, z + 0.044'f32 * fullness))

  # Carved tie rosettes & waving stone ribbon tails at both suspension points!
  let tieRosette = carvedRosetteMesh(0.056'f32, 0.028'f32, 20)
  for sIdx, sgn in [-1'f32, 1'f32]:
    let rx = sgn * span * 0.5'f32
    art.put(site, "tie_rosette_" & $sIdx, tieRosette, finish, moveBy(rx, 0'f32, reliefZ * 0.45'f32))
    let ribbonCurve: Curve = proc(t: float32): Point[Local] =
      localPoint(sgn * (0.018'f32 * sin(t * float32(PI) * 2.2'f32)),
                 -t * sag * 1.18'f32,
                 reliefZ * 0.35'f32 + 0.016'f32 * sin(t * float32(PI) * 1.8'f32))
    let ribSec: Section = proc(across, along: float32): array[2, float32] =
      let a = across * float32(2.0 * PI)
      let w = 0.022'f32 * (0.75'f32 + 0.45'f32 * along)
      [cos(a) * w, sin(a) * 0.008'f32]
    art.put(site, "ribbon_" & $sIdx, skin(ribbonCurve, ribSec, 16, 8), finish, moveBy(rx, -0.02'f32, 0'f32))

# ---------------------------------------------------------------------------
# 7. Real 3D Chiseled Stone Masonry & Rusticated Drafted-Margin Voussoirs
# ---------------------------------------------------------------------------
proc chiseledStoneBlock*(size: Vec3, bevel = 0.012'f32, chipAmp = 0.0045'f32,
                         subdivSteps = 3, seed: uint32 = 1'u32): Mesh =
  ## Subdivided, beveled 3D limestone ashlar block with subtle hand-chiseled edge chipping
  ## and organic face relief so raking sunlight reveals real carved stone, never CAD slabs!
  let base = blockMesh(size, metres(min(bevel, min(size[0], min(size[1], size[2])) * 0.35'f32)), max(2, subdivSteps))
  let hx = size[0] * 0.5'f32
  let hy = size[1] * 0.5'f32
  let hz = size[2] * 0.5'f32
  deform(base, proc(p: Point[Local], u, v: float32): Point[Local] =
    # Stronger organic chiseling along corners/edges, gentle tooling across flat faces
    let ex = clamp((abs(p.x) / max(hx, 1e-4'f32) - 0.72'f32) / 0.28'f32, 0'f32, 1'f32)
    let ey = clamp((abs(p.y) / max(hy, 1e-4'f32) - 0.72'f32) / 0.28'f32, 0'f32, 1'f32)
    let ez = clamp((abs(p.z) / max(hz, 1e-4'f32) - 0.72'f32) / 0.28'f32, 0'f32, 1'f32)
    let edgeMask = clamp(ex * ey + ey * ez + ez * ex, 0'f32, 1'f32)
    let n1 = smoothNoise3(vec3(p.x * 16.0'f32, p.y * 16.0'f32, p.z * 16.0'f32), seed)
    let n2 = smoothNoise3(vec3(p.x * 38.0'f32, p.y * 38.0'f32, p.z * 38.0'f32), seed + 71'u32)
    let dFace = (n1 * 0.65'f32 + n2 * 0.35'f32) * chipAmp * (0.28'f32 + 0.72'f32 * edgeMask)
    # Slightly erode outward corners inward (authentic weathered stone arris chipping!)
    let erode = -max(0'f32, n1) * chipAmp * 0.95'f32 * edgeMask
    let radial = vec3(p.x / max(hx, 1e-4'f32), p.y / max(hy, 1e-4'f32), p.z / max(hz, 1e-4'f32))
    let rLen = max(length(radial), 1e-4'f32)
    let dir = radial * (1.0'f32 / rLen)
    localPoint(p.x + dir[0] * (dFace + erode),
               p.y + dir[1] * (dFace + erode),
               p.z + dir[2] * (dFace + erode)))

proc addChiseledVoussoirs*(art: var Sculpture, site: Mount,
                           openingWidth, archRise, ringWidth, projection: float32,
                           archKind: ArchKind, count: int,
                           finish: Finish, seed: uint32 = 17'u32) =
  ## Real 3D beveled, drafted-margin rusticated arch voussoirs (each stone has a crisp
  ## recessed perimeter margin framing a slightly proud pillow-faced chiseled boss!).
  let n = max(9, if count mod 2 == 0: count + 1 else: count)
  let centerIdx = n div 2
  let curve = sampleArchCurve(openingWidth, archRise, archKind, n * 2)
  for i in 0..<n:
    if i == centerIdx: continue
    let k0 = i * 2
    let k1 = k0 + 2
    let p0 = curve.pts[k0]; let p1 = curve.pts[k1]
    let n0 = curve.nrms[k0]; let n1 = curve.nrms[k1]
    let tVec = [p1[0] - p0[0], p1[1] - p0[1]]
    let tLen = max(hypot(tVec[0], tVec[1]), 1e-4'f32)
    let gap = 0.011'f32 / tLen
    let aIn = [p0[0] + tVec[0] * gap, p0[1] + tVec[1] * gap]
    let bIn = [p1[0] - tVec[0] * gap, p1[1] - tVec[1] * gap]
    let alt = if (i mod 2 == 0): 1.0'f32 else: 1.18'f32
    let rW = ringWidth * alt
    let aOut = [aIn[0] + n0[0] * rW, aIn[1] + n0[1] * rW]
    let bOut = [bIn[0] + n1[0] * rW, bIn[1] + n1[1] * rW]
    let zJitter = (hashF(int32(i), 3, 7, seed) - 0.5'f32) * 0.008'f32

    # Drafted stone bed
    let bed = extrudeConcaveMesh([aIn, bIn, bOut, aOut], projection * 0.62'f32 + 0.025'f32 + zJitter, -0.025'f32)
    art.put(site, "voussoir_bed_" & $i, bed, finish)

    # Proud beveled pillowed boss panel inset 20mm inside the drafted stone margins!
    let cX = (aIn[0] + bIn[0] + aOut[0] + bOut[0]) * 0.25'f32
    let cY = (aIn[1] + bIn[1] + aOut[1] + bOut[1]) * 0.25'f32
    proc shrinkToward(pt: array[2, float32], cx, cy, f: float32): array[2, float32] =
      [cx + (pt[0] - cx) * f, cy + (pt[1] - cy) * f]
    let bossOutline = [
      shrinkToward(aIn, cX, cY, 0.78'f32),
      shrinkToward(bIn, cX, cY, 0.78'f32),
      shrinkToward(bOut, cX, cY, 0.78'f32),
      shrinkToward(aOut, cX, cY, 0.78'f32)
    ]
    let boss = extrudeConcaveMesh(bossOutline, projection * 0.44'f32, projection * 0.58'f32 + zJitter)
    art.put(site, "voussoir_boss_" & $i, boss, finish)

# ---------------------------------------------------------------------------
# 8. Forged Wrought-Iron Arabesque Fanlight Grille (Replaces Straight Sticks!)
# ---------------------------------------------------------------------------
proc addWroughtIronArchGrille*(art: var Sculpture, site: Mount,
                               span, rise: float32,
                               ironFinish, brassFinish: Finish) =
  ## Forged 19th-century wrought-iron arched transom grille:
  ## concentric forged iron arch ribs, paired logarithmic-spiral C-scrolls & S-scrolls,
  ## and a central gilded-brass sunburst floral medallion!
  let half = span * 0.5'f32
  let rBar = 0.011'f32
  # Outer & inner concentric forged iron arch ribs
  for k, scale in [0.95'f32, 0.44'f32]:
    let rib = sweep(proc(t: float32): Point[Local] =
      let a = float32(PI) * (1.0'f32 - t)
      localPoint(cos(a) * half * scale, sin(a) * rise * scale, 0.0'f32),
      proc(t: float32): float32 = (if k == 0: rBar * 1.35'f32 else: rBar), 28, 8)
    art.put(site, "grille_arc_" & $k, rib, ironFinish)

  # Forged horizontal base bar
  art.put(site, "grille_base", blockMesh(vec3(span * 0.96'f32, rBar * 2.2'f32, rBar * 2.2'f32), metres(0.003'f32), 1),
          ironFinish, moveBy(0'f32, rBar, 0'f32))

  # 5 radiating paired forged-iron C-scroll arabesques filling the arched zone!
  let scrollUnit = sweep(proc(t: float32): Point[Local] =
    # Graceful forged C-scroll with curled volute hooks at both ends
    let u = (t - 0.5'f32) * 2.0'f32
    let th = u * float32(PI) * 1.45'f32
    let spiralEnv = 1.0'f32 - 0.38'f32 * abs(u)
    let x = 0.068'f32 * sin(th) * spiralEnv
    let y = 0.145'f32 * u + 0.035'f32 * cos(th)
    localPoint(x, y, 0.0'f32),
    proc(t: float32): float32 = 0.0085'f32, 24, 6)

  let nCells = 5
  let midR = (half + rise) * 0.345'f32
  let finBall = ball(0.018'f32, 10, 8)
  for i in 0..<nCells:
    let a = float32(PI) * (float32(i) + 0.5'f32) / float32(nCells)
    let ca = cos(a); let sa = sin(a)
    let rotZ = a - float32(PI) * 0.5'f32
    let sx = ca * half * 0.69'f32
    let sy = sa * rise * 0.69'f32
    let cScale = clamp(midR / 0.34'f32, 0.65'f32, 1.35'f32)
    # Mirrored pair of C-scrolls forming a heart/lyre baroque arabesque in each sector!
    art.put(site, "arabesque_L_" & $i, scrollUnit, ironFinish,
            moveBy(sx, sy, 0'f32) * roll(radians(rotZ)) * moveBy(-0.048'f32 * cScale, 0'f32, 0'f32) *
            stretch(cScale, cScale, 1'f32))
    art.put(site, "arabesque_R_" & $i, scrollUnit, ironFinish,
            moveBy(sx, sy, 0'f32) * roll(radians(rotZ)) * moveBy( 0.048'f32 * cScale, 0'f32, 0'f32) *
            stretch(-cScale, cScale, 1'f32))
    # Forged iron spear divider + brass collar bead between lyre scrolls
    let ribA = float32(PI) * float32(i + 1) / float32(nCells)
    if i < nCells - 1:
      let radLen = hypot(cos(ribA) * half * 0.94'f32, sin(ribA) * rise * 0.94'f32)
      let rZ = ribA - float32(PI) * 0.5'f32
      let barM = blockMesh(vec3(0.016'f32, radLen, 0.016'f32), metres(0.003'f32), 1)
      art.put(site, "grille_spoke_" & $i, barM, ironFinish,
              moveBy(cos(ribA) * half * 0.47'f32, sin(ribA) * rise * 0.47'f32, 0'f32) * roll(radians(rZ)))
      art.put(site, "grille_brass_knot_" & $i, finBall, brassFinish,
              moveBy(cos(ribA) * half * 0.44'f32, sin(ribA) * rise * 0.44'f32, 0'f32))

  # Refined central antique-bronze floral medallion at the transom hub
  let hubRosette = carvedRosetteMesh(min(half, rise) * 0.14'f32, 0.028'f32, 24)
  art.put(site, "grille_hub_rosette", hubRosette, brassFinish, moveBy(0'f32, 0.035'f32, 0.008'f32))

# ---------------------------------------------------------------------------
# 9. Draped Interior Curtains (Real 3D Depth Behind Wavy Antique Glass!)
# ---------------------------------------------------------------------------
proc addDrapedInteriorCurtains*(art: var Sculpture, site: Mount,
                                width, height: float32,
                                curtainFinish: Finish) =
  ## Softly pleated, tie-back draped interior curtains visible behind window glazing
  ## so windows read as living architectural rooms instead of flat grey mirrors!
  for sIdx, sgn in [-1'f32, 1'f32]:
    let drape = patch(16, 20, proc(u, v: float32): Point[Local] =
      let pinch = 1.0'f32 - 0.36'f32 * exp(-pow((v - 0.38'f32) * 4.2'f32, 2.0'f32))
      let wSpan = width * 0.44'f32 * pinch
      let x = sgn * (width * 0.50'f32 - wSpan * u)
      let fold = 0.048'f32 * sin(u * float32(PI) * 5.0'f32 + 0.4'f32 * v) * (0.35'f32 + 0.65'f32 * (1.0'f32 - v))
      let y = v * height
      localPoint(x, y, fold))
    art.put(site, "curtain_" & $sIdx, drape, curtainFinish)
