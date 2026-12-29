## Compile a reading-order scene into independent, seekable tracks.
## Shots are in output frames. Actor cues use scene seconds or recorded words,
## so a reaction can continue through a cut without being restated.
import std/[macros, strutils, math, json]
import ./[actorplan, laughter, camerawork]
export camerawork
from ./speech import WordWindow

type
  ScriptLine*[A:enum] = tuple[speaker:A,text:string]
  Gesture = object
    onset,peak,hold,stop:float32
    weight:float64
    sustained:bool
  Push = object
    first,last:int
    metres:float32
  SceneScript*[A:enum;M:enum;V:enum;E:enum] = object
    cuts*:seq[int]
    angles*:seq[V]
    lines*:seq[ScriptLine[A]]
    looks*:array[A,SightTrack[M]]
    laughs*:array[A,Laughter]
    notes*:array[A,seq[DirectionNote]]
    states*:array[A,seq[EmotionCue]]
    actions:array[A,array[E,seq[Gesture]]]
    pushes:seq[Push]
    cameras*:seq[CameraTrack[A]]
  RecordedLine* = object
    ## Same local word windows as fitWords. Only onset and release drive acting.
    role*,text*:string
    start*,samples*:int
    windows*:seq[WordWindow]
  SpeechCue* = object
    word:string
    occurrence:int
    offset:float64
    release:bool
  Moment = object
    line,word:int             # one-based line, zero for absolute seconds
    seconds:float64
    release:bool
  Shape = enum span, precise, sustained
  Movement = object
    shape:Shape
    onset,peak,hold,stop:Moment
    weight:float64
  ScriptBook*[A:enum;M:enum;V:enum;E:enum] = object
    scene:SceneScript[A,M,V,E]
    casted:set[A]
    initial:array[A,M]
    turns,lags:array[A,float32]
    gaze:array[A,seq[tuple[at:Moment,target:M]]]
    puffs:array[A,seq[tuple[at:Moment,duration,strength:float32]]]
    moves:array[A,array[E,seq[Movement]]]
    moods:array[A,seq[tuple[state:EmotionCue,first,last:Moment]]]
    fragment:seq[string]
    firstWord:int
    edits:seq[tuple[index:int,at:Moment]]
    motion:seq[tuple[index:int,first,last:Moment,by:Travel]]
    pulls:seq[tuple[index:int,first,last:Moment,src,dst:A]]
    travels:seq[tuple[index:int,first,last:Moment,metres:float32]]
    holds:seq[tuple[shot:int,duration:float64]]
    pauses:seq[tuple[at:Moment,duration:float64]]
    waiting,autoEnd:bool

proc recordedLines*(rows:openArray[JsonNode]):seq[RecordedLine] =
  ## Read the same local 48 kHz windows for the player and the film edit.
  for row in rows:
    var line=RecordedLine(role:row["role"].getStr,text:row["text"].getStr,
                          start:row["start"].getInt,samples:row["samples"].getInt)
    for w in row["windows"]:
      if w.kind!=JArray or w.len!=4:raise newException(ValueError,"Expected four word bounds")
      line.windows.add (w[0].getInt,w[1].getInt,w[2].getInt,w[3].getInt)
    result.add line

func fixedEdit*(book:ScriptBook):bool = book.edits.len==0 and not book.autoEnd
func cuts*[A,M,V,E](book:ScriptBook[A,M,V,E]):seq[int] =
  if not book.fixedEdit:
    raise newException(ValueError,"Resolve speech cuts with perform before reading the edit")
  book.scene.cuts
func angles*[A,M,V,E](book:ScriptBook[A,M,V,E]):seq[V] = book.scene.angles
func lines*[A,M,V,E](book:ScriptBook[A,M,V,E]):seq[ScriptLine[A]] = book.scene.lines

func onLine*(offset=0.0):SpeechCue = SpeechCue(offset:offset)
func afterLine*(offset=0.0):SpeechCue = SpeechCue(offset:offset,release:true)
func onWord*(word:string,occurrence=0,offset=0.0):SpeechCue =
  if word.len==0 or occurrence<0:raise newException(ValueError,"Expected a word and positive occurrence")
  SpeechCue(word:word.toLowerAscii,occurrence:occurrence,offset:offset)
func afterWord*(word:string,occurrence=0,offset=0.0):SpeechCue =
  result=onWord(word,occurrence,offset)
  result.release=true

func `+`*(cue:SpeechCue,seconds:float64):SpeechCue =
  result=cue
  result.offset+=seconds

func `-`*(cue:SpeechCue,seconds:float64):SpeechCue = cue + (-seconds)

func wordsOf(text:string):seq[string] =
  # Match the alignment tokenizer [a-z']+ including contractions.
  var token=""
  for c in text.toLowerAscii:
    if c in {'a'..'z','\''}:token.add c
    elif token.len>0:
      result.add token
      token=""
  if token.len>0:result.add token

func pin(b:ScriptBook,seconds:float64):Moment =
  if not (seconds>=0 and isFinite(seconds.float32)):
    raise newException(ValueError,"Expected finite, nonnegative scene seconds")
  Moment(seconds:seconds)

func pinPhrase(fragment:seq[string],cue:SpeechCue,line,firstWord:int):Moment =
  if fragment.len==0:raise newException(ValueError,"Place a speech cue after a spoken phrase")
  if not isFinite(cue.offset.float32):raise newException(ValueError,"Invalid speech cue offset")
  var index=if cue.release:fragment.high else:0
  if cue.word.len>0:
    var count=0
    for i,w in fragment:
      if w==cue.word:
        inc count
        if cue.occurrence==0 or count==cue.occurrence:index=i
    if count==0:
      raise newException(ValueError,"No '" & cue.word & "' in the current phrase of line " & $line)
    if count<cue.occurrence or (count>1 and cue.occurrence==0):
      raise newException(ValueError,"Found '" & cue.word & "' " & $count & " times in line " & $line &
        ". Choose occurrence=1 through " & $count & " within this phrase.")
  Moment(line:line,word:firstWord+index,seconds:cue.offset,release:cue.release)

func pin(b:ScriptBook,cue:SpeechCue):Moment =
  pinPhrase(b.fragment,cue,b.scene.lines.len,b.firstWord)

func secondsAt(m:Moment,take:openArray[RecordedLine]):float64 =
  var time=m.seconds
  if m.line!=0:
    if m.line>take.len:raise newException(ValueError,"Use recordedScene and perform for speech cues")
    let w=take[m.line-1].windows[m.word]
    let tick=take[m.line-1].start+(if m.release:w.release else:w.onset)
    time+=tick/48000
  if not (time>=0 and isFinite(time.float32)):
    raise newException(ValueError,"Cue outside scene clock at line " & $m.line)
  time

func cueSample*(line:RecordedLine,cue:SpeechCue):int =
  ## Reuse screenplay occurrence and offset rules without rounding to a frame.
  let words=wordsOf(line.text)
  if words.len!=line.windows.len:raise newException(ValueError,"Missing aligned words")
  let m=pinPhrase(words,cue,1,0)
  int(round(m.secondsAt([line])*48000))

func resolve(m:Moment,take:openArray[RecordedLine]):float32 =
  m.secondsAt(take).float32

func introduce[A,M,V,E](b:var ScriptBook[A,M,V,E],actor:A,first:M,
                         turn=0.45'f32,lag=0.08'f32) =
  if actor in b.casted:raise newException(ValueError,"Duplicate actor " & $actor)
  b.casted.incl actor
  b.initial[actor]=first
  b.turns[actor]=turn
  b.lags[actor]=lag

func openShot[A,M,V,E](b:var ScriptBook[A,M,V,E],frame:int,angle:V) =
  if b.waiting:raise newException(ValueError,"Give the previous shot a line or an explicit cut")
  if (b.scene.cuts.len==0 and frame!=0) or
     (frame>=0 and b.scene.cuts.len>0 and frame<=b.scene.cuts[^1]):
    raise newException(ValueError,"Start at frame zero and advance each cut")
  b.scene.cuts.add frame
  b.scene.angles.add angle
  b.scene.pushes.add Push()
  b.scene.cameras.add CameraTrack[A]()

func startShot[A,M,V,E](b:var ScriptBook[A,M,V,E],frame:int,angle:V) =
  if frame<0:raise newException(ValueError,"Negative cut frame")
  b.openShot(frame,angle)

func startShot[A,M,V,E](b:var ScriptBook[A,M,V,E],angle:V) =
  if b.scene.cuts.len==0:b.openShot(0,angle)
  else:
    b.openShot(-1,angle)
    b.waiting=true

func startShot[A,M,V,E](b:var ScriptBook[A,M,V,E],cue:SpeechCue,angle:V) =
  b.openShot(-1,angle)
  b.edits.add (b.scene.cuts.high,b.pin(cue))

func beginPhrase(b:var ScriptBook,text:string) =
  b.fragment=wordsOf(text)
  if b.waiting:
    b.edits.add (b.scene.cuts.high,b.pin(onLine()))
    b.waiting=false

func speak[A,M,V,E](b:var ScriptBook[A,M,V,E],actor:A,text:string) =
  if text.strip.len==0:raise newException(ValueError,"Empty line for " & $actor)
  b.firstWord=0
  b.scene.lines.add (actor,text)
  b.beginPhrase(text)

func continueSpeech[A,M,V,E](b:var ScriptBook[A,M,V,E],actor:A,text:string) =
  if b.scene.lines.len==0 or b.scene.lines[^1].speaker!=actor or text.strip.len==0:
    raise newException(ValueError,"Continue the last speaker's recording")
  b.firstWord+=b.fragment.len
  b.scene.lines[^1].text.add " " & text
  b.beginPhrase(text)

func listen[A,M,V,E](b:var ScriptBook[A,M,V,E],actor:A) =
  let n=b.scene.lines.len
  if n==0 or b.scene.lines[^1].speaker==actor:
    raise newException(ValueError,"Place hearOut after another actor's line")
  b.scene.notes[actor].add hearOut(n)

func requireHold(b:var ScriptBook,duration:float64) =
  if not (duration>0 and isFinite(duration.float32)):
    raise newException(ValueError,"Expected a positive shot duration")
  b.holds.add (b.scene.cuts.high,duration)

func requirePause(b:var ScriptBook,duration:float64) =
  if not (duration>0 and isFinite(duration.float32)):
    raise newException(ValueError,"Expected a positive silence duration")
  b.pauses.add (b.pin(afterLine()),duration)

func shift[A,M,V,E](b:var ScriptBook[A,M,V,E],actor:A,target:M,at:Moment) =
  b.gaze[actor].add (at,target)

func moveActor[A,M,V,E](b:var ScriptBook[A,M,V,E],actor:A,action:E,
                         shape:Shape,first,last:Moment,weight=1.0,
                         peak=Moment(),hold=Moment()) =
  if not (weight >= -1 and weight<=1):raise newException(ValueError,"Invalid reaction strength")
  b.moves[actor][action].add Movement(shape:shape,onset:first,peak:peak,hold:hold,stop:last,weight:weight)

func react[A,M,V,E](b:var ScriptBook[A,M,V,E],actor:A,action:E,
                     onset,peak,hold,stop:Moment,weight=1.0) =
  b.moveActor(actor,action,precise,onset,stop,weight,peak,hold)

func reactionSpan[A,M,V,E](b:var ScriptBook[A,M,V,E],actor:A,action:E,
                            onset,stop:Moment,weight=1.0) =
  b.moveActor(actor,action,span,onset,stop,weight)

func sustain[A,M,V,E](b:var ScriptBook[A,M,V,E],actor:A,action:E,
                       onset,peak:Moment,weight=1.0) =
  b.moveActor(actor,action,sustained,onset,peak,weight)

func pulse[A,M,V,E](b:var ScriptBook[A,M,V,E],actor:A,at:Moment,duration,strength:float32) =
  b.puffs[actor].add (at,duration,strength)

func emote[A,M,V,E](b:var ScriptBook[A,M,V,E],actor:A,state:EmotionCue) =
  b.scene.states[actor].add state

func emote[A,M,V,E](b:var ScriptBook[A,M,V,E],actor:A,emotion:Emotion,intensity=1'f32) =
  b.moods[actor].add (feeling(emotion,intensity),b.pin(onLine()),b.pin(afterLine()))

func composeFrame[A,M,V,E](b:var ScriptBook[A,M,V,E],spec:Framing[A]) =
  if b.scene.cameras[^1].frame.active:raise newException(ValueError,"Choose one frameOn per shot")
  b.scene.cameras[^1].frame=spec

func addMotion(b:var ScriptBook,first,last:Moment,by:Travel) =
  if not b.scene.cameras[^1].frame.active:raise newException(ValueError,"Use frameOn before travel")
  b.motion.add (b.scene.cuts.high,first,last,by)

func focusChange[A,M,V,E](b:var ScriptBook[A,M,V,E],src,dst:A,first,last:Moment) =
  if not b.scene.cameras[^1].frame.active:raise newException(ValueError,"Use frameOn before rackFocus")
  b.pulls.add (b.scene.cuts.high,first,last,src,dst)

func checkMove(b:ScriptBook,metres:float32) =
  if not isFinite(metres) or b.scene.pushes[^1].last!=0 or
     (b.travels.len>0 and b.travels[^1].index==b.scene.cuts.high):
    raise newException(ValueError,"Expected one finite camera move inside this shot")

func dolly[A,M,V,E](b:var ScriptBook[A,M,V,E],first,last:int,metres:float32) =
  b.checkMove(metres)
  if first<0 or first<b.scene.cuts[^1] or last<=first:
    raise newException(ValueError,"Expected one forward-time camera move inside this shot")
  b.scene.pushes[^1]=Push(first:first,last:last,metres:metres)

func dolly[A,M,V,E](b:var ScriptBook[A,M,V,E],first,last:SpeechCue,metres:float32) =
  ## Bind both ends to this phrase now, then resolve frames with its take.
  b.checkMove(metres)
  b.travels.add (b.scene.cuts.high,b.pin(first),b.pin(last),metres)

func finishScene[A,M,V,E](b:var ScriptBook[A,M,V,E],past:int):ScriptBook[A,M,V,E] =
  if b.waiting:raise newException(ValueError,"Give the final shot a line or an explicit cut")
  if b.scene.cuts.len==0 or (not b.autoEnd and (past<=0 or past<=b.scene.cuts[^1])):
    raise newException(ValueError,"End after the final shot")
  b.scene.cuts.add past
  for i,p in b.scene.pushes:
    if b.scene.cuts[i+1]>=0 and p.last>b.scene.cuts[i+1]:
      raise newException(ValueError,"Camera push crosses a cut")
  for actor in A:
    if actor notin b.casted:raise newException(ValueError,"Missing actor " & $actor)
  result=b

func finishScene[A,M,V,E](b:var ScriptBook[A,M,V,E]):ScriptBook[A,M,V,E] =
  b.autoEnd=true
  b.finishScene(-1)

func slopes(first,last:float32):tuple[peak,hold:float32] =
  let duration=last-first
  (first+0.25'f32*duration,first+0.60'f32*duration)

func stage[A,M,V,E](b:ScriptBook[A,M,V,E],take:openArray[RecordedLine],fps=24):SceneScript[A,M,V,E] =
  if fps<=0:raise newException(ValueError,"Expected positive frames per second")
  result=b.scene
  template frameOf(m:Moment):int = int(round(m.secondsAt(take)*fps.float64))
  for edit in b.edits:
    result.cuts[edit.index]=frameOf(edit.at)
  for move in b.travels:
    let first=frameOf(move.first)
    let last=frameOf(move.last)
    if last<=first:
      raise newException(ValueError,"Camera push needs distinct forward frames in shot " & $(move.index+1))
    result.pushes[move.index]=Push(first:first,last:last,metres:move.metres)
  if b.autoEnd:
    if take.len==0:raise newException(ValueError,"Specify an end frame without recordings")
    for r in take:
      # Round up in integer ticks so an exact frame boundary never gains a frame.
      let past=r.start+r.samples
      if past>high(int) div fps:raise newException(ValueError,"Recording exceeds frame clock")
      result.cuts[^1]=max(result.cuts[^1],1+(past*fps-1) div 48000)
  for i,p in result.pushes:
    if result.cuts[i+1]<=result.cuts[i]:
      raise newException(ValueError,"Cuts collide or reverse at shot " & $(i+1))
    if p.last!=0 and (p.first<result.cuts[i] or p.last>result.cuts[i+1]):
      raise newException(ValueError,"Camera push outside shot " & $(i+1))
  template interval(item:untyped):untyped =
    let startFrame=frameOf(item.first)
    let endFrame=frameOf(item.last)
    if startFrame<result.cuts[item.index] or endFrame>result.cuts[item.index+1] or endFrame<=startFrame:
      raise newException(ValueError,"Camera interval collapsed or outside shot " & $(item.index+1))
    (startFrame.float32/fps.float32,endFrame.float32/fps.float32)
  for item in b.motion:
    let (a,z)=interval(item)
    result.cameras[item.index].addTravel(a,z,item.by)
  for item in b.pulls:
    let (a,z)=interval(item)
    result.cameras[item.index].addRack(a,z,item.src,item.dst)
  for (i,duration) in b.holds:
    if (result.cuts[i+1]-result.cuts[i])/fps < duration:
      raise newException(ValueError,"Shot " & $(i+1) & " needs at least " & $duration & " seconds")
  for (at,duration) in b.pauses:
    # Check the actual mix clock, including other speakers and continuations.
    if at.line>take.len:raise newException(ValueError,"Silence needs a recorded scene")
    let first=take[at.line-1].start+take[at.line-1].windows[at.word].release
    let past=first.float64+round(duration*48000)
    if past>result.cuts[^1].float64*48000/fps.float64:
      raise newException(ValueError,"Silence exceeds scene after line " & $at.line)
    for i,r in take:
      for w in r.windows:
        if (r.start+w.onset).float64<past and r.start+w.release>first:
          raise newException(ValueError,"Line " & $(i+1) & " interrupts silence after line " & $at.line)
  for actor in A:
    var gaze:seq[SightCue[M]]
    for g in b.gaze[actor]:gaze.add (g.at.resolve(take),g.target)
    result.looks[actor]=sightTrack(b.initial[actor],gaze,b.turns[actor],b.lags[actor])
    var puffs:seq[LaughPuff]
    for p in b.puffs[actor]:puffs.add (p.at.resolve(take),p.duration,p.strength)
    if puffs.len>0:result.laughs[actor]=chuckle(puffs)
    for mood in b.moods[actor]:
      let first=mood.first.resolve(take)
      let last=mood.last.resolve(take)
      let (peak,hold)=slopes(first,last)
      result.states[actor].add mood.state.during(first,peak,hold,last)
    for action in E:
      for m in b.moves[actor][action]:
        let first=m.onset.resolve(take)
        let last=m.stop.resolve(take)
        var g=Gesture(onset:first,stop:last,weight:m.weight)
        case m.shape
        of sustained:
          if first>=last:raise newException(ValueError,"Invalid sustained change")
          g.sustained=true
          g.peak=last
        of span:(g.peak,g.hold)=slopes(first,last)
        of precise:
          g.peak=m.peak.resolve(take)
          g.hold=m.hold.resolve(take)
        if not g.sustained:discard beat(first,g.peak,g.hold,last,first)
        result.actions[actor][action].add g

func reactionsAt*[A,M,V,E](scene:SceneScript[A,M,V,E],actor:A,s:float32):array[E,float64] =
  for action in E:
    var value=0.0
    for g in scene.actions[actor][action]:
      let w=if g.sustained:ease(g.onset,g.peak,s) else:beat(g.onset,g.peak,g.hold,g.stop,s)
      value+=g.weight*w
    result[action]=clamp(value,0.0,1.0)

func pushAt*[A,M,V,E](scene:SceneScript[A,M,V,E],index:int,frame:float32):float32 =
  let move=scene.pushes[index]
  if move.last>0:result=move.metres*ease(move.first.float32,move.last.float32,frame)

func checkRecording*[A,M,V,E](scene:SceneScript[A,M,V,E],index:int,role,text:string):A =
  ## Refuse stale performances before building the lip sync or rendering.
  if index notin 0..<scene.lines.len:raise newException(ValueError,"Unexpected dialogue line")
  let line=scene.lines[index]
  if role != $line.speaker or text!=line.text:
    raise newException(ValueError,"Recording mismatch at line " & $(index+1) & " (" & $line.speaker & "): " & line.text)
  line.speaker

func perform*[A,M,V,E](book:ScriptBook[A,M,V,E],take:openArray[RecordedLine],fps=24):SceneScript[A,M,V,E] =
  ## Resolve once per take. Frame sampling needs no text or recording lookups.
  if take.len!=book.scene.lines.len:
    raise newException(ValueError,"Expected " & $book.scene.lines.len & " recorded lines")
  for i,r in take:
    discard book.scene.checkRecording(i,r.role,r.text)
    if r.start<0 or r.samples<=0 or r.start>high(int)-r.samples or
        r.windows.len!=wordsOf(r.text).len:
      raise newException(ValueError,"Invalid recording or word count at line " & $(i+1))
    var past=0
    for w in r.windows:
      if w.onset<past or w.release<=w.onset or w.release>r.samples:
        raise newException(ValueError,"Invalid word timing at line " & $(i+1))
      past=w.release
  stage(book,take,fps)

proc lowerScript(actors,marks,views,actions,body:NimNode,recorded:bool):NimNode =
  ## Lower only known directions. Ordinary Nim type checking handles
  ## the cast, marks, angles and actions supplied by each production.
  let b=genSym(nskVar,"script")
  var steps=newStmtList()
  steps.add quote do:
    var `b`:ScriptBook[`actors`,`marks`,`views`,`actions`]
  proc point(n:NimNode):NimNode =
    result=newCall(bindSym"pin",b,n)
    result.copyLineInfo(n)
  proc emit(n,op:NimNode,skipBody=false,times:set[range[0..255]]={}) =
    let call=newCall(op,b)
    call.copyLineInfo(n)
    for i in 1..<(n.len-ord(skipBody)):
      call.add(if i in times:point(n[i]) else:n[i])
    steps.add call
  proc isRange(n:NimNode):bool =
    n.kind==nnkInfix and n[0].eqIdent("..")
  proc gesture(d:NimNode) =
    if d.len==3 or (d.len==4 and d[3].kind==nnkExprEqExpr):
      let call=newCall(bindSym"reactionSpan",b,d[1],d[2],
                       point(newCall(bindSym"onLine")),point(newCall(bindSym"afterLine")))
      call.copyLineInfo(d)
      if d.len==4:call.add d[3]
      steps.add call
      return
    if d.len<4 or not isRange(d[3]):
      error("Use play actor, action, start..end or riseStart..peak, hold..end",d)
    let precise=d.len>=5 and isRange(d[4])
    let call=newCall(if precise:bindSym"react" else:bindSym"reactionSpan",b,d[1],d[2])
    call.copyLineInfo(d)
    for i in 3..<d.len:
      if i==3 or (i==4 and precise):
        call.add point(d[i][1])
        call.add point(d[i][2])
      else:call.add d[i]
    steps.add call
  proc command(n:NimNode):string =
    if n.kind notin {nnkCall,nnkCommand} or n[0].kind notin {nnkIdent,nnkSym}:error("Expected a scene direction",n)
    n[0].strVal
  var filming=false
  for i,n in body:
    case command(n)
    of "actor":
      if filming:error("Introduce actors before the first shot",n)
      emit(n,bindSym"introduce")
    of "shot":
      filming=true
      if n.len notin [3,4]:error("Use shot angle or shot frame, angle",n)
      n[^1].expectKind nnkStmtList
      emit(n,bindSym"startShot",true)
      for d in n[^1]:
        case command(d)
        of "say":emit(d,bindSym"speak")
        of "continueLine":emit(d,bindSym"continueSpeech")
        of "hearOut":emit(d,bindSym"listen")
        of "hold":emit(d,bindSym"requireHold")
        of "silence":emit(d,bindSym"requirePause")
        of "look":
          if d.len==3:
            let cue=d.copyNimTree
            cue.add newCall(bindSym"onLine")
            emit(cue,bindSym"shift",times={3})
          else:emit(d,bindSym"shift",times={3})
        of "play":gesture(d)
        of "ramp":emit(d,bindSym"sustain",times={3,4})
        of "laugh":emit(d,bindSym"pulse",times={2})
        of "feel":emit(d,bindSym"emote")
        of "push":emit(d,bindSym"dolly")
        of "frameOn","travel":
          let moving=command(d)=="travel"
          let first=if moving:3 else:1
          if d.len<=first:error("Use frameOn actor[, options] or travel start, stop, slide=...",d)
          let spec=newCall(if moving:bindSym"travelBy" else:bindSym"framing")
          spec.copyLineInfo(d)
          for j in first..<d.len:spec.add d[j]
          let call=if moving:newCall(bindSym"addMotion",b,point(d[1]),point(d[2]),spec)
                   else:newCall(bindSym"composeFrame",b,spec)
          call.copyLineInfo(d)
          steps.add call
        of "rackFocus":
          d.expectLen(5)
          emit(d,bindSym"focusChange",times={3,4})
        else:
          if d.len!=2 or d[1].kind notin {nnkStrLit,nnkTripleStrLit}:
            error("Unknown shot direction " & command(d),d)
          let call=newCall(bindSym"speak",b,d[0],d[1])
          call.copyLineInfo(d)
          steps.add call
    of "finish":
      if i!=body.len-1:error("Nothing may follow finish",n)
      emit(n,bindSym"finishScene")
    else:error("Expected actor, shot or finish",n)
  if body.len==0 or command(body[^1])!="finish":error("Close the script with finish and its end frame",body)
  result=newBlockStmt(steps)

  if not recorded:result=newCall(bindSym"stage",result,newNimNode(nnkBracket))

macro screenplay*(actors,marks,views,actions,body:untyped):untyped =
  lowerScript(actors,marks,views,actions,body,false)

macro recordedScene*(actors,marks,views,actions,body:untyped):untyped =
  ## Validate words at author time. Bind the actual performance with perform.
  lowerScript(actors,marks,views,actions,body,true)
