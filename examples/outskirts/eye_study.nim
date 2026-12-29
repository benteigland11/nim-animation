## Two light levels at matched camera brightness, then an off-axis look.
import sculpt/[cinema,casting]
import ./principals

type EyeStudy* = enum daylight, dim, glance

func sky(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  vec3(0.22,0.213,0.20)*(0.97+0.24*d.rawVec3[1])

func evening(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  sky(p,d,t)*(1'f32/16)

proc studyEyes*(actor:CastFace,study:EyeStudy,t:Tick,pose=expression()):Exposure =
  let eye=worldPoint(0,0,1.025)
  let mark=if study==glance:worldPoint(-0.29,0.045,1.025) else:eye
  let gain=if study==dim:1'f32/16 else:1'f32
  result=composeShot(t,eye,worldPoint(0,0.003,0))
  result.photograph(lens(91,4.6,7.1),metres(0.94))
  result.light.illuminate(sunlight(worldDirection(-0.38,0.235,0.96),
    vec3(0.93,0.90,0.816)*gain,degrees(4.3)),if study==dim:evening else:sky,2)
  result.light.exposure=1.18/gain
  result.light.film=fmAgXPunchy
  result.art.lightPanel(root(),"daylight",metres(0.46),metres(0.87),
    vec3(7.65,8.73,9.86)*gain,moveBy(-0.695,0.21,0.57)*yaw(radians(-0.886)))
  result.art.stillFaces=true
  let centre=(actor.role.eyes[0]+actor.role.eyes[1])*0.5
  result.art.addCastHead(root().child("cast",moveBy(0,-centre[1],0)),
    actor,pose,mark)

when isMainModule:
  import std/[os,strutils]
  import sculpt/denoise
  let args=commandLineParams()
  if args.len<4:quit "eye_study DIR WIDTH SPP WORKERS [Player ...]"
  createDir(args[0])
  let width=parseInt(args[1])
  let cfg=take(width,parseInt(args[2]),parseInt(args[3]),height=width div 3)
  let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
  for who in Player:
    if args.len>4 and $who notin args[4..^1]:continue
    for study in EyeStudy:
      proc shot(t:Tick):Exposure=studyEyes(castList[who],study,t)
      let stem=args[0]/($who & "-" & $study)
      let picture=expose(shot,0,cfg,finish=clean)
      picture.writeFrame(stem)
      echo stem
