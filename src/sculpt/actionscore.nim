## Compile a sequence of camera beats against a primary take and a second
## performance track. Edits and the listener share the same integer clock.
import std/[macros, json, math]
from ../../cg/data_performance_cues_nim/src/performance_cues_lib import RateChange, rateChange, local
import ./effects

type
  ActionMark* = object
    frame*,source*,aux*:int
  ActionStep*[A:enum] = object
    angle*:A
    duration*:ActionMark
    ease:int
  ShotRange*[A:enum] = object
    angle*:A
    first*,past*:ActionMark  ## Half-open range on all three frame clocks.
  ActionPlan*[A:enum] = object
    period:int64
    ends:seq[ActionMark]
    shots:seq[A]
    ramps:seq[tuple[enabled:bool,curve:RateChange]]
  ActionSample*[A:enum] = object
    angle*:A
    source*,aux*:Tick

func actionStep*[A:enum](angle:A,frames,source,aux:int):ActionStep[A] =
  if frames<=0 or source<0 or aux<0:
    raise newException(ValueError,"Expected a positive duration and nonnegative track advances")
  ActionStep[A](angle:angle,duration:ActionMark(frame:frames,source:source,aux:aux))

func rampStep*[A:enum](angle:A,frames,source,ease:int):ActionStep[A] =
  ## A smoothly retimed take. Both tracks follow the same source advance.
  if ease<=0 or ease>frames div 2 or ease>=source:
    raise newException(ValueError,"Ramp needs positive ease <= half the output and shorter than the source")
  result=actionStep(angle,frames,source,source)
  result.ease=ease

func actionPlan*[A:enum](fps:int,steps:openArray[ActionStep[A]]):ActionPlan[A] =
  if fps<=0 or 48000 mod fps!=0 or steps.len==0:
    raise newException(ValueError,"Expected one or more steps and an integral 48 kHz frame period")
  result.period=48000 div fps
  var endAt:ActionMark
  for step in steps:
    let d=step.duration
    discard actionStep(step.angle,d.frame,d.source,d.aux)
    # Linear interpolation multiplies a tick offset by a frame count.
    let limit=high(int64) div result.period
    if d.frame>limit-endAt.frame or d.source>limit-endAt.source or d.aux>limit-endAt.aux or
        (step.ease==0 and max(d.source,d.aux)>(high(int64)-d.frame div 2) div result.period div d.frame):
      raise newException(ValueError,"Action duration exceeds the tick range")
    if step.ease>0:
      if d.source!=d.aux:raise newException(ValueError,"A ramp needs equal track advances")
      result.ramps.add (true,rateChange(d.source*result.period,d.frame*result.period,
                                      step.ease*result.period))
    else:
      result.ramps.setLen(result.ramps.len+1)
    endAt.frame+=d.frame
    endAt.source+=d.source
    endAt.aux+=d.aux
    result.ends.add endAt
    result.shots.add step.angle

func singleAngle*[A](plan:ActionPlan[A],angle:A):ActionPlan[A] =
  ## Keep every beat and both clocks. The edit and sound pass see one shot.
  result=plan
  for shot in result.shots.mitems:shot=angle

func endMark*[A](plan:ActionPlan[A],index:int):ActionMark=plan.ends[index]

func actionEnd*[A](plan:ActionPlan[A]):ActionMark = plan.ends[^1]
func actionFps*[A](plan:ActionPlan[A]):int = int(48000 div plan.period)
func actionTick*[A](plan:ActionPlan[A],frame:int):Tick = Tick(frame*plan.period)

func shotRanges*[A](plan:ActionPlan[A]):seq[ShotRange[A]] =
  ## Consecutive beats on the same angle are one camera history. A return
  ## to an earlier lens after a cut starts a fresh range.
  var start:ActionMark
  for i,angle in plan.shots:
    if i==0 or angle!=plan.shots[i-1]:
      result.add ShotRange[A](angle:angle,first:start)
    start=plan.ends[i]
    result[^1].past=start

proc actionManifest*[A](plan:ActionPlan[A]):JsonNode =
  ## Renderer, encoder and sound conform share the same half-open intervals.
  result= %*{"fps":plan.actionFps,"frames":plan.actionEnd.frame,
             "sampleRate":48000,"shots":[]}
  for r in plan.shotRanges:
    result["shots"].add %*{"angle": $r.angle,"first":r.first.frame,
      "past":r.past.frame,"sourceFirst":r.first.source,"sourcePast":r.past.source}

func actionAt*[A](plan:ActionPlan[A],t:Tick):ActionSample[A] =
  ## Clamp shutter tails to the performance. A cut belongs to the next shot.
  var start:ActionMark
  let now=max(0'i64,int64(t))
  for i,stop in plan.ends:
    if now<stop.frame*plan.period or i==plan.ends.high:
      let span=stop.frame-start.frame
      let offset=min(now-start.frame*plan.period,span*plan.period)
      if plan.ramps[i].enabled:
        let advance=local(plan.ramps[i].curve,offset)
        return ActionSample[A](angle:plan.shots[i],source:Tick(start.source*plan.period+advance),
                               aux:Tick(start.aux*plan.period+advance))
      template mapTick(a,b:int):Tick =
        Tick(a*plan.period+(offset*(b-a)+span div 2) div span)
      return ActionSample[A](angle:plan.shots[i],source:mapTick(start.source,stop.source),
        aux:mapTick(start.aux,stop.aux))
    start=stop

func shutterTick*[A](plan:ActionPlan[A],t:Tick):Tick =
  ## Motion blur opens the shutter just before a frame's own tick. On the first
  ## frame of a shot those early samples would show the shot before the cut, a
  ## double exposure. Use this tick for everything in the frame, camera included.
  result=t
  for r in plan.shotRanges:
    let start=r.first.frame*plan.period
    if int64(t)<start and start-int64(t)<=plan.period div 2:return Tick(start)

func actionCue*[A](plan:ActionPlan[A],source:Tick):Tick =
  ## Earliest screen sample reaching this source tick, including holds
  ## and skipped ticks. Events outside the take are authoring errors.
  let goal=int64(source)
  if goal<0 or goal>plan.actionEnd.source*plan.period:
    raise newException(ValueError,"Cue outside the source take")
  var lo=0'i64
  var hi=plan.actionEnd.frame*plan.period
  while lo<hi:
    let mid=lo+(hi-lo) div 2
    if int64(plan.actionAt(Tick(mid)).source)<goal:lo=mid+1
    else:hi=mid
  Tick(lo)

func sourceSeconds*[A](plan:ActionPlan[A],screen:Tick):float32 =
  int64(plan.actionAt(screen).source).float32/48000

func screenSeconds*[A](plan:ActionPlan[A],source:float32):float32 =
  if not (source>=0 and source<=plan.actionEnd.source.float32/plan.actionFps.float32):
    raise newException(ValueError,"Cue outside the source take")
  int64(plan.actionCue(Tick(round(source*48000).int64))).float32/48000

proc actionEdit*[A](plan:ActionPlan[A],view:proc(angle:A):Composition {.closure.}):Edit =
  ## Adjacent beats on the same lens preserve temporal history.
  var changes:seq[Cut]
  for r in plan.shotRanges:
    if r.first.frame>0:
      let cue=Beat(name: $r.angle,tick:plan.actionTick(r.first.frame))
      changes.add cue.cut(view(r.angle))
  edit(view(plan.shots[0]),changes)

macro actionScore*(fps:typed,body:untyped):untyped =
  ## shot angle: beat name, outputFrames [, sourceAdvance [, auxAdvance]]
  ## ramp name, outputFrames, sourceFrames, easeFrames
  ## Beat names become checked tuple fields containing cumulative endpoints.
  let plan=genSym(nskLet,"plan")
  let fields=newTree(nnkTupleConstr,newTree(nnkExprColonExpr,ident"plan",plan))
  let steps=newNimNode(nnkBracket)
  for shot in body:
    if shot.kind notin nnkCallKinds or shot.len!=3 or not shot[0].eqIdent("shot") or
        shot[2].kind!=nnkStmtList:
      error("Expected shot angle: followed by beats",shot)
    for b in shot[2]:
      let ramp=b.kind in nnkCallKinds and b.len>0 and b[0].eqIdent("ramp")
      if ramp:
        if b.len!=5:error("Expected ramp name, frames, sourceFrames, easeFrames",b)
      elif b.kind notin nnkCallKinds or b.len notin 3..5 or not b[0].eqIdent("beat"):
        error("Expected beat or ramp inside shot",b)
      b[1].expectKind({nnkIdent,nnkSym})
      let name=ident(b[1].strVal)
      for field in fields:
        if name.eqIdent(field[0]):error("Duplicate action mark",name)
      for i in 2..<b.len:
        if b[i].kind in nnkIntLit..nnkInt64Lit and b[i].intVal < ord(i==2 or ramp):
          error("Invalid action duration",b[i])
      let step=if ramp:newCall(bindSym"rampStep",shot[1],b[2],b[3],b[4])
               else:newCall(bindSym"actionStep",shot[1],b[2],b[min(3,b.len-1)],
                            if b.len==5:b[4] else:b[2])
      step.copyLineInfo(b)
      fields.add newTree(nnkExprColonExpr,name,newCall(bindSym"endMark",plan,newLit(steps.len)))
      steps.add step
  if steps.len==0:error("Empty action score",body)
  result=quote do:
    block:
      let `plan`=actionPlan(`fps`,`steps`)
      `fields`
