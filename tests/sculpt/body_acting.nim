## Use the same stage clock for quiet holds, emotional cues and the walk.
import sculpt/staging
import ../../examples/office/morning
import ../../examples/outskirts/[principals,passage]
from ../../examples/outskirts/ensemble import builds

type
  Person = enum reader
  ObjectId = enum book
  Camera = enum master

proc rest(profile:ActorProfile,mood=Emotion.neutral):StagePlan[Person,ObjectId,Camera] =
  let mark=StageRole(style:styles[edrinVale],build:builds[edrinVale],
    mark:stageMark(vec3(0,0,0),0))
  directScene(Person,ObjectId,Camera):
    castAt reader,mark,profile
    holdsStill reader # Only the authored acting. `idle_life` covers waiting.
    resting book,vec3(2,1,0)
    cutTo master
    reader.feels feeling(mood,0.8),2'f32
    pauseFor 12

var peak:array[Temperament,float32]
let base=rest(actorProfile(61,Temperament.stern,mobility=0))
let mark=base.stageAt(reader,Tick(0)).body
for kind in Temperament:
  let quiet=rest(actorProfile(61,kind))
  let other=rest(actorProfile(73,kind))
  let locked=rest(actorProfile(61,kind,mobility=0))
  var holds,changes:int
  for f in 0..576:
    let t=Tick(f*1000)
    let w=quiet.stageAt(reader,t).body
    doAssert locked.stageAt(reader,t).body==mark
    for i,leg in w.gait.legs:doAssert leg.ankle==mark.gait.legs[i].ankle
    let delta=length(w.gait.pelvis-mark.gait.pelvis)
    if delta<0.00001:inc holds
    if other.stageAt(reader,t).body.gait.pelvis!=w.gait.pelvis:inc changes
    peak[kind]=max(peak[kind],delta)
  echo kind," peak shift ",peak[kind]*1000," mm, ",holds," still samples of 577"
  doAssert changes>10 and holds>145 and peak[kind] in 0.001'f32..0.021'f32
doAssert peak[Temperament.stern]<peak[Temperament.settled]
doAssert peak[Temperament.settled]<peak[Temperament.antsy]

let profile=actorProfile(61,Temperament.stern)
let quiet=rest(profile)
for mood in [Emotion.nervous,Emotion.angry,Emotion.sad,Emotion.relieved]:
  let directed=rest(profile,mood)
  let mid=directed.stageAt(reader,Tick(48000))
  doAssert mid.body.stance!=quiet.stageAt(reader,Tick(48000)).body.stance
  for t in [Tick(0),Tick(96000),Tick(400000)]:
    doAssert directed.stageAt(reader,t).body==quiet.stageAt(reader,t).body
  doAssert directed.stageAt(reader,Tick(48000))==mid
echo "PASS temporary emotion, identity, quiet holds, foot locks and rewind"

let firm=morning(valeProfile=profile)
for kind in [Temperament.settled,Temperament.antsy]:
  let take=morning(valeProfile=actorProfile(61,kind))
  doAssert int64(take.stageDuration)==int64(firm.stageDuration)
  var cues:seq[(string,int64)]
  for event in take.contacts:cues.add (event.id,int64(event.at))
  var count=0
  for event in firm.contacts:
    doAssert cues[count]==(event.id,int64(event.at))
    inc count
  doAssert count==cues.len
  var flex,lean:float32
  for f in 453..572:
    let t=Tick(f*2000)
    let a=firm.stageAt(Vale,t).body
    let b=take.stageAt(Vale,t).body
    for i,leg in a.gait.legs:doAssert leg.ankle==b.gait.legs[i].ankle
    flex=max(flex,abs(a.stance.arms[0].flexion-b.stance.arms[0].flexion))
    lean=max(lean,abs(a.stance.incline-b.stance.incline))
  echo kind," vs stern, peak free elbow and spine differences (rad) ",flex," ",lean
  doAssert flex>0.015 and lean>0.015
echo "PASS same cues and feet, different upper body"

# Compare an actual stop with a walk that continues immediately. At the
# first mark the paths have identical foot targets and different recovery.
proc stopAtMark(continuing:bool):StagePlan[Person,ObjectId,Camera] =
  let start=StageRole(style:styles[edrinVale],build:builds[edrinVale],
    mark:stageMark(vec3(0,0,0),0))
  directScene(Person,ObjectId,Camera):
    castAt reader,start,profile
    resting book,vec3(2,1,0)
    cutTo master
    reader.walkTo stageMark(vec3(0,0,1.8),0)
    labelBeat "arrival"
    if continuing:
      reader.walkTo stageMark(vec3(0,0,3.6),0)
    else:
      pauseFor 1.2

let stop=stopAtMark(false)
let onward=stopAtMark(true)
let at=int64(stop.beatAt("arrival"))
doAssert int64(onward.beatAt("arrival"))==at
doAssert stop.stageAt(reader,Tick(at-12000)).body==onward.stageAt(reader,Tick(at-12000)).body
let landed=stop.stageAt(reader,Tick(at-1)).body
let walking=onward.stageAt(reader,Tick(at-1)).body
doAssert walking.gait.pelvis[1]-landed.gait.pelvis[1]>0.008
for i,leg in landed.gait.legs:
  doAssert leg.ankle==walking.gait.legs[i].ankle
let released=stop.stageAt(reader,Tick(at+48000)).body
doAssert released.gait.pelvis[1]-landed.gait.pelvis[1]>0.007
echo "PASS arrival absorption and release only at a true stop"
