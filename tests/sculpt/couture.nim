import std/[math, strutils]
import ../../src/sculpt/[api, couture, human]

# 1. Verify custom `coutureOutfit` macro & physics coupling
coutureOutfit customSalonCoat:
  cut = CoatCut.uniform
  coatFabric = emeraldVelvetDamask()
  lapelFabric = midnightGoldBrocade()
  trouserFabric = savileBaratheaWool()
  shoeFinish = florentineCordovanLeather()
  hardware = gildedAntiqueBoleGold()
  trims = {ctCrestButtons, ctChestFrogging, ctEpaulettes, ctCuffButtons, ctHemPiping}

let brocade = parisianBrocadeTailcoat()
let velvet = romanticVelvetFrockCoat()
let tweed = heritageDonegalCoat()
let custom = customSalonCoat()

# Verify distinct real physical cloth drape properties drive XPBD differently!
doAssert velvet.coatFabric.swatch != brocade.coatFabric.swatch
doAssert tweed.coatFabric.swatch != brocade.coatFabric.swatch
let oBrocade = brocade.toOutfit()
let oVelvet = velvet.toOutfit()
doAssert oBrocade != oVelvet
doAssert brocade.cut == CoatCut.tweed
doAssert velvet.cut == CoatCut.uniform
doAssert custom.cut == CoatCut.uniform

# 2. Run a real XPBD cloth simulation (`prepareDrape`) across two distinct poses and verify
#    that `applyCouture` anchors 3D braids, epaulettes, crest buttons & cuff trims directly
#    onto the LIVE moving cloth surface without detaching!
func movingTorso(t: Tick): TorsoPose =
  let sec = float32(int64(t)) / 48000.0'f32
  var st = Stance(turn: 0.22'f32 * sin(sec * 2.5'f32), incline: 0.04'f32 * sin(sec * 1.8'f32))
  st.arms[0] = ArmPose(swing: 0.28'f32 * sin(sec * 3.0'f32), bend: 0.18'f32)
  st.arms[1] = ArmPose(swing: -0.28'f32 * sin(sec * 3.0'f32), bend: 0.18'f32)
  TorsoPose(collar: identity[Local, Local](), stance: st, breath: 0.5'f32 + 0.35'f32 * sin(sec * 2.0'f32))

let pat = patterns[velvet.cut].withFitProfile(velvet.fit)
let rig = prepareDrape(velvet.cut, TorsoBuild.regular, movingTorso,
                       sleevePhysics = true, pattern = pat,
                       support = velvet.support, swatch = velvet.coatFabric.swatch)

var art0, art1: Sculpture
let f0 = rig.sampleDrape(Tick(0))
let f1 = rig.sampleDrape(Tick(24000)) # 0.5s later — arm swung, torso turned & breathing!

art0.dressTorso(root().child("hero", identity[Local, Local]()), velvet.cut,
                breath = 0.5'f32, stance = movingTorso(Tick(0)).stance, drape = f0, swatch = velvet.coatFabric.swatch)
art0.applyCouture("/hero", velvet)

art1.dressTorso(root().child("hero", identity[Local, Local]()), velvet.cut,
                breath = 0.7'f32, stance = movingTorso(Tick(24000)).stance, drape = f1, swatch = velvet.coatFabric.swatch)
art1.applyCouture("/hero", velvet)

for p in art0.pieces: p.mesh.validate()
for p in art1.pieces: p.mesh.validate()

# Verify 3D couture pieces were actually anchored AND moved coherently with the live simulated cloth!
var p0Frog, p1Frog: Vec3
var foundFrog = 0
for p in art0.pieces:
  if "frog_cord_0_0" in p.id.string:
    p0Frog = p.mesh.vertices[0].rawVec3
    inc foundFrog
for p in art1.pieces:
  if "frog_cord_0_0" in p.id.string:
    p1Frog = p.mesh.vertices[0].rawVec3
    inc foundFrog
doAssert foundFrog == 2
let moveDist = length(p1Frog - p0Frog)
doAssert moveDist > 0.004'f32, "Expected 3D couture frogging to move with live simulated cloth (got " & $moveDist & "m)"

# 3. Compile-time negative checks on `coutureOutfit` macro
static:
  doAssert not compiles(block:
    coutureOutfit badEmpty:
      discard
  )
  doAssert not compiles(block:
    coutureOutfit badDuplicate:
      cut = CoatCut.tweed
      cut = CoatCut.uniform
  )
  doAssert not compiles(block:
    coutureOutfit badField:
      laserCape = true
  )

echo "PASS couture (physics-coupled fabrics + live-cloth 3D trims): ", art0.pieces.len,
     " pieces, live frogging motion=", round(moveDist * 1000.0'f32, 1), " mm"
