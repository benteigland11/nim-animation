import std/json
import sculpt/[staging,screenplay,speech]
import ../../examples/office/morning
import ../../examples/outskirts/[principals,passage]
from ../../examples/outskirts/ensemble import builds
import ../../examples/outskirts/womenswear as fittings

let s=morning(walking=false)
let delay=morning(walking=false,stillness=3.5)
let reverse=morning(walking=false,reverse=0.25)
let shifted=corner+vec3(-0.025,0,0.012)
let alternate=morning(walking=false,cup=shifted)
let lift=int64(s.beatAt("lift"))
let back=int64(s.beatAt("return"))
let lock=lift+24000
let endTick=int64(s.stageDuration)
doAssert int64(delay.stageDuration)==endTick+24000
doAssert int64(delay.beatAt("return"))==back+24000
doAssert int64(delay.beatAt("glint"))==int64(s.beatAt("glint"))
doAssert s.propAt(broth,Tick(0)).owner==Corin
doAssert not s.propAt(broth,Tick(lock-1)).held
doAssert s.propAt(broth,Tick(lock-1)).center==corner
let grip=s.propAt(broth,Tick(lock))
doAssert grip.held and grip.owner==Vale and grip.center==corner and grip.grip==cradleLeft
doAssert s.propAt(broth,Tick(endTick)).center==corner
doAssert not s.propAt(broth,Tick(endTick)).held
doAssert alternate.propAt(broth,Tick(int64(alternate.beatAt("lift"))+24000)).center==shifted
doAssert alternate.propAt(broth,alternate.stageDuration).center==shifted
doAssert s.propAt(volume,s.stageDuration).center==shelfTop
doAssert s.propAt(journals,s.stageDuration).center==stack
doAssert s.propAt(pod,s.stageDuration).center==gate
doAssert not s.stageAt(Corin,Tick(lock)).visible
let mic=listener(worldPoint(0,1,-1),worldPoint(0,1,0))
let sheet=s.stageSound(mic).cueSheet
doAssert sheet==reverse.stageSound(mic).cueSheet
var placed,picked,cutDelta:int
for h in s.contacts:
  if h.id=="set.broth":inc placed
  if h.id=="grip.broth":
    inc picked
    doAssert int64(h.at)==lock
doAssert placed==2 and picked==1
proc shot(v:Angle):Composition =
  result=proc(t:Tick):Exposure=composeShot(t,worldPoint(0,1,-1),worldPoint(0,1,0))
let movie=s.stageEdit(shot)
var maxError=0'f32
for i in countdown(int(endTick div 500),0):
  let t=Tick(i*500)
  if s.viewAt(t)!=reverse.viewAt(t):inc cutDelta
  if s.viewAt(t)!=doorway:doAssert movie.cameraAt(t).name == $s.viewAt(t)
  for p in Item:doAssert s.propAt(p,t)==reverse.propAt(p,t)
  for a in Role:
    let u=s.stageAt(a,t)
    doAssert u==reverse.stageAt(a,t)
    let who=castId[a]
    let w=u.body
    let note=u.stageLook(castList[who].role,builds[who],t)
    let fit=builds[who].fittedHands(styles[who].grade,TorsoPose(collar:note.body.collar,stance:w.stance))
    for hand in 0..1:
      if u.reach[hand]==1:
        let wrist=apply(w.placement,Point[Local](fit.wrist[hand])).rawVec3
        maxError=max(maxError,length(wrist-u.wrists[hand]))
  if s.viewAt(t)==street:
    let cup=s.propAt(broth,t)
    doAssert cup.held and cup.owner==Vale
    doAssert s.stageAt(Vale,t).reach==[1'f32,1'f32]
  if int64(t)>=back:
    doAssert s.propAt(broth,t)==delay.propAt(broth,Tick(int64(t)+24000))
doAssert cutDelta==24
echo "Peak wrist error ",maxError*1000," mm, ",s.contacts.len," contacts"
doAssert maxError<0.00002
for i in countup(0,int(int64(alternate.stageDuration)),1000):
  for a in Role:discard alternate.stageAt(a,Tick(i))
doAssert s.stageSound(mic).cueSheet==sheet

type
  Solo=enum performer
  ObjectId=enum tea
  CameraId=enum close
let role=StageRole(style:styles[edrinVale],build:builds[edrinVale],mark:stageMark(vec3(0,0,0),0))
let aligned=RecordedLine(text:"Again, again.",start:127,samples:106000,
  windows: @[(0,4,9000,20000),(7,11,91234,100000)])
let cue=Tick(aligned.cueSample(onWord("again",2)))
let one=directScene(Solo,ObjectId,CameraId):
  castAt performer,role
  resting tea,vec3(0,0.84,0.4)
  cutTo close
  performer.picksUp tea,contact=cue
doAssert int64(one.contacts[0].at)==91361
doAssert one.propAt(tea,cue).held
template reject(body:untyped) =
  block:
    var raised=false
    try:body
    except ValueError:raised=true
    doAssert raised
reject:discard morning(walking=false,stillness= -1)
reject:discard morning(walking=false,reverse=4)
reject:
  var b:StageBuilder[Solo,ObjectId,CameraId]
  b.castAt(performer,role)
  b.resting(tea,vec3(0,1,0.41))
  b.picksUp(performer,tea,contact=Tick(20))
static:
  doAssert not compiles(block:
    discard directScene(Solo,ObjectId,CameraId):
      castAt performer,role
      resting tea,vec3(0,1,0.41)
      cutTo close
      performer.setsDown tea,vec3(0,1,0.41))
  doAssert not compiles(block:
    discard directScene(Solo,ObjectId,CameraId):
      castAt performer,role
      performer.carries tea
      cutTo close
      performer.picksUp tea)
echo "PASS office retake, camera independence, grip, sound, cue lock and invalid directions"

block speaking:
  # The actor engine, word lock and physical grip share an absolute timeline.
  let phonemes=expressiveSpeech([(0,"_"),(6200,"m"),(9500,"a"),(22500,"_")],30000)
  let voice=Prosody(accents: @[VocalAccent(tick:11000,gesture:Inflection.offer,weight:0.86)])
  let lines=[actorLine(performer,81000,voice,phonemes)]
  let note=directAccent(1,1,Inflection.deny)
  let version=directScene(Solo,ObjectId,CameraId):
    castAt performer,role,actorProfile(12,Temperament.stern)
    resting tea,vec3(0,0.84,0.4)
    reading lines
    performer.directs note
    cutTo close
    performer.feels feeling(Emotion.nervous,0.3), 3
    performer.picksUp tea,contact=cue
  let posed=version.stageAt(performer,cue)
  doAssert posed.reach==[1'f32,1'f32]
  doAssert posed.performance.speech.voice>0
  doAssert posed.performance.speech.face[partLips]>0
  let notePose=posed.stageLook(castList[edrinVale].role,builds[edrinVale],cue)
  let hands=builds[edrinVale].fittedHands(styles[edrinVale].grade,
    TorsoPose(collar:notePose.body.collar,stance:posed.body.stance))
  for i in 0..1:
    let world=apply(posed.body.placement,Point[Local](hands.wrist[i])).rawVec3
    doAssert length(world-posed.wrists[i])<0.00002
  echo "PASS speaking grip with directed accent and overlapping emotional state"

block physicalPhrasing:
  # Reconstruct the fitted skeleton, including breath, instead of checking
  # only the intended targets. A one-sided carry used to pop at the stop.
  proc wristsAt(t:Tick):array[2,Vec3] =
    let u=s.stageAt(Vale,t)
    let w=u.body
    let note=u.stageLook(castList[edrinVale].role,builds[edrinVale],t)
    let fit=builds[edrinVale].fittedHands(styles[edrinVale].grade,
      TorsoPose(collar:note.body.collar,stance:w.stance))
    for i in 0..1:result[i]=apply(w.placement,Point[Local](fit.wrist[i])).rawVec3
  let start=s.stageAt(Vale,Tick(lift))
  let mid=s.stageAt(Vale,Tick(lift+12000))
  let contact=s.stageAt(Vale,Tick(lock))
  doAssert mid.reach[1]>0.45 and mid.reach[0]==0
  doAssert mid.closure[0]==start.closure[0] and mid.closure[1]<start.closure[1]
  doAssert mid.body.gait.legs[1].support>0.60
  doAssert contact.reach[1]==1 and contact.reach[0]<0.10
  doAssert contact.closure[1]>0.8
  doAssert s.propAt(broth,Tick(lock+1200)).center==corner
  doAssert s.propAt(broth,Tick(lock+9600)).center[1]>corner[1]
  let drop=start.body.gait.pelvis[1]-contact.body.gait.pelvis[1]
  echo "Hip drop at mug contact ",drop*1000," mm"
  doAssert drop in 0.0'f32..0.01'f32
  let pre=wristsAt(Tick(lift-100))
  var prev=wristsAt(Tick(lift))
  var velocity:array[2,Vec3]
  var peak,accel,drift:float32
  for i in 0..1:doAssert length(prev[i]-pre[i])<0.0001
  for k in 1..610:
    let t=Tick(lift+k*100)
    let w=s.stageAt(Vale,t).body
    let now=wristsAt(t)
    for i in 0..1:
      doAssert w.gait.legs[i].planted
      drift=max(drift,length(w.gait.legs[i].ankle-start.body.gait.legs[i].ankle))
      let v=(now[i]-prev[i])*480
      peak=max(peak,length(v))
      if k>1:accel=max(accel,length(v-velocity[i])*480)
      velocity[i]=v
    prev=now
  echo "Vale at 480 Hz, peak wrist speed ",peak," m/s, acceleration ",accel,
    " m/s^2, ankle drift ",drift*1000," mm"
  doAssert drift<0.00001 and peak<1.6 and accel<35

  # Keep the working hand near the table between two consecutive actions.
  let linked=morning(walking=false,hold=bothHands)
  let served=int64(linked.beatAt("serve"))+41280
  let down=linked.stageAt(Corin,Tick(served))
  let across=linked.stageAt(Corin,Tick(served+24000))
  doAssert across.reach==[1'f32,0'f32] and across.closure[0]<0.3
  doAssert across.wrists[0][1]>down.wrists[0][1]+0.04
  doAssert across.body.gait.pelvis[1]-down.body.gait.pelvis[1]<0.055
  doAssert s.propAt(broth,Tick(served+24000)).center==corner
  doAssert s.propAt(journals,Tick(served+24000)).center==s.propAt(journals,Tick(0)).center

block handedness:
  var southpaw=role
  southpaw.leftDominant=true
  proc retake(lead:GraspMode):StagePlan[Solo,ObjectId,CameraId] =
    directScene(Solo,ObjectId,CameraId):
      castAt performer,southpaw
      resting tea,vec3(0,0.84,0.4)
      cutTo close
      performer.picksUp tea,contact=cue,lead=lead
  let left=retake(bothHands)
  let right=retake(rightHand)
  let t=Tick(int64(cue)-12000)
  let l=left.stageAt(performer,t)
  let r=right.stageAt(performer,t)
  doAssert l.reach[1]>l.reach[0] and r.reach[1]<r.reach[0]
  doAssert l.body.gait.legs[1].support>0.5 and r.body.gait.legs[1].support<0.5
  doAssert left.stageSound(mic).cueSheet==right.stageSound(mic).cueSheet
  for sample in [t,cue,Tick(int64(cue)+16000)]:
    doAssert left.propAt(tea,sample)==right.propAt(tea,sample)
  echo "PASS linked tabletop actions, inherited hand preference and director override"

block journalClearance:
  # Sample the actual level-one hand from just before release of the cup
  # until after withdrawal. Include the projecting spines in the envelope.
  var first,last:int64
  for h in s.contacts:
    if h.id=="grip.journals":first=int64(h.at)
    if h.id=="set.journals":last=int64(h.at)
  doAssert last>first and first>0
  var closest=high(float32)
  var samples=0
  for n in countup(first-52000,last+26000,500'i64):
    let t=Tick(n)
    let u=s.stageAt(Corin,t)
    let w=u.body
    let note=u.stageLook(castList[corinDace].role,builds[corinDace],t)
    let fit=builds[corinDace].fittedHands(styles[corinDace].grade,
      TorsoPose(collar:note.body.collar,stance:w.stance))
    let (mount,hand)=u.stagePalm(fit,0)
    let center=s.propAt(journals,t).center
    let model=w.placement*mount
    var gap=high(float32)
    for v in hand.flesh.vertices:
      let p=apply(model,v).rawVec3-center
      gap=min(gap,max(abs(p[0])-0.08,max(abs(p[1]-0.003)-0.112,abs(p[2]+0.003)-0.095)))
    closest=min(closest,gap)
    if n in first..last:
      doAssert gap<0.0001
      inc samples
  doAssert closest>=0 and samples>35
  echo "Corin hand to journal envelope, closest ",closest*1000," mm, ",samples," slide samples"

block measuredCast:
  # Reuse fitted blocks without requiring office-specific identities.
  for fittingId in fittings.Woman:
    let form=fittings.model(fittingId,1024).form
    let actor=StageRole(style:form.style,build:form.build,mark:role.mark)
    let scene=directScene(Solo,ObjectId,CameraId):
      castAt performer,actor
      resting tea,vec3(0,0.84,0.4)
      cutTo close
      performer.picksUp tea,leftHand
      performer.setsDown tea,vec3(0,0.84,0.4)
      pauseFor 0.12
      performer.picksUp tea,leftHand
    let middle=int64(scene.contacts[1].at)+24000
    doAssert scene.stageAt(performer,Tick(middle)).reach==[0'f32,0'f32]
    for n in countup(0'i64,int64(scene.stageDuration),500'i64):
      let u=scene.stageAt(performer,Tick(n))
      doAssert u.reach[0]==0
      if scene.propAt(tea,Tick(n)).held:doAssert u.reach[1]==1
    echo "PASS one-handed pickup and deliberate pause on ",fittingId
