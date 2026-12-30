## One offered hand, seen from both sides of Eden's path.
import std/math
from std/os import getEnv
from sculpt/voicetake import openVoice, cue, puffs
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

proc meadowChuckle*(path:string):Laughter =
  ## The same isolated track goes to the mixer. Leave silent blocking
  ## available for scouts that have no soundtrack on disk.
  if path.len==0:return littleChuckle
  let voice=openVoice(path).cue(start,1)
  chuckle([voice].puffs(least=0.18,strength=0.48))

func invitationBeat*(t:Tick,quiet=false,soft:Laughter=littleChuckle):WalkBeat =
  let s=t.int64.float32/48000
  let anticipation=beat(2.35,3.39,4.62,5.83,s)
  let offer=beat(3.05,4.14,4.73,5.89,s)
  let follow=ease(3.53,5.41,s)
  let echo=sin((s-2.86)*7.54)*beat(2.2,3.0,4.99,5.83,s)
  let laugh=(if quiet:soft else:chuckles).laughAt(t)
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

proc watchDance*(steps:RoundDance,last:Tick,quiet=false,daylight=false,summer=false):Fitting =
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
  const swept=groom:
    cut chinBob
    lengthMm 153
    sweepBack 0.81
    part left
    texture looseWaves
    highlights chestnut
    layers 0.75
    clumping 0.9
    flyaways 0.045
    frizz 0.11
    seed 902
  const lead=faceDesign(
    shape=FaceShape(jaw:0.57,chin:0.42,cleft:0.26,angular:0.31,cheekbones:0.63,hollow:0.30,
      noseWidth: -0.38,noseDepth:0.32,noseTip:0.09,brow:0.35,lip:0.62,lowerLip:0.44,underEye: -0.23,smileLines: -0.12,asymmetry:0.08),
    structure=FacialStructure(bridge: -0.18,fullness: -0.25,chinLength: -0.15,breadth: -0.18,aging: -0.19,
      mouthWidth:0.24,corners:0.21,noseLength: -0.21,earFlare: -0.3),
    iris=vec3(0.073,0.174,0.18),hair=vec3(0.065,0.032,0.019),
    tint=vec3(0.95,0.86,0.80),maturity=0.19,lidLift=[0.18'f32,0.18'f32],
    orbit=OrbitFit(heightMm: -0.45,depthMm: -1.45,lidBias: -0.12),
    tiltDeg=1.2,spacingMm=1.45,stubbleMm=0.61,
    brow=BrowStyle(thickness:1.46,archMm:0.75,heightMm: -2.98,tint:vec3(0.038,0.018,0.011)),
    pattern=SkinPattern(seed:836,freckles:0.11,weathering:0.015))
  let face=if summer:
    castFromAtlas(pairedAdultBasis,corinPigment,baseSkin,lead).withHair(swept,23000).withFaceDetail(2)
    else:castFromAtlas(pairedAdultBasis,corinPigment,baseSkin,design).withHair(waves,16500).withFaceDetail(2)
  var actor=walkingModel(face,guestForm,vec3(0.55,0.302,0.216))
  if daylight:
    const sunSkin=DermisProfile(pigment:1.09,vessels:1.10,relief:1.04,oil:0.86,depth:1.08)
    actor=actor.withSkinProfile(sunSkin)
  let soft=if quiet:meadowChuckle(getEnv("MEADOW_CHUCKLE")) else:littleChuckle
  func watch(t:Tick,w:WalkBeat):ActingPose =
    let s=t.int64.float32/48000
    let laugh=(if quiet:soft else:chuckles).laughAt(t)
    let delight=beat(5.52,6.06,7.24,8.27,s)
    let smile=0.18+0.62*ease(1.78,3.32,s)+0.17*delight-0.13*ease(8.0,9.89,s)
    let warmth=if summer:0.87*smile else:smile
    let f=expression(smile=warmth,narrow=0.12*warmth,
      blink=blinkAt(s,1.82,0.145)+blinkAt(s,4.94,0.13)+blinkAt(s,6.16,0.23)+blinkAt(s,8.48,0.15),
      jaw=0.055*smile+(if quiet:0.035 else:0.47)*laugh.jaw).laughing(laugh)
    func sight(at:Tick):Point[World] =
      let now=at.int64.float32/48000
      let c=steps.centreAt(Tick(clamp(at.int64,144000'i64,410000'i64)))
      let p=apply(inverse(guestPlace()).value,Point[Local](c)).rawVec3-w.lift
      let follow=ease(1.12,3.12,now)
      let sweep=ease(8.98,10.2,now)
      worldPoint(-0.22*(1-follow)+p[0]*follow-0.55*sweep,
        0.09+(if summer:0.36 else:0.49)*follow-0.32*sweep,max(p[2],0.54'f32)+0.44*(1-follow))
    let mark=sight(t)
    let focus=shiftFocus(mark,mark,-1,follow=0.76).pursue(sight(Tick(t.int64-5400)))
    focus.directLook(actor.face.role,t,f,Reaction(breath:0.32+0.20*sin(2.3*s)+0.26*laugh.air),
      pitchOffset=0.09*laugh.bounce-(if summer:0.025 else:0.082)*delight+0.035*sin(s*2.5),bank=0.68*w.stance.bank+0.045*delight)
  func offer(t:Tick):WalkBeat=invitationBeat(t,quiet,soft)
  let walk=actor.performModel(offer,last,watch)
  walk.fitOutfit(fromRack("jersey/indigo/walnut/cream"))
