## A new actor from the shared adult head. All lengths in metres.
import std/math
import sculpt/effects
import ./adult
export adult

proc pilotSkin(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  adultSkin(p,s)
  # A short interruption through the right brow, anchored to the rest face.
  let q = p.varying
  let d = (q[0]+0.032+0.30*(q[1]+0.084)+0.00022*(noise3(q*500)-0.5))*1200
  let scar = exp(-d*d)*ease(0.011,0.005,abs(q[1]+0.081))*ease(0.04,0.07,q[2])
  let beard = ease(-0.147,-0.159,q[1]+0.026*ease(0.049,0.009,abs(q[0])))*ease(0,0.05,q[2])
  s.dye = s.dye*(1+1.15*scar-beard*(0.068+0.12*noise3(q*1430)))
  s.roughness += 0.036*beard-0.065*scar
  regionalSkin(p,s)

let flightSkin = baseSkin.coated(shader=pilotSkin)

const rellShape* = FaceShape(jaw:0.57,chin:0.37,cleft:0.2,angular:0.39,
  cheekbones:0.45,hollow:0.27,noseWidth:0.58,nostrils:0.37,noseDepth:0.38,
  noseTip:0.19,crook:0.16,brow:0.4,asymmetry:0.23,lip:0.49,lowerLip:0.55,
  smileLines:0.22,underEye:0.1)
let tovinRell* = castFace(adultBasis,rellShape,flightSkin,vec3(0.081,0.041,0.018),
  vec3(0.024,0.014,0.012),shortCrop,25000,stubbleMm=1.06,eyeFinish=softFilm,lidLift=[0.081'f32,0.112'f32])
