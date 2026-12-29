## Measure posed joints, including the effect of the costume rig and reach.
import sculpt/staging
import ../../examples/office/morning
import ../../examples/outskirts/[principals,passage]
from ../../examples/outskirts/ensemble import builds

type
  Walker=enum walker
  Prop=enum tea
  View=enum wide
  Take=StagePlan[Walker,Prop,View]

const
  capture=stepResponse(shift=0,turn=0,counter=0)
  restrained=stepResponse(shift=0.6,counter=0.45,lagMs=86)
const goal=stageMark(vec3(0,0,2.5),0)

func role(who:Player,reading:StepResponse):StageRole =
  StageRole(style:styles[who].withGait(manners[who]).withStepResponse(reading),
    build:builds[who],mark:stageMark(vec3(0,0,0),0))

func crossing(who:Player,reading=StepResponse()):Take =
  directScene(Walker,Prop,View):
    castAt walker,role(who,reading)
    resting tea,vec3(1,0,0)
    cutTo wide
    walker.walkTo goal
    pauseFor 0.2

for who in [edrinVale,corinDace]:
  let walk=crossing(who)
  let control=crossing(who,capture)
  let actor=walk.stageRoleAt(walker)
  doAssert int64(walk.stageDuration)==int64(control.stageDuration)
  var peak,slip:float32
  var loaded,aligned,hits,strides:int
  for n in countup(0'i64,int64(walk.stageDuration),100'i64):
    let w=walk.stageAt(walker,Tick(n)).body
    let c=control.stageAt(walker,Tick(n)).body
    for i,leg in w.gait.legs:
      let p=apply(w.placement,Point[Local](leg.ankle)).rawVec3
      let q=apply(c.placement,Point[Local](c.gait.legs[i].ankle)).rawVec3
      slip=max(slip,length(p-q))
    let dx=w.gait.pelvis[0]-c.gait.pelvis[0]
    let load=w.gait.legs[1].support-w.gait.legs[0].support
    peak=max(peak,abs(dx))
    if abs(load)>0.99 and abs(dx)>0.002:
      inc loaded
      if dx*load>0:inc aligned
  for e in walk.contacts:
    if e.id!="sole":continue
    inc hits
    let w=walk.stageAt(walker,e.at).body
    let foot=w.gait.legs[1].ankle[2]-w.gait.legs[0].ankle[2]
    let hip=w.gait.legs[1].hip[2]-w.gait.legs[0].hip[2]
    let shoulders=w.stance.armJoints(actor.build,actor.style.grade,true)[0]-
      w.stance.armJoints(actor.build,actor.style.grade,false)[0]
    if abs(foot)>0.2: # Exclude the final feet-together landing.
      inc strides
      doAssert hip*foot>0 and shoulders[2]*hip<0
      doAssert abs(hip) in 0.01'f32..0.035'f32
      doAssert abs(shoulders[2]) in 0.01'f32..0.045'f32
    echo who," contact ",hits," foot, hip, shoulder leads mm ",1000*foot," ",1000*hip," ",1000*shoulders[2]
  echo "Loaded toward support ",aligned,"/",loaded," peak shift mm ",1000*peak," ankle change mm ",1000*slip
  doAssert strides>=4 and hits==strides+1
  doAssert peak>0.004 and peak<0.015 and slip<0.00001
  doAssert loaded>100 and aligned*100>=95*loaded
  doAssert walk.stageAt(walker,walk.stageDuration).body.gait.pelvis==
    control.stageAt(walker,control.stageDuration).body.gait.pelvis

func pickup(literal:bool,note=StepResponse()):Take =
  directScene(Walker,Prop,View):
    castAt walker,role(edrinVale,capture)
    resting tea,vec3(0.43,0.826,0.81)
    cutTo wide
    if literal:
      walker.takesAlong tea,goal,response=(shift:0.6,counter:0.45,lagMs:86)
    else:
      walker.takesAlong tea,goal,response=note
    labelBeat "second"
    walker.walkTo stageMark(vec3(0,0,5),0)

let stated=pickup(true)
let typed=pickup(false,restrained)
let reference=pickup(false)
var changed=false
for n in countdown(int64(stated.stageDuration),0'i64,500'i64):
  let a=stated.stageAt(walker,Tick(n)).body
  let b=typed.stageAt(walker,Tick(n)).body
  let c=reference.stageAt(walker,Tick(n)).body
  doAssert a.gait.pelvis==b.gait.pelvis and a.stance.turn==b.stance.turn
  if n>=int64(stated.beatAt("second")):
    doAssert a.gait.pelvis==c.gait.pelvis and a.stance.turn==c.stance.turn
  elif abs(a.stance.turn-c.stance.turn)>0.01:changed=true
doAssert changed
echo "PASS one-walk direction, typed response and reverse playback"

template walkNote(value:untyped):untyped {.dirty.} =
  directScene(Walker,Prop,View):
    castAt walker,role(edrinVale,naturalTransfer)
    resting tea,vec3(1,0,0)
    cutTo wide
    walker.walkTo goal,response=value
static:
  doAssert compiles(walkNote((counter:0.55,lagMs:85)))
  doAssert compiles(walkNote((shift:0.7)))
  doAssert not compiles(walkNote((counter:0.55,lagMs:151)))
  doAssert not compiles(walkNote((turn:1.6,leadMs:50)))
  doAssert not compiles(walkNote((shift:0.5,leadMs: -1)))
  doAssert not compiles(walkNote((shift:0.5,delay:28)))

# After the lift, the loaded arm must still allow alternating trunk turns.
# Exclude the deliberate lean toward the mug and the closing stance.
let office=morning(aroundDesk=false) # Isolate the stride from anticipatory steering.
let performer=office.stageRoleAt(Vale)
var grip = -1'i64
var carrying=0
for e in office.contacts:
  if e.id=="grip.broth":grip=int64(e.at)
  if e.id!="sole" or grip<0 or int64(e.at)<grip+31680 or
      int64(e.at)>int64(office.beatAt("glint")):continue
  let w=office.stageAt(Vale,e.at).body
  let feet=w.gait.legs[1].ankle[2]-w.gait.legs[0].ankle[2]
  if abs(feet)<0.2:continue
  let hip=w.gait.legs[1].hip[2]-w.gait.legs[0].hip[2]
  let shoulders=w.stance.armJoints(performer.build,performer.style.grade,true)[0]-
    w.stance.armJoints(performer.build,performer.style.grade,false)[0]
  echo "Carrying at sample ",int64(e.at)," hip and shoulder leads mm ",hip*1000," ",shoulders[2]*1000
  doAssert office.propAt(broth,e.at).held
  doAssert hip*feet>0 and shoulders[2]*hip<0
  inc carrying
doAssert carrying>=3
