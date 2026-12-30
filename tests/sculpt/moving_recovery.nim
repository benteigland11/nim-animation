## Clear endpoints do not make a moving reversal safe. Braking slowly hits
## the pin before coming back. Both branches inherit the same live state.
import std/[strutils,algorithm]
import sculpt/[api,machine_check,machine_route]

type Axis=enum slide,hoist
const
  bounds:array[Axis,JointLimit]=[jointLimit(-3,3,2,8),jointLimit(0,1,1,4)]
  entry:array[Axis,AxisMotion]=[AxisMotion(position: -1.55,velocity:1.5),
                               AxisMotion(position:0.2,velocity: -0.1)]
  home:array[Axis,float32]=[-2'f32,0]
  guard=machineInspection:
    rules [guardPairs(["carriage"],["pin"])]
  hard=bounds.retarget(entry,home,[3.0,1.0])
static:
  doAssert not compiles(block:
    const impossible=bounds.retarget(entry,home,[0.1,1.0])
    discard impossible)
let mesh=blockMesh()
let finish=enamel(vec3(1,0,0))
proc rig(m:array[Axis,AxisMotion]):Sculpture =
  let base=root().child("machine",moveBy(0,3,0))
  result.put(base.child("carriage",moveBy(m[slide].position.float32,m[hoist].position.float32,0)),"load",mesh,finish)
  result.put(base.child("pin",moveBy(0,0,0)),"stop",mesh,finish)
let machine=guard.bindMachine(rig(entry),proc(id:string):string=id.split('/')[2])
proc safe(path:BankTransfer[Axis]):bool =
  doAssert path.motionAt(0)==entry
  for k in Axis:doAssert path.motionAt(path.duration)[k]==AxisMotion(position:home[k])
  var cuts= @[0.0,path.duration]
  for k in Axis:cuts.add path.eventTimes(k,[])
  cuts.sort()
  proc at(t:float64):Sculpture=rig(path.motionAt(t))
  try:result=machine.sweepTimed(cuts,at,hz=1)>0
  except PoseObstruction:result=false
doAssert not safe(bounds.retarget(entry,home,[1.0,1.0]))
doAssert safe(hard)
echo "PASS brake through zero, reject blocked overshoot, preserve incoming velocity"

# The pin blocks an attempted return if there is too little braking left.
# The decision occurs after the hoist has reversed but before the slide does.
block:
  const
    start:array[Axis,AxisMotion]=[AxisMotion(position: -1.55,velocity:1.5),
                                 AxisMotion(position:0.2,velocity: -0.1)]
    highSeat:array[Axis,float32]=[-2.0'f32,0.75]
    base=bounds.retarget(start,highSeat,[3.0,1.0]).trackFrom()
    fork=0.2
    clear=base.retargetAt(fork,bounds,home,[3.0,1.0])
    blocked=base.retargetAt(fork,bounds,home,[1.0,1.0])
  static:
    doAssert clear.motionAt(fork)==base.motionAt(fork)
    doAssert clear.motionAt(fork)[slide].velocity>0
    doAssert clear.motionAt(fork)[hoist].velocity>0
    doAssert not compiles(block:
      const illegal=base.retargetAt(-0.1,bounds,home,[3.0,1.0])
      discard illegal)
  proc checked(track:TransferTrack[Axis],frame:Pose):bool =
    proc at(t:float64):Sculpture =
      let q=track.motionAt(t)
      let base=root().child("machine",frame)
      result.put(base.child("carriage",moveBy(q[slide].position.float32,q[hoist].position.float32,0)),"load",mesh,finish)
      result.put(base.child("pin",moveBy(0,0,0)),"stop",mesh,finish)
    let m=guard.bindMachine(at(0),proc(id:string):string=id.split('/')[2])
    var cuts=track.decisions
    for k in Axis:cuts.add track.eventTimes(k,[])
    cuts.sort()
    try:result=m.sweepTimed(cuts,at,hz=16)>0
    except PoseObstruction:result=false
  let level=moveBy(0,6,0)
  for frame in [level,level*roll(degrees(180).toRadians),
      level*yaw(degrees(72).toRadians)*pitch(degrees(137).toRadians)*roll(degrees(12).toRadians)]:
    doAssert checked(clear,frame)
    doAssert not checked(blocked,frame)
  echo "PASS re-interrupt on level, inverted and tilted mounts, including blocked braking"
