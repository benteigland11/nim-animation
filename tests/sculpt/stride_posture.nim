import std/math
import sculpt/recovery
import ../../examples/outskirts/[principals,passage,regain,crossing,weight_shift]
from ../../examples/outskirts/ensemble import builds

static:
  doAssert not compiles(block:
    const bad=walkingIntent(loose,mobility=1.1))
  doAssert spanOnly==walkingIntent(gait(loose),afterRecovery=true,mobility=0)
  doAssert stridePosture(0)==stridePosture(1)
  doAssert stridePosture(-0.25)==stridePosture(0.75)

let h=0.0001
let a=stridePosture(-h)
let b=stridePosture(0)
let c=stridePosture(h)
doAssert abs((a.pelvisRoll-b.pelvisRoll)-(b.pelvisRoll-c.pelvisRoll))<1e-6
doAssert abs(radToDeg(b.pelvisYaw)-7.46764)<0.0001
doAssert abs(b.side+0.00653573)<1e-7
let shoulder=shoulderPose(0.08,-0.02)
doAssert shoulder.blendShoulder(shoulderPose(0,0),0)==shoulder

proc audit(disturbed:bool) =
  let style=styles[edrinVale]
  let build=builds[edrinVale]
  let control=crossing(disturbed,spanOnly)
  let take=crossing(disturbed)
  func target(t:Tick):WalkBeat=take.recoveryBeat(style,t)
  let rig=driveSkeleton(style,build,target,stopTick,take.recoveryMotors)
  var previous=0.0
  var count,passes:int
  var peakTurn,peakRoll,span,peakKnee:float32
  for k in 0..durationFrames*20:
    let t=Tick(k*100)
    let f=take.balanceAt(t)
    let old=control.balanceAt(t)
    doAssert old.phase!=lost
    if not f.walking:
      doAssert f==old
      continue
    doAssert f.phase!=lost and f.stridePhase>=previous
    if k>0 and take.balanceAt(Tick(k*100-100)).walking:
      doAssert f.stridePhase-previous<0.004
      let halfway=take.balanceAt(Tick(k*100-50))
      doAssert halfway.stridePhase in previous..f.stridePhase
    previous=f.stridePhase
    doAssert control.recoveryBeat(style,t).stance.pelvicBank==0
    if f.steps<2:continue
    let pose=rig.drivenBeat(t)
    let right=pose.stance.armJoints(build,style.grade,false)
    let left=pose.stance.armJoints(build,style.grade,true)
    let axis=left[0]-right[0]
    peakTurn=max(peakTurn,abs(radToDeg(arctan2(-axis[2],axis[0]))))
    peakRoll=max(peakRoll,abs(radToDeg(arctan2(axis[1],axis[0]))))
    span=max(span,abs(right[2][2]-left[2][2]))
    let sep=f.soles[1][2]-f.soles[0][2]
    if abs(sep)<0.01 and f.phase==stepping:
      let knee=if f.foot==1:kneeR else:kneeL
      peakKnee=max(peakKnee,radToDeg(rig.motorFrame(t).axes[knee].angle).float32)
      inc passes
    if abs(sep)>0.45:
      doAssert (right[2][2]-left[2][2])*sep>0
      inc count
  echo "Push ",disturbed,", socket yaw ",peakTurn,", roll ",peakRoll,
    ", wrist separation ",span," m, support knee at passing ",peakKnee," degrees"
  doAssert passes>4 and count>100
  # CMU 02_01 gives 28.6..31.5 degrees at the four ankle crossings.
  # Require flexion in that range with room for a corrective step.
  doAssert peakKnee in 26'f32..35'f32 and peakTurn in 0.5'f32..3'f32 and peakRoll in 1'f32..4'f32
  doAssert span>0.24
audit(false)
audit(true)
echo "PASS contact phase, captured posture, shoulder travel, arm opposition and stance extension"
