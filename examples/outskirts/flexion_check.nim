## Measure active drive against a passive solid on the same rehearsal.
import std/strutils
import sculpt/procession
import ./actions, ./passage, ./principals
from ./layer_check import skinGap

func path(t:Tick):WalkPose=blocking(avenSolt,t).gait
let rig=rehearsal(avenSolt)
let passive=legPerformance(path,Tick(-14400),Tick(frames*2000),rig.style.fittedLegs(legMaterial(driveMm=0)))
var header="frame,skin_gap_mm,active_body_mm,active_wool_mm,min_cell_ratio,max_cell_ratio,max_region_drift"
for side in ["lead","rear"]:
  for h in MuscleHead:header.add "," & side & "_" & $h
echo header
for n in 0..<frames:
  let t=Tick(2000*n)
  let w=rig.beatAt(t)
  let d=rig.sampleDrape(t)
  let sample=rig.tissue.sampleLegs(t)
  let body=lowerBody(w,d,sample)
  let quiet=lowerBody(w,d,passive.sampleLegs(t))
  let wool=body.trouserShell
  let relaxed=quiet.trouserShell
  let gap=skinGap(body.surface,wool)
  doAssert gap.distance>0, "Trouser contact at frame " & $n & " " & $gap
  var peak,transfer,drift:float32
  var low=1'f32
  var high=1'f32
  for i,p in body.surface.vertices:
    peak=max(peak,length((p-quiet.surface.vertices[i]).rawVec3))
    transfer=max(transfer,length((wool.vertices[i]-relaxed.vertices[i]).rawVec3))
  # Enclose the entire displayed frame interval, including every solver tick.
  for tick in 0..10:
    let state=rig.tissue.sampleLegs(Tick(n*2000+tick*200))
    for left in [false,true]:
      for zone in LegRegion:
        let s=state.legStats(left,zone)
        low=min(low,s.minRatio)
        high=max(high,s.maxRatio)
        drift=max(drift,abs(1-s.totalRatio))
  doAssert low>0.8 and high<1.2 and drift<0.02
  var row= @[$n,$(gap.distance*1000),$(peak*1000),$(transfer*1000),$low,$high,$drift]
  for left in [false,true]:
    for value in sample.headLoad(left):row.add $value
  echo row.join(",")
