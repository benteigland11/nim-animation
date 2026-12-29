import sculpt/[tailoring,dynamics]
from ../../examples/outskirts/drape import turnTest

template rejects(code:untyped) =
  block:
    var rejected=false
    try:code
    except ValueError:rejected=true
    doAssert rejected

proc movingFloor() =
  # Isolate support from the costume. The floor accelerates right under
  # a loose swatch. Friction should carry it without pinning any vertex.
  let sheet=patch(4,4,proc(u,v:float32):Point[Local]=localPoint(u*0.12,0.012,-v*0.12))
  func floorAt(t:Tick):seq[Point[Local]] =
    for q in sheet.vertices:
      result.add localPoint(q.x+0.019*ease(0,9600,int64(t).float32),0,q.z)
  proc run(mu:float32):ParticleFrame =
    var sys:System
    let cloth=sys.fabric(sheet)
    rejects:sys.drapeOver(cloth,floorAt,sheet.vertices,travel=metres(0.001))
    sys.drapeOver(cloth,floorAt,sheet.vertices,friction=mu)
    rejects:sys.drapeOver(cloth,floorAt,sheet.vertices)
    let sim=sys.simulate(settings(airDensity=0))
    result=sim.sample(Tick(9559))
    for p in result.positions:doAssert abs(p.y-0.004)<0.00001
    doAssert sim.diagnose(result).maxPenetration<0.000001
  let dry=run(0.7)
  let slick=run(0)
  doAssert dry.positions[0].x>0.01 and abs(slick.positions[0].x)<0.00001
  var sys:System
  let swatch=sys.fabric(sheet)
  rejects:sys.drapeOver(swatch,floorAt,sheet.vertices,travelMap=[metres(0.012)])
  var radius=newSeq[Metres](sheet.vertices.len)
  for r in radius.mitems:r=metres(0.030)
  radius[0]=metres(0.002)
  rejects:sys.drapeOver(swatch,floorAt,sheet.vertices,travelMap=radius)
  radius[0]=metres(0.006)
  var graded:System
  let fabric=graded.fabric(sheet)
  rejects:graded.drapeOver(fabric,floorAt,sheet.vertices,clearanceMap=[metres(0.008)])
  var thickness=newSeq[Metres](sheet.vertices.len)
  for t in thickness.mitems:t=metres(0.008)
  rejects:graded.drapeOver(fabric,floorAt,sheet.vertices,travelMap=radius,clearanceMap=thickness)
  thickness[0]=metres(0.003)
  var folded:System
  let fold=folded.fabric(sheet)
  folded.drapeOver(fold,floorAt,sheet.vertices,travelMap=radius,clearanceMap=thickness)
  let doubled=folded.simulate(settings(airDensity=0)).sample(Tick(9600))
  for i,v in doubled.positions:
    doAssert v.y>=thickness[i].toFloat32-0.00001
  graded.drapeOver(fabric,floorAt,sheet.vertices,friction=0,travelMap=radius)
  let time=Tick(9600)
  let f=graded.simulate(settings(airDensity=0)).sample(time)
  let floor=floorAt(time)
  for i,q in f.positions:
    doAssert length(q-floor[i])<=radius[i].toFloat32+0.00001
  doAssert length(f.positions[^1]-floor[^1])>0.006
  echo "PASS independent garment travel limits"
  func bad(t:Tick):seq[Point[Local]]= @[]
  sys.drapeOver(swatch,bad,sheet.vertices)
  rejects:discard sys.simulate().sample(Tick(200))

movingFloor()

proc sleevePressure() =
  # Two parallel swatches start with 2 mm of compression in free space.
  # Equal masses share the separating impulse. A passive support stays put.
  let sheet=patch(3,3,proc(u,v:float32):Point[Local]=localPoint(0.1*u,0.010,-0.1*v))
  func floor(t:Tick):seq[Point[Local]] =
    for p in sheet.vertices:result.add localPoint(p.x,0,p.z)
  for coupled in [false,true]:
    var sys:System
    let inner=sys.fabric(sheet)
    sys.drapeOver(inner,floor,sheet.vertices)
    let coat=sys.fabric(sheet)
    var lining:seq[Particle]
    var start:seq[Point[Local]]
    for i,p in sheet.vertices:
      lining.add inner.node(i)
      start.add p+localOffset(0,0.002,0)
    rejects:sys.drapeOver(coat,floor,start,exchange=true)
    sys.drapeOver(coat,floor,start,lining=lining,exchange=coupled)
    let sim=sys.simulate(settings(gravity=localOffset(0,0,0),airDensity=0))
    let frame=sim.sample(Tick(200))
    let contact=sim.layerContact(frame,coat)
    doAssert contact.touching==16 and abs(contact.minGap)<0.000001
    for i in 0..<16:
      let y=frame.position(inner.node(i)).y
      doAssert abs(y-(if coupled:0.009 else:0.010))<0.000001
      doAssert abs(frame.position(coat.node(i)).y-y-0.004)<0.000001
    doAssert sim.diagnose(frame).maxPenetration<0.000001
  echo "PASS paired sleeve pressure and passive control"

sleevePressure()

const build=TorsoBuild.regular
proc dressed(d:DrapeFrame,t:Tick):Sculpture =
  let p=turnTest(t)
  result.dressTorso(root(),uniform,p.breath,p.brace,p.collar,
    build=build,stance=p.stance,drape=d)
  doAssert result.dynamics.len==1
  let coat=result.pieces[0]
  doAssert coat.id.string=="/coat"
  # Every fifth solver column lies on a render column, including the seam.
  for j in 2..drapeRows:
    for col in countup(0,drapeCols-1,5):
      let point=coat.mesh.vertices[j*6*184+col*184 div drapeCols]
      doAssert length(apply(p.collar,point)-d.garment[j*drapeCols+col])<0.000002

let rig=prepareDrape(uniform,build,turnTest)
let opening=rig.sampleDrape(Tick(0))
# Same body, different cut. The shawl samples farther down the hips.
for cut in [tweed,shawl,flight]:
  let other=prepareDrape(cut,build,turnTest).sampleDrape(Tick(0))
  let count=if cut==shawl:18*drapeCols else:opening.body.len
  doAssert other.body[0..<count]==opening.body[0..<count]
  doAssert other.garment!=opening.garment
  doAssert other.report.metrics.maxPenetration<0.000001
let action=rig.sampleDrape(Tick(46023))
let stop=rig.sampleDrape(Tick(128000))
let after=rig.sampleDrape(Tick(130000))
let quiet=rig.sampleDrape(Tick(164000))
let last=rig.sampleDrape(Tick(166000))
for frame in [opening,action,stop,after,quiet,last]:
  let m=frame.report.metrics
  doAssert m.particles==drapeCols*(drapeRows+1)
  doAssert m.triangles==drapeCols*drapeRows*2
  doAssert m.contacts>0 and m.maxPenetration<0.000001 and m.maxPinError<0.000001
  doAssert m.maxStretch<0.08 and m.maxCompression<0.08
  for i,q in frame.garment:
    doAssert isFinite(q) and length(q-frame.body[i])<=0.04601
doAssert opening.body!=action.body and stop.body==after.body and stop.body==last.body
# A rigid deformation would stop on the same frame as the body. Measure
# front, back, waist and free hem separately through the final hold.
func travel(a,b:DrapeFrame):array[4,float32] =
  for i,q in a.garment:
    let row=i div drapeCols
    let zone=if row in 10..14:int(abs(i mod drapeCols-drapeCols div 2)<drapeCols div 4)
      elif row in 16..18:2 elif row==drapeRows:3 else: -1
    if zone>=0:result[zone]=max(result[zone],length(q-b.garment[i]))
let coast=travel(stop,after)
let settle=travel(quiet,last)
for i in 0..3:
  doAssert coast[i]>0.00025 and settle[i]<coast[i]*0.25
for i in 0..<drapeCols:doAssert stop.garment[i]==after.garment[i]
let replay=rig.sampleDrape(Tick(46023))
doAssert replay.garment==action.garment
doAssert rig.sampleDrape(Tick(166000)).garment==last.garment
let rest=dressed(opening,Tick(0))
let posed=dressed(action,Tick(46023))
for i,x in rest.pieces:
  doAssert x.id.string==posed.pieces[i].id.string
  doAssert x.mesh.varying==posed.pieces[i].mesh.varying
var art:Sculpture
rejects:art.dressTorso(root(),shawl,build=build,drape=opening)
rejects:discard prepareDrape(tweed,TorsoBuild.byCut,turnTest)
echo "PASS moving support and slip, full torso contact, coast, settle, exact rewind and garment binding"

block movingArmhole:
  # Put both ends of the scye on exact render stations. The seam is
  # deliberately tucked 0.55 mm inside the shell to hide the cut edge.
  const cut=cutPattern(18,22,21,3.0,5.5,0.74,5.0)
  let custom=prepareDrape(uniform,build,turnTest,sleevePhysics=true,pattern=cut)
  for tick in [Tick(0),Tick(46023)]:
    let d=custom.sampleDrape(tick)
    let p=turnTest(tick)
    var pose:Sculpture
    pose.dressTorso(root(),uniform,p.breath,p.brace,p.collar,
      build=build,stance=p.stance,drape=d)
    rejects:art.dressTorso(root(),uniform,build=build,drape=d,pattern=patterns[uniform])
    let shell=pose.pieces[0].mesh
    for side in [-1,1]:
      let col=if side<0:46 else:138
      let crown=if side<0:21 else:63
      var found=false
      for piece in pose.pieces:
        if piece.id.string!="/tailoring/sleeve" & $side:continue
        found=true
        let loop=piece.mesh.vertices
        doAssert length(loop[crown]-shell.vertices[36*184+col])<0.0009
        doAssert length(loop[(crown+42) mod 84]-shell.vertices[66*184+col])<0.0009
      doAssert found
  echo "PASS both sleeve caps stay sewn to the posed coat during a turn"
