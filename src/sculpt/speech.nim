## Time-aligned speech shapes for the cast's jaw and three lip controls.
## The clock uses source-local 48 kHz ticks. Zero-duration phones are skipped.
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
    keys:seq[tuple[tick:int, pose:Mouth]]
    when not defined(sculptProduction):
      diction:seq[tuple[tick:int, pose:Expression,tongue:TonguePose]]
      contacts:seq[int]
      dictionAmount:float32
      effortAmount,referenceRms:float32

func fitWords*(phones:openArray[Phone],windows:openArray[WordWindow],duration:int):seq[Phone] =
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
  var cursor,src,dst:int
  for w in windows:
    if w.first<src or w.past<=w.first or w.onset<dst or
        w.release<=w.onset or w.release>duration:
      raise newException(ValueError,"Invalid or overlapping word window")
    if w.onset>dst:result.add (dst,"_")
    while cursor<phones.len and phones[cursor].tick<w.first:inc cursor
    if cursor==phones.len or phones[cursor].tick>=w.past:
      raise newException(ValueError,"Missing rehearsal word")
    if phones[cursor].tick>w.first:result.add (w.onset,"_")
    while cursor<phones.len and phones[cursor].tick<w.past:
      let p=phones[cursor]
      let phase=(p.tick-w.first)/(w.past-w.first)
      result.add (w.onset+int(phase*float(w.release-w.onset)),p.symbol)
      inc cursor
    src=w.past
    dst=w.release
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

func speechTrack*(phones:openArray[Phone],duration:int):SpeechTrack =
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
    levels:seq[float32]
    track:SpeechTrack
  DeliverySample* = object
    face*:Expression
    tongue*:TonguePose
    inhale*,breath*,voice*,emphasis*,dip*:float32

func phrase*(track:SpeechTrack,focus:int,intent:SpeechIntent,levels:openArray[float32]=[],
             lead=22560):Phrasing =
  ## Source-local focus and preparation in 48 kHz ticks. The optional RMS
  ## track is centred at 10 ms intervals. Validate once in NimVM or at load.
  if track.duration<=0 or focus<0 or focus>=track.duration or lead notin 4800..96000:
    raise newException(ValueError,"Invalid phrase focus or preparation")
  if levels.len!=0 and levels.len!=(track.duration-1) div 480+1:
    raise newException(ValueError,"Expected one speech level per 480 ticks")
  for x in levels:
    if not (x>=0 and x<=1):raise newException(ValueError,"Invalid speech level")
  result=Phrasing(track:track,focus:focus,lead:lead,levels: @levels,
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

when not defined(sculptProduction):
  include ./diction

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
  result.voice=level/powerFilter.total
  let strength=0.62+0.31*result.voice+0.23*result.emphasis
  let open=if lip>=lipContact:0'f32 else:(jaw/jawFilter.total*strength+0.038*result.inhale)*(1-min(1'f32,lip/lipContact))
  result.face=expression(jaw=open,press=lip,purse=rounding/roundFilter.total,
    smile=spread/jawFilter.total*strength,inhale=0.18*result.inhale+0.08*result.voice).shareAperture()
  result.face[innerL]=0.17*result.emphasis
  result.face[innerR]=0.10*result.emphasis
  when not defined(sculptProduction):
    if plan.track.dictionAmount>0:plan.shapeDiction(tick,result)
  result.face.validate()
