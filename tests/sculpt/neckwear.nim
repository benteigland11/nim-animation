## Free edges must remember motion after the mounting surface stops.
import sculpt/[costume,dynamics,contacts]
import ../../examples/outskirts/[principals,gestures]

static:
  doAssert not compiles(block:
    const bad=neckwearCloth(pointGrams=0)
    discard bad)
  doAssert not compiles(block:
    const bad=neckwearCloth(bladeSlackMm=0)
    discard bad)
  const silk=neckwearCloth(bladeGrams=18,knotGrams=8,flex=0.004)
  doAssert silk!=pressedLinen

for v in [NaN.float32,Inf.float32,0'f32,120'f32]:
  var rejected=false
  try:discard neckwearCloth(knotGrams=v)
  except ValueError:rejected=true
  doAssert rejected

proc swing() =
  func sheet(x:float32):NeckwearGuide =
    for p in NeckPiece:
      for j in 0..pieceRows[p]:
        for i in 0..pieceCols[p]:
          let y=if p==tieBlade:0.012 else:0.006
          result[p].add localPoint(x-0.006*i.float32,-y*j.float32,0)
  func steady(t:Tick):NeckwearGuide=sheet(0)
  func pulse(t:Tick):NeckwearGuide=sheet(if int64(t)==4000:0.006 else:0)
  let fixed=prepareNeckwear()
  let dynamic=prepareNeckwear()
  let light=prepareNeckwear(neckwearCloth(knotGrams=2))
  let back=identity[Local,Local]()
  let rest=fixed.sampleNeckwear(Tick(6000),back,steady)
  let release=dynamic.sampleNeckwear(Tick(6000),back,pulse)
  let control=light.sampleNeckwear(Tick(6000),back,pulse)
  doAssert pulse(Tick(6000))==steady(Tick(6000))
  doAssert release.knot!=control.knot
  for p in NeckPiece:
    var peak:float32
    for i,q in release.offset[p]:
      peak=max(peak,length(q-rest.offset[p][i]))
      if p!=tieBlade and i<=pieceCols[p]:doAssert length(q)<1e-7
    doAssert peak>0.0001
  let shutter=dynamic.sampleNeckwear(Tick(7231),back,pulse)
  discard dynamic.sampleNeckwear(Tick(15000),back,pulse)
  discard dynamic.sampleNeckwear(Tick(0),back,pulse)
  doAssert dynamic.sampleNeckwear(Tick(7231),back,pulse).offset==shutter.offset
  echo "PASS independent motion after release, knot mass, anchored seams and shutter replay"
swing()

let rig=rehearse(suitingStudy[edrinVale])
let a=rig.sampleDrape(Tick(42000))
doAssert a.neckwear!=nil
var peak,knot:float32
for tick in countup(0,42000,1000):
  let frame=rig.sampleDrape(Tick(tick)).neckwear
  knot=max(knot,length(frame.knot))
  for offset in frame.offset[tieBlade]:
    peak=max(peak,length(offset))
echo "Tie movement relative to shirt, mm blade ",peak*1000," knot ",knot*1000
doAssert peak>0.0001 and peak<=0.00501 and knot<=0.00111
let b=rig.sampleDrape(Tick(0))
doAssert a.neckwear.offset!=b.neckwear.offset
doAssert rig.sampleDrape(Tick(42000)).neckwear.offset==a.neckwear.offset
doAssert a.neckwear.report.metrics.maxPenetration<1e-6
doAssert a.neckwear.report.metrics.maxPinError<1e-6
let view=gestureShot(edrinVale,Tick(42000),a).art
for name in ["lapel-1/linen","lapel1/linen","tie"]:
  doAssert view.surfaceGap("/tailoring/" & name,"/tailoring/bib").toFloat32>0
doAssert view.surfaceGap("/tailoring/tie","/tailoring/knot").toFloat32<1e-5
doAssert rehearse(corinDace).sampleDrape(Tick(0)).neckwear==nil
echo "PASS turn, visible triangle clearance, seated knot and untied shawl"
