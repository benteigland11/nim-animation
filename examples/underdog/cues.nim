## What the sound mix needs from the fight. Reads the takes the film rendered, so run
## any pass of the film first. cues TRUCK.json GT.json DIR OUT.json
import std/[os,json,math,strutils,tables]
import sculpt/[compose,brawl,ragdoll,roadcar,motorist,wreckage,roadwreck,robotfoley]
import ../breakwater/machine
import ../ford_gt/race_gt
import ./[takes,sequence,coverage,marks]

if paramCount()<4:quit "cues TRUCK.json GT.json DIR OUT.json"
let m=castOf(machine.machine.readRigid(paramStr(1)),apexRig.readRigid(paramStr(2))).fight(paramStr(3)/"takes",keep=true)
proc authored(hits:var seq[Flash],loads:var seq[RoadLoad])=m.marks(hits,loads)
# `round` names other things too, and %* picks those.
let (fists,turned,leaves)=(struck+0'f32,round+0'f32,m.spring)
var turns=newJArray()
for c in m.changes:turns.add %*{"start":c.start,"stop":c.stop,"opening":c.opening}
# What the four tyres were really doing, from the landing to his leg and as it leaves.
var tyres=newJArray()
proc rolling(car:DrivenCar,since,past:float32) =
  var t=since
  while t<past:
    let s=t-since
    var (slip,load)=(0'f32,1'f32)
    for w in 0..3:
      let q=car.tyre(s,w)
      slip+=q.scrub*q.load
      load+=q.load
    tyres.add %*[t,slip/load,abs(car.rolled(s+0.02)-car.rolled(max(0'f32,s-0.02)))/(0.02'f32+min(s,0.02'f32))]
    t+=1'f32/60
m.launch.rolling(m.folded,m.strike2)
m.exit.rolling(m.left,m.left+4.9'f32)
let moments= %*{
  "tyres":tyres,
  "engines":[{"start":0,"stop":brakeAt+0.2},{"start":m.folded-0.35,"stop":m.clear+0.2},{"start":m.left-0.35,"stop":m.left+5.5,"top":42}],
  "changes":turns,
  "swings":[[struck-0.45,0.42,0.40],[pass-0.42,0.36,0.40],[contact+1.50,0.22,0.26],[contact+2.05,0.22,0.26],[contact+2.60,0.22,0.26],
    [m.caught-0.45,0.25,0.24],[m.caught+0.1,0.40,0.40],[m.trip-0.5,0.30,0.30]],
  "passages":[[fists-0.1,fists+0.5],[pass+0.1,pass+0.6],[landed-0.05,landed+0.6],(when busy:[m.catches-0.1,m.catches+0.5] else:[m.over+1.3,m.over+2.0]),[m.trip-0.25,m.trip+0.5]],
  "ending":m.still-0.4,
  "marks":{"slam":fists,"halt":halt,"dive":dive,"pass":pass,"round":turned,"leap":leaves,"landed":landed,"caught":m.caught,"over":m.over,
    "fold":m.fold,"trip":m.trip,"clear":m.clear,"still":m.still,"leave":m.leave,"left":m.left}}
when busy:
  moments["marks"]["catch"]= %m.catches
  moments["marks"]["letGo"]= %m.swing.letGo
  moments["horns"]=newJArray()
  for h in horns:moments["horns"].add %*[h[0],h[1],h[2],h[3]]
include ../rematch/scoring
