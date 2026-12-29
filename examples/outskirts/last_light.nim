## Last Light. The keeper's performance runs through the cuts on a single clock.
import std/math
import sculpt/[production,filmmaking,cinema,subtext,skeletaldynamics,procession]
import ./principals, ./passage
from ./ensemble import builds

type
  Part = enum keeper
  Mark = enum faceMark, horizon
  View = enum terrace, decision, catchLight, cradle, across, sendLight, answer, home
  Intent = enum study, reachOut, closeHand, liftOff, turnOut, signal, exhale
const platform = filmSet(Part,Intent,horizon,[keeper:coverage(faceMark,horizon,decision)])
const page* = scene("Last Light",platform):
  exterior "Signal terrace", evening
  roles:
    keeper as guarded
  establish terrace
  play keeper, study, 1.65..2.75, 9.6..10.6
  play keeper, reachOut, 3.20..5.18, 6.28..8.64
  play keeper, closeHand, 5.42..6.08, 25.1..26.0
  play keeper, liftOff, 6.28..8.64, 25.1..26.0
  play keeper, turnOut, 10.0..12.81, 20.2..23.9
  play keeper, signal, 12.65..15.38, 20.72..23.15
  play keeper, exhale, 18.85..21.20, 25.1..26.0
  atFrame 62:
    cutTo decision
  atFrame 107:
    cutTo catchLight
  atFrame 162:
    cutTo cradle
  atFrame 234:
    cutTo across
  atFrame 303:
    cutTo sendLight
  atFrame 380:
    cutTo answer
  atFrame 493:
    cutTo home
  finish 600
const edit* = page.script.perform([])

func secondsAt(t:Tick):float32=int64(t).float32/48000
func cue(t:Tick,k:Intent):float32=edit.reactionsAt(keeper,t.secondsAt)[k].float32

func handLoad(t:Tick):HandForces =
  result[1]=vec3(0,-4.6*ease(6.27,6.66,t.secondsAt),0)

func blocking*(t:Tick):WalkBeat =
  let s=t.secondsAt
  let a=t.cue(reachOut)
  let b=t.cue(liftOff)
  let c=t.cue(turnOut)
  let d=t.cue(signal)
  let wind=sin(1.67*s)
  let clear=beat(3.26,4.42,4.53,5.22,s)
  let stance=Stance(incline:0.016+0.090*a-0.032*d+0.005*wind,
    turn: -0.13*a+0.38*c,pelvicTurn:0.12*c,bank:0.026*a-0.028*d,
    shoulders:[shoulderPose(-0.03*d,-0.06*a).coupleShoulder(1),
      shoulderPose(0.05*a+0.035*b+0.085*d,0.115*a+0.045*b+0.085*d).coupleShoulder(1)],
    arms:[ArmPose(swing: -0.13-0.15*a+0.22*c+0.027*wind,carry:0.14,outward:0.067+0.06*d),
      ArmPose(swing: -0.11+1.03*a+0.79*b+1.05*d+0.14*beat(6.17,6.86,7.22,8.46,s),flexion:0.135*a+1.22*b-0.62*d,
        carry:0.13-0.09*a-0.31*b+0.18*d+0.20*clear,outward:0.075+0.11*clear+0.07*d)])
  styles[edrinVale].plantedBeat([vec3(-0.15,0,-0.07),vec3(0.14,0,0.10)],
    stance,0.49+0.09*a-0.055*c,0.021+0.012*a+0.006*t.cue(exhale),0.012,hang=0)

func acting(role:Performer,t:Tick,w:WalkBeat):ActingPose =
  let s=t.secondsAt
  let down=t.cue(study)
  let up=t.cue(signal)
  let relief=t.cue(exhale)
  let look=worldPoint(-0.30+0.65*down+0.99*t.cue(turnOut),-0.065-0.81*down+0.50*down*t.cue(liftOff)+0.23*up,1.54)
  var blink=0'f32
  for at in [1.89'f32,5.98,9.8,14.63,19.56,22.9]:
    blink+=beat(at-0.079,at,at+0.034,at+0.149,s)
  let face=expression().accent(blink,(closeL,1'f32),(closeR,1'f32)).accent(relief,(corners,0.39'f32),(narrowL,0.13'f32),(narrowR,0.13'f32))
  let note=shiftFocus(look,look,0).directLook(role,t,face,Reaction(breath:0.40+0.19*sin(1.67*s)),
    bank=0.052*down-0.03*relief,pitchOffset=0.037*sin(2*s)*relief)
  w.carryStep(note,builds[edrinVale])

proc keeperPerformance*(count=600):Walker =
  prepareActor(edrinVale,blocking=blocking,look=acting,
    motors=driveSettings(resistance=handLoad),frameCount=count)


proc lighthouseRig*(count=600):Walker = keeperPerformance(count).dressed(streetClothes)

# Stand surveyed from the free wrist at frame 145, before fitting sleeves.
const dock* = vec3(0.118286,1.110946,0.643817)
proc lightPosition*(rig:Walker,t:Tick):Vec3 =
  let palm=carrySphere(t.cue(closeHand)).sphereCenter(rig.actor.handAnchors(t))
  dock+(palm-dock)*ease(5.65,6.12,t.secondsAt)

func cameraAt*(t:Tick):Exposure =
  let f=t.secondsAt*24
  var k=0
  while k<edit.angles.high and f>=edit.cuts[k+1].float32:inc k
  let u=(f-edit.cuts[k].float32)/(edit.cuts[k+1]-edit.cuts[k]).float32
  let raised=t.cue(signal)
  template aim(eye,target:Vec3,glass:float32) =
    let e=eye
    let a=target
    result=composeShot(t,Point[World](e),Point[World](a))
    result.photograph(lens(glass,24,8),metres(length(e-a)))
  case edit.angles[k]
  of terrace:aim(vec3(3.13-0.69*u,1.29,3.52-0.42*u),vec3(-0.17,1.0,0.02),43)
  of decision:aim(vec3(0.94-0.28*u,1.56,1.32),vec3(0.032,1.56-0.04*u,0.055),73)
  of catchLight:aim(vec3(-0.62+0.17*u,1.29,1.05),dock+vec3(0,0.081*ease(6.21,6.83,t.secondsAt),0),63)
  of cradle:aim(vec3(-1.64+0.28*u,1.23+0.21*u,1.06),vec3(0,1.373+0.089*u,0.34),52)
  of across:aim(vec3(0.49+0.65*u,1.57,1.71),vec3(0.098,1.49,0.11),59)
  of sendLight:aim(vec3(1.95-0.21*u,1.39,0.23-0.54*u),vec3(0.13,1.38+0.21*raised,0.20),48)
  of answer:aim(vec3(0.04-0.21*u,1.53,-1.86-0.38*u),vec3(0.44,1.55,0.17),46)
  of home:aim(vec3(-0.65+0.47*u,1.54,1.58-0.12*u),vec3(0.09,1.552+0.018*u,0.106),54+22*u)

func gripAt*(t:Tick):float32=t.cue(closeHand)

func brightness*(t:Tick):float32 =
  let s=t.secondsAt
  (0.25*ease(5.65,6.65,s)+0.55*ease(7.2,8.6,s)+1.32*beat(13,15.02,16.13,17.81,s))*(0.94+0.06*sin(5*s))

when isMainModule:
  import std/[os,strutils]
  import ./signal_terrace
  import sculpt/denoise
  let args=commandLineParams()
  if args.len<3:quit "last_light folder width workers [frames ...]"
  createDir(args[0])
  let cfg=take(parseInt(args[1]),2,parseInt(args[2]))
  var selected:set[0..599]
  var count=0
  for i in 3..<args.len:
    let n=parseInt(args[i])
    if n notin 0..599:quit "Frame out of range"
    selected.incl(n)
    count=max(count,(n div 2+1)*2)
  let rig=lighthouseRig(if count==0:600 else:count)
  echo "Ready"
  proc shot(t:Tick):Exposure =
    let sun=rig.lightPosition(t)
    let strength=brightness(t)
    result=cameraAt(t)
    result.light.illuminate(sunlight(worldDirection(-0.79,0.39,0.49),vec3(4.4,2.73,1.65),degrees(6)),dusk,1)
    result.light.bloom=0.23
    result.light.film=fmAgXPunchy
    result.light.exposure=1.28
    result.art.terraceSet(dock,sun,strength)
    let site=root().child("vale",identity[Local,Local]())
    result.art.dressWalker(site,edrinVale,t,rig,grip=carrySphere(t.cue(closeHand)))
  for n in 0..<600:
    if selected!={} and n notin selected:continue
    let name=args[0]/align($n,4,'0')
    if fileExists(name & ".ppm") and getEnv("RESUME")=="1":continue
    let clean:LinearFinish=proc(image:var Image,g:Guides)=image.denoise(g)
    let frame=expose(shot,n,cfg,finish=clean,linearPath=if n in [0,145,365,450,599]:name & ".lin" else:"")
    frame.writeFrame(name & ".part")
    moveFile(name & ".part.ppm",name & ".ppm")
    echo name
