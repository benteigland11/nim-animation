## People continuing their mornings beyond the conversation.
import sculpt/[background, procession, subtext]
import ../outskirts/adult
from ./counter import streetLevel, aisleLevel

const
  # Linn crosses in profile. Give the bridge and chin distinct silhouettes.
  staffDesign = faceDesign(
    structure=FacialStructure(breadth: -0.47,temples: -0.32,fullness: -0.41,
      chinLength:0.67,noseLength:0.41,bridge:0.57,mouthWidth:0.46,cupid:0.37),
    shape=FaceShape(cheekbones:0.78,hollow:0.36,chin:0.63,jaw: -0.62,
      noseDepth: -0.43,noseWidth: -0.24,noseTip: -0.16,lip:0.43,lowerLip:0.31),
    brow=BrowStyle(tint:vec3(0.047,0.018,0.011),thickness:0.82,archMm:2.2),
    maturity=0.32,tiltDeg=3.7,spacingMm= -2.6,neck=neckShape(0.84,0.84,4),
    hair=vec3(0.048,0.016,0.008),tint=vec3(0.82,0.71,0.58))
  # Oren is seen through glass. Keep the broad cheeks and short jaw legible.
  commuterDesign = faceDesign(
    structure=FacialStructure(breadth:0.68,temples:0.46,fullness:0.85,aging:0.42,
      chinLength: -0.71,noseLength: -0.56,bridge: -0.39,mouthWidth: -0.44,
      earFlare:0.45,lobes:0.42),
    shape=FaceShape(jaw: -0.41,chin: -0.36,angular: -0.78,hollow: -0.54,
      noseWidth:0.58,noseTip:0.51,noseDepth: -0.24,smileLines:0.38,underEye:0.44),
    maturity=0.64,spacingMm=5.1,tiltDeg= -2.6,stubbleMm=1.1,
    hair=vec3(0.032,0.021,0.012),tint=vec3(1.34,1.56,1.44),
    undertone=vec3(0,0.105,0.095),
    pattern=SkinPattern(seed:539,weathering:0.27,flush: -0.14))
  commuterCut = groom:
    taper(guardMm=5, crownMm=32, frontMm=43, fade=0.33, flow=parted, templeGrey=0.39)
    part left
    recession 0.36
    frizz 0.06
    flyaways 0.007
    grey 0.10
  aisle = crossAt(worldPoint(0,aisleLevel,-1.38),radians(Turn/4),1.42,1.06,
    walkStyle(0.50,0.61,0.20,0.055,scale=0.955,manner=gait(proper)))
  street = crossAt(worldPoint(-4.55,streetLevel,1.49),radians(0),8.45,1.23,
    walkStyle(0.58,0.24,0.28,0.05,scale=1.046,manner=gait(loose)))

let
  linnFace* = newFace(staffDesign,femaleAdult).withHair(hairPlan(highBun),4800)
  orenFace* = newFace(commuterDesign).withHair(commuterCut,17500)
  linn = passer(linnFace,
    pullover,TorsoBuild.compact,suiting(vec3(0.049,0.108,0.103)))
  oren = passer(orenFace,
    tweed,TorsoBuild.broad,suiting(vec3(0.235,0.091,0.034),SuitWeave.twill))

proc morningTraffic*(art:var Sculpture,t:Tick) =
  let s = int64(t).float32/48000
  if s>=0 and s<3.0:
    art.walkPast("Linn",linn,aisle,t,turn= -0.12,down=0.09)
  if s>=5.75 and s<13.25:
    art.walkPast("Oren",oren,street,t,turn=0.12)
