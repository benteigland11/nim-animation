## Red silk above the pass. An unpinned cloth study.
import std/[math,os,strutils,json,monotimes,times]
import sculpt/[cinema,dynamics,foley,surface]
import ./brocade
import ./daybreak
when defined(marketFlight) or defined(passage):import ../market/lane
import sculpt/denoise

when defined(passage):
  import ./passage
  var goat:Billy

const
  nx=60
  ny=10
  frames=when defined(passage):120 else:72
  duration=frames*2000
  preroll=4800
  step=80

func seconds(t:Tick):float32=int64(t).float32/48000
func physical(t:Tick):Tick=Tick(preroll+int64(t) div 2)
func pulse(t,w:float32):float32=exp(-t*t/(w*w))
func wind(p:Point[Local],t:Tick):Direction[Local]=
  let s=t.seconds
  let crest=sin(8*p.x-11*s+3*p.z)
  let rush=pulse(s-0.57,0.18)+0.65*pulse(s-1.23,0.21)
  result=localOffset(2.38+1.35*rush+0.34*crest,0.61+0.79*crest+1.22*rush,
    -0.36+1.01*sin(8*p.x-15*s)+0.29*cos(14*p.y-7*s))
  when defined(passage):
    let gust=ease(0.024,0.19,t.elapsed)
    result=result+localOffset(0.37*gust,4.1*gust,-0.84*gust)

func cut(u,v:float32):Point[Local]=
  let angle=0.51*sin(8.3*u)+0.31*cos(15*u)-0.22
  let r=shortSide*(v-0.5)
  let curl=0.004*cos(39*v+5*u)+0.0027*sin(24*v-4*u)
  localPoint(longSide*(u-0.5),r*cos(angle)-curl*sin(angle)+0.046*sin(9*u)+0.21*u,
    r*sin(angle)+curl*cos(angle)+0.069*sin(13*u-0.35))

var model:System
let sheet=model.cloth(nx,ny,cut,mass=0.021,stretch=0.0000005,shear=0.000003,flex=0.57)
model.airflow(wind)
model.selfContact(metres(0.003),0.23)
let solver=settings(step,13,damping=0.59,checkpointSteps=12,maxCheckpoints=160)
when defined(passage):
  let freeFlight=model
  model.protect()
let sim=model.simulate(solver)

when defined(passage):
  if paramCount()==2 and paramStr(2)=="control":
    createDir(paramStr(1))
    let free=freeFlight.simulate(solver)
    var trace=newJArray()
    for k in countup(0,preroll+duration div 2,step):
      let a=sim.sample(Tick(k))
      let b=free.sample(Tick(k))
      var peak,squared:float32
      for i,p in a.positions:
        let d=length(p-b.positions[i])
        peak=max(peak,d)
        squared+=d*d
      trace.add %*[(k-preroll)*2,peak,sqrt(squared/a.positions.len.float32)]
    writeFile(paramStr(1)/"control.json",$trace)
    quit(0)
  if paramCount()==0:
    sim.scout(sheet)
    quit(0)

proc anchor(f:ParticleFrame,u:float32):Vec3 =
  for i in -3..3:result=result+sheet.pointAt(f,u+0.047*i.float32,0.5).rawVec3*(1'f32/7)

proc view(t:Tick,f:ParticleFrame):tuple[eye,aim:Point[World],depth:float32] =
  let s=t.seconds
  let travel=ease(0,3,s)
  when defined(marketFlight) or defined(passage):
    let focus=f.anchor(0.5)
    let aim=focus+vec3(0.06,-0.18*(1-travel),0)
    let axis=unit(vec3(0.18+0.36*travel,-0.064+0.153*travel,-1))
    let eye=aim-axis*(3.63-1.67*ease(0,1.77,s)+0.54*ease(1.66,3,s))
    when defined(passage):
      let change=ease(2.92,3.79,s)
      let follow=lerp(aim,ledge+vec3(-0.046,0.133-0.125*ease(4.12,4.81,s),0),change)
      let dolly=lerp(eye,ledge+vec3(-0.915+0.284*ease(3.82,5,s),0.035,1.461-0.247*ease(3.64,4.87,s)),change)
      let mark=lerp(focus,ledge+vec3(0,0.076,0.062),change)
      return (Point[World](dolly),Point[World](follow),dot(mark-dolly,unit(follow-dolly)))
    else:return (Point[World](eye),Point[World](aim),dot(focus-eye,axis))
  else:
    let close=pulse(s-1.032,0.576)
    let focus=f.anchor(0.5-0.304*close)
    let target=focus+vec3(0,0.034*sin(5*s+0.18)+0.037*ease(1.53,2.17,s),0)
    let axis=unit(vec3(0.39-0.29*travel,0.208-0.034*sin(3*s),-1))
    let eye=target-axis*(2.11-1.21*close+0.74*ease(1.32,2.14,s))
    (Point[World](eye),Point[World](target),dot(focus-eye,axis))

let aged=paramCount()>=2 and paramStr(2)=="worn"
let silk=if aged:wornFinish() else:silkFinish(paramCount()>=2 and paramStr(2)=="solid")

const lightAxis=unit(vec3(-0.342,0.33,-0.95))
var surround:Environment
let radiance=addr surround
proc sunward(eye:Point[World],ray:Direction[World],t:Tick):Vec3 {.raises:[].} =
  let c=radiance[](eye,ray,t)
  let cosine=dot(ray.rawVec3,lightAxis)
  let veil=exp(8.6*(cosine-1))
  result=c+vec3(1.23,0.96,0.71)*veil
  when defined(passage):
    # A pale cliff facing the ledge, behind the camera.
    let bounce=ease(-1.97,-2.92,eye.y)*ease(0.31,0.97,ray.z)
    result=result+vec3(0.91,0.749,0.59)*bounce

proc shot(t:Tick):Exposure =
  let f=sim.sample(physical(t))
  let v=view(t,f)
  result=composeShot(t,v.eye,v.aim)
  when defined(marketFlight) or defined(passage):
    when defined(passage):
      result.photograph(lens(34,18,2.42+3.1*ease(2.92,3.62,t.seconds)),metres(v.depth))
    else:result.photograph(lens(34,18,2.42),metres(v.depth))
    result.art.placeLane(t)
  else:result.photograph(lens(39,18,6.3),metres(v.depth))
  let clothMesh=sheet.meshAt(f)
  if aged:clothMesh.dressWeft(sheet,f)
  when defined(passage):
    if int64(t)>=119000:result.art.animal(goat,physical(t),clothMesh)
  result.art.put(root(),"cloth",clothMesh,silk)
  result.art.selvedge(f,sheet,wind)
  result.light.sunrise()
  when defined(passage):result.light.air.vapor(physical(t))
  result.light.environment=sunward
  result.light.bloom=0.051
  result.light.halation=0.064

proc plan(i:int):Take =
  when defined(marketFlight) or defined(passage):take(1024,4,12,3,shutter=degrees(108))
  else:take(1024,3,12,7,shutter=degrees(74))

proc clearance(f:ParticleFrame):float32 =
  result=0.005
  for hit in sim.foldContacts(f,metres(result)):result=min(result,hit.gap)

proc record(folder:string) =
  var stage=soundStage(Tick(duration))
  when defined(passage):
    var track:CatchTrack
    let touches=newJArray()
    let surfaces=newJArray()
    let bareGoat=makeBilly(0.05,russet=true)
  var rows,shutter:JsonNode
  rows=newJArray()
  shutter=newJArray()
  var prior=sim.sample(Tick(0))
  for k in countup(0,preroll+duration div 2,step):
    let f=sim.sample(Tick(k))
    let diag=sim.diagnose(f)
    let gap=clearance(f)
    let clock=(k-preroll)*2
    rows.add %*[clock,gap,diag.stretchByKind[structural],diag.maxSpeed]
    if clock>=0 and clock<duration:
      let t=Tick(clock)
      let mount=view(t,f)
      let mic=listener(mount.eye,mount.aim)
      when defined(passage):
        let n=track.recordAnimal(stage,sim,f,prior,t,mic)
        if n!=[0,0,0]:touches.add %*[clock,n,diag.maxPenetration]
      stage.flutter(t,mic,sheet,nx,ny,f,prior,diag,wind)
    prior=f
  writeFile(folder/"events.json",$stage.cueSheet())
  writeFile(folder/"steps.json",$rows)
  when defined(passage):writeFile(folder/"touches.json",$touches)
  when defined(marketFlight) or defined(passage):surveyLane()
  for i in 0..<frames:
    for slice,_,t in exposureTicks(i,plan(i)):
      let f=sim.sample(physical(t))
      let diag=sim.diagnose(f)
      shutter.add %*[i,slice,int64(t),clearance(f),diag.stretchByKind[structural]]
      when defined(marketFlight) or defined(passage):
        let gaps=laneGaps(sheet.meshAt(f),view(t,f).eye)
        for g in gaps:shutter[shutter.len-1].add %g
      when defined(passage):
        if i>=60:surfaces.add %*[i,slice,int64(t),bodyGaps(bareGoat,f.time,sheet.meshAt(f))]
  writeFile(folder/"shutter.json",$shutter)
  when defined(passage):writeFile(folder/"surfaces.json",$surfaces)

let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
let args=commandLineParams()
if args.len==0:quit "silk output [draft|film|solid|worn frame...]"
createDir(args[0])
if args.len==1:
  record(args[0])
  quit(0)
if args.len<3 or args[1] notin ["draft","film","solid","worn"]:quit "Expected draft, film, solid or worn and frame numbers"
let draft=args[1]=="draft"
prepareDawn(if draft:540 else:960,sunAxis=lightAxis)
when defined(marketFlight) or defined(passage):prepareLane()
when defined(passage):goat=makeBilly(if draft:0.23 else:0.87,russet=true)
var daylight:Studio
daylight.sunrise()
surround=daylight.environment
for arg in args[2..^1]:
  let i=parseInt(arg)
  if i notin 0..<frames:quit "Frame outside shot"
  let start=getMonoTime()
  let stem=args[0]/align($i,4,'0')
  let cfg=if draft:take(512,3,12,1) else:plan(i)
  let img=expose(shot,i,cfg,finish=clean,linearPath=stem & ".lin")
  img.writeFrame(stem)
  echo i," ",(getMonoTime()-start).inMilliseconds," ",cfg.slices
