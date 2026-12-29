## Mid-Level Composable Architectural & Sculptural Combinators (`sculpt/ornament_ops`).
##
## Elevates recurring placement, framing, and masonry patterns out of one-off
## imperative procs into orthogonal, reusable building blocks:
## - `stampAlong` / `stampRing` / `stampArch` / `stampPlanarCurve`: generic motif
##   distribution combinators powered by `cg/modeling_ornament_layout_nim`.
## - `addPanelFrame`: universal 4-sided moulded panel primitive unifying doors,
##   mirrors, picture frames, wainscoting, boiserie walls, cabinets, and ceiling coffers.
## - `addMasonryField`: general multi-opening clipped 3D chiseled stone/brick wall builder.
## - `addCofferedCeiling`: classical coffered ceiling composed purely from `addPanelFrame`.
## - `sweepRib3DMesh`, `addGroinVault`, `addRibbedDome`: structural 3D vaulted architecture
##   combinators powered by `computeGroinVaultRibs` and `computeDomeRibMeridians`.
## - `flutedBalusterMesh`, `turnedTableLegMesh`, `addBalustrade`, `addTurnedBistroTable`:
##   turned classical woodwork/stonework balusters, balustrades, and salon furniture primitives.
## - `creaseNormals`, `addClassicalPedestal`, `addInlaidMarbleFloor`, `addMullionedArchWindow`:
##   crisp architectural normal-splitting and grounding micro-architecture combinators.
import std/math
import ./[api, forms, architecture, carving]
import ../../cg/modeling_moulding_profile_nim/src/moulding_profile_lib as mp
import ../../cg/modeling_ornament_layout_nim/src/ornament_layout_lib as ol
export api, forms, architecture, carving,
       ol.StampFrame, ol.WallOpening, ol.WallOpeningKind,
       ol.RibKind, ol.RibArc3D, ol.BalustradeLayout

proc creaseNormals*(mesh: Mesh, creaseAngleDeg = 38.0'f32): Mesh =
  ## Splits vertex normals cleanly along edges sharper than `creaseAngleDeg` via
  ## `cg/modeling_moulding_profile_nim.creaseSplitMesh`, eliminating soft "clay" normal
  ## bleed across architectural fillets, flute arrises, lathe collars, and bevelled edges.
  mesh.validate()
  var raw: mp.RawMesh
  raw.vertices = newSeq[mp.Vec3f](mesh.vertices.len)
  raw.normals = newSeq[mp.Vec3f](mesh.normals.len)
  raw.uv = mesh.uv
  raw.triangles = mesh.triangles
  for i, v in mesh.vertices:
    let rv = v.rawVec3
    raw.vertices[i] = [rv[0], rv[1], rv[2]]
  for i, n in mesh.normals:
    let rn = n.rawVec3
    raw.normals[i] = [rn[0], rn[1], rn[2]]
  result = toSculptMesh(mp.creaseSplitMesh(raw, creaseAngleDeg))

type
  StampEmitter* = proc(art: var Sculpture, slot: Mount, frame: ol.StampFrame) {.closure.}

  PanelFrameSpec* = object
    width*, height*: float32
    profile*: MouldingProfile
    frameFinish*: Finish
    coreFinish*: Finish
    accentFinish*: Finish
    hasCore*: bool          ## Emit an inner core slab/mirror/raised tablet.
    raisedCore*: bool       ## True = bevelled raised wood/stone tablet; false = flush mirror/glass pane.
    coreDepth*: float32     ## Depth of core slab/tablet (default 0.036 m).
    coreBevel*: float32     ## Edge bevel for raised core tablet (default 0.014 m).
    frameInset*: float32    ## Inset margin from outer panel bounds to inner core (default 0.055 m).
    zOffset*: float32       ## Forward Z offset for moulding sweep (default 0.012 m).
    cornerRosettes*: bool   ## Place carved rosettes at panel corners.
    topRosettesOnly*: bool  ## If cornerRosettes=true, place only on top two corners.
    rosetteRadius*: float32 ## Radius of corner rosettes (default 0.042 m).
    crestShell*: bool       ## Crown top edge with fluted Baroque scallop shell.
    crestVolutes*: bool     ## Flank crest shell with paired logarithmic-spiral volutes.
    crestAcanthus*: bool    ## Flank crest volutes with sweeping 3D acanthus leaves.
    crestScale*: float32    ## Uniform scale multiplier for crest ornament (default 1.0).

# ---------------------------------------------------------------------------
# 1. Generic Path, Ring, Arch & Curve Ornament Stampers
# ---------------------------------------------------------------------------
proc stampAlong*(art: var Sculpture, site: Mount, prefix: string,
                 p0, p1: Vec3, pitch: float32,
                 upDir = vec3(0, 1, 0), minCount = 1, margin = 0.0'f32,
                 emit: StampEmitter) =
  ## Distributes any sculptural motif along segment `p0 -> p1` with outward-aligned frames.
  let frames = ol.computeLineFrames([p0[0], p0[1], p0[2]], [p1[0], p1[1], p1[2]],
                                    pitch, [upDir[0], upDir[1], upDir[2]], minCount, margin)
  for f in frames:
    let slot = site.child(prefix & "_" & $f.index,
                          moveBy(f.pos[0], f.pos[1], f.pos[2]) * yaw(radians(f.angleRad)))
    emit(art, slot, f)

proc stampRing*(art: var Sculpture, site: Mount, prefix: string,
                radius: float32, count: int, yOffset = 0.0'f32, phaseRad = 0.0'f32,
                emit: StampEmitter) =
  ## Distributes any sculptural motif radially around a horizontal XZ ring (capitals, urns, domes).
  let frames = ol.computeRingFrames(radius, count, yOffset, phaseRad)
  for f in frames:
    let slot = site.child(prefix & "_" & $f.index,
                          moveBy(f.pos[0], f.pos[1], f.pos[2]) * yaw(radians(f.angleRad)))
    emit(art, slot, f)

proc stampPlanarCurve*(art: var Sculpture, site: Mount, prefix: string,
                       pts, nrms: openArray[array[2, float32]], count: int,
                       zOffset = 0.0'f32, emit: StampEmitter) =
  ## Distributes any motif arc-length-uniformly along an arbitrary planar XY curve.
  var rPts = newSeq[ol.Vec2f](pts.len)
  var rNrms = newSeq[ol.Vec2f](nrms.len)
  for i in 0..<pts.len:
    rPts[i] = [pts[i][0], pts[i][1]]
    rNrms[i] = [nrms[i][0], nrms[i][1]]
  let frames = ol.computePlanarCurveFrames(rPts, rNrms, count)
  for f in frames:
    let slot = site.child(prefix & "_" & $f.index,
                          moveBy(f.pos[0], f.pos[1], zOffset) * roll(radians(f.angleRad)))
    emit(art, slot, f)

proc stampArch*(art: var Sculpture, site: Mount, prefix: string,
                span, rise: float32, archKind = akSemicircular,
                pitch = 0.09'f32, zOffset = 0.0'f32, emit: StampEmitter) =
  ## Distributes any sculptural motif radially around a semicircular, segmental, or pointed arch.
  let approxLen = float32(PI) * (span * 0.5'f32 + rise) * 0.52'f32
  let count = max(5, int(round(approxLen / max(pitch, 0.01'f32))))
  let curve = sampleArchCurve(span, rise, archKind, max(24, count * 2))
  stampPlanarCurve(art, site, prefix, curve.pts, curve.nrms, count, zOffset, emit)

# ---------------------------------------------------------------------------
# 2. Universal Framed Panel Primitive (`addPanelFrame`)
# ---------------------------------------------------------------------------
proc initPanelFrame*(width, height: float32, frameFinish, coreFinish, accentFinish: Finish,
                     profile = bolectionProfile()): PanelFrameSpec =
  PanelFrameSpec(
    width: width, height: height, profile: profile,
    frameFinish: frameFinish, coreFinish: coreFinish, accentFinish: accentFinish,
    hasCore: true, raisedCore: true, coreDepth: 0.036'f32, coreBevel: 0.014'f32,
    frameInset: 0.055'f32, zOffset: 0.012'f32,
    cornerRosettes: false, topRosettesOnly: false, rosetteRadius: 0.042'f32,
    crestShell: false, crestVolutes: false, crestAcanthus: false, crestScale: 1.0'f32
  )

proc addPanelFrame*(art: var Sculpture, site: Mount, spec: PanelFrameSpec) =
  ## Universal framed architectural panel primitive (origin at bottom-center `(0, 0, 0)`):
  ## emits 4-sided classical moulding rails, optional raised bevelled tablet or flush
  ## mirror/glass core, optional corner floral rosettes, and optional Baroque shell+volute crest!
  let hw = spec.width * 0.5'f32
  let h = spec.height
  let z0 = spec.zOffset
  let inset = spec.frameInset

  # Optional recessed mirror/glass pane or raised bevelled wood/stone core tablet
  if spec.hasCore:
    let cw = max(0.06'f32, spec.width - inset * 2.0'f32)
    let ch = max(0.06'f32, h - inset * 2.0'f32)
    let coreMesh =
      if spec.raisedCore:
        blockMesh(vec3(cw, ch, spec.coreDepth), metres(min(spec.coreBevel, spec.coreDepth * 0.42'f32)), 2)
      else:
        blockMesh(vec3(cw, ch, spec.coreDepth))
    art.put(site, "panel_core", coreMesh, spec.coreFinish, moveBy(0'f32, h * 0.5'f32, z0 + spec.coreDepth * 0.25'f32))

  # Four-sided classical moulding frame
  art.put(site, "frame_bot", sweepMouldingMesh(spec.profile, [vec3(-hw, 0'f32, z0), vec3(hw, 0'f32, z0)]), spec.frameFinish)
  art.put(site, "frame_top", sweepMouldingMesh(spec.profile, [vec3(-hw, h - inset, z0), vec3(hw, h - inset, z0)]), spec.frameFinish)
  art.put(site, "frame_L",
          sweepMouldingMesh(spec.profile, [vec3(-hw + inset, 0'f32, z0), vec3(-hw + inset, h, z0)], upDir = vec3(-1, 0, 0)),
          spec.frameFinish)
  art.put(site, "frame_R",
          sweepMouldingMesh(spec.profile, [vec3( hw - inset, h, z0), vec3( hw - inset, 0'f32, z0)], upDir = vec3(1, 0, 0)),
          spec.frameFinish)

  # Optional carved floral corner rosettes
  if spec.cornerRosettes:
    let ros = carvedRosetteMesh(spec.rosetteRadius, spec.rosetteRadius * 0.5'f32, 18)
    let rOff = inset * 0.65'f32
    var pts = @[(-hw + rOff, h - rOff), (hw - rOff, h - rOff)]
    if not spec.topRosettesOnly:
      pts.add (-hw + rOff, rOff)
      pts.add ( hw - rOff, rOff)
    for i, pt in pts:
      art.put(site, "corner_ros_" & $i, ros, spec.accentFinish, moveBy(pt[0], pt[1], z0 + 0.028'f32))

  # Optional Baroque cresting crown (scallop shell + flanking logarithmic volutes + sweeping acanthus!)
  let cs = spec.crestScale
  if spec.crestShell:
    art.put(site, "crest_shell", scallopShellMesh(0.20'f32 * cs, 0.060'f32 * cs, 11, 38, 12),
            spec.accentFinish, moveBy(0'f32, h + 0.01'f32, z0 + 0.028'f32))
  if spec.crestVolutes:
    let vol = ionicVoluteMesh(0.105'f32 * cs, 0.034'f32 * cs, 2.0'f32, 34)
    for sIdx, sgn in [-1'f32, 1'f32]:
      art.put(site, "crest_vol_" & $sIdx, vol, spec.accentFinish,
              moveBy(sgn * 0.23'f32 * cs, h + 0.03'f32 * cs, z0 + 0.032'f32) * stretch(sgn, 1'f32, 1'f32))
  if spec.crestAcanthus:
    let leaf = acanthusLeafMesh(0.24'f32 * cs, 0.11'f32 * cs, 0.050'f32 * cs, 0.020'f32 * cs, 0.014'f32 * cs, 4, 12, 16)
    for sIdx, sgn in [-1'f32, 1'f32]:
      art.put(site, "crest_leaf_" & $sIdx, leaf, spec.accentFinish,
              moveBy(sgn * 0.34'f32 * cs, h + 0.01'f32 * cs, z0 + 0.020'f32) * roll(radians(-sgn * 1.15'f32)))

# ---------------------------------------------------------------------------
# 3. General Multi-Opening Clipped 3D Masonry Field (`addMasonryField`)
# ---------------------------------------------------------------------------
proc addMasonryField*(art: var Sculpture, site: Mount,
                      width, height, wallDepth: float32,
                      courseH = 0.36'f32, blockW = 0.66'f32, mortarGap = 0.011'f32,
                      openings: openArray[ol.WallOpening] = @[],
                      stoneFinish, mortarFinish: Finish,
                      chipAmp = 0.0032'f32, subdivSteps = 2,
                      seed: uint32 = 1'u32, emitBacking = true) =
  ## General 3D beveled, hand-chiseled ashlar/brick masonry wall builder backed by
  ## recessed dark mortar, clipped cleanly around ANY list of rectangular or arched openings!
  if emitBacking and openings.len == 0:
    art.put(site, "mortar_back", blockMesh(vec3(width, height, wallDepth - 0.025'f32)),
            mortarFinish, moveBy(0'f32, height * 0.5'f32, -wallDepth * 0.5'f32 - 0.012'f32))
  let blocks = ol.computeMasonryLayout(width, height, courseH, blockW, mortarGap, openings,
                                       depthJitterAmp = 0.005'f32, minBlockW = 0.08'f32, seed = seed)
  for blk in blocks:
    let bMesh = chiseledStoneBlock(
      vec3(blk.width, blk.height, 0.056'f32),
      bevel = min(0.010'f32, min(blk.width, blk.height) * 0.25'f32),
      chipAmp = chipAmp, subdivSteps = subdivSteps, seed = blk.seed
    )
    art.put(site, "ashlar_" & $blk.blockIdx, bMesh, stoneFinish,
            moveBy(blk.centerX, blk.centerY, -0.016'f32 + blk.depthJitter))

# ---------------------------------------------------------------------------
# 4. Classical Coffered Ceiling (Composed Purely From `addPanelFrame`!)
# ---------------------------------------------------------------------------
proc addCofferedCeiling*(art: var Sculpture, site: Mount,
                         width, depth: float32, cols, rows: int,
                         beamFinish, panelFinish, rosetteFinish: Finish) =
  ## Classical museum coffered ceiling composed purely from our `addPanelFrame` primitive
  ## rotated overhead (`pitch(+PI/2)`) plus deep structural beams and central gilded rosettes!
  let c = max(1, cols); let r = max(1, rows)
  let cellW = width / float32(c)
  let cellD = depth / float32(r)
  let beamW = 0.22'f32
  let beamH = 0.20'f32
  # Ceiling upper deck
  art.put(site, "coffer_deck", blockMesh(vec3(width, 0.08'f32, depth)), panelFinish,
          moveBy(0'f32, beamH + 0.04'f32, 0'f32))
  # Structural longitudinal & transverse coffer beams
  for i in 0..c:
    let x = -width * 0.5'f32 + float32(i) * cellW
    art.put(site, "beam_z_" & $i, blockMesh(vec3(beamW, beamH, depth), metres(0.008'f32), 2),
            beamFinish, moveBy(x, beamH * 0.5'f32, 0'f32))
  for j in 0..r:
    let z = -depth * 0.5'f32 + float32(j) * cellD
    art.put(site, "beam_x_" & $j, blockMesh(vec3(width, beamH, beamW), metres(0.008'f32), 2),
            beamFinish, moveBy(0'f32, beamH * 0.5'f32, z))

  # Recessed moulded panel + central gilded rosette inside EVERY coffer bay!
  let centerRos = carvedRosetteMesh(min(cellW, cellD) * 0.14'f32, 0.042'f32, 22)
  for j in 0..<r:
    for i in 0..<c:
      let cx = -width * 0.5'f32 + (float32(i) + 0.5'f32) * cellW
      let cz = -depth * 0.5'f32 + (float32(j) + 0.5'f32) * cellD
      let cofW = max(0.30'f32, cellW - beamW)
      let cofD = max(0.30'f32, cellD - beamW)
      var pSpec = initPanelFrame(cofW, cofD, beamFinish, panelFinish, rosetteFinish, bolectionProfile())
      pSpec.hasCore = false
      pSpec.zOffset = 0.0'f32
      let baySite = site.child("coffer_" & $i & "_" & $j,
                               moveBy(cx, beamH - 0.02'f32, cz - cofD * 0.5'f32) * pitch(radians(float32(PI) * 0.5'f32)))
      art.addPanelFrame(baySite, pSpec)
      art.put(site, "coffer_ros_" & $i & "_" & $j, centerRos, rosetteFinish,
              moveBy(cx, beamH - 0.015'f32, cz) * pitch(radians(float32(PI) * 0.5'f32)))

# ---------------------------------------------------------------------------
# 5. Structural 3D Molded Vault Ribs, Groin Vaults & Ribbed Cupola Domes
# ---------------------------------------------------------------------------
proc sweepRib3DMesh*(rib: ol.RibArc3D, width = 0.16'f32, depth = 0.13'f32): Mesh =
  ## Sweeps a sculpted classical molded rib cross-section (flat web seat -> chamfered flanks
  ## -> paired roll astragal beads -> projecting soffit nose) along ANY 3D `RibArc3D`.
  ## Outward normals are mathematically guaranteed on every face of the closed loft.
  let nPts = rib.pts.len
  if nPts < 2 or rib.normals.len != nPts:
    raise newException(ValueError, "sweepRib3DMesh requires matching pts and normals (>= 2)")
  let hw = width * 0.5'f32
  let d = depth
  # Closed cross-section in (s along B, h along inward normal N):
  # Back seat goes -hw..+hw (outward -N); soffit sculpted profile goes +hw..-hw (outward +N)!
  const secPts = [
    (-1.00'f32, -0.22'f32),
    ( 1.00'f32, -0.22'f32),
    ( 1.00'f32,  0.22'f32),
    ( 0.78'f32,  0.34'f32),
    ( 0.74'f32,  0.56'f32),
    ( 0.58'f32,  0.66'f32),
    ( 0.44'f32,  0.58'f32),
    ( 0.34'f32,  0.88'f32),
    ( 0.16'f32,  1.00'f32),
    ( 0.00'f32,  1.04'f32),
    (-0.16'f32,  1.00'f32),
    (-0.34'f32,  0.88'f32),
    (-0.44'f32,  0.58'f32),
    (-0.58'f32,  0.66'f32),
    (-0.74'f32,  0.56'f32),
    (-0.78'f32,  0.34'f32),
    (-1.00'f32,  0.22'f32),
  ]
  var rings = newSeq[seq[Point[Local]]](nPts)
  for i in 0..<nPts:
    let p = vec3(rib.pts[i][0], rib.pts[i][1], rib.pts[i][2])
    let pPrev = vec3(rib.pts[max(0, i - 1)][0], rib.pts[max(0, i - 1)][1], rib.pts[max(0, i - 1)][2])
    let pNext = vec3(rib.pts[min(nPts - 1, i + 1)][0], rib.pts[min(nPts - 1, i + 1)][1], rib.pts[min(nPts - 1, i + 1)][2])
    let tVec = unit(pNext - pPrev)
    let rawN = vec3(rib.normals[i][0], rib.normals[i][1], rib.normals[i][2])
    let nProj = rawN - tVec * dot(rawN, tVec)
    let nVec = if length(nProj) > 1e-5'f32: unit(nProj) else: vec3(0, -1, 0)
    let bVec = unit(cross(tVec, nVec))
    var ring = newSeq[Point[Local]](secPts.len)
    for k, sp in secPts:
      let q = p + bVec * (sp[0] * hw) + nVec * (sp[1] * d)
      ring[k] = localPoint(q[0], q[1], q[2])
    rings[i] = ring
  result = creaseNormals(loft(rings, closed = true), 32.0'f32)
  result.validate()

proc groinVaultWebMesh*(spanX, spanZ, rise: float32, pointed = false,
                        gridN = 20, inward = true, yLift = 0.0'f32): Mesh =
  ## Exact mathematical groin/cross-vault shell over `[-spanX/2..+spanX/2] x [-spanZ/2..+spanZ/2]`
  ## that meets all 6 ribs from `computeGroinVaultRibs` seamlessly along the groins and borders.
  let hx = spanX * 0.5'f32
  let hz = spanZ * 0.5'f32
  let expP = if pointed: 0.72'f32 else: 1.0'f32
  let halfPi = float32(PI) * 0.5'f32
  result = patch(gridN, gridN, proc(u, v: float32): Point[Local] =
    let uu = (u * 2.0'f32 - 1.0'f32)
    let vv = if inward: (v * 2.0'f32 - 1.0'f32) else: (1.0'f32 - v * 2.0'f32)
    let x = uu * hx
    let z = vv * hz
    let cy = max(max(0.0'f32, cos(uu * halfPi)), max(0.0'f32, cos(vv * halfPi)))
    let y = rise * pow(cy, expP) + yLift
    localPoint(x, y, z), wrapU = false, wrapV = false)
  result = creaseNormals(result, 28.0'f32)
  result.validate()

proc addGroinVault*(art: var Sculpture, site: Mount,
                    spanX, spanZ, rise: float32,
                    webFinish, ribFinish, bossFinish: Finish,
                    pointed = false, ribWidth = 0.16'f32, ribDepth = 0.12'f32,
                    emitOuterCap = true) =
  ## Composes a complete structural ribbed groin-vault bay (origin at bay center, springing at y=0):
  ## curved vault web shell + light-tight upper backing shell + 6 swept 3D molded ribs
  ## (`computeGroinVaultRibs`) + central carved Baroque ceiling boss rosette!
  art.put(site, "vault_web", groinVaultWebMesh(spanX, spanZ, rise, pointed, 22, inward = true, yLift = 0.015'f32), webFinish)
  if emitOuterCap:
    art.put(site, "vault_roof_cap", groinVaultWebMesh(spanX + 0.06'f32, spanZ + 0.06'f32, rise, pointed, 14, inward = false, yLift = 0.12'f32), webFinish)
  let ribs = ol.computeGroinVaultRibs(spanX, spanZ, rise, pointed = pointed, steps = 20)
  for idx, r in ribs:
    let w = if r.kind == rkDiagonal: ribWidth else: ribWidth * 1.12'f32
    let d = if r.kind == rkDiagonal: ribDepth else: ribDepth * 1.08'f32
    art.put(site, "rib_" & $idx, sweepRib3DMesh(r, w, d), ribFinish)
  # Central sculpted boss rosette at the rib intersection crown `(0, rise, 0)`
  let bossR = max(0.14'f32, min(spanX, spanZ) * 0.062'f32)
  art.put(site, "crown_boss", carvedRosetteMesh(bossR, bossR * 0.42'f32, 22), bossFinish,
          moveBy(0'f32, rise - ribDepth * 0.85'f32, 0'f32) * pitch(radians(float32(PI) * 0.5'f32)))

proc domeShellMesh*(radius, rise, oculusRadius: float32,
                    sides = 48, stacks = 20, inward = true): Mesh =
  ## Parametric ellipsoidal cupola shell from base `(r = radius, y = 0)` up to oculus ring.
  let ocR = clamp(oculusRadius, 0.02'f32, radius * 0.85'f32)
  let thetaMax = arccos(clamp(ocR / radius, 0.0'f32, 1.0'f32))
  result = patch(sides, stacks, proc(u, v: float32): Point[Local] =
    let phi = if inward: -u * Turn else: u * Turn
    let theta = v * thetaMax
    let r = radius * cos(theta)
    let y = rise * sin(theta)
    localPoint(r * sin(phi), y, r * cos(phi)), wrapU = true, wrapV = false)
  result.validate()

proc addRibbedDome*(art: var Sculpture, site: Mount,
                    radius, rise: float32, oculusRadius = 0.65'f32,
                    numRibs = 12,
                    shellFinish, ribFinish, accentFinish: Finish,
                    ribWidth = 0.18'f32, ribDepth = 0.14'f32,
                    emitDrumCornice = true) =
  ## Composes a Baroque/Renaissance ribbed cupola dome with recessed gores, 3D swept meridian
  ## ribs (`computeDomeRibMeridians`), molded drum cornice ring, gilded oculus ring, and
  ## `stampRing` rosette medallions around the lower drum!
  let ocR = clamp(oculusRadius, 0.12'f32, radius * 0.72'f32)
  let thetaMax = arccos(clamp(ocR / radius, 0.0'f32, 1.0'f32))
  let ocY = rise * sin(thetaMax)

  # Interior cupola shell + exterior light-tight roof dome shell
  art.put(site, "dome_inner", domeShellMesh(radius + 0.02'f32, rise + 0.02'f32, ocR, 48, 22, inward = true), shellFinish)
  art.put(site, "dome_outer", domeShellMesh(radius + 0.18'f32, rise + 0.16'f32, ocR, 36, 14, inward = false), shellFinish)

  # 3D swept meridian ribs converging on the oculus ring
  let meridians = ol.computeDomeRibMeridians(radius, rise, ocR, numRibs = numRibs, steps = 18)
  for idx, m in meridians:
    art.put(site, "meridian_" & $idx, sweepRib3DMesh(m, ribWidth, ribDepth), ribFinish)

  # Gilded molded oculus skylight collar ring
  art.put(site, "oculus_ring", torus(ocR + 0.03'f32, 0.095'f32, 48, 14), accentFinish, moveBy(0'f32, ocY - 0.04'f32, 0'f32))
  art.put(site, "oculus_collar", torus(ocR + 0.13'f32, 0.055'f32, 48, 12), ribFinish, moveBy(0'f32, ocY - 0.07'f32, 0'f32))

  # Lower drum molded cornice torus + stamped gilded rosette medallions between meridian ribs!
  if emitDrumCornice:
    art.put(site, "drum_cornice_main", torus(radius - 0.05'f32, 0.11'f32, 64, 14), ribFinish, moveBy(0'f32, -0.02'f32, 0'f32))
    art.put(site, "drum_cornice_gold", torus(radius - 0.12'f32, 0.038'f32, 64, 10), accentFinish, moveBy(0'f32, -0.10'f32, 0'f32))
    let goreRos = carvedRosetteMesh(min(0.18'f32, radius * 0.062'f32), 0.045'f32, 18)
    let phase = float32(PI) / float32(numRibs)
    let midTheta = thetaMax * 0.34'f32
    let rMed = (radius - 0.02'f32) * cos(midTheta)
    let yMed = rise * sin(midTheta)
    art.stampRing(site, "gore_rosette", radius = rMed, count = numRibs, yOffset = yMed, phaseRad = phase,
                  emit = proc(a: var Sculpture, slot: Mount, f: ol.StampFrame) =
                    # Point rosette inward toward cupola center and tilted slightly down
                    a.put(slot, "r", goreRos, accentFinish,
                          yaw(radians(float32(PI))) * pitch(radians(midTheta))))

# ---------------------------------------------------------------------------
# 6. Turned Classical Balusters, Balustrades & Salon Furniture Primitives
# ---------------------------------------------------------------------------
proc flutedBalusterMesh*(height = 0.68'f32, maxRadius = 0.068'f32,
                         flutes = 10, sides = 32): Mesh =
  ## Classical Baroque vase-and-pear turned baluster with square-cut neck/base beads,
  ## swelling subtly fluted belly, pinched waist astragal, and flared capital cup.
  const stations = [
    (0.00'f32, 0.92'f32), (0.04'f32, 0.92'f32), (0.08'f32, 0.62'f32),
    (0.12'f32, 0.72'f32), (0.16'f32, 0.56'f32), (0.24'f32, 0.86'f32),
    (0.34'f32, 1.00'f32), (0.46'f32, 0.88'f32), (0.58'f32, 0.52'f32),
    (0.66'f32, 0.42'f32), (0.72'f32, 0.56'f32), (0.76'f32, 0.44'f32),
    (0.84'f32, 0.68'f32), (0.92'f32, 0.86'f32), (0.96'f32, 0.94'f32),
    (1.00'f32, 0.94'f32)
  ]
  let rows = stations.len * 2 - 2
  result = patch(sides, rows, proc(u, v: float32): Point[Local] =
    let ang = u * Turn
    let fIdx = v * float32(stations.len - 1)
    let i0 = min(stations.len - 2, int(floor(fIdx)))
    let t = fIdx - float32(i0)
    let yNorm = stations[i0][0] + (stations[i0 + 1][0] - stations[i0][0]) * t
    var rNorm = stations[i0][1] + (stations[i0 + 1][1] - stations[i0][1]) * t
    # Subtle fluting across the swelling vase belly (yNorm in 0.22..0.56)
    if flutes > 0 and yNorm > 0.20'f32 and yNorm < 0.58'f32:
      let env = sin(clamp((yNorm - 0.20'f32) / 0.38'f32, 0'f32, 1'f32) * float32(PI))
      rNorm *= (1.0'f32 - 0.055'f32 * env * (0.5'f32 - 0.5'f32 * cos(ang * float32(flutes))))
    let r = max(0.002'f32, maxRadius * rNorm)
    localPoint(r * cos(ang), yNorm * height, -r * sin(ang)), wrapU = true, wrapV = false)
  result = creaseNormals(result, 36.0'f32)
  result.validate()

proc turnedTableLegMesh*(height = 0.70'f32, maxRadius = 0.042'f32,
                         flutes = 12, sides = 36): Mesh =
  ## Classical Louis XVI fluted tapering salon/café leg with upper collar ring,
  ## delicate vertical flutes, ankle torus bead, and turned tapered foot.
  const stations = [
    (0.00'f32, 0.42'f32), (0.04'f32, 0.50'f32), (0.09'f32, 0.40'f32),
    (0.13'f32, 0.58'f32), (0.17'f32, 0.46'f32), (0.28'f32, 0.56'f32),
    (0.52'f32, 0.72'f32), (0.76'f32, 0.86'f32), (0.83'f32, 0.72'f32),
    (0.87'f32, 0.98'f32), (0.91'f32, 0.80'f32), (0.95'f32, 0.96'f32),
    (1.00'f32, 0.96'f32)
  ]
  let rows = stations.len * 2 - 2
  result = patch(sides, rows, proc(u, v: float32): Point[Local] =
    let ang = u * Turn
    let fIdx = v * float32(stations.len - 1)
    let i0 = min(stations.len - 2, int(floor(fIdx)))
    let t = fIdx - float32(i0)
    let yNorm = stations[i0][0] + (stations[i0 + 1][0] - stations[i0][0]) * t
    var rNorm = stations[i0][1] + (stations[i0 + 1][1] - stations[i0][1]) * t
    if flutes > 0 and yNorm > 0.19'f32 and yNorm < 0.79'f32:
      let env = sin(clamp((yNorm - 0.19'f32) / 0.60'f32, 0'f32, 1'f32) * float32(PI))
      let fluteWave = max(0.0'f32, -cos(ang * float32(flutes)))
      rNorm *= (1.0'f32 - 0.085'f32 * env * fluteWave)
    let r = max(0.002'f32, maxRadius * rNorm)
    localPoint(r * cos(ang), yNorm * height, -r * sin(ang)), wrapU = true, wrapV = false)
  result = creaseNormals(result, 36.0'f32)
  result.validate()

proc addBalustrade*(art: var Sculpture, site: Mount,
                    p0, p1: Vec3, height = 0.96'f32,
                    balusterPitch = 0.22'f32, newelWidth = 0.22'f32,
                    maxSpanBetweenNewels = 2.6'f32,
                    stoneFinish, railFinish, accentFinish: Finish) =
  ## Composes a classical turned stone/wood balustrade along `p0 -> p1` using
  ## `computeBalustradeLayout`: molded plinth base rail + turned vase balusters +
  ## paneled classical newel pedestals with urn finials + molded top handrail!
  let layout = ol.computeBalustradeLayout([p0[0], p0[1], p0[2]], [p1[0], p1[1], p1[2]],
                                          balusterPitch, newelWidth, maxSpanBetweenNewels)
  if layout.newelFrames.len < 2: return
  let plinthH = 0.16'f32
  let railH = 0.11'f32
  let balH = max(0.24'f32, height - plinthH - railH)
  let runLen = length(p1 - p0)
  let midP = (p0 + p1) * 0.5'f32
  let yawA = layout.newelFrames[0].angleRad
  let runSite = site.child("rail_run", moveBy(midP[0], midP[1], midP[2]) * yaw(radians(yawA)))

  # Molded base plinth + sculpted handrail along run
  art.put(runSite, "plinth_beam", blockMesh(vec3(runLen, plinthH, newelWidth * 0.92'f32), metres(0.012'f32), 2),
          stoneFinish, moveBy(0'f32, plinthH * 0.5'f32, 0'f32))
  art.put(runSite, "handrail_core", blockMesh(vec3(runLen + 0.04'f32, railH * 0.72'f32, newelWidth * 0.96'f32), metres(0.018'f32), 2),
          railFinish, moveBy(0'f32, height - railH * 0.42'f32, 0'f32))
  art.put(runSite, "handrail_cap", blockMesh(vec3(runLen + 0.08'f32, railH * 0.36'f32, newelWidth * 1.12'f32), metres(0.016'f32), 2),
          railFinish, moveBy(0'f32, height - railH * 0.14'f32, 0'f32))

  # Turned classical balusters at every computed station
  let balMesh = flutedBalusterMesh(balH + 0.02'f32, min(0.068'f32, balusterPitch * 0.30'f32), flutes = 10)
  for bf in layout.balusterFrames:
    art.put(site, "baluster_" & $bf.index, balMesh, stoneFinish,
            moveBy(bf.pos[0], bf.pos[1] + plinthH - 0.01'f32, bf.pos[2]))

  # Sculpted newel pedestals + front/back gilded rosette medallions + turned urn/ball finials!
  let newelRos = carvedRosetteMesh(newelWidth * 0.28'f32, 0.022'f32, 16)
  let finialBase = flutedBalusterMesh(0.18'f32, newelWidth * 0.30'f32, flutes = 8, sides = 24)
  for nf in layout.newelFrames:
    let nSite = site.child("newel_" & $nf.index,
                           moveBy(nf.pos[0], nf.pos[1], nf.pos[2]) * yaw(radians(nf.angleRad)))
    art.put(nSite, "base_plinth", blockMesh(vec3(newelWidth * 1.18'f32, plinthH + 0.02'f32, newelWidth * 1.18'f32), metres(0.012'f32), 2),
            stoneFinish, moveBy(0'f32, (plinthH + 0.02'f32) * 0.5'f32, 0'f32))
    art.put(nSite, "die", blockMesh(vec3(newelWidth, height - 0.04'f32, newelWidth), metres(0.010'f32), 2),
            stoneFinish, moveBy(0'f32, height * 0.5'f32, 0'f32))
    art.put(nSite, "cap_slab", blockMesh(vec3(newelWidth * 1.24'f32, 0.065'f32, newelWidth * 1.24'f32), metres(0.012'f32), 2),
            railFinish, moveBy(0'f32, height + 0.01'f32, 0'f32))
    art.put(nSite, "finial", finialBase, accentFinish, moveBy(0'f32, height + 0.04'f32, 0'f32))
    art.put(nSite, "finial_orb", ball(newelWidth * 0.24'f32, 24, 14), accentFinish,
            moveBy(0'f32, height + 0.22'f32, 0'f32))
    art.put(nSite, "medallion_f", newelRos, accentFinish,
            moveBy(0'f32, height * 0.52'f32, newelWidth * 0.5'f32 + 0.008'f32))
    art.put(nSite, "medallion_b", newelRos, accentFinish,
            moveBy(0'f32, height * 0.52'f32, -newelWidth * 0.5'f32 - 0.008'f32) * yaw(radians(float32(PI))))

proc addTurnedBistroTable*(art: var Sculpture, site: Mount,
                           width = 1.12'f32, depth = 0.74'f32, height = 0.76'f32,
                           topFinish, woodFinish, brassFinish: Finish) =
  ## Classical Parisian salon/café table composed from veined bevelled marble slab,
  ## molded walnut apron skirt with gilded corner rosettes, 4 Louis XVI fluted turned legs
  ## (`turnedTableLegMesh`) with brass sabots, and cross-stretcher with central turned finial!
  let topH = 0.036'f32
  let apronH = 0.085'f32
  let apronW = width - 0.09'f32
  let apronD = depth - 0.09'f32
  let legH = height - topH - 0.02'f32

  # Bevelled veined marble tabletop + brass gallery edge bead
  art.put(site, "marble_top", blockMesh(vec3(width, topH, depth), metres(0.011'f32), 2),
          topFinish, moveBy(0'f32, height - topH * 0.5'f32, 0'f32))
  art.put(site, "apron_box", blockMesh(vec3(apronW, apronH, apronD), metres(0.008'f32), 2),
          woodFinish, moveBy(0'f32, height - topH - apronH * 0.5'f32, 0'f32))

  # 4 fluted turned legs + square upper die blocks + gilded corner rosettes + brass sabots!
  let legMesh = turnedTableLegMesh(legH - apronH, 0.034'f32, flutes = 12, sides = 32)
  let sabot = flutedBalusterMesh(0.065'f32, 0.022'f32, flutes = 0, sides = 20)
  let cornerRos = carvedRosetteMesh(0.026'f32, 0.012'f32, 16)
  let lx = apronW * 0.5'f32 - 0.036'f32
  let lz = apronD * 0.5'f32 - 0.036'f32
  let legTopY = height - topH - apronH
  var lIdx = 0
  for sx in [-1'f32, 1'f32]:
    for sz in [-1'f32, 1'f32]:
      let px = sx * lx; let pz = sz * lz
      art.put(site, "leg_" & $lIdx, legMesh, woodFinish, moveBy(px, 0.015'f32, pz))
      art.put(site, "sabot_" & $lIdx, sabot, brassFinish, moveBy(px, 0.0'f32, pz))
      art.put(site, "leg_block_" & $lIdx, blockMesh(vec3(0.078'f32, apronH + 0.008'f32, 0.078'f32), metres(0.006'f32), 2),
              woodFinish, moveBy(px, legTopY + apronH * 0.5'f32, pz))
      art.put(site, "apron_ros_f_" & $lIdx, cornerRos, brassFinish,
              moveBy(px, legTopY + apronH * 0.5'f32, pz + sz * 0.041'f32) * yaw(radians(if sz < 0: float32(PI) else: 0'f32)))
      art.put(site, "apron_ros_s_" & $lIdx, cornerRos, brassFinish,
              moveBy(px + sx * 0.041'f32, legTopY + apronH * 0.5'f32, pz) * yaw(radians(sx * float32(PI) * 0.5'f32)))
      inc lIdx

  # Lower H-stretcher rails + central turned brass/wood finial
  let stretchY = 0.18'f32
  for sIdx, sx in [-1'f32, 1'f32]:
    art.put(site, "stretcher_z_" & $sIdx, blockMesh(vec3(0.032'f32, 0.028'f32, lz * 2.0'f32), metres(0.005'f32), 2),
            woodFinish, moveBy(sx * lx, stretchY, 0'f32))
  art.put(site, "stretcher_x", blockMesh(vec3(lx * 2.0'f32, 0.028'f32, 0.036'f32), metres(0.005'f32), 2),
          woodFinish, moveBy(0'f32, stretchY, 0'f32))
  art.put(site, "stretcher_finial", flutedBalusterMesh(0.11'f32, 0.032'f32, flutes = 8, sides = 24),
          brassFinish, moveBy(0'f32, stretchY + 0.012'f32, 0'f32))

# ---------------------------------------------------------------------------
# 7. Grounding Micro-Architecture: Pedestals, Inlaid Marble Floors & Mullioned Windows
# ---------------------------------------------------------------------------
proc addClassicalPedestal*(art: var Sculpture, site: Mount,
                           width = 0.48'f32, height = 0.88'f32,
                           stoneFinish, trimFinish, accentFinish: Finish) =
  ## Classical 3-part museum pedestal: stepped moulded base plinth + recessed paneled die
  ## (`addPanelFrame` on front/sides) + overhanging moulded cornice cap slab.
  let plinthH = height * 0.20'f32
  let capH = height * 0.14'f32
  let dieH = max(0.20'f32, height - plinthH - capH)
  let dieW = width * 0.82'f32
  # Base plinth + stepped mould
  art.put(site, "base_slab", blockMesh(vec3(width * 1.14'f32, plinthH * 0.60'f32, width * 1.14'f32), metres(0.006'f32), 1),
          stoneFinish, moveBy(0'f32, plinthH * 0.30'f32, 0'f32))
  art.put(site, "base_step", blockMesh(vec3(width * 0.98'f32, plinthH * 0.45'f32, width * 0.98'f32), metres(0.008'f32), 2),
          trimFinish, moveBy(0'f32, plinthH * 0.80'f32, 0'f32))
  # Core die shaft + moulded front/left/right panels via `addPanelFrame`!
  art.put(site, "die_core", blockMesh(vec3(dieW, dieH, dieW), metres(0.005'f32), 1),
          stoneFinish, moveBy(0'f32, plinthH + dieH * 0.5'f32, 0'f32))
  var pSpec = initPanelFrame(dieW * 0.84'f32, dieH * 0.80'f32, trimFinish, stoneFinish, accentFinish, bolectionProfile())
  pSpec.frameInset = 0.032'f32; pSpec.zOffset = 0.006'f32
  pSpec.coreDepth = 0.018'f32; pSpec.coreBevel = 0.006'f32
  pSpec.cornerRosettes = true; pSpec.rosetteRadius = 0.018'f32
  art.addPanelFrame(site.child("face_f", moveBy(0'f32, plinthH + dieH * 0.10'f32, dieW * 0.5'f32)), pSpec)
  art.addPanelFrame(site.child("face_l", moveBy(-dieW * 0.5'f32, plinthH + dieH * 0.10'f32, 0'f32) * yaw(radians(-float32(PI) * 0.5'f32))), pSpec)
  art.addPanelFrame(site.child("face_r", moveBy( dieW * 0.5'f32, plinthH + dieH * 0.10'f32, 0'f32) * yaw(radians( float32(PI) * 0.5'f32))), pSpec)
  # Crowning moulded cap & abacus slab (top sits exactly at `y = height`)
  art.put(site, "cap_neck", blockMesh(vec3(width * 0.96'f32, capH * 0.45'f32, width * 0.96'f32), metres(0.008'f32), 2),
          trimFinish, moveBy(0'f32, plinthH + dieH + capH * 0.22'f32, 0'f32))
  art.put(site, "cap_abacus", blockMesh(vec3(width * 1.12'f32, capH * 0.58'f32, width * 1.12'f32), metres(0.006'f32), 1),
          trimFinish, moveBy(0'f32, height - capH * 0.29'f32, 0'f32))

proc addInlaidMarbleFloor*(art: var Sculpture, site: Mount,
                           width, depth: float32, tileSize = 0.68'f32,
                           lightTile, darkTile, groutFinish: Finish,
                           groutGap = 0.008'f32, seed: uint32 = 42'u32) =
  ## Classical European beveled checkerboard inlaid marble floor with recessed sandy grout
  ## joints and subtle deterministic per-tile height micro-variation (breaks uniform mirror-sheet
  ## CGI floor reflections cleanly into authentic hand-laid stone slabs!).
  art.put(site, "grout_bed", blockMesh(vec3(width, 0.10'f32, depth)), groutFinish, moveBy(0'f32, -0.056'f32, 0'f32))
  let nx = max(2, int(round(width / tileSize)))
  let nz = max(2, int(round(depth / tileSize)))
  let tw = width / float32(nx)
  let td = depth / float32(nz)
  let tileMesh = creaseNormals(blockMesh(vec3(tw - groutGap, 0.024'f32, td - groutGap), metres(0.0035'f32), 1), 35.0'f32)
  var idx = 0
  for iz in 0..<nz:
    for ix in 0..<nx:
      let x = -width * 0.5'f32 + (float32(ix) + 0.5'f32) * tw
      let z = -depth * 0.5'f32 + (float32(iz) + 0.5'f32) * td
      let h = ((uint32(ix * 73 + iz * 197) xor seed) * 2654435761'u32) shr 16
      let yJit = (float32(h and 0xFF'u32) / 255.0'f32 - 0.5'f32) * 0.0014'f32
      let mat = if ((ix + iz) and 1) == 0: lightTile else: darkTile
      art.put(site, "tile_" & $idx, tileMesh, mat, moveBy(x, -0.012'f32 + yJit, z))
      inc idx

proc addMullionedArchWindow*(art: var Sculpture, site: Mount,
                             width, rectHeight, archRise: float32,
                             ironFinish, glassFinish: Finish,
                             mullionCols = 3, transomRows = 3, fanSpokes = 5,
                             emitGlass = true) =
  ## Real 3D dark wrought-iron mullioned arched architectural window (origin at arch springline
  ## `(0, 0, 0)`, rectangular lights extending down to `-rectHeight`, arched lunette rising to
  ## `+archRise`) with vertical mullions, horizontal transoms, curved semicircular lunette ring,
  ## radial fanlight spokes, and optional recessed glass backing (`emitGlass = false` lets direct
  ## outdoor sunlight & daylight sky portals pour unobstructed through the wrought-iron mullions!).
  let barT = 0.026'f32
  let barD = 0.042'f32
  let hw = width * 0.5'f32
  # Optional recessed glass sheet
  if emitGlass:
    art.put(site, "glass_pane", blockMesh(vec3(width + 0.02'f32, rectHeight + archRise + 0.04'f32, 0.016'f32)),
            glassFinish, moveBy(0'f32, (archRise - rectHeight) * 0.5'f32, -0.032'f32))
  # Side jamb frames & bottom sill bar & main springline transom bar
  for sIdx, sgn in [-1'f32, 1'f32]:
    art.put(site, "jamb_" & $sIdx, blockMesh(vec3(barT * 1.4'f32, rectHeight, barD)),
            ironFinish, moveBy(sgn * (hw - barT * 0.5'f32), -rectHeight * 0.5'f32, 0'f32))
  art.put(site, "transom_spring", blockMesh(vec3(width, barT * 1.6'f32, barD * 1.15'f32)),
          ironFinish, moveBy(0'f32, 0'f32, 0.004'f32))
  art.put(site, "sill_bar", blockMesh(vec3(width, barT * 1.3'f32, barD)),
          ironFinish, moveBy(0'f32, -rectHeight + barT * 0.5'f32, 0'f32))
  # Vertical interior mullions
  for c in 1..<max(2, mullionCols):
    let x = -hw + float32(c) / float32(mullionCols) * width
    art.put(site, "mullion_" & $c, blockMesh(vec3(barT, rectHeight, barD * 0.85'f32)),
            ironFinish, moveBy(x, -rectHeight * 0.5'f32, 0'f32))
  # Horizontal interior transoms
  for r in 1..<max(2, transomRows):
    let y = -rectHeight + float32(r) / float32(transomRows) * rectHeight
    art.put(site, "transom_" & $r, blockMesh(vec3(width, barT * 0.9'f32, barD * 0.82'f32)),
            ironFinish, moveBy(0'f32, y, 0'f32))
  # Curved arched outer iron lunette frame + inner concentric fanlight ring + radial spokes!
  let lunOuter = sweepArchMesh(bolectionProfile(), width - 0.02'f32, archRise - 0.01'f32, akSemicircular, 24)
  art.put(site, "lunette_outer", lunOuter, ironFinish, moveBy(0'f32, 0'f32, -0.01'f32) * stretch(1'f32, 1'f32, 0.45'f32))
  let lunInner = sweepArchMesh(bolectionProfile(), width * 0.46'f32, archRise * 0.46'f32, akSemicircular, 18)
  art.put(site, "lunette_inner", lunInner, ironFinish, moveBy(0'f32, 0'f32, -0.01'f32) * stretch(1'f32, 1'f32, 0.45'f32))
  for k in 1..max(1, fanSpokes):
    let a = float32(k) / float32(fanSpokes + 1) * float32(PI)
    let rLen = hypot(hw * cos(a), archRise * sin(a))
    let midX = cos(a) * rLen * 0.5'f32
    let midY = sin(a) * rLen * 0.5'f32
    art.put(site, "spoke_" & $k, blockMesh(vec3(rLen, barT * 0.85'f32, barD * 0.78'f32)),
            ironFinish, moveBy(midX, midY, 0'f32) * roll(radians(a)))

# ---------------------------------------------------------------------------
# 8. Living-Space Primitives: Parisian Bistro Chair, Brass Chandelier & Draped Curtains
# ---------------------------------------------------------------------------
proc addParisianChair*(art: var Sculpture, site: Mount,
                       woodFinish, seatFinish, brassFinish: Finish,
                       seatH = 0.46'f32, seatR = 0.215'f32) =
  ## Classical Parisian bentwood & turned-leg bistro chair: 4 gently splayed turned legs,
  ## curved steam-bent stretcher ring, molded seat frame + sculpted upholstered cushion,
  ## sweeping bentwood backrest hoop, and inner oval backrest brace!
  let legMesh = turnedTableLegMesh(seatH - 0.02'f32, 0.017'f32, flutes = 8, sides = 20)
  for i in 0..<4:
    let a = (float32(i) + 0.5'f32) * float32(PI) * 0.5'f32
    let sx = cos(a); let sz = sin(a)
    let px = sx * (seatR * 0.78'f32)
    let pz = sz * (seatR * 0.78'f32)
    # Subtle outward leg splay for authentic Thonet/Parisian café stance
    art.put(site, "leg_" & $i, legMesh, woodFinish,
            moveBy(px * 1.12'f32, 0'f32, pz * 1.12'f32) *
            roll(radians(sx * 0.075'f32)) * pitch(radians(-sz * 0.075'f32)))
  # Bentwood stretcher ring + seat rim ring + upholstered seat pad
  art.put(site, "stretcher_ring", torus(seatR * 0.76'f32, 0.011'f32, 36, 10), woodFinish, moveBy(0'f32, seatH * 0.34'f32, 0'f32))
  art.put(site, "seat_rim", torus(seatR, 0.018'f32, 40, 12), woodFinish, moveBy(0'f32, seatH - 0.012'f32, 0'f32))
  let seatPad = patch(32, 12, proc(u, v: float32): Point[Local] =
    let ang = u * Turn
    let r = (seatR - 0.008'f32) * v
    let dome = 0.022'f32 * cos(v * float32(PI) * 0.5'f32) + 0.005'f32 * sin(v * float32(PI))
    localPoint(r * cos(ang), dome, -r * sin(ang)), wrapU = true, wrapV = false)
  art.put(site, "seat_pad", seatPad, seatFinish, moveBy(0'f32, seatH - 0.008'f32, 0'f32))
  # Sweeping smooth round steam-bent Thonet backrest hoop + inner oval loop rising to y = seatH + 0.44m
  let backH = 0.44'f32
  proc bentwoodTube(pts: seq[Vec3], radius: float32): Mesh =
    let n = pts.len
    var rings = newSeq[seq[Point[Local]]](n)
    for i in 0..<n:
      let pPrev = pts[max(0, i - 1)]
      let pNext = pts[min(n - 1, i + 1)]
      let tV = unit(pNext - pPrev)
      let refN = vec3(0, 0, 1)
      let nV = unit(refN - tV * dot(refN, tV))
      let bV = unit(cross(tV, nV))
      var ring = newSeq[Point[Local]](16)
      for k in 0..<16:
        let th = float32(k) / 16.0'f32 * Turn
        let q = pts[i] + bV * (cos(th) * radius) + nV * (sin(th) * radius)
        ring[k] = localPoint(q[0], q[1], q[2])
      rings[i] = ring
    result = loft(rings, closed = true)
    result.validate()
  var outerPts: seq[Vec3]
  for i in 0..28:
    let t = float32(i) / 28.0'f32
    let a = float32(PI) * (1.0'f32 - t)
    outerPts.add vec3(cos(a) * (seatR * 0.86'f32), seatH + sin(a) * backH, -seatR * 0.82'f32 - 0.065'f32 * sin(a))
  art.put(site, "back_hoop", bentwoodTube(outerPts, 0.013'f32), woodFinish)
  var innerPts: seq[Vec3]
  for i in 0..24:
    let t = float32(i) / 24.0'f32
    let a = float32(PI) * (1.0'f32 - t)
    innerPts.add vec3(cos(a) * (seatR * 0.54'f32), seatH + 0.02'f32 + sin(a) * (backH * 0.72'f32), -seatR * 0.82'f32 - 0.048'f32 * sin(a))
  art.put(site, "back_inner", bentwoodTube(innerPts, 0.0095'f32), woodFinish)
  # Subtle brass seat-back screw ferrules
  for sIdx, sgn in [-1'f32, 1'f32]:
    art.put(site, "ferrule_" & $sIdx, ball(0.010'f32, 12, 8), brassFinish,
            moveBy(sgn * seatR * 0.86'f32, seatH + 0.01'f32, -seatR * 0.82'f32))

proc addBrassChandelier*(art: var Sculpture, site: Mount,
                         dropHeight = 1.65'f32, ringRadius = 0.56'f32, arms = 8,
                         brassFinish, globeGlowFinish: Finish) =
  ## Suspended classical Parisian brass café chandelier (origin at ceiling anchor `(0, 0, 0)`,
  ## hanging down to `-dropHeight`): turned ceiling canopy, slender suspension rod,
  ## turned brass central baluster finial, molded brass ring, `stampRing` curved S-scroll arms,
  ## and glowing warm milk-glass opal globes (physically motivates warm interior light!).
  let bottomY = -dropHeight
  art.put(site, "canopy", flutedBalusterMesh(0.14'f32, 0.085'f32, flutes = 8, sides = 24),
          brassFinish, moveBy(0'f32, -0.14'f32, 0'f32))
  let rodProf = @[(0.012'f32, 0.0'f32), (0.012'f32, dropHeight - 0.20'f32)]
  art.put(site, "downrod", revolve(rodProf, 16), brassFinish, moveBy(0'f32, bottomY + 0.14'f32, 0'f32))
  art.put(site, "center_hub", flutedBalusterMesh(0.32'f32, 0.068'f32, flutes = 8, sides = 24),
          brassFinish, moveBy(0'f32, bottomY - 0.06'f32, 0'f32))
  art.put(site, "lower_finial", ball(0.036'f32, 18, 12), brassFinish, moveBy(0'f32, bottomY - 0.10'f32, 0'f32))
  art.put(site, "main_ring", torus(ringRadius, 0.016'f32, 48, 12), brassFinish, moveBy(0'f32, bottomY + 0.08'f32, 0'f32))
  # Curved brass scroll arms + opal milk-glass incandescent globes via `stampRing`!
  var armPts, armNrms: seq[ol.Vec3f]
  for i in 0..12:
    let t = float32(i) / 12.0'f32
    let r = 0.04'f32 + t * (ringRadius + 0.08'f32)
    let y = 0.02'f32 - 0.12'f32 * sin(t * float32(PI)) + 0.10'f32 * t
    armPts.add [0'f32, y, r]
    armNrms.add [0'f32, 1'f32, 0'f32]
  let armMesh = sweepRib3DMesh(ol.RibArc3D(kind: rkTransverse, pts: armPts, normals: armNrms), 0.014'f32, 0.014'f32)
  let cupMesh = flutedBalusterMesh(0.065'f32, 0.036'f32, flutes = 0, sides = 18)
  let globeMesh = ball(0.072'f32, 22, 14)
  art.stampRing(site, "arm", radius = 0.0'f32, count = arms, yOffset = bottomY + 0.04'f32,
                emit = proc(a: var Sculpture, slot: Mount, f: ol.StampFrame) =
                  a.put(slot, "scroll", armMesh, brassFinish)
                  a.put(slot, "cup", cupMesh, brassFinish, moveBy(0'f32, 0.09'f32, ringRadius + 0.08'f32))
                  a.put(slot, "globe", globeMesh, globeGlowFinish, moveBy(0'f32, 0.19'f32, ringRadius + 0.08'f32)))

proc addDrapedArchCurtain*(art: var Sculpture, site: Mount,
                           width = 0.56'f32, height = 3.45'f32,
                           clothFinish: Finish, sideSign = 1.0'f32, seed = 1'f32) =
  ## Tall floor-to-ceiling gathered heavy linen/velvet café drapery panel with organic vertical
  ## folds and gentle waist tie-back pull (`sideSign = -1` pulls left, `+1` pulls right).
  let mesh = patch(30, 36, proc(u, v: float32): Point[Local] =
    # v = 0 at floor, v = 1 at curtain rod
    let y = v * height
    let waist = exp(-pow((v - 0.34'f32) * 3.4'f32, 2.0'f32))
    let localW = width * (1.0'f32 - 0.42'f32 * waist)
    let xShift = sideSign * (width - localW) * 0.46'f32
    let x = (u - 0.5'f32) * localW + xShift
    # Rich multi-harmonic drapery pleats that soften & puddle gently near the floor
    let pleat = 0.052'f32 * sin(u * float32(PI) * 7.0'f32 + seed) +
                0.022'f32 * cos(u * float32(PI) * 13.0'f32 - v * 2.2'f32 + seed)
    let depth = (0.045'f32 + pleat * (1.0'f32 - 0.35'f32 * waist)) * (0.65'f32 + 0.35'f32 * (1.0'f32 - v))
    let sway = 0.018'f32 * sin(v * float32(PI) * 1.5'f32)
    localPoint(x, y, depth + sway), wrapU = false, wrapV = false)
  art.put(site, "drape_panel", mesh, clothFinish)
