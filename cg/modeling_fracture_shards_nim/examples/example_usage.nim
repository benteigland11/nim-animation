import std/strutils
import fracture_shards_lib

proc main() =
  let spec = defaultFractureSpec(
    center = [0'f32, 1.0'f32, 0'f32],
    size = [2.4'f32, 2.0'f32, 0.24'f32],
    cols = 5, rows = 4, depthLayers = 1,
    impactPoint = [0'f32, 1.0'f32, 0.12'f32],
    jitter = 0.30'f32,
    seamGap = 0.004'f32,
    densityKgM3 = 2400'f32,
    seed = 2026'u32
  )
  let shards = fractureBox(spec, namePrefix = "wallShard")
  let overlaps = checkShardClearances(shards, minGap = spec.seamGap * 0.99'f32)
  var totalTris = 0
  var interiorTris = 0
  for s in shards:
    let m = buildShardMesh(s, bevel = spec.bevel, chipAmp = spec.roughnessAmp)
    totalTris += m.triangles.len
    for isInt in m.isInterior:
      if isInt: inc interiorTris

  let sampleHits = [
    (tick: 12000'i64, pos: [0'f32, 1.0'f32, 0.12'f32], impulse: 18.5'f32, speed: 9.2'f32),
    (tick: 12400'i64, pos: [0.08'f32, 0.98'f32, 0.10'f32], impulse: 9.2'f32, speed: 6.4'f32),
    (tick: 24000'i64, pos: [-0.35'f32, 0.12'f32, -0.75'f32], impulse: 4.1'f32, speed: 3.8'f32)
  ]
  let cues = extractImpactVfxCues(sampleHits)
  echo "Fractured ", shards.len, " shards (overlaps=", overlaps,
       ", totalTris=", totalTris, ", interiorTris=", interiorTris,
       ", vfxCues=", cues.len, ")"
  if shards.len > 0:
    echo "Sample shard 0: ", shards[0].name, " mass=", formatFloat(shards[0].mass, ffDecimal, 2), " kg"

main()
