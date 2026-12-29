import sculpt/[costume,contacts,dynamics]
import ../../examples/outskirts/[ensemble,gestures,principals]

static:
  const cut=blueSolt.panelCut(chest=18,waist=14,hem=19,front=17,blade=15,shortenFront=8)
  doAssert cut.wearer==blueSolt.wearer
  doAssert cut.garment.cloth==blueSolt.garment.cloth
  doAssert cut.garment.support==blueSolt.garment.support
  doAssert cut.garment.pattern==ValeSuit.pattern.withPanelEase(18.0,14.0,19.0,17.0,15.0,8.0)
  doAssert blueSolt.garment.pattern==ValeSuit.pattern
  doAssert not compiles(blueSolt.panelCut(18,14,19,5,15,0))
  doAssert not compiles(blueSolt.panelCut(18,14,19,17,37,0))
  doAssert not compiles(blueSolt.panelCut(18,5,19,17,15,0))
  doAssert not compiles(blueSolt.panelCut(18,14,19,17,15,17))
  doAssert charcoalCorin==costumeFor(corinDace,ValeSuit,tailored,charcoalWool,ShoulderSupport.responsive)
  doAssert blueSolt.garment.support==ShoulderSupport.responsive
  doAssert ValeSuit.cloth==Swatch()
  doAssert suitingStudy[corinDace]==charcoalCorin
  doAssert suitingStudy[avenSolt]==blueSolt
  doAssert suitingStudy[edrinVale].garment==ValeSuit
  doAssert not compiles(block:
    const missing=castWardrobe(charcoalCorin,blueSolt)
    discard missing)
  doAssert not compiles(block:
    const repeated=castWardrobe(blueSolt,charcoalCorin,blueSolt)
    discard repeated)
  doAssert not compiles(block:
    discard dress corinDace:
      fit tailored)
  doAssert not compiles(block:
    discard dress corinDace:
      wear ValeSuit
      wear CorinJacket)
  doAssert not compiles(block:
    discard dress corinDace:
      wear ValeSuit
      fabric midnightSerge
      fabric charcoalWool)
  doAssert not compiles(block:
    discard dress edrinVale:
      wear ValeSuit
      unknown 1)
  doAssert not compiles(block:
    discard dress edrinVale:
      wear ValeSuit
      fabric uniform)
  doAssert not compiles(block:
    discard dress edrinVale:
      wear ValeSuit
      physics imagined)
  const loose=dress edrinVale:
    fit relaxedFit
    wear SoltUniform
    physics contoured
  doAssert loose.garment.support==ShoulderSupport.contoured
  doAssert loose.garment.pattern.waistEase==SoltUniform.pattern.waistEase+9
  doAssert costumeFor(avenSolt,CorinJacket,closeFit).garment.pattern.chestEase==9

# Only change the lengths cut from the front. Identical support surfaces
# must allow different settled panels, including after seeking backwards.
block:
  func still(t:Tick):TorsoPose=TorsoPose(collar:identity[Local,Local]())
  # Isolate length from the reactive shoulder pads in the everyday outfit.
  const fixed=costumeFor(avenSolt,ValeSuit,physics=ShoulderSupport.contoured)
  const untrimmed=fixed.panelCut(18,14,19,17,15,0)
  const trimmed=fixed.panelCut(18,14,19,17,15,8)
  let a=untrimmed.prepareDrape(builds,still,sleevePhysics=false)
  let b=trimmed.prepareDrape(builds,still,sleevePhysics=false)
  let original=a.sampleDrape(Tick(0))
  let revised=b.sampleDrape(Tick(0))
  doAssert original.body==revised.body
  var travel=0'f32
  for j in 8..waistRow:
    let i=j*drapeCols
    travel=max(travel,length(original.garment[i]-revised.garment[i]))
  doAssert travel>0.0005
  discard b.sampleDrape(Tick(2400))
  doAssert b.sampleDrape(Tick(0)).garment==revised.garment

for invalid in [NaN.float32,Inf.float32,0'f32,2.5'f32]:
  var caught=false
  try:discard suiting(vec3(0.1,0.2,0.3),weight=invalid)
  except ValueError:caught=true
  doAssert caught
echo "PASS wardrobe declarations, fit, material checks and cast coverage"

# Use the same moving body for different cuts and cloths. The application
# must not silently restore the performer's usual garment when rendering.
func part(s:Sculpture,name:string):Piece =
  for piece in s.pieces:
    if piece.id.string==name:return piece
  raise newException(ValueError,"Missing piece " & name)

let green=rehearse(corinDace)
let brown=rehearse(costumeFor(corinDace,ValeSuit))
let gray=rehearse(charcoalCorin)
let at=Tick(52000)
let a=green.sampleDrape(at)
let b=brown.sampleDrape(at)
let c=gray.sampleDrape(at)
doAssert a.wornCut==shawl and b.wornCut==tweed and c.wornCut==tweed
doAssert c.wornFabric==charcoalWool and b.wornFabric==Swatch()
doAssert b.body[0]==c.body[0] and b.body[^1]==c.body[^1]
doAssert b.garment!=c.garment and b.sleevePoints!=c.sleevePoints
let view=gestureShot(corinDace,at,c).art
for name in ["/coat","/tailoring/sleeve-1","/tailoring/sleeve1","/tailoring/lapel1/face"]:
  let piece=view.part(name)
  doAssert piece.finish.base==coatCloth(tweed,charcoalWool).base
  doAssert piece.mesh.varying.len==piece.mesh.vertices.len
doAssert view.part("/tailoring/bib").finish.base!=view.part("/coat").finish.base
doAssert view.surfaceGap("/tailoring/tie","/tailoring/knot").toFloat32<0.00001
discard gray.sampleDrape(Tick(2200))
doAssert gray.sampleDrape(at).garment==c.garment
doAssert green.sampleDrape(at).garment==a.garment
echo "PASS independent solvers, swatch transfer, shader binding, tie and rewind"

let reach=rehearse(blueSolt)
for n in [0,11,35,55,71]:
  let t=Tick(n*2000)
  let d=reach.sampleDrape(t)
  let shot=gestureShot(avenSolt,t,d).art
  doAssert d.report.metrics.maxPenetration<0.00001
  doAssert shot.surfaceGap("/right/flesh","/coat").toFloat32>0.005
  doAssert shot.surfaceGap("/tailoring/tie","/tailoring/knot").toFloat32<0.00001
echo "PASS transferred suit with the raised hand and moving cuff"
