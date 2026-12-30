## Joint space at the assembly datum. Cartesian +X right, +Y up, +Z forward.
## Each axis is a scalar (mm, degrees or normalized travel) in its mount frame.
## Collision and linkage feasibility belong to the supplied edge predicate.
import std/[algorithm, heapqueue, tables, math]

type
  JointLimit* = object
    low, high, speed: float32
    divisions: int
    corners: seq[float32]
  RouteStatus* = enum
    noGridRoute, routed, startBlocked, goalBlocked, searchLimit
  JointRoute*[K: enum] = object
    status*: RouteStatus
    stops*: seq[array[K,float32]]
    seconds*: seq[float64]  ## Cumulative arrival times, beginning at zero.
    tested*, rejected*: int
  EdgeTest*[K: enum] = proc(a,b: array[K,float32]): bool {.closure.}

func jointLimit*(low,high,speed: float32, divisions: int): JointLimit =
  ## Inclusive finite stops, speed in coordinate units/s, positive grid count.
  if not (low < high and abs(low)<Inf and abs(high)<Inf and
          speed>0 and speed<Inf and divisions>0):
    raise newException(ValueError,"Expected ordered stops, positive speed and divisions")
  JointLimit(low:low,high:high,speed:speed,divisions:divisions)

func between*[K:enum](a,b:array[K,float32], t:float64):array[K,float32] =
  ## Normalized travel for one synchronized stroke. Preserve exact end values.
  if not (t>=0 and t<=1):raise newException(ValueError,"Invalid stroke fraction")
  if t==0:return a
  if t==1:return b
  for k in K:result[k]=(a[k].float64+(b[k].float64-a[k].float64)*t).float32

func atSeconds*[K:enum](path:JointRoute[K], t:float64):array[K,float32] =
  ## Hold the reached pose after the last stroke. Never play an incomplete route.
  if path.status!=routed or path.stops.len==0 or not (t>=0 and t<Inf):
    raise newException(ValueError,"Missing route or invalid time")
  for i in 1..<path.stops.len:
    if t<=path.seconds[i]:
      return between(path.stops[i-1],path.stops[i],
        (t-path.seconds[i-1])/(path.seconds[i]-path.seconds[i-1]))
  path.stops[^1]

func childLimit*[K:enum](path:JointRoute[K], divisions:int):JointLimit =
  ## One normalized parent axis traverses a solved child in either direction.
  ## Keep every child turn in the collision tests and in the returned path.
  if path.status!=routed or path.stops.len<2 or path.seconds.len!=path.stops.len or
      path.seconds[0]!=0 or not (path.seconds[^1]>0 and path.seconds[^1]<Inf):
    raise newException(ValueError,"Expected a solved moving child")
  result=jointLimit(0,1,(1/path.seconds[^1]).float32,divisions)
  var last=0'f32
  for i in 1..<path.seconds.high:
    let phase=(path.seconds[i]/path.seconds[^1]).float32
    if not (phase>last and phase<1):
      raise newException(ValueError,"Unrepresentable child stroke")
    result.corners.add phase
    last=phase

func atPhase*[K:enum](path:JointRoute[K],phase:float32):array[K,float32] =
  ## Normalized playback. Hit the exact joint values at each stored corner.
  if not (phase>=0 and phase<=1) or path.status!=routed or path.seconds.len==0:
    raise newException(ValueError,"Missing child route or invalid phase")
  if path.seconds.len==1:return path.atSeconds(0)
  let duration=path.seconds[^1]
  var prev=0'f32
  for i in 1..<path.seconds.len:
    let stop=(path.seconds[i]/duration).float32
    if phase<=stop:
      return between(path.stops[i-1],path.stops[i],
                     (phase.float64-prev.float64)/(stop.float64-prev.float64))
    prev=stop

func splitStroke[K:enum](limits:array[K,JointLimit], a,b:array[K,float32]):
    seq[array[K,float32]] =
  ## Merge all child breakpoints in traversal order. Snap the generating
  ## coordinate to its exact corner even when going backwards.
  var cuts:seq[tuple[fraction:float64, axis:K, value:float32]]
  for k in K:
    for v in limits[k].corners:
      if min(a[k],b[k])<v and v<max(a[k],b[k]):
        cuts.add ((v.float64-a[k].float64)/(b[k].float64-a[k].float64),k,v)
  cuts.sort()
  var previous= -1.0
  for cut in cuts:
    if cut.fraction!=previous:result.add between(a,b,cut.fraction)
    result[^1][cut.axis]=cut.value
    previous=cut.fraction
  result.add b

proc jointRoute*[K:enum](limits:array[K,JointLimit], start,goal:array[K,float32],
                         clear:EdgeTest[K], maxTests:int):JointRoute[K] =
  ## Best-first search. Try coordinated travel, then explore neighboring
  ## grid settings in either direction, even on axes already at their target.
  ## Include both exact inputs in the grid. Never round a live joint to a stop.
  ## clear must test the full linear stroke and stationary poses. It must
  ## depend only on the settings, never on elapsed time or search history.
  type State = array[K,float32]
  if maxTests<1 or clear==nil:raise newException(ValueError,"Missing search budget or edge test")
  var grid:array[K,seq[float32]]
  for k in K:
    let d=limits[k]
    if d.divisions<=0 or not (start[k]>=d.low and start[k]<=d.high and
                             goal[k]>=d.low and goal[k]<=d.high):
      raise newException(ValueError,"Invalid joint or setting: " & $k)
    grid[k]= @[d.low,d.high,start[k],goal[k]]
    for i in 1..<d.divisions:
      grid[k].add (d.low.float64+(d.high.float64-d.low.float64)*i.float64/d.divisions.float64).float32
    grid[k].sort()
  func duration(a,b:State):float64 =
    for k in K:result=max(result,abs(a[k].float64-b[k].float64)/limits[k].speed.float64)
  template accepts(a,b:State):bool =
    block:
      var source=a
      var ok=true
      for target in splitStroke(limits,a,b):
        if result.tested>=maxTests:
          result.status=searchLimit
          return
        inc result.tested
        if not clear(source,target):
          inc result.rejected
          ok=false
          break
        source=target
      ok
  if not accepts(start,start):
    result.status=startBlocked
    return
  if start!=goal and not accepts(goal,goal):
    result.status=goalBlocked
    return
  var previous:Table[State,State]
  var cost:Table[State,float64]
  var queue:HeapQueue[tuple[estimate,remaining:float64, index:int]]
  var nodes= @[start]
  cost[start]=0
  queue.push((duration(start,goal),duration(start,goal),0))
  while queue.len>0:
    let item=queue.pop()
    let here=nodes[item.index]
    if item.estimate>cost[here]+item.remaining:continue
    if here==goal or accepts(here,goal):
      result.status=routed
      result.stops.add goal
      var p=here
      if p!=goal:result.stops.add p
      while p!=start:
        p=previous[p]
        result.stops.add p
      result.stops.reverse()
      let coarse=result.stops
      result.stops= @[start]
      for i in 1..<coarse.len:
        for q in splitStroke(limits,coarse[i-1],coarse[i]):
          if q!=result.stops[^1]:result.stops.add q
      result.seconds.add 0
      for i in 1..<result.stops.len:
        result.seconds.add result.seconds[^1]+duration(result.stops[i-1],result.stops[i])
      return
    for k in K:
      for index in [grid[k].lowerBound(here[k])-1, grid[k].upperBound(here[k])]:
        if index<0 or index>=grid[k].len:continue
        var next=here
        next[k]=grid[k][index]
        let price=cost[here]+duration(here,next)
        if next==goal or price>=cost.getOrDefault(next,Inf):continue
        if not accepts(here,next):continue
        previous[next]=here
        cost[next]=price
        let remaining=duration(next,goal)
        queue.push((price+remaining,remaining,nodes.len))
        nodes.add next
  result.status=noGridRoute

proc refinedRoute*[K:enum](limits:array[K,JointLimit], start,goal:array[K,float32],
    clear:EdgeTest[K], confirm:proc(a,b:array[K,float32],seconds:float64):bool,
    maxTests:int):JointRoute[K] =
  ## Recheck a provisional path at higher resolution. Feed failed edges back
  ## to the search, preserving successful work. Count actual predicate calls.
  if confirm==nil or clear==nil or maxTests<1:
    raise newException(ValueError,"Expected predicates and a positive budget")
  type
    State=array[K,float32]
    Grade=enum denied, provisional, verified
  var cache:Table[(State,State),Grade]
  var tested,rejected=0
  var spent=false
  proc probe(a,b:State):bool =
    let key=(a,b)
    if key notin cache:
      if tested>=maxTests:
        spent=true
        return false
      inc tested
      if clear(a,b):
        cache[key]=if a==b:verified else:provisional
      else:
        cache[key]=denied
        inc rejected
    cache[key]!=denied
  while true:
    let path=jointRoute(limits,start,goal,probe,maxTests)
    if spent or path.status!=routed:
      result.status=if spent:searchLimit else:path.status
      break
    var ok=true
    for i in countdown(path.stops.high,1):
      let key=(path.stops[i-1],path.stops[i])
      if cache[key]==verified:continue
      if tested>=maxTests:
        result.status=searchLimit
        spent=true
        break
      inc tested
      if confirm(key[0],key[1],path.seconds[i]-path.seconds[i-1]):
        cache[key]=verified
      else:
        cache[key]=denied
        inc rejected
        ok=false
        break
    if spent:break
    if ok:
      result=path
      break
  result.tested=tested
  result.rejected=rejected

type
  AxisMotion* = object
    position*, velocity*: float64
  Transfer = object
    entry: AxisMotion
    goal, accel, ramp, coast, finish: float64
  BankTransfer*[K:enum] = object
    axes: array[K,Transfer]
    duration*: float64

func transfer(limit:JointLimit,entry:AxisMotion,goal,accel:float64):Transfer =
  ## Bounded double integrator. Aim from the *braking point* to the target,
  ## so an overshooting axis brakes through zero before coming back.
  let speed=limit.speed.float64
  let v=entry.velocity
  let x=entry.position
  if not (accel>0 and accel<Inf and speed>0 and abs(v)<=speed and
      x>=limit.low and x<=limit.high and goal>=limit.low and goal<=limit.high):
    raise newException(ValueError,"Invalid joint entry, goal or acceleration")
  let stop=x+0.5*v*abs(v)/accel
  # Re-evaluating the braking point on the final ramp can round one ulp
  # past the exact end stop. Bound roundoff in the operands, never in grid units.
  let eps=64e-16*max(abs(x),abs(stop-x))
  if not (abs(stop)<Inf and stop>=limit.low.float64-eps and stop<=limit.high.float64+eps):
    raise newException(ValueError,"Cannot brake before joint stop at " & $stop & " from " & $entry)
  if v!=0 and abs(goal-stop)<=eps:
    return Transfer(entry:entry,goal:goal,accel:copySign(accel,v),finish:abs(v)/accel)
  let sign=if goal>=stop:1.0 else: -1.0
  let distance=sign*(goal-x)
  let peak2=max(0.0,accel*distance+0.5*v*v)
  let top=min(speed,sqrt(peak2))
  let ramp=max(0.0,(top-sign*v)/accel)
  let coast=max(0.0,(peak2-speed*speed)/(accel*speed))
  result=Transfer(entry:entry,goal:goal,accel:sign*accel,ramp:ramp,coast:coast,
                  finish:ramp+coast+top/accel)
  if not (result.finish>=0 and result.finish<Inf and peak2<Inf):
    raise newException(ValueError,"Unrepresentable joint transfer")

func retarget*[K:enum](limits:array[K,JointLimit],entry:array[K,AxisMotion],
    goal:array[K,float32],acceleration:array[K,float64]):BankTransfer[K] =
  ## Each axis arrives at rest under its own speed and acceleration limits.
  ## Callers still need to check coupled constraints and intermediate stock.
  for k in K:
    result.axes[k]=transfer(limits[k],entry[k],goal[k],acceleration[k])
    result.duration=max(result.duration,result.axes[k].finish)

func motionAt*[K:enum](plan:BankTransfer[K],seconds:float64):array[K,AxisMotion] =
  if not (seconds>=0 and seconds<Inf):
    raise newException(ValueError,"Invalid transfer time")
  for k in K:
    let a=plan.axes[k]
    if seconds==0:result[k]=a.entry
    elif seconds>=a.finish:result[k]=AxisMotion(position:a.goal)
    elif seconds<a.ramp+a.coast:
      let dt=min(seconds,a.ramp)
      let v=a.entry.velocity+a.accel*dt
      result[k]=AxisMotion(position:a.entry.position+dt*(a.entry.velocity+v)*0.5+
          (seconds-dt)*v,velocity:v)
    else:
      let dt=a.finish-seconds
      result[k]=AxisMotion(position:a.goal-0.5*a.accel*dt*dt,velocity:a.accel*dt)

func eventTimes*[K:enum](plan:BankTransfer[K],axis:K,
                         corners:openArray[float64]):seq[float64] =
  ## Braking turns, rate changes and each passage through child corners.
  ## There can be two crossings of one corner, even for a short transfer.
  let a=plan.axes[axis]
  let turn= -a.entry.velocity/a.accel
  if turn>0 and turn<a.ramp:result.add turn
  for t in [a.ramp,a.ramp+a.coast,a.finish]:
    if t>0 and (result.len==0 or t>result[^1]):result.add t
  let pivot=clamp(turn,0.0,a.ramp)
  for x in corners:
    if not (abs(x)<Inf):raise newException(ValueError,"Invalid corner")
    for (first,last) in [(0.0,pivot),(pivot,a.finish)]:
      var lo=first
      var hi=last
      let start=plan.motionAt(first)[axis].position
      let stop=plan.motionAt(last)[axis].position
      if x<=min(start,stop) or x>=max(start,stop):continue
      for i in 0..<54:
        let mid=(lo+hi)*0.5
        if (plan.motionAt(mid)[axis].position<x)==(start<stop):lo=mid
        else:hi=mid
      result.add (lo+hi)*0.5
  result.sort()

type
  TransferTrack*[K:enum] = object
    ## Persistent history. A new command replaces only the future of its
    ## branch. Times are absolute in the caller's source clock.
    starts:seq[float64]
    strokes:seq[BankTransfer[K]]

func trackFrom*[K:enum](plan:BankTransfer[K], start=0.0):TransferTrack[K] =
  if not (start>=0 and start+plan.duration<Inf) or plan.axes[low(K)].accel==0:
    raise newException(ValueError,"Invalid initial transfer")
  result.starts.add start
  result.strokes.add plan

func decisions*[K:enum](track:TransferTrack[K]):seq[float64] =
  track.starts

func finishAt*[K:enum](track:TransferTrack[K]):float64 =
  if track.starts.len==0:raise newException(ValueError,"Empty transfer track")
  track.starts[^1]+track.strokes[^1].duration

func motionAt*[K:enum](track:TransferTrack[K],seconds:float64):array[K,AxisMotion] =
  if track.starts.len==0 or not (seconds>=track.starts[0] and seconds<Inf):
    raise newException(ValueError,"Time outside transfer history")
  let i=track.starts.upperBound(seconds)-1
  let plan=track.strokes[i]
  # Avoid losing an ulp of the final braking interval at a nonzero origin.
  let dt=if seconds==track.starts[i]:0.0
         elif seconds>=track.starts[i]+plan.duration:plan.duration
         else:seconds-track.starts[i]
  plan.motionAt(dt)

func retargetAt*[K:enum](track:TransferTrack[K],seconds:float64,
    limits:array[K,JointLimit],goal:array[K,float32],
    acceleration:array[K,float64]):TransferTrack[K] =
  ## Take every signed velocity from the same instant. Commands issued in
  ## a hold start at rest. A second command at the same instant supersedes
  ## the first, including its as-yet unplayed events.
  let next=limits.retarget(track.motionAt(seconds),goal,acceleration)
  if not (seconds+next.duration<Inf):
    raise newException(ValueError,"Unrepresentable transfer time")
  for i,t in track.starts:
    if t>=seconds:break
    result.starts.add t
    result.strokes.add track.strokes[i]
  result.starts.add seconds
  result.strokes.add next

func eventTimes*[K:enum](track:TransferTrack[K],axis:K,
                         corners:openArray[float64]):seq[float64] =
  ## Include each decision and only events belonging to retained strokes.
  for i,start in track.starts:
    let until=if i<track.starts.high:track.starts[i+1] else:Inf
    result.add start
    for dt in track.strokes[i].eventTimes(axis,corners):
      let t=start+dt
      if t>=until:break
      if t>result[^1]:result.add t
