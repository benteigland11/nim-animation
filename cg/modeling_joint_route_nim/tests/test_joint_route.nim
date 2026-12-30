import std/[unittest,math]
import joint_route_lib

type
  Axis = enum slide, lift
  State = array[Axis,float32]
const
  limits:array[Axis,JointLimit]=[jointLimit(-1,1,2,4),jointLimit(0,1,1,4)]
  a:State=[-0.713'f32,0]
  b:State=[0.927'f32,0]
static:
  doAssert not compiles(block:
    const invalid=jointLimit(1,1,1,8)
    discard invalid)

proc open(a,b:State):bool=true
proc gate(a,b:State):bool =
  a[slide]*b[slide]>0 or min(a[lift],b[lift])>=0.5
suite "Bounded joint motion":
  test "exact arbitrary endpoints, detour, speed limits and replay":
    for (start,goal) in [(a,b),(b,a)]:
      let p=jointRoute(limits,start,goal,gate,200)
      check p.status==routed
      check p.rejected>0 and p.stops.len>2
      check p.atSeconds(0)==start and p.atSeconds(p.seconds[^1]+1)==goal
      for i in 1..<p.stops.len:
        let elapsed=p.seconds[i]-p.seconds[i-1]
        check elapsed>0 and gate(p.stops[i-1],p.stops[i])
        check p.atSeconds(p.seconds[i])==p.stops[i]
        for k in Axis:
          check abs(p.stops[i][k]-p.stops[i-1][k]).float64<=elapsed*[2.0,1.0][ord(k)]+1e-6
      check p.stops==jointRoute(limits,start,goal,gate,200).stops
  test "stationary, simultaneous, disconnected and exhausted":
    check jointRoute(limits,a,a,open,1).stops== @[a]
    check jointRoute(limits,a,b,open,3).stops== @[a,b]
    proc fixed(x,y:State):bool=x==y
    let stuck=jointRoute(limits,a,b,fixed,200)
    check stuck.status==noGridRoute and stuck.stops.len==0
    expect ValueError:discard stuck.atSeconds(0)
    let limited=jointRoute(limits,a,b,gate,3)
    check limited.status==searchLimit and limited.tested==3 and limited.stops.len==0
  test "invalid setup and obstructed endpoints":
    proc outside(x,y:State):bool=x!=a and y!=a
    check jointRoute(limits,a,b,outside,5).status==startBlocked
    check jointRoute(limits,b,a,outside,5).status==goalBlocked
    expect ValueError:discard jointRoute(limits,[-2'f32,0],b,open,1)
    expect ValueError:discard jointRoute(limits,a,b,open,0)
    expect ValueError:discard jointLimit(0,1,0,1)
    expect ValueError:discard jointLimit(0,1,1,-1)
    expect ValueError:discard between(a,b,NaN)

suite "Hierarchy":
  test "a blocked child corner cannot hide inside a clear parent stroke":
    let child=jointRoute(limits,a,b,gate,200)
    type AxisGroup=enum tool, chassis
    type Parent=array[AxisGroup,float32]
    let axes:array[AxisGroup,JointLimit]=[child.childLimit(4),jointLimit(0,1,0.5,4)]
    let start:Parent=[0'f32,0]
    let goal:Parent=[1'f32,1]
    let turn=(child.seconds[1]/child.seconds[^1]).float32
    var visited=0
    proc safe(x,y:Parent):bool =
      if y[tool]==turn:
        inc visited
        check child.atPhase(y[tool])==child.stops[1]
        return y[chassis]>=0.5
      true
    let route=jointRoute(axes,start,goal,safe,300)
    check route.status==routed and route.rejected>0 and visited>1
    for i in 1..<route.stops.len:
      check safe(route.stops[i-1],route.stops[i])
    proc yes(x,y:Parent):bool=true
    let reverse=jointRoute(axes,goal,start,yes,100)
    check reverse.status==routed and reverse.stops.len==child.stops.len
    for i,q in reverse.stops:check child.atPhase(q[tool])==child.stops[child.stops.high-i]
    check jointRoute(axes,start,goal,yes,3).status==searchLimit
    expect ValueError:discard jointRoute(limits,a,a,open,1).childLimit(2)
  test "refinement turns a rejected shortcut into a detour":
    proc confirm(x,y:State,seconds:float64):bool =
      doAssert seconds>0
      gate(x,y)
    let p=refinedRoute(limits,a,b,open,confirm,300)
    check p.status==routed and p.rejected>0
    for i in 1..<p.stops.len:check gate(p.stops[i-1],p.stops[i])
    let spent=refinedRoute(limits,a,b,open,confirm,3)
    check spent.status==searchLimit and spent.stops.len==0
    let still=refinedRoute(limits,a,a,open,confirm,1)
    check still.status==routed and still.stops== @[a]

suite "Interruption at speed":
  const entry:array[Axis,AxisMotion]=[AxisMotion(position:0.2,velocity:1.5),
                                      AxisMotion(position:0.7,velocity: -0.6)]
  const rates:array[Axis,float64]=[3.0,2.0]
  test "preserve incoming motion and meet different targets at rest":
    for goal in [a,b,State([0.3'f32,0.68]),State([0.575'f32,0.61])]:
      let plan=limits.retarget(entry,goal,rates)
      check plan.motionAt(0)==entry
      let dt=plan.duration/1000
      var prev=entry
      for i in 1..1000:
        let q=plan.motionAt(i.float64*dt)
        for k in Axis:
          let delta=q[k].position-prev[k].position
          check abs(delta-prev[k].velocity*dt)<=0.50001*rates[k]*dt*dt
          check abs(q[k].velocity-prev[k].velocity)<=rates[k]*dt+1e-9
          check abs(q[k].velocity)<=(if k==slide:2.0 else:1.0)
        prev=q
      for k in Axis:
        check plan.motionAt(plan.duration)[k]==AxisMotion(position:goal[k])
  test "cannot erase speed to avoid a hard stop":
    expect ValueError:discard limits.retarget(entry,b,[0.1,2.0])
    expect ValueError:discard limits.retarget(entry,b,[NaN,2.0])
    var fast=entry
    fast[lift].velocity=1.01
    expect ValueError:discard limits.retarget(fast,a,rates)
  test "the same child corner before and after reversal":
    let plan=limits.retarget(entry,a,rates)
    var visits=0
    for t in plan.eventTimes(slide,[0.4]):
      if abs(plan.motionAt(t)[slide].position-0.4)<1e-8:inc visits
    check visits==2

suite "Repeated commands":
  const
    q:array[Axis,AxisMotion]=[AxisMotion(position:0,velocity:1),
                             AxisMotion(position:0.4,velocity:0.8)]
    decel:array[Axis,float64]=[5.0,2.0]
    first=limits.retarget(q,a,decel).trackFrom(2.0)
    raised:State=[0.9'f32,1]
    second=first.retargetAt(2.3,limits,raised,decel)
  test "opposite velocities survive the decision and old events are removed":
    let entry=first.motionAt(2.3)
    check entry[slide].velocity<0 and entry[lift].velocity>0
    check second.motionAt(2.3)==entry
    check first.decisions== @[2.0]
    check second.decisions== @[2.0,2.3]
    for i in 0..30:
      let t=2.0+0.01*i.float64
      check second.motionAt(t)==first.motionAt(t)
    check 2.4 in first.eventTimes(lift,[])
    check 2.4 notin second.eventTimes(lift,[])
    for k in Axis:
      check abs(second.motionAt(second.finishAt)[k].position-raised[k])<1e-7
      check second.motionAt(second.finishAt)[k].velocity==0
    check abs(first.motionAt(first.finishAt)[slide].position-a[slide])<1e-7
  test "rebranch earlier, at the same instant and during the final hold":
    let replay=second.retargetAt(2.2,limits,a,decel)
    check replay.decisions== @[2.0,2.2]
    let replaced=replay.retargetAt(2.2,limits,b,decel)
    check replaced.decisions==replay.decisions
    check replaced.motionAt(2.2)==replay.motionAt(2.2)
    let wait=second.finishAt+1
    let held=second.retargetAt(wait,limits,a,decel)
    check held.motionAt(wait)==second.motionAt(second.finishAt)
    expect ValueError:discard second.retargetAt(1.9,limits,a,decel)
    expect ValueError:discard second.motionAt(NaN)
    expect ValueError:discard BankTransfer[Axis]().trackFrom()
  test "multiple commands at arbitrary phases preserve derivatives":
    var path=first
    for i in 1..40:
      let t=2.0+0.0713*i.float64
      let prev=path.motionAt(t)
      path=path.retargetAt(t,limits,(if i mod 3==0:a else:b),decel)
      check path.motionAt(t)==prev
      for h in [-1e-6,1e-6]:
        for k in Axis:
          check abs((path.motionAt(t+h)[k].position-prev[k].position)/h-prev[k].velocity)<3e-6
