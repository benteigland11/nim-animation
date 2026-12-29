## Leeward. The gust carries the scarf over a retaining wall onto a lower shelf.
import std/[math,options]
import sculpt/[cinema,dynamics]
import ./launch
import ../ridge/passage

const
  shelf* = Perch(origin:vec3(10.73,-2.46,-1.51),delay:115680,firstGuard:pegs)
  frames* = 240
  span* = frames*2000

func downdraft*(p:Point[Local],t:Tick):Direction[Local] =
  let s=t.clock
  let q=sin(6*s-3*p.x-5*p.z)
  let curl=cos(9*s+8*p.z)
  let ridge=localOffset(3.84+0.74*curl,1.05+0.54*q-1.17*ease(2.53,3.26,s),-0.53+0.93*curl)
  let a=ease(1.92,2.56,s)
  let rise=ease(4.01,4.29,s)
  wind(p,t)*(1-a)+ridge*a+localOffset(0.25,5.17,-1.11)*rise

proc crossing*(site=shelf,contact=true,flow:WindFn=downdraft):Drape =
  var model:System
  result.sheet=model.rig(flow)
  if contact:model.protect(site)
  result.sim=model.simulate(settings(dt,20,damping=0.59,checkpointSteps=12,maxCheckpoints=304))

func eddy*(p:Point[Local],t:Tick):Direction[Local] =
  let s=t.clock
  downdraft(p,t)+localOffset(-1.5,-5.17,1.11)*ease(4.01,4.29,s)+
    localOffset(0.4,5.95,-0.43)*ease(4.10,4.10'f32+0.24,s)

proc listeningPerch*():Perch =
  ## Rehearse at rest, then drive the guards, skin, air and mic with one clock.
  result=Perch(origin:vec3(10.766,-2.43,-1.453),firstGuard:pegs,
    listening:true,delay:start+span div 2)
  let still=crossing(result,flow=eddy)
  let cue=still.sim.firstStrike(Tick(result.delay),pegs..<pegs+2*(sections+1))
  if cue.isNone:raise newException(ValueError,"Scarf missed both horns")
  result.delay=int64(cue.get.tick)

when isMainModule:
  import std/[os,strutils,strformat]
  var site=shelf
  for i in 0..<min(3,paramCount()):site.origin[i]=parseFloat(paramStr(i+1)).float32
  let r=crossing(site)
  var counts:array[3,int]
  var maxStrain,maxPen=0'f32
  var first=99999
  var last=0
  for k in countup(start+170000,start+frames*1000,dt):
    let f=r.sim.sample(Tick(k))
    let diag=r.sim.diagnose(f)
    maxStrain=max(maxStrain,diag.stretchByKind[structural])
    maxPen=max(maxPen,diag.maxPenetration)
    var active:array[3,bool]
    for h in r.sim.faceHits(f,0.00001):
      active[min(2,(h.obstacle-pegs) div (sections+1))]=true
    for i,on in active:
      if on:
        counts[i]+=1
        first=min(first,(k-start) div 1000)
        last=(k-start) div 1000
  let p=r.sheet.pointAt(r.sim.sample(Tick(start+frames*1000)),0.5,0.5)
  echo &"{site.origin} {counts} frames {first}..{last} stretch {maxStrain:.4f} intrusion {maxPen:.6f} end {p.x:.2f} {p.y:.2f} {p.z:.2f}"
