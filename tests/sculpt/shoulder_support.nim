## Independent checks of base inertia, load transfer and a moving coat.
import sculpt/[dynamics,tailoring]
import ../../examples/outskirts/[gestures,principals,ensemble]

template rejects(code:untyped) =
  block:
    var caught=false
    try:code
    except ValueError:caught=true
    doAssert caught

static:
  doAssert not compiles(canvassed(patterns[tweed],0,2,8))
  doAssert not compiles(canvassed(patterns[tweed],10,13,8))
  doAssert not compiles(canvassed(patterns[tweed],10,4,35))
  doAssert canvassed(patterns[tweed],14,3,24)==withCanvas(patterns[tweed],14,3,24)
rejects:discard withCanvas(patterns[tweed],14,NaN,24)

const dt=100'f32/48000
let quiet=settings(stepTicks=100,iterations=1,gravity=localOffset(0,0,0),airDensity=0)
block:
  # The base has acceleration +2 m/s², so the unforced mass lags it.
  func drive(t:Tick):Point[Local] =
    let x=int64(t).float32/48000
    localPoint(x*x,0,0)
  var world:System
  rejects:discard world.inertialNode(drive,1,100,10,0)
  let node=world.inertialNode(drive,1,100,10,100)
  let d=world.simulate(quiet).sample(Tick(100)).position(node)
  doAssert abs(d.x+2*dt*dt/(1+dt*(10+100*dt)))<1e-9
  doAssert d.y==0 and d.z==0

proc testImpulse() =
  # Press just the first corner of a swatch. Check the opposite impulse
  # from the mass of the incident triangles, before the next solver pass.
  let mesh=patch(1,1,func(u,v:float32):Point[Local]=localPoint(u,v,0))
  func lift(t:Tick):seq[Point[Local]] =
    for i,p in mesh.vertices:
      result.add (if i==0:p+localOffset(0,0,int64(t).float32*0.0001) else:p)
  var world:System
  let cloth=world.fabric(mesh,mass=1)
  let a=world.responseNode(0.25,100,5)
  let b=world.responseNode(0.25,100,5)
  world.drapeOver(cloth,lift,mesh.vertices,clearance=metres(0))
  func angle(t:Tick):float32=0
  let hinge=world.hingeNode(hingeDrive(0.1,5,0.5,-1,1),angle)
  rejects:world.yieldRegion(cloth,hinge,[1'f32,0,0,0])
  world.yieldRegion(cloth,a,[1'f32,0,0,0])
  rejects:world.yieldRegion(cloth,b,[1'f32,1,0,0])
  rejects:world.yieldRegion(cloth,b,[0'f32,NaN,0,0])
  world.yieldRegion(cloth,b,[0'f32,1,0,0])
  let sim=world.simulate(quiet)
  let q=sim.sample(Tick(100))
  doAssert q.position(a).z<0 and q.position(b).z==0
  var momentum=q.position(a).z*0.25
  for tri in mesh.triangles:
    for i in tri:momentum+=q.position(cloth.node(i)).z/6
  doAssert abs(momentum)<1e-7 and sim.diagnose(q).maxPenetration<1e-6
testImpulse()
echo "PASS canvas, accelerating mount, local reaction and impulse balance"

let live=rehearse(edrinVale)
let rigid=rehearse(edrinVale,valeCoat,ShoulderSupport.contoured)
var peak:array[2,float32]
var peakChange:float32
var hold:DrapeFrame
for n in 0..<gestureFrames:
  let t=Tick(n*2000)
  let d=live.sampleDrape(t)
  let control=rigid.sampleDrape(t)
  doAssert d.report.metrics.maxPenetration<0.00001
  doAssert d.body[0]==control.body[0] and d.body[^1]==control.body[^1]
  var moved:float32
  for i,v in d.shoulderYield:
    let j=6*drapeCols+(1+2*i)*(drapeCols div 4)
    doAssert length(control.shoulderYield[i])==0
    peak[i]=max(peak[i],length(v))
    let transfer=(d.body[j]-control.body[j]).rawVec3
    doAssert length(transfer-v)<0.0001
    if n in [0,gestureFrames-1]:doAssert length(v)<0.001
  for j in 2*drapeCols..<9*drapeCols:
    moved=max(moved,length(d.garment[j]-control.garment[j]))
  peakChange=max(peakChange,moved)
  if n==16:hold=d
  when defined(shoulderTrace):
    echo n,",",d.shoulderYield[0][2]*1000,",",d.shoulderYield[1][2]*1000,",",
      length(d.shoulderYield[0])*1000,",",length(d.shoulderYield[1])*1000,",",moved*1000,",",
      d.report.metrics.stretchByKind[structural]*100,",",d.report.metrics.maxPenetration*1000

let replay=live.sampleDrape(Tick(32000))
doAssert replay.shoulderYield==hold.shoulderYield and replay.body==hold.body
doAssert replay.garment==hold.garment and replay.shirtFront==hold.shirtFront
for p in peak:doAssert p in 0.001'f32..0.008'f32
doAssert peakChange>0.0005
echo "PASS live vs rigid, peak response in mm ",peak[0]*1000," ",peak[1]*1000,
     " coat difference ",peakChange*1000
