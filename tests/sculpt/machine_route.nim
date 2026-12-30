## An interrupted two-axis carriage must lift clear, cross, then return
## to the original lift setting. No authored release order or timeline.
import std/strutils
import sculpt/[api,machine_check,machine_route,sleeve_bank]
type
  Drive = enum slide,lift
  Setting = array[Drive,float32]
const
  controls:array[Drive,JointLimit]=[jointLimit(-2,2,2,4),jointLimit(0,2,1,4)]
  home:Setting=[-2'f32,0]
  away:Setting=[2'f32,0]
  stop:Setting=[0'f32,0]
  guard=machineInspection:
    rules [guardPairs(["carriage"],["stop"])]
  timed=machineInspection:
    rules [guardPairs(["carriage"],["stop"],fromSec=1)]
let stock=blockMesh()
let mat=enamel(vec3(1,0,0))
proc model(q:Setting,base:Mount):Sculpture =
  result.put(base.child("carriage",moveBy(q[slide],q[lift],0)),"plate",stock,mat)
  result.put(base.child("stop",moveBy(0,0,0)),"pin",stock,mat)
proc prove(frame:Pose):seq[Setting] =
  proc build(q:Setting):Sculpture=model(q,root().child("datum",frame))
  func component(id:string):string=id.split('/')[2]
  let parked=build(home)
  let machine=guard.bindMachine(parked,component)
  for (a,b) in [(home,away),(away,home),([1.18'f32,0.39],home)]:
    let path=machine.planChange(controls,a,b,build,1,200)
    doAssert path.status==routed and path.rejected>0
    doAssert path.stops[0]==a and path.stops[^1]==b
    doAssert path.atSeconds(path.seconds[^1])==b
    for i in 1..<path.stops.len:
      doAssert machine.inspectInterval(build(path.stops[i-1]),build(path.stops[i]),0,1).len==0
    if a==home:result=path.stops
  doAssert machine.planChange(controls,stop,home,build,2,200).status==startBlocked
  doAssert machine.planChange(controls,home,stop,build,2,200).status==goalBlocked
  doAssert machine.planChange(controls,home,away,build,2,3).status==searchLimit
  proc locked(q:Setting,pose:PoseInspection):bool=q[lift]==0
  doAssert machine.planChange(controls,home,away,build,2,200,allowed=locked).status==noGridRoute
  proc shortRam(q:Setting):Sculpture =
    discard sleeveBank(2,0.05,0.2).sleeveFeed(0.25+q[lift])
    build(q)
  doAssert machine.planChange(controls,home,away,shortRam,2,200).status==noGridRoute
  proc tooFar(q:Setting):Sculpture =
    if q[lift]>0:raise newException(PoseObstruction,"Unreachable pin")
    build(q)
  doAssert machine.planChange(controls,home,away,tooFar,2,200).status==noGridRoute
  proc invented(q:Setting):Sculpture =
    result=build(q)
    if q!=home and q!=away:result.pieces.setLen(1)
  var failed=false
  try:discard machine.planChange(controls,home,away,invented,2,200)
  except ValueError as e:failed="count" in e.msg
  doAssert failed
  failed=false
  try:discard timed.bindMachine(parked,component).planChange(controls,home,away,build,2,200)
  except ValueError as e:failed="permanent" in e.msg
  doAssert failed

let level=moveBy(0,6,0)
let path=prove(level)
doAssert path.len>2
doAssert prove(level*pitch(degrees(137).toRadians)*yaw(degrees(-61).toRadians)*roll(degrees(42).toRadians))==path
doAssert prove(level*roll(degrees(180).toRadians))==path
echo "PASS home, deploy, mid-stroke, rotated and inverted mounts, locked travel, stock and clock guards"

block:
  # A child sliding through a narrow gap requires the other bank to move
  # first. A simultaneous parent stroke is blocked in both directions.
  type Bank=enum shuttle,gate
  type Phase=array[Bank,float32]
  let child=jointRoute(controls,home,away,proc(x,y:Setting):bool=true,10)
  let limits:array[Bank,JointLimit]=[child.childLimit(4),jointLimit(0,1,1,4)]
  proc rig(p:Phase):Sculpture =
    let x=child.atPhase(p[shuttle])[slide]
    model([x,p[gate]*2],root().child("datum",level))
  func component(id:string):string=id.split('/')[2]
  let a:Phase=[0'f32,0]
  let b:Phase=[1'f32,0]
  let m=guard.bindMachine(rig(a),component)
  let outwards=m.planChange(limits,a,b,rig,1,300,confirmHz=12)
  doAssert outwards.status==routed and outwards.rejected>0
  let mid=outwards.atSeconds(0.813)
  for goal in [a,b]:
    let r=m.planChange(limits,mid,goal,rig,1,300,confirmHz=12)
    doAssert r.status==routed and r.stops[0]==mid and r.stops[^1]==goal
  echo "PASS hierarchical recovery from exact live settings"

block:
  let m=guard.bindMachine(model(home,root().child("datum",level)),
    proc(id:string):string=id.split('/')[2])
  proc rig(t:float64):Sculpture =
    let q:Setting=[(t*4-2).float32,1.6]
    model(q,root().child("datum",level))
  let cuts=[0.0,0.2,0.2,1.0]
  doAssert m.sweepTimed(cuts,rig,hz=4)==5
  doAssert m.sweepTimed(cuts,rig,4,2,0)==3
  doAssert m.sweepTimed(cuts,rig,4,2,1)==2
  proc low(t:float64):Sculpture =
    model([(t*4-2).float32,0],root().child("datum",level))
  var blocked=false
  try:discard m.sweepTimed([0.0,1.0],low,hz=1)
  except PoseObstruction:blocked=true
  doAssert blocked
  echo "PASS timed sweeps, shared boundaries and mid-interval collision"
