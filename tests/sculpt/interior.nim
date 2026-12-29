## Tests for hyper-realistic procedural interior & café materials (`src/sculpt/interior.nim`)
## and café set assembly (`examples/cafe/counter.nim`).
import std/math
import ../../src/sculpt
import ../../src/sculpt/[interior, cafecraft, cinema]
import ../../examples/cafe/counter

proc evalFinish(f: Finish, localPt: Vec3, worldPt: Vec3, nrm: Vec3 = vec3(0, 1, 0)): SurfaceResponse =
  let inv = identity[World, Local]()
  let sp = ShadingPoint(
    position: worldPoint(worldPt[0], worldPt[1], worldPt[2]),
    local: localPoint(localPt[0], localPt[1], localPt[2]),
    normal: Normal[World](unit(nrm)),
    view: Direction[World](unit(vec3(0, 1, 0.35))),
    worldToLocal: inv,
    u: 0.5, v: 0.5, facing: 1, tick: Tick(0),
  )
  result = SurfaceResponse(
    dye: f.base,
    roughness: f.roughness,
    metal: f.metal,
    coat: f.coat,
    coatRoughness: f.coatRoughness,
    sheen: f.sheen,
    sss: f.sss,
    sssRadius: f.sssRadius,
    refract: f.refract,
    ior: f.ior,
    opacity: 1,
    emission: f.glow,
    normal: Normal[World](unit(nrm)),
  )
  if f.shader != nil:
    f.shader(sp, result)

proc assertValid(name: string, r: SurfaceResponse) =
  for k in 0..2:
    doAssert isFinite(r.dye[k]) and r.dye[k] >= 0'f32, name & " dye invalid"
    doAssert isFinite(r.normal.rawVec3[k]), name & " normal non-finite"
    doAssert isFinite(r.emission[k]) and r.emission[k] >= 0'f32, name & " emission invalid"
  doAssert isFinite(r.roughness) and r.roughness >= 0'f32 and r.roughness <= 1'f32, name & " roughness invalid"
  doAssert isFinite(r.metal) and r.metal >= 0'f32 and r.metal <= 1'f32, name & " metal invalid"
  doAssert length(r.normal.rawVec3) > 0.5'f32, name & " degenerate normal"

# 1. Validate all procedural interior & café materials across multiple spatial samples
let allMats: seq[(string, Finish)] = @[
  ("wornWalnut",wornWalnut()),
  ("limewash",limewash()),
  ("rubbedHide",rubbedHide()),
  ("oiledWalnutWood", oiledWalnutWood()),
  ("darkWalnutTrim", darkWalnutTrim()),
  ("honedMarbleBar", honedMarbleBar()),
  ("zelligeTileWall", zelligeTileWall()),
  ("cognacBoothLeather", cognacBoothLeather()),
  ("leatherPiping", leatherPiping()),
  ("agedCafeBrass", agedCafeBrass()),
  ("forgedSteelBracket", forgedSteelBracket()),
  ("brushedSilver", brushedSilver()),
  ("creamStoneware", creamStoneware()),
  ("tealStoneware", tealStoneware()),
  ("terracottaStoneware", terracottaStoneware()),
  ("espressoCrema", espressoCrema()),
  ("latteArt", latteArt()),
  ("croissantPastry", croissantPastry()),
  ("pastryCrumb", pastryCrumb()),
  ("wovenLinen", wovenLinen()),
  ("apothecaryLabel", apothecaryLabel()),
  ("roastedCoffeeBeans", roastedCoffeeBeans()),
  ("terracottaPlanter", terracottaPlanter()),
  ("cafeGlass", cafeGlass()),
  ("amberBottleGlass", amberBottleGlass()),
  ("cafeWater", cafeWater()),
  ("opalLampGlass", opalLampGlass()),
  ("warmLedStrip", warmLedStrip()),
  ("botanicalLeaf", botanicalLeaf()),
]

for (name, mat) in allMats:
  for i in 0..<8:
    let f = float32(i) * 0.031'f32 - 0.08'f32
    let r = evalFinish(mat, vec3(f, abs(f) * 0.5'f32, f * 0.7'f32), vec3(f * 3.0'f32, f * 1.4'f32, -1.9'f32))
    assertValid(name, r)

# 2. Verify domain-specific physical properties
block:
  # Glass & water refractive physics
  let g = evalFinish(cafeGlass(), vec3(0, 0, 0), vec3(0, 0, 0))
  let w = evalFinish(cafeWater(), vec3(0, 0, 0), vec3(0, 0, 0))
  doAssert g.refract > 0.9'f32 and abs(g.ior - 1.52'f32) < 0.01'f32
  doAssert w.refract > 0.9'f32 and abs(w.ior - 1.333'f32) < 0.01'f32

  # Aged brass & brushed silver are true conductors
  let b = evalFinish(agedCafeBrass(), vec3(0.02, 0.01, 0.0), vec3(0.02, 0.01, 0.0))
  let s = evalFinish(brushedSilver(), vec3(0.02, 0.01, 0.0), vec3(0.02, 0.01, 0.0))
  doAssert b.metal > 0.70'f32 and s.metal > 0.85'f32

  # Zellige tile: center glaze is glossy emerald; mortar joint is matte
  let tileCenter = evalFinish(zelligeTileWall(), vec3(0.06, 0.03, 0.0), vec3(0.06, 0.03, -1.96), vec3(0, 0, 1))
  let mortarJoint = evalFinish(zelligeTileWall(), vec3(0.001, 0.001, 0.0), vec3(0.001, 0.001, -1.96), vec3(0, 0, 1))
  doAssert tileCenter.roughness < mortarJoint.roughness
  doAssert tileCenter.dye[1] > tileCenter.dye[0] # emerald green dominant

  # Latte art: milk rosetta leaf center brighter than dark crema outer edge
  let latteCenter = evalFinish(latteArt(), vec3(0.0, 0.0, 0.0), vec3(0.0, 0.0, 0.0))
  let latteEdge = evalFinish(latteArt(), vec3(0.034, 0.0, 0.0), vec3(0.034, 0.0, 0.0))
  let lumCenter = latteCenter.dye[0] + latteCenter.dye[1] + latteCenter.dye[2]
  let lumEdge = latteEdge.dye[0] + latteEdge.dye[1] + latteEdge.dye[2]
  doAssert lumCenter > lumEdge

  # Shader-emissive decorative bulbs emit warm light without adding static finish.glow emitter triangles
  let opal = opalLampGlass()
  let led = warmLedStrip()
  doAssert opal.glow == vec3(0, 0, 0) and led.glow == vec3(0, 0, 0)
  let opalResp = evalFinish(opal, vec3(0, 0.05, 0), vec3(0, 0.6, -0.8))
  let ledResp = evalFinish(led, vec3(0, 0, 0), vec3(0, 0.4, -1.8))
  doAssert opalResp.emission[0] > 3.0'f32 and opalResp.emission[0] > opalResp.emission[2]
  doAssert ledResp.emission[0] > 3.0'f32 and ledResp.emission[0] > ledResp.emission[2]

  # Botanical leaf has rich green chlorophyll albedo & glossy waxy cuticle
  let lf = evalFinish(botanicalLeaf(), vec3(0.005, -0.02, 0.0), vec3(-1.8, 0.3, -1.0))
  doAssert lf.dye[1] > lf.dye[0] and lf.coat > 0.3'f32

echo "PASS ",allMats.len," procedural interior & cafe materials validated (glass, stoneware, zellige, latte art, labels, beans, lighting)"

block:
  let origin = vec3(0,0,0)
  let offset = vec3(0.119,0,0)
  for surface in [rubbedHide(),limewash(),wornWalnut()]:
    doAssert surface.program.glsl != nil and surface.shader == surface.program.host
  # Grain follows the object. Patina on stationary upholstery spans different panels.
  doAssert evalFinish(wornWalnut(),origin,origin).dye == evalFinish(wornWalnut(),origin,offset).dye
  doAssert evalFinish(rubbedHide(),origin,origin).dye != evalFinish(rubbedHide(),origin,offset).dye

# 2b. Validate all reusable cafecraft sculptural geometry builders produce non-empty valid meshes
block:
  let meshes = [
    pulledMugHandle(), picardieTumbler(), feuilletageCroissant(), flakyPastryShard(),
    foldedLinenNapkin(), bistroDemitasseSpoon(), slumpedBoothBolster(0.11, 0.69, 0.08, 0),
    weltPipingCord(0.68), bullnoseCrownRail(1.45), forgedShelfBracket(),
    flutedPendantGallery(), ceramicPourOverDripper(), syrupPourerSpout(),
    espressoGrouphead(), portafilterHandle(), hangingTerracottaPot(), pothosLeafBlade(0.1),
  ]
  for m in meshes:
    doAssert m.vertices.len > 16 and m.triangles.len > 16
  # Verify refractive glassware outer wall normals strictly point OUTWARD (prevent inverted TIR chrome!)
  let pt = picardieTumbler()
  var outerChecked = 0
  for i, p in pt.vertices:
    let r = sqrt(p.x * p.x + p.z * p.z)
    if p.y > 0.068'f32 and p.y < 0.084'f32 and r > 0.0335'f32:
      let radialDot = p.x * pt.normals[i].x + p.z * pt.normals[i].z
      doAssert radialDot > 0.0'f32, "picardieTumbler outer wall normal must point outward, got " & $radialDot
      inc outerChecked
  doAssert outerChecked > 10
  echo "PASS 17 cafecraft sculptural prop geometry builders validated (outward glass normals verified)"

# 3. Verify coffeeHouse assembly builds cleanly and keeps static NEE light triangles deterministic (<= 12)
block:
  var shot = composeShot(Tick(0), worldPoint(0, 0.05, 1.8), worldPoint(0, -0.2, 0))
  shot.coffeeHouse(Tick(0), true)
  var staticEmitterTris = 0
  for p in shot.art.pieces:
    if p.finish.glow[0] + p.finish.glow[1] + p.finish.glow[2] > 0'f32:
      staticEmitterTris += p.mesh.triangles.len
  doAssert shot.art.pieces.len > 150, "expected richly dressed cafe set"
  doAssert staticEmitterTris <= 12, "expected deterministic <=12 static NEE emitter triangles, got " & $staticEmitterTris
  echo "PASS coffeeHouse assembly (" & $shot.art.pieces.len & " pieces, " & $staticEmitterTris & " deterministic NEE emitter tris)"


# Reposing the branches must neither rebuild the room nor change its topology.
block:
  var a = composeShot(Tick(0),worldPoint(0,0,1),worldPoint(0,0,0))
  var b = composeShot(Tick(48000),worldPoint(0,0,1),worldPoint(0,0,0))
  a.coffeeHouse(Tick(0),false)
  b.coffeeHouse(Tick(48000),false)
  doAssert a.art.pieces.len==b.art.pieces.len
  var moved=0
  for i,p in a.art.pieces:
    let q=b.art.pieces[i]
    doAssert p.id.string==q.id.string and p.mesh.triangles.len==q.mesh.triangles.len
    if p.toWorld!=q.toWorld: inc moved
  doAssert moved>0 and moved<a.art.pieces.len
