## Tests for spatial grammar, zero-coordinate rigidAssembly, and live nim-physics cladding.
import std/[math, os, strutils, tempfiles]
import sculpt/spatial_grammar
from ../../physics/protocol import validateRecipe
from ../../examples/sculpt/spatial_rig_demo import podAssembly, addPedestalConsole, addMastSensorPod, rigStyle, sensorSlide

static:
  doAssert podAssembly.parts.len == 6
  doAssert podAssembly.hinges.len == 5
  doAssert podAssembly.drives.len == 10
  # Verify compile-time mirror symmetry derived without manual coordinates.
  let wingR = podAssembly.parts[podAssembly.partIndex("wing.R")]
  let wingL = podAssembly.parts[podAssembly.partIndex("wing.L")]
  doAssert abs(wingR.center[0] + wingL.center[0]) < 1e-6'f32
  doAssert abs(wingR.center[1] - wingL.center[1]) < 1e-6'f32
  doAssert abs(wingR.center[2] - wingL.center[2]) < 1e-6'f32
  let flapR = podAssembly.parts[podAssembly.partIndex("flap.R")]
  let flapL = podAssembly.parts[podAssembly.partIndex("flap.L")]
  doAssert abs(flapR.center[0] + flapL.center[0]) < 1e-6'f32
  # Verify zero rest-pose overlaps across all 6 physics bodies.
  var boxes: seq[SpatialBox]
  for p in podAssembly.parts:
    boxes.add makeBox(p.center, p.size, p.name)
  doAssert checkClearance(boxes, minGap = 0.005'f32).len == 0

# Test spatialAssembly macro builds valid multi-part geometry cleanly (including `raw:` escape hatch).
block testSpatialAssembly:
  var art: Sculpture
  art.addPedestalConsole(root())
  doAssert art.pieces.len >= 12, "Expected pedestal shell, frame rails, core, grid, plinth and bolts"
  for p in art.pieces:
    p.mesh.validate()

  # Verify `raw:` escape hatch exposes `art`, `site`, `box`, `bevel` cleanly both when the
  # caller's variable is named `art` and when it has a different name, and inside nested scopes.
  let testMat = enamel(vec3(0.42, 0.45, 0.50), metal = 0.7'f32, roughness = 0.28'f32)
  let accentMat = enamel(vec3(0.85, 0.62, 0.16), metal = 0.85'f32, roughness = 0.22'f32)
  let rootBox = originBox(vec3(0.5, 0.4, 0.3), "console")

  var customArt: Sculpture
  var seenBevel = 0.0'f32
  var seenNestedY = 0.0'f32
  spatialAssembly customArt, root().child("raw_demo", moveBy(1, 0, 0)), rootBox:
    bevel = 0.009'f32
    emit testMat
    raw:
      seenBevel = bevel
      art.put(site, "raw_orb", ball(0.04'f32, 14, 10), accentMat,
              moveBy(box.center[0], box.center[1] + box.size[1] * 0.5'f32 + 0.04'f32, box.center[2]))
    attach facePosY, [0.22'f32, 0.14'f32, 0.20'f32], tag = "turret":
      emit testMat
      raw:
        seenNestedY = box.center[1]
        art.put(site, "turret_antenna", cylinderMesh(0.008'f32, 0.12'f32, sides = 10), accentMat,
                moveBy(box.center[0], box.center[1] + 0.10'f32, box.center[2]))
    on facePosZ:
      raw:
        art.put(site, "face_badge", ball(0.015'f32, 10, 8), accentMat,
                moveBy(box.center[0], box.center[1], box.center[2] + box.size[2] * 0.5'f32 + 0.015'f32))

  doAssert abs(seenBevel - 0.009'f32) < 1e-6'f32
  doAssert seenNestedY > 0.2'f32
  var foundRawOrb, foundAntenna, foundBadge = false
  for p in customArt.pieces:
    p.mesh.validate()
    let id = string(p.id)
    if id.endsWith("/raw_orb"): foundRawOrb = true
    if id.endsWith("/turret_antenna"): foundAntenna = true
    if id.endsWith("/face_badge"): foundBadge = true
  doAssert foundRawOrb and foundAntenna and foundBadge

  # Also verify `raw:` when the caller's Sculpture is literally named `art` (no template self-recursion).
  let prevLen = art.pieces.len
  spatialAssembly art, root().child("same_name", moveBy(-1, 0, 0)), rootBox:
    raw:
      art.put(site, "direct_node", ball(0.03'f32, 12, 8), accentMat)
  doAssert art.pieces.len == prevLen + 1
  art.pieces[^1].mesh.validate()

# Test compile-time `rigidAssembly` with `hz`, `minSpeed`, `ball`, and `raw:` escape hatch.
const hybridBallRig = rigidAssembly(Tick(48000)):
  hz = 480
  minSpeed = 0.05'f32
  base "chassis", size = vec3(0.40, 0.18, 0.36), center = vec3(0, 0.09, 0), mass = 0.0
  ball "orb", center = vec3(0, 0.42, 0), radius = 0.09'f32, mass = 1.5'f32
  raw:
    rb.attachHinged("chassis", "latch", facePosX, facePosY, size = vec3(0.16, 0.05, 0.14), mass = 2.0'f32)
    rb.drive("latch", Tick(0), Tick(24000), target = 40.0'f32, torque = 90.0'f32)

static:
  doAssert hybridBallRig.stepTicks == 100
  doAssert hybridBallRig.steps == 480
  doAssert abs(hybridBallRig.minSpeed - 0.05'f32) < 1e-6'f32
  doAssert hybridBallRig.parts.len == 3
  let orbPart = hybridBallRig.parts[hybridBallRig.partIndex("orb")]
  doAssert orbPart.kind == sphere
  doAssert abs(orbPart.size[0] - 0.18'f32) < 1e-6'f32
  doAssert hybridBallRig.hinges.len == 1
  doAssert hybridBallRig.drives.len == 1
  # Header options must appear before rig parts
  doAssert not compiles(block:
    const badRig = rigidAssembly(Tick(48000)):
      base "a", size = vec3(0.2, 0.2, 0.2)
      hz = 240
    discard badRig
  )

# Test rigEnvelopes & rigHoses derivation on podAssembly.
block testRigEnvelopes:
  let (envs, struts) = rigEnvelopes(podAssembly)
  doAssert envs.len == podAssembly.parts.len
  doAssert struts.len == podAssembly.hinges.len
  for st in struts:
    doAssert st.restLength > 0.05'f32
    doAssert st.rodRadius > 0.003'f32
  let hoses = rigHoses(podAssembly)
  doAssert hoses.len == podAssembly.hinges.len
  for hl in hoses:
    doAssert hl.stockLength > 0.1'f32
    doAssert hl.hoseRadius > 0.002'f32
  # Verify tapered & lofted non-box hulls produce valid meshes cleanly.
  let sampleBox = originBox(vec3(0.4, 0.3, 0.3), "hull")
  taperedHullMesh(sampleBox, facePosY, 0.72, 0.75).validate()
  loftedHullMesh(sampleBox, facePosZ, armorStations(), sides = 16).validate()
  # Verify pinnedSlide travel & pin withdrawal timing on the mast sensor pod.
  let sRest = slideAt(sensorSlide, seconds(0.0'f32))
  let sMid = slideAt(sensorSlide, seconds(1.15'f32))
  let sTop = slideAt(sensorSlide, seconds(2.0'f32))
  doAssert sRest.travel == 0'f32 and sRest.withdrawal == 0'f32
  doAssert sMid.travel > 0.05'f32 and sMid.withdrawal > 0.02'f32
  doAssert abs(sTop.travel - 0.16'f32) < 1e-4'f32 and sTop.withdrawal == 0'f32

# Live nim-physics integration test when build/rigid/bake is available.
proc exercisePhysicsBaker(baker: string) =
  let folder = createTempDir("sculpt-spatial-rig-", "")
  defer: removeDir(folder)
  let planPath = folder / "plan.json"
  let takePath = folder / "take.json"
  podAssembly.writePlan(planPath)
  doAssert execShellCmd(quoteShell(baker) & " " & quoteShell(planPath) & " " & quoteShell(takePath)) == 0
  let take1 = podAssembly.readRigid(takePath)
  let raw1 = readFile(takePath)
  doAssert execShellCmd(quoteShell(baker) & " " & quoteShell(planPath) & " " & quoteShell(takePath)) == 0
  doAssert readFile(takePath) == raw1, "nim-physics baker must be byte-identical across repeats"

  # Zero unintended impacts during smooth deployment & return.
  for h in take1.rigidHits:
    doAssert false, "Unexpected collision during deployment: " & h.first & " vs " & h.second

  # Left/right mirror symmetry at every simulation step.
  for k in 0 .. podAssembly.steps:
    let t = Tick(k * podAssembly.stepTicks)
    for base in ["wing", "flap"]:
      let pL = take1.rigidPose(port.sided(base), t).translationPart
      let pR = take1.rigidPose(starboard.sided(base), t).translationPart
      doAssert length(pL - vec3(-pR[0], pR[1], pR[2])) < 0.0005'f32,
        "Broken mirror symmetry on " & base & " at step " & $k

  # Confirm real deployment motion at midpoint (t = 2.0 s) and return to rest (t = 4.0 s).
  let wingRest = take1.rigidPose("wing.R", Tick(0)).translationPart
  let wingOpen = take1.rigidPose("wing.R", Tick(96000)).translationPart
  let wingBack = take1.rigidPose("wing.R", Tick(192000)).translationPart
  doAssert length(wingOpen - wingRest) > 0.12'f32, "Expected wing.R to deploy outward"
  doAssert length(wingBack - wingRest) < 0.004'f32, "Expected wing.R to return within 4 mm"

  # Confirm live telescoping strut spans change cleanly between rest and deployed states.
  let (_, struts) = rigEnvelopes(podAssembly)
  let wingStrut = struts[1]
  let idxA = podAssembly.partIndex(wingStrut.support)
  let idxB = podAssembly.partIndex(wingStrut.load)
  let spanRest = length(posePoint(take1.rigidPose(idxB, Tick(0)), wingStrut.loadLug.fromSg) -
                        posePoint(take1.rigidPose(idxA, Tick(0)), wingStrut.supportLug.fromSg))
  let spanOpen = length(posePoint(take1.rigidPose(idxB, Tick(96000)), wingStrut.loadLug.fromSg) -
                        posePoint(take1.rigidPose(idxA, Tick(96000)), wingStrut.supportLug.fromSg))
  doAssert abs(spanOpen - spanRest) > 0.015'f32, "Expected telescoping actuator stroke during wing deployment"

  # Dress full nim-physics take (lofted armor, louvres, collars, bolts, struts, hoses & sliding turret)
  var dressed: Sculpture
  dressed.addPedestalConsole(root())
  dressed.cladRigidTake(root(), podAssembly, take1, Tick(96000), rigStyle())
  dressed.addMastSensorPod(root(), take1, Tick(96000), rigStyle())
  doAssert dressed.pieces.len >= 60, "Expected rich lofted armor, louvres, collars, bolts, struts, hoses & turret"
  for p in dressed.pieces:
    p.mesh.validate()

  # Dress take with `RigDressOverrides`: override one part's style, hook another, skip a third, auto-clad the rest!
  var ov = initRigDressOverrides()
  var goldStyle = rigStyle()
  let goldArmor = enamel(vec3(0.92, 0.72, 0.18), metal = 0.92'f32, roughness = 0.18'f32)
  goldStyle.armorFinish = goldArmor
  goldStyle.hullKind = hkBeveledBox
  ov.partStyles["wing.R"] = goldStyle

  var hookInvokedFor = ""
  ov.partHooks["wing.L"] = proc(art: var Sculpture, bodyMount: Mount, env: RigEnvelope, st: RigCladStyle) =
    hookInvokedFor = env.name
    art.put(bodyMount, "custom_sensor_dome", ball(0.06'f32, 16, 12), st.accentFinish)
  ov.skipParts.incl("flap.L")

  var customDressed: Sculpture
  customDressed.cladRigidTake(root(), podAssembly, take1, Tick(96000), rigStyle(), ov)
  doAssert hookInvokedFor == "wing.L"
  var sawWingLDome, sawWingLShell, sawWingRGold, sawFlapL, sawCoreShell, sawFlapRShell = false
  for p in customDressed.pieces:
    p.mesh.validate()
    let id = string(p.id)
    if id.endsWith("/wing.L/custom_sensor_dome"): sawWingLDome = true
    if id.endsWith("/wing.L/wing.L_shell"): sawWingLShell = true
    if id.endsWith("/wing.R/wing.R_shell"):
      if abs(p.finish.base[0] - 0.92'f32) < 1e-4'f32 and abs(p.finish.base[1] - 0.72'f32) < 1e-4'f32:
        sawWingRGold = true
    if "/flap.L/" in id: sawFlapL = true
    if id.endsWith("/core/core_shell"): sawCoreShell = true
    if id.endsWith("/flap.R/flap.R_shell"): sawFlapRShell = true
  doAssert sawWingLDome and not sawWingLShell, "Custom PartDressHook should replace wing.L auto-cladding"
  doAssert sawWingRGold, "Custom partStyles should style wing.R with gold armor"
  doAssert not sawFlapL, "skipParts should omit flap.L geometry"
  doAssert sawCoreShell and sawFlapRShell, "Untouched parts should still auto-clad normally"

  echo "PASS nim-physics replay, symmetry, stroke (", abs(spanOpen - spanRest),
       " m), hoses, sliding turret, auto-clad (", dressed.pieces.len, " pieces), and RigDressOverrides (",
       customDressed.pieces.len, " pieces)"

let binary = getEnv("SCULPT_BAKER", "build/rigid/bake")
if fileExists(binary):
  exercisePhysicsBaker(absolutePath(binary))
else:
  echo "Offline spatial grammar & rigidAssembly checks passed. Set SCULPT_BAKER for live physics test."
echo "PASS spatial_grammar"
