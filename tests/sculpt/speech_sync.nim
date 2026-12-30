## One recorded pause, checked against both cast speech paths.
import std/math
import sculpt/[speech,actorplan,laughter]

func recording(gain:float32):array[100,float32] =
  for i in 0..99:
    result[i]=gain*(if i in 30..69 and i notin 48..51:1'f32 else:0.01'f32)

const
  phones=[(0,"n"),(12000,"'oU")]
  words=[(0,48000,0,48000)]
  soft=recording(0.008)
  loud=recording(0.22)
  fit=phones.fitWords(words,48000,soft)

static:
  doAssert fit == @[(0,"_"),(12480,"n"),(18120,"'oU"),(35040,"_")]
  doAssert phones.fitWords(words,48000,loud)==fit
  doAssert phones.fitWords(words,48000) == @phones
  doAssert not compiles(block:
    const bad=phones.fitWords(words,48000,[1'f32])
    discard bad)

# Validate original windows even when trimming would have hidden the overlap.
var rejected=false
try:discard phones.fitWords([(0,12000,0,42000),(12000,48000,40000,48000)],48000,loud)
except ValueError:rejected=true
doAssert rejected

template checkReading(makeTrack:untyped) =
  block:
    # A sustained phone that spans real pauses still follows the recording.
    let track=makeTrack([(0,"a")],48000)
    let plan=track.phrase(20000,emphatic,soft)
    let quiet=plan.deliver(6000)
    doAssert quiet.face[partLips]==0 and quiet.face[upperLipUp]==0
    doAssert quiet.face[lowerLipDown]==0 and quiet.face[corners]==0
    doAssert plan.deliver(42000).face[partLips]==0
    doAssert plan.deliver(-11000).face[partLips]>0 # inhale
    doAssert plan.deliver(24000).face[partLips]>0.10 # brief dip
    doAssert plan.deliver(6000)==quiet
    doAssert track.phrase(20000,emphatic).deliver(6000).face[partLips]>0.08
    for symbol in ["m","p","b"]:
      let stops=makeTrack([(0,"a"),(24000,symbol),(24240,"a")],48000)
      let line=stops.phrase(20000,understated,loud)
      for phase in -1000..1000:
        let f=line.deliver(24000+phase).face
        doAssert f[seal]>=lipContact and f[partLips]==0
        doAssert f[upperLipUp]==0 and f[lowerLipDown]==0
      doAssert line.deliver(28800).face[partLips]>0.05
checkReading(speechTrack)
when not defined(sculptProduction):checkReading(expressiveSpeech)

type Role=enum speaker,listener
let
  silent=default(array[100,float32])
  ending=speechTrack([(0,"a"),(35000,"m"),(40000,"_")],48000)
  one=actorLine(speaker,9000,Prosody(),ending,silent)
  two=actorLine(speaker,58000,Prosody(),ending,soft)
  plan=actorPlan(speaker,1,[one,two])
doAssert plan.playAt(44000).speech.face[seal]>=lipContact
doAssert plan.playAt(44000).speech.inhale==0
doAssert plan.playAt(44000).speech.face[partLips]==0
doAssert plan.playAt(45000).speech==actorPlan(speaker,1,[one]).playAt(45000).speech
echo "PASS recorded pauses, trim, soft syllables, brief stops at all frame phases and overlapping preparation"

block recordedDefault:
  # Move a fricative-to-vowel boundary by 100 ms without changing either
  # segment's gain or duration of the line. RMS alone cannot detect this.
  proc takeAt(edge:int):Prosody =
    var pcm=newSeq[float32](24000)
    for i in 0..<pcm.len:
      let frequency=if i<edge:6800.0 else:200.0
      pcm[i]=float32(0.12*sin(2*PI*frequency*float(i)/48000))
    inferSpeech(pcm)
  let early=takeAt(9600)
  let late=takeAt(14400)
  let cues=[(0,"s"),(12000,"a")]
  let spans=[(0,24000,0,24000)]
  let a=cues.fitWords(spans,24000,early.levels,early.frication)
  let b=cues.fitWords(spans,24000,late.levels,late.frication)
  doAssert abs(a[1].tick-9600)<=960 and abs(b[1].tick-14400)<=960
  doAssert abs(early.levels[25]-late.levels[25])<0.001
  let fitted=actorLine(speaker,10000,early,cues,spans)
  let saved=recordedSpeech(early,cues,spans)
  doAssert saved.sampleCount==24000 and fitted==actorLine(speaker,10000,saved)
  let first=actorPlan(speaker,5,[fitted])
  let second=actorPlan(speaker,5,[actorLine(speaker,10000,late,cues,spans)])
  let before=first.playAt(22000).speech
  doAssert before.face[partLips]>second.playAt(22000).speech.face[partLips]+0.1
  doAssert before.tongue.tip>0 and before.tongue.back>0
  doAssert first.playAt(22000).speech==before
  # Overlapping markers and tiny words must never move out of order.
  let tiny=[(0,"_"),(0,"s"),(1,"a"),(2,"m"),(3,"a")]
  let fittedTiny=tiny.fitWords([(0,2,0,2),(2,4,2,4)],24000,late.levels,late.frication)
  doAssert fittedTiny[0..3] == @[(0,"_"),(0,"s"),(1,"a"),(2,"m")]
  let quiet=inferSpeech(newSeq[float32](24000))
  let muted=actorPlan(speaker,5,[actorLine(speaker,0,quiet,speechTrack([(0,"a")],24000))])
  doAssert muted.playAt(12000).speech.face[partLips]==0
  echo "PASS equal-power S to A detected at ",a[1].tick div 48," and ",b[1].tick div 48," ms"

block layeredDirection:
  # An acting accent may span a pause and a laugh. Only recorded lines own
  # the jaw. Listener, rehearsal and reaction motion must remain independent.
  let smile=expression(jaw=0.33,smile=0.64,narrow=0.3)
  var held=ActingPose()
  held.body.face=smile
  let quiet=plan.playAt(24000)
  let paused=held.carrySpeech(quiet).body.face
  doAssert paused[partLips]==0 and paused[corners]==smile[corners]
  doAssert paused[narrowL]==smile[narrowL]
  let chuckling=quiet.laughing(LaughSample(jaw:0.6,squeeze:0.42))
  doAssert chuckling.speech.face[partLips]>0
  doAssert held.carrySpeech(chuckling).body.face[partLips]==chuckling.speech.face[partLips]
  let stopped=plan.playAt(44000).laughing(LaughSample(jaw:1,squeeze:0.7))
  doAssert stopped.speech.face[seal]>=lipContact
  doAssert stopped.speech.face[partLips]==0 and stopped.speech.face[narrowR]>0
  let talk=plan.playAt(76000)
  doAssert talk.speech.face[partLips]>0.05
  doAssert held.carrySpeech(talk).body.face[partLips]==talk.speech.face[partLips]
  let rehearsal=actorPlan(speaker,1,[actorLine(speaker,9000,Prosody(),ending)])
  let audience=actorPlan(listener,2,[one,two])
  for sample in [rehearsal.playAt(24000),audience.playAt(24000),plan.playAt(125000)]:
    doAssert held.carrySpeech(sample).body.face==smile
  held.body.response=Reaction(startle:1)
  doAssert held.carrySpeech(quiet).body.face[partLips]==held.body.response.reflexOpening
  doAssert ActingPose().carrySpeech(talk).body.face[partLips]==0
  echo "PASS recorded jaw priority, independent smile, acoustic laugh, listener and rehearsal"
