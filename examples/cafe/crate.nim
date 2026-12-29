## Morning delivery. One load and two ways to move it on the counter.
import sculpt/[handling,subtext]
import ../outskirts/[principals,passage]
from ../outskirts/ensemble import builds

const
  goods* = handledLoad(spacing=0.39,massKg=9)
  counterTop* = 0.87'f32
  lengthFrames* = 112
  carrier = edrinVale

func delivery*(mode:HandlingKind):Handling =
  let step=if mode==HandlingKind.lift:0.07'f32 else:0'f32
  goods.moveLoad(mode,vec3(-0.115,1.04,0.46),vec3(0.125,1.04+step,0.46),
    depart=Tick(72000),land=Tick(148000),clearance=0.105)

func action(m:Handling,t:Tick):HandlingPose =
  m.handlingPose(styles[carrier],builds[carrier],t)

proc rehearse(m:Handling):Walker =
  func body(t:Tick):WalkBeat=m.action(t).body
  func play(role:Performer,t:Tick,w:WalkBeat):ActingPose =
    let p=m.action(t)
    let s=int64(t).float32/48000
    let glance=ease(0.12,0.46,s)-ease(3.66,4.28,s)
    let lead=m.loadCenter(Tick(int64(t)+12000))
    let mark=worldPoint(0.35*(1-glance)+glance*lead[0],-0.08-glance*(1.43-lead[1]),1.52-0.84*glance)
    let blink=beat(0.10,0.16,0.20,0.32,s)+beat(3.63,3.70,3.73,3.86,s)
    let face=expression().accent(blink,(closeL,1'f32),(closeR,1'f32))
      .accent(p.effort,(narrowR,0.52'f32),(narrowL,0.54'f32),(downR,0.48'f32),(seal,0.5'f32))
      .accent(beat(3.08,3.36,3.64,4.27,s),(partLips,0.19'f32),(innerL,0.22'f32))
    let note=shiftFocus(mark,mark,0,follow=0.72).directLook(role,t,face,
      Reaction(breath:p.breath),pitchShare=0.67,bank= -0.042*glance)
    w.carryStep(note,builds[carrier])
  prepareActor(carrier,blocking=body,look=play,frameCount=lengthFrames).dressed(streetClothes)

when isMainModule:
  include ./crate_player
