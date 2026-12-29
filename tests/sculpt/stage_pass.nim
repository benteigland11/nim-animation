## Verify a grip made mid-stride in the same actor and object frames used by film.
import std/math
import sculpt/[staging,grasp]
import ../../examples/office/morning
import ../../examples/outskirts/[principals,passage]
from ../../examples/outskirts/ensemble import builds

block:
  # Opening up the edit must leave the approach, contact and carry alone.
  let scene=morning()
  let short=morning(lookOutside=0.68)
  let start=int64(scene.beatAt("lift"))-int64(approachLead*48000)
  let stop=int64(scene.beatAt("glint"))
  let reverseAt=stop+int64(windowHold*48000)
  doAssert scene.viewAt(Tick(start-1))==library and scene.viewAt(Tick(start))==pickup
  doAssert scene.viewAt(Tick(reverseAt-1))==window and scene.viewAt(Tick(reverseAt))==street
  doAssert int64(scene.beatAt("silence"))-int64(short.beatAt("silence"))==72000
  for n in countup(start,stop,2000'i64):
    let t=Tick(n)
    doAssert scene.stageAt(Vale,t)==short.stageAt(Vale,t)
    doAssert scene.propAt(broth,t)==short.propAt(broth,t)

for temperament in Temperament:
  echo "Testing ",temperament
  let profile=actorProfile(61,temperament)
  let scene=morning(valeProfile=profile)
  var lock,previous:int64
  var grips,footfalls:int
  for event in scene.contacts:
    doAssert int64(event.at)>=previous
    previous=int64(event.at)
    if event.id=="grip.broth":
      lock=previous
      inc grips
    if event.id=="sole" and previous in int64(scene.beatAt("lift"))..int64(scene.beatAt("glint")):
      inc footfalls
  doAssert grips==1 and footfalls>3
  let uncut=morning(coverage=false,valeProfile=profile)
  doAssert uncut.contacts.len==scene.contacts.len
  doAssert scene.viewAt(Tick(lock-17761))==pickup
  doAssert scene.viewAt(Tick(lock-17760))==fingers
  doAssert scene.viewAt(Tick(lock+24960))==carryWide
  var minSpeed=high(float32)
  var last:Vec3
  var lastSoles:array[2,Vec3]
  var planted:array[2,bool]
  var slide=0'f32
  var gap,desk,books,handle=high(float32)
  var bankRate,prevBank:float32
  var localWrist:Vec3
  for n in countup(lock-24000,lock+42000,500'i64):
    let t=Tick(n)
    let u=scene.stageAt(Vale,t)
    doAssert u==uncut.stageAt(Vale,t) and scene.propAt(broth,t)==uncut.propAt(broth,t)
    let w=u.body
    if n>lock-24000:bankRate=max(bankRate,abs(w.stance.bank-prevBank)*96)
    prevBank=w.stance.bank
    let hip=apply(w.placement,Point[Local](w.gait.pelvis)).rawVec3
    if n>lock-24000:minSpeed=min(minSpeed,(last[2]-hip[2])*96)
    last=hip
    for i,leg in w.gait.legs:
      let ankle=apply(w.placement,Point[Local](leg.ankle)).rawVec3
      if leg.planted and planted[i]:slide=max(slide,length(ankle-lastSoles[i]))
      planted[i]=leg.planted
      lastSoles[i]=ankle
    let cup=scene.propAt(broth,t)
    if n<=lock:doAssert length(cup.center-corner)<0.00001
    if n<lock:doAssert not cup.held and u.forces[1][1]==0
    else:doAssert cup.held and cup.grip==wrapLeft
    let note=u.stageLook(castList[edrinVale].role,builds[edrinVale],t)
    if n==lock:
      let arm=w.stance.reachSpan(builds[edrinVale],true,styles[edrinVale].grade)
      let wrist=apply(inverse(w.placement*note.body.collar).value,Point[Local](u.wrists[1]))
      let use=length(wrist.rawVec3-arm.socket)/arm.span
      echo "At grip, lateral hip shift mm ",w.gait.pelvis[0]*1000,
        ", bank and incline degrees ",radToDeg(w.stance.bank)," ",radToDeg(w.stance.incline),
        ", extension ",use
      doAssert use in 0.88'f32..0.965'f32
      doAssert abs(w.stance.bank)<0.22 and abs(w.stance.incline)<0.22
    let fit=builds[edrinVale].fittedHands(styles[edrinVale].grade,
      TorsoPose(collar:note.body.collar,stance:w.stance))
    let worldWrist=apply(w.placement,Point[Local](fit.wrist[1])).rawVec3
    if n==lock:localWrist=apply(inverse(cup.mugMount).value,Point[Local](worldWrist)).rawVec3
    if n>=lock:doAssert length(apply(cup.mugMount,Point[Local](localWrist)).rawVec3-worldWrist)<0.00002
    let (mount,hand)=u.stagePalm(fit,1)
    let model=w.placement*mount
    let mugFrame=inverse(cup.mugMount).value*model
    var pads:array[5,int]
    for v in hand.flesh.vertices:
      let q=apply(mugFrame,v).rawVec3*1000
      # The nearest point on the half loop can be one of its two ends.
      let tube=if q[0] <= -40:hypot(q[0]+40,q[1]-52)-28
               else:hypot(q[0]+40,abs(q[1]-52)-28)
      handle=min(handle,hypot(tube,q[2])-5.2)
      let pt=apply(model,v).rawVec3
      if pt[0]<0.21 and pt[2]<0.90:desk=min(desk,pt[1]-0.771)
      let b=pt-stack
      books=min(books,max(abs(b[0])-0.08,max(abs(b[1]-0.003)-0.112,abs(b[2]+0.003)-0.095)))
      let d=(pt-cup.center)*1000
      let y=d[1]
      if y notin -55'f32..41'f32:continue
      let radius=if y < -41:36+0.5*(y+55)
                 elif y < -3:43+(y+41)/38
                 else:44-(y+3)*2/43
      let clearance=hypot(d[0],d[2])-radius
      gap=min(gap,clearance)
      if n==lock and clearance<0.45:
        for i,name in ["thumbDist","indexDist","middleDist","ringDist","pinkyDist"]:
          let tip=hand.skeleton.tipPose(name).translationPart
          if length(v.rawVec3-tip)<0.020:inc pads[i]
    if n==lock:
      echo "Skin samples near each pad ",pads
      for hits in pads:doAssert hits>0
  echo "Min forward speed ",minSpeed," m/s, ankle drift ",slide*1000,
    " mm, skin gaps (mm) ",gap," mug, ",desk*1000," desk, ",books*1000," journals, ",handle," handle"
  doAssert minSpeed>0.25 and slide<0.00001
  echo "Peak lateral bend rate deg/s ",radToDeg(bankRate)
  doAssert bankRate<1.25
  doAssert gap>0 and desk>0 and books>0 and handle>0
  doAssert scene.propAt(broth,scene.stageDuration).center==corner
  for n in countup(0'i64,int64(scene.stageDuration),500'i64):
    for a in Role:discard scene.stageAt(a,Tick(n))
  echo "PASS uninterrupted crossing, fitted grip and return"

# An unplaced mug, either side of a different route, with a directed retake.
type
  Walker = enum passer
  Drink = enum tea
  View = enum wide
let start=StageRole(style:styles[edrinVale],build:builds[edrinVale],
  mark:stageMark(vec3(0,0,0),0))
let finish=stageMark(vec3(0,0,2.50),0)
proc crossing(side:float32,cue=Tick(-1),height=0.826'f32,role=start):StagePlan[Walker,Drink,View] =
  directScene(Walker,Drink,View):
    castAt passer,role
    resting tea,vec3(side,height,0.81)
    cutTo wide
    passer.takesAlong tea,finish,contact=cue
for side in [-0.43'f32,0.43'f32]:
  let auto=crossing(side)
  var at=0'i64
  for h in auto.contacts:
    if h.id=="grip.tea":at=int64(h.at)
  doAssert at>24000
  echo "Testing side ",side," grip ",at+350
  let retake=crossing(side,Tick(at+350))
  doAssert int64(retake.stageDuration)==int64(auto.stageDuration)
  doAssert not retake.propAt(tea,Tick(at+349)).held
  let held=retake.propAt(tea,Tick(at+350))
  doAssert held.held and held.grip==(if side>0:wrapLeft else:wrapRight)
  let touch=Tick(at+350)
  let pose=retake.stageAt(passer,touch)
  let higher=crossing(side,touch,height=0.97)
  let highPose=higher.stageAt(passer,touch)
  let shift=pose.body.gait.pelvis-highPose.body.gait.pelvis
  doAssert shift[0]*side>0.001 and shift[1] < -0.004
  doAssert abs(highPose.body.stance.bank)<abs(pose.body.stance.bank)*0.5
  for i in 0..1:
    doAssert highPose.body.gait.legs[i].ankle==pose.body.gait.legs[i].ankle
  for n in countup(at-32000,at+32000,500'i64):
    discard higher.stageAt(passer,Tick(n))
  let face=castList[edrinVale].role
  let head=pose.stageLook(face,start.build,touch).body.head
  let tilt=apply(head,Direction[Local](vec3(0,1,0))).rawVec3[0]
  let down=apply(head,Direction[Local](vec3(0,0,1))).rawVec3[1]
  echo "Pickup head lean ",radToDeg(arcsin(tilt))," degrees, pitch ",radToDeg(arcsin(-down))
  doAssert tilt*side>0.02 and abs(tilt)<0.30 and down < -0.28
  for n in countup(0'i64,int64(retake.stageDuration),500'i64):
    discard retake.stageAt(passer,Tick(n))
  doAssert retake.stageAt(passer,touch).stageLook(face,start.build,touch).body.head==head

block differentBuilds:
  # Corin can reach both marks with the usual walking posture. Aven needs
  # the trunk at the lower mark. Compare each actor on their own stride.
  for who in [corinDace,avenSolt]:
    let role=StageRole(style:styles[who],build:builds[who],mark:start.mark)
    for side in [-0.43'f32,0.43'f32]:
      let low=crossing(side,role=role)
      let high=crossing(side,height=0.97,role=role)
      var touch=Tick(-1)
      let other=high.contacts
      doAssert low.contacts.len==other.len
      for i,event in low.contacts:
        doAssert event.id==other[i].id and int64(event.at)==int64(other[i].at)
        if event.id=="grip.tea":touch=event.at
      doAssert int64(touch)>0
      let bank=low.stageAt(passer,touch).body.stance.bank
      let raised=high.stageAt(passer,touch).body.stance.bank
      echo who," mug X ",side," bank degrees at lower and higher grip ",radToDeg(bank)," ",radToDeg(raised)
      if who==corinDace:doAssert abs(bank-raised)<0.04
      else:doAssert (raised-bank)*side>0.04
      for n in countup(int64(touch)-32000,int64(touch)+32000,500'i64):
        discard low.stageAt(passer,Tick(n))
        discard high.stageAt(passer,Tick(n))

block headFollowsEyes:
  let scene=directScene(Walker,Drink,View):
    castAt passer,start
    resting tea,vec3(0.43,0.826,0.81)
    cutTo wide
    passer.looksAt vec3(-0.6,1.6,1.3)
    pauseFor 1
    passer.looksAt vec3(6,1.6,12)
    pauseFor 1
  proc sample(scene:StagePlan[Walker,Drink,View],ms:int):tuple[eye,head:float32] =
    let t=Tick(48000+ms*48)
    let pose=scene.stageAt(passer,t)
    let note=pose.stageLook(castList[edrinVale].role,start.build,t)
    (note.mark.rawVec3[0],apply(note.body.head,Direction[Local](vec3(0,0,1))).rawVec3[0])
  let during=scene.sample(120)
  doAssert during.eye>0 and during.head < -0.12
  doAssert scene.sample(460).head>0.12
  echo "PASS eyes acquire the distant target before the head turns"
for invalid in [(0.43'f32,Tick(10)),(0.85'f32,Tick(-1))]:
  try:
    discard crossing(invalid[0],invalid[1])
    doAssert false
  except ValueError:discard
var bad=defaultHumanHandPose()
bad.indexMid=joint(171)
try:
  discard gripPhrase(defaultHumanHandPose(),defaultHumanHandPose(),bad)
  doAssert false
except ValueError:discard
echo "PASS mirrored route, directed timing and rejected grips"

# Both arms of a director's retake must pass ownership checks in NimVM.
static:
  doAssert not compiles(block:
    discard directScene(Walker,Drink,View):
      castAt passer,start
      resting tea,vec3(0.43,0.826,0.81)
      cutTo wide
      if true:
        passer.takesAlong tea,finish
      else:
        passer.takesAlong tea,finish
        passer.takesAlong tea,finish)
