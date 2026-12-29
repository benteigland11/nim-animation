## You Quit. The story cut lives in you_quit_story.nim.
import std/[os,json,strutils,math,times,monotimes]
when defined(sculptDevelopment):
  import sculpt/development
else:
  import sculpt/production
import ../outskirts/[players,tovin]
import ./counter
when defined(quitService):import ./service

import sculpt/screenplay
import ./you_quit_scene

const directed = defined(quitFilm) or defined(quitStory)
when directed:
  when not defined(quitCameraPlan) or not defined(sculptDevelopment) or defined(quitTell):
    {.error: "The director's reading needs the development booth player".}
  when defined(quitFilm) and defined(quitStory):
    {.error: "Choose one director's reading".}
when defined(quitStory):
  import sculpt/feature
  import ./you_quit_story
  const timedEdit=true
elif defined(quitFilm):
  import sculpt/filmmaking
  import ./you_quit_film
  const scriptPage=directorsReading.script
  const timedEdit=not scriptPage.fixedEdit
else:
  const scriptPage=boothScript
  const timedEdit=defined(quitCameraPlan) and not defined(quitTell) and not scriptPage.fixedEdit

when defined(quitTell):
  # Isolated coverage for the acting comparison. Keep the original audio clock.
  const
    cuts=[0,255,309,441,576,666]
    angles=[table,onCorin,onTovin,valePair,onVale]
elif defined(quitCameraPlan):
  when not timedEdit:
    const angles=scriptPage.angles
    const cuts=scriptPage.cuts
else:
  const
    cuts=  [0,   121,  213,329,  371,405,  500,542,  611,652,692,  818,899,  942,980,  1116,1195,1284,1469,1510,1586,1676,1760,1881,1983]
    angles=[table,onTovin,onCorin,onTovin,onCorin,onTovin,onVale,table,onVale,onCorin,onTovin,onVale,onTovin,onVale,onTovin,table,onCorin,onTovin,table,onVale,onTovin,onCorin,onVale,table]
const
  marks=[atCorin,atTovin,atVale]
  cutsOfCloth=[shawl,flight,tweed]
when not timedEdit:
  static:
    doAssert angles.len+1==cuts.len and cuts[0]==0
    for i in 1..<cuts.len:doAssert cuts[i]>cuts[i-1]
when defined(sculptDevelopment):
  if paramStr(2)=="final":quit "Use a production player for --final",2
else:
  if paramStr(2)=="native":quit "Use --native to build a development player",2
when not timedEdit:
  if paramStr(2)=="cuts":
    echo %cuts
    quit(0)

let folder=paramStr(1)
let rows=parseFile(folder/"timing.json").getElems
let recordings=recordedLines(rows)
when defined(quitStory):
  let story=youQuit(recordings)
  let directorsReading=story.scenes.booth.direction
  let booth=story.scenes.booth.tracks
  if paramStr(2)=="edit":
    echo story.plan.editList()
    quit(0)
else:
  let booth=scriptPage.perform(recordings)
when directed:
  if paramStr(2)=="reading":
    # Embed the source of this build, even if the working copy changes later.
    const source=when defined(quitStory):staticRead("you_quit_story.nim")
                 else:staticRead("you_quit_film.nim")
    echo %*{"title":directorsReading.title,"place":directorsReading.place,
            "inside":directorsReading.inside,"time": $directorsReading.time,
            "fps":24,"cuts":booth.cuts,"lines":directorsReading.shotLines,
            "source":source}
    quit(0)
let looks=booth.looks
when timedEdit:
  let angles=booth.angles
  let cuts=booth.cuts
  if paramStr(2)=="cuts":
    echo %cuts
    quit(0)

let
  scouting=paramStr(2)=="scout"
  proof=paramStr(2)=="gpu-still"
  gpuMode=paramStr(2)=="gpu" or proof or scouting
  finishing=paramStr(2) in ["final","native"] or gpuMode
  workers=if finishing:paramStr(3).parseInt else:12
  gpuSamples=if gpuMode:getEnv("SCULPT_SPP","4").parseInt else:4
  standard=finalRender(workers,gpuSamples)
  preset=when defined(sculptDevelopment):standard.nativeDelivery() else:standard
  principals=[castList[corinDace],tovinRell,castList[edrinVale]]
  faces=if finishing:preset.prepareCast(principals) else:principals
  roles:array[Seat,Performer]=[faces[0].role,faces[1].role,faces[2].role]
  sites:array[Seat,Mount]=[
    root().child("Corin",moveBy(-0.49,-0.04,0.038)*yaw(radians(1.72))),
    root().child("Tovin",moveBy(0,0.014,-0.482)),
    root().child("Vale",moveBy(0.49,0,0.038)*yaw(radians(-1.72)))]
proc loadLines():seq[ActorLine[Seat]] =
  for i,row in rows:
    let who=booth.lines[i].speaker
    let duration=recordings[i].samples
    let audio=readDelivery(readFile(folder/"voices"/($i & ".wav")),who==Corin,duration)
    var cues:seq[Phone]
    var levels:seq[float32]
    for p in row["phones"]:cues.add (p[0].getInt,p[1].getStr)
    cues=cues.fitWords(recordings[i].windows,duration)
    for x in row["levels"]:levels.add x.getFloat.float32
    let track=when defined(sculptDevelopment):expressiveSpeech(cues,duration)
              else:speechTrack(cues,duration)
    result.add actorLine(who,recordings[i].start,audio,track,levels)
const boothActing = defined(sculptDevelopment) and defined(quitCameraPlan) and not defined(quitTell)
when boothActing:
  import ../outskirts/profiles
  const
    corinMood {.strdefine.} = "profile"
    tovinMood {.strdefine.} = "profile"
    valeMood {.strdefine.} = "profile"
    corinState {.strdefine.} = "neutral"
    tovinState {.strdefine.} = "neutral"
    valeState {.strdefine.} = "neutral"
    states:array[Seat,EmotionCue]=[
      Corin:feeling(parseEnum[Emotion](corinState)),
      Tovin:feeling(parseEnum[Emotion](tovinState)),
      Vale:feeling(parseEnum[Emotion](valeState))]
  template audition(who:Seat,base:ActorProfile,mood:static string):ActorProfile =
    block:
      let profile=when directed:directorsReading.direction(who,base) else:base
      when mood=="profile":profile
      else:profile.withTemperament(static(parseEnum[Temperament](mood)))
  let castProfiles:array[Seat,ActorProfile]=[
    Corin:audition(Corin,corinProfile,corinMood),
    Tovin:audition(Tovin,tovinProfile,tovinMood),
    Vale:audition(Vale,valeProfile,valeMood)]
let plans=block:
  let lines=loadLines()
  var a:array[Seat,ActorPlan]
  for who in Seat:
    let notes=booth.notes[who]
    when boothActing:
      a[who]=dialoguePlan(who,castProfiles[who],lines,notes,mirror=who==Corin,
                          states=booth.states[who] & @[states[who]])
    else:
      a[who]=actorPlan(who,roles[who].identityKey,lines,notes,mirror=who==Corin)
  a

func inFrame(frame:Angle):set[Seat] =
  case frame
  of table:{Corin,Tovin,Vale}
  of corinPair:{Corin,Tovin}
  of valePair,pastVale:{Tovin,Vale}
  of onTovin:{Tovin}
  of onCorin:
    when defined(quitCameraPlan) or defined(quitTell):{Corin,Tovin}
    else:{Corin}
  of onVale:
    when defined(quitCameraPlan) or defined(quitTell):{Tovin,Vale}
    else:{Vale}

type EyeMarks=array[Seat,Point[World]]
proc castAt(art:var Sculpture,t:Tick,frame:Angle,marksOnly=false):EyeMarks =
  let s=float32(int64(t))/48000
  var targets:array[Mark,Point[World]]
  var poses:array[Seat,ActingPose]
  var stances:array[Seat,Stance]
  for who in Seat:targets[marks[who.ord]]=sites[who].worldPoint(localPoint(0,0,0.079))
  targets[door]=worldPoint(1.86,0.13,1.19)
  targets[badge]=sites[Tovin].worldPoint(localPoint(-0.074,-0.186,0.11))
  targets[coffee]=worldPoint(0,-0.349,0.01)
  for who in Seat:
    let p=plans[who].playAt(int(t))
    let side=if who==Vale: -1'f32 else:1'f32
    let puff=booth.laughs[who].laughAt(t)
    let performance=booth.reactionsAt(who,s)
    let tease=performance[Action.tease].float32
    let caught=performance[Action.caught].float32
    let press=performance[Action.press].float32
    let hurt=performance[Action.hurt].float32
    let smile=performance[Action.smile]
    let throat=performance[Action.clearThroat].float32
    let open=min(1'f32,p.speech.face[partLips]*6)*p.speech.voice
    let f=p.speech.face.laughing(puff)
      .accent(throat,(partLips,0.19'f32),(narrowR,0.4'f32),(narrowL,0.45'f32))
      .accent(press,(downL,0.61'f32),(downR,0.49'f32),(narrowL,0.23'f32))
      .accent(hurt,(innerL,0.54'f32),(innerR,0.46'f32),(narrowR,0.21'f32),(corners,-0.13'f32))
      .accent(open,(partLips,0.085'f32),(lowerLipDown,0.05'f32))
      .accent(tease,(outerL,0.55'f32),(narrowR,0.26'f32),(corners,0.16'f32))
      .accent(caught,(wideL,0.58'f32),(wideR,0.50'f32),(innerR,0.44'f32),(outerR,0.25'f32))
      .accent(smile,(corners,0.64'f32),(narrowR,0.25'f32),(narrowL,0.22'f32))
    let r=Reaction(breath:p.speech.breath,voicing:p.speech.voice,brace:p.brace,swallow:p.swallow)
    when boothActing:
      const sway=0'f32
      const bob=0'f32
      const twist=0'f32
    else:
      let sway=0.017*sin(s*2.15+who.ord.float32*2)
      let bob=0.013*cos(s*2.48)
      let twist=0.062*sin(s*1.58)
    let change=looks[who].sightAt(sites[who],targets,t,follow=0.75)
    let shift=if who==Tovin:0.025*press-0.016*caught-0.013*hurt else:0.012*tease
    let delivery=when defined(sculptDevelopment):p else:p.posture
    poses[who]=change.directLook(roles[who],t,f,r,bank=p.bank+side*(0.086*tease-0.073*caught+0.084*smile-0.06*hurt)+sway,
      pitchOffset=p.pitch+0.015*tease-0.048*caught-0.015*smile+0.009*hurt+bob,
      yawOffset=sway,lean=p.lean+shift,pitchShare=0.16).carrySpeech(delivery,nodShare=0.47).mouthCorners(tease*0.32+smile*0.20,smile*0.28)
    stances[who]=p.posture.stance.laughing(puff).bodyAccent(tease,Stance(shoulders:[shoulderPose(0.070,0.032),shoulderPose(0.042,0.016)]))
    stances[who].bank+=sway
    stances[who].turn+=side*(0.085*tease+twist)
  let aims=ensembleTargets(sites,roles,poses,looks,marks,targets,t)
  const seats=["left","middle","right"] # Keep the existing audit format.
  for who in Seat:
    result[who]=sites[who].eyeMark(roles[who],poses[who])
    if marksOnly or who notin frame.inFrame:continue
    let b=poses[who].body
    let site=sites[who]
    let focus=site.limitGaze(roles[who],poses[who],aims[who])
    if paramStr(2)=="pitch":
      let front=apply(b.head,Direction[Local](vec3(0,0,1))).rawVec3
      echo int64(t) div 2000," ",seats[who.ord]," ", -arcsin(front[1])*360/Turn," ",b.face[partLips]
      continue
    if paramStr(2)=="audit":
      if focus.rawVec3!=aims[who].rawVec3:echo int64(t) div 2000," ",seats[who.ord]
      continue
    art.dressTorso(site,cutsOfCloth[who.ord],b.response.breath,b.response.brace,b.collar,true,stance=stances[who])
    art.addReaction(site,faces[who.ord],b,focus,poses[who].crown)
    if who==Vale:art.spectacles(site.child("frames",b.head))

let emptyRoom=proof and getEnv("SCULPT_EMPTY","0").parseBool

proc marksAt(i:int,t:Tick):EyeMarks =
  var art:Sculpture
  art.castAt(t,angles[i],marksOnly=true)

const holdPortrait = defined(quitHoldFocus)
when defined(quitAdaptive) and not (holdPortrait and defined(animWithGl)):
  {.error: "Use --adaptive with a GPU detail player".}
when holdPortrait and not (defined(quitCameraPlan) and defined(sculptDevelopment)):
  {.error: "Portrait focus needs the development booth, film or story plan".}
proc portrait(i:int):bool =
  holdPortrait and angles[i] in {onCorin,onVale,onTovin} and not booth.cameras[i].frame.active

let openingMarks=block:
  var refs=newSeq[EyeMarks](angles.len)
  for i,angle in angles:
    if booth.cameras[i].frame.active or scouting or portrait(i):
      if not (booth.cameras[i].subjects <= angle.inFrame):
        raise newException(ValueError,"Camera names an absent actor in shot " & $(i+1))
      refs[i]=marksAt(i,Tick(cuts[i]*2000))
  refs

proc baseCamera(i:int,t:Tick,custom=false):tuple[eye,aim:Point[World],glass:Lens,depth:float32] =
  let frame=angles[i]
  var eye,aim:Point[World]
  var glass=lens(59,18,5)
  var depth:float32
  when defined(quitCameraPlan) or defined(quitTell):
    template setup(x,y,z,ax,ay,az,mm,stop,split:float32) =
      eye=worldPoint(x,y,z)
      aim=worldPoint(ax,ay,az)
      glass=lens(mm,18,stop)
      depth=split # Zero tracks only the depth of the principal's eyes.
    case frame
    of table:     setup( 0.16,0.046, 1.93,-0.035,-0.119,-0.05, 49,11,2.10)
    of onCorin:   setup( 0.65,0.008,-0.48,-0.37, -0.064,-0.10, 60, 8,0)
    of corinPair: setup( 0.34,0.024, 1.38,-0.26, -0.073,-0.22, 54,13,1.69)
    of valePair:  setup(-0.29,0.024, 1.47, 0.245,-0.073,-0.205,54,13,1.76)
    of onVale:    setup(-0.60,0.008,-0.46, 0.37, -0.042,-0.10, 58, 8,0)
    of pastVale:  setup( 0.42,0.020, 0.76, 0.105,-0.036,-0.44, 60, 8,0)
    of onTovin:
      when defined(quitTell):
        setup(0,0.018,0.95,0,-0.018,-0.44,70,8,0)
      else:
        setup(0.22,0.018,0.95,0.08,-0.005,-0.44,75,8,0)
    when not defined(quitTell):
      let distance=booth.pushAt(i,int64(t).float32/2000)
      if distance!=0 and not (custom or booth.cameras[i].frame.active):
        let travel=unit(aim.rawVec3-eye.rawVec3)*distance
        eye=Point[World](eye.rawVec3+travel)
        aim=Point[World](aim.rawVec3+travel)
  else:
    let u=(int64(t).float32/2000-cuts[i].float32)/float32(cuts[i+1]-cuts[i])
    let side=if frame==onCorin:1'f32 else: -1'f32
    let moves=if i in [18,23]:1-u else:u
    var subject:Point[World]
    case frame
    of table:
      eye=worldPoint(-0.079+0.113*moves,0.103,2.13-0.105*moves)
      aim=worldPoint(0,-0.146,-0.04)
      subject=worldPoint(0,0,-0.118)
      glass=lens(52,17.6,12)
    of onTovin:
      let x=if i in [1,5,10]: -0.17'f32 elif i in [12,14,20]:0.27'f32 else:0.11'f32
      eye=worldPoint(x-0.10*u,0.022,0.865-0.082*u)
      aim=worldPoint(if x<0: -0.031'f32 else:0.027'f32,-0.006,-0.44)
      subject=worldPoint(0,0,-0.414)
      glass=lens(if i in [3,12,17,20]:68'f32 else:60'f32,18,11)
    of onCorin,onVale:
      let y=if frame==onCorin: -0.04'f32 else:0'f32
      eye=worldPoint(side*(0.721+0.058*u),y+0.028,0.611-0.127*u)
      aim=worldPoint(-side*(0.334+0.014*u),y-0.024,0.056)
      subject=worldPoint(-side*0.411,y,0.012)
      glass=lens(if i in [4,9,13,16,19,21]:66'f32 else:59'f32,18,11)
    else:raise newException(ValueError,"Unexpected angle in original cut")
    if frame==table:depth=dot(subject.rawVec3-eye.rawVec3,unit(aim.rawVec3-eye.rawVec3))
  (eye,aim,glass,depth)

proc solveCamera(track:CameraTrack[Seat],i:int,t:Tick,base:Point[World],eyes:EyeMarks):CameraSample =
  track.cameraAtMark(base,openingMarks[i],eyes,int64(t).float32/48000,2.4,
                     booth.pushAt(i,int64(t).float32/2000))

proc takeAt(i:int,t:Tick,option=default(Framing[Seat])):Exposure =
  let frame=angles[i]
  let (eye,aim,glass,depth)=baseCamera(i,t,option.active)
  result=composeShot(t,eye,aim)
  let marks=result.art.castAt(t,frame)
  let principal=case frame
    of onCorin:Corin
    of onVale:Vale
    else:Tovin
  let eyes=marks[principal]
  # Keep precisely the same focus plane for empty-room lighting studies.
  if emptyRoom:result=composeShot(t,eye,aim)
  if option.active or booth.cameras[i].frame.active:
    var track=booth.cameras[i]
    if option.active:track.frame=option
    result.applyCamera(track.solveCamera(i,t,eye,marks))
  else:
    let focus=if depth==0:dot(eyes.rawVec3-eye.rawVec3,unit(aim.rawVec3-eye.rawVec3)) else:depth
    if portrait(i):
      when holdPortrait:
        let opening=baseCamera(i,Tick(cuts[i]*2000))
        let reference=dot(openingMarks[i][principal].rawVec3-opening.eye.rawVec3,
                          unit(opening.aim.rawVec3-opening.eye.rawVec3))
        let approach=max(0'f32,booth.pushAt(i,cuts[i+1].float32))
        result.holdFocus(glass,metres(focus),metres(reference),
                         metres(reference-approach-0.025),standard.settings.height)
    else:
      result.photograph(glass,metres(focus),samplePupilOnce=true)
  result.coffeeHouse(t,frame==table)
  when directed:result.eyeLight()
  when defined(quitService):
    if not emptyRoom:result.art.morningTraffic(t)
  when defined(sculptDevelopment):
    if frame in {table,corinPair,valePair}:
      for who in frame.inFrame:
        result.refineSubject(sites[who].worldPoint(localPoint(0,0,0.025)),metres(0.14))
    else:
      let subject=if option.active:option.subject elif booth.cameras[i].frame.active:booth.cameras[i].frame.subject else:Tovin
      let detail=if option.active or booth.cameras[i].frame.active:marks[subject] else:eyes
      result.refineSubject(detail,metres(0.126))

when defined(sculptDevelopment) and defined(animWithGl):
  import sculpt/[finalrender,gpu_interior]
else:
  if gpuMode:quit "GPU delivery requires -d:sculptDevelopment -d:animWithGl",2

when defined(quitStory):
  include ./quit_scout
else:
  if scouting:quit "Use the story camera for scouting",2

if paramStr(2) in ["audit","pitch"]:
  var art:Sculpture
  for i,angle in angles:
    for f in cuts[i]..<cuts[i+1]:
      discard art.castAt(Tick(f*2000),angle)
  quit(0)

if finishing:
  proc shotAt(index:int):Composition =
    result=proc(t:Tick):Exposure=takeAt(index,t)
  var changes:seq[Cut]
  for i in 1..<angles.len:
    let cue=Beat(tick:Tick(cuts[i]*2000),name: $angles[i] & "-" & $i)
    changes.add cue.cut(shotAt(i))
  let first=if paramCount()==5:paramStr(4).parseInt else:0
  let past=if paramCount()==5:paramStr(5).parseInt else:cuts[^1]
  if paramCount() notin [3,5] or past>cuts[^1]:quit "Expected final WORKERS [FIRST PAST]",2
  if proof:
    # A framing still has no temporal history. Never publish it into a roll.
    if first<0 or past!=first+1:quit "Expected a single frame for gpu-still",2
    if first notin cuts:
      var i=0
      while first>=cuts[i+1]:inc i
      changes.insert(Beat(tick:Tick(first*2000),name:"still").cut(shotAt(i)),i)
  let movie=edit(shotAt(0),changes)
  when defined(sculptDevelopment) and defined(animWithGl):
    if gpuMode:
      if gpuSamples<4:quit "GPU delivery needs at least four samples",2
      let resident=getEnv("SCULPT_RESIDENT","0").parseBool
      let destination=folder/(if not proof:"film" elif emptyRoom:"empty" else:"stills")
      movie.renderGpuFinal(destination,first,past,getEnv("SCULPT_GPU","7900 XTX"),
        standard,resume=true,extraMaterialGlsl=interiorGlsl,shaderBindings=interiorBindings(),
        hero=getEnv("SCULPT_HERO","0").parseBool,
        adaptive=defined(quitAdaptive),
        uncertainty=defined(quitUncertainty),
        overlap=getEnv("SCULPT_OVERLAP","1").parseBool,
        pipeline=getEnv("SCULPT_PIPELINE","0").parseBool,resident=resident,hip=getEnv("SCULPT_HIP", $resident).parseBool)
      quit(0)
  movie.renderFinal(folder/"film",first,past,preset,resume=true)
  quit(0)

let cfg=take(1152,parseInt(paramStr(2)),parseInt(paramStr(3)),1,480).cinematic
for arg in commandLineParams()[3..^1]:
  let frame=parseInt(arg)
  let start=getMonoTime()
  if frame notin 0..<cuts[^1]:quit "Outside scene"
  var i=0
  while frame>=cuts[i+1]:inc i
  let shot:Composition=proc(t:Tick):Exposure=takeAt(i,t)
  expose(shot,frame,cfg).writeFrame(folder/"film"/align($frame,4,'0'))
  echo frame," ",(getMonoTime()-start).inMilliseconds
