## One actor, one mark and a recorded grip. Change only the prop or the reading.
import sculpt/staging
import ../../examples/office/morning
import ../../examples/outskirts/[passage,principals]
from ../../examples/outskirts/ensemble import builds

type
  Who=enum lead
  What=enum vessel
  View=enum wide,detail
  Study=StagePlan[Who,What,View]
const
  contact=31119'i64
  rise=37440'i64
  finish=contact+rise
  mark=vec3(0,0.84,0.4)
  cup=propFeel(0.46)
  hot=propFeel(0.46,hot=true)
  weight=propFeel(5)
  stuck=propFeel(0.46,breakawayN=32)
  actor=StageRole(style:styles[edrinVale],build:builds[edrinVale],
    mark:stageMark(vec3(0,0,0),0))

func takeOf(feel:PropFeel,base=Temperament.stern,manner=HandlingStyle.instinctive,
            grip=bothHands,offset=0.0):Study =
  directScene(Who,What,View):
    castAt lead,actor,actorProfile(61,base)
    resting vessel,mark,feel=feel
    cutTo wide
    lead.picksUp vessel,grip,contact=Tick(contact),manner=manner
    cutTo detail,-0.38+offset
    pauseFor 0.5
    lead.setsDown vessel,mark
    pauseFor 0.3

func load(s:Study,n:int64):float32 =
  let v=s.stageAt(lead,Tick(n)).forces
  -v[0][1]-v[1][1]

let cold=takeOf(cup)
let warm=takeOf(hot)
let heavy=takeOf(weight)
let magnet=takeOf(stuck)
let hurry=takeOf(hot,Temperament.antsy)
let measured=takeOf(hot,Temperament.settled)
let note=takeOf(hot,Temperament.antsy,HandlingStyle.careful)
let cut=takeOf(weight,offset=0.15)
let single=takeOf(cup,grip=leftHand)
let plain=takeOf(PropFeel())
doAssert not plain.hasHandLoads(lead) and heavy.hasHandLoads(lead)
doAssert plain.load(finish)==0
doAssert single.stageAt(lead,Tick(finish)).forces[0]==vec3(0,0,0)
doAssert abs(single.load(finish)-0.46*9.81)<1e-5
let before=Tick(contact-6000)
doAssert heavy.stageAt(lead,before).performance.brace>cold.stageAt(lead,before).performance.brace
doAssert warm.stageAt(lead,before).closure[1]<cold.stageAt(lead,before).closure[1]
doAssert heavy.load(contact-1)==0 and magnet.load(contact-1)==0
doAssert magnet.load(contact+5000)>25
doAssert magnet.propAt(vessel,Tick(contact+5000)).center==mark
doAssert abs(magnet.load(finish)-cold.load(finish))<1e-5
let mid=Tick(contact+rise div 2)
doAssert hurry.propAt(vessel,mid).center[1]>measured.propAt(vessel,mid).center[1]
doAssert note.propAt(vessel,mid)==measured.propAt(vessel,mid)
doAssert cold.propAt(vessel,mid).center[1]>warm.propAt(vessel,mid).center[1]
doAssert heavy.propAt(vessel,Tick(finish)).center[2]<cold.propAt(vessel,Tick(finish)).center[2]
doAssert warm.propAt(vessel,Tick(finish)).center[2]>cold.propAt(vessel,Tick(finish)).center[2]
let setAt=int64(heavy.contacts[1].at)
for study in [heavy,warm,cold,magnet,hurry,measured,note]:
  doAssert int64(study.contacts[0].at)==contact and int64(study.contacts[1].at)==setAt
  doAssert study.propAt(vessel,Tick(contact)).center==mark
  doAssert study.propAt(vessel,Tick(setAt)).center==mark and study.load(setAt)==0
  doAssert study.load(setAt+100)==0
doAssert abs(heavy.load(finish)-49.05)<1e-4
var peak,drift:float32
for n in countdown(setAt+24000,0'i64,100'i64):
  let t=Tick(n)
  let u=heavy.stageAt(lead,t)
  doAssert u==cut.stageAt(lead,t)
  peak=max(peak,heavy.load(n))
  let pose=u.stageLook(castList[edrinVale].role,actor.build,t)
  let joints=actor.build.fittedHands(actor.style.grade,
    TorsoPose(collar:pose.body.collar,stance:u.body.stance))
  if n in contact..setAt:
    for i in 0..1:
      doAssert u.reach[i]==1
      drift=max(drift,length(apply(u.body.placement,Point[Local](joints.wrist[i])).rawVec3-u.wrists[i]))
doAssert drift<0.00002 and peak>49.05
# Validate the analytical force against a 10 ms difference of the actual lift.
for n in [contact+13000,contact+27000, setAt-19000]:
  let y=heavy.propAt(vessel,Tick(n)).center[1]
  let a=heavy.propAt(vessel,Tick(n-480)).center[1]
  let b=heavy.propAt(vessel,Tick(n+480)).center[1]
  doAssert abs(heavy.load(n)-5*(9.81+((a-y)+(b-y))*10000))<0.06
echo "PASS physical intent, 5 kg peak ",peak," N, held ",heavy.load(finish)," N, wrist error ",drift*1000," mm"
for bad in [-1'f32,0,13,NaN.float32]:
  var rejected=false
  try:discard propFeel(bad)
  except ValueError:rejected=true
  doAssert rejected
let office=morning(walking=false)
doAssert office.hasHandLoads(Corin) and office.hasHandLoads(Vale)

block eyeLine:
  let directed=directScene(Who,What,View):
    castAt lead,actor,actorProfile(61,Temperament.stern)
    resting vessel,mark,feel=hot
    cutTo wide
    lead.looksAt vec3(0,1.7,3.0)
    lead.picksUp vessel,contact=Tick(contact)
  let tick=Tick(contact)
  let inferred=warm.stageAt(lead,tick)
  let explicit=directed.stageAt(lead,tick)
  doAssert length(inferred.focus-mark)<1e-5
  doAssert length(explicit.focus-vec3(0,1.7,3.0))<1e-5
  doAssert inferred.wrists==explicit.wrists and inferred.forces==explicit.forces
  let face=castList[edrinVale].role
  let head=inferred.stageLook(face,actor.build,tick).body.head
  let level=explicit.stageLook(face,actor.build,tick).body.head
  let forward=Direction[Local](vec3(0,0,1))
  doAssert apply(head,forward).rawVec3[1]<apply(level,forward).rawVec3[1]-0.28
  echo "PASS inferred gaze and explicit eyeline with identical grip"

block flatBook:
  # Include covers and projecting spine. Check both hands through release.
  var down=0'i64
  for h in office.contacts:
    if h.id=="set.volume":down=int64(h.at)
  doAssert down>0
  var nearest=1'f32
  var separation=0'f32
  for n in countup(down-42000,down+24000,500'i64):
    let tick=Tick(n)
    let u=office.stageAt(Vale,tick)
    let w=u.body
    let note=u.stageLook(castList[edrinVale].role,actor.build,tick)
    let joints=actor.build.fittedHands(actor.style.grade,TorsoPose(collar:note.body.collar,stance:w.stance))
    let book=office.propAt(volume,tick).center
    for i in 0..1:
      let (mount,hand)=u.stagePalm(joints,i)
      let pose=w.placement*mount
      var gap=1'f32
      for v in hand.flesh.vertices:
        let pt=apply(pose,v).rawVec3
        let d=pt-book
        gap=min(gap,max(abs(d[0])-0.08,max(abs(d[1])-0.028,abs(d[2]+0.003)-0.095)))
        if pt[2]<0.90 and pt[0]<0.21:nearest=min(nearest,pt[1]-0.771)
      nearest=min(nearest,gap)
      if n<=down:separation=max(separation,gap)
  echo "Book clearance ",nearest*1000," mm, max held gap ",separation*1000," mm"
  doAssert nearest>=0 and separation<0.0001
