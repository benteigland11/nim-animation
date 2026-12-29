import sculpt/[actorplan,speech,subtext]
import ../../examples/performance/[budget,direction]

template rejected(op:untyped) =
  block:
    var caught=false
    try:discard op
    except ValueError:caught=true
    doAssert caught

const shake=directAccent(2,1,Inflection.deny)
let
  defaultTake=rehearseCast()
  revised=rehearseCast([(archivist,shake)])
  restrained=rehearseCast([(archivist,skipAccent(2,1))])
  quiet=rehearseCast([(professor,hearOut(2))])
rejected rehearseCast([(archivist,shake),(archivist,skipAccent(2,1))])
rejected rehearseCast([(professor,shake)])
rejected rehearseCast([(archivist,hearOut(2))])
rejected rehearseCast([(archivist,skipAccent(2,88))])
rejected rehearseCast([(professor,hearOut(3))])
rejected directAccent(0,1,Inflection.deny)
rejected directAccent(1,1,Inflection.deny,NaN.float32)
rejected actorPlan(archivist,1,[sceneLines[1],sceneLines[0]])
let start=budget.score.atMark("reply")
let gap=readings[1].pause
let pause=start+(gap.first+gap.past) div 2
let attempt=defaultTake[professor].playAt(pause)
let wait=quiet[professor].playAt(pause)
doAssert attempt.speech.inhale>0.7 and attempt.speech.voice==0 and wait.speech.inhale==0
doAssert attempt.speech.face[partLips]>0.1 and wait.speech.face[partLips]==0
doAssert quiet[archivist]==defaultTake[archivist]
doAssert defaultTake[professor]==revised[professor]
doAssert defaultTake[professor].playAt(start-2000).speech.voice==0
let whenShake=start+readings[1].accents[0].tick
var changed,blinkFrames:int
for t in countup(0,719999,240):
  let before=defaultTake[professor].playAt(t)
  let after=quiet[professor].playAt(t)
  doAssert before.speech.face[closeL]==after.speech.face[closeL]
  if t<start+gap.first-24000 or t>=start+gap.past+56000:doAssert before==after
  let normal=defaultTake[archivist].playAt(t)
  let note=revised[archivist].playAt(t)
  let still=restrained[archivist].playAt(t)
  normal.speech.face.validate()
  if normal.speech.face[closeL]>0.8:inc blinkFrames
  doAssert normal.speech==note.speech and still.speech==note.speech
  if t<whenShake-24000 or t>=whenShake+56000:
    doAssert normal==note and normal==still
  if note.posture!=normal.posture:inc changed
doAssert blinkFrames>0 and changed>100
doAssert defaultTake[archivist].playAt(whenShake).posture!=restrained[archivist].playAt(whenShake).posture
echo "PASS localized replacement and suppression, unchanged voice, independent listener and rejected conflicts"
block newCast:
  type Player=enum first,second,third
  let line=actorLine(second,12000,readings[1],dialogue[archivist].track)
  let a=actorPlan(first,17,[line])
  let b=actorPlan(third,29,[line])
  let c=actorPlan(first,17,[line])
  doAssert a==c and a.engage!=b.engage
  for t in countdown(300000,0,1200):
    doAssert a.playAt(t)==c.playAt(t)
    doAssert a.playAt(t).speech.voice==0
  echo "PASS new identities, independent reaction times and deterministic rewind"

block seatedDialogue:
  let audio=Prosody(accents: @[
    VocalAccent(tick:36000,gesture:Inflection.offer,weight:0.75,slope:3),
    VocalAccent(tick:72000,gesture:Inflection.insist,weight:1,slope: -3),
    VocalAccent(tick:108000,gesture:Inflection.qualify,weight:1,slope:3)])
  let lines=[actorLine(archivist,0,audio,dialogue[archivist].track)]
  var invalid=audio
  invalid.accents[0].slope=NaN.float32
  rejected settledPlan(archivist,12,[actorLine(archivist,0,invalid,dialogue[archivist].track)])
  let normal=actorPlan(archivist,12,lines)
  let seated=settledPlan(archivist,12,lines)
  let mirrored=settledPlan(archivist,12,lines,mirror=true)
  let listener=settledPlan(professor,23,lines)
  let override=directAccent(1,1,Inflection.deny)
  let explicit=settledPlan(archivist,12,lines,[override])
  let still=settledPlan(archivist,12,lines,[skipAccent(1,2)])
  let early=seated.playAt(32000)
  doAssert early.speech.face[browL]>0.3 and early.speech.face[browL]>early.speech.face[browR]
  doAssert early.speech.face[browL]==mirrored.playAt(32000).speech.face[browR]
  doAssert early.speech.face[outerL]<seated.playAt(36500).speech.face[outerL]
  doAssert early.posture==default(SpeechPosture) and normal.playAt(32000).posture!=early.posture
  doAssert explicit.playAt(36000).posture==actorPlan(archivist,12,lines,[override]).playAt(36000).posture
  doAssert seated.playAt(72000).posture!=default(SpeechPosture)
  doAssert seated.playAt(135000).posture==default(SpeechPosture)
  doAssert seated.playAt(79000).speech.face[narrowL]>normal.playAt(79000).speech.face[narrowL]
  doAssert listener.playAt(36000).speech.face[browL]==0
  doAssert listener.playAt(85000).speech.face[browL]>0
  let forward=seated.playAt(73500)
  for tick in countdown(160000,0,500):
    let a=normal.playAt(tick).speech
    let b=seated.playAt(tick).speech
    doAssert b==still.playAt(tick).speech and b==explicit.playAt(tick).speech
    doAssert still.playAt(tick).posture==default(SpeechPosture)
    b.face.validate()
    doAssert a.tongue==b.tongue and a.voice==b.voice and a.breath==b.breath
    for unit in Muscle:
      if unit notin {browL,browR,outerL,outerR,narrowL,narrowR,wideL,wideR}:
        doAssert a.face[unit]==b.face[unit]
  doAssert forward==seated.playAt(73500)
  let soft=Prosody(accents: @[VocalAccent(tick:36000,weight:0.4)])
  let whisper=settledPlan(archivist,12,[actorLine(archivist,0,soft,dialogue[archivist].track)])
  doAssert whisper.playAt(36000).speech.face[browL]>0
  doAssert whisper.playAt(36000).posture==default(SpeechPosture)
  let rest=whisper.playAt(dialogue[archivist].track.duration+96000)
  doAssert rest.posture==default(SpeechPosture) and rest.speech.face[browL]==0
  doAssert dialoguePlan(archivist,12,lines)==seated
  let restless=dialoguePlan(archivist,12,lines,temperament=Temperament.antsy)
  let firm=dialoguePlan(archivist,12,lines,temperament=Temperament.stern)
  doAssert restless.playAt(32000).posture!=early.posture
  doAssert firm.playAt(32000).posture==early.posture
  doAssert restless.playAt(32000).speech.face[browL]>early.speech.face[browL]
  doAssert firm.playAt(32000).speech.face[browL]<early.speech.face[browL]
  doAssert firm.playAt(54000).speech.face[downL]>seated.playAt(54000).speech.face[downL]
  doAssert dialoguePlan(professor,23,lines,temperament=Temperament.antsy).engage < listener.engage
  doAssert dialoguePlan(professor,23,lines,temperament=Temperament.stern).engage > listener.engage
  for mood in Temperament:
    let plan=dialoguePlan(archivist,12,lines,temperament=mood)
    let directed=dialoguePlan(archivist,12,lines,[override,skipAccent(1,2),skipAccent(1,3)],temperament=mood)
    let quiet=dialoguePlan(professor,23,sceneLines,[hearOut(2)],temperament=mood)
    doAssert quiet.playAt(pause).speech.inhale==0
    doAssert directed.playAt(36000).posture==explicit.playAt(36000).posture
    doAssert directed.playAt(108000).posture==default(SpeechPosture)
    let hit=plan.playAt(72000)
    for tick in countdown(160000,0,1000):
      let a=seated.playAt(tick).speech
      let b=plan.playAt(tick).speech
      doAssert b==directed.playAt(tick).speech
      b.face.validate()
      doAssert a.tongue==b.tongue and a.voice==b.voice and a.breath==b.breath
      for unit in Muscle:
        if unit notin {browL,browR,outerL,outerR,narrowL,narrowR,wideL,wideR,downL,downR,closeL,closeR}:
          doAssert a.face[unit]==b.face[unit]
    doAssert hit==plan.playAt(72000)
    doAssert plan.playAt(dialogue[archivist].track.duration+96000)==rest
  echo "PASS temperament defaults, speaker and listener differences, held silence, overrides and identical articulation"
  echo "PASS seated phrase holds, brow anticipation, lid pressure, listener delay and director overrides"

block sceneStates:
  const
    base=actorProfile(27,Temperament.stern)
    anxious=feeling(Emotion.nervous,0.8).during(0.5,0.75,1.25,1.75)
    release=feeling(Emotion.relieved).during(1.25,1.75,2,2.25)
  let audio=Prosody(accents: @[VocalAccent(tick:48000,weight:1,slope:2)])
  let lines=[actorLine(archivist,0,audio,dialogue[archivist].track)]
  let steady=dialoguePlan(archivist,base,lines)
  let scene=dialoguePlan(archivist,base,lines,states=[anxious])
  let another=dialoguePlan(archivist,base,lines)
  doAssert steady==another and steady==dialoguePlan(archivist,27,lines,temperament=Temperament.stern)
  doAssert scene.playAt(24000)==steady.playAt(24000)
  doAssert scene.playAt(84000)==steady.playAt(84000)
  let atPeak=scene.playAt(48000)
  let normal=steady.playAt(48000)
  doAssert atPeak.brace>normal.brace and atPeak.lean<normal.lean
  let restless=base.withTemperament(Temperament.antsy)
  let moving=dialoguePlan(archivist,restless,lines,states=[anxious]).playAt(48000)
  let plain=dialoguePlan(archivist,restless,lines).playAt(48000)
  doAssert moving.lean-plain.lean < atPeak.lean-normal.lean
  doAssert moving.brace-plain.brace < atPeak.brace-normal.brace
  doAssert moving.speech.face[wideL]-plain.speech.face[wideL] >
    atPeak.speech.face[wideL]-normal.speech.face[wideL]
  let mixed=dialoguePlan(archivist,base,lines,states=[anxious,release])
  let reordered=dialoguePlan(archivist,base,lines,states=[release,anxious,anxious])
  let directed=dialoguePlan(archivist,base,lines,[directAccent(1,1,Inflection.deny)],states=[anxious])
  let skipped=dialoguePlan(archivist,base,lines,[skipAccent(1,1)],states=[anxious])
  doAssert directed.playAt(48000).posture!=atPeak.posture
  doAssert skipped.playAt(48000).posture==default(SpeechPosture)
  for tick in countdown(120000,0,500):
    let a=steady.playAt(tick)
    let b=mixed.playAt(tick)
    doAssert b==reordered.playAt(tick)
    if tick<=24000 or tick>=108000:doAssert a==b
    b.speech.face.validate()
    doAssert a.speech.tongue==b.speech.tongue and a.speech.voice==b.speech.voice
    doAssert a.speech.breath==b.speech.breath and a.posture==b.posture
    doAssert directed.playAt(tick).speech==skipped.playAt(tick).speech
    for unit in Muscle:
      if unit notin {browL,browR,innerL,innerR,downL,downR,narrowL,narrowR,wideL,wideR}:
        doAssert a.speech.face[unit]==b.speech.face[unit]
  doAssert scene.playAt(48000)==atPeak
  let quiet=actorProfile(27,Temperament.antsy,mobility=0,expressivity=0)
  doAssert dialoguePlan(archivist,quiet,lines).playAt(48000).posture==default(SpeechPosture)
  doAssert dialoguePlan(archivist,quiet,lines,[directAccent(1,1,Inflection.deny)]).playAt(48000).posture==
    directed.playAt(48000).posture
  let held=dialoguePlan(professor,quiet,sceneLines).playAt(pause)
  doAssert held.speech.inhale>0.7 and held.posture==default(SpeechPosture)
  let listener=actorProfile(18,Temperament.antsy,mobility=1.25,expressivity=1.25)
  let listening=dialoguePlan(professor,listener,lines)
  for emotion in Emotion:
    let reaction=dialoguePlan(professor,listener,lines,states=[feeling(emotion)])
    let sample=reaction.playAt(56000)
    doAssert (sample==listening.playAt(56000))==(emotion==Emotion.neutral)
    doAssert sample.speech.voice==0 and sample.speech.face[partLips]==0
    for tick in countup(0,120000,1000):reaction.playAt(tick).speech.face.validate()
  rejected actorProfile(1,mobility=NaN.float32)
  rejected actorProfile(1,expressivity=1.3)
  rejected feeling(Emotion.sad,-0.1)
  rejected feeling(Emotion.angry,NaN.float32)
  rejected anxious.during(0,0,1,2)
  rejected anxious.during(0,1,2,Inf.float32)
  echo "PASS reusable profiles, isolated scenes, overlapping states, neutral boundaries and seekable direction"
