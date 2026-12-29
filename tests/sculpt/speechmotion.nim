import sculpt/[speechmotion, subtext, tailoring]
import ../../examples/performance/[budget,direction]

template rejected(op:untyped) =
  block:
    var caught=false
    try: discard op
    except ValueError:caught=true
    doAssert caught

block score:
  const emphasis=inflect(24000,Inflection.insist)
  const line=speechMotion([emphasis])
  const reflected=speechMotion([emphasis],mirror=true)
  rejected inflect(-1,Inflection.offer)
  rejected inflect(0,Inflection.offer,NaN.float32)
  rejected speechMotion([emphasis,inflect(32000,Inflection.interject)])
  rejected speechMotion([emphasis,emphasis])
  rejected speechMotion([default(SpeechBeat)])
  doAssert line.postureAt(low(int))==default(SpeechPosture)
  doAssert line.postureAt(0)==default(SpeechPosture)
  doAssert line.postureAt(90000)==default(SpeechPosture)
  doAssert line.postureAt(20000).stance.incline>0
  doAssert line.postureAt(24500).stance.incline<line.postureAt(31000).stance.incline
  let base=blocking(Tick(0),false)[professor].pose
  let emphatic=line.postureAt(26500)
  let full=base.carrySpeech(emphatic)
  let quiet=base.carrySpeech(emphatic,nodShare=0)
  doAssert base.carrySpeech(emphatic,nodShare=1)==full
  doAssert quiet.body.head!=full.body.head and quiet.body.head!=base.body.head
  doAssert quiet.body.collar==full.body.collar
  doAssert quiet.mark==full.mark and quiet.body.face==full.body.face
  doAssert quiet.body.hinge==full.body.hinge
  for value in [-0.01'f32,1.01,NaN]:
    rejected base.carrySpeech(emphatic,nodShare=value)
  for tick in countup(0,90000,120):
    let a=line.postureAt(tick)
    let b=reflected.postureAt(tick)
    doAssert a.stance.turn == -b.stance.turn and a.stance.bank == -b.stance.bank
    doAssert a.stance.incline==b.stance.incline
    let posed=base.carrySpeech(a)
    doAssert posed.mark==base.mark and posed.body.face==base.body.face
    doAssert posed.body.hinge==base.body.hinge
    let origin=localPoint(0,0,0)
    let travel=apply(posed.body.collar,origin).rawVec3-apply(base.body.collar,origin).rawVec3
    doAssert length(travel-a.stance.shift)<1e-6
  echo "PASS cue checks, mirrored motion, trailing torso and shared collar travel"

block closeUps:
  for who in Role:
    let first=if who==professor:81 else:157
    let last=if who==professor:125 else:193
    var samples:array[2,seq[Vec3]]
    var span:array[2,float32]
    var shoulder,step:float32
    for f in first..last:
      let t=Tick(f*frameTicks)
      let old=blocking(t,false)[who]
      let actor=blocking(t)[who]
      doAssert old.pose.body.face==actor.pose.body.face
      doAssert old.pose.body.hinge==actor.pose.body.hinge
      shoulder=max(shoulder,length(actor.stance.shift))
      for i,p in [old.eyes.rawVec3,actor.eyes.rawVec3]:
        for q in samples[i]:span[i]=max(span[i],length(p-q))
        if i==1 and samples[i].len>0:step=max(step,length(p-samples[i][^1]))
        samples[i].add p
    echo who," eye midpoint excursion (mm) ",span[0]*1000," -> ",span[1]*1000,
      ", peak shoulder shift ",shoulder*1000,", max frame step ",step*1000
    doAssert span[1]>span[0]+0.012 and span[1]<0.09
    doAssert shoulder>0.010 and step<0.018
    for f in countdown(last,first):
      doAssert blocking(Tick(f*frameTicks))[who].eyes.rawVec3==samples[1][f-first]

block continuity:
  for f in 0..<frameCount:
    let t=Tick(f*frameTicks)
    let pairPose=blocking(t)
    let still=blocking(t,false)
    for who in Role:
      let actor=pairPose[who]
      if f<30 or f>=255:
        doAssert actor.stance==Stance() and actor.pose.body.head==still[who].pose.body.head
        # Allow the 120 ms cheek inertia kernel to finish after the last stroke.
        if f<30 or f>=258 or defined(directedGestures):doAssert actor.pose==still[who].pose
      if f in 156..230:
        doAssert length(actor.aim.rawVec3-pairPose[Role(1-ord(who))].eyes.rawVec3)<1e-5
      let old=still[who]
      doAssert actor.pose.body.face==old.pose.body.face
      doAssert actor.pose.body.response==old.pose.body.response
  echo "PASS 360 frames, moving partner eyelines, unchanged facial controls and clean rest"
