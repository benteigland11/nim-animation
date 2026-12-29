## Vehicle-First Silhouette Partitioner (`sculpt/vehicle_shell`).
##
## Author a transforming machine starting from its closed vehicle silhouette:
## 1. Define the closed-vehicle `envelope`, continuous horizontal `LiveryBand` stripes,
##    and individual or X-mirrored `ShellZone` panels in closed-vehicle coordinates.
## 2. Bind each `ShellZone` to the `nim-physics` `Recipe` carrier body that inherits it.
## 3. `carrierLocalPose` computes the exact inverse rest-pose attachment
##    `moveBy(-carrierRestCenter) * ...` (plus optional smooth ease into `dockDelta`
##    over `[moveStart, moveEnd]`) so that at `t = 0` every zone lands mathematically
##    flush at its authored vehicle coordinates (error < 1e-5 m).
## 4. `emitVehicleShell` mounts every zone onto its live carrier pose, automatically
##    clips overlapping livery bands across panel faces, emits optional louvres and
##    fasteners, and returns `seq[TaggedPiece]` with exact projected world AABBs and
##    semantic `CollisionRole` metadata for topology-aware clearance auditing.
import std/[macros, math, sets]
import ./[spatial_grammar, rigid, mech_kit]
from ../mesh/rig import Quat, quatIdentity, composeTrs, slerp

export spatial_grammar, rigid

type
  CollisionRole* = enum
    crStructural
    crBonded
    crTrim
    crTread

  LiveryBand* = object
    yMin*, yMax*: float32
    finish*: Finish
    thickness*: float32
    faces*: set[FaceDir]
    angledStripes*: seq[seq[array[2, float32]]] ## Optional 2D angled stripe/chevron polygons clipped onto `faces`

  ClippedDecalSpec* = object
    polygons*: seq[seq[array[2, float32]]] ## 2D polygons in closed-vehicle face (U, V) coordinates
    finish*: Finish
    thickness*: float32
    normalOffset*: float32
    faces*: set[FaceDir]

  ShellZone* = object
    name*: string
    vehicleBox*: SpatialBox
    hullKind*: HullProfileKind
    taperFace*: FaceDir
    taperScaleU*, taperScaleV*: float32
    carrierPart*: string
    dockDelta*: Pose
    moveStart*, moveEnd*: Tick
    role*: CollisionRole
    finish*, trimFinish*: Finish
    bevel*: float32
    addLouvres*: bool
    louvreFace*: FaceDir
    louvreCount*: int
    addFasteners*: bool
    fastenerFace*: FaceDir
    fastenerFinish*: Finish
    useLivery*: bool

  VehicleShellPlan* = object
    name*: string
    envelope*: SpatialBox
    zones*: seq[ShellZone]
    liveries*: seq[LiveryBand]
    decals*: seq[ClippedDecalSpec]

  TaggedPiece* = object
    name*, carrierPart*: string
    role*: CollisionRole
    worldCenter*, worldHalfExtents*: Vec3

# ---------------------------------------------------------------------------
# Default Finishes & Rigid-Transform Utilities
# ---------------------------------------------------------------------------
func defaultShellTrimFinish*(): Finish =
  enamel(vec3(0.14'f32, 0.15'f32, 0.17'f32), metal = 0.72'f32, roughness = 0.34'f32)

func defaultShellFastenerFinish*(): Finish =
  enamel(vec3(0.55'f32, 0.57'f32, 0.60'f32), metal = 0.90'f32, roughness = 0.24'f32)

func mirrorFaceX*(f: FaceDir): FaceDir {.inline.} =
  case f
  of facePosX: faceNegX
  of faceNegX: facePosX
  else: f

func isInitializedPose(p: Pose): bool {.inline.} =
  abs(p.cols[3][3]) > 0.5'f32

func poseOrIdentity(p: Pose): Pose {.inline.} =
  if isInitializedPose(p): p else: identity[Local, Local]()

func mirrorPoseX*(p: Pose): Pose =
  ## Reflect a right-handed rigid `Pose` across the YZ plane (`S * M * S`, `S = diag(-1, 1, 1)`).
  let m = poseOrIdentity(p)
  result = identity[Local, Local]()
  result.cols[0] = [ m.cols[0][0], -m.cols[0][1], -m.cols[0][2], 0'f32]
  result.cols[1] = [-m.cols[1][0],  m.cols[1][1],  m.cols[1][2], 0'f32]
  result.cols[2] = [-m.cols[2][0],  m.cols[2][1],  m.cols[2][2], 0'f32]
  result.cols[3] = [-m.cols[3][0],  m.cols[3][1],  m.cols[3][2], 1'f32]

func matrixToQuat*(p: Pose): Quat =
  ## Extract unit quaternion from the upper-left 3x3 rotation block of `p`
  ## (matching `src/mesh/rig.quatToAffine` column-indexed layout).
  let m = poseOrIdentity(p)
  let m00 = float64(m.cols[0][0]); let m01 = float64(m.cols[1][0]); let m02 = float64(m.cols[2][0])
  let m10 = float64(m.cols[0][1]); let m11 = float64(m.cols[1][1]); let m12 = float64(m.cols[2][1])
  let m20 = float64(m.cols[0][2]); let m21 = float64(m.cols[1][2]); let m22 = float64(m.cols[2][2])
  let tr = m00 + m11 + m22
  var x, y, z, w: float64
  if tr > 0.0:
    let s = 2.0 * sqrt(tr + 1.0)
    w = 0.25 * s
    x = (m21 - m12) / s
    y = (m02 - m20) / s
    z = (m10 - m01) / s
  elif m00 > m11 and m00 > m22:
    let s = 2.0 * sqrt(max(1.0 + m00 - m11 - m22, 1e-12))
    w = (m21 - m12) / s
    x = 0.25 * s
    y = (m01 + m10) / s
    z = (m02 + m20) / s
  elif m11 > m22:
    let s = 2.0 * sqrt(max(1.0 + m11 - m00 - m22, 1e-12))
    w = (m02 - m20) / s
    x = (m01 + m10) / s
    y = 0.25 * s
    z = (m12 + m21) / s
  else:
    let s = 2.0 * sqrt(max(1.0 + m22 - m00 - m11, 1e-12))
    w = (m10 - m01) / s
    x = (m02 + m20) / s
    y = (m12 + m21) / s
    z = 0.25 * s
  let n = sqrt(x * x + y * y + z * z + w * w)
  if n <= 1e-12:
    return quatIdentity()
  let inv = 1.0 / n
  Quat(x: float32(x * inv), y: float32(y * inv), z: float32(z * inv), w: float32(w * inv))

func blendDockPose(dockDelta: Pose, u: float32): Pose =
  if u <= 0'f32 or not isInitializedPose(dockDelta):
    return identity[Local, Local]()
  if u >= 1'f32:
    return dockDelta
  let t = dockDelta.translationPart * u
  let q = slerp(quatIdentity(), matrixToQuat(dockDelta), float64(u))
  composeTrs[Local, Local](t, q)

# ---------------------------------------------------------------------------
# Exact Inverse Rest-Pose Attachment & World-AABB Projection
# ---------------------------------------------------------------------------
func carrierLocalPose*(zone: ShellZone, carrierRestCenter: Vec3, t: Tick): Pose =
  ## Compute the exact carrier-local attachment pose for `zone`:
  ##   `moveBy(-carrierRestCenter) * (moveBy(zc) * blendedDock * moveBy(-zc))`
  ## At `t = 0` (or `t <= moveStart`), `blendedDock == identity`, so when the carrier
  ## sits at `moveBy(carrierRestCenter)`, `carrierPose * carrierLocalPose == identity`,
  ## placing `zone.vehicleBox` mathematically flush at its closed-vehicle coordinates
  ## (error < 1e-5 m). Over `[moveStart, moveEnd]`, `dockDelta` eases in smoothly around
  ## `zone.vehicleBox.center`.
  if not isFinite(carrierRestCenter):
    raise newException(ValueError, "carrierLocalPose: non-finite carrierRestCenter")
  let invRest = moveBy(-carrierRestCenter[0], -carrierRestCenter[1], -carrierRestCenter[2])
  let sTick = int64(zone.moveStart)
  let eTick = int64(zone.moveEnd)
  if eTick <= sTick or int64(t) <= sTick or not isInitializedPose(zone.dockDelta):
    return invRest
  let raw = clamp(float32(int64(t) - sTick) / float32(eTick - sTick), 0'f32, 1'f32)
  let u = raw * raw * (3'f32 - 2'f32 * raw)
  if u <= 0'f32:
    return invRest
  let delta = blendDockPose(zone.dockDelta, u)
  let zc = zone.vehicleBox.center
  invRest * moveBy(zc[0], zc[1], zc[2]) * delta * moveBy(-zc[0], -zc[1], -zc[2])

func taggedPieceFromWorldPose*(name, carrierPart: string, role: CollisionRole,
                               worldPose: Affine[Local, World],
                               b: SpatialBox): TaggedPiece =
  ## Project oriented local box `b` through `worldPose` into an exact tight world AABB.
  let c = b.center
  let hx = b.size[0] * 0.5'f32
  let hy = b.size[1] * 0.5'f32
  let hz = b.size[2] * 0.5'f32
  let wc = apply(worldPose, localPoint(c[0], c[1], c[2])).rawVec3
  var whe: Vec3
  for row in 0 .. 2:
    whe[row] = abs(worldPose.cols[0][row]) * hx +
               abs(worldPose.cols[1][row]) * hy +
               abs(worldPose.cols[2][row]) * hz
  TaggedPiece(
    name: name,
    carrierPart: carrierPart,
    role: role,
    worldCenter: wc,
    worldHalfExtents: whe)

func taggedPieceFromMount*(name, carrierPart: string, role: CollisionRole,
                           site: Mount, b: SpatialBox): TaggedPiece =
  ## Project oriented local box `b` mounted at `site` into an exact tight world AABB.
  let c = b.center
  let hx = b.size[0] * 0.5'f32
  let hy = b.size[1] * 0.5'f32
  let hz = b.size[2] * 0.5'f32
  let wc = site.worldPoint(localPoint(c[0], c[1], c[2])).rawVec3
  let ex = site.worldPoint(localPoint(c[0] + hx, c[1], c[2])).rawVec3 - wc
  let ey = site.worldPoint(localPoint(c[0], c[1] + hy, c[2])).rawVec3 - wc
  let ez = site.worldPoint(localPoint(c[0], c[1], c[2] + hz)).rawVec3 - wc
  var whe: Vec3
  for row in 0 .. 2:
    whe[row] = abs(ex[row]) + abs(ey[row]) + abs(ez[row])
  TaggedPiece(
    name: name,
    carrierPart: carrierPart,
    role: role,
    worldCenter: wc,
    worldHalfExtents: whe)

# ---------------------------------------------------------------------------
# Livery Band Clipping
# ---------------------------------------------------------------------------
func clipLiveryToFace*(box: SpatialBox, band: LiveryBand, face: FaceDir,
                       tag = ""): tuple[valid: bool, box: SpatialBox] =
  ## Clip horizontal closed-vehicle `LiveryBand` `[yMin, yMax]` onto `face` of `box`.
  ## Embeds slightly inside the face and protrudes by `band.thickness` so adjacent
  ## panels share a razor-continuous painted band with zero coplanar z-fighting.
  if face notin band.faces:
    return (false, box)
  let proud = max(band.thickness, 0.001'f32)
  let bMin = boxMin(box)
  let bMax = boxMax(box)
  case face
  of facePosX, faceNegX:
    let clipMinY = max(bMin[1], band.yMin)
    let clipMaxY = min(bMax[1], band.yMax)
    let clipH = clipMaxY - clipMinY
    if clipH <= 1e-4'f32:
      return (false, box)
    let embed = min(0.0015'f32, box.size[0] * 0.2'f32)
    let thick = proud + embed
    let sign = if face == facePosX: 1'f32 else: -1'f32
    let faceX = box.center[0] + sign * box.size[0] * 0.5'f32
    let cx = faceX + sign * (proud - embed) * 0.5'f32
    let cy = 0.5'f32 * (clipMinY + clipMaxY)
    (true, makeBox([cx, cy, box.center[2]], [thick, clipH, box.size[2]], tag))
  of facePosZ, faceNegZ:
    let clipMinY = max(bMin[1], band.yMin)
    let clipMaxY = min(bMax[1], band.yMax)
    let clipH = clipMaxY - clipMinY
    if clipH <= 1e-4'f32:
      return (false, box)
    let embed = min(0.0015'f32, box.size[2] * 0.2'f32)
    let thick = proud + embed
    let sign = if face == facePosZ: 1'f32 else: -1'f32
    let faceZ = box.center[2] + sign * box.size[2] * 0.5'f32
    let cz = faceZ + sign * (proud - embed) * 0.5'f32
    let cy = 0.5'f32 * (clipMinY + clipMaxY)
    (true, makeBox([box.center[0], cy, cz], [box.size[0], clipH, thick], tag))
  of facePosY, faceNegY:
    let faceY = if face == facePosY: bMax[1] else: bMin[1]
    if faceY < band.yMin - 1e-4'f32 or faceY > band.yMax + 1e-4'f32:
      return (false, box)
    let embed = min(0.0015'f32, box.size[1] * 0.2'f32)
    let thick = proud + embed
    let sign = if face == facePosY: 1'f32 else: -1'f32
    let cy = faceY + sign * (proud - embed) * 0.5'f32
    (true, makeBox([box.center[0], cy, box.center[2]], [box.size[0], thick, box.size[2]], tag))

func faceDecalRectAndPose*(box: SpatialBox,
                           face: FaceDir): tuple[rectMin, rectMax: array[2, float32], facePose: Pose] =
  ## Compute closed-vehicle 2D `(U, V)` panel bounds and the exact 3D `facePose`
  ## mapping `(u, v, z)` into `box`'s `face` plane so split panels share one seamless
  ## coordinate frame for angled racing stripes and diagonal chevrons.
  let f = faceFrame(box, face)
  let u = f.tangentU.fromSg
  let v = f.tangentV.fromSg
  let n = f.normal.fromSg
  let c = box.center.fromSg
  let fc = f.center.fromSg
  let uCenter = dot(c, u)
  let vCenter = dot(c, v)
  let rectMin = [uCenter - f.width * 0.5'f32, vCenter - f.height * 0.5'f32]
  let rectMax = [uCenter + f.width * 0.5'f32, vCenter + f.height * 0.5'f32]
  let planeOrigin = n * dot(fc, n)
  var pose = moveBy(planeOrigin[0], planeOrigin[1], planeOrigin[2])
  for j in 0 .. 2:
    pose.cols[0][j] = u[j]
    pose.cols[1][j] = v[j]
    pose.cols[2][j] = n[j]
  (rectMin, rectMax, pose)

# ---------------------------------------------------------------------------
# Plain Typed Builders & Validation
# ---------------------------------------------------------------------------
func initVehicleShell*(name: string, envelope: SpatialBox): VehicleShellPlan =
  if name.len == 0:
    raise newException(ValueError, "VehicleShellPlan name cannot be empty")
  VehicleShellPlan(name: name, envelope: envelope, zones: @[], liveries: @[], decals: @[])

func addLivery*(plan: var VehicleShellPlan, yMin, yMax: float32, finish: Finish,
                thickness = 0.004'f32,
                faces = {facePosX, faceNegX, facePosZ, faceNegZ},
                angledStripes: seq[seq[array[2, float32]]] = @[]) =
  if angledStripes.len == 0:
    if not isFinite(yMin) or not isFinite(yMax) or yMax <= yMin:
      raise newException(ValueError, "LiveryBand requires finite yMax > yMin")
  else:
    for poly in angledStripes:
      if poly.len < 3:
        raise newException(ValueError, "LiveryBand angledStripes polygon requires >= 3 vertices")
  if not isFinite(thickness) or thickness <= 0'f32:
    raise newException(ValueError, "LiveryBand thickness must be finite and > 0")
  plan.liveries.add LiveryBand(
    yMin: yMin, yMax: yMax, finish: finish,
    thickness: thickness, faces: faces,
    angledStripes: angledStripes)

func addClippedDecal*(plan: var VehicleShellPlan,
                      polygons: openArray[seq[array[2, float32]]],
                      finish: Finish,
                      thickness = 0.0025'f32,
                      normalOffset = 0.001'f32,
                      faces = {facePosX, faceNegX, facePosZ, faceNegZ}) =
  ## Register one or more 2D closed-vehicle polygons (angled racing stripes, chevrons,
  ## or unit graphics) that clip cleanly onto every overlapping `ShellZone` face.
  if polygons.len == 0:
    raise newException(ValueError, "addClippedDecal requires at least one polygon")
  if not isFinite(thickness) or thickness <= 0'f32:
    raise newException(ValueError, "ClippedDecalSpec requires positive finite thickness")
  if not isFinite(normalOffset) or normalOffset < 0'f32:
    raise newException(ValueError, "ClippedDecalSpec requires finite normalOffset >= 0")
  var copied = newSeqOfCap[seq[array[2, float32]]](polygons.len)
  for poly in polygons:
    if poly.len < 3:
      raise newException(ValueError, "ClippedDecalSpec polygon requires >= 3 vertices")
    copied.add poly
  plan.decals.add ClippedDecalSpec(
    polygons: copied, finish: finish,
    thickness: thickness, normalOffset: normalOffset, faces: faces)

func addClippedDecal*(plan: var VehicleShellPlan,
                      polygon: openArray[array[2, float32]],
                      finish: Finish,
                      thickness = 0.0025'f32,
                      normalOffset = 0.001'f32,
                      faces = {facePosX, faceNegX, facePosZ, faceNegZ}) =
  ## Single-polygon convenience overload of `addClippedDecal`.
  plan.addClippedDecal([@polygon], finish, thickness = thickness,
                       normalOffset = normalOffset, faces = faces)

func addZone*(plan: var VehicleShellPlan, name: string, vehicleBox: SpatialBox,
              carrierPart: string, finish: Finish,
              trimFinish = defaultShellTrimFinish(),
              role = crStructural,
              hullKind = hkBeveledBox,
              taperFace = facePosY,
              taperScaleU = 0.78'f32, taperScaleV = 0.78'f32,
              dockDelta = identity[Local, Local](),
              moveStart = Tick(0), moveEnd = Tick(0),
              bevel = 0.006'f32,
              addLouvres = false, louvreFace = faceNegZ, louvreCount = 4,
              addFasteners = false, fastenerFace = facePosZ,
              fastenerFinish = defaultShellFastenerFinish(),
              useLivery = true) =
  if name.len == 0 or '/' in name:
    raise newException(ValueError, "ShellZone name must be non-empty and contain no '/'")
  if carrierPart.len == 0:
    raise newException(ValueError, "ShellZone `" & name & "` requires a carrierPart")
  if int64(moveEnd) < int64(moveStart):
    raise newException(ValueError, "ShellZone `" & name & "` requires moveEnd >= moveStart")
  if not isFinite(bevel) or bevel < 0'f32:
    raise newException(ValueError, "ShellZone `" & name & "` requires finite bevel >= 0")
  var boxed = vehicleBox
  if boxed.tag.len == 0:
    boxed.tag = name
  plan.zones.add ShellZone(
    name: name,
    vehicleBox: boxed,
    hullKind: hullKind,
    taperFace: taperFace,
    taperScaleU: taperScaleU,
    taperScaleV: taperScaleV,
    carrierPart: carrierPart,
    dockDelta: poseOrIdentity(dockDelta),
    moveStart: moveStart,
    moveEnd: moveEnd,
    role: role,
    finish: finish,
    trimFinish: trimFinish,
    bevel: bevel,
    addLouvres: addLouvres,
    louvreFace: louvreFace,
    louvreCount: louvreCount,
    addFasteners: addFasteners,
    fastenerFace: fastenerFace,
    fastenerFinish: fastenerFinish,
    useLivery: useLivery)

func addMirroredZone*(plan: var VehicleShellPlan, baseName: string,
                      vehicleBoxR: SpatialBox, carrierBase: string,
                      finish: Finish,
                      trimFinish = defaultShellTrimFinish(),
                      role = crStructural,
                      hullKind = hkBeveledBox,
                      taperFace = facePosY,
                      taperScaleU = 0.78'f32, taperScaleV = 0.78'f32,
                      dockDelta = identity[Local, Local](),
                      moveStart = Tick(0), moveEnd = Tick(0),
                      bevel = 0.006'f32,
                      addLouvres = false, louvreFace = faceNegZ, louvreCount = 4,
                      addFasteners = false, fastenerFace = facePosZ,
                      fastenerFinish = defaultShellFastenerFinish(),
                      useLivery = true) =
  ## Add symmetric starboard (`.R`) and port (`.L`) shell zones mirrored across X,
  ## automatically binding `carrierBase.R` and `carrierBase.L`.
  let nameR = starboard.sided(baseName)
  let nameL = port.sided(baseName)
  let carrierR = starboard.sided(carrierBase)
  let carrierL = port.sided(carrierBase)
  var boxR = vehicleBoxR
  boxR.tag = nameR
  let boxL = mirrorBoxX(boxR, nameL)
  plan.addZone(
    name = nameR, vehicleBox = boxR, carrierPart = carrierR, finish = finish,
    trimFinish = trimFinish, role = role, hullKind = hullKind,
    taperFace = taperFace, taperScaleU = taperScaleU, taperScaleV = taperScaleV,
    dockDelta = dockDelta, moveStart = moveStart, moveEnd = moveEnd,
    bevel = bevel, addLouvres = addLouvres, louvreFace = louvreFace,
    louvreCount = louvreCount, addFasteners = addFasteners,
    fastenerFace = fastenerFace, fastenerFinish = fastenerFinish,
    useLivery = useLivery)
  plan.addZone(
    name = nameL, vehicleBox = boxL, carrierPart = carrierL, finish = finish,
    trimFinish = trimFinish, role = role, hullKind = hullKind,
    taperFace = mirrorFaceX(taperFace), taperScaleU = taperScaleU, taperScaleV = taperScaleV,
    dockDelta = mirrorPoseX(dockDelta), moveStart = moveStart, moveEnd = moveEnd,
    bevel = bevel, addLouvres = addLouvres, louvreFace = mirrorFaceX(louvreFace),
    louvreCount = louvreCount, addFasteners = addFasteners,
    fastenerFace = mirrorFaceX(fastenerFace), fastenerFinish = fastenerFinish,
    useLivery = useLivery)

func validateVehicleShell*(plan: VehicleShellPlan) =
  if plan.name.len == 0:
    raise newException(ValueError, "VehicleShellPlan requires a non-empty name")
  var seen = initHashSet[string]()
  for z in plan.zones:
    if z.name.len == 0 or '/' in z.name:
      raise newException(ValueError, "Invalid ShellZone name: `" & z.name & "`")
    if seen.containsOrIncl(z.name):
      raise newException(ValueError, "Duplicate ShellZone name: `" & z.name & "`")
    if z.carrierPart.len == 0:
      raise newException(ValueError, "ShellZone `" & z.name & "` missing carrierPart")
    if int64(z.moveEnd) < int64(z.moveStart):
      raise newException(ValueError, "ShellZone `" & z.name & "` has moveEnd < moveStart")
  for b in plan.liveries:
    if b.thickness <= 0'f32 or not isFinite(b.thickness):
      raise newException(ValueError, "Invalid LiveryBand in VehicleShellPlan `" & plan.name & "`")
    if b.angledStripes.len == 0:
      if not isFinite(b.yMin) or not isFinite(b.yMax) or b.yMax <= b.yMin:
        raise newException(ValueError, "Invalid LiveryBand in VehicleShellPlan `" & plan.name & "`")
    else:
      for poly in b.angledStripes:
        if poly.len < 3:
          raise newException(ValueError, "Invalid angled stripe polygon in VehicleShellPlan `" & plan.name & "`")
  for d in plan.decals:
    if d.polygons.len == 0 or not isFinite(d.thickness) or d.thickness <= 0'f32 or
       not isFinite(d.normalOffset) or d.normalOffset < 0'f32:
      raise newException(ValueError, "Invalid ClippedDecalSpec in VehicleShellPlan `" & plan.name & "`")
    for poly in d.polygons:
      if poly.len < 3:
        raise newException(ValueError, "Invalid ClippedDecalSpec polygon in VehicleShellPlan `" & plan.name & "`")

# ---------------------------------------------------------------------------
# Sculpture Emission
# ---------------------------------------------------------------------------
proc emitVehicleShell*(art: var Sculpture, rootMount: Mount,
                       shell: VehicleShellPlan, plan: Recipe,
                       poses: openArray[Pose], t: Tick): seq[TaggedPiece] =
  ## Emit every `ShellZone` parented to its live `poses[plan.partIndex(zone.carrierPart)]`,
  ## clip overlapping `LiveryBand` stripes onto exterior faces, emit optional louvres and
  ## fasteners, and return exact world-AABB `TaggedPiece` records for clearance auditing.
  shell.validateVehicleShell()
  result = newSeqOfCap[TaggedPiece](shell.zones.len)
  for zone in shell.zones:
    let idx = plan.partIndex(zone.carrierPart)
    if idx < 0 or idx >= poses.len:
      raise newException(ValueError, "emitVehicleShell: pose index out of range for `" & zone.carrierPart & "`")
    let part = plan.parts[idx]
    let restCenter = vec3(part.center[0], part.center[1], part.center[2])
    let localPose = carrierLocalPose(zone, restCenter, t)
    let zoneMount = rootMount.child(zone.name, poses[idx] * localPose)

    # 1. Primary zone hull geometry
    var hullMesh: Mesh = nil
    var hullPose: Pose = identity[Local, Local]()
    case zone.hullKind
    of hkBeveledBox:
      hullMesh = beveledBoxMesh(zone.vehicleBox, bevel = zone.bevel)
      art.put(zoneMount, zone.name & "_hull", hullMesh, zone.finish)
    of hkTaperedCap:
      hullMesh = taperedHullMesh(zone.vehicleBox, zone.taperFace,
                                 scaleU = zone.taperScaleU, scaleV = zone.taperScaleV,
                                 bevel = zone.bevel)
      art.put(zoneMount, zone.name & "_hull", hullMesh, zone.finish)
    of hkLoftedArmor:
      let topScale = clamp(min(zone.taperScaleU, zone.taperScaleV), 0.25'f32, 1.0'f32)
      hullMesh = loftedHullMesh(zone.vehicleBox, zone.taperFace,
                                armorStations(topScale, 0.18'f32, 0.24'f32), sides = 16)
      art.put(zoneMount, zone.name & "_hull", hullMesh, zone.finish)
    of hkPressedShell:
      let heel = clamp(zone.taperScaleU, 0.2'f32, 1.0'f32)
      let nose = clamp(zone.taperScaleV, 0.2'f32, 1.0'f32)
      (hullMesh, hullPose) = art.emitPressedShell(
        zoneMount, zone.vehicleBox, zone.taperFace, zone.finish,
        heel = heel, nose = nose, name = zone.name & "_hull")

    # 2. Clipped continuous horizontal livery bands & angled stripes / decals
    if zone.useLivery:
      for bi, band in shell.liveries:
        for face in FaceDir:
          if face notin band.faces: continue
          if band.angledStripes.len == 0:
            let tag = zone.name & "_livery_" & $bi & "_" & $face
            let clipped = clipLiveryToFace(zone.vehicleBox, band, face, tag = tag)
            if clipped.valid:
              let stripBevel = min(band.thickness * 0.25'f32, 0.001'f32)
              art.emitBox(zoneMount, clipped.box, band.finish,
                          bevel = stripBevel, name = tag)
          else:
            let (rectMin, rectMax, fPose) = faceDecalRectAndPose(zone.vehicleBox, face)
            for si, poly in band.angledStripes:
              let tag = zone.name & "_livery_" & $bi & "_s" & $si & "_" & $face
              discard art.emitClippedDecal(zoneMount, tag, fPose, rectMin, rectMax, poly,
                                           band.finish, thickness = band.thickness,
                                           normalOffset = 0.001'f32)
      for di, decal in shell.decals:
        for face in FaceDir:
          if face notin decal.faces: continue
          let (rectMin, rectMax, fPose) = faceDecalRectAndPose(zone.vehicleBox, face)
          for pi, poly in decal.polygons:
            let tag = zone.name & "_decal_" & $di & "_p" & $pi & "_" & $face
            discard art.emitClippedDecal(zoneMount, tag, fPose, rectMin, rectMax, poly,
                                         decal.finish, thickness = decal.thickness,
                                         normalOffset = decal.normalOffset)

    # 3. Optional louvre ventilation bank
    if zone.addLouvres and zone.louvreCount > 0:
      let f = faceFrame(zone.vehicleBox, zone.louvreFace)
      let marginU = min(0.025'f32, f.width * 0.15'f32)
      let marginV = min(0.025'f32, f.height * 0.15'f32)
      let slatDepth = min(0.018'f32, max(0.006'f32, min(f.width, f.height) * 0.12'f32))
      art.emitLouvres(zoneMount, zone.vehicleBox, zone.louvreFace,
                      count = zone.louvreCount, finish = zone.trimFinish,
                      slatDepth = slatDepth, marginU = marginU, marginV = marginV,
                      name = zone.name & "_louvre")

    # 4. Optional perimeter hex fasteners (surface-projected onto non-box hulls!)
    if zone.addFasteners:
      let f = faceFrame(zone.vehicleBox, zone.fastenerFace)
      let minSpan = min(f.width, f.height)
      if minSpan > 0.02'f32:
        let inset = min(0.02'f32, minSpan * 0.18'f32)
        let boltFlat = clamp(minSpan * 0.032'f32, 0.006'f32, 0.016'f32)
        let pitch = max(0.12'f32, boltFlat * 4'f32)
        if zone.hullKind == hkBeveledBox:
          art.emitFasteners(zoneMount, zone.vehicleBox, zone.fastenerFace,
                            zone.fastenerFinish,
                            insetFromEdge = inset, pitch = pitch,
                            acrossFlats = boltFlat, headHeight = boltFlat * 0.55'f32,
                            minPerEdge = 2, name = zone.name & "_bolt")
        else:
          art.emitProjectedFasteners(zoneMount, zone.vehicleBox, zone.fastenerFace,
                                     hullMesh, hullPose, zone.fastenerFinish,
                                     insetFromEdge = inset, pitch = pitch,
                                     acrossFlats = boltFlat, headHeight = boltFlat * 0.55'f32,
                                     minPerEdge = 2, name = zone.name & "_bolt")

    # 5. Exact world-space AABB for downstream clearance auditing
    result.add taggedPieceFromMount(zone.name, zone.carrierPart, zone.role,
                                    zoneMount, zone.vehicleBox)

# ---------------------------------------------------------------------------
# Declarative Compile-Time Macro: `vehicleShell`
# ---------------------------------------------------------------------------
proc nameExprFromUntyped(name: NimNode): NimNode {.compileTime.} =
  case name.kind
  of nnkStrLit, nnkRStrLit, nnkTripleStrLit:
    name
  of nnkIdent:
    let lit = newLit(name.strVal)
    quote do:
      when declared(`name`):
        when typeof(`name`) is string: `name`
        else: `lit`
      else: `lit`
  else:
    name

macro vehicleShell*(name: untyped, envelope: SpatialBox, body: untyped): untyped =
  ## Declarative vehicle-first silhouette partitioner DSL.
  ## Works in both `const` (compile-time) and runtime bindings.
  ##
  ## Supported directives:
  ## - `livery(yMin, yMax, finish, thickness = 0.004'f32, faces = ..., angledStripes = @[])`
  ## - `clippedDecal(polygon(s), finish, thickness = 0.0025'f32, normalOffset = 0.001'f32, faces = ...)`
  ## - `zone(name, vehicleBox, carrierPart, finish, ...)`
  ## - `mirroredZone(baseName, vehicleBoxR, carrierBase, finish, ...)`
  ## - `raw:` direct Nim block with `shell` (`var VehicleShellPlan`) in scope
  if body.kind != nnkStmtList or body.len == 0:
    error("vehicleShell body cannot be empty", body)
  let planSym = genSym(nskVar, "vShellPlan")
  let nameExpr = nameExprFromUntyped(name)
  var bodyStmts = newStmtList()

  for st in body:
    if st.kind == nnkCommentStmt: continue
    if st.kind notin {nnkCall, nnkCommand} or st[0].kind != nnkIdent:
      error("Expected vehicleShell directive (`livery`, `clippedDecal`, `zone`, `mirroredZone`, `raw`)", st)
    let verb = st[0].strVal
    case verb
    of "livery":
      var call = newCall(bindSym"addLivery", planSym)
      for i in 1 ..< st.len: call.add st[i]
      call.copyLineInfo(st)
      bodyStmts.add call
    of "clippedDecal":
      var call = newCall(bindSym"addClippedDecal", planSym)
      for i in 1 ..< st.len: call.add st[i]
      call.copyLineInfo(st)
      bodyStmts.add call
    of "zone":
      var call = newCall(bindSym"addZone", planSym)
      for i in 1 ..< st.len: call.add st[i]
      call.copyLineInfo(st)
      bodyStmts.add call
    of "mirroredZone":
      var call = newCall(bindSym"addMirroredZone", planSym)
      for i in 1 ..< st.len: call.add st[i]
      call.copyLineInfo(st)
      bodyStmts.add call
    of "raw":
      if st.len != 2 or st[1].kind != nnkStmtList:
        error("Use `raw:` followed by a block of Nim statements", st)
      let shellIdent = ident"shell"
      let rawBody = st[1]
      let rawBlock = quote do:
        block:
          template `shellIdent`(): var VehicleShellPlan {.used.} = `planSym`
          `rawBody`
      rawBlock.copyLineInfo(st)
      bodyStmts.add rawBlock
    else:
      error("Unknown vehicleShell directive `" & verb & "` (expected `livery`, `clippedDecal`, `zone`, `mirroredZone`, or `raw`)", st)

  var stmts = newStmtList()
  stmts.add quote do:
    var `planSym` = initVehicleShell(`nameExpr`, `envelope`)
  stmts.add bodyStmts
  stmts.add quote do:
    validateVehicleShell(`planSym`)
    `planSym`
  result = newTree(nnkBlockStmt, newEmptyNode(), stmts)
