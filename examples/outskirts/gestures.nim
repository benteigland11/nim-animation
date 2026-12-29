## Interruptions. A quick turn, a staggered shrug and an open stop signal.
import sculpt/[cinema,subtext,costume,fingerdrive]
import ./principals, ./ensemble, ./fitting
import performance_score_lib

const gestureFrames* = 72
type Beat = enum notice,lead,follow,answer,settle,blink
const score=performance(Player,Beat,gestureFrames*2000):
  mark sound, 12700
  after snap, sound, 3800
  after turnBody, snap, 4800
  after recover, turnBody, 63800
  drive edrinVale, notice, sound, 4600, 64400, 6300, 1, exclusive
  drive edrinVale, lead, snap, 16700, 51600, 31700, 1, exclusive
  drive edrinVale, follow, turnBody, 26200, 38500, 35700, 1, exclusive
  drive edrinVale, answer, turnBody, 9200, 1000, 13700, 1, exclusive
  drive edrinVale, blink, recover, 2900, 2000, 5100, 1, exclusive
  drive edrinVale, settle, recover, 34300, 600, 16500, 1, exclusive
  mark doubt, 16100
  after shrug, doubt, 9700
  after second, shrug, 7600
  after exhale, second, 36600
  drive corinDace, notice, doubt, 17400, 33500, 44100, 1, exclusive
  drive corinDace, lead, shrug, 14600, 17500, 27700, 1, exclusive
  drive corinDace, follow, second, 18200, 15400, 31600, 1, exclusive
  drive corinDace, answer, second, 23400, 9200, 27500, 1, exclusive
  drive corinDace, blink, exhale, 4100, 1900, 6300, 1, exclusive
  drive corinDace, settle, exhale, 29400, 800, 32400, 1, exclusive
  mark warning, 9800
  after lift, warning, 11000
  after insist, lift, 38600
  after lower, lift, 69500
  drive avenSolt, notice, warning, 12500, 55800, 29900, 1, exclusive
  drive avenSolt, lead, lift, 26700, 42800, 36000, 1, exclusive
  drive avenSolt, follow, warning, 27500, 45600, 34400, 1, exclusive
  drive avenSolt, answer, insist, 11100, 2200, 14500, 1, exclusive
  drive avenSolt, blink, lower, 3000, 1100, 5100, 1, exclusive
  drive avenSolt, settle, lower, 29200, 1400, 20200, 1, exclusive

func gestureStance*(who:Player,t:Tick):Stance =
  let w=score.sampleAt(who,int(int64(t)))
  case who
  of edrinVale:
    result=Stance(turn: -0.105,arms:[ArmPose(bend:0.09),ArmPose(swing:0.06,bend:0.12)])
    result=result.bodyAccent(w[follow],Stance(turn:0.412,bank: -0.072,incline:0.077,
      shoulders:[shoulderPose(0.076,0.14),shoulderPose(-0.022,-0.086)],
      arms:[ArmPose(swing:0.112,bend:0.166),ArmPose(swing: -0.139,outward:0.065)]))
    result=result.bodyAccent(w[answer],Stance(incline: -0.112,bank:0.047))
    result=result.bodyAccent(w[settle],Stance(turn: -0.08,incline:0.05))
  of corinDace:
    result=Stance(turn: -0.14,bank:0.021,arms:[ArmPose(bend:0.1),ArmPose(swing:0.1,bend:0.13)])
    result=result.bodyAccent(w[lead],Stance(bank: -0.054,
      shoulders:[shoulderPose(0.248,0.125),ShoulderPose()],
      arms:[ArmPose(swing:0.11,bend:0.27,outward:0.21),ArmPose()]))
    result=result.bodyAccent(w[follow],Stance(bank:0.039,incline: -0.069,
      shoulders:[ShoulderPose(),shoulderPose(0.184,0.112)],
      arms:[ArmPose(),ArmPose(swing:0.09,bend:0.12,outward:0.136)]))
    result=result.bodyAccent(w[settle],Stance(turn:0.18,bank:0.06,incline:0.098,
      shoulders:[shoulderPose(-0.056,0.029),shoulderPose(-0.032,0)]))
  of avenSolt:
    result=Stance(turn:0.092,arms:[ArmPose(),ArmPose(swing:0.1,bend:0.215)])
    result=result.bodyAccent(w[follow],Stance(turn:0.201,bank: -0.045,incline: -0.055,
      shoulders:[shoulderPose(0.104,0.158),shoulderPose(-0.046,-0.089)],
      arms:[ArmPose(swing:0.18),ArmPose(swing: -0.22,bend: -0.14)]))
    result=result.bodyAccent(w[answer],Stance(incline:0.119,bank:0.027))
    result=result.bodyAccent(w[settle],Stance(turn: -0.132,bank:0.046,incline:0.045))

func performanceAt(who:Player,role:Performer,t:Tick):ActingPose =
  let w=score.sampleAt(who,int(int64(t)))
  let face=default(Expression).accent(w[blink],(closeL,1'f32),(closeR,1'f32))
  let listen=worldPoint(-0.26,-0.04,1.38)
  case who
  of edrinVale:
    result=shiftFocus(listen,listen,0).directLook(role,t,
      face.accent(w[notice],(innerL,0.64'f32),(innerR,0.48'f32),(partLips,0.22'f32)),
      Reaction(breath:0.77*w[follow],startle:0.58*w[answer]),
      yawOffset=0.99*w[lead],pitchOffset= -0.136*w[answer]+0.11*w[settle],bank= -0.076*w[follow])
    result=result.glance(t,worldPoint(1.83,0.093,1.12),0.265,1.286,0.102)
  of corinDace:
    result=shiftFocus(listen,listen,0).directLook(role,t,
      face.accent(w[notice],(outerL,0.84'f32),(narrowR,0.47'f32),(seal,0.52'f32)),
      Reaction(breath:0.58*w[lead],release:0.72*w[settle]),
      bank=0.187*w[notice]-0.083*w[settle],pitchOffset= -0.112*w[answer]+0.158*w[settle],
      yawOffset= -0.139*w[lead]+0.185*w[answer])
    result=result.mouthCorners(0.33*w[notice],-0.21*w[answer])
  of avenSolt:
    result=shiftFocus(listen,worldPoint(0.062,0.035,1.7),0.195).directLook(role,t,
      face.accent(w[notice],(downL,0.49'f32),(downR,0.62'f32),(narrowL,0.45'f32)),
      Reaction(brace:0.67*w[lead],breath:0.42*w[follow]),
      pitchOffset= -0.152*w[follow]+0.195*w[answer],yawOffset=0.05*w[notice])
  result=result.carry(gestureStance(who,t),builds[who])

func signal(t:Tick):tuple[hand:Pose,pole:Point[Local]] =
  let w=score.sampleAt(avenSolt,int(int64(t)))
  let up=w[lead]
  let arc=4*up*(1-up)
  result.hand=moveBy(-0.149-0.047*up-0.026*arc+0.008*w[answer],
    -0.601+0.433*up-0.025*w[answer],0.144+0.155*up+0.079*arc+0.052*w[answer])*
    yaw(radians(0.59-0.38*up))*roll(radians(0.23-0.103*up))*
    pitch(radians(1.76-1.89*up+0.12*w[answer]))*stretch(-1,1,1)
  result.pole=localPoint(-0.36,-0.68,0.06)

const relaxed=fingerPlan:
  thumb 19,16,12,4,7
  index 28,33,15,-5
  middle 31,42,15
  ring 35,47,19,4
  little 41,51,19,10

func fingers(t:Tick):array[5,float32] =
  for i,v in result.mpairs:
    let at=int(int64(t))-i*1100
    let w=score.sampleAt(avenSolt,at)
    v=0.76*(1-w[lead])+0.12*w[lead]-0.097*w[answer]

const previousTweed* = easedCut(patterns[tweed],3,16,9)
const cuts*:array[Player,CoatPattern] = [
  ValeSuit.pattern,CorinJacket.pattern,SoltUniform.pattern]

const
  Corin = corinDace
  charcoalCorin* = dress Corin:
    wear ValeSuit
    fit tailored
    fabric charcoalWool
    physics responsive
  blueSolt* = dress avenSolt:
    wear ValeSuit
    fabric midnightSerge
  suitingStudy* = castWardrobe(charcoalCorin,blueSolt,costumeFor(edrinVale,ValeSuit))

proc rehearse*(choice:Costume[Player]):DrapeRig =
  let who=choice.wearer
  let role=castList[who].role
  func track(t:Tick):TorsoPose =
    let body=performanceAt(who,role,t).body
    TorsoPose(collar:body.collar,stance:gestureStance(who,t),
      breath:body.response.breath,brace:body.response.brace)
  var reach:SleeveReach
  if who==avenSolt:
    let rest=defaultHumanHandPose()
    reach=prepareReach(castHand(rest,1).flesh,signal,contact=false)
    reach.actuate(driveHand(rest,relaxed,fingers))
  var cloth=fittingSleeves
  if choice.garment.cut==tweed:
    cloth.armSupport=true
    cloth.stretchLimit=0.064
  result=wardrobeTake(choice,gestureFrames,track,reach,cloth=cloth)
  func acting(t:Tick):ActingPose=performanceAt(who,role,t)
  result.fitCollars(role,acting,Tick(gestureFrames*2000))

proc rehearse*(who:Player,pattern=cuts[who],support=shoulderModel(who)):DrapeRig =
  rehearse(costumeFor(who,garment(wardrobe[who],pattern,support=support)))

const viewAngles=[0.04'f32,-0.19,-0.09]

proc gestureShot*(who:Player,t:Tick,frame:DrapeFrame,angle=viewAngles[ord(who)]):Exposure =
  let role=castList[who].role
  func track(at:Tick):ActingPose=performanceAt(who,role,at)
  let note=followThrough(track,role,t)
  result=fittingPose(who,t,angle,note,gestureStance(who,t),frame)
  if who==avenSolt:
    result.art.camera.target=worldPoint(-0.041,-0.219,0)
    result.photograph(lens(54,26,7.1),metres(1.65))
    let mount=root().child("right",note.body.collar*frame.reachedHand)
    var model=castHand(defaultHumanHandPose(),1)
    model.flesh=frame.tuckWrist(model.flesh)
    result.art.addHand(mount,model,castSkin(vec3(0.165,0.082,0.046)))

when isMainModule:
  import std/[os,strutils]
  import sculpt/denoise
  let args=commandLineParams()
  if args.len<5:quit "gestures folder width samples workers all|0|1|2 [--original|--previous|--suits|--tweed] [--orbit] [--fixed-neckwear] [--fit=closeFit|tailored|relaxedFit] [frame ...]"
  if args[4] notin ["all","0","1","2"]:quit "Expected all or an actor index from 0 to 2"
  var selected:set[0..gestureFrames-1]
  var fitMode=""
  var orbit=false
  var fixedNeckwear=false
  var fit=tailored
  for i in 5..<args.len:
    case args[i]
    of "--original","--previous","--suits","--tweed":
      if fitMode!="":quit "Choose one fitting"
      fitMode=args[i]
      continue
    of "--fit=closeFit","--fit=tailored","--fit=relaxedFit":
      fit=parseEnum[FitStyle](args[i][6..^1])
      continue
    of "--fixed-neckwear":
      fixedNeckwear=true
      continue
    of "--orbit":
      orbit=true
      continue
    else:discard
    let frame=parseInt(args[i])
    if frame notin 0..<gestureFrames:quit "Frame outside the gesture"
    selected.incl(frame)
  createDir(args[0])
  let width=parseInt(args[1])
  let cfg=take(width,parseInt(args[2]),parseInt(args[3]),height=width*6 div 5)
  let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
  for who in Player:
    if args[4] notin ["all",$who.ord]:continue
    let outfit=if fitMode=="--original":garment(wardrobe[who])
      elif fitMode=="--suits":suitingStudy[who].garment
      elif fitMode=="--tweed":ValeSuit
      elif fitMode=="--previous" and who==edrinVale:garment(tweed,previousTweed)
      else:gestureLooks[who]
    let rig=rehearse(costumeFor(who,outfit,fit))
    proc shot(t:Tick):Exposure=
      let a=if orbit: -0.74'f32+1.86*ease(0,(gestureFrames-1)*2000,int64(t).float32)
        else:viewAngles[ord(who)]
      let frame=rig.sampleDrape(t)
      # Control render with identical patterns, timing and underlying cloth.
      if fixedNeckwear:frame.neckwear=nil
      gestureShot(who,t,frame,a)
    for n in 0..<gestureFrames:
      if selected!={} and n notin selected:continue
      let name=args[0]/($who.ord & "_" & align($n,4,'0'))
      let picture=expose(shot,n,cfg,finish=clean,linearPath=if selected!={}:name & ".lin" else:"")
      picture.writeFrame(name)
      echo name
