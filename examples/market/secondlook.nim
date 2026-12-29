## Second look. The eyes check the empty hand before the head follows.
import sculpt/[subtext,tailoring,snatch]
import performance_score_lib
import ../outskirts/principals
import ./witness

type Beat = enum catchBreath,stretchArm,pullBack,squeeze,checkPalm,dipChin,
                 findAgain,dropShoulder,smileBack
# Physical 48 kHz ticks. The editor plays each thousand ticks as one frame.
const score = performance(Player,Beat,108000):
  mark wind, 29500
  after reachOut, wind, 3700
  after slip, reachOut, 13700
  after wince, slip, 3600
  after check, wince, 2400
  after dip, check, 1400
  after lift, dip, 7600
  after exhale, lift, 1800
  after laugh, exhale, 5500
  drive corinDace, catchBreath, wind, 9800, 4900, 9700, 1, exclusive
  drive corinDace, stretchArm, reachOut, 10200, 3000, 11500, 1, exclusive
  drive corinDace, pullBack, slip, 5800, 1300, 9700, 1, exclusive
  drive corinDace, squeeze, wince, 2430, 1140, 3960, 1, exclusive
  drive corinDace, checkPalm, check, 3950, 2190, 10100, 1, exclusive
  drive corinDace, dipChin, dip, 5400, 800, 9800, 0.86, exclusive
  drive corinDace, findAgain, lift, 9100, 2100, 11600, 1, exclusive
  drive corinDace, dropShoulder, exhale, 9100, 7100, 16900, 1, exclusive
  drive corinDace, smileBack, laugh, 12600, 6800, 16100, 1, exclusive

func secondStance*(t:Tick):Stance =
  let w=score.sampleAt(corinDace,int(t))
  stance(t)
    .bodyAccent(w[stretchArm],Stance(shoulders:[shoulderPose(0.174,0.18),shoulderPose(-0.04,-0.066)]))
    .bodyAccent(w[pullBack],Stance(shoulders:[shoulderPose(0.035,-0.049),shoulderPose(0.124,0.084)]))
    .bodyAccent(w[dropShoulder],Stance(shoulders:[shoulderPose(-0.084,-0.073),shoulderPose(-0.064,0)]))

func secondLook(focus:FocusChange,role:Performer,t:Tick,response:Reaction,lean:float32):ActingPose =
  let w=score.sampleAt(corinDace,int(t))
  let surprise=w[catchBreath]
  let flinch=w[pullBack]
  let dip=w[dipChin]
  let lift=w[findAgain]
  let laugh=w[smileBack]
  let face=expression(blink=w[squeeze],jaw=0.225*surprise+0.115*lift+0.106*laugh,
      press=0.42*dip,smile=0.61*laugh,inhale=0.49*surprise)
    .accent(surprise,(wideL,0.62'f32),(wideR,0.48'f32),(outerL,0.66'f32),
      (browR,0.64'f32),(innerL,0.37'f32),(roundLips,0.27'f32),(lowerLipDown,0.105'f32))
    .accent(w[stretchArm],(neckTension,0.39'f32),(innerR,0.42'f32),(lipRollOut,0.13'f32))
    .accent(flinch,(downL,0.87'f32),(downR,0.71'f32),(wrinkleR,0.42'f32),
      (wrinkleL,0.27'f32),(upperLipUp,0.21'f32),(seal,0.17'f32),(narrowR,0.33'f32))
    .accent(dip,(innerL,0.31'f32),(outerR,0.53'f32),(protrude,0.24'f32),(pinchNose,0.21'f32))
    .accent(lift,(outerR,0.75'f32),(wideL,0.34'f32),(innerR,0.31'f32),(lipsApart,0.15'f32))
    .accent(laugh,(narrowR,0.36'f32),(narrowL,0.51'f32),(retract,0.15'f32),(wrinkleL,0.12'f32))
  # Look at the actual cupped hand in the same space as the cloth sightline.
  let hand=apply(catchAttempt(t).hand,localPoint(0,0.095,0.027))
  let a=focus.directLook(role,t,face,response,lean=lean)
  let palm=Point[World](apply(a.body.collar,hand).rawVec3)
  let eye=focus.divert(palm,w[checkPalm],dip)
  result=eye.directLook(role,t,face,response,lean=lean,
    bank= -0.122*surprise+0.092*flinch-0.069*dip+0.117*laugh,
    pitchOffset= -0.043*surprise+0.086*flinch+0.017*dip-0.087*lift-0.031*laugh,
    yawOffset= -0.063*surprise+0.053*flinch+0.084*laugh)
  result=result.mouthCorners(0.74*laugh-0.28*surprise-0.33*dip,0.38*laugh-0.31*flinch)

proc secondTake*(marks:Marks,edge=false):Witness =
  if edge:return castWitness(marks,true,secondLook,secondStance,intercept,edgeCue,chaseHem)
  castWitness(marks,true,secondLook,secondStance)

# Aim beyond the near fold. The centre line keeps moving while the elbow
# straightens. A short lead puts the hand in front of its lateral travel.
const
  leadTicks* = 1650
  taking=snatchCue(0.64,0.855,0.924,1.078,1.11,1.824)
func drive(t:Tick):float32=beat(0.751,0.941,0.975,1.222,t.secondsAt)
func stretchStance*(t:Tick):Stance =
  secondStance(t).bodyAccent(drive(t),Stance(turn:0.37,incline:0.135,bank: -0.045,
    shoulders:[shoulderPose(0.205,0.206),shoulderPose(-0.092,-0.19)]))

func carry(t:Tick):Vec3 =
  # Follow the lateral flight as the loose end rolls underneath.
  vec3(0.092,-0.025,-0.029)*beat(0.858,0.988,1.01,1.16,t.secondsAt)

func stretchLook*(focus:FocusChange,role:Performer,t:Tick,response:Reaction,lean:float32):ActingPose =
  result=secondLook(focus,role,t,response,lean)
  let w=drive(t)
  let shift=translation[Local,Local](vec3(-0.094*w,-0.025*w,0.150*w)+carry(t))
  result.body.collar=shift*result.body.collar
  result.body.head=shift*result.body.head

func leadOffset*(marks:Marks,role:Performer,t:Tick):Vec3 =
  let s=t.secondsAt
  let w=beat(0.756,0.931,0.982,1.164,s)
  if w==0:return
  let collar=marks.look(role,t,true,stretchLook,stretchStance).body.collar
  let ahead=marks.aim(Tick(int64(t)+leadTicks))+carry(t)
  let mark=apply(inverse(collar).value,Point[Local](ahead)).rawVec3
  let wrist=apply(attempt(t).hand,localPoint(0,-0.017,0)).rawVec3
  let full=stretchStance(t).reachToward(witnessBuild,mark,0.987)
  result=(full-wrist)*w

func leadHand*(marks:Marks,role:Performer,t:Tick):tuple[hand:Pose,pole:Point[Local]] =
  let w=beat(0.68,0.912,0.973,1.173,t.secondsAt)
  result=catchAttempt(t)
  let at=apply(result.hand,localPoint(0,-0.017,0)).rawVec3+marks.leadOffset(role,t)
  let rot=result.hand*moveBy(0,-0.017,0)
  result.hand=translation[Local,Local](at)*yaw(radians(-0.31*w))*pitch(radians(0.48*w))*
    translation[Local,Local]( -rot.translationPart)*rot*yaw(radians(0.67*w))*moveBy(0,0.017,0)
  result.pole=localPoint(result.pole.x-0.065*w,result.pole.y,result.pole.z)

proc leadTake*(marks:Marks):Witness =
  let role=castList[corinDace].role
  func offset(t:Tick):Vec3=marks.leadOffset(role,t)
  func track(t:Tick):tuple[hand:Pose,pole:Point[Local]]=marks.leadHand(role,t)
  castWitness(marks,true,stretchLook,stretchStance,track,taking,offset)
