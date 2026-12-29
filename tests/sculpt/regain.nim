import std/math
import sculpt/recovery
import ../../examples/outskirts/[regain,steady,principals,passage]
from ../../examples/outskirts/ensemble import builds

static:
  doAssert not compiles(block:
    const bad=regroup(width=0.0))
  doAssert not compiles(block:
    const bad=walkOn(proper,3.0'f32))
  doAssert walkOn(loose)==walkOn(gait(loose))

func still(t:Tick):Vec3=vec3(0,0,0)
func mirror(t:Tick):Vec3=sideways(t)*(-1)
func again(t:Tick):Vec3=impulse(t)+impulse(Tick(int64(t)-144000))

proc verify(who:Player,pulse:PushTrack) =
  let style=styles[who]
  let build=builds[who]
  let (take,path)=resumeStudy(who)
  let reference=balanceStudy(who,articulated=true)
  let departure=path.departureTick
  doAssert int64(departure)>0
  let released=take.balanceAt(departure)
  doAssert released.regained and released.phase==braced and released.landings==2
  doAssert abs(released.soles[1][0]-released.soles[0][0]-0.18)<1e-6
  doAssert released.soles[0][2]==released.soles[1][2]
  let endf=take.balanceAt(stopTick)
  doAssert endf.phase==braced and endf.gap==0
  doAssert hypot(endf.state.velocity[0],endf.state.velocity[1])<0.002
  let replay=recoverArticulated(pulse,stopTick,style,build,close=regroup())
  let refined=recoverArticulated(pulse,stopTick,style,build,ticks=50,close=regroup())
  let fine=recoverArticulated(pulse,stopTick,style,build,ticks=25,close=regroup())
  for rig in [refined,fine]:
    let pose=rig.balanceAt(stopTick)
    doAssert pose.regained and pose.landings==2 and pose.phase==braced
    for i in 0..1:doAssert length(pose.soles[i]-endf.soles[i])<0.004
  func intent(t:Tick):WalkBeat=path.continuedBeat(t)
  doAssert intent(departure)==take.recoveryBeat(style,departure)
  let motors=driveSkeleton(style,build,intent,stopTick,take.recoveryMotors)
  var prev=motors.drivenBeat(Tick(0))
  var air:array[2,bool]
  var pivot:array[2,array[2,Vec3]]
  var first= -1
  var strikes:seq[int]
  var drift,peak,peakLeg,penetration:float32
  var minimum=Inf
  for k in 0..durationFrames*20:
    let t=Tick(k*100)
    let f=take.balanceAt(t)
    doAssert f==replay.balanceAt(t)
    if f.landings==0:doAssert f==reference.balanceAt(t)
    if f.closing and f.phase==stepping:doAssert f.foot==0
    let w=motors.drivenBeat(t)
    let m=motors.motorFrame(t)
    minimum=min(minimum,m.normal[0]+m.normal[1])
    doAssert not m.reachStop
    peak=max(peak,length(prev.gait.pelvis-w.gait.pelvis))
    for i,l in w.gait.legs:
      let p=prev.gait.legs[i]
      peakLeg=max(peakLeg,length(l.ankle-p.ankle))
      doAssert abs(length(l.hip-l.knee)-style.thigh)<2e-6
      doAssert abs(length(l.knee-l.ankle)-style.shin)<2e-6
      for j,z in [-heelReach,toeReach]:
        let pt=apply(l.footMount(i==1),localPoint(0,-ankleHeight,z)).rawVec3
        let down=if j==0:l.heelDown else:l.toeDown
        let before=if j==0:p.heelDown else:p.toeDown
        if down:
          if k==0 or not before:pivot[i][j]=pt
          drift=max(drift,length(pt-pivot[i][j]))
          doAssert abs(pt[1])<2e-6
        penetration=max(penetration,-pt[1])
      let flying=not l.toeDown and not l.heelDown
      if flying:doAssert m.normal[i]==0
      if air[i] and not flying:
        if strikes.len==0:first=i
        else:doAssert strikes[^1]!=i
        strikes.add i
      air[i]=flying
    prev=w
  let advance=prev.gait.pelvis[2]-released.soles[0][2]
  echo who," departure ",int64(departure)/2000," strikes ",strikes," walk ",advance," m, contact drift ",drift,
    " m, min load ",minimum," N, pelvis and shoe peaks per tick ",peak," ",peakLeg
  doAssert strikes.len>=6 and first==1 and advance>1.8
  doAssert minimum>0 and peak<0.004 and peakLeg<0.014
  doAssert drift<2e-6 and penetration<2e-6
  let middle=intent(Tick(164150))
  discard intent(Tick(300))
  doAssert middle==intent(Tick(164150))

verify(edrinVale,impulse)
verify(corinDace,sideways)
verify(avenSolt,backward)
let side=recoverArticulated(mirror,stopTick,styles[corinDace],builds[corinDace],close=regroup())
let l=side.balanceAt(stopTick)
doAssert l.regained and l.foot==1 and l.soles[1][0]<0
for pulse in [PushTrack(still),PushTrack(impulse)]:
  let b=recoverArticulated(pulse,stopTick,styles[edrinVale],builds[edrinVale],balanceRules(maxSteps=0),close=regroup())
  doAssert int64(b.continueFrom(styles[edrinVale],walkOn(proper)).departureTick)<0
  doAssert b.balanceAt(b.lastBalanceTick).landings==0
let repeated=recoverArticulated(again,stopTick,styles[edrinVale],builds[edrinVale],close=regroup())
var rejected=false
try:discard repeated.continueFrom(styles[edrinVale],walkOn(proper))
except ValueError:rejected=true
doAssert rejected
echo "PASS mirror, no shove, loss, repeat, refinement, anchors and replay"
