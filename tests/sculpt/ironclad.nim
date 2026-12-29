## Verification suite for IRONCLAD (Transformer #2: Heavy Armored Tracked Crawler / Crane Walker).
## Verifies nim-physics bake (0 unintended impacts, < 0.5 mm mirror symmetry),
## heavy-weight grounding (0.0 mm floating across all 120 frames, < 0.5 mm pinned boot drift,
## visible > 40 mm gravity-sag at foot_plant & clean settle), topology-aware vehicleShell clearance,
## and automatic 240 Hz SoundStage + VFX compilation from morphPlan.
import std/[json, math, os, tempfiles]
import sculpt/[grounded_rig, morph_plan, scene_stage]
import ../../examples/ironclad/ironclad

static:
  doAssert ironcladRig.parts.len == 9
  doAssert ironcladRig.hinges.len == 8
  doAssert ironcladRig.drives.len == 8
  var boxes: seq[SpatialBox]
  for p in ironcladRig.parts:
    boxes.add makeBox(p.center, p.size, p.name)
  doAssert checkClearance(boxes, minGap = 0.005'f32).len == 0,
    "Rest-pose overlap detected in ironcladRig"

proc exerciseIronclad(baker: string) =
  let folder = createTempDir("sculpt-ironclad-", "")
  defer: removeDir(folder)
  let planPath = folder / "ironclad_plan.json"
  let takePath = folder / "ironclad_take.json"
  ironcladRig.writePlan(planPath)
  doAssert execShellCmd(quoteShell(baker) & " " & quoteShell(planPath) & " " & quoteShell(takePath)) == 0,
    "Failed to bake ironcladRig"
  let take = ironcladRig.readRigid(takePath)

  # 1. Physics audit: 0 unintended self-collisions & < 0.5 mm mirror symmetry across all steps.
  for h in take.rigidHits:
    doAssert false, "Unexpected self-collision in ironcladRig bake: " & h.first & " vs " & h.second

  var maxSymErr = 0'f32
  for k in 0 .. ironcladRig.steps:
    let t = Tick(k * ironcladRig.stepTicks)
    for base in ["leg", "foot", "arm"]:
      let pL = take.rigidPose(port.sided(base), t).translationPart
      let pR = take.rigidPose(starboard.sided(base), t).translationPart
      let err = length(pL - vec3(-pR[0], pR[1], pR[2]))
      if err > maxSymErr: maxSymErr = err
      doAssert err < 0.0005'f32,
        "Mirror symmetry error on " & base & " at step " & $k & ": " & $err & " m"

  # 2. Grounding audit across all 120 frames (24 fps across 5.0 s).
  let gp = ironcladGrounding()
  let shell = ironcladShell()
  let morph = ironcladMorph()
  let footLIdx = ironcladRig.partIndex("foot.L")
  let footRIdx = ironcladRig.partIndex("foot.R")
  let chassisIdx = ironcladRig.partIndex("chassis")
  const footAnchor = vec3(0'f32, -0.17'f32, 0'f32)
  const pinStart = Tick(96000)

  let pinRef = solveGroundedPose(gp, ironcladRig, take, pinStart, ironcladUpperBody)
  let refL = posePoint(pinRef.poses[footLIdx], footAnchor)
  let refR = posePoint(pinRef.poses[footRIdx], footAnchor)

  var maxFloorErr = 0'f32
  var maxPinDrift = 0'f32
  var peakPlantSag = 0'f32
  var peakPlantTick = Tick(0)
  var maxComX = -1e9'f32
  var minComX = 1e9'f32
  var minCheckedPairs = high(int)

  for f in 0 .. 120:
    let t = Tick(f * 2000)
    let s = solveGroundedPose(gp, ironcladRig, take, t, ironcladUpperBody)

    # Zero floating across ALL 120 frames!
    let floorErr = abs(s.lowestSupportY - 0.0'f32)
    if floorErr > maxFloorErr: maxFloorErr = floorErr
    doAssert floorErr < 0.0002'f32,
      "Floating/penetration at frame " & $f & ": lowestSupportY=" & $s.lowestSupportY

    # Zero skating (< 0.5 mm horizontal drift) on BOTH pinned boots during rise & lock-in!
    if int64(t) >= int64(pinStart):
      let curL = posePoint(s.poses[footLIdx], footAnchor)
      let curR = posePoint(s.poses[footRIdx], footAnchor)
      let dL = hypot(curL[0] - refL[0], curL[2] - refL[2])
      let dR = hypot(curR[0] - refR[0], curR[2] - refR[2])
      maxPinDrift = max(maxPinDrift, max(dL, dR))
      doAssert dL < 0.0005'f32 and dR < 0.0005'f32,
        "Pinned boot drift at frame " & $f & ": L=" & $dL & " m, R=" & $dR & " m"
      if s.comWorld[0] > maxComX: maxComX = s.comWorld[0]
      if s.comWorld[0] < minComX: minComX = s.comWorld[0]

    # Track foot_plant gravity-sag peak (around t = 2.02..2.50 s).
    if int64(t) >= 96960 and int64(t) <= 120000 and s.chassisSagM > peakPlantSag:
      peakPlantSag = s.chassisSagM
      peakPlantTick = t

    # Audit topology-aware vehicleShell clearance at key transformation beats.
    if f in [0, 30, 51, 72, 96, 108, 120]:
      var art: Sculpture
      let tagged = art.emitVehicleShell(root(), shell, ironcladRig, s.poses, t)
      let rep = auditMorphClearance(tagged, ironcladRig)
      doAssert rep.ok, "Clearance violation at frame " & $f & ": " & $rep.violations
      if rep.checkedPairs < minCheckedPairs: minCheckedPairs = rep.checkedPairs
      for p in art.pieces:
        p.mesh.validate()

  doAssert peakPlantSag > 0.04'f32,
    "Expected chassisSagM > 0.04 m at foot_plant peak, got " & $peakPlantSag

  # Verify actual chassis vertical compression vs unsagged solve & clean settling at end.
  var noSagPlan = gp
  noSagPlan.weightEvents = @[]
  let sagged = solveGroundedPose(gp, ironcladRig, take, peakPlantTick, ironcladUpperBody)
  let unsagged = solveGroundedPose(noSagPlan, ironcladRig, take, peakPlantTick, ironcladUpperBody)
  let chassisDrop = unsagged.poses[chassisIdx].translationPart[1] - sagged.poses[chassisIdx].translationPart[1]
  doAssert chassisDrop > 0.04'f32,
    "Expected visible chassis drop > 0.04 m at foot_plant peak, got " & $chassisDrop

  let endSample = solveGroundedPose(gp, ironcladRig, take, ironcladDuration, ironcladUpperBody)
  doAssert abs(endSample.chassisSagM) < 0.005'f32,
    "Expected chassis sag to settle cleanly by t = 5.0 s, got " & $endSample.chassisSagM
  doAssert (maxComX - minComX) > 0.04'f32,
    "Expected measurable CoM lateral sway during weight transfer, span=" & $(maxComX - minComX)

  # 3. Auto-compiled 240 Hz SoundStage + VFX cues + ground contact events.
  let stage = buildIroncladStage(take)
  let poseAt = proc(i: int, t: Tick): Pose =
    solveGroundedPose(gp, ironcladRig, take, t, ironcladUpperBody).poses[i]
  let listenerAt = proc(t: Tick): Listener = stage.listenerAt(t)

  let morphAudio = compileMorphSound(morph, ironcladRig, poseAt, listenerAt, stepTicks = 200)
  let sheet = morphAudio.cueSheet()
  let controls = sheet["controls"]
  doAssert controls.hasKey("hoist") and controls["hoist"].len >= 1200
  doAssert controls.hasKey("traverse") and controls["traverse"].len >= 1200
  let impacts = sheet["impacts"]
  var detentHits, seatHits = 0
  for h in impacts:
    let id = h["id"].getStr()
    if id == "detent": inc detentHits
    elif id in ["pin_seat", "catch"]: inc seatHits
  doAssert detentHits >= 2, "Expected detent impacts from morphPlan, got " & $detentHits
  doAssert seatHits >= 5, "Expected seat/catch impacts from morphPlan, got " & $seatHits

  let vfxCues = compileMorphVfx(morph, ironcladRig, poseAt, stepTicks = 200)
  doAssert vfxCues.len == 5, "Expected 5 morph VFX cues, got " & $vfxCues.len

  let groundContacts = groundedContactEvents(gp, ironcladRig, take)
  doAssert groundContacts.len == 3
  let stageAudio = stage.compileSoundStage(ironcladDuration)
  doAssert stageAudio.cueSheet()["impacts"].len >= 2,
    "Expected ground VFX burst impacts in stage SoundStage"

  echo "PASS ironclad | symErr=", maxSymErr, " m | maxFloorErr=", maxFloorErr,
       " m | maxPinDrift=", maxPinDrift, " m | peakPlantSag=", peakPlantSag,
       " m (chassisDrop=", chassisDrop, " m, settled=", endSample.chassisSagM,
       " m) | comSwaySpan=", (maxComX - minComX),
       " m | clearanceCheckedPairs>=", minCheckedPairs,
       " | morphImpacts=", impacts.len, " | vfxCues=", vfxCues.len,
       " | groundContacts=", groundContacts.len

let binary = getEnv("SCULPT_BAKER", "build/rigid/bake")
doAssert fileExists(binary), "Expected nim-physics baker at " & binary
exerciseIronclad(absolutePath(binary))
