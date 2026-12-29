import std/strutils
import ../../src/sculpt/[api, craft]

# 1. Custom compile-time checked craftStyle macro
craftStyle testHeritageStyle:
  order = aoRomanticBeauxArts
  masonry = mtChiseledAshlar
  capitals = ctCorinthianAcanthus
  arches = atEggAndDartVoussoirs
  keystone = ktBaroqueConsole
  spandrels = stLaurelSwags
  transoms = ttForgedIronArabesque
  detailTier = dtHero
  ageYears = 160.0
  soot = 0.80
  edgeChip = 3.0.mm

# 2. Compile-time negative checks: invalid bounds or unknown fields fail at `nim c`!
static:
  doAssert not compiles(block:
    craftStyle badSoot:
      soot = 1.5
  )
  doAssert not compiles(block:
    craftStyle badAge:
      ageYears = -10.0
  )
  doAssert not compiles(block:
    craftStyle badChip:
      edgeChip = 40.mm
  )
  doAssert not compiles(block:
    craftStyle badField:
      fancyGlitter = true
  )

facade testStyledBuilding:
  width = 8.4.m
  depth = 4.0.m
  wallDepth = 0.44.m
  plinth height = 0.72.m, rusticated = true
  story ground, height = 3.60.m, bays = 3, quoinWidth = 0.44.m:
    center = portal(width = 1.62.m, height = 2.98.m, archRise = 0.64.m, steps = 3)
    flanks = archedWindow(width = 1.24.m, sill = 0.88.m, height = 2.26.m, archRise = 0.46.m, shutters = true)
    pilasters = true
  entablature height = 0.76.m, dentils = true, corbels = true
  roof mansard, height = 2.45.m, dormers = 3, cresting = true

let st = testHeritageStyle()
doAssert st.ageYears == 160.0'f32
doAssert abs(st.edgeChipM - 0.003'f32) < 1e-6'f32

# Test 1: Same facade blueprint compiled through modernStarterStyle vs baroqueMuseumStyle
var starterArt, museumArt: Sculpture
buildStyledFacade(starterArt, root().child("starter", moveBy(0, 0, 0)), testStyledBuildingSpec(), modernStarterStyle())
buildStyledFacade(museumArt, root().child("museum", moveBy(0, 0, 0)), testStyledBuildingSpec(), baroqueMuseumStyle())
doAssert museumArt.pieces.len > starterArt.pieces.len * 10
var hasAshlar, hasCorinthian, hasShell, hasEggDart, hasArabesque = false
for p in museumArt.pieces:
  p.mesh.validate()
  let id = p.id.string
  if "ashlar_" in id: hasAshlar = true
  if "acanthus_high" in id: hasCorinthian = true
  if "baroque_shell" in id: hasShell = true
  if "arch_egg" in id: hasEggDart = true
  if "arabesque_" in id: hasArabesque = true
doAssert hasAshlar and hasCorinthian and hasShell and hasEggDart and hasArabesque

# Test 2: Non-facade interior objects (salon wall + Baroque marble fireplace mantel)
var salonArt: Sculpture
let sRoot = root().child("salon", moveBy(0, 0, 0))
salonArt.addStyledSalonWall(sRoot.child("wall", moveBy(0, 0, 0)), 5.8'f32, 3.8'f32, 4, baroqueMuseumStyle())
salonArt.addStyledFireplaceMantel(sRoot.child("mantel", moveBy(0, 0, 0)), 1.95'f32, 1.48'f32, 0.44'f32, baroqueMuseumStyle())
salonArt.applyCraftChiselPass(0.0018'f32, 20.0'f32, 77'u32, includePattern = "bois_")
for p in salonArt.pieces:
  p.mesh.validate()
doAssert salonArt.pieces.len > 300

echo "PASS craft engine: facade(museum=", museumArt.pieces.len, " vs starter=", starterArt.pieces.len,
     "), salon+mantel=", salonArt.pieces.len, " validated pieces"
