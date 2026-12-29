## Measure the path, body facing and actual mounted shoes through a corner.
import std/math
import sculpt/staging
import ../../examples/office/morning
import ../../examples/outskirts/[principals,passage]
from ../../examples/outskirts/ensemble import builds

static:
  doAssert not compiles(block:
    const bad=roundPast(vec3(1,0,0),0,clearance= -0.1)
    discard bad)

let scene=morning()
let noCuts=morning(coverage=false,singleAngle=true)
let start=scene.beatAt("lift")
let stop=scene.beatAt("glint")
let style=scene.stageRoleAt(Vale).style
let leather=enamel(vec3(0.04,0.03,0.02))
var wardrobe:Sculpture
wardrobe.addFootwear(root(),scene.stageAt(Vale,start).body,leather,leather,leather,exposed=true)
doAssert wardrobe.pieces.len==4

var peakYaw,peakRate,prev,lead,lag:float32
var soleGap,deskGap,hipGap=Inf.float32
var finalPos:Vec3
for n in countup(int64(start),int64(stop),200'i64):
  let w=scene.stageAt(Vale,Tick(n)).body
  let h=apply(w.placement,Point[Local](w.gait.pelvis)).rawVec3
  let forward=unit(apply(w.placement,Direction[Local](vec3(0,0,1))).rawVec3)
  let turn=arctan2(-forward[0],-forward[2])
  peakYaw=max(peakYaw,turn)
  peakRate=max(peakRate,abs(turn-prev)*240)
  prev=turn
  if turn>0.05:
    lead=max(lead,w.stance.turn)
    lag=min(lag,w.stance.turn)
  if (n-int64(start)) mod 2000==0:doAssert w==noCuts.stageAt(Vale,Tick(n)).body
  finalPos=h
  let delta=h-deskEnd
  hipGap=min(hipGap,hypot(delta[0],delta[2]))
  # Conservative separating axes in the turning frame. Check the visible
  # uppers and soles, including the projected shoe extent under toe roll.
  var lo=[vec3(5,5,5),vec3(5,5,5)]
  var hi=[vec3(-5,-5,-5),vec3(-5,-5,-5)]
  for i,leg in w.gait.legs:
    let foot=leg.footMount(i==1)
    for part in 0..1:
      for vertex in wardrobe.pieces[i*2+part].mesh.vertices:
        let p=apply(foot,vertex)
        let q=apply(w.placement,p).rawVec3
        let x=max(0'f32,q[0]-deskEnd[0])
        let z=max(0'f32,deskEnd[2]-q[2])
        deskGap=min(deskGap,hypot(x,z))
        for k in [0,2]:
          lo[i][k]=min(lo[i][k],p.rawVec3[k])
          hi[i][k]=max(hi[i][k],p.rawVec3[k])
  let gap=max(lo[1][0]-hi[0][0],max(lo[1][2]-hi[0][2],lo[0][2]-hi[1][2]))
  soleGap=min(soleGap,gap*style.stageScale)
echo "Peak yaw and yaw speed in degrees ",radToDeg(peakYaw)," ",radToDeg(peakRate),
  ", relative rib turn ",radToDeg(lag),"..",radToDeg(lead)
echo "Clearance mm hip to corner ",hipGap*1000,", shoe to desk ",deskGap*1000,
  ", shoe to shoe ",soleGap*1000,", finish ",finalPos
doAssert peakYaw in 0.4'f32..0.7'f32 and peakRate<1.8
doAssert lead>0.08 and lag < -0.08
doAssert abs(finalPos[0])<0.015 and abs(finalPos[2]-windowCentre.floor[2])<0.005 and abs(prev)<0.001
doAssert hipGap>0.225 and deskGap>0.04 and soleGap>0

# Mirror the approach and use a second build. The exact same aisle is
# available for a return, including a pivot before stepping away.
for sign in [-1'f32,1'f32]:
  let corner=roundPast(vec3(sign*0.39,0,1.3),0)
  let dest=vec3(sign*0.58,0,2.7)
  let origin=vec3(0,0,0)
  for back in [false,true]:
    let target=if back:origin else:dest
    let path=sceneRoute(styles[corinDace],builds[corinDace],
      (if back:dest else:origin),target,0,(if back:PI.float32 else:0'f32),Tick(0),around=corner)
    let at=path.approachBeat(path.arrivalTick)
    doAssert length(at.placement.translationPart-target)<0.00001
    var previous=high(int64)
    for i in countdown(path.stepCount,1):
      let t=path.landing(i)
      let w=path.approachBeat(t)
      doAssert int64(t)<previous
      previous=int64(t)
      doAssert w.gait.legs[0].heelDown or w.gait.legs[1].heelDown
      doAssert length(path.footfall(i).rawVec3-vec3(sign*0.39,0,1.3))>0.1
echo "PASS mirrored approaches, return turns and camera-independent poses"
