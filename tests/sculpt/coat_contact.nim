## Reach, brush, slide, release. Compare identical performances with the
## contact constraints disabled and enabled. Test the actual cast hand.
import sculpt/[tailoring,handrig,contacts]
import ../../examples/outskirts/[reach,ensemble,principals]

template rejects(code:untyped) =
  block:
    var rejected=false
    try:code
    except ValueError:rejected=true
    doAssert rejected

let model=palm()
let rig=wardrobeRig(avenSolt,prepareReach(model.flesh,smoothCoat))
let free=wardrobeRig(avenSolt,prepareReach(model.flesh,smoothCoat,contact=false))
func travel(a,b:DrapeFrame):float32 =
  doAssert a.body==b.body
  for i,q in a.garment:result=max(result,length(q-b.garment[i]))

let first=rig.sampleDrape(Tick(0))
doAssert first.handContacts==0 and first.sleeveContacts==0
doAssert first.travel(free.sampleDrape(Tick(0)))==0
let press=Tick(44000)
let touching=rig.sampleDrape(press)
let control=free.sampleDrape(press)
doAssert touching.handContacts>0 and touching.sleeveContacts>0
doAssert control.handContacts+control.sleeveContacts==0
doAssert touching.travel(control)>0.002
doAssert touching.report.metrics.maxPenetration<0.0001
doAssert touching.report.metrics.maxStretch<0.08

# The wrist correction leaves the contacting palm and nail mask intact.
let flesh=touching.tuckWrist(model.flesh)
doAssert flesh.triangles==model.flesh.triangles
doAssert flesh.varying==model.flesh.varying
var flexed=false
for i,p in model.flesh.vertices:
  if p.y>=0:doAssert length(flesh.vertices[i]-p)<1e-6
  if p.y < -0.04 and length(flesh.vertices[i]-p)>0.01:flexed=true
doAssert flexed
let pose=direction(avenSolt,castList[avenSolt].role,press).body
var art:Sculpture
art.dressPlayer(avenSolt,press,pose,touching)
art.put(root(),"palm",flesh,castSkin(),pose.collar*touching.reachedHand)
let gap=art.surfaceGap("/coat","/palm").toFloat32
doAssert gap>0 and gap<0.002
doAssert art.surfaceGap("/tailoring/placket","/palm").toFloat32>0
let shutter=rig.sampleDrape(Tick(44719))
let slide=rig.sampleDrape(Tick(62000))
doAssert slide.handContacts>0
let release=rig.sampleDrape(Tick(74000))
doAssert release.handContacts+release.sleeveContacts==0
doAssert release.travel(free.sampleDrape(Tick(74000)))>0.001
doAssert rig.sampleDrape(Tick(44719)).garment==shutter.garment
doAssert rig.sampleDrape(press).garment==touching.garment

func still(t:Tick):TorsoPose=TorsoPose(collar:identity[Local,Local]())
func far(t:Tick):tuple[hand:Pose,pole:Point[Local]] =
  (moveBy(2,0,0),localPoint(0,-0.3,0))
rejects:discard prepareReach(nil,smoothCoat)
rejects:discard prepareDrape(uniform,TorsoBuild.regular,still,prepareReach(model.flesh,far))
rejects:discard drapeAt(avenSolt,Tick(0)).reachedHand
echo "PASS hand and forearm contact, independent control, cuff, release and rewind. Palm gap ",gap*1000," mm"
