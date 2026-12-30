## Unit tests for expressive hand poses, face-safe surface clearance,
## seated conversational / propped-elbow arm IK, and palm-up waiter plate cradling.
import std/[math, unittest]
import sculpt/[handrig, bodyaction, staging, prop_affordance]

const
  waiterBuild = TorsoBuild.compact
  waiterStyle = walkStyle(
    0.566'f32, 0.21'f32, 0.24'f32, 0.057'f32, scale = 1.038'f32,
    grade = fittedTorso(
      waiterBuild, sockets = 362, eyeToSocket = 224, upperArm = 320, forearm = 278,
      chest = 304, waist = 294, eyeToHem = 730, hips = 340
    ).fitHips(232, 574).fitNeck(382),
    balance = strideBalance(follow = 0.90'f32),
    carriage = armCarriage(lead = 0.062'f32, room = 29'f32)
  ).standingFit(1635, 900, 488)

  dinerBuild = TorsoBuild.regular
  dinerGrade = TorsoGrade()

func testPlateSpec(radius = 0.080'f32, rimH = 0.022'f32, cradlePriority = 100): PropSpec =
  let cradle = GripSocket(
    name: "cradle",
    kind: gkCradleSupport,
    localPos: vec3(0'f32, -0.004'f32, 0'f32),
    approachDir: vec3(0'f32, -1'f32, 0'f32),
    palmNormal: vec3(0'f32, 1'f32, 0'f32),
    axisU: vec3(1'f32, 0'f32, 0'f32),
    upV: vec3(0'f32, 0'f32, 1'f32),
    aperture: vec3(radius * 2.0'f32, 0.044'f32, radius * 2.0'f32),
    sides: {hsRight, hsLeft},
    priority: cradlePriority,
    hotSafe: true
  )
  let rim = GripSocket(
    name: "rim",
    kind: gkRimPinch,
    localPos: vec3(radius + 0.004'f32, rimH, 0'f32),
    approachDir: unit(vec3(1'f32, 0.2'f32, 0'f32)),
    palmNormal: vec3(-1'f32, 0'f32, 0'f32),
    axisU: vec3(0'f32, 0'f32, 1'f32),
    upV: vec3(0'f32, 1'f32, 0'f32),
    aperture: vec3(0.012'f32, 0.018'f32, 0.036'f32),
    sides: {hsRight, hsLeft},
    priority: 50,
    hotSafe: true
  )
  result = PropSpec(
    name: "bistro_plate",
    boundsCenter: vec3(0'f32, rimH, 0'f32),
    boundsSize: vec3(radius * 2.0'f32, 0.095'f32, radius * 2.0'f32),
    rest: RestBase(footprintRadius: 0.052'f32, hold: 0.45'f32, drag: 0.35'f32),
    massKg: 0.44'f32,
    hot: false,
    sockets: @[cradle, rim],
    hasCavity: false,
    keepOutCyl: (r: 0'f32, yMin: 0'f32, yMax: 0'f32),
    handleTorus: (hasHandle: false, center: vec3(0, 0, 0), majorR: 0'f32, minorR: 0'f32)
  )
  validatePropSpec(result)

type
  SrvActor = enum waiter
  SrvProp = enum plate
  SrvView = enum wide, close

suite "handrig expressive poses & face clearance":
  test "blendHandPose interpolates smoothly and keeps fixed castHand topology":
    let a = conversationalOpenHandPose()
    let b = chinCradleHandPose()
    check blendHandPose(a, b, -0.5'f32) == a
    check blendHandPose(a, b, 0.0'f32) == a
    check blendHandPose(a, b, 1.0'f32) == b
    check blendHandPose(a, b, 1.8'f32) == b

    let mid = blendHandPose(a, b, 0.5'f32)
    check abs(mid.wrist.flex - (-12.0'f32)) < 1e-5'f32
    check abs(mid.indexProx.flex - 19.0'f32) < 1e-5'f32
    check abs(mid.pinkyDist.flex - 21.0'f32) < 1e-5'f32
    check abs(mid.thumbMeta.twist - 38.0'f32) < 1e-5'f32

    let hOpen = conversationalOpenHand(levels = 2)
    let hMid = castHand(mid, levels = 2)
    let hChin = chinCradleHand(levels = 2)
    let hOver = claspedTableHand(over = true, levels = 2)
    let hUnder = claspedTableHand(over = false, levels = 2)
    let hCradle = plateCradleHand(0.25'f32, levels = 1)

    # Fixed topology invariant for GPU warm-refit
    check hOpen.flesh.vertices.len == hMid.flesh.vertices.len
    check hOpen.flesh.triangles.len == hMid.flesh.triangles.len
    check hOpen.flesh.vertices.len == hChin.flesh.vertices.len
    check hOpen.flesh.vertices.len == hOver.flesh.vertices.len
    check hOpen.flesh.vertices.len == hUnder.flesh.vertices.len
    check hCradle.flesh.vertices.len > 100
    hOpen.flesh.validate()
    hChin.flesh.validate()
    hOver.flesh.validate()
    hUnder.flesh.validate()
    hCradle.flesh.validate()

    expect ValueError:
      discard blendHandPose(a, b, NaN.float32)

  test "seatHandOutsideSurface enforces >= 2.5 mm zero face penetration for both hands":
    # Sampled cheek/head sphere of radius 92 mm centered at (0, 1.24, 0)
    let headCenter = vec3(0.0'f32, 1.24'f32, 0.0'f32)
    let headR = 0.092'f32
    let sphere = ball(headR, 24, 16)
    var surfPts = newSeq[Vec3](sphere.vertices.len)
    var surfNorms = newSeq[Vec3](sphere.vertices.len)
    for i, v in sphere.vertices:
      let p = v.rawVec3
      surfPts[i] = headCenter + p
      surfNorms[i] = unit(p)

    # Test both shallow overlap (resolved by rigid push) and deep overlap (rigid + C1 vertex projection)
    for depthMm in [8.0'f32, 22.0'f32]:
      for sideSign in [-1.0'f32, 1.0'f32]:
        var hand = chinCradleHand(levels = 1)
        let pushDir = vec3(sideSign, -0.15'f32, 0.10'f32)
        # Position chin-cradle palm inward against cheek so fingers penetrate by ~depthMm
        let rot = yaw(radians(if sideSign > 0: -1.45'f32 else: 1.45'f32)) *
                  roll(radians(sideSign * 0.25'f32)) *
                  stretch(sideSign, 1.0'f32, 1.0'f32)
        let cheekX = headCenter[0] + sideSign * (headR - depthMm * 0.001'f32)
        var mountPose = moveBy(cheekX, headCenter[1] - 0.055'f32, headCenter[2] + 0.02'f32) * rot

        # Verify initial penetration actually exists
        var minBefore = Inf.float32
        for v in hand.flesh.vertices:
          let w = apply(mountPose, v).rawVec3
          let d = length(w - headCenter) - headR
          if d < minBefore: minBefore = d
        check minBefore < -0.004'f32

        seatHandOutsideSurface(
          hand, mountPose, surfPts, surfNorms, pushDir,
          clearanceM = 0.0025'f32, maxPushM = 0.015'f32
        )

        # Verify zero penetration against EVERY surface sample AND analytical sphere!
        var minAfter = Inf.float32
        var minTangentSd = Inf.float32
        for i, v in hand.flesh.vertices:
          check isFinite(v)
          check isFinite(hand.flesh.normals[i])
          check abs(length(hand.flesh.normals[i]) - 1.0'f32) < 1e-4'f32
          let w = apply(mountPose, v).rawVec3
          let d = length(w - headCenter) - headR
          if d < minAfter: minAfter = d
          var bestK = 0
          var bestD2 = Inf.float32
          for j in 0 ..< surfPts.len:
            let diff = w - surfPts[j]
            let d2 = dot(diff, diff)
            if d2 < bestD2:
              bestD2 = d2
              bestK = j
          let sd = dot(w - surfPts[bestK], surfNorms[bestK])
          if sd < minTangentSd: minTangentSd = sd

        check minTangentSd >= 0.0025'f32 - 1e-4'f32
        check minAfter >= 0.0020'f32
        hand.flesh.validate()

suite "bodyaction seated arm & propped-elbow IK":
  test "quinticBell and beatGestureArc have exact C2 envelope and lift arc":
    check quinticBell(1.0, 2.0, 3.0, 4.0, 0.5) == 0.0'f32
    check quinticBell(1.0, 2.0, 3.0, 4.0, 1.0) == 0.0'f32
    check abs(quinticBell(1.0, 2.0, 3.0, 4.0, 1.5) - 0.5'f32) < 1e-6'f32
    check quinticBell(1.0, 2.0, 3.0, 4.0, 2.0) == 1.0'f32
    check quinticBell(1.0, 2.0, 3.0, 4.0, 2.5) == 1.0'f32
    check quinticBell(1.0, 2.0, 3.0, 4.0, 3.0) == 1.0'f32
    check abs(quinticBell(1.0, 2.0, 3.0, 4.0, 3.5) - 0.5'f32) < 1e-6'f32
    check quinticBell(1.0, 2.0, 3.0, 4.0, 4.0) == 0.0'f32
    check quinticBell(1.0, 2.0, 3.0, 4.0, 5.0) == 0.0'f32

    # Numerical derivative near endpoints ~0 (well above float32 ULP floor)
    let eps = 1e-2'f32
    check abs((quinticBell(1.0, 2.0, 3.0, 4.0, 1.0 + eps) - 0.0'f32) / eps) < 1e-3'f32
    check abs((1.0'f32 - quinticBell(1.0, 2.0, 3.0, 4.0, 2.0 - eps)) / eps) < 1e-3'f32
    check abs((1.0'f32 - quinticBell(1.0, 2.0, 3.0, 4.0, 3.0 + eps)) / eps) < 1e-3'f32
    check abs((quinticBell(1.0, 2.0, 3.0, 4.0, 4.0 - eps) - 0.0'f32) / eps) < 1e-3'f32

    let restW = vec3(0.20'f32, 0.78'f32, 0.30'f32)
    let apexW = vec3(0.14'f32, 0.90'f32, 0.42'f32)
    check length(beatGestureArc(restW, apexW, 0.0'f32) - restW) < 1e-6'f32
    check length(beatGestureArc(restW, apexW, 1.0'f32) - apexW) < 1e-6'f32
    let mid = beatGestureArc(restW, apexW, 0.5'f32, liftArcM = 0.032'f32)
    check abs(mid[1] - (0.5'f32 * (restW[1] + apexW[1]) + 0.032'f32)) < 1e-6'f32

  test "solveSeatedArmWorld solves reachable targets accurately and never throws on extremes":
    let collarToWorld = moveBy(0.55'f32, 1.24'f32, -0.10'f32) * yaw(radians(-1.5708'f32))
    var stance = Stance(turn: 0.14'f32, bank: -0.06'f32, incline: 0.08'f32)
    stance.shoulders[0] = stance.shoulders[0].coupleShoulder(1.0'f32)
    stance.shoulders[1] = stance.shoulders[1].coupleShoulder(1.0'f32)

    for leftArm in [false, true]:
      let i = int(leftArm)
      let side = if leftArm: 1.0'f32 else: -1.0'f32
      let targetW = apply(collarToWorld, localPoint(side * 0.14'f32, -0.44'f32, 0.28'f32)).rawVec3
      let arm = solveSeatedArmWorld(collarToWorld, stance, dinerBuild, dinerGrade, leftArm, targetW, elbowOut = 0.25'f32)
      var testStance = stance
      testStance.arms[i] = arm
      let fit = dinerBuild.fittedHands(dinerGrade, TorsoPose(collar: collarToWorld, stance: testStance))
      check length(fit.wrist[i] - targetW) < 0.002'f32

      # Extreme targets (inside chest, 3 m away, behind spine) must NEVER throw
      for extreme in [
        apply(collarToWorld, localPoint(0.0'f32, -0.22'f32, 0.02'f32)).rawVec3,
        apply(collarToWorld, localPoint(side * 2.5'f32, 0.8'f32, 2.0'f32)).rawVec3,
        apply(collarToWorld, localPoint(-side * 0.4'f32, -0.30'f32, -0.50'f32)).rawVec3,
      ]:
        let safeArm = solveSeatedArmWorld(collarToWorld, stance, dinerBuild, dinerGrade, leftArm, extreme)
        check isFinite(safeArm.swing) and isFinite(safeArm.flexion)
        check isFinite(safeArm.carry) and isFinite(safeArm.outward)
        check safeArm.swing >= humanFrame.limits[shoulderFlex].low - 1e-4'f32
        check safeArm.swing <= humanFrame.limits[shoulderFlex].high + 1e-4'f32
        let totalFlex = 0.24'f32 + safeArm.flexion
        check totalFlex >= humanFrame.limits[elbowFlex].low - 1e-4'f32
        check totalFlex <= humanFrame.limits[elbowFlex].high + 1e-4'f32

  test "solveProppedElbowArm hits exact supportPlaneY + clearance and aims forearm at cheek within ROM":
    let tableY = 0.763'f32
    let clearance = 0.033'f32
    let expectedElbowY = tableY + clearance
    let collarToWorld = moveBy(-0.56'f32, 1.21'f32, 0.04'f32) * yaw(radians(1.5708'f32))

    # Verify both coupled and default uncoupled shoulders, and both arms!
    for coupled in [true, false]:
      for leftArm in [false, true]:
        let i = int(leftArm)
        let side = if leftArm: 1.0'f32 else: -1.0'f32
        var stance = Stance(turn: -0.10'f32, bank: 0.05'f32, incline: 0.14'f32)
        if coupled:
          stance.shoulders[i] = stance.shoulders[i].coupleShoulder(1.0'f32)

        # Elbow propped on table slightly ahead & outward of shoulder; cheek/jaw target close to face!
        let elbowHintW = apply(collarToWorld, localPoint(side * 0.22'f32, -0.41'f32, 0.14'f32)).rawVec3
        let cheekTargetW = apply(collarToWorld, localPoint(side * 0.065'f32, -0.095'f32, 0.115'f32)).rawVec3

        let solved = solveProppedElbowArm(
          dinerBuild, dinerGrade, stance, collarToWorld, leftArm,
          elbowHintW, tableY, cheekTargetW, elbowClearanceM = clearance
        )

        # 1. Elbow height matches exact supportPlaneY + elbowClearanceM
        check abs(solved.elbowWorld[1] - expectedElbowY) < 1e-4'f32

        # 2. Forearm aims directly toward cheek/jaw target
        let wantDir = unit(cheekTargetW - solved.elbowWorld)
        check dot(solved.forearmDir, wantDir) > 0.9995'f32

        # 3. Joint angles strictly within humanFrame ROM (swing in [-65, +162], elbowFlex in [0, +152])
        check solved.arm.swing >= degToRad(-65.0'f32) - 1e-4'f32
        check solved.arm.swing <= degToRad(162.0'f32) + 1e-4'f32
        let totalFlex = 0.24'f32 + solved.arm.flexion
        check totalFlex >= -1e-4'f32
        check totalFlex <= degToRad(152.0'f32) + 1e-4'f32

        # 4. Exact forward-kinematics roundtrip against tailoring.armJoints & fittedHands!
        var checkStance = stance
        checkStance.arms[i] = solved.arm
        let jointsCollar = checkStance.armJoints(dinerBuild, dinerGrade, leftArm)
        let actualElbowW = apply(collarToWorld, localPoint(
          jointsCollar[1][0], jointsCollar[1][1], jointsCollar[1][2]
        )).rawVec3
        let fit = dinerBuild.fittedHands(dinerGrade, TorsoPose(collar: collarToWorld, stance: checkStance))
        check length(actualElbowW - solved.elbowWorld) < 0.0005'f32
        check abs(actualElbowW[1] - expectedElbowY) < 0.0005'f32
        check dot(fit.axis[i], solved.forearmDir) > 0.9995'f32

        # 5. Tight acute chin-rest (> 152 deg required) cleanly clamps inside ROM without throwing
        let acuteTargetW = apply(collarToWorld, localPoint(side * 0.065'f32, -0.095'f32, 0.045'f32)).rawVec3
        let clamped = solveProppedElbowArm(
          dinerBuild, dinerGrade, stance, collarToWorld, leftArm,
          elbowHintW, tableY, acuteTargetW, elbowClearanceM = clearance
        )
        check 0.24'f32 + clamped.arm.flexion <= degToRad(152.0'f32) + 1e-4'f32
        check abs(clamped.elbowWorld[1] - expectedElbowY) < 1e-4'f32

suite "staging palm-up waiter plate cradle":
  test "stagePalm cradle=0 preserves exact legacy inward palm orientation and cradle=1 faces palm UP":
    var basePose: StagePose
    basePose.reach = [1.0'f32, 1.0'f32]
    basePose.closure = [0.25'f32, 0.25'f32]
    basePose.cradle = [0.0'f32, 0.0'f32]

    var hands: HandAnchors
    hands.wrist = [vec3(-0.18'f32, 1.0'f32, 0.35'f32), vec3(0.18'f32, 1.0'f32, 0.35'f32)]
    hands.axis = [vec3(0'f32, 0'f32, 1'f32), vec3(0'f32, 0'f32, 1'f32)]

    for i in 0..1:
      let sign = float32(2 * i - 1)
      let (mount0, hand0) = basePose.stagePalm(hands, i)
      let palmN0 = unit(apply(mount0, Direction[Local](vec3(0'f32, 0'f32, 1'f32))).rawVec3)
      let fingerD0 = unit(apply(mount0, Direction[Local](vec3(0'f32, 1'f32, 0'f32))).rawVec3)
      # Legacy cradle=0: palm faces inward (-sign, 0, 0), fingertips forward (0, 0, 1)
      check dot(palmN0, vec3(-sign, 0'f32, 0'f32)) > 0.999'f32
      check dot(fingerD0, vec3(0'f32, 0'f32, 1'f32)) > 0.999'f32
      check abs(dot(palmN0, vec3(0'f32, 1'f32, 0'f32))) < 1e-3'f32

      var cradlePose = basePose
      cradlePose.cradle = [1.0'f32, 1.0'f32]
      let (mount1, hand1) = cradlePose.stagePalm(hands, i)
      let palmN1 = unit(apply(mount1, Direction[Local](vec3(0'f32, 0'f32, 1'f32))).rawVec3)
      let fingerD1 = unit(apply(mount1, Direction[Local](vec3(0'f32, 1'f32, 0'f32))).rawVec3)
      let thumbD1 = unit(apply(mount1, Direction[Local](vec3(-1'f32, 0'f32, 0'f32))).rawVec3)
      echo "stagePalm side=", i, " cradle=1.0 palmNormal=", palmN1,
           " dotUp=", dot(palmN1, vec3(0'f32, 1'f32, 0'f32)),
           " dotFwd=", dot(fingerD1, vec3(0'f32, 0'f32, 1'f32)),
           " thumbOut=", dot(thumbD1, vec3(sign, 0'f32, 0'f32))
      check dot(palmN1, vec3(0'f32, 1'f32, 0'f32)) > 0.78'f32
      check dot(fingerD1, vec3(0'f32, 0'f32, 1'f32)) > 0.50'f32
      # Anatomical supination: thumb points outward (+sign * X) when palm faces upward!
      check dot(thumbD1, vec3(sign, 0'f32, 0'f32)) > 0.95'f32
      # Same mesh topology for smooth blending
      check hand0.flesh.vertices.len == hand1.flesh.vertices.len

  test "directScene waiter plate carry & setsDown with gkCradleSupport (single-hand & bothHands)":
    let tableY = 0.763'f32
    let plateSpec = testPlateSpec(radius = 0.080'f32, rimH = 0.022'f32, cradlePriority = 100)
    let rimSpec = testPlateSpec(radius = 0.080'f32, rimH = 0.022'f32, cradlePriority = 10)
    let startMark = stageMark(vec3(0.95'f32, 0'f32, -1.25'f32), -0.60'f32)
    let stopMark = stageMark(vec3(0.02'f32, 0'f32, -0.78'f32), 0.0'f32)
    let landingCenter = vec3(0.01'f32, tableY + plateSpec.boundsCenter[1], -0.32'f32)

    proc buildPlan(spec: PropSpec, grip: GraspMode): StagePlan[SrvActor, SrvProp, SrvView] =
      let role = StageRole(style: waiterStyle, build: waiterBuild, mark: startMark)
      directScene(SrvActor, SrvProp, SrvView):
        castAt waiter, role, actorProfile(77, Temperament.settled)
        prop plate, spec
        carries waiter, plate, grip
        cutTo wide
        pauseFor 0.25
        labelBeat "walk"
        waiter.walkTo stopMark
        labelBeat "arrived"
        cutTo close
        pauseFor 0.20
        labelBeat "serve"
        waiter.setsDown plate, landingCenter, seconds = 0.90, manner = HandlingStyle.careful
        labelBeat "served"
        pauseFor 0.35

    # Compare carry sway: gkCradleSupport must be ~0.25x of gkRimPinch sway!
    let cradleBoth = buildPlan(plateSpec, bothHands)
    let rimBoth = buildPlan(rimSpec, bothHands)
    let walkStart = int64(cradleBoth.beatAt("walk"))
    let walkEnd = int64(cradleBoth.beatAt("arrived"))
    var maxCradleTilt = 0.0'f32
    var maxRimTilt = 0.0'f32
    for step in 0 .. 40:
      let t = Tick(walkStart + (walkEnd - walkStart) * step div 40)
      let upC = unit(apply(cradleBoth.propPose(plate, t), Direction[Local](vec3(0'f32, 1'f32, 0'f32))).rawVec3)
      let upR = unit(apply(rimBoth.propPose(plate, t), Direction[Local](vec3(0'f32, 1'f32, 0'f32))).rawVec3)
      maxCradleTilt = max(maxCradleTilt, arccos(clamp(upC[1], -1'f32, 1'f32)))
      maxRimTilt = max(maxRimTilt, arccos(clamp(upR[1], -1'f32, 1'f32)))
    echo "Walk platter max tilt: cradle=", radToDeg(maxCradleTilt), " deg vs rim=", radToDeg(maxRimTilt), " deg"
    check maxRimTilt > 0.02'f32
    check maxCradleTilt < maxRimTilt * 0.35'f32

    # Check single-hand (leftHand & rightHand) AND bothHands through carry, touchdown, and release!
    for grip in [leftHand, rightHand, bothHands]:
      let plan = buildPlan(plateSpec, grip)
      let carryTick = Tick(int64(plan.beatAt("arrived")) + 4800)
      let serveStart = int64(plan.beatAt("serve"))
      let serveEnd = int64(plan.beatAt("served"))
      let touchdownTick = Tick(serveEnd - 24000) # exact release / touchdown before 0.5s retract
      let retractMidTick = Tick(serveEnd - 12000)
      let postTick = Tick(serveEnd + 4800)

      # Ensure every tick along set-down & retraction solves cleanly with zero ValueError
      for k in 0 .. 30:
        let t = Tick(serveStart + (serveEnd - serveStart) * k div 30)
        let p = plan.stageAt(waiter, t)
        check isFinite(p.body.placement)

      # At steady carry AND at touchdown: verify palm upward, fingertips forward, palm pad <= plateBottomY + 0.002 m!
      for sampleTick in [carryTick, touchdownTick]:
        let pose = plan.stageAt(waiter, sampleTick)
        let pPose = plan.propPose(plate, sampleTick)
        let plateBottomY = apply(pPose, localPoint(0'f32, 0'f32, 0'f32)).rawVec3[1]
        let collar = translation[Local, Local](pose.body.lift + pose.performance.posture.stance.shift)
        let hands = waiterBuild.fittedHands(waiterStyle.grade, TorsoPose(collar: collar, stance: pose.body.stance))
        for i in 0..1:
          let activeHand = (grip == bothHands) or (grip == leftHand and i == 1) or (grip == rightHand and i == 0)
          if not activeHand:
            check pose.cradle[i] == 0.0'f32
            continue
          check abs(pose.cradle[i] - 1.0'f32) < 1e-4'f32
          check abs(pose.closure[i] - 0.25'f32) < 1e-4'f32
          let (mount, hand) = pose.stagePalm(hands, i)
          let worldMount = pose.body.placement * mount
          let palmN = unit(apply(worldMount, Direction[Local](vec3(0'f32, 0'f32, 1'f32))).rawVec3)
          let fingerD = unit(apply(worldMount, Direction[Local](vec3(0'f32, 1'f32, 0'f32))).rawVec3)
          let actorFwd = unit(apply(pose.body.placement, Direction[Local](vec3(0'f32, 0'f32, 1'f32))).rawVec3)
          check dot(palmN, vec3(0'f32, 1'f32, 0'f32)) > 0.78'f32
          check dot(fingerD, actorFwd) > 0.50'f32

          # Check actual hand clearance:
          # - During mid-air carry (`carryTick`), palm pad sits cleanly underneath `plateBottomY + 0.002 m`.
          # - At tabletop touchdown (`touchdownTick`), hand has glided cleanly out from underneath so
          #   EVERY hand vertex stays strictly above the solid tabletop (`handMinY >= tableY + 0.002 m`)!
          var palmPadMaxY = -Inf.float32
          var handMinY = Inf.float32
          var handMaxY = -Inf.float32
          for v in hand.flesh.vertices:
            let pLoc = v.rawVec3
            let pw = apply(worldMount, v).rawVec3
            if pw[1] < handMinY: handMinY = pw[1]
            if pw[1] > handMaxY: handMaxY = pw[1]
            # Palm pad region in HandModel local coords: y in [-0.01, 0.085]
            if pLoc[1] >= -0.01'f32 and pLoc[1] <= 0.085'f32:
              if pw[1] > palmPadMaxY: palmPadMaxY = pw[1]
          echo "grip=", grip, " hand=", i, " tick=", int64(sampleTick),
               " plateBottomY=", plateBottomY, " palmPadMaxY=", palmPadMaxY,
               " handMinY=", handMinY, " gapMm=", (plateBottomY - palmPadMaxY) * 1000.0'f32
          if sampleTick == carryTick:
            check palmPadMaxY <= plateBottomY + 0.002'f32
          else:
            check handMinY >= tableY + 0.002'f32

      # Gracious waiter service bow at touchdown (~0.16..0.24 rad) and valid leg ROM
      let tdPose = plan.stageAt(waiter, touchdownTick)
      echo "grip=", grip, " touchdown torso incline=", tdPose.body.stance.incline, " rad"
      check tdPose.body.stance.incline >= 0.16'f32
      check tdPose.body.stance.incline <= 0.25'f32
      humanFrame.requireLegLimits(tdPose.body.gait)

      # Smooth release during retraction & zero cradle after release
      let midPose = plan.stageAt(waiter, retractMidTick)
      let activeIdx = if grip == rightHand: 0 else: 1
      check midPose.cradle[activeIdx] > 0.05'f32 and midPose.cradle[activeIdx] < 0.95'f32
      let afterPose = plan.stageAt(waiter, postTick)
      check afterPose.cradle[0] == 0.0'f32 and afterPose.cradle[1] == 0.0'f32
