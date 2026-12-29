## One recorded exchange. Lay voices under the turn away from the shelves.
import std/[json,os]
import sculpt/[staging,speech]
import ./morning

type GateTake* = object
  scene*:Morning
  first*,past*,reverse*:int

proc gateTake*(profile=actorProfile(61,Temperament.stern)):GateTake =
  let folder=currentSourcePath().parentDir / "../../evidence/office/gate-voices"
  let score=parseFile(folder/"reading.json")
  let silent=morning(valeProfile=profile)
  result.first=(int(int64(silent.beatAt("lift")))-int(approachLead*48000)+1999) div 2000
  result.past=result.first+score["frames"].getInt
  let arrival=int(int64(silent.beatAt("glint")))
  var lines:seq[ActorLine[Role]]
  for i,row in score["lines"].getElems:
    let who=case row["role"].getStr
      of "vale":Vale
      of "corin":Corin
      else:raise newException(ValueError,"Unknown caller")
    let count=row["samples"].getInt
    let start=result.first*2000+row["start"].getInt
    if i==3:result.reverse=start div 2000
    var cues:seq[Phone]
    var spans:seq[WordWindow]
    var levels:seq[float32]
    for p in row["phones"]:cues.add (p[0].getInt,p[1].getStr)
    for w in row["windows"]:spans.add (w[0].getInt,w[1].getInt,w[2].getInt,w[3].getInt)
    for v in row["levels"]:levels.add v.getFloat.float32
    let voice=readDelivery(readFile(folder/($i & ".wav")),who==Corin,count)
    let phones=cues.fitWords(spans,count)
    let track=when defined(sculptDevelopment):expressiveSpeech(phones,count)
              else:speechTrack(phones,count)
    lines.add actorLine(who,start,voice,track,levels)
  result.scene=morning(valeProfile=profile,lines=lines,
    lookOutside=(result.past*2000-arrival)/48000,
    phoneReverse=(result.reverse*2000-arrival)/48000)
