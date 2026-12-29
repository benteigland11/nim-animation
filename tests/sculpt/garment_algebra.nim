## Tests for `sculpt/garment_algebra`: `fabricCraft` + `garmentStyle` DSLs,
## iso-contour live cloth clipping, 3D bound hem piping, dynamic pleated skirts,
## auto-exposed anatomical skin, and compile-time negative validation!
import std/[math, strutils]
import ../../src/sculpt/[garment_algebra, procession, human]
import ../../examples/outskirts/[passage, principals, gestures]

# 1. Verify custom LLM-authored 10-line `fabricCraft` & `garmentStyle` compile cleanly
fabricCraft coralSummerLinen:
  color = vec3(0.42, 0.14, 0.11)
  fiber = fkLinenWeave
  knit = kkJerseyKnit
  finish = fsSoftNatural
  weight = 0.82
  flex = 1.12

garmentStyle halterSummerDress:
  neckline = nkHalter
  sleeves = slNone
  hem = hmMidiSkirt
  lower = lcNone
  skirtFlare = 0.24
  pleats = 12
  pleatDepth = 0.018
  upperFabric = coralSummerLinen()
  skirtFabric = coralSummerLinen()

# 2. Compile-time negative checks for invalid macro directives & parameters
static:
  doAssert not compiles((block:
    fabricCraft badFab1:
      bogusKey = 42
  ))
  doAssert not compiles((block:
    fabricCraft badFab2:
      weight = -0.5
  ))
  doAssert not compiles((block:
    fabricCraft badFab3:
      color = vec3(0.1, 0.2, 0.3)
      color = vec3(0.4, 0.5, 0.6)
  ))
  doAssert not compiles((block:
    garmentStyle badStyle1:
      nonExistentField = 123
  ))
  doAssert not compiles((block:
    garmentStyle badStyle2:
      pleats = -8
  ))
  doAssert not compiles((block:
    garmentStyle badStyle3:
      skirtFlare = -0.2
  ))
  doAssert not compiles((block:
    garmentStyle badStyle4:
      neckline = nkCrew
      neckline = nkVNeck
  ))

proc checkShaders() =
  let fabrics = [
    cobaltDriFitMesh(),
    obsidianTechShort(),
    charcoalRibbedJersey(),
    rivieraNavySpandex(),
    emeraldSilkCharmeuse(),
    coralSummerLinen()
  ]
  for fab in fabrics:
    doAssert fab.name.len > 0
    doAssert fab.finish.shader != nil
    var p = ShadingPoint(
      position: worldPoint(0.1, 1.2, 0.15),
      local: localPoint(0.1, 1.2, 0.15),
      varying: vec3(0.12, -0.25, 0.08),
      normal: worldNormal(0, 0, 1),
      u: 0.22'f32,
      v: 0.44'f32,
      facing: 0.65'f32
    )
    var s = SurfaceResponse(dye: fab.finish.base, roughness: 0.5'f32, metal: 0'f32,
                            sheen: 0.2'f32, coat: 0'f32, coatRoughness: 0.2'f32,
                            normal: p.normal)
    fab.finish.shader(p, s)
    doAssert isFinite(s.dye[0]) and isFinite(s.dye[1]) and isFinite(s.dye[2])
    doAssert s.roughness in 0.05'f32 .. 1.0'f32
    doAssert abs(length(s.normal.rawVec3) - 1.0'f32) < 1e-3'f32

proc checkLiveGarmentCategories() =
  # Bake ONE shared 16-frame live XPBD walk and test all 4 garment categories!
  const nFrames = 16
  let baseBody = prepareActor(avenSolt, manner = gait(proper), frameCount = nFrames)
  let sRunner = driFitRunnerKit()
  let sTank   = gymMuscleTank()
  let sSwim   = rivieraSwimwear()
  let sGown   = eveningSilkGown()
  let sHalter = halterSummerDress()
  doAssert sHalter.cut.neckline == nkHalter and hasSkirt(sHalter.cut.hem)

  let rigRunner = baseBody.dressed(sRunner.toOutfit())
  let rigTank   = baseBody.dressed(sTank.toOutfit())
  let rigSwim   = baseBody.dressed(sSwim.toOutfit())
  let rigGown   = baseBody.dressed(sGown.toOutfit())

  proc buildActorAt(name: string, rig: Walker, spec: GarmentStyleSpec, t: Tick): Sculpture =
    var art: Sculpture
    let w = rig.beatAt(t)
    let note = rig.actingAt(t)
    let role = castList[avenSolt].role
    let neck = role.throatSections(note, w.stance.neckSeat)
    let site = root().child(name, moveBy(0'f32, w.placement.cols[3][1], 0'f32))
    art.dressWalker(site, avenSolt, t, rig, enabled = true)
    art.applyGarmentStyle(site, "/" & name, rig.actor, rig.tissue, t, w,
                          neck, note.body.head, note.body.collar, avenSolt.handSkin, spec)
    art

  proc findPiece(art: Sculpture, suffix: string): int =
    for i, pc in art.pieces:
      if pc.id.string.endsWith(suffix): return i
    -1

  let tA = Tick(4000)
  let tB = Tick(20000)

  # 1. Dri-Fit Runner Kit: native short sleeves + native bermuda shorts + native bareArm/bareLeg + laced trainers!
  let artRunner = buildActorAt("runner", rigRunner, sRunner, tA)
  let idxBareArmR = findPiece(artRunner, "/bareArm0")
  let idxBareLegR = findPiece(artRunner, "/bareLeg0")
  let idxSleeveR = findPiece(artRunner, "/sleeve1")
  let idxTrouserR = findPiece(artRunner, "/trouser0")
  doAssert idxBareArmR >= 0 and artRunner.pieces[idxBareArmR].mesh.triangles.len > 400
  doAssert idxBareLegR >= 0 and artRunner.pieces[idxBareLegR].mesh.triangles.len > 400
  doAssert idxSleeveR >= 0 and artRunner.pieces[idxSleeveR].mesh.triangles.len > 100
  doAssert idxTrouserR >= 0 and artRunner.pieces[idxTrouserR].mesh.triangles.len > 100
  doAssert findPiece(artRunner, "/lace0") >= 0
  # Native pullover crew tee does NOT need duplicate full `anatomicalSkin`
  doAssert findPiece(artRunner, "/anatomicalSkin") < 0

  # 2. Gym Muscle Tank: sleeveless (sleeves deleted!) + racerback cutout + recessed `anatomicalSkin`
  let artTank = buildActorAt("tank", rigTank, sTank, tA)
  let idxSkinT = findPiece(artTank, "/anatomicalSkin")
  doAssert idxSkinT >= 0 and artTank.pieces[idxSkinT].mesh.triangles.len > 4000
  doAssert findPiece(artTank, "/sleeve-1") < 0
  doAssert findPiece(artTank, "/sleeve1") < 0
  doAssert findPiece(artTank, "/bareArm0") < 0
  let idxTankCoat = findPiece(artTank, "/coat")
  doAssert idxTankCoat >= 0 and artTank.pieces[idxTankCoat].mesh.triangles.len <
           artRunner.pieces[findPiece(artRunner, "/coat")].mesh.triangles.len

  # 3. Riviera Swimwear: sleeveless + shorter native `midThigh` swim trunks than `bermuda` shorts!
  let artSwim = buildActorAt("swim", rigSwim, sSwim, tA)
  doAssert findPiece(artSwim, "/anatomicalSkin") >= 0
  doAssert findPiece(artSwim, "/sleeve1") < 0
  let idxSwimTr = findPiece(artSwim, "/trouser0")
  doAssert idxSwimTr >= 0
  doAssert artSwim.pieces[idxSwimTr].mesh.triangles.len <
           artRunner.pieces[idxTrouserR].mesh.triangles.len

  # 4. Evening Silk Gown: sleeveless + no trousers/seat + live pleated skirt + waist sash + dynamic walk motion!
  let artGownA = buildActorAt("gown", rigGown, sGown, tA)
  let artGownB = buildActorAt("gown", rigGown, sGown, tB)
  doAssert findPiece(artGownA, "/anatomicalSkin") >= 0
  doAssert findPiece(artGownA, "/sleeve1") < 0
  doAssert findPiece(artGownA, "/trouser0") < 0
  doAssert findPiece(artGownA, "/seat") < 0
  let idxSkirtA = findPiece(artGownA, "/pleatedSkirt")
  let idxSkirtB = findPiece(artGownB, "/pleatedSkirt")
  let idxSashA = findPiece(artGownA, "/waistSash")
  doAssert idxSkirtA >= 0 and idxSkirtB >= 0 and idxSashA >= 0
  let skA = artGownA.pieces[idxSkirtA].mesh
  let skB = artGownB.pieces[idxSkirtB].mesh
  doAssert skA.triangles.len > 4000
  doAssert skA.varying.len == skA.vertices.len

  # Verify the live pleated skirt physically responds to the stride between ticks tA and tB!
  var maxSkirtMove = 0.0'f32
  for i in 0 ..< min(skA.vertices.len, skB.vertices.len):
    maxSkirtMove = max(maxSkirtMove, length(skB.vertices[i].rawVec3 - skA.vertices[i].rawVec3))
  doAssert maxSkirtMove > 0.025'f32, "Expected pleated skirt to move dynamically with leg stride"

  echo "garment_algebra OK: all 4 categories + 5 shaders + 7 negative macro checks + live skirt motion (",
       round(maxSkirtMove * 1000.0'f32).int, " mm stride response) PASS"

when isMainModule:
  checkShaders()
  checkLiveGarmentCategories()
