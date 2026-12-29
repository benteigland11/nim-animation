## Fitted HM08 hands against the ceramic loop and the office work surface.
import std/math
import sculpt/staging
import ../../examples/office/morning
import ../../examples/outskirts/[principals,passage]
from ../../examples/outskirts/ensemble import builds

let s=morning(walking=false)
let coffee=morning(walking=false,hold=takeHandle)
let lift=int64(s.beatAt("lift"))
let lock=lift+24000
doAssert s.contacts.len==coffee.contacts.len
for i,hit in s.contacts:
  doAssert int64(hit.at)==int64(coffee.contacts[i].at) and hit.id==coffee.contacts[i].id
let served=int64(s.beatAt("serve"))+41280
for n in [served,served+1,lift-1,lift,lock,lock+1]:
  let vessel=s.propAt(broth,Tick(n))
  let loop=apply(vessel.mugMount,localPoint(-0.068,0.052,0)).rawVec3
  doAssert length(loop-(corner+vec3(0,-0.003,0.068)))<0.00001

proc checkHands(opening:float32) =
  let s=morning(walking=false,opening=opening)
  let coffee=morning(walking=false,hold=takeHandle,opening=opening)
  let lift=int64(s.beatAt("lift"))
  let lock=lift+24000
  var desk,journals,barrel,loop=1000'f32
  for n in countup(lift,lift+61000,500'i64):
    let t=Tick(n)
    let u=s.stageAt(Vale,t)
    let solo=coffee.stageAt(Vale,t)
    doAssert solo.reach[0]==0 and solo.forces[0][1]==0
    doAssert abs(solo.forces[1][1]-u.forces[0][1]-u.forces[1][1])<0.001
    if n<=lock+2500:doAssert u.reach[0]==0
    if u.reach[0]<1:doAssert u.forces[0][1]==0
    if n>lock+35000:doAssert u.forces[1][1]<u.forces[0][1] and u.forces[0][1]<0
    let w=u.body
    let note=u.stageLook(castList[edrinVale].role,builds[edrinVale],t)
    let fit=builds[edrinVale].fittedHands(styles[edrinVale].grade,
      TorsoPose(collar:note.body.collar,stance:w.stance))
    let cup=s.propAt(broth,t)
    var threaded=false
    for i in 0..1:
      let (mount,hand)=u.stagePalm(fit,i)
      let model=w.placement*mount
      for v in hand.flesh.vertices:
        let p=apply(model,v).rawVec3
        let b=(p-stack)*1000
        journals=min(journals,max(abs(b[0])-80,max(abs(b[1]-3)-112,abs(b[2]+3)-95)))
        if p[0]<0.21 and p[2]<0.9:desk=min(desk,p[1]*1000-771)
        # Project into the moving ceramic frame, including the wrist turn.
        let delta=apply(yaw(radians(-cup.heading)),Direction[Local](p-cup.center)).rawVec3
        let d=vec3(delta[2],delta[1],-delta[0])*1000
        let radial=hypot(d[2]-40,d[1]+3)
        barrel=min(barrel,hypot(d[0],d[2])-44)
        if d[2]>40:
          loop=min(loop,hypot(radial-28,d[0])-5.2)
          if i==1 and radial<22 and abs(d[0])<2:threaded=true
    if n>=lock:doAssert threaded
  echo opening," rad, minimum sampled clearance (mm) desk ",desk,", journals ",journals,", barrel ",barrel,", loop ",loop
  doAssert desk>10 and journals>10 and barrel>0 and loop in 0'f32..1'f32

type
  Who=enum actor
  What=enum cup
  View=enum table
let role=StageRole(style:styles[edrinVale],build:builds[edrinVale],mark:stageMark(vec3(0,0,0),0))
let point=vec3(0,0.84,0.40)
proc retake(grip:GraspMode):StagePlan[Who,What,View] =
  directScene(Who,What,View):
    castAt actor,role
    resting cup,point,feel=propFeel(0.46)
    cutTo table
    pauseFor 0.25
    actor.picksUp cup,grip
    actor.setsDown cup,point
    pauseFor 0.5
for grip in [rightHandle,leftHandle,cradleRight,cradleLeft]:
  let take=retake(grip)
  let lead=int(grip in {leftHandle,cradleLeft})
  let last=int64(take.contacts[1].at)
  for n in countup(0'i64,int64(take.stageDuration),500'i64):
    let pose=take.stageAt(actor,Tick(n))
    if n in 36000'i64..last:doAssert pose.reach[lead]==1
    if n>=last:doAssert pose.reach[1-lead]==0
    let axis=apply(take.propAt(cup,Tick(n)).mugMount,Direction[Local](vec3(-1,0,0))).rawVec3
    doAssert abs(axis[0]-(lead.float32*2-1))<0.0001
echo "PASS left and right, solo and supported, pickup through set-down"

block wrongSide:
  var rejected=false
  try:
    discard directScene(Who,What,View):
      castAt actor,role
      actor.carries cup,leftHandle
      cutTo table
      actor.setsDown cup,point
      actor.picksUp cup,rightHandle
  except ValueError as error:
    rejected=error.msg=="The mug handle faces away from the chosen hand"
  doAssert rejected

block approach:
  # Match the original grip cue even though Vale is already facing partly
  # toward the window. Feet, chest, wrist and prop have distinct frames.
  let square=morning(walking=false,hold=leftHandle,opening=0)
  doAssert square.beatAt("lift").int64==lift
  for angle in [0'f32,0.34,0.68]:
    checkHands(angle)
    let take=morning(walking=false,hold=takeHandle,opening=angle)
    doAssert take.beatAt("lift").int64==lift
    let pos=take.stageAt(Vale,Tick(lock))
    let front=apply(pos.body.placement,Direction[Local](vec3(0,0,1))).rawVec3
    doAssert abs(arctan2(-front[2],-front[0])-angle)<0.0001
    let prop=take.propAt(broth,Tick(lock))
    doAssert prop.grip==leftHandle and prop.center==corner
    let axis=apply(prop.mugMount,Direction[Local](vec3(-1,0,0))).rawVec3
    doAssert length(axis-vec3(0,0,1))<0.00001
    let local=apply(inverse(prop.mugMount).value,Point[Local](pos.wrists[1])).rawVec3
    for n in countup(lock,lock+37000,250'i64):
      let cupPose=take.propAt(broth,Tick(n))
      let u=take.stageAt(Vale,Tick(n))
      doAssert u.reach[0]==0 and u.reach[1]==1
      let hand=apply(cupPose.mugMount,Point[Local](local)).rawVec3
      doAssert length(hand-u.wrists[1])<0.00001
    echo "PASS fixed cup, wrist in loop through draw at ",angle," radians"

block preference:
  # No serving actor. Select by shoulder side, then dominant hand for a tie.
  proc choose(x:float32,southpaw:bool,request:GraspMode):GraspMode =
    var who=role
    who.leftDominant=southpaw
    let scene=directScene(Who,What,View):
      castAt actor,who
      resting cup,vec3(x,0.84,0.34)
      cutTo table
      actor.picksUp cup,request
    for n in countup(0'i64,int64(scene.stageDuration),500'i64):
      discard scene.stageAt(actor,Tick(n))
    scene.propAt(cup,Tick(24000)).grip
  doAssert choose(-0.18,true,takeHandle)==rightHandle
  doAssert choose(0.18,false,takeCradle)==cradleLeft
  doAssert choose(0,true,takeHandle)==leftHandle
  doAssert choose(0,false,takeCradle)==cradleRight
  doAssert choose(0,false,leftHandle)==leftHandle
  echo "PASS automatic side, handedness and direct override"
