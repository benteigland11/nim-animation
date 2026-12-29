## Isolate pelvic shape and cloth over the same skeletal take.
import std/[os,strutils]
import sculpt/[cinema,denoise]
import ./[womenswear,principals,passage,ensemble,collection]

if paramCount()<5:quit "seat_study DIR ACTOR WIDTH VIEW FRAME..."
let folder=paramStr(1)
let man=paramStr(2)=="edrin"
let who=if man:Woman.miraSen else:parseEnum[Woman](paramStr(2))
let style=styles[edrinVale]
let edrin=WalkingModel(face:castList[edrinVale],skin:edrinVale.handSkin,
  form:ModelBlock(build:builds[edrinVale],style:style))
let actor=if man:edrin else:who.model(500)
let intent=if man:walkingIntent(manners[edrinVale]) else:intentions[who]
let h=actor.walkModel(intent,80).human
let width=parseInt(paramStr(3))
let cfg=take(width,parseInt(getEnv("SPP","5")),3,height=width)
let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
let covered=paramStr(4).endsWith("cloth")
let pants=if covered:sewTrousers(h.body,h.legs,h.motion,h.last,fromRack("jersey/indigo/trainers").legPattern) else:nil
let turn=case paramStr(4).split('-')[0]
  of "back":3.14159'f32
  of "side":1.58'f32
  of "angle":2.40'f32
  else:quit "Choose back, angle or side, optionally followed by -cloth"
func sky(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  vec3(0.21,0.27,0.34)*(1+0.32*d.rawVec3[1])
let wall=blockMesh(vec3(6,6,0.1))
proc shot(t:Tick):Exposure =
  let w=h.motion(t)
  let hip=w.gait.pelvis
  let body=lowerBody(w,h.body.torsoSection(t),h.legs.sampleLegs(t))
  let mesh=if covered:pants.dressedLegs(body,t) else:body.surface
  result=composeShot(t,worldPoint(0,0.06,4),worldPoint(0,0,0))
  result.photograph(lens(180,24,8),metres(4))
  result.light.illuminate(sunlight(worldDirection(-0.72,0.75,0.45),vec3(3.8,3.52,3.24),degrees(24)),sky,2)
  result.light.film=fmAgXPunchy
  result.light.exposure=1.26
  result.art.put(root(),"wall",wall,enamel(vec3(0.18,0.224,0.263),0,0.82),moveBy(0,0,-1.7))
  let stage=yaw(radians(turn))*moveBy(-hip[0],0.065-hip[1],-hip[2])
  let finish=if covered:enamel(vec3(0.36,0.204,0.089),0,0.76) else:enamel(vec3(0.056,0.24,0.32),0,0.64)
  result.art.put(root(),"form",mesh,finish,stage)
createDir(folder)
for i in 5..paramCount():
  let n=parseInt(paramStr(i))
  if n notin 0..79:quit "Choose a frame from 0 to 79"
  let tick=Tick(n*2000)
  let pose=h.motion(tick)
  let form=lowerBody(pose,h.body.torsoSection(tick),h.legs.sampleLegs(tick))
  let line=form.seatProfile
  echo "Posterior depth mm, frame ",n," ",line[6]
  let name=folder / (paramStr(2) & "-" & paramStr(4) & "-" & align($n,4,'0'))
  expose(shot,n,cfg,finish=clean).writeFrame(name)
  echo name
