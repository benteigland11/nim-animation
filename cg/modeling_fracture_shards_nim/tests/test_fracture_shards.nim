import std/[math, tables, unittest]
import fracture_shards_lib

func quantKey(v: Vec3f): (int32, int32, int32) =
  (int32(round(v[0] * 100000'f32)),
   int32(round(v[1] * 100000'f32)),
   int32(round(v[2] * 100000'f32)))

suite "fracture_shards_lib":
  test "fractureBox produces non-overlapping shards with guaranteed seamGap and accurate mass":
    let spec = defaultFractureSpec(
      center = [0'f32, 1.2'f32, 0'f32],
      size = [2.4'f32, 2.0'f32, 0.24'f32],
      cols = 6, rows = 5, depthLayers = 1,
      impactPoint = [0.1'f32, 1.1'f32, 0.12'f32],
      jitter = 0.32'f32,
      seamGap = 0.005'f32,
      densityKgM3 = 2400'f32,
      seed = 42'u32
    )
    let shards = fractureBox(spec, namePrefix = "brick")
    check shards.len == 30
    check checkShardClearances(shards, minGap = spec.seamGap * 0.99'f32) == 0

    var totalMass = 0'f32
    var perimCount = 0
    var interiorCount = 0
    for s in shards:
      let vol = s.size[0] * s.size[1] * s.size[2]
      check abs(s.mass - vol * spec.densityKgM3) < 1e-3'f32
      check s.mass > 0'f32
      totalMass += s.mass
      if s.isPerimeter: inc perimCount
      else: inc interiorCount

    let fullBoxMass = spec.size[0] * spec.size[1] * spec.size[2] * spec.densityKgM3
    # Seam gaps remove only a tiny percentage of volume (~1-3%).
    check totalMass > fullBoxMass * 0.94'f32
    check totalMass <= fullBoxMass + 1e-2'f32
    check perimCount == 18
    check interiorCount == 12

  test "shards near impactPoint are finer than distant shards and outerFaces are exact":
    let spec = defaultFractureSpec(
      center = [0'f32, 1.0'f32, 0'f32],
      size = [3.0'f32, 2.0'f32, 0.30'f32],
      cols = 7, rows = 5, depthLayers = 2,
      impactPoint = [0'f32, 1.0'f32, 0.15'f32],
      jitter = 0.25'f32,
      seamGap = 0.004'f32,
      seed = 99'u32
    )
    let shards = fractureBox(spec)
    check shards.len == 70
    check checkShardClearances(shards, minGap = spec.seamGap * 0.99'f32) == 0

    var nearVolSum = 0'f32; var nearCnt = 0
    var farVolSum = 0'f32; var farCnt = 0
    var hasInnerOnly = false
    for s in shards:
      let vol = s.size[0] * s.size[1] * s.size[2]
      if s.distToImpact < 0.65'f32:
        nearVolSum += vol; inc nearCnt
      elif s.distToImpact > 1.25'f32:
        farVolSum += vol; inc farCnt
      if not s.isPerimeter and not s.outerFaces[FacePosX] and not s.outerFaces[FaceNegX]:
        hasInnerOnly = true
    check nearCnt > 0 and farCnt > 0
    check (nearVolSum / float32(nearCnt)) < (farVolSum / float32(farCnt))
    check hasInnerOnly

  test "buildShardMesh produces watertight manifold with strictly outward normals and interior flags":
    let spec = defaultFractureSpec(cols = 4, rows = 4, depthLayers = 1, seed = 7'u32)
    let shards = fractureBox(spec)
    # Test both an interior shard (2 outer faces, 4 fractured faces) and a corner shard (4 outer, 2 fractured),
    # including aggressive chipAmp > bevel so bevel strips are verified strictly outward-facing.
    for idx in [0, 5, 10, 15]:
      let s = shards[idx]
      let mesh = buildShardMesh(s, bevel = 0.004'f32, chipAmp = 0.018'f32)
      check mesh.triangles.len == 192
      check mesh.isInterior.len == mesh.triangles.len
      check mesh.vertices.len == mesh.triangles.len * 3
      check mesh.normals.len == mesh.vertices.len

      # Check watertightness: every directed edge (a -> b) must be paired with exactly one (b -> a).
      var dirEdges = initTable[((int32, int32, int32), (int32, int32, int32)), int]()
      var signedVol = 0'f64
      var interiorTris = 0
      var outerTris = 0
      for ti, tri in mesh.triangles:
        let p0 = mesh.vertices[tri[0]]
        let p1 = mesh.vertices[tri[1]]
        let p2 = mesh.vertices[tri[2]]
        let n = mesh.normals[tri[0]]
        let nLen = sqrt(n[0]*n[0] + n[1]*n[1] + n[2]*n[2])
        check abs(nLen - 1'f32) < 1e-3'f32
        let cx = (p0[0] + p1[0] + p2[0]) / 3'f32
        let cy = (p0[1] + p1[1] + p2[1]) / 3'f32
        let cz = (p0[2] + p1[2] + p2[2]) / 3'f32
        # Star-shaped outward check: normal points strictly outward from local origin.
        check (n[0] * cx + n[1] * cy + n[2] * cz) > 0'f32

        let c0x = float64(p1[1])*float64(p2[2]) - float64(p1[2])*float64(p2[1])
        let c0y = float64(p1[2])*float64(p2[0]) - float64(p1[0])*float64(p2[2])
        let c0z = float64(p1[0])*float64(p2[1]) - float64(p1[1])*float64(p2[0])
        signedVol += (float64(p0[0])*c0x + float64(p0[1])*c0y + float64(p0[2])*c0z) / 6.0

        if mesh.isInterior[ti]: inc interiorTris
        else: inc outerTris

        let k0 = quantKey(p0); let k1 = quantKey(p1); let k2 = quantKey(p2)
        for pair in [(k0, k1), (k1, k2), (k2, k0)]:
          dirEdges[pair] = dirEdges.getOrDefault(pair, 0) + 1

      check signedVol > 0.0
      check interiorTris > 0 and outerTris > 0
      for edge, count in dirEdges.pairs:
        check count == 1
        check dirEdges.getOrDefault((edge[1], edge[0]), 0) == 1

  test "extractImpactVfxCues filters low impulses and spatio-temporally debounces bursts":
    let hits = [
      (tick: 1000'i64, pos: [0'f32, 1.0'f32, 0'f32], impulse: 0.4'f32, speed: 1.0'f32),
      (tick: 4800'i64, pos: [0'f32, 1.0'f32, 0'f32], impulse: 8.0'f32, speed: 6.5'f32),
      (tick: 5000'i64, pos: [0.08'f32, 1.02'f32, 0.04'f32], impulse: 12.0'f32, speed: 7.2'f32),
      (tick: 5200'i64, pos: [1.5'f32, 1.0'f32, 0'f32], impulse: 3.0'f32, speed: 3.1'f32),
      (tick: 9600'i64, pos: [0.02'f32, 0.05'f32, -0.5'f32], impulse: 4.5'f32, speed: 4.0'f32)
    ]
    let cues = extractImpactVfxCues(hits, minImpulse = 1.5'f32, debounceTicks = 2400'i64)
    check cues.len == 3
    # Second hit merged into first burst and upgraded intensity
    check cues[0].tick == 4800'i64
    check cues[0].intensity > cues[1].intensity
    check cues[1].tick == 5200'i64
    check cues[2].tick == 9600'i64

  test "invalid parameters raise ValueError":
    var bad = defaultFractureSpec(cols = 0)
    expect ValueError:
      discard fractureBox(bad)
    var badGap = defaultFractureSpec(size = [0.1'f32, 1.0'f32, 0.2'f32], cols = 10, seamGap = 0.02'f32)
    expect ValueError:
      discard fractureBox(badGap)
