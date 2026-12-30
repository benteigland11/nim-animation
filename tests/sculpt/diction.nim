## The same 48 kHz plans must survive arbitrary timeline seeks.
import std/strutils
import sculpt/[speech, actorplan, cinema]
import ../../examples/outskirts/expression_study

const
  phones = [(0,"_"),(4800,"m"),(7440,"'aU"),(21360,"p"),(24720,"i:"),
            (32880,"v"),(37200,"'aI"),(48000,"b"),(49920,"oU"),(60240,"_")]
  length=76800
  original=expressiveSpeech(phones,length,0)
  enhanced=speechTrack(phones,length)
  plain=original.phrase(10000,emphatic)
  spoken=enhanced.phrase(10000,emphatic)
  zero=original.phrase(10000,emphatic)
  half=expressiveSpeech(phones,length,0.5).phrase(10000,emphatic)

static:
  doAssert enhanced==expressiveSpeech(phones,length)
  doAssert not compiles(block:
    const bad=expressiveSpeech(phones,length,1.5)
    discard bad)
  doAssert spoken.deliver(18000).face[roundLips]>spoken.deliver(9600).face[roundLips]+0.18
  doAssert spoken.deliver(44700).face[retract]>spoken.deliver(39000).face[retract]
  doAssert spoken.deliver(34000).face[seal]>0 and spoken.deliver(34000).face[seal]<lipContact
  doAssert spoken.deliver(34000).face[upperLipUp]>spoken.deliver(34000).face[lowerLipDown]
  doAssert spoken.deliver(70000).face==expression()

block effort:
  const vowel=[(0,"a"),(26400,"p"),(30000,"a"),(42000,"_")]
  let track=expressiveSpeech(vowel,48000)
  var normal,loud,pulse:array[100,float32]
  for i in 0..<85:
    normal[i]=0.115
    loud[i]=0.27
  for i in 20..34:pulse[i]=0.27
  let ordinary=track.phrase(36000,understated,normal)
  let projected=track.phrase(36000,understated,loud)
  let neutral=expressiveSpeech(vowel,48000,effort=0).phrase(36000,understated,loud)
  let stressed=track.phrase(36000,understated,pulse)
  let a=ordinary.deliver(14400)
  let b=projected.deliver(14400)
  # These two levels saturate the voicing cue equally.
  doAssert a.voice==b.voice and a.tongue==b.tongue
  doAssert b.face[partLips]>a.face[partLips]*1.25
  for u in [upperLipUp,lowerLipDown,innerL,narrowR,breatheL]:
    doAssert b.face[u]>a.face[u]
  for u in [seal,roundLips,corners,closeL,closeR]:
    doAssert b.face[u]==a.face[u]
  let restrained=expressiveSpeech(vowel,48000,effort=0).phrase(36000,understated,normal)
  doAssert neutral.deliver(14400)==restrained.deliver(14400)
  doAssert b.face[partLips]>neutral.deliver(14400).face[partLips]
  doAssert stressed.deliver(18240).face[narrowL]>0
  doAssert stressed.deliver(40000).face[narrowL]==0
  for i in countdown(48000,0,120):
    let pose=projected.deliver(i).face
    pose.validate()
    if pose[seal]>=lipContact:
      doAssert pose[partLips]==0 and pose[upperLipUp]==0 and pose[lowerLipDown]==0
  doAssert projected.deliver(14400)==b
  echo "PASS vocal effort above voicing saturation, contact, release and director override"

for bad in [-0.01'f32,1.01,NaN.float32]:
  var caught=false
  try:discard expressiveSpeech(phones,length,bad)
  except ValueError:caught=true
  doAssert caught

# No lost short phones, divisions by zero, or phantom emotion during rests.
let short=expressiveSpeech([(0,"t"),(1,"b"),(1,"m"),(2,"_"),(3,"i")],4).phrase(1,understated)
for t in -3..7:short.deliver(t).face.validate()
for (t,label) in phones:
  if label in ["m","b","p"]:
    for phase in -1000..1000:
      let contact=spoken.deliver(t+phase).face
      doAssert contact[seal]>=lipContact
      for unit in [partLips,upperLipUp,lowerLipDown,protrude,lipRollOut,retract]:
        doAssert contact[unit]==0, label & " " & $unit

block seek:
  var previous:Expression
  var replay:seq[Expression]
  for tick in countup(-24000,90000,48):
    let a=plain.deliver(tick)
    let b=spoken.deliver(tick)
    doAssert zero.deliver(tick)==a
    doAssert b.voice==a.voice and b.inhale==a.inhale and b.emphasis==a.emphasis
    doAssert b.face[seal]>=a.face[seal]
    let mid=half.deliver(tick).face
    let pose=b.face.resolveExpression
    for u in Muscle:
      doAssert abs(mid[u]-0.5*(a.face[u]+b.face[u]))<1e-6
      doAssert abs(pose[u]-previous[u])<0.055, $tick & " " & $u
    previous=pose
    replay.add pose
  for i in countdown(replay.high,0):
    doAssert spoken.deliver(i*48-24000).face.resolveExpression==replay[i]
  echo "PASS weighted diction, closure, smooth release and reverse seeks"

type Role=enum speaker,listener
let reading=Prosody(accents: @[VocalAccent(tick:10000,gesture:Inflection.offer,weight:1)])
for actor in studyCast:
  let key=actor.role.identityKey
  proc planFor(track:SpeechTrack,who:Role):ActorPlan =
    actorPlan(who,key,[actorLine(speaker,24000,reading,track)])
  let a=planFor(original,speaker)
  let b=planFor(enhanced,speaker)
  doAssert planFor(original,listener)==planFor(enhanced,listener)
  var different=false
  for tick in countup(0,length+42000,240):
    let x=a.playAt(tick)
    var y=b.playAt(tick)
    let face=y.speech.face
    for u in Muscle:
      if face[u]!=x.speech.face[u]:
        doAssert u in {partLips,seal,roundLips,corners,upperLipUp,lowerLipDown,
          upperStretch,lowerStretch,retract,protrude,lipRollOut}
        doAssert actor.role.supports(u)
        different=true
    y.speech.face=x.speech.face
    y.speech.tongue=x.speech.tongue
    doAssert y==x
  doAssert different

proc interior(actor:int,tick:int):int =
  let pose=spoken.deliver(tick).face
  proc shot(t:Tick):Exposure =
    result=studyShot(actor,t,pose,true)
    result.light=atelier()
    result.light.aperture=0
  let frame=expose(shot,0,take(240,1,4,height=238))
  for id in frame.image.labels:
    if id!=0 and "/mouth/" in frame.names[id.int-1].string:inc result

for i,name in studyNames:
  let closed=interior(i,21360)
  let open=interior(i,10560)
  echo name," visible mouth pixels on p / open vowel ",closed," / ",open
  doAssert closed<10 and open>40
