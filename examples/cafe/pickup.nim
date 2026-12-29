## Coffee on cue. Shared by the live player and the retake tests.
import std/math
import sculpt/[blocking,screenplay,subtext]
import ../outskirts/[principals,passage]
from ../outskirts/ensemble import builds
const
  chair* = KeepOut(name:"chair",center:vec3(0.18,0,-1.02),radius:0.275)
  aisle* = [vec3(0,0,-2.05),vec3(-0.56,0,-1.26),vec3(-0.50,0,-0.68)]
  cup* = vec3(0.25,1.03,0.56)
  count=150
  who=corinDace
  friend=vec3(-0.50,1.66,1.52)

func direction*(line:RecordedLine,actor=who,mark=cup,cue=onWord("warm")):Pickup =
  styles[actor].withGait(manners[actor]).planPickup(builds[actor],aisle,mark,0,
    Tick(line.cueSample(cue)),[chair],turn= -0.24)

proc castWalk(p:Pickup):Walker =
  let cue=int64(p.contact).float32/48000
  func walk(t:Tick):WalkBeat=p.pickupBeat(t)
  func listen(role:Performer,t:Tick,w:WalkBeat):ActingPose =
    let s=int64(t).float32/48000
    let time=s-cue
    let lookDown=beat(-1.26,-0.86,0.15,0.65,time)
    let attention=ease(-2.44,-1.91,time)
    let world=friend+(p.target-friend)*lookDown
    var local=apply(inverse(w.placement).value,Point[Local](world)).rawVec3-w.lift
    local[2]=max(0.40'f32,local[2])
    let focus=Point[World](vec3(0,-0.23,2)*(1-attention)+local*attention)
    let blink=beat(-1.28,-1.22,-1.19,-1.06,time)+beat(1.43,1.51,1.55,1.67,time)
    let amused=ease(1.54,2.28,time)
    let face=expression().accent(blink,(closeL,1'f32),(closeR,1'f32))
      .accent(amused,(corners,0.61'f32),(innerL,0.43'f32),(narrowR,0.31'f32))
    let air=(0.32+0.20*sin(3*s))*(1-beat(-0.82,-0.31,0.01,0.53,time))
    let note=shiftFocus(focus,focus,0,follow=0.67).directLook(role,t,face,
      Reaction(breath:air),pitchShare=0.69,bank=0.016*sin(s*2)+0.075*amused)
    w.carryStep(note,builds[who])
  prepareActor(who,manners[who],walk,listen,frameCount=count).dressed(streetClothes)

proc listenerAcross(p:Pickup):Walker =
  const guest=avenSolt
  let angle=2.84'f32
  let cue=int64(p.contact).float32/48000
  func stand(t:Tick):WalkBeat =
    let s=int64(t).float32/48000
    let lean=ease(cue-1,cue+0.65,s)
    var stance=Stance(incline:0.02+0.025*lean,turn:0.045*sin(s))
    for a in stance.arms.mitems:a=ArmPose(carry:0.10,flexion:0.06)
    result=styles[guest].plantedBeat([vec3(-0.13,0,0.065),vec3(0.13,0,-0.065)],stance,
      leftLoad=0.45+0.15*lean,hang=0.32)
    result.placement=moveBy(friend[0],0,friend[2])*yaw(radians(angle))*result.placement
  func follow(role:Performer,t:Tick,w:WalkBeat):ActingPose =
    let s=int64(t).float32/48000
    let other=p.pickupBeat(t)
    let eyes=apply(other.placement,Point[Local](other.lift))
    let mark=Point[World](apply(inverse(w.placement).value,eyes).rawVec3-w.lift)
    let smile=ease(cue+1.65,cue+2.3,s)
    let blink=beat(2.30,2.36,2.40,2.51,s)
    let face=expression().accent(smile,(corners,0.44'f32)).accent(blink,(closeL,1'f32),(closeR,1'f32))
    let action=shiftFocus(mark,mark,0).directLook(role,t,face,Reaction(breath:0.38+0.23*sin(s*2)),
      bank=0.034*sin(s),pitchOffset=0.08*beat(1.39,1.68,1.71,2.07,s))
    w.carryStep(action,builds[guest])
  prepareActor(guest,blocking=stand,look=follow,frameCount=count).dressed(streetClothes)

when isMainModule:
  include ./pickup_player
