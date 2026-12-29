## The original rehearsal, procedural instrument and directed stock readings
## have independent inputs. No recorded waveform enters the voice synthesizer.
when defined(performed) and defined(proceduralVoices):
  {.error: "Choose either the stock reading or the procedural instrument".}
when defined(proceduralVoices):
  from ../realism/lines import nil
  import sculpt/phonation
else:
  import std/[json,strutils]
  from std/os import fileExists, parentDir, `/`
import performance_score_lib
import sculpt/speech
export performance_score_lib,speech

type
  Role* = enum professor, archivist
  Lane* = enum inhale, blink, brow, doubt, glance, nod
  Dialogue* = object
    line*:int
    text*:string
    words*:seq[tuple[text:string,tick:int]]
    phones*:seq[Phone]
    track*:SpeechTrack
    levels*:seq[float32]

when defined(proceduralVoices):
  proc bindDialogue():array[Role,Dialogue] =
    template bindLine(role:Role,row:int,reading:untyped) =
      block:
        var track=Dialogue(line:row,text:reading.text)
        track.track.duration=lines.duration(reading.score)
        for event in reading.events:
          if event.index>track.words.len: track.words.add (event.word,event.first)
          track.phones.add (event.first,event.symbol)
        result[role]=track
    bindLine(professor,215,lines.first)
    bindLine(archivist,218,lines.reply)
else:
  proc bindDialogue():array[Role,Dialogue] =
    # Check the saved lines against the screenplay when it is checked out.
    const screenplay=currentSourcePath().parentDir / "../../story/17_the_unasked_v3_final.fountain"
    let script=(when fileExists(screenplay): staticRead(screenplay).splitLines() else: newSeq[string]())
    when defined(performed):
      let data=parseJson(staticRead("readings/timing.json"))
    else:
      let data=parseJson(staticRead("timing.json"))
    for who in Role:
      let row=data[ord(who)]
      let line=row["line"].getInt
      let name=["vale","corin"][who.ord]
      if row["speaker"].getStr!=name or (script.len>0 and
          (script[line-2]!=name.toUpperAscii or script[line-1]!=row["text"].getStr)):
        raise newException(ValueError,"Dialogue no longer matches V3 line " & $line)
      var d=Dialogue(line:line,text:row["text"].getStr)
      var previous= -1
      var cursor=0
      let duration=row["samples"].getInt
      for word in row["words"]:
        let text=word["text"].getStr
        let offset=word["offset"].getInt
        let t=word["tick"].getInt
        if t<=previous or t>=duration or offset<cursor or text.len==0 or
            offset+text.len>d.text.len or d.text[offset..<offset+text.len].toLowerAscii!=text:
          raise newException(ValueError,"Invalid word cue at V3 line " & $line)
        d.words.add (text,t)
        cursor=offset+text.len
        previous=t
      for phone in row["phones"]: d.phones.add (phone["tick"].getInt,phone["symbol"].getStr)
      when defined(performed):
        for x in row["levels"]:d.levels.add float32(x.getFloat)
      d.track=speechTrack(d.phones,duration)
      result[who]=d


const dialogue* = bindDialogue()
func word*(who:Role,text:string,occurrence=1):int =
  var n=0
  for w in dialogue[who].words:
    if w.text==text:
      inc n
      if n==occurrence: return w.tick
  raise newException(ValueError,"Missing spoken word " & text)

const frameTicks* = 2000
func framesUp(t:int):int = (t+frameTicks-1) div frameTicks
const
  preRoll=12
  firstLength=framesUp(dialogue[professor].track.duration)
  replyLength=framesUp(dialogue[archivist].track.duration)
  betweenLines=10

template exchange*(pause:static int,lead:static int=preRoll,tail:static int=90):untyped =
  performance(Role,Lane,(lead+firstLength+betweenLines+pause+replyLength+tail)*frameTicks):
    mark start, 0
    mark firstLine, lead*frameTicks
    after heard, firstLine, word(professor,"heard")
    after press, firstLine, word(professor,"press")
    after takeBreath, reply, -14*frameTicks
    after reply, firstLine, (firstLength+betweenLines+pause)*frameTicks
    after edrin, reply, word(archivist,"edrin")
    after secondBuilding, reply, word(archivist,"building",2)
    after budget, reply, word(archivist,"budget")
    after emphasis, budget, -4*frameTicks
    after replyEnd, reply, dialogue[archivist].track.duration
    after reaction, replyEnd, replyLength*frameTicks-dialogue[archivist].track.duration
    after drawerJump, reaction, 32*frameTicks
    after insertShot, drawerJump, -8*frameTicks
    after recognition, reaction, 3*frameTicks
    after withdraw, drawerJump, 3*frameTicks
    drive professor, inhale, start, 15000, 1000, 30000, 0.64, exclusive
    drive professor, brow, heard, 9500, 12500, 13500, 0.46, additive
    drive professor, glance, firstLine, 5800, 51000, 7500, 0.8, exclusive
    drive professor, nod, press, 6600, 3200, 16700, 0.66, exclusive
    drive professor, blink, heard, 2900, 650, 4900, 1, exclusive
    drive professor, doubt, press, 8800, 14300, 12700, 0.38, exclusive
    drive archivist, inhale, takeBreath, 19700, 2400, 30200, 0.71, exclusive
    drive archivist, glance, takeBreath, 3500, 11000, 5900, 0.95, exclusive
    drive archivist, blink, takeBreath, 3200, 900, 5600, 1, exclusive
    drive archivist, doubt, reply, 12000, 57000, 16200, 0.34, exclusive
    drive archivist, brow, edrin, 8900, 56000, 30100, 0.29, additive
    drive archivist, blink, edrin, 2950, 800, 5400, 1, exclusive
    drive archivist, brow, emphasis, 8500, 3300, 13100, 0.38, additive
    drive archivist, nod, emphasis, 10300, 4700, 15400, 0.95, exclusive
    drive archivist, glance, budget, 15600, 130000, 12000, 0.92, exclusive
    drive professor, blink, secondBuilding, 3200, 600, 5400, 1, exclusive
    drive professor, brow, budget, 11500, 8400, 22700, 0.44, exclusive
    drive professor, nod, recognition, 9600, 2400, 17200, 0.45, exclusive

const replyDelay* {.intdefine.} = 12
static: doAssert replyDelay>=0, "Expected a nonnegative pause in frames"
const cuts* = [exchange(0),exchange(replyDelay)]
type
  StageScore* = PerformanceScore[Role,Lane]
  ActingPose* = object
    face*:Expression
    glance*,nod*,breath*,voice*,air*,emphasis*:float32

when defined(performed):
  template reading(who:static Role,stress:static string,intent:static SpeechIntent,
                   leadFrames:static int):Phrasing =
    phrase(dialogue[who].track,word(who,stress),intent,dialogue[who].levels,leadFrames*frameTicks)
  const phrases* = [reading(professor,"press",understated,12),
                    reading(archivist,"budget",emphatic,26)]

  func deliveryAt*(score:StageScore,who:Role,tick:int):DeliverySample =
    let start=score.atMark(if who==professor:"firstLine" else:"reply")
    if who==professor and tick>=score.atMark("edrin"):
      return heldReply(tick,score.atMark("edrin")+6*frameTicks,
        score.atMark("secondBuilding")-4*frameTicks)
    phrases[ord(who)].deliver(tick-start)

func poseAt*(score:StageScore,who:Role,tick:int):ActingPose =
  let w=score.sampleAt(who,tick)
  when not defined(performed):
    let offset=score.atMark(if who==professor: "firstLine" else: "reply")
  when defined(proceduralVoices):
    if who==professor: result.face=voiceFace(lines.poseAt(lines.first.score,tick-offset))
    else: result.face=voiceFace(lines.poseAt(lines.reply.score,tick-offset))
  elif defined(performed):
    let sample=score.deliveryAt(who,tick)
    result.face=sample.face
    when defined(literalMouth):
      # Matched ablation. Retain head, eyelids, sound, breath and effort.
      let origin=score.atMark(if who==professor:"firstLine" else:"reply")
      let local=tick-origin
      if local in 0..<dialogue[who].track.duration:
        let raw=dialogue[who].track.articulate(local).shareAperture()
        for m in [partLips,seal,roundLips,corners,upperLipUp,lowerLipDown]:
          result.face[m]=raw[m]
    result.voice=sample.voice
    result.air=sample.inhale
    result.emphasis=sample.emphasis
    result.breath=0.71*sample.breath
    result.nod=sample.dip*0.62+0.18*w[nod]
  else:
    result.face=dialogue[who].track.articulate(tick-offset)
  result.glance=w[glance]
  when not defined(performed):
    result.nod=w[nod]
    result.breath=w[inhale]
  for k in [closeL,closeR]: result.face[k]=w[blink]
  result.face[innerL]=min(1'f32,result.face[innerL]+w[brow])
  result.face[innerR]=min(1'f32,result.face[innerR]+0.76*w[brow])
  for k in [downL,downR]: result.face[k]=w[doubt]
  when not defined(performed):
    for k in [breatheL,breatheR]: result.face[k]=w[inhale]
