## The three older principals. Each has its own neutral mesh and eye sockets.
import std/math
import sculpt/[embodiment,effects,skinfinish,hit_program]
export embodiment

type Player* = enum edrinVale, corinDace, avenSolt
const necks*:array[Player,NeckShape] = [
  neckShape(0.94,0.81,6), neckShape(0.89,0.75,4.5), neckShape(0.92,0.78,5)]
let
  vale* = readPerformer(static(staticRead("vale.mesh")),static(staticRead("vale.acting")))
  corin* = readPerformer(static(staticRead("corin.mesh")),static(staticRead("corin.acting")))
  male = pigmentMap(static(staticRead("vale.pigment")))
  corinPigment* = pigmentMap(static(staticRead("corin.pigment")))
  solt* = readPerformer(static(staticRead("solt.mesh")),static(staticRead("solt.acting")))
  soltPigment* = pigmentMap(static(staticRead("solt.pigment")))

# The atlas grade and beard shadow are casting choices. The same
# material program derives relief, tissue optics and age for every role.
material weathered:
  finish skinLayer(male,tint=vec3(0.57,0.61,0.665),beard=0.195'f32)

material ruddy:
  finish skinLayer(corinPigment,tint=vec3(0.693,0.665,0.735))

material composed:
  finish skinLayer(soltPigment,tint=vec3(0.784,1,1),undertone=vec3(0,0.135,0.081))

func salt(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  # Silver and dark strands share the same lighting. No self illumination.
  let grey = ease(0.37,0.88,p.varying[0])
  s.dye = s.dye*(0.32+grey*1.55)*(0.79+0.21*p.varying[1])
  s.roughness = 0.53+0.13*p.varying[0]
  s.sheen = 0.17

func silver(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  salt(p,s)
  # Offset the grey transition per follicle. The darker roots soften the
  # silhouette of individual fibres against the forehead in raking light.
  let f = p.varying[1]
  let shift = 0.12+0.32*abs(sin(91*p.varying[0]))
  let exposed = ease(0,shift,f)*(if p.varying[2]<0.9:0.17'f32 else:1'f32)
  s.dye = s.dye*(0.085+0.915*exposed)
  s.sheen *= 0.16+0.84*exposed
  s.roughness += 0.14*(1-exposed)

let
  tissue = enamel(vec3(0.32,0.165,0.115),0,0.51,sss=0.39,sssRadius=vec3(0.0024,0.001,0.00048))
  professorFace = bindCast(vale.withNeck(necks[edrinVale]).withLidLift(0.112,0.127),
    Bite(landmark:vale.anatomy.mouth,width:0.036,drop:0.028,recede:0.018),
    tissue.coated(shader=weatheredShader),vec3(0.111,0.058,0.027),vec3(0.174,0.159,0.151),
    receding,21200,stubbleMm=1.43,eyeFinish=softFilm,hairProgram=fibreProgram(salt),
    brow=BrowStyle(tint:vec3(0.055,0.044,0.037),thickness:0.85,heightMm: -5.5,archMm: -1.6,spreadMm:2.3))
  archivistFace = bindCast(corin.withNeck(necks[corinDace]).withLidLift(0.145,0.112),
    Bite(landmark:corin.anatomy.mouth,width:0.035,drop:0.031,recede:0.020),
    tissue.coated(shader=ruddyShader),vec3(0.055,0.097,0.084),vec3(0.198,0.211,0.218),
    pulledBack,21800,eyeFinish=softFilm,hairProgram=fibreProgram(salt),
    brow=BrowStyle(tint:vec3(0.056,0.044,0.038),thickness:0.57,heightMm: -2.4,archMm:1.7,spreadMm: -0.6))
  directorFace = bindCast(solt.withNeck(necks[avenSolt]).withLidLift(-0.021,0.012),
    Bite(landmark:solt.anatomy.mouth,width:0.036,drop:0.03,recede:0.019),
    tissue.coated(shader=composedShader),vec3(0.054,0.031,0.015),vec3(0.37,0.38,0.395),
    pulledBack,25300,eyeFinish=softFilm,hairShader=silver,
    brow=BrowStyle(tint:vec3(0.092,0.078,0.067),thickness:0.56))
  castList*:array[Player,CastFace] = [professorFace,archivistFace,directorFace]
