## Signed moment arms, end stops, replay, contact and a matched sleeve cut.
import std/[math,os,tempfiles]
import sculpt/[dynamics,tailoring,fingerdrive]
import ../../examples/outskirts/[reach,ensemble,principals]

static:
  doAssert smoothing[little]==bendFinger(28,36,18,11)
  doAssert not compiles(block:
    const incomplete=fingerPlan:
      thumb 1,2,3
    discard incomplete)
  doAssert not compiles(block:
    const repeated=fingerPlan:
      thumb 1,2,3
      index 1,2,3
      middle 1,2,3
      ring 1,2,3
      little 1,2,3
      ring 1,2,3
    discard repeated)

  let palm=defaultHumanHandPose()
  let moved=palm.followDigits(smoothing,[0'f32,0,0,0,1])
  doAssert moved.pinkyProx==smoothing[little].root and moved.indexProx==palm.indexProx
  doAssert not compiles(block:
    const invalid=defaultHumanHandPose().followDigits(smoothing,[0'f32,0,0,0,1.1]))

func flat(u,v:float32):Point[Local]=localPoint(u,v,0)
func fixed(t:Tick):Pose=identity[Local,Local]()
func zero(t:Tick):float32=0
proc bench(lever:float32,stop=0.4'f32):tuple[sim:Simulation,node:Particle] =
  var system:System
  let cloth=system.fabric(patch(1,1,flat))
  for i in 0..3:system.pin(cloth.node(i))
  let driver=system.responseNode(0.5,100,10)
  system.pin(driver)
  let motor=system.hingeNode(hingeDrive(0.001,1,0.02,-stop,stop),zero)
  let axis=HingeAxis(id:motor,pivot:vec3(0.70,0.26-lever,-0.049),axis:vec3(1,0,0))
  system.hingedSphere(cloth,fixed,localPoint(0.70,0.26,-0.049),metres(0.05),driver,[axis],0)
  (system.simulate(settings(100,4,localOffset(0,0,0),0,0,1,3)),motor)

let cache=createTempDir("hinges-","-test")
try:
  let (sim,node)=bench(0.1)
  sim.enableCache(cache,"fixed")
  let q=sim.hingeSample(sim.sample(Tick(100)),node)
  doAssert abs(q.angle+arcsin(0.01'f32))<1e-5 and q.contact<0 and q.motor>0
  let (again,same)=bench(0.1)
  again.enableCache(cache,"fixed")
  doAssert again.hingeSample(again.sample(Tick(100)),same)==q
  doAssert again.stats.diskHits==1
  let (reversed,other)=bench(-0.1)
  reversed.enableCache(cache,"fixed")
  let b=reversed.hingeSample(reversed.sample(Tick(100)),other)
  doAssert abs(q.angle+b.angle)<1e-5 and b.contact>0 and reversed.stats.diskHits==0
  let (locked,pin)=bench(0.1,0.003)
  let limited=locked.hingeSample(locked.sample(Tick(100)),pin)
  doAssert limited.angle == -0.003'f32 and limited.speed==0
finally:
  removeDir(cache)

let live=wardrobeRig(avenSolt,torqueReach(),cloth=tailoredSleeves)
let free=wardrobeRig(avenSolt,torqueReach(false),cloth=tailoredSleeves)
let start=live.sampleDrape(Tick(0))
doAssert start.sleevePoints==free.sampleDrape(Tick(0)).sleevePoints
doAssert start.sleevePoints[0].len==1080 and start.sleevePoints[1].len==1080
var peak:array[5,float32]
var loads:array[21,float32]
for n in [13,20,21,24,28,29,30,31,33,37,53]:
  let t=Tick(n*2000)
  let a=live.sampleDrape(t)
  let b=free.sampleDrape(t)
  doAssert a.joints==live.jointTrace(t)
  doAssert a.body==b.body and a.sleevePoints[1]==b.sleevePoints[1]
  doAssert a.report.metrics.stretchByKind[structural]<0.18
  for i,j in a.joints:
    doAssert b.joints[i].contact==0 and isFinite(j.angle)
    loads[i]=max(loads[i],abs(j.contact))
  for i,q in a.tips:
    let d=length(q-b.tips[i])
    peak[i]=max(peak[i],d)
    if n==53:doAssert d<0.00001
  if n in 20..33:doAssert a.handContacts>0
  if n==21:doAssert a.sleeveContacts>0
for d in peak:doAssert d>0.0001 and d<0.012
for i in 0..4:doAssert loads[3*i]>0
let shutter=Tick(58119)
let pose=live.sampleDrape(shutter)
discard live.sampleDrape(Tick(0))
let replay=live.sampleDrape(shutter)
doAssert replay.joints==pose.joints and replay.sleevePoints==pose.sleevePoints
doAssert replay.tuckWrist(palm().flesh).vertices==pose.tuckWrist(palm().flesh).vertices

var plain=tailoredSleeves
plain.reserve=0
let flatCut=wardrobeRig(avenSolt,torqueReach(),cloth=plain)
let control=flatCut.sampleDrape(shutter)
doAssert control.body==pose.body
var change=0'f32
let base=control.sleeveProfile(false)
for i,x in pose.sleeveProfile(false):change=max(change,abs(x-base[i]))
doAssert change>0.0005
echo "PASS signed torque, stop, cache, five digits, sleeve compression and rewind"
