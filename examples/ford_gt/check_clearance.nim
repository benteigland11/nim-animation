## Surface crossings between separately travelling assemblies in Corner Exit.
import std/[os,strutils,sets]
import sculpt/[compose,auto_body,clearance]
import ./[race_gt,timing,circuit]

func group(id:string):string =
  let side=if ".L_" in id: "L" else: "R"
  if "/brace" in id:return "brace" & (if "/brace-" in id:"L" else:"R")
  if "/helm/" in id:return "helmet"
  if "/mantle/" in id:return "mantle"
  if "/wheel_F" in id:return "front" & side
  if "/wheel_R" in id:return "rear" & side
  if "/bumper/" in id:return "bumper" & side
  if "/tail/" in id:return "tail" & side
  if "_foil/" in id:return "wing" & side
  if "_hand/" in id:return "hand" & side
  if "_casting/" in id:return "arm" & side
  if "_armor/" in id:return "boot" & side
  if "_detail/" in id:return "knee" & side
  for name in ["front_fender","rear_quarter","diffuser"]:
    if "/ford_gt_" & name in id:return name & side
  for name in ["greenhouse","clamshell","engine_bay","cockpit","nose","hood"]:
    if "/ford_gt_" & name in id:return name

# The door jambs and other attached panels have shared edges in car mode.
# The last exhaust halves disengage at source frame 68. No exceptions after that.
let replay=apexRig.readRigid(paramStr(1) / "apex_gt_take.json")
let gp=buildRaceScene(replay).transformers[0].ground
let first=if paramCount()>1:parseInt(paramStr(2)) else:0
let last=if paramCount()>2:parseInt(paramStr(3)) else:2*(shotFrames-1)
let step=if paramCount()>3:parseInt(paramStr(4)) else:1
doAssert first in 0..last and last<shotFrames*2-1 and step>0
proc poseAt(half:int):Sculpture =
  let s=actionTime(Tick(half*1000))
  result.emitRunner(root().child("run",moveBy(0,0,0)),replay,gp,rigTime(s),autoGlassFinish(),s)
var seats:HashSet[(string,string)]
for hit in poseAt(0).assemblyCrossings(group):
  if hit.first notin ["frontL","frontR","rearL","rearR"] and
     hit.second notin ["frontL","frontR","rearL","rearR"]:
    seats.incl (hit.first,hit.second)
var failures=0
for half in countup(first,last,step):
  let model=poseAt(half)
  var names:HashSet[string]
  for p in model.pieces:
    if p.mesh.triangles.len>0:names.incl group(p.id.string)
  names.excl ""
  for side in ["L","R"]:
    for label in ["front","rear","front_fender","rear_quarter","wing","bumper","tail","diffuser"]:
      doAssert label & side in names
    if actionTime(Tick(half*1000))>=4.5:
      for label in ["boot","hand","arm","knee"]:doAssert label & side in names
  for label in ["hood","nose","cockpit","clamshell","engine_bay","greenhouse"]:
    doAssert label in names
  if actionTime(Tick(half*1000))>=4.5:doAssert "helmet" in names and "mantle" in names
  let hits=model.assemblyCrossings(group)
  var seated=0
  for hit in hits:
    if actionTime(Tick(half*1000))<68/24 and (hit.first,hit.second) in seats:
      inc seated
    else:
      inc failures
      echo "crossing ",half," ",hit.first," ",hit.second," ",hit.pieceA," ",hit.pieceB
  echo "sample ",half," ",names.len," ",seated," ",hits.len-seated
doAssert failures==0, "Unexpected assembly contact"
