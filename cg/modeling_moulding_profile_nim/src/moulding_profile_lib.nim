## Classical 2D Moulding Profile Algebra, Mitered 3D Sweeps, Fluted Revolution,
## and Concave Ear-Clipping Polygon Extrusion.
##
## Coordinate Frames:
## - 2D Profile Space (Cartesian, right-handed):
##   Origin: bottom-back base of the moulding section (outward = 0, height = 0).
##   +outward (+X): horizontal projection away from the wall or revolution axis.
##   +height  (+Y): vertical rise upward along the profile face.
## - 3D Output Mesh Space (Cartesian, right-handed):
##   Origin: local origin of the swept path, arch center, polygon origin, or lathe base.
##   +X: right, +Y: up, +Z: forward/outward toward the viewer.
##   Units: dimensionless caller units (default millimetres or metres consistently).
import std/math

type
  Vec2f* = array[2, float32]
  Vec3f* = array[3, float32]

  MouldingSegmentKind* = enum
    msFillet
    msStep
    msChamfer
    msOvolo
    msCavetto
    msCymaRecta
    msCymaReversa
    msTorus
    msScotia
    msAstragal

  MouldingSegment* = object
    kind*: MouldingSegmentKind
    dx*: float32        ## Horizontal projection delta (+outward, -inward), caller units.
    dy*: float32        ## Vertical rise delta (>= 0), caller units.
    steps*: int         ## Curve subdivision count (>= 1 for curves).
    curveAmp*: float32  ## Curvature amplitude for cyma/torus/scotia (0 uses classical default).

  MouldingSpec* = object
    startOutward*: float32  ## Initial outward offset from origin, caller units.
    startHeight*: float32   ## Initial vertical height from origin, caller units.
    segments*: seq[MouldingSegment]

  ProfileSample* = object
    outward*: float32   ## Horizontal projection coordinate (+X).
    height*: float32    ## Vertical height coordinate (+Y).
    nOut*: float32      ## Unit outward normal X component.
    nHeight*: float32   ## Unit outward normal Y component.
    vCoord*: float32    ## Cumulative arc-length along profile.
    hardBreak*: bool    ## True when this sample terminates a smooth run (sharp crease).

  RawMesh* = object
    vertices*: seq[Vec3f]
    normals*: seq[Vec3f]
    uv*: seq[Vec2f]
    triangles*: seq[array[3, int32]]

const
  DefaultCurveSteps* = 8
  MaxMiterRatio* = 2.6'f32
  DefaultEpsilon* = 1e-6'f32

func add3(a, b: Vec3f): Vec3f {.inline.} =
  [a[0] + b[0], a[1] + b[1], a[2] + b[2]]

func sub3(a, b: Vec3f): Vec3f {.inline.} =
  [a[0] - b[0], a[1] - b[1], a[2] - b[2]]

func mul3(a: Vec3f, s: float32): Vec3f {.inline.} =
  [a[0] * s, a[1] * s, a[2] * s]

func dot3(a, b: Vec3f): float32 {.inline.} =
  a[0] * b[0] + a[1] * b[1] + a[2] * b[2]

func cross3(a, b: Vec3f): Vec3f {.inline.} =
  [a[1] * b[2] - a[2] * b[1],
   a[2] * b[0] - a[0] * b[2],
   a[0] * b[1] - a[1] * b[0]]

func len3(a: Vec3f): float32 {.inline.} =
  sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2])

func norm3(a: Vec3f, fallback: Vec3f = [0'f32, 1'f32, 0'f32]): Vec3f {.inline.} =
  let l = len3(a)
  if l > DefaultEpsilon: mul3(a, 1'f32 / l) else: fallback

func norm2(x, y: float32): Vec2f {.inline.} =
  let l = hypot(x, y)
  if l > DefaultEpsilon: [x / l, y / l] else: [1'f32, 0'f32]

func initMouldingSpec*(startOutward = 0.0'f32, startHeight = 0.0'f32): MouldingSpec =
  MouldingSpec(startOutward: startOutward, startHeight: startHeight, segments: @[])

func filletSeg*(height: float32): MouldingSegment =
  ## Vertical flat band rising by `height` (> 0).
  MouldingSegment(kind: msFillet, dx: 0'f32, dy: height, steps: 1)

func stepSeg*(projection: float32): MouldingSegment =
  ## Horizontal soffit (+projection) or ledge (-projection).
  MouldingSegment(kind: msStep, dx: projection, dy: 0'f32, steps: 1)

func chamferSeg*(projection, height: float32): MouldingSegment =
  ## Flat diagonal bevel across `(projection, height)`.
  MouldingSegment(kind: msChamfer, dx: projection, dy: height, steps: 1)

func ovoloSeg*(projection, height: float32, steps = DefaultCurveSteps): MouldingSegment =
  ## Convex quarter-round moulding.
  MouldingSegment(kind: msOvolo, dx: projection, dy: height, steps: max(2, steps))

func cavettoSeg*(projection, height: float32, steps = DefaultCurveSteps): MouldingSegment =
  ## Concave quarter-round hollow moulding.
  MouldingSegment(kind: msCavetto, dx: projection, dy: height, steps: max(2, steps))

func cymaRectaSeg*(projection, height: float32, steps = DefaultCurveSteps + 4,
                   curveAmp = 0.145'f32): MouldingSegment =
  ## Classical crowning S-curve: convex lower belly sweeping into concave upper lip.
  MouldingSegment(kind: msCymaRecta, dx: projection, dy: height,
                  steps: max(4, steps), curveAmp: curveAmp)

func cymaReversaSeg*(projection, height: float32, steps = DefaultCurveSteps + 4,
                     curveAmp = 0.145'f32): MouldingSegment =
  ## Classical ogee S-curve: concave lower cove swelling into convex upper shoulder.
  MouldingSegment(kind: msCymaReversa, dx: projection, dy: height,
                  steps: max(4, steps), curveAmp: curveAmp)

func torusSeg*(radius: float32, height = 0.0'f32, steps = DefaultCurveSteps): MouldingSegment =
  ## Convex half-round convex bead or column base ring.
  let h = if height > 0'f32: height else: radius * 2'f32
  MouldingSegment(kind: msTorus, dx: radius, dy: h, steps: max(4, steps))

func scotiaSeg*(depth: float32, height = 0.0'f32, steps = DefaultCurveSteps): MouldingSegment =
  ## Deep concave half-round channel (classic base shadow line).
  let h = if height > 0'f32: height else: depth * 2'f32
  MouldingSegment(kind: msScotia, dx: depth, dy: h, steps: max(4, steps))

func astragalSeg*(radius: float32, steps = DefaultCurveSteps): MouldingSegment =
  ## Small convex semicircular necking bead flanked by crisp edge breaks.
  MouldingSegment(kind: msAstragal, dx: radius, dy: radius * 2'f32, steps: max(4, steps))

func addSegment*(spec: var MouldingSpec, seg: MouldingSegment) =
  spec.segments.add seg

func sampleProfile*(spec: MouldingSpec): seq[ProfileSample] =
  ## Evaluates a `MouldingSpec` into ordered 2D samples with exact analytical normals
  ## and sharp-crease duplicate vertices between segments so fillets remain razor-crisp.
  type SegPt = tuple[x, y, tx, ty: float32]
  var curX = spec.startOutward
  var curY = spec.startHeight
  var arcLen = 0.0'f32
  let piF = float32(PI)
  let halfPi = piF * 0.5'f32

  proc emitStrip(pts: openArray[SegPt], outSamples: var seq[ProfileSample],
                 cx, cy, al: var float32) {.noSideEffect.} =
    if pts.len >= 2:
      for i in 0..<pts.len:
        if i > 0:
          al += hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y)
        let n = norm2(pts[i].ty, -pts[i].tx)
        outSamples.add ProfileSample(
          outward: pts[i].x,
          height: pts[i].y,
          nOut: n[0],
          nHeight: n[1],
          vCoord: al,
          hardBreak: (i == pts.len - 1)
        )
      cx = pts[^1].x
      cy = pts[^1].y

  for seg in spec.segments:
    let st = max(1, seg.steps)
    case seg.kind
    of msFillet:
      if seg.dy <= DefaultEpsilon: continue
      emitStrip([
        (curX, curY, 0'f32, seg.dy),
        (curX, curY + seg.dy, 0'f32, seg.dy)
      ], result, curX, curY, arcLen)
    of msStep:
      if abs(seg.dx) <= DefaultEpsilon: continue
      emitStrip([
        (curX, curY, seg.dx, 0'f32),
        (curX + seg.dx, curY, seg.dx, 0'f32)
      ], result, curX, curY, arcLen)
    of msChamfer:
      if hypot(seg.dx, seg.dy) <= DefaultEpsilon: continue
      emitStrip([
        (curX, curY, seg.dx, seg.dy),
        (curX + seg.dx, curY + seg.dy, seg.dx, seg.dy)
      ], result, curX, curY, arcLen)
    of msOvolo:
      if abs(seg.dx) <= DefaultEpsilon or seg.dy <= DefaultEpsilon: continue
      var pts = newSeq[SegPt](st + 1)
      for i in 0..st:
        let t = float32(i) / float32(st)
        let a = t * halfPi
        if seg.dx > 0'f32:
          pts[i] = (
            curX + seg.dx * sin(a),
            curY + seg.dy * (1'f32 - cos(a)),
            seg.dx * cos(a) * halfPi,
            seg.dy * sin(a) * halfPi
          )
        else:
          pts[i] = (
            curX + seg.dx * (1'f32 - cos(a)),
            curY + seg.dy * sin(a),
            seg.dx * sin(a) * halfPi,
            seg.dy * cos(a) * halfPi
          )
      emitStrip(pts, result, curX, curY, arcLen)
    of msCavetto:
      if abs(seg.dx) <= DefaultEpsilon or seg.dy <= DefaultEpsilon: continue
      var pts = newSeq[SegPt](st + 1)
      for i in 0..st:
        let t = float32(i) / float32(st)
        let a = t * halfPi
        if seg.dx > 0'f32:
          pts[i] = (
            curX + seg.dx * (1'f32 - cos(a)),
            curY + seg.dy * sin(a),
            seg.dx * sin(a) * halfPi,
            seg.dy * cos(a) * halfPi
          )
        else:
          pts[i] = (
            curX + seg.dx * sin(a),
            curY + seg.dy * (1'f32 - cos(a)),
            seg.dx * cos(a) * halfPi,
            seg.dy * sin(a) * halfPi
          )
      emitStrip(pts, result, curX, curY, arcLen)
    of msCymaRecta, msCymaReversa:
      if seg.dy <= DefaultEpsilon: continue
      let amp = if seg.curveAmp > 0'f32: seg.curveAmp else: 0.145'f32
      let signK = if seg.kind == msCymaRecta: 1'f32 else: -1'f32
      let k = signK * amp
      var pts = newSeq[SegPt](st + 1)
      let baseDx = if abs(seg.dx) > DefaultEpsilon: seg.dx else: seg.dy * 0.5'f32
      for i in 0..st:
        let t = float32(i) / float32(st)
        let x = curX + seg.dx * t + baseDx * k * sin(2'f32 * piF * t)
        let y = curY + seg.dy * t
        let tx = seg.dx + baseDx * k * 2'f32 * piF * cos(2'f32 * piF * t)
        let ty = seg.dy
        pts[i] = (x, y, tx, ty)
      emitStrip(pts, result, curX, curY, arcLen)
    of msTorus, msAstragal:
      if seg.dx <= DefaultEpsilon or seg.dy <= DefaultEpsilon: continue
      let rx = seg.dx
      let ry = seg.dy * 0.5'f32
      var pts = newSeq[SegPt](st + 1)
      for i in 0..st:
        let t = float32(i) / float32(st)
        let a = -halfPi + t * piF
        pts[i] = (
          curX + rx * cos(a),
          curY + ry * (1'f32 + sin(a)),
          -rx * sin(a) * piF,
          ry * cos(a) * piF
        )
      emitStrip(pts, result, curX, curY, arcLen)
    of msScotia:
      if seg.dx <= DefaultEpsilon or seg.dy <= DefaultEpsilon: continue
      let rx = seg.dx
      let ry = seg.dy * 0.5'f32
      var pts = newSeq[SegPt](st + 1)
      for i in 0..st:
        let t = float32(i) / float32(st)
        let a = -halfPi + t * piF
        pts[i] = (
          curX - rx * cos(a),
          curY + ry * (1'f32 + sin(a)),
          rx * sin(a) * piF,
          ry * cos(a) * piF
        )
      emitStrip(pts, result, curX, curY, arcLen)

func profileBounds*(samples: openArray[ProfileSample]): tuple[minOut, maxOut, minH, maxH: float32] =
  if samples.len == 0:
    return (0'f32, 0'f32, 0'f32, 0'f32)
  result = (samples[0].outward, samples[0].outward, samples[0].height, samples[0].height)
  for s in samples:
    if s.outward < result.minOut: result.minOut = s.outward
    if s.outward > result.maxOut: result.maxOut = s.outward
    if s.height < result.minH: result.minH = s.height
    if s.height > result.maxH: result.maxH = s.height

func addTriSafe(m: var RawMesh, a, b, c: int32) =
  let ab = sub3(m.vertices[b], m.vertices[a])
  let ac = sub3(m.vertices[c], m.vertices[a])
  let cr = cross3(ab, ac)
  if dot3(cr, cr) > 1e-18'f32:
    m.triangles.add [a, b, c]

func sweepMoulding*(samples: openArray[ProfileSample],
                    path: openArray[Vec3f],
                    upDir: Vec3f = [0'f32, 1'f32, 0'f32],
                    closed = false,
                    miterLimit = MaxMiterRatio): RawMesh =
  ## Sweeps a 2D classical profile along a 3D polyline path with exact corner miters.
  ## For a path running left-to-right (+X) with upDir = +Y, the profile projects along +Z.
  ## Preserves hard crease breaks (`hardBreak`) so fillets and flat fascias stay crisp.
  if samples.len < 2 or path.len < 2:
    return
  let up = norm3(upDir)
  let nPts = path.len
  let nSeg = if closed: nPts else: nPts - 1

  var segDirs = newSeq[Vec3f](nSeg)
  var segOuts = newSeq[Vec3f](nSeg)
  var segLens = newSeq[float32](nSeg)
  for i in 0..<nSeg:
    let a = path[i]
    let b = path[(i + 1) mod nPts]
    let d = sub3(b, a)
    segLens[i] = len3(d)
    segDirs[i] = norm3(d, [1'f32, 0'f32, 0'f32])
    # cross(dir, up) gives +Z when dir = +X (left-to-right) and up = +Y
    segOuts[i] = norm3(cross3(segDirs[i], up), [0'f32, 0'f32, 1'f32])

  # Compute miter vectors at each path station
  var miters = newSeq[Vec3f](nPts)
  var uCoord = newSeq[float32](nPts + 1)
  var accumU = 0'f32
  for i in 0..<nPts:
    uCoord[i] = accumU
    if i < nSeg: accumU += segLens[i]
    if (not closed) and i == 0:
      miters[i] = segOuts[0]
    elif (not closed) and i == nPts - 1:
      miters[i] = segOuts[nSeg - 1]
    else:
      let prevIdx = (i - 1 + nSeg) mod nSeg
      let nextIdx = i mod nSeg
      let o0 = segOuts[prevIdx]
      let o1 = segOuts[nextIdx]
      let bis = norm3(add3(o0, o1), o0)
      let denom = dot3(bis, o0)
      let scale = if denom > 1'f32 / miterLimit: 1'f32 / denom else: miterLimit
      miters[i] = mul3(bis, scale)
  uCoord[nPts] = accumU

  # Emit one strip per path segment so sharp corners don't smear normals across 90-degree miters
  let nProf = samples.len
  for s in 0..<nSeg:
    let i0 = s
    let i1 = (s + 1) mod nPts
    let p0 = path[i0]
    let p1 = path[i1]
    let m0 = miters[i0]
    let m1 = miters[i1]
    let segOut = segOuts[s]
    let u0 = uCoord[s]
    let u1 = uCoord[s + 1]
    let baseIdx = int32(result.vertices.len)

    for k in 0..<nProf:
      let sp = samples[k]
      let v0 = add3(p0, add3(mul3(m0, sp.outward), mul3(up, sp.height)))
      let v1 = add3(p1, add3(mul3(m1, sp.outward), mul3(up, sp.height)))
      let nrm = norm3(add3(mul3(segOut, sp.nOut), mul3(up, sp.nHeight)), segOut)
      result.vertices.add v0
      result.normals.add nrm
      result.uv.add [u0, sp.vCoord]
      result.vertices.add v1
      result.normals.add nrm
      result.uv.add [u1, sp.vCoord]

    for k in 0..<(nProf - 1):
      if samples[k].hardBreak: continue
      let a = baseIdx + int32(k * 2)
      let b = a + 1
      let c = baseIdx + int32((k + 1) * 2)
      let d = c + 1
      # Winding: (a, b, d) and (a, d, c) faces outward along segOut (+Z when dir=+X, up=+Y)
      result.addTriSafe(a, b, d)
      result.addTriSafe(a, d, c)

func sweepPlanarArch*(samples: openArray[ProfileSample],
                      archPath: openArray[Vec2f],
                      archRadialOut: openArray[Vec2f]): RawMesh =
  ## Sweeps a 2D moulding profile around a planar XY arch curve.
  ## `samples[k].height` moves radially outward along `archRadialOut[i]` in XY,
  ## while `samples[k].outward` projects forward along +Z from the wall face.
  if samples.len < 2 or archPath.len < 2 or archPath.len != archRadialOut.len:
    return
  let nPts = archPath.len
  let nProf = samples.len
  var uCoord = newSeq[float32](nPts)
  for i in 1..<nPts:
    uCoord[i] = uCoord[i - 1] + hypot(archPath[i][0] - archPath[i - 1][0],
                                      archPath[i][1] - archPath[i - 1][1])

  for i in 0..<nPts:
    let pt = archPath[i]
    let rad = norm2(archRadialOut[i][0], archRadialOut[i][1])
    for k in 0..<nProf:
      let sp = samples[k]
      let vx = pt[0] + rad[0] * sp.height
      let vy = pt[1] + rad[1] * sp.height
      let vz = sp.outward
      let nx = rad[0] * sp.nHeight
      let ny = rad[1] * sp.nHeight
      let nz = sp.nOut
      result.vertices.add [vx, vy, vz]
      result.normals.add norm3([nx, ny, nz], [0'f32, 0'f32, 1'f32])
      result.uv.add [uCoord[i], sp.vCoord]

  for i in 0..<(nPts - 1):
    let row0 = int32(i * nProf)
    let row1 = int32((i + 1) * nProf)
    for k in 0..<(nProf - 1):
      if samples[k].hardBreak: continue
      let a = row0 + int32(k)
      let b = row1 + int32(k)
      let c = row0 + int32(k + 1)
      let d = row1 + int32(k + 1)
      result.addTriSafe(a, b, d)
      result.addTriSafe(a, d, c)

func revolveFluted*(samples: openArray[ProfileSample],
                    sides = 48,
                    flutes = 0,
                    fluteDepth = 0.0'f32,
                    fluteStartY = 0.0'f32,
                    fluteEndY = 1e6'f32,
                    twistRadPerUnit = 0.0'f32,
                    entasisAmp = 0.0'f32): RawMesh =
  ## Revolves a 2D moulding profile around the +Y axis with optional classical concave
  ## fluting, entasis bulge, and barley-twist modulation, keeping hard creases crisp.
  if samples.len < 2 or sides < 3:
    return
  let nProf = samples.len
  let twoPi = float32(2.0 * PI)
  let bnd = profileBounds(samples)
  let hSpan = max(bnd.maxH - bnd.minH, DefaultEpsilon)
  let fluteSpan = max(fluteEndY - fluteStartY, DefaultEpsilon)

  func fluteFactor(theta, y: float32): float32 =
    if flutes <= 0 or fluteDepth <= DefaultEpsilon: return 0'f32
    if y <= fluteStartY or y >= fluteEndY: return 0'f32
    # Smooth apophyge fade-in/out at top and bottom of column flutes (8% end scallops)
    let u = (y - fluteStartY) / fluteSpan
    let fade = min(min(u / 0.06'f32, (1'f32 - u) / 0.06'f32), 1'f32)
    let sFade = fade * fade * (3'f32 - 2'f32 * fade)
    # Concave half-channel with narrow flat arris/fillet between flutes
    let ph = (theta + twistRadPerUnit * (y - fluteStartY)) * float32(flutes)
    let c = cos(ph)
    # Channel active where cos(ph) > -0.65 (leaves 20% flat fillet arris between flutes)
    if c <= -0.65'f32: return 0'f32
    let ch = (c + 0.65'f32) / 1.65'f32
    fluteDepth * sFade * sqrt(ch)

  func radiusAt(sp: ProfileSample, theta: float32): float32 =
    let u = clamp((sp.height - bnd.minH) / hSpan, 0'f32, 1'f32)
    let ent = 1'f32 + entasisAmp * sin(u * float32(PI))
    max(0'f32, sp.outward * ent - fluteFactor(theta, sp.height))

  # Group consecutive smooth runs between hardBreaks so creases stay sharp
  var runStart = 0
  while runStart < nProf - 1:
    var runEnd = runStart
    while runEnd < nProf - 1 and not samples[runEnd].hardBreak:
      inc runEnd
    if runEnd > runStart:
      let rows = runEnd - runStart + 1
      let cols = sides + 1
      let baseV = int32(result.vertices.len)
      for r in 0..<rows:
        let sp = samples[runStart + r]
        for c in 0..<cols:
          let u = float32(c) / float32(sides)
          let th = u * twoPi
          let rad = radiusAt(sp, th)
          let ct = cos(th)
          let st = sin(th)
          result.vertices.add [rad * ct, sp.height, -rad * st]
          # Analytical normal perturbed smoothly if fluted; recomputed from faces below when fluted
          result.normals.add norm3([sp.nOut * ct, sp.nHeight, -sp.nOut * st], [ct, 0'f32, -st])
          result.uv.add [u, sp.vCoord]

      let triStart = result.triangles.len
      for r in 0..<(rows - 1):
        for c in 0..<sides:
          let a = baseV + int32(r * cols + c)
          let b = a + 1
          let d = baseV + int32((r + 1) * cols + c + 1)
          let e = d - 1
          result.addTriSafe(a, b, d)
          result.addTriSafe(a, d, e)

      # Recompute smooth run normals from actual displaced geometry when fluting/entasis is active
      if (flutes > 0 and fluteDepth > DefaultEpsilon) or abs(entasisAmp) > DefaultEpsilon:
        let countV = rows * cols
        var acc = newSeq[Vec3f](countV)
        for ti in triStart..<result.triangles.len:
          let t = result.triangles[ti]
          let fn = cross3(sub3(result.vertices[t[1]], result.vertices[t[0]]),
                          sub3(result.vertices[t[2]], result.vertices[t[0]]))
          for idx in t:
            let loc = int(idx - baseV)
            acc[loc] = add3(acc[loc], fn)
        # Weld seam normal between col 0 and col sides
        for r in 0..<rows:
          let i0 = r * cols
          let i1 = r * cols + sides
          let avg = add3(acc[i0], acc[i1])
          acc[i0] = avg
          acc[i1] = avg
        for loc in 0..<countV:
          result.normals[int(baseV) + loc] = norm3(acc[loc], result.normals[int(baseV) + loc])
    runStart = runEnd + 1

func signedArea2D*(poly: openArray[Vec2f]): float32 =
  ## Signed area of a simple 2D polygon (> 0 for counterclockwise).
  let n = poly.len
  if n < 3: return 0'f32
  var sum = 0'f32
  for i in 0..<n:
    let j = (i + 1) mod n
    sum += poly[i][0] * poly[j][1] - poly[j][0] * poly[i][1]
  sum * 0.5'f32

func cross2D(a, b, c: Vec2f): float32 {.inline.} =
  (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])

func pointInTri2D(p, a, b, c: Vec2f): bool {.inline.} =
  let c1 = cross2D(a, b, p)
  let c2 = cross2D(b, c, p)
  let c3 = cross2D(c, a, p)
  c1 >= -1e-6'f32 and c2 >= -1e-6'f32 and c3 >= -1e-6'f32

func triangulatePolygon2D*(poly: openArray[Vec2f]): seq[array[3, int32]] =
  ## Ear-clipping triangulation for arbitrary simple 2D polygons (convex or concave).
  ## Assumes counterclockwise winding; returns indices into `poly`.
  let n = poly.len
  if n < 3: return
  var idx = newSeq[int32](n)
  for i in 0..<n: idx[i] = int32(i)
  if signedArea2D(poly) < 0'f32:
    # Reverse index order internally so ear test always expects CCW
    for i in 0..<(n div 2):
      swap(idx[i], idx[n - 1 - i])

  var guard = n * n + 16
  while idx.len > 3 and guard > 0:
    dec guard
    var clipped = false
    let m = idx.len
    for i in 0..<m:
      let prev = idx[(i - 1 + m) mod m]
      let curr = idx[i]
      let next = idx[(i + 1) mod m]
      let a = poly[prev]
      let b = poly[curr]
      let c = poly[next]
      if cross2D(a, b, c) <= 1e-7'f32: continue # reflex or collinear
      var containsOther = false
      for j in 0..<m:
        let testIdx = idx[j]
        if testIdx == prev or testIdx == curr or testIdx == next: continue
        if pointInTri2D(poly[testIdx], a, b, c):
          containsOther = true
          break
      if not containsOther:
        result.add [prev, curr, next]
        idx.delete(i)
        clipped = true
        break
    if not clipped:
      # Fallback for nearly collinear vertices: clip the sharpest convex corner
      var bestI = 0
      var bestCr = -1e30'f32
      for i in 0..<m:
        let cr = cross2D(poly[idx[(i - 1 + m) mod m]], poly[idx[i]], poly[idx[(i + 1) mod m]])
        if cr > bestCr:
          bestCr = cr
          bestI = i
      let prev = idx[(bestI - 1 + m) mod m]
      let curr = idx[bestI]
      let next = idx[(bestI + 1) mod m]
      if bestCr > 1e-9'f32:
        result.add [prev, curr, next]
      idx.delete(bestI)

  if idx.len == 3:
    if cross2D(poly[idx[0]], poly[idx[1]], poly[idx[2]]) > 1e-9'f32:
      result.add [idx[0], idx[1], idx[2]]

func extrudePolygon*(outline: openArray[Vec2f], depth: float32,
                     zOffset = 0.0'f32): RawMesh =
  ## Extrudes an arbitrary simple 2D polygon (convex OR concave, e.g. arch spandrels,
  ## carved scroll corbels, pediment walls) along +Z from `zOffset` to `zOffset + depth`.
  if outline.len < 3 or depth <= DefaultEpsilon:
    return
  var poly = @outline
  if signedArea2D(poly) < 0'f32:
    for i in 0..<(poly.len div 2):
      swap(poly[i], poly[poly.len - 1 - i])

  let tris = triangulatePolygon2D(poly)
  if tris.len == 0: return
  let n = poly.len
  let z0 = zOffset
  let z1 = zOffset + depth

  # Front cap (+Z)
  let frontBase = int32(result.vertices.len)
  for p in poly:
    result.vertices.add [p[0], p[1], z1]
    result.normals.add [0'f32, 0'f32, 1'f32]
    result.uv.add p
  for t in tris:
    result.addTriSafe(frontBase + t[0], frontBase + t[1], frontBase + t[2])

  # Back cap (-Z)
  let backBase = int32(result.vertices.len)
  for p in poly:
    result.vertices.add [p[0], p[1], z0]
    result.normals.add [0'f32, 0'f32, -1'f32]
    result.uv.add p
  for t in tris:
    result.addTriSafe(backBase + t[0], backBase + t[2], backBase + t[1])

  # Crisp per-edge side walls
  var edgeU = 0'f32
  for i in 0..<n:
    let a = poly[i]
    let b = poly[(i + 1) mod n]
    let dx = b[0] - a[0]
    let dy = b[1] - a[1]
    let segL = hypot(dx, dy)
    if segL <= DefaultEpsilon: continue
    let n2 = norm2(dy, -dx)
    let n3 = [n2[0], n2[1], 0'f32]
    let sBase = int32(result.vertices.len)
    result.vertices.add [a[0], a[1], z0]
    result.normals.add n3
    result.uv.add [edgeU, 0'f32]
    result.vertices.add [b[0], b[1], z0]
    result.normals.add n3
    result.uv.add [edgeU + segL, 0'f32]
    result.vertices.add [b[0], b[1], z1]
    result.normals.add n3
    result.uv.add [edgeU + segL, depth]
    result.vertices.add [a[0], a[1], z1]
    result.normals.add n3
    result.uv.add [edgeU, depth]
    result.addTriSafe(sBase, sBase + 1, sBase + 2)
    result.addTriSafe(sBase, sBase + 2, sBase + 3)
    edgeU += segL

func hashChiselU32(x, y, z, seed: uint32): uint32 {.inline.} =
  var h = x * 0x27d4eb2d'u32 xor y * 0x165667b1'u32 xor z * 0xd3a2646c'u32 xor (seed * 0x9e3779b9'u32)
  h = (h xor (h shr 16)) * 0x7feb352d'u32
  h = (h xor (h shr 15)) * 0x846ca68b'u32
  h xor (h shr 16)

func hashChiselF(ix, iy, iz: int32, seed: uint32): float32 {.inline.} =
  float32(hashChiselU32(cast[uint32](ix), cast[uint32](iy), cast[uint32](iz), seed) shr 8) * (1'f32 / 16777216'f32)

func noiseChisel3(p: Vec3f, seed: uint32): float32 {.inline.} =
  let fx = floor(p[0]); let fy = floor(p[1]); let fz = floor(p[2])
  let ix = int32(fx); let iy = int32(fy); let iz = int32(fz)
  let tx = p[0] - fx; let ty = p[1] - fy; let tz = p[2] - fz
  let ux = tx * tx * (3'f32 - 2'f32 * tx)
  let uy = ty * ty * (3'f32 - 2'f32 * ty)
  let uz = tz * tz * (3'f32 - 2'f32 * tz)
  let n000 = hashChiselF(ix, iy, iz, seed);       let n100 = hashChiselF(ix + 1, iy, iz, seed)
  let n010 = hashChiselF(ix, iy + 1, iz, seed);   let n110 = hashChiselF(ix + 1, iy + 1, iz, seed)
  let n001 = hashChiselF(ix, iy, iz + 1, seed);   let n101 = hashChiselF(ix + 1, iy, iz + 1, seed)
  let n011 = hashChiselF(ix, iy + 1, iz + 1, seed); let n111 = hashChiselF(ix + 1, iy + 1, iz + 1, seed)
  let x00 = n000 + (n100 - n000) * ux
  let x10 = n010 + (n110 - n010) * ux
  let x01 = n001 + (n101 - n001) * ux
  let x11 = n011 + (n111 - n011) * ux
  let y0 = x00 + (x10 - x00) * uy
  let y1 = x01 + (x11 - x01) * uy
  (y0 + (y1 - y0) * uz) * 2'f32 - 1'f32

func chiselDisplace*(mesh: RawMesh, chipAmp = 0.003'f32, freq = 18.0'f32,
                     seed: uint32 = 1'u32): RawMesh =
  ## Applies seam-safe organic hand-chiseled displacement to any `RawMesh`.
  ## Displacement is evaluated strictly from 3D vertex position so split-normal hard
  ## creases remain 100% watertight without tearing, then normals are recomputed per
  ## original triangle connectivity so flat/curved shading groups stay crisp.
  if mesh.vertices.len == 0 or chipAmp <= DefaultEpsilon:
    return mesh
  result = mesh
  for i, p in mesh.vertices:
    let q = mul3(p, freq)
    let dx = noiseChisel3(q, seed)
    let dy = noiseChisel3(add3(q, [11.3'f32, -7.1'f32, 4.7'f32]), seed + 37'u32)
    let dz = noiseChisel3(add3(q, [-5.9'f32, 13.4'f32, -9.2'f32]), seed + 83'u32)
    result.vertices[i] = add3(p, mul3([dx, dy, dz], chipAmp))

  # Recompute normals from displaced triangles while respecting original split seams
  var acc = newSeq[Vec3f](result.vertices.len)
  for t in result.triangles:
    let ab = sub3(result.vertices[t[1]], result.vertices[t[0]])
    let ac = sub3(result.vertices[t[2]], result.vertices[t[0]])
    let fn = cross3(ab, ac)
    if dot3(fn, fn) > 1e-18'f32:
      acc[t[0]] = add3(acc[t[0]], fn)
      acc[t[1]] = add3(acc[t[1]], fn)
      acc[t[2]] = add3(acc[t[2]], fn)
  for i in 0..<result.normals.len:
    result.normals[i] = norm3(acc[i], mesh.normals[i])

func creaseSplitMesh*(mesh: RawMesh, creaseAngleDeg = 38.0'f32): RawMesh =
  ## Splits vertex normals cleanly along edges sharper than `creaseAngleDeg` while
  ## keeping smooth curved regions seamlessly welded. Eliminates the soft "clay-shaded"
  ## normal bleed across crisp architectural fillets, flute arrises, lathe collars,
  ## rib mouldings, and bevelled stone edges without altering vertex positions.
  let nVerts = mesh.vertices.len
  let nTris = mesh.triangles.len
  if nVerts == 0 or nTris == 0:
    return mesh
  let cosThresh = cos(clamp(creaseAngleDeg, 1.0'f32, 179.0'f32) * float32(PI) / 180.0'f32)

  var faceAreaN = newSeq[Vec3f](nTris)
  var faceUnitN = newSeq[Vec3f](nTris)
  var adj = newSeq[seq[int]](nVerts)
  for ti, t in mesh.triangles:
    let a = mesh.vertices[t[0]]
    let b = mesh.vertices[t[1]]
    let c = mesh.vertices[t[2]]
    let fn = cross3(sub3(b, a), sub3(c, a))
    faceAreaN[ti] = fn
    faceUnitN[ti] = norm3(fn, mesh.normals[t[0]])
    adj[t[0]].add ti
    adj[t[1]].add ti
    adj[t[2]].add ti

  # Track emitted split vertices per original vertex index to reuse matching smoothing groups
  var emitted = newSeq[seq[tuple[outIdx: int32, nrm: Vec3f]]](nVerts)
  result.triangles = newSeqOfCap[array[3, int32]](nTris)

  for ti, t in mesh.triangles:
    var outTri: array[3, int32]
    let uTi = faceUnitN[ti]
    for corner in 0..2:
      let v = int(t[corner])
      var acc = [0'f32, 0'f32, 0'f32]
      for tj in adj[v]:
        if dot3(uTi, faceUnitN[tj]) >= cosThresh:
          acc = add3(acc, faceAreaN[tj])
      let nCorner = norm3(acc, uTi)
      var foundIdx = -1'i32
      for e in emitted[v]:
        if dot3(e.nrm, nCorner) > 0.9992'f32:
          foundIdx = e.outIdx
          break
      if foundIdx < 0:
        foundIdx = int32(result.vertices.len)
        result.vertices.add mesh.vertices[v]
        result.normals.add nCorner
        result.uv.add (if v < mesh.uv.len: mesh.uv[v] else: [0'f32, 0'f32])
        emitted[v].add (foundIdx, nCorner)
      outTri[corner] = foundIdx
    result.triangles.add outTri

