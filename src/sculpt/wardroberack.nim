## Unbound wardrobe pieces. Only dressing a performer starts a simulation.
import std/macros
import ./costume, ./procession, ./motion
import ../../cg/universal_named_directives_nim/src/named_directives_lib
export costume, procession
export motion.variation, motion.Variation

type
  UpperPiece* = object
    garment:Garment
    trim:GarmentDetail
  TrouserPiece* = object
    pattern:TrouserPattern
    dye:Vec3
  Headwear* {.pure.}=enum bare, beanie
  ShoePair* = object
    style:ShoeStyle
    dye:Vec3
    roughness:float32
  Outfit* = object
    top:UpperPiece
    bottom:TrouserPiece
    pair:ShoePair
    inner:ShirtPiece
    front:CoatFront
    cap:Headwear

func checkDye(dye:Vec3) =
  for channel in 0..2:
    if dye[channel] notin 0'f32..1'f32:raise newException(ValueError,"Invalid wardrobe dye")

func upperPiece*(wear:Garment,fit:FitProfile,fabric:Swatch,
                 detail=GarmentDetail.standard):UpperPiece =
  checkDetail(wear.cut,detail)
  UpperPiece(garment:garment(wear.cut,wear.pattern.withFitProfile(fit),fabric,wear.support),trim:detail)

func tailoredBodice*(top:UpperPiece,draft:PrincessCut):UpperPiece =
  result=top
  let g=top.garment
  result.garment=garment(g.cut,g.pattern.withPrincess(draft),g.cloth,g.support)

macro princessSeams*(top,body:untyped):untyped =
  ## Compile only the pattern. The rack piece may be selected at runtime.
  let recipe=directiveCall(bindSym"princessCut",body,["intake","balance","flare","band"],[])
  result=quote do:
    block:
      const draft=`recipe`
      tailoredBodice(`top`,draft)

func trouserPiece*(pattern:TrouserPattern,dye:Vec3):TrouserPiece =
  if pattern==TrouserPattern():raise newException(ValueError,"Missing trouser pattern")
  checkDye(dye)
  TrouserPiece(pattern:pattern,dye:dye)

func shoePair*(dye:Vec3,roughness=0.36'f32,style=ShoeStyle.oxford):ShoePair =
  checkDye(dye)
  if roughness notin 0.05'f32..1'f32:raise newException(ValueError,"Invalid shoe roughness")
  ShoePair(dye:dye,roughness:roughness,style:style)

func assemble*(upper:UpperPiece,trousers:TrouserPiece,shoes:ShoePair,
               shirt=ShirtPiece(),front=CoatFront.buttoned):Outfit =
  if upper==UpperPiece() or trousers==TrouserPiece() or shoes==ShoePair():
    raise newException(ValueError,"A complete look needs a top, trousers and shoes")
  if shirt!=ShirtPiece() and upper.garment.cut notin {flight,uniform}:
    raise newException(ValueError,"An independent shirt requires a field or chore coat")
  if shirt==ShirtPiece() and front!=CoatFront.buttoned:
    raise newException(ValueError,"An open front requires a shirt")
  Outfit(top:upper,bottom:trousers,pair:shoes,inner:shirt,front:front)

func topPiece*(look:Outfit):UpperPiece=look.top
func legPiece*(look:Outfit):TrouserPiece=look.bottom
func footwear*(look:Outfit):ShoePair=look.pair

func shoeStyle*(look:Outfit):ShoeStyle=look.pair.style
func headwear*(look:Outfit):Headwear=look.cap
func innerShirt*(look:Outfit):ShirtPiece=look.inner
func coatFront*(look:Outfit):CoatFront=look.front

func changePieces*(base:Outfit,upper=base.top,trousers=base.bottom,shoes=base.pair,
                   fit=FitProfile(),fabric=upper.garment.cloth,
                   shirt=base.inner,front=base.front,
                   sleeves=upper.garment.pattern.sleeveLength,legs=trousers.pattern.legLength,
                   headwear=base.cap):Outfit =
  ## A new top brings its own fabric and cut unless explicitly redirected.
  result=assemble(upper,trousers,shoes,shirt,front)
  let g=upper.garment
  let pattern=if fit==FitProfile():g.pattern else:g.pattern.withFitProfile(fit)
  result.top.garment=garment(g.cut,pattern.withSleeveLength(sleeves),fabric,g.support)
  result.bottom.pattern=trousers.pattern.hemmed(legs)
  result.cap=headwear

macro restyle*(base,body:untyped):untyped =
  ## Evaluate even a runtime rack draw only once before applying overrides.
  let original=genSym(nskLet,"original")
  let change=directiveCall(bindSym"changePieces",body,[],["upper","trousers","shoes","fit","fabric","shirt","front","sleeves","legs","headwear"],original)
  result=quote do:
    block:
      let `original`=`base`
      `change`

func drawOutfit*(key:Variation,uppers:openArray[UpperPiece],
                 trousers:openArray[TrouserPiece],shoes:openArray[ShoePair]):Outfit =
  ## Channel per slot. A singleton pool locks one item without changing the others.
  if min(uppers.len,min(trousers.len,shoes.len))==0:
    raise newException(ValueError,"Empty wardrobe pool")
  template pick(pool:untyped,channel:static[uint32]):untyped =
    pool[min(pool.high,int(key.draw(channel)*pool.len.float32))]
  assemble(pick(uppers,0'u32),pick(trousers,1'u32),pick(shoes,2'u32))

func makeOutfit*(wear:Garment,fit:FitProfile,fabric:Swatch,trousers,shoes:Vec3,
                 leg=trouserPattern(),detail=GarmentDetail.standard):Outfit =
  assemble(upperPiece(wear,fit,fabric,detail),trouserPiece(leg,trousers),shoePair(shoes))

macro outfit*(body:untyped):untyped =
  ## Require a complete, checked outfit even outside a const block.
  let make=directiveCall(bindSym"makeOutfit",body,["wear","fit","fabric","trousers","shoes"],["leg","detail"])
  result=quote do:
    block:
      const look=`make`
      look

func outerGarment*(look:Outfit):Garment =
  ## Bind the upper garment for the ordinary torso simulation.
  var outer=look.top.garment
  if look.inner!=ShirtPiece():outer.pattern=outer.pattern.withShirt(look.inner,look.front)
  outer

func onActor*[A:enum](look:Outfit,actor:A):Costume[A] =
  costumeFor(actor,look.outerGarment)

func legPattern*(look:Outfit):TrouserPattern=look.bottom.pattern
func details*(look:Outfit):GarmentDetail=look.top.trim
func trouserFinish*(look:Outfit):Finish=enamel(look.bottom.dye,0,0.84,sheen=0.18)
func shoeFinish*(look:Outfit):Finish=enamel(look.pair.dye,0,look.pair.roughness)
