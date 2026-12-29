import std/math
import sculpt/[skeletaldynamics,cinema,costume]
import ../../examples/outskirts/[passage,principals]
from ../../examples/outskirts/ensemble import builds

template rejected(value:untyped) =
  block:
    var caught=false
    try:discard value
    except ValueError:caught=true
    doAssert caught
rejected upperArmTissue(0,1,0,0,default(ArmLoads))
rejected upperArmTissue(302,1,0,0,[1.1'f32,0,0,0,0,0])
func coreVolume(a:ArmTissue):float64 =
  # Integrate the polar skin minus its superficial layer, independently of
  # the solver's longitudinal and angular area weights. Length 302 mm.
  for i in 0..24:
    for j in 0..<64:
      let angle=2*PI.float32*j.float32/64
      let radius=a.skinRadius(i.float32/24,cos(angle),sin(angle)).float64-0.0042
      result+=radius*radius*(if i in [0,24]:0.5 else:1.0)
  result*=0.302*PI/(64*24)

let rest=upperArmTissue(302,1,0,0.24,default(ArmLoads))
let v=rest.coreVolume
for h in ArmHead:
  var load:ArmLoads
  load[h]=1
  let active=upperArmTissue(302,1,0,0.24,load)
  for other in ArmHead:
    if h==other:
      doAssert active.fibres[h].length<rest.fibres[h].length
      doAssert active.fibres[h].radius>rest.fibres[h].radius
    else:doAssert active.fibres[other]==rest.fibres[other]
  doAssert abs(active.coreVolume/v-1)<1e-5
  let mid=betweenArms(rest,active,0.5)
  doAssert abs(mid.coreVolume/v-1)<1e-5 and mid.activation[h]==0.5
  doAssert mid.fibres[h].length<rest.fibres[h].length and mid.fibres[h].length>active.fibres[h].length
  echo h," radius at rest / recruited (mm) ",rest.fibres[h].radius*1000," / ",active.fibres[h].radius*1000
for n in 0..20:
  let s=n.float32/20
  let pose=upperArmTissue(302,1,-0.5+2.6*s,0.1+2.3*s,[s,s,s,s,s,s])
  doAssert abs(pose.coreVolume/v-1)<1e-5
echo "PASS volume ", v*1e6," mL"

func track(t:Tick):TorsoPose =
  let w=ease(0,12000,int64(t).float32)
  let pose=Stance(arms:[ArmPose(),ArmPose(swing:1.5*w,flexion:0.9*w)])
  TorsoPose(collar:identity[Local,Local](),stance:pose)
func contractLeft(t:Tick,side:int):ArmLoads =
  if side==1:result[ArmHead.biceps]=1
for who in Player:
  let build=builds[who]
  let grade=styles[who].grade
  let a=bakeBody(build,grade,track,Tick(16000),arms=contractLeft)
  let passive=bakeBody(build,grade,track,Tick(16000),drive=0,arms=contractLeft)
  let active=a.bodySample(Tick(12000))
  let idle=passive.bodySample(Tick(12000))
  doAssert active.skeleton==idle.skeleton
  doAssert active.upperArms[0]==idle.upperArms[0]
  doAssert active.upperArms[1]!=idle.upperArms[1]
  # Drive just the left biceps without changing the bones, seam or
  # pattern. Only that side's support and cloth should now differ.
  var cloth=fittingSleeves
  cloth.armSupport=true
  let garment=streetClothes[who]
  let fitted=garment.prepareDrape(builds,track,sleeves=cloth,grade=grade,actor=a)
  let control=garment.prepareDrape(builds,track,sleeves=cloth,grade=grade,actor=passive)
  let f=fitted.sampleDrape(Tick(12000))
  let other=control.sampleDrape(Tick(12000))
  doAssert f.armSkin[0]==other.armSkin[0] and f.sleevePoints[0]==other.sleevePoints[0]
  doAssert f.armSkin[1]!=other.armSkin[1] and f.sleevePoints[1]!=other.sleevePoints[1]
  var travel,change=0'f32
  var gap=1'f32
  let cols=cloth.columns
  for ring in 2..8:
    for i in 0..<cols:
      let j=ring*cols+i
      let skin=f.armSkin[1]
      let across=skin[ring*cols+(i+1) mod cols]-skin[ring*cols+(i+cols-1) mod cols]
      let along=skin[j+cols]-skin[j-cols]
      let normal=unit(cross(across.rawVec3,along.rawVec3))
      let distance=dot(normal,(f.sleevePoints[1][j]-skin[j]).rawVec3)
      gap=min(gap,distance)
      travel=max(travel,distance)
      change=max(change,length(f.sleevePoints[1][j]-other.sleevePoints[1][j]))
  echo who," minimum gap ",gap*1000," mm, free cloth ",travel*1000," mm, active change ",change*1000," mm"
  doAssert gap > -0.0014 and travel>0.001 and change>0.0001
  discard fitted.sampleDrape(Tick(15750))
  doAssert fitted.sampleDrape(Tick(12000)).sleevePoints==f.sleevePoints
