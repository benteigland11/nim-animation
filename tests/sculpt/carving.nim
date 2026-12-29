import std/strutils
import ../../src/sculpt/[api, architecture, carving]

let leaf = acanthusLeafMesh()
doAssert leaf.triangles.len > 400
leaf.validate()

let volute = ionicVoluteMesh()
doAssert volute.triangles.len > 400
volute.validate()

let cart = sculptedBaroqueCartoucheMesh(0.24'f32, 0.30'f32, 0.075'f32, 32)
doAssert cart.triangles.len > 500
cart.validate()

let stone = chiseledStoneBlock(vec3(0.6, 0.3, 0.08), seed = 42'u32)
doAssert stone.triangles.len > 200
stone.validate()

var art: Sculpture
let mat = enamel(vec3(0.6, 0.56, 0.48), 0.0, 0.85)
let iron = enamel(vec3(0.05, 0.05, 0.055), 0.85, 0.35)
let brass = enamel(vec3(0.75, 0.58, 0.24), 0.90, 0.28)
let origin = root().child("study", moveBy(0, 0, 0))

art.addCorinthianCapital(origin.child("cap", moveBy(-1.2, 2.5, 0)), 0.12'f32, 0.38'f32, mat)
art.addSculptedConsoleKeystone(origin.child("key", moveBy(0, 2.8, 0)), 0.30'f32, 0.50'f32, 0.22'f32, mat, cart)
art.addEggAndDartArch(origin.child("ed", moveBy(0, 2.0, 0)), 1.6'f32, 0.7'f32, 0.09'f32, 0.06'f32, 0.04'f32, akSemicircular, mat)
art.addLaurelSwag(origin.child("swag", moveBy(0, 3.3, 0)), 0.9'f32, 0.22'f32, 0.06'f32, mat)
art.addChiseledVoussoirs(origin.child("vous", moveBy(0, 2.0, 0)), 1.5'f32, 0.68'f32, 0.18'f32, 0.06'f32, akSemicircular, 11, mat)
art.addWroughtIronArchGrille(origin.child("grille", moveBy(0, 2.0, -0.2)), 1.45'f32, 0.65'f32, iron, brass)

var hasAcanthus, hasVolute, hasEgg, hasSwag, hasArabesque = false
for p in art.pieces:
  p.mesh.validate()
  let id = p.id.string
  if "acanthus" in id: hasAcanthus = true
  if "volute" in id or "scroll_" in id: hasVolute = true
  if "egg_" in id: hasEgg = true
  if "swag_leaf" in id: hasSwag = true
  if "arabesque" in id: hasArabesque = true

doAssert hasAcanthus and hasVolute and hasEgg and hasSwag and hasArabesque
echo "PASS carving engine: ", art.pieces.len, " validated sculpted pieces"
