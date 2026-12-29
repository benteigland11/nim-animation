import std/[json,strutils]
import sculpt/[cinema,subtext,contacts]
import ../../examples/performance/[direction,budget,drawer_audio]
import ../../examples/outskirts/records

template rejected(op:untyped) =
  block:
    var caught=false
    try:discard op
    except ValueError:caught=true
    doAssert caught

block tracking:
  type Mark=enum desk,guest,door
  const track=sightTrack(desk,[(1'f32,guest),(3'f32,door)])
  rejected sightTrack(desk,[(1'f32,guest),(1.4'f32,door)])
  rejected sightTrack(desk,[(NaN.float32,guest)])
  rejected sightTrack(desk,[],lag= -0.01)
  let chair=root().child("table",moveBy(3,1,7)).child("seat",yaw(radians(1.21)))
  let low=chair.worldPoint(localPoint(0,-0.2,0.48))
  let high=chair.worldPoint(localPoint(0.15,0.01,1))
  let behind=chair.worldPoint(localPoint(0,0,-1))
  var targets:array[Mark,Point[World]]=[low,high,behind]
  proc target(t:Tick):Point[World]=
    chair.stageTarget(track.sightAt(chair,targets,t),t)
  doAssert length(target(Tick(0)).rawVec3-low.rawVec3)<1e-5
  doAssert length(target(Tick(50040)).rawVec3-(low.rawVec3+high.rawVec3)*0.5)<1e-5
  targets[desk]=behind
  targets[guest]=chair.worldPoint(localPoint(0.11,-0.02,0.95))
  doAssert length(target(Tick(96000)).rawVec3-targets[guest].rawVec3)<1e-5
  rejected target(Tick(150000))
  echo "PASS mounted moving targets, cue timing and inactive marks"

block timeline:
  doAssert frameCount==360 and budget.score.duration==720000
  var speeches:array[Role,int]
  var shared=0
  for f in 0..<frameCount:
    let t=Tick(f*frameTicks)
    let b=blocking(t)
    var both=true
    for who in Role:
      let other=Role(1-ord(who))
      let actor=b[who]
      let origin=actor.site.child("head",actor.pose.body.head)
      doAssert origin.localize(actor.aim).z>0.11
      actor.pose.body.face.validate()
      if actor.pose.body.face[partLips]>0.1:inc speeches[who]
      if length(actor.aim.rawVec3-b[other].eyes.rawVec3)>1e-5:both=false
    if both:inc shared
    if f in [155,195,230,359]:doAssert both
    if f in [0,280]:doAssert not both
  doAssert shared>70 and min(speeches[professor],speeches[archivist])>10
  echo "PASS 360 poses, mutual eye marks on ",shared," frames and speech ",speeches

block cutContinuity:
  for frame in [55,138,232,332]:
    let t=Tick(frame*frameTicks)
    let wide=stage(t,pair)
    let reverse=stage(t,if frame==138:corinSide else:valeSide)
    doAssert wide.art.camera!=reverse.art.camera
    doAssert wide.art.pieces.len==reverse.art.pieces.len
    var heads=0
    for i,a in wide.art.pieces:
      let b=reverse.art.pieces[i]
      doAssert a.id.string==b.id.string and a.toWorld==b.toWorld
      if a.id.string.endsWith("/cast/face"):
        doAssert a.mesh.vertices==b.mesh.vertices
        inc heads
    doAssert heads==2, $heads
  echo "PASS both actors and set agree through coverage changes"

block contactsAndAudio:
  let cues=budget.score.drawerSound()
  doAssert cues["samples"].getInt==720000
  for hit in cues["impacts"]:
    doAssert angleAt(hit["tick"].getInt div frameTicks)==tool
  let jump=budget.score.atMark("drawerJump") div frameTicks
  let cfg:FrameTake=proc(f:int):Take=recordsTake(f-insertStart+90,624,14,5)
  let checks=coverage(insertStart).auditContacts([
    touches("/driverHand/flesh","/screwdriver/grip",insertStart,returnAt,metres(0.0001)),
    touches("/screwdriver/tip","/file17/bolt0/head",insertStart,jump+3,metres(0.0001)),
    clears("/screwdriver/tip","/file17/bolt0/head",jump+6,returnAt,metres(0.005)),
    touches("/steadyHand/flesh","/file17/handle",jump+31,jump+49,metres(0.001)),
    clears("/steadyHand/flesh","/file17/handle",jump+55,returnAt,metres(0.01))],cfg)
  var samples=0
  for c in checks:
    doAssert c.passed,$c.toJson
    samples+=c.samples
  echo "PASS drawer and driver contacts across ",samples," shutter samples"
