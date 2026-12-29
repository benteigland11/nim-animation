## No transcript is passed to any inference call.
import std/math
import sculpt/[prosody,subtext,tailoring]
import ../../cg/data_speech_prosody_nim/src/speech_prosody_lib
import ../../examples/performance/[budget,direction]

template rejected(op:untyped) =
  block:
    var caught=false
    try:discard op
    except ValueError:caught=true
    doAssert caught

func sweep(rising:bool,gain=1.0):seq[float32] =
  # Same envelope, opposite pitch trajectories.
  result=newSeq[float32](48000)
  var phase=0.0
  for i in 0..<result.len:
    let x=(i.float/48000-0.5)
    phase+=2*PI*(165+(if rising:140.0 else: -140.0)*x)/48000
    result[i]=float32(gain*0.45*exp(-80*x*x)*sin(phase))

block acoustics:
  rejected readDelivery("bad")
  rejected inferSpeech([],spacingMs=1)
  rejected inferSpeech([],strength=NaN.float32)
  doAssert inferSpeech(newSeq[float32](48000)).accents.len==0
  let up=inferSpeech(sweep(true))
  let down=inferSpeech(sweep(false))
  let soft=inferSpeech(sweep(true,0.25))
  echo "rise ",up.accents," fall ",down.accents
  doAssert up.accents.len==1 and down.accents.len==1
  doAssert up.accents[0].slope>1 and down.accents[0].slope < -1
  doAssert up.accents[0].gesture!=down.accents[0].gesture
  doAssert soft.accents==up.accents
  doAssert up.pause.past==0 and up.answerPause().postureAt(24000)==default(SpeechPosture)

block retake:
  const bytes=staticRead("../../examples/performance/readings/corin.wav")
  let sound=monoPcm16(bytes)
  rejected readDelivery(bytes,expectedSamples=sound.samples.len-1)
  let initial=inferSpeech(sound.samples)
  let gap=initial.pause
  doAssert gap.first>0 and gap.past-gap.first>14400
  # Extend just the silence. Earlier accents stay put and later ones move
  # by the inserted duration, with no word times or film frame rounding.
  const extra=14400
  let cut=(gap.first+gap.past) div 2
  let longer=sound.samples[0..<cut] & newSeq[float32](extra) & sound.samples[cut..^1]
  let edited=inferSpeech(longer)
  doAssert edited.pause.first==gap.first and edited.pause.past==gap.past+extra
  doAssert edited.accents.len==initial.accents.len
  for i,a in initial.accents:
    doAssert edited.accents[i].tick==a.tick+(if a.tick>cut:extra else:0)
    doAssert a.gesture==edited.accents[i].gesture
  doAssert edited.answerPause().postureAt(cut+extra div 2)==initial.answerPause().postureAt(cut)
  echo "PASS 300 ms pause edit retimed the listener and all later gestures"

when not defined(directedGestures):
  for plan in readings:
    doAssert plan.accents.len in 2..8
    for i,a in plan.accents:
      if i>0:doAssert a.tick-plan.accents[i-1].tick>=460*48
      doAssert a.weight>0 and a.weight<=1
      doAssert a.gesture!=Inflection.deny
    echo plan.accents
  for f in countdown(359,0):
    let t=Tick(f*frameTicks)
    let moving=blocking(t)
    let still=blocking(t,false)
    for who in Role:
      let pose=moving[who].pose
      doAssert pose.body.face==still[who].pose.body.face
      doAssert pose.body.response==still[who].pose.body.response
      if f<29 or f>=258:doAssert pose==still[who].pose
      if f in 156..230:
        doAssert length(moving[who].aim.rawVec3-moving[Role(1-ord(who))].eyes.rawVec3)<1e-5
  echo "PASS automatic gestures, partner targets, articulation and return to rest"
