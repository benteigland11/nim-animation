## Locked five-second daylight portrait. The lens itself is the eye mark.
import std/math
import sculpt/[cinema,subtext,tailoring]
import ./principals
when isMainModule:
  import std/[os,strutils]
  import sculpt/denoise

func room(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  vec3(0.28,0.254,0.222)*(0.9+0.25*d.rawVec3[1])

proc windowShot*(actor:CastFace,t:Tick):Exposure =
  let eye=worldPoint(0.043,0.009,1.025)
  result=composeShot(t,eye,worldPoint(-0.016,-0.017,0))
  result.photograph(lens(86,21.4,5.6),metres(0.934))
  result.light.illuminate(sunlight(worldDirection(-0.38,0.235,0.96),
    vec3(0.93,0.90,0.816),degrees(4.3)),room,2)
  result.light.exposure=1.18
  result.light.film=fmAgXPunchy
  let pane=moveBy(-0.695,0.21,0.57)*yaw(radians(-0.886))
  result.art.lightPanel(root(),"daylight",metres(0.46),metres(0.87),
    vec3(7.65,8.73,9.86),pane)
  let wall=enamel(vec3(0.115,0.14,0.129),0,0.85)
  let trim=enamel(vec3(0.059,0.041,0.027),0,0.57)
  let box=blockMesh()
  assembly result.art,root():
    part "plaster",box,wall,moveBy(0,0,-1.18)*stretch(3,3,0.05)
    part "reveal",box,trim,moveBy(-0.34,0,-1.03)*stretch(0.105,3,0.29)
    part "jamb",box,wall,moveBy(-0.414,0,-0.90)*stretch(0.04,3,0.06)
  let sec=int64(t).float32/48000
  let breath=0.31-0.27*cos(Turn*(sec-0.1)/4.6)
  let pose=shiftFocus(eye,eye,0).directLook(actor.role,t,
    expression(blink=blinkAt(sec,2.292,0.214)),Reaction(breath:breath),
    yawOffset= -0.145+0.017*breath,bank= -0.012,pitchOffset=0.024*breath)
  result.art.dressTorso(root(),shawl,breath,0,pose.body.collar,true)
  result.art.addReaction(root(),actor,pose.body,pose.mark,pose.crown)

when isMainModule:
  let args=commandLineParams()
  if args.len<4:quit "window DIR WIDTH SPP WORKERS [FRAME ...]"
  let width=parseInt(args[1])
  let cfg=take(width,parseInt(args[2]),parseInt(args[3]),height=width*3 div 4)
  let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
  let actor=if getEnv("BASELINE")=="1":castList[corinDace].withTissue(default(TissueProfile))
            else:castList[corinDace]
  proc shot(t:Tick):Exposure=windowShot(actor,t)
  createDir(args[0])
  for j in 0..<(if args.len==4:120 else:args.len-4):
    let frame=if args.len==4:j else:parseInt(args[j+4])
    if frame notin 0..119:quit "Expected frames 0..119"
    let base=args[0]/align($frame,4,'0')
    let picture=expose(shot,frame,cfg,finish=clean,
      linearPath=if getEnv("KEEP_LINEAR")=="1":base & ".lin" else:"")
    picture.writeFrame(base)
    echo frame
