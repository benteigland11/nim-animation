## Pure Architectural Ornament Stamping Frame & Clipped Masonry Layout Solver.
##
## Coordinate Frame (Cartesian, right-handed):
## - Wall / Planar Space: Origin at bottom-center of the wall or path local frame.
##   +X: right across wall width, +Y: vertically up, +Z: outward toward viewer.
## - Ring / Cylindrical Space: Origin at ring center on the Y axis.
##   Radial outward lies in XZ (`cos(angle), 0, -sin(angle)`), +Y up.
## - Units: dimensionless caller units (metres or millimetres consistently).
import std/[algorithm, math]

type
  Vec2f* = array[2, float32]
  Vec3f* = array[3, float32]

  StampFrame* = object
    pos*: Vec3f        ## World/local placement position of stamped motif.
    tangent*: Vec3f    ## Unit tangent direction along path/ring/curve.
    normal*: Vec3f     ## Unit outward normal direction.
    binormal*: Vec3f   ## Unit third orthogonal axis completing right-handed basis.
    t*: float32        ## Normalized arc-length parameter in [0, 1].
    angleRad*: float32 ## Convenience planar angle in radians (yaw for rings, roll for XY curves).
    index*: int        ## Zero-based station index.

  WallOpeningKind* = enum
    woRect
    woSemicircularArch
    woPointedArch

  WallOpening* = object
    kind*: WallOpeningKind
    centerX*: float32  ## Horizontal center offset relative to wall center.
    sillY*: float32    ## Bottom edge height from wall base (>= 0).
    springY*: float32  ## Arch springline height (or top of rectangular opening).
    width*: float32    ## Clear horizontal opening width (> 0).
    archRise*: float32 ## Height of arch above springY (0 for woRect).

  MasonryBlock* = object
    centerX*: float32     ## Horizontal block center.
    centerY*: float32     ## Vertical block center.
    width*: float32       ## Net block width after mortar gap subtraction.
    height*: float32      ## Net block height after mortar gap subtraction.
    depthJitter*: float32 ## Deterministic subtle proud/recessed depth offset.
    courseIdx*: int       ## Zero-based masonry course row index.
    blockIdx*: int        ## Zero-based global block index.
    seed*: uint32         ## Per-block deterministic RNG seed for downstream chiseling.

  RibKind* = enum
    rkDiagonal
    rkTransverse
    rkLongitudinal
    rkMeridian

  RibArc3D* = object
    kind*: RibKind
    pts*: seq[Vec3f]      ## 3D centerline stations along the structural rib.
    normals*: seq[Vec3f]  ## Unit inward/soffit normal at each station (points toward viewer inside vault/dome).

  BalustradeLayout* = object
    newelFrames*: seq[StampFrame]    ## Start, intermediate, and end newel post stations.
    balusterFrames*: seq[StampFrame] ## Evenly spaced turned baluster stations between newels.
    bayCount*: int                   ## Number of rail bays separated by newels.

const
  LayoutEps* = 1e-6'f32

func add3(a, b: Vec3f): Vec3f {.inline.} =
  [a[0] + b[0], a[1] + b[1], a[2] + b[2]]

func sub3(a, b: Vec3f): Vec3f {.inline.} =
  [a[0] - b[0], a[1] - b[1], a[2] - b[2]]

func mul3(a: Vec3f, s: float32): Vec3f {.inline.} =
  [a[0] * s, a[1] * s, a[2] * s]

func cross3(a, b: Vec3f): Vec3f {.inline.} =
  [a[1] * b[2] - a[2] * b[1],
   a[2] * b[0] - a[0] * b[2],
   a[0] * b[1] - a[1] * b[0]]

func len3(a: Vec3f): float32 {.inline.} =
  sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2])

func norm3(a: Vec3f, fallback: Vec3f = [0'f32, 1'f32, 0'f32]): Vec3f {.inline.} =
  let l = len3(a)
  if l > LayoutEps: mul3(a, 1'f32 / l) else: fallback

func hashLayoutU32(a, b, seed: uint32): uint32 {.inline.} =
  var h = a * 0x27d4eb2d'u32 xor b * 0x165667b1'u32 xor (seed * 0x9e3779b9'u32)
  h = (h xor (h shr 16)) * 0x7feb352d'u32
  h = (h xor (h shr 15)) * 0x846ca68b'u32
  h xor (h shr 16)

func computeLineFrames*(p0, p1: Vec3f, pitch: float32,
                        upDir: Vec3f = [0'f32, 1'f32, 0'f32],
                        minCount = 1, margin = 0.0'f32): seq[StampFrame] =
  ## Computes evenly spaced right-handed ornament frames along segment `p0 -> p1`.
  ## Tangent points along `p0 -> p1`, normal points outward (`cross(tangent, upDir)`),
  ## and binormal points along corrected `upDir`.
  let d = sub3(p1, p0)
  let totalLen = len3(d)
  if totalLen <= LayoutEps or pitch <= LayoutEps: return
  let usable = max(0'f32, totalLen - 2.0'f32 * margin)
  let count = max(minCount, int(round(usable / pitch)))
  let tanV = norm3(d, [1'f32, 0'f32, 0'f32])
  let upV = norm3(upDir)
  let nrmV = norm3(cross3(tanV, upV), [0'f32, 0'f32, 1'f32])
  let binV = norm3(cross3(nrmV, tanV), upV)
  let yawAng = arctan2(nrmV[0], nrmV[2])

  for i in 0..<count:
    let frac = (float32(i) + 0.5'f32) / float32(count)
    let dist = margin + frac * usable
    let pos = add3(p0, mul3(tanV, dist))
    result.add StampFrame(
      pos: pos, tangent: tanV, normal: nrmV, binormal: binV,
      t: frac, angleRad: yawAng, index: i
    )

func computeRingFrames*(radius: float32, count: int,
                        yOffset = 0.0'f32, phaseRad = 0.0'f32): seq[StampFrame] =
  ## Computes `count` radially aligned ornament frames around a horizontal ring in XZ.
  ## `angleRad` matches right-handed yaw around +Y (`normal = (sin(a), 0, cos(a))`).
  if count < 1 or radius < 0'f32: return
  let twoPi = float32(2.0 * PI)
  for i in 0..<count:
    let t = float32(i) / float32(count)
    let a = phaseRad + t * twoPi
    let sa = sin(a); let ca = cos(a)
    let nrm = [sa, 0'f32, ca]
    let tanV = [ca, 0'f32, -sa]
    let binV = [0'f32, 1'f32, 0'f32]
    result.add StampFrame(
      pos: [sa * radius, yOffset, ca * radius],
      tangent: tanV, normal: nrm, binormal: binV,
      t: t, angleRad: a, index: i
    )

func computePlanarCurveFrames*(pts, normals: openArray[Vec2f],
                               count: int): seq[StampFrame] =
  ## Arc-length-uniform ornament frames along an arbitrary planar XY curve (arch,
  ## catenary swag, elliptical frame). `angleRad` is the XY roll aligning local +Y to `normal`.
  if pts.len < 2 or pts.len != normals.len or count < 1: return
  let n = pts.len
  var arc = newSeq[float32](n)
  for i in 1..<n:
    arc[i] = arc[i - 1] + hypot(pts[i][0] - pts[i - 1][0], pts[i][1] - pts[i - 1][1])
  let totalArc = arc[^1]
  if totalArc <= LayoutEps: return

  var seg = 0
  for i in 0..<count:
    let frac = (float32(i) + 0.5'f32) / float32(count)
    let targetS = frac * totalArc
    while seg < n - 2 and arc[seg + 1] < targetS:
      inc seg
    let segLen = max(arc[seg + 1] - arc[seg], LayoutEps)
    let u = clamp((targetS - arc[seg]) / segLen, 0'f32, 1'f32)
    let px = pts[seg][0] + (pts[seg + 1][0] - pts[seg][0]) * u
    let py = pts[seg][1] + (pts[seg + 1][1] - pts[seg][1]) * u
    let nx = normals[seg][0] + (normals[seg + 1][0] - normals[seg][0]) * u
    let ny = normals[seg][1] + (normals[seg + 1][1] - normals[seg][1]) * u
    let nLen = max(hypot(nx, ny), LayoutEps)
    let ux = nx / nLen; let uy = ny / nLen
    let tx = pts[seg + 1][0] - pts[seg][0]
    let ty = pts[seg + 1][1] - pts[seg][1]
    let tLen = max(hypot(tx, ty), LayoutEps)
    let rollAng = arctan2(uy, ux) - float32(PI) * 0.5'f32
    result.add StampFrame(
      pos: [px, py, 0'f32],
      tangent: [tx / tLen, ty / tLen, 0'f32],
      normal: [ux, uy, 0'f32],
      binormal: [0'f32, 0'f32, 1'f32],
      t: frac, angleRad: rollAng, index: i
    )

func openingCutSpanAt(op: WallOpening, y: float32, pad = 0.015'f32): tuple[active: bool, x0, x1: float32] =
  let halfW = op.width * 0.5'f32 + pad
  if y < op.sillY:
    return (false, 0'f32, 0'f32)
  if y < op.springY:
    return (true, op.centerX - halfW, op.centerX + halfW)
  case op.kind
  of woRect:
    return (false, 0'f32, 0'f32)
  of woSemicircularArch:
    let dy = y - op.springY
    let ar = op.archRise + pad
    if ar <= LayoutEps or dy >= ar: return (false, 0'f32, 0'f32)
    let u = dy / ar
    let span = halfW * sqrt(max(0'f32, 1.0'f32 - u * u))
    return (true, op.centerX - span, op.centerX + span)
  of woPointedArch:
    let dy = y - op.springY
    let ar = op.archRise + pad
    if ar <= LayoutEps or dy >= ar: return (false, 0'f32, 0'f32)
    # Two-centered pointed Gothic lancet envelope
    let h = max(ar, halfW * 0.95'f32)
    let r = (h * h + halfW * halfW) / (2.0'f32 * halfW)
    let span = max(0'f32, sqrt(max(0'f32, r * r - dy * dy)) - (r - halfW))
    if span <= LayoutEps: return (false, 0'f32, 0'f32)
    return (true, op.centerX - span, op.centerX + span)

func subtractInterval(spans: seq[tuple[a, b: float32]], cutA, cutB: float32): seq[tuple[a, b: float32]] =
  for sp in spans:
    if cutB <= sp.a or cutA >= sp.b:
      result.add sp
    else:
      if cutA > sp.a: result.add (sp.a, cutA)
      if cutB < sp.b: result.add (cutB, sp.b)

func computeMasonryLayout*(wallW, wallH, courseH, blockW, mortarGap: float32,
                           openings: openArray[WallOpening],
                           depthJitterAmp = 0.005'f32,
                           minBlockW = 0.08'f32,
                           seed: uint32 = 1'u32): seq[MasonryBlock] =
  ## General staggered ashlar/brick masonry layout solver clipped cleanly against
  ## ANY number of rectangular, semicircular-arch, or pointed-arch wall openings.
  if wallW <= LayoutEps or wallH <= LayoutEps or courseH <= LayoutEps or blockW <= LayoutEps:
    return
  let halfW = wallW * 0.5'f32
  let nRows = int(ceil(wallH / courseH))
  var blockId = 0

  for r in 0..<nRows:
    let y0 = float32(r) * courseH
    let y1 = min(wallH, y0 + courseH)
    let h = y1 - y0
    if h < mortarGap * 2.5'f32 + 0.02'f32: continue
    let ym = (y0 + y1) * 0.5'f32
    let stag = if (r and 1) == 1: blockW * 0.5'f32 else: 0.0'f32

    # Collect union of all opening cutouts across this course band [y0, y1]
    var cuts: seq[tuple[a, b: float32]]
    for op in openings:
      let c0 = openingCutSpanAt(op, y0)
      let c1 = openingCutSpanAt(op, y1)
      let cm = openingCutSpanAt(op, ym)
      var active = false
      var lo = 1e30'f32
      var hi = -1e30'f32
      for c in [c0, c1, cm]:
        if c.active:
          active = true
          if c.x0 < lo: lo = c.x0
          if c.x1 > hi: hi = c.x1
      if active and hi > lo:
        cuts.add (lo, hi)
    cuts.sort(proc(u, v: tuple[a, b: float32]): int = cmp(u.a, v.a))

    var x = -halfW - stag
    while x < halfW:
      let bx0 = max(-halfW, x)
      let bx1 = min(halfW, x + blockW)
      x += blockW
      if bx1 - bx0 < minBlockW: continue

      var spans = @[(a: bx0, b: bx1)]
      for cut in cuts:
        spans = subtractInterval(spans, cut.a, cut.b)
        if spans.len == 0: break

      for sp in spans:
        let sw = sp.b - sp.a
        if sw < minBlockW: continue
        let bSeed = hashLayoutU32(uint32(blockId), uint32(r), seed)
        let jRand = float32((bSeed shr 8) and 0xFFFF'u32) / 65535.0'f32
        result.add MasonryBlock(
          centerX: (sp.a + sp.b) * 0.5'f32,
          centerY: ym,
          width: max(0.02'f32, sw - mortarGap),
          height: max(0.02'f32, h - mortarGap),
          depthJitter: (jRand - 0.5'f32) * 2.0'f32 * depthJitterAmp,
          courseIdx: r,
          blockIdx: blockId,
          seed: bSeed
        )
        inc blockId

func evalArchArc(p0, p1: Vec3f, rise: float32, pointed: bool, steps: int, kind: RibKind): RibArc3D =
  result.kind = kind
  let n = max(4, steps)
  let dx = p1[0] - p0[0]
  let dz = p1[2] - p0[2]
  let span = hypot(dx, dz)
  if span <= LayoutEps: return
  let ux = dx / span
  let uz = dz / span
  let expP = if pointed: 0.72'f32 else: 1.0'f32
  for i in 0..n:
    let u = float32(i) / float32(n)
    let ang = u * float32(PI)
    let px = p0[0] + dx * u
    let pz = p0[2] + dz * u
    let s = max(0.0'f32, sin(ang))
    let py = p0[1] + rise * pow(s, expP)
    # Analytical tangent in the vertical arch plane for smooth inward-downward soffit normal
    let du = 1.0'f32 / float32(n)
    let uA = max(0.0'f32, u - du * 0.5'f32)
    let uB = min(1.0'f32, u + du * 0.5'f32)
    let yA = rise * pow(max(0.0'f32, sin(uA * float32(PI))), expP)
    let yB = rise * pow(max(0.0'f32, sin(uB * float32(PI))), expP)
    let ds = (uB - uA) * span
    let dy = yB - yA
    let tLen = max(hypot(ds, dy), LayoutEps)
    let tHoriz = ds / tLen
    let tVert = dy / tLen
    # Inward/downward soffit normal inside the arch curve: (tVert * ux, -tHoriz, tVert * uz)
    let nrm = norm3([tVert * ux, -tHoriz, tVert * uz], [0'f32, -1'f32, 0'f32])
    result.pts.add [px, py, pz]
    result.normals.add nrm

func computeGroinVaultRibs*(spanX, spanZ, rise: float32,
                            pointed = false, steps = 20): seq[RibArc3D] =
  ## Computes the 6 canonical 3D structural ribs of a groin/cross-vault bay centered
  ## at `(0, 0, 0)` springing at `y = 0` and meeting at `(0, rise, 0)`:
  ## 2 diagonal ogives, 2 transverse arches (front/back), and 2 longitudinal wall arches (left/right).
  if spanX <= LayoutEps or spanZ <= LayoutEps or rise <= LayoutEps: return
  let hx = spanX * 0.5'f32
  let hz = spanZ * 0.5'f32
  result.add evalArchArc([-hx, 0'f32, -hz], [ hx, 0'f32,  hz], rise, pointed, steps, rkDiagonal)
  result.add evalArchArc([-hx, 0'f32,  hz], [ hx, 0'f32, -hz], rise, pointed, steps, rkDiagonal)
  result.add evalArchArc([-hx, 0'f32,  hz], [ hx, 0'f32,  hz], rise, pointed, steps, rkTransverse)
  result.add evalArchArc([-hx, 0'f32, -hz], [ hx, 0'f32, -hz], rise, pointed, steps, rkTransverse)
  result.add evalArchArc([-hx, 0'f32, -hz], [-hx, 0'f32,  hz], rise, pointed, steps, rkLongitudinal)
  result.add evalArchArc([ hx, 0'f32, -hz], [ hx, 0'f32,  hz], rise, pointed, steps, rkLongitudinal)

func computeDomeRibMeridians*(radius, rise: float32,
                              oculusRadius = 0.0'f32,
                              numRibs = 12, steps = 18): seq[RibArc3D] =
  ## Computes `numRibs` 3D meridian ribs for a Baroque/Renaissance ribbed cupola dome
  ## springing from `r = radius` at `y = 0` up to `r = oculusRadius` at the crown.
  ## Station normals point strictly inward toward the cupola center.
  if radius <= LayoutEps or rise <= LayoutEps or numRibs < 3: return
  let ocR = clamp(oculusRadius, 0.0'f32, radius * 0.85'f32)
  let thetaMax = arccos(clamp(ocR / radius, 0.0'f32, 1.0'f32))
  let n = max(4, steps)
  let twoPi = float32(2.0 * PI)
  for k in 0..<numRibs:
    let phi = float32(k) / float32(numRibs) * twoPi
    let sp = sin(phi); let cp = cos(phi)
    var rib = RibArc3D(kind: rkMeridian)
    for i in 0..n:
      let theta = float32(i) / float32(n) * thetaMax
      let ct = cos(theta); let st = sin(theta)
      let r = radius * ct
      let y = rise * st
      # Outward ellipsoid normal is (ct / radius * radial, st / rise); inward is its negation
      let nr = -ct / radius
      let ny = -st / rise
      let nrm = norm3([nr * sp, ny, nr * cp], [0'f32, -1'f32, 0'f32])
      rib.pts.add [r * sp, y, r * cp]
      rib.normals.add nrm
    result.add rib

func computeBalustradeLayout*(p0, p1: Vec3f,
                              balusterPitch = 0.22'f32,
                              newelWidth = 0.20'f32,
                              maxSpanBetweenNewels = 2.6'f32): BalustradeLayout =
  ## Splits a straight balustrade run `p0 -> p1` into structural newel bays and fills
  ## each bay with evenly spaced turned baluster frames.
  let d = sub3(p1, p0)
  let totalLen = len3(d)
  if totalLen <= LayoutEps or balusterPitch <= LayoutEps: return
  let tanV = norm3(d, [1'f32, 0'f32, 0'f32])
  let upV = [0'f32, 1'f32, 0'f32]
  let nrmV = norm3(cross3(tanV, upV), [0'f32, 0'f32, 1'f32])
  let binV = norm3(cross3(nrmV, tanV), upV)
  let yawAng = arctan2(nrmV[0], nrmV[2])

  let bays = max(1, int(ceil(totalLen / max(0.5'f32, maxSpanBetweenNewels))))
  result.bayCount = bays
  for i in 0..bays:
    let frac = float32(i) / float32(bays)
    let pos = add3(p0, mul3(d, frac))
    result.newelFrames.add StampFrame(
      pos: pos, tangent: tanV, normal: nrmV, binormal: binV,
      t: frac, angleRad: yawAng, index: i
    )

  var bIdx = 0
  let pad = newelWidth * 0.55'f32
  for b in 0..<bays:
    let a = result.newelFrames[b].pos
    let e = result.newelFrames[b + 1].pos
    let segFrames = computeLineFrames(a, e, balusterPitch, upV, minCount = 1, margin = pad)
    for f in segFrames:
      var bf = f
      bf.index = bIdx
      result.balusterFrames.add bf
      inc bIdx
