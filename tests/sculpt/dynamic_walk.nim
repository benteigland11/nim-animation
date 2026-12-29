import std/math
import sculpt/recovery
import ../../examples/outskirts/[principals,passage,steady,regain,crossing]
from ../../examples/outskirts/ensemble import builds

static:
  doAssert walkingIntent(loose,cycle=measuredStep)==walkingIntent(loose)
  doAssert not compiles(block:
    const invalid=walkingIntent(loose,cycle=StepCycle()))
  doAssert not compiles(block:
    const openCycle=stepCycle([44.0,46,44,40,36,34,32,32,31,36,48]))
  doAssert not compiles(block:
    const invalid=stepCycle([44.0,46,44,40,36,34,32,32,31,36,44],toe=0.7,fold=0.6))
  const shortStep=stepForSpan(0.40,0.86)
  doAssert shortStep!=measuredStep
  doAssert shortStep==stepForSpan(0.20,0.43)
  doAssert stepForSpan(0.60,0.86)==measuredStep
  doAssert not compiles(block:
    const invalid=stepForSpan(0.40,0))
  doAssert crossHall==walkingIntent(gait(loose),afterRecovery=true)
  doAssert not compiles(block:
    const bad=walkingIntent(proper,period=0.0))
  doAssert not compiles(block:
    const bad=walkingIntent(loose,speed=1.22,period=0.62))
  doAssert not compiles(block:
    const bad=walkingIntent(slouchy,width=0.01))

func still(t:Tick):Vec3=default(Vec3)
func excessive(t:Tick):Vec3 =
  shoveScore t:
    push Tick(48000),Tick(49000),Tick(60000),Tick(61000),vec3(3000,0,0)

type Landing=tuple[k:int,foot:int,p:Vec3]

proc check(take:BalanceTake):seq[Landing] =
  let style=styles[edrinVale]
  func intent(t:Tick):WalkBeat=take.recoveryBeat(style,t)
  let rig=driveSkeleton(style,builds[edrinVale],intent,stopTick,take.recoveryMotors)
  doAssert int64(take.lastBalanceTick)==int64(stopTick)
  var pivot:array[2,array[2,Vec3]]
  var held:array[2,array[2,bool]]
  var maxDrift,peak:float32
  var closure,high:float64
  var low=Inf
  var prev=rig.drivenBeat(Tick(0))
  for k in 0..durationFrames*20:
    let t=Tick(k*100)
    let f=take.balanceAt(t)
    let w=rig.drivenBeat(t)
    let m=rig.motorFrame(t)
    doAssert f.phase!=lost and not m.reachStop
    doAssert f.normal==m.normal
    if f.walking:
      let load=m.normal[0]+m.normal[1]
      high=max(high,load)
      low=min(low,load)
      let c=f.momentum.centre
      closure=max(closure,hypot(c[0]-f.state.position[0],c[2]-f.state.position[1]))
      if f.steps>result.len:
        doAssert f.phase==accepting and f.steps==result.len+1
        let i=1-f.foot
        if result.len>0:doAssert result[^1].foot!=i
        result.add (k,i,f.soles[i])
    peak=max(peak,length(w.gait.pelvis-prev.gait.pelvis))
    for i,leg in w.gait.legs:
      if not leg.heelDown and not leg.toeDown:doAssert m.normal[i]==0
      for j,z in [-heelReach,toeReach]:
        let point=apply(leg.footMount(i==1),localPoint(0,-ankleHeight,z)).rawVec3
        doAssert point[1] >= -2e-6
        let contact=if j==0:leg.heelDown else:leg.toeDown
        if contact:
          doAssert abs(point[1])<2e-6
          if not held[i][j]:pivot[i][j]=point
          maxDrift=max(maxDrift,length(pivot[i][j]-point))
        held[i][j]=contact
    prev=w
  echo "Landings ",result
  echo "Peak drift ",maxDrift," m, mass residual ",closure," m, hip change ",peak," m, vertical force ",low," .. ",high," N"
  doAssert maxDrift<2e-6 and closure<1e-5 and peak<0.004
  doAssert result.len>=6 and low>0 and high<1600

let control=crossing(false)
let pushed=crossing(true)
let repeat=crossing(true)
let prior=recoverArticulated(impulse,stopTick,styles[edrinVale],builds[edrinVale],close=regroup())
let a=check(control)
let b=check(pushed)
doAssert a[0..1]==b[0..1]
doAssert a[2].p[2]-b[2].p[2]>0.10 and b[2].p[0]-a[2].p[0]>0.03
doAssert b[2].k-a[2].k>10
for k in 0..durationFrames*20:
  let t=Tick(k*100)
  let f=pushed.balanceAt(t)
  doAssert f==repeat.balanceAt(t)
  if not f.walking:doAssert f==prior.balanceAt(t)
  if k<=1760:doAssert f==control.balanceAt(t)
# Assert the full-strength shove lands during swing. The ramp starts during transfer.
doAssert pushed.balanceAt(Tick(178000)).phase==stepping

for ticks in [50,25]:
  let fine=crossing(true,ticks=ticks)
  var n=0
  var delta=0'f32
  for k in 0..int(int64(stopTick) div ticks):
    let f=fine.balanceAt(Tick(k*ticks))
    doAssert f.phase!=lost
    if f.steps>n:
      doAssert n<b.len and 1-f.foot==b[n].foot
      doAssert abs(k*ticks-b[n].k*100)<700
      delta=max(delta,length(f.soles[1-f.foot]-b[n].p))
      inc n
  echo "Refinement ",ticks," ticks, maximum landing delta ",delta," m"
  doAssert n==b.len and delta<0.022

# Same intent, different recruitment. Exercise the unassisted launch separately.
let weaker=crossing(false,reducedDrive)
for k in 0..durationFrames*20:
  let t=Tick(100*k)
  if control.balanceAt(t).walking:break
  doAssert weaker.balanceAt(t)==control.balanceAt(t)
discard check(weaker)
doAssert weaker.balanceAt(stopTick).steps==a.len
doAssert abs(weaker.balanceAt(stopTick).soles[0][2]-control.balanceAt(stopTick).soles[0][2])>0.01
for who in Player:
  var distance=0.0
  for speed in [0.75,1.0,1.09]:
    let take=dynamicWalk(still,stopTick,styles[who],builds[who],walkingIntent(gait(proper),speed))
    let f=take.balanceAt(stopTick)
    doAssert f.phase!=lost and f.steps>=9 and f.state.position[1]>distance
    distance=f.state.position[1]
    echo who," target ",speed," m/s, ",f.steps," contacts, ",distance," m"
let loss=dynamicWalk(excessive,stopTick,styles[edrinVale],builds[edrinVale],walkingIntent(proper))
doAssert loss.balanceAt(stopTick).phase==lost and int64(loss.lastBalanceTick)<int64(stopTick)
echo "PASS causal placement, feedback, replay, contact, cast, refinement and loss"

# Check individual windows of two right and left strides on all fittings.
# Use the same projected angles as the raw CMU measurements. Phase 0 is
# right foot contact, 0.5 the opposite heel and 0.74 peak knee flexion.
proc checkStrides(who:Player) =
  let style=styles[who]
  let take=dynamicWalk(still,stopTick,style,builds[who],walkingIntent(manners[who]))
  func target(t:Tick):WalkBeat=take.recoveryBeat(style,t)
  let drive=driveSkeleton(style,builds[who],target,stopTick,take.recoveryMotors)
  var extension,fold,phaseOfPeak:array[2,array[2,float32]]
  var low=1'f32
  var high=0'f32
  for k in 0..durationFrames*20:
    let t=Tick(k*100)
    let f=take.balanceAt(t)
    doAssert f.phase!=lost and not drive.motorFrame(t).reachStop
    let pose=drive.drivenBeat(t)
    let u=f.stridePhase-2
    if u<0 or u>=2:continue
    let pass=int(u)
    low=min(low,pose.gait.pelvis[1])
    high=max(high,pose.gait.pelvis[1])
    for i,l in pose.gait.legs:
      let side=u-0.5*i.float64
      let phase=(side-floor(side)).float32
      let a=l.knee-l.hip
      let b=l.ankle-l.knee
      let thigh=radToDeg(arctan2(a[2],-a[1]))
      let knee=thigh-radToDeg(arctan2(b[2],-b[1]))
      if phase in 0.45'f32..0.60'f32:
        extension[pass][i]=min(extension[pass][i],thigh)
      if knee>fold[pass][i]:
        phaseOfPeak[pass][i]=phase
        fold[pass][i]=knee
  echo who," pelvis excursion mm ",1000*(high-low)," extension ",extension," knee ",fold
  doAssert high-low in 0.016'f32..0.045'f32
  for pass in 0..1:
    for side in 0..1:
      doAssert extension[pass][side] in -24'f32.. -9'f32
      doAssert fold[pass][side] in 65'f32..80'f32
      doAssert phaseOfPeak[pass][side] in 0.68'f32..0.79'f32
for who in Player:checkStrides(who)
