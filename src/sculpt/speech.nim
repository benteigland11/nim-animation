## Time-aligned speech shapes for the cast's jaw and three lip controls.
## The clock uses source-local 48 kHz ticks. Zero-duration phones are skipped.
from std/algorithm import lowerBound
import ./acting
from ./dentition import TonguePose
from ../../cg/data_performance_cues_nim/src/performance_cues_lib import cueKernel
export acting

type
  Phone* = tuple[tick:int, symbol:string]
  WordWindow* = tuple[first,past,onset,release:int]
  Mouth = array[partLips..corners,float32]
  SpeechTrack* = object
    duration*:int
    contacts:seq[int]
    keys:seq[tuple[tick:int, pose:Mouth]]
    diction:seq[tuple[tick:int, pose:Expression,tongue:TonguePose]]
    dictionAmount:float32
    effortAmount,referenceRms:float32

func speechFloor(levels:openArray[float32],duration:int):float32 =
  ## Dry 25 ms RMS windows centred every 480 samples. A fraction of the
  ## reading's peak keeps soft performances usable without a per-actor trim.
  if levels.len!=0 and levels.len!=(duration-1) div 480+1:
    raise newException(ValueError,"Expected one speech level per 480 ticks")
  var peak=0'f32
  for x in levels:
    if not (x>=0 and x<=1):raise newException(ValueError,"Invalid speech level")
    peak=max(peak,x)
  max(1e-6'f32,min(0.014'f32,peak*0.05'f32))

func soundingSpan(w:WordWindow,levels:openArray[float32],floor:float32):WordWindow =
  ## A transcriber can include the entire preceding pause in a word.
  ## Trim only sustained quiet at the edges. Keep room for an unvoiced
  ## attack and release, and never move a phone across a word boundary.
  result=w
  if levels.len==0:return
  var first= -1
  var last= -1
  for i in (w.onset+479) div 480..<(w.release+479) div 480:
    if levels[i]>=floor:
      if first<0:first=i*480
      last=i*480
  if last-first<960:return
  if first-w.onset>=3840:result.onset=first-1920
  if w.release-last>=3840:result.release=last+1920

type SoundClass = enum unknown, vowel, fricative, stop, sonorant, rest

func soundClass(symbol:string):SoundClass =
  let key=if symbol[0] in {',','\''}:symbol[1..^1] else:symbol
  case key
  of "s","z","S","Z","tS","dZ","f","v","T","D","h":fricative
  of "p","b","t","d","k","g":stop
  of "m","n","N","n=","l","l=","r","w","j":sonorant
  of "_","_:",";":rest
  of "a","A:","aa","V","aI","aU","eI","oU","OI","e@","i@3","U@","O@","o@",
     "A@","u:","U","O:","0","O2","i","i:","I","I2","I#","E","a#","@","@2",
     "@-","@L","3","3:":vowel
  else:unknown

func refineWord(phones:var seq[Phone],first,past:int,levels,frication:openArray[float32],
                floor:float32) =
  # Viterbi search on a 10 ms grid about each rehearsal boundary. Pin both
  # word edges and the ordinal sequence. The zero-displacement path is always
  # legal, including for coincident markers in the source.
  const radius=8
  type Costs=array[-radius..radius,float32]
  let count=phones.len-first
  if count<2 or frication.len==0:return
  let onset=phones[first].tick
  var back=newSeq[array[-radius..radius,int]](count)
  var costs:Costs
  for j in -radius..radius:costs[j]=if j==0:0'f32 else:Inf.float32
  for i in 0..<count:
    let a=phones[first+i]
    let b=if i+1<count:phones[first+i+1].tick else:past
    let kind=soundClass(a.symbol)
    let span=b-a.tick
    let lower=max(onset,a.tick-radius*480)
    let upper=min(past,b+radius*480)
    let origin=(lower+479) div 480
    var prefix= @[0'f32]
    for k in origin..<(upper+479) div 480:
      let active=ease(floor*0.6,floor*1.8,levels[k])
      let loud=ease(floor,floor*6,levels[k])
      let hiss=frication[k]
      let score=case kind
        of vowel:active*(1-hiss)*(0.55'f32+0.45'f32*loud)
        of fricative:active*hiss
        of stop:0.75'f32*(1-active)+0.25'f32*hiss
        of sonorant:active*(1-hiss)*(0.74'f32-0.24'f32*loud)
        of rest:1-active
        of unknown:0.5'f32
      prefix.add prefix[^1]+score
    var next:Costs
    for j in -radius..radius:
      next[j]=Inf.float32
      let right=b+j*480
      if right<lower or right>upper or (i==count-1 and j!=0):continue
      for h in -radius..radius:
        if costs[h]==Inf.float32:continue
        let left=a.tick+h*480
        # Keep zero-length events coincident. Other phones retain at least
        # a third of their length and may at most double plus one hop.
        if span==0 and h!=j:continue
        if right-left<max(1,span div 3) and span>0:continue
        if right-left>span*2+480:continue
        let evidence=prefix[(right+479) div 480-origin]-prefix[(left+479) div 480-origin]
        let penalty=0.045'f32*float32(j*j)+0.024'f32*float32((j-h)*(j-h))
        let cost=costs[h]+penalty-evidence
        if cost<next[j]:
          next[j]=cost
          back[i][j]=h
    costs=next
  var offset=0
  for i in countdown(count-1,0):
    offset=back[i][offset]
    phones[first+i].tick+=offset*480

func fitWords*(phones:openArray[Phone],windows:openArray[WordWindow],duration:int,
               levels:openArray[float32]=[],frication:openArray[float32]=[]):seq[Phone] =
  ## Map each half-open rehearsal word [first,past) into the recorded
  ## [onset,release). Both clocks use local 48 kHz samples. Exclude
  ## rehearsal gaps and insert real rests, even during long hesitations.
  if windows.len==0 or duration<=0:
    raise newException(ValueError,"Expected recorded words")
  var previous= -1
  for p in phones:
    if p.tick<0 or p.tick<previous or p.symbol.len==0:
      raise newException(ValueError,"Unordered or invalid rehearsal phone")
    previous=p.tick
  let floor=speechFloor(levels,duration)
  if frication.len>0 and frication.len!=levels.len:
    raise newException(ValueError,"Frication and levels need the same sample clock")
  for x in frication:
    if not (x>=0 and x<=1):raise newException(ValueError,"Invalid frication level")
  var cursor,src,dst,previousEnd:int
  for w in windows:
    if w.first<src or w.past<=w.first or w.onset<previousEnd or
        w.release<=w.onset or w.release>duration:
      raise newException(ValueError,"Invalid or overlapping word window")
    previousEnd=w.release
    let fitted=w.soundingSpan(levels,floor)
    if fitted.onset>dst:result.add (dst,"_")
    while cursor<phones.len and phones[cursor].tick<w.first:inc cursor
    if cursor==phones.len or phones[cursor].tick>=w.past:
      raise newException(ValueError,"Missing rehearsal word")
    if phones[cursor].tick>w.first:result.add (fitted.onset,"_")
    let first=result.len
    while cursor<phones.len and phones[cursor].tick<w.past:
      let p=phones[cursor]
      let phase=(p.tick-w.first)/(w.past-w.first)
      result.add (fitted.onset+int(phase*float(fitted.release-fitted.onset)),p.symbol)
      inc cursor
    result.refineWord(first,fitted.release,levels,frication,floor)
    src=w.past
    dst=fitted.release
  if dst<duration:result.add (dst,"_")

func shape(symbol:string):Mouth =
  ## eSpeak English mnemonics. An unclassified consonant uses a small aperture.
  let key=if symbol.len>1 and symbol[0] in {',','\''}:symbol[1..^1] else:symbol
  case key
  of "_","_:": discard
  of "p","b","m": result[seal]=lipContact
  of "f","v": result=[0.055'f32,0.31,0.0,0.08]
  of "u:","U","w","oU","O:","0": result=[0.195'f32,0,0.6,0]
  of "O@","o@": result=[0.27'f32,0,0.36,0]
  of "A@": result=[0.32'f32,0,0.02,0.04]
  of "r","3","3:","dZ","S","tS": result=[0.15'f32,0,0.28,0]
  of "I","I2","i:","i","eI": result=[0.195'f32,0,0,0.28]
  of "A:","aa","V","a","aI","aU": result=[0.355'f32,0,0,0.04]
  of "E","a#","@": result=[0.26'f32,0,0,0.13]
  else: result=[0.09'f32,0,0,0.055]

func baseTrack(phones:openArray[Phone],duration:int):SpeechTrack =
  if duration<=0 or phones.len==0: raise newException(ValueError,"Empty speech track")
  result.duration=duration
  result.keys.add (0,default(Mouth))
  for i,p in phones:
    let stop=if i==phones.high: duration else: phones[i+1].tick
    if p.tick<0 or stop<p.tick or stop>duration or p.symbol.len==0:
      raise newException(ValueError,"Invalid phone at " & $p.tick)
    let span=stop-p.tick
    if span==0: continue
    let pose=shape(p.symbol)
    if pose[seal]>=lipContact:result.contacts.add p.tick
    let peak=if pose[seal]>0.5: p.tick else: p.tick+min(span div 3,1250)
    if peak==result.keys[^1].tick: result.keys[^1].pose=pose
    else: result.keys.add (peak,pose)
    # Keep a steady centre in long vowels or rests, and anticipate the next phone.
    let last=stop-min(span div 2,1850)
    if last>peak: result.keys.add (last,pose)
  result.keys.add (duration,default(Mouth))

func articulate*(track:SpeechTrack,tick:int):Expression =
  ## Pure binary seek with smooth transitions between the two adjacent poses.
  if tick<0 or tick>=track.duration: return
  var lo=0
  var hi=track.keys.high
  while hi-lo>1:
    let mid=(lo+hi) div 2
    if track.keys[mid].tick<=tick: lo=mid
    else: hi=mid
  let a=track.keys[lo]
  let b=track.keys[hi]
  let t=(tick-a.tick).float32/(b.tick-a.tick).float32
  let u=t*t*(3-2*t)
  for k in partLips..corners:
    result[k]=a.pose[k]+(b.pose[k]-a.pose[k])*u

func shareAperture*(face:Expression,lipShare=0.36'f32):Expression =
  ## Route part of a speech cue to the lips. Closed consonants stay shut.
  ## The mandible leads rounded vowels, the upper lip leads spread vowels.
  face.validate()
  if not (lipShare>=0 and lipShare<=1):raise newException(ValueError,"Expected a lip share in [0,1]")
  result=face
  let lift=face[partLips]*lipShare*(1-face[seal])*(1-face[roundLips])
  result[partLips]-=lift
  result[upperLipUp]=min(1'f32,face[upperLipUp]+lift*(1+face[corners]))
  result[lowerLipDown]=min(1'f32,face[lowerLipDown]+lift*0.48)

type
  SpeechIntent* = enum understated, emphatic
  Phrasing* = object
    focus,lead:int
    strength:float32
    levels,support:seq[float32]
    track:SpeechTrack
  DeliverySample* = object
    face*:Expression
    tongue*:TonguePose
    inhale*,breath*,voice*,emphasis*,dip*:float32

func contactAt(track:SpeechTrack,tick:int):float32 =
  # A 42 ms plateau covers the nearest 24 fps sample at every possible
  # phase. Extend only contact, never the acoustic cue or the whole jaw.
  let i=track.contacts.lowerBound(tick)
  var distance=2400
  if i>0:distance=min(distance,tick-track.contacts[i-1])
  if i<track.contacts.len:distance=min(distance,track.contacts[i]-tick)
  lipContact*(1-ease(1008,2400,float32(distance)))

func speechSupport(levels:openArray[float32],floor:float32):seq[float32] =
  ## Open slightly ahead of audible energy, coast over short stops and
  ## relax in longer pauses. A max envelope avoids pumping between syllables.
  result=newSeq[float32](levels.len)
  for i,x in levels:
    let active=ease(floor*0.6,floor*1.6,x)
    if active==0:continue
    for j in max(0,i-8)..min(levels.high,i+7):
      let distance=abs(j-i).float32
      let weight=if j<i:1-ease(3,8,distance) else:1-ease(2,7,distance)
      result[j]=max(result[j],active*weight)

func supportAt(plan:Phrasing,tick:int):float32 =
  if plan.support.len==0:return 1
  let t=clamp(tick,0,plan.track.duration-1)
  let i=t div 480
  let u=(t mod 480).float32/480
  plan.support[i]*(1-u)+plan.support[min(i+1,plan.support.high)]*u

func phrase*(track:SpeechTrack,focus:int,intent:SpeechIntent,levels:openArray[float32]=[],
             lead=22560):Phrasing =
  ## Source-local focus and preparation in 48 kHz ticks. The optional RMS
  ## track is centred at 10 ms intervals. Validate once in NimVM or at load.
  if track.duration<=0 or focus<0 or focus>=track.duration or lead notin 4800..96000:
    raise newException(ValueError,"Invalid phrase focus or preparation")
  let floor=speechFloor(levels,track.duration)
  result=Phrasing(track:track,focus:focus,lead:lead,levels: @levels,
    support:speechSupport(levels,floor),
    strength:if intent==emphatic:1'f32 else:0.62'f32)

func envelope(t,first,peak,hold,past:int):float32 {.inline.} =
  if t<=first or t>=past:return 0
  if t<peak:return ease(0, float32(peak-first),float32(t-first))
  if t<=hold:return 1
  ease(0,float32(past-hold),float32(past-t))

func heldReply*(tick,prepare,interrupted:int):DeliverySample =
  ## The listener takes air to speak, then closes the lips as the other
  ## actor resumes. No phoneme or voiced sound is emitted.
  if interrupted-prepare<4800:raise newException(ValueError,"Reply needs time to form")
  let middle=prepare+(interrupted-prepare) div 2
  result.inhale=envelope(tick,prepare,middle,middle,interrupted)
  result.breath=envelope(tick,prepare,middle,interrupted,interrupted+18000)
  let part=envelope(tick,prepare,middle,interrupted-2000,interrupted+4300)
  let stop=envelope(tick,interrupted-1200,interrupted+5100,interrupted+8500,interrupted+22000)
  result.face=expression(jaw=0.132*part,inhale=0.21*result.inhale,press=0.24*stop,concern=0.17*part)
  result.dip=0.42*stop-0.38*part

func loudness(plan:Phrasing,t:int):float32 =
  if t<0 or t>=plan.track.duration:return
  if plan.levels.len==0:return min(1'f32,plan.track.articulate(t)[partLips]*4)
  let i=t div 480
  let u=float32(t mod 480)/480
  let rms=plan.levels[i]*(1-u)+plan.levels[min(plan.levels.high,i+1)]*u
  ease(0.001,0.115,rms)

include ./diction

func speechTrack*(phones:openArray[Phone],duration:int):SpeechTrack =
  ## One articulation rig for every cast, including production and previews.
  expressiveSpeech(phones,duration)

func deliver*(plan:Phrasing,tick:int):DeliverySample =
  ## Independent jaw and rounding kernels. Positive offsets look ahead.
  ## Reconstruct from the source on every seek so edits need no warmup.
  if tick < -plan.lead or tick>=plan.track.duration+12000:return
  result.inhale=envelope(tick,-plan.lead,-plan.lead div 2,-plan.lead div 3,0)
  result.breath=envelope(tick,-plan.lead,-plan.lead div 4,0,plan.track.duration)
  result.emphasis=plan.strength*envelope(tick,plan.focus-8400,plan.focus+2400,
    plan.focus+4400,plan.focus+14300)
  result.dip=result.emphasis-0.56*plan.strength*envelope(tick,plan.focus-19000,
    plan.focus-6400,plan.focus-5300,plan.focus+3500)
  const
    start= -6
    jawFilter=cueKernel(17,start,1,8)
    roundFilter=cueKernel(17,start,4,7)
    powerFilter=cueKernel(17,start,-1,6)
  var jaw,spread,rounding,lip,level:float32
  for i,w in jawFilter.weights:
    let k=start+i
    let at=tick+k*480
    let face=plan.track.articulate(at)
    # The jaw carries through intervening consonants. Lip contact has a
    # separate, earlier and shorter envelope independent of this average.
    jaw+=w*face[partLips]
    spread+=w*face[corners]
    rounding+=roundFilter.weights[i]*face[roundLips]
    if k in 0..5:lip=max(lip,face[seal]*(1-0.035*k.float32*k.float32))
    if powerFilter.weights[i]>0:level+=powerFilter.weights[i]*plan.loudness(at)
  # Make even a brief recorded stop visible at the nearest 24 fps sample
  # in both production and detailed performances.
  lip=max(lip,plan.track.contactAt(tick))
  result.voice=level/powerFilter.total
  let strength=0.62+0.31*result.voice+0.23*result.emphasis
  let open=if lip>=lipContact:0'f32 else:(jaw/jawFilter.total*strength+0.038*result.inhale)*(1-min(1'f32,lip/lipContact))
  result.face=expression(jaw=open,press=lip,purse=rounding/roundFilter.total,
    smile=spread/jawFilter.total*strength,inhale=0.18*result.inhale+0.08*result.voice).shareAperture()
  result.face[innerL]=0.17*result.emphasis
  result.face[innerR]=0.10*result.emphasis
  plan.shapeDiction(tick,result)
  # Apply to speech before acting is layered. Keep the preparatory breath,
  # nonverbal expressions and lip seals independent of the voice level.
  let support=plan.supportAt(tick)
  if support<1:
    for u in [partLips,upperLipUp,lowerLipDown,roundLips,corners,protrude,
              retract,lipRollOut,upperStretch,lowerStretch]:
      result.face[u]*=support
    result.face[partLips]+=0.038'f32*result.inhale*(1-support)*(1-min(1'f32,lip/lipContact))
    for x in fields(result.tongue):x*=support
  result.face.validate()
