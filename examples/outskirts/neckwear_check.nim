## Inspect relative cloth motion in collar coordinates and the final triangles.
import std/[os,strutils]
import sculpt/[costume,dynamics,contacts]
import ./principals, ./gestures

proc audit(who:Player) =
  let rig=rehearse(suitingStudy[who])
  for n in 0..<gestureFrames:
    let t=Tick(n*2000)
    let frame=rig.sampleDrape(t)
    let parts=frame.neckwear
    let view=gestureShot(who,t,frame).art
    let stats=parts.report.metrics
    var row= @[$who,$n]
    for delta in [parts.offset[rightPoint][^(pieceCols[rightPoint]+1)],
                  parts.offset[leftPoint][^1],parts.offset[tieBlade][parts.offset[tieBlade].len div 2],
                  parts.knot]:
      for v in delta:row.add $(v*1000)
    row.add $(stats.stretchByKind[structural]*100)
    row.add $(stats.maxPenetration*1000)
    for name in ["lapel-1/linen","lapel1/linen","tie"]:
      row.add $(view.surfaceGap("/tailoring/" & name,"/tailoring/bib").toFloat32*1000)
    row.add $(view.surfaceGap("/tailoring/knot","/tailoring/tie").toFloat32*1000)
    echo row.join(",")

if paramCount()!=1 or paramStr(1) notin ["all","0","1","2"]:
  quit "neckwear_check all|0|1|2"
echo "actor,frame,right_x_mm,right_y_mm,right_z_mm,left_x_mm,left_y_mm,left_z_mm,blade_x_mm,blade_y_mm,blade_z_mm,knot_x_mm,knot_y_mm,knot_z_mm,stretch_pct,support_overlap_mm,right_bib_mm,left_bib_mm,blade_bib_mm,knot_blade_mm"
for who in Player:
  if paramStr(1) in ["all",$ord(who)]:audit(who)
