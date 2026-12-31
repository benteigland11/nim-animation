## Both machines changing shape, simulated by nim-physics from their rigs. Every fight poses
## them from these two files. inputs DIR writes DIR/breakwater.json and DIR/gt.json, and needs
## build/rigid/bake: physics/README.md.
import std/os
import sculpt/compose
import ../breakwater/machine
import ../ford_gt/race_gt

if paramCount()!=1:quit "inputs DIR"
let dir=paramStr(1)
for (name,rig) in [("breakwater",machine.machine),("gt",apexRig)]:
  discard rig.bakeRig(dir,name)
  moveFile(dir/name & "_take.json",dir/name & ".json")
  removeFile(dir/name & "_plan.json")
  echo dir/name & ".json: ",rig.parts.len," parts, ",rig.hinges.len," hinges"
