import std/[math,os,strutils,strformat,algorithm,times]
import sculpt/[compose,forms,finalrender,brawl,ragdoll,wreckage,fightcam,sandwake,roadwreck,sparks]
import ../breakwater/machine
import ../ford_gt/race_gt
import ../crossing/sedan
from ../crossing/avenue import city,roadTop,urbanGlsl,pavement,pane,crownDye
import ./[takes,sequence,coverage,dusk]

if paramCount()<4:quit "film TRUCK.json GT.json DIR read|slices|preflight|film|draft|scout ..."
let dir=paramStr(3)
var m=castOf(machine.machine.readRigid(paramStr(1)),apexRig.readRigid(paramStr(2))).fight(dir/"takes")
m.shaken

# Its claws drag, then every stride of the run bites. The solver takes over at the leap.
proc claw(s:RigSide,t:float32):Vec3=m.pose(true,t).foot[s].point(m.crew.gt.bones.ankle[s])
const (grab0,grab1)=(launch-skidding-1.0'f32,launch-0.98'f32)
proc marks(hits:var seq[Flash],loads:var seq[RoadLoad]) =
  for s in RigSide:
    let (a,b)=(claw(s,grab0),claw(s,grab1))
    loads.add drag(a[0],a[2],b[0],b[2],grab0,grab1,0.42,0.10,heave=0.05,hop=0.25,chunks=46,throwing=4)
    for k in 0..<int((grab1-grab0)/0.03):
      let t=grab0+k.float32*0.03
      let p=claw(s,t)
      hits.add Flash(t:t,at:vec3(p[0],0.05,p[2]),normal:vec3(0,1,0),slip:vec3(0,0,(road(t+0.05)-road(t))*20),
        energy:2.2e4*(1-0.6'f32*k.float32*0.03/(grab1-grab0)),speed:14,a:"gt.claw",b:"ground")
  for i,at in [-0.98'f32,-0.70,-0.42,-0.14]:
    let p=claw((if i mod 2==0:starboard else:port),launch+at)
    loads.add drag(p[0],p[2]+0.5,p[0],p[2]-0.7,launch+at,launch+at+0.16,0.75,0.10+0.02*i.float32,heave=0.05,hop=0.3,chunks=34,throwing=4.5)
proc wakes(w:var DustWake) =
  # A rolling wall behind the claws, then a kick from every stride.
  for k in 0..10:
    let t=lerp(grab0+0.1,grab1,k.float32/10)
    let p=claw((if k mod 2==0:port else:starboard),t)
    w.release dustCue(vec3(p[0],0.15,p[2]),vec3(0.3,0,-3.2+0.15*k.float32),timeline.screenSeconds(t),3.0,1.7,1.35,1.7)
  for i,at in [-0.98'f32,-0.70,-0.42,-0.14]:
    let p=claw((if i mod 2==0:starboard else:port),launch+at)
    w.release dustCue(vec3(p[0],0.12,p[2]),vec3(0,0,1.6),timeline.screenSeconds(launch+at),2.4,1.5,1.2,1.6)

const
  title="Rematch"
  solved=takes.launch
func glints(v:FightView):bool=v!=waiting # That one looks up the avenue, sun behind the lens.
let seams=[("GT",true,launch-strides,timeline.actionEnd.source.float32/24), # Before that it is a car.
  ("Breakwater",false,0'f32,timeline.actionEnd.source.float32/24)]
include production
