## Tests for Vehicle-First Silhouette Partitioner (`sculpt/vehicle_shell`) and
## Unified Beat-Anchored Choreography / Auto-Telemetry / Clearance Compiler (`sculpt/morph_plan`).
import std/[json, math, strutils]
import sculpt/morph_plan

# ---------------------------------------------------------------------------
# 1. Physics Recipe fixture (compile-time validated via `rigidAssembly`)
# ---------------------------------------------------------------------------
const testDuration = Tick(96000) # 2.0 s @ 48 kHz

const vehicleRig = rigidAssembly(testDuration):
  base "chassis", size = vec3(1.40'f32, 0.44'f32, 3.20'f32), center = vec3(0'f32, 0.52'f32, 0'f32), mass = 0'f32
  hinged "chassis", "cab", facePosY, facePosZ, size = vec3(1.30'f32, 0.72'f32, 1.30'f32), mass = 42'f32, gap = 0.01'f32
  mirrored "chassis", "fender", facePosX, facePosY, size = vec3(0.28'f32, 0.42'f32, 1.40'f32), mass = 16'f32, gap = 0.01'f32
  mirrored "fender", "forearm", faceNegZ, facePosY, size = vec3(0.26'f32, 0.36'f32, 1.10'f32), mass = 12'f32, gap = 0.01'f32
  drive "cab", Tick(12000), Tick(48000), target = 35'f32, torque = 420'f32
  driveMirrored "fender", Tick(16000), Tick(56000), target = 45'f32, torque = 320'f32
  driveMirrored "forearm", Tick(36000), Tick(76000), target = -55'f32, torque = 240'f32

# ---------------------------------------------------------------------------
# 2. Vehicle-First Silhouette Partitioner (`vehicleShell` DSL)
# ---------------------------------------------------------------------------
const
  bodyPaint = enamel(vec3(0.74'f32, 0.16'f32, 0.14'f32), metal = 0.25'f32, roughness = 0.24'f32, coat = 0.85'f32)
  stripePaint = enamel(vec3(0.95'f32, 0.82'f32, 0.22'f32), metal = 0.15'f32, roughness = 0.20'f32, coat = 0.75'f32)
  darkSteel = enamel(vec3(0.16'f32, 0.17'f32, 0.19'f32), metal = 0.82'f32, roughness = 0.34'f32)
  rubberTread = enamel(vec3(0.05'f32, 0.05'f32, 0.055'f32), metal = 0.02'f32, roughness = 0.78'f32)

  truckEnvelope = makeBox([0'f32, 0.88'f32, 0'f32], [2.10'f32, 1.40'f32, 3.60'f32], "truck_env")

const truckShell = vehicleShell(ironclad, truckEnvelope):
  # Continuous horizontal rescue stripe running around the closed truck at y in [0.64, 0.76]
  livery(0.64'f32, 0.76'f32, stripePaint, thickness = 0.004'f32,
         faces = {facePosX, faceNegX, facePosZ, faceNegZ})

  # Central cab roof hood (tapered armor profile, overlaps livery band partially)
  zone("cab_hood",
       makeBox([0'f32, 0.96'f32, 0.72'f32], [1.26'f32, 0.62'f32, 1.24'f32]),
       "cab", bodyPaint,
       trimFinish = darkSteel,
       hullKind = hkTaperedCap, taperFace = facePosY,
       taperScaleU = 0.84'f32, taperScaleV = 0.80'f32,
       addLouvres = true, louvreFace = faceNegZ, louvreCount = 4,
       addFasteners = true, fastenerFace = facePosZ)

  # Lower chassis belly skirt (below livery band -> should receive zero livery clips)
  zone("belly_plate",
       makeBox([0'f32, 0.40'f32, 0'f32], [1.22'f32, 0.28'f32, 2.80'f32]),
       "chassis", darkSteel,
       role = crStructural,
       useLivery = true)

  # Mirrored front fenders (.R and .L) with smooth dockDelta rotation + shift during morph
  mirroredZone("front_fender",
               makeBox([0.84'f32, 0.68'f32, 0.86'f32], [0.26'f32, 0.42'f32, 1.18'f32]),
               "fender", bodyPaint,
               trimFinish = darkSteel,
               dockDelta = moveBy(0.12'f32, 0.08'f32, -0.05'f32) * yaw(radians(0.35'f32)),
               moveStart = Tick(24000), moveEnd = Tick(72000),
               addFasteners = true, fastenerFace = facePosX)

  # Mirrored rear armor gauntlets carried by forearm.R / forearm.L (lofted hull)
  mirroredZone("rear_gauntlet",
               makeBox([0.84'f32, 0.68'f32, -0.82'f32], [0.24'f32, 0.36'f32, 1.04'f32]),
               "forearm", bodyPaint,
               hullKind = hkLoftedArmor, taperFace = facePosX,
               taperScaleU = 0.82'f32, taperScaleV = 0.82'f32)

  # Raw escape hatch: add a bonded bumper trim & wheel tread pod directly on `shell`
  raw:
    shell.addZone("front_bumper_trim",
                  makeBox([0'f32, 0.44'f32, 1.62'f32], [1.72'f32, 0.18'f32, 0.16'f32]),
                  "chassis", darkSteel,
                  role = crBonded, useLivery = false)
    shell.addMirroredZone("wheel_tread",
                          makeBox([0.92'f32, 0.30'f32, 0.88'f32], [0.22'f32, 0.56'f32, 0.56'f32]),
                          "fender", rubberTread,
                          role = crTread, useLivery = false)

static:
  doAssert truckShell.name == "ironclad"
  doAssert truckShell.liveries.len == 1
  # cab_hood + belly_plate + 2*front_fender + 2*rear_gauntlet + front_bumper_trim + 2*wheel_tread = 9
  doAssert truckShell.zones.len == 9

# Helper to build rest poses from `Recipe`
proc restPoses(plan: Recipe): seq[Pose] =
  result = newSeq[Pose](plan.parts.len)
  for i, p in plan.parts:
    result[i] = moveBy(p.center[0], p.center[1], p.center[2])

block testVehicleShellFlushAndLivery:
  let poses0 = restPoses(vehicleRig)
  var art: Sculpture
  let pieces0 = art.emitVehicleShell(root(), truckShell, vehicleRig, poses0, Tick(0))
  doAssert pieces0.len == truckShell.zones.len

  # 1. Exact t = 0 flush alignment (< 1e-5 m) for every single zone!
  for i, z in truckShell.zones:
    let tp = pieces0[i]
    doAssert tp.name == z.name
    doAssert tp.carrierPart == z.carrierPart
    doAssert tp.role == z.role
    let centerErr = length(tp.worldCenter - z.vehicleBox.center.fromSg)
    let halfErr = length(tp.worldHalfExtents - z.vehicleBox.size.fromSg * 0.5'f32)
    doAssert centerErr < 1e-5'f32, "Zone " & z.name & " center drift: " & $centerErr
    doAssert halfErr < 1e-5'f32, "Zone " & z.name & " extent drift: " & $halfErr

  # 2. Verify all emitted meshes (hulls, clipped livery strips, louvres, bolts) validate cleanly
  var liveryCount = 0
  var bellyLiveryCount = 0
  var louvreCount = 0
  var boltCount = 0
  for p in art.pieces:
    p.mesh.validate()
    let id = string(p.id)
    if "_livery_" in id: inc liveryCount
    if "/belly_plate/" in id and "_livery_" in id: inc bellyLiveryCount
    if "_louvre_" in id: inc louvreCount
    if "_bolt_" in id: inc boltCount
  doAssert liveryCount >= 16, "Expected clipped livery strips across cab, fenders, and gauntlets"
  doAssert bellyLiveryCount == 0, "Belly plate lies below livery yMin and must receive zero clips"
  doAssert louvreCount == 4, "Expected 4 louvre slats on cab_hood"
  doAssert boltCount >= 8, "Expected perimeter hex fasteners on cab_hood and front_fenders"

  # 3. Verify mirrored X dockDelta easing over [moveStart, moveEnd]
  var zR, zL: ShellZone
  for z in truckShell.zones:
    if z.name == "front_fender.R": zR = z
    elif z.name == "front_fender.L": zL = z
  let idxR = vehicleRig.partIndex("fender.R")
  let idxL = vehicleRig.partIndex("fender.L")
  let cR = vehicleRig.parts[idxR].center.fromSg
  let cL = vehicleRig.parts[idxL].center.fromSg

  # At moveStart: still flush
  let pRStart = poses0[idxR] * carrierLocalPose(zR, cR, Tick(24000))
  doAssert length(posePoint(pRStart, zR.vehicleBox.center.fromSg) - zR.vehicleBox.center.fromSg) < 1e-5'f32

  # At midpoint (Tick 48000, u = 0.5): half translation + half yaw, mirror-symmetric across X
  let pRMid = poses0[idxR] * carrierLocalPose(zR, cR, Tick(48000))
  let pLMid = poses0[idxL] * carrierLocalPose(zL, cL, Tick(48000))
  let posRMid = posePoint(pRMid, zR.vehicleBox.center.fromSg)
  let posLMid = posePoint(pLMid, zL.vehicleBox.center.fromSg)
  doAssert abs(posRMid[0] - (zR.vehicleBox.center[0] + 0.06'f32)) < 1e-4'f32
  doAssert abs(posRMid[0] + posLMid[0]) < 1e-4'f32
  doAssert abs(posRMid[1] - posLMid[1]) < 1e-4'f32
  doAssert abs(posRMid[2] - posLMid[2]) < 1e-4'f32

  # At moveEnd (Tick 72000, u = 1.0): full dockDelta reached
  let pREnd = poses0[idxR] * carrierLocalPose(zR, cR, Tick(72000))
  let posREnd = posePoint(pREnd, zR.vehicleBox.center.fromSg)
  doAssert abs(posREnd[0] - (zR.vehicleBox.center[0] + 0.12'f32)) < 1e-4'f32
  doAssert abs(posREnd[1] - (zR.vehicleBox.center[1] + 0.08'f32)) < 1e-4'f32
  doAssert abs(posREnd[2] - (zR.vehicleBox.center[2] - 0.05'f32)) < 1e-4'f32

  # Check rotation quaternion roundtrip on an arbitrary 3D rotation
  let rotTest = yaw(radians(0.7'f32)) * pitch(radians(-0.45'f32)) * roll(radians(0.25'f32))
  let qTest = matrixToQuat(rotTest)
  doAssert abs(qTest.x * qTest.x + qTest.y * qTest.y + qTest.z * qTest.z + qTest.w * qTest.w - 1'f32) < 1e-5'f32
  # Also verify string-literal name and rotated OBB->AABB projection
  let strShell = vehicleShell("str_vehicle", truckEnvelope):
    zone("rot_panel", makeBox([0'f32, 0.52'f32, 0'f32], [1.0'f32, 0.2'f32, 0.4'f32]),
         "chassis", bodyPaint, useLivery = false)
  doAssert strShell.name == "str_vehicle"
  var rotPoses = poses0
  rotPoses[vehicleRig.partIndex("chassis")] = moveBy(0'f32, 0.52'f32, 0'f32) * yaw(radians(float32(PI / 2.0)))
  var rotArt: Sculpture
  let rotPieces = rotArt.emitVehicleShell(root(), strShell, vehicleRig, rotPoses, Tick(0))
  doAssert abs(rotPieces[0].worldHalfExtents[0] - 0.2'f32) < 1e-4'f32
  doAssert abs(rotPieces[0].worldHalfExtents[2] - 0.5'f32) < 1e-4'f32

echo "PASS vehicleShell flush alignment, livery clipping, louvres, fasteners and dockDelta"

# ---------------------------------------------------------------------------
# 3. Unified Beat-Anchored Choreography (`morphPlan` DSL)
# ---------------------------------------------------------------------------
const
  railRoute = socketRail(
    0.20'f32, 1.40'f32,
    [localPoint(0'f32, 0'f32, 0'f32),
     localPoint(0.24'f32, 0.18'f32, -0.10'f32),
     localPoint(0.45'f32, 0.30'f32, -0.25'f32)],
    track(cue(seconds(0.20'f32), vec3(0'f32, 0'f32, 0'f32)),
          cue(seconds(1.40'f32), vec3(0'f32, 90'f32, 15'f32)))
  ).indexedFeed(0.65'f32, 0.90'f32, 0.45'f32)

  doorPeel = panelPeel(
    seconds(0.30'f32), seconds(0.60'f32), seconds(1.50'f32),
    hinge = vec3(0.40'f32, 0.10'f32, 0.0'f32),
    withdraw = vec3(0.08'f32, 0.02'f32, 0.0'f32),
    dock = vec3(0.14'f32, 0.22'f32, -0.18'f32),
    turn = vec3(0'f32, 75'f32, 0'f32))

  mastSlide = pinnedSlide(
    stroke = 0.28'f32, engagement = 0.018'f32, clearance = 0.008'f32,
    unlock = seconds(0.40'f32), clear = seconds(0.55'f32),
    depart = seconds(0.60'f32), arrive = seconds(1.25'f32),
    insert = seconds(1.30'f32), locked = seconds(1.45'f32))

  shutterBank = foldBank(
    count = 3, size = vec3(0.36'f32, 0.14'f32, 0.025'f32),
    startAngle = 0'f32, endAngle = 78'f32, lag = 0.4'f32, gap = 0.006'f32)

const deployMorph = morphPlan(ironcladDeploy, testDuration):
  rail("shoulder_pod.R", "fender.R", railRoute,
       actuatorTag = "traverse", detentTag = "rail_detent", seatTag = "rail_lock",
       vfxTag = "spark_burst", vfxRadius = 0.22'f32, seatImpulse = 2.4'f32)
  peel("cab_door.R", "cab", doorPeel,
       actuatorTag = "door_servo", seatTag = "door_latch",
       vfxTag = "dust_puff", vfxRadius = 0.16'f32, seatImpulse = 1.6'f32)
  slide("sensor_mast", "cab", mastSlide, axis = vec3(0'f32, 1'f32, 0'f32),
        actuatorTag = "hoist", detentTag = "mast_stop", seatTag = "pin_seat",
        vfxTag = "pin_sparks", vfxRadius = 0.12'f32, seatImpulse = 1.8'f32)
  fold("vent_louvres", "chassis", shutterBank, Tick(48000), Tick(96000),
       actuatorTag = "shutter_drive", seatTag = "shutter_seat",
       vfxTag = "vent_dust", vfxRadius = 0.15'f32, seatImpulse = 1.1'f32)
  raw:
    # Share "traverse" actuatorTag on the mirror side to verify multi-track control aggregation
    mp.addRail("shoulder_pod.L", "fender.L", railRoute,
               actuatorTag = "traverse", detentTag = "rail_detent", seatTag = "rail_lock",
               vfxTag = "spark_burst", vfxRadius = 0.22'f32, seatImpulse = 2.4'f32)

static:
  doAssert deployMorph.name == "ironcladDeploy"
  doAssert int64(deployMorph.duration) == int64(testDuration)
  doAssert deployMorph.tracks.len == 5

block testMorphSamplingSoundAndVfx:
  # 1. sampleMorph: progress 0 -> 1, detent detection, seat detection
  let s0 = deployMorph.sampleMorph(Tick(0))
  let sDetent = deployMorph.sampleMorph(Tick(36000))  # 0.75 s: rail inside detent [0.65, 0.90]
  let sEnd = deployMorph.sampleMorph(testDuration)

  for tp in s0:
    doAssert tp.progress <= 1e-4'f32, "Track " & tp.name & " should start at 0"
    doAssert not tp.seated, "Track " & tp.name & " should not start seated"
  for tp in sEnd:
    doAssert abs(tp.progress - 1'f32) < 1e-4'f32, "Track " & tp.name & " should finish at 1"
    doAssert tp.seated, "Track " & tp.name & " should finish seated"

  let railMid = findTrackPose(sDetent, "shoulder_pod.R")
  doAssert railMid.atDetent, "Indexed SocketRail must report atDetent during [0.65, 0.90]"
  doAssert abs(railMid.progress - 0.45'f32) < 1e-4'f32
  doAssert railMid.speed < 1e-4'f32, "Carriage speed must be ~0 while held at detent"

  # Slide reaches end-stop detent around 1.28 s (Tick 61440) before pin locks at 1.45 s
  let slideStop = findTrackPose(deployMorph.sampleMorph(Tick(61440)), "sensor_mast")
  doAssert slideStop.atDetent and not slideStop.seated
  let slideLocked = findTrackPose(deployMorph.sampleMorph(Tick(72000)), "sensor_mast")
  doAssert slideLocked.seated and not slideLocked.atDetent

  # Fold leaves helper
  let foldMidLeaves = sampleFoldLeaves(deployMorph.tracks[3], Tick(72000))
  doAssert foldMidLeaves.len == 3

  # 2. compileMorphSound @ 240 Hz (stepTicks = 200)
  let basePoses = restPoses(vehicleRig)
  let poseAt = proc(i: int, t: Tick): Pose =
    let u = clamp(float32(int64(t)) / float32(int64(testDuration)), 0'f32, 1'f32)
    basePoses[i] * moveBy(0'f32, 0.35'f32 * u, 0'f32)
  let listenerAt = proc(t: Tick): Listener =
    listener(worldPoint(0'f32, 1.4'f32, 4.5'f32), worldPoint(0'f32, 0.9'f32, 0'f32))

  let stage = compileMorphSound(deployMorph, vehicleRig, poseAt, listenerAt, stepTicks = 200)
  let sheet = stage.cueSheet()
  doAssert sheet["rate"].getInt == 48000
  doAssert sheet["samples"].getInt == int(int64(testDuration))

  let controls = sheet["controls"]
  for tag in ["traverse", "door_servo", "hoist", "shutter_drive"]:
    doAssert controls.hasKey(tag), "Missing actuator control curve: " & tag
    doAssert controls[tag].len >= 480, "Expected 240 Hz sampling (~480 samples over 2 s)"
    var peak = 0'f64
    for row in controls[tag]:
      peak = max(peak, row[1].getFloat)
    doAssert peak > 0.05, "Expected non-zero differentiated velocity on actuator: " & tag

  let impacts = sheet["impacts"]
  var railDetents, railLocks, doorLatches, mastStops, pinSeats, shutterSeats = 0
  for h in impacts:
    let id = h["id"].getStr
    case id
    of "rail_detent": inc railDetents
    of "rail_lock": inc railLocks
    of "door_latch": inc doorLatches
    of "mast_stop": inc mastStops
    of "pin_seat": inc pinSeats
    of "shutter_seat": inc shutterSeats
    else: discard
  doAssert railDetents == 2, "Expected 2 rail_detent impacts (.R and .L), got " & $railDetents
  doAssert railLocks == 2, "Expected 2 rail_lock impacts (.R and .L), got " & $railLocks
  doAssert doorLatches == 1, "Expected 1 door_latch impact, got " & $doorLatches
  doAssert mastStops == 1, "Expected 1 mast_stop impact, got " & $mastStops
  doAssert pinSeats == 1, "Expected 1 pin_seat impact, got " & $pinSeats
  doAssert shutterSeats == 1, "Expected 1 shutter_seat impact (at exact end boundary), got " & $shutterSeats

  # 3. compileMorphVfx: exact world-space seat VFX cues for all 5 tracks
  let vfx = compileMorphVfx(deployMorph, vehicleRig, poseAt, stepTicks = 200)
  doAssert vfx.len == 5, "Expected 5 seat VFX cues (one per track), got " & $vfx.len
  var sparkCount, dustCount, pinSparkCount, ventDustCount = 0
  for cue in vfx:
    doAssert int64(cue.tick) > 0 and int64(cue.tick) < int64(testDuration)
    doAssert cue.radius > 0'f32 and cue.intensity > 0'f32
    doAssert isFinite(cue.worldPos)
    case cue.tag
    of "spark_burst": inc sparkCount
    of "dust_puff": inc dustCount
    of "pin_sparks": inc pinSparkCount
    of "vent_dust": inc ventDustCount
    else: discard
  doAssert sparkCount == 2 and dustCount == 1 and pinSparkCount == 1 and ventDustCount == 1

  # Also verify string-literal name works in morphPlan macro
  let strPlan = morphPlan("string_named_morph", Tick(48000)):
    fold("quick_fold", "chassis", shutterBank, Tick(0), Tick(24000))
  doAssert strPlan.name == "string_named_morph" and strPlan.tracks.len == 1

echo "PASS morphPlan sampling, 240 Hz compileMorphSound and compileMorphVfx"

# ---------------------------------------------------------------------------
# 4. Topology-Aware Clearance Audit (`auditMorphClearance`)
# ---------------------------------------------------------------------------
block testAuditMorphClearance:
  let poses0 = restPoses(vehicleRig)
  var art: Sculpture
  var pieces = art.emitVehicleShell(root(), truckShell, vehicleRig, poses0, Tick(0))

  # Baseline closed truck must pass clearance audit cleanly!
  let cleanReport = auditMorphClearance(pieces, vehicleRig)
  doAssert cleanReport.ok, "Expected clean baseline vehicle clearance, violations: " & $cleanReport.violations
  doAssert cleanReport.checkedPairs > 0

  # 1. Inject an intentional overlap between a directly HINGED parent-child pair (chassis <-> cab):
  #    Must be IGNORED by topology-aware audit!
  var hingedPieces = pieces
  hingedPieces.add TaggedPiece(
    name: "hinge_collar_overlap",
    carrierPart: "cab",
    role: crStructural,
    worldCenter: vec3(0'f32, 0.40'f32, 0'f32), # right inside belly_plate (carrier: chassis)
    worldHalfExtents: vec3(0.20'f32, 0.12'f32, 0.20'f32))
  let hingedReport = auditMorphClearance(hingedPieces, vehicleRig)
  doAssert hingedReport.ok, "Directly hinged chassis<->cab overlap must be ignored"

  # 2. Inject an intentional overlap on a `crBonded` trim piece overlapping a non-adjacent carrier:
  #    Must be IGNORED because role != crStructural!
  var bondedPieces = pieces
  bondedPieces.add TaggedPiece(
    name: "bonded_decal_overlap",
    carrierPart: "forearm.R",
    role: crBonded,
    worldCenter: vec3(0'f32, 0.96'f32, 0.72'f32), # right inside cab_hood (carrier: cab)
    worldHalfExtents: vec3(0.30'f32, 0.20'f32, 0.30'f32))
  let bondedReport = auditMorphClearance(bondedPieces, vehicleRig)
  doAssert bondedReport.ok, "crBonded overlap must be ignored"

  # 3. Inject an intentional collision between two NON-ADJACENT `crStructural` carriers
  #    (cab vs forearm.R — NOT directly hinged!): MUST be caught with accurate penetration!
  var collidingPieces = pieces
  collidingPieces.add TaggedPiece(
    name: "rogue_gauntlet_blade",
    carrierPart: "forearm.R",
    role: crStructural,
    worldCenter: vec3(0.55'f32, 0.96'f32, 0.72'f32), # overlaps cab_hood [x: -0.63..+0.63]
    worldHalfExtents: vec3(0.18'f32, 0.12'f32, 0.18'f32))
  let badReport = auditMorphClearance(collidingPieces, vehicleRig)
  doAssert not badReport.ok, "Collision between non-adjacent structural carriers (cab vs forearm.R) must be caught"
  doAssert badReport.violations.len == 1, "Expected exactly 1 violation, got " & $badReport.violations.len
  let v = badReport.violations[0]
  doAssert (v.partA == "cab_hood" and v.partB == "rogue_gauntlet_blade") or
           (v.partB == "cab_hood" and v.partA == "rogue_gauntlet_blade")
  # Overlap along X: (0.63 + 0.18) - 0.55 = 0.26 m; Y: (0.31 + 0.12) - 0 = 0.43 m; Z: (0.62 + 0.18) - 0 = 0.80 m
  # Minimum axis penetration = 0.26 m
  doAssert abs(v.penetrationM - 0.26'f32) < 1e-4'f32, "Expected 0.26 m penetration, got " & $v.penetrationM

echo "PASS auditMorphClearance topology filtering and collision detection"
