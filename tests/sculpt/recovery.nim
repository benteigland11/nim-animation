import std/math
import sculpt/recovery
import ../../examples/outskirts/[steady,principals,passage]
from ../../examples/outskirts/ensemble import builds

static:
  doAssert not compiles(block:
    const invalid=balanceRules(mass=0))
  doAssert not compiles(block:
    const invalid=pushPulse(Tick(5),Tick(1),Tick(2),Tick(3),vec3(0,0,24)))
  doAssert not compiles(block:
    const invalid=shoveScore Tick(2):
      push Tick(0),Tick(1),Tick(2),Tick(4),vec3(0,1,0))
  doAssert not compiles(block:
    const invalid=shoveScore Tick(2):
      move Tick(0),Tick(1),Tick(2),Tick(4),vec3(1,0,0))
  let both=shoveScore Tick(2):
    push Tick(0),Tick(1),Tick(2),Tick(4),vec3(10,0,1)
    push Tick(0),Tick(1),Tick(2),Tick(4),vec3(-10,0,2)
  doAssert both==vec3(0,0,3)

const stop=Tick(192000)
func none(t:Tick):Vec3=vec3(0,0,0)
func mild(t:Tick):Vec3=impulse(t)*0.3
func mirror(t:Tick):Vec3=sideways(t)*(-1)
func excessive(t:Tick):Vec3=impulse(t)*4
func twice(t:Tick):Vec3=impulse(t)+impulse(Tick(int64(t)-72000))
func reverse(t:Tick):Vec3=impulse(t)-impulse(Tick(int64(t)-72000))*1.2
func speed(s:BalanceSample):float64=hypot(s.state.velocity[0],s.state.velocity[1])
func endState(b:BalanceTake):BalanceSample=b.balanceAt(b.lastBalanceTick)

let still=recoverBalance(none,stop)
let small=recoverBalance(mild,stop)
let live=balanceStudy(edrinVale)
let fixed=balanceStudy(edrinVale,true)
let flat=recoverBalance(impulse,stop,balanceRules(counterbalance=0))
let heavy=recoverBalance(impulse,stop,balanceRules(mass=130))
let repeated=recoverBalance(twice,stop)
let reversed=recoverBalance(reverse,stop)
let half=recoverBalance(impulse,stop,ticks=50)
let fine=recoverBalance(impulse,stop,ticks=25)
let same=recoverBalance(impulse,stop)
let left=balanceStudy(corinDace)
let right=recoverBalance(mirror,stop)
let rear=balanceStudy(avenSolt)
echo "Forward, half, quarter, no counterbalance, repeated"
for take in [live,half,fine,flat,repeated,reversed]:
  let f=take.endState
  echo f.phase," ",f.landings," ",f.soles," speed ",f.speed
doAssert still.endState.speed==0 and still.endState.state.position==[0.0,0.0]
doAssert small.endState.landings==0 and small.endState.speed<0.001
doAssert fixed.endState.phase==lost and fixed.endState.landings==0
doAssert recoverBalance(excessive,stop).endState.phase==lost
doAssert heavy.endState.landings==0
doAssert repeated.endState.landings==1 and repeated.endState.phase==braced
doAssert reversed.endState.landings>=2 and reversed.endState.phase==braced
doAssert abs(live.endState.target[1]-half.endState.target[1])<0.01
doAssert abs(half.endState.target[1]-fine.endState.target[1])<0.005
doAssert flat.endState.target[1]>live.endState.target[1]+0.01
doAssert rear.endState.target[1]<0 and right.endState.foot==0 and left.endState.foot==1
echo "PASS force response, heavy and mild controls, loss at ",int64(fixed.lastBalanceTick)/48000," s"
var impulseNs=0.0
for k in 0..1920:
  let t=Tick(k*100)
  let x=live.balanceAt(t)
  let a=left.balanceAt(t)
  let b=right.balanceAt(t)
  doAssert a.phase==b.phase
  doAssert abs(a.state.position[0]+b.state.position[0])<1e-6
  doAssert abs(a.leftShare+b.leftShare-1)<1e-6
  doAssert x==same.balanceAt(t)
  doAssert impulse(t)==forceAt(pushPulse(Tick(24000),Tick(26000),Tick(30000),Tick(32000),vec3(0,0,460)),t)
  impulseNs+=x.force[1]/480
  if k<=240:doAssert x==still.balanceAt(t)
  if k<270:doAssert x==fixed.balanceAt(t)
doAssert abs(impulseNs-57.5)<0.001
echo "PASS mirrored response, replay and integrated impulse ",impulseNs," Ns"

proc exercise(who:Player,take:BalanceTake) =
  let style=styles[who]
  func intent(t:Tick):WalkBeat=take.recoveryBeat(style,t)
  let rig=driveSkeleton(style,builds[who],intent,stop,take.recoveryMotors)
  var previous=take.balanceAt(Tick(0))
  var peak,arm,slip:float32
  var low=Inf
  var steps=0
  for n in 0..1920:
    let t=Tick(100*n)
    let f=take.balanceAt(t)
    let w=rig.drivenBeat(t)
    let m=rig.motorFrame(t)
    low=min(low,m.normal[0]+m.normal[1])
    let expected=f.supportPoint(f.pressure,f.leftShare,f.leftShare)
    doAssert abs(expected.point[0]-f.pressure[0])+abs(expected.point[1]-f.pressure[1])<2e-7
    for i,leg in w.gait.legs:
      let shoe=f.soles[i]
      let mounted=apply(leg.footMount(i==1),localPoint(0,-ankleHeight,0))
      doAssert abs(mounted.x-shoe[0])+abs(mounted.z-shoe[2])<1e-7
      if shoe[1]==0 and previous.soles[i][1]==0:
        slip=max(slip,length(shoe-previous.soles[i]))
      if shoe[1]==0 and previous.soles[i][1]>0:inc steps
      if shoe[1]>0:doAssert m.normal[i]==0 and leg.support==0
      for z in [-heelReach,toeReach]:
        let point=apply(leg.footMount(i==1),localPoint(0,-ankleHeight,z))
        doAssert abs(point.y-shoe[1])<2e-6
      doAssert abs(length(leg.hip-leg.knee)-style.thigh)<2e-6
      doAssert abs(length(leg.knee-leg.ankle)-style.shin)<2e-6
      peak=max(peak,shoe[1])
      arm=max(arm,abs(w.stance.arms[i].swing+0.12)+w.stance.arms[i].outward)
    previous=f
  echo who," swing height ",peak," m, slip ",slip," m, minimum support ",low," N, end speed ",previous.speed
  doAssert previous.phase==braced and steps==1 and previous.gap<1e-8
  doAssert slip==0 and peak>0.07 and arm>0.25 and previous.speed<0.02
  let middle=take.balanceAt(Tick(38955))
  let projected=pendulum(0.94).capture(middle.state)
  for i in 0..1:doAssert abs(projected[i]-middle.capture[i])<1e-10
  let p=middle.supportPoint(projected).point
  doAssert abs(hypot(projected[0]-p[0],projected[1]-p[1])-middle.gap)<1e-10
  discard take.balanceAt(Tick(10))
  doAssert middle==take.balanceAt(Tick(38955))

exercise(edrinVale,live)
exercise(corinDace,left)
exercise(avenSolt,rear)
