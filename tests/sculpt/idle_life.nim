## People who are only waiting: weight on one leg, uneven blinks, moving eyes.
import std/math
import sculpt/[staging,compose]
import ../../examples/outskirts/[principals,passage]
from ../../examples/outskirts/ensemble import builds

type
  Person = enum waiting
  Thing = enum book
  View = enum master

proc wait(seed:uint32,frozen=false,secs=60'f32):StagePlan[Person,Thing,View] =
  let mark=StageRole(style:styles[edrinVale],build:builds[edrinVale],mark:stageMark(vec3(0,0,0),0))
  if frozen:
    directScene(Person,Thing,View):
      castAt waiting,mark,actorProfile(seed)
      holdsStill waiting
      resting book,vec3(2,1,0)
      cutTo master
      pauseFor secs
  else:
    directScene(Person,Thing,View):
      castAt waiting,mark,actorProfile(seed)
      resting book,vec3(2,1,0)
      cutTo master
      pauseFor secs

let role=castList[edrinVale].role
proc look(p:StagePlan[Person,Thing,View],t:Tick):ActingPose =
  p.stageAt(waiting,t).stageLook(role,builds[edrinVale],t)

var oneLegged=0
for seed in 1'u32..12:
  let live=wait(seed)
  let still=wait(seed,frozen=true)
  let start=live.stageAt(waiting,Tick(0)).body
  var last=start.gait.pelvis
  var tilt=0'f32
  for i in 0..600:
    let t=Tick(i*4800)
    let body=live.stageAt(waiting,t).body
    # The soles are planted. Only what is above them moves, and smoothly.
    for k,leg in body.gait.legs:doAssert length(leg.ankle-start.gait.legs[k].ankle)<0.0005
    doAssert length(body.gait.pelvis-last)<0.03,"jump at " & $i
    last=body.gait.pelvis
    tilt=max(tilt,abs(body.stance.pelvicBank-still.stageAt(waiting,t).body.stance.pelvicBank))
  if tilt>0.04:inc oneLegged
  doAssert live.stageAt(waiting,Tick(96000)).body==wait(seed).stageAt(waiting,Tick(96000)).body
doAssert oneLegged>=8
echo "PASS ",oneLegged," of 12 rest on one leg within a minute, feet planted"

proc eyes(p:StagePlan[Person,Thing,View]):tuple[blinks:int,gaps:seq[float32],spread:float32] =
  var shut=false
  var began= -1'f32
  let home=p.look(Tick(0)).mark.rawVec3
  for f in 0..<60*48: # Finer than a blink.
    let pose=p.look(Tick(f*1000))
    let lid=pose.body.face[closeL]
    let off=pose.mark.rawVec3-home
    result.spread=max(result.spread,radToDeg(arctan(length(off)/max(0.3'f32,home[2]))))
    if lid>0.6 and not shut:
      shut=true
      inc result.blinks
      let sec=f.float32/48
      if began>=0:result.gaps.add sec-began
      began=sec
    elif lid<0.3:shut=false

let live=wait(5).eyes
let still=wait(5,frozen=true).eyes
echo "blinks a minute ",live.blinks,", eyes travel ",live.spread," degrees, held still ",still.spread
doAssert live.blinks in 8..45
var low=1e9'f32
var high=0'f32
for gap in live.gaps:
  low=min(low,gap)
  high=max(high,gap)
doAssert high>low*1.8,"blinks on a clock"
doAssert live.spread>1.5 and live.spread>still.spread+1
echo "PASS uneven blinks and moving eyes"

doAssert not compiles(directScene(Person,Thing,View) do:
  holdsStill waiting)

let sc=composeScene("statue"):
  look lookGoldenHourSalon(),faceLight=0.0
  actors:
    actor "maya",at=(0.0,0.0,0.0),still=true
    actor "theo",at=(1.0,0.0,0.0)
  cameras:
    cut "wide",at=secs(0.0),eye=(0.0,1.5,3.0),aim=(0.0,1.2,0.0)
doAssert sc.stage.faceLight==0
doAssert sc.castActors[0].still and not sc.castActors[1].still
doAssertRaises(ValueError):sc.setFaceLight(2)
echo "PASS holdsStill, still = true and faceLight = 0"
