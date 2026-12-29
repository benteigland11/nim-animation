## Write one actor's frame measurements to stdout. Distances in mm.
import std/[os,strutils]
import sculpt/[costume,dynamics,contacts]
import ./principals, ./gestures

proc audit(who:Player,fit:FitStyle) =
  let rig=rehearse(costumeFor(who,suitingStudy[who].garment,fit))
  let start=rig.sampleCollars(Tick(0))
  for n in 0..<gestureFrames:
    let t=Tick(n*2000)
    let frame=rig.sampleDrape(t)
    let f=frame.collars
    let view=gestureShot(who,t,frame).art
    let stats=f.report.metrics
    var shirtTravel,jacketTravel:float32
    for i,p in f.shirt:
      let delta=(p-f.skin[i])-(start.shirt[i]-start.skin[i])
      shirtTravel=max(shirtTravel,length(delta))
    for i,p in f.jacket:
      let k=shirtIndex(i,f.stand)
      let delta=(p-f.shirt[k])-(start.jacket[i]-start.shirt[k])
      jacketTravel=max(jacketTravel,length(delta))
    var row= @[$who,$n]
    for name in ["shirtFold","rollEdge","knot"]:
      row.add $(view.surfaceGap("/cast/face","/tailoring/" & name).toFloat32*1000)
    row.add $(view.surfaceGap("/tailoring/knot","/tailoring/tie").toFloat32*1000)
    row.add $(shirtTravel*1000)
    row.add $(jacketTravel*1000)
    row.add $(stats.stretchByKind[structural]*100)
    row.add $(stats.maxPenetration*1000)
    echo row.join(",")

if paramCount() notin 1..2 or paramStr(1) notin ["all","0","1","2"] or
    (paramCount()==2 and paramStr(2) notin ["tailored","closeFit","relaxedFit"]):
  quit "collar_check all|0|1|2 [tailored|closeFit|relaxedFit]"
let fit=if paramCount()==2:parseEnum[FitStyle](paramStr(2)) else:tailored
echo "actor,frame,skin_shirt_edge_mm,skin_roll_edge_mm,skin_knot_mm,knot_blade_mm,shirt_travel_mm,jacket_travel_mm,stretch_pct,support_overlap_mm"
for who in Player:
  if paramStr(1) in ["all",$ord(who)]:audit(who,fit)
