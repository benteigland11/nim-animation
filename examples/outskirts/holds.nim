## One neutral expression, fixed camera, fixed head, no authored motion.
when isMainModule:
  import std/[os,strutils]
  import sculpt/denoise
import sculpt/[cinema,subtext]
import ./principals, ./tovin

let subjects=[castList[edrinVale],castList[corinDace],castList[avenSolt],tovinRell]
const names=["vale","corin","solt","tovin"]

func studio(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  vec3(0.104,0.133,0.181)*(0.75+0.47*d.rawVec3[1])

proc portraitStage*(t:Tick,side:float32,freeze=false):Exposure =
  result=composeShot(t,worldPoint(-side*0.072,-0.012,1.08),worldPoint(0.006*side,-0.032,0))
  result.art.stillFaces=freeze
  result.photograph(lens(86,11.7,7.1),metres(1.01))
  result.light.illuminate(sunlight(worldDirection(-0.69*side,0.5,-0.52),
    vec3(1.22,1.87,2.77),degrees(9)),studio,2)
  result.light.film=fmAgXPunchy
  result.light.exposure=1.06
  result.light.vignette=0.28
  result.art.lightPanel(root(),"key",metres(0.43),metres(0.58),
    vec3(7.95,6.55,5.42),moveBy(0.55*side,0.32,0.56)*yaw(radians(0.78*side))*pitch(radians(-0.44)))
  result.art.lightPanel(root(),"return",metres(0.49),metres(0.5),
    vec3(0.88,1.18,1.64),moveBy(-0.63*side,0.07,0.43)*yaw(radians(-0.9*side)))
  let lamp=enamel(vec3(0,0,0),0,0.49,glow=vec3(49,42,35))
  result.art.put(root(),"practical",ball(1,28,14),lamp,
    moveBy(0.20*side,0.069,0.61)*stretch(0.048,0.043,0.03))

proc holdShot*(i:int,t:Tick,freeze=false):Exposure =
  let actor=subjects[i]
  let side=if i mod 2==0:1'f32 else: -1'f32
  let mark=worldPoint(side*0.237,0.012,1.41)
  let note=shiftFocus(mark,mark,0,follow=0.71).directLook(actor.role,t,expression())
  result=portraitStage(t,side,freeze)
  result.art.addReaction(root(),actor,note.body,note.mark,note.crown)

when isMainModule:
  let args=commandLineParams()
  if args.len<4:quit "holds directory width samples workers [frame ...]"
  let width=parseInt(args[1])
  let cfg=take(width,parseInt(args[2]),parseInt(args[3]),height=width*3 div 4)
  let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
  let freeze=getEnv("FREEZE")=="1"
  for i,name in names:
    createDir(args[0]/name)
    proc shot(t:Tick):Exposure=holdShot(i,t,freeze)
    let actor=subjects[i]
    echo name," at rest ",actor.rhythm.reflexAt(Tick(0),actor.role.identityKey)
    for j in 0..<(if args.len==4:72 else:args.len-4):
      let frame=if args.len==4:j else:parseInt(args[j+4])
      let base=args[0]/name/align($frame,4,'0')
      let picture=expose(shot,frame,cfg,finish=clean)
      picture.writeFrame(base)
      echo name," ",frame
