import std/[math, unittest]
import ../src/ornament_layout_lib

suite "Architectural Ornament Layout & Clipped Masonry Solver":
  test "computeLineFrames generates right-handed evenly spaced frames":
    let frames = computeLineFrames([-2.0'f32, 1.0'f32, 0.0'f32], [2.0'f32, 1.0'f32, 0.0'f32], pitch = 0.5'f32)
    check frames.len == 8
    check abs(frames[0].pos[0] + 1.75'f32) < 1e-4'f32
    check abs(frames[^1].pos[0] - 1.75'f32) < 1e-4'f32
    for f in frames:
      check abs(f.normal[2] - 1.0'f32) < 1e-4'f32
      check abs(f.tangent[0] - 1.0'f32) < 1e-4'f32

  test "computeRingFrames distributes outward radial frames evenly":
    let ring = computeRingFrames(radius = 0.5'f32, count = 12, yOffset = 1.2'f32)
    check ring.len == 12
    for f in ring:
      check abs(hypot(f.pos[0], f.pos[2]) - 0.5'f32) < 1e-4'f32
      check abs(f.pos[1] - 1.2'f32) < 1e-4'f32

  test "computePlanarCurveFrames interpolates arc-length-uniform arch frames":
    var pts, nrms: seq[Vec2f]
    for i in 0..20:
      let a = float32(PI) * (1.0'f32 - float32(i) / 20.0'f32)
      pts.add [cos(a), sin(a)]
      nrms.add [cos(a), sin(a)]
    let frames = computePlanarCurveFrames(pts, nrms, count = 11)
    check frames.len == 11
    # Middle frame sits right at crown (0, 1) with normal (0, 1, 0)
    check abs(frames[5].pos[0]) < 0.02'f32
    check abs(frames[5].pos[1] - 1.0'f32) < 0.02'f32
    check abs(frames[5].angleRad) < 0.05'f32

  test "computeMasonryLayout clips cleanly around multiple rectangular and arched openings":
    let openings = [
      WallOpening(kind: woSemicircularArch, centerX: 0.0'f32, sillY: 0.0'f32, springY: 2.2'f32, width: 1.4'f32, archRise: 0.65'f32),
      WallOpening(kind: woPointedArch, centerX: -2.4'f32, sillY: 0.8'f32, springY: 2.1'f32, width: 1.1'f32, archRise: 0.55'f32),
      WallOpening(kind: woRect, centerX: 2.4'f32, sillY: 0.8'f32, springY: 2.4'f32, width: 1.1'f32, archRise: 0.0'f32)
    ]
    let blocks = computeMasonryLayout(wallW = 8.0'f32, wallH = 3.6'f32, courseH = 0.36'f32,
                                      blockW = 0.68'f32, mortarGap = 0.012'f32, openings = openings, seed = 42'u32)
    check blocks.len > 60
    # Verify NO block center falls inside the rectangular doorway void
    for b in blocks:
      if b.centerY < 2.0'f32:
        check abs(b.centerX) > 0.68'f32
      check b.width > 0.05'f32 and b.height > 0.05'f32

  test "computeGroinVaultRibs produces 6 intersecting ribs meeting cleanly at the crown":
    let ribs = computeGroinVaultRibs(spanX = 4.0'f32, spanZ = 3.2'f32, rise = 1.6'f32, pointed = false, steps = 20)
    check ribs.len == 6
    # Diagonal ribs meet at exact apex (0, rise, 0) with downward soffit normal (0, -1, 0)
    check ribs[0].kind == rkDiagonal
    let mid = ribs[0].pts[10]
    check abs(mid[0]) < 1e-4'f32 and abs(mid[2]) < 1e-4'f32
    check abs(mid[1] - 1.6'f32) < 1e-4'f32
    check ribs[0].normals[10][1] < -0.95'f32

  test "computeDomeRibMeridians produces inward-facing cupola meridians stopping at oculus":
    let ribs = computeDomeRibMeridians(radius = 3.0'f32, rise = 2.4'f32, oculusRadius = 0.6'f32, numRibs = 12, steps = 16)
    check ribs.len == 12
    for r in ribs:
      check r.kind == rkMeridian
      check r.pts.len == 17
      # Base sits at radius 3.0, y = 0; top sits at oculus radius 0.6
      check abs(hypot(r.pts[0][0], r.pts[0][2]) - 3.0'f32) < 1e-3'f32
      check abs(hypot(r.pts[^1][0], r.pts[^1][2]) - 0.6'f32) < 1e-2'f32
      # Inward normal points opposite radial direction
      check r.pts[0][0] * r.normals[0][0] + r.pts[0][2] * r.normals[0][2] < 0.0'f32

  test "computeBalustradeLayout inserts intermediate newels and fills bays with balusters":
    let layout = computeBalustradeLayout([-2.5'f32, 0'f32, 0'f32], [2.5'f32, 0'f32, 0'f32],
                                         balusterPitch = 0.22'f32, newelWidth = 0.20'f32, maxSpanBetweenNewels = 2.6'f32)
    check layout.bayCount == 2
    check layout.newelFrames.len == 3
    check layout.balusterFrames.len >= 18
    for bf in layout.balusterFrames:
      check abs(bf.normal[2] - 1.0'f32) < 1e-4'f32
