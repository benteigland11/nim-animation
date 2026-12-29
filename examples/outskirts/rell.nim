## Tovin Rell, an eye-line change from instruments to the horizon.
import std/math
import sculpt/[tailoring,cinema,effects]
import ./tovin, ./players
from ./audition import studioPortrait
when isMainModule:
  import std/[os,strutils]
  import sculpt/denoise

func skylight(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  vec3(0.033,0.064,0.106)*(0.78+d.rawVec3[1]*0.32)

let globe = ball(1,28,14)
let rail = sweep(proc(u:float32):Point[Local]=localPoint(0,u-0.5,0),1,1,16)

proc flightDeck*(t:Tick,turn:float32,port=true):Exposure =
  result = composeShot(t,worldPoint(-0.107,0.012,0.99),worldPoint(0.038+turn*0.053,-0.013,0))
  result.photograph(lens(51,15,2.65),metres(0.928))
  result.light.illuminate(sunlight(worldDirection(-0.68,0.26,-0.51),
    vec3(1.19,1.88,2.73),degrees(7)),skylight,2)
  result.light.bloom = 0.035
  result.light.film = fmAgXPunchy
  result.light.exposure = 1.29
  result.light.vignette = 0.43
  let black = vec3(0,0,0)
  let panel = enamel(black,0,0.4,glow=vec3(14.6,10.64,7.1))
  let gauges = enamel(black,0,0.4,glow=vec3(3.24,6.7,8.3))
  if port:result.art.put(root(),"port",globe,panel,moveBy(0.47,0.199,0.345)*stretch(0.116,0.16,0.105))
  result.art.put(root(),"display",globe,gauges,moveBy(-0.181,-0.159,0.51)*stretch(0.114,0.04,0.065))
  result.light.air.pointLight(worldPoint(0.21,0.23,-0.414),vec3(0.181,0.083,0.035),metres(0.087))
  let wall = enamel(vec3(0.016,0.025,0.035),0.33,0.48)
  let metal = enamel(vec3(0.066,0.079,0.088),0.67,0.32)
  let amber = enamel(black,0,0.6,glow=vec3(3.7,1.65,0.41))
  let strip = enamel(black,0,0.6,glow=vec3(0.92,1.84,2.38))
  let bay = root().child("rack",moveBy(0,0,-0.78)*roll(radians(-0.132)))
  for i in -3..5:
    let x = float32(i)*0.135
    result.art.put(bay,"cell" & $i,rail,wall,moveBy(x,0,-0.15)*stretch(0.095,1,0.075))
    result.art.put(bay,"rib" & $i,rail,metal,moveBy(x-0.06,0,0)*stretch(0.016,1,0.024))
  result.art.put(bay,"running",rail,strip,moveBy(-0.185,0.093,0.04)*stretch(0.008,0.42,0.008))
  for i in 0..4:
    let x = 0.332+0.025*i.float32
    result.art.put(bay,"lamp" & $i,globe,if i==3:metal else:amber,
      moveBy(x,0.135,0.035)*stretch(0.006,0.006,0.006))
    if i<2:result.art.put(bay,"level" & $i,rail,strip,
      moveBy(x,0.035,0.035)*stretch(0.004,0.027+0.033*i.float32,0.004))

# Same pigment, haircut, iris, lights and performance. Change the proportions.
let alternate = newFace(FaceShape(jaw: -0.36, chin: -0.25, angular: -0.49,
  cheekbones: -0.45, hollow: -0.72, noseWidth: -0.27, noseTip: -0.47,
  noseDepth: -0.53, brow: -0.34, lip:0.37, lowerLip:0.31, underEye:0.46))

proc flightCue*(t:Tick):tuple[turn:float32,head:Pose,face:Expression,mark:Point[World]] =
  let i = int64(t) div 2000
  # Frames 52..99 repeat the motion on the studio stage.
  let frame = if i>=52:i-52 else:min(i,47)
  let a = frame.float32/24
  let glance = ease(0.46,0.57,a)
  let lift = ease(0.49,1.23,a)
  let turn = -0.32+0.54*lift+0.023*sin(3.8*a)
  let head = (yaw(radians(turn))*pitch(radians(0.165-0.19*lift+0.009*sin(5*a)))*moveBy(0,0.105,0))
  # A small corrective fixation follows the large saccade. The eyes settle
  # before the head, then he studies a second point on the horizon.
  let adjust = ease(0.68,0.759,a)
  let scan = ease(1.47,1.547,a)
  let mark = worldPoint(-0.46+0.808*glance+0.042*adjust-0.083*scan,
    -0.522+0.479*glance+0.013*adjust-0.019*scan,1.14)
  var face = expression(blink=beat(0.37,0.455,0.485,0.59,a),narrow=0.087*(1-lift),frown=0.55-0.32*lift,
    press=0.42-0.32*lift+0.14*scan,concern=0.14*lift+0.17*beat(0.48,0.7,0.79,1.31,a),inhale=0.104*(1+sin(3*a)))
  face[innerR]*=0.55
  face[downL]*=0.65
  face[narrowR]+=0.05*scan
  (turn,head,face,mark)

proc opticsTest*(t:Tick,optics:EyeOptics,port=true):Exposure =
  let i = int64(t) div 2000
  let (turn,pose,face,mark) = flightCue(t)
  let head = root().child("cast",pose)
  if i>=48:
    result = studioPortrait(t,turn*0.049)
    result.photograph(lens(48,15,7),metres(0.846))
  else:
    result = flightDeck(t,turn,port)
  result.art.dressTorso(root(),flight,face[breatheL])
  if i in 48..49:
    result.art.addCastHead(head,if i==48:edrinVale else:corinDace,face,mark,optics=optics)
  elif i==51:
    result.art.addCastHead(head,alternate,face,mark,optics=optics)
  else:
    result.art.addCastHead(head,tovinRell,face,mark,optics=optics)

proc screenTest*(t:Tick):Exposure = opticsTest(t,projectedIris)

when isMainModule:
  let args = commandLineParams()
  if args.len<5:quit "rell out width samples workers frame [frame ...]",1
  createDir(args[0])
  let width = parseInt(args[1])
  let clean:LinearFinish = proc(image:var Image,g:Guides) = image.denoise(g)
  for ix in 4..<args.len:
    let frame = parseInt(args[ix])
    if frame notin 0..99:quit "Use 0..47 for the shot or 48..51 for cast portraits or 52..99 for studio motion",1
    let cfg = take(width,parseInt(args[2]),parseInt(args[3]),height=if frame>=48:width else:width*9 div 16)
    proc testShot(t:Tick):Exposure =
      when defined(layeredEyes):opticsTest(t,layeredCornea)
      else:screenTest(t)
    let picture = expose(testShot,frame,cfg,finish=clean)
    picture.writeFrame(args[0]/align($frame,4,'0'))
    echo frame," ",picture.faces
