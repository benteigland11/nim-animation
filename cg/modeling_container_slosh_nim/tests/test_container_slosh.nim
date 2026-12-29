import std/[unittest, math]
import container_slosh_lib

proc makeTaperedVessel(): CavityProfile =
  initCavityProfile([
    CavityStation(y: 0.000'f32, innerR: 0.000'f32, outerR: 0.028'f32),
    CavityStation(y: 0.010'f32, innerR: 0.026'f32, outerR: 0.030'f32),
    CavityStation(y: 0.045'f32, innerR: 0.032'f32, outerR: 0.036'f32),
    CavityStation(y: 0.090'f32, innerR: 0.038'f32, outerR: 0.042'f32)
  ], baseY = 0.010'f32, rimY = 0.090'f32)

suite "container_slosh_lib":
  test "cavity radius interpolation and bounds validation":
    let c = makeTaperedVessel()
    check abs(c.innerRadiusAt(0.010'f32) - 0.026'f32) < 1e-5'f32
    check abs(c.innerRadiusAt(0.090'f32) - 0.038'f32) < 1e-5'f32
    check abs(c.innerRadiusAt(0.0675'f32) - 0.035'f32) < 1e-4'f32
    check abs(c.outerRadiusAt(0.090'f32) - 0.042'f32) < 1e-5'f32
    expect ValueError:
      discard initCavityProfile([CavityStation(y: 0'f32, innerR: 0.02'f32, outerR: 0.03'f32)])
    expect ValueError:
      discard initCavityProfile([
        CavityStation(y: 0.05'f32, innerR: 0.02'f32, outerR: 0.03'f32),
        CavityStation(y: 0.01'f32, innerR: 0.02'f32, outerR: 0.03'f32)
      ])

  test "liquid remains calm at rest under upright gravity":
    let c = makeTaperedVessel()
    let p = initSloshParams(fillY = 0.068'f32)
    var st: SloshState
    var sample: SloshSample
    for _ in 0..<50:
      sample = stepSlosh(st, c, p, [0'f32, -9.81'f32, 0'f32], 0.01'f32)
    check abs(sample.slopeX) < 1e-5'f32
    check abs(sample.slopeZ) < 1e-5'f32
    check abs(sample.ripple) < 1e-5'f32
    check not sample.spilling
    check sample.spillRate == 0'f32
    check sample.waveEnergy < 1e-6'f32

  test "3D acceleration drives X and Z slosh slopes and damps out":
    let c = makeTaperedVessel()
    let p = initSloshParams(fillY = 0.068'f32, damping = 0.14'f32)
    var st: SloshState
    # Accelerate in +X and -Z -> gLocal = [-aX, -g, +aZ]
    var peakX = 0'f32
    var peakZ = 0'f32
    var peakEnergy = 0'f32
    for _ in 0..<30:
      let s = stepSlosh(st, c, p, [-3.5'f32, -9.81'f32, 2.2'f32], 0.01'f32)
      if abs(s.slopeX) > abs(peakX): peakX = s.slopeX
      if abs(s.slopeZ) > abs(peakZ): peakZ = s.slopeZ
      if s.waveEnergy > peakEnergy: peakEnergy = s.waveEnergy
    # Liquid piles up toward -X (negative slopeX) and +Z (positive slopeZ)
    check peakX < -0.25'f32
    check peakZ > 0.15'f32
    check peakEnergy > 1e-3'f32

    # Return to rest and verify damping decays wave energy
    var finalSample: SloshSample
    for _ in 0..<250:
      finalSample = stepSlosh(st, c, p, [0'f32, -9.81'f32, 0'f32], 0.01'f32)
    check finalSample.waveEnergy < peakEnergy * 0.05'f32

  test "vertical heave and impulse excite concentric ripple":
    let c = makeTaperedVessel()
    let p = initSloshParams(fillY = 0.068'f32)
    var st: SloshState
    discard stepSlosh(st, c, p, [0'f32, -9.81'f32, 0'f32], 0.01'f32)
    var maxRipple = 0'f32
    for i in 0..<40:
      let gY = if i < 6: -14.5'f32 else: -9.81'f32
      let imp = if i == 0: 0.45'f32 else: 0'f32
      let s = stepSlosh(st, c, p, [0'f32, gY, 0'f32], 0.008'f32, verticalImpulse = imp)
      maxRipple = max(maxRipple, abs(s.ripple))
    check maxRipple > 0.0005'f32

  test "aggressive tilt triggers spill detection":
    let c = makeTaperedVessel()
    let p = initSloshParams(fillY = 0.078'f32, damping = 0.10'f32)
    var st: SloshState
    var spilled = false
    var maxRate = 0'f32
    # 45 degree tilt toward -X: gLocal = [-g*sin(45), -g*cos(45), 0]
    let gTilt = [-6.94'f32, -6.94'f32, 0'f32]
    for _ in 0..<40:
      let s = stepSlosh(st, c, p, gTilt, 0.01'f32)
      if s.spilling:
        spilled = true
        maxRate = max(maxRate, s.spillRate)
    check spilled
    check maxRate > 0'f32

  test "conforming liquid mesh strictly obeys tapered inner wall and rim clamp":
    let c = makeTaperedVessel()
    let p = initSloshParams(fillY = 0.075'f32, meniscusM = 0.0025'f32)
    let sample = SloshSample(
      slopeX: 0.95'f32,
      slopeZ: -0.65'f32,
      ripple: 0.003'f32,
      peakWallY: 0.11'f32,
      spillRate: 0.2'f32,
      spillAngleRad: -0.6'f32,
      waveEnergy: 0.1'f32,
      spilling: true
    )
    let mesh = buildConformingLiquidMesh(c, p, sample, radialRings = 12, angularSides = 36)
    check mesh.vertices.len > 100
    check mesh.normals.len == mesh.vertices.len
    check mesh.uvs.len == mesh.vertices.len
    check mesh.triangles.len > 100

    # Every vertex must lie strictly within [baseY, rimY] and <= innerRadiusAt(y)
    for i, v in mesh.vertices:
      check v[1] >= c.baseY - 1e-6'f32
      check v[1] <= c.rimY + 1e-6'f32
      let r = hypot(v[0], v[2])
      let rLimit = c.innerRadiusAt(v[1])
      check r <= rLimit + 1e-5'f32
      let n = mesh.normals[i]
      let nLen = sqrt(n[0] * n[0] + n[1] * n[1] + n[2] * n[2])
      check abs(nLen - 1'f32) < 1e-3'f32

    # Outer ring of top surface must conform tightly with zero gap to innerRadiusAt(y)
    let topOuterStart = 1 + (12 - 1) * 36
    for s in 0..<36:
      let v = mesh.vertices[topOuterStart + s]
      let r = hypot(v[0], v[2])
      let expectedR = c.innerRadiusAt(v[1])
      check abs(r - expectedR) < 1e-5'f32
