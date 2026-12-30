## Anterior dental arches in the same +Z, Y-up space as the expression cage.
import std/math
import ./acting

type Bite* = object
  landmark*: Vec3  ## Centre of the closed lip seam on the inside of the upper lip
  width*: float32 ## Distance between canine centres in metres
  drop*,recede*: float32 ## Lower lip travel at full mouth opening

type TonguePose* = object
  ## Normalized elevations of the tip, blade and dorsum, plus forward reach.
  tip*,blade*,back*,advance*:float32

let
  crown = blockMesh(vec3(0.0079,0.0097,0.0054),metres(0.00125),4)
  pad = ball(1,36,20)
  ivory = enamel(vec3(0.46,0.372,0.271),0,0.31,coat=0.17,sss=0.21,
    sssRadius=vec3(0.0012,0.00082,0.00043),glow=vec3(0.046,0.031,0.019))
  mucosa = enamel(vec3(0.245,0.043,0.037),0,0.39,coat=0.34,glow=vec3(0.018,0.004,0.0035))

  # Recessed buccal walls behind the arches. Keep skin on the far side of
  # the head out of the oral light path, including at oblique camera angles.
  vault=patch(40,12,proc(u,v:float32):Point[Local] =
    let a=PI.float32*(u-0.5)
    let back=0.012*(1-v)*(1-v)
    localPoint(0.023*sin(a),2*v-1,-0.018-back-0.026*cos(a)))
  lining=enamel(vec3(0.065,0.009,0.008),0,0.64,glow=vec3(0.003,0.0005,0.0004))

proc addOralVault*(art:var Sculpture,mouth:Mount,bite:Bite,jaw:float32) =
  let scale=bite.width/0.036
  let travel=0.5*jaw*bite.drop
  art.put(mouth,"vault",vault,lining,moveBy(0,-travel,-0.74*jaw*bite.recede)*
    stretch(scale,0.009*scale+travel,scale))

func shelteredEnamel*(finish:Finish,drive:Expression,index:int,upper:bool):Finish =
  ## Approximate lip occlusion of the enamel bounce. A narrow aperture
  ## admits less fill, especially toward the canines and lower arch.
  let aperture=drive[partLips]+0.36*(drive[upperLipUp]+drive[lipsApart])
  let light=(0.18+0.82*ease(0.02,0.26,aperture))*(1-0.73*drive.lipRounding)
  let side=[0.34'f32,0.79,1.0][min(index,5-index)]
  let fill=light*side*(if upper:1'f32 else:0.54'f32)
  result=finish
  result.glow=finish.glow*(0.10+0.78*fill)
  result.base=finish.base*(0.32+0.68*fill)

func validateBite*(bite:Bite) =
  if not (isFinite(bite.landmark) and bite.width>0 and bite.width<0.1 and
          bite.drop>=0 and bite.drop<0.08 and bite.recede>=0 and bite.recede<0.08):
    raise newException(ValueError,"Invalid dental landmarks")

func dentalMounts*(site:Mount,bite:Bite,jaw:float32,hinge:Pose):tuple[upper,lower:Mount] =
  let p = bite.landmark
  let mouth = site.child("mouth",moveBy(p[0],p[1],p[2]))
  let localHinge = moveBy(-p[0],-p[1],-p[2])*hinge*moveBy(p[0],p[1],p[2])
  let lower = mouth.child("mandible",localHinge*moveBy(0,-jaw*bite.drop,-jaw*bite.recede))
  (mouth,lower)

proc addDentition*(art:var Sculpture,site:Mount,bite:Bite,pose:Expression,
                   hinge=identity[Local,Local](),tongue=TonguePose()) =
  bite.validateBite()
  let drive=pose.resolveExpression
  let jaw=drive[partLips]
  let (mouth,lower)=dentalMounts(site,bite,jaw,hinge)
  let scale = bite.width/0.036
  for i in 0..5:
    let side = if i<3: -1'f32 else:1'f32
    let j = min(i,5-i)
    let x = [0.0177'f32,0.01145,0.0041][j]
    let z = -0.0054-23*x*x
    let offset = [0.00045'f32,0.0012,0.0][j]+0.00015*side
    let angle = side*[0.784'f32,0.509,0.171][j]
    let width = [0.9'f32,0.862,1.015][j]
    art.put(mouth,"upper" & $i,crown,ivory.shelteredEnamel(drive,i,true),
      moveBy(side*x*scale,0.00325+offset,z)*yaw(radians(angle))*stretch(width*scale,1,1))
    art.put(lower,"lower" & $i,crown,ivory.shelteredEnamel(drive,i,false),
      moveBy(side*x*scale*0.88,-0.0059-offset*0.4,z-0.0027)*yaw(radians(angle))*stretch(width*scale*0.88,0.92,0.84))
  let rise=0.004*tongue.blade+0.002*(tongue.tip+tongue.back)
  art.put(lower,"tongue",pad,mucosa,
    moveBy(0,-0.009+jaw*0.004+rise,-0.024+0.006*tongue.advance)*
    pitch(radians(0.26*(tongue.back-tongue.tip)))*stretch(0.019*scale,0.008,0.015))
  art.addOralVault(mouth,bite,jaw)
