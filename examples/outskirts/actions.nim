## In place. Three different uses of the same actors and West Hall wardrobe.
import std/math
import sculpt/[cinema,skeletaldynamics,procession,subtext,motion]
import ./principals, ./passage
from ./ensemble import builds

# Timings in film frames. Compile the weight changes, foot travel and
# accents separately so the foot can only move once it is unloaded.
template key(n:static[int],value:float32):untyped =
  cue(seconds(n.float32/24),float32(value),smoother)
const
  crouch=track(key(7,0),key(29,1),key(38,0.95),key(57,0),key(64,0.045),key(79,0))
  balance=track(key(9,0),key(30,1),key(40,0.90),key(61,0))
  sideLoad=track(key(2,0.53),key(12,0),key(24,0),key(39,1),key(50,1),key(66,0.40),key(90,0.56))
  sideTravel=track(key(2,0.53),key(12,0.12),key(40,0.88),key(49,0.83),key(66,0.40),key(90,0.56))
  stepOut=track(key(12,0),key(24,1))
  counter=track(key(6,0),key(20,1),key(26,1),key(39,0))
  close=track(key(39,0),key(50,1))
  hello=track(key(23,0),key(41,1),key(63,1),key(82,0))
  wave=track(key(39,0),key(45,1),key(50,-1),key(56,1),key(63,-0.5),key(70,0))
  forwardLoad=track(key(11,0.5),key(23,0),key(36,0),key(50,0.67),key(57,0.64),
                    key(71,0),key(83,0),key(94,0.52))
  advance=track(key(11,0.50),key(22,0.09),key(49,0.66),key(56,0.64),key(83,0.09),key(94,0.52))
  strideOut=track(key(23,0),key(36,1),key(71,1),key(83,0))
  sink=track(key(21,0),key(49,1),key(57,0.96),key(84,0))
  reach=track(key(26,0),key(49,1),key(56,0.96),key(74,0))
  turn=track(key(1,0),key(14,1),key(58,1),key(83,0))

func performAs*(who,action:Player,t:Tick):WalkBeat =
  let style=styles[who]
  let phase=int64(t).float32/48000*2.3+who.ord.float32
  var pose=Stance(incline:0.025,arms:[ArmPose(swing: -0.13,carry:0.11,outward:0.054),
    ArmPose(swing: -0.095,carry:0.14,outward:0.05)])
  case action
  of edrinVale:
    let low=crouch.at(t)
    let arms=balance.at(t)
    pose=pose.bodyAccent(low,Stance(incline:0.235,rounding:0.021,bank: -0.036,
      turn:0.06,shoulders:[shoulderPose(0.05,0.11),shoulderPose(0.04,0.11)]))
    pose=pose.bodyAccent(arms,Stance(arms:[ArmPose(swing:1.02,flexion:0.29,carry: -0.18),
      ArmPose(swing:0.87,flexion:0.32,carry: -0.22)]))
    result=style.plantedBeat([vec3(-0.134,0,-0.028),vec3(0.134,0,0.028)],pose,
      0.51-0.06*low,0.007+0.202*low,0.018+0.144*low,phase)
    result.placement=moveBy(-0.22,0,0)*yaw(radians(0.91))*result.placement
  of corinDace:
    let left=sideLoad.at(t)
    let greet=hello.at(t)
    let swing=wave.at(t)
    let rightFoot=soleMark(vec3(-0.235,0,0.018),vec3(0.028,0,0.018),close.at(t),0.052)
    let leftFoot=soleMark(vec3(-0.032,0,-0.018),vec3(0.221,0,-0.018),stepOut.at(t))
    pose.arms[1].outward+=0.265*counter.at(t)
    pose.arms[1].carry+=0.115*counter.at(t)
    pose.bank=0.056*(left-0.5)
    pose.pelvicBank= -0.049*(left-0.5)
    pose.turn= -0.22*turn.at(t)
    pose=pose.bodyAccent(greet,Stance(shoulders:[shoulderPose(0.22,0.11),shoulderPose(-0.03,0)],
      arms:[ArmPose(swing:0.93,flexion:1.48,outward:0.29,carry:0.10+0.30*swing),
            ArmPose(swing: -0.09,outward:0.046)]))
    result=style.plantedBeat([rightFoot,leftFoot],pose,left,
      0.009+0.023*(1-abs(2*left-1)),0.018,phase,0.18*(1-greet),sideTravel.at(t))
    result.greeting[0]=greet
  of avenSolt:
    let load=forwardLoad.at(t)
    let low=sink.at(t)
    let extend=reach.at(t)
    let lead=soleMark(vec3(-0.097,0,0.052),vec3(-0.106,0,0.535),strideOut.at(t),0.105)
    pose=pose.bodyAccent(low,Stance(incline:0.20,bank:0.043,pelvicTurn:0.072))
    pose=pose.bodyAccent(extend,Stance(turn: -0.22,
      shoulders:[shoulderPose(0,-0.12),shoulderPose(0.118,0.22)],
      arms:[ArmPose(swing: -0.47,outward:0.12),
            ArmPose(swing:1.21,carry: -0.16,flexion:0.038)]))
    result=style.plantedBeat([lead,vec3(0.106,0,-0.055)],pose,1-load,
      0.012+0.178*low,0.027+0.03*low,phase,0.16,1-advance.at(t))
    result.placement=moveBy(0.34,0,0.21)*yaw(radians(-0.75))*result.placement

func blocking*(who:Player,t:Tick):WalkBeat=performAs(who,who,t)

func sitTurn*(who:Player,t:Tick):WalkBeat =
  # Sit on a high bench, turn to the other side, then rise.
  let s=int64(t).float32/48000
  let seat=ease(0.25,1.37,s)*ease(3.8,2.61,s)
  let swivel=ease(1.28,1.98,s)*ease(2.8,2.14,s)
  let lean=sin(PI.float32*seat)
  let posture=Stance(incline:0.035+0.21*lean+0.07*seat,turn:0.36*swivel,
    rounding:0.04*seat,arms:[ArmPose(swing:0.43*seat+0.22*lean,carry:0.12+0.23*swivel,outward:0.135+0.16*swivel),
      ArmPose(swing:0.56*seat+0.25*lean,carry:0.12+0.23*swivel,outward:0.15+0.16*swivel)])
  styles[who].plantedBeat([vec3(-0.135,0,0),vec3(0.135,0,0)],posture,
    0.5,0.01+0.296*seat,0.016+0.335*seat,2*s)

proc rehearsal*(who:Player,roleAction:Player,bench=false,motors=DriveSettings()):Walker =
  func path(t:Tick):WalkBeat=
    if bench:sitTurn(who,t) else:performAs(who,roleAction,t)
  func acting(role:Performer,t:Tick,w:WalkBeat):ActingPose =
    let s=int64(t).float32/48000
    let blink=beat(0.28+who.ord.float32*0.55,0.35+who.ord.float32*0.55,0.375+who.ord.float32*0.55,0.47+who.ord.float32*0.55,s)
    let focus=case who
      of edrinVale:vec3(0.48*ease(2.1,2.75,s),-0.53*crouch.at(t),2.1)
      of corinDace:vec3(-1.4*turn.at(t),0.14*hello.at(t),2.2)
      of avenSolt:vec3(0.42*reach.at(t),-0.28*strideOut.at(t),1.9)
    let mark=Point[World](focus)
    let face=expression().accent(blink,(closeL,1'f32),(closeR,1'f32))
    let note=shiftFocus(mark,mark,-1,follow=0.68).directLook(role,t,face,
      Reaction(breath:0.4+0.20*sin(s*2+who.ord.float32)),bank=w.stance.bank*0.55)
    w.carryStep(note,builds[who])
  prepareWalk(who,streetClothes,blocking=path,look=acting,motors=motors)

proc rehearsal*(who:Player):Walker=rehearsal(who,who)

when isMainModule:
  import std/[os,strutils]
  import sculpt/denoise
  let args=commandLineParams()
  if args.len<4:quit "actions folder width samples workers [frame ...]"
  createDir(args[0])
  let cfg=take(parseInt(args[1]),parseInt(args[2]),parseInt(args[3]))
  var castRigs:Company
  for who in Player:castRigs[who]=rehearsal(who)
  proc shot(t:Tick):Exposure=passage(castRigs,t,stationary=true)
  let clean:LinearFinish=proc(image:var Image,g:Guides)=image.denoise(g)
  var selected:set[0..frames-1]
  for i in 4..<args.len:selected.incl(parseInt(args[i]))
  for n in 0..<frames:
    if selected!={} and n notin selected:continue
    let name=args[0]/align($n,4,'0')
    let img=expose(shot,n,cfg,finish=clean,linearPath=if selected!={}:name & ".lin" else:"")
    img.writeFrame(name)
    echo name
