## Tests for Heavy-Weight Grounding Engine (`sculpt/grounded_rig`) and `cladPoseTable`.
import std/[math, os, strutils, tempfiles]
import sculpt/[spatial_grammar, grounded_rig]

# 6-part legged/tracked transforming rig:
# core (chassis) + torso (upper hull) + mirrored leg (tracked pods) + mirrored foot (soles)
const walkerRig = rigidAssembly(Tick(144000)):
  base "core", size = vec3(0.56, 0.34, 0.78), center = vec3(0, 0.60, 0), mass = 0.0
  hinged "core", "torso", facePosY, faceNegZ,
         size = vec3(0.46, 0.28, 0.54), mass = 45.0, gap = 0.015
  mirrored "core", "leg", facePosX, facePosY,
           size = vec3(0.18, 0.44, 0.22), mass = 18.0, gap = 0.025
  mirrored "leg", "foot", faceNegY, facePosZ,
           size = vec3(0.22, 0.10, 0.34), mass = 9.0, gap = 0.020

  # Phase 1 -> 2: deploy legs outward into a wide stance, level ankles, pitch torso forward
  driveMirrored "leg", Tick(38400), Tick(76800), target = 24.0, torque = 420.0
  driveMirrored "foot", Tick(38400), Tick(76800), target = -18.0, torque = 220.0
  drive "torso", Tick(38400), Tick(76800), target = 10.0, torque = 360.0

  # Phase 3: continue articulating legs & ankles while foot.R is pinned on the ground
  drive "leg.R", Tick(86400), Tick(124800), target = 14.0, torque = 420.0
  drive "foot.R", Tick(86400), Tick(124800), target = -10.0, torque = 220.0
  drive "leg.L", Tick(86400), Tick(124800), target = 32.0, torque = 420.0
  drive "foot.L", Tick(86400), Tick(124800), target = -24.0, torque = 220.0
  drive "torso", Tick(86400), Tick(124800), target = 4.0, torque = 360.0

static:
  doAssert walkerRig.parts.len == 6
  doAssert walkerRig.hinges.len == 5
  var boxes: seq[SpatialBox]
  for p in walkerRig.parts:
    boxes.add makeBox(p.center, p.size, p.name)
  doAssert checkClearance(boxes, minGap = 0.005'f32).len == 0

  # Pure compile-time sanity check on weightSagAt impulse response.
  const testEv = [WeightEvent(
    name: "slam", tick: Tick(48000), sagMeters: 0.06'f32, pitchNodDeg: 4.0'f32,
    freqHz: 2.5'f32, damping: 0.55'f32, impulse: 1.0'f32, supportPart: "foot.R")]
  let before = weightSagAt(testEv, Tick(48000))
  let atPeak = weightSagAt(testEv, Tick(48000 + 4800)) # dt = 0.10 s = 0.25 / 2.5 Hz
  let settled = weightSagAt(testEv, Tick(48000 + 60000)) # dt = 1.25 s
  doAssert before.sagM == 0'f32 and before.pitchRad == 0'f32
  doAssert atPeak.sagM > 0.055'f32 and atPeak.pitchRad > 0.05'f32
  doAssert abs(settled.sagM) < 0.002'f32 and abs(settled.pitchRad) < 0.002'f32

proc walkerStyle(): RigCladStyle =
  let armor = enamel(vec3(0.24, 0.28, 0.34), metal = 0.72'f32, roughness = 0.28'f32)
  let frame = enamel(vec3(0.14, 0.16, 0.19), metal = 0.80'f32, roughness = 0.34'f32)
  let accent = enamel(vec3(0.84, 0.56, 0.14), metal = 0.82'f32, roughness = 0.22'f32)
  let steel = enamel(vec3(0.68, 0.71, 0.75), metal = 0.90'f32, roughness = 0.20'f32)
  let chrome = enamel(vec3(0.88, 0.90, 0.94), metal = 0.98'f32, roughness = 0.08'f32)
  result = defaultRigCladStyle(armor, frame, accent, steel, chrome, hullKind = hkLoftedArmor)
  result.addLouvres = true
  result.addHoses = true

proc exerciseGroundedRig(baker: string) =
  let folder = createTempDir("sculpt-grounded-rig-", "")
  defer: removeDir(folder)
  let planPath = folder / "walker_plan.json"
  let takePath = folder / "walker_take.json"
  walkerRig.writePlan(planPath)
  doAssert execShellCmd(quoteShell(baker) & " " & quoteShell(planPath) & " " & quoteShell(takePath)) == 0
  let take = walkerRig.readRigid(takePath)

  for h in take.rigidHits:
    doAssert false, "Unexpected self-collision in walkerRig bake: " & h.first & " vs " & h.second

  # Load transfer shifting chassis CoM smoothly onto planted foot.R (+X) during stance.
  let strideSway = loadTransfer(
    height = 0.85'f32,
    before = vec3(0, 0, 0),
    support = vec3(0.26, 0, 0.06),
    after = vec3(0.08, 0, 0.10),
    lift = Tick(84000),
    land = Tick(120000))

  const pinStartTick = Tick(76800)
  const pinEndTick = Tick(134400)
  const footAnchor = vec3(0'f32, -0.05'f32, 0'f32)

  var rawHookRan = false
  let plan = groundedRig:
    floorY = 0.0'f32
    # Approach glide from z = -1.6 m decelerating to stop at t = 0.8 s (tick 38400).
    approach(t):
      let u = clamp(int64(t).float32 / 38400'f32, 0'f32, 1'f32)
      let rem = 1'f32 - u
      vec3(0'f32, 0'f32, -1.6'f32 * rem * rem)

    # Tracked/tread supports during approach & transition; sole supports once legs deploy.
    tread "leg.R", activeFrom = Tick(0), activeUntil = Tick(76800)
    tread "leg.L", activeFrom = Tick(0), activeUntil = Tick(76800)
    sole "foot.R", activeFrom = Tick(0), activeUntil = Tick(144000)
    sole "foot.L", activeFrom = Tick(0), activeUntil = Tick(144000)

    # Horizontal ground pin on planted foot.R while body sways and legs continue articulating.
    pin "foot.R", localAnchor = footAnchor, pinStart = pinStartTick, pinEnd = pinEndTick, blendTicks = 4800'i64

    # Heavy chassis weight shift over planted foot.R.
    sway strideSway, blendInStart = Tick(76800), blendInEnd = Tick(86400),
         blendOutStart = Tick(134400), blendOutEnd = Tick(144000), gain = 1.0'f32

    # Braking deceleration slam + foot-plant heavy impact.
    weightHit "brake_slam", Tick(38400), sagMeters = 0.045'f32, pitchNodDeg = 3.2'f32,
              freqHz = 2.8'f32, damping = 0.58'f32, impulse = 1.1'f32, supportPart = "foot.R"
    weightHit "foot_plant", Tick(76800), sagMeters = 0.068'f32, pitchNodDeg = 4.0'f32,
              freqHz = 2.5'f32, damping = 0.52'f32, impulse = 1.6'f32, supportPart = "foot.R"

    raw:
      rawHookRan = true
      doAssert gp.supports.len == 4
      doAssert gp.pins.len == 1
      doAssert gp.weightEvents.len == 2

  doAssert rawHookRan, "groundedRig `raw:` block should execute"

  let upperParts = ["core", "torso"]
  let footRIdx = walkerRig.partIndex("foot.R")
  let coreIdx = walkerRig.partIndex("core")

  # Reference world anchor of foot.R at pinStart.
  let pinRefSample = solveGroundedPose(plan, walkerRig, take, pinStartTick, upperParts)
  let refFootAnchor = posePoint(pinRefSample.poses[footRIdx], footAnchor)

  var maxFloorErr = 0'f32
  var maxPinDrift = 0'f32
  var peakSag = 0'f32
  var peakSagTick = Tick(0)
  var maxComX = -1e9'f32
  var minComX = 1e9'f32

  for k in 0 .. 72:
    let t = Tick(k * 2000) # 24 fps across full 3.0 s take
    let s = solveGroundedPose(plan, walkerRig, take, t, upperParts)

    # 1. ZERO floating: lowest active support sits strictly on floorY = 0.0!
    let floorErr = abs(s.lowestSupportY - 0.0'f32)
    if floorErr > maxFloorErr: maxFloorErr = floorErr
    doAssert floorErr < 0.0002'f32,
      "Floating/penetration detected at tick " & $int64(t) & ": lowestSupportY=" & $s.lowestSupportY

    # 2. ZERO skating: pinned foot.R anchor drifts < 0.5 mm horizontally across entire pin window!
    if int64(t) >= int64(pinStartTick) and int64(t) <= int64(pinEndTick):
      let curAnchor = posePoint(s.poses[footRIdx], footAnchor)
      let drift = hypot(curAnchor[0] - refFootAnchor[0], curAnchor[2] - refFootAnchor[2])
      if drift > maxPinDrift: maxPinDrift = drift
      doAssert drift < 0.0005'f32,
        "Pinned foot.R skated at tick " & $int64(t) & ": drift=" & $drift & " m"

    # 3. Track peak chassis gravity-sag around foot_plant impact.
    if int64(t) >= int64(pinStartTick) and s.chassisSagM > peakSag:
      peakSag = s.chassisSagM
      peakSagTick = t

    # 4. Track horizontal CoM shift during sway window.
    if int64(t) >= int64(pinStartTick) and int64(t) <= int64(pinEndTick):
      if s.comWorld[0] > maxComX: maxComX = s.comWorld[0]
      if s.comWorld[0] < minComX: minComX = s.comWorld[0]

  doAssert peakSag > 0.03'f32, "Expected visible chassis sag > 0.03 m, got " & $peakSag

  # Verify sag visibly compresses upper chassis (`core`) downward relative to unsagged solve
  # while keeping planted foot.R flush on floorY, and settles back near 0 by end of take.
  var noSagPlan = plan
  noSagPlan.weightEvents = @[]
  let saggedPeak = solveGroundedPose(plan, walkerRig, take, peakSagTick, upperParts)
  let unsaggedPeak = solveGroundedPose(noSagPlan, walkerRig, take, peakSagTick, upperParts)
  let coreDrop = unsaggedPeak.poses[coreIdx].translationPart[1] - saggedPeak.poses[coreIdx].translationPart[1]
  doAssert coreDrop > 0.03'f32, "Expected core Y to compress downward under weightHit, drop=" & $coreDrop
  doAssert abs(saggedPeak.lowestSupportY - 0.0'f32) < 0.0002'f32

  # Also verify automatic non-planted sag mode (empty `upperBodyParts`) keeps planted supports flush on floorY.
  let autoSagPeak = solveGroundedPose(plan, walkerRig, take, peakSagTick)
  let autoCoreDrop = unsaggedPeak.poses[coreIdx].translationPart[1] - autoSagPeak.poses[coreIdx].translationPart[1]
  doAssert autoCoreDrop > 0.03'f32 and abs(autoSagPeak.lowestSupportY - 0.0'f32) < 0.0002'f32

  let settledSample = solveGroundedPose(plan, walkerRig, take, Tick(144000), upperParts)
  doAssert abs(settledSample.chassisSagM) < 0.005'f32,
    "Expected chassis sag to settle near 0 by end of take, got " & $settledSample.chassisSagM

  # Verify live comWorld shifts measurably with LoadTransfer sway (compare with sway disabled).
  var noSwayPlan = plan
  noSwayPlan.sways = @[]
  let swayPeakTick = Tick(104000)
  let withSway = solveGroundedPose(plan, walkerRig, take, swayPeakTick, upperParts)
  let withoutSway = solveGroundedPose(noSwayPlan, walkerRig, take, swayPeakTick, upperParts)
  let comSwayShift = abs(withSway.comWorld[0] - withoutSway.comWorld[0])
  doAssert comSwayShift > 0.08'f32, "Expected live comWorld X to shift with LoadTransfer sway, shift=" & $comSwayShift
  doAssert (maxComX - minComX) > 0.08'f32, "Expected measurable CoM lateral travel during sway"

  # Verify groundedContactEvents extracts world-space contact coords & impulses on floorY.
  let events = groundedContactEvents(plan, walkerRig, take)
  doAssert events.len == 2
  doAssert events[0].name == "brake_slam" and int64(events[0].tick) == 38400
  doAssert abs(events[0].worldPos[1] - 0.0'f32) < 1e-5'f32 and abs(events[0].impulse - 1.1'f32) < 1e-5'f32
  doAssert events[1].name == "foot_plant" and int64(events[1].tick) == 76800
  doAssert abs(events[1].worldPos[1] - 0.0'f32) < 1e-5'f32 and abs(events[1].impulse - 1.6'f32) < 1e-5'f32

  # Verify wheel support mode works cleanly on a lifted floor as well.
  let wheelPlan = groundedRig:
    floorY = 0.25'f32
    wheel "foot.R", radius = 0.18'f32, width = 0.22'f32
    wheel "foot.L", radius = 0.18'f32, width = 0.22'f32
  let wheelSample = solveGroundedPose(wheelPlan, walkerRig, take, Tick(48000))
  doAssert abs(wheelSample.lowestSupportY - 0.25'f32) < 0.0002'f32

  # 5. Dress grounded `sample.poses` directly through `cladPoseTable` (both overloads)!
  var dressed: Sculpture
  dressed.cladPoseTable(root(), walkerRig, withSway.poses, walkerStyle())
  doAssert dressed.pieces.len >= 50,
    "Expected >= 50 clad pieces from cladPoseTable, got " & $dressed.pieces.len
  for p in dressed.pieces:
    p.mesh.validate()

  # Also test `cladPoseTable` with `RigDressOverrides` (style override + hook + skip).
  var ov = initRigDressOverrides()
  var goldStyle = walkerStyle()
  goldStyle.armorFinish = enamel(vec3(0.90, 0.70, 0.16), metal = 0.9'f32, roughness = 0.18'f32)
  ov.partStyles["torso"] = goldStyle
  ov.skipParts.incl("foot.L")
  var customClad: Sculpture
  customClad.cladPoseTable(root(), walkerRig, withSway.poses, walkerStyle(), ov)
  var sawTorsoGold, sawFootL = false
  for p in customClad.pieces:
    p.mesh.validate()
    let id = string(p.id)
    if id.endsWith("/torso/torso_shell") and abs(p.finish.base[0] - 0.90'f32) < 1e-4'f32:
      sawTorsoGold = true
    if "/foot.L/" in id:
      sawFootL = true
  doAssert sawTorsoGold and not sawFootL

  echo "PASS grounded_rig | maxFloorErr=", maxFloorErr,
       " m | maxPinDrift=", maxPinDrift,
       " m | peakSag=", peakSag,
       " m (coreDrop=", coreDrop, " m, settled=", settledSample.chassisSagM,
       " m) | comSwayShift=", comSwayShift,
       " m | cladPoseTable pieces=", dressed.pieces.len,
       " (override pieces=", customClad.pieces.len, ")"

let binary = getEnv("SCULPT_BAKER", "build/rigid/bake")
doAssert fileExists(binary), "Expected nim-physics baker at " & binary
exerciseGroundedRig(absolutePath(binary))
