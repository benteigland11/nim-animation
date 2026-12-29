## The Unasked, the silence after the monograph closes.
import std/math
import sculpt/[acting,cinema,tailoring]
import ./players
export players
import ./basin
from ./readingroom import stack
when isMainModule:
  import std/[strutils,os]
  import sculpt/denoise

const
  reverse* = 60
  endFrame* = reverse+72

type Reading* = object
  her*:bool
  head*:Pose
  target*:Point[World]
  emotion*:Expression

func reading*(t:Tick):Reading =
  result.her = int64(t)>=reverse*2000
  let a = float32(int64(t))/48000 - (if result.her: 2.5'f32 else:0'f32)
  let br = sin(a*2.7)
  var tilt,turn,lean:float32
  if not result.her:
    let impulse = beat(0.46,1.055,1.272,1.72,a)
    let intake = beat(0.18,0.75,1.014,1.845,a)
    let stop = ease(1.28,1.79,a)
    tilt = 0.184-0.042*intake+0.033*stop
    turn = 0.24+0.022*intake-0.023*stop
    lean = 0.003*intake-0.005*stop
    result.emotion = expression(blink=blinkAt(a,1.45),concern=0.15+0.49*intake,
      jaw=0.203*impulse,press=0.34*beat(1.49,1.76,1.944,2.57,a),
      frown=0.24+0.15*stop,purse=0.15*intake,inhale=0.63*intake)
    result.emotion[innerL]*=0.6
    result.target = worldPoint(0.099+0.03*ease(0.39,0.474,a),-0.212+lean,0.51)
  else:
    tilt = -0.026+0.008*br
    turn = -0.292+0.009*br
    lean = 0.0016*br
    result.emotion = expression(blink=blinkAt(a,2.15),narrow=0.025,concern=0.056,
      press=0.145+0.11*ease(1.86,2.55,a),frown=0.28+0.12*ease(0.87,1.59,a),inhale=0.159*(1+br))
    result.emotion[downR]*=0.54
    result.target = worldPoint(-0.454+0.069*ease(0.68,0.75,a),-0.053+0.033*ease(2.23,2.32,a),1.195)
  result.head = moveBy(0,0.0017*br+lean,0)*yaw(radians(turn))*pitch(radians(tilt))*
    roll(radians(if result.her:0.012'f32 else: -0.036'f32))*moveBy(0,0.106,0)

func room(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  vec3(0.044,0.066,0.118)*(0.94+0.47*d.rawVec3[1])

let sphere = ball(1,36,18)

proc closeUp*(t:Tick,a:Reading,breath=0'f32):Exposure =
  let side = if a.her: -1'f32 else: 1'f32
  let eye = worldPoint(-side*0.089,0.023,0.99)
  result = composeShot(t,eye,worldPoint(0.042*side,-0.019,0))
  result.photograph(lens(62,15,3.75),metres(0.921))
  result.light.illuminate(sunlight(worldDirection(-side*0.76,0.31,-0.34),vec3(0.67,1.03,1.48),degrees(4)),room,2)
  result.light.bloom = 0.047
  result.light.film = fmAgXPunchy
  result.light.exposure = 1.31
  result.light.vignette = 0.54

  result.light.air.pointLight(worldPoint(-0.49*side,0.14,-0.794),vec3(0.37,0.185,0.063),metres(0.12))
  let mount = root().child(if a.her:"Corin" else:"Vale",a.head)
  result.art.addCastHead(mount,if a.her:corinDace else:edrinVale,a.emotion,a.target,readingGlasses=not a.her,teeth=a.emotion[partLips]>0)
  result.art.dressTorso(root(),if a.her:shawl else:tweed,breath,
    collar=moveBy(0,0.0056*breath,0))
  let key = enamel(vec3(0,0,0),0,0.4,glow=vec3(24.3,15.2,9.2))
  result.art.put(root(),"lamp",sphere,key,fit(0.468*side,0.23,0.365,0.092,0.097,0.092))
  let card = enamel(vec3(0,0,0),0,0.6,glow=vec3(19.8,16.1,12.3))
  result.art.put(root(),"bounce",sphere,card,fit(0.209*side,if a.her:0.034 else: -0.235,0.737,0.052,0.041,0.016))
  for i in 0..2:
    result.art.stack(root().child("bay" & $i,moveBy((i.float32-1)*1.666, -1.22,-1.571)),5+i)

proc quiet*(t:Tick):Exposure =
  let a=reading(t)
  closeUp(t,a,a.emotion[breatheL])

when isMainModule:
  let args = commandLineParams()
  if args.len<5:quit "quiet out width samples workers frame [frame ...]",1
  createDir(args[0])
  let width = parseInt(args[1])
  let cfg = take(width,parseInt(args[2]),parseInt(args[3]),height=width*5 div 12)
  for ix in 4..<args.len:
    let frame = parseInt(args[ix])
    if frame notin 0..<endFrame: quit "Frame must be in 0..131",1
    let clean:LinearFinish = proc(image:var Image,g:Guides) =
      image.denoise(g)
    let picture = expose(quiet,frame,cfg,finish=clean)
    picture.writeFrame(args[0]/align($frame,4,'0'))
    echo frame," ",picture.faces
