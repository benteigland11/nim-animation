from std/strutils import contains
import sculpt/[blocking,screenplay]
from ../../examples/cafe/pickup import aisle,chair,cup,direction
import ../../examples/outskirts/[passage,principals]
from ../../examples/outskirts/ensemble import builds

template rejects(fragment:string,body:untyped) =
  block:
    var caught=false
    try:body
    except ValueError as e:
      doAssert fragment in e.msg,e.msg
      caught=true
    doAssert caught

const
  line=RecordedLine(text:"Warm, warm!",start:123,samples:230000,
    windows: @[(0,110,12000,20000),(120,130,179397,201120)])
  cue=Tick(line.cueSample(onWord("warm",2)))
static:
  doAssert int64(cue)==179520
  doAssert line.cueSample(afterWord("warm",2,0.1))==206043
rejects("occurrence"):discard line.cueSample(onWord("warm"))
rejects("No 'cold'"):discard line.cueSample(onWord("cold"))

func stage(who:Player,mark=cup,delay=0.0):Pickup =
  line.direction(who,mark,onWord("warm",2,delay))

func handsAt(who:Player,w:WalkBeat):HandAnchors =
  builds[who].fittedHands(styles[who].grade,
    TorsoPose(collar:translation[Local,Local](w.lift),stance:w.stance))

proc check(who:Player,p:Pickup) =
  var last=p.pickupBeat(Tick(0))
  var drift,high,lift:float32
  var gap=high(float32)
  var strikes=0
  for sample in 0..(int64(p.contact)+220000) div 200:
    let t=Tick(sample*200)
    let w=p.pickupBeat(t)
    gap=min(gap,w.floorGap(chair))
    doAssert abs(w.gait.legs[0].support+w.gait.legs[1].support-1)<1e-6
    for i,leg in w.gait.legs:
      let previous=last.gait.legs[i]
      if not leg.planted:doAssert leg.support==0
      if leg.planted and not previous.planted:
        inc strikes
        doAssert abs(int64(t)-int64(p.approach.landing(strikes)))<=200
        let sole=apply(w.placement*leg.footMount(i==1),localPoint(0,-ankleHeight,0))
        doAssert length(sole.rawVec3-p.approach.footfall(strikes).rawVec3)<1e-6
      for edge in [-heelReach,toeReach]:
        let point=localPoint(0,-ankleHeight,edge)
        let now=apply(w.placement*leg.footMount(i==1),point)
        high=max(high,now.y)
        doAssert now.y >= -1e-6
        if leg.planted and previous.planted:
          let before=apply(last.placement*previous.footMount(i==1),point)
          drift=max(drift,length((now-before).rawVec3))
    let hands=handsAt(who,w)
    let pos=p.propCenter(t,hands)
    if int64(t)<int64(p.contact) or int64(t)>=int64(p.contact)+162000:
      doAssert pos==p.target
    else:
      doAssert length(pos-w.gripCenter(hands))<1e-6
      lift=max(lift,pos[1]-p.target[1])
    last=w
  let grip=p.pickupBeat(p.contact)
  let error=length(grip.gripCenter(handsAt(who,grip))-p.target)
  doAssert error<0.00002 and lift>0.21
  doAssert gap>0 and high>0.055 and drift<0.000002
  doAssert strikes==p.approach.stepCount
  doAssert p.pickupLoad(p.contact)[1][1] == -3
  doAssert p.pickupLoad(Tick(int64(p.contact)+180000))[1][1]==0
  echo who," gap ",gap," m, planted drift ",drift*1000," mm, grip error ",error*1000," mm"

for actor in Player:check(actor,stage(actor))
let original=stage(corinDace)
let shifted=stage(corinDace,cup+vec3(0.058,0.036,0.04))
check(corinDace,shifted)
doAssert length(original.approach.stop-shifted.approach.stop)>0.04
let delayed=stage(corinDace,cup,0.25)
check(corinDace,delayed)
# Sample a cut, a later hold and a preroll out of order.
for frame in [95,146,0,82,95]:
  let t=Tick(frame*2000)
  let w=original.pickupBeat(t)
  if frame>=82:
    let v=delayed.pickupBeat(Tick(int64(t)+12000))
    doAssert w.lift==v.lift and w.stance==v.stance
  doAssert w==original.pickupBeat(t)
rejects("179520"):discard stage(corinDace,vec3(0.25,2.2,0.56))
rejects("time"):discard stage(corinDace,cup,-2.6)
rejects("chair"):
  discard styles[corinDace].planPickup(builds[corinDace],[aisle[0]],cup,0,cue,[chair])


# Reverse the hand and walk along +X. Check the foot and wrist at the join.
let right=styles[edrinVale].planPickup(builds[edrinVale],[vec3(-2,0,0)],
  vec3(0.55,1.02,0.18),1.5707963,cue,left=false)
let pose=right.pickupBeat(cue)
doAssert length(pose.gripCenter(handsAt(edrinVale,pose),false)-right.target)<0.00002
doAssert right.pickupLoad(cue)[0][1] == -3
let before=right.pickupBeat(Tick(int64(cue)-50001))
let after=right.pickupBeat(Tick(int64(cue)-50000))
for i in 0..1:
  let toe=localPoint(0,-ankleHeight,toeReach)
  let a=apply(before.placement*before.gait.legs[i].footMount(i==1),toe)
  let b=apply(after.placement*after.gait.legs[i].footMount(i==1),toe)
  doAssert length((a-b).rawVec3)<1e-6
