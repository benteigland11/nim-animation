import sculpt/[machine_strength,api]
import ../../examples/transformers/cast_strength
import std/math

static:
  doAssert not compiles(block:
    const bad=machineStrength("broken",0,legRating(1,2,3))
    bad)
  doAssert not compiles(block:
    const bad=machineStrength("broken",10,LegRating())
    bad)
  for id,rig in fleet:
    doAssert rig.leg.thrust>rig.kg*9.81
    doAssert rig.reserve>0 and rig.grip>0

const spec=machineStrength("fixture",10,legRating(75,150,30))
let mesh=blockMesh()
let coat=enamel(vec3(0.2,0.1,0.1))
var art:Sculpture
for i in 0..1:
  art.put(root(),"cleat" & $i,mesh,coat,moveBy(i.float32-0.5,0.05,0)*stretch(0.8,0.1,2))
let single=spec.bindStock(art,proc(path:string):string="one").loadSample(art)
let pair=spec.bindStock(art,proc(path:string):string=path).loadSample(art)
doAssert single.soles.len==1 and pair.soles.len==2
doAssert single.contacts==pair.contacts
doAssert spec.demand(single,single,single,0.1).faults=={strutOverload}
doAssert spec.demand(pair,pair,pair,0.1).faults=={}
doAssert spec.supportedClock([single,single,single],0.1).arrivals.len==0
doAssert spec.supportedClock([pair,pair,pair],0.1).arrivals.len==3
proc translating(t:float64):LoadSample =
  result.addMass(10,vec3(t.float32,1,0))
  result.addShoe(moveBy(t.float32,0.1,0),vec3(1,0.2,1))
for id,rig in fleet:
  proc rest(t:float64):LoadSample =
    result=translating(t)
    result.masses[0].kg=rig.kg
  let verified=rig.inspectMotion(rest,0,0.25)
  doAssert verified.faults=={} and verified.samples==25
  let lateral=GroundLoad(force:[rig.leg.shear*1.01,rig.kg*9.81,0.0],state:supported)
  doAssert pinOverload in rig.leg.assess(lateral,single.contacts,[0],rig.grip).faults
let free=machineStrength("flight",10,legRating(200,150,30))
proc hop(t:float64):LoadSample =
  result=translating(t)
  if t>0.1 and t<0.2:
    result.contacts.setLen(0)
    result.soles.setLen(0)
doAssert missingSupport in free.inspectMotion(hop,0,0.3).faults
doAssert free.inspectMotion(hop,0,0.3,flight=proc(t:float64):bool=t>0.1 and t<0.2).faults=={}
doAssert spec.inspectMotion(translating,0,0.3,flight=proc(t:float64):bool=true).faults=={strutOverload}
var refused=false
try:discard fleet[Machine.apex].inspectMotion(translating,0,0.1)
except ValueError:refused=true
doAssert refused
echo "Per-machine loads, independent pads, flight exclusions and rating gates passed."
