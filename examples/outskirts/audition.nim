## Six independent directing notes on the Scene 26 cast. No story imports.
import sculpt/cinema
when isMainModule:
  import std/[os,strutils]
  import sculpt/[denoise,acting]
  import ./players

func bounce(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  vec3(0.082,0.122,0.184)*(0.72+d.rawVec3[1]*0.38)

proc studioPortrait*(t:Tick,targetX:float32):Exposure =
  result = composeShot(t,worldPoint(0,0.002,0.92),worldPoint(targetX,-0.009,0))
  result.photograph(lens(55,15,7),metres(0.846))
  result.light.illuminate(sunlight(worldDirection(-0.62,0.479,0.48),
    vec3(1.71,1.41,1.142),degrees(33)),bounce,2)
  result.light.air.pointLight(worldPoint(0.27,0.079,-0.185),vec3(0.061,0.081,0.099))
  # Near-lens fill for the sockets and a visible practical in the cornea.
  let fill = enamel(vec3(0,0,0),0,0.8,glow=vec3(10.9,10.3,9.7))
  result.art.put(root(),"softbox",ball(1),fill,moveBy(-0.16,-0.092,0.68)*stretch(0.088,0.056,0.012))
  result.light.film = fmAgXPunchy
  result.light.exposure = 1.26

when isMainModule:
  proc audition(t:Tick):Exposure =
    let i = int(int64(t) div 2000)
    let actor = if i<3:edrinVale else:corinDace
    let side = if actor==edrinVale:1'f32 else: -1'f32
    var pose:Expression
    var turn,tilt,x,y:float32
    case i mod 3
    of 0:
      pose = expression(narrow=0.105,frown=0.68,press=0.4)
      turn = -0.263
      tilt = 0.096
      x = -0.525
      y = -0.17
    of 1:
      pose = expression(jaw=0.38,concern=0.87,inhale=0.4)
      pose[innerR]*=0.64
      turn = 0.035
      tilt = -0.051
      x = 0.089
      y = -0.103
    else:
      pose = expression(smile=0.68,narrow=0.092,concern=0.138)
      turn = 0.47
      tilt = 0.039
      x = 0.632
      y = -0.143
    result = studioPortrait(t,turn*side*0.049)
    let crown = root().child("test",yaw(radians(turn*side))*pitch(radians(tilt))*moveBy(0,0.106,0))
    result.art.addCastHead(crown,actor,pose,worldPoint(side*x,y,1.21))

  if paramCount()!=1:quit "audition NEW_DIRECTORY",1
  createDir(paramStr(1))
  let clean:LinearFinish = proc(img:var Image,g:Guides) = img.denoise(g)
  for i in 0..5:
    expose(audition,i,take(432,20,12,height=432),finish=clean).writeFrame(paramStr(1)/align($i,4,'0'))
