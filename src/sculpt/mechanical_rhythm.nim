## Authoring checks on local drive schedules. No mesh, camera or world
## motion is needed. Only banks named by the director are constrained.
import std/[algorithm,macros]
from ./socketrail import StrokeWindow, ShuttleBank
from ./industrial import RamStroke, ramTravel, strokeWindow
from ./folding import FoldBank, foldWindows, foldAt, seconds
from ./actionscore import ActionPlan, actionTick, actionEnd, sourceSeconds

type RhythmLimits* = object
  minRatio,maxCluster,clusterWidth,maxGap,maxSimilar:float32
  requirePass:bool

func rhythm*(minRatio=2'f32,maxCluster=0.5'f32,clusterWidth=0.025'f32,
             maxGap=0.1'f32,requirePass=false,maxSimilar=2'f32/3):RhythmLimits =
  ## Ratio compares longest to shortest travel time, independent of distance.
  ## Width and gap are fractions of the whole bank's active span. A pass
  ## means a follower starts later and seats earlier than its leader.
  if not (minRatio>=1 and minRatio<Inf and maxCluster>0 and maxCluster<=1 and
          clusterWidth in 0'f32..1'f32 and maxGap in 0'f32..1'f32 and
          maxSimilar>0 and maxSimilar<=1):
    raise newException(ValueError,"Invalid mechanical rhythm limits")
  RhythmLimits(minRatio:minRatio,maxCluster:maxCluster,clusterWidth:clusterWidth,
               maxGap:maxGap,requirePass:requirePass,maxSimilar:maxSimilar)

proc verify(name:string,r:RhythmLimits,bank:openArray[StrokeWindow]) {.compileTime.} =
  template fail(msg:string) = raise newException(ValueError,name & ": " & msg)
  if bank.len<2:fail("need at least two independent strokes")
  var starts,stops,durations:seq[float32]
  for i,w in bank:
    let duration=w.seat-w.release
    if not (duration>0 and duration<Inf):fail("invalid stroke " & $i)
    durations.add duration
    starts.add w.release
    stops.add w.seat
  starts.sort()
  stops.sort()
  durations.sort()
  let span=stops[^1]-starts[0]
  if span>=Inf:fail("nonfinite bank span")
  let eps=span*1e-6'f32
  let ratio=durations[^1]/durations[0]
  if ratio*(1+1e-6'f32)<r.minRatio:
    fail("duration ratio " & $ratio & " below " & $r.minRatio &
         ". Vary the drive efforts or stroke durations")
  # One very slow outlier must not disguise a bank of identical followers.
  var first=0
  for i,duration in durations:
    while duration>durations[first]*(1+r.clusterWidth)+eps:inc first
    if (i-first+1).float32>r.maxSimilar*bank.len.float32:
      fail($(i-first+1) & "/" & $bank.len & " strokes have nearly identical durations")
  # Sliding windows catch a burst across a frame or bin boundary.
  let width=span*r.clusterWidth
  for kind,events in [starts,stops]:
    var left=0
    for right,t in events:
      while t-events[left]>width+eps:inc left
      let count=right-left+1
      if count.float32>r.maxCluster*bank.len.float32:
        fail($count & "/" & $bank.len & (if kind==0:" releases" else:" seats") &
             " clustered near " & $t & ". Stagger the drives")
  # At start i there are i preceding releases. If i stops have also
  # happened, the entire mechanism was idle since stop i-1.
  for i in 1..<starts.len:
    if starts[i]-stops[i-1]>r.maxGap*span+eps:
      fail("no drive moving from " & $stops[i-1] & " to " & $starts[i])
  if r.requirePass:
    for leader in bank:
      for follower in bank:
        if follower.release-leader.release>width+eps and leader.seat-follower.seat>width+eps:
          return
    fail("no later release seats ahead of its leader")

proc verify(name:string,r:RhythmLimits,bank:openArray[RamStroke]) {.compileTime.} =
  var windows:seq[StrokeWindow]
  for rod in bank:windows.add rod.strokeWindow
  verify(name,r,windows)

proc verify(name:string,r:RhythmLimits,bank:FoldBank) {.compileTime.} =
  let windows=bank.foldWindows
  if windows.len!=bank.count or windows.len==0:
    raise newException(ValueError,name & ": uniform fan. Use drivenBy with one drive per leaf")
  verify(name,r,windows)
  let rest=bank.foldAt(0)
  for i,leaf in bank.foldAt(1):
    if leaf.pose==rest[i].pose:
      raise newException(ValueError,name & ": leaf " & $i & " has no local travel")

proc verify[N:static[int]](name:string,r:RhythmLimits,bank:ShuttleBank[N]) {.compileTime.} =
  # The intentional dwell between opening and return is not an idle fault.
  verify(name & ".outward",r,bank.outward)
  verify(name & ".inward",r,bank.inward)

proc verify[N,K:static[int]](name:string,r:RhythmLimits,rows:array[N,ShuttleBank[K]]) {.compileTime.} =
  static: doAssert N>0
  for i,row in rows:
    verify(name & "[" & $i & "]",r,row)

macro checkRhythm*(limits:typed,banks:varargs[untyped]):untyped =
  ## Check each named bank separately, with its source expression in errors.
  if banks.len==0:error("Name at least one mechanical bank",limits)
  result=newStmtList()
  for bank in banks:
    let test=newCall(bindSym"verify",newLit(bank.repr),limits,bank)
    test.copyLineInfo(bank)
    result.add newTree(nnkStaticStmt,test)

template checkInterlock*(lifts,slides:untyped) =
  ## For each adjacent pair, its own guide has to clear before travel.
  static:
    doAssert lifts.len>0 and lifts.len==slides.len,"Expected one lift per slide"
    for i in 0..<lifts.len:
      let lift=lifts[i].strokeWindow
      let slide=slides[i].strokeWindow
      doAssert lift.release<lift.seat and lift.seat<=slide.release and slide.release<slide.seat,
        astToStr(slides) & "[" & $i & "] must wait for " & astToStr(lifts) & "[" & $i & "]"

proc verifyActivity[A:enum](plan:ActionPlan[A],first,last,maxStill:int,
                            drives:openArray[RamStroke],name:string) {.compileTime.} =
  if first<0 or last<=first or last>plan.actionEnd.frame or maxStill<0 or drives.len==0:
    raise newException(ValueError,"Invalid activity range for " & name)
  var still=0
  var before=seconds(plan.sourceSeconds(plan.actionTick(first)))
  for frame in first+1..last:
    let now=seconds(plan.sourceSeconds(plan.actionTick(frame)))
    inc still
    for rod in drives:
      # Rounding at a stroke's edge is not motion.
      if abs(rod.ramTravel(now)-rod.ramTravel(before))>1e-6'f32:
        still=0
        break
    if still>maxStill:
      raise newException(ValueError,name & " idle across edit frames " &
        $(frame-still) & ".." & $frame & ". Check the source clock and drive coverage")
    before=now

template checkActivity*(plan,first,last,maxStill,drives:untyped) =
  ## Inclusive edit-frame marks. A source hold counts as still, even with
  ## an active camera, and a stroke shorter than a frame still registers.
  static:
    verifyActivity(plan,first,last,maxStill,drives,astToStr(drives))

# A common carrier transports every socket. Independent drives operate in
# that moving frame. The second stroke is the short pull into the keeper.
from ./socketrail import actuatorCascade
type
  FollowerBank*[N:static[int]] = object
    body*:StrokeWindow
    slides*,catches*:array[N,StrokeWindow]
  FollowerMotion* = object
    slide*,lock*,lift*:float32

func planFollowers*[N:static[int]](body:StrokeWindow,first,last,overlap:float32,
    effort:array[N,float32]):FollowerBank[N] =
  ## One long feed may pass several catches. Reserve the final fraction
  ## of each drive for a hard seat, even when its carrier is still moving.
  if not (body.release<body.seat and body.seat-body.release<Inf and
          first<body.seat and last>body.release):
    raise newException(ValueError,"Followers must overlap a valid carrier stroke")
  result.body=body
  let row=actuatorCascade(first,last,overlap,effort)
  for i,w in row:
    let duration=w.seat-w.release
    let split=w.seat-min(0.215'f32,duration*0.31'f32)
    result.slides[i]=StrokeWindow(release:w.release,seat:split)
    result.catches[i]=StrokeWindow(release:split,seat:w.seat)

template followerBank*(bodyWindow,first,last,overlap,effort:untyped):untyped =
  ## Compile the actual local feeds. A well timed carrier cannot hide
  ## identical travel times or a simultaneous stop across the attachments.
  block:
    const plan=planFollowers(bodyWindow,first,last,overlap,effort)
    checkRhythm(rhythm(minRatio=3,requirePass=true,maxGap=0.19),plan.slides)
    checkRhythm(rhythm(minRatio=3,requirePass=true),actuatorCascade(first,last,overlap,effort))
    plan

func carrierAt*[N:static[int]](bank:FollowerBank[N],t:float32):float32 =
  let x=clamp((t-bank.body.release)/(bank.body.seat-bank.body.release),0'f32,1'f32)
  x*x*(3-2*x)

func followerAt*[N:static[int]](bank:FollowerBank[N],i:int,t:float32):FollowerMotion =
  ## Trapezoidal feed with short acceleration and braking ramps. The
  ## remaining lift is taken out in the last stroke. No integrated state.
  let a=bank.slides[i]
  let b=bank.catches[i]
  let x=clamp((t-a.release)/(a.seat-a.release),0'f32,1'f32)
  let y=clamp((t-b.release)/(b.seat-b.release),0'f32,1'f32)
  const edge=0.14'f32
  result.slide=(if x<edge: x*x/(2*edge)
                elif x>1-edge: 1-edge-(1-x)*(1-x)/(2*edge)
                else: x-edge/2)/(1-edge)
  result.lock=y*y*(2-y)
  result.lift=result.slide*(1-result.lock)
