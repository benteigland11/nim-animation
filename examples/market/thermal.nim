## After the horns. Absolute screen ticks, physical seconds at half speed.
import std/math
import sculpt/[flight,foley]
import ./descent, ./launch
import ../ridge/passage
when defined(continuous):
  from sculpt/motion import carryThrough

  func driftView*(t:Tick,eye,aim:Vec3):tuple[eye,aim:Vec3] =
    let frame=int64(t).float32/2000
    # Start the pan while silk is still rolling over, rejoin at the catch.
    let lead=ease(178.2,190,frame)-ease(190,195.8,frame)
    let eyeSlide=t.carryThrough(seconds(9.6),seconds(0.35),vec3(0.098,0.014,-0.069))
    let lookSlide=t.carryThrough(seconds(9.6),seconds(0.35),vec3(0.038,0.024,0))
    (eye+vec3(-0.093,0.023,0.055)*lead+eyeSlide,
     aim+vec3(0.036,0.048,0)*lead+lookSlide)


const
  lastFrame* = 359
  skyCut* = 264
  cutTick* = skyCut*2000-1000

func rising*(t:Tick):float32 = (int64(t)-skyCut*2000).float32/96000

func listenAgain*(t:Tick):Look =
  let now=shelf.localTime(motionTick(t))
  let s=now.elapsed-1
  result=alert(now)
  when defined(continuous):
    if s <= -0.18:return
    # The chest and ear anticipate the turn. Carry the chin lift past the cut.
    let rise=ease(-0.172,0.164,s)
    let turn=ease(0.012,0.592,s)
    result.breath+=0.92*rise-0.66*ease(0.17,0.58,s)
    result.nod+=0.068*(ease(-0.17,0.006,s)-ease(0.006,0.21,s))-0.392*ease(0.077,0.573,s)
    result.ear+=0.58*(ease(-0.082,0.048,s)-ease(0.055,0.197,s))-
      0.23*(ease(0.16,0.253,s)-ease(0.26,0.421,s))
    result.blink=ease(-0.026,0.043,s)-ease(0.052,0.13,s)
    result.gaze-=0.89*ease(-0.068,0.147,s)
    result.turn+=0.68*turn-0.078*(ease(-0.14,0.02,s)-ease(0.02,0.28,s))
    result.tilt+=0.138*turn-0.044*(ease(-0.104,0.065,s)-ease(0.065,0.244,s))
  else:
    if s<=0:return
    let perk=ease(0.034,0.129,s)-ease(0.134,0.25,s)
    let turn=ease(0.117,0.469,s)
    result.ear+=0.54*perk-0.24*(ease(0.19,0.257,s)-ease(0.26,0.377,s))
    result.blink=ease(0.021,0.083,s)-ease(0.089,0.161,s)
    result.turn+=0.61*turn
    result.nod-=0.36*ease(0.112,0.43,s)
    result.gaze-=0.89*ease(0.073,0.223,s)
    result.tilt+=0.117*turn
    result.breath+=0.74*ease(0,0.24,s)-0.36*ease(0.26,0.57,s)

func crossingBird*(s:float32):Pose =
  let p=shelf.origin+vec3(-2,2.44,-2.3)
  let v=vec3(13.96,1.23,-0.62)
  let a=vec3(-4.24,1.52,-4.76)
  # Ease the lateral load off over the last part of the turn.
  let u=max(0'f32,s-1.29)
  let jerk=vec3(4.24,0,4.76)*(1/0.74'f32)
  bankedFlight(p+v*s+a*(0.5*s*s)+jerk*(u*u*u/6),
    v+a*s+jerk*(u*u/2),a+jerk*u)

func strokeAt*(s:float32):Stroke =
  let push=ease(0.61,0.93,s)-ease(1.35,1.72,s)
  Stroke(phase:Turn*(s*1.85+0.067),effort:0.77*push,trim:0.19+0.047*sin(5*s))

func skyView*(t:Tick):tuple[eye,aim:Point[World],focus:float32] =
  # Smooth dolly along the flight, leaving the individual folds free to move.
  let s=t.rising
  let pull=ease(0,2.24,s)
  let centre=shelf.origin+vec3(3.84+3.1*s+2.52*s*s-1.1*s*s*s,
    2.15+0.05*s+1.09*s*s-0.11*s*s*s,-2.2-0.53*s-0.45*s*s)
  let eye=centre+vec3(-0.62-1.3*pull,0.24+0.12*pull,2.37+4.64*pull+0.36*ease(0.19,0.76,s))
  var aim=centre+vec3(0.09+0.66*pull,0.079+0.51*pull+0.223*(ease(0.35,0.72,s)-ease(0.89,1.42,s))+0.19*(ease(0.28,0.58,s)-ease(0.70,0.92,s)),0)
  when defined(continuous):
    aim=aim+t.carryThrough(seconds(13.9),seconds(0.42),vec3(0.218,0.109,0))
  (Point[World](eye),Point[World](aim),dot(centre-eye,unit(aim-eye)))

proc wingSound*(stage:var SoundStage,t:Tick,mic:Listener,s:float32) =
  for side in [-1,1]:
    let a=strokeAt(s-1'f32/600).wingtip(side)
    let b=strokeAt(s).wingtip(side)
    let drive=length(b-a)*600*(if b[1]<a[1]:1'f32 else:0.47'f32)
    let source=apply(crossingBird(s),Point[Local](b))
    stage.control("wing" & $side,t,drive,mic,Point[World](source.rawVec3))

func earSound*(t:Tick):tuple[speed:float32,source:Point[World]] =
  let tip=listenAgain(t).earTip(1)
  (length(tip-listenAgain(Tick(int64(t)-160)).earTip(1))*600,
    Point[World](shelf.origin+tip.rawVec3))
