## Different upper-body performances must leave both shoe contacts fixed.
import sculpt/[procession,bodyaction]
const
  marks=floorSeat(0.155,vec3(-0.12,0,0.43),vec3(0.06,0,0.49),[1.08'f32,0.64'f32])
  style=walkStyle(0.562,0.21,0.24,0.057).standingFit(1643,908,493)
static:
  doAssert not compiles(block:
    const wrong=floorSeat(0.12,vec3(0.2,0,0.55),vec3(-0.2,0,0.45)))
  doAssert not compiles(block:
    const high=floorSeat(0.12,vec3(-0.2,0.05,0.55),vec3(0.2,0,0.45)))
let rest=style.seatedBeat(marks,Stance())
doAssert rest.seated
doAssert not style.walkBeat(0).seated
for i in 0..60:
  let s=i.float32/60
  let w=style.seatedBeat(marks,Stance(incline:0.21*s,turn:0.17*s,bank:0.065*s))
  humanFrame.requireLegLimits(w.gait)
  doAssert w.gait.pelvis==rest.gait.pelvis
  for j,leg in w.gait.legs:
    doAssert leg.planted and leg.toeDown and leg.heelDown
    doAssert abs(length(leg.hip-leg.knee)-style.thigh)<1e-5
    doAssert abs(length(leg.knee-leg.ankle)-style.shin)<1e-5
    doAssert leg.ankle==rest.gait.legs[j].ankle
    for z in [-heelReach,toeReach]:
      let p=apply(w.placement*leg.footMount(j==1),localPoint(0,-ankleHeight,z))
      doAssert abs(p.y)<1e-6
try:
  discard style.seatedBeat(floorSeat(0.15,vec3(-0.2,0,1.8),vec3(0.2,0,1.4)),Stance())
  doAssert false
except ValueError:discard

# Exercise the actual full-length seat cut at two different knee angles.
proc checkPanels(seat:FloorSeat) =
  let w=style.seatedBeat(seat,Stance())
  humanFrame.requireLegLimits(w.gait)
  func posed(t:Tick):TorsoPose =
    TorsoPose(stance:w.stance,collar:moveBy(w.lift[0],w.lift[1],w.lift[2]))
  let frame=prepareDrape(pullover,TorsoBuild.regular,posed).sampleDrape(Tick(0))
  var art:Sculpture
  art.addStride(root(),w,frame,enamel(vec3(0.1,0.12,0.2),0,1))
  var panels=0
  for piece in art.pieces:
    if piece.id.string in ["/trouser0","/trouser1","/seat"]:
      inc panels
      piece.mesh.validate()
      for v in piece.mesh.vertices:doAssert v.y >= -0.001
  doAssert panels==3
checkPanels(marks)
checkPanels(floorSeat(0.163,vec3(-0.15,0,0.52),vec3(0.15,0,0.59)))
echo "PASS stationary feet, leg lengths and seated trouser panels"
