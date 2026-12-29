import sculpt/[wardroberack,recovery,contacts]
import ../../examples/outskirts/[collection,passage,principals,arm_pass,steady,regain]

static:
  const denimField=restyle oliveField:
    trousers clayChore.legPiece
    shoes graphiteSuit.footwear
  doAssert denimField==fromRack("field/indigo/black")
  doAssert denimField.topPiece==oliveField.topPiece
  doAssert denimField.legPattern==clayChore.legPattern
  doAssert denimField.shoeFinish.base==graphiteSuit.shoeFinish.base
  doAssert not compiles(block:
    discard restyle oliveField:
      shoes pineVarsity.topPiece)
  doAssert not compiles(block:
    discard restyle oliveField:
      upper tops[breton]
      upper tops[Look.field])
  doAssert not compiles(block:
    discard restyle oliveField:
      hat tops[Look.field])

template rejects(expr:untyped) =
  block:
    var rejected=false
    try:discard expr
    except ValueError:rejected=true
    doAssert rejected

rejects assemble(UpperPiece(),oliveField.legPiece,oliveField.footwear)
rejects assemble(tops[Look.field],TrouserPiece(),oliveField.footwear)
rejects assemble(tops[Look.field],oliveField.legPiece,ShoePair())
rejects shoePair(vec3(0,0,0),NaN.float32)
rejects drawOutfit(variation(4,3),[],bottoms,pairsOfShoes)
for bad in ["","field/sand","field/sand/cream","field/sand/walnut//work",
            "field/sand/walnut/olive/bad","field/sand/walnut/-/soft/extra"]:
  rejects fromRack(bad)

var picks=0
proc choose():Outfit =
  inc picks
  bretonKnit
let redirected=restyle choose():
  upper tops[Look.field]
doAssert picks==1
doAssert redirected.topPiece==oliveField.topPiece and redirected.legPiece==bretonKnit.legPiece
for top in Look:
  doAssert fromRack($top)==collection[top]
  for bottom in PantsId:
    for pair in ShoesId:
      let look=fromRack($top & "/" & $bottom & "/" & $pair)
      doAssert look.topPiece==tops[top] and look.legPiece==bottoms[bottom] and look.footwear==pairsOfShoes[pair]
      for actor in Player:
        doAssert look.onActor(actor).wearer==actor
        doAssert look.onActor(actor).garment==collection[top].onActor(actor).garment

var varied=false
for i in 0..<64:
  let key=variation(144,i)
  let pick=drawOutfit(key,tops,bottoms,pairsOfShoes)
  let held=drawOutfit(key,[tops[Look.field]],bottoms,pairsOfShoes)
  doAssert held.topPiece==tops[Look.field] and held.legPiece==pick.legPiece and held.footwear==pick.footwear
  if pick!=drawOutfit(variation(144,0),tops,bottoms,pairsOfShoes):varied=true
  doAssert streetClothes(200,i)==streetClothes(200,i)
doAssert varied
echo "PASS 144 combinations, actor transfer, locked channels and invalid entries"

# Same free take, two independent drapes. Only the upper swatch changes.
let base=fromRack("field/indigo/suede")
let alternate=fromRack("field/indigo/suede/navy")
let alteredFit=fromRack("field/indigo/suede/-/blouson")
let original=base.onActor(edrinVale).garment
doAssert alteredFit.onActor(edrinVale).garment.pattern==original.pattern.withFitProfile(blouson)
doAssert alternate.onActor(edrinVale).garment.pattern==original.pattern
doAssert alternate.onActor(edrinVale).garment.cloth==fabrics[ClothId.navy]
let free=steadyBody(edrinVale,armPass(edrinVale,walkingIntent(manners[edrinVale])),frameCount=durationFrames)
let a=free.dressed(base)
let b=free.dressed(alternate)
doAssert a.free==b.free and a.wardrobe!=b.wardrobe and a.pants!=b.pants
for n in [52,63,79]:
  let tick=Tick(n*2000)
  let first=a.sampleDrape(tick)
  let second=b.sampleDrape(tick)
  doAssert first.wornFabric==original.cloth and second.wornFabric==fabrics[ClothId.navy]
  doAssert first.garment!=second.garment
  for rig in [a,b]:
    var art:Sculpture
    art.addWalker(edrinVale,tick,rig)
    doAssert art.surfaceGap("/edrinVale/tunic","/edrinVale/seat").toFloat32>0
    doAssert art.surfaceGap("/edrinVale/cast/face","/edrinVale/tailoring/turnDown").toFloat32>0
echo "PASS two cloth responses on a shared performance"
