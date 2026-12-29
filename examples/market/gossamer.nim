## Gossamer. A close tracking pass through the middle of Leeward.
import std/[math,os,strutils,monotimes,times,json]
import sculpt/[cinema,dynamics,denoise,foley,surface]
import ./launch, ./descent, ./gather
from ./square import dressSquare,placeSquare
from ./lane import survey,gaps
from ./display import MarketView
import ../ridge/[daybreak,brocade]

let guide=crossing()
let control=paramCount()>1 and paramStr(2)=="control"
let scarf=if control:guide else:gather(guide)
let silk=sheerFinish()
var sky:Environment
let horizon=addr sky
const sunAxis=unit(vec3(-0.49,0.442,-0.83))

proc view(t:Tick):MarketView =
  let at=motionTick(t)
  let f=guide.sim.sample(at)
  let frame=int64(t).float32/2000
  let push=ease(94,102,frame)-ease(124,136,frame)
  let arc=ease(117,144,frame)
  var aim=vec3(0,0,0)
  for i in 0..12:
    let u=lerp(0.07+0.86*i.float32/12,0.012+0.193*i.float32/12,push)
    aim=aim+guide.sheet.pointAt(f,u,0.5).rawVec3*(1.0/13)
  aim=aim+vec3(0,0.108*ease(152,162,frame),0)
  let axis=unit(vec3(0.64-1.38*arc,-0.108,1))
  let depth=1.48-0.46*push+0.43*arc+0.25*ease(152,162,frame)
  let eye=aim+axis*depth
  let focus=guide.sheet.pointAt(f,lerp(0.51,0.107,push),0.5).rawVec3
  (Point[World](eye),Point[World](aim),lerp(depth,dot(eye-focus,axis),0.56+0.42*push))

proc daylight(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  let veil=exp(12*(dot(d.rawVec3,sunAxis)-1))
  horizon[](p,d,t)+vec3(0.77,0.57,0.42)*veil

proc shot(t:Tick):Exposure =
  let (eye,aim,depth)=view(t)
  let f=scarf.sim.sample(motionTick(t))
  result=composeShot(t,eye,aim)
  result.photograph(lens(52,20,3.85),metres(depth))
  let cloth=scarf.sheet.meshAt(f)
  cloth.dressWeft(scarf.sheet,f)
  result.art.put(root(),"silk",cloth,silk)
  result.art.selvedge(f,scarf.sheet,downdraft)
  result.light.sunrise()
  result.light.environment=daylight
  result.light.bloom=0.035
  result.light.halation=0.054

proc plan():Take=take(marketWidth,6,12,3,shutter=degrees(92))

proc folds(f:ParticleFrame):tuple[gap,drive:float32,point:Vec3] =
  result.gap=0.004
  var power,total:float32
  var count=0
  for h in scarf.sim.foldContacts(f,metres(result.gap)):
    result.gap=min(result.gap,h.gap)
    if h.gap>0.0018*1.08:continue
    let speed=h.slide*0.5 # half speed playback
    power+=speed*speed
    total+=speed
    result.point=result.point+h.point.rawVec3*speed
    inc count
  if total>0:
    result.point=result.point*(1'f32/total)
    result.drive=sqrt(power/count.float32)

proc record(folder:string) =
  # Keep three frames on either side of the cut for source travel and audio fades.
  var stage=soundStage(Tick(span))
  var coarse=soundStage(Tick(span))
  let steps=newJArray()
  let begin=start+(first-3)*1000
  let base=begin-(begin-start) mod dt
  var prior=scarf.sim.sample(Tick(base-dt))
  var previous=guide.sim.sample(Tick(base-dt))
  var offset=vec3(0,0,0)
  for k in countup(base,stop,dt):
    let t=Tick((k-start)*2)
    let f=scarf.sim.sample(Tick(k))
    let g=guide.sim.sample(Tick(k))
    let diag=scarf.sim.diagnose(f)
    let cam=view(t)
    let mic=listener(cam.eye,cam.aim)
    stage.flutter(t,mic,scarf.sheet,nx,ny,f,prior,diag,downdraft)
    coarse.flutter(t,mic,guide.sheet,along,across,g,previous,guide.sim.diagnose(g),downdraft)
    let (gap,drive,point)=folds(f)
    let centre=f.position(scarf.sheet.node(nx div 2,ny div 2)).rawVec3
    # Filter the sliding source in moving coordinates, including silent steps.
    if drive>0:offset=lerp(offset,point-centre,0.09)
    stage.control("folds",t,drive,mic,Point[World](centre+offset))
    var departure=0'f32
    for j in 0..ny:
      for i in 0..nx:
        let target=guide.sheet.pointAt(g,i.float32/nx,j.float32/ny)
        departure=max(departure,length(f.position(scarf.sheet.node(i,j))-target))
    steps.add %*[int64(t),diag.stretchByKind[structural],diag.maxSpeed,gap,drive,departure]
    prior=f
    previous=g
  writeFile(folder/"events.json",$stage.cueSheet())
  writeFile(folder/"guide.json",$coarse.cueSheet())
  writeFile(folder/"steps.json",$steps)
  dressSquare(cliff=true)
  let shutter=newJArray()
  for i in first..<past:
    for slice,_,t in exposureTicks(i,plan()):
      let cam=view(t)
      let f=scarf.sim.sample(motionTick(t))
      let cloth=scarf.sheet.meshAt(f)
      cloth.validate()
      var set:Sculpture
      set.placeSquare(t,empty=int64(t)>=192000)
      let gap=survey(set).gaps(cloth,cam.eye)
      var lensGap=Inf.float32
      for p in cloth.vertices:lensGap=min(lensGap,length(p.rawVec3-cam.eye.rawVec3))
      shutter.add %*[i,slice,int64(t),folds(f).gap,gap[0],gap[1],lensGap]
  writeFile(folder/"shutter.json",$shutter)

proc render() =
  let args=commandLineParams()
  if args.len==1:
    createDir(args[0])
    record(args[0])
    return
  if args.len<3 or args[1] notin ["draft","film","control"]:quit "gossamer folder draft|film|control frame..."
  createDir(args[0])
  let draft=args[1]=="draft"
  prepareDawn(if draft:576 else:1152,sunAxis=sunAxis,west=true)
  var studio:Studio
  studio.sunrise()
  sky=studio.environment
  let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
  for arg in args[2..^1]:
    let i=parseInt(arg)
    if i notin first..<past:quit "Invalid frame"
    let begin=getMonoTime()
    let stem=args[0]/align($i,4,'0')
    let cfg=if draft:take(544,4,12,1) else:plan()
    let img=expose(shot,i,cfg,finish=clean,linearPath=stem & ".lin")
    img.writeFrame(stem)
    echo i," ",(getMonoTime()-begin).inMilliseconds," ",cfg.slices

when isMainModule:render()
