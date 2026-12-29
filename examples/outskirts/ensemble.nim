from sculpt/dynamics import SurfaceTrack
## Three performances on the same acting and material rig.
import std/math
import sculpt/cinema
import ./principals
import sculpt/costume
from ./players import spectacles
from ./readingroom import stack

import sculpt/subtext
import performance_score_lib

const lengths*:array[Player,int] = [54,72,54]
# Score facial muscles directly on the same timeline as the gaze and breath.
const accents = performance(Player,Muscle,144000):
  mark inhale, 11000
  after answer, inhale, 10400
  after reconsider, answer, 30500
  after shut, reconsider, 8500
  mark attend, 16300
  after resolve, attend, 56300
  after slowBlink, resolve, 24700
  mark release, 14300
  after climb, release, 11700
  after distant, climb, 39200
  drive edrinVale, innerL, inhale, 18400, 9700, 25100, 0.82, exclusive
  drive edrinVale, outerR, inhale, 17800, 8100, 21500, 0.38, exclusive
  # Inhale, shape an initial consonant, then abandon the answer.
  drive edrinVale, partLips, answer, 8830, 1410, 10900, 0.227, additive
  drive edrinVale, partLips, answer, 24900, 1480, 10500, 0.174, additive
  drive edrinVale, lipRollOut, answer, 10200, 2300, 14300, 0.18, exclusive
  drive edrinVale, wrinkleL, answer, 8800, 12500, 16200, 0.18, exclusive
  drive edrinVale, seal, reconsider, 11800, 6900, 27000, 0.48, exclusive
  drive edrinVale, neckTension, reconsider, 15700, 8100, 17200, 0.16, exclusive
  drive edrinVale, closeL, shut, 3290, 1700, 6280, 1, exclusive
  drive edrinVale, closeR, shut, 3450, 1700, 5960, 1, exclusive
  drive corinDace, outerL, attend, 13200, 23000, 20200, 0.65, exclusive
  drive corinDace, narrowR, attend, 21500, 29000, 23100, 0.32, exclusive
  drive corinDace, pinchNose, resolve, 12500, 14200, 34200, 0.16, exclusive
  drive corinDace, retract, resolve, 25900, 17400, 26200, 0.11, exclusive
  drive corinDace, corners, resolve, 17800, 2700, 24500, 0.065, exclusive
  drive corinDace, closeL, slowBlink, 4620, 1860, 6990, 1, exclusive
  drive corinDace, closeR, slowBlink, 4700, 1860, 6640, 1, exclusive
  drive avenSolt, wideL, release, 6200, 15800, 21600, 0.28, exclusive
  drive avenSolt, wideR, release, 6200, 15800, 21600, 0.22, exclusive
  drive avenSolt, browL, climb, 12600, 11300, 28400, 0.24, exclusive
  drive avenSolt, outerR, climb, 15200, 19600, 24100, 0.21, exclusive
  drive avenSolt, seal, distant, 12100, 13400, 16600, 0.27, exclusive

# Body expressions use the same compile-time cue checks and scene clock
# as the face. Moving the eye cue also retimes its preparation and recovery.
type BodyAccent = enum drawBack, liftShoulder, holdBreath, releaseRibs, counterSwing
const posture = performance(Player,BodyAccent,144000):
  mark prepare, accents.atMark("release")-13820
  mark liftHand, accents.atMark("release")+600
  mark brace, accents.atMark("climb")+10400
  mark relax, accents.atMark("distant")+4880
  after follow, relax, 8640
  drive avenSolt, drawBack, prepare, 12960, 1920, 22560, 1, exclusive
  drive avenSolt, liftShoulder, liftHand, 14700, 1800, 9600, 1, exclusive
  drive avenSolt, holdBreath, brace, 10500, 7200, 18900, 1, exclusive
  drive avenSolt, releaseRibs, relax, 21120, 1920, 14880, 1, exclusive
  drive avenSolt, counterSwing, follow, 8640, 2400, 15840, 1, exclusive

func blocking(who:Player,role:Performer,t:Tick):ActingPose =
  let time = float32(int64(t))/48000
  var pose = accents.sampleAt(who,int(int64(t)))
  case who
  of edrinVale:
    let listener = worldPoint(0.49,0.036,1.39)
    let focus = shiftFocus(listener,worldPoint(0.091,-0.172,0.56),
      accents.atMark("inhale").float32/48000,follow=0.61,turn=0.51,lag=0.071,saccade=0.118)
    let breath = beat(0.023,0.61,0.76,1.69,time)
    let check = ease(1.11,1.65,time)
    let recoil = beat(0.632,0.925,1.048,1.454,time)
    let swallow = beat(1.31,1.54,1.59,1.92,time)
    let flinch = beat(0.207,0.293,0.305,0.46,time)
    pose = pose.accent(flinch,(closeL,0.45'f32),(closeR,0.41'f32))
    pose = pose.accent(breath,(innerR,0.33'f32),(breatheL,0.45'f32),(breatheR,0.51'f32))
    pose = pose.accent(check,(downL,0.45'f32),(downR,0.29'f32),(lowerLipDown,0.056'f32))
    pose = pose.accent(recoil,(wideL,0.31'f32),(wideR,0.24'f32))
    pose = pose.accent(beat(0.62,0.79,0.83,1.04,time),(roundLips,0.32'f32),(upperLipUp,0.12'f32))
    pose = pose.accent(beat(0.83,0.966,0.99,1.27,time),(retract,0.22'f32),(speak,0.12'f32))
    pose = pose.accent(swallow,(protrude,0.13'f32),(narrowL,0.14'f32),(narrowR,0.1'f32))
    let sinking = ease(1.49,2.41,time)
    let brace = 0.33*beat(1.07,1.39,1.58,2.43,time)
    result = focus.directLook(role,t,pose,Reaction(breath:breath,brace:brace,swallow:swallow),
      bank= -0.026-0.034*breath+0.077*check+0.027*sinking,
      lean=0.005*breath-0.009*recoil+0.014*sinking,
      yawOffset=0.079*recoil-0.054*check+0.017*sinking,
      pitchOffset=0.006*breath-0.157*recoil+0.064*check-0.041*swallow+0.052*sinking)
    result = result.glance(t,worldPoint(0.49,-0.05,1.39),0.704,0.321,0.108)
    result = result.glance(t,worldPoint(0.049,-0.189,0.56),1.72,0.59,0.082)
    result = result.mouthCorners(0.21*breath-0.36*swallow,-0.18*recoil-0.12*check)
  of corinDace:
    let focus = shiftFocus(worldPoint(-0.64,-0.093,1.24),worldPoint(-0.43,0.027,1.27),
      accents.atMark("attend").float32/48000,follow=0.73,turn=0.53,lag=0.118)
    let hold = ease(0.69,1.78,time)
    let read = beat(0.57,1.06,1.17,1.83,time)
    let nod = beat(1.93,2.182,2.218,2.643,time)
    let soften = beat(1.18,1.76,1.91,2.68,time)
    let outBreath = beat(2.08,2.38,2.51,3.21,time)
    pose = pose.accent(1-0.88*hold,(downL,0.17'f32),(downR,0.4'f32),(seal,0.12'f32))
    pose = pose.accent(soften,(seal,0.135'f32),(innerR,0.43'f32),(innerL,0.19'f32))
    pose = pose.accent(read,(narrowL,0.16'f32),(narrowR,0.13'f32),(breatheR,0.27'f32))
    pose = pose.accent(beat(1.0,1.26,1.29,1.52,time),(partLips,0.052'f32),(lowerLipDown,0.074'f32))
    pose = pose.accent(outBreath,(seal,0.22'f32),(innerR,0.13'f32),(narrowR,0.14'f32))
    let breath = 0.14+0.39*beat(-0.18,0.93,1.46,2.64,time)
    result = focus.directLook(role,t,pose,Reaction(breath:breath),
      bank=0.056-0.112*hold-0.047*read+0.021*nod+0.03*outBreath,
      yawOffset=0.034*read-0.067*soften+0.037*outBreath,
      lean=0.009*read+0.003*nod-0.006*outBreath,
      pitchOffset= -0.041+0.036*hold-0.041*read+0.112*nod+0.026*outBreath)
    result = result.glance(t,worldPoint(-0.502,-0.037,1.24),0.868,0.292,0.071)
    result = result.glance(t,worldPoint(-0.37,-0.103,1.21),2.065,0.31,0.09)
    result = result.mouthCorners(0.36*soften-0.07*read,0.085*soften-0.14*outBreath)
  of avenSolt:
    let focus = shiftFocus(worldPoint(0.34,-0.2,1.2),worldPoint(0.84,0.371,1.37),
      accents.atMark("release").float32/48000,follow=0.71,lag=0.062,turn=0.869,saccade=0.687)
    let up = ease(0.41,1.68,time)
    pose = pose.accent(up,(narrowL,0.19'f32),(narrowR,0.27'f32),(innerL,0.16'f32))
    result = focus.directLook(role,t,pose,Reaction(breath:0.44*beat(0.36,1.19,1.38,2.41,time)),
      bank=0.013,lean=0.003*up)

const builds*:array[Player,TorsoBuild] =
  [TorsoBuild.compact,TorsoBuild.longWaisted,TorsoBuild.regular]

func stanceAt*(who:Player,t:Tick):Stance =
  # Acting from the rib cage. Delay the arm relative to the attention cue.
  let s=max(0'f32,int64(t).float32/48000)
  case who
  of edrinVale:
    let offer=beat(0.24,0.79,0.89,1.49,s)
    let recoil=beat(0.65,0.96,1.04,1.57,s)
    let sink=ease(1.09,2.12,s)
    result=Stance(turn:0.166-0.139*offer-0.072*sink,
      bank: -0.023+0.042*offer+0.054*sink,
      incline:0.025+0.037*offer-0.071*recoil+0.039*sink,
      arms:[ArmPose(swing:0.074+0.198*offer-0.136*recoil,bend:0.148+0.209*offer,
                    outward:0.037*offer),
            ArmPose(swing: -0.058+0.088*sink,bend:0.069+0.13*sink,outward:0.034)])
  of corinDace:
    let listen=beat(0.06,0.94,1.22,2.35,s)
    let rest=ease(1.05,2.36,s)
    result=Stance(turn: -0.106-0.118*listen+0.119*rest,
      bank:0.031-0.054*rest-0.021*listen,incline:0.032*listen-0.021*rest,
      arms:[ArmPose(swing: -0.082+0.095*rest,bend:0.064+0.064*listen,outward:0.027),
            ArmPose(swing:0.181-0.142*rest,bend:0.315+0.118*listen-0.23*rest,
                    outward:0.036+0.037*listen)])
  of avenSolt:
    let lift=ease(0.47,1.67,s)
    let catch=beat(0.61,1.18,1.37,2.24,s)
    # Draw back before the reach. Let the free shoulder counterbalance,
    # then let the ribs release a beat after the hand leaves the coat.
    let cues=posture.sampleAt(who,int(int64(t)))
    result=Stance(turn:0.051+0.197*lift,bank:0.017-0.051*lift,incline:0.015-0.064*lift,
      arms:[ArmPose(swing:0.027-0.097*lift,bend:0.123+0.092*catch,outward:0.042),
            ArmPose(swing:0.123+0.117*catch,bend:0.271-0.21*lift+0.081,outward:0.02)])
    result=result.bodyAccent(cues[drawBack],Stance(turn: -0.075,bank:0.042,incline: -0.041,
      arms:[ArmPose(),ArmPose(swing: -0.104,outward:0.042)]))
    result=result.bodyAccent(cues[liftShoulder],Stance(turn:0.041,bank: -0.026,incline:0.019,
      arms:[ArmPose(swing:0.145),ArmPose(swing: -0.12,bend: -0.065)]))
    result=result.bodyAccent(cues[holdBreath],Stance(bank: -0.006,
      arms:[ArmPose(),ArmPose(bend:0.086,outward:0.034)]))
    result=result.bodyAccent(cues[releaseRibs],Stance(turn:0.046,incline:0.037,
      arms:[ArmPose(),ArmPose(bend:0.081)]))
    result=result.bodyAccent(cues[counterSwing],Stance(bank: -0.03,
      arms:[ArmPose(),ArmPose(swing: -0.12)]))

func carry*(pose:ActingPose,stance:Stance,build=TorsoBuild.regular):ActingPose =
  result=pose
  let q=stance.shift
  let travel=moveBy(q[0],q[1],q[2])
  result.body.collar=travel*result.body.collar
  result.body.head=travel*result.body.head
  for i in 0..1:result.body.clavicles[i]=stance.shoulderTravel(build,i==1)

func direction*(who:Player,role:Performer,t:Tick):ActingPose =
  func gestures(at:Tick):ActingPose = blocking(who,role,at)
  result=if who==avenSolt:gestures(t)
    else:followThrough(gestures,role,t,softness=if who==edrinVale:0.89'f32 else:0.73'f32)
  result=result.carry(stanceAt(who,t),builds[who])

let
  button = ball(1,24,12)
  wall = blockMesh(bevel=metres(0.035))

const wardrobe*:array[Player,CoatCut] = [tweed,shawl,uniform]

const valeCoat* = canvassed(
  easedCut(cutPattern(23,24,26,3.03,5.85,0.61,9.0),6,11,5),
  extension=16,pad=4,neckDrop=25)

const
  ValeSuit* = garment(tweed,valeCoat,support=ShoulderSupport.responsive)
  CorinJacket* = garment(shawl,easedCut(patterns[shawl],6,17,6))
  SoltUniform* = garment(uniform,easedCut(patterns[uniform],10,15,9))
  gestureLooks*:array[Player,Garment] = [ValeSuit,CorinJacket,SoltUniform]

func shoulderModel*(who:Player):ShoulderSupport = gestureLooks[who].support

var drapes {.threadvar.}:array[Player,DrapeRig]

proc wardrobeTake*(choice:Costume[Player],frames:int,performance:TorsoTrack,reach:SleeveReach=nil,
                   sleevePhysics=true,cloth=fittingSleeves,grade=TorsoGrade(),actor:BodyTake=nil,feedback=true,under:SurfaceTrack=nil):DrapeRig =
  # Evaluate acting once per physics tick, shared by all the stitched anchors.
  if performance==nil or frames<1:raise newException(ValueError,"Expected a nonempty torso take")
  var poses:seq[TorsoPose]
  for i in 0..(frames*2000 div drapeStep):poses.add performance(Tick(i*drapeStep))
  func track(t:Tick):TorsoPose =
    let n=int64(t) div drapeStep
    if int64(t) mod drapeStep==0 and n in 0..poses.high:poses[n]
    else:performance(t)
  choice.prepareDrape(builds,track,reach,sleevePhysics,cloth,grade,actor,feedback,under)

proc wardrobeTake*(who:Player,frames:int,performance:TorsoTrack,reach:SleeveReach=nil,
                   sleevePhysics=true,cloth=fittingSleeves,pattern=patterns[wardrobe[who]],support=ShoulderSupport.basic):DrapeRig =
  wardrobeTake(costumeFor(who,garment(wardrobe[who],pattern,support=support)),
               frames,performance,reach,sleevePhysics,cloth)

proc wardrobeRig*(choice:Costume[Player],reach:SleeveReach=nil,sleevePhysics=true,cloth=fittingSleeves):DrapeRig =
  let who=choice.wearer
  let role=castList[who].role
  func performance(t:Tick):TorsoPose =
    let body=direction(who,role,t).body
    TorsoPose(stance:stanceAt(who,t),collar:body.collar,
      breath:body.response.breath,brace:body.response.brace)
  result=wardrobeTake(choice,lengths[who],performance,reach,sleevePhysics,cloth)
  func acting(t:Tick):ActingPose=direction(who,role,t)
  result.fitCollars(role,acting,Tick(lengths[who]*2000))

proc wardrobeRig*(who:Player,reach:SleeveReach=nil,sleevePhysics=false,cloth=fittingSleeves):DrapeRig =
  let spec=if who==edrinVale:ValeSuit else:garment(wardrobe[who])
  wardrobeRig(costumeFor(who,spec),reach,sleevePhysics,cloth)

proc drapeAt*(who:Player,t:Tick):DrapeFrame =
  if drapes[who]==nil:drapes[who]=wardrobeRig(who,sleevePhysics=true)
  drapes[who].sampleDrape(t)

proc dressPlayer*(art:var Sculpture,who:Player,stance:Stance,body:BodyPose,sample:DrapeFrame) =
  let cut=if sample==nil:wardrobe[who] else:sample.wornCut
  art.dressTorso(root(),cut,body.response.breath,body.response.brace,
    body.collar,build=builds[who],stance=stance,
    drape=sample)

proc fittedStance*(who:Player,t:Tick,sample:DrapeFrame):Stance =
  func cues(at:Tick):Stance=stanceAt(who,at)
  if sample.sleevePoints[0].len>0:cues(t) else:settleSleeves(cues,t,builds[who])

proc dressPlayer*(art:var Sculpture,who:Player,t:Tick,body:BodyPose,frame:DrapeFrame=nil) =
  let sample=if frame==nil:drapeAt(who,t) else:frame
  art.dressPlayer(who,fittedStance(who,t,sample),body,sample)

proc gantry(art:var Sculpture) =
  let site = root().child("gantry",moveBy(0,0,-1.14))
  let dark = enamel(vec3(0.043,0.062,0.083),0.61,0.36)
  let edge = enamel(vec3(0.173,0.196,0.224),0.56,0.44)
  let warning = enamel(vec3(0,0,0),0,0.51,glow=vec3(4.89,0.74,0.12))
  for k in -2..2:
    let x = 0.418*k.float32+0.062
    art.put(site,"pylon" & $k,wall,dark,moveBy(x,0,0)*stretch(0.097,1.2,0.14))
    art.put(site,"lip" & $k,wall,edge,moveBy(x+0.046,0,0.061)*stretch(0.026,1.2,0.035))
    art.put(site,"brace" & $k,wall,dark,moveBy(x+0.21,0,-0.072)*roll(radians(-0.58))*stretch(0.025,0.854,0.064))
    for j in 0..2:
      art.put(site,"led" & $k & "_" & $j,button,warning,
        moveBy(x,0.046+j.float32*0.038,0.079)*stretch(0.008,0.008,0.009))
  for i in 0..3:
    art.put(site,"bar" & $i,wall,edge,moveBy(0,-0.189-i.float32*0.044,0.116)*stretch(2,0.014,0.043))

func house(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  vec3(0.065,0.086,0.12)*(0.91+0.54*d.rawVec3[1])

proc audition*(who:Player,t:Tick,stage=false):Exposure =
  let side = if who==corinDace: -1'f32 else:1'f32
  let actor = castList[who]
  let note = direction(who,actor.role,t)
  let body = note.body
  let crown = note.crown
  let mark = note.mark
  result = composeShot(t,worldPoint(-side*0.084,0.012,1.097),worldPoint(0.043*side,-0.004,0))
  result.photograph(lens(55,15,3.5),metres(1.028))
  result.light.illuminate(sunlight(worldDirection(-0.79*side,0.39,-0.49),
    vec3(1.63,2.47,3.58),degrees(7)),house,2)
  result.light.film=fmAgXPunchy
  result.light.exposure=1.12
  result.light.vignette=0.36
  result.light.bloom=0.032
  result.art.lightPanel(root(),"window",metres(0.37),metres(0.44),
    vec3(6.37,4.54,3.17),moveBy(0.463*side,0.222,0.359)*yaw(radians(0.76*side))*pitch(radians(-0.27)))
  result.art.lightPanel(root(),"return",metres(0.34),metres(0.29),
    vec3(0.74,1.19,1.85),moveBy(-side*0.464,0.084,0.391)*yaw(radians(-0.94*side)))
  let spark = enamel(vec3(0,0,0),0,0.48,glow=vec3(35.1,29.2,22.1))
  result.art.put(root(),"deskLamp",button,spark,moveBy(0.205*side,0.035,0.61)*stretch(0.04,0.041,0.029))
  if stage and who!=avenSolt:
    for i in 0..2:
      result.art.stack(root().child("bay" & $i,moveBy((i.float32-1)*1.666, -1.22,-1.571)),5+i)
  if who==avenSolt:
    result.art.lightPanel(root(),"dawn",metres(0.26),metres(0.39),
      vec3(13,9.4,6.9)*ease(0,1.76,float32(int64(t))/48000),
      moveBy(0.29,0.413,0.39)*pitch(radians(-0.82)))
    if stage:result.art.gantry()
  result.art.dressPlayer(who,t,body)
  result.art.addReaction(root(),actor,body,mark,crown)
  if who==edrinVale:result.art.spectacles(root().child("cast",body.head))

when isMainModule:
  import std/[strutils,os]
  import sculpt/denoise
  let args=commandLineParams()
  if args.len<5:quit "ensemble folder width samples workers all|professor|archivist|director [frames]"
  let width=parseInt(args[1])
  let cfg=take(width,parseInt(args[2]),parseInt(args[3]),height=width*9 div 16)
  let clean:LinearFinish=proc(img:var Image,g:Guides)=img.denoise(g)
  const names:array[Player,string] = ["professor","archivist","director"]
  if args[4]!="all" and args[4] notin names:quit "Unknown performer"
  for who in Player:
    if args[4]!="all" and args[4] != names[who]:continue
    let dest=args[0]/names[who]
    createDir(dest)
    proc shot(t:Tick):Exposure=audition(who,t,true)
    for j in 0..<(if args.len==5:lengths[who] else:args.len-5):
      let n=if args.len==5:j else:parseInt(args[j+5])
      if n notin 0..<lengths[who]:quit "frame outside shot"
      let name=dest/align($n,4,'0')
      let picture=expose(shot,n,cfg,finish=clean,linearPath=name & ".lin")
      picture.writeFrame(name)
      echo who," ",n
