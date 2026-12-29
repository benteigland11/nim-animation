## One offered hand, seen from both sides of Eden's path.
import std/math
import sculpt/[rounddance,bodyaction,laughter,fittedcast,casting]
import ./[adult,collection]
from ./principals import corinPigment

const
  guestForm* = measurements:
    build TorsoBuild.regular
    torso fittedTorso(TorsoBuild.regular,362,245,302,248,306,304,734,342).
      fitHips(232,578).fitNeck(382)
    standing (1643'f32,908'f32,493'f32)
    stride walkStyle(0.562,0.21,0.24,0.057)
  seat* = floorSeat(0.155,vec3(-0.12,0,0.43),vec3(0.06,0,0.49),[1.08'f32,0.64'f32])
  chuckles* = chuckle([(5.93'f32,0.22'f32,0.50'f32),(6.19'f32,0.23'f32,1'f32),
    (6.48'f32,0.19'f32,0.90'f32),(6.76'f32,0.18'f32,0.35'f32)])
  smallLaughAt* = Tick(283200)
  start=smallLaughAt.int64.float32/48000'f32
  littleChuckle=chuckle([(start+0.19'f32,0.175'f32,0.48'f32),(start+0.43'f32,0.17'f32,0.36'f32)])
  bearing= -1.67'f32
  seatX= -0.458'f32
  seatZ= -0.032'f32

func treeMark*(x,y,z:float32):Point[World] =
  worldPoint(seatX+x*cos(bearing)+z*sin(bearing),y,seatZ-x*sin(bearing)+z*cos(bearing))

func guestPlace*():Pose=moveBy(seatX,0,seatZ)*yaw(radians(bearing))

func invitationBeat*(t:Tick,quiet=false):WalkBeat =
  let s=t.int64.float32/48000
  let anticipation=beat(2.35,3.39,4.62,5.83,s)
  let offer=beat(3.05,4.14,4.73,5.89,s)
  let follow=ease(3.53,5.41,s)
  let echo=sin((s-2.86)*7.54)*beat(2.2,3.0,4.99,5.83,s)
  let laugh=(if quiet:littleChuckle else:chuckles).laughAt(t)
  let delight=beat(5.64,6.28,7.05,8.16,s)
  var pose=Stance(incline: -0.108+0.29*anticipation+0.05*echo+0.034*delight,
    turn: -0.17+0.34*follow-0.052*echo,bank:0.05*anticipation+0.053*echo-0.061*delight,
    rounding:0.061+0.075*delight,ribSway:0.007*sin(s*2.6)).laughing(laugh)
  let rest=vec3(0.25,-0.60,0.55)
  let yieldArm=beat(4.14,4.58,4.89,5.33,s)
  let goal=vec3(0.31-0.64*follow+0.27*yieldArm,
    0.259+0.107*echo-0.13*yieldArm,0.78-0.24*yieldArm)
  let right=rest*(1-offer)+goal*offer
  pose.arms[0]=guestForm.build.solveArmGoal(guestForm.style.grade,right,0.16)
  pose.arms[1]=guestForm.build.solveArmGoal(guestForm.style.grade,
    vec3(0.18,-0.45+0.057*echo,0.55),0.23)
  pose.shoulders[0]=shoulderPose(0.16*offer+0.105*laugh.bounce,0.18*offer).coupleShoulder(0.9)
  result=guestForm.style.seatedBeat(seat,pose)
  result.placement=guestPlace()*result.placement
  result.palmUp[0]=true
  result.greeting[0]=0.91*beat(3.31,4.08,4.91,5.57,s)
  result.wristWeight=0.67
  result.wristPitch[0]=0.14*echo-0.12*offer

proc watchDance*(steps:RoundDance,last:Tick,quiet=false):Fitting =
  const waves=groom:
    cut chinBob
    lengthMm 168
    sweepBack 0.84
    part left
    texture looseWaves
    highlights honey
    layers 0.62
    clumping 0.74
    flyaways 0.028
    frizz 0.15
    seed 902
  const design=faceDesign(
    shape=FaceShape(jaw:0.35,chin:0.23,cleft:0.18,angular:0.14,cheekbones:0.29,
      noseWidth: -0.23,noseTip:0.11,lip:0.17,asymmetry:0.15),
    structure=FacialStructure(bridge:0.21,fullness:0.26,chinLength: -0.12,
      mouthWidth:0.37,corners:0.38,noseLength: -0.06),
    iris=vec3(0.068,0.124,0.152),hair=vec3(0.176,0.084,0.035),
    tint=vec3(0.92,0.91,0.90),maturity=0.17,lidLift=[0.13'f32,0.11'f32],
    brow=BrowStyle(thickness:1.13,archMm:1.3,heightMm: -1.1,tint:vec3(0.067,0.034,0.017)),
    pattern=SkinPattern(seed:836,freckles:0.13,weathering:0.03))
  let face=castFromAtlas(pairedAdultBasis,corinPigment,baseSkin,design).
    withHair(waves,16500).withFaceDetail(2)
  let actor=walkingModel(face,guestForm,vec3(0.55,0.302,0.216))
  func watch(t:Tick,w:WalkBeat):ActingPose =
    let s=t.int64.float32/48000
    let laugh=(if quiet:littleChuckle else:chuckles).laughAt(t)
    let delight=beat(5.52,6.06,7.24,8.27,s)
    let smile=0.18+0.62*ease(1.78,3.32,s)+0.17*delight-0.13*ease(8.0,9.89,s)
    let f=expression(smile=smile,narrow=0.12*smile,
      blink=blinkAt(s,1.82,0.145)+blinkAt(s,4.94,0.13)+blinkAt(s,6.16,0.23)+blinkAt(s,8.48,0.15),
      jaw=0.055*smile+(if quiet:0.035 else:0.47)*laugh.jaw).laughing(laugh)
    func sight(at:Tick):Point[World] =
      let now=at.int64.float32/48000
      let c=steps.centreAt(Tick(clamp(at.int64,144000'i64,410000'i64)))
      let p=apply(inverse(guestPlace()).value,Point[Local](c)).rawVec3-w.lift
      let follow=ease(1.12,3.12,now)
      let sweep=ease(8.98,10.2,now)
      worldPoint(-0.22*(1-follow)+p[0]*follow-0.55*sweep,
        0.09+0.49*follow-0.32*sweep,max(p[2],0.54'f32)+0.44*(1-follow))
    let mark=sight(t)
    let focus=shiftFocus(mark,mark,-1,follow=0.76).pursue(sight(Tick(t.int64-5400)))
    focus.directLook(actor.face.role,t,f,Reaction(breath:0.32+0.20*sin(2.3*s)+0.26*laugh.air),
      pitchOffset=0.09*laugh.bounce-0.082*delight+0.035*sin(s*2.5),bank=0.68*w.stance.bank+0.045*delight)
  func offer(t:Tick):WalkBeat=invitationBeat(t,quiet)
  let walk=actor.performModel(offer,last,watch)
  walk.fitOutfit(fromRack("jersey/indigo/walnut/cream"))
