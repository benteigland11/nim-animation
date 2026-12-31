## Render the scene on Rematch's avenue. film TRUCK.json GT.json DIR story|read|scout|draft|film ...
import std/[math,os,strutils,strformat,algorithm,times,json]
import sculpt/[compose,forms,finalrender,brawl,ragdoll,wreckage,fightcam,sandwake,roadwreck,sparks]
import ../breakwater/machine
import ../ford_gt/race_gt
import ../crossing/sedan
from ../crossing/avenue import city,roadTop,urbanGlsl,pavement,pane,crownDye
import sculpt/actionscore
import ../rematch/dusk
from ../rematch/takes import arena
import ./last_punch as script
import ./stage

if paramCount()<4:quit "film TRUCK.json GT.json DIR story|read|scout|draft|film ..."
let dir=paramStr(3)
var m=newFight(machine.machine.readRigid(paramStr(1)),apexRig.readRigid(paramStr(2)),dir/"takes")
m.lastPunch
echo m.report
if paramStr(4)=="story":quit 0

type
  FightView=enum shot1,shot2,shot3,shot4,shot5,shot6,shot7,shot8,shot9
  Bout=Fight
  CameraCue=fightcam.View
  Car=object
    name:string
    at:Vec3
    yaw:float32
    paint:int
let timeline=block:
  var steps:seq[ActionStep[FightView]]
  var from0=0
  for i,s in m.shots:
    let past=if i<m.shots.high:int(m.shots[i+1].start*24) else:int(m.past(0)*24)-1
    steps.add actionStep(FightView(i),past-from0,past-from0,past-from0)
    from0=past
  actionPlan(24,steps)
proc cameraAtSource(v:FightView,t,screen:float32,m:Fight,hits:openArray[Flash]):CameraCue =
  let i=ord(v)
  let past=if i<m.shots.high:m.shots[i+1].start else:m.past(0)
  result=m.shots[i].view(m,t,m.shots[i].start,past)
  result.eye=result.eye+hand(screen,0.045'f32*m.mood.shake)
  let kick=hits.jolt(t,result.eye)*m.mood.shake
  result.eye=result.eye+kick
  result.aim=result.aim+hand(screen+3.7,0.1'f32*m.mood.shake)-kick*3.4'f32
  result.eye[1]=max(result.eye[1],0.28)
proc marks(hits:var seq[Flash],loads:var seq[RoadLoad])=discard
proc wakes(w:var DustWake)=discard
proc lighting():SceneLook =
  ## The mood, on the avenue's sunset.
  result=duskAvenue()
  result.climate.exposure*=m.mood.light
  result.climate.sunColor=vec3(result.climate.sunColor[0]*m.mood.warmth,result.climate.sunColor[1],result.climate.sunColor[2]/m.mood.warmth)
proc aired(w:DustWake):string =
  ## Haze thickens with the mood too. The sunset colours are Rematch's.
  w.dustGlsl(0.0024*m.mood.haze,ceiling=46).replace("1.11,.711,.346","1.02,.60,.36").replace("1.23,1.01,.78","1.28,.74,.42")
const
  title="Last punch"
  solved=0'f32
  traffic:array[0,Car]=[]
func glints(v:FightView):bool=true
let seams=[("GT",true,0'f32,timeline.actionEnd.source.float32/24),("Breakwater",false,0'f32,timeline.actionEnd.source.float32/24)]
include ../rematch/production
