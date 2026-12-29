## Prebound adult head. No actor or shot dependencies.
import sculpt/[casting,skinfinish]
export casting

let neutralAdult = readPerformer(static(staticRead("adult.mesh")),static(staticRead("adult.acting")))
const originalShapes = staticRead("adult.shapes")
let adultBasis* = readBasis(neutralAdult,originalShapes)
let pairedAdultBasis* = readBasis(neutralAdult,static(originalShapes & staticRead("adult.opposites") &
  staticRead("adult.structure")))
let pigment = pigmentMap(static(staticRead("adult.pigment")))

proc adultSkin*(p:ShadingPoint,s:var SurfaceResponse) {.raises:[].} =
  {.cast(gcsafe).}: pigment.complexion(p,s,-0.103625,0.32)
  s.roughness += 0.059

let baseSkin* = enamel(vec3(0.27,0.106,0.065),0,0.47,sss=0.32,
  sssRadius=vec3(0.002,0.0009,0.00049))

material regionalAdultSkin:
  finish skinLayer(pigment)

proc newFace*(shape:FaceShape,style=shortCrop,iris=vec3(0.081,0.041,0.018),
              hair=vec3(0.024,0.014,0.012),hairs=25000,stubbleMm=0'f32,lidLift=[0'f32,0'f32],
              regionalFinish=true,eyeFinish=softFilm,fitLids=true,rhythm=faceRhythm(),fitLips=true,
              tissue=naturalTissue,lids=naturalLids):CastFace =
  let shader:typeof(baseSkin.shader) = if regionalFinish:regionalAdultSkinShader else:adultSkin
  castFace(adultBasis,shape,baseSkin.coated(shader=shader),iris,hair,style,hairs,stubbleMm,lidLift,eyeFinish,rhythm,fitLids,fitLips,tissue,lids)

type AdultFoundation* = enum originalAdult, femaleAdult

# Immutable bank shared by every identity on this topology.
let femaleBasis* = readBasis(readPerformer(static(staticRead("adult_f.mesh")),
  static(staticRead("adult_f.acting"))),static(staticRead("adult_f.shapes") & staticRead("adult_f.structure")))
let femalePigment = pigmentMap(static(staticRead("adult_f.pigment")))

template newFace*(design:static[FaceDesign],foundation:static[AdultFoundation]=originalAdult):CastFace =
  when foundation==femaleAdult:
    castFromAtlas(femaleBasis,femalePigment,baseSkin,design)
  else:
    castFromAtlas(pairedAdultBasis,pigment,baseSkin,design)
