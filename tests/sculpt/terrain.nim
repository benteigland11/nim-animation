## Tests for the programmatic ground terrain engine (`sculpt/terrain` + `modeling_terrain_erosion_nim`):
## - Compile-time `biome` macro validation (rejects empty/duplicate/invalid ranges)
## - Coupled hydraulic/thermal/puddle erosion, seamless puddle extraction, rock/leaf/grass scatter
## - End-to-end deterministic linear render check of `groundMacro` and `groundOverview`.
import std/math
import ../../src/sculpt
import ../../examples/sculpt/[ground, biomes, scifi_worlds, arrakis_shot]

# 1. Compile-time `biome` macro rejections
static:
  doAssert not compiles(block:
    biome BadEmpty:
      discard)
  doAssert not compiles(block:
    biome BadDup:
      seed = 1
      seed = 2)
  doAssert not compiles(block:
    biome BadScale:
      cobbles:
        scale = 0.2)

# 2. Biome macro + coupled erosion + puddle hydrology + rock/leaf/grass/litter geometry invariants
block:
  let spec = creekTrail()
  doAssert spec.cols == 260 and spec.rows == 260
  let patch = getGroundPatch()
  doAssert patch.hasPuddles
  doAssert patch.mesh.triangles.len > 100_000
  doAssert patch.puddleMesh.triangles.len > 1000
  doAssert patch.mesh.varying.len == patch.mesh.vertices.len

  let sample = sampleGround(patch, 0.0'f32, -1.55'f32)
  doAssert isFinite(sample.height) and sample.wetness >= 0.0'f32 and sample.wetness <= 1.0'f32
  doAssert abs(length(sample.normal) - 1.0'f32) < 1e-4'f32

  var smallSpec = spec
  smallSpec.outcrops.count = 6
  smallSpec.cobbles.count = 24
  smallSpec.pebbles.count = 60
  smallSpec.grass.clumps = 16
  smallSpec.grass.bladesPerClump = 10
  smallSpec.litter.count = 40
  smallSpec.leaves.count = 16
  let rocks = scatterRocks(patch, smallSpec.cobbles, 11'u32, detail = 1)
  let leaves = scatterFallenLeaves(patch, smallSpec.leaves, 22'u32)
  let grass = scatterGrass(patch, smallSpec.grass, 33'u32)
  let litter = scatterLitter(patch, smallSpec.litter, 44'u32)
  let branches = scatterBranches(patch, count = 4, seed = 55'u32)
  let ferns = scatterFerns(patch, clumps = 6, frondsPerClump = 6, seed = 66'u32)
  let slabs = scatterSlabs(patch, count = 6, seed = 77'u32)
  let wave = sampleOceanSpectrum(1.2'f32, -3.4'f32)
  let rip = aeolianRipple(0.5'f32, -1.2'f32)
  let grains = scatterSandGrains(patch, count = 200, boxMinX = -1.0'f32, boxMaxX = 1.0'f32,
                                 boxMinZ = -2.0'f32, boxMaxZ = 0.0'f32, seed = 88'u32)
  doAssert rocks.triangles.len > 100 and rocks.varying.len == rocks.vertices.len
  doAssert leaves.triangles.len >= 24
  doAssert grass.curveSegments.len > 100
  doAssert litter.curveSegments.len > 30
  doAssert branches.triangles.len > 100
  doAssert ferns.triangles.len > 200
  doAssert slabs.triangles.len > 200 and slabs.varying.len == slabs.vertices.len
  doAssert isFinite(wave.h) and isFinite(wave.gx) and isFinite(wave.gz)
  doAssert isFinite(rip.h) and rip.crest >= 0.0'f32 and rip.crest <= 1.0'f32
  doAssert grains.triangles.len >= 400 and grains.varying.len == grains.vertices.len
  let salt = scatterSaltationAt(patch, count = 120, timeSec = 1.5'f32,
                                boxMinX = -1.0'f32, boxMaxX = 1.0'f32,
                                boxMinZ = -2.0'f32, boxMaxZ = 0.0'f32, seed = 99'u32)
  doAssert salt.triangles.len > 200 and salt.varying.len == salt.vertices.len
  echo "PASS biome macro, erosion hydrology, and multi-layer 3D ground scatter (",
       patch.mesh.triangles.len, " ground tris, ", patch.puddleMesh.triangles.len, " puddle tris)"

# 3. End-to-end deterministic linear render check (ground + 4 biomes)
block:
  let cfg = take(width = 160, samples = 8, workers = 8, slices = 1)
  let m0 = expose(proc(t: Tick): Exposure = groundMacro(t, bounces = 1), 0, cfg, linearOutput = true)
  let o0 = expose(proc(t: Tick): Exposure = groundOverview(t, bounces = 1), 0, cfg, linearOutput = true)
  let b1 = expose(proc(t: Tick): Exposure = icelandBasalt(t, bounces = 1), 0, cfg, linearOutput = true)
  let b2 = expose(proc(t: Tick): Exposure = mojavePlaya(t, bounces = 1), 0, cfg, linearOutput = true)
  let b3 = expose(proc(t: Tick): Exposure = alpineFirstSnow(t, bounces = 1), 0, cfg, linearOutput = true)
  let b4 = expose(proc(t: Tick): Exposure = forestFerns(t, bounces = 1), 0, cfg, linearOutput = true)
  doAssert m0.names.len == 8 and o0.names.len == 8
  doAssert m0.image.rgba != o0.image.rgba
  doAssert b1.image.rgba != b2.image.rgba and b3.image.rgba != b4.image.rgba
  for img in [m0.image, o0.image, b1.image, b2.image, b3.image, b4.image]:
    for c in img.rgba: doAssert isFinite(c)
  echo "PASS deterministic 5-biome ground terrain renders (", m0.names.len, " base layers, ", b4.names.len, " fern creek layers)"

# 4. End-to-end deterministic linear render check for the 4 sci-fi cinema worlds
block:
  let cfg = take(width = 120, samples = 4, workers = 8, slices = 1)
  let s1 = expose(proc(t: Tick): Exposure = arrakisDunes(t, bounces = 1), 0, cfg, linearOutput = true)
  let sm = expose(proc(t: Tick): Exposure = arrakisMacro(t, bounces = 1), 0, cfg, linearOutput = true)
  let s2 = expose(proc(t: Tick): Exposure = millersPlanet(t, bounces = 1), 0, cfg, linearOutput = true)
  let s3 = expose(proc(t: Tick): Exposure = mannsPlanet(t, bounces = 1), 0, cfg, linearOutput = true)
  let s4 = expose(proc(t: Tick): Exposure = lv426Basalt(t, bounces = 1), 0, cfg, linearOutput = true)
  doAssert s1.image.rgba != sm.image.rgba and s1.image.rgba != s2.image.rgba and s3.image.rgba != s4.image.rgba
  for img in [s1.image, sm.image, s2.image, s3.image, s4.image]:
    for c in img.rgba: doAssert isFinite(c)
  let s5 = expose(proc(t: Tick): Exposure = arrakisCinemaShot(t, bounces = 1), 0, cfg, linearOutput = true)
  let s6 = expose(proc(t: Tick): Exposure = arrakisCinemaShot(t, bounces = 1), ArrakisShotFrames - 1, cfg, linearOutput = true)
  doAssert s5.image.rgba != s6.image.rgba
  for img in [s5.image, s6.image]:
    for c in img.rgba: doAssert isFinite(c)
  echo "PASS deterministic 5-plate sci-fi cinema terrain renders + animated Sands of Arrakis crane shot"
