## Bone-relative measurements of the actual welded surface over a full action.
import std/[strutils,os]
import sculpt/procession
import ./actions, ./principals, ./passage
from ./layer_check import skinGap

let who=if paramCount()==0:avenSolt else:parseEnum[Player](paramStr(1))
let rig=rehearsal(who)
echo "actor,frame,side,below_hip_mm,area_cm2,girth_mm,depth_mm,width_mm,skin_gap_mm"
for n in 0..<frames:
  let t=Tick(n*2000)
  let body=lowerBody(rig.beatAt(t),rig.sampleDrape(t),rig.tissue.sampleLegs(t))
  let gap=skinGap(body.surface,body.trouserShell)
  doAssert gap.distance>0, "Trouser contact at " & $n & " " & $gap
  for left in [false,true]:
    for mm in countup(100,200,10):
      let s=body.thighSection(left,mm.float32)
      echo who,",",n,",",int(left),",",mm,",",s.areaCm2,",",s.girthMm,",",
        s.depthMm,",",s.widthMm,",",gap.distance*1000
