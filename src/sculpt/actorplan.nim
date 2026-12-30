## Plan once per actor, then seek in any order. Lines, pauses and notes
## all use the scene's 48 kHz clock. The director supplies no frame curves.
import std/math
import ./[speech,prosody,subtext,laughter]
from ./motion import variation,draw
export prosody

type
  Temperament* {.pure.} = enum settled, antsy, stern
  RoleStyle* {.pure.} = enum natural, guarded, perceptive, settled, antsy, stern
  ActorProfile* = object
    identity:uint32
    temperament:Temperament
    mobility,expressivity:float32
  Emotion* {.pure.} = enum neutral, nervous, angry, sad, relieved
  EmotionCue* = object
    emotion:Emotion
    intensity:float32
    timed:bool
    onset,peak,hold,stop:float32
  Manner = object
    span:int                 # competing accents in 48 kHz samples
    gesture:float64          # retain the original gain rounding
    threshold,listen,latency:float32
    eyeTempo,arch,aperture,pressure:float32
  RecordedSpeech* = object
    audio:Prosody
    track:SpeechTrack
  ActorLine*[T:enum] = object
    speaker:T
    start:int
    audio:Prosody
    track:SpeechTrack
    levels:seq[float32]
  NoteKind = enum replace, omit, letFinish
  DirectionNote* = object
    line,accent:int
    kind:NoteKind
    gesture:Inflection
    strength:float32
  Part = object
    own,recorded:bool
    start,stop,lead,focus,prepare,resume:int
    voice:Phrasing
    accents:seq[VocalAccent]
  ActorPlan* = object
    parts:seq[Part]
    seated:bool
    profile:ActorProfile
    states:seq[EmotionCue]
    blinks:seq[int]
    motion:SpeechMotion
    phase,cycle,energy,delay,side:float32
    engage*:int
  PerformanceSample* = object
    jawOwnership:float32
    speech*:DeliverySample
    posture*:SpeechPosture
    brace*,lean*,bank*,pitch*,swallow*:float32

func actorProfile*(identity:uint32,temperament=Temperament.settled,
                   mobility=1'f32,expressivity=1'f32):ActorProfile =
  ## Store with the cast. Traits scale spontaneous movement and upper-face
  ## response independently. Director gestures and articulation bypass both.
  if not (mobility>=0 and mobility<=1.25 and expressivity>=0 and expressivity<=1.25):
    raise newException(ValueError,"Expected profile gains between 0 and 1.25")
  ActorProfile(identity:identity,temperament:temperament,mobility:mobility,expressivity:expressivity)

func temperamentOf*(profile:ActorProfile):Temperament = profile.temperament
func mobilityOf*(profile:ActorProfile):float32 = profile.mobility

func withTemperament*(profile:ActorProfile,temperament:Temperament):ActorProfile =
  ## Rehearse another bearing on a copy, retaining identity and traits.
  result=profile
  result.temperament=temperament

func actingAs*(profile:ActorProfile,style:RoleStyle):ActorProfile =
  ## Direction for this reading. Keep the actor's identity and underlying traits.
  result=profile
  case style
  of RoleStyle.natural:discard
  of RoleStyle.guarded:
    result.mobility*=0.66
    result.expressivity*=0.82
  of RoleStyle.perceptive:
    result.mobility*=0.9
    result.expressivity=min(1.25'f32,profile.expressivity*1.12'f32)
  of RoleStyle.settled:result.temperament=Temperament.settled
  of RoleStyle.antsy:result.temperament=Temperament.antsy
  of RoleStyle.stern:result.temperament=Temperament.stern

func feeling*(emotion:Emotion,intensity=1'f32):EmotionCue =
  ## A whole-scene state unless a time window is specified.
  if not (intensity>=0 and intensity<=1):
    raise newException(ValueError,"Expected emotion intensity between zero and one")
  EmotionCue(emotion:emotion,intensity:intensity)

func during*(state:EmotionCue,onset,peak,hold,stop:float32):EmotionCue =
  ## Absolute scene seconds, shared across camera cuts. Use const for
  ## author-time validation with the same envelope as gesture beats.
  if not (onset>=0 and onset<peak and peak<=hold and hold<stop and isFinite(stop)):
    raise newException(ValueError,"Expected finite scene times 0 <= onset < peak <= hold < stop")
  result=state
  result.timed=true
  result.onset=onset
  result.peak=peak
  result.hold=hold
  result.stop=stop

func recordedTrack*(audio:Prosody,phones:openArray[Phone],words:openArray[WordWindow],
                    amount=1'f32):SpeechTrack =
  ## Derive both timing and diction from the final isolated take.
  if audio.samples<=0 or audio.levels.len==0 or audio.frication.len==0:
    raise newException(ValueError,"Expected an analysed voice recording")
  let fitted=phones.fitWords(words,audio.samples,audio.levels,audio.frication)
  expressiveSpeech(fitted,audio.samples,amount)

func actorLine*[T:enum](speaker:T,start:int,audio:Prosody,track:SpeechTrack,
                       levels:openArray[float32]=[]):ActorLine[T] =
  if start<0 or track.duration<=0 or start>high(int)-track.duration-96000:
    raise newException(ValueError,"Invalid scene line timing")
  var previous= -1
  for a in audio.accents:
    if a.tick<=previous or a.tick>=track.duration or not (a.weight>0 and a.weight<=1):
      raise newException(ValueError,"Invalid accent in scene line")
    previous=a.tick
  let gap=audio.pause
  if gap.first<0 or gap.past<gap.first or gap.past>track.duration:
    raise newException(ValueError,"Pause outside scene line")
  if audio.samples!=0 and audio.samples!=track.duration:
    raise newException(ValueError,"Recording and mouth track have different sample counts")
  let measured=if audio.samples>0:audio.levels else: @levels
  ActorLine[T](speaker:speaker,start:start,audio:audio,track:track,levels:measured)

func recordedSpeech*(audio:Prosody,phones:openArray[Phone],words:openArray[WordWindow]):RecordedSpeech =
  RecordedSpeech(audio:audio,track:audio.recordedTrack(phones,words))

func sampleCount*(take:RecordedSpeech):int = take.track.duration

func actorLine*[T:enum](speaker:T,start:int,take:RecordedSpeech):ActorLine[T] =
  actorLine(speaker,start,take.audio,take.track)

func actorLine*[T:enum](speaker:T,start:int,audio:Prosody,phones:openArray[Phone],
                        words:openArray[WordWindow]):ActorLine[T] =
  ## Recorded dialogue. One source owns motion, contacts and mouth timing.
  actorLine(speaker,start,audio.recordedSpeech(phones,words))

func directAccent*(line,accent:int,gesture:Inflection,strength=1'f32):DirectionNote =
  ## One-based scene line and acoustic accent. Only the physical gesture changes.
  if line<1 or accent<1 or not (strength>0 and strength<=1):
    raise newException(ValueError,"Expected positive line, accent and strength up to one")
  DirectionNote(line:line,accent:accent,gesture:gesture,strength:strength,kind:replace)

func skipAccent*(line,accent:int):DirectionNote =
  result=directAccent(line,accent,Inflection.offer)
  result.kind=omit

func hearOut*(line:int):DirectionNote =
  ## Keep listening through the specified speaker's pause.
  if line<1:raise newException(ValueError,"Expected a positive line number")
  DirectionNote(line:line,kind:letFinish)

# One table shared by planning and random-access playback. Timing and
# pressure can change independently of the amount of body travel.
const manners:array[Temperament,Manner]=[
  Temperament.settled:Manner(span:64800,threshold:0.60,gesture:0.55,listen:0.42,
    latency:1,eyeTempo:1,arch:1,aperture:1,pressure:1),
  Temperament.antsy:Manner(span:25920,threshold:0.44,gesture:0.83,listen:0.78,
    latency:0.65,eyeTempo:1.28,arch:1.18,aperture:1.38,pressure:0.70),
  Temperament.stern:Manner(span:115200,threshold:0.80,gesture:0.29,listen:0.18,
    latency:1.38,eyeTempo:0.80,arch:0.38,aperture:0.25,pressure:1.35)]

func carriesBody(m:Manner,accents:openArray[VocalAccent],i:int):bool =
  # A phrase can have several eyebrow beats for one shift of weight.
  # Prefer the first of two equally prominent stresses.
  let a=accents[i]
  if a.weight<m.threshold:return false
  for j in countdown(i-1,0):
    if a.tick-accents[j].tick>m.span:break
    if accents[j].weight>=a.weight:return false
  for j in i+1..<accents.len:
    if accents[j].tick-a.tick>m.span:break
    if accents[j].weight>a.weight:return false
  true

func preparePlan[T:enum](who:T,profile:ActorProfile,lines:openArray[ActorLine[T]],
                         notes:openArray[DirectionNote],mirror:bool,seated:static bool,
                         states:openArray[EmotionCue]=[]):ActorPlan =
  result.seated=seated
  result.profile=profile
  let identity=profile.identity
  when seated:
    let temperament=profile.temperament
    for cue in states:
      if cue.emotion!=Emotion.neutral and cue.intensity>0:result.states.add cue
    let manner=manners[temperament]
  let nature=variation(identity,0)
  result.phase=nature.draw(0,0,Turn)
  result.cycle=nature.draw(1,1.35,2.02)
  result.energy=nature.draw(2,0.81,1.0)
  result.delay=nature.draw(3,0.13,0.28)
  when seated:result.delay*=manner.latency
  result.side=if mirror: -1 else:1
  for i,n in notes:
    if n.line notin 1..lines.len:raise newException(ValueError,"Missing scene line")
    let source=lines[n.line-1]
    if n.kind==letFinish:
      if source.speaker==who:raise newException(ValueError,"Listener note on own line")
    elif source.speaker!=who or n.accent notin 1..source.audio.accents.len:
      raise newException(ValueError,"Missing accent on actor's line")
    for j in 0..<i:
      if notes[j].line==n.line and notes[j].accent==n.accent:
        raise newException(ValueError,"Conflicting direction for one event")
  var beats:seq[SpeechBeat]
  var priorStop=0
  for i,l in lines:
    if l.start<priorStop or l.track.duration<=0:
      raise newException(ValueError,"Expected ordered, nonoverlapping dialogue")
    let v=variation(identity,i+1)
    let stop=l.start+l.track.duration
    let gap=l.audio.pause
    var part=Part(own:l.speaker==who,start:l.start,stop:stop,accents:l.audio.accents)
    var prominence=0'f32
    for a in part.accents:
      when seated:
        if not isFinite(a.slope):
          raise newException(ValueError,"Expected a finite pitch slope for seated dialogue")
      if a.weight>prominence:
        prominence=a.weight
        part.focus=a.tick
    if i==0:
      # The speaker turns on a thought break. A listener registers the onset.
      let wait=if part.own:min(52800,if gap.first>0:gap.first else:part.focus div 2)
               else:int(result.delay*48000)
      result.engage=l.start+wait
    var yieldBlink=0
    if part.own:
      part.lead=int(v.draw(1,0.61,0.93)*48000)
      if i>0:part.lead=max(part.lead,min(54000,l.start-priorStop+5200))
      let intent=if prominence>0.92:emphatic else:understated
      part.recorded=l.levels.len>0
      part.voice=phrase(l.track,part.focus,intent,l.levels,part.lead)
      for j,a in part.accents:
        var kind=a.gesture
        var gain=a.weight*result.energy
        when seated:
          gain=if manner.carriesBody(part.accents,j):(gain*manner.gesture).float32 else:0'f32
          gain=min(1'f32,gain*profile.mobility)
          if temperament==Temperament.stern:kind=Inflection.insist
        # Explicit direction always wins, even on a secondary accent.
        for n in notes:
          if n.line==i+1 and n.accent==j+1:
            kind=n.gesture
            gain=if n.kind==omit:0'f32 else:n.strength
        if gain>0:beats.add inflect(l.start+a.tick,kind,gain)
    else:
      # A listener with the floor next waits. A prior speaker may try to
      # regain it during a long gap, then yield as the voice resumes.
      var attempt=i>0 and lines[i-1].speaker==who and gap.past-gap.first>=16800
      if attempt:yieldBlink=l.start+gap.past-1200
      for n in notes:
        if n.line==i+1 and n.kind==letFinish:attempt=false
      if attempt:
        part.prepare=l.start+gap.first+1200
        part.resume=l.start+gap.past
        let gain=min(1'f32,(result.energy*0.90).float32*profile.mobility)
        if gain>0:beats.add inflect((part.prepare+part.resume) div 2,Inflection.interject,gain)
    let blink=if part.own and gap.past>gap.first:l.start+gap.first-2600
              elif yieldBlink>0:yieldBlink
              else:l.start+int(result.delay*48000)
    for at in [blink,stop+int(v.draw(4,0.10,0.31)*48000)]:
      if result.blinks.len==0 or at-result.blinks[^1]>67200:result.blinks.add at
    result.parts.add part
    priorStop=stop
  result.motion=speechMotion(beats,mirror)

func actorPlan*[T:enum](who:T,identity:uint32,lines:openArray[ActorLine[T]],
                       notes:openArray[DirectionNote]=[],mirror=false):ActorPlan =
  preparePlan(who,actorProfile(identity),lines,notes,mirror,false)

func dialoguePlan*[T:enum](who:T,profile:ActorProfile,lines:openArray[ActorLine[T]],
                          notes:openArray[DirectionNote]=[],mirror=false,
                          states:openArray[EmotionCue]=[]):ActorPlan =
  ## The plan owns this scene's states. Reusing the profile starts clean.
  preparePlan(who,profile,lines,notes,mirror,true,states)

func dialoguePlan*[T:enum](who:T,identity:uint32,lines:openArray[ActorLine[T]],
                          notes:openArray[DirectionNote]=[],mirror=false,
                          temperament=Temperament.settled):ActorPlan =
  ## Set one actor's bearing for this take. Voice, lip sync and eye marks
  ## belong to the reading and staging. Notes override automatic gestures.
  dialoguePlan(who,actorProfile(identity,temperament),lines,notes,mirror)

func settledPlan*[T:enum](who:T,identity:uint32,lines:openArray[ActorLine[T]],
                         notes:openArray[DirectionNote]=[],mirror=false):ActorPlan =
  ## Seated dialogue. Let the eyes and brows take secondary stresses.
  ## Director notes still control individual physical gestures at full strength.
  dialoguePlan(who,identity,lines,notes,mirror)

type EyeBeat = object
  lift,tail,open,tight:float32

func register(eyes:var EyeBeat,t,strength,rise:float32) =
  # Lead with the arch, then let the lid take the pressure as the brow
  # settles. Blend overlapping preparations by maximum, never by summing.
  if t < -0.31 or t>0.57:return
  let lift=strength*beat(-0.31,-0.09,0.015,0.36,t)
  let tail=strength*beat(-0.21,-0.015,0.08,0.45,t)
  eyes.lift=max(eyes.lift,lift*(0.31+0.32*rise))
  eyes.tail=max(eyes.tail,tail*(0.09+0.32*rise))
  eyes.open=max(eyes.open,lift*0.26*rise)
  eyes.tight=max(eyes.tight,strength*(0.32-0.23*rise)*beat(-0.045,0.105,0.18,0.57,t))

func bodyTraits*(plan:ActorPlan):tuple[identity:uint32,temperament:Temperament,mobility,side:float32] =
  ## Physical acting shares the cast profile and the mirrored reading.
  (plan.profile.identity,plan.profile.temperament,plan.profile.mobility,plan.side)

func speakingAt*(plan:ActorPlan,tick:int):bool =
  ## Whether the actor's own line is being said.
  for p in plan.parts:
    if p.own and tick>=p.start and tick<p.stop:return true

func emotionLevels*(plan:ActorPlan,s:float32):array[Emotion,float32] =
  # Overlapping windows crossfade. Duplicate cues cannot double a muscle.
  var levels:array[Emotion,float32]
  for cue in plan.states:
    let weight=if cue.timed:beat(cue.onset,cue.peak,cue.hold,cue.stop,s) else:1'f32
    levels[cue.emotion]=max(levels[cue.emotion],cue.intensity*weight)
  var total=0'f32
  for w in levels:total+=w
  let scale=1'f32/max(1'f32,total)
  for e in Emotion:result[e]=levels[e]*scale

func playStates(sample:var PerformanceSample,plan:ActorPlan,s,stress:float32) =
  let levels=plan.emotionLevels(s)
  if levels==default(array[Emotion,float32]):return
  let m=manners[plan.profile.temperament]
  let nerves=levels[Emotion.nervous]
  let anger=levels[Emotion.angry]
  let sadness=levels[Emotion.sad]
  let relief=levels[Emotion.relieved]
  # Restrained actors hold stress at the bridge and shoulders. More
  # mobile actors carry it into a retreat and a quicker opening of the eyes.
  let outward=m.listen
  let tension=nerves*(1-outward)
  let travel=plan.profile.mobility*(0.25'f32+outward)
  sample.lean+=travel*(0.021*anger-0.018*nerves-0.011*relief)
  sample.pitch+=travel*(0.065*sadness-0.043*nerves+0.027*anger-0.022*relief)
  sample.bank+=plan.side*travel*(0.035*nerves+0.044*sadness-0.024*anger)
  sample.brace=clamp(sample.brace+0.38*tension+0.23*anger-0.27*relief,0'f32,1'f32)
  let f=plan.profile.expressivity*(0.78'f32+0.22'f32*stress)
  let lift:float32=f*m.arch*(0.36*nerves+0.13*relief)
  let concern:float32=f*(0.42*nerves+0.64*sadness)
  let knit:float32=f*(0.48*anger+0.19*tension-0.26*relief)
  let lid:float32=f*(outward*0.5*nerves-0.24*anger-0.19*sadness-0.15*relief)
  template side(sign:static int,arch,inner,down,wide,narrow:static Muscle) =
    block:
      let gain=if plan.side==sign.float32:1'f32 else:0.82'f32
      sample.speech.face=sample.speech.face.accent(gain,
        (arch,lift),(inner,concern),(down,knit),(wide,max(0'f32,lid)),
        (narrow,max(0'f32,-lid)+0.14'f32*tension))
  side(1,browL,innerL,downL,wideL,narrowL)
  side(-1,browR,innerR,downR,wideR,narrowR)

func playAt*(plan:ActorPlan,tick:int):PerformanceSample =
  let s=tick.float32/48000
  var onLine=false
  var blink,brow,squint,listen,press:float32
  var eyes:EyeBeat
  var bearing:float32
  let manner=manners[plan.profile.temperament]
  for at in plan.blinks:blink=max(blink,blinkAt(s,at.float32/48000))
  for p in plan.parts:
    if tick<p.start-96000 or tick>p.stop+48000:continue
    let t=tick-p.start
    let sec=t.float32/48000
    let d=(p.stop-p.start).float32/48000
    if p.own:
      # Reserve the jaw from the preparatory breath through the last
      # recorded sample, including unvoiced consonants and internal pauses.
      # Blend at the outer edges only; a listener still acts independently.
      if p.recorded:
        let reserve=ease(0,4800,float32(t+p.lead))*ease(12000,0,float32(tick-p.stop))
        result.jawOwnership=max(result.jawOwnership,reserve)
      # A quiet stop still belongs to the current line. A later intake
      # must never replace it just because the measured voicing is zero.
      if t>=0 and tick<p.stop:onLine=true
      if (t>=0 and tick<p.stop+12000) or
          (t<0 and not onLine and t >= -p.lead and result.speech.voice==0):
        result.speech=p.voice.deliver(t)
      if plan.profile.temperament==Temperament.stern and p.accents.len>0:
        # Hold through consonants and let go after the final stress.
        let onset=p.accents[0].tick.float32/48000
        let last=p.accents[^1].tick.float32/48000
        bearing=max(bearing,beat(onset-0.32,onset,last+0.12,last+0.52,sec))
      for a in p.accents:
        let rel=sec-a.tick.float32/48000
        if plan.seated:
          eyes.register(rel*manner.eyeTempo,a.weight*plan.energy,ease(-2,3,a.slope))
        let w=a.weight*beat(-0.22,-0.04,0.05,0.38,rel)
        if a.gesture in {Inflection.offer,Inflection.qualify}:brow=max(brow,0.38*w)
        else:squint=max(squint,0.27*w)
      result.swallow=max(result.swallow,beat(d+0.13,d+0.27,d+0.31,d+0.55,sec))
    else:
      let reaction=sec-plan.delay
      let load=beat(-0.09,0.43,max(0.43'f32,d),max(0.44'f32,d+0.54),reaction)
      listen=max(listen,load)
      let stress=reaction-p.focus.float32/48000
      let respond=beat(-0.18,0.04,0.15,0.68,stress)
      if plan.seated and p.accents.len>0:
        eyes.register((stress-0.12)*manner.eyeTempo,0.51*plan.energy,0.62)
      brow=max(brow,respond*0.36)
      press=max(press,respond)
      if p.resume>0 and tick>=p.prepare and tick<p.resume+22000:
        result.speech=heldReply(tick,p.prepare,p.resume)
  result.posture=plan.motion.postureAt(tick)
  let breath=0.10+0.065*sin(s*plan.cycle+plan.phase)
  result.speech.breath=breath+0.73*result.speech.breath
  result.brace=0.30*listen+0.24*press
  let stress=max(press,max(eyes.lift,eyes.tight))
  if plan.seated:
    listen*=manner.listen*plan.profile.mobility
    press*=manner.listen*plan.profile.mobility
    brow*=plan.profile.expressivity
    squint*=plan.profile.expressivity
  result.bank=plan.side*(0.021+0.040*listen-0.023*press)
  result.lean=0.013*listen+0.010*press+0.004*result.speech.breath
  result.pitch=0.046*press-0.017*result.speech.breath
  result.speech.face=result.speech.face.accent(blink,(closeL,1'f32),(closeR,1'f32))
    .accent(brow*plan.energy,(innerL,1'f32),(innerR,0.77'f32))
    .accent(squint,(downL,1'f32),(downR,0.76'f32),(narrowL,0.54'f32),(narrowR,0.62'f32))
  if plan.seated:
    # Resolve the opposing lid cues before layering over vocal effort.
    # Stern attention gathers at the bridge between stresses. Antsy
    # attention lifts the upper lid and releases sooner. No idle oscillators.
    if plan.profile.temperament==Temperament.stern:
      let focus=min(1'f32,max(bearing,result.brace)*plan.profile.expressivity)
      result.speech.face=result.speech.face.accent(focus,
        (downL,0.30'f32),(downR,0.26'f32),(narrowL,0.11'f32),(narrowR,0.10'f32))
    let express=plan.profile.expressivity
    let aperture=(eyes.open*manner.aperture-eyes.tight*manner.pressure)*(1-blink)*express
    template sideOfFace(sign:static int,archUnit,outer,wide,narrow:static Muscle) =
      block:
        let gain=if plan.side==sign.float32:1'f32 else:0.74'f32
        result.speech.face=result.speech.face.accent(gain,
          (archUnit,eyes.lift*manner.arch*express),(outer,eyes.tail*manner.arch*express),(wide,max(0'f32,aperture)),
          (narrow,max(0'f32,-aperture)))
    sideOfFace(1,browL,outerL,wideL,narrowL)
    sideOfFace(-1,browR,outerR,wideR,narrowR)
    if plan.states.len>0:result.playStates(plan,s,stress)

func laughing*(performance:PerformanceSample,puff:LaughSample):PerformanceSample =
  ## Treat an acoustic laugh as part of the take. Layer the facial response
  ## once, before adding unsynchronised expression accents.
  result=performance
  var vocal=puff
  # A timed stop retains lip contact even as the eyes and cheeks laugh.
  vocal.jaw*=1-performance.jawOwnership*ease(0.12,lipContact,performance.speech.face[seal])
  result.speech.face=performance.speech.face.laughing(vocal)

func carrySpeech*(pose:ActingPose,performance:PerformanceSample,nodShare=1'f32):ActingPose =
  ## Preserve the director's facial accents while following the same reading
  ## for tongue, head and shoulders.
  result=pose.carrySpeech(performance.posture,nodShare)
  result.body.tongue=performance.speech.tongue
  # A smile may lift the lip and cheeks, but cannot silently open a second
  # jaw underneath the take. Keep deliberate closures and embodied reflexes.
  if performance.jawOwnership>0:
    let limit=performance.speech.face[partLips]+pose.body.response.reflexOpening
    let jaw=pose.body.face[partLips]
    if jaw>limit:
      result.body.face[partLips]=limit+(jaw-limit)*(1-performance.jawOwnership)
