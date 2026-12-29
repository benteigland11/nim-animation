## The Unasked, V3 lines 215–218. Continuous time across coverage.
import std/math
import sculpt/[cinema,subtext,tailoring]
import ./direction
import sculpt/speechmotion
const automatic = defined(performed) and not defined(directedGestures)
const autonomous* = automatic and not defined(voiceOnly)
when automatic:import sculpt/prosody
when autonomous:import sculpt/actorplan
import reel_compiler_lib
import ../outskirts/[players,records]
from ../outskirts/readingroom import stack,deskLamp
from ../outskirts/catalogue import walnut
from ../outskirts/basin import box,fit
when isMainModule:
  import std/[os,strutils,json]
  import sculpt/denoise
  import ./drawer_audio

type
  Target* = enum partner, bulletin, file
  Angle* = enum pair, valeSide, corinSide, tool
  Blocking* = object
    site*:Mount
    stance*:Stance
    pose*:subtext.ActingPose
    eyes*,aim*:Point[World]

const
  score* = exchange(8,42,120)
  frameCount* = score.duration div frameTicks
  people = [edrinVale,corinDace]
  names = ["vale","corin"]
  targetFile=worldPoint(0,-0.54,0.09)
  broadcast=worldPoint(0,0.245,0.608)
  first=score.atMark("firstLine")/48000
  replyAt=score.atMark("reply")/48000
  nameAt=score.atMark("edrin")/48000
  stress=score.atMark("budget")/48000
  releaseAt=score.atMark("drawerJump")/48000
  originalLooks = [
    sightTrack(bulletin,[(float32(first+1.07),partner),(float32(releaseAt+0.105),file),(13.91'f32,partner)]),
    sightTrack(file,[(1.98'f32,bulletin),(float32(replyAt-0.48),partner),
      (float32(stress+0.41),file),(14.13'f32,partner)],turn=0.53)]
  insertStart* = score.atMark("insertShot") div frameTicks
  returnAt* = insertStart+68
  toVale=55
  toCorin=score.atMark("takeBreath") div frameTicks-(when defined(performed):12 else:0)
  toListener=when defined(performed):score.atMark("edrin") div frameTicks+5
             else:score.atMark("budget") div frameTicks+4
  finishWord=score.atMark("secondBuilding") div frameTicks+4
  normal=profile(14,1)
when defined(performed):
  const edit* = reel(Angle,24):
    clip opening, pair, frames(toVale), normal
    clip joke, valeSide, frames(toCorin-toVale), normal, frame(toVale), frames(frameCount)
    clip correction, corinSide, frames(toListener-toCorin), normal, frame(toCorin), frames(frameCount)
    clip reconsider, valeSide, frames(finishWord-toListener), normal, frame(toListener), frames(frameCount)
    clip lastWord, corinSide, frames(insertStart-finishWord), normal, frame(finishWord), frames(frameCount)
    clip release, tool, frames(returnAt-insertStart), profile(14,5), frame(insertStart), frames(frameCount)
    clip after, pair, frames(frameCount-returnAt), normal, frame(returnAt), frames(frameCount)
else:
  const edit* = reel(Angle,24):
    clip opening, pair, frames(toVale), normal
    clip joke, valeSide, frames(toCorin-toVale), normal, frame(toVale), frames(frameCount)
    clip correction, corinSide, frames(toListener-toCorin), normal, frame(toCorin), frames(frameCount)
    clip listening, valeSide, frames(insertStart-toListener), normal, frame(toListener), frames(frameCount)
    clip release, tool, frames(returnAt-insertStart), profile(14,5), frame(insertStart), frames(frameCount)
    clip after, pair, frames(frameCount-returnAt), normal, frame(returnAt), frames(frameCount)
static:
  doAssert edit.plan.index.length==frameCount and frameCount==360
  for f in 0..<frameCount:
    doAssert int(edit.plan.index.locate(FilmFrame(f)).local)==f

func angleAt*(frame:int):Angle =
  edit.callbacks[edit.plan.index.locate(FilmFrame(frame)).slot]

func sites*(who:Role):Mount =
  root().child(names[ord(who)],if who==professor:moveBy(-0.461,0,0)*yaw(radians(1.186))
    else:moveBy(0.461,-0.102,0)*yaw(radians(-1.165)))

func marks(other:Point[World]):array[Target,Point[World]] = [other,broadcast,targetFile]

when automatic:
  template fromStem(path:static string,who:static Role,mirror:static bool):Prosody =
    block:
      const audio=staticRead(path)
      readDelivery(audio,mirror,dialogue[who].track.duration)
  let
    readings* = [fromStem("readings/vale.wav",professor,false),
                 fromStem("readings/corin.wav",archivist,true)]
    listener = readings[1].answerPause()
elif defined(performed):
  template onWord(who:static Role,text:static string,kind:static Inflection,
                  weight:static float32=1'f32,occurrence:static int=1):SpeechBeat =
    inflect(word(who,text,occurrence),kind,weight)
  const
    quotation = speechMotion([
      onWord(professor,"fast",Inflection.offer,0.82),
      onWord(professor,"from",Inflection.withdraw,0.53),
      onWord(professor,"pulse",Inflection.qualify),
      onWord(professor,"need",Inflection.offer,0.65),
      onWord(professor,"stage",Inflection.insist,0.88)])
    correction = speechMotion([
      onWord(archivist,"not",Inflection.deny),
      onWord(archivist,"press",Inflection.qualify,0.86),
      onWord(archivist,"edrin",Inflection.insist,0.78),
      onWord(archivist,"building",Inflection.withdraw,0.59,2),
      onWord(archivist,"budget",Inflection.insist)],mirror=true)
    attempt = speechMotion([inflect((score.atMark("edrin")+score.atMark("secondBuilding")) div 2,
                                    Inflection.interject,0.8)])

func posture(who:Role,time:Tick,voice,answer:SpeechMotion):SpeechPosture =
  when automatic:
    let t=int(time)
    if who==professor and t>=score.atMark("reply"):
      return answer.postureAt(t-score.atMark("reply"))
    let start=score.atMark(if who==professor:"firstLine" else:"reply")
    return voice.postureAt(t-start)
  elif defined(performed):
    let t=int(time)
    if who==archivist:return correction.postureAt(t-score.atMark("reply"))
    if t>=score.atMark("edrin"):return attempt.postureAt(t)
    return quotation.postureAt(t-score.atMark("firstLine"))

when autonomous:
  let sceneLines* = [
    actorLine(professor,score.atMark("firstLine"),readings[0],dialogue[professor].track,dialogue[professor].levels),
    actorLine(archivist,score.atMark("reply"),readings[1],dialogue[archivist].track,dialogue[archivist].levels)]

  proc rehearseCast*(notes:openArray[tuple[actor:Role,note:DirectionNote]]=[]):array[Role,ActorPlan] =
    for who in Role:
      let id=castList[people[ord(who)]].role.identityKey
      var personal:seq[DirectionNote]
      for choice in notes:
        if choice.actor==who:personal.add choice.note
      result[who]=actorPlan(who,id,sceneLines,personal,mirror=who==archivist)

  const directorNotes* = block:
    var notes:seq[tuple[actor:Role,note:DirectionNote]]
    when defined(directorNote):notes.add (archivist,directAccent(2,1,Inflection.deny))
    when defined(hearHerOut):notes.add (professor,hearOut(2))
    notes
  let playersPlan* = rehearseCast(directorNotes)
  let looks* = [
    sightTrack(bulletin,[(playersPlan[professor].engage.float32/48000,partner),
      (float32(releaseAt+0.105),file),(13.91'f32,partner)]),
    sightTrack(file,[(playersPlan[archivist].engage.float32/48000,partner),
      (score.atMark("replyEnd").float32/48000,file),(14.13'f32,partner)],turn=0.53)]
else:
  const looks* = originalLooks

proc blocking*(t:Tick,moving=true):array[Role,Blocking] =
  for who in Role:
    let index=ord(who)
    let role=castList[people[index]].role
    let site=sites(who)
    let opposite=sites(Role(1-index)).worldPoint(localPoint(0,0,0.076))
    let gaze=looks[index]
    when autonomous:
      let plan=playersPlan[who]
      func track(time:Tick):subtext.ActingPose =
        let sample=plan.playAt(int(time))
        let speech=sample.speech
        let response=Reaction(breath:speech.breath,voicing:speech.voice,
          brace:sample.brace,swallow:sample.swallow)
        result=gaze.sightAt(site,marks(opposite),time).directLook(role,time,
          speech.face,response,pitchOffset=sample.pitch,bank=sample.bank,lean=sample.lean)
        if moving:result=result.carrySpeech(sample.posture)
      let stance=if moving:plan.playAt(int(t)).posture.stance else:Stance()
    else:
      when automatic:
        let voice=readings[index].motion
        let answer=listener
      else:
        let voice=default(SpeechMotion)
        let answer=default(SpeechMotion)
      func track(time:Tick):subtext.ActingPose =
        let a=float32(int64(time))/48000
        let p=score.poseAt(who,int(time))
        let her=who==archivist
        let brace=if her:beat(9.66,11.23,11.322,11.53,a) else:beat(6.34,6.95,9.55,10.53,a)
        let blink=if her:blinkAt(a,1.82)+blinkAt(a,10.11)+blinkAt(a,14.02)
          else:blinkAt(a,0.73)+blinkAt(a,6.29)+blinkAt(a,float32(releaseAt+0.084))
        let breath=0.10+0.07*sin(a*2.12+index.float32)+p.breath
        let face=when defined(performed):p.face else:p.face.shareAperture()
        var e=face.accent(blink,(closeL,1'f32),(closeR,1'f32))
        e=e.accent(brace,(narrowL,0.19'f32),(narrowR,0.22'f32))
        let weight=if her:beat(0,0.75,5.45,6.1,a)+beat(9.63,11.06,13.28,14.82,a)
          else:beat(float32(nameAt),8.64,9.58,10.54,a)
        let response=Reaction(breath:breath,voicing:p.voice,brace:0.65*brace,swallow:if her:0'f32 else:beat(10.16,10.37,10.45,10.82,a))
        let focus=gaze.sightAt(site,marks(opposite),time)
        let nod=when automatic:0'f32 else:p.nod
        result=focus.directLook(role,time,e,response,pitchOffset=0.072*nod+0.039*weight-0.015*breath,
          bank=(1-2*index.float32)*(0.026+0.035*weight),lean=0.028*weight+0.004*breath)
        if not her:
          let w=beat(2.77,4.24,5,6.49,a)
          result=result.mouthCorners(0.26*w,0.085*w)
        if moving:result=result.carrySpeech(posture(who,time,voice,answer))
      let stance=if moving:posture(who,t,voice,answer).stance else:Stance()
    let pose=track.followThrough(role,t)
    result[who]=Blocking(site:site,stance:stance,pose:pose,eyes:site.eyeMark(role,pose))
  for who in Role:
    let i=ord(who)
    let site=result[who].site
    let focus=looks[i].sightAt(site,marks(result[Role(1-i)].eyes),t)
    result[who].aim=site.stageTarget(focus,t)

func air(p:Point[World],d:Direction[World],t:Tick):Vec3 {.raises:[].} =
  vec3(0.128,0.166,0.256)*(1+0.43*d.rawVec3[1])

proc stage*(t:Tick,angle:Angle):Exposure =
  let a=float32(int64(t))/48000
  if angle==tool:
    let local=Tick(int64(t)-score.atMark("drawerJump")+98*frameTicks)
    return insertCamera(t,local,local,local)
  let actors=blocking(t,moving=not defined(stillBody))
  let push=ease(0,14.95,a)
  let side=if angle==valeSide:1'f32 else: -1'f32
  if angle==pair:
    result=composeShot(t,worldPoint(-0.102+0.18*push,0.008,2.19-0.17*push),worldPoint(0,-0.114,0))
    result.photograph(lens(52,15,5),metres(2.16-0.17*push))
  else:
    let subject=if angle==valeSide:professor else:archivist
    let height=if angle==valeSide:0'f32 else: -0.102'f32
    let eye=worldPoint(side*(0.748-0.064*push),-0.041,0.485-0.064*push)
    let target=worldPoint(-0.397*side,height-0.034,-0.046)
    result=composeShot(t,eye,target)
    result.photograph(lens(74,15,4.3),metres(length(actors[subject].eyes.rawVec3-eye.rawVec3)-0.018))
  result.light.illuminate(sunlight(worldDirection(0.32,0.48,-0.65),vec3(1.91,2.38,3.44),degrees(6)),air,2)
  result.light.film=fmAgXPunchy
  result.light.exposure=1.34
  result.light.bloom=0.045
  result.light.vignette=0.41
  for who in Role:
    let b=actors[who]
    let body=b.pose.body
    result.art.dressTorso(b.site,if who==professor:tweed else:shawl,body.response.breath,body.response.brace,body.collar,true,stance=b.stance)
    result.art.addReaction(b.site,castList[people[ord(who)]],body,b.aim,b.pose.crown)
    if who==professor:result.art.spectacles(b.site.child("frames",body.head))
  for i in -1..1:
    let bay=root().child("shelf" & $i,moveBy(i.float32*1.61,-1.37,-1.41))
    result.art.stack(bay,9+i)
  for i in [-1,1]:
    let x=i.float32
    result.art.stack(root().child("return" & $i,moveBy(1.92*x,-1.56,-0.415)*yaw(radians(-x*Turn/4))),6+i)
  let lamp=root().child("banker",moveBy(0.028,-0.505,-0.49))
  result.art.put(root(),"desk",box,walnut,fit(0,-0.532,-0.47,2.04,0.054,0.492))
  result.art.deskLamp(lamp,0)
  result.light.air.pointLight(lamp.worldPoint(localPoint(0,0.263,0)),vec3(0.087,0.042,0.016),metres(0.088))
  result.art.lightPanel(root(),"reading",metres(0.79),metres(0.43),vec3(8.85,6.14,3.72),
    moveBy(-0.015,0.348,0.705)*pitch(radians(-0.55)))
  result.art.lightPanel(root(),"screen",metres(0.65),metres(0.275),vec3(2.4,3.85,5.74),
    moveBy(0,0.525,0.935)*pitch(radians(-0.4)))

proc coverage*(frame:int):Composition =
  ## Lock the cut for every shutter sample, including ones just before it.
  let angle=angleAt(frame)
  result=proc(t:Tick):Exposure = stage(t,angle)


when isMainModule:
  let args=commandLineParams()
  if args.len<4:quit "budget DIRECTORY WIDTH SPP WORKERS [FRAME ...]"
  let dir=args[0]
  let width=parseInt(args[1])
  let samples=parseInt(args[2])
  let workers=parseInt(args[3])
  createDir(dir)
  if args.len==4:
    var sheet= %*{"frames":frameCount,"lines":[],"foley":score.drawerSound(),"cameras":[]}
    for who in Role:
      let offset=score.atMark(if who==professor:"firstLine" else:"reply")
      var line= %*{"speaker":names[ord(who)],"tick":offset,
        "samples":dialogue[who].track.duration,"text":dialogue[who].text}
      when defined(performed):
        var controls=newJArray()
        for tick in countup(0,score.duration-1,480):
          let s=when autonomous:playersPlan[who].playAt(tick).speech
                else:score.deliveryAt(who,tick)
          controls.add %*[s.inhale,s.emphasis]
        line["delivery"]=controls
      when automatic:
        let plan=readings[ord(who)]
        line["accents"]= %plan.accents
        line["pause"]= %*{"first":plan.pause.first,"past":plan.pause.past}
      sheet["lines"].add line
    for i,e in edit.plan.entries:
      sheet["cameras"].add %*{"first":edit.plan.index.startAt(i),"id": $edit.callbacks[i],"beat":e.clip.id}
    writeFile(dir/"take1.json",pretty(sheet))
  for i in 4..<args.len:
    let frame=parseInt(args[i])
    let cfg=if angleAt(frame)==tool:recordsTake(frame-insertStart+90,width,samples,workers)
      else:take(width,samples,workers,height=width*5 div 12)
    let finish:LinearFinish=proc(img:var Image,g:Guides)=
      for px in img.rgba.mitems:
        for j in 0..2:px[j]=min(16'f32,px[j])
      img.denoise(g)
    let picture=expose(coverage(frame),frame,cfg,finish=finish)
    picture.writeFrame(dir/align($frame,6,'0'))
    echo frame," ",angleAt(frame)," ",picture.faces
