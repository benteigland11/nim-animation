## One More. Three exposures inside a curtain booth, with a fixed portrait lens.
import std/[math,os,strutils,monotimes,times]
import sculpt/[cheeks,cinema,tailoring,denoise]
import ./principals, ./booth_act

let actor=castList[corinDace]
let pads=actor.cheekPerformance(performance,Tick(-9600),Tick(frames*2000))
let velvet=patch(360,32,proc(u,v:float32):Point[Local]=
  let x=1.83*(u-0.5)
  let a=49*x+0.58*sin(19*x)+0.39*sin(12*x+v*4.7)+0.46*v
  localPoint(x,1.34*v-0.78,-0.48+0.038*sin(a)+0.009*sin(2*a+0.46)))
let globe=ball(1,24,16)

func booth(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  vec3(0.078,0.076,0.098)*(0.9+0.58*d.y)

func flash(t:Tick):float32 =
  let frame=int64(t).float32/2000
  for i in photos:
    result=max(result,beat(-0.3,-0.12,0.15,1.18,frame-i.float32))

proc shot(t:Tick):Exposure =
  let note=performance(actor.role,t)
  let body=note.body
  let eye=worldPoint(0,0.002,1.02)
  let aim=worldPoint(0,-0.044,0)
  let strobe=if getEnv("PRINT")=="1":0'f32 else:flash(t)
  result=composeShot(t,eye,aim)
  let gaze=root().eyeMark(actor.role,note)
  result.photograph(lens(48,20.5,6.8),metres(dot(gaze.rawVec3-eye.rawVec3,unit(aim.rawVec3-eye.rawVec3))))
  result.light.illuminate(sunlight(worldDirection(0.96,0.45,-0.31),
    vec3(6.5,3.45,1.79),degrees(15)),booth,1)
  result.light.film=fmAgXPunchy
  result.light.exposure=1.13
  result.light.bloom=0.031+0.12*strobe
  result.light.vignette=0.51
  result.art.put(root(),"curtain",velvet,enamel(vec3(0.067,0.009,0.016),0,0.91))
  result.art.lightPanel(root(),"key",metres(0.46),metres(0.59),
    vec3(9.1,7.18,5.74),moveBy(-0.49,0.256,0.39)*yaw(radians(-0.73))*pitch(radians(-0.41)))
  result.art.lightPanel(root(),"return",metres(0.36),metres(0.47),
    vec3(0.94,1.38,2.22),moveBy(0.49,0.05,0.43)*yaw(radians(0.84)))
  result.art.lightPanel(root(),"strip",metres(0.29),metres(0.125),
    vec3(0.79,0.79,0.94)+vec3(92,105,132)*strobe,moveBy(0,0.185,0.648)*pitch(radians(-0.33)))
  result.art.lightPanel(root(),"rim",metres(0.21),metres(0.36),
    vec3(17.8,9.24,4.12),moveBy(0.59,0.211,-0.175)*yaw(radians(-0.81))*pitch(radians(0.42)))
  result.art.put(root(),"glint",globe,enamel(vec3(0,0,0),0,0.4,glow=vec3(31,25,22)),
    moveBy(-0.205,0.075,0.646)*stretch(0.037,0.035,0.023))
  result.art.dressTorso(root(),shawl,body.response.breath,body.response.brace,
    body.collar,build=build,stance=posture(t))
  result.art.addCheeks(root(),pads,t)

when isMainModule:
  let args=commandLineParams()
  if args.len<4:quit "one_more out width samples frame..."
  createDir(args[0])
  let width=parseInt(args[1])
  let slices=parseInt(getEnv("SLICES","1"))
  let cfg=take(width,parseInt(args[2]),12,slices,shutter=degrees(135))
  let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
  for arg in args[3..^1]:
    let i=parseInt(arg)
    if i notin 0..<frames:quit "Invalid frame"
    let stem=args[0]/align($i,4,'0')
    let start=getMonoTime()
    expose(shot,i,cfg,finish=clean,linearPath=stem & ".lin").writeFrame(stem)
    echo i," ",(getMonoTime()-start).inMilliseconds
