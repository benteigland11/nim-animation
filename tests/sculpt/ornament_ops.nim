import ../../src/sculpt/[api, craft, ornament_ops, craft_materials]

var art: Sculpture
let rootM = root().child("ops", moveBy(0, 0, 0))
let stone = craftCarvedTrim()
let gold = gildedAntiqueBoleGold()
let wood = burledFrenchWalnut()
let cloisonne = cloisonneEnamelBronze()
let mossy = mossyGardenMarble()

# 1. stampAlong + stampRing + stampArch with arbitrary custom motifs!
let leaf = acanthusLeafMesh(0.14'f32, 0.07'f32, 0.03'f32, 0.01'f32, 0.01'f32, 3, 10, 12)
let ros = carvedRosetteMesh(0.04'f32, 0.02'f32, 16)

art.stampAlong(rootM, "row", vec3(-1.5, 1.0, 0), vec3(1.5, 1.0, 0), pitch = 0.30'f32,
               emit = proc(a: var Sculpture, slot: Mount, f: StampFrame) =
                 a.put(slot, "ros", ros, gold))

art.stampRing(rootM, "ring", radius = 0.35'f32, count = 10, yOffset = 0.5'f32,
              emit = proc(a: var Sculpture, slot: Mount, f: StampFrame) =
                a.put(slot, "leaf", leaf, cloisonne))

art.stampArch(rootM, "arch", span = 1.4'f32, rise = 0.65'f32, archKind = akPointedGothic, pitch = 0.22'f32,
              emit = proc(a: var Sculpture, slot: Mount, f: StampFrame) =
                a.put(slot, "ros", ros, mossy))

# 2. Universal addPanelFrame (raised tablet + rosettes + Baroque crest)
var pSpec = initPanelFrame(1.1'f32, 1.5'f32, gold, wood, gold, bolectionProfile())
pSpec.cornerRosettes = true
pSpec.crestShell = true
pSpec.crestVolutes = true
pSpec.crestAcanthus = true
art.addPanelFrame(rootM.child("panel", moveBy(0, 0, 0)), pSpec)

# 3. General multi-opening addMasonryField
let ops = [
  WallOpening(kind: woSemicircularArch, centerX: -1.4'f32, sillY: 0.0'f32, springY: 2.0'f32, width: 1.2'f32, archRise: 0.55'f32),
  WallOpening(kind: woRect, centerX: 1.4'f32, sillY: 0.8'f32, springY: 2.2'f32, width: 1.0'f32, archRise: 0.0'f32)
]
art.addMasonryField(rootM.child("wall", moveBy(0, 0, -2)), 6.0'f32, 3.2'f32, 0.4'f32,
                    openings = ops, stoneFinish = mossy, mortarFinish = stone, seed = 42'u32)

# 4. Coffered ceiling composed purely from addPanelFrame!
art.addCofferedCeiling(rootM.child("ceiling", moveBy(0, 3.6, 0)), 4.2'f32, 3.2'f32, 3, 2, wood, stone, gold)

# 5. Structural Groin Vault & Ribbed Cupola Dome combinators!
art.addGroinVault(rootM.child("groin_vault", moveBy(-5.0, 3.0, 0)),
                  spanX = 3.6'f32, spanZ = 3.2'f32, rise = 1.45'f32,
                  webFinish = stone, ribFinish = mossy, bossFinish = gold)
art.addRibbedDome(rootM.child("cupola_dome", moveBy(5.0, 3.0, 0)),
                  radius = 2.6'f32, rise = 2.1'f32, oculusRadius = 0.55'f32, numRibs = 12,
                  shellFinish = stone, ribFinish = mossy, accentFinish = gold)

# 6. Classical Turned Balustrade & Turned-Leg Parisian Café Table!
art.addBalustrade(rootM.child("balustrade", moveBy(0, 0, 2.5)),
                  vec3(-2.4, 0, 0), vec3(2.4, 0, 0), height = 0.96'f32,
                  stoneFinish = stone, railFinish = wood, accentFinish = gold)
art.addTurnedBistroTable(rootM.child("bistro_table", moveBy(0, 0, 1.0)),
                         width = 1.12'f32, depth = 0.74'f32, height = 0.76'f32,
                         topFinish = mossy, woodFinish = wood, brassFinish = gold)

# 7. Grounding & Living-Space Primitives: Pedestal, Inlaid Floor, Mullioned Window, Chair, Chandelier, Curtain!
art.addClassicalPedestal(rootM.child("pedestal", moveBy(-2.0, 0, 0)), 0.48'f32, 0.88'f32, stone, stone, gold)
art.addInlaidMarbleFloor(rootM.child("inlaid_floor", moveBy(0, 0, 0)), 3.0'f32, 3.0'f32, 0.75'f32, stone, mossy, stone)
art.addMullionedArchWindow(rootM.child("mullion_win", moveBy(2.0, 2.0, -2.0)), 1.4'f32, 1.8'f32, 0.65'f32, wood, stone, emitGlass = false)
art.addParisianChair(rootM.child("chair", moveBy(0.8, 0, 1.0)), wood, mossy, gold)
art.addBrassChandelier(rootM.child("chandelier", moveBy(0, 4.2, 0)), 1.4'f32, 0.5'f32, 6, gold, stone)
art.addDrapedArchCurtain(rootM.child("curtain", moveBy(-1.4, 0, -2.0)), 0.55'f32, 3.2'f32, stone, -1.0'f32)

# Verify every generated mesh & evaluate the 3 brand-new cross-pollinated orthogonal materials!
for p in art.pieces: p.mesh.validate()
doAssert art.pieces.len > 330

# Compile-time negative checks on layered craftMaterial DSL
static:
  doAssert not compiles(block:
    craftMaterial badNoSubstrate:
      patina verdigris(strength = 0.5)
  )
  doAssert not compiles(block:
    craftMaterial badUnknownTooling:
      substrate castMetal()
      tooling laserEtch(depth = 0.001)
  )
  doAssert not compiles(block:
    craftMaterial badDuplicateSubstrate:
      substrate castMetal()
      substrate limestone()
  )

echo "PASS ornament_ops & orthogonal craftMaterial: ", art.pieces.len, " validated pieces"
