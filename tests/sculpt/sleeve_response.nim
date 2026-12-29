## Check the reciprocal constraint independently of the actor and lighting.
import sculpt/[dynamics,tailoring,handrig,contacts]
import ../../examples/outskirts/[reach,ensemble,principals]

func flat(u,v:float32):Point[Local]=localPoint(u,v,0)
func pad(t:Tick):Point[Local]=localPoint(0.72,0.27,-0.04)
let quiet=settings(stepTicks=100,iterations=1,gravity=localOffset(0,0,0),airDensity=0)

block:
  var model:System
  let spring=model.responseNode(0.25,100,5)
  model.ground(localPoint(0,1,0))
  let sim=model.simulate()
  for t in [Tick(200),Tick(375)]:
    let frame=sim.sample(t)
    doAssert length(frame.position(spring).rawVec3)==0
    doAssert sim.diagnose(frame).maxPenetration==0

block:
  var world:System
  let mesh=patch(1,1,flat)
  let cloth=world.fabric(mesh,mass=1)
  let other=world.fabric(mesh,mass=1)
  let motor=world.responseNode(0.25,100,5)
  world.reactiveSphere(cloth,pad,metres(0.05),motor)
  let sim=world.simulate(quiet)
  let frame=sim.sample(Tick(100))
  doAssert frame.position(motor).z < -0.001
  var momentum=frame.position(motor).z*0.25
  # Each of the two equal-area triangles contributes a sixth of the mass
  # to each incident vertex. The coincident second panel is out of scope.
  for f in mesh.triangles:
    for i in f:
      momentum+=frame.position(cloth.node(i)).z/6
      doAssert frame.position(other.node(i)).z==0
  doAssert abs(momentum)<1e-7
  doAssert sim.diagnose(frame).maxPenetration<1e-6

block:
  func rising(t:Tick):seq[Point[Local]] =
    for p in [flat(0,0),flat(1,0),flat(0,1),flat(1,1)]:
      result.add p+localOffset(0,0,int64(t).float32*0.0001)
  var world:System
  let mesh=patch(1,1,flat)
  let cloth=world.fabric(mesh,mass=1)
  let motor=world.responseNode(0.25,100,5)
  world.drapeOver(cloth,rising,mesh.vertices,clearance=metres(0))
  world.followPanel(cloth,motor,[1'f32,1,1,1],[0.02'f32,0.02,0.02,0.02])
  let frame=world.simulate(quiet).sample(Tick(100))
  doAssert frame.position(motor).z < -0.001
  doAssert frame.position(cloth.node(0)).z>0

let live=wardrobeRig(avenSolt,responsiveReach())
let free=wardrobeRig(avenSolt,responsiveReach(false))
let start=live.sampleDrape(Tick(0))
let initial=free.sampleDrape(Tick(0))
doAssert start.sleevePoints==initial.sleevePoints and start.garment==initial.garment
for side in 0..1:
  doAssert start.sleevePoints[side].len==16*23
  doAssert length(start.wristYield[side])>0.0001
var peaks:array[5,float32]
var wrist,sleeve:float32
var brushes=0
for n in 19..35:
  let t=Tick(n*2000)
  let a=live.sampleDrape(t)
  let b=free.sampleDrape(t)
  doAssert a.body==b.body and a.curls==b.curls
  doAssert a.sleevePoints[1]==b.sleevePoints[1]
  if n in 21..33:doAssert a.handContacts>0
  brushes+=a.sleeveContacts
  wrist=max(wrist,length(a.wristYield[0]-b.wristYield[0]))
  for i,p in a.sleevePoints[0]:sleeve=max(sleeve,length(p-b.sleevePoints[0][i]))
  for j,d in a.fingerYield:
    doAssert length(b.fingerYield[j])==0
    peaks[j]=max(peaks[j],length(d))
doAssert brushes>0 and wrist>0.0005 and sleeve>0.001
for peak in peaks:doAssert peak>0.0001 and peak<0.01
let late=live.sampleDrape(Tick(106000))
doAssert late.handContacts+late.sleeveContacts==0
for d in late.fingerYield:doAssert length(d)<1e-6
doAssert length(late.wristYield[0]-free.sampleDrape(Tick(106000)).wristYield[0])<1e-5
let press=Tick(44719)
let a=live.sampleDrape(press)
discard live.sampleDrape(Tick(0))
let b=live.sampleDrape(press)
doAssert a.sleevePoints==b.sleevePoints and a.fingerYield==b.fingerYield
doAssert a.wristYield==b.wristYield
let hand=palm().flesh
let skin=a.tuckWrist(hand)
doAssert skin.vertices==b.tuckWrist(hand).vertices and skin.varying==hand.varying
let t=Tick(50000)
let loaded=live.sampleDrape(t)
let pose=direction(avenSolt,castList[avenSolt].role,t).body
var art:Sculpture
art.dressPlayer(avenSolt,t,pose,loaded)
art.put(root(),"palm",loaded.tuckWrist(hand),castSkin(),pose.collar*loaded.reachedHand)
let gap=art.surfaceGap("/coat","/palm").toFloat32
doAssert gap>0 and gap<0.002
echo "PASS panel reaction, five digits, coupled sleeve, release and replay. Wrist ",wrist*1000," mm"
