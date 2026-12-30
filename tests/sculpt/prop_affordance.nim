import std/[unittest, math, json]
import sculpt/[api, forms, foley, prop_affordance]

suite "prop_affordance":
  test "hot ceramic mug auto-selects handle socket with safe barrel clearance":
    let mug = ceramicMugSpec(hot = true)
    check mug.hasCavity
    check mug.cavity.baseY < mug.liquid.fillY
    check mug.liquid.fillY < mug.cavity.rimY
    check mug.handleTorus.hasHandle
    let boreHeight = 2.0'f32 * (mug.handleTorus.majorR - mug.handleTorus.minorR)
    check boreHeight >= 0.018'f32

    for side in [hsRight, hsLeft]:
      let sock = selectGripSocket(mug, side)
      check sock.name == "handle"
      check sock.kind == gkHandleLoop
      check sock.hotSafe

      let mugPose = moveBy(0.35'f32, 0.74'f32, -0.22'f32) * yaw(radians(0.45'f32))
      let solved = solveSocketGrip(mug, mugPose, side)
      check solved.socket.name == "handle"
      check solved.fingerClearanceM > 0.010'f32
      check isFinite(solved.wristWorld)
      check inverse(solved.wristWorld).issues.len == 0

      # Verify approach point lies strictly outside keepOutCyl in mug local space
      let invMug = inverse(mugPose).value
      let appLocal = apply(invMug, localPoint(
        solved.approachWorld[0], solved.approachWorld[1], solved.approachWorld[2]
      )).rawVec3
      check hypot(appLocal[0], appLocal[2]) > mug.keepOutCyl.r + 0.03'f32

  test "tumbler auto-selects calibrated cylinder wrap socket":
    let glass = tumblerSpec()
    check glass.hasCavity
    check not glass.handleTorus.hasHandle
    let sock = selectGripSocket(glass, hsRight)
    check sock.name == "body"
    check sock.kind == gkCylinderWrap
    let expectedDiam = 2.0'f32 * glass.cavity.outerRadiusAt(sock.localPos[1])
    check abs(sock.aperture[0] - expectedDiam) < 1e-4'f32

    let solved = solveSocketGrip(glass, moveBy(-0.20'f32, 0.74'f32, 0.10'f32), hsRight)
    check solved.fingerClearanceM > 0'f32
    check isFinite(solved.wristWorld)

  test "hardcover book selects flat pinch sockets":
    let book = hardcoverBookSpec()
    check not book.hasCavity
    let primary = selectGripSocket(book, hsLeft)
    check primary.name == "spine"
    check primary.kind == gkFlatPinch
    let alt = selectGripSocket(book, hsRight, preferred = "sides")
    check alt.name == "sides"
    check alt.kind == gkFlatPinch
    let solved = solveSocketGrip(book, moveBy(0'f32, 0.74'f32, 0'f32), hsLeft)
    check solved.fingerClearanceM > 0'f32

  test "3D slosh tracks X/Z acceleration, vertical heave, wall conformance, spill, and foley":
    let mug = ceramicMugSpec(fillFraction = 0.80'f32, hot = true)
    let duration = Tick(48000 * 3) # 3.0 seconds

    # Realistic 6-DOF carry trajectory:
    # 0.0-0.4s: rest on table
    # 0.4-1.6s: brisk 3D acceleration in +X and +Z with vertical footstep heave
    # 1.6-2.4s: aggressive roll tilt (44 deg) triggering spill
    # 2.4-3.0s: level recovery and set-down
    let poseAt = proc(t: Tick): Pose {.closure.} =
      let s = float32(int64(t)) / 48000.0'f32
      var x = 0'f32
      var y = 0.74'f32
      var z = 0'f32
      var tiltZ = 0'f32
      if s > 0.4'f32 and s <= 1.6'f32:
        let u = (s - 0.4'f32) / 1.2'f32
        x = 0.55'f32 * (u * u * (3.0'f32 - 2.0'f32 * u))
        z = -0.35'f32 * (u * u * (3.0'f32 - 2.0'f32 * u))
        # Lift + footstep vertical heave oscillation (~2.2 Hz)
        y = 0.74'f32 + 0.14'f32 * sin(u * float32(PI)) + 0.018'f32 * sin(u * 6.0'f32 * float32(PI))
      elif s > 1.6'f32:
        x = 0.55'f32
        z = -0.35'f32
        y = 0.82'f32
        let u = clamp((s - 1.6'f32) / 0.8'f32, 0'f32, 1'f32)
        tiltZ = 0.76'f32 * sin(u * float32(PI))
      moveBy(x, y, z) * roll(radians(tiltZ))

    let track = recordContainerSlosh(mug, poseAt, duration, stepTicks = 480)
    check track.samples.len > 100

    # At rest (t = 0.1s), liquid is calm
    let restSample = sloshAt(track, Tick(4800))
    check abs(restSample.slopeX) < 1e-4'f32
    check abs(restSample.slopeZ) < 1e-4'f32
    check not restSample.spilling

    # Mid-acceleration (0.5s..1.5s): both X and Z slosh slopes and vertical heave ripple activate
    var maxSlopeX = 0'f32
    var maxSlopeZ = 0'f32
    var maxRipple = 0'f32
    var peakSample: SloshSample
    for ms in 45..155:
      let s = sloshAt(track, Tick(ms * 480))
      maxSlopeX = max(maxSlopeX, abs(s.slopeX))
      maxSlopeZ = max(maxSlopeZ, abs(s.slopeZ))
      maxRipple = max(maxRipple, abs(s.ripple))
      if s.waveEnergy > peakSample.waveEnergy:
        peakSample = s
    check maxSlopeX > 0.12'f32
    check maxSlopeZ > 0.08'f32
    check maxRipple > 0.0005'f32

    # Aggressive tilt window (1.6s..2.4s): detects spill
    var anySpill = false
    var spillSample: SloshSample
    for ms in 160..240:
      let s = sloshAt(track, Tick(ms * 480))
      if s.spilling:
        anySpill = true
        if s.spillRate > spillSample.spillRate:
          spillSample = s
    check anySpill
    check spillSample.spillRate > 0'f32

    # Conforming liquid mesh at peak spill: strictly inside tapered wall, zero gap, valid Mesh
    let liq = liquidMesh(mug, spillSample, radialRings = 14, angularSides = 40)
    liq.validate()
    for p in liq.vertices:
      check p.y >= mug.cavity.baseY - 1e-5'f32
      check p.y <= mug.cavity.rimY + 1e-5'f32
      let r = hypot(p.x, p.z)
      let rWall = mug.cavity.innerRadiusAt(p.y)
      check r <= rWall + 1e-5'f32

    let topOuterStart = 1 + (14 - 1) * 40
    for s in 0..<40:
      let p = liq.vertices[topOuterStart + s]
      let r = hypot(p.x, p.z)
      let rWall = mug.cavity.innerRadiusAt(p.y)
      check abs(r - rWall) < 1e-5'f32

    # Foley emission produces continuous slosh energy + splash & spill impacts
    var stage = soundStage(duration)
    addSloshFoley(stage, mug, track, poseAt)
    let cues = cueSheet(stage)
    check cues["controls"].hasKey("slosh.coffee")
    check cues["controls"]["slosh.coffee"].len > 100
    check cues["controls"].hasKey("spill_rate.coffee")
    var hasSplash = false
    var hasSpill = false
    for hit in cues["impacts"]:
      let id = hit["id"].getStr
      if id == "splash.coffee": hasSplash = true
      if id == "spill.coffee": hasSpill = true
    check hasSplash
    check hasSpill

  test "emitProp produces valid Sculpt meshes for mug, tumbler, and book":
    let mug = ceramicMugSpec()
    let glass = tumblerSpec()
    let book = hardcoverBookSpec()
    let clay = enamel(vec3(0.76, 0.68, 0.58), metal = 0.0, roughness = 0.28)
    let clearGlass = enamel(vec3(0.92, 0.96, 0.98), metal = 0.0, roughness = 0.04, refract = 0.94, ior = 1.52)
    let cloth = enamel(vec3(0.18, 0.24, 0.34), metal = 0.0, roughness = 0.75)

    var art = Sculpture(tick: Tick(0))
    let sample = SloshSample(slopeX: 0.35'f32, slopeZ: -0.20'f32, ripple: 0.0015'f32)
    art.emitProp(root(), mug, moveBy(-0.12'f32, 0'f32, 0'f32), clay, slosh = sample)
    art.emitProp(root(), glass, moveBy(0.12'f32, 0'f32, 0'f32), clearGlass, slosh = sample)
    art.emitProp(root(), book, moveBy(0'f32, 0'f32, -0.20'f32), cloth)

    # 3 pieces for mug (body, handle, liquid) + 2 for tumbler (body, liquid) + 1 for book (body)
    check art.pieces.len == 6
    for p in art.pieces:
      p.mesh.validate()
      check p.mesh.triangles.len >= 12

  test "measureOuterRadiusAtY and planGlassClink compute exact crystal-to-crystal contact":
    # Revolve a realistic stemmed wine glass (belly radius = 0.041 m at y = 0.165 m)
    let profile: seq[Profile] = @[
      (0.001'f32, 0.000'f32),
      (0.036'f32, 0.000'f32),
      (0.035'f32, 0.004'f32),
      (0.006'f32, 0.012'f32),
      (0.0045'f32, 0.068'f32),
      (0.005'f32, 0.105'f32),
      (0.018'f32, 0.118'f32),
      (0.035'f32, 0.140'f32),
      (0.041'f32, 0.165'f32),
      (0.038'f32, 0.195'f32),
      (0.032'f32, 0.225'f32),
      (0.030'f32, 0.225'f32),
      (0.036'f32, 0.195'f32),
      (0.039'f32, 0.165'f32),
      (0.016'f32, 0.120'f32),
      (0.001'f32, 0.112'f32),
    ]
    let glassA = revolve(profile, 48)
    let glassB = revolve(profile, 48)

    let meas = measureOuterRadiusAtY(glassA, 0.10'f32, 0.24'f32)
    check abs(meas.maxRadius - 0.041'f32) < 1e-4'f32
    check abs(meas.contactY - 0.165'f32) < 1e-4'f32

    let restA = vec3(-0.24'f32, 0.763'f32, 0.05'f32)
    let restB = vec3(0.24'f32, 0.763'f32, 0.05'f32)
    let clinkCenter = vec3(0.0'f32, 1.06'f32, 0.02'f32)

    # Full clink (lift = 1.0, clinkImpulse = 0.0): exact 1 mm crystal-to-crystal kiss
    let plan = planGlassClink(
      glassA, glassB, restA, restB, clinkCenter,
      lift = 1.0'f32, tiltRad = 0.105'f32, clinkImpulse = 0.0'f32,
      gripLocalY = 0.068'f32, contactGapM = 0.001'f32,
      bowlYMin = 0.10'f32, bowlYMax = 0.24'f32
    )
    check isFinite(plan.poseA) and isFinite(plan.poseB)
    check abs(plan.bowlGapM - 0.001'f32) < 0.002'f32

    # Independently verify brute-force world-space bowl-to-bowl minimum distance (zero interpenetration!)
    var bowlWorldA, bowlWorldB: seq[Vec3]
    for v in glassA.vertices:
      if v.y >= 0.10'f32 and v.y <= 0.24'f32:
        bowlWorldA.add apply(plan.poseA, v).rawVec3
    for v in glassB.vertices:
      if v.y >= 0.10'f32 and v.y <= 0.24'f32:
        bowlWorldB.add apply(plan.poseB, v).rawVec3

    var maxXA = -Inf.float32
    for a in bowlWorldA:
      if a[0] > maxXA: maxXA = a[0]
    var minXB = Inf.float32
    for b in bowlWorldB:
      if b[0] < minXB: minXB = b[0]
    check minXB - maxXA >= 0.0009'f32  # zero X-overlap / zero interpenetration

    var bruteMin = Inf.float32
    for a in bowlWorldA:
      for b in bowlWorldB:
        let d = length(b - a)
        if d < bruteMin: bruteMin = d
    check abs(bruteMin - plan.bowlGapM) < 1e-5'f32
    check bruteMin >= 0.0005'f32 and bruteMin <= 0.003'f32
    check length(plan.contactPoint - clinkCenter) < 0.005'f32

    # At rest (lift = 0.0), poses sit exactly on restA/restB and gripWorld matches stem height
    let atRest = planGlassClink(glassA, glassB, restA, restB, clinkCenter, lift = 0.0'f32)
    check length(atRest.poseA.translationPart - restA) < 1e-5'f32
    check length(atRest.poseB.translationPart - restB) < 1e-5'f32
    check length(atRest.gripWorldA - (restA + vec3(0'f32, 0.068'f32, 0'f32))) < 1e-5'f32
    check length(atRest.gripWorldB - (restB + vec3(0'f32, 0.068'f32, 0'f32))) < 1e-5'f32

    # Post-impact recoil separates the bowls symmetrically by ~6 mm at clinkImpulse = 1.0
    let recoiled = planGlassClink(glassA, glassB, restA, restB, clinkCenter, lift = 1.0'f32, clinkImpulse = 1.0'f32)
    check recoiled.bowlGapM > plan.bowlGapM + 0.005'f32
    check recoiled.bowlGapM < plan.bowlGapM + 0.007'f32

  test "wristPoseForPropGrip locks pinch point to gripWorld for left and right hands":
    let gripWorld = vec3(0.14'f32, 0.96'f32, -0.05'f32)
    let forearmDir = vec3(-0.65'f32, 0.35'f32, 0.67'f32)
    let palmHintDir = vec3(0.25'f32, 0.85'f32, -0.45'f32)
    let pinchLocal = vec3(-0.028'f32, 0.072'f32, 0.024'f32)

    for isLeft in [true, false]:
      let wrist = wristPoseForPropGrip(gripWorld, forearmDir, palmHintDir, pinchLocal, leftHand = isLeft)
      check isFinite(wrist)
      check inverse(wrist).issues.len == 0

      let mapped = apply(wrist, localPoint(pinchLocal[0], pinchLocal[1], pinchLocal[2])).rawVec3
      check length(mapped - gripWorld) < 1e-4'f32

      # Verify local +Y aligns with unit(forearmDir) and local +Z is orthogonal with positive dot to palmHintDir
      let origin = wrist.translationPart
      let yWorld = apply(wrist, localPoint(0'f32, 1'f32, 0'f32)).rawVec3 - origin
      let zWorld = apply(wrist, localPoint(0'f32, 0'f32, 1'f32)).rawVec3 - origin
      let xWorld = apply(wrist, localPoint(1'f32, 0'f32, 0'f32)).rawVec3 - origin
      check length(yWorld - unit(forearmDir)) < 1e-5'f32
      check abs(dot(yWorld, zWorld)) < 1e-5'f32
      check abs(dot(xWorld, yWorld)) < 1e-5'f32
      check abs(dot(xWorld, zWorld)) < 1e-5'f32
      check dot(zWorld, palmHintDir) > 0.0'f32
      let det = dot(cross(xWorld, yWorld), zWorld)
      if isLeft:
        check abs(det - 1.0'f32) < 1e-5'f32
      else:
        check abs(det + 1.0'f32) < 1e-5'f32
