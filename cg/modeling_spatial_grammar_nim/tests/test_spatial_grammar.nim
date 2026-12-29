import std/[math, unittest]
import spatial_grammar_lib

suite "spatial_grammar_lib":
  test "face frames are right-handed and match dimensions":
    let b = makeBox([1'f32, 2'f32, 3'f32], [4'f32, 6'f32, 8'f32], "hull")
    for face in FaceDir:
      let f = faceFrame(b, face)
      let c = vCross(f.tangentU, f.tangentV)
      check abs(vDot(c, f.normal) - 1'f32) < 1e-5'f32
      check abs(vLen(f.normal) - 1'f32) < 1e-5'f32
    let fz = faceFrame(b, facePosZ)
    check abs(fz.center[2] - 7'f32) < 1e-5'f32
    check abs(fz.width - 4'f32) < 1e-5'f32
    check abs(fz.height - 6'f32) < 1e-5'f32

  test "attachOn places flush, respects alignment, inset and fitTolerance":
    let host = originBox([2'f32, 1'f32, 1'f32], "base")
    let topCap = attachOn(host, facePosY, [0.5'f32, 0.2'f32, 0.4'f32],
                          alignU = 1'f32, alignV = -1'f32, fitTolerance = 0.01'f32)
    check abs(boxMin(topCap)[1] - (0.5'f32 + 0.01'f32)) < 1e-5'f32
    check abs(boxMax(topCap)[0] - 1'f32) < 1e-5'f32
    check abs(boxMax(topCap)[2] - 0.5'f32) < 1e-5'f32

    let recessed = attachOn(host, facePosZ, [0.8'f32, 0.4'f32, 0.1'f32], inset = 0.03'f32)
    check abs(boxMin(recessed)[2] - (0.5'f32 - 0.03'f32)) < 1e-5'f32

  test "hingedAttachment computes non-overlapping child and shared-edge pivot":
    let core = originBox([0.6'f32, 0.4'f32, 0.5'f32], "core")
    let (wing, pivot, axis) = hingedAttachment(core, facePosX, facePosY,
                                               [0.12'f32, 0.4'f32, 0.5'f32], gap = 0.01'f32)
    check checkClearance([core, wing], minGap = 0.005'f32).len == 0
    check abs(pivot[0] - 0.305'f32) < 1e-5'f32
    check abs(pivot[1] - 0.2'f32) < 1e-5'f32
    check abs(abs(axis[2]) - 1'f32) < 1e-5'f32

  test "splitAxis, repeatAxis, gridFace, frameFace and edgeFasteners":
    let wall = originBox([3'f32, 2'f32, 0.2'f32], "panel")
    let cols = splitAxis(wall, axisX, [1'f32, 2'f32, 1'f32], gap = 0.02'f32)
    check cols.len == 3
    check checkClearance(cols, minGap = 0.01'f32).len == 0
    check abs(cols[1].size[0] - cols[0].size[0] * 2'f32) < 1e-4'f32

    let bays = repeatAxis(wall, axisY, 4, gap = 0.01'f32)
    check bays.len == 4
    check checkClearance(bays).len == 0

    let cells = gridFace(wall, facePosZ, cols = 3, rows = 2, depth = 0.04'f32,
                         gapU = 0.02'f32, gapV = 0.02'f32, marginU = 0.05'f32, marginV = 0.05'f32)
    check cells.len == 6
    check checkClearance(cells).len == 0

    let frame = frameFace(wall, facePosZ, border = 0.1'f32, depth = 0.05'f32)
    check checkClearance(frame.rails).len == 0
    check abs(frame.opening.size[0] - 2.8'f32) < 1e-4'f32
    check abs(frame.opening.size[1] - 1.8'f32) < 1e-4'f32

    let bolts = edgeFasteners(wall, facePosZ, insetFromEdge = 0.05'f32, pitch = 0.5'f32)
    check bolts.len >= 8
    for s in bolts:
      check abs(s.pos[2] - 0.1'f32) < 1e-5'f32

  test "rig envelopes and actuator struts derive cleanly from parts and hinges":
    let parts = [
      RigPartInput(name: "core", center: [0'f32, 0.5'f32, 0'f32], size: [0.6'f32, 0.5'f32, 0.6'f32], mass: 0'f32),
      RigPartInput(name: "arm", center: [0.6'f32, 0.5'f32, 0'f32], size: [0.56'f32, 0.3'f32, 0.3'f32], mass: 12'f32)
    ]
    let joints = [
      RigJointInput(support: "core", load: "arm", point: [0.31'f32, 0.5'f32, 0'f32], axis: [0'f32, 0'f32, 1'f32])
    ]
    let (envs, struts) = buildRigEnvelopes(parts, joints)
    check envs.len == 2
    check struts.len == 1
    check facePosX in envs[0].blockedFaces
    check faceNegX in envs[1].blockedFaces
    check struts[0].restLength > 0.05'f32
    check struts[0].rodRadius > 0'f32

  test "buildBeveledBox produces valid outward-facing closed mesh":
    let b = originBox([0.5'f32, 0.3'f32, 0.2'f32], "plate")
    let mesh = buildBeveledBox(b, bevel = 0.02'f32)
    check mesh.vertices.len == mesh.normals.len
    check mesh.vertices.len == mesh.uv.len
    check mesh.triangles.len == 44 # 6*2 + 12*2 + 8*1
    for t in mesh.triangles:
      let p0 = mesh.vertices[t[0]]
      let p1 = mesh.vertices[t[1]]
      let p2 = mesh.vertices[t[2]]
      let n = vCross(vSub(p1, p0), vSub(p2, p0))
      check vLen(n) > 1e-8'f32
      check vDot(vUnit(n), mesh.normals[t[0]]) > 0.99'f32

  test "buildTaperedHull, buildLoftedHull, buildLouvreBank and buildRigHoses":
    let b = originBox([0.6'f32, 0.4'f32, 0.5'f32], "cowling")
    let tapered = buildTaperedHull(b, facePosY, scaleU = 0.7'f32, scaleV = 0.75'f32, shiftV = -0.2'f32, bevel = 0.01'f32)
    check tapered.triangles.len > 20
    for t in tapered.triangles:
      let p0 = tapered.vertices[t[0]]
      let p1 = tapered.vertices[t[1]]
      let p2 = tapered.vertices[t[2]]
      let n = vCross(vSub(p1, p0), vSub(p2, p0))
      check vLen(n) > 1e-8'f32
      check vDot(vUnit(n), tapered.normals[t[0]]) > 0.99'f32

    let lofted = buildLoftedHull(b, facePosZ, armorStations(0.72'f32, 0.2'f32, 0.35'f32), sides = 16)
    check lofted.triangles.len == 16 * 3 * 2 + 16 * 2
    for t in lofted.triangles:
      let p0 = lofted.vertices[t[0]]
      let p1 = lofted.vertices[t[1]]
      let p2 = lofted.vertices[t[2]]
      let n = vCross(vSub(p1, p0), vSub(p2, p0))
      check vLen(n) > 1e-8'f32
      check vDot(vUnit(n), lofted.normals[t[0]]) > 0.98'f32

    let louvres = buildLouvreBank(b, facePosZ, count = 5, slatDepth = 0.02'f32, tiltDeg = 30'f32)
    check louvres.len == 5
    let slabMesh = buildOrientedSlabMesh(louvres[0], bevel = 0.0008'f32)
    check slabMesh.triangles.len == 44

    let parts = [
      RigPartInput(name: "core", center: [0'f32, 0.5'f32, 0'f32], size: [0.6'f32, 0.5'f32, 0.6'f32], mass: 0'f32),
      RigPartInput(name: "arm", center: [0.6'f32, 0.5'f32, 0'f32], size: [0.56'f32, 0.3'f32, 0.3'f32], mass: 12'f32)
    ]
    let joints = [
      RigJointInput(support: "core", load: "arm", point: [0.31'f32, 0.5'f32, 0'f32], axis: [0'f32, 0'f32, 1'f32])
    ]
    let hoses = buildRigHoses(parts, joints)
    check hoses.len == 1
    check hoses[0].stockLength > 0.1'f32
    check hoses[0].hoseRadius > 0.003'f32

  test "invalid dimensions raise ValueError":
    expect(ValueError):
      discard originBox([0'f32, 1'f32, 1'f32])
    expect(ValueError):
      discard splitAxis(originBox([1'f32, 1'f32, 1'f32]), axisX, [1'f32, 1'f32], gap = 2'f32)
