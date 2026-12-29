## A second audition on the same adult foundation. No additional assets.
import ./adult

const nellDesign* = faceDesign(
  structure=FacialStructure(breadth: -0.36,temples: -0.46,fullness: -0.41,aging:0.68,
    chinLength:0.13,noseLength:0.54,bridge:0.48,mouthWidth:0.86,corners: -0.24,
    cupid: -0.55,upperHeight: -0.39,lowerHeight: -0.42,earFlare:0.53,lobes:0.48),
  pattern=SkinPattern(seed:3061,weathering:0.73,flush: -0.29),
  shape=FaceShape(jaw:0.72,angular:0.60,hollow:0.58,noseWidth:0.51,noseTip:0.44,
    smileLines:0.65,underEye:0.50,lip: -0.38),
  spacingMm= -2.5,tiltDeg= -2.2,maturity=0.74,
  style=shortCrop,hair=vec3(0.029,0.023,0.021),iris=vec3(0.045,0.061,0.067),
  tint=vec3(0.47,0.39,0.35))

let nellArvo* = newFace(nellDesign,femaleAdult)

when isMainModule:
  import ./screen_test
  nellArvo.renderAudition()
