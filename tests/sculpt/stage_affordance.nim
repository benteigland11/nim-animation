## Integration tests for sculpt/prop_affordance inside human staging & stagecast:
## - directScene `prop` directive + `raw:` escape hatch + elevated `stageMarkAt` / `heightFn`
## - `propGripAt` safe handle selection (`gkHandleLoop`) + HM08 barrel clearance
## - `propPose` 6-DOF carrying tilt + `propSlosh` live 3D slosh + `addStageSloshFoley`
## - `StageDressHooks` (`afterBody` + `finishOverrides`) in `playStage`

import std/[unittest, math, json, strutils]
import sculpt/[stagecast, cinema, handrig]
import ../../examples/outskirts/principals

const
  actorBuild = TorsoBuild.compact
  actorStyle = walkStyle(
    0.562, 0.21, 0.24, 0.057, scale = 1.025,
    grade = fittedTorso(
      actorBuild, sockets = 362, eyeToSocket = 245, upperArm = 302,
      forearm = 248, chest = 306, waist = 304, eyeToHem = 734, hips = 342
    ).fitHips(232, 578).fitNeck(382),
    balance = strideBalance(follow = 0.90),
    carriage = armCarriage(lead = 0.062, room = 29)
  ).standingFit(1643, 908, 493)

  demoOutfit = makeOutfit(
    garment(CoatCut.pullover, support = ShoulderSupport.responsive),
    fitProfile(
      chest = 17, waist = 12, hem = 16, front = 15, blade = 15, shortenFront = 10,
      sleeve = 5, crown = 2.92, underarm = 5.36, scye = 0.59, roll = 4
    ),
    suiting(vec3(0.08, 0.11, 0.17), weight = 0.92, flex = 1.2),
    trousers = vec3(0.05, 0.05, 0.06),
    shoes = vec3(0.09, 0.05, 0.03)
  )

type
  DemoActor = enum host
  DemoProp = enum coffeeMug
  DemoView = enum wide, close

suite "stage_affordance":
  test "stageMark still rejects non-zero Y while stageMarkAt and heightFn support uneven terrain":
    expect ValueError:
      discard stageMark(vec3(0'f32, 1.25'f32, 0'f32), 0'f32)

    let elevated = stageMarkAt(vec3(0.2'f32, 1.25'f32, -0.4'f32), 0.3'f32)
    check abs(elevated.floor[1] - 1.25'f32) < 1e-6'f32

    let terrainY = proc(x, z: float32): float32 {.closure.} =
      1.20'f32 + 0.14'f32 * x - 0.05'f32 * z

    let startPos = vec3(0'f32, terrainY(0'f32, 0'f32), 0'f32)
    let destPos = vec3(1.15'f32, terrainY(1.15'f32, -0.25'f32), -0.25'f32)
    let mugSpec = ceramicMugSpec(hot = true)
    let startRole = StageRole(
      style: actorStyle,
      build: actorBuild,
      mark: stageMarkAt(startPos, 0'f32)
    )
    let restCup = vec3(-0.08'f32, startPos[1] + 0.82'f32, 0.40'f32)
    let endCup = vec3(destPos[0] - 0.08'f32, destPos[1] + 0.82'f32, destPos[2] + 0.40'f32)

    var rawHookRan = false
    let plan = directScene(DemoActor, DemoProp, DemoView):
      castAt host, startRole, actorProfile(42, Temperament.settled)
      prop coffeeMug, mugSpec
      resting coffeeMug, restCup
      raw:
        stage.setHeightFn(terrainY)
        stage.labelBeat("raw_init")
        rawHookRan = true
      cutTo wide
      pauseFor 0.30
      labelBeat "pickup"
      host.picksUp coffeeMug
      labelBeat "walk"
      host.walkTo stageMarkAt(destPos, 0'f32)
      cutTo close
      host.setsDown coffeeMug, endCup
      pauseFor 0.35

    check rawHookRan
    check int64(plan.beatAt("raw_init")) == 0
    check plan.hasPropSpec[coffeeMug]

    # Verify root elevation follows terrainY at start, mid-walk, and destination
    let startPose = plan.stageAt(host, Tick(0))
    check abs(startPose.body.placement.translationPart[1] - terrainY(0'f32, 0'f32)) < 1e-4'f32

    let endPose = plan.stageAt(host, plan.stageDuration)
    check abs(endPose.body.placement.translationPart[1] - terrainY(destPos[0], destPos[2])) < 1e-4'f32

    # Verify footfall contacts also picked up elevated terrain Y
    var soleCount = 0
    for h in plan.contacts:
      if h.id == "sole":
        inc soleCount
        check abs(h.point[1] - terrainY(h.point[0], h.point[2])) < 1e-3'f32
    check soleCount > 0

  test "propGripAt selects handle loop with positive clearance and HM08 hand avoids hot barrel":
    let mugSpec = ceramicMugSpec(hot = true, fillFraction = 0.78'f32)
    let role = StageRole(
      style: actorStyle,
      build: actorBuild,
      mark: stageMark(vec3(0, 0, 0), 0'f32)
    )
    let tableTopY = 0.771'f32
    let cupCenter = vec3(-0.08'f32, tableTopY + mugSpec.boundsCenter[1], 0.41'f32)

    let plan = directScene(DemoActor, DemoProp, DemoView):
      castAt host, role, actorProfile(61, Temperament.stern)
      prop coffeeMug, mugSpec
      resting coffeeMug, cupCenter
      cutTo wide
      pauseFor 0.25
      labelBeat "grab"
      host.picksUp coffeeMug, rightHandle
      labelBeat "carry"
      host.walkTo stageMark(vec3(-0.85'f32, 0'f32, -0.35'f32), -0.95'f32)
      pauseFor 0.40

    let lockTick = Tick(int64(plan.beatAt("grab")) + 24000)
    let carryTick = Tick(int64(plan.beatAt("carry")) + 24000)

    for sampleTick in [Tick(0), lockTick, carryTick]:
      let solved = plan.propGripAt(coffeeMug, sampleTick, hsRight)
      check solved.socket.name == "handle"
      check solved.socket.kind == gkHandleLoop
      check solved.socket.hotSafe
      check solved.fingerClearanceM > 0.010'f32
      check isFinite(solved.wristWorld)

    # Check actual posed HM08 hand mesh against mug local frame at lock & carry:
    # fingers should be on the handle side (-X) and stay outside the hot barrel core!
    for sampleTick in [lockTick, carryTick]:
      let pose = plan.stageAt(host, sampleTick)
      check pose.reach[0] == 1'f32
      check pose.reach[1] == 0'f32
      let w = pose.body
      let note = pose.stageLook(castList[edrinVale].role, actorBuild, sampleTick)
      let fit = actorBuild.fittedHands(
        actorStyle.grade,
        TorsoPose(collar: note.body.collar, stance: w.stance)
      )
      let (mount, hand) = pose.stagePalm(fit, 0)
      let model = w.placement * mount
      let invMug = inverse(plan.propPose(coffeeMug, sampleTick)).value
      var minBarrelClearance = 1e6'f32
      var anyNearHandle = false
      for v in hand.flesh.vertices:
        let pw = apply(model, v).rawVec3
        let pl = apply(invMug, localPoint(pw[0], pw[1], pw[2])).rawVec3
        if pl[1] >= 0.0'f32 and pl[1] <= mugSpec.keepOutCyl.yMax:
          let r = hypot(pl[0], pl[2])
          let wallR = mugSpec.cavity.outerRadiusAt(pl[1])
          minBarrelClearance = min(minBarrelClearance, r - wallR)
        let dHandle = length(pl - mugSpec.handleTorus.center)
        if dHandle < mugSpec.handleTorus.majorR + 0.012'f32:
          anyNearHandle = true
      check anyNearHandle
      check minBarrelClearance > -0.002'f32

  test "propSlosh records real 3D slosh during lift and walk and emits SoundStage foley":
    let mugSpec = ceramicMugSpec(hot = true, fillFraction = 0.80'f32)
    let role = StageRole(
      style: actorStyle,
      build: actorBuild,
      mark: stageMark(vec3(0, 0, 0), 0'f32)
    )
    let cupCenter = vec3(-0.08'f32, 0.771'f32 + mugSpec.boundsCenter[1], 0.41'f32)

    let plan = directScene(DemoActor, DemoProp, DemoView):
      castAt host, role, actorProfile(17, Temperament.antsy)
      prop coffeeMug, mugSpec
      resting coffeeMug, cupCenter
      cutTo wide
      pauseFor 0.25
      host.picksUp coffeeMug, rightHandle
      host.walkTo stageMark(vec3(-0.95'f32, 0'f32, -0.30'f32), -1.10'f32)
      pauseFor 0.30

    let slosh = plan.propSlosh(coffeeMug, stepTicks = 480)
    check slosh.samples.len > 100

    let calm = sloshAt(slosh, Tick(4800))
    check abs(calm.slopeX) < 1e-4'f32
    check abs(calm.slopeZ) < 1e-4'f32

    var maxSlope = 0'f32
    var maxRipple = 0'f32
    var maxEnergy = 0'f32
    for s in slosh.samples:
      maxSlope = max(maxSlope, hypot(s.slopeX, s.slopeZ))
      maxRipple = max(maxRipple, abs(s.ripple))
      maxEnergy = max(maxEnergy, s.waveEnergy)

    check maxSlope > 0.08'f32
    check maxRipple > 0.0002'f32
    check maxEnergy > 0.001'f32

    let mic = listener(worldPoint(0.0, 1.4, 1.5), worldPoint(0.0, 0.9, 0.0))
    var stage = plan.stageSound(mic)
    stage.addStageSloshFoley(plan, coffeeMug, slosh, mic)
    let sheet = stage.cueSheet
    check sheet["controls"].hasKey("slosh.coffee")
    check sheet["controls"]["slosh.coffee"].len > 50
    var hasGripImpact = false
    var hasSoleImpact = false
    for hit in sheet["impacts"]:
      let id = hit["id"].getStr()
      if id == "grip.coffeeMug": hasGripImpact = true
      if id == "sole": hasSoleImpact = true
    check hasGripImpact
    check hasSoleImpact

  test "StageDressHooks applies finishOverrides and invokes afterBody in playStage":
    let mugSpec = ceramicMugSpec(hot = true)
    let role = StageRole(
      style: actorStyle,
      build: actorBuild,
      mark: stageMark(vec3(0, 0, 0), 0'f32)
    )
    let cupCenter = vec3(-0.08'f32, 0.771'f32 + mugSpec.boundsCenter[1], 0.41'f32)

    let plan = directScene(DemoActor, DemoProp, DemoView):
      castAt host, role
      prop coffeeMug, mugSpec
      resting coffeeMug, cupCenter
      cutTo wide
      host.picksUp coffeeMug, rightHandle
      pauseFor 0.25

    let preset = take(64, 1, 1, height = 40).finalRender()
    let skin = castSkin(vec3(0.38, 0.19, 0.116))
    let castBinding = preset.bindStageCast(castList[edrinVale], demoOutfit, skin)
    let sampleTick = Tick(30000)
    let takeRig = plan.rehearseStage(host, castBinding, sampleTick, Tick(4000), still = true)

    let crimsonOverride = enamel(vec3(0.72, 0.08, 0.06), metal = 0.0'f32, roughness = 0.45'f32)
    let pinFinish = enamel(vec3(0.88, 0.72, 0.24), metal = 0.9'f32, roughness = 0.22'f32)
    let pinMesh = ball(0.008'f32, sides = 12, slices = 8)

    var callbackActorIdx = -1
    var callbackTick = Tick(-1)
    let hooks = StageDressHooks(
      afterBody: proc(art: var Sculpture, site: Mount, actorIndex: int, t: Tick) {.closure.} =
        callbackActorIdx = actorIndex
        callbackTick = t
        art.put(site, "custom_lapel_pin", pinMesh, pinFinish, moveBy(0.06, 1.32, 0.12)),
      finishOverrides: @[
        (prefix: "coat", finish: crimsonOverride)
      ]
    )

    var art: Sculpture
    art.playStage("host", takeRig, sampleTick, hooks = hooks)

    check callbackActorIdx == 0
    check int64(callbackTick) == int64(sampleTick)

    var foundPin = false
    var foundOverriddenCoat = false
    for p in art.pieces:
      let idStr = string(p.id)
      if idStr.endsWith("/custom_lapel_pin"):
        foundPin = true
      if idStr.startsWith("/host/coat"):
        check abs(p.finish.base[0] - 0.72'f32) < 1e-5'f32
        foundOverriddenCoat = true
    check foundPin
    check foundOverriddenCoat
