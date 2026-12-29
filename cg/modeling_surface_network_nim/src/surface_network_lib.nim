## Parametric Surface Network, Transfinite Coons Patch, and Mount Frame Geometry (`surface_network_lib`).
##
## Coordinate Frame (right-handed Cartesian, metres):
## - Origin: network reference origin at `(0.0, 0.0, 0.0)`
## - `+X`: lateral right (starboard)
## - `+Y`: vertical up (outward surface reference for horizontal panels)
## - `+Z`: longitudinal forward
##
## Provides pure, self-contained 3D feature curves (`Curve3D`), bilinearly blended
## transfinite Coons patches (`CoonsPatch`) with exact corner compatibility checks,
## orthonormal surface and seam frames (`SurfaceFrame`), quad panel control cages
## with physical shutline gaps and manifold inward return flanges (`buildPanelCage`),
## exact UV-split topological recessed pockets (`recessRegion`), bilateral X-mirroring
## preserving signed rest-space `varying` coordinates (`mirrorPanelCageX`),
## progressive Catmull-Clark limit-surface fitting (`fitCageToSubdivision`), and
## manifold outward winding verification (`verifyOutwardWinding`).

import std/[algorithm, math, sets, tables]

type
  Vec2f* = array[2, float32]
  Vec3f* = array[3, float32]

  CurveKind* = enum
    ckBezier,      ## Cubic Bezier curve defined by 4 control points (p0..p3)
    ckCatmullRom,  ## C1 Catmull-Rom spline passing through >= 2 control points
    ckPolyline     ## Arc-length parameterized polyline through >= 2 control points

  Curve3D* = object
    kind*: CurveKind
    points*: seq[Vec3f]
    tension*: float32  ## Spline tangent scale in [0.0, 1.0] (default 0.5)

  CoonsPatch* = object
    cU0*: Curve3D      ## Boundary curve at u = 0, parameterized by v in [0, 1]
    cU1*: Curve3D      ## Boundary curve at u = 1, parameterized by v in [0, 1]
    cV0*: Curve3D      ## Boundary curve at v = 0, parameterized by u in [0, 1]
    cV1*: Curve3D      ## Boundary curve at v = 1, parameterized by u in [0, 1]
    p00*, p10*, p01*, p11*: Vec3f
    flipNormal*: bool  ## Flip natural (dP/du x dP/dv) orientation when true

  SurfaceFrame* = object
    pos*: Vec3f        ## Frame origin in metres
    tangentU*: Vec3f   ## Unit tangent along +U
    tangentV*: Vec3f   ## Unit orthogonal tangent along +V (cross(tangentU, tangentV) == normal)
    normal*: Vec3f     ## Unit outward surface normal

  PanelEdge* = enum
    peU0, peU1, peV0, peV1

  CreaseEdge* = tuple[a, b: int32]

  PanelCage* = object
    vertices*: seq[Vec3f]
    uv*: seq[Vec2f]
    varying*: seq[Vec3f]          ## Rest-space coordinates for continuous procedural shading
    faces*: seq[seq[int32]]
    creases*: Table[CreaseEdge, float32]
    hasPatch*: bool
    patch*: CoonsPatch
    uKnots*: seq[float32]         ## Sorted U parameter stations of the top surface grid
    vKnots*: seq[float32]         ## Sorted V parameter stations of the top surface grid
    surfaceFaceCount*: int        ## Prefix count of top-surface/floor faces before flange/wall quads
    flangeVertMask*: seq[bool]    ## True for flange bottom vertices (not fitted to patch)
    targetPositions*: seq[Vec3f]  ## Exact analytic target positions for subdivision fitting
    mirrorSymmetry*: bool         ## True if welded across X = 0 symmetry plane

  WindingReport* = object
    ok*: bool
    invertedFaces*: int
    degenerateFaces*: int
    nonManifoldEdges*: int
    nonFiniteVertices*: int

  SeamGapStats* = object
    minGapM*: float32
    maxGapM*: float32
    meanGapM*: float32
    sampleCount*: int

# ---------------------------------------------------------------------------
# Pure Vector Helpers
# ---------------------------------------------------------------------------

func vec3f*(x, y, z: float32): Vec3f {.inline.} =
  [x, y, z]

func vIsFinite*(x: float32): bool {.inline.} =
  classify(x) notin {fcNan, fcInf, fcNegInf}

func vIsFinite*(v: Vec3f): bool {.inline.} =
  vIsFinite(v[0]) and vIsFinite(v[1]) and vIsFinite(v[2])

func vAdd*(a, b: Vec3f): Vec3f {.inline.} =
  [a[0] + b[0], a[1] + b[1], a[2] + b[2]]

func vSub*(a, b: Vec3f): Vec3f {.inline.} =
  [a[0] - b[0], a[1] - b[1], a[2] - b[2]]

func vNeg*(a: Vec3f): Vec3f {.inline.} =
  [-a[0], -a[1], -a[2]]

func vScale*(a: Vec3f, s: float32): Vec3f {.inline.} =
  [a[0] * s, a[1] * s, a[2] * s]

func vDot*(a, b: Vec3f): float32 {.inline.} =
  float32(float64(a[0]) * float64(b[0]) +
          float64(a[1]) * float64(b[1]) +
          float64(a[2]) * float64(b[2]))

func vCross*(a, b: Vec3f): Vec3f {.inline.} =
  let ax = float64(a[0])
  let ay = float64(a[1])
  let az = float64(a[2])
  let bx = float64(b[0])
  let by = float64(b[1])
  let bz = float64(b[2])
  [
    float32(ay * bz - az * by),
    float32(az * bx - ax * bz),
    float32(ax * by - ay * bx),
  ]

func vLenSq*(a: Vec3f): float32 {.inline.} =
  vDot(a, a)

func vLen*(a: Vec3f): float32 {.inline.} =
  float32(sqrt(float64(a[0]) * float64(a[0]) +
               float64(a[1]) * float64(a[1]) +
               float64(a[2]) * float64(a[2])))

func vDist*(a, b: Vec3f): float32 {.inline.} =
  vLen(vSub(a, b))

func vLerp*(a, b: Vec3f, t: float32): Vec3f {.inline.} =
  let u = 1.0'f64 - float64(t)
  let s = float64(t)
  [
    float32(u * float64(a[0]) + s * float64(b[0])),
    float32(u * float64(a[1]) + s * float64(b[1])),
    float32(u * float64(a[2]) + s * float64(b[2])),
  ]

func vUnit*(a: Vec3f, fallback = [0'f32, 1'f32, 0'f32]): Vec3f {.inline.} =
  let l = vLen(a)
  if l <= 1e-12'f32 or not vIsFinite(l):
    return fallback
  let inv = 1.0'f64 / float64(l)
  [float32(float64(a[0]) * inv), float32(float64(a[1]) * inv), float32(float64(a[2]) * inv)]

func creaseKey*(a, b: int32): CreaseEdge {.inline.} =
  if a < b: (a, b) else: (b, a)

# ---------------------------------------------------------------------------
# 1. 3D Feature Curves (Curve3D)
# ---------------------------------------------------------------------------

func bezierCurve*(p0, p1, p2, p3: Vec3f): Curve3D =
  ## Construct a cubic Bezier 3D curve from 4 control points in metres.
  for p in [p0, p1, p2, p3]:
    if not vIsFinite(p):
      raise newException(ValueError, "bezierCurve requires finite control points")
  Curve3D(kind: ckBezier, points: @[p0, p1, p2, p3], tension: 0.5'f32)

func catmullRomCurve*(pts: openArray[Vec3f], tension = 0.5'f32): Curve3D =
  ## Construct a C1 Catmull-Rom spline passing through `pts` (>= 2 points, metres).
  ## `tension` controls tangent magnitude in [0.0, 1.0] (default 0.5).
  if pts.len < 2:
    raise newException(ValueError, "catmullRomCurve requires at least 2 control points")
  if not vIsFinite(tension) or tension < 0'f32 or tension > 1'f32:
    raise newException(ValueError, "catmullRomCurve tension must be in [0, 1]")
  var copyPts = newSeq[Vec3f](pts.len)
  for i, p in pts:
    if not vIsFinite(p):
      raise newException(ValueError, "catmullRomCurve requires finite control points")
    copyPts[i] = p
  Curve3D(kind: ckCatmullRom, points: copyPts, tension: tension)

func polylineCurve*(pts: openArray[Vec3f]): Curve3D =
  ## Construct an arc-length parameterized piecewise-linear polyline (>= 2 points, metres).
  if pts.len < 2:
    raise newException(ValueError, "polylineCurve requires at least 2 control points")
  var copyPts = newSeq[Vec3f](pts.len)
  for i, p in pts:
    if not vIsFinite(p):
      raise newException(ValueError, "polylineCurve requires finite control points")
    copyPts[i] = p
  Curve3D(kind: ckPolyline, points: copyPts, tension: 0.5'f32)

func reverseCurve*(c: Curve3D): Curve3D =
  ## Return a curve tracing the exact same path in reverse parameter order (`1 - t`).
  result = Curve3D(kind: c.kind, points: newSeq[Vec3f](c.points.len), tension: c.tension)
  for i in 0 ..< c.points.len:
    result.points[i] = c.points[c.points.len - 1 - i]

func polylineCumLengths(pts: seq[Vec3f]): seq[float64] =
  result = newSeq[float64](pts.len)
  result[0] = 0.0'f64
  for i in 1 ..< pts.len:
    let d = vSub(pts[i], pts[i - 1])
    let segLen = sqrt(float64(d[0]) * float64(d[0]) +
                      float64(d[1]) * float64(d[1]) +
                      float64(d[2]) * float64(d[2]))
    result[i] = result[i - 1] + segLen

func catmullPoint(pts: seq[Vec3f], idx: int): Vec3f {.inline.} =
  if idx < 0:
    return vSub(vScale(pts[0], 2'f32), pts[1])
  if idx >= pts.len:
    return vSub(vScale(pts[^1], 2'f32), pts[^2])
  pts[idx]

func sample*(c: Curve3D, t: float32): Vec3f =
  ## Evaluate curve position at parameter `t` in [0, 1] (metres).
  if c.points.len < 2:
    raise newException(ValueError, "Curve3D requires at least 2 points")
  let tc = clamp(float64(t), 0.0'f64, 1.0'f64)
  if tc == 0.0'f64:
    return c.points[0]
  if tc == 1.0'f64:
    return c.points[^1]

  case c.kind
  of ckBezier:
    if c.points.len != 4:
      raise newException(ValueError, "Cubic Bezier curve requires exactly 4 control points")
    let u = 1.0'f64 - tc
    let b0 = u * u * u
    let b1 = 3.0'f64 * u * u * tc
    let b2 = 3.0'f64 * u * tc * tc
    let b3 = tc * tc * tc
    for k in 0 .. 2:
      result[k] = float32(b0 * float64(c.points[0][k]) +
                          b1 * float64(c.points[1][k]) +
                          b2 * float64(c.points[2][k]) +
                          b3 * float64(c.points[3][k]))
  of ckCatmullRom:
    let nSeg = c.points.len - 1
    let scaled = tc * float64(nSeg)
    let seg = min(int(floor(scaled)), nSeg - 1)
    let s = scaled - float64(seg)
    let p0 = catmullPoint(c.points, seg - 1)
    let p1 = c.points[seg]
    let p2 = c.points[seg + 1]
    let p3 = catmullPoint(c.points, seg + 2)
    let tau = float64(c.tension)
    let s2 = s * s
    let s3 = s2 * s
    let h00 = 2.0'f64 * s3 - 3.0'f64 * s2 + 1.0'f64
    let h10 = s3 - 2.0'f64 * s2 + s
    let h01 = -2.0'f64 * s3 + 3.0'f64 * s2
    let h11 = s3 - s2
    for k in 0 .. 2:
      let m1 = tau * (float64(p2[k]) - float64(p0[k]))
      let m2 = tau * (float64(p3[k]) - float64(p1[k]))
      result[k] = float32(h00 * float64(p1[k]) + h10 * m1 +
                          h01 * float64(p2[k]) + h11 * m2)
  of ckPolyline:
    let cum = polylineCumLengths(c.points)
    let total = cum[^1]
    if total <= 1e-12'f64:
      let nSeg = c.points.len - 1
      let scaled = tc * float64(nSeg)
      let seg = min(int(floor(scaled)), nSeg - 1)
      return vLerp(c.points[seg], c.points[seg + 1], float32(scaled - float64(seg)))
    let target = tc * total
    var seg = 0
    while seg < c.points.len - 2 and cum[seg + 1] < target:
      inc seg
    let segLen = cum[seg + 1] - cum[seg]
    let localT = if segLen > 1e-12'f64: (target - cum[seg]) / segLen else: 0.0'f64
    result = vLerp(c.points[seg], c.points[seg + 1], float32(clamp(localT, 0.0'f64, 1.0'f64)))

func derivative*(c: Curve3D, t: float32): Vec3f =
  ## Evaluate parametric derivative `dP/dt` at parameter `t` in [0, 1] (metres per unit t).
  if c.points.len < 2:
    raise newException(ValueError, "Curve3D requires at least 2 points")
  let tc = clamp(float64(t), 0.0'f64, 1.0'f64)
  case c.kind
  of ckBezier:
    if c.points.len != 4:
      raise newException(ValueError, "Cubic Bezier curve requires exactly 4 control points")
    let u = 1.0'f64 - tc
    let c0 = 3.0'f64 * u * u
    let c1 = 6.0'f64 * u * tc
    let c2 = 3.0'f64 * tc * tc
    for k in 0 .. 2:
      result[k] = float32(c0 * (float64(c.points[1][k]) - float64(c.points[0][k])) +
                          c1 * (float64(c.points[2][k]) - float64(c.points[1][k])) +
                          c2 * (float64(c.points[3][k]) - float64(c.points[2][k])))
  of ckCatmullRom:
    let nSeg = c.points.len - 1
    let scaled = tc * float64(nSeg)
    let seg = min(int(floor(scaled)), nSeg - 1)
    let s = scaled - float64(seg)
    let p0 = catmullPoint(c.points, seg - 1)
    let p1 = c.points[seg]
    let p2 = c.points[seg + 1]
    let p3 = catmullPoint(c.points, seg + 2)
    let tau = float64(c.tension)
    let s2 = s * s
    let dh00 = 6.0'f64 * s2 - 6.0'f64 * s
    let dh10 = 3.0'f64 * s2 - 4.0'f64 * s + 1.0'f64
    let dh01 = -6.0'f64 * s2 + 6.0'f64 * s
    let dh11 = 3.0'f64 * s2 - 2.0'f64 * s
    let scale = float64(nSeg)
    for k in 0 .. 2:
      let m1 = tau * (float64(p2[k]) - float64(p0[k]))
      let m2 = tau * (float64(p3[k]) - float64(p1[k]))
      result[k] = float32(scale * (dh00 * float64(p1[k]) + dh10 * m1 +
                                   dh01 * float64(p2[k]) + dh11 * m2))
  of ckPolyline:
    let cum = polylineCumLengths(c.points)
    let total = cum[^1]
    if total <= 1e-12'f64:
      return vSub(c.points[^1], c.points[0])
    let target = tc * total
    var seg = 0
    while seg < c.points.len - 2 and cum[seg + 1] < target:
      inc seg
    let segLen = cum[seg + 1] - cum[seg]
    if segLen <= 1e-12'f64:
      return vSub(c.points[^1], c.points[0])
    let dir = vSub(c.points[seg + 1], c.points[seg])
    result = vScale(dir, float32(total / segLen))

func tangent*(c: Curve3D, t: float32): Vec3f =
  ## Evaluate unit tangent vector at parameter `t` in [0, 1].
  let d = derivative(c, t)
  if vLen(d) > 1e-9'f32:
    return vUnit(d)
  let eps = 1e-4'f32
  let t0 = clamp(t - eps, 0'f32, 1'f32)
  let t1 = clamp(t + eps, 0'f32, 1'f32)
  let sec = vSub(sample(c, t1), sample(c, t0))
  if vLen(sec) > 1e-9'f32:
    return vUnit(sec)
  vUnit(vSub(c.points[^1], c.points[0]), [0'f32, 0'f32, 1'f32])

func curveLength*(c: Curve3D, samples = 32): float32 =
  ## Approximate arc length of `c` in metres using `samples` segments (>= 1).
  let n = max(1, samples)
  var acc = 0.0'f64
  var prev = sample(c, 0'f32)
  for i in 1 .. n:
    let cur = sample(c, float32(i) / float32(n))
    let d = vSub(cur, prev)
    acc += sqrt(float64(d[0]) * float64(d[0]) +
                float64(d[1]) * float64(d[1]) +
                float64(d[2]) * float64(d[2]))
    prev = cur
  float32(acc)

func splitBezierAt(p0, p1, p2, p3: Vec3f, t: float32): tuple[left, right: array[4, Vec3f]] =
  let q0 = vLerp(p0, p1, t)
  let q1 = vLerp(p1, p2, t)
  let q2 = vLerp(p2, p3, t)
  let r0 = vLerp(q0, q1, t)
  let r1 = vLerp(q1, q2, t)
  let s0 = vLerp(r0, r1, t)
  ([p0, q0, r0, s0], [s0, r1, q2, p3])

func subCurve*(c: Curve3D, t0, t1: float32, samples = 16): Curve3D =
  ## Extract the sub-curve over parameter interval `[t0, t1]` (supports `t0 > t1` by reversing).
  ## Exact De Casteljau subdivision is used for cubic Beziers; splines/polylines resample `samples` spans.
  if not vIsFinite(t0) or not vIsFinite(t1):
    raise newException(ValueError, "subCurve requires finite parameters")
  if t0 < 0'f32 or t0 > 1'f32 or t1 < 0'f32 or t1 > 1'f32:
    raise newException(ValueError, "subCurve parameters must lie in [0, 1]")
  if abs(t1 - t0) <= 1e-7'f32:
    raise newException(ValueError, "subCurve requires distinct t0 and t1")

  if t0 > t1:
    return reverseCurve(subCurve(c, t1, t0, samples))

  case c.kind
  of ckBezier:
    let (_, after0) = splitBezierAt(c.points[0], c.points[1], c.points[2], c.points[3], t0)
    let u1 = float32((float64(t1) - float64(t0)) / (1.0'f64 - float64(t0)))
    let (seg, _) = splitBezierAt(after0[0], after0[1], after0[2], after0[3], u1)
    result = bezierCurve(seg[0], seg[1], seg[2], seg[3])
  of ckCatmullRom, ckPolyline:
    let n = max(2, samples)
    var pts = newSeq[Vec3f](n + 1)
    for i in 0 .. n:
      let s = float32(float64(t0) + (float64(t1) - float64(t0)) * (float64(i) / float64(n)))
      pts[i] = sample(c, s)
    if c.kind == ckCatmullRom:
      result = catmullRomCurve(pts, tension = c.tension)
    else:
      result = polylineCurve(pts)

# ---------------------------------------------------------------------------
# 2. Transfinite Coons Patch & Exact Orthonormal Surface Frames
# ---------------------------------------------------------------------------

func makeCoonsPatch*(cU0, cU1, cV0, cV1: Curve3D,
                     cornerTolM = 2e-3'f32,
                     flipNormal = false): CoonsPatch =
  ## Build a transfinite bilinear Coons patch from 4 shared boundary curves:
  ## - `cU0(v)` along `u = 0`, `cU1(v)` along `u = 1`
  ## - `cV0(u)` along `v = 0`, `cV1(u)` along `v = 1`
  ## Automatically verifies that all 4 corners meet within `cornerTolM` metres (default 2 mm).
  if not vIsFinite(cornerTolM) or cornerTolM <= 0'f32:
    raise newException(ValueError, "cornerTolM must be positive and finite")
  let
    u0v0 = sample(cU0, 0'f32)
    v0u0 = sample(cV0, 0'f32)
    u1v0 = sample(cU1, 0'f32)
    v0u1 = sample(cV0, 1'f32)
    u0v1 = sample(cU0, 1'f32)
    v1u0 = sample(cV1, 0'f32)
    u1v1 = sample(cU1, 1'f32)
    v1u1 = sample(cV1, 1'f32)

  let
    d00 = vDist(u0v0, v0u0)
    d10 = vDist(u1v0, v0u1)
    d01 = vDist(u0v1, v1u0)
    d11 = vDist(u1v1, v1u1)

  if d00 > cornerTolM:
    raise newException(ValueError, "CoonsPatch corner (u=0,v=0) mismatch: " & $(d00 * 1000'f32) & " mm")
  if d10 > cornerTolM:
    raise newException(ValueError, "CoonsPatch corner (u=1,v=0) mismatch: " & $(d10 * 1000'f32) & " mm")
  if d01 > cornerTolM:
    raise newException(ValueError, "CoonsPatch corner (u=0,v=1) mismatch: " & $(d01 * 1000'f32) & " mm")
  if d11 > cornerTolM:
    raise newException(ValueError, "CoonsPatch corner (u=1,v=1) mismatch: " & $(d11 * 1000'f32) & " mm")

  CoonsPatch(
    cU0: cU0, cU1: cU1, cV0: cV0, cV1: cV1,
    p00: vLerp(u0v0, v0u0, 0.5'f32),
    p10: vLerp(u1v0, v0u1, 0.5'f32),
    p01: vLerp(u0v1, v1u0, 0.5'f32),
    p11: vLerp(u1v1, v1u1, 0.5'f32),
    flipNormal: flipNormal,
  )

func evalPatch*(p: CoonsPatch, u, v: float32): Vec3f =
  ## Evaluate exact position on the transfinite Coons patch at `(u, v)` in `[0, 1]^2` (metres).
  let uc = clamp(float64(u), 0.0'f64, 1.0'f64)
  let vc = clamp(float64(v), 0.0'f64, 1.0'f64)
  let mu = 1.0'f64 - uc
  let mv = 1.0'f64 - vc
  let a = sample(p.cU0, float32(vc))
  let b = sample(p.cU1, float32(vc))
  let c = sample(p.cV0, float32(uc))
  let d = sample(p.cV1, float32(uc))
  for k in 0 .. 2:
    let loftU = mu * float64(a[k]) + uc * float64(b[k])
    let loftV = mv * float64(c[k]) + vc * float64(d[k])
    let bilin = mu * mv * float64(p.p00[k]) +
                uc * mv * float64(p.p10[k]) +
                mu * vc * float64(p.p01[k]) +
                uc * vc * float64(p.p11[k])
    result[k] = float32(loftU + loftV - bilin)

func evalPatchPartials*(p: CoonsPatch, u, v: float32): tuple[du, dv: Vec3f] =
  ## Analytic partial derivatives `dP/du` and `dP/dv` on the Coons patch at `(u, v)`.
  let uc = clamp(float64(u), 0.0'f64, 1.0'f64)
  let vc = clamp(float64(v), 0.0'f64, 1.0'f64)
  let mu = 1.0'f64 - uc
  let mv = 1.0'f64 - vc
  let a = sample(p.cU0, float32(vc))
  let b = sample(p.cU1, float32(vc))
  let c = sample(p.cV0, float32(uc))
  let d = sample(p.cV1, float32(uc))
  let dc = derivative(p.cV0, float32(uc))
  let dd = derivative(p.cV1, float32(uc))
  let da = derivative(p.cU0, float32(vc))
  let db = derivative(p.cU1, float32(vc))
  var du, dv: Vec3f
  for k in 0 .. 2:
    let bDu = mv * (float64(p.p10[k]) - float64(p.p00[k])) +
              vc * (float64(p.p11[k]) - float64(p.p01[k]))
    let bDv = mu * (float64(p.p01[k]) - float64(p.p00[k])) +
              uc * (float64(p.p11[k]) - float64(p.p10[k]))
    du[k] = float32((float64(b[k]) - float64(a[k])) +
                    mv * float64(dc[k]) + vc * float64(dd[k]) - bDu)
    dv[k] = float32(mu * float64(da[k]) + uc * float64(db[k]) +
                    (float64(d[k]) - float64(c[k])) - bDv)
  (du, dv)

func surfaceFrame*(p: CoonsPatch, u, v: float32, offsetM = 0'f32): SurfaceFrame =
  ## Compute exact right-handed orthonormal `SurfaceFrame` at `(u, v)` on `p`,
  ## shifted outward along `normal` by `offsetM` metres.
  ## Guarantees `cross(tangentU, tangentV) == normal` and unit orthogonal axes.
  if not vIsFinite(offsetM):
    raise newException(ValueError, "surfaceFrame requires finite offsetM")
  let basePos = evalPatch(p, u, v)
  var (du, dv) = evalPatchPartials(p, u, v)
  # If a degenerate corner occurs, nudge slightly inward to obtain valid tangents
  if vLen(du) <= 1e-8'f32 or vLen(dv) <= 1e-8'f32 or vLen(vCross(du, dv)) <= 1e-10'f32:
    let nu = clamp(u, 1e-3'f32, 1'f32 - 1e-3'f32)
    let nv = clamp(v, 1e-3'f32, 1'f32 - 1e-3'f32)
    (du, dv) = evalPatchPartials(p, nu, nv)

  let tU = vUnit(du, [1'f32, 0'f32, 0'f32])
  var rawN = vCross(tU, dv)
  if p.flipNormal:
    rawN = vNeg(rawN)
  let n = vUnit(rawN, [0'f32, 1'f32, 0'f32])
  # Gram-Schmidt orthonormal V axis so cross(tU, tV) == n strictly
  let tV = vUnit(vCross(n, tU), [0'f32, 0'f32, -1'f32])
  let finalN = vUnit(vCross(tU, tV), n)
  SurfaceFrame(
    pos: vAdd(basePos, vScale(finalN, offsetM)),
    tangentU: tU,
    tangentV: tV,
    normal: finalN,
  )

func seamFrame*(c: Curve3D, t: float32,
                normalHint = [0'f32, 1'f32, 0'f32],
                offsetM = 0'f32): SurfaceFrame =
  ## Compute right-handed orthonormal `SurfaceFrame` along curve `c` at `t` in [0, 1].
  ## `tangentV` aligns with `tangent(c, t)`, `normal` aligns with `normalHint` projected
  ## perpendicular to the curve, and `tangentU = cross(tangentV, normal)` so
  ## `cross(tangentU, tangentV) == normal`. Offset `offsetM` shifts along `normal`.
  if not vIsFinite(normalHint) or not vIsFinite(offsetM):
    raise newException(ValueError, "seamFrame requires finite normalHint and offsetM")
  let basePos = sample(c, t)
  let tV = tangent(c, t)
  var hint = normalHint
  if vLen(hint) <= 1e-9'f32:
    hint = [0'f32, 1'f32, 0'f32]
  var nProj = vSub(hint, vScale(tV, vDot(hint, tV)))
  if vLen(nProj) <= 1e-6'f32:
    let alt = if abs(tV[1]) < 0.9'f32: [0'f32, 1'f32, 0'f32] else: [1'f32, 0'f32, 0'f32]
    nProj = vSub(alt, vScale(tV, vDot(alt, tV)))
  let n = vUnit(nProj, [0'f32, 1'f32, 0'f32])
  let tU = vUnit(vCross(tV, n), [1'f32, 0'f32, 0'f32])
  let finalN = vUnit(vCross(tU, tV), n)
  SurfaceFrame(
    pos: vAdd(basePos, vScale(finalN, offsetM)),
    tangentU: tU,
    tangentV: tV,
    normal: finalN,
  )

# ---------------------------------------------------------------------------
# 3. Panel Grid + Shutline Gap + Return Flange Builder
# ---------------------------------------------------------------------------

func isEdgeOnMidlineX*(c: Curve3D, weldEpsM = 1e-4'f32): bool =
  ## Return true when every sample along curve `c` lies on the `X = 0` symmetry plane
  ## within `weldEpsM` metres.
  for i in 0 .. 8:
    let p = sample(c, float32(i) / 8'f32)
    if abs(p[0]) > weldEpsM:
      return false
  true

func mergeKnots(baseCount: int, extraKnots: openArray[float32], minSep = 2e-3'f32): seq[float32] =
  let snapSep = max(minSep, min(0.38'f32 / float32(max(1, baseCount)), 0.08'f32))
  var exact = @[0'f32, 1'f32]
  for k in extraKnots:
    if k > minSep and k < 1'f32 - minSep:
      var dup = false
      for e in exact:
        if abs(k - e) < minSep:
          dup = true
          break
      if not dup:
        exact.add k
  result = exact
  for i in 1 ..< baseCount:
    let u = float32(i) / float32(baseCount)
    var tooClose = false
    for e in exact:
      if abs(u - e) < snapSep:
        tooClose = true
        break
    if not tooClose:
      result.add u
  result.sort()
  result[0] = 0'f32
  result[^1] = 1'f32

func computeEdgeInsetParam(p: CoonsPatch, edge: PanelEdge, s, halfGapM: float32): float32 =
  if halfGapM <= 0'f32:
    return 0'f32
  let (u, v) =
    case edge
    of peU0: (0'f32, s)
    of peU1: (1'f32, s)
    of peV0: (s, 0'f32)
    of peV1: (s, 1'f32)
  let (du, dv) = evalPatchPartials(p, u, v)
  let perpRate =
    case edge
    of peU0, peU1:
      let tv = vUnit(dv, [0'f32, 0'f32, 1'f32])
      vLen(vCross(du, tv))
    of peV0, peV1:
      let tu = vUnit(du, [1'f32, 0'f32, 0'f32])
      vLen(vCross(dv, tu))
  if perpRate <= 1e-6'f32:
    return 0'f32
  clamp(halfGapM / perpRate, 0'f32, 0.22'f32)

func addCageVertex(cage: var PanelCage, pos: Vec3f, uv: Vec2f,
                   varying: Vec3f, isFlangeBottom = false): int32 =
  result = int32(cage.vertices.len)
  cage.vertices.add pos
  cage.uv.add uv
  cage.varying.add varying
  cage.flangeVertMask.add isFlangeBottom
  cage.targetPositions.add pos

func setCageCrease*(cage: var PanelCage, a, b: int32, sharpness: float32) {.inline.} =
  if sharpness > 0'f32 and a != b:
    let k = creaseKey(a, b)
    let prev = cage.creases.getOrDefault(k, 0'f32)
    if sharpness > prev:
      cage.creases[k] = sharpness

func buildPanelCage*(patch: CoonsPatch,
                     gridU = 8, gridV = 8,
                     gapM = 0.004'f32,
                     flangeDepthM = 0.014'f32,
                     rimCrease = 4.0'f32,
                     gapEdges: set[PanelEdge] = {peU0, peU1, peV0, peV1},
                     flangeEdges: set[PanelEdge] = {peU0, peU1, peV0, peV1},
                     extraUKnots: openArray[float32] = [],
                     extraVKnots: openArray[float32] = [],
                     skipMidlineX = false,
                     weldEpsM = 1e-4'f32): PanelCage =
  ## Sample a `CoonsPatch` into a quad `PanelCage` with:
  ## - Exact physical shutline inset (`gapM * 0.5` per side in metres) along `gapEdges`
  ## - Watertight, manifold inward return flange (`flangeDepthM` metres) along `flangeEdges`
  ## - Crisp `rimCrease` (and pinned 3-crease corners) preventing subdivision shrinkage
  ## - Rest-space coordinates stored in `varying` for continuous shading
  ## Set `skipMidlineX = true` for half-panels that will be welded across `X = 0`.
  if gridU < 1 or gridV < 1 or gridU > 256 or gridV > 256:
    raise newException(ValueError, "buildPanelCage requires gridU, gridV in 1..256")
  if not vIsFinite(gapM) or gapM < 0'f32:
    raise newException(ValueError, "buildPanelCage requires nonnegative finite gapM")
  if not vIsFinite(flangeDepthM) or flangeDepthM < 0'f32:
    raise newException(ValueError, "buildPanelCage requires nonnegative finite flangeDepthM")
  if not vIsFinite(rimCrease) or rimCrease < 0'f32:
    raise newException(ValueError, "buildPanelCage requires nonnegative finite rimCrease")

  var effGapEdges = gapEdges
  var effFlangeEdges = flangeEdges
  if skipMidlineX:
    if isEdgeOnMidlineX(patch.cU0, weldEpsM):
      effGapEdges.excl peU0
      effFlangeEdges.excl peU0
    if isEdgeOnMidlineX(patch.cU1, weldEpsM):
      effGapEdges.excl peU1
      effFlangeEdges.excl peU1
    if isEdgeOnMidlineX(patch.cV0, weldEpsM):
      effGapEdges.excl peV0
      effFlangeEdges.excl peV0
    if isEdgeOnMidlineX(patch.cV1, weldEpsM):
      effGapEdges.excl peV1
      effFlangeEdges.excl peV1

  let uKnots = mergeKnots(gridU, extraUKnots)
  let vKnots = mergeKnots(gridV, extraVKnots)
  let nU = uKnots.len - 1
  let nV = vKnots.len - 1
  let halfGap = gapM * 0.5'f32

  result = PanelCage(
    hasPatch: true,
    patch: patch,
    uKnots: uKnots,
    vKnots: vKnots,
    mirrorSymmetry: skipMidlineX,
  )

  var grid = newSeq[seq[int32]](nV + 1)
  var normals = newSeq[seq[Vec3f]](nV + 1)
  for r in 0 .. nV:
    grid[r] = newSeq[int32](nU + 1)
    normals[r] = newSeq[Vec3f](nU + 1)
    let vRaw = vKnots[r]
    let uInset0 = if peU0 in effGapEdges: computeEdgeInsetParam(patch, peU0, vRaw, halfGap) else: 0'f32
    let uInset1 = if peU1 in effGapEdges: computeEdgeInsetParam(patch, peU1, vRaw, halfGap) else: 0'f32
    for c in 0 .. nU:
      let uRaw = uKnots[c]
      let vInset0 = if peV0 in effGapEdges: computeEdgeInsetParam(patch, peV0, uRaw, halfGap) else: 0'f32
      let vInset1 = if peV1 in effGapEdges: computeEdgeInsetParam(patch, peV1, uRaw, halfGap) else: 0'f32
      let uEval = uInset0 + uRaw * max(1e-4'f32, 1'f32 - uInset0 - uInset1)
      let vEval = vInset0 + vRaw * max(1e-4'f32, 1'f32 - vInset0 - vInset1)
      let fr = surfaceFrame(patch, uEval, vEval)
      var pos = fr.pos
      if skipMidlineX and abs(pos[0]) <= weldEpsM:
        pos[0] = 0'f32
      normals[r][c] = fr.normal
      # Store logical UV (uRaw, vRaw) so recessRegion UV bounds align exactly with knot values
      grid[r][c] = result.addCageVertex(pos, [uRaw, vRaw], pos, isFlangeBottom = false)

  # Top-surface quads with outward winding matching surfaceFrame normal
  for r in 0 ..< nV:
    for c in 0 ..< nU:
      if not patch.flipNormal:
        result.faces.add @[grid[r][c], grid[r][c + 1], grid[r + 1][c + 1], grid[r + 1][c]]
      else:
        result.faces.add @[grid[r][c], grid[r + 1][c], grid[r + 1][c + 1], grid[r][c + 1]]
  result.surfaceFaceCount = result.faces.len

  # Optional inward perimeter return flange (manifold, shared corner vertices)
  if flangeDepthM > 0'f32 and effFlangeEdges != {}:
    var flIdx = initTable[(int, int), int32]()
    func getFlangeVert(cage: var PanelCage, r, c: int): int32 =
      let key = (r, c)
      if key in flIdx:
        return flIdx[key]
      let topIdx = grid[r][c]
      let topPos = cage.vertices[topIdx]
      let n = normals[r][c]
      var botPos = vSub(topPos, vScale(n, flangeDepthM))
      if skipMidlineX and abs(topPos[0]) <= weldEpsM:
        botPos[0] = 0'f32
      let vi = cage.addCageVertex(botPos, cage.uv[topIdx], botPos, isFlangeBottom = true)
      flIdx[key] = vi
      vi

    template addFlangeQuad(a, b, fb, fa: int32) =
      if not patch.flipNormal:
        result.faces.add @[a, b, fb, fa]
      else:
        result.faces.add @[b, a, fa, fb]
      if rimCrease > 0'f32:
        result.setCageCrease(a, b, rimCrease)

    if peV0 in effFlangeEdges:
      for c in 0 ..< nU:
        let a = grid[0][c + 1]
        let b = grid[0][c]
        let fa = getFlangeVert(result, 0, c + 1)
        let fb = getFlangeVert(result, 0, c)
        addFlangeQuad(a, b, fb, fa)

    if peV1 in effFlangeEdges:
      for c in 0 ..< nU:
        let a = grid[nV][c]
        let b = grid[nV][c + 1]
        let fa = getFlangeVert(result, nV, c)
        let fb = getFlangeVert(result, nV, c + 1)
        addFlangeQuad(a, b, fb, fa)

    if peU0 in effFlangeEdges:
      for r in 0 ..< nV:
        let a = grid[r][0]
        let b = grid[r + 1][0]
        let fa = getFlangeVert(result, r, 0)
        let fb = getFlangeVert(result, r + 1, 0)
        addFlangeQuad(a, b, fb, fa)

    if peU1 in effFlangeEdges:
      for r in 0 ..< nV:
        let a = grid[r + 1][nU]
        let b = grid[r][nU]
        let fa = getFlangeVert(result, r + 1, nU)
        let fb = getFlangeVert(result, r, nU)
        addFlangeQuad(a, b, fb, fa)

    # Pin flange corner verticals with sharp creases so Catmull-Clark keeps exact sharp corners
    if rimCrease > 0'f32:
      let corners = [(0, 0), (0, nU), (nV, 0), (nV, nU)]
      for (cr, cc) in corners:
        if (cr, cc) in flIdx:
          result.setCageCrease(grid[cr][cc], flIdx[(cr, cc)], rimCrease)

# ---------------------------------------------------------------------------
# 4. Topological UV Recessed Pocket / Cutout Operator
# ---------------------------------------------------------------------------

func faceVertexNormal(cage: PanelCage, vi: int32): Vec3f =
  if cage.hasPatch and int(vi) < cage.uv.len:
    let uv = cage.uv[vi]
    return surfaceFrame(cage.patch, uv[0], uv[1]).normal
  var acc = [0'f32, 0'f32, 0'f32]
  for f in cage.faces:
    if f.len < 3: continue
    var found = false
    for x in f:
      if x == vi:
        found = true
        break
    if found:
      let p0 = cage.vertices[f[0]]
      let n = vCross(vSub(cage.vertices[f[1]], p0), vSub(cage.vertices[f[2]], p0))
      acc = vAdd(acc, n)
  vUnit(acc, [0'f32, 1'f32, 0'f32])

func recessRegion*(cage: var PanelCage,
                   u0, u1, v0, v1: float32,
                   depthM: float32,
                   rimCrease = 4.0'f32,
                   floorCrease = 3.0'f32,
                   insetRatio = 0.0'f32,
                   openBottom = false): SurfaceFrame =
  ## Punch a crisp topological recessed pocket (or open cutout when `openBottom = true`)
  ## across the UV bounds `[u0, u1] x [v0, v1]` of `cage`.
  ## Selects faces strictly by topological UV domain containment (no world-coordinate centroid hacks).
  ## Returns the exact outward-oriented `SurfaceFrame` centered on the recessed floor
  ## (offset inward by `-depthM` along the surface normal) for mounting recessed assemblies.
  if not (vIsFinite(u0) and vIsFinite(u1) and vIsFinite(v0) and vIsFinite(v1) and vIsFinite(depthM)):
    raise newException(ValueError, "recessRegion requires finite UV bounds and depthM")
  if u0 < 0'f32 or u1 > 1'f32 or u0 >= u1 or v0 < 0'f32 or v1 > 1'f32 or v0 >= v1:
    raise newException(ValueError, "recessRegion requires 0 <= u0 < u1 <= 1 and 0 <= v0 < v1 <= 1")
  if depthM <= 0'f32:
    raise newException(ValueError, "recessRegion requires positive depthM")
  if not vIsFinite(insetRatio) or insetRatio < 0'f32 or insetRatio >= 0.45'f32:
    raise newException(ValueError, "recessRegion requires insetRatio in [0.0, 0.45)")

  let limitFaces = if cage.surfaceFaceCount > 0: min(cage.surfaceFaceCount, cage.faces.len) else: cage.faces.len
  const uvEps = 2e-3'f32
  var selected: seq[int]
  for fi in 0 ..< limitFaces:
    let f = cage.faces[fi]
    if f.len < 3: continue
    var minU = 1e9'f32; var maxU = -1e9'f32
    var minV = 1e9'f32; var maxV = -1e9'f32
    for vi in f:
      let uv = cage.uv[vi]
      if uv[0] < minU: minU = uv[0]
      if uv[0] > maxU: maxU = uv[0]
      if uv[1] < minV: minV = uv[1]
      if uv[1] > maxV: maxV = uv[1]
    if minU >= u0 - uvEps and maxU <= u1 + uvEps and minV >= v0 - uvEps and maxV <= v1 + uvEps:
      selected.add fi

  # Fallback: if coarse grid has no face fully contained, select faces whose UV centers fall inside
  if selected.len == 0:
    for fi in 0 ..< limitFaces:
      let f = cage.faces[fi]
      if f.len < 3: continue
      var cu = 0'f32; var cv = 0'f32
      for vi in f:
        cu += cage.uv[vi][0]
        cv += cage.uv[vi][1]
      cu /= float32(f.len)
      cv /= float32(f.len)
      if cu >= u0 - uvEps and cu <= u1 + uvEps and cv >= v0 - uvEps and cv <= v1 + uvEps:
        selected.add fi

  if selected.len == 0:
    raise newException(ValueError, "recessRegion found no surface faces within requested UV bounds")

  var dirEdges = initHashSet[(int32, int32)]()
  var regionVerts = initHashSet[int32]()
  var regionCentroid = [0'f32, 0'f32, 0'f32]
  for fi in selected:
    let f = cage.faces[fi]
    for k in 0 ..< f.len:
      let a = f[k]
      let b = f[(k + 1) mod f.len]
      dirEdges.incl (a, b)
      regionVerts.incl a

  for vi in regionVerts:
    regionCentroid = vAdd(regionCentroid, cage.vertices[vi])
  regionCentroid = vScale(regionCentroid, 1'f32 / float32(regionVerts.len))

  var boundaryEdges: seq[(int32, int32)]
  var boundaryVerts = initHashSet[int32]()
  var bOut = initTable[int32, int32]()
  var bIn = initTable[int32, int32]()
  for e in dirEdges:
    if (e[1], e[0]) notin dirEdges:
      boundaryEdges.add e
      boundaryVerts.incl e[0]
      boundaryVerts.incl e[1]
      bOut[e[0]] = e[1]
      bIn[e[1]] = e[0]

  var vMap = initTable[int32, int32]()
  for vi in regionVerts:
    let p = cage.vertices[vi]
    let n = faceVertexNormal(cage, vi)
    var np = vSub(p, vScale(n, depthM))
    if insetRatio > 0'f32 and vi in boundaryVerts:
      let toC = vSub(regionCentroid, p)
      let tang = vSub(toC, vScale(n, vDot(toC, n)))
      np = vAdd(np, vScale(tang, insetRatio))
    if cage.mirrorSymmetry and abs(p[0]) <= 1e-4'f32:
      np[0] = 0'f32
    let newIdx = cage.addCageVertex(np, cage.uv[vi], np, isFlangeBottom = false)
    vMap[vi] = newIdx

  # Replace selected surface faces with recessed floor faces (or remove for open cutout)
  if openBottom:
    var selSet = initHashSet[int]()
    for fi in selected: selSet.incl fi
    var newFaces = newSeqOfCap[seq[int32]](cage.faces.len)
    var removedBeforeSurface = 0
    for fi, f in cage.faces:
      if fi notin selSet:
        newFaces.add f
      elif fi < cage.surfaceFaceCount:
        inc removedBeforeSurface
    cage.faces = newFaces
    cage.surfaceFaceCount = max(0, cage.surfaceFaceCount - removedBeforeSurface)
  else:
    for fi in selected:
      let oldF = cage.faces[fi]
      var nf = newSeq[int32](oldF.len)
      for k in 0 ..< oldF.len:
        nf[k] = vMap[oldF[k]]
      cage.faces[fi] = nf

  # Append manifold pocket wall quads
  for e in boundaryEdges:
    let a = e[0]
    let b = e[1]
    let wa = vMap[a]
    let wb = vMap[b]
    cage.faces.add @[a, b, wb, wa]
    if rimCrease > 0'f32:
      cage.setCageCrease(a, b, rimCrease)
    if floorCrease > 0'f32 and not openBottom:
      cage.setCageCrease(wa, wb, floorCrease)

  # Crease vertical corner edges where rim turns sharply so pocket corners stay crisp
  if rimCrease > 0'f32:
    for vi in boundaryVerts:
      if vi in bIn and vi in bOut:
        let dIn = vUnit(vSub(cage.vertices[vi], cage.vertices[bIn[vi]]))
        let dOut = vUnit(vSub(cage.vertices[bOut[vi]], cage.vertices[vi]))
        if vDot(dIn, dOut) < 0.7'f32:
          cage.setCageCrease(vi, vMap[vi], rimCrease)

  # Compute exact floor SurfaceFrame at center of the UV recess
  let uMid = (u0 + u1) * 0.5'f32
  let vMid = (v0 + v1) * 0.5'f32
  if cage.hasPatch:
    let fr = surfaceFrame(cage.patch, uMid, vMid)
    result = SurfaceFrame(
      pos: vSub(fr.pos, vScale(fr.normal, depthM)),
      tangentU: fr.tangentU,
      tangentV: fr.tangentV,
      normal: fr.normal,
    )
  else:
    var floorPos = [0'f32, 0'f32, 0'f32]
    var floorN = [0'f32, 0'f32, 0'f32]
    for vi in regionVerts:
      floorPos = vAdd(floorPos, cage.vertices[vMap[vi]])
      floorN = vAdd(floorN, faceVertexNormal(cage, vi))
    floorPos = vScale(floorPos, 1'f32 / float32(regionVerts.len))
    let n = vUnit(floorN, [0'f32, 1'f32, 0'f32])
    let refAxis = if abs(n[0]) < 0.9'f32: [1'f32, 0'f32, 0'f32] else: [0'f32, 0'f32, 1'f32]
    let tU = vUnit(vSub(refAxis, vScale(n, vDot(refAxis, n))), [1'f32, 0'f32, 0'f32])
    let tV = vUnit(vCross(n, tU), [0'f32, 0'f32, -1'f32])
    result = SurfaceFrame(pos: floorPos, tangentU: tU, tangentV: tV, normal: n)

# ---------------------------------------------------------------------------
# 5. Bilateral X-Mirroring & Progressive Catmull-Clark Surface Fitting
# ---------------------------------------------------------------------------

func mirrorPanelCageX*(half: PanelCage,
                       weldEpsM = 1e-4'f32,
                       mirrorVaryingX = true): PanelCage =
  ## Mirror a right-half (`x >= 0`) `PanelCage` across `X = 0`, welding midline vertices,
  ## reversing mirrored face winding for outward normals, preserving creases, and negating
  ## `varying[i][0]` by default so rest-space stripes stay symmetric across the centerline.
  let n = half.vertices.len
  result = PanelCage(
    vertices: half.vertices,
    uv: half.uv,
    varying: half.varying,
    hasPatch: half.hasPatch,
    patch: half.patch,
    uKnots: half.uKnots,
    vKnots: half.vKnots,
    flangeVertMask: half.flangeVertMask,
    targetPositions: half.targetPositions,
    mirrorSymmetry: true,
  )
  var mirrorMap = newSeq[int32](n)
  for i in 0 ..< n:
    let p = half.vertices[i]
    if abs(p[0]) <= weldEpsM:
      result.vertices[i][0] = 0'f32
      if i < result.targetPositions.len:
        result.targetPositions[i][0] = 0'f32
      mirrorMap[i] = int32(i)
    else:
      let idx = int32(result.vertices.len)
      mirrorMap[i] = idx
      result.vertices.add [-p[0], p[1], p[2]]
      if i < half.uv.len:
        result.uv.add [1'f32 - half.uv[i][0], half.uv[i][1]]
      if i < half.varying.len:
        let v = half.varying[i]
        result.varying.add (if mirrorVaryingX: [-v[0], v[1], v[2]] else: v)
      if i < half.flangeVertMask.len:
        result.flangeVertMask.add half.flangeVertMask[i]
      if i < half.targetPositions.len:
        let tp = half.targetPositions[i]
        result.targetPositions.add [-tp[0], tp[1], tp[2]]

  for fi, f in half.faces:
    result.faces.add f
    var mf = newSeq[int32](f.len)
    for k in 0 ..< f.len:
      mf[k] = mirrorMap[f[f.len - 1 - k]]
    result.faces.add mf
  result.surfaceFaceCount = half.surfaceFaceCount * 2

  for k, s in half.creases:
    result.creases[k] = s
    let mk = creaseKey(mirrorMap[k.a], mirrorMap[k.b])
    if mk != k:
      result.creases[mk] = s

type
  SubdivEdgeInfo = object
    idx: int32
    f0, f1: int32
    count: int32
    sharp: float32

func subdivideOncePure*(cage: PanelCage): PanelCage =
  ## Pure Catmull-Clark subdivision pass with semi-sharp creases matching standard
  ## DeRose-Kass-Truong rules. Used internally for PIA fitting and standalone mesh evaluation.
  let nv = cage.vertices.len
  let nf = cage.faces.len
  if nv < 3 or nf == 0:
    raise newException(ValueError, "Empty PanelCage")
  let hasUv = cage.uv.len == nv
  let hasVar = cage.varying.len == nv

  var facePts = newSeq[Vec3f](nf)
  var faceUv = newSeq[Vec2f](if hasUv: nf else: 0)
  var faceVar = newSeq[Vec3f](if hasVar: nf else: 0)
  for fi, f in cage.faces:
    let inv = 1'f32 / float32(f.len)
    var pAcc = [0'f32, 0'f32, 0'f32]
    var vAcc = [0'f32, 0'f32, 0'f32]
    var uvAcc = [0'f32, 0'f32]
    for vi in f:
      pAcc = vAdd(pAcc, cage.vertices[vi])
      if hasUv:
        uvAcc[0] += cage.uv[vi][0]
        uvAcc[1] += cage.uv[vi][1]
      if hasVar:
        vAcc = vAdd(vAcc, cage.varying[vi])
    facePts[fi] = vScale(pAcc, inv)
    if hasUv: faceUv[fi] = [uvAcc[0] * inv, uvAcc[1] * inv]
    if hasVar: faceVar[fi] = vScale(vAcc, inv)

  var edges = initTable[CreaseEdge, SubdivEdgeInfo](nf * 3)
  var edgeList: seq[CreaseEdge]
  var vertFaces = newSeq[seq[int32]](nv)
  var vertEdges = newSeq[seq[int32]](nv)

  for fi, f in cage.faces:
    let m = f.len
    for k in 0 ..< m:
      let a = f[k]
      let b = f[(k + 1) mod m]
      vertFaces[a].add int32(fi)
      let ek = creaseKey(a, b)
      if ek notin edges:
        let eIdx = int32(edgeList.len)
        edgeList.add ek
        let sh = cage.creases.getOrDefault(ek, 0'f32)
        edges[ek] = SubdivEdgeInfo(idx: eIdx, f0: int32(fi), f1: -1, count: 1, sharp: sh)
        vertEdges[a].add eIdx
        vertEdges[b].add eIdx
      else:
        var info = edges[ek]
        if info.count == 1: info.f1 = int32(fi)
        inc info.count
        edges[ek] = info

  let ne = edgeList.len
  result.vertices = newSeq[Vec3f](nv + nf + ne)
  if hasUv: result.uv = newSeq[Vec2f](nv + nf + ne)
  if hasVar: result.varying = newSeq[Vec3f](nv + nf + ne)

  for fi in 0 ..< nf:
    result.vertices[nv + fi] = facePts[fi]
    if hasUv: result.uv[nv + fi] = faceUv[fi]
    if hasVar: result.varying[nv + fi] = faceVar[fi]

  for ei, ek in edgeList:
    let info = edges[ek]
    let a = ek.a; let b = ek.b
    let sharpP = vScale(vAdd(cage.vertices[a], cage.vertices[b]), 0.5'f32)
    let sharpUv = if hasUv: [(cage.uv[a][0] + cage.uv[b][0]) * 0.5'f32,
                             (cage.uv[a][1] + cage.uv[b][1]) * 0.5'f32] else: [0'f32, 0'f32]
    let sharpVar = if hasVar: vScale(vAdd(cage.varying[a], cage.varying[b]), 0.5'f32) else: [0'f32, 0'f32, 0'f32]
    let outIdx = nv + nf + ei
    if info.count != 2 or info.sharp >= 1'f32:
      result.vertices[outIdx] = sharpP
      if hasUv: result.uv[outIdx] = sharpUv
      if hasVar: result.varying[outIdx] = sharpVar
    else:
      let smoothP = vScale(vAdd(vAdd(cage.vertices[a], cage.vertices[b]),
                                vAdd(facePts[info.f0], facePts[info.f1])), 0.25'f32)
      let s = clamp(info.sharp, 0'f32, 1'f32)
      result.vertices[outIdx] = vLerp(smoothP, sharpP, s)
      if hasUv:
        let sUv = [(cage.uv[a][0] + cage.uv[b][0] + faceUv[info.f0][0] + faceUv[info.f1][0]) * 0.25'f32,
                   (cage.uv[a][1] + cage.uv[b][1] + faceUv[info.f0][1] + faceUv[info.f1][1]) * 0.25'f32]
        result.uv[outIdx] = [sUv[0] + (sharpUv[0] - sUv[0]) * s, sUv[1] + (sharpUv[1] - sUv[1]) * s]
      if hasVar:
        let sVar = vScale(vAdd(vAdd(cage.varying[a], cage.varying[b]),
                               vAdd(faceVar[info.f0], faceVar[info.f1])), 0.25'f32)
        result.varying[outIdx] = vLerp(sVar, sharpVar, s)
    if info.sharp > 1'f32:
      let childSharp = info.sharp - 1'f32
      result.creases[creaseKey(a, int32(outIdx))] = childSharp
      result.creases[creaseKey(b, int32(outIdx))] = childSharp

  for vi in 0 ..< nv:
    let p = cage.vertices[vi]
    let incidentE = vertEdges[vi]
    let incidentF = vertFaces[vi]
    var boundaryNeighbors: seq[int32]
    var creaseNeighbors: seq[int32]
    var creaseSum = 0'f32
    for ei in incidentE:
      let ek = edgeList[ei]
      let info = edges[ek]
      let other = if ek.a == int32(vi): ek.b else: ek.a
      if info.count != 2:
        boundaryNeighbors.add other
      elif info.sharp > 0'f32:
        creaseNeighbors.add other
        creaseSum += info.sharp

    if boundaryNeighbors.len >= 2:
      if boundaryNeighbors.len == 2:
        let a = boundaryNeighbors[0]; let b = boundaryNeighbors[1]
        result.vertices[vi] = vScale(vAdd(vAdd(cage.vertices[a], vScale(p, 6'f32)), cage.vertices[b]), 0.125'f32)
        if hasUv:
          result.uv[vi] = [(cage.uv[a][0] + cage.uv[vi][0] * 6'f32 + cage.uv[b][0]) * 0.125'f32,
                           (cage.uv[a][1] + cage.uv[vi][1] * 6'f32 + cage.uv[b][1]) * 0.125'f32]
        if hasVar:
          result.varying[vi] = vScale(vAdd(vAdd(cage.varying[a], vScale(cage.varying[vi], 6'f32)), cage.varying[b]), 0.125'f32)
      else:
        result.vertices[vi] = p
        if hasUv: result.uv[vi] = cage.uv[vi]
        if hasVar: result.varying[vi] = cage.varying[vi]
      continue

    if incidentF.len == 0 or incidentE.len < 2:
      result.vertices[vi] = p
      if hasUv: result.uv[vi] = cage.uv[vi]
      if hasVar: result.varying[vi] = cage.varying[vi]
      continue

    let nF = float32(incidentF.len)
    let nE = float32(incidentE.len)
    var avgF = [0'f32, 0'f32, 0'f32]
    var avgR = [0'f32, 0'f32, 0'f32]
    var avgVarF = [0'f32, 0'f32, 0'f32]
    var avgVarR = [0'f32, 0'f32, 0'f32]
    var avgUvF = [0'f32, 0'f32]
    var avgUvR = [0'f32, 0'f32]
    for fi in incidentF:
      avgF = vAdd(avgF, facePts[fi])
      if hasUv:
        avgUvF[0] += faceUv[fi][0]; avgUvF[1] += faceUv[fi][1]
      if hasVar: avgVarF = vAdd(avgVarF, faceVar[fi])
    avgF = vScale(avgF, 1'f32 / nF)
    if hasUv: avgUvF = [avgUvF[0] / nF, avgUvF[1] / nF]
    if hasVar: avgVarF = vScale(avgVarF, 1'f32 / nF)

    for ei in incidentE:
      let ek = edgeList[ei]
      avgR = vAdd(avgR, vScale(vAdd(cage.vertices[ek.a], cage.vertices[ek.b]), 0.5'f32))
      if hasUv:
        avgUvR[0] += (cage.uv[ek.a][0] + cage.uv[ek.b][0]) * 0.5'f32
        avgUvR[1] += (cage.uv[ek.a][1] + cage.uv[ek.b][1]) * 0.5'f32
      if hasVar:
        avgVarR = vAdd(avgVarR, vScale(vAdd(cage.varying[ek.a], cage.varying[ek.b]), 0.5'f32))
    avgR = vScale(avgR, 1'f32 / nE)
    if hasUv: avgUvR = [avgUvR[0] / nE, avgUvR[1] / nE]
    if hasVar: avgVarR = vScale(avgVarR, 1'f32 / nE)

    let smoothV = vScale(vAdd(vAdd(avgF, vScale(avgR, 2'f32)), vScale(p, nE - 3'f32)), 1'f32 / nE)
    if creaseNeighbors.len == 2:
      let a = creaseNeighbors[0]; let b = creaseNeighbors[1]
      let creaseV = vScale(vAdd(vAdd(cage.vertices[a], vScale(p, 6'f32)), cage.vertices[b]), 0.125'f32)
      let w = clamp(creaseSum * 0.5'f32, 0'f32, 1'f32)
      result.vertices[vi] = vLerp(smoothV, creaseV, w)
    elif creaseNeighbors.len >= 3:
      let w = clamp(creaseSum / float32(creaseNeighbors.len), 0'f32, 1'f32)
      result.vertices[vi] = vLerp(smoothV, p, w)
    else:
      result.vertices[vi] = smoothV

    if hasUv:
      result.uv[vi] = [(avgUvF[0] + avgUvR[0] * 2'f32 + cage.uv[vi][0] * (nE - 3'f32)) / nE,
                       (avgUvF[1] + avgUvR[1] * 2'f32 + cage.uv[vi][1] * (nE - 3'f32)) / nE]
    if hasVar:
      result.varying[vi] = vScale(vAdd(vAdd(avgVarF, vScale(avgVarR, 2'f32)), vScale(cage.varying[vi], nE - 3'f32)), 1'f32 / nE)

  result.faces = newSeqOfCap[seq[int32]](nf * 4)
  for fi, f in cage.faces:
    let m = f.len
    let fPt = int32(nv + fi)
    for k in 0 ..< m:
      let prevV = f[(k + m - 1) mod m]
      let currV = f[k]
      let nextV = f[(k + 1) mod m]
      let ePrev = int32(nv + nf) + edges[creaseKey(prevV, currV)].idx
      let eNext = int32(nv + nf) + edges[creaseKey(currV, nextV)].idx
      result.faces.add @[currV, eNext, fPt, ePrev]

func subdividePure*(cage: PanelCage, levels: int): PanelCage =
  ## Apply `levels` Catmull-Clark passes (0..4) to `cage`.
  if levels notin 0 .. 4:
    raise newException(ValueError, "Subdivision levels must be in 0..4")
  result = cage
  for _ in 0 ..< levels:
    result = subdivideOncePure(result)

func fitCageToSubdivision*(cage: var PanelCage, levels: int, iterations = 4, damping = 0.85'f32) =
  ## Progressive Iterative Approximation (PIA) pre-compensation so the Catmull-Clark
  ## subdivided surface at `levels` interpolates the exact analytic Coons patch, seam
  ## boundaries, and recess floors to sub-millimetre accuracy (eliminating border shrinkage).
  ## Displacement per vertex is bounded by local minimum edge length so no face can fold.
  if levels <= 0 or iterations <= 0 or cage.targetPositions.len != cage.vertices.len:
    return
  let nv = cage.vertices.len
  let hasMask = cage.flangeVertMask.len == nv
  var maxShift = newSeq[float32](nv)
  for i in 0 ..< nv:
    maxShift[i] = 1e9'f32
  for f in cage.faces:
    let m = f.len
    for k in 0 ..< m:
      let a = f[k]
      let b = f[(k + 1) mod m]
      let d = vDist(cage.targetPositions[a], cage.targetPositions[b])
      if d > 1e-6'f32:
        if d < maxShift[a]: maxShift[a] = d
        if d < maxShift[b]: maxShift[b] = d
  for i in 0 ..< nv:
    maxShift[i] = if maxShift[i] < 1e8'f32: maxShift[i] * 0.32'f32 else: 0.02'f32

  for _ in 0 ..< iterations:
    let sub = subdividePure(cage, levels)
    for i in 0 ..< nv:
      if hasMask and cage.flangeVertMask[i]:
        continue
      let err = vSub(cage.targetPositions[i], sub.vertices[i])
      var step = vScale(err, damping)
      if cage.mirrorSymmetry and abs(cage.targetPositions[i][0]) <= 1e-4'f32:
        step[0] = 0'f32
      var cand = vAdd(cage.vertices[i], step)
      let totalOff = vSub(cand, cage.targetPositions[i])
      let offLen = vLen(totalOff)
      if offLen > maxShift[i] and offLen > 1e-9'f32:
        cand = vAdd(cage.targetPositions[i], vScale(totalOff, maxShift[i] / offLen))
      cage.vertices[i] = cand

# ---------------------------------------------------------------------------
# 6. Outward Winding Verification & Seam Gap Measurement
# ---------------------------------------------------------------------------

func verifyOutwardWinding*(cage: PanelCage, referenceNormal = [0'f32, 0'f32, 0'f32]): WindingReport =
  ## Verify manifold topology, finite coordinates, non-degenerate faces, and outward normal
  ## orientation (against `cage.patch` when available, or `referenceNormal` when nonzero).
  result = WindingReport(ok: true)
  for v in cage.vertices:
    if not vIsFinite(v):
      inc result.nonFiniteVertices

  var dirEdgeCounts = initTable[(int32, int32), int]()
  var undirEdgeCounts = initTable[CreaseEdge, int]()
  let limitSurface = if cage.surfaceFaceCount > 0: min(cage.surfaceFaceCount, cage.faces.len) else: cage.faces.len
  let useRef = vLen(referenceNormal) > 1e-6'f32

  for fi, f in cage.faces:
    if f.len < 3:
      inc result.degenerateFaces
      continue
    let p0 = cage.vertices[f[0]]
    let p1 = cage.vertices[f[1]]
    let p2 = cage.vertices[f[2]]
    let n = vCross(vSub(p1, p0), vSub(p2, p0))
    if vLen(n) <= 1e-12'f32:
      inc result.degenerateFaces
    else:
      let fn = vUnit(n)
      if fi < limitSurface and cage.hasPatch and cage.uv.len == cage.vertices.len and not cage.mirrorSymmetry:
        var cu = 0'f32; var cv = 0'f32
        for vi in f:
          cu += cage.uv[vi][0]
          cv += cage.uv[vi][1]
        cu /= float32(f.len)
        cv /= float32(f.len)
        let expectedN = surfaceFrame(cage.patch, cu, cv).normal
        if vDot(fn, expectedN) < -0.15'f32:
          inc result.invertedFaces
      elif fi < limitSurface and useRef:
        if vDot(fn, vUnit(referenceNormal)) < -0.15'f32:
          inc result.invertedFaces

    for k in 0 ..< f.len:
      let a = f[k]
      let b = f[(k + 1) mod f.len]
      dirEdgeCounts[(a, b)] = dirEdgeCounts.getOrDefault((a, b)) + 1
      let ek = creaseKey(a, b)
      undirEdgeCounts[ek] = undirEdgeCounts.getOrDefault(ek) + 1

  for de, cnt in dirEdgeCounts:
    if cnt > 1:
      inc result.nonManifoldEdges
  for ek, cnt in undirEdgeCounts:
    if cnt > 2:
      inc result.nonManifoldEdges

  result.ok = (result.nonFiniteVertices == 0 and
               result.degenerateFaces == 0 and
               result.invertedFaces == 0 and
               result.nonManifoldEdges == 0)

func closestPointOnSegment(p, a, b: Vec3f): Vec3f =
  let ab = vSub(b, a)
  let denom = vLenSq(ab)
  if denom <= 1e-14'f32:
    return a
  let t = clamp(vDot(vSub(p, a), ab) / denom, 0'f32, 1'f32)
  vAdd(a, vScale(ab, t))

func collectRimEdges(cage: PanelCage): seq[(Vec3f, Vec3f)] =
  ## Collect boundary and creased rim segments of a subdivided or control cage.
  var edgeCounts = initTable[CreaseEdge, int]()
  for f in cage.faces:
    for k in 0 ..< f.len:
      let ek = creaseKey(f[k], f[(k + 1) mod f.len])
      edgeCounts[ek] = edgeCounts.getOrDefault(ek) + 1
  for ek, cnt in edgeCounts:
    if cnt == 1 or cage.creases.getOrDefault(ek, 0'f32) > 0'f32:
      result.add (cage.vertices[ek.a], cage.vertices[ek.b])

func nearestRimPoint(edges: seq[(Vec3f, Vec3f)], target: Vec3f): Vec3f =
  var bestD2 = 1e30'f32
  result = target
  for (a, b) in edges:
    let q = closestPointOnSegment(target, a, b)
    let d2 = vLenSq(vSub(target, q))
    if d2 < bestD2:
      bestD2 = d2
      result = q

func measureSeamGap*(cageA, cageB: PanelCage, seamCurve: Curve3D, samples = 17): SeamGapStats =
  ## Measure physical gap (metres) between the nearest rim edges of `cageA` and `cageB`
  ## sampled along their shared boundary curve `seamCurve`.
  let edgesA = collectRimEdges(cageA)
  let edgesB = collectRimEdges(cageB)
  if edgesA.len == 0 or edgesB.len == 0:
    raise newException(ValueError, "measureSeamGap requires non-empty rim edges on both cages")
  let n = max(2, samples)
  var minG = 1e30'f32
  var maxG = 0'f32
  var sumG = 0.0'f64
  for i in 0 ..< n:
    let t = float32(i) / float32(n - 1)
    let pt = sample(seamCurve, t)
    let qA = nearestRimPoint(edgesA, pt)
    let qB = nearestRimPoint(edgesB, pt)
    let g = vDist(qA, qB)
    if g < minG: minG = g
    if g > maxG: maxG = g
    sumG += float64(g)
  SeamGapStats(
    minGapM: minG,
    maxGapM: maxG,
    meanGapM: float32(sumG / float64(n)),
    sampleCount: n,
  )
