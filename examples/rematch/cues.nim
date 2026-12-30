## What the sound mix needs from the fight. Reads the takes the film rendered, so run
## any pass of the film first. cues TRUCK.json GT.json DIR OUT.json
import std/[os,json,math,strutils,tables]
import sculpt/[compose,brawl,ragdoll,wreckage,roadwreck,robotfoley]
import ../breakwater/machine
import ../ford_gt/race_gt
import ./[takes,sequence,coverage]

if paramCount()<4:quit "cues TRUCK.json GT.json DIR OUT.json"
let m=castOf(machine.machine.readRigid(paramStr(1)),apexRig.readRigid(paramStr(2))).fight(paramStr(3)/"takes",keep=true)
proc authored(hits:var seq[Flash],loads:var seq[RoadLoad]) =
  # The claws on the road before the leap, and the strides after them.
  let (a,b)=(m.centre(true,launch-skidding-1.0),m.centre(true,launch-0.98))
  loads.add drag(a[0],a[2],b[0],b[2],launch-skidding-1.0,launch-0.98,0.7,0.2)
  for i,at in [-0.98'f32,-0.70,-0.42,-0.14]:
    let g=m.centre(true,launch+at)
    loads.add drag(g[0],g[2],g[0],g[2]+0.4,launch+at,launch+at+0.16,0.8,0.16+0.03*i.float32)
let moments= %*{
  "engines":[{"start":0,"stop":unfold}],
  "changes":[{"start":unfold,"stop":unfold+1.5,"opening":true}],
  "swings":[[launch,0.12,0.30],[hammer,0.28,0.28],[shove,0.22,0.28],[haymaker,0.30,0.36],[fists,0.95,0.40]],
  "passages":[[launch,hammer],[hammer,shove],[haymaker,reeling],[reeling,fists],[fists,ending]],
  "ending":ending,
  "marks":{"unfold":unfold,"launch":launch,"hammer":hammer,"shove":shove,"trade":trade,"haymaker":haymaker,"fists":fists,"ending":ending}}
include scoring
