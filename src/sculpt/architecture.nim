## Architectural & Ornamental Form Grammar (`sculpt/architecture`).
##
## Raises classical and Romantic-era architectural detail from hand-placed boxes into
## compile-time validated Nim metaprogramming grammars:
## - `moulding` macro: declarative 2D classical profiles (fillet, ovolo, cavetto,
##   cyma recta, ogee, torus, scotia, astragal) with sharp-crease normal splitting.
## - `facade` macro: compile-time checked architectural split grammar enforcing
##   bay spacing, quoin clearance, and arch headroom at `nim c`.
## - Architectural Orders (`aoRomanticBeauxArts`, `aoVictorianGothic`, `aoModernStarter`):
##   compile the same blueprint into dramatically different historical silhouettes.
## - Unifies parametric moulding sweeps & concave ear-clipped spandrels (`cg/modeling_moulding_profile_nim`)
##   with implicit SDF-carved baroque keystone rosettes (`sculpt/implicit`).
import std/[macros, math, sets]
import ./[api, forms, implicit]
import ../../cg/modeling_moulding_profile_nim/src/moulding_profile_lib as mp
export api, forms

type
  ArchKind* = enum
    akSemicircular
    akSegmental
    akPointedGothic

  ArchitecturalOrder* = enum
    aoRomanticBeauxArts
    aoVictorianGothic
    aoModernStarter

  RoofKind* = enum
    rkMansard
    rkParapet

  OpeningKind* = enum
    okArchedWindow
    okPortal

  MouldingProfile* = object
    spec*: mp.MouldingSpec
    samples*: seq[mp.ProfileSample]

  ArchitecturalPalette* = object
    stone*: Finish        ## Primary ashlar / carved limestone walls & spandrels.
    trimStone*: Finish    ## Brighter dressed stone for cornices, quoins, voussoirs & keystones.
    plinthStone*: Finish  ## Darker rusticated granite/limestone base & entry steps.
    wood*: Finish         ## Oiled mahogany / dark walnut doors & window sashes.
    shutterWood*: Finish  ## Painted or aged heritage timber shutters.
    iron*: Finish         ## Forged blackened wrought iron for balconies & roof cresting.
    brass*: Finish        ## Aged patinated brass for knockers, finials & hardware.
    slate*: Finish        ## Blue-grey mansard roof slate.
    zinc*: Finish         ## Weathered standing-seam zinc flashing & dormer cheeks.
    glass*: Finish        ## Dark exterior reflective window glass.
    interiorGlow*: Finish ## Warm interior room light visible behind glazing.

  OpeningSpec* = object
    kind*: OpeningKind
    width*: float32
    sill*: float32
    height*: float32
    archRise*: float32
    archKind*: ArchKind
    shutters*: bool
    balcony*: bool
    pediment*: bool
    steps*: int

  StorySpec* = object
    name*: string
    height*: float32
    bays*: int
    quoinWidth*: float32
    pilasters*: bool
    hasCenter*: bool
    centerOpening*: OpeningSpec
    flankOpening*: OpeningSpec

  FacadeBandKind* = enum
    fbPlinth
    fbStory
    fbBeltCourse
    fbEntablature
    fbRoof

  FacadeBand* = object
    case kind*: FacadeBandKind
    of fbPlinth:
      plinthHeight*: float32
      rusticated*: bool
    of fbStory:
      story*: StorySpec
    of fbBeltCourse:
      beltHeight*: float32
    of fbEntablature:
      entablatureHeight*: float32
      dentils*: bool
      corbels*: bool
    of fbRoof:
      roofKind*: RoofKind
      roofHeight*: float32
      dormers*: int
      cresting*: bool

  FacadeSpec* = object
    width*: float32
    depth*: float32
    wallDepth*: float32
    bands*: seq[FacadeBand]

# ---------------------------------------------------------------------------
# Unit Helpers
# ---------------------------------------------------------------------------
func mm*(x: float): float32 {.inline.} = float32(x * 0.001)
func cm*(x: float): float32 {.inline.} = float32(x * 0.01)
func m*(x: float): float32 {.inline.} = float32(x)

# ---------------------------------------------------------------------------
# Conversion & Core Geometry Wrappers (Cartograph Widget -> Sculpt Mesh)
# ---------------------------------------------------------------------------
proc toSculptMesh*(raw: mp.RawMesh): Mesh =
  ## Converts a pure `moulding_profile_lib.RawMesh` into a validated Sculpt `Mesh`.
  result = Mesh(
    vertices: newSeq[Point[Local]](raw.vertices.len),
    normals: newSeq[Normal[Local]](raw.normals.len),
    uv: raw.uv,
    triangles: raw.triangles
  )
  for i, v in raw.vertices:
    result.vertices[i] = localPoint(v[0], v[1], v[2])
  for i, n in raw.normals:
    result.normals[i] = Normal[Local](unit(vec3(n[0], n[1], n[2])))
  result.validate()

func buildProfile*(spec: mp.MouldingSpec): MouldingProfile =
  MouldingProfile(spec: spec, samples: mp.sampleProfile(spec))

proc sweepMouldingMesh*(profile: MouldingProfile, path: openArray[Vec3],
                        upDir = vec3(0, 1, 0), closed = false): Mesh =
  var rawPath = newSeq[mp.Vec3f](path.len)
  for i, p in path:
    rawPath[i] = [p[0], p[1], p[2]]
  toSculptMesh(mp.sweepMoulding(profile.samples, rawPath, [upDir[0], upDir[1], upDir[2]], closed))

func sampleArchCurve*(span, rise: float32, kind = akSemicircular,
                      segments = 24): tuple[pts, nrms: seq[mp.Vec2f]] =
  ## Samples an arch curve from left spring `(-span/2, 0)` to right spring `(+span/2, 0)`
  ## along with exact outward radial unit normals in XY.
  let half = span * 0.5'f32
  let segs = max(6, segments)
  case kind
  of akSemicircular:
    let ry = if rise > 1e-4'f32: rise else: half
    for i in 0..segs:
      let a = float32(PI) * (1.0'f32 - float32(i) / float32(segs))
      let ca = cos(a)
      let sa = sin(a)
      result.pts.add [half * ca, ry * sa]
      let nx = ry * ca
      let ny = half * sa
      let l = hypot(nx, ny)
      result.nrms.add [nx / l, ny / l]
  of akSegmental:
    let h = clamp(rise, 0.06'f32, half * 0.98'f32)
    let r = (h * h + half * half) / (2.0'f32 * h)
    let cy = h - r
    let aMax = arcsin(clamp(half / r, -1.0'f32, 1.0'f32))
    for i in 0..segs:
      let t = float32(i) / float32(segs)
      let a = (float32(PI) * 0.5'f32 + aMax) - t * (2.0'f32 * aMax)
      let ca = cos(a)
      let sa = sin(a)
      result.pts.add [r * ca, cy + r * sa]
      result.nrms.add [ca, sa]
  of akPointedGothic:
    # Two-centered equilateral/lancet Gothic pointed arch
    let h = max(rise, half * 0.95'f32)
    let r = (h * h + half * half) / (2.0'f32 * half)
    let cLeftX = -half + r   # center for left arc (x <= 0)
    let cRightX = half - r   # center for right arc (x >= 0)
    let apexA = arcsin(clamp(h / r, -1.0'f32, 1.0'f32))
    let halfSegs = max(4, segs div 2)
    for i in 0..halfSegs:
      let t = float32(i) / float32(halfSegs)
      let a = float32(PI) - t * apexA
      let ca = cos(a)
      let sa = sin(a)
      result.pts.add [cLeftX + r * ca, r * sa]
      result.nrms.add [ca, sa]
    for i in 1..halfSegs:
      let t = float32(i) / float32(halfSegs)
      let a = apexA * (1.0'f32 - t)
      let ca = cos(a)
      let sa = sin(a)
      result.pts.add [cRightX + r * ca, r * sa]
      result.nrms.add [ca, sa]

proc sweepArchMesh*(profile: MouldingProfile, span, rise: float32,
                    kind = akSemicircular, segments = 24): Mesh =
  let curve = sampleArchCurve(span, rise, kind, segments)
  toSculptMesh(mp.sweepPlanarArch(profile.samples, curve.pts, curve.nrms))

proc extrudeConcaveMesh*(outline: openArray[array[2, float32]], depth: float32,
                         zOffset = 0.0'f32): Mesh =
  var raw = newSeq[mp.Vec2f](outline.len)
  for i, p in outline: raw[i] = [p[0], p[1]]
  toSculptMesh(mp.extrudePolygon(raw, depth, zOffset))

proc flutedColumnMesh*(height, baseRadius, topRadius: float32,
                       flutes = 16, fluteDepth = 0.011'f32,
                       entasis = 0.038'f32, sides = 48): Mesh =
  ## Classical fluted column or engaged half-column shaft with entasis taper & end apophyges.
  var spec = mp.initMouldingSpec(startOutward = baseRadius, startHeight = 0.0'f32)
  let steps = 16
  for i in 0..<steps:
    let t0 = float32(i) / float32(steps)
    let t1 = float32(i + 1) / float32(steps)
    let r0 = baseRadius + (topRadius - baseRadius) * t0
    let r1 = baseRadius + (topRadius - baseRadius) * t1
    spec.addSegment(mp.chamferSeg(r1 - r0, height / float32(steps)))
  # Build smooth vertical profile for the shaft without internal hardBreaks
  var samples: seq[mp.ProfileSample]
  var arcLen = 0.0'f32
  for i in 0..steps:
    let t = float32(i) / float32(steps)
    let r = baseRadius + (topRadius - baseRadius) * t
    let y = height * t
    if i > 0:
      arcLen += hypot(r - samples[^1].outward, y - samples[^1].height)
    let dr = topRadius - baseRadius
    let l = hypot(height, dr)
    samples.add mp.ProfileSample(
      outward: r, height: y,
      nOut: height / l, nHeight: -dr / l,
      vCoord: arcLen, hardBreak: (i == steps)
    )
  toSculptMesh(mp.revolveFluted(
    samples, sides = sides, flutes = flutes, fluteDepth = fluteDepth,
    fluteStartY = height * 0.05'f32, fluteEndY = height * 0.95'f32,
    entasisAmp = entasis
  ))

proc turnedBalusterMesh*(profile: MouldingProfile, sides = 24): Mesh =
  toSculptMesh(mp.revolveFluted(profile.samples, sides = sides))

# ---------------------------------------------------------------------------
# Compile-Time `moulding` DSL Macro
# ---------------------------------------------------------------------------
proc parseMacroName(head: NimNode): tuple[isPub: bool, name: NimNode] {.compileTime.} =
  if head.kind == nnkIdent:
    return (false, head)
  if head.kind == nnkCommand and head.len == 2 and head[0].kind == nnkIdent and head[0].strVal == "pub":
    return (true, head[1])
  if head.kind == nnkPostfix and head.len == 2 and head[0].strVal == "*":
    return (true, head[1])
  error("Expected `moulding <name>:` or `moulding pub <name>:`", head)

proc tryConstFloat(n: NimNode): tuple[ok: bool, val: float64] {.compileTime.} =
  case n.kind
  of nnkFloatLit..nnkFloat64Lit: (true, n.floatVal)
  of nnkIntLit..nnkUInt64Lit: (true, float64(n.intVal))
  of nnkPrefix:
    if n.len == 2 and n[0].kind == nnkIdent:
      let inner = tryConstFloat(n[1])
      if inner.ok:
        if n[0].strVal == "-": return (true, -inner.val)
        if n[0].strVal == "+": return (true, inner.val)
    (false, 0.0)
  of nnkDotExpr:
    # Support 18.mm, 4.cm, 1.2.m at compile time!
    if n.len == 2 and n[1].kind == nnkIdent:
      let inner = tryConstFloat(n[0])
      if inner.ok:
        case n[1].strVal
        of "mm": return (true, inner.val * 0.001)
        of "cm": return (true, inner.val * 0.01)
        of "m": return (true, inner.val)
        else: discard
    (false, 0.0)
  else: (false, 0.0)

proc requirePositiveConst(label: string, n: NimNode) {.compileTime.} =
  let c = tryConstFloat(n)
  if c.ok and c.val <= 0.0:
    error("Compile-time moulding error: `" & label & "` must be positive (got " & $c.val & ")", n)

macro moulding*(head: untyped, body: untyped): untyped =
  ## Compile-time checked classical moulding profile DSL.
  ## Generates a zero-overhead `func <name>(): MouldingProfile` with validated geometry.
  ##
  ## Supported commands:
  ##   start outward = ..., height = ...
  ##   fillet <height>
  ##   step <projection>
  ##   chamfer <height>, projection = <dx>
  ##   ovolo <height>, projection = <dx>, steps = 8
  ##   cavetto <height>, projection = <dx>, steps = 8
  ##   cymaRecta <height>, projection = <dx>, steps = 12, amp = 0.145
  ##   cymaReversa <height>, projection = <dx>, steps = 12, amp = 0.145
  ##   torus <radius>, height = ..., steps = 8
  ##   scotia <depth>, height = ..., steps = 8
  ##   astragal <radius>, steps = 8
  let (isPub, nameNode) = parseMacroName(head)
  if body.kind != nnkStmtList or body.len == 0:
    error("moulding body must contain at least one profile segment", body)

  var startOutNode = newLit(0.0'f32)
  var startHNode = newLit(0.0'f32)
  var segAdds = newStmtList()
  var segCount = 0
  let specIdent = genSym(nskVar, "spec")

  for st in body:
    if st.kind == nnkCommentStmt: continue
    if st.kind notin {nnkCall, nnkCommand} or st.len < 2 or st[0].kind != nnkIdent:
      error("Expected moulding segment command (fillet, step, chamfer, ovolo, cavetto, cymaRecta, cymaReversa, torus, scotia, astragal)", st)
    let cmd = st[0].strVal
    var posArgs: seq[NimNode]
    var kwArgs = newSeq[tuple[k: string, v: NimNode]]()
    for i in 1..<st.len:
      let a = st[i]
      if a.kind == nnkExprEqExpr and a[0].kind == nnkIdent:
        kwArgs.add (a[0].strVal, a[1])
      else:
        posArgs.add a

    proc findKw(key: string): NimNode =
      for kv in kwArgs:
        if kv.k == key: return kv.v
      nil

    proc checkAllowedKws(allowed: openArray[string], site: NimNode) =
      for kv in kwArgs:
        if kv.k notin allowed:
          error("Unknown parameter `" & kv.k & "` for moulding segment `" & cmd & "`", site)

    case cmd
    of "start":
      checkAllowedKws(["outward", "height"], st)
      let o = findKw("outward")
      let h = findKw("height")
      if o != nil: startOutNode = quote do: float32(`o`)
      if h != nil: startHNode = quote do: float32(`h`)
    of "fillet":
      checkAllowedKws([], st)
      if posArgs.len != 1: error("fillet expects 1 height argument", st)
      requirePositiveConst("fillet height", posArgs[0])
      let h = posArgs[0]
      segAdds.add quote do:
        `specIdent`.addSegment(mp.filletSeg(float32(`h`)))
      inc segCount
    of "step":
      checkAllowedKws([], st)
      if posArgs.len != 1: error("step expects 1 projection argument", st)
      let p = posArgs[0]
      segAdds.add quote do:
        `specIdent`.addSegment(mp.stepSeg(float32(`p`)))
      inc segCount
    of "chamfer":
      checkAllowedKws(["projection"], st)
      if posArgs.len != 1: error("chamfer expects height and projection = ...", st)
      requirePositiveConst("chamfer height", posArgs[0])
      let h = posArgs[0]
      let p = findKw("projection")
      let projNode = if p != nil: p else: h
      segAdds.add quote do:
        `specIdent`.addSegment(mp.chamferSeg(float32(`projNode`), float32(`h`)))
      inc segCount
    of "ovolo", "cavetto":
      checkAllowedKws(["projection", "steps"], st)
      if posArgs.len != 1: error(cmd & " expects height and optional projection = ..., steps = ...", st)
      requirePositiveConst(cmd & " height", posArgs[0])
      let h = posArgs[0]
      let p = findKw("projection")
      let projNode = if p != nil: p else: h
      let stNode = if findKw("steps") != nil: findKw("steps") else: newLit(8)
      if cmd == "ovolo":
        segAdds.add quote do:
          `specIdent`.addSegment(mp.ovoloSeg(float32(`projNode`), float32(`h`), int(`stNode`)))
      else:
        segAdds.add quote do:
          `specIdent`.addSegment(mp.cavettoSeg(float32(`projNode`), float32(`h`), int(`stNode`)))
      inc segCount
    of "cymaRecta", "cymaReversa":
      checkAllowedKws(["projection", "steps", "amp"], st)
      if posArgs.len != 1: error(cmd & " expects height and optional projection = ..., steps = ..., amp = ...", st)
      requirePositiveConst(cmd & " height", posArgs[0])
      let h = posArgs[0]
      let p = findKw("projection")
      let projNode = if p != nil: p else: h
      let stNode = if findKw("steps") != nil: findKw("steps") else: newLit(12)
      let ampNode = if findKw("amp") != nil: findKw("amp") else: newLit(0.145'f32)
      if cmd == "cymaRecta":
        segAdds.add quote do:
          `specIdent`.addSegment(mp.cymaRectaSeg(float32(`projNode`), float32(`h`), int(`stNode`), float32(`ampNode`)))
      else:
        segAdds.add quote do:
          `specIdent`.addSegment(mp.cymaReversaSeg(float32(`projNode`), float32(`h`), int(`stNode`), float32(`ampNode`)))
      inc segCount
    of "torus", "scotia":
      checkAllowedKws(["height", "steps"], st)
      if posArgs.len != 1: error(cmd & " expects radius/depth and optional height = ..., steps = ...", st)
      requirePositiveConst(cmd & " radius", posArgs[0])
      let r = posArgs[0]
      let hNode = if findKw("height") != nil: findKw("height") else: newLit(0.0'f32)
      let stNode = if findKw("steps") != nil: findKw("steps") else: newLit(8)
      if cmd == "torus":
        segAdds.add quote do:
          `specIdent`.addSegment(mp.torusSeg(float32(`r`), float32(`hNode`), int(`stNode`)))
      else:
        segAdds.add quote do:
          `specIdent`.addSegment(mp.scotiaSeg(float32(`r`), float32(`hNode`), int(`stNode`)))
      inc segCount
    of "astragal":
      checkAllowedKws(["steps"], st)
      if posArgs.len != 1: error("astragal expects 1 radius argument", st)
      requirePositiveConst("astragal radius", posArgs[0])
      let r = posArgs[0]
      let stNode = if findKw("steps") != nil: findKw("steps") else: newLit(8)
      segAdds.add quote do:
        `specIdent`.addSegment(mp.astragalSeg(float32(`r`), int(`stNode`)))
      inc segCount
    else:
      error("Unknown moulding segment `" & cmd & "`", st)

  if segCount == 0:
    error("moulding `" & nameNode.strVal & "` must declare at least one geometric segment", body)

  let fnName = if isPub: postfix(nameNode, "*") else: nameNode
  result = quote do:
    func `fnName`(): MouldingProfile =
      var `specIdent` = mp.initMouldingSpec(startOutward = `startOutNode`, startHeight = `startHNode`)
      `segAdds`
      buildProfile(`specIdent`)

# ---------------------------------------------------------------------------
# Built-in Classical Moulding Library (Authored in Our Own `moulding` DSL!)
# ---------------------------------------------------------------------------

moulding pub romanticCorniceProfile:
  fillet 22.mm
  cymaReversa 36.mm, projection = 34.mm
  fillet 14.mm
  step 48.mm
  ovolo 34.mm, projection = 32.mm
  fillet 18.mm
  step 110.mm           # Deep classical corona soffit casting crisp shadow!
  fillet 52.mm
  cymaRecta 88.mm, projection = 84.mm
  fillet 26.mm
  step -290.mm          # Top weather wash returning cleanly to wall/roof

moulding pub beltCourseProfile:
  fillet 16.mm
  ovolo 32.mm, projection = 32.mm
  fillet 22.mm
  step 42.mm
  fillet 44.mm
  cymaRecta 48.mm, projection = 44.mm
  fillet 18.mm
  step -118.mm

moulding pub plinthCapProfile:
  start outward = 68.mm
  fillet 34.mm
  torus 18.mm, height = 34.mm
  fillet 12.mm
  cymaReversa 46.mm, projection = -44.mm
  fillet 20.mm
  step -24.mm

moulding pub archivoltProfile:
  start outward = 18.mm
  fillet 38.mm
  step 22.mm
  fillet 44.mm
  ovolo 26.mm, projection = 26.mm
  fillet 14.mm
  cymaRecta 44.mm, projection = 42.mm
  fillet 18.mm
  step -108.mm

moulding pub windowSillProfile:
  start outward = 12.mm
  fillet 14.mm
  cymaReversa 34.mm, projection = 46.mm
  fillet 26.mm
  step 28.mm
  fillet 28.mm
  step -86.mm

moulding pub bolectionProfile:
  start outward = 6.mm
  fillet 12.mm
  ovolo 18.mm, projection = 18.mm
  fillet 8.mm
  cymaReversa 22.mm, projection = -16.mm
  fillet 10.mm

moulding pub pilasterBaseProfile:
  start outward = 165.mm
  fillet 85.mm
  step -22.mm
  torus 22.mm, height = 42.mm
  fillet 10.mm
  scotia 18.mm, height = 44.mm
  fillet 10.mm
  torus 14.mm, height = 28.mm
  cavetto 24.mm, projection = -24.mm

moulding pub pilasterCapitalProfile:
  start outward = 112.mm
  astragal 12.mm
  fillet 14.mm
  cavetto 38.mm, projection = 26.mm
  ovolo 42.mm, projection = 38.mm
  fillet 14.mm
  step 22.mm
  fillet 44.mm
  cymaRecta 26.mm, projection = 22.mm
  fillet 12.mm
  step -108.mm

moulding pub classicBalusterProfile:
  start outward = 58.mm
  fillet 68.mm
  chamfer 22.mm, projection = -16.mm
  torus 14.mm, height = 26.mm
  scotia 12.mm, height = 34.mm
  ovolo 78.mm, projection = 24.mm
  cymaReversa 140.mm, projection = -34.mm
  astragal 9.mm
  cavetto 42.mm, projection = 20.mm
  fillet 36.mm

moulding pub pedimentCrownProfile:
  fillet 14.mm
  cavetto 26.mm, projection = 24.mm
  step 36.mm
  fillet 28.mm
  cymaRecta 48.mm, projection = 44.mm
  fillet 16.mm
  step -104.mm

# ---------------------------------------------------------------------------
# Carved Sculptural Ornament: S-Scroll Corbel + Implicit SDF Rosette Keystone
# ---------------------------------------------------------------------------

proc scrollCorbelMesh*(height = 0.34'f32, depth = 0.24'f32, width = 0.13'f32): Mesh =
  ## Carved Baroque/Romantic S-scroll stone console bracket built via concave polygon extrusion.
  ## Origin: top-back-center at (0, 0, 0), hanging down to -height and projecting out to +depth.
  ## Rendered sideways then rotated so profile lies in YZ and extrudes across X in [-width/2, +width/2].
  var poly: seq[array[2, float32]]
  # 2D contour in (Z_outward, Y_height), later mapped to 3D X/Y/Z
  poly.add [0.0'f32, 0.0'f32]
  poly.add [depth, 0.0'f32]
  # Upper scroll volute lobe
  let steps = 16
  for i in 1..steps:
    let t = float32(i) / float32(steps)
    let y = -height * t
    # Classical S-scroll console: generous convex upper volute sweeping into recessed lower scroll
    let taper = 1.0'f32 - 0.62'f32 * t
    let volute = 0.18'f32 * sin(t * float32(2.0 * PI)) + 0.10'f32 * sin(t * float32(PI))
    let z = max(depth * 0.16'f32, depth * (taper + volute))
    poly.add [z, y]
  poly.add [0.0'f32, -height]

  # Extrude in XY then rotate +90 deg around Y (so X -> +Z outward, Z -> -X width)
  let raw = mp.extrudePolygon(poly, width, -width * 0.5'f32)
  var rotated = mp.RawMesh(
    vertices: newSeq[mp.Vec3f](raw.vertices.len),
    normals: newSeq[mp.Vec3f](raw.normals.len),
    uv: raw.uv,
    triangles: raw.triangles
  )
  # Map (px=zOut, py=y, pz=xWidth) -> (-pz, py, px) [det = +1 proper rotation around Y by -90 deg!]
  for i, v in raw.vertices:
    rotated.vertices[i] = [-v[2], v[1], v[0]]
  for i, n in raw.normals:
    rotated.normals[i] = [-n[2], n[1], n[0]]
  toSculptMesh(rotated)

proc carvedRosetteMesh*(radius = 0.075'f32, reliefDepth = 0.036'f32, cells = 28): Mesh =
  ## Implicit SDF-carved 8-petal Baroque stone floral rosette medallion extracted via
  ## `sculpt/implicit` surface nets — unifies parametric architecture with organic carving!
  let r = radius
  let d = reliefDepth
  func evalRosette(x, y, z, r, d: float32): float32 {.inline.} =
    let rho = hypot(x, y)
    let ang = arctan2(y, x)
    # Base oval cushion disc
    let disc = hypot(max(rho - r * 0.78'f32, 0'f32), z) - d * 0.42'f32
    # 8 sculpted radiating acanthus petals bulging forward along +Z
    let petalWave = 0.5'f32 + 0.5'f32 * cos(ang * 8.0'f32)
    let petalR = r * (0.64'f32 + 0.34'f32 * pow(petalWave, 1.35'f32))
    let petalZ = d * (0.28'f32 + 0.48'f32 * pow(petalWave, 1.1'f32)) *
                 clamp(1.0'f32 - (rho / max(r, 1e-4'f32)) * 0.45'f32, 0.2'f32, 1.0'f32)
    let petalSdf = max(rho - petalR, abs(z - petalZ * 0.45'f32) - petalZ * 0.55'f32)
    # Raised central boss button
    let boss = sqrt(x * x + y * y + (z - d * 0.55'f32) * (z - d * 0.55'f32)) - r * 0.27'f32
    # Smooth union of disc + petals + central boss
    let k = r * 0.14'f32
    let h1 = clamp(0.5'f32 + 0.5'f32 * (petalSdf - disc) / k, 0'f32, 1'f32)
    let u1 = petalSdf + (disc - petalSdf) * h1 - k * h1 * (1'f32 - h1)
    let h2 = clamp(0.5'f32 + 0.5'f32 * (boss - u1) / (k * 0.8'f32), 0'f32, 1'f32)
    let u2 = boss + (u1 - boss) * h2 - (k * 0.8'f32) * h2 * (1'f32 - h2)
    # Trim flat back at z = -d*0.18 so it seats cleanly onto keystone face
    max(u2, -z - d * 0.18'f32)

  let fieldVol: Volume = proc(inputs: seq[Vec4]): seq[Jet] =
    result = newSeq[Jet](inputs.len)
    let eps = r * 0.015'f32
    for i, p in inputs:
      let v0 = evalRosette(p[0], p[1], p[2], r, d)
      let gx = (evalRosette(p[0] + eps, p[1], p[2], r, d) - evalRosette(p[0] - eps, p[1], p[2], r, d)) / (2'f32 * eps)
      let gy = (evalRosette(p[0], p[1] + eps, p[2], r, d) - evalRosette(p[0], p[1] - eps, p[2], r, d)) / (2'f32 * eps)
      let gz = (evalRosette(p[0], p[1], p[2] + eps, r, d) - evalRosette(p[0], p[1], p[2] - eps, r, d)) / (2'f32 * eps)
      result[i] = Jet(value: v0, d: [gx, gy, gz, 0'f32])

  let pad = r * 1.32'f32
  let maxZ = max(d * 1.75'f32, d * 0.65'f32 + r * 0.42'f32)
  let minZ = -max(d * 0.773'f32, r * 0.263'f32)
  contour(fieldVol, localPoint(-pad, -pad, minZ), localPoint(pad, pad, maxZ),
          cells, seconds(0))

proc addCarvedKeystone*(art: var Sculpture, site: Mount,
                        width, height, depth: float32,
                        order: ArchitecturalOrder, palette: ArchitecturalPalette,
                        rosetteMesh: Mesh = nil) =
  ## Tapering proud trapezoidal stone keystone with stepped crown cap and optional SDF rosette.
  if order == aoModernStarter: return
  let botW = width * 0.38'f32
  let topW = width * 0.58'f32
  let bodyPoly = [
    [-botW, -height * 0.5'f32],
    [ botW, -height * 0.5'f32],
    [ topW,  height * 0.5'f32],
    [-topW,  height * 0.5'f32]
  ]
  let bodyMesh = extrudeConcaveMesh(bodyPoly, depth, 0.0'f32)
  let capMesh = blockMesh(vec3(topW * 2.28'f32, height * 0.16'f32, depth + 0.045'f32), metres(0.010'f32), 2)
  let filletMesh = blockMesh(vec3(topW * 2.08'f32, height * 0.10'f32, depth + 0.022'f32), metres(0.008'f32), 2)
  art.put(site, "keystone_body", bodyMesh, palette.trimStone)
  art.put(site, "keystone_fillet", filletMesh, palette.trimStone,
          moveBy(0'f32, height * 0.44'f32, (depth + 0.022'f32) * 0.5'f32))
  art.put(site, "keystone_cap", capMesh, palette.trimStone,
          moveBy(0'f32, height * 0.56'f32, (depth + 0.045'f32) * 0.5'f32))
  if rosetteMesh != nil and order == aoRomanticBeauxArts:
    art.put(site, "keystone_rosette", rosetteMesh, palette.trimStone,
            moveBy(0'f32, -height * 0.02'f32, depth + 0.002'f32))

# ---------------------------------------------------------------------------
# Wrought-Iron Scrollwork & Juliet Balcony
# ---------------------------------------------------------------------------
proc addWroughtIronBalcony*(art: var Sculpture, site: Mount,
                            width, projection: float32,
                            palette: ArchitecturalPalette,
                            corbelMesh: Mesh) =
  ## Ornate Romantic wrought-iron Juliet balcony: moulded stone deck slab on carved
  ## S-scroll corbels, vertical forged pickets, swept C-scroll filigree & brass finials.
  let deckH = 0.11'f32
  let railH = 0.86'f32
  let slab = blockMesh(vec3(width + 0.24'f32, deckH, projection + 0.06'f32), metres(0.014'f32), 2)
  art.put(site, "balcony_deck", slab, palette.trimStone,
          moveBy(0'f32, -deckH * 0.5'f32, projection * 0.5'f32))
  # Swept moulding cornice wrapping the balcony deck perimeter
  let deckPath = [
    vec3(-(width * 0.5'f32 + 0.12'f32), -deckH, 0.0'f32),
    vec3(-(width * 0.5'f32 + 0.12'f32), -deckH, projection + 0.02'f32),
    vec3( (width * 0.5'f32 + 0.12'f32), -deckH, projection + 0.02'f32),
    vec3( (width * 0.5'f32 + 0.12'f32), -deckH, 0.0'f32)
  ]
  let deckTrim = sweepMouldingMesh(windowSillProfile(), deckPath, closed = false)
  art.put(site, "balcony_moulding", deckTrim, palette.trimStone)

  # Twin carved S-scroll stone corbels supporting the deck
  for sIdx, sgn in [-1'f32, 1'f32]:
    art.put(site, "balcony_corbel_" & $sIdx, corbelMesh, palette.trimStone,
            moveBy(sgn * (width * 0.44'f32), -deckH + 0.01'f32, 0.0'f32))

  let barR = 0.011'f32
  let frontZ = projection - 0.04'f32
  let halfW = width * 0.5'f32 + 0.04'f32

  # Top handrail, upper frieze bar, and bottom rail wrapping 3 sides
  for rIdx, ry in [0.09'f32, railH - 0.14'f32, railH]:
    let rad = if rIdx == 2: 0.019'f32 else: 0.012'f32
    let frontBar = blockMesh(vec3(halfW * 2.0'f32 + rad * 2.0'f32, rad * 1.4'f32, rad * 2.0'f32), metres(0.004'f32), 2)
    let sideBar = blockMesh(vec3(rad * 1.8'f32, rad * 1.4'f32, frontZ + 0.04'f32), metres(0.004'f32), 2)
    art.put(site, "rail_front_" & $rIdx, frontBar, palette.iron, moveBy(0'f32, ry, frontZ))
    art.put(site, "rail_sideL_" & $rIdx, sideBar, palette.iron, moveBy(-halfW, ry, frontZ * 0.5'f32))
    art.put(site, "rail_sideR_" & $rIdx, sideBar, palette.iron, moveBy( halfW, ry, frontZ * 0.5'f32))

  # Vertical forged iron pickets + brass finial balls along front & sides
  let picketMesh = blockMesh(vec3(barR * 1.5'f32, railH, barR * 1.5'f32), metres(0.003'f32), 1)
  let finialMesh = ball(0.024'f32, 14, 10)
  let nPickets = max(7, int(round(width / 0.13'f32)))
  for i in 0..nPickets:
    let t = float32(i) / float32(nPickets)
    let x = -halfW + t * (halfW * 2.0'f32)
    art.put(site, "picket_" & $i, picketMesh, palette.iron, moveBy(x, railH * 0.5'f32, frontZ))
    if i == 0 or i == nPickets or i == nPickets div 2:
      art.put(site, "finial_" & $i, finialMesh, palette.brass, moveBy(x, railH + 0.032'f32, frontZ))

  # Side pickets
  for sIdx, sgn in [-1'f32, 1'f32]:
    for j in 1..2:
      let z = frontZ * float32(j) / 3.0'f32
      art.put(site, "sidePicket_" & $sIdx & "_" & $j, picketMesh, palette.iron,
              moveBy(sgn * halfW, railH * 0.5'f32, z))

  # Swept C-scroll & S-scroll wrought-iron filigree medallions across the front railing!
  let scrollCount = max(3, int(round(width / 0.28'f32)))
  let cellW = (halfW * 2.0'f32 - 0.08'f32) / float32(scrollCount)
  let scrollH = (railH - 0.28'f32) * 0.46'f32
  let scrollR = cellW * 0.36'f32
  let sScrollMesh = sweep(proc(t: float32): Point[Local] =
    # Continuous classical S-scroll volute curving gracefully between upper & lower spirals
    let u = (t - 0.5'f32) * 2.0'f32
    let x = scrollR * sin(u * float32(PI) * 1.15'f32) * (1.0'f32 - 0.18'f32 * u * u)
    let y = scrollH * u + 0.045'f32 * sin(u * float32(2.0 * PI))
    localPoint(x, y, 0.0'f32),
    proc(t: float32): float32 = 0.0085'f32, 24, 6)
  let ringMesh = torus(min(cellW * 0.24'f32, 0.055'f32), 0.0075'f32, 18, 6)

  for i in 0..<scrollCount:
    let cx = -halfW + 0.04'f32 + (float32(i) + 0.5'f32) * cellW
    art.put(site, "scrollA_" & $i, sScrollMesh, palette.iron,
            moveBy(cx, 0.09'f32 + scrollH + 0.02'f32, frontZ))
    art.put(site, "scrollB_" & $i, sScrollMesh, palette.iron,
            moveBy(cx, 0.09'f32 + scrollH + 0.02'f32, frontZ) * yaw(radians(float32(PI))))
    # Upper frieze circlets between upper bar and handrail
    art.put(site, "friezeRing_" & $i, ringMesh, palette.iron,
            moveBy(cx, railH - 0.07'f32, frontZ) * pitch(radians(float32(PI) * 0.5'f32)))

# ---------------------------------------------------------------------------
# Architectural Openings: Arched Windows, Voussoirs, Pediments & Portals
# ---------------------------------------------------------------------------
proc addConcaveArchSpandrel*(art: var Sculpture, site: Mount,
                             bayWidth, openingWidth, archRise, topMargin, wallDepth: float32,
                             archKind: ArchKind, finish: Finish) =
  ## Builds a real concave masonry wall spandrel around an arched opening (zero overlapping boxes).
  ## Origin: arch springline center at (0, 0, 0), wall extends backward into -Z to -wallDepth.
  let halfBay = bayWidth * 0.5'f32
  let topY = archRise + topMargin
  let curve = sampleArchCurve(openingWidth, archRise, archKind, 20)
  var outline: seq[array[2, float32]]
  outline.add [-halfBay, 0.0'f32]
  for pt in curve.pts:
    outline.add [pt[0], pt[1]]
  outline.add [halfBay, 0.0'f32]
  outline.add [halfBay, topY]
  outline.add [-halfBay, topY]
  let spandrelMesh = extrudeConcaveMesh(outline, wallDepth, -wallDepth)
  art.put(site, "arch_spandrel", spandrelMesh, finish)

proc addRadiatingVoussoirs*(art: var Sculpture, site: Mount,
                            openingWidth, archRise, ringWidth, projection: float32,
                            archKind: ArchKind, count: int,
                            order: ArchitecturalOrder, palette: ArchitecturalPalette) =
  ## Radiating bevelled stone arch voussoirs fanning cleanly around the arch intrados.
  if order == aoModernStarter: return
  let n = max(7, if count mod 2 == 0: count + 1 else: count) # odd so center belongs to keystone
  let centerIdx = n div 2
  let curve = sampleArchCurve(openingWidth, archRise, archKind, n * 2)
  for i in 0..<n:
    if i == centerIdx: continue # keystone sits proud in the center slot
    let k0 = i * 2
    let k1 = k0 + 2
    let p0 = curve.pts[k0]
    let p1 = curve.pts[k1]
    let n0 = curve.nrms[k0]
    let n1 = curve.nrms[k1]
    # Slight mortar inset between voussoirs so crisp dark shadow lines read between every stone!
    let t0 = [p1[0] - p0[0], p1[1] - p0[1]]
    let l0 = max(hypot(t0[0], t0[1]), 1e-4'f32)
    let gap = 0.008'f32 / l0
    let aIn = [p0[0] + t0[0] * gap, p0[1] + t0[1] * gap]
    let bIn = [p1[0] - t0[0] * gap, p1[1] - t0[1] * gap]
    let alt = if (i mod 2 == 0): 1.0'f32 else: 1.14'f32 # Romantic alternating long-short extrados!
    let rW = ringWidth * alt
    let aOut = [aIn[0] + n0[0] * rW, aIn[1] + n0[1] * rW]
    let bOut = [bIn[0] + n1[0] * rW, bIn[1] + n1[1] * rW]
    let vMesh = extrudeConcaveMesh([aIn, bIn, bOut, aOut], projection + 0.02'f32, -0.02'f32)
    art.put(site, "voussoir_" & $i, vMesh, palette.trimStone)

proc addFlutedPilaster*(art: var Sculpture, site: Mount, height: float32,
                        radius = 0.115'f32, order: ArchitecturalOrder,
                        palette: ArchitecturalPalette) =
  ## Engaged classical fluted pilaster: square plinth, Attic moulded base, concave fluted
  ## shaft with entasis, necking astragal, and moulded echinus/abacus capital.
  if order == aoModernStarter: return
  let plinthH = 0.13'f32
  let baseProfH = 0.25'f32
  let baseTop = plinthH + baseProfH
  let capH = 0.26'f32
  let abacusH = 0.068'f32
  let shaftH = max(0.35'f32, height - baseTop - capH - abacusH)
  let baseMesh = turnedBalusterMesh(pilasterBaseProfile(), sides = 32)
  let shaftMesh = flutedColumnMesh(shaftH, radius * 1.02'f32, radius * 0.90'f32,
                                   flutes = 16, fluteDepth = 0.011'f32, entasis = 0.036'f32, sides = 48)
  let capMesh = turnedBalusterMesh(pilasterCapitalProfile(), sides = 32)
  let plinthBlock = blockMesh(vec3(radius * 3.1'f32, plinthH, radius * 2.2'f32), metres(0.008'f32), 2)
  let abacusBlock = blockMesh(vec3(radius * 3.2'f32, abacusH, radius * 2.2'f32), metres(0.008'f32), 2)

  art.put(site, "pilaster_plinth", plinthBlock, palette.trimStone, moveBy(0'f32, plinthH * 0.5'f32, radius * 0.28'f32))
  art.put(site, "pilaster_base", baseMesh, palette.trimStone,
          moveBy(0'f32, plinthH, 0.03'f32) * stretch(radius / 0.12'f32, 1.0'f32, radius / 0.12'f32))
  art.put(site, "pilaster_shaft", shaftMesh, palette.trimStone, moveBy(0'f32, baseTop - 0.01'f32, 0.03'f32))
  art.put(site, "pilaster_cap", capMesh, palette.trimStone,
          moveBy(0'f32, baseTop + shaftH - 0.01'f32, 0.03'f32) * stretch(radius / 0.112'f32, 1.0'f32, radius / 0.112'f32))
  art.put(site, "pilaster_abacus", abacusBlock, palette.trimStone,
          moveBy(0'f32, height - abacusH * 0.5'f32, radius * 0.34'f32))

proc addArchedWindowBay*(art: var Sculpture, site: Mount,
                         bayWidth, storyHeight, wallDepth: float32,
                         spec: OpeningSpec, order: ArchitecturalOrder,
                         palette: ArchitecturalPalette,
                         corbelMesh, rosetteMesh: Mesh) =
  ## Complete wall bay with real recessed opening, masonry jambs, concave arch spandrel,
  ## radiating voussoirs, swept archivolt, carved keystone, mullioned sash + fanlight,
  ## sill corbels, optional shutters, pediment, and wrought-iron Juliet balcony.
  let w = spec.width
  let sillY = spec.sill
  let archKind = if order == aoVictorianGothic: akPointedGothic else: spec.archKind
  let effArchRise = if order == aoModernStarter: 0.0'f32 else: spec.archRise
  let rectH = max(0.6'f32, spec.height - effArchRise)
  let springY = sillY + rectH
  let topMargin = max(0.18'f32, storyHeight - (springY + effArchRise))
  let jambW = max(0.08'f32, (bayWidth - w) * 0.5'f32)

  # 1. Masonry enclosure around the true void
  let apron = blockMesh(vec3(bayWidth, sillY, wallDepth), metres(0.005'f32), 1)
  art.put(site, "wall_apron", apron, palette.stone,
          moveBy(0'f32, sillY * 0.5'f32, -wallDepth * 0.5'f32))

  let jambH = rectH
  let jamb = blockMesh(vec3(jambW, jambH, wallDepth), metres(0.005'f32), 1)
  for sIdx, sgn in [-1'f32, 1'f32]:
    art.put(site, "wall_jamb_" & $sIdx, jamb, palette.stone,
            moveBy(sgn * (w * 0.5'f32 + jambW * 0.5'f32), sillY + jambH * 0.5'f32, -wallDepth * 0.5'f32))

  if order == aoModernStarter:
    # Bland modern flat rectangular lintel header + flush vinyl frame
    let headerH = storyHeight - springY
    let header = blockMesh(vec3(bayWidth, headerH, wallDepth), metres(0.003'f32), 1)
    art.put(site, "wall_header", header, palette.stone,
            moveBy(0'f32, springY + headerH * 0.5'f32, -wallDepth * 0.5'f32))
    let frameThick = 0.055'f32
    let frameZ = -0.07'f32
    let vBar = blockMesh(vec3(frameThick, rectH, 0.06'f32), metres(0.003'f32), 1)
    let hBar = blockMesh(vec3(w, frameThick, 0.06'f32), metres(0.003'f32), 1)
    art.put(site, "sash_L", vBar, palette.wood, moveBy(-w * 0.5'f32 + frameThick * 0.5'f32, sillY + rectH * 0.5'f32, frameZ))
    art.put(site, "sash_R", vBar, palette.wood, moveBy( w * 0.5'f32 - frameThick * 0.5'f32, sillY + rectH * 0.5'f32, frameZ))
    art.put(site, "sash_T", hBar, palette.wood, moveBy(0'f32, springY - frameThick * 0.5'f32, frameZ))
    art.put(site, "sash_B", hBar, palette.wood, moveBy(0'f32, sillY + frameThick * 0.5'f32, frameZ))
    art.put(site, "sash_mid", hBar, palette.wood, moveBy(0'f32, sillY + rectH * 0.5'f32, frameZ))
    let pane = blockMesh(vec3(w - 0.06'f32, rectH - 0.06'f32, 0.012'f32))
    art.put(site, "glass", pane, palette.glass, moveBy(0'f32, sillY + rectH * 0.5'f32, frameZ - 0.02'f32))
    let backRoom = blockMesh(vec3(w + 0.04'f32, rectH + 0.04'f32, 0.02'f32))
    art.put(site, "interior", backRoom, palette.interiorGlow, moveBy(0'f32, sillY + rectH * 0.5'f32, -wallDepth + 0.04'f32))
    return

  # 2. Concave arch spandrel masonry above springline
  let archMount = site.child("arch", moveBy(0'f32, springY, 0'f32))
  art.addConcaveArchSpandrel(archMount, bayWidth, w, effArchRise, topMargin, wallDepth, archKind, palette.stone)

  # 3. Radiating bevelled stone voussoirs + swept archivolt hood + impost blocks + carved SDF rosette keystone
  art.addRadiatingVoussoirs(archMount, w, effArchRise, 0.145'f32, 0.055'f32, archKind, 9, order, palette)
  let archHood = sweepArchMesh(archivoltProfile(), w + 0.29'f32, effArchRise + 0.145'f32, archKind, 28)
  art.put(archMount, "archivolt", archHood, palette.trimStone, moveBy(0'f32, 0'f32, 0.008'f32))
  let impostCap = blockMesh(vec3(0.32'f32, 0.068'f32, 0.15'f32), metres(0.009'f32), 2)
  let impostNeck = blockMesh(vec3(0.28'f32, 0.048'f32, 0.11'f32), metres(0.007'f32), 2)
  for sIdx, sgn in [-1'f32, 1'f32]:
    let ix = sgn * (w * 0.5'f32 + 0.15'f32)
    art.put(archMount, "impost_cap_" & $sIdx, impostCap, palette.trimStone, moveBy(ix, -0.028'f32, 0.055'f32))
    art.put(archMount, "impost_neck_" & $sIdx, impostNeck, palette.trimStone, moveBy(ix, -0.082'f32, 0.042'f32))
  art.addCarvedKeystone(archMount.child("key", moveBy(0'f32, effArchRise + 0.12'f32, 0'f32)),
                        0.23'f32, 0.36'f32, 0.145'f32, order, palette, rosetteMesh)

  # 4. Moulded stone jamb casings framing the vertical reveal
  let casingPathL = [vec3(-w * 0.5'f32, sillY, 0'f32), vec3(-w * 0.5'f32, springY, 0'f32)]
  let casingL = sweepMouldingMesh(bolectionProfile(), casingPathL, upDir = vec3(-1, 0, 0))
  let casingPathR = [vec3(w * 0.5'f32, springY, 0'f32), vec3(w * 0.5'f32, sillY, 0'f32)]
  let casingR = sweepMouldingMesh(bolectionProfile(), casingPathR, upDir = vec3(1, 0, 0))
  art.put(site, "jamb_mould_L", casingL, palette.trimStone)
  art.put(site, "jamb_mould_R", casingR, palette.trimStone)

  # 5. Deeply recessed mullioned timber casement window + radial sunburst fanlight!
  let sashZ = -wallDepth * 0.52'f32
  let frameW = 0.062'f32
  let vJamb = blockMesh(vec3(frameW, rectH, 0.08'f32), metres(0.005'f32), 2)
  let hRail = blockMesh(vec3(w, frameW, 0.08'f32), metres(0.005'f32), 2)
  art.put(site, "sash_L", vJamb, palette.wood, moveBy(-w * 0.5'f32 + frameW * 0.5'f32, sillY + rectH * 0.5'f32, sashZ))
  art.put(site, "sash_R", vJamb, palette.wood, moveBy( w * 0.5'f32 - frameW * 0.5'f32, sillY + rectH * 0.5'f32, sashZ))
  art.put(site, "sash_bot", hRail, palette.wood, moveBy(0'f32, sillY + frameW * 0.5'f32, sashZ))
  art.put(site, "sash_transom", blockMesh(vec3(w, 0.075'f32, 0.09'f32), metres(0.006'f32), 2),
          palette.wood, moveBy(0'f32, springY, sashZ + 0.01'f32))
  # Center vertical mullion + 2 horizontal glazing muntins (6-pane casement!)
  art.put(site, "mullion_center", blockMesh(vec3(0.044'f32, rectH, 0.065'f32), metres(0.005'f32), 2),
          palette.wood, moveBy(0'f32, sillY + rectH * 0.5'f32, sashZ))
  for mIdx in 1..2:
    let my = sillY + rectH * float32(mIdx) / 3.0'f32
    art.put(site, "muntin_" & $mIdx, blockMesh(vec3(w - 0.06'f32, 0.024'f32, 0.04'f32), metres(0.003'f32), 1),
            palette.wood, moveBy(0'f32, my, sashZ))

  # Radial sunburst fanlight bars inside the arched head!
  let spokeCount = 5
  let spokeLen = min(w * 0.48'f32, effArchRise * 0.96'f32)
  let spokeMesh = blockMesh(vec3(0.022'f32, spokeLen, 0.038'f32), metres(0.003'f32), 1)
  for s in 1..spokeCount:
    let a = float32(PI) * float32(s) / float32(spokeCount + 1)
    let dirX = cos(a)
    let dirY = sin(a)
    let rotZ = a - float32(PI) * 0.5'f32
    art.put(archMount, "fanlight_spoke_" & $s, spokeMesh, palette.wood,
            moveBy(dirX * spokeLen * 0.5'f32, dirY * spokeLen * 0.5'f32, sashZ) * roll(radians(rotZ)))
  # Inner semicircular fanlight hub ring
  let hubCurve = sampleArchCurve(w * 0.42'f32, effArchRise * 0.42'f32, archKind, 14)
  var hubProfile = mp.initMouldingSpec(startOutward = -0.018'f32)
  hubProfile.addSegment(mp.filletSeg(0.026'f32))
  hubProfile.addSegment(mp.stepSeg(0.036'f32))
  hubProfile.addSegment(mp.filletSeg(0.004'f32))
  art.put(archMount, "fanlight_hub",
          toSculptMesh(mp.sweepPlanarArch(mp.sampleProfile(hubProfile), hubCurve.pts, hubCurve.nrms)),
          palette.wood, moveBy(0'f32, 0'f32, sashZ))

  # Glazing & warm illuminated interior backing
  let totalH = rectH + effArchRise
  let glassPane = blockMesh(vec3(w + 0.04'f32, totalH + 0.04'f32, 0.014'f32))
  art.put(site, "glass", glassPane, palette.glass, moveBy(0'f32, sillY + totalH * 0.5'f32, sashZ - 0.03'f32))
  let backing = blockMesh(vec3(w + 0.08'f32, totalH + 0.08'f32, 0.02'f32))
  art.put(site, "interior_glow", backing, palette.interiorGlow,
          moveBy(0'f32, sillY + totalH * 0.5'f32, -wallDepth - 0.06'f32))

  # 6. Projecting moulded stone sill on carved S-scroll corbels (or full wrought-iron balcony!)
  if spec.balcony:
    art.addWroughtIronBalcony(site.child("balcony", moveBy(0'f32, sillY, 0'f32)),
                              w + 0.24'f32, 0.42'f32, palette, corbelMesh)
  else:
    let sillPath = [
      vec3(-(w * 0.5'f32 + 0.14'f32), sillY - 0.095'f32, 0'f32),
      vec3( (w * 0.5'f32 + 0.14'f32), sillY - 0.095'f32, 0'f32)
    ]
    let sillMould = sweepMouldingMesh(windowSillProfile(), sillPath)
    art.put(site, "window_sill", sillMould, palette.trimStone)
    let sillCap = blockMesh(vec3(w + 0.28'f32, 0.048'f32, 0.18'f32), metres(0.008'f32), 2)
    art.put(site, "window_sill_cap", sillCap, palette.trimStone, moveBy(0'f32, sillY - 0.01'f32, 0.05'f32))
    for cIdx, sgn in [-1'f32, 1'f32]:
      art.put(site, "sill_corbel_" & $cIdx, corbelMesh, palette.trimStone,
              moveBy(sgn * (w * 0.42'f32), sillY - 0.09'f32, 0'f32) * stretch(0.82'f32, 0.72'f32, 0.72'f32))

  # 7. Optional classical crowning pediment hood above the window arch
  if spec.pediment:
    let pedY = springY + effArchRise + 0.25'f32
    let pedHalf = w * 0.5'f32 + 0.24'f32
    let pedPeak = 0.28'f32
    let pedLeft = [
      vec3(-pedHalf, pedY, 0.04'f32),
      vec3(0.0'f32, pedY + pedPeak, 0.04'f32),
      vec3( pedHalf, pedY, 0.04'f32)
    ]
    let pedCrown = sweepMouldingMesh(pedimentCrownProfile(), pedLeft)
    art.put(site, "pediment_crown", pedCrown, palette.trimStone)
    let pedBase = sweepMouldingMesh(windowSillProfile(), [vec3(-pedHalf * 0.96'f32, pedY - 0.095'f32, 0.02'f32),
                                                          vec3( pedHalf * 0.96'f32, pedY - 0.095'f32, 0.02'f32)])
    art.put(site, "pediment_bed", pedBase, palette.trimStone)
    let tymp = extrudeConcaveMesh([[-pedHalf * 0.90'f32, 0'f32], [pedHalf * 0.90'f32, 0'f32], [0'f32, pedPeak * 0.88'f32]],
                                  0.09'f32, 0.0'f32)
    art.put(site, "pediment_tympanum", tymp, palette.stone, moveBy(0'f32, pedY, 0'f32))

  # 8. Optional louvered timber shutters hinged beside the jambs
  if spec.shutters:
    let shutW = min(w * 0.36'f32, max(0.24'f32, jambW * 0.78'f32))
    let shutH = rectH * 0.96'f32
    let stileM = blockMesh(vec3(0.055'f32, shutH, 0.036'f32), metres(0.004'f32), 1)
    let railM = blockMesh(vec3(shutW, 0.065'f32, 0.036'f32), metres(0.004'f32), 1)
    let louverM = blockMesh(vec3(shutW - 0.09'f32, 0.026'f32, 0.032'f32), metres(0.003'f32), 1)
    let nLouvers = max(8, int(shutH / 0.075'f32))
    for sIdx, sgn in [-1'f32, 1'f32]:
      let shSite = site.child("shutter_" & $sIdx,
                              moveBy(sgn * (w * 0.5'f32 + 0.08'f32 + shutW * 0.5'f32), sillY + shutH * 0.5'f32, 0.035'f32) *
                              yaw(radians(-sgn * 0.09'f32)))
      art.put(shSite, "stile_out", stileM, palette.shutterWood, moveBy( sgn * (shutW * 0.5'f32 - 0.028'f32), 0'f32, 0'f32))
      art.put(shSite, "stile_in",  stileM, palette.shutterWood, moveBy(-sgn * (shutW * 0.5'f32 - 0.028'f32), 0'f32, 0'f32))
      art.put(shSite, "rail_top",  railM, palette.shutterWood, moveBy(0'f32,  shutH * 0.5'f32 - 0.032'f32, 0'f32))
      art.put(shSite, "rail_mid",  railM, palette.shutterWood, moveBy(0'f32,  0.0'f32, 0'f32))
      art.put(shSite, "rail_bot",  railM, palette.shutterWood, moveBy(0'f32, -shutH * 0.5'f32 + 0.032'f32, 0'f32))
      for lv in 0..<nLouvers:
        let ly = -shutH * 0.44'f32 + float32(lv) / float32(nLouvers - 1) * (shutH * 0.88'f32)
        if abs(ly) < 0.045'f32: continue
        art.put(shSite, "louver_" & $lv, louverM, palette.shutterWood,
                moveBy(0'f32, ly, 0'f32) * pitch(radians(0.45'f32)))

proc addRomanticPortalBay*(art: var Sculpture, site: Mount,
                           bayWidth, storyHeight, wallDepth: float32,
                           spec: OpeningSpec, order: ArchitecturalOrder,
                           palette: ArchitecturalPalette,
                           rosetteMesh: Mesh) =
  ## Grand arched entrance portal: recessed double mahogany bolection-panelled doors,
  ## brass ring knockers, glowing radial arched fanlight transom, voussoirs, SDF rosette
  ## keystone, flanking fluted pilasters, and moulded stone entry steps.
  let w = spec.width
  let archKind = if order == aoVictorianGothic: akPointedGothic else: spec.archKind
  let effArchRise = if order == aoModernStarter: 0.0'f32 else: spec.archRise
  let doorH = max(2.05'f32, spec.height - effArchRise)
  let topMargin = max(0.18'f32, storyHeight - (doorH + effArchRise))
  let jambW = max(0.08'f32, (bayWidth - w) * 0.5'f32)

  # Masonry flanking jambs
  let jamb = blockMesh(vec3(jambW, doorH, wallDepth), metres(0.005'f32), 1)
  for sIdx, sgn in [-1'f32, 1'f32]:
    art.put(site, "portal_jamb_" & $sIdx, jamb, palette.stone,
            moveBy(sgn * (w * 0.5'f32 + jambW * 0.5'f32), doorH * 0.5'f32, -wallDepth * 0.5'f32))

  if order == aoModernStarter:
    let headerH = storyHeight - doorH
    art.put(site, "portal_header", blockMesh(vec3(bayWidth, headerH, wallDepth)), palette.stone,
            moveBy(0'f32, doorH + headerH * 0.5'f32, -wallDepth * 0.5'f32))
    art.put(site, "flat_door", blockMesh(vec3(w - 0.08'f32, doorH - 0.04'f32, 0.05'f32), metres(0.004'f32), 1),
            palette.wood, moveBy(0'f32, doorH * 0.5'f32, -0.06'f32))
    art.put(site, "knob", ball(0.028'f32, 12, 8), palette.brass, moveBy(w * 0.32'f32, 1.0'f32, -0.01'f32))
    return

  # Concave stone arch spandrel + radiating voussoirs + swept archivolt + impost blocks + SDF rosette keystone
  let archMount = site.child("portal_arch", moveBy(0'f32, doorH, 0'f32))
  art.addConcaveArchSpandrel(archMount, bayWidth, w, effArchRise, topMargin, wallDepth, archKind, palette.stone)
  art.addRadiatingVoussoirs(archMount, w, effArchRise, 0.175'f32, 0.065'f32, archKind, 11, order, palette)
  let archHood = sweepArchMesh(archivoltProfile(), w + 0.35'f32, effArchRise + 0.175'f32, archKind, 32)
  art.put(archMount, "portal_archivolt", archHood, palette.trimStone, moveBy(0'f32, 0'f32, 0.010'f32))
  let pImpostCap = blockMesh(vec3(0.36'f32, 0.075'f32, 0.17'f32), metres(0.010'f32), 2)
  let pImpostNeck = blockMesh(vec3(0.31'f32, 0.055'f32, 0.12'f32), metres(0.008'f32), 2)
  for sIdx, sgn in [-1'f32, 1'f32]:
    let ix = sgn * (w * 0.5'f32 + 0.175'f32)
    art.put(archMount, "portal_impost_cap_" & $sIdx, pImpostCap, palette.trimStone, moveBy(ix, -0.032'f32, 0.062'f32))
    art.put(archMount, "portal_impost_neck_" & $sIdx, pImpostNeck, palette.trimStone, moveBy(ix, -0.092'f32, 0.046'f32))
  art.addCarvedKeystone(archMount.child("portal_key", moveBy(0'f32, effArchRise + 0.15'f32, 0'f32)),
                        0.28'f32, 0.44'f32, 0.165'f32, order, palette, rosetteMesh)

  # Deep recessed double bolection-panelled mahogany doors!
  let doorZ = -wallDepth * 0.62'f32
  let leafW = w * 0.5'f32 - 0.012'f32
  let stileW = 0.12'f32
  let panelW = max(0.18'f32, leafW - stileW * 2.0'f32)
  let bolecProf = bolectionProfile()

  for lIdx, sgn in [-1'f32, 1'f32]:
    let leafSite = site.child("door_leaf_" & $lIdx, moveBy(sgn * (leafW * 0.5'f32 + 0.006'f32), 0'f32, doorZ))
    # Recessed back panel slab
    art.put(leafSite, "core", blockMesh(vec3(leafW, doorH, 0.042'f32), metres(0.004'f32), 1),
            palette.wood, moveBy(0'f32, doorH * 0.5'f32, -0.02'f32))
    # Outer & meeting stiles
    let stile = blockMesh(vec3(stileW, doorH, 0.068'f32), metres(0.006'f32), 2)
    art.put(leafSite, "stile_L", stile, palette.wood, moveBy(-leafW * 0.5'f32 + stileW * 0.5'f32, doorH * 0.5'f32, 0'f32))
    art.put(leafSite, "stile_R", stile, palette.wood, moveBy( leafW * 0.5'f32 - stileW * 0.5'f32, doorH * 0.5'f32, 0'f32))
    # Bottom kick rail, lock rail, and top rail
    art.put(leafSite, "rail_bot", blockMesh(vec3(leafW, 0.24'f32, 0.072'f32), metres(0.006'f32), 2),
            palette.wood, moveBy(0'f32, 0.12'f32, 0'f32))
    art.put(leafSite, "rail_mid", blockMesh(vec3(leafW, 0.18'f32, 0.072'f32), metres(0.006'f32), 2),
            palette.wood, moveBy(0'f32, 0.94'f32, 0'f32))
    art.put(leafSite, "rail_top", blockMesh(vec3(leafW, 0.18'f32, 0.072'f32), metres(0.006'f32), 2),
            palette.wood, moveBy(0'f32, doorH - 0.09'f32, 0'f32))

    # Two bevelled raised panels per door leaf with mitered swept bolection frames!
    let panelBands = [
      (y0: 0.26'f32, y1: 0.82'f32),
      (y0: 1.06'f32, y1: doorH - 0.20'f32)
    ]
    for pIdx, pb in panelBands:
      let pH = pb.y1 - pb.y0
      let pMidY = (pb.y0 + pb.y1) * 0.5'f32
      # Raised bevelled inner tablet
      art.put(leafSite, "raised_panel_" & $pIdx,
              blockMesh(vec3(panelW - 0.05'f32, pH - 0.05'f32, 0.036'f32), metres(0.014'f32), 2),
              palette.wood, moveBy(0'f32, pMidY, 0.018'f32))
      # Swept bolection trim along top and bottom of panel recess
      let topBolec = sweepMouldingMesh(bolecProf, [vec3(-panelW * 0.5'f32, pb.y1 - 0.035'f32, 0.01'f32),
                                                   vec3( panelW * 0.5'f32, pb.y1 - 0.035'f32, 0.01'f32)])
      let botBolec = sweepMouldingMesh(bolecProf, [vec3(-panelW * 0.5'f32, pb.y0, 0.01'f32),
                                                   vec3( panelW * 0.5'f32, pb.y0, 0.01'f32)])
      art.put(leafSite, "bolec_top_" & $pIdx, topBolec, palette.wood)
      art.put(leafSite, "bolec_bot_" & $pIdx, botBolec, palette.wood)

    # Aged brass escutcheon plate & sculpted ring knocker on each leaf!
    let knobX = -sgn * (leafW * 0.5'f32 - 0.085'f32)
    art.put(leafSite, "escutcheon", blockMesh(vec3(0.052'f32, 0.16'f32, 0.014'f32), metres(0.005'f32), 2),
            palette.brass, moveBy(knobX, 0.96'f32, 0.042'f32))
    art.put(leafSite, "knocker_boss", ball(0.026'f32, 14, 10), palette.brass,
            moveBy(0'f32, 1.38'f32, 0.048'f32))
    art.put(leafSite, "knocker_ring", torus(0.052'f32, 0.0095'f32, 20, 8), palette.brass,
            moveBy(0'f32, 1.33'f32, 0.056'f32) * pitch(radians(float32(PI) * 0.5'f32)))

  # Ornate transom beam + radial arched fanlight above the doors
  art.put(site, "portal_transom", blockMesh(vec3(w, 0.11'f32, 0.14'f32), metres(0.010'f32), 2),
          palette.wood, moveBy(0'f32, doorH, doorZ + 0.02'f32))
  let spokeLen = min(w * 0.48'f32, effArchRise * 0.96'f32)
  let spokeMesh = blockMesh(vec3(0.026'f32, spokeLen, 0.045'f32), metres(0.004'f32), 1)
  for s in 1..7:
    let a = float32(PI) * float32(s) / 8.0'f32
    let rotZ = a - float32(PI) * 0.5'f32
    art.put(archMount, "portal_fan_" & $s, spokeMesh, palette.wood,
            moveBy(cos(a) * spokeLen * 0.5'f32, sin(a) * spokeLen * 0.5'f32, doorZ + 0.01'f32) * roll(radians(rotZ)))
  art.put(archMount, "portal_glass", blockMesh(vec3(w + 0.04'f32, effArchRise + 0.08'f32, 0.016'f32)),
          palette.glass, moveBy(0'f32, effArchRise * 0.5'f32, doorZ - 0.02'f32))
  art.put(archMount, "portal_foyer_glow", blockMesh(vec3(w + 0.08'f32, effArchRise + 0.10'f32, 0.02'f32)),
          palette.interiorGlow, moveBy(0'f32, effArchRise * 0.5'f32, -wallDepth - 0.06'f32))

  # Moulded stone entry steps descending in front of the portal
  if spec.steps > 0:
    let stepH = 0.165'f32
    let stepRun = 0.34'f32
    for s in 0..<spec.steps:
      let stepW = w + 0.48'f32 + float32(s) * 0.22'f32
      let stepD = float32(s + 1) * stepRun + 0.20'f32
      let sy = -float32(s) * stepH - stepH * 0.5'f32
      art.put(site, "entry_step_" & $s,
              blockMesh(vec3(stepW, stepH, stepD), metres(0.012'f32), 2),
              palette.plinthStone, moveBy(0'f32, sy, stepD * 0.5'f32 - 0.18'f32))

# ---------------------------------------------------------------------------
# Quoins, Entablature, Belt Course & Bell-Cast Mansard Roof
# ---------------------------------------------------------------------------
proc addQuoinColumn*(art: var Sculpture, site: Mount,
                     startY, endY, quoinWidth, projection, courseH: float32,
                     sideSign: float32, order: ArchitecturalOrder,
                     palette: ArchitecturalPalette) =
  ## Alternating long-and-short rusticated chamfered corner quoins wrapping the building corner.
  if order == aoModernStarter: return
  let h = endY - startY
  if h <= 0.1'f32: return
  let count = max(2, int(round(h / courseH)))
  let actualH = h / float32(count)
  let gap = 0.012'f32
  for i in 0..<count:
    let w = if (i mod 2 == 0): quoinWidth * 1.12'f32 else: quoinWidth * 0.72'f32
    let d = if (i mod 2 == 0): 0.34'f32 else: 0.48'f32
    let qMesh = blockMesh(vec3(w, actualH - gap, d + projection), metres(0.016'f32), 2)
    let qx = -sideSign * (w * 0.5'f32 - projection * 0.5'f32)
    let qy = startY + (float32(i) + 0.5'f32) * actualH
    art.put(site, "quoin_" & $i, qMesh, palette.trimStone,
            moveBy(qx, qy, (projection - d) * 0.5'f32))

proc addEntablatureBand*(art: var Sculpture, site: Mount,
                         width, depth, height: float32,
                         dentils, corbels: bool,
                         order: ArchitecturalOrder,
                         palette: ArchitecturalPalette,
                         corbelMesh: Mesh) =
  ## Full classical entablature: backing frieze wall, swept architrave, dentil row,
  ## rhythmically spaced carved scroll modillions, and deeply projecting mitered cyma cornice!
  let friezeWall = blockMesh(vec3(width, height, depth), metres(0.008'f32), 1)
  art.put(site, "entablature_core", friezeWall, palette.stone,
          moveBy(0'f32, height * 0.5'f32, -depth * 0.5'f32))

  if order == aoModernStarter:
    let fascia = blockMesh(vec3(width + 0.10'f32, 0.16'f32, depth + 0.10'f32), metres(0.005'f32), 1)
    art.put(site, "modern_fascia", fascia, palette.trimStone,
            moveBy(0'f32, height - 0.08'f32, -depth * 0.5'f32))
    return

  let hw = width * 0.5'f32 + 0.01'f32
  let wrapPath = [
    vec3(-hw, 0'f32, -depth),
    vec3(-hw, 0'f32, 0'f32),
    vec3( hw, 0'f32, 0'f32),
    vec3( hw, 0'f32, -depth)
  ]
  # Lower architrave moulding
  let archi = sweepMouldingMesh(beltCourseProfile(), wrapPath)
  art.put(site, "architrave", archi, palette.trimStone, moveBy(0'f32, 0'f32, 0'f32))

  # Upper deeply projecting cyma-recta crown cornice
  let corniceY = max(0.28'f32, height - 0.34'f32)
  let cornice = sweepMouldingMesh(romanticCorniceProfile(), wrapPath)
  art.put(site, "crown_cornice", cornice, palette.trimStone, moveBy(0'f32, corniceY, 0'f32))

  # Rhythmic dentil band right underneath the corona soffit!
  if dentils:
    let pitchM = 0.115'f32
    let nDentils = max(8, int(width / pitchM))
    let dentilM = blockMesh(vec3(0.056'f32, 0.082'f32, 0.095'f32), metres(0.005'f32), 1)
    for i in 0..<nDentils:
      let dx = -hw + 0.12'f32 + float32(i) * ((width - 0.24'f32) / float32(max(1, nDentils - 1)))
      art.put(site, "dentil_" & $i, dentilM, palette.trimStone,
              moveBy(dx, corniceY + 0.065'f32, 0.075'f32))

  # Carved scroll modillion brackets supporting the projecting corona overhang!
  if corbels:
    let nCorb = max(6, int(width / 0.62'f32))
    for i in 0..nCorb:
      let cx = -hw + 0.28'f32 + float32(i) * ((width - 0.56'f32) / float32(nCorb))
      art.put(site, "modillion_" & $i, corbelMesh, palette.trimStone,
              moveBy(cx, corniceY + 0.18'f32, 0.04'f32) * stretch(0.90'f32, 0.62'f32, 0.92'f32))

proc addMansardRoofBand*(art: var Sculpture, site: Mount,
                         width, depth, height: float32,
                         dormerCount: int, cresting: bool,
                         order: ArchitecturalOrder,
                         palette: ArchitecturalPalette,
                         corbelMesh: Mesh) =
  ## Bell-cast concave French Second Empire slate mansard roof with standing zinc seams,
  ## ornate arched stone dormer windows, and wrought-iron ridge cresting.
  if order == aoModernStarter:
    let flatCap = blockMesh(vec3(width + 0.06'f32, 0.24'f32, depth + 0.06'f32))
    art.put(site, "modern_roof_slab", flatCap, palette.slate,
            moveBy(0'f32, 0.12'f32, -depth * 0.5'f32))
    return

  let hw = width * 0.5'f32
  let inset = min(0.88'f32, height * 0.34'f32)
  # Bell-cast curved mansard front & side slopes
  let frontSlope = patch(24, 14, proc(u, v: float32): Point[Local] =
    let x = (-hw + inset * v) * (1.0'f32 - u) + (hw - inset * v) * u
    # Classic French concave bell-cast flare at the eave!
    let curveZ = -inset * pow(v, 1.38'f32)
    let y = height * v
    localPoint(x, y, curveZ))
  art.put(site, "mansard_front", frontSlope, palette.slate)

  # Side curved mansard cheeks (-X and +X)
  for sIdx, sgn in [-1'f32, 1'f32]:
    let sideSlope = patch(12, 14, proc(u, v: float32): Point[Local] =
      let x = sgn * (hw - inset * pow(v, 1.38'f32))
      let z0 = -inset * pow(v, 1.38'f32)
      let z1 = -depth + inset * pow(v, 1.38'f32)
      let z = if sgn > 0'f32: z0 + (z1 - z0) * u else: z1 + (z0 - z1) * u
      localPoint(x, height * v, z))
    art.put(site, "mansard_side_" & $sIdx, sideSlope, palette.slate)

  # Flat top deck + zinc corner hip ribs & standing seams across front slope
  let topDeck = blockMesh(vec3(width - inset * 2.0'f32, 0.14'f32, depth - inset * 2.0'f32), metres(0.01'f32), 1)
  art.put(site, "mansard_deck", topDeck, palette.zinc,
          moveBy(0'f32, height - 0.04'f32, -depth * 0.5'f32))

  let nSeams = max(10, int(width / 0.56'f32))
  for i in 0..nSeams:
    let u = float32(i) / float32(nSeams)
    let seamCurve = sweep(proc(v: float32): Point[Local] =
      let x = (-hw + inset * v) * (1.0'f32 - u) + (hw - inset * v) * u
      let z = -inset * pow(v, 1.38'f32) + 0.018'f32
      localPoint(x, height * v, z),
      proc(v: float32): float32 = (if i == 0 or i == nSeams: 0.032'f32 else: 0.014'f32), 14, 6)
    art.put(site, "zinc_seam_" & $i, seamCurve, palette.zinc)

  # Swept upper cresting cornice along top ridge
  let ridgeHW = hw - inset + 0.02'f32
  let ridgePath = [
    vec3(-ridgeHW, height - 0.08'f32, -depth + inset),
    vec3(-ridgeHW, height - 0.08'f32, -inset),
    vec3( ridgeHW, height - 0.08'f32, -inset),
    vec3( ridgeHW, height - 0.08'f32, -depth + inset)
  ]
  art.put(site, "mansard_ridge_mould", sweepMouldingMesh(windowSillProfile(), ridgePath), palette.zinc)

  # Wrought-iron Second Empire roof cresting rail + spear finials along the front ridge!
  if cresting:
    let crestY = height + 0.04'f32
    let crestZ = -inset + 0.04'f32
    let crestH = 0.42'f32
    art.put(site, "crest_bar_bot", blockMesh(vec3(ridgeHW * 2.0'f32, 0.022'f32, 0.022'f32)),
            palette.iron, moveBy(0'f32, crestY + 0.04'f32, crestZ))
    art.put(site, "crest_bar_top", blockMesh(vec3(ridgeHW * 2.0'f32, 0.022'f32, 0.022'f32)),
            palette.iron, moveBy(0'f32, crestY + crestH * 0.72'f32, crestZ))
    let nSpikes = max(12, int(ridgeHW * 2.0'f32 / 0.16'f32))
    let spikeM = blockMesh(vec3(0.016'f32, crestH, 0.016'f32))
    let tipM = ball(0.022'f32, 10, 8)
    for i in 0..nSpikes:
      let x = -ridgeHW + float32(i) / float32(nSpikes) * (ridgeHW * 2.0'f32)
      art.put(site, "crest_spike_" & $i, spikeM, palette.iron,
              moveBy(x, crestY + crestH * 0.5'f32, crestZ))
      if i mod 2 == 0:
        art.put(site, "crest_tip_" & $i, tipM, palette.brass,
                moveBy(x, crestY + crestH + 0.02'f32, crestZ))

  # Ornate arched dormer windows protruding cleanly out of the mansard slope!
  if dormerCount > 0:
    let dormW = 1.02'f32
    let dormH = min(1.52'f32, height * 0.64'f32)
    let archR = 0.34'f32
    let usableW = width - 2.0'f32
    let dormArch = sweepArchMesh(pedimentCrownProfile(), dormW + 0.14'f32, archR + 0.09'f32, akSemicircular, 18)
    let dormFinial = turnedBalusterMesh(classicBalusterProfile(), 16)
    for d in 0..<dormerCount:
      let frac = if dormerCount == 1: 0.5'f32 else: float32(d) / float32(dormerCount - 1)
      let dx = if dormerCount == 1: 0.0'f32 else: -usableW * 0.5'f32 + frac * usableW
      let dSite = site.child("dormer_" & $d, moveBy(dx, 0.24'f32, -0.02'f32))
      # Dormer stone cheeks + arched face + zinc barrel roof
      art.put(dSite, "cheek_L", blockMesh(vec3(0.14'f32, dormH, 0.92'f32), metres(0.01'f32), 2),
              palette.trimStone, moveBy(-dormW * 0.5'f32 - 0.04'f32, dormH * 0.5'f32, -0.44'f32))
      art.put(dSite, "cheek_R", blockMesh(vec3(0.14'f32, dormH, 0.92'f32), metres(0.01'f32), 2),
              palette.trimStone, moveBy( dormW * 0.5'f32 + 0.04'f32, dormH * 0.5'f32, -0.44'f32))
      art.put(dSite, "sill", blockMesh(vec3(dormW + 0.32'f32, 0.09'f32, 0.26'f32), metres(0.01'f32), 2),
              palette.trimStone, moveBy(0'f32, 0.045'f32, 0.05'f32))
      art.put(dSite, "hood", dormArch, palette.trimStone, moveBy(0'f32, dormH - archR * 0.35'f32, 0.02'f32))
      # Scroll cheek volutes flanking the dormer!
      for sIdx, sgn in [-1'f32, 1'f32]:
        art.put(dSite, "volute_" & $sIdx, corbelMesh, palette.trimStone,
                moveBy(sgn * (dormW * 0.5'f32 + 0.14'f32), dormH * 0.72'f32, -0.04'f32) *
                yaw(radians(sgn * float32(PI) * 0.5'f32)) * stretch(0.85'f32, 1.35'f32, 0.75'f32))
      # Barrel roof cap + decorative finial on top of dormer arch
      let barrel = patch(14, 4, proc(u, v: float32): Point[Local] =
        let a = float32(PI) * (1.0'f32 - u)
        localPoint(cos(a) * (dormW * 0.5'f32 + 0.14'f32),
                   dormH - archR * 0.35'f32 + sin(a) * (archR + 0.12'f32),
                   -v * 0.98'f32))
      art.put(dSite, "barrel_roof", barrel, palette.zinc)
      art.put(dSite, "finial", dormFinial, palette.brass,
              moveBy(0'f32, dormH + archR * 0.76'f32, 0.04'f32) * stretch(0.55'f32, 0.55'f32, 0.55'f32))
      # Dormer window frame, muntin cross & warm glow
      let winH = dormH * 0.88'f32
      art.put(dSite, "mullion_v", blockMesh(vec3(0.036'f32, winH, 0.045'f32)), palette.wood,
              moveBy(0'f32, winH * 0.5'f32 + 0.06'f32, -0.08'f32))
      art.put(dSite, "mullion_h", blockMesh(vec3(dormW - 0.04'f32, 0.036'f32, 0.045'f32)), palette.wood,
              moveBy(0'f32, winH * 0.56'f32 + 0.06'f32, -0.08'f32))
      art.put(dSite, "glass", blockMesh(vec3(dormW - 0.02'f32, winH, 0.014'f32)), palette.glass,
              moveBy(0'f32, winH * 0.5'f32 + 0.06'f32, -0.10'f32))
      art.put(dSite, "glow", blockMesh(vec3(dormW - 0.04'f32, winH, 0.02'f32)), palette.interiorGlow,
              moveBy(0'f32, winH * 0.5'f32 + 0.06'f32, -0.16'f32))

# ---------------------------------------------------------------------------
# Runtime Facade Assembler (Driven by Compile-Time Checked `FacadeSpec`)
# ---------------------------------------------------------------------------
proc buildFacade*(art: var Sculpture, site: Mount, spec: FacadeSpec,
                  order: ArchitecturalOrder = aoRomanticBeauxArts,
                  palette: ArchitecturalPalette) =
  ## Emits a complete architectural facade from a validated `FacadeSpec` in any `ArchitecturalOrder`.
  let corbelMesh = scrollCorbelMesh(0.32'f32, 0.24'f32, 0.135'f32)
  let rosetteMesh = if order == aoRomanticBeauxArts: carvedRosetteMesh(0.072'f32, 0.034'f32, 24) else: nil
  let hw = spec.width * 0.5'f32

  var curY = 0.0'f32
  var totalWallH = 0.0'f32
  for b in spec.bands:
    case b.kind
    of fbPlinth: totalWallH += b.plinthHeight
    of fbStory: totalWallH += b.story.height
    of fbBeltCourse: totalWallH += b.beltHeight
    of fbEntablature: totalWallH += b.entablatureHeight
    of fbRoof: discard

  # Solid side and rear walls so three-quarter shots show deep architectural massing
  let sideWall = blockMesh(vec3(spec.wallDepth, totalWallH, spec.depth - spec.wallDepth), metres(0.008'f32), 1)
  art.put(site, "side_wall_L", sideWall, palette.stone,
          moveBy(-hw + spec.wallDepth * 0.5'f32, totalWallH * 0.5'f32, -(spec.depth + spec.wallDepth) * 0.5'f32))
  art.put(site, "side_wall_R", sideWall, palette.stone,
          moveBy( hw - spec.wallDepth * 0.5'f32, totalWallH * 0.5'f32, -(spec.depth + spec.wallDepth) * 0.5'f32))
  art.put(site, "rear_wall", blockMesh(vec3(spec.width, totalWallH, spec.wallDepth)), palette.stone,
          moveBy(0'f32, totalWallH * 0.5'f32, -spec.depth + spec.wallDepth * 0.5'f32))

  for bandIdx, band in spec.bands:
    case band.kind
    of fbPlinth:
      let pH = band.plinthHeight
      let pSite = site.child("plinth_" & $bandIdx, moveBy(0'f32, curY, 0'f32))
      art.put(pSite, "base_block",
              blockMesh(vec3(spec.width + 0.08'f32, pH, spec.depth + 0.08'f32), metres(0.012'f32), 2),
              palette.plinthStone, moveBy(0'f32, pH * 0.5'f32, -spec.depth * 0.5'f32 + 0.02'f32))
      if band.rusticated and order != aoModernStarter:
        # Rusticated ashlar base courses with deep V-joints
        let nCourses = max(2, int(round(pH / 0.24'f32)))
        let cH = pH / float32(nCourses)
        let nBlocks = max(6, int(round(spec.width / 0.72'f32)))
        let bW = spec.width / float32(nBlocks)
        for r in 0..<nCourses:
          let stag = if r mod 2 == 1: bW * 0.5'f32 else: 0'f32
          for c in 0..<nBlocks:
            let bx = -hw + (float32(c) + 0.5'f32) * bW + (if stag > 0'f32 and c < nBlocks - 1: stag else: 0'f32)
            if abs(bx) > hw - bW * 0.35'f32: continue
            let ashlar = blockMesh(vec3(bW - 0.018'f32, cH - 0.016'f32, 0.065'f32), metres(0.012'f32), 2)
            art.put(pSite, "ashlar_" & $r & "_" & $c, ashlar, palette.plinthStone,
                    moveBy(bx, (float32(r) + 0.5'f32) * cH, 0.042'f32))
        let capPath = [
          vec3(-hw - 0.02'f32, pH - 0.14'f32, -spec.depth),
          vec3(-hw - 0.02'f32, pH - 0.14'f32, 0.0'f32),
          vec3( hw + 0.02'f32, pH - 0.14'f32, 0.0'f32),
          vec3( hw + 0.02'f32, pH - 0.14'f32, -spec.depth)
        ]
        art.put(pSite, "plinth_cap", sweepMouldingMesh(plinthCapProfile(), capPath), palette.trimStone)
      curY += pH

    of fbBeltCourse:
      let bH = band.beltHeight
      let bSite = site.child("belt_" & $bandIdx, moveBy(0'f32, curY, 0'f32))
      art.put(bSite, "belt_wall", blockMesh(vec3(spec.width, bH, spec.wallDepth)), palette.stone,
              moveBy(0'f32, bH * 0.5'f32, -spec.wallDepth * 0.5'f32))
      if order != aoModernStarter:
        let beltPath = [
          vec3(-hw - 0.01'f32, 0.02'f32, -spec.depth),
          vec3(-hw - 0.01'f32, 0.02'f32, 0.0'f32),
          vec3( hw + 0.01'f32, 0.02'f32, 0.0'f32),
          vec3( hw + 0.01'f32, 0.02'f32, -spec.depth)
        ]
        art.put(bSite, "belt_moulding", sweepMouldingMesh(beltCourseProfile(), beltPath), palette.trimStone)
      curY += bH

    of fbStory:
      let st = band.story
      let stSite = site.child("story_" & st.name, moveBy(0'f32, curY, 0'f32))
      let qW = st.quoinWidth
      # Corner quoin strips at left and right ends
      if qW > 0.05'f32:
        let cornerWall = blockMesh(vec3(qW, st.height, spec.wallDepth), metres(0.005'f32), 1)
        for sIdx, sgn in [-1'f32, 1'f32]:
          art.put(stSite, "corner_wall_" & $sIdx, cornerWall, palette.stone,
                  moveBy(sgn * (hw - qW * 0.5'f32), st.height * 0.5'f32, -spec.wallDepth * 0.5'f32))
          art.addQuoinColumn(stSite.child("quoins_" & $sIdx, moveBy(sgn * hw, 0'f32, 0'f32)),
                             0.02'f32, st.height - 0.02'f32, qW, 0.048'f32, 0.36'f32, sgn, order, palette)

      let innerW = spec.width - 2.0'f32 * qW
      let bayW = innerW / float32(st.bays)
      let centerBay = st.bays div 2

      for b in 0..<st.bays:
        let bx = -innerW * 0.5'f32 + (float32(b) + 0.5'f32) * bayW
        let bSite = stSite.child("bay_" & $b, moveBy(bx, 0'f32, 0'f32))
        let op = if st.hasCenter and b == centerBay: st.centerOpening else: st.flankOpening
        if op.kind == okPortal:
          art.addRomanticPortalBay(bSite, bayW, st.height, spec.wallDepth, op, order, palette, rosetteMesh)
        else:
          art.addArchedWindowBay(bSite, bayW, st.height, spec.wallDepth, op, order, palette, corbelMesh, rosetteMesh)

      # Engaged fluted classical pilasters dividing the bays!
      if st.pilasters and order != aoModernStarter:
        for p in 0..st.bays:
          let px = -innerW * 0.5'f32 + float32(p) * bayW
          art.addFlutedPilaster(stSite.child("pilaster_" & $p, moveBy(px, 0'f32, 0'f32)),
                                st.height, radius = 0.115'f32, order = order, palette = palette)
      curY += st.height

    of fbEntablature:
      let eSite = site.child("entablature_" & $bandIdx, moveBy(0'f32, curY, 0'f32))
      art.addEntablatureBand(eSite, spec.width, spec.depth, band.entablatureHeight,
                             band.dentils, band.corbels, order, palette, corbelMesh)
      curY += band.entablatureHeight

    of fbRoof:
      let rSite = site.child("roof_" & $bandIdx, moveBy(0'f32, curY, 0'f32))
      if band.roofKind == rkMansard:
        art.addMansardRoofBand(rSite, spec.width, spec.depth, band.roofHeight,
                               band.dormers, band.cresting, order, palette, corbelMesh)
      else:
        art.put(rSite, "parapet_wall", blockMesh(vec3(spec.width, band.roofHeight, 0.36'f32), metres(0.01'f32), 2),
                palette.trimStone, moveBy(0'f32, band.roofHeight * 0.5'f32, -0.18'f32))
      curY += band.roofHeight

# ---------------------------------------------------------------------------
# Compile-Time Checked `facade` Split-Grammar Macro
# ---------------------------------------------------------------------------
proc parseOpeningCall(n: NimNode, storyH: float64, bayW: float64): tuple[node: NimNode, openW, needH: float64] {.compileTime.} =
  if n.kind notin {nnkCall, nnkCommand} or n[0].kind != nnkIdent:
    error("Expected opening call `portal(...)` or `archedWindow(...)`", n)
  let fn = n[0].strVal
  var kindNode: NimNode
  var widthNode = newLit(1.24'f32)
  var sillNode = newLit(0.82'f32)
  var heightNode = newLit(2.25'f32)
  var archRiseNode = newLit(0.46'f32)
  var archKindNode = ident("akSemicircular")
  var shuttersNode = newLit(false)
  var balconyNode = newLit(false)
  var pedimentNode = newLit(false)
  var stepsNode = newLit(0)

  case fn
  of "portal":
    kindNode = ident("okPortal")
    widthNode = newLit(1.58'f32)
    sillNode = newLit(0.0'f32)
    heightNode = newLit(2.85'f32)
    archRiseNode = newLit(0.64'f32)
    stepsNode = newLit(3)
  of "archedWindow":
    kindNode = ident("okArchedWindow")
  else:
    error("Unknown opening constructor `" & fn & "` (expected `portal` or `archedWindow`)", n)

  for i in 1..<n.len:
    let arg = n[i]
    if arg.kind != nnkExprEqExpr or arg[0].kind != nnkIdent:
      error("Opening arguments must be named (e.g. width = 1.25.m, sill = 0.85.m)", arg)
    let k = arg[0].strVal
    let v = arg[1]
    case k
    of "width": widthNode = v
    of "sill": sillNode = v
    of "height": heightNode = v
    of "archRise": archRiseNode = v
    of "archKind": archKindNode = v
    of "shutters": shuttersNode = v
    of "balcony": balconyNode = v
    of "pediment": pedimentNode = v
    of "steps": stepsNode = v
    else: error("Unknown opening parameter `" & k & "`", arg)

  # Compile-time geometric & clearance checks!
  let cw = tryConstFloat(widthNode)
  let cs = tryConstFloat(sillNode)
  let ch = tryConstFloat(heightNode)
  let cr = tryConstFloat(archRiseNode)
  if cw.ok:
    if cw.val <= 0.35:
      error("Compile-time facade error: opening width " & $cw.val & "m is too narrow", widthNode)
    if bayW > 0.0 and cw.val > bayW - 0.24:
      error("Compile-time facade error: opening width (" & $cw.val & "m) exceeds bay width (" &
            $bayW & "m) minus minimum 0.24m structural piers", widthNode)
  if cs.ok and ch.ok and storyH > 0.0:
    let topReach = cs.val + ch.val
    if topReach > storyH - 0.14:
      error("Compile-time facade error: opening top (" & $topReach & "m) collides with story ceiling (" &
            $storyH & "m); leave at least 0.14m arch spandrel headroom", n)
  if cr.ok and ch.ok and cr.val >= ch.val * 0.7:
    error("Compile-time facade error: archRise (" & $cr.val & "m) is disproportionate to opening height (" & $ch.val & "m)", archRiseNode)

  let specExpr = quote do:
    OpeningSpec(
      kind: `kindNode`,
      width: float32(`widthNode`),
      sill: float32(`sillNode`),
      height: float32(`heightNode`),
      archRise: float32(`archRiseNode`),
      archKind: `archKindNode`,
      shutters: bool(`shuttersNode`),
      balcony: bool(`balconyNode`),
      pediment: bool(`pedimentNode`),
      steps: int(`stepsNode`)
    )
  result = (specExpr, (if cw.ok: cw.val else: 0.0), (if cs.ok and ch.ok: cs.val + ch.val else: 0.0))

macro facade*(head: untyped, body: untyped): untyped =
  ## Compile-time checked architectural split-grammar macro.
  ## Validates bay spacing, structural pier widths, quoin clearances, and arch headroom
  ## at `nim c`, then emits:
  ## - `<name>Spec*(): FacadeSpec`
  ## - `<name>*(art: var Sculpture, site: Mount, order = aoRomanticBeauxArts, palette: ArchitecturalPalette)`
  let (isPub, nameNode) = parseMacroName(head)
  if body.kind != nnkStmtList or body.len == 0:
    error("facade body cannot be empty", body)

  var widthNode: NimNode = nil
  var depthNode: NimNode = nil
  var wallDepthNode = newLit(0.42'f32)
  var widthVal = -1.0
  var storyCount = 0
  var seenGlobals = initHashSet[string]()
  var bandExprs = newSeq[NimNode]()

  for st in body:
    if st.kind == nnkCommentStmt: continue
    if st.kind == nnkAsgn and st[0].kind == nnkIdent:
      let k = st[0].strVal
      if seenGlobals.containsOrIncl(k):
        error("Duplicate facade property `" & k & "`", st)
      let v = st[1]
      case k
      of "width":
        requirePositiveConst("facade width", v)
        widthNode = v
        let cw = tryConstFloat(v)
        if cw.ok: widthVal = cw.val
      of "depth":
        requirePositiveConst("facade depth", v)
        depthNode = v
      of "wallDepth":
        requirePositiveConst("facade wallDepth", v)
        wallDepthNode = v
      else:
        error("Unknown facade property `" & k & "` (expected width, depth, wallDepth)", st)
      continue

    if st.kind notin {nnkCall, nnkCommand} or st[0].kind != nnkIdent:
      error("Expected facade band (`plinth`, `story`, `beltCourse`, `entablature`, `roof`)", st)

    let bandCmd = st[0].strVal
    case bandCmd
    of "plinth":
      if seenGlobals.containsOrIncl("plinth"):
        error("Duplicate `plinth` band in facade", st)
      var hNode = newLit(0.70'f32)
      var rustNode = newLit(true)
      for i in 1..<st.len:
        let a = st[i]
        if a.kind == nnkExprEqExpr and a[0].kind == nnkIdent:
          case a[0].strVal
          of "height": hNode = a[1]; requirePositiveConst("plinth height", a[1])
          of "rusticated": rustNode = a[1]
          else: error("Unknown plinth parameter `" & a[0].strVal & "`", a)
        else:
          error("Expected named plinth parameter (`height = ...`, `rusticated = ...`)", a)
      bandExprs.add quote do:
        FacadeBand(kind: fbPlinth, plinthHeight: float32(`hNode`), rusticated: bool(`rustNode`))

    of "beltCourse":
      var hNode = newLit(0.32'f32)
      for i in 1..<st.len:
        let a = st[i]
        if a.kind == nnkExprEqExpr and a[0].kind == nnkIdent and a[0].strVal == "height":
          hNode = a[1]; requirePositiveConst("beltCourse height", a[1])
        else:
          error("beltCourse accepts `height = ...`", a)
      bandExprs.add quote do:
        FacadeBand(kind: fbBeltCourse, beltHeight: float32(`hNode`))

    of "entablature":
      if seenGlobals.containsOrIncl("entablature"):
        error("Duplicate `entablature` band in facade", st)
      var hNode = newLit(0.76'f32)
      var dentNode = newLit(true)
      var corbNode = newLit(true)
      for i in 1..<st.len:
        let a = st[i]
        if a.kind == nnkExprEqExpr and a[0].kind == nnkIdent:
          case a[0].strVal
          of "height": hNode = a[1]; requirePositiveConst("entablature height", a[1])
          of "dentils": dentNode = a[1]
          of "corbels": corbNode = a[1]
          else: error("Unknown entablature parameter `" & a[0].strVal & "`", a)
        else:
          error("Expected named entablature parameter", a)
      bandExprs.add quote do:
        FacadeBand(kind: fbEntablature, entablatureHeight: float32(`hNode`),
                   dentils: bool(`dentNode`), corbels: bool(`corbNode`))

    of "roof":
      if seenGlobals.containsOrIncl("roof"):
        error("Duplicate `roof` band in facade", st)
      var rkNode = ident("rkMansard")
      var hNode = newLit(2.45'f32)
      var dormNode = newLit(3)
      var crestNode = newLit(true)
      for i in 1..<st.len:
        let a = st[i]
        if a.kind == nnkIdent:
          case a.strVal
          of "mansard": rkNode = ident("rkMansard")
          of "parapet": rkNode = ident("rkParapet")
          else: error("Unknown roof kind `" & a.strVal & "` (expected `mansard` or `parapet`)", a)
        elif a.kind == nnkExprEqExpr and a[0].kind == nnkIdent:
          case a[0].strVal
          of "height": hNode = a[1]; requirePositiveConst("roof height", a[1])
          of "dormers": dormNode = a[1]
          of "cresting": crestNode = a[1]
          else: error("Unknown roof parameter `" & a[0].strVal & "`", a)
        else:
          error("Invalid roof clause", a)
      bandExprs.add quote do:
        FacadeBand(kind: fbRoof, roofKind: `rkNode`, roofHeight: float32(`hNode`),
                   dormers: int(`dormNode`), cresting: bool(`crestNode`))

    of "story":
      if st.len < 3 or st[^1].kind != nnkStmtList:
        error("story requires a name, parameters, and an indented body block", st)
      let stName = if st[1].kind == nnkIdent: st[1].strVal else: "floor" & $storyCount
      var hNode = newLit(3.50'f32)
      var baysNode = newLit(3)
      var quoinNode = newLit(0.42'f32)
      var storyHVal = 3.50
      var baysVal = 3
      var quoinVal = 0.42

      for i in 2..<(st.len - 1):
        let a = st[i]
        if a.kind == nnkExprEqExpr and a[0].kind == nnkIdent:
          case a[0].strVal
          of "height":
            hNode = a[1]; requirePositiveConst("story height", a[1])
            let ch = tryConstFloat(a[1])
            if ch.ok: storyHVal = ch.val
          of "bays":
            baysNode = a[1]
            let cb = tryConstFloat(a[1])
            if cb.ok:
              if cb.val < 1.0 or cb.val > 15.0:
                error("Compile-time facade error: bays must be in 1..15", a[1])
              baysVal = int(cb.val)
          of "quoinWidth":
            quoinNode = a[1]
            let cq = tryConstFloat(a[1])
            if cq.ok: quoinVal = cq.val
          else:
            error("Unknown story parameter `" & a[0].strVal & "`", a)
        else:
          error("Expected named story parameter (`height`, `bays`, `quoinWidth`)", a)

      let bayWVal = if widthVal > 0.0: (widthVal - 2.0 * quoinVal) / float64(baysVal) else: -1.0
      if widthVal > 0.0 and bayWVal < 0.75:
        error("Compile-time facade error: story `" & stName & "` bays are too cramped (" &
              $bayWVal & "m per bay after quoins)", st)

      var hasCenterNode = newLit(false)
      var centerOpNode = quote do:
        OpeningSpec(kind: okArchedWindow, width: 1.24'f32, sill: 0.82'f32, height: 2.25'f32, archRise: 0.46'f32)
      var flankOpNode = centerOpNode
      var pilNode = newLit(true)
      var gotOpening = false

      for item in st[^1]:
        if item.kind == nnkCommentStmt: continue
        if item.kind != nnkAsgn or item[0].kind != nnkIdent:
          error("Inside `story`, expected assignments: `center = ...`, `flanks = ...`, `all = ...`, or `pilasters = true/false`", item)
        let lhs = item[0].strVal
        let rhs = item[1]
        case lhs
        of "pilasters":
          pilNode = rhs
        of "all":
          let parsed = parseOpeningCall(rhs, storyHVal, bayWVal)
          flankOpNode = parsed.node
          centerOpNode = parsed.node
          hasCenterNode = newLit(false)
          gotOpening = true
        of "center":
          let parsed = parseOpeningCall(rhs, storyHVal, bayWVal)
          centerOpNode = parsed.node
          hasCenterNode = newLit(true)
          gotOpening = true
        of "flanks":
          let parsed = parseOpeningCall(rhs, storyHVal, bayWVal)
          flankOpNode = parsed.node
          gotOpening = true
        else:
          error("Unknown story clause `" & lhs & "`", item)

      if not gotOpening:
        error("story `" & stName & "` must declare at least `all = ...` or `center = ...` / `flanks = ...`", st)

      let stNameLit = newLit(stName)
      bandExprs.add quote do:
        FacadeBand(
          kind: fbStory,
          story: StorySpec(
            name: `stNameLit`,
            height: float32(`hNode`),
            bays: int(`baysNode`),
            quoinWidth: float32(`quoinNode`),
            pilasters: bool(`pilNode`),
            hasCenter: bool(`hasCenterNode`),
            centerOpening: `centerOpNode`,
            flankOpening: `flankOpNode`
          )
        )
      inc storyCount

    else:
      error("Unknown facade band `" & bandCmd & "`", st)

  if widthNode == nil or depthNode == nil:
    error("facade `" & nameNode.strVal & "` must declare both `width = ...` and `depth = ...`", body)
  if storyCount == 0:
    error("facade `" & nameNode.strVal & "` must declare at least one `story`", body)

  let bandsBracket = newNimNode(nnkBracket)
  for b in bandExprs: bandsBracket.add b

  let specProcIdent = ident(nameNode.strVal & "Spec")
  let specProcName = if isPub: postfix(specProcIdent, "*") else: specProcIdent
  let buildProcName = if isPub: postfix(nameNode, "*") else: nameNode

  result = quote do:
    func `specProcName`(): FacadeSpec =
      FacadeSpec(
        width: float32(`widthNode`),
        depth: float32(`depthNode`),
        wallDepth: float32(`wallDepthNode`),
        bands: @`bandsBracket`
      )

    proc `buildProcName`(art: var Sculpture, site: Mount,
                         order: ArchitecturalOrder = aoRomanticBeauxArts,
                         palette: ArchitecturalPalette) =
      buildFacade(art, site, `specProcIdent`(), order, palette)
