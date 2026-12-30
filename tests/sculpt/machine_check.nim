## Closed, moving and fully buried controls. No renderer required.
import std/strutils
import sculpt/[api,machine_check]

const
  guard = guardPairs(["gate"],joints=["pin"])
  lock = guardPairs(["gate"],["pin"],fromSec=0.75)
  direct = machinePlan([guard,lock],tires=1,footPath="/pad/")
  plan = machineInspection:
    tires 1
    footPath "/pad/"
    rules [guard,lock]
  fitted = machineInspection:
    rules [guard]
    tires 1
    parked [packingPlan(["/gate"],0.002)]
    moving [clearanceProfile("/gate",0.002)]

static:
  doAssert direct==plan
  doAssert not compiles(block:
    const bad=machineInspection:
      rules [guardPairs(["gate"],fromSec=2,throughSec=1)]
    discard bad)
  doAssert not compiles(block:
    const bad=machineInspection:
      rules [guard]
      tires -1
    discard bad)
  doAssert not compiles(block:
    const bad=machineInspection:
      rules [guard]
      rules [lock]
    discard bad)
  doAssert not compiles(block:
    const bad=machineInspection:
      guards [guard]
    discard bad)

let stock=blockMesh()
let red=enamel(vec3(1,0,0))
func group(id:string):string=id.split('/')[1]
proc model(x:float32,y=0.5'f32,scale=1'f32):Sculpture =
  result.put(root().child("gate",moveBy(0,0,0)),"bar",stock,red,moveBy(x,1,0)*stretch(scale,1,1))
  result.put(root().child("pin",moveBy(0,0,0)),"end",stock,red,moveBy(0,1,0)*stretch(0.2,0.2,0.2))
  result.put(root().child("wheel",moveBy(0,0,0)),"tire",stock,red,moveBy(5,y,0))
  result.put(root().child("pad",moveBy(0,0,0)),"toe",stock,red,moveBy(7,0.5,0))

template rejected(fragment:string,body:untyped) =
  try:
    discard body
    doAssert false,"Expected " & fragment
  except ValueError as e:
    doAssert fragment in e.msg,e.msg

let parked=model(2)
let machine=plan.bindMachine(parked,group)
let clear=machine.inspectPose(parked,0)
doAssert clear.wheels==1 and clear.grounded==1 and clear.feet==1
doAssert clear.low[1]==0 and clear.high[1]==1.5
let touch=model(0.5)
let before=machine.inspectPose(touch,0.74)
doAssert before.crossings.len==0 and before.other.len==1
let after=machine.inspectPose(touch,0.75)
doAssert after.crossings.len==1 and after.other.len==0
doAssert machine.inspectPose(touch,0.75,false).crossings==after.crossings
doAssert machine.inspectPose(touch,0.74,false).other.len==0
doAssert machine.inspectPose(model(2,0.6),1).grounded==0
# A worker starting mid-shot must compare to the actual parked stock.
rejected("stretched",machine.inspectPose(model(2,scale=1.1),1))
rejected("Floor",machine.inspectPose(model(2,0.49),1))
rejected("count",machine.inspectPose(default(Sculpture),1))
rejected("matches",machinePlan([guardPairs(["typo"])],tires=1).bindMachine(parked,group))
rejected("inventory",machinePlan([guard]).bindMachine(parked,group))
let buried=model(0)
doAssert machine.inspectPose(buried,1).crossings.len==0
rejected("parked clearance",fitted.bindMachine(buried,group))
let fittedRig=fitted.bindMachine(parked,group)
doAssert fittedRig.parkedGap.bound>1
rejected("Unresolved clearance",fittedRig.inspectPose(buried,1,false))
echo "PASS machine declaration, selectors, release, focused/full parity, stock, floor and containment"

block:
  # Both endpoint poses pass. Halfway through the pin is entirely buried
  # and its triangles are also clear. Only the intervening sweep sees entry.
  let left=model(-2)
  doAssert machine.inspectPose(left,1).crossings.len==0
  doAssert machine.inspectPose(parked,2).crossings.len==0
  let caught=machine.inspectInterval(left,parked,1,2)
  doAssert caught.len==1 and caught[0].pieceA=="/gate/bar" and caught[0].pieceB=="/pin/end"
  doAssert caught[0].sample>1 and caught[0].sample<2
  # At time 0.75 the gate has already passed the allowed pin.
  doAssert machine.inspectInterval(left,parked,0,1).len==0
  let timed=machinePlan([guardPairs(["gate"],["pin"],fromSec=0.34,throughSec=0.46)],
                         tires=1).bindMachine(parked,group)
  let window=timed.inspectInterval(left,parked,0,1)
  doAssert window.len==1 and window[0].first>=0.34'f32 and window[0].last<=0.46'f32
  let uncertain=machine.inspectInterval(left,parked,1,2,maxDepth=0)
  doAssert uncertain.len==1 and not uncertain[0].witnessed
  doAssert machine.inspectInterval(model(1),model(2),1,2).len==0
  rejected("stretched",machine.inspectInterval(left,model(2,scale=1.1),1,2))
  rejected("Invalid",machine.inspectInterval(left,parked,2,1))
  proc transit(t:float32):Sculpture=model(clamp(4*t-6,-2'f32,2'f32))
  for offset in 0..1:
    var count=0
    for hit in machine.sweepMotion(transit,4,1,2,offset):inc count
    doAssert count==offset
  echo "PASS between-pose tunneling, bounded uncertainty, rule clipping and worker boundaries"

block:
  # Endpoints coincide on a reversing stroke. Re-evaluating the actual
  # clock is essential, subdividing an unmoving chord cannot recover it.
  proc reverse(t:float32):Sculpture=model(2-4*max(0'f32,1-abs(t-1.5)*2))
  var coarse,fine=0
  for hit in machine.sweepMotion(reverse,2,1):inc coarse
  for hit in machine.sweepMotion(reverse,2,1,substeps=2):inc fine
  doAssert coarse==0 and fine==2
  echo "PASS resampling a reversing mechanism inside one interval"
