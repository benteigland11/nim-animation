import ../../src/sculpt/[api, craft, craft_materials]

# 1. Custom compile-time checked craftMaterial declarations
craftMaterial testBronze:
  archetype = maVerdigrisBronze
  baseColor = vec3(0.14, 0.10, 0.06)
  patinaColor = vec3(0.15, 0.45, 0.36)
  wearColor = vec3(0.84, 0.66, 0.28)
  age = 0.85
  patina = 0.80

craftMaterial testVelvet:
  archetype = maSilkVelvet
  baseColor = vec3(0.28, 0.02, 0.03)
  sheenColor = vec3(0.75, 0.14, 0.12)
  pileDepth = 0.82

# 2. Compile-time negative checks: out-of-range bounds & unknown archetypes fail at `nim c`!
static:
  doAssert not compiles(block:
    craftMaterial badAge:
      archetype = maVerdigrisBronze
      age = 1.5
  )
  doAssert not compiles(block:
    craftMaterial badArchetype:
      archetype = maPlasticToy
      age = 0.5
  )
  doAssert not compiles(block:
    craftMaterial missingArchetype:
      age = 0.5
  )

# 3. Evaluate all 12 built-in museum presets + verify physical patina response (edgeWear vs crevice)
proc evalAt(fin: Finish, pos, nrm, varAttr: Vec3, facing = 0.8'f32): SurfaceResponse =
  result = SurfaceResponse(
    dye: fin.base, roughness: fin.roughness, metal: fin.metal,
    coat: fin.coat, coatRoughness: fin.coatRoughness, sheen: fin.sheen,
    sss: fin.sss, sssRadius: fin.sssRadius, refract: fin.refract, ior: fin.ior,
    abbe: fin.abbe, filmThicknessNm: fin.filmThicknessNm, filmIor: fin.filmIor,
    opacity: 1'f32, normal: Normal[World](nrm)
  )
  let sp = ShadingPoint(
    position: worldPoint(pos[0], pos[1], pos[2]),
    local: localPoint(pos[0], pos[1], pos[2]),
    normal: Normal[World](nrm),
    view: Direction[World](vec3(0, 0, 1)),
    worldToLocal: identity[World, Local](),
    varying: varAttr,
    facing: facing
  )
  fin.shader(sp, result)

let presets = [
  rodinVerdigrisBronze(), hammeredRepousseCopper(), emeraldMajolicaGlaze(),
  cobaltDelftMajolica(), verdeAlpiMarble(), neroMarquinaMarble(),
  imperialRedPorphyry(), burledFrenchWalnut(), crimsonSilkVelvet(),
  royalGoldDamask(), tuftedOxbloodLeather(), cathedralJewelGlass()
]
for fin in presets:
  let r = evalAt(fin, vec3(0.3, 0.7, 0.2), vec3(0, 0, 1), vec3(0.5, 0.2, 0.1))
  doAssert isFinite(r.dye) and isFinite(r.normal.rawVec3)
  doAssert r.roughness >= 0'f32 and r.roughness <= 1'f32

# Verify bronze transitions from gleaming metallic edge -> matte dielectric verdigris hollow!
let bzEdge = evalAt(rodinVerdigrisBronze(), vec3(0.2, 0.4, 0.1), vec3(0, 0, 1), vec3(0.95, 0.0, 0.0))
let bzHollow = evalAt(rodinVerdigrisBronze(), vec3(0.2, 0.4, 0.1), vec3(0, 1, 0), vec3(0.0, 0.95, 0.90))
doAssert bzEdge.metal > 0.75'f32 and bzHollow.metal < 0.35'f32
doAssert bzHollow.dye[1] > bzHollow.dye[0], "Verdigris crevice should shift green/turquoise"

# Verify majolica breaks matte terracotta on sharp edges vs glossy jewel glaze in hollows!
let mjEdge = evalAt(emeraldMajolicaGlaze(), vec3(0.2, 0.4, 0.1), vec3(0, 0, 1), vec3(0.95, 0.0, 0.0))
let mjHollow = evalAt(emeraldMajolicaGlaze(), vec3(0.2, 0.4, 0.1), vec3(0, 0, 1), vec3(0.0, 0.90, 0.85))
doAssert mjEdge.coat < 0.30'f32 and mjHollow.coat > 0.80'f32
doAssert mjEdge.dye[0] > mjEdge.dye[1], "Exposed edge should reveal warm reddish terracotta clay"

# Verify velvet grazing Fresnel glow increases strongly at grazing angle vs head-on!
let vvHead = evalAt(crimsonSilkVelvet(), vec3(0.2, 0.4, 0.1), vec3(0, 0, 1), vec3(0.0, 0.0, 0.0), facing = 0.95'f32)
let vvGraze = evalAt(crimsonSilkVelvet(), vec3(0.2, 0.4, 0.1), vec3(0, 0, 1), vec3(0.0, 0.0, 0.0), facing = 0.12'f32)
doAssert vvGraze.dye[0] > vvHead.dye[0] * 1.4'f32, "Silk velvet must glow brighter at grazing angles"

# Verify new orthogonal primitives: sandblastedDesertSteel, weatheredForgedIron, crackedBrazierEmbers!
let stEdge = evalAt(sandblastedDesertSteel(), vec3(0.2, 0.4, 0.1), vec3(0, 0, 1), vec3(0.95, 0.0, 0.0))
let stCrev = evalAt(sandblastedDesertSteel(), vec3(0.2, 0.4, 0.1), vec3(0, 1, 0), vec3(0.0, 0.95, 0.90))
doAssert stEdge.metal > 0.70'f32 and stCrev.metal < 0.45'f32, "Desert sandDust must pack matte silica into crevices"
doAssert stCrev.dye[0] > stCrev.dye[2], "Crevice sand dust should shift warm ochre/amber"

let irEdge = evalAt(weatheredForgedIron(), vec3(0.2, 0.4, 0.1), vec3(0, 0, 1), vec3(0.95, 0.0, 0.0))
let irCrev = evalAt(weatheredForgedIron(), vec3(0.2, 0.4, 0.1), vec3(0, 0, 1), vec3(0.0, 0.95, 0.90))
doAssert irEdge.metal > irCrev.metal, "Forged iron should oxidize into matte rust/soot in crevices"

var minEmberGlow = 1e9'f32
var maxEmberGlow = 0'f32
let embFin = crackedBrazierEmbers()
for k in 0..<16:
  let r = evalAt(embFin, vec3(float32(k) * 0.037'f32, 0.15'f32, float32(k) * 0.029'f32),
                 vec3(0, 1, 0), vec3(0.1, 0.5, 0.2))
  doAssert isFinite(r.emission) and isFinite(r.dye)
  minEmberGlow = min(minEmberGlow, r.emission[0])
  maxEmberGlow = max(maxEmberGlow, r.emission[0])
doAssert maxEmberGlow > minEmberGlow + 0.5'f32, "crackedBrazierEmbers must vary between dark charcoal crust and glowing fissures"

# Verify sculptural museum vessels & carved bench geometry validate cleanly
var gallery: Sculpture
let rootM = root().child("gallery", moveBy(0, 0, 0))
gallery.addBaroqueUrn(rootM.child("urn", moveBy(-1, 0, 0)), 0.72'f32, rodinVerdigrisBronze(), craftGildedBronze())
gallery.addCarvedGalleryBench(rootM.child("bench", moveBy(1, 0, 0)), 1.24'f32, 0.56'f32, 0.44'f32,
                              burledFrenchWalnut(), crimsonSilkVelvet(), craftGildedBronze())
for p in gallery.pieces: p.mesh.validate()

echo "PASS craft_materials: 15 museum/adventure presets + patina physics + ", gallery.pieces.len, " vessel/bench pieces"
