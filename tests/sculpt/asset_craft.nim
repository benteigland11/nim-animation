## Compile-time & runtime verification suite for `sculpt/asset_craft`.
import std/math
import ../../src/sculpt/asset_craft
import ../../cg/modeling_moulding_profile_nim/src/moulding_profile_lib as mp

# 1. Compile-time `assetCraft` macro rejection checks
static:
  # Wear amplitude above physical bound (12 mm)
  doAssert not compiles((block:
    assetCraft badWear:
      wear = 25.0.mm
  ))

  # Zero spring coils (must be >= 1)
  doAssert not compiles((block:
    assetCraft badCoils:
      springCoils = 0
  ))

  # Negative fastener count
  doAssert not compiles((block:
    assetCraft badFasteners:
      fasteners = -2
  ))

  # Duplicate field
  doAssert not compiles((block:
    assetCraft dupField:
      flutes = 16
      flutes = 24
  ))

  # Unknown field
  doAssert not compiles((block:
    assetCraft badField:
      magicDetail = 99
  ))

assetCraft validPropSpec:
  wear = 2.0.mm
  fasteners = 8
  springCoils = 7
  flutes = 24
  detailScale = 1.0
  seed = 1981

block specCheck:
  let s = validPropSpec()
  doAssert s.name == "validPropSpec"
  doAssert abs(s.wearAmpM - 0.002'f32) < 1e-6'f32
  doAssert s.fastenerCount == 8
  doAssert s.springCoils == 7
  doAssert s.flutes == 24

block geometryChecks:
  # Hard-surface mechanical primitives
  var pSpec = mp.initMouldingSpec(0.01'f32, 0.0'f32)
  mp.addSegment(pSpec, mp.stepSeg(0.04'f32))
  mp.addSegment(pSpec, mp.filletSeg(0.18'f32))
  mp.addSegment(pSpec, mp.chamferSeg(-0.01'f32, 0.02'f32))
  let turned = machinedTurnedMesh(buildProfile(pSpec), sides = 32, flutes = 16, fluteDepth = 0.003'f32,
                                  fluteStartY = 0.02'f32, fluteEndY = 0.16'f32)
  doAssert turned.triangles.len > 100

  let sleeve = machinedSleeveMesh(validPropSpec(),0.034,0.060,0.060,0.006,0.005)
  sleeve.validate()
  var troughs, crests: int
  for v in sleeve.vertices:
    let radius = hypot(v.x, v.z)
    doAssert radius >= 0.034-1e-6 and radius <= 0.060+1e-6
    doAssert v.y >= -1e-6 and v.y <= 0.060+1e-6
    if abs(v.y-0.012) < 1e-6:
      if abs(radius-0.055) < 1e-6: inc troughs
      if abs(radius-0.060) < 1e-6: inc crests
  doAssert min(troughs, crests) >= validPropSpec().flutes
  for depth in [-0.001'f32, 0.027, NaN.float32]:
    try:
      discard machinedSleeveMesh(validPropSpec(),0.034,0.060,0.060,0.006,depth)
      doAssert false
    except ValueError: discard

  let springA = helicalSpringMesh(0.038'f32, 0.0055'f32, 0.18'f32, turns = 6.0'f32)
  let springB = helicalSpringMesh(0.038'f32, 0.0055'f32, 0.09'f32, turns = 6.0'f32)
  doAssert springA.triangles.len > 200
  var maxYA = -1e9'f32
  var maxYB = -1e9'f32
  for v in springA.vertices: maxYA = max(maxYA, v.y)
  for v in springB.vertices: maxYB = max(maxYB, v.y)
  doAssert maxYA > maxYB + 0.05'f32, "Expected helical spring height to respond dynamically to compression"

  let bolt = hexBoltMesh()
  doAssert bolt.triangles.len > 20

  let cable = braidedCableMesh(proc(t: float32): Point[Local] =
    localPoint(t * 0.2'f32, -0.05'f32 * sin(t * float32(PI)), 0'f32))
  doAssert cable.triangles.len > 100

  # Botanical & vernacular primitives
  let leaf = veinedBroadLeafMesh()
  doAssert leaf.triangles.len > 200
  let pad = lilyPadMesh()
  doAssert pad.triangles.len > 100
  let shelf = shelfFungusMesh()
  doAssert shelf.triangles.len > 100

  # Full assembly helpers emit valid multi-piece Sculptures
  var art: Sculpture
  let origin = root().child("assetCraftTest", moveBy(0, 0, 0))
  let mat = enamel(vec3(0.4, 0.35, 0.25), roughness = 0.5'f32)
  let glowMat = enamel(vec3(1.0, 0.7, 0.2), roughness = 0.2'f32, glow = vec3(8.0, 4.0, 1.0))

  art.addBoltRing(origin.child("bolts", moveBy(0, 0, 0)), 0.07'f32, 0.02'f32, count = 6, finish = mat)
  art.addLouvreShroud(origin.child("shroud", moveBy(0, 0, 0)), 0.06'f32, 0.14'f32, louvers = 8, finish = mat)
  art.addForgedIronBrazier(origin.child("brazier", moveBy(0, 0, 0)), mat, mat, glowMat, mat)
  art.addSteppedFretFrieze(origin.child("fret", moveBy(0, 0, 0)), 1.2'f32, 0.22'f32, 0.04'f32, cells = 3, finish = mat)
  art.addCarvedSunMedallion(origin.child("sun", moveBy(0, 0, 0)), 0.8'f32, 0.12'f32, mat, mat)
  art.addSteppedAltarMoulding(origin.child("mould", moveBy(0, 0, 0)), 0.7'f32, 0.7'f32, 0.5'f32, mat)
  art.addIdolFiligreeCrown(origin.child("crown", moveBy(0, 0, 0)), mat, mat)
  art.addTropicalPlantCluster(origin.child("plant", moveBy(0, 0, 0)), mat, mat, leaves = 5)
  art.addWaterLilyPatch(origin.child("lilies", moveBy(0, 0, 0)), 0'f32, 0'f32, 0'f32, 1.0'f32, count = 5, mat, mat)
  art.addBarkShelfFungi(origin.child("fungi", moveBy(0, 0, 0)), 0'f32, 0'f32, 0.5'f32, 0.6'f32, 0'f32, count = 4, mat)
  art.addWovenTimberDoorframe(origin.child("door", moveBy(0, 0, 0)), timberMat = mat, vineMat = mat)
  art.addMullionedRoundWindow(origin.child("win", moveBy(0, 0, 0)), timberMat = mat, glowPaneMat = glowMat)
  art.addSwampLanternOnHook(origin.child("lantern", moveBy(0, 0, 0)), mat, mat, mat, glowMat)
  art.addCeramicAmphora(origin.child("amphora", moveBy(0, 0, 0)), mat)

  doAssert art.pieces.len > 150, "Expected rich multi-piece asset craft assemblies"
  for p in art.pieces:
    doAssert p.mesh != nil and p.mesh.triangles.len > 0
    p.mesh.validate()

echo "asset_craft tests passed"
