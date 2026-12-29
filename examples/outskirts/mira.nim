## Standalone casting audition. No shot or principal-cast dependencies.
import ./adult

const miraDesign* = faceDesign(
  structure=FacialStructure(breadth:0.36,temples:0.28,fullness:0.29,chinLength: -0.48,
    noseLength: -0.32,bridge: -0.27,mouthWidth: -0.45,corners:0.14,cupid:0.49,
    bowWidth: -0.26,lowerHeight:0.18,philtrum:0.27,earFlare: -0.15,lobes: -0.39),
  pattern=SkinPattern(seed:1729,freckles:0.84,flush:0.29),
  shape=FaceShape(jaw: -0.28,chin:0.31,angular: -0.52,cheekbones:0.63,
    hollow:0.14,noseWidth:0.13,noseTip: -0.30,noseDepth: -0.45,
    crook:0.16,asymmetry:0.37,lip:0.35,lowerLip:0.18),
  spacingMm=4.6,tiltDeg=3.4,lidLift=[0.075'f32,0.095],maturity=0.32,
  style=sidePart,hair=vec3(0.077,0.031,0.018),iris=vec3(0.080,0.062,0.032),
  brow=BrowStyle(tint:vec3(0.060,0.026,0.017),thickness:0.68,archMm:1.5,heightMm:0.9),
  tint=vec3(0.64,0.58,0.56),neck=neckShape(0.82,0.81,4))

let miraSen* = newFace(miraDesign,femaleAdult)

when isMainModule:
  import ./screen_test
  miraSen.renderAudition()
