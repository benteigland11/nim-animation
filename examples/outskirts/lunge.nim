## Inspect Solt's actual rehearsal from the reaching side or behind.
import std/[math,os,strutils]
import sculpt/[cinema,denoise]
import ./principals, ./passage, ./actions

let args=commandLineParams()
if args.len<4:quit "lunge DIR front|side|back WIDTH WORKERS [FRAME ...]"
let angle=case args[1]
  of "front": -0.26'f32
  of "side":0.82'f32
  of "back":1.64'f32
  else:quit "Expected front, side or back"
let width=parseInt(args[2])
let cfg=take(width,4,parseInt(args[3]),height=width*3 div 2)
createDir(args[0])
let actor=rehearsal(avenSolt)
let floorTile=blockMesh(bevel=metres(0.003))
func sky(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  vec3(0.22,0.29,0.36)*(1+0.38*d.rawVec3[1])

proc inspect(t:Tick):Exposure =
  let centre=vec3(1.10,0.885,0.265)
  let distance=4.33'f32
  let eye=centre+vec3(distance*sin(angle),0.065,distance*cos(angle))
  result=composeShot(t,Point[World](eye),Point[World](centre))
  result.photograph(lens(46,24,8),metres(distance))
  result.light.illuminate(sunlight(worldDirection(0.28,0.74,0.75),
    vec3(3.15,2.91,2.56),degrees(15)),sky,2)
  result.light.exposure=1.33
  result.light.film=fmAgXPunchy
  result.art.put(root(),"ground",floorTile,enamel(vec3(0.165,0.183,0.20),0,0.65),
    moveBy(1,-0.06,0)*stretch(14,0.12,14))
  result.art.addWalker(avenSolt,t,actor)

let clean:LinearFinish=proc(image:var Image,g:Guides)=image.denoise(g)
for n in 0..<frames:
  if args.len>4 and $n notin args[4..^1]:continue
  let name=args[0]/align($n,4,'0')
  let frame=expose(inspect,n,cfg,finish=clean,linearPath=if args.len>4:name & ".lin" else:"")
  frame.writeFrame(name)
  echo name
