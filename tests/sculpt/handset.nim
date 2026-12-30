## A handset stays at the posed ear through the desk bend and every edit.
import std/[os,strutils]
import sculpt/[stagecast,handset]
import ../../examples/office/[morning,call_take]
import ../../examples/outskirts/[principals,passage,collection]

from ../../examples/outskirts/ensemble import builds

if not gateVoices():
  echo "SKIP phone call, the recorded voices are not in this checkout"
  quit 0

let call=gateTake()
let s=call.scene
let p=castList[edrinVale].role
let phone=p.fitHandset()
let r=s.stageRoleAt(Vale)
let first=call.first*2000
let past=call.past*2000
doAssert s.viewAt(Tick(first))==pickup
doAssert s.viewAt(Tick(call.reverse*2000-1))==window
doAssert s.viewAt(Tick(call.reverse*2000))==reaction
doAssert s.viewAt(Tick(past-1))==reaction and s.viewAt(Tick(past))==street
var drift,opening,quiet:float32
var count,changes:int
var previous=pickup
for n in countup(first,past-1,400):
  let t=Tick(n)
  let view=s.viewAt(t)
  if view!=previous:inc changes
  previous=view
  var a=s.stageAt(Vale,t)
  let free=a
  let note=a.stageLook(p,r.build,t)
  a.holdPhone(phone,note,r.build,r.style.grade)
  doAssert a.reach[0]==1 and a.forces[0][1]<0
  doAssert a.wrists[1]==free.wrists[1] and a.body.stance.arms[1]==free.body.stance.arms[1]
  let anchor=r.build.fittedHands(r.style.grade,TorsoPose(collar:note.body.collar,stance:a.body.stance))
  let wrist=apply(a.body.placement,Point[Local](anchor.wrist[0])).rawVec3
  drift=max(drift,length(wrist-a.wrists[0]))
  let sec=(n-first)/48000
  if sec>10.5 and sec<11.6:opening=max(opening,a.performance.speech.face[partLips])
  if sec>7.2 and sec<7.8:quiet=max(quiet,a.performance.speech.face[partLips])
  inc count
echo count," poses, ",changes," cuts, max wrist error mm ",drift*1000
echo "Final line jaw opening ",opening," vs listening ",quiet
doAssert drift<0.00002 and changes==4 and opening>0.08 and quiet<opening
# Use the same opening marks to stress both ear choices on the rack.
# Stop the mirrored test once the cup starts claiming the left hand.
for who in Player:
  for left in [false,true]:
    let role=castList[who].role
    let device=fitHandset(role,left)
    let i=device.earSide
    var checked=0
    for n in countup(first,first+104000,2000):
      let t=Tick(n)
      var a=s.stageAt(Vale,t)
      if a.reach[i]>0:continue
      let note=a.stageLook(role,builds[who],t)
      a.holdPhone(device,note,builds[who],styles[who].grade)
      let hands=builds[who].fittedHands(styles[who].grade,
        TorsoPose(collar:note.body.collar,stance:a.body.stance))
      let wrist=apply(a.body.placement,Point[Local](hands.wrist[i])).rawVec3
      doAssert length(wrist-a.wrists[i])<0.00002
      inc checked
    doAssert checked>=48
    echo who," left ",left," fitted wrist checks ",checked
let contact=Tick(961918)
var pose=s.stageAt(Vale,contact)
let note=pose.stageLook(p,r.build,contact)
doAssert s.propAt(broth,contact).held
let other=p.fitHandset(left=true)
try:
  pose.holdPhone(other,note,r.build,r.style.grade)
  doAssert false
except ValueError as e:doAssert e.msg=="Phone requires a free hand"
# Include the actual posed meshes and costume at simultaneous contact.
let preset=take(96,1,1,height=40).finalRender
let dressed=preset.bindStageCast(castList[edrinVale],graphiteSuit,edrinVale.handSkin,spectacles=true).onPhone()
let actor=s.rehearseStage(Vale,dressed,contact,Tick(4000),still=true)
var art:Sculpture
art.playStage("lead",actor,contact)
var body,grip,caseParts:int
let device=phone.atEar(note.body.head).device
let local=inverse(pose.body.placement*device).value
var seat=high(float32)
for part in art.pieces:
  let name=string(part.id)
  if "/handset/" in name:inc caseParts
  if name.endsWith("/palm1/flesh"):inc body
  if name.endsWith("/palm0/flesh"):
    inc grip
    for v in part.mesh.vertices:
      let q=apply(local,Point[Local](apply(part.toWorld,v).rawVec3)).rawVec3
      let gap=max(abs(q[0])-0.005,max(abs(q[1]+0.061)-0.074,abs(q[2])-0.035))
      seat=min(seat,gap)
echo "Handset pieces ",caseParts,", nearest skin to case mm ",seat*1000
doAssert body==1 and grip==1 and caseParts==8 and abs(seat)<0.0002
echo "PASS dressed phone, opposite hand conflict, dialogue, contact and cut continuity"
