## Unit tests for surface-grounded hand projection and tabletop seating (`sculpt/handrig`).
import std/[math, unittest]
import sculpt/handrig

suite "handrig surface grounding":
  test "seatHandOnPlane lifts downward-curled castHand cleanly onto tabletop with zero NaNs":
    var p = defaultHumanHandPose()
    p.wrist = joint(12'f32, 0'f32, 0'f32)
    p.thumbMeta = joint(26'f32, 16'f32, 52'f32)
    p.thumbProx = joint(24'f32)
    p.thumbDist = joint(22'f32)
    p.indexProx = joint(34'f32, -4'f32)
    p.indexMid = joint(44'f32)
    p.indexDist = joint(28'f32)
    p.middleProx = joint(38'f32, 0'f32)
    p.middleMid = joint(48'f32)
    p.middleDist = joint(30'f32)
    p.ringProx = joint(40'f32, 3'f32)
    p.ringMid = joint(46'f32)
    p.ringDist = joint(28'f32)
    p.pinkyProx = joint(38'f32, 5'f32)
    p.pinkyMid = joint(42'f32)
    p.pinkyDist = joint(24'f32)

    var hand = castHand(p, levels = 1)
    let planeY = 0.763'f32

    # Orient hand palm-down (local +Y forward along -Z, local +Z palm facing -Y)
    # and position it so lowest fingertips sit ~3 cm below planeY.
    let baseRot = pitch(radians(Turn * 0.25'f32))
    var rawMinY = Inf.float32
    for v in hand.flesh.vertices:
      let wy = apply(baseRot, v).rawVec3[1]
      if wy < rawMinY: rawMinY = wy

    let initialWristY = (planeY - 0.030'f32) - rawMinY
    var mountPose = moveBy(0.12'f32, initialWristY, -0.08'f32) * baseRot

    # Confirm initial penetration is ~3 cm below tabletop
    var beforeMinY = Inf.float32
    for v in hand.flesh.vertices:
      let wy = apply(mountPose, v).rawVec3[1]
      if wy < beforeMinY: beforeMinY = wy
    check beforeMinY < planeY - 0.025'f32

    seatHandOnPlane(hand, mountPose, planeY = planeY, clearanceM = 0.002'f32, maxLiftM = 0.045'f32)

    # Whole hand should have lifted smoothly onto the tabletop
    check mountPose.translationPart[1] > initialWristY + 0.025'f32
    check isFinite(mountPose)

    # Every vertex (flesh AND integrated keratin nails) must sit >= planeY + 0.0019 with zero NaNs
    var afterMinY = Inf.float32
    var nailMinY = Inf.float32
    var nailCount = 0
    for i, v in hand.flesh.vertices:
      check isFinite(v)
      check isFinite(hand.flesh.normals[i])
      check abs(length(hand.flesh.normals[i]) - 1.0'f32) < 1e-4'f32
      let w = apply(mountPose, v).rawVec3
      check isFinite(w)
      if w[1] < afterMinY: afterMinY = w[1]
      if i < hand.flesh.varying.len and hand.flesh.varying[i][2] > 0.3'f32:
        inc nailCount
        if w[1] < nailMinY: nailMinY = w[1]

    check afterMinY >= planeY + 0.0019'f32
    check nailCount > 0
    check nailMinY >= planeY + 0.0019'f32
    hand.flesh.validate()

  test "seatHandOnPlane engages C1 projectAbovePlane when penetration exceeds maxLiftM (both hands)":
    var p = defaultHumanHandPose()
    p.indexProx = joint(48'f32)
    p.indexMid = joint(54'f32)
    p.middleProx = joint(50'f32)
    p.middleMid = joint(56'f32)

    let planeY = 0.763'f32
    for mirrorX in [1.0'f32, -1.0'f32]:
      var hand = castHand(p, levels = 1)
      let baseRot = pitch(radians(Turn * 0.25'f32)) * stretch(mirrorX, 1.0'f32, 1.0'f32)
      var rawMinY = Inf.float32
      for v in hand.flesh.vertices:
        let wy = apply(baseRot, v).rawVec3[1]
        if wy < rawMinY: rawMinY = wy

      # Place 5.5 cm below tabletop with maxLiftM = 0.025 so 3.2 cm must be cleanly projected
      let initialWristY = (planeY - 0.055'f32) - rawMinY
      var mountPose = moveBy(-0.15'f32 * mirrorX, initialWristY, 0.05'f32) * baseRot

      seatHandOnPlane(hand, mountPose, planeY = planeY, clearanceM = 0.002'f32, maxLiftM = 0.025'f32)
      check abs((mountPose.translationPart[1] - initialWristY) - 0.025'f32) < 1e-5'f32

      var minY = Inf.float32
      for i, v in hand.flesh.vertices:
        check isFinite(v)
        check isFinite(hand.flesh.normals[i])
        check abs(length(hand.flesh.normals[i]) - 1.0'f32) < 1e-4'f32
        let wy = apply(mountPose, v).rawVec3[1]
        if wy < minY: minY = wy
      check minY >= planeY + 0.0019'f32

  test "projectAbovePlane leaves high vertices untouched and rejects invalid inputs":
    var sphere = ball(0.04'f32, 20, 14)
    let pose = moveBy(0.0'f32, 0.78'f32, 0.0'f32)  # spans [0.74, 0.82]
    let planeY = 0.763'f32
    let clearance = 0.002'f32
    let band = 0.014'f32
    var highIdx = -1
    var highOrigY = 0.0'f32
    for i, v in sphere.vertices:
      let wy = apply(pose, v).rawVec3[1]
      if wy > planeY + clearance + band + 0.01'f32:
        highIdx = i
        highOrigY = wy
        break
    check highIdx >= 0

    projectAbovePlane(sphere, pose, planeY = planeY, clearanceM = clearance, blendBandM = band)
    var minY = Inf.float32
    for i, v in sphere.vertices:
      check isFinite(v)
      check isFinite(sphere.normals[i])
      let wy = apply(pose, v).rawVec3[1]
      if wy < minY: minY = wy
    check minY >= planeY + clearance - 1e-5'f32
    check abs(apply(pose, sphere.vertices[highIdx]).rawVec3[1] - highOrigY) < 1e-6'f32

    expect ValueError:
      projectAbovePlane(sphere, pose, planeY = NaN.float32)
    expect ValueError:
      projectAbovePlane(sphere, pose, planeY = 0.0'f32, blendBandM = -0.01'f32)
