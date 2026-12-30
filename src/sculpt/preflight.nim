## Zero-Ray-Tracing Scene Preflight Auditor (`sculpt/preflight`).
##
## Import: `import sculpt/preflight` (works with `sculpt/compose`, `Exposure`, `ComposedScene`).
## Runs in < 1 s before committing to a render, catching:
## 1. Grounding (`BELOW_FLOOR`), NaN/Inf vertices (`NAN_VERTEX`), scale, inverted normals.
## 2. Assembly interference (`ASSEMBLY_INTERFERENCE`) via AABB broadphase + `clearance.nim` SAT.
## 3. Framing (`CAMERA_BELOW_FLOOR`, `SUBJECT_OFF_SCREEN`, `SUBJECT_CLIPPED`) & `LIGHT_CARD_IN_FRAME`.
## 4. Volumetric optical depth (`OPAQUE_VOLUME_TAU`) across `volumes`, `air`, and haze.
## 5. Lighting & albedo realism (`CARTOON_ALBEDO_HIGH`, `FLAT_FRONTAL_KEY`, `LINEAR_TONEMAP_WARN`,
##    `NEE_EMITTER_STARVATION`).
## 6. Motion & catch physics (`auditMotionPhysics`: `PHANTOM_AIR_FORCE`, `INSTANT_STOP_VIOLATION`,
##    `WRONG_LEAN_DIRECTION`, `UNEARNED_AIR_SPIN`).
## 7. Cross-frame temporal continuity (`auditSequenceContinuity` & `auditCameraShutterJump`:
##    `PIECE_TELEPORT`, `ROTATION_SNAP`, `CONTACT_SKATING`, `FOCUS_PUMP`, `CAMERA_SHUTTER_JUMP`).
## 8. Things that make a frame look like a game (`auditLook`: `PLAIN_SURFACES`, `FLOATING_SET`,
##    `EMPTY_PLACE`, `BLANK_SKY`, `CRISP_DISTANCE`, `BARE_GROUND`, `FEW_BOUNCES`, and from scout pictures `MILKY_BLACKS`, `BLANK_WHITES`, `ONE_HUE`).
##
## API:
## - `auditExposure(ex, frame = 0, floorY = 0.0, minGapM = 0.002, maxVolumeTau = 1.5, ...)` -> `FrameAuditReport`
## - `auditSequenceContinuity(exposures, fps = 24, cutFrames = @[], thresholds = defaultContinuityThresholds())` -> `seq[PreflightIssue]`
## - `auditCameraShutterJump(shot, frames, fps = 24, maxStepM = 0.04)` -> `seq[PreflightIssue]`
## - `auditScene(sc, sampleFrames = [0], fps = 24, floorY = 0.0, maxHoverM = 0.015, ...)` -> `SceneAuditReport`
## - `toJson(report)` -> `JsonNode`, `formatReport(report)` -> human + LLM summary with hints
## - `renderPreviewFrames(sc, frames, outDir, width = 320, height = 180, samples = 2, fps = 24)` -> PNGs + `audit.json`
## - `scoutScene(sc, frames, outDir, width = 608, height = 342, samples = 2, fps = 24, writeLinear = true)` -> `ScoutResult` (OIDN PNG + `.lin` + `audit.json`)
## - `scoutLightSweep(sc, frame, outDir, azimuths = [-119, -45, 45, 135], ...)` -> `ScoutResult` (4-azimuth lighting scout)
##
## Quick example:
##   import sculpt/[compose, preflight]
##   let sc = composeScene("salon_check"):
##     look lookGoldenHourSalon()
##     set:
##       yard size = 12.0
##     hero:
##       vessel "mug", at = (0.0, 0.78, 0.0)
##     cameras:
##       cut "wide", at = secs(0.0), eye = (0.0, 1.2, 2.2), aim = (0.0, 0.8, 0.0), mm = 35
##   let report = auditScene(sc, sampleFrames = [0])
##   doAssert report.ok; echo formatReport(report)
import std/[algorithm, cpuinfo, json, math, monotimes, os, sets, strutils, tables, times]
import ./[compose, clearance, camerawork, morph_plan, momentum_choreo]
import ./denoise as oidn
import ./realism
export momentum_choreo.MotionSample, momentum_choreo.PhysicsViolation, momentum_choreo.PhysicsViolationKind

type
  PreflightSeverity* = enum
    pfInfo, pfWarn, pfError

  PreflightIssue* = object
    severity*: PreflightSeverity
    code*: string
    frame*: int
    piece*: string
    message*: string
    hint*: string

  PieceBoundsReport* = object
    name*: string
    minPt*, maxPt*, size*: Vec3
    triCount*: int
    isEmissive*: bool

  CameraFramingReport* = object
    shotName*: string
    cameraPos*: Vec3
    subjectCoverageX*, subjectCoverageY*: float32
    maxExtent*: float32
    clippedEdges*: seq[string]
    lightCardIntrusions*: seq[string]
    cameraBelowFloor*: bool

  FrameAuditReport* = object
    frame*: int
    pieceCount*: int
    totalTris*: int
    globalMinY*, globalMaxY*: float32
    pieces*: seq[PieceBoundsReport]
    framing*: CameraFramingReport
    maxEstimatedTau*: float32
    issues*: seq[PreflightIssue]

  SceneAuditReport* = object
    sceneName*: string
    frames*: seq[FrameAuditReport]
    errorCount*, warnCount*: int
    elapsedMs*: float64
    ok*: bool
    issues*: seq[PreflightIssue]

  ScoutResult* = object
    frames*: seq[string]
    linearFiles*: seq[string]
    auditJsonPath*: string
    issues*: seq[PreflightIssue]  ## Errors and warnings, including those read from the pictures.
    elapsedMs*: float64
    msPerFrame*: float64

  ContinuityThresholds* = object
    maxStepSpeedMps*: float32
    maxRotDegPerFrame*: float32
    maxSkatingMps*: float32
    maxFocusDioptreStep*: float32
    maxShutterCamJumpM*: float32
    floorY*: float32

func defaultContinuityThresholds*(): ContinuityThresholds =
  ## Default cross-frame temporal continuity QC thresholds.
  ContinuityThresholds(
    maxStepSpeedMps: 35.0'f32,
    maxRotDegPerFrame: 45.0'f32,
    maxSkatingMps: 0.8'f32,
    maxFocusDioptreStep: 0.35'f32,
    maxShutterCamJumpM: 0.04'f32,
    floorY: 0.0'f32,
  )

# ---------------------------------------------------------------------------
# 1. Internal Helpers: Naming, Classification, Math & Projection
# ---------------------------------------------------------------------------

func fmtF(v: float32, prec = 3): string {.inline.} =
  if not isFinite(v): return "NaN"
  formatFloat(v, ffDecimal, prec)

func fmtF64(v: float64, prec = 2): string {.inline.} =
  if not isFinite(v): return "NaN"
  formatFloat(v, ffDecimal, prec)

func safeJsonFloat(v: float32): JsonNode {.inline.} =
  if isFinite(v): %float64(v) else: newJNull()

func safeJsonVec3(v: Vec3): JsonNode {.inline.} =
  %[safeJsonFloat(v[0]), safeJsonFloat(v[1]), safeJsonFloat(v[2])]

func splitPathTokens(name: string): seq[string] =
  let clean = name.toLowerAscii().strip(chars = {'/'})
  if clean.len == 0: return @[]
  clean.split('/')

func isGroundOrFloorName(name: string): bool =
  let low = name.toLowerAscii()
  let segs = splitPathTokens(name)
  for seg in segs:
    if seg in ["floor", "ground", "yard_floor", "walnut_floor", "terrain",
               "tarmac", "apron", "slab", "road", "pavement", "runway",
               "soil", "sand_bed", "sandbed", "foundation", "subfloor",
               "grout", "street_facade", "street_backdrop", "country"]:
      return true
    if seg.startsWith("floor_") or seg.endsWith("_floor") or
       seg.startsWith("ground_") or seg.endsWith("_ground") or
       seg.startsWith("terrain_") or seg.startsWith("tarmac_") or
       seg.startsWith("slab_") or seg.endsWith("_slab") or
       seg.startsWith("grout_") or seg.startsWith("tile_"):
      return true
  if "yard_floor" in low or "walnut_floor" in low or "sand_bed" in low:
    return true
  false

func isRoomOrArchitectureName(name: string): bool =
  if isGroundOrFloorName(name): return true
  let segs = splitPathTokens(name)
  for seg in segs:
    if seg in ["room", "set", "wall", "ceiling", "coffered_ceiling",
               "cupola_dome", "dome_spandrel_deck", "chandelier", "hearth",
               "street_backdrop", "sky_haze", "sky", "backdrop", "cyclorama",
               "stage_bg", "scenery", "architecture", "wall_body",
               "plaster_core", "sill_apron", "skirting", "dado_rail",
               "dado_wood", "mezz_slab", "mezz_cornice", "mezz_balustrade",
               "boiserie_mirror"]:
      return true
    if seg.startsWith("wall_") or seg.startsWith("vault_") or
       seg.startsWith("room.") or seg.startsWith("set.") or
       seg.startsWith("room_") or seg.startsWith("win_") or
       seg.startsWith("drape_") or seg.startsWith("wainscot_") or
       seg.startsWith("mezz_") or seg.startsWith("sconce_") or
       seg.startsWith("street_") or seg.startsWith("env_") or
       seg.startsWith("world_"):
      return true
  false

func isSkyOrTerrainName(name: string): bool =
  let segs = splitPathTokens(name)
  for seg in segs:
    if seg in ["sky", "sky_haze", "backdrop", "terrain", "horizon", "valley",
               "mountain", "ocean", "sea", "ground", "yard_floor", "tarmac",
               "street_backdrop", "street_facade", "cyclorama", "country"]:
      return true
    if seg.startsWith("terrain_") or seg.startsWith("sky_") or
       seg.startsWith("mountain_") or seg.startsWith("valley_"):
      return true
  false

func isExplicitLightCardName(name: string): bool =
  let low = name.toLowerAscii()
  for kw in ["softbox", "light_card", "lightcard", "light_panel", "lightpanel",
             "refl_card", "reflection_card", "key_card", "fill_card", "rim_card",
             "bounce_card", "studio_light", "overhead_light", "strip_light",
             "strip_softbox", "diffuser", "key_panel", "fill_panel", "rim_panel"]:
    if kw in low:
      return true
  let segs = splitPathTokens(name)
  if segs.len >= 2 and segs[^1] == "source":
    return true
  false

func isDecorativePracticalName(name: string): bool =
  if isExplicitLightCardName(name):
    return false
  let low = name.toLowerAscii()
  for kw in ["sconce", "chandelier", "candle", "flame", "hearth", "fireplace",
             "sky_haze", "sky", "backdrop", "spark", "ember", "cornea", "eye",
             "sclera", "iris", "pupil", "mouth", "mandible", "tongue", "teeth",
             "tooth", "gum", "palate", "throat", "lip", "lamp_globe", "bulb",
             "tail_lamp", "headlamp", "headlight", "taillight", "strobe",
             "beacon", "nav_light", "dial", "gauge", "indicator", "panel_led",
             "filament"]:
    if kw in low:
      return true
  false

func isDynamicParticleOrEjectaName(name: string): bool =
  let low = name.toLowerAscii()
  for kw in ["spark", "ejecta", "particle", "ember", "droplet", "spray",
             "mote", "puff", "plume", "muzzle_flash", "confetti", "raindrop",
             "snowflake", "shell_casing"]:
    if kw in low:
      return true
  false

func isWheelOrTireToken(tok: string): bool =
  for kw in ["tire", "tyre", "wheel", "tread"]:
    if kw in tok:
      return true
  false

func isContactFootOrWheelToken(tok: string): bool =
  if isWheelOrTireToken(tok):
    return true
  for kw in ["foot", "feet", "boot", "shoe", "sole", "heel", "toe",
             "hoof", "paw", "claw", "skid", "footpad"]:
    if kw in tok:
      return true
  false

func isVehicleBodyOrChassisToken(tok: string): bool =
  for kw in ["chassis", "body", "hull", "fuselage", "car_body", "vehicle",
             "fender", "bumper", "hood", "bonnet", "roof", "door", "trunk",
             "clamshell", "diffuser", "spoiler", "cabin", "cockpit", "cab",
             "trailer", "carriage", "elevator", "platform", "sled"]:
    if kw in tok:
      return true
  false

func classifyGroundedContactPart(name: string): tuple[isContact: bool, isWheel: bool] =
  let segs = splitPathTokens(name)
  if segs.len == 0:
    return (false, false)
  let leaf = segs[^1]
  if isContactFootOrWheelToken(leaf):
    return (true, isWheelOrTireToken(leaf))
  if isVehicleBodyOrChassisToken(leaf):
    return (false, false)
  # Check ancestor tokens when the leaf is a generic sub-mesh (e.g. "foot_l/mesh").
  for i in countdown(segs.high - 1, 0):
    if isContactFootOrWheelToken(segs[i]):
      return (true, isWheelOrTireToken(segs[i]))
  (false, false)

func isMirroredLimbName(name: string): bool =
  let segs = splitPathTokens(name)
  for seg in segs:
    if seg.startsWith("palm") or seg.startsWith("hand") or seg.startsWith("finger") or
       seg.startsWith("thumb") or seg.startsWith("shoe") or seg.startsWith("foot") or
       seg.startsWith("ear"):
      return true
  false

func matchesAnyPrefix(name: string, prefixes: openArray[string]): bool =
  let clean = name.strip(chars = {'/'})
  for rawP in prefixes:
    let p = rawP.strip(chars = {'/'})
    if p.len == 0: continue
    if clean == p or clean.startsWith(p & "/") or clean.startsWith(p & ".") or
       name.startsWith(rawP):
      return true
  false

func assemblyKey(name: string): string =
  let clean = name.toLowerAscii().strip(chars = {'/'})
  if clean.len == 0: return ""
  let slashIdx = clean.find('/')
  let top = if slashIdx >= 0: clean[0 ..< slashIdx] else: clean
  let dotIdx = top.find('.')
  if dotIdx > 0: top[0 ..< dotIdx] else: top

func isBondedOrConnectorPiece(name: string): bool =
  let segs = splitPathTokens(name)
  for seg in segs:
    if seg in ["joint", "hinge", "pin", "bolt", "rivet", "fastener", "weld",
               "connecting_rod", "skeleton", "bone", "proxy", "collider", "hitbox"]:
      return true
    if seg.startsWith("joint_") or seg.endsWith("_joint") or
       seg.startsWith("bolt_") or seg.endsWith("_bolt") or
       seg.startsWith("rivet_") or seg.endsWith("_rivet") or
       seg.startsWith("fastener_") or seg.endsWith("_fastener") or
       seg.startsWith("weld_") or seg.endsWith("_weld") or
       seg.startsWith("bone_") or seg.endsWith("_bone") or
       seg.startsWith("skeleton_") or seg.endsWith("_skeleton"):
      return true
  false

func normalizeAssemblyPair(a, b: string): (string, string) {.inline.} =
  let la = a.toLowerAscii()
  let lb = b.toLowerAscii()
  if la <= lb: (la, lb) else: (lb, la)

func formatAzimuthTag(az: float32): string =
  let rounded = round(az)
  if abs(az - rounded) < 1e-3'f32:
    "az_" & $int(rounded)
  else:
    "az_" & formatFloat(az, ffDecimal, 1).replace(".", "p")

func isEmissiveFinish(f: Finish): bool {.inline.} =
  (f.glow[0] + f.glow[1] + f.glow[2] > 0.01'f32) or (f.emitterKelvin > 0'f32)

func linearDet3x3(m: Affine[Local, World]): float32 {.inline.} =
  let
    a = m.cols[0][0]
    b = m.cols[1][0]
    c = m.cols[2][0]
    d = m.cols[0][1]
    e = m.cols[1][1]
    f = m.cols[2][1]
    g = m.cols[0][2]
    h = m.cols[1][2]
    i = m.cols[2][2]
  a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g)

type
  ProjectedBox = object
    anyInFront: bool
    inViewport: bool
    minU, maxU, minV, maxV: float32
    minDepth, maxDepth: float32

const AabbEdges: array[12, array[2, int]] = [
  [0, 1], [2, 3], [4, 5], [6, 7],
  [0, 2], [1, 3], [4, 6], [5, 7],
  [0, 4], [1, 5], [2, 6], [3, 7],
]

func projectBoxToViewport(
    minPt, maxPt: Vec3,
    eye, fwd, right, up: Vec3,
    tanHalfH, tanHalfV, nearPlane: float32
): ProjectedBox =
  result = ProjectedBox(
    anyInFront: false,
    inViewport: false,
    minU: Inf.float32,
    maxU: -Inf.float32,
    minV: Inf.float32,
    maxV: -Inf.float32,
    minDepth: Inf.float32,
    maxDepth: -Inf.float32,
  )
  var camPts: array[8, Vec3]
  for idx in 0 .. 7:
    let wx = if (idx and 1) != 0: maxPt[0] else: minPt[0]
    let wy = if (idx and 2) != 0: maxPt[1] else: minPt[1]
    let wz = if (idx and 4) != 0: maxPt[2] else: minPt[2]
    let d = vec3(wx - eye[0], wy - eye[1], wz - eye[2])
    camPts[idx] = vec3(dot(d, right), dot(d, up), dot(d, fwd))

  template addSample(p: Vec3) =
    let z = p[2]
    if z >= nearPlane and isFinite(z) and isFinite(p[0]) and isFinite(p[1]):
      let mark: ScreenMark = (
        0.5'f32 + p[0] / (2.0'f32 * z * tanHalfH),
        0.5'f32 - p[1] / (2.0'f32 * z * tanHalfV),
        z
      )
      if isFinite(mark.x) and isFinite(mark.y):
        result.anyInFront = true
        result.minU = min(result.minU, mark.x)
        result.maxU = max(result.maxU, mark.x)
        result.minV = min(result.minV, mark.y)
        result.maxV = max(result.maxV, mark.y)
        result.minDepth = min(result.minDepth, mark.depth)
        result.maxDepth = max(result.maxDepth, mark.depth)

  for idx in 0 .. 7:
    addSample(camPts[idx])

  # Clip AABB edges against the near plane so boxes straddling the camera plane project accurately.
  for e in AabbEdges:
    let a = camPts[e[0]]
    let b = camPts[e[1]]
    let aIn = a[2] >= nearPlane
    let bIn = b[2] >= nearPlane
    if aIn != bIn:
      let dz = b[2] - a[2]
      if abs(dz) > 1e-7'f32:
        let t = clamp((nearPlane - a[2]) / dz, 0'f32, 1'f32)
        let hit = vec3(
          a[0] + (b[0] - a[0]) * t,
          a[1] + (b[1] - a[1]) * t,
          nearPlane,
        )
        addSample(hit)

  if result.anyInFront:
    result.inViewport =
      result.maxU >= 0.0'f32 and result.minU <= 1.0'f32 and
      result.maxV >= 0.0'f32 and result.minV <= 1.0'f32

func aabbOverlapGap(aMin, aMax, bMin, bMax: Vec3): float32 {.inline.} =
  let gx = max(aMin[0] - bMax[0], bMin[0] - aMax[0])
  let gy = max(aMin[1] - bMax[1], bMin[1] - aMax[1])
  let gz = max(aMin[2] - bMax[2], bMin[2] - aMax[2])
  max(gx, max(gy, gz))

func isFlushVerticalRestingContact(aMin, aMax, bMin, bMax: Vec3, tol = 0.004'f32): bool {.inline.} =
  ## True when one box rests vertically on top of the other with flush opposing Y bounds
  ## (within `tol`, default 4 mm) and shallow overall overlap (<= `tol`).
  let aCy = (aMin[1] + aMax[1]) * 0.5'f32
  let bCy = (bMin[1] + bMax[1]) * 0.5'f32
  let aOnB = (aCy > bCy) and abs(aMin[1] - bMax[1]) <= tol and
             aMax[1] >= bMax[1] - tol and bMin[1] <= aMin[1] + tol
  let bOnA = (bCy > aCy) and abs(bMin[1] - aMax[1]) <= tol and
             bMax[1] >= aMax[1] - tol and aMin[1] <= bMin[1] + tol
  if not (aOnB or bOnA):
    return false
  aabbOverlapGap(aMin, aMax, bMin, bMax) >= -tol

func estimateVolumeSigma(v: HeterogeneousVolume, tick: Tick): float32 =
  if v.density == nil:
    return v.majorant
  let lo = v.low
  let hi = v.high
  let mid = (lo + hi) * 0.5'f32
  var sum = evalDensity(v, mid, tick)
  var count = 1
  for ix in [0.25'f32, 0.75'f32]:
    for iy in [0.25'f32, 0.75'f32]:
      for iz in [0.25'f32, 0.75'f32]:
        let p = vec3(
          lo[0] + (hi[0] - lo[0]) * ix,
          lo[1] + (hi[1] - lo[1]) * iy,
          lo[2] + (hi[2] - lo[2]) * iz,
        )
        sum += evalDensity(v, p, tick)
        inc count
  let avg = sum / float32(count)
  if avg > 1e-6'f32: avg else: v.majorant * 0.5'f32

# ---------------------------------------------------------------------------
# 2. Core Frame Auditor (`auditExposure`)
# ---------------------------------------------------------------------------

proc auditExposure*(
    ex: Exposure,
    frame = 0,
    floorY = 0.0'f32,
    minGapM = 0.002'f32,
    maxVolumeTau = 1.5'f32,
    checkLightIntrusion = true,
    subjectPrefixes: openArray[string] = @[],
    checkInterference = true,
    shotName = "",
    aspect = 16.0'f32 / 9.0'f32,
    bondedPairs: openArray[(string, string)] = @[]
): FrameAuditReport =
  ## Run zero-ray-tracing geometric, clearance, framing, light-card intrusion,
  ## and volumetric optical-depth checks on a single evaluated `Exposure`.
  result = FrameAuditReport(
    frame: frame,
    pieceCount: ex.art.pieces.len,
    totalTris: 0,
    globalMinY: Inf.float32,
    globalMaxY: -Inf.float32,
    pieces: newSeqOfCap[PieceBoundsReport](ex.art.pieces.len),
    framing: CameraFramingReport(
      shotName: shotName,
      cameraPos: ex.art.camera.eye.rawVec3,
    ),
    maxEstimatedTau: 0.0'f32,
    issues: @[],
  )

  type PieceMeta = object
    pieceIdx: int
    validBounds: bool
    isRoom: bool
    isGround: bool
    isSky: bool
    isEmissive: bool
    isLightCardCandidate: bool
    key: string

  var metas = newSeq[PieceMeta](ex.art.pieces.len)

  # -------------------------------------------------------------------------
  # Pass 1: Grounding, NaN/Inf, Degenerate/Absurd Scale & Normal Sanity
  # -------------------------------------------------------------------------
  for idx, piece in ex.art.pieces:
    let name = string(piece.id)
    let isEmissive = isEmissiveFinish(piece.finish)
    let isGround = isGroundOrFloorName(name)
    let isRoom = isRoomOrArchitectureName(name)
    let isSky = isSkyOrTerrainName(name)
    let isLightCard = isEmissive and not isDecorativePracticalName(name)

    metas[idx] = PieceMeta(
      pieceIdx: idx,
      validBounds: false,
      isRoom: isRoom,
      isGround: isGround,
      isSky: isSky,
      isEmissive: isEmissive,
      isLightCardCandidate: isLightCard,
      key: assemblyKey(name),
    )

    if not isFinite(piece.toWorld):
      result.issues.add PreflightIssue(
        severity: pfError,
        code: "NON_FINITE_TRANSFORM",
        frame: frame,
        piece: name,
        message: "Piece '" & name & "' has a NaN/Inf world transform matrix",
        hint: "Check pose construction, division by zero, or rigid-body solver output",
      )
      result.pieces.add PieceBoundsReport(
        name: name,
        minPt: vec3(0, 0, 0),
        maxPt: vec3(0, 0, 0),
        size: vec3(0, 0, 0),
        triCount: 0,
        isEmissive: isEmissive,
      )
      continue

    if piece.mesh == nil or (piece.mesh.vertices.len == 0 and piece.mesh.curveVertices.len == 0):
      result.issues.add PreflightIssue(
        severity: pfWarn,
        code: "EMPTY_PIECE",
        frame: frame,
        piece: name,
        message: "Piece '" & name & "' has an empty mesh (0 vertices)",
        hint: "Remove empty piece or verify mesh generator parameters",
      )
      result.pieces.add PieceBoundsReport(
        name: name,
        minPt: vec3(0, 0, 0),
        maxPt: vec3(0, 0, 0),
        size: vec3(0, 0, 0),
        triCount: 0,
        isEmissive: isEmissive,
      )
      continue

    var lo = vec3(Inf.float32, Inf.float32, Inf.float32)
    var hi = vec3(-Inf.float32, -Inf.float32, -Inf.float32)
    var hasNonFinite = false
    let triCount = piece.mesh.triangles.len
    result.totalTris += triCount

    if piece.mesh.vertices.len > 0:
      for v in piece.mesh.vertices:
        let wp = apply(piece.toWorld, v).rawVec3
        if not isFinite(wp):
          hasNonFinite = true
          break
        for k in 0 .. 2:
          if wp[k] < lo[k]: lo[k] = wp[k]
          if wp[k] > hi[k]: hi[k] = wp[k]
    else:
      for cv in piece.mesh.curveVertices:
        let wp = apply(piece.toWorld, localPoint(cv[0], cv[1], cv[2])).rawVec3
        if not isFinite(wp):
          hasNonFinite = true
          break
        for k in 0 .. 2:
          if wp[k] < lo[k]: lo[k] = wp[k]
          if wp[k] > hi[k]: hi[k] = wp[k]

    if hasNonFinite:
      result.issues.add PreflightIssue(
        severity: pfError,
        code: "NAN_VERTEX",
        frame: frame,
        piece: name,
        message: "Piece '" & name & "' contains NaN or Inf vertex coordinates",
        hint: "Inspect mesh deformation, skinning, or pose transforms for division by zero",
      )
      result.pieces.add PieceBoundsReport(
        name: name,
        minPt: vec3(0, 0, 0),
        maxPt: vec3(0, 0, 0),
        size: vec3(0, 0, 0),
        triCount: triCount,
        isEmissive: isEmissive,
      )
      continue

    let sz = hi - lo
    metas[idx].validBounds = true
    result.globalMinY = min(result.globalMinY, lo[1])
    result.globalMaxY = max(result.globalMaxY, hi[1])
    result.pieces.add PieceBoundsReport(
      name: name,
      minPt: lo,
      maxPt: hi,
      size: sz,
      triCount: triCount,
      isEmissive: isEmissive,
    )

    # Normal & winding sanity checks (fast strided sampling on huge meshes)
    let det = linearDet3x3(piece.toWorld)
    if det < -1e-6'f32 and not isMirroredLimbName(name):
      result.issues.add PreflightIssue(
        severity: pfWarn,
        code: "NEGATIVE_SCALE_WINDING",
        frame: frame,
        piece: name,
        message: "Piece '" & name & "' has negative-determinant transform (det=" & fmtF(det, 4) & "), flipping triangle winding",
        hint: "Avoid odd-axis negative scaling or flip triangle winding after mirroring",
      )

    if triCount > 0 and piece.mesh.normals.len == piece.mesh.vertices.len:
      var invalidNorm = false
      var sampled = 0
      var inverted = 0
      let stride = max(1, triCount div 256)
      var ti = 0
      while ti < triCount:
        let t = piece.mesh.triangles[ti]
        if t[0] >= 0 and t[1] >= 0 and t[2] >= 0 and
           t[0].int < piece.mesh.vertices.len and
           t[1].int < piece.mesh.vertices.len and
           t[2].int < piece.mesh.vertices.len:
          let n0 = piece.mesh.normals[t[0]].rawVec3
          let n1 = piece.mesh.normals[t[1]].rawVec3
          let n2 = piece.mesh.normals[t[2]].rawVec3
          if not isFinite(n0) or not isFinite(n1) or not isFinite(n2):
            invalidNorm = true
            break
          let v0 = piece.mesh.vertices[t[0]].rawVec3
          let v1 = piece.mesh.vertices[t[1]].rawVec3
          let v2 = piece.mesh.vertices[t[2]].rawVec3
          let gn = cross(v1 - v0, v2 - v0)
          let gnLen = length(gn)
          if gnLen > 1e-10'f32:
            let avgN = n0 + n1 + n2
            let avgLen = length(avgN)
            if avgLen > 1e-7'f32:
              inc sampled
              let align = dot(gn, avgN) / (gnLen * avgLen)
              if align < -0.1'f32:
                inc inverted
        ti += stride
      if invalidNorm:
        result.issues.add PreflightIssue(
          severity: pfError,
          code: "INVALID_NORMAL",
          frame: frame,
          piece: name,
          message: "Piece '" & name & "' has non-finite vertex normal(s)",
          hint: "Recompute normals via mesh validation or fix degenerate polygons",
        )
      elif sampled >= 4 and float32(inverted) / float32(sampled) > 0.60'f32:
        result.issues.add PreflightIssue(
          severity: pfWarn,
          code: "INVERTED_NORMALS",
          frame: frame,
          piece: name,
          message: "Piece '" & name & "' has inverted vertex normals (" & $inverted & "/" & $sampled & " sampled faces oppose geometric winding)",
          hint: "Reverse triangle winding or recompute outward normals",
        )

    # Grounding check (below-floor penetration on non-ground/non-room pieces)
    if not isGround and not isRoom and lo[1] < floorY - 0.008'f32:
      let depthM = floorY - lo[1]
      let depthMm = depthM * 1000.0'f32
      let sev = if depthMm >= 50.0'f32: pfError else: pfWarn
      result.issues.add PreflightIssue(
        severity: sev,
        code: "BELOW_FLOOR",
        frame: frame,
        piece: name,
        message: "Piece '" & name & "' sinks " & fmtF(depthMm, 1) & " mm below floorY=" &
          fmtF(floorY, 3) & "m (minY=" & fmtF(lo[1], 3) & "m)",
        hint: "Raise '" & name & "' Y by +" & fmtF(depthM, 3) & " m (" & fmtF(depthMm, 1) &
          " mm) or ground via groundY / GroundedRigPlan",
      )

    # Scale sanity check
    let maxDim = max(sz[0], max(sz[1], sz[2]))
    if not isSky and not isGround and maxDim > 500.0'f32:
      result.issues.add PreflightIssue(
        severity: pfWarn,
        code: "ABSURD_SCALE",
        frame: frame,
        piece: name,
        message: "Piece '" & name & "' spans " & fmtF(maxDim, 1) & " m (> 500 m); check metric scale",
        hint: "Sculpt uses metres (1.0 = 1m); verify mm/cm conversion on imported or procedural geometry",
      )
    elif triCount > 0 and maxDim < 1e-5'f32:
      result.issues.add PreflightIssue(
        severity: pfWarn,
        code: "DEGENERATE_SCALE",
        frame: frame,
        piece: name,
        message: "Piece '" & name & "' has near-zero extent (" & fmtF(maxDim * 1000.0'f32, 4) & " mm)",
        hint: "Check mesh scale or collapsed transform",
      )

  if result.pieces.len == 0 or not isFinite(result.globalMinY):
    result.globalMinY = 0.0'f32
    result.globalMaxY = 0.0'f32

  # -------------------------------------------------------------------------
  # Pass 2: Assembly Interference (AABB Broadphase + `clearance.nim` SAT)
  # -------------------------------------------------------------------------
  if checkInterference:
    var bondedSet = initHashSet[(string, string)]()
    for bp in bondedPairs:
      bondedSet.incl normalizeAssemblyPair(bp[0], bp[1])

    var restingReported = initHashSet[(string, string)]()
    const FlushRestingTolM = 0.004'f32

    var candidates: seq[int]
    for idx in 0 ..< ex.art.pieces.len:
      let m = metas[idx]
      if not m.validBounds or m.isRoom or m.isGround or m.isSky or m.isLightCardCandidate:
        continue
      if result.pieces[idx].triCount == 0:
        continue
      candidates.add idx

    var hullCache = newSeq[ClearanceHull](ex.art.pieces.len)
    var hullBuilt = newSeq[bool](ex.art.pieces.len)
    var interferenceCount = 0
    const MaxInterferenceReports = 24

    for ci in 0 ..< candidates.len:
      if interferenceCount >= MaxInterferenceReports: break
      let i = candidates[ci]
      let keyI = metas[i].key
      let bI = result.pieces[i]
      for cj in (ci + 1) ..< candidates.len:
        if interferenceCount >= MaxInterferenceReports: break
        let j = candidates[cj]
        let keyJ = metas[j].key
        if keyI.len > 0 and keyI == keyJ:
          continue
        if keyI.len > 0 and keyJ.len > 0 and normalizeAssemblyPair(keyI, keyJ) in bondedSet:
          continue
        let bJ = result.pieces[j]
        let broadGap = aabbOverlapGap(bI.minPt, bI.maxPt, bJ.minPt, bJ.maxPt)
        if broadGap >= -minGapM:
          continue

        if not hullBuilt[i]:
          hullCache[i] = clearanceHull(ex.art.pieces[i])
          hullBuilt[i] = true
        if not hullBuilt[j]:
          hullCache[j] = clearanceHull(ex.art.pieces[j])
          hullBuilt[j] = true

        let satBound = max(broadGap, clearanceBound(hullCache[i], hullCache[j]))
        if satBound < -minGapM:
          let overlapMm = (-satBound) * 1000.0'f32
          if isFlushVerticalRestingContact(bI.minPt, bI.maxPt, bJ.minPt, bJ.maxPt, FlushRestingTolM) and
             (-satBound) <= FlushRestingTolM:
            let pairKey = normalizeAssemblyPair(
              if keyI.len > 0: keyI else: bI.name,
              if keyJ.len > 0: keyJ else: bJ.name,
            )
            if pairKey notin restingReported:
              restingReported.incl pairKey
              result.issues.add PreflightIssue(
                severity: pfInfo,
                code: "RESTING_CONTACT",
                frame: frame,
                piece: bI.name & " <-> " & bJ.name,
                message: "Flush vertical resting contact between '" & bI.name & "' and '" & bJ.name &
                  "' (overlap ~" & fmtF(overlapMm, 1) & " mm <= 4.0 mm)",
                hint: "Expected resting support contact; add to bondedPairs if you want to silence this info note",
              )
          else:
            inc interferenceCount
            result.issues.add PreflightIssue(
              severity: pfWarn,
              code: "ASSEMBLY_INTERFERENCE",
              frame: frame,
              piece: bI.name & " <-> " & bJ.name,
              message: "Assemblies '" & bI.name & "' and '" & bJ.name &
                "' interpenetrate by ~" & fmtF(overlapMm, 1) & " mm (SAT bound=" & fmtF(satBound, 4) & "m)",
              hint: "Separate '" & bI.name & "' and '" & bJ.name & "' by at least " &
                fmtF(overlapMm, 1) & " mm or check prop/actor placement",
            )

    # Pass 2b: Triangle-level Dressed-Mesh Crossing Audit via `clearance.assemblyCrossings`
    var groupById = initTable[string, string](candidates.len * 2)
    var pieceIdxByName = initTable[string, int](candidates.len * 2)
    for idx in candidates:
      let b = result.pieces[idx]
      pieceIdxByName[b.name] = idx
      let key = metas[idx].key
      if key.len == 0 or isBondedOrConnectorPiece(b.name):
        continue
      if ex.art.pieces[idx].mesh == nil or ex.art.pieces[idx].mesh.vertices.len == 0:
        continue
      groupById[b.name] = key

    if groupById.len >= 2:
      let crossings = assemblyCrossings(
        ex.art,
        proc(id: string): string =
          groupById.getOrDefault(id, "")
      )
      var crossingCount = 0
      const MaxCrossingReports = 24
      for hit in crossings:
        if crossingCount >= MaxCrossingReports: break
        let pairKey = normalizeAssemblyPair(hit.first, hit.second)
        if pairKey in bondedSet:
          continue
        let idxA = pieceIdxByName.getOrDefault(hit.pieceA, -1)
        let idxB = pieceIdxByName.getOrDefault(hit.pieceB, -1)
        if idxA >= 0 and idxB >= 0 and
           isFlushVerticalRestingContact(
             result.pieces[idxA].minPt, result.pieces[idxA].maxPt,
             result.pieces[idxB].minPt, result.pieces[idxB].maxPt,
             FlushRestingTolM
           ):
          if pairKey notin restingReported:
            restingReported.incl pairKey
            result.issues.add PreflightIssue(
              severity: pfInfo,
              code: "RESTING_CONTACT",
              frame: frame,
              piece: hit.pieceA & " <-> " & hit.pieceB,
              message: "Flush vertical resting contact between '" & hit.first & "' (" & hit.pieceA &
                ") and '" & hit.second & "' (" & hit.pieceB & ")",
              hint: "Expected resting support contact; add (" & hit.first & ", " & hit.second &
                ") to bondedPairs if you want to silence this info note",
            )
          continue
        inc crossingCount
        result.issues.add PreflightIssue(
          severity: pfWarn,
          code: "DRESSED_MESH_CROSSING",
          frame: frame,
          piece: hit.pieceA & " <-> " & hit.pieceB,
          message: "Dressed hero assemblies '" & hit.first & "' (" & hit.pieceA &
            ") and '" & hit.second & "' (" & hit.pieceB & ") have intersecting/touching triangles",
          hint: "Separate '" & hit.pieceA & "' and '" & hit.pieceB &
            "' to clear triangle contact or list (" & hit.first & ", " & hit.second & ") in bondedPairs",
        )

  # -------------------------------------------------------------------------
  # Pass 3: Camera Framing & Studio Light-Card Frustum Intrusion
  # -------------------------------------------------------------------------
  let cam = ex.art.camera
  let eye = cam.eye.rawVec3
  result.framing.cameraPos = eye
  result.framing.cameraBelowFloor = isFinite(eye[1]) and (eye[1] < floorY + 0.02'f32)
  if result.framing.cameraBelowFloor:
    result.issues.add PreflightIssue(
      severity: pfError,
      code: "CAMERA_BELOW_FLOOR",
      frame: frame,
      piece: "camera",
      message: "Camera eye Y=" & fmtF(eye[1], 3) & "m is at/below floor (floorY=" &
        fmtF(floorY, 3) & "m + 0.02m clearance)",
      hint: "Raise camera eye.y above " & fmtF(floorY + 0.05'f32, 3) & "m",
    )

  var basisValid = false
  var fwd, right, up: Vec3
  var tanHalfV = 0.5'f32
  var tanHalfH = 0.5'f32 * aspect
  var nearPlane = 0.01'f32
  var hasSubject = false
  var subjMaxDepth = 0.0'f32
  var subjCenterAcc = vec3(0, 0, 0)
  var subjectCount = 0

  let basisRep = cameraBasis(cam)
  if basisRep.issues.len > 0:
    result.issues.add PreflightIssue(
      severity: pfError,
      code: "INVALID_CAMERA",
      frame: frame,
      piece: "camera",
      message: basisRep.issues[0].message,
      hint: basisRep.issues[0].hint,
    )
  else:
    basisValid = true
    fwd = basisRep.value.forward.rawVec3
    right = basisRep.value.right.rawVec3
    up = basisRep.value.correctedUp.rawVec3
    tanHalfV = tan(cam.vfovRad * 0.5'f32)
    let safeAspect = if isFinite(aspect) and aspect > 0.01'f32: aspect else: 16.0'f32 / 9.0'f32
    tanHalfH = tanHalfV * safeAspect
    nearPlane = max(cam.nearM, 0.01'f32)

    var subjMinU = Inf.float32
    var subjMaxU = -Inf.float32
    var subjMinV = Inf.float32
    var subjMaxV = -Inf.float32
    var subjMinDepth = Inf.float32
    subjMaxDepth = -Inf.float32
    var anySubjectInFront = false
    var anySubjectVisible = false

    for idx in 0 ..< ex.art.pieces.len:
      let m = metas[idx]
      if not m.validBounds: continue
      let b = result.pieces[idx]
      let isSubject =
        if subjectPrefixes.len > 0:
          matchesAnyPrefix(b.name, subjectPrefixes)
        else:
          (not m.isRoom) and (not m.isGround) and (not m.isSky) and (not m.isLightCardCandidate)
      if not isSubject: continue
      inc subjectCount
      subjCenterAcc = subjCenterAcc + (b.minPt + b.maxPt) * 0.5'f32
      let proj = projectBoxToViewport(b.minPt, b.maxPt, eye, fwd, right, up, tanHalfH, tanHalfV, nearPlane)
      if proj.anyInFront:
        anySubjectInFront = true
        subjMinU = min(subjMinU, proj.minU)
        subjMaxU = max(subjMaxU, proj.maxU)
        subjMinV = min(subjMinV, proj.minV)
        subjMaxV = max(subjMaxV, proj.maxV)
        subjMinDepth = min(subjMinDepth, proj.minDepth)
        subjMaxDepth = max(subjMaxDepth, proj.maxDepth)
        if proj.inViewport:
          anySubjectVisible = true

    hasSubject = subjectCount > 0
    if hasSubject:
      let subjCenter = subjCenterAcc * (1.0'f32 / float32(subjectCount))
      if anySubjectInFront:
        let extX = max(abs(2.0'f32 * subjMinU - 1.0'f32), abs(2.0'f32 * subjMaxU - 1.0'f32))
        let extY = max(abs(2.0'f32 * subjMinV - 1.0'f32), abs(2.0'f32 * subjMaxV - 1.0'f32))
        result.framing.maxExtent = max(extX, extY)
      else:
        result.framing.maxExtent = 999.0'f32
      if anySubjectVisible:
        let cMinU = clamp(subjMinU, 0.0'f32, 1.0'f32)
        let cMaxU = clamp(subjMaxU, 0.0'f32, 1.0'f32)
        let cMinV = clamp(subjMinV, 0.0'f32, 1.0'f32)
        let cMaxV = clamp(subjMaxV, 0.0'f32, 1.0'f32)
        result.framing.subjectCoverageX = max(0.0'f32, cMaxU - cMinU)
        result.framing.subjectCoverageY = max(0.0'f32, cMaxV - cMinV)

        if subjMinU < -0.02'f32: result.framing.clippedEdges.add "left"
        if subjMaxU > 1.02'f32: result.framing.clippedEdges.add "right"
        if subjMinV < -0.02'f32: result.framing.clippedEdges.add "top"
        if subjMaxV > 1.02'f32: result.framing.clippedEdges.add "bottom"

        let heavilyClipped =
          subjMinU < -0.08'f32 or subjMaxU > 1.08'f32 or
          subjMinV < -0.08'f32 or subjMaxV > 1.08'f32 or
          result.framing.clippedEdges.len >= 2
        if heavilyClipped:
          result.issues.add PreflightIssue(
            severity: pfWarn,
            code: "SUBJECT_CLIPPED",
            frame: frame,
            piece: "camera",
            message: "Subject is clipped past frame edge(s): " & result.framing.clippedEdges.join(", ") &
              " (coverage " & fmtF(result.framing.subjectCoverageX * 100.0'f32, 1) & "% x " &
              fmtF(result.framing.subjectCoverageY * 100.0'f32, 1) & "%)",
            hint: "Pull camera back, widen lens (lower mm), or recenter aim toward (" &
              fmtF(subjCenter[0], 2) & ", " & fmtF(subjCenter[1], 2) & ", " & fmtF(subjCenter[2], 2) & ")",
          )
      else:
        result.framing.subjectCoverageX = 0.0'f32
        result.framing.subjectCoverageY = 0.0'f32
        result.issues.add PreflightIssue(
          severity: pfError,
          code: "SUBJECT_OFF_SCREEN",
          frame: frame,
          piece: "camera",
          message: "All " & $subjectCount & " subject piece(s) are completely outside the camera frustum" &
            (if shotName.len > 0: " (shot '" & shotName & "')" else: ""),
          hint: "Aim camera target toward subject center (" &
            fmtF(subjCenter[0], 2) & ", " & fmtF(subjCenter[1], 2) & ", " & fmtF(subjCenter[2], 2) &
            ") or pull camera back",
        )

    # Studio Light-Card Frustum Intrusion
    if checkLightIntrusion:
      for idx in 0 ..< ex.art.pieces.len:
        let m = metas[idx]
        if not m.validBounds or not m.isLightCardCandidate: continue
        let b = result.pieces[idx]
        let explicitCard = isExplicitLightCardName(b.name)
        let cardMaxDim = max(b.size[0], max(b.size[1], b.size[2]))
        let g = ex.art.pieces[idx].finish.glow
        let glowSum = g[0] + g[1] + g[2]
        if not explicitCard and (cardMaxDim < 0.12'f32 or glowSum < 0.5'f32):
          continue
        let proj = projectBoxToViewport(b.minPt, b.maxPt, eye, fwd, right, up, tanHalfH, tanHalfV, nearPlane)
        if not proj.inViewport: continue
        if proj.minDepth >= cam.farM: continue
        let inFrontOfSubject =
          (not hasSubject) or
          (not isFinite(subjMaxDepth)) or
          (proj.minDepth <= subjMaxDepth + 0.5'f32) or
          explicitCard
        if inFrontOfSubject:
          result.framing.lightCardIntrusions.add b.name
          result.issues.add PreflightIssue(
            severity: pfWarn,
            code: "LIGHT_CARD_IN_FRAME",
            frame: frame,
            piece: b.name,
            message: "Emissive studio light card '" & b.name & "' intrudes into camera frustum at depth " &
              fmtF(proj.minDepth, 2) & "m (NDC u=[" & fmtF(clamp(proj.minU, 0'f32, 1'f32), 2) & ".." &
              fmtF(clamp(proj.maxU, 0'f32, 1'f32), 2) & "], v=[" &
              fmtF(clamp(proj.minV, 0'f32, 1'f32), 2) & ".." & fmtF(clamp(proj.maxV, 0'f32, 1'f32), 2) & "])",
            hint: "Move light card outside camera frustum or disable primary visibility",
          )

  # -------------------------------------------------------------------------
  # Pass 4: Volumetric Optical-Depth Sanity (tau = density * thickness)
  # -------------------------------------------------------------------------
  template checkTau(volName: string, tau, thicknessM: float32) =
    if isFinite(tau) and tau > result.maxEstimatedTau:
      result.maxEstimatedTau = tau
    if isFinite(tau) and tau > maxVolumeTau:
      let safeThick = max(0.05'f32, thicknessM)
      let recSigma = calibratedDustDensity(targetTau = 0.45'f32, cloudThicknessM = safeThick)
      let trans = exp(-tau)
      result.issues.add PreflightIssue(
        severity: pfWarn,
        code: "OPAQUE_VOLUME_TAU",
        frame: frame,
        piece: volName,
        message: "Volume '" & volName & "' has optical depth tau=" & fmtF(tau, 2) &
          " (> maxVolumeTau=" & fmtF(maxVolumeTau, 2) & ", transmittance=" & fmtF(trans * 100.0'f32, 1) &
          "%) and risks rendering as an opaque grey wall",
        hint: "Use calibratedDustDensity(targetTau = 0.45, cloudThicknessM = " & fmtF(safeThick, 2) &
          ") (~" & fmtF(recSigma, 3) & " 1/m)",
      )

  # 4a. Heterogeneous volumes (`ex.light.volumes`)
  for vi, v in ex.light.volumes:
    let ext = v.high - v.low
    let thickness = max(ext[0], max(ext[1], ext[2]))
    let effSigma = estimateVolumeSigma(v, ex.art.tick)
    let tau = opticalDepth(max(0.0'f32, effSigma), max(0.0'f32, thickness))
    let vName = if v.name.len > 0: "volume:" & v.name else: "volume[" & $vi & "]"
    checkTau(vName, tau, thickness)

  # 4b. Bounded Atmosphere (`ex.light.air`: mist + puffs)
  if ex.light.air.bounded:
    var airLow = vec3(0, 0, 0)
    var airHigh = vec3(0, 0, 0)
    var airExt = 0.0'f32
    var puffIdx = 0
    for fname, fval in fieldPairs(ex.light.air):
      when fname == "low":
        airLow = fval
      elif fname == "high":
        airHigh = fval
      elif fname == "extinction":
        airExt = fval
      elif fname == "clouds":
        for puff in fval:
          var pRad = 0.0'f32
          var pDens = 0.0'f32
          for pName, pVal in fieldPairs(puff):
            when pName == "radius":
              pRad = pVal
            elif pName == "density":
              pDens = pVal
          let thickness = 2.0'f32 * max(0.0'f32, pRad)
          let tau = opticalDepth(max(0.0'f32, pDens), thickness)
          checkTau("air.puff[" & $puffIdx & "]", tau, thickness)
          inc puffIdx
    if airExt > 0.0'f32:
      let ext = airHigh - airLow
      let thickness = max(ext[0], max(ext[1], ext[2]))
      let tau = opticalDepth(airExt, max(0.0'f32, thickness))
      checkTau("air.mist", tau, thickness)

  # 4c. Background uniform Beer-Lambert extinction (`ex.light.extinction`)
  let maxBgExt = max(ex.light.extinction[0], max(ex.light.extinction[1], ex.light.extinction[2]))
  if maxBgExt > 0.0'f32:
    let refDist =
      if basisValid and hasSubject and isFinite(subjMaxDepth) and subjMaxDepth > 0.0'f32:
        max(0.0'f32, subjMaxDepth - ex.light.hazeStart)
      else:
        max(0.0'f32, 10.0'f32 - ex.light.hazeStart)
    let hazeTau = opticalDepth(maxBgExt, refDist)
    if hazeTau > result.maxEstimatedTau:
      result.maxEstimatedTau = hazeTau
    if hazeTau > maxVolumeTau:
      checkTau("studio.extinction", hazeTau, max(1.0'f32, refDist))

  # -------------------------------------------------------------------------
  # Pass 5: Lighting & Albedo Realism Sanity Check
  # -------------------------------------------------------------------------
  var highAlbedoReports = 0
  const MaxHighAlbedoReports = 16
  for idx, piece in ex.art.pieces:
    if highAlbedoReports >= MaxHighAlbedoReports: break
    let m = metas[idx]
    if m.isEmissive or m.isSky: continue
    if piece.finish.metal >= 0.65'f32 or piece.finish.refract >= 0.5'f32: continue
    if piece.finish.shader != nil: continue
    let base = piece.finish.base
    if not isFinite(base): continue
    let maxCh = max(base[0], max(base[1], base[2]))
    let lum = 0.2126'f32 * base[0] + 0.7152'f32 * base[1] + 0.0722'f32 * base[2]
    if maxCh > 0.78'f32 or lum > 0.78'f32:
      inc highAlbedoReports
      let name = string(piece.id)
      result.issues.add PreflightIssue(
        severity: pfWarn,
        code: "CARTOON_ALBEDO_HIGH",
        frame: frame,
        piece: name,
        message: "Piece '" & name & "' has high linear diffuse albedo (" &
          fmtF(base[0], 2) & ", " & fmtF(base[1], 2) & ", " & fmtF(base[2], 2) &
          ", max=" & fmtF(maxCh, 2) & ", lum=" & fmtF(lum, 2) & " > 0.78)",
        hint: "Linear albedo > 0.78 looks washed-out/cartoony — use srgb(...), hexColor(...), or sculpt/palette presets",
      )

  let sunEnergySq = dot(ex.light.sun.energy, ex.light.sun.energy)
  let sunAxisLen = length(ex.light.sun.axis)
  let hasSun = (ex.light.sun.solidAngle > 0.0'f32 or sunEnergySq > 1e-6'f32) and
               isFinite(sunAxisLen) and sunAxisLen > 1e-6'f32
  var flatKeyReasons: seq[string]
  if hasSun and basisValid:
    let sunDir = ex.light.sun.axis * (1.0'f32 / sunAxisLen)
    let frontalDot = dot(sunDir, fwd * -1.0'f32)
    if frontalDot > 0.92'f32:
      let angleDeg = radToDeg(arccos(clamp(frontalDot, -1.0'f32, 1.0'f32)))
      flatKeyReasons.add "sun is nearly dead-on behind camera (dot=" & fmtF(frontalDot, 3) &
        ", " & fmtF(angleDeg, 1) & " deg off camera axis — flat headlamp lighting)"
  if ex.light.useMeshLights and ex.light.diffuseBounces < 2:
    flatKeyReasons.add "diffuseBounces=" & $ex.light.diffuseBounces & " (< 2, harsh dark shadows / no GI bounce)"
  if flatKeyReasons.len > 0:
    result.issues.add PreflightIssue(
      severity: pfWarn,
      code: "FLAT_FRONTAL_KEY",
      frame: frame,
      piece: "lighting",
      message: "Flat/cartoon lighting risk: " & flatKeyReasons.join("; "),
      hint: "Use a 45°-125° raking key light angle (cross/three-quarter/back-rim) and diffuseBounces >= 2 with fmAgX",
    )

  if ex.light.film notin {fmAgX, fmAgXPunchy}:
    result.issues.add PreflightIssue(
      severity: pfInfo,
      code: "LINEAR_TONEMAP_WARN",
      frame: frame,
      piece: "lighting",
      message: "Studio film emulsion is " & $ex.light.film & " (not fmAgX / fmAgXPunchy)",
      hint: "Set film = fmAgX (or fmAgXPunchy) to prevent clipped cartoon highlights and preserve natural highlight roll-off",
    )

  # 5b. Static mesh NEE emitter starvation check (> 12 emissive tris disables direct all-emitter sum)
  type EmissivePiecePower = object
    name: string
    power: float64
    tris: int
  var emissivePieces: seq[EmissivePiecePower]
  var emTris = 0
  var totalEmitterPower = 0.0'f64
  for idx, piece in ex.art.pieces:
    if not metas[idx].validBounds: continue
    if piece.mesh == nil or piece.mesh.triangles.len == 0 or piece.mesh.vertices.len == 0: continue
    let g = piece.finish.glow
    if not isFinite(g): continue
    if max(g[0], max(g[1], g[2])) <= 1e-4'f32: continue
    let glowLum =
      0.2126'f64 * float64(max(0.0'f32, g[0])) +
      0.7152'f64 * float64(max(0.0'f32, g[1])) +
      0.0722'f64 * float64(max(0.0'f32, g[2]))
    if glowLum <= 0.0'f64: continue
    var pieceArea = 0.0'f64
    var pieceTris = 0
    let vLen = piece.mesh.vertices.len
    for t in piece.mesh.triangles:
      if t[0] >= 0 and t[1] >= 0 and t[2] >= 0 and
         t[0].int < vLen and t[1].int < vLen and t[2].int < vLen:
        let p0 = apply(piece.toWorld, piece.mesh.vertices[t[0]]).rawVec3
        let p1 = apply(piece.toWorld, piece.mesh.vertices[t[1]]).rawVec3
        let p2 = apply(piece.toWorld, piece.mesh.vertices[t[2]]).rawVec3
        let a2 = length(cross(p1 - p0, p2 - p0))
        if isFinite(a2) and a2 > 1e-9'f32:
          pieceArea += 0.5'f64 * float64(a2)
          inc pieceTris
    if pieceTris > 0 and pieceArea > 0.0'f64:
      let pwr = pieceArea * glowLum
      emTris += pieceTris
      totalEmitterPower += pwr
      emissivePieces.add EmissivePiecePower(name: string(piece.id), power: pwr, tris: pieceTris)

  if emTris > 12 and totalEmitterPower > 0.0'f64 and emissivePieces.len >= 2:
    var starved: seq[tuple[name: string, share: float64]]
    for i, ep in emissivePieces:
      let share = ep.power / totalEmitterPower
      if share >= 0.05'f64: continue
      var hasDominantSingle = false
      var strongerPower = 0.0'f64
      for j, other in emissivePieces:
        if i == j: continue
        let otherShare = other.power / totalEmitterPower
        if otherShare > 0.25'f64:
          hasDominantSingle = true
          break
        if other.power >= 3.0'f64 * ep.power:
          strongerPower += other.power
      if hasDominantSingle or (strongerPower / totalEmitterPower) > 0.25'f64:
        starved.add (name: ep.name, share: share)
    starved.sort(proc(a, b: tuple[name: string, share: float64]): int = cmp(a.share, b.share))
    const MaxStarvedReports = 8
    for si in 0 ..< min(starved.len, MaxStarvedReports):
      let st = starved[si]
      let pct = fmtF(float32(st.share * 100.0'f64), 2)
      result.issues.add PreflightIssue(
        severity: pfWarn,
        code: "NEE_EMITTER_STARVATION",
        frame: frame,
        piece: st.name,
        message: "Emissive piece '" & st.name & "' has only " & pct & "% of static mesh NEE power across " &
          $emTris & " emissive tris (> 12 threshold), starving direct light sampling",
        hint: "Use ex.light.air.pointLight for practical fills and dualSurface emitRed/emitGreen/emitBlue with glow=0 for decorative bulbs/bokeh so hero flames keep high NEE share",
      )

proc auditLook*(ex: Exposure, frame = 0): seq[PreflightIssue] =
  ## Faults the camera can see before a render: blank surfaces and light with no
  ## place around it. Casts about two thousand camera rays.
  let m = measureLook(ex)
  func percent(x: float32): string = $int(round(x * 100)) & "%"
  if m.surface > 0 and m.plain > 0.25'f32:
    var names: seq[string]
    for i in 0..min(2, m.plainPieces.high):
      names.add m.plainPieces[i].name & " " & percent(m.plainPieces[i].share)
    result.add PreflightIssue(severity: pfWarn, code: "PLAIN_SURFACES", frame: frame,
      piece: m.plainPieces[0].name,
      message: percent(m.plain) & " of the visible surface has one flat colour and shine (" & names.join(", ") & ")",
      hint: "Remove `pristine`, or give moving meshes a textile or a `material`; see `./sculpt show realism`")
  if m.pathLit and m.surface > 0.10'f32 and m.openness > 0.30'f32 and m.extent < 8'f32:
    result.add PreflightIssue(severity: pfWarn, code: "FLOATING_SET", frame: frame, piece: "lighting",
      message: "The set is only " & fmtF(m.extent, 1) & " m wide and " & percent(m.openness) &
        " of the light directions reach empty sky, so shadows fill in evenly",
      hint: "Put it in a place: `room`, or `unseenRoom` plus `skyPane` from sculpt/livedin; outdoors add ground and neighbours")
  if m.pathLit and m.extent >= 8'f32 and m.openness > 0.45'f32 and m.backdrop < 0.01'f32 and m.surface > 0.15'f32:
    result.add PreflightIssue(severity: pfWarn, code: "EMPTY_PLACE", frame: frame, piece: "backdrop",
      message: "Nothing stands behind the subject but bare ground and sky",
      hint: "Use `yard` with its surroundings, call `neighbours` from sculpt/livedin, or add terrain, trees or a skyline")
  if m.pathLit and m.sky > 0.12'f32 and m.sunlit and m.blankSky:
    result.add PreflightIssue(severity: pfWarn, code: "BLANK_SKY", frame: frame, piece: "sky",
      message: percent(m.sky) & " of the picture is sky with nothing in it but a fade",
      hint: "Set climate.clouds (0.36 is the default), or use a cloud sky from sculpt/palette")
  if m.pathLit and m.farthest > 150'f32 and m.farShare > 0.03'f32 and m.farClear > 0.94'f32:
    result.add PreflightIssue(severity: pfWarn, code: "CRISP_DISTANCE", frame: frame, piece: "air",
      message: "Things " & $int(m.farthest) & " m away are as crisp as things nearby, so the place looks like a model",
      hint: "Set climate.visibility in metres (3200 is the default, 10000 is a very clear day)")
  if m.pathLit and m.bareGround > 0.30'f32:
    result.add PreflightIssue(severity: pfWarn, code: "BARE_GROUND", frame: frame, piece: m.groundPiece,
      message: percent(m.bareGround) & " of the picture is one stretch of ground with nothing lying or growing on it",
      hint: "Add `openCountry` from sculpt/livedin for stones and grass, `slabPaving` or `weatheredAsphalt` for a floor, or tracks and litter")
  if m.pathLit and m.openness < 0.15'f32 and ex.light.diffuseBounces < 4:
    result.add PreflightIssue(severity: pfWarn, code: "FEW_BOUNCES", frame: frame, piece: "lighting",
      message: "An enclosed set has " & $ex.light.diffuseBounces & " light bounces, so corners go dead and lose colour",
      hint: "Set climate.bounces = 4 or more")

proc auditPicture*(image: Image, frame = 0): seq[PreflightIssue] =
  ## Faults in a rendered frame. Fog, high-key and one-colour scenes can mean them.
  let m = measurePicture(image)
  func percent(x: float32): string = $int(round(x * 100)) & "%"
  if m.blackFloor > 0.25'f32:
    result.add PreflightIssue(severity: pfWarn, code: "MILKY_BLACKS", frame: frame, piece: "picture",
      message: "The darkest part of the picture is still " & percent(m.blackFloor) & " grey",
      hint: "Cut haze first (climate.extinction, sunShaft, volumes), then fill light, then exposure")
  if m.nearWhite > 0.30'f32:
    result.add PreflightIssue(severity: pfWarn, code: "BLANK_WHITES", frame: frame, piece: "picture",
      message: percent(m.nearWhite) & " of the picture is close to blank white",
      hint: "Lower climate.exposure until sunlit surfaces show their texture, or use a darker surface under a pale subject")
  if m.oneHue > 0.985'f32 and m.chroma > 0.26'f32:
    result.add PreflightIssue(severity: pfWarn, code: "ONE_HUE", frame: frame, piece: "picture",
      message: "Everything has the same strong colour cast, so materials lose their own colour",
      hint: "Move sunColor and sunKelvin toward white, cool the sky, or add an object of another colour")

# ---------------------------------------------------------------------------
# 2b. Cross-Frame Temporal Continuity QC (`auditSequenceContinuity`, `auditCameraShutterJump`)
# ---------------------------------------------------------------------------

type
  PieceMotionSample = object
    center: Vec3
    minY: float32
    height: float32
    rot: array[3, Vec3]
    detSign: float32
    hasRot: bool

func extractOrientation(m: Affine[Local, World]): tuple[rot: array[3, Vec3], detSign: float32, valid: bool] =
  let c0 = vec3(m.cols[0][0], m.cols[0][1], m.cols[0][2])
  let c1 = vec3(m.cols[1][0], m.cols[1][1], m.cols[1][2])
  let c2 = vec3(m.cols[2][0], m.cols[2][1], m.cols[2][2])
  let l0 = length(c0)
  let l1 = length(c1)
  let l2 = length(c2)
  if not (isFinite(l0) and isFinite(l1) and isFinite(l2)) or l0 < 1e-6'f32 or l1 < 1e-6'f32 or l2 < 1e-6'f32:
    return ([vec3(1, 0, 0), vec3(0, 1, 0), vec3(0, 0, 1)], 1.0'f32, false)
  let u0 = c0 * (1.0'f32 / l0)
  let t1 = c1 - u0 * dot(u0, c1)
  let lt1 = length(t1)
  if not isFinite(lt1) or lt1 < 1e-6'f32:
    return ([vec3(1, 0, 0), vec3(0, 1, 0), vec3(0, 0, 1)], 1.0'f32, false)
  let u1 = t1 * (1.0'f32 / lt1)
  var u2 = cross(u0, u1)
  let dSign = if dot(u2, c2) < 0.0'f32: -1.0'f32 else: 1.0'f32
  if dSign < 0.0'f32:
    u2 = u2 * -1.0'f32
  ([u0, u1, u2], dSign, true)

func rotationDeltaDeg(a, b: PieceMotionSample): float32 =
  if not (a.hasRot and b.hasRot):
    return 0.0'f32
  if a.detSign * b.detSign < 0.0'f32:
    return 180.0'f32
  let tr = dot(a.rot[0], b.rot[0]) + dot(a.rot[1], b.rot[1]) + dot(a.rot[2], b.rot[2])
  let cosTheta = clamp((tr - 1.0'f32) * 0.5'f32, -1.0'f32, 1.0'f32)
  radToDeg(arccos(cosTheta))

func effectiveFocusDistance(ex: Exposure): float32 {.inline.} =
  if isFinite(ex.light.focus) and ex.light.focus > 1e-4'f32:
    ex.light.focus
  else:
    length(ex.art.camera.eye.rawVec3 - ex.art.camera.target.rawVec3)

func crossesCutBoundary(f0, f1: int, cutFrames: openArray[int]): bool {.inline.} =
  for cf in cutFrames:
    if cf > f0 and cf <= f1:
      return true
  false

proc snapshotExposurePieces(ex: Exposure): Table[string, PieceMotionSample] =
  result = initTable[string, PieceMotionSample](max(16, ex.art.pieces.len * 2))
  var ambiguous = initHashSet[string]()
  for piece in ex.art.pieces:
    let name = string(piece.id)
    if name.len == 0 or name in ambiguous:
      continue
    if name in result:
      result.del(name)
      ambiguous.incl name
      continue
    if not isFinite(piece.toWorld):
      continue
    if piece.mesh == nil or (piece.mesh.vertices.len == 0 and piece.mesh.curveVertices.len == 0):
      continue
    var lo = vec3(Inf.float32, Inf.float32, Inf.float32)
    var hi = vec3(-Inf.float32, -Inf.float32, -Inf.float32)
    var finiteOk = true
    if piece.mesh.vertices.len > 0:
      for v in piece.mesh.vertices:
        let wp = apply(piece.toWorld, v).rawVec3
        if not isFinite(wp):
          finiteOk = false
          break
        for k in 0 .. 2:
          if wp[k] < lo[k]: lo[k] = wp[k]
          if wp[k] > hi[k]: hi[k] = wp[k]
    else:
      for cv in piece.mesh.curveVertices:
        let wp = apply(piece.toWorld, localPoint(cv[0], cv[1], cv[2])).rawVec3
        if not isFinite(wp):
          finiteOk = false
          break
        for k in 0 .. 2:
          if wp[k] < lo[k]: lo[k] = wp[k]
          if wp[k] > hi[k]: hi[k] = wp[k]
    if not finiteOk:
      continue
    let orient = extractOrientation(piece.toWorld)
    result[name] = PieceMotionSample(
      center: (lo + hi) * 0.5'f32,
      minY: lo[1],
      height: max(0.0'f32, hi[1] - lo[1]),
      rot: orient.rot,
      detSign: orient.detSign,
      hasRot: orient.valid,
    )

proc auditSequenceContinuity*(
    exposures: openArray[tuple[frame: int, ex: Exposure]],
    fps = 24,
    cutFrames: openArray[int] = @[],
    thresholds = defaultContinuityThresholds()
): seq[PreflightIssue] =
  ## Automated cross-frame temporal continuity QC across ordered exposures.
  ## Catches single-frame teleports (`PIECE_TELEPORT`), orientation snaps (`ROTATION_SNAP`),
  ## grounded foot/wheel skating (`CONTACT_SKATING`), and focus-plane pumping (`FOCUS_PUMP`),
  ## while cleanly excluding declared `cutFrames` boundaries.
  if fps <= 0:
    raise newException(ValueError, "auditSequenceContinuity requires fps > 0")
  if exposures.len < 2:
    return @[]

  var order = newSeq[tuple[frame: int, idx: int]](exposures.len)
  for i in 0 ..< exposures.len:
    order[i] = (frame: exposures[i].frame, idx: i)
  order.sort(proc(a, b: tuple[frame: int, idx: int]): int = cmp(a.frame, b.frame))

  var snapshots = newSeq[Table[string, PieceMotionSample]](order.len)
  for idx, entry in order:
    snapshots[idx] = snapshotExposurePieces(exposures[entry.idx].ex)

  for idx in 0 ..< (order.len - 1):
    let i0 = order[idx].idx
    let i1 = order[idx + 1].idx
    let f0 = exposures[i0].frame
    let f1 = exposures[i1].frame
    let frameSpan = f1 - f0
    if frameSpan <= 0:
      continue
    if crossesCutBoundary(f0, f1, cutFrames):
      continue

    let dt = float32(frameSpan) / float32(fps)
    let snap0 = snapshots[idx]
    let snap1 = snapshots[idx + 1]

    for name, p1 in snap1:
      if name notin snap0:
        continue
      if isDynamicParticleOrEjectaName(name):
        continue
      let p0 = snap0[name]

      # 1. Single-frame center teleport
      let dist = length(p1.center - p0.center)
      let speed = dist / dt
      if isFinite(speed) and speed > thresholds.maxStepSpeedMps:
        result.add PreflightIssue(
          severity: pfError,
          code: "PIECE_TELEPORT",
          frame: f1,
          piece: name,
          message: "Piece '" & name & "' jumped " & fmtF(dist, 3) & " m from frame " & $f0 &
            " to " & $f1 & " (" & fmtF(speed, 1) & " m/s > maxStepSpeedMps=" &
            fmtF(thresholds.maxStepSpeedMps, 1) & " m/s)",
          hint: "Inspect animation interpolation, pose handoff, or declare frame " & $f1 &
            " in cutFrames if this is an intentional edit cut",
        )

      # 2. Sudden orientation snap (geodesic SO(3) angle)
      let rotDeg = rotationDeltaDeg(p0, p1)
      let maxAllowedDeg = thresholds.maxRotDegPerFrame * float32(frameSpan)
      if isFinite(rotDeg) and rotDeg > maxAllowedDeg:
        result.add PreflightIssue(
          severity: pfWarn,
          code: "ROTATION_SNAP",
          frame: f1,
          piece: name,
          message: "Piece '" & name & "' rotated " & fmtF(rotDeg, 1) & " deg between frame " &
            $f0 & " and " & $f1 & " (> " & fmtF(maxAllowedDeg, 1) & " deg limit)",
          hint: "Check Euler wrap-around, quaternion shortest-arc slerp, or IK pole-vector flip",
        )

      # 3. Grounded foot/boot/sole/tire/skid horizontal skating
      if not isGroundOrFloorName(name) and not isRoomOrArchitectureName(name) and not isSkyOrTerrainName(name):
        let groundedBoth =
          p0.minY <= thresholds.floorY + 0.006'f32 and
          p1.minY <= thresholds.floorY + 0.006'f32
        if groundedBoth:
          let contact = classifyGroundedContactPart(name)
          if contact.isContact:
            let dx = p1.center[0] - p0.center[0]
            let dz = p1.center[2] - p0.center[2]
            let horizDist = sqrt(dx * dx + dz * dz)
            let horizSpeed = horizDist / dt
            if isFinite(horizSpeed) and horizSpeed > thresholds.maxSkatingMps:
              var isRollingWheel = false
              if contact.isWheel and p0.hasRot and p1.hasRot:
                let wheelRadius = max(0.05'f32, p1.height * 0.5'f32)
                let expectedRollDeg = radToDeg(horizDist / wheelRadius)
                if rotDeg > 2.0'f32 and rotDeg >= min(expectedRollDeg * 0.25'f32, 15.0'f32):
                  isRollingWheel = true
              if not isRollingWheel:
                result.add PreflightIssue(
                  severity: pfWarn,
                  code: "CONTACT_SKATING",
                  frame: f1,
                  piece: name,
                  message: "Grounded contact piece '" & name & "' slides horizontally at " &
                    fmtF(horizSpeed, 2) & " m/s between frame " & $f0 & " and " & $f1 &
                    " (minY=" & fmtF(p0.minY, 3) & "->" & fmtF(p1.minY, 3) & "m, limit=" &
                    fmtF(thresholds.maxSkatingMps, 2) & " m/s)",
                  hint: "Lock stance foot/skid world contact or couple wheel spin to ground displacement",
                )

    # 4. Focus-plane dioptre pumping on consecutive non-cut frames
    if frameSpan == 1:
      let d0 = effectiveFocusDistance(exposures[i0].ex)
      let d1 = effectiveFocusDistance(exposures[i1].ex)
      if isFinite(d0) and isFinite(d1) and d0 > 1e-4'f32 and d1 > 1e-4'f32:
        let dioptreStep = abs(1.0'f32 / d1 - 1.0'f32 / d0)
        if isFinite(dioptreStep) and dioptreStep > thresholds.maxFocusDioptreStep:
          result.add PreflightIssue(
            severity: pfWarn,
            code: "FOCUS_PUMP",
            frame: f1,
            piece: "camera",
            message: "Camera focus plane jumped " & fmtF(dioptreStep, 3) &
              " dioptres between frame " & $f0 & " (" & fmtF(d0, 2) & "m) and " & $f1 &
              " (" & fmtF(d1, 2) & "m > limit " & fmtF(thresholds.maxFocusDioptreStep, 2) & " D)",
            hint: "Smooth focus racks via pullFocus(...) or lock focus distance across shots",
          )

proc shutterSampleTicks(frame, fps: int): array[3, Tick] {.inline.} =
  const HalfWindowTicks = 500'i64 # 48000 / 96 = 1/96 s
  let ticksPerFrame = 48000'i64 div int64(fps)
  let centerTick = max(0'i64, int64(frame) * ticksPerFrame)
  if centerTick >= HalfWindowTicks:
    [Tick(centerTick - HalfWindowTicks), Tick(centerTick), Tick(centerTick + HalfWindowTicks)]
  else:
    [Tick(0), Tick(HalfWindowTicks div 2), Tick(HalfWindowTicks)]

proc checkCameraShutterTriplet(
    frame: int,
    e0, e1, e2: Vec3,
    a0, a1, a2: Vec3,
    vfovRad: float32,
    maxStepM: float32
): seq[PreflightIssue] =
  if not (isFinite(e0) and isFinite(e1) and isFinite(e2)):
    result.add PreflightIssue(
      severity: pfError,
      code: "CAMERA_SHUTTER_JUMP",
      frame: frame,
      piece: "camera",
      message: "Camera eye position became non-finite inside shutter window [-1/96s, +1/96s] at frame " & $frame,
      hint: "Ensure camera track is finite and continuous across the entire shutter interval",
    )
    return
  let posJump = length((e2 - e1) - (e1 - e0))
  var aimJumpFrac = 0.0'f32
  if isFinite(a0) and isFinite(a1) and isFinite(a2):
    let d0 = a0 - e0
    let d1 = a1 - e1
    let d2 = a2 - e2
    let l0 = length(d0)
    let l1 = length(d1)
    let l2 = length(d2)
    if l0 > 1e-6'f32 and l1 > 1e-6'f32 and l2 > 1e-6'f32:
      let f0 = d0 * (1.0'f32 / l0)
      let f1 = d1 * (1.0'f32 / l1)
      let f2 = d2 * (1.0'f32 / l2)
      let safeVfov = if isFinite(vfovRad) and vfovRad > 0.01'f32 and vfovRad < 3.1'f32: vfovRad else: 0.6'f32
      let scale = max(0.01'f32, 2.0'f32 * tan(safeVfov * 0.5'f32))
      aimJumpFrac = length((f2 - f1) - (f1 - f0)) / scale

  let aimLimit = max(0.08'f32, maxStepM)
  if posJump > maxStepM or aimJumpFrac > aimLimit:
    result.add PreflightIssue(
      severity: pfError,
      code: "CAMERA_SHUTTER_JUMP",
      frame: frame,
      piece: "camera",
      message: "Camera jumped inside shutter window [-1/96s, +1/96s] at frame " & $frame &
        " (eye discontinuity=" & fmtF(posJump, 4) & " m, aim discontinuity=" &
        fmtF(aimJumpFrac * 100.0'f32, 1) & "% frame; limit=" & fmtF(maxStepM, 3) & " m)",
      hint: "Split discontinuous camera moves into separate `cut` shots so motion blur never blends two camera poses",
    )

proc auditCameraShutterJump*(
    shot: Composition,
    frames: openArray[int],
    fps = 24,
    maxStepM = 0.04'f32
): seq[PreflightIssue] =
  ## Check intra-exposure camera position and aim continuity across `[-1/96 s, +1/96 s]`
  ## around each frame so shutter sampling never smears two camera poses onto one frame.
  if shot == nil:
    raise newException(ValueError, "auditCameraShutterJump requires a non-nil Composition")
  if fps <= 0:
    raise newException(ValueError, "auditCameraShutterJump requires fps > 0")
  if not isFinite(maxStepM) or maxStepM <= 0.0'f32:
    raise newException(ValueError, "auditCameraShutterJump requires finite maxStepM > 0")

  for f in frames:
    let ticks = shutterSampleTicks(f, fps)
    let ex0 = shot(ticks[0])
    let ex1 = shot(ticks[1])
    let ex2 = shot(ticks[2])
    let issues = checkCameraShutterTriplet(
      frame = f,
      e0 = ex0.art.camera.eye.rawVec3,
      e1 = ex1.art.camera.eye.rawVec3,
      e2 = ex2.art.camera.eye.rawVec3,
      a0 = ex0.art.camera.target.rawVec3,
      a1 = ex1.art.camera.target.rawVec3,
      a2 = ex2.art.camera.target.rawVec3,
      vfovRad = ex1.art.camera.vfovRad,
      maxStepM = maxStepM,
    )
    for iss in issues:
      result.add iss

proc collectTouchingAssemblyPairs(ex: Exposure, minGapM = 0.002'f32): seq[(string, string)] =
  ## Collect all distinct non-room/non-ground assembly pairs already touching or overlapping
  ## in a rest-state baseline frame (for `auditScene(..., baselineFrame = 0)`).
  var valid = newSeq[bool](ex.art.pieces.len)
  var loPts = newSeq[Vec3](ex.art.pieces.len)
  var hiPts = newSeq[Vec3](ex.art.pieces.len)
  var keys = newSeq[string](ex.art.pieces.len)
  var candidates: seq[int]

  for idx, piece in ex.art.pieces:
    let name = string(piece.id)
    if isRoomOrArchitectureName(name) or isGroundOrFloorName(name) or isSkyOrTerrainName(name):
      continue
    if isEmissiveFinish(piece.finish) and not isDecorativePracticalName(name):
      continue
    if not isFinite(piece.toWorld) or piece.mesh == nil or piece.mesh.triangles.len == 0 or piece.mesh.vertices.len == 0:
      continue
    var lo = vec3(Inf.float32, Inf.float32, Inf.float32)
    var hi = vec3(-Inf.float32, -Inf.float32, -Inf.float32)
    var ok = true
    for v in piece.mesh.vertices:
      let wp = apply(piece.toWorld, v).rawVec3
      if not isFinite(wp):
        ok = false
        break
      for k in 0 .. 2:
        if wp[k] < lo[k]: lo[k] = wp[k]
        if wp[k] > hi[k]: hi[k] = wp[k]
    if not ok:
      continue
    valid[idx] = true
    loPts[idx] = lo
    hiPts[idx] = hi
    keys[idx] = assemblyKey(name)
    candidates.add idx

  var pairSet = initHashSet[(string, string)]()
  var hullCache = newSeq[ClearanceHull](ex.art.pieces.len)
  var hullBuilt = newSeq[bool](ex.art.pieces.len)

  for ci in 0 ..< candidates.len:
    let i = candidates[ci]
    let keyI = keys[i]
    if keyI.len == 0: continue
    for cj in (ci + 1) ..< candidates.len:
      let j = candidates[cj]
      let keyJ = keys[j]
      if keyJ.len == 0 or keyI == keyJ: continue
      let pk = normalizeAssemblyPair(keyI, keyJ)
      if pk in pairSet: continue
      let broadGap = aabbOverlapGap(loPts[i], hiPts[i], loPts[j], hiPts[j])
      if broadGap >= -minGapM: continue
      if not hullBuilt[i]:
        hullCache[i] = clearanceHull(ex.art.pieces[i])
        hullBuilt[i] = true
      if not hullBuilt[j]:
        hullCache[j] = clearanceHull(ex.art.pieces[j])
        hullBuilt[j] = true
      let satBound = max(broadGap, clearanceBound(hullCache[i], hullCache[j]))
      if satBound < -minGapM:
        pairSet.incl pk

  var groupById = initTable[string, string](candidates.len * 2)
  for idx in candidates:
    let name = string(ex.art.pieces[idx].id)
    if keys[idx].len == 0 or isBondedOrConnectorPiece(name): continue
    groupById[name] = keys[idx]

  if groupById.len >= 2:
    for hit in assemblyCrossings(ex.art, proc(id: string): string = groupById.getOrDefault(id, "")):
      pairSet.incl normalizeAssemblyPair(hit.first, hit.second)

  for pk in pairSet:
    result.add pk

# ---------------------------------------------------------------------------
# 3. Full Scene Auditor (`auditScene`)
# ---------------------------------------------------------------------------

proc hasUnbakedCastActors(sc: ComposedScene): bool =
  if sc == nil or sc.castActors.len == 0:
    return false
  for fname, fval in fieldPairs(sc[]):
    when fname == "compiledCast":
      if fval.len == 0:
        return true
      for actor in fval:
        for afName, afVal in fieldPairs(actor[]):
          when afName == "takeBaked":
            if not afVal:
              return true
  false

proc emitPreflightActorProxy(
    art: var Sculpture,
    actorName: string,
    sp: StagePose,
    legsMesh, torsoMesh, headMesh: Mesh
) =
  if not sp.visible:
    return
  let site = root().child(actorName, sp.body.placement)
  let proxyFinish = enamel(vec3(0.24, 0.23, 0.22), metal = 0.0, roughness = 0.65)
  if sp.body.seated:
    art.put(site, "legs", legsMesh, proxyFinish, moveBy(0.0, 0.0, 0.14) * stretch(1.0, 0.56, 1.45))
    art.put(site, "torso", torsoMesh, proxyFinish, moveBy(0.0, -0.36, 0.0))
    art.put(site, "head", headMesh, proxyFinish, moveBy(0.0, -0.36, 0.0))
  else:
    art.put(site, "legs", legsMesh, proxyFinish)
    art.put(site, "torso", torsoMesh, proxyFinish)
    art.put(site, "head", headMesh, proxyFinish)

proc tally(r: var SceneAuditReport) =
  r.errorCount = 0
  r.warnCount = 0
  for iss in r.issues:
    case iss.severity
    of pfError: inc r.errorCount
    of pfWarn: inc r.warnCount
    of pfInfo: discard
  r.ok = r.errorCount == 0

proc evalPreflightSampleFrame(
    sc: ComposedScene,
    ed: Edit,
    f: int,
    ticksPerFrame: int64,
    useFastActorProxy: bool,
    legsProxy, torsoProxy, headProxy: Mesh
): tuple[ex: Exposure, shot: StageShot] =
  let tk = Tick(max(0'i64, int64(f) * ticksPerFrame))
  let shotInfo = sc.stage.activeShotAt(tk)
  let comp = ed.compositionAt(tk)
  var ex: Exposure
  if useFastActorProxy:
    var savedActors: typeof(sc.castActors)
    var savedVessels: typeof(sc.namedVessels)
    swap(savedActors, sc.castActors)
    swap(savedVessels, sc.namedVessels)
    try:
      ex = comp(tk)
    finally:
      swap(sc.castActors, savedActors)
      swap(sc.namedVessels, savedVessels)
      sc.stage.forgetSteady()
    for a in sc.castActors:
      let sp = sc.actorPoseAt(a.name, tk)
      ex.art.emitPreflightActorProxy(a.name, sp, legsProxy, torsoProxy, headProxy)
    for v in sc.namedVessels:
      let vPose = sc.vesselPoseAt(v.name, tk)
      let slosh = if v.spec.hasCavity: sc.vesselSloshAt(v.name, tk) else: default(SloshSample)
      ex.art.emitProp(root(), v.spec, vPose, v.bodyFinish,
                      slosh = slosh, handleFinish = v.handleFinish,
                      mountName = v.name)
  else:
    ex = comp(tk)
  (ex, shotInfo)

proc auditScene*(
    sc: ComposedScene,
    sampleFrames: openArray[int] = [0],
    fps = 24,
    floorY = 0.0'f32,
    maxHoverM = 0.015'f32,
    maxVolumeTau = 1.5'f32,
    checkLightIntrusion = true,
    checkLook = true,
    bondedPairs: openArray[(string, string)] = @[],
    minGapM = 0.002'f32,
    baselineFrame = -1
): SceneAuditReport =
  ## Run unified pre-render verification on `sc`:
  ## - Runs `sc.verify(...)` on all registered transforming rigs (grounding hover + morph clearance)
  ## - Evaluates `sc.compileEdit()` at each frame in `sampleFrames` (zero ray tracing; uses fast
  ##   solved `StagePose` proxies for unbaked cloth actors so preflight stays < 1 second)
  ## - When `baselineFrame >= 0`, automatically collects rest-state touching assembly pairs from
  ##   `baselineFrame` and merges them with `bondedPairs` for `baselineFrame` and all subsequent frames
  ## - Runs `auditExposure(...)` on every sampled frame, checks intra-shutter camera continuity,
  ##   and runs `auditSequenceContinuity(...)` across `sampleFrames` when `sampleFrames.len >= 2`
  ##   (automatically excluding cut boundaries from `sc.compileEdit()`).
  let t0 = getMonoTime()
  if sc == nil:
    raise newException(ValueError, "auditScene requires a non-nil ComposedScene")
  if fps <= 0:
    raise newException(ValueError, "auditScene requires fps > 0")

  result = SceneAuditReport(
    sceneName: sc.name,
    frames: newSeqOfCap[FrameAuditReport](sampleFrames.len),
    errorCount: 0,
    warnCount: 0,
    elapsedMs: 0.0,
    ok: true,
    issues: @[],
  )

  # 1. Transformer grounding & morph clearance verification
  if sc.transformers.len > 0 and sampleFrames.len > 0:
    let v = sc.verify(sampleFrames, fps = fps, maxHoverM = maxHoverM)
    for gi in v.groundingIssues:
      let hoverMm = gi.hoverErrorM * 1000.0'f32
      let maxMm = maxHoverM * 1000.0'f32
      result.issues.add PreflightIssue(
        severity: pfError,
        code: "TRANSFORMER_HOVER",
        frame: gi.frame,
        piece: gi.transformerName,
        message: "Transformer '" & gi.transformerName & "' hover error " & fmtF(hoverMm, 2) &
          " mm exceeds maxHoverM=" & fmtF(maxMm, 2) & " mm on support '" & gi.activeSupport & "'",
        hint: "Check GroundedRigPlan active support intervals and floorY=" & fmtF(floorY, 3),
      )
    for ci in v.clearanceIssues:
      for viol in ci.violations:
        let penMm = viol.penetrationM * 1000.0'f32
        result.issues.add PreflightIssue(
          severity: pfError,
          code: "TRANSFORMER_CLEARANCE",
          frame: ci.frame,
          piece: ci.transformerName & ":" & viol.partA & "<->" & viol.partB,
          message: "Morph clearance violation between '" & viol.partA & "' and '" & viol.partB &
            "' (penetration " & fmtF(penMm, 2) & " mm)",
          hint: "Adjust MorphPlan timing or VehicleShellPlan zone bounds",
        )

  # 2. Evaluate compiled edit per sampled frame (no ray tracing)
  if sc.stage == nil or sc.stage.shots.len == 0:
    result.issues.add PreflightIssue(
      severity: pfError,
      code: "NO_CAMERA_SHOTS",
      frame: (if sampleFrames.len > 0: sampleFrames[0] else: 0),
      piece: "cameras",
      message: "Scene '" & sc.name & "' has no camera cuts defined",
      hint: "Add at least one `cut \"main\", at = secs(0.0), eye = ..., aim = ...` inside `cameras:`",
    )
  else:
    let ed = sc.compileEdit()
    let ticksPerFrame = 48000'i64 div int64(fps)
    let useFastActorProxy = hasUnbakedCastActors(sc)
    var legsProxy, torsoProxy, headProxy: Mesh
    var lookTicks: HashSet[string]
    if useFastActorProxy:
      legsProxy = beveledBoxMesh(makeBox([0'f32, 0.43'f32, 0'f32], [0.34'f32, 0.86'f32, 0.24'f32], "legs"), 0.01'f32)
      torsoProxy = beveledBoxMesh(makeBox([0'f32, 1.15'f32, 0'f32], [0.44'f32, 0.58'f32, 0.26'f32], "torso"), 0.01'f32)
      headProxy = beveledBoxMesh(makeBox([0'f32, 1.58'f32, 0'f32], [0.18'f32, 0.24'f32, 0.20'f32], "head"), 0.01'f32)

    var cutFrames: seq[int]
    discard ed.mapShots(proc(shot: Composition, start, past: Tick): Composition =
      let s64 = int64(start)
      if s64 > 0:
        let cf = int((s64 + ticksPerFrame - 1'i64) div ticksPerFrame)
        if cf notin cutFrames:
          cutFrames.add cf
      shot
    )

    var callerBonded = newSeq[(string, string)](bondedPairs.len)
    for i, bp in bondedPairs:
      callerBonded[i] = bp
    var effectiveBonded = callerBonded
    var hasBaselineCache = false
    var baselineCache: tuple[ex: Exposure, shot: StageShot]

    if baselineFrame >= 0:
      baselineCache = evalPreflightSampleFrame(
        sc, ed, baselineFrame, ticksPerFrame, useFastActorProxy,
        legsProxy, torsoProxy, headProxy
      )
      hasBaselineCache = true
      var merged = initHashSet[(string, string)]()
      for bp in callerBonded:
        merged.incl normalizeAssemblyPair(bp[0], bp[1])
      for bp in collectTouchingAssemblyPairs(baselineCache.ex, minGapM = minGapM):
        merged.incl normalizeAssemblyPair(bp[0], bp[1])
      effectiveBonded = @[]
      for pk in merged:
        effectiveBonded.add pk

    var sampledExposures: seq[tuple[frame: int, ex: Exposure]]
    if sampleFrames.len >= 2:
      sampledExposures = newSeqOfCap[tuple[frame: int, ex: Exposure]](sampleFrames.len)
    var contThresholds = defaultContinuityThresholds()
    contThresholds.floorY = floorY

    for f in sampleFrames:
      let (ex, shotInfo) =
        if hasBaselineCache and f == baselineFrame:
          baselineCache
        else:
          evalPreflightSampleFrame(
            sc, ed, f, ticksPerFrame, useFastActorProxy,
            legsProxy, torsoProxy, headProxy
          )

      let frameBonded =
        if baselineFrame >= 0 and f >= baselineFrame: effectiveBonded
        else: callerBonded

      let fr = auditExposure(
        ex,
        frame = f,
        floorY = floorY,
        minGapM = minGapM,
        maxVolumeTau = maxVolumeTau,
        checkLightIntrusion = checkLightIntrusion,
        shotName = shotInfo.name,
        bondedPairs = frameBonded,
      )
      var checked = fr
      if checkLook and lookTicks.len < 4 and shotInfo.name notin lookTicks:
        # Once per shot. Building the ray tree costs more than the other checks.
        lookTicks.incl shotInfo.name
        for iss in auditLook(ex, f):
          checked.issues.add iss
          if sc.stage.pristine and iss.code == "PLAIN_SURFACES":
            checked.issues[^1].severity = pfInfo  # Asked for.

      # Fast intra-shutter camera continuity check on active shot tracks (nanoseconds)
      if shotInfo.eye != nil and shotInfo.aim != nil:
        let sTicks = shutterSampleTicks(f, fps)
        let shutterIssues = checkCameraShutterTriplet(
          frame = f,
          e0 = shotInfo.eye(sTicks[0]).rawVec3,
          e1 = shotInfo.eye(sTicks[1]).rawVec3,
          e2 = shotInfo.eye(sTicks[2]).rawVec3,
          a0 = shotInfo.aim(sTicks[0]).rawVec3,
          a1 = shotInfo.aim(sTicks[1]).rawVec3,
          a2 = shotInfo.aim(sTicks[2]).rawVec3,
          vfovRad = ex.art.camera.vfovRad,
          maxStepM = contThresholds.maxShutterCamJumpM,
        )
        for iss in shutterIssues:
          checked.issues.add iss

      result.frames.add checked
      for iss in checked.issues:
        result.issues.add iss
      if sampleFrames.len >= 2:
        sampledExposures.add (frame: f, ex: ex)

    if sampledExposures.len >= 2:
      let contIssues = auditSequenceContinuity(
        sampledExposures,
        fps = fps,
        cutFrames = cutFrames,
        thresholds = contThresholds,
      )
      for iss in contIssues:
        result.issues.add iss

  result.tally()
  result.elapsedMs = float64((getMonoTime() - t0).inNanoseconds) / 1_000_000.0

# ---------------------------------------------------------------------------
# 4. JSON Serialization & Human/LLM Report Formatting
# ---------------------------------------------------------------------------

func severityTag(s: PreflightSeverity): string {.inline.} =
  case s
  of pfInfo: "info"
  of pfWarn: "warn"
  of pfError: "error"

proc toJson*(iss: PreflightIssue): JsonNode =
  %*{
    "severity": severityTag(iss.severity),
    "code": iss.code,
    "frame": iss.frame,
    "piece": iss.piece,
    "message": iss.message,
    "hint": iss.hint,
  }

proc toJson*(p: PieceBoundsReport): JsonNode =
  %*{
    "name": p.name,
    "minPt": safeJsonVec3(p.minPt),
    "maxPt": safeJsonVec3(p.maxPt),
    "size": safeJsonVec3(p.size),
    "triCount": p.triCount,
    "isEmissive": p.isEmissive,
  }

proc toJson*(f: CameraFramingReport): JsonNode =
  %*{
    "shotName": f.shotName,
    "cameraPos": safeJsonVec3(f.cameraPos),
    "subjectCoverageX": safeJsonFloat(f.subjectCoverageX),
    "subjectCoverageY": safeJsonFloat(f.subjectCoverageY),
    "maxExtent": safeJsonFloat(f.maxExtent),
    "clippedEdges": %f.clippedEdges,
    "lightCardIntrusions": %f.lightCardIntrusions,
    "cameraBelowFloor": f.cameraBelowFloor,
  }

proc toJson*(r: FrameAuditReport): JsonNode =
  var piecesArr = newJArray()
  for p in r.pieces:
    piecesArr.add p.toJson()
  var issuesArr = newJArray()
  for iss in r.issues:
    issuesArr.add iss.toJson()
  %*{
    "frame": r.frame,
    "pieceCount": r.pieceCount,
    "totalTris": r.totalTris,
    "globalMinY": safeJsonFloat(r.globalMinY),
    "globalMaxY": safeJsonFloat(r.globalMaxY),
    "maxEstimatedTau": safeJsonFloat(r.maxEstimatedTau),
    "framing": r.framing.toJson(),
    "pieces": piecesArr,
    "issues": issuesArr,
  }

proc toJson*(r: SceneAuditReport): JsonNode =
  var framesArr = newJArray()
  for fr in r.frames:
    framesArr.add fr.toJson()
  var issuesArr = newJArray()
  for iss in r.issues:
    issuesArr.add iss.toJson()
  %*{
    "sceneName": r.sceneName,
    "ok": r.ok,
    "errorCount": r.errorCount,
    "warnCount": r.warnCount,
    "elapsedMs": (if isFinite(r.elapsedMs): %r.elapsedMs else: newJNull()),
    "frames": framesArr,
    "issues": issuesArr,
  }

proc formatReport*(r: SceneAuditReport): string =
  ## Format a concise human + LLM-readable preflight summary with exact remediation hints.
  var lines: seq[string]
  let status = if r.ok: "PASS" else: "FAIL"
  lines.add "[PREFLIGHT " & status & "] scene=\"" & r.sceneName & "\" frames=" & $r.frames.len &
    " errors=" & $r.errorCount & " warnings=" & $r.warnCount &
    " elapsed=" & fmtF64(r.elapsedMs, 2) & " ms"

  for fr in r.frames:
    let shotPart = if fr.framing.shotName.len > 0: " (" & fr.framing.shotName & ")" else: ""
    var line = "  Frame " & $fr.frame & shotPart & ": " & $fr.pieceCount & " pieces, " &
      $fr.totalTris & " tris, Y=[" & fmtF(fr.globalMinY, 3) & ".." & fmtF(fr.globalMaxY, 3) & "]m, " &
      "subject=" & fmtF(fr.framing.subjectCoverageX * 100.0'f32, 1) & "%x" &
      fmtF(fr.framing.subjectCoverageY * 100.0'f32, 1) & "%, maxExtent=" &
      fmtF(fr.framing.maxExtent, 2) & ", maxTau=" & fmtF(fr.maxEstimatedTau, 2)
    if fr.framing.clippedEdges.len > 0:
      line &= ", clipped=[" & fr.framing.clippedEdges.join(",") & "]"
    if fr.framing.lightCardIntrusions.len > 0:
      line &= ", lightIntrusions=" & $fr.framing.lightCardIntrusions.len
    lines.add line

  if r.issues.len == 0:
    lines.add "  No issues detected."
  else:
    lines.add "  Issues (" & $r.issues.len & "):"
    for iss in r.issues:
      let tag =
        case iss.severity
        of pfError: "ERROR"
        of pfWarn: "WARN "
        of pfInfo: "INFO "
      lines.add "    [" & tag & "] [f=" & $iss.frame & "] " & iss.code &
        " (" & iss.piece & "): " & iss.message
      if iss.hint.len > 0:
        lines.add "      -> Hint: " & iss.hint

  lines.join("\n")

# ---------------------------------------------------------------------------
# 5. Fast Low-Res Pure-Nim Preview Frame Renderer (`renderPreviewFrames`)
# ---------------------------------------------------------------------------

proc renderPreviewFrames*(
    sc: ComposedScene,
    frames: openArray[int],
    outDir: string,
    width = 320,
    height = 180,
    samples = 2,
    fps = 24
): seq[string] =
  ## Render fast low-res pure-Nim PNG preview frames and write `audit.json`
  ## into `outDir` (ready for `./sculpt sheet` contact-sheet inspection).
  if sc == nil:
    raise newException(ValueError, "renderPreviewFrames requires a non-nil ComposedScene")
  if frames.len == 0:
    raise newException(ValueError, "renderPreviewFrames requires at least one frame")
  if width <= 0 or height <= 0 or samples <= 0 or fps <= 0:
    raise newException(ValueError, "renderPreviewFrames requires positive width, height, samples, and fps")

  createDir(outDir)
  let audit = auditScene(sc, sampleFrames = frames, fps = fps)
  writeFile(outDir / "audit.json", audit.toJson().pretty() & "\n")

  let ed = sc.compileEdit()
  let settings = take(
    width = width,
    samples = samples,
    workers = 8,
    height = height,
    fps = Rate(num: int32(fps), den: 1),
  )

  result = newSeqOfCap[string](frames.len)
  for f in frames:
    var rf = expose(ed, f, settings)
    if sc.stage.usePrintGrade:
      applyPrintStock(rf.image, sc.stage.printGrade)
    let pngPath = outDir / ("frame_" & align($f, 4, '0') & ".png")
    savePng(rf, pngPath)
    result.add pngPath

# ---------------------------------------------------------------------------
# 6. Fast Multi-Threaded OIDN Scout & Directional Light Sweep
# ---------------------------------------------------------------------------

proc scoutScene*(
    sc: ComposedScene,
    frames: openArray[int],
    outDir: string,
    width = 608,
    height = 342,
    samples = 2,
    fps = 24,
    writeLinear = true
): ScoutResult =
  ## Fast multi-threaded 2-spp OIDN scout renderer: writes `frame_XXXX.png`
  ## (plus LookDev `LIN1` `frame_XXXX.lin` radiometric buffers when `writeLinear = true`)
  ## and `audit.json` into `outDir`.
  if sc == nil:
    raise newException(ValueError, "scoutScene requires a non-nil ComposedScene")
  if frames.len == 0:
    raise newException(ValueError, "scoutScene requires at least one frame")
  if width <= 0 or height <= 0 or samples <= 0 or fps <= 0:
    raise newException(ValueError, "scoutScene requires positive width, height, samples, and fps")

  let t0 = getMonoTime()
  createDir(outDir)
  let auditPath = outDir / "audit.json"
  var audit = auditScene(sc, sampleFrames = frames, fps = fps)

  let ed = sc.compileEdit()
  let workers = clamp(countProcessors(), 4, 24)
  let baseTake = take(
    width = width,
    samples = samples,
    workers = workers,
    height = height,
    fps = Rate(num: int32(fps), den: 1),
  )
  let oidnTake = baseTake.nativeFiltered(oidn.denoise)
  let ticksPerFrame = 48000'i64 div int64(fps)

  result = ScoutResult(
    frames: newSeqOfCap[string](frames.len),
    linearFiles: newSeqOfCap[string](if writeLinear: frames.len else: 0),
    auditJsonPath: auditPath,
  )

  for f in frames:
    let activeTake =
      if sc.stage.hasClimate:
        oidnTake
      else:
        let tk = Tick(max(0'i64, int64(f) * ticksPerFrame))
        let probeEx = ed.compositionAt(tk)(tk)
        if probeEx.light.useMeshLights: oidnTake else: baseTake
    let stem = outDir / ("frame_" & align($f, 4, '0'))
    let pngPath = stem & ".png"
    let linPath = if writeLinear: stem & ".lin" else: ""
    var rf = expose(ed, f, activeTake, linearPath = linPath)
    if sc.stage.usePrintGrade:
      applyPrintStock(rf.image, sc.stage.printGrade)
    savePng(rf, pngPath)
    audit.issues.add auditPicture(rf.image, f)
    result.frames.add pngPath
    if writeLinear:
      result.linearFiles.add linPath

  audit.tally()
  writeFile(auditPath, audit.toJson().pretty() & "\n")
  for iss in audit.issues:
    if iss.severity != pfInfo: result.issues.add iss
  result.elapsedMs = float64((getMonoTime() - t0).inNanoseconds) / 1_000_000.0
  result.msPerFrame = result.elapsedMs / float64(max(1, result.frames.len))

proc scoutLightSweep*(
    sc: ComposedScene,
    frame: int,
    outDir: string,
    azimuths: openArray[float32] = [-119'f32, -45'f32, 45'f32, 135'f32],
    altitudeDeg = 24'f32,
    width = 608,
    height = 342,
    samples = 2,
    fps = 24,
    writeLinear = true
): ScoutResult =
  ## Scout multiple directional sun azimuths on a single frame without mutating `sc`.
  ## Writes `az_<deg>.png` (+ matching `.lin` when `writeLinear = true`) and `audit.json`
  ## into `outDir` using fast multi-threaded OIDN denoising.
  if sc == nil:
    raise newException(ValueError, "scoutLightSweep requires a non-nil ComposedScene")
  if azimuths.len == 0:
    raise newException(ValueError, "scoutLightSweep requires at least one azimuth angle")
  if width <= 0 or height <= 0 or samples <= 0 or fps <= 0:
    raise newException(ValueError, "scoutLightSweep requires positive width, height, samples, and fps")
  if not isFinite(altitudeDeg):
    raise newException(ValueError, "scoutLightSweep requires finite altitudeDeg")
  for az in azimuths:
    if not isFinite(az):
      raise newException(ValueError, "scoutLightSweep requires finite azimuth angles")

  let t0 = getMonoTime()
  createDir(outDir)
  let auditPath = outDir / "audit.json"
  let audit = auditScene(sc, sampleFrames = [frame], fps = fps)
  writeFile(auditPath, audit.toJson().pretty() & "\n")

  let ed = sc.compileEdit()
  let ticksPerFrame = 48000'i64 div int64(fps)
  let nominalTick = Tick(max(0'i64, int64(frame) * ticksPerFrame))
  let baseComp = ed.compositionAt(nominalTick)
  let workers = clamp(countProcessors(), 4, 24)
  let sweepTake = take(
    width = width,
    samples = samples,
    workers = workers,
    height = height,
    fps = Rate(num: int32(fps), den: 1),
  ).nativeFiltered(oidn.denoise)

  result = ScoutResult(
    frames: newSeqOfCap[string](azimuths.len),
    linearFiles: newSeqOfCap[string](if writeLinear: azimuths.len else: 0),
    auditJsonPath: auditPath,
  )

  for az in azimuths:
    let targetDir = sunDirFromAngles(az, altitudeDeg)
    let savedBase = baseComp
    let sweepComp: Composition = proc(t: Tick): Exposure =
      result = savedBase(t)
      let prevSun = result.light.sun
      let hasPrevSun = prevSun.solidAngle > 0'f32 and length(prevSun.energy) > 0.5'f32
      let sunIrrad =
        if hasPrevSun:
          prevSun.energy * ((2.0'f32 - prevSun.oneMinusCos) * 0.5'f32)
        else:
          vec3(7.2'f32, 5.26'f32, 3.52'f32)
      let sunDiamDeg =
        if hasPrevSun and prevSun.oneMinusCos > 0'f32:
          let s = sqrt(clamp(prevSun.oneMinusCos * 0.5'f32, 0'f32, 1'f32))
          clamp(radToDeg(4.0'f32 * arcsin(s)), 0.1'f32, 20.0'f32)
        else:
          1.7'f32
      result.light.sun = sunlight(Direction[World](targetDir), sunIrrad, degrees(sunDiamDeg))
      result.light.keyDir = targetDir
      if not result.light.useMeshLights:
        result.light.useMeshLights = true
        result.light.diffuseBounces = max(result.light.diffuseBounces, 3)
        if result.light.environment == nil:
          result.light.environment = lateAfternoonCloudSky
        result.light.bounceSky = true
      elif result.light.diffuseBounces < 1:
        result.light.diffuseBounces = 3
      if result.light.environment == nil:
        result.light.environment = lateAfternoonCloudSky
        result.light.bounceSky = true

    let tag = formatAzimuthTag(az)
    let stem = outDir / tag
    let pngPath = stem & ".png"
    let linPath = if writeLinear: stem & ".lin" else: ""
    var rf = sweepComp.expose(frame, sweepTake, linearPath = linPath)
    if sc.stage.usePrintGrade:
      applyPrintStock(rf.image, sc.stage.printGrade)
    savePng(rf, pngPath)
    result.frames.add pngPath
    if writeLinear:
      result.linearFiles.add linPath

  result.elapsedMs = float64((getMonoTime() - t0).inNanoseconds) / 1_000_000.0
  result.msPerFrame = result.elapsedMs / float64(max(1, result.frames.len))

# ---------------------------------------------------------------------------
# 7. Motion & Catch Physics Preflight Auditor (`auditMotionPhysics`)
# ---------------------------------------------------------------------------

proc auditMotionPhysics*(
    samples: openArray[MotionSample],
    fps = 24,
    maxGs = 6.0'f32,
    piece = "trajectory",
    gravity = 9.81'f32
): seq[PreflightIssue] =
  ## Audit a sampled rigid-body / character choreography trajectory for physical realism
  ## using finite-difference kinematics. Maps `PHANTOM_AIR_FORCE`, `INSTANT_STOP_VIOLATION`,
  ## `WRONG_LEAN_DIRECTION`, and `UNEARNED_AIR_SPIN` directly into `PreflightIssue` entries
  ## with actionable remediation hints.
  if fps <= 0:
    raise newException(ValueError, "auditMotionPhysics requires fps > 0")
  if not isFinite(maxGs) or maxGs <= 0.0'f32:
    raise newException(ValueError, "auditMotionPhysics requires maxGs > 0")
  if not isFinite(gravity) or gravity <= 0.0'f32:
    raise newException(ValueError, "auditMotionPhysics requires gravity > 0")

  let violations = auditTrajectoryPhysics(samples, maxGs = maxGs, gravity = gravity)
  result = newSeqOfCap[PreflightIssue](violations.len)
  let pieceName = if piece.len > 0: piece else: "trajectory"
  for v in violations:
    let frameNum = max(0, int(round(v.tSec * float32(fps))))
    let sev =
      case v.kind
      of pvPhantomAirForce, pvInstantStop, pvUnearnedAirSpin, pvWrongLeanDirection:
        pfError
    result.add PreflightIssue(
      severity: sev,
      code: v.code,
      frame: frameNum,
      piece: pieceName,
      message: v.message,
      hint: v.hint,
    )
