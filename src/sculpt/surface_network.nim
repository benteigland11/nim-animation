## Compound-Curved Surface Network, Shutline Panel & Mount DSL (`sculpt/surface_network`).
##
## Import: `import sculpt/surface_network`
##
## Macro `surfaceNetwork("name"):` — compile-time checked multi-panel geometry grammar:
## - `curve <id>, bezier(p0, p1, p2, p3) | catmullRom(p0, ...) | polyline(p0, ...) | subCurve(c, t0, t1) | reverse(c) | mirrorX(c)`
## - `panel <id>:` — `bounds cU0, cU1, cV0, cV1`, `grid nu, nv`, `gap m`, `flange m`, `subdiv n`,
##   `mirrorX bool`, `flipNormal bool`, `rimCrease f`, `fitSubdiv bool`, `gapEdges set`, `flangeEdges set`
## - `recess <id>:` — `on <panelId>`, `uv u0..u1, v0..v1`, `depth m`, `rimCrease f`, `floorCrease f`, `inset f`, `openBottom bool`
##
## Mounting, Mesh & Audit APIs:
## - `onSurface(net, panel, u, v, offset = 0, parentPose = identityPose())` -> exact orthonormal `Pose`
## - `alongSeam(net, curve, t, normalHint = vec3(0, 1, 0), offset = 0, parentPose = identityPose())` -> seam `Pose`
## - `inOpening(net, recess, offset = 0, parentPose = identityPose())` -> recessed floor `Pose`
## - `panelMesh(net, panel)`, `panelCage(net, panel)`, `emitNetwork(art, mount, net, finish, ...)`, `auditNetworkSeams(net)`
## - Analytic Single-Contract Trimmed Apertures & Arch Flanks:
##   `bodySkin(nu, nv, surface, reverse = false)`, `ApertureResult`, `trimmedOpeningPatch(...)`, `circularArchFlank(...)`
##
## Quick example:
##   let body = surfaceNetwork("gt_nose"):
##     curve centerline, bezier((0.0, 0.30, 2.25), (0.0, 0.56, 1.85), (0.0, 0.72, 1.30), (0.0, 0.76, 0.72))
##     curve fenderCrest, bezier((0.76, 0.34, 2.12), (0.86, 0.64, 1.75), (0.88, 0.74, 1.25), (0.86, 0.78, 0.72))
##     curve noseEdge, bezier((0.0, 0.30, 2.25), (0.32, 0.31, 2.23), (0.58, 0.33, 2.18), (0.76, 0.34, 2.12))
##     curve cowlEdge, bezier((0.0, 0.76, 0.72), (0.30, 0.77, 0.72), (0.60, 0.77, 0.72), (0.86, 0.78, 0.72))
##     panel hood:
##       bounds centerline, fenderCrest, noseEdge, cowlEdge
##       grid 8, 8; gap 0.004; flange 0.015; subdiv 2; mirrorX true
##     recess vent:
##       on hood; uv 0.25..0.75, 0.35..0.65; depth 0.045
##   let ventPose = inOpening(body, "vent")

import std/[macros, math, sets, tables]
import ./[api, forms, subdiv, class_a_surface]
import ../../cg/modeling_surface_network_nim/src/surface_network_lib as snl

export api, forms, subdiv, class_a_surface
export snl.Vec2f, snl.CurveKind, snl.Curve3D, snl.CoonsPatch, snl.SurfaceFrame,
       snl.PanelEdge, snl.CreaseEdge, snl.PanelCage, snl.WindingReport, snl.SeamGapStats,
       snl.bezierCurve, snl.catmullRomCurve, snl.polylineCurve, snl.reverseCurve,
       snl.sample, snl.derivative, snl.tangent, snl.curveLength, snl.subCurve,
       snl.makeCoonsPatch, snl.evalPatch, snl.evalPatchPartials,
       snl.surfaceFrame, snl.seamFrame, snl.isEdgeOnMidlineX,
       snl.buildPanelCage, snl.recessRegion, snl.mirrorPanelCageX,
       snl.subdividePure, snl.fitCageToSubdivision,
       snl.verifyOutwardWinding, snl.measureSeamGap

# ---------------------------------------------------------------------------
# Data Model & Plain-Proc Builder Types
# ---------------------------------------------------------------------------

type
  RecessSpec* = object
    name*: string
    panelName*: string
    u0*, u1*, v0*, v1*: float32
    depthM*: float32
    rimCrease*: float32
    floorCrease*: float32
    insetRatio*: float32
    openBottom*: bool
    floorFrame*: SurfaceFrame

  PanelSpec* = object
    name*: string
    cU0Name*, cU1Name*, cV0Name*, cV1Name*: string
    patch*: CoonsPatch
    gridU*, gridV*: int
    gapM*: float32
    flangeDepthM*: float32
    subdiv*: int
    mirrorX*: bool
    flipNormal*: bool
    rimCrease*: float32
    fitSubdiv*: bool
    gapEdges*: set[PanelEdge]
    flangeEdges*: set[PanelEdge]

  BuiltPanel = object
    controlCage: PanelCage
    sculptCage: ControlCage
    subdivPureCage: PanelCage
    mesh: Mesh
    built: bool

  SurfaceNetwork* = ref object
    name*: string
    curveOrder*: seq[string]
    curves*: Table[string, Curve3D]
    panelOrder*: seq[string]
    panels*: Table[string, PanelSpec]
    recessOrder*: seq[string]
    recesses*: Table[string, RecessSpec]
    cache: Table[string, BuiltPanel]

  SeamAuditEntry* = object
    panelA*: string
    panelB*: string
    curveName*: string
    expectedGapM*: float32
    minGapM*: float32
    maxGapM*: float32
    meanGapM*: float32
    maxErrorM*: float32
    passed*: bool

  NetworkAuditReport* = object
    ok*: bool
    errors*: seq[string]
    panelCount*: int
    totalTriangles*: int
    seamChecks*: seq[SeamAuditEntry]

# ---------------------------------------------------------------------------
# Coordinate & Pose Bridges
# ---------------------------------------------------------------------------

func identityPose*(): Pose {.inline.} =
  ## Identity local-to-local rigid transform.
  identity[Local, Local]()

func toSnlVec3*(v: Vec3): snl.Vec3f {.inline.} =
  [v[0], v[1], v[2]]

func toSnlVec3*(t: tuple[x, y, z: float]): snl.Vec3f {.inline.} =
  [float32(t.x), float32(t.y), float32(t.z)]

func toSnlVec3*(t: tuple[x, y, z: float32]): snl.Vec3f {.inline.} =
  [t.x, t.y, t.z]

func toSnlVec3*(x, y, z: float32): snl.Vec3f {.inline.} =
  [x, y, z]

func mirrorCurveX*(c: Curve3D): Curve3D =
  ## Mirror a 3D feature curve across the `X = 0` symmetry plane (`x -> -x`).
  result = Curve3D(kind: c.kind, points: newSeq[snl.Vec3f](c.points.len), tension: c.tension)
  for i, p in c.points:
    result.points[i] = [-p[0], p[1], p[2]]

func mirrorFrameX*(f: SurfaceFrame): SurfaceFrame =
  ## Mirror a right-handed `SurfaceFrame` across `X = 0` while preserving right-handedness
  ## (`cross(tangentU, tangentV) == normal`).
  let pos = [-f.pos[0], f.pos[1], f.pos[2]]
  let n = snl.vUnit([-f.normal[0], f.normal[1], f.normal[2]], [0'f32, 1'f32, 0'f32])
  # Negating X flips handedness, so reflect tangentV along mirrored V and derive tangentU = cross(tV, n)
  let tV = snl.vUnit([-f.tangentV[0], f.tangentV[1], f.tangentV[2]], [0'f32, 0'f32, -1'f32])
  let tU = snl.vUnit(snl.vCross(tV, n), [1'f32, 0'f32, 0'f32])
  let finalN = snl.vUnit(snl.vCross(tU, tV), n)
  SurfaceFrame(pos: pos, tangentU: tU, tangentV: tV, normal: finalN)

func frameToPose*(f: SurfaceFrame): Pose =
  ## Convert a right-handed `SurfaceFrame` into a Sculpt `Pose`:
  ## - Local `+X` aligns with `f.tangentU`
  ## - Local `+Y` aligns with `f.normal` (outward surface normal)
  ## - Local `+Z` aligns with `cross(f.tangentU, f.normal)` (right-handed, `det = +1`)
  ## - Origin maps to `f.pos`
  let xAxis = snl.vUnit(f.tangentU, [1'f32, 0'f32, 0'f32])
  let yAxis = snl.vUnit(f.normal, [0'f32, 1'f32, 0'f32])
  let zAxis = snl.vUnit(snl.vCross(xAxis, yAxis), [0'f32, 0'f32, 1'f32])
  let xOrtho = snl.vUnit(snl.vCross(yAxis, zAxis), xAxis)
  fromColumns[Local, Local](
    [xOrtho[0], xOrtho[1], xOrtho[2], 0'f32],
    [yAxis[0],  yAxis[1],  yAxis[2],  0'f32],
    [zAxis[0],  zAxis[1],  zAxis[2],  0'f32],
    [f.pos[0],  f.pos[1],  f.pos[2],  1'f32],
  )

func toSculptControlCage*(pc: PanelCage): ControlCage =
  ## Bridge a pure `PanelCage` into a Sculpt Catmull-Clark `ControlCage`,
  ## preserving `uv`, rest-space `varying`, faces, and semi-sharp creases.
  let nv = pc.vertices.len
  result.vertices = newSeq[Vec3](nv)
  result.uv = newSeq[array[2, float32]](nv)
  result.varying = newSeq[Vec3](nv)
  for i in 0 ..< nv:
    let p = pc.vertices[i]
    result.vertices[i] = [p[0], p[1], p[2]]
    result.uv[i] = if i < pc.uv.len: pc.uv[i] else: [0.5'f32, 0.5'f32]
    if i < pc.varying.len:
      let vr = pc.varying[i]
      result.varying[i] = [vr[0], vr[1], vr[2]]
    else:
      result.varying[i] = [p[0], p[1], p[2]]
  result.faces = pc.faces
  for k, sh in pc.creases:
    result.setCrease(k.a, k.b, sh)

# ---------------------------------------------------------------------------
# Plain-Proc SurfaceNetwork Construction API
# ---------------------------------------------------------------------------

proc newSurfaceNetwork*(name: string): SurfaceNetwork =
  ## Create an empty named `SurfaceNetwork`.
  if name.len == 0:
    raise newException(ValueError, "SurfaceNetwork requires a non-empty name")
  SurfaceNetwork(
    name: name,
    curves: initTable[string, Curve3D](),
    panels: initTable[string, PanelSpec](),
    recesses: initTable[string, RecessSpec](),
    cache: initTable[string, BuiltPanel](),
  )

proc addCurve*(net: SurfaceNetwork, name: string, curve: Curve3D) =
  ## Register a named 3D feature curve in `net`.
  if name.len == 0:
    raise newException(ValueError, "Curve name must be non-empty")
  if name in net.curves:
    raise newException(ValueError, "Duplicate curve `" & name & "` in SurfaceNetwork `" & net.name & "`")
  net.curves[name] = curve
  net.curveOrder.add name

proc getCurve*(net: SurfaceNetwork, name: string): Curve3D =
  ## Retrieve a named 3D feature curve from `net`.
  if name notin net.curves:
    raise newException(ValueError, "Unknown curve `" & name & "` in SurfaceNetwork `" & net.name & "`")
  net.curves[name]

proc addPanel*(net: SurfaceNetwork, name: string,
               cU0Name, cU1Name, cV0Name, cV1Name: string,
               gridU = 8, gridV = 8,
               gapM = 0.004'f32,
               flangeDepthM = 0.014'f32,
               subdiv = 2,
               mirrorX = false,
               flipNormal = false,
               rimCrease = 4.0'f32,
               fitSubdiv = true,
               gapEdges: set[PanelEdge] = {peU0, peU1, peV0, peV1},
               flangeEdges: set[PanelEdge] = {peU0, peU1, peV0, peV1},
               cornerTolM = 2e-3'f32) =
  ## Register a Coons-patch panel bounded by 4 named curves in `net`.
  if name.len == 0:
    raise newException(ValueError, "Panel name must be non-empty")
  if name in net.panels:
    raise newException(ValueError, "Duplicate panel `" & name & "` in SurfaceNetwork `" & net.name & "`")
  if subdiv notin 0 .. 4:
    raise newException(ValueError, "Panel `" & name & "` subdiv must be in 0..4")
  let cU0 = net.getCurve(cU0Name)
  let cU1 = net.getCurve(cU1Name)
  let cV0 = net.getCurve(cV0Name)
  let cV1 = net.getCurve(cV1Name)
  let patch = makeCoonsPatch(cU0, cU1, cV0, cV1, cornerTolM = cornerTolM, flipNormal = flipNormal)
  net.panels[name] = PanelSpec(
    name: name,
    cU0Name: cU0Name, cU1Name: cU1Name, cV0Name: cV0Name, cV1Name: cV1Name,
    patch: patch,
    gridU: gridU, gridV: gridV,
    gapM: gapM,
    flangeDepthM: flangeDepthM,
    subdiv: subdiv,
    mirrorX: mirrorX,
    flipNormal: flipNormal,
    rimCrease: rimCrease,
    fitSubdiv: fitSubdiv,
    gapEdges: gapEdges,
    flangeEdges: flangeEdges,
  )
  net.panelOrder.add name
  net.cache.del(name)

proc addPanelDirect*(net: SurfaceNetwork, name: string,
                     cU0, cU1, cV0, cV1: Curve3D,
                     gridU = 8, gridV = 8,
                     gapM = 0.004'f32,
                     flangeDepthM = 0.014'f32,
                     subdiv = 2,
                     mirrorX = false,
                     flipNormal = false,
                     rimCrease = 4.0'f32,
                     fitSubdiv = true,
                     gapEdges: set[PanelEdge] = {peU0, peU1, peV0, peV1},
                     flangeEdges: set[PanelEdge] = {peU0, peU1, peV0, peV1},
                     cornerTolM = 2e-3'f32) =
  ## Register a Coons-patch panel from 4 direct `Curve3D` values (auto-naming anonymous boundaries).
  let n0 = name & "__u0"
  let n1 = name & "__u1"
  let n2 = name & "__v0"
  let n3 = name & "__v1"
  net.addCurve(n0, cU0)
  net.addCurve(n1, cU1)
  net.addCurve(n2, cV0)
  net.addCurve(n3, cV1)
  net.addPanel(name, n0, n1, n2, n3, gridU = gridU, gridV = gridV, gapM = gapM,
               flangeDepthM = flangeDepthM, subdiv = subdiv, mirrorX = mirrorX,
               flipNormal = flipNormal, rimCrease = rimCrease, fitSubdiv = fitSubdiv,
               gapEdges = gapEdges, flangeEdges = flangeEdges, cornerTolM = cornerTolM)

proc addRecess*(net: SurfaceNetwork, name, panelName: string,
                u0, u1, v0, v1, depthM: float32,
                rimCrease = 4.0'f32,
                floorCrease = 3.0'f32,
                insetRatio = 0.0'f32,
                openBottom = false) =
  ## Register a UV-bounded topological recessed pocket or cutout on `panelName`.
  if name.len == 0:
    raise newException(ValueError, "Recess name must be non-empty")
  if name in net.recesses:
    raise newException(ValueError, "Duplicate recess `" & name & "` in SurfaceNetwork `" & net.name & "`")
  if panelName notin net.panels:
    raise newException(ValueError, "Recess `" & name & "` targets unknown panel `" & panelName & "`")
  let spec = net.panels[panelName]
  let uMid = (u0 + u1) * 0.5'f32
  let vMid = (v0 + v1) * 0.5'f32
  let baseFr = surfaceFrame(spec.patch, uMid, vMid)
  let flFr = SurfaceFrame(
    pos: snl.vSub(baseFr.pos, snl.vScale(baseFr.normal, depthM)),
    tangentU: baseFr.tangentU,
    tangentV: baseFr.tangentV,
    normal: baseFr.normal,
  )
  net.recesses[name] = RecessSpec(
    name: name,
    panelName: panelName,
    u0: u0, u1: u1, v0: v0, v1: v1,
    depthM: depthM,
    rimCrease: rimCrease,
    floorCrease: floorCrease,
    insetRatio: insetRatio,
    openBottom: openBottom,
    floorFrame: flFr,
  )
  net.recessOrder.add name
  net.cache.del(panelName)

# ---------------------------------------------------------------------------
# Internal Panel Build & Cache
# ---------------------------------------------------------------------------

proc ensureBuilt(net: SurfaceNetwork, panelName: string): BuiltPanel =
  if panelName notin net.panels:
    raise newException(ValueError, "Unknown panel `" & panelName & "` in SurfaceNetwork `" & net.name & "`")
  if panelName in net.cache and net.cache[panelName].built:
    return net.cache[panelName]

  let spec = net.panels[panelName]
  var extraU: seq[float32]
  var extraV: seq[float32]
  var panelRecesses: seq[string]
  for rName in net.recessOrder:
    let r = net.recesses[rName]
    if r.panelName == panelName:
      panelRecesses.add rName
      extraU.add r.u0
      extraU.add r.u1
      extraV.add r.v0
      extraV.add r.v1

  var pc = buildPanelCage(
    spec.patch,
    gridU = spec.gridU,
    gridV = spec.gridV,
    gapM = spec.gapM,
    flangeDepthM = spec.flangeDepthM,
    rimCrease = spec.rimCrease,
    gapEdges = spec.gapEdges,
    flangeEdges = spec.flangeEdges,
    extraUKnots = extraU,
    extraVKnots = extraV,
    skipMidlineX = spec.mirrorX,
  )

  for rName in panelRecesses:
    var r = net.recesses[rName]
    let fl = recessRegion(
      pc,
      r.u0, r.u1, r.v0, r.v1,
      depthM = r.depthM,
      rimCrease = r.rimCrease,
      floorCrease = r.floorCrease,
      insetRatio = r.insetRatio,
      openBottom = r.openBottom,
    )
    r.floorFrame = fl
    net.recesses[rName] = r

  if spec.mirrorX:
    pc = mirrorPanelCageX(pc, mirrorVaryingX = true)

  if spec.fitSubdiv and spec.subdiv > 0:
    fitCageToSubdivision(pc, levels = spec.subdiv)

  let sc = toSculptControlCage(pc)
  let mesh = subdivToSculptMesh(sc, levels = spec.subdiv, preserveRestVarying = true)
  # Anchor rest-space varying to exact subdivided rest coordinates so sharp recess creases
  # never cause stripe drift while maintaining exact bilateral X symmetry.
  mesh.varying = newSeq[Vec3](mesh.vertices.len)
  for i, v in mesh.vertices:
    var p = v.rawVec3
    if spec.mirrorX and abs(p[0]) <= 1e-5'f32:
      p[0] = 0'f32
    mesh.varying[i] = p
  mesh.validate()
  let subPure = subdividePure(pc, levels = spec.subdiv)

  result = BuiltPanel(
    controlCage: pc,
    sculptCage: sc,
    subdivPureCage: subPure,
    mesh: mesh,
    built: true,
  )
  net.cache[panelName] = result

# ---------------------------------------------------------------------------
# Public Mounting, Geometry & Emission APIs
# ---------------------------------------------------------------------------

proc onSurface*(net: SurfaceNetwork, panelName: string,
                u, v: float32,
                offset = 0.0'f32,
                parentPose = identityPose(),
                mirrorSide = false): Pose =
  ## Compute exact orthonormal `Pose` on curved panel `panelName` at `(u, v)` in `[0, 1]^2`,
  ## offset outward by `offset` metres along the surface normal and composed with `parentPose`.
  ## Set `mirrorSide = true` to mirror the mount onto the `-X` side of a symmetric panel.
  if panelName notin net.panels:
    raise newException(ValueError, "Unknown panel `" & panelName & "` in SurfaceNetwork `" & net.name & "`")
  let spec = net.panels[panelName]
  var fr = surfaceFrame(spec.patch, u, v, offsetM = offset)
  if mirrorSide:
    fr = mirrorFrameX(fr)
  parentPose * frameToPose(fr)

proc alongSeam*(net: SurfaceNetwork, curveName: string,
                t: float32,
                normalHint = vec3(0'f32, 1'f32, 0'f32),
                offset = 0.0'f32,
                parentPose = identityPose(),
                mirrorSide = false): Pose =
  ## Compute exact orthonormal `Pose` along feature curve `curveName` at `t` in `[0, 1]`,
  ## oriented by `normalHint`, offset outward by `offset` metres, and composed with `parentPose`.
  let c = net.getCurve(curveName)
  var fr = seamFrame(c, t, normalHint = toSnlVec3(normalHint), offsetM = offset)
  if mirrorSide:
    fr = mirrorFrameX(fr)
  parentPose * frameToPose(fr)

proc inOpening*(net: SurfaceNetwork, recessName: string,
                offset = 0.0'f32,
                parentPose = identityPose(),
                mirrorSide = false): Pose =
  ## Compute exact orthonormal `Pose` centered on the floor of recessed pocket `recessName`,
  ## shifted outward along the floor normal by `offset` metres and composed with `parentPose`.
  if recessName notin net.recesses:
    raise newException(ValueError, "Unknown recess `" & recessName & "` in SurfaceNetwork `" & net.name & "`")
  let r0 = net.recesses[recessName]
  discard net.ensureBuilt(r0.panelName)
  let r = net.recesses[recessName]
  var fr = r.floorFrame
  if offset != 0.0'f32:
    fr.pos = snl.vAdd(fr.pos, snl.vScale(fr.normal, offset))
  if mirrorSide:
    fr = mirrorFrameX(fr)
  parentPose * frameToPose(fr)

proc panelCage*(net: SurfaceNetwork, panelName: string): ControlCage =
  ## Return the fitted Sculpt `ControlCage` for `panelName` (prior to Catmull-Clark tessellation).
  net.ensureBuilt(panelName).sculptCage

proc panelMesh*(net: SurfaceNetwork, panelName: string): Mesh =
  ## Return the subdivided, `Mesh.validate()`-clean `Mesh` for `panelName` with rest-space `varying`.
  net.ensureBuilt(panelName).mesh

proc emitNetwork*(art: var Sculpture, mount: Mount, net: SurfaceNetwork,
                  defaultFinish: Finish,
                  panelFinishes: Table[string, Finish] = initTable[string, Finish](),
                  panelPoses: Table[string, Pose] = initTable[string, Pose]()) =
  ## Emit every panel in `net` into `art` under `mount` using per-panel finishes and poses
  ## (defaulting to `defaultFinish` and `identityPose()`).
  let group = mount.child(net.name, identityPose())
  for pName in net.panelOrder:
    let mesh = net.panelMesh(pName)
    let fin = panelFinishes.getOrDefault(pName, defaultFinish)
    let pose = panelPoses.getOrDefault(pName, identityPose())
    art.put(group, pName, mesh, fin, pose)

# ---------------------------------------------------------------------------
# Automatic Seam, Winding & Mesh Audit
# ---------------------------------------------------------------------------

func curvesCoincide(a, b: Curve3D, tolM = 2e-3'f32): bool =
  let a0 = sample(a, 0'f32); let am = sample(a, 0.5'f32); let a1 = sample(a, 1'f32)
  let b0 = sample(b, 0'f32); let bm = sample(b, 0.5'f32); let b1 = sample(b, 1'f32)
  let fwd = snl.vDist(a0, b0) <= tolM and snl.vDist(am, bm) <= tolM and snl.vDist(a1, b1) <= tolM
  let rev = snl.vDist(a0, b1) <= tolM and snl.vDist(am, bm) <= tolM and snl.vDist(a1, b0) <= tolM
  fwd or rev

type
  NamedBoundary = object
    curveName: string
    curve: Curve3D

proc panelBoundaries(net: SurfaceNetwork, spec: PanelSpec): seq[NamedBoundary] =
  let baseNames = [spec.cU0Name, spec.cU1Name, spec.cV0Name, spec.cV1Name]
  let baseCurves = [spec.patch.cU0, spec.patch.cU1, spec.patch.cV0, spec.patch.cV1]
  for i in 0 .. 3:
    if spec.mirrorX and isEdgeOnMidlineX(baseCurves[i]):
      continue
    result.add NamedBoundary(curveName: baseNames[i], curve: baseCurves[i])
    if spec.mirrorX:
      result.add NamedBoundary(
        curveName: baseNames[i] & "_mirroredX",
        curve: mirrorCurveX(baseCurves[i]),
      )

proc auditNetworkSeams*(net: SurfaceNetwork,
                        maxGapErrorM = 0.002'f32,
                        samples = 17): NetworkAuditReport =
  ## Audit every panel and every shared boundary seam in `net`:
  ## - Validates every panel `Mesh` (`Mesh.validate()`, zero NaNs/Infs)
  ## - Verifies outward normal orientation and manifold topology on every panel cage
  ## - Discovers every pair of adjacent panels sharing a boundary curve (including mirrored X twins)
  ##   and verifies physical shutline gap matches `0.5 * (gapA + gapB)` within `maxGapErrorM` metres
  result = NetworkAuditReport(ok: true, panelCount: net.panelOrder.len)

  for pName in net.panelOrder:
    let built = net.ensureBuilt(pName)
    let spec = net.panels[pName]
    try:
      built.mesh.validate()
    except ValueError as e:
      result.errors.add "Panel `" & pName & "` mesh validation failed: " & e.msg

    result.totalTriangles += built.mesh.triangles.len
    let wr = verifyOutwardWinding(built.controlCage)
    if not wr.ok:
      result.errors.add "Panel `" & pName & "` winding/manifold failure (inverted=" &
        $wr.invertedFaces & ", degenerate=" & $wr.degenerateFaces &
        ", nonManifold=" & $wr.nonManifoldEdges & ", nonFinite=" & $wr.nonFiniteVertices & ")"

    # Verify subdivided mesh surface normals agree with analytic patch outward orientation
    var aligned = 0
    var checked = 0
    for i in 0 ..< min(built.mesh.vertices.len, built.mesh.normals.len):
      let uv = built.mesh.uv[i]
      if uv[0] > 0.05'f32 and uv[0] < 0.95'f32 and uv[1] > 0.05'f32 and uv[1] < 0.95'f32:
        let p = built.mesh.vertices[i].rawVec3
        let n = built.mesh.normals[i].rawVec3
        var expectedN = surfaceFrame(spec.patch, uv[0], uv[1]).normal
        if spec.mirrorX and p[0] < -1e-4'f32:
          let origUvU = clamp(1'f32 - uv[0], 0'f32, 1'f32)
          let mN = surfaceFrame(spec.patch, origUvU, uv[1]).normal
          expectedN = [-mN[0], mN[1], mN[2]]
        inc checked
        if snl.vDot(toSnlVec3(n), expectedN) > 0'f32:
          inc aligned
    if checked > 0 and float32(aligned) / float32(checked) < 0.75'f32:
      result.errors.add "Panel `" & pName & "` subdivided mesh normals disagree with outward patch orientation"

  # Check all shared seams across pairs of panels
  for i in 0 ..< net.panelOrder.len:
    let nameA = net.panelOrder[i]
    let specA = net.panels[nameA]
    let builtA = net.ensureBuilt(nameA)
    let boundsA = panelBoundaries(net, specA)
    for j in (i + 1) ..< net.panelOrder.len:
      let nameB = net.panelOrder[j]
      let specB = net.panels[nameB]
      let builtB = net.ensureBuilt(nameB)
      let boundsB = panelBoundaries(net, specB)
      for bA in boundsA:
        for bB in boundsB:
          if curvesCoincide(bA.curve, bB.curve):
            let stats = measureSeamGap(builtA.subdivPureCage, builtB.subdivPureCage, bA.curve, samples = samples)
            let expectedGap = 0.5'f32 * (specA.gapM + specB.gapM)
            let errMin = abs(stats.minGapM - expectedGap)
            let errMax = abs(stats.maxGapM - expectedGap)
            let errMean = abs(stats.meanGapM - expectedGap)
            let maxErr = max(errMean, max(errMin, errMax))
            let passed = maxErr <= maxGapErrorM
            result.seamChecks.add SeamAuditEntry(
              panelA: nameA,
              panelB: nameB,
              curveName: bA.curveName,
              expectedGapM: expectedGap,
              minGapM: stats.minGapM,
              maxGapM: stats.maxGapM,
              meanGapM: stats.meanGapM,
              maxErrorM: maxErr,
              passed: passed,
            )
            if not passed:
              result.errors.add "Seam `" & bA.curveName & "` between `" & nameA & "` and `" & nameB &
                "` gap error " & $(maxErr * 1000'f32) & " mm exceeds limit " & $(maxGapErrorM * 1000'f32) &
                " mm (expected " & $(expectedGap * 1000'f32) & " mm, measured [" &
                $(stats.minGapM * 1000'f32) & ", " & $(stats.maxGapM * 1000'f32) & "] mm)"
            break

  result.ok = result.errors.len == 0

# ---------------------------------------------------------------------------
# Compile-Time Checked `surfaceNetwork` Macro DSL
# ---------------------------------------------------------------------------

proc lowerPointExpr(n: NimNode): NimNode {.compileTime.} =
  ## Accept `(x, y, z)` tuple literals, `[x, y, z]` array literals, or arbitrary `Vec3`/`Vec3f` expressions.
  if n.kind in {nnkTupleConstr, nnkPar} and n.len == 3:
    let x = n[0]; let y = n[1]; let z = n[2]
    return quote do:
      [float32(`x`), float32(`y`), float32(`z`)]
  if n.kind == nnkBracket and n.len == 3:
    let x = n[0]; let y = n[1]; let z = n[2]
    return quote do:
      [float32(`x`), float32(`y`), float32(`z`)]
  return quote do:
    toSnlVec3(`n`)

proc lowerCurveExpr(expr: NimNode, netSym: NimNode,
                    declaredCurves: HashSet[string]): NimNode {.compileTime.} =
  if expr.kind in {nnkCall, nnkCommand} and expr.len >= 2 and expr[0].kind == nnkIdent:
    let kind = expr[0].strVal
    case kind
    of "bezier":
      if expr.len != 5:
        error("`bezier` requires exactly 4 control points: bezier(p0, p1, p2, p3)", expr)
      let p0 = lowerPointExpr(expr[1])
      let p1 = lowerPointExpr(expr[2])
      let p2 = lowerPointExpr(expr[3])
      let p3 = lowerPointExpr(expr[4])
      return quote do:
        bezierCurve(`p0`, `p1`, `p2`, `p3`)
    of "catmullRom", "spline":
      if expr.len < 3:
        error("`" & kind & "` requires at least 2 control points", expr)
      var ptsBracket = newNimNode(nnkBracket)
      var tensionNode: NimNode = newLit(0.5'f32)
      for i in 1 ..< expr.len:
        if expr[i].kind == nnkExprEqExpr and expr[i][0].kind == nnkIdent and expr[i][0].strVal == "tension":
          tensionNode = expr[i][1]
        else:
          ptsBracket.add lowerPointExpr(expr[i])
      if ptsBracket.len < 2:
        error("`" & kind & "` requires at least 2 control points", expr)
      return quote do:
        catmullRomCurve(`ptsBracket`, tension = float32(`tensionNode`))
    of "polyline":
      if expr.len < 3:
        error("`polyline` requires at least 2 control points", expr)
      var ptsBracket = newNimNode(nnkBracket)
      for i in 1 ..< expr.len:
        ptsBracket.add lowerPointExpr(expr[i])
      return quote do:
        polylineCurve(`ptsBracket`)
    of "subCurve":
      if expr.len != 4:
        error("`subCurve` expects subCurve(curveName, t0, t1)", expr)
      let src =
        if expr[1].kind == nnkIdent and expr[1].strVal in declaredCurves:
          let lit = newLit(expr[1].strVal)
          quote do: getCurve(`netSym`, `lit`)
        else:
          lowerCurveExpr(expr[1], netSym, declaredCurves)
      let t0 = expr[2]; let t1 = expr[3]
      return quote do:
        subCurve(`src`, float32(`t0`), float32(`t1`))
    of "reverse":
      if expr.len != 2:
        error("`reverse` expects reverse(curveName)", expr)
      let src =
        if expr[1].kind == nnkIdent and expr[1].strVal in declaredCurves:
          let lit = newLit(expr[1].strVal)
          quote do: getCurve(`netSym`, `lit`)
        else:
          lowerCurveExpr(expr[1], netSym, declaredCurves)
      return quote do:
        reverseCurve(`src`)
    of "mirrorX":
      if expr.len != 2:
        error("`mirrorX` expects mirrorX(curveName)", expr)
      let src =
        if expr[1].kind == nnkIdent and expr[1].strVal in declaredCurves:
          let lit = newLit(expr[1].strVal)
          quote do: getCurve(`netSym`, `lit`)
        else:
          lowerCurveExpr(expr[1], netSym, declaredCurves)
      return quote do:
        mirrorCurveX(`src`)
    else:
      return expr
  return expr

proc parseNameNode(n: NimNode, what: string): string {.compileTime.} =
  case n.kind
  of nnkIdent: n.strVal
  of nnkStrLit: n.strVal
  else:
    error("Expected identifier or string literal for " & what, n)

proc checkStaticRange(rng: NimNode, label: string): tuple[lo, hi: NimNode] {.compileTime.} =
  if rng.kind != nnkInfix or rng.len != 3 or not eqIdent(rng[0], ".."):
    error("Expected `lo..hi` range for " & label, rng)
  (rng[1], rng[2])

macro surfaceNetwork*(netName: string, body: untyped): SurfaceNetwork =
  ## Compile-time checked declarative DSL for multi-panel compound-curved surface networks.
  ## Validates curve references, panel references, unique names, and UV bounds at compile time,
  ## lowering directly to zero-overhead `SurfaceNetwork` construction calls.
  let netSym = genSym(nskLet, "net")
  var stmts = newStmtList()
  stmts.add quote do:
    let `netSym` = newSurfaceNetwork(`netName`)

  var declaredCurves = initHashSet[string]()
  var declaredPanels = initHashSet[string]()
  var declaredRecesses = initHashSet[string]()

  for stmt in body:
    if stmt.kind notin {nnkCall, nnkCommand} or stmt.len < 2 or stmt[0].kind != nnkIdent:
      error("Expected `curve`, `panel`, or `recess` directive inside `surfaceNetwork`", stmt)
    let kw = stmt[0].strVal
    case kw
    of "curve":
      if stmt.len != 3:
        error("Expected `curve <name>, <bezier|catmullRom|polyline|subCurve|reverse|mirrorX|expr>`", stmt)
      let cName = parseNameNode(stmt[1], "curve name")
      if declaredCurves.containsOrIncl(cName):
        error("Duplicate curve `" & cName & "` in surfaceNetwork", stmt[1])
      let cExpr = lowerCurveExpr(stmt[2], netSym, declaredCurves)
      let cLit = newLit(cName)
      stmts.add quote do:
        addCurve(`netSym`, `cLit`, `cExpr`)

    of "panel":
      if stmt.len != 3 or stmt[2].kind != nnkStmtList:
        error("Expected `panel <name>:` followed by an indented block", stmt)
      let pName = parseNameNode(stmt[1], "panel name")
      if declaredPanels.containsOrIncl(pName):
        error("Duplicate panel `" & pName & "` in surfaceNetwork", stmt[1])

      var hasBounds = false
      var cNames: array[4, string]
      var gridU: NimNode = newLit(8)
      var gridV: NimNode = newLit(8)
      var gapM: NimNode = newLit(0.004'f32)
      var flangeM: NimNode = newLit(0.014'f32)
      var subdivN: NimNode = newLit(2)
      var mirrorXNode: NimNode = newLit(false)
      var flipNormalNode: NimNode = newLit(false)
      var rimCreaseNode: NimNode = newLit(4.0'f32)
      var fitSubdivNode: NimNode = newLit(true)
      var gapEdgesNode: NimNode = quote do: {peU0, peU1, peV0, peV1}
      var flangeEdgesNode: NimNode = quote do: {peU0, peU1, peV0, peV1}

      for prop in stmt[2]:
        if prop.kind notin {nnkCall, nnkCommand} or prop.len < 2 or prop[0].kind != nnkIdent:
          error("Invalid directive inside `panel " & pName & "`", prop)
        let pk = prop[0].strVal
        case pk
        of "bounds":
          if prop.len != 5:
            error("`bounds` requires 4 curve names: bounds cU0, cU1, cV0, cV1", prop)
          hasBounds = true
          for k in 0 .. 3:
            let cn = parseNameNode(prop[k + 1], "boundary curve name")
            if cn notin declaredCurves:
              error("Unknown curve `" & cn & "` referenced in panel `" & pName & "` bounds", prop[k + 1])
            cNames[k] = cn
        of "grid":
          if prop.len != 3:
            error("`grid` expects `grid nU, nV`", prop)
          gridU = prop[1]
          gridV = prop[2]
        of "gap":
          if prop.len != 2: error("`gap` expects a single float value in metres", prop)
          gapM = prop[1]
        of "flange":
          if prop.len != 2: error("`flange` expects a single float value in metres", prop)
          flangeM = prop[1]
        of "subdiv":
          if prop.len != 2: error("`subdiv` expects an integer in 0..4", prop)
          subdivN = prop[1]
        of "mirrorX":
          if prop.len != 2: error("`mirrorX` expects a boolean", prop)
          mirrorXNode = prop[1]
        of "flipNormal":
          if prop.len != 2: error("`flipNormal` expects a boolean", prop)
          flipNormalNode = prop[1]
        of "rimCrease":
          if prop.len != 2: error("`rimCrease` expects a float sharpness", prop)
          rimCreaseNode = prop[1]
        of "fitSubdiv":
          if prop.len != 2: error("`fitSubdiv` expects a boolean", prop)
          fitSubdivNode = prop[1]
        of "gapEdges":
          if prop.len != 2: error("`gapEdges` expects a `set[PanelEdge]`", prop)
          gapEdgesNode = prop[1]
        of "flangeEdges":
          if prop.len != 2: error("`flangeEdges` expects a `set[PanelEdge]`", prop)
          flangeEdgesNode = prop[1]
        else:
          error("Unknown panel option `" & pk & "` in panel `" & pName & "`", prop)

      if not hasBounds:
        error("Panel `" & pName & "` requires `bounds cU0, cU1, cV0, cV1`", stmt)

      let pLit = newLit(pName)
      let b0 = newLit(cNames[0]); let b1 = newLit(cNames[1])
      let b2 = newLit(cNames[2]); let b3 = newLit(cNames[3])
      stmts.add quote do:
        addPanel(
          `netSym`, `pLit`, `b0`, `b1`, `b2`, `b3`,
          gridU = int(`gridU`),
          gridV = int(`gridV`),
          gapM = float32(`gapM`),
          flangeDepthM = float32(`flangeM`),
          subdiv = int(`subdivN`),
          mirrorX = bool(`mirrorXNode`),
          flipNormal = bool(`flipNormalNode`),
          rimCrease = float32(`rimCreaseNode`),
          fitSubdiv = bool(`fitSubdivNode`),
          gapEdges = `gapEdgesNode`,
          flangeEdges = `flangeEdgesNode`,
        )

    of "recess":
      if stmt.len != 3 or stmt[2].kind != nnkStmtList:
        error("Expected `recess <name>:` followed by an indented block", stmt)
      let rName = parseNameNode(stmt[1], "recess name")
      if declaredRecesses.containsOrIncl(rName):
        error("Duplicate recess `" & rName & "` in surfaceNetwork", stmt[1])

      var targetPanel = ""
      var hasUv = false
      var hasDepth = false
      var u0Node, u1Node, v0Node, v1Node, depthNode: NimNode
      var rimCreaseNode: NimNode = newLit(4.0'f32)
      var floorCreaseNode: NimNode = newLit(3.0'f32)
      var insetNode: NimNode = newLit(0.0'f32)
      var openBottomNode: NimNode = newLit(false)

      for prop in stmt[2]:
        if prop.kind notin {nnkCall, nnkCommand} or prop.len < 2 or prop[0].kind != nnkIdent:
          error("Invalid directive inside `recess " & rName & "`", prop)
        let pk = prop[0].strVal
        case pk
        of "on":
          if prop.len != 2: error("`on` expects a panel name", prop)
          targetPanel = parseNameNode(prop[1], "target panel name")
          if targetPanel notin declaredPanels:
            error("Recess `" & rName & "` targets undeclared panel `" & targetPanel & "`", prop[1])
        of "uv":
          if prop.len != 3: error("`uv` expects `uv u0..u1, v0..v1`", prop)
          (u0Node, u1Node) = checkStaticRange(prop[1], "recess U range")
          (v0Node, v1Node) = checkStaticRange(prop[2], "recess V range")
          hasUv = true
        of "depth":
          if prop.len != 2: error("`depth` expects a float depth in metres", prop)
          depthNode = prop[1]
          hasDepth = true
        of "rimCrease":
          if prop.len != 2: error("`rimCrease` expects a float sharpness", prop)
          rimCreaseNode = prop[1]
        of "floorCrease":
          if prop.len != 2: error("`floorCrease` expects a float sharpness", prop)
          floorCreaseNode = prop[1]
        of "inset":
          if prop.len != 2: error("`inset` expects a float ratio in [0, 0.45)", prop)
          insetNode = prop[1]
        of "openBottom":
          if prop.len != 2: error("`openBottom` expects a boolean", prop)
          openBottomNode = prop[1]
        else:
          error("Unknown recess option `" & pk & "` in recess `" & rName & "`", prop)

      if targetPanel.len == 0:
        error("Recess `" & rName & "` requires `on <panelName>`", stmt)
      if not hasUv:
        error("Recess `" & rName & "` requires `uv u0..u1, v0..v1`", stmt)
      if not hasDepth:
        error("Recess `" & rName & "` requires `depth <metres>`", stmt)

      let rLit = newLit(rName)
      let tpLit = newLit(targetPanel)
      stmts.add quote do:
        addRecess(
          `netSym`, `rLit`, `tpLit`,
          u0 = float32(`u0Node`),
          u1 = float32(`u1Node`),
          v0 = float32(`v0Node`),
          v1 = float32(`v1Node`),
          depthM = float32(`depthNode`),
          rimCrease = float32(`rimCreaseNode`),
          floorCrease = float32(`floorCreaseNode`),
          insetRatio = float32(`insetNode`),
          openBottom = bool(`openBottomNode`),
        )

    else:
      error("Unknown surfaceNetwork directive `" & kw & "` (expected `curve`, `panel`, or `recess`)", stmt)

  result = quote do:
    block:
      `stmts`
      `netSym`

# ---------------------------------------------------------------------------
# General-Purpose Single-Contract Trimmed-Aperture & Arch Flank Helpers
# ---------------------------------------------------------------------------

type
  ApertureResult* = object
    ## Complete single-contract trimmed opening assembly cut out of one analytic surface:
    ## - `skinMeshes`: 4 exact surrounding trimmed skin patches sharing the aperture rim
    ## - `returnWalls`: 4 recessed depth return walls descending from the exact rim
    ## - `backingMesh`: recessed interior floor closing the cavity bottom
    ## - `coverLensMesh`: flush-rimmed, smoothly domed transparent/protective cover lens
    ## - `gasketMesh`: continuous perimeter seal swept along the exact opening rim
    ## - `interiorFrame`: right-handed `Pose` centered on the backing floor (`+Y` = outward normal)
    skinMeshes*: seq[Mesh]
    returnWalls*: seq[Mesh]
    backingMesh*: Mesh
    coverLensMesh*: Mesh
    gasketMesh*: Mesh
    interiorFrame*: Pose

proc bodySkin*(nu, nv: int, surface: proc(u, v: float32): Vec3, reverse = false): Mesh =
  ## Rest-space `varying`-locked parametric skin with clean outward winding.
  ## Set `reverse = true` when mirroring a patch so triangle winding stays outward.
  result = patch(nu, nv, proc(u, v: float32): Point[Local] =
    let p = surface(if reverse: 1'f32 - u else: u, v)
    localPoint(p[0], p[1], p[2]))
  result.varying = newSeq[Vec3](result.vertices.len)
  for i, p in result.vertices:
    result.varying[i] = p.rawVec3
  result.validate()

proc evalSurfaceFrame(surface: proc(u, v: float32): Vec3, u, v: float32,
                      flipNormal: bool): tuple[pos, tU, tV, normal: Vec3] =
  let eps = 1e-4'f32
  let u0 = clamp(u - eps, 0'f32, 1'f32)
  let u1 = clamp(u + eps, 0'f32, 1'f32)
  let v0 = clamp(v - eps, 0'f32, 1'f32)
  let v1 = clamp(v + eps, 0'f32, 1'f32)
  let width_u = max(u1 - u0, 1e-6'f32)
  let width_v = max(v1 - v0, 1e-6'f32)
  let pos = surface(u, v)
  let dU = (surface(u1, v) - surface(u0, v)) * (1'f32 / width_u)
  let dV = (surface(u, v1) - surface(u, v0)) * (1'f32 / width_v)
  let rawN = cross(dU, dV)
  var n = if length(rawN) > 1e-9'f32: unit(rawN) else: vec3(0'f32, 1'f32, 0'f32)
  if flipNormal:
    n = n * -1'f32
  let tU = if length(dU) > 1e-9'f32: unit(dU) else: vec3(1'f32, 0'f32, 0'f32)
  let tV = if length(dV) > 1e-9'f32: unit(dV) else: unit(cross(n, tU))
  (pos, tU, tV, n)

proc trimmedOpeningPatch*(
    surface: proc(u, v: float32): Vec3,
    outerBound: proc(t: float32): tuple[u, v: float32],
    apertureBound: proc(t: float32): tuple[u, v: float32],
    depthM = 0.06'f32,
    domeM = 0.008'f32,
    gasketRadiusM = 0.004'f32,
    segsU = 12,
    segsV = 8,
    flipNormal = false,
): ApertureResult =
  ## Cut an exact analytic opening out of a single parametric `surface(u, v)` without
  ## SubD warping or decoupled `moveBy` pods.
  ##
  ## `outerBound(t)` and `apertureBound(t)` parameterize matching closed loops in `(u, v)`
  ## over `t in [0, 1]`. Returns 4 trimmed surrounding skin patches, 4 recessed depth return
  ## walls, a recessed cavity backing floor, a flush-rimmed domed cover lens, a continuous
  ## perimeter gasket, and an orthonormal `interiorFrame` centered on the recessed floor.
  if segsU < 2 or segsV < 2:
    raise newException(ValueError, "trimmedOpeningPatch requires segsU >= 2 and segsV >= 2")
  if not isFinite(depthM) or depthM <= 0'f32:
    raise newException(ValueError, "trimmedOpeningPatch requires positive finite depthM")
  if not isFinite(domeM):
    raise newException(ValueError, "trimmedOpeningPatch requires finite domeM")
  if not isFinite(gasketRadiusM) or gasketRadiusM <= 0'f32:
    raise newException(ValueError, "trimmedOpeningPatch requires positive finite gasketRadiusM")

  template normLoopT(t: float32): float32 =
    let tc = clamp(t, 0'f32, 1'f32)
    if tc >= 1'f32 - 1e-6'f32: 0'f32 else: tc

  # Compute aperture UV centroid and signed 2D winding orientation (CCW vs CW in UV space).
  let totalPerimeter = 4 * segsU
  var apLoop = newSeq[tuple[u, v: float32]](totalPerimeter)
  var uSum = 0'f64
  var vSum = 0'f64
  for i in 0 ..< totalPerimeter:
    let t = float32(i) / float32(totalPerimeter)
    apLoop[i] = apertureBound(t)
    uSum += float64(apLoop[i].u)
    vSum += float64(apLoop[i].v)
  let uCenter = float32(uSum / float64(totalPerimeter))
  let vCenter = float32(vSum / float64(totalPerimeter))

  var signedArea2 = 0'f64
  for i in 0 ..< totalPerimeter:
    let a = apLoop[i]
    let b = apLoop[(i + 1) mod totalPerimeter]
    signedArea2 += float64(a.u) * float64(b.v) - float64(b.u) * float64(a.v)
  let ccw = signedArea2 >= 0'f64
  let revSkin = ccw xor flipNormal
  let revWall = (not ccw) xor flipNormal

  # 1. Four exact trimmed surrounding skin patches (outer loop -> aperture loop)
  result.skinMeshes = newSeqOfCap[Mesh](4)
  for q in 0 .. 3:
    let qBase = float32(q) * 0.25'f32
    let skin = bodySkin(segsU, segsV, proc(su, sv: float32): Vec3 =
      let t = normLoopT(qBase + su * 0.25'f32)
      let uvIn = apertureBound(t)
      let uvOut = outerBound(t)
      let u = uvIn.u + (uvOut.u - uvIn.u) * sv
      let v = uvIn.v + (uvOut.v - uvIn.v) * sv
      surface(u, v),
      reverse = revSkin)
    result.skinMeshes.add skin

  # 2. Four recessed depth return walls descending along -normal from the exact rim
  let wallRows = max(2, segsV div 2)
  result.returnWalls = newSeqOfCap[Mesh](4)
  for q in 0 .. 3:
    let qBase = float32(q) * 0.25'f32
    let wall = bodySkin(segsU, wallRows, proc(su, sv: float32): Vec3 =
      let t = normLoopT(qBase + su * 0.25'f32)
      let uvIn = apertureBound(t)
      let fr = evalSurfaceFrame(surface, uvIn.u, uvIn.v, flipNormal)
      fr.pos - fr.normal * (sv * depthM),
      reverse = revWall)
    result.returnWalls.add wall

  # 3. Recessed backing mesh & flush-rimmed domed cover lens (polar UV grids sharing exact rim)
  let radialRings = max(2, segsV)
  proc buildPolarCap(isCover: bool): Mesh =
    result = patch(totalPerimeter, radialRings, proc(su, sv: float32): Point[Local] =
      let t = normLoopT(if revSkin: 1'f32 - su else: su)
      let uvIn = apertureBound(t)
      let u = uCenter + (uvIn.u - uCenter) * sv
      let v = vCenter + (uvIn.v - vCenter) * sv
      let fr = evalSurfaceFrame(surface, u, v, flipNormal)
      let p =
        if isCover:
          let dome = domeM * (1'f32 - sv * sv)
          fr.pos + fr.normal * dome
        else:
          fr.pos - fr.normal * depthM
      localPoint(p[0], p[1], p[2]),
      wrapU = true)
    result.varying = newSeq[Vec3](result.vertices.len)
    for i, p in result.vertices:
      result.varying[i] = p.rawVec3
    result.validate()

  result.backingMesh = buildPolarCap(isCover = false)
  result.coverLensMesh = buildPolarCap(isCover = true)

  # 4. Continuous perimeter gasket swept along the exact opening boundary
  let gasketSteps = max(24, totalPerimeter)
  let gasketPath: Curve = proc(t: float32): Point[Local] =
    let uvIn = apertureBound(normLoopT(t))
    let p = surface(uvIn.u, uvIn.v)
    localPoint(p[0], p[1], p[2])
  result.gasketMesh = sweep(gasketPath, gasketRadiusM, steps = gasketSteps, sides = 8)
  result.gasketMesh.varying = newSeq[Vec3](result.gasketMesh.vertices.len)
  for i, p in result.gasketMesh.vertices:
    result.gasketMesh.varying[i] = p.rawVec3
  result.gasketMesh.validate()

  # 5. Orthonormal interior mount frame centered on the recessed backing floor
  let centerFr = evalSurfaceFrame(surface, uCenter, vCenter, flipNormal)
  let floorPos = centerFr.pos - centerFr.normal * depthM
  result.interiorFrame = frameToPose(SurfaceFrame(
    pos: toSnlVec3(floorPos),
    tangentU: toSnlVec3(centerFr.tU),
    tangentV: toSnlVec3(centerFr.tV),
    normal: toSnlVec3(centerFr.normal),
  ))

proc circularArchFlank*(
    archCenter: Vec3,
    archRadius: float32,
    startAngle, endAngle: float32,
    outerCurve: proc(t: float32): Vec3,
    returnDepthM = 0.025'f32,
    segsT = 24,
    segsV = 6,
    flipNormal = false,
): tuple[flank: Mesh, returnLip: Mesh] =
  ## General-purpose curved arch-to-curve flank skin + recessed inner return lip for
  ## wheel wells, tunnel portals, portholes, and arched bays.
  ##
  ## Automatically detects the arch plane (XY, YZ, or XZ) from `outerCurve` and aligns
  ## the arch sweep so `flank` connects untwisted from the circular arch (`v = 0`) to
  ## `outerCurve(t)` (`v = 1`), with `returnLip` descending cleanly by `returnDepthM`
  ## along the inward flank normal from the exact arch rim.
  if not isFinite(archCenter) or not isFinite(archRadius) or archRadius <= 0'f32:
    raise newException(ValueError, "circularArchFlank requires finite archCenter and positive archRadius")
  if not isFinite(startAngle) or not isFinite(endAngle) or abs(endAngle - startAngle) < 1e-4'f32:
    raise newException(ValueError, "circularArchFlank requires distinct finite startAngle and endAngle")
  if not isFinite(returnDepthM) or returnDepthM <= 0'f32:
    raise newException(ValueError, "circularArchFlank requires positive finite returnDepthM")
  if segsT < 3 or segsV < 2:
    raise newException(ValueError, "circularArchFlank requires segsT >= 3 and segsV >= 2")

  # Detect arch plane from outerCurve extent (smallest axis span = plane normal axis).
  var oMin = vec3(Inf.float32, Inf.float32, Inf.float32)
  var oMax = vec3(-Inf.float32, -Inf.float32, -Inf.float32)
  for k in 0 .. 4:
    let p = outerCurve(float32(k) * 0.25'f32)
    for axis in 0 .. 2:
      oMin[axis] = min(oMin[axis], p[axis])
      oMax[axis] = max(oMax[axis], p[axis])
  let spanX = oMax[0] - oMin[0]
  let spanY = oMax[1] - oMin[1]
  let spanZ = oMax[2] - oMin[2]

  var e1, e2, outHint: Vec3
  if spanZ <= spanX and spanZ <= spanY:
    # XY arch (e.g. tunnel portal, bulkhead arch, wall bay)
    e1 = vec3(1'f32, 0'f32, 0'f32)
    e2 = vec3(0'f32, 1'f32, 0'f32)
    outHint = vec3(0'f32, 0'f32, 1'f32)
  elif spanX <= spanY and spanX <= spanZ:
    # YZ arch (e.g. vehicle wheel well / side flank)
    e1 = vec3(0'f32, 0'f32, 1'f32)
    e2 = vec3(0'f32, 1'f32, 0'f32)
    outHint = vec3(if archCenter[0] < 0'f32: -1'f32 else: 1'f32, 0'f32, 0'f32)
  else:
    # XZ arch (e.g. deck porthole / roof hatch)
    e1 = vec3(1'f32, 0'f32, 0'f32)
    e2 = vec3(0'f32, 0'f32, 1'f32)
    outHint = vec3(0'f32, 1'f32, 0'f32)

  # Choose +e1 vs -e1 to match outerCurve traversal direction without bowtie twisting.
  var distPos = 0'f32
  var distNeg = 0'f32
  for k in 0 .. 4:
    let t = float32(k) * 0.25'f32
    let a = startAngle + (endAngle - startAngle) * t
    let op = outerCurve(t)
    let pPos = archCenter + e1 * (archRadius * cos(a)) + e2 * (archRadius * sin(a))
    let pNeg = archCenter - e1 * (archRadius * cos(a)) + e2 * (archRadius * sin(a))
    distPos += length(pPos - op)
    distNeg += length(pNeg - op)
  if distNeg < distPos:
    e1 = e1 * -1'f32

  if flipNormal:
    outHint = outHint * -1'f32

  proc archRim(t: float32): Vec3 =
    let a = startAngle + (endAngle - startAngle) * clamp(t, 0'f32, 1'f32)
    archCenter + e1 * (archRadius * cos(a)) + e2 * (archRadius * sin(a))

  proc evalFlank(t, v: float32): Vec3 =
    let p0 = archRim(t)
    let p1 = outerCurve(clamp(t, 0'f32, 1'f32))
    p0 + (p1 - p0) * clamp(v, 0'f32, 1'f32)

  # Determine outward winding orientation at midpoint of the flank.
  let tStep = 1e-3'f32
  let tMid = 0.5'f32
  let dT = evalFlank(min(1'f32, tMid + tStep), 0.5'f32) - evalFlank(max(0'f32, tMid - tStep), 0.5'f32)
  let dV = evalFlank(tMid, 1'f32) - evalFlank(tMid, 0'f32)
  let midN = cross(dT, dV)
  let revFlank = dot(midN, outHint) < 0'f32

  result.flank = bodySkin(segsT, segsV, evalFlank, reverse = revFlank)

  # Orient return lip inward along -outHint from the exact arch rim, with normals pointing
  # radially inward toward archCenter.
  let lipDir = unit(outHint) * -returnDepthM
  let lipMidRim = archRim(tMid)
  let lipMidDT = archRim(min(1'f32, tMid + tStep)) - archRim(max(0'f32, tMid - tStep))
  let lipN = cross(lipMidDT, lipDir)
  let toCenter = archCenter - lipMidRim
  let revLip = dot(lipN, toCenter) < 0'f32

  let lipRows = max(2, segsV div 2)
  result.returnLip = bodySkin(segsT, lipRows, proc(t, d: float32): Vec3 =
    archRim(t) + lipDir * clamp(d, 0'f32, 1'f32),
    reverse = revLip)
