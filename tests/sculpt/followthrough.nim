## Seekable tissue response, independent commissures and timed gaze.
import sculpt/subtext
import ../../examples/outskirts/[ensemble,principals]

template rejected(op:untyped) =
  block:
    var caught=false
    try:discard op
    except ValueError:caught=true
    doAssert caught

let role=castList[edrinVale].role
let primary=worldPoint(0,0,0.5)
let secondary=worldPoint(0.48,-0.14,1.5)
let still=shiftFocus(primary,primary,0).directLook(role,Tick(0),expression())

block fixation:
  let middle=still.glance(Tick(2400),secondary,0,0.1,0.1)
  doAssert abs(middle.mark.x/middle.mark.z-0.16)<1e-6
  doAssert still.glance(Tick(7200),secondary,0,0.1,0.1).mark==secondary
  doAssert still.glance(Tick(16800),secondary,0,0.1,0.1)==still
  doAssert middle.body==still.body
  rejected still.glance(Tick(0),primary,0,-1)
  rejected still.glance(Tick(0),worldPoint(0,1,-1),0,1)
  rejected still.mouthCorners(2,0)
  rejected still.mouthCorners(0,NaN.float32)
  echo "PASS near to far eye turn, dwell and exact return"

block divertPursuit:
  let prior=worldPoint(-0.082,0.14,0.82)
  let chase=shiftFocus(primary,primary,0.2).pursue(prior)
  let t=Tick(48000)
  let steady=chase.directLook(role,t,expression())
  let glance=chase.divert(secondary,0.5,0).directLook(role,t,expression())
  doAssert abs(glance.mark.x/glance.mark.z-0.16)<1e-6
  doAssert glance.body==steady.body
  let lag=chase.divert(secondary,0,1).directLook(role,t,expression())
  doAssert lag.mark==steady.mark and lag.body.head!=steady.body.head
  doAssert chase.divert(secondary,1,1).directLook(role,t,expression()).mark==secondary
  doAssert chase.divert(secondary,1,1).directLook(role,Tick(0),expression()).mark==primary
  doAssert chase.divert(secondary,0,0)==chase
  rejected chase.divert(secondary,-0.1,1)
  rejected chase.divert(secondary,0,NaN.float32)
  rejected chase.divert(worldPoint(0,0,0),0.2,0.4)
  echo "PASS independent hand check and return to the original pursuit"

proc checkInertia(base:ActingPose) =
  func shut(t:Tick):ActingPose =
    result=base
    result.body.face=expression(blink=1,narrow=float32(int64(t)>=0))
  let squeezed=shut.followThrough(role,Tick(0))
  doAssert squeezed.body.cheekLag==[0'f32,0'f32]
  doAssert squeezed.body.face==shut(Tick(0)).body.face
  func gesture(t:Tick):ActingPose =
    let w=ease(0,0.16,int64(t).float32/48000)
    result=base.mouthCorners(w,0)
    result.body.head=moveBy(0,0.014*w,0)*result.body.head
  func glide(t:Tick):ActingPose =
    result=base
    result.body.head=moveBy(0,0.000001*int64(t).float32,0)*base.body.head
  rejected gesture.followThrough(role,Tick(0),1.1)
  rejected gesture.followThrough(role,Tick(low(int64)))
  let t=Tick(1920)
  let a=gesture.followThrough(role,t)
  let b=gesture.followThrough(role,Tick(9000))
  doAssert a.body.recoil[0][1]<0 and b.body.recoil[0][1]>0
  doAssert a.body.cheekLag[0]==0 and a.body.cheekLag[1]<0
  doAssert gesture.followThrough(role,Tick(16000))==gesture(Tick(16000))
  doAssert gesture.followThrough(role,t,0)==gesture(t)
  doAssert gesture.followThrough(role,t)==a
  doAssert length(glide.followThrough(role,t).body.recoil[0])<1e-7
  echo "PASS inertia changes sign on braking and vanishes at rest or steady translation"

checkInertia(still)

proc face(pose:ActingPose):Mesh =
  var art:Sculpture
  art.addReaction(root(),castList[edrinVale],pose.body,pose.mark,pose.crown)
  for part in art.pieces:
    if part.id.string=="/cast/face":return part.mesh
  raise newException(ValueError,"Missing face")

block geometry:
  let base=face(still)
  let lift=face(still.mouthCorners(0.75,0))
  doAssert base.triangles==lift.triangles and base.varying==lift.varying
  var peak,opposite,seam:float32
  for i,q in base.varying:
    let dy=abs(lift.vertices[i].y-base.vertices[i].y)
    if q[2]>0.065 and abs(q[1]-role.eyes[0][1]+0.066)<0.006:
      if q[0]>0.012:peak=max(peak,dy)
      elif q[0] < -0.012:opposite=max(opposite,dy)
      elif abs(q[0])<0.002:seam=max(seam,dy)
  doAssert peak>0.0015 and opposite<1e-5 and seam<0.0001
  echo "PASS independent corner geometry and stable centre seam"

block takes:
  for who in [edrinVale,corinDace]:
    let player=castList[who].role
    var peak=0'f32
    var closed=0
    for frame in 0..<lengths[who]:
      let t=Tick(frame*2000)
      let a=direction(who,player,t)
      if a.body.face[closeL]>0.96 and a.body.face[closeR]>0.96:inc closed
      for d in a.body.recoil:
        doAssert isFinite(d)
        peak=max(peak,length(d))
      discard direction(who,player,Tick(frame*2000-3000))
      doAssert a==direction(who,player,t)
    doAssert closed>0 and peak>1e-5 and peak<=0.001201
    echo "PASS ",who," closed frames ",closed," peak recoil ",peak*1000," mm"
