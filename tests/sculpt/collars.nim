## Check matched contact, including shutter ticks and a reverse seek.
import sculpt/[costume,dynamics,subtext,contacts]
import ../../examples/outskirts/[principals,gestures,ensemble]

proc inspect(f:CollarFrame) =
  doAssert f.shirt.len==neckCols*(neckRows+1) and f.skin.len==f.shirt.len
  let width=if f.stand:neckCols+1 else:rollCols
  doAssert f.jacket.len==width*(rollRows+1)
  for i,p in f.shirt:
    doAssert isFinite(p) and length(p-f.skin[i])>=shirtGap-1e-6
  for i,p in f.jacket:
    doAssert isFinite(p) and length(p-f.shirt[shirtIndex(i,f.stand)])>=jacketGap-1e-6
  doAssert f.report.metrics.maxPenetration<1e-6
  doAssert f.report.metrics.stretchByKind[structural]<0.16

var widths:array[Player,float32]
for who in Player:
  let rig=rehearse(suitingStudy[who])
  let start=rig.sampleCollars(Tick(0))
  # Compare the lower neck near the seam. At the top edge under the
  # jaw, the actors have nearly the same width.
  const base=neckRows*neckCols
  widths[who]=length(start.skin[base+neckCols div 4]-start.skin[base+3*neckCols div 4])
  var inner,outer:float32
  for n in 0..<gestureFrames:
    let f=rig.sampleCollars(Tick(2000*n))
    f.inspect()
    for i,p in f.shirt:
      inner=max(inner,length((p-f.skin[i])-(start.shirt[i]-start.skin[i])))
    for i,p in f.jacket:
      let k=shirtIndex(i)
      outer=max(outer,length((p-f.shirt[k])-(start.jacket[i]-start.shirt[k])))
  doAssert inner>0.002 and outer>0.002
  let action=rig.sampleCollars(Tick(52537))
  action.inspect()
  discard rig.sampleCollars(Tick(17))
  let replay=rig.sampleCollars(Tick(52537))
  doAssert replay.shirt==action.shirt and replay.jacket==action.jacket
  # Check the actual rounded trims as well as their solver mid-surfaces.
  for n in [@[16,57],@[26],@[35]][who.ord]:
    let at=Tick(n*2000)
    let shot=gestureShot(who,at,rig.sampleDrape(at)).art
    for edge in ["shirtFold","rollEdge"]:
      doAssert shot.surfaceGap("/cast/face","/tailoring/" & edge).toFloat32>0
    doAssert shot.surfaceGap("/tailoring/knot","/tailoring/tie").toFloat32<1e-5
  echo "PASS ",who," width (mm) ",1000*widths[who],
       " relative travel (mm) ",inner*1000," ",outer*1000
doAssert abs(widths[edrinVale]-widths[corinDace])>0.005

proc headOnly() =
  # Isolate a head turn with a stationary collar transform and shoulders.
  let role=castList[edrinVale].role
  let neutral=direction(edrinVale,role,Tick(0))
  func turn(t:Tick):ActingPose =
    result=neutral
    result.body.head=yaw(radians(0.48*ease(0,16000,float32(int64(t)))))*neutral.body.head
  func steady(t:Tick):ActingPose=neutral
  func shoulders(t:Tick):NeckSeat=NeckSeat()
  let moving=role.prepareCollars(turn,shoulders,Tick(20000))
  let still=role.prepareCollars(steady,shoulders,Tick(20000))
  let back=inverse(neutral.body.collar).value
  doAssert moving.sampleCollars(Tick(0),back).shirt==still.sampleCollars(Tick(0),back).shirt
  let a=moving.sampleCollars(Tick(16117),back)
  let b=still.sampleCollars(Tick(16117),back)
  doAssert a.skin!=b.skin and a.shirt!=b.shirt and a.jacket!=b.jacket
  echo "PASS head-only motion reaches both layers"

headOnly()

# A different outer cloth must not drive the shirt through the skin.
let wool=rehearse(charcoalCorin).sampleCollars(Tick(52000))
let tweedFit=rehearse(costumeFor(corinDace,ValeSuit)).sampleCollars(Tick(52000))
doAssert wool.skin==tweedFit.skin and wool.shirt==tweedFit.shirt
doAssert wool.jacket!=tweedFit.jacket
let stand=wardrobeRig(avenSolt).sampleCollars(Tick(39013))
doAssert stand.stand
stand.inspect()
echo "PASS one-way layer contact, swatch response and standing collar"

block:
  var model:System
  let cloth=patch(2,1,proc(u,v:float32):Point[Local]=localPoint(u,v,0))
  let panel=model.fabric(cloth)
  func support(t:Tick):seq[Point[Local]]=newSeq[Point[Local]](6)
  for bad in [@[panel.node(0)],newSeq[Particle](6)]:
    var caught=false
    try:model.drapeOver(panel,support,cloth.vertices,lining=bad)
    except ValueError:caught=true
    doAssert caught
  echo "PASS incomplete and cyclic layer bindings rejected"
