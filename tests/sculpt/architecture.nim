import std/strutils
import ../../src/sculpt/[api, architecture]

# 1. Custom compile-time checked moulding macro
moulding testGalleryCornice:
  fillet 15.mm
  cavetto 32.mm, projection = 28.mm
  fillet 12.mm
  cymaRecta 64.mm, projection = 58.mm
  fillet 18.mm

# 2. Custom compile-time checked facade split grammar
facade testTownhouse:
  width = 8.4.m
  depth = 3.8.m
  wallDepth = 0.42.m
  plinth height = 0.72.m, rusticated = true
  story ground, height = 3.55.m, bays = 3, quoinWidth = 0.44.m:
    center = portal(width = 1.62.m, height = 2.95.m, archRise = 0.64.m, steps = 3)
    flanks = archedWindow(width = 1.24.m, sill = 0.88.m, height = 2.24.m, archRise = 0.46.m, shutters = true)
    pilasters = true
  beltCourse height = 0.34.m
  story pianoNobile, height = 3.65.m, bays = 3, quoinWidth = 0.40.m:
    all = archedWindow(width = 1.28.m, sill = 0.72.m, height = 2.40.m, archRise = 0.50.m, balcony = true, pediment = true)
    pilasters = true
  entablature height = 0.78.m, dentils = true, corbels = true
  roof mansard, height = 2.55.m, dormers = 3, cresting = true

# 3. Compile-time negative checks: invalid profiles and colliding geometry must fail at `nim c`!
static:
  doAssert not compiles(block:
    moulding badNegativeFillet:
      fillet -5.mm
  )
  doAssert not compiles(block:
    moulding badUnknownSegment:
      zigZag 20.mm
  )
  doAssert not compiles(block:
    facade badCrampedOpenings:
      width = 4.0.m
      depth = 3.0.m
      story ground, height = 3.2.m, bays = 3, quoinWidth = 0.4.m:
        all = archedWindow(width = 1.5.m, sill = 0.8.m, height = 2.0.m, archRise = 0.4.m)
  )
  doAssert not compiles(block:
    facade badArchHeadroom:
      width = 8.0.m
      depth = 3.0.m
      story ground, height = 2.6.m, bays = 3, quoinWidth = 0.4.m:
        all = archedWindow(width = 1.1.m, sill = 0.8.m, height = 1.75.m, archRise = 0.4.m)
  )
  doAssert not compiles(block:
    facade badDuplicateRoof:
      width = 8.0.m
      depth = 3.0.m
      story ground, height = 3.4.m, bays = 3, quoinWidth = 0.4.m:
        all = archedWindow(width = 1.1.m, sill = 0.8.m, height = 2.0.m, archRise = 0.4.m)
      roof mansard, height = 2.2.m, dormers = 2
      roof parapet, height = 0.8.m
  )

# 4. Runtime geometry validation across all three Architectural Orders
let prof = testGalleryCornice()
doAssert prof.samples.len >= 20
let swept = sweepMouldingMesh(prof, [vec3(-2, 0, 0), vec3(2, 0, 0), vec3(2, 0, -2)])
doAssert swept.triangles.len > 40

let arch = sweepArchMesh(archivoltProfile(), 1.4'f32, 0.7'f32, akPointedGothic, 20)
doAssert arch.triangles.len > 100

let corbel = scrollCorbelMesh()
doAssert corbel.triangles.len > 30

let rosette = carvedRosetteMesh(0.07'f32, 0.032'f32, 20)
doAssert rosette.triangles.len > 200

let col = flutedColumnMesh(2.6'f32, 0.13'f32, 0.11'f32, flutes = 16, sides = 48)
doAssert col.triangles.len > 500

proc makeTestPalette(): ArchitecturalPalette =
  let st = enamel(vec3(0.65, 0.60, 0.52), 0.0, 0.78)
  let tr = enamel(vec3(0.76, 0.72, 0.64), 0.0, 0.70)
  let wd = enamel(vec3(0.18, 0.08, 0.04), 0.0, 0.35, coat = 0.4)
  let ir = enamel(vec3(0.05, 0.055, 0.06), 0.85, 0.38)
  let br = enamel(vec3(0.74, 0.56, 0.24), 0.90, 0.28)
  let gl = enamel(vec3(0.03, 0.05, 0.07), 0.0, 0.06, coat = 0.9)
  let gw = enamel(vec3(0.95, 0.65, 0.28), 0.0, 0.9, glow = vec3(1.8, 1.1, 0.45))
  ArchitecturalPalette(
    stone: st, trimStone: tr, plinthStone: st,
    wood: wd, shutterWood: wd, iron: ir, brass: br,
    slate: ir, zinc: tr, glass: gl, interiorGlow: gw
  )

let pal = makeTestPalette()
var romantic, gothic, starter: Sculpture
romantic.testTownhouse(root().child("romantic", moveBy(0, 0, 0)), aoRomanticBeauxArts, pal)
gothic.testTownhouse(root().child("gothic", moveBy(0, 0, 0)), aoVictorianGothic, pal)
starter.testTownhouse(root().child("starter", moveBy(0, 0, 0)), aoModernStarter, pal)

var hasKeystoneRosette, hasBalconyScroll, hasPilaster, hasDormer = false
for p in romantic.pieces:
  p.mesh.validate()
  let id = p.id.string
  if "keystone_rosette" in id: hasKeystoneRosette = true
  if "scrollA_" in id: hasBalconyScroll = true
  if "pilaster_shaft" in id: hasPilaster = true
  if "dormer_" in id: hasDormer = true

doAssert hasKeystoneRosette, "Romantic order must include SDF-carved keystone rosette"
doAssert hasBalconyScroll, "Romantic order must include wrought-iron balcony scrollwork"
doAssert hasPilaster, "Romantic order must include fluted classical pilasters"
doAssert hasDormer, "Romantic order must include mansard dormers"
doAssert romantic.pieces.len > starter.pieces.len * 4,
  "Romantic grammar should generate rich multi-scale architectural detail vs starter box"
doAssert gothic.pieces.len > starter.pieces.len * 3

echo "PASS architecture DSL: romantic=", romantic.pieces.len,
     " pieces, gothic=", gothic.pieces.len,
     " pieces, starter=", starter.pieces.len, " pieces"
