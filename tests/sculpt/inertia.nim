import std/math
import sculpt/recovery
import ../../examples/outskirts/[steady,principals,passage]
from ../../examples/outskirts/ensemble import builds

static:
  doAssert not compiles(block:
    const partial=massPlan:
      foot 0.12,0.5,0.12,0.04)
  doAssert not compiles(block:
    const repeated=massPlan:
      foot 0.12,0.5,0.12,0.04
      foot 0.12,0.5,0.12,0.04)
  doAssert not compiles(block:
    const bad=segmentMass(-0.3,0.5,0.1,0.2))
  doAssert not compiles(block:
    const bad=segmentMass(0.3,1.2,0.1,0.2))
  doAssert actorMass.checkedMass==actorMass

const stop=Tick(192000)
func quiet(t:Tick):Vec3=vec3(0,0,0)
func overload(t:Tick):Vec3=impulse(t)*4
func mirror(t:Tick):Vec3=sideways(t)*(-1)
func last(take:BalanceTake):BalanceSample=take.balanceAt(take.lastBalanceTick)
func travel(f:BalanceSample):float64=hypot(f.soles[1][0].float64-0.095,f.soles[1][2].float64)
const style=styles[edrinVale]
const build=builds[edrinVale]
let start=[vec3(-0.095,0,0),vec3(0.095,0,0)]
func assembly(s:Stance,soles:array[2,Vec3]):BodyCloud =
  style.plantedBeat(soles,s,0,0.035,pelvisMix=0.5,back=(soles[0][2]+soles[1][2])*0.5).massCloud(style,build,73)
let a=assembly(Stance(),start)
let neutral=centroidal(a,a,0.1)
doAssert abs(neutral.kg-73)<1e-10 and abs(neutral.centre[0])<1e-7
var arms,other,spine:Stance
arms.arms[1].swing=0.8
other.arms[0].swing=0.8
spine.incline=0.22
var raised=start
raised[1]=vec3(0.095,0.11,0.1)
let arm=centroidal(a,assembly(arms,start),0.1)
let armR=centroidal(a,assembly(other,start),0.1)
let back=centroidal(a,assembly(spine,start),0.1)
let leg=centroidal(a,assembly(Stance(),raised),0.1)
for q in [arm,back,leg]:
  echo "shift Z ",q.centre[2]-neutral.centre[2]," m, H ",q.angular," Ixx ",q.inertia[0][0]
  doAssert q.centre[2]>neutral.centre[2]+0.003 and abs(q.angular[0])>0.01
  doAssert abs(q.inertia[0][0]-neutral.inertia[0][0])>1e-5
doAssert abs(arm.angular[1]+armR.angular[1])<1e-6 and abs(arm.angular[1])>0.1
doAssert leg.centre[1]>neutral.centre[1]
let still=recoverArticulated(quiet,stop,style,build)
let live=balanceStudy(edrinVale,articulated=true)
let off=balanceStudy(edrinVale,articulated=true,feedback=false)
let again=recoverArticulated(impulse,stop,style,build)
let fixed=recoverArticulated(impulse,stop,style,build,balanceRules(maxSteps=0))
doAssert fixed.last.phase==lost and recoverArticulated(overload,stop,style,build).last.phase==lost
doAssert still.last.landings==0 and abs(still.last.state.position[1])<0.0001
var distal=actorMass
distal[MassRegion.hand]=segmentMass(0.018,0.48,0.08,0.04)
doAssert not compiles(block:
  const invalid=checkedMass(default(MassPlan)))
var rejected=false
try:discard distal.checkedMass
except ValueError:rejected=true
doAssert rejected
distal[MassRegion.trunk]=segmentMass(0.296,0.54,0.31,0.20)
let heavierHands=recoverArticulated(impulse,stop,style,build,plan=distal)
echo "forward step (m), feedback ",live.last.travel,", disconnected ",off.last.travel,", shifted mass ",heavierHands.last.travel
doAssert abs(live.last.travel-off.last.travel)>0.001
doAssert abs(live.last.travel-heavierHands.last.travel)>0.001
for k in 0..1920:
  let t=Tick(100*k)
  let f=live.balanceAt(t)
  doAssert f==again.balanceAt(t)
  if k<=240:doAssert f==still.balanceAt(t)
  doAssert off.balanceAt(t).pressure==off.balanceAt(t).pivot

proc verify(who:Player,pulse:PushTrack) =
  let s=styles[who]
  let b=builds[who]
  let take=balanceStudy(who,articulated=true)
  func request(t:Tick):WalkBeat=take.recoveryBeat(s,t)
  let rig=driveSkeleton(s,b,request,stop,take.recoveryMotors)
  var prev:BodyCloud
  var old:Spatial
  var peak,error,peakH:float64
  var lastFrame=take.balanceAt(Tick(0))
  for k in 0..1920:
    let t=Tick(k*100)
    let f=take.balanceAt(t)
    let m=rig.motorFrame(t)
    let w=rig.drivenBeat(t)
    let cloud=w.massCloud(s,b,73)
    if k==0:prev=cloud
    let q=centroidal(prev,cloud,1/480)
    doAssert q==f.momentum
    let c=q.centre
    error=max(error,hypot(c[0]-f.state.position[0],c[2]-f.state.position[1]))
    let contact=f.supportPoint(f.pressure,f.leftShare,f.leftShare)
    for j in 0..1:
      doAssert abs(contact.point[j]-f.pressure[j])<1e-7
      if f.soles[j][1]>0:doAssert m.normal[j]==0
      elif lastFrame.soles[j][1]==0:doAssert f.soles[j]==lastFrame.soles[j]
    doAssert m.normal[0]+m.normal[1]>0
    let h=q.angular
    doAssert abs((f.pivot[0]-f.pressure[0])*73*9.81/480+h[2]-old[2])<1e-9
    doAssert abs((f.pivot[1]-f.pressure[1])*73*9.81/480-h[0]+old[0])<1e-9
    peak=max(peak,hypot(f.pivot[0],f.pivot[1]))
    peakH=max(peakH,hypot(h[0],h[2]))
    old=h
    prev=cloud
    lastFrame=f
  let endf=take.last
  echo who," closure error ",error," m, peak horizontal H ",peakH,", peak pivot ",peak," m"
  doAssert error<1e-5 and peakH>1 and peak<0.8
  doAssert endf.phase==braced and endf.landings==1 and endf.gap==0
  doAssert hypot(endf.state.velocity[0],endf.state.velocity[1])<0.01
  for ticks in [50,25]:
    let refined=recoverArticulated(pulse,stop,s,b,ticks=ticks)
    echo 48000 div ticks," Hz step length ",refined.last.travel," m"
    doAssert refined.last.phase==braced and refined.last.landings==1
    doAssert length(refined.last.soles[1]-endf.soles[1])<0.004
verify(edrinVale,impulse)
verify(corinDace,sideways)
verify(avenSolt,backward)
let left=balanceStudy(corinDace,articulated=true)
let right=recoverArticulated(mirror,stop,styles[corinDace],builds[corinDace])
doAssert left.last.foot==1 and right.last.foot==0
doAssert abs(left.last.soles[1][0]+right.last.soles[0][0])<0.0002
echo "PASS articulated inertia, contact, replay, timing and directional response"
