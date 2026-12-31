import std/[math,os,strutils,strformat,algorithm,json,times]
import sculpt/[compose,forms,finalrender,brawl,ragdoll,roadcar,wreckage,fightcam,sandwake,roadwreck,sparks]
import ../breakwater/machine
import ../ford_gt/race_gt
import ../crossing/sedan
from ../crossing/avenue import city,roadTop,pavement,pane,crownDye
import ./[takes,sequence,coverage,marks,light,gridlock]

if paramCount()<4:quit "film TRUCK.json GT.json DIR read|floor|slices|preflight|film|draft|scout ..."
let dir=paramStr(3)
var m=castOf(machine.machine.readRigid(paramStr(1)),apexRig.readRigid(paramStr(2))).fight(dir/"takes")
m.shaken

proc marks(hits:var seq[Flash],loads:var seq[RoadLoad])=m.marks(hits,loads)
proc wakes(w:var DustWake) =
  # A rolling wall behind each skid.
  for n,k in m.skids:
    let thick=[1.0'f32,0.55,0.35][n]
    let count=[8,6,3][n]
    for i in 0..<count:
      let t=lerp(k.start+0.04,k.stop,i.float32/count.float32)
      let side=if i mod 2==0:port else:starboard
      let at=m.pose(true,t).foot[side].point(m.crew.gt.bones.ankle[side])
      let way=(m.centre(true,t+0.05)-m.centre(true,t-0.05))*2.2'f32
      w.release dustCue(vec3(at[0],0.15,at[2]),vec3(way[0]+0.3,0,way[2])*(1-0.6'f32*i.float32/count.float32),
        timeline.screenSeconds(t),[2.6'f32,2.0,1.6][n],1.6*thick,1.3*thick,1.6*thick)
  # A kick from every stride.
  for l in m.strides(tread(1,0.1)):
    w.release dustCue(vec3(l.at[0],0.12,l.at[1]),vec3(0,0,1.6),timeline.screenSeconds(l.start),2.2,1.3,1.0,1.3)
  # Rubber, from whichever tyres are really spinning or sliding, and thrown the way the
  # tread throws it. Thin, because the car has to be seen through it.
  proc rubber(w:var DustWake,car:DrivenCar,since,past,thick:float32) =
    var t=since+0.02'f32
    var n=0
    while t<past:
      let q=car.tyre(t-since,n mod 4)
      let hot=q.scrub
      if hot>2.5:
        w.release dustCue(q.at+vec3(0,0.12,0),car.at(t-since).aim(vec3(0,0,1))*(-0.35'f32*q.along)+vec3(0.2,0.3,0),
          timeline.screenSeconds(t),1.7,0.9,0.8,min(1.1'f32,hot*0.09)*thick)
      inc n
      t+=0.024
  w.rubber(m.launch,m.folded,m.strike2-0.05'f32,1)
  w.rubber(m.exit,m.left,m.left+3.3'f32,1.9)
  when busy: # And off everybody who stands on the brakes, while he can be seen doing it.
    for q in m.street.cars:
      if q.name notin ["silver","follower","cab","carrier","latecomer"]:continue
      var (t,n)=(0'f32,0)
      while t<20:
        let tyre=q.tyreOf(t,n mod 4)
        if tyre.scrub>3:
          w.release dustCue(tyre.at+vec3(0,0.12,0),q.speed(t)*0.25'f32+vec3(0.2,0.3,0),timeline.screenSeconds(t),1.5,0.8,0.7,min(0.8'f32,tyre.scrub*0.07))
        inc n
        t+=0.07
    # Its claws throw up the road as it swings on the van, and the van goes sideways on its tyres.
    let van=m.street.cars[m.street.named("van")]
    for i in 0..15:
      let t=lerp(m.catches+0.03'f32,m.swing.letGo+0.25'f32,i.float32/15)
      let at=m.pose(true,t).foot[RigSide(i mod 2)].point(m.crew.gt.bones.ankle[RigSide(i mod 2)])
      let way=(m.centre(true,t+0.05)-m.centre(true,t-0.05))*2.4'f32
      w.release dustCue(vec3(at[0],0.15,at[2]),vec3(way[0]+0.3,0.2,way[2]),timeline.screenSeconds(t),2.0,1.2,1.0,0.75)
      let tyre=m.carAt(van,t).point(vec3((if i mod 2==0:0.87'f32 else: -0.87),-0.95,(if i mod 4<2:1.8'f32 else: -1.8)))
      w.release dustCue(vec3(tyre[0],0.12,tyre[2]),van.speed(t)*0.25'f32+vec3(0.2,0.3,0),timeline.screenSeconds(t),1.6,0.9,0.8,0.6)
  # Grit off every corner it rolls over.
  for q in m.roll.slaps:
    w.release dustCue(q.at+vec3(0,0.15,0),m.roll.velocity*0.8'f32+vec3(0,0.6,0),timeline.screenSeconds(q.t),2.0,1.2,1.1,min(1.2'f32,0.35+q.speed*0.18))

proc settling(t:float32):tuple[thick,lasting:float32] =
  ## The air has to clear for what matters: a machine changing shape, and who is
  ## standing at the end.
  if t>m.trip-0.2:(0.28'f32,0.45'f32) elif t>m.over:(0.5'f32,0.6'f32) elif t>pass:(0.7'f32,0.7'f32) else:(0.9'f32,0.9'f32)
proc severed(t:float32):set[RigSide]=(if t>=m.torn:{starboard} else:{})
const
  title="Underdog"
  solved=0'f32
  solid=true
func glints(v:FightView):bool=true
let seams=[("GT",true,brakeAt+0.4'f32,dive),
  ("GT under him",true,dive+0.05'f32,m.spring-0.02'f32),
  ("GT aloft",true,crest+0.2'f32,m.fold),
  ("GT again",true,m.clear+0.5'f32,m.leave+0.6'f32),
  ("Breakwater",false,0'f32,handover-0.02'f32), # He is mid-step in both takes where they meet, at a cut.
  ("Breakwater",false,handover+0.02'f32,m.past(m.cuts.high)-0.02'f32)]
when busy:
  let jam=m.newGridlock
  const kerbside=false # It brings its own.
  proc drawCars(a:var Sculpture,t:float32,road:Pavement)=a.drawTraffic(jam,m,t,road)
else:
  const traffic=stoodCars
include ../rematch/production
