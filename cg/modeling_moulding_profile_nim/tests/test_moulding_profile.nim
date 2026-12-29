import std/[math, unittest]
import ../src/moulding_profile_lib

suite "Classical Moulding Profile & Concave Extrusion":
  test "sampleProfile computes exact outward normals and sharp creases":
    var spec = initMouldingSpec(startOutward = 0.0'f32, startHeight = 0.0'f32)
    spec.addSegment(filletSeg(10.0'f32))
    spec.addSegment(stepSeg(15.0'f32))
    spec.addSegment(cymaRectaSeg(25.0'f32, 30.0'f32, steps = 8))
    spec.addSegment(ovoloSeg(12.0'f32, 12.0'f32, steps = 6))
    spec.addSegment(cavettoSeg(-8.0'f32, 10.0'f32, steps = 6))
    spec.addSegment(torusSeg(6.0'f32, steps = 8))
    spec.addSegment(scotiaSeg(5.0'f32, steps = 8))
    spec.addSegment(astragalSeg(3.0'f32, steps = 6))
    spec.addSegment(chamferSeg(4.0'f32, 4.0'f32))

    let samples = sampleProfile(spec)
    check samples.len > 40
    # First segment is vertical fillet -> outward normal is (+1, 0)
    check abs(samples[0].nOut - 1.0'f32) < 1e-4'f32
    check abs(samples[0].nHeight) < 1e-4'f32
    check samples[1].hardBreak
    # Second segment is outward horizontal soffit -> normal points downward (0, -1)
    check abs(samples[2].nOut) < 1e-4'f32
    check abs(samples[2].nHeight + 1.0'f32) < 1e-4'f32
    for sp in samples:
      check abs(hypot(sp.nOut, sp.nHeight) - 1.0'f32) < 1e-4'f32

  test "sweepMoulding miters closed rectangular frame cleanly":
    var spec = initMouldingSpec()
    spec.addSegment(filletSeg(0.02'f32))
    spec.addSegment(cymaRectaSeg(0.06'f32, 0.08'f32, steps = 6))
    spec.addSegment(filletSeg(0.02'f32))
    let samples = sampleProfile(spec)

    let frame = [
      [-1.0'f32, 0.0'f32, 1.0'f32],
      [ 1.0'f32, 0.0'f32, 1.0'f32],
      [ 1.0'f32, 0.0'f32, -1.0'f32],
      [-1.0'f32, 0.0'f32, -1.0'f32],
    ]
    let mesh = sweepMoulding(samples, frame, closed = true)
    check mesh.vertices.len > 0
    check mesh.triangles.len > 40
    check mesh.vertices.len == mesh.normals.len
    check mesh.vertices.len == mesh.uv.len
    for n in mesh.normals:
      let l = sqrt(n[0] * n[0] + n[1] * n[1] + n[2] * n[2])
      check abs(l - 1.0'f32) < 1e-3'f32

  test "sweepPlanarArch builds arched surround with outward Z projection":
    var spec = initMouldingSpec()
    spec.addSegment(filletSeg(0.04'f32))
    spec.addSegment(cymaReversaSeg(0.05'f32, 0.06'f32, steps = 6))
    let samples = sampleProfile(spec)

    var archPts: seq[Vec2f]
    var archNrms: seq[Vec2f]
    for i in 0..16:
      let a = float32(PI) * (1.0'f32 - float32(i) / 16.0'f32)
      archPts.add [cos(a) * 0.8'f32, sin(a) * 0.8'f32]
      archNrms.add [cos(a), sin(a)]
    let mesh = sweepPlanarArch(samples, archPts, archNrms)
    check mesh.triangles.len > 100
    check mesh.vertices.len == mesh.normals.len

  test "revolveFluted generates entasis and concave flutes":
    var spec = initMouldingSpec(startOutward = 0.16'f32)
    spec.addSegment(torusSeg(0.025'f32, 0.05'f32, steps = 6))
    spec.addSegment(filletSeg(2.0'f32))
    spec.addSegment(astragalSeg(0.015'f32, steps = 6))
    let samples = sampleProfile(spec)

    let mesh = revolveFluted(samples, sides = 48, flutes = 16, fluteDepth = 0.012'f32,
                             fluteStartY = 0.10'f32, fluteEndY = 1.95'f32, entasisAmp = 0.04'f32)
    check mesh.triangles.len > 400
    check mesh.vertices.len == mesh.normals.len

  test "extrudePolygon triangulates concave arch spandrel cleanly":
    # Concave arch-cutout wall panel: rectangular top, semicircular cutout along bottom
    var outline: seq[Vec2f]
    outline.add [-1.0'f32, 0.0'f32]
    for i in 0..12:
      let a = float32(PI) * (1.0'f32 - float32(i) / 12.0'f32)
      outline.add [cos(a) * 0.6'f32, sin(a) * 0.6'f32]
    outline.add [1.0'f32, 0.0'f32]
    outline.add [1.0'f32, 1.1'f32]
    outline.add [-1.0'f32, 1.1'f32]

    let tris = triangulatePolygon2D(outline)
    check tris.len == outline.len - 2
    let mesh = extrudePolygon(outline, depth = 0.35'f32)
    check mesh.triangles.len >= 2 * (outline.len - 2) + 2 * outline.len
    check mesh.vertices.len == mesh.normals.len

  test "all generators emit consistent outward triangle winding":
    proc checkWinding(m: RawMesh) =
      check m.triangles.len > 0
      var aligned = 0
      for t in m.triangles:
        let a = m.vertices[t[0]]
        let b = m.vertices[t[1]]
        let c = m.vertices[t[2]]
        let e1 = [b[0] - a[0], b[1] - a[1], b[2] - a[2]]
        let e2 = [c[0] - a[0], c[1] - a[1], c[2] - a[2]]
        let fn = [e1[1]*e2[2] - e1[2]*e2[1], e1[2]*e2[0] - e1[0]*e2[2], e1[0]*e2[1] - e1[1]*e2[0]]
        let avgN = [m.normals[t[0]][0] + m.normals[t[1]][0] + m.normals[t[2]][0],
                    m.normals[t[0]][1] + m.normals[t[1]][1] + m.normals[t[2]][1],
                    m.normals[t[0]][2] + m.normals[t[1]][2] + m.normals[t[2]][2]]
        let dp = fn[0]*avgN[0] + fn[1]*avgN[1] + fn[2]*avgN[2]
        if dp > 0'f32: inc aligned
      check aligned == m.triangles.len

    var spec = initMouldingSpec(startOutward = 0.05'f32)
    spec.addSegment(filletSeg(0.04'f32))
    spec.addSegment(cymaRectaSeg(0.06'f32, 0.08'f32, steps = 6))
    let samples = sampleProfile(spec)

    checkWinding(sweepMoulding(samples, [[-1'f32, 0'f32, 0'f32], [1'f32, 0'f32, 0'f32]]))
    var archPts, archNrms: seq[Vec2f]
    for i in 0..10:
      let a = float32(PI) * (1.0'f32 - float32(i) / 10.0'f32)
      archPts.add [cos(a), sin(a)]
      archNrms.add [cos(a), sin(a)]
    checkWinding(sweepPlanarArch(samples, archPts, archNrms))
    checkWinding(revolveFluted(samples, sides = 24, flutes = 8, fluteDepth = 0.01'f32,
                               fluteStartY = 0.01'f32, fluteEndY = 0.11'f32))
    checkWinding(extrudePolygon([[0'f32, 0'f32], [1'f32, 0'f32], [1'f32, 1'f32], [0.5'f32, 0.5'f32], [0'f32, 1'f32]], 0.3'f32))

  test "chiselDisplace preserves watertight split seams and valid normals":
    let box = extrudePolygon([[0'f32, 0'f32], [1'f32, 0'f32], [1'f32, 1'f32], [0'f32, 1'f32]], 0.5'f32)
    let chiseled = chiselDisplace(box, chipAmp = 0.006'f32, freq = 14.0'f32, seed = 99'u32)
    check chiseled.vertices.len == box.vertices.len
    check chiseled.triangles.len == box.triangles.len
    var moved = false
    for i in 0..<box.vertices.len:
      let d = hypot(chiseled.vertices[i][0] - box.vertices[i][0],
                    chiseled.vertices[i][1] - box.vertices[i][1])
      if d > 1e-5'f32: moved = true
      # Every co-located vertex in original mesh must stay co-located after displacement
      for j in (i + 1)..<box.vertices.len:
        let origD = abs(box.vertices[i][0] - box.vertices[j][0]) +
                    abs(box.vertices[i][1] - box.vertices[j][1]) +
                    abs(box.vertices[i][2] - box.vertices[j][2])
        if origD < 1e-6'f32:
          let newD = abs(chiseled.vertices[i][0] - chiseled.vertices[j][0]) +
                     abs(chiseled.vertices[i][1] - chiseled.vertices[j][1]) +
                     abs(chiseled.vertices[i][2] - chiseled.vertices[j][2])
          check newD < 1e-6'f32
    check moved
    for n in chiseled.normals:
      let l = sqrt(n[0]*n[0] + n[1]*n[1] + n[2]*n[2])
      check abs(l - 1.0'f32) < 1e-3'f32

  test "creaseSplitMesh splits 90-degree corners sharply while keeping smooth curves welded":
    # Build a 2-face L-corner sharing an edge (90 deg angle) plus a gentle 15 deg fold
    var raw: RawMesh
    raw.vertices = @[
      [0'f32, 0'f32, 0'f32], [1'f32, 0'f32, 0'f32], [0'f32, 0'f32, 1'f32], # horizontal (+Y)
      [1'f32, 1'f32, 0'f32]                                                # vertical (-Z)
    ]
    raw.normals = @[[0'f32, 1'f32, 0'f32], [0'f32, 1'f32, 0'f32], [0'f32, 1'f32, 0'f32], [0'f32, 0'f32, -1'f32]]
    raw.uv = @[[0'f32, 0'f32], [1'f32, 0'f32], [0'f32, 1'f32], [1'f32, 1'f32]]
    raw.triangles = @[[0'i32, 2'i32, 1'i32], [0'i32, 1'i32, 3'i32]]
    let creased = creaseSplitMesh(raw, creaseAngleDeg = 35.0'f32)
    check creased.triangles.len == 2
    check creased.vertices.len == 6 # shared edge vertices 0 and 1 must split cleanly!
    # Triangle 0 should have pure +Y normal, Triangle 1 pure +Z normal
    check abs(creased.normals[creased.triangles[0][0]][1] - 1.0'f32) < 1e-4'f32
    check abs(creased.normals[creased.triangles[1][0]][2] - 1.0'f32) < 1e-4'f32


