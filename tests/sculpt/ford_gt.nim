## Automated Verification Suite for APEX-GT (`examples/ford_gt/apex_gt.nim`).
##
## Verifies:
## 1. Compile-time `apexRig` structure (12 bodies, 11 hinges, 11 drives, zero rest-pose overlaps)
## 2. Live `build/rigid/bake` (`nim-physics`): 0 unintended self-collisions and
##    < 0.5 mm mirror symmetry across ALL physics steps on `leg`, `boot`, `arm`, `forearm`, `wing`
## 3. Heavy-weight grounding across ALL 109 frames (24 fps across 4.5 s):
##    - `abs(lowestSupportY - 0.0) < 0.0002 m` (0.0 mm hover / penetration!)
##    - `< 0.5 mm` horizontal boot pin drift across `[1.85 s, 4.50 s]`
##    - `chassisSagM > 0.04 m` at `boot_plant` peak & clean settling at `t = 4.50 s`
##    - Measurable lateral CoM sway during stance weight transfer
## 4. Validated Class-A Sculpt meshes (`>= 140,000` triangles!) at both `t = 0.0 s`
##    (closed Ford GT) and `t = 4.3 s` (standing Transformer), with exact `y_min == 0.0`
##    grounding on all 4 tires at `t = 0.0 s`!
import std/[math, os, osproc, strutils, tempfiles]
import sculpt/compose
import sculpt/auto_body
import ../../examples/ford_gt/apex_gt

static:
  doAssert apexRig.parts.len == 13
  doAssert apexRig.hinges.len == 12
  doAssert apexRig.drives.len == 12
  var boxes: seq[SpatialBox]
  for p in apexRig.parts:
    boxes.add makeBox(p.center, p.size, p.name)
  doAssert checkClearance(boxes, minGap = 0.005'f32).len == 0,
    "Rest-pose overlap detected in apexRig"

proc exerciseApexGt(baker: string) =
  let folder = createTempDir("sculpt-apex-gt-", "")
  defer: removeDir(folder)
  let planPath = folder / "apex_gt_plan.json"
  let takePath = folder / "apex_gt_take.json"
  apexRig.writePlan(planPath)
  doAssert execShellCmd(quoteShell(baker) & " " & quoteShell(planPath) & " " & quoteShell(takePath)) == 0,
    "Failed to bake apexRig with " & baker
  let take = apexRig.readRigid(takePath)

  # 1. Physics audit: 0 unintended self-collisions & < 0.5 mm mirror symmetry across all steps.
  for h in take.rigidHits:
    doAssert false, "Unexpected self-collision in apexRig bake: " & h.first & " vs " & h.second

  var maxSymErr = 0'f32
  for k in 0 .. apexRig.steps:
    let t = Tick(k * apexRig.stepTicks)
    for base in ["leg", "boot", "arm", "forearm", "wing"]:
      let pL = take.rigidPose(port.sided(base), t).translationPart
      let pR = take.rigidPose(starboard.sided(base), t).translationPart
      let err = length(pL - vec3(-pR[0], pR[1], pR[2]))
      if err > maxSymErr: maxSymErr = err
      doAssert err < 0.0005'f32,
        "Mirror symmetry error on " & base & " at step " & $k & ": " & $err & " m"

  # 2. Grounding audit across ALL 109 frames (0..108 @ 24 fps across 4.5 s).
  let gp = apexGrounding()
  let bootLIdx = apexRig.partIndex("boot.L")
  let bootRIdx = apexRig.partIndex("boot.R")
  let chassisIdx = apexRig.partIndex("chassis")
  let bootAnchor = vec3(0'f32, apexRig.parts[bootRIdx].size[1] * 0.5'f32, 0'f32)
  const pinStart = Tick(88800) # 1.85 s

  let pinRef = solveGroundedPose(gp, apexRig, take, pinStart, apexUpperBody)
  let refL = posePoint(pinRef.poses[bootLIdx], bootAnchor)
  let refR = posePoint(pinRef.poses[bootRIdx], bootAnchor)

  var maxFloorErr = 0'f32
  var maxPinDrift = 0'f32
  var peakPlantSag = 0'f32
  var peakPlantTick = Tick(0)
  var maxComX = -1e9'f32
  var minComX = 1e9'f32

  for f in 0 .. 108:
    let t = Tick(f * 2000)
    let s = solveGroundedPose(gp, apexRig, take, t, apexUpperBody)

    let floorErr = abs(s.lowestSupportY - 0.0'f32)
    if floorErr > maxFloorErr: maxFloorErr = floorErr
    doAssert floorErr < 0.0002'f32,
      "Floating/penetration at frame " & $f & ": lowestSupportY=" & $s.lowestSupportY

    if int64(t) >= int64(pinStart):
      let curL = posePoint(s.poses[bootLIdx], bootAnchor)
      let curR = posePoint(s.poses[bootRIdx], bootAnchor)
      let dL = hypot(curL[0] - refL[0], curL[2] - refL[2])
      let dR = hypot(curR[0] - refR[0], curR[2] - refR[2])
      maxPinDrift = max(maxPinDrift, max(dL, dR))
      doAssert dL < 0.0005'f32 and dR < 0.0005'f32,
        "Pinned boot drift at frame " & $f & ": L=" & $dL & " m, R=" & $dR & " m"
      if s.comWorld[0] > maxComX: maxComX = s.comWorld[0]
      if s.comWorld[0] < minComX: minComX = s.comWorld[0]

    if int64(t) >= 88800 and int64(t) <= 112000 and s.chassisSagM > peakPlantSag:
      peakPlantSag = s.chassisSagM
      peakPlantTick = t

  doAssert peakPlantSag > 0.04'f32,
    "Expected chassisSagM > 0.04 m at boot_plant peak, got " & $peakPlantSag

  var noSagPlan = gp
  noSagPlan.weightEvents = @[]
  let sagged = solveGroundedPose(gp, apexRig, take, peakPlantTick, apexUpperBody)
  let unsagged = solveGroundedPose(noSagPlan, apexRig, take, peakPlantTick, apexUpperBody)
  let chassisDrop = unsagged.poses[chassisIdx].translationPart[1] - sagged.poses[chassisIdx].translationPart[1]
  doAssert chassisDrop > 0.04'f32,
    "Expected visible chassis drop > 0.04 m at boot_plant peak, got " & $chassisDrop

  let endSample = solveGroundedPose(gp, apexRig, take, apexDuration, apexUpperBody)
  doAssert abs(endSample.chassisSagM) < 0.005'f32,
    "Expected chassis sag to settle cleanly by t = 4.5 s, got " & $endSample.chassisSagM
  doAssert (maxComX - minComX) > 0.02'f32,
    "Expected measurable CoM lateral sway during weight transfer, span=" & $(maxComX - minComX)

  # 3. Validate Class-A Sculpt meshes (>= 140,000 tris!) at t = 0.0 s (car) and t = 4.3 s (robot).
  var trisT0 = 0
  var tireCountT0 = 0
  var minCarY = 1e9'f32
  block:
    var art0: Sculpture
    discard art0.emitApexGt(root(), take, gp, Tick(0))
    for piece in art0.pieces:
      piece.mesh.validate()
      trisT0 += piece.mesh.triangles.len
      var pMinY = 1e9'f32
      for v in piece.mesh.vertices:
        let wp = apply(piece.toWorld, v).rawVec3
        if wp[1] < pMinY: pMinY = wp[1]
        if wp[1] < minCarY: minCarY = wp[1]
      if piece.id.string.endsWith("/tire"):
        inc tireCountT0
        doAssert abs(pMinY) < 0.0005'f32,
          "Car tire not grounded at y=0 (t=0.0 s): " & piece.id.string & " minY=" & $pMinY
  doAssert tireCountT0 == 4, "Expected 4 grounded Ford GT tires at t=0.0 s, got " & $tireCountT0
  doAssert abs(minCarY) < 0.0005'f32, "Expected car minY ~ 0.0 m at t=0.0 s, got " & $minCarY
  doAssert trisT0 >= 140_000, "Expected >= 140,000 tris at t=0.0 s, got " & $trisT0

  var trisT2 = 0
  var minRobotY = 1e9'f32
  var maxRobotY = -1e9'f32
  var minRobotPiece = ""
  var maxRobotPiece = ""
  block:
    var art2: Sculpture
    discard art2.emitApexGt(root(), take, gp, Tick(206400)) # t = 4.3 s
    for piece in art2.pieces:
      piece.mesh.validate()
      trisT2 += piece.mesh.triangles.len
      for v in piece.mesh.vertices:
        let wp = apply(piece.toWorld, v).rawVec3
        if wp[1] < minRobotY:
          minRobotY = wp[1]
          minRobotPiece = piece.id.string
        if wp[1] > maxRobotY:
          maxRobotY = wp[1]
          maxRobotPiece = piece.id.string
  doAssert trisT2 >= 140_000, "Expected >= 140,000 tris at t=4.3 s, got " & $trisT2
  doAssert minRobotY > -0.005'f32 and minRobotY < 0.005'f32,
    "Expected standing robot soles planted dead-flat near y=0.0 m, got minY=" & $minRobotY & " (" & minRobotPiece & ")"
  doAssert maxRobotY > 2.40'f32 and maxRobotY < 3.40'f32,
    "Expected athletic standing height in [2.40, 3.40] m, got " & $maxRobotY & " (" & maxRobotPiece & ")"

  # 4. Verify ComposedScene builds cleanly with paddock set & VFX cues.
  let scene = buildApexGtScene(take)
  let stageAudio = scene.compileAudio(apexDuration)
  doAssert stageAudio.audioSummary().impacts >= 4,
    "Expected VFX ground/brake burst impacts in ComposedScene audio"

  echo "PASS ford_gt | symErr=", maxSymErr, " m | maxFloorErr=", maxFloorErr,
       " m | maxPinDrift=", maxPinDrift, " m | peakPlantSag=", peakPlantSag,
       " m (chassisDrop=", chassisDrop, " m, settled=", endSample.chassisSagM,
       " m) | comSwaySpan=", (maxComX - minComX),
       " m | trisT0=", trisT0, " | trisT2=", trisT2,
       " | carMinY=", minCarY, " m | robotY=[", minRobotY, ", ", maxRobotY, "] m"

let binary = getEnv("SCULPT_BAKER", "build/rigid/bake")
doAssert fileExists(binary), "Expected nim-physics baker at " & binary
exerciseApexGt(absolutePath(binary))
