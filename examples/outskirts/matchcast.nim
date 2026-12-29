## Compare the neutral cast at identical focal length, light, wardrobe and gaze.
import std/[math,os,strutils]
import sculpt/[cinema,denoise,tailoring,subtext]
import ./principals

func studio(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  vec3(0.147,0.177,0.224)*(0.78+0.42*d.rawVec3[1])

proc portrait(who:Player,t:Tick,angle:float32):Exposure =
  let actor = castList[who]
  let mark = worldPoint(0,0.022,2)
  let note = shiftFocus(mark,mark,0,follow=0).directLook(actor.role,t,expression())
  result = composeShot(t,worldPoint(1.21*sin(angle),0.009,1.21*cos(angle)),worldPoint(0,-0.014,0))
  result.art.stillFaces=true
  result.photograph(lens(78,21,6.3),metres(1.14))
  result.light.illuminate(sunlight(worldDirection(-0.69,0.5,-0.52),
    vec3(1.34,1.85,2.48),degrees(9)),studio,2)
  result.light.film=fmAgXPunchy
  result.light.exposure=1.02
  result.light.vignette=0.39
  result.art.lightPanel(root(),"softbox",metres(0.43),metres(0.58),
    vec3(7.4,6.2,5.3),moveBy(0.55,0.32,0.56)*yaw(radians(0.78))*pitch(radians(-0.44)))
  result.art.lightPanel(root(),"bounce",metres(0.49),metres(0.5),
    vec3(0.97,1.21,1.53),moveBy(-0.63,0.07,0.43)*yaw(radians(-0.9)))
  # A small practical beside the camera puts the same reflection in both eyes.
  let lamp = enamel(vec3(0,0,0),0,0.49,glow=vec3(42,38,33))
  result.art.put(root(),"practical",ball(1,28,14),lamp,
    moveBy(-0.178,0.081,0.61)*stretch(0.043,0.046,0.03))
  result.art.dressTorso(root(),tweed,0,0,note.body.collar)
  result.art.addReaction(root(),actor,note.body,note.mark,note.crown)

when isMainModule:
  let args=commandLineParams()
  if args.len<4:quit "matchcast folder width samples workers [degrees ...]"
  let width=parseInt(args[1])
  let cfg=take(width,parseInt(args[2]),parseInt(args[3]),height=width*6 div 5)
  let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
  createDir(args[0])
  let views=if args.len>4:args[4..^1] else: @["0","34"]
  for view in views:
    let angle=parseInt(view).float32*Turn/360
    for who in [edrinVale,corinDace]:
      proc shot(t:Tick):Exposure=portrait(who,t,angle)
      let name=args[0]/($who & view)
      let picture=expose(shot,0,cfg,finish=clean,linearPath=name & ".lin")
      picture.writeFrame(name)
      echo name
