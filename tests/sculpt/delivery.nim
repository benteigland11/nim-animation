## Same input times for raw and coarticulated versions. All times are samples.
import sculpt/[subtext,actorplan]
import ../../examples/performance/[direction,budget]

template rejected(op:untyped) =
  block:
    var caught=false
    try:discard op
    except ValueError:caught=true
    doAssert caught

block authoring:
  const vowels=speechTrack([(0,"a"),(7200,"u:"),(16000,"_")],19200)
  const soft=vowels.phrase(4800,understated)
  const strong=vowels.phrase(4800,emphatic)
  rejected vowels.phrase(-1,emphatic)
  rejected vowels.phrase(19200,emphatic)
  rejected vowels.phrase(0,emphatic,[0.1'f32])
  rejected heldReply(0,1000,950)
  doAssert soft.deliver(-30000)==default(DeliverySample)
  doAssert soft.deliver(36000)==default(DeliverySample)
  doAssert strong.deliver(7200).emphasis>soft.deliver(7200).emphasis
  doAssert strong.deliver(7200).face[partLips]>soft.deliver(7200).face[partLips]
  doAssert strong.deliver(4500).face[roundLips]>vowels.articulate(4500)[roundLips]
  echo "PASS early rounding, dynamic range and invalid cues"

for who in Role:
  let d=dialogue[who]
  let phrase=phrases[ord(who)]
  var closures=0
  for phone in d.phones:
    if phone.symbol in ["p","b","m"]:
      let contact=phrase.deliver(phone.tick).face
      doAssert contact[partLips]==0 and contact[seal]>=0.58'f32
      inc closures
  doAssert closures>0
  var prev,velocity,accel:array[2,float32]
  var peak=0'f32
  for t in countup(0,d.track.duration,240):
    let sample=phrase.deliver(t)
    sample.face.validate()
    doAssert sample.voice in 0'f32..1'f32
    for i,y in [d.track.articulate(t).shareAperture()[partLips],sample.face[partLips]]:
      let speed=y-prev[i]
      accel[i]+=abs(speed-velocity[i])
      velocity[i]=speed
      prev[i]=y
    peak=max(peak,sample.face[partLips])
  echo who," closures ",closures," jaw acceleration sum at 200 Hz ",accel," peak ",peak
  doAssert peak>0.10 and accel[1]<accel[0]
  let later=cuts[1]
  let earlier=cuts[0]
  for t in countup(0,d.track.duration,971):
    let mark=if who==professor:"firstLine" else:"reply"
    let off=earlier.atMark(mark)
    let shifted=later.atMark(mark)
    doAssert shifted-off==(if who==professor:0 else:replyDelay*2000)
    doAssert earlier.deliveryAt(who,t+off)==later.deliveryAt(who,t+shifted)

block interaction:
  let s=budget.score
  let stillSpeaking=s.atMark("firstLine")+dialogue[professor].track.duration-3000
  doAssert s.deliveryAt(archivist,stillSpeaking).inhale>0
  let prepare=s.atMark("edrin")+6*frameTicks
  let backDown=s.atMark("secondBuilding")-4*frameTicks
  let mid=(prepare+backDown) div 2
  let intake=s.deliveryAt(professor,mid)
  doAssert intake.face[partLips]>0.09 and intake.voice==0 and intake.inhale>0
  doAssert s.deliveryAt(professor,backDown+6500).face[seal]>0.2
  let original=blocking(Tick(mid))
  for f in countdown(359,0):
    let t=Tick(f*frameTicks)
    let actors=blocking(t)
    for actor in Role:
      let body=actors[actor].pose.body
      body.face.validate()
      # The staged actor measures PCM directly. The score's reference RMS
      # was rounded to five decimals before the stem was saved as PCM16.
      doAssert body.response.voicing==playersPlan[actor].playAt(int(t)).speech.voice
      doAssert abs(body.response.voicing-s.deliveryAt(actor,int(t)).voice)<0.0002
  doAssert blocking(Tick(mid))[professor].pose==original[professor].pose
  echo "PASS overlap, suppressed answer, 360 reverse seeks and vocal drive"
