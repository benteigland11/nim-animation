## Included by speech.nim. Keep the recorded timing and acoustic drive. Fit
## vowel trajectories and consonant detail once, then sample in any order.
from std/algorithm import lowerBound
from std/math import sqrt

const dictionUnits = [partLips,roundLips,corners,upperLipUp,lowerLipDown,
                      protrude,retract,lipRollOut,upperStretch,lowerStretch]

func lipTarget(jaw:float32, round=0'f32, width=0'f32, lift=0'f32, drop=0'f32,
               reach=0'f32, roll=0'f32):Expression =
  result[partLips]=jaw
  result[roundLips]=round
  result[protrude]=reach
  result[lipRollOut]=roll
  # Lateral extension and a smile are different actions.
  result[corners]=width*0.34
  result[retract]=width*0.52
  result[upperStretch]=width*0.24
  result[lowerStretch]=width*0.14
  result[upperLipUp]=lift
  result[lowerLipDown]=drop

const
  openA=lipTarget(0.365,lift=0.105,drop=0.101,roll=0.058)
  frontE=lipTarget(0.21,width=0.33,lift=0.15,drop=0.068)
  highI=lipTarget(0.112,width=0.46,lift=0.128,drop=0.044)
  openO=lipTarget(0.285,0.395,lift=0.063,drop=0.086,reach=0.077,roll=0.086)
  highU=lipTarget(0.113,0.61,lift=0.031,drop=0.024,reach=0.186,roll=0.115)
  neutralVowel=lipTarget(0.175,width=0.085,lift=0.064,drop=0.041)

func trajectory(symbol:string):tuple[first,last:Expression] =
  let key=if symbol[0] in {',','\''}:symbol[1..^1] else:symbol
  case key
  of "aI":return (openA,highI)
  of "aU":return (openA,highU)
  of "eI":return (frontE,highI)
  of "oU":return (openO,highU)
  of "OI":return (openO,highI)
  of "e@","i@3":return (frontE,neutralVowel)
  of "U@":return (highU,neutralVowel)
  of "O@","o@":return (openO,neutralVowel)
  of "_","_:",";","m","p","b":return
  of "u:","U","w":result.first=highU
  of "O:","0","O2":result.first=openO
  of "a","aa","A:","A@","V":result.first=openA
  of "i","i:","I","I2","I#","j":result.first=highI
  of "E","a#":result.first=frontE
  of "@","@2","@-","@L":result.first=neutralVowel
  of "S","tS","dZ","Z","r","3","3:":
    result.first=lipTarget(0.115,0.295,lift=0.06,reach=0.12,roll=0.043)
  of "s","z":result.first=lipTarget(0.048,width=0.27,lift=0.098,drop=0.041)
  of "f","v":result.first=lipTarget(0.022,width=0.105,lift=0.139)
  of "D","T":result.first=lipTarget(0.085,width=0.11,lift=0.081,drop=0.064)
  else:result.first=lipTarget(0.085,width=0.075,lift=0.034,drop=0.016)
  result.last=result.first
  # Release a sustained sound slightly even if its phone label never changes.
  for u in dictionUnits:result.last[u]*=0.87

func tongueTarget(symbol:string,vowel:Expression):TonguePose =
  # Use the same two landmarks as the lips for gliding vowels. Consonants
  # can have identical lip targets but very different oral closures.
  template lift(t,b,d,a:float32):TonguePose =
    TonguePose(tip:t,blade:b,back:d,advance:a)
  let key=if symbol[0] in {',','\''}:symbol[1..^1] else:symbol
  case key
  of "T","D":lift(0.66,0.44,0.08,1)
  of "l","l=":lift(1,0.54,0.08,0.74)
  of "t","d","n","n=":lift(0.97,0.79,0.22,0.61)
  of "s","z":lift(0.46,0.83,0.26,0.8)
  of "S","Z","dZ","tS":lift(0.52,0.88,0.41,0.36)
  of "r","3","3:":lift(0.72,0.54,0.56,0.13)
  of "k","g","N":lift(0.03,0.26,1,0.05)
  of "_","_:",";","m","p","b":TonguePose()
  else:
    if vowel==highI:lift(0.22,0.88,0.42,0.83)
    elif vowel==frontE:lift(0.13,0.49,0.32,0.64)
    elif vowel==highU:lift(0.11,0.31,0.86,0.14)
    elif vowel==openO:lift(0.07,0.18,0.47,0.14)
    elif vowel==openA:lift(0.04,0.06,0.12,0.34)
    else:lift(0.12,0.29,0.28,0.43)

func expressiveSpeech*(phones:openArray[Phone],duration:int,amount=1'f32,
                       effort=1'f32,referenceRms=0.115'f32):SpeechTrack =
  ## Drop-in track for phrase/deliver and actorPlan. Zero is the original
  ## performance. No changes to acoustic cues, source ticks or raw articulate.
  ## Keep referenceRms fixed across a recording. Set effort=0 to keep the
  ## phonetic detail without the extra response to changes in vocal power.
  if not (amount>=0 and amount<=1):raise newException(ValueError,"Expected diction amount in [0,1]")
  if not (effort>=0 and effort<=1 and referenceRms>0 and referenceRms<=1):
    raise newException(ValueError,"Expected effort in [0,1] and a positive RMS reference up to one")
  result=speechTrack(phones,duration)
  if amount==0:return
  result.dictionAmount=amount
  result.effortAmount=effort
  result.referenceRms=referenceRms
  result.diction.add (0,expression(),TonguePose())
  for i,p in phones:
    let stop=if i==phones.high:duration else:phones[i+1].tick
    let span=stop-p.tick
    if span==0:continue
    if shape(p.symbol)[seal]>=lipContact:result.contacts.add p.tick
    # eSpeak can insert a tiny silence at a word boundary.
    if p.symbol in ["_","_:"] and span<720:continue
    let (first,last)=trajectory(p.symbol)
    let attack=p.tick+min(span div 5,960)
    let release=stop-min(span div 5,1440)
    let onset=(attack,first,tongueTarget(p.symbol,first))
    if attack==result.diction[^1].tick:result.diction[^1]=onset
    else:result.diction.add onset
    if release>attack and release<stop:result.diction.add (release,last,tongueTarget(p.symbol,last))
  result.diction.add (duration,expression(),TonguePose())

func targetAt(track:SpeechTrack,t:int,tongue:var TonguePose):Expression =
  if t<0 or t>=track.duration:return
  var lo=0
  var hi=track.diction.high
  while hi-lo>1:
    let mid=(lo+hi) div 2
    if track.diction[mid].tick<=t:lo=mid
    else:hi=mid
  let a=track.diction[lo]
  let b=track.diction[hi]
  let u=ease(0,float32(b.tick-a.tick),float32(t-a.tick))
  tongue=a.tongue
  for dst,y in fields(tongue,b.tongue):dst+=(y-dst)*u
  for k in dictionUnits:result[k]=a.pose[k]+(b.pose[k]-a.pose[k])*u

func contactAt(track:SpeechTrack,tick:int):float32 =
  # A 42 ms plateau covers the nearest 24 fps sample at every possible
  # phase. Extend only contact, never the acoustic cue or the whole jaw.
  let i=track.contacts.lowerBound(tick)
  var distance=2400
  if i>0:distance=min(distance,tick-track.contacts[i-1])
  if i<track.contacts.len:distance=min(distance,track.contacts[i]-tick)
  lipContact*(1-ease(1008,2400,float32(distance)))

func vocalDrive(plan:Phrasing,tick:int):tuple[mouth,face:float32] =
  # Read the original 10 ms measurements before the voicing gate saturates.
  # The mouth prepares a syllable. Lid and brow tension build over a phrase.
  # Absolute sampling keeps the curves identical across cuts and reverse seeks.
  if plan.levels.len==0 or plan.track.effortAmount==0:return
  const
    articulation=cueKernel(15,-5,2,8)
    tension=cueKernel(43,-25,-4,22)
  func sample(levels:openArray[float32],i:int):float32 =
    if i>=0 and i<levels.len:levels[i] else:0'f32
  let base=if tick<0:(tick-479) div 480 else:tick div 480
  let blend=(tick-base*480).float32/480
  template power(kernel,first:untyped):float32 =
    block:
      var sum=0'f32
      for i,w in kernel.weights:
        let at=base+first+i
        let level=sample(plan.levels,at)*(1-blend)+sample(plan.levels,at+1)*blend
        let x=min(2.5'f32,level/plan.track.referenceRms)
        sum+=w*x*x
      sqrt(sum/kernel.total)
  let fast=power(articulation,-5)
  let slow=power(tension,-25)
  # Preserve ordinary speech. Ease soft vowels down and reserve headroom
  # above conversational volume for projected syllables.
  result.mouth=plan.track.effortAmount*(0.54*ease(0.58,1.94,fast)-
    0.15*ease(0.04,0.24,fast)*(1-ease(0.24,0.70,fast)))
  result.face=plan.track.effortAmount*ease(0.65,1.62,slow)

func shapeDiction(plan:Phrasing,tick:int,s:var DeliverySample) =
  template track:untyped=plan.track
  # Short lip window, broader jaw window. Round into the next syllable before
  # the mandible arrives. Never borrow extra aperture across a closed stop.
  var target:Expression
  const
    lips=cueKernel(11,-4,0,4)
    jaw=cueKernel(11,-4,1,6)
    forward=cueKernel(11,-4,2,5)
  for i in 0..10:
    var tongue:TonguePose
    let pose=track.targetAt(tick+(i-4)*480,tongue)
    for dst,x in fields(s.tongue,tongue):
      dst+=x*(lips.weights[i]/lips.total)
    for k in dictionUnits:
      let weight=case k
        of partLips:jaw.weights[i]/jaw.total
        of protrude,roundLips,lipRollOut:forward.weights[i]/forward.total
        else:lips.weights[i]/lips.total
      target[k]+=pose[k]*weight
  let contact=max(s.face[seal],track.contactAt(tick))
  let freedom=1-ease(0.12,lipContact,contact)
  for dst in fields(s.tongue):dst*=track.dictionAmount*freedom
  s.face[seal]+=track.dictionAmount*(contact-s.face[seal])
  let effort=0.78+0.28*s.voice+0.17*s.emphasis
  let drive=plan.vocalDrive(tick)
  let vowel=ease(0.05,0.18,target[partLips])*freedom
  for k in dictionUnits:
    let weight=if k==partLips:0.73'f32 else:0.88'f32
    let scale=if k in {protrude,lipRollOut,roundLips}:0.85+0.15*effort else:effort
    var goal=target[k]*scale*freedom
    # More travel on open vowels, without spreading rounded vowels into a
    # smile or pulling a labiodental away from the upper teeth.
    case k
    of partLips,lowerLipDown:goal*=1+vowel*drive.mouth
    of upperLipUp,upperStretch,lowerStretch,retract:goal*=1+0.58*vowel*drive.mouth
    else:discard
    if k==partLips:goal+=0.038*s.inhale*freedom
    let full=(s.face[k]+weight*(goal-s.face[k]))*(1-ease(0.40,lipContact,contact))
    s.face[k]+=track.dictionAmount*(full-s.face[k])
  # Recruit the lower lids, brow and nostrils without prescribing a mood.
  let load=track.dictionAmount*drive.face
  template recruit(unit:static[Muscle],gain:static[float32]) =
    s.face[unit]+=(1-s.face[unit])*gain*load
  recruit(narrowL,0.23'f32)
  recruit(narrowR,0.20'f32)
  recruit(innerL,0.22'f32)
  recruit(innerR,0.19'f32)
  recruit(breatheL,0.24'f32)
  recruit(breatheR,0.24'f32)
