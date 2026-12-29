import std/math
import sculpt/recovery
import ../../examples/outskirts/[principals,passage,regain,arm_pass]
from ../../examples/outskirts/ensemble import builds

static:
  doAssert not compiles(block:
    const bad=walkingIntent(loose,armFollow=1.2))
  doAssert not compiles(block:
    const bad=walkingIntent(loose,armFollow= -0.01))
  doAssert not compiles(block:
    const bad=walkingIntent(loose,chain=swingChain(elbowDelay= -0.01)))
  doAssert not compiles(block:
    const bad=walkingIntent(loose,chain=swingChain(wristHz=0)))
  doAssert not compiles(block:
    const bad=swingChain(shoulderShare=1.1))
  doAssert walkingIntent(loose)==walkingIntent(gait(loose),armFollow=1.0)
  doAssert walkingIntent(loose,chain=swingChain(elbowDelay=0.05))!=walkingIntent(loose)
  doAssert swingSample(-0.25)==swingSample(0.75)
  doAssert swingSample(0.5,true)==swingSample(0)

  doAssert walkingIntent(loose,fitArms=false)==walkingIntent(gait(loose),fitArms=false)
  doAssert walkingIntent(loose,fitArms=false)!=walkingIntent(loose)

# Reconstruct the requested arc from the actual sleeve rig, independently
# of the inverse calculation. Use every actor and both sides of the seam.
for who in Player:
  let style=styles[who]
  let build=builds[who]
  let lengths=build.armLengths(style.grade)
  for i in 0..1:
    for k in 0..400:
      let sample=swingSample(k/400,i==1)
      var stance:Stance
      stance.arms[i]=style.fitSwing(build,sample)
      let q=stance.armJoints(build,style.grade,i==1)
      let a=q[1]-q[0]
      let b=q[2]-q[1]
      doAssert abs(length(a)-lengths[0])<1e-6 and abs(length(b)-lengths[1])<1e-6
      doAssert abs((a[2]+b[2])/(lengths[0]+lengths[1])-sample.forwardRatio)<1e-6
      doAssert abs(arctan2(b[2],-b[1])-arctan2(a[2],-a[1])-sample.elbow)<2e-6

static:
  doAssert not compiles(block:
    const bad=styles[edrinVale].fitSwing(builds[edrinVale],swingSample(0),1.3))

type Reading=object
  bend,curl,travelError,peakSpread,peakBend,sideStep:float64

proc audit(intent:WalkingIntent):array[2,Reading] =
  let who=edrinVale
  let style=styles[who]
  let build=builds[who]
  let take=armPass(who,intent)
  func target(t:Tick):WalkBeat=take.recoveryBeat(style,t)
  let rig=driveSkeleton(style,build,target,stopTick,take.recoveryMotors)
  for i in 0..1:
    let left=i==1
    var low,bottom=Inf
    var high,top= -Inf
    var err,prior:float64
    var lastX:float32
    for k in 0..<120*20:
      let t=Tick(k*100)
      let f=take.balanceAt(t)
      doAssert f.phase!=lost
      let beat=rig.drivenBeat(t)
      let curl=beat.walkingCurl(left).float64
      if k>0:doAssert abs(curl-prior)<0.03
      prior=curl
      if k<24*20:continue
      let q=beat.stance.armJoints(build,style.grade,left)
      let a=q[1]-q[0]
      let b=q[2]-q[1]
      if k mod 20==0:
        let x=q[2][0]-q[0][0]
        if k>24*20:result[i].sideStep=max(result[i].sideStep,abs(x-lastX).float64)
        lastX=x
      let bend=radToDeg(arctan2(b[2],-b[1])-arctan2(a[2],-a[1])).float64
      result[i].peakSpread=max(result[i].peakSpread,abs(radToDeg(arcsin(unit(a)[0])).float64))
      result[i].peakBend=max(result[i].peakBend,bend)
      let travel=(a[2]+b[2])/(length(a)+length(b))
      let sample=swingSample(f.stridePhase,left)
      err+=float64(travel-sample.forwardRatio)^2
      low=min(low,bend)
      high=max(high,bend)
      bottom=min(bottom,curl)
      top=max(top,curl)
    result[i].bend=high-low
    result[i].curl=top-bottom
    result[i].travelError=sqrt(err/(96*20))

let old=audit(walkingIntent(loose,armFollow=0.0))
let prior=audit(walkingIntent(loose,fitArms=false))
# Retain the calibration test for the original high-flexion take.
let now=audit(walkingIntent(loose,chain=SwingChain()))
let free=audit(walkingIntent(loose))
for i in 0..1:
  echo "Free swing ",i," ",free[i]
  doAssert free[i].peakBend in 30.0..46.0 and free[i].bend>18
  doAssert free[i].peakSpread<8.5 and free[i].travelError<0.03
  doAssert free[i].sideStep<0.008 and free[i].sideStep<0.6*now[i].sideStep
  echo "Side ",i," pendulum ",old[i]," prior ",prior[i]," fitted ",now[i]
  doAssert now[i].peakSpread<8.5 and now[i].peakSpread<prior[i].peakSpread-2
  doAssert now[i].peakBend>51 and now[i].peakBend>prior[i].peakBend+9
  doAssert now[i].bend>27 and now[i].bend>2*old[i].bend
  doAssert now[i].curl>1.95 and old[i].curl==0
  doAssert now[i].travelError<0.025 and now[i].travelError<old[i].travelError/3
echo "PASS periodic arm tracks, driven elbow excursion, wrist travel and continuous finger motion"

# A planted, one-sided gesture exercises the wrist without a gait phase.
block:
  let style=styles[edrinVale]
  let build=builds[edrinVale]
  const response=swingChain(wristHz=4.1)
  func gesture(t:Tick):WalkBeat =
    var pose:Stance
    pose.arms[1].swing=0.54*ease(0,18000,float32(int64(t)))
    result=styles[edrinVale].plantedBeat([vec3(-0.13,0,0),vec3(0.13,0,0)],pose)
    result.followThrough(response)
  let take=driveSkeleton(style,build,gesture,Tick(48000),driveSettings())
  let fine=driveSkeleton(style,build,gesture,Tick(48000),driveSettings(),ticks=50)
  var peak,spread,error:float32
  let sample=take.drivenBeat(Tick(12457))
  for i in 0..480:
    let t=Tick(i*100)
    let w=take.drivenBeat(t)
    let hands=fittedHands(build,style.grade,TorsoPose(stance:w.stance,collar:identity[Local,Local]()))
    let pose=w.swingingWrist(hands,true)
    var waving=w
    waving.greeting[1]=1
    doAssert waving.swingingWrist(hands,true)==hands.wristMount(true,0.2)
    doAssert length(apply(pose,localPoint(0,-0.022,0)).rawVec3-hands.wrist[1])<1e-6
    doAssert abs(w.wristPitch[1])<=0.321
    for digit in w.digitFollow[1]:doAssert digit in 0'f32..1'f32
    spread=max(spread,abs(w.digitFollow[1][1]-w.digitFollow[1][4]))
    peak=max(peak,abs(w.wristPitch[1]-w.wristPitch[0]))
    error=max(error,abs(w.wristPitch[1]-fine.drivenBeat(t).wristPitch[1]))
  doAssert take.drivenBeat(Tick(12457))==sample
  echo "Planted wrist differential ",peak," digit separation ",spread," half-step error ",error
  doAssert peak>0.04 and spread>0.005 and error<0.02
