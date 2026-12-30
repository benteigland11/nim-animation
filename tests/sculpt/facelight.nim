## Faces the room leaves dark get light, faces that have it get none.
import std/math
import sculpt/[api,forms,studio,cinema,effects,facelight]

proc shot(fov:float32,sun=0'f32,eye=vec3(0.6,1.6,3)):Exposure =
  result=composeShot(Tick(0),Point[World](eye),worldPoint(0,1.6,0),degrees(fov))
  result.light=meshLights(1)
  result.light.exposure=0.36
  result.art.put(root(),"wall",blockMesh(vec3(6,6,0.1)),enamel(vec3(0.5,0.5,0.5),0,1),moveBy(0,1,-2))
  let lamp=if sun>0:vec3(sun,sun,sun) else:vec3(9,6,3)
  result.art.put(root(),"lamp",blockMesh(vec3(0.6,0.6,0.1)),enamel(vec3(0.5,0.5,0.5),0,1,glow=lamp),
    if sun>0:moveBy(1.6,2.4,2.6) else:moveBy(1.5,2,-1))

let face=FaceMark(at:vec3(0,1.6,0),forward:vec3(0,0,1))

proc visible(lamp:FaceLamp,lens:Camera):bool =
  ## Any corner of the card inside a 2.39 to 1 picture.
  let b=cameraBasis(lens).value
  for x in [-0.5'f32,0,0.5]:
    for y in [-0.5'f32,0,0.5]:
      let toward=unit(lamp.subject-lamp.at)
      let across=unit(cross(vec3(0,1,0),toward))
      let p=lamp.at+across*(x*lamp.width)+cross(toward,across)*(y*lamp.height)-lens.eye.rawVec3
      let z=dot(p,b.forward.rawVec3)
      if z<=0:continue
      let reach=z*tan(lens.vfovRad*0.5'f32)
      if abs(dot(p,b.right.rawVec3))<reach*2.39 and abs(dot(p,b.correctedUp.rawVec3))<reach:return true

for fov in [20'f32,40,75]:
  var ex=shot(fov)
  let plan=ex.planFaceLight([face])
  doAssert plan.before[0].bright<0.1 and plan.lamps.len>0
  for lamp in plan.lamps:doAssert not lamp.visible(ex.art.camera)
  ex.addFaceLight(plan,[face])
  let now=ex.readFace(face)
  echo "lens ",fov," degrees: bright ",now.bright,", dark ",now.dark
  doAssert now.bright in faceKey*0.8'f32..faceKey*1.3'f32
  doAssert now.dark*faceRatio*1.25'f32>=now.bright
  doAssert ex.light.catchlight.radius>0
echo "PASS a dark face is lit from outside the frame"

block well:
  let ex=shot(40,sun=300)
  let now=ex.readFace(face)
  let plan=ex.planFaceLight([face])
  echo "already lit: bright ",now.bright,", dark ",now.dark,", lamps ",plan.lamps.len
  doAssert now.bright>faceKey
  for lamp in plan.lamps:doAssert (lamp.at[0]>0)!=(now.side>0),"no second key"
block back:
  let away=FaceMark(at:face.at,forward:vec3(0,0,-1))
  doAssert shot(40).planFaceLight([away]).lamps.len==0
block one:
  # All of it in one call, for a shot built by hand.
  var ex=shot(40)
  let plan=ex.lightFaces([face])
  doAssert plan.lamps.len>0 and ex.readFace(face).bright>faceKey*0.8'f32
block off:
  doAssert shot(40).planFaceLight([face],amount=0).lamps.len==0
  doAssertRaises(ValueError):discard shot(40).planFaceLight([face],amount=2)
block moving:
  # The camera swings round to the side the lamp would otherwise stand on.
  let ex=shot(35)
  var lenses:seq[Camera]
  for x in [-2.4'f32,-1,1,2.4]:lenses.add shot(35,eye=vec3(x,1.6,2.2)).art.camera
  let plan=ex.planFaceLight([face],lenses=lenses)
  doAssert plan.lamps.len>0
  for lamp in plan.lamps:
    for lens in lenses:doAssert not lamp.visible(lens)
block wideArc:
  var ex=shot(38,eye=vec3(0,1.6,10))
  var lenses:seq[Camera]
  for x in [-4'f32,0,4]:lenses.add shot(38,eye=vec3(x,1.6,10)).art.camera
  let plan=ex.planFaceLight([face],lenses=lenses)
  doAssert plan.lamps.len>0
  for lamp in plan.lamps:
    for lens in lenses:doAssert not lamp.visible(lens)
  ex.addFaceLight(plan,[face])
  doAssert ex.readFace(face).bright>faceKey*0.7'f32
block focus:
  var ex=shot(20,eye=vec3(0,1.6,1))
  ex.photograph(lens(60,4,18),metres(1))
  ex.focusOnEyes([face])
  doAssert abs(ex.light.focus-0.93)<0.005
  ex.photograph(lens(60,4,18),metres(1.6)) # On something behind them.
  ex.focusOnEyes([face])
  doAssert ex.light.focus==1.6'f32
echo "PASS lit faces, backs, the off switch and a moving camera"
