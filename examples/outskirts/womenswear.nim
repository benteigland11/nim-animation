## Three adult fittings. The identity, measurements, hair and wardrobe
## can all be changed independently.
import sculpt/fittedcast
import ./adult, ./mira, ./collection
export fittedcast

type Woman* {.pure.} = enum miraSen, lenaHart, inesVale
const
  names* = ["Mira Sen","Lena Hart","Ines Vale"]
  waves* = groom:
    cut waistLength
    lengthMm 465
    texture looseWaves
    part left
    highlights chestnut
    clumping 0.73
    layers 0.46
    frizz 0.14
    flyaways 0.026
    seed 376
  smooth* = groom:
    cut waistLength
    lengthMm 540
    part center
    layers 0.26
    clumping 0.54
    highlights honey
    frizz 0.08
    flyaways 0.014
    seed 941
  curls* = groom:
    cut shoulderLength
    lengthMm 382
    part right
    texture ringlets
    layers 0.44
    clumping 0.86
    frizz 0.26
    flyaways 0.044
    seed 127
  miraBlock = measurements:
      build TorsoBuild.regular
      torso fittedTorso(TorsoBuild.regular,318,235,276,226,272,232,693,364).
        fitHips(224,555).fitNeck(315).withFigure(figureShape(48,151,154,-23,0.83))
      standing (1555'f32,853'f32,466'f32)
      stride walkStyle(0.505,0.14,0.195,0.024,carriage=armCarriage(room=38,hang=0.58))
  lenaBlock = measurements:
      build TorsoBuild.longWaisted
      torso fittedTorso(TorsoBuild.longWaisted,336,243,291,243,282,246,722,354).
        fitHips(215,534).fitNeck(325).withFigure(figureShape(37,158,162,-17,0.87))
      standing (1636'f32,913'f32,495'f32)
      stride walkStyle(0.556,0.62,0.226,0.019,carriage=armCarriage(room=32,hang=0.54))
  inesBlock = measurements:
      build TorsoBuild.regular
      torso fittedTorso(TorsoBuild.regular,328,228,266,220,298,266,672,383).
        fitHips(253,607).fitNeck(338).withFigure(figureShape(58,169,159,2,0.95))
      standing (1506'f32,828'f32,454'f32)
      stride walkStyle(0.48,0.38,0.184,0.031,carriage=armCarriage(room=44,hang=0.58))
  forms*:array[Woman,ModelBlock]=[miraBlock,lenaBlock,inesBlock]
  # Long narrow planes, deep-set eyes and a high curved brow.
  lena=faceDesign(
    structure=FacialStructure(breadth: -0.56,temples: -0.44,chinLength:0.39,fullness: -0.50,
      noseLength:0.37,bridge:0.78,mouthWidth:0.21,cupid:0.64,bowWidth: -0.37,
      corners:0.21,upperHeight: -0.25,lowerHeight: -0.33,aging:0.19),
    shape=FaceShape(jaw: -0.64,chin:0.14,angular:0.36,cheekbones:0.28,hollow:0.28,
      noseWidth: -0.64,noseTip: -0.06,noseDepth: -0.25,crook: -0.19,brow:0.11,
      lip: -0.29,lowerLip:0.05,asymmetry: -0.14),
    brow=BrowStyle(tint:vec3(0.11,0.062,0.028),thickness:0.9,archMm:3.9,heightMm:1.6,spreadMm:1.6),
    hair=vec3(0.276,0.139,0.054),iris=vec3(0.068,0.121,0.124),
    spacingMm= -1.6,tiltDeg= -1.4,neck=neckShape(0.82,0.83,4),maturity=0.42,
    orbit=OrbitFit(heightMm:2.4,depthMm:1.18,lidBias: -0.12),lidLift=[0.15'f32,0.12],
    pattern=SkinPattern(seed:229,freckles:0.33,flush:0.23),tint=vec3(0.84,0.78,0.73))
  # Broad jaw, low straight brows, a wider mouth and a shorter nasal bridge.
  ines=faceDesign(
    structure=FacialStructure(breadth:0.52,temples:0.12,chinLength: -0.04,fullness:0.35,
      noseLength: -0.52,bridge: -0.51,mouthWidth:0.84,cupid:0.12,bowWidth:0.51,
      corners:0.32,upperHeight:0.26,lowerHeight:0.19,aging:0.31),
    shape=FaceShape(jaw:0.49,chin:0.18,angular:0.27,cheekbones:0.24,cleft:0.26,
      noseWidth:0.64,nostrils:0.22,noseTip:0.24,noseDepth:0.23,lip:0.60,
      lowerLip:0.44,smileLines:0.28,asymmetry:0.16,underEye:0.22),
    brow=BrowStyle(tint:vec3(0.035,0.016,0.008),thickness:1.19,archMm: -0.8,heightMm: -2.4,spreadMm:1.4),
    hair=vec3(0.027,0.012,0.007),iris=vec3(0.066,0.029,0.013),
    spacingMm=2.1,tiltDeg=4.6,neck=neckShape(0.87,0.89,4),maturity=0.52,
    orbit=OrbitFit(heightMm: -2.7,depthMm: -1.3,lidBias:0.13),lidLift=[-0.035'f32,-0.06],
    pattern=SkinPattern(seed:905,flush:0.13),tint=vec3(0.43,0.31,0.25))
  knitFit* = fitProfile(chest=12,waist=9,hem=10,front=10,blade=10,shortenFront=3,
    sleeve=5,crown=2.92,underarm=5.36,scye=0.59,roll=4)
  outfits*:array[Woman,Outfit]=[
    fromRack("jersey/indigo/trainers/plum@threeQuarter/full").changePieces(fit=knitFit),
    fromRack("jersey/bark/walnut/cream").changePieces(fit=knitFit),
    fromRack("jersey/sand/trainers/pine@short/cropped").changePieces(fit=knitFit)]
  responses*:array[Woman,BustResponse]=[
    bustResponse(4.1,0.72,11),bustResponse(4.6,0.74,9),bustResponse(3.8,0.68,13)]
  intentions*:array[Woman,WalkingIntent]=[walkingIntent(gait(proper),speed=0.96,period=0.52,width=0.148),
    walkingIntent(gait(loose),speed=1.05,period=0.54,width=0.144),
    walkingIntent(gait(neutral),speed=0.91,period=0.51,width=0.16)]

const faceCards*:array[Woman,FaceDesign]=[miraDesign,lena,ines]

proc model*(who:Woman,hairs=10000):WalkingModel =
  case who
  of Woman.miraSen:walkingModel(mira.miraSen.withHair(waves,hairs),forms[who],vec3(0.39,0.19,0.126))
  of lenaHart:walkingModel(newFace(lena,femaleAdult).withHair(smooth,hairs),forms[who],vec3(0.5,0.26,0.172))
  of inesVale:walkingModel(newFace(ines,femaleAdult).withHair(curls,hairs),forms[who],vec3(0.235,0.098,0.052))

func princessLook*(who:Woman):Outfit =
  let look=outfits[who]
  let upper=princessSeams look.topPiece:
    intake 8
    balance 14
    flare 26
    band 30
  look.changePieces(upper=upper)

proc responsiveModel*(who:Woman,hairs=10000):WalkingModel =
  result=who.model(hairs)
  result.form.style.grade=result.form.style.grade.withBustResponse(responses[who])

type DayStyle* {.pure.}=enum market, terrace, picnic, berry, seaGlass, winter
const
  twill* = skirt:
    drop 470
    flare 64
    cloth suiting(vec3(0.51,0.241,0.083),SuitWeave.twill,weight=1.24,flex=0.56)
  pleated* = skirt:
    drop 706
    flare 157
    pleats 16
    depth 19
    cloth suiting(vec3(0.39,0.080,0.036),weight=0.75,flex=1.58)
  gingham* = skirt:
    drop 567
    flare 119
    print SkirtPrint.check
    cloth suiting(vec3(0.017,0.058,0.115),weight=0.89,flex=1.07)
  dotted* = skirt:
    drop 525
    flare 110
    pleats 8
    depth 11
    print SkirtPrint.dot
    cloth suiting(vec3(0.29,0.029,0.070),weight=0.71,flex=1.56)
  cotton* = skirt:
    drop 630
    flare 190
    pleats 10
    depth 16
    cloth suiting(vec3(0.044,0.233,0.186),weight=0.88,flex=1.2)
  wool* = skirt:
    drop 752
    flare 75
    cloth suiting(vec3(0.063,0.106,0.207),SuitWeave.herringbone,weight=1.45,flex=0.45)

func daytime*(style:DayStyle):DayLook =
  ## One rack for every actor. The top supplies the shoes and sleeve cut.
  let flats=shoePair(vec3(0.093,0.028,0.020),0.48,ShoeStyle.flat)
  let tee=fromRack("jersey/indigo/trainers/cream@short/full").changePieces(fit=knitFit)
  let knit=fromRack("jersey/bark/walnut/cream").changePieces(fit=knitFit,shoes=flats)
  case style
  of DayStyle.market:bretonKnit.changePieces(fit=knitFit,sleeves=SleeveLength.elbow,shoes=trainers).skirtWith(twill)
  of DayStyle.terrace:knit.changePieces(sleeves=SleeveLength.threeQuarter).skirtWith(pleated)
  of DayStyle.picnic:tee.changePieces(fabric=suiting(vec3(0.56,0.159,0.093))).skirtWith(gingham)
  of DayStyle.berry:tee.changePieces(shoes=flats).dayDress(dotted)
  of DayStyle.seaGlass:knit.changePieces(sleeves=SleeveLength.elbow).dayDress(cotton)
  of DayStyle.winter:knit.changePieces(shoes=pairsOfShoes[ShoesId.black]).dayDress(wool)

type SummerStyle* {.pure.}=enum marigold, lagoon, merlot, jade, pearl, chambray

const
  squareSun= bodice:
    neck BodiceNeck.square
    sleeveless true
    front Fastening.buttons
  scoopSun= bodice:
    neck BodiceNeck.scoop
    sleeveless true
    depth 0.58
  crossover= bodice:
    neck BodiceNeck.vee
    front Fastening.wrap
    depth 0.28
  bareWrap= bodice:
    neck BodiceNeck.vee
    front Fastening.wrap
    sleeveless true
  shellBlouse= bodice:
    neck BodiceNeck.round
    sleeveless true
    front Fastening.buttons
  boatBlouse= bodice:
    neck BodiceNeck.boat
    front Fastening.buttons
  poplin=skirt:
    drop 575
    flare 124
    pleats 10
    depth 12
    cloth suiting(vec3(0.73,0.295,0.036),weight=0.84,flex=1.2)
  blueCotton=skirt:
    drop 680
    flare 152
    pleats 12
    depth 13
    cloth suiting(vec3(0.032,0.194,0.367),weight=0.72,flex=1.46)
  wineCrepe=skirt:
    drop 623
    flare 105
    cloth suiting(vec3(0.295,0.024,0.068),weight=0.79,flex=1.48,sheen=0.31)
  jadeCrepe=skirt:
    drop 548
    flare 90
    cloth suiting(vec3(0.020,0.184,0.122),weight=0.84,flex=1.38)
  blouseFit=fitProfile(chest=19,waist=22,hem=17,front=16,blade=12,shortenFront=4,
    sleeve=10,crown=2.94,underarm=5.47,scye=0.59,roll=5)

func summerLook*(style:SummerStyle):CutLook =
  let flats=shoePair(vec3(0.096,0.037,0.023),0.45,ShoeStyle.flat)
  let base=fromRack("jersey/indigo/trainers/cream").changePieces(fit=knitFit,shoes=flats)
  case style
  of SummerStyle.marigold:base.dayDress(poplin).cutTop(squareSun)
  of SummerStyle.lagoon:base.changePieces(shoes=trainers).dayDress(blueCotton).cutTop(scoopSun)
  of SummerStyle.merlot:base.changePieces(sleeves=SleeveLength.short).dayDress(wineCrepe).cutTop(crossover)
  of SummerStyle.jade:base.dayDress(jadeCrepe).cutTop(bareWrap)
  of SummerStyle.pearl:
    base.changePieces(fabric=suiting(vec3(0.81,0.729,0.58),weight=0.70,
      flex=1.72,sheen=0.29)).skirtWith(gingham).cutTop(shellBlouse)
  of SummerStyle.chambray:
    base.changePieces(fit=blouseFit,sleeves=SleeveLength.threeQuarter,legs=LegLength.cropped,
      fabric=suiting(vec3(0.239,0.429,0.609),SuitWeave.twill,weight=0.83,flex=1.32)).cutTop(boatBlouse)

import sculpt/cinema

proc fittingView*(fit:Fitting,t:Tick,azimuth:float32,close=false):Exposure =
  ## Use the fitted actor's eye height for portraits and follow the pelvis
  ## through the same walk across changes of cast, clothing and camera.
  let walk=fit.walk
  let floor=blockMesh(vec3(20,0.1,20))
  let wall=blockMesh(vec3(16,6,0.1))
  func sky(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
    vec3(0.26,0.31,0.39)*(1+0.35*d.rawVec3[1])
  let w=walk.human.motion(t)
  let focus=w.gait.pelvis
  let y=if close:walk.actor.form.style.standingLandmarks.eyeHeight*0.001-0.12 else:0.89'f32
  result=composeShot(t,worldPoint(0,if close:y+0.09 else:1.18,7),worldPoint(0,y,0))
  result.photograph(lens(if close:243 else:77,24,8),metres(7))
  result.light.illuminate(sunlight(worldDirection(-0.64,0.77,0.84),vec3(3.48,3.25,3.08),degrees(22)),sky,2)
  result.light.film=fmAgXPunchy
  result.light.exposure=1.3
  result.art.put(root(),"base",floor,enamel(vec3(0.24,0.25,0.26),0,0.83),moveBy(0,-0.052,0))
  result.art.put(root(),"wall",wall,enamel(vec3(0.18,0.224,0.263),0,0.82),moveBy(0,2,-1.7))
  let site=root().child("subject",yaw(radians(azimuth))*moveBy(0,0,-focus[2]))
  result.art.addModel(site,fit,t)

when isMainModule:
  import std/[os,strutils]
  import sculpt/denoise
  if paramCount()<6:quit "womenswear DIR ACTOR WIDTH FRAMES VIEW FRAME... [front|side|back|portrait]"
  let folder=paramStr(1)
  let who=Woman(parseInt(paramStr(2)))
  let width=parseInt(paramStr(3))
  let count=parseInt(paramStr(4))
  if width<32:quit "Width must be at least 32"
  let view=paramStr(5)
  let hairs=parseInt(getEnv("HAIRS","10000"))
  let subject=if getEnv("RESPONSE")=="1":who.responsiveModel(hairs) else:who.model(hairs)
  let walk=subject.walkModel(intentions[who],count)
  let fit=if getEnv("SUMMER")!="":walk.fitOutfit(parseEnum[SummerStyle](getEnv("SUMMER")).summerLook)
    elif getEnv("DAY")!="":walk.fitOutfit(parseEnum[DayStyle](getEnv("DAY")).daytime)
    else:walk.fitOutfit(case getEnv("LOOK")
      of "":outfits[who]
      of "princess":who.princessLook
      else:fromRack(getEnv("LOOK")))
  let close=view=="portrait"
  let cfg=take(width,parseInt(getEnv("SPP","3")),4,height=if close:width*6 div 5 else:width*3 div 2)
  let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
  var azimuth=0.22'f32
  proc shot(t:Tick):Exposure=fit.fittingView(t,azimuth,close)
  createDir(folder)
  for i in 6..paramCount():
    let n=parseInt(paramStr(i))
    if n notin 0..<count:quit "Frame outside walk"
    for angle in (if view=="turn": @["front","side","back"] else: @[view]):
      azimuth=case angle
        of "side":1.52'f32
        of "back":2.93'f32
        of "portrait": -0.16'f32
        of "front":0.25'f32
        else:raise newException(ValueError,"Unknown angle")
      let name=folder / (angle & $who.ord & "-" & align($n,4,'0'))
      expose(shot,n,cfg,finish=clean).writeFrame(name)
      echo name
