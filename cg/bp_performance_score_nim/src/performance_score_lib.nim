## Static cues, expressed in integer ticks. A score is local to a performance.
import std/macros
import cue_declarations_lib, performance_cues_lib
export Mix

type
  CueMark* = object
    id*, span*:string
    tick*, parent*:int
  Curve*[A,L] = object
    actor*:A
    lane*:L
    mark*, peak*, hold*, past*:int
    strength*:float32
    mode*:Mix
    span*:string
  PerformanceScore*[A,L] = object
    duration*:int
    marks*:seq[CueMark]
    curves*:seq[Curve[A,L]]

func putMark[A,L](s:var PerformanceScore[A,L], id,span:string, parent,offset:int) =
  let base = if parent<0: 0 else: s.marks[parent].tick
  if s.duration<=0 or offset < -base or offset>s.duration-base:
    raise newException(ValueError,"Mark outside performance " & id & " at " & span)
  s.marks.add CueMark(id:id,span:span,tick:base+offset,parent:parent)

func putCurve[A,L](s:var PerformanceScore[A,L],actor:A,lane:L,mark,attack,hold,release:int,
                   strength:float32,mode:Mix,span:string) =
  let t = s.marks[mark].tick
  if attack<=0 or release<=0 or hold<0 or attack>s.duration-t or
      hold>s.duration-t-attack or release>s.duration-t-attack-hold or
      not (strength>=0 and strength<=1):
    raise newException(ValueError,"Invalid curve at " & span)
  s.curves.add Curve[A,L](actor:actor,lane:lane,mark:mark,peak:t+attack,
    hold:t+attack+hold,past:t+attack+hold+release,strength:strength,mode:mode,span:span)

func validated[A,L](s:PerformanceScore[A,L]):PerformanceScore[A,L] =
  type Key=tuple[actor:A,lane:L]
  var windows:seq[Window[Key]]
  for c in s.curves:
    windows.add Window[Key](key:(c.actor,c.lane),first:s.marks[c.mark].tick,
      past:c.past,mode:c.mode,span:c.span)
  discard checked(windows)
  s

func atMark*[A,L](s:PerformanceScore[A,L],name:string):int =
  for m in s.marks:
    if m.id==name: return m.tick
  raise newException(ValueError,"Unknown mark " & name)

func smooth(n,d:int):float32 =
  let t=n.float32/d.float32
  t*t*(3-2*t)

func sampleAt*[A,L:enum](s:PerformanceScore[A,L], actor:A,tick:int):array[L,float32] =
  ## Outside the performance return rest, including negative shutter offsets.
  ## In declaration order, additive sums saturate and override replaces the lane.
  for c in s.curves:
    if c.actor!=actor or tick>=c.past: continue
    let first=s.marks[c.mark].tick
    if tick<first: continue
    let k=if tick<c.peak: smooth(tick-first,c.peak-first)
          elif tick<=c.hold: 1'f32
          else: smooth(c.past-tick,c.past-c.hold)
    let v=c.strength*k
    if c.mode==additive: result[c.lane]=min(1'f32,result[c.lane]+v)
    else: result[c.lane]=v

macro performance*(actors,lanes:typedesc,length:untyped,body:untyped):untyped =
  let tree=cueTree(body)
  let s=genSym(nskVar,"building")
  let score=genSym(nskConst,"score")
  var statements=newStmtList()
  for m in tree.marks:
    let parent=if m.len==3: -1 else: tree.marks.position(m[2])
    statements.add newCall(bindSym"putMark",s,newLit(m[1].strVal),newLit(m[1].lineInfo),
      newLit(parent),m[^1])
  for d in tree.drives:
    statements.add newCall(bindSym"putCurve",s,d[1],d[2],newLit(tree.marks.position(d[3])),
      d[4],d[5],d[6],d[7],d[8],newLit(d.lineInfo))
  result=quote do:
    block:
      const `score` = block:
        var `s`=PerformanceScore[`actors`,`lanes`](duration:`length`)
        `statements`
        validated(`s`)
      `score`
