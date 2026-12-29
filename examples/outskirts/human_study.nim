## A single actor, four mechanical views and a fitted performance.
import std/[os,strutils]
import sculpt/[anatomyview,cinema,denoise]
import ./principals, ./passage, ./actions

let args=commandLineParams()
if args.len<3:quit "human_study folder width workers [frame ...]"
let width=parseInt(args[1])
createDir(args[0])
let cfg=take(width,2,parseInt(args[2]),height=width div 2)
let seated=getEnv("BENCH")=="1"
let rig=rehearsal(avenSolt,avenSolt,seated)
let clean:LinearFinish=proc(image:var Image,g:Guides)=image.denoise(g)
func sky(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].}=vec3(0.095,0.14,0.18)*(1+0.40*d.rawVec3[1])
proc shot(t:Tick):Exposure =
  result=composeShot(t,worldPoint(0,0.94,7),worldPoint(0,0.91,0))
  let focal=if seated:65 else:72
  result.photograph(lens(focal.float32,24,8),metres(7))
  result.light.illuminate(sunlight(worldDirection(-0.65,0.75,0.58),vec3(3.8,3.5,3.2),degrees(7)),sky,2)
  result.light.film=fmAgXPunchy
  result.light.exposure=1.23
  let base=root().child("stage",identity[Local,Local]())
  result.art.put(base,"floor",blockMesh(vec3(11,0.1,9)),enamel(vec3(0.12,0.15,0.17),0,0.78),moveBy(0,-0.05,0))
  result.art.put(base,"wall",blockMesh(vec3(12,6,0.1)),enamel(vec3(0.06,0.095,0.125),0,0.83),moveBy(0,2,-1.8))
  let w=rig.beatAt(t)
  for i in 0..4:
    let site=root().child("view" & $i,moveBy((i-2).float32*0.865+0.06+0.14*ease(0.03,0.38,w.gait.pelvis[2]),0,0)*yaw(radians(-0.61)))
    if seated:
      let stool=enamel(vec3(0.11,0.07,0.045),0,0.73)
      result.art.put(site,"bench",blockMesh(vec3(0.43,0.05,0.34),bevel=metres(0.012)),stool,moveBy(0,0.493,-0.378))
      result.art.put(site,"base",blockMesh(vec3(0.26,0.468,0.23)),stool,moveBy(0,0.234,-0.378))
    if i==4:result.art.dressWalker(site,avenSolt,t,rig)
    else:result.art.inspectBody(site,BodyView(i),t,w,rig.actor,rig.tissue)
var selected:set[0..frames-1]
for i in 3..<args.len:selected.incl(parseInt(args[i]))
for n in 0..<frames:
  if selected!={} and n notin selected:continue
  let name=args[0]/align($n,4,'0')
  let frame=expose(shot,n,cfg,finish=clean,linearPath=if n in [0,49,95]:name & ".lin" else:"")
  frame.writeFrame(name)
  echo name
