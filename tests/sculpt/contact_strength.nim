import sculpt/machine_step
import std/math

const
  leg=legRating(110,100,75)
  sole=[[0.3,0.4],[-0.3,0.4],[-0.3,-0.4],[0.3,-0.4]]
  pair=[[-1.3,0.4],[-0.7,0.4],[-0.7,-0.4],[-1.3,-0.4],
        [0.7,0.4],[1.3,0.4],[1.3,-0.4],[0.7,-0.4]]
static:
  doAssert not compiles(block:
    const bad=hydraulicLeg(0.1,32e6,0.0,90e6,0.31)
    bad)
  const spec=hydraulicLeg(0.125,32e6,0.045,90e6,0.31)
  doAssert abs(spec.thrust-785398)<1 and abs(spec.shear-572555)<1 and abs(spec.torque-243473)<1

# Opposing tangential accelerations produce pure yaw, independent of origin.
for shift in [0.0,5.0]:
  let now=[MassPoint(kg:5,at:[shift-1,1.0,0]),MassPoint(kg:5,at:[shift+1,1.0,0])]
  var after=now
  after[0].at[2]=4
  after[1].at[2]= -4
  var feet=sole
  for p in feet.mitems:p[0]+=shift
  let h=groundLoad(now,now,after,feet,1,1,10)
  doAssert h.state==supported and abs(h.twist-40)<1e-6
  doAssert leg.assess(h,feet,[0],1).faults=={}

# Braking and yaw each fit alone, together they exceed a single sole.
var h=GroundLoad(state:supported,force:[80.0,100,0],twist:40,margin:0.3)
let missed=leg.assess(h,sole,[0],1)
doAssert missed.faults=={tractionLoss} and missed.availableTwist==30
doAssert leg.assess(h,pair,[0,4],1).faults=={}
doAssert legRating(90,70,30).assess(h,sole,[0],1).faults==
  {tractionLoss,strutOverload,pinOverload,swivelOverload}
h.twist=0
doAssert leg.assess(h,sole,[0],1).faults=={}
h.force[1]=160
doAssert leg.assess(h,pair,[0,4],1).faults=={}
h.pressure=[1.0,0]
doAssert leg.assess(h,pair,[0,4],1).faults=={strutOverload}
h.state=tipping
doAssert tipRisk in leg.assess(h,pair,[0,4],1).faults
h.state=noSupport
doAssert leg.assess(h,[],[],1).faults=={missingSupport}
h.state=unloaded
doAssert leg.assess(h,sole,[0],1).faults=={lostLoad}
var report:StrengthReport
report.record(missed,0.1)
report.record(missed,0.2)
doAssert report.firstTime==0.1 and report.peak[tractionLoss]>1
var rejected=false
try:report.requireStrength()
except NoLanding:rejected=true
doAssert rejected
echo "Ground twist, combined grip, tip, thrust, shear and swivel limits passed."

# A third independent support still has a finite shear couple.
let spin=GroundLoad(state:supported,force:[0.0,100,0],twist:1000,margin:0.3)
doAssert swivelOverload in leg.assess(spin,pair,[0,2,4],1).faults
# A pressure point outside the hull cannot supply a yaw radius. Report
# the tip without manufacturing infinite friction or hiding linear slip.
var tip=GroundLoad(state:tipping,force:[0.0,100,0],pressure:[2.0,0],
                   twist:12,margin: -1.7)
doAssert leg.assess(tip,sole,[0],1).faults=={tipRisk}
tip.force[0]=120
doAssert leg.assess(tip,sole,[0],1).faults=={tipRisk,tractionLoss,pinOverload}
