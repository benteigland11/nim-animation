## The body slows at a load transfer. Test the actual smaller drives in
## their parent frames, independent of the chassis and camera movement.
import std/[os,strutils,tables,sets]
import sculpt/socketrail
import ../../examples/breakwater/[fascia,powerclock,armor,machine]

const
  h=vec3(1,0,0)
  pull=vec3(0,0,0.2)
  dock=vec3(0,0,0.1)
  turn=vec3(0,0,90)
  leaf=panelPeel(seconds(1),seconds(2),seconds(3),h,pull,dock,turn)
static:
  doAssert not compiles(block:
    const jam=panelPeel(seconds(1),seconds(3),seconds(2),h,pull,dock,turn)
    discard jam)

let tip=localPoint(2,0,0)
let pin=localPoint(1,0,0)
for i in 0..40:
  let t=seconds(i/10)
  let pose=leaf.peelAt(t)
  let pivot=leaf.pivotAt(t)
  doAssert length(pose.apply(pin).rawVec3-pivot)<0.00001
  if i<=20:doAssert length(pose.apply(tip).rawVec3-pivot-h)<0.00001
  if i==20:doAssert length(pivot-h-pull)<0.00001
  if i>=30:doAssert length(pose.apply(tip).rawVec3-h-dock-vec3(0,1,0))<0.00001
  doAssert leaf.seatedBetween(seconds((i-1)/10),t)==(i==30)

for side in RigSide:
  template checkStop(plan:PanelPeel) =
    block:
      var count=0
      for i in 1..<story.upright.aux:
        if plan.stops(float32(i-1),float32(i)):inc count
      doAssert count==1
  for j in 0..7:checkStop(side.grilleFin(j))
  for j in 0..1:checkStop(side.grilleLock(j))
  for k in NosePart:checkStop(side.piece(k))
echo "PASS slide, moving hinge, dock and 36 independent seat cues"

type Basis = object
  origin,x,y,z:Vec3

proc landmarks(art:Sculpture,booms:bool):Table[string,Vec3] =
  var mounts=initTable[string,Basis]()
  for item in art.pieces:
    let id=string(item.id)
    if "/cab/" notin id:continue
    let name=id[0..<id.rfind('/')]
    if name in mounts:continue
    let xf=item.toWorld
    let origin=xf.apply(localPoint(0,0,0)).rawVec3
    template axis(x,y,z:float32):Vec3=unit(xf.apply(localPoint(x,y,z)).rawVec3-origin)
    mounts[name]=Basis(origin:origin,x:axis(1,0,0),y:axis(0,1,0),z:axis(0,0,1))
    let key=name[name.rfind('/')+1..^1]
    var parent=name[0..<name.rfind('/')]
    if booms:
      if not (parent.endsWith("/cab") and key.startsWith("nozzle")):continue
    elif "/windscreen" in name and parent.endsWith("/screen") and key.startsWith("leaf"):
      parent=parent[0..<parent.rfind('/')]
    elif not ((parent.endsWith("/hatch") and (key.startsWith("fin") or key.startsWith("latchShoe"))) or
              ("/fender" in parent and key in ["brow","cheek","inboard","outboard","apron"]) or
              ("/windscreen" in parent and key in ["innerPane","outerPane"]) or
              (parent.endsWith("/cab") and key.startsWith("bumper"))):
      continue
    let base=mounts[parent]
    let offset=xf.apply(localPoint(0,0.45,0.35)).rawVec3-base.origin
    result[name]=vec3(dot(offset,base.x),dot(offset,base.y),dot(offset,base.z))

proc sampleAt(take:RigidTake,frame:int,booms=false):Table[string,Vec3] =
  let stamp=mechanismTick(Tick(frame*2000))
  var art:Sculpture
  art.dress(take.deploy(stamp),int64(stamp).float32/2000,rigFrame(Tick(frame*2000)))
  landmarks(art,booms)

proc audit(take:RigidTake) =
  const holds=[(story.palm.frame,story.press.frame),(story.rise.frame,story.transfer.frame),
               (story.load.frame,story.settle.frame)]
  var slowest=[high(float32),high(float32),high(float32)]
  var prev=initTable[string,Vec3]()
  var moved=initHashSet[string]()
  for frame in story.brake.frame-1..<story.upright.frame:
    let sample=take.sampleAt(frame)
    doAssert sample.len==50, $sample.len
    var travel=0'f32
    for name,point in sample:
      if name notin prev:continue
      let distance=length(point-prev[name])
      if distance>0.0005:moved.incl name
      travel=max(travel,distance)
    for i,span in holds:
      if frame>span[0] and frame<=span[1]:
        slowest[i]=min(slowest[i],travel)
        doAssert travel>0.0005, "No independent motion at frame " & $frame
    prev=sample
  doAssert moved.len==50, $moved.len
  echo "PASS 36 fascia drives and 14 shutters moved relative to their mounts"
  echo "Minimum travel of most active landmark per frame during holds (m) ",slowest

  # Track the last search sweep separately. Both tips must travel
  # relative to the cab, reach their extremes in turn and come home.
  let closed=take.sampleAt(filmFrames-1,true)
  doAssert closed.len==2
  var peak=initTable[string,float32]()
  var apex=initTable[string,int]()
  prev=take.sampleAt(filmFrames-39,true)
  for frame in filmFrames-38..filmFrames-4:
    let sample=take.sampleAt(frame,true)
    var travel=0'f32
    for name,point in sample:
      travel=max(travel,length(point-prev[name]))
      let distance=length(point-closed[name])
      if distance>peak.getOrDefault(name):
        peak[name]=distance
        apex[name]=frame
    doAssert travel>0.0005, "Both nozzles stopped at frame " & $frame
    prev=sample
  for name,distance in peak:
    doAssert distance>0.3
    echo name," sweep ",distance," m at ",apex[name]
  doAssert apex["/rescue/cab/nozzleport"]-apex["/rescue/cab/nozzlestarboard"]>=8

let path=getEnv("BREAKWATER_TAKE")
if path.len>0:audit(machine.machine.readRigid(path))
