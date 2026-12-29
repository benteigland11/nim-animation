## One rack shared by every performer. Select a look independently of casting.
import std/strutils
import sculpt/wardroberack
from ./ensemble import ValeSuit, CorinJacket, SoltUniform
from ./passage import everydayKnit, softJacket, businessSuit

const
  loungeCoat = garment(tweed,ValeSuit.pattern.withCanvas(9,4,29).withSuitFinish(),
    support=ShoulderSupport.responsive)
  loungeFit = fitProfile(chest=17,waist=7,hem=11,front=9,blade=11,shortenFront=8,
    sleeve=4,crown=2.92,underarm=5.39,scye=0.55,roll=8)
  knit=garment(pullover,support=ShoulderSupport.responsive)
  canvas=garment(uniform,SoltUniform.pattern,support=ShoulderSupport.responsive)
  fieldBlock=patterns[flight].withShoulderEase(9,14,6)
  cardiganBase=garment(shawl,CorinJacket.pattern,support=ShoulderSupport.responsive)
  workFit* = fitProfile(chest=22,waist=21,hem=21,front=14,blade=17,shortenFront=7,
    sleeve=8,crown=2.93,underarm=5.54,scye=0.59,roll=4)
  choreFit* = fitProfile(chest=24,waist=25,hem=24,front=15,blade=18,shortenFront=4,
    sleeve=12,crown=2.93,underarm=5.58,scye=0.60,roll=4)
  blouson* = fitProfile(chest=19,waist=17,hem=14,front=11,blade=15,shortenFront=10,
    sleeve=8,crown=2.91,underarm=5.46,scye=0.60,roll=4)
  denim=trouserPattern(15,0.56,bend=0.008,line=trouserLine(388,456,0,9))
  slacks=trouserPattern(14,0.43,line=trouserLine(360,440,5,4))
  twill=trouserPattern(17,0.53,line=trouserLine(430,486,1,10))
  oxblood=vec3(0.086,0.018,0.014)
  walnut=vec3(0.116,0.046,0.020)
  black=vec3(0.015,0.012,0.012)

type
  Look* = enum breton, chore, varsity, field, cardigan, graphite
  PantsId* {.pure.} = enum sand, indigo, washed, bark, oatmeal, charcoal
  ShoesId* {.pure.} = enum walnut, oxblood, black, suede
  ClothId* {.pure.} = enum navy, clay, pine, olive, plum, graphite, cream
  ShirtId* {.pure.} = enum ivory, rust, marine
  FitId* {.pure.} = enum everyday, work, blouson, soft, business, roomy

const
  fabrics* :array[ClothId,Swatch]=[
    suiting(vec3(0.018,0.049,0.092),weight=0.88,flex=1.32),
    suiting(vec3(0.43,0.108,0.046),SuitWeave.twill,weight=1.15,flex=1.12,stretch=1.2,grip=1.35),
    suiting(vec3(0.022,0.116,0.080),weight=1.31,flex=0.72),
    suiting(vec3(0.165,0.182,0.086),SuitWeave.twill,weight=1.10,flex=0.55,stretch=0.55,grip=0.72),
    suiting(vec3(0.207,0.042,0.105),SuitWeave.herringbone,weight=0.89,flex=1.42),
    charcoalWool,
    suiting(vec3(0.61,0.482,0.31),SuitWeave.twill,weight=0.94,flex=1.18)]
  shirts* :array[ShirtId,ShirtPiece]=[
    shirtPiece(suiting(vec3(0.76,0.68,0.52),weight=0.84,flex=1.7,stretch=2.1,grip=0.72),ease=9,shortenFront=14,
      sleeves=shirtSleeve(ease=3,gap=3.5,cuff=12)),
    shirtPiece(suiting(vec3(0.43,0.095,0.047),weight=1.12,flex=0.65,stretch=0.7,grip=1.3),ShirtStyle.henley,ease=14,
      sleeves=shirtSleeve(ease=6,gap=5.5,cuff=8)),
    shirtPiece(suiting(vec3(0.025,0.063,0.115),weight=0.96,flex=1.12,stretch=1.4),ShirtStyle.striped,ease=11,
      shortenFront=6,sleeves=shirtSleeve(ease=4.5,gap=4.5,cuff=15))]
  fits* :array[FitId,FitProfile]=[everydayKnit,workFit,blouson,softJacket,businessSuit,choreFit]
  jersey* = upperPiece(knit,everydayKnit,fabrics[ClothId.cream])
  tops* :array[Look,UpperPiece]=[
    upperPiece(knit,everydayKnit,fabrics[ClothId.navy],GarmentDetail.breton),
    upperPiece(canvas,choreFit,fabrics[ClothId.clay],GarmentDetail.chore),
    upperPiece(garment(pullover,knit.pattern.withCanvas(5,2,4),support=ShoulderSupport.responsive),
      blouson,fabrics[ClothId.pine],GarmentDetail.varsity),
    upperPiece(garment(flight,fieldBlock.withCanvas(3,0,26).withTurnDown(fall=39,spread=60),
      support=ShoulderSupport.responsive),workFit,fabrics[ClothId.olive],GarmentDetail.field),
    upperPiece(cardiganBase,softJacket,fabrics[ClothId.plum],GarmentDetail.cardigan),
    upperPiece(loungeCoat,loungeFit,charcoalWool,GarmentDetail.evening)]
  bottoms* :array[PantsId,TrouserPiece]=[
    trouserPiece(twill,vec3(0.36,0.26,0.152)),
    trouserPiece(denim,vec3(0.035,0.064,0.097)),
    trouserPiece(denim,vec3(0.071,0.099,0.138)),
    trouserPiece(twill,vec3(0.065,0.051,0.037)),
    trouserPiece(slacks,vec3(0.412,0.341,0.251)),
    trouserPiece(slacks,vec3(0.034,0.041,0.054))]
  trainers* = shoePair(vec3(0.046,0.081,0.114),0.82,ShoeStyle.trainer)
  pairsOfShoes* :array[ShoesId,ShoePair]=[
    shoePair(walnut),shoePair(oxblood),shoePair(black),shoePair(vec3(0.34,0.196,0.083),0.78)]

func selectPieces*(top:Look,bottom:PantsId,pair:ShoesId):Outfit =
  assemble(tops[top],bottoms[bottom],pairsOfShoes[pair])

# Preserve the six named continuity choices and the old collar study.
const
  bretonKnit* = selectPieces(breton,PantsId.sand,ShoesId.walnut)
  clayChore* = selectPieces(chore,PantsId.indigo,ShoesId.walnut)
  pineVarsity* = selectPieces(varsity,PantsId.washed,ShoesId.oxblood)
  oliveField* = selectPieces(field,PantsId.bark,ShoesId.walnut)
  plumCardigan* = selectPieces(cardigan,PantsId.oatmeal,ShoesId.oxblood)
  graphiteSuit* = selectPieces(graphite,PantsId.charcoal,ShoesId.black)
  collection*:array[Look,Outfit]=[bretonKnit,clayChore,pineVarsity,oliveField,plumCardigan,graphiteSuit]
  fieldStandControl* = outfit:
    wear garment(flight,fieldBlock,support=ShoulderSupport.responsive)
    fit workFit
    fabric fabrics[ClothId.olive]
    detail GarmentDetail.field
    trousers vec3(0.065,0.051,0.037)
    leg twill
    shoes walnut

func fromRack*(choice:string):Outfit =
  ## A saved name or top/trousers/shoes[/fabric[/fit]]. A dash keeps the cut's cloth.
  let cuts=choice.split('@')
  if cuts.len>1:
    let hem=cuts[1].split('/')
    if cuts.len!=2 or hem.len notin 2..3:raise newException(ValueError,"Expected @sleeves/legs[/headwear]")
    return restyle fromRack(cuts[0]):
      sleeves parseEnum[SleeveLength](hem[0])
      legs parseEnum[LegLength](hem[1])
      headwear (if hem.len==3:parseEnum[Headwear](hem[2]) else:Headwear.bare)
  let layers=choice.split('+')
  if layers.len>1:
    let shirt=layers[1].split('/')
    if layers.len!=2 or shirt.len!=2:
      raise newException(ValueError,"Expected look+shirt/buttoned or look+shirt/unbuttoned")
    return restyle fromRack(layers[0]):
      shirt shirts[parseEnum[ShirtId](shirt[0])]
      front parseEnum[CoatFront](shirt[1])
  let parts=choice.split('/')
  if parts.len==1:return collection[parseEnum[Look](choice)]
  if parts.len notin 3..5:
    raise newException(ValueError,"Expected top/trousers/shoes[/fabric[/fit]]")
  let upper=if parts[0]=="jersey":jersey else:tops[parseEnum[Look](parts[0])]
  let pair=if parts[2]=="trainers":trainers else:pairsOfShoes[parseEnum[ShoesId](parts[2])]
  result=assemble(upper,bottoms[parseEnum[PantsId](parts[1])],pair)
  if parts.len>=4 and parts[3]!="-":
    result=restyle result:
      fabric fabrics[parseEnum[ClothId](parts[3])]
  if parts.len==5:
    result=restyle result:
      fit fits[parseEnum[FitId](parts[4])]

func streetClothes*(seed:uint32,actorId:int):Outfit =
  ## Give extras casual layers and keep each choice stable over a story day.
  drawOutfit(variation(seed,actorId),[tops[breton],tops[chore],tops[varsity],tops[field]],
    [bottoms[PantsId.indigo],bottoms[PantsId.washed],bottoms[PantsId.sand]],
    [pairsOfShoes[ShoesId.walnut],pairsOfShoes[ShoesId.suede]])
