## First light. The display rail as the market opens.
import std/[math,os,strutils,monotimes,times,json]
import sculpt/[cinema,dynamics,surface,denoise,foley,contacts]
import ./launch, ./square, ./display
from ./lane import survey,gaps
import ../ridge/[daybreak,brocade]

const frames=96
var scarf=hang()
let fabric=silkFinish()
let empty=paramCount()>1 and paramStr(2)=="empty"

proc view(t:Tick,f:ParticleFrame):MarketView=scarf.opening(t,f)

var sky:Environment
let horizon=addr sky
proc bounce(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  horizon[](p,d,t)+vec3(0.76,0.624,0.56)*ease(0.19,1,d.z)

proc shot(t:Tick):Exposure =
  let f=scarf.sim.sample(motionTick(t))
  let (eye,aim,depth)=view(t,f)
  result=composeShot(t,eye,aim)
  result.photograph(lens(36,18,4.7),metres(depth))
  result.art.placeSquare(t,empty)
  result.art.put(root(),"silk",scarf.sheet.meshAt(f),fabric)
  result.art.selvedge(f,scarf.sheet,wind)
  result.light.sunrise()
  result.light.environment=bounce
  result.light.halation=0.055
  result.light.bloom=0.035

const duration=frames*2000
proc plan():Take=take(1024,5,12,3,shutter=degrees(96))

proc record(folder:string) =
  var stage=soundStage(Tick(duration))
  var prior=scarf.sim.sample(Tick(0))
  let steps=newJArray()
  var source=vec3(-0.39,poleHeight,0)
  for k in countup(0,start+duration div 2,dt):
    let f=scarf.sim.sample(Tick(k))
    let diag=scarf.sim.diagnose(f)
    let i=(k-start)*2
    let (hits,slip)=scarf.sim.railContact(f,source)
    steps.add %*[i,hits,slip,diag.stretchByKind[structural],diag.maxPenetration]
    if i>=0 and i<duration:
      let t=Tick(i)
      let cam=view(t,f)
      let mic=listener(cam.eye,cam.aim)
      stage.flutter(t,mic,scarf.sheet,along,across,f,prior,diag,wind)
      stage.control("rail",t,slip,mic,Point[World](source))
    prior=f
  let drift=stage.feet(scarf,duration,view)
  writeFile(folder/"events.json",$stage.cueSheet())
  writeFile(folder/"steps.json", $(%*{"samples":steps,"plantedDrift":drift}))
  dressSquare()
  let shutter=newJArray()
  for i in 0..<frames:
    for slice,_,t in exposureTicks(i,plan()):
      let f=scarf.sim.sample(motionTick(t))
      let mesh=scarf.sheet.meshAt(f)
      var pair,set:Sculpture
      pair.put(root(),"rail",rail,fabric)
      pair.put(root(),"silk",mesh,fabric)
      let clearance=pair.surfaceGap("/rail","/silk").toFloat32
      var fold=0.005'f32
      for h in scarf.sim.foldContacts(f,metres(fold)):fold=min(fold,h.gap)
      set.placeSquare(t)
      let space=survey(set).gaps(mesh,view(t,f).eye,"/rack/rail")
      shutter.add %*[i,slice,int64(t),clearance,fold,space[0],space[1]]
  writeFile(folder/"shutter.json",$shutter)

proc render() =
  let args=commandLineParams()
  if args.len==1:
    createDir(args[0])
    record(args[0])
    return
  if args.len<3 or args[1] notin ["draft","film","empty"]:quit "firstlight folder draft|film|empty frame..."
  let draft=args[1]=="draft"
  createDir(args[0])
  prepareDawn(if draft:584 else:1100,sunAxis=vec3(-0.66,0.565,-0.76))
  var studio:Studio
  studio.sunrise()
  sky=studio.environment
  dressSquare()
  let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
  for arg in args[2..^1]:
    let i=parseInt(arg)
    if i notin 0..<frames:quit "Invalid frame"
    let start=getMonoTime()
    let stem=args[0]/align($i,4,'0')
    let cfg=if draft:take(544,4,12,1) else:plan()
    let img=expose(shot,i,cfg,finish=clean,linearPath=stem & ".lin")
    img.writeFrame(stem)
    echo i," ",(getMonoTime()-start).inMilliseconds," ",cfg.slices

when isMainModule:render()
