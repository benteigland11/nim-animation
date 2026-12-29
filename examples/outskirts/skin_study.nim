## Locked camera and pose. Only the incident light changes between rows.
import sculpt/[cinema,subtext]
import ./principals, ./tovin

type Condition* = enum overcast, sun, interior
let players = [castList[corinDace],tovinRell,castList[edrinVale]]
const names = ["corin","tovin","vale"]

func cloud(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  vec3(0.33,0.42,0.54)*(0.89+0.78*d.rawVec3[1])

func day(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  vec3(0.125,0.19,0.29)*(0.86+0.74*d.rawVec3[1])

func room(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  vec3(0.064,0.038,0.023)*(0.88+0.75*d.rawVec3[0])

proc portrait*(actor:CastFace,t:Tick,light:Condition,fullHead=false):Exposure =
  result=composeShot(t,worldPoint(0.072,-0.012,1.08),worldPoint(-0.006,(if fullHead:0.003 else: -0.032),0))
  result.art.stillFaces=true
  result.photograph(lens(86,(if fullHead:23.4 else:15.6),6.3),metres(1.005))
  case light
  of overcast:
    result.light.illuminate(sunlight(worldDirection(0.4,0.84,-0.53),
      vec3(0.85,1.08,1.43),degrees(70)),cloud,2)
    result.art.lightPanel(root(),"sky",metres(1.34),metres(1.20),
      vec3(2.05,2.10,2.20),moveBy(-0.47,0.48,0.69)*yaw(radians(-0.60))*pitch(radians(-0.53)))
  of sun:
    result.light.illuminate(sunlight(worldDirection(-0.90,0.29,0.32),
      vec3(5.95,4.86,3.71),degrees(0.53)),day,2)
    result.art.lightPanel(root(),"wall",metres(1.10),metres(1.15),
      vec3(0.46,0.52,0.62),moveBy(0.69,0.23,0.54)*yaw(radians(0.91)))
  of interior:
    result.light.illuminate(sunlight(worldDirection(-0.61,0.36,-0.70),
      vec3(0.94,1.71,2.73),degrees(14)),room,2)
    result.art.lightPanel(root(),"lamp",metres(0.38),metres(0.54),
      vec3(10.6,6.70,4.08),moveBy(0.52,0.24,0.54)*yaw(radians(0.77))*pitch(radians(-0.34)))
    result.art.lightPanel(root(),"window",metres(0.67),metres(0.9),
      vec3(0.38,0.62,0.87),moveBy(-0.71,0.1,0.44)*yaw(radians(-1.02)))
  let glint=case light
    of overcast:vec3(24,26,29)
    of sun:vec3(17,18,20)
    of interior:vec3(31,23,15)
  let side=if light==interior:1.0 else: -1.0
  result.art.put(root(),"reflection",ball(1,24,12),enamel(vec3(0,0,0),0,0.5,glow=glint),
    moveBy(0.21*side,0.11,0.64)*stretch(0.037,0.031,0.025))
  result.light.film=fmAgXPunchy
  result.light.exposure=1.06
  result.light.vignette=0.28
  let mark=worldPoint(-0.20,0.016,1.41)
  let note=shiftFocus(mark,mark,0,follow=0.71).directLook(actor.role,t,expression())
  result.art.addReaction(root(),actor,note.body,note.mark,note.crown)

when isMainModule:
  import std/[os,strutils]
  import sculpt/denoise
  let args=commandLineParams()
  if args.len<4:quit "skin_study DIR WIDTH SPP WORKERS [corin|tovin|vale ...]"
  let width=parseInt(args[1])
  let fullHead=getEnv("FULL_HEAD")=="1"
  let cfg=take(width,parseInt(args[2]),parseInt(args[3]),height=if fullHead:width*6 div 5 else:width*9 div 10)
  let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
  createDir(args[0])
  for i,name in names:
    if args.len>4 and name notin args[4..^1]:continue
    let actor=if getEnv("CONTROL")=="1":players[i].withDermis(nil) else:players[i]
    for light in Condition:
      if getEnv("LIGHT")!="" and getEnv("LIGHT") != $light:continue
      proc shot(t:Tick):Exposure=portrait(actor,t,light,fullHead)
      let stem=args[0]/(name & "-" & $light)
      expose(shot,0,cfg,finish=clean,linearPath=stem & ".lin").writeFrame(stem)
      echo stem
